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
