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

Una vez confirmada la sesión, File Service llama a `checkAccess` una vez por
cada operación de archivo, sin usar una caché de permisos. La llamada utiliza
una conexión privada y autenticada entre servicios. Core acepta la identidad
del usuario únicamente si proviene de un servicio autenticado y autorizado
para solicitar comprobaciones de permisos de archivos.

El ejemplo en JSON ilustra los campos con independencia del formato de
transmisión. Ambos identificadores son UUID obligatorios. Las acciones
admitidas son `upload_file` y `download_file`.

```json
{
  "user_id": "11111111-1111-4111-8111-111111111111",
  "channel_id": "22222222-2222-4222-8222-222222222222",
  "action": "upload_file"
}
```

En las subidas, File Service toma el identificador del canal de la ruta de la
solicitud. En las descargas, busca el adjunto por `file_id` y toma el
identificador del canal de sus metadatos. Core comprueba que el usuario
pertenezca al espacio de trabajo del canal, tenga acceso al canal y cuente
con el permiso para la acción solicitada.

Si Core concede el permiso, devuelve lo siguiente.

```json
{"allowed": true}
```

Si Core deniega el permiso, devuelve lo siguiente.

```json
{"allowed": false, "reason": "insufficient_permissions"}
```

File Service solo permite la subida o descarga tras recibir una respuesta
válida que conceda el permiso. Si Core lo deniega, File Service devuelve
HTTP 403. Si vence el tiempo de espera, Core está inaccesible o la respuesta
es inválida, devuelve HTTP 503.

Quedan por definir el esquema de transmisión y las credenciales de servicio
para la consulta a Core.
