-- Password credentials for the ords_local_jwt_scaffold provider profile (spec-patch-09 section 3).
--
-- Replaces three usernames, three salts and three SHA-256 digests that were compiled into
-- JWT_SCAFFOLD_AUTH_API's package body as constants. That arrangement is why both repositories'
-- git histories had to be rewritten on 2026-08-18: a password change was a code change, so a
-- password lived in version control by construction.
--
-- SCAFFOLD-NAMESPACED, AND THAT IS THE DESIGN. This table drops with the scaffold when a
-- deployment selects external_oidc. Credentials are an identity-provider concern; ROAD_PRINCIPALS
-- stays keyed on (issuer, subject) and stays ignorant of how a subject was authenticated. That
-- ignorance is what let road-blogger change provider without touching the framework, and it is the
-- property the profile switch depends on. This table references ROAD_PRINCIPALS; nothing in the
-- ROAD_* surface may ever reference this table.
--
-- NO USERNAME COLUMN. The username IS the principal's subject. Login resolves
-- (issuer from the JWT profile, subject) against ROAD_PRINCIPALS and arrives here by principal_id,
-- so there is one identity namespace rather than two that can disagree.
-- ORA-955-tolerant, matching this table's own drop.sql -- see road-atlas F-10. The comment on
-- statements below stay outside the wrap: they are already idempotent on their own.
begin
  execute immediate q'[
    create table jwt_scaffold_credentials (
      principal_id  number not null,

      -- Per principal, 16 bytes from DBMS_CRYPTO.RANDOMBYTES. Two principals who choose the same
      -- password must not share a digest.
      salt          raw(16) not null,

      -- PBKDF2 output at the width JWT_SCAFFOLD_CRYPTO derives: one SHA-256 block.
      password_hash raw(32) not null,

      -- Stored PER ROW rather than assumed, so the cost can be raised without invalidating existing
      -- rows: each row is verified with the parameters it was written with.
      iterations    number not null,
      algorithm     varchar2(30 char) not null,

      created_at    timestamp with time zone default systimestamp not null,
      updated_at    timestamp with time zone default systimestamp not null,

      constraint jwt_scaffold_credentials_pk primary key (principal_id),

      -- ON DELETE CASCADE: a deleted principal must not leave a verifiable credential behind.
      constraint jwt_scaffold_cred_principal_fk foreign key (principal_id)
        references road_principals (principal_id) on delete cascade,

      -- A FLOOR AGAINST TYPOS, NOT A POLICY. The policy is JWT_SCAFFOLD_CRYPTO.C_DEFAULT_ITERATIONS
      -- (10,000, guarded by jwt_scaffold_crypto_test.test_default_cost_not_weakened). This constraint
      -- exists to reject `iterations => 10` written where 10000 was meant, which would otherwise store
      -- a verifiable and nearly worthless digest.
      constraint jwt_scaffold_cred_iterations_ck check (iterations >= 1000),

      -- Named values only. An unrecognised algorithm produces a row nothing can verify, which surfaces
      -- as a failed login rather than as the data error it is. A second algorithm is a deliberate
      -- change to this constraint.
      constraint jwt_scaffold_cred_algorithm_ck check (algorithm in ('PBKDF2-HMAC-SHA256'))
    )
  ]';
exception
  when others then
    if sqlcode != -955 then
      raise;
    end if;
end;
/

comment on table jwt_scaffold_credentials is
  'Password credentials for logins through the local JWT scaffold, one row per principal that has a password (spec-patch-09 section 3). Development use only (authentication-spec-v1 section 11.5). Written by bin/set-principal-password.sh. The table stays in the schema under the external_oidc profile, where ORDS does not accept the scaffold''s tokens (spec-patch-09 section 2.3a).';
comment on column jwt_scaffold_credentials.principal_id is
  'The principal these credentials authenticate. Also the username, via ROAD_PRINCIPALS.SUBJECT. Deleting the principal deletes the row.';
comment on column jwt_scaffold_credentials.salt is
  '16 random bytes, made for this row when the password is set (bin/set-principal-password.sh makes them outside the database), so two principals with the same password do not share a hash.';
comment on column jwt_scaffold_credentials.password_hash is
  'PBKDF2-HMAC-SHA256 output, 32 bytes, derived from the password with this row''s salt and iteration count. The password itself is never stored or sent to the database.';
comment on column jwt_scaffold_credentials.iterations is
  'PBKDF2 iteration count this row was written with, and must be verified with.';
comment on column jwt_scaffold_credentials.algorithm is
  'Key derivation function used, so a future change of primitive is a new value rather than a silent reinterpretation of the stored bytes.';
comment on column jwt_scaffold_credentials.created_at is
  'When a password was first stored for the principal.';
comment on column jwt_scaffold_credentials.updated_at is
  'When the row last changed, which is when the password was last set. Set by trigger jwt_scaffold_credentials_updated_at_trg.';
