// `intl` exports a `TextDirection` that shadows Flutter's and breaks
// `TextDirection.rtl` at the call site, so it is imported narrowly here and
// everywhere else in this project.
import 'package:intl/intl.dart' show NumberFormat;

import 'result.dart';

/// Parsing and formatting of monetary amounts.
///
/// Amounts are integers in the currency's minor unit throughout. Floating point
/// is never used for money (constitution Principle II): a ledger that disagrees
/// with itself by fractions of a lira is exactly the silent corruption this app
/// exists to avoid.
///
/// For the two Syrian lira currencies `decimalPlaces` is 0, so the stored
/// integer *is* the whole-lira amount and no scaling happens at all.
class Money {
  const Money._();

  static const _eastern = '٠١٢٣٤٥٦٧٨٩';
  static const _persian = '۰۱۲۳۴۵۶۷۸۹';

  /// Characters an amount field should accept. Includes both Arabic-script
  /// digit sets because Android keyboards emit either depending on the layout,
  /// and rejecting one would look broken to the user.
  static final RegExp allowedInput = RegExp(r'[0-9٠-٩۰-۹.,٫٬\s]');

  /// Reads user input into minor units.
  ///
  /// Accepts Latin, Eastern-Arabic and Persian digits, `.` or `٫` as the
  /// decimal separator, and ignores `,` `٬` and spaces used as thousands
  /// separators.
  ///
  /// Returns a [ValidationError] rather than null-with-no-reason so the caller
  /// can tell the user *why* the amount was refused.
  static Result<int> parse(String input, {required int decimalPlaces}) {
    final normalized = _normalizeDigits(input)
        .replaceAll(',', '')
        .replaceAll('٬', '') // Arabic thousands separator
        .replaceAll(RegExp(r'\s'), '')
        .trim();

    if (normalized.isEmpty) {
      return const Result.failed(ValidationError.unparseableAmount);
    }

    // A minus sign is not "negative money" here -- direction is a separate
    // field entirely (FR-008), so treat it as invalid input.
    if (normalized.contains('-')) {
      return const Result.failed(ValidationError.nonPositiveAmount);
    }

    final parts = normalized.split('.');
    if (parts.length > 2) {
      return const Result.failed(ValidationError.unparseableAmount);
    }

    final whole = parts[0].isEmpty ? '0' : parts[0];
    final fraction = parts.length == 2 ? parts[1] : '';

    if (!RegExp(r'^\d+$').hasMatch(whole) ||
        (fraction.isNotEmpty && !RegExp(r'^\d+$').hasMatch(fraction))) {
      return const Result.failed(ValidationError.unparseableAmount);
    }

    if (decimalPlaces == 0) {
      // Reject rather than round. Rounding here would quietly change what the
      // user recorded as owed (FR-021b).
      if (fraction.isNotEmpty && int.parse(fraction) != 0) {
        return const Result.failed(ValidationError.fractionNotAllowed);
      }
      final value = int.tryParse(whole);
      if (value == null) {
        return const Result.failed(ValidationError.unparseableAmount);
      }
      return value > 0
          ? Result.ok(value)
          : const Result.failed(ValidationError.nonPositiveAmount);
    }

    if (fraction.length > decimalPlaces) {
      return const Result.failed(ValidationError.fractionNotAllowed);
    }

    final padded = fraction.padRight(decimalPlaces, '0');
    // Built as a string and parsed once, so no floating-point multiply ever
    // touches the value.
    final combined = int.tryParse('$whole$padded');
    if (combined == null) {
      return const Result.failed(ValidationError.unparseableAmount);
    }
    return combined > 0
        ? Result.ok(combined)
        : const Result.failed(ValidationError.nonPositiveAmount);
  }

  /// Renders minor units for display.
  ///
  /// Always writes every digit. Abbreviating to "1.2M" would lose precision the
  /// user is entitled to see on a debt.
  static String format(
    int minor, {
    required int decimalPlaces,
    String? code,
    String locale = 'en',
  }) {
    final negative = minor < 0;
    final abs = minor.abs();

    final String text;
    if (decimalPlaces == 0) {
      text = NumberFormat.decimalPattern(locale).format(abs);
    } else {
      final unit = _pow10(decimalPlaces);
      final whole = abs ~/ unit;
      final frac = (abs % unit).toString().padLeft(decimalPlaces, '0');
      final wholeText = NumberFormat.decimalPattern(locale).format(whole);
      text = '$wholeText.$frac';
    }

    final signed = negative ? '-$text' : text;
    return code == null ? signed : '$signed $code';
  }

  static int _pow10(int exponent) {
    var result = 1;
    for (var i = 0; i < exponent; i++) {
      result *= 10;
    }
    return result;
  }

  /// Rewrites Eastern-Arabic and Persian digits as Latin ones.
  ///
  /// Exposed because a phone number typed on an Arabic keyboard arrives in the
  /// same mixed digit sets an amount does, and anything that has to hand those
  /// digits to another system needs the same folding.
  static String foldDigits(String input) => _normalizeDigits(input);

  static String _normalizeDigits(String input) {
    final buffer = StringBuffer();
    for (final rune in input.runes) {
      final char = String.fromCharCode(rune);
      final eastern = _eastern.indexOf(char);
      final persian = _persian.indexOf(char);
      if (eastern >= 0) {
        buffer.write(eastern);
      } else if (persian >= 0) {
        buffer.write(persian);
      } else if (char == '٫') {
        buffer.write('.');
      } else {
        buffer.write(char);
      }
    }
    return buffer.toString();
  }
}
