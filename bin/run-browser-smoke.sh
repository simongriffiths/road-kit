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

if [[ -z "${APP_NAME:-}" || -z "${UI_BASE_PATH:-}" ]]; then
  echo "[ERROR] road.config must define APP_NAME and UI_BASE_PATH" >&2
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
cleanup_browser_principal() { test_principals_cleanup "${TEST_ADMIN_SUBJECT}"; }
trap cleanup_browser_principal EXIT

if ! test_admin_create; then
  echo "[ERROR] Could not make ${TEST_ADMIN_SUBJECT} - the login spec has no one to sign in as" >&2
  exit 2
fi
export TEST_LOGIN_USERNAME
export PLAYWRIGHT_BROWSERS_PATH="${PLAYWRIGHT_BROWSERS_PATH:-${PROJECT_ROOT}/.playwright-browsers}"

TIMESTAMP="$(date +%Y%m%d_%H%M%S)"
LOG_DIR="${PROJECT_ROOT}/logs/${ENV_NAME}/runs"
LOG_FILE="${LOG_DIR}/${TIMESTAMP}_browser_smoke_$$.log"

mkdir -p "${LOG_DIR}"

echo "[INFO] ENV=${ENV_NAME}"
echo "[INFO] ROAD_APP_URL=${ROAD_APP_URL}"
echo "[INFO] TEST_LOGIN_USERNAME=${TEST_LOGIN_USERNAME}"
echo "[INFO] LOG_FILE=${LOG_FILE}"

# The password goes to Playwright alone, as an environment prefix: the variable is not exported, so
# no other command of this script inherits it. Playwright keeps a trace of a failed test, which
# records what was typed into the form, under hello_world/test-results/ (gitignored). The password
# in it stops working when the trap removes the principal.
set +e
(
  cd "${APP_DIR}"
  TEST_LOGIN_PASSWORD="${TEST_LOGIN_PASSWORD}" npx playwright test e2e/login.smoke.spec.ts --config playwright.config.ts
) 2>&1 | tee "${LOG_FILE}"
SMOKE_STATUS="${PIPESTATUS[0]}"
set -e
unset TEST_LOGIN_PASSWORD
exit "${SMOKE_STATUS}"
