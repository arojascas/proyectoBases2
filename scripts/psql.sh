#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."

docker compose exec -T postgres-principal sh -c '
    export PGPASSWORD="$INVENTARIO_PASSWORD"
    exec psql -X -h 127.0.0.1 -U inventario_app -d "$POSTGRES_DB" \
        -v ON_ERROR_STOP=1 -P pager=off "$@"
' sh "$@"
