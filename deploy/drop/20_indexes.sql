whenever oserror exit failure rollback
whenever sqlerror exit failure rollback

prompt === drop indexes ===
@bin/sql/log BEGIN db/indexes/road_decisions_idempotency.drop.sql
@db/indexes/road_decisions_idempotency.drop.sql
@bin/sql/log END db/indexes/road_decisions_idempotency.drop.sql
@bin/sql/log BEGIN db/indexes/road_agents_owner.drop.sql
@db/indexes/road_agents_owner.drop.sql
@bin/sql/log END db/indexes/road_agents_owner.drop.sql
@bin/sql/log BEGIN db/indexes/road_api_keys_agent.drop.sql
@db/indexes/road_api_keys_agent.drop.sql
@bin/sql/log END db/indexes/road_api_keys_agent.drop.sql
