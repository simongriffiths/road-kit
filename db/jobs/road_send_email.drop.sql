begin
  dbms_scheduler.drop_job('ROAD_SEND_EMAIL', force => true);
exception
  when others then
    if sqlcode != -27475 then
      raise;
    end if;
end;
/
