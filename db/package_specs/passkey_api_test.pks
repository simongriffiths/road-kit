create or replace package passkey_api_test as
  -- Links, challenges, the checks on a browser's response, confirming before a change, limits, ownership
  -- and permission. PL/SQL cannot sign, so the suite holds one signature made beforehand. Signatures
  -- made for each run, and requests at the same moment, are in test/endpoint/passkeys.test.mjs.
  procedure run_all;
end passkey_api_test;
/
