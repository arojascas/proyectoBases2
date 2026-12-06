#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."

nodo1() { bash scripts/psql.sh --nodo1 --admin "$@"; }
nodo2() { bash scripts/psql.sh --nodo2 --admin "$@"; }
principal() { bash scripts/psql.sh --admin "$@"; }

r1=$(nodo1 -qAt -c 'SELECT pg_is_in_recovery();' </dev/null)
r2=$(nodo2 -qAt -c 'SELECT pg_is_in_recovery();' </dev/null)
case "$r1|$r2" in
    "f|t")
        replica_service=postgres-nodo2
        replica() { nodo2 "$@"; }
        replica_app() { bash scripts/psql.sh --nodo2 "$@"; }
        ;;
    "t|f")
        replica_service=postgres-nodo1
        replica() { nodo1 "$@"; }
        replica_app() { bash scripts/psql.sh --nodo1 "$@"; }
        ;;
    *)
        printf 'No hay exactamente un principal y un respaldo (nodo1=%s, nodo2=%s)\n' "$r1" "$r2" >&2
        exit 1
        ;;
esac

esperar_replay() {
    local lsn=$1
    local intento estado
    for ((intento = 0; intento < 120; intento++)); do
        estado=$(replica -qAt -c "SELECT pg_last_wal_replay_lsn() >= '$lsn'::pg_lsn;" </dev/null 2>/dev/null || true)
        if [[ "$estado" == t ]]; then
            return 0
        fi
        sleep 0.5
    done
    printf 'El respaldo no alcanzó la posición WAL %s dentro del plazo\n' "$lsn" >&2
    return 1
}

id_producto=''
respaldo_detenido=false
cleanup() {
    local status=$?
    trap - EXIT
    if [[ "$respaldo_detenido" == true ]]; then
        docker compose start "$replica_service" </dev/null || status=1
    fi
    if [[ -n "$id_producto" ]]; then
        if principal --admin -q -v id="$id_producto" <<'SQL'
BEGIN;
DELETE FROM public.movimiento WHERE id_producto = :id;
DELETE FROM public.producto WHERE id_producto = :id;
COMMIT;
SQL
        then
            esperar_replay "$(principal -qAt -c 'SELECT pg_current_wal_lsn();' </dev/null)" || status=1
        else
            printf 'No se pudo limpiar el producto de prueba %s\n' "$id_producto" >&2
            status=1
        fi
    fi
    exit "$status"
}
trap cleanup EXIT

if [[ $(principal -qAt -c 'SELECT pg_is_in_recovery();' </dev/null) != f ]]; then
    printf 'HAProxy no está enviando las conexiones al principal\n' >&2
    exit 1
fi
replica_app < tests/respaldo-readonly.sql

streaming=$(principal -qAt -c "SELECT count(*) FROM pg_stat_replication WHERE state = 'streaming' AND sync_state = 'async';" </dev/null)
if [[ "$streaming" != 1 ]]; then
    printf 'No se encontró la conexión de replicación asíncrona\n' >&2
    exit 1
fi

snapshot_sql="SELECT md5(string_agg(row_to_json(p)::text, '|' ORDER BY p.id_producto)) FROM public.producto p; SELECT md5(string_agg(row_to_json(m)::text, '|' ORDER BY m.id_movimiento)) FROM public.movimiento m;"
antes=$(principal -qAt -c "$snapshot_sql" </dev/null)
principal --admin -q < database/init/03_seed.sql
principal --admin -q < database/init/03_seed.sql
despues=$(principal -qAt -c "$snapshot_sql" </dev/null)
if [[ "$antes" != "$despues" ]]; then
    printf 'Reaplicar los seeds modificó productos o movimientos existentes\n' >&2
    exit 1
fi
printf 'PASS: los seeds no duplican movimientos ni cambian productos existentes\n'

id_producto=$(principal -qAt <<'SQL'
INSERT INTO public.producto (codigo, nombre, precio)
VALUES ('TEST-R-' || pg_backend_pid(), 'Prueba de replicación', 1000)
RETURNING id_producto;
SQL
)
principal -qAt -c "SELECT registrar_movimiento($id_producto, 'ENTRADA', 10); SELECT registrar_movimiento($id_producto, 'VENTA', 3);" </dev/null >/dev/null
esperar_replay "$(principal -qAt -c 'SELECT pg_current_wal_lsn();' </dev/null)"

consulta="SELECT p.existencias, count(m.id_movimiento) FROM public.producto p JOIN public.movimiento m USING (id_producto) WHERE p.id_producto = $id_producto GROUP BY p.existencias;"
if [[ $(replica -qAt -F '|' -c "$consulta" </dev/null) != '7|2' ]]; then
    printf 'El producto o sus movimientos no coinciden en el respaldo\n' >&2
    exit 1
fi
printf 'PASS: producto, entrada y venta replicados; saldo 7 e historial de 2 movimientos\n'

respaldo_detenido=true
docker compose stop "$replica_service" </dev/null
principal -qAt -c "SELECT registrar_movimiento($id_producto, 'VENTA', 2);" </dev/null >/dev/null
lsn=$(principal -qAt -c 'SELECT pg_current_wal_lsn();' </dev/null)
if [[ $(principal -qAt -F '|' -c "$consulta" </dev/null) != '5|3' ]]; then
    printf 'El principal no pudo operar con el respaldo apagado\n' >&2
    exit 1
fi
printf 'PASS: el principal sigue aceptando operaciones con el respaldo apagado\n'

docker compose start "$replica_service" </dev/null
docker compose up -d --wait --wait-timeout 120 "$replica_service" </dev/null
respaldo_detenido=false
esperar_replay "$lsn"
if [[ $(replica -qAt -F '|' -c "$consulta" </dev/null) != '5|3' ]]; then
    printf 'El respaldo no recuperó los cambios pendientes\n' >&2
    exit 1
fi
printf 'PASS: el respaldo se reinicia y recupera la venta pendiente; saldo 5\n'

esperar_replay "$(principal -qAt -c 'SELECT pg_current_wal_lsn();' </dev/null)"
if [[ $(principal -qAt -c "$snapshot_sql" </dev/null) != "$(replica -qAt -c "$snapshot_sql" </dev/null)" ]]; then
    printf 'Las filas de productos o movimientos difieren entre los nodos\n' >&2
    exit 1
fi
printf 'PASS: productos e historial completos coinciden en ambos nodos\n'
