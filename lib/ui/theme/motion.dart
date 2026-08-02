/// The motion half of the design system: how long things take and how they
/// accelerate.
///
/// Every animation in the app should draw its duration and curve from here.
/// Scattered literals are why an app ends up with a 220ms fade next to a 340ms
/// slide next to a 280ms cross-fade -- each defensible alone, incoherent
/// together.
///
/// This is a ledger, so motion earns its place only by explaining where
/// something came from or where it went. Nothing here decorates. The longest
/// duration in the set is 350ms deliberately: a shopkeeper opening this app to
/// check one number should never wait on an animation to read it.
library;

import 'dart:async';

import 'package:flutter/material.dart';

import 'tokens.dart';

/// Durations and curves.
abstract final class Motion {
  /// A state flip with no travel -- a checkbox, a colour change.
  static const instant = Duration(milliseconds: 90);

  /// A small element appearing or a value being replaced in place.
  static const quick = Duration(milliseconds: 150);

  /// The default. Cross-fades, expanding rows, most things that change size.
  static const standard = Duration(milliseconds: 250);

  /// Something entering the screen for the first time, or a panel opening.
  static const enter = Duration(milliseconds: 350);

  /// Leaving is faster than arriving.
  ///
  /// The user has already decided to go; making them watch the same duration
  /// on the way out reads as lag rather than polish.
  static const exit = Duration(milliseconds: 200);

  /// A page turning in a bound book.
  ///
  /// Longer than [enter] on purpose. The movement is meant to be read as a
  /// sheet of paper swinging on a spine, and paper has weight; at 250ms the
  /// same rotation reads as a glitch rather than a gesture.
  static const flip = Duration(milliseconds: 460);

  /// The easing a turning page uses.
  ///
  /// Sine in and out, not the emphasized curve the rest of the app runs on.
  /// Emphasized starts with a hard shove, which is right for a panel answering
  /// a tap and wrong for paper -- a sheet begins to move slowly, carries, and
  /// slows again. This is the difference between the turn reading as soft and
  /// reading as snapped.
  static const flipCurve = Curves.easeInOutSine;

  /// One full turn of a busy indicator.
  static const spin = Duration(milliseconds: 900);

  /// The standard easing: decelerate into place.
  ///
  /// Objects arriving on screen should slow as they land, never stop dead.
  static const enterCurve = Curves.easeOutCubic;

  /// Accelerate away. The mirror of [enterCurve], for anything leaving.
  static const exitCurve = Curves.easeInCubic;

  /// Material 3's emphasized easing.
  ///
  /// A hard initial push followed by a long settle. Reserved for motion the
  /// user directly caused -- opening a person, raising the totals panel -- so
  /// that those feel like a response and ambient motion does not.
  static const emphasized = Cubic(0.2, 0, 0, 1);

  /// How far a turning page tilts, in radians.
  ///
  /// Not a full ninety degrees. A page swinging all the way to edge-on is a
  /// literal book animation, and at phone size it reads as the screen being
  /// wrenched around rather than as paper -- the perspective distortion near
  /// edge-on is severe and the text goes unreadable mid-turn. A shallow tilt
  /// plus a fade suggests the same thing and stays calm enough to sit through
  /// many times a day.
  static const flipTilt = 0.30; // ~17 degrees

  /// How far a page travels on a shared-axis transition, as a fraction of the
  /// screen.
  ///
  /// Deliberately not 1.0. A full-width slide is a lot of movement to sit
  /// through repeatedly; a fifth of the screen plus a fade reads as the same
  /// gesture at a quarter of the cost.
  static const axisShift = 0.2;

  /// Honours the platform's "remove animations" accessibility setting.
  ///
  /// Not optional politeness: for a user who turned that on because motion
  /// makes them ill, an app that animates anyway is one they cannot use. Wrap
  /// widget-level durations in this.
  static Duration of(BuildContext context, Duration duration) =>
      MediaQuery.disableAnimationsOf(context) ? Duration.zero : duration;

  /// True when the user has asked the platform for no animation.
  static bool isDisabled(BuildContext context) =>
      MediaQuery.disableAnimationsOf(context);
}

/// A page transition where the outgoing and incoming pages move together along
/// the horizontal axis, as though they were panels on one strip.
///
/// Direction-aware: in the Arabic layout "forward" travels leftward, because
/// that is the direction reading already moves in. Hard-coding a
/// left-to-right slide is the single most common way an RTL app gives itself
/// away as a translated LTR one.
class SharedAxisPageRoute<T> extends PageRouteBuilder<T> {
  SharedAxisPageRoute({
    required this.builder,
    super.settings,
    super.fullscreenDialog,
  }) : super(
         transitionDuration: Motion.enter,
         reverseTransitionDuration: Motion.exit,
         pageBuilder: (context, _, _) => builder(context),
         transitionsBuilder: sharedAxisTransition,
       );

  final WidgetBuilder builder;
}

/// Installs [sharedAxisTransition] as the default for every route in the app.
///
/// Set on the theme, so plain `MaterialPageRoute` pushes pick it up without
/// any screen having to know that a custom transition exists.
class SharedAxisPageTransitionsBuilder extends PageTransitionsBuilder {
  const SharedAxisPageTransitionsBuilder();

  @override
  Widget buildTransitions<T>(
    PageRoute<T>? route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => sharedAxisTransition(context, animation, secondaryAnimation, child);
}

/// The shared-axis transition itself, as a plain function so that both the
/// route and the theme-level builder share one implementation.
Widget sharedAxisTransition(
  BuildContext context,
  Animation<double> animation,
  Animation<double> secondaryAnimation,
  Widget child,
) {
  if (Motion.isDisabled(context)) return child;

  final direction = Directionality.of(context);

  // Drives the page arriving.
  final incoming = CurvedAnimation(
    parent: animation,
    curve: Motion.emphasized,
    reverseCurve: Motion.exitCurve,
  );

  // Drives the same page later, while it is being covered by the next one.
  final outgoing = CurvedAnimation(
    parent: secondaryAnimation,
    curve: Motion.emphasized,
    reverseCurve: Motion.exitCurve,
  );

  return SlideTransition(
    textDirection: direction,
    position: Tween(
      begin: Offset.zero,
      end: const Offset(-Motion.axisShift, 0),
    ).animate(outgoing),
    child: FadeTransition(
      // The covered page dims rather than disappearing, so it still reads as
      // being behind the new one rather than gone.
      opacity: Tween(begin: 1.0, end: 0.0).animate(outgoing),
      child: SlideTransition(
        textDirection: direction,
        position: Tween(
          begin: const Offset(Motion.axisShift, 0),
          end: Offset.zero,
        ).animate(incoming),
        child: FadeTransition(opacity: incoming, child: child),
      ),
    ),
  );
}

/// Opens a route the way a page turns in a bound ledger.
///
/// The incoming page is hinged on the spine and swings down flat onto the book.
/// Which side the spine is on follows the layout direction: an Arabic ledger is
/// bound on the right, so the page swings in from the left, and the whole thing
/// mirrors in a left-to-right locale without a second code path.
///
/// Used for opening an account, where the metaphor is doing real work -- the
/// app *is* a دفتر, and an account is a page in it. Everywhere else keeps the
/// flat shared-axis slide, because a page turn on the settings screen would be
/// decoration.
class PageFlipRoute<T> extends PageRouteBuilder<T> {
  PageFlipRoute({required this.builder, super.settings})
    : super(
        transitionDuration: Motion.flip,
        reverseTransitionDuration: Motion.flip,
        pageBuilder: (context, _, _) => builder(context),
        transitionsBuilder: pageFlipTransition,
      );

  final WidgetBuilder builder;
}

/// The turn itself.
///
/// A sheet of paper does not pivot like a rigid panel: it bends as it moves,
/// so the light across it is uneven and the crease near the binding stays
/// darker than the free edge. None of that comes from the rotation, which is a
/// flat plane however it is angled -- it comes from the shading laid over it.
/// The tilt is kept shallow ([Motion.flipTilt]) and the gradient does the rest.
Widget pageFlipTransition(
  BuildContext context,
  Animation<double> animation,
  Animation<double> secondaryAnimation,
  Widget child,
) {
  if (Motion.isDisabled(context)) return child;

  final rtl = Directionality.of(context) == TextDirection.rtl;

  // The binding edge, and therefore the axis the sheet pivots on.
  final spine = rtl ? Alignment.centerRight : Alignment.centerLeft;
  final free = rtl ? Alignment.centerLeft : Alignment.centerRight;

  // The free edge swings *toward* the reader and settles down onto the book,
  // the way a page falls when you let it go. Turning it the other way, away
  // into the screen, is what made the first version feel like a panel being
  // wheeled into place rather than paper dropping.
  final sign = rtl ? -1.0 : 1.0;

  final turn = CurvedAnimation(
    parent: animation,
    curve: Motion.flipCurve,
    reverseCurve: Motion.flipCurve,
  );

  return AnimatedBuilder(
    animation: turn,
    child: child,
    builder: (context, child) {
      final t = turn.value;
      final remaining = 1 - t;
      final angle = sign * remaining * Motion.flipTilt;

      // Carries most of the arrival. With a tilt this shallow the rotation
      // alone would barely register; the fade is what makes it read as a new
      // page landing rather than the old one nudging.
      final opacity = Curves.easeOut.transform(t.clamp(0.0, 1.0));

      return Opacity(
        opacity: opacity,
        child: Transform(
          alignment: spine,
          transform: Matrix4.identity()
            // Without a perspective term the rotation is an orthographic
            // squash and reads as a horizontal wipe, not a turn. Gentler than
            // a literal lens would be, to keep the far edge from stretching.
            ..setEntry(3, 2, 0.0008)
            ..rotateY(angle),
          child: Stack(
            fit: StackFit.passthrough,
            children: [
              child!,
              // The curvature, such as it is. Four stops running from the
              // binding to the free edge: a dark crease at the spine, the
              // sheet lifting into light across the middle, and the far edge
              // falling back into shadow as it curls. All of it scaled by how
              // far through the turn we are, so the settled page is clean.
              if (remaining > 0.005)
                Positioned.fill(
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: spine,
                          end: free,
                          stops: const [0, 0.18, 0.62, 1],
                          colors: [
                            Colors.black.withValues(alpha: 0.20 * remaining),
                            Colors.black.withValues(alpha: 0.04 * remaining),
                            Colors.white.withValues(alpha: 0.05 * remaining),
                            Colors.black.withValues(alpha: 0.14 * remaining),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      );
    },
  );
}

/// Peels one row off the page, the way a sheet is lifted from a pad.
///
/// For a row that is leaving *this* page and arriving on another one — a movement
/// refiled from the lira page to the dollar page. A row that simply vanished
/// would be indistinguishable from one that was deleted, and the whole point of
/// the move is that the money went somewhere rather than away.
///
/// The sheet lifts from the binding corner, turns as it comes up, and takes its
/// shadow with it. It is a lift and a turn, not a literal curl with the reverse
/// of the paper showing: that needs the sheet split into a flat half and a
/// mirrored flap, and at row height the difference is not worth the seam it
/// introduces.
///
/// Hinged on the top *trailing* corner, which in the Arabic layout is the top
/// left — the far edge from the spine, exactly where a thumb would lift a page
/// in a book bound on the right.
class PeelAway extends StatefulWidget {
  const PeelAway({
    super.key,
    required this.peeling,
    required this.child,
    this.onDone,
  });

  /// Set true once to play it. Setting it back to false does not rewind: the
  /// row is gone by then, and rewinding would show it flying back in.
  final bool peeling;

  final Widget child;

  /// Called when the sheet has left. The write it belongs to should happen
  /// here, so the list rebuilds with the row already off the page.
  final VoidCallback? onDone;

  @override
  State<PeelAway> createState() => _PeelAwayState();
}

class _PeelAwayState extends State<PeelAway>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: Motion.flip,
  );

  @override
  void initState() {
    super.initState();
    if (widget.peeling) _start();
  }

  @override
  void didUpdateWidget(PeelAway oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.peeling && !oldWidget.peeling) _start();
  }

  void _start() {
    // Reduced motion still gets the outcome, just not the flourish.
    if (Motion.isDisabled(context)) {
      widget.onDone?.call();
      return;
    }
    _controller.forward(from: 0).then((_) {
      if (mounted) widget.onDone?.call();
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    // Which way the far edge swings. In an RTL layout the spine is on the
    // right, so the sheet lifts leftward.
    final sign = rtl ? 1.0 : -1.0;

    return AnimatedBuilder(
      animation: _controller,
      child: widget.child,
      builder: (context, child) {
        final t = _controller.value;
        if (t == 0) return child!;

        // Slow to break away, then quick once it is off the page -- paper
        // resists at the first millimetre and then goes.
        final lift = Curves.easeInCubic.transform(t);

        return Transform(
          alignment: rtl ? Alignment.topLeft : Alignment.topRight,
          transform: Matrix4.identity()
            // Without a perspective term the rotation is an orthographic
            // squash and reads as a wipe rather than a lift.
            ..setEntry(3, 2, 0.0012)
            ..rotateZ(sign * 0.22 * lift)
            ..rotateY(sign * -1.25 * lift)
            ..rotateX(0.30 * lift),
          child: Opacity(
            // Holds its ink until it is most of the way gone, so the row stays
            // readable while it is still recognisably the row.
            opacity: (1 - Curves.easeIn.transform(t)).clamp(0.0, 1.0),
            child: Stack(
              children: [
                child!,
                // The light across a sheet that is no longer flat: bright along
                // the lifting edge, shadowed into the fold.
                Positioned.fill(
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: Corners.lgAll,
                        gradient: LinearGradient(
                          begin: rtl
                              ? Alignment.centerRight
                              : Alignment.centerLeft,
                          end: rtl
                              ? Alignment.centerLeft
                              : Alignment.centerRight,
                          stops: const [0, 0.45, 1],
                          colors: [
                            Colors.black.withValues(alpha: 0.16 * lift),
                            Colors.black.withValues(alpha: 0.02 * lift),
                            Colors.white.withValues(alpha: 0.35 * lift),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Cross-fade for content that replaces other content without being "next" or
/// "previous" -- a loading spinner becoming a list, an empty state becoming
/// rows.
///
/// There is no travel, because nothing moved: the same slot now holds
/// something else. Pass to [AnimatedSwitcher.transitionBuilder].
Widget fadeThroughBuilder(Widget child, Animation<double> animation) {
  return FadeTransition(
    opacity: animation,
    child: ScaleTransition(
      // A fade alone reads as a glitch on a large surface. The scale is small
      // enough not to be seen as movement, only felt as arrival.
      scale: Tween(
        begin: 0.96,
        end: 1.0,
      ).animate(CurvedAnimation(parent: animation, curve: Motion.enterCurve)),
      child: child,
    ),
  );
}

/// Fades and lifts a child into place, offset by its position in a list.
///
/// The stagger says "these arrived together, in this order", which is what
/// makes a list feel loaded rather than simply present. The total is capped so
/// that a long ledger does not visibly fill in row by row -- past the cap
/// every remaining row arrives at once, which nobody notices, whereas a
/// two-second cascade is all anyone would notice.
class StaggeredEntrance extends StatefulWidget {
  const StaggeredEntrance({
    super.key,
    required this.index,
    required this.child,
    this.perItem = const Duration(milliseconds: 40),
    this.maxDelay = const Duration(milliseconds: 400),
  });

  final int index;
  final Widget child;

  /// Added delay per position down the list.
  final Duration perItem;

  /// Ceiling on the delay, however long the list is.
  final Duration maxDelay;

  @override
  State<StaggeredEntrance> createState() => _StaggeredEntranceState();
}

class _StaggeredEntranceState extends State<StaggeredEntrance>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: Motion.enter,
  );

  late final Animation<double> _curve = CurvedAnimation(
    parent: _controller,
    curve: Motion.enterCurve,
  );

  /// Held so it can be cancelled.
  ///
  /// A bare `Future.delayed` guarded by `mounted` looks equivalent, but the
  /// timer stays pending after the widget is gone: it keeps the state object
  /// alive until it fires, and it fails the widget-test framework's
  /// end-of-test check for leaked timers. Scrolling a long ledger disposes
  /// rows constantly, so this is not a rare path.
  Timer? _start;

  @override
  void initState() {
    super.initState();
    final delay = Duration(
      milliseconds: (widget.perItem.inMilliseconds * widget.index).clamp(
        0,
        widget.maxDelay.inMilliseconds,
      ),
    );
    _start = Timer(delay, _controller.forward);
  }

  @override
  void dispose() {
    _start?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Reduced motion still gets the content, just without the entrance.
    if (Motion.isDisabled(context)) return widget.child;

    return FadeTransition(
      opacity: _curve,
      child: SlideTransition(
        position: Tween(
          begin: const Offset(0, 0.12),
          end: Offset.zero,
        ).animate(_curve),
        child: widget.child,
      ),
    );
  }
}

/// Swaps a number for a new one without the layout jumping.
///
/// Money changes often in this app -- a total recomputing after an entry is
/// saved, or after the display currency changes. Snapping between two figures
/// leaves the user unsure whether they misread the old one or the app changed
/// it. Fading through makes the change legible as a change.
class AnimatedFigure extends StatelessWidget {
  const AnimatedFigure({
    super.key,
    required this.text,
    required this.figureKey,
    this.style,
    this.textAlign,
  });

  final String text;

  /// Must differ whenever [text] represents a different underlying value.
  final Object figureKey;

  final TextStyle? style;
  final TextAlign? textAlign;

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: Motion.of(context, Motion.standard),
      transitionBuilder: (child, animation) => FadeTransition(
        opacity: animation,
        child: SizeTransition(
          sizeFactor: animation,
          axis: Axis.horizontal,
          child: child,
        ),
      ),
      child: Text(
        text,
        key: ValueKey(figureKey),
        style: style,
        textAlign: textAlign,
      ),
    );
  }
}

/// A divider that matches the hairline in [Sizes], so separators are the same
/// weight wherever they appear.
class Hairline extends StatelessWidget {
  const Hairline({super.key, this.indent = 0, this.endIndent = 0});

  final double indent;
  final double endIndent;

  @override
  Widget build(BuildContext context) => Divider(
    height: Sizes.hairline,
    thickness: Sizes.hairline,
    indent: indent,
    endIndent: endIndent,
  );
}
