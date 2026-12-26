whenever oserror exit failure rollback
whenever sqlerror exit failure rollback

-- INTENT:
-- Purpose: Give one application schema what it needs to send email: CREATE JOB, and network access to
--   one mail server on one port.
-- Approach: Check the three arguments, grant, add the network ACE if it is absent, then list the result.
-- Reason: spec-patch-20 part 2 -- the app emails setup links from a scheduler job.
-- Expected objects: one system privilege and one network ACE for the schema.
-- Risk: Medium. Run as ADMIN. Safe to run again. The end of the script says how to take it back.
-- Prior history checked: 20261225_220953 on admin, which added CREATE JOB and the ACE for ROAD_KIT_DEV.
-- END INTENT

-- Run it with bin/grant-email-privileges.sh, which passes the arguments: schema, mail server, port.

set define on
set verify off
set feedback on
set serveroutput on size unlimited

define schema_user = "&1"
define smtp_host = "&2"
define smtp_port = "&3"

prompt
prompt === ROAD Grant Email Privileges ===
prompt

-- What the schema gets, and why:
--   CREATE JOB     the scheduler job that sends the queued emails.
--   A network ACE  the "smtp" privilege on one host and one port, for this schema alone. That is all
--                  UTL_SMTP needs. It gives no HTTP access and no name lookup.
-- UTL_SMTP and DBMS_SCHEDULER need no grant: PUBLIC can already execute them.
--
-- Not granted here: what saving the mail server's user name and password needs. On 25 December 2026, on
-- Autonomous Database, "grant create credential" to the schema printed "Grant succeeded", but the privilege was
-- in none of DBA_SYS_PRIVS, USER_SYS_PRIVS and SESSION_PRIVS, and DBMS_CREDENTIAL.CREATE_CREDENTIAL in
-- the schema failed with ORA-27486 (insufficient privileges). admin/README.md says what to use instead.

-- Every check comes before the first grant, so a wrong answer changes nothing.
declare
  l_exists number;
begin
  select count(*)
    into l_exists
    from dba_users
   where username = upper('&&schema_user')
     and oracle_maintained = 'N';

  if l_exists = 0 then
    raise_application_error(-20002, 'Not an application schema: ' || upper('&&schema_user'));
  end if;

  -- A full host name only: a wildcard such as *.oraclecloud.com would open far more than mail.
  if not regexp_like('&&smtp_host', '^[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+$') then
    raise_application_error(-20002, 'Not a full host name: &&smtp_host');
  end if;

  if not regexp_like('&&smtp_port', '^[0-9]{1,5}$') then
    raise_application_error(-20002, 'Not a port number: &&smtp_port');
  end if;
end;
/

grant create job to &&schema_user;

declare
  l_exists number;
begin
  select count(*)
    into l_exists
    from dba_host_aces
   where lower(host) = lower('&&smtp_host')
     and lower_port = to_number('&&smtp_port')
     and upper_port = to_number('&&smtp_port')
     and principal = upper('&&schema_user')
     and upper(privilege) = 'SMTP'
     and grant_type = 'GRANT';

  if l_exists > 0 then
    dbms_output.put_line('The network ACE is already there.');
  else
    dbms_network_acl_admin.append_host_ace(
      host       => lower('&&smtp_host'),
      lower_port => to_number('&&smtp_port'),
      upper_port => to_number('&&smtp_port'),
      ace        => xs$ace_type(
                      privilege_list => xs$name_list('smtp'),
                      principal_name => upper('&&schema_user'),
                      principal_type => xs_acl.ptype_db));
    commit;
    dbms_output.put_line('The network ACE was added.');
  end if;
end;
/

prompt
prompt What the schema now has:
prompt

select privilege
  from dba_sys_privs
 where grantee = upper('&&schema_user')
   and privilege = 'CREATE JOB';

-- Every network ACE of the schema, not only this one, so that anything wider shows.
select host, lower_port, upper_port, privilege, grant_type
  from dba_host_aces
 where principal = upper('&&schema_user')
 order by host, lower_port, privilege;

-- To take it all back, as ADMIN. Dropping the schema does not remove its ACE, so do this first:
--   begin
--     dbms_network_acl_admin.remove_host_ace(
--       host       => '<mail server>',
--       lower_port => <port>,
--       upper_port => <port>,
--       ace        => xs$ace_type(privilege_list => xs$name_list('smtp'),
--                                 principal_name => '<SCHEMA>',
--                                 principal_type => xs_acl.ptype_db),
--       remove_empty_acl => true);
--     commit;
--   end;
--   revoke create job from <SCHEMA>;

undefine schema_user
undefine smtp_host
undefine smtp_port
undefine 1
undefine 2
undefine 3
set define off
