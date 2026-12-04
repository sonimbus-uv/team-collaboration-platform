# `user.updated` v1 (Auth → Core, Files, Reports)

Aviso de que cambió un dato público de una cuenta (D-20). Productor Auth;
consumidores Core, Files y Reports. Viaja por RabbitMQ con el
[sobre de eventos entre servicios](README.md#sobre-de-eventos-entre-servicios-d-25),
exchange `sonimbus.events` y clave de ruteo `user.updated`.

## Evento

```json
{
  "type": "user.updated",
  "version": 1,
  "event_id": "5b0c8c1e-61a4-4f0e-9a52-3c8a7d1e2f40",
  "occurred_at": "2026-12-01T15:30:00Z",
  "correlation_id": null,
  "payload": {
    "user_id": "9a0d2b1c-3f55-4d0e-8f0e-2b6f1c1d7a42",
    "display_name": "Ana López",
    "avatar_id": null,
    "account_status": "active",
    "version": 3
  }
}
```

| Campo | Significado |
|---|---|
| `user_id` | Cuenta (`auth.accounts.id`) |
| `display_name` | Nombre visible vigente |
| `avatar_id` | Identificador del catálogo de Auth o `null` |
| `account_status` | `active`, `suspended` o `deleted` |
| `version` | Entero que sube con cada cambio de la cuenta; empieza en 1 |

## Reglas de consumo

- **Idempotencia.** El consumidor registra `event_id` en `processed_events` en la misma transacción que aplica el cambio y descarta el evento si ya estaba (D-21). Los registros se conservan 30 días (D-26).
- **Orden.** El evento solo se aplica si su `version` es mayor que la guardada para ese `user_id`; uno con versión igual o menor se confirma (`ack`) y se ignora. No hay orden global entre eventos.
- **Primer evento de Auth.** En Core, el perfil declarado con `PUT /api/v1/me/profile` tiene `version` 0 (D-29), así que el primer `user.updated` siempre lo reemplaza.
- **Mensajes inválidos.** Un evento con versión de contrato desconocida, esquema inválido o más de 8 KiB va a la cola de mensajes fallidos, sin reintento infinito.
- **Cola de Core.** Durable `core.user-updated.v1`, enlazada a `user.updated`, con su cola de mensajes fallidos (propuesta; el nombre sigue el patrón de D-28).

Auth registra el evento al guardar el perfil o cambiar el estado de una cuenta
con perfil. El overlay de eventos activa la publicación y la proyección de Core.
