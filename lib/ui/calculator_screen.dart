import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/conversion.dart';
import '../data/ledger_repository.dart';
import 'theme/tokens.dart';

/// A calculator that hands its answer to the amount field.
///
/// Shopkeepers arrive at a figure before they write it down — six crates at
/// 4,500, half of what was owed, a price quoted in dollars. That arithmetic was
/// being done on a second phone or in the head, and a wrong sum typed into a
/// ledger is indistinguishable from a wrong sum agreed with a customer.
///
/// The **$** key is the reason this is in the app rather than beside it: it
/// drops the dollar rate on file straight into the sum, so `10 × $` is
/// `10 × 132.25` without anyone having to remember today's number.
///
/// Returns the result as a string for the field to parse, or null if the user
/// backed out — closing changes nothing, exactly like every other form here.
Future<String?> showCalculator(
  BuildContext context, {
  required int decimalPlaces,
  String? seed,
}) {
  return Navigator.push<String>(
    context,
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) =>
          CalculatorScreen(decimalPlaces: decimalPlaces, seed: seed),
    ),
  );
}

class CalculatorScreen extends ConsumerStatefulWidget {
  const CalculatorScreen({super.key, required this.decimalPlaces, this.seed});

  /// The precision of the currency the answer is going into, so the result is
  /// offered in a form that field can actually accept.
  final int decimalPlaces;

  /// Whatever was already typed in the amount field, so the calculator opens
  /// on the number the user was working with rather than on nothing.
  final String? seed;

  @override
  ConsumerState<CalculatorScreen> createState() => _CalculatorScreenState();
}

class _CalculatorScreenState extends ConsumerState<CalculatorScreen> {
  late String _expression = _seeded;

  String get _seeded {
    final seed = widget.seed?.trim().replaceAll(',', '') ?? '';
    return double.tryParse(seed) == null ? '' : seed;
  }

  void _press(String token) => setState(() => _expression += token);

  void _clear() => setState(() => _expression = '');

  void _backspace() => setState(() {
    if (_expression.isNotEmpty) {
      _expression = _expression.substring(0, _expression.length - 1);
    }
  });

  /// Folds the sum down to what it comes to, and carries on from there.
  ///
  /// Kept at full precision rather than rounded to the currency: the answer may
  /// be the first half of a longer sum, and rounding at every equals is how a
  /// figure drifts. It is rounded once, on the way into the field.
  void _equals() {
    final result = _Sum.evaluate(_expression);
    if (result == null) return;
    setState(() {
      final whole = result.truncateToDouble() == result;
      _expression = whole ? result.toStringAsFixed(0) : result.toString();
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final conversion = Conversion(
      usdRatePivot: ref.watch(usdRateProvider).valueOrNull,
    );
    final rate = conversion.usdRateLabel;
    final result = _Sum.evaluate(_expression);

    return Scaffold(
      appBar: AppBar(
        title: const Text('الآلة الحاسبة'),
        centerTitle: true,
        leading: const CloseButton(),
      ),
      body: SafeArea(
        child: Column(
          children: [
            // The sum, and what it comes to. Both are always on screen: an
            // answer with no working shown is a number nobody can check.
            Expanded(
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(Insets.lg),
                alignment: AlignmentDirectional.bottomEnd,
                child: SingleChildScrollView(
                  reverse: true,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        _expression.isEmpty ? '0' : _expression,
                        textAlign: TextAlign.end,
                        textDirection: TextDirection.ltr,
                        style: theme.textTheme.headlineSmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: Insets.sm),
                      Text(
                        result == null
                            ? '—'
                            : _Sum.format(result, widget.decimalPlaces),
                        textDirection: TextDirection.ltr,
                        style: theme.textTheme.displaySmall?.copyWith(
                          fontWeight: FontWeight.w800,
                          color: result == null
                              ? theme.colorScheme.outline
                              : theme.colorScheme.onSurface,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (rate != null)
              Padding(
                padding: const EdgeInsets.only(bottom: Insets.sm),
                child: Text(
                  '\$ = $rate ل.س ج',
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: theme.colorScheme.outline,
                  ),
                ),
              ),
            _Keypad(
              // Disabled rather than hidden when there is no rate: the key is
              // part of what this screen is for, and its absence would read as
              // the calculator being a different, smaller thing today.
              rate: conversion.hasUsdRate ? conversion.usdRateLabel : null,
              onDigit: _press,
              onClear: _clear,
              onBackspace: _backspace,
              onEquals: result == null ? null : _equals,
            ),
            Padding(
              padding: const EdgeInsets.all(Insets.md),
              child: SizedBox(
                height: 52,
                child: FilledButton.icon(
                  // Nothing to hand over until the sum reads as a number.
                  onPressed: result == null
                      ? null
                      : () => Navigator.pop(
                          context,
                          _Sum.format(result, widget.decimalPlaces),
                        ),
                  icon: const Icon(Icons.check),
                  label: const Text('استخدام النتيجة'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Keypad extends StatelessWidget {
  const _Keypad({
    required this.rate,
    required this.onDigit,
    required this.onClear,
    required this.onBackspace,
    required this.onEquals,
  });

  /// The dollar rate as a plain number, or null when none is on file.
  final String? rate;
  final ValueChanged<String> onDigit;
  final VoidCallback onClear;
  final VoidCallback onBackspace;

  /// Null while the sum does not yet read as a number.
  final VoidCallback? onEquals;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    // Left to right, as arithmetic is written everywhere including here: the
    // keypad is the one part of an Arabic screen that is not mirrored, because
    // a phone's dialler is not either.
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Insets.md),
        child: Column(
          children: [
            _Row(
              children: [
                _Key('C', onTap: onClear, tint: theme.colorScheme.error),
                _Key('(', onTap: () => onDigit('(')),
                _Key(')', onTap: () => onDigit(')')),
                _Key('÷', onTap: () => onDigit('÷'), operator: true),
              ],
            ),
            _Row(
              children: [
                _Key('7', onTap: () => onDigit('7')),
                _Key('8', onTap: () => onDigit('8')),
                _Key('9', onTap: () => onDigit('9')),
                _Key('×', onTap: () => onDigit('×'), operator: true),
              ],
            ),
            _Row(
              children: [
                _Key('4', onTap: () => onDigit('4')),
                _Key('5', onTap: () => onDigit('5')),
                _Key('6', onTap: () => onDigit('6')),
                _Key('−', onTap: () => onDigit('-'), operator: true),
              ],
            ),
            _Row(
              children: [
                _Key('1', onTap: () => onDigit('1')),
                _Key('2', onTap: () => onDigit('2')),
                _Key('3', onTap: () => onDigit('3')),
                _Key('+', onTap: () => onDigit('+'), operator: true),
              ],
            ),
            _Row(
              children: [
                _Key(
                  '\$',
                  // Drops the rate itself into the sum, not a symbol standing
                  // for it: what the user then sees is the arithmetic they are
                  // actually doing.
                  onTap: rate == null ? null : () => onDigit(rate!),
                  tint: theme.colorScheme.primary,
                ),
                _Key('0', onTap: () => onDigit('0')),
                _Key('.', onTap: () => onDigit('.')),
                _Key('⌫', onTap: onBackspace),
              ],
            ),
            // Full width, because it does something to the whole sum rather
            // than adding another character to it. Folding the answer back into
            // the line is what lets one figure become the start of the next.
            Padding(
              padding: const EdgeInsets.all(Insets.xs),
              child: Material(
                color: theme.colorScheme.primary.withValues(
                  alpha: onEquals == null ? 0.06 : 0.16,
                ),
                borderRadius: Corners.mdAll,
                child: InkWell(
                  onTap: onEquals,
                  borderRadius: Corners.mdAll,
                  child: SizedBox(
                    height: 48,
                    child: Center(
                      child: Text(
                        '=',
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.bold,
                          color: onEquals == null
                              ? theme.colorScheme.outlineVariant
                              : theme.colorScheme.primary,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) =>
      Row(children: [for (final child in children) Expanded(child: child)]);
}

class _Key extends StatelessWidget {
  const _Key(
    this.label, {
    required this.onTap,
    this.operator = false,
    this.tint,
  });

  final String label;
  final VoidCallback? onTap;
  final bool operator;
  final Color? tint;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final enabled = onTap != null;
    final colour =
        tint ??
        (operator ? theme.colorScheme.primary : theme.colorScheme.onSurface);

    return Padding(
      padding: const EdgeInsets.all(Insets.xs),
      child: Material(
        color: operator || tint != null
            ? colour.withValues(alpha: 0.10)
            : theme.colorScheme.surfaceContainerHighest,
        borderRadius: Corners.mdAll,
        child: InkWell(
          onTap: onTap,
          borderRadius: Corners.mdAll,
          child: SizedBox(
            height: 56,
            child: Center(
              child: Text(
                label,
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.bold,
                  color: enabled ? colour : theme.colorScheme.outlineVariant,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Reads and evaluates the typed sum.
///
/// Shunting-yard rather than left-to-right: `100 + 2 × 50` is 200, and a
/// calculator that answers 5,100 is worse than no calculator, because the user
/// has no reason to check it.
abstract final class _Sum {
  /// The value of [input], or null when it is not yet a complete sum.
  static double? evaluate(String input) {
    final tokens = _tokenise(input);
    if (tokens.isEmpty) return null;

    final output = <Object>[];
    final operators = <String>[];

    for (final token in tokens) {
      if (token is double) {
        output.add(token);
      } else if (token == '(') {
        operators.add(token as String);
      } else if (token == ')') {
        while (operators.isNotEmpty && operators.last != '(') {
          output.add(operators.removeLast());
        }
        if (operators.isEmpty) return null; // unbalanced
        operators.removeLast();
      } else {
        final op = token as String;
        while (operators.isNotEmpty &&
            operators.last != '(' &&
            _precedence(operators.last) >= _precedence(op)) {
          output.add(operators.removeLast());
        }
        operators.add(op);
      }
    }
    while (operators.isNotEmpty) {
      final op = operators.removeLast();
      if (op == '(') return null; // unbalanced
      output.add(op);
    }

    final stack = <double>[];
    for (final item in output) {
      if (item is double) {
        stack.add(item);
        continue;
      }
      if (stack.length < 2) return null;
      final b = stack.removeLast();
      final a = stack.removeLast();
      final value = switch (item as String) {
        '+' => a + b,
        '-' => a - b,
        '×' => a * b,
        '÷' => b == 0 ? double.nan : a / b,
        _ => double.nan,
      };
      if (value.isNaN || value.isInfinite) return null;
      stack.add(value);
    }
    return stack.length == 1 ? stack.single : null;
  }

  static int _precedence(String op) => op == '×' || op == '÷' ? 2 : 1;

  /// Splits the string into numbers and operators, and returns nothing at all
  /// if it cannot — a half-typed sum has no value, and showing one for it would
  /// be inventing an answer.
  static List<Object> _tokenise(String input) {
    final tokens = <Object>[];
    final number = StringBuffer();

    void flush() {
      if (number.isEmpty) return;
      final value = double.tryParse(number.toString());
      number.clear();
      if (value != null) tokens.add(value);
    }

    for (final char in input.split('')) {
      if (RegExp(r'[0-9.]').hasMatch(char)) {
        number.write(char);
      } else if ('+-×÷()'.contains(char)) {
        flush();
        tokens.add(char);
      }
    }
    flush();
    return tokens;
  }

  /// The answer, at the precision of the currency it is going into. A figure
  /// the amount field would refuse is not an answer.
  static String format(double value, int decimalPlaces) =>
      value.toStringAsFixed(decimalPlaces);
}
