#!/usr/bin/env bash
set -euo pipefail

PROJECT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ROAD_CONFIG="${PROJECT_ROOT}/road.config"
APP_DIR="${PROJECT_ROOT}/hello_world"

usage() {
  cat >&2 <<'EOF'
Usage: bin/run-browser-smoke.sh --env <dev|test|prod>
EOF
}

ENV_NAME=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --env)
      [[ $# -ge 2 ]] || { usage; exit 2; }
      ENV_NAME="$2"
      shift 2
      ;;
    *)
      usage
      exit 2
      ;;
  esac
done

if [[ -z "${ENV_NAME}" ]]; then
  usage
  exit 2
fi

case "${ENV_NAME}" in
  dev|test|prod)
    ;;
  *)
    echo "[ERROR] Unknown environment: ${ENV_NAME}" >&2
    usage
    exit 2
    ;;
esac

if [[ ! -f "${ROAD_CONFIG}" ]]; then
  echo "[ERROR] Missing road.config at ${ROAD_CONFIG}" >&2
  exit 2
fi

if [[ ! -f "${APP_DIR}/package.json" ]]; then
  echo "[ERROR] Missing frontend package at ${APP_DIR}" >&2
  exit 2
fi

# shellcheck disable=SC1090
source "${ROAD_CONFIG}"

if [[ -z "${APP_NAME:-}" || -z "${UI_BASE_PATH:-}" || -z "${API_BASE_PATH:-}" ]]; then
  echo "[ERROR] road.config must define APP_NAME, UI_BASE_PATH and API_BASE_PATH" >&2
  exit 2
fi

if [[ -z "${ROAD_ORDS_HOST:-}" ]]; then
  echo "[ERROR] ROAD_ORDS_HOST must be set" >&2
  exit 2
fi

if ! command -v npx >/dev/null 2>&1; then
  echo "[ERROR] npx not found on PATH" >&2
  exit 127
fi

export ROAD_APP_URL="${ROAD_ORDS_HOST%/}/ords/${UI_BASE_PATH}/ui/${APP_NAME}/"

# The login spec signs in through the form as TEST_ENDPOINT_ADMIN, made for this run with a
# generated password and removed on exit (bin/test-principals.sh). No password is stored anywhere.
# SQL runs through sql-runner's query mode (v2.1.0), so the connection guard and the database check
# apply, and nothing it is sent is written to a log or a file.
run_query() { "${PROJECT_ROOT}/bin/run-sql.sh" --query --env "${ENV_NAME}" "$@"; }
# shellcheck source=bin/test-principals.sh
source "${PROJECT_ROOT}/bin/test-principals.sh"
# TEST_PASSKEY_BROWSER sets up a passkey from a link (spec-patch-20). Refused public passkey calls name
# no principal, so their decisions are removed by id, from the first one of this run.
TEST_PASSKEY_SUBJECT="TEST_PASSKEY_BROWSER"
PASSKEY_FIRST_DECISION=""
cleanup_browser_principal() {
  if [[ -n "${PASSKEY_FIRST_DECISION}" ]]; then
    test_principals_run_sql >/dev/null 2>&1 <<SQL || echo "[WARN] refused passkey calls of this run may remain in road_decisions" >&2
whenever sqlerror exit failure rollback
delete from road_decisions
 where decision_id > ${PASSKEY_FIRST_DECISION} and principal_id is null
   and action_id in ('passkeys.signin', 'passkeys.setup', 'passkeys.limit');
commit;
SQL
  fi
  test_principals_cleanup "${TEST_ADMIN_SUBJECT}" "${TEST_PASSKEY_SUBJECT}"
}
trap cleanup_browser_principal EXIT

if ! test_admin_create; then
  echo "[ERROR] Could not make ${TEST_ADMIN_SUBJECT} - the login spec has no one to sign in as" >&2
  exit 2
fi
export TEST_LOGIN_USERNAME

# The passkey test's person and setup link. The link's value is made here and only its SHA-256 goes to
# the database, as in bin/make-setup-link.sh. Like the password, it is given to Playwright alone.
TEST_SETUP_LINK_VALUE=""
if curl -sS "${ROAD_ORDS_HOST%/}/ords/${API_BASE_PATH}/jwt-auth/methods" | grep -q '"passkey":true'; then
  TEST_SETUP_LINK_VALUE="$(python3 -c 'import secrets; print(secrets.token_urlsafe(32))')"
  LINK_HASH_HEX="$(printf '%s' "${TEST_SETUP_LINK_VALUE}" | python3 -c 'import hashlib, sys; print(hashlib.sha256(sys.stdin.buffer.read()).hexdigest())')"
  # The browser must open the app at the address that passkeys are made for, which need not be the ORDS host.
  STATE="$(run_query <<'SQL' | tr -d ' \r'
set heading off feedback off pagesize 0 linesize 4000
select 'FIRST=' || nvl(max(decision_id), 0) from road_decisions;
select 'ORIGIN=' || regexp_substr(config_value, '[^, ]+') from road_config where config_key = 'passkey.origins';
SQL
)"
  PASSKEY_FIRST_DECISION="$(sed -n 's/^FIRST=//p' <<<"${STATE}")"
  LINK_ORIGIN="$(sed -n 's/^ORIGIN=//p' <<<"${STATE}")"
  [[ "${LINK_ORIGIN}" =~ ^https?://[a-z0-9.:-]+$ ]] || { PASSKEY_FIRST_DECISION=""; echo "[ERROR] Could not read passkey.origins" >&2; exit 2; }
  export ROAD_APP_URL="${LINK_ORIGIN}/ords/${UI_BASE_PATH}/ui/${APP_NAME}/"
  [[ "${PASSKEY_FIRST_DECISION}" =~ ^[0-9]+$ ]] || { PASSKEY_FIRST_DECISION=""; echo "[ERROR] Could not read road_decisions" >&2; exit 2; }
  test_principals_cleanup "${TEST_PASSKEY_SUBJECT}"
  if ! LINK_OUTPUT="$(test_principals_run_sql 2>&1 <<SQL
whenever sqlerror exit failure rollback
declare
  l_issuer varchar2(512 char);
  l_role   road_config.config_value%type;
  l_id     number;
begin
  execute immediate 'alter session disable parallel dml';
  select issuer into l_issuer from user_ords_jwt_profile;
  select config_value into l_role from road_config where config_key = 'default_principal_role';
  insert into road_principals (issuer, subject, display_name, status)
  values (l_issuer, '${TEST_PASSKEY_SUBJECT}', 'Test user: passkeys in a browser', 'ACTIVE') returning principal_id into l_id;
  insert into road_principal_roles (principal_id, role_name) values (l_id, l_role);
  passkey_api.create_link('${TEST_PASSKEY_SUBJECT}', hextoraw('${LINK_HASH_HEX}'), '${LINK_ORIGIN}');
  commit;
end;
/
SQL
)"; then
    printf '%s\n' "${LINK_OUTPUT}" | test_principals_show >&2
    echo "[ERROR] Could not make ${TEST_PASSKEY_SUBJECT} and its setup link" >&2
    exit 2
  fi
else
  echo "[INFO] Passkeys are not on in this environment - the passkey browser tests are skipped"
fi
export TEST_PASSKEY_SUBJECT
export PLAYWRIGHT_BROWSERS_PATH="${PLAYWRIGHT_BROWSERS_PATH:-${PROJECT_ROOT}/.playwright-browsers}"

TIMESTAMP="$(date +%Y%m%d_%H%M%S)"
LOG_DIR="${PROJECT_ROOT}/logs/${ENV_NAME}/runs"
LOG_FILE="${LOG_DIR}/${TIMESTAMP}_browser_smoke_$$.log"

mkdir -p "${LOG_DIR}"

echo "[INFO] ENV=${ENV_NAME}"
echo "[INFO] ROAD_APP_URL=${ROAD_APP_URL}"
echo "[INFO] TEST_LOGIN_USERNAME=${TEST_LOGIN_USERNAME}"
echo "[INFO] LOG_FILE=${LOG_FILE}"

# The password and the link go to Playwright alone, as an environment prefix: they are not exported, so
# no other command of this script inherits it. Playwright keeps a trace of a failed test, which
# records what was typed into the form, under hello_world/test-results/ (gitignored). The password
# and the link in it stop working when the trap removes the principals.
set +e
(
  cd "${APP_DIR}"
  TEST_LOGIN_PASSWORD="${TEST_LOGIN_PASSWORD}" TEST_SETUP_LINK_VALUE="${TEST_SETUP_LINK_VALUE}" \
    npx playwright test e2e/login.smoke.spec.ts e2e/passkeys.smoke.spec.ts --config playwright.config.ts
) 2>&1 | tee "${LOG_FILE}"
SMOKE_STATUS="${PIPESTATUS[0]}"
set -e
unset TEST_LOGIN_PASSWORD TEST_SETUP_LINK_VALUE
exit "${SMOKE_STATUS}"
