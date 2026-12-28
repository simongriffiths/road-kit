create or replace package passkey_api as
  -- Passkeys and the links that set them up (spec-patch-20 part 1).
  --
  -- This package checks passkeys and says who a person is. It never issues a token: that is
  -- jwt_scaffold_auth_api's job, which calls sign_in and use_link. It belongs to the
  -- ords_local_jwt_scaffold profile.
  --
  -- Settings in road_config, written by bin/render-auth-config.sh's template:
  --   passkey.domain   the domain passkeys are made for (the WebAuthn RP ID). Unset: passkeys are off.
  --   passkey.origins  the exact web addresses that may use them, separated by commas.
  --
  -- A refused public call says nothing about why. The reason is recorded in road_decisions, under
  -- the action passkeys.signin or passkeys.setup, as the rejection's rule_id. Anyone can cause these
  -- rows and they are never deleted, so at most about 20 an hour and 100 in 24 hours are recorded, for
  -- all callers together. Later calls are refused in the same way without a row, and one row an hour,
  -- under the action passkeys.limit, says that this happened.
  --
  -- Nothing here commits. ORDS commits when the handler completes.

  c_add          constant varchar2(30) := 'passkeys.add';
  c_remove       constant varchar2(30) := 'passkeys.remove';
  c_signin       constant varchar2(30) := 'passkeys.signin';
  c_setup        constant varchar2(30) := 'passkeys.setup';
  c_limit        constant varchar2(30) := 'passkeys.limit';
  c_confirm      constant varchar2(30) := 'passkeys.confirm';
  c_self_serve   constant varchar2(30) := 'road.passkey.self_serve';

  -- The passkey domain in lower case, or null when passkeys are off.
  function domain return varchar2;
  -- True when p_origin is exactly one of the addresses in passkey.origins.
  function origin_allowed(p_origin in varchar2) return boolean;

  -- Public. HTTP status and body out.
  --
  -- A challenge to sign in with: 200 {challenge, domain, expires_in}, or 403 when passkeys are off.
  procedure signin_challenge(p_status out number, p_response out clob);
  -- {link} in. What the browser needs to create a passkey for the link's person (see new_challenge),
  -- 401 for a link that is unknown, used or expired, 403 when passkeys are off. Does not use up the link.
  procedure setup_challenge(p_body in clob, p_status out number, p_response out clob);

  -- Public. The principal_id of the person who is now signed in, or null when refused.
  --
  -- {credential_id, client_data_json, authenticator_data, signature}
  function sign_in(p_body in clob) return number;
  -- {link, credential_id, client_data_json, authenticator_data, public_key, public_key_algorithm, name?}
  -- Adds the passkey, uses up the link and deletes the person's other unused links.
  function use_link(p_body in clob) return number;

  -- Signed in, with the permission road.passkey.self_serve. Only ever the caller's own passkeys.
  --
  -- A token alone cannot add or remove a passkey. The body of both has a confirmation, which is either
  -- {credential_id, client_data_json, authenticator_data, signature}, made by one of the caller's
  -- passkeys with a challenge from confirm_options, or {password}. Anything else is refused with the rule
  -- CONFIRMATION_REFUSED, which does not say why. The reason is in road_decisions, under the action
  -- passkeys.confirm.
  --
  -- GET /passkeys/
  function list_passkeys return clob;
  -- GET /passkeys/challenge/: {challenge, domain, user: {id, name, display_name}, exclude, expires_in}.
  function new_challenge return clob;
  -- GET /passkeys/confirm/: {passkey: {challenge, domain, credential_ids}, password, expires_in}. passkey
  -- is null when the caller has none, and password is false when they cannot use one.
  function confirm_options return clob;
  -- POST /passkeys/, the body of use_link without the link, and a confirmation. Rules:
  -- CONFIRMATION_REFUSED, PASSKEY_LIMIT, PASSKEY_ALREADY_ADDED, PASSKEY_REFUSED.
  function add_passkey(p_body in json, p_idempotency_key in varchar2) return json;
  -- POST /passkeys/{id}/remove/, {confirmation}. Sets road_principals.credentials_changed_at and deletes
  -- the caller's unused setup links. Rules: CONFIRMATION_REFUSED, PASSKEY_NOT_FOUND.
  function remove_passkey(p_passkey_id in number, p_body in json, p_idempotency_key in varchar2) return json;

  -- For bin/make-setup-link.sh only, which runs as the schema owner. Not permission-gated, so never
  -- call it from a handler. Stores a link for an active person and cancels their unused ones.
  -- p_origin is the web address the link opens, which must be one that passkeys may use.
  procedure create_link(p_subject in varchar2, p_link_hash in raw, p_origin in varchar2);

  -- For email_api only, as it sends a setup email. Makes a link for an active person and returns its
  -- value, which is stored nowhere: put it in the email and forget it. Unlike create_link it leaves
  -- their other links alone, because anyone can ask for an email and could keep cancelling them.
  function new_email_link(p_principal_id in number) return varchar2;
end passkey_api;
/
