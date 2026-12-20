#!/usr/bin/env bash
# One-off (road-atlas D-10, 17 December 2026): give RoadkitDB's deploy user ROAD_DEPLOY a password
# and save road-kit's proxy connection, roadkitdb_roadkit_dev = road_deploy[road_kit_dev].
# The script generates the password itself. Nobody types or sees it: it goes into the database, the
# saved connection and the login keychain (road-secrets), and is never printed or logged.
# Run it yourself in a terminal. Safe to run again: it sets a new password each time.
set -euo pipefail

WALLET=/Users/simon/Projects/Wallets/Wallet_RoadkitDB.zip
TNS=roadkitdb_medium
CONN=roadkitdb_roadkit_dev
KEY=road/roadkitdb/dev/db/ROAD_DEPLOY

# Upper and lower case, digits and dots: meets ADB's rules and needs no quoting.
PW="Road.$(openssl rand -hex 8).Dev9"

echo "Setting ROAD_DEPLOY's password and saving ${CONN} as road_deploy[road_kit_dev]..."
sql -S /nolog >/dev/null <<EOF
whenever sqlerror exit failure
conn -name roadkitdb_admin
alter user road_deploy identified by "${PW}";
conn -cloudconfig ${WALLET} -save ${CONN} -savepwd -replace road_deploy[road_kit_dev]/"${PW}"@${TNS}
exit
EOF

echo "Storing it in road-secrets as ${KEY}..."
if road-secrets list road/roadkitdb --all 2>/dev/null | grep -q "^${KEY}"; then
  road-secrets delete "${KEY}" --yes >/dev/null
fi
printf '%s\n' "${PW}" | road-secrets add --app roadkitdb --env dev --kind db --name ROAD_DEPLOY \
  --connection "${CONN}" --wallet "${WALLET}" --tns "${TNS}"
unset PW
road-secrets check "${KEY}"
echo "Done. road-kit's dev connection ${CONN} logs in as ROAD_KIT_DEV through ROAD_DEPLOY."
