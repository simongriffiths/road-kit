# Getting started

This guide deploys road-kit and its todo application to an empty schema in your own Autonomous
Database. At the end you can sign in, use the todo list and create an agent.

The deploy steps are the ones used to rebuild road-kit's development schema from empty on 20 December
2026. The guide as a whole has not yet been followed from a new clone by someone new to road-kit.

## 1. What you need

**A database**

- An Oracle Autonomous Database that runs Oracle AI Database 26ai. The framework uses SQL assertions,
  which earlier releases do not have.
- The ADMIN user's password, for steps 3 and 4 only.
- The database's wallet, downloaded as a zip file. Keep it outside the repository.

**A Mac with these tools**

- SQLcl, with `sql` on your path. Version 26.3 is the one in use.
- Node.js 20.19 or later in the 20 series, or 22.12 or later
- git, python3, openssl and curl

The offline checks also run on Linux. The other scripts have not been tested on Linux or Windows.

## 2. Get the code

```bash
git clone https://github.com/simongriffiths/road-kit.git
```

```bash
cd road-kit
```

Run every command in this guide from this folder. Keep it as a git clone, because the deploy records
the commit.

Install the user interface's packages:

```bash
(cd hello_world && npm ci)
```

## 3. Create the schema

An administrator does this once. Start SQLcl without a connection:

```bash
sql /nolog
```

At the SQLcl prompt, connect as ADMIN and create the schema user. Replace the wallet path, the
password and the service name. `mydb_medium` stands for a service name from the wallet's
`tnsnames.ora`.

```text
conn -cloudconfig /path/to/wallet.zip admin/<password>@mydb_medium
@admin/create-schema-user.sql
```

The script asks for a schema name, such as `ROAD_KIT_DEV`, and a password. Press Return to accept the
defaults for the other questions. SQLcl closes when the script ends.

## 4. Grant the privileges

Start SQLcl and connect as ADMIN again, and run the second script with the same schema name:

```text
conn -cloudconfig /path/to/wallet.zip admin/<password>@mydb_medium
@admin/grant-schema-privileges.sql
```

Two of the grants, `CREATE ANY CONTEXT` and `DROP ANY CONTEXT`, apply to the whole database. Oracle has
no version of them that is limited to one schema.

## 5. Save the connection

Start SQLcl again, and save a connection for the new schema:

```text
conn -cloudconfig /path/to/wallet.zip -save app_dev -savepwd ROAD_KIT_DEV/<password>@mydb_medium
exit
```

Tell road-kit to use it. Create the file `config/connections.conf` with this line:

```text
dev=app_dev
```

git ignores this file. Check the connection:

```bash
bin/run-sql.sh --env dev --script examples/verify-connection.sql
```

You may see a warning that `expect_db` is not set. It is an optional check that the connection reaches
the database you meant.

## 6. Set the values for your database

Your settings go in `config/local.env`, which git ignores. `road.config` needs no change for the todo
application. Copy the example:

```bash
cp config/local.env.example config/local.env
```

Set `ROAD_ORDS_HOST` to your database's web address, with `https://` and no slash at the end. It is the
first part of the address of Database Actions, up to and including `oraclecloudapps.com`. Leave
`AUTH_PROFILE` as `ords_local_jwt_scaffold`. Email is off unless you set it up in this file.

Load the file into your terminal. Do this again in each new terminal:

```bash
source config/local.env
```

## 7. Deploy the database and the API

Write the deploy files that hold your settings:

```bash
bin/render-auth-config.sh --env dev
```

Create the tables, packages and API:

```bash
bin/run-sql.sh --env dev --script deploy/create/00_full.sql
```

Create the key that signs sign-in tokens, then register the sign-in settings again:

```bash
bin/ensure-auth-key.sh --env dev
```

```bash
bin/run-sql.sh --env dev --script deploy/create/80_standalone.generated.sql
```

Add the todo application and load its contract:

```bash
bin/run-sql.sh --env dev --script deploy/create/97_demo.sql
```

Each run ends with `SUCCESS` or `FAILURE`, and prints the path of its log. If a run fails, stop and read
the log before you go on.

## 8. Deploy the user interface

```bash
bin/deploy-react.sh --env dev --app hello_world
```

This builds the React application and stores its files in the database.

## 9. Set the administrator's password

The deploy creates a user named `ADMIN` in the application. It is separate from the database's ADMIN
user, and has no password yet. This command asks for one:

```bash
bin/set-principal-password.sh --env dev --subject ADMIN
```

## 10. Check the deployment

```bash
bin/run-sql.sh --env dev --script test/smoke/00_smoke.sql
```

```bash
curl "$ROAD_ORDS_HOST/ords/hello_api/api/v1/health/"
```

Then open this address in a browser, with your own host, and sign in as `ADMIN`:

```text
https://<host>/ords/hello_api/ui/hello_world/
```

## 11. Things to try

- **An out-of-date edit.** Open Todos in two browser tabs. Start to edit a todo in the first tab. Change
  the same todo in the second tab and save it, then save the first. The database refuses the first
  edit, and the page keeps what you typed.
- **An agent.** Open Agents, create an agent and create a key for it. The page shows the
  commands that connect the agent, and [Set up road-cli](../tools/road-cli/README.md#set-up-road-cli-on-a-computer)
  explains them. The agent works on your todo list: add a todo on the Todos page, then
  complete it as the agent. Revoke the key to stop the agent.
- **The activity.** Open Activity. It lists what you and your agents did, and the changes that the database
  refused, with the reason for each. Add a todo with a title that is already on your list to see a refusal.
- **The contract.** Open `https://<host>/ords/hello_api/api/v1/contract/`. It lists every action and view,
  and the rules that can refuse a request.

`spec/automated-testing-strategy-v1.md` section 6 lists the test suites and the order to run them in.

## Problems

| What you see | What to do |
|---|---|
| Every signed-in request answers 401 just after the first deploy | ORDS can hold the earlier public key for a few minutes. Wait, then sign in again |
| 401 continues | Check that `ROAD_ORDS_HOST` is right, then repeat step 7 from `bin/render-auth-config.sh`. ORDS reads the public key from that address |
| `ROAD_ORDS_HOST must be set` or `AUTH_PROFILE must be set` | Run `source config/local.env` in this terminal |
| `GUARD REFUSED` | The message gives the reason. Check `config/connections.conf`: the connection must be listed there under the name you saved |
| ORA-20990 at the end of a run | An object in the schema is invalid. The log names it |
| An ORDS error about the URL mapping `hello_api` | Another schema in the same database already uses that address. Use a database without road-kit in it |

## Remove road-kit

These commands delete all of the application's data. Drop the todo application first:

```bash
bin/run-sql.sh --env dev --script deploy/drop/97_demo.sql
```

```bash
bin/run-sql.sh --env dev --script deploy/drop/00_full.sql
```

`admin/drop-schema-user.sql` then removes the schema user. Run it as ADMIN, as in step 3.

## Next steps

- `spec/framework-spec-index-v1.md` lists the specs and a reading order.
- `spec/ui-theme-and-shell-v1.md` section 3 says how to change the name, navigation and colours.
- `spec/governed-surface-contract-v1.md` section 5 says how to add an action or a view.
- [Starting an application](starting-an-app.md) turns a copy of road-kit into your own application.
