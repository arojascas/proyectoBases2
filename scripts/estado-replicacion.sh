#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."

printf '\n--- Principal ---\n'
bash scripts/psql.sh --admin -c '
    SELECT pg_is_in_recovery() AS es_respaldo;
    SELECT application_name, state, sync_state, sent_lsn, replay_lsn
    FROM pg_stat_replication;
    SELECT slot_name, active, wal_status
    FROM pg_replication_slots;
' </dev/null

printf '\n--- Respaldo ---\n'
bash scripts/psql.sh --respaldo --admin -c '
    SELECT pg_is_in_recovery() AS es_respaldo;
    SELECT status, slot_name, sender_host, sender_port
    FROM pg_stat_wal_receiver;
' </dev/null
