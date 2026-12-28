-- Random values that a device signs to create or use a passkey (spec-patch-20). A row is deleted when
-- its challenge is accepted, so a challenge works once, and expired rows go when a new one is made.
-- ORA-955-tolerant, matching its drop script. For a table made before the purpose confirm existed, run
-- passkey_challenges.upgrade.sql first.
begin
  execute immediate q'[
    create table passkey_challenges (
      challenge     raw(32) constraint passkey_challenges_pk primary key,
      purpose       varchar2(10 char) not null,
      principal_id  number
        constraint passkey_challenges_principal_fk references road_principals on delete cascade,
      expires_at    timestamp with time zone not null,
      constraint passkey_challenges_purpose_ck
        check ((purpose = 'signin' and principal_id is null)
            or (purpose in ('create', 'confirm') and principal_id is not null))
    )
  ]';
exception
  when others then
    if sqlcode != -955 then
      raise;
    end if;
end;
/

comment on table passkey_challenges is
  'One challenge waiting for a device to sign it (spec-patch-20 section 3). passkey_api deletes the row when the challenge is accepted, and deletes expired rows when it makes a new challenge.';
comment on column passkey_challenges.challenge is
  '32 random bytes from DBMS_CRYPTO.RANDOMBYTES. The browser gets them in base64url.';
comment on column passkey_challenges.purpose is
  'signin: to sign in with a passkey. create: to add a passkey. confirm: to show that a signed-in person is really there, before a passkey is added or removed. A challenge is refused for any other purpose.';
comment on column passkey_challenges.principal_id is
  'The person the challenge was made for. Null for signin, because the passkey identifies the person.';
comment on column passkey_challenges.expires_at is
  'Time from which the challenge is refused: 5 minutes after it was made.';
