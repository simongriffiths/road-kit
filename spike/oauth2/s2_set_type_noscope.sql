-- INTENT
-- Purpose: S2 step 3, second and last try. s2_set_type.sql (SCOPE=BOTH) was refused with
--          ORA-01031. This repeats the statement without a SCOPE clause, to see whether the
--          refusal is about writing the spfile or about the parameter itself.
-- Approach: ALTER SYSTEM SET IDENTITY_PROVIDER_TYPE = OAUTH2 (no SCOPE), then read the parameter.
-- Differs from the failed run: SCOPE clause removed. No other workaround will be tried.
-- Expected: ORA-01031 again (lockdown on the parameter) or success.
-- Undo: spike/oauth2/s2_reset.sql.
set linesize 250 pagesize 200
column name format a32
column value format a80
ALTER SYSTEM SET IDENTITY_PROVIDER_TYPE = OAUTH2;
select name, nvl(value, '<null>') value, isdefault, ismodified
  from v$parameter where name like 'identity%' order by name;
