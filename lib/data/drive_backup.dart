import 'dart:io';

import 'package:extension_google_sign_in_as_googleapis_auth/extension_google_sign_in_as_googleapis_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:googleapis/drive/v3.dart' as drive;
import 'package:googleapis_auth/googleapis_auth.dart' show AuthClient;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'backup_service.dart';
import 'ledger_repository.dart';

/// The same backup, kept in the user's own Google Drive.
///
/// A third destination, not a replacement. The folder on the phone survives the
/// app being uninstalled; Drive survives the phone being lost, stolen or sold —
/// which is the failure the folder cannot help with. Both write the identical
/// archive, so a restore does not care where the file came from.
///
/// The scope is `drive.file` and nothing wider: per-file access to what this
/// app itself created. The app cannot read anything else in the user's Drive,
/// which is both the right level of access and the reason this needs no
/// verification from Google.
///
/// The folder is an ordinary visible folder in My Drive rather than the hidden
/// application data folder. A backup the user cannot see, copy or hand to
/// somebody else is a backup they do not really have.
class DriveBackup {
  DriveBackup(this._ref);

  final Ref _ref;

  static const scopes = <String>[drive.DriveApi.driveFileScope];

  /// The same name as the folder on the phone, so the two are recognisably the
  /// same thing.
  static const folderName = BackupService.folderName;

  static const _folderMimeType = 'application/vnd.google-apps.folder';

  /// The **Web application** OAuth client id from the same Google Cloud project.
  ///
  /// Android needs this, despite the app itself being registered as an Android
  /// client. Sign-in on Android now goes through Credential Manager, which
  /// authenticates against a *server* client and hands back a token minted for
  /// it; the Android client entry only proves the app is who it says it is.
  /// Without it `authenticate()` fails the moment it is called — no chooser, no
  /// error on screen, just a sheet that never opens.
  ///
  /// Not a secret. Client ids are public by design; the Android client's
  /// package name and signing fingerprint are what actually gate the request.
  static const serverClientId = String.fromEnvironment(
    'GOOGLE_SERVER_CLIENT_ID',
  );

  /// Sign-in must be initialised once per process, before anything else touches
  /// it. Held as the future rather than a flag so two callers racing on startup
  /// wait on one initialisation instead of starting two.
  static Future<void>? _initialization;

  static Future<void> _ready() =>
      _initialization ??= GoogleSignIn.instance.initialize(
        serverClientId: serverClientId.isEmpty ? null : serverClientId,
      );

  /// Raised instead of letting sign-in fail silently on a build that was never
  /// given a server client id.
  static void _requireServerClientId() {
    if (serverClientId.isNotEmpty) return;
    throw StateError(
      'لم يُضبط معرّف عميل الويب لهذه النسخة.\n'
      'أنشئ OAuth client من نوع Web application في Google Cloud، ثم ابنِ '
      'بـ --dart-define=GOOGLE_SERVER_CLIENT_ID=...',
    );
  }

  /// The account already signed in, without prompting for anything.
  ///
  /// Returns null when nobody is signed in — which is not an error, and is the
  /// state the app is in until the user chooses otherwise.
  Future<GoogleSignInAccount?> account() async {
    await _ready();
    // The platform returns a null *future*, not a future of null, when it has
    // nothing to offer without interaction.
    return GoogleSignIn.instance.attemptLightweightAuthentication() ??
        Future<GoogleSignInAccount?>.value();
  }

  /// Signs in, showing the account chooser. Null if the user backed out.
  Future<GoogleSignInAccount?> signIn() async {
    _requireServerClientId();
    await _ready();
    try {
      return await GoogleSignIn.instance.authenticate(scopeHint: scopes);
    } on GoogleSignInException catch (error) {
      // Backing out of the chooser is a decision, not a failure, and must not
      // be reported as one.
      if (error.code == GoogleSignInExceptionCode.canceled) return null;
      rethrow;
    }
  }

  Future<void> signOut() async {
    await _ready();
    await GoogleSignIn.instance.signOut();
  }

  /// An authorised Drive connection, or null when there is nobody to authorise.
  ///
  /// [interactive] false means "only if it can be done in silence" — used for
  /// listing, which happens as a side effect of opening the screen. A consent
  /// dialog raised by a screen merely being looked at is one the user dismisses
  /// without reading.
  Future<_Connection?> _connect({required bool interactive}) async {
    final signedIn = await account() ?? (interactive ? await signIn() : null);
    if (signedIn == null) return null;

    final client = signedIn.authorizationClient;
    var granted = await client.authorizationForScopes(scopes);
    if (granted == null) {
      if (!interactive) return null;
      granted = await client.authorizeScopes(scopes);
    }

    final http = granted.authClient(scopes: scopes);
    return _Connection(drive.DriveApi(http), http);
  }

  /// The backups folder in My Drive, made if it is not there yet.
  Future<String> _folder(drive.DriveApi api) async {
    final found = await api.files.list(
      q:
          "mimeType='$_folderMimeType' and name='$folderName' "
          'and trashed=false',
      $fields: 'files(id)',
      spaces: 'drive',
    );
    final existing = found.files;
    if (existing != null && existing.isNotEmpty && existing.first.id != null) {
      return existing.first.id!;
    }

    final created = await api.files.create(
      drive.File()
        ..name = folderName
        ..mimeType = _folderMimeType,
      $fields: 'id',
    );
    return created.id!;
  }

  /// Writes the current ledger to Drive, signing in if it has to.
  Future<DriveResult> upload() => _upload(interactive: true);

  /// The same, but only if it can be done without a single dialog.
  ///
  /// What the scheduler calls. An upload that happens on its own must never
  /// raise a sign-in sheet or a consent screen over whatever the user was
  /// doing; if it cannot be done in silence it is not done at all, and is left
  /// owed until the next time.
  Future<DriveResult> uploadSilently() => _upload(interactive: false);

  Future<DriveResult> _upload({required bool interactive}) async {
    final connection = await _connect(interactive: interactive);
    if (connection == null) return DriveResult.notSignedIn;

    try {
      final source = await _ref.read(backupServiceProvider).create();
      final folder = await _folder(connection.api);
      final length = await source.length();

      await connection.api.files.create(
        drive.File()
          ..name = p.basename(source.path)
          ..parents = <String>[folder],
        uploadMedia: drive.Media(source.openRead(), length),
        $fields: 'id',
      );

      // Recorded only now. Drive is a place the copy survives the phone, which
      // is exactly what "آخر نسخة" is claiming when it shows a date.
      await _ref.read(ledgerRepositoryProvider).setLastBackupAt(DateTime.now());
      return DriveResult.done;
    } catch (_) {
      // No network, a revoked authorisation, a full Drive. All of them mean the
      // same thing to the person holding the phone: it did not go.
      return DriveResult.failed;
    } finally {
      connection.close();
    }
  }

  /// Sends up whatever Drive is still owed, quietly.
  ///
  /// [justSaved] is true when a scheduled backup has only now been written, so
  /// a fresh copy is owed. Otherwise this only acts on a debt left over from an
  /// earlier attempt that could not reach the network.
  ///
  /// Returns null when nothing was owed, which is the ordinary case and says
  /// nothing to the user.
  Future<DriveResult?> uploadIfOwed({required bool justSaved}) async {
    final repository = _ref.read(ledgerRepositoryProvider);
    // Unactivated copies do not back up anywhere, Drive included. The debt is
    // left standing rather than cleared, so activating later sends up what was
    // owed instead of waiting for the next cadence.
    if (await repository.isReadOnly()) return null;

    final owed = justSaved || await repository.driveUploadPending();
    if (!owed) return null;

    final result = await uploadSilently();
    switch (result) {
      case DriveResult.done:
        await repository.setDriveUploadPending(false);
      case DriveResult.notSignedIn:
        // Drive is not set up on this phone. Carrying a debt to an account that
        // does not exist would mean retrying on every launch, forever.
        await repository.setDriveUploadPending(false);
      case DriveResult.failed:
        // Offline, most likely. Kept owed so the next launch with a network
        // sends it — the whole point of writing this down rather than holding
        // it in memory.
        await repository.setDriveUploadPending(true);
    }
    return result;
  }

  /// Backups already in the Drive folder, newest first.
  ///
  /// Empty when signed out or unreachable — the screen distinguishes those by
  /// whether an account is signed in, not by this list.
  Future<List<DriveFile>> list() async {
    final connection = await _connect(interactive: false);
    if (connection == null) return const [];

    try {
      final folder = await _folder(connection.api);
      final result = await connection.api.files.list(
        q: "'$folder' in parents and trashed=false",
        // The file name carries the date to the minute, so sorting by name
        // sorts by age — the same assumption the folder on the phone makes.
        orderBy: 'name desc',
        $fields: 'files(id,name,size)',
        spaces: 'drive',
      );

      return [
        for (final file in result.files ?? const <drive.File>[])
          if (file.id != null && file.name != null)
            DriveFile(
              id: file.id!,
              name: file.name!,
              bytes: int.tryParse(file.size ?? '') ?? 0,
            ),
      ];
    } catch (_) {
      return const [];
    } finally {
      connection.close();
    }
  }

  /// Fetches one backup to a temporary file, ready for [BackupService.restore].
  Future<File?> download(DriveFile item) async {
    final connection = await _connect(interactive: true);
    if (connection == null) return null;

    try {
      final media =
          await connection.api.files.get(
                item.id,
                downloadOptions: drive.DownloadOptions.fullMedia,
              )
              as drive.Media;

      final out = File(p.join((await getTemporaryDirectory()).path, item.name));
      final sink = out.openWrite();
      await media.stream.pipe(sink);
      return out;
    } catch (_) {
      return null;
    } finally {
      connection.close();
    }
  }
}

/// A Drive connection and the HTTP client underneath it, so the client is
/// closed rather than left holding a socket after every upload.
class _Connection {
  _Connection(this.api, this._http);

  final drive.DriveApi api;
  final AuthClient _http;

  void close() => _http.close();
}

/// One backup sitting in the Drive folder.
class DriveFile {
  const DriveFile({required this.id, required this.name, required this.bytes});

  final String id;
  final String name;
  final int bytes;
}

/// How a Drive operation ended.
enum DriveResult {
  done,

  /// Nobody signed in, or the sign-in was backed out of. Not an error.
  notSignedIn,

  /// Reached Drive and failed, or never reached it at all.
  failed,
}

final driveBackupProvider = Provider<DriveBackup>(DriveBackup.new);

/// The signed-in Google account, or null.
final driveAccountProvider = FutureProvider<GoogleSignInAccount?>(
  (ref) => ref.watch(driveBackupProvider).account(),
);

/// Backups in the Drive folder, newest first.
final driveBackupsProvider = FutureProvider<List<DriveFile>>(
  (ref) => ref.watch(driveBackupProvider).list(),
);
