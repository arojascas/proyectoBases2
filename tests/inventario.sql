\set ON_ERROR_STOP on

BEGIN;

DO $$
DECLARE
    v_id INTEGER;
    v_faltante INTEGER;
    v_movimiento INTEGER;
    v_cantidad INTEGER;
    v_cantidad_invalida INTEGER;
    v_tipo TEXT;
    v_precio NUMERIC;
    v_existencias INTEGER;
BEGIN
    IF current_user <> 'inventario_app' THEN
        RAISE EXCEPTION 'Estas pruebas deben ejecutarse como inventario_app';
    END IF;

    INSERT INTO public.producto (codigo, nombre, precio)
    VALUES ('TEST-' || pg_backend_pid(), 'Producto de prueba', 1000)
    RETURNING id_producto INTO v_id;

    SELECT existencias INTO v_existencias FROM public.producto WHERE id_producto = v_id;
    IF v_existencias <> 0 THEN
        RAISE EXCEPTION 'Un producto nuevo debe iniciar sin existencias';
    END IF;

    v_movimiento := public.registrar_movimiento(v_id, 'ENTRADA', 10);
    IF NOT EXISTS (SELECT 1 FROM public.movimiento WHERE id_movimiento = v_movimiento) THEN
        RAISE EXCEPTION 'La entrada no quedó en el historial';
    END IF;
    PERFORM public.registrar_movimiento(v_id, 'VENTA', 3);

    SELECT existencias INTO v_existencias FROM public.producto WHERE id_producto = v_id;
    IF v_existencias <> 7 THEN
        RAISE EXCEPTION 'Se esperaban 7 unidades y hay %', v_existencias;
    END IF;

    BEGIN
        PERFORM public.registrar_movimiento(v_id, 'VENTA', 8);
        RAISE EXCEPTION 'La venta sin existencias fue aceptada' USING ERRCODE = 'ZX001';
    EXCEPTION WHEN SQLSTATE 'P0001' THEN
        NULL;
    END;

    SELECT existencias INTO v_existencias FROM public.producto WHERE id_producto = v_id;
    SELECT count(*) INTO v_cantidad FROM public.movimiento WHERE id_producto = v_id;
    IF v_existencias <> 7 OR v_cantidad <> 2 THEN
        RAISE EXCEPTION 'La venta rechazada modificó las existencias o el historial';
    END IF;

    FOREACH v_cantidad_invalida IN ARRAY ARRAY[0, -1, NULL]::INTEGER[] LOOP
        BEGIN
            PERFORM public.registrar_movimiento(v_id, 'ENTRADA', v_cantidad_invalida);
            RAISE EXCEPTION 'Se aceptó una cantidad inválida' USING ERRCODE = 'ZX001';
        EXCEPTION WHEN SQLSTATE '22023' THEN
            NULL;
        END;
    END LOOP;

    FOREACH v_tipo IN ARRAY ARRAY['OTRO', NULL]::TEXT[] LOOP
        BEGIN
            PERFORM public.registrar_movimiento(v_id, v_tipo, 1);
            RAISE EXCEPTION 'Se aceptó un tipo inválido' USING ERRCODE = 'ZX001';
        EXCEPTION WHEN SQLSTATE '22023' THEN
            NULL;
        END;
    END LOOP;

    SELECT id_producto INTO v_faltante
    FROM public.producto WHERE id_producto = -1;
    IF FOUND THEN
        RAISE EXCEPTION 'La prueba requiere que no exista el producto -1';
    END IF;
    BEGIN
        PERFORM public.registrar_movimiento(-1, 'ENTRADA', 1);
        RAISE EXCEPTION 'Se aceptó un producto inexistente' USING ERRCODE = 'ZX001';
    EXCEPTION WHEN SQLSTATE 'P0002' THEN
        NULL;
    END;

    BEGIN
        PERFORM public.registrar_movimiento(NULL, 'ENTRADA', 1);
        RAISE EXCEPTION 'Se aceptó un producto nulo' USING ERRCODE = 'ZX001';
    EXCEPTION WHEN SQLSTATE '22023' THEN
        NULL;
    END;

    -- Un error posterior a la función debe revertir también el movimiento.
    BEGIN
        PERFORM public.registrar_movimiento(v_id, 'ENTRADA', 100);
        RAISE EXCEPTION 'Revertir subtransacción de prueba' USING ERRCODE = 'ZX002';
    EXCEPTION WHEN SQLSTATE 'ZX002' THEN
        NULL;
    END;

    SELECT existencias INTO v_existencias FROM public.producto WHERE id_producto = v_id;
    SELECT count(*) INTO v_cantidad FROM public.movimiento WHERE id_producto = v_id;
    IF v_existencias <> 7 OR v_cantidad <> 2 THEN
        RAISE EXCEPTION 'La transacción fallida dejó cambios parciales';
    END IF;

    BEGIN
        UPDATE public.producto SET existencias = 999 WHERE id_producto = v_id;
        RAISE EXCEPTION 'Se permitió editar existencias directamente' USING ERRCODE = 'ZX001';
    EXCEPTION WHEN insufficient_privilege THEN
        NULL;
    END;

    BEGIN
        INSERT INTO public.movimiento (id_producto, tipo, cantidad) VALUES (v_id, 'ENTRADA', 1);
        RAISE EXCEPTION 'Se permitió falsificar el historial' USING ERRCODE = 'ZX001';
    EXCEPTION WHEN insufficient_privilege THEN
        NULL;
    END;

    FOREACH v_precio IN ARRAY ARRAY[0, -1, 'NaN'::NUMERIC] LOOP
        BEGIN
            UPDATE public.producto SET precio = v_precio WHERE id_producto = v_id;
            RAISE EXCEPTION 'Se aceptó un precio inválido' USING ERRCODE = 'ZX001';
        EXCEPTION WHEN check_violation THEN
            NULL;
        END;
    END LOOP;

    PERFORM public.registrar_movimiento(v_id, 'VENTA', 7);
    SELECT existencias INTO v_existencias FROM public.producto WHERE id_producto = v_id;
    IF v_existencias <> 0 THEN
        RAISE EXCEPTION 'La venta de todas las unidades no dejó el saldo en cero';
    END IF;

    RAISE NOTICE 'PASS: productos, entradas, ventas, validaciones, permisos y rollback';
END;
$$;

ROLLBACK;
