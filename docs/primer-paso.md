# Primer paso: inventario en PostgreSQL

## Aislamiento del entorno

Los servicios `postgres-nodo1` y `postgres-nodo2` usan una imagen construida desde `database/patroni`, con PostgreSQL 17, una red de Compose y un volumen propio por nodo. HAProxy publica `127.0.0.1:5433` por defecto; internamente PostgreSQL escucha en `5432`. Puedes cambiar `POSTGRES_PORT` en `.env` si ese puerto está ocupado.

Esta guía describe el inventario. El clúster, la conmutación y su configuración están explicados en [el segundo paso](segundo-paso.md).

No se modifica el PostgreSQL instalado en WSL ni los contenedores de otros proyectos. El puerto del proyecto se publica solo en la interfaz local de WSL.

Mantén una terminal de Debian abierta durante las pruebas. Si se cierran todas las sesiones, WSL puede detener la distribución y sus contenedores. Al abrirla de nuevo, inicia el proyecto con `bash scripts/start.sh`.

## Modelo y permisos

`producto` guarda un código único, nombre, precio en COP y existencias. Todo producto nuevo empieza con cero unidades. `movimiento` registra las entradas y ventas de cada producto, su cantidad, fecha y una observación opcional.

Las existencias deben coincidir con la suma de entradas menos ventas. Por eso `inventario_app` puede consultar ambas tablas y registrar productos, pero no editar existencias, borrar productos ni escribir directamente en el historial. Los cambios de cantidades pasan por `registrar_movimiento`.

La función usa `SELECT ... FOR UPDATE` para bloquear el producto mientras valida y registra el movimiento. Dos ventas sobre el mismo producto se procesan una después de otra: la segunda ve las existencias que dejó la primera. La actualización y el historial se confirman juntos o se revierten juntos.

La función tiene `SECURITY DEFINER`: ejecuta esa operación concreta con los permisos de su propietario. Usa nombres de tabla explícitos y una ruta de búsqueda fija; los usuarios normales no pueden crear objetos en `public`. El administrador sigue pudiendo modificar todo y debe reservarse para mantenimiento.

Los 15 productos y sus movimientos iniciales son datos ficticios de demostración, no información de una tienda real. Los tres originales se conservan y se añaden otros de papelería con ejemplos de ventas. Si un código ya existe, el seed no cambia sus datos ni añade movimientos a ese producto.

## Consultas y operaciones

Ejecuta estos comandos desde la raíz del repositorio en WSL, después de iniciar el servicio con los pasos del README.

Consultar el inventario:

```bash
bash scripts/psql.sh -c 'SELECT codigo, nombre, precio, existencias FROM producto ORDER BY codigo;'
```

Registrar un producto, que empieza sin existencias:

```bash
bash scripts/psql.sh -c "INSERT INTO producto (codigo, nombre, precio) VALUES ('CLI-001', 'Caja de clips', 3500) RETURNING *;"
```

Registrar diez unidades de ese producto y vender tres:

```bash
bash scripts/psql.sh -c "SELECT registrar_movimiento(id_producto, 'ENTRADA', 10, 'Compra de mercancía') FROM producto WHERE codigo = 'CLI-001';"
bash scripts/psql.sh -c "SELECT registrar_movimiento(id_producto, 'VENTA', 3, 'Venta de mostrador') FROM producto WHERE codigo = 'CLI-001';"
```

La función devuelve el identificador del movimiento. Si el producto no existe, la cantidad no es positiva o una venta supera las existencias, la operación falla. En los ejemplos que buscan por código, si ese código no existe, el `SELECT` no invoca la función ni registra movimientos; comprueba que se devuelva una fila.

Consultar el historial:

```bash
bash scripts/psql.sh -c 'SELECT m.id_movimiento, p.codigo, m.tipo, m.cantidad, m.fecha, m.observacion FROM movimiento m JOIN producto p USING (id_producto) ORDER BY m.id_movimiento;'
```

No repitas el `INSERT` del mismo código: la restricción de unicidad lo rechazará. Las entradas y ventas de los ejemplos sí son cambios reales en tu base local cada vez que los ejecutes.

## Pruebas

```bash
bash tests/run.sh
```

- `tests/inventario.sql`: registro y consulta de productos; entradas y ventas; cantidades, tipos y precios inválidos; productos inexistentes; permisos; reversión de una transacción; venta de todas las unidades. Sus datos se revierten al finalizar.
- `tests/concurrencia.sh`: inicia una venta de cuatro unidades sobre un producto con cinco, mantiene el bloqueo y lanza otra venta de cuatro desde otra conexión. Solo debe aceptarse la primera; el saldo final debe ser una unidad y el historial debe contener la entrada y una venta. El producto de prueba se elimina al terminar.
- `tests/replicacion.sh`: comprueba los seeds, la copia de los datos, el modo de solo lectura y la recuperación tras detener el respaldo. Se explica en el segundo paso.

Las secuencias pueden avanzar aunque una transacción se revierta. Los saltos en los identificadores son normales; no significan que haya movimientos perdidos.

La persistencia y la recuperación se comprueban en `tests/replicacion.sh`, que detiene y reinicia el nodo que actúa como respaldo. Para una prueba de caída del líder, usa `tests/failover.sh`; esa prueba cambia el rol de los nodos y está documentada en el segundo paso.

## Inicialización y credenciales

En el clúster Patroni, `post_bootstrap` ejecuta `01_schema.sql`, `02_functions.sql`, `03_seed.sql` y `05_monitor.sql` una sola vez, cuando se crea el clúster. `scripts/start.sh` no vuelve a ejecutar esos archivos sobre un volumen existente. `03_seed.sql` es idempotente y se puede reaplicar manualmente si hace falta, porque omite los códigos que ya existen.

Si falla la inicialización, revisa `docker compose logs postgres-nodo1 postgres-nodo2` antes de intentar reiniciar. Un volumen parcialmente inicializado no se repara solo al volver a arrancar. No borres el volumen sin confirmar que puedes perder su contenido.

`POSTGRES_PASSWORD` se usa para `inventario_admin` y para el usuario local `postgres`; `INVENTARIO_PASSWORD`, para `inventario_app`; `REPLICATION_PASSWORD`, para `replicador`; `MONITOR_PASSWORD`, para el usuario de solo lectura `monitor`, con `SELECT` sobre `producto` y `movimiento`. `GRAFANA_ADMIN_PASSWORD` es la contraseña inicial de Grafana. No configures `POSTGRES_USER=inventario_app`. Las contraseñas se usan al crear el clúster: editarlas en `.env` no las cambia dentro de una base existente. El archivo `.env` y las skills locales del asistente no se versionan.

## Validación realizada

- **PASS, inventario:** `bash tests/run.sh` completó las pruebas funcionales, de permisos, reversión y ventas concurrentes.
- **PASS, persistencia:** se creó un producto y una entrada, se recreó el contenedor con el mismo volumen y se compararon las huellas de todas las filas de productos y movimientos antes y después. Coincidieron. El producto de prueba se eliminó al terminar.
- **PASS, conexión y autenticación:** el `psql` instalado en WSL accedió como `inventario_app` por `5433`; una contraseña incorrecta fue rechazada. Compose también rechazó la configuración con contraseñas vacías.
- **PASS, aislamiento:** el PostgreSQL instalado en WSL continuó activo en `5432`.
- **PASS, archivos locales:** Git ignora `.env`, `.agents/` y `skills-lock.json`; las credenciales generadas no aparecen en los archivos versionables.
- **PASS, textos y comentarios:** no se añadieron afirmaciones de disponibilidad o rendimiento sin medir; el README distingue lo implementado de lo pendiente y los datos iniciales están identificados como demostración. La única interfaz gráfica es el dashboard de Grafana; no se creó una aplicación propia.
