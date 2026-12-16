whenever oserror exit failure rollback
whenever sqlerror exit failure rollback

set serveroutput on size unlimited
begin
  ords.delete_module(p_module_name => 'hello_api.contract');
  commit;
exception
  when others then
    dbms_output.put_line('Note: Module may not exist - ' || sqlerrm);
end;
/
set serveroutput off
