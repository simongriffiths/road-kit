whenever oserror exit failure rollback
whenever sqlerror exit failure rollback

prompt === demo application (spec patch 08) ===

-- INTENT:
-- Purpose: Deploy the todo demo application -- one table, two packages, their permissions and
--   roles -- so road-kit's own framework features can be exercised in road-kit.
-- Approach: Table, indexes and trigger, then the packages, then the seed, then verification.
-- Reason: Three framework features are untestable without an application: the RESERVED
--   application permission (spec-patch-07 section 3.1's worked example),
--   grant_all_app_permissions, and the "an application extends the role model" pattern.
-- Expected objects: DEMO_TODOS, DEMO_TODOS_OWNER_STATUS, DEMO_TODOS_UPDATED_AT_TRG,
--   DEMO_TODO_API (+ _TEST), DEMO_ACTIVITY_API (+ _TEST), ROAD_DECISIONS_PRINCIPAL_IX, ORDS modules
--   todos and activity, 9 permissions (the todo ones and activity.read), 2 roles (todo_admin, and
--   todo_agent with agents.role set to it, spec-patch-15).
-- Risk: Low, and confined. The one object on a framework table is ROAD_DECISIONS_PRINCIPAL_IX, an
--   index. Rerunnable: the table and its rows are left as they are.
-- Prior history checked: build-plan-08 phase 5.
-- END INTENT

-- NOT INVOKED BY deploy/create/00_full.sql, DELIBERATELY (spec-patch-08 section 3.1).
--
-- Two failure modes this placement avoids. In 00_full.sql, every adopter deploys todo tables and
-- then deletes them, and road-kit stops being clean to adopt -- which is the one thing it is for.
-- Kept fully separate and never run, the demo rots, and an unexercised demo is worse than none.
--
-- Resolution: this file is run unconditionally by whatever deploys road_kit_dev, and by nobody
-- else. Dev is the exercise environment; adopters get the framework alone.
--
-- 97_, after 96_assertions.sql, is also deliberate: this seeds a RESERVED permission, so the
-- assertions must already exist to validate that seed rather than be validated by it.

prompt --- table, index, trigger ---

@bin/sql/log BEGIN db/tables/demo_todos.create.sql
@db/tables/demo_todos.create.sql
@bin/sql/log END db/tables/demo_todos.create.sql
@bin/sql/log BEGIN db/triggers/demo_todos_updated_at.create.sql
@db/triggers/demo_todos_updated_at.create.sql
@bin/sql/log END db/triggers/demo_todos_updated_at.create.sql
@bin/sql/log BEGIN db/indexes/road_decisions_principal.create.sql
@db/indexes/road_decisions_principal.create.sql
@bin/sql/log END db/indexes/road_decisions_principal.create.sql

prompt --- packages ---

@bin/sql/log BEGIN db/package_specs/demo_todo_api.pks
@db/package_specs/demo_todo_api.pks
@bin/sql/log END db/package_specs/demo_todo_api.pks
@bin/sql/log BEGIN db/package_specs/demo_todo_api_test.pks
@db/package_specs/demo_todo_api_test.pks
@bin/sql/log END db/package_specs/demo_todo_api_test.pks
@bin/sql/log BEGIN db/package_specs/demo_activity_api.pks
@db/package_specs/demo_activity_api.pks
@bin/sql/log END db/package_specs/demo_activity_api.pks
@bin/sql/log BEGIN db/package_specs/demo_activity_api_test.pks
@db/package_specs/demo_activity_api_test.pks
@bin/sql/log END db/package_specs/demo_activity_api_test.pks
@bin/sql/log BEGIN db/package_bodies/demo_todo_api.pkb
@db/package_bodies/demo_todo_api.pkb
@bin/sql/log END db/package_bodies/demo_todo_api.pkb
@bin/sql/log BEGIN db/package_bodies/demo_todo_api_test.pkb
@db/package_bodies/demo_todo_api_test.pkb
@bin/sql/log END db/package_bodies/demo_todo_api_test.pkb
@bin/sql/log BEGIN db/package_bodies/demo_activity_api.pkb
@db/package_bodies/demo_activity_api.pkb
@bin/sql/log END db/package_bodies/demo_activity_api.pkb
@bin/sql/log BEGIN db/package_bodies/demo_activity_api_test.pkb
@db/package_bodies/demo_activity_api_test.pkb
@bin/sql/log END db/package_bodies/demo_activity_api_test.pkb

prompt --- permissions ---

-- Six unreserved, one reserved. todo.purge is the reason this app exists: it is a RESERVED
-- APPLICATION permission that does not start with road., which is exactly the case
-- spec-patch-07 section 3.1 says a naming convention gets wrong. Until this file, road-kit had no
-- way to test that rule at all.
insert into road_permissions (permission_name, description, is_reserved)
select p.name, p.descr, p.reserved from (
  select 'todo.list'     as name, 'List the todos on your list'         as descr, 'N' as reserved from dual union all
  select 'todo.get',           'Read one todo',                              'N' from dual union all
  select 'todo.create',        'Create a todo',                              'N' from dual union all
  select 'todo.update',        'Change a todo on your list',                 'N' from dual union all
  select 'todo.delete',        'Soft-delete a todo on your list',            'N' from dual union all
  select 'todo.list_all',      'List todos belonging to any principal',      'N' from dual union all
  select 'todo.purge',         'Irreversibly delete completed todos before a cutoff, across all '
                               || 'owners',                                  'Y' from dual
) p
 where not exists (select 1 from road_permissions x where x.permission_name = p.name);

-- The migration case, same shape as the framework's own in 95_data.sql: an ALTER-added column
-- defaults every pre-existing row to 'N', and the insert guard above skips rows that already
-- exist. Without this a schema that had todo.purge before is_reserved existed sits fail-open.
update road_permissions
   set is_reserved = 'Y'
 where permission_name = 'todo.purge'
   and is_reserved = 'N';

-- A schema deployed before agents worked on their owner's list has the earlier descriptions.
update road_permissions
   set description = case permission_name
                       when 'todo.list'   then 'List the todos on your list'
                       when 'todo.update' then 'Change a todo on your list'
                       when 'todo.delete' then 'Soft-delete a todo on your list'
                     end
 where (permission_name, description) in (('todo.list',   'List your own todos'),
                                          ('todo.update', 'Modify a todo you own'),
                                          ('todo.delete', 'Soft-delete a todo you own'));

prompt --- todo_admin role ---

-- An application role. is_reserved = 'N': the role is the
-- application's to compose, unlike the road.* roles. It holds todo.list_all and todo.purge and
-- NOTHING ELSE -- an administrator of todos is not thereby a user of them, the same separation
-- rule 2 of spec patch 06 applies to road.system_admin.
insert into road_roles (role_name, display_name, description, is_reserved)
select 'todo_admin', 'Todo administrator',
       'Reads every principal''s todos and may purge completed ones. Holds no ordinary todo '
       || 'permissions -- administering todos is not using them.', 'N'
  from dual
 where not exists (select 1 from road_roles where role_name = 'todo_admin');

-- COMMIT HERE, before anything is attached to the new role. Not tidiness -- required.
--
-- With road_reserved_composition and road_admin_reachable in place, inserting into
-- road_role_permissions re-evaluates both assertions, and doing so against a PARENT ROLE created
-- in the same uncommitted transaction raises ORA-12860 ("deadlock detected while waiting for a
-- sibling row lock"). Found on 2026-08-19: the five `user` grants below succeed because `user` is
-- long committed by the framework seed, and the todo_admin grants failed until this commit was
-- added -- single-row or set-based made no difference.
--
-- Anything that creates a role and composes it in one deploy script must commit between the two.
-- road-kit's own 95_data.sql has never hit this because 95_data runs before 96_assertions on a
-- fresh deploy, so no assertion exists while it seeds.
commit;

prompt --- role composition ---

-- Spelled out row by row rather than through grant_all_app_permissions. That helper is for the
-- simple case and this is not it: it would give todo_admin every unreserved todo.* permission,
-- which is the opposite of what the role means. (It would correctly skip todo.purge -- that is
-- the spec-patch-08 section 7.1 fix -- but skipping the reserved one is not enough to make a
-- blanket grant right here.)
--
-- attached_by is left to default NULL throughout: "seeded at deploy time", which is what
-- road_reserved_composition reads to permit todo.purge here while refusing the identical attach
-- from a session.
insert into road_role_permissions (role_name, permission_name)
select 'user', p.name from (
  select 'todo.list' as name from dual union all
  select 'todo.get'         from dual union all
  select 'todo.create'      from dual union all
  select 'todo.update'      from dual union all
  select 'todo.delete'      from dual
) p
 where not exists (select 1 from road_role_permissions x
                    where x.role_name = 'user' and x.permission_name = p.name);

-- One row per statement, matching how 95_data.sql seeds the framework's own grants. The set-based
-- form works equally well here -- what the ORA-12860 above actually needed was the commit, not
-- this shape -- but a fixed list of deliberate grants reads better one line at a time and each
-- line is greppable.
insert into road_role_permissions (role_name, permission_name)
select 'todo_admin', 'todo.list_all' from dual
 where not exists (select 1 from road_role_permissions
                    where role_name = 'todo_admin' and permission_name = 'todo.list_all');

insert into road_role_permissions (role_name, permission_name)
select 'todo_admin', 'todo.purge' from dual
 where not exists (select 1 from road_role_permissions
                    where role_name = 'todo_admin' and permission_name = 'todo.purge');

commit;

prompt --- ORDS module and scope ---

-- Registered HERE, not in 90_rest.sql, for the same reason the table is not in 10_tables.sql:
-- an adopter deploying the framework must not acquire the demo's routes.
@bin/sql/log BEGIN api/modules/todos/module.create.sql
@api/modules/todos/module.create.sql
@bin/sql/log END api/modules/todos/module.create.sql
@bin/sql/log BEGIN api/modules/todos/privileges.create.sql
@api/modules/todos/privileges.create.sql
@bin/sql/log END api/modules/todos/privileges.create.sql

-- todo.rw as a ROAD_PERMISSIONS row, UNRESERVED -- unlike road.admin.rw and session.me.read in
-- 95_data.sql, this one is the demo's to compose, not the framework's. Added spec-patch-09 phase 4,
-- replacing the SCOPE_NAME append this block used to do (see below for why that stopped working).
-- This is also exactly what a real adopter has to do for their own ORDS-gate permission, so the
-- demo demonstrating it is the point rather than a workaround -- unchanged from why the append it
-- replaces existed in the first place.
insert into road_permissions (permission_name, description, is_reserved)
select 'todo.rw', 'Reach the ORDS todo endpoints (the URL-level gate; todo.list/create/... above '
                   || 'decide what is allowed once there).', 'N'
  from dual
 where not exists (select 1 from road_permissions where permission_name = 'todo.rw');

insert into road_role_permissions (role_name, permission_name)
select 'user', 'todo.rw' from dual
 where not exists (select 1 from road_role_permissions
                    where role_name = 'user' and permission_name = 'todo.rw');

insert into road_role_permissions (role_name, permission_name)
select 'todo_admin', 'todo.rw' from dual
 where not exists (select 1 from road_role_permissions
                    where role_name = 'todo_admin' and permission_name = 'todo.rw');

commit;

prompt --- activity view ---

@bin/sql/log BEGIN api/modules/activity/module.create.sql
@api/modules/activity/module.create.sql
@bin/sql/log END api/modules/activity/module.create.sql
@bin/sql/log BEGIN api/modules/activity/privileges.create.sql
@api/modules/activity/privileges.create.sql
@bin/sql/log END api/modules/activity/privileges.create.sql

-- One permission, both the ORDS gate and what demo_activity_api checks, as road.passkey.self_serve is.
insert into road_permissions (permission_name, description, is_reserved)
select 'activity.read', 'See what you and your agents proposed, and the decisions. For people, not for agent roles.', 'N'
  from dual
 where not exists (select 1 from road_permissions where permission_name = 'activity.read');

-- To user only. todo_agent does not get it, and neither does road.system_admin, which holds no
-- application permission (rule 2, 95_data.sql).
insert into road_role_permissions (role_name, permission_name)
select 'user', 'activity.read' from dual
 where not exists (select 1 from road_role_permissions
                    where role_name = 'user' and permission_name = 'activity.read');

commit;

prompt --- agents for the todo demo (spec-patch-15) ---

-- The demo switches self-serve agents on, so road-kit's own tests and tools/road-cli can exercise
-- them: an agent role holding the ordinary todo permissions and the todo gate, named in
-- agents.role, and road.agent.self_serve with its gate for every user. A real application chooses
-- what its agents may do; this is the worked example.
insert into road_roles (role_name, display_name, description, is_reserved)
select 'todo_agent', 'Todo agent',
       'Held by every agent principal in the demo: works on its owner''s todo list, nothing else.', 'N'
  from dual
 where not exists (select 1 from road_roles where role_name = 'todo_agent');
-- A schema deployed before agents worked on their owner's list has the earlier description.
update road_roles
   set description = 'Held by every agent principal in the demo: works on its owner''s todo list, nothing else.'
 where role_name = 'todo_agent'
   and description = 'Held by every agent principal in the demo: works its own todos, nothing else.';
commit;

-- Pairs, so scripts/generate-skill.mjs can read the role's permissions from this file (roleData in
-- skills/hello_world/skill.config.mjs) and the skill names only what the agent may do. It has
-- session.me.read so an agent can read its own identity (road-cli whoami): an agent role should
-- always include it. It has no todo.delete: an agent adds, revises and completes, and a person
-- removes.
insert into road_role_permissions (role_name, permission_name)
select p.role_name, p.permission_name from (
  select 'todo_agent' as role_name, 'session.me.read' as permission_name from dual union all
  select 'todo_agent', 'todo.rw' from dual union all
  select 'todo_agent', 'todo.list' from dual union all
  select 'todo_agent', 'todo.get' from dual union all
  select 'todo_agent', 'todo.create' from dual union all
  select 'todo_agent', 'todo.update' from dual
) p
 where not exists (select 1 from road_role_permissions x
                    where x.role_name = p.role_name and x.permission_name = p.permission_name);

-- People also manage their own passkeys (spec-patch-20). todo_agent does not get that permission.
insert into road_role_permissions (role_name, permission_name)
select 'user', p.name from (
  select 'road.agents.rw' as name from dual union all
  select 'road.agent.self_serve' from dual union all
  select 'road.passkey.self_serve' from dual
) p
 where not exists (select 1 from road_role_permissions x
                    where x.role_name = 'user' and x.permission_name = p.name);

update road_config set config_value = 'todo_agent'
 where config_key = 'agents.role' and config_value is null;
commit;


-- SUPERSEDED BY THE ABOVE, and now DEAD CODE rather than merely redundant -- kept for the
-- record rather than deleted. spec-patch-09 phase 4 made SCOPE_NAME nullable and set it to NULL
-- (deploy/create/80_standalone.sql.tmpl), and this statement's WHERE clause is
-- `scope_name not like '%todo.rw%'` -- NULL NOT LIKE anything is NULL, not TRUE, so the UPDATE
-- can never match again and this block will not run. Left in place rather than deleted so a reader
-- mid-adoption sees what changed and why, rather than a silent gap where an append used to be.
update jwt_scaffold_config
   set scope_name = scope_name || ' todo.rw',
       updated_at = systimestamp
 where config_id = 1
   and scope_name not like '%todo.rw%';

commit;

prompt --- the demo's contract, served at GET /contract/ (spec-patch-16) ---

-- Generated: node scripts/contract-to-sql.mjs validates contract/hello_world.gsc.json and the
-- framework fragments it includes, and writes this file.
@bin/sql/log BEGIN deploy/create/generated/96_contract.sql
@deploy/create/generated/96_contract.sql
@bin/sql/log END deploy/create/generated/96_contract.sql

prompt --- verify the demo model ---

set serveroutput on size unlimited
declare
  l_count number;

  procedure assert(p_condition in boolean, p_message in varchar2) is
  begin
    if not nvl(p_condition, false) then
      raise_application_error(-20000, p_message);
    end if;
  end assert;
begin
  -- 1. todo.purge is reserved. If this ever reads 'N', the composition UI can hand the most
  --    destructive operation in the app to any role.
  select count(*) into l_count
    from road_permissions
   where permission_name = 'todo.purge' and is_reserved = 'Y';
  assert(l_count = 1, 'todo.purge must exist and be reserved');

  -- 2. And it is held by todo_admin alone (spec-patch-08 section 8, assertion 3).
  select count(*) into l_count
    from road_role_permissions
   where permission_name = 'todo.purge';
  assert(l_count = 1, 'todo.purge must be held by exactly one role, found ' || l_count);

  select count(*) into l_count
    from road_role_permissions
   where permission_name = 'todo.purge' and role_name = 'todo_admin';
  assert(l_count = 1, 'todo.purge must be held by todo_admin');

  -- 3. todo_admin holds no ordinary todo permission. Administering todos is not using them.
  select count(*) into l_count
    from road_role_permissions
   where role_name = 'todo_admin'
     and permission_name in ('todo.list', 'todo.get', 'todo.create', 'todo.update', 'todo.delete');
  assert(l_count = 0, 'todo_admin must hold no ordinary todo permissions, found ' || l_count);

  -- 4. Every todo attachment is deploy-seeded. A non-null attached_by here would mean a session
  --    wrote it, and for todo.purge the assertion should have refused that outright.
  select count(*) into l_count
    from road_role_permissions
   where permission_name like 'todo.%' and attached_by is not null;
  assert(l_count = 0, 'todo permissions must be deploy-attached, found ' || l_count || ' session rows');

  -- 5. The activity view is for people. An agent that held activity.read could read its own record,
  --    but the demo keeps the view to the person who owns the agents.
  select count(*) into l_count
    from road_role_permissions
   where role_name = 'todo_agent' and permission_name = 'activity.read';
  assert(l_count = 0, 'todo_agent must not hold activity.read');

  -- 6. Rule 2 of spec patch 06: road.system_admin holds no application permission.
  select count(*) into l_count
    from road_role_permissions
   where role_name = 'road.system_admin'
     and (permission_name = 'activity.read' or permission_name like 'todo.%');
  assert(l_count = 0, 'road.system_admin must hold no permission of the demo, found ' || l_count);

  dbms_output.put_line('[INFO] Demo application verified: 7 todo permissions (1 reserved), activity.read, '
                       || 'todo_admin correctly restricted');
end;
/
set serveroutput off
