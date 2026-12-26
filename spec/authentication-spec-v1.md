# Authentication
**Version:** 1.0  
**Status:** Draft

---

## Provenance

*Added 2026-08-17. This spec's source implementations were previously cited as `oauthords/TestCase01`
and `oauthords/TestCase02`, which do not exist as repositories. Those citations sent readers to a
dead end and caused a full design cycle to be repeated. The real lineage is below.*

| Artefact | Location | Contains | Does **not** contain |
|---|---|---|---|
| **quorate-zero** | `~/Projects/Quorate` (private) | Auth0 + ORDS JWT profile, ORDS pre-hook, secured application context, VPD policies, user table keyed on `auth0_sub` | — |
| **auth0-ords-adb-companion** | `~/Projects/auth0-ords-adb-companion` (public) | ORDS JWT profile + privileges, **machine-to-machine only** | end-user identity, session context, VPD |
| **OATH_Demo** | `~/Projects/OATH_Demo` | blog/tutorial material, the companion repo, and the `ords-authentication` skill (ORDS API reference) | session context, VPD, principals |
| **road-kit** | `~/Projects/road-kit` | companion-derived JWT validation + a local JWT scaffold added for dev login | session context, VPD, principals |
| **road-cal** | `~/Projects/road-cal` | inherits road-kit | as above |

**The key fact:** the companion repo is a deliberately minimal blog companion using the
`client_credentials` grant. It has no end user, therefore no principal, therefore no session context
or row-level security. road-kit inherited it faithfully — the second half was never in the source.
`JWT_SCAFFOLD_AUTH_API` and its hardcoded users exist because something had to supply the
user-facing login that a machine-to-machine reference lacked.

**Consequence for readers of this spec:** sections 9–11 describe the *target* model, much of which
is implemented in quorate-zero and not in road-kit. **Copy from quorate-zero**, specifically its
`db/02_schema_ddl.sql`, not from the companion repo. See
`planning/identity-and-session-context-design.md`.

*Renamed 28 August 2026.* The repository formerly called `quorate` is now **`quorate-zero`**
(`simongriffiths/quorate-zero`), still checked out at `~/Projects/Quorate`. It is a retired
first attempt, kept as the working reference for this contract; the Quorate product is being
rebuilt on a road-kit fork. The name was freed deliberately, and this section is renamed with it
so the citation does not become the dead end the note above warns about.

The `ords-authentication` skill (`skills/ords-authentication/`) is the authoritative reference for
ORDS privileges, roles, OAuth flows and JWT profile configuration.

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
5. **ORDS-boundary rejection is normalised to 401 in v1.** In the ORDS-first ROAD profile, missing authentication and ORDS privilege rejection both surface as `401 Unauthorized`. `403 Forbidden` is reserved for downstream application-level authorization if ROAD later chooses to distinguish it inside handler or package logic after ORDS has already admitted the request.
6. **Provider-specific differences must not leak into feature code.** React pages, hooks, and feature components must consume a stable auth interface.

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

Protected endpoints must be enforced by ORDS privilege configuration. Handlers and business packages must not implement ad hoc token gatekeeping logic.

### 4.3 Unauthenticated vs Forbidden

Protected ROAD endpoints must follow this status model:

| Condition | HTTP Status |
|---|---|
| Missing token | 401 |
| Invalid token | 401 |
| Expired token | 401 |
| Wrong issuer / audience / signature | 401 |
| Valid token but missing required privilege / scope | 401 at the ORDS boundary in the v1 ORDS-first profile |

### 4.4 Token Storage Rules

React applications must store the active token in `sessionStorage` through `src/utils/auth.ts` only, as already defined in `react-project-structure-conventions-v1.md`.

`localStorage` must not be used for ROAD access tokens in v1.

### 4.5 Login and Logout Contract

The login mechanism may vary by provider profile, but the application-facing result must be the same:

- successful login produces an access token
- the token is stored through the auth utility layer
- auth state is updated through `AuthContext`
- protected API requests use that token automatically

Logout must:

- clear the stored token
- update auth state
- redirect or navigate to the login route where applicable

### 4.6 Expiration Handling

When a protected API call returns `401`:

- the stored token must be cleared
- the user must be treated as signed out
- the client must redirect to the login route
- no toast or error banner is shown for the `401` itself

This matches the behaviour defined in `error-handling-contract-v1.md`.

---

## 5. React Client Contract

### 5.1 AuthContext

`AuthContext` is the single source of truth for authentication state. Components must not inspect JWTs directly.

### 5.2 useAuth Hook

All components and hooks that need auth state must consume `useAuth()` rather than touching storage directly.

### 5.3 API Client Responsibilities

The central API client must:

- attach the bearer token when present
- detect `401` responses
- clear auth state and redirect on `401`
- surface `403` responses as normal known errors

### 5.4 Protected Routes

Routes requiring authentication must be guarded through a dedicated route wrapper or equivalent pattern defined by the React conventions spec.

### 5.5 Provider Isolation

Feature pages and data hooks must not contain provider-specific code such as:

- direct Auth0 token requests
- direct ORDS `/oauth/token` calls
- direct JWT parsing for authorization decisions

Provider-specific mechanics belong in auth services, auth hooks, or the authentication shell around the app.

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

### 7.3 Role-Based Variant

Role-based JWT authorisation is supported where a valid role claim is mapped to ORDS roles. This is a variant, not the default baseline.

### 7.4 Downstream Rules

Further application-specific authorisation may exist in PL/SQL, but it must not replace the ORDS privilege gate for protected endpoints.

---

## 8. Supported Provider Profiles

| Profile | Token Issuer | Validation Mode | Intended Usage | Production Suitability |
|---|---|---|---|---|
| `external_oidc` | External OIDC provider such as Auth0 | ORDS JWT profile + JWKS | Standard production pattern | Yes |
| `ords_oauth` | ORDS | ORDS-native OAuth validation | ORDS-native deployments | Yes, with current ORDS APIs |
| `ords_local_jwt_scaffold` | PL/SQL/ORDS scaffold inside the app schema | ORDS JWT profile + local JWKS | Development and demonstration only | No |

---

## 9. Provider Profile: `external_oidc`

This profile is based on the working Auth0 + ORDS implementation in **Quorate**, of which
`auth0-ords-adb-companion` is a published extract. See the Provenance section above.

**Read the two differently.** The companion covers token validation only, for machine-to-machine
callers. Quorate covers the full end-user path — pre-hook, session context and VPD. For anything
involving a human user, Quorate is the reference.

### 9.1 Flow Summary

1. The client requests an access token from the external IdP.
2. The IdP issues an RS256-signed JWT access token.
3. The client calls the protected ORDS endpoint with that token.
4. ORDS validates issuer, audience, and signature using the configured JWKS URL.
5. ORDS enforces the protected privilege before allowing access to the handler.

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

### 9.6 ROAD Recommendation

`external_oidc` is the preferred production profile for ROAD.

---

## 10. Provider Profile: `ords_oauth`

This profile is based on ORDS-native OAuth. See the Provenance section above; the previously cited
`oauthords/TestCase01` does not exist. The authoritative reference is
`skills/ords-authentication/references/ords-authentication.md`.

**Note on end users:** ORDS first-party authentication maps ORDS users to **database accounts**.
This profile is therefore suitable for service-to-service clients, and unsuitable as an end-user
identity source unless a database user is provisioned per application user.

### 10.1 Flow Summary

ORDS itself issues tokens and protects endpoints through its OAuth model.

### 10.2 Supported Grant Types

The prototype demonstrates:

- `client_credentials`
- `authorization_code`

Both are compatible with ROAD in principle, provided the application-facing contract remains stable.

### 10.3 ORDS Token Endpoints

The prototype uses the standard ORDS OAuth endpoints for token issuance and authorisation.

### 10.4 Application Contract

Even when ORDS issues the token:

- the client still stores and sends a bearer token
- protected API requests still use the same auth client pattern
- protected endpoint rejection semantics remain those defined in Section 4.3

### 10.5 Modernization Note

The source prototype uses older `OAUTH` package examples. New ROAD documentation and examples should prefer current ORDS-supported package names and APIs where available, while preserving the same behavioural model.

---

## 11. Provider Profile: `ords_local_jwt_scaffold`

This profile is the local JWT scaffold added to road-kit to provide a dev login. See the Provenance
section above; the previously cited `oauthords/TestCase02` does not exist, and this profile is not
derived from Quorate — it was written to fill the end-user gap left by the machine-to-machine
companion implementation.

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

### 11.4 Key Rotation

Key rotation must update the active signing key and JWKS representation. Callers must tolerate a short transition window while ORDS refreshes its cached JWKS.

### 11.5 Restriction

Hardcoded users, locally managed signing keys, or similar scaffold mechanics must remain clearly marked as development-only.

### 11.5.1 Login Lockout

Five wrong passwords in a row for one username from one source address lock that pair for 15 minutes. A locked pair gets the same 401 as a wrong password. Unknown usernames are counted and hashed like real ones. To clear a lock, set the password again with `bin/set-principal-password.sh`, or run:

```sql
delete from jwt_scaffold_login_failures where username = 'ADMIN';
commit;
```

A caller that changes its source address gets a new count, so the lockout slows guessing but does not replace a strong password. A count that has not changed for an hour is deleted at the next sign-in attempt.

When the app is behind a Cloudflare Worker (`docs/cloudflare-test.md`), the database sees an address of Cloudflare's instead of the caller's. Callers can then share a count, so one person's wrong passwords for a user name can lock that name out for others. The Worker cannot simply send the caller's address, because anyone can call ORDS directly with the same header.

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

A signed-in person manages their own passkeys under `/api/v1/passkeys/`, with the permission `road.passkey.self_serve`. Never grant that permission to an agent role.

In the app, the sign-in page offers the ways of signing in that `/jwt-auth/methods` lists. A setup link opens `/setup`. When email is on, a person asks for a link at `/setup/email`. People manage their passkeys on the My passkeys page (`/passkeys`), in the account menu.

Settings in `road_config`:

| Setting | Meaning |
|---|---|
| `passkey.domain` | The domain passkeys are made for. Unset: every passkey route refuses. Changing it makes every existing passkey unusable |
| `passkey.origins` | The exact web addresses that may use passkeys, separated by commas, in lower case |
| `signin.password` | `off` refuses every password, with the 401 for a wrong one. Absent or `on`: passwords work |

A deploy fills the first two when `road.config` has `PASSKEYS=on`. It uses `ROAD_ORDS_HOST`, or `PASSKEY_DOMAIN` and `PASSKEY_ORIGINS` if they are set. It does not change a value that is already there. To change the address of an app in use, change `passkey.domain`, `passkey.origins` and `email.setup_url` together, as `deploy/address/to_test_address.sql` does.

To add a person and give them access:

```sh
bin/add-person.sh --env dev --email person@example.com --name "Their Name"
bin/make-setup-link.sh --env dev --subject person@example.com
```

The second command prints a link that lasts 1 hour and works once. It opens the page in `email.setup_url`, or the app's setup page on the first address in `passkey.origins`. Whoever has the link can sign in as that person, so give it only to them. Making a new link cancels the person's unused ones. Use the same command when someone has lost their device; they then remove the old passkey in the app.

**Email.** `email_api` emails a setup link to a person who asks for one, and tells a person when a passkey is added to their account. A request only adds a row to `email_queue`. The scheduler job `ROAD_SEND_EMAIL` runs every 15 seconds and sends it.

- Asking for a link gets the same answer whether or not the address is known. Only one active person with that address, who is not an agent, gets an email. One person can be sent 3 links an hour and 5 in 24 hours.
- The job makes the link as it sends the email and stores only its hash. If sending fails, the link is taken back, and the next attempt makes a new one. There are 4 attempts, with waits of 1, 5 and 30 minutes. A link that has not been sent 1 hour after it was asked for is given up, because by then the person has stopped waiting or asked again. A notice is given up after 24 hours. `last_error` says why.
- Setup links may use 80% of `email.daily_limit`. The rest is kept for the notices about added passkeys, and a link that waits does not hold up a notice behind it.
- **What remains possible:** someone who knows many people's addresses can ask for a link for each of them, and use up the links' share. With the default limit of 50 the share is 40 links, which is 8 people at 5 links each. Until older emails pass 24 hours, nobody else can get a link by email, and an administrator has to make one with `bin/make-setup-link.sh`. Notices are still sent. Someone who knows one person's address can also ask 5 times for that person, who then gets 5 emails and cannot ask for another until the oldest request is 24 hours old. There is no limit by IP address, because the app would have to store addresses, and behind Oracle's load balancer they may not be reliable.
- An emailed link does not cancel the person's other links, because anyone can ask for one.
- Rows are deleted after 7 days. They never hold an address, a link or any text of the email.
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

A deploy fills them when `road.config` has `EMAIL=on`, and does not change a value that is already there. To switch email on for a schema:

```sh
bin/grant-email-privileges.sh --env admin --schema ROAD_KIT_DEV    # as ADMIN, once; see admin/README.md
bin/set-mail-credential.sh --env dev                               # asks for the user name and password
bin/send-test-email.sh --env dev --to person@example.com           # prints the mail server's answer
bin/set-person-email.sh --env dev --subject ADMIN --email person@example.com
```

To see what happened to recent emails:

```sql
select email_id, kind, principal_id, state, attempts, next_attempt_at, sent_at, last_error
  from email_queue order by email_id desc;
```

Every refused passkey sign-in gets the same 401. To see the reasons:

```sql
select decided_at, action_id, json_value(rejections, '$[0].rule_id') as reason, record_ids
  from road_decisions
 where action_id in ('passkeys.signin', 'passkeys.setup', 'passkeys.limit')
 order by decision_id desc;
```

Anyone can cause these rows, and `road_decisions` is never cleared, so at most 20 refusals an hour and 100 in 24 hours are recorded, for all callers together. Calls at the same moment can go a few rows over. Above the limit, calls are refused with the same answer and add no row, except one row an hour with the action `passkeys.limit`. While someone is causing many refusals, the reason for another person's refusal may therefore be missing. Refusals for a person who is signed in are always recorded.

### 11.6 Agents and API Keys (spec-patch-15)

An agent, such as Claude Code, signs in with an API key rather than a password:

1. A person with `road.agent.self_serve` makes an agent of their own on the My agents page. It is a
   principal of its own (`AGENT_<id>`), owned by them, holding the application's agent role
   (`road_config` `agents.role`) and never its owner's roles.
2. They make a key for it. The key (`<prefix>_` and 48 hex characters) is shown once; only its
   SHA-256 is stored.
3. The tool posts `{"api_key": "..."}` to `POST /api-auth/tokens` (public) and receives a JWT for
   `api_keys.token_minutes` (default 15), whose scope is the agent's own permissions. It sends that
   JWT as a bearer token like any other (section 4.1).

A key stops at once when it is revoked or expires, or when its agent is retired or its owner is not
`ACTIVE`; a token already issued lasts until it expires. `tools/road-cli/` is the client.

**Restriction:** the exchange mints with `jwt_scaffold_auth_api.issue_token`, so it works under the
`ords_local_jwt_scaffold` profile only. Under `external_oidc`, ORDS trusts the external issuer and
would refuse these tokens; an application on that profile needs the provider's own machine-to-machine
flow, or a later patch, before it switches agents on.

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

Where the provider supports key rotation or JWKS refresh behaviour, additional tests should verify that behaviour explicitly.

---

## 13. Conformance Rules

A ROAD authentication provider is conformant only if:

1. React feature code remains provider-agnostic.
2. Protected endpoints are enforced by ORDS privileges.
3. Protected requests use bearer token transport.
4. ORDS-boundary auth and privilege rejection behaviour matches this spec.
5. The token or equivalent auth artifact exposes the claims required by ROAD.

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
