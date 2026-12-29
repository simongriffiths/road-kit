-- ORA-955-tolerant, matching this table's own drop.sql.
begin
  execute immediate q'[
    create table error_log (
      id            number generated always as identity primary key,
      error_time    timestamp default systimestamp not null,
      sqlcode       number,
      sqlerrm       varchar2(4000 char),
      backtrace     clob,
      context       varchar2(500 char),
      session_user  varchar2(128 char) default sys_context('userenv', 'session_user')
    )
  ]';
exception
  when others then
    if sqlcode != -955 then
      raise;
    end if;
end;
/

comment on table error_log is
  'One unexpected error, logged by error_api.handle_unknown before it answers the client with a generic 500 (error-handling-contract-v1 section 5). An audit row that road_audit_api.log_admin_action could not write is logged here too, with no 500. Known 4xx errors and business rejections are not logged here. Rows are written in an autonomous transaction, so they survive the rollback of the failed request.';
comment on column error_log.id is
  'Generated identifier of the log entry.';
comment on column error_log.error_time is
  'When the error was logged. No time zone is stored; the value is the database server''s local time.';
comment on column error_log.sqlcode is
  'Oracle error number of the exception, as a negative number, for example -1422. A code from -20000 to -20999 that error_api does not map is logged here too.';
comment on column error_log.sqlerrm is
  'Oracle error message of the exception, as SQLERRM gave it. Never sent to the client.';
comment on column error_log.backtrace is
  'Where the exception was raised: the output of dbms_utility.format_error_backtrace, read where the handler caught it.';
comment on column error_log.context is
  'Where the error was caught, as given by the caller, usually a package and subprogram name such as jwt_scaffold_auth_api.authenticate_json. Null if the caller gave none.';
comment on column error_log.session_user is
  'Database user of the session that wrote the row, from sys_context(''userenv'', ''session_user''). For a request through ORDS this is the schema the handler runs as, so it does not identify the caller.';
