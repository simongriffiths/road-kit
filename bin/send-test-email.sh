#!/usr/bin/env bash
set -euo pipefail

# Sends one test email now, from the app's schema, and prints the mail server's answer (spec-patch-20
# part 2). It holds no link. Uses run-sql.sh's query mode, so the address is not logged.

PROJECT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

usage() { echo "Usage: bin/send-test-email.sh --env <dev|test|prod> --to <address>" >&2; }

ENV_NAME=""; TO=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --env)     [[ $# -ge 2 ]] || { usage; exit 2; }; ENV_NAME="$2"; shift 2 ;;
    --to)      [[ $# -ge 2 ]] || { usage; exit 2; }; TO="$2"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *)         usage; exit 2 ;;
  esac
done
[[ -n "${ENV_NAME}" && -n "${TO}" ]] || { usage; exit 2; }
[[ "${TO}" =~ ^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]+$ ]] || { echo "[ERROR] not an email address: ${TO}" >&2; exit 2; }

STATUS=0
OUTPUT="$(printf '%s\n' "set serveroutput on size unlimited" "begin" \
  "  dbms_output.put_line('[INFO] The mail server answered: ' || email_api.send_test('${TO}'));" "end;" "/" \
  | "${PROJECT_ROOT}/bin/run-sql.sh" --query --env "${ENV_NAME}" 2>&1)" || STATUS=$?
printf '%s\n' "${OUTPUT}" | grep -E '^\[(INFO|WARN|ERROR)\]|^(SQL Error: )?ORA-[0-9]' || true
[[ "${STATUS}" -eq 0 ]] || echo "[ERROR] The email was not sent" >&2
exit "${STATUS}"
