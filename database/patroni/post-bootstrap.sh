#!/usr/bin/env bash
set -euo pipefail

psql -X -v ON_ERROR_STOP=1 -v password="$POSTGRES_PASSWORD" -d postgres <<'SQL'
ALTER USER postgres PASSWORD :'password';
SQL

if ! psql -X -qAt -d postgres -c "SELECT 1 FROM pg_roles WHERE rolname = 'inventario_admin'" | grep -qx 1; then
    createuser --superuser --createdb inventario_admin
fi
psql -X -v ON_ERROR_STOP=1 -v password="$POSTGRES_PASSWORD" -d postgres <<'SQL'
ALTER ROLE inventario_admin LOGIN SUPERUSER CREATEDB PASSWORD :'password';
SQL

if ! psql -X -qAt -d postgres -c "SELECT 1 FROM pg_roles WHERE rolname = 'replicador'" | grep -qx 1; then
    createuser --replication replicador
fi
psql -X -v ON_ERROR_STOP=1 -v password="$REPLICATION_PASSWORD" -d postgres <<'SQL'
ALTER ROLE replicador LOGIN REPLICATION PASSWORD :'password';
SQL

if ! psql -X -qAt -d postgres -c "SELECT 1 FROM pg_database WHERE datname = '$POSTGRES_DB'" | grep -qx 1; then
    createdb "$POSTGRES_DB"
fi

for file in 01_schema.sql 02_functions.sql 03_seed.sql 05_monitor.sql; do
    psql -X -v ON_ERROR_STOP=1 -d "$POSTGRES_DB" -f "/etc/patroni/init/$file"
done
