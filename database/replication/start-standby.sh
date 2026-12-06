#!/usr/bin/env bash
set -euo pipefail

if [[ $(id -u) == 0 ]]; then
    mkdir -p "$PGDATA"
    chown postgres:postgres "$PGDATA"
    chmod 700 "$PGDATA"
    exec gosu postgres bash "$0"
fi

umask 077
export PGPASSFILE=/var/lib/postgresql/.pgpass
password_escaped=${REPLICATION_PASSWORD//\\/\\\\}
password_escaped=${password_escaped//:/\\:}
printf 'postgres-principal:5432:replication:replicador:%s\n' "$password_escaped" > "$PGPASSFILE"
chmod 600 "$PGPASSFILE"
unset password_escaped

if [[ -s "$PGDATA/PG_VERSION" ]]; then
    if [[ ! -f "$PGDATA/standby.signal" ]]; then
        printf 'El volumen existente no es un respaldo. Se requiere revisión manual; no se sobrescribirá.\n' >&2
        exit 1
    fi
elif [[ -n $(find "$PGDATA" -mindepth 1 -maxdepth 1 -print -quit) ]]; then
    printf 'El volumen del respaldo no está vacío ni inicializado. Revísalo antes de continuar.\n' >&2
    exit 1
else
    pg_basebackup \
        --dbname="host=postgres-principal port=5432 user=replicador application_name=postgres-respaldo passfile=$PGPASSFILE connect_timeout=5" \
        --pgdata="$PGDATA" \
        --format=plain \
        --wal-method=stream \
        --write-recovery-conf \
        --slot=inventario_respaldo \
        --checkpoint=fast \
        --no-password
fi

exec postgres -D "$PGDATA" \
    -c hba_file=/etc/postgresql/pg_hba.conf \
    -c hot_standby=on
