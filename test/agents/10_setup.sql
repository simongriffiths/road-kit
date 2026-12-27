whenever oserror exit failure rollback
whenever sqlerror exit failure rollback
-- INTENT:
-- Purpose: Test people for the spec-patch-15 and spec-patch-16 HTTP, CLI, browser and skill tests
--   (bin/run-agent-tests.sh, bin/run-skill-acceptance.sh): TEST_AGENT_OWNER, who makes agents and
--   todos; TEST_AGENT_OTHER, so a test can show one person cannot see another's agents or todos; and
--   TEST_AGENT_ADMIN, who sees every agent and revokes a key.
-- Approach: Insert each principal in the scaffold's issuer if missing, and grant the demo's default
--   role user (env dev). user holds todo.rw and todo.list/get/create/update/delete, road.agents.rw,
--   road.agent.self_serve and activity.read (97_demo.sql) and session.me.read (95_data.sql). It does
--   not hold road.api_key.manage or todo.purge, which the tests expect the owner to be refused.
--   TEST_AGENT_ADMIN also gets road.system_admin, the role that holds road.api_key.manage. None of
--   them has a password: a token comes only from bin/get-test-token.sh with --scope.
-- Reason: Each suite makes its own test people and removes them. The tests do not act as ADMIN,
--   because that would leave test decisions in a real person's history.
-- Expected objects: three ROAD_PRINCIPALS rows and four role grants, removed by 90_cleanup.sql.
-- Risk: Low.
-- Prior history checked: scratch/probe-principals.sql.
-- END INTENT
insert into road_principals (issuer, subject, display_name)
select issuer, 'TEST_AGENT_OWNER', 'Test user: agent owner' from jwt_scaffold_config
 where not exists (select 1 from road_principals where subject = 'TEST_AGENT_OWNER');
insert into road_principals (issuer, subject, display_name)
select issuer, 'TEST_AGENT_OTHER', 'Test user: other person' from jwt_scaffold_config
 where not exists (select 1 from road_principals where subject = 'TEST_AGENT_OTHER');
insert into road_principals (issuer, subject, display_name)
select issuer, 'TEST_AGENT_ADMIN', 'Test user: agent administrator' from jwt_scaffold_config
 where not exists (select 1 from road_principals where subject = 'TEST_AGENT_ADMIN');
insert into road_principal_roles (principal_id, role_name)
select principal_id, 'user' from road_principals p
 where subject in ('TEST_AGENT_OWNER', 'TEST_AGENT_OTHER', 'TEST_AGENT_ADMIN')
   and not exists (select 1 from road_principal_roles r where r.principal_id = p.principal_id and r.role_name = 'user');
insert into road_principal_roles (principal_id, role_name)
select principal_id, 'road.system_admin' from road_principals p where subject = 'TEST_AGENT_ADMIN'
   and not exists (select 1 from road_principal_roles r where r.principal_id = p.principal_id and r.role_name = 'road.system_admin');
commit;
