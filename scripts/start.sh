#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."

docker compose up -d --wait --wait-timeout 120 postgres-principal

# Estos dos archivos se pueden reaplicar al volumen existente sin reinicializarlo.
bash scripts/psql.sh --admin \
    -f /docker-entrypoint-initdb.d/04_replication.sql \
    -f /docker-entrypoint-initdb.d/03_seed.sql </dev/null

docker compose up -d --wait --wait-timeout 120 postgres-respaldo

printf 'Principal y respaldo iniciados. Consulta el estado con bash scripts/estado-replicacion.sh\n'
