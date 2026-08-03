import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'backup_schedule.dart';
import 'database.dart';
import 'ledger_repository.dart';

/// Makes and restores a copy of the whole ledger.
///
/// One artefact for every destination — the share sheet, a folder on Drive, a
/// card in a drawer. A backup that is a different thing depending on where it
/// went is two restore paths to get wrong.
///
/// ```
/// daftar-backup-2026-08-02-1430.zip
///   daftar.sqlite      the ledger
///   entry_images/…     every attached receipt
///   manifest.json      what this is and what it came from
/// ```
///
/// The images are in there because without them a restore comes back with
/// every receipt missing and no indication that anything was lost.
class BackupService {
  const BackupService(this._ref);

  /// Held rather than the database itself, because restoring *replaces* the
  /// database: a service holding one instance would go on talking to the file
  /// it had just thrown away.
  final Ref _ref;

  AppDatabase get _db => _ref.read(databaseProvider);
  LedgerRepository get _repository => _ref.read(ledgerRepositoryProvider);

  static const databaseEntry = AppDatabase.fileName;
  static const imagesFolder = 'entry_images';
  static const manifestEntry = 'manifest.json';

  /// The format of the archive itself, not of the database inside it.
  ///
  /// Bumped only if the *shape* of the zip changes — a reader that understands
  /// version 1 can still read a version 1 archive written by a much later app.
  static const formatVersion = 1;

  /// Writes a backup and returns the file.
  ///
  /// Written to a temporary directory, because where it should end up is the
  /// caller's business: shared, uploaded, or copied somewhere the user chose.
  Future<File> create() async {
    // Drift runs in WAL mode, so the newest writes may still be sitting in the
    // sidecar rather than the database file. Copying without this produces a
    // backup silently missing the last few entries — the worst possible defect
    // in a backup, because it looks like it worked.
    await _db.customStatement('PRAGMA wal_checkpoint(TRUNCATE)');

    final archive = Archive();
    final documents = await getApplicationDocumentsDirectory();

    final database = File(p.join(documents.path, AppDatabase.fileName));
    if (database.existsSync()) {
      final bytes = await database.readAsBytes();
      archive.addFile(ArchiveFile(databaseEntry, bytes.length, bytes));
    }

    final images = Directory(p.join(documents.path, imagesFolder));
    if (images.existsSync()) {
      for (final entity in images.listSync()) {
        if (entity is! File) continue;
        final bytes = await entity.readAsBytes();
        archive.addFile(
          ArchiveFile(
            '$imagesFolder/${p.basename(entity.path)}',
            bytes.length,
            bytes,
          ),
        );
      }
    }

    final manifest = utf8.encode(jsonEncode(await _manifest()));
    archive.addFile(ArchiveFile(manifestEntry, manifest.length, manifest));

    final zipped = ZipEncoder().encode(archive);
    final out = File(p.join((await getTemporaryDirectory()).path, fileName()));
    await out.writeAsBytes(zipped);

    // Deliberately does not record a backup as taken. This file is in a
    // temporary directory: it becomes a backup when it is copied somewhere
    // that survives, or handed to an app that accepts it, and recording it
    // here would date "آخر نسخة" from an attempt that went on to fail.
    return out;
  }

  /// The folder backups are filed in, on the shared storage every file manager
  /// can see.
  ///
  /// `Documents/` rather than the app's own directory: private storage is
  /// deleted with the app, which makes it exactly the wrong place for the copy
  /// that exists in case the app is gone. ASCII rather than Arabic, because
  /// this string ends up as a path on whatever filesystem the phone or its SD
  /// card happens to use.
  static const folderName = 'Daftar_Hisabat';

  /// Writes a backup into `Documents/Daftar_Hisabat/`, without asking where.
  ///
  /// A backup that has to be filed by hand every time is one that stops
  /// happening. This is the routine path — same file, same contents, no
  /// dialog — and it is what an automatic daily backup will call.
  ///
  /// Returns the file, or null when shared storage cannot be written to. The
  /// caller is expected to have obtained permission first; this does not ask,
  /// because a service that raises a system dialog is one that cannot be run
  /// from a scheduler.
  Future<File?> saveToDocuments() async {
    final directory = await documentsFolder();
    if (directory == null) return null;

    final source = await create();
    final destination = File(p.join(directory.path, p.basename(source.path)));
    try {
      await source.copy(destination.path);
    } on FileSystemException {
      // Creating the folder can succeed where writing into it fails: on
      // Android 11 and later a scoped grant is enough for the first and not
      // the second. Reported as "could not write" rather than thrown, because
      // the caller's answer to that is to ask for permission and try again.
      return null;
    }

    // Recorded here rather than in create(), because this is the point at which
    // a copy of the ledger exists somewhere it will still be tomorrow.
    await _repository.setLastBackupAt(DateTime.now());
    return destination;
  }

  /// Takes a backup if the user's chosen cadence says one is owed.
  ///
  /// Called when the app opens and when it returns to the foreground; there is
  /// no background scheduler, for the reasons set out on [BackupCadence].
  ///
  /// Never raises a permission dialog. This runs unprompted, and a system
  /// dialog appearing over the ledger for a reason the user did not initiate is
  /// one they dismiss without reading. When permission is missing it reports
  /// [ScheduledBackup.blocked] and leaves the asking to a screen the user
  /// walked into on purpose.
  Future<ScheduledBackup> runIfDue() async {
    // A copy that has run out of free entries takes no backups at all, on a
    // schedule or otherwise. Silently: the ledger already carries a sheet
    // saying activation is needed, and a second announcement on every launch
    // would be nagging about something the user has already been told.
    if (await _repository.isReadOnly()) return ScheduledBackup.notDue;

    final cadence = await _repository.backupCadence();
    if (!cadence.isAutomatic) return ScheduledBackup.notDue;

    final attempted = await _repository.lastBackupAttemptAt();
    final succeeded = await _repository.lastBackupAt();

    // Never on the first launch. A brand-new install has an empty ledger, has
    // never been asked for file access, and has nothing worth copying — so the
    // old behaviour was to open the app for the first time and be told at once
    // that the backup failed. This starts the clock instead: the first
    // automatic backup falls due a day later, by which point there is something
    // in the ledger and the user has had a reason to visit the backup screen.
    if (attempted == null && succeeded == null) {
      await _repository.setLastBackupAttemptAt(DateTime.now());
      return ScheduledBackup.notDue;
    }

    // Nothing recorded yet: a zip of an empty ledger is not worth writing, and
    // not worth a message about either.
    if (await _repository.entriesCreated() == 0) return ScheduledBackup.notDue;

    // Measured from the last attempt, falling back to the last success for a
    // ledger that predates this setting.
    if (!cadence.isDue(attempted ?? succeeded)) return ScheduledBackup.notDue;

    // Stamped before the work, and whether or not it succeeds. A backup that
    // fails every time — permission withdrawn, storage full — should be retried
    // on the next cadence and complained about once, not attempted and
    // complained about on every single launch.
    await _repository.setLastBackupAttemptAt(DateTime.now());

    final file = await saveToDocuments();
    if (file != null) return ScheduledBackup.saved;

    // Silent when no backup has ever worked. The app never asks for file access
    // on its own — that belongs to the backup screen, where the user went on
    // purpose — so on a phone that has simply never been set up, "تعذّر الحفظ"
    // is a complaint about something the user was never offered.
    return succeeded == null ? ScheduledBackup.notDue : ScheduledBackup.blocked;
  }

  /// The backups folder, made if it is not there, or null if shared storage is
  /// out of reach.
  Future<Directory?> documentsFolder() async {
    for (final root in const [
      // Hard-coded because there is no API that returns it:
      // getExternalStorageDirectory() answers with the app's *private* external
      // directory, which is deleted along with the app and is therefore the one
      // place a backup must not live.
      '/storage/emulated/0/Documents',
      '/sdcard/Documents',
      // Not every device ships a Documents folder — a fresh Android image
      // often has none — so Download, which every device does have, is the
      // fallback rather than giving up.
      '/storage/emulated/0/Download',
      '/sdcard/Download',
    ]) {
      final folder = Directory(p.join(root, folderName));
      try {
        // Created without checking whether the parent exists first. It may not:
        // Documents is made on demand on most devices, and the earlier version
        // of this skipped straight past a perfectly writable location because
        // the folder above it had never been used.
        if (!folder.existsSync()) await folder.create(recursive: true);
        return folder;
      } catch (_) {
        // No permission yet, or a read-only volume. Try the next candidate.
        continue;
      }
    }
    return null;
  }

  /// Every backup already in the folder, newest first.
  ///
  /// So restoring is a list to choose from rather than a hunt through a file
  /// picker for a name the user has to recognise.
  ///
  /// **Null means the folder could not be read**, which is not the same as it
  /// being empty and must never be shown as though it were. Without file access
  /// — a fresh install, a reinstall after losing the phone — every backup on
  /// the device is invisible to the app, and reporting "لا توجد نسخ" to someone
  /// who has just reinstalled and is looking for their ledger is the worst
  /// answer this screen could give.
  Future<List<File>?> saved() async {
    final folder = await documentsFolder();
    if (folder == null) return null;
    try {
      final files =
          folder
              .listSync()
              .whereType<File>()
              .where((f) => f.path.endsWith('.zip'))
              .toList()
            ..sort((a, b) => b.path.compareTo(a.path));
      return files;
    } on FileSystemException {
      // The folder exists but cannot be listed — the same situation as not
      // reaching it at all, and reported the same way.
      return null;
    }
  }

  /// What the file is called when it lands somewhere.
  ///
  /// Dated and to the minute: these accumulate in a Drive folder, and "which
  /// one is the newest" has to be answerable by looking at the names.
  static String fileName([DateTime? at]) {
    final when = at ?? DateTime.now();
    String two(int value) => value.toString().padLeft(2, '0');
    return 'daftar-backup-${when.year}-${two(when.month)}-${two(when.day)}'
        '-${two(when.hour)}${two(when.minute)}.zip';
  }

  Future<Map<String, Object?>> _manifest() async => {
    'formatVersion': formatVersion,
    // What the database inside needs to be opened by. A backup from a later
    // app has tables this one has never heard of.
    'schemaVersion': _db.schemaVersion,
    'createdAt': DateTime.now().toIso8601String(),
    // Carried so a restore cannot hand back allowance that has been used. See
    // LedgerRepository.raiseEntriesCreated.
    'entriesCreated': await _repository.entriesCreated(),
    // For the user's own reassurance when choosing between two files.
    'people': (await _repository.listPeople()).length,
  };

  /// Reads a backup's manifest without unpacking anything else.
  ///
  /// So the app can say what a file holds, and refuse it, before replacing a
  /// ledger with it.
  Future<BackupInfo?> inspect(File file) async {
    try {
      final archive = ZipDecoder().decodeBytes(await file.readAsBytes());
      final entry = archive.findFile(manifestEntry);
      if (entry == null) return null;
      final manifest =
          jsonDecode(utf8.decode(entry.content as List<int>))
              as Map<String, Object?>;

      return BackupInfo(
        formatVersion: (manifest['formatVersion'] as num?)?.toInt() ?? 0,
        schemaVersion: (manifest['schemaVersion'] as num?)?.toInt() ?? 0,
        createdAt:
            DateTime.tryParse(manifest['createdAt'] as String? ?? '') ??
            DateTime.fromMillisecondsSinceEpoch(0),
        entriesCreated: (manifest['entriesCreated'] as num?)?.toInt() ?? 0,
        people: (manifest['people'] as num?)?.toInt() ?? 0,
        hasDatabase: archive.findFile(databaseEntry) != null,
      );
    } catch (_) {
      // Not a backup, or a damaged one. Both are "cannot read this", and the
      // difference is of no use to the person holding the phone.
      return null;
    }
  }

  /// Replaces the ledger with the contents of [file].
  ///
  /// Everything currently in the app is overwritten. There is no merge: two
  /// ledgers that have both moved on cannot be reconciled without conflict
  /// rules this app does not have, and a half-merge of somebody's receivables
  /// is worse than either version of them.
  ///
  /// The app does not restart afterwards. The database is closed, the file
  /// replaced, and [databaseProvider] invalidated — which disposes the old
  /// connection and has every screen watching it rebuild against the new one.
  /// Asking someone to kill and reopen an app is asking them to trust that
  /// their ledger survived, at the exact moment they have least reason to.
  Future<BackupRestore> restore(File file) async {
    final info = await inspect(file);
    if (info == null || !info.hasDatabase) return BackupRestore.unreadable;
    if (info.formatVersion > formatVersion) return BackupRestore.tooNew;
    // A database from a later schema has columns and tables this build does
    // not know about. Drift would open it and then fail on the first query.
    if (info.schemaVersion > _db.schemaVersion) return BackupRestore.tooNew;

    // Read before the database is replaced. A restore that brings an older
    // subscription number back leaves the one this install generated behind as
    // a row in the panel that will never update again; reporting it once lets
    // the panel drop it. See SettingKeys.replacedLicenceId.
    final previousLicenceId = await _repository.licenceId();

    final archive = ZipDecoder().decodeBytes(await file.readAsBytes());
    final documents = await getApplicationDocumentsDirectory();

    // The count goes in before the data does. If the write fails halfway, the
    // ledger is in a bad way but the allowance has not been handed back.
    await _repository.raiseEntriesCreated(info.entriesCreated);

    final images = Directory(p.join(documents.path, imagesFolder));
    if (images.existsSync()) await images.delete(recursive: true);
    await images.create(recursive: true);

    var replaced = false;
    for (final entry in archive.files) {
      if (!entry.isFile) continue;
      final data = entry.content as List<int>;

      if (entry.name == databaseEntry) {
        // Closed first: SQLite must not have the file open underneath while it
        // is replaced, and the sidecars belong to the database being thrown
        // away rather than the one arriving.
        await _db.close();
        for (final suffix in const ['', '-wal', '-shm']) {
          final old = File(
            p.join(documents.path, '${AppDatabase.fileName}$suffix'),
          );
          if (old.existsSync()) await old.delete();
        }
        await File(
          p.join(documents.path, AppDatabase.fileName),
        ).writeAsBytes(data);
        replaced = true;
      } else if (entry.name.startsWith('$imagesFolder/')) {
        await File(
          p.join(documents.path, imagesFolder, p.basename(entry.name)),
        ).writeAsBytes(data);
      }
    }

    // Throws away the closed connection and everything computed from it. The
    // next read builds a fresh AppDatabase, which opens the file that has just
    // arrived and migrates it if it is older than this build; every provider
    // watching it recomputes on its own.
    if (replaced) {
      _ref.invalidate(databaseProvider);

      // Written into the *restored* database — the old one is gone. Only when
      // the number actually changed: restoring one's own backup onto the same
      // install is the ordinary case and leaves nothing behind to clean up.
      final restoredLicenceId = await _repository.licenceId();
      if (restoredLicenceId != previousLicenceId) {
        await _repository.setReplacedLicenceId(previousLicenceId);
      }
    }

    return BackupRestore.done;
  }
}

/// What a backup file says about itself.
class BackupInfo {
  const BackupInfo({
    required this.formatVersion,
    required this.schemaVersion,
    required this.createdAt,
    required this.entriesCreated,
    required this.people,
    required this.hasDatabase,
  });

  final int formatVersion;
  final int schemaVersion;
  final DateTime createdAt;
  final int entriesCreated;
  final int people;

  /// False for an archive that carries images and a manifest but no ledger —
  /// which is a file that would restore to an empty app.
  final bool hasDatabase;
}

/// What an unprompted, scheduled backup did.
enum ScheduledBackup {
  /// Nothing owed: manual, or the interval has not elapsed. Says nothing to the
  /// user, which is almost every launch.
  notDue,

  /// Written to the backups folder.
  saved,

  /// Due, attempted, and refused by the filesystem — almost always because file
  /// access has not been granted. Worth telling the user about: the difference
  /// between a backup that runs and one that only appears to is invisible until
  /// the day it matters.
  blocked,
}

/// How a restore ended.
enum BackupRestore {
  /// Done, and live. The app is already reading the restored ledger.
  done,

  /// Not a backup this app can read.
  unreadable,

  /// Written by a later version of the app. Refused rather than attempted:
  /// opening a newer schema fails at the first query, by which point the old
  /// ledger has already been replaced.
  tooNew,
}

// Deliberately does not watch the database: this is the one service that
// outlives it. Watching would rebuild the service the moment it invalidated
// the provider, halfway through its own restore.
final backupServiceProvider = Provider<BackupService>(BackupService.new);
