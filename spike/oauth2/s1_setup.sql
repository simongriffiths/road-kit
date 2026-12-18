-- INTENT
-- Purpose: S1 of the OAuth 2.0 / DDS spike (planning/spike-oauth2-end-user-context.md section 4).
--   Create the schema-only account SPIKE_OAUTH2 and the issuer's tables, seeded with three test users.
-- Approach: As ADMIN on roadkitdb. CREATE USER ... NO AUTHENTICATION (no password exists for it),
--   direct grants the definer's-rights package needs, schema-qualified DDL, and an IDP_CONFIG row
--   with no key and no secret. The key and secret are loaded separately by s1_load_secrets.sh,
--   through query mode, so they never appear in a file or a log.
-- Expected: user, IDP_CONFIG (1 row, key columns null), IDP_USERS (alice, bob, carol).
-- Reason: the spike needs its own issuer whose tokens it controls; nothing goes in ROAD_KIT_DEV.
-- Undo: spike/oauth2/s1_drop.sql.
whenever oserror exit failure rollback
whenever sqlerror exit failure rollback
set serveroutput on size unlimited

create user spike_oauth2 no authentication
  default tablespace data
  quota 50m on data;

-- CREATE SESSION: ORDS reaches the schema by proxy (ORDS_PUBLIC_USER connect through), which needs it.
-- DBMS_CRYPTO: the package signs and hashes in definer's rights, so the grant must be direct.
grant create session to spike_oauth2;
grant execute on sys.dbms_crypto to spike_oauth2;

create table spike_oauth2.idp_config (
  config_id          number         default 1 not null,
  issuer             varchar2(512)  not null,
  client_id          varchar2(128)  not null,
  client_secret_hash varchar2(64),
  kid                varchar2(128),
  private_key_b64    clob,
  public_n           varchar2(4000),
  public_e           varchar2(64),
  updated_at         timestamp with time zone default systimestamp not null,
  constraint idp_config_pk primary key (config_id),
  constraint idp_config_one_row check (config_id = 1)
);

create table spike_oauth2.idp_users (
  username  varchar2(255) not null,
  sub       varchar2(36)  not null,
  roles     varchar2(4000) not null,
  constraint idp_users_pk primary key (username),
  constraint idp_users_sub_uk unique (sub),
  constraint idp_users_roles_json check (roles is json)
);

insert into spike_oauth2.idp_config (config_id, issuer, client_id)
values (1,
        'https://GEB0D0F36A9A4B0-ROADKITDB.adb.uk-cardiff-1.oraclecloudapps.com/ords/spike_oauth2/idp',
        'ords_client');

-- sub is a UUID-shaped string from SYS_GUID, as an IdP's opaque user id would be.
insert into spike_oauth2.idp_users (username, sub, roles)
select username,
       lower(regexp_replace(rawtohex(sys_guid()),
             '^(.{8})(.{4})(.{4})(.{4})(.{12})$', '\1-\2-\3-\4-\5')),
       roles
  from (select 'alice@spike.test' username, '["EMPLOYEE"]' roles from dual union all
        select 'bob@spike.test',            '["EMPLOYEE"]'       from dual union all
        select 'carol@spike.test',          '["MANAGER"]'        from dual);

commit;

select username, sub, roles from spike_oauth2.idp_users order by username;
