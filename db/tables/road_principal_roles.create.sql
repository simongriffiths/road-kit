-- Which roles a principal holds. No scope_key: an earlier draft carried one so roles could be
-- per-tenant, dropped on the decision that one primary email is one principal and no login spans
-- tenants (spec-patch-06 sections 4.3 and 9.3). An application needing per-tenant membership
-- carries its own dimension.
--
-- granted_by is always taken from road_ctx.principal_id, never from a request body.
-- ORA-955-tolerant, matching this table's own drop.sql -- see road-atlas F-10.
begin
  execute immediate q'[
    create table road_principal_roles (
      principal_id number not null references road_principals,
      role_name    varchar2(64 char) not null references road_roles,
      granted_at   timestamp with time zone default systimestamp not null,
      granted_by   number references road_principals,
      constraint road_principal_roles_pk primary key (principal_id, role_name)
    )
  ]';
exception
  when others then
    if sqlcode != -955 then
      raise;
    end if;
end;
/

comment on table road_principal_roles is
  'One role held by one principal (spec-patch-06 section 4.3). A principal''s permissions are the union of the permissions of its roles.';
comment on column road_principal_roles.principal_id is
  'The principal that holds the role.';
comment on column road_principal_roles.role_name is
  'The role held.';
comment on column road_principal_roles.granted_at is
  'When the role was granted.';
comment on column road_principal_roles.granted_by is
  'Principal who granted the role, from road_ctx_pkg.principal_id, never from a request body. Null for a grant made at deploy time, such as the bootstrap administrator''s.';
