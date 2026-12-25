whenever oserror exit failure rollback
whenever sqlerror exit failure rollback

-- INTENT:
-- Purpose: Drop the framework scaffold tables.
-- Approach: Invoke the per-table drop scripts under db/tables/.
-- Reason: Part of the full teardown; also allows a single table to be rebuilt.
-- Expected objects: REMOVED - UI_ASSETS, JWT_SCAFFOLD_CONFIG
-- Risk: HIGH - DESTRUCTIVE AND IRREVERSIBLE. All rows are lost, including uploaded UI
--   assets and JWT signing key material. No backup is taken.
-- Prior history checked: Confirm target environment before running.
-- END INTENT

prompt === drop tables ===
@bin/sql/log BEGIN db/tables/road_deploys.drop.sql
@db/tables/road_deploys.drop.sql
@bin/sql/log END db/tables/road_deploys.drop.sql
@bin/sql/log BEGIN db/tables/road_contract.drop.sql
@db/tables/road_contract.drop.sql
@bin/sql/log END db/tables/road_contract.drop.sql
@bin/sql/log BEGIN db/tables/road_api_keys.drop.sql
@db/tables/road_api_keys.drop.sql
@bin/sql/log END db/tables/road_api_keys.drop.sql
@bin/sql/log BEGIN db/tables/road_agents.drop.sql
@db/tables/road_agents.drop.sql
@bin/sql/log END db/tables/road_agents.drop.sql
@bin/sql/log BEGIN db/tables/email_queue.drop.sql
@db/tables/email_queue.drop.sql
@bin/sql/log END db/tables/email_queue.drop.sql
@bin/sql/log BEGIN db/tables/signin_links.drop.sql
@db/tables/signin_links.drop.sql
@bin/sql/log END db/tables/signin_links.drop.sql
@bin/sql/log BEGIN db/tables/passkey_challenges.drop.sql
@db/tables/passkey_challenges.drop.sql
@bin/sql/log END db/tables/passkey_challenges.drop.sql
@bin/sql/log BEGIN db/tables/passkey_credentials.drop.sql
@db/tables/passkey_credentials.drop.sql
@bin/sql/log END db/tables/passkey_credentials.drop.sql
@bin/sql/log BEGIN db/tables/jwt_scaffold_login_failures.drop.sql
@db/tables/jwt_scaffold_login_failures.drop.sql
@bin/sql/log END db/tables/jwt_scaffold_login_failures.drop.sql
@bin/sql/log BEGIN db/tables/jwt_scaffold_credentials.drop.sql
@db/tables/jwt_scaffold_credentials.drop.sql
@bin/sql/log END db/tables/jwt_scaffold_credentials.drop.sql
@bin/sql/log BEGIN db/tables/road_principal_roles.drop.sql
@db/tables/road_principal_roles.drop.sql
@bin/sql/log END db/tables/road_principal_roles.drop.sql
@bin/sql/log BEGIN db/tables/road_role_permissions.drop.sql
@db/tables/road_role_permissions.drop.sql
@bin/sql/log END db/tables/road_role_permissions.drop.sql
@bin/sql/log BEGIN db/tables/road_permissions.drop.sql
@db/tables/road_permissions.drop.sql
@bin/sql/log END db/tables/road_permissions.drop.sql
@bin/sql/log BEGIN db/tables/road_roles.drop.sql
@db/tables/road_roles.drop.sql
@bin/sql/log END db/tables/road_roles.drop.sql
@bin/sql/log BEGIN db/tables/road_principals.drop.sql
@db/tables/road_principals.drop.sql
@bin/sql/log END db/tables/road_principals.drop.sql
@bin/sql/log BEGIN db/tables/road_config.drop.sql
@db/tables/road_config.drop.sql
@bin/sql/log END db/tables/road_config.drop.sql
@bin/sql/log BEGIN db/tables/road_decisions.drop.sql
@db/tables/road_decisions.drop.sql
@bin/sql/log END db/tables/road_decisions.drop.sql
@bin/sql/log BEGIN db/tables/road_api_log.drop.sql
@db/tables/road_api_log.drop.sql
@bin/sql/log END db/tables/road_api_log.drop.sql
@bin/sql/log BEGIN db/tables/error_log.drop.sql
@db/tables/error_log.drop.sql
@bin/sql/log END db/tables/error_log.drop.sql
@bin/sql/log BEGIN db/tables/jwt_scaffold_config.drop.sql
@db/tables/jwt_scaffold_config.drop.sql
@bin/sql/log END db/tables/jwt_scaffold_config.drop.sql
@bin/sql/log BEGIN db/tables/road_deploy_tokens.drop.sql
@db/tables/road_deploy_tokens.drop.sql
@bin/sql/log END db/tables/road_deploy_tokens.drop.sql
@bin/sql/log BEGIN db/tables/ui_assets.drop.sql
@db/tables/ui_assets.drop.sql
@bin/sql/log END db/tables/ui_assets.drop.sql
