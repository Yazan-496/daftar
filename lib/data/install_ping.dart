import 'dart:convert';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kDebugMode, kProfileMode;
import 'package:flutter/services.dart'
    show MethodChannel, MissingPluginException, PlatformException;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../core/licence.dart';
import 'ledger_repository.dart';

/// Tells the panel this copy exists.
///
/// Without it there is no way to know anyone installed the app at all: the
/// ledger never leaves the phone, and a shopkeeper in another city has no
/// reason to make contact until the free allowance runs out — by which point he
/// is already stopped and annoyed. This says "I am here, and I am at 94 of
/// 100", which is what turns a support request into a message sent before it
/// was needed.
///
/// **What is sent, in full:** the subscription number the app already shows the
/// user on the activation screen; the app's version, build type and Android
/// version; the handset's ANDROID_ID and model name; the Google address the
/// user themselves connected for Drive, if any; whether the copy is activated;
/// and the lifetime entry count against the free limit.
///
/// Nothing about the ledger. No customer names, no amounts, no accounts, no
/// phone number and no IMEI. A leak of the panel must not be a leak of
/// anybody's debts.
///
/// The device id is there so a reinstall does not look like a second customer:
/// ANDROID_ID survives one, the subscription number does not. It is scoped to
/// this app's signing key, so it cannot be matched against any other app's
/// records, and it does not decide anything — activation is still verified
/// against the subscription number alone.
///
/// **It never blocks and never fails loudly.** No network, a blocked host, a
/// Worker that is down — all of them mean the app carries on exactly as it does
/// offline, which is most of the time in the country this is written for. It is
/// a report, never a permission: the licence is verified on the device and this
/// call has no say in whether the app runs.
class InstallPing {
  InstallPing(this._ref);

  final Ref _ref;

  /// One attempt per launch, however many times the app is resumed.
  var _triedThisLaunch = false;

  /// Where the panel lives. Empty in a build that was not given one, and then
  /// nothing is ever sent — which is also how a build for someone who does not
  /// want this is made.
  static const endpoint = String.fromEnvironment(
    'PANEL_URL',
    defaultValue: 'https://daftar-panel.yazan-adanof.workers.dev',
  );

  /// Once a day is enough to answer "still in use?" and cheap enough to be
  /// invisible on a metered connection.
  static const _interval = Duration(days: 1);

  static const _timeout = Duration(seconds: 8);

  /// Which kind of build this is.
  ///
  /// Worth reporting because it separates the developer's own phone and a
  /// tester's from a real customer's, and because a debug build behaves
  /// differently enough — slower, different signing key, different free limit —
  /// that a bug report from one is a different report.
  static String get buildMode {
    if (kDebugMode) return 'debug';
    if (kProfileMode) return 'profile';
    return 'release';
  }

  /// The Android version the app is running on, as an API level.
  ///
  /// The one number that explains most platform-specific reports: file access
  /// changed at 30, notifications at 33. Read from the operating system itself
  /// rather than through a plugin.
  static String get platform => Platform.isAndroid
      ? 'android ${Platform.operatingSystemVersion}'
      : Platform.operatingSystem;

  static const _device = MethodChannel('sy.daftar.hisabat/device');

  /// The handset's own identifier and name, or empty strings where they cannot
  /// be read. See MainActivity.kt.
  ///
  /// Read once per launch: it cannot change while the app is running, and the
  /// channel round trip is not free.
  static Map<String, String>? _cachedDevice;

  static Future<Map<String, String>> device() async {
    final cached = _cachedDevice;
    if (cached != null) return cached;
    try {
      final info = await _device.invokeMapMethod<String, dynamic>('info');
      return _cachedDevice = {
        'id': '${info?['id'] ?? ''}',
        'name': '${info?['name'] ?? ''}',
      };
    } on PlatformException {
      return _cachedDevice = const {'id': '', 'name': ''};
    } on MissingPluginException {
      return _cachedDevice = const {'id': '', 'name': ''};
    }
  }

  Future<void> sendIfDue() async {
    if (endpoint.isEmpty || _triedThisLaunch) return;

    final repository = _ref.read(ledgerRepositoryProvider);
    final last = await repository.lastPingAt();
    if (last != null && DateTime.now().difference(last) < _interval) return;

    // Once per launch, whatever happens next. That is the whole of the
    // throttle for a report that has never got through: the timestamp is
    // written only on success, so a phone that was offline — or a panel that
    // was not finished being set up — tries again next time the app opens
    // rather than going quiet for a day over a failure nobody saw.
    _triedThisLaunch = true;

    // A number this ledger used to have, if a restore replaced it. Sent once
    // so the panel can drop the row the fresh install left behind.
    final replaced = await repository.replacedLicenceId();
    final handset = await device();

    try {
      final response = await http
          .post(
            Uri.parse('$endpoint/api/hello'),
            headers: const {'content-type': 'application/json'},
            body: jsonEncode({
              'licenceId': await repository.licenceId(),
              'replacesLicenceId': ?replaced,
              'version': Limits.appVersion,
              'buildMode': buildMode,
              'platform': platform,
              'deviceId': handset['id'],
              'deviceName': handset['name'],
              // Only ever what the user themselves connected for Drive, and
              // only to stop the same person appearing twice. Never used to
              // find them anywhere else.
              'googleEmail': await repository.driveEmail() ?? '',
              'activated': await repository.isActivated(),
              'entries': await repository.entriesCreated(),
              'freeLimit': Limits.freeEntries,
            }),
          )
          .timeout(_timeout);

      // Only a report the panel actually accepted resets the clock.
      if (response.statusCode >= 200 && response.statusCode < 300) {
        await repository.setLastPingAt(DateTime.now());
        // Told once, and only once it has been heard.
        if (replaced != null) await repository.setReplacedLicenceId(null);
      }
    } catch (_) {
      // Deliberately silent. Nothing about this is worth a message to a
      // shopkeeper, and nothing about it should ever reach the UI.
    }
  }
}

final installPingProvider = Provider<InstallPing>(InstallPing.new);
