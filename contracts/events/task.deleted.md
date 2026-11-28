# `task.deleted` v1 (Core)

Aviso de que una tarea fue eliminada (CU-26 FA-02). Se entrega por el tema personal [`user:<user_id>`](user.topic.md) de
cada miembro del grupo del proyecto. La notificación persistida (CU-31) es un
contrato aparte.

## Evento

```json
{
  "type": "task.deleted",
  "version": 1,
  "payload": {
    "id": "7c1f2a3b-9d4e-4a51-8b62-0e3d4c5b6a70",
    "project_id": "2b8e5f10-6c3a-4d77-9f21-5a4b3c2d1e00",
    "group_id": "4f1d1d4e-7a7a-4c7f-9d54-5a5a0b1f6a10"
  }
}
```

| Campo | Significado |
|---|---|
| `id` | Tarea eliminada |
| `project_id` | Proyecto de la tarea |
| `group_id` | Grupo del proyecto |

Core lo emite una vez confirmada la eliminación (`DELETE /api/v1/tasks/{task_id}`). El cliente quita la tarea de su vista.
