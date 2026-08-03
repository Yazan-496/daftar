import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:permission_handler/permission_handler.dart';
import 'package:share_plus/share_plus.dart';

import '../data/backup_schedule.dart';
import '../data/backup_service.dart';
import '../data/drive_backup.dart';
import '../data/ledger_repository.dart';
import 'activation_screen.dart';
import 'theme/tokens.dart';

/// Making a copy of the ledger, and putting one back.
///
/// Backups are filed automatically into `Documents/Daftar_Hisabat/`, where any
/// file manager can see them and the user can copy them to a computer or send
/// them on. A backup that has to be filed by hand every time is one that stops
/// happening after the second week.
///
/// The date of the last one is on screen, always. An arrangement whose only
/// evidence is a switch saying "on" will be believed for months and then found
/// not to have run.
class BackupScreen extends ConsumerStatefulWidget {
  const BackupScreen({super.key});

  @override
  ConsumerState<BackupScreen> createState() => _BackupScreenState();
}

class _BackupScreenState extends ConsumerState<BackupScreen> {
  var _busy = false;

  /// So the prompt below happens once per visit, not on every rebuild.
  var _askedOnOpen = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _askOnOpen());
  }

  /// Asks for file access when the screen opens and the folder cannot be read.
  ///
  /// The one place in the app where a prompt on arrival is right: this screen
  /// cannot show anything without it, and someone who has just reinstalled and
  /// come looking for their ledger should not have to work out that the empty
  /// list is a permission problem. It asks only when the folder is genuinely
  /// unreachable, so a phone where access was granted weeks ago sees nothing.
  Future<void> _askOnOpen() async {
    if (_askedOnOpen || !mounted) return;
    _askedOnOpen = true;

    if (await ref.read(backupServiceProvider).documentsFolder() != null) return;
    if (!mounted || !await _askForFileAccess() || !mounted) return;
    ref.invalidate(savedBackupsProvider);
  }

  /// The same request, from the row offered when the folder is unreadable.
  Future<void> _requestFolderAccess() => _run(() async {
    if (!await _askForFileAccess()) {
      _say('يحتاج عرض النسخ إلى إذن الوصول إلى الملفات');
      return;
    }
    ref.invalidate(savedBackupsProvider);
  });

  Future<void> _run(Future<void> Function() work) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await work();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _say(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  /// True when the free version has run out, in which case no backup of any
  /// kind is written.
  ///
  /// Restoring is deliberately still allowed. It is how a paying customer moves
  /// to a new phone — and the licence itself travels inside the backup, so
  /// blocking restore would lock out the very people who have paid.
  bool get _locked => ref.watch(licenceProvider).valueOrNull?.readOnly ?? false;

  void _sendToActivation() {
    Navigator.push(
      context,
      MaterialPageRoute<void>(builder: (_) => const ActivationScreen()),
    );
  }

  static String _when(DateTime at) =>
      DateFormat('yyyy/MM/dd  h:mm a', 'ar').format(at);

  /// Asks for file access, after a write has already been tried and failed.
  ///
  /// Deliberately not asked up front. Which permission actually unlocks
  /// `Documents/` depends on the Android version, and asking the wrong one
  /// first is worse than not asking: on Android 11 and later
  /// `Permission.storage` answers *granted* while conferring no access outside
  /// the app's own directories, so a check that trusts it concludes all is
  /// well and then fails at the write. Attempting the write is the only test
  /// that cannot lie.
  ///
  /// The ordinary permission is requested first because on Android 10 and
  /// below it is both sufficient and a single tap. Only if the write still
  /// fails is "all files access" requested, which sends the user out to a
  /// settings screen — a trip worth taking once on a modern phone, and worth
  /// sparing an older one entirely.
  Future<bool> _askForFileAccess() async {
    if (!await Permission.storage.isGranted) {
      if ((await Permission.storage.request()).isGranted) return true;
    }
    if (await Permission.manageExternalStorage.isGranted) return true;
    return (await Permission.manageExternalStorage.request()).isGranted;
  }

  /// Writes a backup into the folder, without asking where.
  Future<void> _backUp() => _run(() async {
    final service = ref.read(backupServiceProvider);

    // Try first, ask second. Most of the time — an older phone, or a phone
    // where access was granted weeks ago — this succeeds and the user is never
    // prompted at all.
    var file = await service.saveToDocuments();
    if (file == null) {
      if (!await _askForFileAccess()) {
        _say('يحتاج حفظ النسخ إلى إذن الوصول إلى الملفات');
        return;
      }
      file = await service.saveToDocuments();
    }

    ref
      ..invalidate(lastBackupProvider)
      ..invalidate(savedBackupsProvider);

    if (file == null) {
      _say('تعذر الكتابة في مجلد المستندات');
      return;
    }
    _say('تم الحفظ في مجلد ${BackupService.folderName}');
  });

  /// Writes a backup and hands it straight to the share sheet.
  ///
  /// The most reliable cloud most of these users have is a message to
  /// themselves on WhatsApp: no account to set up, nothing to configure, and
  /// somewhere they already know how to find things.
  Future<void> _share() async {
    if (_busy) return;

    final File file;
    setState(() => _busy = true);
    try {
      file = await ref.read(backupServiceProvider).create();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (!mounted) return;

    // The spinner comes down before the sheet goes up. The share sheet's future
    // does not complete until the user has chosen an app or dismissed it, which
    // is however long they take to decide — and a spinner held across that
    // reads as a hang. If the sheet then fails to open, the screen is still
    // usable rather than showing a spinner over nothing.
    try {
      final result = await SharePlus.instance.share(
        ShareParams(
          files: [XFile(file.path, mimeType: 'application/zip')],
          subject: 'نسخة احتياطية من دفتر الحسابات',
        ),
      );

      // Only a completed share counts. Opening the sheet and backing out of it
      // leaves the ledger exactly as unprotected as before, and dating "آخر
      // نسخة" from it would say otherwise.
      if (result.status == ShareResultStatus.success) {
        await ref
            .read(ledgerRepositoryProvider)
            .setLastBackupAt(DateTime.now());
        if (mounted) ref.invalidate(lastBackupProvider);
      }
    } catch (_) {
      // A device with nothing able to receive a file, or a share sheet that
      // refused to open. The backup itself was written either way.
      _say('تعذر فتح قائمة المشاركة');
    }
  }

  // ------------------------------------------------------------------ Drive

  void _driveChanged() => ref
    ..invalidate(driveAccountProvider)
    ..invalidate(driveBackupsProvider);

  Future<void> _driveSignIn() => _run(() async {
    try {
      final account = await ref.read(driveBackupProvider).signIn();
      _driveChanged();
      // Null means the chooser was dismissed, which needs no announcement.
      if (account != null) {
        // Remembered so the panel can tell that two rows are one person. Only
        // ever the address the user picked here.
        await ref.read(ledgerRepositoryProvider).setDriveEmail(account.email);
        _say('تم الاتصال بـ ${account.email}');
      }
    } catch (error) {
      // Said out loud, with the reason. Sign-in fails for a handful of very
      // specific reasons — the signing key not registered, Play Services
      // missing, the OAuth client misconfigured — and every one of them is
      // invisible from the outside: the sheet simply never opens. A spinner
      // that stops and says nothing is the worst of them, because it looks
      // like the app did nothing at all.
      _say(_driveFailure(error));
    }
  });

  /// Turns a sign-in failure into something a person can act on.
  static String _driveFailure(Object error) {
    if (error is! GoogleSignInException) {
      return 'تعذر الاتصال بـ Google: $error';
    }

    return switch (error.code) {
      GoogleSignInExceptionCode.canceled => 'أُلغي الاتصال',
      // Nearly always the same thing: this build's signing fingerprint is not
      // the one registered in the Google Cloud project.
      GoogleSignInExceptionCode.clientConfigurationError =>
        'إعدادات Google غير مكتملة لهذه النسخة — تأكد من تسجيل بصمة التوقيع '
            'ومعرّف الحزمة في Google Cloud.\n(${error.description ?? ''})',
      GoogleSignInExceptionCode.providerConfigurationError =>
        'خدمات Google Play غير متوفرة أو قديمة على هذا الجهاز.\n'
            '(${error.description ?? ''})',
      GoogleSignInExceptionCode.uiUnavailable =>
        'تعذر فتح شاشة الدخول على هذا الجهاز.\n(${error.description ?? ''})',
      _ =>
        'تعذر الاتصال بـ Google: ${error.code.name}\n'
            '(${error.description ?? ''})',
    };
  }

  Future<void> _driveSignOut() => _run(() async {
    await ref.read(driveBackupProvider).signOut();
    await ref.read(ledgerRepositoryProvider).setDriveEmail(null);
    _driveChanged();
    _say('تم قطع الاتصال بـ Google Drive');
  });

  Future<void> _driveUpload() => _run(() async {
    final DriveResult result;
    try {
      result = await ref.read(driveBackupProvider).upload();
    } catch (error) {
      _say(_driveFailure(error));
      return;
    }
    _driveChanged();
    ref.invalidate(lastBackupProvider);

    switch (result) {
      case DriveResult.done:
        _say('تم رفع النسخة إلى Google Drive');
      case DriveResult.notSignedIn:
        _say('لم يتم الاتصال بحساب Google');
      case DriveResult.failed:
        _say('تعذر الرفع إلى Google Drive — تحقق من الاتصال بالإنترنت');
    }
  });

  /// Brings a backup down from Drive and restores it.
  ///
  /// Downloaded to a temporary file first, so restoring from Drive is the same
  /// code as restoring from the folder — one restore path, not two.
  Future<void> _driveRestore(DriveFile item) => _run(() async {
    final File? file;
    try {
      file = await ref.read(driveBackupProvider).download(item);
    } catch (error) {
      _say(_driveFailure(error));
      return;
    }
    if (!mounted) return;
    if (file == null) {
      _say('تعذر تنزيل النسخة من Google Drive');
      return;
    }
    await _restoreFile(file);
  });

  /// Changes how often the app backs itself up.
  ///
  /// Permission is asked for here, on switching *to* an automatic cadence,
  /// rather than at the moment the scheduled backup runs. This is the one point
  /// where the user has just said they want this, so the dialog answers a
  /// question they are already asking; the scheduled run happens unbidden,
  /// where a dialog would arrive out of nowhere and be dismissed.
  Future<void> _setCadence(BackupCadence cadence) async {
    await ref.read(ledgerRepositoryProvider).setBackupCadence(cadence);
    ref.invalidate(backupCadenceProvider);
    if (!cadence.isAutomatic) return;

    if (await Permission.manageExternalStorage.isGranted) return;
    if (await Permission.storage.isGranted) return;
    if (!await _askForFileAccess()) {
      _say('لن تُحفظ النسخ تلقائياً بدون إذن الوصول إلى الملفات');
    }
  }

  /// Restores from a file in the backups folder.
  ///
  /// There is no "browse the device" alternative. A system file picker hung on
  /// this device without ever opening, and the app was left with a spinner and
  /// no way back — a bad trade for a screen whose whole job is reassurance. A
  /// backup from elsewhere is copied into the folder with any file manager,
  /// where it appears in the list below.
  Future<void> _restoreSaved(File file) => _run(() => _restoreFile(file));

  Future<void> _restoreFile(File file) async {
    final service = ref.read(backupServiceProvider);

    // Read before replacing. The user is about to lose everything currently in
    // the app, and is owed the date of what they are getting instead.
    final info = await service.inspect(file);
    if (!mounted) return;
    if (info == null || !info.hasDatabase) {
      _say('هذا الملف ليس نسخة احتياطية صالحة');
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('استعادة نسخة احتياطية'),
        content: Text(
          'النسخة بتاريخ ${_when(info.createdAt)}، وتحتوي على '
          '${info.people} حساباً.\n\n'
          'سيُستبدل كل ما في التطبيق الآن بمحتوى هذه النسخة. لا يمكن التراجع.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('استعادة'),
          ),
        ],
      ),
    );
    if (!(confirmed ?? false) || !mounted) return;

    final result = await service.restore(file);
    if (!mounted) return;

    switch (result) {
      case BackupRestore.unreadable:
        _say('تعذر قراءة هذه النسخة');
      case BackupRestore.tooNew:
        _say('هذه النسخة من إصدار أحدث من التطبيق — حدّث التطبيق أولاً');
      case BackupRestore.done:
        // Straight back to the ledger, which is already showing the restored
        // accounts. Seeing them is the only reassurance that means anything.
        ref
          ..invalidate(lastBackupProvider)
          ..invalidate(savedBackupsProvider);
        if (!mounted) return;
        Navigator.of(context).popUntil((route) => route.isFirst);
        _say('تمت استعادة النسخة');
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final last = ref.watch(lastBackupProvider).valueOrNull;
    // Three states, not two: still loading, readable, and unreadable. A null
    // value that has actually arrived means the folder could not be read — see
    // BackupService.saved — and that must not be drawn as "no backups".
    final savedAsync = ref.watch(savedBackupsProvider);
    final saved = savedAsync.valueOrNull ?? const <File>[];
    final unreadable = savedAsync.hasValue && savedAsync.value == null;
    final cadence =
        ref.watch(backupCadenceProvider).valueOrNull ?? BackupCadence.daily;
    final account = ref.watch(driveAccountProvider).valueOrNull;
    final driveFiles =
        ref.watch(driveBackupsProvider).valueOrNull ?? const <DriveFile>[];

    return Scaffold(
      appBar: AppBar(title: const Text('النسخ الاحتياطي')),
      body: ListView(
        padding: Insets.screen,
        children: [
          Text('نسخة من الدفتر', style: theme.textTheme.titleMedium),
          const SizedBox(height: Insets.xs),
          Text(
            'تشمل النسخة كل الحسابات والسجلات والصور المرفقة في ملف واحد، '
            'ويُحفظ في مجلد المستندات باسم ${BackupService.folderName}.',
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: Insets.md),
          // Says why the buttons below are dead, in the place the user is
          // already looking, rather than letting each one fail with its own
          // snackbar.
          if (_locked) ...[
            Card(
              color: theme.colorScheme.errorContainer,
              child: ListTile(
                leading: Icon(
                  Icons.lock_outline,
                  color: theme.colorScheme.onErrorContainer,
                ),
                title: Text(
                  'حفظ النسخ يحتاج تفعيلاً',
                  style: TextStyle(color: theme.colorScheme.onErrorContainer),
                ),
                subtitle: Text(
                  'يمكنك استعادة نسخة موجودة، أما إنشاء نسخة جديدة فيحتاج '
                  'النسخة الكاملة.',
                  style: TextStyle(color: theme.colorScheme.onErrorContainer),
                ),
                trailing: Icon(
                  Icons.chevron_left,
                  color: theme.colorScheme.onErrorContainer,
                ),
                onTap: _sendToActivation,
              ),
            ),
            const SizedBox(height: Insets.md),
          ],
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.history),
                  title: const Text('آخر نسخة'),
                  subtitle: Text(
                    last == null ? 'لم يتم إنشاء نسخة بعد' : _when(last),
                  ),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.save_alt),
                  title: const Text('حفظ نسخة الآن'),
                  subtitle: Text('على الجهاز'),
                  enabled: !_busy && !_locked,
                  onTap: _backUp,
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.share_outlined),
                  title: const Text('إرسال نسخة'),
                  subtitle: const Text('واتساب، تيليغرام، أو أي تطبيق آخر'),
                  enabled: !_busy && !_locked,
                  onTap: _share,
                ),
              ],
            ),
          ),
          if (_busy) ...[
            const SizedBox(height: Insets.lg),
            const Center(child: CircularProgressIndicator()),
          ],

          const SizedBox(height: Insets.xl),
          Text('Google Drive', style: theme.textTheme.titleMedium),
          const SizedBox(height: Insets.xs),
          Text(
            account == null
                ? 'نسخة في حسابك على Google، تبقى إذا ضاع الهاتف أو سُرق. '
                      'يصل التطبيق إلى مجلده وحده ولا يرى بقية ملفاتك.'
                : 'تُحفظ النسخ في مجلد ${DriveBackup.folderName} داخل '
                      'Google Drive، ويمكنك فتحه من أي متصفح.',
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: Insets.md),
          Card(
            child: Column(
              children: [
                if (account == null)
                  ListTile(
                    leading: const Icon(Icons.cloud_outlined),
                    title: const Text('الاتصال بحساب Google'),
                    subtitle: const Text('يحتاج إنترنت'),
                    enabled: !_busy,
                    onTap: _driveSignIn,
                  )
                else ...[
                  ListTile(
                    leading: const Icon(Icons.account_circle_outlined),
                    title: Text(account.email),
                    subtitle: const Text('متصل'),
                    trailing: TextButton(
                      onPressed: _busy ? null : _driveSignOut,
                      child: const Text('قطع الاتصال'),
                    ),
                  ),
                  const Divider(height: 1),
                  ListTile(
                    leading: const Icon(Icons.cloud_upload_outlined),
                    title: const Text('رفع نسخة إلى Drive'),
                    enabled: !_busy && !_locked,
                    onTap: _driveUpload,
                  ),
                  if (driveFiles.isNotEmpty) ...[
                    const Divider(height: 1),
                    for (final item in driveFiles.take(10)) ...[
                      ListTile(
                        leading: const Icon(Icons.cloud_download_outlined),
                        title: Text(
                          item.name,
                          style: theme.textTheme.bodyMedium,
                        ),
                        subtitle: Text(_bytes(item.bytes)),
                        enabled: !_busy,
                        onTap: () => _driveRestore(item),
                      ),
                      if (item != driveFiles.last) const Divider(height: 1),
                    ],
                  ],
                ],
              ],
            ),
          ),

          const SizedBox(height: Insets.xl),
          Text('النسخ التلقائي', style: theme.textTheme.titleMedium),
          const SizedBox(height: Insets.xs),
          Text(
            'تُحفظ النسخة عند فتح التطبيق إذا حان موعدها. لا يعمل النسخ '
            'التلقائي والتطبيق مغلق.',
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: Insets.md),
          Card(
            child: Column(
              children: [
                for (final option in BackupCadence.values) ...[
                  if (option != BackupCadence.values.first)
                    const Divider(height: 1),
                  ListTile(
                    // A filled tick on the chosen one and nothing on the rest:
                    // the same information a radio carries, without a control
                    // whose empty circles all read as "not set yet".
                    leading: Icon(
                      option == cadence
                          ? Icons.check_circle
                          : Icons.circle_outlined,
                      color: option == cadence
                          ? theme.colorScheme.primary
                          : theme.colorScheme.outlineVariant,
                    ),
                    title: Text(option.label),
                    subtitle: Text(option.description),
                    enabled: !_busy,
                    onTap: () => _setCadence(option),
                  ),
                ],
              ],
            ),
          ),

          const SizedBox(height: Insets.xl),
          Text('النسخ المحفوظة', style: theme.textTheme.titleMedium),
          const SizedBox(height: Insets.xs),
          Text(
            unreadable
                ? 'لا يستطيع التطبيق قراءة مجلد النسخ بدون إذن الوصول إلى '
                      'الملفات. قد تكون هناك نسخ محفوظة على هذا الجهاز لا تظهر هنا.'
                : saved.isEmpty
                ? 'لا توجد نسخ في المجلد. أنشئ نسخة، أو انسخ ملف نسخة إلى '
                      'مجلد ${BackupService.folderName} داخل المستندات ليظهر هنا.'
                : 'الأحدث أولاً. اضغط على نسخة لاستعادتها.',
            style: theme.textTheme.bodySmall,
          ),
          // The folder cannot be read. Offered as an action rather than left as
          // a sentence, because the person most likely to be looking at this
          // has just reinstalled and is trying to find their ledger.
          if (unreadable) ...[
            const SizedBox(height: Insets.md),
            Card(
              child: ListTile(
                leading: Icon(
                  Icons.folder_off_outlined,
                  color: theme.colorScheme.error,
                ),
                title: const Text('السماح بالوصول إلى الملفات'),
                subtitle: const Text('لعرض النسخ المحفوظة على هذا الجهاز'),
                enabled: !_busy,
                onTap: _requestFolderAccess,
              ),
            ),
          ],
          if (saved.isNotEmpty) ...[
            const SizedBox(height: Insets.md),
            Card(
              child: Column(
                children: [
                  for (final file in saved.take(10)) ...[
                    if (file != saved.first) const Divider(height: 1),
                    ListTile(
                      leading: const Icon(Icons.description_outlined),
                      title: Text(
                        file.uri.pathSegments.last,
                        style: theme.textTheme.bodyMedium,
                      ),
                      subtitle: Text(_size(file)),
                      enabled: !_busy,
                      onTap: () => _restoreSaved(file),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  static String _size(File file) =>
      _bytes(file.existsSync() ? file.lengthSync() : 0);

  static String _bytes(int bytes) {
    if (bytes < 1024) return '$bytes بايت';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).round()} كيلوبايت';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} ميغابايت';
  }
}

/// When a backup last completed.
final lastBackupProvider = FutureProvider<DateTime?>(
  (ref) => ref.watch(ledgerRepositoryProvider).lastBackupAt(),
);

/// How often the app backs itself up.
final backupCadenceProvider = FutureProvider<BackupCadence>(
  (ref) => ref.watch(ledgerRepositoryProvider).backupCadence(),
);

/// Backups already sitting in the folder, newest first.
/// Backups in the folder, or null when the folder cannot be read at all.
final savedBackupsProvider = FutureProvider<List<File>?>(
  (ref) => ref.watch(backupServiceProvider).saved(),
);
