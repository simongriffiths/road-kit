create or replace package email_api as
  -- Emails for passkey sign-in: the setup link and the "a passkey was added" notice (spec-patch-20
  -- part 2). A request only adds a row to email_queue. The scheduler job ROAD_SEND_EMAIL sends it.
  --
  -- Settings in road_config, written by bin/render-auth-config.sh's template:
  --   email.host, email.port   the mail server.
  --   email.sender             the From address, which the mail provider must have approved.
  --   email.sender_name        the app's name, used as the sender's name and in the text.
  --   email.credential         the credential that bin/set-mail-credential.sh saves.
  --   email.setup_url          the page a setup link opens, on an address in passkey.origins.
  --   email.daily_limit        most emails in 24 hours, 1 to 99. Default 50. Setup links may use 80% of
  --                            it, so that people asking for links cannot stop the passkey notices.
  -- Email is on when passkeys are on, the settings are there and the credential exists.
  --
  -- No email goes to a domain reserved for tests and examples (.test, .invalid, .example, .localhost,
  -- example.com, example.net, example.org). Test people have addresses there, so a test can queue an
  -- email for the real job without sending one.

  function is_on return boolean;
  -- What is missing, in words, or null when email is on.
  function not_ready return varchar2;

  -- Public. {email} in. 403 when passkeys or email are off, 400 when there is no email text, and
  -- otherwise always the same 200: it does not say whether the address is known. One person can be sent
  -- 3 links an hour and 5 in 24 hours. A link that could not be sent within 1 hour is given up.
  procedure request_setup_link(p_body in clob, p_status out number, p_response out clob);

  -- Public. A page that says which emails the app sends, and why. Every email names it in its
  -- List-Unsubscribe header: without an https address there, OCI Email Delivery adds a link of its own
  -- that stops all email to the person, setup links too. Works when email is off, and changes nothing.
  function about_page return varchar2;

  -- Queues the notice, if email is on and the person has an address. One person gets at most 5 in 24
  -- hours, so that adding passkeys cannot use up the day's email. Never raises an error.
  procedure queue_passkey_added(p_principal_id in number);

  -- For the scheduler job. Sends what is due, and deletes old rows. Commits.
  procedure send_queue;

  -- For bin/send-test-email.sh. Sends one email now and returns the mail server's answer. Not
  -- permission-gated, so never call it from a handler.
  function send_test(p_to in varchar2) return varchar2;

  -- For email_api_test. Until test_off, this session opens no connection, keeps the last message in
  -- memory, counts the credential as saved, and does not commit. p_error makes every send fail with it.
  procedure test_on(p_error in varchar2 default null);
  procedure test_off;
  function test_message return varchar2;
end email_api;
/
