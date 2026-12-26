# CI/CD Pipeline
**Version:** 1.1  
**Status:** Approved. The stages are run by hand (Section 5)

---

## 1. Purpose

This document defines the deployment pipeline for applications built on this framework. It covers environment promotion rules, test gates, and the deployment sequence for both database objects and React applications. A developer or an agent runs the commands in Section 4 in order. No script runs the whole sequence, and there is no dependency on an external CI platform.

---

## 2. Core Principles

1. **Three environments.** All applications have dev, test, and prod environments. No shortcuts to prod.
2. **Tests gate promotion.** Promotion to the next environment requires all tests to pass in the current environment.
3. **Manual gate before prod.** Promotion from test to prod requires explicit manual approval.
4. **Pipeline is a sequence of existing tools.** The stages use `bin/run-sql.sh`, `bin/deploy-react.sh` and the test scripts in `bin/`.
5. **Non-zero exits halt the pipeline.** Stop at the first command that returns a non-zero exit code.

---

## 3. Environments

| Environment | Purpose | Promotion Gate |
|---|---|---|
| `dev` | Active development and initial verification | All tests pass |
| `test` | Stable integration environment | All tests pass + manual approval |
| `prod` | Production | N/A — terminal environment |

Each environment maps to:
- A named SQLcl saved connection (`app_dev`, `app_test`, `app_prod`)
- A separate ADB ORDS instance or URL base-path configuration for API and UI delivery
- Its own wallet configuration under `/opt/oracle/wallet/<app_name>-<env>/`

---

## 4. Pipeline Stages

### 4.1 Stage Overview

```
┌─────────────────────────────────────────┐
│  DEPLOY                                 │
│  1. Deploy database objects             │
│  2. Deploy React app                    │
└─────────────────────┬───────────────────┘
                      │
┌─────────────────────▼───────────────────┐
│  TEST                                   │
│  3. Deploy test utilities               │
│  4. Run SQL smoke tests                 │
│  5. Run PL/SQL and contract tests       │
│  6. Run HTTP endpoint tests             │
│  7. Run browser and agent tests         │
└─────────────────────┬───────────────────┘
                      │
┌─────────────────────▼───────────────────┐
│  PROMOTE (if env != prod)               │
│  8. If dev → test: all tests passed      │
│  9. If test → prod: await approval      │
└─────────────────────────────────────────┘
```

### 4.2 Stage 1 — Deploy Database Objects

```bash
bin/run-sql.sh --env <env> --script deploy/create/00_full.sql
```

Run a full deploy only through `bin/run-sql.sh`. The last step writes a row to `road_deploys` with the commit that was deployed, and it fails without the run id that the runner sets. `sql-runner-framework-spec-v2.md` Sections 6 and 6.2 give the order of the scripts and the content of the row.

Before the deploy, render the files for the target environment with `bin/render-auth-config.sh --env <env>`. A first deploy to an empty schema has more steps, which `local-dev-environment-v1.md` Section 9.2 lists.

The same script runs on an empty schema and on one that already has the objects. It replaces packages and views, and it leaves existing tables unchanged. A change to an existing table needs its own `ALTER TABLE` script, run before the full deploy.

If the application's contract has changed, load it after the full deploy:

```bash
bin/run-sql.sh --env <env> --script deploy/create/generated/96_contract.sql
```

`deploy/create/97_demo.sql` installs the optional demo and loads the contract itself. The full deploy runs neither script.

### 4.3 Stage 2 — Deploy React App

```bash
bin/deploy-react.sh --env <env> --app <app_name>
```

Builds the React app for the target environment and uploads the resulting static files through the ROAD UI delivery model defined in `file-upload-and-ui-delivery-spec-v1.md`.

Environment mapping for the UI build:

- `dev` uses Vite `development` mode and `.env.development`
- `test` uses Vite `test` mode and `.env.test`
- `prod` uses Vite `production` mode and `.env.production`

### 4.4 Stage 3 — Deploy Test Utilities

```bash
bin/run-sql.sh --env <env> --script deploy/test/00_test_setup.sql
```

A place for objects that only tests need. In road-kit the script creates nothing, so this stage can be left out until an application adds such objects. Must not run in prod (see Section 6).

### 4.5 Stage 4 — SQL Smoke Tests

```bash
bin/run-sql.sh --env <env> --script test/smoke/00_smoke.sql
```

Fast post-deploy check that calls the health package. The target is under 30 seconds, which nothing measures.

### 4.6 Stage 5 — PL/SQL and Contract Tests

```bash
bin/run-sql.sh --env <env> --script test/plsql/run-framework-tests.sql
node test/contract/check-contract-coverage.mjs --env <env>
```

The first command runs the PL/SQL test packages. It needs the demo. The second checks that the deployed ORDS routes and the contract agree.

### 4.7 Stage 6 — HTTP Endpoint Tests

```bash
bin/run-endpoint-tests.sh --env <env>
```

Verifies ORDS wiring, HTTP status codes, and response shapes.

### 4.8 Stage 7 — Browser and Agent Tests

```bash
bin/run-browser-smoke.sh --env <env>
bin/run-agent-tests.sh --env <env>
```

These run Playwright tests against the deployed application, and the agent tests over HTTP. Start the browser tests only after the endpoint tests have finished, because the endpoint tests turn password sign-in off for a short time.

React component tests with Vitest are not present in road-kit. `automated-testing-strategy-v1.md` Section 5 describes the design, and Section 6 gives the order of all the suites.

### 4.9 Stage 8 — Promotion

Promotion means running the stages against the next environment.

- **dev → test:** when stages 1 to 7 pass against `dev`, run stages 1 to 7 against `test`.
- **test → prod:** when stages 1 to 7 pass against `test`, ask for approval. After approval, run stages 1 and 2 against `prod`. No test utilities or tests run there (see Section 6).

---

## 5. Running the Stages

Run the commands in Section 4 by hand, in order, and stop at the first one that returns a non-zero exit code. Investigate the failure before you try again.

Each command that runs SQL through a normal run writes its own log under `logs/<env>/runs/`, as do the endpoint and browser suites.

---

## 6. Environment-Specific Rules

### 6.1 Prod Restrictions

The following must never run against prod:

- `deploy/test/00_test_setup.sql` — test utilities must not exist in prod
- Any script under `test/`
- `bin/run-endpoint-tests.sh`
- `bin/run-browser-smoke.sh`
- `bin/run-agent-tests.sh`

This is a convention for whoever runs the commands. The endpoint and browser scripts accept `--env prod`. The one check in place is the connection guard in `bin/run-sql.sh`, which refuses a production connection unless `ALLOW_PROD_SQL=yes` is set.

### 6.2 Teardown

Teardown is never part of a deployment. Run it separately:

```bash
bin/run-sql.sh --env <env> --script deploy/drop/97_demo.sql   # only if the demo is installed
bin/run-sql.sh --env <env> --script deploy/drop/00_full.sql
```

Drop the demo first. Otherwise its remaining objects become invalid, and the runner fails the run.

Use teardown for dev and test only. It deletes all data in the schema. No separate rule in the drop scripts prevents a run against prod: only the connection guard does (Section 6.1).

---

## 7. Failure Handling

The person or agent running the stages applies these rules.

| Failure Point | What to do |
|---|---|
| Database deploy fails | Stop. Do not deploy the React app |
| React deploy fails | Stop. Do not run the tests |
| Any test stage fails | Stop. Do not promote |
| The tests have not passed in `test` | Do not deploy to prod. No script enforces this |

---

## 8. Future Extensions (Not in v1)

- One script that runs the stages in order
- Deployment and database tests from a CI platform (GitHub Actions, OCI DevOps). GitHub Actions runs only the offline checks
- Automated prod promotion with approval workflow (pull request gate, Slack approval)
- Rollback on failed prod deployment
- Parallel test execution
- Deployment notifications

---

## 9. What This Spec Does Not Cover

- OCI console setup for additional environments
- Wallet provisioning for test and prod (manual prerequisite — see Local Development Environment Spec)
- ORDS privilege and security configuration per environment (see `ords-security-configuration-v1.md`)
- React build caching or optimisation
