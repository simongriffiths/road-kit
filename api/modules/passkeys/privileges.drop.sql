whenever oserror exit failure rollback
whenever sqlerror exit failure rollback
begin
  ords.delete_privilege(p_name => 'road.passkey.self_serve');
  commit;
exception
  when others then
    null;
end;
/
