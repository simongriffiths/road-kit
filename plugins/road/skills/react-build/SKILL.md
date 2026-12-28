---
name: react-build
description: Known problems with npm, TypeScript, Vite and React clients of an ORDS API. Use before setting up, upgrading or debugging a React front end built on road-kit.
---

# React, npm and Vite

Each entry says what fails, why where that is known, and what to do. The database entries were tested on
Oracle AI Database 26ai (23.26.3.2.0) unless the entry says otherwise. They are findings from real builds,
not Oracle documentation, so test an entry on your own version before you design around it.

## npm, TypeScript and Vite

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

## React and browser clients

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
