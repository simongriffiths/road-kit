#!/usr/bin/env bash
set -euo pipefail

# Sets a principal's scaffold password (spec-patch-09 section 3.4).
#
# THE PLAINTEXT NEVER REACHES THE DATABASE, AND THAT IS THE WHOLE POINT OF THIS SCRIPT.
#
# The hazard is narrower than it first looks, and worth stating precisely. bin/run-sql.sh does NOT
# write the script body to its log: it records the INFO headers, a SCRIPT_SHA256, the extracted
# INTENT block, and SQLcl's output, with `set echo off`. So a literal in the SQL is not normally
# logged at all.
#
# But `--log-level debug` sets `set echo on`, and then SQLcl echoes every statement it executes
# into a log under logs/ -- which is tracked in git. A plaintext password in the generated SQL would
# therefore be committed the first time anyone debugged this script, which is exactly when someone
# would. That is a latent trap rather than a certainty, and it is a bad one: it fires under the
# conditions where people are least watching what lands in the repository.
#
# So the key derivation happens before SQLcl, in python3's hashlib.pbkdf2_hmac (standard library, no
# dependency to install), and the generated SQL carries nothing but hex. The derivation and the
# SQL that stores it live in bin/password-hash.sh, shared with bin/test-principals.sh, which gives
# each endpoint and browser test run its own throwaway principal and password. The password is never an
# argument either -- arguments are visible in `ps` and land in shell history -- it is read from the
# terminal with `read -rs`, twice, and confirmed.
#
# The generated SQL is written outside the repository and removed on exit.
#
# TWO IMPLEMENTATIONS OF PBKDF2 NOW EXIST: bin/password-hash.sh, and JWT_SCAFFOLD_CRYPTO in the
# database. They must agree exactly or a password set here cannot be verified at login.
# `--self-test` pins both to the same published vector; run it after changing either side.

PROJECT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

# shellcheck source=bin/password-hash.sh
source "${PROJECT_ROOT}/bin/password-hash.sh"
DEFAULT_ITERATIONS="${PBKDF2_DEFAULT_ITERATIONS}"

usage() {
  cat >&2 <<'EOF'
Usage: bin/set-principal-password.sh --env <dev|test|prod> --subject <SUBJECT>
                                     [--iterations <n>]
       bin/set-principal-password.sh --self-test

  --subject     The principal's ROAD_PRINCIPALS.SUBJECT, which is also the scaffold username.
                Matched case-insensitively and stored uppercase, as the scaffold mints it.
  --iterations  Defaults to 10000. Lower values are rejected by the table's own constraint below
                1000 and are a bad idea above it.
  --self-test   Verify this script's PBKDF2 against the published vector and exit. Touches no
                database.

The password is prompted for. It is never an argument, never echoed, and never sent to the
database -- only the derived salt and digest are.
EOF
}

ENV_NAME=""
SUBJECT=""
ITERATIONS="${DEFAULT_ITERATIONS}"
SELF_TEST=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --env)        [[ $# -ge 2 ]] || { usage; exit 2; }; ENV_NAME="$2"; shift 2 ;;
    --subject)    [[ $# -ge 2 ]] || { usage; exit 2; }; SUBJECT="$2"; shift 2 ;;
    --iterations) [[ $# -ge 2 ]] || { usage; exit 2; }; ITERATIONS="$2"; shift 2 ;;
    --self-test)  SELF_TEST=1; shift ;;
    -h|--help)    usage; exit 0 ;;
    *)            usage; exit 2 ;;
  esac
done

pbkdf2_require_python || exit 1

if [[ "${SELF_TEST}" -eq 1 ]]; then
  pbkdf2_self_test || exit 1
  exit 0
fi

[[ -n "${ENV_NAME}" ]] || { echo "[ERROR] --env is required" >&2; usage; exit 2; }
[[ -n "${SUBJECT}"  ]] || { echo "[ERROR] --subject is required" >&2; usage; exit 2; }

if ! [[ "${ITERATIONS}" =~ ^[0-9]+$ ]] || [[ "${ITERATIONS}" -lt 1000 ]]; then
  echo "[ERROR] --iterations must be an integer of at least 1000" >&2
  exit 2
fi

SUBJECT_UPPER="$(printf '%s' "${SUBJECT}" | tr '[:lower:]' '[:upper:]')"
if [[ "${SUBJECT_UPPER}" == *"'"* ]]; then
  echo "[ERROR] subject may not contain a single quote" >&2
  exit 2
fi

# read -rs: no echo, and -r so a backslash is a character rather than an escape.
printf 'Password for %s: ' "${SUBJECT_UPPER}" >&2
IFS= read -rs PASSWORD
printf '\n' >&2
printf 'Confirm: ' >&2
IFS= read -rs PASSWORD_CONFIRM
printf '\n' >&2

if [[ -z "${PASSWORD}" ]]; then
  echo "[ERROR] password must not be empty" >&2
  exit 2
fi
if [[ "${PASSWORD}" != "${PASSWORD_CONFIRM}" ]]; then
  echo "[ERROR] passwords do not match" >&2
  exit 2
fi

# Derive here. The password is passed to python on stdin, not as an argument, for the same reason
# it is not a script argument: argv is world-readable via ps.
DERIVED="$(printf '%s' "${PASSWORD}" | pbkdf2_derive "${ITERATIONS}")"
unset PASSWORD PASSWORD_CONFIRM

SALT_HEX="$(printf '%s\n' "${DERIVED}" | sed -n '1p')"
HASH_HEX="$(printf '%s\n' "${DERIVED}" | sed -n '2p')"

# Outside the repository, so a generated file can never be committed by accident. It carries only
# hex, but the habit is worth more than the exception.
GENERATED_SQL="$(mktemp -t set-principal-password)"
trap 'rm -f "${GENERATED_SQL}"' EXIT

cat > "${GENERATED_SQL}" <<SQL
-- INTENT:
-- Purpose: Set the scaffold password for principal ${SUBJECT_UPPER}.
-- Approach: Resolve the principal by (issuer from the schema JWT profile, subject), then update or insert
--   JWT_SCAFFOLD_CREDENTIALS with a salt and digest derived OUTSIDE the database.
-- Reason: spec-patch-09 section 3.4 -- logs/ is tracked in git and run-sql.sh logs this script, so
--   the plaintext must never appear here. Only hex does.
-- Expected objects: JWT_SCAFFOLD_CREDENTIALS (one row), JWT_SCAFFOLD_LOGIN_FAILURES (cleared), ROAD_PRINCIPALS.CREDENTIALS_CHANGED_AT
-- Risk: Low. One row, replacing any previous credential for this principal.
-- Prior history checked: generated by bin/set-principal-password.sh.
-- END INTENT

set serveroutput on size unlimited

SQL
credential_merge_sql "${SUBJECT_UPPER}" "${SALT_HEX}" "${HASH_HEX}" "${ITERATIONS}" >> "${GENERATED_SQL}"

echo "[INFO] Setting password for ${SUBJECT_UPPER} in env ${ENV_NAME} (${ITERATIONS} iterations)" >&2
"${PROJECT_ROOT}/bin/run-sql.sh" --env "${ENV_NAME}" --script "${GENERATED_SQL}"
