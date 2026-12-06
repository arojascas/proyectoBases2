# Proyecto Bases de Datos II

Sistema de inventario para una tienda pequeña, con dos nodos PostgreSQL en Docker, replicación, conmutación automática ante fallos y monitoreo con Prometheus y Grafana.

## Objetivo

Implementar la opción B del proyecto final: demostrar que el sistema puede continuar operando cuando se apaga uno de los servidores de base de datos.

## Funcionalidades previstas

- Registrar y consultar productos, precios y existencias.
- Registrar entradas de mercancía y ventas sin permitir existencias negativas.
- Mantener un historial de movimientos.
- Actualizar las existencias y registrar cada movimiento dentro de una misma transacción.

## Arquitectura prevista

- **PostgreSQL principal:** recibe las consultas y escrituras del inventario.
- **PostgreSQL de respaldo:** mantiene una copia mediante replicación física.
- **Monitor de conmutación:** detecta fallos, verifica que el antiguo principal esté detenido antes de promover el respaldo y permite reconectar al nuevo principal.
- **Exportadores de PostgreSQL:** exponen las métricas de los nodos.
- **Prometheus:** recopila y almacena las métricas.
- **Grafana:** muestra disponibilidad, roles, conexiones, transacciones y estado de replicación.

Se utilizarán dos contenedores de base de datos y contenedores adicionales de monitoreo. La implementación del monitor y la reconexión del cliente está pendiente de definir. La base del proyecto será PostgreSQL, SQL y PL/pgSQL; Docker y las herramientas de monitoreo complementarán lo visto en clase.

## Estructura

```text
proyectoBases2/
├── database/
│   ├── init/                       # Tablas, datos y operaciones de inventario
│   └── replication/                # Configuración de los nodos y replicación
├── monitoring/
│   ├── exporters/                  # Configuración de exportadores
│   ├── prometheus/                 # Recopilación de métricas
│   └── grafana/
│       ├── dashboards/             # Paneles
│       └── provisioning/           # Fuentes de datos y carga de paneles
├── scripts/                       # Inicio, conmutación y recuperación
├── tests/                         # Pruebas de inventario, replicación y fallos
└── docs/                          # Arquitectura e instrucciones de uso
```

## Prueba prevista

Registrar un producto, comprobar su replicación, apagar el principal, verificar la promoción automática del respaldo y registrar una venta en el nuevo principal. Observar los cambios en Grafana y verificar las existencias finales.

## Alcance y límites

- La conmutación tendrá una interrupción breve mientras se detecta el fallo y se reconecta el cliente.
- Con replicación asíncrona podrían perderse cambios que todavía no hayan llegado al respaldo.
- Si no se puede asegurar que el antiguo principal dejó de escribir, no se deberá promover automáticamente otro nodo, para evitar dos principales activos.
- La reincorporación del nodo que falló será manual.
- Ambos nodos en un mismo computador simulan fallos de contenedores; no protegen frente a la caída del computador completo.

## Estado actual

Estructura inicial y alcance documentado. Aún no están implementados el esquema SQL, Docker Compose, la replicación, la conmutación ni los paneles; por ahora no hay servicios ejecutables.
