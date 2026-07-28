---
description: Post-implementation review — verify the implementation satisfies the spec's acceptance criteria, only planned files changed (blast-radius), types/lint pass, and surface code-quality issues. Writes ai-review.md. Read-only — proposes fixes, does not apply them.
argument-hint: [feature] [base=dev]
allowed-tools: Read, Bash, Grep, Glob, Skill
---

## User Input

```text
$ARGUMENTS
```

# /ai-review

Run **after `/implement`** to check the implementation actually did the job.
This is read-only: it reports a verdict + findings, it does **not** edit code.

## Step 1 — Load context

1. Run `.specify/scripts/powershell/check-prerequisites.ps1 -Json -RequireTasks -IncludeTasks`
   and parse `FEATURE_DIR`.
2. Read `spec.md` (acceptance criteria / FRs + Risk tier), `plan.md` ("Files to
   change"), `tasks.md` (what was meant to be built), and `approval.md` if present.
3. Get the actual diff:
   ```
   git diff --name-only <base>...HEAD     # base default: dev
   git diff <base>...HEAD                  # for content review
   ```

## Step 2 — Checks (record each result)

1. **Acceptance-criteria coverage** — for **each** FR / acceptance scenario in
   `spec.md`, find the code that satisfies it (cite file:line). Mark
   ✅ met / ⚠️ partial / ❌ missing.
2. **Blast-radius** — every changed file MUST be in `plan.md`'s "Files to change".
   Flag any file changed that wasn't planned (scope creep), and any planned file
   NOT changed.
3. **Type/lint** — run the project's type check (e.g. `cd apps/frontend &&
   npx tsc --noEmit`) and report errors in the changed files. (Note if the repo's
   `lint` script is broken.)
4. **Code quality** — review the diff for correctness bugs, dead code, missed
   reuse, and simplification. For a deeper pass, invoke the built-in **`/code-review`**
   skill (or `/code-review high` for thoroughness).
5. **Constitution** — confirm Risk-tier rules held (e.g. high-risk had an APPROVED
   `approval.md`; no `observability`/auth files touched unless allowed).

## Step 3 — Write `FEATURE_DIR/ai-review.md`

```markdown
# Implementation Review: <feature>

**Date**: <YYYY-MM-DD>  **Reviewer**: <name>  **Verdict**: PASS | CHANGES NEEDED

## Acceptance criteria coverage
| Req | Status | Evidence (file:line) |
|-----|--------|----------------------|
| FR-001 | ✅ | ... |

## Blast-radius
- Changed files vs plan: <in-scope / scope-creep list>

## Type / lint
- <result>

## Code-quality findings
- <bug/cleanup items, each with file:line + suggested fix>

## Verdict & next step
- PASS → move ClickUp ticket to "Ready For Developer Review"
- CHANGES NEEDED → fix the items above, then re-run /ai-review
```

## Step 4 — Report

Summarize: verdict, AC coverage (n/total met), scope-creep count, type errors,
top code-quality findings. If PASS, suggest updating the ClickUp ticket via
`/ticket-update <id> status="Ready For Developer Review" comment="..."`.

## MUST NOT
- Do **not** edit implementation files (read-only review). Propose fixes only.
