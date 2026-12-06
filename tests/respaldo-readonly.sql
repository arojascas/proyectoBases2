\set ON_ERROR_STOP on

DO $$
BEGIN
    IF NOT pg_is_in_recovery() THEN
        RAISE EXCEPTION 'El segundo nodo no está funcionando como respaldo';
    END IF;

    IF current_user <> 'inventario_app' THEN
        RAISE EXCEPTION 'La prueba debe usar inventario_app';
    END IF;

    BEGIN
        INSERT INTO public.producto (codigo, nombre, precio)
        VALUES ('TEST-READONLY', 'No debe guardarse', 1000);
        RAISE EXCEPTION 'El respaldo aceptó una escritura' USING ERRCODE = 'ZX001';
    EXCEPTION WHEN read_only_sql_transaction THEN
        NULL;
    END;

    RAISE NOTICE 'PASS: el respaldo permite consultas y rechaza escrituras';
END;
$$;
