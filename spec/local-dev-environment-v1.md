# Local Development Environment
**Version:** 1.0  
**Status:** Approved

---

## 1. Purpose

This document defines the standard development environment for building and deploying applications in this framework. It covers Oracle ADB connectivity, SQLcl configuration, React build and deployment, and the conventions an LLM agent must follow to operate correctly in this environment.

---

## 2. Core Principles

1. **No local runtime servers in production.** Production deployments must not depend on any local ORDS instance, local React server, or proxy in the application runtime path. Development and test may use local runtime tooling when needed.
2. **Standard ROAD deployments are same-origin.** When deployed through the standard ROAD model, React static files are served directly from ADB ORDS and the app and API share the same host. This is mandatory for production and the default for development and test.
3. **Wallet at a fixed path.** The ADB wallet lives at a standardised absolute path outside the project directory. The project never contains credentials.
4. **Agent-operated.** The development workflow is designed for an LLM agent, not a human team. Setup steps must be explicit, deterministic, and scriptable.

---

## 3. Architecture Overview

```
Developer machine / Agent environment
│
├── Project directory (source code, specs, SQL artifacts)
│
├── Wallet directory (absolute path, outside project)
│   └── /opt/oracle/wallet/<app_name>-<env>/
│       ├── cwallet.sso
│       ├── ewallet.p12
│       ├── tnsnames.ora
│       └── sqlnet.ora
│
└── SQLcl (installed, available via $SQLCL_BIN)

         │  SQL*Net / TCPS
         ▼
Oracle Autonomous Database (OCI)
├── ORDS (built-in, serves both protected APIs and public UI delivery routes)
├── Application schema
└── UI asset storage (`UI_ASSETS` and related delivery objects)
```

---

## 4. Prerequisites

The following must be present before any framework tooling is used:

| Prerequisite | Requirement |
|---|---|
| SQLcl | Installed, available on PATH or via `$SQLCL_BIN` |
| ADB wallet | Downloaded from OCI console, extracted to wallet path |
| SQLcl saved connections | Provisioned for each target environment |
| Node.js + npm | Installed for React builds, the contract scripts and the tests |
| openssl and python3 | Installed for the signing key and password scripts |
| git | The project is a git working tree, which the deploy record needs |
| Bash | Available (Mac/Linux only — Windows not supported in v1) |

---

## 5. Project Identity Configuration

### 5.1 Bootstrap Prompt

`app_name` is a mandatory user-supplied project identity. It must be captured when a new ROAD application is created or scaffolded.

The framework may prompt the user for this value during bootstrap, but it must not prompt again during normal build or deploy operations.

### 5.2 Canonical Storage

The canonical persisted source of project identity is the repo-root file:

```text
road.config
```

At minimum, this file must contain:

```bash
APP_NAME=<app_name>
```

Where:

- `APP_NAME` is the canonical deployment identity for the application
- the value is user-chosen and stable for the life of the project unless an intentional rename is performed

### 5.3 Usage

All framework tooling that needs the application identity must read it from `road.config` or receive the same value derived from `road.config`.

This includes at minimum:

- wallet naming conventions that embed `<app_name>`
- `bin/deploy-react.sh`
- React build configuration that maps `APP_NAME` to `VITE_APP_NAME`
- ORDS UI delivery paths under `/ords/<ui_base_path>/ui/<app_name>/`

### 5.4 Other Settings in road.config

| Setting | Use |
|---|---|
| `UI_BASE_PATH`, `API_BASE_PATH` | ORDS base paths of the UI and the API. The deploy and test scripts require both |
| `PASSKEYS` | `on` lets people sign in with a passkey |
| `EMAIL` | `on` makes the application send setup links and passkey notices by email. Needs `PASSKEYS=on`, `EMAIL_HOST`, `EMAIL_SENDER` and `EMAIL_SENDER_NAME` |

The committed `road.config` has `EMAIL=on` with the mail host and sender address of road-kit's own development system. In a new project, set `EMAIL=off`, or replace `EMAIL_HOST`, `EMAIL_SENDER` and `EMAIL_SENDER_NAME` with your own values.

### 5.5 Settings for One Machine

`config/local.env` holds values that differ between machines. It is not in git. Copy `config/local.env.example` and set at least:

| Setting | Use |
|---|---|
| `ROAD_ORDS_HOST` | Address of the ORDS host, with `https://` and no trailing slash |
| `AUTH_PROFILE` | `ords_local_jwt_scaffold` for the development sign-in, or `external_oidc` for an external provider. There is no default |

`external_oidc` also needs `ROAD_AUTH0_DOMAIN` and `ROAD_AUTH0_AUDIENCE`.

`bin/deploy-react.sh` and `bin/run-agent-tests.sh` read this file themselves. `bin/render-auth-config.sh`, `bin/ensure-auth-key.sh`, `bin/run-endpoint-tests.sh` and `bin/run-browser-smoke.sh` do not. Load it into the shell before you run them:

```bash
source config/local.env
```

---

## 6. Wallet Configuration

### 6.1 Wallet Location

Each environment-specific ADB wallet must be placed at:

```
/opt/oracle/wallet/<app_name>-<env>/
```

Where:

- `<app_name>` identifies the application
- `<env>` is `dev`, `test`, or `prod`

This path is fixed and absolute. It must not be inside the project directory. It must not be committed to source control.

### 6.2 TNS_ADMIN

SQLcl must be pointed at the wallet directory via the `TNS_ADMIN` environment variable:

```bash
export TNS_ADMIN=/opt/oracle/wallet/<app_name>-<env>
```

This must be set to the target environment's wallet path before invoking `run-sql.sh` or any SQLcl command. For agent environments, it must be set at the start of every session or switched explicitly before targeting a different environment.

### 6.3 sqlnet.ora

The wallet's `sqlnet.ora` must contain:

```
WALLET_LOCATION = (SOURCE = (METHOD = file) (METHOD_DATA = (DIRECTORY="/opt/oracle/wallet/<app_name>-<env>")))
SSL_SERVER_DN_MATCH=yes
```

This is standard for ADB wallet connectivity and should be present in the downloaded wallet unchanged.

### 6.4 Wallet Security

- The wallet directory must have permissions `700` (owner read/write/execute only)
- Wallet files must have permissions `600`
- The wallet path must never appear in logs, source control, or error messages

---

## 7. SQLcl Saved Connection Setup

### 7.1 Connection Provisioning

Before using the framework, SQLcl saved connections must be created for each environment:

```bash
export TNS_ADMIN=/opt/oracle/wallet/<app_name>-dev

sql /nolog
```

Then, at the SQLcl prompt:

```
conn -cloudconfig <path to wallet zip> -save app_dev -savepwd <schema_user>/<password>@<tns_alias>
```

Type the password at the SQLcl prompt and not in a shell command, where it would stay in the shell history.

Equivalent named saved connections must be created for `test` and `prod`, each pointing at that environment's wallet path.

Where `<tns_alias>` matches an entry in the selected wallet's `tnsnames.ora`.

Admin/bootstrap scripts that create or drop schema users are outside the `run-sql.sh` contract. They must be run manually from SQLcl using an admin-capable connection, not through the application connection mapping.

Then map each environment to its saved connection. Copy `config/connections.conf.example` to `config/connections.conf`, which is not in git, and edit it:

```
dev=app_dev
expect_db=<database name>
```

`expect_db` is optional. With it, a run fails if the connection reaches a different database. `sql-runner-framework-spec-v2.md` Section 11.2 describes the checks on a connection.

### 7.2 Verifying Connectivity

After provisioning, verify the connection:

```bash
run-sql.sh --env dev --script bin/verify-connection.sql
```

`bin/verify-connection.sql` contains:

```sql
select 'connected' as status from dual;
```

A successful run confirms SQLcl, the wallet, and the saved connection are all correctly configured.

---

## 8. React Build and Deployment

### 8.1 Standard Hosted Dev Runtime

The standard ROAD development workflow builds the React application, uploads it into Oracle-backed UI asset storage, and serves it through ORDS. In that standard hosted model, the app and API share the same host.

Local React servers or proxies may be used in development or test when explicitly chosen, but they are optional tooling outside the production runtime model.

### 8.2 Build

React apps are built using the standard Vite build:

```bash
cd <app_name>
npm install
npm run build -- --mode development
```

Output is written to `dist/`.

### 8.3 Deployment to ORDS

Built React files are uploaded into the ROAD UI delivery layer by a deploy script. SQLcl mints a one-time upload token and the files go over HTTPS (`--via sqlcl` sends them through SQLcl instead, for a machine that cannot reach ORDS):

```bash
bin/deploy-react.sh --env dev --app <app_name>
```

This script:

1. Runs the Vite build in the app directory using the mode that matches the target environment (`development`, `test`, or `production`)
2. Reads the SHA-256 of every stored file and uploads only the files in `dist/` that changed
3. Removes stored files the new build no longer has (`--mode upsert` keeps them)
4. Logs the result

`--via rest`, the default, needs `ROAD_ORDS_HOST` in `config/local.env`.

The `--app` argument must match `APP_NAME` from `road.config`.

The upload mechanism is defined by `file-upload-and-ui-delivery-spec-v1.md`, which standardises database-backed UI asset upload and public ORDS delivery.

### 8.4 ORDS UI Delivery

ORDS serves the React app's `index.html` and assets from the database-backed UI asset store. The React app is reachable at:

```
https://<adb-host>/ords/<ui_base_path>/ui/<app_name>/
```

Protected API calls from the React app still go to the same ORDS host, typically under:

```text
https://<adb-host>/ords/<api_base_path>/api/v1/
```

In the default same-host ROAD deployment model, no CORS configuration is required.

### 8.5 Environment Variables at Build Time

Since there is no runtime environment variable injection, all configuration is baked into the React build via Vite's `.env` files.

For each environment, the correct `.env` file must be active at build time:

```bash
npm run build -- --mode development   # uses .env.development
npm run build -- --mode test          # uses .env.test
npm run build -- --mode production    # uses .env.production
```

`VITE_APP_NAME` must be derived from `APP_NAME` in `road.config`:

```text
<app_name>
```

`VITE_ORDS_BASE_URL` must point to the correct protected API base path for the target environment, typically:

```text
https://<adb-host>/ords/<api_base_path>/api/v1
```

`VITE_UI_BASE_PATH` must point to the public ORDS UI base path for the target environment:

```text
<ui_base_path>
```

The React router basename and Vite `base` must resolve to:

```text
https://<adb-host>/ords/<ui_base_path>/ui/<app_name>/
```

---

## 9. Development Workflow

### 9.1 Standard Cycle

The standard development cycle for an LLM agent is:

```
1. Write or modify SQL artifact(s)
2. run-sql.sh --env dev --script <artifact>
3. Write or modify React component(s)
4. bin/deploy-react.sh --env dev --app <app_name>
5. Verify via ORDS URL
6. run-sql.sh --env dev --script test/smoke/00_smoke.sql
```

`automated-testing-strategy-v1.md` Section 6 lists the other test suites.

### 9.2 Full Deploy from Scratch

This sequence deploys to an empty schema with the `ords_local_jwt_scaffold` profile.

**Before the first deploy**

1. As an administrator, run `admin/create-schema-user.sql` and then `admin/grant-schema-privileges.sql` in SQLcl. They prompt for the schema name and are not run through `run-sql.sh`.
2. Save the connection and map it (Section 7.1).
3. Set the values in `road.config` and `config/local.env` (Sections 5.4 and 5.5).
4. If the application sends email, grant the email privileges with `bin/grant-email-privileges.sh`.
5. Install the UI packages with `npm install` in the application directory.

**Deploy**

```bash
source config/local.env

# 1. Write the two generated scripts for this environment
bin/render-auth-config.sh --env dev

# 2. Deploy the framework
bin/run-sql.sh --env dev --script deploy/create/00_full.sql

# 3. Create the signing key for sign-in tokens
bin/ensure-auth-key.sh --env dev

# 4. Register the ORDS JWT profile again after the key change
bin/run-sql.sh --env dev --script deploy/create/80_standalone.generated.sql

# 5. Optional: install the todo demo, which also loads the contract
bin/run-sql.sh --env dev --script deploy/create/97_demo.sql

# 6. Without the demo, load the application's own contract, if it has one
bin/run-sql.sh --env dev --script deploy/create/generated/96_contract.sql

# 7. Build and upload the React application
bin/deploy-react.sh --env dev --app <app_name>

# 8. Set a password for the first administrator, which the deploy creates without one
bin/set-principal-password.sh --env dev --subject ADMIN

# 9. Check the deployment
bin/run-sql.sh --env dev --script test/smoke/00_smoke.sql
```

Run either step 5 or step 6. `deploy/create/generated/96_contract.sql` in road-kit holds the demo's contract. For your own application, generate it again with `node scripts/contract-to-sql.mjs`.

The signing key is created after the full deploy because the script updates a row that the full deploy inserts. `bin/ensure-auth-key.sh` does nothing when the environment already has its own key, so it can run on every deploy. After a new key is created, ORDS can hold the old public key for a few minutes and answer 401.

A first deploy with `external_oidc` has not been tested on an empty schema. `99_verify.sql` requires a row in `jwt_scaffold_config`, and only the scaffold profile's script inserts one, so the full deploy is expected to stop there.

### 9.3 Teardown

```bash
bin/run-sql.sh --env dev --script deploy/drop/97_demo.sql   # only if the demo is installed
bin/run-sql.sh --env dev --script deploy/drop/00_full.sql
```

Drop the demo first. Otherwise its remaining objects become invalid, and the runner fails the run. Teardown deletes all the data in the framework's tables, the stored UI files and the signing key. A rebuild therefore needs steps 2 to 9 of Section 9.2, including a new administrator password.

---

## 10. Project Environment Files

Each project must include:

| File | Purpose | Committed? |
|---|---|---|
| `road.config` | Canonical project identity such as `APP_NAME`, base paths and sign-in options | Yes |
| `config/local.env.example` | Template for `config/local.env` | Yes |
| `config/local.env` | ORDS host and authentication profile for this machine | No |
| `config/connections.conf.example` | Template for `config/connections.conf` | Yes |
| `config/connections.conf` | Map from environment to saved connection | No |
| `.env.development` | Dev ORDS base URL | Yes |
| `.env.test` | Test ORDS base URL | Yes |
| `.env.production` | Prod ORDS base URL | Yes |
| `.env.example` | Documents all required variables | Yes |
| `bin/deploy-react.sh` | React build and upload script | Yes |
| `bin/verify-connection.sql` | Connection smoke test | Yes |

Wallet files, credentials, and CONNMGR configuration are never committed.

---

## 11. Agent Environment Requirements

When operating as an LLM agent, the following must be true at the start of every session:

- `TNS_ADMIN` is set to the wallet path
- `SQLCL_BIN` is set if SQLcl is not on PATH as `sql`
- `config/local.env` and `config/connections.conf` exist, and `config/local.env` is loaded into the shell
- Node.js and npm are available
- The project root is the working directory for all relative paths
- `run-sql.sh` is executable (`chmod +x bin/run-sql.sh`)

---

## 12. What This Spec Does Not Cover

- Wallet download and OCI console setup (manual prerequisite)
- ORDS static file storage mechanism and UI asset delivery internals (see `file-upload-and-ui-delivery-spec-v1.md`)
- CI/CD pipeline configuration (see CI/CD Pipeline Spec)
- Multi-developer or team workflows (out of scope — agent-operated only in v1)
