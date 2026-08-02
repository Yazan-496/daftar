import 'dart:math' as math;

import 'package:flutter/material.dart';

/// The app's mark: the Syrian flag as a disc, ruled like a ledger page.
///
/// The splash draws this in stages; everywhere else uses it whole. Having one
/// implementation means the identity established on launch is the same shape
/// that appears in the app bar and behind the ledger, rather than the splash
/// promising something the rest of the app never mentions again.
class LedgerMark extends StatelessWidget {
  const LedgerMark({
    super.key,
    this.size = 28,
    this.opacity = 1,
    this.rim = true,
  });

  final double size;

  /// Below 1 the mark reads as a watermark rather than a logo.
  final double opacity;

  /// The dark outline. Wanted on light surfaces, dropped when the mark is a
  /// faint watermark and the outline would be the only thing visible.
  final bool rim;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: Opacity(
        opacity: opacity,
        child: CustomPaint(painter: LedgerMarkPainter(rim: rim)),
      ),
    );
  }
}

/// Paints the mark at whatever size it is given.
class LedgerMarkPainter extends CustomPainter {
  const LedgerMarkPainter({this.rim = true});

  final bool rim;

  static const green = Color(0xFF007A3D);
  static const white = Color(0xFFFFFFFF);
  static const black = Color(0xFF111111);
  static const red = Color(0xFFCE1126);

  @override
  void paint(Canvas canvas, Size size) {
    final centre = Offset(size.width / 2, size.height / 2);
    final radius = size.shortestSide / 2;
    final circle = Rect.fromCircle(center: centre, radius: radius);

    canvas.save();
    canvas.clipPath(Path()..addOval(circle));

    // The bands are pushed up into the top half, leaving the lower third clear
    // black for the dollar and the rules. Same proportions as the launcher
    // icon, which is the point: one mark, drawn twice.
    final greenTo = circle.top + circle.height * 0.28;
    final whiteTo = circle.top + circle.height * 0.56;
    canvas.drawRect(
      Rect.fromLTRB(circle.left, circle.top, circle.right, greenTo),
      Paint()..color = green,
    );
    canvas.drawRect(
      Rect.fromLTRB(circle.left, greenTo, circle.right, whiteTo),
      Paint()..color = white,
    );
    canvas.drawRect(
      Rect.fromLTRB(circle.left, whiteTo, circle.right, circle.bottom),
      Paint()..color = black,
    );

    // Spacing is a little wider than the real flag's: at small sizes adjacent
    // points otherwise bleed together.
    for (final fraction in [0.32, 0.50, 0.68]) {
      _star(
        canvas,
        Offset(circle.left + circle.width * fraction, (greenTo + whiteTo) / 2),
        (whiteTo - greenTo) * 0.30,
      );
    }

    // Ruled lines across the lower band, inset to follow the circle.
    //
    // Drawn *before* the dollar, so they run behind it: a ledger page with a
    // figure written across it, rather than a figure parked above some lines.
    //
    // Skipped below 40pt, where two rules a few percent of the height apart
    // collapse into a grey smudge along the bottom of the disc. The flag and
    // the dollar are still unmistakably the same object at that size.
    final rule = Paint()
      ..color = white
      ..strokeCap = StrokeCap.round
      ..strokeWidth = size.height * 0.030;
    if (size.shortestSide >= 40) {
      for (final fraction in const [0.735, 0.845]) {
        final y = circle.top + circle.height * fraction;
        final dy = y - centre.dy;
        final half = math.sqrt(math.max(radius * radius - dy * dy, 1));
        final inset = radius * 0.13;
        canvas.drawLine(
          Offset(centre.dx - half + inset, y),
          Offset(centre.dx + half - inset, y),
          rule,
        );
      }
    }

    // The dollar, over the rules.
    //
    // Kept at every size the mark is used at, unlike the rules: it is a single
    // bold shape that survives being 8 pixels tall, and it is half of what the
    // mark says — a Syrian ledger that also counts in dollars.
    _dollar(
      canvas,
      Offset(centre.dx, circle.top + circle.height * 0.755),
      circle.height * 0.30,
    );

    canvas.restore();

    if (rim) {
      canvas.drawCircle(
        centre,
        radius - 1,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = size.width * 0.022
          ..color = black,
      );
    }
  }

  /// The dollar sign, centred on [centre] and about [height] tall.
  ///
  /// Painted twice: a dark halo first, then the white glyph inside it. The halo
  /// is what makes the rules read as passing *behind* the figure — without it
  /// a white line meets a white glyph and the two merge into one shape.
  void _dollar(Canvas canvas, Offset centre, double height) {
    // The glyph occupies roughly three quarters of its em box, so the point
    // size has to be larger than the height wanted.
    final fontSize = height / 0.75;

    TextPainter paint(Paint style) => TextPainter(
      text: TextSpan(
        text: r'$',
        style: TextStyle(
          fontFamily: 'Quicksand',
          fontSize: fontSize,
          fontWeight: FontWeight.bold,
          foreground: style,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();

    final halo = paint(
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = height * 0.22
        ..strokeJoin = StrokeJoin.round
        ..color = black,
    );
    final fill = paint(Paint()..color = white);

    final at = Offset(centre.dx - fill.width / 2, centre.dy - fill.height / 2);
    halo.paint(canvas, at);
    fill.paint(canvas, at);
  }

  void _star(Canvas canvas, Offset centre, double radius) {
    final path = Path();
    for (var i = 0; i < 10; i++) {
      final angle = math.pi / 2 + i * math.pi / 5;
      final r = i.isEven ? radius : radius * 0.382;
      final point = Offset(
        centre.dx + r * math.cos(angle),
        centre.dy - r * math.sin(angle),
      );
      i == 0
          ? path.moveTo(point.dx, point.dy)
          : path.lineTo(point.dx, point.dy);
    }
    path.close();
    canvas.drawPath(path, Paint()..color = red);
  }

  @override
  bool shouldRepaint(LedgerMarkPainter old) => old.rim != rim;
}
