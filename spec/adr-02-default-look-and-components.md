# ADR 02: road-kit ships the default look and components

- **Status:** Accepted, and built in `hello_world`
- **Date:** 2026-11-19
- **Scope:** road-kit, and every app built from it that has a browser UI
- **Amends** ADR 01 (`adr-01-front-end-ui-stack.md`), whose choice of shadcn/ui and Tailwind CSS
  stands

This is the public version of the record. It keeps the decision and the reasons, and leaves out
planning for individual apps. The current rules are in `ui-theme-and-shell-v1.md`.

## Context

At first road-kit supplied only the setup for ADR 01's stack. The components were to come from apps
once they had been proved on real screens. In practice, each app added its own components and its own
libraries for the same needs. road-kit's own home page showed build settings and session data, so a
new app started from a page that looked like a technical test.

One app already let each of its brands change a few base tokens and calculated the shades in between
from them. That showed that one set of screens could have several looks.

## Decision

road-kit ships a default look and a default set of components, and every app built from it starts
with them. An app changes its colours, fonts and corner radius in one file that it owns, without
editing a file that road-kit owns.

1. **Components.** road-kit ships an app shell, an account menu with a session drawer, a sign-in
   page and a small set of shared components. They are built from shadcn/ui and styled through
   tokens.
2. **Palette.** `src/tokens.css` holds the base tokens, derived shades, status colours, chart colours
   and a dark theme.
3. **Override.** An app sets its own values in `src/brand.css`. It may set only tokens that
   `tokens.css` defines.
4. **Reference app.** `hello_world` uses the components on every screen.

## Libraries

| Need | Library |
|---|---|
| Components | shadcn/ui on Base UI |
| Styling | Tailwind CSS 4 |
| Icons | lucide-react |
| Toasts | sonner |
| Command palette | cmdk |
| Calendar | react-day-picker and date-fns |
| Charts | recharts |
| Light and dark themes | A small hook, `src/hooks/useTheme.ts` |

The command palette, calendar and chart components are included for apps to use. `hello_world` has
no screen that uses them.

There is no data table component. The original decision named TanStack Table for this, but it has not
been added. A table must work at 320 pixels wide without making the page scroll sideways, so road-kit
waits for an app with a real table to test it on.

## Rulings

The numbers are kept because code comments refer to them.

1. **Palette method.** Derived shades are calculated from the base tokens with `color-mix()`.
2. **Default layout.** `hello_world` uses the top bar. The sidebar is the alternative.
3. **Dark theme.** The app follows the operating system setting until the person picks a theme.
4. **Theme switch.** This was open when the record was accepted. A small road-kit hook was then
   built, so no library is needed.
5. **Default font.** Inter. An app can change it in `brand.css`.

## Options considered

- **Mantine.** An app had used it beside shadcn/ui and removed it. It had to be themed separately
  and needed an exemption from the colour check. It would have meant two styling systems.
- **UI SDK, from Vercel Labs.** This is a library of unstyled behaviours at the same level as Base
  UI. It was in beta in November 2026, and its documentation said that the APIs might change. Using
  it would have meant writing every component. Deferred until it leaves beta.
- **Fixed colour scales, such as Radix Colors.** These give more predictable shades than
  `color-mix()`, but need a much larger token file, and a brand would have to replace a whole scale.
- **Waiting for an app to supply the components.** New apps would have gone on adding their own.

## Consequences

1. road-kit designs components against `hello_world`, which is a small app. Components designed
   without real screens can look complete and then prove unsuitable. To limit this, the first set
   leaves out the data table, and the shell is tested on every screen at 320 pixels wide.
2. The accessibility points in ADR 01's consequence 3 still apply. The browser tests cover keyboard
   use of the account menu and session drawer, sideways scrolling, and an accessibility scan in both
   themes.
3. Components, `tokens.css` and `theme.css` are copied into each app. An app takes a later road-kit
   version by copying the files again. A shadcn registry could replace this, and has not been built.
4. An app that edits a road-kit component takes on the work of merging later versions of it.
