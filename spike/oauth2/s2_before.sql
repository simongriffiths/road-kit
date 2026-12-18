-- INTENT
-- Purpose: S2 step 1 of the OAuth 2.0 / DDS spike. Record the identity_provider_* parameters
--          before any change, so s2_reset.sql can put them back. Read-only.
-- Approach: v$parameter and v$parameter_valid_values as ADMIN on roadkitdb. No DDL, no ALTER.
-- Expected: identity_provider_type NONE, the two config parameters empty (as S0 found).
set linesize 250 pagesize 200 feedback off long 100000
column name format a32
column value format a80
column isdefault format a9
prompt == s2_before: identity parameters
select name, nvl(value, '<null>') value, isdefault, ismodified
  from v$parameter where name like 'identity%' order by name;
prompt == s2_before: spfile entries
select name, nvl(value, '<null>') value, isspecified
  from v$spparameter where name like 'identity%' order by name;
prompt == s2_before: valid values
select * from v$parameter_valid_values where name like 'identity%' order by name, ordinal;
