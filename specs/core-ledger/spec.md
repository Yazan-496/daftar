# Feature Specification: Core Ledger (الدفتر الأساسي)

**Feature Branch**: `core-ledger`  
**Created**: 2026-07-29  
**Status**: Verified  
<!-- Status lifecycle (constitution VI–VIII): Draft → Specified → Planned → Approved → Implemented → Verified -->
**Risk**: standard  
<!-- standard | high. high = touches src/core/auth/**, server actions, cookie/token handling, KYC, payment-request, or any irreversible / wide-blast-radius change. A `high` feature MUST pass /approve (APPROVED) before /implement. -->
**Input**: User description: "Core ledger (الدفتر الأساسي) — offline debt ledger for a Syrian shopkeeper. Add people, record entries with amount, direction (لك/عليك), date and note, see per-person balances and two separate totals. Multi-currency: new Syrian lira, old Syrian lira, USD as distinct currencies with no automatic conversion. Entirely offline: no account, no network, no login."

## Clarifications

### Session 2026-07-29

- Q: How many decimal places should each of the three currencies use? → A: New
  lira 0 decimals, old lira 0 decimals, USD 2 decimals.
- Q: How should the people list display a person with balances in multiple
  currencies? → A: One row per person, with each currency's balance stacked
  inside that row; the totals header shows one لك/عليك pair per currency.
- Q: Should this feature let the user undo a deletion, and in what form? → A:
  Confirmation plus a brief undo prompt immediately after the deletion. No
  recently-deleted screen in this feature.
- Q: Should the core ledger include a lock (PIN or biometric) to protect the data
  on a shared phone? → A: No. Deferred to its own feature, recorded as Out of
  Scope, and to be specified before any wide release.
- Q: Does this feature include a screen listing one person's entries, and how far
  does it go? → A: Yes — a plain list of that person's entries, newest first,
  tappable to edit or delete. No running balance column, no export, no sharing.

### Session 2026-07-29 (amendment, post-verification)

- Q: Where should the totals live? → A: A draggable bar at the bottom rather than
  a fixed block at the top. Collapsed it shows لك and عليك in new lira only;
  dragged up to half the screen height it shows every currency. Added FR-014c,
  FR-014d and FR-014e.
- Note: FR-014d was added specifically because a collapsed single-currency
  summary could otherwise read as the user's whole position, which is the
  misreading FR-014b already forbids in another form.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Record what someone owes me (Priority: P1)

A shopkeeper sells goods on credit to a regular customer. He opens the app, adds
the customer by name, and records the amount as لك (owed to him) with today's
date and a short note describing what it was for. He immediately sees the
customer's balance.

**Why this priority**: This is the paper notebook's entire job. Without it there
is no product. Every later feature — statements, sharing, backup — reads the data
created here.

**Independent Test**: Install the app on a device with no network, add a person,
record one amount as لك, and confirm the person's balance shows that amount in
the correct direction. Delivers a working ledger for a single customer.

**Acceptance Scenarios**:

1. **Given** an empty ledger, **When** the shopkeeper adds a person named
   "أحمد محمد", **Then** that person appears in the list with a zero balance.
2. **Given** a person with a zero balance, **When** the shopkeeper records 5,000
   in the direction لك dated today with the note "بضاعة", **Then** the person's
   balance shows 5,000 in the direction لك.
3. **Given** a person with a balance of 5,000 لك, **When** the shopkeeper records
   2,000 in the direction عليك, **Then** the person's balance shows 3,000 لك.
4. **Given** a person with a balance of 5,000 لك, **When** the shopkeeper records
   5,000 in the direction عليك, **Then** the balance shows zero and the person is
   presented as settled rather than as owing nothing in a direction.
5. **Given** the device has no network connection at any point, **When** the
   shopkeeper performs any of the above, **Then** every action succeeds and no
   prompt to sign in, register, or connect is shown.

---

### User Story 2 - See who owes me and whom I owe, at a glance (Priority: P1)

The shopkeeper opens the app at the end of the day and wants two numbers: how
much is owed to him in total, and how much he owes in total. He also wants to
scan the list of people and see each one's balance and its direction.

**Why this priority**: Also P1. A ledger that records entries but cannot
summarise them does not replace the notebook, whose back page is exactly this
tally. Story 1 and Story 2 together form the minimum viable product.

**Independent Test**: With several people carrying balances in both directions,
confirm that two separate totals are displayed, that neither is a net figure, and
that each person's row shows its own balance and direction.

**Acceptance Scenarios**:

1. **Given** one person owing 8,000 لك and another owed 3,000 عليك, **When** the
   shopkeeper views the ledger, **Then** two distinct totals are shown: 8,000 لك
   and 3,000 عليك.
2. **Given** the totals above, **When** the shopkeeper views any screen, **Then**
   no single combined or net figure (such as 5,000) is displayed anywhere.
3. **Given** a list of people with balances, **When** the shopkeeper scans the
   list, **Then** each row shows the person's name, their balance, and the
   direction of that balance stated explicitly and not implied by sign alone.
4. **Given** a person with no entries, **When** the shopkeeper views the list,
   **Then** that person is listed with a zero balance rather than hidden.

---

### User Story 3 - Keep separate currencies separate (Priority: P2)

The shopkeeper deals in new Syrian lira, still holds older debts in old lira, and
sometimes trades in dollars. He records an entry and chooses which currency it is
in. A person who owes him in two currencies shows two balances.

**Why this priority**: P2 rather than P1 because the core loop must work before
currency selection is exposed. The underlying record keeps a currency from the
first entry ever written, so this story adds the interface, not the data.

**Independent Test**: Record entries against one person in two different
currencies and confirm two separate balances are shown, that they are never
added together, and that no exchange rate is applied anywhere.

**Acceptance Scenarios**:

1. **Given** a person owing 10,000 new lira and 100 USD, **When** the shopkeeper
   views that person, **Then** two separate balances are shown, one per currency.
2. **Given** balances in more than one currency, **When** the shopkeeper views
   the totals, **Then** totals are grouped per currency and no cross-currency sum
   is displayed.
2a. **Given** a person owing in two currencies, **When** the shopkeeper views the
   people list, **Then** that person appears in exactly one row containing both
   balances, each labelled with its currency and direction.
3. **Given** any entry, **When** it is recorded, **Then** it carries exactly one
   currency, and the app never converts it to another currency or asks for an
   exchange rate.
4. **Given** old Syrian lira and new Syrian lira balances, **When** the
   shopkeeper views them, **Then** they are presented as two distinct currencies,
   not as the same currency shown differently.

---

### User Story 4 - Fix a mistake (Priority: P2)

The shopkeeper mistypes an amount, or records an entry against the wrong person.
He needs to correct or remove it, and to be protected from destroying a record by
accident.

**Why this priority**: P2. Mistakes happen on the first day of use, and a ledger
that cannot be corrected will be abandoned. It is below the core loop only
because a ledger with no entries has nothing to correct.

**Independent Test**: Record an entry, open the person to find it in their entry
list, edit its amount, confirm the balance updates; delete an entry, confirm it
is removed from the balance and that the deletion required confirmation.

**Acceptance Scenarios**:

1. **Given** an entry of 5,000 لك, **When** the shopkeeper edits it to 4,000,
   **Then** the person's balance reflects 4,000 and the change is immediate.
2. **Given** an entry, **When** the shopkeeper deletes it, **Then** a
   confirmation naming what will be removed is shown before the deletion
   proceeds.
3. **Given** a deleted entry, **When** balances are recalculated, **Then** the
   deleted entry is excluded from every balance and total.
4. **Given** a person with entries, **When** the shopkeeper deletes that person,
   **Then** a confirmation is shown stating how many entries will be removed with
   them.
5. **Given** an entry has just been deleted, **When** the shopkeeper takes the
   undo offered immediately afterwards, **Then** the entry returns and every
   balance and total shows exactly what it did before the deletion.
6. **Given** a person with 12 entries has just been deleted, **When** the
   shopkeeper takes the undo, **Then** the person and all 12 entries are
   restored.

---

### User Story 5 - Type amounts the way I write them (Priority: P3)

The shopkeeper's keyboard produces Eastern-Arabic digits. He types ٥٠٠٠ and the
app understands it as five thousand.

**Why this priority**: P3. The app is usable with Latin digits, but a shopkeeper
whose keyboard is Arabic will hit this on the very first entry, so it cannot be
deferred beyond this feature.

**Independent Test**: Enter an amount using Eastern-Arabic digits and confirm the
stored value and resulting balance match the same amount entered in Latin digits.

**Acceptance Scenarios**:

1. **Given** the amount field, **When** the shopkeeper types ٥٠٠٠, **Then** the
   recorded amount equals the amount recorded by typing 5000.
2. **Given** the amount field, **When** the shopkeeper types a decimal separator
   used on an Arabic keyboard, **Then** it is accepted as a decimal point.
3. **Given** any screen, **When** it is displayed, **Then** the layout reads
   right-to-left, with labels, amounts and controls positioned accordingly.

---

### Edge Cases

- **Zero and negative amounts**: an entry of zero, or a negative number typed
  into the amount field, MUST be rejected with a clear message. Direction is
  expressed by the لك/عليك choice, never by a minus sign in the amount.
- **Very large amounts**: old Syrian lira balances run to millions, and a
  shopkeeper's total across many customers runs far higher. A single amount of at
  least 999,999,999 and a total of at least 999,999,999,999 MUST be recorded and
  displayed with every digit intact — no rounding, no truncation, no switch to an
  abbreviated form that loses precision.
- **Duplicate names**: two different customers may both be called "أحمد". The app
  MUST allow duplicate names and MUST NOT merge them.
- **Empty note**: the note is optional; an entry with no note MUST be accepted
  and displayed without a placeholder that looks like data.
- **Future and past dates**: a date in the past MUST be accepted. A date in the
  future MUST be accepted but is unusual; it MUST NOT silently become today.
- **Person with entries in one currency only**: MUST show a single balance, not
  zero balances for the other currencies.
- **All entries deleted**: a person whose entries are all deleted MUST return to a
  zero balance and remain in the list.
- **App killed mid-entry**: an entry that was being typed but not saved MUST NOT
  appear; a saved entry MUST survive the app being force-closed.
- **Device date changed**: balances MUST NOT depend on the current device clock;
  changing it MUST NOT alter any recorded balance.

## Requirements *(mandatory)*

### Functional Requirements

**People**

- **FR-001**: Users MUST be able to add a person with a name, and optionally a
  phone number and a note.
- **FR-002**: Users MUST be able to edit a person's details and delete a person.
- **FR-003**: The system MUST allow two people to have the same name and MUST
  keep them as separate records.
- **FR-004**: The system MUST list all people together with each person's balance
  and the direction of that balance.
- **FR-005**: A person with no entries MUST appear in the list with a zero
  balance.

**Entries**

- **FR-006**: Users MUST be able to record an entry against a person consisting
  of an amount, a direction of either لك or عليك, a date, a currency, and an
  optional note.
- **FR-007**: The system MUST reject an entry whose amount is zero, negative, or
  not a valid number, and MUST state why.
- **FR-008**: The system MUST record the direction as an explicit property of the
  entry and MUST NOT encode it as the sign of the amount.
- **FR-009**: Users MUST be able to edit and delete an individual entry.
- **FR-009a**: Opening a person MUST show that person's entries, newest first,
  each showing its amount, direction, currency, date and note. Selecting an entry
  MUST allow it to be edited or deleted.
- **FR-009b**: This list MUST NOT include a running balance column, and MUST NOT
  offer export, printing or sharing. Those belong to the separate statement
  feature; this list exists so the user can correct a mistake.
- **FR-010**: Deleting an entry or a person MUST require an explicit confirmation
  that names what will be removed, and for a person MUST state how many entries
  will be removed with them.
- **FR-011**: The system MUST retain deleted records rather than erasing them, so
  that a deletion can be reversed and so that a future sync can reconcile them.
  Deleted records MUST NOT appear in any list, balance, or total.
- **FR-011a**: Immediately after a deletion the system MUST offer a brief undo.
  Taking it MUST restore the record and every balance and total it affected,
  exactly as before the deletion. Deleting a person and undoing MUST restore that
  person together with all entries removed with them.
- **FR-011b**: Once the undo prompt has passed, this feature provides no further
  way to browse or restore deleted records. Retained records remain solely for a
  future sync or backup to reconcile.

**Balances and totals**

- **FR-012**: A person's balance MUST be derived by summing their entries and
  MUST NOT be stored as an editable value.
- **FR-013**: The system MUST display two separate totals across all people —
  total لك and total عليك — and MUST NOT display any net or combined figure.
- **FR-014**: Balances and totals MUST be computed and displayed per currency.
- **FR-014a**: Each person MUST occupy exactly one row in the people list. Where
  that person holds balances in more than one currency, every non-zero balance
  MUST be shown within that single row, each with its own currency and direction.
  A person MUST NOT be listed more than once, and no balance may be hidden behind
  a further interaction.
- **FR-014b**: The totals summary MUST show one pair of totals — لك and عليك — for
  each currency in use, and MUST NOT provide a filter that narrows the screen to a
  single currency while continuing to present its totals as the whole picture.
- **FR-014c**: The totals summary MUST occupy a collapsible bar at the bottom of
  the ledger, draggable upward to at most half the screen height. Collapsed, it
  MUST show لك and عليك for the default currency only. Expanded, it MUST show
  every currency in use.
- **FR-014d**: When collapsed and any currency other than the one displayed holds
  a non-zero balance, the bar MUST indicate that further currencies exist. A
  compact view MUST NOT let one currency's totals read as the user's whole
  position — the same misreading FR-014b forbids.
- **FR-014e**: Movement between the collapsed and expanded states MUST be
  animated and continuous, and MUST settle to one of the two states rather than
  resting part-way.
- **FR-015**: The system MUST NOT convert between currencies, apply an exchange
  rate, or present a total that spans more than one currency.
- **FR-016**: A balance of zero MUST be presented as settled, distinctly from a
  balance owing in either direction.
- **FR-017**: Balances MUST update immediately after an entry is added, edited,
  or deleted.

**Currency**

- **FR-018**: The system MUST support new Syrian lira, old Syrian lira, and US
  dollar as three distinct currencies.
- **FR-019**: Every entry MUST carry exactly one currency.
- **FR-020**: New entries MUST default to new Syrian lira.
- **FR-021**: The system MUST display each currency with a label that
  distinguishes old lira from new lira unambiguously.
- **FR-021a**: New Syrian lira and old Syrian lira MUST be recorded and displayed
  as whole numbers with no decimal places. US dollar MUST support two decimal
  places.
- **FR-021b**: When the selected currency has no decimal places, the amount field
  MUST NOT offer or require a decimal separator, and MUST reject an amount
  containing a fractional part rather than rounding it.

**Data integrity**

- **FR-022**: Monetary amounts MUST be recorded exactly as entered, with no
  rounding or precision loss, at every stage from input through storage to
  display.
- **FR-023**: Dates MUST be recorded as real dates, and the date a transaction
  happened MUST be kept separately from the time the record was created.
- **FR-024**: All recorded data MUST survive the app being closed, force-stopped,
  and the device restarted.
- **FR-025**: Every record MUST carry an identifier that is unique without
  needing a central authority, plus the time it was created and last changed, so
  that a future sync can be added without rewriting existing records.

**Offline and interface**

- **FR-026**: Every function of this feature MUST work with no network
  connection, and the app MUST NOT require or prompt for an account, sign-in, or
  registration.
- **FR-027**: All screens MUST be laid out right-to-left.
- **FR-028**: Amount entry MUST accept Eastern-Arabic digits (٠-٩) and Latin
  digits (0-9), and the Arabic decimal separator.
- **FR-029**: All user-facing text in this feature MUST be in Arabic.

### Key Entities

- **Person (حساب)**: someone the shopkeeper trades with. Has a name, an optional
  phone number and note, and a creation time. Holds many entries. Has no stored
  balance — the balance is always derived.
- **Entry (قلم)**: one movement of money, belonging to exactly one person. Has a
  positive amount, a direction (لك or عليك), a currency, the date it happened, an
  optional note, and creation and modification times.
- **Currency**: a unit of money an entry can be denominated in, with a display
  label and the number of decimal places it uses. New lira, old lira and USD are
  three separate currencies; the system holds no relationship or rate between
  them.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: A shopkeeper can add a person and record their first entry within
  60 seconds of opening the app for the first time, without instructions.
- **SC-002**: Recording a further entry against an existing person takes no more
  than 4 interactions once that person is on screen.
- **SC-003**: Every function works with the device in airplane mode, from a fresh
  install through to recording and viewing entries.
- **SC-004**: With 100 people and 2,000 entries recorded, the ledger list and any
  person's balance appear within 1 second on a low-end Android device.
- **SC-005**: For any sequence of recorded entries, the displayed balance equals
  the exact sum of those entries, verified across amounts including the largest
  supported value and values with decimal places.
- **SC-006**: Amounts entered in Eastern-Arabic digits produce balances identical
  to the same amounts entered in Latin digits, in 100% of cases.
- **SC-007**: No screen at any point displays a total that combines the two
  directions or more than one currency.
- **SC-008**: After force-stopping the app and restarting the device, 100% of
  previously saved people and entries are present and unchanged.
- **SC-009**: No user action deletes data without a confirmation that names what
  will be lost.

## Assumptions

- **Single user, single device.** The ledger belongs to the person holding the
  phone. Multi-device use is a later sync feature and is not considered here.
- **The three currencies are fixed in this feature.** Users cannot define their
  own currencies yet; new lira, old lira and USD cover the target market.
- **Currency decimal places** are fixed per currency: new lira and old lira are
  whole numbers, USD carries two decimals. The subunit of the lira has no
  practical circulation, and requiring a decimal on every entry would slow down
  the most common action in the app.
- **A person is identified by name**, not by phone number. Phone number is
  optional contact information and is not used to match or deduplicate people.
- **Entries are independent.** No entry references another, and there is no
  concept yet of settling a specific earlier entry.
- **Sort order** of the people list defaults to most recently active first, which
  matches how a shopkeeper works through a notebook.
- **No categories or tags.** The free-text note carries that information for now;
  every entry in the observed real-world data had a note.
- **Deleted records are retained indefinitely** in this feature. A retention or
  purge policy belongs with the backup feature.

## Out of Scope

Explicitly not part of this feature, each deferred to its own specification:

- Statements (كشف حساب) with a running balance column, sharing, and PDF or image
  export. This feature includes a plain per-person entry list for correcting
  mistakes (FR-009a); the statement as a document sent to the counterparty is
  separate.
- Backup, restore, and any cloud sync
- Accounts, sign-in, and anything requiring a server
- Search and filtering
- Categories, tags, and reports
- Reminders and recurring entries
- Transfers of a balance between two people
- Conversion between old and new Syrian lira
- Credit limits, supplier/customer classification, and grouping
- **App lock (PIN or biometric).** The ledger names customers and the exact sums
  they owe, and a shopkeeper's phone is routinely handed to staff, family and
  customers. Anyone opening the app can read all of it. This is a deliberate
  deferral, not an oversight: it is a self-contained surface that can be added
  later without altering how ledger data is stored. It SHOULD be specified before
  the app is distributed widely.
