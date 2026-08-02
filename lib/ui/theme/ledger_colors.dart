import 'package:flutter/material.dart';

import '../../data/models.dart';

/// The two directions a debt can run, as colour.
///
/// This is a [ThemeExtension] rather than a bag of constants because the app
/// has a dark theme, and the greens and reds that read correctly on white are
/// unreadable on a dark surface -- a mid-tone green on near-black lands around
/// 2:1 contrast, well under the 4.5:1 that body text needs. Constants cannot
/// know which theme is in play; an extension is handed the right pair by the
/// theme itself.
///
/// Colour is never the only signal. لك and عليك are always spelled out beside
/// the figure (FR-016, constitution Principle III), so the ledger stays exactly
/// as readable to a red-green colour-blind user, in a grayscale screenshot, or
/// through a cracked screen in bad light. These colours make the distinction
/// faster to see; they never carry it alone.
@immutable
class LedgerColors extends ThemeExtension<LedgerColors> {
  const LedgerColors({
    required this.credit,
    required this.creditContainer,
    required this.onCreditContainer,
    required this.debit,
    required this.debitContainer,
    required this.onDebitContainer,
    required this.settled,
  });

  /// لك -- owed to the ledger owner. Used for the figure itself.
  final Color credit;

  /// A tinted background behind a لك figure or icon.
  final Color creditContainer;

  /// Text and icons on [creditContainer].
  final Color onCreditContainer;

  /// عليك -- owed by the ledger owner.
  final Color debit;

  final Color debitContainer;
  final Color onDebitContainer;

  /// مسدد -- nothing outstanding either way.
  ///
  /// Deliberately neutral, not a third hue. A settled account is the absence
  /// of a debt, and giving it a colour of its own would imply it is a third
  /// kind of state the user has to learn.
  final Color settled;

  /// Greens and reds chosen to clear 4.5:1 against the light surface.
  ///
  /// The red is a deeper tone than the green rather than a mirror of it, on
  /// purpose. Mid-green and mid-red at the same weight have almost the same
  /// *luminance*: printed in black and white, or seen by someone with red-green
  /// colour blindness, they collapse into the same grey. Separating them by
  /// lightness as well as hue means the two directions still look different
  /// when the hue is not available. `theme_test.dart` holds this to a minimum
  /// gap so it cannot regress.
  static const light = LedgerColors(
    credit: Color(0xFF1B6B33),
    creditContainer: Color(0xFFD3EEDA),
    onCreditContainer: Color(0xFF0A3318),
    debit: Color(0xFF8C1D18),
    debitContainer: Color(0xFFFADAD8),
    onDebitContainer: Color(0xFF410E0B),
    settled: Color(0xFF5C6360),
  );

  /// The dark pairings.
  ///
  /// Lighter and less saturated than their light-theme counterparts: a fully
  /// saturated red on a dark surface vibrates against it and is genuinely hard
  /// to focus on, which is the last thing a column of numbers needs.
  ///
  /// The same luminance separation applies, inverted -- here the green is the
  /// brighter of the two, because on a dark surface it is the green that can
  /// afford to go lighter without glowing.
  static const dark = LedgerColors(
    credit: Color(0xFF7BDCA0),
    creditContainer: Color(0xFF12351F),
    onCreditContainer: Color(0xFFA9EEC0),
    debit: Color(0xFFF2837A),
    debitContainer: Color(0xFF4B1A18),
    onDebitContainer: Color(0xFFFFDAD6),
    settled: Color(0xFFA6ADA8),
  );

  /// The direction colours in scope, falling back to the light set if the
  /// theme somehow lacks the extension.
  ///
  /// The fallback exists so a widget test that pumps a bare [MaterialApp]
  /// still renders rather than throwing on a null extension.
  static LedgerColors of(BuildContext context) =>
      Theme.of(context).extension<LedgerColors>() ?? light;

  /// The colour for one direction. A null direction means settled.
  Color forDirection(EntryDirection? direction) => switch (direction) {
        EntryDirection.credit => credit,
        EntryDirection.debit => debit,
        null => settled,
      };

  /// The tinted background for one direction.
  Color containerFor(EntryDirection? direction) => switch (direction) {
        EntryDirection.credit => creditContainer,
        EntryDirection.debit => debitContainer,
        null => settled.withValues(alpha: 0.12),
      };

  /// Text and icons on top of [containerFor].
  Color onContainerFor(EntryDirection? direction) => switch (direction) {
        EntryDirection.credit => onCreditContainer,
        EntryDirection.debit => onDebitContainer,
        null => settled,
      };

  @override
  LedgerColors copyWith({
    Color? credit,
    Color? creditContainer,
    Color? onCreditContainer,
    Color? debit,
    Color? debitContainer,
    Color? onDebitContainer,
    Color? settled,
  }) {
    return LedgerColors(
      credit: credit ?? this.credit,
      creditContainer: creditContainer ?? this.creditContainer,
      onCreditContainer: onCreditContainer ?? this.onCreditContainer,
      debit: debit ?? this.debit,
      debitContainer: debitContainer ?? this.debitContainer,
      onDebitContainer: onDebitContainer ?? this.onDebitContainer,
      settled: settled ?? this.settled,
    );
  }

  @override
  LedgerColors lerp(ThemeExtension<LedgerColors>? other, double t) {
    if (other is! LedgerColors) return this;
    return LedgerColors(
      credit: Color.lerp(credit, other.credit, t)!,
      creditContainer:
          Color.lerp(creditContainer, other.creditContainer, t)!,
      onCreditContainer:
          Color.lerp(onCreditContainer, other.onCreditContainer, t)!,
      debit: Color.lerp(debit, other.debit, t)!,
      debitContainer: Color.lerp(debitContainer, other.debitContainer, t)!,
      onDebitContainer:
          Color.lerp(onDebitContainer, other.onDebitContainer, t)!,
      settled: Color.lerp(settled, other.settled, t)!,
    );
  }
}
