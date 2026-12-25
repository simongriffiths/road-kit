whenever oserror exit failure rollback
whenever sqlerror exit failure rollback

begin
  ords.enable_schema(
    p_enabled             => true,
    p_schema              => user,
    p_url_mapping_type    => 'BASE_PATH',
    p_url_mapping_pattern => 'hello_api',
    p_auto_rest_auth      => false
  );
exception
  when others then
    null;
end;
/

begin
  ords.delete_module(p_module_name => 'hello_api.auth');
exception
  when others then
    null;
end;
/

-- The ORDS JWT profile is NOT managed here. It is registered by
-- deploy/create/80_standalone.generated.sql, from the same JWT_SCAFFOLD_CONFIG row it seeds,
-- so config and profile can never drift apart. The profile is schema-level configuration, not
-- module state. See planning/spec-patch-04-auth-config-derivation.md section 5.3.

begin
  ords.define_module(
    p_module_name    => 'hello_api.auth',
    p_base_path      => '/jwt-auth/',
    p_items_per_page => 0,
    p_status         => 'PUBLISHED',
    p_comments       => 'ROAD development-only JWT scaffold'
  );
  ords.set_module_origins_allowed(
    p_module_name     => 'hello_api.auth',
    p_origins_allowed => road_surface_api.origins_allowed);

  ords.define_template(
    p_module_name => 'hello_api.auth',
    p_pattern     => 'login',
    p_comments    => 'JWT scaffold login endpoint'
  );

  ords.define_handler(
    p_module_name   => 'hello_api.auth',
    p_pattern       => 'login',
    p_method        => 'POST',
    p_mimes_allowed => 'application/json',
    p_source_type   => ords.source_type_plsql,
    p_source        => q'[
      begin
        road_ctx_pkg.end_request;
        jwt_scaffold_auth_api.authenticate_json(
          p_body              => :body_text,
          p_access_token      => :access_token,
          p_token_type        => :token_type,
          p_expires_in        => :expires_in,
          p_kid               => :kid,
          p_error             => :error,
          p_error_description => :error_description,
          p_http_status       => :status
        );
      end;
    ]',
    p_comments      => 'Accepts username/password JSON and returns a JWT'
  );

  ords.define_parameter(
    p_module_name        => 'hello_api.auth',
    p_pattern            => 'login',
    p_method             => 'POST',
    p_name               => 'X-APEX-STATUS-CODE',
    p_bind_variable_name => 'status',
    p_source_type        => 'HEADER',
    p_param_type         => 'INT',
    p_access_method      => 'OUT',
    p_comments           => 'HTTP status code'
  );

  ords.define_parameter(
    p_module_name        => 'hello_api.auth',
    p_pattern            => 'login',
    p_method             => 'POST',
    p_name               => 'access_token',
    p_bind_variable_name => 'access_token',
    p_source_type        => 'RESPONSE',
    p_param_type         => 'STRING',
    p_access_method      => 'OUT'
  );

  ords.define_parameter(
    p_module_name        => 'hello_api.auth',
    p_pattern            => 'login',
    p_method             => 'POST',
    p_name               => 'token_type',
    p_bind_variable_name => 'token_type',
    p_source_type        => 'RESPONSE',
    p_param_type         => 'STRING',
    p_access_method      => 'OUT'
  );

  ords.define_parameter(
    p_module_name        => 'hello_api.auth',
    p_pattern            => 'login',
    p_method             => 'POST',
    p_name               => 'expires_in',
    p_bind_variable_name => 'expires_in',
    p_source_type        => 'RESPONSE',
    p_param_type         => 'INT',
    p_access_method      => 'OUT'
  );

  ords.define_parameter(
    p_module_name        => 'hello_api.auth',
    p_pattern            => 'login',
    p_method             => 'POST',
    p_name               => 'kid',
    p_bind_variable_name => 'kid',
    p_source_type        => 'RESPONSE',
    p_param_type         => 'STRING',
    p_access_method      => 'OUT'
  );

  ords.define_parameter(
    p_module_name        => 'hello_api.auth',
    p_pattern            => 'login',
    p_method             => 'POST',
    p_name               => 'error',
    p_bind_variable_name => 'error',
    p_source_type        => 'RESPONSE',
    p_param_type         => 'STRING',
    p_access_method      => 'OUT'
  );

  ords.define_parameter(
    p_module_name        => 'hello_api.auth',
    p_pattern            => 'login',
    p_method             => 'POST',
    p_name               => 'error_description',
    p_bind_variable_name => 'error_description',
    p_source_type        => 'RESPONSE',
    p_param_type         => 'STRING',
    p_access_method      => 'OUT'
  );

  ords.define_template(
    p_module_name => 'hello_api.auth',
    p_pattern     => '.well-known/jwks.json',
    p_comments    => 'JWT scaffold JWKS endpoint'
  );

  ords.define_handler(
    p_module_name => 'hello_api.auth',
    p_pattern     => '.well-known/jwks.json',
    p_method      => 'GET',
    p_source_type => ords.source_type_media,
    p_source      => q'[
      select 'application/json' as "Content-Type",
             jwt_scaffold_auth_api.jwks_document() as blob
        from dual
    ]',
    p_comments    => 'Returns the active RSA public key as JWKS'
  );

  -- Passkeys (spec-patch-20). They are in this module so that external_oidc, which removes it, leaves
  -- none of them live. A setup link's value arrives in a request body, never in a URL, and nothing
  -- here records a body.

  ords.define_template(p_module_name => 'hello_api.auth', p_pattern => 'methods');
  ords.define_handler(
    p_module_name   => 'hello_api.auth',
    p_pattern       => 'methods',
    p_method        => 'GET',
    p_source_type   => ords.source_type_plsql,
    p_comments      => 'Which ways of signing in are on',
    p_source        => q'[
      declare
        l_status         number := 200;
        l_body           clob;
        l_status_code    number;
        l_error_response clob;
      begin
        road_ctx_pkg.end_request;
        l_body := jwt_scaffold_auth_api.sign_in_methods;
        owa_util.mime_header('application/json', false);
        htp.p('Cache-Control: no-store');
        owa_util.status_line(l_status, null, true);
        htp.p(l_body);
      exception
        when others then
          error_api.handle_unknown(sqlerrm, dbms_utility.format_error_backtrace,
                                   'auth.methods', l_status_code, l_error_response);
          owa_util.status_line(l_status_code);
          htp.p(l_error_response);
      end;
    ]');

  ords.define_template(p_module_name => 'hello_api.auth', p_pattern => 'passkey/challenge');
  ords.define_handler(
    p_module_name   => 'hello_api.auth',
    p_pattern       => 'passkey/challenge',
    p_method        => 'POST',
    p_source_type   => ords.source_type_plsql,
    p_comments      => 'A challenge to sign in with',
    p_source        => q'[
      declare
        l_status         number := 200;
        l_body           clob;
        l_status_code    number;
        l_error_response clob;
      begin
        road_ctx_pkg.end_request;
        passkey_api.signin_challenge(l_status, l_body);
        owa_util.mime_header('application/json', false);
        htp.p('Cache-Control: no-store');
        owa_util.status_line(l_status, null, true);
        htp.p(l_body);
      exception
        when others then
          error_api.handle_unknown(sqlerrm, dbms_utility.format_error_backtrace,
                                   'auth.passkey_challenge', l_status_code, l_error_response);
          owa_util.status_line(l_status_code);
          htp.p(l_error_response);
      end;
    ]');

  ords.define_template(p_module_name => 'hello_api.auth', p_pattern => 'passkey/login');
  ords.define_handler(
    p_module_name   => 'hello_api.auth',
    p_pattern       => 'passkey/login',
    p_method        => 'POST',
    p_mimes_allowed => 'application/json',
    p_source_type   => ords.source_type_plsql,
    p_comments      => 'Signs in with a passkey and returns a JWT',
    p_source        => q'[
      declare
        l_status         number := 200;
        l_body           clob;
        l_status_code    number;
        l_error_response clob;
      begin
        road_ctx_pkg.end_request;
        jwt_scaffold_auth_api.passkey_sign_in(:body_text, l_status, l_body);
        owa_util.mime_header('application/json', false);
        htp.p('Cache-Control: no-store');
        owa_util.status_line(l_status, null, true);
        htp.p(l_body);
      exception
        when others then
          error_api.handle_unknown(sqlerrm, dbms_utility.format_error_backtrace,
                                   'auth.passkey_login', l_status_code, l_error_response);
          owa_util.status_line(l_status_code);
          htp.p(l_error_response);
      end;
    ]');

  ords.define_template(p_module_name => 'hello_api.auth', p_pattern => 'setup/challenge');
  ords.define_handler(
    p_module_name   => 'hello_api.auth',
    p_pattern       => 'setup/challenge',
    p_method        => 'POST',
    p_mimes_allowed => 'application/json',
    p_source_type   => ords.source_type_plsql,
    p_comments      => 'A challenge to create a passkey, for a setup link',
    p_source        => q'[
      declare
        l_status         number := 200;
        l_body           clob;
        l_status_code    number;
        l_error_response clob;
      begin
        road_ctx_pkg.end_request;
        passkey_api.setup_challenge(:body_text, l_status, l_body);
        owa_util.mime_header('application/json', false);
        htp.p('Cache-Control: no-store');
        owa_util.status_line(l_status, null, true);
        htp.p(l_body);
      exception
        when others then
          error_api.handle_unknown(sqlerrm, dbms_utility.format_error_backtrace,
                                   'auth.setup_challenge', l_status_code, l_error_response);
          owa_util.status_line(l_status_code);
          htp.p(l_error_response);
      end;
    ]');

  ords.define_template(p_module_name => 'hello_api.auth', p_pattern => 'setup/passkey');
  ords.define_handler(
    p_module_name   => 'hello_api.auth',
    p_pattern       => 'setup/passkey',
    p_method        => 'POST',
    p_mimes_allowed => 'application/json',
    p_source_type   => ords.source_type_plsql,
    p_comments      => 'Adds a passkey with a setup link and returns a JWT',
    p_source        => q'[
      declare
        l_status         number := 200;
        l_body           clob;
        l_status_code    number;
        l_error_response clob;
      begin
        road_ctx_pkg.end_request;
        jwt_scaffold_auth_api.passkey_setup(:body_text, l_status, l_body);
        owa_util.mime_header('application/json', false);
        htp.p('Cache-Control: no-store');
        owa_util.status_line(l_status, null, true);
        htp.p(l_body);
      exception
        when others then
          error_api.handle_unknown(sqlerrm, dbms_utility.format_error_backtrace,
                                   'auth.setup_passkey', l_status_code, l_error_response);
          owa_util.status_line(l_status_code);
          htp.p(l_error_response);
      end;
    ]');

  ords.define_template(p_module_name => 'hello_api.auth', p_pattern => 'setup/email');
  ords.define_handler(
    p_module_name   => 'hello_api.auth',
    p_pattern       => 'setup/email',
    p_method        => 'POST',
    p_mimes_allowed => 'application/json',
    p_source_type   => ords.source_type_plsql,
    p_comments      => 'Asks for an email with a setup link',
    p_source        => q'[
      declare
        l_status         number := 200;
        l_body           clob;
        l_status_code    number;
        l_error_response clob;
      begin
        road_ctx_pkg.end_request;
        email_api.request_setup_link(:body_text, l_status, l_body);
        owa_util.mime_header('application/json', false);
        htp.p('Cache-Control: no-store');
        owa_util.status_line(l_status, null, true);
        htp.p(l_body);
      exception
        when others then
          error_api.handle_unknown(sqlerrm, dbms_utility.format_error_backtrace,
                                   'auth.setup_email', l_status_code, l_error_response);
          owa_util.status_line(l_status_code);
          htp.p(l_error_response);
      end;
    ]');

  -- The page in every email's List-Unsubscribe header. POST gives the same answer and changes nothing,
  -- for a mail service that sends a one-click unsubscribe request.
  ords.define_template(p_module_name => 'hello_api.auth', p_pattern => 'emails');
  ords.define_handler(
    p_module_name   => 'hello_api.auth',
    p_pattern       => 'emails',
    p_method        => 'GET',
    p_source_type   => ords.source_type_plsql,
    p_comments      => 'Which emails this app sends, and why',
    p_source        => q'[
      declare
        l_status         number := 200;
        l_body           clob;
        l_status_code    number;
        l_error_response clob;
      begin
        road_ctx_pkg.end_request;
        l_body := email_api.about_page;
        owa_util.mime_header('text/html', false, 'UTF-8');
        htp.p('Cache-Control: no-store');
        owa_util.status_line(l_status, null, true);
        htp.p(l_body);
      exception
        when others then
          error_api.handle_unknown(sqlerrm, dbms_utility.format_error_backtrace,
                                   'auth.emails', l_status_code, l_error_response);
          owa_util.status_line(l_status_code);
          htp.p(l_error_response);
      end;
    ]');

  ords.define_handler(
    p_module_name   => 'hello_api.auth',
    p_pattern       => 'emails',
    p_method        => 'POST',
    p_source_type   => ords.source_type_plsql,
    p_comments      => 'The same page as GET',
    p_source        => q'[
      declare
        l_status         number := 200;
        l_body           clob;
        l_status_code    number;
        l_error_response clob;
      begin
        road_ctx_pkg.end_request;
        l_body := email_api.about_page;
        owa_util.mime_header('text/html', false, 'UTF-8');
        htp.p('Cache-Control: no-store');
        owa_util.status_line(l_status, null, true);
        htp.p(l_body);
      exception
        when others then
          error_api.handle_unknown(sqlerrm, dbms_utility.format_error_backtrace,
                                   'auth.emails', l_status_code, l_error_response);
          owa_util.status_line(l_status_code);
          htp.p(l_error_response);
      end;
    ]');

  commit;
end;
/

