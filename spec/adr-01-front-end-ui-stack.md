# ADR 01: Default front-end UI stack

- **Status:** Accepted. Amended by ADR 02 (`adr-02-default-look-and-components.md`), which decides
  who supplies the components and how an app sets its own look.
- **Date:** 2026-09-05
- **Scope:** road-kit, and every app built from it that has a browser UI

This is the public version of the record. It keeps the decision and the reasons, and leaves out
planning for individual apps. The current rules are in `ui-theme-and-shell-v1.md`.

## Context

road-kit needs a component and styling system that gives consistent, accessible screens without
designing a visual language from nothing. Coding agents write much of the UI, so the system must be
one they use reliably.

Before this decision, apps shared two stylesheets that were meant to stay byte-identical: a small
file of colour, type and shape tokens, and a larger file of component classes. When the copies were
compared in September 2026:

- The token file was identical in every app.
- One app had added 238 lines to the component file, almost doubling it, and another had never
  adopted it.
- The script that was meant to compare the copies had not been written, so nobody had been told.

The token file was small and its names described roles, such as "border" and "primary". The component
file had been designed before there were real screens, and it grew when real screens arrived.

## Decision

shadcn/ui with Tailwind CSS is the default component and styling stack.

An app may extend the shared components, or replace part of the stack, when it needs something
different. It records that decision in its own repository. An unrecorded difference is a defect.

`src/tokens.css` stays as the shared source of colour, type and shape. shadcn's theme variables are
defined from it. The shared component stylesheet is retired. Colour literals are written only in the
token layer, and a build check enforces this.

## Reasons

- shadcn/ui copies component source into the repository. An app can edit a component, and is not
  tied to a library's release schedule.
- Its components are built on accessible primitives from Base UI, which handle focus, keyboard
  navigation and ARIA attributes.
- Tailwind supplies fixed scales for spacing, type and radius.
- Both are widely used, so coding agents have seen many examples of them.
- A larger set of ready-made components gives an app less reason to invent its own.

## Consequences

1. Screens are styled with utility classes throughout.
2. Components are not upgraded automatically. Updates are pulled with the shadcn command-line tool
   when someone decides to take them.
3. The primitives do not meet every accessibility requirement. They handle single widgets. The
   problems found in a real app before this decision were in whole pages:
   - A page scrolled sideways at 320 pixels wide (WCAG 1.4.10). Putting a wide table in a horizontal
     scroller did not fix it. Below 640 pixels, the table was laid out as one card per row, with
     explicit ARIA roles, because changing `display` on a table element removes its implicit role in
     most browsers.
   - A late item was shown by colour alone (WCAG 1.4.1). It needed the word "Late" as well.
   - Forty select controls in a table all had the same accessible name, "Type" (WCAG 2.4.6). Each
     needed a name that included its row.

   Keyboard-only and 320-pixel checks of whole pages are therefore still needed.
4. Existing apps have to be converted.
5. The choice depends on two outside projects. Both are open source under permissive licences, and
   the component source is in the app's own repository. The choice is reviewed if maintenance of
   either project stops.

## What is not an override

Components outside shadcn/ui's range, such as a tree control or a rich-text editor, are additions.
They use the same tokens. An override is a different component or styling system.
