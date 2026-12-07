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
  'Scaffold login lockout. Delete a username''s rows and commit to clear its lock.';
