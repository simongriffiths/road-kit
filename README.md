# road-kit

[![Checks](https://github.com/simongriffiths/road-kit/actions/workflows/checks.yml/badge.svg?branch=main)](https://github.com/simongriffiths/road-kit/actions/workflows/checks.yml)

road-kit is a working framework for building web applications on Oracle Autonomous Database. The
database holds the data, the business rules and the REST API, and it also serves the React user
interface. There is no separate application server to run.

ROAD stands for React, ORDS, Autonomous Database. ORDS (Oracle REST Data Services) is part of
Autonomous Database and provides REST endpoints that call PL/SQL packages.

Use road-kit in two ways:

- **As a reference.** It has a small todo application that shows each part of the framework in use.
- **As a starting point.** Copy the repository and replace the todo application with your own.

## How it works

```mermaid
flowchart LR
  B[Browser: React app] -->|HTTPS| O
  A[Agent: command line and API key] -->|HTTPS| O
  subgraph ADB[Oracle Autonomous Database]
    O[ORDS: REST API and UI files] --> P[PL/SQL packages: rules and permissions]
    P --> T[(Tables, decisions and audit)]
  end
```

1. ORDS checks the caller's token and passes the request to a short handler.
2. The handler establishes who the caller is, and calls one PL/SQL package.
3. The package checks the caller's permissions and the business rules. It then accepts or rejects the
   request, and records the decision.

People and agents use the same API, so the same rules apply to both.

## What is included

| Part | What it does |
|---|---|
| Sign-in | Passwords for development, and passkeys. Each person and agent has roles and permissions in the database |
| Governed actions | Each change is a named action with declared rules. A refusal comes back with the rule and a message, and is recorded |
| Contract | One JSON document describes every action, view and rule. The API publishes it, and scripts check it against the deployed endpoints |
| Safe retries | A repeated request returns the first answer. A change based on out-of-date data is refused |
| Agents | A person can create an agent, give it an API key and revoke the key. In the todo application, an agent works on its owner's list, and the Activity page shows what each of them did. A command-line client and a generated skill are included |
| User interface | React, TypeScript, Tailwind CSS and shadcn/ui, with light and dark themes. An app sets its own look in one CSS file |
| Deployment | Scripts that deploy the schema, API and interface, refuse the wrong database, log each run and record which commit was deployed |
| Tests | PL/SQL, HTTP, browser and agent tests that run against a deployed application |

## Getting started

You need an Autonomous Database that runs Oracle AI Database 26ai, SQLcl and Node.js.

Node.js is a development tool here. It runs on your own computer, to build the user interface and to run
the checks and tests. Production does not use it: the built interface is a set of static files, which ORDS
serves from the database.

[Getting started](docs/getting-started.md) takes you from an empty schema to the todo application
running in your own database.

[Starting an application](docs/starting-an-app.md) then turns a copy of road-kit into your own
application, with a small reading list as the example.

## Repository layout

| Folder | Contents |
|---|---|
| `db/` | Tables, views, triggers and PL/SQL packages |
| `api/` | ORDS modules and the route list that some of them are generated from |
| `contract/` | The todo application's contract, and the parts that the framework supplies |
| `hello_world/` | The React application and its browser tests |
| `deploy/` | Ordered deploy and drop scripts |
| `bin/` | Scripts to run SQL, deploy, test and manage people |
| `admin/` | Scripts that an administrator runs once to create the schema |
| `plugins/road/` | A Claude Code plugin: known problems with Oracle, ORDS and React, by topic |
| `skills/`, `tools/` | Skills for coding agents, and the `road-cli` command-line client |
| `test/` | Test suites, apart from the browser tests |
| `spec/` | The rules of the framework |

## Documentation

- [Specification index](spec/framework-spec-index-v1.md): every spec, and a reading order
- [Governed Surface Contract](spec/governed-surface-contract-v1.md): how actions, views and rules are
  declared
- [UI theme and app shell](spec/ui-theme-and-shell-v1.md): how to give an application its own look
- [Build lessons](spec/road-stack-build-lessons.md): problems met with Oracle, ORDS, SQLcl and React, and
  what to do about each. They are skills in the `road` plugin, and the page says how to install it
- [Pattern catalogue](PATTERNS.md): the reusable parts, and where each one is in the code

## Status

road-kit is in use as the base for several applications and is still changing. Check these points
before you rely on it:

- The password sign-in is for development. Passkey sign-in is included and tested.
- The profile for an external provider (Auth0) is experimental. A full deployment with it has not been
  tested, and a first deployment is expected to stop at `deploy/create/99_verify.sql`, which looks for
  settings that only the built-in sign-in creates.
- No single script runs the whole deployment and all the tests. Run the steps by hand, in the order in
  the [pipeline spec](spec/cicd-pipeline-v1.md).
- There is no row-level security and no support for several tenants.
  [Known gaps](spec/identity-model-gaps.md) says what an application has to add.
- The scripts are developed and run on macOS. The offline checks also run on Linux, on GitHub. The other
  scripts have not been tested on Linux or Windows.

## Licence

Apache License 2.0. See [LICENSE](LICENSE).
