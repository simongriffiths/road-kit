-- INTENT
-- Purpose: S1 done-check. The database fetches its own spike JWKS over HTTPS, as ADMIN. Read-only.
-- Approach: utl_http begin_request / get_response / read_text, no wallet.
-- Expected: HTTP 200 and the JWKS JSON with kid spike-oauth2-*.
set serveroutput on size unlimited
declare
  l_req  utl_http.req;
  l_resp utl_http.resp;
  l_text varchar2(32767);
  l_body varchar2(32767);
begin
  l_req := utl_http.begin_request(
    'https://GEB0D0F36A9A4B0-ROADKITDB.adb.uk-cardiff-1.oraclecloudapps.com/ords/spike_oauth2/idp/certs');
  l_resp := utl_http.get_response(l_req);
  dbms_output.put_line('HTTP ' || l_resp.status_code || ' ' || l_resp.reason_phrase);
  begin
    loop
      utl_http.read_text(l_resp, l_text, 32767);
      l_body := l_body || l_text;
    end loop;
  exception
    when utl_http.end_of_body then
      utl_http.end_response(l_resp);
  end;
  dbms_output.put_line('kid ' || json_value(l_body, '$.keys[0].kid') || ', keys ' ||
                       json_object_t.parse(l_body).get_array('keys').get_size || ', length ' || length(l_body));
  dbms_output.put_line(substr(l_body, 1, 200));
end;
/
