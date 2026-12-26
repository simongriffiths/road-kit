#!/usr/bin/env bash
set -euo pipefail

# Runs every check that needs no database and no settings: the contract, the generated files, the
# handler coverage check, the offline tests and the user interface build. .github/workflows/checks.yml
# runs this script on GitHub, so a check added here runs in both places.
#
#   bin/run-offline-checks.sh
#
# It runs all the checks, then exits 1 if any failed. A check's output is shown only when it fails.
# Install the interface's packages first, with npm ci in the application's folder.

[[ $# -eq 0 ]] || { echo "Usage: bin/run-offline-checks.sh" >&2; exit 2; }

PROJECT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "${PROJECT_ROOT}"
source road.config
[[ -d "${APP_NAME}/node_modules" ]] || { echo "[ERROR] Install the packages first: (cd ${APP_NAME} && npm ci)" >&2; exit 2; }

WORK="$(mktemp -d)"
trap 'rm -rf "${WORK}"' EXIT
PASSED=0
FAILED=0

check() {
  local label="$1"; shift
  if "$@" > "${WORK}/output" 2>&1; then
    PASSED=$(( PASSED + 1 ))
    echo "[PASS] ${label}"
  else
    FAILED=$(( FAILED + 1 ))
    echo "[FAIL] ${label}: $*"
    sed 's/^/       /' "${WORK}/output"
  fi
}

shell_syntax() {
  local file status=0
  while IFS= read -r file; do
    bash -n "${file}" || status=1
  done < <(git ls-files '*.sh')
  return "${status}"
}

# contract-to-sql.mjs has no --check, so this compares what it writes with the file that was there,
# and puts that file back.
contract_script_current() {
  local file=deploy/create/generated/96_contract.sql status=0
  cp "${file}" "${WORK}/contract.sql" || return 1
  node scripts/contract-to-sql.mjs || status=1
  if [[ "${status}" -eq 0 ]] && ! cmp -s "${file}" "${WORK}/contract.sql"; then
    echo "${file} is out of date. Run: node scripts/contract-to-sql.mjs"
    status=1
  fi
  cp "${WORK}/contract.sql" "${file}"
  return "${status}"
}

check "shell scripts parse" shell_syntax
check "contract is valid" node scripts/validate-gsc-contract.mjs "contract/${APP_NAME}.gsc.json"
check "contract load script is current" contract_script_current
check "generated ORDS modules are current" node scripts/generate-modules.mjs --check
for config in skills/*/skill.config.mjs; do
  [[ -e "${config}" ]] || continue
  check "generated skill is current" node scripts/generate-skill.mjs "${config}" --check
done
check "handler coverage" bin/check-handler-coverage.sh
check "skill generator tests" node test/skill/generate-skill.test.mjs
check "surface contract schema tests" node test/contract/validate-governed-surface-contract-schema.mjs
check "state contract schema tests" node test/contract/validate-governed-state-contract-schema.mjs
check "MCP descriptor tests" node test/mcp/validate-mcp-descriptor-projection.mjs
check "Cloudflare Worker tests" node --test test/cloudflare/worker.test.mjs
check "user interface build" npm --prefix "${APP_NAME}" run build

echo "[INFO] ${PASSED} passed, ${FAILED} failed"
[[ "${FAILED}" -eq 0 ]]
