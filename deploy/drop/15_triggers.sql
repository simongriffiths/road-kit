whenever oserror exit failure rollback
whenever sqlerror exit failure rollback

prompt === drop triggers ===
@bin/sql/log BEGIN db/triggers/road_principals_updated_at.drop.sql
@db/triggers/road_principals_updated_at.drop.sql
@bin/sql/log END db/triggers/road_principals_updated_at.drop.sql
@bin/sql/log BEGIN db/triggers/jwt_scaffold_credentials_updated_at.drop.sql
@db/triggers/jwt_scaffold_credentials_updated_at.drop.sql
@bin/sql/log END db/triggers/jwt_scaffold_credentials_updated_at.drop.sql
@bin/sql/log BEGIN db/triggers/road_config_updated_at.drop.sql
@db/triggers/road_config_updated_at.drop.sql
@bin/sql/log END db/triggers/road_config_updated_at.drop.sql
