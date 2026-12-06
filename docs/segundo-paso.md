# Clúster con Patroni, etcd y HAProxy

## Arquitectura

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

Los dos nodos PostgreSQL tienen volúmenes independientes. Patroni decide cuál es el líder y mantiene al otro como respaldo en streaming. Los tres miembros etcd guardan el estado del clúster y el liderazgo; se necesita quórum para cambiar de líder. HAProxy consulta la API de Patroni y envía las conexiones al líder.

El contenedor llamado cliente tiene psql y se usa para las consultas y las pruebas. No es un nodo de base de datos. Los puertos 5432 de los nodos y 8008 de la API de Patroni no se publican al host. Solo HAProxy publica 5433 en 127.0.0.1.

## Arranque

```bash
bash scripts/start.sh
bash scripts/estado-replicacion.sh
```

start.sh construye la imagen proyecto-bases2-patroni:17 desde database/patroni, inicia etcd, espera su salud, inicia los dos nodos Patroni, y arranca HAProxy y el cliente. La imagen contiene PostgreSQL 17, Patroni, etcd, etcdctl, curl y python-etcd. La primera construcción tarda varios minutos.

El estado esperado muestra un miembro Leader y otro Replica en streaming. HAProxy debe devolver pg_is_in_recovery() = f.

## Conmutación

Patroni usa un TTL de 20 segundos, un ciclo de 5 segundos y un tiempo de reintento de 5 segundos. Si el líder desaparece, el respaldo espera el vencimiento del bloqueo y se promueve. HAProxy deja de enviar tráfico al nodo caído y empieza a enviarlo al nuevo líder cuando /primary responde 200.

Prueba automática:

```bash
bash tests/failover.sh
```

El script hace lo siguiente:

1. Identifica el líder y el respaldo consultando pg_is_in_recovery() en ambos nodos.
2. Crea un producto con cinco unidades en el líder.
3. Detiene el contenedor del líder.
4. Espera hasta 180 segundos a que el otro nodo deje de estar en recuperación.
5. Espera a que HAProxy envíe las conexiones al nuevo líder.
6. Registra una venta de dos unidades y comprueba el saldo de tres.
7. Reinicia el nodo antiguo.
8. Espera a que Patroni lo reincorpore como respaldo.
9. Comprueba que ambos nodos tienen el saldo de tres.
10. Elimina el producto de prueba.

La prueba modifica el rol de los nodos. No la ejecutes al mismo tiempo que otra suite. Si falla a mitad de camino, revisa patronictl y los registros antes de repetirla.

## Actualizar desde el clúster manual

scripts/migrar-a-patroni.sh está pensado para el estado anterior, con dos contenedores PostgreSQL y un slot de replicación manual. Hace una copia lógica de producto y movimiento, detiene los contenedores antiguos, arranca el clúster Patroni con volúmenes nuevos, restaura la copia y verifica que las filas coincidan. Los volúmenes antiguos no se borran.

Los contenedores antiguos quedan detenidos con los nombres proyecto-bases2-postgres-principal-1 y proyecto-bases2-postgres-respaldo-1. Los volúmenes antiguos son proyecto-bases2_postgres_principal_data y proyecto-bases2_postgres_respaldo_data.

Mientras conserves esos contenedores detenidos, docker compose puede mostrar un aviso de contenedores huérfanos. Es esperado. No uses --remove-orphans ni borres los volúmenes hasta confirmar que no necesitas revertir.

Para revertir, detén el clúster nuevo, restaura el compose.yml anterior desde Git y vuelve a arrancar los contenedores antiguos. No borres los volúmenes antiguos hasta comprobar la migración.

## Roles y credenciales

post_bootstrap crea los usuarios que Patroni 4 ya no crea desde bootstrap.users:

- inventario_admin: superusuario y creador de bases; se usa para administración y pruebas.
- inventario_app: usuario de la aplicación; solo consulta y registra movimientos mediante la función.
- replicador: usuario de replicación; no es superusuario.
- postgres: superusuario local usado por Patroni y por la administración dentro del contenedor.
- monitor: solo lectura; tiene pg_monitor, CONNECT y SELECT sobre producto y movimiento. Lo usan los exportadores y no puede escribir en el inventario.

Las contraseñas vienen de POSTGRES_PASSWORD, INVENTARIO_PASSWORD, REPLICATION_PASSWORD, MONITOR_PASSWORD y GRAFANA_ADMIN_PASSWORD. Usa valores alfanuméricos. Las credenciales no se guardan en el repositorio.

## Monitoreo

Prometheus recoge métricas de los dos nodos Patroni y de los dos exportadores de PostgreSQL cada 5 segundos. Grafana provisiona el datasource Prometheus, el datasource PostgreSQL de inventario y el dashboard **Inventario PostgreSQL** en la carpeta **Proyecto Bases 2**.

Los paneles de inventario consultan PostgreSQL con SQL a través de `haproxy:5433` y el usuario `monitor`. Los paneles del clúster consultan Prometheus con PromQL. Ejemplo de SQL del panel de existencias:

```sql
SELECT nombre, existencias FROM public.producto ORDER BY existencias DESC;
```

- Grafana: http://localhost:3000. Usuario `admin` y la contraseña de `GRAFANA_ADMIN_PASSWORD`.
- Prometheus: http://localhost:9090.
- Dashboard: existencias por producto, disponibilidad, unidades, valor, productos agotados, entradas y ventas. También muestra nodos activos, PostgreSQL activos, líder, réplica en streaming y lag de replicación.

Los puertos 3000 y 9090 se publican solo en 127.0.0.1. Los exportadores escuchan en la red interna de Compose; no se publican.

## Pruebas y diagnóstico

```bash
bash scripts/estado-replicacion.sh
bash tests/run.sh
```

tests/replicacion.sh comprueba que el respaldo rechaza escrituras, que los seeds no duplican movimientos, que un producto y sus movimientos llegan al respaldo, que el principal sigue operando con el respaldo apagado y que el respaldo recupera los cambios al volver. La prueba usa el nodo que esté en recuperación en ese momento.

Los registros de los nodos se consultan con:

```bash
docker compose logs postgres-nodo1 postgres-nodo2
```

## Límites

- Los dos PostgreSQL y los tres etcd están en el mismo WSL. Esto prueba la caída de contenedores, no la de todo el computador.
- Si caen dos miembros etcd, no hay quórum y no se puede elegir un nuevo líder.
- La replicación es asíncrona. Un cambio confirmado en el líder puede no haber llegado al respaldo cuando ocurre la caída.
- La API de Patroni no tiene autenticación y no se publica; debe permanecer en la red privada de Compose.
- No se han probado particiones de red ni el aislamiento del antiguo líder. La prueba implementada detiene el contenedor, no simula una red dividida.
- Patroni usa pg_rewind para reincorporar al nodo antiguo. Si el WAL necesario ya no está disponible, la reincorporación puede requerir una copia completa.
- Prometheus y Grafana están en el mismo WSL. No sobreviven a la caída completa del computador y la retención de métricas es de 7 días.

## Validación realizada

- **PASS, instalación aislada:** se levantó el clúster desde volúmenes vacíos, se ejecutaron inventario, concurrencia, replicación y failover, y se eliminó después el entorno de prueba.
- **PASS, migración real:** scripts/migrar-a-patroni.sh copió los 15 productos y 26 movimientos del clúster anterior, detuvo sus contenedores, creó el clúster Patroni y restauró la copia. Las huellas de productos y movimientos coincidieron antes y después.
- **PASS, suite real:** las pruebas de inventario, concurrencia, replicación y failover completaron sobre los datos migrados.
- **PASS, failover real:** se detuvo el líder, el respaldo se promovió, aceptó una venta y el nodo antiguo volvió como respaldo en streaming. El líder final quedó en postgres-nodo1.
- **PASS, integridad:** todas las existencias coinciden con la suma de entradas menos ventas; no quedaron productos de prueba.
- **PASS, aislamiento:** el PostgreSQL instalado en WSL siguió activo en 5432. Los volúmenes antiguos se conservaron: proyecto-bases2_postgres_principal_data y proyecto-bases2_postgres_respaldo_data.
- **PASS, monitoreo:** los cinco destinos de Prometheus quedaron en `up`; `pg_up` fue 1 en ambos nodos; el datasource de Grafana respondió OK y el dashboard Inventario PostgreSQL quedó provisionado con 14 paneles, incluyendo barras de existencias, gauge de disponibilidad, tabla de productos y movimientos.
- **PASS, secretos:** las contraseñas no aparecen en los archivos versionables; .env y .migracion siguen excluidos de Git.
