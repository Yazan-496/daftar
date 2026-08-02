import '../data/models.dart';

/// Converts amounts between currencies for **display only**.
///
/// Nothing here is ever written to the database. An entry keeps the currency it
/// was recorded in forever (constitution Principle IV): the amount the customer
/// agreed to must survive any rate the user later changes.
///
/// Everything routes through a pivot unit of **one hundredth of a new lira**,
/// which is exactly one old lira. That choice means the lira conversion is an
/// integer identity in one direction and a divide-by-100 in the other, and it
/// matches the figure sp-today.com publishes, so a fetched rate needs no
/// decimal parsing.
class Conversion {
  const Conversion({required this.usdRatePivot});

  /// Hundredths of a new lira per one US dollar, i.e. 132.25 lira → 13225.
  /// Null until the user sets it or a fetch succeeds; never inferred.
  final int? usdRatePivot;

  /// The legal redenomination ratio. 100 old lira **is** 1 new lira — a change
  /// of denomination, not an exchange rate — so it is fixed here where no user
  /// can alter it and silently reprice every historical balance.
  static const oldLiraPerNewLira = 100;

  bool get hasUsdRate => usdRatePivot != null && usdRatePivot! > 0;

  /// New lira per dollar for display, e.g. 13225 → "132.25".
  String? get usdRateLabel =>
      hasUsdRate ? (usdRatePivot! / 100).toStringAsFixed(2) : null;

  bool canConvert(Currency from, Currency to) {
    if (from.id == to.id) return true;
    if (from.id == CurrencyIds.usd || to.id == CurrencyIds.usd) {
      return hasUsdRate;
    }
    return true; // both lira; the ratio is fixed
  }

  /// Converts [minor] from one currency to another, returning minor units of
  /// [to], or null when no rate is available.
  int? convert(int minor, {required Currency from, required Currency to}) {
    if (from.id == to.id) return minor;
    if (!canConvert(from, to)) return null;
    final pivot = _toPivot(minor, from);
    if (pivot == null) return null;
    return _fromPivot(pivot, to);
  }

  int? _toPivot(int minor, Currency from) => switch (from.id) {
        CurrencyIds.newLira => minor * 100,
        CurrencyIds.oldLira => minor,
        // minor is cents; one dollar is usdRatePivot pivots.
        CurrencyIds.usd =>
          hasUsdRate ? _divideRounded(minor * usdRatePivot!, 100) : null,
        _ => null,
      };

  int? _fromPivot(int pivot, Currency to) => switch (to.id) {
        CurrencyIds.newLira => _divideRounded(pivot, 100),
        CurrencyIds.oldLira => pivot,
        CurrencyIds.usd =>
          hasUsdRate ? _divideRounded(pivot * 100, usdRatePivot!) : null,
        _ => null,
      };

  /// Rounds half away from zero, so a converted balance does not drift downward
  /// every time it is displayed.
  static int _divideRounded(int value, int divisor) {
    if (divisor == 0) return 0;
    final negative = (value < 0) != (divisor < 0);
    final a = value.abs();
    final b = divisor.abs();
    final result = (a + b ~/ 2) ~/ b;
    return negative ? -result : result;
  }

  /// A short description of the rate in use. The constitution requires that a
  /// rate never be applied silently.
  String rateLabel(Currency display) => switch (display.id) {
        CurrencyIds.oldLira => '١ ل.س ج = 100 ل.س ق',
        CurrencyIds.usd => hasUsdRate
            ? '١ \$ = $usdRateLabel ل.س ج'
            : 'لم يتم تحديد سعر الدولار',
        _ => hasUsdRate
            ? '١ \$ = $usdRateLabel ل.س ج · 100 ل.س ق = ١ ل.س ج'
            : '100 ل.س ق = ١ ل.س ج',
      };
}

/// Totals converted into one display currency, plus whatever could not be
/// converted for want of a rate.
class ConvertedTotals {
  const ConvertedTotals({
    required this.displayCurrency,
    required this.owedToUserMinor,
    required this.owedByUserMinor,
    required this.excluded,
    required this.rateLabel,
  });

  final Currency displayCurrency;

  /// لك and عليك stay two separate figures in every display currency.
  final int owedToUserMinor;
  final int owedByUserMinor;

  /// Currencies left out because no rate exists for them. Never silently
  /// dropped — the user must see what the total does not include.
  final List<CurrencyTotals> excluded;

  final String rateLabel;

  bool get hasExclusions => excluded.isNotEmpty;
}
