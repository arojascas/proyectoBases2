# Proyecto Bases de Datos II

## De qué trata el proyecto

Sistema de inventario para una tienda pequeña. Registra productos, precios, existencias, entradas de mercancía y ventas. Cada movimiento actualiza las existencias y queda en un historial dentro de una misma transacción.

El proyecto implementa la opción B del proyecto final: un clúster de bases de datos con Docker que sigue funcionando cuando se apaga uno de los servidores de base de datos.

Funciones principales:

- Registrar y consultar productos.
- Registrar entradas y ventas sin permitir existencias negativas.
- Consultar el historial de movimientos.
- Mantener dos nodos PostgreSQL con conmutación automática.
- Consultar el estado del clúster y el inventario en Grafana.

## Cómo funciona

La arquitectura tiene dos nodos PostgreSQL 17. Patroni decide cuál es el líder y replica los datos al otro nodo. Tres miembros etcd mantienen el quórum y el estado del clúster. HAProxy recibe las conexiones y las envía al líder actual.

```text
                    HAProxy :5433
                         |
          +--------------+--------------+
          |                             |
   PostgreSQL nodo 1            PostgreSQL nodo 2
   (Patroni)                    (Patroni)
          |                             |
          +------------- etcd ----------+
              etcd-1  etcd-2  etcd-3
```

- **PostgreSQL nodo 1 y nodo 2:** guardan el inventario. Uno es líder y el otro respaldo en streaming.
- **Patroni:** vigila los nodos y promueve el respaldo si el líder falla.
- **etcd 1, 2 y 3:** mantienen el liderazgo y evitan que dos nodos se crean líderes. Se necesita quórum.
- **HAProxy:** publica el puerto 5433 y dirige las conexiones al líder.
- **Cliente:** contenedor con psql para consultas y pruebas.
- **postgres_exporter:** expone métricas de cada PostgreSQL.
- **Prometheus:** recoge las métricas de Patroni, los exportadores y él mismo.
- **Grafana:** muestra el dashboard Inventario PostgreSQL. Los paneles de inventario usan consultas SQL sobre PostgreSQL y los del clúster usan PromQL sobre Prometheus.

La replicación es asíncrona: el líder confirma una operación sin esperar al respaldo. Si el líder se apaga, Patroni promueve el respaldo y HAProxy redirige las conexiones. Cuando el nodo anterior vuelve, se reincorpora como respaldo.

## Paso a paso para ejecutarlo desde 0

### 1. Requisitos

- WSL con Debian.
- Docker Engine y Docker Compose instalados en WSL.
- Git.

No hace falta instalar PostgreSQL en WSL; el proyecto usa sus propios contenedores.

### 2. Clonar el repositorio

```bash
git clone https://github.com/arojascas/proyectoBases2.git
cd proyectoBases2
```

### 3. Crear el archivo de variables

```bash
cp .env.example .env
nano .env
```

Completa estos valores:

```env
POSTGRES_DB=inventario
POSTGRES_USER=inventario_admin
POSTGRES_PASSWORD=...
INVENTARIO_PASSWORD=...
REPLICATION_PASSWORD=...
MONITOR_PASSWORD=...
GRAFANA_ADMIN_PASSWORD=...
POSTGRES_PORT=5433
```

Usa contraseñas diferentes y alfanuméricas. El archivo `.env` es local y está excluido de Git.

### 4. Iniciar el clúster

```bash
bash scripts/start.sh
```

El script construye la imagen de Patroni, inicia etcd, los dos PostgreSQL, HAProxy, el cliente, Prometheus y Grafana. La primera vez puede tardar varios minutos porque descarga imágenes y prepara la imagen de Patroni.

### 5. Comprobar el estado

```bash
bash scripts/estado-replicacion.sh
```

Debe aparecer un nodo `Leader` y otro `Replica` en streaming. También puedes consultar el inventario:

```bash
bash scripts/psql.sh -c 'SELECT codigo, nombre, precio, existencias FROM producto ORDER BY codigo;'
```

### 6. Abrir el monitoreo

- Grafana: http://localhost:3000
- Usuario: `admin`
- Contraseña: el valor de `GRAFANA_ADMIN_PASSWORD` en `.env`
- Dashboard: **Inventario PostgreSQL**, en la carpeta **Proyecto Bases 2**
- Prometheus: http://localhost:9090

### 7. Ejecutar las pruebas

```bash
bash tests/run.sh
```

La prueba de conmutación es opcional y cambia el rol de los nodos:

```bash
bash tests/failover.sh
```

No ejecutes `tests/run.sh` y `tests/failover.sh` al mismo tiempo.

### 8. Consultar y operar el inventario

Consultar productos:

```bash
bash scripts/psql.sh -c 'SELECT codigo, nombre, precio, existencias FROM producto ORDER BY codigo;'
```

Registrar una entrada:

```bash
bash scripts/psql.sh -c "SELECT registrar_movimiento(id_producto, 'ENTRADA', 10, 'Compra') FROM producto WHERE codigo = 'CUA-001';"
```

Registrar una venta:

```bash
bash scripts/psql.sh -c "SELECT registrar_movimiento(id_producto, 'VENTA', 3, 'Venta') FROM producto WHERE codigo = 'CUA-001';"
```

Si el código no existe, el `SELECT` no invoca la función y no se registra ningún movimiento. Si el producto existe pero la venta supera las existencias, la operación falla y no deja cambios.

## Estructura

```text
proyectoBases2/
├── database/
│   ├── init/                       # Tablas, función, seeds y usuario de monitoreo
│   └── patroni/                    # Imagen, configuración y arranque del clúster
├── monitoring/
│   ├── haproxy/                    # Punto de entrada al líder
│   ├── exporters/                  # Consultas de inventario para postgres_exporter
│   ├── prometheus/                 # Scraping de Patroni y exportadores
│   └── grafana/
│       ├── dashboards/             # Dashboard Inventario PostgreSQL
│       └── provisioning/           # Datasources y carga del dashboard
├── scripts/                        # Arranque, consultas, estado y migración
├── tests/                          # Inventario, concurrencia, replicación y failover
├── docs/                           # Explicación del modelo y del clúster
└── compose.yml                     # Nodos, etcd, HAProxy, cliente y monitoreo
```

## Detener y eliminar

Detener el clúster sin borrar los datos:

```bash
docker compose down
```

Detener y eliminar también los volúmenes de PostgreSQL, etcd, Prometheus y Grafana:

```bash
docker compose down -v
```

**Advertencia:** `docker compose down -v` borra los datos y el estado del clúster. Los contenedores antiguos del paso de replicación manual y sus volúmenes se conservan aparte. Si ya no los necesitas, elimínalos manualmente después de confirmar que no requieres revertir.