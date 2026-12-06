\set ON_ERROR_STOP on

BEGIN;

-- Datos de demostración, no corresponden a una tienda real. Precios en COP.
DO $$
DECLARE
    v_producto RECORD;
    v_id INTEGER;
BEGIN
    FOR v_producto IN
        SELECT * FROM (VALUES
            ('CUA-001', 'Cuaderno cuadriculado', 6500.00, 10, 0),
            ('LAP-001', 'Lapicero negro', 2000.00, 20, 0),
            ('BOR-001', 'Borrador', 1500.00, 15, 0),
            ('CUA-002', 'Cuaderno rayado', 6500.00, 18, 3),
            ('LAP-002', 'Lapicero azul', 2000.00, 30, 7),
            ('LAP-003', 'Lapicero rojo', 2000.00, 15, 2),
            ('LAPIZ-001', 'Lápiz HB', 1800.00, 40, 12),
            ('COL-001', 'Caja de 12 colores', 14500.00, 12, 4),
            ('MAR-001', 'Marcador negro', 4500.00, 16, 5),
            ('RES-001', 'Resma de papel carta', 23000.00, 10, 2),
            ('CAR-001', 'Carpeta oficio', 2500.00, 25, 6),
            ('PEG-001', 'Pegante en barra', 3800.00, 20, 3),
            ('TIJ-001', 'Tijeras escolares', 7000.00, 10, 1),
            ('REG-001', 'Regla de 30 cm', 3000.00, 12, 0),
            ('SAC-001', 'Sacapuntas', 1200.00, 8, 8)
        ) AS datos(codigo, nombre, precio, entrada, venta)
    LOOP
        INSERT INTO public.producto (codigo, nombre, precio)
        VALUES (v_producto.codigo, v_producto.nombre, v_producto.precio)
        ON CONFLICT (codigo) DO NOTHING
        RETURNING id_producto INTO v_id;

        -- Si el código ya existe, se conservan sus datos y movimientos.
        IF FOUND THEN
            PERFORM public.registrar_movimiento(
                v_id, 'ENTRADA', v_producto.entrada, 'Inventario inicial de demostración'
            );
            IF v_producto.venta > 0 THEN
                PERFORM public.registrar_movimiento(
                    v_id, 'VENTA', v_producto.venta, 'Venta de demostración'
                );
            END IF;
        END IF;
    END LOOP;
END;
$$;

COMMIT;
