import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/conversion.dart';
import '../../core/money.dart';
import '../../data/ledger_repository.dart';
import '../../data/models.dart';
import '../theme/ledger_colors.dart';
import '../theme/motion.dart';
import '../theme/tokens.dart';

/// The totals for the page you are looking at, as a panel pinned to the bottom.
///
/// Scoped to one currency family, matching the page above it: the lira page
/// totals lira, the dollar page totals dollars. It used to total the whole
/// ledger in a currency of its own choosing, which meant the bar under the lira
/// page was quietly answering a different question than the page was — and it
/// needed a currency switcher, a rate line and an exclusion warning to explain
/// itself.
///
/// Scoping it removes all of that. Inside one page no exchange rate is ever
/// involved: the dollar page is dollars throughout, and the two lira are one
/// currency related by the fixed 100:1 redenomination, never a rate. So there
/// is nothing to configure, nothing to convert silently, and nothing that can
/// be left out of the figure (Principle IV) — whatever is not here is on the
/// other page, one tap away.
///
/// Closed by default, and no more than a chevron until it is asked for. The
/// figures are worth having but they are not what the screen is for: the ledger
/// is, and a permanent bar was spending a sixth of it on two numbers most
/// visits do not need. One tap brings them back for as long as they are wanted.
///
/// Deliberately **not** a draggable scrollable sheet: it is sized by its
/// content and opens and closes by tapping its handle.
class TotalsSheet extends ConsumerStatefulWidget {
  const TotalsSheet({super.key, required this.tab, this.expandable = false});

  /// Which page's totals to show.
  final LedgerTab tab;

  /// Whether an opened panel also carries the per-denomination breakdown.
  ///
  /// Off by default: the panel's job is the two figures, and the breakdown is
  /// reachable anyway — every account page lists its own movements by the
  /// denomination they were recorded in.
  ///
  /// Pass true to bring it back; it then appears only on a page that actually
  /// has more than one denomination to show, which is never the dollar page.
  final bool expandable;

  /// Approximate open height as a fraction of the screen, used by the ledger
  /// to keep its last row and its button clear of the panel.
  static const openFraction = 0.17;

  /// The same, with only the handle showing.
  static const closedFraction = 0.06;

  /// What the ledger should keep clear right now.
  static double reservedFraction(WidgetRef ref) =>
      ref.watch(totalsOpenProvider) ? openFraction : closedFraction;

  @override
  ConsumerState<TotalsSheet> createState() => _TotalsSheetState();
}

class _TotalsSheetState extends ConsumerState<TotalsSheet>
    with TickerProviderStateMixin {
  /// Driven by a spring rather than a curve, which is the whole of what makes
  /// iOS sheets feel the way they do.
  ///
  /// A curve is a fixed shape over a fixed duration: it always takes the same
  /// time no matter where it starts, so interrupting one mid-flight makes it
  /// visibly restart. A spring is defined by where it is now and how fast it is
  /// already moving, so a panel caught halfway carries its momentum into the
  /// new direction and simply settles. Slightly under-damped -- critical here
  /// would be a damping of about 41 -- so it arrives with the faintest settle
  /// instead of stopping dead.
  static const _spring = SpringDescription(
    mass: 1,
    stiffness: 420,
    damping: 40,
  );

  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: Motion.enter,
  );

  /// Drives the two figures collapsing into their net and back.
  ///
  /// Asymmetric on purpose. Going in is a two-second reveal, because it is
  /// showing something the ledger otherwise refuses to show and it should feel
  /// like a deliberate act. Coming back is quick: returning to the truthful
  /// view should never make anyone wait.
  late final AnimationController _net = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 2),
    reverseDuration: Motion.standard,
  );

  bool get _isOpen => _controller.value > 0.5;
  bool get _netShown => _net.value > 0.5;

  /// How far the hand has to travel to take the panel from shut to open.
  ///
  /// Roughly the height the panel gains, so the paper under the finger moves at
  /// the speed of the finger.
  static const _travel = 170.0;

  @override
  void dispose() {
    _controller.dispose();
    _net.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    // Restored, not replayed. The reveal belongs to the moment the net is
    // asked for; playing it again every time this widget is rebuilt would put
    // two seconds of sparkles between the user and the ledger.
    if (ref.read(netViewProvider)) _net.value = 1;
    // Likewise for the panel: a sheet that reopened with a flourish every time
    // the ledger rebuilt would be movement the user did not ask for.
    if (ref.read(totalsOpenProvider)) _controller.value = 1;
  }

  void _toggleNet() {
    final showNet = !_netShown;
    showNet ? _net.forward() : _net.reverse();
    ref.read(netViewProvider.notifier).state = showNet;
  }

  void _toggle() => _isOpen ? _close() : _open();

  void _open() {
    ref.read(totalsOpenProvider.notifier).state = true;
    _settleTo(1);
  }

  void _close() {
    ref.read(totalsOpenProvider.notifier).state = false;
    _settleTo(0);
  }

  void _settleTo(double target) {
    // Carries the current velocity in, so a rapid open-close-open reads as one
    // continuous movement rather than three separate ones.
    _controller.animateWith(
      SpringSimulation(
        _spring,
        _controller.value,
        target,
        _controller.velocity,
      ),
    );
  }

  @override
  void didUpdateWidget(TotalsSheet oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Neither the open state nor the net is reset when the page changes. Both
    // are preferences now, and the figures behind them are recomputed from the
    // page on show -- switching to the dollar page gives the dollar page's
    // totals, in a panel that stays however the user left it.
  }

  @override
  Widget build(BuildContext context) {
    final all =
        ref.watch(currencyTotalsProvider).valueOrNull ??
        const <CurrencyTotals>[];
    final currencies =
        ref.watch(currenciesProvider).valueOrNull ?? const <Currency>[];

    // Only this page's currencies.
    final ids = widget.tab.currencyIds;
    final perCurrency = all.where((t) => ids.contains(t.currency.id)).toList();

    // Nothing outstanding on this page: no panel, rather than a row of zeroes.
    if (perCurrency.isEmpty || currencies.isEmpty) {
      return const SizedBox.shrink();
    }

    // The lira page can be read in either denomination; the tab label flips it.
    final displayId = widget.tab == LedgerTab.lira
        ? ref.watch(liraDisplayProvider)
        : widget.tab.primaryCurrencyId;
    final display = currencies.firstWhere(
      (c) => c.id == displayId,
      orElse: () => currencies.first,
    );

    final conversion = Conversion(
      usdRatePivot: ref.watch(usdRateProvider).valueOrNull,
    );

    // Within one page this never returns null: the dollar page converts the
    // dollar to itself, and the two lira are joined by the fixed ratio. No
    // exchange rate is consulted, so no figure can go missing.
    var owedTo = 0;
    var owedBy = 0;
    for (final totals in perCurrency) {
      owedTo +=
          conversion.convert(
            totals.owedToUserMinor,
            from: totals.currency,
            to: display,
          ) ??
          0;
      owedBy +=
          conversion.convert(
            totals.owedByUserMinor,
            from: totals.currency,
            to: display,
          ) ??
          0;
    }

    // The breakdown is only worth carrying when the caller allows it *and*
    // there is more than one denomination to break down, which on the dollar
    // page there never is.
    final showBreakdown = widget.expandable && perCurrency.length > 1;

    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        // The spring is what shapes the motion now, so the controller value is
        // used directly -- wrapping it in a CurvedAnimation would ease an
        // already-eased value, and would assert the moment the spring
        // overshoots past one.
        final t = _controller.value.clamp(0.0, 1.0);
        // No scrim, and nothing covering the ledger. The panel is a bar the
        // user opened to read alongside the list, not a modal asking to be
        // dismissed before anything else can happen -- scrolling the ledger
        // with the totals in view is the point of opening them.
        return Align(
          alignment: Alignment.bottomCenter,
          child: GestureDetector(
            // The panel follows the finger the whole way, opening and closing
            // by however far the hand has moved. Waiting for the finger to lift
            // and then playing an animation is a control that reports what it
            // decided; this one is the thing being moved.
            onVerticalDragUpdate: (details) {
              final delta = details.primaryDelta ?? 0;
              _controller.value = (_controller.value - delta / _travel).clamp(
                0.0,
                1.0,
              );
            },
            onVerticalDragEnd: (details) {
              final velocity = details.primaryVelocity ?? 0;
              // A flick decides it outright; otherwise it settles whichever way
              // it is already more than half of.
              if (velocity < -120) {
                _open();
              } else if (velocity > 120) {
                _close();
              } else {
                _isOpen ? _open() : _close();
              }
            },
            // A push across shuts it: the panel is a lid, and any shove away
            // from where it sits closes it.
            onHorizontalDragEnd: (_) => _close(),
            child: _Panel(
              progress: t,
              tab: widget.tab,
              display: display,
              owedToUserMinor: owedTo,
              owedByUserMinor: owedBy,
              perCurrency: perCurrency,
              showBreakdown: showBreakdown,
              onToggle: _toggle,
              reveal: _net,
              onToggleNet: _toggleNet,
            ),
          ),
        );
      },
    );
  }
}

class _Panel extends StatelessWidget {
  const _Panel({
    required this.progress,
    required this.tab,
    required this.display,
    required this.owedToUserMinor,
    required this.owedByUserMinor,
    required this.perCurrency,
    required this.showBreakdown,
    required this.onToggle,
    required this.reveal,
    required this.onToggleNet,
  });

  final double progress;
  final LedgerTab tab;
  final Currency display;
  final int owedToUserMinor;
  final int owedByUserMinor;
  final List<CurrencyTotals> perCurrency;
  final bool showBreakdown;
  final VoidCallback onToggle;
  final Animation<double> reveal;
  final VoidCallback onToggleNet;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final screen = MediaQuery.of(context).size.width;

    // A dome rising out of the bottom edge, small when shut and wide when open.
    // The radius is half the width in both states, so the top is a true
    // half-circle at every point of the travel rather than a rectangle whose
    // corners happen to be round.
    final width = lerpDouble(148, screen, progress)!;

    return SizedBox(
      width: width,
      child: Material(
        color: theme.colorScheme.surfaceContainerLow,
        elevation: Elevations.low + 6 * progress,
        borderRadius: BorderRadius.vertical(top: Radius.circular(width / 2)),
        clipBehavior: Clip.antiAlias,
        child: ConstrainedBox(
          // A ceiling only, so unusually long content cannot overflow the
          // screen.
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(context).size.height * 0.8,
          ),
          // No AnimatedSize: the height is the drag's own, so an animation
          // chasing it would lag a finger that is already somewhere else.
          child: SingleChildScrollView(
            physics: const ClampingScrollPhysics(),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _Handle(tab: tab, progress: progress, onTap: onToggle),
                // Revealed by however far open the panel is, from the first
                // pixel of the drag. It used to appear all at once past the
                // halfway point, which made the first half of the gesture
                // look like nothing was happening and the second half like
                // the panel had jumped.
                ClipRect(
                  child: Align(
                    alignment: Alignment.topCenter,
                    heightFactor: progress.clamp(0.0, 1.0),
                    child: Opacity(
                      opacity: progress.clamp(0.0, 1.0),
                      child: Padding(
                        // Clear of the dome's curved sides, which cut the
                        // corners off anything squared up against them.
                        padding: const EdgeInsets.symmetric(
                          horizontal: Insets.lg,
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _Summary(
                              display: display,
                              owedToUserMinor: owedToUserMinor,
                              owedByUserMinor: owedByUserMinor,
                              reveal: reveal,
                              onTap: onToggleNet,
                            ),
                            if (showBreakdown)
                              _Breakdown(perCurrency: perCurrency),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                SizedBox(
                  height: Insets.sm + MediaQuery.of(context).padding.bottom,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The strip that opens and closes the panel.
///
/// Closed it is a chevron alone: the panel has to be discoverable without
/// spending a line of the ledger explaining itself, and an upward arrow at the
/// bottom edge of a screen means one thing. Open, it names what the figures
/// cover, so the panel cannot be read as the whole ledger when it is only one
/// page of it.
class _Handle extends StatelessWidget {
  const _Handle({
    required this.tab,
    required this.progress,
    required this.onTap,
  });

  final LedgerTab tab;
  final double progress;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final open = progress > 0.5;

    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          Insets.lg,
          // Closed, this strip is the whole tap target, so it is given the
          // height a thumb needs rather than the padding a heading wants.
          open ? Insets.sm : Insets.md,
          Insets.lg,
          open ? 0 : Insets.sm,
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (open) ...[
              Text(
                'إجمالي ${tab.label}',
                style: theme.textTheme.labelLarge?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(width: Insets.xs),
            ],
            // Points the way the panel will go next.
            Transform.rotate(
              angle: math.pi * progress,
              child: Icon(
                Icons.keyboard_arrow_up,
                size: open ? 18 : 22,
                color: theme.colorScheme.outline,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The two figures for this page, and -- on request -- their net.
///
/// The pair is the honest view and the resting state. لك and عليك are owed by
/// and to different people; one number cannot be spent and cannot be collected,
/// which is why the ledger refuses to store or aggregate it anywhere (constitution
/// Principle III, and there is no `net` field on [CurrencyTotals] to hold one).
///
/// But a shopkeeper still asks "am I up or down overall", and answering that
/// only in his head is its own kind of unhelpful. So the net is available as a
/// deliberate, temporary, clearly-labelled view: tapped for, animated as
/// something out of the ordinary, never the default, reset when the page
/// changes, and absent from the rows, the account pages and the shared summary.
///
/// It is a single-currency subtraction. The sheet is scoped to one currency
/// family, so nothing is converted to produce it.
class _Summary extends StatelessWidget {
  const _Summary({
    required this.display,
    required this.owedToUserMinor,
    required this.owedByUserMinor,
    required this.reveal,
    required this.onTap,
  });

  final Currency display;
  final int owedToUserMinor;
  final int owedByUserMinor;
  final Animation<double> reveal;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          Insets.md,
          Insets.sm,
          Insets.md,
          Insets.sm,
        ),
        child: AnimatedBuilder(
          animation: reveal,
          builder: (context, _) {
            final t = reveal.value;

            // The pair leaves first, the net arrives last, and the sparkles
            // cover the handover in between.
            final pair =
                1 - Curves.easeIn.transform((t / 0.35).clamp(0.0, 1.0));
            final net = Curves.easeOutBack.transform(
              ((t - 0.55) / 0.45).clamp(0.0, 1.0),
            );
            final sparkle = ((t - 0.15) / 0.7).clamp(0.0, 1.0);

            return Stack(
              alignment: Alignment.center,
              children: [
                // Stays in the tree at zero opacity so the panel keeps its
                // height and nothing below it jumps.
                Opacity(
                  opacity: pair,
                  child: IgnorePointer(
                    ignoring: t > 0.5,
                    child: Transform.scale(
                      scale: 0.86 + 0.14 * pair,
                      child: Row(
                        children: [
                          Expanded(
                            child: _CompactTotal(
                              direction: EntryDirection.credit,
                              amountMinor: owedToUserMinor,
                              currency: display,
                            ),
                          ),
                          const SizedBox(width: Insets.sm + 2),
                          Expanded(
                            child: _CompactTotal(
                              direction: EntryDirection.debit,
                              amountMinor: owedByUserMinor,
                              currency: display,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                // Only on the way in. Coming back is a plain, quick fade --
                // the flourish is for the moment of arithmetic, not for
                // returning to the figures that were always true.
                if (reveal.status == AnimationStatus.forward &&
                    sparkle > 0 &&
                    sparkle < 1)
                  Positioned.fill(
                    child: IgnorePointer(child: _Sparkles(progress: sparkle)),
                  ),
                if (net > 0.001)
                  Opacity(
                    opacity: net.clamp(0.0, 1.0),
                    child: Transform.scale(
                      scale: net.clamp(0.0, 1.2),
                      child: _NetTotal(
                        amountMinor: owedToUserMinor - owedByUserMinor,
                        currency: display,
                      ),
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

/// The net, as one figure, said plainly.
class _NetTotal extends StatelessWidget {
  const _NetTotal({required this.amountMinor, required this.currency});

  /// Positive means لك overall, negative means عليك. Zero is settled.
  final int amountMinor;
  final Currency currency;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ledger = LedgerColors.of(context);

    final direction = amountMinor == 0
        ? null
        : amountMinor > 0
        ? EntryDirection.credit
        : EntryDirection.debit;

    final container = ledger.containerFor(direction);
    final onContainer = ledger.onContainerFor(direction);

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: Insets.xl,
        vertical: Insets.md,
      ),
      decoration: BoxDecoration(
        color: container,
        borderRadius: Corners.lgAll,
        border: Border.all(color: onContainer.withValues(alpha: 0.28)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Named for what it is. A bare figure here would read as a balance,
          // which is the misunderstanding this whole view has to avoid.
          Text(
            'الصافي',
            style: theme.textTheme.labelMedium?.copyWith(
              color: onContainer.withValues(alpha: 0.80),
            ),
          ),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                if (direction != null) ...[
                  Text(
                    direction.label,
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: onContainer,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(width: Insets.sm),
                ],
                Text(
                  direction == null
                      ? 'مسدد'
                      : Money.format(
                          amountMinor.abs(),
                          decimalPlaces: currency.decimalPlaces,
                        ),
                  style: theme.textTheme.headlineSmall?.copyWith(
                    color: onContainer,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                if (direction != null) ...[
                  const SizedBox(width: Insets.xs),
                  Text(
                    currency.code,
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: onContainer.withValues(alpha: 0.75),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The burst that covers the handover.
///
/// Four-pointed sparkles on staggered timings, each rising, turning and fading.
/// `Icons.auto_awesome` is the same glyph, so this needs no asset and no
/// painter.
class _Sparkles extends StatelessWidget {
  const _Sparkles({required this.progress});

  /// 0 to 1 across the burst.
  final double progress;

  /// Where each one sits, how big, when it starts, and how far it turns.
  /// Fixed rather than random so the burst is the same every time -- a
  /// flourish that reshuffles itself looks like a glitch.
  static const _spec =
      <({Alignment at, double size, double delay, double turn})>[
        (at: Alignment(-0.72, -0.55), size: 20, delay: 0.00, turn: 0.5),
        (at: Alignment(0.66, -0.62), size: 16, delay: 0.10, turn: -0.4),
        (at: Alignment(-0.30, 0.70), size: 14, delay: 0.18, turn: 0.6),
        (at: Alignment(0.34, 0.66), size: 22, delay: 0.26, turn: -0.5),
        (at: Alignment(-0.95, 0.20), size: 12, delay: 0.34, turn: 0.3),
        (at: Alignment(0.95, 0.12), size: 18, delay: 0.42, turn: -0.6),
        (at: Alignment(0.02, -0.85), size: 15, delay: 0.50, turn: 0.45),
      ];

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Stack(
      children: [
        for (var i = 0; i < _spec.length; i++)
          Builder(
            builder: (context) {
              final s = _spec[i];
              final local = ((progress - s.delay) / 0.45).clamp(0.0, 1.0);
              if (local <= 0 || local >= 1) return const SizedBox.shrink();

              // Up at the start, gone by the end, brightest in the middle.
              final fade = math.sin(math.pi * local);

              return Align(
                alignment: s.at,
                child: Transform.rotate(
                  angle: local * s.turn * 2 * math.pi,
                  child: Transform.scale(
                    scale: 0.45 + 0.85 * local,
                    child: Opacity(
                      opacity: fade,
                      child: Icon(
                        Icons.auto_awesome,
                        size: s.size,
                        color: i.isEven ? scheme.primary : scheme.tertiary,
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
      ],
    );
  }
}

/// One of the two headline figures, as a tinted tile.
class _CompactTotal extends StatelessWidget {
  const _CompactTotal({
    required this.direction,
    required this.amountMinor,
    required this.currency,
  });

  final EntryDirection direction;
  final int amountMinor;
  final Currency currency;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ledger = LedgerColors.of(context);

    // The tile is a filled container, so its text takes the matching
    // "on-container" tone rather than the plain direction colour. Painting the
    // direction colour onto a tint of itself is what left عليك unreadable on
    // the dark theme -- a mid red on a 10%-red ground is barely two to one.
    final container = ledger.containerFor(direction);
    final onContainer = ledger.onContainerFor(direction);
    final icon = direction == EntryDirection.credit
        ? Icons.south_west
        : Icons.north_east;

    return Container(
      // Tighter than a card. Two of these sit side by side inside a dome that
      // curves in at both top corners; at card padding they filled it edge to
      // edge and the shape stopped reading as a shape.
      padding: const EdgeInsets.symmetric(
        horizontal: Insets.sm,
        vertical: Insets.sm,
      ),
      decoration: BoxDecoration(
        color: container,
        borderRadius: Corners.mdAll,
        border: Border.all(
          color: onContainer.withValues(alpha: 0.20),
          width: Sizes.border,
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 12, color: onContainer),
              const SizedBox(width: 4),
              Text(
                direction.label,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: onContainer,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
          // Animates when the figure changes, so an entry saved elsewhere is
          // visibly reflected here rather than silently swapping.
          AnimatedSwitcher(
            duration: Motion.of(context, Motion.standard),
            transitionBuilder: (child, animation) => FadeTransition(
              opacity: animation,
              child: SizeTransition(
                sizeFactor: animation,
                axis: Axis.horizontal,
                child: child,
              ),
            ),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              key: ValueKey('${direction.name}-$amountMinor-${currency.id}'),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Text(
                    Money.format(
                      amountMinor,
                      decimalPlaces: currency.decimalPlaces,
                    ),
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: onContainer,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(width: 3),
                  Text(
                    currency.code,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: onContainer.withValues(alpha: 0.75),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The same money split by the denomination it was actually recorded in.
///
/// Only ever shown on the lira page, and only when both denominations are in
/// play: it is the one thing the headline figure hides, since combining them is
/// a redenomination rather than a conversion and leaves no trace otherwise.
class _Breakdown extends StatelessWidget {
  const _Breakdown({required this.perCurrency});

  final List<CurrencyTotals> perCurrency;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(Insets.lg, 0, Insets.lg, Insets.xs),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Divider(height: Insets.lg),
          Text(
            'كما هي مسجَّلة',
            style: theme.textTheme.labelLarge?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: Insets.sm),
          for (final totals in perCurrency) _BreakdownLine(totals: totals),
        ],
      ),
    );
  }
}

class _BreakdownLine extends StatelessWidget {
  const _BreakdownLine({required this.totals});

  final CurrencyTotals totals;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Expanded(
            flex: 4,
            child: Text(
              totals.currency.name,
              style: theme.textTheme.bodyMedium,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          Expanded(
            flex: 3,
            child: _Figure(
              direction: EntryDirection.credit,
              amountMinor: totals.owedToUserMinor,
              currency: totals.currency,
            ),
          ),
          Expanded(
            flex: 3,
            child: _Figure(
              direction: EntryDirection.debit,
              amountMinor: totals.owedByUserMinor,
              currency: totals.currency,
            ),
          ),
        ],
      ),
    );
  }
}

/// One figure in the breakdown: the direction word, then the amount.
///
/// The word is always present, so the pair reads correctly without relying on
/// the colour (FR-016).
class _Figure extends StatelessWidget {
  const _Figure({
    required this.direction,
    required this.amountMinor,
    required this.currency,
  });

  final EntryDirection direction;
  final int amountMinor;
  final Currency currency;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colour = LedgerColors.of(context).forDirection(direction);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          direction.label,
          style: theme.textTheme.labelSmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerRight,
          child: Text(
            Money.format(amountMinor, decimalPlaces: currency.decimalPlaces),
            style: theme.textTheme.titleSmall?.copyWith(
              color: colour,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
      ],
    );
  }
}

/// Whether the totals bar is showing the net rather than the pair.
///
/// Held here rather than inside the bar so the choice survives everything that
/// rebuilds or replaces that widget -- opening an account and coming back,
/// switching between the lira and dollar pages, a write refreshing the ledger.
/// Asking for the net and having it revert on the next tap was the whole
/// complaint.
///
/// Deliberately *not* written to the database. It lasts the session and is gone
/// on the next launch, because the pair is what the ledger considers true: a
/// remembered net would quietly become the balance, and one number cannot be
/// collected or spent when the لك is owed by different people than the عليك
/// (constitution Principle III).
final netViewProvider = StateProvider<bool>((ref) => false);

/// Whether the totals panel is open.
///
/// Closed to start, every launch. The ledger is what the screen is for, and the
/// totals are a question asked occasionally — a panel that reopened itself
/// every morning would be back to spending a sixth of the list on two figures
/// nobody had asked for yet.
///
/// Held outside the widget so the ledger can reserve the right amount of space
/// for it, and so switching between the lira and dollar pages does not close a
/// panel the user opened.
final totalsOpenProvider = StateProvider<bool>((ref) => false);
