create or replace package passkey_api_test as
  -- Links, challenges, the checks on a browser's response, ownership and permission. A real signature
  -- needs a private key, which PL/SQL cannot make, so accepted sign-ins are in
  -- test/endpoint/passkeys.test.mjs.
  procedure run_all;
end passkey_api_test;
/
