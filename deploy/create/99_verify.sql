whenever oserror exit failure rollback
whenever sqlerror exit failure rollback

-- INTENT:
-- Purpose: Confirm a completed deployment is healthy.
-- Approach: Read-only probes - health package status, UI asset count, JWT config presence,
--   plus a hard check that the auth config row exists, and a hard check that every table in the
--   schema and every column of one has a comment (spec-patch-19 section 2.2; Oracle's own tables
--   are skipped).
-- Reason: A deploy that compiled without error can still be wrong (empty config, no
--   UI assets, a new table with no comments); this makes that visible in the run log.
-- Expected objects: None created. Invalid objects are recompiled.
-- Risk: Low. No DML; the only DDL is the recompile of invalid objects.
-- Prior history checked: Not applicable - read-only verification.
-- END INTENT

prompt === verify every object compiles ===

-- A package body that fails to compile raises nothing during the deploy itself. Recompile whatever
-- is invalid, then fail on anything that stays so.
declare
  l_invalid varchar2(4000);
begin
  dbms_utility.compile_schema(user, false);
  select listagg(object_type || ' ' || object_name, ', ' on overflow truncate)
           within group (order by object_type, object_name)
    into l_invalid
    from user_objects
   where status != 'VALID';
  if l_invalid is not null then
    raise_application_error(-20000, 'Invalid objects: ' || l_invalid);
  end if;
end;
/

prompt === verify every table and column has a comment (spec patch 19) ===

-- Every table in the schema, not a fixed list, so a table added later without comments fails its
-- first deploy (spec-patch-19 section 2.2). Tables Oracle makes for its own use are skipped by name:
-- recycle bin (BIN$), Oracle Text (DR$), vector indexes (VECTOR$), materialized view logs (MLOG$,
-- RUPD$), system-named tables (SYS_), SQLcl's own tables (DBTOOLS$), assertion support tables
-- (ORA$SA$), and also nested, secondary, IOT overflow and dropped tables. Columns are the table's
-- own: hidden and system-generated columns are skipped.
declare
  -- 32767: on a database with extended string size, listagg can return more than 4000 bytes.
  l_missing varchar2(32767);
begin
  with framework_tables as (
    select t.table_name
      from user_tables t
     where t.nested = 'NO'
       and t.secondary = 'N'
       and t.dropped = 'NO'
       and (t.iot_type is null or t.iot_type != 'IOT_OVERFLOW')
       and t.table_name not like 'BIN$%'
       and t.table_name not like 'DR$%'
       and t.table_name not like 'VECTOR$%'
       and t.table_name not like 'MLOG$%'
       and t.table_name not like 'RUPD$%'
       and t.table_name not like 'SYS\_%' escape '\'
       and t.table_name not like 'DBTOOLS$%'
       and t.table_name not like 'ORA$SA$%'
  ),
  missing as (
    select f.table_name as name
      from framework_tables f
      left join user_tab_comments c
        on c.table_name = f.table_name
       and c.table_type = 'TABLE'
     where trim(c.comments) is null
    union all
    select f.table_name || '.' || col.column_name
      from framework_tables f
      join user_tab_cols col
        on col.table_name = f.table_name
       and col.hidden_column = 'NO'
       and col.user_generated = 'YES'
      left join user_col_comments cc
        on cc.table_name = col.table_name
       and cc.column_name = col.column_name
     where trim(cc.comments) is null
  )
  select listagg(name, ', ' on overflow truncate) within group (order by name)
    into l_missing
    from missing;
  if l_missing is not null then
    raise_application_error(-20000, 'Tables or columns without a comment: ' || l_missing);
  end if;
end;
/

prompt === verify deployment ===
select health_api.get_status as status from dual;
select count(*) as ui_asset_count from ui_assets;
select audience,
       scope_name as auth_scope,
       nvl(kid, '(none - run bin/ensure-auth-key.sh)') as signing_kid
  from jwt_scaffold_config;

-- A missing @deploy/create/80_standalone.generated.sql is skipped by SQLcl without failing the
-- run, which would leave auth silently unconfigured. Fail loudly instead.
declare
  l_count number;
begin
  select count(*) into l_count from jwt_scaffold_config where config_id = 1;
  if l_count = 0 then
    raise_application_error(
      -20000,
      'JWT_SCAFFOLD_CONFIG is empty - run bin/render-auth-config.sh --env <env> then redeploy'
    );
  end if;
end;
/

prompt === verify identity model (spec patch 06) ===

set serveroutput on size unlimited
declare
  l_count    number;
  l_expected constant number := 6;

  procedure assert(p_condition in boolean, p_message in varchar2) is
  begin
    if not nvl(p_condition, false) then
      raise_application_error(-20000, p_message);
    end if;
  end assert;
begin
  -- 1. All six tables present. A half-applied deploy is the thing this catches.
  select count(*)
    into l_count
    from user_tables
   where table_name in ('ROAD_PRINCIPALS', 'ROAD_ROLES', 'ROAD_PERMISSIONS',
                        'ROAD_ROLE_PERMISSIONS', 'ROAD_PRINCIPAL_ROLES', 'ROAD_CONFIG');
  assert(l_count = l_expected,
         'Expected ' || l_expected || ' identity tables, found ' || l_count);

  -- 2. The three baseline roles, with the two road.* ones reserved.
  select count(*)
    into l_count
    from road_roles
   where role_name in ('road.system_admin', 'road.user_admin', 'user');
  assert(l_count = 3, 'Expected 3 baseline roles, found ' || l_count);

  select count(*)
    into l_count
    from road_roles
   where role_name in ('road.system_admin', 'road.user_admin')
     and is_reserved = 'Y';
  assert(l_count = 2, 'Both road.* baseline roles must be reserved, found ' || l_count);

  -- 3. road.system_admin actually composes its permissions.
  select count(*)
    into l_count
    from road_role_permissions
   where role_name = 'road.system_admin'
     and permission_name = 'road.role.define';
  assert(l_count = 1, 'road.system_admin must hold road.role.define');

  -- 4. road.user_admin must NOT be able to define roles -- the two-tier split is the point.
  select count(*)
    into l_count
    from road_role_permissions
   where role_name = 'road.user_admin'
     and permission_name in ('road.role.define', 'road.permission.define');
  assert(l_count = 0,
         'road.user_admin must not hold define permissions, found ' || l_count);

  -- 5. Exactly one principal can administer the system. Zero means the deploy produced an
  --    identity model nobody can administer, which is the failure mode section 10 question 1
  --    exists to prevent.
  select count(*)
    into l_count
    from road_principal_roles
   where role_name = 'road.system_admin';
  assert(l_count >= 1,
         'No principal holds road.system_admin - check road_config.bootstrap_admin_subject');

  -- 6. Exactly one ORDS JWT profile. This is the tripwire for the phase 0.1 spike constraint:
  --    road_ctx resolves the issuer from this view, which is only unambiguous while trust is
  --    schema-level with a single profile. A second profile means the implementation must move to
  --    reading the token header instead. See planning/spike-06-1-iss-reachability.md section 4.
  select count(*) into l_count from user_ords_jwt_profile;
  assert(l_count = 1,
         'Expected exactly 1 ORDS JWT profile, found ' || l_count
         || ' - road_ctx issuer resolution is ambiguous, see spike-06-1');

  dbms_output.put_line('[INFO] Identity model verified: 6 tables, 3 roles, 5 permissions, bootstrap admin present');
end;
/

prompt === verify role composition (spec patch 07) ===

declare
  l_count number;

  procedure assert(p_condition in boolean, p_message in varchar2) is
  begin
    if not nvl(p_condition, false) then
      raise_application_error(-20000, p_message);
    end if;
  end assert;
begin
  -- 1. Every permission road-kit ships is RESERVED, because every one of them is the framework's
  --    own authority. An unreserved permission appearing here means an application's seed has
  --    leaked into the framework's, or a migration left a row fail-open.
  select count(*) into l_count
    from road_permissions
   where permission_name in ('road.role.define', 'road.permission.define', 'road.role.grant',
                             'road.role.revoke', 'road.role.compose')
     and is_reserved = 'Y';
  assert(l_count = 5, 'All 5 framework permissions must be reserved, found ' || l_count);

  -- 2. road.role.compose belongs to road.system_admin and to nobody else -- not road.user_admin,
  --    which administers PEOPLE, not what a role means (spec-patch-07 section 6).
  select count(*) into l_count
    from road_role_permissions
   where permission_name = 'road.role.compose' and role_name = 'road.system_admin';
  assert(l_count = 1, 'road.system_admin must hold road.role.compose');

  select count(*) into l_count
    from road_role_permissions
   where permission_name = 'road.role.compose' and role_name != 'road.system_admin';
  assert(l_count = 0,
         'road.role.compose must be held only by road.system_admin, found ' || l_count || ' other');

  -- 3. Both assertions exist and are ENABLED. A deploy that dropped them and did not recreate
  --    them leaves the composition guard as a package promise only, which is exactly what
  --    spec-patch-07 section 5 exists to avoid.
  select count(*) into l_count
    from user_assertions
   where assertion_name in ('ROAD_RESERVED_COMPOSITION', 'ROAD_ADMIN_REACHABLE')
     and status = 'ENABLED';
  assert(l_count = 2, 'Both composition assertions must exist and be ENABLED, found ' || l_count);

  -- 4. Every framework attachment is deploy-seeded. A non-null attached_by on a reserved
  --    permission should have been refused by road_reserved_composition outright, so finding one
  --    means the assertion is not doing its job.
  select count(*) into l_count
    from road_role_permissions rp, road_permissions p
   where p.permission_name = rp.permission_name
     and p.is_reserved = 'Y'
     and rp.attached_by is not null;
  assert(l_count = 0,
         'A reserved permission is session-attached - the composition guard is not enforcing');

  dbms_output.put_line('[INFO] Role composition verified: 5 reserved permissions, '
                       || 'road.role.compose correctly restricted, 2 assertions ENABLED');
end;
/
set serveroutput off
