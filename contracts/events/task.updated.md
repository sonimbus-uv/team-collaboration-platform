# `task.updated` v1 (Core)

Aviso de que una tarea cambió (CU-26 FA-01, CU-27, CU-28). Se entrega por el tema personal [`user:<user_id>`](user.topic.md) de
cada miembro del grupo del proyecto. La notificación persistida (CU-31) es un
contrato aparte.

## Evento

```json
{
  "type": "task.updated",
  "version": 1,
  "payload": {
    "id": "7c1f2a3b-9d4e-4a51-8b62-0e3d4c5b6a70",
    "project_id": "2b8e5f10-6c3a-4d77-9f21-5a4b3c2d1e00",
    "group_id": "4f1d1d4e-7a7a-4c7f-9d54-5a5a0b1f6a10",
    "title": "Diseñar la portada",
    "description": null,
    "due_date": "2026-12-05",
    "status": "pending",
    "assignee_id": null,
    "created_by": "9a0d2b1c-3f55-4d0e-8f0e-2b6f1c1d7a42",
    "version": 1,
    "status_changed_at": null
  }
}
```

| Campo | Significado |
|---|---|
| `id` | Tarea |
| `project_id` | Proyecto de la tarea |
| `group_id` | Grupo del proyecto |
| `title`, `description`, `due_date` | Datos vigentes |
| `status` | `pending`, `in_progress` o `done` |
| `assignee_id` | Responsable o `null` |
| `created_by` | Quien la creó |
| `version` | Versión vigente (empieza en 1 y sube con cada cambio) |
| `status_changed_at` | Último cambio de estado o `null` |

Core lo emite una vez confirmado el cambio (modificación, asignación o cambio de estado). El payload es la tarea completa con su `version` nueva. Un cliente que tiene una versión menor reemplaza la suya; si tenía cambios sin enviar, su siguiente `PATCH` recibirá `/problems/version-conflict`.

## Por RabbitMQ

Core también publica `task.updated` para Reports en el exchange `sonimbus.events`, con la clave de ruteo `task.updated` y el [sobre de eventos entre servicios](README.md#sobre-de-eventos-entre-servicios-d-25). El `payload` es el mismo de este documento. Se escribe en `outbox_events` en la misma transacción que el cambio de la tarea (D-21). El consumidor deduplica por `event_id` y descarta una `version` menor o igual a la que ya tiene.
