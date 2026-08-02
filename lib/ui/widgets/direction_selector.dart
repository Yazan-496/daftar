import 'package:flutter/material.dart';

import '../../data/models.dart';
import '../theme/ledger_colors.dart';
import '../theme/motion.dart';
import '../theme/tokens.dart';

/// The لك / عليك choice, as two coloured buttons.
///
/// This was a plain [SegmentedButton]: both halves in the same primary tint,
/// which made the single most consequential field on the form -- which way the
/// money runs -- look exactly like the currency selector sitting under it.
/// Choosing a side now paints it in that side's own colour: the same green and
/// red the ledger uses for the figures themselves, so the form and the list
/// agree about what لك looks like.
///
/// Colour is never the only signal (constitution Principle III). Both sides
/// always carry their word and their arrow, and the chosen one is additionally
/// the only one that is filled and heavily bordered. In grayscale, or to a
/// red-green colour-blind reader, nothing is lost.
class DirectionSelector extends StatelessWidget {
  const DirectionSelector({
    super.key,
    required this.value,
    required this.onChanged,
    this.axis = Axis.horizontal,
  });

  final EntryDirection value;
  final ValueChanged<EntryDirection> onChanged;

  /// Side by side, or stacked.
  ///
  /// Stacked is for sitting beside the fields it applies to rather than above
  /// them, where the pair takes its height from whatever it is standing next
  /// to. Both sides always split that height evenly, so neither reads as the
  /// default choice.
  final Axis axis;

  @override
  Widget build(BuildContext context) {
    final options = [
      for (final direction in EntryDirection.values)
        Expanded(
          child: _Option(
            direction: direction,
            selected: value == direction,
            onTap: () => onChanged(direction),
          ),
        ),
    ];

    return axis == Axis.horizontal
        ? Row(
            children: [
              options.first,
              const SizedBox(width: Insets.sm),
              options.last,
            ],
          )
        : Column(
            children: [
              options.first,
              const SizedBox(height: Insets.sm),
              options.last,
            ],
          );
  }
}

class _Option extends StatelessWidget {
  const _Option({
    required this.direction,
    required this.selected,
    required this.onTap,
  });

  final EntryDirection direction;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ledger = LedgerColors.of(context);
    final colour = ledger.forDirection(direction);

    // Unselected sides stay on the same surface the input fields use, so the
    // pair reads as one control with one side switched on -- not as two
    // buttons, one of which happens to be greyed.
    final background = selected
        ? ledger.containerFor(direction)
        : theme.colorScheme.surfaceContainerHighest;
    final foreground = selected
        ? ledger.onContainerFor(direction)
        : theme.colorScheme.onSurfaceVariant;

    return Semantics(
      button: true,
      selected: selected,
      label: direction.label,
      child: AnimatedContainer(
        duration: Motion.of(context, Motion.instant),
        curve: Motion.enterCurve,
        decoration: BoxDecoration(
          color: background,
          borderRadius: Corners.mdAll,
          border: Border.all(
            color: selected ? colour : theme.colorScheme.outlineVariant,
            width: selected ? 1 : Sizes.border,
          ),
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onTap,
            borderRadius: Corners.mdAll,
            // A floor rather than a fixed height: laid out horizontally there
            // is nothing to take a height from, and stacked beside a pair of
            // fields the parent has already decided how tall this is.
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: Sizes.touchTarget),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    direction == EntryDirection.credit
                        ? Icons.south_west
                        : Icons.north_east,
                    size: 17,
                    color: selected ? colour : theme.colorScheme.outline,
                  ),
                  const SizedBox(width: Insets.xs + 2),
                  // Two short words. At `titleMedium` they filled the button
                  // edge to edge and the control read as two headings rather
                  // than a choice.
                  Text(
                    direction.label,
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: foreground,
                      fontWeight: selected ? FontWeight.bold : FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
