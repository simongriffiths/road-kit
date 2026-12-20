-- road_api_keys: API keys for agents (spec-patch-15 section 4.3).
--
-- A key is shown once, when it is made, and never stored: only its SHA-256 (hex) is kept, and
-- road_agent_api adds the key to its answer after the decision is recorded, so road_decisions never
-- holds it either. A tool trades a key at POST /api-auth/tokens for a short-lived JWT. A key stops
-- at revoked_at or expires_at, or when its agent or the agent's owner is not ACTIVE.
-- ORA-955-tolerant, matching its drop script (road-atlas F-10).
begin
  execute immediate q'[
    create table road_api_keys (
      key_id        number generated always as identity constraint road_api_keys_pk primary key,
      principal_id  number not null constraint road_api_keys_agent_fk references road_agents,
      name          varchar2(80 char) not null,
      key_prefix    varchar2(16 char) not null,
      key_hash      varchar2(64 char) not null constraint road_api_keys_hash_uk unique,
      created_by    number not null constraint road_api_keys_by_fk references road_principals,
      created_at    timestamp with time zone default systimestamp not null,
      last_used_at  timestamp with time zone,
      expires_at    timestamp with time zone,
      revoked_at    timestamp with time zone,
      revoked_by    number constraint road_api_keys_revoked_by_fk references road_principals
    )
  ]';
exception
  when others then
    if sqlcode != -955 then
      raise;
    end if;
end;
/

comment on table road_api_keys is
  'One API key of an agent (spec-patch-15 section 4.3). Only the SHA-256 of each key is kept; the key is shown once, when it is made. A tool trades a key at POST /api-auth/tokens for a short-lived token.';
comment on column road_api_keys.key_id is
  'Generated identifier of the key, used as {key_id} in /agents/{id}/keys/{key_id}/.';
comment on column road_api_keys.principal_id is
  'The agent the key belongs to. A token traded for the key is issued to this agent.';
comment on column road_api_keys.name is
  'Label given when the key was made, saying where it will be used. Up to 80 characters.';
comment on column road_api_keys.key_prefix is
  'First 12 characters of the key: the application prefix (road_config api_keys.prefix), an underscore and the start of the random part. Shown in lists so a person can tell keys apart.';
comment on column road_api_keys.key_hash is
  'SHA-256 of the whole key, as 64 lower-case hex characters. A key sent to POST /api-auth/tokens is hashed and looked up here.';
comment on column road_api_keys.created_by is
  'Principal who made the key: the agent''s owner or a holder of road.api_key.manage.';
comment on column road_api_keys.created_at is
  'When the key was made.';
comment on column road_api_keys.last_used_at is
  'When the key was last traded for a token. Null if it has never been used.';
comment on column road_api_keys.expires_at is
  'Time from which the key is refused. Null means the key does not expire.';
comment on column road_api_keys.revoked_at is
  'When the key was revoked, directly or because its agent was retired. Null while the key is current.';
comment on column road_api_keys.revoked_by is
  'Principal who revoked the key. Null while the key is current.';
