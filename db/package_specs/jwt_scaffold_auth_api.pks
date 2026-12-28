create or replace package jwt_scaffold_auth_api as
  -- Mints a signed JWT. The optional overrides exist so the conformance suite can produce the
  -- NEGATIVE cases authentication-spec-v1.md section 12 requires -- expired, wrong issuer, wrong
  -- audience -- which cannot be built by tampering, because any edit breaks the signature and would
  -- test signature validation instead of the claim under test.
  --
  -- This widens nothing. issue_token already mints for any username with no password check, so
  -- anyone able to call it already holds schema access and could sign anything they liked. Scaffold
  -- only: authentication-spec-v1.md section 10 marks this profile development-use and not
  -- production ready, and these parameters retire with it.
  --
  -- Each override defaults to null, meaning "use JWT_SCAFFOLD_CONFIG".
  function issue_token(
    p_username    in varchar2,
    p_scope       in varchar2 default null,
    p_issuer      in varchar2 default null,
    p_audience    in varchar2 default null,
    p_ttl_minutes in number   default null
  ) return clob;

  function jwks_document return clob;

  procedure authenticate_json(
    p_body              in  clob,
    p_access_token      out varchar2,
    p_token_type        out varchar2,
    p_expires_in        out number,
    p_kid               out varchar2,
    p_error             out varchar2,
    p_error_description out varchar2,
    p_http_status       out number
  );

  -- Signing in with a passkey, and adding one with a setup link (spec-patch-20). passkey_api checks
  -- the request and says who the person is; the token is the one a password sign-in gives them.
  -- HTTP status and body out: 200 {access_token, token_type, expires_in, kid}, or 401
  -- {error, error_description}, which is the same whatever was refused.
  procedure passkey_sign_in(p_body in clob, p_status out number, p_response out clob);
  procedure passkey_setup(p_body in clob, p_status out number, p_response out clob);

  -- For passkey_api, which asks a signed-in person to confirm that it is them. Not for a handler.
  --
  -- True when the person has a password and password sign-in is on.
  function can_use_password(p_principal_id in number) return boolean;
  -- True when it is the person's password. A wrong one counts towards the sign-in lockout, in the
  -- caller's transaction: do not roll back afterwards. Always false when password sign-in is off.
  function password_ok(p_principal_id in number, p_password in varchar2) return boolean;

  -- How people can sign in, for the sign-in page: {password, passkey, passkey_domain}.
  function sign_in_methods return clob;
end jwt_scaffold_auth_api;
/
