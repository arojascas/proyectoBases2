#!/usr/bin/env bash
set -euo pipefail

: "${NODO_NOMBRE:?Falta NODO_NOMBRE}"
: "${POSTGRES_DB:?Falta POSTGRES_DB}"
: "${POSTGRES_USER:?Falta POSTGRES_USER}"
: "${POSTGRES_PASSWORD:?Falta POSTGRES_PASSWORD}"
: "${INVENTARIO_PASSWORD:?Falta INVENTARIO_PASSWORD}"
: "${REPLICATION_PASSWORD:?Falta REPLICATION_PASSWORD}"
: "${PGDATA:?Falta PGDATA}"

mkdir -p "$PGDATA"
chown postgres:postgres "$PGDATA"
chmod 700 "$PGDATA"

envsubst < /etc/patroni/patroni.yml.template > /etc/patroni/patroni.yml
chown postgres:postgres /etc/patroni/patroni.yml
chmod 600 /etc/patroni/patroni.yml

exec gosu postgres patroni /etc/patroni/patroni.yml
