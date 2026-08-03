import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/backup_service.dart';
import '../../data/drive_backup.dart';
import '../../data/install_ping.dart';
import '../backup_screen.dart';

/// Runs the scheduled backup, and says so when it does.
///
/// Wraps the app rather than living on a screen, because the moment a backup is
/// owed is when the app is opened — not when the user happens to visit the
/// backup page. Checked again on returning to the foreground, for a phone that
/// keeps the app alive for days at a time.
///
/// It tells the user afterwards, briefly. A backup arrangement whose only
/// evidence is a setting that says "يومي" will be believed for months and then
/// found never to have run; one that shows itself working needs no faith. The
/// message is deliberately a snackbar and not a system notification: this runs
/// while the app is open and on screen, and a notification for something the
/// user is currently looking at is noise. A true system notification would mean
/// a background scheduler, another native plugin, and a permission on Android
/// 13 and later — none of which would make the backup itself any more likely to
/// have happened.
class AutoBackup extends ConsumerStatefulWidget {
  const AutoBackup({super.key, required this.child});

  final Widget child;

  /// Held off until the splash has lifted. The work itself is fast enough to
  /// finish underneath it, and a message that appears behind the splash screen
  /// is a message nobody sees.
  static const _afterLaunch = Duration(seconds: 4);

  @override
  ConsumerState<AutoBackup> createState() => _AutoBackupState();
}

class _AutoBackupState extends ConsumerState<AutoBackup>
    with WidgetsBindingObserver {
  /// Guards against two checks overlapping — a resume arriving while the launch
  /// check is still zipping — which would write two backups a second apart.
  var _running = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    Future<void>.delayed(AutoBackup._afterLaunch, _check);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _check();
  }

  Future<void> _check() async {
    if (_running || !mounted) return;
    _running = true;
    try {
      // Shares this widget's launch-and-resume hook rather than adding a second
      // lifecycle observer for one fire-and-forget request. It reports nothing
      // about the ledger and never blocks — see InstallPing.
      unawaited(ref.read(installPingProvider).sendIfDue());

      final result = await ref.read(backupServiceProvider).runIfDue();

      // Drive is tried on every check, not only when a backup was just taken:
      // an upload that failed for want of a network is owed until it goes, and
      // this is the moment the app has come back to life and may have one.
      final drive = await ref
          .read(driveBackupProvider)
          .uploadIfOwed(justSaved: result == ScheduledBackup.saved);

      if (!mounted) return;
      if (result == ScheduledBackup.notDue && drive != DriveResult.done) return;

      ref
        ..invalidate(lastBackupProvider)
        ..invalidate(savedBackupsProvider)
        ..invalidate(driveBackupsProvider);
      _announce(result, drive);
    } catch (_) {
      // A backup that could not be taken must never take the app down with it.
      // The date on the backup screen still reads as old, which is the honest
      // signal and the one the user can act on.
    } finally {
      _running = false;
    }
  }

  void _announce(ScheduledBackup result, DriveResult? drive) {
    final messenger = ScaffoldMessenger.of(context);
    messenger.clearSnackBars();

    switch (result) {
      case ScheduledBackup.notDue:
        // Nothing was due, so the only reason to be here is that a backup owed
        // to Drive from an earlier, offline attempt has finally gone up.
        if (drive == DriveResult.done) {
          messenger.showSnackBar(
            SnackBar(
              content: const Text('تم رفع النسخة المؤجلة إلى Google Drive'),
              action: SnackBarAction(label: 'عرض', onPressed: _openBackups),
            ),
          );
        }
        return;
      case ScheduledBackup.saved:
        messenger.showSnackBar(
          SnackBar(
            // Says where the copy actually is. "تم الحفظ" alone, on a phone
            // that failed to reach Drive, would be read as "it is safe in the
            // cloud" by the one user who most needs to know it is not.
            content: Text(switch (drive) {
              DriveResult.done => 'تم حفظ نسخة احتياطية ورفعها إلى Drive',
              DriveResult.failed =>
                'تم حفظ نسخة على الجهاز — سترفع إلى Drive عند توفر الإنترنت',
              _ => 'تم حفظ نسخة احتياطية تلقائياً',
            }),
            action: SnackBarAction(label: 'عرض', onPressed: _openBackups),
          ),
        );
      case ScheduledBackup.blocked:
        // Longer, and worded as a problem rather than a notice. This is the
        // case where the user believes they are protected and are not.
        messenger.showSnackBar(
          SnackBar(
            content: const Text(
              'تعذّر حفظ النسخة التلقائية — التطبيق يحتاج إذن الوصول إلى الملفات',
            ),
            duration: const Duration(seconds: 8),
            action: SnackBarAction(label: 'معالجة', onPressed: _openBackups),
          ),
        );
    }
  }

  void _openBackups() => Navigator.of(
    context,
  ).push(MaterialPageRoute<void>(builder: (_) => const BackupScreen()));

  @override
  Widget build(BuildContext context) => widget.child;
}
