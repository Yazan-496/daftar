# Phase 1 Data Model: Core Ledger

**Feature**: `core-ledger` | **Date**: 2026-07-29

Three tables. Every one carries the identity and lifecycle columns mandated by
constitution Principle II, so that sync can be added later without touching
existing rows.

---

## Common columns

Present on `currencies`, `people` and `entries`:

| Column | Type | Notes |
|---|---|---|
| `id` | TEXT, PK | UUID v4, generated client-side |
| `created_at` | INTEGER | epoch, set once on insert |
| `updated_at` | INTEGER | epoch, refreshed on every write |
| `deleted_at` | INTEGER, nullable | non-null means soft-deleted; excluded from all reads |
| `deletion_batch` | TEXT, nullable | on `people` and `entries` only; groups the rows removed by one action |

**Why `deletion_batch` and not the timestamp** — this was found by a test, not
by inspection. Timestamps are stored at **second** granularity, so deleting an
entry and then deleting its person within the same second produces identical
`deleted_at` values. Undo keyed on the timestamp then restored *both*,
resurrecting an entry the user had already deleted. A generated batch id is
unambiguous regardless of clock resolution.

---

## `currencies`

Seeded on first run; not user-editable in this feature.

| Column | Type | Constraints |
|---|---|---|
| `id` | TEXT | PK, stable UUID so seeds match across devices |
| `name` | TEXT | Arabic display label, e.g. `ليرة سورية جديدة` |
| `code` | TEXT | short label for compact rows, e.g. `ل.س ج` |
| `decimal_places` | INTEGER | 0 for both lira, 2 for USD |
| `sort_order` | INTEGER | display order; new lira first |
| `is_default` | INTEGER | exactly one row is 1 (new lira) |

**Seed data** (FR-018, FR-020, FR-021, clarification Q1):

| name | code | decimal_places | is_default |
|---|---|---|---|
| ليرة سورية جديدة | ل.س ج | 0 | 1 |
| ليرة سورية قديمة | ل.س ق | 0 | 0 |
| دولار أمريكي | $ | 2 | 0 |

**Rules**

- `decimal_places` is fixed per currency and never edited (FR-021a).
- No column relates one currency to another. There is deliberately no rate, no
  parent currency, and no conversion factor (FR-015, Principle IV).

---

## `people`

| Column | Type | Constraints |
|---|---|---|
| `id` | TEXT | PK, UUID |
| `name` | TEXT | required, non-empty after trimming |
| `phone` | TEXT, nullable | contact only; never used to match or deduplicate |
| `note` | TEXT, nullable | free text |

**Rules**

- `name` has **no unique constraint** — FR-003 requires two people to be allowed
  the same name and kept separate.
- No balance column. Balance is always derived (FR-012).
- Deleting a person soft-deletes their entries in the same transaction, stamped
  with the same `deleted_at` value so undo can restore exactly that set (FR-011a).

**Index**: `people(deleted_at)` — every list read filters on it.

---

## `entries`

| Column | Type | Constraints |
|---|---|---|
| `id` | TEXT | PK, UUID |
| `person_id` | TEXT | FK → `people.id`, required |
| `currency_id` | TEXT | FK → `currencies.id`, required |
| `amount_minor` | INTEGER | **> 0 always**; 64-bit |
| `direction` | INTEGER | 0 = credit (لك), 1 = debit (عليك) |
| `occurred_on` | INTEGER | epoch ms, normalised to midnight UTC |
| `note` | TEXT, nullable | free text |

**Rules**

- `amount_minor` is strictly positive. Direction lives in `direction`, never in
  the sign (FR-008). Zero and negative are rejected before insert (FR-007).
- `amount_minor` is expressed in the currency's minor unit. With
  `decimal_places = 0` the stored integer is the whole lira; with `2` it is
  cents.
- `occurred_on` is a calendar date. It is normalised to midnight UTC so a
  timezone change cannot move an entry to another day.
- Exactly one `currency_id` per entry (FR-019).

**Indexes**

- `entries(person_id, deleted_at)` — the per-person entry list and per-person
  balance.
- `entries(currency_id)` — grouping totals by currency.

---

## Derived values (never stored)

### Person balance, per currency

```
SUM(CASE WHEN direction = 0 THEN amount_minor ELSE -amount_minor END)
  GROUP BY person_id, currency_id
  WHERE deleted_at IS NULL
```

Positive means لك, negative means عليك, zero means settled. The **sign is an
internal detail** — the UI must render an explicit direction label and never let
the minus sign carry the meaning (FR-016, Principle III).

### Ledger totals, per currency

Two separate sums, never combined (FR-013, Principle III):

```
owed_to_user  = SUM(balance) WHERE balance > 0   -- لك
owed_by_user  = SUM(-balance) WHERE balance < 0  -- عليك
GROUP BY currency
```

Both are non-negative. There is no query anywhere that returns their difference,
and no query sums across currencies (FR-015).

---

## Lifecycle

```
Entry:   created ──edit──> updated ──delete──> soft-deleted ──undo──> active
Person:  created ──edit──> updated ──delete──> soft-deleted (+ entries) ──undo──> active
```

- Soft-deleted rows are excluded from every list, balance and total (FR-011).
- Undo is available only immediately after the deletion; afterwards the rows
  remain solely for a future sync to reconcile (FR-011b).
- No purge or retention policy in this feature — deferred to backup.

---

## Validation summary

| Rule | Source | Enforced in |
|---|---|---|
| Amount > 0 | FR-007 | Repository, before insert |
| Amount has no fraction when `decimal_places = 0` | FR-021b | Amount parser |
| Name non-empty after trim | FR-001 | Repository |
| Duplicate names allowed | FR-003 | No unique constraint |
| Exactly one currency per entry | FR-019 | Non-null FK |
| Deleted rows never appear | FR-011 | Every read filters `deleted_at IS NULL` |
| Balance never stored | FR-012 | No such column |
| No cross-currency total | FR-015 | No query groups without currency |
