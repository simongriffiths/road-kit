-- INTENT
-- Purpose: S0 follow-up. Read-only: ORDS version, parameter descriptions, ENABLE_EXTERNAL_AUTHENTICATION arguments.
set linesize 250 pagesize 200 feedback off
column name format a32
column description format a90
column argument_name format a24
column data_type format a14
prompt == ords version
select ords.installed_version as ords_version from dual;
prompt == parameter descriptions
select name, description from v$parameter where name like 'identity%' order by name;
prompt == ENABLE_EXTERNAL_AUTHENTICATION arguments
select overload, position, argument_name, data_type, defaulted from all_arguments
 where package_name = 'DBMS_CLOUD_ADMIN' and object_name = 'ENABLE_EXTERNAL_AUTHENTICATION'
 order by overload, position;
