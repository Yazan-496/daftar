import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/ledger_repository.dart';
import '../data/models.dart';
import 'new_account_screen.dart';
import 'person_screen.dart';
import '../core/conversion.dart';
import 'theme/motion.dart';
import 'theme/tokens.dart';
import 'widgets/app_drawer.dart';
import 'widgets/confirm_delete.dart';
import 'widgets/dollar_refresh_button.dart';
import 'widgets/ledger_mark.dart';
import 'widgets/licence_sheet.dart';
import 'widgets/lira_denomination_toggle.dart';
import 'widgets/person_row.dart';
import 'widgets/share_account.dart';
import 'widgets/page_turn.dart';
import 'widgets/totals_sheet.dart';

/// The ledger: everyone the shopkeeper trades with, and what each one owes.
///
/// The totals live in a bar at the bottom (FR-014c) so the list gets the full
/// screen. That bar is scoped to the page on show. See [TotalsSheet].
class PeopleScreen extends ConsumerStatefulWidget {
  const PeopleScreen({super.key});

  @override
  ConsumerState<PeopleScreen> createState() => _PeopleScreenState();
}

class _PeopleScreenState extends ConsumerState<PeopleScreen>
    with TickerProviderStateMixin {
  final _search = TextEditingController();
  var _query = '';

  /// The ledger is split by currency family: lira on one page, dollars on the
  /// other. A person holding both appears on both, and the totals panel below
  /// follows the page it is under.
  late final TabController _tabs = TabController(
    length: LedgerTab.values.length,
    vsync: this,
  )..addListener(() => setState(() {}));

  @override
  void initState() {
    super.initState();
    _search.addListener(() {
      if (_search.text != _query) setState(() => _query = _search.text);
    });
    // Refresh the dollar rate once on launch, only if it is a day old or
    // missing. Runs after the first frame so it never delays the ledger
    // appearing, and a failure is reported without blocking anything.
    WidgetsBinding.instance.addPostFrameCallback((_) => _refreshRateOnLaunch());
  }

  Future<void> _refreshRateOnLaunch() async {
    final result = await ref
        .read(rateRefresherProvider)
        .refresh(onlyIfStale: true);
    if (!mounted) return;

    ref
      ..invalidate(usdRateProvider)
      ..invalidate(usdRateUpdatedAtProvider)
      ..invalidate(convertedTotalsProvider);

    // Only speak up when something actually changed. Announcing "unchanged" or
    // "no network" on every cold start would be nagging.
    if (result is RateRefreshed) showRateResult(context, result);
  }

  @override
  void dispose() {
    _search.dispose();
    _tabs.dispose();
    super.dispose();
  }

  /// Filters by name using the same Arabic folding as duplicate detection, so
  /// typing "احمد" finds "أحمد".
  List<PersonSummary> _filter(List<PersonSummary> all) {
    final needle = LedgerRepository.normalizeName(_query);
    if (needle.isEmpty) return all;
    return all
        .where(
          (s) =>
              LedgerRepository.normalizeName(s.person.name).contains(needle) ||
              (s.person.phone ?? '').contains(_query.trim()),
        )
        .toList();
  }

  /// People belonging on [tab], each carrying only that page's balances.
  ///
  /// Someone holding both lira and dollars appears on both pages, showing only
  /// the relevant half. People with nothing outstanding sit on the lira page so
  /// they are not lost between the two.
  List<PersonSummary> _forTab(List<PersonSummary> all, LedgerTab tab) {
    final ids = tab.currencyIds;
    final result = <PersonSummary>[];

    for (final summary in all) {
      final balances = summary.balances
          .where((b) => ids.contains(b.currency.id))
          .toList();

      // Membership follows the movements, not the balance. It used to follow
      // the balance, which quietly moved accounts between pages the moment they
      // settled: closing a dollar account brought its dollars to zero, so it
      // vanished from the dollar page and reappeared among the lira. An account
      // belongs to the page its money was recorded in, whatever that money now
      // adds up to.
      if (summary.countIn(ids) == 0) {
        // No movements in this currency at all. An account with no movements
        // anywhere is parked on the lira page rather than hidden entirely.
        if (tab == LedgerTab.lira && summary.entryCount == 0) {
          result.add(summary);
        }
        continue;
      }

      result.add(
        PersonSummary(
          person: summary.person,
          balances: balances,
          // This page's own count, not the whole-ledger figure: a person with
          // 3 lira entries and 2 dollar ones shows 3 here and 2 on the other tab.
          entryCount: summary.countIn(ids),
          countByCurrency: summary.countByCurrency,
          // Carried through, not recomputed: these decide whether the row's
          // menu offers redenomination at all.
          convertibleCount: summary.convertibleCount,
          restorableCount: summary.restorableCount,
          lastActivity: summary.lastActivity,
          // Carried through, not recomputed. These decide the row's pin badge
          // and where it sorts; dropping them here would leave every row on the
          // page looking unpinned however it was stored.
          lastTouched: summary.lastTouched,
          pinnedAt: summary.pinnedAt,
          closedFamilies: summary.closedFamilies,
          // Scoped to this page. An account settled in lira may still be
          // running in dollars, and the dollar page must not draw it as closed.
          isClosed: summary.isClosedIn(ids),
        ),
      );
    }
    return result;
  }

  Future<void> _addPerson() async {
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => const NewAccountScreen()),
    );
    if ((saved ?? false) && mounted) refreshLedger(ref);
  }

  @override
  Widget build(BuildContext context) {
    final people = ref.watch(peopleProvider);
    final theme = Theme.of(context);

    return Scaffold(
      drawer: const AppDrawer(),
      appBar: AppBar(
        // The mark from the splash, at reading size. The launch animation
        // builds an identity in three seconds; without it here the ledger
        // would look like a different app than the one that just opened.
        title: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            LedgerMark(size: 26),
            SizedBox(width: 9),
            Text(
              'دفتر الحسابات',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
          ],
        ),
        centerTitle: true,
        // Flat until the list scrolls under it, then it lifts — so the bar has
        // a shadow only when there is something beneath it.
        elevation: 0,
        scrolledUnderElevation: 3,
        backgroundColor: theme.colorScheme.surface,
        surfaceTintColor: theme.colorScheme.primary,
        actions: [
          // Beside the rate, as an icon. It was a full-width button along the
          // bottom of the screen, which is a lot of permanent furniture for one
          // action — and it sat where the totals panel now opens.
          IconButton(
            onPressed: _addPerson,
            icon: const Icon(Icons.person_add_alt_1),
            tooltip: 'حساب جديد',
          ),
          const DollarRefreshButton(),
        ],
        // The ledger is split by currency family. A person holding both lira
        // and dollars appears on both pages, showing only the relevant half.
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(60),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
            child: Container(
              height: 52,
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(26),
              ),
              // A pill selector rather than underlined tabs: the selected side
              // is obvious at a glance, and both halves are large targets.
              child: TabBar(
                controller: _tabs,
                dividerColor: Colors.transparent,
                indicatorSize: TabBarIndicatorSize.tab,
                indicatorPadding: const EdgeInsets.all(4),
                labelColor: theme.colorScheme.onPrimary,
                unselectedLabelColor: theme.colorScheme.onSurfaceVariant,
                labelStyle: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
                unselectedLabelStyle: theme.textTheme.titleSmall,
                indicator: BoxDecoration(
                  color: theme.colorScheme.primary,
                  borderRadius: BorderRadius.circular(22),
                ),
                tabs: const [
                  // The lira tab carries the denomination switch, next to the
                  // name it changes. See [LiraTabLabel].
                  Tab(height: 44, child: LiraTabLabel()),
                  Tab(height: 44, child: Text('الدولار')),
                ],
              ),
            ),
          ),
        ),
      ),
      // Paper, with the faintest warmth at the top so the cards have something
      // to sit on. It used to be a third of the screen washed in the brand's
      // primary container: a green band across the top of a white ledger,
      // strong enough to tint the rows sitting in it and to leave a visible
      // seam where it ran out. This is a wash, not a panel — barely there in
      // the light theme, and a lift rather than a tint in the dark one, where
      // the same green over near-black went muddy.
      body: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              theme.colorScheme.primary.withValues(
                alpha: theme.brightness == Brightness.dark ? 0.07 : 0.045,
              ),
              theme.colorScheme.surface.withValues(alpha: 0),
            ],
            // Runs out most of the way down, so there is no line where the
            // wash stops — the eye should never find its edge.
            stops: const [0, 0.9],
          ),
        ),
        child: Stack(
          children: [
            // Sits under everything. On a short ledger the lower half of the
            // screen is otherwise blank, which is where the eye lands first;
            // this gives it something to land on without competing with a row.
            const Positioned.fill(child: _Watermark()),
            Column(
              children: [
                // Search sits at the top of the ledger, above the rows, and
                // folds away as the list is scrolled into.
                _SearchBar(controller: _search),
                // Draws nothing at all until the free allowance is nearly
                // spent, so it costs the ordinary user no space.
                const LicenceSheet(),
                Expanded(
                  child: AnimatedSwitcher(
                    // Any change of state cross-fades rather than snapping.
                    duration: Motion.of(context, Motion.standard),
                    child: people.when(
                      loading: () => const Center(
                        key: ValueKey('loading'),
                        child: CircularProgressIndicator(),
                      ),
                      error: (e, _) => Center(
                        key: const ValueKey('error'),
                        child: Text('خطأ: $e'),
                      ),
                      data: (list) {
                        if (list.isEmpty) {
                          return const _EmptyState(key: ValueKey('empty'));
                        }
                        // A page of the دفتر, turned by hand. The tab pill above
                        // still switches pages with a tap; this is the same move
                        // made with a thumb, and it is the one that feels like
                        // the book the app is named after.
                        return PageTurnView(
                          key: const ValueKey('tabs'),
                          index: _tabs.index,
                          length: LedgerTab.values.length,
                          onChanged: (index) => _tabs.animateTo(index),
                          itemBuilder: (context, index) {
                            final tab = LedgerTab.values[index];
                            final people = _forTab(_filter(list), tab);
                            if (people.isEmpty) {
                              return _query.trim().isEmpty
                                  ? _EmptyTab(tab: tab)
                                  : _NoResults(query: _query);
                            }
                            return _PeopleList(people: people, tab: tab);
                          },
                        );
                      },
                    ),
                  ),
                ),
              ],
            ),
            // Fills the stack so its scrim can catch taps outside the panel.
            // Scoped to the page on show: the bar answers the same question
            // the list above it is answering.
            Positioned.fill(
              child: TotalsSheet(tab: LedgerTab.values[_tabs.index]),
            ),
          ],
        ),
      ),
    );
  }
}

/// The mark, oversized and nearly invisible, low on the page.
///
/// Faint enough that a row passing over it does not become harder to read --
/// it should register as a texture in the paper, not as a picture.
class _Watermark extends ConsumerWidget {
  const _Watermark();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final bottomInset =
        MediaQuery.of(context).size.height * TotalsSheet.reservedFraction(ref);

    return IgnorePointer(
      child: Align(
        alignment: Alignment.bottomCenter,
        child: Padding(
          padding: EdgeInsets.only(bottom: bottomInset + 28),
          child: LedgerMark(
            size: 210,
            // The rim is a hard black ring; at this opacity it would be the
            // only part that reads, turning the mark into a circle outline.
            rim: false,
            opacity: dark ? 0.055 : 0.045,
          ),
        ),
      ),
    );
  }
}

/// Soft-deletes what this page holds of an account, with a way back.
///
/// Deletes **this page's currencies only**. A row on the lira page is the lira
/// half of an account, and taking the dollar half with it removed rows from a
/// page that was not on screen and was not mentioned in the confirmation. The
/// account itself goes when the deletion empties it — see
/// [LedgerRepository.deletePersonEntries].
///
/// A closed account is the exception and goes whole. Closing settles a balance,
/// and carving one currency out of a settled account is refused for the same
/// reason a single row cannot be deleted from one.
///
/// Two safeguards either way, the same pair the account screen uses. The dialog
/// names how many movements go — and, when the other page is being left alone,
/// how many stay — because "أحمد" alone does not say that fifty entries are
/// attached. The undo bar then covers the case where the user confirmed too
/// quickly.
///
/// The rows are only marked deleted in the database, never removed, so the undo
/// restores exactly the set that went (constitution Principle II).
Future<void> _deletePerson(
  BuildContext context,
  WidgetRef ref,
  PersonSummary summary,
  LedgerTab tab,
) async {
  final repo = ref.read(ledgerRepositoryProvider);
  final person = summary.person.id;

  final total = await repo.countEntriesFor(person);
  final onPage = await repo.countEntriesFor(
    person,
    currencyIds: tab.currencyIds,
  );
  final elsewhere = total - onPage;
  final whole =
      elsewhere == 0 ||
      await repo.isClosed(person, currencyIds: tab.currencyIds);

  if (!context.mounted) return;
  final confirmed = await confirmDelete(
    context,
    title: whole ? 'حذف الحساب' : 'حذف سجلات ${tab.label}',
    message: whole
        ? personDeletionMessage(summary.person.name, total)
        : pageDeletionMessage(
            summary.person.name,
            pageLabel: tab.label,
            otherLabel: tab.other.label,
            onPage: onPage,
            elsewhere: elsewhere,
          ),
  );
  if (!confirmed) return;

  final token = whole
      ? await repo.deletePerson(person)
      : await repo.deletePersonEntries(person, currencyIds: tab.currencyIds);
  refreshLedger(ref);

  if (!context.mounted) return;
  showUndoBar(
    context,
    message: whole ? 'تم حذف الحساب' : 'تم حذف سجلات ${tab.label}',
    onUndo: () async {
      await repo.undoDelete(token);
      refreshLedger(ref);
    },
  );
}

/// Redenominates every old-lira row on one account into new lira, or puts them
/// back.
///
/// A hundred old lira *is* one new lira, so no rate is consulted and none can
/// affect it. Each row keeps the figure it was recorded as, which is what makes
/// [restore] possible at all.
///
/// The count is read again here rather than taken from the summary. The menu
/// decides whether to *offer* this from the summary it was drawn with; by the
/// time it is tapped, that summary may be a moment old, and the figure quoted
/// in a confirmation has to be the one that will actually change.
Future<void> _redenominate(
  BuildContext context,
  WidgetRef ref,
  PersonSummary summary, {
  bool restore = false,
}) async {
  final repo = ref.read(ledgerRepositoryProvider);
  final counts = await repo.redenominationCounts(summary.person.id);
  final affected = restore ? counts.restorable : counts.convertible;
  if (!context.mounted) return;

  if (affected == 0) {
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
        SnackBar(
          content: Text(
            restore
                ? 'لا توجد سجلات محوّلة يمكن إرجاعها'
                : 'لا توجد سجلات بالليرة القديمة',
          ),
        ),
      );
    return;
  }

  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialog) => AlertDialog(
      title: Text(
        restore ? 'إرجاع إلى الليرة القديمة' : 'تحويل القديمة إلى جديدة',
      ),
      content: Text(
        restore
            ? 'سيعود $affected سجلاً في حساب ${summary.person.name} إلى '
                  'الليرة القديمة بقيمته الأصلية تماماً.'
            : 'سيتحوّل $affected سجلاً في حساب ${summary.person.name} '
                  'من الليرة القديمة إلى الجديدة (كل 100 ل.س ق = 1 ل.س ج). '
                  'لا سعر صرف هنا، والتحويل قابل للإرجاع.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialog, false),
          child: const Text('إلغاء'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(dialog, true),
          child: Text(restore ? 'إرجاع' : 'تحويل'),
        ),
      ],
    ),
  );
  if (!(confirmed ?? false)) return;

  final changed = restore
      ? await repo.restoreRedenominated(summary.person.id)
      : await repo.redenominateToNewLira(summary.person.id);
  refreshLedger(ref);

  if (!context.mounted) return;
  ScaffoldMessenger.of(context)
    ..clearSnackBars()
    ..showSnackBar(
      SnackBar(
        content: Text(
          restore ? 'تم إرجاع $changed سجلاً' : 'تم تحويل $changed سجلاً',
        ),
      ),
    );
}

/// Rules one half of an account off, from the ledger row itself.
///
/// This page's currencies only — the other half is left running on its own
/// page, and the dialog says so.
Future<void> _closeAccount(
  BuildContext context,
  WidgetRef ref,
  PersonSummary summary,
  LedgerTab tab,
) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialog) => AlertDialog(
      title: Text('إغلاق حساب ${tab.label}'),
      content: Text(
        'سيُضاف سجل تسوية يجعل رصيد ${summary.person.name} بـ${tab.label} '
        'صفراً. حساب ${tab.other.label} لا يتغيّر.\n\n'
        'لا يُحذف أي سجل، ولا تُعدَّل السجلات السابقة بعد الإغلاق. إضافة سجل '
        'جديد تعيد فتح هذا الحساب.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialog, false),
          child: const Text('إلغاء'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(dialog, true),
          child: const Text('إغلاق'),
        ),
      ],
    ),
  );
  if (!(confirmed ?? false)) return;

  // This page's currencies only. Closing from the lira page settles the lira
  // and leaves the dollar side running on its own page.
  await ref
      .read(ledgerRepositoryProvider)
      .closeAccount(summary.person.id, currencyIds: tab.currencyIds);
  refreshLedger(ref);

  if (!context.mounted) return;
  ScaffoldMessenger.of(context)
    ..clearSnackBars()
    ..showSnackBar(SnackBar(content: Text('تم إغلاق حساب ${tab.label}')));
}

/// Reloads the ledger after any write, so balances and totals update at once.
void refreshLedger(WidgetRef ref) {
  ref
    ..invalidate(peopleProvider)
    // Every account's rows, not just the ledger's summary of them. Redenominate
    // an account from here and the figures on its own page are computed from a
    // list that was loaded before the change — so the account read as untouched
    // until the app was restarted. Invalidating the family clears every account
    // that has been opened, which is the only set that can be stale.
    ..invalidate(entriesProvider)
    ..invalidate(currencyTotalsProvider)
    ..invalidate(convertedTotalsProvider)
    // A note written a second ago should be on offer the next time one is
    // typed, not after a restart.
    ..invalidate(recentNotesProvider);
}

/// Full-width search, at the top of the ledger above the rows.
///
/// Raised off the background and generously sized: this is a control an older
/// user has to hit reliably, and a flat grey box on a flat grey page is hard to
/// find at a glance.
/// The search field, with a round magnifier beside it and a round X that
/// arrives when the field is in use.
///
/// Always here, always at full width, and sized like something meant to be
/// tapped rather than squeezed in. It has been through two worse versions: one
/// that collapsed to a circle and unrolled on tap, putting an animation between
/// the user and typing, and one that folded away as the ledger scrolled, which
/// meant the control was missing at the exact moment a long list made it
/// useful. The only thing that moves now is the X, which slides in from the
/// leading edge on focus and nudges the field a little narrower to make room.
class _SearchBar extends StatefulWidget {
  const _SearchBar({required this.controller});

  final TextEditingController controller;

  @override
  State<_SearchBar> createState() => _SearchBarState();
}

class _SearchBarState extends State<_SearchBar>
    with SingleTickerProviderStateMixin {
  /// Comfortably above the 48 minimum. This is a permanent control on the
  /// busiest screen in the app, and it was previously both short and swimming
  /// in padding -- a small target inside a large empty band, which is the worst
  /// of both.
  static const _size = 52.0;
  static const _gap = Insets.sm;

  late final AnimationController _reveal = AnimationController(
    vsync: this,
    duration: Motion.quick,
    reverseDuration: Motion.quick,
  );

  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _focus.addListener(_onFocusChanged);
  }

  @override
  void dispose() {
    _focus
      ..removeListener(_onFocusChanged)
      ..dispose();
    _reveal.dispose();
    super.dispose();
  }

  void _onFocusChanged() {
    if (_focus.hasFocus) {
      _reveal.forward();
    } else if (widget.controller.text.isEmpty) {
      // A query left in the field keeps the X available: it is the way to
      // clear it, and it would be perverse to hide the undo for the thing
      // still on screen.
      _reveal.reverse();
    }
  }

  void _clear() {
    widget.controller.clear();
    _focus.unfocus();
    _reveal.reverse();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Padding(
      // Even above and below, and tight: the field sits between the tab pill
      // and the first row, and generous padding on both sides of it pushed the
      // ledger itself down the screen for no gain.
      padding: const EdgeInsets.symmetric(
        horizontal: Insets.md,
        vertical: Insets.xs,
      ),
      child: SizedBox(
        height: _size,
        child: Row(
          children: [
            // First child is rightmost in an RTL layout.
            _RoundButton(
              icon: Icons.search,
              tooltip: 'بحث',
              background: theme.colorScheme.surfaceContainerLow,
              foreground: theme.colorScheme.primary,
              onTap: _focus.requestFocus,
            ),
            const SizedBox(width: _gap),
            // Takes whatever the X is not using, so the field narrows by
            // exactly the width the X grows into.
            Expanded(
              child: Material(
                color: theme.colorScheme.surfaceContainerLow,
                // The app's own top radius rather than a stadium, so the field
                // is the same shape as the cards under it.
                borderRadius: BorderRadius.circular(Corners.xl),
                clipBehavior: Clip.antiAlias,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: Insets.md),
                  child: Center(
                    child: TextField(
                      controller: widget.controller,
                      focusNode: _focus,
                      textInputAction: TextInputAction.search,
                      style: theme.textTheme.titleMedium,
                      decoration: InputDecoration(
                        hintText: 'ابحث عن حساب',
                        hintStyle: theme.textTheme.titleMedium?.copyWith(
                          color: theme.colorScheme.outline,
                        ),
                        filled: false,
                        isCollapsed: true,
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            // Grows from nothing on the leading edge. The size change is what
            // pushes the field narrower; the slide and fade are what make it
            // read as arriving rather than appearing.
            SizeTransition(
              sizeFactor: CurvedAnimation(
                parent: _reveal,
                curve: Motion.emphasized,
                reverseCurve: Motion.exitCurve,
              ),
              axis: Axis.horizontal,
              alignment: Alignment.centerLeft,
              child: FadeTransition(
                opacity: _reveal,
                child: SlideTransition(
                  position:
                      Tween(
                        begin: const Offset(-0.6, 0),
                        end: Offset.zero,
                      ).animate(
                        CurvedAnimation(
                          parent: _reveal,
                          curve: Motion.emphasized,
                        ),
                      ),
                  child: Row(
                    children: [
                      const SizedBox(width: _gap),
                      _RoundButton(
                        icon: Icons.close,
                        tooltip: 'مسح البحث',
                        // The same surface as the field and the magnifier
                        // beside it. On the darker container it read as a
                        // third kind of control rather than as the pair's
                        // other end.
                        background: theme.colorScheme.surfaceContainerLow,
                        foreground: theme.colorScheme.onSurfaceVariant,
                        onTap: _clear,
                      ),
                    ],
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

/// One of the two round controls flanking the search field.
class _RoundButton extends StatelessWidget {
  const _RoundButton({
    required this.icon,
    required this.tooltip,
    required this.background,
    required this.foreground,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final Color background;
  final Color foreground;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: background,
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: SizedBox(
          width: _SearchBarState._size,
          height: _SearchBarState._size,
          child: InkWell(
            onTap: onTap,
            child: Icon(icon, size: Sizes.icon, color: foreground),
          ),
        ),
      ),
    );
  }
}

/// Shown when a currency page has nothing on it yet.
class _EmptyTab extends StatelessWidget {
  const _EmptyTab({required this.tab});

  final LedgerTab tab;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              tab == LedgerTab.lira
                  ? Icons.account_balance_wallet_outlined
                  : Icons.attach_money,
              size: 48,
              color: theme.colorScheme.outline,
            ),
            const SizedBox(height: 12),
            Text(
              tab == LedgerTab.lira
                  ? 'لا توجد حسابات بالليرة'
                  : 'لا توجد حسابات بالدولار',
              style: theme.textTheme.titleSmall,
            ),
            const SizedBox(height: 6),
            Text(
              'تظهر الحسابات هنا عند تسجيل حركة بهذه العملة.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}

class _NoResults extends StatelessWidget {
  const _NoResults({required this.query});

  final String query;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.search_off, size: 48, color: theme.colorScheme.outline),
            const SizedBox(height: 12),
            Text(
              'لا يوجد حساب باسم "${query.trim()}"',
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}

class _PeopleList extends ConsumerWidget {
  const _PeopleList({required this.people, required this.tab});

  final List<PersonSummary> people;
  final LedgerTab tab;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Follows the panel: a closed sheet is a handle, and reserving room for the
    // open one would leave a band of empty page under the last account.
    final bottomInset =
        MediaQuery.of(context).size.height * TotalsSheet.reservedFraction(ref);
    final currencies =
        ref.watch(currenciesProvider).valueOrNull ?? const <Currency>[];
    final conversion = Conversion(
      usdRatePivot: ref.watch(usdRateProvider).valueOrNull,
    );

    if (currencies.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }

    // Combined figures on this page are expressed in the page's own currency,
    // not the global display currency: showing a lira page totalled in dollars
    // would defeat the point of splitting them. On the lira page the user can
    // flip between new and old lira.
    final displayId = tab == LedgerTab.lira
        ? ref.watch(liraDisplayProvider)
        : tab.primaryCurrencyId;
    final display = currencies.firstWhere(
      (c) => c.id == displayId,
      orElse: () => currencies.first,
    );

    return ListView.builder(
      // No top padding: the search field already carries its own gap, and a
      // second one under it made the space below the field visibly larger than
      // the space above it.
      padding: EdgeInsets.only(bottom: bottomInset + 24),
      itemCount: people.length,
      // No entrance animation on the rows. They used to fade and lift into
      // place one after another, which was fine on a cold start and wrong
      // everywhere else: turning a page rebuilds this list, so every turn ended
      // with the new page's rows sliding around after the paper had already
      // settled. A page that has been turned is a page that is *there*.
      itemBuilder: (context, i) => PersonRow(
        summary: people[i],
        displayCurrency: display,
        conversion: conversion,
        // An account is a page of the دفتر, so opening one turns a page
        // rather than sliding a card in — the same curl the ledger uses
        // between its own two pages, and reversed on the way back. The rest of
        // the app keeps the flat shared-axis transition the theme installs.
        onOpen: () => Navigator.push(
          context,
          PageCurlRoute(
            // Carries the page's currency family through, so the account
            // opens showing the same half of the ledger the user was in.
            builder: (_) =>
                PersonScreen(personId: people[i].person.id, tab: tab),
          ),
        ),
        // Records a movement without leaving the ledger.
        onDelete: () => _deletePerson(context, ref, people[i], tab),
        onShare: () => shareAccount(context, ref, people[i]),
        onCloseAccount: () => _closeAccount(context, ref, people[i], tab),
        onRedenominate: () => _redenominate(context, ref, people[i]),
        onRestore: () => _redenominate(context, ref, people[i], restore: true),
        onPin: () async {
          await ref
              .read(ledgerRepositoryProvider)
              .setPinned(people[i].person.id, !people[i].isPinned);
          refreshLedger(ref);
        },
        onQuickAdd: () async {
          final saved = await Navigator.push<bool>(
            context,
            MaterialPageRoute(
              // Opens in this page's currency, so the dollar page adds
              // dollars and the lira page adds the denomination on show.
              builder: (_) =>
                  NewAccountScreen(addTo: people[i], currencyId: display.id),
            ),
          );
          if ((saved ?? false) && context.mounted) refreshLedger(ref);
        },
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({super.key});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            // A first-run screen is the one moment the app has nothing to say
            // about the ledger, so it says who it is instead.
            const LedgerMark(size: 96),
            const SizedBox(height: 20),
            Text('الدفتر فارغ', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 8),
            const Text(
              'أضف أول حساب لتبدأ تسجيل الديون',
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}
