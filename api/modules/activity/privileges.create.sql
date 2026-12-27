whenever oserror exit failure rollback
whenever sqlerror exit failure rollback

-- The ORDS gate to /api/v1/activity/, named as the permission activity.read so a token's scope,
-- derived from the principal's permissions, includes it. demo_activity_api checks the same
-- permission. One is enough, because the module has one view.

begin
  ords.delete_privilege(p_name => 'activity.read');
exception
  when others then
    null;
end;
/

declare
  l_roles    owa.vc_arr;
  l_patterns owa.vc_arr;
begin
  l_patterns(1) := '/api/v1/activity/*';
  ords.define_privilege(
    p_privilege_name => 'activity.read',
    p_roles          => l_roles,
    p_patterns       => l_patterns,
    p_label          => 'Demo activity',
    p_description    => 'Protects the demo application''s activity view'
  );
  commit;
end;
/
