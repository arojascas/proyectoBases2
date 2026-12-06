\set ON_ERROR_STOP on
\getenv monitor_password MONITOR_PASSWORD

DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'monitor') THEN
        CREATE ROLE monitor LOGIN;
    END IF;
END;
$$;

ALTER ROLE monitor LOGIN PASSWORD :'monitor_password';
\unset monitor_password

GRANT CONNECT ON DATABASE :"DBNAME" TO monitor;
GRANT SELECT ON public.producto, public.movimiento TO monitor;
GRANT pg_monitor TO monitor;
