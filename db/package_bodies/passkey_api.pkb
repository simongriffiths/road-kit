create or replace package body passkey_api as

  c_bad_request      constant number := -20001;
  c_not_found        constant number := -20004;
  c_forbidden        constant number := -20403;

  -- Raised inside this package only, with the reason as its message. Never reaches a caller.
  c_refused          constant number := -20091;
  e_refused          exception;
  pragma exception_init(e_refused, -20091);

  c_for_signin       constant varchar2(10) := 'signin';
  c_for_create       constant varchar2(10) := 'create';
  c_for_confirm      constant varchar2(10) := 'confirm';
  c_challenge_secs   constant pls_integer := 300;
  c_max_body         constant pls_integer := 20000;
  c_max_credential   constant pls_integer := 1364;
  c_max_passkeys     constant pls_integer := 10;
  c_refusals_hour    constant pls_integer := 20;
  c_refusals_day     constant pls_integer := 100;
  c_es256            constant pls_integer := -7;

  -- How every P-256 public key starts in SPKI DER form. The 64 bytes of the key itself follow.
  c_p256             constant raw(27) := hextoraw('3059301306072A8648CE3D020106082A8648CE3D03010703420004');

  ------------------------------------------------------------------------------------------- helpers

  function setting(p_key in varchar2) return varchar2 is
    l_value road_config.config_value%type;
  begin
    select max(config_value) into l_value from road_config where config_key = p_key;
    return trim(l_value);
  end setting;

  function domain return varchar2 is
  begin
    return lower(setting('passkey.domain'));
  end domain;

  procedure refuse(p_reason in varchar2) is
  begin
    raise_application_error(c_refused, p_reason);
  end refuse;

  -- A comparison with a missing value is null, which counts as a failure.
  procedure need(p_ok in boolean, p_reason in varchar2) is
  begin
    if p_ok is null or not p_ok then
      refuse(p_reason);
    end if;
  end need;

  function reason_in(p_sqlerrm in varchar2) return varchar2 is
  begin
    return regexp_substr(p_sqlerrm, 'ORA-20091: ([a-z_]+)', 1, 1, null, 1);
  end reason_in;

  -- Keeps the real reason for a public refusal. Autonomous (road_decision_api), so it outlives the
  -- rollback. There is no caller to name, so the person, when known, goes in record_ids.
  -- Above the limits it writes nothing, except one row an hour that says so. It takes no lock, so calls
  -- at the same moment can go a few rows over. The count reads only the last day's refusals, through the
  -- index road_decisions_passkey_refused_ix: its where clause must match the index.
  procedure record_refusal(p_action in varchar2, p_reason in varchar2, p_principal_id in number) is
    l_outcome json;
    l_hour    number;
    l_day     number;
    l_said    number;
  begin
    select count(case when action_id != c_limit and decided_at > systimestamp - interval '1' hour then 1 end),
           count(case when action_id != c_limit then 1 end),
           count(case when action_id = c_limit and decided_at > systimestamp - interval '1' hour then 1 end)
      into l_hour, l_day, l_said
      from road_decisions
     where case when principal_id is null
                 and action_id in ('passkeys.signin', 'passkeys.setup', 'passkeys.limit')
                then sys_extract_utc(decided_at) end > sys_extract_utc(systimestamp) - interval '24' hour;
    if l_hour >= c_refusals_hour or l_day >= c_refusals_day then
      if l_said = 0 then
        l_outcome := road_surface_api.reject(
          p_action_id  => c_limit,
          p_rejections => road_decision_api.rejection('NOT_ALL_RECORDED',
                            'The limit of ' || c_refusals_hour || ' refusals an hour or ' || c_refusals_day
                            || ' in 24 hours was reached. Later ones are not recorded.', false));
      end if;
      return;
    end if;
    l_outcome := road_surface_api.reject(
      p_action_id  => p_action,
      p_rejections => road_decision_api.rejection(upper(p_reason), 'Refused: ' || p_reason, false),
      p_record_ids => case when p_principal_id is not null then json('[' || p_principal_id || ']') end);
  end record_refusal;

  function parsed(p_json in clob) return json_object_t is
  begin
    need(dbms_lob.getlength(p_json) between 2 and c_max_body, 'bad_request');
    return json_object_t.parse(p_json);
  exception
    when e_refused then
      raise;
    when others then
      refuse('bad_request');
  end parsed;

  function to_b64url(p_bytes in raw) return varchar2 is
  begin
    return rtrim(translate(utl_raw.cast_to_varchar2(utl_encode.base64_encode(p_bytes)),
                           '+/' || chr(13) || chr(10), '-_'), '=');
  end to_b64url;

  function from_b64url(p_text in varchar2) return raw is
  begin
    need(regexp_like(p_text, '^[A-Za-z0-9_-]+$') and mod(length(p_text), 4) != 1, 'bad_request');
    return utl_encode.base64_decode(utl_raw.cast_to_raw(
             translate(p_text, '-_', '+/') || rpad('=', mod(4 - mod(length(p_text), 4), 4), '=')));
  end from_b64url;

  function sha256(p_bytes in raw) return raw is
  begin
    return dbms_crypto.hash(p_bytes, dbms_crypto.hash_sh256);
  end sha256;

  function text_bytes(p_text in varchar2) return raw is
  begin
    return utl_i18n.string_to_raw(p_text, 'AL32UTF8');
  end text_bytes;

  function origin_allowed(p_origin in varchar2) return boolean is
    l_origins varchar2(4000 char) := setting('passkey.origins');
  begin
    for i in 1 .. nvl(regexp_count(l_origins, '[^,]+'), 0) loop
      if trim(regexp_substr(l_origins, '[^,]+', 1, i)) = p_origin then
        return true;
      end if;
    end loop;
    return false;
  end origin_allowed;

  ---------------------------------------------------------------------------------------- challenges

  function make_challenge(p_purpose in varchar2, p_principal_id in number) return varchar2 is
    l_challenge raw(32) := dbms_crypto.randombytes(32);
  begin
    delete from passkey_challenges where expires_at < systimestamp;
    insert into passkey_challenges (challenge, purpose, principal_id, expires_at)
    values (l_challenge, p_purpose, p_principal_id, systimestamp + numtodsinterval(c_challenge_secs, 'SECOND'));
    return to_b64url(l_challenge);
  end make_challenge;

  -- What navigator.credentials.create needs. exclude lists the passkeys the person already has, so a
  -- device that holds one of them refuses to make a second.
  function creation_options(p_principal_id in number) return json_object_t is
    l_person    road_principals%rowtype;
    l_options   json_object_t := json_object_t();
    l_user      json_object_t := json_object_t();
    l_exclude   json_array_t  := json_array_t();
  begin
    select * into l_person from road_principals where principal_id = p_principal_id;
    -- A device replaces a passkey that has the same domain and user id. Apps that share a domain
    -- must not replace each other's, so the id comes from the issuer, which is different for each
    -- app, and not from principal_id, which is not.
    l_user.put('id', to_b64url(sha256(text_bytes(l_person.issuer || '|' || l_person.subject))));
    l_user.put('name', nvl(l_person.email, l_person.subject));
    l_user.put('display_name', nvl(l_person.display_name, l_person.subject));
    for c in (select credential_id from passkey_credentials where principal_id = p_principal_id) loop
      l_exclude.append(c.credential_id);
    end loop;
    l_options.put('challenge', make_challenge(c_for_create, p_principal_id));
    l_options.put('domain', domain);
    l_options.put('user', l_user);
    l_options.put('exclude', l_exclude);
    l_options.put('expires_in', c_challenge_secs);
    return l_options;
  end creation_options;

  ------------------------------------------------------------------------------------------- checks

  -- The checks that creating a passkey, signing in and confirming have in common. It locks the challenge until
  -- the transaction ends and then deletes it, so two requests cannot both use one challenge. When
  -- anything later is refused, the caller's rollback puts the challenge back.
  procedure check_response(
    p_request      in  json_object_t,
    p_purpose      in  varchar2,
    p_principal_id in  number,
    p_client_data  out raw,
    p_auth_data    out raw
  ) is
    l_client json_object_t;
    l_bytes  raw(20000);
    l_row    passkey_challenges%rowtype;
    l_flags  pls_integer;

    -- Bytes that are not UTF-8 text are a bad request like any other.
    function as_text(p_bytes in raw) return varchar2 is
    begin
      return utl_i18n.raw_to_char(p_bytes, 'AL32UTF8');
    exception
      when others then
        refuse('bad_request');
    end as_text;
  begin
    need(domain is not null, 'passkeys_off');

    -- These bytes are signed, so they are kept exactly as the browser made them. Only a copy is parsed.
    p_client_data := from_b64url(p_request.get_string('client_data_json'));
    l_client := parsed(as_text(p_client_data));

    l_bytes := from_b64url(l_client.get_string('challenge'));
    need(utl_raw.length(l_bytes) = 32, 'challenge');
    begin
      select * into l_row from passkey_challenges where challenge = l_bytes for update;
    exception
      when no_data_found then
        refuse('challenge');   -- never made, already used, or expired and deleted
    end;
    need(l_row.purpose = p_purpose, 'purpose');
    need(l_row.expires_at > systimestamp, 'challenge_expired');
    if p_purpose in (c_for_create, c_for_confirm) then
      need(l_row.principal_id = p_principal_id, 'challenge_owner');
    end if;

    need(l_client.get_string('type') = case p_purpose when c_for_create then 'webauthn.create'
                                                      else 'webauthn.get' end, 'type');
    need(origin_allowed(l_client.get_string('origin')), 'origin');
    if l_client.has('crossOrigin') then
      need(l_client.get('crossOrigin').to_string() = 'false', 'cross_origin');
    end if;

    -- Authenticator data: 32 bytes of SHA-256(domain), 1 byte of flags, a 4-byte counter, then optional parts.
    p_auth_data := from_b64url(p_request.get_string('authenticator_data'));
    need(utl_raw.length(p_auth_data) >= 37, 'bad_request');
    need(utl_raw.substr(p_auth_data, 1, 32) = sha256(text_bytes(domain)), 'domain');
    l_flags := to_number(rawtohex(utl_raw.substr(p_auth_data, 33, 1)), 'XX');
    need(bitand(l_flags, 1) = 1, 'user_present');
    need(bitand(l_flags, 4) = 4, 'user_verified');

    delete from passkey_challenges where challenge = l_row.challenge;
  end check_response;

  -- A malformed signature can raise an error instead of returning false. Both are a refusal.
  function signature_ok(p_message in raw, p_signature in raw, p_public_key in varchar2) return boolean is
  begin
    return dbms_crypto.verify(
      src        => p_message,
      sign       => p_signature,
      pub_key    => text_bytes(p_public_key),
      pubkey_alg => dbms_crypto.key_type_ecdsa,
      sign_alg   => dbms_crypto.sign_sha256_ecdsa);
  exception
    when others then
      return false;
  end signature_ok;

  -- Checks a new passkey and stores it for the person. Returns its passkey_id.
  function store_passkey(p_request in json_object_t, p_principal_id in number) return number is
    l_client_data raw(20000);
    l_auth_data   raw(20000);
    l_key         raw(20000);
    l_id          varchar2(32767) := p_request.get_string('credential_id');
    l_name        varchar2(32767) := nvl(trim(p_request.get_string('name')), 'Passkey');
    l_public_key  varchar2(200);
    l_passkey_id  number;
  begin
    need(length(l_id) <= c_max_credential and from_b64url(l_id) is not null, 'bad_request');
    need(length(l_name) <= 80, 'bad_request');
    check_response(p_request, c_for_create, p_principal_id, l_client_data, l_auth_data);

    need(p_request.get_number('public_key_algorithm') = c_es256, 'algorithm');
    l_key := from_b64url(p_request.get_string('public_key'));
    need(utl_raw.length(l_key) = 91 and utl_raw.substr(l_key, 1, 27) = c_p256, 'public_key');
    -- DBMS_CRYPTO wants the key as base64 text with no line breaks.
    l_public_key := translate(utl_raw.cast_to_varchar2(utl_encode.base64_encode(l_key)),
                              'A' || chr(13) || chr(10), 'A');
    begin
      insert into passkey_credentials (principal_id, credential_id, public_key, name)
      values (p_principal_id, l_id, l_public_key, l_name)
      returning passkey_id into l_passkey_id;
    exception
      when dup_val_on_index then
        refuse('already_added');
    end;
    email_api.queue_passkey_added(p_principal_id);
    return l_passkey_id;
  end store_passkey;

  -- Requests that change one person's passkeys or links take turns. Without this, two at once could pass
  -- a limit together, or each could wait for the other's link.
  procedure lock_person(p_principal_id in number) is
    l_id number;
  begin
    select principal_id into l_id from road_principals where principal_id = p_principal_id for update;
  end lock_person;

  procedure delete_unused_links(p_principal_id in number) is
  begin
    delete /*+ no_parallel(signin_links) */ from signin_links
     where principal_id = p_principal_id and used_at is null;
  end delete_unused_links;

  -- Finds the link's person and locks them and the link until the transaction ends.
  function link_principal(p_link in varchar2) return number is
    l_hash raw(32);
    l_row  signin_links%rowtype;
    l_status road_principals.status%type;
  begin
    need(regexp_like(p_link, '^[A-Za-z0-9_-]{43}$'), 'link');
    l_hash := sha256(text_bytes(p_link));
    begin
      select principal_id into l_row.principal_id from signin_links where link_hash = l_hash;
      lock_person(l_row.principal_id);
      select * into l_row from signin_links where link_hash = l_hash for update;
    exception
      when no_data_found then
        refuse('link');
    end;
    need(l_row.used_at is null, 'link_used');
    need(l_row.expires_at > systimestamp, 'link_expired');
    select status into l_status from road_principals where principal_id = l_row.principal_id;
    need(l_status = 'ACTIVE', 'not_active');
    return l_row.principal_id;
  end link_principal;

  -------------------------------------------------------------------------------------------- public

  procedure passkeys_off(p_status out number, p_response out clob) is
  begin
    p_status := 403;
    p_response := json_object('error' value 'passkeys_off',
                              'error_description' value 'Passkeys are not enabled for this app');
  end passkeys_off;

  procedure signin_challenge(p_status out number, p_response out clob) is
    l_out json_object_t := json_object_t();
  begin
    if domain is null then
      passkeys_off(p_status, p_response);
      return;
    end if;
    l_out.put('challenge', make_challenge(c_for_signin, null));
    l_out.put('domain', domain);
    l_out.put('expires_in', c_challenge_secs);
    p_status := 200;
    p_response := l_out.to_clob;
  end signin_challenge;

  procedure setup_challenge(p_body in clob, p_status out number, p_response out clob) is
  begin
    if domain is null then
      passkeys_off(p_status, p_response);
      return;
    end if;
    p_response := creation_options(link_principal(parsed(p_body).get_string('link'))).to_clob;
    p_status := 200;
  exception
    when e_refused then
      record_refusal(c_setup, reason_in(sqlerrm), null);
      p_status := 401;
      p_response := json_object('error' value 'invalid_link',
                                'error_description' value 'This link has expired or has already been used');
  end setup_challenge;

  function sign_in(p_body in clob) return number is
    l_request      json_object_t;
    l_client_data  raw(20000);
    l_auth_data    raw(20000);
    l_id           varchar2(32767);
    l_passkey      passkey_credentials%rowtype;
    l_status       road_principals.status%type;
  begin
    savepoint passkey_sign_in;
    l_request := parsed(p_body);
    check_response(l_request, c_for_signin, null, l_client_data, l_auth_data);

    l_id := l_request.get_string('credential_id');
    need(length(l_id) <= c_max_credential, 'bad_request');
    begin
      select * into l_passkey from passkey_credentials where credential_id = l_id;
    exception
      when no_data_found then
        refuse('unknown_passkey');
    end;
    need(signature_ok(utl_raw.concat(l_auth_data, sha256(l_client_data)),
                      from_b64url(l_request.get_string('signature')), l_passkey.public_key), 'signature');
    select status into l_status from road_principals where principal_id = l_passkey.principal_id;
    need(l_status = 'ACTIVE', 'not_active');

    update passkey_credentials set last_used_at = systimestamp where passkey_id = l_passkey.passkey_id;
    return l_passkey.principal_id;
  exception
    when e_refused then
      rollback to savepoint passkey_sign_in;
      record_refusal(c_signin, reason_in(sqlerrm), l_passkey.principal_id);
      return null;
  end sign_in;

  function use_link(p_body in clob) return number is
    l_request      json_object_t;
    l_link         varchar2(32767);
    l_principal_id number;
    l_passkey_id   number;
    l_hash         raw(32);
  begin
    savepoint passkey_use_link;
    l_request := parsed(p_body);
    l_link := l_request.get_string('link');
    l_principal_id := link_principal(l_link);
    l_passkey_id := store_passkey(l_request, l_principal_id);
    l_hash := sha256(text_bytes(l_link));
    update signin_links set used_at = systimestamp where link_hash = l_hash;
    delete_unused_links(l_principal_id);
    return l_principal_id;
  exception
    when e_refused then
      rollback to savepoint passkey_use_link;
      record_refusal(c_setup, reason_in(sqlerrm), l_principal_id);
      return null;
  end use_link;

  ----------------------------------------------------------------------------------------- signed in

  procedure require_access is
  begin
    road_ctx_pkg.require_permission(c_self_serve);
    if domain is null then
      raise_application_error(c_forbidden, 'Passkeys are not enabled for this app');
    end if;
  end require_access;

  procedure require_key(p_key in varchar2) is
  begin
    if p_key is null then
      raise_application_error(c_bad_request, 'The Idempotency-Key header is required');
    end if;
  end require_key;

  function list_passkeys return clob is
    l_list clob;
    l_out  json_object_t := json_object_t();
  begin
    require_access;
    select json_arrayagg(
             json_object('passkey_id' value passkey_id, 'name' value name,
                         'created_at' value to_char(sys_extract_utc(created_at), 'YYYY-MM-DD"T"HH24:MI:SS.FF3"Z"'),
                         'last_used_at' value to_char(sys_extract_utc(last_used_at), 'YYYY-MM-DD"T"HH24:MI:SS.FF3"Z"')
                         null on null)
             order by passkey_id returning clob)
      into l_list
      from passkey_credentials
     where principal_id = road_ctx_pkg.principal_id;
    l_out.put('passkeys', json_array_t(nvl(l_list, '[]')));
    return road_surface_api.envelope(json(l_out.to_clob));
  end list_passkeys;

  function new_challenge return clob is
  begin
    require_access;
    return road_surface_api.envelope(json(creation_options(road_ctx_pkg.principal_id).to_clob));
  end new_challenge;

  function confirm_options return clob is
    l_out     json_object_t := json_object_t();
    l_passkey json_object_t := json_object_t();
    l_ids     json_array_t  := json_array_t();
  begin
    require_access;
    for c in (select credential_id from passkey_credentials where principal_id = road_ctx_pkg.principal_id) loop
      l_ids.append(c.credential_id);
    end loop;
    if l_ids.get_size > 0 then
      l_passkey.put('challenge', make_challenge(c_for_confirm, road_ctx_pkg.principal_id));
      l_passkey.put('domain', domain);
      l_passkey.put('credential_ids', l_ids);
      l_out.put('passkey', l_passkey);
    else
      l_out.put_null('passkey');
    end if;
    l_out.put('password', jwt_scaffold_auth_api.can_use_password(road_ctx_pkg.principal_id));
    l_out.put('expires_in', c_challenge_secs);
    return road_surface_api.envelope(json(l_out.to_clob));
  end confirm_options;

  -- Whether the body's confirmation shows that the signed-in person is really there. Call it before the
  -- action's own savepoint. A wrong password must stay counted when the action is refused, and a
  -- challenge that was accepted must stay used, whatever happens to the action afterwards.
  function confirmed(p_body in json) return boolean is
    l_person      number := road_ctx_pkg.principal_id;
    l_request     json_object_t;
    l_proof       json_object_t;
    l_client_data raw(20000);
    l_auth_data   raw(20000);
    l_id          varchar2(32767);
    l_public_key  passkey_credentials.public_key%type;
    l_reason      varchar2(30);
    l_recorded    json;
  begin
    savepoint passkey_confirm;
    begin
      l_request := parsed(json_serialize(p_body returning clob));
      need(l_request.has('confirmation') and l_request.get('confirmation').is_object, 'no_confirmation');
      l_proof := l_request.get_object('confirmation');
      if l_proof.has('password') then
        if not jwt_scaffold_auth_api.password_ok(l_person, l_proof.get_string('password')) then
          l_reason := 'password';   -- not refuse(), which would undo the count
        end if;
      else
        check_response(l_proof, c_for_confirm, l_person, l_client_data, l_auth_data);
        l_id := l_proof.get_string('credential_id');
        need(length(l_id) <= c_max_credential, 'bad_request');
        select max(public_key) into l_public_key
          from passkey_credentials
         where credential_id = l_id and principal_id = l_person;
        need(l_public_key is not null, 'unknown_passkey');
        need(signature_ok(utl_raw.concat(l_auth_data, sha256(l_client_data)),
                          from_b64url(l_proof.get_string('signature')), l_public_key), 'signature');
      end if;
    exception
      when e_refused then
        l_reason := reason_in(sqlerrm);
        rollback to savepoint passkey_confirm;
      when value_error then   -- a value too long to be a password, an id or a signature
        l_reason := 'bad_request';
        rollback to savepoint passkey_confirm;
    end;
    if l_reason is not null then
      l_recorded := road_surface_api.reject(c_confirm,
        road_decision_api.rejection(upper(l_reason), 'Refused: ' || l_reason, false));
    end if;
    return l_reason is null;
  end confirmed;

  function confirmation_refused(p_action in varchar2, p_key in varchar2) return json is
  begin
    return road_surface_api.reject(p_action,
      road_decision_api.rejection('CONFIRMATION_REFUSED', 'We could not confirm that it is you. Try again.', true),
      p_idempotency_key => p_key);
  end confirmation_refused;

  function add_passkey(p_body in json, p_idempotency_key in varchar2) return json is
    l_key          varchar2(400) := trim(p_idempotency_key);
    l_prior        json;
    l_passkey_id   number;
    l_name         passkey_credentials.name%type;
    l_reason       varchar2(30);
    l_count        number;
  begin
    require_access;
    require_key(l_key);
    l_prior := road_decision_api.prior_outcome(c_add, l_key);
    if l_prior is not null then
      return l_prior;
    end if;
    if not confirmed(p_body) then
      return confirmation_refused(c_add, l_key);
    end if;
    savepoint add_passkey;
    lock_person(road_ctx_pkg.principal_id);
    select count(*) into l_count from passkey_credentials where principal_id = road_ctx_pkg.principal_id;
    if l_count >= c_max_passkeys then
      return road_surface_api.reject(c_add,
        road_decision_api.rejection('PASSKEY_LIMIT',
          'You have ' || l_count || ' passkeys, and ' || c_max_passkeys || ' is the most you can have. Remove one first.', false),
        p_idempotency_key => l_key);
    end if;
    l_passkey_id := store_passkey(parsed(json_serialize(p_body returning clob)), road_ctx_pkg.principal_id);
    select name into l_name from passkey_credentials where passkey_id = l_passkey_id;
    return road_surface_api.accept(c_add,
      json(json_object('passkey_id' value l_passkey_id, 'name' value l_name)),
      json('[' || l_passkey_id || ']'), l_key);
  exception
    when e_refused then
      l_reason := reason_in(sqlerrm);
      rollback to savepoint add_passkey;
      if l_reason = 'bad_request' then
        raise_application_error(c_bad_request, 'The passkey is incomplete, or its name is over 80 characters');
      elsif l_reason = 'already_added' then
        return road_surface_api.reject(c_add,
          road_decision_api.rejection('PASSKEY_ALREADY_ADDED', 'This passkey has already been added.', false),
          p_idempotency_key => l_key);
      end if;
      -- The person is signed in, so the reason can be shown, and it is recorded with the message.
      return road_surface_api.reject(c_add,
        road_decision_api.rejection('PASSKEY_REFUSED', 'The passkey was not accepted (' || l_reason || '). Try again.', true),
        p_idempotency_key => l_key);
    when dup_val_on_index then
      rollback to savepoint add_passkey;
      return road_decision_api.prior_outcome(c_add, l_key);
  end add_passkey;

  function remove_passkey(p_passkey_id in number, p_body in json, p_idempotency_key in varchar2) return json is
    l_key   varchar2(400) := trim(p_idempotency_key);
    l_prior json;
  begin
    require_access;
    require_key(l_key);
    l_prior := road_decision_api.prior_outcome(c_remove, l_key);
    if l_prior is not null then
      return l_prior;
    end if;
    if not confirmed(p_body) then
      return confirmation_refused(c_remove, l_key);
    end if;
    savepoint remove_passkey;
    lock_person(road_ctx_pkg.principal_id);
    delete from passkey_credentials
     where passkey_id = p_passkey_id
       and principal_id = road_ctx_pkg.principal_id;
    if sql%rowcount = 0 then
      return road_surface_api.record_not_found(c_remove, 'PASSKEY_NOT_FOUND',
        'You have no passkey with this id.', l_key);
    end if;
    delete_unused_links(road_ctx_pkg.principal_id);
    update road_principals
       set credentials_changed_at = systimestamp
     where principal_id = road_ctx_pkg.principal_id;
    return road_surface_api.accept(c_remove,
      json(json_object('passkey_id' value p_passkey_id)), json('[' || p_passkey_id || ']'), l_key);
  exception
    when dup_val_on_index then
      rollback to savepoint remove_passkey;
      return road_decision_api.prior_outcome(c_remove, l_key);
  end remove_passkey;

  ------------------------------------------------------------------------------------ administration

  procedure create_link(p_subject in varchar2, p_link_hash in raw, p_origin in varchar2) is
    l_principal_id number;
  begin
    if domain is null then
      raise_application_error(c_bad_request, 'Passkeys are off: passkey.domain is not set in road_config');
    end if;
    if not origin_allowed(p_origin) then
      raise_application_error(c_bad_request, 'The link would open ' || p_origin || ', which is not in passkey.origins');
    end if;
    begin
      select principal_id into l_principal_id
        from road_principals p
       where issuer = (select issuer from user_ords_jwt_profile)
         and subject = upper(trim(p_subject))
         and status = 'ACTIVE'
         and not exists (select 1 from road_agents a where a.principal_id = p.principal_id)
         for update;   -- as lock_person does
    exception
      when no_data_found then
        raise_application_error(c_not_found, 'There is no active person with this subject');
    end;
    delete from signin_links
     where expires_at < systimestamp
        or (principal_id = l_principal_id and used_at is null);
    insert into signin_links (link_hash, principal_id, expires_at)
    values (p_link_hash, l_principal_id, systimestamp + interval '1' hour);
  end create_link;

  function new_email_link(p_principal_id in number) return varchar2 is
    l_value varchar2(43) := to_b64url(dbms_crypto.randombytes(32));
    l_hash  raw(32) := sha256(text_bytes(l_value));
  begin
    delete from signin_links where expires_at < systimestamp;
    insert into signin_links (link_hash, principal_id, expires_at)
    select l_hash, principal_id, systimestamp + interval '1' hour
      from road_principals
     where principal_id = p_principal_id and status = 'ACTIVE';
    if sql%rowcount = 0 then
      raise_application_error(c_not_found, 'The person is not active');
    end if;
    return l_value;
  end new_email_link;

end passkey_api;
/
