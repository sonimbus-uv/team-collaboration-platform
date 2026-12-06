# File Service

**Responsable principal:** `@Maple-M136279841`

## Responsabilidad

Recepción, validación de tipo y tamaño, almacenamiento y entrega de archivos e imágenes compartidos en los canales (CU-23 y CU-24). Las subidas incompletas quedan fuera de las descargas.

Ver la trazabilidad completa en [`docs/requirements/`](../../docs/requirements/README.md#file-service).

## Tecnologías

- Elixir (D-03).
- MinIO para el contenido de los archivos.
- PostgreSQL, esquema `files` con su propio usuario (D-13), para los metadatos: nombre, tipo, tamaño, autor, canal y estado.

## Fuera de alcance

- Decidir quién puede ver un archivo según grupos y canales: esa autorización pertenece a Core y se consulta con `checkAccess`.
- Publicar el mensaje asociado al archivo: lo hace Core.
- Fotos de perfil: se eligen de un paquete predefinido en los clientes (D-06) y no pasan por este servicio.

## Contratos

- Clientes de escritorio y móvil: [borrador REST en OpenAPI](../../contracts/openapi/files.yaml).
  Una subida multipart devuelve un `file_id` y una descarga devuelve el archivo completo.
- Consume: la comprobación de sesión de Auth y `checkAccess` de Core.
  [Contrato interno de autorización](../../contracts/files/authorization.md).
- Consume [`session.revoked`](../../contracts/events/session.revoked.md) por
  RabbitMQ. Una subida revocada durante la transferencia queda fuera de las
  descargas. Una descarga cuya sesión ya se autorizó puede terminar.

Para el MVP, el límite por archivo es de 25 MB (25 000 000 bytes). Se aceptan
PNG, JPEG, WebP, PDF, TXT, CSV, DOCX, XLSX, PPTX, ODT, ODS, ODP y ZIP.

## Pendiente de decidir

- Validar la transferencia de 50 MB de JavaFX a Elixir pasando por Nginx antes de decidir si se incorpora `Range`.

## Estado

Files implementa la subida y descarga REST, con metadatos en `files.attachments`
y contenido en MinIO. Consulta la sesión en Auth y el acceso al canal en Core
por entradas privadas de Nginx, según [D-32](../../docs/decisions/README.md#d-32-core-decide-el-acceso-a-los-archivos-por-https-privado-a-través-de-nginx).

## Imagen local en Vagrant

Prepara la PKI con `prepare-auth-pki.sh` para generar las hojas de `core-upstream`
y `files-upstream` con la CA de Auth. Configura `FILES_AUTH_TOKEN_FILE` con el archivo de la
credencial `files` emitida por Auth. Emite otro `svc_` a partir de 32 bytes
aleatorios codificados como base64url sin relleno para `FILES_CORE_TOKEN_FILE`.
Calcula el SHA-256 hexadecimal del token completo, sin el salto de línea, y
guárdalo en `CORE_FILES_TOKEN_HASH_FILE`. Los archivos deben estar fuera del
repositorio y ser legibles por el UID `10001` de sus respectivos contenedores.
Genera otra credencial `svc_` para `CORE_FILES_ATTACHMENT_TOKEN_FILE` y guarda
su hash en `FILES_ATTACHMENT_TOKEN_HASH_FILE`. Core usa esta credencial para
verificar el adjunto antes de publicar su mensaje.

Define `RABBITMQ_FILES_PASSWORD` con una contraseña aleatoria propia de Files.
Define `FILES_AMQP_URL` con el usuario `files_service`, esa contraseña y el
vhost `%2f`. En Vagrant el broker escucha en `rabbitmq:5672` dentro de Docker.
Usa un archivo de variables privado para esos valores y las credenciales de
eventos de Auth y Core. Carga esos valores y construye las imágenes locales
desde la VM:

```bash
cd /vagrant/infrastructure
docker compose --env-file .env \
  -f compose.yaml -f compose.auth-tls.yaml -f compose.auth.yaml \
  -f compose.auth-events.yaml -f compose.files.yaml -f compose.files-events.yaml \
  --profile broker --profile core --profile messaging --profile storage --profile files \
  up -d --build --wait auth core files nginx
```

Files se construye como `sonimbus-files:local` y aplica sus migraciones al
arrancar. Nginx publica las rutas de transferencia de archivos.
La consulta de permisos se sirve en el puerto privado `8446` y Core escucha
HTTPS en el puente dedicado, en el puerto `3444`.
Para validar un adjunto, Core usa el puerto privado `8447` y Nginx reenvía
la consulta al listener HTTPS de Files en el puerto `3445`.
La limpieza procesa cada diez minutos las subidas que llevan más de 24 horas
en estado pendiente.

El gateway de pruebas también publica las consultas de grupos y canales, el
listado de adjuntos y el WebSocket del chat que usa Android. Los clientes usan
la sesión de Auth para acceder a estas rutas. Core conserva en ScyllaDB el
mensaje publicado y comprueba esa referencia antes de mostrar un adjunto en el
listado del grupo.

El inicializador de RabbitMQ crea el usuario y concede lectura sobre
`files.session-revoked.v1`. En una VM que ya tenía el broker en marcha,
recrea `rabbitmq-init` con estos overlays para aplicar la configuración.
Files vuelve a consultar Auth antes de finalizar la subida incluso si RabbitMQ
está caído temporalmente.

## Desarrollo local

Dentro de la VM, arranca PostgreSQL y MinIO e inicializa el esquema y el bucket:

```bash
cd /vagrant/infrastructure
docker compose --profile storage up -d --wait postgres minio
docker compose run --rm postgres-init
docker compose --profile storage run --rm minio-init
```

Exporta en la terminal `FILES_DB_PASSWORD`, `MINIO_ROOT_USER` y
`MINIO_ROOT_PASSWORD` con sus valores de `infrastructure/.env`. Usa el valor
de `POSTGRES_DB` como `FILES_DB_NAME` si difiere de `team_collaboration`
(por ejemplo, `NimbusBox`). Los valores predeterminados de PostgreSQL y MinIO
son `localhost:5432` y `http://localhost:9000`. Puedes ajustarlos con
`FILES_DB_HOST`, `FILES_DB_PORT` y `FILES_S3_ENDPOINT`. Usa el mismo
`MINIO_BUCKET` que Compose si cambiaste el valor `sonimbus-files`.

```bash
cd /vagrant/services/files
export MIX_DEPS_PATH="$HOME/.cache/sonimbus-files/deps"
export MIX_BUILD_PATH="$HOME/.cache/sonimbus-files/build"
mix deps.get
mix ecto.migrate
iex -S mix
```

Prueba las operaciones internas desde IEx contra el bucket de desarrollo:

```elixir
alias SonimbusFiles.Integrations.Storage
key = "smoke/#{Ecto.UUID.generate()}"
:ok = Storage.put(key, "Sonimbus", "text/plain")
{:ok, "Sonimbus"} = Storage.get(key)
:ok = Storage.delete(key)
{:error, :not_found} = Storage.get(key)
```

## Revisión y análisis estático

Desde `services/files`, ejecuta:

```bash
mix deps.get
mix quality
```

`mix quality` verifica el formato, compila tratando los avisos del servicio
como errores y ejecuta `mix credo --strict`. Credo se instala para desarrollo
y pruebas. Para comprobar las transferencias y medir la cobertura, ejecuta
`mix test --cover` con
PostgreSQL migrado y MinIO disponibles, con las variables de desarrollo indicadas
arriba. Mix exige una cobertura global mínima del 70% y genera el detalle por
módulo en `cover/`.

En `lib/sonimbus_files/`, `http/` recibe las solicitudes y `attachments/`
coordina la subida, la descarga y la consulta de adjuntos. `auth/` verifica
la identidad y las sesiones. `persistence/` reúne el repositorio de Ecto, los
esquemas y las consultas a PostgreSQL. `integrations/` encapsula las llamadas
HTTP a Core y MinIO y la lectura de credenciales. `events/` procesa las
revocaciones de RabbitMQ y `workers/` ejecuta las limpiezas periódicas.

Para rastrear un fallo HTTP, busca el `x-request-id` de la respuesta en los
logs de Files. Cada fallo de dependencia registra la operación, la causa y,
si está disponible, el estado HTTP o el tipo y origen de la excepción. Los
fallos al aplicar una revocación incluyen el `event_id` validado. Las respuestas
de error conservan el contrato HTTP y los logs excluyen credenciales, cuerpos y
parámetros SQL.
