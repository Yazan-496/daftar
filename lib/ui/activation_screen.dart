import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/licence.dart';
import '../data/ledger_repository.dart';
import 'theme/tokens.dart';

/// Turning a free copy into a paid one.
///
/// Three things, in the order they are needed: how much is left, the device
/// number to send, and the box to paste the key into. Nothing else — this
/// screen is shown to someone who is blocked from working, and every extra
/// sentence is another moment they are not working.
class ActivationScreen extends ConsumerStatefulWidget {
  const ActivationScreen({super.key});

  @override
  ConsumerState<ActivationScreen> createState() => _ActivationScreenState();
}

class _ActivationScreenState extends ConsumerState<ActivationScreen> {
  final _key = TextEditingController();
  var _busy = false;
  String _licenceId = '';

  @override
  void initState() {
    super.initState();
    ref.read(ledgerRepositoryProvider).licenceId().then((id) {
      if (mounted) setState(() => _licenceId = id);
    });
  }

  @override
  void dispose() {
    _key.dispose();
    super.dispose();
  }

  void _say(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _copyLicenceId() async {
    await Clipboard.setData(ClipboardData(text: _licenceId));
    _say('تم نسخ رقم الاشتراك');
  }

  /// Opens WhatsApp with the subscription number already in the message.
  ///
  /// Pre-filled because the alternative is asking someone to copy a long
  /// identifier into a chat by hand, and a single wrong character produces a
  /// key that does not work with no way to tell why.
  Future<void> _contact() async {
    final text = Uri.encodeComponent(
      'مرحباً، أريد تفعيل النسخة الكاملة من دفتر الحسابات.\n'
      'رقم الاشتراك: $_licenceId',
    );
    final url = Uri.parse('https://wa.me/${Limits.whatsappNumber}?text=$text');
    if (!await launchUrl(url, mode: LaunchMode.externalApplication)) {
      _say('تعذر فتح واتساب');
    }
  }

  Future<void> _activate() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final accepted = await ref
          .read(ledgerRepositoryProvider)
          .activate(_key.text);
      if (!mounted) return;

      if (!accepted) {
        // Deliberately does not say *why*. Every reason a key can fail is the
        // same answer to the user, and spelling out which one it is only helps
        // somebody probing the check.
        _say('مفتاح التفعيل غير صالح');
        return;
      }

      ref.invalidate(licenceProvider);
      Navigator.of(context).pop();
      _say('تم التفعيل — النسخة الكاملة');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final status = ref.watch(licenceProvider).valueOrNull;

    return Scaffold(
      appBar: AppBar(title: const Text('تفعيل النسخة الكاملة')),
      body: ListView(
        padding: Insets.screen,
        children: [
          if (status != null)
            Card(
              child: ListTile(
                leading: Icon(
                  status.activated
                      ? Icons.verified_outlined
                      : Icons.hourglass_bottom,
                  color: status.activated ? theme.colorScheme.primary : null,
                ),
                title: Text(
                  status.activated ? 'النسخة الكاملة' : 'النسخة المجانية',
                ),
                // Nothing to say about a free copy that is still working —
                // saying anything at all would be a reminder that it will not
                // always be.
                subtitle: status.activated
                    ? const Text('التسجيل بلا حدود')
                    : status.readOnly
                    ? const Text('التسجيل الجديد متوقف حتى التفعيل')
                    : null,
              ),
            ),

          // A stored key that belongs to a different subscription. Rare now
          // that a change of phone carries its own key across, but worth naming
          // rather than leaving the user staring at the free version.
          if (status != null && status.mismatchedKey) ...[
            const SizedBox(height: Insets.md),
            Card(
              color: theme.colorScheme.errorContainer,
              child: ListTile(
                leading: Icon(
                  Icons.key_off_outlined,
                  color: theme.colorScheme.onErrorContainer,
                ),
                title: Text(
                  'المفتاح المحفوظ لا يخص هذا الاشتراك',
                  style: TextStyle(color: theme.colorScheme.onErrorContainer),
                ),
                subtitle: Text(
                  'أرسل رقم الاشتراك أدناه لتستلم المفتاح الصحيح — '
                  'حساباتك وسجلاتك كما هي.',
                  style: TextStyle(color: theme.colorScheme.onErrorContainer),
                ),
              ),
            ),
          ],

          if (status != null && !status.activated) ...[
            const SizedBox(height: Insets.xl),
            Text('رقم الاشتراك', style: theme.textTheme.titleMedium),
            const SizedBox(height: Insets.xs),
            Text(
              'أرسل الرقم التالي عبر واتساب لتستلم مفتاح التفعيل. الرقم محفوظ '
              'داخل دفترك، فإذا انتقلت إلى هاتف جديد واستعدت نسختك الاحتياطية '
              'تبقى النسخة الكاملة مفعّلة دون مراجعتنا.',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: Insets.md),
            Card(
              child: ListTile(
                title: SelectableText(
                  _licenceId.isEmpty ? '…' : _licenceId,
                  style: theme.textTheme.bodyMedium,
                  textDirection: TextDirection.ltr,
                ),
                trailing: IconButton(
                  icon: const Icon(Icons.copy_outlined),
                  tooltip: 'نسخ',
                  onPressed: _licenceId.isEmpty ? null : _copyLicenceId,
                ),
              ),
            ),
            const SizedBox(height: Insets.md),
            FilledButton.icon(
              onPressed: _licenceId.isEmpty ? null : _contact,
              icon: const Icon(Icons.chat_outlined),
              label: const Text('مراسلة عبر واتساب'),
            ),

            const SizedBox(height: Insets.xl),
            Text('مفتاح التفعيل', style: theme.textTheme.titleMedium),
            const SizedBox(height: Insets.xs),
            Text(
              'الصق المفتاح كما وصلك، دون تعديل.',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: Insets.md),
            TextField(
              controller: _key,
              maxLines: 3,
              minLines: 2,
              // Left-to-right: the key is base64, and rendering it in an
              // RTL field puts its characters in an order that no longer
              // matches what was sent.
              textDirection: TextDirection.ltr,
              decoration: const InputDecoration(
                border: OutlineInputBorder(),
                hintText: 'anNkZmtqc2Rma2pzZGZr…',
              ),
            ),
            const SizedBox(height: Insets.md),
            FilledButton(
              onPressed: _busy ? null : _activate,
              child: const Text('تفعيل'),
            ),
          ],
        ],
      ),
    );
  }
}
