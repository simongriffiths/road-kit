whenever oserror exit failure rollback
whenever sqlerror exit failure rollback
-- INTENT:
-- Purpose: Remove what bin/run-agent-tests.sh and bin/run-skill-acceptance.sh made: the test people
--   TEST_AGENT_OWNER, TEST_AGENT_OTHER and TEST_AGENT_ADMIN, every agent they own or made, those
--   agents' keys, any role they granted, and the decisions, todos, credentials and roles of all of
--   them.
-- Approach: Find the three people by subject and their agents through road_agents, then delete
--   children before parents (env dev): keys, agents, decisions, todos, credentials, roles,
--   principals. A key of anyone else's agent that they revoked stays revoked, without their id.
-- Reason: Leave ROAD_KIT_DEV as it was.
-- Expected objects: none left.
-- Risk: Low. Touches only rows of the three test people and their agents, and what they granted or
--   revoked. A decision by anyone else stays: road_decisions has no foreign key to principals.
-- Prior history checked: test/agents/10_setup.sql, db/tables/*.create.sql (foreign keys).
-- END INTENT
alter session disable parallel dml;
set serveroutput on size unlimited
declare
  l_people sys.odcinumberlist;
  l_ids    sys.odcinumberlist;
begin
  select principal_id bulk collect into l_people
    from road_principals where subject in ('TEST_AGENT_OWNER', 'TEST_AGENT_OTHER', 'TEST_AGENT_ADMIN');
  -- The people and their agents. An agent is its own principal (subject AGENT_<id>).
  select principal_id bulk collect into l_ids from (
    select column_value principal_id from table(l_people)
    union
    select a.principal_id from road_agents a
     where a.owner_principal_id in (select column_value from table(l_people))
        or a.created_by in (select column_value from table(l_people)));
  delete from road_api_keys
   where principal_id in (select column_value from table(l_ids))
      or created_by in (select column_value from table(l_ids));
  update road_api_keys set revoked_by = null
   where revoked_by in (select column_value from table(l_ids));
  delete from road_agents
   where principal_id in (select column_value from table(l_ids))
      or owner_principal_id in (select column_value from table(l_ids))
      or created_by in (select column_value from table(l_ids));
  delete from road_decisions where principal_id in (select column_value from table(l_ids));
  delete from demo_todos where owner_principal_id in (select column_value from table(l_ids));
  delete from jwt_scaffold_credentials where principal_id in (select column_value from table(l_ids));
  delete from road_principal_roles
   where principal_id in (select column_value from table(l_ids))
      or granted_by in (select column_value from table(l_ids));
  delete from road_principals where principal_id in (select column_value from table(l_ids));
  dbms_output.put_line('[INFO] removed ' || l_people.count || ' test people and '
                       || (l_ids.count - l_people.count) || ' of their agents');
  commit;
end;
/
set serveroutput off
