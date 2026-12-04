# Comprobación interna de sesiones v1

Auth es la autoridad de sesiones en PostgreSQL. Core, Files y Reports consultan mediante
JSON sobre HTTPS verificado en Nginx interno. Nginx verifica CA y nombre en
un segundo tramo HTTPS hacia el listener separado de Auth por una red Docker
restringida. El gateway público queda fuera de este recorrido.

El [OpenAPI interno](../openapi/auth-internal.yaml) define rutas, estructuras y errores.
La implementación requiere activación explícita y no acredita despliegue ni
interoperabilidad. La [arquitectura](../../services/auth/docs/architecture.md#consulta-autoritativa-de-sesiones)
describe la consulta de dominio; la [operación](../../services/auth/docs/operations.md#api-interna),
los procedimientos de red y credenciales.

El [diseño Google/contacto aprobado](public-api.md#google-y-correo-de-contacto)
se refleja en la elegibilidad por método incorporada con `0011`: las sesiones
Google asociadas a una identidad de la misma cuenta pueden carecer de contacto
verificado. Las sesiones locales pendientes siguen rechazadas. El formato de
respuesta se conserva y el login Google requiere activación explícita e independiente.

## Autenticación y límites

`Authorization: Bearer svc_<secreto>` contiene un token opaco de 32 bytes aleatorios
codificados en base64url sin padding, prefijado por `svc_`. Tiene 47 caracteres y
se asocia a `core`, `files` o `reports` con permiso `sessions:check`. No es JWT, refresh ni
credencial AMQP. La identidad no procede del cuerpo. La rotación admite una
credencial anterior durante hasta 15 minutos y requiere reinicio de todas las
réplicas; la distribución corresponde al canal protegido de secretos.

Los límites iniciales requieren medición antes de atribuirles capacidad productiva:

| Control | Alcance | Predeterminado |
|---|---|---|
| Pares consultados | Redis, por identidad entre réplicas | Capacidad 100 y recarga de 100 pares/s |
| Consultas simultáneas autenticadas | Reservas Redis por identidad | 20 |
| Vida de reserva | Reloj Redis | 2 s; al menos doble del presupuesto HTTP |
| Solicitudes previas a autenticar | Redis por IP del socket | Capacidad 10 y recarga de 10 solicitudes/s |
| Conexiones y solicitudes HTTP | Dos semáforos locales por proceso | 50 cada uno |
| Cuerpo | Por solicitud | 64 KiB |
| Lote | Por solicitud | 1–100 pares distintos |
| Solicitud HTTP | Local, incluye autenticación, Redis, SQL y liberación | 1 s |
| Adquisición y consulta SQL | Local | 500 ms |
| Redis conexión / operación | Local | 200 / 100 ms |
| TLS / lectura de cabeceras | Por conexión | 300 / 1000 ms |

La cuota cuenta pares, no lotes. Los token buckets admiten ráfagas hasta su
capacidad; no son máximos de ventana deslizante. Las cuotas son independientes
del límite público. Su agotamiento devuelve 429 con Retry-After; los fallos de
infraestructura o reserva devuelven 503, nunca una autorización fabricada.
No existe reintento automático. Los semáforos locales no constituyen un límite
global entre réplicas. Un rechazo previo a HTTP puede cerrar el transporte sin
una respuesta de sesión. La liberación de una reserva no devuelve cuota consumida.

## Consulta y errores

POST individual y lote reciben pares `sid`, `account_id` UUID tomados del JWT
ya validado (`sub` → `account_id`). Respuesta 200: `active`, identificadores
eco y `session_expires_at` UTC (null si inactivo). `active=true` exige coincidencia
cuenta/sesión, cuenta activa, sesión no revocada y no vencida, además de
elegibilidad por método: `password` y `legacy` requieren contacto verificado y
credencial local; `google` requiere su identidad Google asociada a esa cuenta.
Una identidad externa de la cuenta no habilita sus sesiones locales pendientes.
Sesión inexistente, cuenta distinta, estado bloqueado o revocado: `active=false`
sin revelar motivo ni datos de la cuenta real. No cachear negativos en esta etapa.
El lote devuelve exactamente un resultado por par, mismo orden; una evaluación
no obtenible hace fallar el lote completo con 503, nunca inventa `active=false`.
Es una lectura autoritativa al evaluar, no una reserva ni bloqueo de autorización.

Ejemplo individual (`POST /internal/v1/sessions/check`), UUID ficticios:

```json
{
"sid":"22222222-2222-4222-8222-222222222222",
"account_id":"11111111-1111-4111-8111-111111111111"
}
```

```json
{
"sid":"22222222-2222-4222-8222-222222222222",
"account_id":"11111111-1111-4111-8111-111111111111",
"active":true,
"session_expires_at":"2026-11-10T12:00:00Z"
}
```

El lote (`POST /internal/v1/sessions/check-batch`) envuelve los mismos pares en
`{"sessions":[...]}` y responde `{"results":[...]}`. No acepta tokens de usuario
en el cuerpo ni devuelve credenciales.

Errores `application/problem+json`: 400 `/problems/malformed-request`,
401 `/problems/invalid-service-credentials`, 403 `/problems/service-forbidden`,
413 `/problems/request-too-large`, 429 `/problems/service-rate-limited`,
503 `/problems/session-check-unavailable`. No incluir secretos ni internals.
Respuestas HTTP internas `Cache-Control: no-store`; la microcaché es explícita
en el consumidor, no una caché HTTP intermediaria.

## Uso desde los consumidores

La comprobación recibe el `sid` y el `account_id` de un JWT ya validado por el
consumidor. El `session_expires_at` de Auth acota la sesión y el `exp` acota cada
JWT. Un resultado `active: false` identifica una sesión inutilizable. Los fallos
de transporte, cuotas y credenciales se tratan como errores de la comprobación.

La [integración con Core](../../services/auth/docs/operations.md#publicación-de-eventos-y-transición-de-perfiles)
describe el uso de la consulta junto con los eventos de revocación y la
revalidación de WebSocket. Los resultados de latencia y reinicio están en la
[aceptación del MVP](../../services/auth/docs/acceptance-mvp-2026-12-03.md#integración-authcore).
