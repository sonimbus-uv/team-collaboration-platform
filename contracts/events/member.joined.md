# `member.joined` v1 (Core → Reports)

Aviso de que un usuario entró a un grupo con una invitación (CU-11). Productor
Core; consumidor Reports. Viaja por RabbitMQ con el
[sobre de eventos entre servicios](README.md#sobre-de-eventos-entre-servicios-d-25),
exchange `sonimbus.events` y clave de ruteo `member.joined`. No se entrega a los
clientes: ellos reciben la lista de miembros por la API REST.

## Evento

```json
{
  "type": "member.joined",
  "version": 1,
  "event_id": "0d6e2f90-1b7c-4c4a-8a63-7f1d2e3c4b50",
  "occurred_at": "2026-12-01T15:30:00Z",
  "correlation_id": null,
  "payload": {
    "group_id": "4f1d1d4e-7a7a-4c7f-9d54-5a5a0b1f6a10",
    "user_id": "9a0d2b1c-3f55-4d0e-8f0e-2b6f1c1d7a42",
    "role": "member",
    "joined_at": "2026-12-01T15:30:00Z"
  }
}
```

| Campo | Significado |
|---|---|
| `group_id` | Grupo al que entró |
| `user_id` | Usuario (`auth.accounts.id`) |
| `role` | Rol inicial; hoy siempre `member` |
| `joined_at` | Instante de la membresía (UTC) |

## Producción

Core escribe el evento en `outbox_events` en la misma transacción que crea la
membresía (D-21). Si la transacción se revierte, el evento no existe. El
publicador lo envía después con entrega al menos una vez, así que el consumidor
deduplica por `event_id`.
