-- INTENT
-- Purpose: S2 step 5 of the OAuth 2.0 / DDS spike. ALTER SYSTEM SET IDENTITY_PROVIDER_TYPE was
--          refused with ORA-01031 (s2_set_type.sql, s2_set_type_noscope.sql). Try ADB's documented
--          route for external identity providers, DBMS_CLOUD_ADMIN.ENABLE_EXTERNAL_AUTHENTICATION,
--          with type OAUTH2 and the plan's section 3 JSON as params.
-- Approach: one anonymous block as ADMIN, force => true (S0 found type NONE, so nothing is replaced).
--          Then read the three identity_provider_* parameters.
-- Expected: either OAUTH2 is accepted (parameters change) or the type or JSON is refused.
-- Undo: spike/oauth2/s2_reset.sql (DBMS_CLOUD_ADMIN.DISABLE_EXTERNAL_AUTHENTICATION, then RESET).
set linesize 250 pagesize 200 long 100000 serveroutput on
column name format a32
column value format a200
declare
  l_issuer constant varchar2(200) :=
    'https://GEB0D0F36A9A4B0-ROADKITDB.adb.uk-cardiff-1.oraclecloudapps.com/ords/spike_oauth2/idp';
  l_params clob;
begin
  l_params := '{'
    || '"issuer": "' || l_issuer || '",'
    || '"jwks_uri": "' || l_issuer || '/certs",'
    || '"audience": "db_app",'
    || '"username_claim": "preferred_username",'
    || '"unique_id_claim": "sub",'
    || '"application_id_claim": "client_id",'
    || '"roles_claim": "roles"'
    || '}';
  dbms_output.put_line('params: ' || l_params);
  dbms_cloud_admin.enable_external_authentication(
    type   => 'OAUTH2',
    force  => true,
    params => l_params);
  dbms_output.put_line('ENABLE_EXTERNAL_AUTHENTICATION returned');
end;
/
select name, nvl(value, '<null>') value, isdefault, ismodified
  from v$parameter where name like 'identity%' order by name;
