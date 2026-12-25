#!/usr/bin/env bash
set -euo pipefail
set +x

# Saves the mail server's user name and password as a credential in the app's schema (spec-patch-20
# part 2). Asks for both here. In OCI they are an SMTP credential of a user: OCI shows the password only
# when the credential is made.
#
# WHERE THE TWO VALUES GO. They are read from the keyboard into shell variables that are not exported,
# turned into hex, and passed on through pipes only: never an argument, a file or an exported
# variable. bin/run-sql.sh runs in query mode, which writes no log and no run history and has no debug
# level. Hex also means that no character in them can be mistaken for SQL. What SQLcl prints is not
# shown, except for error lines.

PROJECT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

usage() {
  cat >&2 <<'EOF'
Usage: bin/set-mail-credential.sh --env <dev|test|prod>

Asks for the SMTP user name and password, and saves them under the name in road_config
email.credential. Run it again to replace them.

The schema needs EXECUTE on DBMS_CLOUD while this runs. See admin/README.md.
EOF
}

ENV_NAME=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --env)     [[ $# -ge 2 ]] || { usage; exit 2; }; ENV_NAME="$2"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *)         usage; exit 2 ;;
  esac
done
[[ -n "${ENV_NAME}" ]] || { usage; exit 2; }

IFS= read -r -p "SMTP user name: " SMTP_USER
IFS= read -r -s -p "SMTP password (not shown): " SMTP_PASSWORD
echo >&2
[[ -n "${SMTP_USER}" && -n "${SMTP_PASSWORD}" ]] || { echo "[ERROR] both are needed" >&2; exit 2; }
[[ ${#SMTP_USER} -le 500 && ${#SMTP_PASSWORD} -le 500 ]] || { echo "[ERROR] too long" >&2; exit 2; }

# printf is part of the shell, so its arguments are not visible to other processes.
to_hex() { python3 -c 'import sys; print(sys.stdin.buffer.read().hex())'; }
USER_HEX="$(printf '%s' "${SMTP_USER}" | to_hex)"
PASSWORD_HEX="$(printf '%s' "${SMTP_PASSWORD}" | to_hex)"
unset SMTP_USER SMTP_PASSWORD

STATUS=0
OUTPUT="$(printf '%s\n' \
  "var u varchar2(4000) = '${USER_HEX}'" \
  "var p varchar2(4000) = '${PASSWORD_HEX}'" \
  "set serveroutput on size unlimited" \
  "begin" \
  "  for c in (select upper(config_value) as name from road_config where config_key = 'email.credential') loop" \
  "    if c.name is null then raise_application_error(-20001, 'road_config email.credential is not set'); end if;" \
  "    for old in (select credential_name from user_credentials where credential_name = c.name) loop" \
  "      dbms_cloud.drop_credential(c.name);" \
  "    end loop;" \
  "    dbms_cloud.create_credential(c.name, utl_i18n.raw_to_char(hextoraw(:u), 'AL32UTF8')," \
  "                                 utl_i18n.raw_to_char(hextoraw(:p), 'AL32UTF8'));" \
  "    commit;" \
  "    dbms_output.put_line('[INFO] Saved the credential ' || c.name);" \
  "  end loop;" \
  "  dbms_output.put_line('[INFO] Email is ' || case when email_api.is_on then 'on' else 'off: ' || email_api.not_ready end);" \
  "end;" \
  "/" | "${PROJECT_ROOT}/bin/run-sql.sh" --query --env "${ENV_NAME}" 2>&1)" || STATUS=$?
unset USER_HEX PASSWORD_HEX

printf '%s\n' "${OUTPUT}" | grep -E '^\[(INFO|WARN|ERROR)\]|^(SQL Error: )?(ORA|PLS|SP2)-[0-9]' >&2 || true
if [[ "${STATUS}" -ne 0 ]]; then
  [[ "${OUTPUT}" != *"'DBMS_CLOUD' must be declared"* && "${OUTPUT}" != *"DBMS_CLOUD.CREATE_CREDENTIAL' must be declared"* ]] \
    || echo "[ERROR] The schema cannot execute DBMS_CLOUD. See admin/README.md." >&2
  echo "[ERROR] The credential was not saved" >&2
fi
exit "${STATUS}"
