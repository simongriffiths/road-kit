#!/usr/bin/env bash
set -euo pipefail

# S1 of the OAuth 2.0 spike: give SPIKE_OAUTH2.IDP_CONFIG its RSA signing key and client secret.
#
# Follows bin/ensure-auth-key.sh: the key is generated locally with openssl and piped to SQLcl
# through bin/run-sql.sh --query, which writes no log and no file holding the SQL. The key is
# stored only in IDP_CONFIG. The client secret is stored only as its SHA-256 hex digest; the
# plaintext is written to the one file named on the command line (mode 600), outside the repo,
# so the caller can use it for curl tests.
#
# ENCODING (from ensure-auth-key.sh, established empirically there): DBMS_CRYPTO.SIGN wants the
# base64 TEXT of a PKCS#1 DER key, so -traditional is needed on both genrsa and rsa.
#
# Usage: spike/oauth2/s1_load_secrets.sh <secret-output-file>
#   Runs against env admin (ADMIN on roadkitdb). Re-running replaces both key and secret.

PROJECT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
SECRET_FILE="${1:-}"
[[ -n "${SECRET_FILE}" ]] || { echo "Usage: $0 <secret-output-file>" >&2; exit 2; }
case "${SECRET_FILE}" in
  "${PROJECT_ROOT}"/*) echo "[ERROR] the secret file must be outside the repository" >&2; exit 2 ;;
esac

PRIVATE_PEM="$(openssl genrsa -traditional 2048 2>/dev/null)"
PRIVATE_KEY_B64="$(printf '%s\n' "${PRIVATE_PEM}" | openssl rsa -traditional -outform DER 2>/dev/null | base64 | tr -d '\n')"
MODULUS_HEX="$(printf '%s\n' "${PRIVATE_PEM}" | openssl rsa -noout -modulus 2>/dev/null | sed 's/^Modulus=//')"
EXPONENT_DEC="$(printf '%s\n' "${PRIVATE_PEM}" | openssl rsa -noout -text 2>/dev/null | sed -n 's/.*publicExponent: \([0-9]*\) .*/\1/p')"
unset PRIVATE_PEM

if [[ -z "${PRIVATE_KEY_B64}" || -z "${MODULUS_HEX}" || -z "${EXPONENT_DEC}" ]]; then
  echo "[ERROR] Key generation failed - openssl produced incomplete output" >&2
  exit 1
fi

JWK_PARTS="$(python3 -I - "${MODULUS_HEX}" "${EXPONENT_DEC}" <<'PY'
import base64, sys
def b64url(raw):
    return base64.urlsafe_b64encode(raw).decode().rstrip('=')
n = bytes.fromhex(sys.argv[1])
e_int = int(sys.argv[2])
print(b64url(n))
print(b64url(e_int.to_bytes((e_int.bit_length() + 7) // 8, 'big')))
PY
)"
PUBLIC_N="$(printf '%s\n' "${JWK_PARTS}" | sed -n '1p')"
PUBLIC_E="$(printf '%s\n' "${JWK_PARTS}" | sed -n '2p')"
KID="spike-oauth2-$(printf '%s' "${PRIVATE_KEY_B64}" | shasum -a 256 | awk '{print substr($1, 1, 12)}')"

# 32 random bytes, base64url without padding. Only the digest goes to the database.
CLIENT_SECRET="$(openssl rand -base64 32 | tr '+/' '-_' | tr -d '=\n')"
SECRET_HASH="$(printf '%s' "${CLIENT_SECRET}" | shasum -a 256 | awk '{print $1}')"

# The SQL is built by a function so its heredoc is not inside $( ), which bash 3.2 misparses.
build_sql() {
  cat <<EOF
-- INTENT
-- Purpose: S1 of the OAuth 2.0 spike. Store the issuer's RSA key and client-secret digest.
-- Approach: one UPDATE of SPIKE_OAUTH2.IDP_CONFIG row 1, through query mode so the key is not logged.
-- Expected: KEYS_STORED.
whenever sqlerror exit failure rollback
set heading off feedback off pagesize 0 verify off echo off termout on
set serveroutput on size unlimited
declare
  l_rows number;
begin
  update spike_oauth2.idp_config
     set private_key_b64    = '${PRIVATE_KEY_B64}',
         public_n           = '${PUBLIC_N}',
         public_e           = '${PUBLIC_E}',
         kid                = '${KID}',
         client_secret_hash = '${SECRET_HASH}',
         updated_at         = systimestamp
   where config_id = 1;
  l_rows := sql%rowcount;
  if l_rows <> 1 then
    rollback;
    raise_application_error(-20001, 'Expected to update 1 config row, updated ' || l_rows);
  end if;
  commit;
  dbms_output.put_line('KEYS_STORED');
end;
/
EOF
}

OUTPUT="$(build_sql | SQL_RUNNER_CONFIG="${SQL_RUNNER_CONFIG:-${PROJECT_ROOT}/config/connections.conf}" \
  "${PROJECT_ROOT}/bin/run-sql.sh" --query --env admin 2>&1)" || true
unset PRIVATE_KEY_B64

if ! printf '%s' "${OUTPUT}" | grep -q "KEYS_STORED"; then
  echo "[ERROR] Failed to store the key and secret" >&2
  # Error lines only: SQLcl's report repeats the failing statement, which holds the private key.
  printf '%s\n' "${OUTPUT}" | grep -E '^(\[ERROR\]|ORA-|PLS-|SP2-)' >&2 || true
  exit 1
fi

( umask 077; printf '%s\n' "${CLIENT_SECRET}" > "${SECRET_FILE}" )
chmod 600 "${SECRET_FILE}"
unset CLIENT_SECRET

echo "[INFO] kid: ${KID}"
echo "[INFO] Key and secret digest stored in SPIKE_OAUTH2.IDP_CONFIG only"
echo "[INFO] Client secret written to ${SECRET_FILE} (mode 600)"
