---
description: Create a GitHub pull request and optionally auto-approve it. Head branch defaults to the CURRENT branch; base defaults to dev. Uses the GitHub MCP if available, else the gh CLI.
argument-hint: [from=<head>] [to=<base>] [approve=no|yes] [title="..."]
allowed-tools: Bash, Read, Glob, ToolSearch
---

## User Input

```text
$ARGUMENTS
```

# /pull-request

Open a PR for a branch and (optionally) approve it.

## Params & DEFAULTS

| Param | Default | Notes |
|-------|---------|-------|
| `from` (head) | **current branch** (`git branch --show-current`) | the branch to merge |
| `to` (base) | **dev** | target branch |
| `approve` | **no** | `yes` auto-approves the PR after creating |
| `title` | generated | from the feature `spec.md` title or last commit |

## Steps

1. Resolve `head` = `from` or current branch; `base` = `to` or `dev`. If
   `head == base`, STOP and ask.
2. **Confirm** with the user: "Open PR `head → base`" (PRs are outward-facing).
3. Ensure the branch is pushed:
   ```
   git push -u origin <head>
   ```
4. **Generate title + body**:
   - title: from `specs/<head>/spec.md` heading, else the latest commit subject.
   - body: short summary + (if present) the spec's acceptance criteria and the
     `ai-review.md` verdict. Append the Claude Code attribution line.
5. **Create the PR** (GitHub MCP first, else gh):
   - MCP: `ToolSearch select:` a GitHub create-PR tool if a GitHub MCP server is
     connected; otherwise:
   - gh CLI:
     ```
     gh pr create --base <base> --head <head> --title "<title>" --body-file <file>
     ```
   - Idempotent: if a PR for `head` already exists, return its URL instead of a
     duplicate (`gh pr list --head <head> --json url`).
6. **Auto-approve (only if `approve=yes`)**:
   ```
   gh pr review <number> --approve --body "Approved"
   ```
   > ⚠️ GitHub **blocks approving your own PR**. If you authored it, this step
   > fails — report it and note that a different reviewer (or relaxed branch
   > protection) is required. Do not pretend it was approved.

## Report

PR URL (created or existing), base ← head, and the approval result (approved /
skipped / blocked-self-approval with the reason).

## MUST NOT
- Do **not** merge the PR (out of scope unless explicitly asked).
- Do **not** claim self-approval succeeded if GitHub rejected it.
- Do **not** use `--no-verify` or bypass hooks.
