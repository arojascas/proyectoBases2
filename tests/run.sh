#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."

bash scripts/psql.sh < tests/inventario.sql
docker compose exec -T postgres-principal bash -s < tests/concurrencia.sh
bash tests/replicacion.sh

printf 'PASS: todas las pruebas de inventario y replicación completadas\n'
