-- road_agents: which principals are agents, and who owns each (spec-patch-15 section 4.1).
--
-- An agent is a principal of its own, never its owner: it holds the application's agent role
-- (road_config agents.role), is attributed to itself in road_decisions, and stops when its owner
-- is not ACTIVE. owner_principal_id is null for a shared agent an administrator made. A principal
-- is an agent if and only if it has a row here; road_principals itself is unchanged.
-- ORA-955-tolerant, matching its drop script (road-atlas F-10).
begin
  execute immediate q'[
    create table road_agents (
      principal_id        number not null constraint road_agents_pk primary key
                          constraint road_agents_principal_fk references road_principals,
      owner_principal_id  number constraint road_agents_owner_fk references road_principals,
      created_by          number not null constraint road_agents_by_fk references road_principals,
      created_at          timestamp with time zone default systimestamp not null
    )
  ]';
exception
  when others then
    if sqlcode != -955 then
      raise;
    end if;
end;
/

comment on table road_agents is
  'One principal that is an agent, with its owner (spec-patch-15 section 4.1). An agent is a principal of its own and holds the application''s agent role (road_config agents.role). A principal is an agent if and only if it has a row here.';
comment on column road_agents.principal_id is
  'The agent''s own principal. Its subject is AGENT_<principal_id>.';
comment on column road_agents.owner_principal_id is
  'Person who owns the agent. The agent''s keys stop working while the owner is not ACTIVE. Null for a shared agent, made by a holder of road.api_key.manage.';
comment on column road_agents.created_by is
  'Principal who made the agent: the owner, or for a shared agent the administrator who made it.';
comment on column road_agents.created_at is
  'When the agent was made.';
