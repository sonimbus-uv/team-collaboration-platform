# message.created v1 para RabbitMQ

Propuesta pendiente de acuerdo con Core para CU-29. Productor previsto: Core.
Consumidor previsto: Reports. Exchange: `sonimbus.events`. Clave de ruteo:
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
    "occurred_at": "2026-11-25T06:00:00Z"
  }
}
```

Core debe emitir un evento por mensaje creado y mantener su `event_id` en
cada reintento de publicación y reentrega. `occurred_at` es el instante de
creación confirmado por Core en UTC, con precisión de hasta microsegundos.
La entrega puede ocurrir después de otras creaciones con fechas posteriores.
El contrato no transporta contenido del mensaje.

Reports guarda los identificadores y el instante UTC. El identificador del
evento es la clave de deduplicación. Al conectar RabbitMQ, el consumidor
confirmará las entregas tras el commit, incluido el resultado duplicado.
Los eventos anteriores al inicio declarado se descartan sin contribuir
al agregado. Antes de registrar el inicio, la entrega debe conservarse
pendiente para reintento. Quedan por acordar la publicación confiable desde
Core, la cola durable, el tratamiento de fallos y el inicio garantizado.
