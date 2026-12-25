-- Wrong-password counts for the scaffold login's lockout (atlas B-03). One row per username and
-- source address. No foreign key on purpose: unknown usernames are counted too, so a lock does not
-- reveal which usernames exist. See JWT_SCAFFOLD_AUTH_API.RESOLVE_PRINCIPAL.
--
-- To clear a lock (or set the password again with bin/set-principal-password.sh, which does this):
--   delete from jwt_scaffold_login_failures where username = 'ADMIN';
--   commit;
begin
  execute immediate q'[
    create table jwt_scaffold_login_failures (
      username     varchar2(255 char) not null,
      source       varchar2(100 char) not null,
      failed_count number default 0 not null,
      locked_until timestamp with time zone,
      updated_at   timestamp with time zone default systimestamp not null,
      constraint jwt_scaffold_login_fail_pk primary key (username, source),
      constraint jwt_scaffold_login_fail_ck check (failed_count >= 0)
    )
  ]';
exception
  when others then
    if sqlcode != -955 then
      raise;
    end if;
end;
/

comment on table jwt_scaffold_login_failures is
  'Wrong-password count and lock for one username from one source address, for the scaffold login''s lockout (authentication-spec-v1 section 11.5.1; atlas B-03). Five wrong passwords in a row lock the pair for 15 minutes. Unknown usernames are counted too, so there is no foreign key. To clear a lock, delete the username''s rows and commit, or set the password again with bin/set-principal-password.sh.';
comment on column jwt_scaffold_login_failures.username is
  'Username as sent at login, trimmed and in upper case. May name no principal.';
comment on column jwt_scaffold_login_failures.source is
  'Caller''s address: the last X-Forwarded-For entry, else REMOTE_ADDR. A hyphen (-) when there is no address, for example a login run from SQLcl.';
comment on column jwt_scaffold_login_failures.failed_count is
  'Wrong passwords in a row from this source since the last successful login or the last lock. Set back to 0 when the pair is locked.';
comment on column jwt_scaffold_login_failures.locked_until is
  'Logins for this pair are refused, without checking the password, until this time. Null, or a time in the past, means the pair is not locked.';
comment on column jwt_scaffold_login_failures.updated_at is
  'When the row was last written. A row not written for an hour and not locked is deleted at the next login attempt. A successful login deletes its pair''s row.';
