# UI Theme and App Shell
**Version:** 1.4  
**Status:** Draft

---

## 1. Purpose

This document defines how a road-kit application looks and how its page frame behaves. It says which files an application edits to have its own look, which files it keeps identical to road-kit's, and which checks and tests apply.

The reference application is `hello_world`. Paths in this document are relative to that folder unless they start with `bin/`. The React project structure is defined in `react-project-structure-conventions-v1.md`.

---

## 2. Who Owns Each File

| File or folder | Owner | Rule |
|---|---|---|
| `src/brand.css` | Application | Sets the application's colours, fonts and corner radius |
| `src/config/app.ts` | Application | Sets the name, description, layout, navigation, sign-in page points, and the command and setup page shown with a new agent key |
| `src/components/road/AppMark.tsx` | Application, if it wants its own mark | Draws the mark beside the name |
| `src/tokens.css` | road-kit | Kept byte-identical to road-kit's copy |
| `src/theme.css` | road-kit | Kept byte-identical to road-kit's copy |
| `src/components/road/` | road-kit | Shared components and the app shell |
| `src/components/ui/` | shadcn/ui source, copied in | Added by the shadcn command-line tool, and edited only where a check requires it |
| `src/components/<feature>/` | Application | Components for one feature, such as `todos/` |

`scripts/check-theme-tokens.mjs` compares `tokens.css` and `theme.css` with road-kit's copies. It finds them only when a `road-kit` folder is beside the application's repository. Otherwise it prints a notice and skips the comparison. No check compares `src/components/road/`, so keeping that folder in step with road-kit is a convention.

A change that more than one application needs is made in road-kit and then copied out.

---

## 3. Changing the Look of an Application

### 3.1 `src/brand.css`

`brand.css` is loaded after `tokens.css`, so its values replace the defaults. It may set only custom properties that `tokens.css` defines. The theme check fails on any other name.

Light values go under `:root`. Dark values go under `:root.dark`. A colour set only under `:root` does not reach the dark theme when `tokens.css` sets its own dark value for it.

```css
:root {
  --primary: #2c6f5b;
  --radius-panel: 0.5rem;
}

:root.dark {
  --primary: #5fb596;
}
```

The hover, selected and focus colours are calculated from the base tokens, so they change when `--primary`, `--ink` or `--surface` changes. The status and chart colours are set separately.

### 3.2 `src/config/app.ts`

| Field | Use |
|---|---|
| `name` | Shown beside the mark and in the page title |
| `description` | Heading of the sign-in page |
| `layout` | `topbar` or `sidebar`. The top bar suits up to about six sections |
| `nav` | The main sections, each with a path, a label and an icon name |
| `points` | Short statements listed on the sign-in page |

Icon names come from `src/components/road/icons.ts`. To offer another icon, add a line to that file.

Each page sets `document.title` with `pageTitle()`, which gives, for example, "Todos · Shared Todos".

### 3.3 `src/components/road/AppMark.tsx`

An application replaces this file to change its mark. The component takes `showName` and `inverted`. The sign-in page uses `inverted`, because the mark is on a primary-coloured panel there.

---

## 4. Tokens

### 4.1 Token Files

`tokens.css` holds the base values as CSS custom properties. `theme.css` maps them to Tailwind's theme and to the variables that shadcn/ui components use. Components use the resulting classes, such as `bg-card` and `text-muted-foreground`.

Do not let `shadcn init` rewrite `theme.css`. It would replace the token mapping with shadcn's own palette.

### 4.2 Naming

A token is named for its role. `--divider` is a good name because any screen can use it. A name such as `--calendar-line` describes the first place that needed the colour, and other screens then avoid it or use it by accident.

| Group | Tokens |
|---|---|
| Text | `--ink`, `--ink-soft`, `--ink-muted`, `--ink-eyebrow` |
| Backgrounds | `--bg`, `--surface`, `--raised`, `--hover`, `--scrim` |
| Lines | `--border`, `--border-strong`, `--divider` |
| Main colour | `--primary`, `--primary-soft`, `--primary-strong`, `--on-primary` |
| Status | `--success-*`, `--info-*`, `--warning-*`, `--error-*`, each with `bg`, `fg` and `border` |
| Charts | `--chart-1` to `--chart-5` |
| Shape and type | `--radius-control`, `--radius-panel`, `--radius-pill`, `--shadow-panel`, `--font-body`, `--font-mono` |

A new token is added to road-kit's `tokens.css`, because the check refuses unknown names in `brand.css`.

### 4.3 Colour Literals

Colours are written only in `tokens.css` and `brand.css`. Components use tokens.

The theme check enforces this on the built stylesheet in `dist/assets`. It fails on any hex or `rgb()` colour that neither file contains, and on any `oklch()` colour, which shows that shadcn's own palette has been included. It reads the built file, so it also finds colours that a dependency or a newly added shadcn component brings in.

The check does not cover fonts or corner radii, or colours that TypeScript code sets at run time. Using tokens for those is a convention.

---

## 5. Light and Dark Themes

The `dark` class on `<html>` selects the dark theme. It is the only switch: the styles do not use a `prefers-color-scheme` block.

- A person chooses Light, Dark or System in the account menu. System is the default.
- `src/hooks/useTheme.ts` keeps the choice in `localStorage` under `road-theme`. For System it removes the entry and follows the browser's setting, including later changes.
- If the browser blocks storage, the choice lasts until the page is reloaded.
- A short script in `index.html` applies the same rule before the first paint, so that people who use the dark theme do not see a white page first. A change to the rule must be made in both places.

---

## 6. Contrast

`scripts/check-theme-tokens.mjs` calculates contrast in both themes from `tokens.css` and `brand.css` together. It fails when a pair is below its minimum.

| Pair | Minimum |
|---|---|
| `--ink`, `--ink-soft`, `--ink-muted`, `--ink-eyebrow` and `--primary` on `--bg` and on `--surface` | 4.5:1 |
| `--ink` on `--raised`, `--hover` and `--primary-soft` | 4.5:1 |
| Each status `fg` on its `bg` | 4.5:1 |
| `--on-primary` on `--primary` | 4.5:1 |
| Each chart colour on `--surface` | 3:1 |

The check can calculate hex values, `var()` references and `color-mix(in oklab, …)`. It reports a colour in another format as one it could not resolve, and fails.

`npm run build` runs the theme check last. To run it alone after a build, use `npm run check-theme`.

---

## 7. App Shell

`src/components/road/AppShell.tsx` is the frame around every signed-in page. Sign-in and passkey setup pages use `SignInFrame.tsx` instead.

### 7.1 Layout

- With `topbar`, the mark, main sections and account button are in a bar at the top. The content of the bar has the same width and padding as `<main>`, so the mark lines up with the page.
- With `sidebar`, the mark, main sections and account button are in a column on the left.
- Below 768 pixels, both layouts show the main sections in a tab bar at the bottom of the screen.
- `PageColumn.tsx` limits a page to 800 pixels. A page that is one list or form uses it, so that a row's text and its buttons stay close together.
- `BrandPanel.tsx` is the panel in the main colour at the top of Home. It uses `--primary-strong`, as the sign-in page does. In the dark theme it uses `--primary-soft`, because `--primary-strong` is a light colour there.
- `styles.ts` holds the classes for a card and for the height of a text box and its button. Cards use `--shadow-panel`.

### 7.2 Behaviour

- The first link on the page is "Skip to content", which goes to the `<main>` element.
- The current section is marked with `aria-current`.
- The account button shows the first two letters of the session principal. The person's own entries on Activity show the same letters. Both use `src/utils/initials.ts`.
- The account menu holds session details, the contract version, My agents, My passkeys, the theme choice and sign out. My passkeys appears only when passkeys are on and the person's scope includes `road.passkey.self_serve`.
- The session drawer shows what `GET /session/me/` returned. The shell reads it once when it loads, and "Read again" reads it again. A page that needs the signed-in principal takes it from the shell with `useOutletContext`, and makes no request of its own. Closing the drawer returns focus to the account button.
- No page scrolls sideways at 320 pixels wide.

### 7.3 Messages

Screen text describes what the person can do, and a rule is shown only when it applies.

`Notice.tsx` shows information, warnings and errors in the page. Errors have the role `alert` and the others have the role `status`. On Home and Todos, the answer to an action is shown beside what it concerns: under the add form, or in the todo's row. A list that could not be read, and an answer about a todo that is no longer in the list, are shown at the top of the page.

A todo that is being edited stays where it is in the list until the edit ends, even if someone else changes its due date.

On Agents, a new key is shown in a panel with the steps to connect the agent. The panel takes the focus when it opens. Its copy buttons show "Copied" or an error beside the text and announce it. The key is shown until the panel closes, and is never put in a toast, a web address, a log or browser storage.

Elsewhere, toasts confirm a copy to the clipboard, and offer Undo after a todo is completed or reopened. Below 768 pixels they appear above the tab bar. A refusal or an error in an action is never shown in a toast.

`ConfirmDialog.tsx` asks before an action that cannot be undone. Cancel has the focus when it opens. When it closes, focus returns to the control that opened it.

On Activity, the reason for a change that was not accepted is part of its entry: a box with the database's message. It uses `Notice` with `quiet`, so a screen reader reads it with the entry and does not announce it.

A status is always given in words. Colour alone does not carry it. This is a convention.

### 7.4 Dates

`src/utils/dates.ts` has the ways to show a date, all in the browser's locale: `showShortDate`, for example "25 Dec", and `showDateTime`, for example "25 Dec, 14:05". A list grouped by day uses `showDay` for the heading, which gives "Today", "Yesterday" or, for example, "Friday 25 December", and `showTime` for each row. They add the year when it is not the current year. Times have no seconds.

---

## 8. Tests

`e2e/shell.smoke.spec.ts` tests the shell in Chromium against a deployed application. `bin/run-agent-tests.sh` runs it. It covers:

- the account menu and session drawer by keyboard, and the return of focus
- the dark theme after a reload, and System following the browser
- sideways scrolling at 320 pixels wide, on each signed-in page, the drawer and the sign-in page
- an accessibility scan of the signed-in pages and the drawer in both themes, and of the sign-in page in the browser's default theme, which must report no serious or critical findings

An application that adds a page adds it to the `PAGES` list in that file.

No test covers the `sidebar` layout or the "Skip to content" link.

---

## 9. What This Spec Does Not Cover

- React folder structure, API calls and routing (see `react-project-structure-conventions-v1.md`)
- How built files are uploaded and served (see `file-upload-and-ui-delivery-spec-v1.md`)
- The content of an application's own pages

---

## 10. Version History

| Version | Date | Notes |
|---|---|---|
| 1.0 | 2026-12-26 | First version, written from the reference application |
| 1.1 | 2026-12-27 | Search box removed from the top bar. Page width, Home panel, place of messages, Undo toast, confirmation dialog and dates added |
| 1.2 | 2026-12-27 | Activity page: quiet notices, day headings and times. Initials from the session principal |
| 1.3 | 2026-12-28 | What screen text describes (section 7.3). Activity shows a reason without the label "Refused." |
| 1.4 | 2026-12-28 | Panel for a new agent key (section 7.3). `cli` in `src/config/app.ts` |
