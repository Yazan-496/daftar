import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
// PaintingContextCallback, which SnapshotPainter's non-snapshot path takes.
import 'package:flutter/rendering.dart';

import '../theme/motion.dart';

/// Turns between pages the way paper does, under the finger.
///
/// The page is **curled**, not folded and not rotated. The hand catches an edge
/// wherever it touched it — a corner, the middle, anywhere — and drags. A curl
/// line runs across the sheet as the perpendicular bisector of edge-to-finger,
/// and everything past it leaves the page: around a roll for half a turn, then
/// back down on the far side lying face-down.
///
/// All of the behaviour falls out of that one line. Caught at the middle of the
/// edge and pulled straight across, the roll runs vertically up the sheet;
/// caught at a corner, diagonally; pulled downward, it tilts. The paper bends
/// more tightly as less of it is left to hold the arc. There is no progress
/// number anywhere in it — the sheet follows the hand.
///
/// Whichever way the book is going, it is the page **on top** that comes off:
/// forwards it is caught by the left edge and swept right, backwards by the
/// right edge and swept left, and either way what it uncovers is the page
/// underneath. A page turn is one motion; only the side it starts from changes.
///
/// A tap on the tabs plays the same curl, caught halfway down the edge and
/// swept across, so moving between pages is one move however it is asked for.
///
/// The sheet is opaque throughout. Its reverse is solid stock with the print
/// showing faintly and backwards through it, which is what the back of a page
/// looks like; a translucent flap that lets the next page through the gaps
/// between rows is the single thing that makes a page turn read as a graphics
/// trick rather than as paper.
///
/// Bound on the **right**, following the Arabic layout. In a left-to-right
/// locale the whole thing mirrors.
class PageTurnView extends StatefulWidget {
  const PageTurnView({
    super.key,
    required this.index,
    required this.length,
    required this.onChanged,
    required this.itemBuilder,
  });

  /// The page lying on top of the book.
  final int index;

  final int length;

  /// Fired as a turn completes, in the same frame the sheet is laid flat, so
  /// the book never shows the old page flat again on the way to the new one.
  final ValueChanged<int> onChanged;

  final IndexedWidgetBuilder itemBuilder;

  @override
  State<PageTurnView> createState() => _PageTurnViewState();
}

class _PageTurnViewState extends State<PageTurnView>
    with SingleTickerProviderStateMixin {
  late final AnimationController _settle = AnimationController(
    vsync: this,
    duration: Motion.flip,
  );

  /// Where the grabbed corner is now. Null when the book is lying flat.
  Offset? _point;

  /// Where it started: the point on the free edge the hand picked up.
  Offset _corner = Offset.zero;

  /// The page actually lying on top of the book.
  ///
  /// Not simply `widget.index`. A tap on the tabs changes that immediately,
  /// and the sheet has to keep showing the page it is still folding until the
  /// fold has finished — otherwise the turn animates a page that has already
  /// been replaced underneath it.
  late int _current = widget.index;

  /// The page being turned to, or null when nothing is in the air.
  int? _target;

  /// Drives [_point] home or away when the finger lets go.
  Animation<Offset>? _flight;

  /// How far along the turn has to be, on release, to finish rather than fall
  /// back.
  ///
  /// A quarter, and not a half, because the corner's full journey is more than
  /// twice the width of the screen — the crease only reaches the spine once the
  /// corner is well past the far edge — while a thumb can cover a screen width
  /// at most. Half would mean no drag a hand can physically make ever completes
  /// a turn.
  static const _commitAt = 0.25;

  /// Pixels per second past which a flick settles it whatever the distance.
  static const _flick = 420.0;

  @override
  void dispose() {
    _settle.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(PageTurnView oldWidget) {
    super.didUpdateWidget(oldWidget);
    // The page was changed from outside — the tabs at the top of the ledger.
    // It turns rather than cutting: the same fold, played by the app instead of
    // by a hand, so the two ways of moving between pages are the same move.
    //
    // Started on the *next* frame, never here. This runs inside the parent's
    // build, and during a build a widget may neither call setState nor ask how
    // big it is — both throw. Doing it here raised on every tab tap, which left
    // the fold unplayed and the page never changed: the tabs moved and the
    // ledger under them did not.
    if (widget.index == _current || _target != null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || widget.index == _current || _target != null) return;
      _turnTo(widget.index);
    });
  }

  /// Plays a turn the user did not drag.
  void _turnTo(int target) {
    final size = _size;
    // Nothing to fold yet, or motion turned off at the platform level.
    if (size.isEmpty || Motion.isDisabled(context)) {
      setState(() => _current = target);
      return;
    }

    final forward = target > _current;
    setState(() {
      _target = target;
      // From the top corner, the way a page is actually picked up. Caught at
      // the middle of the edge the roll runs dead straight up the sheet, which
      // reads as a panel sliding rather than paper lifting; from a corner it
      // comes across on the diagonal and looks like a hand did it.
      _corner = _cornerFor(forward: forward, y: 0);
      _point = _corner;
    });

    _fly(
      to: Offset(
        _awayFrom(_corner, forward).dx,
        // Dropping as it goes, so the sheet swings round the corner it is
        // hinged on rather than sliding flat across.
        _corner.dy + size.height * 0.55,
      ),
      commit: true,
      target: target,
      // The page has already been changed by whoever tapped the tab; saying so
      // again would be the view arguing with the thing that drives it.
      notify: false,
    );
  }

  bool get _rtl => Directionality.of(context) == TextDirection.rtl;

  /// The page's size, remembered from the last layout.
  ///
  /// Not `context.size`: that is only legal to read outside a build, and this
  /// is needed from [didUpdateWidget]'s follow-up as well as from the drag
  /// handlers. A value captured during layout is valid in both.
  Size _laidOut = Size.zero;

  Size get _size => _laidOut;

  /// Which way the grabbed edge travels, given where the page is going.
  ///
  /// The sheet always leaves across the page, away from the edge it was caught
  /// by. Going on, it is caught by the left edge and swept right; coming back,
  /// by the right edge and swept left.
  double _awaySign(bool forward) => forward ? (_rtl ? 1 : -1) : (_rtl ? -1 : 1);

  int? _pageFor(double delta) {
    final forward = _rtl ? delta > 0 : delta < 0;
    final next = forward ? _current + 1 : _current - 1;
    if (next < 0 || next >= widget.length) return null;
    return next;
  }

  /// The edge of the page the hand has hold of, at the height it came in at.
  ///
  /// Going forward that is the free edge — the left one in a book bound on the
  /// right. Coming back it is the other side, so the page lifts from the right
  /// and sweeps left. Either way it is *this* page being lifted off whatever is
  /// underneath it.
  ///
  /// How far down the edge is wherever the hand landed, not the nearest corner.
  /// Caught halfway down and pulled straight across, the crease runs vertically
  /// up the sheet; caught at a corner, diagonally.
  Offset _cornerFor({required bool forward, required double y}) {
    final size = _size;
    final left = forward == _rtl;
    return Offset(left ? 0 : size.width, y.clamp(0.0, size.height));
  }

  /// Where the grabbed edge sits once the sheet is fully off: past the far side
  /// of the page, because the crease has to cross the whole sheet and the edge
  /// runs at twice the crease's pace.
  Offset _awayFrom(Offset corner, bool forward) =>
      Offset(corner.dx + _awaySign(forward) * _size.width * 2.2, corner.dy);

  /// How far down the page the hand came in.
  double _grabY = 0;

  void _onDragStart(DragStartDetails details) {
    final size = _size;
    if (size.isEmpty) return;
    // Catches a page still settling from the last drag: the hand takes it back
    // from wherever it had got to, rather than fighting the animation for it.
    if (_settle.isAnimating) {
      _settle.stop();
      _settle.removeListener(_onFlight);
      _flight = null;
    }
    // The page is caught where the hand touched it. Which edge that is on is
    // not known until the hand moves, because that is what says which way the
    // page is going.
    _grabY = details.localPosition.dy;
  }

  void _onDragUpdate(DragUpdateDetails details) {
    final delta = details.primaryDelta ?? 0;
    if (_target == null) {
      if (delta == 0) return;
      final target = _pageFor(delta);
      // Nothing on that side: the drag does nothing rather than rubber-banding
      // a page that is not there.
      if (target == null) return;

      _target = target;
      _corner = _cornerFor(forward: target > _current, y: _grabY);
    }
    // Tracks the finger in two dimensions even though the recognizer is
    // horizontal. That is what lets the fold deepen as the hand pulls down,
    // while a vertical drag still belongs to the list underneath.
    setState(() => _point = details.localPosition);
  }

  void _onDragEnd(DragEndDetails details) {
    final point = _point;
    final target = _target;
    if (point == null || target == null) return;

    final forward = target > _current;
    final sign = _awaySign(forward);
    final travelled = ((point - _corner).dx * sign) / math.max(_size.width, 1);
    final velocity = (details.primaryVelocity ?? 0) * sign;

    final commit =
        velocity > _flick || (velocity > -_flick && travelled > _commitAt);

    _fly(
      // The y comes from the finger so the sheet keeps the angle it was held
      // at, rather than snapping level as it leaves.
      to: commit ? Offset(_awayFrom(_corner, forward).dx, point.dy) : _corner,
      commit: commit,
      target: target,
    );
  }

  void _fly({
    required Offset to,
    required bool commit,
    required int target,
    bool notify = true,
  }) {
    _flight = Tween(
      begin: _point,
      end: to,
    ).animate(CurvedAnimation(parent: _settle, curve: Motion.flipCurve));
    _settle
      ..removeListener(_onFlight)
      ..value = 0
      ..addListener(_onFlight);

    _settle.forward().then((_) {
      _settle.removeListener(_onFlight);
      if (!mounted) return;
      if (commit && notify) widget.onChanged(target);
      setState(() {
        // The page underneath becomes the page on top in the same frame the
        // sheet leaves, so the book never shows the old one lying flat again.
        if (commit) _current = target;
        _point = null;
        _target = null;
        _flight = null;
      });
    });
  }

  void _onFlight() {
    final flight = _flight;
    if (flight != null) setState(() => _point = flight.value);
  }

  @override
  Widget build(BuildContext context) {
    final point = _point;
    final target = _target;
    final theme = Theme.of(context);
    // What the back of a sheet looks like. The page colour itself, lifted a
    // shade: the reverse of a leaf catches more light than the face lying flat
    // against the book.
    final paper = theme.colorScheme.surface;

    return LayoutBuilder(
      builder: (context, constraints) {
        // Remembered for the drag maths and for a turn started by the tabs.
        _laidOut = constraints.biggest;

        final child = (point == null || target == null)
            ? widget.itemBuilder(context, _current)
            : _folded(context, point: point, target: target, paper: paper);

        return GestureDetector(
          onHorizontalDragStart: _onDragStart,
          onHorizontalDragUpdate: _onDragUpdate,
          onHorizontalDragEnd: _onDragEnd,
          child: child,
        );
      },
    );
  }

  Widget _folded(
    BuildContext context, {
    required Offset point,
    required int target,
    required Color paper,
  }) {
    // The page on top is always the one being lifted, whichever way the book is
    // going. Going back does not bring the old sheet down over this one — it
    // lifts this one off to show what is underneath, from the other edge.
    return Stack(
      fit: StackFit.expand,
      children: [
        widget.itemBuilder(context, target),
        // Opaque under the page's own content. Without this the gaps between
        // rows are see-through and the page beneath reads straight through the
        // sheet, which is the whole reason paper looks like paper.
        _FoldedPage(
          corner: _corner,
          point: point,
          paper: paper,
          child: ColoredBox(
            color: paper,
            child: widget.itemBuilder(context, _current),
          ),
        ),
      ],
    );
  }
}

/// Opens a screen the way the ledger turns a page.
///
/// The arriving page is laid onto the book: it starts rolled off the top corner
/// and unrolls flat, with whatever it is covering visible underneath until it
/// lands. Going back runs the same curl in reverse, rolling the page up off the
/// corner to uncover what was beneath — which is what closing an account is.
///
/// Not draggable, deliberately. A page inside the ledger is turned by hand; a
/// screen is opened by asking for it, and a route that came off in the hand
/// would be a second, different meaning for the same gesture.
class PageCurlRoute<T> extends PageRouteBuilder<T> {
  PageCurlRoute({required this.builder, super.settings})
    : super(
        transitionDuration: Motion.flip,
        reverseTransitionDuration: Motion.flip,
        pageBuilder: (context, _, _) => builder(context),
        transitionsBuilder: _curlOn,
      );

  final WidgetBuilder builder;
}

Widget _curlOn(
  BuildContext context,
  Animation<double> animation,
  Animation<double> secondaryAnimation,
  Widget child,
) {
  if (Motion.isDisabled(context)) return child;
  return _CurlOn(progress: animation, child: child);
}

/// The arriving page, unrolling onto the book.
class _CurlOn extends StatelessWidget {
  const _CurlOn({required this.progress, required this.child});

  final Animation<double> progress;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final paper = Theme.of(context).colorScheme.surface;
    final rtl = Directionality.of(context) == TextDirection.rtl;

    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        // The top corner on the free side — the one a hand would take.
        final corner = Offset(rtl ? 0 : size.width, 0);
        final away = Offset(
          corner.dx + (rtl ? 1 : -1) * size.width * 2.2,
          size.height * 0.55,
        );

        return AnimatedBuilder(
          animation: progress,
          child: ColoredBox(color: paper, child: child),
          builder: (context, sheet) {
            final t = Curves.easeOutCubic.transform(
              progress.value.clamp(0.0, 1.0),
            );
            // Landed: no fold left to draw, and no reason to keep rasterising
            // the page to draw it flat.
            if (t >= 0.999) return sheet!;

            final fold = _Fold(
              size: size,
              corner: corner,
              // Rolled off at the start, flat by the end.
              point: Offset.lerp(away, corner, t)!,
            );
            if (!fold.isValid) return sheet!;

            return _Curl(
              fold: fold,
              reverse: _reverseStock(context),
              child: sheet!,
            );
          },
        );
      },
    );
  }
}

/// The top sheet, curled rather than creased.
///
/// The page is rasterised once per frame by [SnapshotWidget] and then redrawn as
/// a warped mesh, which is the only way to bend a widget: nothing in the widget
/// layer can curve a subtree, and a rotation or a reflection can only ever fold
/// it flat like a letter.
///
/// Paper does not crease when a page is turned — it wraps. Every point of the
/// sheet is somewhere on one of three surfaces:
///
///   * still flat on the book;
///   * around the roll, where the paper leaves the page and arcs over;
///   * back down on the far side of the roll, face-down, showing its reverse.
///
/// Which one it is depends only on how far past the curl line it sits, so the
/// whole shape follows from the same hand-driven line the crease used, and the
/// paper bends more tightly as less of it is left to hold the arc.
class _FoldedPage extends StatelessWidget {
  const _FoldedPage({
    required this.corner,
    required this.point,
    required this.paper,
    required this.child,
  });

  final Offset corner;
  final Offset point;
  final Color paper;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final fold = _Fold(
          size: constraints.biggest,
          corner: corner,
          point: point,
        );

        // Corner and finger together: nothing lifted yet, so the sheet is whole.
        if (!fold.isValid) return child;

        return _Curl(fold: fold, reverse: _reverseStock(context), child: child);
      },
    );
  }
}

/// Rasterises the page and hands it to [_CurlPainter].
/// The colour of the back of a sheet.
///
/// Not the page's own background. The page is white stock in the light theme
/// and near-black in the dark one, and the reverse of a leaf is the *stock*,
/// not the print — so it follows the paper the app is made of rather than the
/// surface colour the rows happen to sit on.
Color _reverseStock(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
    ? Colors.black
    : const Color(0xFFFAFAFA);

class _Curl extends StatefulWidget {
  const _Curl({required this.fold, required this.reverse, required this.child});

  final _Fold fold;
  final Color reverse;
  final Widget child;

  @override
  State<_Curl> createState() => _CurlState();
}

class _CurlState extends State<_Curl> {
  final _controller = SnapshotController(allowSnapshotting: true);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SnapshotWidget(
      controller: _controller,
      // The page is a still image for as long as it is being turned, so
      // rasterising it costs one draw and buys a shape no widget can express.
      mode: SnapshotMode.permissive,
      painter: _CurlPainter(fold: widget.fold, reverse: widget.reverse),
      child: widget.child,
    );
  }
}

/// Draws the rasterised page as a sheet wrapped around a roll.
class _CurlPainter extends SnapshotPainter {
  _CurlPainter({required this.fold, required this.reverse});

  final _Fold fold;

  /// The colour of the sheet's own back — the stock, not the page.
  final Color reverse;

  /// How finely the sheet is cut up to be bent.
  ///
  /// The arc is approximated by flat strips, so this is the difference between
  /// a curve and a fan of facets. It also sets how far the bucketed geometry
  /// can overshoot its own boundary before the clip trims it — finer cells mean
  /// less to trim.
  static const _cells = 44;

  @override
  void paint(
    PaintingContext context,
    Offset offset,
    Size size,
    PaintingContextCallback painter,
  ) {
    // No raster this frame — draw the page flat rather than not at all.
    painter(context, offset);
  }

  @override
  void paintSnapshot(
    PaintingContext context,
    Offset offset,
    Size size,
    ui.Image image,
    Size sourceSize,
    double pixelRatio,
  ) {
    final canvas = context.canvas;
    // The snapshot is in device pixels; the mesh is in logical ones.
    //
    // Sampled at high quality and with no filtering slack: this image is the
    // page's own text, redrawn at very nearly 1:1, and anything less turns a
    // sharp screen of Arabic into a soft one the moment a turn begins.
    final shader = ui.ImageShader(
      image,
      TileMode.clamp,
      TileMode.clamp,
      (Matrix4.identity()..scaleByDouble(1 / pixelRatio, 1 / pixelRatio, 1, 1))
          .storage,
      filterQuality: FilterQuality.high,
    );

    // Antialiasing is off on purpose. On a mesh it smooths the edge of *every*
    // triangle, not just the silhouette, so the shared edges between adjacent
    // cells blend against each other and lay a faint grid over the page — which
    // looks exactly like the paper having gone soft.
    Paint texturePaint() => Paint()
      ..shader = shader
      ..filterQuality = FilterQuality.high
      ..isAntiAlias = false;

    // One bucket per face. The reverse is drawn second, over the printed side,
    // because paper that has come over lies on paper it has come over.
    final mesh = {for (final face in _Face.values) face: <Offset>[]};
    final texture = {for (final face in _Face.values) face: <Offset>[]};
    final shade = {for (final face in _Face.values) face: <Color>[]};

    final dx = size.width / _cells;
    final dy = size.height / _cells;

    for (var i = 0; i < _cells; i++) {
      for (var j = 0; j < _cells; j++) {
        final quad = [
          Offset(i * dx, j * dy),
          Offset((i + 1) * dx, j * dy),
          Offset((i + 1) * dx, (j + 1) * dy),
          Offset(i * dx, (j + 1) * dy),
        ];

        // Classified by the middle of the cell. With a grid this fine the
        // boundary is a pixel or two out, and the alternative — splitting cells
        // exactly on the turn line — costs far more than it is worth.
        final centre = Offset((i + 0.5) * dx, (j + 0.5) * dy);
        final face = fold.faceAt(centre);

        // Two triangles per cell, wound the same way round.
        for (final index in const [0, 1, 2, 0, 2, 3]) {
          final source = quad[index];
          mesh[face]!.add(fold.warp(source));
          texture[face]!.add(source);
          shade[face]!.add(fold.shadeAt(source));
        }
      }
    }

    canvas
      ..save()
      ..translate(offset.dx, offset.dy)
      ..clipRect(Offset.zero & size);

    void drawMesh(
      List<Offset> positions,
      List<Offset> texture,
      Paint paint, [
      List<Color>? colors,
    ]) {
      if (positions.isEmpty) return;
      canvas.drawVertices(
        ui.Vertices(
          VertexMode.triangles,
          positions,
          // Only when there is a shader for them to address. Handing texture
          // coordinates to a paint that is a flat colour is not a combination
          // to rely on — it is what stopped the opaque backing of the flipped
          // sheet from drawing at all, leaving the reverse showing nothing but
          // its own faint ink and the page below straight through it.
          textureCoordinates: paint.shader == null ? null : texture,
          colors: colors,
        ),
        // Modulate multiplies the per-vertex shade into the texture, which is
        // how the arc is shaded. With no shade to apply, srcOver leaves the
        // texture alone — BlendMode.dst is documented as a no-op here but means
        // "discard the source", and is not worth trusting a backend to read the
        // way the documentation does.
        colors == null ? BlendMode.srcOver : BlendMode.modulate,
        paint,
      );
    }

    // The printed side, unclipped. Its cells overshoot the turn line by up to
    // one cell, and everything they overshoot into is covered by the reverse
    // drawn on top — so it needs no clip of its own, and without one there is
    // no join for the page below to show through.
    drawMesh(
      mesh[_Face.printed]!,
      texture[_Face.printed]!,
      texturePaint(),
      shade[_Face.printed],
    );

    // The shadow the raised paper throws on the page it is leaving.
    //
    // Clipped to everything *except* the paper casting it. Clipped the other
    // way round — to the paper — it was painted and then immediately covered by
    // the sheet, which is why it had all but disappeared; left unclipped, it
    // spread on every side and read as the page having gone blurry rather than
    // as a shadow at all. Outside the silhouette only, it hugs the edge of the
    // raised sheet the way a real one does.
    if (mesh[_Face.reverse]!.isNotEmpty) {
      final outline = fold.liftedOutline;
      canvas
        ..save()
        ..clipPath(
          Path.combine(
            PathOperation.difference,
            Path()..addRect(Offset.zero & size),
            outline,
          ),
        )
        ..drawPath(
          outline.shift(fold.shadowOffset),
          Paint()
            ..color = Colors.black.withValues(alpha: 0.30)
            ..maskFilter = ui.MaskFilter.blur(
              ui.BlurStyle.normal,
              5 + 6 * fold.lift,
            ),
        )
        ..restore();
    }

    // The reverse, in one piece, trimmed to its true edge.
    //
    // Opaque stock with the print showing through it faintly and backwards,
    // because that is all that shows through paper. The stock is drawn with no
    // per-vertex colours at all: a flat-colour paint whose vertices *also*
    // carry colours is the case where backends disagree about which one wins,
    // and losing that argument is what left the reverse rendering as the bare
    // shading — near-white — instead of as paper.
    if (mesh[_Face.reverse]!.isNotEmpty) {
      canvas
        ..save()
        ..clipPath(fold.reverseOutline);

      drawMesh(
        mesh[_Face.reverse]!,
        texture[_Face.reverse]!,
        Paint()..color = reverse,
      );
      drawMesh(mesh[_Face.reverse]!, texture[_Face.reverse]!, texturePaint(), [
        for (final tone in shade[_Face.reverse]!)
          tone.withValues(alpha: 0.22),
      ]);
      // The light across it, as its own layer for the same reason.
      drawMesh(
        mesh[_Face.reverse]!,
        texture[_Face.reverse]!,
        Paint()..color = Colors.black,
        [
          for (final tone in shade[_Face.reverse]!)
            Colors.black.withValues(alpha: (1 - tone.r) * 0.9),
        ],
      );

      canvas.restore();
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(_CurlPainter oldPainter) =>
      oldPainter.fold.point != fold.point ||
      oldPainter.fold.corner != fold.corner ||
      oldPainter.reverse != reverse;
}

/// Where a sheet creases when one corner is pulled to a point.
///
/// The crease is the perpendicular bisector of corner-to-finger: every point on
/// it is the same distance from where the corner was and where it now is, which
/// is the only line a sheet can fold along to put one on top of the other. All
/// of the plausibility comes from this one fact — pull the corner further and
/// the crease slides across; pull it downward and the crease tilts.
class _Fold {
  _Fold({required this.size, required this.corner, required this.point});

  final Size size;
  final Offset corner;
  final Offset point;

  /// How far the corner has been dragged.
  double get _reach => (point - corner).distance;

  bool get isValid => _reach > 1 && !size.isEmpty;

  /// Unit vector from the corner towards the finger: the crease's normal.
  Offset get _normal => (point - corner) / _reach;

  /// A point on the crease.
  Offset get _mid => Offset.lerp(corner, point, 0.5)!;

  /// Positive on the side that has been lifted.
  double _side(Offset p) {
    final d = p - _mid;
    final n = _normal;
    return d.dx * n.dx + d.dy * n.dy;
  }

  List<Offset> get _rect => [
    Offset.zero,
    Offset(size.width, 0),
    Offset(size.width, size.height),
    Offset(0, size.height),
  ];

  /// Sutherland–Hodgman: a polygon cut by a line drawn across the sheet at a
  /// fixed distance past the curl line, keeping one side of it.
  List<Offset> _clipAt(
    List<Offset> polygon, {
    required double at,
    required bool keepBeyond,
  }) {
    final sign = keepBeyond ? 1.0 : -1.0;
    final out = <Offset>[];

    for (var i = 0; i < polygon.length; i++) {
      final current = polygon[i];
      final next = polygon[(i + 1) % polygon.length];
      final a = (_lifted(current) - at) * sign;
      final b = (_lifted(next) - at) * sign;

      if (a >= 0) out.add(current);
      // The edge crosses the line: add the point where it does, so the cut is
      // exact rather than to the nearest corner.
      if ((a >= 0) != (b >= 0)) {
        final t = a / (a - b);
        out.add(Offset.lerp(current, next, t)!);
      }
    }
    return out;
  }

  /// The exact shape the turned-over part of the sheet occupies on screen.
  ///
  /// Drawn geometry is bucketed a whole cell at a time — a cell belongs to
  /// whichever face its middle is on — so its boundary comes out as a staircase
  /// at cell resolution. Clipping to this cuts the steps off. The band's own
  /// edge stays straight through the warp, since the paper is displaced by the
  /// same amount all along a line of constant depth; only the page's edges
  /// bend, which is why they are subdivided before being warped.
  Path get reverseOutline {
    final polygon = _clipAt(
      _subdivide(_rect),
      at: _turnsOverAt,
      keepBeyond: true,
    );
    if (polygon.length < 3) return Path();
    return _polygon(polygon.map(warp).toList());
  }

  /// Breaks a polygon's edges into short pieces, so that warping its corners
  /// approximates the curve between them instead of cutting across it.
  List<Offset> _subdivide(List<Offset> polygon, [int per = 16]) {
    final out = <Offset>[];
    for (var i = 0; i < polygon.length; i++) {
      final current = polygon[i];
      final next = polygon[(i + 1) % polygon.length];
      for (var step = 0; step < per; step++) {
        out.add(Offset.lerp(current, next, step / per)!);
      }
    }
    return out;
  }

  Path _polygon(List<Offset> points) {
    final path = Path();
    if (points.isEmpty) return path;
    path.addPolygon(points, true);
    return path;
  }

  /// Which face of the sheet is pointing at the reader at this point.
  ///
  /// The half-turn is the line that matters: paper that has gone more than a
  /// quarter of the way round the roll has turned past edge-on and is showing
  /// its reverse. Treating the whole arc as printed side up was what put the
  /// page's own figures on paper that faces away from the reader.
  _Face faceAt(Offset p) =>
      _lifted(p) < math.pi * radius / 2 ? _Face.printed : _Face.reverse;

  /// Where the reverse begins, as a distance across the sheet.
  double get _turnsOverAt => math.pi * radius / 2;

  /// How far past the curl line a point sits, measured across the sheet.
  ///
  /// Positive on the side being lifted — the side the grabbed edge is on.
  double _lifted(Offset p) => -_side(p);

  /// The radius the sheet bends around.
  ///
  /// Tied to how much paper is still holding the arc: a page just lifted rolls
  /// loosely, and one nearly over is pulled tight. Floored so it never becomes
  /// a crease, and capped so it never becomes a barrel.
  double get radius {
    final remaining = (size.width - _reach / 2).clamp(0.0, size.width);
    return (remaining * 0.16).clamp(10.0, size.width * 0.16);
  }

  /// How far the sheet has been raised, 0 to 1, for the weight of the shadow.
  double get lift => (_reach / math.max(size.width, 1)).clamp(0.0, 1.0);

  /// Where a point of the flat page ends up once the sheet is curled.
  ///
  /// Three cases, one continuous shape: the paper lies where it is until the
  /// curl line, wraps around the roll for half a turn, then comes back down on
  /// the far side lying face-down.
  Offset warp(Offset p) {
    final d = _lifted(p);
    if (d <= 0) return p;

    final r = radius;
    final arc = math.pi * r;
    // The direction the paper travels as it lifts: into the side being raised.
    final n = -_normal;

    if (d < arc) {
      // On the roll. The paper covers less ground than its own length, by
      // exactly the difference between an arc and its chord.
      final along = r * math.sin(d / r);
      return p + n * (along - d);
    }
    // Over the top and back down, as far past the curl line on the near side as
    // it has travelled beyond the arc.
    return p - n * (2 * d - arc);
  }

  /// How much light a strip of the roll catches.
  ///
  /// Full on where the paper still faces up, falling away as it turns towards
  /// edge-on, which is what makes the arc read as round rather than as a band
  /// of flat colour.
  Color shadeAt(Offset p) {
    final d = _lifted(p).clamp(0.0, math.pi * radius);
    final turned = d / radius;
    final light = 0.55 + 0.45 * math.cos(turned).abs();
    return Color.from(alpha: 1, red: light, green: light, blue: light);
  }

  /// The outline of everything that has left the page, for the shadow.
  Path get liftedOutline {
    final polygon = _clipAt(_subdivide(_rect), at: 0, keepBeyond: true);
    if (polygon.length < 3) return Path();
    return _polygon(polygon.map(warp).toList());
  }

  /// Which way the shadow falls: away from the curl line, under the raised
  /// paper.
  Offset get shadowOffset => Offset(-_normal.dx * 3, -_normal.dy * 3 + 2);
}

/// Which face of the sheet the reader is looking at.
///
/// Two, not four. It was split by position as well — flat, climbing, over the
/// top, lying back down — and each part was clipped to its own outline and
/// drawn separately, which left a hairline of the page below showing through
/// every join. Down the middle of a turning page that reads as a crack in the
/// paper. What actually differs is the face, so that is all this distinguishes.
enum _Face {
  /// Printed side up: lying on the book, or climbing the near side of the roll.
  printed,

  /// The reverse: over the top of the roll, and lying face-down beyond it.
  reverse,
}
