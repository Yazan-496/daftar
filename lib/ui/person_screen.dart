import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' show DateFormat;

import '../core/conversion.dart';
import '../core/money.dart';
import '../core/result.dart';
import '../data/entry_images.dart';
import '../data/ledger_repository.dart';
import '../data/models.dart';
import 'entry_editor.dart';
import 'new_account_screen.dart';
import 'person_editor.dart';
import 'widgets/balance_text.dart';
import 'theme/app_theme.dart';
import 'theme/ledger_colors.dart';
import 'theme/motion.dart';
import 'theme/tokens.dart';
import 'widgets/color_picker.dart';
import 'widgets/confirm_delete.dart';
import 'widgets/image_viewer.dart';
import 'widgets/person_avatar.dart';
import 'widgets/share_account.dart';

/// One account: who they are, what they owe, and every movement.
///
/// Scoped to the currency family the ledger was showing when it was opened, so
/// a shopkeeper who tapped an account from the lira page sees lira only. The
/// dollar side is one tab away and is not mixed in here.
///
/// The total at the top is the account as it stands. Tapping any row rewinds it
/// to the moment that row was written — the balance then, not a running column
/// down the side. That keeps the answer in one place, and it answers the
/// question this screen is actually opened for: "what did he owe me before
/// that payment?"
///
/// Still not a statement (كشف حساب): no per-row running balance and no export
/// (FR-009b). This list exists so a mistake can be corrected.
class PersonScreen extends ConsumerStatefulWidget {
  const PersonScreen({
    super.key,
    required this.personId,
    this.tab = LedgerTab.lira,
  });

  final String personId;
  final LedgerTab tab;

  @override
  ConsumerState<PersonScreen> createState() => _PersonScreenState();
}

class _PersonScreenState extends ConsumerState<PersonScreen> {
  /// The row the total is being read at, or null for "as it stands now".
  ///
  /// Held as an id rather than an index because the list is rebuilt on every
  /// write: an index would quietly come to mean a different row after a delete.
  String? _selectedId;

  /// The row currently peeling off the page on its way to the other currency.
  ///
  /// The move is written when the animation finishes, not when it starts: the
  /// list rebuilds the moment the entry changes currency, and a row that has
  /// already been removed cannot be animated out.
  String? _peelingId;

  /// Rows ticked for deleting together. Empty means the page is in its ordinary
  /// state — there is no separate flag, so unticking the last row is the same
  /// act as leaving selection, and cannot disagree with it.
  final _chosen = <String>{};

  void _toggle(String entryId) => setState(() {
    if (!_chosen.remove(entryId)) _chosen.add(entryId);
  });

  /// Deletes every ticked row as one batch, so one undo puts them all back.
  Future<void> _deleteChosen() async {
    final ids = _chosen.toList();
    if (ids.isEmpty) return;

    final confirmed = await confirmDelete(
      context,
      title: 'حذف السجلات',
      message: entriesDeletionMessage(ids.length),
    );
    if (!confirmed || !mounted) return;

    final token = await ref.read(ledgerRepositoryProvider).deleteEntries(ids);
    if (!mounted) return;

    if (token == null) {
      // Everything selected turned out to be undeletable between ticking and
      // confirming — the account was closed in another tab, in practice.
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(
          const SnackBar(content: Text('لا يمكن حذف هذه السجلات')),
        );
      return;
    }

    setState(() {
      // The total may have been read at one of the rows that just went.
      if (_selectedId != null && _chosen.contains(_selectedId)) {
        _selectedId = null;
      }
      _chosen.clear();
    });
    _refresh();

    if (!mounted) return;
    showUndoBar(
      context,
      message: 'تم حذف السجلات',
      onUndo: () async {
        await ref.read(ledgerRepositoryProvider).undoDelete(token);
        _refresh();
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final people = ref.watch(peopleProvider);
    final entries = ref.watch(entriesProvider(widget.personId));
    final currencies =
        ref.watch(currenciesProvider).valueOrNull ?? const <Currency>[];
    final conversion = Conversion(
      usdRatePivot: ref.watch(usdRateProvider).valueOrNull,
    );

    final summary = people.valueOrNull
        ?.where((s) => s.person.id == widget.personId)
        .firstOrNull;

    final allEntries = entries.valueOrNull ?? const <Entry>[];

    // Only this page's currencies, everywhere on the screen.
    final ids = widget.tab.currencyIds;
    final visibleEntries = allEntries
        .where((e) => ids.contains(e.currencyId))
        .toList();

    // Where *this page* was last ruled off, and whether that line still stands.
    // Read from the visible rows alone: closing the dollar side of an account
    // says nothing about its lira, and a closure drawn on the other page must
    // not freeze anything here. A movement recorded after the line reopens this
    // half and leaves the line where it was. See [Entry.isSettledBy].
    final closings = visibleEntries.where((e) => e.isClosing);
    final closedAt = closings.isEmpty
        ? null
        : closings
              .map((e) => e.createdAt)
              .reduce((a, b) => a.isAfter(b) ? a : b);
    final isClosed =
        closedAt != null &&
        !visibleEntries.any(
          (e) => !e.isClosing && e.createdAt.isAfter(closedAt),
        );

    final byId = {for (final c in currencies) c.id: c};
    // The lira page can be read in either denomination; the toggle in the app
    // bar flips it, and every figure here follows.
    final pageCurrencyId = widget.tab == LedgerTab.lira
        ? ref.watch(liraDisplayProvider)
        : widget.tab.primaryCurrencyId;
    final pageCurrency =
        byId[pageCurrencyId] ?? (currencies.isEmpty ? null : currencies.first);

    // The newest row is selected to begin with, because it is the one the total
    // already describes — the page opens with its answer and the row that
    // answers it marked, rather than with a selection the user has to make
    // before anything is joined up.
    //
    // It carries no date, though. The top of the list *is* now, and "الإجمالي
    // حتى" today's date reads as though the figure might already be stale. The
    // date appears only once the total has been rewound to an older row, and
    // coming back to the newest one puts the page back as it opened.
    final found = visibleEntries.indexWhere((e) => e.id == _selectedId);
    final selectedIndex = found < 0 ? 0 : found;
    final asOf = selectedIndex == 0 || visibleEntries.isEmpty
        ? null
        : visibleEntries[selectedIndex];
    final balances = _balancesAsOf(
      visibleEntries,
      // A closure is one act even when it writes a row per currency. Reading it
      // at the row's own position would count one of those rows and not the
      // other, and show a half-closed account that never existed.
      from: (asOf?.isClosing ?? false) ? 0 : selectedIndex,
      currencies: currencies.where((c) => ids.contains(c.id)),
    );

    // Rows behind the line are settled and cannot be deleted, so they cannot be
    // ticked either. Rows after it can.
    final selectable = visibleEntries
        .where((e) => !e.isSettledBy(closedAt))
        .toList();
    // A ticked row can vanish under the selection: an undo elsewhere, a move,
    // the list reloading. Ids that no longer name a row on this page are
    // dropped rather than left to be counted in "٣ محدد".
    _chosen.retainWhere((id) => selectable.any((e) => e.id == id));
    final allChosen =
        selectable.isNotEmpty && _chosen.length == selectable.length;

    return Scaffold(
      appBar: _chosen.isNotEmpty
          ? AppBar(
              centerTitle: false,
              leading: IconButton(
                icon: const Icon(Icons.close),
                tooltip: 'إنهاء التحديد',
                onPressed: () => setState(_chosen.clear),
              ),
              title: Text('${_chosen.length} محدد'),
              actions: [
                TextButton(
                  onPressed: () => setState(() {
                    if (allChosen) {
                      _chosen.clear();
                    } else {
                      _chosen
                        ..clear()
                        ..addAll(selectable.map((e) => e.id));
                    }
                  }),
                  child: Text(allChosen ? 'إلغاء التحديد' : 'تحديد الكل'),
                ),
                // Editing and moving belong to one row, so they are offered only
                // when exactly one is ticked — the same sheet the long press
                // used to open, not a second copy of it.
                if (_chosen.length == 1)
                  IconButton(
                    icon: const Icon(Icons.more_horiz),
                    tooltip: 'خيارات السجل',
                    onPressed: () {
                      final entry = selectable.firstWhere(
                        (e) => e.id == _chosen.first,
                      );
                      _EntryRow.showEntryMenu(
                        context,
                        entry: entry,
                        currency: byId[entry.currencyId],
                        currencies: currencies,
                        movedFrom: byId[entry.movedFromCurrencyId],
                        settled: entry.isSettledBy(closedAt),
                        onEdit: () {
                          setState(_chosen.clear);
                          _editEntry(entry);
                        },
                        onDelete: () {
                          setState(_chosen.clear);
                          _deleteEntry(entry, byId);
                        },
                        onMove: (target) {
                          setState(_chosen.clear);
                          _moveEntry(entry, target, byId);
                        },
                      );
                    },
                  ),
                IconButton(
                  icon: const Icon(Icons.delete_outline),
                  tooltip: 'حذف المحدد',
                  onPressed: _deleteChosen,
                ),
              ],
            )
          : AppBar(
              centerTitle: true,
              // The name is already the headline of the page below; repeating it here
              // said the same thing twice.
              title: const Text('حساب خاص'),
              actions: [
                if (summary != null) ...[
                  // The same glyph as the ledger rows, so adding a movement looks
                  // the same wherever it is done.
                  //
                  // Offered on closed accounts too. Recording a movement is how
                  // an account is reopened, and hiding the one control that does
                  // it left a closed account looking like a dead end.
                  IconButton(
                    icon: const Icon(Icons.add_circle_outline, size: 26),
                    tooltip: 'سجل جديد',
                    // The same form the plus button on the ledger opens. Adding a
                    // movement was two different screens depending on where you
                    // started from, which meant learning the app twice.
                    onPressed: () async {
                      final saved = await Navigator.push<bool>(
                        context,
                        MaterialPageRoute(
                          builder: (_) => NewAccountScreen(
                            addTo: summary,
                            currencyId: pageCurrency?.id,
                          ),
                        ),
                      );
                      if ((saved ?? false) && context.mounted) _refresh();
                    },
                  ),
                  PopupMenuButton<String>(
                    onSelected: (value) async {
                      if (value == 'edit') {
                        final saved = await showPersonEditor(
                          context,
                          existing: summary.person,
                        );
                        if ((saved ?? false) && mounted) _refresh();
                      } else if (value == 'share') {
                        await shareAccount(context, ref, summary);
                      } else if (value == 'redenominate') {
                        await _redenominate(restore: false);
                      } else if (value == 'restore') {
                        await _redenominate(restore: true);
                      } else if (value == 'close') {
                        await _closeAccount(summary);
                      } else if (value == 'delete') {
                        await _deletePerson(summary);
                      }
                    },
                    itemBuilder: (context) => [
                      const PopupMenuItem(
                        value: 'edit',
                        child: Text('تعديل الحساب'),
                      ),
                      const PopupMenuItem(
                        value: 'share',
                        child: Text('مشاركة عبر واتساب'),
                      ),
                      // Only offered where there is something to do: an account with
                      // no old lira on it, or nothing that came from old lira, gets
                      // an item that would report "0 rows changed".
                      if (!isClosed && _oldLiraCount(allEntries) > 0)
                        const PopupMenuItem(
                          value: 'redenominate',
                          child: Text('تحويل القديمة إلى جديدة'),
                        ),
                      if (!isClosed && _redenominatedCount(allEntries) > 0)
                        const PopupMenuItem(
                          value: 'restore',
                          child: Text('إرجاع إلى الليرة القديمة'),
                        ),
                      // Offered once. A closed account stays closed, so afterwards
                      // the item is shown spent rather than removed — an option that
                      // vanishes leaves the user wondering whether they imagined it.
                      PopupMenuItem(
                        value: 'close',
                        enabled: !isClosed,
                        child: Text(isClosed ? 'الحساب مغلق' : 'إغلاق الحساب'),
                      ),
                      const PopupMenuItem(
                        value: 'delete',
                        child: Text('حذف الحساب'),
                      ),
                    ],
                  ),
                ],
              ],
            ),
      body: people.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('خطأ: $e')),
        data: (_) {
          if (summary == null) {
            return const Center(child: Text('لم يعد هذا الحساب موجوداً'));
          }
          // Tapping a row still rewinds the total on a closed account — reading
          // it back is exactly what a settled account is for. Only writing is
          // shut off, and the editor is one of the ways in.
          return Column(
            children: [
              _Header(
                summary: summary,
                balances: balances,
                pageCurrency: pageCurrency,
                conversion: conversion,
                tab: widget.tab,
                asOf: asOf,
                isClosed: isClosed,
                onPickColour: () => _pickColour(summary.person),
                hasEntries: visibleEntries.isNotEmpty,
                // Only worth offering once the total has actually been rewound.
                onShowAll: asOf == null ? null : () => _select(null),
              ),
              const Divider(height: 1),
              if (visibleEntries.isNotEmpty) const _ColumnHeadings(),
              Expanded(
                child: visibleEntries.isEmpty
                    ? _EmptyEntries(tab: widget.tab)
                    : ListView.separated(
                        itemCount: visibleEntries.length,
                        // The rows carry the gap themselves, in halves.
                        separatorBuilder: (_, _) => const SizedBox.shrink(),
                        itemBuilder: (context, i) {
                          final entry = visibleEntries[i];
                          return _EntryRow(
                            entry: entry,
                            currency: byId[entry.currencyId],
                            settled: entry.isSettledBy(closedAt),
                            movedFrom: byId[entry.movedFromCurrencyId],
                            // Index rather than id, so the newest row reads as
                            // selected on arrival without anything having been
                            // tapped.
                            selected: i == selectedIndex,
                            peeling: entry.id == _peelingId,
                            onPeeled: _commitMove,
                            // While rows are being picked out, a tap ticks
                            // rather than rewinds — one gesture, one meaning.
                            selecting: _chosen.isNotEmpty,
                            chosen: _chosen.contains(entry.id),
                            selectable: !entry.isSettledBy(closedAt),
                            onToggle: () => _toggle(entry.id),
                            // Tapping the selected row lets it go, which lands
                            // back on the newest one — the state the page
                            // opened in.
                            onTap: () =>
                                _select(i == selectedIndex ? null : entry.id),
                            onEdit: () => _editEntry(entry),
                            onDelete: () => _deleteEntry(entry, byId),
                            onMove: (target) => _moveEntry(entry, target, byId),
                            currencies: currencies,
                          );
                        },
                      ),
              ),
            ],
          );
        },
      ),
    );
  }

  /// Balances as they stood when [from] was written.
  ///
  /// The list runs newest first, so everything from that position onward is the
  /// account's history up to and including that row. Currencies that come out
  /// at zero are dropped rather than shown as a row of noughts (FR-005).
  List<PersonBalance> _balancesAsOf(
    List<Entry> entries, {
    required int from,
    required Iterable<Currency> currencies,
  }) {
    final totals = <String, int>{};
    for (var i = from; i < entries.length; i++) {
      final entry = entries[i];
      totals.update(
        entry.currencyId,
        (running) => running + entry.signedMinor,
        ifAbsent: () => entry.signedMinor,
      );
    }
    return [
      // Driven by the currency order, not the map's, so the breakdown does not
      // reshuffle itself as rows are selected.
      for (final currency in currencies)
        if ((totals[currency.id] ?? 0) != 0)
          PersonBalance(currency: currency, signedMinor: totals[currency.id]!),
    ];
  }

  void _select(String? entryId) => setState(() => _selectedId = entryId);

  /// Rows still recorded in old lira.
  static int _oldLiraCount(List<Entry> entries) => entries
      .where((e) => e.currencyId == CurrencyIds.oldLira && !e.isClosing)
      .length;

  /// Rows this app moved out of old lira, and could put back.
  static int _redenominatedCount(List<Entry> entries) =>
      entries.where((e) => e.movedFromCurrencyId == CurrencyIds.oldLira).length;

  /// Redenominates the whole account, or puts it back.
  ///
  /// Confirmed, because it rewrites every old-lira figure on the account at
  /// once — but not warned about, because nothing is lost: each row keeps what
  /// it was recorded as, and كل شيء يعود بضغطة.
  Future<void> _redenominate({required bool restore}) async {
    final repo = ref.read(ledgerRepositoryProvider);
    final counts = await repo.redenominationCounts(widget.personId);
    final affected = restore ? counts.restorable : counts.convertible;
    if (!mounted || affected == 0) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(
          restore ? 'إرجاع إلى الليرة القديمة' : 'تحويل القديمة إلى جديدة',
        ),
        content: Text(
          restore
              ? 'سيعود $affected سجلاً إلى مبالغه الأصلية بالليرة القديمة.'
              : 'سيتحوّل $affected سجلاً من الليرة القديمة إلى الجديدة '
                    '(كل 100 ل.س ق = 1 ل.س ج). لا سعر صرف هنا، والتحويل قابل '
                    'للإرجاع في أي وقت.',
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
    if (!(confirmed ?? false) || !mounted) return;

    final changed = restore
        ? await repo.restoreRedenominated(widget.personId)
        : await repo.redenominateToNewLira(widget.personId);
    _refresh();

    if (!mounted) return;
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

  /// Opens the colour picker on the account's own disc.
  ///
  /// The disc is the control. There is no menu item for it, because the thing
  /// being changed is right there and tapping what you want to change is how
  /// anyone would try it first.
  Future<void> _pickColour(Person person) async {
    final choice = await showAccountColorPicker(
      context,
      name: person.name,
      current: person.colorValue,
    );
    if (!choice.changed) return;
    await ref
        .read(ledgerRepositoryProvider)
        .setPersonColor(person.id, choice.value);
    _refresh();
  }

  void _refresh() {
    ref
      ..invalidate(peopleProvider)
      ..invalidate(currencyTotalsProvider)
      ..invalidate(convertedTotalsProvider)
      ..invalidate(entriesProvider(widget.personId))
      // A note written a second ago should be on offer the next time one is
      // typed, not after a restart.
      ..invalidate(recentNotesProvider);
  }

  Future<void> _editEntry(Entry entry) async {
    final saved = await showEntryEditor(
      context,
      personId: widget.personId,
      existing: entry,
    );
    if ((saved ?? false) && mounted) _refresh();
  }

  Future<void> _deleteEntry(
    Entry entry,
    Map<String, Currency> currencies,
  ) async {
    final currency = currencies[entry.currencyId];
    final amount = currency == null
        ? '${entry.amountMinor}'
        : Money.format(
            entry.amountMinor,
            decimalPlaces: currency.decimalPlaces,
            code: currency.code,
          );

    final confirmed = await confirmDelete(
      context,
      title: 'حذف السجل',
      message:
          'سيتم حذف سجل بمبلغ $amount (${entry.direction.label})'
          '${entry.note == null ? '' : ' — ${entry.note}'}.',
    );
    if (!confirmed || !mounted) return;

    final repo = ref.read(ledgerRepositoryProvider);
    final token = await repo.deleteEntry(entry.id);
    if (!mounted) return;
    // Refused: the account was ruled off between this menu opening and the
    // confirmation being answered, or the row is the closure itself.
    if (token == null) {
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(
          SnackBar(content: Text(ValidationError.accountClosed.message)),
        );
      return;
    }

    // The total was being read at a row that no longer exists.
    if (_selectedId == entry.id) _selectedId = null;
    _refresh();

    if (!mounted) return;
    showUndoBar(
      context,
      message: 'تم حذف السجل',
      onUndo: () async {
        await repo.undoDelete(token);
        _refresh();
      },
    );
  }

  /// Refiles one entry under another currency, converting it by value.
  ///
  /// Shown before it happens, always. A move applies the dollar rate, and the
  /// constitution's line is that a rate is never applied silently — so the
  /// dialog names the figure it will write and the rate it used, and the user
  /// agrees to that figure rather than discovering it afterwards.
  Future<void> _moveEntry(
    Entry entry,
    Currency target,
    Map<String, Currency> currencies,
  ) async {
    final repo = ref.read(ledgerRepositoryProvider);
    final source = currencies[entry.currencyId];
    if (source == null) return;

    final preview = await repo.previewMove(entry, source, target);
    if (!mounted) return;

    final previewError = preview.errorOrNull;
    if (previewError != null) {
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(SnackBar(content: Text(previewError.message)));
      return;
    }

    final restoring = entry.movedFromCurrencyId == target.id;
    final confirmed = await _confirmMove(
      from: source,
      to: target,
      fromMinor: entry.amountMinor,
      toMinor: preview.valueOrNull!,
      restoring: restoring,
    );
    if (!(confirmed ?? false) || !mounted) return;

    // Lifts the row off the page first. The write happens in _commitMove when
    // the sheet has gone -- a row removed from the list cannot be animated out
    // of it, and a movement that simply vanished would look deleted rather
    // than moved.
    setState(() {
      _pendingMove = (entryId: entry.id, target: target);
      _peelingId = entry.id;
    });
  }

  /// The move waiting on the peel to finish.
  ({String entryId, Currency target})? _pendingMove;

  /// Writes the move the moment the row has left the page.
  Future<void> _commitMove() async {
    final pending = _pendingMove;
    if (pending == null) return;
    _pendingMove = null;

    final target = pending.target;
    final result = await ref
        .read(ledgerRepositoryProvider)
        .moveEntryToCurrency(pending.entryId, target.id);
    if (mounted) setState(() => _peelingId = null);
    _refresh();
    if (!mounted) return;

    final error = result.errorOrNull;
    if (error != null) {
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(SnackBar(content: Text(error.message)));
      return;
    }

    // The row has just left this page, so the confirmation carries the way to
    // follow it. Without this the entry appears to have been deleted.
    final destination = target.id == CurrencyIds.usd
        ? LedgerTab.dollar
        : LedgerTab.lira;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
        SnackBar(
          content: Text('تم نقل السجل إلى ${target.name}'),
          action: SnackBarAction(
            label: 'عرض',
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) =>
                    PersonScreen(personId: widget.personId, tab: destination),
              ),
            ),
          ),
        ),
      );
  }

  /// Names both figures and the rate between them, before anything is written.
  Future<bool?> _confirmMove({
    required Currency from,
    required Currency to,
    required int fromMinor,
    required int toMinor,
    required bool restoring,
  }) {
    final conversion = Conversion(
      usdRatePivot: ref.read(usdRateProvider).valueOrNull,
    );
    final before = Money.format(
      fromMinor,
      decimalPlaces: from.decimalPlaces,
      code: from.code,
    );
    final after = Money.format(
      toMinor,
      decimalPlaces: to.decimalPlaces,
      code: to.code,
    );

    return showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(restoring ? 'إرجاع إلى ${to.name}' : 'نقل إلى ${to.name}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('$before  ←  $after'),
            const SizedBox(height: Insets.sm),
            Text(
              restoring
                  // Nothing is recalculated on the way home; the figure that
                  // was recorded is put back as it was.
                  ? 'يعود السجل بمبلغه الأصلي كما سُجّل.'
                  : conversion.rateLabel(to),
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: Text(restoring ? 'إرجاع' : 'نقل'),
          ),
        ],
      ),
    );
  }

  Future<void> _closeAccount(PersonSummary summary) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text('إغلاق حساب ${widget.tab.label}'),
        // Says which half is being settled and which is not. Closing used to
        // take the whole account, and a confirmation that says "كل عملة" on a
        // page showing one of them is how that went unnoticed.
        content: Text(
          'سيُضاف سجل تسوية يجعل رصيد ${summary.person.name} '
          'بـ${widget.tab.label} صفراً. حساب ${widget.tab.other.label} '
          'لا يتغيّر.\n\n'
          'لا يُحذف أي سجل، ولا تُعدَّل السجلات السابقة بعد الإغلاق. '
          'إضافة سجل جديد تعيد فتح هذا الحساب.',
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
    if (!(confirmed ?? false) || !mounted) return;

    await ref
        .read(ledgerRepositoryProvider)
        .closeAccount(widget.personId, currencyIds: widget.tab.currencyIds);
    _refresh();

    if (!mounted) return;
    // No undo action. The dialog was the last point at which this could be
    // stopped, and offering a way back here would contradict what it said.
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(const SnackBar(content: Text('تم إغلاق الحساب')));
  }

  Future<void> _deletePerson(PersonSummary summary) async {
    final repo = ref.read(ledgerRepositoryProvider);
    final count = await repo.countEntriesFor(summary.person.id);

    if (!mounted) return;
    final confirmed = await confirmDelete(
      context,
      title: 'حذف الحساب',
      message: personDeletionMessage(summary.person.name, count),
    );
    if (!confirmed || !mounted) return;

    final token = await repo.deletePerson(summary.person.id);
    _refresh();

    if (!mounted) return;
    Navigator.pop(context);
    showUndoBar(
      context,
      message: 'تم حذف الحساب',
      onUndo: () async {
        await repo.undoDelete(token);
        _refresh();
      },
    );
  }
}

/// Avatar, name, contact details, and this page's total.
class _Header extends StatelessWidget {
  const _Header({
    required this.summary,
    required this.balances,
    required this.pageCurrency,
    required this.conversion,
    required this.tab,
    required this.hasEntries,
    required this.isClosed,
    required this.onPickColour,
    this.asOf,
    this.onShowAll,
  });

  final PersonSummary summary;
  final List<PersonBalance> balances;
  final Currency? pageCurrency;
  final Conversion conversion;
  final LedgerTab tab;

  /// Whether this page has any movements at all, which is the difference
  /// between "settled" and "nothing has ever happened here".
  final bool hasEntries;

  /// Whether the account has been ruled off.
  final bool isClosed;

  /// Opens the colour picker. The disc itself is the control.
  final VoidCallback onPickColour;

  /// The row the figures are being read at, or null for the account as it
  /// stands.
  final Entry? asOf;

  /// Returns the total to the present. Null when it is already there.
  final VoidCallback? onShowAll;

  /// Everything on this page combined into its own currency, or null when a
  /// rate is missing — in which case only the individual balances are shown
  /// rather than a total that quietly omits money.
  int? get _combined {
    final currency = pageCurrency;
    if (currency == null) return null;
    var total = 0;
    for (final balance in balances) {
      final converted = conversion.convert(
        balance.signedMinor,
        from: balance.currency,
        to: currency,
      );
      if (converted == null) return null;
      total += converted;
    }
    return total;
  }

  /// The card's own label, carrying the date when the total has been rewound.
  ///
  /// Said in the label rather than on a badge of its own: "الإجمالي حتى
  /// 2026/08/01" is one phrase and reads as one, where a chip above the card
  /// was a second thing to notice before the figure underneath made sense.
  String _label(String base) {
    final entry = asOf;
    if (entry == null) return base;
    final date = DateFormat('yyyy/MM/dd').format(entry.occurredOn);
    return entry.isClosing ? '$base — مغلق في $date' : '$base حتى $date';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final person = summary.person;
    final combined = _combined;
    final currency = pageCurrency;
    final rewound = asOf;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
      child: Column(
        children: [
          Row(
            children: [
              // Tap it to recolour the account. A small pencil sits on the rim
              // so the disc reads as something that can be changed rather than
              // as decoration.
              Semantics(
                button: true,
                label: 'لون الحساب',
                child: InkWell(
                  onTap: onPickColour,
                  customBorder: const CircleBorder(),
                  child: Stack(
                    alignment: AlignmentDirectional.bottomStart,
                    children: [
                      PersonAvatar(
                        name: person.name,
                        size: 60,
                        colorValue: person.colorValue,
                      ),
                      Container(
                        padding: const EdgeInsets.all(3),
                        decoration: BoxDecoration(
                          color: theme.colorScheme.surface,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: theme.colorScheme.outlineVariant,
                            width: Sizes.border,
                          ),
                        ),
                        child: Icon(
                          Icons.palette_outlined,
                          size: 12,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      person.name,
                      style: theme.textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    if (person.phone != null)
                      Text(
                        person.phone!,
                        textDirection: TextDirection.ltr,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.outline,
                        ),
                      ),
                    if (person.note != null)
                      Text(
                        person.note!,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.outline,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          // This page's position, in this page's currency.
          if (balances.isEmpty)
            _TotalCard(
              label: _label(tab == LedgerTab.lira ? 'بالليرة' : 'بالدولار'),
              onClear: onShowAll,
              emphasised: rewound?.isClosing ?? false,
              child: Text(
                !hasEntries
                    ? 'لا توجد حركات'
                    : (isClosed || (rewound?.isClosing ?? false)
                          ? 'مغلق — صفر'
                          : 'مسدد'),
                style: theme.textTheme.titleMedium?.copyWith(
                  color: LedgerColors.of(context).settled,
                  fontWeight: FontWeight.bold,
                ),
              ),
            )
          else ...[
            if (combined != null && currency != null)
              _TotalCard(
                label: _label('الإجمالي'),
                onClear: onShowAll,
                emphasised: true,
                child: BalanceText(
                  balance: PersonBalance(
                    currency: currency,
                    signedMinor: combined,
                  ),
                  style: theme.textTheme.headlineMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            // The originals, when the page mixes old and new lira.
            if (balances.length > 1) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  for (final balance in balances)
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 3),
                        child: _TotalCard(
                          label: balance.currency.name,
                          dense: true,
                          child: BalanceText(
                            balance: balance,
                            style: theme.textTheme.titleMedium,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ],
        ],
      ),
    );
  }
}

class _TotalCard extends StatelessWidget {
  const _TotalCard({
    required this.label,
    required this.child,
    this.dense = false,
    this.emphasised = false,
    this.onClear,
  });

  final String label;
  final Widget child;
  final bool dense;

  /// The headline figure gets the tinted treatment; the per-currency
  /// breakdown beneath stays quiet so it does not compete with it.
  final bool emphasised;

  /// Returns the total to the present. Null when it is already there, which is
  /// also when nothing about this card says it is anywhere else.
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(dense ? 12 : 18),
      decoration: BoxDecoration(
        color: emphasised
            ? theme.colorScheme.primaryContainer.withValues(alpha: 0.55)
            : theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: emphasised
              ? theme.colorScheme.primary.withValues(alpha: 0.35)
              : theme.colorScheme.outlineVariant,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Flexible(
                child: Text(
                  label,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
              // Sits with the words it undoes. The date in the label is the
              // only thing saying the figure is historical, so the way back
              // belongs beside it rather than somewhere else on the screen.
              if (onClear != null) ...[
                const SizedBox(width: Insets.xs),
                InkWell(
                  onTap: onClear,
                  borderRadius: Corners.smAll,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.close,
                          size: 13,
                          color: theme.colorScheme.primary,
                        ),
                        const SizedBox(width: 2),
                        Text(
                          'الآن',
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: theme.colorScheme.primary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 6),
          child,
        ],
      ),
    );
  }
}

/// Names the columns the rows below line up in.
///
/// The widths here are the row's widths. Two lists of numbers that are supposed
/// to be the same list is exactly how a table drifts out of alignment, so any
/// change to one has to be made to the other -- see [_EntryRow].
class _ColumnHeadings extends StatelessWidget {
  const _ColumnHeadings();

  /// Shared with [_EntryRow] so a heading always sits over its own column.
  static const dateWidth = 72.0;
  static const amountWidth = 92.0;
  static const currencyWidth = 40.0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = theme.textTheme.labelSmall?.copyWith(
      color: theme.colorScheme.outline,
      fontWeight: FontWeight.w600,
    );

    return Container(
      color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
      // Matches the row: the card's own margin plus its inner padding, so the
      // headings stand over the columns rather than near them.
      padding: const EdgeInsets.symmetric(
        horizontal: Insets.md * 2,
        vertical: 6,
      ),
      child: Row(
        children: [
          SizedBox(
            width: dateWidth,
            child: Text('التاريخ', textAlign: TextAlign.center, style: style),
          ),
          const SizedBox(width: Insets.sm),
          Expanded(
            child: Text('التفاصيل', textAlign: TextAlign.center, style: style),
          ),
          const SizedBox(width: Insets.sm),
          SizedBox(
            width: amountWidth,
            child: Text('المبلغ', textAlign: TextAlign.center, style: style),
          ),
          const SizedBox(width: Insets.sm),
          SizedBox(
            width: currencyWidth,
            child: Text('العملة', textAlign: TextAlign.center, style: style),
          ),
        ],
      ),
    );
  }
}

/// One movement, as three columns in reading order: when it happened, what it
/// was for, then how much.
///
/// Each column has a fixed width except the details, so the same information
/// sits at the same x on every row and the eye runs straight down a column
/// instead of hunting for it. The date and its clock reading are one column
/// rather than a line trailing the note -- they answer one question.
///
/// A tap reads the account back to this row. Editing and deleting live behind a
/// long press: destructive work a thumb's width from the tap that rewinds the
/// total would be the wrong way round, and it is the same gesture the ledger
/// rows use.
class _EntryRow extends StatelessWidget {
  const _EntryRow({
    required this.entry,
    required this.currency,
    required this.currencies,
    required this.selected,
    required this.peeling,
    required this.onPeeled,
    required this.selecting,
    required this.chosen,
    required this.selectable,
    required this.onToggle,
    required this.onTap,
    required this.onEdit,
    required this.onDelete,
    required this.onMove,
    required this.settled,
    this.movedFrom,
  });

  final Entry entry;
  final Currency? currency;

  /// Every currency, so the menu can name the one this row would move to.
  final List<Currency> currencies;

  /// Where this row came from, when it has been moved.
  final Currency? movedFrom;

  final bool selected;

  /// True while this row is lifting off the page on its way to the other
  /// currency.
  final bool peeling;

  /// Called once the sheet has gone, which is when the move is written.
  final VoidCallback onPeeled;

  /// True while the page is picking rows out for deleting together. Changes
  /// what a tap means, so it is passed in rather than inferred here.
  final bool selecting;

  /// Whether this row is one of the ticked ones.
  final bool chosen;

  /// False for rows that could never be deleted — the closing row, and every
  /// row of a settled account. They take no tick and start no selection.
  final bool selectable;

  final VoidCallback onToggle;

  final VoidCallback onTap;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final ValueChanged<Currency> onMove;

  /// Whether this row sits behind a closure and is therefore frozen.
  ///
  /// Per row, not per account: closing draws a line, and only what is behind
  /// the line is settled. See [Entry.isSettledBy].
  final bool settled;

  String get _amount => _amountOf(entry, currency);

  /// Opens this row's menu, with everything it needs taken from the row.
  Future<void> _openMenu(BuildContext context) => showEntryMenu(
    context,
    entry: entry,
    currency: currency,
    currencies: currencies,
    movedFrom: movedFrom,
    settled: settled,
    onEdit: onEdit,
    onDelete: onDelete,
    onMove: onMove,
  );

  /// One entry's amount, formatted in its own currency.
  static String _amountOf(Entry entry, Currency? currency) => currency == null
      ? '${entry.amountMinor}'
      : Money.format(entry.amountMinor, decimalPlaces: currency.decimalPlaces);

  /// Where a row would go if moved: the dollar for anything in lira, and the
  /// new lira for anything in dollars.
  ///
  /// One target, not a list. Old and new lira are one family as far as this is
  /// concerned — an amount filed under the wrong denomination is corrected by
  /// editing it, not by "moving" it.
  static Currency? _moveTargetFor(Entry entry, List<Currency> currencies) {
    final id = entry.currencyId == CurrencyIds.usd
        ? CurrencyIds.newLira
        : CurrencyIds.usd;
    return currencies.where((c) => c.id == id).firstOrNull;
  }

  /// Edit, move and delete for one entry.
  ///
  /// Spelled out in words rather than icons: this is the only route to deleting
  /// a movement, and it is worth being unambiguous about which of these the
  /// thumb is about to land on.
  ///
  /// Static, and taking everything it needs, because the selection bar offers
  /// the same menu when exactly one row is ticked — and a second copy of it
  /// would be a second place for "الحساب مغلق" to stop being true.
  static Future<void> showEntryMenu(
    BuildContext context, {
    required Entry entry,
    required Currency? currency,
    required List<Currency> currencies,
    required Currency? movedFrom,
    required bool settled,
    required VoidCallback onEdit,
    required VoidCallback onDelete,
    required ValueChanged<Currency> onMove,
  }) async {
    final note = entry.note?.trim() ?? '';
    final target = _moveTargetFor(entry, currencies);
    final origin = movedFrom;
    final amount = _amountOf(entry, currency);

    await showModalBottomSheet<void>(
      context: context,
      builder: (sheet) {
        final theme = Theme.of(sheet);
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Says which entry is about to be acted on. A long press that
              // landed one row off is otherwise impossible to notice.
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  Insets.lg,
                  Insets.md,
                  Insets.lg,
                  Insets.sm,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      entry.isClosing
                          ? 'سجل إغلاق الحساب'
                          : '$amount ${currency?.code ?? ''}'
                                '  ·  ${entry.direction.label}',
                      style: theme.textTheme.titleMedium,
                    ),
                    if (note.isNotEmpty)
                      Text(
                        note,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.outline,
                        ),
                      ),
                  ],
                ),
              ),
              // The closure itself. It cannot be edited, moved, deleted or
              // undone, so the sheet says so instead of offering an action that
              // would be refused.
              if (entry.isClosing)
                ListTile(
                  leading: Icon(
                    Icons.lock_outline,
                    color: theme.colorScheme.outline,
                  ),
                  enabled: false,
                  title: const Text('سجل إغلاق'),
                  subtitle: const Text('لا يمكن تعديل هذا السجل أو حذفه'),
                )
              // Behind the line. The closing row was written for the balance
              // that stood at that moment, and editing, deleting or moving
              // anything behind it would leave the account reading as closed at
              // a figure it never actually reached.
              else if (settled)
                ListTile(
                  leading: Icon(
                    Icons.lock_outline,
                    color: theme.colorScheme.outline,
                  ),
                  enabled: false,
                  title: const Text('سجل مُسوّى بالإغلاق'),
                  subtitle: const Text(
                    'سجلات ما قبل الإغلاق لا تُعدّل ولا تُحذف',
                  ),
                )
              else ...[
                ListTile(
                  leading: const Icon(Icons.edit_outlined),
                  title: const Text('تعديل السجل'),
                  onTap: () {
                    Navigator.pop(sheet);
                    onEdit();
                  },
                ),
                if (origin != null)
                  ListTile(
                    leading: const Icon(Icons.undo),
                    title: Text('إرجاع إلى ${origin.name}'),
                    subtitle: const Text('يعيد السجل إلى عملته الأصلية'),
                    onTap: () {
                      Navigator.pop(sheet);
                      onMove(origin);
                    },
                  )
                else if (target != null)
                  ListTile(
                    leading: const Icon(Icons.swap_horiz),
                    title: Text('نقل إلى ${target.name}'),
                    // The rate, and the figure it produces, are shown and
                    // agreed to before anything is written. See _confirmMove.
                    subtitle: const Text('يُحوَّل المبلغ بسعر الصرف الحالي'),
                    onTap: () {
                      Navigator.pop(sheet);
                      onMove(target);
                    },
                  ),
                ListTile(
                  leading: Icon(
                    Icons.delete_outline,
                    color: theme.colorScheme.error,
                  ),
                  title: Text(
                    'حذف السجل',
                    style: TextStyle(color: theme.colorScheme.error),
                  ),
                  onTap: () {
                    Navigator.pop(sheet);
                    onDelete();
                  },
                ),
              ],
              const SizedBox(height: Insets.sm),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    if (entry.isClosing) {
      return _ClosingRow(
        entry: entry,
        currency: currency,
        selected: selected,
        onTap: onTap,
        onLongPress: () => _openMenu(context),
      );
    }

    final theme = Theme.of(context);
    final isCredit = entry.direction == EntryDirection.credit;
    final colour = LedgerColors.of(context).forDirection(entry.direction);

    final note = entry.note?.trim() ?? '';

    return Padding(
      // Half the gap above and half below, so two rows sit Insets.row apart.
      padding: const EdgeInsets.symmetric(
        horizontal: Insets.md,
        vertical: Insets.rowHalf,
      ),
      child: PeelAway(
        peeling: peeling,
        onDone: onPeeled,
        child: Material(
          // Barely tinted, and edged rather than outlined. A selected row is
          // the row the total above is being read at — it wants to be findable,
          // not loud. At a third opacity behind a full-strength primary border
          // it read as a row flagged for something.
          // A ticked row is tinted harder than a read-at row. The two states
          // mean different things and can be true at once, so the one that is
          // about to delete something has to be the louder of them.
          color: chosen
              ? theme.colorScheme.primaryContainer.withValues(alpha: 0.42)
              : selected
              ? theme.colorScheme.primaryContainer.withValues(alpha: 0.16)
              : theme.colorScheme.surfaceContainerLow,
          elevation: Elevations.low,
          shadowColor: theme.colorScheme.shadow.withValues(alpha: 0.10),
          borderRadius: Corners.lgAll,
          child: InkWell(
            // A tap ticks while a selection is running and rewinds the total
            // otherwise. A long press starts a selection — which is how the
            // user reaches deleting several rows at once — except on a settled
            // account, where nothing can be ticked and the press still opens
            // the sheet that says why.
            onTap: selecting && selectable ? onToggle : onTap,
            onLongPress: selectable ? onToggle : () => _openMenu(context),
            borderRadius: Corners.lgAll,
            child: AnimatedContainer(
              duration: Motion.of(context, Motion.instant),
              padding: const EdgeInsets.symmetric(
                horizontal: Insets.md,
                vertical: 10,
              ),
              decoration: BoxDecoration(
                borderRadius: Corners.lgAll,
                border: Border.all(
                  color: selected
                      ? theme.colorScheme.primary.withValues(alpha: 0.45)
                      : Colors.transparent,
                  width: 1,
                ),
              ),
              child: Row(
                children: [
                  // The tick, only while a selection is running. Rows that
                  // cannot be deleted keep the space so the columns beside them
                  // stay lined up down the list, but show nothing in it.
                  if (selecting) ...[
                    Icon(
                      chosen
                          ? Icons.check_circle
                          : selectable
                          ? Icons.circle_outlined
                          : null,
                      size: 22,
                      color: chosen
                          ? theme.colorScheme.primary
                          : theme.colorScheme.outlineVariant,
                    ),
                    const SizedBox(width: Insets.sm),
                  ],
                  // التاريخ. Date over time, both centred under the heading.
                  // Tabular figures so the slashes and the colon land on the same
                  // x down the whole list; without them a column of dates rags by
                  // a pixel per `1`.
                  SizedBox(
                    width: _ColumnHeadings.dateWidth,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          DateFormat('yyyy/MM/dd').format(entry.occurredOn),
                          style: AppTheme.money(theme.textTheme.labelMedium!)
                              .copyWith(
                                fontWeight: FontWeight.w600,
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                        ),
                        Text(
                          // occurredOn is a calendar date with no time of day, so
                          // the clock reading comes from when it was recorded.
                          // Twelve hour, with ص/م. A shopkeeper reads "٣:٤٠ م",
                          // not "15:40".
                          DateFormat('h:mm a', 'ar').format(entry.createdAt),
                          style: AppTheme.money(theme.textTheme.labelSmall!)
                              .copyWith(
                                fontWeight: FontWeight.w400,
                                color: theme.colorScheme.outline,
                              ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: Insets.sm),
                  // التفاصيل, the only elastic column. Two lines when the note
                  // has the column to itself: a note is usually two or three
                  // words, and clipping "دفعة أولى على حساب" to "دفعة أولى…"
                  // loses the part that made it worth writing.
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            // The receipt sits *beside* the note, not under it.
                            // Stacked, it made every row with an attachment
                            // taller than its neighbours, and a list whose rows
                            // are different heights for a reason that is not
                            // about the money is a list that reads as ragged.
                            if (entry.hasImage) ...[
                              _RowThumbnail(name: entry.imageName!),
                              const SizedBox(width: Insets.xs + 1),
                            ],
                            Flexible(
                              child: Text(
                                note.isEmpty ? 'بدون تفاصيل' : note,
                                textAlign: TextAlign.center,
                                // The note gives way to the picture rather than
                                // the row growing: one line beside a thumbnail,
                                // two when it has the width to itself.
                                maxLines: entry.hasImage ? 1 : 2,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.titleMedium?.copyWith(
                                  fontWeight: note.isEmpty
                                      ? null
                                      : FontWeight.w600,
                                  color: note.isEmpty
                                      ? theme.colorScheme.outline
                                      : theme.colorScheme.onSurface,
                                ),
                              ),
                            ),
                          ],
                        ),
                        // Says the row is not where it was written. Without it a
                        // dollar page carrying an amount that was typed on the
                        // lira page has no way to say so.
                        if (movedFrom != null) _MovedChip(from: movedFrom!),
                      ],
                    ),
                  ),
                  const SizedBox(width: Insets.sm),
                  // المبلغ, with the direction arrow against it rather than out
                  // at the head of the row. The arrow is a fact about this
                  // figure -- which way it moves the account -- so it belongs
                  // where the figure is being read, not four columns away.
                  SizedBox(
                    width: _ColumnHeadings.amountWidth,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Container(
                          width: 22,
                          height: 22,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: colour.withValues(alpha: 0.16),
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            isCredit ? Icons.south_west : Icons.north_east,
                            color: colour,
                            size: 13,
                          ),
                        ),
                        const SizedBox(width: Insets.xs + 1),
                        Flexible(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: AlignmentDirectional.centerEnd,
                            child: Text(
                              _amount,
                              style: AppTheme.money(theme.textTheme.titleLarge!)
                                  .copyWith(
                                    fontSize: 19,
                                    color: colour,
                                    fontWeight: FontWeight.w800,
                                    height: 1.15,
                                  ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: Insets.sm),
                  // العملة, its own column now. Named on every row because the
                  // lira page carries both denominations at once and the number
                  // alone would not say which this one is.
                  SizedBox(
                    width: _ColumnHeadings.currencyWidth,
                    child: Text(
                      currency?.code ?? '',
                      textAlign: TextAlign.center,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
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

/// The row that closes an account.
///
/// Deliberately unlike every other row: no direction disc, no amount column, no
/// card. It is a rule drawn across the page — the ledger being ruled off — and
/// it should not be mistaken at a glance for money changing hands, because none
/// did. Tapping it reads the account back to zero at that date.
class _ClosingRow extends StatelessWidget {
  const _ClosingRow({
    required this.entry,
    required this.currency,
    required this.selected,
    required this.onTap,
    required this.onLongPress,
  });

  final Entry entry;
  final Currency? currency;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colour = LedgerColors.of(context).settled;

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        Insets.md,
        Insets.sm,
        Insets.md,
        Insets.sm,
      ),
      child: Material(
        // The same paper as every other row. A grey block made the closure look
        // like a disabled row rather than the last line of the account; the
        // lock, the words and the border carry it without tinting the page.
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: Corners.mdAll,
        child: InkWell(
          onTap: onTap,
          onLongPress: onLongPress,
          borderRadius: Corners.mdAll,
          child: Container(
            padding: const EdgeInsets.symmetric(
              horizontal: Insets.md,
              vertical: Insets.md,
            ),
            decoration: BoxDecoration(
              borderRadius: Corners.mdAll,
              border: Border.all(
                color: colour.withValues(alpha: selected ? 0.9 : 0.4),
                width: selected ? 1 : Sizes.border,
              ),
            ),
            child: Row(
              children: [
                Icon(Icons.lock_outline, size: 18, color: colour),
                const SizedBox(width: Insets.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'إغلاق الحساب',
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.bold,
                          color: colour,
                        ),
                      ),
                      Text(
                        entry.amountMinor == 0
                            // Closed with nothing outstanding: the row is a
                            // marker, not a settlement.
                            ? 'الحساب مسدد'
                            : 'تسوية ${Money.format(entry.amountMinor, decimalPlaces: currency?.decimalPlaces ?? 0, code: currency?.code)} (${entry.direction.label})',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.outline,
                        ),
                      ),
                    ],
                  ),
                ),
                Text(
                  DateFormat('yyyy/MM/dd').format(entry.occurredOn),
                  style: AppTheme.money(theme.textTheme.labelMedium!).copyWith(
                    fontWeight: FontWeight.w600,
                    color: theme.colorScheme.outline,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The photo attached to an entry, as a thumbnail on its row.
///
/// Looks the file up on demand rather than the list carrying resolved files
/// around: only the handful of rows on screen ever ask, and a name that no
/// longer has a file behind it simply shows nothing.
class _RowThumbnail extends ConsumerWidget {
  const _RowThumbnail({required this.name});

  final String name;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return FutureBuilder<File?>(
      future: ref.read(entryImagesProvider).resolve(name),
      builder: (context, snapshot) {
        final file = snapshot.data;
        if (file == null) return const SizedBox.shrink();
        // Square and no taller than the two lines of note it stands beside, so
        // a row with a receipt is exactly as tall as one without.
        return GestureDetector(
          onTap: () => showImageViewer(context, file),
          child: ClipRRect(
            borderRadius: Corners.smAll,
            child: Image.file(
              file,
              width: 30,
              height: 30,
              fit: BoxFit.cover,
              errorBuilder: (context, _, _) => const SizedBox.shrink(),
            ),
          ),
        );
      },
    );
  }
}

/// Marks a row that was filed under another currency and moved here.
class _MovedChip extends StatelessWidget {
  const _MovedChip({required this.from});

  final Currency from;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 3),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
        decoration: BoxDecoration(
          color: theme.colorScheme.tertiaryContainer,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.swap_horiz,
              size: 11,
              color: theme.colorScheme.onTertiaryContainer,
            ),
            const SizedBox(width: 3),
            Text(
              'منقول من ${from.code}',
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onTertiaryContainer,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EmptyEntries extends StatelessWidget {
  const _EmptyEntries({required this.tab});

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
              Icons.receipt_long_outlined,
              size: 44,
              color: theme.colorScheme.outline,
            ),
            const SizedBox(height: 10),
            Text(
              tab == LedgerTab.lira
                  ? 'لا توجد حركات بالليرة'
                  : 'لا توجد حركات بالدولار',
              style: theme.textTheme.titleSmall,
            ),
          ],
        ),
      ),
    );
  }
}
