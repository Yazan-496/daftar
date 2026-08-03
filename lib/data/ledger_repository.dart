import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../core/conversion.dart';
import '../core/licence.dart';
import '../core/result.dart';
import 'backup_schedule.dart';
import 'database.dart';
import 'models.dart';
import 'rate_service.dart';

const _uuid = Uuid();

/// The only code that touches the database.
///
/// Screens depend on this and on the plain types in `models.dart`; no widget
/// issues a query. That boundary is what lets the widget tests run without
/// opening a database, and it keeps the invariants in one auditable place.
///
/// Implements `specs/core-ledger/contracts/ledger-repository.md`.
class LedgerRepository {
  LedgerRepository(this._db);

  final AppDatabase _db;

  // ---------------------------------------------------------------- helpers

  /// A calendar date carries no meaningful time. Normalising to midnight UTC
  /// means a device timezone change cannot move an entry onto another day.
  static DateTime normalizeDate(DateTime value) =>
      DateTime.utc(value.year, value.month, value.day);

  Currency _toCurrency(CurrencyRow row) => Currency(
    id: row.id,
    name: row.name,
    code: row.code,
    decimalPlaces: row.decimalPlaces,
    isDefault: row.isDefault,
  );

  Person _toPerson(PersonRow row) => Person(
    id: row.id,
    name: row.name,
    phone: row.phone,
    note: row.note,
    colorValue: row.colorValue,
  );

  Entry _toEntry(EntryRow row) => Entry(
    id: row.id,
    personId: row.personId,
    currencyId: row.currencyId,
    amountMinor: row.amountMinor,
    direction: row.direction,
    // Drift stores a DateTime as an epoch instant and hands it back in
    // local time. The stored instant is UTC midnight, so converting back
    // recovers the exact calendar date. Without this, a device west of
    // UTC reads the entry as the previous day.
    occurredOn: row.occurredOn.toUtc(),
    createdAt: row.createdAt,
    note: row.note,
    isClosing: row.isClosing,
    movedFromCurrencyId: row.movedFromCurrencyId,
    movedFromAmountMinor: row.movedFromAmountMinor,
    imageName: row.imageName,
  );

  // ------------------------------------------------------------------ reads

  Future<List<Currency>> listCurrencies() async {
    final rows =
        await (_db.select(_db.currencies)
              ..where((c) => c.deletedAt.isNull())
              ..orderBy([(c) => OrderingTerm.asc(c.sortOrder)]))
            .get();
    return rows.map(_toCurrency).toList();
  }

  Future<Currency> defaultCurrency() async {
    final row =
        await (_db.select(_db.currencies)
              ..where((c) => c.isDefault.equals(true))
              ..limit(1))
            .getSingle();
    return _toCurrency(row);
  }

  /// Every active person, each with one balance per currency they hold a
  /// non-zero position in, most recently active first.
  ///
  /// A person with no entries returns an empty `balances` list rather than a
  /// row of zeroes (FR-005).
  Future<List<PersonSummary>> listPeople() async {
    final people = await (_db.select(
      _db.people,
    )..where((t) => t.deletedAt.isNull())).get();
    if (people.isEmpty) return const [];

    final currencies = {for (final c in await listCurrencies()) c.id: c};

    // One aggregate pass over the entries, grouped by person and currency.
    // Doing this in SQL rather than in Dart is what keeps SC-004 reachable at
    // 2,000 entries on low-end hardware.
    final signed = CustomExpression<int>(
      'SUM(CASE WHEN entries.direction = ${EntryDirection.credit.index} '
      'THEN entries.amount_minor ELSE -entries.amount_minor END)',
    );
    final count = _db.entries.id.count();
    final last = _db.entries.occurredOn.max();
    // When the newest entry was *written*, as opposed to the day it is dated.
    // Ordering the ledger by the business date would let a movement backdated
    // to last month drop the account it belongs to out of sight the moment it
    // is added.
    final touched = _db.entries.createdAt.max();

    final query = _db.selectOnly(_db.entries)
      ..addColumns([
        _db.entries.personId,
        _db.entries.currencyId,
        signed,
        count,
        last,
        touched,
      ])
      ..where(_db.entries.deletedAt.isNull())
      ..groupBy([_db.entries.personId, _db.entries.currencyId]);

    // Which halves have been ruled off, and whether the line still stands.
    //
    // Per person *and per family*: an account settled in lira may still be
    // running in dollars, and one page's closure says nothing about the other.
    // Two small grouped queries rather than more columns on the aggregate
    // above — closing rows are rare, and folding this in would mean a CASE
    // expression over every row in the ledger to answer a question about a
    // handful of them.
    Future<Map<String, DateTime>> newestPerFamily({
      required bool closing,
    }) async {
      final newest = _db.entries.createdAt.max();
      final query = _db.selectOnly(_db.entries)
        ..addColumns([_db.entries.personId, _db.entries.currencyId, newest])
        ..where(
          _db.entries.deletedAt.isNull() &
              _db.entries.isClosing.equals(closing),
        )
        ..groupBy([_db.entries.personId, _db.entries.currencyId]);

      final folded = <String, DateTime>{};
      for (final row in await query.get()) {
        final at = row.read(newest);
        if (at == null) continue;
        final family = CurrencyIds.familyOf(
          row.read(_db.entries.currencyId)!,
        ).first;
        final key = '${row.read(_db.entries.personId)!}|$family';
        final existing = folded[key];
        if (existing == null || at.isAfter(existing)) folded[key] = at;
      }
      return folded;
    }

    final closures = await newestPerFamily(closing: true);
    final movements = await newestPerFamily(closing: false);

    // A half is closed while nothing has been written in it since its newest
    // closing row.
    final closedFamiliesByPerson = <String, Set<String>>{};
    closures.forEach((key, closedAt) {
      final since = movements[key];
      if (since != null && since.isAfter(closedAt)) return;
      final parts = key.split('|');
      (closedFamiliesByPerson[parts[0]] ??= {}).add(parts[1]);
    });

    /// Counts one narrow set of rows per person, for the redenomination menu.
    ///
    /// Two small grouped counts rather than more columns on the aggregate
    /// above: both are answered from the same index and neither is worth a CASE
    /// expression evaluated over every row in the ledger.
    Future<Map<String, int>> countPerPerson(Expression<bool> predicate) async {
      final tally = _db.entries.id.count();
      final query = _db.selectOnly(_db.entries)
        ..addColumns([_db.entries.personId, tally])
        ..where(_db.entries.deletedAt.isNull() & predicate)
        ..groupBy([_db.entries.personId]);
      return {
        for (final row in await query.get())
          row.read(_db.entries.personId)!: row.read(tally) ?? 0,
      };
    }

    // What redenomination would actually change, and what could be put back.
    // The closing row is excluded from the first: it settles a balance and is
    // not a movement anyone converts.
    final convertible = await countPerPerson(
      _db.entries.currencyId.equals(CurrencyIds.oldLira) &
          _db.entries.isClosing.equals(false),
    );
    final restorable = await countPerPerson(
      _db.entries.movedFromCurrencyId.equals(CurrencyIds.oldLira),
    );

    final balancesByPerson = <String, List<PersonBalance>>{};
    final countByPerson = <String, int>{};
    final countByPersonCurrency = <String, Map<String, int>>{};
    final lastByPerson = <String, DateTime>{};
    final touchedByPerson = <String, DateTime>{};

    for (final row in await query.get()) {
      final personId = row.read(_db.entries.personId)!;
      final currencyId = row.read(_db.entries.currencyId)!;
      final total = row.read(signed) ?? 0;
      final currency = currencies[currencyId];

      final entriesHere = row.read(count) ?? 0;
      countByPerson[personId] = (countByPerson[personId] ?? 0) + entriesHere;
      // Kept per currency so a currency page can show its own count rather
      // than the whole-ledger figure.
      (countByPersonCurrency[personId] ??= {})[currencyId] =
          (countByPersonCurrency[personId]?[currencyId] ?? 0) + entriesHere;

      final activity = row.read(last);
      if (activity != null) {
        final existing = lastByPerson[personId];
        if (existing == null || activity.isAfter(existing)) {
          lastByPerson[personId] = activity;
        }
      }

      final written = row.read(touched);
      if (written != null) {
        final existing = touchedByPerson[personId];
        if (existing == null || written.isAfter(existing)) {
          touchedByPerson[personId] = written;
        }
      }

      // A currency that nets to zero is settled and is not shown as a balance.
      if (total != 0 && currency != null) {
        (balancesByPerson[personId] ??= []).add(
          PersonBalance(currency: currency, signedMinor: total),
        );
      }
    }

    final summaries = people.map((row) {
      // Copied into a growable list: the `??` fallback is a const literal and
      // sorting it in place throws.
      final balances = [...?balancesByPerson[row.id]];
      balances.sort((a, b) => a.currency.id.compareTo(b.currency.id));
      // An account with no entries has still been written to once: when it
      // was created. Without that fallback a brand new account would sort as
      // though nothing had ever happened to it and land at the bottom, which
      // is the opposite of where the person who just created it is looking.
      final written = touchedByPerson[row.id];
      final touchedAt = written == null || row.createdAt.isAfter(written)
          ? row.createdAt
          : written;

      return PersonSummary(
        person: _toPerson(row),
        balances: balances,
        entryCount: countByPerson[row.id] ?? 0,
        countByCurrency: countByPersonCurrency[row.id] ?? const {},
        convertibleCount: convertible[row.id] ?? 0,
        restorableCount: restorable[row.id] ?? 0,
        lastActivity: lastByPerson[row.id],
        lastTouched: touchedAt,
        pinnedAt: row.pinnedAt,
        closedFamilies: closedFamiliesByPerson[row.id] ?? const {},
        // Whole-account convenience, true only when both halves are settled.
        // The ledger scopes this to the page it is drawing — see _forTab.
        isClosed: (closedFamiliesByPerson[row.id] ?? const {}).isNotEmpty,
      );
    }).toList();

    summaries.sort((a, b) {
      // Pinned accounts sit above everything else, most recently pinned first.
      final aPin = a.pinnedAt;
      final bPin = b.pinnedAt;
      if (aPin != null && bPin != null) return bPin.compareTo(aPin);
      if (aPin != null) return -1;
      if (bPin != null) return 1;

      // Then simply the most recently written to, which puts a just-created
      // account and a just-updated one both at the top where they are looked
      // for.
      final aTime = a.lastTouched;
      final bTime = b.lastTouched;
      if (aTime == null && bTime == null) return 0;
      if (aTime == null) return 1;
      if (bTime == null) return -1;
      return bTime.compareTo(aTime);
    });

    return summaries;
  }

  /// The two totals, per currency.
  ///
  /// Returns one element per currency in which any non-zero balance exists.
  /// Both figures are non-negative and independent; nothing here ever produces
  /// their difference (FR-013, Principle III).
  Future<List<CurrencyTotals>> currencyTotals() async {
    final currencies = {for (final c in await listCurrencies()) c.id: c};

    final signed = CustomExpression<int>(
      'SUM(CASE WHEN entries.direction = ${EntryDirection.credit.index} '
      'THEN entries.amount_minor ELSE -entries.amount_minor END)',
    );

    final query = _db.selectOnly(_db.entries)
      ..addColumns([_db.entries.personId, _db.entries.currencyId, signed])
      ..where(_db.entries.deletedAt.isNull())
      ..groupBy([_db.entries.personId, _db.entries.currencyId]);

    final owedTo = <String, int>{};
    final owedBy = <String, int>{};

    for (final row in await query.get()) {
      final currencyId = row.read(_db.entries.currencyId)!;
      final total = row.read(signed) ?? 0;
      if (total > 0) {
        owedTo[currencyId] = (owedTo[currencyId] ?? 0) + total;
      } else if (total < 0) {
        owedBy[currencyId] = (owedBy[currencyId] ?? 0) - total;
      }
    }

    final active = {...owedTo.keys, ...owedBy.keys};
    final totals = active
        .where(currencies.containsKey)
        .map(
          (id) => CurrencyTotals(
            currency: currencies[id]!,
            owedToUserMinor: owedTo[id] ?? 0,
            owedByUserMinor: owedBy[id] ?? 0,
          ),
        )
        .toList();

    totals.sort((a, b) => a.currency.id.compareTo(b.currency.id));
    return totals;
  }

  /// One person's active entries, newest first.
  ///
  /// Deliberately does not compute a running balance -- that belongs to the
  /// statement feature (FR-009b).
  Future<List<Entry>> listEntries(String personId) async {
    final rows =
        await (_db.select(_db.entries)
              ..where((e) => e.personId.equals(personId) & e.deletedAt.isNull())
              ..orderBy([
                (e) => OrderingTerm.desc(e.occurredOn),
                (e) => OrderingTerm.desc(e.createdAt),
              ]))
            .get();
    return rows.map(_toEntry).toList();
  }

  /// Notes used on recent entries, most recently used first, without repeats.
  ///
  /// A shop writes the same handful of words over and over — دفعة, بضاعة, the
  /// name of a supplier — and typing them out every time is the sort of
  /// friction that stops movements being noted at all. Offering the last ones
  /// back is a keyboard shortcut, nothing more: it never fills the field on the
  /// user's behalf.
  ///
  /// Deduplicated case- and whitespace-insensitively, but the note is returned
  /// exactly as it was typed. Rewriting "Sham Cash" as "sham cash" because that
  /// is how it was first entered would be the app correcting the user.
  Future<List<String>> recentNotes({int limit = 40}) async {
    final rows =
        await (_db.select(_db.entries)
              ..where((e) => e.deletedAt.isNull() & e.note.isNotNull())
              ..orderBy([(e) => OrderingTerm.desc(e.createdAt)])
              // Reads more rows than it returns: the newest entries are often the
              // same note repeated, and the distinct list would come up short.
              ..limit(limit * 10))
            .get();

    final seen = <String>{};
    final notes = <String>[];
    for (final row in rows) {
      final note = row.note?.trim() ?? '';
      if (note.isEmpty) continue;
      if (!seen.add(note.toLowerCase())) continue;
      notes.add(note);
      if (notes.length >= limit) break;
    }
    return notes;
  }

  /// Normalises an Arabic name for comparison.
  ///
  /// Users do not type consistently: أحمد and احمد are the same person, as are
  /// فاطمة and فاطمه. Without folding these, duplicate detection would miss the
  /// most common real duplicates in this market.
  static String normalizeName(String value) {
    var s = value.trim().toLowerCase();
    s = s.replaceAll(RegExp('[أإآٱ]'), 'ا'); // أإآ → ا
    s = s.replaceAll('ة', 'ه'); // ة → ه
    s = s.replaceAll('ى', 'ي'); // ى → ي
    s = s.replaceAll(RegExp('[ً-ْـ]'), ''); // harakat, tatweel
    s = s.replaceAll(RegExp(r'\s+'), ' ');
    return s;
  }

  /// People whose name matches [query], for warning about duplicates.
  ///
  /// Exact normalised matches come first, then names containing the query.
  /// Returns summaries so the caller can show each candidate's balance — the
  /// user picks by "the أحمد who owes me 5,000", not by name alone.
  Future<List<PersonSummary>> searchPeopleByName(String query) async {
    final needle = normalizeName(query);
    if (needle.isEmpty) return const [];

    final all = await listPeople();
    final exact = <PersonSummary>[];
    final partial = <PersonSummary>[];

    for (final summary in all) {
      final name = normalizeName(summary.person.name);
      if (name == needle) {
        exact.add(summary);
      } else if (name.contains(needle) || needle.contains(name)) {
        partial.add(summary);
      }
    }
    return [...exact, ...partial];
  }

  Future<Person?> findPerson(String personId) async {
    final row =
        await (_db.select(_db.people)
              ..where((t) => t.id.equals(personId) & t.deletedAt.isNull())
              ..limit(1))
            .getSingleOrNull();
    return row == null ? null : _toPerson(row);
  }

  /// Active entry count, so a delete confirmation can say how many will go
  /// with the person (FR-010).
  /// How many live entries an account holds, optionally limited to one page's
  /// currencies.
  Future<int> countEntriesFor(
    String personId, {
    Set<String>? currencyIds,
  }) async {
    final count = _db.entries.id.count();
    var predicate =
        _db.entries.personId.equals(personId) & _db.entries.deletedAt.isNull();
    if (currencyIds != null) {
      predicate = predicate & _db.entries.currencyId.isIn(currencyIds.toList());
    }
    final query = _db.selectOnly(_db.entries)
      ..addColumns([count])
      ..where(predicate);
    final row = await query.getSingle();
    return row.read(count) ?? 0;
  }

  // ----------------------------------------------------------------- writes

  Future<Result<Person>> addPerson({
    required String name,
    String? phone,
    String? note,
  }) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) {
      return const Result.failed(ValidationError.emptyName);
    }
    // No duplicate check: two people may share a name (FR-003).
    final row = await _db
        .into(_db.people)
        .insertReturning(
          PeopleCompanion.insert(
            name: trimmed,
            phone: Value(_blankToNull(phone)),
            note: Value(_blankToNull(note)),
          ),
        );
    return Result.ok(_toPerson(row));
  }

  Future<Result<void>> updatePerson(Person person) async {
    final trimmed = person.name.trim();
    if (trimmed.isEmpty) {
      return const Result.failed(ValidationError.emptyName);
    }
    await (_db.update(_db.people)..where((t) => t.id.equals(person.id))).write(
      PeopleCompanion(
        name: Value(trimmed),
        phone: Value(_blankToNull(person.phone)),
        note: Value(_blankToNull(person.note)),
        updatedAt: Value(DateTime.now()),
      ),
    );
    return const Result.ok(null);
  }

  /// Sets the colour of an account's disc, or clears it back to the one its
  /// name produces.
  Future<void> setPersonColor(String personId, int? colorValue) async {
    await (_db.update(_db.people)..where((t) => t.id.equals(personId))).write(
      PeopleCompanion(
        colorValue: Value(colorValue),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  Future<Result<Entry>> addEntry({
    required String personId,
    required String currencyId,
    required int amountMinor,
    required EntryDirection direction,
    required DateTime occurredOn,
    String? note,
    String? imageName,
  }) async {
    if (amountMinor <= 0) {
      return const Result.failed(ValidationError.nonPositiveAmount);
    }
    // Out of allowance and not activated. Refused here for the same reason as
    // the closure check below: this is the one method every route into the
    // ledger passes through, and a limit enforced in three screens is a limit
    // with three ways round it.
    if (await isReadOnly()) {
      return const Result.failed(ValidationError.limitReached);
    }
    // A closed account takes movements again, and doing so reopens it. Nothing
    // is undone: the closing row keeps its place in the history and everything
    // behind it stays settled — this row simply lands after the line. See
    // [isClosed].
    final row = await _db
        .into(_db.entries)
        .insertReturning(
          EntriesCompanion.insert(
            personId: personId,
            currencyId: currencyId,
            amountMinor: amountMinor,
            direction: direction,
            // Accepted as given -- a past or future date is never silently
            // replaced with today.
            occurredOn: normalizeDate(occurredOn),
            note: Value(_blankToNull(note)),
            imageName: Value(_blankToNull(imageName)),
          ),
        );

    // Counted here, where entries are actually created, rather than by asking
    // the table how many rows it holds — that answer goes down when rows are
    // deleted, and this number is a record of use, not of occupancy.
    //
    // Closing rows do not pass through here; they are written straight into the
    // batch in closeAccount, which is right: the ledger wrote them, not the
    // user, and they should not count against anything.
    await _putSetting(
      SettingKeys.entriesCreated,
      '${await entriesCreated() + 1}',
    );
    return Result.ok(_toEntry(row));
  }

  Future<Result<void>> updateEntry(Entry entry) async {
    if (entry.amountMinor <= 0) {
      return const Result.failed(ValidationError.nonPositiveAmount);
    }
    // Read from storage rather than trusting the model handed in: the entry
    // editor builds a fresh Entry from its own fields and never sets the flag,
    // so a caller could edit a closing row without ever claiming to. An account
    // that reads as closed while carrying a balance is the one thing the
    // closure is meant to make impossible.
    final stored =
        await (_db.select(_db.entries)
              ..where((e) => e.id.equals(entry.id))
              ..limit(1))
            .getSingleOrNull();
    if (stored == null) return const Result.failed(ValidationError.notFound);
    if (stored.isClosing) {
      return const Result.failed(ValidationError.closingRowLocked);
    }
    // Rows behind a closure are settled and do not change. The closing row was
    // written for the balance that stood at that moment; alter any figure
    // behind it and the account reads as closed at a figure it never reached.
    // Rows written after the closure are ordinary and stay editable.
    if (_toEntry(stored).isSettledBy(await _closureGoverning(stored))) {
      return const Result.failed(ValidationError.accountClosed);
    }
    await (_db.update(_db.entries)..where((e) => e.id.equals(entry.id))).write(
      EntriesCompanion(
        currencyId: Value(entry.currencyId),
        amountMinor: Value(entry.amountMinor),
        direction: Value(entry.direction),
        occurredOn: Value(normalizeDate(entry.occurredOn)),
        note: Value(_blankToNull(entry.note)),
        imageName: Value(_blankToNull(entry.imageName)),
        updatedAt: Value(DateTime.now()),
      ),
    );
    return const Result.ok(null);
  }

  /// What moving an entry into [to] would record, without recording it.
  ///
  /// The move applies a rate, so the user is shown the figure it produces
  /// before it happens. The constitution's rule is that a rate is never applied
  /// *silently*, and a preview is what keeps this honest.
  Future<Result<int>> previewMove(
    Entry entry,
    Currency from,
    Currency to,
  ) async {
    if (entry.isClosing) {
      return const Result.failed(ValidationError.closingRowLocked);
    }
    // Not just the closing row: nothing behind a closure moves. The closure
    // says those currencies were brought to zero, and carrying an amount out of
    // one of them into another would make that false while the account still
    // claimed otherwise. Rows written after the line move freely.
    if (entry.isSettledBy(
      await lastClosedAt(
        entry.personId,
        currencyIds: CurrencyIds.familyOf(entry.currencyId),
      ),
    )) {
      return const Result.failed(ValidationError.accountClosed);
    }
    if (from.id == to.id) return Result.ok(entry.amountMinor);

    // Going home restores what was recorded rather than converting back. A
    // round trip across a rate that moved in between would otherwise hand back
    // a different number than the customer agreed to.
    if (entry.movedFromCurrencyId == to.id &&
        entry.movedFromAmountMinor != null) {
      return Result.ok(entry.movedFromAmountMinor!);
    }

    final conversion = Conversion(usdRatePivot: await usdRate());
    final converted = conversion.convert(entry.amountMinor, from: from, to: to);
    if (converted == null) {
      return const Result.failed(ValidationError.missingRate);
    }
    if (converted == 0) {
      return const Result.failed(ValidationError.amountVanishesInMove);
    }
    return Result.ok(converted);
  }

  /// Refiles one entry under another currency, converting it by value.
  ///
  /// The figure is *not* carried across unchanged. Minor units mean different
  /// things in different currencies — 1,000 old lira and 1,000 cents are not
  /// the same quantity of anything — so keeping the integer turned a thousand
  /// lira into ten dollars. What moves is the value, at the dollar rate on file
  /// and at the fixed 100:1 redenomination between the two lira.
  ///
  /// The amount before the move is kept, so moving a row back is a restoration
  /// of what was recorded and not a second conversion.
  ///
  /// Returns the amount now stored, in [currencyId]'s minor units.
  Future<Result<int>> moveEntryToCurrency(
    String entryId,
    String currencyId,
  ) async {
    final row =
        await (_db.select(_db.entries)
              ..where((e) => e.id.equals(entryId) & e.deletedAt.isNull())
              ..limit(1))
            .getSingleOrNull();
    if (row == null) return const Result.failed(ValidationError.notFound);
    if (row.currencyId == currencyId) return Result.ok(row.amountMinor);

    // A closing row belongs to the arithmetic of the account it closed. Moving
    // it would leave that account short of the amount that settled it.
    if (row.isClosing) {
      return const Result.failed(ValidationError.closingRowLocked);
    }
    if (_toEntry(row).isSettledBy(await _closureGoverning(row))) {
      return const Result.failed(ValidationError.accountClosed);
    }

    final currencies = {for (final c in await listCurrencies()) c.id: c};
    final from = currencies[row.currencyId];
    final to = currencies[currencyId];
    if (from == null || to == null) {
      return const Result.failed(ValidationError.notFound);
    }

    final entry = _toEntry(row);
    final preview = await previewMove(entry, from, to);
    final error = preview.errorOrNull;
    if (error != null) return Result.failed(error);
    final amount = preview.valueOrNull!;

    final origin = row.movedFromCurrencyId ?? row.currencyId;
    final returningHome = origin == currencyId;

    await (_db.update(_db.entries)..where((e) => e.id.equals(entryId))).write(
      EntriesCompanion(
        currencyId: Value(currencyId),
        amountMinor: Value(amount),
        // Home again: the row is where it was recorded, carrying what it was
        // recorded as, so nothing is left claiming it was moved.
        movedFromCurrencyId: Value(returningHome ? null : origin),
        movedFromAmountMinor: Value(
          returningHome ? null : (row.movedFromAmountMinor ?? row.amountMinor),
        ),
        updatedAt: Value(DateTime.now()),
      ),
    );
    return Result.ok(amount);
  }

  /// Redenominates every old-lira entry on an account into new lira.
  ///
  /// One hundred old lira **is** one new lira — a change of denomination, not
  /// an exchange rate — so this is the one bulk currency change in the app that
  /// consults no rate and can never be affected by one.
  ///
  /// Each row keeps what it was, in [Entry.movedFromCurrencyId] and
  /// [Entry.movedFromAmountMinor], so [restoreRedenominated] puts back exactly
  /// the figures that were recorded rather than dividing and multiplying back.
  ///
  /// Returns how many rows changed.
  Future<int> redenominateToNewLira(String personId) async {
    // Lira only, on both sides of the question: it rewrites lira rows, so a
    // closed *dollar* side is none of its business.
    if (await isClosed(personId, currencyIds: CurrencyIds.lira)) return 0;

    final entries = await listEntries(personId);
    var changed = 0;
    for (final entry in entries) {
      if (entry.currencyId != CurrencyIds.oldLira || entry.isClosing) continue;
      final result = await moveEntryToCurrency(entry.id, CurrencyIds.newLira);
      if (result.isOk) changed++;
    }
    return changed;
  }

  /// Puts redenominated rows back into old lira, at the amounts recorded.
  ///
  /// Only rows this app moved out of old lira — an entry the user typed in new
  /// lira was never old, and turning it into an old-lira figure would be an
  /// invention rather than a restoration.
  Future<int> restoreRedenominated(String personId) async {
    if (await isClosed(personId, currencyIds: CurrencyIds.lira)) return 0;

    final entries = await listEntries(personId);
    var changed = 0;
    for (final entry in entries) {
      if (entry.movedFromCurrencyId != CurrencyIds.oldLira) continue;
      final result = await moveEntryToCurrency(entry.id, CurrencyIds.oldLira);
      if (result.isOk) changed++;
    }
    return changed;
  }

  /// How many rows on this account could be redenominated, and how many could
  /// be put back — so a menu can offer only what would actually do something.
  Future<({int convertible, int restorable})> redenominationCounts(
    String personId,
  ) async {
    final entries = await listEntries(personId);
    return (
      convertible: entries
          .where((e) => e.currencyId == CurrencyIds.oldLira && !e.isClosing)
          .length,
      restorable: entries
          .where((e) => e.movedFromCurrencyId == CurrencyIds.oldLira)
          .length,
    );
  }

  // ---------------------------------------------------- closing and reopening

  /// Every closing row still active against a person.
  Future<List<Entry>> closingEntries(String personId) async {
    final rows =
        await (_db.select(_db.entries)..where(
              (e) =>
                  e.personId.equals(personId) &
                  e.deletedAt.isNull() &
                  e.isClosing.equals(true),
            ))
            .get();
    return rows.map(_toEntry).toList();
  }

  /// When one half of an account was last ruled off, or null if it never was.
  ///
  /// The line everything else is measured against: rows written before it are
  /// settled, rows written after it are live. See [Entry.isSettledBy].
  ///
  /// [currencyIds] scopes it to one family. Closing the lira side of an account
  /// draws a line under the lira and says nothing whatever about the dollars —
  /// the two halves are separate books that happen to share a name.
  Future<DateTime?> lastClosedAt(
    String personId, {
    required Set<String> currencyIds,
  }) async {
    final rows = (await closingEntries(
      personId,
    )).where((e) => currencyIds.contains(e.currencyId));
    if (rows.isEmpty) return null;
    return rows.map((e) => e.createdAt).reduce((a, b) => a.isAfter(b) ? a : b);
  }

  /// Whether this half of the account stands closed *now*.
  ///
  /// Closing is not permanent. Recording a movement reopens that half and the
  /// closing row stays exactly where it was drawn, so a half counts as closed
  /// only while nothing has been written in it since its newest closure. That
  /// keeps "closed" meaning what a shopkeeper means by it — settled, done with,
  /// nothing outstanding — rather than a state the app refuses to leave.
  Future<bool> isClosed(
    String personId, {
    required Set<String> currencyIds,
  }) async {
    final closedAt = await lastClosedAt(personId, currencyIds: currencyIds);
    if (closedAt == null) return false;

    final ids = currencyIds.toList();
    final after =
        await (_db.select(_db.entries)
              ..where(
                (e) =>
                    e.personId.equals(personId) &
                    e.deletedAt.isNull() &
                    e.isClosing.equals(false) &
                    e.currencyId.isIn(ids) &
                    e.createdAt.isBiggerThanValue(closedAt),
              )
              ..limit(1))
            .getSingleOrNull();
    return after == null;
  }

  /// The closure that governs one entry: the one drawn in its own currency
  /// family, and never the one drawn in the other half of the account.
  Future<DateTime?> _closureGoverning(EntryRow row) => lastClosedAt(
    row.personId,
    currencyIds: CurrencyIds.familyOf(row.currencyId),
  );

  /// Rules the account off: writes the row, or rows, that bring every currency
  /// on it to zero.
  ///
  /// A line under the account rather than a lock on it. Everything written
  /// before the line is settled and can no longer be edited, deleted or moved —
  /// the figure it settles at is the figure it keeps. Recording a new movement
  /// reopens the account and leaves the line exactly where it was drawn, so an
  /// account can be closed, reopened and closed again, each closure settling
  /// only what came after the last one.
  ///
  /// **Scoped to one half of the ledger.** Closing from the lira page settles
  /// the lira and leaves the dollars exactly as they were, still running, still
  /// on their own page. The two halves are separate books that happen to share
  /// a name, and an action taken on a page the dollars were never shown on must
  /// not touch them.
  ///
  /// One row per currency in [currencyIds] the person holds a balance in, each
  /// carrying the amount that settles that currency and pointing the opposite
  /// way. لك and عليك are never netted across currencies to produce a single
  /// figure (Principle III) — old and new lira in the red get one closing row
  /// each.
  ///
  /// A half already at zero still gets one marker row, because "closed" and
  /// "happens to be settled" are different states and the ledger has to be able
  /// to tell them apart.
  ///
  /// Nothing is erased. The history stays exactly as it was and the closure is
  /// one more row on top of it, which is why reopening is possible at all.
  Future<Result<void>> closeAccount(
    String personId, {
    required Set<String> currencyIds,
  }) async {
    // Already closed and nothing written since — there is nothing to settle.
    if (await isClosed(personId, currencyIds: currencyIds)) {
      return const Result.ok(null);
    }

    // This half's rows, closing rows included. Earlier closures already zeroed
    // what came before them, so summing the lot leaves exactly what has
    // accumulated since the last line — which is what this closure settles.
    final entries = await listEntries(personId);
    final byCurrency = <String, int>{};
    for (final entry in entries) {
      if (!currencyIds.contains(entry.currencyId)) continue;
      byCurrency.update(
        entry.currencyId,
        (total) => total + entry.signedMinor,
        ifAbsent: () => entry.signedMinor,
      );
    }
    byCurrency.removeWhere((_, total) => total == 0);

    final today = normalizeDate(DateTime.now());
    // The marker belongs to the half being closed, not to the app's default
    // currency — a marker in new lira would close the lira page instead of the
    // dollar one the user was looking at.
    final markerCurrency = byCurrency.isEmpty
        ? (currencyIds.contains(CurrencyIds.newLira)
              ? CurrencyIds.newLira
              : currencyIds.first)
        : null;

    await _db.batch((b) {
      if (markerCurrency != null) {
        // Nothing outstanding, so nothing to settle. The row exists to say the
        // account was closed, and carries no amount because none was needed.
        b.insert(
          _db.entries,
          EntriesCompanion.insert(
            personId: personId,
            currencyId: markerCurrency,
            amountMinor: 0,
            direction: EntryDirection.credit,
            occurredOn: today,
            isClosing: const Value(true),
          ),
        );
      }
      for (final entry in byCurrency.entries) {
        final outstanding = entry.value;
        b.insert(
          _db.entries,
          EntriesCompanion.insert(
            personId: personId,
            currencyId: entry.key,
            amountMinor: outstanding.abs(),
            // Points against the balance, which is what zeroes it: an account
            // showing لك is closed by a عليك of the same size.
            direction: outstanding > 0
                ? EntryDirection.debit
                : EntryDirection.credit,
            occurredOn: today,
            isClosing: const Value(true),
          ),
        );
      }
    });
    return const Result.ok(null);
  }

  // There is deliberately no `reopenAccount`. Closing is final; a method to
  // undo it would be the whole promise of the feature undone in one call, and
  // leaving one here unused is how it finds its way back into the UI.

  // -------------------------------------------------------- delete and undo

  /// Soft-deletes one entry, unless its account has been ruled off.
  ///
  /// Returns null when the account is closed. Deleting a row behind a closure
  /// would leave the closing row settling a balance that no longer exists —
  /// the account would read as closed at zero while holding whatever the
  /// deleted row had cancelled.
  Future<DeletionToken?> deleteEntry(String entryId) async {
    final row =
        await (_db.select(_db.entries)
              ..where((e) => e.id.equals(entryId))
              ..limit(1))
            .getSingleOrNull();
    if (row == null) return null;
    if (_toEntry(row).isSettledBy(await _closureGoverning(row))) {
      return null;
    }

    final stamp = DateTime.now();
    final batch = _uuid.v4();
    await (_db.update(_db.entries)..where((e) => e.id.equals(entryId))).write(
      EntriesCompanion(
        deletedAt: Value(stamp),
        deletionBatch: Value(batch),
        updatedAt: Value(stamp),
      ),
    );
    return DeletionToken(batch);
  }

  /// Soft-deletes several entries as one batch, so a single undo puts back
  /// exactly the set that went.
  ///
  /// Rows that cannot be deleted one at a time cannot be deleted in a group
  /// either: closing rows, and anything on an account that has been ruled off.
  /// Those are skipped rather than failing the whole batch — the user selected
  /// a range and asked for what could be done with it, and refusing eleven
  /// deletions because the twelfth is a closing row helps nobody. The caller
  /// compares the counts and says how many actually went.
  ///
  /// Returns null when nothing in [entryIds] was eligible.
  Future<DeletionToken?> deleteEntries(Iterable<String> entryIds) async {
    final ids = entryIds.toList();
    if (ids.isEmpty) return null;

    final rows = await (_db.select(
      _db.entries,
    )..where((e) => e.id.isIn(ids) & e.deletedAt.isNull())).get();

    // Where the line was drawn, per account *and per half* — a lira row is not
    // settled by a closure drawn on the dollar page. Looked up once per pair
    // rather than once per row.
    final closedAt = <String, DateTime?>{};
    final deletable = <String>[];
    for (final row in rows) {
      final family = CurrencyIds.familyOf(row.currencyId);
      final key = '${row.personId}|${family.first}';
      if (!closedAt.containsKey(key)) {
        closedAt[key] = await lastClosedAt(row.personId, currencyIds: family);
      }
      if (_toEntry(row).isSettledBy(closedAt[key])) continue;
      deletable.add(row.id);
    }
    if (deletable.isEmpty) return null;

    final stamp = DateTime.now();
    final batch = _uuid.v4();
    await (_db.update(_db.entries)..where((e) => e.id.isIn(deletable))).write(
      EntriesCompanion(
        deletedAt: Value(stamp),
        deletionBatch: Value(batch),
        updatedAt: Value(stamp),
      ),
    );
    return DeletionToken(batch);
  }

  /// Soft-deletes the person and every entry still active against them, all
  /// tagged with one batch id so undo restores exactly that set.
  ///
  /// Entries the user deleted individually and earlier carry a different batch
  /// and are deliberately NOT restored by undoing this (FR-011a).
  Future<DeletionToken> deletePerson(String personId) async {
    final stamp = DateTime.now();
    final batch = _uuid.v4();
    await _db.transaction(() async {
      await (_db.update(_db.entries)
            ..where((e) => e.personId.equals(personId) & e.deletedAt.isNull()))
          .write(
            EntriesCompanion(
              deletedAt: Value(stamp),
              deletionBatch: Value(batch),
              updatedAt: Value(stamp),
            ),
          );
      await (_db.update(_db.people)..where((t) => t.id.equals(personId))).write(
        PeopleCompanion(
          deletedAt: Value(stamp),
          deletionBatch: Value(batch),
          updatedAt: Value(stamp),
        ),
      );
    });
    return DeletionToken(batch);
  }

  /// Soft-deletes one page's side of an account: its entries in [currencyIds],
  /// and the account itself only if nothing is left of it anywhere.
  ///
  /// The two pages are two halves of one account, and a row on the lira page
  /// stands for the lira half of it. Deleting that row used to take the dollars
  /// with it — rows disappearing from a page that was never on screen, on the
  /// strength of a confirmation that never mentioned them.
  ///
  /// The account outlives the half that was deleted for as long as the other
  /// half has anything in it. It is removed only when there is nothing left
  /// under it at all, because an account with no rows on either page is not
  /// something the user asked to keep.
  ///
  /// Closing rows are per-currency, so the half that goes takes its own closing
  /// row with it and the other half stays settled by its own. Whole closed
  /// accounts are still deleted through [deletePerson]: see the caller, which
  /// refuses to carve one up for the same reason [deleteEntry] refuses to
  /// delete a single row from one.
  ///
  /// One batch id covers the entries and, when it goes, the person — so undo
  /// restores exactly this set and nothing deleted before it.
  Future<DeletionToken> deletePersonEntries(
    String personId, {
    required Set<String> currencyIds,
  }) async {
    final stamp = DateTime.now();
    final batch = _uuid.v4();
    final ids = currencyIds.toList();

    await _db.transaction(() async {
      await (_db.update(_db.entries)..where(
            (e) =>
                e.personId.equals(personId) &
                e.deletedAt.isNull() &
                e.currencyId.isIn(ids),
          ))
          .write(
            EntriesCompanion(
              deletedAt: Value(stamp),
              deletionBatch: Value(batch),
              updatedAt: Value(stamp),
            ),
          );

      final remaining =
          await (_db.select(_db.entries)
                ..where(
                  (e) => e.personId.equals(personId) & e.deletedAt.isNull(),
                )
                ..limit(1))
              .getSingleOrNull();
      if (remaining != null) return;

      await (_db.update(_db.people)..where((t) => t.id.equals(personId))).write(
        PeopleCompanion(
          deletedAt: Value(stamp),
          deletionBatch: Value(batch),
          updatedAt: Value(stamp),
        ),
      );
    });

    return DeletionToken(batch);
  }

  /// Clears the deletion on exactly the rows carrying [token]'s batch id.
  ///
  /// Calling it twice is harmless. There is deliberately no method to browse
  /// soft-deleted rows: FR-011b puts that out of scope, and leaving it out of
  /// the repository stops it drifting in.
  Future<void> undoDelete(DeletionToken token) async {
    await _db.transaction(() async {
      await (_db.update(
        _db.people,
      )..where((t) => t.deletionBatch.equals(token.batchId))).write(
        const PeopleCompanion(
          deletedAt: Value(null),
          deletionBatch: Value(null),
        ),
      );
      await (_db.update(
        _db.entries,
      )..where((e) => e.deletionBatch.equals(token.batchId))).write(
        const EntriesCompanion(
          deletedAt: Value(null),
          deletionBatch: Value(null),
        ),
      );
    });
  }

  // --------------------------------------------------------------- settings

  Future<String?> _setting(String key) async {
    final row =
        await (_db.select(_db.settings)
              ..where((s) => s.key.equals(key))
              ..limit(1))
            .getSingleOrNull();
    return row?.value;
  }

  Future<void> _putSetting(String key, String? value) async {
    await _db
        .into(_db.settings)
        .insertOnConflictUpdate(
          SettingsCompanion.insert(
            key: key,
            value: Value(value),
            updatedAt: Value(DateTime.now()),
          ),
        );
  }

  /// How many entries this ledger has ever recorded. See
  /// [SettingKeys.entriesCreated].
  Future<int> entriesCreated() async {
    final raw = await _setting(SettingKeys.entriesCreated);
    return int.tryParse(raw ?? '') ?? 0;
  }

  /// Raises the lifetime count, never lowers it.
  ///
  /// Takes the larger of the two so restoring an older backup cannot buy back
  /// allowance that has already been used.
  Future<void> raiseEntriesCreated(int value) async {
    final current = await entriesCreated();
    if (value <= current) return;
    await _putSetting(SettingKeys.entriesCreated, '$value');
  }

  Future<DateTime?> lastBackupAt() async {
    final raw = await _setting(SettingKeys.lastBackupAt);
    return raw == null ? null : DateTime.tryParse(raw);
  }

  Future<void> setLastBackupAt(DateTime when) =>
      _putSetting(SettingKeys.lastBackupAt, when.toIso8601String());

  /// How often the app backs itself up. See [BackupCadence].
  Future<BackupCadence> backupCadence() async =>
      BackupCadence.parse(await _setting(SettingKeys.backupCadence));

  Future<void> setBackupCadence(BackupCadence cadence) =>
      _putSetting(SettingKeys.backupCadence, cadence.name);

  /// When an automatic backup was last tried, whether or not it worked. See
  /// [SettingKeys.backupAttemptedAt].
  Future<DateTime?> lastBackupAttemptAt() async {
    final raw = await _setting(SettingKeys.backupAttemptedAt);
    return raw == null ? null : DateTime.tryParse(raw);
  }

  Future<void> setLastBackupAttemptAt(DateTime when) =>
      _putSetting(SettingKeys.backupAttemptedAt, when.toIso8601String());

  // --------------------------------------------------------------- licensing

  /// Remembered across launches, because verifying is cheap but not free and
  /// [addEntry] asks on every single write.
  ///
  /// Only a *successful* verification is cached. A copy that is not activated
  /// is re-checked each time, so entering a key takes effect immediately
  /// instead of after a restart.
  bool _activated = false;

  /// This ledger's subscription number, made on first use and never changed.
  ///
  /// A UUID rather than anything derived from the phone: it has to survive
  /// being carried into a backup and restored onto different hardware, because
  /// that is exactly the journey a customer's licence has to make when he
  /// replaces his phone.
  Future<String> licenceId() async {
    final existing = await _setting(SettingKeys.licenceAccountId);
    if (existing != null && existing.isNotEmpty) return existing;

    final created = _uuid.v4();
    await _putSetting(SettingKeys.licenceAccountId, created);
    return created;
  }

  /// Whether this ledger has been activated.
  ///
  /// The key is verified against the subscription number rather than trusted as
  /// a stored "yes". A bare flag would be a one-character edit away for anyone
  /// who opened the database file; a signature cannot be produced without the
  /// private key.
  Future<bool> isActivated() async {
    if (_activated) return true;
    final key = await _setting(SettingKeys.licenceKey);
    if (key == null || key.isEmpty) return false;
    return _activated = await Licence.verify(
      key: key,
      licenceId: await licenceId(),
    );
  }

  /// Whether writes are refused: out of free entries, and not activated.
  Future<bool> isReadOnly() async {
    if (await entriesCreated() < Limits.freeEntries) return false;
    return !await isActivated();
  }

  /// The Google address connected for Drive, or null. See
  /// [SettingKeys.driveEmail].
  Future<String?> driveEmail() async {
    final value = await _setting(SettingKeys.driveEmail);
    return (value == null || value.isEmpty) ? null : value;
  }

  Future<void> setDriveEmail(String? email) =>
      _putSetting(SettingKeys.driveEmail, email ?? '');

  /// A subscription number this ledger replaced, still to be reported once.
  /// See [SettingKeys.replacedLicenceId].
  Future<String?> replacedLicenceId() async {
    final value = await _setting(SettingKeys.replacedLicenceId);
    return (value == null || value.isEmpty) ? null : value;
  }

  Future<void> setReplacedLicenceId(String? id) =>
      _putSetting(SettingKeys.replacedLicenceId, id ?? '');

  /// When this copy last reported itself to the panel. See `InstallPing`.
  Future<DateTime?> lastPingAt() async {
    final raw = await _setting(SettingKeys.lastPingAt);
    return raw == null ? null : DateTime.tryParse(raw);
  }

  Future<void> setLastPingAt(DateTime when) =>
      _putSetting(SettingKeys.lastPingAt, when.toIso8601String());

  /// Whether a key is stored that does not match this ledger.
  ///
  /// Means somebody pasted a key issued for a different subscription — not the
  /// new-phone case, which now works on its own.
  Future<bool> hasMismatchedKey() async {
    final key = await _setting(SettingKeys.licenceKey);
    if (key == null || key.isEmpty) return false;
    return !await isActivated();
  }

  /// Stores an activation key, if it is one. False leaves the old key alone.
  Future<bool> activate(String key) async {
    if (!await Licence.verify(key: key, licenceId: await licenceId())) {
      return false;
    }
    await _putSetting(
      SettingKeys.licenceKey,
      key.replaceAll(RegExp(r'\s'), ''),
    );
    _activated = true;
    return true;
  }

  /// Whether a backup is still owed to Drive. See
  /// [SettingKeys.driveUploadPending].
  Future<bool> driveUploadPending() async =>
      await _setting(SettingKeys.driveUploadPending) == '1';

  Future<void> setDriveUploadPending(bool pending) =>
      _putSetting(SettingKeys.driveUploadPending, pending ? '1' : '0');

  /// The currency the ledger is summarised in.
  ///
  /// Falls back to the new lira explicitly rather than to "whatever sorts
  /// first" — the new lira is the product's primary currency, and defaulting to
  /// the dollar would show a total that excludes both lira until a rate exists.
  Future<Currency> displayCurrency() async {
    final id = await _setting(SettingKeys.displayCurrency);
    final all = await listCurrencies();
    Currency fallback() => all.firstWhere(
      (c) => c.id == CurrencyIds.newLira,
      orElse: () => all.firstWhere((c) => c.isDefault, orElse: () => all.first),
    );
    if (id == null) return fallback();
    return all.firstWhere((c) => c.id == id, orElse: fallback);
  }

  Future<void> setDisplayCurrency(String currencyId) =>
      _putSetting(SettingKeys.displayCurrency, currencyId);

  /// Hundredths of a new lira per US dollar, or null if unset.
  ///
  /// Never defaulted or inferred: a guessed rate would misstate what a customer
  /// owes (Principle IV).
  Future<int?> usdRate() async {
    final raw = await _setting(SettingKeys.usdRate);
    if (raw == null) return null;
    final value = int.tryParse(raw);
    return (value != null && value > 0) ? value : null;
  }

  Future<DateTime?> usdRateUpdatedAt() async {
    final raw = await _setting(SettingKeys.usdRateUpdatedAt);
    return raw == null ? null : DateTime.tryParse(raw);
  }

  Future<String?> usdRateSource() => _setting(SettingKeys.usdRateSource);

  Future<void> setUsdRate(
    int? ratePivot, {
    String source = 'manual',
    DateTime? at,
  }) async {
    final valid = ratePivot != null && ratePivot > 0;
    await _putSetting(SettingKeys.usdRate, valid ? '$ratePivot' : null);
    await _putSetting(
      SettingKeys.usdRateUpdatedAt,
      valid ? (at ?? DateTime.now()).toIso8601String() : null,
    );
    await _putSetting(SettingKeys.usdRateSource, valid ? source : null);
  }

  /// Pins an account to the top of the ledger, or releases it.
  ///
  /// Stamped with the moment rather than a flag, so several pinned accounts
  /// keep a sensible order among themselves.
  Future<void> setPinned(String personId, bool pinned) async {
    await (_db.update(_db.people)..where((t) => t.id.equals(personId))).write(
      PeopleCompanion(
        pinnedAt: Value(pinned ? DateTime.now() : null),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  /// The saved theme preference as raw text, or null to follow the device.
  ///
  /// Deliberately a `String` and not Flutter's `ThemeMode`: this layer has no
  /// dependency on the widget library and should not grow one for a
  /// preference. The UI maps it.
  Future<String?> themeMode() => _setting(SettingKeys.themeMode);

  /// Passing null clears the preference, which means "follow the device".
  Future<void> setThemeMode(String? mode) =>
      _putSetting(SettingKeys.themeMode, mode);

  /// Whether the stored rate is older than a day, or absent.
  ///
  /// Used to decide whether to refresh on launch. A stale rate is still shown —
  /// it is never discarded just for being old.
  Future<bool> usdRateIsStale() async {
    if (await usdRate() == null) return true;
    final at = await usdRateUpdatedAt();
    if (at == null) return true;
    return DateTime.now().difference(at) >= const Duration(hours: 24);
  }

  /// Every currency's totals expressed in [display], plus any currency left out
  /// because no rate exists for it.
  Future<ConvertedTotals> convertedTotals(Currency display) async {
    final totals = await currencyTotals();
    final conversion = Conversion(usdRatePivot: await usdRate());

    var owedTo = 0;
    var owedBy = 0;
    final excluded = <CurrencyTotals>[];

    for (final total in totals) {
      final to = conversion.convert(
        total.owedToUserMinor,
        from: total.currency,
        to: display,
      );
      final by = conversion.convert(
        total.owedByUserMinor,
        from: total.currency,
        to: display,
      );
      if (to == null || by == null) {
        // No rate: shown separately rather than dropped or assumed zero.
        excluded.add(total);
        continue;
      }
      owedTo += to;
      owedBy += by;
    }

    return ConvertedTotals(
      displayCurrency: display,
      owedToUserMinor: owedTo,
      owedByUserMinor: owedBy,
      excluded: excluded,
      rateLabel: conversion.rateLabel(display),
    );
  }

  static String? _blankToNull(String? value) {
    final trimmed = value?.trim();
    return (trimmed == null || trimmed.isEmpty) ? null : trimmed;
  }
}

final databaseProvider = Provider<AppDatabase>((ref) {
  final db = AppDatabase();
  ref.onDispose(db.close);
  return db;
});

final ledgerRepositoryProvider = Provider<LedgerRepository>(
  (ref) => LedgerRepository(ref.watch(databaseProvider)),
);

/// Invalidated after any write so balances and totals refresh immediately
/// (FR-017).
final peopleProvider = FutureProvider<List<PersonSummary>>(
  (ref) => ref.watch(ledgerRepositoryProvider).listPeople(),
);

/// The free allowance and whether this copy is activated.
///
/// Watched rather than read once, so entering a key lights the app back up
/// without a restart.
final licenceProvider = FutureProvider<LicenceStatus>((ref) async {
  final repository = ref.watch(ledgerRepositoryProvider);
  final activated = await repository.isActivated();
  return LicenceStatus(
    used: await repository.entriesCreated(),
    activated: activated,
    mismatchedKey: activated ? false : await repository.hasMismatchedKey(),
  );
});

final currencyTotalsProvider = FutureProvider<List<CurrencyTotals>>(
  (ref) => ref.watch(ledgerRepositoryProvider).currencyTotals(),
);

final currenciesProvider = FutureProvider<List<Currency>>(
  (ref) => ref.watch(ledgerRepositoryProvider).listCurrencies(),
);

final entriesProvider = FutureProvider.family<List<Entry>, String>(
  (ref, personId) => ref.watch(ledgerRepositoryProvider).listEntries(personId),
);

/// Notes offered as suggestions while an entry note is being typed.
final recentNotesProvider = FutureProvider<List<String>>(
  (ref) => ref.watch(ledgerRepositoryProvider).recentNotes(),
);

/// Which denomination the lira page is expressed in.
///
/// A view preference, not a stored setting: the user flips between new and old
/// lira to read the same balances two ways. Nothing is converted in storage —
/// entries keep the denomination they were recorded in (Principle IV).
final liraDisplayProvider = StateProvider<String>((ref) => CurrencyIds.newLira);

/// The currency the ledger is summarised in, from settings.
final displayCurrencyProvider = FutureProvider<Currency>(
  (ref) => ref.watch(ledgerRepositoryProvider).displayCurrency(),
);

final usdRateProvider = FutureProvider<int?>(
  (ref) => ref.watch(ledgerRepositoryProvider).usdRate(),
);

final usdRateUpdatedAtProvider = FutureProvider<DateTime?>(
  (ref) => ref.watch(ledgerRepositoryProvider).usdRateUpdatedAt(),
);

final rateServiceProvider = Provider<RateService>((ref) {
  final service = RateService();
  ref.onDispose(service.dispose);
  return service;
});

/// Outcome of a rate refresh, for the UI to report.
sealed class RateRefreshResult {
  const RateRefreshResult();
}

class RateRefreshed extends RateRefreshResult {
  const RateRefreshed(this.ratePivot, {this.previousPivot});

  final int ratePivot;

  /// What the rate was before this refresh, or null if none was stored yet.
  ///
  /// Carried so the UI can say which way the dollar moved. "The rate is now
  /// 132.50" answers a question nobody asked; "up from 131.00" is the thing a
  /// shopkeeper actually wants to know, because it tells him whether to reprice.
  final int? previousPivot;

  String get label => (ratePivot / 100).toStringAsFixed(2);
  String? get previousLabel =>
      previousPivot == null ? null : (previousPivot! / 100).toStringAsFixed(2);

  /// How far it moved, in hundredths of a new lira. Null on a first fetch.
  int? get changePivot =>
      previousPivot == null ? null : ratePivot - previousPivot!;

  /// True when the dollar cost more than it did before.
  bool get isRise => (changePivot ?? 0) > 0;
}

class RateUnchanged extends RateRefreshResult {
  const RateUnchanged([this.ratePivot]);

  /// The rate that is still in force, so "unchanged" can say unchanged *at
  /// what*. Being told nothing moved, without being told the number, leaves
  /// the user to go and look it up anyway.
  final int? ratePivot;

  String? get label =>
      ratePivot == null ? null : (ratePivot! / 100).toStringAsFixed(2);
}

class RateRefreshFailed extends RateRefreshResult {
  const RateRefreshFailed(this.message);
  final String message;
}

/// Fetches the USD rate and stores it.
///
/// Every failure is swallowed into a result rather than thrown: the ledger must
/// keep working with no network (Principle I), so a failed lookup is
/// information, not an error state.
class RateRefresher {
  RateRefresher(this._repo, this._service);

  final LedgerRepository _repo;
  final RateService _service;

  Future<RateRefreshResult> refresh({bool onlyIfStale = false}) async {
    try {
      if (onlyIfStale && !await _repo.usdRateIsStale()) {
        return RateUnchanged(await _repo.usdRate());
      }
      final fetched = await _service.fetchUsdRate();
      final previous = await _repo.usdRate();
      // The buy rate: what an exchanger pays for dollars, so a dollar balance
      // is valued at what it would actually realise.
      await _repo.setUsdRate(
        fetched.buyPivot,
        source: RateService.source,
        at: fetched.fetchedAt,
      );
      if (previous == fetched.buyPivot) return RateUnchanged(previous);
      return RateRefreshed(fetched.buyPivot, previousPivot: previous);
    } on RateFetchException catch (e) {
      return RateRefreshFailed(e.message);
    } catch (_) {
      return const RateRefreshFailed('تعذر تحديث سعر الدولار');
    }
  }
}

final rateRefresherProvider = Provider<RateRefresher>(
  (ref) => RateRefresher(
    ref.watch(ledgerRepositoryProvider),
    ref.watch(rateServiceProvider),
  ),
);

/// Totals expressed in a chosen currency. Pass null to use the saved one.
final convertedTotalsProvider = FutureProvider.family<ConvertedTotals, String?>(
  (ref, currencyId) async {
    final repo = ref.watch(ledgerRepositoryProvider);
    final currencies = await repo.listCurrencies();
    final display = currencyId == null
        ? await repo.displayCurrency()
        : currencies.firstWhere(
            (c) => c.id == currencyId,
            orElse: () => currencies.first,
          );
    return repo.convertedTotals(display);
  },
);
