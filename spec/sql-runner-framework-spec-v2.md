# SQL Runner Framework Specification
**Version:** 2.0 — Amended  
**Status:** Resolved (16 issues incorporated)

---

## 1. Goals

- Deterministic execution of SQL scripts with explicit ordering
- Clear, debuggable logs with two verbosity levels
- Strict propagation of failures via exit codes
- One-file-per-artifact for traceability
- Support for selective cleanup and full teardown
- Codex/CI-friendly execution model
- No dependency inference (manual ordering only)

---

## 2. Non-Goals

- No automatic dependency graph resolution
- No Liquibase-style change tracking
- No implicit schema diffing
- No hidden execution (all SQL must be visible or materialised)

---

## 3. Core Principles

1. Explicit over implicit
2. Artifacts are first-class units
3. Execution must be observable
4. Failure must be unambiguous
5. Logs must be sufficient for offline diagnosis
6. Same runner for deploy and test

---

## 4. Directory Structure

```
db/
  tables/
  triggers/
  indexes/
  synonyms/
  views/
  types/
  package_specs/
  package_bodies/
  type_bodies/
  jobs/
  standalone/                        (empty in road-kit)
api/
  modules/
    <module_name>/
      module.create.sql
      module.drop.sql
      privileges.create.sql
      privileges.drop.sql
deploy/
  create/
    00_full.sql
    05_types.sql
    10_tables.sql
    15_triggers.sql
    20_indexes.sql
    30_synonyms.sql
    40_views.sql
    60_package_specs.sql
    65_contexts.sql
    70_package_bodies.sql
    75_type_bodies.sql
    80_standalone.sql.tmpl                 (template, local JWT scaffold)
    80_standalone.external_oidc.sql.tmpl   (template, external provider)
    80_standalone.generated.sql            (rendered, not in git)
    85_jobs.sql
    90_rest.sql
    90_rest_auth.generated.sql             (rendered, not in git)
    95_data.sql
    96_assertions.sql
    97_demo.sql                            (optional, not run by 00_full.sql)
    98_deploy_record.sql
    99_verify.sql
    generated/
      96_contract.sql                      (generated, in git)
  drop/
    00_full.sql
    97_demo.sql                            (not run by 00_full.sql)
    96_assertions.sql
    90_rest.sql
    85_jobs.sql
    80_standalone.sql
    75_type_bodies.sql
    65_contexts.sql
    70_package_bodies.sql
    60_package_specs.sql
    40_views.sql
    30_synonyms.sql
    20_indexes.sql
    15_triggers.sql
    10_tables.sql
    05_types.sql
  test/
    00_test_setup.sql
test/
  smoke/
  plsql/
  contract/
  endpoint/
  agents/
  skill/
  mcp/
  cloudflare/
logs/                                      (not in git)
  <env>/
    runs/
bin/
  run-sql.sh
  sql/                                     (SQL and shell helpers of the runner)
config/
  connections.conf                         (not in git; copy connections.conf.example)
```

`bin/render-auth-config.sh` writes the two files whose names end in `.generated.sql`. They hold values for one environment, so render them again before you deploy to a different environment.

---

## 5. Artifact Rules

### 5.1 One File per Artifact

Each artifact must be defined in a single file.

Examples:

```
db/tables/customer.create.sql
db/views/customer_summary_v.create.sql
db/package_specs/customer_api.pks
db/package_bodies/customer_api.pkb
```

### 5.2 Partner Drop Scripts

Where applicable, artifacts must have a drop script:

```
customer.create.sql
customer.drop.sql
```

Drop scripts must:

- Succeed if object does not exist
- Raise only on unexpected errors

### 5.3 Table and Column Comments

Every table and every column must have a comment. The `comment on table` and `comment on column` statements go in the table's create script, after the block that creates the table. They then run on every deploy, so a changed comment reaches a table that already exists.

`deploy/create/99_verify.sql` enforces this. It checks every table in the schema, including tables that an application adds, and raises ORA-20000 with the names of any table or column that has no comment. It skips the tables Oracle creates for its own use, such as recycle bin, Oracle Text and materialized view log tables.

The content of a comment is a convention that nothing checks. A table comment says what one row is. A column comment gives the unit, the allowed values and the meaning of null, where these apply.

### 5.4 Assertions

`CREATE ASSERTION` statements belong in `deploy/create/96_assertions.sql`, after the seed data. An assertion is checked against the existing rows when it is created, so seed data that breaks a rule fails the deploy at this step.

Write joins inside an assertion as a comma-separated `from` list with the join condition in the `where` clause. Oracle AI Database 26ai rejects `JOIN ... ON` in an assertion with ORA-08735, reported inside ORA-08689. The schema needs the `CREATE ASSERTION` privilege, which `admin/grant-schema-privileges.sql` grants.

### 5.5 Changes to an Existing Table

A table create script ignores ORA-00955, so that a full deploy can run again on a schema that already has the table. The deploy leaves the existing table as it is. A new column in the create script does not reach it. Write a separate `ALTER TABLE` script for an existing schema, and run it before the full deploy.

---

## 6. Precedence Model

Deployment order is fixed by precedence classes:

```
05_types            object and collection types used by tables
10_tables
15_triggers
20_indexes
30_synonyms
40_views
60_package_specs
65_contexts         application contexts, which name a package
70_package_bodies
75_type_bodies
80_standalone       settings for this environment and the ORDS JWT profile (generated)
85_jobs
90_rest
95_data
96_assertions       after the seed data that they check
99_verify
98_deploy_record    runs after 99_verify
```

`98_deploy_record.sql` runs after `99_verify.sql`, although its number is lower, so that a deploy record is written only when the checks have passed (Section 6.2).

`97_demo.sql` and `generated/96_contract.sql` are not part of the full deploy. Section 6.3 describes them.

Rules:

- No cross-class violations
- Manual ordering within each class
- No automatic dependency resolution

Teardown runs in reverse order, with two exceptions. Assertions are dropped first, because a remaining assertion blocks the rebuild. Contexts are dropped before the package bodies. Section 16 gives the order.

### 6.1 Master Orchestration Scripts

`deploy/create/00_full.sql` and `deploy/drop/00_full.sql` are manually maintained master orchestration scripts. They `@`-reference the numbered scripts in explicit order and contain no business logic. They are the standard entry points for a full deploy or full teardown.

Each reference sits between two calls to `bin/sql/log.sql`, which write a timestamped line when the step begins and ends. The runner uses these lines to name the failed step. The start of `deploy/create/00_full.sql`:

```sql
prompt === full deploy ===
@bin/sql/log BEGIN deploy/create/05_types.sql
@deploy/create/05_types.sql
@bin/sql/log END deploy/create/05_types.sql
@bin/sql/log BEGIN deploy/create/10_tables.sql
@deploy/create/10_tables.sql
@bin/sql/log END deploy/create/10_tables.sql
```

The remaining steps follow in the order given in Section 6.

### 6.2 Deploy Record

A full deploy that reaches its end writes one row to the `road_deploys` table. The row records which commit built the schema:

| Column | Content |
|---|---|
| `run_id` | Run id from `run-sql.sh`, which is also the name of the run log |
| `script` | `deploy/create/00_full.sql` |
| `release_tag` | Git tag on the commit, or null when the commit has no tag |
| `git_describe`, `git_commit` | Output of `git describe --tags --always --dirty`, and the full commit hash |
| `git_dirty` | `Y` when the working tree had uncommitted changes |
| `contract_version` | Version in `contract/<APP_NAME>.gsc.json`, or null when the application has no contract file |
| `session_user`, `proxy_user` | Database user of the deploy, and the proxy user if there was one |

The table also has an identity key, `deploy_id`, and the time of the deploy, `deployed_at`.

`98_deploy_record.sql` gets the git and contract values from `bin/deploy-stamp.sh`. That script stops the deploy if `SQL_RUNNER_RUN_ID` is not set. Only `run-sql.sh` sets it, so a full deploy must run through `run-sql.sh`. The project must also be a git working tree, and `node` must be available when there is a contract file.

Running one numbered script writes no row. A development schema can therefore hold newer code than its last row says. The framework does not update or delete rows, but dropping the schema's tables removes them.

### 6.3 Scripts Outside the Full Deploy

**`deploy/create/97_demo.sql`** installs the todo demo: a table, a trigger, indexes, packages, ORDS routes, roles and permissions. Run it after `00_full.sql`. An application that has its own model leaves it out. It loads the governed surface contract as its last deployment step, by calling `generated/96_contract.sql`.

**`deploy/create/generated/96_contract.sql`** loads the contract into the `road_contract` table, from which `GET /contract/` and the version on each response are read. `scripts/contract-to-sql.mjs` generates it from `contract/<APP_NAME>.gsc.json`. Run it separately in these cases:

- The application has a contract and does not install the demo.
- The contract has changed since the demo was installed.

```bash
node scripts/contract-to-sql.mjs
bin/run-sql.sh --env <env> --script deploy/create/generated/96_contract.sql
```

`contract_version` in the deploy record comes from the contract file. It does not show that the contract was loaded.

---

## 7. Script Types

### 7.1 Create Scripts

- Use plain DDL where possible
- Fail on error
- No silent drops

### 7.2 Drop Scripts

- Use guarded dynamic SQL where needed
- Must be idempotent
- Must not mask unexpected errors

### 7.3 Generated Scripts (Dynamic DDL)

- Must be materialised to file
- Must be executed via runner
- Must be logged

### 7.4 Data Scripts

Data scripts (executed at `95_data`) must follow these rules:

- Must use `MERGE` or `INSERT ... WHERE NOT EXISTS` — plain unconditional `INSERT` is not permitted
- Must be idempotent — safe to run multiple times without error or duplicate data
- Must not use `TRUNCATE` or `DELETE` without a comment in the script header explicitly documenting the intent and risk
- Begin with the two `whenever` lines in Section 8

---

## 8. SQL Script Contract

Every executed SQL script must begin with:

```sql
whenever oserror exit failure rollback
whenever sqlerror exit failure rollback
```

Use `exit failure`. Do not use `exit sql.sqlcode`: an exit code keeps only the low 8 bits of the number, so an error whose number is a multiple of 256, such as ORA-01536, would exit with 0.

The runner applies these settings before it runs the script (`bin/sql/session.sql`):

```sql
set feedback on
set timing on
set serveroutput off
set define off
set sqlblanklines on
```

A script that prints with `dbms_output` must turn it on with `set serveroutput on size unlimited`, and turn it off again at its end. Scripts called with `@` share one session, so a setting left on applies to the scripts that follow.

**Note:** The runner sets `set define off` before every script. Scripts must not rely on SQLcl substitution variables (`&var`). Any script that genuinely requires substitution variable behaviour must explicitly re-enable it with `set define on` at its own top, and set it off again at its end.

---

## 9. Test and Assertion Model

### 9.1 assert_true Procedure

**Status: not present in road-kit.** `db/standalone/` is empty, and `deploy/test/00_test_setup.sql` is a placeholder that creates nothing. The PL/SQL test packages define their own private assertion procedures (Section 9.3).

An application that wants a shared assertion procedure can create `db/standalone/assert_true.prc` with the definition below. Deploy it from `deploy/test/00_test_setup.sql`, and do not add it to `deploy/create/00_full.sql`, because it is only for tests. Run `00_test_setup.sql` before any test that uses it.

Definition:

```sql
create or replace procedure assert_true(
  p_condition boolean,
  p_message   varchar2
) is
begin
  if not nvl(p_condition, false) then
    raise_application_error(-20000, p_message);
  end if;
end;
/
```

### 9.2 Test Output Format

Optional structured output:

```
[TEST] name
[PASS] message
[FAIL] message
[RESULT] PASS|FAIL
```

A failed test must raise an error, so that `whenever sqlerror` ends the run with a non-zero exit.

### 9.3 Test Directories

**`test/smoke/`**  
Fast checks to run after a deploy. `00_smoke.sql` is the only script, and it calls `health_api.get_status`.

**`test/plsql/`**  
`run-framework-tests.sql` runs the PL/SQL test packages. Each suite is a package named `<object_name>_test` with a `run_all` procedure. The packages are deployed with the other packages, and the suite for the demo is deployed by `97_demo.sql`. The runner script calls every suite, including the demo's, so the demo must be installed.

**`test/contract/`**  
Node scripts that check the governed surface and governed state contracts. They are not behavioural tests of packages.

The other directories under `test/` hold endpoint, agent, skill, MCP and Cloudflare tests. `automated-testing-strategy-v1.md` describes how to run them.

---

## 10. Runner CLI

```bash
bin/run-sql.sh --env <env> --script <file.sql> [--log-level normal|debug]
bin/run-sql.sh --query (--env <env> | --connection <saved connection>) [--script <file.sql>] [--allow-errors] [-- <args>]
```

The first form is a normal run. Use it for a script that changes the database. The second form is query mode, for a script or short statement that reads a value. Query mode writes no log. `run-sql-sh-spec-v2.md` Section 3.4 describes it.

Arguments of a normal run:

- `--env` (required): environment name
- `--script` (required): SQL script path, absolute or relative to project root
- `--log-level` (optional): `normal` or `debug`, default = `normal`

The runner finds the project root from its own location and starts SQLcl there, so `@` references inside scripts are relative to the project root. It can be called from any directory.

---

## 11. Environment Model

`config/connections.conf` maps each environment to a named SQLcl CONNMGR connection. The file is not in git. Copy `config/connections.conf.example` and edit it:

```
dev=app_dev
test=app_test
prod=app_prod
```

The environment variable `SQL_RUNNER_CONFIG` can name a different file. Section 11.2 describes two optional settings.

Connections are managed via SQLcl CONNMGR. No inline credentials are permitted.

### 11.1 CONNMGR as Prerequisite

CONNMGR connections must be provisioned before using the framework. The runner does not create them.

**Developer setup (once per environment):**

```bash
sql /nolog
```

Then, at the SQLcl prompt:

```
conn -cloudconfig <path to wallet zip> -save app_dev -savepwd <user>/<password>@<tns_alias>
```

**CI setup:**  
Connections must be provisioned as part of the pipeline setup step, before any `run-sql.sh` call.

A `bin/setup-connections.sh` helper script is a possible later addition (Section 18).

### 11.2 Connection Guard

The runner checks a connection before it uses it, and again before each connect inside the session. It refuses the connection in these cases:

- The connection is not in `config/connections.conf`.
- The connection is protected, and the environment variable `ALLOW_PROD_SQL` is not `yes`. A connection is protected when its environment is named `prod` or starts with `prod_`, or when the file contains the line `protected=yes`.

The optional line `expect_db=<database name>` makes the runner compare the database it reached with that name. A different database fails the run. The runner prints a warning when the line is absent. Both settings apply to every connection in the file. To keep separate settings for production, use a second file and select it with `SQL_RUNNER_CONFIG`.

---

## 12. Logging Model

### 12.1 Log File Location

Each run produces one log file:

```
logs/<env>/runs/<timestamp>_<script_base>_<pid>.log
```

Example:

```
logs/dev/runs/20260418_131455_customer_create_12345.log
```

Where:
- `<timestamp>` = `YYYYMMDD_HHMMSS`
- `<script_base>` = `basename` of script path, `.sql` extension stripped, with every character other than a letter, digit or `_` replaced by `_`
- `<pid>` = shell PID (`$$`)

The runner must create the parent directory if needed. If directory creation fails, the runner must print a clear error to stderr and exit with code 2 without invoking SQLcl.

### 12.2 Log Levels

**Normal**

Console shows:

- start/end
- script name
- environment
- exit code
- log location
- on failure, the failed step and the first error

SQLcl output is written to the log file only. Runner lifecycle messages are printed to console separately via `echo`.

**Debug**

Console shows the same lines and the full SQLcl output. Debug mode does not turn on `set echo`.

In both modes, full raw SQLcl output (stdout and stderr) must be written to the log file.

### 12.3 Log Content Requirements

Each log must contain:

```
[INFO] START
[INFO] RUN_ID=<timestamp>_<script_base>_<pid>
[INFO] ENV=<env>
[INFO] CONNECTION=<connection_name>
[INFO] SCRIPT=<path as given>
[INFO] SCRIPT_PATH=<absolute path>
[INFO] SCRIPT_SHA256=<hash>
[INFO] GIT_COMMIT=<short hash>
[INFO] GIT_DIRTY=true|false
[INFO] LOG_LEVEL=<level>
[INFO] TIMESTAMP=<timestamp>
[INFO] LOG_FILE=<path>
[ACTION]
<SQLcl output>
[OUTCOME]
STATUS=SUCCESS|FAILURE
SQLCL_EXIT=<code>
[INFO] SQLCL_EXIT=<code>
[INFO] END
```

When `sqlite3` is installed, the runner also indexes each run in `.codex/db-history.sqlite`. The `bin/db-history-*.sh` scripts read that index. `logs/` and `.codex/` are not in git.

---

## 13. Exit Code Semantics

| Condition | Exit Code |
|---|---|
| Success | 0 |
| SQL error | non-zero |
| OS error | non-zero |
| Invalid object in the schema after the run | non-zero |
| Error text in the output although SQLcl returned 0 | 1 |
| Connection refused by the guard before SQLcl starts | 2 |
| Connection map missing | 2 |
| Script missing | 2 |
| Invalid env | 2 |
| Invalid arguments | 2 |
| Log directory creation failure | 2 |
| SQLcl not found | 127 |

Rules:

- Runner must return a non-zero SQLcl exit code unchanged. The Oracle error number is in the log
- When SQLcl returns 0, the runner searches the log for lines such as `ORA-`, `PLS-`, `SP2-` and `Unknown Command`, and returns 1 if it finds one
- No swallowing of errors
- No "success with warnings" mode

---

## 14. Execution Model

All application SQL runs through the runner. The exceptions are the scripts in `admin/` that create or drop a schema or grant privileges to it. An administrator runs those in SQLcl.

Each run is one SQLcl session. The runner recompiles the schema and lists objects that are already invalid. It then runs the script, recompiles again, and fails the run if any object in the schema is invalid. This includes objects that were invalid before the run, so an unrelated invalid object must be fixed or dropped before a run can succeed.

Example — single artifact:

```bash
run-sql.sh --env dev --script deploy/create/10_tables.sql
```

Example — full deploy:

```bash
run-sql.sh --env dev --script deploy/create/00_full.sql
```

Example — generated script:

```bash
run-sql.sh --env dev --script deploy/create/80_standalone.generated.sql
```

---

## 15. Orchestration Scripts

Orchestration scripts:

- Define order explicitly
- Only reference artifact scripts via `@`
- Contain no business logic

Example:

```sql
prompt === tables ===
@db/tables/customer.create.sql
@db/tables/order_header.create.sql
```

### 15.1 REST Module Assembly

`deploy/create/90_rest.sql` is a manually maintained orchestration script. It `@`-references each module's scripts in explicit order. Adding a new ORDS module requires manually adding the references.

Example:

```sql
prompt === rest modules ===
@api/modules/customer/module.create.sql
@api/modules/customer/privileges.create.sql
@api/modules/orders/module.create.sql
@api/modules/orders/privileges.create.sql
```

---

## 16. Teardown Model

Teardown scripts:

- Call partner drop scripts
- Follow reverse precedence
- Must be safe for repeated execution

`deploy/drop/00_full.sql` is the master teardown entry point. It runs the drop scripts in this order: 96, 90, 85, 80, 75, 65, 70, 60, 40, 30, 20, 15, 10, 05. It removes every table with its rows, including the stored UI files, the signing key and the deploy records. There is no backup step.

It does not drop the demo. If the demo is installed, drop it first:

```bash
bin/run-sql.sh --env dev --script deploy/drop/97_demo.sql
bin/run-sql.sh --env dev --script deploy/drop/00_full.sql
```

Running only `00_full.sql` leaves demo objects that depend on dropped framework objects. They become invalid, and the runner fails the run with ORA-20990.

---

## 17. Codex Integration Contract

Codex must:

- Only call `run-sql.sh`, with `--query` for reads
- Never execute SQL directly
- Never embed credentials
- Always specify environment
- Treat non-zero exit as failure

---

## 18. Future Extensions (Not in v1)

- JSON log summaries
- Parallel test execution
- Retry for transient failures
- Expected-failure test mode
- Artifact metadata tagging
- `bin/setup-connections.sh` for CONNMGR provisioning

---

## 19. Key Rules Summary

- One artifact per file
- Partner drop scripts required where applicable
- Manual ordering only
- Precedence enforced
- Dynamic SQL must be materialised
- Runner is single execution entrypoint for application SQL
- Every table and column has a comment
- A full deploy runs through the runner, which the deploy record requires
- Non-zero means failure, always
- Data scripts must be idempotent
- Test utilities are never deployed to production schema
- CONNMGR connections must be provisioned before use
