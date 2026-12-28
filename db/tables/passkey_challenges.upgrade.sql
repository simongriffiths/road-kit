-- Lets an existing passkey_challenges table hold the purpose confirm. Run it once on a schema made before
-- 28 December 2026, before the packages that use it. A new schema gets the same constraint from
-- passkey_challenges.create.sql. No row changes, and it can be run again.
whenever oserror exit failure rollback
whenever sqlerror exit failure rollback

begin
  execute immediate 'alter table passkey_challenges drop constraint passkey_challenges_purpose_ck';
exception
  when others then
    if sqlcode != -2443 then   -- there is no such constraint
      raise;
    end if;
end;
/

alter table passkey_challenges add constraint passkey_challenges_purpose_ck
        check ((purpose = 'signin' and principal_id is null)
            or (purpose in ('create', 'confirm') and principal_id is not null));
