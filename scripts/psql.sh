#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."

service=postgres-principal
mode=app
while [[ $# -gt 0 ]]; do
    case "$1" in
        --respaldo) service=postgres-respaldo ;;
        --admin) mode=admin ;;
        *) break ;;
    esac
    shift
done

docker compose exec -T "$service" sh -c '
    export PGCONNECT_TIMEOUT=5
    mode=$1
    shift
    if [ "$mode" = admin ]; then
        set -- -U "$POSTGRES_USER" "$@"
    else
        export PGPASSWORD="$INVENTARIO_PASSWORD"
        set -- -h 127.0.0.1 -U inventario_app "$@"
    fi
    exec psql -X -d "$POSTGRES_DB" -v ON_ERROR_STOP=1 -P pager=off "$@"
' sh "$mode" "$@"
