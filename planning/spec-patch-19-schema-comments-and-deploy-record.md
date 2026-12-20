# Specification Patch 19 — Schema Comments and the Deploy Record

**Applies to:** the framework's table create scripts (`db/tables/`), the full deploy chain
(`deploy/create/`, `deploy/drop/`) and one new helper script in `bin/`. No ORDS, API or contract
change.
**Status:** agreed 20 December 2026: Simon approved both parts, to be built before the redeploy to
the recreated roadkitdb.
**Answers:** road-atlas AGENTS.md section 8, open question "Git and the database drift apart",
remedy 1 (a deploy record written to the database). Remedies 2 and 3 are not part of this patch.
road-atlas F-18 (SQLcl `project` and Liquibase) stays open; this patch does not adopt it.

## 1. Why

On 20 December 2026, 4 of road-kit's 18 tables and 3 of about 119 columns had comments in the data
dictionary. Most create scripts explain their table in a `--` header, but that text never reaches
the database. Nothing in a database recorded which release or commit built it. The run history
(`.codex/db-history.sqlite`) records a commit per run, but it lives on one machine, and 231 of its
261 runs were made from a tree with uncommitted changes.

## 2. Schema comments

### 2.1 The rule

Every table the framework creates, and every column of it, has a `comment on` statement in the
table's create script. This includes the demo table `demo_todos`.

A table comment says what one row is and what the table is for, in one or two sentences, and names
the spec section that defines it where there is one. A column comment says what the value means:
its unit, its allowed values, what null means, and where it comes from if not obvious. A comment
does not restate the column's name or type.

The comment statements sit after the `create table` block, outside its ORA-955 wrap. They are
idempotent, so rerunning a create script on an existing schema adds or updates the comments
without touching the table.

### 2.2 The check

`deploy/create/99_verify.sql` fails the deploy (`raise_application_error`) if any table in the
schema, or any column of one, has no comment. Tables Oracle creates for its own use are skipped:
recycle-bin, Oracle Text, vector-index and materialized-view-log tables, and nested or secondary
tables. The error lists each table or `table.column` that is missing a comment.

The check covers every table in the schema, not a fixed list, so a table added later without
comments fails its first deploy.

### 2.3 Consumers

A ROAD application deployed with road-kit's chain also runs this check over its own tables. Before
adopting this version of road-kit, an application adds comments to its own tables.

## 3. The deploy record

### 3.1 The table

`road_deploys` holds one row per successful full deploy. It is not application data. The framework
writes it only at the end of a deploy, and no framework code updates or deletes a row.

| Column | Meaning |
|---|---|
| `deploy_id` | Identity primary key. |
| `deployed_at` | When the row was written, `timestamp with time zone`. |
| `run_id` | The sql-runner run id (`SQL_RUNNER_RUN_ID`), which links the row to the run log and to the run history on the machine that ran it. |
| `script` | The deploy script that wrote the row, for example `deploy/create/00_full.sql`. |
| `release_tag` | The git tag on the commit deployed, if the commit is exactly a release tag; null otherwise. |
| `git_describe` | `git describe --tags --always --dirty` output, for example `v0.4.0-17-g2efea31-dirty`. |
| `git_commit` | The full commit hash deployed. |
| `git_dirty` | `Y` if the working tree had uncommitted changes, `N` if not. |
| `contract_version` | `envelope.contract_version` in the contract file (`contract/<APP_NAME>.gsc.json`) at the commit deployed, which the separate `deploy/create/generated/96_contract.sql` step loads into `road_contract`; null if the application has no contract file. |
| `session_user` | `sys_context('userenv', 'session_user')`. |
| `proxy_user` | `sys_context('userenv', 'proxy_user')`; null if not a proxy connection. |

The table and every column carry comments under section 2.

### 3.2 How the row is written

1. `bin/deploy-stamp.sh` runs in the shell, from the project root. It reads the git values in 3.1
   and the contract version from the contract file, and writes them as SQLcl `define` lines to `tmp/deploy_stamp_<run id>.sql`. It fails if
   `SQL_RUNNER_RUN_ID` is not set, because a deploy outside the runner is not allowed (AGENTS.md).
2. `deploy/create/98_deploy_record.sql` calls it with `host`, runs the file it wrote, removes the
   file, inserts the row and commits. It uses the same pattern `bin/sql/connect.sql` uses for the
   guard file.
3. `deploy/create/00_full.sql` runs `98_deploy_record.sql` last, after `99_verify.sql`. A row
   therefore means the deploy reached the end and passed its checks.

### 3.3 Limits

- Only a full deploy writes a row. A targeted redeploy of one numbered script during development
  does not, so a dev database can run newer code than its last row says. `git_dirty = Y` marks a
  deploy that was not from a clean commit.
- Dropping the schema drops the history with it.

## 4. Done when

- Every table and column created by `deploy/create/10_tables.sql`, and `demo_todos`, has a comment
  under section 2.1.
- `99_verify.sql` carries the check in section 2.2.
- `road_deploys`, its drop script, `bin/deploy-stamp.sh` and `98_deploy_record.sql` exist, and
  `00_full.sql` and the drop chain include them.
- `PATTERNS.md` has an entry for each part.
- On the redeploy to the recreated roadkitdb, the full deploy passes the check and writes one
  `road_deploys` row whose values match the commit deployed. Until then the work is built but not
  run.
