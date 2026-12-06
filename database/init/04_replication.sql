\set ON_ERROR_STOP on
\getenv replication_password REPLICATION_PASSWORD

BEGIN;

DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'replicador') THEN
        CREATE ROLE replicador LOGIN REPLICATION;
    END IF;
END;
$$;

ALTER ROLE replicador LOGIN REPLICATION PASSWORD :'replication_password';
\unset replication_password

COMMIT;

SELECT pg_create_physical_replication_slot('inventario_respaldo')
WHERE NOT EXISTS (
    SELECT 1 FROM pg_replication_slots WHERE slot_name = 'inventario_respaldo'
);
