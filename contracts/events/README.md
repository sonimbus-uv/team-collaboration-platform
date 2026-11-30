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

| Evento | Productor | Consumidores | Estado |
|---|---|---|---|
| [`session.revoked` v1](session.revoked.md) | Auth | Core, Files | Diseño #35; implementación e integración pendientes |
| `user.updated` | Auth | Core, Files, Reports | Por definir |
| `message.created` | Core | Reports | Por definir |
| `task.updated` | Core | Reports | Por definir |
| `member.joined` | Core | Reports | Por definir |

Ver las reglas en [`contracts/README.md`](../README.md).
