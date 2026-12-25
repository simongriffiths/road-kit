create or replace package email_api_test as
  -- The queue, the emails and who gets them (spec-patch-20 part 2). Sends nothing: email_api.test_on
  -- keeps each message in memory, and everything is rolled back, so the scheduler job sees none of it.
  procedure run_all;
end email_api_test;
/
