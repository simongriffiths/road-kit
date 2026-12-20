-- ORA-955-tolerant, matching this table's own drop.sql -- see road-atlas F-10.
begin
  execute immediate q'[
    create table road_api_log (
      log_id      raw(16) default sys_guid() primary key,
      issued_at   timestamp with time zone default systimestamp not null,
      caller_type varchar2(30 char) not null,
      caller_ref  varchar2(200 char),
      app_schema  varchar2(60 char) not null,
      endpoint    varchar2(200 char) not null,
      entity_type varchar2(60 char),
      entity_id   varchar2(60 char),
      outcome     varchar2(20 char)
    )
  ]';
exception
  when others then
    if sqlcode != -955 then
      raise;
    end if;
end;
/

comment on table road_api_log is
  'One read token issued to a client, or one administrative action (spec-patch-01-concurrency sections 5 and 6, in road-cal). A later write passes the read token back; road_audit_api.check_fresh compares the record''s updated_at with issued_at and writes the result to the same row. Rows are written in autonomous transactions.';
comment on column road_api_log.log_id is
  'Generated GUID. For a read token this is the token itself; the client receives it as hex.';
comment on column road_api_log.issued_at is
  'When the row was written. For a read token, the time of the read: a write is refused as stale if the record changed after this time.';
comment on column road_api_log.caller_type is
  'Kind of caller. road_surface_api writes BROWSER or AGENT for a read token, and log_admin_action writes PRINCIPAL. An application may use its own values.';
comment on column road_api_log.caller_ref is
  'Who the caller was: the principal''s subject for a read token, or principal_id:subject for an administrative action. Null if the caller gave none.';
comment on column road_api_log.app_schema is
  'Schema the request ran in. A token is accepted only in the schema that issued it.';
comment on column road_api_log.endpoint is
  'Operation that issued the token or was performed, for example list_todos.';
comment on column road_api_log.entity_type is
  'Kind of record a write checked the token against, for example DEMO_TODOS, or the kind of record an administrative action touched. Null until a write uses the token.';
comment on column road_api_log.entity_id is
  'Identifier of that record, as text, up to 60 characters. Null when no record is named.';
comment on column road_api_log.outcome is
  'OK when a token is issued and when a write finds the record unchanged. STALE_REJECTED when a write finds the record changed after the read. For an administrative action, the outcome its caller gave, or null.';
