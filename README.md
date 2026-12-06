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

**Pendiente:** monitoreo con Prometheus y Grafana.

## Cómo funciona

| Componente | Función |
|---|---|
| PostgreSQL nodo 1 | Nodo de base de datos, principal o respaldo según Patroni. |
| PostgreSQL nodo 2 | Segundo nodo de base de datos, principal o respaldo según Patroni. |
| etcd 1, 2 y 3 | Guardan el estado del clúster y el liderazgo. Se necesita quórum. |
| Patroni | Decide el líder, replica y promueve el respaldo si falla. |
| HAProxy | Recibe las conexiones y las envía al nodo que Patroni marca como principal. |
| Cliente | Contenedor con psql para ejecutar consultas y pruebas. |

Patroni publica el estado de cada nodo en su API interna. HAProxy consulta la ruta /primary y solo envía tráfico al líder. Si el líder se apaga, el respaldo se promueve y HAProxy cambia de destino. Cuando el nodo anterior vuelve, Patroni lo reincorpora como respaldo y sincroniza los cambios con pg_rewind.

La replicación es asíncrona. El principal confirma una operación sin esperar al respaldo. Si el principal falla antes de enviar un cambio, ese cambio podría perderse. No se afirma pérdida cero.

## Ejecutar desde WSL

Requisitos: Docker Engine y Docker Compose disponibles en WSL. No hace falta instalar otro PostgreSQL ni modificar el que ya tengas.

Desde la carpeta del repositorio:

```bash
test -f .env || cp .env.example .env
nano .env
```

Completa POSTGRES_PASSWORD, INVENTARIO_PASSWORD y REPLICATION_PASSWORD con contraseñas diferentes. Usa contraseñas alfanuméricas para evitar problemas de formato en YAML y en la cadena de conexión. .env es local y está excluido de Git.

```bash
bash scripts/start.sh
bash scripts/estado-replicacion.sh
bash scripts/psql.sh -c 'SELECT codigo, nombre, precio, existencias FROM producto ORDER BY id_producto;'
bash tests/run.sh
```

scripts/start.sh construye la imagen de Patroni, inicia etcd, los dos nodos, HAProxy y el cliente, y espera a que el clúster esté disponible. La primera construcción instala Patroni, etcd y el cliente de etcd dentro de la imagen; puede tardar unos minutos.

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

**No uses docker compose down -v:** elimina los volúmenes de los dos PostgreSQL y de los tres etcd, y con ellos los datos y el estado del clúster. Para detener sin borrar, usa down.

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

## Estructura

```text
proyectoBases2/
├── database/
│   ├── init/                       # Tablas, función, seeds y usuarios de aplicación
│   └── patroni/                    # Imagen, configuración y arranque del clúster
├── monitoring/
│   ├── haproxy/                    # Punto de entrada al líder
│   ├── exporters/                  # Pendiente
│   ├── prometheus/                 # Pendiente
│   └── grafana/                    # Pendiente
├── scripts/                        # Arranque, consultas, estado y migración
├── tests/                          # Inventario, concurrencia, replicación y failover
├── docs/                           # Modelo e instrucciones
└── compose.yml                     # Nodos, etcd, HAProxy y cliente
```

## Límites

- Los dos nodos PostgreSQL y los tres etcd corren en el mismo computador. Esto simula la caída de contenedores, no la caída de WSL o de Windows.
- Si se pierden dos miembros etcd, no hay quórum y Patroni no puede cambiar de líder.
- La replicación asíncrona puede perder los cambios más recientes ante una caída del principal.
- La API de Patroni no se publica al exterior, pero no tiene autenticación propia; los contenedores del proyecto están en una red privada de Compose.
- La solución no sustituye un sistema de respaldo de datos. Conserva los volúmenes del paso anterior durante la migración, pero no programa copias automáticas.
- Las pruebas de red y particiones no se han implementado. El failover probado es la detención de un contenedor.

Documentación: [inventario y permisos](docs/primer-paso.md) y [clúster con Patroni](docs/segundo-paso.md).
