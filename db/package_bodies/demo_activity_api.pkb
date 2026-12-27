create or replace package body demo_activity_api as

  c_default_limit constant number := 25;
  c_max_limit     constant number := 100;

  -- An id sent as text, or null when it is not a whole number.
  function to_id(p_text in varchar2) return number is
  begin
    return case when regexp_like(p_text, '^[0-9]{1,18}$') then to_number(p_text) end;
  end to_id;

  function list_activity(
    p_decision     in varchar2 default null,
    p_principal_id in varchar2 default null,
    p_before       in varchar2 default null,
    p_limit        in number   default null
  ) return clob is
    l_me       number := road_ctx_pkg.principal_id;
    l_list     number := demo_todo_api.list_owner;
    l_limit    number := trunc(least(greatest(nvl(p_limit, c_default_limit), 1), c_max_limit));
    l_before   number := to_id(p_before);
    l_wanted   number := to_id(p_principal_id);
    -- Numbers, not booleans, for use in SQL.
    l_refusals number := case when p_decision is not null then 1 else 0 end;
    l_manager  number := case when road_ctx_pkg.has_permission('road.api_key.manage') then 1 else 0 end;
    l_who      sys.odcinumberlist;
    l_known    number;
    l_actors   json;
    l_items    json;
    l_fetched  number;
    l_last     number;
  begin
    road_ctx_pkg.require_permission('activity.read');

    if p_decision != 'rejected' then
      road_surface_api.bad_request('decision may only be rejected');
    end if;
    if p_before is not null and l_before is null then
      road_surface_api.bad_request('before must be a decision id');
    end if;

    -- The caller, and every agent they own. Everything below is limited to these principals.
    select principal_id bulk collect into l_who
      from (select l_me as principal_id from dual
            union
            select principal_id from road_agents where owner_principal_id = l_me);

    select json_arrayagg(
             json_object('principal_id' value p.principal_id,
                         'kind'         value case when p.principal_id = l_me then 'you' else 'agent' end,
                         'name'         value nvl(p.display_name, p.subject)
                         returning json)
             order by case when p.principal_id = l_me then 0 else 1 end, lower(p.display_name), p.principal_id
             returning json)
      into l_actors
      from table(l_who) w
      join road_principals p on p.principal_id = w.column_value;

    if p_principal_id is not null then
      select count(*) into l_known from table(l_who) where column_value = l_wanted;
      if l_known = 0 then
        road_surface_api.bad_request('principal_id must be yours or that of an agent you own');
      end if;
      l_who := sys.odcinumberlist(l_wanted);
    end if;

    -- The newest limit+1 decisions of each actor, through road_decisions_principal_ix, then the
    -- newest limit+1 of those. The extra one says whether there is another page.
    --
    -- told_rejections is null for a decision the caller was told was accepted, which includes a
    -- non-disclosing rejection. Everything after it works from told_rejections alone, so that such a
    -- rejection cannot be told apart. The record's id comes from the same place as the caller's
    -- answer: the result, or the rejection's ids. record_ids is not used, because for a
    -- non-disclosing rejection it can name a record that the caller was not told about.
    --
    -- A refused api_keys action gives the agent's id in ids, so it has no key name.
    select nvl(json_arrayagg(
             case when n.rn <= l_limit then
               json_object(
                 'decision_id' value n.decision_id,
                 'decided_at'  value to_char(sys_extract_utc(n.decided_at), 'YYYY-MM-DD"T"HH24:MI:SS.FF3"Z"'),
                 'actor'       value json_object(
                   'principal_id' value n.principal_id,
                   'kind'         value case when n.principal_id = l_me then 'you' else 'agent' end,
                   'name'         value (select nvl(p.display_name, p.subject)
                                           from road_principals p where p.principal_id = n.principal_id)
                   returning json),
                 'action_id'   value n.action_id,
                 'decision'    value case when n.told_rejections is null then 'accepted' else 'rejected' end,
                 'subject'     value json_object(
                   'kind' value n.kind,
                   'name' value case n.kind
                     when 'todo' then
                       (select t.title
                          from demo_todos t
                         where t.todo_id = nvl(json_value(n.told_result, '$.todo_id' returning number), n.rejected_id)
                           and t.owner_principal_id = l_list)
                     when 'agent' then
                       (select p.display_name
                          from road_agents a
                          join road_principals p on p.principal_id = a.principal_id
                         where a.principal_id = nvl(json_value(n.told_result, '$.agent_id' returning number), n.rejected_id)
                           and (a.owner_principal_id = l_me or l_manager = 1))
                     else
                       (select k.name
                          from road_api_keys k
                          join road_agents a on a.principal_id = k.principal_id
                         where k.key_id = json_value(n.told_result, '$.key_id' returning number)
                           and (a.owner_principal_id = l_me or l_manager = 1))
                     end
                   returning json),
                 'rejections'  value nvl(
                   (select json_arrayagg(
                             json_object('rule_id' value r.rule_id, 'message' value r.message returning json)
                             order by r.position returning json)
                      from json_table(n.told_rejections, '$[*]'
                             columns (position for ordinality,
                                      rule_id  varchar2(200 char)  path '$.rule_id',
                                      message  varchar2(4000 char) path '$.message')) r),
                   json('[]'))
                 returning json)
             end
             order by n.rn returning json), json('[]')),
           count(*),
           min(case when n.rn <= l_limit then n.decision_id end)
      into l_items, l_fetched, l_last
      from (
        select d.*, row_number() over (order by d.decision_id desc) as rn
          from table(l_who) w
         cross apply (
           select r.decision_id, r.decided_at, r.principal_id, r.action_id,
                  case when r.action_id like 'todos.%' then 'todo'
                       when r.action_id like 'agents.%' then 'agent'
                       else 'api_key' end as kind,
                  case when r.decision = 'accepted' or not r.disclosed then r.result end as told_result,
                  case when r.decision = 'rejected' and r.disclosed then r.rejections end as told_rejections,
                  case when r.decision = 'rejected' and r.disclosed
                       then json_value(r.rejections, '$[0].ids[0]' returning number) end as rejected_id
             from road_decisions r
            where r.principal_id = w.column_value
              and (l_before is null or r.decision_id < l_before)
              and (l_refusals = 0 or (r.decision = 'rejected' and r.disclosed))
              and (r.action_id like 'todos.%' or r.action_id like 'agents.%'
                   or r.action_id like 'api\_keys.%' escape '\')
            order by r.decision_id desc
            fetch first l_limit + 1 rows only) d
      ) n
     where n.rn <= l_limit + 1;

    return road_surface_api.envelope(
      json_object('items'       value l_items,
                  'hasMore'     value case when l_fetched > l_limit then 'true' else 'false' end format json,
                  'limit'       value l_limit,
                  'next_before' value case when l_fetched > l_limit then l_last end,
                  'actors'      value l_actors
                  returning json),
      c_scope);
  end list_activity;

end demo_activity_api;
/
