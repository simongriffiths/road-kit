-- Links that let a person set up a passkey (spec-patch-20). Only a link's SHA-256 is here.
-- bin/make-setup-link.sh makes the value outside the database. For an emailed link, email_api's job
-- makes it as it sends the email, and keeps no copy.
-- ORA-955-tolerant, matching its drop script.
begin
  execute immediate q'[
    create table signin_links (
      link_hash     raw(32) constraint signin_links_pk primary key,
      principal_id  number not null
        constraint signin_links_principal_fk references road_principals on delete cascade,
      created_at    timestamp with time zone default systimestamp not null,
      expires_at    timestamp with time zone not null,
      used_at       timestamp with time zone
    )
  ]';
exception
  when others then
    if sqlcode != -955 then
      raise;
    end if;
end;
/

comment on table signin_links is
  'One setup link, which lets one person add one passkey without signing in (spec-patch-20 section 3). A link from bin/make-setup-link.sh deletes the person''s unused ones; an emailed link does not. Making either deletes every expired one. Using a link, removing a passkey and changing the person''s email address delete the person''s other unused links.';
comment on column signin_links.link_hash is
  'SHA-256 of the link''s random value, as the 43 characters in the URL. The value itself is never stored.';
comment on column signin_links.principal_id is
  'The person the link adds a passkey for. Deleting the principal deletes the row.';
comment on column signin_links.created_at is
  'When the link was made.';
comment on column signin_links.expires_at is
  'Time from which the link is refused: 1 hour after it was made.';
comment on column signin_links.used_at is
  'When a passkey was added with the link, after which it is refused. Null while unused. Opening the page does not set it.';
