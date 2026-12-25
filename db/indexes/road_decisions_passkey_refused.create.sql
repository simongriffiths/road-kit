-- The refused public passkey calls by time, for the limit on how many passkey_api records. Only those rows
-- are in it. passkey_api.record_refusal must use the same expression.
-- ORA-955-tolerant, matching this index's own drop.sql (-1418 there) -- see road-atlas F-10.
begin
  execute immediate q'[
    create index road_decisions_passkey_refused_ix on road_decisions (
      case when principal_id is null
            and action_id in ('passkeys.signin', 'passkeys.setup', 'passkeys.limit')
           then sys_extract_utc(decided_at) end
    )
  ]';
exception
  when others then
    if sqlcode != -955 then
      raise;
    end if;
end;
/
