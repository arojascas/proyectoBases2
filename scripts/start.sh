#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."

docker build -t proyecto-bases2-patroni:17 database/patroni
docker compose up -d --wait --wait-timeout 240 postgres-nodo1 postgres-nodo2 haproxy cliente
bash scripts/psql.sh --admin -q < database/init/05_monitor.sql
docker compose up -d --wait --wait-timeout 120 prometheus grafana
bash scripts/estado-replicacion.sh
printf 'Grafana: http://localhost:3000  Prometheus: http://localhost:9090\n'
