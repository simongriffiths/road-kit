create or replace package body demo_activity_api_test as

  c_issuer constant varchar2(64) := 'urn:road:test:demo_activity';

  l_pass number := 0;
  l_fail number := 0;

  procedure fail(p_message in varchar2) is
  begin
    raise_application_error(-20000, p_message);
  end fail;

  procedure assert_eq(p_label in varchar2, p_expected in varchar2, p_actual in varchar2) is
  begin
    if nvl(p_actual, '<null>') != nvl(p_expected, '<null>') then
      fail(p_label || ': expected [' || p_expected || '] got [' || p_actual || ']');
    end if;
  end assert_eq;

  function principal_of(p_subject in varchar2) return number is
    l_id number;
  begin
    select principal_id into l_id
      from road_principals where issuer = c_issuer and subject = p_subject;
    return l_id;
  end principal_of;

  procedure add_principal(p_subject in varchar2, p_name in varchar2, p_role in varchar2) is
    l_id number;
  begin
    insert into road_principals (issuer, subject, display_name, status)
    values (c_issuer, p_subject, p_name, 'ACTIVE')
    returning principal_id into l_id;
    insert into road_principal_roles (principal_id, role_name) values (l_id, p_role);
  end add_principal;

  procedure add_agent(p_subject in varchar2, p_name in varchar2, p_owner in varchar2) is
    l_id    number;
    l_owner number := principal_of(p_owner);
  begin
    add_principal(p_subject, p_name, 'todo_agent');
    l_id := principal_of(p_subject);
    insert into road_agents (principal_id, owner_principal_id, created_by) values (l_id, l_owner, l_owner);
  end add_agent;

  procedure teardown is
  begin
    delete from demo_todos
     where owner_principal_id in (select principal_id from road_principals where issuer = c_issuer);
    -- Refusals are recorded autonomously, so the runner's rollback leaves them behind.
    delete from road_decisions
     where principal_id in (select principal_id from road_principals where issuer = c_issuer);
    delete from road_api_keys
     where principal_id in (select principal_id from road_principals where issuer = c_issuer);
    delete from road_agents
     where principal_id in (select principal_id from road_principals where issuer = c_issuer);
    delete from road_principal_roles
     where principal_id in (select principal_id from road_principals where issuer = c_issuer);
    delete from road_principals where issuer = c_issuer;
    commit;
    road_ctx_pkg.end_request;
  end teardown;

  -- OWNER has two agents, one retired; OTHER has one; ADMIN administers the framework, and is a
  -- user as well, because road.system_admin alone does not reach the view.
  procedure setup is
    l_admin number;
  begin
    execute immediate 'alter session disable parallel dml';
    -- What a run that was cut short left behind.
    teardown;
    add_principal('OWNER', 'Olive Owner', 'user');
    add_principal('OTHER', 'Otto Other', 'user');
    add_principal('ADMIN', 'Ada Admin', 'road.system_admin');
    l_admin := principal_of('ADMIN');
    insert into road_principal_roles (principal_id, role_name) values (l_admin, 'user');
    add_agent('OWNER_AGENT', 'Helper', 'OWNER');
    add_agent('OWNER_RETIRED', 'Retired helper', 'OWNER');
    add_agent('OTHER_AGENT', 'Stranger', 'OTHER');
    update road_principals set status = 'RETIRED' where issuer = c_issuer and subject = 'OWNER_RETIRED';
    commit;
  end setup;

  procedure be(p_subject in varchar2) is
  begin
    if not road_ctx_pkg.begin_request(p_subject, c_issuer) then fail('could not establish ' || p_subject); end if;
  end be;

  -- A decision recorded directly, so that a test can arrange history without depending on the
  -- actions. It is rolled back with the test.
  function seed(
    p_subject    in varchar2,
    p_action     in varchar2,
    p_result     in varchar2 default null,
    p_rejections in varchar2 default null,
    p_disclosed  in boolean  default true,
    p_record_ids in varchar2 default null
  ) return number is
    l_id        number;
    l_principal number := principal_of(p_subject);
    l_decision  varchar2(20) := case when p_rejections is null then 'accepted' else 'rejected' end;
  begin
    insert into road_decisions (principal_id, action_id, contract_version, decision, disclosed,
                                idempotency_key, record_ids, result, rejections)
    values (l_principal, p_action, '0.0.0', l_decision, p_disclosed, 'secret-idempotency-' || sys_guid(),
            json(p_record_ids), json(p_result), json(p_rejections))
    returning decision_id into l_id;
    return l_id;
  end seed;

  function seed_todo(p_subject in varchar2, p_title in varchar2) return number is
    l_id    number;
    l_owner number := principal_of(p_subject);
  begin
    insert into demo_todos (owner_principal_id, title) values (l_owner, p_title) returning todo_id into l_id;
    return l_id;
  end seed_todo;

  function raises(p_code in number, p_args in varchar2 default null) return boolean is
  begin
    execute immediate 'declare c clob; begin c := demo_activity_api.list_activity(' || p_args || '); end;';
    return false;
  exception
    when others then
      return sqlcode = p_code;
  end raises;

  function item_count(p_view in clob) return number is
    l_count number;
  begin
    select count(*) into l_count
      from json_table(p_view, '$.items[*]' columns (decision_id number path '$.decision_id'));
    return l_count;
  end item_count;

  -- One value of the item with this decision id, as text; '<absent>' when the item is not there.
  function item(p_view in clob, p_id in number, p_field in varchar2) return varchar2 is
    l_value varchar2(4000);
  begin
    select case p_field when 'decision' then decision
                        when 'actor'    then actor
                        when 'kind'     then actor_kind
                        when 'subject'  then subject_kind
                        when 'name'     then subject_name
                        when 'rule'     then rule_id
                        when 'rejections' then rejections end
      into l_value
      from json_table(p_view, '$.items[*]'
             columns (decision_id  number         path '$.decision_id',
                      decision     varchar2(20)   path '$.decision',
                      actor        varchar2(200)  path '$.actor.name',
                      actor_kind   varchar2(20)   path '$.actor.kind',
                      subject_kind varchar2(20)   path '$.subject.kind',
                      subject_name varchar2(200)  path '$.subject.name',
                      rule_id      varchar2(100)  path '$.rejections[0].rule_id',
                      rejections   varchar2(4000) format json path '$.rejections'))
     where decision_id = p_id;
    return l_value;
  exception
    when no_data_found then
      return '<absent>';
  end item;

  ---------------------------------------------------------------------------

  procedure test_shape is
    l_id   number := seed('OWNER', 'todos.create', '{"todo_id":0}');
    l_view clob;
  begin
    be('OWNER');
    l_view := demo_activity_api.list_activity;
    assert_eq('contract_version', road_surface_api.contract_version, json_value(l_view, '$.contract_version'));
    assert_eq('scope', demo_activity_api.c_scope, json_value(l_view, '$.scope'));
    if json_value(l_view, '$.as_at') is null then fail('as_at'); end if;
    assert_eq('limit', '25', json_value(l_view, '$.limit'));
    assert_eq('hasMore', 'false', json_value(l_view, '$.hasMore'));
    if not json_exists(l_view, '$.next_before') then fail('next_before is present, and null'); end if;
    assert_eq('next_before', null, json_value(l_view, '$.next_before'));
    assert_eq('decision_id', to_char(l_id), json_value(l_view, '$.items[0].decision_id'));
    if not regexp_like(json_value(l_view, '$.items[0].decided_at'), '^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d\.\d{3}Z$') then
      fail('decided_at is an ISO 8601 time in UTC');
    end if;
    assert_eq('no rejections', '[]', item(l_view, l_id, 'rejections'));
    if not json_exists(l_view, '$.items[0].subject.name') then fail('a null name is present'); end if;
    if instr(l_view, 'secret-idempotency') > 0 then fail('an idempotency key must not be returned'); end if;
  end test_shape;

  procedure test_empty is
    l_view clob;
  begin
    be('OWNER');
    l_view := demo_activity_api.list_activity;
    assert_eq('items', '[]', json_query(l_view, '$.items'));
    assert_eq('hasMore', 'false', json_value(l_view, '$.hasMore'));
  end test_empty;

  procedure test_actors is
    l_view clob;
  begin
    be('OWNER');
    l_view := demo_activity_api.list_activity;
    assert_eq('the caller first', 'you', json_value(l_view, '$.actors[0].kind'));
    assert_eq('caller', 'Olive Owner', json_value(l_view, '$.actors[0].name'));
    assert_eq('agent', 'Helper', json_value(l_view, '$.actors[1].name'));
    assert_eq('agent kind', 'agent', json_value(l_view, '$.actors[1].kind'));
    assert_eq('agent id', to_char(principal_of('OWNER_AGENT')), json_value(l_view, '$.actors[1].principal_id'));
    assert_eq('a retired agent', 'Retired helper', json_value(l_view, '$.actors[2].name'));
    if json_exists(l_view, '$.actors[3]') then fail('nobody else'); end if;
  end test_actors;

  procedure test_whose_decisions is
    l_mine    number := seed('OWNER', 'todos.create', '{"todo_id":0}');
    l_agent   number := seed('OWNER_AGENT', 'todos.complete', '{"todo_id":0}');
    l_retired number := seed('OWNER_RETIRED', 'todos.complete', '{"todo_id":0}');
    l_other   number := seed('OTHER', 'todos.create', '{"todo_id":0}');
    l_theirs  number := seed('OTHER_AGENT', 'todos.create', '{"todo_id":0}');
    l_view    clob;
  begin
    be('OWNER');
    l_view := demo_activity_api.list_activity;
    assert_eq('three', '3', to_char(item_count(l_view)));
    assert_eq('mine', 'you', item(l_view, l_mine, 'kind'));
    assert_eq('my agent''s', 'Helper', item(l_view, l_agent, 'actor'));
    assert_eq('my retired agent''s', 'Retired helper', item(l_view, l_retired, 'actor'));
    assert_eq('newest first', to_char(l_retired), json_value(l_view, '$.items[0].decision_id'));
    -- An administrator sees their own activity only.
    be('ADMIN');
    l_view := demo_activity_api.list_activity;
    assert_eq('administrator', '0', to_char(item_count(l_view)));
    be('OTHER');
    l_view := demo_activity_api.list_activity;
    assert_eq('other, mine absent', '<absent>', item(l_view, l_mine, 'decision'));
    assert_eq('other, own', 'you', item(l_view, l_other, 'kind'));
    assert_eq('other, own agent', 'Stranger', item(l_view, l_theirs, 'actor'));
  end test_whose_decisions;

  procedure test_which_actions is
    l_todo    number := seed('OWNER', 'todos.create', '{"todo_id":0}');
    l_agent   number := seed('OWNER', 'agents.create', '{"agent_id":0}');
    l_key     number := seed('OWNER', 'api_keys.create', '{"key_id":0}');
    l_passkey number := seed('OWNER', 'passkeys.signin', '{}');
    l_view    clob;
  begin
    be('OWNER');
    l_view := demo_activity_api.list_activity;
    assert_eq('todo', 'todo', item(l_view, l_todo, 'subject'));
    assert_eq('agent', 'agent', item(l_view, l_agent, 'subject'));
    assert_eq('key', 'api_key', item(l_view, l_key, 'subject'));
    assert_eq('passkeys are left out', '<absent>', item(l_view, l_passkey, 'decision'));
  end test_which_actions;

  -- Through the real action: the agent's refusal is on its owner's page, with the rule and the title.
  procedure test_agent_refusal is
    l_ignore number := seed_todo('OWNER', 'Buy milk');
    l_out    json;
    l_id     number;
    l_view   clob;
  begin
    be('OWNER_AGENT');
    l_out := demo_todo_api.create_todo(json('{"title":"buy milk"}'), 'secret-idempotency-1');
    l_id := json_value(l_out, '$.audit_id' returning number);
    be('OWNER');
    l_view := demo_activity_api.list_activity;
    assert_eq('decision', 'rejected', item(l_view, l_id, 'decision'));
    assert_eq('actor', 'Helper', item(l_view, l_id, 'actor'));
    assert_eq('rule', 'TITLE_TAKEN', item(l_view, l_id, 'rule'));
    assert_eq('message', json_value(l_out, '$.rejections[0].message'), json_value(l_view, '$.items[0].rejections[0].message'));
    assert_eq('title', 'Buy milk', item(l_view, l_id, 'name'));
    if json_exists(l_view, '$.items[0].rejections[0].ids') then fail('only the rule and its message'); end if;
  end test_agent_refusal;

  -- A non-disclosing rejection looks accepted, names nothing its caller was not told about, and is
  -- not among the refusals.
  procedure test_undisclosed_looks_accepted is
    l_todo   number := seed_todo('OWNER', 'Named only in the record');
    l_hidden number := seed('OWNER', 'todos.create', null,
                            '[{"rule_id":"HIDDEN_RULE","message":"hidden","retryable":false,"ids":[' || l_todo || ']}]',
                            false, '[' || l_todo || ']');
    l_told   number := seed('OWNER', 'todos.create', '{"todo_id":' || l_todo || '}',
                            '[{"rule_id":"HIDDEN_RULE","message":"hidden","retryable":false}]', false);
    l_view   clob;
  begin
    be('OWNER');
    l_view := demo_activity_api.list_activity;
    assert_eq('looks accepted', 'accepted', item(l_view, l_hidden, 'decision'));
    assert_eq('no rejections', '[]', item(l_view, l_hidden, 'rejections'));
    assert_eq('no name the caller was not told', null, item(l_view, l_hidden, 'name'));
    assert_eq('a name the caller was told', 'Named only in the record', item(l_view, l_told, 'name'));
    if instr(l_view, 'HIDDEN_RULE') > 0 then fail('no trace of the rule'); end if;
    l_view := demo_activity_api.list_activity(p_decision => 'rejected');
    assert_eq('not among the refusals', '0', to_char(item_count(l_view)));
  end test_undisclosed_looks_accepted;

  procedure test_todo_names is
    l_mine    number := seed_todo('OWNER', 'First title');
    l_foreign number := seed_todo('OTHER', 'Someone else''s');
    l_own     number := seed('OWNER', 'todos.create', '{"todo_id":' || l_mine || '}');
    l_theirs  number := seed('OWNER', 'todos.complete', '{"todo_id":' || l_foreign || '}');
    l_purged  number := seed('OWNER', 'todos.complete', '{"todo_id":-1}');
    l_unknown number := seed('OWNER', 'todos.complete', null,
                             '[{"rule_id":"TODO_NOT_FOUND","message":"m","retryable":false}]');
    l_purge   number := seed('OWNER', 'todos.purge', '{"purged":3}');
    l_view    clob;
  begin
    update demo_todos set title = 'Current title' where todo_id = l_mine;
    be('OWNER');
    l_view := demo_activity_api.list_activity;
    assert_eq('the title as it is now', 'Current title', item(l_view, l_own, 'name'));
    assert_eq('another list', null, item(l_view, l_theirs, 'name'));
    assert_eq('purged', null, item(l_view, l_purged, 'name'));
    assert_eq('not found', null, item(l_view, l_unknown, 'name'));
    assert_eq('a purge names no todo', null, item(l_view, l_purge, 'name'));
    if instr(l_view, 'Someone else') > 0 then fail('another person''s title must not appear'); end if;
  end test_todo_names;

  procedure test_agent_and_key_names is
    l_agent       number := principal_of('OWNER_AGENT');
    l_stranger    number := principal_of('OTHER_AGENT');
    l_owner       number := principal_of('OWNER');
    l_key         number;
    l_strange_key number;
    l_made        number;
    l_key_made    number;
    l_foreign     number;
    l_foreign_key number;
    l_retired     number;
    l_view        clob;
  begin
    insert into road_api_keys (principal_id, name, key_prefix, key_hash, created_by)
    values (l_agent, 'Laptop', 'secretprefix', 'secrethash1', l_owner) returning key_id into l_key;
    insert into road_api_keys (principal_id, name, key_prefix, key_hash, created_by)
    values (l_stranger, 'Their server', 'secretprefix', 'secrethash2', l_owner) returning key_id into l_strange_key;
    l_made := seed('OWNER', 'agents.create', '{"agent_id":' || l_agent || '}');
    l_key_made := seed('OWNER', 'api_keys.create',
                       '{"key_id":' || l_key || ',"agent_id":' || l_agent || ',"name":"Laptop","key_prefix":"secretprefix"}');
    l_foreign := seed('OWNER', 'agents.retire', '{"agent_id":' || l_stranger || '}');
    l_foreign_key := seed('OWNER', 'api_keys.delete', '{"key_id":' || l_strange_key || '}');
    l_retired := seed('OWNER', 'api_keys.create', null,
                      '[{"rule_id":"AGENT_RETIRED","message":"m","retryable":false,"ids":[' || l_agent || ']}]');
    be('OWNER');
    l_view := demo_activity_api.list_activity;
    assert_eq('agent', 'Helper', item(l_view, l_made, 'name'));
    assert_eq('key', 'Laptop', item(l_view, l_key_made, 'name'));
    assert_eq('another person''s agent', null, item(l_view, l_foreign, 'name'));
    assert_eq('another person''s key', null, item(l_view, l_foreign_key, 'name'));
    assert_eq('a refused key has no name', null, item(l_view, l_retired, 'name'));
    if instr(l_view, 'secret') > 0 then fail('no prefix, hash or idempotency key'); end if;
  end test_agent_and_key_names;

  procedure test_filters is
    l_ok      number := seed('OWNER', 'todos.create', '{"todo_id":0}');
    l_refused number := seed('OWNER', 'todos.create', null, '[{"rule_id":"R1","message":"m","retryable":false}]');
    l_agents  number := seed('OWNER_AGENT', 'todos.create', null, '[{"rule_id":"R2","message":"m","retryable":false}]');
    l_view    clob;
  begin
    be('OWNER');
    l_view := demo_activity_api.list_activity(p_decision => 'rejected');
    assert_eq('refusals', '2', to_char(item_count(l_view)));
    assert_eq('accepted left out', '<absent>', item(l_view, l_ok, 'decision'));
    l_view := demo_activity_api.list_activity(p_principal_id => to_char(principal_of('OWNER_AGENT')));
    assert_eq('one actor', '1', to_char(item_count(l_view)));
    assert_eq('that actor', 'R2', item(l_view, l_agents, 'rule'));
    assert_eq('every actor is still listed', 'Olive Owner', json_value(l_view, '$.actors[0].name'));
    l_view := demo_activity_api.list_activity(p_decision => 'rejected', p_principal_id => to_char(principal_of('OWNER')));
    assert_eq('both filters', '1', to_char(item_count(l_view)));
    assert_eq('mine', 'R1', item(l_view, l_refused, 'rule'));
  end test_filters;

  function refusal_of(p_principal_id in varchar2) return varchar2 is
    l_view clob;
  begin
    l_view := demo_activity_api.list_activity(p_principal_id => p_principal_id);
    return 'served';
  exception
    when others then
      return sqlerrm;
  end refusal_of;

  procedure test_wrong_calls is
    l_foreign varchar2(4000);
  begin
    be('OWNER');
    if not raises(-20001, 'p_decision => ''accepted''') then fail('decision may only be rejected'); end if;
    if not raises(-20001, 'p_before => ''yesterday''') then fail('before must be a number'); end if;
    if not raises(-20001, 'p_principal_id => ''abc''') then fail('principal_id must be a number'); end if;
    l_foreign := refusal_of(to_char(principal_of('OTHER')));
    if l_foreign not like 'ORA-20001%' then fail('another person: ' || l_foreign); end if;
    assert_eq('another person''s agent', l_foreign, refusal_of(to_char(principal_of('OTHER_AGENT'))));
    assert_eq('one that does not exist', l_foreign, refusal_of('999999999999'));
  end test_wrong_calls;

  procedure test_paging is
    l_ids    sys.odcinumberlist := sys.odcinumberlist();
    l_view   clob;
    l_before varchar2(40);
    l_seen   number := 0;
    l_pages  number := 0;
  begin
    -- Five decisions, by two actors in turn.
    for i in 1 .. 5 loop
      l_ids.extend;
      l_ids(i) := seed(case mod(i, 2) when 0 then 'OWNER' else 'OWNER_AGENT' end, 'todos.create', '{"todo_id":0}');
    end loop;
    be('OWNER');
    loop
      l_view := demo_activity_api.list_activity(p_before => l_before, p_limit => 2);
      l_pages := l_pages + 1;
      for r in (select decision_id from json_table(l_view, '$.items[*]' columns (n for ordinality, decision_id number path '$.decision_id')) order by n) loop
        assert_eq('order', to_char(l_ids(5 - l_seen)), to_char(r.decision_id));
        l_seen := l_seen + 1;
      end loop;
      l_before := json_value(l_view, '$.next_before');
      assert_eq('hasMore says whether there is a next page', case when l_before is null then 'false' else 'true' end,
                json_value(l_view, '$.hasMore'));
      exit when l_before is null or l_pages > 5;
    end loop;
    assert_eq('all of them', '5', to_char(l_seen));
    assert_eq('in three pages', '3', to_char(l_pages));
    -- A page that ends on the last decision has no next page.
    l_view := demo_activity_api.list_activity(p_limit => 5);
    assert_eq('exact page', 'false', json_value(l_view, '$.hasMore'));
    assert_eq('limit at most 100', '100', json_value(demo_activity_api.list_activity(p_limit => 5000), '$.limit'));
    assert_eq('limit at least 1', '1', json_value(demo_activity_api.list_activity(p_limit => 0), '$.limit'));
  end test_paging;

  procedure test_permission is
    l_admin number := principal_of('ADMIN');
  begin
    delete from road_principal_roles where principal_id = l_admin and role_name = 'user';
    be('ADMIN');
    if not raises(-20403) then fail('road.system_admin alone may not read activity'); end if;
    be('OWNER_AGENT');
    if not raises(-20403) then fail('the agent role may not read activity'); end if;
    road_ctx_pkg.end_request;
    if not raises(-20403) then fail('no session, no activity'); end if;
  end test_permission;

  procedure run_all is
    procedure rollback_if_possible is
    begin
      rollback to savepoint sp_activity;
    exception
      when others then
        if sqlcode != -1086 then
          raise;
        end if;
    end rollback_if_possible;

    procedure exec(p_name in varchar2) is
    begin
      savepoint sp_activity;
      case p_name
        when 'shape'           then test_shape;
        when 'empty'           then test_empty;
        when 'actors'          then test_actors;
        when 'whose'           then test_whose_decisions;
        when 'which_actions'   then test_which_actions;
        when 'agent_refusal'   then test_agent_refusal;
        when 'undisclosed'     then test_undisclosed_looks_accepted;
        when 'todo_names'      then test_todo_names;
        when 'agent_key_names' then test_agent_and_key_names;
        when 'filters'         then test_filters;
        when 'wrong_calls'     then test_wrong_calls;
        when 'paging'          then test_paging;
        when 'permission'      then test_permission;
        else fail('unknown test ' || p_name);
      end case;
      dbms_output.put_line('PASS ' || p_name);
      l_pass := l_pass + 1;
      rollback_if_possible;
      road_ctx_pkg.end_request;
    exception
      when others then
        dbms_output.put_line('FAIL ' || p_name || ': ' || sqlerrm);
        l_fail := l_fail + 1;
        rollback_if_possible;
        road_ctx_pkg.end_request;
    end exec;
  begin
    l_pass := 0;
    l_fail := 0;
    setup;
    -- agent_refusal is last: its refusal survives the rollback, and the tests before it count rows.
    exec('empty');
    exec('shape');
    exec('actors');
    exec('whose');
    exec('which_actions');
    exec('undisclosed');
    exec('todo_names');
    exec('agent_key_names');
    exec('filters');
    exec('wrong_calls');
    exec('paging');
    exec('permission');
    exec('agent_refusal');
    teardown;
    dbms_output.put_line('demo_activity_api_test: ' || l_pass || ' passed, ' || l_fail || ' failed');
    if l_fail > 0 then
      raise_application_error(-20000, l_fail || ' demo_activity_api test(s) failed');
    end if;
  end run_all;

end demo_activity_api_test;
/
