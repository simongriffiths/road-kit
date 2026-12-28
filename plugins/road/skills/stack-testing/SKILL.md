---
name: stack-testing
description: Known problems with tests for Oracle, ORDS and React applications. Use before writing tests or test clean-up, or when a passing test looks doubtful.
---

# Testing database applications

Each entry says what fails, why where that is known, and what to do. The database entries were tested on
Oracle AI Database 26ai (23.26.3.2.0) unless the entry says otherwise. They are findings from real builds,
not Oracle documentation, so test an entry on your own version before you design around it.

## A savepoint does not undo autonomous transactions

Rows written with `PRAGMA AUTONOMOUS_TRANSACTION`, such as audit or error rows, are committed at once. The
test that caused them must delete them.

## A clean-up commit also commits the other test rows

The `COMMIT` that makes that delete permanent also commits every other row that the test inserted in the same
transaction. Those rows then affect later runs, for example by making a query return four rows instead of two.
A test that commits must delete every row it created.

## `ORA-01086` after such a commit is expected

The commit removes the savepoint, so the test runner's `ROLLBACK TO SAVEPOINT` fails with `ORA-01086:
savepoint 'X' never established in this session or is invalid`. Handle that error in the runner and raise any
other.

## Read a setting from the running system when you test it

A test that builds the expected value from the same inputs as the deploy checks its own arithmetic. An early
test of the JWKS address built the URL from the host name and passed against a deliberately broken
configuration. Read the configured value from the database, and check that. Run the test once against a broken
configuration to see it fail.

## Break the code to check that a test can fail

In one date helper, removing a call that was meant to protect the end of a range left all 22 tests passing,
because the library already returned `23:59:59.999` for those cases. Change each line that a test is meant to
protect, and confirm that the test fails.

## Test a template from empty

An application that already has data cannot show a fault in the first deploy. Four columns were made optional
and tested in an application whose configuration row was already filled in. The first deploy of a new
application then failed with `ORA-01407`, because one column had been missed. Drop everything and rebuild from
an empty schema when you change something that a template ships.

## Playwright will not click an element that is `aria-disabled`

dnd-kit sets this attribute on a draggable that it has disabled. An item that can be opened but not dragged
needs its own button attributes instead of the drag attributes.

## Playwright mouse drags need the target on screen

Coordinates outside the viewport reach nothing. Scroll the item into view first, and drop it at its own height
inside the target.
