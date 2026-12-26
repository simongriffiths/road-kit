# Governed Surface Contract
**Version:** 1.0  
**Status:** Draft

---

## 1. Purpose

A Governed Surface Contract is a JSON document that describes everything an application lets its callers do and read through its API. It lists each action a caller may propose, the rules that decide the proposal, each view a caller may read, and what every answer looks like. The web client, agents and other programs all work to the same contract.

road-kit follows the Governed Surface Contract definition, version 0.1.0, which is a separate document. References to "the definition" in this spec and in the code mean that document. This spec describes how road-kit writes, checks, loads and serves a contract.

The database makes every decision. The contract describes those decisions, and road-kit does not generate the PL/SQL rules from it. An author has to keep the two in step. Section 9 lists what the scripts check.

The worked example is the todo demo: `contract/hello_world.gsc.json`, implemented by `demo_todo_api`.

---

## 2. Terms

| Term | Meaning |
|---|---|
| Surface | All the governed actions and views of one application |
| Governed action | One business operation, such as completing a todo. The caller proposes it and the database accepts or rejects it |
| Governed view | One published read, with a stated meaning, keys, time and scope |
| Outcome | The answer to a proposal: accepted with a result, or rejected with reasons. Both are HTTP 200 (`error-handling-contract-v1.md` section 3.2) |
| Precondition rule | A named rule that a proposal must satisfy, such as `STALE_TOKEN` |
| Read token | A value returned with a record. The database uses it to tell whether the record changed after the caller read it |

---

## 3. One Contract per Application

An application has one surface and one contract. The file is `contract/<APP_NAME>.gsc.json`, where `APP_NAME` comes from `road.config`. `scripts/contract-to-sql.mjs` looks for that name when no file is given. The table `road_contract` can hold only one row.

Some endpoints are outside the surface: health, sign-in, API key exchange, UI delivery, deployment and administration. The coverage check in section 9 lists each group with its reason.

### 3.1 Framework Fragments

road-kit supplies actions and views that several applications use. Their contract entries are in `contract/fragments/`:

| Fragment | Describes |
|---|---|
| `road-session` | The view of the signed-in user |
| `road-agents` | Creating and retiring agents and their API keys |
| `road-passkeys` | Adding, listing and removing passkeys |

An application includes the ones it uses by name:

```json
{
  "x-road-include": ["road-agents", "road-passkeys", "road-session"],
  "schema_version": "0.3.0"
}
```

`scripts/lib/contract-merge.mjs` adds each fragment's actions, views and public entries to the application's own. The validator, the SQL generator, the skill generator and the coverage check all use the merged document. A name with no matching file is an error.

`x-road-include` and every other top-level key that starts with `x-` is removed in the merge. The database serves a document without them.

---

## 4. Document Structure

The schema is `governed-surface-contract.schema.json`, version 0.3.0. It refuses unknown keys, apart from those that start with `x-`.

| Section | Holds |
|---|---|
| `schema_version` | The version of the schema the document is written to |
| `gsc_definition_version` | The version of the definition |
| `surface` | `id`, `title` and `description` of the application |
| `envelope` | What applies to the whole surface (section 4.1) |
| `state` | The governed actions, in `actions` (section 4.2) |
| `publication` | The governed views, in `views` (section 4.3) |

A document needs `state` or `publication`, or both.

### 4.1 Envelope

| Field | Meaning |
|---|---|
| `contract_version` | The version of this contract (section 6) |
| `identity` | How a caller is identified. Principals are keyed on issuer and subject |
| `versioning` | The response field that carries the version, the path that serves the contract, and the header a caller may use to state the major version it expects |
| `metadata_format` | Always `json-schema-2020-12` |
| `bindings` | How the surface can be reached: `rest`, `mcp` or `database`. The demo declares `rest` only |
| `public_entries` | Ids of the actions and views that need no sign-in. The demo has none |

### 4.2 Actions

| Field | Meaning |
|---|---|
| `id`, `title`, `description` | Identity and plain description. An id is never reused with another meaning |
| `action_resource` | The REST method and path, for example `POST /todos/{id}/completions/` |
| `authority` | Which package decides, and which permissions the caller needs |
| `changes_existing_record` | Whether the action needs a concurrency rule (section 7) |
| `request` | The JSON Schema of the body, and the idempotency strategy |
| `preconditions` | The rules, each with an `id`, a `description` and a `kind`: `integrity`, `access` or `concurrency` |
| `outcomes` | The accepted result, the possible rejections, and whether a rejection is hidden from the caller |
| `audit` | What the decision record holds |
| `events` | The events the action emits (section 8.1) |

An idempotency strategy is `idempotency_key`, which names a request header, or `natural_key`, which names the fields that identify the proposal. It also states how long keys are kept and whether rejections are replayed. `ords-api-design-standards-v1.md` section 6.6 gives the API rules.

A rule may also set `consumer_visible`. Set it to `true` for a rule that callers should be told about in advance, and to `false` for one they should not. Always set it. The schema describes a missing value as `false`, but the skill generator treats it as `true` and includes the rule.

### 4.3 Views

A view states its `meaning`, `keys`, `time` (what moment the data describes) and `scope` (which records the caller sees). A view that returns records an action can change also has `read_tokens`, which names the token field and the actions that accept it.

The publication section is provisional in the definition, so the schema requires `"provisional": true` in it. Its fields may change.

### 4.4 Content That Generated Files Leave Out

Two markers keep content out of the files generated for agents:

- A rule with `consumer_visible: false` is left out of the generated skill
- A request field with `x-mcp-exclude: true` is left out of the generated skill and the MCP descriptor

Neither marker hides anything from callers. `GET /contract/` is public and serves the whole merged document, both markers included. Do not put anything confidential in a contract.

---

## 5. Workflow

### 5.1 Adding or Changing an Action or View

1. Write the package function and its tests. `demo_todo_api` is the example to copy.
2. Write or change the entry in `contract/<APP_NAME>.gsc.json`, and set `contract_version` (section 6).
3. Validate the contract:

   ```bash
   node scripts/validate-gsc-contract.mjs contract/<APP_NAME>.gsc.json
   ```

4. Generate the script that loads it. This validates the contract again and writes nothing if there is a problem:

   ```bash
   node scripts/contract-to-sql.mjs
   ```

5. Load it into the database:

   ```bash
   bin/run-sql.sh --env dev --script deploy/create/generated/96_contract.sql
   ```

6. Add the route to `api/routes.mjs`, using the contract id, and generate the ORDS modules:

   ```bash
   node scripts/generate-modules.mjs
   ```

7. Run the changed `module.create.sql` with `bin/run-sql.sh`. For a new module, also write and run its `privileges.create.sql`. Privileges are not generated.
8. Generate the agent skill, if the application has one:

   ```bash
   node scripts/generate-skill.mjs skills/<app>/skill.config.mjs
   ```

9. Compare the contract with what is deployed:

   ```bash
   node test/contract/check-contract-coverage.mjs --env dev
   ```

`generate-modules.mjs --check` and `generate-skill.mjs <config> --check` write nothing. They fail if a generated file is out of date.

### 5.2 Loading in a Full Deploy

`96_contract.sql` is not part of `deploy/create/00_full.sql`. The demo loads its contract from `deploy/create/97_demo.sql`. An application that does not install the demo must run `96_contract.sql` itself.

### 5.3 Serving

`GET /api/v1/contract/` returns the loaded document and needs no token. Before any contract is loaded it returns 404 `NOT_FOUND` with the message "No contract has been loaded". Other endpoints still work, and state the constant `road_surface_api.c_framework_version` as their version.

---

## 6. Versions

A contract carries three version numbers:

| Field | Changes when |
|---|---|
| `contract_version` | The application's actions, views or rules change |
| `schema_version` | road-kit's schema changes. The schema accepts only its own version, so an existing contract must be updated to the new one |
| `gsc_definition_version` | road-kit moves to a new version of the definition |

`contract_version` has three parts, major, minor and patch. Raise the major version for a change that could make a correct caller propose something wrong or misread an answer. This is a convention. No script compares a contract with its previous version.

Every response from the surface carries `contract_version`. A caller may send `Accept-Version` with the version it was written for. The database compares the major part only, and answers 400 `VERSION_MISMATCH` if it differs. A request without the header is accepted. While the version is `0.x`, the check cannot detect a breaking change between two `0.x` versions.

`governed-state-contract.schema.json`, version 0.1.0, is the older schema for a single action. It is kept for the MCP projector (section 10). Write new contracts to the surface schema.

---

## 7. Concurrency and `changes_existing_record`

Set `changes_existing_record` to `true` when the outcome depends on the caller having seen the record's current state, such as revising a todo. The schema then requires at least one rule of kind `concurrency`. In the demo that rule is `STALE_TOKEN`: the caller sends the read token it was given, and the database refuses the proposal if the record has changed since.

Set it to `false` for:

- An action that creates a record
- An action that is not about one record the caller has read, such as `todos.purge`
- An action that always leads to the same end state, such as `agents.retire`. The agent ends up retired whatever changed in between, so a read token would add nothing

The third case does change an existing record, in spite of the field's name. The field states whether a concurrency rule is needed.

The schema checks that the rule is declared. It cannot check that the package applies it. Test each such action with a stale token, and check that nothing changed.

---

## 8. What road-kit Does Not Supply

### 8.1 Events

road-kit has no outbox and delivers no events. Every action in the demo and the fragments declares an empty `events.emitted`. A contract that declares events passes validation, but nothing sends them.

An application that declares events must build its own outbox. Write the event row in the same transaction as the change and its decision record, and deliver it after the commit. A rejected proposal must emit nothing.

### 8.2 Batches

The schema allows a `state.batch` section, which is provisional in the definition. road-kit has no batch mechanism: no batch endpoint, no operation limit and no dry run. An application that needs batches writes them as ordinary PL/SQL that calls its own actions. Leave `state.batch` out unless the application has built one.

---

## 9. What Is Checked

| Check | Needs a database | Finds |
|---|---|---|
| `scripts/validate-gsc-contract.mjs` | No | Schema errors, then the cross-references below |
| `scripts/generate-modules.mjs --check` | No | Module files that do not match `api/routes.mjs` |
| `scripts/generate-skill.mjs <config> --check` | No | Skill files that do not match the contract, and commands that call a resource the contract lacks |
| `test/contract/check-contract-coverage.mjs` | Yes, read only | Deployed handlers with no contract entry, entries with no handler, and a loaded version that differs from the file |

`validate-gsc-contract.mjs` exits with 0 for a valid contract, 1 with one `[FAIL]` line for each problem, and 2 when no file is given. It merges the fragments first. If the schema check finds problems, it reports those and stops. Otherwise it checks that:

- Every id is unique across actions and views
- Each REST method and path belongs to one entry
- Rule ids are unique within an action
- Each rejection names a declared precondition rule
- An action with hidden rejections has no rule marked `consumer_visible: true`. A rule that leaves the field out passes this check but still appears in the generated skill, so set `false` on every rule of such an action
- Each batch operation, and each action in a view's `read_tokens.changed_by`, is declared
- `public_entries` lists exactly the entries whose actor model is `public`

The validator implements only the JSON Schema keywords that road-kit's schemas use. It refuses a schema with any other keyword, so a rule is never skipped silently.

No script checks that the PL/SQL applies the declared rules, that an accepted result matches its declared schema, or that resource paths follow the naming rules. Those need tests and review. `contract/checklist.md` records the evidence for the demo.

---

## 10. MCP Descriptors

`scripts/project-mcp-descriptor.mjs` turns a contract into an MCP tool descriptor with `name`, `description` and `inputSchema`. It reads the older single-action schema, version 0.1.0, only. It cannot read a surface contract, and road-kit does not include an MCP server.

| Descriptor field | Source |
|---|---|
| `name` | `capability_id`, with dots and hyphens changed to underscores |
| `description` | `title`, or the action's `intent` when there is no title |
| `inputSchema` | The request body schema, without top-level properties marked `x-mcp-exclude` |

Everything else is left out, including the authority, preconditions, outcomes, audit and events. An agent that has only the descriptor is not told the rules or the possible rejections. The projector and the skill generator do not look for `x-mcp-exclude` inside nested objects.

`test/mcp/validate-mcp-descriptor-projection.mjs` tests it against a fixture.

---

## 11. What This Spec Does Not Cover

- Outcome shapes, decision records and error responses (see `error-handling-contract-v1.md`)
- URL structure, keys, read tokens and generated handlers (see `ords-api-design-standards-v1.md`)
- How the caller's identity is established (see `authentication-spec-v1.md` and `database-session-context-v1.md`)

---

## Version History

| Version | Date | Change |
|---|---|---|
| 1.0 | 2026-12-26 | First version |
