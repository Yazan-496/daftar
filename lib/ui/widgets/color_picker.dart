import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/tokens.dart';
import 'person_avatar.dart';

/// Lets the user choose the colour of an account's disc, from a wheel.
///
/// Hue runs round the circle and saturation runs out from the middle, so every
/// colour and every strength of it is one drag away — the centre is grey, the
/// rim is full colour, and everything in between is available.
///
/// Lightness is not on the wheel. The initial is written in white on this
/// colour, and a picker that offers pale yellow offers an unreadable disc; the
/// avatar re-lights whatever is chosen to the palette's own lightness. What the
/// user picks is the colour, and what the app guarantees is that it can be read.
///
/// Returns the chosen ARGB value, whether it changed at all, and null for
/// "back to the colour the name produces" — three outcomes, because a dismissed
/// sheet must not clear a colour the user spent a moment choosing.
Future<({bool changed, int? value})> showAccountColorPicker(
  BuildContext context, {
  required String name,
  required int? current,
}) async {
  final result = await showModalBottomSheet<Object?>(
    context: context,
    isScrollControlled: true,
    builder: (sheet) => _ColorSheet(name: name, current: current),
  );
  return _readChoice(result);
}

/// Distinguishes "cleared" from "dismissed", which a bare `int?` cannot.
class _Cleared {
  const _Cleared();
}

({bool changed, int? value}) _readChoice(Object? result) => switch (result) {
  _Cleared() => (changed: true, value: null),
  final int argb => (changed: true, value: argb),
  _ => (changed: false, value: null),
};

class _ColorSheet extends StatefulWidget {
  const _ColorSheet({required this.name, required this.current});

  final String name;
  final int? current;

  @override
  State<_ColorSheet> createState() => _ColorSheetState();
}

class _ColorSheetState extends State<_ColorSheet> {
  /// Where the thumb sits, in wheel coordinates: hue in degrees, saturation
  /// from 0 at the centre to 1 at the rim.
  late double _hue;
  late double _saturation;

  @override
  void initState() {
    super.initState();
    final start = widget.current == null
        ? null
        : HSLColor.fromColor(Color(widget.current!));
    _hue = start?.hue ?? 168;
    _saturation = start?.saturation ?? 0.7;
  }

  /// The colour the wheel currently reads, at the palette's own lightness so
  /// the preview is the disc the user will actually get.
  Color get _picked => HSLColor.fromAHSL(1, _hue, _saturation, 0.4).toColor();

  void _onTouch(Offset local, Size size) {
    final radius = math.min(size.width, size.height) / 2;
    final centre = Offset(size.width / 2, size.height / 2);
    final delta = local - centre;
    final distance = delta.distance;

    setState(() {
      // atan2 gives radians anticlockwise from the +x axis; the wheel is drawn
      // clockwise from the same place, so the sign flips.
      _hue = (math.atan2(delta.dy, delta.dx) * 180 / math.pi + 360) % 360;
      // Past the rim the thumb stops at it rather than the drag being ignored,
      // so a finger that runs off the wheel keeps picking the strong colours
      // instead of the picker going dead under it.
      _saturation = (distance / radius).clamp(0.0, 1.0);
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          Insets.lg,
          Insets.md,
          Insets.lg,
          Insets.lg,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                // The disc as it will look, updating under the finger.
                PersonAvatar(
                  name: widget.name,
                  size: 48,
                  colorValue: _picked.toARGB32(),
                ),
                const SizedBox(width: Insets.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('لون الحساب', style: theme.textTheme.titleMedium),
                      Text(
                        widget.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.outline,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: Insets.lg),
            Center(
              child: SizedBox(
                width: 240,
                height: 240,
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final size = constraints.biggest;
                    return GestureDetector(
                      onPanDown: (d) => _onTouch(d.localPosition, size),
                      onPanUpdate: (d) => _onTouch(d.localPosition, size),
                      child: CustomPaint(
                        painter: _WheelPainter(
                          hue: _hue,
                          saturation: _saturation,
                          ring: theme.colorScheme.outlineVariant,
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
            const SizedBox(height: Insets.lg),
            Row(
              children: [
                Expanded(
                  child: TextButton.icon(
                    onPressed: widget.current == null
                        ? null
                        : () =>
                              Navigator.pop<Object?>(context, const _Cleared()),
                    icon: const Icon(Icons.restart_alt),
                    label: const Text('الافتراضي'),
                  ),
                ),
                const SizedBox(width: Insets.md),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: () =>
                        Navigator.pop<Object?>(context, _picked.toARGB32()),
                    icon: const Icon(Icons.check),
                    label: const Text('حفظ'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// The wheel: hue round it, saturation out from the middle.
class _WheelPainter extends CustomPainter {
  const _WheelPainter({
    required this.hue,
    required this.saturation,
    required this.ring,
  });

  final double hue;
  final double saturation;
  final Color ring;

  @override
  void paint(Canvas canvas, Size size) {
    final radius = math.min(size.width, size.height) / 2;
    final centre = Offset(size.width / 2, size.height / 2);
    final circle = Rect.fromCircle(center: centre, radius: radius);

    // Hue, all the way round. Both ends of the sweep are the same red so the
    // wheel closes without a seam.
    canvas.drawCircle(
      centre,
      radius,
      Paint()
        ..shader = SweepGradient(
          colors: [
            for (var degree = 0; degree <= 360; degree += 30)
              HSLColor.fromAHSL(1, degree % 360, 1, 0.5).toColor(),
          ],
        ).createShader(circle),
    );

    // Saturation, washing out to grey at the middle.
    canvas.drawCircle(
      centre,
      radius,
      Paint()
        ..shader = RadialGradient(
          colors: [
            HSLColor.fromAHSL(1, 0, 0, 0.5).toColor(),
            HSLColor.fromAHSL(0, 0, 0, 0.5).toColor(),
          ],
        ).createShader(circle),
    );

    canvas.drawCircle(
      centre,
      radius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = Sizes.border
        ..color = ring,
    );

    // The thumb, where the colour is being taken from. A white ring with a dark
    // one inside it reads on every colour the wheel can produce.
    final thumb =
        centre + Offset.fromDirection(hue * math.pi / 180, saturation * radius);
    canvas
      ..drawCircle(
        thumb,
        13,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..color = Colors.white,
      )
      ..drawCircle(
        thumb,
        14.5,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1
          ..color = Colors.black.withValues(alpha: 0.35),
      );
  }

  @override
  bool shouldRepaint(_WheelPainter oldDelegate) =>
      oldDelegate.hue != hue ||
      oldDelegate.saturation != saturation ||
      oldDelegate.ring != ring;
}
