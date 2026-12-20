#!/usr/bin/env bash
# One-off (road-atlas D-10): set the password of the database user ROAD_DEPLOY on RoadkitDB, and save
# road-kit's SQLcl connection roadkitdb_roadkit_dev, which logs in as ROAD_DEPLOY into the schema
# ROAD_KIT_DEV.
#
# Run it yourself in a terminal, not inside SQLcl. It asks for the new password twice, at a hidden
# prompt. The password goes to SQLcl on standard input: it is never printed, logged or put on a
# command line. It connects as ADMIN through the SQLcl saved connection roadkitdb_admin.
#
# Safe to run again: each run sets the password you type. Any other SQLcl connection that logs in as
# ROAD_DEPLOY must then be saved again with the same password.
set -euo pipefail

WALLET=/Users/simon/Projects/Wallets/Wallet_RoadkitDB.zip
TNS=roadkitdb_medium
CONN=roadkitdb_roadkit_dev

[[ -f "${WALLET}" ]] || { echo "[ERROR] Wallet not found: ${WALLET}" >&2; exit 1; }

printf 'New password for ROAD_DEPLOY on RoadkitDB (hidden): ' >&2
IFS= read -rs PW; printf '\n' >&2
printf 'Type it again (hidden): ' >&2
IFS= read -rs PW2; printf '\n' >&2
[[ "${PW}" == "${PW2}" ]] || { echo "[ERROR] The two passwords differ." >&2; exit 2; }
unset PW2
# Autonomous Database: 12 to 30 characters, upper and lower case and a digit. No double quote,
# because the password is quoted in the SQL below.
if (( ${#PW} < 12 || ${#PW} > 30 )) || [[ "${PW}" != *[A-Z]* || "${PW}" != *[a-z]* || "${PW}" != *[0-9]* || "${PW}" == *'"'* ]]; then
  echo "[ERROR] The password needs 12 to 30 characters, upper and lower case and a digit, and no double quote." >&2
  exit 2
fi

echo "Setting ROAD_DEPLOY's password as ADMIN, and saving ${CONN} as road_deploy[road_kit_dev]..."
sql -S /nolog >/dev/null <<EOF
whenever sqlerror exit failure
conn -name roadkitdb_admin
alter user road_deploy identified by "${PW}";
conn -cloudconfig ${WALLET} -save ${CONN} -savepwd -replace road_deploy[road_kit_dev]/"${PW}"@${TNS}
exit
EOF
unset PW

echo "Checking who ${CONN} logs in as..."
got="$(sql -S /nolog <<EOF
whenever sqlerror exit failure
set heading off feedback off pagesize 0
conn -name ${CONN}
select sys_context('userenv','session_user') || ' ' || sys_context('userenv','proxy_user')
       || ' ' || upper(sys_context('userenv','db_name')) from dual;
exit
EOF
)"
got="$(echo "${got}" | tr -s ' \n' ' ' | sed 's/^ //; s/ $//')"
if [[ "${got}" != "ROAD_KIT_DEV ROAD_DEPLOY "* || "${got}" != *ROADKITDB* ]]; then
  echo "[ERROR] ${CONN}: expected ROAD_KIT_DEV through ROAD_DEPLOY on RoadkitDB, got: ${got}" >&2
  exit 1
fi
echo "  ${CONN}: ${got}"
echo "Done. ${CONN} logs in as ROAD_KIT_DEV through ROAD_DEPLOY."
