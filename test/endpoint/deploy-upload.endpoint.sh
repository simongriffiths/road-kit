#!/usr/bin/env bash
set -euo pipefail

# The deploy upload route (file-upload-and-ui-delivery-spec section 7.4) refuses every request
# without a live one-time token, and stores nothing. Between deploys no token is live, so this is
# the state the route is in nearly all the time. The upload itself is exercised by every
# bin/deploy-react.sh run, which checks the SHA-256 the route answers with.

source bin/assert-http.sh

UPLOAD_URL="${UI_ROOT_URL%/ui/*}/deploy/ui/${APP_NAME}"
PROBE_PATH="endpoint-test-probe-$$.txt"
BODY_FILE="$(mktemp)"
printf 'probe' > "${BODY_FILE}"
PROBE_SHA="$(shasum -a 256 "${BODY_FILE}" | cut -c1-64)"

RESPONSE_FILE="$(mktemp)"
post() {
  local token_header="$1"
  curl -s -o "${RESPONSE_FILE}" -w '%{http_code}' -X POST \
    -H 'Content-Type: application/octet-stream' \
    ${token_header:+-H "${token_header}"} \
    -H "X-Asset-Path: ${PROBE_PATH}" \
    -H "X-Asset-Sha256: ${PROBE_SHA}" \
    -H 'X-Asset-Type: text/plain' \
    --data-binary @"${BODY_FILE}" "${UPLOAD_URL}"
}

STATUS="$(post "")"
assert_http "POST /deploy/ui/<app> without a token returns 401" 401 "${STATUS}" "$(cat "${RESPONSE_FILE}")"

STATUS="$(post "X-Upload-Token: $(openssl rand -hex 32)")"
assert_http "POST /deploy/ui/<app> with an unknown token returns 401" 401 "${STATUS}" "$(cat "${RESPONSE_FILE}")"

STATUS="$(post "X-Upload-Token: not-a-token")"
assert_http "POST /deploy/ui/<app> with a malformed token returns 401" 401 "${STATUS}" "$(cat "${RESPONSE_FILE}")"

rm -f "${BODY_FILE}" "${RESPONSE_FILE}"

# Nothing was stored: the probe path must not be served.
STATUS="$(curl -s -o /dev/null -w '%{http_code}' "${UI_ROOT_URL}/${PROBE_PATH}")"
assert_http "A refused upload stores nothing" 404 "${STATUS}" ""
