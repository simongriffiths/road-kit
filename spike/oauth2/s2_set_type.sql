-- INTENT
-- Purpose: S2 step 3 of the OAuth 2.0 / DDS spike (planning/spike-oauth2-end-user-context.md,
--          section 4). Test whether ADB lets ADMIN set IDENTITY_PROVIDER_TYPE = OAUTH2.
-- Approach: ALTER SYSTEM SET ... SCOPE=BOTH as the DDS guide gives it, then read the parameter.
--          Database-wide on roadkitdb (dev). S0 found the parameter NONE and no repo using it.
-- Expected: either success (value OAUTH2) or a lockdown refusal; both are findings.
-- Undo: spike/oauth2/s2_reset.sql (ALTER SYSTEM RESET identity_provider_type).
set linesize 250 pagesize 200
column name format a32
column value format a80
ALTER SYSTEM SET IDENTITY_PROVIDER_TYPE = OAUTH2 SCOPE=BOTH;
select name, nvl(value, '<null>') value, isdefault, ismodified
  from v$parameter where name like 'identity%' order by name;
