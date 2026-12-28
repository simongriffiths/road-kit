# Authentication
**Version:** 1.4  
**Status:** Draft

---

## Provenance

road-kit implements two of the three provider profiles in section 8:

- `ords_local_jwt_scaffold` is built, and is the profile that the test suites run against.
- `external_oidc` can be rendered and deployed for Auth0. It has been deployed only with placeholder values, so it has not been proven against a live provider.
- `ords_oauth` is described here but not built. `bin/render-auth-config.sh` does not accept it.

The token validation (an ORDS JWT profile and privileges matched to token scope) comes from the public repository `auth0-ords-adb-companion`. That repository covers machine-to-machine calls with the `client_credentials` grant only. It has no end users, so it has no principals and no session context. road-kit adds both. They work in the same way under either built profile, and `database-session-context-v1.md` describes them.

The `ords-authentication` skill (`skills/ords-authentication/`) is the reference for ORDS privileges, roles, OAuth flows and JWT profile configuration.

---

## 1. Purpose

This document defines the authentication contract for applications built on this framework. It standardises the application-facing authentication model used by React, ORDS, and testing tooling, while allowing multiple authentication provider profiles behind that contract.

The goal is one framework-level authentication interface with provider-specific implementation details isolated behind it.

---

## 2. Core Principles

1. **One application contract, multiple auth backends.** ROAD applications must not fork their frontend architecture based on the chosen authentication provider.
2. **Bearer token transport is standard.** Protected API access always uses `Authorization: Bearer <token>`.
3. **ORDS is always the resource server.** Regardless of who issues the token, protected ROAD endpoints are enforced by ORDS privileges.
4. **Authentication and authorisation are distinct.** A valid token proves identity. ORDS privileges and downstream rules decide access.
5. **ORDS answers 401 and the application answers 403.** Missing authentication and ORDS privilege rejection both surface as `401 Unauthorized`. After ORDS has admitted a request, PL/SQL answers `403 Forbidden` when the principal lacks the permission that the action needs (section 4.3).
6. **Provider-specific differences must not leak into feature code.** React pages, hooks, and feature components must use the auth utility, API client and hooks described in section 5.

---

## 3. Scope

This spec covers:

- token acquisition patterns
- token transport to protected endpoints
- token lifecycle expectations in React
- required JWT claims used by ROAD
- ORDS-facing protected endpoint expectations
- supported authentication provider profiles

This spec does not cover:

- ORDS privilege DDL details (see `ords-security-configuration-v1.md`)
- schema-level JWT profile DDL details (see `ords-security-configuration-v1.md`)
- Oracle session context propagation details (see `database-session-context-v1.md`)
- frontend page/component implementation details beyond the auth contract (see `react-project-structure-conventions-v1.md`)

---

## 4. Common ROAD Authentication Contract

### 4.1 Bearer Token Transport

All protected API requests must send a bearer token in the HTTP `Authorization` header:

```http
Authorization: Bearer <token>
```

ROAD applications must not send access tokens in query parameters or custom headers.

### 4.2 Protected Endpoint Behaviour

Protected endpoints must be enforced by ORDS privilege configuration. Handlers and business packages must not implement ad hoc token gatekeeping logic. A protected handler does call `road_ctx_pkg.begin_request(:current_user)` to establish the session context, and answers `401` if it returns false (`database-session-context-v1.md` section 9).

### 4.3 Unauthenticated vs Forbidden

Protected ROAD endpoints must follow this status model:

| Condition | HTTP Status |
|---|---|
| Missing token | 401 |
| Invalid token | 401 |
| Expired token | 401 |
| Wrong issuer / audience / signature | 401 |
| Valid token but missing required privilege / scope | 401 at the ORDS boundary in the v1 ORDS-first profile |
| Valid token, admitted by ORDS, but no active principal for it | 401 from the handler |
| Valid token, admitted by ORDS, but the principal lacks a permission the action needs | 403 `FORBIDDEN` from the handler |

The 403 comes from `road_ctx_pkg.require_permission` or `require_role`, which raise `-20403`. `error_api` maps that code to 403.

### 4.4 Token Storage Rules

React applications must store the active token in `sessionStorage` through `src/utils/auth.ts` only, as already defined in `react-project-structure-conventions-v1.md`.

`localStorage` must not be used for ROAD access tokens in v1.

### 4.5 Login and Logout Contract

The login mechanism may vary by provider profile, but the application-facing result must be the same:

- successful login produces an access token
- the token is stored through the auth utility layer
- the client treats the person as signed in for as long as a token is stored
- protected API requests use that token automatically

Logout must:

- clear the stored token, which signs the person out in the client
- redirect or navigate to the login route where applicable

Signing out does not cancel the token. No list of cancelled tokens is kept, so a copy of the token works until it expires or its principal stops being `ACTIVE`.

### 4.6 Expiration Handling

When a protected API call that carried a token returns `401`:

- the stored token must be cleared
- the user must be treated as signed out
- the client must redirect to the login route
- no toast or error banner is shown for the `401` itself

This matches the behaviour defined in `error-handling-contract-v1.md`.

---

## 5. React Client Contract

`react-project-structure-conventions-v1.md` sections 6 and 7 define the client structure. This section says what the authentication contract needs from it.

### 5.1 Authentication State

There is no `AuthContext`. The stored token is the only authentication state in the client, and `src/utils/auth.ts` is the only code that reads or writes it. Components must not inspect JWTs directly.

### 5.2 Identity of the Signed-In Person

There is no `useAuth` hook. Components that show who is signed in, or hide a control the person cannot use, take that information from `useSession` (`src/hooks/useSession.ts`), which reads `GET /session/me/`. The database still makes every authorisation decision.

### 5.3 API Client Responsibilities

The central API client must:

- attach the bearer token when present
- detect `401` responses
- clear the token and redirect to the login route on a `401` to a request that carried a token
- surface `403` responses as normal known errors

The public sign-in calls in `src/api/auth.ts` do not go through this client. A `401` there means that the sign-in was refused.

### 5.4 Protected Routes

Routes requiring authentication must be children of `RequireAuth` (`src/components/RequireAuth.tsx`). It redirects to `/login` when no token is stored, and passes on the path that was asked for. It does not check whether the token is still valid; the API does that.

### 5.5 Provider Isolation

Feature pages and data hooks must not contain provider-specific code such as:

- direct Auth0 token requests
- direct ORDS `/oauth/token` calls
- direct JWT parsing for authorization decisions

Provider-specific mechanics belong in `src/api/auth.ts`, the sign-in pages and their hooks. The sign-in pages that road-kit ships are for the scaffold profile. An application on `external_oidc` must supply its own sign-in, which stores the token through `src/utils/auth.ts`.

---

## 6. JWT Claims Contract

Where the provider profile uses JWT access tokens, ROAD standardises the following claim expectations.

### 6.1 Required Claims

| Claim | Requirement | Purpose |
|---|---|---|
| `iss` | Required | Token issuer identifier |
| `aud` | Required | Intended resource audience |
| `sub` | Required | Authenticated principal identifier |
| `exp` | Required | Expiration time |
| `iat` | Required | Issued-at time |

### 6.2 Authorisation Claims

At least one of the following claim shapes must support ROAD authorisation:

| Claim | Usage |
|---|---|
| `scope` | Space-delimited scope / privilege names |
| `scp` | Alternate scope claim supported by the provider |

The default ROAD pattern is scope-based ORDS authorisation. Protected resources expect the token to carry the relevant ORDS privilege name in `scope` or `scp`.

### 6.3 Header Fields

Where JWT signing uses asymmetric keys, the token header should include:

- `alg`
- `typ`
- `kid` where applicable

### 6.4 Claim Stability

ROAD feature code may rely on:

- `sub`
- `iss`
- `aud`
- `exp`
- `iat`
- `scope` or `scp`

ROAD feature code must not rely on provider-specific claims unless the application explicitly documents that dependency.

---

## 7. Authorisation Model

### 7.1 ORDS Privilege Gate

ORDS privileges are the first authorisation gate for protected endpoints.

### 7.2 Scope-Based Default

The ROAD default is scope-based authorisation:

- the ORDS privilege name is stable
- the token contains that privilege name in `scope` or `scp`
- ORDS allows access only when both token validation and privilege expectations are satisfied

Under the scaffold profile the scope comes from the principal's permissions. `ords-security-configuration-v1.md` section 6.2 gives the naming rule that this depends on.

### 7.3 Role-Based Variant

Role-based JWT authorisation is supported where a valid role claim is mapped to ORDS roles. This is a variant, not the default baseline.

### 7.4 Downstream Rules

Further application-specific authorisation may exist in PL/SQL, but it must not replace the ORDS privilege gate for protected endpoints.

In road-kit these are the permission checks in `road_ctx_pkg`. They read the principal's permissions from the database and never from the token.

---

## 8. Supported Provider Profiles

| Profile | Token Issuer | Validation Mode | Intended Usage | Production Suitability |
|---|---|---|---|---|
| `external_oidc` | External OIDC provider such as Auth0 | ORDS JWT profile + JWKS | Standard production pattern | Yes |
| `ords_oauth` (not built in road-kit) | ORDS | ORDS-native OAuth validation | ORDS-native deployments | Yes, with current ORDS APIs |
| `ords_local_jwt_scaffold` | PL/SQL/ORDS scaffold inside the app schema | ORDS JWT profile + local JWKS | Development and demonstration only | No |

### 8.1 Choosing a Profile

The environment variable `AUTH_PROFILE` selects the profile. `bin/render-auth-config.sh --env <dev|test|prod>` reads it and writes the two generated deploy scripts that differ between profiles: `deploy/create/80_standalone.generated.sql` and `deploy/create/90_rest_auth.generated.sql`.

`AUTH_PROFILE` has no default. The script stops unless the value is exactly `ords_local_jwt_scaffold` or `external_oidc`.

| Profile | Values it needs | Issuer | JWKS URL |
|---|---|---|---|
| `ords_local_jwt_scaffold` | `ROAD_ORDS_HOST` | `urn:road:<APP_NAME>:<env>` | `<host>/ords/<API_BASE_PATH>/jwt-auth/.well-known/jwks.json` |
| `external_oidc` | `ROAD_AUTH0_DOMAIN`, `ROAD_AUTH0_AUDIENCE` | `https://<domain>/`, with the trailing slash | `https://<domain>/.well-known/jwks.json` |

The `external_oidc` addresses are in Auth0's format. Another provider needs a change to the script.

### 8.2 Switching a Schema to `external_oidc`

- The deploy must delete the scaffold's public ORDS module as well as leave out its create script. A schema that used the scaffold before would otherwise keep a public login endpoint. The generated `90_rest_auth` script makes this `ords.delete_module` call.
- The scaffold's packages and tables stay deployed and unused. ORDS trusts one issuer per schema, so it refuses any token signed with the scaffold's key.
- The deploy clears `passkey.domain`, so `/api/v1/passkeys/` refuses too.
- Principals are identified by issuer and subject. The issuer changes with the profile, so principals made under the scaffold do not match tokens from the new provider.

---

## 9. Provider Profile: `external_oidc`

This profile uses the token validation of the public `auth0-ords-adb-companion` repository, with road-kit's principals and session context added. The Provenance section says how far it has been tested.

### 9.1 Flow Summary

1. The client requests an access token from the external IdP.
2. The IdP issues an RS256-signed JWT access token.
3. The client calls the protected ORDS endpoint with that token.
4. ORDS validates issuer, audience, and signature using the configured JWKS URL.
5. ORDS enforces the protected privilege before allowing access to the handler.
6. The handler establishes the session context from the token's subject, and answers `401` if there is no active principal for it.

### 9.2 Required Configuration Values

The validation contract depends on exact alignment of:

- issuer
- audience
- JWKS URL

These values must match the token and provider configuration exactly.

### 9.3 Audience Rule

The audience is a logical resource identifier. It is not required to equal the ORDS endpoint URL.

### 9.4 Scope Rule

For scope-based JWT profiles, the token `scope` or `scp` claim must contain the ORDS privilege name protecting the requested resource.

### 9.5 Failure Modes

Typical failures include:

- wrong issuer
- wrong audience
- unreachable JWKS
- invalid signature
- missing required scope

These must surface according to Section 4.3. In the v1 ORDS-first profile, missing required scope also returns `401`.

A subject with no principal also gets `401`. By default road-kit does not create a principal at first sign-in (`database-session-context-v1.md` section 9.6).

### 9.6 ROAD Recommendation

`external_oidc` is the preferred production profile for ROAD.

---

## 10. Provider Profile: `ords_oauth`

This profile uses ORDS-native OAuth. road-kit does not build it: there is no deploy template for it, and the session context cannot identify its callers (`database-session-context-v1.md` section 13). The reference is `skills/ords-authentication/references/ords-authentication.md`.

**Note on end users:** ORDS first-party authentication maps ORDS users to **database accounts**.
This profile is therefore suitable for service-to-service clients, and unsuitable as an end-user
identity source unless a database user is provisioned per application user.

### 10.1 Flow Summary

ORDS itself issues tokens and protects endpoints through its OAuth model.

### 10.2 Supported Grant Types

ORDS OAuth offers, among others:

- `client_credentials`
- `authorization_code`

Both are compatible with ROAD in principle, provided the application-facing contract remains stable.

### 10.3 ORDS Token Endpoints

Token issuance and authorisation use the standard ORDS OAuth endpoints.

### 10.4 Application Contract

Even when ORDS issues the token:

- the client still stores and sends a bearer token
- protected API requests still use the same auth client pattern
- protected endpoint rejection semantics remain those defined in Section 4.3

### 10.5 Modernization Note

Older ORDS examples use the `OAUTH` package. ROAD documentation and examples should use the package names and APIs that ORDS currently supports.

---

## 11. Provider Profile: `ords_local_jwt_scaffold`

This profile is the local JWT scaffold that road-kit adds to provide a login for people without an external identity provider.

### 11.1 Intended Usage

This profile is for development and demonstration use only.

It must not be presented as the primary production authentication pattern for ROAD.

### 11.2 Flow Summary

1. Client posts username/password to a login endpoint hosted in ORDS.
2. PL/SQL validates the credentials.
3. PL/SQL constructs and signs an RS256 JWT.
4. A public ORDS JWKS endpoint exposes the matching public key.
5. ORDS validates returned bearer tokens through a schema-level JWT profile.

### 11.3 Required Characteristics

This profile must include:

- a public login endpoint
- a public JWKS endpoint
- a schema-level JWT profile
- a stable issuer / audience / scope contract

It also follows these rules:

- The username is the principal's `subject`, in upper case.
- Password hashes are kept in `jwt_scaffold_credentials` and never on `road_principals`, because storing passwords is the identity provider's work. A principal without a row there cannot sign in with a password.
- Only an `ACTIVE` principal can sign in.
- Passwords are hashed with PBKDF2-HMAC-SHA256 at 10,000 iterations. The salt, algorithm and iteration count are stored in each row, so raising the count later does not invalidate existing passwords.
- Set passwords only with `bin/set-principal-password.sh`. It works out the hash outside the database.
- The token's scope is worked out at each sign-in from the principal's permissions (`road_ctx_pkg.effective_ords_scope`).
- `jwt_scaffold_config.scope_name` must stay null. The scaffold uses it when a principal has no scope of its own, so any value there would be granted to every principal that has no permissions.

### 11.4 Key Rotation

Key rotation must update the active signing key and JWKS representation. Callers must tolerate a short transition window while ORDS refreshes its cached JWKS.

### 11.5 Restriction

Locally stored passwords, locally managed signing keys and similar scaffold mechanics must remain clearly marked as development-only. There are no hardcoded users.

### 11.5.1 Login Lockout

Five wrong passwords in a row for one username from one source address lock that pair for 15 minutes. A locked pair gets the same 401 as a wrong password. Unknown usernames are counted and hashed like real ones. To clear a lock, set the password again with `bin/set-principal-password.sh`, or run:

```sql
delete from jwt_scaffold_login_failures where username = 'ADMIN';
commit;
```

The password that confirms a passkey change (section 11.5.2) is counted in the same way, so wrong ones there and at sign-in add up.

A caller that changes its source address gets a new count, so the lockout slows guessing but does not replace a strong password. A count that has not changed for an hour is deleted at the next sign-in attempt.

Behind a proxy the lockout is weaker (section 11.5.3).

### 11.5.2 Passkeys and Setup Links (spec-patch-20)

A person can sign in with a passkey instead of a password. `passkey_api` checks the passkey and returns the person. `jwt_scaffold_auth_api` then issues the token, with the same scope and lifetime as a password sign-in.

The public routes are in the scaffold's own ORDS module, so `external_oidc` removes them with the login endpoint:

| Route | Purpose |
|---|---|
| `GET /jwt-auth/methods` | Which ways of signing in are on |
| `POST /jwt-auth/passkey/challenge` | A challenge to sign in with |
| `POST /jwt-auth/passkey/login` | Sign in with a passkey |
| `POST /jwt-auth/setup/challenge` | A challenge to create a passkey, for a setup link |
| `POST /jwt-auth/setup/passkey` | Add a passkey with a setup link, and sign in |
| `POST /jwt-auth/setup/email` | Ask for an email with a setup link |
| `GET /jwt-auth/emails` | A page that says which emails the app sends. `POST` gives the same page |

`passkey_api` applies these rules:

- Only ES256 keys on the P-256 curve are accepted.
- A challenge lasts 300 seconds. It is deleted when it is accepted, so it cannot be accepted twice. A refused attempt leaves it usable until it expires. There is no limit on how many challenges a caller can ask for.
- A challenge has one purpose: to sign in, to add a passkey, or to confirm who is signed in. It is refused for any other. Only the person it was made for can use a challenge to add or to confirm.
- The browser's answer must come from an address in `passkey.origins` and be for the domain in `passkey.domain`. The device must have verified the person, for example with a fingerprint or a PIN.
- Asking for a setup challenge does not use up the setup link. Adding the passkey does.
- A setup link works only for an `ACTIVE` principal that is not an agent.
- Using a setup link deletes the person's other unused links.
- A person may remove any of their passkeys, the last one included. Removing one deletes their unused setup links and sets `road_principals.credentials_changed_at`. Nothing reads that column yet, so a token issued before the removal still works until it expires. It cannot add or remove a passkey, because that needs a confirmation.
- A signed-in person can have at most 10 passkeys. A setup link still works for someone who has 10, because they may have lost them all.

A signed-in person manages their own passkeys under `/api/v1/passkeys/`, with the permission `road.passkey.self_serve`. Never grant that permission to an agent role.

**Confirming a change.** A token alone cannot add or remove a passkey, because someone could have taken the token. The request that makes the change also has a `confirmation`, which is one of these:

- An answer from one of the person's passkeys to a challenge from `GET /passkeys/confirm/`: `{credential_id, client_data_json, authenticator_data, signature}`.
- Their password: `{password}`. This works only while `signin.password` is not `off`, and wrong ones count towards the lockout (section 11.5.1).

A person who has both can use either, so someone who has lost a device can remove its passkey with their password. When passwords are off, or the person has none, they need a new setup link. It gives them a new passkey, which can then confirm the removal. Adding a passkey with a setup link needs no confirmation, because the link shows who they are.

A missing or wrong confirmation is refused with the rule `CONFIRMATION_REFUSED` and the same text whatever was wrong. The reason is in `road_decisions`, under the action `passkeys.confirm`. A confirmation that was accepted is used up, even if the change is then refused for another reason. Sending an accepted change again with the same Idempotency-Key returns the first answer and changes nothing.

Removing is `POST /passkeys/{id}/remove/` and not a `DELETE`, because it needs a body, and ORDS and proxies may drop the body of a `DELETE`.

In the app, the sign-in page offers the ways of signing in that `/jwt-auth/methods` lists. A setup link opens `/setup`. When email is on, a person asks for a link at `/setup/email`. People manage their passkeys on the My passkeys page (`/passkeys`), in the account menu.

Settings in `road_config`:

| Setting | Meaning |
|---|---|
| `passkey.domain` | The domain passkeys are made for. Unset: every passkey route refuses. Changing it makes every existing passkey unusable |
| `passkey.origins` | The exact web addresses that may use passkeys, separated by commas, in lower case |
| `signin.password` | `off` refuses every password, with the 401 for a wrong one. Absent or `on`: passwords work |

A deploy fills the first two when `road.config` has `PASSKEYS=on`. It uses `ROAD_ORDS_HOST`, or `PASSKEY_DOMAIN` and `PASSKEY_ORIGINS` if they are set. It does not change a value that is already there. To change the address of an app in use, change `passkey.domain`, `passkey.origins` and `email.setup_url` together, in one transaction.

To add a person and give them access:

```sh
bin/add-person.sh --env dev --email person@example.com --name "Their Name"
bin/make-setup-link.sh --env dev --subject person@example.com
```

The second command prints a link that lasts 1 hour and works once. It opens the page in `email.setup_url`, or the app's setup page on the first address in `passkey.origins`. Whoever has the link can sign in as that person, so give it only to them. Making a new link cancels the person's unused ones. Use the same command when someone has lost their device; they then remove the old passkey in the app.

`bin/set-person-email.sh` changes a person's address and deletes their unused setup links, which may have gone to the old address. Their passkeys and sessions stay.

**Email.** `email_api` emails a setup link to a person who asks for one, and tells a person when a passkey is added to their account. A request only adds a row to `email_queue`. The scheduler job `ROAD_SEND_EMAIL` runs every 15 seconds and sends it.

- Asking for a link gets the same answer whether or not the address is known. An email is sent only when exactly one active person has that address, ignoring case. Agents do not count. One person can be sent 3 links an hour and 5 in 24 hours. While one request for a person is being handled, another for the same person queues nothing. It does not wait, because the wait would show that the address is known.
- One person gets at most 5 notices about added passkeys in 24 hours. Passkeys added after that cause no email, so that one person cannot use up `email.daily_limit`.
- The job makes the link as it sends the email and stores only its hash. If sending fails, the link is taken back, and the next attempt makes a new one. There are 4 attempts, with waits of 1, 5 and 30 minutes. A link that has not been sent 1 hour after it was asked for is given up, because by then the person has stopped waiting or asked again. A notice is given up after 24 hours. `last_error` says why.
- Setup links may use 80% of `email.daily_limit`. The rest is kept for the notices about added passkeys, and a link that waits does not hold up a notice behind it.
- **What remains possible:** someone who knows many people's addresses can ask for a link for each of them, and use up the links' share. With the default limit of 50 the share is 40 links, which is 8 people at 5 links each. Until older emails pass 24 hours, nobody else can get a link by email, and an administrator has to make one with `bin/make-setup-link.sh`. Notices are still sent, up to the limits above and `email.daily_limit`. Someone who knows one person's address can also ask 5 times for that person, who then gets 5 emails and cannot ask for another until the oldest request is 24 hours old. There is no limit by IP address, because the app would have to store addresses, and behind Oracle's load balancer they may not be reliable.
- An address should belong to one active person. Only `bin/add-person.sh` and `bin/set-person-email.sh` check this. No database constraint enforces it, and people who share an address get no email.
- Anyone who can read a person's mailbox can ask for a link and sign in as that person. With email on, an account is only as safe as the mailbox.
- Sending a link does not cancel the person's other links, because anyone can ask for one. Using one does.
- Rows are deleted after 7 days. They never hold a link or any text of the email. The address is not copied into them, but `last_error` can hold the mail server's own text, which may name it.
- Every email has a `List-Unsubscribe` header with the address of `/jwt-auth/emails`. Without an `https` address there, OCI Email Delivery adds its own one-click unsubscribe link, and anyone who presses it gets no more email from the whole tenancy, setup links included. There is no mailing list, so the page only explains the emails. The address names no person, and there is no `List-Unsubscribe-Post` header.
- No email goes to a domain reserved for tests, such as `.test` or `example.com`. Test people have such addresses.

`GET /jwt-auth/methods` gives `email: true` when passkeys are on, these settings are there and the credential exists:

| Setting | Meaning |
|---|---|
| `email.host`, `email.port` | The mail server. It must offer STARTTLS |
| `email.sender` | The address the emails come from, which the mail provider has approved |
| `email.sender_name` | The app's name, as the sender's name and in the text |
| `email.credential` | The name of the credential with the mail server's user name and password |
| `email.setup_url` | The page a setup link opens. It must be an `https` address in `passkey.origins` |
| `email.daily_limit` | Most emails in 24 hours, 1 to 99, default 50. OCI allows 100 a day for the whole tenancy. Setup links may use 80% of it. When it is reached, emails wait: links for up to 1 hour, notices for up to 24 |

A deploy fills them when `config/local.env` has `EMAIL=on` and is loaded, and does not change a value that is already there. To switch email on for a schema:

```sh
bin/grant-email-privileges.sh --env admin --schema ROAD_KIT_DEV --host <mail server>    # as ADMIN, once; see admin/README.md
bin/set-mail-credential.sh --env dev                               # asks for the user name and password
bin/send-test-email.sh --env dev --to person@example.com           # prints the mail server's answer
bin/set-person-email.sh --env dev --subject ADMIN --email person@example.com
```

To see what happened to recent emails:

```sql
select email_id, kind, principal_id, state, attempts, next_attempt_at, sent_at, last_error
  from email_queue order by email_id desc;
```

Every refused passkey sign-in gets the same 401. To see the reasons, and those for refused confirmations:

```sql
select decided_at, action_id, json_value(rejections, '$[0].rule_id') as reason, record_ids
  from road_decisions
 where action_id in ('passkeys.signin', 'passkeys.setup', 'passkeys.limit', 'passkeys.confirm')
 order by decision_id desc;
```

Anyone can cause the first three kinds of row, and `road_decisions` is never cleared, so at most 20 refusals an hour and 100 in 24 hours are recorded, for all callers together. Calls at the same moment can go a few rows over. Above the limit, calls are refused with the same answer and add no row, except one row an hour with the action `passkeys.limit`. While someone is causing many refusals, the reason for another person's refusal may therefore be missing. Refusals for a person who is signed in are always recorded.

### 11.5.3 Apps Behind a Proxy

An app with real users has a web address of its own, such as `https://app.example.com`, with a proxy that passes requests on to ORDS. Every app on one database has the same ORDS address, and a browser treats all the pages at one address as one site. A page of any of those apps can then read another app's token from the browser's storage and ask for its passkeys. With its own address, the app is a site of its own. Set the address in `PASSKEY_DOMAIN` and `PASSKEY_ORIGINS` before the first deploy. An app that is only for development can use the ORDS address.

`PASSKEY_DOMAIN` is the app's full host name, `app.example.com`. With only `example.com`, other sites under that domain could ask for the app's passkeys.

road-kit has a sample proxy in `cloudflare/test/worker.js`. These rules apply to any such proxy:

- **Origin.** ORDS refuses a request whose `Origin` header is not in `ORIGINS_ALLOWED`. Either add the app's address there, or have the proxy replace its own address in `Origin` with the ORDS address. The proxy must pass any other origin on unchanged, so that ORDS refuses it.
- **Headers.** Pass on only the headers the app needs: `accept`, `accept-language`, `accept-version`, `authorization`, `content-type`, `idempotency-key` and `user-agent`, with `origin` as above.
- **Passkeys.** A passkey belongs to the domain in `passkey.domain`. Set `PASSKEY_DOMAIN` and `PASSKEY_ORIGINS` to the app's address before the first deploy, because a deploy does not change values that are already there. Changing the domain later stops existing passkeys working. Their rows stay in the table.
- **Setup links.** A link opens the address that was set when it was made. Make new links after a change of address.
- **Tokens.** The issuer, audience and JWKS URL stay the same, because ORDS still validates tokens at its own address.
- **Lockout.** The database sees the proxy's address as the source of every sign-in. Callers can then share a count (section 11.5.1), so one person's wrong passwords for a username can lock that username for others for 15 minutes. The proxy cannot correct this by sending the caller's address in a header, because anyone can call ORDS directly with the same header. It would need a secret shared by the proxy and the database, which road-kit does not have.

### 11.6 Agents and API Keys (spec-patch-15)

An agent, such as Claude Code, signs in with an API key rather than a password:

1. A person with `road.agent.self_serve` creates an agent of their own on the My agents page. It is a
   principal of its own (`AGENT_<id>`), owned by them, holding the application's agent role
   (`road_config` `agents.role`) and never its owner's roles.
2. They create a key for it. The key (`<prefix>_` and 48 hex characters) is shown once; only its
   SHA-256 is stored.
3. The tool posts `{"api_key": "..."}` to `POST /api-auth/tokens` (public) and receives a JWT for
   `api_keys.token_minutes` (default 15), whose scope is the agent's own permissions. It sends that
   JWT as a bearer token like any other (section 4.1).

A key stops at once when it is revoked or expires, or when its agent is retired or its owner is not
`ACTIVE`. A token that was already issued behaves differently in each case:

- When the agent is retired, its tokens stop at once, because `begin_request` refuses a principal that is not `ACTIVE`.
- When a key is revoked or expires, or the owner is suspended, a token already issued lasts until it expires. `begin_request` checks the agent's status only.

`tools/road-cli/` is the client.

Rules for agents and keys:

- Agents are off until `road_config` `agents.role` names a role. People who may create agents also need the permissions `road.agent.self_serve` and `road.agents.rw`. The second is the ORDS privilege on `/api/v1/agents/`.
- An application decides whose records an agent works on. If agents work on their owner's records, find the owner from the session's principal and `road_agents`, in one place, and never from a request. The agent still acts as itself: its own role decides what it may do, and `road_decisions` records its decisions under its own principal. `demo_todo_api.list_owner` is the example.
- Give the agent role `session.me.read`, so that an agent can read its own identity and scope.
- One person may own `agents.limit_per_owner` active agents (default 5). Retired agents do not count.
- A holder of `road.api_key.manage` can see every agent, make and revoke keys for it, and retire it. Only such a holder can make a shared agent, which has no owner. A shared agent is not affected when the person who made it is suspended.
- Retiring an agent revokes all its keys.
- Repeating a key request with the same `Idempotency-Key` returns the first outcome without the key. If the key was lost, revoke it and make another.
- A key may have an expiry time (`expires_at`). Keys are not rotated automatically. The prefix comes from `api_keys.prefix`, so that a leaked key names its application.
- `POST /api-auth/tokens` answers 400 `invalid_request` when no key is sent, and 401 `invalid_key` for every key it refuses, whatever the reason.

**Restriction:** agents work under the `ords_local_jwt_scaffold` profile only, because
`road_agent_api.exchange` issues tokens with `jwt_scaffold_auth_api.issue_token`. The route
`/api-auth/tokens` is deployed under `external_oidc` as well:

- In a schema that has never used the scaffold there is no scaffold issuer, so no agent can be made and the route has no key to accept.
- In a schema that used the scaffold before, the scaffold's signing key and any agents remain. The route still accepts a current key and returns a token signed with the scaffold's key. ORDS refuses that token on protected routes, because it trusts only the external issuer.

This follows from the code and has not been tested. An application on `external_oidc` needs the
provider's own machine-to-machine flow, or a later patch, before it switches agents on.

---

## 12. Testing Requirements

Every ROAD auth profile must be testable at the HTTP level.

Minimum required tests:

| Test Case | Expected Status |
|---|---|
| Protected endpoint without token | 401 |
| Login / token acquisition happy path | 200 |
| Protected endpoint with valid token | 200 |
| Invalid token | 401 |
| Expired token | 401 |
| Wrong issuer or audience | 401 |
| Missing required scope / privilege | 401 in the v1 ORDS-first profile |
| Valid token and scope, but the principal lacks the permission the action needs | 403 `FORBIDDEN` |

`test/endpoint/auth-conformance.endpoint.sh` runs the protected-endpoint rows against the scaffold profile. No suite has been run against `external_oidc` with a live provider.

Where the provider supports key rotation or JWKS refresh behaviour, additional tests should verify that behaviour explicitly.

---

## 13. Conformance Rules

A ROAD authentication provider is conformant only if:

1. React feature code remains provider-agnostic.
2. Protected endpoints are enforced by ORDS privileges.
3. Protected requests use bearer token transport.
4. ORDS-boundary auth and privilege rejection behaviour matches this spec.
5. The token or equivalent auth artifact exposes the claims required by ROAD.
6. Its observable behaviour is the same as that of the other profiles: the status codes in section 4.3, the claims in section 6 and the response of `GET /session/me/`. A profile may add deployed objects of its own, such as the scaffold's login routes. This is a design rule, and has not been tested under `external_oidc`.

---

## 14. What This Spec Does Not Cover

- ORDS privilege deployment mechanics (see `ords-security-configuration-v1.md`)
- JWT profile DDL and deployment details (see `ords-security-configuration-v1.md`)
- Oracle session context propagation (see `database-session-context-v1.md`)
- frontend screen implementation details (see `react-project-structure-conventions-v1.md`)

---

## 15. Version History

| Version | Date | Notes |
|---|---|---|
| 1.0 | 2026-04-21 | Initial draft based on external OIDC, ORDS OAuth, and ORDS local JWT scaffold source implementations |
| 1.1 | 2026-11-15 | Section 11.6: agents and API keys (spec-patch-15) |
| 1.2 | 2026-12-26 | Provenance rewritten. 403 for a missing permission (section 4.3). Section 5 matches the built client. Sections 8.1, 8.2 and 11.5.3 added. Rules for scaffold passwords, passkeys, email and agents added |
| 1.3 | 2026-12-27 | Section 11.6: agents that work on their owner's records |
| 1.4 | 2026-12-28 | Section 11.5.2: confirming before a passkey is added or removed, at most 10 passkeys, when setup links stop working, a limit on notices. Section 11.5.3: an app with real users has its own web address |
