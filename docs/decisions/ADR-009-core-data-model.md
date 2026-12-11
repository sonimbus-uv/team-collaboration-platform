# ADR-009: Modelo de datos de Core

## Estado

Aceptado.

## Fecha

2026-11-28. Las decisiones D-17 a D-30 se redactaron el 2026-10-27 en [`docs/database/core-decisions-draft.md`](../database/core-decisions-draft.md) y se aceptan aquí, con las desviaciones temporales D-29 y D-30 señaladas más abajo.

## Contexto

Core es dueño del esquema `core` de PostgreSQL (D-13) y de los mensajes en ScyllaDB (D-05). Antes de implementar los casos de uso CU-08 a CU-31 faltaba fijar el modelo: cómo se ven los canales, cómo se ajustan los permisos, cómo se borra, qué valores concretos rigen y cómo se publican y consumen eventos. Los identificadores D-17 en adelante son de Core; el ADR-008 lo tomó Auth ([ADR-008](ADR-008-registration-attempt-codes.md)), por eso este es el ADR-009 (D-27).

Las tablas y sus invariantes están en [`docs/database/core-decisions-draft.md`](../database/core-decisions-draft.md) y el detalle de columnas en [`docs/database/core-erd-input.md`](../database/core-erd-input.md). La numeración y los enunciados de cada decisión están en el [registro de decisiones](README.md).

## Decisión

**Acceso y permisos**

- **D-17.** Cada canal define un rol mínimo (`channels.min_role`, por defecto `member`) para verlo y usarlo. No hay listas de miembros por canal en el MVP. `checkAccess`, el historial y Files usan el mismo criterio.
- **D-18.** Roles fijos y ordenados `member < moderator < admin`, con permisos ajustables por rol y grupo sobre un catálogo cerrado definido en código (`group_role_permissions`). Los valores por defecto se siembran al crear el grupo. `manage_group` y `manage_roles` son exclusivos de `admin` y no se pueden quitar.

**Borrado y valores**

- **D-19.** Borrado lógico de grupos y canales con `deleted_at`. Los mensajes de ScyllaDB quedan sin servirse porque el acceso falla. El nombre de un canal es único entre los no borrados (índice parcial). Sin purga en el MVP.
- **D-22.** Mensaje de 1 a 4000 caracteres; historial de 50 por página, máximo 100; invitación de 7 días y usos ilimitados por defecto, ajustable de 1 h a 30 días y de 1 a 100 usos, o sin caducidad cuando el creador lo pide con `never_expires`; nombre de grupo de 2 a 100; nombre de canal de 1 a 80 (letras latinas con o sin acentos, dígitos, espacios, guiones y paréntesis); descripciones de hasta 500.
- **D-24.** La moderación marca el mensaje en ScyllaDB (`deleted`, `deleted_reason`, `deleted_by`) y deja auditoría en PostgreSQL (`moderation_actions`, `group_bans`).
- **D-23.** Las notificaciones se conservan en PostgreSQL; las leídas de más de 90 días pueden limpiarse con un trabajo opcional.

**Perfil y eventos**

- **D-20.** `user.updated` (lo produce Auth) lleva `user_id`, `display_name`, `avatar_id`, `account_status` y `version`. Core guarda una copia en `user_profiles` y solo aplica una versión mayor.
- **D-21.** *Outbox* para publicar (`outbox_events`, en la misma transacción que el cambio) e idempotencia para consumir (`processed_events`).
- **D-25.** Sobre de eventos: `type`, `version`, `event_id` (estable entre reintentos), `occurred_at` (UTC), `correlation_id` y `payload`. Exchange `topic` `sonimbus.events`, con la clave de ruteo igual a `type`.
- **D-26.** `processed_events` se conserva 30 días (20 de vida máxima de sesión más 10 de margen).

**Numeración y entorno**

- **D-27.** Core usa D-17 en adelante y un solo ADR (este).
- **D-28.** Un usuario AMQP por servicio con permisos mínimos y cola durable `core.session-revoked.v1` con DLQ. AMQP y HTTP interno quedan **sin TLS hasta después de la expo**, dentro de la red `backend` aislada. Es una desviación temporal de ADR-007; la tarea de TLS es CORE-029. La fecha de la expo pasó del 29 de octubre al 2026-12-10.

**Desviaciones temporales (aceptadas, con salida definida)**

- **D-29.** Mientras Auth no guarde el nombre visible, el cliente lo declara con `PUT /api/v1/me/profile` y Core lo guarda en `user_profiles` con `version` 0. Desvía D-20: el nombre no lo valida Auth. Se retira al consumir `user.updated`; el primer evento de Auth siempre gana.
- **D-30.** Core verifica firma y claims del JWT, pero no consulta la sesión en Auth. Una sesión revocada o una cuenta bloqueada siguen entrando hasta que vence el access token (máximo 15 minutos). Desvía D-16. Se retira con el cliente de `/internal/v1/sessions/check` con microcaché de 10 s y el consumo de `session.revoked`.

## Alternativas consideradas

- **D-17:** que todo miembro vea todos los canales. Se eligió el rol mínimo (RF-MSG-01, RF-MSG-08) y no hay listas de miembros por canal en el MVP.
- **D-19:** borrado físico. Con el borrado lógico los mensajes de ScyllaDB quedan sin servirse porque el acceso falla, y no hace falta una purga coordinada entre bases en el MVP.
- **D-21:** publicar el evento directamente tras el cambio. Con el *outbox* el evento se escribe en la misma transacción y un *worker* lo publica tras el commit.
- **D-28:** TLS desde el inicio, como pide ADR-007. Se pospone hasta después de la expo; el riesgo se acota con la red `backend` aislada.

## Consecuencias

- Toda consulta de grupos y canales filtra `deleted_at IS NULL`. Los grupos archivados (`archived_at`) rechazan escrituras con `/problems/group-archived`.
- Cambiar un permiso o un rol se aplica a la siguiente acción; los permisos se leen de una caché por grupo y rol que se invalida al cambiarlos.
- Mientras estén vigentes D-29 y D-30, el nombre visible lo declara el usuario y una sesión revocada puede seguir activa hasta 15 minutos. Ambas deben retirarse antes de un uso real.
- Hasta que se resuelva D-28, el tráfico AMQP y HTTP interno no va cifrado.
- La numeración D-17 a D-30 queda ocupada; D-31 y D-32 son de otras decisiones.
