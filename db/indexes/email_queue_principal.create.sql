-- ORA-955-tolerant, matching this index's own drop.sql (-1418 there) -- see road-atlas F-10.
-- A person's emails, for the limit of setup links an hour and for deleting a principal.
begin
  execute immediate 'create index email_queue_principal_ix on email_queue (principal_id)';
exception
  when others then
    if sqlcode != -955 then
      raise;
    end if;
end;
/
