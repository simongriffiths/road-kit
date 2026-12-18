# Spike OAuth 2.0, stage S1: issuer (handoff)

Date: 18 December 2026. Database: roadkitdb (env `admin`, ADMIN). Worktree branch
`roadkit-OATH2-on-ADB`. Nothing committed; the controlling session commits.

Result: S1 passes. Every done-criterion below was met.

## Files created (all in `spike/oauth2/`)

| File | What it does |
|---|---|
| `s1_probe.sql` | Read-only pre-check: ORDS_ADMIN subprograms, existing user, host ACEs. |
| `s1_setup.sql` | `CREATE USER spike_oauth2 NO AUTHENTICATION`, quota 50M on DATA, `CREATE SESSION`, `EXECUTE ON SYS.DBMS_CRYPTO`, tables `IDP_CONFIG` and `IDP_USERS`, config row (no key), three seed users. |
| `s1_load_secrets.sh` | Generates the RSA 2048 key (openssl `-traditional`, as `bin/ensure-auth-key.sh`) and a 32-byte client secret, and stores the key, n, e, kid and the secret's SHA-256 hex digest in `IDP_CONFIG`. SQL goes on stdin to `bin/run-sql.sh --query`, so nothing holding the key is logged or written to disk. The plaintext secret goes only to the file given as argument (mode 600; the script refuses a path inside the repo). |
| `s1_package.sql` | Package `SPIKE_OAUTH2.SPIKE_IDP` (spec and body). |
| `s1_ords.sql` | `ORDS_ADMIN.ENABLE_SCHEMA` for SPIKE_OAUTH2 (mapping `spike_oauth2`) and module `spike_oauth2.idp` at `/idp/` with `certs` GET, `token` POST, `login` POST. No ORDS privilege. |
| `s1_ace.sql` | Host ACE for ADMIN on roadkitdb's ORDS host. |
| `s1_fetch_jwks.sql` | Read-only check: ADMIN fetches the JWKS with `utl_http`. |
| `s1_drop.sql` | Teardown. Written, not run. |

## Package SPIKE_OAUTH2.SPIKE_IDP

- `jwks return clob`.
- `verify_client_secret(p_secret) return boolean`: SHA-256 hex compared with `IDP_CONFIG.CLIENT_SECRET_HASH`.
- `mint_user_token(p_username, p_iss, p_aud, p_exp_offset_seconds default 900, p_kid, p_nest_roles default false, p_corrupt_signature default false, p_roles)`.
  `p_aud` replaces the single value in the `aud` array. `p_kid` changes the header only; the
  token is still signed with the real key. A zero or negative offset gives an expired token, with
  `iat` moved back so that `exp` is never earlier than `iat`. `p_roles` (a JSON array) replaces
  the user's stored roles; I added it for the "role not granted to the application identity" case.
- `mint_db_token(p_iss, p_aud, p_exp_offset_seconds, p_kid, p_corrupt_signature)`. This one has no role knobs.
- `certs_endpoint`, `token_endpoint(p_body)` and `login_endpoint(p_body)` are the ORDS handlers. Each one writes
  its own status and JSON body through OWA and catches every exception (500 `server_error` with
  the ORA code only). `token` accepts a form-encoded or a JSON body. Both were tested.
  The knobs cannot be reached over HTTP.

Issuer, exactly: `https://GEB0D0F36A9A4B0-ROADKITDB.adb.uk-cardiff-1.oraclecloudapps.com/ords/spike_oauth2/idp`
kid: `spike-oauth2-cda122aa6276`. Seed subs (from SYS_GUID, UUID-shaped):
alice `62deb887-6c99-1e3c-e063-ce59000a868e`, bob `...6c9a...`, carol `...6c9b...`.
Client secret for curl: `/private/tmp/claude-501/s/489612645434/scratchpad/spike_client_secret`.

## Runs

| Time (local) | Mode | Script | Result | Log |
|---|---|---|---|---|
| 00:36 | query | `s1_probe.sql` (`--allow-errors`) | ran; one probe query had a wrong column name | none (query mode) |
| 00:36 | query | ORDS_ADMIN argument probe (scratchpad) | SUCCESS | none |
| 00:37:59 | script | `s1_setup.sql` | SUCCESS | `logs/admin/runs/20261218_003759_s1_setup_7064.log` |
| 00:38:48 | query | `s1_load_secrets.sh` | SUCCESS (`KEYS_STORED`) | none, by design |
| 00:39:55 | script | `s1_package.sql` | SUCCESS, spec and body VALID | `logs/admin/runs/20261218_003955_s1_package_26771.log` |
| 00:40 | query | mint and JWKS check | SUCCESS | none |
| 00:40:28 | script | `s1_ords.sql` | FAILURE in the final verification SELECT only (`ORA-00904 M.PARSING_SCHEMA`); the ORDS calls before it had committed | `logs/admin/runs/20261218_004028_s1_ords_27536.log` |
| 00:40:45 | script | `s1_ords.sql` (query fixed, rerun; idempotent) | SUCCESS | `logs/admin/runs/20261218_004045_s1_ords_27937.log` |
| 00:41 | query | negative-knob mint check | SUCCESS | none |
| 00:41 | query | `s1_fetch_jwks.sql` before the ACE | ORA-24247 (expected baseline) | none |
| 00:41:52 | script | `s1_ace.sql` | SUCCESS | `logs/admin/runs/20261218_004152_s1_ace_31343.log` |
| 00:42 | query | `s1_fetch_jwks.sql` | SUCCESS, HTTP 200 | none |
| 00:42 | query | invalid objects, grants, proxy check | SUCCESS | none |

Logs are under the worktree: `/Users/simon/Projects/roadkit-OATH2-on-ADB/logs/admin/runs/`.
The history search (`bin/db-history-similar.sh`, run in road-kit, since the worktree has no
`.codex` index) found no earlier work on ORDS_ADMIN for another schema, on utl_http or on ACEs.

## Done-criteria

1. **JWKS.** `curl .../idp/certs` returns HTTP 200 `application/json;charset=utf-8` with one
   key: `kty RSA`, `use sig`, `alg RS256`, `kid spike-oauth2-cda122aa6276`, `e AQAB`.
2. **Tokens.** `token` (form and JSON bodies) and `login` (alice, bob, carol) return 200
   `{access_token, token_type: "Bearer", expires_in: 900}`. Header `{"alg":"RS256","typ":"JWT","kid":"spike-oauth2-cda122aa6276"}`.
   End-user token (alice):
   `{"iss":"<issuer>","aud":["ords_client"],"sub":"62deb887-6c99-1e3c-e063-ce59000a868e","preferred_username":"alice@spike.test","roles":["EMPLOYEE"],"azp":"ords_client","iat":1797554455,"exp":1797555355,"jti":"8c885313-..."}`
   Database token:
   `{"iss":"<issuer>","aud":"db_app","sub":"service-account-ords_client","client_id":"ords_client","iat":1797554455,"exp":1797555355,"jti":"71eb8397-..."}`
   carol carries `["MANAGER"]`, bob `["EMPLOYEE"]`. These match section 3 of the plan.
3. **Signatures.** All five HTTP tokens report `Verified OK` from `openssl dgst -sha256 -verify` against
   an RSA public key rebuilt from the JWKS `n`/`e` (script
   `/private/tmp/claude-501/s/489612645434/scratchpad/tools/verify_jwt.py`). Package knobs were checked the same
   way: `p_corrupt_signature` fails verification, `p_nest_roles` gives `realm_access.roles` with no
   top-level `roles`, `-60` gives exp in the past, and `p_kid`/`p_iss`/`p_aud` change only those fields.
4. **Refusals.** A bad secret on `token` gives 401 `invalid_client`, and so does a wrong
   `client_id`. A bad secret on `login` gives 401 `invalid_client`. An unknown user gives 401
   `invalid_grant`. A wrong `grant_type` gives 400 `unsupported_grant_type`, and a body that is
   not JSON gives 400 `invalid_request`.
5. **The database fetches its own JWKS.** As ADMIN, `utl_http.begin_request` on `.../idp/certs` returned
   HTTP 200 and the JWKS (1 key, the same kid). Before the ACE it failed with ORA-29273 / ORA-24247.
6. **No invalid objects.** SPIKE_OAUTH2 has 0 invalid objects (2 tables, package spec and body, indexes, LOB).

## Network detail for S2

- ACE: `DBMS_NETWORK_ACL_ADMIN.APPEND_HOST_ACE`, host
  `geb0d0f36a9a4b0-roadkitdb.adb.uk-cardiff-1.oraclecloudapps.com`, ports 443 to 443, privilege
  `http`, principal `ADMIN` (`xs_acl.ptype_db`). The ACE did not need `resolve` or `connect`.
- No wallet. ADB's `utl_http` trusted the ORDS host's certificate without `utl_http.set_wallet`.
- The host already had an ACE for `LF_PUR` (http, 443). It was left alone.
- Open for S2: the ACE covers ADMIN's PL/SQL calls. Which principal the database uses
  internally when it fetches `jwks_uri` for `IDENTITY_PROVIDER_TYPE=OAUTH2` is not known. If S2
  shows a JWKS fetch failure, try an ACE for that principal (possibly SYS or a C## internal user)
  on the same host.

## Errors hit

- `s1_load_secrets.sh`, first try: "unexpected EOF while looking for matching `)`". macOS
  bash 3.2 misparses a heredoc inside `$( )`. Fixed by building the SQL in a function and piping it
  into run-sql. The script failed before anything was generated or sent.
- `s1_ords.sql`: the verification query used `DBA_ORDS_MODULES.PARSING_SCHEMA`, which does not
  exist (the view has `SCHEMA_ID`). Fixed the query and reran the script.
- `s1_fetch_jwks.sql`: `json_value('$.keys.size()')` returned null in PL/SQL, so the count now uses
  `json_object_t ... get_size`. This is cosmetic.
- ADMIN can define another schema's ORDS objects. In ORDS 26.3.2, `ORDS_ADMIN` has `P_SCHEMA` on
  ENABLE_SCHEMA, DEFINE_MODULE/TEMPLATE/HANDLER/PARAMETER, DELETE_MODULE, DROP_REST_FOR_SCHEMA and
  others. `ENABLE_SCHEMA` created the proxy grant `ORDS_PUBLIC_USER -> SPIKE_OAUTH2` itself.
  ORDS reaches the no-authentication account by that proxy, so no password was needed.

## Undo

1. Run `bin/run-sql.sh --env admin --script spike/oauth2/s1_drop.sql`. It deletes the ORDS module,
   drops REST for the schema, drops `SPIKE_OAUTH2` with CASCADE (key, digest, users, package) and
   removes ADMIN's ACE on the host. LF_PUR's ACE stays. Run it after any later-stage teardown.
2. Delete `/private/tmp/claude-501/s/489612645434/scratchpad/spike_client_secret`.
No other database state was changed. There was no ALTER SYSTEM, no `identity_provider_*`
change and no data role.

---

# Spike OAuth 2.0, stage S2: database accepts the provider (handoff)

Date: 18 December 2026. Database: roadkitdb (env `admin`, ADMIN), Oracle AI Database 26ai
23.26.4.1.0. Worktree branch `roadkit-OATH2-on-ADB`. Nothing committed.

Result: **S2 fails. ADB refuses the provider by both routes.** No database state changed.

## Before values (`s2_before.sql`, 00:58:52)

| Parameter | VALUE | ISDEFAULT | ISMODIFIED | In spfile (`v$spparameter.isspecified`) |
|---|---|---|---|---|
| `identity_provider_config` | null | TRUE | FALSE | FALSE |
| `identity_provider_oauth_config` | null | TRUE | FALSE | FALSE |
| `identity_provider_type` | `NONE` | TRUE | FALSE | FALSE |

`v$parameter_valid_values` for `identity_provider_type`: `NONE` (default), `OCI_IAM`, `AZURE_AD`,
`OAUTH2`. No valid-values rows for the two config parameters.

## Runs

| Time (local) | Mode | Script | Result | Log |
|---|---|---|---|---|
| 00:58:52 | query | `s2_before.sql` | SUCCESS | none (query mode) |
| 00:59:07 | script | `s2_set_type.sql` | FAILURE, ORA-01031 | `logs/admin/runs/20261218_005907_s2_set_type_61816.log` |
| 00:59:22 | script | `s2_set_type_noscope.sql` | FAILURE, ORA-01031 | `logs/admin/runs/20261218_005922_s2_set_type_noscope_62140.log` |
| n/a | not run | `s2_set_config.sql` | not written: step 3 was refused | none |
| 00:59 | query | `all_arguments` for `ENABLE_EXTERNAL_AUTHENTICATION` | SUCCESS: `TYPE varchar2`, `FORCE boolean` (defaulted), `PARAMS clob` (defaulted) | none |
| 00:59:43 | script | `s2_enable_ext_auth.sql` | FAILURE, ORA-20004 | `logs/admin/runs/20261218_005943_s2_enable_ext_auth_62827.log` |
| 00:59:58 | query | `s2_before.sql` (final read) | SUCCESS, same as before | none |
| n/a | not run | `s2_reset.sql` | written, not run; nothing to reset | none |

## Statements and errors

1. `ALTER SYSTEM SET IDENTITY_PROVIDER_TYPE = OAUTH2 SCOPE=BOTH;`
   ```
   ORA-01031: insufficient privileges
   ```
2. `ALTER SYSTEM SET IDENTITY_PROVIDER_TYPE = OAUTH2;` (no SCOPE, the one permitted retry)
   ```
   ORA-01031: insufficient privileges
   ```
   Dropping SCOPE changes nothing, so the refusal is on the parameter, not on writing the spfile.
   ORA-01031 rather than ORA-02097 is the usual sign of ADB's PDB lockdown profile blocking an
   `ALTER SYSTEM` for that parameter. `v$parameter` still says `ISSYS_MODIFIABLE IMMEDIATE`;
   the dictionary does not show lockdown, as S0 warned.
3. `ALTER SYSTEM SET IDENTITY_PROVIDER_CONFIG`: not attempted. The brief made it conditional on
   step 1 succeeding. Whether the config parameter is locked separately is unknown.
4. `DBMS_CLOUD_ADMIN.ENABLE_EXTERNAL_AUTHENTICATION(type => 'OAUTH2', force => true, params => <clob>)`,
   with the plan's section 3 JSON (issuer
   `https://GEB0D0F36A9A4B0-ROADKITDB.adb.uk-cardiff-1.oraclecloudapps.com/ords/spike_oauth2/idp`,
   `jwks_uri` = issuer || `/certs`, audience `db_app`, `preferred_username`, `sub`, `client_id`, `roles`):
   ```
   ORA-20004: Invalid external authentication type
   ORA-06512: at "C##CLOUD$SERVICE.DBMS_CLOUD$PDBCS_261124_0", line 2704
   ORA-06512: at "C##CLOUD$SERVICE.DBMS_CLOUD_ADMIN", line 5076
   ORA-06512: at line 16
   ```
   The procedure rejects the type value before it reads the params, so the JSON shape was never
   tested. The brief's second try (keys wrapped as the error suggests) did not apply because the
   error says nothing about the JSON, and it was not run. The DBMS_CLOUD build on roadkitdb is
   `PDBCS_261124_0`.

No JWKS fetch happened: nothing was accepted, so the ACE question from S1 (which principal fetches
`jwks_uri`) is still open and now moot unless the refusal is lifted.

`identity_provider_oauth_config` was not touched.

## Final values (00:59:58)

Identical to the before values: `identity_provider_type` `NONE`, both config parameters null, all
`ISDEFAULT TRUE`, `ISMODIFIED FALSE`, none in the spfile.

## Files (all in `spike/oauth2/`)

| File | What it does |
|---|---|
| `s2_before.sql` | Read-only: `v$parameter`, `v$spparameter`, `v$parameter_valid_values` for `identity%`. Used for the before and final reads. |
| `s2_set_type.sql` | `ALTER SYSTEM SET IDENTITY_PROVIDER_TYPE = OAUTH2 SCOPE=BOTH`, then read. |
| `s2_set_type_noscope.sql` | The same without SCOPE. |
| `s2_enable_ext_auth.sql` | `DBMS_CLOUD_ADMIN.ENABLE_EXTERNAL_AUTHENTICATION` with type `OAUTH2` and the section 3 JSON. |
| `s2_reset.sql` | Undo: `ALTER SYSTEM RESET` of type and config, `SCOPE=BOTH`. RESET was chosen over SET because the parameters were at default and not in the spfile. It does not call `DISABLE_EXTERNAL_AUTHENTICATION`, because nothing was enabled. Written, not run. |

## History search

`bin/db-history-similar.sh` (run in road-kit) for "identity_provider alter system",
"ENABLE_EXTERNAL_AUTHENTICATION" and "ORA-01031 alter system" found no earlier work on these. The one
ORA-01031 hit (20260818, dev, road-cal scratch `t1.sql`) was not related.

## Undo

Nothing to undo: no parameter changed and no external authentication was enabled. `s2_reset.sql`
is there in case a later attempt succeeds. S1's objects (schema, ORDS module, ACE) are untouched;
their undo is still `s1_drop.sql`.

## What this means for the spike

By the plan's gate rule, S2's failure ends the spike unless the error points to something on our
side. ORA-01031 for ADMIN, ADB's highest customer principal, and ORA-20004 from Oracle's own
`DBMS_CLOUD_ADMIN` are both on the service side. The documented route on roadkitdb for
`OAUTH2` is closed today, even though the dictionary lists the value. S3 to S6 cannot run on
ADB as it is. Open questions for the controlling session: whether to raise this with Oracle
(an SR or a check of the ADB docs for an `OAUTH2` type under another name), or to test DDS
on a non-autonomous 23.26.4 database instead.
