# Segundo paso: dos nodos con replicación

## Arquitectura implementada

```text
Operaciones de inventario
          |
          v
PostgreSQL principal (5433) -- WAL --> PostgreSQL respaldo (5434)
          |                                    |
   Volumen principal                    Volumen de respaldo
```

Ambos son PostgreSQL 17. El principal acepta lecturas y escrituras. El respaldo ejecuta recuperación continua y permite consultas, pero rechaza escrituras. Las tablas, funciones, roles y movimientos se copian mediante replicación física; no se reparten los productos entre los nodos.

## Arranque y actualización del primer paso

Conserva las contraseñas actuales de `.env` y añade una contraseña distinta en `REPLICATION_PASSWORD`. `POSTGRES_REPLICA_PORT` vale `5434` por defecto. No subas `.env` a GitHub.

```bash
bash scripts/start.sh
bash scripts/estado-replicacion.sh
```

El script de arranque realiza estos pasos:

1. Inicia o recrea el contenedor principal con la configuración de replicación, manteniendo su volumen. Si se recrea, habrá una interrupción breve de sus conexiones.
2. Configura el rol `replicador` con permiso de replicación y crea el slot físico `inventario_respaldo` si falta. También aplica los seeds sin modificar los códigos existentes.
3. Inicia el segundo contenedor. Si su volumen está vacío, `pg_basebackup` obtiene una copia del principal y crea `standby.signal` y la configuración para seguir recibiendo WAL.
4. Si el respaldo ya tiene datos y `standby.signal`, reutiliza ese volumen y continúa la recuperación. No vuelve a ejecutar los seeds en el respaldo.

No se borran ni reinicializan los datos del primer paso. Los archivos de esquema y funciones no se reaplican. Los seeds contienen 15 productos, entradas de inventario, ventas de ejemplo y un producto agotado. Cuando un código existe, se conserva completo, con su precio, existencias e historial.

`04_replication.sql` permite configurar un volumen existente y también se ejecuta durante una instalación nueva. En cada arranque mediante `start.sh`, el rol de replicación se ajusta a `REPLICATION_PASSWORD`; esto no cambia las contraseñas del administrador ni de la aplicación.

## Consultas y diagnóstico

```bash
bash scripts/psql.sh -c 'SELECT codigo, existencias FROM producto ORDER BY codigo;'
bash scripts/psql.sh --respaldo -c 'SELECT codigo, existencias FROM producto ORDER BY codigo;'
bash scripts/estado-replicacion.sh
```

En condiciones normales, el diagnóstico debe mostrar:

- Principal: `es_respaldo = f` y una conexión con `state = streaming`, `sync_state = async`.
- Slot: `inventario_respaldo`, activo mientras el respaldo está conectado.
- Respaldo: `es_respaldo = t` y un receptor WAL con `status = streaming`.

El diagnóstico usa `--admin` para consultar los detalles internos. Las consultas normales usan `inventario_app`. El acceso TCP requiere contraseña; la regla `samenet` permite redes conectadas directamente al contenedor y los puertos publicados solo escuchan en la interfaz local. El socket local mantiene acceso administrativo desde el contenedor.

La contraseña de replicación se escribe en un archivo `.pgpass` interno del respaldo, propiedad de `postgres` y con permisos `600`. La configuración de conexión referencia ese archivo en lugar de guardar la contraseña en `postgresql.auto.conf`. No se imprime ni se añade al repositorio.

## Qué significa que sea asíncrona

El principal confirma una operación sin esperar a que el respaldo la reproduzca. Puede haber un retraso entre un movimiento confirmado y su aparición en el segundo nodo. Las pruebas esperan una posición concreta del WAL antes de comparar los datos, en lugar de asumir que la copia es instantánea.

Si el respaldo se desconecta, el principal puede seguir escribiendo. El slot conserva WAL pendiente para que el respaldo se ponga al día. Se configura `max_slot_wal_keep_size=256MB` para limitar la retención por slots; se evalúa en checkpoints y no es un límite absoluto del tamaño de todo el directorio WAL. Si se pierde el WAL necesario, será preciso revisar el slot y obtener una nueva copia del respaldo.

Si se apaga el principal, el respaldo no se promueve por sí solo. Esta etapa no promete continuidad de escrituras ni ausencia de pérdida ante ese fallo. La conmutación automática y la reconexión corresponden al siguiente paso.

## Pruebas

```bash
bash tests/run.sh
```

Además del inventario y las ventas concurrentes, la suite verifica:

1. Que el principal y el respaldo tengan sus roles esperados y exista una conexión asíncrona de replicación.
2. Que una escritura en el respaldo falle por su modo de solo lectura.
3. Que reaplicar dos veces los seeds no cambie las filas de productos ni movimientos existentes.
4. Que un producto nuevo, su entrada y una venta lleguen al respaldo con saldo e historial correctos.
5. Que el principal pueda registrar otra venta con el respaldo apagado.
6. Que al reiniciar el respaldo se recupere esa venta pendiente.
7. Que todas las filas de productos y movimientos coincidan en ambos nodos al alcanzar la posición WAL esperada.

El producto temporal de la prueba se elimina al finalizar y esa limpieza también se replica. La prueba detiene solo `postgres-respaldo`; no apaga el principal ni los contenedores de otros proyectos. No ejecutes varias suites simultáneamente.

Para ejecutar únicamente esta parte:

```bash
bash tests/replicacion.sh
```

## Fallos y límites

- Revisa `docker compose logs postgres-principal postgres-respaldo` si el arranque falla.
- El arranque del respaldo se niega a sobrescribir un volumen no vacío o una instancia sin `standby.signal`. No borres archivos para saltarte esta protección.
- No elimines el volumen para resolver un error sin revisar antes qué datos contiene. `docker compose down` conserva ambos volúmenes; `down -v` los borra.
- `depends_on` ordena el arranque, pero no implementa elección de principal ni recuperación automática.
- Los contenedores tienen `restart: "no"`. Una caída no debe provocar que un antiguo principal vuelva a escribir automáticamente cuando se añada la conmutación.
- Los dos nodos están en el mismo computador: no protegen contra la caída de WSL o de Windows.

## Validación realizada

- **PASS, actualización:** el volumen del primer paso se mantuvo; los tres productos originales conservaron sus existencias. El inventario quedó con 15 productos y 26 movimientos de demostración.
- **PASS, suite:** las pruebas funcionales, concurrentes, de solo lectura, repetición de seeds y recuperación tras desconectar el respaldo completaron correctamente. Las filas de productos y movimientos coincidieron entre nodos.
- **PASS, instalación nueva:** se ejecutó la suite en un proyecto Compose separado con volúmenes vacíos y puertos distintos. Se recreó su contenedor de respaldo conservando los datos y la replicación. Solo se eliminaron después los recursos de ese entorno de prueba.
- **PASS, credenciales:** se probó una contraseña de replicación con dos puntos y barra inversa. En el entorno principal se verificaron los permisos `600` del passfile, la ausencia de la contraseña en `postgresql.auto.conf` y un rol `replicador` sin privilegios de superusuario ni de creación de bases o roles.
- **PASS, textos:** se identifica la información ficticia de demostración y se distingue replicación de conmutación automática; no se afirma disponibilidad ni pérdida cero sin implementar esas garantías. No se creó interfaz gráfica ni recursos visuales.
