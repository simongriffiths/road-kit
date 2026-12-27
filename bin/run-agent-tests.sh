#!/usr/bin/env bash
set -euo pipefail
# Agents, API keys and road-cli over HTTP (spec-patch-15). Adds the test people TEST_AGENT_OWNER,
# TEST_AGENT_OTHER and TEST_AGENT_ADMIN (test/agents/10_setup.sql), mints short-lived tokens for them straight from the
# database (bin/get-test-token.sh with --scope, so no password is needed), runs the tests in
# test/agents and the browser smoke tests, then removes the test people and every agent, key and
# todo they made, whatever the result (test/agents/90_cleanup.sql). Tokens and keys are never printed.
#
#   bin/run-agent-tests.sh --env dev
#
# Needs the demo (deploy/create/97_demo.sql), which switches self-serve agents on with todo_agent.

PROJECT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "${PROJECT_ROOT}"
ENV_NAME="${2:-dev}"
[[ "${1:-}" == "--env" ]] || { echo "Usage: bin/run-agent-tests.sh --env <env>" >&2; exit 2; }
[[ -f config/local.env ]] && source config/local.env
source road.config
: "${ROAD_ORDS_HOST:?ROAD_ORDS_HOST must be set (config/local.env)}"

run() { bin/run-sql.sh --env "$1" --script "$2" >/dev/null 2>&1 || { echo "[ERROR] $2 failed on $1" >&2; return 1; }; }
cleanup() { run "${ENV_NAME}" test/agents/90_cleanup.sql || true; }
trap cleanup EXIT

run "${ENV_NAME}" test/agents/10_setup.sql
mint() { bin/get-test-token.sh --env "${ENV_NAME}" --username "$1" --scope "activity.read road.agents.rw road.passkey.self_serve session.me.read todo.rw" --ttl 15; }
export TOKEN_OWNER="$(mint TEST_AGENT_OWNER)"
export TOKEN_ADMIN="$(mint TEST_AGENT_ADMIN)"
export TOKEN_OTHER="$(mint TEST_AGENT_OTHER)"
export ORDS_BASE_URL="${ROAD_ORDS_HOST%/}/ords/${API_BASE_PATH}/api/v1"
export AUTH_URL="${ROAD_ORDS_HOST%/}/ords/${API_BASE_PATH}/api-auth/tokens"

node test/agents/agents.test.mjs
node test/agents/activity.test.mjs
node test/agents/surface.test.mjs
node test/agents/road-cli.test.mjs

# My agents, Todos, Activity and the app shell in a browser, against the deployed scaffold app. They use no passkey, so
# they run at the ORDS host unless ROAD_APP_URL names another address of the app.
export ROAD_APP_URL="${ROAD_APP_URL:-${ROAD_ORDS_HOST%/}/ords/${UI_BASE_PATH}/ui/${APP_NAME}/}"
# An existing browser folder may be given; otherwise road-kit's own (npx playwright install).
export PLAYWRIGHT_BROWSERS_PATH="${PLAYWRIGHT_BROWSERS_PATH:-${PROJECT_ROOT}/.playwright-browsers}"
(cd hello_world && npx playwright test e2e/agents.smoke.spec.ts e2e/todos.smoke.spec.ts e2e/activity.smoke.spec.ts e2e/shell.smoke.spec.ts --config playwright.config.ts --reporter=line)
