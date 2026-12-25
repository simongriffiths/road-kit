whenever oserror exit failure rollback
whenever sqlerror exit failure rollback

-- The ORDS gate to /api/v1/passkeys/, named as the permission road.passkey.self_serve so a token's scope,
-- derived from the principal's permissions, includes it (spec-patch-09 section 4.2).

begin
  ords.delete_privilege(p_name => 'road.passkey.self_serve');
exception
  when others then
    null;
end;
/

declare
  l_roles    owa.vc_arr;
  l_patterns owa.vc_arr;
begin
  l_patterns(1) := '/api/v1/passkeys/*';
  ords.define_privilege(
    p_privilege_name => 'road.passkey.self_serve',
    p_roles          => l_roles,
    p_patterns       => l_patterns,
    p_label          => 'ROAD passkeys',
    p_description    => 'Protects the endpoints for a person''s own passkeys (spec-patch-20)'
  );
  commit;
end;
/
