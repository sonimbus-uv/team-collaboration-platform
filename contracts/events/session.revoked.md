# session.revoked v1

Refs #35. Auth guarda y publica el evento. Core y Files lo consumen mediante
colas independientes.
[JSON Schema](session.revoked.v1.schema.json), [ADR](../../docs/decisions/ADR-007-auth-sessions.md).
Envelope versionado según el catálogo, exchange topic `sonimbus.events`, routing
key `session.revoked`. `event_id` UUID estable para todos los reintentos;
`occurred_at` y `revoked_at` UTC del cambio confirmado, no del reintento.

```json
{
  "type": "session.revoked",
  "version": 1,
  "event_id": "44444444-4444-4444-8444-444444444444",
  "occurred_at": "2026-10-22T12:00:00Z",
  "payload": {
    "sid": "22222222-2222-4222-8222-222222222222",
    "account_id": "11111111-1111-4111-8111-111111111111",
    "client_type": "desktop",
    "reason": "logout",
    "revoked_at": "2026-10-22T12:00:00Z",
    "session_expires_at": "2026-11-10T12:00:00Z"
  }
}
```

Motivos exactamente compatibles con `sessions_revoke_reason_chk`: `logout`,
`superseded`, `expired`, `refresh_reuse`, `password_changed`, `admin`. Bloqueo,
suspensión o baja revocan sesiones como `admin`; no introducir nuevos motivos sin
evolucionar esquema/contrato. Expiración se rechaza por reloj aunque el job que
la marque y publique `expired` no haya corrido. No correo, contraseña, tokens ni hashes;
los UUID de cuenta/sesión son los identificadores mínimos del contrato.

## Producción y recuperación

Cada transición a revocada y su evento pendiente se guardan en una transacción
PostgreSQL. Debe abarcar logout, replay, reemplazo en `auth.open_session`, cambios
de contraseña, administración y limpieza. La persistencia mínima de outbox y la
adaptación de la función SQL están implementadas mediante migraciones nuevas en
fase 3. No publicar antes de commit.

Worker publica mensajes persistentes con publisher confirms y detección de
mensajes no enrutados; marca enviado solo tras confirmación y enrutamiento.
Fallo entre confirm y marcado puede duplicar: entrega al menos una vez, sin
orden global ni exactly-once. Reintentos propuestos con backoff 1–60 s y jitter,
sin descartar silenciosamente pendientes; alertar por edad/profundidad. RabbitMQ
indisponible no revierte revocación; consulta sigue autoritativa. AMQP con TLS
y verificación de servidor, usuarios/permisos mínimos separados de HTTP.

## Consumo, difusión y sockets

Colas durables de servicio enlazadas al routing key y DLQ. Validar versión,
esquema y límites de tamaño (propuesta 8 KiB) antes de aplicar. Ack manual tras
invalidación y entrega a un mecanismo recuperable de difusión local del servicio.
Versiones desconocidas/mensajes inválidos a DLQ con alerta, sin bucle infinito.
Errores transitorios reintentan con backoff acotado y recuperación de conexión.

Idempotencia por event_id y, además, por sid revocado: duplicados o eventos fuera
de orden nunca reactivan sesión. Instalar tombstone, invalidar microcaché y estado
de sockets, cerrar conexiones. Mantener barrera frente a consultas HTTP en vuelo
según [comprobación](../auth/internal-api.md). Dedupe y tombstones deben cubrir al
menos vida restante de sesión más margen operativo; no depender solo de timestamp.

Core propone cola durable `core.session-revoked.v1`, trabajadores recuperables y
Phoenix.PubSub para propagar invalidación a todos los nodos, sus caches y sockets.
Una cola con consumidores competidores entrega a uno de ellos, no a cada nodo.
PubSub no es durable: caída entre ack y difusión o partición puede perder la
aceleración; revalidación por deadlines de hasta 10 s conserva el límite de
autorización. Recuperación exige descartar positivos previos y recomprobar.
El mecanismo recuperable, orden ack/difusión y pruebas multinodo quedan por implementar.

Files consume `files.session-revoked.v1` y confirma el mensaje después de persistir
el SID en PostgreSQL. Las instancias comparten ese registro, que conserva el SID
hasta después de la expiración de la sesión. Antes de marcar una subida como
disponible, Files vuelve a consultar Auth y comprueba el registro local en la misma
transacción que el cambio de estado. Si detecta la revocación, responde `401` e
intenta eliminar el objeto y sus metadatos pendientes. La consulta a Auth cubre la
demora o indisponibilidad de RabbitMQ cuando la revocación ya fue confirmada antes
de esa consulta.

Una descarga cuya sesión ya fue autorizada puede terminar. Las solicitudes
posteriores de esa sesión se rechazan. El MVP sirve descargas completas por Files.
