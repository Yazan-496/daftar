<!--
SYNC IMPACT REPORT
==================
Version change: (none) → 1.0.0
Rationale: Initial ratification. No prior constitution existed.

Principles defined:
  I.    Offline-First, No Login Wall
  II.   Ledger Integrity Is Absolute
  III.  لك and عليك Are Never Netted
  IV.   Multi-Currency Without Conversion
  V.    Arabic-First Interface
  VI.   Risk Tiering and Status Lifecycle
  VII.  Review Gate
  VIII. Separation of Duties and Blast Radius
  IX.   Verified By Tests And On A Real Device

Numbering note: VI–VIII are fixed by the existing templates, which reference
"constitution Principles VI–VIII" for risk tier, review gate and blast radius.
Domain principles therefore occupy I–V and IX.

Added sections:
  - Technology and Environment Constraints
  - Development Workflow

Removed sections: none.

Templates requiring updates:
  ✅ .specify/templates/plan-template.md  — VI–VIII numbering preserved; stale
     `/speckit.gate` + `gate.md` corrected to `/approve` + `approval.md`, which
     are what this install actually ships.
  ✅ .specify/templates/spec-template.md  — status lifecycle and Risk field
     match Principle VI; same stale gate reference corrected.
  ✅ .specify/templates/tasks-template.md — no constitution references.
  ✅ .specify/templates/checklist-template.md — no constitution references.

Follow-up TODOs: none.
-->

# دفتر الحسابات بالليرة السورية الجديد Constitution

A debt ledger (دفتر ديون) for Syrian shopkeepers: who owes me, and whom do I
owe. It is not accounting software, and the scope discipline below exists to
keep it from becoming any.

## Core Principles

### I. Offline-First, No Login Wall

The app MUST open straight into the ledger and remain fully usable with no
network and no account. Every read and write MUST resolve against local storage;
network access MUST be optional and MUST NOT block any ledger operation.
Authentication MAY exist, but MUST be reachable only from settings or offered at
the point a user asks for backup or sync — never as a gate on launch.

Rationale: the user is a shopkeeper with intermittent connectivity and often no
email address. The incumbent has 1M+ installs with no account system at all;
a login wall in front of a paper-notebook replacement is the single highest
drop-off screen this product could ship.

### II. Ledger Integrity Is Absolute

The user's ledger MUST NOT be lost, silently altered, or rounded. Specifically:

- Monetary amounts MUST be stored as integer minor units. Floating-point types
  MUST NOT be used for money in storage, arithmetic, or transport.
- Dates MUST be stored as real date/time values. Formatted date strings
  (e.g. `dd-MM-yyyy`) MUST NOT be used as the stored representation.
- Balances MUST be derived by summing entries. A balance MUST NOT be stored as
  a mutable field.
- Primary keys MUST be UUIDs, and every table MUST carry `created_at`,
  `updated_at` and a nullable `deleted_at`. Deletion MUST be soft.
- Any destructive user action MUST be recoverable, or MUST require explicit
  confirmation naming what will be lost.

Rationale: the incumbent stores amounts as TEXT coerced with `* 1` and dates as
`dd-MM-yyyy` strings re-parsed with `substr()` on every query. Its most common
complaint is backup loss. UUIDs and soft deletes are required now, not later,
because retrofitting them onto existing user data is a migration this project
will not be able to perform safely.

### III. لك and عليك Are Never Netted

Money owed to the user (لك) and money owed by the user (عليك) MUST be presented
as two separate totals. The UI MUST NOT display a single net figure as the
headline balance, and MUST NOT sum the two into one number at any aggregate
level. A per-account balance MAY be signed, but its direction MUST be shown
explicitly, never implied by the sign alone.

Rationale: "لك ٥٠٠٠ و عليك ٣٠٠٠" and "لك ٢٠٠٠" describe different situations to
someone deciding whom to chase for payment. Netting destroys the information the
ledger exists to hold.

### IV. Currency Conversion Is Display-Only And Never Invented

Currency is a premise of this product, not a feature. Every entry MUST carry a
currency. New Syrian lira, old Syrian lira and USD MUST be supported as distinct
currencies.

**Storage.** An entry MUST be stored in the currency it was entered in, forever.
A conversion MUST NOT be written to the database, and MUST NOT replace or
overwrite a recorded amount. Converted figures are a view over the ledger, never
the ledger itself.

**Which conversions are permitted.**

- Old to new Syrian lira MAY be converted at the fixed legal redenomination
  ratio of 100:1. This is a change of denomination, not an exchange rate, and it
  MUST be fixed in code where no user can alter it.
- Any other currency MAY be converted only at a rate the user has entered
  themselves. The app MUST NOT infer, fetch, or default a rate.

**How a converted figure MUST be presented.**

- The rate applied MUST be visible wherever a converted total is shown.
- A currency whose rate the user has not entered MUST NOT be silently omitted
  from a total, nor assumed to be zero. It MUST be shown separately, so the user
  can see they hold a balance the total does not include.
- لك and عليك MUST remain two separate figures in every display currency.

Rationale: Syrian traders hold several currencies at once, and USD rates move
weekly and differ by region. Displaying a stale rate is recoverable; storing one
is not — the original amount is what the customer agreed to, and it must survive
any rate the user later changes. The 100:1 lira ratio is different in kind: it
is law, not a market, and old-versus-new lira is precisely the case the
incumbent cannot serve.

### V. Arabic-First Interface

Arabic and right-to-left layout are the default, not a localisation pass. Every
screen MUST be laid out RTL. User-entered numerals MUST accept Eastern-Arabic
digits (٠١٢٣٤٥٦٧٨٩) as well as Latin digits, and MUST accept the Arabic decimal
separator. Text that will be rendered into a shared image or document MUST use a
bundled Arabic font so it renders identically on devices the user does not
control.

Rationale: the entire addressable market reads Arabic. RTL retrofitted late
produces mirrored layouts and broken text, and device Arabic fallback fonts vary
widely on the low-end hardware this app targets.

### VI. Risk Tiering and Status Lifecycle

Every feature MUST declare a risk tier of `standard` or `high` in its spec, and
MUST move through the status lifecycle: Draft → Specified → Planned → Approved →
Implemented → Verified.

A feature is `high` when it touches authentication or credentials, backup,
restore, sync, import, currency conversion, or any change that is irreversible
or can alter existing ledger rows. Everything else is `standard`.

Rationale: this product's risk is concentrated almost entirely in operations
that can destroy a user's ledger. Those deserve a heavier process; a new screen
does not.

### VII. Review Gate

A `high` risk feature MUST pass the review gate with a recorded `APPROVED`
decision before implementation begins, and MUST document its rollback steps. A
`standard` feature MAY skip the gate. An unreviewed `high` feature MUST NOT be
implemented, regardless of how small the diff looks.

Rationale: the expensive failures in this project are silent data corruption,
which review catches and testing frequently does not.

### VIII. Separation of Duties and Blast Radius

Each plan MUST list the files it is permitted to change, and implementation MUST
NOT modify files outside that list. A newly required file is scope creep: the
plan MUST be updated first, and re-gated if the feature is `high`.

Rationale: an unbounded diff cannot be reviewed meaningfully, and this codebase's
riskiest changes are exactly the ones that tempt incidental edits elsewhere.

### IX. Verified By Tests And On A Real Device

A feature is not complete until both hold:

- Automated tests cover its behaviour, and the full suite plus static analysis
  pass.
- It has been observed working in the running app on an Android device or
  emulator.

Ledger arithmetic — balances, running totals, currency handling, digit parsing —
MUST have unit tests. Completion MUST NOT be reported on the basis of a passing
build alone.

Rationale: RTL layout, Arabic font rendering and Android storage behaviour do not
show up in unit tests, and this project's target hardware is low-end.

## Technology and Environment Constraints

- **Stack**: Flutter (Dart), targeting Android first. iOS is out of scope until
  Android ships; it cannot be built from the current development machine.
- **Local storage**: SQLite. Schema changes MUST ship with a migration.
- **Minimum Android**: API 21. A meaningful share of target users run old
  hardware.
- **Build environment**: this machine has 7.7 GB RAM and an unreliable route to
  Google's artifact hosts. The Gradle heap cap, mirror configuration and local
  file repository in `android/` are load-bearing; they MUST NOT be reverted to
  Flutter template defaults.
- **Dependencies**: each new package MUST be justified in the feature's plan.
  Native plugins MUST be assumed to cost a build-environment fight until proven
  otherwise.

## Development Workflow

1. `/speckit.specify` — write the spec, set risk tier and status.
2. `/speckit.clarify` — resolve ambiguity before planning.
3. `/speckit.plan` — design, list files to change, run the Constitution Check.
4. `/approve` — required for `high` risk features only; records the decision in
   `approval.md`.
5. `/speckit.tasks` — derive the ordered task list.
6. `/speckit.implement` — build, staying inside the declared file list.
7. `/ai-review` — check the implementation against the spec's acceptance
   criteria and the declared file list.
8. Verify per Principle IX before marking the feature Verified.

Each feature MUST be developed on its own branch. The build MUST be green and
static analysis clean before a feature is considered Implemented.

## Governance

This constitution supersedes other practices and conventions in this repository.
Where a principle and a habit conflict, the principle wins.

**Amendments** MUST be made by editing this file, MUST state the rationale, and
MUST update the version and Sync Impact Report. Any amendment that changes how
existing user data is stored MUST include a migration plan.

**Versioning** follows semantic versioning:

- MAJOR — a principle is removed or redefined in a backward-incompatible way.
- MINOR — a principle or section is added, or guidance materially expanded.
- PATCH — clarification or wording that does not change meaning.

**Compliance** MUST be verified at the Constitution Check in every plan, and
again before a feature is marked Verified. Complexity that violates a principle
MUST be justified in writing in the plan's Complexity Tracking section, or the
approach MUST change. "It is faster this way" is not a justification where
Principle II is concerned.

**Version**: 2.0.0 | **Ratified**: 2026-07-29 | **Last Amended**: 2026-07-29

<!--
AMENDMENT LOG

2.0.0 — Principle IV redefined from "Multi-Currency Without Conversion" to
"Currency Conversion Is Display-Only And Never Invented". MAJOR: the previous
principle forbade cross-currency totals outright, and the product now requires
them. The new principle keeps the property that actually protects the user --
the recorded amount is never rewritten -- while permitting converted views.
Migration: none. No stored data changes; conversion happens at display time.

Also relaxed by practice, recorded here rather than left implicit: Principle IX
requires tests per feature. The owner has chosen to defer test-writing to a
single pass at the end of the feature set. Principle IX still governs what
"Verified" means; features built in the interim are Implemented, not Verified.
-->

