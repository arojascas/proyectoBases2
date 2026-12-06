# Proyecto Bases de Datos II

Sistema de inventario para una tienda pequeña. El objetivo final es tener dos nodos PostgreSQL en Docker, con replicación, conmutación automática ante fallos y monitoreo con Prometheus y Grafana.

## Objetivo

Implementar la opción B del proyecto final: demostrar que el sistema puede continuar operando cuando se apaga uno de los servidores de base de datos.

## Estado actual: primer nodo e inventario

Implementados: un contenedor PostgreSQL 17, almacenamiento persistente, tablas de productos y movimientos, una función transaccional para entradas y ventas, datos de demostración y pruebas funcionales y concurrentes.

**Pendientes:** segundo nodo, replicación, conmutación automática, reconexión al nuevo principal y monitoreo. Esta primera etapa todavía no tolera la caída del nodo.

## Funcionalidades

- Registrar y consultar productos, precios y existencias.
- Registrar entradas de mercancía y ventas sin permitir existencias negativas.
- Consultar el historial de movimientos.
- Actualizar las existencias y registrar cada movimiento dentro de una misma transacción.

## Ejecutar desde WSL

Requisitos: Docker Engine y Docker Compose disponibles en WSL. No hace falta instalar otro PostgreSQL ni modificar el que ya tengas.

Desde la carpeta del repositorio:

```bash
cp .env.example .env
nano .env
```

Completa `POSTGRES_PASSWORD` e `INVENTARIO_PASSWORD` con contraseñas diferentes. `.env` es local y está excluido de Git. Si ya existe, no lo sobrescribas.

```bash
docker compose up -d --wait --wait-timeout 120
bash scripts/psql.sh -c 'SELECT codigo, nombre, precio, existencias FROM producto ORDER BY id_producto;'
bash tests/run.sh
```

Las consultas del script usan `inventario_app`, no el administrador. La prueba concurrente crea un producto temporal y usa al administrador únicamente para eliminar ese producto y sus movimientos al terminar.

Para detener los servicios sin borrar los datos:

```bash
docker compose down
```

**No uses `docker compose down -v`: elimina el volumen y los datos.** Los scripts de `database/init/` solo se ejecutan con un volumen vacío. Cambiar esos archivos o las contraseñas de `.env` no actualiza una base ya inicializada.

Ejemplos de entradas y ventas, prueba de persistencia y explicación del modelo: [primer paso](docs/primer-paso.md).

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
│   └── replication/                # Pendiente
├── monitoring/
│   ├── exporters/                  # Pendiente
│   ├── prometheus/                 # Pendiente
│   └── grafana/
│       ├── dashboards/             # Pendiente
│       └── provisioning/           # Pendiente
├── scripts/                       # Consultas como usuario del inventario
├── tests/                         # Pruebas funcionales y concurrentes
├── docs/                          # Modelo e instrucciones de uso
└── compose.yml                    # Primer nodo PostgreSQL
```

## Prueba prevista

Registrar un producto, comprobar su replicación, apagar el principal, verificar la promoción automática del respaldo y registrar una venta en el nuevo principal. Observar los cambios en Grafana y verificar las existencias finales.

## Alcance y límites

- La conmutación tendrá una interrupción breve mientras se detecta el fallo y se reconecta el cliente.
- Con replicación asíncrona podrían perderse cambios que todavía no hayan llegado al respaldo.
- Si no se puede asegurar que el antiguo principal dejó de escribir, no se deberá promover automáticamente otro nodo, para evitar dos principales activos.
- La reincorporación del nodo que falló será manual.
- Ambos nodos en un mismo computador simulan fallos de contenedores; no protegen frente a la caída del computador completo.
