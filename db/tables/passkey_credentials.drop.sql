begin
  execute immediate 'drop table passkey_credentials cascade constraints purge';
exception
  when others then
    if sqlcode != -942 then
      raise;
    end if;
end;
/
