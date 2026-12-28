---
name: oracle-plsql-json
description: Known problems with PL/SQL packages, SQL/JSON functions and JSON object types, and deadlocks in small parallel DML. Use before writing or debugging PL/SQL or JSON code in Oracle Database, or on errors such as PLS-00231, PLS-00221, ORA-06502, ORA-40573 or ORA-12860.
---

# PL/SQL, SQL/JSON and parallel DML

Each entry says what fails, why where that is known, and what to do. The database entries were tested on
Oracle AI Database 26ai (23.26.3.2.0) unless the entry says otherwise. They are findings from real builds,
not Oracle documentation, so test an entry on your own version before you design around it.

## SQL/JSON

### Do not assign JSON functions directly to a PL/SQL variable

`JSON_OBJECT`, `JSON_ARRAY`, `JSON_MERGEPATCH`, `JSON_VALUE` and `JSON_QUERY` should always go through
`SELECT ... INTO l_var FROM DUAL`. Used as bare PL/SQL expressions, they fail in different ways:

| Expression | Result |
|---|---|
| `l_var := JSON_OBJECT(...)` | `PLS-00382: expression is of wrong type` |
| `RETURN JSON_OBJECT(... RETURNING CLOB)`, or the same with `:=` | `PLS-00684: invalid data type for the JSON return value` |
| `l_var := JSON_MERGEPATCH(...)` | `PLS-00201: identifier 'JSON_MERGEPATCH' must be declared`. It is available only in SQL |
| `JSON_VALUE` with `RETURNING`, or with the `.size()` item method | Empty or `NULL`, with no error |

`JSON(text)`, the constructor that parses a string, works as a bare expression.

In an ORDS handler this mistake is not reported at deploy time. See
[A clean deploy does not prove that a handler works](../ords-jwt/SKILL.md#a-clean-deploy-does-not-prove-that-a-handler-works).

### A `JSON_VALUE` path must be a literal

A path built by concatenation at run time fails with `ORA-40597: JSON path expression syntax error`.
To index a JSON array with a variable (`$[0]`, `$[1]`, and so on), use `EXECUTE IMMEDIATE` to build
SQL text with a literal path for each call.

### Use a SQL boolean for a JSON boolean

`FORMAT JSON` on `CASE WHEN ... THEN 'true' ELSE 'false' END` fails with `ORA-00932: expression is of
data type CHAR, which is incompatible with expected data type CLOB`. Write
`CASE WHEN <cond> THEN TRUE ELSE FALSE END` without `FORMAT JSON`. `JSON_OBJECT` and `JSON_ARRAYAGG`
serialise a native SQL boolean as a JSON boolean. Oracle 23ai and later have a SQL `BOOLEAN` type that
can be used in `CASE`.

### `COALESCE` needs both JSON branches to have the same type

`COALESCE(JSON_ARRAYAGG(... RETURNING CLOB), JSON_ARRAY())` fails, because one branch is a CLOB and the
other is native JSON. Use `JSON_ARRAY(RETURNING CLOB)`. The `RETURNING` clause goes inside the brackets
even when there are no arguments: `JSON_ARRAY() RETURNING CLOB` is a syntax error (`ORA-00907`).

### `MEMBER OF` a local collection does not compile in embedded SQL

`WHERE <col> MEMBER OF <variable>`, with a `SYS.ODCINUMBERLIST` variable, fails with `ORA-00932:
expression is of data type ODCINUMBERLIST, which is incompatible with expected data type NESTED
TABLE`. Use `WHERE <col> IN (SELECT column_value FROM TABLE(<variable>))`.

### A JSON `null` is not a SQL `NULL`

`JSON_OBJECT('key' VALUE l_var NULL ON NULL)` with a NULL `l_var` stores a JSON scalar `null` at that
key. Reading it back with `JSON_QUERY(doc, '$.key' RETURNING JSON)` gives a value for which `IS NULL`
is false and `IS JSON SCALAR` is true. This has three effects:

- `IF p_val IS NULL THEN RETURN; END IF;` does not return.
- `JSON_EXISTS(p_val, '$[*]')` is true. In lenient mode, `$[*]` appears to match a single scalar.
- `JSON_TABLE(p_val, '$[*]' COLUMNS(...))` gives one row with every column NULL. The usual symptom is a
  not-null constraint error several statements later.

**Fix:** test for `p_val IS NULL OR p_val IS JSON SCALAR`. `IS JSON SCALAR`, `ARRAY` and `OBJECT` are SQL
conditions and are not valid in a PL/SQL `IF`, so use
`SELECT CASE WHEN ... THEN 'Y' ELSE 'N' END INTO l_flag FROM DUAL`.

### `JSON_ARRAY_T.PUT(pos, value)` inserts

It does not replace the element at that position. In a test, "replacing" index 1 of a two-element array
gave three elements: `[a, b, b-replaced]`. To change the most recent element while building an array,
keep its fields in local variables and append the object once it is complete.

### Convert `JSON_ARRAY_T` and `JSON_OBJECT_T` through text

`TREAT(x AS JSON)` fails with `PLS-00725: type 'JSON' must be a supertype or subtype of the TREAT
expression`. Use `JSON(x.to_clob)`.

### JSON object types cannot be used inside SQL (`ORA-40573`)

`insert ... values (l_obj.to_clob)` fails. Assign `l_obj.to_clob` to a CLOB variable first.

### Hold a nested JSON object in a variable before changing it (`PLS-00363`)

`json_object_t.get_object(...).put(...)` cannot be used as an assignment target. Put the nested object
in a variable and call `put` on that. The variable is a reference, so the parent changes too.

## PL/SQL

### SQL cannot call a function declared only in the package body (`PLS-00231`)

This applies to any function called from inside a `SELECT`, including inside `JSON_ARRAYAGG`,
`JSON_OBJECT` or a `WHERE` clause. Either assign the result to a variable first, or declare the
function in the package spec with a comment saying that it is there only so that SQL can call it. Test
packages meet this often, because their helpers are usually private.

### SQL cannot refer to a package constant

`dbms_crypto.hash(x, dbms_crypto.hash_sh256)` inside a `VALUES` clause fails. Compute the value in PL/SQL
first.

### A comparison with NULL skips the check

`IF l_col != l_expected THEN raise_application_error(...)` does nothing when `l_col` is NULL, because
the comparison gives NULL. A check that a row belongs to a given parent lets through a row whose parent
column is NULL. Add `l_col IS NULL OR` when the column can be NULL.

### `PLS-00221` can mean a missing assignment

Calling a function as a statement, `pkg.some_function(args);`, fails with `PLS-00221: '<NAME>' is not a
procedure or is undefined`, even though the function is in the package spec. Assign the return value to
a variable, even if you do not use it.

### Qualify every reference to a parameter that shares a column's name

In `WHERE (col IS NULL OR col = fn.col)`, the unqualified `col IS NULL` refers to the table column. If
that column is `NOT NULL`, the first branch is always false, and leaving the filter out returns nothing.
There is no error. Write `fn.col IS NULL OR col = fn.col`, or give the parameter a different name. Test
an optional filter with both `NULL` and a real value.

### A variable's size is checked before your validation (`ORA-06502`)

`l_q varchar2(200) := p_q` raises at the declaration when the caller sends 201 characters, so an
intended 400 response becomes a 500. Declare the variable wide (4000) and check the length yourself.

### `COUNT` does not accept a CLOB (`ORA-22849`)

Use `COUNT(CASE WHEN clob_column IS NOT NULL THEN 1 END)`.

### Splitting lines with `REGEXP_SUBSTR` and `*` loses content

The idiom `REGEXP_SUBSTR(clob, '[^\n]*', 1, level)` with
`CONNECT BY LEVEL <= REGEXP_COUNT(clob, chr(10)) + 1` can match an empty string at every position. Empty
matches then appear between the real lines and push later lines out. The three-line input
`"## Agenda\n- Approve minutes\n- Budget overrun\n"` gave
`['## Agenda', '', '- Approve minutes', '']`. The second bullet was lost with no error.

**Fix:** walk through the CLOB with `DBMS_LOB.INSTR` and `DBMS_LOB.SUBSTR`, splitting at each `chr(10)`.
Do not use the idiom with a pattern that can match an empty string.

### A valid status does not prove that a package works

A package body with errors in its embedded SQL can still show `VALID` in `USER_OBJECTS` immediately
after `CREATE OR REPLACE`. It becomes `INVALID` when something makes Oracle resolve the body, such as
the first call (`ORA-06508: PL/SQL: could not find program unit being called`, or `ORA-04063: package
body ... has errors`).

**Fix:** after a deploy, run the package's tests or make one real call. To find the errors, call
`DBMS_DDL.ALTER_COMPILE(type, schema, name)` and read `USER_ERRORS`. road-kit's `bin/run-sql.sh`
compiles the schema after each script and fails the run if any object is invalid.

### A trigger that calls a package needs the package body first

A deploy that creates all triggers before all package bodies cannot include such a trigger in the
trigger step. Create it in its own step, after the package body.

## Parallel DML deadlocks

### Small DML statements can deadlock with themselves (`ORA-12860`)

Oracle can choose to run an `INSERT ... SELECT` in parallel even for a few rows, for example
`INSERT ... SELECT ... FROM JSON_TABLE(...)`. The parallel processes can then deadlock with each other:
`ORA-12860: deadlock detected while waiting for a sibling row lock`, sometimes under `ORA-12801`. The
same happened with an `UPDATE` and a `DELETE` of a handful of rows. It was met independently in two
applications.

**Fix:** add a hint to DML that handles a small, bounded number of rows:

```sql
insert /*+ NO_PARALLEL(target_table) */ into target_table ...
update /*+ NO_PARALLEL(t) */ target_table t set ...
delete /*+ NO_PARALLEL(t) */ from target_table t where ...
```

### Check whether the statement is needed before adding the hint

Three test clean-ups deadlocked on an explicit delete of child rows. The foreign key already had
`ON DELETE CASCADE`, so deleting the parent rows removed them. The fix was to remove the statement.
