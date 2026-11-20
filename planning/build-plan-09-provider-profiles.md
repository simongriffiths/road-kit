# Build Plan 09 — Provider Profiles and Principal Credentials

**Design:** `planning/spec-patch-09-provider-profiles-and-credentials.md`. Read it first; this file
sequences the work and records what each phase actually cost.

**Status: phases 1-5 complete. Phase 6 is done under the scaffold profile, including the from-empty
rebuild (20 November 2026); its `external_oidc` position is deferred (19 November 2026). Phase 7 not started.**

---

## Phase 1 — PBKDF2 in PL/SQL — **COMPLETE 2026-08-26**

Deployed to `road_kit_dev` and green.

| Check | Result |
|---|---|
| `JWT_SCAFFOLD_CRYPTO` spec + body | VALID |
| `JWT_SCAFFOLD_CRYPTO_TEST` spec + body | VALID |
| `USER_ERRORS` for either package | none |
| **`jwt_scaffold_crypto_test.run_all`** | **10 passed, 0 failed** |
| Default cost, measured through the shipped package | **80 ms at 10,000 iterations** |
| Create-chain references all resolve | ✅ |

Runs `20260826_225726_deploy_crypto` and `20260826_225756_time_default`.

**Four published PBKDF2-HMAC-SHA256 vectors pass**, at c=1, c=2, c=4096 (32 bytes) and c=4096
(40 bytes). RFC 6070's own vectors are SHA-1 and do not apply; these are the SHA-256 equivalents of
the same four cases.

**The 40-byte vector is the one that earns its place.** The credential store only ever asks for 32
bytes — exactly one SHA-256 block, where the block index is always 1 — so a single-block
implementation passes every 32-byte vector and is indistinguishable from a correct one. It was the
shape the design probe used, and it would have shipped undetected. Only a derived key longer than
the hash width proves the block index is fed in at all. Full RFC 2898 §5.2 block iteration is
implemented for that reason, not for a requirement.

**Also asserted, because they are properties the credential store depends on rather than properties
of the algorithm:** the same inputs give the same digest; two principals choosing the same password
with different salts do not collide; the iteration count changes the output; null password, null
salt, zero iterations, zero `dk_len` and zero-length salt each raise `-20001` rather than deriving
something; `random_salt` returns the requested width and does not repeat.

`test_default_cost_not_weakened` is not a test of the algorithm. It fails if
`c_default_iterations` drops below 10,000, so lowering the cost requires editing an assertion and
not just a constant.

**Two things found doing it, both now in comments where they will be read:**

- **An empty password reaches `DBMS_CRYPTO.MAC` as a NULL key**, because
  `UTL_I18N.STRING_TO_RAW('')` is NULL — Oracle cannot represent a zero-length RAW. The resulting
  `ORA-28239` is an error about key management raised several frames from the actual cause. Guarded
  explicitly.
- **`deploy/drop/70_package_bodies.sql` does not need an entry.** It drops only the patch-06/07
  bodies; everything else, `jwt_scaffold_auth_api` included, is removed by dropping the package in
  `60_package_specs.sql`. Adding body drops here would look tidier and would be inconsistent with
  how the sibling scaffold package is treated.

**Not done, deliberately:** a full `00_full` drop-and-rebuild. The create and drop chains are wired
and every reference resolves, but proving the ordering end to end is phase 6's job, and tearing down
`road_kit_dev` to prove a leaf package is the wrong trade this early.

**Not added to `bin/check-road-kit-parity.sh`.** These four files are framework surface and road-cal
will hold them, but it does not yet — the divergence is deliberate and current, which is the
condition the script's header describes for files it does not list. **Add all four to the array in
the same commit as road-cal's adoption**, per the rule in that header, and not before.

---

## Phase 2 — `jwt_scaffold_credentials` and the password-setting script — **COMPLETE 2026-08-26**

Deployed to `road_kit_dev` and green. Design: spec patch §3.1, §3.2, §3.4.

| Check | Result |
|---|---|
| `JWT_SCAFFOLD_CREDENTIALS` + `..._UPDATED_AT_TRG` | created |
| Constraints: PK, FK cascade, iterations floor, algorithm whitelist | all present |
| `bin/set-principal-password.sh --self-test` | PASS, matches `jwt_scaffold_crypto_test.c_v1_c1` |
| Password set for `ADMIN` | row written, 16-byte salt, 32-byte digest, 10,000 iterations |
| `road_principals.credentials_changed_at` | SET |
| **Stored digest recomputed outside the DB from the password that produced it** | **matches** |
| **Plaintext present anywhere under `logs/` or `.codex/`** | **none** |
| Re-set the same principal | still exactly 1 row, digest changed — MERGE takes the matched branch |
| Unknown subject | `ORA-20001` naming the subject and issuer, exit 33 |
| Mismatched / empty password, iterations below floor, missing args | each refused before any database call |

Runs `20260826_230727` (set) and the readback and row-count runs following it.

**The leak check is the phase's real assertion.** A random password was generated, piped in, and
then searched for across `logs/` and `.codex/` — both tracked in git. It appears in neither. Worth
re-running whenever this script changes, because nothing else in the suite would notice its loss.

**Doing that check corrected the design's own rationale.** §3.4 claimed `run-sql.sh` "logs the
script it runs". It does not: it logs INFO headers, a `SCRIPT_SHA256`, the INTENT block and SQLcl's
output, with `set echo off`. The generated SQL body appears nowhere in the log — grepping the set
run for `hextoraw` returns zero lines. The real hazard is `--log-level debug`, which sets
`set echo on` and echoes every statement into a tracked log; a plaintext literal would be committed
the first time anyone debugged this script. Narrower than claimed, still worth designing against,
and §3.4 now says so accurately.

**A related claim was also wrong and is corrected in §3.4.** The 2026-08-18 history rewrite was
caused by credentials in *source* — a committed fallback in `bin/get-test-token.sh` and salt/hash
constants in `jwt_scaffold_auth_api.pkb` — not by anything in `logs/`.

**One caution the scan taught:** a three-character search string matches SHA-256 hex by chance.
`bbb` "hit" two logs, both inside `SCRIPT_SHA256` values. Use a high-entropy password for the check,
as the run did, and read the hits rather than trusting the exit code.

**Verification had to happen outside the database, which is the point.** The obvious check — ask
PL/SQL to derive from the password and compare — would send the plaintext to SQLcl and into a
tracked log, defeating the design. So the salt, digest and iteration count are read back as hex and
recomputed in python instead. Agreement between the two PBKDF2 implementations is established
separately, by both sides matching the same published vector: `--self-test` here,
`test_rfc_vector_one_iteration` there.

**`credentials_changed_at` was already there.** `road_principals` has carried the column since
patch 06 and nothing had ever written it; `road_admin_api.pks` line 69 calls it "credential-store
surface, not role administration". This is the credential store, so it writes it.

**The dev `ADMIN` principal now has a credential whose plaintext is not recorded anywhere** — it was
generated randomly to keep it out of this transcript. The row is inert until phase 3 rewires
`check_credentials`; login still uses the compiled-in constants. Phase 3 should set a fresh password
it knows.

---

## Phase 3 — the login path reads the table — **COMPLETE 2026-08-26**

Deployed to `road_kit_dev` and green.

| Suite | Result |
|---|---|
| **`jwt_scaffold_auth_api_test`** (new) | **10 passed, 0 failed** |
| `jwt_scaffold_crypto_test` | 10 passed, 0 failed |
| `error_api_test` | 7 passed, 0 failed |
| `road_ctx_pkg_test` | 13 tests passed |
| `road_admin_api_test` | 22 passed, 0 failed |
| `road_audit_api_test` | 4 passed, 0 failed |
| Invalid objects in the schema | none |
| Test fixtures surviving rollback | none |

Run `20260826_231731_phase3_verify` and the deploy immediately before it.

**The six constants are gone**, along with the `if/elsif` chain that used them.
`check_credentials` is replaced by `resolve_principal`, which returns a `principal_id` rather than a
boolean — the caller needs the identity, not just the verdict, because the token's `sub` must come
from `ROAD_PRINCIPALS` and because phase 4 derives the scope from that principal.

**`test_no_credential_constants_remain` is the regression guard.** It queries `USER_SOURCE` for long
`hextoraw` literals and for the old constant names. Reintroducing a hardcoded digest fails the suite
rather than quietly working.

**Three things this made possible that the constants could not express:**

- **A principal with no password.** Normal for anyone created through the admin screens, and normal
  under `external_oidc`. The old code had no way to represent it.
- **`SUSPENDED` and `RETIRED` are now enforced.** `ROAD_PRINCIPALS.STATUS` has carried those values
  since patch 06 with nothing checking them. A correct password no longer admits a suspended
  principal.
- **Per-row iteration counts verify.** A credential written at 2,500 iterations verifies at 2,500
  while the default is 10,000, which is what makes raising the cost safe for existing rows.

**Every failure returns the same thing.** Unknown subject, no credential, suspended, wrong password
and wrong algorithm are indistinguishable to the caller — `resolve_principal` returns NULL and the
endpoint returns one `invalid_credentials`. The login endpoint must not become an oracle for which
usernames exist.

**`password_digest` was deleted too.** It was the old single-round SHA-256 helper, unreferenced once
the constants went, and a weak primitive sitting beside a strong one is an invitation.

**Two compile errors worth knowing, both in the test package, both fixed:**

- **PLS-00231** — a package-private function may not be called inside a SQL statement.
  `current_issuer` had to be assigned to a local before the `INSERT` could use it.
- **PLS-00684** — `JSON_OBJECT ... RETURNING CLOB` is not a valid PL/SQL expression. It needs
  `SELECT ... INTO`.

**`bin/rotate-scaffold-credential.sh` is deleted, and removed from the parity array.** road-cal still
holds the file until it adopts, so that is a deliberate current divergence — which is what an
unlisted file means. A comment in the array says so and says not to re-add the line.

**Not done: setting passwords for the dev principals.** `ADMIN` holds the random credential phase 2
wrote, whose plaintext is recorded nowhere; `USER1` has none. Choosing real dev passwords is Simon's,
not something to generate and print into a transcript:

```bash
bin/set-principal-password.sh --env dev --subject ADMIN
bin/set-principal-password.sh --env dev --subject USER1
```

The suites do not need them — every test builds and rolls back its own fixture.

---

## Phase 4 — Per-principal scope — **COMPLETE 2026-08-26**

Deployed to `road_kit_dev` and green. Design: spec patch §4. **Closes spec-patch-06 §8.4.**

| Suite | Result |
|---|---|
| `jwt_scaffold_crypto_test` | 10 passed, 0 failed |
| **`jwt_scaffold_auth_api_test`** (5 new scope tests) | **15 passed, 0 failed** |
| `error_api_test` | 7 passed, 0 failed |
| `road_ctx_pkg_test` | 13 tests passed |
| `road_admin_api_test` | 22 passed, 0 failed |
| `road_audit_api_test` | 4 passed, 0 failed |
| `demo_todo_api_test` (run separately — see below) | 14 passed, 0 failed |
| Invalid objects | none |
| **Real login, real principals** | `ADMIN` → `road.admin.rw session.me.read todo.rw`; `USER1` → `session.me.read todo.rw` |

Runs `20260826_23*` (four deploy iterations — see the two defects below), `demo_suite`,
`real_admin_roles`, `real_login`.

**`jwt_scaffold_auth_api.effective_ords_scope`** joins `ROAD_PRINCIPAL_ROLES` → `ROAD_ROLE_PERMISSIONS`
— deliberately the identical join `road_ctx_pkg.begin_request` uses to populate session context, so
a token's scope and a session's effective permissions can never disagree — intersected with
`USER_ORDS_PRIVILEGES.NAME` excluding `oracle.%`, so an operation-level permission
(`road.role.grant`, `todo.create`) never leaks into a scope claim; only the coarse URL-gate names do.

**A regression was found and fixed before it could ship: `road.user_admin` had no path to
`road.admin.rw`.** `road.user_admin` holds `road.role.grant` and `road.role.revoke`, both of which
live under `/api/v1/admin/*`, gated by the single coarse `road.admin.rw` privilege — but nothing had
ever attached that coarse permission to that role, because under the old fixed scope list every
principal carried it regardless. Once scope became per-principal, `road.user_admin`'s calls would
have authenticated correctly and then been refused by ORDS before `require_permission` ever ran —
correct fine-grained authority, blocked by a missing coarse one, and invisible until this phase made
scope derivation real. `test_user_admin_scope_includes_admin_rw` is the regression guard.

**Two new framework permissions, seeded in `95_data.sql`, both reserved:** `road.admin.rw` →
`road.system_admin` and `road.user_admin`; `session.me.read` → `user`. Named identically to their
ORDS privileges, which is not a convention — it is the join.

**The demo app needed a matching fix, found by checking `road_kit_dev`'s actual deployed state
before assuming.** `todo.rw` was a real `USER_ORDS_PRIVILEGES` row but not a `ROAD_PERMISSIONS` row
— the demo's old mechanism was appending `todo.rw` directly onto `jwt_scaffold_config.scope_name`,
which every real login would have stopped reading the moment this phase landed. Without the fix,
phase 4 would have silently locked every scaffold principal out of `/todos/*`. Fixed in `97_demo.sql`:
`todo.rw` seeded as an *unreserved* permission (the demo's to compose, not the framework's), attached
to `user` and `todo_admin`, matching how the five fine-grained `todo.*` permissions are already
attached. `Rule 1` holds — the fix is in the demo's own deploy script, not the framework's.

**Two defects found deploying this, both Oracle-specific and both now documented in the code that
tripped on them:**

- **`scope_name != ''` is never true.** `''` is `NULL` in Oracle, so `x != NULL` evaluates to
  `UNKNOWN` for every row and a `WHERE` clause built on it silently matches nothing — the `UPDATE`
  ran clean, reported success, and left the row unchanged. `IS NOT NULL` is the correct test, used
  now everywhere this pattern appears.
- **`JWT_SCAFFOLD_CONFIG.SCOPE_NAME` was `NOT NULL`**, so the fix above — set it to `NULL` for a
  permission-less principal — failed with `ORA-01407` the first time it was tried honestly. The
  column is now nullable (`db/tables/jwt_scaffold_config.create.sql`); the already-deployed
  `road_kit_dev` schema was migrated by hand with one `ALTER TABLE ... MODIFY (scope_name null)`,
  the same weight as the `CREATE ANY CONTEXT` retrofit patch 06 needed — a manual step against a
  dev-only schema with no service to preserve, not a scripted migration nobody will ever run again.

**`demo_todo_api_test` needs its own commit ahead of it, unrelated to this phase.** Running it
immediately after the other suites in the same uncommitted session raises `ORA-12841`
("cannot alter the session parallel DML state within a transaction") — a known road-kit artifact,
already in the lessons doc. Run it separately with a leading `commit;`; 14/14 clean.

**`bin/get-test-token.sh`'s default form and the conformance suite's negative cases are unaffected**
— they call `issue_token` directly with `p_scope` supplied or defaulted from the now-`NULL` config,
neither of which touches `effective_ords_scope`.

**Two comments elsewhere corrected to match reality**, both had said the ORDS gate was
*"decorative... becomes meaningful once road-kit is the issuer"*: `api/modules/admin/privileges.create.sql`
and `api/modules/todos/privileges.create.sql`. It is meaningful now; both say so.

**A side effect worth recording:** `ADMIN` and `USER1` in `road_kit_dev` now hold known dev
passwords, set while verifying this phase end to end — closing the item phase 3 left open. Neither
plaintext is recorded anywhere in this repository.

---

## Phase 5 — The switch — **COMPLETE 2026-08-26**

Deployed and mechanically proven against `road_kit_dev`, both directions. Design: spec patch §2,
corrected against what building it actually required — see §2.2 and §2.3a of the patch, and the
summary below.

**`AUTH_PROFILE`** is an environment variable, no default — answers open question 1 (§8). Two
recognised values, taken character-for-character from `authentication-spec-v1.md` §8:
`ords_local_jwt_scaffold`, `external_oidc`.

**`bin/render-auth-config.sh`** now branches on it, producing two artifacts instead of one:

| Artifact | Under `ords_local_jwt_scaffold` | Under `external_oidc` |
|---|---|---|
| `80_standalone.generated.sql` | Scaffold JWT profile, from `80_standalone.sql.tmpl` | External provider's JWT profile, from the new `80_standalone.external_oidc.sql.tmpl`, requiring `ROAD_AUTH0_DOMAIN` + `ROAD_AUTH0_AUDIENCE` |
| `90_rest_auth.generated.sql` | The two real `@`-includes for `api/modules/auth/` | An explicit `ords.delete_module` call (see below) — not merely empty |

**The design's own scope was too broad, and phase 5 corrected it while building.** The spec
originally said `00_full.sql` would include or skip "the scaffold-only objects" — tables, packages,
triggers, the ORDS module, all of it. Only the ORDS module actually needs to be conditional:
`jwt_scaffold_auth_api` stays deployed and directly callable via PL/SQL under `external_oidc`
(confirmed — called it with a wrong password against `road_kit_dev`, got a normal `401`), because
the registered JWT profile is the real trust boundary and only one is ever registered. Anything the
scaffold mints carries the scaffold's own issuer, which is not the issuer ORDS is validating against
under this profile, so it is refused exactly as any other unrecognised token would be. The public
HTTP endpoint is a different kind of residue — reachable by anyone, unauthenticated, by design — and
is the one thing genuinely removed. This took the conditional mechanism from five chain files down
to one, verified completely rather than five files verified partially.

**A second, sharper defect was found and fixed the same way — by checking, not assuming.** Simply
omitting the auth module's `@`-include stops it being *created* on a fresh deploy, but does nothing
to a module already registered from a *prior* scaffold deploy. The first version of this mechanism
rendered an empty no-op fragment under `external_oidc`, redeployed `90_rest.sql` against
`road_kit_dev` — which had the scaffold module from every earlier phase — and a `SELECT` against
`USER_ORDS_MODULES` showed `/jwt-auth/` still there. "Not recreating" and "removing" are different
operations, and only the second is correct for a schema that is *switching*, not deploying fresh.
Fixed: the `external_oidc` fragment now actively calls `ords.delete_module`, guarded the same way
every other `delete_module` call in this codebase is. Re-verified: zero rows.

**A third, smaller defect: the template's own prose tripped the leftover-placeholder check.** The
new template's INTENT comment described "the three `@@ROAD_AUTH0_*@@` placeholders" in prose, using
the literal `@@...@@` syntax as a shorthand — which the render script's own
`if [[ "${CONTENT}" == *"@@ROAD_"* ]]` catch-all then flagged as an unsubstituted placeholder,
because it does not distinguish a real template slot from a comment describing one. Fixed by not
writing the syntax in prose. A related but separate bug in the *diagnostic* that reports which
placeholder was left — `grep -o '@@ROAD_[A-Z_]*@@'` — could never have named the real three anyway,
since `AUTH0` contains a digit and the character class didn't include one; fixed to `[A-Z0-9_]*`.

**Full mechanical proof, both directions, against `road_kit_dev`:**

1. Rendered under `ords_local_jwt_scaffold` with the real `ROAD_ORDS_HOST` — reproduced the
   already-registered issuer, audience and JWKS URL exactly. Redeployed; all 15 login+scope tests
   still passed. A pure regression check: the new indirection changed nothing for the profile
   already in use.
2. Rendered under `external_oidc` with placeholder (non-functional — no live Auth0 tenant exists
   for road-kit yet; that is phase 6's job) values. Deployed: the JWT profile switched to the fake
   issuer/audience/JWKS URL, `jwt_scaffold_config` was untouched (the external template never writes
   it), and the auth module was confirmed gone by direct query, not assumption.
3. Reverted to `ords_local_jwt_scaffold` with the real host. Full round trip confirmed: profile back
   to `urn:road:hello_world:dev`, auth module back at `/jwt-auth/`, and **every affected suite green
   again** — crypto 10, login+scope 15, error_api 7, road_ctx_pkg 13, road_admin_api 22,
   road_audit_api 4, demo_todo_api 14 (run separately, `commit;` first, per the known ORA-12841
   artifact), zero invalid objects. `road_kit_dev` is left in the same working state phase 4 left
   it in.

**`bin/ensure-auth-key.sh` now refuses cleanly under `external_oidc`** rather than falling into a
misleading "no `JWT_SCAFFOLD_CONFIG` row" error whose own suggested fix (render and run
`80_standalone.generated.sql`) would never actually create one under that profile. Checked first,
before argument parsing: `exit 0` with a one-line explanation.

**Not done, correctly deferred to phase 6:** a live Auth0 tenant. Everything proven here used
placeholder values sufficient to prove the *mechanism*; proving the *provider* — a real Auth0 API,
real roles, a real sign-in — is phase 6's job, and needs the shared SPA application and the console
work road-cal's superseded `auth0-manual-setup.md` already designed.

**Spec patch corrections, both made while building rather than left for phase 6 to discover:** §2.2
narrowed to match the mechanism actually built (one conditional file, not five, with the reasoning
in the new §2.3a); §8 open question 1 answered — an environment variable, no default, for the same
reason `ROAD_ORDS_HOST` already is one.

---

## Phase 6 — Conformance under both profiles — **scaffold position, 19 November 2026**

Design: spec patch §6. `authentication-spec-v1.md` §12's table, passing under each profile, with the
profile as an input rather than a variant of the tests. Includes the full drop-and-rebuild phase 1
deferred, in each position of the switch.

**Ruled 19 November 2026 (spec patch §6.1): finished under the self-issued JWT only.** The
`external_oidc` position, which needs Auth0 console objects and the shared SPA application (the
analysis is in road-cal's superseded `auth0-manual-setup.md` §0), is deferred to the last act, as
atlas D-01 already says, because of F-01's 1,000-token monthly cap.

| Item | State |
|---|---|
| §12 rows under the scaffold: no token 401, login 200, valid token 200, malformed token 401, bad signature 401, expired 401, wrong issuer 401, wrong audience 401, missing scope 401, authenticated without permission 403 (with `FORBIDDEN` and the missing permission named), and the same principal admitted where entitled | **Pass.** `bin/run-endpoint-tests.sh --env dev`, run `20261119_190224`: 122 passed, 0 failed. `test/endpoint/auth-conformance.endpoint.sh` carries one assertion per row and names the row. |
| Phase-1 files in the parity array | Done: `check-road-kit-parity.sh` lists `jwt_scaffold_crypto`, its test, `jwt_scaffold_credentials` and its trigger. |
| `AUTH_PROFILE` has no default | Done (phase 5), `bin/render-auth-config.sh`. |
| Full drop-and-rebuild of `ROAD_KIT_DEV` from empty, scaffold position | **Done, 20 November 2026.** `deploy/drop/97_demo.sql` then `deploy/drop/00_full.sql` (run `20261120_111901`), then `deploy/create/00_full.sql` (`20261120_111939`), `bin/ensure-auth-key.sh`, `80_standalone.generated.sql` and `97_demo.sql` with the contract SQL (`20261120_112027`), then `bin/deploy-react.sh`. No invalid objects; every `USER_ERRORS_CHECK` empty. The proof found two drop-chain bugs, fixed: `api/modules/admin/module.drop.sql` named the old `road_cal_api.admin` so the `hello_api.admin` module survived teardown, and `deploy/drop/90_rest.sql` never called the admin drops. After the rebuild: framework PL/SQL suites 0 failed (9 suites); `bin/run-agent-tests.sh` 19 + 26 + 15 passed and 9 browser tests; `bin/run-endpoint-tests.sh` 127 passed, 0 failed; `bin/run-browser-smoke.sh` 2 passed. The first two agent-test runs failed with 401 on every call a few minutes after the new signing key (ORDS caching the old JWKS is the likely cause, not confirmed); the third passed with no change. |
| The suite takes the profile as an input | **Not done, by the ruling.** `bin/run-endpoint-tests.sh` is scaffold-only (spec patch §6.1). |
| `external_oidc` position and its rebuild | **Deferred.** |

---

## Phase 7 — Adoption

Unchanged by the 19 November ruling, and not started. road-cal copies the shared surface — see its `spec-patch-09-adoption-note.md` — and adds its own
four privilege names as permissions. road-blogger already runs `external_oidc` and takes the switch,
not the scaffold. Add the phase-1 files to the parity array in the same commit.
