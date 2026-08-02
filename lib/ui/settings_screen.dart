import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/conversion.dart';
import '../core/money.dart';
import '../data/database.dart';
import '../data/ledger_repository.dart';

/// Currency preferences: which currency the ledger is summarised in, and the
/// dollar rate.
///
/// The old-to-new lira ratio is deliberately absent from this screen. It is a
/// legal redenomination fixed at 100:1, not a rate, and one wrong keystroke
/// here would reprice every historical balance.
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final currencies = ref.watch(currenciesProvider);
    final display = ref.watch(displayCurrencyProvider);
    final rate = ref.watch(usdRateProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('العملات')),
      body: currencies.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('خطأ: $e')),
        data: (list) => ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(
              'العملة الأساسية',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 4),
            Text(
              'تُعرض إجماليات الدفتر بهذه العملة.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            RadioGroup<String>(
              groupValue: display.valueOrNull?.id,
              onChanged: (id) async {
                if (id == null) return;
                await ref
                    .read(ledgerRepositoryProvider)
                    .setDisplayCurrency(id);
                ref.invalidate(displayCurrencyProvider);
                ref.invalidate(convertedTotalsProvider);
              },
              child: Column(
                children: [
                  for (final currency in list)
                    RadioListTile<String>(
                      value: currency.id,
                      title: Text(currency.name),
                      subtitle: Text(currency.code),
                    ),
                ],
              ),
            ),
            const Divider(height: 32),
            Text(
              'سعر الدولار',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 4),
            Text(
              'كم ليرة سورية جديدة يساوي الدولار الواحد؟ '
              'لا يُحتسب الدولار ضمن الإجمالي قبل تحديد السعر.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            _UsdRateField(initial: rate.valueOrNull),
            const Divider(height: 32),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.info_outline),
              title: const Text('الليرة القديمة والجديدة'),
              subtitle: Text(
                '١٠٠ ليرة قديمة = ١ ليرة جديدة. '
                'نسبة ثابتة لا يمكن تعديلها، لأنها إعادة تسمية للعملة '
                'وليست سعر صرف.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
            const SizedBox(height: 8),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Text(
                  'تبقى كل حركة مسجلة بعملتها الأصلية. '
                  'التحويل يظهر في العرض فقط ولا يغيّر ما هو مسجّل.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _UsdRateField extends ConsumerStatefulWidget {
  const _UsdRateField({this.initial});

  final int? initial;

  @override
  ConsumerState<_UsdRateField> createState() => _UsdRateFieldState();
}

class _UsdRateFieldState extends ConsumerState<_UsdRateField> {
  /// The rate is stored in hundredths of a new lira -- one old lira -- so the
  /// stored 13250 means 132.50 ل.س ج. The field shows and accepts the new-lira
  /// figure, because that is what its label promises. Showing the raw stored
  /// number beside "ل.س ج" was reading as 13,250 new lira per dollar, which is
  /// the *old* lira figure and a hundredfold overstatement.
  static const _decimals = 2;

  late final TextEditingController _controller = TextEditingController(
    text: widget.initial == null
        ? ''
        // No thousands separators inside an input field; they come back the
        // moment the user edits and fight with the caret.
        : Money.format(widget.initial!, decimalPlaces: _decimals)
            .replaceAll(',', ''),
  );
  String? _error;
  var _saved = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  /// The same rate expressed in old lira, or null when the field is not a
  /// usable number yet.
  ///
  /// Shown because every published rate -- sp-today included -- quotes the old
  /// lira, so this is the figure the user is copying from. Seeing both makes a
  /// wrong-by-100 entry obvious immediately rather than after it has skewed
  /// every dollar balance in the ledger.
  int? get _asOldLira {
    final parsed = Money.parse(_controller.text, decimalPlaces: _decimals);
    return parsed.valueOrNull;
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: _controller,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [
            FilteringTextInputFormatter.allow(Money.allowedInput),
          ],
          decoration: InputDecoration(
            labelText: 'ليرة جديدة لكل دولار',
            hintText: 'مثال: 132.50',
            errorText: _error,
            suffixText: 'ل.س ج',
          ),
          onChanged: (_) => setState(() {
            _error = null;
            _saved = false;
          }),
        ),
        // The same figure in old lira, since that is the denomination every
        // published rate quotes.
        if (_asOldLira != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              '= ${Money.format(_asOldLira!, decimalPlaces: 0)} ل.س ق',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: FilledButton(
                onPressed: _save,
                child: const Text('حفظ السعر'),
              ),
            ),
            const SizedBox(width: 12),
            OutlinedButton(
              onPressed: _clear,
              child: const Text('مسح'),
            ),
          ],
        ),
        // Confirms the write landed; a silently-saved rate is indistinguishable
        // from one that failed.
        AnimatedSize(
          duration: const Duration(milliseconds: 220),
          child: _saved
              ? Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    'تم الحفظ',
                    style: TextStyle(color: Theme.of(context).colorScheme.primary),
                  ),
                )
              : const SizedBox.shrink(),
        ),
      ],
    );
  }

  Future<void> _save() async {
    // Parsing at two decimals lands directly on the stored unit: "132.50"
    // becomes 13250 hundredths, with no float and no second conversion step.
    final parsed = Money.parse(_controller.text, decimalPlaces: _decimals);
    final value = parsed.valueOrNull;
    if (value == null) {
      setState(() => _error = 'أدخل سعراً صحيحاً أكبر من صفر');
      return;
    }
    await ref.read(ledgerRepositoryProvider).setUsdRate(value);
    _refresh();
    setState(() {
      _error = null;
      _saved = true;
    });
  }

  Future<void> _clear() async {
    await ref.read(ledgerRepositoryProvider).setUsdRate(null);
    _controller.clear();
    _refresh();
    setState(() {
      _error = null;
      _saved = false;
    });
  }

  void _refresh() {
    ref.invalidate(usdRateProvider);
    ref.invalidate(convertedTotalsProvider);
  }
}

/// Small helper so other screens can show the fixed lira ratio consistently.
String get liraRatioLabel =>
    '١٠٠ ل.س ق = ١ ل.س ج (${Conversion.oldLiraPerNewLira}:1)';

/// Re-exported so callers do not need to import the database layer just to
/// name a currency.
const newLiraId = CurrencyIds.newLira;
