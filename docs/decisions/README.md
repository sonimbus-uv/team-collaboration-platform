# Registro de decisiones

Decisiones técnicas vigentes de Sonimbus. Cada una tiene un identificador `D-NN` que puede citarse en issues, PR y documentos.

Una decisión que cambia la arquitectura, que tiene alternativas serias o que es costosa de revertir se desarrolla además como ADR en esta carpeta, con el formato de la sección 31 de [`STANDARD_DEVELOPMENT.md`](../STANDARD_DEVELOPMENT.md). Este registro es el índice: si una decisión y un ADR no coinciden, se corrige el que esté desactualizado en el mismo PR.

**Fuente:** documento de traspaso a codificación (etapa de especificación) y acuerdos del equipo posteriores.

## Decisiones vigentes

| ID | Decisión | Estado | Fecha | ADR |
|---|---|---|---|---|
| D-01 | La voz entra al MVP | Aceptada | 2026-10 | Pendiente |
| D-02 | Nginx como API Gateway; cada servicio valida el JWT | Aceptada | 2026-10 | Pendiente |
| D-03 | File Service en Elixir | Aceptada | 2026-10 | — |
| D-04 | RabbitMQ dentro del MVP | Aceptada | 2026-10 | Pendiente |
| D-05 | **ScyllaDB** para los mensajes | Aceptada (modificada el 2026-10-07) | 2026-10-07 | Pendiente |
| D-06 | El perfil de usuario vive en Auth Service | Aceptada | 2026-10 | — |
| D-07 | Tokens JWT firmados con EdDSA (Ed25519) | Aceptada | 2026-10 | — |
| D-08 | El orden de los mensajes lo asigna el servidor | Aceptada | 2026-10 | — |
| D-09 | Infraestructura en Docker Compose con volúmenes con nombre | Aceptada | 2026-09-17 | [ADR-006](ADR-006-vagrant-docker-compose.md) |
| D-10 | La laptop de Guillermo es el servidor de la expo | Aceptada | 2026-10 | — |
| D-11 | Contraseñas con Argon2id | Aceptada | 2026-10 | — |
| D-12 | Una sesión activa por tipo de cliente | Aceptada | 2026-10 | — |
| D-13 | PostgreSQL: una base de datos con un esquema y un usuario por servicio | Aceptada | 2026-10-07 | — |
| D-14 | Desarrollo en VM Vagrant; expo en Ubuntu nativo | Aceptada | 2026-10-07 | [ADR-006](ADR-006-vagrant-docker-compose.md) |
| D-15 | VoiceService (en Core) emite los tokens de LiveKit | Aceptada | 2026-10 | — |
| D-16 | Sesiones absolutas de 20 días, refresh rotativo y comprobación privada de sesión | Confirmada por solicitante; revisión del equipo pendiente | 2026-10-22 | [ADR-007](ADR-007-auth-sessions.md) |
| D-17 | Canales con rol mínimo (`min_role`) en lugar de listas de miembros | Aceptada | 2026-10-27 | [ADR-009](ADR-009-core-data-model.md) |
| D-18 | Roles fijos `member < moderator < admin` con permisos ajustables sobre un catálogo cerrado | Aceptada | 2026-10-27 | [ADR-009](ADR-009-core-data-model.md) |
| D-19 | Borrado lógico de grupos y canales (`deleted_at`) | Aceptada | 2026-10-27 | [ADR-009](ADR-009-core-data-model.md) |
| D-20 | `user.updated`: `user_id`, `display_name`, `avatar_id`, `account_status` y `version` | Aceptada | 2026-10-27 | [ADR-009](ADR-009-core-data-model.md) |
| D-21 | *Outbox* para publicar eventos e idempotencia para consumirlos | Aceptada | 2026-10-27 | [ADR-009](ADR-009-core-data-model.md) |
| D-22 | Valores concretos de Core: longitudes, páginas e invitaciones | Aceptada | 2026-10-27 | [ADR-009](ADR-009-core-data-model.md) |
| D-23 | Las notificaciones se conservan en PostgreSQL | Aceptada | 2026-10-27 | [ADR-009](ADR-009-core-data-model.md) |
| D-24 | Moderación: marca en ScyllaDB y auditoría en PostgreSQL | Aceptada | 2026-10-27 | [ADR-009](ADR-009-core-data-model.md) |
| D-25 | Sobre de eventos con `event_id`, `occurred_at` y `correlation_id` | Aceptada | 2026-10-27 | [ADR-009](ADR-009-core-data-model.md) |
| D-26 | `processed_events` se conserva 30 días | Aceptada | 2026-10-27 | [ADR-009](ADR-009-core-data-model.md) |
| D-27 | Core usa D-17 en adelante y un solo ADR | Aceptada | 2026-10-27 | [ADR-009](ADR-009-core-data-model.md) |
| D-28 | Usuario AMQP por servicio; AMQP y HTTP interno sin TLS hasta después de la expo (temporal) | Aceptada | 2026-10-27 | [ADR-009](ADR-009-core-data-model.md) |
| D-29 | Nombre visible declarado por el usuario con `PUT /api/v1/me/profile` (desviación temporal de D-20) | Aceptada | 2026-10-27 | [ADR-009](ADR-009-core-data-model.md) |
| D-30 | Core no consulta la sesión del JWT en Auth (desviación temporal de D-16) | Aceptada | 2026-10-27 | [ADR-009](ADR-009-core-data-model.md) |
| D-31 | La cámara entra al MVP; la pantalla compartida queda aparte | Propuesta; revisión del equipo pendiente | 2026-11-18 | — |
| D-32 | Files consulta `checkAccess` de Core por HTTPS privado a través de Nginx | Aprobada para el MVP | 2026-12-04 | — |

## Detalle

### D-01. La voz entra al MVP

La prueba de concepto de JavaFX con LiveKit autoalojado fue exitosa (riesgo R-01). La AR02 marcaba la voz como "condicionada"; esa condición queda resuelta y CU-22 pasa a ser parte del MVP.

- Escritorio: `webrtc-java` 0.18.0 y un fork del SDK comunitario `Trirrin/livekit-java-sdk` v0.1.4, aislado detrás de una interfaz propia (ver [`clients/desktop/livekit-sdk/`](../../clients/desktop/livekit-sdk/)).
- Móvil: SDK oficial de LiveKit para Flutter.
- Riesgo abierto: el SDK comunitario no es oficial y tiene defectos conocidos; el defecto 4 del fork debe resolverse antes de integrar la voz en la aplicación. Su causa ya está identificada (ver D-31).

### D-02. Nginx como API Gateway

Acordado con el profesor. La versión libre de Nginx no valida JWT, así que **cada servicio valida el token** con la clave pública que publica Auth Service. El gateway se encarga de TLS, enrutamiento REST, `upgrade` de WebSocket, `grpc_pass` (si se usa gRPC) y `limit_req`.

| Gateway | A favor | En contra |
|---|---|---|
| Nginx (elegido) | Maduro, conocido, WebSocket, `grpc_pass`, `limit_req` | Sin validación de JWT en la versión libre |
| Traefik | Descubrimiento automático en Docker, TLS automático | JWT solo con plugins o *forwardAuth* |
| Envoy | El mejor soporte de gRPC y JWT nativo | Configuración compleja |
| Kong | Plugins de JWT y límite de peticiones | Un componente más que operar |

### D-03. File Service en Elixir

Reduce el número de lenguajes del backend. Rust queda solo en Auth Service.

### D-04. RabbitMQ dentro del MVP

Difiere de RNF-INT-02 de la AR02, que lo dejaba opcional. Topología:

- Un *exchange* `topic` llamado `sonimbus.events`.
- Claves de ruteo con el formato `<recurso>.<evento>`: `message.created`, `task.updated`, `user.updated`, `member.joined`, etc.
- Una cola durable por consumidor y una cola de mensajes fallidos (*dead-letter queue*).
- *Publisher confirms* en los productores y *ack* manual en los consumidores.
- Bibliotecas: `Broadway` + `broadway_rabbitmq` para consumir y `AMQP` para publicar (Elixir); `lapin` (Rust).

El catálogo de eventos vive en [`contracts/events/`](../../contracts/events/).

### D-05. ScyllaDB para los mensajes

**Cambio del 2026-10-07.** El traspaso elegía Cassandra con ScyllaDB como alternativa; el equipo eligió ScyllaDB para el MVP.

- Motivo: el entorno tiene recursos limitados (RES-07) y la máquina de desarrollo tiene 6 GB. ScyllaDB corre con un núcleo y una memoria acotada (`--smp 1 --memory <N> --overprovisioned 1`), en lugar del *heap* de 1 GB o más de Cassandra.
- Compatibilidad: ScyllaDB usa el mismo CQL y funciona con el mismo driver (Xandra en Elixir), así que el diseño de tablas no cambia.
- Aplicado en `infrastructure/compose.yaml` (T-01): servicio `scylladb` en el perfil `messaging`, con `--smp 1 --memory 750M --reserve-memory 250M --overprovisioned 1` y un límite de contenedor de 1200m. Sin `--reserve-memory`, ScyllaDB aparta 1.5 GiB para el sistema y no arranca con menos de unos 2.4 GB de límite. Se volvió a comprobar el 2026-10-29 con la configuración que llegó a `main` en #47 (`2026.1.15`, `--memory 1G`, límite 1536M, sin `--reserve-memory`): falla con `insufficient physical memory`, así que se conserva esta configuración.

El diseño de las tablas está en [`docs/database/`](../database/).

### D-06. El perfil de usuario vive en Auth Service

Auth es dueño del nombre visible y de la foto de perfil. Los demás servicios mantienen una copia local de nombre y foto, actualizada con el evento `user.updated`.

La foto se elige de un **paquete predefinido** incluido en los clientes (CU-07): Auth solo guarda el identificador de la imagen y no depende del File Service.

### D-07. Tokens JWT firmados con EdDSA (Ed25519)

Auth firma; los demás servicios verifican con la clave pública. Hay que verificar el soporte de Ed25519 en `jsonwebtoken` (Rust) y en `Joken`/`JOSE` (Elixir) antes de cerrar el contrato.

### D-08. El orden de los mensajes lo asigna el servidor

Timeuuid por canal al almacenar. Las horas se guardan en UTC y cada cliente las muestra en su zona horaria local. El reloj del cliente nunca decide el orden.

### D-09. Infraestructura en Docker Compose

Todo el servidor, incluidas las bases de datos, corre en contenedores con volúmenes con nombre de Docker (no carpetas montadas). Ver [ADR-006](ADR-006-vagrant-docker-compose.md).

### D-10. La laptop de Guillermo es el servidor de la expo

ASUS TUF, 16 GB de RAM, Ubuntu nativo. La migración posterior a un VPS consiste en copiar el `compose`, el `.env` y los volúmenes. Ver [`docs/deployment/`](../deployment/).

### D-11. Contraseñas con Argon2id

Cumple RNF-SEG-01.

### D-12. Una sesión activa por tipo de cliente

RES-04: una en escritorio y una en móvil. Implementado en la migración inicial de Auth (`auth.open_session`: el último inicio de sesión gana).

### D-13. PostgreSQL: un esquema y un usuario por servicio

**Acordado el 2026-10-07.** En el MVP todos los servicios comparten una instancia y una base de datos de PostgreSQL. Cada servicio tiene su propio esquema (`auth`, `core`, `files`, `reports`) y su propio usuario, con permisos solo sobre su esquema. Ningún servicio lee el esquema de otro.

Coincide con la migración actual de Auth, que crea el esquema `auth`.

### D-14. Desarrollo en VM Vagrant; expo en Ubuntu nativo

- **Desarrollo:** cada integrante usa la VM de Vagrant (Ubuntu Server 24.04, 6 GB) descrita en [ADR-006](ADR-006-vagrant-docker-compose.md), con VirtualBox o libvirt (KVM) como proveedor. Es lo que ya existe en el repositorio.
- **Expo:** el servidor corre en Ubuntu nativo (D-10) con el mismo `compose.yaml`.
- Quien trabaje en Ubuntu nativo puede usar Docker directamente, pero el repositorio debe estar en ext4 (no NTFS) y Java 21 debe ser el JDK predeterminado.

### D-15. VoiceService emite los tokens de LiveKit

El plano de control de la voz vive en Core (VoiceService). Core verifica los permisos del miembro sobre el canal y genera el JWT de LiveKit con `Joken`, usando la clave y el secreto de la API de LiveKit. Los clientes nunca contienen el secreto.

### D-31. La cámara entra al MVP; la pantalla compartida queda aparte

La PoC de voz y video ([sonimbus-uv/poc-voice-javafx](https://github.com/sonimbus-uv/poc-voice-javafx), `REPORT.md`, actualizada el 2026-11-18) probó con el mismo servidor LiveKit y la misma pila del escritorio (`webrtc-java` 0.18.0 y el SDK comunitario) publicar la cámara (VP8, 640x480) y recibir y pintar video remoto en JavaFX, con interoperabilidad contra el cliente web oficial.

- **Dentro del MVP:** video de cámara en los canales de voz (RF-VOZ-03), junto con la voz de D-01. Una sola capa, sin simulcast.
- **Fuera del MVP, como trabajo aparte:** publicar la pantalla compartida. El SDK no la expone (`setScreenShareEnabled` está vacío) y la captura en Wayland falló en 50 de 50 pruebas. Recibirla sí funciona, pero no se compromete hasta que haya publicación.
- **Core (D-15):** el token de sala fija `canPublish`, `canSubscribe` y `canPublishSources` explícitos (micrófono y cámara) y caduca pronto. La PoC usó un token sin esos campos; no se verificó que una lista vacía permita la pantalla.
- **Escritorio:** el video entra por la misma interfaz propia de voz; solo su implementación depende del fork `livekit-sdk`.
- **Riesgo abierto, con causa identificada:** el cierre a veces aborta o se cuelga porque `PeerConnectionEngine.close()` del SDK se ejecuta dos veces a la vez. Un parche de esa clase dio 0 de 60 abortos con video frente a 4 de 30 sin él, y 0 de 6 frente a 3 de 6 en sesiones largas de audio (p = 0,09, no concluyente). Debe confirmarse con más muestra y con sesiones largas con video antes de dar el video por integrado.
- **No probado:** red real, NAT/TURN y TLS; Windows y macOS; más de dos participantes con video; CPU y memoria de la ventana recibiendo video.

Sustituye la exclusión de «videollamadas» de `docs/requirements/README.md` para el video de cámara.

### D-32. Core decide el acceso a los archivos por HTTPS privado a través de Nginx

File Service guarda el contenido y los metadatos; quién puede subir o ver un archivo lo decide Core, porque solo Core conoce grupos, roles y canales (D-13, D-17). Files consulta a Core antes de aceptar una subida y antes de entregar un archivo.

- **Consulta:** `GET /internal/v1/channels/{channel_id}/access?user_id=<uuid>&action=read|write`, contrato en [`core-internal.yaml`](../../contracts/openapi/core-internal.yaml). Responde `{"data": {"allowed": bool, "group_id": uuid, "role": role}}`; sin acceso, `allowed` es `false` sin indicar el motivo (el canal no existe, es de voz, el usuario no es miembro o su rol no alcanza `min_role`).
- **Criterio:** el usuario es miembro del grupo vigente con un rol igual o superior a `min_role` del canal (D-17) y el canal es de texto y está vigente (D-19). `write` exige además que el grupo no esté archivado (CU-23). Un mensaje eliminado deja de servir su `file_id` (D-24).
- **Transporte:** Files utiliza la entrada privada `https://auth-gateway:8446`. Nginx verifica el certificado de `core-upstream` al reenviar la consulta al listener HTTPS privado de Core. El gateway público conserva sus rutas para clientes.
- **Autenticación entre servicios:** `Authorization: Bearer svc_<secreto>` exclusivo de Files. Core comprueba la credencial y acepta conexiones al listener privado desde Nginx.
- **Mensajes:** `message.create` acepta un `file_id` opcional y, solo con él, un `content` vacío (CU-23 paso 4). Core solicita a Files la validación del adjunto por HTTPS privado y verifica el mensaje al listar los archivos compartidos. [Contrato de autorización](../../contracts/files/authorization.md).
- **Alcance:** la decisión cubre Files y reutiliza el patrón de comunicación privada de Auth. La integración de Reports tendrá su propia credencial y permisos cuando se habilite.

### Report Service usa Elixir sobre Erlang/OTP

Phoenix sirve la API, Ecto persiste los agregados en el esquema PostgreSQL
`reports` y Broadway queda previsto para el consumidor RabbitMQ. El reporte
de mensajes del CU-29 acepta de 1 a 31 días calendario inclusivos.
La zona inicial es `America/Mexico_City` y es configurable por servicio.
Ver [Report Service](../../services/reports/README.md).

## Decisiones pendientes

Se resuelven mediante issue o PoC y se agregan a la tabla anterior al cerrarse.

| Tema | Opciones o valores por definir | Responsable |
|---|---|---|
| Transferencia de archivos | gRPC con streaming frente a REST con subida por partes y `Range`. PoC: 50 MB por bloques, de JavaFX a Elixir pasando por Nginx | @Maple-M136279841 |
| Sesiones: pendientes de D-16 | Llavero no disponible; parámetros operativos propuestos; compromiso de claves; integración Files y PoC Rust–Elixir. Vigencias, rotación y persistencia ya definidas en ADR-007 | @tuzc0 y responsables consumidores |
| Google OAuth en escritorio | Propuesta: redirección a *loopback* con PKCE; credenciales en Google Cloud Console | @tuzc0 |
| Catálogo de eventos de RabbitMQ | Nombre, productor, consumidores y contenido de cada evento | Cada productor |
| Valores concretos | Longitud máxima de mensaje; tamaño y tipos de archivo; caducidad de códigos; política de contraseñas; intentos fallidos antes de bloquear; tamaño de página del historial; valores por defecto de invitaciones | Dueño de cada servicio |
