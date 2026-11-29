# Actividad de mensajes por grupo

El [OpenAPI](../openapi/reports.yaml) describe el primer reporte del CU-29.
Cuenta mensajes creados. Las ediciones y eliminaciones quedan fuera de este
conteo. Ambas fechas son inclusivas, con un máximo de 31 días calendario
en la zona horaria del servicio. La respuesta incluye un elemento por fecha.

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

- **Auth.** Habilitar una identidad de servicio `reports` con credenciales
  propias y el permiso `sessions:check` en la API privada existente. El
  adaptador de sesión debe validar el JWT según el [perfil vigente](../auth/tokens.md).
  Debe consultar `POST /internal/v1/sessions/check` por HTTPS privado, con
  verificación TLS y de hostname, usando
  [SessionPair](../openapi/auth-internal.yaml#/components/schemas/SessionPair)
  (`sub` como `account_id` y `sid`) y
  [SessionResult](../openapi/auth-internal.yaml#/components/schemas/SessionResult).
  Debe verificar los identificadores de respuesta y el vencimiento de una
  sesión activa. Una sesión inactiva o un JWT inválido producen 401.
  Los rechazos de credenciales del servicio, límites y errores de Auth se
  traducen en indisponibilidad para Reports, con respuesta 503.
- **Core.** Acordar una operación privada y autenticada de `checkAccess`
  a nivel de grupo. Propuesta: entrada `user_id`, `group_id`, acción
  `view_reports`; respuesta de autorización que comprueba administración
  vigente del grupo. El permiso denegado produce 403 y un fallo en la
  consulta produce 503. El transporte y las credenciales quedan por acordar.
- **RabbitMQ.** Acordar el [evento propuesto](../events/message.created.amqp.md)
  e implementar la publicación de Core y el consumidor Broadway con cola
  durable, reintentos y cola de mensajes fallidos. El procesamiento actual
  recibe envelopes de prueba directamente en el módulo de Reports.

Los adaptadores de prueba se compilan solo con `MIX_ENV=test`. Mientras
las interfaces carezcan de adaptadores reales, la ruta responde 503 para
solicitudes con bearer y un identificador de grupo válido.
