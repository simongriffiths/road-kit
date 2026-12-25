whenever oserror exit failure rollback
whenever sqlerror exit failure rollback

-- INTENT:
-- Purpose: Create the framework scaffold tables.
-- Approach: Invoke the per-table create scripts under db/tables/.
-- Reason: Table DDL is kept one-object-per-file so a single table can be redeployed.
-- Expected objects:
--   UI_ASSETS
--   JWT_SCAFFOLD_CONFIG
-- Risk: Low on an empty schema. HIGH if the tables already hold data - the create
--   scripts do not drop, so this fails rather than silently replacing.
-- Prior history checked: Search db-history for prior table deploys before rerunning.
-- END INTENT

prompt === deploy tables ===
@bin/sql/log BEGIN db/tables/ui_assets.create.sql
@db/tables/ui_assets.create.sql
@bin/sql/log END db/tables/ui_assets.create.sql
-- One-time upload tokens for the deploy upload route (file-upload spec section 7.4).
@bin/sql/log BEGIN db/tables/road_deploy_tokens.create.sql
@db/tables/road_deploy_tokens.create.sql
@bin/sql/log END db/tables/road_deploy_tokens.create.sql
@bin/sql/log BEGIN db/tables/jwt_scaffold_config.create.sql
@db/tables/jwt_scaffold_config.create.sql
@bin/sql/log END db/tables/jwt_scaffold_config.create.sql

prompt === deploy identity tables (spec patch 06) ===
@bin/sql/log BEGIN db/tables/error_log.create.sql
@db/tables/error_log.create.sql
@bin/sql/log END db/tables/error_log.create.sql
-- Read-token and audit log (spec-patch-01-concurrency section 6). Framework-generic: nothing in
-- road_audit_api names an application concept. It lived only in road-cal until 2026-08-19 --
-- see spec-patch-08 section 7.2.
@bin/sql/log BEGIN db/tables/road_api_log.create.sql
@db/tables/road_api_log.create.sql
@bin/sql/log END db/tables/road_api_log.create.sql
-- Decision record for governed actions (spec-patch-12, ledger D-05). Framework-generic.
@bin/sql/log BEGIN db/tables/road_decisions.create.sql
@db/tables/road_decisions.create.sql
@bin/sql/log END db/tables/road_decisions.create.sql
@bin/sql/log BEGIN db/tables/road_config.create.sql
@db/tables/road_config.create.sql
@bin/sql/log END db/tables/road_config.create.sql
@bin/sql/log BEGIN db/tables/road_principals.create.sql
@db/tables/road_principals.create.sql
@bin/sql/log END db/tables/road_principals.create.sql
@bin/sql/log BEGIN db/tables/jwt_scaffold_credentials.create.sql
@db/tables/jwt_scaffold_credentials.create.sql
@bin/sql/log END db/tables/jwt_scaffold_credentials.create.sql
@bin/sql/log BEGIN db/tables/jwt_scaffold_login_failures.create.sql
@db/tables/jwt_scaffold_login_failures.create.sql
@bin/sql/log END db/tables/jwt_scaffold_login_failures.create.sql
-- Passkeys and setup links (spec-patch-20).
@bin/sql/log BEGIN db/tables/passkey_credentials.create.sql
@db/tables/passkey_credentials.create.sql
@bin/sql/log END db/tables/passkey_credentials.create.sql
@bin/sql/log BEGIN db/tables/passkey_challenges.create.sql
@db/tables/passkey_challenges.create.sql
@bin/sql/log END db/tables/passkey_challenges.create.sql
@bin/sql/log BEGIN db/tables/signin_links.create.sql
@db/tables/signin_links.create.sql
@bin/sql/log END db/tables/signin_links.create.sql
@bin/sql/log BEGIN db/tables/email_queue.create.sql
@db/tables/email_queue.create.sql
@bin/sql/log END db/tables/email_queue.create.sql
@bin/sql/log BEGIN db/tables/road_roles.create.sql
@db/tables/road_roles.create.sql
@bin/sql/log END db/tables/road_roles.create.sql
@bin/sql/log BEGIN db/tables/road_permissions.create.sql
@db/tables/road_permissions.create.sql
@bin/sql/log END db/tables/road_permissions.create.sql
@bin/sql/log BEGIN db/tables/road_role_permissions.create.sql
@db/tables/road_role_permissions.create.sql
@bin/sql/log END db/tables/road_role_permissions.create.sql
@bin/sql/log BEGIN db/tables/road_principal_roles.create.sql
@db/tables/road_principal_roles.create.sql
@bin/sql/log END db/tables/road_principal_roles.create.sql
-- Agents and their API keys (spec-patch-15, ledger B-04). Framework-generic.
@bin/sql/log BEGIN db/tables/road_agents.create.sql
@db/tables/road_agents.create.sql
@bin/sql/log END db/tables/road_agents.create.sql
@bin/sql/log BEGIN db/tables/road_api_keys.create.sql
@db/tables/road_api_keys.create.sql
@bin/sql/log END db/tables/road_api_keys.create.sql
@bin/sql/log BEGIN db/tables/road_contract.create.sql
@db/tables/road_contract.create.sql
@bin/sql/log END db/tables/road_contract.create.sql
-- The deploy record (spec-patch-19 section 3). Written by deploy/create/98_deploy_record.sql.
@bin/sql/log BEGIN db/tables/road_deploys.create.sql
@db/tables/road_deploys.create.sql
@bin/sql/log END db/tables/road_deploys.create.sql
