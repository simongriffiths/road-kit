#!/usr/bin/env bash
set -euo pipefail

# Compares the files road-cal and road-kit are supposed to hold identically.
#
# The shared surface is maintained BY HAND -- every road-kit change reaches road-cal by copying, and
# vice versa. Spec patch 06 added five tables, three packages, a secured context and a test suite to
# that surface at exactly the moment the two repos most needed to agree (risk 10.4). This is the
# cheap mitigation: it will not stop divergence, but it makes divergence visible on demand rather
# than at the next backport.
#
# Files NOT listed here diverge deliberately -- 95_data.sql, 99_verify.sql, road.config, the ORDS
# modules and anything naming an application. The endpoint test files are also deliberately
# per-repo (build-plan-08 section 7 Q2): road-cal's admin fixtures name events.purge and
# calendar_admin, road-kit's name todo.purge and todo_admin, so byte-identical was never available
# and parameterising a test fixture to win this check would be the tail wagging the dog.
#
# WHAT THIS CHECK CANNOT SEE is the thing to remember about it. The list is maintained BY HAND, so
# a framework-shaped file that was never added simply has no opinion attached to it. road_audit_api
# is the worked example: specified as framework-generic in spec-patch-01-concurrency, described in
# road-cal's own API contract as "the road-kit-generic" one, and absent from road-kit entirely
# until 2026-08-19 -- because nobody had listed it here. Adding a file to the shared surface means
# adding it to this array in the same commit.

PROJECT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

# The peer is derived, not hardcoded, because this file is itself on the shared list below and so
# must behave correctly when run from EITHER repo. Hardcoding ../road-cal made it byte-identical
# and wrong in one of the two.
# A consumer has exactly one framework; the framework has several consumers. So anything that is
# not road-kit compares against road-kit, and road-kit itself has no single correct peer and must
# be told which consumer to compare against.
#
# This replaced a two-name case that knew only road-kit and road-cal. The file was copied to a
# third repository without extending it, so it exited rather than comparing anything -- in quorate,
# the repository that had diverged most. A check that silently does not run is worse than no check,
# because its silence reads as agreement.
case "$(basename "${PROJECT_ROOT}")" in
  road-kit) PEER_DEFAULT="" ;;
  *)        PEER_DEFAULT="${PROJECT_ROOT}/../road-kit" ;;
esac
PEER="${ROAD_PEER_PATH:-${PEER_DEFAULT}}"

if [[ -z "${PEER}" ]]; then
  echo "[ERROR] road-kit has more than one consumer, so there is no single peer to infer" >&2
  echo "[ERROR] Set ROAD_PEER_PATH to the consumer you want to compare against" >&2
  exit 2
fi

if [[ ! -d "${PEER}" ]]; then
  echo "[ERROR] Peer repository not found: ${PEER}" >&2
  echo "[ERROR] Set ROAD_PEER_PATH to override" >&2
  exit 2
fi

SHARED_FILES=(
  db/tables/road_principals.create.sql        db/tables/road_principals.drop.sql
  db/tables/road_roles.create.sql             db/tables/road_roles.drop.sql
  db/tables/road_permissions.create.sql       db/tables/road_permissions.drop.sql
  db/tables/road_role_permissions.create.sql  db/tables/road_role_permissions.drop.sql
  db/tables/road_principal_roles.create.sql   db/tables/road_principal_roles.drop.sql
  db/tables/road_config.create.sql            db/tables/road_config.drop.sql
  db/tables/error_log.create.sql              db/tables/error_log.drop.sql
  db/triggers/road_principals_updated_at.create.sql db/triggers/road_principals_updated_at.drop.sql
  db/triggers/road_config_updated_at.create.sql     db/triggers/road_config_updated_at.drop.sql
  db/indexes/road_principals_email.create.sql       db/indexes/road_principals_email.drop.sql
  db/indexes/road_principal_roles_role.create.sql   db/indexes/road_principal_roles_role.drop.sql
  db/package_specs/road_ctx_pkg.pks           db/package_bodies/road_ctx_pkg.pkb
  db/package_specs/road_ctx_pkg_test.pks      db/package_bodies/road_ctx_pkg_test.pkb
  db/package_specs/road_admin_api.pks         db/package_bodies/road_admin_api.pkb
  db/package_specs/road_admin_api_test.pks    db/package_bodies/road_admin_api_test.pkb
  db/package_specs/error_api.pks              db/package_bodies/error_api.pkb
  db/package_specs/error_api_test.pks         db/package_bodies/error_api_test.pkb
  db/package_specs/jwt_scaffold_auth_api.pks  db/package_bodies/jwt_scaffold_auth_api.pkb
  deploy/create/65_contexts.sql               deploy/drop/65_contexts.sql
  deploy/create/96_assertions.sql             deploy/drop/96_assertions.sql
  db/tables/road_api_log.create.sql           db/tables/road_api_log.drop.sql
  db/package_specs/road_audit_api.pks         db/package_bodies/road_audit_api.pkb
  db/package_specs/road_audit_api_test.pks    db/package_bodies/road_audit_api_test.pkb
  bin/get-test-token.sh                       bin/run-endpoint-tests.sh
  bin/check-handler-coverage.sh
  # bin/rotate-scaffold-credential.sh was removed from the shared surface on 2026-08-26.
  # spec-patch-09 phase 3 deleted it here -- it rewrote password constants in a package body
  # that no longer has any. road-cal still holds the file until it adopts the patch, so this
  # is a deliberate current divergence, which is what an unlisted file means. Delete the
  # file there in the adoption commit; do not re-add this line.
  bin/check-road-kit-parity.sh
  admin/grant-schema-privileges.sql
  test/endpoint/auth-conformance.endpoint.sh
  planning/coding-standards-v1.md
  planning/ui-theme-standards-v1.md

  # Added 2026-09-06. The credential convention itself, because it failed by not travelling:
  # road-cal's local.env carried ROAD_TEST_PASSWORD and quorate's example never named the variable,
  # so quorate's local.env was written without it and three of its scripts could not run. The
  # example is the only place the convention is written down, so it is the thing that has to be
  # identical. config/local.env is NOT listed and never will be -- it is gitignored and per-machine,
  # and identical would mean sharing a password.
  # ROAD_TEST_PASSWORD itself is no longer used (road-kit, 2026-12-20): the endpoint and browser
  # suites make their own test principal for each run.
  config/local.env.example

  # spec-patch-15 (agents and API keys), added 2026-11-15 and commented out until the first
  # consumer adopts it: an entry here that the peer lacks fails the check, and no consumer has these
  # yet (road-tracker has its own tenancy-aware version, to be replaced at its next upgrade). Uncomment
  # in that consumer's adoption commit. The agents and api_auth module scripts are not listed: their
  # module names carry the application's alias, as the admin module's do. tools/road-cli/commands.js
  # and skills/ are the application's own.
  # db/tables/road_agents.create.sql            db/tables/road_agents.drop.sql
  # db/tables/road_api_keys.create.sql          db/tables/road_api_keys.drop.sql
  # db/indexes/road_agents_owner.create.sql     db/indexes/road_agents_owner.drop.sql
  # db/indexes/road_api_keys_agent.create.sql   db/indexes/road_api_keys_agent.drop.sql
  # db/package_specs/road_agent_api.pks         db/package_bodies/road_agent_api.pkb
  # db/package_specs/road_agent_api_test.pks    db/package_bodies/road_agent_api_test.pkb
  # tools/road-cli/road-cli                     scripts/generate-skill.mjs

  # spec-patch-20 (passkeys), added 2026-12-25 and commented out until the first consumer adopts it,
  # as the spec-patch-15 files above are.
  # db/tables/passkey_credentials.create.sql    db/tables/passkey_credentials.drop.sql
  # db/tables/passkey_challenges.create.sql     db/tables/passkey_challenges.drop.sql
  # db/tables/signin_links.create.sql           db/tables/signin_links.drop.sql
  # db/indexes/passkey_credentials_principal.create.sql  db/indexes/passkey_credentials_principal.drop.sql
  # db/package_specs/passkey_api.pks            db/package_bodies/passkey_api.pkb
  # db/package_specs/passkey_api_test.pks       db/package_bodies/passkey_api_test.pkb
  # db/tables/email_queue.create.sql            db/tables/email_queue.drop.sql
  # db/indexes/road_decisions_passkey_refused.create.sql  db/indexes/road_decisions_passkey_refused.drop.sql
  # db/indexes/email_queue_principal.create.sql db/indexes/email_queue_principal.drop.sql
  # db/package_specs/email_api.pks              db/package_bodies/email_api.pkb
  # db/package_specs/email_api_test.pks         db/package_bodies/email_api_test.pkb
  # db/jobs/road_send_email.create.sql          db/jobs/road_send_email.drop.sql
  # bin/set-mail-credential.sh                  bin/send-test-email.sh
  # bin/grant-email-privileges.sh               bin/set-person-email.sh
  # bin/add-person.sh                           bin/make-setup-link.sh
  # test/endpoint/passkeys.endpoint.sh          test/endpoint/passkeys.test.mjs

  # spec-patch-16 (the governed surface pieces), added 2026-11-15 and commented out until the first
  # consumer adopts them, as the spec-patch-15 files above are. road-tracker has its own tenancy-aware
  # rt_action_pkg and rt_rest_pkg and replaces their generic half with these at its next upgrade
  # (spec-patch-16 section 6.7). api/routes.mjs, contract/ and skills/ are the application's own.
  # db/tables/road_contract.create.sql          db/tables/road_contract.drop.sql
  # db/package_specs/road_surface_api.pks       db/package_bodies/road_surface_api.pkb
  # db/package_specs/road_surface_api_test.pks  db/package_bodies/road_surface_api_test.pkb
  # scripts/contract-to-sql.mjs                 scripts/generate-modules.mjs
  # scripts/lib/contract-merge.mjs              test/contract/check-contract-coverage.mjs

  # Added 2026-08-29 with the B-01 back-port, per the rule in this header: a file becomes shared in
  # the same commit that lists it here. Every one of these is framework-shaped and was identical in
  # both repositories while being watched by nothing.
  #
  # The spec-patch-09 switch surface:
  bin/render-auth-config.sh                   bin/ensure-auth-key.sh
  deploy/create/80_standalone.sql.tmpl        deploy/create/80_standalone.external_oidc.sql.tmpl
  db/package_specs/jwt_scaffold_crypto.pks    db/package_bodies/jwt_scaffold_crypto.pkb
  db/package_specs/jwt_scaffold_crypto_test.pks db/package_bodies/jwt_scaffold_crypto_test.pkb
  db/package_specs/jwt_scaffold_auth_api_test.pks db/package_bodies/jwt_scaffold_auth_api_test.pkb
  db/tables/jwt_scaffold_credentials.create.sql db/tables/jwt_scaffold_credentials.drop.sql
  db/triggers/jwt_scaffold_credentials_updated_at.create.sql
  db/triggers/jwt_scaffold_credentials_updated_at.drop.sql
  #
  # session_api reports the caller's scope, which is what made its absence here matter: road-kit's
  # copy read a column phase 4 had deliberately set to null, and nothing compared the two.
  db/package_specs/session_api.pks            db/package_bodies/session_api.pkb
  #
  # 80_standalone.generated.sql is deliberately NOT listed: it is rendered per repository from the
  # templates above and carries each one's own host, so identical would be wrong.
)

DIVERGED=0
MISSING=0

for f in "${SHARED_FILES[@]}"; do
  if [[ ! -f "${PROJECT_ROOT}/${f}" ]]; then
    echo "[FAIL] missing here: ${f}" >&2; MISSING=$(( MISSING + 1 )); continue
  fi
  if [[ ! -f "${PEER}/${f}" ]]; then
    echo "[FAIL] missing in peer: ${f}" >&2; MISSING=$(( MISSING + 1 )); continue
  fi
  if ! diff -q "${PROJECT_ROOT}/${f}" "${PEER}/${f}" >/dev/null 2>&1; then
    echo "[FAIL] diverged: ${f}" >&2; DIVERGED=$(( DIVERGED + 1 ))
  fi
done

echo "[INFO] Checked ${#SHARED_FILES[@]} shared files against ${PEER}"

if [[ "${DIVERGED}" -gt 0 || "${MISSING}" -gt 0 ]]; then
  echo "[FAIL] ${DIVERGED} diverged, ${MISSING} missing" >&2
  exit 1
fi

echo "[PASS] Shared surface is identical"
