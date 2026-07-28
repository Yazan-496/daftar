---
description: Read a ClickUp ticket by ID and show its full details (status, assignee, priority, estimate, fields, description, subtasks). Uses the ClickUp MCP, REST API as fallback.
argument-hint: <taskId>
allowed-tools: Read, Bash, ToolSearch
---

## User Input

```text
$ARGUMENTS
```

# /ticket-read

Read a ClickUp ticket and present it. **Required:** a task ID (e.g. `86ey3uupz`).
If missing, ask once.

## Defaults / config

- Workspace: **Ramaaz Co** `90182710436`
- Token: read `CLICKUP_API_KEY` from `.mcp.json` (gitignored) when using REST.

## How to fetch (MCP first, REST fallback)

1. **Prefer the ClickUp MCP**: load it via ToolSearch (`select:mcp__clickup__get_task`)
   and call the get-task tool with the ID. If the MCP errors (paywall /
   unavailable), fall back to REST.
2. **REST fallback** (Bash):
   ```
   TOKEN=$(python -c "import json;print(json.load(open('.mcp.json'))['mcpServers']['clickup']['env']['CLICKUP_API_KEY'])")
   curl -s -H "Authorization: $TOKEN" "https://api.clickup.com/api/v2/task/<id>?include_markdown_description=true&include_subtasks=true"
   ```

## Output

Present a compact summary:
- Name, ID, URL
- Status, Priority, Assignee(s)
- Time Estimate (h), List / Folder / Space
- Custom fields (or "none configured")
- Subtasks (id · name · estimate · status), if any
- The description body (User Story + Acceptance Criteria)
