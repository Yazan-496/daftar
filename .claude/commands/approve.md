---
description: Review gate for a feature — validate spec + plan, record APPROVED / CHANGES_REQUESTED / REJECTED in approval.md. A `high`-risk feature MUST be APPROVED here before /implement runs.
---

## User Input

```text
$ARGUMENTS
```

Expected: `<DECISION> "<rationale>" [reviewer=<name>]`
where `DECISION` ∈ `APPROVED | CHANGES_REQUESTED | REJECTED`.
You **MUST** consider the user input before proceeding (if not empty).

## Purpose

This command is the human review checkpoint added by the constitution
(Principles VI–VIII). It does **not** modify source code and does **not**
implement anything. It only reads `spec.md` + `plan.md`, validates them, and
writes the decision to `specs/<feature>/approval.md`.

`standard`-risk features may skip this command. `high`-risk features MUST pass it
with `APPROVED` before `/implement`.

## Outline

1. Run `.specify/scripts/powershell/check-prerequisites.ps1 -Json` from repo root
   and parse `FEATURE_DIR`. All paths must be absolute.

2. Read `FEATURE_DIR/spec.md` and `FEATURE_DIR/plan.md`. From `spec.md` header,
   read the `Risk:` tier (`standard` | `high`; default `standard` if absent).

3. **Parse the decision** from `$ARGUMENTS`: `APPROVED`, `CHANGES_REQUESTED`, or
   `REJECTED`, plus the rationale and optional `reviewer=`. If the decision is
   missing or invalid, STOP and ask the user for it once.

4. **Validate before recording** (abort and write nothing on failure):
   - `spec.md` exists and lists Functional Requirements + acceptance criteria
     (Acceptance Scenarios or `SC-`/`AC-` items).
   - `plan.md` exists and contains: Summary, an explicit **Files to change** list,
     and — for `Risk: high` — a **Rollback** section.
   - **Reviewer name** must be provided (`reviewer=<name>`). **Self-review is
     allowed** — the author may be the reviewer. (Record whoever signs off.)
   - For `APPROVED`: every acceptance criterion must map to a requirement.

5. **Write `FEATURE_DIR/approval.md`** with this structure:

   ```markdown
   # Review Gate: <feature>

   **Risk**: <standard|high>
   **Decision**: <APPROVED|CHANGES_REQUESTED|REJECTED>
   **Reviewer**: <name>
   **Date**: <YYYY-MM-DD>

   ## Rationale
   <rationale>

   ## Plan summary reviewed
   <2–3 lines summarizing the plan that was reviewed>

   ## Required follow-up actions
   <for CHANGES_REQUESTED: the specific changes the plan must address; else `none`>
   ```

6. **Report the outcome and next step:**
   - **APPROVED** → next: `/implement`. (Gate recorded; implement may run.)
   - **CHANGES_REQUESTED** → next: revise via `/plan`, then `/approve`
     again. Do NOT implement.
   - **REJECTED** → the feature is stopped; do NOT implement. Open a new spec to
     revisit.

## MUST NOT

- Do **not** modify source code or any file outside `FEATURE_DIR/approval.md`.
- Do **not** run `/implement` or create a branch.
- Do **not** record `APPROVED` for a `high` feature whose `plan.md` lacks a
  Rollback section. (Self-review is fine; a missing rollback is not.)
