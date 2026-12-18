-- INTENT
-- Purpose: S0 of the OAuth 2.0 / DDS spike (planning/spike-oauth2-end-user-context.md). Read-only.
-- Approach: dictionary and v$ reads as ADMIN on roadkitdb. No DDL, no ALTER, no DML.
-- Expected: version, identity provider parameters and their valid values, DDS privileges.
set linesize 250 pagesize 200 feedback off
column name format a32
column value format a60
column banner_full format a120
prompt == version
select banner_full from v$version;
select version_full from v$instance;
prompt == ords
select ords_metadata.ords_installed_version.get_version as ords_version from dual;
prompt == identity parameters
select name, value, isses_modifiable, issys_modifiable, ispdb_modifiable
  from v$parameter where name like 'identity%' order by name;
prompt == valid values
select name, value, isdefault from v$parameter_valid_values where name like 'identity%' order by name, ordinal;
prompt == DDS-related system privileges that exist
select name from system_privilege_map
 where name like '%DATA ROLE%' or name like '%END USER%' or name like '%DATA GRANT%'
    or name like '%APPLICATION IDENTITY%' or name like '%DATA SECURITY%'
 order by name;
prompt == which of those ADMIN holds in this session
select privilege from session_privs
 where privilege like '%DATA ROLE%' or privilege like '%END USER%' or privilege like '%DATA GRANT%'
    or privilege like '%APPLICATION IDENTITY%'
 order by privilege;
prompt == DBMS_CLOUD_ADMIN external authentication procedures
select object_name, procedure_name from all_procedures
 where object_name = 'DBMS_CLOUD_ADMIN' and procedure_name like '%EXTERNAL_AUTH%';
prompt == DDS dictionary views present
select view_name from all_views where owner = 'SYS'
   and (view_name like '%END_USER%' or view_name like '%DATA_ROLE%' or view_name like '%DATA_GRANT%'
        or view_name like '%APPLICATION_IDENT%') order by view_name;
