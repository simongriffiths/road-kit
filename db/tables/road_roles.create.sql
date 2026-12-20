-- A flat set of roles. No hierarchy and no inheritance, by decision: effective permissions are the
-- union across a principal's roles, and senior_clerk is granted the same permissions as clerk
-- rather than inheriting them (spec-patch-06 rule 2). Inheritance is where RBAC models become
-- unauditable.
--
-- is_reserved marks the road.* roles that gate the framework's own administration surface. An
-- application may rename, redefine or delete an unreserved role; road-kit finds its provisioning
-- default through road_config.default_principal_role rather than by hardcoding the name.
--
-- display_name is data, not code (section 4.4) -- it is what lets an application render "clerk" as
-- Clerk or Clerc without either string appearing in a handler.
-- ORA-955-tolerant, matching this table's own drop.sql -- see road-atlas F-10.
begin
  execute immediate q'[
    create table road_roles (
      role_name    varchar2(64 char) primary key,
      display_name varchar2(255 char),
      description  varchar2(4000 char),
      is_reserved  varchar2(1 char) default 'N' not null,
      constraint road_roles_reserved_ck check (is_reserved in ('Y','N'))
    )
  ]';
exception
  when others then
    if sqlcode != -955 then
      raise;
    end if;
end;
/

comment on table road_roles is
  'One role, in a flat set with no hierarchy (spec-patch-06 rule 2). Principals hold roles through road_principal_roles, and roles hold permissions through road_role_permissions.';
comment on column road_roles.role_name is
  'Name of the role, for example road.system_admin or user. Code and road_config default_principal_role refer to a role by this name.';
comment on column road_roles.display_name is
  'Name shown to people, for example System Administrator. Null if none was given.';
comment on column road_roles.description is
  'What the role is for, written for administrators.';
comment on column road_roles.is_reserved is
  'Y for the road.* roles, which gate the framework''s own administration. N for any other role, which an application may rename, redefine or delete.';
