---
description: Create a ClickUp ticket from a feature spec (rdb standard, no metadata in body). Params with defaults; >5h auto-splits into subtasks (Principle X). Drafts first, then posts via ClickUp MCP (REST fallback).
argument-hint: <feature|spec path|description> [list=...] [assignee=...] [priority=Normal] [status="to do"] [estimate=Nh] [tests=no]
allowed-tools: Read, Bash, ToolSearch, Glob
---

## User Input

```text
$ARGUMENTS
```

# /ticket-create

Create a ClickUp ticket following the rdb standard
(`docs/workflow/clickup-ticket-standard.md`).

## Params & DEFAULTS

| Param | Default | Notes |
|-------|---------|-------|
| `list` | **Product backlog** `901818925046` | target list |
| `assignee` | **Yazan Adanof** `302565121` | |
| `priority` | **Normal** (3) | Urgent=1, High=2, Normal=3, Low=4 |
| `status` | **to do** | only set a real board status; "Planned" doesn't exist yet |
| `estimate` | derive from `plan.md` | hours |
| `tests` | **no** (omit Test Cases) | set `tests=yes` to include them |
| workspace | **Ramaaz Co** `90182710436` | |

## Rules (MUST)

1. **Build the body from the feature's `spec.md`** (User Story + grouped Acceptance
   Criteria in the standard's sub-sections). Omit Test Cases unless `tests=yes`.
2. **Never embed metadata** (Backbone/Actor/Priority/Risk/Status) as text in the
   body — those go in ClickUp fields only; if a field isn't configured, omit it.
3. **Principle X (max 5h):** if `estimate > 5h`, split into subtasks (1–5h each)
   from `plan.md` phases. Parent holds Story+AC; each subtask holds its slice +
   its own estimate; reduce the parent's own estimate so it isn't double-counted.
4. **Draft first → confirm → post.** Show the parent (+ subtasks) draft and wait
   for the user's "post it" before writing to ClickUp.

## How to post (MCP first, REST fallback)

- **Prefer ClickUp MCP**: ToolSearch `select:mcp__clickup__create_task`, then call
  create-task (parent first, then subtasks with the parent id). If it errors
  (paywall/unavailable), fall back to REST.
- **REST fallback** (Bash): read the token from `.mcp.json`, then
  `POST https://api.clickup.com/api/v2/list/<list>/task` with
  `{name, markdown_content, assignees:[id], priority, status, time_estimate(ms)}`;
  subtasks add `"parent":"<parentId>"`.

## Report

Parent ID + URL, subtask IDs + estimates, assignee, priority, status, and any
fields/statuses skipped because the board isn't configured for them.
