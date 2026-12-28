# Starting an application from road-kit

This guide turns a copy of road-kit into your own application. The example is a reading list. Each
person keeps a list of books, and the database refuses a book that is already on their list.

You rename the copy, remove the todo application, and add one table, one action, one view and one
screen. You then deploy it to a new schema.

Follow [Getting started](getting-started.md) first. It has the tools you need, and it lets you see the todo
application running before you replace it.

The steps in sections 2 to 7 were run on 26 December 2026, on a fresh copy of road-kit and a new, empty
schema. The checks and tests passed, and the new screen worked in a browser against the deployed API. Two
steps were done another way: the schema was created without a password, for a deploy user to connect
through, and `bin/set-principal-password.sh` was not run.

## 1. Choose the names

| Name | In this guide | Where it is used |
|---|---|---|
| Application name | `reading_list` | The React folder, the contract file and the interface's web address |
| Base path | `reading` | The first part of every address: `/ords/reading/` |
| Display name | Reading List | The top bar, the page titles and the sign-in page |

Use lower-case letters, digits and underscores for the first two. A base path can be used by only one
schema in a database, so choose one that no other schema uses.

If real people will use the application, also choose a web address for it, such as
`https://reading.example.com`, and put a proxy there that passes requests on to the database. All the
applications on one database share the database's own address. A browser treats them as one site, so a
page of one could read the sign-in token of another. Set the address in `config/local.env` before the
first deploy, because a deploy does not change it later:

```bash
export PASSKEY_DOMAIN=reading.example.com
export PASSKEY_ORIGINS=https://reading.example.com
```

Section 11.5.3 of `spec/authentication-spec-v1.md` has the rules for the proxy. An application that is
only for development can use the database's address and leave these out.

## 2. Copy and rename

Clone road-kit into a folder for your application:

```bash
git clone https://github.com/simongriffiths/road-kit.git reading-list
```

```bash
cd reading-list
```

Run every later command from this folder. Keep road-kit as a second remote, so that you can look at its
files later:

```bash
git remote rename origin road-kit
```

Create an empty repository for your application and add it as `origin` when you are ready to push. Keep
the `LICENSE` file, because road-kit's licence applies to the code you copied.

Rename the React folder and the contract:

```bash
git mv hello_world reading_list
```

```bash
git mv contract/hello_world.gsc.json contract/reading_list.gsc.json
```

Change the two names in the files that use them:

```bash
git grep -lE 'hello_world|hello_api' -- . ':!spec' ':!docs' ':!*/src/theme.css' ':!*/scripts/check-theme-tokens.mjs' | xargs sed -i '' -e 's/hello_world/reading_list/g' -e 's/hello_api/reading/g'
```

The command leaves out `theme.css` and `check-theme-tokens.mjs`. `theme.css` has to stay identical to
road-kit's copy, and the check looks for that copy by its original name.

`road.config` now has your names. The generators and the deploy scripts read them from there.

Commit the rename before you go on, because git does not delete files that have uncommitted changes:

```bash
git commit -qam "Rename road-kit to reading_list"
```

Remove road-kit's specs and its plugin. They describe road-kit, and a copy goes out of date. The two
`.schema.json` files stay in `spec/`, because the contract checks load them:

```bash
git rm -rq 'spec/*.md' plugins .claude-plugin
```

Find the road-kit commit your copy came from:

```bash
git rev-parse --short road-kit/main
```

Record it in `AGENTS.md`, and replace the lines there that point to files in `spec/`. For example, with
your own commit in place of `1a2b3c4`:

```markdown
This application was built from road-kit commit `1a2b3c4`. road-kit's specs are not copied here. Read them
at https://github.com/simongriffiths/road-kit/tree/main/spec, starting with `framework-spec-index-v1.md`.
For the version this application was built on, run `git show 1a2b3c4:spec/<file>`. A comment that cites a
spec not in this repository means road-kit's file.
```

```bash
git commit -qam "Read road-kit's specs in road-kit"
```

## 3. Remove the todo application

Delete its database objects, API module and deploy scripts:

```bash
git rm -rq db/tables/demo_todos.* db/triggers/demo_todos_updated_at.* db/package_specs/demo_todo_api* db/package_bodies/demo_todo_api* db/package_specs/demo_activity_api* db/package_bodies/demo_activity_api* db/indexes/road_decisions_principal.* api/modules/todos api/modules/activity deploy/create/97_demo.sql deploy/drop/97_demo.sql
```

Delete its screens:

```bash
git rm -rq reading_list/src/api/todos.ts reading_list/src/components/todos reading_list/src/hooks/useTodos.ts reading_list/src/hooks/useHomeSummary.ts reading_list/src/pages/TodosPage.tsx reading_list/src/pages/HomePage.tsx reading_list/src/api/activity.ts reading_list/src/components/activity reading_list/src/hooks/useActivity.ts reading_list/src/pages/ActivityPage.tsx
```

The Agents page stays, and has a link to the Activity page. Take the link out:

```bash
sed -i '' -e '/See activity/d' -e '/import { Link }/d' reading_list/src/pages/AgentsPage.tsx
```

Delete the tests and the agent skill that need it:

```bash
git rm -rq reading_list/e2e/todos.smoke.spec.ts reading_list/e2e/shell.smoke.spec.ts reading_list/e2e/agents.smoke.spec.ts reading_list/e2e/activity.smoke.spec.ts test/endpoint/todos.endpoint.sh test/agents bin/run-agent-tests.sh skills/hello_world bin/run-skill-acceptance.sh test/skill/decisions.sql test/skill/verify.mjs
```

Three shared files still mention it. Take its tests out of the two test lists. The second command also removes the role permission test, which
needs an administrator-only permission. Put that line back when your application has one, and change the
names in `test/endpoint/admin-permissions.endpoint.sh`.

```bash
sed -i '' -e '/demo_todo_api_test/,/^commit/d' -e '/demo_activity_api_test/,/^commit/d' test/plsql/run-framework-tests.sql
```

```bash
sed -i '' -e '/admin-permissions.endpoint.sh/d' -e '/^# The demo application/,/todos.endpoint.sh/d' test/endpoint/00_endpoint.sh
```

The tests make people and remove them afterwards. Tell the clean-up to remove their books:

```bash
sed -i '' 's/demo_todos/books/' bin/test-principals.sh
```

The interface does not build again until you add a screen in section 6.

## 4. Set the look

Replace the `app` object in `reading_list/src/config/app.ts`:

<!-- file: reading_list/src/config/app.ts, replace the app object -->
```ts
export const app = {
  name: 'Reading List',
  description: 'The books you want to read.',
  // 'topbar' suits up to about six sections; 'sidebar' suits more.
  layout: 'topbar' as 'topbar' | 'sidebar',
  nav: [
    { to: '/', label: 'Books', icon: 'list' }
  ] as NavItem[],
  points: [
    'Your list is private to you.',
    'Add the books you want to read, and see them in one list.'
  ],
  // How a person connects an agent with a key, shown on the Agents page: the folder they cloned, the
  // command in it, and the page that explains the setup.
  cli: {
    folder: 'reading-list',
    command: 'tools/road-cli/road-cli',
    setupUrl: 'https://github.com/simongriffiths/road-kit/blob/main/tools/road-cli/README.md#set-up-road-cli-on-a-computer'
  }
};
```

The Agents page uses `cli` when agents are switched on. Change `command` if you rename the command, and
change `setupUrl` when you have your own setup page.

Change the page title in `reading_list/index.html` too. Set your colours in `reading_list/src/brand.css`.
This example changes the main colour in both themes:

<!-- file: reading_list/src/brand.css -->
```css
:root {
  --primary: #2f5d8a;
}

:root.dark {
  --primary: #8ab4de;
}
```

The interface build checks the contrast of your colours. road-kit's `spec/ui-theme-and-shell-v1.md` section 3 lists
what you can change.

## 5. Add a table, an action and a view

An **action** changes data, and a **view** reads it. Both are PL/SQL functions. A contract describes them,
and the REST handlers are generated from a route list.

### 5.1 The table

Create `db/tables/books.create.sql`:

<!-- file: db/tables/books.create.sql -->
```sql
begin
  execute immediate q'[
    create table books (
      book_id            number generated always as identity,
      owner_principal_id number not null references road_principals,
      title              varchar2(200 char) not null,
      author             varchar2(200 char),
      created_at         timestamp with time zone default systimestamp not null,
      constraint books_pk primary key (book_id)
    )
  ]';
exception
  when others then
    if sqlcode != -955 then
      raise;
    end if;
end;
/

comment on table books is 'One book on a person''s reading list.';
comment on column books.owner_principal_id is 'The person whose list it is, taken from the session.';
```

The script ignores the error for a table that already exists, so you can run a deploy again. To change the
table later, write a separate `ALTER TABLE` script.

### 5.2 The package

Create `db/package_specs/book_api.pks`:

<!-- file: db/package_specs/book_api.pks -->
```sql
create or replace package book_api as

  -- books.list: GET /books/   requires book.list. The caller's newest 100 books.
  function list_books return clob;

  -- books.add: POST /books/   requires book.create; Idempotency-Key
  -- p_body: { "title": "...", "author": "..." }. Rule: BOOK_LISTED.
  function add_book(p_body in json, p_idempotency_key in varchar2) return json;

end book_api;
/
```

Create `db/package_bodies/book_api.pkb`:

<!-- file: db/package_bodies/book_api.pkb -->
```sql
create or replace package body book_api as

  c_add constant varchar2(30) := 'books.add';

  function list_books return clob is
    l_items json;
  begin
    road_ctx_pkg.require_permission('book.list');

    select nvl(json_arrayagg(
             json_object(
               'book_id'    value book_id,
               'title'      value title,
               'author'     value author,
               'created_at' value to_char(sys_extract_utc(created_at), 'YYYY-MM-DD"T"HH24:MI:SS.FF3"Z"')
               returning json)
             order by created_at desc, book_id desc returning json), json('[]'))
      into l_items
      from (select b.book_id, b.title, b.author, b.created_at
              from books b
             where b.owner_principal_id = road_ctx_pkg.principal_id
             order by b.created_at desc, b.book_id desc
             fetch first 100 rows only);

    return road_surface_api.envelope(
      json_object('items' value l_items returning json),
      'Results are limited to the newest 100 books on your own list.');
  end list_books;

  function add_book(p_body in json, p_idempotency_key in varchar2) return json is
    l_key      varchar2(400) := trim(p_idempotency_key);
    l_title    varchar2(4000);
    l_author   varchar2(4000);
    l_prior    json;
    l_existing number;
    l_id       number;
  begin
    road_ctx_pkg.require_permission('book.create');

    -- A badly formed call is an error, and answers 400.
    if l_key is null then
      road_surface_api.bad_request('The Idempotency-Key header is required');
    end if;
    l_title := trim(json_value(p_body, '$.title'));
    l_author := trim(json_value(p_body, '$.author'));
    if l_title is null or length(l_title) > 200 then
      road_surface_api.bad_request('title is required, up to 200 characters');
    end if;
    if length(l_author) > 200 then
      road_surface_api.bad_request('author may be up to 200 characters');
    end if;

    -- A repeated request gets its first answer again.
    l_prior := road_decision_api.prior_outcome(c_add, l_key);
    if l_prior is not null then
      return l_prior;
    end if;

    -- A broken rule is a decision, and answers 200 with the rule and a message.
    savepoint sp_add_book;
    select min(book_id) into l_existing
      from books
     where owner_principal_id = road_ctx_pkg.principal_id
       and lower(title) = lower(l_title);
    if l_existing is not null then
      rollback to savepoint sp_add_book;
      return road_surface_api.reject(c_add,
        road_decision_api.rejection('BOOK_LISTED', 'This book is already on your list.',
                                    false, json('[' || l_existing || ']')),
        p_idempotency_key => l_key);
    end if;

    insert into books (owner_principal_id, title, author)
    values (road_ctx_pkg.principal_id, l_title, l_author)
    returning book_id into l_id;

    return road_surface_api.accept(c_add,
      json_object('book_id' value l_id, 'title' value l_title returning json),
      json('[' || l_id || ']'), l_key);
  exception
    -- Another request with the same key finished first.
    when dup_val_on_index then
      rollback to savepoint sp_add_book;
      return road_decision_api.prior_outcome(c_add, l_key);
  end add_book;

end book_api;
/
```

The package checks the permission itself, takes the owner from the session, and never commits. ORDS commits
when the request succeeds.

### 5.3 The contract

Replace the contents of `contract/reading_list.gsc.json`:

<!-- file: contract/reading_list.gsc.json -->
```json
{
  "x-road-include": ["road-agents", "road-passkeys", "road-session"],
  "schema_version": "0.3.0",
  "gsc_definition_version": "0.1.0",
  "surface": {
    "id": "reading_list",
    "title": "Reading List",
    "description": "Each person's list of books to read."
  },
  "envelope": {
    "contract_version": "0.1.0",
    "identity": {
      "established_from": ["jwt"],
      "principal_key": ["issuer", "subject"],
      "system_processes": "run_as_system_owner",
      "description": "People sign in and get a JWT. The owner of every book is the caller, taken from the session."
    },
    "versioning": {
      "response_field": "contract_version",
      "discovery": { "rest": { "method": "GET", "path": "/contract/" } },
      "expected_major_header": "Accept-Version"
    },
    "metadata_format": "json-schema-2020-12",
    "bindings": ["rest"],
    "public_entries": []
  },
  "state": {
    "actions": [
      {
        "id": "books.add",
        "title": "Add a book",
        "description": "Add a book to the caller's list.",
        "action_resource": { "rest": { "method": "POST", "path": "/books/" } },
        "authority": {
          "operational_authority": "Reading List, book_api",
          "actor": {
            "model": "authenticated",
            "required_permissions": ["book.create"],
            "attribution_required": true
          }
        },
        "changes_existing_record": false,
        "request": {
          "idempotency": {
            "strategy": "idempotency_key",
            "header": "Idempotency-Key",
            "retention": "indefinitely",
            "replays": "accepted_only"
          },
          "body": {
            "type": "object",
            "additionalProperties": false,
            "required": ["title"],
            "properties": {
              "title": { "type": "string", "minLength": 1, "maxLength": 200 },
              "author": { "type": "string", "maxLength": 200 }
            }
          }
        },
        "preconditions": {
          "current_state_recheck": true,
          "evaluation": "first_failure",
          "rules": [
            {
              "id": "BOOK_LISTED",
              "kind": "integrity",
              "description": "The caller's list has no other book with this title.",
              "consumer_visible": true
            }
          ]
        },
        "outcomes": {
          "accepted": {
            "description": "The book is on the caller's list.",
            "result": {
              "type": "object",
              "required": ["book_id", "title"],
              "properties": {
                "book_id": { "type": "integer" },
                "title": { "type": "string" }
              }
            }
          },
          "rejections": [
            { "rule_id": "BOOK_LISTED", "retryable": false, "discloses_ids": true }
          ],
          "non_disclosing": false
        },
        "audit": {
          "record": "road_decisions",
          "fields": ["principal", "action_id", "contract_version", "decision", "rule_ids", "record_ids", "idempotency_key", "decided_at"]
        },
        "events": { "emitted": [] }
      }
    ]
  },
  "publication": {
    "provisional": true,
    "views": [
      {
        "id": "books.list",
        "title": "List books",
        "meaning": "The newest 100 books on the caller's list, newest first.",
        "resource": { "rest": { "method": "GET", "path": "/books/" } },
        "authority": {
          "actor": {
            "model": "authenticated",
            "required_permissions": ["book.list"],
            "attribution_required": false
          }
        },
        "result": {
          "type": "object",
          "required": ["items"],
          "properties": {
            "items": {
              "type": "array",
              "items": {
                "type": "object",
                "required": ["book_id", "title", "created_at"],
                "properties": {
                  "book_id": { "type": "integer" },
                  "title": { "type": "string" },
                  "author": { "type": ["string", "null"] },
                  "created_at": { "type": "string", "format": "date-time" }
                }
              }
            }
          }
        },
        "keys": { "identity": ["book_id"] },
        "time": {
          "stated_as": "timestamp",
          "granularity": "response",
          "response_fields": ["as_at"]
        },
        "scope": { "access_rules_apply": true, "statement_field": "scope" }
      }
    ]
  }
}
```

The first line brings in the parts of the contract for the framework's own endpoints. Keep it.

Check the contract, and generate the script that loads it:

```bash
node scripts/validate-gsc-contract.mjs contract/reading_list.gsc.json
```

```bash
node scripts/contract-to-sql.mjs
```

### 5.4 The routes

In `api/routes.mjs`, replace the whole `todos` entry with this one, and delete the `activity` entry. Leave
the `agents` and `passkeys` entries as they are.

<!-- file: api/routes.mjs, replace the todos entry -->
```js
  {
    name: 'books',
    base: '/api/v1/books/',
    comment: 'Books on a reading list',
    routes: [
      { pattern: '/', method: 'GET', id: 'books.list', kind: 'view',
        call: 'book_api.list_books' },
      { pattern: '/', method: 'POST', id: 'books.add', kind: 'action', idempotency: true,
        call: 'book_api.add_book(json(:body_text), :idempotency_key)' },
    ],
  },
```

Generate the ORDS modules:

```bash
node scripts/generate-modules.mjs
```

ORDS also needs to know which permission opens these addresses. Create
`api/modules/books/privileges.create.sql`:

<!-- file: api/modules/books/privileges.create.sql -->
```sql
whenever oserror exit failure rollback
whenever sqlerror exit failure rollback

begin
  ords.delete_privilege(p_name => 'book.rw');
exception
  when others then
    null;
end;
/

declare
  l_roles    owa.vc_arr;
  l_patterns owa.vc_arr;
begin
  l_patterns(1) := '/api/v1/books/*';
  ords.define_privilege(
    p_privilege_name => 'book.rw',
    p_roles          => l_roles,
    p_patterns       => l_patterns,
    p_label          => 'Books',
    p_description    => 'Protects the book endpoints');
  commit;
end;
/
```

### 5.5 The deploy script

`deploy/create/00_full.sql` deploys the framework. Your own objects go in a second script, which keeps them
apart from road-kit's. Create `deploy/create/97_app.sql`:

<!-- file: deploy/create/97_app.sql -->
```sql
whenever oserror exit failure rollback
whenever sqlerror exit failure rollback

-- Deploys the reading list: its table, package, permissions, API and contract.

@bin/sql/log BEGIN db/tables/books.create.sql
@db/tables/books.create.sql
@bin/sql/log END db/tables/books.create.sql
@bin/sql/log BEGIN db/package_specs/book_api.pks
@db/package_specs/book_api.pks
@bin/sql/log END db/package_specs/book_api.pks
@bin/sql/log BEGIN db/package_bodies/book_api.pkb
@db/package_bodies/book_api.pkb
@bin/sql/log END db/package_bodies/book_api.pkb

insert into road_permissions (permission_name, description, is_reserved)
select p.name, p.descr, 'N' from (
  select 'book.rw' as name, 'Reach the book endpoints' as descr from dual union all
  select 'book.list',       'List your own books'               from dual union all
  select 'book.create',     'Add a book to your own list'       from dual
) p
 where not exists (select 1 from road_permissions x where x.permission_name = p.name);
commit;

-- Every signed-in person has the role "user". The last permission lets people manage their own passkeys.
insert into road_role_permissions (role_name, permission_name)
select 'user', p.name from (
  select 'book.rw' as name from dual union all
  select 'book.list'        from dual union all
  select 'book.create'      from dual union all
  select 'road.passkey.self_serve' from dual
) p
 where not exists (select 1 from road_role_permissions x
                    where x.role_name = 'user' and x.permission_name = p.name);
commit;

@bin/sql/log BEGIN api/modules/books/module.create.sql
@api/modules/books/module.create.sql
@bin/sql/log END api/modules/books/module.create.sql
@bin/sql/log BEGIN api/modules/books/privileges.create.sql
@api/modules/books/privileges.create.sql
@bin/sql/log END api/modules/books/privileges.create.sql
@bin/sql/log BEGIN deploy/create/generated/96_contract.sql
@deploy/create/generated/96_contract.sql
@bin/sql/log END deploy/create/generated/96_contract.sql
```

Write a matching script in `deploy/drop/` when you need one. It has to run before
`deploy/drop/00_full.sql`, as road-kit's `deploy/drop/97_demo.sql` does.

## 6. Add a screen

Create `reading_list/src/api/books.ts`, which calls the API:

<!-- file: reading_list/src/api/books.ts -->
```ts
import { apiRequest } from './client';
import type { GovernedOutcome } from '../types/api';

export interface Book {
  book_id: number;
  title: string;
  author: string | null;
  created_at: string;
}

export const listBooks = () => apiRequest<{ items: Book[] }>('/books/');

export function addBook(fields: { title: string; author?: string }, key: string) {
  return apiRequest<GovernedOutcome>('/books/', {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', 'Idempotency-Key': key },
    body: JSON.stringify(fields)
  });
}
```

Create `reading_list/src/hooks/useBooks.ts`, which holds the list and handles each answer:

<!-- file: reading_list/src/hooks/useBooks.ts -->
```ts
import { useCallback, useEffect, useState } from 'react';

import { addBook, listBooks } from '../api/books';
import type { Book } from '../api/books';
import { isAccepted, refusalText } from '../utils/outcome';

export function useBooks() {
  const [books, setBooks] = useState<Book[] | null>(null);
  const [notice, setNotice] = useState<string | null>(null);
  const [key, setKey] = useState(() => crypto.randomUUID());

  const load = useCallback(async () => {
    try {
      setBooks((await listBooks()).items);
    } catch {
      setNotice('Could not read your books.');
      setBooks((was) => was ?? []);
    }
  }, []);

  useEffect(() => { void load(); }, [load]);

  // Returns true when the book was added. The key changes only then, so that sending the same
  // book again after a lost answer does not add it twice.
  async function add(title: string, author: string): Promise<boolean> {
    try {
      const outcome = await addBook({ title, ...(author ? { author } : {}) }, key);
      if (!isAccepted(outcome)) {
        setNotice(refusalText(outcome));
        return false;
      }
      setNotice(null);
      setKey(crypto.randomUUID());
      await load();
      return true;
    } catch {
      setNotice('Something went wrong. Try again.');
      return false;
    }
  }

  return { books, notice, add };
}
```

Create `reading_list/src/pages/BooksPage.tsx`:

<!-- file: reading_list/src/pages/BooksPage.tsx -->
```tsx
import { useEffect, useState } from 'react';
import type { FormEvent } from 'react';

import { DataList, DataRow } from '../components/road/DataList';
import { EmptyState } from '../components/road/EmptyState';
import { Notice } from '../components/road/Notice';
import { PageHeader } from '../components/road/PageHeader';
import { Button } from '../components/ui/button';
import { Input } from '../components/ui/input';
import { Label } from '../components/ui/label';
import { Skeleton } from '../components/ui/skeleton';
import { pageTitle } from '../config/app';
import { useBooks } from '../hooks/useBooks';

export function BooksPage() {
  const { books, notice, add } = useBooks();
  const [title, setTitle] = useState('');
  const [author, setAuthor] = useState('');
  const [busy, setBusy] = useState(false);

  useEffect(() => { document.title = pageTitle('Books'); }, []);

  async function submit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    setBusy(true);
    if (await add(title.trim(), author.trim())) {
      setTitle('');
      setAuthor('');
    }
    setBusy(false);
  }

  return (
    <>
      <PageHeader description="The books you want to read." title="Books" />
      {notice ? <Notice kind="warning">{notice}</Notice> : null}

      <form className="flex flex-wrap items-end gap-3" onSubmit={submit}>
        <div className="flex flex-1 basis-60 flex-col gap-1.5">
          <Label htmlFor="book-title">Title</Label>
          <Input id="book-title" maxLength={200} onChange={(e) => setTitle(e.target.value)} required value={title} />
        </div>
        <div className="flex flex-1 basis-60 flex-col gap-1.5">
          <Label htmlFor="book-author">Author</Label>
          <Input id="book-author" maxLength={200} onChange={(e) => setAuthor(e.target.value)} value={author} />
        </div>
        <Button disabled={busy} type="submit">Add book</Button>
      </form>

      {books === null ? <Skeleton className="h-40 w-full rounded-xl" /> : null}
      {books?.length === 0 ? <EmptyState>Your list is empty.</EmptyState> : null}
      {books && books.length > 0 ? (
        <DataList
          groups={[{ rows: books.map((b) => <DataRow key={b.book_id} secondary={b.author ?? undefined} title={b.title} />) }]}
          label="Books"
        />
      ) : null}
    </>
  );
}
```

Use it in `reading_list/src/router.tsx`. This command removes the todo and activity pages and puts the
new page at the application's first address:

```bash
sed -i '' -e '/TodosPage/d' -e '/ActivityPage/d' -e 's/HomePage/BooksPage/g' reading_list/src/router.tsx
```

The browser sign-in tests look for the todo application's greeting or welcome. Change them to look for the new heading:

```bash
sed -i '' 's#/Good (morning|afternoon|evening)|Welcome to/#/Books/#' reading_list/e2e/login.smoke.spec.ts reading_list/e2e/passkeys.smoke.spec.ts
```

Run the checks that need no database:

```bash
(cd reading_list && npm ci)
```

```bash
bin/run-offline-checks.sh
```

GitHub runs the same script each time you push, if Actions is on for your repository.

Then add your new files and commit your work. The deploy records the commit it came from.

## 7. Deploy

Follow steps 3 to 6 of [Getting started](getting-started.md) to create a schema, save the connection and
set your values. Use a new schema and a new connection name for this application. Then load your settings
and deploy:

```bash
source config/local.env
```

```bash
bin/render-auth-config.sh --env dev
```

```bash
bin/run-sql.sh --env dev --script deploy/create/00_full.sql
```

```bash
bin/ensure-auth-key.sh --env dev
```

```bash
bin/run-sql.sh --env dev --script deploy/create/80_standalone.generated.sql
```

```bash
bin/run-sql.sh --env dev --script deploy/create/97_app.sql
```

```bash
bin/deploy-react.sh --env dev --app reading_list
```

```bash
bin/set-principal-password.sh --env dev --subject ADMIN
```

Check that the deployed endpoints and the contract agree:

```bash
node test/contract/check-contract-coverage.mjs --env dev
```

Open `https://<host>/ords/reading/ui/reading_list/` and sign in as `ADMIN`. Add a book, then add the same
title again. The page shows the database's reason for refusing it.

## 8. What to do next

- **Tests.** Write a PL/SQL test package and an endpoint test for your action. road-kit's
  `demo_todo_api_test` and `test/endpoint/todos.endpoint.sh` are examples to copy.
- **Changes to a record.** An action that changes an existing record also needs a read token, which stops
  one person overwriting another's change. `decide` in road-kit's `demo_todo_api` shows how, and
  road-kit's `spec/governed-surface-contract-v1.md` section 7 explains it.
- **Agents.** They are off until you give them a role. road-kit's `deploy/create/97_demo.sql` shows the role
  and permissions. The agent tests, the skill and `tools/road-cli/commands.js` are written for todos, so
  copy them from road-kit and change them.
- **Activity.** road-kit's `demo_activity_api` shows people what they and their agents did. To have the same
  page, copy the package, its index, its route, its contract entry and its screen from road-kit, and change
  the names of the actions and records.
- **Your own documentation.** Replace `README.md`, `docs/`, `PATTERNS.md` and `contract/checklist.md`, which
  describe road-kit. Update `AGENTS.md`, and remove its last section.
- **Sign-in.** The password sign-in is for development. Read road-kit's `spec/authentication-spec-v1.md` before other
  people use the application.

To see a file you removed, ask git for road-kit's copy:

```bash
git show road-kit/main:db/package_bodies/demo_todo_api.pkb
```

road-kit has no upgrade command. To take a later change from it, run `git fetch road-kit`, compare the files
and copy what you need.
