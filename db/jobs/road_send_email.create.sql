-- The scheduler job that sends queued emails every 15 seconds (spec-patch-20 part 2). Made again on each
-- deploy, so a change here takes effect.
-- Its run log keeps failed runs only: a row for each run would be 5,760 a day. The job's own
-- logging_level is not enough for that, because its class's level applies too, and every class made for
-- users on Autonomous Database logs all runs (seen 25 December 2026). DBMS_JOB$, which Oracle makes for
-- DBMS_JOB and PUBLIC can use, logs none, so the job's own level decides.
-- Without CREATE JOB (admin/grant-email-privileges.sql) the deploy carries on, and email stays off.
begin
  begin
    dbms_scheduler.drop_job('ROAD_SEND_EMAIL', force => true);
  exception
    when others then
      if sqlcode != -27475 then
        raise;
      end if;
  end;
  dbms_scheduler.create_job(
    job_name        => 'ROAD_SEND_EMAIL',
    job_type        => 'PLSQL_BLOCK',
    job_action      => 'begin email_api.send_queue; end;',
    repeat_interval => 'FREQ=SECONDLY;INTERVAL=15',
    job_class       => 'DBMS_JOB$',
    enabled         => false,
    auto_drop       => false,
    comments        => 'Sends the emails in EMAIL_QUEUE (spec-patch-20).');
  dbms_scheduler.set_attribute('ROAD_SEND_EMAIL', 'logging_level', dbms_scheduler.logging_failed_runs);
  dbms_scheduler.enable('ROAD_SEND_EMAIL');
exception
  when others then
    if sqlcode != -27486 then
      raise;
    end if;
    dbms_output.put_line('[INFO] No CREATE JOB privilege: ROAD_SEND_EMAIL was not made, so this app sends no email');
end;
/
