#!/usr/bin/env bash
set -euo pipefail

# Passkeys over HTTP (spec-patch-20). Makes two test people, runs test/endpoint/passkeys.test.mjs,
# which creates P-256 keys and signs with them as a device does, then removes the people and puts
# signin.password back as it was, whatever the result. Run by bin/run-endpoint-tests.sh.
#
# It turns password sign-in off for a few seconds, so nothing else may sign in with a password on
# the same schema while it runs.

METHODS="$(curl -s "${AUTH_BASE_URL}/jwt-auth/methods")"
if [[ "${METHODS}" != *'"passkey":true'* ]]; then
  echo "[INFO] Passkeys are not on in this environment - passkey tests skipped: ${METHODS}"
  exit 0
fi

run_query() { "${PROJECT_ROOT}/bin/run-sql.sh" --query --env "${ROAD_ENV_NAME}" "$@"; }
# shellcheck source=bin/test-principals.sh
source "${PROJECT_ROOT}/bin/test-principals.sh"

# Their addresses end in .test, a domain reserved for tests, and email_api never sends to one. So the
# emails these tests ask for are queued and tried by the real job, and none leaves the database.
# The database records at most 20 public refusals an hour and 100 in 24 hours (passkey_api). ROOM is how
# many it will still record, after the ones that really happened, and the test expects no more than that.
# The cleanup takes this run's refusals out again, so runs do not use up the room.
PEOPLE=(TEST_PASSKEY_ONE TEST_PASSKEY_TWO)
# The address and domain that passkeys are made for come from the settings: they need not be the ORDS host,
# which this test calls directly.
SETTINGS="$(run_query <<'SQL' | tr -d ' \r'
set heading off feedback off pagesize 0 linesize 4000
select 'ORIGIN=' || regexp_substr(config_value, '[^, ]+') from road_config where config_key = 'passkey.origins';
select 'DOMAIN=' || lower(config_value) from road_config where config_key = 'passkey.domain';
select 'STATE=' || (select nvl(max(decision_id), 0) from road_decisions) || '|'
       || (select config_value from road_config where config_key = 'signin.password') || '|'
       || (select greatest(0, least(20 - count(case when decided_at > systimestamp - interval '1' hour then 1 end),
                                    100 - count(*)))
             from road_decisions
            where principal_id is null and action_id in ('passkeys.signin', 'passkeys.setup')
              and decided_at > systimestamp - interval '24' hour) from dual;
SQL
)"
STATE="$(sed -n 's/^STATE=//p' <<<"${SETTINGS}")"
export PASSKEY_ORIGIN="$(sed -n 's/^ORIGIN=//p' <<<"${SETTINGS}")"
export PASSKEY_DOMAIN="$(sed -n 's/^DOMAIN=//p' <<<"${SETTINGS}")"
[[ -n "${PASSKEY_ORIGIN}" && -n "${PASSKEY_DOMAIN}" ]] || { echo "[FAIL] could not read passkey.origins and passkey.domain" >&2; exit 1; }
[[ "${STATE}" =~ ^[0-9]+\|(on|off)?\|[0-9]+$ ]] || { echo "[FAIL] could not read signin.password and road_decisions" >&2; exit 1; }
export PASSKEY_FIRST_DECISION="${STATE%%|*}"
export PASSKEY_REFUSALS_ROOM="${STATE##*|}"
PASSWORD_SETTING="${STATE#*|}"; PASSWORD_SETTING="${PASSWORD_SETTING%|*}"

cleanup() {
  test_principals_run_sql >/dev/null 2>&1 <<SQL || echo "[FAIL] signin.password may still be off: it was '${PASSWORD_SETTING}'" >&2
whenever sqlerror exit failure rollback
update road_config set config_value = '${PASSWORD_SETTING}' where config_key = 'signin.password';
-- Refusals of public calls name no principal, so the cleanup of the test people does not find them.
delete from road_decisions
 where decision_id > ${PASSKEY_FIRST_DECISION} and principal_id is null
   and action_id in ('passkeys.signin', 'passkeys.setup', 'passkeys.limit');
commit;
SQL
  test_principals_cleanup "${PEOPLE[@]}"
}
trap cleanup EXIT

test_principals_cleanup "${PEOPLE[@]}"
test_principals_run_sql >/dev/null <<'SQL'
whenever sqlerror exit failure rollback
declare
  l_issuer varchar2(512 char);
  l_role   road_config.config_value%type;
  l_id     number;
begin
  execute immediate 'alter session disable parallel dml';
  select issuer into l_issuer from user_ords_jwt_profile;
  select config_value into l_role from road_config where config_key = 'default_principal_role';
  for s in (select column_value subject from table(sys.odcivarchar2list('TEST_PASSKEY_ONE', 'TEST_PASSKEY_TWO'))) loop
    insert into road_principals (issuer, subject, email, display_name, status)
    values (l_issuer, s.subject, lower(s.subject) || '@road-kit.test', 'Test user: passkeys', 'ACTIVE') returning principal_id into l_id;
    insert into road_principal_roles (principal_id, role_name) values (l_id, l_role);
  end loop;
  commit;
end;
/
SQL

# A password for one of them, to show that the right password is refused while passwords are off.
PASSKEY_TEST_PASSWORD="$(python3 -c 'import secrets; print(secrets.token_hex(16))')"
DERIVED="$(printf '%s' "${PASSKEY_TEST_PASSWORD}" | pbkdf2_derive "${PBKDF2_DEFAULT_ITERATIONS}")"
credential_merge_sql TEST_PASSKEY_ONE "$(sed -n 1p <<<"${DERIVED}")" "$(sed -n 2p <<<"${DERIVED}")" \
  "${PBKDF2_DEFAULT_ITERATIONS}" | test_principals_run_sql >/dev/null

PASSKEY_TEST_PASSWORD="${PASSKEY_TEST_PASSWORD}" node "${PROJECT_ROOT}/test/endpoint/passkeys.test.mjs"
