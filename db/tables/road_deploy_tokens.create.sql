-- One-time upload tokens for POST /deploy/ui/{app} (file-upload-and-ui-delivery-spec section 7.4).
-- A deploy script mints a token through SQLcl, sends each changed file with it, then cancels it.
-- Only the SHA-256 of a token is kept. A token is bound to one app, expires after minutes and
-- allows a fixed number of files. Between deploys the table is empty, so the route refuses everything.
-- ORA-955-tolerant, matching this table's own drop.sql -- see road-atlas F-10.
begin
  execute immediate q'[
    create table road_deploy_tokens (
      token_hash raw(32) primary key,
      app_name   varchar2(128 char) not null,
      expires_at timestamp with time zone not null,
      uses_left  number not null,
      made_at    timestamp with time zone default systimestamp not null
    )
  ]';
exception
  when others then
    if sqlcode != -955 then
      raise;
    end if;
end;
/
