-- The decision record for governed actions (spec-patch-12 section 4; GSC definition 0.1.0
-- section 6.7). One row per proposal that reached a decision, accepted or rejected.
--
-- Written only through road_decision_api: accepted rows in the caller's transaction, rejected rows
-- in an autonomous transaction so they survive the rollback of the rejected change.
--
-- No foreign key to road_principals, deliberately: a decision outlives the principal that made it.
-- principal_id is null for an action the contract declares public.
--
-- Never purged by the framework. The rows double as the idempotency store, so purging them also
-- ends replay for the keys they hold.
--
-- ORA-955-tolerant, matching this table's own drop.sql -- see road-atlas F-10.
begin
  execute immediate q'[
    create table road_decisions (
      decision_id      number generated always as identity primary key,
      decided_at       timestamp with time zone default systimestamp not null,
      principal_id     number,
      action_id        varchar2(200 char) not null,
      contract_version varchar2(40 char) not null,
      decision         varchar2(8 char) not null,
      disclosed        boolean default true not null,
      idempotency_key  varchar2(400 char),
      record_ids       json,
      result           json,
      rejections       json,
      constraint road_decisions_decision_ck
        check (decision in ('accepted', 'rejected')),
      constraint road_decisions_rejections_ck
        check (decision = 'accepted' or rejections is not null),
      constraint road_decisions_disclosed_ck
        check (decision = 'rejected' or disclosed)
    )
  ]';
exception
  when others then
    if sqlcode != -955 then
      raise;
    end if;
end;
/

comment on table road_decisions is
  'One decision on a proposal to a governed action, accepted or rejected (spec-patch-12 section 4; GSC definition 0.1.0 section 6.7). Written only through road_decision_api. The rows are also the idempotency store, so the framework never purges them. There is no foreign key to road_principals, so a decision outlives its principal.';
comment on column road_decisions.decision_id is
  'Generated identifier, returned to the caller as audit_id.';
comment on column road_decisions.decided_at is
  'When the decision was recorded.';
comment on column road_decisions.principal_id is
  'Principal who made the proposal, from road_ctx_pkg, never from a parameter. Null for an action the contract declares public.';
comment on column road_decisions.action_id is
  'Id of the contract action the proposal was for.';
comment on column road_decisions.contract_version is
  'Contract version the decision was made under.';
comment on column road_decisions.decision is
  'The true decision: accepted or rejected. A rejection reported to the caller as an acceptance is stored as rejected, with disclosed false.';
comment on column road_decisions.disclosed is
  'False for a non-disclosing rejection, which the caller was told was accepted (GSC definition 6.4.4). Always true for an accepted decision.';
comment on column road_decisions.idempotency_key is
  'The caller''s Idempotency-Key, or a key derived from the request. A repeat of the proposal with the same action, principal and key gets this decision''s outcome again. Null if no key was given.';
comment on column road_decisions.record_ids is
  'JSON array of the identifiers of the records the decision concerns, for example [42]. Null if the action gave none.';
comment on column road_decisions.result is
  'JSON result returned with an accepted outcome. For a non-disclosing rejection, the result the caller was shown. Null for a disclosed rejection, and for an acceptance with no result, which is reported as {}.';
comment on column road_decisions.rejections is
  'JSON array of the rejections, each with rule_id, message, retryable and optionally ids. Present for every rejected decision; null for an accepted one.';
