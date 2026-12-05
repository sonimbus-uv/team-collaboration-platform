# Mensajes por WebSocket v1 (Core)

Contrato candidato del tiempo real de mensajes de Core (CU-16, CU-17),
pendiente de revisión técnica. El historial va por REST
(`GET /api/v1/channels/{channel_id}/messages`, [`core.yaml`](../openapi/core.yaml)).

## Conexión

- WebSocket de Phoenix en `/socket/websocket` (serializador JSON v2 del
  cliente oficial de Phoenix).
- El access JWT de Auth ([perfil](../token-profile.md), con `sonimbus-core` en
  `aud`) va como `authToken` del cliente de Phoenix, que lo envía en
  `Sec-WebSocket-Protocol` y no en la URL. Se acepta también el parámetro
  `token`, que Core filtra de sus registros.
- Token ausente o inválido: la conexión se rechaza.
- `Origin`: los clientes nativos (JavaFX y Flutter) no lo envían y pasan.
  Si viene, por ejemplo desde un navegador, debe estar en la lista de Core
  (`CORE_WS_ALLOWED_ORIGINS`; por omisión, localhost en desarrollo y el host
  público en producción). Si no está, el *upgrade* responde 403.

## Tema `channel:<channel_id>`

Solo canales de texto. Unirse exige ser miembro del grupo con un rol igual o
superior a `min_role` (D-17). Respuesta de error de `join`:

| `reason` | Significado |
|---|---|
| `not_found` | El canal no existe, es de voz o el usuario no tiene acceso; no se distingue |
| `token_expired` | El access token ya venció; reconectar con uno nuevo |

Cuando vence el `exp` del token, Core envía `token.expired` (sin datos) y
cierra el canal. El cliente debe renovar el token y reconectar el socket.

## Cliente → servidor: `message.create`

```json
{
  "client_message_id": "8f0e7c52-3a59-4f7e-9d43-4a5b7a3c2e10",
  "content": "Hola, equipo",
  "reply_to": null,
  "file_id": null
}
```

| Campo | Regla |
|---|---|
| `client_message_id` | UUID que genera el cliente por mensaje; se reutiliza en cada reintento (RNF-CON-01) |
| `content` | 1–4000 caracteres (D-22); puede ir vacío solo si se envía `file_id` (CU-23 paso 4) |
| `reply_to` | Opcional: `id` de un mensaje del mismo canal (CU-17) |
| `file_id` | Opcional. UUID del archivo ya subido a Files (CU-23, D-32). Core solicita a Files que confirme que está listo y pertenece al autor y al canal. Un reintento con el mismo `client_message_id` devuelve el mensaje guardado con su `file_id` original. |

Respuesta `ok`: `{"message": Message}`. Un reintento con el mismo
`client_message_id` devuelve el mismo mensaje, con el mismo `id`, y no se
difunde otra vez.

Respuesta `error`: `{"type": "<tipo>"}` y, en `validation-error`, `errors`
por campo.

| `type` | Significado |
|---|---|
| `validation-error` | Campos inválidos |
| `not-found` | El usuario perdió el acceso al canal o el mensaje no existe |
| `group-archived` | El grupo está archivado (solo lectura) |
| `client-message-id-conflict` | Ese `client_message_id` ya se usó en otro canal |
| `invalid-attachment` | Files rechazó la asociación con el autor y el canal |
| `token-expired` | El access token venció |
| `messages-unavailable` | ScyllaDB no responde; reintentar con el mismo `client_message_id` |

## Cliente → servidor: `message.update` y `message.delete`

El autor (CU-19) y, para `message.delete`, quien modere (CU-15). Equivalen a `PATCH` y `DELETE` de
`/api/v1/channels/{channel_id}/messages/{message_id}`.

```json
{ "id": "0955f155-d37a-11f1-bf48-3f32a97dd8eb", "content": "Hola a todos" }
```

`message.update` lleva `id` y `content`; `message.delete` lleva `id` y, para
moderación, un `reason` opcional (CU-15 FA-01). Respuesta
`ok`: `{"message": Message}` para `message.update` y `{}` para `message.delete`.
Respuesta `error`: `{"type": "<tipo>"}`, con los tipos de `message.create` y
además `forbidden` (no es el autor).

## Cliente → servidor: `reaction.toggle`

```json
{ "message_id": "0955f155-d37a-11f1-bf48-3f32a97dd8eb", "emoji": "👍" }
```

Alterna la reacción del usuario (CU-18); equivale a `POST
/api/v1/channels/{channel_id}/messages/{message_id}/reactions`. Respuesta `ok`:
`{"emoji": "👍", "count": 3, "active": true}`. Respuesta `error`: `{"type":
"<tipo>"}`, con los tipos de `message.create` y además `message-deleted` (el
mensaje se eliminó).

## Servidor → clientes: `message.created` v1

Se difunde a todos los suscriptores del tema, incluido el autor, después de
guardar el mensaje.

```json
{
  "type": "message.created",
  "version": 1,
  "payload": {
    "id": "0955f155-d37a-11f1-bf48-3f32a97dd8eb",
    "channel_id": "c3349769-ec75-4913-9af0-d405da793293",
    "author_id": "11111111-1111-4111-8111-111111111111",
    "author": {
      "id": "11111111-1111-4111-8111-111111111111",
      "display_name": "Ana"
    },
    "client_message_id": "8f0e7c52-3a59-4f7e-9d43-4a5b7a3c2e10",
    "content": "Hola, equipo",
    "reply_to": null,
    "reply_preview": null,
    "file_id": null,
    "reactions": [],
    "created_at": "2026-10-29T15:04:05.123456Z",
    "edited_at": null,
    "deleted": false
  }
}
```

- `id` es un timeuuid que asigna Core y define el orden (D-08); `created_at`
  sale de él.
- Con `deleted = true`, `content` y `file_id` son `null` (D-24).
- `reactions` lista `{emoji, count, reacted_by_me}` por emoji; en `message.created` y
  `message.updated` llega con las reacciones vigentes del lector y los cambios
  posteriores llegan como [`reaction.updated`](reaction.updated.md).
- `reply_preview` es `null` si el mensaje no responde a otro. Si responde, lleva
  `{id, unavailable, author, content}` del original (primeros 100 caracteres);
  con el original eliminado, `{id, unavailable: true}` (CU-17 EX-01). La forma
  es la misma en el historial REST y en `message.updated`.
- `author.display_name` es el nombre del autor al enviar (`user_profiles`);
  es `null` si no tiene perfil o su cuenta está eliminada. Un cambio
  posterior de nombre no corrige los mensajes ya recibidos: el vigente está
  en `GET /api/v1/groups/{group_id}/members`. La respuesta de
  `message.create` y el historial REST usan la misma forma.
- Los clientes deduplican por `id` (el autor recibe la respuesta y la
  difusión).
