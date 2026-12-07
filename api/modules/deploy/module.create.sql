whenever oserror exit failure rollback
whenever sqlerror exit sql.sqlcode rollback

-- The upload route for deploy scripts (file-upload-and-ui-delivery-spec section 7.4):
--   POST /deploy/ui/{app}
--   body:    the file's bytes, Content-Type: application/octet-stream
--   headers: X-Upload-Token (from road_deploy_api.new_token), X-Asset-Path (relative path in the
--            build), X-Asset-Sha256 (hash made on the build machine), X-Asset-Type (served type)
-- No ORDS privilege: the one-time token is the protection, and between deploys no token is live,
-- so every request gets 401. The body must be sent as application/octet-stream: with curl's
-- default form type ORDS answers 500 before the handler runs.

begin
  ords.delete_module(p_module_name => 'hello_api.deploy');
exception
  when others then
    null;
end;
/

begin
  ords.define_module(
    p_module_name    => 'hello_api.deploy',
    p_base_path      => '/deploy/',
    p_items_per_page => 0,
    p_status         => 'PUBLISHED',
    p_comments       => 'ROAD deploy-only UI asset upload, protected by a one-time token'
  );
  ords.set_module_origins_allowed(
    p_module_name     => 'hello_api.deploy',
    p_origins_allowed => road_surface_api.origins_allowed);

  ords.define_template(
    p_module_name => 'hello_api.deploy',
    p_pattern     => 'ui/:app',
    p_priority    => 0,
    p_etag_type   => 'NONE',
    p_comments    => 'One UI asset of app :app'
  );

  ords.define_handler(
    p_module_name => 'hello_api.deploy',
    p_pattern     => 'ui/:app',
    p_method      => 'POST',
    p_source_type => ords.source_type_plsql,
    p_source      => q'[
declare
  l_status number;
begin
  road_ctx_pkg.end_request;
  road_deploy_api.receive(
    p_token         => :upload_token,
    p_app_name      => :app,
    p_relative_path => :asset_path,
    p_content_type  => :asset_type,
    p_checksum      => :asset_sha256,
    p_body          => :body,
    p_status        => l_status
  );
  :status_code := l_status;
end;]',
    p_comments    => 'Stores one built file through road_deploy_api.receive'
  );

  ords.define_parameter(p_module_name => 'hello_api.deploy', p_pattern => 'ui/:app', p_method => 'POST',
    p_name => 'X-Upload-Token', p_bind_variable_name => 'upload_token', p_source_type => 'HEADER',
    p_param_type => 'STRING', p_access_method => 'IN');
  ords.define_parameter(p_module_name => 'hello_api.deploy', p_pattern => 'ui/:app', p_method => 'POST',
    p_name => 'X-Asset-Path', p_bind_variable_name => 'asset_path', p_source_type => 'HEADER',
    p_param_type => 'STRING', p_access_method => 'IN');
  ords.define_parameter(p_module_name => 'hello_api.deploy', p_pattern => 'ui/:app', p_method => 'POST',
    p_name => 'X-Asset-Sha256', p_bind_variable_name => 'asset_sha256', p_source_type => 'HEADER',
    p_param_type => 'STRING', p_access_method => 'IN');
  ords.define_parameter(p_module_name => 'hello_api.deploy', p_pattern => 'ui/:app', p_method => 'POST',
    p_name => 'X-Asset-Type', p_bind_variable_name => 'asset_type', p_source_type => 'HEADER',
    p_param_type => 'STRING', p_access_method => 'IN');

  commit;
end;
/
