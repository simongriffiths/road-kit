---
name: ords-jwt
description: Known problems with ORDS modules, handlers, parameters and privileges, and with JWT profiles, signing keys and DBMS_CRYPTO. Use before writing or debugging an ORDS REST API or its token checks.
---

# ORDS and JWT sign-in

Each entry says what fails, why where that is known, and what to do. The database entries were tested on
Oracle AI Database 26ai (23.26.3.2.0) unless the entry says otherwise. They are findings from real builds,
not Oracle documentation, so test an entry on your own version before you design around it.

## ORDS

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

## JWT validation, signing keys and credentials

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
