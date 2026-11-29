# `task.created` v1 (Core)

Aviso de que se creó una tarea (CU-26 paso 7). Se entrega por el tema personal [`user:<user_id>`](user.topic.md) de
cada miembro del grupo del proyecto. La notificación persistida (CU-31) es un
contrato aparte.

## Evento

```json
{
  "type": "task.created",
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

Core lo emite una vez confirmada la creación (`POST /api/v1/projects/{project_id}/tasks`). El payload es la tarea completa.
