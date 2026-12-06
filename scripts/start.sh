#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."

docker build -t proyecto-bases2-patroni:17 database/patroni
docker compose up -d --wait --wait-timeout 240
bash scripts/estado-replicacion.sh
