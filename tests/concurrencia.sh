#!/usr/bin/env bash
set -euo pipefail

export PGCONNECT_TIMEOUT=5
export PGOPTIONS='-c statement_timeout=15000 -c lock_timeout=10000'

app_psql() {
    PGPASSWORD="$INVENTARIO_PASSWORD" psql -X -qAt -h haproxy -p 5433 \
        -U inventario_app -d "$POSTGRES_DB" -v ON_ERROR_STOP=1 "$@"
}

admin_psql() {
    PGPASSWORD="$POSTGRES_PASSWORD" psql -X -q -h haproxy -p 5433 \
        -U "$POSTGRES_USER" -d "$POSTGRES_DB" -v ON_ERROR_STOP=1 "$@"
}

tmpdir=$(mktemp -d)
id_producto=''
pid_primera=''

cleanup() {
    local status=$?
    trap - EXIT
    if [[ -n "$pid_primera" ]]; then
        wait "$pid_primera" || true
    fi
    if [[ -n "$id_producto" ]]; then
        if ! admin_psql -v id="$id_producto" <<'SQL'
BEGIN;
DELETE FROM public.movimiento WHERE id_producto = :id;
DELETE FROM public.producto WHERE id_producto = :id;
COMMIT;
SQL
        then
            printf 'No se pudo limpiar el producto de prueba %s\n' "$id_producto" >&2
            status=1
        fi
    fi
    rm -f -- "$tmpdir/primera.fifo" "$tmpdir/primera.err" "$tmpdir/segunda.log"
    rmdir -- "$tmpdir"
    exit "$status"
}
trap cleanup EXIT

id_producto=$(app_psql <<'SQL'
INSERT INTO public.producto (codigo, nombre, precio)
VALUES ('TEST-C-' || pg_backend_pid(), 'Producto de prueba concurrente', 1000)
RETURNING id_producto;
SQL
)
app_psql -c "SELECT public.registrar_movimiento($id_producto, 'ENTRADA', 5);" >/dev/null

mkfifo "$tmpdir/primera.fifo"
app_psql >"$tmpdir/primera.fifo" 2>"$tmpdir/primera.err" <<SQL &
BEGIN;
SELECT public.registrar_movimiento($id_producto, 'VENTA', 4);
\echo BLOQUEO_ADQUIRIDO
SELECT pg_sleep(2);
COMMIT;
SQL
pid_primera=$!

# La segunda sesión empieza cuando la primera ya tiene el bloqueo de la fila.
exec 3<"$tmpdir/primera.fifo"
ready=false
while IFS= read -r -t 15 line <&3; do
    if [[ "$line" == BLOQUEO_ADQUIRIDO ]]; then
        ready=true
        break
    fi
done
if [[ "$ready" != true ]]; then
    cat "$tmpdir/primera.err" >&2
    printf 'La primera sesión no confirmó el bloqueo\n' >&2
    exit 1
fi

if app_psql -c "SELECT public.registrar_movimiento($id_producto, 'VENTA', 4);" \
    >"$tmpdir/segunda.log" 2>&1; then
    printf 'Se aceptaron dos ventas de 4 unidades con solo 5 disponibles\n' >&2
    exit 1
fi
if ! grep -q 'Existencias insuficientes' "$tmpdir/segunda.log"; then
    cat "$tmpdir/segunda.log" >&2
    exit 1
fi

cat <&3 >/dev/null
exec 3<&-
wait "$pid_primera"
pid_primera=''

resultado=$(app_psql -F '|' -c "
    SELECT p.existencias, count(m.id_movimiento)
    FROM public.producto p
    LEFT JOIN public.movimiento m USING (id_producto)
    WHERE p.id_producto = $id_producto
    GROUP BY p.existencias;
")
if [[ "$resultado" != '1|2' ]]; then
    printf 'Resultado inesperado: %s (se esperaba 1 unidad y 2 movimientos)\n' "$resultado" >&2
    exit 1
fi

printf 'PASS: ventas concurrentes, una aceptada y otra rechazada; saldo final 1\n'
