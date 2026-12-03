create or replace package body ui_assets_api as
  c_empty_sha256 constant varchar2(64) :=
    'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855';

  function sha256_of(p_content in blob) return varchar2 is
  begin
    if p_content is null or dbms_lob.getlength(p_content) = 0 then
      return c_empty_sha256;
    end if;
    return lower(rawtohex(dbms_crypto.hash(p_content, dbms_crypto.hash_sh256)));
  end sha256_of;

  procedure upsert_asset(
    p_app_name       in varchar2,
    p_relative_path  in varchar2,
    p_file_name      in varchar2,
    p_content_type   in varchar2,
    p_content_length in number,
    p_checksum       in varchar2,
    p_content        in blob
  ) as
    l_checksum varchar2(64) := sha256_of(p_content);
  begin
    if p_checksum is null or l_checksum != lower(p_checksum) then
      raise_application_error(
        -20013,
        p_relative_path || ' arrived with SHA-256 ' || l_checksum || ', not '
          || nvl(lower(p_checksum), 'none') || ' as built. Not stored.'
      );
    end if;

    update ui_assets
       set file_name      = p_file_name,
           content_type   = p_content_type,
           content_length = p_content_length,
           checksum       = l_checksum,
           updated_at     = systimestamp,
           content        = p_content
     where app_name = p_app_name
       and relative_path = p_relative_path;

    if sql%rowcount = 0 then
      insert into ui_assets (
        app_name,
        relative_path,
        file_name,
        content_type,
        content_length,
        checksum,
        updated_at,
        content
      ) values (
        p_app_name,
        p_relative_path,
        p_file_name,
        p_content_type,
        p_content_length,
        l_checksum,
        systimestamp,
        p_content
      );
    end if;
  end upsert_asset;

  procedure delete_except(
    p_app_name in varchar2,
    p_keep     in clob
  ) as
  begin
    delete from ui_assets
     where app_name = p_app_name
       and relative_path not in (
             select value
               from json_table(p_keep, '$[*]' columns (value varchar2(1024 char) path '$'))
           );
  end delete_except;
end ui_assets_api;
/
