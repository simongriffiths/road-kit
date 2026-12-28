---
name: oracle-vpd-context
description: Known problems with application contexts, SYS_CONTEXT and row-level security (VPD) policies in Oracle Database. Use before writing or debugging a context package or a policy, or on ORA-28113, ORA-28115 or ORA-28133.
---

# Session context and row-level security

Each entry says what fails, why where that is known, and what to do. The database entries were tested on
Oracle AI Database 26ai (23.26.3.2.0) unless the entry says otherwise. They are findings from real builds,
not Oracle documentation, so test an entry on your own version before you design around it.

## Session context and application contexts

### `SYS_CONTEXT` returns NULL for an attribute that was never set

A permission check written as `return sys_context(ns, 'PERM$' || p_name) = 'Y';` returns NULL when the
caller does not have the permission. The caller of that function then does this:

```plsql
if not has_permission(p_permission) then
  raise_application_error(c_forbidden, ...);   -- NOT NULL is NULL, so this never runs
end if;
```

Every permission that the caller did not hold passed the check. Callers who did hold the permission got
the right answer, so tests of allowed requests all passed.

**Fix:** `nvl(sys_context(...), 'N') = 'Y'`, as in `road_ctx_pkg.has_permission`. Write the test for a
refused request first, and make the `assert_false` helper fail on NULL.

### `SYS_CONTEXT` returns at most 256 bytes unless you ask for more

There is no error or warning. Measured on Autonomous Database, a 1000-byte value set with
`DBMS_SESSION.SET_CONTEXT` reads back as 256 with `sys_context(ns, attr)` and as 1000 with
`sys_context(ns, attr, 4000)`. The longest value that can be set is 4000 bytes. Attribute names can be
up to 128 bytes, and 129 raises `ORA-28106`.

**Fix:** pass the length whenever a value can be longer than 256 bytes, and take it from the column
definition. A cut-off token issuer matches no user, which looks like an unknown user. For short items
such as permissions, use one attribute for each item instead of a delimited list.

### Application contexts belong to the whole database

`CREATE CONTEXT` makes a name that every schema shares. Two applications in one database cannot both own
`ROAD_CTX`. When application B runs `create or replace context road_ctx using road_ctx_pkg`, the name
points at B's package. Application A then gets `ORA-01031: insufficient privileges` from `DBMS_SESSION`
on every request, although nothing in A has changed. Deploying A again repairs A and breaks B. This was
confirmed on a shared database.

**Fix:** derive the name from the schema, as road-kit does in `deploy/create/65_contexts.sql` and
`road_ctx_pkg`:

```sql
substr('ROAD_CTX_' || sys_context('USERENV', 'CURRENT_SCHEMA'), 1, 30)
```

Two long schema names could be cut to the same 30 characters. The first `SET_CONTEXT` then fails with an
error, so the two applications do not share session state.

To find objects like this, deploy a second application to the same database at least once, and then run
the first application's tests again.

### Creating and dropping a context need separate privileges

These are `CREATE ANY CONTEXT` and `DROP ANY CONTEXT`. Neither has a form limited to one schema. Without
the second, a drop fails with `ORA-41726`, which reads like "not found".

## Row-level security (VPD)

### A policy's subquery runs with the policy function owner's privileges (`ORA-28113`)

For a predicate such as `PROJECT_ID IN (SELECT ... FROM APP.MEMBERS ...)`, the owner of the policy
function needs `SELECT` on the table in the subquery. Without it, every query on the protected table
fails for sessions whose predicate has the subquery.

### The table owner cannot run DDL that reads every row (`ORA-28133`)

Once a table has a policy, its owner cannot add a column with a default, a `NOT NULL` column to a table
with rows, or a validated constraint. The owner can add a nullable column with no default. Run the other
changes as ADMIN, who has `EXEMPT ACCESS POLICY`, before the application deploy. Create the indexes of a
new table before applying its policy.

### `MERGE` can fail a policy's check option (`ORA-28115`)

This happened when the predicate had a subquery. The same `MERGE` worked for an administrator, whose
predicate had none, and failed for a member, although the row was in the member's scope. An `UPDATE`,
followed by an `INSERT` if nothing was updated, works for both. Test this kind of statement as a user who
is not an administrator.

### Test clean-up has to act as each owner

With a predicate of `OWNER_ID = <caller>`, no application session sees every row. Begin a request as each
test user in turn and delete that user's rows.
