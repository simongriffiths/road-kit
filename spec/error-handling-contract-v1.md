# Error Handling Contract
**Version:** 2.2  
**Status:** Approved

**Changed in 2.2** (29 December 2026): section 5.3 adds audit rows that could not be written to what
is logged.

**Changed in 2.1** (26 December 2026): section 6 describes the client as built, without a global
notification system. Section 4.1 states which handlers map `-8601`. Sections 3.2, 4.4 and 4.5 add
the rules for hidden records, idempotent replay, failed decision records and a missing contract.
Section 6.5 covers a 401 received without a token.

**Changed in 2.0:** a business rule that rejects a proposal is no longer an error. It returns HTTP 200
with a structured outcome and a decision record. HTTP 422 is no longer used. The error code
mapping in section 4.1 now matches `error_api`.

---

## 1. Purpose

This document defines how errors flow from Oracle through ORDS to the React client. It covers server-side error classification, logging, response emission, and client-side handling conventions. It is the complement to the ORDS API Design Standards — that spec defines error response *shape*, this spec defines error *behaviour*.

---

## 2. Core Principles

1. **Errors are first-class.** Every layer must handle errors explicitly. Silent failures are not permitted.
2. **Known errors are informative.** Validation, permission and lookup errors surface a safe, human-readable message.
3. **A business decision is not an error.** When a governed action's decision code runs and rejects a proposal, the rejection is a result, returned with HTTP 200 (section 3.2).
4. **Unknown errors are opaque to the client.** Unexpected server errors return a generic message. Detail goes to the error log, not the response.
5. **The client never parses ORA- codes.** HTTP status is the primary signal. The `error` field is the secondary signal. Raw Oracle error codes are for diagnostics only.
6. **Logging is non-blocking.** Error log writes use autonomous transactions and must never cause a secondary failure.

---

## 3. Error Classification

Every response falls into one of three classes. The dividing line is whether the decision code of a governed action ran. This follows section 5.4 of the Governed Surface Contract definition.

| Class | When it applies | HTTP | Section |
|---|---|---|---|
| The system failed | No decision could be reached | 5xx, or no response | 3.3 |
| The call was wrong | The request was stopped before any decision code ran | 4xx | 3.1 |
| The business decided | The decision code ran and accepted or rejected the proposal | 200 | 3.2 |

### 3.1 Known Errors (4xx): the call was wrong

Errors that are anticipated, have a defined cause, and can produce a safe message for the client.

| HTTP Status | Meaning | Example |
|---|---|---|
| 400 | Invalid input or malformed request | Missing required parameter |
| 401 | Unauthenticated | JWT missing or expired |
| 403 | Insufficient privilege | User lacks the permission the endpoint requires |
| 404 | Resource not found, on a read | Customer id does not exist |
| 409 | Stale write on an endpoint that is not a governed action | Read token older than the record |

A permission that depends only on the principal, and not on the state of any record, may be checked before the decision code runs; failing it is a 403. A rule that depends on state is a business decision (section 3.2), even when it is about access.

For known errors:
- The `message` field is safe to display to the end user
- The `error` code is machine-readable and stable
- No stack trace or internal detail is included in the response

### 3.2 Business Decisions (200)

A governed action decides a proposal: it re-reads current state, tests its rules, and either applies the change or refuses it. Both answers are results, and both return HTTP 200 with an **outcome**:

```json
{
  "contract_version": "1.0.0",
  "decision": "rejected",
  "rejections": [
    {
      "rule_id": "ITEM_ALREADY_CLAIMED",
      "message": "Another principal holds a claim on this item until 11:42.",
      "retryable": true,
      "ids": [42]
    }
  ],
  "audit_id": 91878
}
```

An accepted outcome carries `"decision": "accepted"` and a `result` object instead of `rejections`. Every outcome carries `contract_version` and `audit_id`, the id of the decision record.

Each rejection has a stable `rule_id`, a `message` safe to show, `retryable`, and where disclosure is permitted the `ids` of the records involved. `retryable: true` means the same proposal could succeed later, or after the consumer re-reads state. Examples of business decisions: a stale read token on a governed action, a lock held by someone else, a state transition that is not allowed, a caller who is no longer a contributor.

Every decision is recorded in `road_decisions`. An accepted decision is recorded in the same transaction as the change. A rejected decision rolls back its changes and is recorded in an autonomous transaction, so the record survives the rollback. See section 4.4.

A record that is hidden from the caller gets the same answer as a record that does not exist. Otherwise the difference would tell the caller that the hidden record exists.

| Request | Answer for a missing or hidden record |
|---|---|
| A view | 404 `NOT_FOUND`, with the same message in both cases |
| A governed action | 200 with a rejection, `retryable: false`, and no `ids` |

`road_surface_api.record_not_found` builds the rejection. The action supplies the rule id, such as `TODO_NOT_FOUND`. In the demo, `demo_todo_api` gives this answer for a todo that is missing, deleted or on a list that is not the caller's. Each package has to apply the rule itself; no script checks it.

### 3.3 Unknown Errors (5xx)

Errors that are not anticipated — unexpected exceptions, unhandled ORA- codes, infrastructure failures.

| HTTP Status | Meaning |
|---|---|
| 500 | Unexpected server error |

For unknown errors:
- The response message is always generic: `"An unexpected error occurred"`
- Full detail (SQLERRM, SQLCODE, backtrace) is written to the error log
- No internal detail is exposed in the response

---

## 4. Server-Side Error Handling

### 4.1 Package Error Convention

All packages must use `raise_application_error` for known errors (section 3.1), using the reserved range `-20000` to `-20999`. Business rejections are never raised (section 4.4).

`error_api` holds the fixed mapping. Each code is listed explicitly:

| Code | `error` | HTTP | Raised by |
|---|---|---|---|
| `-20001` | `VALIDATION_ERROR` | 400 | Packages, for malformed input |
| `-20004` | `NOT_FOUND` | 404 | Packages, for an unknown resource on a read |
| `-20009` | `CONFLICT` | 409 | Packages, for a stale write on an endpoint that is not a governed action |
| `-20403` | `FORBIDDEN` | 403 | `road_ctx_pkg.require_permission` and `require_role` (`road_ctx_pkg.c_forbidden`) |
| `-8601` | `FORBIDDEN` | 403 | A SQL assertion violation, as defence in depth. Reached from two handlers only; see below |

`-20002` and `-20003` are not used. `-20003` mapped a business rule to 422 before version 2.0. Any code in the reserved range that is not in this table is treated as a coding mistake: it is logged to `error_log` and returned as a 500.

`-8601` is outside the reserved range, so the handler pattern in section 4.3 does not send it to `handle_known`. Neither does `road_surface_api.fail`. Both log it and return 500. Only the two hand-written `admin` handlers that attach and detach a role's permissions test for `-8601` as well, and they return 403. `road_admin_api` checks the same rule first and raises `-20403`, so a request is not expected to reach the assertion. The 403 for `-8601` has not been tested over HTTP. A new handler whose package can violate an assertion must add the same test, or its callers get a 500.

Packages raise known errors explicitly:

```sql
c_not_found constant number := -20004;

if l_count = 0 then
  raise_application_error(c_not_found, 'Customer with id ' || p_id || ' not found');
end if;
```

### 4.2 Error Mapping Package

A shared utility package `error_api` must be responsible for:

- Mapping `raise_application_error` codes to HTTP status codes
- Constructing the standard JSON error response
- Writing to the error log for unknown errors

```sql
-- error_api.pks
procedure handle_known(
  p_sqlcode     in number,
  p_sqlerrm     in varchar2,
  p_status_code out number,
  p_response    out clob
);

procedure handle_unknown(
  p_sqlerrm     in varchar2,
  p_backtrace   in varchar2,
  p_context     in varchar2 default null,
  p_status_code out number,
  p_response    out clob,
  p_sqlcode     in number   default null
);
```

`p_sqlcode` is the error number to write to `error_log`. The body from `handle_unknown` has only `error` (`INTERNAL_ERROR`) and `message`.

### 4.3 Handler Exception Pattern

Every hand-written ORDS handler must follow this exception structure. Generated handlers call `road_surface_api.fail`, which does the same work (section 4.5).

```sql
declare
  l_response    clob;
  l_status_code number;
begin
  <package_name>.<procedure>(
    p_param       => :<bind>,
    p_status_code => l_status_code,
    p_response    => l_response
  );
  owa_util.status_line(l_status_code);
  htp.p(l_response);
exception
  when others then
    if sqlcode between -20999 and -20000 then
      error_api.handle_known(
        p_sqlcode     => sqlcode,
        p_sqlerrm     => sqlerrm,
        p_status_code => l_status_code,
        p_response    => l_response
      );
    else
      error_api.handle_unknown(
        p_sqlerrm     => sqlerrm,
        p_backtrace   => dbms_utility.format_error_backtrace,
        p_context     => '<module>.<handler>',
        p_status_code => l_status_code,
        p_response    => l_response
      );
    end if;
    owa_util.status_line(l_status_code);
    htp.p(l_response);
end;
```

### 4.4 Governed Actions Return Outcomes

A governed action's package function returns its outcome as JSON. It does not raise for a business rejection. `road_decision_api` writes the decision record and builds the outcome, so every action returns the same shape:

| Call | Transaction | Returns |
|---|---|---|
| `road_decision_api.accept` | The caller's | An accepted outcome |
| `road_decision_api.reject` | Autonomous. The caller rolls back its own changes first | A rejected outcome |
| `road_decision_api.reject_undisclosed` | Autonomous | An accepted outcome, while the record holds the true rejection. Only for an action whose contract declares a non-disclosing outcome |
| `road_decision_api.prior_outcome` | Read only | The earlier outcome for a repeated idempotency key, or null |

The handler sends the outcome with status 200. Its exception block is unchanged and still handles wrong calls and unknown errors:

```sql
declare
  l_outcome     json;
  l_response    clob;
  l_status_code number;
begin
  l_outcome := item_api.request_claim(json(:body_text));
  owa_util.status_line(200);
  htp.p(json_serialize(l_outcome));
exception
  when others then
    -- as section 4.3
end;
```

The package specification of `road_decision_api` shows the full decision procedure, including idempotent replay and the race between two copies of one proposal.

**Replay.** `prior_outcome` looks for an earlier decision with the same action, principal and idempotency key. By default it returns accepted decisions only, so a rejected proposal does not use up its key and can be sent again. With `p_replay_rejections => true` it returns the latest decision of either kind. The contract declares which applies, in `request.idempotency.replays`.

**Two copies at once.** The unique index `road_decisions_idempotency_ux` allows one accepted row for each action, principal and key. The second copy's `accept` raises `dup_val_on_index`. The action must catch it, roll back to its savepoint and return `prior_outcome`, so both callers get the same answer.

**A rejection that cannot be recorded.** `reject` raises if it cannot write its record, and the handler returns 500. An error log write behaves differently: it ignores its own failure (section 5.2).

**Principal.** `road_decision_api` takes the principal from `road_ctx_pkg`, never from a parameter. It is null for a public action. All callers of a public action share one key space.

**Misuse.** `road_decision_api` raises `-20090` when it is called wrongly, for example with a rejection that has no `rule_id`. That code is not in the mapping, so it is logged and returned as a 500.

**Retention.** The framework never purges `road_decisions`. The rows are also the idempotency store. An application that deletes old rows ends replay for the keys they hold, and must state its retention in the contract.

### 4.5 The Contract Version on Every Body

An application that publishes a Governed Surface Contract states its version in every response body, errors included (definition section 5.5). The handler does not do this itself: `road_surface_api.respond` and `road_surface_api.fail` do it for every handler.

| Response | Where the version comes from |
|---|---|
| Accepted or rejected outcome | `road_surface_api.accept` and `reject` pass it to `road_decision_api` |
| View | `road_surface_api.envelope` adds `contract_version`, `as_at` and `scope` |
| 400, 403, 404, 409 and 5xx | `road_surface_api.fail` calls `error_api` as section 4.3 describes, then adds `contract_version` to the body it returns |
| 401 | `road_surface_api.unauthorized` |
| `Accept-Version` with another major version | `road_surface_api.version_ok` answers 400 `VERSION_MISMATCH` |

The version is read from `road_contract`, the table `GET /contract/` serves, so `GET /contract/` and every response all state the version that was loaded. `test/contract/check-contract-coverage.mjs` compares it with the contract file. The body from `error_api` has `error` and `message`, and `ora_code` for a known error. A body that is not a JSON object is returned as it was.

When no contract has been loaded, `GET /contract/` returns 404 `NOT_FOUND`. Other responses carry the constant `road_surface_api.c_framework_version` as their version.

`road_surface_api.fail` also returns 400 `VALIDATION_ERROR` when the request body is not valid JSON (`-40441`, `-40587` or `-40834`). The pattern in section 4.3 returns 500 for these codes.

The `admin`, `auth` and `api-auth` endpoints are outside the surface. Their responses need not carry a contract version.

---

## 5. Error Log

### 5.1 Table Definition

```sql
create table error_log (
  id            number         generated always as identity primary key,
  error_time    timestamp      default systimestamp not null,
  sqlcode       number,
  sqlerrm       varchar2(4000),
  backtrace     clob,
  context       varchar2(500),
  session_user  varchar2(128)  default sys_context('userenv','session_user')
);
```

### 5.2 Write Convention

All writes to `error_log` must use an autonomous transaction so that a logging failure cannot cause a rollback of the main transaction, and so that the log entry is committed even if the main transaction rolls back:

```sql
procedure write_error_log(
  p_sqlcode   in number,
  p_sqlerrm   in varchar2,
  p_backtrace in varchar2,
  p_context   in varchar2
) is
  pragma autonomous_transaction;
begin
  insert into error_log (sqlcode, sqlerrm, backtrace, context)
  values (p_sqlcode, p_sqlerrm, p_backtrace, p_context);
  commit;
exception
  when others then
    null; -- logging must never cause a secondary failure
end;
```

### 5.3 What Is Logged

Unknown errors (5xx) always log:

- `sqlcode`
- `sqlerrm`
- `dbms_utility.format_error_backtrace`
- Handler context string (module + handler name)
- Session user

`road_audit_api.log_admin_action` logs the same details when it cannot write its audit row. The
context string names the principal, the record, the outcome and the endpoint. The error is not raised,
so the caller's operation continues and no 500 is returned.

Known errors (4xx) are not logged to `error_log`. They are expected conditions.

Business decisions (200) are not logged to `error_log` either. They are recorded in `road_decisions` (section 4.4).

---

## 6. Client-Side Error Handling

### 6.1 Central Fetch Wrapper

All ORDS API calls must be made through a central fetch wrapper. In the demo it is `apiRequest` in `hello_world/src/api/client.ts`. The wrapper is responsible for:

- Sending the bearer token, when there is one, and the `Accept-Version` header
- Detecting non-2xx HTTP responses and throwing a typed error (section 6.4)
- Returning a 200 outcome to the caller unchanged, whether its `decision` is `accepted` or `rejected`
- Parsing the JSON error body
- Handling a 401 (section 6.5)

The wrapper does not display anything. road-kit has no global error notification system. The hook or page that made the call catches the error and shows a notice where the person was working. `hello_world/src/hooks/useTodos.ts` is the example.

A rejected outcome is not an API failure. The component that made the proposal shows each rejection's `message` where the user acted, and decides what to offer next from `retryable` or the `rule_id`. The wrapper must not turn a rejected outcome into an error.

### 6.2 Error Classification on the Client

This is what the todo page does. Other pages may word their notices differently.

| Condition | Classification | UI Behaviour |
|---|---|---|
| 200, `decision: rejected` | Business decision | Inline notice with the rejection messages. For `STALE_TOKEN`, the list reloads and the person's edit stays in the form |
| 400 | Known, validation | Inline notice, show `message` |
| 401 | Authentication | Redirect to login, when a token was sent (section 6.5) |
| 403 | Authorisation | Inline notice, generic "not allowed" text |
| 404, 409 | Known | Inline notice, generic message |
| 500 | Unknown server error | Inline notice, generic message |
| Network failure / no response | Network error | Inline notice, the same generic message |

After a failed create, the page keeps the idempotency key and sends it again on the next attempt. It makes a new key once a create is accepted. If the first attempt did succeed and only its answer was lost, the second attempt returns the earlier outcome and creates nothing.

### 6.3 Notification Components

**Inline notice**

Used for errors and rejections. It appears on the page that made the call, beside what it concerns: under the form, or in the row. A failed read, or an answer about a row that is no longer shown, appears at the top of the page. It shows the server's `message` only for a 400 or a rejection, and generic text otherwise.

**Toast**

`AppShell` mounts one `Toaster` in the bottom right corner. Below 768 pixels the toasts appear above the tab bar. The framework uses it for the result of copying text to the clipboard. The todo pages also use it to offer Undo after a todo is completed or reopened. API errors do not go to it.

### 6.4 Fetch Wrapper Contract

The fetch wrapper must:

- Accept a path relative to the ORDS base URL, and the same options as `fetch`
- Return the parsed response body on success
- Throw a typed error object on failure containing: `status`, `error`, `message`
- Never return a response object directly to the caller
- Handle JSON parse failures on error responses gracefully (fall back to the error `HTTP_ERROR` and a message that gives the status)

A network failure does not produce this typed error. The error from `fetch` reaches the caller unchanged, so a caller must check the type before it reads `status`.

Example typed error:

```typescript
interface ApiError {
  status: number;
  error: string;
  message: string;
}
```

### 6.5 401 Handling

On a 401 response to a request that carried a token:

- The fetch wrapper must clear the stored JWT
- Redirect to the login page
- Not show a notice, because the redirect tells the person what happened

It still throws the typed error after starting the redirect.

A 401 to a request without a token is a failed sign-in. The wrapper throws the typed error and leaves the page where it is, so the sign-in page can show the failure.

---

## 7. Error Scenarios Reference

| Scenario | Oracle | ORDS Handler | HTTP Status | Client Behaviour |
|---|---|---|---|---|
| Validation failure | `raise_application_error(-20001, ...)` | `handle_known` | 400 | Inline notice with message |
| Business rule rejects a proposal | `road_decision_api.reject` returns an outcome | Normal return | 200 | Proposing component shows the rejections |
| Record not found on a read | `raise_application_error(-20004, ...)` | `handle_known` | 404 | Inline notice, generic message |
| Unexpected ORA- error | Unhandled exception | `handle_unknown` + log | 500 | Inline notice, generic message |
| JWT expired | Auth middleware | ORDS 401 | 401 | Redirect to login |
| Network timeout | — | — | None | Inline notice, generic message |

---

## 8. What This Spec Does Not Cover

- JWT validation and authentication flow (see `authentication-spec-v1.md`)
- Specific error codes per package (defined in each package spec)
- Frontend component implementation details (see `react-project-structure-conventions-v1.md`)
- ORDS privilege errors (see `ords-security-configuration-v1.md`)
