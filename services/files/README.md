# File Service

**Responsable principal:** `@Maple-M136279841`

## Responsabilidad

Recepción, validación de tipo y tamaño, almacenamiento, vistas previas y entrega de archivos e imágenes compartidos en los canales (CU-23 y CU-24). Las subidas incompletas quedan en estado pendiente y se limpian periódicamente.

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

Para el MVP, el límite por archivo es de 25 MB (25 000 000 bytes). Se aceptan
PNG, JPEG, WebP, PDF, TXT, CSV, DOCX, XLSX, PPTX, ODT, ODS, ODP y ZIP.

## Pendiente de decidir

- Esquema de transporte y credenciales de servicio para `checkAccess`.
- Validar la transferencia de 50 MB de JavaFX a Elixir pasando por Nginx antes de decidir si se incorpora `Range`.

## Estado

Base OTP con Elixir 1.20.3 y Erlang/OTP 29.1.2 (ver [`.tool-versions`](../../.tool-versions)).
Incluye la tabla `files.attachments` y operaciones internas para escribir, leer y
eliminar objetos en MinIO. El metadato comienza en estado `pending` y admite
`ready`. Los UUID de canal y autor identifican recursos de otros servicios.
El borrador REST y las reglas de autorización están documentados. Quedan
pendientes la implementación HTTP y las integraciones con Auth y Core.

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
alias SonimbusFiles.Storage
key = "smoke/#{Ecto.UUID.generate()}"
:ok = Storage.put(key, "Sonimbus", "text/plain")
{:ok, "Sonimbus"} = Storage.get(key)
:ok = Storage.delete(key)
{:error, :not_found} = Storage.get(key)
```
