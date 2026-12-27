whenever oserror exit failure rollback
whenever sqlerror exit failure rollback

prompt === drop demo application (spec patch 08) ===

-- Runs BEFORE the framework teardown, for the same reason 96_assertions.sql does: these rows are
-- children of road_permissions and road_roles, and road_reserved_composition constrains the table
-- they live in.
--
-- Deleting the seed rows before dropping the table is not redundant. road_role_permissions and
-- road_permissions are FRAMEWORK tables -- dropping demo_todos leaves the demo's rows in them, and
-- an adopter who ran the demo once would carry todo.purge in their permission catalogue forever.

prompt --- seed rows ---

delete from road_role_permissions where permission_name like 'todo.%' or permission_name = 'activity.read';
delete from road_role_permissions where role_name = 'todo_admin';
delete from road_role_permissions where role_name = 'todo_agent';
delete from road_role_permissions where role_name = 'user' and permission_name in ('road.agents.rw', 'road.agent.self_serve', 'road.passkey.self_serve');
delete from road_principal_roles where role_name = 'todo_agent';
delete from road_roles where role_name = 'todo_agent';
update road_config set config_value = null where config_key = 'agents.role' and config_value = 'todo_agent';
delete from road_principal_roles where role_name = 'todo_admin';
delete from road_permissions where permission_name like 'todo.%' or permission_name = 'activity.read';
delete from road_roles where role_name = 'todo_admin';
commit;

prompt --- ORDS modules, privileges and scope ---

@bin/sql/log BEGIN api/modules/activity/module.drop.sql
@api/modules/activity/module.drop.sql
@bin/sql/log END api/modules/activity/module.drop.sql

begin
  ords.delete_privilege(p_name => 'activity.read');
exception
  when others then
    null;
end;
/

begin
  ords.delete_module(p_module_name => 'hello_api.todos');
exception
  when others then
    null;
end;
/

begin
  ords.delete_privilege(p_name => 'todo.rw');
exception
  when others then
    null;
end;
/

-- Put the scaffold's scope list back the way the framework left it. Without this an adopter who
-- ran the demo once keeps minting tokens carrying a scope for routes that no longer exist.
update jwt_scaffold_config
   set scope_name = trim(replace(scope_name, ' todo.rw', '')),
       updated_at = systimestamp
 where config_id = 1
   and scope_name like '%todo.rw%';

commit;

prompt --- packages ---

begin
  execute immediate 'drop package body demo_activity_api_test';
exception
  when others then
    if sqlcode != -4043 then raise; end if;
end;
/
begin
  execute immediate 'drop package body demo_activity_api';
exception
  when others then
    if sqlcode != -4043 then raise; end if;
end;
/
begin
  execute immediate 'drop package demo_activity_api_test';
exception
  when others then
    if sqlcode != -4043 then raise; end if;
end;
/
begin
  execute immediate 'drop package demo_activity_api';
exception
  when others then
    if sqlcode != -4043 then raise; end if;
end;
/
begin
  execute immediate 'drop package body demo_todo_api_test';
exception
  when others then
    if sqlcode != -4043 then raise; end if;
end;
/
begin
  execute immediate 'drop package body demo_todo_api';
exception
  when others then
    if sqlcode != -4043 then raise; end if;
end;
/
begin
  execute immediate 'drop package demo_todo_api_test';
exception
  when others then
    if sqlcode != -4043 then raise; end if;
end;
/
begin
  execute immediate 'drop package demo_todo_api';
exception
  when others then
    if sqlcode != -4043 then raise; end if;
end;
/

prompt --- index, trigger and table ---

@bin/sql/log BEGIN db/indexes/road_decisions_principal.drop.sql
@db/indexes/road_decisions_principal.drop.sql
@bin/sql/log END db/indexes/road_decisions_principal.drop.sql
@bin/sql/log BEGIN db/triggers/demo_todos_updated_at.drop.sql
@db/triggers/demo_todos_updated_at.drop.sql
@bin/sql/log END db/triggers/demo_todos_updated_at.drop.sql
@bin/sql/log BEGIN db/tables/demo_todos.drop.sql
@db/tables/demo_todos.drop.sql
@bin/sql/log END db/tables/demo_todos.drop.sql
