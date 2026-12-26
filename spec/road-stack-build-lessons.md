# ROAD Stack Build Lessons

This document lists technical problems met while building applications with React, ORDS, PL/SQL and
Oracle Autonomous Database. Each entry says what fails, why where that is known, and what to do.

The database entries were tested on Oracle AI Database 26ai (23.26.3.2.0) unless the entry says
otherwise. They are findings from real builds and are not Oracle documentation. Later releases may
behave differently, so test an entry on your own version before you design around it.

## Contents

1. [JavaScript in the database (MLE)](#1-javascript-in-the-database-mle)
2. [SQL/JSON](#2-sqljson)
3. [PL/SQL](#3-plsql)
4. [Parallel DML deadlocks](#4-parallel-dml-deadlocks)
5. [Session context and application contexts](#5-session-context-and-application-contexts)
6. [Row-level security (VPD)](#6-row-level-security-vpd)
7. [ORDS](#7-ords)
8. [JWT validation, signing keys and credentials](#8-jwt-validation-signing-keys-and-credentials)
9. [ONNX models and `DBMS_VECTOR`](#9-onnx-models-and-dbms_vector)
10. [MCP tool servers on Autonomous Database](#10-mcp-tool-servers-on-autonomous-database)
11. [SQLcl, `run-sql.sh` and shell scripts](#11-sqlcl-run-sqlsh-and-shell-scripts)
12. [npm, TypeScript and Vite](#12-npm-typescript-and-vite)
13. [React and browser clients](#13-react-and-browser-clients)
14. [Testing](#14-testing)

---

## 1. JavaScript in the database (MLE)

### Call specs cannot declare default values (`PLS-00255`)

Neither the package spec's declaration nor the body's `AS MLE MODULE ... SIGNATURE ...`
implementation can use `DEFAULT`, although an ordinary PL/SQL function or procedure in the same
package can. Every caller must pass all arguments, with `NULL` for those that do not apply. We did
not find this in Oracle's MLE JavaScript guide; the compile error showed it.

### A plain array or object returns correctly as native `JSON`

A JavaScript function can return a plain array or object, without `JSON.stringify()`, when the call
spec's return type is the native `JSON` type. `BLOB` and `CLOB` returns do need explicit
serialisation in the JavaScript. Check the declared return type before adding `JSON.stringify()`.

### rrule.js's `tzid` option can give wrong times across a clock change

The library adjusts each occurrence by comparing it formatted in the JavaScript engine's default
timezone with the same occurrence formatted in the target `tzid`, and applying the difference
(traced through `iter/index.js`, `rezoneIfNeeded`, `dateutil.js` and `dateInTimeZone`). If the two
timezones are the same, the difference is zero and no adjustment is made. There is no error, and the
unadjusted value is labelled as correct. MLE's default timezone was `Europe/London` on the instance
tested, which was also the application's target timezone.

Setting `tzid` on `RRuleSet` instead of `RRule` has no effect on `RRULE` expansion. It adjusts only
explicit `RDATE` and `EXDATE` entries.

**Fix:** do not pass `tzid` to rrule. Use rrule for calendar-field arithmetic only, then find each
occurrence's UTC instant with a library that handles IANA timezones, such as luxon, applied to the
UTC-labelled fields. Keep a test that checks that the local time stays the same across a clock change,
because a new rrule version or a differently configured host could bring the fault back.

## 2. SQL/JSON

### Do not assign JSON functions directly to a PL/SQL variable

`JSON_OBJECT`, `JSON_ARRAY`, `JSON_MERGEPATCH`, `JSON_VALUE` and `JSON_QUERY` should always go through
`SELECT ... INTO l_var FROM DUAL`. Used as bare PL/SQL expressions, they fail in different ways:

| Expression | Result |
|---|---|
| `l_var := JSON_OBJECT(...)` | `PLS-00382: expression is of wrong type` |
| `RETURN JSON_OBJECT(... RETURNING CLOB)`, or the same with `:=` | `PLS-00684: invalid data type for the JSON return value` |
| `l_var := JSON_MERGEPATCH(...)` | `PLS-00201: identifier 'JSON_MERGEPATCH' must be declared`. It is available only in SQL |
| `JSON_VALUE` with `RETURNING`, or with the `.size()` item method | Empty or `NULL`, with no error |

`JSON(text)`, the constructor that parses a string, works as a bare expression.

In an ORDS handler this mistake is not reported at deploy time. See
[A clean deploy does not prove that a handler works](#a-clean-deploy-does-not-prove-that-a-handler-works).

### A `JSON_VALUE` path must be a literal

A path built by concatenation at run time fails with `ORA-40597: JSON path expression syntax error`.
To index a JSON array with a variable (`$[0]`, `$[1]`, and so on), use `EXECUTE IMMEDIATE` to build
SQL text with a literal path for each call.

### Use a SQL boolean for a JSON boolean

`FORMAT JSON` on `CASE WHEN ... THEN 'true' ELSE 'false' END` fails with `ORA-00932: expression is of
data type CHAR, which is incompatible with expected data type CLOB`. Write
`CASE WHEN <cond> THEN TRUE ELSE FALSE END` without `FORMAT JSON`. `JSON_OBJECT` and `JSON_ARRAYAGG`
serialise a native SQL boolean as a JSON boolean. Oracle 23ai and later have a SQL `BOOLEAN` type that
can be used in `CASE`.

### `COALESCE` needs both JSON branches to have the same type

`COALESCE(JSON_ARRAYAGG(... RETURNING CLOB), JSON_ARRAY())` fails, because one branch is a CLOB and the
other is native JSON. Use `JSON_ARRAY(RETURNING CLOB)`. The `RETURNING` clause goes inside the brackets
even when there are no arguments: `JSON_ARRAY() RETURNING CLOB` is a syntax error (`ORA-00907`).

### `MEMBER OF` a local collection does not compile in embedded SQL

`WHERE <col> MEMBER OF <variable>`, with a `SYS.ODCINUMBERLIST` variable, fails with `ORA-00932:
expression is of data type ODCINUMBERLIST, which is incompatible with expected data type NESTED
TABLE`. Use `WHERE <col> IN (SELECT column_value FROM TABLE(<variable>))`.

### A JSON `null` is not a SQL `NULL`

`JSON_OBJECT('key' VALUE l_var NULL ON NULL)` with a NULL `l_var` stores a JSON scalar `null` at that
key. Reading it back with `JSON_QUERY(doc, '$.key' RETURNING JSON)` gives a value for which `IS NULL`
is false and `IS JSON SCALAR` is true. This has three effects:

- `IF p_val IS NULL THEN RETURN; END IF;` does not return.
- `JSON_EXISTS(p_val, '$[*]')` is true. In lenient mode, `$[*]` appears to match a single scalar.
- `JSON_TABLE(p_val, '$[*]' COLUMNS(...))` gives one row with every column NULL. The usual symptom is a
  not-null constraint error several statements later.

**Fix:** test for `p_val IS NULL OR p_val IS JSON SCALAR`. `IS JSON SCALAR`, `ARRAY` and `OBJECT` are SQL
conditions and are not valid in a PL/SQL `IF`, so use
`SELECT CASE WHEN ... THEN 'Y' ELSE 'N' END INTO l_flag FROM DUAL`.

### `JSON_ARRAY_T.PUT(pos, value)` inserts

It does not replace the element at that position. In a test, "replacing" index 1 of a two-element array
gave three elements: `[a, b, b-replaced]`. To change the most recent element while building an array,
keep its fields in local variables and append the object once it is complete.

### Convert `JSON_ARRAY_T` and `JSON_OBJECT_T` through text

`TREAT(x AS JSON)` fails with `PLS-00725: type 'JSON' must be a supertype or subtype of the TREAT
expression`. Use `JSON(x.to_clob)`.

### JSON object types cannot be used inside SQL (`ORA-40573`)

`insert ... values (l_obj.to_clob)` fails. Assign `l_obj.to_clob` to a CLOB variable first.

### Hold a nested JSON object in a variable before changing it (`PLS-00363`)

`json_object_t.get_object(...).put(...)` cannot be used as an assignment target. Put the nested object
in a variable and call `put` on that. The variable is a reference, so the parent changes too.

## 3. PL/SQL

### SQL cannot call a function declared only in the package body (`PLS-00231`)

This applies to any function called from inside a `SELECT`, including inside `JSON_ARRAYAGG`,
`JSON_OBJECT` or a `WHERE` clause. Either assign the result to a variable first, or declare the
function in the package spec with a comment saying that it is there only so that SQL can call it. Test
packages meet this often, because their helpers are usually private.

### SQL cannot refer to a package constant

`dbms_crypto.hash(x, dbms_crypto.hash_sh256)` inside a `VALUES` clause fails. Compute the value in PL/SQL
first.

### A comparison with NULL skips the check

`IF l_col != l_expected THEN raise_application_error(...)` does nothing when `l_col` is NULL, because
the comparison gives NULL. A check that a row belongs to a given parent lets through a row whose parent
column is NULL. Add `l_col IS NULL OR` when the column can be NULL.

### `PLS-00221` can mean a missing assignment

Calling a function as a statement, `pkg.some_function(args);`, fails with `PLS-00221: '<NAME>' is not a
procedure or is undefined`, even though the function is in the package spec. Assign the return value to
a variable, even if you do not use it.

### Qualify every reference to a parameter that shares a column's name

In `WHERE (col IS NULL OR col = fn.col)`, the unqualified `col IS NULL` refers to the table column. If
that column is `NOT NULL`, the first branch is always false, and leaving the filter out returns nothing.
There is no error. Write `fn.col IS NULL OR col = fn.col`, or give the parameter a different name. Test
an optional filter with both `NULL` and a real value.

### A variable's size is checked before your validation (`ORA-06502`)

`l_q varchar2(200) := p_q` raises at the declaration when the caller sends 201 characters, so an
intended 400 response becomes a 500. Declare the variable wide (4000) and check the length yourself.

### `COUNT` does not accept a CLOB (`ORA-22849`)

Use `COUNT(CASE WHEN clob_column IS NOT NULL THEN 1 END)`.

### Splitting lines with `REGEXP_SUBSTR` and `*` loses content

The idiom `REGEXP_SUBSTR(clob, '[^\n]*', 1, level)` with
`CONNECT BY LEVEL <= REGEXP_COUNT(clob, chr(10)) + 1` can match an empty string at every position. Empty
matches then appear between the real lines and push later lines out. The three-line input
`"## Agenda\n- Approve minutes\n- Budget overrun\n"` gave
`['## Agenda', '', '- Approve minutes', '']`. The second bullet was lost with no error.

**Fix:** walk through the CLOB with `DBMS_LOB.INSTR` and `DBMS_LOB.SUBSTR`, splitting at each `chr(10)`.
Do not use the idiom with a pattern that can match an empty string.

### A valid status does not prove that a package works

A package body with errors in its embedded SQL can still show `VALID` in `USER_OBJECTS` immediately
after `CREATE OR REPLACE`. It becomes `INVALID` when something makes Oracle resolve the body, such as
the first call (`ORA-06508: PL/SQL: could not find program unit being called`, or `ORA-04063: package
body ... has errors`).

**Fix:** after a deploy, run the package's tests or make one real call. To find the errors, call
`DBMS_DDL.ALTER_COMPILE(type, schema, name)` and read `USER_ERRORS`. road-kit's `bin/run-sql.sh`
compiles the schema after each script and fails the run if any object is invalid.

### A trigger that calls a package needs the package body first

A deploy that creates all triggers before all package bodies cannot include such a trigger in the
trigger step. Create it in its own step, after the package body.

## 4. Parallel DML deadlocks

### Small DML statements can deadlock with themselves (`ORA-12860`)

Oracle can choose to run an `INSERT ... SELECT` in parallel even for a few rows, for example
`INSERT ... SELECT ... FROM JSON_TABLE(...)`. The parallel processes can then deadlock with each other:
`ORA-12860: deadlock detected while waiting for a sibling row lock`, sometimes under `ORA-12801`. The
same happened with an `UPDATE` and a `DELETE` of a handful of rows. It was met independently in two
applications.

**Fix:** add a hint to DML that handles a small, bounded number of rows:

```sql
insert /*+ NO_PARALLEL(target_table) */ into target_table ...
update /*+ NO_PARALLEL(t) */ target_table t set ...
delete /*+ NO_PARALLEL(t) */ from target_table t where ...
```

### Check whether the statement is needed before adding the hint

Three test clean-ups deadlocked on an explicit delete of child rows. The foreign key already had
`ON DELETE CASCADE`, so deleting the parent rows removed them. The fix was to remove the statement.

## 5. Session context and application contexts

### `SYS_CONTEXT` returns NULL for an attribute that was never set

A permission check written as `return sys_context(ns, 'PERM$' || p_name) = 'Y';` returns NULL when the
caller does not have the permission. The caller of that function then does this:

```plsql
if not has_permission(p_permission) then
  raise_application_error(c_forbidden, ...);   -- NOT NULL is NULL, so this never runs
end if;
```

Every permission that the caller did not hold passed the check. Callers who did hold the permission got
the right answer, so tests of allowed requests all passed.

**Fix:** `nvl(sys_context(...), 'N') = 'Y'`, as in `road_ctx_pkg.has_permission`. Write the test for a
refused request first, and make the `assert_false` helper fail on NULL.

### `SYS_CONTEXT` returns at most 256 bytes unless you ask for more

There is no error or warning. Measured on Autonomous Database, a 1000-byte value set with
`DBMS_SESSION.SET_CONTEXT` reads back as 256 with `sys_context(ns, attr)` and as 1000 with
`sys_context(ns, attr, 4000)`. The longest value that can be set is 4000 bytes. Attribute names can be
up to 128 bytes, and 129 raises `ORA-28106`.

**Fix:** pass the length whenever a value can be longer than 256 bytes, and take it from the column
definition. A cut-off token issuer matches no user, which looks like an unknown user. For short items
such as permissions, use one attribute for each item instead of a delimited list.

### Application contexts belong to the whole database

`CREATE CONTEXT` makes a name that every schema shares. Two applications in one database cannot both own
`ROAD_CTX`. When application B runs `create or replace context road_ctx using road_ctx_pkg`, the name
points at B's package. Application A then gets `ORA-01031: insufficient privileges` from `DBMS_SESSION`
on every request, although nothing in A has changed. Deploying A again repairs A and breaks B. This was
confirmed on a shared database.

**Fix:** derive the name from the schema, as road-kit does in `deploy/create/65_contexts.sql` and
`road_ctx_pkg`:

```sql
substr('ROAD_CTX_' || sys_context('USERENV', 'CURRENT_SCHEMA'), 1, 30)
```

Two long schema names could be cut to the same 30 characters. The first `SET_CONTEXT` then fails with an
error, so the two applications do not share session state.

To find objects like this, deploy a second application to the same database at least once, and then run
the first application's tests again.

### Creating and dropping a context need separate privileges

These are `CREATE ANY CONTEXT` and `DROP ANY CONTEXT`. Neither has a form limited to one schema. Without
the second, a drop fails with `ORA-41726`, which reads like "not found".

## 6. Row-level security (VPD)

### A policy's subquery runs with the policy function owner's privileges (`ORA-28113`)

For a predicate such as `PROJECT_ID IN (SELECT ... FROM APP.MEMBERS ...)`, the owner of the policy
function needs `SELECT` on the table in the subquery. Without it, every query on the protected table
fails for sessions whose predicate has the subquery.

### The table owner cannot run DDL that reads every row (`ORA-28133`)

Once a table has a policy, its owner cannot add a column with a default, a `NOT NULL` column to a table
with rows, or a validated constraint. The owner can add a nullable column with no default. Run the other
changes as ADMIN, who has `EXEMPT ACCESS POLICY`, before the application deploy. Create the indexes of a
new table before applying its policy.

### `MERGE` can fail a policy's check option (`ORA-28115`)

This happened when the predicate had a subquery. The same `MERGE` worked for an administrator, whose
predicate had none, and failed for a member, although the row was in the member's scope. An `UPDATE`,
followed by an `INSERT` if nothing was updated, works for both. Test this kind of statement as a user who
is not an administrator.

### Test clean-up has to act as each owner

With a predicate of `OWNER_ID = <caller>`, no application session sees every row. Begin a request as each
test user in turn and delete that user's rows.

## 7. ORDS

### A clean deploy does not prove that a handler works

`ords.define_handler` stores its source as text. ORDS compiles it when a request arrives. A handler with
a compile error, such as a bare JSON assignment, deploys without an error and then answers every request
with `ORDS-25001` and HTTP 555 "UserDefinedResourceError". The handler's own `EXCEPTION WHEN OTHERS`
block never runs. Test each new handler with real HTTP calls.

### A module with no privilege is public

ORDS does not report a missing privilege. Two modules once shipped with a `privileges.create.sql` that
held only a `prompt` line. They returned real data to callers with no token and with an invalid one. The
application had a sign-in page and sent a token with every call, and every test signed in, so all of
them passed.

**Fix:** for each protected module, test that a request with no token and a request with the wrong scope
are both refused. Protecting a module takes two changes: the ORDS privilege, and the scope in the tokens
you issue. With only the first, every existing user gets a 401. With only the second, nothing changes.

### ORDS reserves the query parameter `q`

ORDS uses `?q=` for its own JSON filter syntax and refuses any other value with a 400 before the handler
runs. This applies to plain PL/SQL handlers, to handlers that declare `q` with `ords.define_parameter`,
and when `q` is the only parameter. We found no workaround. Give a search parameter another name, such
as `query` or `text`.

### Use `:id` in path templates

With a template written as `{id}/`, `GET /resource/123/` works, and `GET /resource/123/?foo=bar` returns
a 404 from ORDS without running the handler. This happened for every HTTP method, with or without
`ords.define_parameter`. With `:id/` the problem did not occur. The cause is not known.

### Set response headers with `ords.define_parameter`

`owa_util.status_line(..., p_close_header => FALSE)` followed by `htp.p('Header-Name: value')` and
`owa_util.http_header_close` fails with `ORDS-25001` and HTTP 555 in an ORDS PL/SQL handler. Use
`ords.define_parameter` with `p_source_type => 'HEADER'` and `p_access_method => 'OUT'`, and assign the
bind variable in the handler, for example `:location := '/events/' || l_id;`.

### The source type for path and query parameters is `'URI'`

`ords.define_parameter` refuses `'QUERY_STRING'` and `'QUERY'` with the check constraint
`ORDS_METADATA.REST_PARAMS_SOURCE_TYPE_CK`. `'HEADER'` and `'RESPONSE'` are accepted. To see what a module
has registered, query `USER_ORDS_PARAMETERS` by name. Searching `USER_VIEWS` or `ALL_TAB_COLUMNS` for
`'%ORDS%'` does not reliably list it.

### ORDS adds `X-Content-Type-Options: nosniff` to every response

A handler that also sends it gives the client the header twice.

### Send `Content-Type` only with a body

A `DELETE` with a JSON content type and no body returns ORDS's HTML error page.

## 8. JWT validation, signing keys and credentials

### ORDS fetches the JWKS URL but only compares the issuer

ORDS compares a token's `iss` and `aud` with the registered profile. It never opens the issuer as a URL,
so an issuer that does not exist works as long as both sides use the same value. It does fetch `jwk_url`
to get the public key. If that address returns a 404, every protected endpoint returns a plain
`401 Unauthorized`, the same as for an expired or forged token. When a 401 is unexpected, check first
that the JWKS URL answers.

### `create_jwt_profile` copies its values

`ords_security.create_jwt_profile` stores the values it is given. Changing the table row they came from
has no effect until the profile is registered again. Keep the settings and the registration in one
script.

### `DBMS_CRYPTO.SIGN` takes the RSA key as base64 text

With `KEY_TYPE_RSA`, pass the base64 text of a PKCS#1 DER key through `utl_i18n.string_to_raw`. Passing the
decoded DER bytes fails with `ORA-28817: PL/SQL function returned an error`. This was tested with a
throwaway key, and `openssl dgst -verify` accepted the signature made from the base64 form.

### Oracle cannot generate an RSA key pair

`DBMS_CRYPTO` signs, verifies, hashes and produces random bytes. Make the key outside the database, for
example with openssl.

### OpenSSL 3.x writes PKCS#8 unless told otherwise

Oracle needs PKCS#1. Pass `-traditional` to both `openssl genrsa` and `openssl rsa -outform DER`. With only
one of them you get PKCS#8, whose base64 starts `MIIEvAIBADANBgkqhkiG...` instead of
`MIIEpQIBAAKCAQEA...`.

### Change `kid` whenever the signing key changes

The JWT profile holds the issuer, audience and JWKS URL, so a new key does not need the profile to be
registered again. A new `kid` makes ORDS fetch the JWKS again. If the `kid` stays the same, ORDS may
validate against its stored copy of the old key.

### Deleting a password from source does not change it

If a password has been committed, removing the text and changing the password are two separate tasks. Git
history keeps the old value.

- Search the whole repository for the value. In one case it was in two files, and every document about the
  problem named only one.
- After changing the password, hash the old one with the new salt and check that it does not match the new
  hash.
- Use a tool that reads the new password at a prompt and computes the hash locally. A password sent to the
  database as a SQL literal stays in the shared pool.

## 9. ONNX models and `DBMS_VECTOR`

### Load a model straight from a URL

`DBMS_CLOUD.GET_OBJECT(credential_name => NULL, object_uri => <public URL>)` reads a public object into a
`BLOB` on the server. Pass that to
`DBMS_VECTOR.LOAD_ONNX_MODEL(model_name => ..., model_data => l_blob)`. This needs no bucket of your own,
no local download and no `DIRECTORY` object.

Uploading a model of about 90 MB through a generated SQL script of hex blocks failed in two applications
with `java.lang.OutOfMemoryError: Java heap space` in SQLcl.

### Check that a prebuilt model's link still works

A widely published Oracle Object Storage address for one embedding model returned `ObjectNotFound`. Make a
`HEAD` or `GET` request, and check for a 200 and a sensible `Content-Length`, before you rely on a link.

### Write a permanent script for loading the model

A trial that loads a model under a temporary name does not leave the model in place. The next use fails
with `ORA-40284: model does not exist`. The permanent script should drop and reload the model and check its
dimension. Check for the model in `USER_MINING_MODELS`; a setting that names it does not prove that it was
loaded.

### Extra privileges

A new schema needs these from an administrator, as each feature is first used:

| Privilege | Needed for |
|---|---|
| `CREATE MLE` | `mle create-module`, `CREATE MLE ENV` |
| `EXECUTE ON DBMS_CLOUD` | `GET_OBJECT` |
| `CREATE MINING MODEL` | `DBMS_VECTOR.LOAD_ONNX_MODEL` |

### `VECTOR_INFO` is text

`USER_MINING_MODEL_ATTRIBUTES.VECTOR_INFO` is `VARCHAR2(56)`, for example `"VECTOR(384,FLOAT32)"`. Get the
dimension with `REGEXP_SUBSTR(vector_info, '[0-9]+')`.

## 10. MCP tool servers on Autonomous Database

These entries come from a trial of the MCP server built into Autonomous Database Serverless
(`DBMS_CLOUD_AI_AGENT`).

### `USER_CLOUD_AI_AGENT_TOOLS` does not exist

Oracle's sample verification SQL uses this view. On 23.26.3.2.0, `all_views`, `dba_views` and `all_tables`
had nothing matching `%CLOUD_AI_AGENT%` except the package synonym. `DBMS_CLOUD_AI_AGENT.LIST_TOOLS(team_name)`
raises `ORA-20053: Team name must be provided` for tools registered without a team. To check a tool, call
`DBMS_CLOUD_AI_AGENT.GET_DEFINITION('TOOL', tool_name, NULL)`, which returns the `CREATE_TOOL` text and the
current `status`.

### The caller's identity is in `MCP_SERVER_ACCESS_CONTEXT$`

Oracle's documentation uses two other names, `MCP_SERVER_ACCESS_CONTEXT` and `MCP_SERVER_CONTEXT$`. Both
return NULL with no error. During an MCP call, `USERENV` does not identify the caller: `SESSION_USER` and
`AUTHENTICATED_IDENTITY` show the service account `C##CLOUD$SERVICE`, and `CURRENT_USER` shows the owner of
the function. A row-level policy must use `USER_IDENTITY` from `MCP_SERVER_ACCESS_CONTEXT$`. The result was
the same with a bearer token and with interactive OAuth.

### Every tool parameter is marked as required

`CREATE_TOOL` generates an `inputSchema` with `"required": true` for every parameter, even when the PL/SQL
function treats it as optional. The server enforces this:

- Leaving a parameter out fails with `ORA-20001: Required parameter '<NAME>' ... not provided in JSON input`.
- Sending a JSON `null` gives HTTP 500 with a Java stack trace in the body.
- Sending an empty string `""` works, and reaches PL/SQL as NULL.

Say in the tool's description that an empty string means "no value".

### Parameter names are returned in upper case

`tools/list` shows parameter names in upper case, whatever case was used in `CREATE_TOOL`. Clients build
their calls from `tools/list`, so this normally causes no problem.

## 11. SQLcl, `run-sql.sh` and shell scripts

### SQLcl's memory limit cannot be raised with `JAVA_TOOL_OPTIONS`

The launcher passes `-Xmx2G` on the command line, which overrides the environment. A very large generated
script, such as a hex upload of a file over 100 MB, can run out of memory. Avoid large generated scripts. If
you need one, do not repeat large literals, and use a few large statements instead of many small ones.

### SQLcl can skip a missing `@` file and carry on

A deploy that includes a generated file can finish without an error if that file was never generated. After
including a generated file, check that its effect is in the database, and call `raise_application_error` if
it is not.

### `bin/run-sql.sh` does not pass arguments to a script

It also sets `DEFINE OFF`, so neither `&1` nor `&name` substitution is available unless the script turns it
on. To give a script parameters, write a short shell script in `bin/` that takes the arguments, writes a
temporary `.sql` file with the values in place and passes that file to `bin/run-sql.sh`. The run is then
logged as usual. Check or escape the values before you put them into SQL.

`scratch/` is not committed. Keep anything reusable in `bin/`, `db/` or another tracked folder.

### macOS `mktemp` replaces only trailing `X` characters

`mktemp .../name.XXXXXX.sql` creates a file with exactly that name and exits with 0, so every run uses the
same file. Use `.../name.XXXXXX`, and rename the file afterwards if it needs an extension.

### macOS temporary folders have two paths

`mktemp -d` gives `/var/folders/...`, and a process sees the same folder as `/private/var/folders/...`. A rule
that names one does not match the other. Get the real path with `cd "$(mktemp -d)" && pwd -P`.

### A new saved connection does not inherit the wallet

A connection made with `connect -save <name> -savepwd user/pw@<tns_alias>` has no wallet location in
`connmgr show`. It then fails with `ORA-12263: Failed to access tnsnames.ora` unless `TNS_ADMIN` is set.
`connmgr clone -original <existing-connection> -username <new-user> <new-name>` does copy the wallet setting.
We did not find a way to save the password on a cloned connection from a script, so that step was done by
hand.

### Do not pass a secret on the command line

It is kept in shell history and shown in process lists. Ask for it at a prompt that does not show what is
typed, or read it from a pipe. With curl, send the Authorization header on standard input with `-H @-`.

### `fs.readFileSync(0)` can fail with `EAGAIN` in Node

This happens on a pipe whose writer has not finished. Read standard input as a stream, with
`process.stdin.on('data', ...)` and `.on('end', ...)`.

## 12. npm, TypeScript and Vite

### `npm audit` can report no problems while old files are still installed

`npm audit` reads npm's records. In one case `npm audit fix` updated `package-lock.json` and
`node_modules/.package-lock.json` but did not write the new packages. `npm ls` showed vite 8.2.1 and
`npm audit` found no vulnerabilities, while the files on disk were still vite 8.0.9. A later `npm install` did
not repair it, because the two records agreed with each other.

**Fix:** run `npm ci`, which deletes `node_modules` and installs from the lockfile. To check what is installed:

```bash
grep -m1 '"version"' node_modules/<pkg>/package.json
```

```bash
./node_modules/.bin/<tool> --version
```

Then build again and check that the output changed.

### Do not use `"latest"` in `package.json`

It gives the lockfile no version range to hold to. Use caret ranges.

### A compiled `vite.config.js` hides `vite.config.ts`

`tsc -b` on a project with `composite: true` and no `noEmit` writes `vite.config.js` beside `vite.config.ts`.
Vite loads the `.js` file first. Changes to the `.ts` file then have no effect until the next build writes
the `.js` file again, and there is no warning.

**Fix:** set `noEmit` in the tsconfig that includes `vite.config.ts`, as the `create-vite` template does, and
make sure that `vite.config.js` and `vite.config.d.ts` are neither present nor tracked. To see which file
Vite loaded, print `configFile` from `resolveConfig()`. Any tool that looks for `.js` before `.ts` can have
the same problem.

### Use a dev-server proxy instead of opening CORS

To run an app on `localhost` against a deployed API, add a `server.proxy` entry. The browser then talks only
to `localhost`, and the deployed API needs no change. Proxy only the API paths, and check that they do not
overlap the app's own `base` path. Keep the target host in a file that is not committed. Do not stop with an
error when it is missing, because test runners load the same configuration.

## 13. React and browser clients

### Register a token getter during render

With an external identity provider, the provider's SDK holds the token and gives it out through a hook. A
plain API module cannot call a hook, so a small component inside the provider registers a getter with the
API module. Registering it in `useEffect` is too late:

```tsx
function TokenBridge({ children }) {
  const { getToken } = useAuth();
  useEffect(() => { setTokenProvider(getToken); }, [getToken]);   // too late
  return <>{children}</>;
}
```

React runs the effects of child components before those of their parents. A child that fetches data when it
mounts sends its request with no `Authorization` header and gets a 401. If the client redirects on a 401, the
page reloads and the same thing happens again, without end.

**Fix:** call `setTokenProvider(getToken)` in the body of the component. Parents render before their children,
so the getter is ready. The call only assigns a module variable, so repeating it does no harm.

It also helps to limit how often a 401 can redirect. Keep that record in `sessionStorage`, because a module
variable is lost when the page reloads.

### Handle a 401 in one place

A route guard that checks only whether a token exists lets in a user whose token has expired or lacks a scope.
Every data call then fails, and the page shows errors instead of the sign-in page. Handle the 401 in the
shared request function: clear the token and go to the sign-in page. Exclude the sign-in request itself, so
that a wrong password shows its own message. Build the redirect address from the same setting as the router's
base path. road-kit does this in `hello_world/src/api/client.ts`.

### Read a UI library's source before relying on a callback

- A documented callback may never run in your configuration. In one calendar library, the range callback ran
  only from the library's own toolbar, which the app had turned off. Search the library for the places that
  call it.
- Similar functions in one library can return different shapes. Of four calendar views, two returned
  `{start, end}` and two returned an array of dates at midnight, which would lose the last day if used as a
  range.
- An unset locale can mean US English. With no `culture` setting, times appeared as "8:00 AM" in a 24-hour app.
- A style function can apply to a larger element than you expect. Look at the rendered page in every view.
- Turning on a view or option can run code that has never run before. List what becomes reachable, and test it
  as new code.

### Check a region with real data before hiding it

A calendar's all-day row was hidden because the API had no all-day flag. The library also put events of more
than one day there, so those events disappeared from two views. The elements were still in the page with the
right content and zero size. Before hiding a region, check `getBoundingClientRect()` and `textContent` on it
with real data.

### Keep a copied server rule the same as the server's

When a preview in the browser repeats a rule from the server, users may report the rule as a fault. Changing
only the preview makes it disagree with what is saved. Explain the rule where the user types, and write a test
that says why it must stay.

## 14. Testing

### A savepoint does not undo autonomous transactions

Rows written with `PRAGMA AUTONOMOUS_TRANSACTION`, such as audit or error rows, are committed at once. The
test that caused them must delete them.

### A clean-up commit also commits the other test rows

The `COMMIT` that makes that delete permanent also commits every other row that the test inserted in the same
transaction. Those rows then affect later runs, for example by making a query return four rows instead of two.
A test that commits must delete every row it created.

### `ORA-01086` after such a commit is expected

The commit removes the savepoint, so the test runner's `ROLLBACK TO SAVEPOINT` fails with `ORA-01086:
savepoint 'X' never established in this session or is invalid`. Handle that error in the runner and raise any
other.

### Read a setting from the running system when you test it

A test that builds the expected value from the same inputs as the deploy checks its own arithmetic. An early
test of the JWKS address built the URL from the host name and passed against a deliberately broken
configuration. Read the configured value from the database, and check that. Run the test once against a broken
configuration to see it fail.

### Break the code to check that a test can fail

In one date helper, removing a call that was meant to protect the end of a range left all 22 tests passing,
because the library already returned `23:59:59.999` for those cases. Change each line that a test is meant to
protect, and confirm that the test fails.

### Test a template from empty

An application that already has data cannot show a fault in the first deploy. Four columns were made optional
and tested in an application whose configuration row was already filled in. The first deploy of a new
application then failed with `ORA-01407`, because one column had been missed. Drop everything and rebuild from
an empty schema when you change something that a template ships.

### Playwright will not click an element that is `aria-disabled`

dnd-kit sets this attribute on a draggable that it has disabled. An item that can be opened but not dragged
needs its own button attributes instead of the drag attributes.

### Playwright mouse drags need the target on screen

Coordinates outside the viewport reach nothing. Scroll the item into view first, and drop it at its own height
inside the target.
