whenever oserror exit failure rollback
whenever sqlerror exit failure rollback

prompt === deploy triggers ===
@bin/sql/log BEGIN db/triggers/road_principals_updated_at.create.sql
@db/triggers/road_principals_updated_at.create.sql
@bin/sql/log END db/triggers/road_principals_updated_at.create.sql
@bin/sql/log BEGIN db/triggers/jwt_scaffold_credentials_updated_at.create.sql
@db/triggers/jwt_scaffold_credentials_updated_at.create.sql
@bin/sql/log END db/triggers/jwt_scaffold_credentials_updated_at.create.sql
@bin/sql/log BEGIN db/triggers/road_config_updated_at.create.sql
@db/triggers/road_config_updated_at.create.sql
@bin/sql/log END db/triggers/road_config_updated_at.create.sql
