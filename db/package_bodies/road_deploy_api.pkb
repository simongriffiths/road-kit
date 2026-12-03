create or replace package body road_deploy_api as
  function hash_of(p_token in varchar2) return raw is
  begin
    return dbms_crypto.hash(utl_raw.cast_to_raw(p_token), dbms_crypto.hash_sh256);
  end hash_of;

  -- Hash of what arrived, for the 422 answer. Kept here rather than calling ui_assets_api, so this
  -- package works with any ui_assets_api that has upsert_asset (consumers carry their own copy).
  function sha256_of(p_content in blob) return varchar2 is
  begin
    if p_content is null or dbms_lob.getlength(p_content) = 0 then
      return 'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855';
    end if;
    return lower(rawtohex(dbms_crypto.hash(p_content, dbms_crypto.hash_sh256)));
  end sha256_of;

  -- Text for a JSON string value. Paths are already limited to safe characters before this is used.
  function json_text(p_text in varchar2) return varchar2 is
  begin
    return '"' || replace(replace(p_text, '\', '\\'), '"', '\"') || '"';
  end json_text;

  procedure answer(p_status in number, p_body in varchar2, p_out out number) is
  begin
    p_out := p_status;   -- the ORDS handler sets :status_code from this (as the spike did)
    htp.p(p_body);
  end answer;

  -- The delivery module's path rules (spec section 12.2): relative, forward slashes, no empty or
  -- dot-dot segments, and only characters a build tool writes.
  function path_ok(p_path in varchar2) return boolean is
  begin
    return p_path is not null
       and length(p_path) <= 1024
       and regexp_like(p_path, '^[A-Za-z0-9_@~+-][A-Za-z0-9._@~+-]*(/[A-Za-z0-9_@~+-][A-Za-z0-9._@~+-]*)*$')
       and instr('/' || p_path || '/', '/../') = 0
       and instr('/' || p_path || '/', '/./') = 0;
  end path_ok;

  function new_token(
    p_app_name in varchar2,
    p_minutes  in number default 15,
    p_uses     in number default 1000
  ) return varchar2 is
    l_token varchar2(64);
    l_hash  raw(32);
  begin
    if p_app_name is null or not regexp_like(p_app_name, '^[A-Za-z0-9_-]{1,128}$') then
      raise_application_error(-20014, 'new_token: app name must be letters, digits, _ or -');
    end if;
    if p_uses is null or p_uses < 1 then
      raise_application_error(-20014, 'new_token: p_uses must be at least 1');
    end if;

    delete from road_deploy_tokens where expires_at <= systimestamp;

    l_token := lower(rawtohex(dbms_crypto.randombytes(32)));
    l_hash  := hash_of(l_token);   -- a package-private function cannot be called inside SQL (PLS-00231)
    insert into road_deploy_tokens (token_hash, app_name, expires_at, uses_left)
    values (l_hash, p_app_name,
            systimestamp + numtodsinterval(least(greatest(nvl(p_minutes, 15), 1), 60), 'MINUTE'),
            p_uses);
    commit;
    return l_token;
  end new_token;

  procedure cancel_token(p_token in varchar2) is
    l_hash raw(32);
  begin
    if p_token is not null and regexp_like(p_token, '^[0-9a-f]{64}$') then
      l_hash := hash_of(p_token);
      delete from road_deploy_tokens where token_hash = l_hash;
    end if;
    commit;
  end cancel_token;

  procedure receive(
    p_token         in varchar2,
    p_app_name      in varchar2,
    p_relative_path in varchar2,
    p_content_type  in varchar2,
    p_checksum      in varchar2,
    p_body          in blob,
    p_status        out number
  ) is
    l_hash  raw(32);
    l_type  varchar2(255 char) := nvl(lower(p_content_type), 'application/octet-stream');
    l_body  blob := p_body;
    l_bytes number;
  begin
    if p_token is null or not regexp_like(p_token, '^[0-9a-f]{64}$') then
      answer(401, '{"error":"UNAUTHORISED"}', p_status);
      return;
    end if;

    l_hash := hash_of(p_token);
    update road_deploy_tokens
       set uses_left = uses_left - 1
     where token_hash = l_hash
       and app_name = p_app_name
       and uses_left > 0
       and expires_at > systimestamp;
    if sql%rowcount = 0 then
      rollback;
      answer(401, '{"error":"UNAUTHORISED"}', p_status);
      return;
    end if;

    -- From here a refusal rolls back, so it does not use up the token.
    if not path_ok(p_relative_path) then
      rollback;
      answer(400, '{"error":"BAD_PATH"}', p_status);
      return;
    end if;
    if not regexp_like(l_type, '^[a-z0-9.+-]+/[a-z0-9.+-]+(; ?charset=[a-z0-9_-]+)?$') then
      rollback;
      answer(400, '{"error":"BAD_CONTENT_TYPE"}', p_status);
      return;
    end if;
    if p_checksum is null or not regexp_like(p_checksum, '^[0-9a-fA-F]{64}$') then
      rollback;
      answer(400, '{"error":"BAD_CHECKSUM"}', p_status);
      return;
    end if;

    if l_body is null then
      dbms_lob.createtemporary(l_body, true);   -- an empty file arrives as no body
    end if;
    l_bytes := dbms_lob.getlength(l_body);

    begin
      ui_assets_api.upsert_asset(
        p_app_name       => p_app_name,
        p_relative_path  => p_relative_path,
        p_file_name      => regexp_substr(p_relative_path, '[^/]+$'),
        p_content_type   => l_type,
        p_content_length => l_bytes,
        p_checksum       => p_checksum,
        p_content        => l_body
      );
    exception
      when others then
        if sqlcode = -20013 then
          rollback;
          answer(422, '{"error":"CHECKSUM_MISMATCH","path":' || json_text(p_relative_path)
                      || ',"sha256":"' || sha256_of(l_body) || '"}', p_status);
          return;
        end if;
        raise;
    end;

    commit;
    answer(201, '{"path":' || json_text(p_relative_path) || ',"bytes":' || l_bytes
                || ',"sha256":"' || lower(p_checksum) || '"}', p_status);
  end receive;
end road_deploy_api;
/
