-- INTENT
-- Purpose: Tear down S1 of the OAuth 2.0 / DDS spike: the ORDS module and schema mapping, the
--   SPIKE_OAUTH2 user and everything it owns (key, client-secret digest, test users, package), and
--   ADMIN's host ACE for roadkitdb's ORDS host.
-- Approach: As ADMIN. ORDS_ADMIN.DELETE_MODULE and DROP_REST_FOR_SCHEMA with P_SCHEMA, then
--   DROP USER ... CASCADE, then REMOVE_HOST_ACE with exactly the arguments s1_ace.sql used. Each step
--   tolerates "already gone" so the script can be rerun.
-- Expected: no SPIKE_OAUTH2 in DBA_USERS or DBA_ORDS_SCHEMAS; no ADMIN ACE on that host. LF_PUR's
--   ACE on the same host is not touched.
-- Reason: spike cleanup. Run only when the spike closes, after any later stages' teardown (data
--   grants, data roles, application identity, SPIKE_DB_ROLE, identity_provider_* reset).
whenever oserror exit failure rollback
whenever sqlerror exit failure rollback

begin
  begin
    ords_admin.delete_module(p_schema => 'SPIKE_OAUTH2', p_module_name => 'spike_oauth2.idp');
  exception
    when others then
      dbms_output.put_line('delete_module: ' || sqlerrm);
  end;
  begin
    ords_admin.drop_rest_for_schema(p_schema => 'SPIKE_OAUTH2');
  exception
    when others then
      dbms_output.put_line('drop_rest_for_schema: ' || sqlerrm);
  end;
  commit;
end;
/

declare
  l_count number;
begin
  select count(*) into l_count from dba_users where username = 'SPIKE_OAUTH2';
  if l_count = 1 then
    execute immediate 'drop user spike_oauth2 cascade';
  end if;
end;
/

begin
  dbms_network_acl_admin.remove_host_ace(
    host             => 'geb0d0f36a9a4b0-roadkitdb.adb.uk-cardiff-1.oraclecloudapps.com',
    lower_port       => 443,
    upper_port       => 443,
    ace              => xs$ace_type(privilege_list => xs$name_list('http'),
                                    principal_name => 'ADMIN',
                                    principal_type => xs_acl.ptype_db),
    remove_empty_acl => true);
  commit;
end;
/

select count(*) spike_users from dba_users where username = 'SPIKE_OAUTH2';
select count(*) spike_ords_schemas from dba_ords_schemas where parsing_schema = 'SPIKE_OAUTH2';
select host, principal, privilege from dba_host_aces
 where host = 'geb0d0f36a9a4b0-roadkitdb.adb.uk-cardiff-1.oraclecloudapps.com';
