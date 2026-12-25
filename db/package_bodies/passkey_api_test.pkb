create or replace package body passkey_api_test as

  c_domain constant varchar2(40) := 'passkey.test';
  c_origin constant varchar2(40) := 'https://passkey.test';
  g_pass   number := 0;
  g_fail   number := 0;
  g_seq    number := 0;
  g_issuer varchar2(512 char);
  -- Refusals are recorded autonomously, so they outlive the rollback. The suite deletes its own.
  g_refusals sys.odcinumberlist := sys.odcinumberlist();

  procedure assert_eq(p_label in varchar2, p_expected in varchar2, p_actual in varchar2) is
  begin
    if nvl(p_actual, '<null>') != nvl(p_expected, '<null>') then
      raise_application_error(-20000, p_label || ': expected [' || p_expected || '] got [' || p_actual || ']');
    end if;
  end assert_eq;

  function raises(p_code in number, p_block in varchar2) return boolean is
  begin
    execute immediate 'declare x json; c clob; begin ' || p_block || ' end;';
    return false;
  exception
    when others then
      return sqlcode = p_code;
  end raises;

  procedure assert_raises(p_label in varchar2, p_code in number, p_block in varchar2) is
  begin
    if not raises(p_code, p_block) then
      raise_application_error(-20000, p_label || ': expected ' || p_code);
    end if;
  end assert_raises;

  function b64url(p_bytes in raw) return varchar2 is
  begin
    return rtrim(translate(utl_raw.cast_to_varchar2(utl_encode.base64_encode(p_bytes)),
                           '+/' || chr(13) || chr(10), '-_'), '=');
  end b64url;

  function sha256(p_text in varchar2) return raw is
  begin
    return dbms_crypto.hash(utl_i18n.string_to_raw(p_text, 'AL32UTF8'), dbms_crypto.hash_sh256);
  end sha256;

  function new_text(p_prefix in varchar2) return varchar2 is
  begin
    g_seq := g_seq + 1;
    return p_prefix || to_char(systimestamp, 'FF6') || g_seq;
  end new_text;

  function principal_of(p_subject in varchar2) return number is
    l_id number;
  begin
    select principal_id into l_id from road_principals where issuer = g_issuer and subject = p_subject;
    return l_id;
  end principal_of;

  procedure set_config(p_key in varchar2, p_value in varchar2) is
  begin
    update road_config set config_value = p_value where config_key = p_key;
    if sql%rowcount = 0 then
      insert into road_config (config_key, config_value, description) values (p_key, p_value, 'test');
    end if;
  end set_config;

  -- Makes every recorded public refusal older, until the rollback.
  procedure age_refusals(p_by in interval day to second) is
  begin
    update road_decisions set decided_at = decided_at - p_by
     where principal_id is null and action_id in ('passkeys.signin', 'passkeys.setup', 'passkeys.limit');
  end age_refusals;

  -- ONE and TWO may manage their passkeys. PLAIN has no permission. AGENT belongs to ONE.
  procedure fixtures is
    l_owner number;
    l_agent number;
  begin
    select issuer into g_issuer from user_ords_jwt_profile;
    set_config('passkey.domain', c_domain);
    set_config('passkey.origins', 'https://other.test, ' || c_origin);
    -- Refusals that really happened, and those of the test before, must not count towards the limits.
    -- Only this session sees the change, and it is rolled back.
    age_refusals(interval '2' day);
    for s in (select column_value subject from table(sys.odcivarchar2list('ZZ_PK_ONE', 'ZZ_PK_TWO', 'ZZ_PK_PLAIN', 'ZZ_PK_AGENT'))) loop
      insert into road_principals (issuer, subject, display_name, status)
      values (g_issuer, s.subject, 'Passkey test ' || s.subject, 'ACTIVE');
    end loop;
    insert into road_roles (role_name, display_name, is_reserved) values ('test.passkeys', 'Passkey test people', 'N');
    insert into road_role_permissions (role_name, permission_name) values ('test.passkeys', 'road.passkey.self_serve');
    insert into road_principal_roles (principal_id, role_name)
    select principal_id, 'test.passkeys' from road_principals
     where issuer = g_issuer and subject in ('ZZ_PK_ONE', 'ZZ_PK_TWO');
    l_owner := principal_of('ZZ_PK_ONE');
    l_agent := principal_of('ZZ_PK_AGENT');
    insert into road_agents (principal_id, owner_principal_id, created_by) values (l_agent, l_owner, l_owner);
  end fixtures;

  procedure be(p_subject in varchar2) is
  begin
    road_ctx_pkg.end_request;
    if not road_ctx_pkg.begin_request(p_subject, g_issuer) then
      raise_application_error(-20000, 'could not begin a request as ' || p_subject);
    end if;
  end be;

  -- What a browser sends after creating a passkey. Each argument spoils one part of it.
  function response(
    p_challenge in varchar2,
    p_type      in varchar2 default 'webauthn.create',
    p_origin    in varchar2 default c_origin,
    p_cross     in varchar2 default 'false',
    p_domain    in varchar2 default c_domain,
    p_flags     in varchar2 default '45',
    p_algorithm in number   default -7,
    p_key_start in varchar2 default '3059301306072A8648CE3D020106082A8648CE3D03010703420004',
    p_id        in varchar2 default null,
    p_link      in varchar2 default null
  ) return clob is
    l_out json_object_t := json_object_t();
  begin
    l_out.put('credential_id', nvl(p_id, b64url(dbms_crypto.randombytes(16))));
    l_out.put('client_data_json', b64url(utl_i18n.string_to_raw(
      '{"type":"' || p_type || '","challenge":"' || p_challenge || '","origin":"' || p_origin
      || '","crossOrigin":' || p_cross || '}', 'AL32UTF8')));
    l_out.put('authenticator_data', b64url(utl_raw.concat(sha256(p_domain), hextoraw(p_flags), hextoraw('00000000'))));
    l_out.put('public_key', b64url(utl_raw.concat(hextoraw(p_key_start), dbms_crypto.randombytes(64))));
    l_out.put('public_key_algorithm', p_algorithm);
    l_out.put('signature', b64url(dbms_crypto.randombytes(70)));
    if p_link is not null then
      l_out.put('link', p_link);
    end if;
    return l_out.to_clob;
  end response;

  function challenge_in(p_view in clob) return varchar2 is
  begin
    return json_value(p_view, '$.challenge');
  end challenge_in;

  function signin_challenge return varchar2 is
    l_status number;
    l_body   clob;
  begin
    passkey_api.signin_challenge(l_status, l_body);
    assert_eq('challenge status', '200', l_status);
    return challenge_in(l_body);
  end signin_challenge;

  -- The recorded reason for the refusal just made.
  function last_reason(p_action in varchar2) return varchar2 is
    l_id     number;
    l_reason varchar2(200);
  begin
    select decision_id, json_value(rejections, '$[0].rule_id') into l_id, l_reason
      from road_decisions
     where action_id = p_action and principal_id is null
     order by decision_id desc fetch first 1 row only;
    g_refusals.extend;
    g_refusals(g_refusals.count) := l_id;
    return l_reason;
  end last_reason;

  procedure refused_signin(p_reason in varchar2, p_body in clob) is
    l_who number := passkey_api.sign_in(p_body);
  begin
    assert_eq('signed in for ' || p_reason, null, l_who);
    assert_eq('reason', p_reason, last_reason('passkeys.signin'));
  end refused_signin;

  procedure refused_link(p_reason in varchar2, p_body in clob) is
    l_who number := passkey_api.use_link(p_body);
  begin
    assert_eq('link used for ' || p_reason, null, l_who);
    assert_eq('reason', p_reason, last_reason('passkeys.setup'));
  end refused_link;

  function make_link(p_subject in varchar2) return varchar2 is
    l_link varchar2(43) := b64url(dbms_crypto.randombytes(32));
  begin
    passkey_api.create_link(p_subject, sha256(l_link), c_origin);
    return l_link;
  end make_link;

  function link_challenge(p_link in varchar2) return varchar2 is
    l_status number;
    l_body   clob;
  begin
    passkey_api.setup_challenge('{"link":"' || p_link || '"}', l_status, l_body);
    assert_eq('setup challenge status', '200', l_status);
    return challenge_in(l_body);
  end link_challenge;

  function add(p_body in clob, p_key in varchar2 default null) return json is
  begin
    return passkey_api.add_passkey(json(p_body), nvl(p_key, new_text('k')));
  end add;

  function rule(p_out in json) return varchar2 is
  begin
    return json_value(p_out, '$.rejections[0].rule_id');
  end rule;

  function passkeys_of(p_subject in varchar2) return number is
    l_owner number := principal_of(p_subject);
    l_count number;
  begin
    select count(*) into l_count from passkey_credentials where principal_id = l_owner;
    return l_count;
  end passkeys_of;

  ---------------------------------------------------------------------------------------------- tests

  procedure test_off_without_a_domain is
    l_status number;
    l_body   clob;
  begin
    set_config('passkey.domain', null);
    passkey_api.signin_challenge(l_status, l_body);
    assert_eq('challenge', '403', l_status);
    passkey_api.setup_challenge('{"link":"x"}', l_status, l_body);
    assert_eq('setup', '403', l_status);
    refused_signin('PASSKEYS_OFF', response('AAAA', 'webauthn.get'));
    be('ZZ_PK_ONE');
    assert_raises('list', -20403, 'c := passkey_api.list_passkeys;');
  end test_off_without_a_domain;

  procedure test_link_adds_one_passkey is
    l_link varchar2(43) := make_link('zz_pk_one');
    l_text varchar2(100);
  begin
    l_text := link_challenge(l_link);
    -- Asking again does not use the link up.
    l_text := link_challenge(l_link);
    assert_eq('person', principal_of('ZZ_PK_ONE'), passkey_api.use_link(response(l_text, p_link => l_link)));
    assert_eq('passkeys', '1', passkeys_of('ZZ_PK_ONE'));
    refused_link('LINK_USED', response(l_text, p_link => l_link));
  end test_link_adds_one_passkey;

  procedure test_bad_links_are_refused is
    l_old  varchar2(43) := make_link('ZZ_PK_ONE');
    l_link varchar2(43);
    l_hash raw(32);
    l_status number;
    l_body   clob;
  begin
    l_link := make_link('ZZ_PK_ONE');
    refused_link('LINK', response('AAAA', p_link => l_old));   -- cancelled by the newer one
    refused_link('LINK', response('AAAA'));
    -- A challenge for one person's link does not work with another's.
    refused_link('CHALLENGE_OWNER', response(link_challenge(make_link('ZZ_PK_TWO')), p_link => l_link));
    l_hash := sha256(l_link);
    update signin_links set expires_at = systimestamp - interval '1' second where link_hash = l_hash;
    refused_link('LINK_EXPIRED', response('AAAA', p_link => l_link));
    passkey_api.setup_challenge('{"link":"' || l_link || '"}', l_status, l_body);
    assert_eq('expired link, challenge', '401', l_status);
    assert_eq('reason', 'LINK_EXPIRED', last_reason('passkeys.setup'));
    assert_eq('no passkey', '0', passkeys_of('ZZ_PK_ONE'));
  end test_bad_links_are_refused;

  procedure test_links_are_for_active_people is
    c_call constant varchar2(200) := 'passkey_api.create_link(''#'', hextoraw(rpad(''AB'', 64, ''0'')), ''https://passkey.test'');';
  begin
    assert_raises('an agent', -20004, replace(c_call, '#', 'ZZ_PK_AGENT'));
    assert_raises('no such person', -20004, replace(c_call, '#', 'ZZ_PK_NOBODY'));
    assert_raises('another address', -20001, replace(replace(c_call, '#', 'ZZ_PK_ONE'), 'passkey.test', 'evil.test'));
    update road_principals set status = 'SUSPENDED' where issuer = g_issuer and subject = 'ZZ_PK_ONE';
    assert_raises('suspended', -20004, replace(c_call, '#', 'ZZ_PK_ONE'));
  end test_links_are_for_active_people;

  procedure test_challenge_rules is
    l_text varchar2(100);
  begin
    refused_signin('CHALLENGE', response(b64url(dbms_crypto.randombytes(32)), 'webauthn.get'));
    l_text := signin_challenge;
    update passkey_challenges set expires_at = systimestamp - interval '1' second where purpose = 'signin';
    refused_signin('CHALLENGE_EXPIRED', response(l_text, 'webauthn.get'));
    be('ZZ_PK_ONE');
    l_text := challenge_in(passkey_api.new_challenge);
    road_ctx_pkg.end_request;   -- as every public handler does first
    refused_signin('PURPOSE', response(l_text, 'webauthn.get'));
    be('ZZ_PK_TWO');
    assert_eq('another person''s challenge', 'PASSKEY_REFUSED', rule(add(response(l_text))));
    be('ZZ_PK_ONE');
    assert_eq('own challenge', 'accepted', json_value(add(response(l_text)), '$.decision'));
    assert_eq('used challenge', 'PASSKEY_REFUSED', rule(add(response(l_text))));
  end test_challenge_rules;

  procedure test_response_checks is
    l_text varchar2(100) := signin_challenge;
  begin
    refused_signin('TYPE',          response(l_text, 'webauthn.create'));
    refused_signin('ORIGIN',        response(l_text, 'webauthn.get', p_origin => c_origin || '.evil.test'));
    refused_signin('CROSS_ORIGIN',  response(l_text, 'webauthn.get', p_cross => 'true'));
    refused_signin('DOMAIN',        response(l_text, 'webauthn.get', p_domain => 'evil.test'));
    refused_signin('USER_PRESENT',  response(l_text, 'webauthn.get', p_flags => '04'));
    refused_signin('USER_VERIFIED', response(l_text, 'webauthn.get', p_flags => '01'));
    refused_signin('UNKNOWN_PASSKEY', response(l_text, 'webauthn.get'));
    refused_signin('BAD_REQUEST', '{}');
    refused_signin('BAD_REQUEST', 'not json');
    refused_signin('BAD_REQUEST', null);
  end test_response_checks;

  procedure test_keys_and_signature is
    l_link varchar2(43) := make_link('ZZ_PK_ONE');
    l_text varchar2(100) := link_challenge(l_link);
  begin
    refused_link('ALGORITHM',  response(l_text, p_link => l_link, p_algorithm => -257));
    refused_link('PUBLIC_KEY', response(l_text, p_link => l_link, p_key_start => '3059301306072A8648CE3D020106082A8648CE3D03010703420005'));
    -- The refusals used up neither the link nor the challenge.
    assert_eq('person', principal_of('ZZ_PK_ONE'), passkey_api.use_link(response(l_text, p_link => l_link, p_id => 'QUJD')));
    refused_signin('SIGNATURE', response(signin_challenge, 'webauthn.get', p_id => 'QUJD'));
  end test_keys_and_signature;

  -- 20 an hour and 100 in 24 hours are recorded. The rest are refused in the same way.
  procedure test_limit_on_recorded_refusals is
    l_link  varchar2(43) := make_link('ZZ_PK_ONE');
    l_owner number := principal_of('ZZ_PK_ONE');
    l_first number;
    l_who   number := passkey_api.use_link(response(link_challenge(l_link), p_link => l_link, p_id => 'QUJD'));

    -- These name ONE in record_ids, so a real refusal at the same moment is not counted or deleted.
    procedure refuse_some(p_times in number) is
    begin
      for i in 1 .. p_times loop
        assert_eq('refused', null, passkey_api.sign_in(response(signin_challenge, 'webauthn.get', p_id => 'QUJD')));
      end loop;
    end refuse_some;

    function recorded return number is
      l_count number;
    begin
      select count(*) into l_count from road_decisions
       where decision_id > l_first and action_id = 'passkeys.signin' and principal_id is null
         and json_value(record_ids, '$[0]' returning number) = l_owner;
      return l_count;
    end recorded;

    function limit_rows return number is
      l_count number;
    begin
      select count(*) into l_count from road_decisions
       where decision_id > l_first and action_id = 'passkeys.limit';
      return l_count;
    end limit_rows;

    procedure own_rows_to_delete is
    begin
      for r in (select decision_id from road_decisions
                 where decision_id > l_first and principal_id is null
                   and (action_id = 'passkeys.limit'
                        or json_value(record_ids, '$[0]' returning number) = l_owner)) loop
        g_refusals.extend;
        g_refusals(g_refusals.count) := r.decision_id;
      end loop;
    end own_rows_to_delete;
  begin
    select nvl(max(decision_id), 0) into l_first from road_decisions;
    refuse_some(20);
    assert_eq('all recorded', '20 0', recorded || ' ' || limit_rows);
    refuse_some(5);
    assert_eq('no more in this hour', '20 1', recorded || ' ' || limit_rows);
    be('ZZ_PK_ONE');
    assert_eq('a signed-in person', 'PASSKEY_REFUSED', rule(add(response(b64url(dbms_crypto.randombytes(32))))));
    road_ctx_pkg.end_request;
    for i in 1 .. 4 loop
      age_refusals(interval '61' minute);
      refuse_some(20);
    end loop;
    assert_eq('hours later', '100 1', recorded || ' ' || limit_rows);
    age_refusals(interval '61' minute);
    refuse_some(3);
    assert_eq('no more in this day', '100 2', recorded || ' ' || limit_rows);
    age_refusals(interval '24' hour);
    refuse_some(1);
    assert_eq('a day later', '101 2', recorded || ' ' || limit_rows);
    own_rows_to_delete;
  exception
    when others then
      own_rows_to_delete;
      raise;
  end test_limit_on_recorded_refusals;

  procedure test_expired_challenges_go is
    l_text  varchar2(100) := signin_challenge;
    l_count number;
  begin
    update passkey_challenges set expires_at = systimestamp - interval '1' second;
    l_text := signin_challenge;
    select count(*) into l_count from passkey_challenges;
    assert_eq('only the new one is left', '1', l_count);
  end test_expired_challenges_go;

  procedure test_own_passkeys_only is
    l_key  varchar2(60) := new_text('k');
    l_body clob;
    l_out  json;
    l_id   number;
    l_when timestamp with time zone;
  begin
    be('ZZ_PK_ONE');
    l_body := response(challenge_in(passkey_api.new_challenge), p_id => 'QUJD');
    l_out := add(l_body, l_key);
    l_id := json_value(l_out, '$.result.passkey_id');
    assert_eq('default name', 'Passkey', json_value(l_out, '$.result.name'));
    assert_eq('same key again', l_id, json_value(add(l_body, l_key), '$.result.passkey_id'));
    assert_eq('listed', l_id, json_value(passkey_api.list_passkeys, '$.passkeys[0].passkey_id'));
    be('ZZ_PK_TWO');
    assert_eq('not listed for another', null, json_value(passkey_api.list_passkeys, '$.passkeys[0].passkey_id'));
    assert_eq('added by another', 'PASSKEY_ALREADY_ADDED',
              rule(add(response(challenge_in(passkey_api.new_challenge), p_id => 'QUJD'))));
    assert_eq('removed by another', 'PASSKEY_NOT_FOUND', rule(passkey_api.remove_passkey(l_id, new_text('k'))));
    assert_eq('still there', '1', passkeys_of('ZZ_PK_ONE'));
    be('ZZ_PK_ONE');
    assert_eq('removed', 'accepted', json_value(passkey_api.remove_passkey(l_id, new_text('k')), '$.decision'));
    assert_eq('gone', '0', passkeys_of('ZZ_PK_ONE'));
    select credentials_changed_at into l_when from road_principals where issuer = g_issuer and subject = 'ZZ_PK_ONE';
    assert_eq('credentials changed', 'Y', case when l_when is not null then 'Y' end);
  end test_own_passkeys_only;

  procedure test_permission_and_wrong_calls is
  begin
    for s in (select column_value subject from table(sys.odcivarchar2list('ZZ_PK_PLAIN', 'ZZ_PK_AGENT'))) loop
      be(s.subject);
      assert_raises(s.subject || ' list', -20403, 'c := passkey_api.list_passkeys;');
      assert_raises(s.subject || ' challenge', -20403, 'c := passkey_api.new_challenge;');
      assert_raises(s.subject || ' add', -20403, 'x := passkey_api.add_passkey(json(''{}''), ''k'');');
      assert_raises(s.subject || ' remove', -20403, 'x := passkey_api.remove_passkey(1, ''k'');');
    end loop;
    be('ZZ_PK_ONE');
    assert_raises('no Idempotency-Key', -20001, 'x := passkey_api.add_passkey(json(''{}''), null);');
    assert_raises('empty body', -20001, 'x := passkey_api.add_passkey(json(''{}''), ''k'');');
  end test_permission_and_wrong_calls;

  ------------------------------------------------------------------------------------------- running

  procedure run(p_name in varchar2) is
  begin
    savepoint passkey_test;
    fixtures;
    case p_name
      when 'test_off_without_a_domain'       then test_off_without_a_domain;
      when 'test_link_adds_one_passkey'      then test_link_adds_one_passkey;
      when 'test_bad_links_are_refused'      then test_bad_links_are_refused;
      when 'test_links_are_for_active_people' then test_links_are_for_active_people;
      when 'test_challenge_rules'            then test_challenge_rules;
      when 'test_response_checks'            then test_response_checks;
      when 'test_keys_and_signature'         then test_keys_and_signature;
      when 'test_limit_on_recorded_refusals' then test_limit_on_recorded_refusals;
      when 'test_expired_challenges_go'      then test_expired_challenges_go;
      when 'test_own_passkeys_only'          then test_own_passkeys_only;
      when 'test_permission_and_wrong_calls' then test_permission_and_wrong_calls;
    end case;
    rollback to savepoint passkey_test;
    road_ctx_pkg.end_request;
    dbms_output.put_line('PASS ' || p_name);
    g_pass := g_pass + 1;
  exception
    when others then
      rollback to savepoint passkey_test;
      road_ctx_pkg.end_request;
      dbms_output.put_line('FAIL ' || p_name || ': ' || sqlerrm);
      g_fail := g_fail + 1;
  end run;

  procedure run_all is
  begin
    execute immediate 'alter session disable parallel dml';
    g_pass := 0;
    g_fail := 0;
    g_refusals.delete;
    for t in (select column_value name from table(sys.odcivarchar2list(
                'test_off_without_a_domain', 'test_link_adds_one_passkey', 'test_bad_links_are_refused',
                'test_links_are_for_active_people', 'test_challenge_rules', 'test_response_checks',
                'test_keys_and_signature', 'test_limit_on_recorded_refusals', 'test_expired_challenges_go',
                'test_own_passkeys_only', 'test_permission_and_wrong_calls'))) loop
      run(t.name);
    end loop;
    delete from road_decisions where decision_id in (select column_value from table(g_refusals));
    delete from road_decisions
     where principal_id is not null
       and principal_id not in (select principal_id from road_principals);
    commit;
    dbms_output.put_line('passkey_api_test: ' || g_pass || ' passed, ' || g_fail || ' failed');
    if g_fail > 0 then
      raise_application_error(-20000, g_fail || ' passkey_api test(s) failed');
    end if;
  end run_all;

end passkey_api_test;
/
