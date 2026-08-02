import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/ledger_repository.dart';
import '../../data/models.dart';
import '../theme/motion.dart';

/// The lira tab's label, with the denomination switch built into it.
///
/// The switch used to be a hidden gesture -- swipe the label upwards, or hold
/// it -- with a small chevron as the only hint. Nobody found it. An affordance
/// that has to be explained is not an affordance, and this one hid the single
/// most consequential setting on the screen: which lira every figure on the
/// page is being read in.
///
/// It is now a button that looks like a button, sitting next to the name it
/// changes. It works whether or not the lira page is the one on show, so it
/// never needs the tab to be selected first.
///
/// Display only: every entry keeps the denomination it was recorded in, and the
/// two are related by the fixed 100:1 redenomination ratio, never a rate
/// (Principle IV).
class LiraTabLabel extends ConsumerWidget {
  const LiraTabLabel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final current = ref.watch(liraDisplayProvider);
    final isNew = current == CurrencyIds.newLira;

    // The tab bar tints its label for the selected and unselected states, and
    // the switch has to follow it or it will vanish against one of them.
    final colour = DefaultTextStyle.of(context).style.color ??
        Theme.of(context).colorScheme.onSurface;

    void toggle() => ref.read(liraDisplayProvider.notifier).state =
        isNew ? CurrencyIds.oldLira : CurrencyIds.newLira;

    return Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        AnimatedSwitcher(
          duration: Motion.of(context, Motion.quick),
          transitionBuilder: (child, animation) => FadeTransition(
            opacity: animation,
            child: SlideTransition(
              position: Tween(
                begin: const Offset(0, 0.4),
                end: Offset.zero,
              ).animate(animation),
              child: child,
            ),
          ),
          child: Text(
            isNew ? 'ليرة جديدة' : 'ليرة قديمة',
            key: ValueKey(current),
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
        ),
        const SizedBox(width: 6),
        // Reads as a control at a glance: a filled disc with the two-way arrow
        // that means "swap" everywhere else in the app.
        Material(
          color: colour.withValues(alpha: 0.18),
          shape: const CircleBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: toggle,
            child: Padding(
              padding: const EdgeInsets.all(4),
              child: Icon(Icons.swap_horiz, size: 15, color: colour),
            ),
          ),
        ),
      ],
    );
  }
}
