\set ON_ERROR_STOP on
\getenv app_password INVENTARIO_PASSWORD

BEGIN;

CREATE ROLE inventario_app LOGIN PASSWORD :'app_password';
\unset app_password

REVOKE ALL ON DATABASE :"DBNAME" FROM PUBLIC;
REVOKE CREATE ON SCHEMA public FROM PUBLIC;
GRANT CONNECT ON DATABASE :"DBNAME" TO inventario_app;
GRANT USAGE ON SCHEMA public TO inventario_app;

CREATE TABLE public.producto (
    id_producto SERIAL PRIMARY KEY,
    codigo VARCHAR(20) NOT NULL UNIQUE CHECK (btrim(codigo) <> ''),
    nombre VARCHAR(100) NOT NULL CHECK (btrim(nombre) <> ''),
    precio NUMERIC(12, 2) NOT NULL CHECK (precio > 0 AND precio < 'Infinity'::NUMERIC),
    existencias INTEGER NOT NULL DEFAULT 0 CHECK (existencias >= 0)
);

CREATE TABLE public.movimiento (
    id_movimiento SERIAL PRIMARY KEY,
    id_producto INTEGER NOT NULL REFERENCES public.producto(id_producto),
    tipo VARCHAR(10) NOT NULL CHECK (tipo IN ('ENTRADA', 'VENTA')),
    cantidad INTEGER NOT NULL CHECK (cantidad > 0),
    fecha TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    observacion TEXT
);

CREATE INDEX movimiento_producto_fecha_idx
    ON public.movimiento (id_producto, fecha);

GRANT SELECT ON public.producto, public.movimiento TO inventario_app;
GRANT INSERT (codigo, nombre, precio) ON public.producto TO inventario_app;
GRANT UPDATE (nombre, precio) ON public.producto TO inventario_app;
GRANT USAGE ON SEQUENCE public.producto_id_producto_seq TO inventario_app;

COMMIT;
