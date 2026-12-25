whenever oserror exit failure rollback
whenever sqlerror exit failure rollback

-- INTENT:
-- Purpose: Create the scheduler jobs.
-- Approach: Drop and create each one. Run after the packages the jobs call.
-- Reason: spec-patch-20 part 2 -- emails are queued by a request and sent outside it.
-- Expected objects: scheduler job ROAD_SEND_EMAIL, if the schema has CREATE JOB.
-- Risk: Low. A run in progress is stopped; its email is tried again.
-- Prior history checked: road-blogger db/scheduler/scheduler_jobs.sql.
-- END INTENT

prompt === deploy scheduler jobs ===
set serveroutput on size unlimited
@bin/sql/log BEGIN db/jobs/road_send_email.create.sql
@db/jobs/road_send_email.create.sql
@bin/sql/log END db/jobs/road_send_email.create.sql
set serveroutput off
