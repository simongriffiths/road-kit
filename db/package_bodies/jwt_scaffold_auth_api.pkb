create or replace package body jwt_scaffold_auth_api as
  -- NO CREDENTIAL CONSTANTS HERE, DELIBERATELY, AND NONE MAY BE ADDED.
  --
  -- Until spec-patch-09 phase 3 this package body carried three usernames, three salts and three
  -- SHA-256 digests as constants. That made changing a password a code change, so a credential
  -- lived in version control by construction.
  -- Credentials are now rows in JWT_SCAFFOLD_CREDENTIALS, written by
  -- bin/set-principal-password.sh, which derives them outside the database.

  -- Lockout. Counted per username AND source, so one caller's wrong
  -- guesses do not lock the owner out from elsewhere.
  c_max_failures constant pls_integer := 5;
  c_lock_minutes constant pls_integer := 15;
  c_max_length   constant pls_integer := 255;

  type t_config is record (
    issuer           jwt_scaffold_config.issuer%type,
    audience         jwt_scaffold_config.audience%type,
    scope_name       jwt_scaffold_config.scope_name%type,
    ttl_minutes      jwt_scaffold_config.ttl_minutes%type,
    jwk_url          jwt_scaffold_config.jwk_url%type,
    kid              jwt_scaffold_config.kid%type,
    private_key_b64  jwt_scaffold_config.private_key_b64%type,
    public_n         jwt_scaffold_config.public_n%type,
    public_e         jwt_scaffold_config.public_e%type
  );

  function get_config return t_config is
    l_config t_config;
  begin
    select issuer,
           audience,
           scope_name,
           ttl_minutes,
           jwk_url,
           kid,
           private_key_b64,
           public_n,
           public_e
      into l_config
      from jwt_scaffold_config
     where config_id = 1;

    return l_config;
  end get_config;

  function base64url_from_raw(p_raw in raw) return varchar2 is
    l_b64 varchar2(32767);
  begin
    l_b64 := utl_raw.cast_to_varchar2(utl_encode.base64_encode(p_raw));
    l_b64 := replace(l_b64, chr(10), '');
    l_b64 := replace(l_b64, chr(13), '');
    l_b64 := replace(l_b64, '+', '-');
    l_b64 := replace(l_b64, '/', '_');
    l_b64 := rtrim(l_b64, '=');
    return l_b64;
  end base64url_from_raw;

  function base64url_from_text(p_text in clob) return varchar2 is
  begin
    return base64url_from_raw(
      utl_i18n.string_to_raw(dbms_lob.substr(p_text, 32767, 1), 'AL32UTF8')
    );
  end base64url_from_text;

  function epoch_seconds_now return number is
  begin
    return floor(
      (cast(systimestamp at time zone 'UTC' as date) - date '1970-01-01') * 86400
    );
  end epoch_seconds_now;

  -- The derivation moved to ROAD_CTX_PKG.EFFECTIVE_ORDS_SCOPE. An identical private copy lived
  -- here, which was wrong in one specific way: this package is one authentication profile of two
  -- and is not deployed at all under external_oidc, so anything else needing the same answer --
  -- session/me does -- could not reach it. One copy, in the package both profiles share.

  -- The caller's address as ORDS reports it. The LAST X-Forwarded-For entry is the one the nearest
  -- proxy added; earlier entries are whatever the client chose to send. '-' when there is no CGI
  -- environment (SQLcl) or no address, which makes the count per username alone.
  function request_source return varchar2 is
    function cgi(p_name in varchar2) return varchar2 is
    begin
      return owa_util.get_cgi_env(p_name);
    exception
      when others then
        return null;
    end cgi;
  begin
    return substr(
             nvl(coalesce(trim(regexp_substr(cgi('X-Forwarded-For'), '[^,]+$')), cgi('REMOTE_ADDR')), '-'),
             1, 100);
  end request_source;

  -- Does the work of verifying a password when there is no credential to verify it against, so an
  -- unknown, inactive or password-less username takes as long to refuse as a wrong password.
  procedure hash_dummy(p_password in varchar2) is
    l_ignored raw(32);
  begin
    l_ignored := jwt_scaffold_crypto.pbkdf2_sha256(
      p_password   => p_password,
      p_salt       => utl_raw.copies(hextoraw('00'), 16),
      p_iterations => jwt_scaffold_crypto.c_default_iterations,
      p_dk_len     => 32
    );
  end hash_dummy;

  -- Resolves a username and password to a principal, or returns NULL.
  --
  -- Returns the PRINCIPAL_ID rather than a boolean because the caller needs the identity, not just
  -- the verdict: the token's sub must be the subject as ROAD_PRINCIPALS holds it, not as the caller
  -- typed it, and spec-patch-09 section 4 will derive the scope from this principal's permissions.
  --
  -- EVERY FAILURE RETURNS NULL, with no indication of which one it was. Whether the subject exists,
  -- whether it has a credential, whether the principal is suspended and whether the password is
  -- wrong are indistinguishable to the caller by design -- the login endpoint must not become an
  -- oracle for which usernames are real.
  function verify_password(
    p_username in varchar2,
    p_password in varchar2
  ) return number is
    l_username     varchar2(255 char) := upper(trim(p_username));
    l_issuer       varchar2(512 char);
    l_principal_id number;
    l_status       road_principals.status%type;
    l_salt         jwt_scaffold_credentials.salt%type;
    l_stored       jwt_scaffold_credentials.password_hash%type;
    l_iterations   jwt_scaffold_credentials.iterations%type;
    l_algorithm    jwt_scaffold_credentials.algorithm%type;
    l_derived      raw(32);
    l_profiles     number;
  begin
    if l_username is null or p_password is null then
      return null;
    end if;

    -- The issuer comes from the schema's registered JWT profile rather than from configuration,
    -- for the same reason 95_data.sql seeds the bootstrap administrator that way: it is by
    -- construction the issuer this token will carry, so the principal matched here is the principal
    -- road_ctx_pkg.begin_request will find when the token comes back.
    select count(*) into l_profiles from user_ords_jwt_profile;
    if l_profiles != 1 then
      hash_dummy(p_password);
      return null;
    end if;
    select issuer into l_issuer from user_ords_jwt_profile;

    begin
      select principal_id, status
        into l_principal_id, l_status
        from road_principals
       where issuer = l_issuer
         and subject = l_username;
    exception
      when no_data_found then
        hash_dummy(p_password);
        return null;
    end;

    -- ROAD_PRINCIPALS.STATUS has carried SUSPENDED and RETIRED since patch 06 and nothing had ever
    -- enforced them. A credential is not an entitlement to sign in.
    if l_status != 'ACTIVE' then
      hash_dummy(p_password);
      return null;
    end if;

    begin
      select salt, password_hash, iterations, algorithm
        into l_salt, l_stored, l_iterations, l_algorithm
        from jwt_scaffold_credentials
       where principal_id = l_principal_id;
    exception
      when no_data_found then
        -- A principal with no password. Normal under external_oidc, and normal here for anyone
        -- created through the admin screens before a password was set for them.
        hash_dummy(p_password);
        return null;
    end;

    -- Verified with the parameters the row was WRITTEN with, not with today's defaults, so raising
    -- the cost later does not invalidate existing rows.
    if l_algorithm != jwt_scaffold_crypto.c_algorithm then
      hash_dummy(p_password);
      return null;
    end if;

    l_derived := jwt_scaffold_crypto.pbkdf2_sha256(
      p_password   => p_password,
      p_salt       => l_salt,
      p_iterations => l_iterations,
      p_dk_len     => utl_raw.length(l_stored)
    );

    -- Not a constant-time comparison. PL/SQL offers no primitive for one, and the scaffold is
    -- development-only per authentication-spec-v1.md section 11.5; the timing signal on a digest
    -- comparison is not the weakest thing about a profile that is its own identity provider.
    -- Recorded so it is a known limit rather than an oversight.
    if l_derived = l_stored then
      return l_principal_id;
    end if;

    return null;
  end verify_password;

  -- verify_password behind the lockout. The fifth wrong password in a row for one username from one
  -- source locks that pair for c_lock_minutes. A locked pair is refused before any hashing, so
  -- guessing cannot load the database. Unknown usernames are counted exactly like real ones, so
  -- neither the answer nor its timing says which usernames exist.
  --
  -- The counters are written in the caller's transaction: the login handler completes normally on
  -- a 401, so ORDS commits them, and the test suite can roll its fixtures back. The row is locked
  -- while the password is checked, so wrong passwords sent at the same moment all count.
  --
  -- To clear a lock: delete the username's rows from JWT_SCAFFOLD_LOGIN_FAILURES and commit, or set
  -- its password again with bin/set-principal-password.sh.
  function resolve_principal(
    p_username in varchar2,
    p_password in varchar2
  ) return number is
    l_username     jwt_scaffold_login_failures.username%type := upper(trim(p_username));
    l_source       jwt_scaffold_login_failures.source%type := request_source;
    l_failed       jwt_scaffold_login_failures.failed_count%type;
    l_locked_until jwt_scaffold_login_failures.locked_until%type;
    l_principal_id number;
  begin
    -- An hour, because anyone can add rows. It does not make guessing faster: the lock alone allows five
    -- tries every c_lock_minutes, and waiting an hour for a new count allows four.
    delete from jwt_scaffold_login_failures
     where updated_at < systimestamp - interval '1' hour
       and (locked_until is null or locked_until < systimestamp);

    begin
      insert into jwt_scaffold_login_failures (username, source) values (l_username, l_source);
    exception
      when dup_val_on_index then
        null;
    end;

    select failed_count, locked_until
      into l_failed, l_locked_until
      from jwt_scaffold_login_failures
     where username = l_username
       and source = l_source
       for update;

    if l_locked_until > systimestamp then
      return null;
    end if;

    l_principal_id := verify_password(l_username, p_password);

    if l_principal_id is not null then
      delete from jwt_scaffold_login_failures
       where username = l_username
         and source = l_source;
    else
      -- Locking restarts the count, so after the lock expires there are another five tries.
      update jwt_scaffold_login_failures
         set failed_count = case when l_failed + 1 >= c_max_failures then 0 else l_failed + 1 end,
             locked_until = case when l_failed + 1 >= c_max_failures
                                 then systimestamp + numtodsinterval(c_lock_minutes, 'MINUTE') end,
             updated_at   = systimestamp
       where username = l_username
         and source = l_source;
    end if;

    return l_principal_id;
  end resolve_principal;

  function issue_token(
    p_username    in varchar2,
    p_scope       in varchar2 default null,
    p_issuer      in varchar2 default null,
    p_audience    in varchar2 default null,
    p_ttl_minutes in number   default null
  ) return clob is
    l_config        t_config;
    l_iat           number;
    l_exp           number;
    l_scope         varchar2(4000);
    l_header_json   clob;
    l_payload_json  clob;
    l_header_b64    varchar2(32767);
    l_payload_b64   varchar2(32767);
    l_signing_input varchar2(32767);
    l_signature_raw raw(32767);
  begin
    l_config := get_config;
    l_iat := epoch_seconds_now;
    -- A negative TTL yields an already-expired token, which is how the conformance suite builds the
    -- "expired token" case without touching the stored configuration.
    l_exp := l_iat + (nvl(p_ttl_minutes, l_config.ttl_minutes) * 60);
    l_scope := nvl(p_scope, l_config.scope_name);

    select json_object(
             'alg' value 'RS256',
             'typ' value 'JWT',
             'kid' value l_config.kid
             returning clob
           )
      into l_header_json
      from dual;

    select json_object(
             'sub'   value upper(trim(p_username)),
             'iss'   value nvl(p_issuer, l_config.issuer),
             'aud'   value nvl(p_audience, l_config.audience),
             'exp'   value l_exp,
             'iat'   value l_iat,
             'scope' value l_scope,
             'env'   value 'dev-scaffold'
             returning clob
           )
      into l_payload_json
      from dual;

    l_header_b64 := base64url_from_text(l_header_json);
    l_payload_b64 := base64url_from_text(l_payload_json);
    l_signing_input := l_header_b64 || '.' || l_payload_b64;

    l_signature_raw := dbms_crypto.sign(
      src        => utl_i18n.string_to_raw(l_signing_input, 'AL32UTF8'),
      prv_key    => utl_i18n.string_to_raw(l_config.private_key_b64, 'AL32UTF8'),
      pubkey_alg => dbms_crypto.key_type_rsa,
      sign_alg   => dbms_crypto.sign_sha256_rsa
    );

    return l_signing_input || '.' || base64url_from_raw(l_signature_raw);
  end issue_token;

  function jwks_document return clob is
    l_config t_config;
    l_jwks   clob;
  begin
    l_config := get_config;

    select json_object(
             'keys' value json_array(
               json_object(
                 'kty' value 'RSA',
                 'use' value 'sig',
                 'kid' value l_config.kid,
                 'alg' value 'RS256',
                 'n'   value l_config.public_n,
                 'e'   value l_config.public_e
                 returning clob
               )
               returning clob
             )
             returning clob
           )
      into l_jwks
      from dual;

    return l_jwks;
  end jwks_document;

  -- Password sign-in works unless road_config signin.password is off. An app without the setting is
  -- unaffected (spec-patch-20).
  function password_enabled return boolean is
    l_value road_config.config_value%type;
  begin
    select max(config_value) into l_value from road_config where config_key = 'signin.password';
    return nvl(lower(trim(l_value)), 'on') != 'off';
  end password_enabled;

  function can_use_password(p_principal_id in number) return boolean is
    l_count number;
  begin
    select count(*) into l_count from jwt_scaffold_credentials where principal_id = p_principal_id;
    return l_count > 0 and password_enabled;
  end can_use_password;

  function password_ok(p_principal_id in number, p_password in varchar2) return boolean is
    l_subject road_principals.subject%type;
  begin
    if p_password is null or length(p_password) > c_max_length or not password_enabled then
      return false;
    end if;
    select subject into l_subject from road_principals where principal_id = p_principal_id;
    return nvl(resolve_principal(l_subject, p_password) = p_principal_id, false);
  end password_ok;

  -- The token for a person who has signed in, by password or by passkey. The one place that decides
  -- its scope and lifetime.
  procedure token_answer(
    p_principal_id in  number,
    p_access_token out varchar2,
    p_token_type   out varchar2,
    p_expires_in   out number,
    p_kid          out varchar2
  ) is
    l_config  t_config;
    l_subject road_principals.subject%type;
  begin
    l_config := get_config;

    -- Mint against the subject as ROAD_PRINCIPALS holds it, not as the caller typed it. They are
    -- the same today because resolve_principal matches on the uppercased form, but the token's sub
    -- must come from the identity record so that it stays true if that ever stops being so.
    select subject into l_subject from road_principals where principal_id = p_principal_id;

    -- The derived scope replaces JWT_SCAFFOLD_CONFIG.SCOPE_NAME for a real login. That column is
    -- now only the fallback issue_token uses when called directly with no p_scope override --
    -- bin/get-test-token.sh and the conformance suite's negative cases -- and should hold an empty
    -- string, not a privilege list, for exactly the reason a principal entitled to nothing gets an
    -- empty token: spec-patch-09 section 4.2.
    -- effective_ords_scope returns NULL for a principal entitled to nothing. Passed through
    -- as-is: issue_token's own NVL then substitutes JWT_SCAFFOLD_CONFIG.SCOPE_NAME, which is why
    -- that column must itself be NULL (deploy/create/80_standalone.sql.tmpl; the column had to
    -- become nullable to allow it -- see the table definition). If it ever holds a privilege list
    -- again, a permission-less principal silently regains the fixed scope this phase removed.
    p_access_token := issue_token(l_subject, road_ctx_pkg.effective_ords_scope(p_principal_id));
    p_token_type := 'Bearer';
    p_expires_in := l_config.ttl_minutes * 60;
    p_kid := l_config.kid;
  end token_answer;

  procedure authenticate_json(
    p_body              in  clob,
    p_access_token      out varchar2,
    p_token_type        out varchar2,
    p_expires_in        out number,
    p_kid               out varchar2,
    p_error             out varchar2,
    p_error_description out varchar2,
    p_http_status       out number
  ) is
    l_payload      json_object_t;
    -- Wider than the limit, so an over-long value is refused by the check below rather than by
    -- ORA-06502.
    l_username     varchar2(32767);
    l_password     varchar2(32767);
    l_principal_id number;
    l_log_status   number;
    l_log_body     clob;
  begin
    p_access_token := null;
    p_token_type := null;
    p_expires_in := null;
    p_kid := null;
    p_error := null;
    p_error_description := null;
    p_http_status := 200;

    -- Whatever is wrong with the body, it is the caller's mistake: a 400, and no row in ERROR_LOG,
    -- which is never cleared.
    begin
      l_payload := json_object_t.parse(p_body);
      l_username := upper(trim(l_payload.get_string('username')));
      l_password := l_payload.get_string('password');
    exception
      when others then
        p_error := 'invalid_request';
        p_error_description := 'request body must be valid JSON';
        p_http_status := 400;
        return;
    end;

    if l_username is null or l_password is null then
      p_error := 'invalid_request';
      p_error_description := 'username and password are required';
      p_http_status := 400;
      return;
    end if;

    if length(l_username) > c_max_length or length(l_password) > c_max_length then
      p_error := 'invalid_request';
      p_error_description := 'username and password may be at most ' || c_max_length || ' characters';
      p_http_status := 400;
      return;
    end if;

    -- When password sign-in is off, every password is refused, with the answer for a wrong one.
    if password_enabled then
      l_principal_id := resolve_principal(l_username, l_password);
    end if;

    if l_principal_id is null then
      p_error := 'invalid_credentials';
      p_error_description := 'invalid username or password';
      p_http_status := 401;
      return;
    end if;

    token_answer(l_principal_id, p_access_token, p_token_type, p_expires_in, p_kid);
    p_http_status := 200;
  exception
    when others then
      -- A fixed message: the caller is not signed in, and database error text names objects.
      -- The detail goes to ERROR_LOG.
      error_api.handle_unknown(
        p_sqlerrm     => sqlerrm,
        p_backtrace   => dbms_utility.format_error_backtrace,
        p_context     => 'jwt_scaffold_auth_api.authenticate_json',
        p_status_code => l_log_status,
        p_response    => l_log_body,
        p_sqlcode     => sqlcode
      );
      p_error := 'server_error';
      p_error_description := 'An unexpected error occurred';
      p_http_status := 500;
  end authenticate_json;

  -- The answer to a passkey sign-in or setup. No principal means refused.
  procedure passkey_answer(p_principal_id in number, p_status out number, p_response out clob) is
    l_token      varchar2(32767);
    l_token_type varchar2(40);
    l_expires_in number;
    l_kid        jwt_scaffold_config.kid%type;
    l_out        json_object_t := json_object_t();
  begin
    if p_principal_id is null then
      l_out.put('error', 'invalid_passkey');
      l_out.put('error_description', 'The passkey was not accepted');
      p_status := 401;
    else
      token_answer(p_principal_id, l_token, l_token_type, l_expires_in, l_kid);
      l_out.put('access_token', l_token);
      l_out.put('token_type', l_token_type);
      l_out.put('expires_in', l_expires_in);
      l_out.put('kid', l_kid);
      p_status := 200;
    end if;
    p_response := l_out.to_clob;
  end passkey_answer;

  -- An unexpected error undoes the call's work before the handler answers 500. The handler completes
  -- normally then, and ORDS commits, so without this a failure to issue the token would leave a
  -- setup link used and nobody signed in.
  procedure passkey_sign_in(p_body in clob, p_status out number, p_response out clob) is
  begin
    savepoint passkey_request;
    passkey_answer(passkey_api.sign_in(p_body), p_status, p_response);
  exception
    when others then
      rollback to savepoint passkey_request;
      raise;
  end passkey_sign_in;

  procedure passkey_setup(p_body in clob, p_status out number, p_response out clob) is
  begin
    savepoint passkey_request;
    passkey_answer(passkey_api.use_link(p_body), p_status, p_response);
  exception
    when others then
      rollback to savepoint passkey_request;
      raise;
  end passkey_setup;

  function sign_in_methods return clob is
    l_out json_object_t := json_object_t();
  begin
    l_out.put('password', password_enabled);
    l_out.put('passkey', passkey_api.domain is not null);
    l_out.put('passkey_domain', passkey_api.domain);
    l_out.put('email', email_api.is_on);
    return l_out.to_clob;
  end sign_in_methods;
end jwt_scaffold_auth_api;
/
