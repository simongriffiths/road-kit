# Automated Testing Strategy
**Version:** 1.0  
**Status:** Approved

---

## 1. Purpose

This document defines the automated testing strategy for applications built on this framework. It covers PL/SQL tests, contract checks, HTTP endpoint tests, browser tests and agent tests, all of which exist in road-kit. It also gives a design for React component tests, which road-kit does not have (Section 5).

---

## 2. Testing Layers

| Layer | Tool | What It Tests | When It Runs |
|---|---|---|---|
| Offline checks | Node and bash | Contracts, generated files, handler coverage, UI build | Before every deploy |
| SQL smoke test | SQLcl | The health package answers | After every deploy |
| PL/SQL tests | SQLcl + `*_test` packages | Package behaviour, business logic | After every deploy |
| Contract coverage | Node + SQLcl | Deployed routes and the contract agree | After every deploy |
| HTTP endpoint tests | curl + bash | ORDS wiring, HTTP status, response shape | After every deploy |
| Browser smoke tests | Playwright | Password sign-in and passkeys in the deployed application | After every deploy |
| Agent tests | Node + Playwright | Agents, API keys, the API surface, `road-cli`, and the agent and todo pages | After every deploy |
| React component tests | Vitest + React Testing Library | Component rendering, interactions | Not present in road-kit |

No tool runs these suites automatically. The "When It Runs" column is a convention.

---

## 3. SQL Tests

SQL-level testing is defined in the SQL Runner Framework Specification. Key points for reference:

- The smoke test is `test/smoke/00_smoke.sql`
- Behavioural tests are PL/SQL packages named `<object_name>_test`, each with a `run_all` procedure and its own assertion procedures
- `test/plsql/run-framework-tests.sql` runs every suite, including the demo's, so the demo must be installed
- All SQL tests run via `run-sql.sh`
- `deploy/test/00_test_setup.sql` is an empty place for objects that only tests need

```bash
bin/run-sql.sh --env dev --script test/smoke/00_smoke.sql
bin/run-sql.sh --env dev --script test/plsql/run-framework-tests.sql
```

SQL tests are the primary test layer for business logic.

A new suite must be added to `run-framework-tests.sql` by hand.

---

## 4. HTTP Endpoint Tests

### 4.1 Purpose

HTTP endpoint tests verify that ORDS modules are correctly wired — that the right packages are called, the right HTTP status codes are returned, and responses conform to the API Design Standards. These tests catch failures that SQL tests cannot: missing privileges, incorrect handler bindings, misconfigured modules.

### 4.2 Tool

curl with bash. Endpoint tests follow the same conventions as the SQL runner framework — bash scripts, explicit ordering, logged output, non-zero exit on failure.

### 4.3 Directory Structure

```
test/
  endpoint/
    <resource>.endpoint.sh     ← per-resource endpoint tests
    00_endpoint.sh             ← master orchestration script
```

### 4.4 Test Script Contract

Every endpoint test script must:

- Use `set -euo pipefail`
- Print `[TEST]`, `[PASS]`, `[FAIL]` markers consistent with the SQL test output format
- Exit non-zero on any assertion failure
- Clean up any test data created during the run

### 4.5 Assertion Helper

`bin/assert-http.sh` defines the shared assertion helpers. `assert_body_contains` checks the response body, and `assert_http` checks the status:

```bash
# Usage: assert_http <description> <expected_status> <actual_status> <response_body>
assert_http() {
  local description="$1"
  local expected="$2"
  local actual="$3"
  local body="$4"

  echo "[TEST] ${description}"
  if [ "${actual}" -eq "${expected}" ]; then
    echo "[PASS] HTTP ${actual}"
  else
    echo "[FAIL] Expected HTTP ${expected}, got HTTP ${actual}" >&2
    echo "[FAIL] Response: ${body}" >&2
    exit 1
  fi
}
```

### 4.6 curl Conventions

All curl calls must:

- Use `-s` (silent — no progress output)
- Use `-w "%{http_code}"` to capture the HTTP status code separately from the body
- Include the `Authorization: Bearer <token>` header for protected endpoints
- Set `Content-Type: application/json` for POST/PUT/PATCH requests
- Use `-o` to write the response body to a temp file for inspection

Standard pattern:

```bash
RESPONSE_FILE=$(mktemp)
STATUS=$(curl -s -w "%{http_code}" \
  -H "Authorization: Bearer ${TEST_TOKEN}" \
  -o "${RESPONSE_FILE}" \
  "${ORDS_BASE_URL}/customers/")
BODY=$(cat "${RESPONSE_FILE}")
rm "${RESPONSE_FILE}"

assert_http "GET /customers/ returns 200" 200 "${STATUS}" "${BODY}"
```

### 4.7 Test Token

Endpoint tests require a valid JWT for protected endpoints. The test token must be:

- Obtained via the auth endpoint at the start of the test run
- Stored in a `TEST_TOKEN` variable
- Not hardcoded or committed to source control

`bin/run-endpoint-tests.sh` does this. No test password is stored, and none has to be set before a run. The script creates these users for one run, using `bin/test-principals.sh`:

| User | Purpose |
|---|---|
| `TEST_ENDPOINT_ADMIN` | Administrator with a random password. The suite signs in as this user through `bin/get-test-token.sh` |
| `TEST_ENDPOINT_USER` | User with only the default role, for the tests that expect 403 |

The script removes both users, and everything they created, when it exits. If a run is killed before that, the next run removes what is left of the administrator first.

`bin/get-test-token.sh` can also create a token directly in the database with a chosen scope, issuer, audience or lifetime. The suite uses this for the tests that expect a refusal.

### 4.8 What to Test Per Endpoint

Every endpoint must have tests covering at minimum:

| Test Case | Expected Status |
|---|---|
| Happy path — valid request | 200 / 201 |
| Missing required parameter | 400 |
| Resource not found | 404 |
| Unauthenticated (no token) | 401 |
| Response shape includes required fields | 200 |

Additional test cases for permission checks (403) where applicable.

A governed action also needs, for each rejection it declares, a test that the response is 200 with `decision` `rejected` and the expected `rule_id`, and that nothing changed. One test should confirm that the rejection's decision record exists after the request, read from a separate session. See `error-handling-contract-v1.md` section 3.2.

### 4.9 Running Endpoint Tests

```bash
bin/run-endpoint-tests.sh --env dev
```

The script needs `ROAD_ORDS_HOST` in the shell, so load `config/local.env` first. The deployment must use the `ords_local_jwt_scaffold` profile, and the demo must be installed.

This script:

1. Creates the test users and obtains tokens (Section 4.7)
2. Runs `bin/check-handler-coverage.sh`, which checks in the source that every ORDS handler sets or clears the session context
3. Runs `test/endpoint/00_endpoint.sh`
4. Logs output to `logs/<env>/runs/<timestamp>_endpoint_tests_<pid>.log`
5. Removes the test users
6. Returns non-zero on any failure

The suite turns password sign-in off for a short time while it tests that setting. Do not run it at the same time as the browser smoke tests, or while a person is using the application. Nothing in the scripts prevents this.

### 4.10 Master Orchestration

`test/endpoint/00_endpoint.sh` references all resource endpoint tests in explicit order. A new test file must be added to it by hand. For example:

```bash
source bin/assert-http.sh

echo "[INFO] Starting endpoint tests"

bash test/endpoint/customers.endpoint.sh
bash test/endpoint/order_items.endpoint.sh

echo "[INFO] Endpoint tests complete"
```

---

## 5. React Component Tests

**Status: not present in road-kit.** `package.json` has no Vitest dependency and no `test` or `test:ci` script, and there are no component test files. This section is a design for an application that adds them. The browser tests in Section 8 cover the deployed pages.

### 5.1 Purpose

Component tests verify that React components render correctly and respond to user interactions as expected. They run against a local Vite build — not against ADB ORDS — and need no database.

### 5.2 Tool

Vitest + React Testing Library.

Vitest is the natural choice for Vite-based React projects — it shares the same config and transformation pipeline.

### 5.3 Local Test Server

The test runner starts its own local Vite server. That server:

- Runs only during test execution
- Is started and stopped by the test runner
- Does not require ADB connectivity — API calls are mocked

### 5.4 Directory Structure

Component tests live alongside their components:

```
src/
  components/
    common/
      Toast.tsx
      Toast.test.tsx
    <feature>/
      <Component>.tsx
      <Component>.test.tsx
  hooks/
    useCustomers.ts
    useCustomers.test.ts
```

### 5.5 Mocking ORDS API Calls

Component tests must not make real HTTP calls to ORDS. All API calls must be mocked at the module level:

```typescript
// Mock the API module
vi.mock('../api/customers', () => ({
  getCustomers: vi.fn().mockResolvedValue({
    items: [{ id: 1, name: 'Acme Ltd' }],
    hasMore: false,
    limit: 25,
    offset: 0,
    count: 1
  })
}));
```

The real ORDS responses are tested by the HTTP endpoint tests. Component tests verify rendering and interaction only.

### 5.6 What to Test Per Component

| Test Type | What to Assert |
|---|---|
| Render | Component renders without error |
| Loading state | Loading indicator shown while data is fetching |
| Data display | Correct data rendered when API resolves |
| Empty state | Correct empty state rendered when items is `[]` |
| User interaction | Click/input handlers call the correct functions |
| Error state | Error display when API rejects (where applicable) |

### 5.7 Running Component Tests

```bash
cd <app_name>
npm test
```

Or for CI:

```bash
npm run test:ci   # runs once, no watch mode, exits with code
```

When component tests are added, `package.json` must define both `test` (watch mode) and `test:ci` (single run) scripts.

---

## 6. Test Execution Order

Run the suites one at a time, in this order. The offline checks need no database, and one script runs them
all:

```bash
bin/run-offline-checks.sh
```

It checks the shell scripts' syntax, the contract, the generated files and the handler coverage. It then runs
the offline tests and builds the user interface. GitHub Actions runs the same script on every push and pull
request (`.github/workflows/checks.yml`), with no database and no secrets.

The remaining suites run against a deployed environment that has the demo:

```bash
source config/local.env
bin/run-sql.sh --env <env> --script test/smoke/00_smoke.sql
bin/run-sql.sh --env <env> --script test/plsql/run-framework-tests.sql
node test/contract/check-contract-coverage.mjs --env <env>
bin/run-endpoint-tests.sh --env <env>
bin/run-browser-smoke.sh --env <env>
bin/run-agent-tests.sh --env <env>
```

All steps must pass before a deployment is considered successful. Stop at the first non-zero exit. No script runs the whole sequence (see `cicd-pipeline-v1.md` Section 5).

---

## 7. What This Spec Does Not Cover

- Browser tests of complete user journeys, beyond the smoke tests in Section 8
- Performance or load testing (out of scope for v1)
- Test data management beyond existing `95_data.sql` conventions
- CI pipeline orchestration (see CI/CD Pipeline Spec)

---

## 8. Browser and Agent Tests

### 8.1 Browser Smoke Tests

```bash
source config/local.env
bin/run-browser-smoke.sh --env dev
```

The script runs the Playwright tests `login.smoke.spec.ts` and `passkeys.smoke.spec.ts` from `hello_world/e2e/` against the deployed application. It creates `TEST_ENDPOINT_ADMIN` with a random password for the run. When passkeys are on, it also creates `TEST_PASSKEY_BROWSER` with a setup link. When they are off, the passkey tests are skipped. It removes both users when it exits, and writes the output to `logs/<env>/runs/<timestamp>_browser_smoke_<pid>.log`.

Playwright needs a browser. The scripts look for it in `.playwright-browsers/` in the project root unless `PLAYWRIGHT_BROWSERS_PATH` names another folder. From the project root, install one with:

```bash
(cd hello_world && PLAYWRIGHT_BROWSERS_PATH=../.playwright-browsers npx playwright install chromium)
```

The endpoint tests and the browser tests both create `TEST_ENDPOINT_ADMIN`, and each removes it on exit. This is a second reason to run them one after the other (Section 4.9).

### 8.2 Agent Tests

```bash
bin/run-agent-tests.sh --env dev
```

The script reads `config/local.env` itself and needs the demo. `test/agents/10_setup.sql` creates the test users: `TEST_AGENT_OWNER`, `TEST_AGENT_OTHER` and `TEST_AGENT_ADMIN`, an administrator. The tests never act as a real user such as `ADMIN`, because their decisions would stay in that user's activity. The script then creates short-lived tokens, runs the agent, activity, API surface and `road-cli` tests in `test/agents/`, and runs the browser tests for the agent page, the todo page, the activity page and the application shell. `test/agents/90_cleanup.sql` removes the test users when the script exits.

### 8.3 Skill Acceptance Test

`bin/run-skill-acceptance.sh --env dev` starts a Claude Code session that uses the generated skill to work with todos, and checks the result through the API. Each run uses a paid model session, so it is not part of the sequence in Section 6.
