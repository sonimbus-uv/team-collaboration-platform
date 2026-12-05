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

## Eventos entre servicios (RabbitMQ, D-04)

- *Exchange* `topic`: `sonimbus.events`. La clave de ruteo es el nombre del evento.
- Una cola durable por consumidor y una cola de mensajes fallidos.
- Cada evento se documenta aquí con: nombre, versión, productor, consumidores y esquema JSON del `payload`.

| Evento | Productor | Consumidores | Estado |
|---|---|---|---|
| [`session.revoked` v1](session.revoked.md) | Auth | Core, Files | Diseño #35; implementación e integración pendientes |
| `user.updated` | Auth | Core, Files, Reports | Por definir |
| [`message.created` v1](message.created.amqp.md) | Core | Reports | Publicación e ingesta implementadas |
| [`task.updated` v1](../reports/task-activity.md) | Core | Reports | Consumidor implementado. Productor pendiente en Core. |
| [`task.reporting_baseline` v1](../reports/task-activity.md) | Core | Reports | Consumidor implementado. Instantánea inicial pendiente en Core. |
| `member.joined` | Core | Reports | Por definir |

Ver las reglas en [`contracts/README.md`](../README.md).
