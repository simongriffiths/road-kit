whenever oserror exit failure rollback
whenever sqlerror exit failure rollback

prompt === drop scheduler jobs ===
@bin/sql/log BEGIN db/jobs/road_send_email.drop.sql
@db/jobs/road_send_email.drop.sql
@bin/sql/log END db/jobs/road_send_email.drop.sql
