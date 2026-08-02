/// Sends an account's position to someone over WhatsApp.
///
/// Plain text, deliberately. WhatsApp supports only `*bold*`, `_italic_`,
/// `~strike~` and a monospace block, and none of the table or box-drawing
/// tricks people reach for survive a narrow screen -- least of all in a
/// right-to-left message, where a wrapped column turns into nonsense. Short
/// labelled lines read correctly on every device, forward cleanly, and can be
/// copied out of.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:url_launcher/url_launcher.dart';

import '../../core/money.dart';
import '../../data/ledger_repository.dart';
import '../../data/models.dart';
import '../theme/tokens.dart';

/// Syria's dialling code, used to complete a locally-written number.
///
/// The app is built for one market -- its currencies are the Syrian lira and
/// its rate source is a Syrian site -- so a number beginning with a single zero
/// is a Syrian local number. The completed result is always shown to the user
/// before anything is sent, because the cost of guessing wrong here is opening
/// a stranger's chat with somebody else's debts in it.
const _countryCode = '963';

/// Turns whatever the user typed into the digits `wa.me` expects, or null when
/// it cannot be made into a number at all.
///
/// Accepts `0912...`, `00963912...`, `+963912...` and `963912...`, along with
/// spaces, dashes and Arabic-Indic digits.
String? whatsAppNumber(String? raw) {
  if (raw == null) return null;

  // Fold Arabic-Indic and Persian digits, then keep digits only.
  final normalized = Money.foldDigits(raw);
  var digits = normalized.replaceAll(RegExp(r'[^0-9]'), '');
  if (digits.isEmpty) return null;

  if (digits.startsWith('00')) digits = digits.substring(2);
  if (digits.startsWith('0')) digits = '$_countryCode${digits.substring(1)}';

  // Shorter than this is a fragment, not a number worth opening a chat on.
  return digits.length >= 9 ? digits : null;
}

/// The message body.
///
/// Follows the same rules the screens do, because this is the one artefact of
/// the ledger that leaves the phone and is kept by someone else:
///
/// * لك and عليك stay separate figures, never netted (Principle III).
/// * Every amount is unsigned with its direction spelled out (FR-016).
/// * Currencies are listed as recorded and never converted into one another
///   (Principle IV). A converted figure in a message the customer keeps is a
///   rate applied silently and permanently.
/// * The date is stated, so a figure read next month is not mistaken for
///   today's.
String accountShareText(PersonSummary summary, {required DateTime at}) {
  final lines = <String>[
    '*دفتر الحسابات*',
    summary.person.name,
    DateFormat('yyyy/MM/dd').format(at),
    '',
  ];

  if (summary.hasNoEntries) {
    lines.add('لا توجد حركات');
  } else if (summary.balances.isEmpty) {
    lines.add('مسدد');
  } else {
    for (final balance in summary.balances) {
      final amount = Money.format(
        balance.signedMinor.abs(),
        decimalPlaces: balance.currency.decimalPlaces,
        code: balance.currency.code,
      );
      lines.add('${balance.direction!.label} $amount');
    }
  }

  return lines.join('\n');
}

/// Opens WhatsApp with the message ready to send.
///
/// With [number], it opens that chat directly. Without, WhatsApp asks who to
/// send to. Returns false when WhatsApp could not be opened at all.
Future<bool> _openWhatsApp(PersonSummary summary, {String? number}) async {
  final text = Uri.encodeComponent(
    accountShareText(summary, at: DateTime.now()),
  );
  final uri = Uri.parse('https://wa.me/${number ?? ''}?text=$text');

  try {
    return await launchUrl(uri, mode: LaunchMode.externalApplication);
  } catch (_) {
    // WhatsApp missing, or nothing registered for the link. Not worth
    // throwing: the ledger does not depend on it.
    return false;
  }
}

/// Asks where the summary should go, then sends it.
///
/// Two situations, and neither of them guesses:
///
/// * The account has a number -- offer to send straight to it, showing the
///   completed international form so the user can see exactly which chat is
///   about to open, or hand off to WhatsApp's own picker instead.
/// * It has none -- offer to add one, which is also saved to the account so it
///   is only ever asked once, or skip and let WhatsApp ask.
Future<void> shareAccount(
  BuildContext context,
  WidgetRef ref,
  PersonSummary summary,
) async {
  final stored = whatsAppNumber(summary.person.phone);

  final choice = await showModalBottomSheet<_ShareChoice>(
    context: context,
    builder: (sheet) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              Insets.lg,
              Insets.sm,
              Insets.lg,
              Insets.xs,
            ),
            child: Text(
              'مشاركة عبر واتساب',
              style: Theme.of(sheet).textTheme.titleMedium,
            ),
          ),
          if (stored != null)
            ListTile(
              leading: const Icon(Icons.send_outlined),
              title: Text('إرسال إلى ${summary.person.name}'),
              // The number is spelled out, and left-to-right, so a wrongly
              // completed one is caught here rather than in someone's inbox.
              subtitle: Text(stored, textDirection: TextDirection.ltr),
              onTap: () => Navigator.pop(sheet, _ShareChoice.storedNumber),
            )
          else
            ListTile(
              leading: const Icon(Icons.person_add_alt),
              title: const Text('إضافة رقم'),
              subtitle: const Text('لا يوجد رقم لهذا الحساب'),
              onTap: () => Navigator.pop(sheet, _ShareChoice.addNumber),
            ),
          ListTile(
            leading: const Icon(Icons.chat_outlined),
            title: const Text('اختيار جهة من واتساب'),
            onTap: () => Navigator.pop(sheet, _ShareChoice.pickInWhatsApp),
          ),
          const SizedBox(height: Insets.sm),
        ],
      ),
    ),
  );

  if (choice == null || !context.mounted) return;

  switch (choice) {
    case _ShareChoice.storedNumber:
      await _send(context, summary, number: stored);

    case _ShareChoice.pickInWhatsApp:
      await _send(context, summary);

    case _ShareChoice.addNumber:
      final entered = await _askForNumber(context);
      if (entered == null || !context.mounted) return;

      final number = whatsAppNumber(entered);
      if (number == null) {
        _report(context, 'الرقم غير صالح');
        return;
      }

      // Kept on the account, so this is asked once and not on every share.
      await ref.read(ledgerRepositoryProvider).updatePerson(
            Person(
              id: summary.person.id,
              name: summary.person.name,
              phone: entered,
              note: summary.person.note,
            ),
          );
      ref.invalidate(peopleProvider);

      if (!context.mounted) return;
      await _send(context, summary, number: number);
  }
}

enum _ShareChoice { storedNumber, addNumber, pickInWhatsApp }

Future<void> _send(
  BuildContext context,
  PersonSummary summary, {
  String? number,
}) async {
  final opened = await _openWhatsApp(summary, number: number);
  if (!opened && context.mounted) _report(context, 'تعذر فتح واتساب');
}

void _report(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
      ),
    );
}

/// A one-field prompt for the missing number.
Future<String?> _askForNumber(BuildContext context) {
  final controller = TextEditingController();

  return showDialog<String>(
    context: context,
    builder: (dialog) => AlertDialog(
      title: const Text('رقم الهاتف'),
      content: TextField(
        controller: controller,
        autofocus: true,
        keyboardType: TextInputType.phone,
        // A phone number reads left-to-right inside an RTL form.
        textDirection: TextDirection.ltr,
        inputFormatters: [
          FilteringTextInputFormatter.allow(RegExp(r'[0-9٠-٩۰-۹+\s-]')),
        ],
        decoration: const InputDecoration(
          hintText: '09xxxxxxxx',
          helperText: 'يُحفظ على الحساب',
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialog),
          child: const Text('إلغاء'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(dialog, controller.text),
          child: const Text('إرسال'),
        ),
      ],
    ),
  );
}
