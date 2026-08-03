/// Plain value types shared between the repository and the UI.
///
/// This file deliberately imports nothing from `drift` or `database.dart`. The
/// screens depend only on these types, which is what lets widget tests run
/// without opening a database. The Drift-generated row classes are named
/// `CurrencyRow`, `PersonRow` and `EntryRow` so they never collide with these.
library;

/// Stable identifiers for the seeded currencies.
///
/// Hard-coded rather than generated so two devices seeding independently
/// produce the same rows — a future sync would otherwise see three "new lira"
/// currencies with no way to merge them.
///
/// Declared here, with the other plain types, so the UI can group currencies
/// without importing the database layer.
class CurrencyIds {
  const CurrencyIds._();
  static const newLira = '00000000-0000-4000-8000-000000000001';
  static const oldLira = '00000000-0000-4000-8000-000000000002';
  static const usd = '00000000-0000-4000-8000-000000000003';

  /// The two lira are one family: they are the same money, redenominated.
  static const lira = {newLira, oldLira};

  /// The family a currency belongs to — the set of currencies that share a page
  /// with it.
  ///
  /// The two halves of the ledger are separate books that happen to share a
  /// name. Anything that acts on one of them takes the family, never the whole
  /// account: closing the lira side of an account says nothing about its
  /// dollars, and must not touch them.
  static Set<String> familyOf(String currencyId) =>
      lira.contains(currencyId) ? lira : const {usd};
}

/// Which half of the ledger a person's balance belongs to.
///
/// The ledger is split into a lira page and a dollar page, so a shopkeeper
/// working in lira is not made to scroll past dollar balances. A person holding
/// both appears on both pages.
enum LedgerTab {
  lira,
  dollar;

  Set<String> get currencyIds =>
      this == LedgerTab.lira ? CurrencyIds.lira : const {CurrencyIds.usd};

  String get label => this == LedgerTab.lira ? 'الليرة' : 'الدولار';

  /// The other half of the ledger. Used where an action on one page has to say
  /// what it is leaving alone on the other.
  LedgerTab get other =>
      this == LedgerTab.lira ? LedgerTab.dollar : LedgerTab.lira;

  /// The currency a combined figure on this page is expressed in.
  String get primaryCurrencyId =>
      this == LedgerTab.lira ? CurrencyIds.newLira : CurrencyIds.usd;
}

/// Which way a debt runs, from the ledger owner's point of view.
///
/// Stored as an explicit column. The amount is always positive; the sign of a
/// number is never what carries this meaning (FR-008).
enum EntryDirection {
  /// لك — the other person owes the ledger owner.
  credit,

  /// عليك — the ledger owner owes the other person.
  debit,
}

extension EntryDirectionLabel on EntryDirection {
  String get label => switch (this) {
    EntryDirection.credit => 'لك',
    EntryDirection.debit => 'عليك',
  };
}

class Currency {
  const Currency({
    required this.id,
    required this.name,
    required this.code,
    required this.decimalPlaces,
    this.isDefault = false,
  });

  final String id;

  /// Arabic display name, e.g. `ليرة سورية جديدة`.
  final String name;

  /// Short label for compact rows, e.g. `ل.س ج`.
  final String code;

  /// 0 for both Syrian lira, 2 for USD.
  final int decimalPlaces;

  /// New entries start in this currency (FR-020). Exactly one currency has it.
  final bool isDefault;

  @override
  bool operator ==(Object other) => other is Currency && other.id == id;

  @override
  int get hashCode => id.hashCode;
}

class Person {
  const Person({
    required this.id,
    required this.name,
    this.phone,
    this.note,
    this.colorValue,
  });

  final String id;
  final String name;
  final String? phone;
  final String? note;

  /// The colour chosen for this account's disc, as ARGB, or null to keep the
  /// one its name produces.
  final int? colorValue;
}

class Entry {
  const Entry({
    required this.id,
    required this.personId,
    required this.currencyId,
    required this.amountMinor,
    required this.direction,
    required this.occurredOn,
    required this.createdAt,
    this.note,
    this.isClosing = false,
    this.movedFromCurrencyId,
    this.movedFromAmountMinor,
    this.imageName,
  });

  final String id;
  final String personId;
  final String currencyId;

  /// Always positive, in the currency's minor unit.
  final int amountMinor;
  final EntryDirection direction;

  /// The date the transaction happened, distinct from when it was recorded.
  /// Carries no meaningful time — it is a calendar date.
  final DateTime occurredOn;

  /// When the record was written. Holds the only real clock time an entry has,
  /// so it is what the UI shows alongside the business date.
  final DateTime createdAt;

  final String? note;

  /// True for the settlement row that closes an account.
  ///
  /// It counts towards the balance like any other row — that is how it brings
  /// the account to zero — but it is not a movement of money and the user
  /// cannot edit or delete it. Reopening the account is what removes it.
  final bool isClosing;

  /// Where this entry was filed before it was moved, or null if it never was.
  ///
  /// Set when an entry is refiled under another currency. The amount is
  /// converted at the rate in force at that moment, and the original is kept in
  /// [movedFromAmountMinor] so the move can be undone exactly.
  final String? movedFromCurrencyId;

  /// The amount before the move, in [movedFromCurrencyId]'s minor units.
  final int? movedFromAmountMinor;

  /// A photo attached to this entry, as a file name in the app's image folder.
  /// See EntryImages.
  final String? imageName;

  bool get hasImage => imageName != null && imageName!.isNotEmpty;

  /// Whether this row sits behind a closure drawn at [closedAt], and is
  /// therefore settled and frozen.
  ///
  /// A closure is a line under the account, not a lock on the whole of it.
  /// Everything written before the line was settled by it and cannot change —
  /// altering any of it would leave the account reading as closed at a figure
  /// it never actually reached. Anything written after the line is ordinary
  /// bookkeeping and stays editable.
  ///
  /// The closing row itself is never editable, whichever side it falls on.
  bool isSettledBy(DateTime? closedAt) =>
      isClosing || (closedAt != null && !createdAt.isAfter(closedAt));

  bool get wasMoved => movedFromCurrencyId != null;

  /// The amount as it contributes to a balance.
  int get signedMinor =>
      direction == EntryDirection.credit ? amountMinor : -amountMinor;
}

/// One person's position in one currency.
class PersonBalance {
  const PersonBalance({required this.currency, required this.signedMinor});

  final Currency currency;

  /// Positive means لك, negative means عليك, zero means settled.
  ///
  /// The sign is an internal detail. The UI must render an explicit direction
  /// label and never let a minus sign carry the meaning (FR-016).
  final int signedMinor;

  EntryDirection? get direction => switch (signedMinor) {
    > 0 => EntryDirection.credit,
    < 0 => EntryDirection.debit,
    _ => null, // settled
  };

  bool get isSettled => signedMinor == 0;
}

/// A person as shown in the ledger list: one entry here per person, with every
/// currency they hold a non-zero balance in (FR-014a).
class PersonSummary {
  const PersonSummary({
    required this.person,
    required this.balances,
    required this.entryCount,
    this.countByCurrency = const {},
    this.convertibleCount = 0,
    this.restorableCount = 0,
    this.lastActivity,
    this.lastTouched,
    this.pinnedAt,
    this.isClosed = false,
    this.closedFamilies = const {},
  });

  final Person person;

  /// One element per currency with a non-zero balance. Empty for a person who
  /// has no entries yet — not a list of zeroes (FR-005).
  final List<PersonBalance> balances;

  /// Every entry, across all currencies.
  final int entryCount;

  /// Entries per currency, so a currency page can show its own count rather
  /// than the whole-ledger figure.
  final Map<String, int> countByCurrency;

  /// Rows still recorded in old lira, which redenomination would rewrite.
  ///
  /// Carried on the summary so a menu can offer the action only where it would
  /// do something. Without it the ledger showed "تحويل القديمة إلى جديدة" on
  /// every account, including ones with no old lira at all, and the answer
  /// arrived only after the user had tapped it.
  final int convertibleCount;

  /// Rows this app moved out of old lira, and could put back.
  final int restorableCount;

  /// The business date of the most recent movement. What the account is
  /// *about*, not when it was typed.
  final DateTime? lastActivity;

  /// When this account was last written to -- created, or an entry added.
  ///
  /// Distinct from [lastActivity], which is the date the user says a movement
  /// happened and can be any day. This is wall-clock and only ever moves
  /// forward, so it is what "most recent first" has to sort on: a new account
  /// with no entries at all still belongs at the top.
  final DateTime? lastTouched;

  /// When the account was pinned, or null if it is not.
  final DateTime? pinnedAt;

  /// Whether the account has been ruled off.
  ///
  /// A closed account reads as zero because a settlement row was written to
  /// make it so, which is not the same as an account that simply has nothing
  /// outstanding — and the ledger says which of the two it is looking at.
  final bool isClosed;

  /// Which halves of the ledger are ruled off right now, each named by its
  /// family's primary currency — [CurrencyIds.newLira] or [CurrencyIds.usd].
  ///
  /// Closing is per page. An account can be settled in lira and still running
  /// in dollars, and the ledger has to be able to say so.
  final Set<String> closedFamilies;

  /// Whether the half of the account covered by [currencyIds] is ruled off.
  bool isClosedIn(Set<String> currencyIds) =>
      closedFamilies.any(currencyIds.contains);

  bool get isPinned => pinnedAt != null;

  bool get hasNoEntries => entryCount == 0;

  /// How many entries fall inside [currencyIds].
  int countIn(Set<String> currencyIds) {
    var total = 0;
    countByCurrency.forEach((id, count) {
      if (currencyIds.contains(id)) total += count;
    });
    return total;
  }
}

/// The two totals for one currency.
///
/// There is deliberately no `net` field and no method returning the difference
/// between these two. Principle III is enforced by the shape of this type:
/// there is nowhere for a combined figure to live.
class CurrencyTotals {
  const CurrencyTotals({
    required this.currency,
    required this.owedToUserMinor,
    required this.owedByUserMinor,
  });

  final Currency currency;

  /// لك — always zero or greater.
  final int owedToUserMinor;

  /// عليك — always zero or greater.
  final int owedByUserMinor;
}

/// Opaque handle identifying one deletion, so it can be undone.
///
/// Deleting a person tags the person and every entry removed with them with the
/// same batch id; undo restores exactly the rows carrying it. Entries the user
/// deleted individually and earlier carry a different batch and are not brought
/// back (FR-011a).
///
/// This is a generated id rather than the deletion timestamp: timestamps are
/// stored at second granularity, so deleting an entry and then the person
/// within the same second would make the two indistinguishable and undo would
/// resurrect both.
class DeletionToken {
  const DeletionToken(this.batchId);
  final String batchId;
}
