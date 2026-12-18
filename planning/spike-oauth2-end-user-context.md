# Spike: configurable OAuth 2.0 provider on ADB and ORDS

Status: paused, 18 December 2026, after S2 was refused. Simon has reported the result to Oracle
development and is waiting for a reply. Still on roadkitdb: schema `SPIKE_OAUTH2` with its ORDS
module `idp`, and ADMIN's network ACE for the roadkitdb host (undo: `spike/oauth2/s1_drop.sql`).
The S1 client secret was kept only in a scratchpad file that may be gone; if so, regenerate it
with `spike/oauth2/s1_load_secrets.sh`.

## 1. The question

The goal is Deep Data Security (DDS) on ADB: rows and columns authorised in the database from
the end user's identity and data roles, reached through ORDS. The OAuth 2.0 provider is the
way in, so it is tested first; stage S6 is the DDS proof itself.

Does Autonomous AI Database (roadkitdb, 26ai) with its managed ORDS accept the configurable
OAuth 2.0 identity provider (`IDENTITY_PROVIDER_TYPE = OAUTH2`) and act on it: validate a
token against our JWKS, set an end-user security context, and activate data roles mapped from
the token's `roles` claim?

The Oracle 26 guide (Database Security Guide, "Configure the Database for IAM Integration",
step 3.4, and the Keycloak chapter) says it is not supported on Autonomous AI Database. We have
been told the docs are out of date. The spike settles it with evidence either way.

This is not the ORDS JWT profile (`OAUTH.CREATE_JWT_PROFILE`) that `ords_local_jwt_scaffold`
already uses. That profile only lets ORDS accept a bearer token; the database never sees the
user. The feature under test passes the user's identity and roles into the database session.

## 2. Why self-minted tokens

Keycloak is the documented template, but we replace it with tokens we sign ourselves. That
lets us set every header and claim, and produce each failure case on purpose. A pass with our
tokens says the database honours a standards-shaped issuer, not just Keycloak.

road-kit already signs RS256 tokens in the database (`jwt_scaffold_auth_api.issue_token`) and
serves a JWKS (`jwks_document`, public `auth` module). The spike copies that approach into its
own package with its own key, so the scaffold is not changed.

## 3. Documented setup mapped to the spike

| Keycloak doc | Spike |
|---|---|
| Realm issuer `https://keycloak.example.com/realms/deepsec` | `https://<roadkitdb ORDS host>/ords/spike_oauth2/idp` |
| JWKS `.../protocol/openid-connect/certs` | `GET .../idp/certs`, from the spike package |
| ORDS confidential client `ords_client`, client credentials | `POST .../idp/token` with `grant_type=client_credentials`, minted by the spike package |
| Database audience `db_app` (hard-coded audience mapper) | `aud: "db_app"` in the database-access token |
| End-user token: `aud` has `ords_client`, `preferred_username`, `sub`, top-level `roles` | Same claims, minted by `POST .../idp/login` for named test users |
| Realm roles `EMPLOYEE`, `MANAGER` | Same names |

Database configuration, from the guide:

```sql
ALTER SYSTEM SET IDENTITY_PROVIDER_TYPE = OAUTH2 SCOPE=BOTH;
ALTER SYSTEM SET IDENTITY_PROVIDER_CONFIG = '{
  "issuer": "<spike issuer>",
  "jwks_uri": "<spike issuer>/certs",
  "audience": "db_app",
  "username_claim": "preferred_username",
  "unique_id_claim": "sub",
  "application_id_claim": "client_id",
  "roles_claim": "roles"
}' SCOPE=BOTH;

CREATE DATA ROLE employee_role MAPPED TO 'ROLE=EMPLOYEE';
CREATE DATA ROLE manager_role  MAPPED TO 'ROLE=MANAGER';
CREATE APPLICATION IDENTITY spike_app MAPPED TO 'CLIENT_ID=ords_client';
CREATE ROLE spike_db_role;
GRANT CREATE SESSION, CREATE END USER SECURITY CONTEXT TO spike_db_role;
-- then data role and application identity grants as the guide sets out (step 4 and 5)
```

## 4. Stages

Each stage is a gate. A stage that fails ends the spike with that failure as the finding,
unless the error points to something on our side that we can fix.

**S0. Read-only probe (no changes).** Through `bin/run-sql.sh --query --env dev`:
database version and release update, ORDS version (`ords_metadata.ords_version`, or the
`/ords/` landing), `SHOW PARAMETER identity`, whether `IDENTITY_PROVIDER_TYPE` lists `OAUTH2`
among its values (`v$parameter_valid_values`), and whether `CREATE DATA ROLE` and
`CREATE END USER SECURITY CONTEXT` exist as privileges (`system_privilege_map`).

**S1. Issuer.** A spike schema `SPIKE_OAUTH2` with an RSA key, a package that mints both
tokens, and a public ORDS module `idp` serving `certs`, `token` and `login`. Done when `curl`
shows the JWKS and both tokens decode with the claims in section 3, and the database can
fetch its own JWKS (`utl_http` or `dbms_cloud.send_request` from the spike schema; this is the
outbound path the database will use for `jwks_uri`).

**S2. Database accepts the provider.** As `ADMIN`: the two `ALTER SYSTEM` statements, then
`SHOW PARAMETER identity`. Also try `DBMS_CLOUD_ADMIN.ENABLE_EXTERNAL_AUTHENTICATION` with
type `OAUTH2`, since that is ADB's documented route for the other providers. Record the exact
error if refused. This is the stage the docs say fails.

**S3. Roles and identities.** The `CREATE DATA ROLE`, `CREATE APPLICATION IDENTITY` and grant
statements from section 3.

**S4. End-user context from a direct client.** Attach the end-user token to a session from
outside ORDS and read back the context (end-user name, active data roles). Open point: which
client API does this for OAUTH2 (JDBC thin and python-oracledb are the candidates). To be
researched before the stage; no driver is named in the guide.

**S5. End-user context through ORDS.** The Keycloak chapter has ORDS, as confidential client,
fetch a database-access token and pass both tokens to the database. Find whether ADB's managed
ORDS can be configured to do this (the settings may need a customer-managed ORDS, which is out
of scope). Done when a REST handler run with a user's token sees that user and their data roles
in the session.

**S6. Deep Data Security.** The point of the spike. A table `SPIKE_OAUTH2.EMPLOYEES` with
rows for several test users, and data grants (Deep Data Security guide, "Create Data Grants"):

```sql
CREATE DATA GRANT spike_oauth2.employees_own_record
  AS SELECT (ALL COLUMNS EXCEPT salary)
  ON spike_oauth2.employees
  WHERE email = ORA_END_USER_CONTEXT.username
  TO employee_role;

CREATE DATA GRANT spike_oauth2.employees_team
  AS SELECT, UPDATE (salary)
  ON spike_oauth2.employees
  WHERE manager_email = ORA_END_USER_CONTEXT.username
  TO manager_role;

SET USE DATA GRANTS ONLY ON spike_oauth2.employees ENABLED;
```

Done when one ORDS `GET` handler, called with each test user's token, returns only the rows
and columns that user's data roles allow (an EMPLOYEE sees only their own row with `salary`
null; a MANAGER also sees their team with salary), an `UPDATE` outside the grant changes
nothing, and `V$END_USER_DATA_ROLE` in the handler shows the roles expected. The handler has
no `WHERE` clause of its own: the filtering must come from the database. If S5 fails, S6 is
run from the S4 direct client instead, which proves DDS on ADB without ORDS.

The guide's "Changes in This Release" page places DDS in Oracle AI Database 23.26.4 and does
not mention Autonomous. S0 also checks that `CREATE DATA GRANT` exists on roadkitdb.

**Negative cases (run at S4 and S5, whichever is reached).** Each must be refused:
wrong `iss`, wrong `aud`, expired `exp`, unknown `kid`, bad signature, `roles` nested under
`realm_access`, a role the application identity was not granted (the guide says that is
silently ignored, not refused: record which).

## 5. Where it runs and how it is undone

- roadkitdb, the dev database. Its own schema `SPIKE_OAUTH2`; nothing in `ROAD_KIT_DEV`.
- `IDENTITY_PROVIDER_TYPE` and `IDENTITY_PROVIDER_CONFIG` are database-wide. Every dev schema
  on roadkitdb shares them. Before S2, record their current values; the undo is to set them
  back (`ALTER SYSTEM RESET` or the recorded values). Check first that no repo relies on them.
- Teardown: drop the data grants, the data roles, application identity, `SPIKE_DB_ROLE`, the ORDS module and
  the `SPIKE_OAUTH2` schema, then reset the two parameters.
- All database work goes through `bin/run-sql.sh` with an INTENT block, per `AGENTS.md`.

## 6. Output

- The answer to the real question: can DDS be used on ADB, through ORDS or only from a
  direct client, and what it needed.
- Findings in this file's section 7, with the exact statements, errors and versions.
- An atlas finding (F-) in `../road-atlas` with the answer, because it decides whether the
  estate can move user identity into the database through ORDS on ADB.
- The spike's database objects dropped and its branch merged or deleted when it closes, as with
  the instant-search spike.

## 7. Findings

### S0, 18 December 2026: read-only probe of roadkitdb (pass)

Run as `ADMIN` through `bin/run-sql.sh --query --env admin`, scripts `spike/oauth2/s0_probe.sql`
and `s0_probe_2.sql`. Nothing was changed.

- Database: Oracle AI Database 26ai EE 23.26.4.1.0. The DDS guide ties the OAuth 2.0 provider
  to 23.26.4, so roadkitdb is on a release that has it. (data-engines recorded 23.26.3.3.0 on
  the now-deleted sjgadbforprototyping; its DDS tests never ran.)
- ORDS: 26.3.2.r3291616 (`ords.installed_version`).
- `identity_provider_type` is `NONE`. Its valid values are `NONE`, `OCI_IAM`, `AZURE_AD` and
  `OAUTH2`, so ADB's dictionary offers `OAUTH2`.
- All three parameters are system- and PDB-modifiable (`IMMEDIATE`, `ISPDB_MODIFIABLE TRUE`):
  `identity_provider_type`, `identity_provider_config` (empty) and
  `identity_provider_oauth_config` (empty). The third is not in the guide.
- Every DDS privilege exists, and `ADMIN` holds all 19 in session, among them `CREATE DATA ROLE`,
  `CREATE DATA GRANT`, `CREATE APPLICATION IDENTITY`, `CREATE END USER SECURITY CONTEXT` and
  `SET USE DATA GRANTS ONLY`.
- DDS views are present: `DBA_DATA_ROLES`, `DBA_DATA_GRANTS`, `DBA_APPLICATION_IDENTITIES`,
  `DBA_END_USER_SECURITY_CONTEXTS`, `V$END_USER_DATA_ROLE` and others.
- `DBMS_CLOUD_ADMIN.ENABLE_EXTERNAL_AUTHENTICATION(type, force, params)` exists; whether it
  accepts `OAUTH2` is for S2.

None of this shows the feature works: ADB can still refuse the `ALTER SYSTEM` through its
lockdown profile, which a dictionary read cannot see. S2 tests that. Nothing so far contradicts
the claim that the docs are out of date. Because `identity_provider_type` is `NONE`, no repo on
roadkitdb uses an identity provider today, so setting it in S2 disturbs nothing.

### S1, 18 December 2026: the spike issuer (pass)

Built by `spike/oauth2/s1_*.sql` and `s1_load_secrets.sh`; run detail in `spike/oauth2/HANDOFF.md`.
Undo with `spike/oauth2/s1_drop.sql` (not yet run).

- `SPIKE_OAUTH2` is a schema-only account (no authentication). ADMIN built its objects with
  schema-qualified DDL and its ORDS module through `ORDS_ADMIN` with `p_schema`, which ORDS
  26.3.2 supports for `enable_schema` and `define_module`, `define_template` and `define_handler`.
  No password and no saved connection were needed.
- Issuer `https://GEB0D0F36A9A4B0-ROADKITDB.adb.uk-cardiff-1.oraclecloudapps.com/ords/spike_oauth2/idp`;
  kid `spike-oauth2-cda122aa6276`. `certs`, `token` (client credentials) and `login` work; a wrong
  secret or client id gives 401. Tokens match section 3 and every signature verifies with openssl
  against the published key.
- Test users: alice@spike.test and bob@spike.test (`EMPLOYEE`), carol@spike.test (`MANAGER`).
- Negative-case knobs are in the package only (`p_iss`, `p_aud`, `p_exp_offset_seconds`, `p_kid`,
  `p_nest_roles`, `p_corrupt_signature`, `p_roles`).
- The database fetches its own JWKS over HTTPS with `utl_http` once ADMIN has one ACE: host
  `geb0d0f36a9a4b0-roadkitdb.adb.uk-cardiff-1.oraclecloudapps.com`, port 443, privilege `http`.
  No wallet was needed. Unknown: which principal the database uses when it fetches `jwks_uri`
  itself. If S2 fails on the fetch, that principal needs the same ACE.
- The client secret is kept outside the repo; the database holds only its SHA-256 hash.

### S2, 18 December 2026: ADB refuses the OAuth 2.0 provider (fail)

Scripts `spike/oauth2/s2_*.sql`; run detail in `spike/oauth2/HANDOFF.md`. Logs (not committed)
in the worktree's `logs/admin/runs/`, runs `20261218_005907`, `_005922` and `_005943`.

- `ALTER SYSTEM SET IDENTITY_PROVIDER_TYPE = OAUTH2 SCOPE=BOTH;` as ADMIN:
  `ORA-01031: insufficient privileges`. The same without `SCOPE`: the same error. The parameter is
  blocked for ADMIN although `v$parameter` reports it system-modifiable and lists `OAUTH2` as a
  valid value; this is consistent with ADB's lockdown profile.
- `DBMS_CLOUD_ADMIN.ENABLE_EXTERNAL_AUTHENTICATION(type => 'OAUTH2', force => true, params => ...)`:
  `ORA-20004: Invalid external authentication type`, raised at
  `C##CLOUD$SERVICE.DBMS_CLOUD$PDBCS_261124_0` line 2704, before the params are read.
- `IDENTITY_PROVIDER_CONFIG` was not tried, since the type was refused.
- Nothing changed: all three parameters are still at default and unset in the spfile.
  `s2_reset.sql` is written but not needed.

So on roadkitdb (ADB, 23.26.4.1.0, DBMS_CLOUD build 261124) the documentation is right: the
configurable OAuth 2.0 provider is not available to the customer. S3 to S5 depend on it and
cannot run. S6 (DDS itself) does not depend on it, and can still be tested with local DDS end
users.
