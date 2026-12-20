#!/usr/bin/env bash
set -euo pipefail

PROJECT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ROAD_CONFIG="${PROJECT_ROOT}/road.config"
GET_TEST_TOKEN_SCRIPT="${PROJECT_ROOT}/bin/get-test-token.sh"

usage() {
  cat >&2 <<'EOF'
Usage: bin/run-endpoint-tests.sh --env <dev|test|prod>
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

# shellcheck disable=SC1090
source "${ROAD_CONFIG}"

if [[ -z "${APP_NAME:-}" || -z "${UI_BASE_PATH:-}" || -z "${API_BASE_PATH:-}" ]]; then
  echo "[ERROR] road.config must define APP_NAME, UI_BASE_PATH, and API_BASE_PATH" >&2
  exit 2
fi

if [[ -z "${ROAD_ORDS_HOST:-}" ]]; then
  echo "[ERROR] ROAD_ORDS_HOST must be set, for example https://example.adb.region.oraclecloudapps.com" >&2
  exit 2
fi

HOST_BASE="${ROAD_ORDS_HOST%/}"

# Read the jwk_url the database is ACTUALLY configured with, rather than reconstructing the
# conventional one from ROAD_ORDS_HOST. Those two agreeing is the whole point of the check in
# test/endpoint/auth-config.endpoint.sh - reconstructing it here would compare the value to
# itself and pass against any misconfiguration.
resolve_connection() {
  awk -F= -v env_name="$1" '
    /^[[:space:]]*($|#)/ { next }
    {
      key = $1
      value = substr($0, index($0, "=") + 1)
      gsub(/^[[:space:]]+|[[:space:]]+$/, "", key)
      gsub(/^[[:space:]]+|[[:space:]]+$/, "", value)
      if (key == env_name) { print value; exit }
    }
  ' "${PROJECT_ROOT}/config/connections.conf"
}

DB_CONNECTION="$(resolve_connection "${ENV_NAME}")"

if [[ -z "${DB_CONNECTION}" ]]; then
  echo "[ERROR] No SQLcl connection mapped for environment '${ENV_NAME}' in config/connections.conf" >&2
  exit 2
fi

# SQL runs through sql-runner's query mode (v2.1.0), so the connection guard and the database check apply.
run_query() { SQL_RUNNER_CONFIG="${PROJECT_ROOT}/config/connections.conf" "${PROJECT_ROOT}/bin/run-sql.sh" --query --connection "${DB_CONNECTION}" "$@"; }
CONFIG_OUTPUT="$(run_query <<'EOF'
whenever oserror exit failure rollback
whenever sqlerror exit failure rollback
set heading off feedback off pagesize 0 verify off echo off termout on linesize 32767
set serveroutput on size unlimited
begin
  for r in (select jwk_url, kid, issuer from jwt_scaffold_config where config_id = 1) loop
    dbms_output.put_line('CONFIG_BEGIN');
    dbms_output.put_line(r.jwk_url);
    dbms_output.put_line(r.kid);
    dbms_output.put_line(r.issuer);
    dbms_output.put_line('CONFIG_END');
  end loop;
end;
/
exit success
EOF
)"

CONFIG_VALUES="$(printf '%s\n' "${CONFIG_OUTPUT}" | sed -n '/CONFIG_BEGIN/,/CONFIG_END/p' | sed '1d;$d' | tr -d '\r')"

export CONFIGURED_JWK_URL="$(printf '%s\n' "${CONFIG_VALUES}" | sed -n '1p')"
export CONFIGURED_KID="$(printf '%s\n' "${CONFIG_VALUES}" | sed -n '2p')"
export CONFIGURED_ISSUER="$(printf '%s\n' "${CONFIG_VALUES}" | sed -n '3p')"

if [[ -z "${CONFIGURED_JWK_URL}" ]]; then
  echo "[ERROR] Could not read jwk_url from JWT_SCAFFOLD_CONFIG via connection ${DB_CONNECTION}" >&2
  exit 2
fi

export ORDS_BASE_URL="${HOST_BASE}/ords/${API_BASE_PATH}/api/v1"
export AUTH_BASE_URL="${HOST_BASE}/ords/${API_BASE_PATH}"
export UI_ROOT_URL="${HOST_BASE}/ords/${UI_BASE_PATH}/ui/${APP_NAME}"
export APP_NAME
export UI_BASE_PATH
export ROAD_ENV_NAME="${ENV_NAME}"
# The test principals, made for this run and removed on exit (bin/test-principals.sh):
# TEST_ENDPOINT_ADMIN, the administrator the suite signs in as, with a password generated for this
# run; and TEST_ENDPOINT_USER, the non-admin fixture below. Both go through one cleanup routine,
# which removes them and everything they made, children before parents. The trap is set before
# either is made, so any exit removes them, whatever the result.
# shellcheck source=bin/test-principals.sh
source "${PROJECT_ROOT}/bin/test-principals.sh"
cleanup_endpoint_user() { test_principals_cleanup TEST_ENDPOINT_USER "${TEST_ADMIN_SUBJECT}"; }
trap cleanup_endpoint_user EXIT

# Not best-effort, unlike the fixture below: every admin row in the suite needs this principal.
# TEST_LOGIN_PASSWORD is a shell variable, not exported; it is handed to the one command that signs
# in, and unset once the token is minted. The username is exported so the claim-override mints in
# test/endpoint/auth-conformance.endpoint.sh are for the same principal.
if ! test_admin_create; then
  echo "[ERROR] Could not make ${TEST_ADMIN_SUBJECT} - refusing to run the admin rows without it" >&2
  exit 2
fi
export TEST_LOGIN_USERNAME

# Assign first, export second, and check both. "export VAR=$(cmd)" does NOT abort under set -e --
# export always succeeds, so a failing command substitution silently yields an empty string. That
# is not hypothetical: WRONG_SCOPE_TOKEN was empty on every run for weeks because the token script
# could not resolve its connection, and every "wrong-scope returns 401" assertion was really
# sending an empty bearer token. It passed, for entirely the wrong reason.
TEST_TOKEN="$(TEST_LOGIN_PASSWORD="${TEST_LOGIN_PASSWORD}" "${GET_TEST_TOKEN_SCRIPT}" --env "${ENV_NAME}" --username "${TEST_LOGIN_USERNAME}")"
unset TEST_LOGIN_PASSWORD
WRONG_SCOPE_TOKEN="$("${GET_TEST_TOKEN_SCRIPT}" --env "${ENV_NAME}" --username "${TEST_LOGIN_USERNAME}" --scope "wrong.scope")"

if [[ -z "${TEST_TOKEN}" ]]; then
  echo "[ERROR] Could not mint TEST_TOKEN - refusing to run a suite that would pass vacuously" >&2
  exit 2
fi
if [[ -z "${WRONG_SCOPE_TOKEN}" ]]; then
  echo "[ERROR] Could not mint WRONG_SCOPE_TOKEN - refusing to run a suite that would pass vacuously" >&2
  exit 2
fi

# Fixture for the section 12 "403" row: a principal that genuinely exists and is ACTIVE but holds
# no administrative permission. It has to be a real principal -- an unknown subject would be denied
# by begin_request and return 401, which would make the 403 assertion untestable and, worse, look
# like it was passing if the expectation were ever loosened.
#
# The principal is TEST_ENDPOINT_USER, a name that marks it as a test user. It holds the default
# principal role only (road_config default_principal_role, 'user' in road-kit). A deploy seeds only
# ADMIN, so this script makes it, and the trap above (cleanup_endpoint_user) removes it and
# everything it made on exit, whatever the result.
#
# Best-effort on purpose. A repo that has not yet taken the spec patch 06 backport has no
# road_principals table, and this script is kept byte-identical across the ROAD repos. Failing here
# would block a suite that is otherwise perfectly runnable. The hard failure belongs in
# auth-conformance.endpoint.sh, which refuses to run without the token -- so a repo that HAS the
# tables still cannot skip the 403 row by accident.
set +e
run_query --allow-errors >/dev/null 2>&1 <<'EOF'
whenever sqlerror exit failure rollback
declare
  l_issuer varchar2(512 char);
  l_id     number;
  l_role   road_config.config_value%type;
begin
  execute immediate 'alter session disable parallel dml';
  select issuer into l_issuer from user_ords_jwt_profile;
  select config_value into l_role from road_config where config_key = 'default_principal_role';

  insert into road_principals (issuer, subject, display_name, status)
  select l_issuer, 'TEST_ENDPOINT_USER', 'Test user: endpoint conformance', 'ACTIVE' from dual
   where not exists (select 1 from road_principals where issuer = l_issuer and subject = 'TEST_ENDPOINT_USER');

  select principal_id into l_id
    from road_principals where issuer = l_issuer and subject = 'TEST_ENDPOINT_USER';

  insert into road_principal_roles (principal_id, role_name)
  select l_id, l_role from dual
   where not exists (select 1 from road_principal_roles
                      where principal_id = l_id and role_name = l_role);
  commit;
end;
/
exit success
EOF

# The scope list is READ FROM THE DEPLOYMENT, not hardcoded. It used to be the literal
# "session.me.read events.rw series.rw road.admin.rw" -- road-cal's scopes, in a file on the
# road-kit parity list, so road-kit minted conformance tokens carrying scopes for routes it does
# not have and none for the routes it does. Taking it from jwt_scaffold_config means each repo
# mints exactly what its own issuer advertises, and the file stays byte-identical. (2026-08-19)
CONFORMANCE_SCOPES="$(run_query --allow-errors 2>/dev/null <<'EOF' | tr -d '\r' | sed -n 's/^SCOPES=//p' | head -1
set feedback off
set heading off
set pagesize 0
select 'SCOPES=' || scope_name from jwt_scaffold_config where config_id = 1;
exit success
EOF
)"
CONFORMANCE_SCOPES="${CONFORMANCE_SCOPES:-session.me.read}"
CONFORMANCE_USER_TOKEN="$("${GET_TEST_TOKEN_SCRIPT}" --env "${ENV_NAME}" --username TEST_ENDPOINT_USER --scope "${CONFORMANCE_SCOPES}" 2>/dev/null || true)"
set -e

if [[ -z "${CONFORMANCE_USER_TOKEN}" ]]; then
  echo "[WARN] CONFORMANCE_USER_TOKEN unavailable - the 403 conformance row will fail if enabled" >&2
fi

export TEST_TOKEN
export WRONG_SCOPE_TOKEN
export CONFORMANCE_USER_TOKEN
export PROJECT_ROOT

TIMESTAMP="$(date +%Y%m%d_%H%M%S)"
LOG_DIR="${PROJECT_ROOT}/logs/${ENV_NAME}/runs"
LOG_FILE="${LOG_DIR}/${TIMESTAMP}_endpoint_tests_$$.log"

mkdir -p "${LOG_DIR}"

echo "[INFO] ENV=${ENV_NAME}"
echo "[INFO] HOST_BASE=${HOST_BASE}"
echo "[INFO] ORDS_BASE_URL=${ORDS_BASE_URL}"
echo "[INFO] UI_ROOT_URL=${UI_ROOT_URL}"
echo "[INFO] LOG_FILE=${LOG_FILE}"
echo "[INFO] CONFIGURED_JWK_URL=${CONFIGURED_JWK_URL}"
echo "[INFO] CONFIGURED_ISSUER=${CONFIGURED_ISSUER}"
echo "[INFO] TEST_LOGIN_USERNAME=${TEST_LOGIN_USERNAME}"
echo "[INFO] TEST_TOKEN_READY=true"
echo "[INFO] WRONG_SCOPE_TOKEN_READY=true"
echo "[INFO] CONFORMANCE_USER_TOKEN_READY=$([[ -n "${CONFORMANCE_USER_TOKEN}" ]] && echo true || echo false)"

# Static check before any HTTP call. A handler that does not establish session context runs on
# whatever the pooled connection was last left holding, and no amount of endpoint testing with a
# single authenticated user would reveal it. Cheap, so it runs first and fails fast.
"${PROJECT_ROOT}/bin/check-handler-coverage.sh"

bash "${PROJECT_ROOT}/test/endpoint/00_endpoint.sh" 2>&1 | tee "${LOG_FILE}"
