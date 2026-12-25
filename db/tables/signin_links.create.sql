-- Links that let a person set up a passkey (spec-patch-20). bin/make-setup-link.sh makes the random
-- value outside the database and sends only its SHA-256, so the link itself is never here or in a log.
-- ORA-955-tolerant, matching its drop script (road-atlas F-10).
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
  'One setup link, which lets one person add one passkey without signing in (spec-patch-20 section 3). Making a new link deletes the person''s unused ones and every expired one.';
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
