import 'package:flutter/material.dart';

import '../../data/models.dart';
import '../theme/motion.dart';
import '../theme/tokens.dart';

/// Which currency an amount is in, as a row of pills.
///
/// This was a full-width [SegmentedButton]: a heavy, evenly divided bar that
/// took as much of the form as the amount above it and read as the next big
/// decision. It is not one. Nearly every entry is recorded in the currency the
/// form already opened in, and the control only has to be there for the times
/// it is not.
///
/// Old and new lira are separate currencies here, never a formatting toggle
/// (Principle IV), which is why this is a choice and not a display switch.
class CurrencySelector extends StatelessWidget {
  const CurrencySelector({
    super.key,
    required this.currencies,
    required this.value,
    required this.onChanged,
    this.label = 'العملة',
  });

  final List<Currency> currencies;
  final String value;
  final ValueChanged<Currency> onChanged;
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    // Wrapped rather than a Row: a fourth currency, or a large text scale,
    // should push a pill onto a second line instead of off the screen.
    return Wrap(
      spacing: Insets.sm,
      runSpacing: Insets.sm,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Text(
            label,
            style: theme.textTheme.labelMedium?.copyWith(
              color: theme.colorScheme.outline,
            ),
          ),
        ),
        for (final currency in currencies)
          _Pill(
            currency: currency,
            selected: currency.id == value,
            onTap: () => onChanged(currency),
          ),
      ],
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({
    required this.currency,
    required this.selected,
    required this.onTap,
  });

  final Currency currency;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Semantics(
      button: true,
      selected: selected,
      label: currency.name,
      child: Tooltip(
        // The code is what fits on a pill; the full name is what makes "ل.س ق"
        // unambiguous the first few times it is read.
        message: currency.name,
        child: AnimatedContainer(
          duration: Motion.of(context, Motion.instant),
          curve: Motion.enterCurve,
          decoration: BoxDecoration(
            color: selected
                ? theme.colorScheme.primaryContainer
                : theme.colorScheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: selected
                  ? theme.colorScheme.primary
                  : theme.colorScheme.outlineVariant,
              width: selected ? 1 : Sizes.border,
            ),
          ),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(20),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: Insets.md,
                  vertical: Insets.sm,
                ),
                child: Text(
                  currency.code,
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: selected
                        ? theme.colorScheme.onPrimaryContainer
                        : theme.colorScheme.onSurfaceVariant,
                    fontWeight: selected ? FontWeight.bold : FontWeight.w500,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
