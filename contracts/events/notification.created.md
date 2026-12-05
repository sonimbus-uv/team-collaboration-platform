# `notification.created` v1 (Core)

Aviso de que hay una notificación nueva para el usuario (CU-31 paso 3). Se
entrega por el tema personal [`user:<user_id>`](user.topic.md) del destinatario.
La notificación ya está guardada: si el usuario no estaba conectado, la
encuentra al abrir la bandeja (`GET /api/v1/me/notifications`, CU-31 FA-01).

## Evento

```json
{
  "type": "notification.created",
  "version": 1,
  "payload": {
    "id": "5d0c9a52-7e7b-4f26-9c3e-1f2a3b4c5d6e",
    "type": "task.assigned",
    "group_id": "4f1d1d4e-7a7a-4c7f-9d54-5a5a0b1f6a10",
    "payload": {
      "task_id": "7c1f2a3b-9d4e-4a51-8b62-0e3d4c5b6a70"
    },
    "read_at": null,
    "created_at": "2026-12-01T15:30:00Z"
  }
}
```

| Campo | Significado |
|---|---|
| `id` | Notificación |
| `type` | `message.reply`, `task.assigned`, `role.changed`, `moderation.applied` o `voice.activity` |
| `group_id` | Grupo relacionado o `null` |
| `payload` | Referencias (ids) al elemento relacionado; no copia su contenido |
| `read_at` | Siempre `null` al crearse |
| `created_at` | Instante de creación (UTC) |

## Destinatarios y `payload` por tipo

Nadie recibe una notificación por su propia acción.

| `type` | Destinatario | `payload` |
|---|---|---|
| `message.reply` | Autor del mensaje respondido, si sigue con acceso al canal | `channel_id`, `message_id` (la respuesta), `reply_to` (el original) |
| `task.assigned` | Nuevo asignado de la tarea, si cambió | `project_id`, `task_id` |
| `role.changed` | Miembro cuyo rol cambió | `actor_id`, `role`, `previous_role` |
| `moderation.applied` | Miembro expulsado o vetado, o autor del mensaje eliminado por moderación | `action` (`expel`, `ban` o `delete_message`); `moderation_action_id` en expulsión y veto; `channel_id` y `message_id` al eliminar un mensaje |
| `voice.activity` | Miembros con acceso al canal de voz, cuando entra el primer participante a una sala vacía | `channel_id`, `user_id` (quien entró) |

El cliente suma uno a su contador de no leídas y, si la bandeja está abierta,
la inserta arriba. El contador autoritativo es `unread_count` de la bandeja.
