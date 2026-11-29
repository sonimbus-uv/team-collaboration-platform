# Report Service

**Responsable principal:** `@roluva`

## Responsabilidad

Reportes básicos de actividad de un grupo para su administrador (CU-29) y su exportación a PDF o CSV (CU-30, prioridad baja):

- mensajes por periodo;
- participación por miembro;
- tareas por estado.

Reports construye y guarda sus propios agregados en PostgreSQL. La fuente
prevista son eventos de RabbitMQ. Cada servicio conserva acceso a su propio
esquema.

## Stack

- Elixir 1.20.3 y Erlang/OTP 29.1.2 según [`.tool-versions`](../../.tool-versions).
- Phoenix 1.8.17, Bandit 1.15.0, Ecto 3.14.3, Ecto SQL 3.14.0 y Tzdata 1.2.2 según [`mix.lock`](mix.lock).
- PostgreSQL 17, esquema `reports` y usuario `reports_service` (D-13).
- Broadway con RabbitMQ previsto para la integración (D-04).

## Requisitos

- RF-REP-01, RF-REP-02.
- RNF-DIS-01: si este servicio falla, el resto del sistema sigue operando.
- RNF-SEG-03: solo el administrador del grupo consulta sus reportes; se verifica con `checkAccess` de Core.
- El reporte de mensajes admite de 1 a 31 días calendario inclusivos.

Ver la trazabilidad completa en [`docs/requirements/`](../../docs/requirements/README.md#report-service).

## Fuera de alcance

- Decidir roles y permisos: pertenece a Core.
- Guardar mensajes o tareas originales: solo agregados.

## Contratos

- [OpenAPI de Reports](../../contracts/openapi/reports.yaml).
- [Cobertura, autorización e integraciones pendientes](../../contracts/reports/message-activity.md).
- [Propuesta de evento `message.created` para RabbitMQ](../../contracts/events/message.created.amqp.md).

## Estado

Implementado el primer corte del CU-29 con ingesta directa de eventos de
prueba, deduplicación transaccional y conteo diario por grupo. La consulta
HTTP requiere autorización de Auth y Core; mientras sus adaptadores estén
pendientes, rechaza la operación. La participación, los estados de tareas
y la exportación corresponden a entregas posteriores.

## Arranque local

Desde `/vagrant/infrastructure`, con `.env` configurado, inicia `postgres`
y ejecuta el aprovisionamiento de esquemas:

```sh
docker compose up -d --wait postgres
docker compose run --rm postgres-init
```

Desde `/vagrant/services/reports`, exporta `REPORTS_DB_PASSWORD` con el mismo
valor de `infrastructure/.env`. Ejecuta:

```sh
mix deps.get
mix ecto.migrate --prefix reports
mix phx.server
```

En otra terminal dentro de la VM, `curl -fsS http://127.0.0.1:3004/health`
devuelve `{"status":"ok"}` si el proceso HTTP responde. El puerto de escucha
local se configura con `REPORTS_HTTP_PORT`. La conexión a PostgreSQL usa
`REPORTS_DB_HOST`, `REPORTS_DB_PORT`, `REPORTS_DB_NAME` y `REPORTS_DB_USER`
para sobreescribir los valores `localhost`, `5432`, `team_collaboration` y
`reports_service`. `REPORTS_TIME_ZONE` selecciona una zona de la base IANA
incluida en Tzdata y su valor inicial es `America/Mexico_City`.

Si el montaje de Vagrant impide renombrar directorios al descargar dependencias,
exporta `MIX_DEPS_PATH=/tmp/sonimbus-reports-deps` y
`MIX_BUILD_PATH=/tmp/sonimbus-reports-build` antes de ejecutar Mix.

## Registro de cobertura

Al conectar datos reales, registra una sola vez el instante UTC desde el
cual el canal de eventos garantice la recopilación:

```sh
mix reports.start_collection '<instante-UTC-ISO-8601>'
```

El comando deja el instante y la zona persistidos. Antes de registrarlo la
consulta describe todos los días como sin cobertura. El comando se usa
después de verificar la publicación y el encolado durables. Los tests
registran su propio inicio en una base aislada.

## Verificación

En el PostgreSQL de desarrollo, crea una base dedicada (por defecto
`sonimbus_reports_test`) con un usuario administrador y ejecuta en esa base
`CREATE SCHEMA reports AUTHORIZATION reports_service;`. Usa
`REPORTS_TEST_DB_NAME` si eliges otro nombre. Mantén la zona de pruebas
predeterminada.

```sh
mix format --check-formatted
mix compile --warnings-as-errors
MIX_ENV=test mix ecto.migrate --prefix reports
mix test
```

Las pruebas de persistencia usan PostgreSQL real en esa base. La prueba de
concurrencia usa dos conexiones y transacciones independientes con datos
propios. La ingesta y las respuestas de Auth y Core se simulan en las
pruebas, sin conectar RabbitMQ, Auth ni Core.
