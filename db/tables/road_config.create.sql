-- Framework configuration that must outlive the JWT scaffold. road-cal's only existing settings
-- table is JWT_SCAFFOLD_CONFIG, which is scaffold-specific and goes when the scaffold does, so
-- default_principal_role and its successors need somewhere else to live (build plan 1.3).
--
-- Deliberately a narrow key/value table rather than a column-per-setting: the settings this holds
-- are read one at a time by name, and adding one should not be a schema change.
-- ORA-955-tolerant, matching this table's own drop.sql (-942 there) -- see road-atlas F-10.
begin
  execute immediate q'[
    create table road_config (
      config_key   varchar2(128 char) primary key,
      config_value varchar2(4000 char),
      description  varchar2(4000 char),
      updated_at   timestamp with time zone default systimestamp not null
    )
  ]';
exception
  when others then
    if sqlcode != -955 then
      raise;
    end if;
end;
/

comment on table road_config is
  'One framework setting, read by name (build plan 1.3). deploy/create/95_data.sql adds the framework''s settings and never overwrites a row that already exists. A new setting is a new row, with no schema change.';
comment on column road_config.config_key is
  'Name of the setting, for example default_principal_role or agents.role.';
comment on column road_config.config_value is
  'Value of the setting, as text. Each reader interprets it: for example Y or N, a number of minutes, or a role name. Null means unset; description says what unset means for that setting.';
comment on column road_config.description is
  'What the setting does and what its values mean, written for operators.';
comment on column road_config.updated_at is
  'When the row last changed, set by trigger road_config_updated_at_trg.';
