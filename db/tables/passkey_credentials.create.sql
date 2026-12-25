-- Passkeys that people sign in with (spec-patch-20). One row per passkey.
--
-- This belongs to the identity-provider side, like JWT_SCAFFOLD_CREDENTIALS: it references
-- ROAD_PRINCIPALS, and nothing in the ROAD_* surface may reference it.
--
-- Only the public key is here. It checks a signature and cannot make one, so it is not a secret.
-- There is no signature counter: synced passkeys always report 0.
-- ORA-955-tolerant, matching its drop script (road-atlas F-10).
begin
  execute immediate q'[
    create table passkey_credentials (
      passkey_id     number generated always as identity constraint passkey_credentials_pk primary key,
      principal_id   number not null
        constraint passkey_credentials_principal_fk references road_principals on delete cascade,
      credential_id  varchar2(1364 char) not null constraint passkey_credentials_cred_uk unique,
      public_key     varchar2(200 char) not null,
      name           varchar2(80 char) not null,
      created_at     timestamp with time zone default systimestamp not null,
      last_used_at   timestamp with time zone
    )
  ]';
exception
  when others then
    if sqlcode != -955 then
      raise;
    end if;
end;
/

comment on table passkey_credentials is
  'One passkey a person can sign in with (spec-patch-20 section 4). Written only by passkey_api. Removing a passkey deletes its row.';
comment on column passkey_credentials.passkey_id is
  'Generated identifier, used as {id} in /passkeys/{id}/.';
comment on column passkey_credentials.principal_id is
  'The person the passkey signs in. Deleting the principal deletes the row.';
comment on column passkey_credentials.credential_id is
  'Identifier the device gave the passkey, in base64url without padding. The browser sends it at sign-in, and it finds the person.';
comment on column passkey_credentials.public_key is
  'The passkey''s P-256 public key: the base64 text of its 91-byte SPKI DER form, on one line, as DBMS_CRYPTO.VERIFY takes it. Not a secret.';
comment on column passkey_credentials.name is
  'Name shown in the person''s list, for example iPhone. Passkey if they gave none.';
comment on column passkey_credentials.created_at is
  'When the passkey was added.';
comment on column passkey_credentials.last_used_at is
  'When the passkey last signed the person in. Null if it has not been used since it was added.';
