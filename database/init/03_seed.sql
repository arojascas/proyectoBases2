\set ON_ERROR_STOP on

BEGIN;

-- Datos de demostración, no corresponden a una tienda real. Precios en COP.
INSERT INTO public.producto (codigo, nombre, precio) VALUES
    ('CUA-001', 'Cuaderno cuadriculado', 6500.00),
    ('LAP-001', 'Lapicero negro', 2000.00),
    ('BOR-001', 'Borrador', 1500.00);

SELECT public.registrar_movimiento(id_producto, 'ENTRADA', 10, 'Inventario inicial de demostración')
FROM public.producto WHERE codigo = 'CUA-001';

SELECT public.registrar_movimiento(id_producto, 'ENTRADA', 20, 'Inventario inicial de demostración')
FROM public.producto WHERE codigo = 'LAP-001';

SELECT public.registrar_movimiento(id_producto, 'ENTRADA', 15, 'Inventario inicial de demostración')
FROM public.producto WHERE codigo = 'BOR-001';

COMMIT;
