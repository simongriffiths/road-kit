# Admin Bootstrap Scripts

These scripts are for manual database bootstrap work and are intentionally separate from normal application deployment.

## Purpose

Use this folder for operations that require an admin-capable database account, especially before the ROAD application schema and normal `app_dev` / `app_test` / `app_prod` connections exist.

Current scripts:

- `create-schema-user.sql`
- `drop-schema-user.sql`
- `grant-schema-privileges.sql`
- `grant-email-privileges.sql`, only for a schema that sends email: `CREATE JOB`, and access to one mail
  server on one port. Run it with `bin/grant-email-privileges.sh` (see below)

## How To Run

Run these scripts manually from SQLcl while connected as an admin-capable user.

Example:

```bash
sql admin@myadb_high
@admin/create-schema-user.sql
@admin/grant-schema-privileges.sql
```

Each of these scripts ends its SQLcl session, so connect again before the next one. The grant scripts
can be run again safely.

## Email

For an application that sends email, run this after the scripts above. `admin` is the name of an ADMIN
connection in `config/connections.conf`:

```bash
bin/grant-email-privileges.sh --env admin --schema ROAD_KIT_DEV --host <mail server>
```

Without `--host` it uses `EMAIL_HOST`, if `config/local.env` is loaded. It uses `bin/run-sql.sh`, so the run is guarded and logged. It is the one exception to the rule below.

Then the mail server's user name and password are saved in the schema with
`bin/set-mail-credential.sh`. That script calls `DBMS_CLOUD.CREATE_CREDENTIAL`, so the schema needs this
grant from ADMIN while the script runs:

```sql
grant execute on dbms_cloud to ROAD_KIT_DEV;
```

`DBMS_CLOUD` can also reach cloud storage and other cloud services, which the application does not need.
Nothing else in road-kit uses it, so the grant can be taken back afterwards with
`revoke execute on dbms_cloud from ROAD_KIT_DEV`, and given again to change the password. This was
done for `ROAD_KIT_DEV` on 25 December 2026: after the grant was taken back, the credential still worked
and the mail server accepted a test email.

Before dropping a schema that has the email grants, remove its network access. The end of
`grant-email-privileges.sql` gives the statements. Dropping the schema does not remove it.

## Important Rule

Do **not** run these scripts through `bin/run-sql.sh`, except the email one above.

`bin/run-sql.sh` is reserved for normal application-schema deployment and test execution through named app connections such as:

- `app_dev`
- `app_test`
- `app_prod`

The admin scripts are bootstrap operations and sit outside that contract.
