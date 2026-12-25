whenever oserror exit failure rollback
whenever sqlerror exit failure rollback

-- INTENT:
-- Purpose: Remove the ORDS modules for the framework scaffold.
-- Approach: Invoke each module drop script under api/modules/.
-- Reason: Part of the full teardown; also used to rebuild the API surface cleanly.
-- Expected objects: REMOVED - ORDS modules health, auth, session, ui, admin, agents, passkeys, contract, api_auth
-- Risk: Medium. No data loss, but every endpoint 404s until 90_rest.sql reruns.
-- Prior history checked: Not usually needed - safe to rerun.
-- END INTENT

prompt === drop ords modules ===
@bin/sql/log BEGIN api/modules/api_auth/module.drop.sql
@api/modules/api_auth/module.drop.sql
@bin/sql/log END api/modules/api_auth/module.drop.sql
@bin/sql/log BEGIN api/modules/admin/privileges.drop.sql
@api/modules/admin/privileges.drop.sql
@bin/sql/log END api/modules/admin/privileges.drop.sql
@bin/sql/log BEGIN api/modules/admin/module.drop.sql
@api/modules/admin/module.drop.sql
@bin/sql/log END api/modules/admin/module.drop.sql
@bin/sql/log BEGIN api/modules/passkeys/privileges.drop.sql
@api/modules/passkeys/privileges.drop.sql
@bin/sql/log END api/modules/passkeys/privileges.drop.sql
@bin/sql/log BEGIN api/modules/passkeys/module.drop.sql
@api/modules/passkeys/module.drop.sql
@bin/sql/log END api/modules/passkeys/module.drop.sql
@bin/sql/log BEGIN api/modules/agents/privileges.drop.sql
@api/modules/agents/privileges.drop.sql
@bin/sql/log END api/modules/agents/privileges.drop.sql
@bin/sql/log BEGIN api/modules/agents/module.drop.sql
@api/modules/agents/module.drop.sql
@bin/sql/log END api/modules/agents/module.drop.sql
@bin/sql/log BEGIN api/modules/deploy/privileges.drop.sql
@api/modules/deploy/privileges.drop.sql
@bin/sql/log END api/modules/deploy/privileges.drop.sql
@bin/sql/log BEGIN api/modules/deploy/module.drop.sql
@api/modules/deploy/module.drop.sql
@bin/sql/log END api/modules/deploy/module.drop.sql
@bin/sql/log BEGIN api/modules/ui/privileges.drop.sql
@api/modules/ui/privileges.drop.sql
@bin/sql/log END api/modules/ui/privileges.drop.sql
@bin/sql/log BEGIN api/modules/ui/module.drop.sql
@api/modules/ui/module.drop.sql
@bin/sql/log END api/modules/ui/module.drop.sql
@bin/sql/log BEGIN api/modules/session/privileges.drop.sql
@api/modules/session/privileges.drop.sql
@bin/sql/log END api/modules/session/privileges.drop.sql
@bin/sql/log BEGIN api/modules/session/module.drop.sql
@api/modules/session/module.drop.sql
@bin/sql/log END api/modules/session/module.drop.sql
@bin/sql/log BEGIN api/modules/auth/privileges.drop.sql
@api/modules/auth/privileges.drop.sql
@bin/sql/log END api/modules/auth/privileges.drop.sql
@bin/sql/log BEGIN api/modules/auth/module.drop.sql
@api/modules/auth/module.drop.sql
@bin/sql/log END api/modules/auth/module.drop.sql
@bin/sql/log BEGIN api/modules/contract/module.drop.sql
@api/modules/contract/module.drop.sql
@bin/sql/log END api/modules/contract/module.drop.sql
@bin/sql/log BEGIN api/modules/health/privileges.drop.sql
@api/modules/health/privileges.drop.sql
@bin/sql/log END api/modules/health/privileges.drop.sql
@bin/sql/log BEGIN api/modules/health/module.drop.sql
@api/modules/health/module.drop.sql
@bin/sql/log END api/modules/health/module.drop.sql
