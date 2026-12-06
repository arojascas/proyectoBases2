# Proyecto Bases de Datos II

Sistema de inventario para una tienda pequeña. Dos nodos PostgreSQL 17 administrados por Patroni, con etcd como almacén de coordinación y HAProxy como punto de entrada estable.

## Objetivo

Implementar la opción B del proyecto final: demostrar que el sistema puede continuar operando cuando se apaga uno de los servidores de base de datos.

## Estado actual

Implementado:

- Inventario con productos, precios, existencias e historial de entradas y ventas.
- Función transaccional con bloqueo por producto y validación de existencias.
- Dos nodos PostgreSQL 17 con volúmenes independientes.
- Replicación física asíncrona administrada por Patroni.
- Tres miembros etcd para el quórum de coordinación.
- HAProxy como punto de entrada estable para las conexiones.
- Conmutación automática y reincorporación del nodo antiguo como respaldo.
- 15 productos de demostración, incluyendo ventas y un producto agotado.
- Pruebas de inventario, concurrencia, replicación y conmutación.
- Monitoreo con Prometheus, exportadores de PostgreSQL y un dashboard provisionado en Grafana.

## Cómo funciona

| Componente | Función |
|---|---|
| PostgreSQL nodo 1 | Nodo de base de datos, principal o respaldo según Patroni. |
| PostgreSQL nodo 2 | Segundo nodo de base de datos, principal o respaldo según Patroni. |
| etcd 1, 2 y 3 | Guardan el estado del clúster y el liderazgo. Se necesita quórum. |
| Patroni | Decide el líder, replica y promueve el respaldo si falla. |
| HAProxy | Recibe las conexiones y las envía al nodo que Patroni marca como principal. |
| Cliente | Contenedor con psql para ejecutar consultas y pruebas. |
| postgres_exporter | Expone métricas de cada PostgreSQL en el puerto interno 9187. |
| Prometheus | Recoge las métricas de Patroni y de los exportadores cada 5 segundos. |
| Grafana | Muestra el dashboard Inventario PostgreSQL, con paneles de inventario y clúster, en http://localhost:3000. |

Patroni publica el estado de cada nodo en su API interna. HAProxy consulta la ruta /primary y solo envía tráfico al líder. Si el líder se apaga, el respaldo se promueve y HAProxy cambia de destino. Cuando el nodo anterior vuelve, Patroni lo reincorpora como respaldo y sincroniza los cambios con pg_rewind.

La replicación es asíncrona. El principal confirma una operación sin esperar al respaldo. Si el principal falla antes de enviar un cambio, ese cambio podría perderse. No se afirma pérdida cero.

## Ejecutar desde WSL

Requisitos: Docker Engine y Docker Compose disponibles en WSL. No hace falta instalar otro PostgreSQL ni modificar el que ya tengas.

Desde la carpeta del repositorio:

```bash
test -f .env || cp .env.example .env
nano .env
```

Completa POSTGRES_PASSWORD, INVENTARIO_PASSWORD, REPLICATION_PASSWORD, MONITOR_PASSWORD y GRAFANA_ADMIN_PASSWORD con contraseñas diferentes. Usa contraseñas alfanuméricas para evitar problemas de formato en YAML y en la cadena de conexión. .env es local y está excluido de Git.

```bash
bash scripts/start.sh
bash scripts/estado-replicacion.sh
bash scripts/psql.sh -c 'SELECT codigo, nombre, precio, existencias FROM producto ORDER BY id_producto;'
bash tests/run.sh
```

scripts/start.sh construye la imagen de Patroni, inicia etcd, los dos nodos, HAProxy y el cliente, crea el usuario de monitoreo y arranca Prometheus y Grafana. La primera construcción instala Patroni, etcd y el cliente de etcd dentro de la imagen; puede tardar unos minutos.

El puerto local 5433 pertenece a HAProxy. Los puertos de los nodos y la API de Patroni no se publican. Las consultas usan inventario_app; --admin se reserva para configuración, diagnóstico y limpieza de pruebas.

### Migrar los datos del paso anterior

Si vienes del clúster manual con los contenedores proyecto-bases2-postgres-principal-1 y proyecto-bases2-postgres-respaldo-1, ejecuta:

```bash
bash scripts/migrar-a-patroni.sh
```

El script copia los datos, detiene los contenedores antiguos, crea el clúster Patroni, restaura la copia y compara los datos. Los volúmenes antiguos se conservan para una posible reversión. Los contenedores antiguos quedan detenidos.

### Detener y borrar

```bash
docker compose down
```

**No uses docker compose down -v:** elimina los volúmenes de los dos PostgreSQL, de los tres etcd, de Prometheus y de Grafana, y con ellos los datos y el estado del clúster. Para detener sin borrar, usa down.

## Pruebas

```bash
bash tests/run.sh
bash tests/failover.sh
```

- tests/inventario.sql: operaciones, validaciones, permisos, reversión y venta de todas las unidades.
- tests/concurrencia.sh: dos ventas simultáneas sobre el mismo producto; solo una puede quedar dentro de las existencias.
- tests/replicacion.sh: solo lectura en el respaldo, seeds idempotentes, copia de un producto y sus movimientos, desconexión y recuperación del respaldo, y comparación de ambas réplicas.
- tests/failover.sh: detiene el líder, espera la promoción, registra una venta en el nuevo líder, reinicia el nodo antiguo y comprueba que vuelve como respaldo. Es disruptivo: no lo ejecutes junto con otra suite.

La suite de replicación detiene y reinicia el nodo que actúa como respaldo. La prueba de failover detiene el líder y cambia el rol de los nodos. Ambas deben ejecutarse sin otras pruebas simultáneas.

## Monitoreo

Abre el dashboard en http://localhost:3000. Inicia sesión como `admin` con el valor de `GRAFANA_ADMIN_PASSWORD` de `.env`. El dashboard se llama **Inventario PostgreSQL** y está en la carpeta **Proyecto Bases 2**.

Prometheus queda en http://localhost:9090. Sus destinos son los dos nodos Patroni, los dos exportadores de PostgreSQL y él mismo. Los paneles de inventario usan un datasource PostgreSQL y consultas SQL; los paneles del clúster usan Prometheus y PromQL. Ejemplo de SQL del panel de existencias:

```sql
SELECT nombre, existencias FROM public.producto ORDER BY existencias DESC;
```

El datasource SQL se conecta a `haproxy:5433` con el usuario de solo lectura `monitor`. El dashboard muestra:

- Nodos Patroni activos y PostgreSQL activos.
- Líder y réplica en streaming.
- Lag de replicación.
- Existencias por producto y disponibilidad del inventario como porcentaje.
- Unidades disponibles, valor del inventario y productos agotados.
- Detalle de productos con precio, existencias y valor.
- Entradas y ventas registradas.

Los puertos 3000 y 9090 se publican solo en `127.0.0.1`. El usuario `monitor` solo tiene `pg_monitor`, conexión y `SELECT` sobre `producto` y `movimiento`; no puede escribir en el inventario.

## Estructura

```text
proyectoBases2/
├── database/
│   ├── init/                       # Tablas, función, seeds y usuarios de aplicación
│   └── patroni/                    # Imagen, configuración y arranque del clúster
├── monitoring/
│   ├── haproxy/                    # Punto de entrada al líder
│   ├── exporters/                  # Consultas de inventario para postgres_exporter
│   ├── prometheus/                 # Scraping de Patroni y exportadores
│   └── grafana/                    # Dashboard y provisioning
├── scripts/                        # Arranque, consultas, estado y migración
├── tests/                          # Inventario, concurrencia, replicación y failover
├── docs/                           # Modelo e instrucciones
└── compose.yml                     # Nodos, etcd, HAProxy, cliente y monitoreo
```

## Límites

- Los dos nodos PostgreSQL y los tres etcd corren en el mismo computador. Esto simula la caída de contenedores, no la caída de WSL o de Windows.
- Si se pierden dos miembros etcd, no hay quórum y Patroni no puede cambiar de líder.
- La replicación asíncrona puede perder los cambios más recientes ante una caída del principal.
- La API de Patroni no se publica al exterior, pero no tiene autenticación propia; los contenedores del proyecto están en una red privada de Compose.
- La solución no sustituye un sistema de respaldo de datos. Conserva los volúmenes del paso anterior durante la migración, pero no programa copias automáticas.
- Las pruebas de red y particiones no se han implementado. El failover probado es la detención de un contenedor.
- Prometheus y Grafana están en el mismo WSL y no sobreviven a la caída completa del computador. La retención de métricas es de 7 días.

Documentación: [inventario y permisos](docs/primer-paso.md) y [clúster con Patroni](docs/segundo-paso.md).
