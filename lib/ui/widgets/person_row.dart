import 'package:flutter/material.dart';

import '../../core/conversion.dart';
import '../../core/money.dart';
import '../../data/models.dart';
import '../theme/ledger_colors.dart';
import '../theme/tokens.dart';
import 'person_avatar.dart';

/// One person in the ledger, as a card.
///
/// Sized and spaced for a wide range of eyesight: large type, high contrast,
/// air between rows instead of hairline dividers, and touch targets well above
/// the minimum. A shopkeeper should be able to read this at arm's length.
///
/// The amount shown is this page's position in this page's currency. On the
/// lira page that means old and new lira added together at the fixed 100:1
/// redenomination -- one currency, not a conversion -- shown in whichever
/// denomination the user has selected. The dollar never mixes in; it has its
/// own page.
class PersonRow extends StatefulWidget {
  const PersonRow({
    super.key,
    required this.summary,
    required this.displayCurrency,
    required this.conversion,
    required this.onOpen,
    required this.onQuickAdd,
    required this.onDelete,
    required this.onShare,
    required this.onCloseAccount,
    required this.onRedenominate,
    required this.onRestore,
    this.onPin,
  });

  final PersonSummary summary;
  final Currency displayCurrency;
  final Conversion conversion;
  final VoidCallback onOpen;
  final VoidCallback onQuickAdd;
  final VoidCallback onDelete;

  /// Raised rather than handled here: choosing a recipient reads and writes
  /// the account, which needs the provider scope the screen holds.
  final VoidCallback onShare;

  /// Rules the account off. Offered only while the account is open — recording
  /// a movement is what reopens it, so there is no separate reopen action.
  final VoidCallback onCloseAccount;

  /// Redenominates every old-lira row on the account into new lira.
  final VoidCallback onRedenominate;

  /// Puts back what [onRedenominate] converted, at the same fixed 100:1.
  final VoidCallback onRestore;

  /// Pins the account to the top of the ledger, or releases it. Which of the
  /// two it does follows [PersonSummary.isPinned].
  final VoidCallback? onPin;

  @override
  State<PersonRow> createState() => _PersonRowState();
}

class _PersonRowState extends State<PersonRow> {
  /// The row no longer slides aside to reveal delete and pin.
  ///
  /// A horizontal drag on this screen turns the page now — lira to dollars and
  /// back — and one gesture cannot mean two things. Nothing was lost with it:
  /// every action the slide uncovered is spelled out in the long-press menu,
  /// in words rather than as two icons.
  Future<void> _showMenu() async {
    await showModalBottomSheet<void>(
      context: context,
      // A plain bottom sheet is capped at nine-sixteenths of the screen, which
      // this menu outgrew: on a short screen the last item — حذف — fell off the
      // bottom with nothing to indicate it was there. Scroll-controlled lets
      // the sheet take the height its contents need.
      isScrollControlled: true,
      builder: (sheet) => SafeArea(
        // And when even the full screen is not enough — a large font scale, a
        // landscape phone — the menu scrolls instead of losing its last item.
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  Insets.lg,
                  Insets.sm,
                  Insets.lg,
                  Insets.sm,
                ),
                child: Text(
                  widget.summary.person.name,
                  style: Theme.of(sheet).textTheme.titleMedium,
                ),
              ),
              ListTile(
                leading: const Icon(Icons.open_in_new),
                title: const Text('فتح'),
                onTap: () {
                  Navigator.pop(sheet);
                  widget.onOpen();
                },
              ),
              ListTile(
                leading: Icon(
                  widget.summary.isPinned
                      ? Icons.push_pin
                      : Icons.push_pin_outlined,
                ),
                // Names the outcome, not the feature: a fixed "تثبيت" on an
                // already-pinned account reads as though tapping it would pin it
                // twice.
                title: Text(
                  widget.summary.isPinned ? 'إلغاء التثبيت' : 'تثبيت',
                ),
                enabled: widget.onPin != null,
                onTap: widget.onPin == null
                    ? null
                    : () {
                        Navigator.pop(sheet);
                        widget.onPin!();
                      },
              ),
              ListTile(
                leading: const Icon(Icons.share_outlined),
                title: const Text('مشاركة عبر واتساب'),
                onTap: () {
                  Navigator.pop(sheet);
                  widget.onShare();
                },
              ),
              // One hundred old lira *is* one new lira, so this consults no rate
              // and cannot be affected by one. Every row it touches keeps what it
              // was recorded as and can be put back.
              //
              // Offered only where there is something to convert. It used to
              // appear on every open account, so an account that had never held
              // an old lira showed it too — and the only way to find out was to
              // tap it and be told nothing had changed.
              if (!widget.summary.isClosed &&
                  widget.summary.convertibleCount > 0)
                ListTile(
                  leading: const Icon(Icons.swap_vert_circle_outlined),
                  title: const Text('تحويل القديمة إلى جديدة'),
                  subtitle: const Text('كل 100 ل.س ق = 1 ل.س ج'),
                  onTap: () {
                    Navigator.pop(sheet);
                    widget.onRedenominate();
                  },
                ),
              // The way back, on the same terms: shown only where a conversion
              // has actually happened and could be undone.
              if (!widget.summary.isClosed &&
                  widget.summary.restorableCount > 0)
                ListTile(
                  leading: const Icon(Icons.undo),
                  title: const Text('إرجاع إلى الليرة القديمة'),
                  subtitle: const Text('يعيد ما جرى تحويله كما كان'),
                  onTap: () {
                    Navigator.pop(sheet);
                    widget.onRestore();
                  },
                ),
              // Reachable without opening the account: ruling one off is
              // something a shopkeeper does going down the list at the end of a
              // day, not something worth a trip into each account to do.
              //
              // Shown spent rather than hidden once it has been used. Closing is
              // final, and an item that disappears leaves the user wondering
              // whether they imagined it.
              ListTile(
                leading: Icon(
                  Icons.lock_outline,
                  color: widget.summary.isClosed
                      ? Theme.of(sheet).colorScheme.outline
                      : null,
                ),
                enabled: !widget.summary.isClosed,
                title: Text(
                  widget.summary.isClosed
                      ? 'الحساب مغلق — أضف سجلاً لإعادة فتحه'
                      : 'إغلاق الحساب',
                ),
                onTap: () {
                  Navigator.pop(sheet);
                  widget.onCloseAccount();
                },
              ),
              ListTile(
                leading: Icon(
                  Icons.delete_outline,
                  color: Theme.of(sheet).colorScheme.error,
                ),
                title: Text(
                  'حذف',
                  style: TextStyle(color: Theme.of(sheet).colorScheme.error),
                ),
                onTap: () {
                  Navigator.pop(sheet);
                  widget.onDelete();
                },
              ),
              const SizedBox(height: Insets.sm),
            ],
          ),
        ),
      ),
    );
  }

  /// This page's position, in [displayCurrency].
  ///
  /// Null when something could not be converted for want of a rate, in which
  /// case the row shows the originals instead -- never a total that quietly
  /// omits money (Principle IV).
  int? get _combinedMinor {
    var total = 0;
    for (final balance in widget.summary.balances) {
      final converted = widget.conversion.convert(
        balance.signedMinor,
        from: balance.currency,
        to: widget.displayCurrency,
      );
      if (converted == null) return null;
      total += converted;
    }
    return total;
  }

  /// The balance this row leads with.
  PersonBalance? get _headline {
    if (widget.summary.balances.isEmpty) return null;
    final combined = _combinedMinor;
    if (combined == null) return widget.summary.balances.first;
    return PersonBalance(
      currency: widget.displayCurrency,
      signedMinor: combined,
    );
  }

  /// True when the headline figure is the sum of more than one currency, so the
  /// row can say so rather than presenting a derived number as a plain one.
  bool get _isCombined =>
      widget.summary.balances.length > 1 && _combinedMinor != null;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ledger = LedgerColors.of(context);
    final headline = _headline;
    final accent = ledger.forDirection(headline?.direction);

    final card = Material(
      color: theme.colorScheme.surfaceContainerLow,
      elevation: Elevations.low,
      shadowColor: theme.colorScheme.shadow.withValues(alpha: 0.10),
      borderRadius: Corners.xlAll,
      child: InkWell(
        onTap: widget.onOpen,
        onLongPress: _showMenu,
        borderRadius: Corners.xlAll,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            12,
            Insets.sm,
            Insets.xs,
            Insets.sm,
          ),
          // One line, not a stacked block. Name, count and figure all sit on
          // the same baseline so the eye runs straight across the row instead
          // of down and back up, and the card gets shorter -- more of the
          // ledger on screen at once, which is the point of the screen.
          child: Row(
            children: [
              // A tinted ring keyed to the direction: the card's state is
              // legible before a single number is read.
              Container(
                padding: const EdgeInsets.all(2),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: accent.withValues(alpha: 0.16),
                ),
                child: PersonAvatar(
                  name: widget.summary.person.name,
                  size: 40,
                  colorValue: widget.summary.person.colorValue,
                ),
              ),
              const SizedBox(width: 10),
              // The only elastic element on the row. Everything after it has a
              // fixed width, so each column begins at the same x on every row
              // and the counts, figures and arrows read as columns rather than
              // as whatever position a long name or a five-figure amount
              // happened to push them into.
              Expanded(
                child: Row(
                  children: [
                    Flexible(
                      child: Text(
                        widget.summary.person.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    // Beside the name, because it is a fact about the account
                    // and not about the count it used to sit next to. It also
                    // stops the count column shifting under it: the pin is
                    // here, and the number's column is the number's alone.
                    if (widget.summary.isPinned) ...[
                      const SizedBox(width: Insets.xs + 2),
                      // Small and unlabelled: it explains why this row is out
                      // of date order, which is all it needs to do.
                      Icon(
                        Icons.push_pin,
                        size: 13,
                        color: theme.colorScheme.primary,
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: Insets.sm),
              // Count column, centred, and now holding only the count -- the
              // pin moved up beside the name. A column whose contents shift
              // sideways depending on an unrelated state is a column that
              // cannot be read down.
              SizedBox(
                width: 40,
                child: Center(
                  child: _Badge(label: '${widget.summary.entryCount}'),
                ),
              ),
              const SizedBox(width: Insets.sm),
              // Figure column. The widest fixed column on the row, and the
              // reason anyone opened the app: at 92 a seven-figure lira
              // balance was being scaled down by the FittedBox on every row
              // that had one.
              SizedBox(
                width: 108,
                child: widget.summary.isClosed && headline == null
                    // A closed account is zero because a settlement row was
                    // written to make it so. Showing the settled tick would
                    // say only "nothing outstanding", which is true of plenty
                    // of accounts nobody has ruled off.
                    ? const _ClosedBalance()
                    : headline == null
                    ? _NoBalance(settled: !widget.summary.hasNoEntries)
                    : _BalanceCell(balance: headline, combined: _isCombined),
              ),
              // Room between the direction and the add button: they are a
              // reading and an action, and at four pixels apart the thumb was
              // too close to the wrong one.
              const SizedBox(width: Insets.md),
              // Comfortably large: this is the most-used action in the app.
              //
              // Live on closed accounts too. Recording a movement is what
              // reopens one, so the button that does it has to be there —
              // greying it out left a closed account looking like a dead end
              // with no way back.
              Material(
                color: theme.colorScheme.primaryContainer,
                shape: const CircleBorder(),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: widget.onQuickAdd,
                  child: Padding(
                    padding: const EdgeInsets.all(8),
                    child: Icon(
                      Icons.add,
                      size: Sizes.icon,
                      color: theme.colorScheme.onPrimaryContainer,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    return Padding(
      // Half the gap above and half below, so two rows sit Insets.row apart.
      padding: const EdgeInsets.symmetric(
        horizontal: Insets.md,
        vertical: Insets.rowHalf,
      ),
      child: card,
    );
  }
}

/// How many movements the account holds, as a plain count.
///
/// The receipt glyph that used to sit beside the number is gone: in a column of
/// identical icons it carried no information, and dropping it lets the pill be
/// narrow enough to hold a fixed column.
class _Badge extends StatelessWidget {
  const _Badge({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      // A floor rather than a fixed width, so a three-digit count still fits.
      constraints: const BoxConstraints(minWidth: 26),
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        label,
        style: theme.textTheme.labelMedium?.copyWith(
          fontWeight: FontWeight.bold,
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

/// The amount, its currency, and the direction as a tinted arrow.
class _BalanceCell extends StatelessWidget {
  const _BalanceCell({required this.balance, this.combined = false});

  final PersonBalance balance;

  /// True when the figure is the two lira denominations added together, which
  /// the sigma beside it says outright. A summed number that looks exactly like
  /// a plain one is the kind of small dishonesty this ledger avoids everywhere
  /// else.
  final bool combined;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ledger = LedgerColors.of(context);
    final direction = balance.direction;
    final colour = ledger.forDirection(direction);

    // The arrow carries the direction, never a minus sign. Same two glyphs as
    // the entry editor's لك / عليك selector, so the meaning is learned once.
    final icon = balance.isSettled
        ? Icons.check_rounded
        : direction == EntryDirection.credit
        ? Icons.south_west
        : Icons.north_east;

    // The currency is not named here. The page is already one currency family
    // and its tab says which, so repeating it on every row was a word per row
    // that told the reader nothing they had not just been told.
    return Row(
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        if (combined) ...[
          // Sigma: this figure is a sum of the two denominations, not a single
          // recorded amount. A symbol carries that without spending the width
          // a word would.
          Icon(
            Icons.functions,
            size: 14,
            color: theme.colorScheme.onSurfaceVariant,
          ),
          const SizedBox(width: 2),
        ],
        Flexible(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerRight,
            child: Text(
              Money.format(
                balance.signedMinor.abs(),
                decimalPlaces: balance.currency.decimalPlaces,
              ),
              // Between the scale's 22 and 16 on purpose. At 22 the figure
              // shouted over the name it belongs to; at 16 it stopped being
              // the thing the row is for.
              style: theme.textTheme.titleLarge?.copyWith(
                fontSize: 19,
                color: colour,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ),
        const SizedBox(width: 6),
        Container(
          width: 26,
          height: 26,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: colour.withValues(alpha: 0.16),
            shape: BoxShape.circle,
          ),
          child: Icon(icon, size: 15, color: colour),
        ),
      ],
    );
  }
}

/// A closed account: zero, and said to be closed.
class _ClosedBalance extends StatelessWidget {
  const _ClosedBalance();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colour = LedgerColors.of(context).settled;

    return Row(
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        Flexible(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerRight,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text(
                  '0',
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontSize: 19,
                    color: colour,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(width: Insets.xs),
                Text(
                  'مغلق',
                  style: theme.textTheme.labelMedium?.copyWith(color: colour),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 6),
        Container(
          width: 26,
          height: 26,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: colour.withValues(alpha: 0.16),
            shape: BoxShape.circle,
          ),
          child: Icon(Icons.lock_outline, size: 15, color: colour),
        ),
      ],
    );
  }
}

class _NoBalance extends StatelessWidget {
  const _NoBalance({required this.settled});

  final bool settled;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colour = LedgerColors.of(context).settled;

    // A tick in the same disc the directions use, so "nothing outstanding"
    // occupies the same place and shape as an amount would. An account that has
    // never had a movement gets a dash instead -- it is not settled, there has
    // simply been nothing to settle.
    return Align(
      alignment: Alignment.centerRight,
      child: settled
          ? Container(
              width: 26,
              height: 26,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: colour.withValues(alpha: 0.16),
                shape: BoxShape.circle,
              ),
              child: Icon(Icons.check_rounded, size: 15, color: colour),
            )
          : Text(
              '—',
              style: theme.textTheme.titleMedium?.copyWith(color: colour),
            ),
    );
  }
}
