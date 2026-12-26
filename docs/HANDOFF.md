# Handoff: state on 25 December 2026

Read this after `AGENTS.md`. It records where road-kit stands and where the next session starts.

## Start here

- `main` is the only branch. Work is committed to it directly (road-atlas AGENTS.md, section 8).
- Run logs (`logs/`) and their index (`.codex/`) are no longer committed (`d7d254a`).
- `v0.4.0` (spec-patches 15 to 17, on `4d59af6`) is tagged and pushed.
- Since `v0.4.0`, `main` has these changes, not yet in a release:
  - spec-patch 18, the default look and app shell (`b4b406e`);
  - spec-patch 14, the database-user identity path (`9943c74`);
  - the rulings that withdraw spec-patches 10 and 11, reword W4 and defer checklist items 27, 28 and 30;
  - UI files uploaded over HTTPS with a one-time token (`044c65c`, 3 December);
  - `run-sql.sh` failing on any ORA-, PLS- or SP2- line (`8489181`, 4 December);
  - the from-empty drop-and-rebuild of `ROAD_KIT_DEV`, which closes build plan 09 phase 6 (`42a7e0b`).
- The instant-search latency spike (23 November) is closed. It measured the browser to ORDS to ADB
  round trip of search-as-you-type. Its one lasting finding is that ORDS reserves `?q=` (atlas F-16);
  the latency figures were not recorded. On 5 December its objects (ORDS module `spike`, package
  `SPIKE_SEARCH`, table `SPIKE_ITEM`) were dropped from `ROAD_KIT_DEV`, and the branch
  `spike/instant-search` was deleted here and on GitHub.
- **Spike open, paused: OAuth 2.0 provider and Deep Data Security on ADB (18 December 2026).**
  Branch and worktree `roadkit-OATH2-on-ADB` (`../roadkit-OATH2-on-ADB`), kept on purpose while
  Simon waits for Oracle development to reply. Plan and findings:
  `planning/spike-oauth2-end-user-context.md` on that branch. Result so far: ADB refuses
  `IDENTITY_PROVIDER_TYPE = OAUTH2` (ORA-01031) and `ENABLE_EXTERNAL_AUTHENTICATION('OAUTH2')`
  (ORA-20004). Schema `SPIKE_OAUTH2` and an ADMIN network ACE remain on roadkitdb; undo is
  `spike/oauth2/s1_drop.sql` on the branch.
- **Governed Documents requirements moved to road-docs (20 December 2026).** They are now
  `../road-docs/planning/governed-documents-requirements.md`; their history up to `c100fd4` stays in
  this repo's log. road-kit's scope grows only for what is common to every app.
- Bug checks of `origin/main` at `044c65c` were written on 4 December, in
  `../ai-live-hub/spec/library/assessments/bugcheck-road-kit-general-20261204.md` and
  `bugcheck-road-kit-security-20261204.md`. Neither has a high finding. General finding 1
  (`run-sql.sh` reporting some errors as SUCCESS) is fixed by `8489181`; the rest are open (see Next).

## Spec-patch 20: passkey sign-in, part 1

Part 1 is built, deployed and tested on `ROAD_KIT_DEV` (25 December 2026): the database, the API, the
scripts and the pages in `hello_world`. The browser tests use Chromium's software passkey. Simon
set up a passkey for ADMIN on his iPhone from a setup link, and signed in with it on his iPad, on 25
December. Part 2, email, is below.

- **What exists:** `passkey_api`, three tables, the public routes under `/jwt-auth/`, the signed-in
  routes under `/api/v1/passkeys/` with the fragment `road-passkeys`, `bin/add-person.sh` and
  `bin/make-setup-link.sh`. `spec/authentication-spec-v1.md` 11.5.2 says how to use them.
- **The pages:** the sign-in page shows the ways of signing in that `/jwt-auth/methods` says are on, and
  only the password form if that call fails. `/setup` is where a setup link opens. It takes the link's
  value out of the address bar and keeps it in the page's memory, so after a reload the person opens
  the link again. My passkeys (`/passkeys`) is in the account menu when passkeys are on and the token's
  scope has `road.passkey.self_serve`.
- **To try it on a phone:** run `bin/add-person.sh` and `bin/make-setup-link.sh`, and open the link.
- **The contract is now 0.2.0**, because passkeys add two actions and two views.
- **Settings on dev:** the domain is the ORDS host in lower case. Password sign-in is on.
- **Tests:** `passkey_api_test` (11), two new tests in `jwt_scaffold_auth_api_test` (25), and
  `test/endpoint/passkeys.test.mjs` (9), which makes real P-256 signatures, and
  `hello_world/e2e/passkeys.smoke.spec.ts` (6), run by `bin/run-browser-smoke.sh`. The endpoint test
  turns password sign-in off for a short time, so do not run it at the same time as
  `bin/run-browser-smoke.sh`, which signs in with a password.
- **Deployed with** `00_full.sql`, `97_demo.sql` and `generated/96_contract.sql`, over the existing
  schema. The signing key did not change. The drop scripts are updated but have not been run.
- **Existing sessions:** a token issued before this deploy does not reach `/passkeys/`. Sign in again.
- **Limit on recorded refusals:** refused public passkey calls add at most 20 rows an hour and 100 in 24
  hours to `road_decisions`, which is never purged. Later calls get the same answer and add no row.
- **Other tables that anyone can add to:** challenges are deleted after 5 minutes, when the next one is
  made, and counts of wrong passwords after an hour. There is no limit on how many can be made in that
  time. A malformed password sign-in now gets a 400 and no longer adds a row to `error_log`.

## Spec-patch 20: passkey sign-in, part 2 (email)

The database, API, scripts and pages are built, deployed and tested on `ROAD_KIT_DEV` (25 December
2026). Email is on there, and the mail server accepted a test email. The DKIM and SPF records are in, OCI
shows the DKIM key as active, and a DMARC record (`p=none`) was added on 25 December.

- **What exists:** `email_api`, `email_queue`, the scheduler job `ROAD_SEND_EMAIL`, the route
  `POST /jwt-auth/setup/email`, and `email` in the answer of `/jwt-auth/methods`.
  `spec/authentication-spec-v1.md` 11.5.2 says how it works and how to switch it on.
- **The pages:** when `/jwt-auth/methods` says that email is on, the sign-in page has a link, "Set up or
  recover your account", to `/setup/email`, where a person asks for a link. A refused setup link offers
  the same page. When email is off, people are told to ask their administrator, as before. The browser
  tests answer for the API here, so they pass in both states and send nothing.
- **The credential** is saved in the schema, made with `DBMS_CLOUD.CREATE_CREDENTIAL`. It works with
  `UTL_SMTP.SET_CREDENTIAL`. The grant this needs, `EXECUTE` on `DBMS_CLOUD`, was given and taken back on
  25 December, and sending works without it. To change the password, give it again for as long as
  `bin/set-mail-credential.sh` runs (`admin/README.md`). `DBMS_CREDENTIAL` did not work: it failed with
  ORA-27486, although `grant create credential` reported success.
- **Emails arrive in junk, so this is not ready for real people.** On 25 December, test emails with no
  link in the text went to junk at Gmail and iCloud, and so did a setup email at iCloud. The setup email's
  headers show that SPF, DKIM and DMARC all passed at iCloud. The cause is not known. To try: a real app
  name, links on `simongriffiths.io`, and another mail service (host, sender and credential are settings).
- **Unsubscribe:** OCI adds a one-click unsubscribe link to an email that has no `https` address of its own
  in `List-Unsubscribe`. Anyone who presses it gets no more email from the whole tenancy, setup links
  included. So each email names `/jwt-auth/emails`, a page that says there is no mailing list to leave.
  The headers of a setup email received at iCloud on 25 December had only our address, so OCI left it alone.
- **Tested with email on**, after the unsubscribe change: the endpoint tests (143 passes, 0 failures) and
  the browser smoke (8). Do not run them while a person is testing on dev: they delete refused passkey
  records, and the endpoint tests turn password sign-in off for a short time.
- **Not tested with a real email:** making a passkey from an emailed link, and the "passkey added" email.
  Simon opened the emailed link on his iPhone, which already had a passkey for the account and refused a
  second one, as it should. He chose to skip the test with the old passkey deleted.
- **Tests:** `email_api_test` (12), and two more tests in `test/endpoint/passkeys.test.mjs` (11). One checks
  the page about emails. The other
  checks the refusal while email is off, and the answers and limits when it is on. Both forms passed: for
  the second, `email_api` was compiled for a few minutes without its check for the credential.
- **Tests send nothing.** `email_api_test` keeps messages in memory and rolls back. The test people of
  the endpoint tests have `.test` addresses, which `email_api` refuses to send to.
- **Limits on setup links:** 3 an hour and 5 in 24 hours for one person, and 80% of the daily limit for all
  of them, so passkey notices are still sent. A link not sent within 1 hour is given up. Someone who knows
  many addresses can still use up the links' share for a day.

## An address for the dev app: test.simongriffiths.io (prepared, not switched on)

Approved by Simon on 26 December 2026. Nothing has been made in Cloudflare and no setting on dev has changed.

- **What is ready:** the Worker in `cloudflare/test/`, the settings scripts `deploy/address/to_test_address.sql` and
  `to_oracle_address.sql`, and the steps in `docs/cloudflare-test.md`, which also has the order for the day.
- **After the change,** passkeys made at the Oracle address stay in the table but do not work at the new one.
- **Tests:** `node --test test/cloudflare/worker.test.mjs` (10). The endpoint tests, the browser smoke and
  `bin/make-setup-link.sh` read the address from the settings, so they need no change on the day. They have
  run only with the present settings.
- **Open: the password lockout is weaker behind the Worker,** because the database sees Cloudflare's address. A
  fix needs a secret shared by the Worker and the database. `docs/cloudflare-test.md` has the details.

## Spec-patch 14: identity path built, batches deferred

Simon reviewed the batch design and ruled it too much for the framework: a batch is application PL/SQL
with local variables and a savepoint. Spec-patch 14 covers only `road_ctx_pkg.begin_database_request`
(built, `road_ctx_pkg_test` 15 tests and all framework suites pass on dev; committed `9943c74`). The
accepted path was tested with `ADMIN` as a stand-in agent (spec-patch-14 section 5); the record of
that test is committed (`9849601`). Atlas B-02 is updated (road-kit `partial`).

## Spec-patches 16 and 17: the gsc reference implementation and the Todos page

Spec-patch 16 (`planning/spec-patch-16-gsc-reference-implementation.md`) makes road-kit the reference
implementation of the gsc definition. It is built, tested on `ROAD_KIT_DEV` and committed
(`4ce6b4a`). Section 9 of the spec says where the build differs from the plan.

Spec-patch 17 (`planning/spec-patch-17-todo-page.md`) is built, tested and committed (`0dddb22`): a Todos page
in `hello_world` that uses the governed todo API (list, add, edit, done, reopen, delete; stale tokens
and refusals shown as answers). `client.ts` now sends `Accept-Version: 0` and, on a 401, clears the
token and goes to Login. `bin/run-agent-tests.sh` runs its browser test, `e2e/todos.smoke.spec.ts`,
beside My agents.

What exists now:

- `road_contract` and `road_surface_api`; `GET /contract/` (public); the contract version on every
  body, errors included; `Accept-Version`.
- `scripts/contract-to-sql.mjs`, `scripts/generate-modules.mjs` (routes in `api/routes.mjs`),
  `scripts/lib/contract-merge.mjs`, `test/contract/check-contract-coverage.mjs`.
- Contract fragments `contract/fragments/road-agents.json` and `road-session.json`, merged into an
  application's contract by its `x-road-include`.
- The todo demo as a governed surface: `contract/hello_world.gsc.json`, `demo_todo_api` rebuilt,
  generated `todos` and `agents` modules, `road-cli` commands (`todos`, `todo-add`, `todo-done`,
  `todo-reopen`), the generated skill `skills/hello_world/`, and `contract/checklist.md` (29 of 35
  pass; 3 not used; 3 not yet, all row-level access).
- Atlas B-05 and RK-14 are updated in `../road-atlas`. B-05 is still `open` (road-kit `applied`).

## Next, in order

1. **Atlas after `v0.4.0`.** The handoff of 19 November said to close B-05 once `v0.4.0` was
   released. It is released, and B-05 is still `open`; its road-tracker adoption is step 3.
2. **The next release.** Spec-patches 14 and 18, the upload route and the `run-sql.sh` fix are on
   `main` but not in a tag.
3. **Adoption.** road-tracker replaces the generic half of its `rt_action_pkg` and `rt_rest_pkg`,
   `rt_contract` and its scripts with road-kit's at its next upgrade (spec-patch-16 section 6.7).
   Uncomment the spec-patch-15 and 16 lines in `bin/check-road-kit-parity.sh` in that commit.
4. **Bug-check findings of 4 December: fixed, deployed and tested on `ROAD_KIT_DEV` on 7 December.**
   Commits `8e99038` to `2f5bf89`, from thread 1 of
   `../ai-live-hub/spec/library/assessments/bugfix-plan-20261207.md`. All framework suites, the
   endpoint, agent and browser tests pass; over HTTPS ORDS gave the real client address with a forged
   `X-Forwarded-For`, and refused other origins with 403. Left to do:
   - atlas B-03 is updated; its `INDEX.md` still needs `bin/gen-index.sh`;
   - the Vite dev server needs no `ORIGINS_ALLOWED` entry: its proxy sends the ORDS host as `Origin`.
     Start it from `hello_world` with `source ../config/local.env && npm run dev` (sign-in tested);
   - done 16 December, in the v2 runner adoption (item 4a): no SQL file uses
     `whenever sqlerror exit sql.sqlcode` any more.
4a. **v2 runner adopted, 16 December 2026.** From `../sql-runner/spec/run-sql-v2-minimal.md`.
   - `bin/run-sql.sh` is the v2 runner, and `bin/sql/` holds its SQL files. A run is one
     SQLcl session that ends with a recompile and fails on any invalid object.
   - The create and drop chains are drivers: each `@` call has its own `@bin/sql/log BEGIN` and
     `END` line, 164 calls in all, including the `bin/render-auth-config.sh` template.
   - 83 `whenever sqlerror exit sql.sqlcode` lines are now `exit failure`, including those in
     templates, generators and the heredocs in `bin/get-test-token.sh` and
     `bin/run-endpoint-tests.sh`. The apps' copies of those two scripts still use the old line.
   - The session runs with serveroutput off, so 12 scripts that print with `dbms_output` now turn it
     on themselves and off at their end.
   - Tested: `deploy/create/00_full.sql` on `ROAD_KIT_DEV`, SUCCESS in 45 seconds as one session,
     101 BEGIN and END pairs (log `logs/dev/runs/20261216_175636_00_full_73759.log`, not committed).
   - **Updated to v2.1.0 on 17 December** (from sql-runner tag `v2.1.0`, `c96d3a5`). This adds
     `bin/run-sql.sh --query`, which returns a query's output with the same connection guard and
     database check, and writes nothing to a log. The estate rule is now to connect only through
     `bin/run-sql.sh`. Four scripts still call SQLcl directly and should move to `--query`:
     `bin/get-test-token.sh`, `bin/ensure-auth-key.sh`, `bin/set-principal-password.sh` and
     `bin/deploy-react.sh`. Not yet run against a database.
   - **Updated to v2.0.2 on 17 December** (from sql-runner tag `v2.0.2`, `8b87efe`). Before the
     script, the session lists any invalid object as `[WARN] INVALID BEFORE RUN` without failing.
     After it, any invalid object fails the run, and one that was already invalid is marked
     `(already invalid before the run)`. Not yet run against a database.
   - Drop chain run on `ROAD_KIT_DEV`, 16 and 17 December. `ROAD_KIT_DEV` is now empty: no objects
     and no ORDS modules. The dev app is down until road-kit is rebuilt with the 20 November
     sequence in `planning/build-plan-09-provider-profiles.md`, which includes a new signing key
     from `bin/ensure-auth-key.sh`.
     - `deploy/drop/97_demo.sql` must run before `deploy/drop/00_full.sql`; the driver does not
       call it. On 16 December only `00_full.sql` was run. It dropped the framework and left the
       demo objects, with `DEMO_TODO_API` and `DEMO_TODO_API_TEST` bodies invalid. The runner
       logged FAILURE (`ORA-20990: 2 invalid object(s)`, log
       `logs/dev/runs/20261216_225656_00_full_3414.log`).
     - On 17 December `deploy/create/00_full.sql`, then `deploy/drop/97_demo.sql`, then
       `deploy/drop/00_full.sql` each returned SUCCESS (logs `20261217_065308_00_full_57659`,
       `20261217_065351_97_demo_59096` and `20261217_065356_00_full_59298` in `logs/dev/runs/`).
     - The `Note: Module may not exist` lines did not print, because the modules existed, and no
       run was failed by a stray `ORA-` line.
     - Open: call `deploy/drop/97_demo.sql` at the top of `deploy/drop/00_full.sql`, so one
       command tears down everything.
   - Not changed: `bin/deploy-react.sh` sets `termout off` in its generated scripts. Whether
     the runner's final `check_invalid` output still shows there is untested.
   - road-kit's `skills/sql-runner/` copy is older than upstream; the installer does not update it.
   - **Updated to v2.0.1 the same day** (`e0184e6`, from sql-runner tag `v2.0.1`, `539e3c8`).
     This adds the connection guard. Every connect runs `bin/sql/guard.sh` first. The guard
     refuses a saved connection that is not in `config/connections.conf`, and a protected one
     without `ALLOW_PROD_SQL=yes`. A failed connect ends the session. `bin/sql/` now holds ten SQL
     files and `guard.sh`. The guard writes its file in `tmp/`, which `.gitignore` now excludes.
   - The map holds `expect_db=QUORATEDB`. Both connections in it, `road_kit_dev` and
     `quorate_admin`, reach QuorateDB. Every connect checks the database name, and a run that
     reaches another database stops with `ORA-20992`. The map is untracked, so this line is only
     on Simon's Mac.
   - Tested on v2.0.1: `deploy/create/00_full.sql` on `ROAD_KIT_DEV`, SUCCESS in 40 seconds, 101
     BEGIN and END pairs (log `logs/dev/runs/20261216_225407_00_full_1208.log`). After
     `expect_db` was added, `examples/verify-connection.sql` passed the check (log
     `logs/dev/runs/20261216_225546_verify_connection_3119.log`). Logs are not committed.
5. **Default look and components (ADR 02, accepted 2026-11-19).** `planning/adr-02-default-look-and-components.md`:
   road-kit ships the app shell, components and palette, and each app overrides the look in
   `src/brand.css`. Spec-patch 18 (`planning/spec-patch-18-default-look-and-shell.md`) builds it
   in `hello_world`, from the design canvas https://claude.ai/artifact/4wztTJzttNDT1pLH6Mp2ks.
   Ruled 19 November (all eight recommendations in section 11 accepted), built and committed the same
   day (`b4b406e`), tested on dev (build, theme check, nine browser tests); section 12 lists where the
   build differs. Atlas D-02 is amended. ADR 02 is committed and pushed in the six other repos that
   hold ADR 01 (aida, quorate, road-blogger, road-cal, road-ks, road-planner).
6. **Spec-patch 9 (provider profiles).** Ruled 19 November: finish under the self-issued JWT only. The
   §12 conformance rows pass under the scaffold, and the from-empty drop-and-rebuild of
   `ROAD_KIT_DEV` ran on 20 November (all suites pass; it also fixed two drop-chain bugs, committed
   `42a7e0b` on 5 December). Build plan 09 phase 6 is done. The `external_oidc` position and phase 7
   adoption are deferred.
7. **Spec-patches 10 and 11 are withdrawn** (19 November): the todo demo stays a simple list, with its
   contract describing only what that app needs, and Simon ruled that it satisfies the proof plan's
   W3. Events are left to one of the more complex apps. W4 was reworded on 20 November to end at the
   audit (an event is an optional addition by individual apps). The three row-level access items
   (checklist 27, 28, 30) are deferred (20 November) until Oracle Deep Data Security is available for
   customer OAuth2.
8. **Later patches:** the admin API converted to decisions (6.5); row-level access (checklist 27, 28,
   30; deferred until Deep Data Security supports customer OAuth2); the MCP projector for 0.3.0
   contracts (RK-11); batches (deferred 20 November; spec-patch-14 section 6 lists what is open).
   Atlas entries where road-kit is a `candidate`: B-03 (sign-in lockout), B-07 (dashboards for
   governed actions and sign-ins), F-12 (audit records calls, not field changes), F-14 (the admin test
   can leave no system administrator), F-16 (ORDS reserves `?q=`).

4b. **Spec-patch 19: schema comments and the deploy record, 20 December 2026. Built, and run on
   the recreated roadkitdb the same day.**
   `planning/spec-patch-19-schema-comments-and-deploy-record.md`; atlas RK-15.
   - `f62ad6f`: every table and column in `db/tables` is commented (120 columns), and
     `99_verify.sql` fails a deploy if any table or column in the schema has no comment.
   - `95a0b4d`: `road_deploys`, `bin/deploy-stamp.sh` and `98_deploy_record.sql`. `00_full.sql`
     ends by writing one row: run id, release tag, `git describe`, commit, dirty flag, contract
     version, session and proxy user.
   - First run, 20 December: the comment check failed on the tables Oracle makes for the
     `road_reserved_composition` assertion (`ORA$SA$TE_*`, `ORA$SA$VC_*`). Fixed in `e885640`: they
     are skipped by name. Then the checks passed: `road_deploys` has one row, run
     `20261220_113522_00_full_31328`, commit `e885640`, not dirty, `release_tag` null, and
     `$SQL_RUNNER_RUN_ID` expanded in the `@` path. `contract_version` was null in that row,
     because `00_full.sql` runs before the separate `96_contract.sql` step loads `road_contract`.
     Fixed, not yet run: `bin/deploy-stamp.sh` now reads `envelope.contract_version` from
     `contract/<APP_NAME>.gsc.json` (Simon's decision, 20 December). The next full deploy is its
     first run.
   - Corrected in comments, not in the scripts' `--` headers: `jwt_scaffold_credentials` stays
     deployed under `external_oidc` (spec-patch-09 2.3a), and its salt comes from `os.urandom` in
     `bin/set-principal-password.sh`.
   - Found while writing comments: nothing reads `road_principals.credentials_changed_at`, nothing
     sets `road_principals.email`, and nothing calls `road_audit_api.log_admin_action`.
   - Parity: nine quorate table scripts now show as diverged, only because of the comments.

## How to test

- Framework PL/SQL, all suites: `bin/run-sql.sh --env dev --script test/plsql/run-framework-tests.sql`.
- Password sign-in, and passkeys from a setup link to removal, in a browser:
  `source config/local.env && bin/run-browser-smoke.sh --env dev`. Not while the endpoint tests run.
- Agents, the governed surface, `road-cli` and the My agents, Todos and app shell pages, with fixtures made and removed, no
  password: `bin/run-agent-tests.sh --env dev`. It reuses a Playwright browser folder if
  `PLAYWRIGHT_BROWSERS_PATH` names one (road-tracker's `.playwright-browsers` has version 1217).
- A fresh Claude Code session using the generated skill (costs about 0.16 USD):
  `bin/run-skill-acceptance.sh --env dev`.
- Contract: `node scripts/validate-gsc-contract.mjs contract/hello_world.gsc.json`;
  `node test/contract/check-contract-coverage.mjs --env dev` (deployed handlers against the contract);
  `node scripts/generate-modules.mjs --check`; `node scripts/generate-skill.mjs skills/hello_world/skill.config.mjs --check`;
  `node test/skill/generate-skill.test.mjs`; `bin/check-handler-coverage.sh`.
- After changing the contract: `node scripts/contract-to-sql.mjs`, then
  `bin/run-sql.sh --env dev --script deploy/create/generated/96_contract.sql`.
- `bin/run-sql.sh` fails a run on any line that starts with `ORA-`, `PLS-` or `SP2-` (since `8489181`),
  but it can probably still report SUCCESS when a package fails to compile: the `USER_ERRORS_CHECK`
  rows start with the object name, so the check does not match them (read from the script, not tested).
  Read the log's `USER_ERRORS_CHECK`.
- A private package function cannot be called inside SQL (PLS-00231).

`ROAD_KIT_DEV` is on QuorateDB, which holds live data (atlas F-07): work only in that schema.

## Open

- **The endpoint and login tests need `config/local.env` loaded.** `bin/run-endpoint-tests.sh` and
  `bin/run-browser-smoke.sh` do not source it themselves: run `source config/local.env` first
  (for `ROAD_ORDS_HOST` and `AUTH_PROFILE`). They no longer need a test password. A rebuild removes
  ADMIN's password; Simon sets it, for signing in by hand only, with
  `bin/set-principal-password.sh --env dev --subject ADMIN` (last done 20 December).
- **Agents work under the scaffold profile only** (`spec/authentication-spec-v1.md` 11.6).
- **Parity:** the new framework files are listed, commented, in `bin/check-road-kit-parity.sh`.
- **Run logs:** run logs from 20 November onwards are untracked in `logs/dev/runs/`, and
  `.codex/db-history.sqlite` has uncommitted changes. Whether to commit them depends on the decision
  in Next, step 4.

- **roadkitdb recreated and road-kit redeployed, 20 December 2026.** ADMIN created `ROAD_KIT_DEV`
  (no authentication, the grants of `admin/grant-schema-privileges.sql`, 500 MB on DATA) and
  `ROAD_DEPLOY` with `connect through`. Simon ran `admin/setup-road-kit-dev-login.sh`, which set
  ROAD_DEPLOY's password and saved `roadkitdb_roadkit_dev`; road-planner's schemas use the same
  ROAD_DEPLOY. Then, from empty: `deploy/create/00_full.sql`, `bin/ensure-auth-key.sh --env dev`
  (kid `hello_world-dev-c8b76c566d72`), `80_standalone.generated.sql`, `97_demo.sql`,
  `generated/96_contract.sql`, `bin/deploy-react.sh --env dev --app hello_world`. 138 objects, none
  invalid. All suites pass: framework PL/SQL (9 suites), endpoint (126 tests), browser smoke (2),
  agents (19), surface (26), road-cli (15), browser (9), contract coverage (15 handlers).
- **Tests make their own people (`c82a297`, Simon's decision, 20 December).** The fixed `USER1`
  fixture and `ROAD_TEST_PASSWORD` are gone. The agent, browser and skill tests make
  `TEST_AGENT_OWNER` and `TEST_AGENT_OTHER`; the endpoint and browser tests make
  `TEST_ENDPOINT_ADMIN` with a random password for the run, and `TEST_ENDPOINT_USER`. Each run
  removes them (pattern `test-principal-per-run`). No test needs `config/local.env` beyond
  `ROAD_ORDS_HOST` and `AUTH_PROFILE`; Simon's `ROAD_TEST_PASSWORD` line there can go. ADMIN's
  password is now only for signing in by hand. Found on the way: SQLcl reads `/*` in a `--` comment
  as a block comment when SQL comes on standard input, and misparses a script with a WHENEVER line,
  an anonymous block and a later block holding a MERGE; `bin/password-hash.sh` uses UPDATE then
  INSERT for that reason. `bin/set-principal-password.sh` changed with it and has not been run
  interactively since.
- **Parity:** `bin/get-test-token.sh`, `bin/run-endpoint-tests.sh`, `config/local.env.example` and
  `bin/check-road-kit-parity.sh` now differ from the other road-* repos, which still use USER1 and
  `ROAD_TEST_PASSWORD`. The new `bin/test-principals.sh` and `bin/password-hash.sh` must travel with
  `run-endpoint-tests.sh`. Recorded in road-atlas D-11 (supersedes D-03) and F-19.
- **Earlier note: roadkitdb was dropped and recreated.** On 20 December the saved connections `road_kit_rk`
  (17 December) and `roadkit_admin` (23 November) still held the old wallet and descriptor. Each
  attempt waited 64 seconds (`retry_count=20`, `retry_delay=3`) and `bin/run-sql.sh --query` then
  reported only "the session ended before the query ran", without the Oracle error. That missing
  error is a sql-runner gap.

## Waiting on Simon

- When to carry the test-principal change (atlas D-11) to the other road-* repos.

- What to do with `spike/instant-search`: merge it, keep it as a branch, or delete it and drop its
  objects from `ROAD_KIT_DEV`.
- When to tag the next release.
- Whether to stop committing `logs/` and `.codex/db-history.sqlite`.
