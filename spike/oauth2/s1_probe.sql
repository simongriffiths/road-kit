-- INTENT
-- Purpose: S1 pre-check for the OAuth 2.0 spike. Read-only.
-- Approach: Find what ORDS_ADMIN offers for defining another schema's REST objects, whether
--   SPIKE_OAUTH2 or an ORDS alias spike_oauth2 already exists, ADMIN's network ACEs, and the ORDS host.
-- Expected: ORDS_ADMIN procedures with P_SCHEMA; no SPIKE_OAUTH2 user yet.
set linesize 250 pagesize 500 feedback off
column object_name format a20
column procedure_name format a40
column argument_name format a30
column host format a60
column principal format a20
column privilege format a12
prompt == ORDS_ADMIN procedures
select distinct procedure_name from all_procedures where object_name = 'ORDS_ADMIN' order by 1;
prompt == ORDS_ADMIN procedures that take P_SCHEMA
select distinct object_name, procedure_name from all_arguments
 where object_name = 'ORDS_ADMIN' and argument_name = 'P_SCHEMA' order by 2;
prompt == existing user
select username, authentication_type from dba_users where username = 'SPIKE_OAUTH2';
prompt == existing ORDS schemas like spike
select parsing_schema, pattern, status from dba_ords_schemas where lower(pattern) like 'spike%' or parsing_schema like 'SPIKE%';
prompt == host ACEs
select host, lower_port, upper_port, principal, privilege from dba_host_aces order by host, principal;
prompt == ords base url hints
select sys_context('userenv','db_name') db_name from dual;
