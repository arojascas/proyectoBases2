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
        leader_service=postgres-nodo1
        old_leader_node=nodo1
        new_leader_node=nodo2
        ;;
    "t|f")
        leader_service=postgres-nodo2
        old_leader_node=nodo2
        new_leader_node=nodo1
        ;;
    *)
        printf 'No hay exactamente un principal y un respaldo (nodo1=%s, nodo2=%s)\n' "$r1" "$r2" >&2
        exit 1
        ;;
esac

esperar_rol() {
    local funcion=$1
    local esperado=$2
    local intento estado
    for ((intento = 0; intento < 180; intento++)); do
        estado=$("$funcion" -qAt -c 'SELECT pg_is_in_recovery();' </dev/null 2>/dev/null || true)
        if [[ "$estado" == "$esperado" ]]; then
            return 0
        fi
        sleep 1
    done
    printf 'El nodo no alcanzó el rol esperado %s\n' "$esperado" >&2
    return 1
}

id_producto=''
cleanup() {
    local status=$?
    trap - EXIT
    if [[ -n "$id_producto" ]]; then
        local limpio=false
        local intento
        for ((intento = 0; intento < 30; intento++)); do
            if principal --admin -q -v id="$id_producto" <<'SQL'
BEGIN;
DELETE FROM public.movimiento WHERE id_producto = :id;
DELETE FROM public.producto WHERE id_producto = :id;
COMMIT;
SQL
            then
                limpio=true
                break
            fi
            sleep 1
        done
        if [[ "$limpio" != true ]]; then
            printf 'No se pudo limpiar el producto de prueba %s\n' "$id_producto" >&2
            status=1
        fi
    fi
    exit "$status"
}
trap cleanup EXIT

id_producto=$(principal -qAt <<'SQL'
INSERT INTO public.producto (codigo, nombre, precio)
VALUES ('TEST-F-' || pg_backend_pid(), 'Prueba de conmutación', 1000)
RETURNING id_producto;
SQL
)
principal -qAt -c "SELECT registrar_movimiento($id_producto, 'ENTRADA', 5);" </dev/null >/dev/null
printf 'PASS: producto de prueba creado en el principal %s\n' "$leader_service"

docker compose stop "$leader_service" </dev/null
esperar_rol "$new_leader_node" f
printf 'PASS: el respaldo se promovió tras detener %s\n' "$leader_service"

listo=false
for ((intento = 0; intento < 90; intento++)); do
    if [[ $(principal -qAt -c 'SELECT pg_is_in_recovery();' </dev/null 2>/dev/null || true) == f ]]; then
        listo=true
        break
    fi
    sleep 1
done
if [[ "$listo" != true ]]; then
    printf 'HAProxy no dirigió las conexiones al nuevo principal\n' >&2
    exit 1
fi

venta=false
for ((intento = 0; intento < 30; intento++)); do
    if principal -qAt -c "SELECT registrar_movimiento($id_producto, 'VENTA', 2);" </dev/null >/dev/null 2>&1; then
        venta=true
        break
    fi
    sleep 1
done
if [[ "$venta" != true ]]; then
    printf 'El nuevo principal no aceptó la venta tras la promoción\n' >&2
    exit 1
fi
resultado=$(principal -qAt -c "SELECT existencias FROM public.producto WHERE id_producto = $id_producto;" </dev/null)
if [[ "$resultado" != 3 ]]; then
    printf 'El nuevo principal no refleja la venta: %s\n' "$resultado" >&2
    exit 1
fi
printf 'PASS: el nuevo principal aceptó una venta; saldo 3\n'

docker compose start "$leader_service" </dev/null
docker compose up -d --wait --wait-timeout 180 "$leader_service" </dev/null
esperar_rol "$old_leader_node" t
printf 'PASS: el antiguo principal volvió como respaldo\n'

for nodo in nodo1 nodo2; do
    if [[ $("$nodo" -qAt -c "SELECT existencias FROM public.producto WHERE id_producto = $id_producto;" </dev/null) != 3 ]]; then
        printf 'El %s no tiene el saldo esperado\n' "$nodo" >&2
        exit 1
    fi
done
printf 'PASS: ambos nodos tienen el saldo 3 y el historial replicado\n'
