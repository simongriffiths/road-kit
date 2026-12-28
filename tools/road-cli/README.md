# road-cli

The command-line core for a road-kit application's agents (spec-patch-15). An agent, such as
Claude Code, uses it to work the application through its REST API as its own identity.

## For an application

1. Copy this folder into the application and rename `road-cli` to the application's command, such as `rt`.
2. Replace `commands.js` with the application's task commands: one per step of the work, each
   printing one short line. Export `app` (the settings folder name), `help`, `calls` (each command's
   `METHOD /path` resources, for the skill generator) and `commands`.
3. Write `skills/<app>/skill.config.mjs` and run `node scripts/generate-skill.mjs` on it; add
   `--check` to the release checks.
4. Set `road_config` `agents.role` to the application's agent role (include `session.me.read`), and
   grant `road.agent.self_serve` and `road.agents.rw` to the roles whose holders may create agents.
5. Set `cli` in the application's `src/config/app.ts` to the folder, the command and the setup page that
   the Agents page shows with a new key.

## Set up road-cli on a computer

An agent uses `road-cli` in a terminal, so set it up on the computer where the agent runs. These steps
are for macOS. They have not been tested on Linux or Windows.

### Install Node.js and get road-kit

1. Install git and [Node.js](https://nodejs.org/), version 20.19 or later in the 20 series, or 22.12 or
   later. This is the version that road-kit needs. `node --version` shows the version you have.
2. Get a copy of road-kit and open its folder:

   ```bash
   git clone https://github.com/simongriffiths/road-kit.git
   cd road-kit
   ```

3. Check that the command runs:

   ```bash
   tools/road-cli/road-cli help
   ```

There are no packages to install. For an application made from road-kit, use a copy of that application
and the command it has.

### Sign in

1. In the application, open Agents. Create an agent, then create a key for it. Name the key after the
   computer. The page shows the key once, with the commands for the next steps.
2. In the road-kit folder, run the first command from the page. It has this form:

   ```bash
   tools/road-cli/road-cli login --url https://<host>/ords/<alias>/api/v1
   ```

3. Paste the key when the command asks for it, and press Enter. The key does not appear as you paste it.
   The command prints `signed in as AGENT_<id>` and the name of the file that holds the key.
4. Check which agent the computer signs in as:

   ```bash
   tools/road-cli/road-cli whoami
   ```

   It prints `AGENT_<id>`. The Agents page shows the same ID beside the agent's name.

### Run it from any folder

This step is optional for you. An agent that uses the skill in `skills/` needs it, because the skill runs
`road-cli` by name. Put a link to the command in a folder that is on your `PATH`. This example uses
`~/.local/bin`. Run it in the road-kit folder:

```bash
mkdir -p ~/.local/bin
ln -s "$PWD/tools/road-cli/road-cli" ~/.local/bin/road-cli
```

If `road-cli help` then says `command not found`, add this line to `~/.zshrc` and open a new terminal:

```bash
export PATH="$HOME/.local/bin:$PATH"
```

The link stops working if you move or delete the road-kit folder.

### Where the key is kept

`road-cli` keeps the key in `~/.config/<app>/key`, which is `~/.config/road-kit-demo/key` for the todo
application. The same folder holds the web address and a short-lived token. Only your user account can read
the files. Set `ROAD_CLI_HOME` to use another folder, for example to sign in as a second agent on the same
computer. Signing in again replaces the key in the folder.

### Stop a key

On the Agents page, select Revoke beside the key. The key cannot be used to sign in again. A token that was
already issued works until it expires, which is within 15 minutes unless the application changes
`api_keys.token_minutes`. To remove the key from the computer as well, delete the folder that holds it.

## Exit codes

0 done, 1 error, 2 usage, 3 refused by a rule, 4 and up the application's own.
