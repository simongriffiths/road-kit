---
name: oracle-mcp-tools
description: Known problems with MCP tool servers and AI agent tools on Oracle Autonomous Database. Use before publishing or debugging database tools for an agent.
---

# MCP tool servers on Autonomous Database

Each entry says what fails, why where that is known, and what to do. The database entries were tested on
Oracle AI Database 26ai (23.26.3.2.0) unless the entry says otherwise. They are findings from real builds,
not Oracle documentation, so test an entry on your own version before you design around it.

These entries come from a trial of the MCP server built into Autonomous Database Serverless
(`DBMS_CLOUD_AI_AGENT`).

## `USER_CLOUD_AI_AGENT_TOOLS` does not exist

Oracle's sample verification SQL uses this view. On 23.26.3.2.0, `all_views`, `dba_views` and `all_tables`
had nothing matching `%CLOUD_AI_AGENT%` except the package synonym. `DBMS_CLOUD_AI_AGENT.LIST_TOOLS(team_name)`
raises `ORA-20053: Team name must be provided` for tools registered without a team. To check a tool, call
`DBMS_CLOUD_AI_AGENT.GET_DEFINITION('TOOL', tool_name, NULL)`, which returns the `CREATE_TOOL` text and the
current `status`.

## The caller's identity is in `MCP_SERVER_ACCESS_CONTEXT$`

Oracle's documentation uses two other names, `MCP_SERVER_ACCESS_CONTEXT` and `MCP_SERVER_CONTEXT$`. Both
return NULL with no error. During an MCP call, `USERENV` does not identify the caller: `SESSION_USER` and
`AUTHENTICATED_IDENTITY` show the service account `C##CLOUD$SERVICE`, and `CURRENT_USER` shows the owner of
the function. A row-level policy must use `USER_IDENTITY` from `MCP_SERVER_ACCESS_CONTEXT$`. The result was
the same with a bearer token and with interactive OAuth.

## Every tool parameter is marked as required

`CREATE_TOOL` generates an `inputSchema` with `"required": true` for every parameter, even when the PL/SQL
function treats it as optional. The server enforces this:

- Leaving a parameter out fails with `ORA-20001: Required parameter '<NAME>' ... not provided in JSON input`.
- Sending a JSON `null` gives HTTP 500 with a Java stack trace in the body.
- Sending an empty string `""` works, and reaches PL/SQL as NULL.

Say in the tool's description that an empty string means "no value".

## Parameter names are returned in upper case

`tools/list` shows parameter names in upper case, whatever case was used in `CREATE_TOOL`. Clients build
their calls from `tools/list`, so this normally causes no problem.
