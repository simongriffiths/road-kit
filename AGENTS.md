# Working in road-kit

road-kit is a framework for web applications on Oracle Autonomous Database, with a small todo
application that shows it in use. `README.md` explains how it works, and `docs/getting-started.md` sets
it up in an empty schema.

## Before you change something

- Read the spec for the part you are changing. `spec/framework-spec-index-v1.md` lists them all, with a
  reading order. The specs are the current rules.
- Known problems with Oracle, ORDS, SQLcl and React are kept as skills in `plugins/road/skills/`, one for
  each topic. Read the ones your work touches. `spec/road-stack-build-lessons.md` lists them, and says
  how to add one.
- Look in `PATTERNS.md` for an existing pattern before you build a capability. Reuse it where it fits.
- Follow `spec/coding-standards-v1.md` for SQL and PL/SQL, and
  `spec/react-project-structure-conventions-v1.md` for the React application.
- Comments that say "spec-patch NN" refer to private design notes. The specs hold the rules that came
  from them.

## Database work

Run all SQL through `bin/run-sql.sh`. It checks which database it reached, logs the run and records it in
a local history. Do not call `sql` directly.

- `bin/run-sql.sh --env dev --script <file.sql>` runs a script that changes the database.
- `bin/run-sql.sh --query --env dev --script <file.sql>` is for reads.

For a script that changes the database:

1. Search the history for earlier runs: `bin/db-history-similar.sh "<task>"`,
   `bin/db-history-script.sh <object or script>` and `bin/db-history-failures.sh <error or term>`. A new
   clone has no history until its first run.
2. Use the runner's checks. Start a script that must run on one database with
   `@bin/sql/check_target <USER> <DATABASE>`. End a script that creates objects with
   `@bin/sql/check_object <TYPE> <NAME>` for each one it must leave valid. In a driver, put
   `@bin/sql/log BEGIN <file>` and `@bin/sql/log END <file>` around each call. A one-line comment at
   the top says what the script is for. The runner ignores INTENT blocks, so new scripts do not need one.
3. Run it, then read the result and the log.
4. If an earlier attempt failed, say what is different this time before you try again.

Ask the person you are working for before you run anything against a production database.

## Generated files

Do not edit these by hand. Change the source and run the generator.

| Files | Source | Generator |
|---|---|---|
| ORDS modules marked as generated, in `api/modules/` | `api/routes.mjs` | `node scripts/generate-modules.mjs` |
| `SKILL.md` and `reference.md` in `skills/hello_world/` | `contract/` and `skill.config.mjs` | `node scripts/generate-skill.mjs skills/hello_world/skill.config.mjs` |
| `*.generated.sql` in `deploy/create/` | The `.tmpl` files and `config/local.env` | `bin/render-auth-config.sh --env dev` |

## Checks

This script runs every check that needs no database, including the user interface build:

```bash
bin/run-offline-checks.sh
```

GitHub runs the same script on every push and pull request (`.github/workflows/checks.yml`). Add a new
offline check to the script, and it runs in both places.

`spec/automated-testing-strategy-v1.md` section 6 lists the suites that run against a deployed
application, and their order.

## Rules for every change

- Never commit `config/local.env`, `config/connections.conf`, a wallet, a password or an API key.
- When a rule changes, change its spec in the same commit.
- `PATTERNS.md` does not have to be updated with each change. When you do edit it, never rename or
  delete a slug. Mark a replaced pattern `superseded` and name the replacement.

<!-- road-atlas -->
## Maintainer's notes

This section applies only if the folder `../road-atlas` exists. It is the maintainer's private
repository, and nothing in road-kit needs it. If it is there, read its `INDEX.md`, any open ledger entry
that names road-kit, and `road-kit/docs/HANDOFF.md` before you start. Look in `patterns/INDEX.md` for
patterns in other applications. Findings that affect another repository go in the ledger there.
<!-- /road-atlas -->
