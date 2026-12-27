create or replace package demo_activity_api_test as

  -- Tests for the demo's activity view: whose decisions it shows, that a non-disclosing rejection
  -- looks accepted, when a record's name is given, the filters and the paging. Same shape as
  -- demo_todo_api_test: it seeds its own principals and removes them, and their decisions, at the end.
  procedure run_all;

end demo_activity_api_test;
/
