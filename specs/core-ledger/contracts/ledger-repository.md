# Contract: Ledger Repository

**Feature**: `core-ledger` | **Date**: 2026-07-29

This app exposes no network API. Its meaningful internal contract is the
repository the UI talks to — the single boundary through which ledger data is
read and written. Pinning it here means the UI and the storage layer can be
built and tested against the same agreed shape.

Everything below is enforced by tests. The repository is the only place that
touches the database; no screen issues a query.

---

## Types

```
enum EntryDirection { credit, debit }   // credit = لك, debit = عليك

Money            { int minor; Currency currency; }
Currency         { String id; String name; String code; int decimalPlaces; }
Person           { String id; String name; String? phone; String? note; }
Entry            { String id; String personId; String currencyId;
                   int amountMinor; EntryDirection direction;
                   DateTime occurredOn; String? note; }

PersonBalance    { Currency currency; int signedMinor; }
                 // > 0 لك, < 0 عليك, 0 settled

PersonSummary    { Person person; List<PersonBalance> balances;
                   int entryCount; DateTime? lastActivity; }

CurrencyTotals   { Currency currency; int owedToUserMinor;   // لك, >= 0
                                      int owedByUserMinor; } // عليك, >= 0

DeletionToken    { String batchId; }   // opaque handle for undo
```

`CurrencyTotals` deliberately has **no** `net` field. Principle III is enforced
by the type: there is nowhere for a combined figure to live.

---

## Reads

### `Future<List<PersonSummary>> listPeople()`

Every non-deleted person, each with one entry per currency they hold a non-zero
balance in, ordered by last activity descending.

- A person with no entries returns an **empty** `balances` list, not a zero
  balance per currency (FR-005, and the "one currency only" edge case).
- Never returns soft-deleted people or counts soft-deleted entries.
- One element per person — never one per person-currency pair (FR-014a).

### `Future<List<CurrencyTotals>> currencyTotals()`

One element per currency in which any non-zero balance exists.

- Both figures are non-negative and independent (FR-013).
- A currency with no activity is omitted rather than returned as zeroes.
- No element spans currencies; no method returns a cross-currency sum (FR-015).

### `Future<List<Entry>> listEntries(String personId)`

That person's non-deleted entries, newest `occurredOn` first, ties broken by
`createdAt` descending.

- Returns entries only. It does **not** compute a running balance — that belongs
  to the statement feature (FR-009b).

### `Future<List<Currency>> listCurrencies()`

The seeded currencies in `sortOrder`, default first.

---

## Writes

### `Future<Person> addPerson({required String name, String? phone, String? note})`

- Trims `name`; rejects empty with `ValidationError.emptyName`.
- Does **not** check for an existing person with the same name (FR-003).

### `Future<void> updatePerson(Person person)`

Refreshes `updatedAt`. Same name rules as `addPerson`.

### `Future<Entry> addEntry({ required String personId, required String currencyId, required int amountMinor, required EntryDirection direction, required DateTime occurredOn, String? note })`

- Rejects `amountMinor <= 0` with `ValidationError.nonPositiveAmount` (FR-007).
- `occurredOn` is normalised to midnight UTC before storage.
- Accepts dates in the past and the future unchanged; never substitutes today.

### `Future<void> updateEntry(Entry entry)`

Same validation as `addEntry`. Refreshes `updatedAt`.

---

## Deletion and undo

### `Future<DeletionToken> deleteEntry(String entryId)`

Soft-deletes one entry and returns a token.

### `Future<DeletionToken> deletePerson(String personId)`

Soft-deletes the person **and all of their currently-active entries** in one
transaction, all tagged with the same generated batch id.

- Entries already soft-deleted earlier carry a different batch and are **not**
  restored by a later undo of the person.

### `Future<void> undoDelete(DeletionToken token)`

Clears `deletedAt` on exactly the rows carrying that batch id, restoring the
prior state precisely (FR-011a).

- Calling it twice is harmless.
- There is no method to list or browse soft-deleted rows — FR-011b puts that out
  of scope, and omitting it from the contract prevents it drifting in.

### `Future<int> countEntriesFor(String personId)`

Number of active entries, so the delete confirmation can state how many will be
removed (FR-010).

---

## Amount parsing

Not part of the repository, but part of the contract between the input field and
storage.

### `int? parseAmount(String input, {required int decimalPlaces})`

- Accepts Latin `0-9`, Eastern-Arabic `٠-٩`, and Persian `۰-۹` digits.
- Accepts `.` and the Arabic decimal separator `٫`; ignores thousands
  separators.
- Returns minor units, or `null` if the input is not a valid positive amount.
- **When `decimalPlaces == 0`, input containing a fractional part returns
  `null`** — it is rejected, never rounded (FR-021b).

### `String formatAmount(int minor, Currency currency)`

Groups thousands, renders exactly `currency.decimalPlaces` decimals, and never
abbreviates (the "very large amounts" edge case forbids losing digits).

---

## Invariants the tests must assert

1. No method returns a value combining لك and عليك.
2. No method returns a value combining two currencies.
3. `amountMinor` is positive in every stored row.
4. Every read excludes rows with a non-null `deletedAt`.
5. `undoDelete` restores balances to exactly their pre-deletion values.
6. Amounts entered in Eastern-Arabic digits produce identical results to Latin.
7. No method consults the system clock to compute a balance.
