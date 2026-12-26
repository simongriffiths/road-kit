# Database Session Context
**Version:** 1.1  
**Status:** Draft

---

## Provenance

road-kit implements this contract in the package `road_ctx_pkg` and an Oracle application context that only that package can write. Every protected ORDS handler that road-kit ships uses it. road-kit does not include VPD policies (section 12.3).

---

## 1. Purpose

This document defines the ROAD contract for exposing authenticated request identity to PL/SQL and database policy logic after ORDS has accepted a request. It also describes road-kit's implementation of that contract.

---

## 2. Status of This Spec

The contract is normative, and road-kit implements it.

| Part | State |
|---|---|
| Identity for ORDS requests (section 9.1) | Built, and used by every protected handler |
| Roles and permissions in the context (section 6) | Built |
| Creating a principal at first sign-in (section 9.6) | Built, and off by default |
| Identity for database users (section 9.5) | Function built. The wrapper package is a convention, and road-kit ships none |
| Principal in the error log (section 11.1) | Not built |
| VPD (section 12.3) | Not included |

Section 13 gives the state for each authentication profile.

---

## 3. Core Principles

1. **Authentication and session context are separate concerns.** Token issuance or validation alone does not define the application session context used by business PL/SQL.
2. **Business packages need a stable caller identity interface.** Application code must not parse raw JWTs repeatedly.
3. **Context setup must be centralised.** ROAD must not duplicate request-identity extraction logic across handlers and business packages.
4. **Context failure is a real failure.** If a protected request is accepted by ORDS but ROAD cannot establish the required session context, the request must fail clearly.
5. **Authorisation layers may stack.** ORDS privilege checks are the first gate; finer-grained data rules may depend on the established session context.

---

## 4. Scope

This spec covers:

- the application-context contract for PL/SQL
- what business logic should be able to read about the current caller
- where and how the session context is set up
- interaction with error logging and downstream authorisation

This spec does not cover:

- token issuance or validation mechanics (see `authentication-spec-v1.md`)
- ORDS privilege or JWT profile DDL details (see `ords-security-configuration-v1.md`)
- full VPD policy design
- user lifecycle, apart from creating a principal at first sign-in (section 9.6)

---

## 5. Problem Statement

ROAD applications need more than a binary authenticated/not-authenticated outcome.

After ORDS has accepted a protected request, business PL/SQL commonly needs to know:

- who the caller is
- which issuer authenticated them
- what roles and permissions they hold
- what audit identity should be recorded

ORDS validates the token and gives the handler the token's subject in `:current_user`. It does not look up the application's own record of that person or load their permissions. The session context does this once for each request.

---

## 6. ROAD Session-Context Contract

For an authenticated protected request, business PL/SQL can obtain these values from `road_ctx_pkg`:

| Value | Function | Meaning |
|---|---|---|
| principal identifier | `principal_id` | Key of the caller's row in `road_principals`. Other tables refer to the caller by this value |
| subject | `subject` | The caller's identifier at the issuer: the token's `sub`, or the database user name |
| issuer | `issuer` | The issuer that authenticated the caller |
| roles and permissions | `has_role`, `has_permission` | Whether the caller holds a role or permission |
| authenticated flag | `is_authenticated` | Whether a context has been established |

These values are not in the context:

- **Audience and token scope.** ORDS checks both before the handler runs. `effective_ords_scope` works out the principal's scope from their permissions, and gives the same answer under every profile.
- **Correlation id.** road-kit does not have one.

When no context is established, the accessors return null, `is_authenticated`, `has_role` and `has_permission` return false, and `require_role` and `require_permission` raise an error. A public request is in this state.

---

## 7. PL/SQL Access Pattern

### 7.1 Central Accessor Package

`road_ctx_pkg` is the only interface to the session context:

```sql
function  begin_request(p_subject in varchar2, p_issuer in varchar2 default null) return boolean;
function  begin_database_request return boolean;
procedure end_request;

function  principal_id     return number;
function  subject          return varchar2;
function  issuer           return varchar2;
function  is_authenticated return boolean;

function  has_role(p_role_name in varchar2) return boolean;
function  has_permission(p_permission_name in varchar2) return boolean;
procedure require_role(p_role_name in varchar2);
procedure require_permission(p_permission_name in varchar2);

function  effective_ords_scope(p_principal_id in number default null) return varchar2;
```

`require_role` and `require_permission` raise `road_ctx_pkg.c_forbidden` (`-20403`) when the caller lacks the role or permission. `error_api` maps it to `403 Forbidden`.

Prefer permission checks to role checks. An administrator can then change what a role may do without a code change.

### 7.2 No Direct JWT Parsing in Business Packages

Business packages must not:

- parse bearer tokens directly
- decode JWT payloads directly
- depend on ad hoc `SYS_CONTEXT` key strings scattered through application code

### 7.3 Stable Interface

The session-context access pattern must remain stable across auth provider profiles.

---

## 8. Context Sources

Depending on the selected auth profile, the effective caller identity may originate from:

- ORDS-native OAuth context
- externally issued JWT claims validated by ORDS
- locally issued scaffold JWT claims validated by ORDS

A database user who connects directly is a further source (section 9.5).

ROAD must present all of these through one application-facing session-context contract. road-kit supports externally issued claims, scaffold claims and database users. It does not support the ORDS-native OAuth context (section 13).

---

## 9. Context Establishment

### 9.1 ORDS-Provided Request Context

ORDS supplies the subject of the validated JWT as the implicit bind `:current_user`. ORDS on Autonomous Database has no API that a schema can use to register a pre-hook, so nothing runs automatically before a handler.

Every protected handler must therefore begin with this call:

```plsql
if not road_ctx_pkg.begin_request(:current_user) then
  road_surface_api.unauthorized;   -- answers 401
  return;
end if;
```

A handler that omits the call could run with the identity that an earlier request left in the pooled connection. Two measures guard against this:

1. `bin/check-handler-coverage.sh` fails if a handler on a protected module does not call `begin_request`. It also requires every PL/SQL handler on a public module to call `road_ctx_pkg.end_request` first, which clears the context. It compares counts in each module file and does not parse the PL/SQL.
2. An unset context grants nothing (section 6).

### 9.2 Application Context Package

`road_ctx_pkg` is the trusted package of the application context (`create context ... using road_ctx_pkg`), so no other code can write identity into it.

Oracle contexts are shared by the whole database. The namespace is therefore `ROAD_CTX_` followed by the schema name, cut to 30 bytes, so that two ROAD applications on one database do not take over each other's context. Code must get the name from `road_ctx_pkg.namespace`.

### 9.3 Request Bootstrap Layer

`begin_request` does the following, in this order:

1. It clears any existing context.
2. It finds the issuer. Handlers pass only the subject, so the issuer comes from the schema's ORDS JWT profile. ORDS has already checked the token's `iss` against that profile. If the schema has no profile, or more than one, the call fails.
3. It finds the principal by issuer and subject, and requires the status `ACTIVE`. An unknown subject is refused unless section 9.6 applies.
4. It loads the principal's roles and permissions into the context. Later checks read the context and not the tables.
5. It marks the context as established, as the last step.

It returns false on any failure and never raises an error. A change to a principal's roles or status takes effect at their next request.

### 9.4 Prohibited Pattern

ROAD must not require every package procedure to rediscover or reinterpret request identity independently.

### 9.5 Database Users (spec-patch-14)

An agent or batch process may connect with a database user of its own instead of calling ORDS. `road_ctx_pkg.begin_database_request` establishes the context for it:

- It maps `SESSION_USER` to the principal with the issuer `urn:oracle-db` and that user name as the subject. The caller cannot pass an identity.
- It refuses `ORDS_PUBLIC_USER` and the schema owner, because REST calls run as those users.
- It requires an `ACTIVE` principal and never creates one, whatever `auto_provision_principals` says. An administrator adds the principal deliberately.
- It returns false on refusal, with the context cleared, and never raises an error.

The automated tests cover refusals only. Acceptance of an `ACTIVE` principal has been checked once, by hand.

The database user reaches the application through a wrapper package. road-kit ships no wrapper, so this pattern is a convention that nothing enforces:

```sql
create or replace package body item_agent_api as

  function claim_item(p_request in json) return json is
    l_outcome json;
  begin
    if not road_ctx_pkg.begin_database_request then
      raise_application_error(road_ctx_pkg.c_forbidden, 'No principal for this database user');
    end if;
    l_outcome := item_api.request_claim(p_request);  -- the function the REST handler calls
    commit;
    road_ctx_pkg.end_request;
    return l_outcome;
  exception
    when others then
      rollback;
      road_ctx_pkg.end_request;
      raise;
  end claim_item;

end item_agent_api;
```

- The wrapper has definer's rights, which is the default. The database user has `EXECUTE` on the wrapper and no other privilege on the schema.
- The wrapper calls the same function as the REST handler, so both routes apply the same rules.
- Each call is one transaction, and only the wrapper commits.
- A database session never takes on the identity of an end user. A process that acts for no particular person runs as a principal of its own.

road-kit supplies no batch framework. A batch job is application PL/SQL that follows the same pattern.

### 9.6 Creating Principals at First Sign-In

By default an unknown subject is refused, even with a valid token. The `road_config` setting `auto_provision_principals` controls this. It is seeded as `N`, and any value other than `Y` refuses.

With `Y`, `begin_request` creates the principal and grants it the role in `default_principal_role`, which is seeded as `user`. If that role is missing, the principal exists but has no permissions. The new principal is committed in its own transaction, so it stays even if the request then fails.

Set it to `Y` only where everyone the issuer can authenticate may use the application. The issuer then decides who has an account, which is a risk when several applications share it.

---

## 10. Minimum Behavioural Contract

Regardless of implementation strategy, ROAD must satisfy the following rules.

### 10.1 Authenticated Protected Request

If ORDS accepts a protected request, ROAD must expose a stable authenticated principal to business code before business logic depends on it.

### 10.2 Public Request

Public requests may have no authenticated principal, but the context API must still return a predictable unauthenticated state.

### 10.3 Context Establishment Failure

If a request is authenticated at the ORDS level but ROAD cannot establish the required session context, the request must fail explicitly rather than falling back to an ambiguous anonymous state. The handler answers `401` and calls no business code.

### 10.4 Logging Compatibility

The effective principal should be available to logging and diagnostics where possible.

---

## 11. Interaction with Error Handling

### 11.1 Error Logging

Where session context is available, error logging should record the effective principal in addition to the database session user. road-kit does not do this yet: `error_log` has a `session_user` column and no column for the principal.

### 11.2 Known vs Unknown Errors

A handler answers `401` when `begin_request` returns false. The usual causes are an unknown subject and a principal that is not `ACTIVE`. A schema without exactly one JWT profile gives the same `401`, although that is a configuration fault. `begin_request` does not say which cause applied and writes nothing to `error_log`.

A permission that the caller lacks is a separate case and gives `403` (section 7.1).

### 11.3 No Silent Degradation

ROAD must not silently downgrade an authenticated request to anonymous processing if session-context setup fails.

---

## 12. Interaction with Authorisation

### 12.1 First Gate: ORDS Privileges

ORDS privilege enforcement remains the first authorisation gate for protected endpoints.

### 12.2 Second Gate: Application Rules

Once session context is established, business PL/SQL may use it for:

- row filtering
- business rule checks
- audit attribution
- optional VPD integration

Business packages check permissions with `road_ctx_pkg.require_permission`. A principal needs both the permission that ORDS checks to reach the endpoint and the permission that the package checks for the action. `ords-security-configuration-v1.md` section 6.2 has an example.

### 12.3 VPD in v1

VPD is optional, and road-kit ships no VPD policies. An application that adds one should read the context through `road_ctx_pkg`, and its policy function must return a predicate that matches no rows, such as `1=0`, when no context is established.

---

## 13. Implementation Status by Provider

| Profile | Session context in road-kit |
|---|---|
| `ords_local_jwt_scaffold` | Built. The endpoint and PL/SQL test suites cover it |
| `external_oidc` | The same code, which reads the issuer from the schema's JWT profile. Not tested against a live provider |
| `ords_oauth` | Not built. This profile has no JWT profile in the schema, so `begin_request` cannot find an issuer and refuses every request |
| Database users | `begin_database_request` is built. The application writes the wrapper (section 9.5) |

A deployment that sets JWT trust at pool level only, without a schema-level profile, is refused for the same reason as `ords_oauth`.

---

## 14. Open Questions

These earlier questions are settled by the implementation:

- ORDS provides the token's subject in `:current_user`, and `begin_request` relies on nothing else from the request.
- The namespace and accessors are standard (sections 6, 7.1 and 9.2).
- Permissions are loaded into the context at the start of the request. Token scope is not.
- The handler hands over to business code after `begin_request` returns true.

These remain open:

1. How should `ords_oauth` clients map to principals?
2. Should road-kit supply a standard VPD pattern?
3. Should `error_log` record the principal, and should a request have a correlation id?

---

## 15. What This Spec Does Not Cover

- JWT issuance or login flows (see `authentication-spec-v1.md`)
- ORDS privilege and trust configuration (see `ords-security-configuration-v1.md`)
- frontend auth state management (see `react-project-structure-conventions-v1.md`)
- external identity-provider setup

---

## 16. Version History

| Version | Date | Notes |
|---|---|---|
| 1.0 | 2026-04-21 | Initial contract-first draft based on reviewed auth source implementations; implementation details remain partially open |
| 1.1 | 2026-12-26 | Describes the built implementation in `road_ctx_pkg`. Provenance and sections 2, 6, 7.1, 9, 11, 13 and 14 rewritten. Sections 9.5 (database users) and 9.6 (creating principals at first sign-in) added. A failure to establish the context is a 401 |
