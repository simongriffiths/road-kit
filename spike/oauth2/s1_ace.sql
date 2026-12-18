-- INTENT
-- Purpose: S1 of the OAuth 2.0 / DDS spike. Let ADMIN make HTTPS calls to roadkitdb's own ORDS host,
--   so the database can be shown fetching the spike JWKS (the outbound path jwks_uri needs in S2).
-- Approach: one host ACE, the minimum: principal ADMIN, host
--   geb0d0f36a9a4b0-roadkitdb.adb.uk-cardiff-1.oraclecloudapps.com, port 443 only, privilege http.
--   No wallet is set: ADB's utl_http trusts public CAs by default.
-- Expected: one row in DBA_HOST_ACES for ADMIN on that host.
-- Undo: dbms_network_acl_admin.remove_host_ace with the same arguments (in s1_drop.sql).
whenever oserror exit failure rollback
whenever sqlerror exit failure rollback

begin
  dbms_network_acl_admin.append_host_ace(
    host       => 'geb0d0f36a9a4b0-roadkitdb.adb.uk-cardiff-1.oraclecloudapps.com',
    lower_port => 443,
    upper_port => 443,
    ace        => xs$ace_type(privilege_list => xs$name_list('http'),
                              principal_name => 'ADMIN',
                              principal_type => xs_acl.ptype_db));
  commit;
end;
/

set linesize 200
column host format a65
column principal format a12
select host, lower_port, upper_port, principal, privilege
  from dba_host_aces
 where host = 'geb0d0f36a9a4b0-roadkitdb.adb.uk-cardiff-1.oraclecloudapps.com'
 order by principal;
