-- INTENT
-- Purpose: S1 of the OAuth 2.0 / DDS spike. Package SPIKE_OAUTH2.SPIKE_IDP: the spike's issuer.
--   It serves the JWKS, mints the end-user token and the database-access token in the shapes of
--   planning/spike-oauth2-end-user-context.md section 3, and backs the three ORDS endpoints.
-- Approach: As ADMIN, schema-qualified CREATE OR REPLACE. RS256 signing copied from
--   jwt_scaffold_auth_api (DBMS_CRYPTO.SIGN over the base64 text of a PKCS#1 key); the scaffold is
--   not changed. Negative-test knobs are package parameters only; the HTTP endpoints never pass them.
-- Expected: package spec and body VALID.
-- Undo: spike/oauth2/s1_drop.sql.
whenever oserror exit failure rollback
whenever sqlerror exit failure rollback

create or replace package spike_oauth2.spike_idp authid definer as
  c_ttl_seconds constant pls_integer := 900;

  -- The JWKS document: one RSA signing key.
  function jwks return clob;

  -- True when p_secret hashes (SHA-256, hex) to the stored client secret digest.
  function verify_client_secret(p_secret in varchar2) return boolean;

  -- End-user token (section 3): iss, aud ["ords_client"], sub, preferred_username, roles, azp,
  -- iat, exp, jti. The knobs exist for the negative cases and default to a correct token:
  --   p_iss / p_aud        replace the issuer / the single audience value
  --   p_exp_offset_seconds exp = now + offset; zero or negative gives an expired token
  --   p_kid                header kid only; the token is still signed with the real key
  --   p_nest_roles         roles under realm_access.roles instead of top level
  --   p_corrupt_signature  flip one bit of the signature
  --   p_roles              a JSON array that replaces the user's stored roles
  function mint_user_token(
    p_username           in varchar2,
    p_iss                in varchar2 default null,
    p_aud                in varchar2 default null,
    p_exp_offset_seconds in number   default c_ttl_seconds,
    p_kid                in varchar2 default null,
    p_nest_roles         in boolean  default false,
    p_corrupt_signature  in boolean  default false,
    p_roles              in varchar2 default null
  ) return varchar2;

  -- Database-access token (section 3): iss, aud "db_app", sub (service account), client_id,
  -- iat, exp, jti. Same knobs, less the role ones.
  function mint_db_token(
    p_iss                in varchar2 default null,
    p_aud                in varchar2 default null,
    p_exp_offset_seconds in number   default c_ttl_seconds,
    p_kid                in varchar2 default null,
    p_corrupt_signature  in boolean  default false
  ) return varchar2;

  -- ORDS handlers. Each writes its own status and JSON body; no exception reaches the client.
  procedure certs_endpoint;
  procedure token_endpoint(p_body in clob);
  procedure login_endpoint(p_body in clob);
end spike_idp;
/

create or replace package body spike_oauth2.spike_idp as
  c_service_account constant varchar2(64) := 'service-account-ords_client';
  c_db_audience     constant varchar2(64) := 'db_app';
  c_max_length      constant pls_integer  := 255;

  function cfg return spike_oauth2.idp_config%rowtype is
    l_cfg spike_oauth2.idp_config%rowtype;
  begin
    select * into l_cfg from spike_oauth2.idp_config where config_id = 1;
    return l_cfg;
  end cfg;

  function base64url_from_raw(p_raw in raw) return varchar2 is
    l_b64 varchar2(32767);
  begin
    l_b64 := utl_raw.cast_to_varchar2(utl_encode.base64_encode(p_raw));
    l_b64 := replace(replace(l_b64, chr(10)), chr(13));
    return rtrim(translate(l_b64, '+/', '-_'), '=');
  end base64url_from_raw;

  function base64url_from_text(p_text in varchar2) return varchar2 is
  begin
    return base64url_from_raw(utl_i18n.string_to_raw(p_text, 'AL32UTF8'));
  end base64url_from_text;

  function epoch_now return number is
  begin
    return floor((cast(systimestamp at time zone 'UTC' as date) - date '1970-01-01') * 86400);
  end epoch_now;

  function new_uuid return varchar2 is
  begin
    return lower(regexp_replace(rawtohex(dbms_crypto.randombytes(16)),
                 '^(.{8})(.{4})(.{4})(.{4})(.{12})$', '\1-\2-\3-\4-\5'));
  end new_uuid;

  function sign_jwt(
    p_cfg               in spike_oauth2.idp_config%rowtype,
    p_payload           in json_object_t,
    p_kid               in varchar2,
    p_corrupt_signature in boolean
  ) return varchar2 is
    l_header json_object_t := json_object_t();
    l_input  varchar2(32767);
    l_sig    raw(2000);
  begin
    if p_cfg.private_key_b64 is null then
      raise_application_error(-20001, 'IDP_CONFIG has no signing key; run s1_load_secrets.sh');
    end if;
    l_header.put('alg', 'RS256');
    l_header.put('typ', 'JWT');
    l_header.put('kid', nvl(p_kid, p_cfg.kid));

    l_input := base64url_from_text(l_header.to_string) || '.' || base64url_from_text(p_payload.to_string);
    l_sig := dbms_crypto.sign(
      src        => utl_i18n.string_to_raw(l_input, 'AL32UTF8'),
      prv_key    => utl_i18n.string_to_raw(dbms_lob.substr(p_cfg.private_key_b64, 32767, 1), 'AL32UTF8'),
      pubkey_alg => dbms_crypto.key_type_rsa,
      sign_alg   => dbms_crypto.sign_sha256_rsa
    );
    if p_corrupt_signature then
      l_sig := utl_raw.concat(utl_raw.bit_xor(utl_raw.substr(l_sig, 1, 1), hextoraw('01')),
                              utl_raw.substr(l_sig, 2));
    end if;
    return l_input || '.' || base64url_from_raw(l_sig);
  end sign_jwt;

  -- iat and exp. For an expired token iat is put before exp, so exp < iat never makes the token
  -- malformed rather than expired.
  procedure times(p_offset in number, p_iat out number, p_exp out number) is
    l_now number := epoch_now;
  begin
    p_exp := l_now + nvl(p_offset, c_ttl_seconds);
    p_iat := least(l_now, p_exp - c_ttl_seconds);
  end times;

  function jwks return clob is
    l_cfg  spike_oauth2.idp_config%rowtype := cfg;
    l_jwks clob;
  begin
    select json_object(
             'keys' value json_array(
               json_object('kty' value 'RSA', 'use' value 'sig', 'kid' value l_cfg.kid,
                           'alg' value 'RS256', 'n' value l_cfg.public_n, 'e' value l_cfg.public_e)
             returning clob)
           returning clob)
      into l_jwks
      from dual;
    return l_jwks;
  end jwks;

  function verify_client_secret(p_secret in varchar2) return boolean is
    l_cfg spike_oauth2.idp_config%rowtype := cfg;
  begin
    if p_secret is null or length(p_secret) > c_max_length or l_cfg.client_secret_hash is null then
      return false;
    end if;
    return lower(rawtohex(dbms_crypto.hash(utl_i18n.string_to_raw(p_secret, 'AL32UTF8'),
                                           dbms_crypto.hash_sh256)))
           = lower(l_cfg.client_secret_hash);
  end verify_client_secret;

  function mint_user_token(
    p_username           in varchar2,
    p_iss                in varchar2 default null,
    p_aud                in varchar2 default null,
    p_exp_offset_seconds in number   default c_ttl_seconds,
    p_kid                in varchar2 default null,
    p_nest_roles         in boolean  default false,
    p_corrupt_signature  in boolean  default false,
    p_roles              in varchar2 default null
  ) return varchar2 is
    l_cfg     spike_oauth2.idp_config%rowtype := cfg;
    l_user    spike_oauth2.idp_users%rowtype;
    l_payload json_object_t := json_object_t();
    l_aud     json_array_t := json_array_t();
    l_roles   json_array_t;
    l_realm   json_object_t;
    l_iat     number;
    l_exp     number;
  begin
    select * into l_user from spike_oauth2.idp_users where username = lower(trim(p_username));
    times(p_exp_offset_seconds, l_iat, l_exp);
    l_aud.append(nvl(p_aud, l_cfg.client_id));
    l_roles := json_array_t.parse(nvl(p_roles, l_user.roles));

    l_payload.put('iss', nvl(p_iss, l_cfg.issuer));
    l_payload.put('aud', l_aud);
    l_payload.put('sub', l_user.sub);
    l_payload.put('preferred_username', l_user.username);
    if p_nest_roles then
      l_realm := json_object_t();
      l_realm.put('roles', l_roles);
      l_payload.put('realm_access', l_realm);
    else
      l_payload.put('roles', l_roles);
    end if;
    l_payload.put('azp', l_cfg.client_id);
    l_payload.put('iat', l_iat);
    l_payload.put('exp', l_exp);
    l_payload.put('jti', new_uuid);

    return sign_jwt(l_cfg, l_payload, p_kid, p_corrupt_signature);
  end mint_user_token;

  function mint_db_token(
    p_iss                in varchar2 default null,
    p_aud                in varchar2 default null,
    p_exp_offset_seconds in number   default c_ttl_seconds,
    p_kid                in varchar2 default null,
    p_corrupt_signature  in boolean  default false
  ) return varchar2 is
    l_cfg     spike_oauth2.idp_config%rowtype := cfg;
    l_payload json_object_t := json_object_t();
    l_iat     number;
    l_exp     number;
  begin
    times(p_exp_offset_seconds, l_iat, l_exp);
    l_payload.put('iss', nvl(p_iss, l_cfg.issuer));
    l_payload.put('aud', nvl(p_aud, c_db_audience));
    l_payload.put('sub', c_service_account);
    l_payload.put('client_id', l_cfg.client_id);
    l_payload.put('iat', l_iat);
    l_payload.put('exp', l_exp);
    l_payload.put('jti', new_uuid);
    return sign_jwt(l_cfg, l_payload, p_kid, p_corrupt_signature);
  end mint_db_token;

  -- ---- HTTP -----------------------------------------------------------------------------------

  procedure respond(p_status in pls_integer, p_body in varchar2) is
  begin
    owa_util.status_line(nstatus => p_status, bclose_header => false);
    owa_util.mime_header('application/json', false, 'UTF-8');
    htp.p('Cache-Control: no-store');
    owa_util.http_header_close;
    htp.prn(p_body);
  end respond;

  procedure respond_error(p_status in pls_integer, p_error in varchar2, p_description in varchar2) is
    l_body json_object_t := json_object_t();
  begin
    l_body.put('error', p_error);
    l_body.put('error_description', p_description);
    respond(p_status, l_body.to_string);
  end respond_error;

  procedure respond_token(p_token in varchar2) is
    l_body json_object_t := json_object_t();
  begin
    l_body.put('access_token', p_token);
    l_body.put('token_type', 'Bearer');
    l_body.put('expires_in', c_ttl_seconds);
    respond(200, l_body.to_string);
  end respond_token;

  -- A request parameter from a JSON object body or an application/x-www-form-urlencoded body.
  function body_param(p_body in clob, p_name in varchar2) return varchar2 is
    l_text  varchar2(32767) := trim(dbms_lob.substr(p_body, 32000, 1));
    l_pair  varchar2(32767);
    l_index pls_integer := 1;
  begin
    if l_text is null then
      return null;
    end if;
    if substr(l_text, 1, 1) = '{' then
      return json_object_t.parse(l_text).get_string(p_name);
    end if;
    loop
      l_pair := regexp_substr(l_text, '[^&]+', 1, l_index);
      exit when l_pair is null;
      if utl_url.unescape(replace(regexp_substr(l_pair, '^[^=]*'), '+', ' ')) = p_name then
        return utl_url.unescape(replace(substr(l_pair, instr(l_pair || '=', '=') + 1), '+', ' '));
      end if;
      l_index := l_index + 1;
    end loop;
    return null;
  end body_param;

  procedure certs_endpoint is
  begin
    respond(200, dbms_lob.substr(jwks, 32767, 1));
  exception
    when others then
      respond_error(500, 'server_error', 'ORA' || sqlcode);
  end certs_endpoint;

  -- POST token: grant_type=client_credentials, client_id, client_secret -> database-access token.
  procedure token_endpoint(p_body in clob) is
    l_grant_type varchar2(32767);
    l_client_id  varchar2(32767);
    l_secret     varchar2(32767);
  begin
    begin
      l_grant_type := body_param(p_body, 'grant_type');
      l_client_id  := body_param(p_body, 'client_id');
      l_secret     := body_param(p_body, 'client_secret');
    exception
      when others then
        respond_error(400, 'invalid_request', 'body is not JSON or form-encoded');
        return;
    end;
    if l_grant_type is null or l_client_id is null or l_secret is null then
      respond_error(400, 'invalid_request', 'grant_type, client_id and client_secret are required');
    elsif l_grant_type != 'client_credentials' then
      respond_error(400, 'unsupported_grant_type', 'only client_credentials is supported');
    elsif l_client_id != cfg().client_id or not verify_client_secret(l_secret) then
      respond_error(401, 'invalid_client', 'client authentication failed');
    else
      respond_token(mint_db_token);
    end if;
  exception
    when others then
      respond_error(500, 'server_error', 'ORA' || sqlcode);
  end token_endpoint;

  -- POST login: {username, client_secret} -> end-user token. The secret gate is there because the
  -- endpoint is public. An unknown user and a wrong secret both give 401.
  procedure login_endpoint(p_body in clob) is
    l_username varchar2(32767);
    l_secret   varchar2(32767);
    l_known    number;
  begin
    begin
      l_username := lower(trim(body_param(p_body, 'username')));
      l_secret   := body_param(p_body, 'client_secret');
    exception
      when others then
        respond_error(400, 'invalid_request', 'body is not JSON or form-encoded');
        return;
    end;
    if l_username is null or l_secret is null then
      respond_error(400, 'invalid_request', 'username and client_secret are required');
      return;
    end if;
    if not verify_client_secret(l_secret) then
      respond_error(401, 'invalid_client', 'client authentication failed');
      return;
    end if;
    select count(*) into l_known
      from spike_oauth2.idp_users
     where username = substr(l_username, 1, c_max_length);
    if l_known = 0 then
      respond_error(401, 'invalid_grant', 'unknown user');
      return;
    end if;
    respond_token(mint_user_token(l_username));
  exception
    when others then
      respond_error(500, 'server_error', 'ORA' || sqlcode);
  end login_endpoint;
end spike_idp;
/

show errors package body spike_oauth2.spike_idp

select object_name, object_type, status from dba_objects
 where owner = 'SPIKE_OAUTH2' order by object_type, object_name;
