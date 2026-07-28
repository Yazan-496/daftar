---
description: Update a ClickUp ticket by ID — status, assignee, priority, estimate, add a comment, or replace the body. Only the params you pass change. Uses the ClickUp MCP, REST API as fallback.
argument-hint: <taskId> [status=...] [assignee=...] [priority=...] [estimate=Nh] [comment="..."] [body=fromSpec]
allowed-tools: Read, Bash, ToolSearch, Glob
---

## User Input

```text
$ARGUMENTS
```

# /ticket-update

Update an existing ClickUp ticket. **Required:** a task ID. Only the params
provided are changed (everything else is left as-is).

## Params & DEFAULTS

| Param | Default | Notes |
|-------|---------|-------|
| `taskId` | — (required) | e.g. `86ey3uupz` |
| `status` | unchanged | must be a real board status (e.g. `to do`); warn if it doesn't exist |
| `assignee` | unchanged | default identity **Yazan Adanof** `302565121` if `assignee=me` |
| `priority` | unchanged | Urgent=1, High=2, Normal=3, Low=4 |
| `estimate` | unchanged | hours → ms |
| `comment` | none | adds a comment to the ticket |
| `body` | unchanged | `body=fromSpec` rebuilds the description from the feature `spec.md` (rdb standard, no metadata text) |

## Rules (MUST)

1. **Only change what's passed.** Don't touch unspecified fields.
2. **Never embed metadata** in the body (Backbone/Actor/Priority/Risk/Status) —
   those are fields; if a field isn't configured on the board, say so and skip it.
3. **Draft body/comment → confirm → post** before writing to ClickUp.
4. If a requested `status` or custom field doesn't exist on the board, **report it
   and skip** (don't guess a different one).
5. Principle X: if you raise `estimate` above 5h, recommend splitting into subtasks.

## How to apply (MCP first, REST fallback)

- **Prefer ClickUp MCP**: ToolSearch
  `select:mcp__clickup__update_task,mcp__clickup__create_comment`, then call them.
  If it errors (paywall/unavailable), fall back to REST.
- **REST fallback** (Bash): read the token from `.mcp.json`, then
  `PUT https://api.clickup.com/api/v2/task/<id>` with the changed fields
  (`status`, `priority`, `assignees:{add:[],rem:[]}`, `time_estimate`,
  `markdown_content`); comments via `POST .../task/<id>/comment`.

## Report

Echo which fields changed (old → new), the URL, and anything skipped because the
board lacks that status/field.
