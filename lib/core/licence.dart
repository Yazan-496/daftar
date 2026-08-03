/// Everything the free/pro split depends on, in one file.
///
/// The app is free up to `Limits.freeEntries` entries and then becomes
/// **read-only**: every account, entry and total stays visible and backups keep
/// working, but nothing new can be written until an activation key is entered.
///
/// Read-only rather than locked shut on purpose. A shopkeeper who opens the app
/// and cannot see who owes him money has not been upsold, he has lost his
/// ledger — and he will assume the app ate it and say so to everyone he knows.
/// Refusing to record today's sale is pressure enough.
library;

import 'dart:convert';

import 'package:cryptography/cryptography.dart';

/// The one number to change.
class Limits {
  const Limits._();

  /// How many entries the app records before it goes read-only.
  ///
  /// Overridable at build time so testing needs no code edit:
  ///
  /// ```
  /// flutter run --dart-define=FREE_ENTRIES=10
  /// ```
  ///
  /// Counted against the *lifetime* total — see `SettingKeys.entriesCreated` —
  /// which is never decremented, is carried inside every backup, and is taken
  /// as the larger of the two on restore. Deleting entries does not buy more,
  /// and neither does restoring an old backup.
  static const freeEntries = int.fromEnvironment(
    'FREE_ENTRIES',
    defaultValue: 100,
  );

  /// Where the user is told to go for a key. Shown on the activation screen and
  /// opened with url_launcher.
  ///
  /// International format, no `+` and no spaces, as wa.me expects.
  static const whatsappNumber = String.fromEnvironment(
    'WHATSAPP_NUMBER',
    defaultValue: '963980033496',
  );

  /// What this build calls itself when it reports in. Passed at build time so
  /// it cannot drift from what was actually shipped:
  ///
  /// ```
  /// flutter build apk --release --dart-define=APP_VERSION=1.2.0
  /// ```
  static const appVersion = String.fromEnvironment(
    'APP_VERSION',
    defaultValue: 'dev',
  );
}

/// Where this copy stands against the free allowance.
///
/// The counts are here because the app needs them; they are deliberately not
/// shown to the user. "استخدمت ٤ من ١٠٠" turns every entry into a countdown and
/// makes the app feel like a trial that is running out — which is exactly what
/// a shopkeeper does not want to think about while writing down a debt. The
/// only two states worth naming are النسخة المجانية and النسخة الكاملة.
class LicenceStatus {
  const LicenceStatus({
    required this.used,
    required this.activated,
    this.mismatchedKey = false,
  });

  /// Entries recorded over the ledger's whole life.
  final int used;

  final bool activated;

  /// A key is stored but does not belong to this device.
  ///
  /// The case that matters: a customer moved to a new phone and restored a
  /// backup. The key came across with the database and cannot work here. Worth
  /// saying out loud, because otherwise a paying customer sees the free version
  /// and concludes he has been cheated.
  final bool mismatchedKey;

  int get limit => Limits.freeEntries;

  /// Writes refused: allowance spent and no valid key.
  ///
  /// The only state the app says anything about. There is deliberately no
  /// "running out" warning: a free copy should feel like a working app, not a
  /// countdown, and nothing is lost by the news arriving at the moment it
  /// becomes true — the ledger stays readable and the way forward is one tap.
  bool get readOnly => !activated && used >= limit;
}

/// Checks activation keys.
///
/// A key is an Ed25519 signature over the ledger's subscription number, made
/// with a private key that exists only on the developer's machine. The app
/// holds the matching public key, which lets it verify and never forge.
///
/// Signed over the *subscription* rather than the handset on purpose. A
/// customer who has paid should not have to ask again because he replaced his
/// phone: the number lives in the ledger, the ledger travels in the backup, and
/// restoring it on a new phone arrives already activated.
///
/// The price of that is real and worth naming: anyone holding a copy of an
/// activated customer's backup holds his licence. In practice that file is the
/// customer's private book of debts and does not circulate — but it is the one
/// way this can leak.
///
/// This is the whole reason it is a signature and not a code with a checksum:
/// the APK is handed around directly and can be decompiled in minutes, so
/// anything the app *knows* is public. A shared secret would produce a working
/// key generator within a week of the first sale; a public key gives away
/// nothing at all.
class Licence {
  const Licence._();

  /// The public half of the signing key, base64.
  ///
  /// Safe to commit and safe to ship: it verifies signatures and cannot make
  /// them. The matching private key lives only at
  /// `C:\keys\daftar_licence_private.key` and must never leave that machine.
  ///
  /// Overridable at build time, so a second signing key can be rolled out
  /// without editing source — but changing it invalidates every key already
  /// issued, so in practice this constant is for life.
  static const publicKey = String.fromEnvironment(
    'LICENCE_PUBLIC_KEY',
    defaultValue: 'U9K+znX8i6PpN5USyLVbQjColYmlmRfm0gR4mYo4dtY=',
  );

  static final _ed25519 = Ed25519();

  /// Whether [key] activates the subscription [licenceId].
  ///
  /// Whitespace and line breaks are stripped first: this arrives by being
  /// pasted out of WhatsApp, which is entirely capable of adding both.
  static Future<bool> verify({
    required String key,
    required String licenceId,
  }) async {
    if (licenceId.isEmpty) return false;

    final cleaned = key.replaceAll(RegExp(r'\s'), '');
    if (cleaned.isEmpty) return false;

    try {
      final signature = base64Url.decode(base64Url.normalize(cleaned));
      final publicKeyBytes = base64.decode(publicKey);

      return await _ed25519.verify(
        utf8.encode(licenceId),
        signature: Signature(
          signature,
          publicKey: SimplePublicKey(publicKeyBytes, type: KeyPairType.ed25519),
        ),
      );
    } catch (_) {
      // A mistyped key, a truncated paste, or the placeholder public key. All
      // of them mean the same thing: this key does not activate this phone.
      return false;
    }
  }
}
