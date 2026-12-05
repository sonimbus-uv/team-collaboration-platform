# Contratos de eventos

Eventos WebSocket hacia los clientes y eventos entre servicios por RabbitMQ.

Formato de nombre: `<recurso>.<evento>` (por ejemplo, `message.created`). Cada evento declara su versión:

```json
{
  "type": "message.created",
  "version": 1,
  "payload": {}
}
```

## Eventos WebSocket hacia los clientes

| Evento | Productor | Estado |
|---|---|---|
| [`message.created` v1](message.created.md) | Core | Candidato; implementado en Core para la expo |
| [`message.updated` v1](message.updated.md) | Core | Candidato; edición por el autor |
| [`message.deleted` v1](message.deleted.md) | Core | Candidato; eliminación por el autor o por moderación |
| [`reaction.updated` v1](reaction.updated.md) | Core | Candidato; reacciones a mensajes |
| [`user:<user_id>` v1](user.topic.md) | Core | Candidato; tema personal, eventos concretos por caso de uso |
| [`voice:<channel_id>` v1](voice.presence.md) | Core | Candidato; participantes, micrófono y cámara con Phoenix Presence |
| [`member.role.changed` v1](member.role.changed.md) | Core | Candidato; por `user:<user_id>` |
| [`moderation.applied` v1](moderation.applied.md) | Core | Candidato; por `user:<user_id>` |
| [`notification.created` v1](notification.created.md) | Core | Candidato; por `user:<user_id>` |
| [`channel.updated` v1](channel.updated.md) | Core | Candidato; por `user:<user_id>` |
| [`channel.deleted` v1](channel.deleted.md) | Core | Candidato; por `user:<user_id>` |
| [`group.updated` v1](group.updated.md) | Core | Candidato; por `user:<user_id>` |
| [`group.archived` v1](group.archived.md) | Core | Candidato; por `user:<user_id>` |
| [`group.deleted` v1](group.deleted.md) | Core | Candidato; por `user:<user_id>` |
| [`member.left` v1](member.left.md) | Core | Candidato; por `user:<user_id>` |
| [`task.created` v1](task.created.md) | Core | Candidato; por `user:<user_id>` |
| [`task.updated` v1](task.updated.md) | Core | Candidato; por `user:<user_id>` |
| [`task.deleted` v1](task.deleted.md) | Core | Candidato; por `user:<user_id>` |

## Eventos entre servicios (RabbitMQ, D-04)

- *Exchange* `topic`: `sonimbus.events`. La clave de ruteo es el nombre del evento.
- Una cola durable por consumidor y una cola de mensajes fallidos.
- Cada evento se documenta aquí con: nombre, versión, productor, consumidores y esquema JSON del `payload`.

### Sobre de eventos entre servicios (D-25)

Todo evento por RabbitMQ lleva este sobre; el `payload` es propio de cada evento:

```json
{
  "type": "member.joined",
  "version": 1,
  "event_id": "0d6e2f90-1b7c-4c4a-8a63-7f1d2e3c4b50",
  "occurred_at": "2026-12-01T15:30:00Z",
  "correlation_id": null,
  "payload": {}
}
```

| Campo | Significado |
|---|---|
| `type` | Nombre del evento y clave de ruteo |
| `version` | Versión del contrato del evento |
| `event_id` | UUID estable en todos los reintentos; el consumidor deduplica con él (D-21) |
| `occurred_at` | Instante del cambio confirmado (UTC), no del reintento |
| `correlation_id` | UUID de la petición que originó el cambio, o `null` |
| `payload` | Datos del evento |

El [esquema de `session.revoked` v1](session.revoked.v1.schema.json) no admite `correlation_id` (`additionalProperties: false`), así que ese evento no lo lleva.

| Evento | Productor | Consumidores | Estado |
|---|---|---|---|
| [`session.revoked` v1](session.revoked.md) | Auth | Core, Files | Diseño #35; implementación e integración pendientes |
| [`user.updated` v1](user.updated.md) | Auth | Core, Files, Reports | Candidato; Auth aún no lo publica |
| [`message.created` v1](message.created.amqp.md) | Core | Reports | Publicación e ingesta implementadas |
| [`task.updated` v1](task.updated.md#por-rabbitmq) | Core | Consumidores del contrato de Core | Encolado en la outbox de Core. |
| [`task.reporting_updated` v1](../reports/task-activity.md) | Core | Reports | Consumidor implementado. Productor pendiente en Core. |
| [`task.reporting_baseline` v1](../reports/task-activity.md) | Core | Reports | Consumidor implementado. Instantánea inicial pendiente en Core. |
| [`member.joined` v1](member.joined.md) | Core | Reports | Candidato; sin publicador hasta tener RabbitMQ |

Ver las reglas en [`contracts/README.md`](../README.md).
