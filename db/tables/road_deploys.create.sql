-- road_deploys: the deploy record (spec-patch-19 section 3). One row per full deploy that reached
-- the end of deploy/create/00_full.sql and passed 99_verify.sql. Written only by
-- deploy/create/98_deploy_record.sql, from the git values bin/deploy-stamp.sh reads. No framework
-- code updates or deletes a row. Not application data.
--
-- Only a full deploy writes a row, so a dev database can run newer code than its last row says
-- (spec-patch-19 section 3.3). Dropping the schema drops the history with it.
--
-- ORA-955-tolerant, matching its drop script (road-atlas F-10).
begin
  execute immediate q'[
    create table road_deploys (
      deploy_id        number generated always as identity primary key,
      deployed_at      timestamp with time zone default systimestamp not null,
      run_id           varchar2(200 char) not null,
      script           varchar2(400 char) not null,
      release_tag      varchar2(200 char),
      git_describe     varchar2(400 char) not null,
      git_commit       varchar2(64 char) not null,
      git_dirty        varchar2(1 char) not null,
      contract_version varchar2(40 char),
      session_user     varchar2(128 char) not null,
      proxy_user       varchar2(128 char),
      constraint road_deploys_git_dirty_ck check (git_dirty in ('Y', 'N'))
    )
  ]';
exception
  when others then
    if sqlcode != -955 then
      raise;
    end if;
end;
/

comment on table road_deploys is
  'The deploy record (spec-patch-19 section 3). One row per full deploy that ran deploy/create/00_full.sql to the end and passed its checks, written by deploy/create/98_deploy_record.sql. Records which commit built the schema. Never updated or deleted by the framework.';
comment on column road_deploys.deploy_id is
  'Identity key, in the order the rows were written.';
comment on column road_deploys.deployed_at is
  'When the row was written, at the end of the deploy.';
comment on column road_deploys.run_id is
  'The sql-runner run id (SQL_RUNNER_RUN_ID) of the deploy. Links the row to the run log under logs/ and to the run history on the machine that ran it.';
comment on column road_deploys.script is
  'The deploy script that wrote the row, for example deploy/create/00_full.sql.';
comment on column road_deploys.release_tag is
  'The git tag on the deployed commit when the commit is exactly a release tag, for example v0.4.0. Null when the commit is not tagged.';
comment on column road_deploys.git_describe is
  'Output of git describe --tags --always --dirty at the deploy, for example v0.4.0-17-g2efea31-dirty. Falls back to the short hash when there is no tag.';
comment on column road_deploys.git_commit is
  'Full hash of the git commit checked out (HEAD) when the deploy ran.';
comment on column road_deploys.git_dirty is
  'Y if the working tree had uncommitted changes, so the code deployed may differ from git_commit; N if the tree was clean.';
comment on column road_deploys.contract_version is
  'envelope.contract_version in contract/<APP_NAME>.gsc.json at the commit deployed; the separate 96_contract.sql step loads that file into road_contract. Null if the application has no contract file.';
comment on column road_deploys.session_user is
  'Database user the deploy ran as: sys_context(''userenv'', ''session_user'').';
comment on column road_deploys.proxy_user is
  'Proxy user that connected on behalf of session_user: sys_context(''userenv'', ''proxy_user''). Null if the connection was not a proxy connection.';
