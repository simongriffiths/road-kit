-- INTENT
-- Purpose: Undo for S2 of the OAuth 2.0 / DDS spike. Put the three identity_provider_*
--          parameters back to the values recorded by s2_before.sql at 00:58:52 on 18 December 2026:
--          identity_provider_type NONE, identity_provider_config and identity_provider_oauth_config
--          null, all ISDEFAULT TRUE and none in the spfile.
-- Approach: ALTER SYSTEM RESET for each parameter (SCOPE=BOTH), since all three were at their
--          defaults and unset in the spfile; RESET restores that state exactly, where SET would
--          leave an explicit spfile entry. Then read the parameters back.
--          DBMS_CLOUD_ADMIN.DISABLE_EXTERNAL_AUTHENTICATION is NOT called: S2 step 5
--          (ENABLE_EXTERNAL_AUTHENTICATION type OAUTH2) failed with ORA-20004 and enabled nothing.
-- Status: WRITTEN, NOT RUN. As of S2 nothing needs resetting: every change was refused
--          (ORA-01031) and the final read matched the before values. Run it only if a later stage
--          manages to change a parameter. If RESET is refused, the fallback is
--          ALTER SYSTEM SET IDENTITY_PROVIDER_TYPE = NONE SCOPE=BOTH, and the same ORA-01031 is likely.
-- Expected: three parameters at default.
set linesize 250 pagesize 200
column name format a32
column value format a80
ALTER SYSTEM RESET IDENTITY_PROVIDER_TYPE SCOPE=BOTH;
ALTER SYSTEM RESET IDENTITY_PROVIDER_CONFIG SCOPE=BOTH;
select name, nvl(value, '<null>') value, isdefault, ismodified
  from v$parameter where name like 'identity%' order by name;
