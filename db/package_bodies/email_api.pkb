create or replace package body email_api as

  c_error         constant number := -20001;
  c_setup_link    constant varchar2(20) := 'setup_link';
  c_passkey_added constant varchar2(20) := 'passkey_added';
  c_links_an_hour constant pls_integer := 3;
  c_links_a_day   constant pls_integer := 5;
  c_links_share   constant number := 0.8;
  c_notices_a_day constant pls_integer := 5;
  c_max_attempts  constant pls_integer := 4;
  c_batch         constant pls_integer := 10;
  c_timeout_secs  constant pls_integer := 20;
  c_crlf          constant varchar2(2) := chr(13) || chr(10);

  -- See test_on. They belong to one session.
  g_testing       boolean := false;
  g_test_error    varchar2(500);
  g_test_message  varchar2(32767);

  ------------------------------------------------------------------------------------------ settings

  function setting(p_key in varchar2) return varchar2 is
    l_value road_config.config_value%type;
  begin
    select max(config_value) into l_value from road_config where config_key = p_key;
    return trim(l_value);
  end setting;

  function daily_limit return number is
    l_value number := to_number(setting('email.daily_limit') default null on conversion error);
  begin
    return case when l_value between 1 and 99 then trunc(l_value) else 50 end;
  end daily_limit;

  -- One plain address. Anything else, a line break above all, is refused.
  function is_address(p_text in varchar2) return boolean is
  begin
    return length(p_text) <= 254
       and not regexp_like(p_text, '[[:cntrl:][:space:]]')
       and regexp_like(p_text, '^[A-Za-z0-9._%+''-]+@[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+$');
  end is_address;

  -- The address of the public page about these emails: on the origin of email.setup_url, beside the
  -- other /jwt-auth/ routes. Null unless it is a plain https address, so it is safe in a header.
  function about_url return varchar2 is
    l_jwk_url jwt_scaffold_config.jwk_url%type;
    l_url     varchar2(8000 char);
  begin
    select max(jwk_url) into l_jwk_url from jwt_scaffold_config where config_id = 1;
    l_url := regexp_substr(setting('email.setup_url'), '^https://[^/]+')
          || regexp_substr(l_jwk_url, '^https?://[^/]+(/.+/jwt-auth/)', 1, 1, null, 1) || 'emails';
    return case when length(l_url) <= 900
                 and not regexp_like(l_url, '[[:cntrl:][:space:]]')
                 and regexp_like(l_url, '^https://[A-Za-z0-9.:-]+/[A-Za-z0-9/._~-]+/jwt-auth/emails$') then l_url end;
  end about_url;

  function not_ready return varchar2 is
    l_url   varchar2(4000 char) := setting('email.setup_url');
    l_name  varchar2(4000 char) := upper(setting('email.credential'));
    l_count number;
  begin
    if passkey_api.domain is null then
      return 'passkeys are off: passkey.domain is not set';
    elsif setting('email.host') is null then
      return 'email.host is not set';
    elsif to_number(setting('email.port') default null on conversion error) is null then
      return 'email.port is not a number';
    elsif is_address(setting('email.sender')) is null or not is_address(setting('email.sender')) then
      return 'email.sender is not an email address';
    elsif setting('email.sender_name') is null then
      return 'email.sender_name is not set';
    elsif l_url is null or regexp_like(l_url, '[#[:space:]]')
          or not passkey_api.origin_allowed(regexp_substr(l_url, '^https?://[^/]+')) then
      return 'email.setup_url is not on an address in passkey.origins';
    elsif about_url is null then
      return 'email.setup_url is not an https address';
    elsif l_name is null then
      return 'email.credential is not set';
    end if;
    select count(*) into l_count from user_credentials where credential_name = l_name and enabled = 'TRUE';
    if l_count = 0 and not g_testing then
      return 'there is no credential ' || l_name || ': run bin/set-mail-credential.sh';
    end if;
    return null;
  end not_ready;

  function is_on return boolean is
  begin
    return not_ready is null;
  end is_on;

  ------------------------------------------------------------------------------------------- message

  function to_base64(p_text in varchar2) return varchar2 is
  begin
    return utl_raw.cast_to_varchar2(utl_encode.base64_encode(utl_i18n.string_to_raw(p_text, 'AL32UTF8')));
  end to_base64;

  -- Text for a header. Anything but plain letters, digits, spaces, _ and - is encoded (RFC 2047),
  -- so a line break or a quote in a name can never add a header. Each encoded part holds whole
  -- characters and at most 45 bytes, because a part may not be longer than 75 characters.
  function header_text(p_text in varchar2) return varchar2 is
    l_text  varchar2(4000 char) := trim(regexp_replace(p_text, '[[:cntrl:]]+', ' '));
    l_part  varchar2(200);
    l_char  varchar2(4 char);
    l_out   varchar2(32767);

    procedure add_part is
    begin
      l_out := l_out || case when l_out is not null then c_crlf || ' ' end
               || '=?UTF-8?B?' || replace(to_base64(l_part), c_crlf) || '?=';
      l_part := null;
    end add_part;
  begin
    if regexp_like(l_text, '^[A-Za-z0-9 _-]{1,60}$') then
      return l_text;
    end if;
    for i in 1 .. nvl(length(l_text), 0) loop
      l_char := substr(l_text, i, 1);
      if nvl(lengthb(l_part), 0) + lengthb(l_char) > 45 then
        add_part;
      end if;
      l_part := l_part || l_char;
    end loop;
    if l_part is not null then
      add_part;
    end if;
    return l_out;
  end header_text;

  -- Plain text and the same in HTML. A line of p_text that is p_link becomes a link. Both parts are
  -- base64, so no mail server can change or wrap the link.
  function build(p_to in varchar2, p_subject in varchar2, p_text in varchar2, p_link in varchar2) return varchar2 is
    l_sender   varchar2(254) := setting('email.sender');
    l_boundary varchar2(60) := 'road-' || lower(rawtohex(dbms_crypto.randombytes(16)));
    l_html     varchar2(32767);

    function part(p_type in varchar2, p_body in varchar2) return varchar2 is
    begin
      return '--' || l_boundary || c_crlf
          || 'Content-Type: ' || p_type || '; charset=UTF-8' || c_crlf
          || 'Content-Transfer-Encoding: base64' || c_crlf || c_crlf
          || to_base64(p_body) || c_crlf;
    end part;
  begin
    l_html := dbms_xmlgen.convert(p_text);
    if p_link is not null then
      l_html := replace(l_html, dbms_xmlgen.convert(p_link),
                  '<a href="' || dbms_xmlgen.convert(p_link) || '">' || dbms_xmlgen.convert(p_link) || '</a>');
    end if;
    l_html := '<!DOCTYPE html><html lang="en-GB"><body style="font-family:sans-serif;font-size:16px;line-height:1.5"><p>'
           || replace(l_html, chr(10) || chr(10), '</p>' || chr(10) || '<p>') || '</p></body></html>';
    return 'Date: ' || to_char(sys_extract_utc(systimestamp), 'Dy, DD Mon YYYY HH24:MI:SS', 'NLS_DATE_LANGUAGE=ENGLISH') || ' +0000' || c_crlf
        || 'From: ' || header_text(setting('email.sender_name')) || ' <' || l_sender || '>' || c_crlf
        || 'To: <' || p_to || '>' || c_crlf
        || 'Subject: ' || header_text(p_subject) || c_crlf
        || 'Message-ID: <' || lower(rawtohex(dbms_crypto.randombytes(16))) || substr(l_sender, instr(l_sender, '@')) || '>' || c_crlf
        || 'Auto-Submitted: auto-generated' || c_crlf
        -- On one line, which may hold 998 characters. There is no List-Unsubscribe-Post header, because
        -- that would promise that one click unsubscribes.
        || 'List-Unsubscribe: <' || about_url || '>' || c_crlf
        || 'MIME-Version: 1.0' || c_crlf
        || 'Content-Type: multipart/alternative; boundary="' || l_boundary || '"' || c_crlf || c_crlf
        || part('text/plain', replace(p_text, chr(10), c_crlf))
        || part('text/html', l_html)
        || '--' || l_boundary || '--' || c_crlf;
  end build;

  ------------------------------------------------------------------------------------------- sending

  -- Sends one email and returns the mail server's answer. Raises an error if it was not accepted.
  function deliver(p_to in varchar2, p_subject in varchar2, p_text in varchar2, p_link in varchar2 default null)
    return varchar2 is
    l_conn    utl_smtp.connection;
    l_reply   utl_smtp.reply;
    l_sender  varchar2(254) := setting('email.sender');
    l_domain  varchar2(254) := substr(l_sender, instr(l_sender, '@') + 1);
    l_missing varchar2(4000);
    l_message varchar2(32767);
  begin
    if is_address(p_to) is null or not is_address(p_to) then
      raise_application_error(c_error, 'The person has no valid email address');
    end if;
    if not g_testing
       and regexp_like(p_to, '[@.](test|invalid|example|localhost|example\.(com|net|org))$', 'i') then
      raise_application_error(c_error, 'Not sent: the address is in a domain reserved for tests');
    end if;
    l_missing := not_ready;
    if l_missing is not null then
      raise_application_error(c_error, 'Email is off: ' || l_missing);
    end if;
    l_message := build(p_to, p_subject, p_text, p_link);

    if g_testing then
      g_test_message := l_message;
      if g_test_error is not null then
        raise_application_error(c_error, g_test_error);
      end if;
      return '250 test';
    end if;

    begin
      l_conn := utl_smtp.open_connection(setting('email.host'), to_number(setting('email.port')),
                                         tx_timeout => c_timeout_secs);
      utl_smtp.ehlo(l_conn, l_domain);
      utl_smtp.starttls(l_conn);
      utl_smtp.ehlo(l_conn, l_domain);
      -- The connection is encrypted by now, so PLAIN does not show the password.
      utl_smtp.set_credential(l_conn, setting('email.credential'), schemes => 'PLAIN');
      utl_smtp.mail(l_conn, l_sender);
      utl_smtp.rcpt(l_conn, p_to);
      utl_smtp.open_data(l_conn);
      utl_smtp.write_data(l_conn, l_message);
      l_reply := utl_smtp.close_data(l_conn);
    exception
      when others then
        begin
          utl_smtp.close_connection(l_conn);
        exception
          when others then null;   -- the first error is the one to report
        end;
        raise;
    end;
    begin
      utl_smtp.quit(l_conn);
    exception
      when others then null;   -- the server has already accepted or refused the email
    end;
    if l_reply.code is null or l_reply.code not between 200 and 299 then
      raise_application_error(c_error, 'The mail server answered ' || l_reply.code || ' ' || l_reply.text);
    end if;
    return l_reply.code || ' ' || l_reply.text;
  end deliver;

  function setup_text(p_app in varchar2, p_link in varchar2) return varchar2 is
  begin
    return 'Hello,' || chr(10) || chr(10)
      || 'Someone asked for a link to set up or recover your ' || p_app || ' account. If it was you, open this link and create a passkey:' || chr(10) || chr(10)
      || p_link || chr(10) || chr(10)
      || 'The link lasts 1 hour and works once.' || chr(10) || chr(10)
      || 'If you did not ask for it, ignore this email. Nothing changes unless someone uses the link, so do not pass it on.';
  end setup_text;

  function added_text(p_app in varchar2, p_when in timestamp with time zone) return varchar2 is
  begin
    return 'Hello,' || chr(10) || chr(10)
      || 'A passkey was added to your ' || p_app || ' account on '
      || to_char(sys_extract_utc(p_when), 'FMDD Month YYYY "at" FMHH24:MI', 'NLS_DATE_LANGUAGE=ENGLISH') || ' UTC. It can be used to sign in as you.' || chr(10) || chr(10)
      || 'If you added it, you do not need to do anything.' || chr(10) || chr(10)
      || 'If you did not, sign in to ' || p_app || ', open My passkeys and remove it. If you cannot sign in, contact whoever runs ' || p_app || '.';
  end added_text;

  procedure send_one(p_email_id in number) is
    l_row   email_queue%rowtype;
    l_to    road_principals.email%type;
    l_app   varchar2(4000 char) := setting('email.sender_name');
    l_link  varchar2(4000);
    l_reply varchar2(4000);
  begin
    select * into l_row from email_queue where email_id = p_email_id;
    select trim(email) into l_to from road_principals where principal_id = l_row.principal_id;
    if l_row.kind = c_setup_link then
      l_link := setting('email.setup_url') || '#' || passkey_api.new_email_link(l_row.principal_id);
      l_reply := deliver(l_to, 'Set up a passkey for ' || l_app, setup_text(l_app, l_link), l_link);
    else
      l_reply := deliver(l_to, 'A passkey was added to your ' || l_app || ' account', added_text(l_app, l_row.created_at));
    end if;
  end send_one;

  function send_test(p_to in varchar2) return varchar2 is
  begin
    return deliver(p_to, 'Test email from ' || setting('email.sender_name'),
      'Hello,' || chr(10) || chr(10) || 'This is a test email from ' || setting('email.sender_name')
      || '. If you can read it, the app can send email.');
  end send_test;

  --------------------------------------------------------------------------------------------- queue

  procedure save is
  begin
    if not g_testing then
      commit;
    end if;
  end save;

  -- Claims the email that has waited longest, or returns null. Without p_links it passes over setup
  -- links. The attempt is counted and saved before sending starts, so a session that dies while sending
  -- cannot try for ever.
  function claim(p_links in boolean) return number is
    l_links varchar2(1) := case when p_links then 'Y' else 'N' end;
    cursor c_due is
      select email_id, attempts from email_queue
       where state = 'QUEUED' and next_attempt_at <= systimestamp
         and (l_links = 'Y' or kind != c_setup_link)
       order by next_attempt_at, email_id
         for update skip locked;
    l_due c_due%rowtype;
  begin
    open c_due;
    fetch c_due into l_due;
    close c_due;
    if l_due.email_id is not null then
      update email_queue
         set attempts = attempts + 1,
             next_attempt_at = systimestamp + numtodsinterval(
               case l_due.attempts when 0 then 1 when 1 then 5 else 30 end, 'MINUTE')
       where email_id = l_due.email_id;
    end if;
    save;
    return l_due.email_id;
  end claim;

  procedure send_queue is
    l_id    number;
    l_sent  number;
    l_links number;
    l_error varchar2(500 char);
  begin
    if not g_testing then
      execute immediate 'alter session disable parallel dml';   -- ORA-12838 otherwise
    end if;
    delete from email_queue where created_at < systimestamp - interval '7' day;
    update email_queue
       set state = 'FAILED',
           last_error = nvl(last_error, 'Not sent within ' || case kind when c_setup_link then '1 hour' else '24 hours' end
                                        || ': the daily limit was reached, or email was off')
     where state = 'QUEUED'
       and created_at < systimestamp - case kind when c_setup_link then interval '1' hour else interval '24' hour end;
    save;
    if not is_on then
      return;   -- the emails wait: a setup link for 1 hour, a notice for 24
    end if;

    for i in 1 .. c_batch loop
      select count(*), count(case when kind = c_setup_link then 1 end) into l_sent, l_links
        from email_queue where sent_at > systimestamp - interval '24' hour;
      exit when l_sent >= daily_limit;
      l_id := claim(p_links => l_links < greatest(1, floor(daily_limit * c_links_share)));
      exit when l_id is null;
      savepoint email_send_one;
      begin
        send_one(l_id);
        update email_queue set state = 'SENT', sent_at = systimestamp, last_error = null where email_id = l_id;
      exception
        when others then
          l_error := substr(regexp_replace(sqlerrm, '[[:cntrl:]]+', ' '), 1, 500);
          -- Takes back the link too, so one that was never sent does not exist.
          rollback to savepoint email_send_one;
          update email_queue
             set state = case when attempts >= c_max_attempts then 'FAILED' else 'QUEUED' end,
                 last_error = l_error
           where email_id = l_id;
      end;
      save;
    end loop;
  end send_queue;

  procedure queue_passkey_added(p_principal_id in number) is
    l_email    road_principals.email%type;
    l_count    number;
    l_status   number;
    l_response clob;
  begin
    if is_on then
      -- The lock makes passkeys added at the same moment take turns, so that they cannot pass the limit.
      select trim(email) into l_email from road_principals where principal_id = p_principal_id for update;
      select count(*) into l_count
        from email_queue
       where principal_id = p_principal_id and kind = c_passkey_added
         and created_at > systimestamp - interval '24' hour;
      if l_email is not null and l_count < c_notices_a_day then
        insert into email_queue (kind, principal_id) values (c_passkey_added, p_principal_id);
      end if;
    end if;
  exception
    when others then
      -- The passkey matters more than the notice. The error goes to error_log.
      error_api.handle_unknown(sqlerrm, dbms_utility.format_error_backtrace,
                               'email.queue_passkey_added', l_status, l_response);
  end queue_passkey_added;

  procedure request_setup_link(p_body in clob, p_status out number, p_response out clob) is
    l_email  varchar2(4000);
    l_id     number;
    l_count  number;
    l_hour   number;
  begin
    if passkey_api.domain is null then
      p_status := 403;
      p_response := json_object('error' value 'passkeys_off',
                                'error_description' value 'Passkeys are not enabled for this app');
      return;
    elsif not is_on then
      p_status := 403;
      p_response := json_object('error' value 'email_off',
                                'error_description' value 'This app does not send email');
      return;
    end if;

    begin
      if dbms_lob.getlength(p_body) <= 2000 then
        l_email := trim(json_object_t.parse(p_body).get_string('email'));
      end if;
    exception
      when others then
        l_email := null;
    end;
    if l_email is null then
      p_status := 400;
      p_response := json_object('error' value 'bad_request',
                                'error_description' value 'The body must be {"email": "..."}');
      return;
    end if;

    -- max gives null when nobody matches. Two matches cannot be told apart, so they get nothing.
    select max(principal_id), count(*) into l_id, l_count
      from road_principals p
     where lower(trim(email)) = lower(l_email)
       and status = 'ACTIVE'
       and issuer = (select issuer from user_ords_jwt_profile)
       and not exists (select 1 from road_agents a where a.principal_id = p.principal_id);
    if l_count = 1 then
      -- The lock stops two requests at once from both being the third. It does not wait, because the wait
      -- would show that the address is known. When the row is locked, a request for this person is
      -- already being handled, so nothing is queued.
      for p in (select principal_id from road_principals where principal_id = l_id for update skip locked) loop
        select count(*), count(case when created_at > systimestamp - interval '1' hour then 1 end) into l_count, l_hour
          from email_queue
         where principal_id = p.principal_id and kind = c_setup_link
           and created_at > systimestamp - interval '24' hour;
        if l_hour < c_links_an_hour and l_count < c_links_a_day then
          insert into email_queue (kind, principal_id) values (c_setup_link, p.principal_id);
        end if;
      end loop;
    end if;
    p_status := 200;
    p_response := json_object('message' value 'If an account has this address, a link is on its way to it.');
  end request_setup_link;

  function about_page return varchar2 is
    l_app varchar2(32767) := dbms_xmlgen.convert(nvl(setting('email.sender_name'), 'This app'));
  begin
    return '<!DOCTYPE html>
<html lang="en-GB">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Emails from ' || l_app || '</title>
</head>
<body style="font-family:sans-serif;font-size:16px;line-height:1.5;max-width:36em;margin:2em auto;padding:0 1em">
<h1>Emails from ' || l_app || '</h1>
<p>' || l_app || ' sends an email only when someone asks for a link to set up or recover an account, or when a passkey is added to an account.</p>
<p>There is no mailing list, so there is nothing to unsubscribe from.</p>
<p>If you did not ask for a link, you can ignore the email.</p>
</body>
</html>';
  end about_page;

  --------------------------------------------------------------------------------------------- tests

  procedure test_on(p_error in varchar2 default null) is
  begin
    g_testing := true;
    g_test_error := p_error;
    g_test_message := null;
  end test_on;

  procedure test_off is
  begin
    g_testing := false;
    g_test_error := null;
    g_test_message := null;
  end test_off;

  function test_message return varchar2 is
  begin
    return g_test_message;
  end test_message;

end email_api;
/
