# message.created v1 para RabbitMQ

Productor: Core. Consumidor: Reports. Exchange: `sonimbus.events`. Clave de ruteo:
`message.created`. El [esquema JSON](message.created.amqp.v1.schema.json)
describe el evento entre servicios. El [evento de WebSocket](message.created.md)
tiene un contrato independiente.

```json
{
  "type": "message.created",
  "version": 1,
  "event_id": "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa",
  "payload": {
    "message_id": "bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb",
    "group_id": "cccccccc-cccc-4ccc-8ccc-cccccccccccc",
    "author_id": "dddddddd-dddd-4ddd-8ddd-dddddddddddd",
    "occurred_at": "2026-11-25T06:00:00Z"
  }
}
```

Core usa el UUID del mensaje como `event_id` y lo mantiene en cada reintento
de publicación. `author_id` permite atribuir participación. Reports acepta
envelopes anteriores sin autor para el conteo global. `occurred_at` es el instante de
creación confirmado por Core en UTC, con precisión de hasta microsegundos.
La entrega puede ocurrir después de otras creaciones con fechas posteriores.
El contrato no transporta contenido del mensaje.

Reports guarda el identificador del evento como clave de deduplicación y
confirma las entregas tras el commit, incluido el resultado duplicado.
Los eventos anteriores al inicio declarado se descartan sin contribuir
al agregado. Antes de registrar el inicio, la entrega debe conservarse
pendiente para reintento. Core guarda la entrada de la outbox antes de la
escritura condicional del mensaje. El publicador verifica que el mensaje
exista y conserva la entrada hasta la confirmación de RabbitMQ. La cola
durable `reports.messages.v1` enruta los
eventos inválidos a `reports.messages.failed`.
