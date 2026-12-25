whenever oserror exit failure rollback
whenever sqlerror exit failure rollback

-- INTENT:
-- Purpose: Compile the framework package specifications.
-- Approach: Invoke each .pks under db/package_specs/ in dependency order.
-- Reason: Specs compile before bodies so dependent bodies resolve on first pass.
-- Expected objects:
--   UI_ASSETS_API, HEALTH_API, JWT_SCAFFOLD_CRYPTO, JWT_SCAFFOLD_AUTH_API, SESSION_API (specs)
-- Risk: Low. Recompiling a spec invalidates dependent bodies until 70_package_bodies runs.
-- Prior history checked: Check db-history for recent USER_ERRORS on these packages.
-- END INTENT

prompt === deploy package specs ===
@bin/sql/log BEGIN db/package_specs/ui_assets_api.pks
@db/package_specs/ui_assets_api.pks
@bin/sql/log END db/package_specs/ui_assets_api.pks
@bin/sql/log BEGIN db/package_specs/road_deploy_api.pks
@db/package_specs/road_deploy_api.pks
@bin/sql/log END db/package_specs/road_deploy_api.pks
@bin/sql/log BEGIN db/package_specs/health_api.pks
@db/package_specs/health_api.pks
@bin/sql/log END db/package_specs/health_api.pks
@bin/sql/log BEGIN db/package_specs/jwt_scaffold_crypto.pks
@db/package_specs/jwt_scaffold_crypto.pks
@bin/sql/log END db/package_specs/jwt_scaffold_crypto.pks
@bin/sql/log BEGIN db/package_specs/jwt_scaffold_crypto_test.pks
@db/package_specs/jwt_scaffold_crypto_test.pks
@bin/sql/log END db/package_specs/jwt_scaffold_crypto_test.pks
@bin/sql/log BEGIN db/package_specs/jwt_scaffold_auth_api.pks
@db/package_specs/jwt_scaffold_auth_api.pks
@bin/sql/log END db/package_specs/jwt_scaffold_auth_api.pks
@bin/sql/log BEGIN db/package_specs/jwt_scaffold_auth_api_test.pks
@db/package_specs/jwt_scaffold_auth_api_test.pks
@bin/sql/log END db/package_specs/jwt_scaffold_auth_api_test.pks
@bin/sql/log BEGIN db/package_specs/session_api.pks
@db/package_specs/session_api.pks
@bin/sql/log END db/package_specs/session_api.pks
@bin/sql/log BEGIN db/package_specs/error_api.pks
@db/package_specs/error_api.pks
@bin/sql/log END db/package_specs/error_api.pks
@bin/sql/log BEGIN db/package_specs/error_api_test.pks
@db/package_specs/error_api_test.pks
@bin/sql/log END db/package_specs/error_api_test.pks
@bin/sql/log BEGIN db/package_specs/road_ctx_pkg.pks
@db/package_specs/road_ctx_pkg.pks
@bin/sql/log END db/package_specs/road_ctx_pkg.pks
@bin/sql/log BEGIN db/package_specs/road_ctx_pkg_test.pks
@db/package_specs/road_ctx_pkg_test.pks
@bin/sql/log END db/package_specs/road_ctx_pkg_test.pks
@bin/sql/log BEGIN db/package_specs/road_admin_api.pks
@db/package_specs/road_admin_api.pks
@bin/sql/log END db/package_specs/road_admin_api.pks
@bin/sql/log BEGIN db/package_specs/road_agent_api.pks
@db/package_specs/road_agent_api.pks
@bin/sql/log END db/package_specs/road_agent_api.pks
@bin/sql/log BEGIN db/package_specs/road_agent_api_test.pks
@db/package_specs/road_agent_api_test.pks
@bin/sql/log END db/package_specs/road_agent_api_test.pks
@bin/sql/log BEGIN db/package_specs/passkey_api.pks
@db/package_specs/passkey_api.pks
@bin/sql/log END db/package_specs/passkey_api.pks
@bin/sql/log BEGIN db/package_specs/passkey_api_test.pks
@db/package_specs/passkey_api_test.pks
@bin/sql/log END db/package_specs/passkey_api_test.pks
@bin/sql/log BEGIN db/package_specs/email_api.pks
@db/package_specs/email_api.pks
@bin/sql/log END db/package_specs/email_api.pks
@bin/sql/log BEGIN db/package_specs/email_api_test.pks
@db/package_specs/email_api_test.pks
@bin/sql/log END db/package_specs/email_api_test.pks
@bin/sql/log BEGIN db/package_specs/road_admin_api_test.pks
@db/package_specs/road_admin_api_test.pks
@bin/sql/log END db/package_specs/road_admin_api_test.pks
@bin/sql/log BEGIN db/package_specs/road_audit_api.pks
@db/package_specs/road_audit_api.pks
@bin/sql/log END db/package_specs/road_audit_api.pks
@bin/sql/log BEGIN db/package_specs/road_audit_api_test.pks
@db/package_specs/road_audit_api_test.pks
@bin/sql/log END db/package_specs/road_audit_api_test.pks
@bin/sql/log BEGIN db/package_specs/road_decision_api.pks
@db/package_specs/road_decision_api.pks
@bin/sql/log END db/package_specs/road_decision_api.pks
@bin/sql/log BEGIN db/package_specs/road_decision_api_test.pks
@db/package_specs/road_decision_api_test.pks
@bin/sql/log END db/package_specs/road_decision_api_test.pks
@bin/sql/log BEGIN db/package_specs/road_surface_api.pks
@db/package_specs/road_surface_api.pks
@bin/sql/log END db/package_specs/road_surface_api.pks
@bin/sql/log BEGIN db/package_specs/road_surface_api_test.pks
@db/package_specs/road_surface_api_test.pks
@bin/sql/log END db/package_specs/road_surface_api_test.pks
