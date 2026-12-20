-- The vocabulary application code checks. Handlers call road_ctx.require_permission('events.purge'),
-- never require_role -- because permissions are what make role composition a data change rather
-- than a release (spec-patch-06 section 6.1).
-- is_reserved marks a permission whose composition is framework- or application-owned rather than
-- an administrator's to change at runtime (spec-patch-07 rule 6). Read from this column, never
-- inferred from the permission_name -- events.purge is reserved and does not start with road.,
-- which is exactly the case a naming convention would get wrong (spec-patch-07 section 3.1).
-- ORA-955-tolerant, matching this table's own drop.sql -- see road-atlas F-10.
begin
  execute immediate q'[
    create table road_permissions (
      permission_name varchar2(64 char) primary key,
      description     varchar2(4000 char),
      is_reserved     varchar2(1 char) default 'N' not null,
      constraint road_permissions_reserved_ck check (is_reserved in ('Y','N'))
    )
  ]';
exception
  when others then
    if sqlcode != -955 then
      raise;
    end if;
end;
/

comment on table road_permissions is
  'One permission that application code checks with road_ctx_pkg.require_permission (spec-patch-06 section 6.1). Roles hold permissions through road_role_permissions.';
comment on column road_permissions.permission_name is
  'Name of the permission, for example road.role.grant or todo.purge. A permission that gates an ORDS module has the same name as the ORDS privilege, which is how a token''s scope is derived.';
comment on column road_permissions.description is
  'What the permission allows, written for administrators.';
comment on column road_permissions.is_reserved is
  'Y: which roles hold the permission is set by the framework or the application, and an administrator cannot attach or detach it at runtime (spec-patch-07 rule 6). N: an administrator may. Read from this column, never from the name.';
