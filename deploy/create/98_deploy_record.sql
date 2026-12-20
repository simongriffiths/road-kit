whenever oserror exit failure rollback
whenever sqlerror exit failure rollback

-- INTENT:
-- Purpose: Write the deploy record: one road_deploys row saying which commit built this schema
--   (spec-patch-19 section 3).
-- Approach: Run bin/deploy-stamp.sh with host, as bin/sql/connect.sql runs bin/sql/guard.sh. It
--   writes the git values as defines to tmp/deploy_stamp_<run id>.sql; run that file, remove it,
--   insert one row with the run id, the contract version and the session and proxy user, commit,
--   and print the row.
-- Reason: Nothing in a database recorded which release or commit built it. 00_full.sql runs this
--   last, after 99_verify.sql, so a row means the deploy reached the end and passed its checks.
-- Expected objects: None created. One row inserted into ROAD_DEPLOYS.
-- Risk: Low. One insert into a table no framework code reads. Fails, writing nothing, if the
--   stamp script fails or SQL_RUNNER_RUN_ID is not set (a deploy outside bin/run-sql.sh).
-- Prior history checked: New script (spec-patch-19); no earlier runs.
-- END INTENT

prompt === write the deploy record (spec patch 19) ===

set feedback off timing off
set define on verify off
-- stamp_ok stays N unless the stamp file runs to its last line. The file also defines run_id,
-- release_tag, git_describe, git_commit and git_dirty.
define stamp_ok = "N"
host cd "&_PWD"; rm -f "tmp/deploy_stamp_$SQL_RUNNER_RUN_ID.sql"; bin/deploy-stamp.sh
@tmp/deploy_stamp_$SQL_RUNNER_RUN_ID.sql
host cd "&_PWD"; rm -f "tmp/deploy_stamp_$SQL_RUNNER_RUN_ID.sql"

variable deploy_id number
declare
  l_contract_version road_deploys.contract_version%type;
begin
  if '&stamp_ok' != 'Y' then
    raise_application_error(-20000,
      'Deploy stamp missing: bin/deploy-stamp.sh did not write tmp/deploy_stamp_<run id>.sql. See its [ERROR] above.');
  end if;

  -- Null if no contract is loaded (spec-patch-19 section 3.1).
  select max(c.contract_version)
    into l_contract_version
    from road_contract c;

  insert into road_deploys (
    run_id, script, release_tag, git_describe, git_commit, git_dirty,
    contract_version, session_user, proxy_user
  ) values (
    '&run_id',
    'deploy/create/00_full.sql',
    '&release_tag',
    '&git_describe',
    '&git_commit',
    '&git_dirty',
    l_contract_version,
    sys_context('userenv', 'session_user'),
    sys_context('userenv', 'proxy_user')
  )
  returning deploy_id into :deploy_id;
  commit;
end;
/

set feedback on
column deployed_at format a40
select deploy_id, deployed_at, run_id, script, release_tag, git_describe, git_commit, git_dirty,
       contract_version, session_user, proxy_user
  from road_deploys
 where deploy_id = :deploy_id;

set define off verify on feedback on timing on
