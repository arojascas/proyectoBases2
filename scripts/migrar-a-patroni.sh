#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."

old_primary=proyecto-bases2-postgres-principal-1
old_replica=proyecto-bases2-postgres-respaldo-1

if ! docker inspect "$old_primary" >/dev/null 2>&1; then
    printf 'No se encontró el contenedor antiguo %s.\n' "$old_primary" >&2
    printf 'La migración ya se ejecutó o el proyecto usa otro nombre. No se modificó nada.\n' >&2
    exit 1
fi
if [[ $(docker inspect -f '{{.State.Running}}' "$old_primary") != true ]]; then
    printf 'El contenedor antiguo %s no está en ejecución.\n' "$old_primary" >&2
    exit 1
fi
if ! docker inspect "$old_replica" >/dev/null 2>&1; then
    printf 'No se encontró el respaldo antiguo %s.\n' "$old_replica" >&2
    exit 1
fi

mkdir -p .migracion
chmod 700 .migracion
umask 077
stamp=$(date +%Y%m%d-%H%M%S)
dump=".migracion/datos-$stamp.sql"
antes=".migracion/antes-$stamp.txt"
despues=".migracion/despues-$stamp.txt"

printf 'Copiando los datos del principal antiguo...\n'
docker exec -i "$old_primary" sh -c 'exec pg_dump -U "$POSTGRES_USER" -d "$POSTGRES_DB" --data-only --table=public.producto --table=public.movimiento --column-inserts --no-owner --no-privileges' > "$dump"
if [[ ! -s "$dump" ]] || ! grep -q 'INSERT INTO public.producto' "$dump"; then
    printf 'La copia no contiene productos. No se detendrá el sistema.\n' >&2
    exit 1
fi

snapshot_sql="SELECT count(*) FROM public.producto; SELECT count(*) FROM public.movimiento; SELECT md5(string_agg(row_to_json(p)::text, '|' ORDER BY p.id_producto)) FROM public.producto p; SELECT md5(string_agg(row_to_json(m)::text, '|' ORDER BY m.id_movimiento)) FROM public.movimiento m;"
docker exec -i "$old_primary" sh -c 'exec psql -X -qAt -U "$POSTGRES_USER" -d "$POSTGRES_DB"' <<SQL > "$antes"
$snapshot_sql
SQL

printf 'Deteniendo los contenedores antiguos; los volúmenes se conservan...\n'
docker stop "$old_replica" "$old_primary" >/dev/null

printf 'Iniciando el clúster administrado por Patroni...\n'
bash scripts/start.sh

printf 'Restaurando los datos...\n'
bash scripts/psql.sh --admin -q <<'SQL'
TRUNCATE public.movimiento, public.producto RESTART IDENTITY CASCADE;
SQL
cat "$dump" | docker compose exec -T cliente sh -c '
    export PGPASSWORD="$POSTGRES_PASSWORD"
    exec psql -X -q -h haproxy -p 5433 -U "$POSTGRES_USER" -d "$POSTGRES_DB" -v ON_ERROR_STOP=1
'

bash scripts/psql.sh --admin -qAt <<SQL > "$despues"
$snapshot_sql
SQL

if ! diff -u "$antes" "$despues"; then
    printf 'Los datos restaurados no coinciden con la copia anterior.\n' >&2
    printf 'Los volúmenes antiguos se conservan. Revisa el estado antes de continuar.\n' >&2
    exit 1
fi

esperado=$(cat "$antes")
printf 'Esperando la replicación de los datos restaurados...\n'
for ((intento = 0; intento < 120; intento++)); do
    n1=$(bash scripts/psql.sh --nodo1 --admin -qAt -c "$snapshot_sql" </dev/null 2>/dev/null || true)
    n2=$(bash scripts/psql.sh --nodo2 --admin -qAt -c "$snapshot_sql" </dev/null 2>/dev/null || true)
    if [[ "$n1" == "$esperado" && "$n2" == "$esperado" ]]; then
        printf 'PASS: migración completada; los datos coinciden en ambos nodos.\n'
        printf 'Volúmenes antiguos conservados: proyecto-bases2_postgres_principal_data y proyecto-bases2_postgres_respaldo_data.\n'
        printf 'Contenedores antiguos detenidos: %s y %s.\n' "$old_primary" "$old_replica"
        exit 0
    fi
    sleep 1
done
printf 'El respaldo no alcanzó los datos restaurados en el plazo esperado.\n' >&2
exit 1
