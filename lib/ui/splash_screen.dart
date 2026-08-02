import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/ledger_repository.dart';
import 'theme/motion.dart';

/// Holds the splash over the app until it is genuinely ready.
///
/// The splash is an **overlay**, not a sibling in a switcher: the app is built
/// underneath from the first frame and the splash simply fades off it. An
/// AnimatedSwitcher sized and composited both screens together, which is what
/// left the splash painting across only part of the display.
///
/// The wait is real work. Opening the database runs the schema migration and
/// the currency seed, which takes visible time on a low-end device.
class SplashGate extends ConsumerStatefulWidget {
  const SplashGate({super.key, required this.child});

  final Widget child;

  /// Long enough for the mark to arrive and settle.
  static const _minimum = Duration(milliseconds: 2600);

  /// If the database is slower than this, hand over anyway and let the ledger
  /// show its own loading state rather than stranding the user here.
  static const _ceiling = Duration(seconds: 8);

  @override
  ConsumerState<SplashGate> createState() => _SplashGateState();
}

class _SplashGateState extends ConsumerState<SplashGate> {
  var _covered = true;

  @override
  void initState() {
    super.initState();
    _prepare();
  }

  Future<void> _prepare() async {
    final started = DateTime.now();

    // Touching the repository forces the database open, which is where the
    // migration and seeding happen. A failure is not fatal to the splash: the
    // ledger shows its own error state, and stranding the user on a decorative
    // screen would be worse.
    try {
      await ref
          .read(ledgerRepositoryProvider)
          .listCurrencies()
          .timeout(SplashGate._ceiling);
    } catch (_) {
      // Fall through and hand over anyway.
    }

    final remaining =
        SplashGate._minimum - DateTime.now().difference(started);
    if (remaining > Duration.zero) await Future<void>.delayed(remaining);

    if (mounted) setState(() => _covered = false);
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        widget.child,
        // Fades and lifts away, so the ledger reads as having been underneath
        // the whole time.
        IgnorePointer(
          ignoring: !_covered,
          child: AnimatedOpacity(
            opacity: _covered ? 1 : 0,
            duration: const Duration(milliseconds: 620),
            curve: Curves.easeInCubic,
            child: AnimatedScale(
              scale: _covered ? 1 : 1.15,
              duration: const Duration(milliseconds: 620),
              curve: Curves.easeInCubic,
              child: const SplashScreen(),
            ),
          ),
        ),
      ],
    );
  }
}

/// The opening frame: the ledger mark arrives from a distance over a moving
/// field of colour.
class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with TickerProviderStateMixin {
  /// One-shot: the arrival and everything that follows it.
  late final AnimationController _reveal = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2400),
  )..forward();

  /// Continuous: the background, the orbits, the sheen.
  late final AnimationController _ambient = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 14),
  )..repeat();

  @override
  void dispose() {
    _reveal.dispose();
    _ambient.dispose();
    super.dispose();
  }

  double _stage(double start, double end, {Curve curve = Curves.easeOutCubic}) {
    final t = ((_reveal.value - start) / (end - start)).clamp(0.0, 1.0);
    return curve.transform(t);
  }

  @override
  Widget build(BuildContext context) {
    final still = Motion.isDisabled(context);

    return Material(
      color: const Color(0xFF04140F),
      child: SizedBox.expand(
        child: AnimatedBuilder(
          animation: Listenable.merge([_reveal, _ambient]),
          builder: (context, _) {
            final drift = still ? 0.0 : _ambient.value;

            // The approach: the mark starts far away and small, decelerating
            // hard as it lands.
            final approach =
                still ? 1.0 : _stage(0.0, 0.42, curve: Curves.easeOutExpo);
            final bands = still ? 1.0 : _stage(0.30, 0.66);
            final stars =
                still ? 1.0 : _stage(0.48, 0.82, curve: Curves.elasticOut);
            final rules = still ? 1.0 : _stage(0.58, 0.90);
            final title = still ? 1.0 : _stage(0.66, 0.94);
            final subtitle = still ? 1.0 : _stage(0.78, 1.0);

            return Stack(
              fit: StackFit.expand,
              children: [
                // Moving field of colour. Painted across the whole surface so
                // there is never a flat, dead area.
                Positioned.fill(
                  child: CustomPaint(painter: _FieldPainter(t: drift)),
                ),
                // Rings expanding outward from where the mark lands, like the
                // wake of its arrival.
                Positioned.fill(
                  child: CustomPaint(
                    painter: _WakePainter(t: drift, strength: approach),
                  ),
                ),
                Positioned.fill(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Transform.scale(
                        // From far away to here.
                        scale: 0.12 + 0.88 * approach,
                        child: Opacity(
                          opacity: approach.clamp(0.0, 1.0),
                          child: SizedBox(
                            width: 200,
                            height: 200,
                            child: CustomPaint(
                              painter: _MarkPainter(
                                bands: bands,
                                stars: stars,
                                rules: rules,
                                sweep: drift,
                                still: still,
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 38),
                      _Wordmark(progress: title),
                      const SizedBox(height: 12),
                      Opacity(
                        opacity: subtitle,
                        child: Transform.translate(
                          offset: Offset(0, 12 * (1 - subtitle)),
                          child: const Text(
                            'بالليرة الجديدة',
                            style: TextStyle(
                              color: Color(0xFF8FD6C0),
                              fontSize: 15,
                              letterSpacing: 1.6,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 60,
                  child: Opacity(
                    opacity: subtitle,
                    child: _Pulse(t: drift, still: still),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// The app name, its letters settling in from wide apart.
class _Wordmark extends StatelessWidget {
  const _Wordmark({required this.progress});

  final double progress;

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: progress,
      child: Transform.translate(
        offset: Offset(0, 18 * (1 - progress)),
        child: Text(
          'دفتر الحسابات',
          textAlign: TextAlign.center,
          style: TextStyle(
            color: Colors.white,
            fontSize: 32,
            fontWeight: FontWeight.bold,
            // Wide at first, closing as it settles: the type arrives rather
            // than appearing.
            letterSpacing: 10 * (1 - progress),
            shadows: const [Shadow(color: Color(0x6600E5A0), blurRadius: 28)],
          ),
        ),
      ),
    );
  }
}

/// A slow, living background: drifting colour fields over a rotating wash.
///
/// Radial gradients rather than a real blur — a full-screen BackdropFilter is
/// the fastest way to make a low-end phone stutter on first launch.
class _FieldPainter extends CustomPainter {
  const _FieldPainter({required this.t});

  final double t;

  static const _fields = [
    (Color(0xFF00E5A0), 0.55, 0.9),
    (Color(0xFF1DB4C9), 0.46, 1.3),
    (Color(0xFF0E7A52), 0.62, 0.6),
    (Color(0xFFCE1126), 0.24, 1.7),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;

    // Base wash, rotating slowly so nothing on screen is ever truly static.
    canvas.drawRect(
      rect,
      Paint()
        ..shader = SweepGradient(
          center: Alignment.center,
          startAngle: 0,
          endAngle: math.pi * 2,
          colors: const [
            Color(0xFF04140F),
            Color(0xFF0A2E24),
            Color(0xFF06231E),
            Color(0xFF0B3A2E),
            Color(0xFF04140F),
          ],
          transform: GradientRotation(t * math.pi * 2),
        ).createShader(rect),
    );

    for (var i = 0; i < _fields.length; i++) {
      final (colour, radiusFactor, speed) = _fields[i];
      final phase = t * 2 * math.pi * speed + i * 1.7;
      final centre = Offset(
        size.width * (0.5 + 0.34 * math.cos(phase * 0.7 + i)),
        size.height * (0.45 + 0.30 * math.sin(phase * 0.5 + i * 1.3)),
      );
      final radius = size.shortestSide * radiusFactor;

      canvas.drawCircle(
        centre,
        radius,
        Paint()
          ..blendMode = BlendMode.plus
          ..shader = RadialGradient(
            colors: [
              colour.withValues(alpha: 0.20),
              colour.withValues(alpha: 0),
            ],
          ).createShader(Rect.fromCircle(center: centre, radius: radius)),
      );
    }

    // Vignette, to keep the eye on the middle.
    canvas.drawRect(
      rect,
      Paint()
        ..shader = RadialGradient(
          colors: const [Color(0x00000000), Color(0x99000000)],
          stops: const [0.55, 1],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(_FieldPainter old) => old.t != t;
}

/// Rings and orbiting motes centred where the mark lands.
class _WakePainter extends CustomPainter {
  const _WakePainter({required this.t, required this.strength});

  final double t;

  /// Follows the mark's arrival, so the wake builds as it lands.
  final double strength;

  @override
  void paint(Canvas canvas, Size size) {
    if (strength <= 0.01) return;

    // Sits on the mark, which is above centre because the wordmark follows it.
    final centre = Offset(size.width / 2, size.height / 2 - 60);
    final base = size.shortestSide;

    // Three rings, each expanding and fading on its own phase.
    for (var i = 0; i < 3; i++) {
      final phase = (t * 1.6 + i / 3) % 1.0;
      final radius = base * (0.16 + 0.46 * phase);
      final fade = (1 - phase) * 0.34 * strength;
      if (fade <= 0) continue;
      canvas.drawCircle(
        centre,
        radius,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4
          ..color = const Color(0xFF00E5A0).withValues(alpha: fade),
      );
    }

    // Motes orbiting the mark at two radii.
    for (var i = 0; i < 10; i++) {
      final ring = i.isEven ? 0.30 : 0.40;
      final speed = i.isEven ? 1.0 : -0.7;
      final angle = t * 2 * math.pi * speed + i * (math.pi * 2 / 5);
      final radius = base * ring;
      final point = Offset(
        centre.dx + radius * math.cos(angle),
        centre.dy + radius * math.sin(angle) * 0.62,
      );
      final twinkle = (math.sin(t * 2 * math.pi * 3 + i) + 1) / 2;
      canvas.drawCircle(
        point,
        1.6 + 1.4 * twinkle,
        Paint()
          ..color = const Color(0xFF7CF3CE)
              .withValues(alpha: (0.18 + 0.42 * twinkle) * strength),
      );
    }
  }

  @override
  bool shouldRepaint(_WakePainter old) =>
      old.t != t || old.strength != strength;
}

/// The ledger mark: the Syrian flag as a disc, with ruled lines across it.
class _MarkPainter extends CustomPainter {
  const _MarkPainter({
    required this.bands,
    required this.stars,
    required this.rules,
    required this.sweep,
    required this.still,
  });

  final double bands;
  final double stars;
  final double rules;
  final double sweep;
  final bool still;

  static const _green = Color(0xFF007A3D);
  static const _white = Color(0xFFFFFFFF);
  static const _black = Color(0xFF111111);
  static const _red = Color(0xFFCE1126);

  @override
  void paint(Canvas canvas, Size size) {
    final centre = Offset(size.width / 2, size.height / 2);
    final radius = size.shortestSide / 2;
    final circle = Rect.fromCircle(center: centre, radius: radius);

    // Halo, so the mark sits in the background rather than on it.
    canvas.drawCircle(
      centre,
      radius * 1.4,
      Paint()
        ..shader = RadialGradient(
          colors: const [Color(0x5500E5A0), Color(0x0000E5A0)],
        ).createShader(Rect.fromCircle(center: centre, radius: radius * 1.4)),
    );

    canvas.save();
    canvas.clipPath(Path()..addOval(circle));

    // Bands wipe downward as they arrive.
    final band = circle.height / 3;
    final revealed = circle.top + circle.height * bands;

    void fill(double top, double bottom, Color colour) {
      final clipped = math.min(bottom, revealed);
      if (clipped <= top) return;
      canvas.drawRect(
        Rect.fromLTRB(circle.left, top, circle.right, clipped),
        Paint()..color = colour,
      );
    }

    fill(circle.top, circle.top + band, _green);
    fill(circle.top + band, circle.top + band * 2, _white);
    fill(circle.top + band * 2, circle.bottom, _black);

    // Stars, arriving one after another with a little spin.
    if (stars > 0) {
      final starY = circle.top + band * 1.5;
      for (var i = 0; i < 3; i++) {
        final delay = i * 0.16;
        final t = ((stars - delay) / (1 - delay)).clamp(0.0, 1.0);
        if (t <= 0) continue;
        _star(
          canvas,
          Offset(circle.left + circle.width * (0.30 + i * 0.20), starY),
          band * 0.26 * t,
          rotation: (1 - t) * 1.4,
        );
      }
    }

    // Ruled lines sweeping across the lower band.
    if (rules > 0) {
      final paint = Paint()
        ..color = _white
        ..strokeCap = StrokeCap.round
        ..strokeWidth = size.height * 0.030;
      for (var i = 0; i < 4; i++) {
        final delay = i * 0.14;
        final t = ((rules - delay) / (1 - delay)).clamp(0.0, 1.0);
        if (t <= 0) continue;
        final y = circle.top + circle.height * (0.735 + i * 0.062);
        final dy = y - centre.dy;
        final half = math.sqrt(math.max(radius * radius - dy * dy, 1));
        final inset = radius * 0.13;
        final x0 = centre.dx - half + inset;
        final x1 = centre.dx + half - inset;
        canvas.drawLine(Offset(x0, y), Offset(x0 + (x1 - x0) * t, y), paint);
      }
    }

    // A sheen crossing the disc, so the mark reads as a lit surface.
    if (!still) {
      final angle = sweep * 2 * math.pi;
      canvas.drawCircle(
        centre,
        radius,
        Paint()
          ..blendMode = BlendMode.plus
          ..shader = SweepGradient(
            colors: const [
              Color(0x00FFFFFF),
              Color(0x3DFFFFFF),
              Color(0x00FFFFFF),
            ],
            stops: const [0, 0.5, 1],
            transform: GradientRotation(angle),
          ).createShader(circle),
      );
    }

    canvas.restore();

    // Rim, so the white band never dissolves into a light background.
    canvas.drawCircle(
      centre,
      radius - 1,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = size.width * 0.022
        ..color = _black,
    );

    // An arc orbiting the mark: the one element that says "working".
    if (!still) {
      final orbit = radius * 1.2;
      canvas.drawArc(
        Rect.fromCircle(center: centre, radius: orbit),
        sweep * 2 * math.pi,
        1.2,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = 3
          ..shader = SweepGradient(
            colors: const [Color(0x0000E5A0), Color(0xFF00E5A0)],
            transform: GradientRotation(sweep * 2 * math.pi),
          ).createShader(Rect.fromCircle(center: centre, radius: orbit)),
      );
    }
  }

  void _star(Canvas canvas, Offset centre, double radius,
      {double rotation = 0}) {
    if (radius <= 0) return;
    final path = Path();
    for (var i = 0; i < 10; i++) {
      final angle = math.pi / 2 + rotation + i * math.pi / 5;
      final r = i.isEven ? radius : radius * 0.382;
      final point = Offset(
        centre.dx + r * math.cos(angle),
        centre.dy - r * math.sin(angle),
      );
      i == 0 ? path.moveTo(point.dx, point.dy) : path.lineTo(point.dx, point.dy);
    }
    path.close();
    canvas.drawPath(path, Paint()..color = _red);
  }

  @override
  bool shouldRepaint(_MarkPainter old) =>
      old.bands != bands ||
      old.stars != stars ||
      old.rules != rules ||
      old.sweep != sweep;
}

/// Three dots breathing in sequence — quieter than a spinner, and it does not
/// compete with the mark above it.
class _Pulse extends StatelessWidget {
  const _Pulse({required this.t, required this.still});

  final double t;
  final bool still;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      mainAxisSize: MainAxisSize.max,
      children: [
        for (var i = 0; i < 3; i++)
          Builder(builder: (context) {
            final phase = (t * 3 + i * 0.22) % 1.0;
            final wave = still ? 0.6 : (math.sin(phase * 2 * math.pi) + 1) / 2;
            return Container(
              width: 7,
              height: 7,
              margin: const EdgeInsets.symmetric(horizontal: 4),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: const Color(0xFF00E5A0)
                    .withValues(alpha: 0.25 + 0.65 * wave),
              ),
            );
          }),
      ],
    );
  }
}
