whenever oserror exit failure rollback
whenever sqlerror exit failure rollback

prompt === deploy indexes ===
@bin/sql/log BEGIN db/indexes/road_principals_email.create.sql
@db/indexes/road_principals_email.create.sql
@bin/sql/log END db/indexes/road_principals_email.create.sql
@bin/sql/log BEGIN db/indexes/road_principal_roles_role.create.sql
@db/indexes/road_principal_roles_role.create.sql
@bin/sql/log END db/indexes/road_principal_roles_role.create.sql
@bin/sql/log BEGIN db/indexes/road_decisions_idempotency.create.sql
@db/indexes/road_decisions_idempotency.create.sql
@bin/sql/log END db/indexes/road_decisions_idempotency.create.sql
@bin/sql/log BEGIN db/indexes/road_decisions_passkey_refused.create.sql
@db/indexes/road_decisions_passkey_refused.create.sql
@bin/sql/log END db/indexes/road_decisions_passkey_refused.create.sql
@bin/sql/log BEGIN db/indexes/road_agents_owner.create.sql
@db/indexes/road_agents_owner.create.sql
@bin/sql/log END db/indexes/road_agents_owner.create.sql
@bin/sql/log BEGIN db/indexes/road_api_keys_agent.create.sql
@db/indexes/road_api_keys_agent.create.sql
@bin/sql/log END db/indexes/road_api_keys_agent.create.sql
@bin/sql/log BEGIN db/indexes/passkey_credentials_principal.create.sql
@db/indexes/passkey_credentials_principal.create.sql
@bin/sql/log END db/indexes/passkey_credentials_principal.create.sql
@bin/sql/log BEGIN db/indexes/email_queue_principal.create.sql
@db/indexes/email_queue_principal.create.sql
@bin/sql/log END db/indexes/email_queue_principal.create.sql
