-- ORA-955-tolerant, matching this index's own drop.sql (-1418 there) -- see road-atlas F-10.
-- A person's passkeys.
begin
  execute immediate 'create index passkey_credentials_principal_ix on passkey_credentials (principal_id)';
exception
  when others then
    if sqlcode != -955 then
      raise;
    end if;
end;
/
