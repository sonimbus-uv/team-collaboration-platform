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
- [Evento `message.created` para RabbitMQ](../../contracts/events/message.created.amqp.md).

## Estado

El primer corte del CU-29 incluye deduplicación transaccional y conteo diario
por grupo. La consulta HTTP requiere configurar Auth y Core. La ingesta consume el evento
`message.created` y los eventos de tareas de Core mediante RabbitMQ.
Los tres reportes se exportan en PDF o CSV desde la misma consulta que
recibió el cliente.

Para participación se cuentan mensajes, creaciones de tareas y cambios de
estado. Cada acción se atribuye a quien la realizó y se conserva en el
histórico si esa persona deja el grupo. El reporte de tareas muestra el
estado al cierre del periodo, incluyendo las tareas creadas antes y las
completadas que sigan vigentes. Las tareas eliminadas o archivadas al
cierre se excluyen. Core registra una instantánea inicial por grupo y
guarda los cambios de tareas junto con la operación que los generó.
RabbitMQ puede reentregar eventos y Reports deduplica por identificador.

Consulta el [contrato de participación y tareas](../../contracts/reports/task-activity.md)
y la [exportación de mensajes](../../contracts/reports/message-activity.md#exportación-de-la-consulta).
Las copias para exportar vencen a los 15 minutos. Para mensajes, configura el mismo
`REPORTS_EXPORT_SECRET` de al menos 32 bytes en todas las réplicas y
reinicios que deban aceptar copias ya emitidas. En local, si se omite, el
servicio genera una clave para ese arranque.

## Arranque local

### Con Docker Compose

Desde `infrastructure`, con `.env` configurado, construye la imagen local y arranca Reports:

```sh
docker compose up -d --build --wait reports
curl -fsS http://127.0.0.1:3004/health
```

Compose espera a que `postgres-init` aprovisione el esquema, aplica las
migraciones con la release y arranca el servidor. `REPORTS_HTTP_PORT` en
`infrastructure/.env` cambia el puerto publicado en el host.

Para enrutar las consultas desde el gateway público y la autorización de
Reports desde el gateway privado, combina los overlays de Auth y Reports:

```sh
docker compose -f compose.yaml -f compose.auth-tls.yaml -f compose.auth.yaml \
  -f compose.reports-gateway.yaml -f compose.reports-internal.yaml \
  up -d --build --wait auth core reports nginx
```

El overlay de Reports configura la conexión de Core con RabbitMQ.
`CORE_REPORTS_AMQP_URL` permite sobreescribirla. Si Core se ejecuta fuera de
Compose, aplica `database/scylla/005_reports_message_outbox.cql` antes de
activar el publicador y usa el puerto local `RABBITMQ_PORT`.

El Compose compartido aprovisiona la topología con `rabbitmq-init`. Define
`RABBITMQ_REPORTS_PASSWORD` para que el inicializador cree la credencial de
consumo de Reports. `REPORTS_AMQP_URL` permite sobreescribir su conexión.

### Con Mix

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

## Autorización entre servicios

| Servicio | Configuración |
| --- | --- |
| Auth | Habilitar `reports` en el documento de credenciales con `sessions:check` y emitir el JWT con audiencia `sonimbus-reports`. Reports usa las entradas privadas de Nginx en `8444` y `8445`. |
| Core | Escucha en `3442` en la red privada `reports_core_gateway`. `CORE_REPORTS_GATEWAY_IP` identifica a Nginx y `CORE_REPORTS_TOKEN_HASH_FILE` contiene el SHA-256 hexadecimal de la credencial de Reports. |
| Reports, para Auth | Definir `REPORTS_AUTH_INTERNAL_URL`, `REPORTS_AUTH_JWKS_URL`, `REPORTS_AUTH_JWT_ISSUER` y `REPORTS_AUTH_SERVICE_TOKEN_FILE`. Si Auth o el JWKS usan una CA propia, `REPORTS_AUTH_CA_FILE` apunta al PEM que reúne las CA necesarias para las dos conexiones. |
| Reports, para Core | `REPORTS_CORE_INTERNAL_URL` apunta al origen HTTPS privado de Nginx, `https://auth-gateway:8448` en Compose. `REPORTS_CORE_SERVICE_TOKEN_FILE` contiene la credencial y `REPORTS_CORE_CA_FILE` indica la CA del gateway. |

El overlay usa la PKI de Auth y monta como solo lectura `REPORTS_AUTH_TOKEN_FILE`,
`REPORTS_CORE_TOKEN_FILE` y `CORE_REPORTS_TOKEN_HASH_FILE`. Las dos credenciales
son independientes y usan el formato `svc_` seguido de 32 bytes aleatorios en
base64url sin relleno. Los archivos de las credenciales deben ser legibles por
el UID `65534` de Reports, y el archivo del hash por el UID `10001` de Core.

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

En Compose, ejecuta la operación desde la release:

```sh
docker compose exec reports bin/sonimbus_reports eval \
  'SonimbusReports.Release.start_collection!("<instante-UTC-ISO-8601>")'
```

## Verificación

En el PostgreSQL de desarrollo, crea una base dedicada (por defecto
`sonimbus_reports_test`) con un usuario administrador y ejecuta en esa base
`CREATE SCHEMA reports AUTHORIZATION reports_service;`. Usa
`REPORTS_TEST_DB_NAME` si eliges otro nombre. Mantén la zona de pruebas
predeterminada.

```sh
mix lint
mix compile --warnings-as-errors
MIX_ENV=test mix ecto.migrate --prefix reports
mix test --cover
```

Las pruebas de persistencia usan PostgreSQL real en esa base. La prueba de
concurrencia usa dos conexiones y transacciones independientes con datos
propios. La ingesta y las respuestas de Auth y Core se simulan en las
pruebas, sin conectar RabbitMQ, Auth ni Core.

El workflow Reports ejecuta estos controles con PostgreSQL y exige un mínimo
del 70 % de cobertura de líneas del servicio. El informe HTML queda disponible
como artefacto de GitHub Actions.

`mix lint` verifica el formato y ejecuta Credo y Dialyzer. Puedes ejecutar
solo el análisis de tipos con `mix dialyzer`. La primera ejecución construye
la caché de tipos de Erlang, Elixir y las dependencias del servicio.

En HTTP, `x-request-id` permite correlacionar la respuesta con los logs de
Reports. Los errores de persistencia registran la operación, la clase de
excepción y la traza sin argumentos. La API devuelve el problema documentado
para la operación.
