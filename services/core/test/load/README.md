# Pruebas de concurrencia y de carga de Core (CORE-026)

Cubre los escenarios 3 a 7 de [`docs/architecture/README.md`](../../../../docs/architecture/README.md#escenarios-de-concurrencia) y la carga de lectura de RNF-REN-01 (menos de 2 s). Resultados del 2026-11-28, en la VM de desarrollo (4 vCPU, 6 GB; Core, PostgreSQL y ScyllaDB en la misma máquina).

## Resumen

| # | Escenario | Mecanismo | Prueba o script | Resultado |
|---|---|---|---|---|
| 3 | Edición, borrado y reacción simultáneos sobre un mensaje | `IF deleted = false`, una fila por mensaje, emoji y usuario | `test/core/concurrency/message_race_test.exs` (`:contention`) | Cumple; ver hallazgo 2 |
| 4 | Último cupo de una invitación | `UPDATE` condicionado y clave `(grupo, usuario)` | `invitation_race_test.exs` y `invitation-last-slot.js` | Cumple: 5 cupos, 20 personas, 5 ingresos y 15 rechazos |
| 5 | Dos usuarios modifican la misma tarea | `UPDATE … WHERE version = $n` | `task_race_test.exs` y `task-version.js` | Cumple: 10 escritores, 1 gana y 9 reciben conflicto con la tarea vigente |
| 6 | Cambio de rol mientras el usuario opera | Autorización en cada operación y caché invalidada | `permission_race_test.exs` | Cumple tras corregir el hallazgo 1 |
| 7 | Entradas y salidas simultáneas en voz | `Phoenix.Presence` por tema | `voice_presence_race_test.exs` | Cumple; ver hallazgo 3 |
| — | Lectura bajo carga (RNF-REN-01) | — | `read-latency.js` | p(95) = 117,5 ms con 20 usuarios virtuales; 0 errores |

## Pruebas ExUnit

Están en `test/core/concurrency/` y llevan la etiqueta `:concurrency`. Usan el sandbox en modo `:auto` (conexiones reales y concurrentes) y borran sus datos al terminar (`Core.ConcurrencyCase`). Cada carrera arranca con una barrera (`race/1`), sin `sleep` para sincronizar.

```bash
mix test                                      # incluye los escenarios 4 a 7
mix test --include contention                 # añade el escenario 3 (ScyllaDB)
```

`message_race_test.exs` lleva además la etiqueta `:contention` y **no corre por defecto**: dispara hasta 12 escrituras condicionales (LWT) sobre una misma partición de ScyllaDB y, en la VM de desarrollo, deja a ScyllaDB lento durante unos minutos (hacía fallar otras pruebas de mensajería con `write_timeout`).

Repetición: cada archivo se ejecutó 5 veces seguidas sin fallos tras corregir las intermitencias de las propias pruebas (la espera de la carrera de permisos pasó de `sleep` a esperar a que el usuario opere).

## Pruebas de carga con k6

`run.sh` levanta Core con la clave de pruebas (`server.exs`), crea los datos, ejecuta los tres scripts con `grafana/k6` en Docker y limpia (`cleanup.exs`). Corre dentro de la VM:

```bash
vagrant ssh -c "bash /vagrant/services/core/test/load/run.sh"
```

Necesita `docker pull grafana/k6` (111 MB) la primera vez. Los resultados quedan en `/tmp/core-load-results/` de la VM. `fixtures.json` (con tokens de 15 minutos) se genera y se borra en cada ejecución y está en `.gitignore`.

| Script | Qué verifica | Resultado |
|---|---|---|
| `invitation-last-slot.js` | 20 peticiones simultáneas a una invitación de 5 usos | 5 × 201, 15 × 422, 0 inesperados; miembros finales = propietario + escritores + 5 |
| `task-version.js` | 10 `PATCH` simultáneos con la misma versión | 1 × 200 y 9 × 409 con `current` (versión 2); la versión final es 2 |
| `read-latency.js` | 6 lecturas por iteración, hasta 20 usuarios virtuales, 35 s | 77 910 peticiones (2 226/s); media 30,3 ms; p(95) 117,5 ms; máx. 810 ms; 0 fallos |

Límites de estas cifras: una sola máquina compartida con las bases de datos, sin red real ni el gateway, y el servidor arranca en el entorno `test` con el pool de conexiones de producción (10) en lugar del sandbox. No son una cifra de capacidad de la expo.

## Hallazgos

1. **Interbloqueo en `change_role` y `leave_group` (corregido).** Ambas funciones bloqueaban primero las filas de los administradores y después, en otra sentencia, la del usuario afectado. Con cambios de rol simultáneos sobre el mismo usuario, dos transacciones se esperaban entre sí y PostgreSQL abortaba una con `deadlock_detected`, que llegaba al cliente como error 500. Reproducido en 3 de 8 ejecuciones de `permission_race_test.exs`; con la corrección, 0 de 8 (y 0 en las repeticiones posteriores). Se bloquean ahora todas las filas necesarias en una sola sentencia ordenada por `user_id` (`Core.Community.lock_admins_and_member/2`).
2. **Contención de escrituras condicionales en reacciones (sin corregir).** Con 8 a 12 usuarios reaccionando a la vez al mismo mensaje, algunas peticiones terminan en `write_timeout` de ScyllaDB y Core responde `messages-unavailable` (503). Las que se confirman se cuentan exactamente una vez y nunca hay conteos duplicados, pero el cliente no sabe si una petición fallida llegó a aplicarse: como la operación es una alternancia, reintentarla a ciegas puede deshacerla. Propuesta (ticket aparte): reintentar dentro de Core con el estado deseado en lugar de alternar, o aceptar `active` explícito en la petición.
3. **Voz: la implementación no coincide con el diseño.** `docs/architecture/README.md` describe «un proceso por sala (OTP) que aplica los cambios en orden»; el código usa `Phoenix.Presence` (CRDT por tema), sin proceso por sala. La prueba confirma que el resultado es correcto (la presencia converge exactamente a quienes quedaron dentro, y una misma persona con dos sockets aparece una vez), pero la documentación debe ajustarse o el diseño cambiarse. No lo decidí.
4. **Contexto de las pruebas.** En el entorno `test`, el pool de conexiones es el sandbox de Ecto. Bajo carga HTTP agota las 8 conexiones y responde errores de conexión; por eso `server.exs` sustituye el pool por el normal antes de arrancar. No afecta a producción.
