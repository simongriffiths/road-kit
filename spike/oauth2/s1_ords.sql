-- INTENT
-- Purpose: S1 of the OAuth 2.0 / DDS spike. Publish the spike issuer over ORDS:
--   https://<roadkitdb ORDS host>/ords/spike_oauth2/idp/{certs,token,login}.
-- Approach: As ADMIN through ORDS_ADMIN, whose subprograms take P_SCHEMA in ORDS 26.3.2, so no
--   connection as SPIKE_OAUTH2 (and no password for it) is needed. REST-enable SPIKE_OAUTH2 with URL
--   mapping spike_oauth2, then define module spike_oauth2.idp at /idp/ with no ORDS privilege: the
--   endpoints are public. token and login are gated by the client secret inside the package.
-- Expected: module PUBLISHED with three templates and handlers.
-- Undo: spike/oauth2/s1_drop.sql.
whenever oserror exit failure rollback
whenever sqlerror exit failure rollback

begin
  ords_admin.enable_schema(
    p_enabled             => true,
    p_schema              => 'SPIKE_OAUTH2',
    p_url_mapping_type    => 'BASE_PATH',
    p_url_mapping_pattern => 'spike_oauth2',
    p_auto_rest_auth      => false
  );
  commit;
end;
/

declare
  c_schema constant varchar2(30) := 'SPIKE_OAUTH2';
  c_module constant varchar2(30) := 'spike_oauth2.idp';
begin
  begin
    ords_admin.delete_module(p_schema => c_schema, p_module_name => c_module);
  exception
    when others then
      null; -- not there yet
  end;

  ords_admin.define_module(
    p_schema         => c_schema,
    p_module_name    => c_module,
    p_base_path      => '/idp/',
    p_items_per_page => 0,
    p_status         => 'PUBLISHED',
    p_comments       => 'OAuth 2.0 spike issuer (planning/spike-oauth2-end-user-context.md). Public.'
  );

  ords_admin.define_template(p_schema => c_schema, p_module_name => c_module, p_pattern => 'certs');
  ords_admin.define_handler(
    p_schema      => c_schema,
    p_module_name => c_module,
    p_pattern     => 'certs',
    p_method      => 'GET',
    p_source_type => ords.source_type_plsql,
    p_source      => 'begin spike_oauth2.spike_idp.certs_endpoint; end;',
    p_comments    => 'JWKS'
  );

  ords_admin.define_template(p_schema => c_schema, p_module_name => c_module, p_pattern => 'token');
  ords_admin.define_handler(
    p_schema      => c_schema,
    p_module_name => c_module,
    p_pattern     => 'token',
    p_method      => 'POST',
    p_source_type => ords.source_type_plsql,
    p_source      => 'begin spike_oauth2.spike_idp.token_endpoint(p_body => :body_text); end;',
    p_comments    => 'client_credentials -> database-access token (aud db_app)'
  );

  ords_admin.define_template(p_schema => c_schema, p_module_name => c_module, p_pattern => 'login');
  ords_admin.define_handler(
    p_schema      => c_schema,
    p_module_name => c_module,
    p_pattern     => 'login',
    p_method      => 'POST',
    p_source_type => ords.source_type_plsql,
    p_source      => 'begin spike_oauth2.spike_idp.login_endpoint(p_body => :body_text); end;',
    p_comments    => '{username, client_secret} -> end-user token (aud ords_client)'
  );

  commit;
end;
/

select parsing_schema, pattern, status from dba_ords_schemas where parsing_schema = 'SPIKE_OAUTH2';
select m.name module, m.uri_prefix, m.status, t.uri_template, h.method
  from dba_ords_modules m
  join dba_ords_templates t on t.module_id = m.id
  join dba_ords_handlers h on h.template_id = t.id
 where m.schema_id = (select id from dba_ords_schemas where parsing_schema = 'SPIKE_OAUTH2')
 order by t.uri_template, h.method;
