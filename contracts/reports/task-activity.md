# Participación y tareas por estado

El [OpenAPI](../openapi/reports.yaml) define las consultas `participation`
y `tasks`. Ambas requieren un administrador vigente del grupo y aceptan
un periodo inclusivo de 1 a 31 días calendario en la zona de Reports.

## Participación

Cuenta mensajes, creaciones de tareas y cambios de estado por la persona
que realizó cada acción. Las contribuciones permanecen aunque la persona
deje el grupo. El resultado identifica a cada persona por su UUID. Los
mensajes históricos sin autor se incluyen en `totals.messages` y se muestran
por separado en `unattributed_messages`.

El intervalo observado es la intersección de la cobertura de mensajes,
la cobertura de tareas y el periodo transcurrido. `observed_from` es un
límite inclusivo y `observed_until` es exclusivo. Sin cobertura común,
`totals` es `null`. Con cobertura y sin actividad, los totales son cero.

## Tareas por estado

Cuenta las tareas vigentes por estado al cierre del día final. Incluye
tareas anteriores al inicio del periodo y tareas completadas vigentes.
Excluye las eliminadas o archivadas al corte. El corte es la medianoche
local posterior al día final y se trata como límite exclusivo. Si el día
final está en curso, el corte es el instante de consulta y la cobertura es
parcial. Sin una instantánea anterior al corte o con fecha final futura,
`statuses` y `total` son `null`.

## Contrato de ingesta

Core publica los eventos v1 por el exchange `sonimbus.events`, con el `type`
como clave de ruteo, un `event_id` UUID estable durante las reentregas y las
fechas en UTC. Reports consume `task.reporting_baseline` y `task.reporting_updated`
en su cola durable. [Esquema JSON de los eventos](../events/task-reporting.amqp.v1.schema.json)

- `task.reporting_baseline` lleva `group_id`, `observed_at` y `tasks`. Cada
  tarea vigente de la instantánea incluye `task_id`, `task_version` y
  `status`. Un grupo nuevo puede tener una instantánea vacía. Core emite una
  sola instantánea inicial por grupo, coherente con todos los cambios hasta
  `observed_at`, inclusive. Una reentrega conserva el identificador.
- `task.reporting_updated` lleva `group_id`, `task_id`, `task_version`, `actor_id`,
  `occurred_at`, `status` y `operation`. La versión de la tarea aumenta con
  cada cambio. Las operaciones reconocidas son `created`, `status_changed`,
  `archived`, `deleted` y `restored`. Core publica `status_changed` para
  transiciones efectivas y emite los cambios posteriores a la instantánea
  sin dejar huecos entre ambos pasos.

Reports admite eventos fuera de orden y confirma tras persistir. La cobertura
describe el intervalo de recopilación. Los resultados pueden actualizarse
cuando lleguen eventos tardíos. El productor de tareas en Core y la
publicación de sus instantáneas iniciales siguen pendientes.
