create or replace package body passkey_api_test as

  c_domain constant varchar2(40) := 'passkey.test';
  c_origin constant varchar2(40) := 'https://passkey.test';
  -- A made-up password, for people who exist only until the rollback.
  c_password constant varchar2(40) := 'fixture-password-not-a-secret';

  -- One real answer from a passkey, because PL/SQL cannot sign. The key pair was made for this test, and its
  -- private key was not kept. The challenge is always the same, so fixed_challenge stores it when needed.
  c_signed_challenge constant raw(32) := hextoraw('8F7682142FC96B550DAA89A8C6B66F1667B7DA39B113858D4946047A2EBA2985');
  c_signed_client    constant varchar2(300) := 'eyJ0eXBlIjoid2ViYXV0aG4uZ2V0IiwiY2hhbGxlbmdlIjoiajNhQ0ZDX0phMVVOcW9tb3hyWnZGbWUzMmpteEU0V05TVVlFZWk2NktZVSIsIm9yaWdpbiI6Imh0dHBzOi8vcGFzc2tleS50ZXN0IiwiY3Jvc3NPcmlnaW4iOmZhbHNlfQ';
  c_signed_data      constant varchar2(100) := '8ApdQpmsbhBjoEfNJqANG5bQMkL9Tm5hoWmwd9ZSpqUFAAAAAA';
  c_signed_key       constant varchar2(200) := 'MFkwEwYHKoZIzj0CAQYIKoZIzj0DAQcDQgAET7o0PIya2z+KPvIjsk+vclciC4lgmiO+iI2WakRa0k/Ec9+bGlq/61LgVid1d7u+7D6T3XpDgReT0ebnZAGQFg==';
  c_signature        constant raw(80) := hextoraw('3045022100896872A8B573B628CEC17BCCC4F931DBF861DF031A999F1A7976D2158AA72EB202200D6E3BC8BB56D3FE1D7B1EB4ED8B3AE73D63789226441A4B32DD4C18539B2829');
  c_signer           constant varchar2(20) := 'c2lnbmVy';

  g_salt   raw(16) := jwt_scaffold_crypto.random_salt;
  g_hash   raw(32) := jwt_scaffold_crypto.pbkdf2_sha256(c_password, g_salt, 1000, 32);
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

  -- ONE and TWO have a password and may manage their passkeys. PLAIN has no permission. AGENT belongs to ONE.
  procedure fixtures is
    l_owner number;
    l_agent number;
  begin
    select issuer into g_issuer from user_ords_jwt_profile;
    set_config('passkey.domain', c_domain);
    set_config('passkey.origins', 'https://other.test, ' || c_origin);
    set_config('signin.password', 'on');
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
    insert into jwt_scaffold_credentials (principal_id, salt, password_hash, iterations, algorithm)
    select principal_id, g_salt, g_hash, 1000, 'PBKDF2-HMAC-SHA256' from road_principals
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

  function by_password(p_password in varchar2 default c_password) return clob is
    l_out json_object_t := json_object_t();
  begin
    l_out.put('password', p_password);
    return l_out.to_clob;
  end by_password;

  -- p_body with p_confirmation added.
  function confirmed_by(p_confirmation in clob, p_body in clob default '{}') return json is
    l_body json_object_t := json_object_t.parse(p_body);
  begin
    l_body.put('confirmation', json_element_t.parse(p_confirmation));
    return json(l_body.to_clob);
  end confirmed_by;

  function add(p_body in clob, p_key in varchar2 default null) return json is
  begin
    return passkey_api.add_passkey(confirmed_by(by_password, p_body), nvl(p_key, new_text('k')));
  end add;

  function remove(p_id in number) return json is
  begin
    return passkey_api.remove_passkey(p_id, confirmed_by(by_password), new_text('k'));
  end remove;

  -- The passkey that made c_signature, now belonging to p_subject. Returns its id.
  function fixed_passkey(p_subject in varchar2, p_key in varchar2 default c_signed_key) return number is
    l_owner number := principal_of(p_subject);
    l_id    number;
  begin
    delete from passkey_credentials where credential_id = c_signer;
    insert into passkey_credentials (principal_id, credential_id, public_key, name)
    values (l_owner, c_signer, p_key, 'Signer') returning passkey_id into l_id;
    return l_id;
  end fixed_passkey;

  procedure fixed_challenge(p_purpose in varchar2, p_subject in varchar2 default null, p_seconds in number default 300) is
    l_owner number := case when p_subject is not null then principal_of(p_subject) end;
  begin
    delete from passkey_challenges where challenge = c_signed_challenge;
    insert into passkey_challenges (challenge, purpose, principal_id, expires_at)
    values (c_signed_challenge, p_purpose, l_owner, systimestamp + numtodsinterval(p_seconds, 'SECOND'));
  end fixed_challenge;

  function by_passkey(p_signature in raw default c_signature) return clob is
    l_out json_object_t := json_object_t();
  begin
    l_out.put('credential_id', c_signer);
    l_out.put('client_data_json', c_signed_client);
    l_out.put('authenticator_data', c_signed_data);
    l_out.put('signature', b64url(p_signature));
    return l_out.to_clob;
  end by_passkey;

  function rule(p_out in json) return varchar2 is
  begin
    return json_value(p_out, '$.rejections[0].rule_id');
  end rule;

  -- Neither action happens with this body, both give the same answer, and the reason is recorded.
  procedure refused_change(p_reason in varchar2, p_body in json, p_passkey_id in number) is
    l_person number := road_ctx_pkg.principal_id;
    l_out    json;
    l_reason varchar2(200);
    l_before number;
    l_after  number;
  begin
    select count(*) into l_before from passkey_credentials where principal_id = l_person;
    for i in 1 .. 2 loop
      l_out := case i when 1 then passkey_api.add_passkey(p_body, new_text('k'))
                      else passkey_api.remove_passkey(p_passkey_id, p_body, new_text('k')) end;
      assert_eq(p_reason || ' ' || i, 'CONFIRMATION_REFUSED', rule(l_out));
      assert_eq('text', 'We could not confirm that it is you. Try again.', json_value(l_out, '$.rejections[0].message'));
      assert_eq('retryable', 'true', json_value(l_out, '$.rejections[0].retryable'));
      select max(json_value(rejections, '$[0].rule_id')) keep (dense_rank last order by decision_id) into l_reason
        from road_decisions where action_id = 'passkeys.confirm' and principal_id = l_person;
      assert_eq('recorded reason', p_reason, l_reason);
    end loop;
    select count(*) into l_after from passkey_credentials where principal_id = l_person;
    assert_eq('passkeys after ' || p_reason, l_before, l_after);
  end refused_change;

  function unused_links(p_subject in varchar2) return number is
    l_owner number := principal_of(p_subject);
    l_count number;
  begin
    select count(*) into l_count from signin_links where principal_id = l_owner and used_at is null;
    return l_count;
  end unused_links;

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
    assert_raises('confirm', -20403, 'c := passkey_api.confirm_options;');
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
    assert_eq('removed by another', 'PASSKEY_NOT_FOUND', rule(remove(l_id)));
    assert_eq('still there', '1', passkeys_of('ZZ_PK_ONE'));
    be('ZZ_PK_ONE');
    assert_eq('removed', 'accepted', json_value(remove(l_id), '$.decision'));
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
      assert_raises(s.subject || ' remove', -20403, 'x := passkey_api.remove_passkey(1, json(''{}''), ''k'');');
      assert_raises(s.subject || ' confirm', -20403, 'c := passkey_api.confirm_options;');
    end loop;
    be('ZZ_PK_ONE');
    assert_raises('no Idempotency-Key', -20001, 'x := passkey_api.add_passkey(json(''{}''), null);');
    assert_raises('no Idempotency-Key to remove', -20001, 'x := passkey_api.remove_passkey(1, json(''{}''), null);');
    assert_raises('nothing but a confirmation', -20001,
      'x := passkey_api.add_passkey(json(''{"confirmation":' || by_password || '}''), ''k'');');
  end test_permission_and_wrong_calls;

  -- A token alone, which is a request with no confirmation, changes nothing.
  procedure test_a_change_needs_confirmation is
    l_mine number;
  begin
    be('ZZ_PK_ONE');
    l_mine := json_value(add(response(challenge_in(passkey_api.new_challenge))), '$.result.passkey_id');
    refused_change('NO_CONFIRMATION', json(response(challenge_in(passkey_api.new_challenge))), l_mine);
    refused_change('NO_CONFIRMATION', json('{"confirmation":null}'), l_mine);
    refused_change('NO_CONFIRMATION', confirmed_by('[{"password":"' || c_password || '"}]'), l_mine);
    refused_change('BAD_REQUEST', json('[]'), l_mine);
    refused_change('BAD_REQUEST', confirmed_by('{}'), l_mine);
    refused_change('PASSWORD', confirmed_by(by_password('wrong')), l_mine);
    refused_change('PASSWORD', confirmed_by('{"password":[]}'), l_mine);
    refused_change('PASSWORD', confirmed_by(by_password(rpad('x', 300, 'x'))), l_mine);
    refused_change('BAD_REQUEST', confirmed_by('{"password":"' || rpad(to_clob('x'), 20000, 'x') || rpad('x', 20000, 'x') || '"}'), l_mine);
    assert_eq('the right password', 'accepted', json_value(remove(l_mine), '$.decision'));
  end test_a_change_needs_confirmation;

  procedure test_confirming_with_a_passkey is
    l_signer number;
    l_other  number;
    l_body   json;
  begin
    l_signer := fixed_passkey('ZZ_PK_ONE');
    be('ZZ_PK_ONE');
    fixed_challenge('confirm', 'ZZ_PK_ONE');
    l_body := passkey_api.add_passkey(
      confirmed_by(by_passkey, response(challenge_in(passkey_api.new_challenge))), new_text('k'));
    assert_eq('added', 'accepted', json_value(l_body, '$.decision'));
    l_other := json_value(l_body, '$.result.passkey_id');

    l_body := confirmed_by(by_passkey);
    refused_change('CHALLENGE', l_body, l_other);   -- used
    fixed_challenge('confirm', 'ZZ_PK_ONE', -1);
    refused_change('CHALLENGE_EXPIRED', l_body, l_other);
    fixed_challenge('create', 'ZZ_PK_ONE');
    refused_change('PURPOSE', l_body, l_other);
    fixed_challenge('signin');
    refused_change('PURPOSE', l_body, l_other);
    fixed_challenge('confirm', 'ZZ_PK_TWO');
    refused_change('CHALLENGE_OWNER', l_body, l_other);
    fixed_challenge('confirm', 'ZZ_PK_ONE');
    refused_change('SIGNATURE', confirmed_by(by_passkey(hextoraw('3006020100020100'))), l_other);
    refused_change('TYPE', confirmed_by(response(json_value(passkey_api.confirm_options, '$.passkey.challenge'), 'webauthn.create')), l_other);

    -- A challenge to confirm does not sign anyone in or add a passkey.
    road_ctx_pkg.end_request;
    refused_signin('PURPOSE', by_passkey);
    be('ZZ_PK_ONE');
    assert_eq('cannot add', 'PASSKEY_REFUSED', rule(add(response(json_value(passkey_api.confirm_options, '$.passkey.challenge')))));

    -- Another person's passkey does not confirm for ONE.
    l_signer := fixed_passkey('ZZ_PK_TWO');
    fixed_challenge('confirm', 'ZZ_PK_ONE');
    refused_change('UNKNOWN_PASSKEY', l_body, l_other);

    l_signer := fixed_passkey('ZZ_PK_ONE');
    assert_eq('the refusals did not use the challenge', 'accepted',
              json_value(passkey_api.remove_passkey(l_signer, l_body, new_text('k')), '$.decision'));
  end test_confirming_with_a_passkey;

  -- A challenge stays used when the action is refused after the confirmation was accepted.
  procedure test_confirmation_is_used_once is
    l_signer number := fixed_passkey('ZZ_PK_ONE');
    l_out    json;
  begin
    be('ZZ_PK_ONE');
    fixed_challenge('confirm', 'ZZ_PK_ONE');
    l_out := passkey_api.add_passkey(confirmed_by(by_passkey, response(b64url(dbms_crypto.randombytes(32)))), new_text('k'));
    assert_eq('the new passkey is refused', 'PASSKEY_REFUSED', rule(l_out));
    refused_change('CHALLENGE', confirmed_by(by_passkey), l_signer);
  end test_confirmation_is_used_once;

  procedure test_what_can_confirm is
    l_signer number;
    l_view   clob;
    procedure expect(p_label in varchar2, p_passkey in varchar2, p_password in varchar2) is
    begin
      l_view := passkey_api.confirm_options;
      assert_eq(p_label || ', passkey', p_passkey, json_value(l_view, '$.passkey.credential_ids[0]'));
      assert_eq(p_label || ', password', p_password, json_value(l_view, '$.password'));
    end expect;
  begin
    be('ZZ_PK_ONE');
    expect('no passkey', null, 'true');
    assert_eq('null, not missing', 'Y', case when json_object_t.parse(l_view).get('passkey').is_null then 'Y' end);
    l_signer := fixed_passkey('ZZ_PK_ONE');
    expect('both', c_signer, 'true');
    assert_eq('domain', c_domain, json_value(l_view, '$.passkey.domain'));
    set_config('signin.password', 'off');
    expect('passwords off', c_signer, 'false');
    refused_change('PASSWORD', confirmed_by(by_password), l_signer);
    set_config('signin.password', 'on');
    delete from jwt_scaffold_credentials where principal_id = road_ctx_pkg.principal_id;
    expect('no password of their own', c_signer, 'false');
    refused_change('PASSWORD', confirmed_by(by_password), l_signer);
    be('ZZ_PK_TWO');
    expect('another person', null, 'true');
  end test_what_can_confirm;

  -- The count must survive the refusal, or a token would allow any number of guesses.
  procedure test_wrong_passwords_lock is
    l_signer number := fixed_passkey('ZZ_PK_ONE');
    l_locked number;
  begin
    be('ZZ_PK_ONE');
    for i in 1 .. 2 loop
      refused_change('PASSWORD', confirmed_by(by_password('wrong')), l_signer);   -- two guesses each time
    end loop;
    assert_eq('the fifth', 'CONFIRMATION_REFUSED',
              rule(passkey_api.remove_passkey(l_signer, confirmed_by(by_password('wrong')), new_text('k'))));
    select count(*) into l_locked from jwt_scaffold_login_failures
     where username = 'ZZ_PK_ONE' and locked_until > systimestamp;
    assert_eq('locked', '1', l_locked);
    refused_change('PASSWORD', confirmed_by(by_password), l_signer);   -- the right one
    fixed_challenge('confirm', 'ZZ_PK_ONE');
    assert_eq('a passkey still confirms', 'accepted',
              json_value(passkey_api.remove_passkey(l_signer, confirmed_by(by_passkey), new_text('k')), '$.decision'));
  end test_wrong_passwords_lock;

  procedure test_repeated_requests is
    l_key  varchar2(60) := new_text('k');
    l_body clob;
    l_id   number;
  begin
    be('ZZ_PK_ONE');
    l_body := response(challenge_in(passkey_api.new_challenge));
    assert_eq('refused', 'CONFIRMATION_REFUSED', rule(passkey_api.add_passkey(json(l_body), l_key)));
    assert_eq('refused again', 'CONFIRMATION_REFUSED', rule(passkey_api.add_passkey(json(l_body), l_key)));
    l_id := json_value(add(l_body, l_key), '$.result.passkey_id');
    assert_eq('once accepted, the key gives that outcome', l_id,
              json_value(passkey_api.add_passkey(json(l_body), l_key), '$.result.passkey_id'));
    assert_eq('and adds nothing', '1', passkeys_of('ZZ_PK_ONE'));
    be('ZZ_PK_TWO');
    assert_eq('the key is not another person''s', 'CONFIRMATION_REFUSED', rule(passkey_api.add_passkey(json(l_body), l_key)));
  end test_repeated_requests;

  procedure test_ten_passkeys_at_most is
    l_owner number := principal_of('ZZ_PK_ONE');
    l_link  varchar2(43);
    l_first number;
  begin
    for i in 1 .. 9 loop
      insert into passkey_credentials (principal_id, credential_id, public_key, name)
      values (l_owner, 'zz' || i, c_signed_key, 'Test');
    end loop;
    be('ZZ_PK_ONE');
    l_first := json_value(add(response(challenge_in(passkey_api.new_challenge))), '$.result.passkey_id');
    assert_eq('the tenth', '10', passkeys_of('ZZ_PK_ONE'));
    assert_eq('the eleventh', 'PASSKEY_LIMIT', rule(add(response(challenge_in(passkey_api.new_challenge)))));
    l_link := make_link('ZZ_PK_ONE');
    assert_eq('a setup link still works', l_owner, passkey_api.use_link(response(link_challenge(l_link), p_link => l_link)));
    assert_eq('eleven', '11', passkeys_of('ZZ_PK_ONE'));
    for i in 1 .. 2 loop
      delete from passkey_credentials where credential_id = 'zz' || i;
    end loop;
    assert_eq('room again', 'accepted', json_value(add(response(challenge_in(passkey_api.new_challenge))), '$.decision'));
  end test_ten_passkeys_at_most;

  procedure test_other_links_stop_working is
    l_one   varchar2(43) := passkey_api.new_email_link(principal_of('ZZ_PK_ONE'));
    l_two   varchar2(43) := passkey_api.new_email_link(principal_of('ZZ_PK_ONE'));
    l_other varchar2(43) := passkey_api.new_email_link(principal_of('ZZ_PK_TWO'));
    l_id    number;
  begin
    assert_eq('used', principal_of('ZZ_PK_ONE'), passkey_api.use_link(response(link_challenge(l_one), p_link => l_one)));
    refused_link('LINK', response('AAAA', p_link => l_two));
    refused_link('LINK_USED', response('AAAA', p_link => l_one));
    assert_eq('another person''s link', '1', unused_links('ZZ_PK_TWO'));

    l_two := passkey_api.new_email_link(principal_of('ZZ_PK_ONE'));
    be('ZZ_PK_ONE');
    select max(passkey_id) into l_id from passkey_credentials where principal_id = road_ctx_pkg.principal_id;
    assert_eq('no such passkey', 'PASSKEY_NOT_FOUND', rule(remove(-1)));
    assert_eq('nothing removed, link kept', '1', unused_links('ZZ_PK_ONE'));
    assert_eq('removed', 'accepted', json_value(remove(l_id), '$.decision'));
    assert_eq('links gone', '0', unused_links('ZZ_PK_ONE'));
    assert_eq('another person''s link, still', '1', unused_links('ZZ_PK_TWO'));
  end test_other_links_stop_working;

  -- Signatures and keys that some libraries have accepted by mistake.
  procedure test_unusual_signatures is
    l_owner number := principal_of('ZZ_PK_ONE');
    l_id    number := fixed_passkey('ZZ_PK_ONE');
    l_key   raw(91) := utl_encode.base64_decode(utl_raw.cast_to_raw(c_signed_key));
    l_start raw(27) := utl_raw.substr(l_key, 1, 27);

    procedure refused(p_signature in raw) is
    begin
      fixed_challenge('signin');
      refused_signin('SIGNATURE', by_passkey(p_signature));
    end refused;

    procedure use_key(p_key in raw) is
    begin
      l_id := fixed_passkey('ZZ_PK_ONE', translate(utl_raw.cast_to_varchar2(utl_encode.base64_encode(p_key)),
                                                   'A' || chr(13) || chr(10), 'A'));
    end use_key;
  begin
    fixed_challenge('signin');
    assert_eq('the real one signs in', l_owner, passkey_api.sign_in(by_passkey));
    refused(hextoraw('3006020100020100'));                                    -- r = 0, s = 0
    refused(utl_raw.concat(c_signature, hextoraw('00')));                     -- extra bytes after it
    refused(utl_raw.concat(c_signature, hextoraw('DEADBEEF')));
    -- The same key with its last bit changed is not a point on the curve. Nor is a point of zeros.
    use_key(utl_raw.concat(utl_raw.substr(l_key, 1, 90),
                           utl_raw.bit_xor(utl_raw.substr(l_key, 91, 1), hextoraw('01'))));
    refused(c_signature);
    refused(hextoraw('3006020100020100'));
    use_key(utl_raw.concat(l_start, utl_raw.copies(hextoraw('00'), 64)));
    refused(c_signature);
    refused(hextoraw('3006020100020100'));
  end test_unusual_signatures;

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
      when 'test_a_change_needs_confirmation' then test_a_change_needs_confirmation;
      when 'test_confirming_with_a_passkey'  then test_confirming_with_a_passkey;
      when 'test_confirmation_is_used_once'  then test_confirmation_is_used_once;
      when 'test_what_can_confirm'           then test_what_can_confirm;
      when 'test_wrong_passwords_lock'       then test_wrong_passwords_lock;
      when 'test_repeated_requests'          then test_repeated_requests;
      when 'test_ten_passkeys_at_most'       then test_ten_passkeys_at_most;
      when 'test_other_links_stop_working'   then test_other_links_stop_working;
      when 'test_unusual_signatures'         then test_unusual_signatures;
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
                'test_own_passkeys_only', 'test_permission_and_wrong_calls', 'test_a_change_needs_confirmation',
                'test_confirming_with_a_passkey', 'test_confirmation_is_used_once', 'test_what_can_confirm',
                'test_wrong_passwords_lock', 'test_repeated_requests', 'test_ten_passkeys_at_most',
                'test_other_links_stop_working', 'test_unusual_signatures'))) loop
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
