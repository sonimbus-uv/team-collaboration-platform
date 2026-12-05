# Autorización de File Service

Este contrato describe las comprobaciones de autorización de la
[API pública de File Service](../openapi/files.yaml).

## Identidad y sesión del usuario

File Service valida el JWT de acceso emitido por Auth según el
[perfil del token de acceso](../auth/tokens.md). Obtiene `user_id` de la
declaración `sub` validada. Para cada operación, File Service llama a la
[comprobación interna de sesión de Auth](../auth/internal-api.md) con
`account_id` obtenido de `sub` y `sid` del mismo token. Si falta el token,
es inválido o Auth confirma que la sesión está inactiva, File Service
devuelve HTTP 401. Si no puede obtener una respuesta válida sobre la sesión,
devuelve HTTP 503.

## Comprobación de permisos con Core

Una vez confirmada la sesión, Files consulta `checkAccess` por HTTPS en
`https://auth-gateway:8446`. Nginx expone esta entrada en la red privada de
consumidores, verifica el certificado de Core y reenvía la consulta por HTTPS.
Core verifica la credencial de servicio de Files y evalúa los permisos vigentes
del usuario en el canal. Las consultas se hacen por operación.

La consulta es `GET /internal/v1/channels/{channel_id}/access` con `user_id`
y `action=write` para subir o `action=read` para descargar. Los dos
identificadores son UUID. El encabezado `Authorization: Bearer svc_<secreto>`
contiene la credencial exclusiva de Files. Véase el
[OpenAPI privado de Core](../openapi/core-internal.yaml).

En las subidas, File Service toma el identificador del canal de la ruta de la
solicitud. En las descargas, busca el adjunto por `file_id` y toma el
identificador del canal de sus metadatos. Core comprueba que el usuario
pertenezca al espacio de trabajo del canal, tenga acceso al canal y cuente
con el permiso para la acción solicitada.

Si Core concede el permiso, devuelve lo siguiente.

```json
{"data":{"allowed":true,"group_id":"33333333-3333-4333-8333-333333333333","role":"member"}}
```

Si Core deniega el permiso, devuelve lo siguiente.

```json
{"data":{"allowed":false}}
```

File Service solo permite la subida o descarga tras recibir una respuesta
válida que conceda el permiso. Si Core lo deniega, File Service devuelve
HTTP 403. Si vence el tiempo de espera, Core está inaccesible o la respuesta
es inválida, devuelve HTTP 503.

## Validación del adjunto al publicar un mensaje

Core llama a `GET /internal/v1/files/{file_id}/attachment` por la entrada
privada `https://auth-gateway:8447`. Envía `channel_id` y `author_id`
como UUID y una credencial Bearer exclusiva de Core. Files verifica que el
archivo esté listo y pertenezca al canal y autor indicados. Un resultado
negativo responde `200 {"data":{"allowed":false}}`. Un resultado positivo
responde `allowed: true` junto con `filename`, `media_type` y `size_bytes`.
Core usa esos metadatos para el listado del grupo y verifica que cada archivo
del listado siga asociado a un mensaje visible.
