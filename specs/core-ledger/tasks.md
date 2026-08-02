---

description: "Task list for Core Ledger implementation"
---

# Tasks: Core Ledger (الدفتر الأساسي)

**Input**: Design documents from `/specs/core-ledger/`
**Prerequisites**: plan.md, spec.md, research.md, data-model.md, contracts/

**Tests**: Included and non-negotiable. Constitution Principle IX requires
automated tests for ledger arithmetic plus verification in the running app.

**Organization**: Tasks are grouped by user story so each can be implemented and
verified independently.

## Format: `[ID] [P?] [Story] Description`

- **[P]**: Can run in parallel (different files, no dependencies)
- **[Story]**: Which user story this task belongs to (US1–US5)
- Exact file paths are given in every task

## Path Conventions

Single Flutter project. Application code in `lib/`, tests in `test/`, both at the
repository root. Paths below are relative to the repository root.

---

## Phase 1: Setup (Shared Infrastructure)

**Purpose**: Make the environment able to build this feature's dependencies

- [X] T001 Run `setx PUB_CACHE C:\pubcache` in a terminal, then open a **new**
  terminal. This must happen before T002. `path_provider` pulls in
  `objective_c`, whose build hook does not quote paths, and the profile path
  contains a space — without this the build fails with
  `'C:\Users\Yazan' is not recognized`. See research.md §10.
- [X] T002 Add runtime dependencies to `pubspec.yaml`: `drift`,
  `sqlite3_flutter_libs`, `path_provider`, `path`, `flutter_riverpod`,
  `intl: 0.20.2` (pinned — `flutter_localizations` requires it),
  `uuid`, and `flutter_localizations` from the SDK. Add dev dependencies
  `drift_dev` and `build_runner`.
- [X] T003 Register the bundled Arabic font in `pubspec.yaml` under `flutter:` —
  family `NotoNaskhArabic`, asset `assets/fonts/NotoNaskhArabic.ttf` (the file is
  already present).
- [X] T004 Verify the toolchain still builds: run `flutter pub get`, then
  `flutter analyze` and `flutter test`. Both must be clean before proceeding.

**Checkpoint**: Dependencies resolve and the existing smoke test still passes.

---

## Phase 2: Foundational (Blocking Prerequisites)

**Purpose**: Storage, money handling and app shell that every user story needs

**⚠️ CRITICAL**: No user story work can begin until this phase is complete

- [X] T005 [P] Create `lib/core/result.dart` with a `ValidationError` enum
  (`emptyName`, `nonPositiveAmount`, `unparseableAmount`, `fractionNotAllowed`)
  and a small `Result<T>` type so the repository returns failures as values
  rather than throwing strings.
- [X] T006 [P] Create `lib/core/money.dart` implementing `parseAmount(String,
  {required int decimalPlaces})` and `formatAmount(int minor, Currency)` per
  `contracts/ledger-repository.md` §Amount parsing. Accept Latin `0-9`,
  Eastern-Arabic `٠-٩` and Persian `۰-۹` digits, `.` and `٫` as decimal
  separators, and ignore thousands separators. Return `null` for zero, negative,
  unparseable input, and — when `decimalPlaces == 0` — any input with a
  fractional part (never round it). Import `intl` as `show DateFormat,
  NumberFormat` only.
- [X] T007 Create `test/money_test.dart` covering: Eastern-Arabic and Persian
  digits equal their Latin equivalents; `٫` accepted as a decimal point;
  `decimalPlaces == 0` rejects `10.5` rather than rounding; zero and negative
  rejected; 999,999,999,999 round-trips exactly; formatting groups thousands and
  never abbreviates. Run `flutter test` — these must pass before T008.
- [X] T008 Create `lib/data/database.dart` with Drift tables `Currencies`,
  `People` and `Entries` exactly per `data-model.md`: TEXT UUID primary keys,
  `createdAt`/`updatedAt`/`deletedAt` on all three, `amountMinor` as a 64-bit
  integer, `direction` as an int enum, `occurredOn` as a real date normalised to
  midnight UTC. Add indexes on `people(deletedAt)`,
  `entries(personId, deletedAt)` and `entries(currencyId)`. No balance column
  anywhere.
- [X] T009 In `lib/data/database.dart`, add `schemaVersion = 1` and a
  `MigrationStrategy` whose `beforeOpen` enables foreign keys and, on first
  creation only, seeds the three currencies from `data-model.md` with stable
  hard-coded UUIDs: ليرة سورية جديدة (0 decimals, default), ليرة سورية قديمة
  (0 decimals), دولار أمريكي (2 decimals).
- [X] T010 Run `dart run build_runner build` to generate
  `lib/data/database.g.dart`. Do not hand-edit the generated file.
- [X] T011 [P] Create `lib/data/models.dart` with `EntryDirection`
  (`credit` = لك, `debit` = عليك), `PersonBalance`, `PersonSummary`,
  `CurrencyTotals` and `DeletionToken` per `contracts/ledger-repository.md`.
  `CurrencyTotals` MUST expose only `owedToUserMinor` and `owedByUserMinor` —
  no `net` field, no method returning their difference (Principle III).
- [X] T012 Create `lib/data/ledger_repository.dart` with the class, its
  `AppDatabase` dependency, and a Riverpod provider. Add a
  `AppDatabase.forTesting(QueryExecutor)` constructor in
  `lib/data/database.dart` so tests can use `NativeDatabase.memory()`.
- [X] T013 Modify `lib/main.dart`: wrap the app in `ProviderScope`, set
  `locale: Locale('ar')`, add `GlobalMaterialLocalizations`,
  `GlobalWidgetsLocalizations` and `GlobalCupertinoLocalizations` delegates, set
  `supportedLocales` to `[ar, en]`, apply `NotoNaskhArabic` as the theme font,
  and leave a placeholder home screen. Keep `test/smoke_test.dart` passing.

**Checkpoint**: Database opens, currencies are seeded, money parsing is tested,
the app boots RTL in Arabic. User stories can now begin.

---

## Phase 3: User Story 1 - Record what someone owes me (Priority: P1) 🎯 MVP

**Goal**: Add a person and record an entry against them, then see their balance.

**Independent Test**: On a device with no network, add a person, record 5,000 as
لك, and confirm the person's balance shows 5,000 لك. No sign-in is ever
prompted.

### Tests for User Story 1

- [X] T014 [P] [US1] In `test/ledger_repository_test.dart`, add tests for
  `addPerson` (trims the name, rejects empty, allows two people with the same
  name and keeps them separate) and `addEntry` (rejects zero and negative
  amounts, stores `amountMinor` positive with direction held separately, accepts
  past and future `occurredOn` without substituting today).
- [X] T015 [P] [US1] In `test/ledger_repository_test.dart`, add balance tests:
  a single credit entry yields a positive balance; credit minus debit yields the
  difference; equal credit and debit yield exactly zero; a person with no entries
  returns an empty `balances` list rather than a zero-valued one.

### Implementation for User Story 1

- [X] T016 [US1] In `lib/data/ledger_repository.dart`, implement `addPerson`,
  `updatePerson`, `listCurrencies`, and `addEntry` with the validation from
  `contracts/ledger-repository.md`. Normalise `occurredOn` to midnight UTC.
- [X] T017 [US1] In `lib/data/ledger_repository.dart`, implement `listPeople`
  returning `PersonSummary` per person, with balances aggregated in SQL grouped
  by `(personId, currencyId)` and every read filtering `deletedAt IS NULL`.
  Order by last activity descending.
- [X] T018 [P] [US1] Create `lib/ui/widgets/balance_text.dart` rendering an
  amount together with an explicit direction label (لك / عليك / مسدد). The minus
  sign MUST NOT be what conveys direction (FR-016, Principle III).
- [X] T019 [US1] Create `lib/ui/people_screen.dart`: the people list, one row per
  person showing name and balance via `BalanceText`, an empty state for a fresh
  install, and a button to add a person. Wire it as the home screen in
  `lib/main.dart`.
- [X] T020 [P] [US1] Create `lib/ui/person_editor.dart` — a form to add and edit
  a person (name required, phone and note optional), in Arabic, RTL.
- [X] T021 [US1] Create `lib/ui/person_screen.dart` showing one person's name,
  their balance, and a button to add an entry. The entry list itself arrives in
  US4; this screen exists now so an entry can be recorded against a person.
- [X] T022 [US1] Create `lib/ui/entry_editor.dart` — amount field (autofocused),
  direction selector (لك / عليك), date picker defaulting to today, optional note.
  Parse the amount with `parseAmount` and show the specific validation message on
  failure. Currency selection arrives in US3; default to new lira for now.
- [X] T023 [US1] Wire Riverpod invalidation so that saving a person or an entry
  refreshes the people list and the person screen immediately (FR-017).

**Checkpoint**: A working single-currency ledger. This is the MVP floor.

---

## Phase 4: User Story 2 - See who owes me and whom I owe (Priority: P1) 🎯 MVP

**Goal**: Two separate totals across all people, never combined.

**Independent Test**: With one person owing 8,000 لك and another owed 3,000
عليك, confirm both totals appear separately and that no screen shows 5,000.

### Tests for User Story 2

- [X] T024 [P] [US2] In `test/ledger_repository_test.dart`, add tests for
  `currencyTotals`: totals are two independent non-negative figures; a person
  owing and a person owed do not cancel; a currency with no activity is omitted
  entirely rather than returned as zeroes.
- [X] T025 [P] [US2] Create `test/people_screen_test.dart` asserting that with
  8,000 لك and 3,000 عليك on screen, both figures render and the string for
  their difference (5,000) appears nowhere in the widget tree.

### Implementation for User Story 2

- [X] T026 [US2] In `lib/data/ledger_repository.dart`, implement
  `currencyTotals` returning one `CurrencyTotals` per active currency, summing
  positive balances into `owedToUserMinor` and negative balances into
  `owedByUserMinor` as separate aggregates.
- [X] T027 [US2] Add a totals header to `lib/ui/people_screen.dart` showing لك
  and عليك as two visually distinct figures. There MUST be no combined or net
  figure and no control that filters the screen to one currency while still
  presenting its totals as the whole picture (FR-014b).
- [X] T028 [US2] Ensure the totals header refreshes with the list whenever an
  entry changes (FR-017).

**Checkpoint**: MVP complete — US1 + US2 together replace the paper notebook.

---

## Phase 5: User Story 3 - Keep separate currencies separate (Priority: P2)

**Goal**: Record entries in new lira, old lira or USD, with balances kept apart.

**Independent Test**: Give one person 10,000 new lira and 100 USD; confirm one
row containing two balances, and totals grouped per currency with no
cross-currency sum.

### Tests for User Story 3

- [X] T029 [P] [US3] In `test/ledger_repository_test.dart`, add tests: entries in
  two currencies for one person produce two `PersonBalance` entries; no query
  returns a value spanning currencies; old lira and new lira are treated as
  distinct and never combined.
- [X] T030 [P] [US3] In `test/people_screen_test.dart`, assert a person with two
  currencies occupies exactly one row containing both balances (FR-014a).

### Implementation for User Story 3

- [X] T031 [US3] Add a currency selector to `lib/ui/entry_editor.dart`, defaulting
  to new lira, listing the three seeded currencies with their Arabic labels.
- [X] T032 [US3] Make the amount field respect the selected currency's
  `decimalPlaces` — with 0 decimals the field offers no decimal separator and
  rejects a fractional amount rather than rounding it (FR-021b).
- [X] T033 [US3] Update the person row in `lib/ui/people_screen.dart` to stack
  every non-zero currency balance inside that single row, each labelled with its
  currency and direction. A person MUST NOT appear twice.
- [X] T034 [US3] Update the totals header to show one لك/عليك pair per active
  currency.
- [X] T035 [US3] Show each entry's currency in `lib/ui/person_screen.dart`.

**Checkpoint**: Multi-currency works end to end with no conversion anywhere.

---

## Phase 6: User Story 4 - Fix a mistake (Priority: P2)

**Goal**: Edit and delete entries and people, with confirmation and undo.

**Independent Test**: Record an entry, open the person, edit the amount and see
the balance change; delete it, confirm the prompt names it, then undo and see the
balance return exactly.

### Tests for User Story 4

- [X] T036 [P] [US4] In `test/ledger_repository_test.dart`, add tests:
  `updateEntry` changes the balance and refreshes `updatedAt`; `deleteEntry`
  removes it from every balance and total while the row survives in storage;
  `undoDelete` restores the balance to exactly its pre-deletion value.
- [X] T037 [P] [US4] In `test/ledger_repository_test.dart`, add cascade tests:
  `deletePerson` soft-deletes the person and all their active entries under one
  timestamp; undoing restores all of them; entries deleted individually
  **earlier** are NOT restored by that undo; `countEntriesFor` returns the active
  count only.

### Implementation for User Story 4

- [X] T038 [US4] In `lib/data/ledger_repository.dart`, implement `updateEntry`,
  `deleteEntry`, `deletePerson` (cascading in one transaction under a shared
  timestamp), `undoDelete(DeletionToken)` and `countEntriesFor`. Do NOT add any
  method that lists soft-deleted rows — FR-011b places that out of scope.
- [X] T039 [US4] In `lib/data/ledger_repository.dart`, implement `listEntries`
  returning a person's active entries newest `occurredOn` first, ties broken by
  `createdAt` descending. No running balance — that belongs to the statement
  feature (FR-009b).
- [X] T040 [P] [US4] Create `lib/ui/widgets/confirm_delete.dart`: a confirmation
  naming exactly what will be removed, and for a person stating how many entries
  go with it (FR-010).
- [X] T041 [US4] Add the entry list to `lib/ui/person_screen.dart` — amount,
  direction, currency, date and note per row, newest first, tappable to edit.
  No running balance column, no export or share control.
- [X] T042 [US4] Wire edit and delete for entries and people through the
  confirmation, then show a brief undo prompt that calls `undoDelete` and
  refreshes every affected balance and total (FR-011a).

**Checkpoint**: The ledger is correctable and no action destroys data silently.

---

## Phase 7: User Story 5 - Type amounts the way I write them (Priority: P3)

**Goal**: Eastern-Arabic digit input and correct RTL layout throughout.

**Independent Test**: Type ٥٠٠٠ into the amount field and confirm the resulting
balance equals the one produced by typing 5000.

### Tests for User Story 5

- [X] T043 [P] [US5] In `test/people_screen_test.dart`, add a widget test
  asserting the app renders with `TextDirection.rtl` and that a person row places
  name and balance on the correct sides.
- [X] T044 [P] [US5] Add a widget test for `lib/ui/entry_editor.dart` confirming
  that entering ٥٠٠٠ produces the same stored amount as 5000.

### Implementation for User Story 5

- [X] T045 [US5] Set the amount field's `inputFormatters` in
  `lib/ui/entry_editor.dart` to allow Latin digits, `٠-٩`, `۰-۹`, `.` and `٫`,
  and set an appropriate numeric keyboard type.
- [X] T046 [US5] Audit every screen for RTL correctness — padding, icon
  direction, text alignment and list row layout — and fix anything that assumes
  left-to-right.
- [X] T047 [US5] Confirm all user-facing strings in this feature are Arabic
  (FR-029); replace any English left over from scaffolding.

**Checkpoint**: The app is usable by someone typing on an Arabic keyboard.

---

## Phase 8: Polish & Cross-Cutting Concerns

- [X] T048 [P] Add repository tests for the remaining spec edge cases: duplicate
  names kept separate, empty note accepted, a person whose entries are all
  deleted returning to zero and staying listed, and balances unaffected by
  changing the device clock.
- [X] T049 [P] Add a performance check seeding 100 people and 2,000 entries and
  asserting `listPeople` and `currencyTotals` complete within the SC-004 budget.
- [X] T050 Verify persistence: force-stop the app via
  `adb shell am force-stop sy.daftar.hisabat`, reopen, and confirm all data is
  intact (FR-024, SC-008).
- [X] T051 Run the full device verification checklist in `quickstart.md`
  §"Verifying on device" — all seven items. Constitution Principle IX requires
  this; a passing test suite is not sufficient.
- [X] T052 Run `flutter analyze` and `flutter test` and confirm both are clean.
- [X] T053 Update `specs/core-ledger/spec.md` status from `Draft` to
  `Implemented`, then to `Verified` once T051 passes.

---

## Dependencies & Execution Order

### Phase Dependencies

- **Setup (Phase 1)**: No dependencies. T001 blocks T002.
- **Foundational (Phase 2)**: Depends on Setup. **Blocks every user story.**
  Within it: T008 → T009 → T010 (codegen) → T012; T005/T006/T011 are parallel;
  T007 depends on T006.
- **US1 (Phase 3)**: Depends on Foundational.
- **US2 (Phase 4)**: Depends on Foundational. Shares `people_screen.dart` with
  US1, so in practice follows US1 rather than running beside it.
- **US3 (Phase 5)**: Depends on US1 (needs the entry editor to add a picker to).
- **US4 (Phase 6)**: Depends on US1 (needs entries to correct).
- **US5 (Phase 7)**: Depends on US1 (needs the amount field).
- **Polish (Phase 8)**: Depends on all stories being complete.

### User Story Dependencies

- **US1 (P1)**: Independent once Foundational is done.
- **US2 (P1)**: Logically independent — its repository method and totals header
  can be built and tested alone — but it edits the same screen file as US1.
- **US3, US4, US5 (P2/P3)**: Each extends US1's screens. They are independently
  *testable*, but not independently *buildable* before US1 exists.

Honest note: this is a small single-developer mobile feature, not a service with
separable modules. The stories are genuinely independent as verification slices;
they are not independent as parallel workstreams.

### Parallel Opportunities

- T005, T006 and T011 are different files with no shared dependency.
- Every test task marked [P] within a story can be written together.
- T018 and T020 (`balance_text.dart`, `person_editor.dart`) are separate files.
- T040 (`confirm_delete.dart`) is independent of the repository work in T038.

---

## Parallel Example: Foundational Phase

```text
# These three touch different files and share no dependency:
Task: "Create lib/core/result.dart with ValidationError and Result"
Task: "Create lib/core/money.dart with parseAmount and formatAmount"
Task: "Create lib/data/models.dart with summaries, totals and direction enum"

# Then, strictly in order, because each consumes the previous:
Task: "Create lib/data/database.dart tables and indexes"
Task: "Add schemaVersion and currency seeding"
Task: "Run dart run build_runner build"
```

---

## Implementation Strategy

### MVP First (User Stories 1 and 2)

1. Complete Phase 1: Setup — **T001 first, in a new terminal**
2. Complete Phase 2: Foundational — blocks everything
3. Complete Phase 3: US1 — record entries, see per-person balances
4. Complete Phase 4: US2 — two separate totals
5. **STOP and VALIDATE** on the device: add people, record entries in both
   directions, confirm the totals never combine
6. This is a shippable single-currency ledger

Both P1 stories are needed for the MVP: US1 alone records entries with no way to
see the day's position, which is what the notebook's back page is for.

### Incremental Delivery

1. Setup + Foundational → database, money handling, RTL shell
2. + US1 → single-currency ledger
3. + US2 → **MVP: shippable**
4. + US3 → multi-currency, the differentiator against the incumbent
5. + US4 → correctable and safe against accidental loss
6. + US5 → comfortable on an Arabic keyboard
7. + Polish → performance, persistence and device verification

### Suggested Commit Points

Commit after each checkpoint, and after any task that leaves `flutter analyze`
and `flutter test` clean. Do not commit generated `database.g.dart` changes
separately from the `database.dart` change that caused them.

---

## Notes

- [P] = different files, no dependencies
- [Story] labels map tasks to spec.md user stories for traceability
- Tests within a story are written before that story's implementation
- `/speckit.implement` may modify ONLY the files listed in plan.md §"Files to
  change". A newly-needed file means updating plan.md first (Principle VIII).
- `android/**` is deliberately excluded — those build settings are load-bearing
  and the constitution forbids reverting them.
