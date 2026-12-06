\set ON_ERROR_STOP on

BEGIN;

CREATE FUNCTION public.registrar_movimiento(
    p_id_producto INTEGER,
    p_tipo TEXT,
    p_cantidad INTEGER,
    p_observacion TEXT DEFAULT NULL
)
RETURNS INTEGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $$
DECLARE
    v_existencias INTEGER;
    v_id_movimiento INTEGER;
BEGIN
    IF p_id_producto IS NULL OR p_cantidad IS NULL OR p_cantidad <= 0 THEN
        RAISE EXCEPTION 'El producto y una cantidad positiva son obligatorios'
            USING ERRCODE = '22023';
    END IF;

    IF p_tipo IS NULL OR p_tipo NOT IN ('ENTRADA', 'VENTA') THEN
        RAISE EXCEPTION 'El tipo debe ser ENTRADA o VENTA'
            USING ERRCODE = '22023';
    END IF;

    -- El bloqueo serializa los movimientos sobre un mismo producto.
    SELECT existencias INTO v_existencias
    FROM public.producto
    WHERE id_producto = p_id_producto
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'El producto % no existe', p_id_producto
            USING ERRCODE = 'P0002';
    END IF;

    IF p_tipo = 'VENTA' AND p_cantidad > v_existencias THEN
        RAISE EXCEPTION 'Existencias insuficientes: disponibles %, solicitadas %',
            v_existencias, p_cantidad
            USING ERRCODE = 'P0001';
    END IF;

    UPDATE public.producto
    SET existencias = CASE p_tipo
        WHEN 'ENTRADA' THEN existencias + p_cantidad
        ELSE existencias - p_cantidad
    END
    WHERE id_producto = p_id_producto;

    INSERT INTO public.movimiento (id_producto, tipo, cantidad, observacion)
    VALUES (p_id_producto, p_tipo, p_cantidad, p_observacion)
    RETURNING id_movimiento INTO v_id_movimiento;

    RETURN v_id_movimiento;
END;
$$;

REVOKE ALL ON FUNCTION public.registrar_movimiento(INTEGER, TEXT, INTEGER, TEXT)
    FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.registrar_movimiento(INTEGER, TEXT, INTEGER, TEXT)
    TO inventario_app;

COMMIT;
