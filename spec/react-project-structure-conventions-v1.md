# React Project Structure & Conventions
**Version:** 1.2  
**Status:** Approved

---

## 1. Purpose

This document defines the standard structure and conventions for every React application in this framework. It ensures that all apps are consistent enough that a developer familiar with one can navigate any other.

The reference application is `hello_world`. This document describes the patterns as that application implements them. Few of these rules have an automated check. The text says so where there is one.

---

## 2. Core Principles

1. **Consistency over cleverness.** Every app follows the same structure. Deviations require justification.
2. **Simple state management.** Use the simplest state mechanism that works. Avoid framework overhead until it is genuinely needed.
3. **Thin components.** Components handle rendering and user interaction. Business logic and API calls belong in hooks and services.
4. **Two places call `fetch`.** Calls to the application API go through `src/api/client.ts`. The public sign-in calls go through `src/api/auth.ts`. No component or hook calls `fetch` directly.
5. **Copy per app in v1.** Shared utilities are copied into each app. The interface is standardised so copies remain consistent.

---

## 3. Technology Baseline

| Concern | Decision |
|---|---|
| Framework | React (pure client-side, no SSR) |
| Language | TypeScript |
| Build tool | Vite |
| Component library | shadcn/ui, copied into `src/components/ui/`, on Base UI |
| Styling | Tailwind CSS, with the tokens in `ui-theme-and-shell-v1.md` |
| Icons | lucide-react |
| API calls | Central wrapper around the browser's `fetch`, with no library |
| State management | Local state and hooks. No global state library or application-wide context |
| Routing | React Router |
| Browser tests | Playwright, with axe for accessibility |

---

## 4. Directory Structure

Every app follows this structure:

```
<app-name>/
  e2e/
    <feature>.smoke.spec.ts   ← Playwright tests
  scripts/
    validate-build.mjs        ← checks URL use before and after a build
    check-theme-tokens.mjs    ← checks colours and contrast
  src/
    api/
      client.ts               ← fetch wrapper for the application API
      auth.ts                 ← public sign-in calls
      <resource>.ts           ← per-resource API functions and types
    components/
      RequireAuth.tsx         ← guard for signed-in routes
      road/                   ← app shell and shared components, from road-kit
      ui/                     ← shadcn/ui source
      <feature>/              ← feature-specific components
    config/
      app.ts                  ← name, layout and navigation
      runtime.ts              ← build-time variables and API version
    hooks/
      use<Resource>.ts        ← data hooks
    lib/
      utils.ts                ← helper that shadcn/ui expects
    pages/
      <PageName>Page.tsx      ← page components (one per route)
    types/
      api.ts                  ← shared API response and error types
    utils/
      auth.ts                 ← token storage
      outcome.ts              ← reads governed outcomes
    brand.css                 ← the app's own look
    tokens.css                ← shared tokens
    theme.css                 ← Tailwind and shadcn/ui mapping
    main.tsx
    router.tsx
  .env.development
  .env.test
  .env.production
  index.html
  components.json
  playwright.config.ts
  vite.config.ts
  tsconfig.json
  package.json
```

`ui-theme-and-shell-v1.md` says which of these files an app edits and which it keeps identical to road-kit's.

---

## 5. Environment Variables

### 5.1 Required Variables

Every app must define these variables in `.env.development`, `.env.test`, and `.env.production`:

```text
VITE_APP_NAME=<app_name>
VITE_UI_BASE_PATH=<ui_base_path>
VITE_ORDS_BASE_URL=https://<host>/ords/<api_base_path>/api/v1
```

### 5.2 Rules

- All environment variables exposed to the client must be prefixed `VITE_`
- Never put credentials, secrets, or JWT signing keys in environment variables
- `.env.development`, `.env.test`, and `.env.production` are committed to source control — they contain only non-sensitive configuration
- `<host>` may be left as it is in `VITE_ORDS_BASE_URL`. `src/config/runtime.ts` replaces it with the address the page was loaded from, so the same build works on any host
- `VITE_APP_NAME` must be derived from the repo-root `road.config` `APP_NAME` value so frontend routing and deployment identity match

### 5.3 Usage

- `VITE_APP_NAME` defines the application identity used in deployed UI paths
- `VITE_UI_BASE_PATH` defines the public ORDS UI path segment used to host the SPA, for example `road-ui`
- The deployed UI base URL is therefore `https://<host>/ords/<ui_base_path>/ui/<app_name>/`
- The three `VITE_` variables are read only in `src/config/runtime.ts`, which exports `APP_NAME`, `UI_BASE_PATH`, `ROUTER_BASENAME`, `getOrdsBaseUrl()` and `getAuthBaseUrl()`. Everything else imports from there
- `scripts/validate-build.mjs` fails the build if another file reads `VITE_ORDS_BASE_URL`. For the other two variables this is a convention
- `client.ts` reads Vite's own `BASE_URL` to go to the sign-in page. `vite.config.ts` reads the variables through Vite's `loadEnv`

---

## 6. API Client

### 6.1 Location

```
src/api/client.ts
```

### 6.2 Responsibilities

The API client is the single point of contact with the protected application API. It must:

- Construct the full URL from `getOrdsBaseUrl()` and the given path
- Send `Accept-Version` on every request, with the contract's major version from `API_VERSION` in `src/config/runtime.ts`. An API with another major version answers 400 `VERSION_MISMATCH`
- Attach the JWT `Authorization: Bearer <token>` header on every request where a token exists
- Parse JSON response bodies, and treat a body that is not JSON as empty
- On a 401 to a request that carried a token, clear the token and go to the sign-in page
- Throw a typed `ApiError` for every non-2xx response

It does not display errors. The hook or page that made the call does that (section 8). When the network fails, `fetch` rejects and the caller receives that error, which is not an `ApiError`.

The sign-in calls in `src/api/auth.ts` do not use `apiRequest`. A 401 there means that the sign-in was refused, and no token is sent.

### 6.3 ApiError Type

```typescript
// src/types/api.ts

export interface ApiError {
  status: number;
  error: string;
  message: string;
}

export function isApiError(value: unknown): value is ApiError {
  return (
    typeof value === 'object' &&
    value !== null &&
    'status' in value &&
    'error' in value &&
    'message' in value
  );
}
```

### 6.4 Client Interface

The client must expose a typed request function:

```typescript
// src/api/client.ts

export async function apiRequest<T>(
  path: string,
  options?: RequestInit
): Promise<T>
```

Callers receive the parsed response body on success. A non-2xx response is thrown as an `ApiError`.

### 6.5 Per-Resource API Modules

Each ORDS resource gets its own file under `src/api/`:

```typescript
// src/api/customers.ts

import { apiRequest } from './client';
import type { Customer, CustomerCollection } from '../types/customer';

export async function getCustomers(offset = 0, limit = 25): Promise<CustomerCollection> {
  return apiRequest(`/customers/?offset=${offset}&limit=${limit}`);
}

export async function getCustomerById(id: number): Promise<Customer> {
  return apiRequest(`/customers/${id}`);
}

export async function createCustomer(data: Partial<Customer>): Promise<Customer> {
  return apiRequest('/customers/', {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify(data)
  });
}
```

No component may import from `client.ts` directly. In the reference app only the per-resource modules and `useSession` do.

### 6.6 Governed Actions

Actions on a governed surface return an outcome (`GovernedOutcome` in `src/types/api.ts`). The client follows these rules. `src/hooks/useTodos.ts` is the example.

- **Creating a record** sends an `Idempotency-Key`. The page makes the key once and keeps it until the answer is accepted, then makes a new one. If the answer to an accepted request is lost, sending the form again returns the first result and does not create a second record.
- **Changing an existing record** sends back the `read_token` that came with the record or list.
- **A refusal with the rule `STALE_TOKEN`** means that the record changed after it was read. The app reads the list again, which brings a new read token, says what happened and keeps what the person typed. The person decides whether to save again. The app does not resend the change itself. The second save sends only the fields the person changed, so it does not overwrite another person's change to a different field.
- **Undo** sends the `read_token` from the answer to the action it takes back. If the record has changed since that action, Undo is refused as stale.

---

## 7. Authentication

### 7.1 JWT Storage

JWTs must be stored in `sessionStorage`, not `localStorage`. This limits exposure to the current browser tab session.

Key: `auth_token`

JWT storage and retrieval must go through `src/utils/auth.ts` only. No component or hook accesses `sessionStorage` for the token directly.

```typescript
// src/utils/auth.ts

export function getToken(): string | null {
  return sessionStorage.getItem('auth_token');
}

export function setToken(token: string): void {
  sessionStorage.setItem('auth_token', token);
}

export function clearToken(): void {
  sessionStorage.removeItem('auth_token');
}
```

### 7.2 Authentication State

There is no authentication context. A person counts as signed in while a token is stored. The client does not decode the token or check its expiry: the API answers 401 when the token is no longer valid, and `client.ts` then goes to the sign-in page.

- Sign-in stores the token with `setToken()` and opens the page the person first asked for.
- Sign-out calls `clearToken()` and opens the sign-in page.

### 7.3 Who Is Signed In

`src/hooks/useSession.ts` reads `GET /session/me/`, which returns the principal, scope and other details as the database sees them. `AppShell` calls it once and passes the result to the account menu and the session drawer, and the principal to the pages through the outlet's context.

The scope may be used to hide a control that the person cannot use. The database still makes every authorisation decision.

### 7.4 Protected Routes

Routes that require authentication are children of `RequireAuth` (`src/components/RequireAuth.tsx`). It redirects to `/login` when there is no stored token, and passes on the path that was asked for.

---

## 8. Error Handling

### 8.1 Where Errors Are Shown

There is no global error context. The hook or page that makes a call catches its errors, chooses the text and shows it in the page. An answer to an action is shown beside what it concerns, such as the form or the row. A failed read is shown near the top of the content.

| Case | Text |
|---|---|
| Rejected outcome | The `message` of each rejection, as the database wrote it |
| 400 | The `message` from the API |
| 403 | A plain statement that the person may not do this |
| 5xx, network failure or anything else | A generic message. Server detail is not shown |
| 401 with a token | None. The client goes to the sign-in page |

This table describes `useTodos.ts`. Other pages in the reference app show an `ApiError`'s `message` for more status codes.

### 8.2 Notification Components

- `src/components/road/Notice.tsx` shows information, a warning or an error in the page, and stays until the page removes it.
- Toasts come from `sonner`, through `src/components/ui/sonner.tsx`. `AppShell` renders the toaster. The reference app uses toasts to confirm a copy to the clipboard, and to offer Undo after a todo is completed or reopened.
- `src/components/road/ConfirmDialog.tsx` asks before an action that cannot be undone.

### 8.3 Governed Outcomes

A governed action's rejected outcome is not an `ApiError`. It arrives as a normal 200 result with `decision: 'rejected'`. `src/utils/outcome.ts` has the functions that read it: `isAccepted`, `isStale` and `refusalText`. The page shows the refusal in a `Notice`. It does not raise a toast. Section 6.6 covers stale tokens. See also `error-handling-contract-v1.md` section 6.

---

## 9. Component Conventions

### 9.1 File Naming

- Components: `PascalCase.tsx`
- Hooks: `camelCase.ts`, prefixed `use`
- Utilities: `camelCase.ts`
- Types: `camelCase.ts`
- API modules: `camelCase.ts`

### 9.2 Component Rules

- One exported component per file, with small helpers beside it where they belong together
- No API calls inside feature components. They receive data and actions as props
- No direct `sessionStorage` / `localStorage` access in components
- No direct `import.meta.env` access in components
- Text from the database or a person is rendered as text, never as HTML
- Props interfaces must be explicitly typed — no `any`

### 9.3 Page Components

Page components live in `src/pages/` and map 1:1 to routes. They are responsible for:

- Composing feature components
- Passing data from hooks to components
- Top-level loading and empty states

Page components must not contain business rules. The database decides those. A page whose data is used in one place may call its API module itself, as `AgentsPage.tsx` does. A page with paging, search or several actions uses a data hook.

### 9.4 Data Hooks

Per-resource data hooks live in `src/hooks/` and wrap the per-resource API modules:

```typescript
// src/hooks/useCustomers.ts

export function useCustomers() {
  const [customers, setCustomers] = useState<Customer[] | null>(null);
  const [notice, setNotice] = useState<string | null>(null);

  const load = useCallback(async () => {
    try {
      setCustomers((await getCustomers()).items);
      setNotice(null);
    } catch (e) {
      setNotice(isApiError(e) && e.status === 403
        ? 'You are not allowed to see customers.'
        : 'Could not load the customers.');
      setCustomers([]);
    }
  }, []);

  useEffect(() => { void load(); }, [load]);

  return { customers, notice, load };
}
```

Hooks expose data, a notice to display and action functions. `null` data means that the first answer has not arrived, and the page shows a placeholder.

---

## 10. Routing

Routes are defined in `src/router.tsx`:

```typescript
// src/router.tsx

export const router = createBrowserRouter(
  [
    { path: '/index.html', element: <Navigate replace to="/" /> },
    { path: '/login', element: <LoginPage /> },
    {
      element: <RequireAuth />,
      children: [
        {
          element: <AppShell />,
          children: [
            { path: '/', element: <HomePage /> },
            { path: '/customers', element: <CustomersPage /> }
          ]
        }
      ]
    }
  ],
  { basename: ROUTER_BASENAME }
);
```

Rules:

- The router must use a basename of `/ords/<ui_base_path>/ui/<app_name>`, which `src/config/runtime.ts` exports as `ROUTER_BASENAME`
- All authenticated routes must be children of `RequireAuth`, inside `AppShell`
- Route paths use kebab-case for multi-word segments
- Route params use camelCase (`:customerId`, not `:customer_id`)
- `vite.config.ts` must set `base` to `/ords/<ui_base_path>/ui/<app_name>/` so built asset URLs resolve correctly under ORDS UI delivery
- The router imports its base path from `src/config/runtime.ts` and does not read `import.meta.env`
- The app must not assume it is hosted at `/`

---

## 11. TypeScript Conventions

- `strict: true` in `tsconfig.app.json`, which covers `src/`
- No `any` — use `unknown` and type guards where the type is genuinely unknown
- Types shared by several resources, such as `ApiError` and `GovernedOutcome`, are defined in `src/types/api.ts`
- A resource's own types are defined in its API module, for example `Todo` and `TodoList` in `src/api/todos.ts`, and match the ORDS response shape
- A list response from a governed surface has this shape:

```typescript
// src/api/todos.ts

export interface TodoList {
  items: Todo[];
  hasMore: boolean;
  limit: number;
  offset: number;
  count: number;
  read_token: string;
}
```

---

## 12. What This Spec Does Not Cover

- Theme, tokens and the app shell (see `ui-theme-and-shell-v1.md`)
- Testing conventions (see `automated-testing-strategy-v1.md`). Browser tests are in `e2e/` and use Playwright. The reference app has no component tests
- Build and deployment (see CI/CD Pipeline spec)
- Authentication flow details (see `authentication-spec-v1.md`)
- File upload and UI delivery conventions beyond the app build output contract (see `file-upload-and-ui-delivery-spec-v1.md`)

---

## 13. Version History

| Version | Date | Notes |
|---|---|---|
| 1.0 | — | First version |
| 1.1 | 2026-12-26 | Brought into line with the reference application: component library and styling named, authentication and error contexts removed, runtime configuration, governed actions and browser tests added |
| 1.2 | 2026-12-27 | Place of messages, Undo and the confirmation dialog added |
