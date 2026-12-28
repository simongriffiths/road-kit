create or replace package body email_api_test as

  c_origin constant varchar2(40) := 'https://email.test';
  c_url    constant varchar2(80) := 'https://email.test/ords/x/ui/App/setup';
  c_crlf   constant varchar2(2) := chr(13) || chr(10);
  g_issuer varchar2(512 char);
  g_pass   number := 0;
  g_fail   number := 0;

  procedure assert_eq(p_label in varchar2, p_expected in varchar2, p_actual in varchar2) is
  begin
    if nvl(p_actual, '<null>') != nvl(p_expected, '<null>') then
      raise_application_error(-20000, p_label || ': expected [' || p_expected || '] got [' || p_actual || ']');
    end if;
  end assert_eq;

  procedure assert_true(p_label in varchar2, p_ok in boolean) is
  begin
    if p_ok is null or not p_ok then
      raise_application_error(-20000, p_label);
    end if;
  end assert_true;

  procedure set_config(p_key in varchar2, p_value in varchar2) is
  begin
    update road_config set config_value = p_value where config_key = p_key;
    if sql%rowcount = 0 then
      insert into road_config (config_key, config_value, description) values (p_key, p_value, 'test');
    end if;
  end set_config;

  function principal_of(p_subject in varchar2) return number is
    l_id number;
  begin
    select principal_id into l_id from road_principals where issuer = g_issuer and subject = p_subject;
    return l_id;
  end principal_of;

  procedure person(p_subject in varchar2, p_email in varchar2, p_status in varchar2 default 'ACTIVE') is
  begin
    insert into road_principals (issuer, subject, email, display_name, status)
    values (g_issuer, p_subject, p_email, 'Email test', p_status);
  end person;

  procedure fixtures is
    l_one   number;
    l_agent number;
  begin
    select issuer into g_issuer from user_ords_jwt_profile;
    delete from email_queue;   -- rolled back with the rest
    update jwt_scaffold_config set jwk_url = 'https://ORDS.test/ords/some_api/jwt-auth/.well-known/jwks.json';
    set_config('passkey.domain', 'email.test');
    set_config('passkey.origins', 'https://other.test,http://plain.test,' || c_origin);
    set_config('email.host', 'mail.invalid');
    set_config('email.port', '587');
    set_config('email.sender', 'signin@email.test');
    set_config('email.sender_name', 'Test App');
    set_config('email.credential', 'ZZ_NOT_THERE');
    set_config('email.setup_url', c_url);
    set_config('email.daily_limit', '50');
    person('ZZ_EM_ONE', 'One@road-kit.test');
    person('ZZ_EM_TWO', 'two@road-kit.test');
    person('ZZ_EM_NONE', null);
    person('ZZ_EM_SUSPENDED', 'suspended@road-kit.test', 'SUSPENDED');
    person('ZZ_EM_AGENT', 'agent@road-kit.test');
    person('ZZ_EM_SAME1', 'same@road-kit.test');
    person('ZZ_EM_SAME2', 'SAME@road-kit.test');
    l_one := principal_of('ZZ_EM_ONE');
    l_agent := principal_of('ZZ_EM_AGENT');
    insert into road_agents (principal_id, owner_principal_id, created_by) values (l_agent, l_one, l_one);
    email_api.test_on;
  end fixtures;

  function ask(p_body in varchar2) return varchar2 is
    l_status number;
    l_body   clob;
  begin
    email_api.request_setup_link(p_body, l_status, l_body);
    return l_status || ' ' || l_body;
  end ask;

  function ask_for(p_email in varchar2) return varchar2 is
  begin
    return ask('{"email":"' || p_email || '"}');
  end ask_for;

  procedure queue_link(p_email in varchar2) is
  begin
    assert_true('asked for ' || p_email, ask_for(p_email) like '200 %');
  end queue_link;

  -- 'state attempts' of a person's only email.
  function queued(p_subject in varchar2) return varchar2 is
    l_id  number := principal_of(p_subject);
    l_out varchar2(100);
  begin
    select max(state || ' ' || attempts) into l_out from email_queue where principal_id = l_id;
    return l_out;
  end queued;

  function emails return number is
    l_count number;
  begin
    select count(*) into l_count from email_queue;
    return l_count;
  end emails;

  function links_of(p_subject in varchar2) return number is
    l_id    number := principal_of(p_subject);
    l_count number;
  begin
    select count(*) into l_count from signin_links where principal_id = l_id;
    return l_count;
  end links_of;

  -- The decoded text (1) or HTML (2) part of the last message.
  function part(p_number in number) return varchar2 is
    c_start constant varchar2(20) := 'base64' || c_crlf || c_crlf;
    l_from  number := instr(email_api.test_message, c_start, 1, p_number) + length(c_start);
  begin
    return utl_i18n.raw_to_char(utl_encode.base64_decode(utl_raw.cast_to_raw(
             substr(email_api.test_message, l_from, instr(email_api.test_message, c_crlf || '--', l_from) - l_from))), 'AL32UTF8');
  end part;

  function sent_link return varchar2 is
  begin
    return regexp_substr(part(1), 'setup#([A-Za-z0-9_-]{43})' || chr(13), 1, 1, null, 1);
  end sent_link;

  procedure make_due is
  begin
    update email_queue set next_attempt_at = systimestamp - interval '1' second where state = 'QUEUED';
  end make_due;

  ---------------------------------------------------------------------------------------------- tests

  procedure test_on_only_when_ready is
  begin
    assert_true('on', email_api.is_on);
    queue_link('one@road-kit.test');
    for s in (select 'email.host' k, null v from dual union all select 'email.port', 'x' from dual union all
              select 'email.sender', 'a@b.test' || c_crlf || 'Bcc: c@d.test' from dual union all
              select 'email.sender_name', null from dual union all select 'email.credential', null from dual union all
              select 'email.setup_url', 'https://email.test.evil.test/setup' from dual union all
              select 'email.setup_url', 'http://plain.test/setup' from dual) loop
      savepoint one_setting;
      set_config(s.k, s.v);
      assert_true(s.k, email_api.not_ready like s.k || '%');
      assert_eq(s.k || ' request', 'email_off', json_value(substr(ask_for('one@road-kit.test'), 5), '$.error'));
      assert_eq(s.k || ' methods', 'false', json_value(jwt_scaffold_auth_api.sign_in_methods, '$.email'));
      email_api.send_queue;
      assert_eq(s.k || ' leaves the email waiting', 'QUEUED 0', queued('ZZ_EM_ONE'));
      rollback to savepoint one_setting;
    end loop;
    set_config('passkey.domain', null);
    assert_true('passkeys off', ask_for('one@road-kit.test') like '403 %passkeys_off%');
    set_config('passkey.domain', 'email.test');
    email_api.test_off;
    assert_true('no credential', email_api.not_ready like 'there is no credential ZZ_NOT_THERE%');
  end test_on_only_when_ready;

  procedure test_same_answer_for_everyone is
    l_known varchar2(4000) := ask_for('ONE@road-kit.test');
  begin
    assert_true('known', l_known like '200 %');
    for s in (select column_value email from table(sys.odcivarchar2list('nobody@road-kit.test',
                'suspended@road-kit.test', 'agent@road-kit.test', 'same@road-kit.test', 'not an address'))) loop
      assert_eq(s.email, l_known, ask_for(s.email));
    end loop;
    assert_eq('only the known person', '1', emails);
    assert_eq('second', l_known, ask_for('one@road-kit.test'));
    assert_eq('third', l_known, ask_for(' one@road-kit.test '));
    assert_eq('fourth', l_known, ask_for('one@road-kit.test'));
    assert_eq('3 an hour', '3', emails);
    update email_queue set created_at = systimestamp - interval '61' minute;
    queue_link('one@road-kit.test');
    assert_eq('an hour later', '4', emails);
    assert_eq('fifth today', l_known, ask_for('one@road-kit.test'));
    assert_eq('sixth today', l_known, ask_for('one@road-kit.test'));
    assert_eq('5 a day', '5', emails);
    queue_link('two@road-kit.test');
    assert_eq('others are not affected', '6', emails);
    update email_queue set created_at = systimestamp - interval '25' hour;
    queue_link('one@road-kit.test');
    assert_eq('a day later', '7', emails);
    for s in (select column_value body from table(sys.odcivarchar2list('{}', 'x', '[]', '{"email":" "}'))) loop
      assert_true('bad body ' || s.body, ask(s.body) like '400 %');
    end loop;
  end test_same_answer_for_everyone;

  procedure test_setup_email is
    l_id     number := principal_of('ZZ_EM_ONE');
    l_link   varchar2(100);
    l_status number;
    l_body   clob;
    l_count  number;
  begin
    passkey_api.create_link('ZZ_EM_ONE', hextoraw(rpad('AB', 64, '0')), c_origin);
    queue_link('one@road-kit.test');
    email_api.send_queue;
    assert_eq('state', 'SENT 1', queued('ZZ_EM_ONE'));
    l_link := sent_link;
    assert_true('link in the text', l_link is not null);
    assert_true('link in the HTML', part(2) like '%<a href="' || c_url || '#' || l_link || '">%');
    assert_true('names the app', part(1) like '%Test App account%1 hour%once%did not ask%');
    assert_true('to the person', email_api.test_message like '%' || c_crlf || 'To: <One@road-kit.test>' || c_crlf || '%');
    passkey_api.setup_challenge('{"link":"' || l_link || '"}', l_status, l_body);
    assert_eq('the link works', '200', l_status);
    assert_eq('the earlier link is still there', '2', links_of('ZZ_EM_ONE'));
    select count(*) into l_count from email_queue q
     where principal_id = l_id and instr(json_object(q.* returning varchar2(4000)), l_link) > 0;
    assert_eq('no link in the queue', '0', l_count);
  end test_setup_email;

  procedure test_retry_then_failed is
    l_error email_queue.last_error%type;
    l_wait  number;
  begin
    queue_link('one@road-kit.test');
    email_api.test_on('no answer');
    for i in 1 .. 4 loop
      email_api.send_queue;
      assert_eq('attempt ' || i, case i when 4 then 'FAILED ' else 'QUEUED ' end || i, queued('ZZ_EM_ONE'));
      assert_eq('no link left', '0', links_of('ZZ_EM_ONE'));
      email_api.send_queue;   -- not due yet
      assert_true('waits', queued('ZZ_EM_ONE') like '% ' || i);
      select last_error, round((cast(next_attempt_at as date) - cast(systimestamp as date)) * 1440)
        into l_error, l_wait from email_queue;
      assert_true('error kept', l_error like '%no answer%');
      if i < 4 then
        assert_eq('wait ' || i, case i when 1 then 1 when 2 then 5 else 30 end, l_wait);
      end if;
      make_due;
    end loop;
    queue_link('two@road-kit.test');
    email_api.send_queue;
    email_api.test_on;
    make_due;
    email_api.send_queue;
    assert_eq('works at the second attempt', 'SENT 2', queued('ZZ_EM_TWO'));
    assert_eq('with one link', '1', links_of('ZZ_EM_TWO'));
  end test_retry_then_failed;

  procedure test_daily_limit is
  begin
    set_config('email.daily_limit', '1');
    queue_link('one@road-kit.test');
    queue_link('two@road-kit.test');
    make_due;
    email_api.send_queue;
    email_api.send_queue;
    assert_eq('first', 'SENT 1', queued('ZZ_EM_ONE'));
    assert_eq('second waits', 'QUEUED 0', queued('ZZ_EM_TWO'));
    update email_queue set sent_at = systimestamp - interval '25' hour where state = 'SENT';
    email_api.send_queue;
    assert_eq('a day later', 'SENT 1', queued('ZZ_EM_TWO'));
  end test_daily_limit;

  -- Of a limit of 5, setup links may use 4.
  procedure test_links_leave_room_for_notices is
    l_one   number := principal_of('ZZ_EM_ONE');
    l_two   number := principal_of('ZZ_EM_TWO');
    l_error email_queue.last_error%type;

    function state_of(p_kind in varchar2) return varchar2 is
      l_out varchar2(100);
    begin
      select state || ' ' || attempts into l_out from email_queue where principal_id = l_two and kind = p_kind;
      return l_out;
    end state_of;
  begin
    set_config('email.daily_limit', '5');
    insert into email_queue (kind, principal_id, state, sent_at)
    select 'setup_link', l_one, 'SENT', systimestamp from dual connect by level <= 4;
    queue_link('two@road-kit.test');
    update email_queue set next_attempt_at = systimestamp - interval '1' minute where principal_id = l_two;
    email_api.queue_passkey_added(l_two);
    email_api.send_queue;
    assert_eq('the link waits', 'QUEUED 0', state_of('setup_link'));
    assert_eq('the notice behind it is sent', 'SENT 1', state_of('passkey_added'));
    email_api.queue_passkey_added(l_one);
    email_api.send_queue;
    select max(state) into l_error from email_queue where principal_id = l_one and kind = 'passkey_added';
    assert_eq('the whole limit is used', 'QUEUED', l_error);
    update email_queue set created_at = systimestamp - interval '61' minute where state = 'QUEUED';
    email_api.send_queue;
    assert_eq('the link is given up after an hour', 'FAILED 0', state_of('setup_link'));
    select last_error into l_error from email_queue where principal_id = l_two and kind = 'setup_link';
    assert_true('says why', l_error like 'Not sent within 1 hour%daily limit%');
    assert_eq('with no link made', '0', links_of('ZZ_EM_TWO'));
    select max(state) into l_error from email_queue where principal_id = l_one and kind = 'passkey_added';
    assert_eq('the notice still waits', 'QUEUED', l_error);
    update email_queue set created_at = systimestamp - interval '25' hour where state = 'QUEUED';
    email_api.send_queue;
    select max(state || ' ' || last_error) into l_error from email_queue where principal_id = l_one and kind = 'passkey_added';
    assert_true('until a day has passed', l_error like 'FAILED Not sent within 24 hours%');
  end test_links_leave_room_for_notices;

  -- Adds a passkey with a link, as the browser does.
  procedure add_passkey(p_subject in varchar2) is
    l_link varchar2(43) := passkey_api.new_email_link(principal_of(p_subject));
    l_status number;
    l_body   clob;
    l_out    json_object_t := json_object_t();
    function b64url(p_bytes in raw) return varchar2 is
    begin
      return rtrim(translate(utl_raw.cast_to_varchar2(utl_encode.base64_encode(p_bytes)), '+/' || c_crlf, '-_'), '=');
    end b64url;
  begin
    passkey_api.setup_challenge('{"link":"' || l_link || '"}', l_status, l_body);
    l_out.put('link', l_link);
    l_out.put('credential_id', b64url(dbms_crypto.randombytes(16)));
    l_out.put('client_data_json', b64url(utl_raw.cast_to_raw('{"type":"webauthn.create","challenge":"'
      || json_value(l_body, '$.challenge') || '","origin":"' || c_origin || '"}')));
    l_out.put('authenticator_data', b64url(utl_raw.concat(
      dbms_crypto.hash(utl_raw.cast_to_raw('email.test'), dbms_crypto.hash_sh256), hextoraw('4500000000'))));
    l_out.put('public_key', b64url(utl_raw.concat(
      hextoraw('3059301306072A8648CE3D020106082A8648CE3D03010703420004'), dbms_crypto.randombytes(64))));
    l_out.put('public_key_algorithm', -7);
    assert_eq('passkey added for ' || p_subject, principal_of(p_subject), passkey_api.use_link(l_out.to_clob));
  end add_passkey;

  procedure test_passkey_added is
  begin
    add_passkey('ZZ_EM_NONE');
    assert_eq('no address, no email', '0', emails);
    add_passkey('ZZ_EM_ONE');
    assert_eq('queued', 'QUEUED 0', queued('ZZ_EM_ONE'));
    email_api.send_queue;
    assert_eq('sent', 'SENT 1', queued('ZZ_EM_ONE'));
    assert_true('text', part(1) like '%passkey was added to your Test App account on % UTC.%My passkeys%');
    assert_true('no link', part(2) not like '%href%');
    set_config('email.host', null);
    add_passkey('ZZ_EM_TWO');
    assert_eq('email off, nothing queued', null, queued('ZZ_EM_TWO'));
  end test_passkey_added;

  procedure test_five_notices_a_day is
    l_one number := principal_of('ZZ_EM_ONE');
  begin
    for i in 1 .. 7 loop
      email_api.queue_passkey_added(l_one);
    end loop;
    assert_eq('five', '5', emails);
    queue_link('one@road-kit.test');
    assert_eq('a link is not a notice', '6', emails);
    email_api.queue_passkey_added(principal_of('ZZ_EM_TWO'));
    assert_eq('others are not affected', '7', emails);
    update email_queue set created_at = systimestamp - interval '25' hour;
    email_api.queue_passkey_added(l_one);
    assert_eq('a day later', '8', emails);
  end test_five_notices_a_day;

  procedure test_headers_cannot_be_added is
    l_line    varchar2(32767);
    l_message varchar2(32767);
    l_from    varchar2(4000);
    l_at      number := 1;
    l_reply   varchar2(4000);
    c_name    constant varchar2(200 char) := 'Café "Zoë" <x>' || c_crlf || 'Bcc: evil@evil.test' || c_crlf || c_crlf || unistr('\D83D\DE00') || ' & a name long enough to need three parts';
  begin
    set_config('email.sender_name', c_name);
    l_reply := email_api.send_test('one@road-kit.test');
    l_message := email_api.test_message;
    assert_eq('all ASCII', lengthb(l_message), length(l_message));
    while l_at <= length(l_message) loop
      l_line := substr(l_message, l_at, instr(l_message, c_crlf, l_at) - l_at);
      assert_true('line length', nvl(length(l_line), 0) <= 100);
      assert_true('no lone line break', nvl(instr(l_line, chr(10)), 0) + nvl(instr(l_line, chr(13)), 0) = 0);
      assert_true('no added header', nvl(lower(l_line), 'x') not like 'bcc%');
      l_at := instr(l_message, c_crlf, l_at) + 2;
    end loop;
    l_from := regexp_substr(l_message, 'From: ([^<]*)<signin@email\.test>', 1, 1, null, 1);
    l_line := null;
    for i in 1 .. regexp_count(l_from, '=\?UTF-8\?B\?') loop
      l_line := l_line || utl_i18n.raw_to_char(utl_encode.base64_decode(utl_raw.cast_to_raw(
                  regexp_substr(l_from, '=\?UTF-8\?B\?([^?]+)\?=', 1, i, null, 1))), 'AL32UTF8');
    end loop;
    assert_eq('the name survives, on one line', regexp_replace(c_name, '[[:cntrl:]]+', ' '), l_line);
    assert_true('escaped in HTML', part(2) like '%&lt;x&gt;%' and part(2) not like '%<x>%');
    for s in (select column_value email from table(sys.odcivarchar2list('a@b.test' || c_crlf || 'Bcc: c@d.test',
                'a@b.test' || chr(10), 'a@b.test,c@d.test', '<a@b.test>', 'a b@c.test', 'a@b'))) loop
      begin
        l_reply := email_api.send_test(s.email);
        l_reply := 'sent';
      exception
        when others then l_reply := sqlerrm;
      end;
      assert_true('refused ' || s.email, l_reply like '%no valid email address%');
    end loop;
  end test_headers_cannot_be_added;

  -- OCI adds its own unsubscribe link to an email that has no https address in this header.
  procedure test_unsubscribe_header is
    l_reply varchar2(4000);
  begin
    queue_link('one@road-kit.test');
    email_api.send_queue;
    for i in 1 .. 2 loop
      assert_eq('one header', '1', regexp_count(email_api.test_message, 'list-unsubscribe', 1, 'i'));
      assert_true('names the page and nothing else', instr(email_api.test_message,
        c_crlf || 'List-Unsubscribe: <https://email.test/ords/some_api/jwt-auth/emails>' || c_crlf) > 0);
      l_reply := email_api.send_test('two@road-kit.test');
    end loop;
    update jwt_scaffold_config set jwk_url = 'https://ords.test/ords/x>' || c_crlf || 'Bcc: evil@evil.test/jwt-auth/jwks.json';
    assert_true('an address that would add a header', email_api.not_ready like 'email.setup_url%');
  end test_unsubscribe_header;

  procedure test_about_page is
  begin
    set_config('email.sender_name', 'A <b>"bold" & new</b> app');
    set_config('email.host', null);
    assert_true('off', not email_api.is_on);
    assert_true('page', email_api.about_page like '%lang="en-GB"%no mailing list%ignore the email%');
    assert_true('name escaped', email_api.about_page like '%<p>A &lt;b&gt;%&amp; new&lt;/b&gt; app sends%'
                                and email_api.about_page not like '%<b>%');
    set_config('email.sender_name', null);
    assert_true('no name', email_api.about_page like '%<p>This app sends%');
  end test_about_page;

  procedure test_old_rows_go is
  begin
    queue_link('one@road-kit.test');
    queue_link('two@road-kit.test');
    update email_queue set created_at = systimestamp - interval '25' hour
     where principal_id = (select principal_id from road_principals where subject = 'ZZ_EM_ONE' and issuer = g_issuer);
    update email_queue set state = 'SENT', created_at = systimestamp - interval '8' day
     where principal_id = (select principal_id from road_principals where subject = 'ZZ_EM_TWO' and issuer = g_issuer);
    email_api.send_queue;
    assert_eq('waited too long', 'FAILED 0', queued('ZZ_EM_ONE'));
    assert_eq('a week old', null, queued('ZZ_EM_TWO'));
  end test_old_rows_go;

  -- With the test mode off, as in the real job. The address is refused before any connection.
  procedure test_test_addresses_get_nothing is
    l_reply varchar2(4000);
  begin
    email_api.test_off;
    for s in (select column_value email from table(sys.odcivarchar2list('one@road-kit.test', 'a@test.invalid',
                'a@example.com', 'a@mail.Example.org'))) loop
      begin
        l_reply := email_api.send_test(s.email);
      exception
        when others then l_reply := sqlerrm;
      end;
      assert_true(s.email, l_reply like '%reserved for tests%');
    end loop;
  end test_test_addresses_get_nothing;

  ------------------------------------------------------------------------------------------- running

  procedure run(p_name in varchar2) is
  begin
    savepoint email_test;
    fixtures;
    case p_name
      when 'test_on_only_when_ready'         then test_on_only_when_ready;
      when 'test_same_answer_for_everyone'   then test_same_answer_for_everyone;
      when 'test_setup_email'                then test_setup_email;
      when 'test_retry_then_failed'          then test_retry_then_failed;
      when 'test_daily_limit'                then test_daily_limit;
      when 'test_links_leave_room_for_notices' then test_links_leave_room_for_notices;
      when 'test_passkey_added'              then test_passkey_added;
      when 'test_five_notices_a_day'         then test_five_notices_a_day;
      when 'test_headers_cannot_be_added'    then test_headers_cannot_be_added;
      when 'test_unsubscribe_header'         then test_unsubscribe_header;
      when 'test_about_page'                 then test_about_page;
      when 'test_old_rows_go'                then test_old_rows_go;
      when 'test_test_addresses_get_nothing' then test_test_addresses_get_nothing;
    end case;
    rollback to savepoint email_test;
    email_api.test_off;
    dbms_output.put_line('PASS ' || p_name);
    g_pass := g_pass + 1;
  exception
    when others then
      rollback to savepoint email_test;
      email_api.test_off;
      dbms_output.put_line('FAIL ' || p_name || ': ' || sqlerrm);
      g_fail := g_fail + 1;
  end run;

  procedure run_all is
  begin
    execute immediate 'alter session disable parallel dml';
    road_ctx_pkg.end_request;
    g_pass := 0;
    g_fail := 0;
    for t in (select column_value name from table(sys.odcivarchar2list(
                'test_on_only_when_ready', 'test_same_answer_for_everyone', 'test_setup_email',
                'test_retry_then_failed', 'test_daily_limit',
                'test_links_leave_room_for_notices', 'test_passkey_added', 'test_five_notices_a_day',
                'test_headers_cannot_be_added', 'test_unsubscribe_header', 'test_about_page', 'test_old_rows_go', 'test_test_addresses_get_nothing'))) loop
      run(t.name);
    end loop;
    dbms_output.put_line('email_api_test: ' || g_pass || ' passed, ' || g_fail || ' failed');
    if g_fail > 0 then
      raise_application_error(-20000, g_fail || ' email_api test(s) failed');
    end if;
  end run_all;

end email_api_test;
/
