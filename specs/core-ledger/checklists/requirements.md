# Specification Quality Checklist: Core Ledger (الدفتر الأساسي)

**Purpose**: Validate specification completeness and quality before proceeding to planning
**Created**: 2026-07-29
**Feature**: [spec.md](../spec.md)

## Content Quality

- [x] No implementation details (languages, frameworks, APIs)
- [x] Focused on user value and business needs
- [x] Written for non-technical stakeholders
- [x] All mandatory sections completed

## Requirement Completeness

- [x] No [NEEDS CLARIFICATION] markers remain
- [x] Requirements are testable and unambiguous
- [x] Success criteria are measurable
- [x] Success criteria are technology-agnostic (no implementation details)
- [x] All acceptance scenarios are defined
- [x] Edge cases are identified
- [x] Scope is clearly bounded
- [x] Dependencies and assumptions identified

## Feature Readiness

- [x] All functional requirements have clear acceptance criteria
- [x] User scenarios cover primary flows
- [x] Feature meets measurable outcomes defined in Success Criteria
- [x] No implementation details leak into specification

## Notes

Validation performed 2026-07-29. Two issues were found and fixed before this
checklist was marked complete:

1. **Implementation detail leaked into requirements.** The original description
   named SQLite, integer minor units, UUID primary keys, and `deleted_at`
   columns. These are storage decisions, not user requirements, and belong in
   `plan.md`. They were restated as observable behaviour: FR-022 (amounts
   recorded exactly, no precision loss), FR-025 (identifier unique without a
   central authority, plus created/changed times), FR-011 (deleted records
   retained and excluded from all views). The underlying constraints still bind
   the implementation — they are mandated by constitution Principle II — but the
   spec now states *what must be true for the user*, which is testable without
   knowing the storage engine.

2. **Success criteria referenced technology.** An early draft measured
   "SQLite query time"; SC-004 now measures what the user observes — list and
   balance visible within 1 second at 100 people / 2,000 entries.

Constitution alignment checked against v1.0.0:

- Principle I (offline, no login wall) → FR-026, SC-003
- Principle II (ledger integrity) → FR-011, FR-012, FR-022, FR-023, FR-024,
  FR-025, SC-005, SC-008
- Principle III (never netted) → FR-013, SC-007, Story 2 scenario 2
- Principle IV (multi-currency, no conversion) → FR-014, FR-015, FR-018, Story 3
- Principle V (Arabic-first) → FR-027, FR-028, FR-029, SC-006
- Principle IX (verified by tests and on device) → SC-003, SC-004, SC-008 are
  device-observable; the remainder are unit-testable

Risk tier is `standard` per Principle VI: this feature creates new tables and
new screens, and does not touch authentication, backup, restore, sync, import,
or currency conversion. No `/approve` gate is required before `/implement`.

**Clarification session 2026-07-29** resolved five items; requirement count rose
from 29 to 37. Two were genuine defects in the spec rather than missing detail:

- FR-011 promised that a deletion "can be reversed" while no requirement gave the
  user any way to reverse one. Now backed by FR-011a (undo immediately after
  deletion) and bounded by FR-011b.
- FR-009 allowed editing an individual entry while "Statements" sat in Out of
  Scope, leaving no route to reach an entry. Resolved by FR-009a/FR-009b: a plain
  per-person entry list for corrections, with the running-balance statement and
  sharing still deferred.

App lock was added to Out of Scope as a conscious deferral. It had been absent
from both the requirements and the exclusions, which made it an oversight rather
than a decision.
