create or replace package road_deploy_api authid definer as
  -- The upload route for deploy scripts: POST <ords>/ords/<schema>/deploy/ui/{app}
  -- (file-upload-and-ui-delivery-spec section 7.4). For deploy tooling only, never the browser.
  --
  -- A deploy script that can already run SQLcl as this schema mints a token with new_token, sends
  -- each file with it in the X-Upload-Token header, and calls cancel_token when it is done. A
  -- wrong, used-up, expired, cancelled or missing token gets 401 and stores nothing.

  -- Returns a new token, 64 hex characters, for one app. Only its SHA-256 is kept. Also removes
  -- expired tokens. p_minutes is capped at 60.
  function new_token(
    p_app_name in varchar2,
    p_minutes  in number default 15,
    p_uses     in number default 1000
  ) return varchar2;

  -- Ends a token before it expires. Unknown tokens are ignored.
  procedure cancel_token(p_token in varchar2);

  -- Called by the ORDS handler. Checks the token and the path, then stores the file through
  -- ui_assets_api.upsert_asset, which refuses it if its SHA-256 differs from p_checksum.
  -- Sets p_status (201, 400, 401 or 422) and writes a JSON answer with htp.
  procedure receive(
    p_token         in varchar2,
    p_app_name      in varchar2,
    p_relative_path in varchar2,
    p_content_type  in varchar2,
    p_checksum      in varchar2,
    p_body          in blob,
    p_status        out number
  );
end road_deploy_api;
/
