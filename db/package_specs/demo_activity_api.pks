create or replace package demo_activity_api as

  -- The activity view of the demo application: what a person and their agents proposed, and what
  -- the database decided. It reads road_decisions, the record that every governed action already
  -- writes, and stores nothing of its own.
  --
  -- It belongs to the application, not to the framework, because it names todos. An application with
  -- its own records replaces the subject lookups in the body.
  --
  -- What it shows:
  --   * Decisions made by the caller, or by an agent that the caller owns, retired agents included.
  --     No permission widens this: an administrator sees only their own activity here.
  --   * Only the todos, agents and api_keys actions. Sign-in and passkey decisions are left out.
  --   * Each decision as its caller was told it. A non-disclosing rejection (road_decisions.disclosed
  --     is false) appears as accepted, and the filter for refusals leaves it out.
  --   * The current name of the record, and only while the caller may see that record.
  -- It never returns an idempotency key, a result, or any part of an API key.

  -- What the view says about withheld data (definition 7.4).
  c_scope constant varchar2(200) :=
    'Results are limited to decisions about todos, agents and API keys that you or the agents you own proposed.';

  -- activity.list: GET /activity/   requires activity.read
  -- Newest first, by decision id. p_decision: 'rejected' for refusals only. p_principal_id: one of
  -- the caller's actors. p_before: the next_before of the previous page. p_limit: 25 unless given,
  -- between 1 and 100. The ids are text, so that one which is not a number is refused (400), and is
  -- not taken as absent. A principal that is not one of the caller's actors gets the same 400 whether
  -- it exists or not.
  function list_activity(
    p_decision     in varchar2 default null,
    p_principal_id in varchar2 default null,
    p_before       in varchar2 default null,
    p_limit        in number   default null
  ) return clob;

end demo_activity_api;
/
