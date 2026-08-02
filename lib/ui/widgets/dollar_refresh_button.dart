import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/ledger_repository.dart';
import '../theme/ledger_colors.dart';

/// Refreshes the USD rate from sp-today.com.
///
/// Icon only, as requested. The glyph is a vector from the Material icon font,
/// so it scales like an SVG without adding an asset or the flutter_svg
/// dependency.
///
/// Spins while working. A failure is reported and then forgotten — the ledger
/// does not depend on the network (Principle I).
class DollarRefreshButton extends ConsumerStatefulWidget {
  const DollarRefreshButton({super.key});

  @override
  ConsumerState<DollarRefreshButton> createState() =>
      _DollarRefreshButtonState();
}

class _DollarRefreshButtonState extends ConsumerState<DollarRefreshButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _spin = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );
  var _busy = false;

  @override
  void dispose() {
    _spin.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    if (_busy) return;
    setState(() => _busy = true);
    _spin.repeat();

    final result = await ref.read(rateRefresherProvider).refresh();

    _spin.stop();
    _spin.value = 0;
    if (!mounted) return;
    setState(() => _busy = false);

    ref
      ..invalidate(usdRateProvider)
      ..invalidate(usdRateUpdatedAtProvider)
      ..invalidate(convertedTotalsProvider);

    showRateResult(context, result);
  }

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: 'تحديث سعر الدولار',
      onPressed: _busy ? null : _refresh,
      icon: RotationTransition(
        turns: _spin,
        child: const Icon(Icons.currency_exchange),
      ),
    );
  }
}

/// Reports the outcome of a refresh, wherever it was triggered from.
/// Reports the outcome of a refresh, wherever it was triggered from.
///
/// A changed rate is reported as a movement, not as a number: an arrow, the
/// direction in words, and the figure it came from. "132.50" on its own tells
/// the user nothing they can act on -- whether to reprice depends entirely on
/// which way it moved and by how much.
void showRateResult(BuildContext context, RateRefreshResult result) {
  final messenger = ScaffoldMessenger.of(context);
  final theme = Theme.of(context);
  final ledger = LedgerColors.of(context);

  final Widget content;
  final Color colour;

  switch (result) {
    case RateRefreshed(:final label, :final previousLabel, :final isRise)
        when previousLabel != null:
      // A dearer dollar is the bad news here: it means every restock costs
      // more lira. So a rise borrows عليك's red and a fall لك's green -- the
      // same two colours the ledger already uses for "against you" and "for
      // you", rather than a third pair to learn.
      colour = isRise ? ledger.debit : ledger.credit;
      content = _RateChange(
        label: label,
        previousLabel: previousLabel,
        isRise: isRise,
      );

    case RateRefreshed(:final label):
      // Nothing to compare against: first rate this install has seen.
      colour = theme.colorScheme.primary;
      content = Text('سعر الدولار: $label ل.س ج');

    case RateUnchanged(:final label) when label != null:
      colour = theme.colorScheme.secondary;
      content = Text('سعر الدولار لم يتغيّر: $label ل.س ج');

    case RateUnchanged():
      colour = theme.colorScheme.secondary;
      content = const Text('سعر الدولار لم يتغيّر');

    case RateRefreshFailed(:final message):
      colour = theme.colorScheme.error;
      content = Text(message);
  }

  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: content,
        backgroundColor: colour,
        duration: const Duration(seconds: 4),
        behavior: SnackBarBehavior.floating,
      ),
    );
}

/// "ارتفع ↑  132.50 ل.س ج  ·  كان 131.00".
class _RateChange extends StatelessWidget {
  const _RateChange({
    required this.label,
    required this.previousLabel,
    required this.isRise,
  });

  final String label;
  final String previousLabel;
  final bool isRise;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // The snack bar is filled with the direction colour, so its contents take
    // the light foreground rather than tinting themselves again.
    const foreground = Colors.white;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          isRise ? Icons.arrow_upward : Icons.arrow_downward,
          size: 18,
          color: foreground,
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  // The word carries the direction as well as the arrow, so
                  // this still reads correctly in a screenshot or to anyone
                  // who cannot separate the two colours.
                  text: isRise ? 'ارتفع الدولار' : 'انخفض الدولار',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                TextSpan(text: '  $label ل.س ج'),
                TextSpan(
                  text: '  ·  كان $previousLabel',
                  style: TextStyle(
                    color: foreground.withValues(alpha: 0.85),
                    fontSize: (theme.textTheme.bodySmall?.fontSize ?? 12),
                  ),
                ),
              ],
            ),
            style: theme.textTheme.bodyMedium?.copyWith(color: foreground),
          ),
        ),
      ],
    );
  }
}
