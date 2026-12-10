# Actividad de mensajes por grupo

El [OpenAPI](../openapi/reports.yaml) describe el primer reporte del CU-29.
Cuenta mensajes creados. Las ediciones y eliminaciones quedan fuera de este
conteo. Ambas fechas son inclusivas, con un máximo de 31 días calendario
en la zona horaria del servicio. La respuesta incluye un elemento por fecha.

## Exportación de la consulta

La consulta devuelve `X-Report-Snapshot` junto al JSON. Para descargar el
mismo resultado, el cliente envía esa cabecera a
`POST /api/v1/groups/{group_id}/reports/messages/export/{file_format}` con
`file_format` igual a `pdf` o `csv`. Reports vuelve a autorizar el acceso al
grupo y usa la copia firmada de la consulta. La copia vence a los 15 minutos.
Un periodo sin cobertura conserva sus conteos vacíos en CSV y explícitos en
PDF. Los ceros se mantienen en ambos archivos.

## Cobertura y eventos tardíos

El operador registra una vez el instante UTC a partir del cual se garantiza
la recopilación, cuando la publicación de Core y la cola durable permiten
conservar todos los eventos desde ese punto. El instante y la zona horaria
se persisten en `reports.message_collection`. El registro se mantiene entre
reinicios. Antes de registrarlo, todas las fechas tienen cobertura `none`.
El primer evento recibido no establece el inicio. El servicio carece de
importación histórica.

- `none` indica que el día queda fuera del intervalo cubierto. Su conteo es
  `null`. Incluye días previos al inicio y fechas futuras.
- `partial` indica que la colección inició después del comienzo del día
  o que el día cubierto sigue en curso.
- `full` indica que un día transcurrido está completamente dentro del
  intervalo cubierto. Un día cubierto sin actividad observada muestra cero.

El total suma los conteos observados, incluidos los parciales. Si ningún
día tiene cobertura, el total es `null`. Los eventos tardíos actualizan el día
en que ocurrieron. La cobertura describe el intervalo de recopilación y
carece de una marca de completitud de entrega. Incluso los totales de un día
`full` pueden crecer con reentregas pendientes o eventos tardíos no vistos.
La integración deberá garantizar continuidad antes de declarar el inicio.
La zona IANA se elige antes de registrar la recopilación. Para cambiarla
después se necesita reconstruir en una migración los agregados ya asignados
a días, a partir de las fechas UTC almacenadas.

## Integraciones pendientes

- **Auth.** Configurar la identidad de servicio `reports` con credenciales
  propias y el permiso `sessions:check` en la API privada existente. El
  adaptador de sesión valida el JWT según el [perfil vigente](../auth/tokens.md)
  y consulta `POST /internal/v1/sessions/check` por HTTPS privado, con
  verificación TLS y de hostname, usando
  [SessionPair](../openapi/auth-internal.yaml#/components/schemas/SessionPair)
  (`sub` como `account_id` y `sid`) y
  [SessionResult](../openapi/auth-internal.yaml#/components/schemas/SessionResult).
  Verifica los identificadores de respuesta y el vencimiento de una
  sesión activa. Una sesión inactiva o un JWT inválido producen 401.
  Los rechazos de credenciales del servicio, límites y errores de Auth se
  traducen en indisponibilidad para Reports, con respuesta 503.
- **Core.** Reports envía `user_id`, `group_id` y la acción `view_reports`
  a `POST https://auth-gateway:8448/internal/v1/groups/check-access` con una
  credencial exclusiva. Nginx verifica el certificado de Core y reenvía
  por HTTPS al listener `3442` en la red privada. Core acepta la dirección
  de origen de Nginx y valida la credencial. Core
  devuelve `200` con `{"allowed": true}` si la membresía sigue vigente y
  tiene rol de administrador, o `{"allowed": false}` en los demás casos.
  Reports traduce la denegación a 403 y los fallos de la integración a 503.
- **RabbitMQ.** Aplicar `005_reports_message_outbox.cql` antes de habilitar
  `CORE_REPORTS_AMQP_URL` y configurar `REPORTS_AMQP_URL` en Reports. Luego
  verificar que Core publique y la cola durable retenga el [evento de
  mensajes](../events/message.created.amqp.md) antes de registrar cobertura.

Los adaptadores de prueba se compilan solo con `MIX_ENV=test`. La consulta
requiere configurar los dos listeners privados y sus credenciales.
