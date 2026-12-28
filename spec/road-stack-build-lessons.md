# ROAD Stack Build Lessons

The lessons are technical problems met while building applications with React, ORDS, PL/SQL and Oracle
Autonomous Database. They are kept as skills in the `road` plugin, one for each topic, so that a coding
agent loads only the topic it is working on. This page lists them.

| Topic | Covers |
|---|---|
| [JavaScript in Oracle (MLE)](../plugins/road/skills/oracle-mle/SKILL.md) | JavaScript in the database (MLE) |
| [PL/SQL, SQL/JSON and parallel DML](../plugins/road/skills/oracle-plsql-json/SKILL.md) | SQL/JSON; PL/SQL; Parallel DML deadlocks |
| [Session context and row-level security](../plugins/road/skills/oracle-vpd-context/SKILL.md) | Session context and application contexts; Row-level security (VPD) |
| [ORDS and JWT sign-in](../plugins/road/skills/ords-jwt/SKILL.md) | ORDS; JWT validation, signing keys and credentials |
| [ONNX models and DBMS_VECTOR](../plugins/road/skills/oracle-vector-models/SKILL.md) | ONNX models and `DBMS_VECTOR` |
| [MCP tool servers on Autonomous Database](../plugins/road/skills/oracle-mcp-tools/SKILL.md) | MCP tool servers on Autonomous Database |
| [SQLcl, run-sql.sh and shell scripts](../plugins/road/skills/sqlcl-shell/SKILL.md) | SQLcl, `run-sql.sh` and shell scripts |
| [React, npm and Vite](../plugins/road/skills/react-build/SKILL.md) | npm, TypeScript and Vite; React and browser clients |
| [Testing database applications](../plugins/road/skills/stack-testing/SKILL.md) | Testing |

## Install the plugin

In Claude Code, run these once. They install the skills for every project on the computer:

```bash
claude plugin marketplace add simongriffiths/road-kit
```

```bash
claude plugin install road@road-kit
```

Without the plugin, read the pages above for the topics your work touches.

## Add a lesson

Where a script or test can catch the problem, write that check. Otherwise add the entry to the skill for
its topic: what fails, why, and what to do. Leave out private names, addresses and databases.
