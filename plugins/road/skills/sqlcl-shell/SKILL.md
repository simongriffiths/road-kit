---
name: sqlcl-shell
description: Known problems with SQLcl, bin/run-sql.sh, saved connections, and shell scripts on macOS. Use before writing or debugging a deploy script or a shell script that calls SQLcl.
---

# SQLcl, run-sql.sh and shell scripts

Each entry says what fails, why where that is known, and what to do. The database entries were tested on
Oracle AI Database 26ai (23.26.3.2.0) unless the entry says otherwise. They are findings from real builds,
not Oracle documentation, so test an entry on your own version before you design around it.

## SQLcl's memory limit cannot be raised with `JAVA_TOOL_OPTIONS`

The launcher passes `-Xmx2G` on the command line, which overrides the environment. A very large generated
script, such as a hex upload of a file over 100 MB, can run out of memory. Avoid large generated scripts. If
you need one, do not repeat large literals, and use a few large statements instead of many small ones.

## SQLcl can skip a missing `@` file and carry on

A deploy that includes a generated file can finish without an error if that file was never generated. After
including a generated file, check that its effect is in the database, and call `raise_application_error` if
it is not.

## `bin/run-sql.sh` does not pass arguments to a script

It also sets `DEFINE OFF`, so neither `&1` nor `&name` substitution is available unless the script turns it
on. To give a script parameters, write a short shell script in `bin/` that takes the arguments, writes a
temporary `.sql` file with the values in place and passes that file to `bin/run-sql.sh`. The run is then
logged as usual. Check or escape the values before you put them into SQL.

`scratch/` is not committed. Keep anything reusable in `bin/`, `db/` or another tracked folder.

## macOS `mktemp` replaces only trailing `X` characters

`mktemp .../name.XXXXXX.sql` creates a file with exactly that name and exits with 0, so every run uses the
same file. Use `.../name.XXXXXX`, and rename the file afterwards if it needs an extension.

## macOS temporary folders have two paths

`mktemp -d` gives `/var/folders/...`, and a process sees the same folder as `/private/var/folders/...`. A rule
that names one does not match the other. Get the real path with `cd "$(mktemp -d)" && pwd -P`.

## A new saved connection does not inherit the wallet

A connection made with `connect -save <name> -savepwd user/pw@<tns_alias>` has no wallet location in
`connmgr show`. It then fails with `ORA-12263: Failed to access tnsnames.ora` unless `TNS_ADMIN` is set.
`connmgr clone -original <existing-connection> -username <new-user> <new-name>` does copy the wallet setting.
We did not find a way to save the password on a cloned connection from a script, so that step was done by
hand.

## Do not pass a secret on the command line

It is kept in shell history and shown in process lists. Ask for it at a prompt that does not show what is
typed, or read it from a pipe. With curl, send the Authorization header on standard input with `-H @-`.

## `fs.readFileSync(0)` can fail with `EAGAIN` in Node

This happens on a pipe whose writer has not finished. Read standard input as a stream, with
`process.stdin.on('data', ...)` and `.on('end', ...)`.
