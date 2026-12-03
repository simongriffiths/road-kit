create or replace package ui_assets_api as
  -- Hashes p_content (SHA-256) and refuses it with ORA-20013 if that differs from p_checksum,
  -- the hash the deploy made on the build machine. A file that arrived damaged is never stored.
  procedure upsert_asset(
    p_app_name       in varchar2,
    p_relative_path  in varchar2,
    p_file_name      in varchar2,
    p_content_type   in varchar2,
    p_content_length in number,
    p_checksum       in varchar2,
    p_content        in blob
  );

  -- Sync mode (spec section 7.3): removes the app's stored files that are not in p_keep,
  -- a JSON array of relative paths from the new build.
  procedure delete_except(
    p_app_name in varchar2,
    p_keep     in clob
  );

  -- Lowercase hex SHA-256 of a BLOB. An empty or null BLOB gives the hash of no bytes.
  function sha256_of(p_content in blob) return varchar2;
end ui_assets_api;
/
