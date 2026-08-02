# Phase 0 Research: Core Ledger

**Feature**: `core-ledger` | **Date**: 2026-07-29

Every decision below is constrained by the constitution v1.0.0. Where a
constitutional principle forces the answer, that is stated rather than
re-argued.

---

## 1. Local storage engine

**Decision**: SQLite via `drift`, with `sqlite3_flutter_libs` supplying the
native library and `path_provider` locating the database file.

**Rationale**: The constitution mandates SQLite (Technology Constraints) and
migrations for schema changes. Drift generates typed Dart from table
definitions, supports migrations explicitly, and — decisive here — lets balance
aggregation run as SQL rather than by loading every entry into memory, which
SC-004 requires at 2,000 entries on low-end hardware.

**Alternatives considered**:

- `sqflite` — raw SQL strings, no compile-time checking of column names. On a
  ledger where a wrong column silently produces a wrong balance, that is the
  wrong trade.
- Hive / Isar — fast, but document stores make per-currency `SUM … GROUP BY`
  aggregation manual, and Isar's future has been uncertain.
- Plain files / JSON — cannot satisfy SC-004 and offers no migration story.

---

## 2. Representing money

**Decision**: Store `amount_minor` as a 64-bit integer, plus a per-currency
`decimal_places`. New lira and old lira use 0 decimal places (minor unit = the
lira itself); USD uses 2.

**Rationale**: Principle II forbids floating point for money. Clarification Q1
fixed the decimal places. With 0 decimal places the stored integer *is* the
whole-lira amount, so no scaling is applied for the two lira currencies.

**Range check** — this matters and was verified, not assumed:

- Dart's `int` on Android/ARM is a true 64-bit signed integer.
- SQLite's `INTEGER` column is up to 8 bytes signed.
- Max is 9,223,372,036,854,775,807.
- The spec's edge case requires a total of at least 999,999,999,999 — about
  nine million times smaller than the limit. Even in old lira at 0 decimals
  there is no overflow risk.
- Note for the future: Dart's `int` on **web** is a 53-bit double and would
  break this. The constitution scopes us to Android, and web must not be added
  without revisiting this.

**Alternatives considered**:

- `double` — rejected by Principle II. `0.1 + 0.2 != 0.3` in a ledger is exactly
  the silent corruption the constitution exists to prevent.
- `Decimal` package — arbitrary precision, but adds a dependency and serialises
  as text, reintroducing the incumbent's "amounts as TEXT" defect.
- A single global minor-unit scale (e.g. always ×100) — would force the user to
  think in piastres that do not circulate, and would make every lira amount 100×
  larger than what they typed.

---

## 3. Direction (لك / عليك)

**Decision**: An explicit `direction` column storing an enum index, with
`amount_minor` always positive.

**Rationale**: FR-008 requires direction as an explicit property, not the sign
of the amount. Balance is then
`SUM(CASE WHEN direction = credit THEN amount ELSE -amount END)`.

Keeping the amount positive also makes FR-007 (reject zero or negative) a simple
storage-level invariant rather than a rule that has to distinguish "negative
because it is عليك" from "negative because the user typed a minus".

**Alternatives considered**: a signed amount — rejected by FR-008, and it makes
the "reject negative input" validation ambiguous.

---

## 4. Dates

**Decision**: Two distinct columns — `occurred_on` (the business date the user
picked) and `created_at` (when the record was written), both real date/time
values, stored by Drift as integer epoch values.

**Rationale**: FR-023 requires the transaction date be kept separately from the
record's creation time, and Principle II forbids formatted date strings. The
incumbent stored `dd-MM-yyyy` TEXT and re-parsed it with `substr()` on every
query — unindexable and locale-fragile.

`occurred_on` is a calendar date with no meaningful time component; it is stored
normalised to midnight UTC so that a device timezone change cannot shift an
entry onto a different day. This directly serves the "device date changed" edge
case: balances are sums over stored values and never consult the clock.

---

## 5. Identity and soft deletion

**Decision**: `TEXT` primary keys holding UUID v4, generated client-side, plus
`created_at`, `updated_at`, and nullable `deleted_at` on every table.

**Rationale**: Principle II mandates all of this, explicitly so that sync can be
added later without a migration on existing user data. FR-025 restates it in
user terms.

Soft deletion also gives FR-011a's undo almost for free: deleting sets
`deleted_at`, undo clears it. Restoring a person and their entries is one
`UPDATE` per table filtered by the deletion timestamp.

**Alternative considered**: autoincrement integer keys — simpler, but two
devices would both create id 1 for different people, and retrofitting UUIDs onto
a populated ledger is the migration the constitution warns against.

---

## 6. Undo mechanics

**Decision**: On delete, stamp `deleted_at` with a single timestamp shared by the
person and all of their entries in one transaction. The undo action clears
`deleted_at` for exactly the rows carrying that timestamp.

**Rationale**: FR-011a requires that undoing a person restores *the entries
removed with them*, and no others. Tagging the cascade with one timestamp
identifies that set precisely, without a separate "deletion batch" table. Entries
the user had deleted individually and earlier keep their own timestamps and stay
deleted.

**Alternative considered**: keeping the deleted rows in memory and re-inserting
on undo — loses the data if the process dies between delete and undo, and
duplicates rows if the write partially succeeded.

---

## 7. Balance computation

**Decision**: Balances are always derived by SQL aggregation, never stored.
Grouping is by `(person, currency)`.

**Rationale**: FR-012 forbids a stored balance. Principle III forbids netting
لك against عليك into one headline number; the query therefore produces, per
currency, a `credit` sum and a `debit` sum as separate columns, and the two
totals are surfaced separately all the way to the UI.

A signed per-person balance is still computed for the person row, which FR-014a
allows — but the direction is rendered as an explicit label, never left implied
by a minus sign.

---

## 8. State management

**Decision**: `flutter_riverpod`, with the database exposed as a provider and
screens watching query results.

**Rationale**: FR-017 requires balances to update immediately after any change.
Riverpod's invalidation makes that explicit and testable, and the database can
be swapped for an in-memory one in tests by overriding a single provider.

**Alternatives considered**: `setState` — cannot propagate a change in the entry
editor to the totals header two screens up. BLoC — more ceremony than a
five-screen offline app needs.

---

## 9. Arabic input and layout

**Decision**: Force `Directionality.rtl` app-wide via `MaterialApp.locale: ar`
with `flutter_localizations`. Normalise Eastern-Arabic (٠-٩) and Persian (۰-۹)
digits plus the Arabic decimal separator (٫) to ASCII before parsing.

**Rationale**: FR-027, FR-028. Persian digits are included because several Arabic
keyboards on Android emit them; excluding them would reject input that looks
correct to the user.

**Constraint discovered in the existing codebase**: `package:intl` exports its
own `TextDirection` class which shadows Flutter's and produces a compile error on
`TextDirection.rtl`. Import `intl` narrowly (`show DateFormat`). This is recorded
because it already cost time once in the earlier scaffold.

Digit *rendering* stays Latin for now. FR-028 covers input only, and rendering
Eastern-Arabic numerals is a display preference better decided with a real user
than guessed here.

---

## 10. Build environment risk (carried forward)

**Decision**: Set `PUB_CACHE` to a space-free path permanently before adding
this feature's dependencies.

**Rationale**: This is not theoretical. `path_provider` pulls in `objective_c`,
whose native-assets build hook does not quote paths, and the profile path is
`C:\Users\Yazan Ad\`. The scaffold hit this and failed with
`'C:\Users\Yazan' is not recognized`. The current empty app does not depend on
`path_provider`, so the bug is dormant — adding the storage layer wakes it.

Mitigation, run once: `setx PUB_CACHE C:\pubcache`

Also carried forward and already in the repository, per the constitution's
Technology Constraints, which forbids reverting them:

- Gradle heap capped at 2 GB (machine has 7.7 GB; the template's 8 GB killed the
  daemon).
- Aliyun mirrors ahead of `google()`, plus the local file repo at
  `C:\localmaven` for artifacts Gradle's HTTP client cannot finish downloading.
- Builds must not run through a junction path; Gradle deadlocks against itself.

---

## 11. Currency seeding

**Decision**: Seed three currencies on first database creation, with stable
UUIDs so that a future sync does not create duplicates across devices.

| Currency | Arabic label | Decimals | Default |
|---|---|---|---|
| New Syrian lira | ليرة سورية جديدة | 0 | yes |
| Old Syrian lira | ليرة سورية قديمة | 0 | no |
| US dollar | دولار أمريكي | 2 | no |

**Rationale**: FR-018, FR-020, FR-021 and clarification Q1. Labels must
distinguish old from new unambiguously (FR-021), so the words جديدة and قديمة
appear in full rather than relying on a symbol.

Currencies live in a table rather than a Dart enum because the spec's assumption
that "users cannot define their own currencies yet" is explicitly a *yet* — a
table absorbs that later without a migration of the entries that reference it.

---

## Resolved unknowns

No `NEEDS CLARIFICATION` items remain. The five spec clarifications (currency
decimals, multi-currency row layout, undo, app lock deferral, per-person entry
list) removed the ambiguities that would otherwise have surfaced here.
