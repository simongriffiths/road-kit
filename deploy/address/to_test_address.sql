-- INTENT:
-- Purpose: Move road-kit dev's passkeys and setup links to https://test.simongriffiths.io.
-- Approach: Three road_config rows, each only if it holds the expected value. All or nothing, then a check.
-- Reason: The dev app gets its own web address, through the Cloudflare Worker road-kit-test.
-- Expected objects: None. Rows passkey.domain, passkey.origins and email.setup_url of ROAD_CONFIG.
-- Risk: Medium. Passkeys made at the Oracle address stop working, but stay in the table. Passwords still work.
-- Prior history checked: the proxy and its address must be in place first (spec/authentication-spec-v1.md section 11.5.3). to_oracle_address.sql is the reverse.
-- END INTENT
whenever sqlerror exit failure rollback
set serveroutput on size unlimited
set define off

declare
  procedure change(p_key in varchar2, p_from in varchar2, p_to in varchar2) is
  begin
    update road_config set config_value = p_to where config_key = p_key and config_value = p_from;
    if sql%rowcount != 1 then
      raise_application_error(-20001, p_key || ' does not hold the expected value. Nothing was changed.');
    end if;
  end change;
begin
  change('passkey.domain', 'geb0d0f36a9a4b0-roadkitdb.adb.uk-cardiff-1.oraclecloudapps.com',
         'test.simongriffiths.io');
  change('passkey.origins', 'https://geb0d0f36a9a4b0-roadkitdb.adb.uk-cardiff-1.oraclecloudapps.com',
         'https://test.simongriffiths.io');
  change('email.setup_url', 'https://geb0d0f36a9a4b0-roadkitdb.adb.uk-cardiff-1.oraclecloudapps.com/ords/hello_api/ui/hello_world/setup',
         'https://test.simongriffiths.io/setup');
  if not passkey_api.origin_allowed('https://test.simongriffiths.io') or email_api.not_ready is not null then
    raise_application_error(-20001, 'Nothing was changed: ' || nvl(email_api.not_ready, 'the address is not allowed'));
  end if;
  commit;
  dbms_output.put_line('OK: passkeys and setup links now use https://test.simongriffiths.io');
end;
/

select config_key, config_value from road_config
 where config_key in ('passkey.domain', 'passkey.origins', 'email.setup_url') order by 1;
