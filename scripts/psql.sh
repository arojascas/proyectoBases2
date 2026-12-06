#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."

service=cliente
mode=app
host=haproxy
port=5433
while [[ $# -gt 0 ]]; do
    case "$1" in
        --admin) mode=admin ;;
        --nodo1) host=postgres-nodo1; port=5432 ;;
        --nodo2) host=postgres-nodo2; port=5432 ;;
        *) break ;;
    esac
    shift
done

timeout 20 docker compose exec -T "$service" sh -c '
    mode=$1
    host=$2
    port=$3
    shift 3
    export PGCONNECT_TIMEOUT="${PGCONNECT_TIMEOUT:-5}"
    export PGOPTIONS="${PGOPTIONS:--c statement_timeout=15000}"
    if [ "$mode" = admin ]; then
        export PGPASSWORD="$POSTGRES_PASSWORD"
        user="$POSTGRES_USER"
    else
        export PGPASSWORD="$INVENTARIO_PASSWORD"
        user=inventario_app
    fi
    exec psql -X -h "$host" -p "$port" -U "$user" -d "$POSTGRES_DB" \
        -v ON_ERROR_STOP=1 -P pager=off "$@"
' sh "$mode" "$host" "$port" "$@"
