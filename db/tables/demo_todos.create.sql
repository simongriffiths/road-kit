-- The demo application's only table (spec-patch-08 section 4). Not framework: nothing in road-kit's
-- own surface references it, and deploy/create/00_full.sql does not create it -- only
-- deploy/create/97_demo.sql does, which adopters do not run.
--
-- The demo_ prefix is load-bearing. It makes a stray demo object visible in user_tables at a
-- glance, so "did the demo get deployed into an adopter's schema" is answerable by one query.
--
-- This is NOT a template to build on. An adopter copying the demo should copy the WIRING -- the
-- require_permission calls, the ownership filter, the read_token handling, the error routing --
-- and throw the domain away (spec-patch-08 section 11).
--
-- status DELETED is a soft delete. Hard deletion exists only behind demo_todo_api.purge, which is
-- the point: a reserved permission needs something genuinely irreversible to guard, or the
-- demonstration is theatre.
--
-- updated_at is trigger-maintained (coding-standards-v1.md section 5.5) and is exposed for display
-- only. It is NOT the concurrency mechanism -- the opaque read_token from road_audit_api is
-- (spec-patch-08 section 6.2). A client-supplied updated_at is rejected, never honoured.
-- ORA-955-tolerant, matching this table's own drop.sql.
begin
  execute immediate q'[
    create table demo_todos (
      todo_id            number generated always as identity,
      owner_principal_id number not null references road_principals,
      title              varchar2(200 char) not null,
      notes              varchar2(4000 char),
      due_at             timestamp with time zone,
      status             varchar2(10 char) default 'OPEN' not null,
      created_at         timestamp with time zone default systimestamp not null,
      updated_at         timestamp with time zone default systimestamp not null,
      constraint demo_todos_pk primary key (todo_id),
      constraint demo_todos_status_ck check (status in ('OPEN', 'DONE', 'DELETED'))
    )
  ]';
exception
  when others then
    if sqlcode != -955 then
      raise;
    end if;
end;
/

-- Every list query filters on both columns: the ownership scope and the status exclusion.
-- ORA-955-tolerant, matching this index's own drop.sql.
begin
  execute immediate 'create index demo_todos_owner_status on demo_todos (owner_principal_id, status)';
exception
  when others then
    if sqlcode != -955 then
      raise;
    end if;
end;
/

comment on table demo_todos is
  'One todo item in the demo application (spec-patch-08 section 4). The demo exists to test the framework''s permission checks, ownership filter, read tokens and decision record. Created only by deploy/create/97_demo.sql, which adopters do not run.';
comment on column demo_todos.todo_id is
  'Generated identifier of the todo. Appears as {id} in the /todos/ API paths and in road_decisions.record_ids.';
comment on column demo_todos.owner_principal_id is
  'Principal whose list the todo is on: the person or agent who created it or, for an agent with an owner, its owner. Set by demo_todo_api.list_owner from the session, never from the request. road_decisions records who created or changed the todo. Every read and change is limited to the caller''s list, except for holders of todo.list_all, who may read any list, and demo_todo_api.purge_todos, which works across all owners.';
comment on column demo_todos.title is
  'Short text of the todo, up to 200 characters. Creating a todo is rejected with rule TITLE_TAKEN if the list already has an OPEN todo with the same title, compared without regard to case.';
comment on column demo_todos.notes is
  'Optional longer text, up to 4000 characters. Null when the owner gave none.';
comment on column demo_todos.due_at is
  'When the owner wants the todo done, with its time zone offset. Null means no due date. Only displayed; nothing in the demo acts on it.';
comment on column demo_todos.status is
  'OPEN: not yet done. DONE: completed. DELETED: removed from the list and hidden from every read, but still stored (a soft delete). Only DONE and DELETED rows can be removed for good, by demo_todo_api.purge.';
comment on column demo_todos.created_at is
  'When the todo was created.';
comment on column demo_todos.updated_at is
  'When the row last changed, set by trigger demo_todos_updated_at_trg. A value sent by a client is rejected. A write compares it with the issue time of the client''s read token (spec-patch-08 section 6.2), and purge uses it as its cutoff.';
