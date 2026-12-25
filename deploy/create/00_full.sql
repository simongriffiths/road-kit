whenever oserror exit failure rollback
whenever sqlerror exit failure rollback

-- INTENT:
-- Purpose: Deploy the full ROAD framework scaffold into an application schema.
-- Approach: Run the ordered create/ chain (types, tables, indexes, synonyms, views,
--   package specs/bodies, type bodies, standalone seed, ORDS modules, seed data), verify, then
--   write the deploy record.
-- Reason: Single entry point for a complete schema build; individual numbered scripts
--   exist for targeted redeploys during development.
-- Expected objects:
--   UI_ASSETS, ROAD_DEPLOY_TOKENS, JWT_SCAFFOLD_CONFIG, ROAD_DEPLOYS
--   UI_ASSETS_API, ROAD_DEPLOY_API, HEALTH_API, JWT_SCAFFOLD_AUTH_API, SESSION_API
--   ORDS modules: health, auth, session, ui, deploy
--   One ROAD_DEPLOYS row, written last by 98_deploy_record.sql (spec-patch-19 section 3)
-- Risk: Low on an empty schema; Medium on a populated one (object replacement).
-- Prior history checked: Search db-history for prior 00_full runs in this environment.
-- END INTENT

prompt === full deploy ===
@bin/sql/log BEGIN deploy/create/05_types.sql
@deploy/create/05_types.sql
@bin/sql/log END deploy/create/05_types.sql
@bin/sql/log BEGIN deploy/create/10_tables.sql
@deploy/create/10_tables.sql
@bin/sql/log END deploy/create/10_tables.sql
@bin/sql/log BEGIN deploy/create/15_triggers.sql
@deploy/create/15_triggers.sql
@bin/sql/log END deploy/create/15_triggers.sql
@bin/sql/log BEGIN deploy/create/20_indexes.sql
@deploy/create/20_indexes.sql
@bin/sql/log END deploy/create/20_indexes.sql
@bin/sql/log BEGIN deploy/create/30_synonyms.sql
@deploy/create/30_synonyms.sql
@bin/sql/log END deploy/create/30_synonyms.sql
@bin/sql/log BEGIN deploy/create/40_views.sql
@deploy/create/40_views.sql
@bin/sql/log END deploy/create/40_views.sql
@bin/sql/log BEGIN deploy/create/60_package_specs.sql
@deploy/create/60_package_specs.sql
@bin/sql/log END deploy/create/60_package_specs.sql
@bin/sql/log BEGIN deploy/create/65_contexts.sql
@deploy/create/65_contexts.sql
@bin/sql/log END deploy/create/65_contexts.sql
@bin/sql/log BEGIN deploy/create/70_package_bodies.sql
@deploy/create/70_package_bodies.sql
@bin/sql/log END deploy/create/70_package_bodies.sql
@bin/sql/log BEGIN deploy/create/75_type_bodies.sql
@deploy/create/75_type_bodies.sql
@bin/sql/log END deploy/create/75_type_bodies.sql
@bin/sql/log BEGIN deploy/create/80_standalone.generated.sql
@deploy/create/80_standalone.generated.sql
@bin/sql/log END deploy/create/80_standalone.generated.sql
@bin/sql/log BEGIN deploy/create/85_jobs.sql
@deploy/create/85_jobs.sql
@bin/sql/log END deploy/create/85_jobs.sql
@bin/sql/log BEGIN deploy/create/90_rest.sql
@deploy/create/90_rest.sql
@bin/sql/log END deploy/create/90_rest.sql
@bin/sql/log BEGIN deploy/create/95_data.sql
@deploy/create/95_data.sql
@bin/sql/log END deploy/create/95_data.sql
@bin/sql/log BEGIN deploy/create/96_assertions.sql
@deploy/create/96_assertions.sql
@bin/sql/log END deploy/create/96_assertions.sql
@bin/sql/log BEGIN deploy/create/99_verify.sql
@deploy/create/99_verify.sql
@bin/sql/log END deploy/create/99_verify.sql
@bin/sql/log BEGIN deploy/create/98_deploy_record.sql
@deploy/create/98_deploy_record.sql
@bin/sql/log END deploy/create/98_deploy_record.sql
