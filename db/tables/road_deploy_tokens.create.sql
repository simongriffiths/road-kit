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

comment on table road_deploy_tokens is
  'One upload token for POST /deploy/ui/{app}, live for one UI deploy (file-upload-and-ui-delivery-spec section 7.4). Only the SHA-256 of a token is kept. Between deploys the table is empty and the route refuses every request.';
comment on column road_deploy_tokens.token_hash is
  'SHA-256 of the token, a string of 64 hex characters. road_deploy_api.new_token returns the token once and does not store it.';
comment on column road_deploy_tokens.app_name is
  'UI application the token may upload files for, matching ui_assets.app_name.';
comment on column road_deploy_tokens.expires_at is
  'Time from which the token is refused, 1 to 60 minutes after it was made. Expired rows are deleted when the next token is made.';
comment on column road_deploy_tokens.uses_left is
  'Number of files the token may still upload. Each file the route stores uses one.';
comment on column road_deploy_tokens.made_at is
  'When the token was made.';
