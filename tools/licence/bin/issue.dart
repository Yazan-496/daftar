// Issues activation keys for دفتر الحسابات.
//
// Run on the developer's machine only. The private key it uses must never be
// committed, shipped, or sent to anyone — it is the single thing standing
// between this and a key generator posted in a WhatsApp group.
//
//   Create the signing key, once, ever:
//     dart run bin/issue.dart --new-key
//
//   Issue a key for the subscription number the customer sends from the app:
//     dart run bin/issue.dart 3f9a1c20-... "أبو أحمد 0999..."
//
//   Check a key a customer says is not working:
//     dart run bin/issue.dart --verify 3f9a1c20-... <key>
//
// A local script rather than a web dashboard, deliberately: there is nothing to
// host, nothing to pay for, nothing that can be down at the moment a customer
// is waiting, and the private key never leaves this machine. Build a dashboard
// when the volume actually hurts.

// A command-line tool: printing to the console is its entire output.
// ignore_for_file: avoid_print

import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart';

/// Outside the repository, so it cannot be committed by accident.
final keyFile = File(r'C:\keys\daftar_licence_private.key');

/// A record of who has been given what. Not load-bearing — the licences work
/// without it — but the only way to answer "did I already activate him?".
final ledgerFile = File(r'C:\keys\daftar_licences_issued.txt');

Future<void> main(List<String> args) async {
  final ed25519 = Ed25519();

  if (args.isNotEmpty && args.first == '--new-key') {
    if (keyFile.existsSync()) {
      stderr.writeln('${keyFile.path} already exists.');
      stderr.writeln(
        'Refusing to overwrite it: every key ever issued was signed with it, '
        'and replacing it would deactivate every paying customer at once.',
      );
      exit(1);
    }

    final pair = await ed25519.newKeyPair();
    final private = await pair.extractPrivateKeyBytes();
    final public = await pair.extractPublicKey();

    keyFile.parent.createSync(recursive: true);
    keyFile.writeAsStringSync(base64.encode(private));

    print('Private key written to ${keyFile.path}');
    print('BACK IT UP. Losing it means no customer can ever be activated');
    print('again, and every key already issued stays valid forever.\n');
    print('Put this in the release build:\n');
    print(
      '  --dart-define=LICENCE_PUBLIC_KEY=${base64.encode(public.bytes)}\n',
    );
    print('(or replace Licence.publicKey in lib/core/licence.dart)');
    return;
  }

  // Answers "the customer says the key does not work" without guessing. Uses
  // the public key exactly as the app does, so agreement here means the key is
  // fine and the number was mistyped, and disagreement means the key is wrong.
  if (args.length == 3 && args.first == '--verify') {
    final licenceId = args[1].replaceAll(RegExp(r'\s'), '');
    final key = args[2].replaceAll(RegExp(r'\s'), '');

    if (!keyFile.existsSync()) {
      stderr.writeln('No signing key at ${keyFile.path}.');
      exit(1);
    }
    final pair = await ed25519.newKeyPairFromSeed(
      base64.decode(keyFile.readAsStringSync().trim()),
    );

    final valid = await ed25519.verify(
      utf8.encode(licenceId),
      signature: Signature(
        base64Url.decode(base64Url.normalize(key)),
        publicKey: await pair.extractPublicKey(),
      ),
    );
    print(valid
        ? 'VALID for subscription $licenceId'
        : 'NOT valid for subscription $licenceId');
    exit(valid ? 0 : 1);
  }

  if (args.isEmpty) {
    stderr.writeln('Usage: dart run bin/issue.dart <licenceId> [note]');
    stderr.writeln('       dart run bin/issue.dart --new-key');
    stderr.writeln('       dart run bin/issue.dart --verify <licenceId> <key>');
    exit(64);
  }

  if (!keyFile.existsSync()) {
    stderr.writeln('No signing key at ${keyFile.path}.');
    stderr.writeln('Run with --new-key first.');
    exit(1);
  }

  // Normalised the same way the app normalises it, so a number pasted out of
  // WhatsApp with a stray space still produces a key that works.
  final licenceId = args.first.replaceAll(RegExp(r'\s'), '');
  final note = args.length > 1 ? args[1] : '';

  final pair = await ed25519.newKeyPairFromSeed(
    base64.decode(keyFile.readAsStringSync().trim()),
  );

  // Signed over the subscription number alone. The app already knows its own
  // number, so the key carries nothing else and stays as short as it can be —
  // it has to survive being copied out of a chat message. Adding an expiry or a
  // plan later means a second token format, not a change to this one.
  final signature = await ed25519.sign(utf8.encode(licenceId), keyPair: pair);
  final key = base64Url.encode(signature.bytes);

  ledgerFile.parent.createSync(recursive: true);
  ledgerFile.writeAsStringSync(
    '${DateTime.now().toIso8601String()}\t$licenceId\t$note\n',
    mode: FileMode.append,
  );

  print('Subscription : $licenceId');
  if (note.isNotEmpty) print('For    : $note');
  print('\nSend this key:\n');
  print(key);
}
