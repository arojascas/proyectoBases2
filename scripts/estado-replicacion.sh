#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."

printf '\n--- Patroni ---\n'
if ! docker compose exec -T postgres-nodo1 patronictl -c /etc/patroni/patroni.yml list </dev/null; then
    docker compose exec -T postgres-nodo2 patronictl -c /etc/patroni/patroni.yml list </dev/null
fi

for nodo in 1 2; do
    printf '\n--- postgres-nodo%s ---\n' "$nodo"
    bash scripts/psql.sh "--nodo$nodo" --admin -c '
        SELECT pg_is_in_recovery() AS es_respaldo;
        SELECT status, sender_host, sender_port
        FROM pg_stat_wal_receiver;
    ' </dev/null || true
done

printf '\n--- Principal por HAProxy ---\n'
bash scripts/psql.sh --admin -c '
    SELECT pg_is_in_recovery() AS es_respaldo;
    SELECT application_name, state, sync_state, sent_lsn, replay_lsn
    FROM pg_stat_replication;
' </dev/null || true
