whenever oserror exit failure rollback
whenever sqlerror exit failure rollback

begin
  ords.delete_module(p_module_name => 'hello_api.admin');
exception
  when others then
    null;
end;
/

commit;
