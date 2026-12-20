#!/usr/bin/env bash
# Deploy stamp (spec-patch-19 section 3.2 step 1). deploy/create/98_deploy_record.sql runs it with
# `host` in the project root. It reads the run id, the git values the deploy record holds and the
# contract version from the contract file, and writes them as SQLcl defines to
# tmp/deploy_stamp_<run id>.sql, which 98_deploy_record.sql runs and then removes.
# The last define is stamp_ok = Y; 98_deploy_record.sql refuses to write a row without it.
#
# Fails if SQL_RUNNER_RUN_ID is not set: a deploy outside bin/run-sql.sh is not allowed (AGENTS.md).
set -euo pipefail

RUN_ID="${SQL_RUNNER_RUN_ID:-}"

fail() {
  echo "[ERROR] deploy-stamp: $1" >&2
  # With a usable run id, also leave a file that stops the SQLcl session, as bin/sql/guard.sh does.
  # The message stays on stderr: a value with & in it would start a substitution in SQLcl.
  if [[ -n "${OUT:-}" ]]; then
    printf 'prompt [ERROR] DEPLOY STAMP REFUSED: see the deploy-stamp error above\nexit failure\n' >"${OUT}"
  fi
  exit 1
}

if [[ -z "${RUN_ID}" ]]; then
  fail "SQL_RUNNER_RUN_ID is not set; run the deploy through bin/run-sql.sh"
fi
# Only letters, digits and _, so 98_deploy_record.sql can use the run id unquoted in a file path.
if [[ ! "${RUN_ID}" =~ ^[A-Za-z0-9_]+$ ]]; then
  fail "SQL_RUNNER_RUN_ID must contain only letters, digits and _"
fi

mkdir -p tmp
OUT="tmp/deploy_stamp_${RUN_ID}.sql"

if ! git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  fail "not inside a git work tree: $(pwd)"
fi

RELEASE_TAG="$(git describe --tags --exact-match 2>/dev/null || true)"
GIT_DESCRIBE="$(git describe --tags --always --dirty)" || fail "git describe failed"
GIT_COMMIT="$(git rev-parse HEAD)" || fail "git rev-parse HEAD failed"
if [[ -n "$(git status --porcelain)" ]]; then
  GIT_DIRTY="Y"
else
  GIT_DIRTY="N"
fi

# Each value goes into a double-quoted define and then a single-quoted SQL literal, with
# substitution on. Refuse anything that could end either quote, split a line or start a new
# substitution variable, rather than escape it.
check_value() {
  local name="$1" value="$2"
  case "${value}" in
    *'"'* | *"'"* | *'&'* | *$'\n'* | *$'\r'*)
      fail "${name} contains a quote, an ampersand or a line break: ${value}"
      ;;
  esac
}
# The contract version is the one in the contract file at this commit, found as
# scripts/contract-to-sql.mjs finds it by default: contract/<APP_NAME>.gsc.json, APP_NAME from
# road.config. It is read here, not from road_contract, because 00_full.sql writes the record before
# the separate deploy/create/generated/96_contract.sql step loads the contract.
# An application may have no contract: then the version is empty and the column is null.
APP_NAME=""
if [[ -f road.config ]]; then
  APP_NAME="$(sed -n 's/^APP_NAME=\(.*\)$/\1/p' road.config | head -n 1 | sed 's/^[[:space:]]*//; s/[[:space:]]*$//')"
fi
CONTRACT_VERSION=""
if [[ -z "${APP_NAME}" ]]; then
  echo "[INFO] deploy-stamp: road.config has no APP_NAME; no contract version recorded" >&2
elif [[ ! -f "contract/${APP_NAME}.gsc.json" ]]; then
  echo "[INFO] deploy-stamp: no contract/${APP_NAME}.gsc.json; no contract version recorded" >&2
else
  CONTRACT_FILE="contract/${APP_NAME}.gsc.json"
  command -v node >/dev/null 2>&1 || fail "node is needed to read ${CONTRACT_FILE}"
  CONTRACT_VERSION="$(node -e '
    const file = process.argv[1];
    let doc;
    try { doc = JSON.parse(require("fs").readFileSync(file, "utf8")); }
    catch (e) { console.error(`${file} is not valid JSON: ${e.message}`); process.exit(1); }
    const v = doc?.envelope?.contract_version;
    if (typeof v !== "string" || v === "") { console.error(`${file} has no envelope.contract_version`); process.exit(1); }
    process.stdout.write(v);
  ' "${CONTRACT_FILE}")" || fail "could not read the contract version from ${CONTRACT_FILE}"
fi

check_value release_tag "${RELEASE_TAG}"
check_value git_describe "${GIT_DESCRIBE}"
check_value git_commit "${GIT_COMMIT}"
check_value contract_version "${CONTRACT_VERSION}"

printf 'prompt [INFO] DEPLOY STAMP %s\ndefine run_id = "%s"\ndefine release_tag = "%s"\ndefine git_describe = "%s"\ndefine git_commit = "%s"\ndefine git_dirty = "%s"\ndefine contract_version = "%s"\ndefine stamp_ok = "Y"\n' \
  "${GIT_DESCRIBE}" "${RUN_ID}" "${RELEASE_TAG}" "${GIT_DESCRIBE}" "${GIT_COMMIT}" "${GIT_DIRTY}" "${CONTRACT_VERSION}" >"${OUT}"
