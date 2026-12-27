-- One principal's decisions, newest first, for demo_activity_api.list_activity. Deployed by
-- deploy/create/97_demo.sql, because only the demo's activity view reads decisions this way.
-- ORA-955-tolerant, matching this index's own drop.sql (-1418 there).
begin
  execute immediate 'create index road_decisions_principal_ix on road_decisions (principal_id, decision_id)';
exception
  when others then
    if sqlcode != -955 then
      raise;
    end if;
end;
/
