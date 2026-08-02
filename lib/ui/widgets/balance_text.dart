import 'package:flutter/material.dart';

import '../../core/money.dart';
import '../../data/models.dart';
import '../theme/ledger_colors.dart';

/// Renders one balance with its direction stated in words.
///
/// The amount is always shown unsigned and preceded by لك or عليك. A minus
/// sign is never what tells the user which way the debt runs (FR-016,
/// constitution Principle III) -- reading a balance must not depend on
/// noticing a dash.
class BalanceText extends StatelessWidget {
  const BalanceText({
    super.key,
    required this.balance,
    this.style,
    this.showCurrency = true,
  });

  final PersonBalance balance;
  final TextStyle? style;
  final bool showCurrency;

  @override
  Widget build(BuildContext context) {
    final base = style ?? Theme.of(context).textTheme.titleMedium;
    final ledger = LedgerColors.of(context);

    if (balance.isSettled) {
      return Text(
        'مسدد',
        style: base?.copyWith(
          color: ledger.settled,
          fontWeight: FontWeight.w600,
        ),
      );
    }

    final direction = balance.direction!;
    final amount = Money.format(
      balance.signedMinor.abs(),
      decimalPlaces: balance.currency.decimalPlaces,
      code: showCurrency ? balance.currency.code : null,
    );

    return Text(
      '${direction.label} $amount',
      style: base?.copyWith(
        color: ledger.forDirection(direction),
        fontWeight: FontWeight.bold,
      ),
    );
  }
}

/// One figure in a totals header: a direction word above an amount.
class TotalTile extends StatelessWidget {
  const TotalTile({
    super.key,
    required this.direction,
    required this.amountMinor,
    required this.currency,
  });

  final EntryDirection direction;
  final int amountMinor;
  final Currency currency;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(direction.label, style: theme.textTheme.labelMedium),
        const SizedBox(height: 2),
        Text(
          Money.format(
            amountMinor,
            decimalPlaces: currency.decimalPlaces,
            code: currency.code,
          ),
          style: theme.textTheme.titleMedium?.copyWith(
            color: LedgerColors.of(context).forDirection(direction),
            fontWeight: FontWeight.bold,
          ),
        ),
      ],
    );
  }
}
