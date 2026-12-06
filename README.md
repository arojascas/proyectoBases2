# Proyecto Bases de Datos II

Sistema de inventario para una tienda pequeña. El objetivo final es tener dos nodos PostgreSQL en Docker, con replicación, conmutación automática ante fallos y monitoreo con Prometheus y Grafana.

## Objetivo

Implementar la opción B del proyecto final: demostrar que el sistema puede continuar operando cuando se apaga uno de los servidores de base de datos.

## Estado actual: inventario y replicación

Implementados: dos nodos PostgreSQL 17 con volúmenes independientes, replicación física asíncrona, una función transaccional para entradas y ventas, 15 productos de demostración y pruebas de inventario, concurrencia y replicación.

El respaldo permite lecturas y recibe las escrituras del principal. Si se desconecta temporalmente, el principal puede seguir operando y el respaldo puede recuperar los cambios al reconectarse, siempre que el WAL necesario siga disponible.

**Pendientes:** conmutación automática, reconexión al nuevo principal y monitoreo. Si se apaga el principal, esta etapa todavía no cambia de nodo automáticamente.

## Funcionalidades

- Registrar y consultar productos, precios y existencias.
- Registrar entradas de mercancía y ventas sin permitir existencias negativas.
- Consultar el historial de movimientos.
- Actualizar las existencias y registrar cada movimiento dentro de una misma transacción.

## Ejecutar desde WSL

Requisitos: Docker Engine y Docker Compose disponibles en WSL. No hace falta instalar otro PostgreSQL ni modificar el que ya tengas.

Desde la carpeta del repositorio:

```bash
test -f .env || cp .env.example .env
nano .env
```

Completa `POSTGRES_PASSWORD`, `INVENTARIO_PASSWORD` y `REPLICATION_PASSWORD` con contraseñas diferentes. `.env` es local y está excluido de Git. Si vienes del primer paso, conserva sus valores y añade `REPLICATION_PASSWORD` y `POSTGRES_REPLICA_PORT=5434`.

```bash
bash scripts/start.sh
bash scripts/estado-replicacion.sh
bash scripts/psql.sh -c 'SELECT codigo, nombre, precio, existencias FROM producto ORDER BY id_producto;'
bash scripts/psql.sh --respaldo -c 'SELECT codigo, existencias FROM producto ORDER BY id_producto;'
bash tests/run.sh
```

Los puertos locales son `5433` para el principal y `5434` para el respaldo. Las consultas usan `inventario_app`; `--admin` se reserva para configuración, diagnóstico y limpieza de pruebas. La suite apaga y enciende el respaldo para comprobar su recuperación; ejecútala sin otras pruebas simultáneas.

Los seeds añaden únicamente códigos que no existen: no cambian productos existentes ni repiten sus movimientos. Incluyen entradas, ventas y un producto agotado. El arranque aplica esta ampliación también al volumen del primer paso, sin borrarlo.

Para detener los servicios sin borrar los datos:

```bash
docker compose down
```

**No uses `docker compose down -v`: elimina los volúmenes y los datos.** La inicialización completa solo se ejecuta con un volumen vacío; `scripts/start.sh` reaplica únicamente los seeds y la configuración de replicación. Editar las contraseñas del administrador o de `inventario_app` en `.env` no las cambia dentro de la base existente.

Documentación: [inventario y permisos](docs/primer-paso.md) y [replicación y pruebas](docs/segundo-paso.md).

## Arquitectura prevista

- **PostgreSQL principal:** recibe las consultas y escrituras del inventario.
- **PostgreSQL de respaldo:** mantiene una copia mediante replicación física.
- **Monitor de conmutación:** detecta fallos, verifica que el antiguo principal esté detenido antes de promover el respaldo y permite reconectar al nuevo principal.
- **Exportadores de PostgreSQL:** exponen las métricas de los nodos.
- **Prometheus:** recopila y almacena las métricas.
- **Grafana:** muestra disponibilidad, roles, conexiones, transacciones y estado de replicación.

Se utilizarán dos contenedores de base de datos y contenedores adicionales de monitoreo. El mecanismo de conmutación y la reconexión del cliente están pendientes de definir. La base del proyecto es PostgreSQL, SQL y PL/pgSQL; Docker y las herramientas de monitoreo complementarán lo visto en clase.

## Estructura

```text
proyectoBases2/
├── database/
│   ├── init/                       # Tablas, función y datos de demostración
│   └── replication/                # Acceso a PostgreSQL y arranque del respaldo
├── monitoring/
│   ├── exporters/                  # Pendiente
│   ├── prometheus/                 # Pendiente
│   └── grafana/
│       ├── dashboards/             # Pendiente
│       └── provisioning/           # Pendiente
├── scripts/                       # Arranque, consultas y estado de replicación
├── tests/                         # Inventario, concurrencia y replicación
├── docs/                          # Modelo e instrucciones de uso
└── compose.yml                    # Principal y respaldo
```

## Prueba prevista

Registrar un producto, comprobar su replicación, apagar el principal, verificar la promoción automática del respaldo y registrar una venta en el nuevo principal. Observar los cambios en Grafana y verificar las existencias finales.

## Alcance y límites

- La conmutación tendrá una interrupción breve mientras se detecta el fallo y se reconecta el cliente.
- Con replicación asíncrona podrían perderse cambios que todavía no hayan llegado al respaldo.
- Si no se puede asegurar que el antiguo principal dejó de escribir, no se deberá promover automáticamente otro nodo, para evitar dos principales activos.
- La reincorporación del nodo que falló será manual.
- Ambos nodos en un mismo computador simulan fallos de contenedores; no protegen frente a la caída del computador completo.
