# Aceptación de Auth para el MVP en Vagrant

Ejecución del 3 de diciembre de 2026, hora de Ciudad de México. Imágenes locales
construidas desde la copia de trabajo basada en `13cbd00`, incluidos los cambios
locales de Auth y Core. La candidata de Auth usó migraciones históricas con los
mismos bytes LF que el historial SQLx. Se mantuvieron el dominio HTTPS
`auth-pruebas.sonimbus.app`, Mailpit y la configuración OAuth de pruebas.

| Servicio | Identificador de imagen |
| --- | --- |
| Auth | `sha256:9cce930b6903d7b6cf2c5d3d69c320e41fba6e24579aa9fed4b88110c560544a` |
| Core | `sha256:44cc3b068c16f0dee55443bc626434b5ff1bdab7e7f82d222cdcf210df90c8b5` |

## Newman

Las tres colecciones ejecutaron una iteración contra la misma imagen de Auth.
Newman verificó los certificados del gateway público y del listener interno de
sesiones. La colección interna utilizó las credenciales de Core y Files.

| Colección | Solicitudes | Aserciones | Fallos |
| --- | ---: | ---: | ---: |
| Pública (`auth-local`) | 16 | 32 | 0 |
| Interna (`auth-internal`) | 24 | 62 | 0 |
| Contraseñas (`auth-passwords`) | 22 | 39 | 0 |
| Total | 62 | 133 | 0 |

## Integración Auth–Core

Se activó `compose.auth-events.yaml` con RabbitMQ. Se observó un consumidor por
cada cola de perfiles y revocaciones de Core. Un cambio de nombre y avatar se
reflejó en `GET /api/v1/me/profile` en **0,239 s** y también apareció en la lista
de miembros del grupo de prueba.

Los tiempos se midieron desde el envío de `POST /api/v1/auth/logout`, usando un
JWT que antes permitía acceso HTTP y un WebSocket que respondía a heartbeat.
La sesión desktop de control siguió autorizada después de reiniciar Core.

| Escenario | Logout 204 | HTTP 401 | Cierre WebSocket abierto | Reconexión WebSocket rechazada |
| --- | ---: | ---: | ---: | ---: |
| Core activo | 0,063 s | 0,409 s | 0,290 s | 0,413 s |
| Core reiniciado tras logout | 0,064 s | 5,726 s | 0,125 s | 5,742 s |

Los dos escenarios observados cumplieron el máximo de 10 s. En la prueba con
reinicio se detectó la primera indisponibilidad HTTP a los 0,229 s. El HTTP 401
y el rechazo de reconexión se comprobaron cuando Core volvió a atender.

## Cobertura de los casos de uso

| Caso | Evidencia |
| --- | --- |
| CU-01 | Registro, recepción del código en Mailpit y confirmación sin emitir sesión. |
| CU-02 | Contacto confirmado por registro y consulta del correo verificado. Las 11 pruebas de contacto pasaron, incluida la verificación opcional con Mailpit y el límite compartido con registro en Redis. |
| CU-03 | Acceso por contraseña, rechazo de contraseña errónea y renovación de sesión. Windows aprobado por el equipo. |
| CU-04 | Inicio real de Google aprobado previamente en el emulador Android. En la candidata, `mobile` y `desktop` obtuvieron 201 al iniciar y 302 hacia Google con el callback HTTPS registrado. Pasaron las 18 pruebas dirigidas de Google, que incluyen vinculación. |
| CU-05 | Cambio y recuperación por Mailpit, rechazo del código consumido y revocación de refresh. |
| CU-06 | Logout, rechazo de reutilización de refresh y pérdida de acceso HTTP y WebSocket en Core. |
| CU-07 | Cambio de nombre y avatar, proyección en miembros del grupo y cambio de contraseña. |

Las pruebas dirigidas se ejecutaron sobre el mismo código y migraciones de la
candidata, con PostgreSQL, Redis y Mailpit desechables. El primer intento de
contacto omitió Redis y Mailpit y fallaron dos pruebas que los requieren. La
repetición con ambas dependencias pasó completa.

## Actualización y restauración

Antes de actualizar se respaldó PostgreSQL con `pg_dump -Fc`. `pg_restore`
restauró 29 tablas de Auth y Core en una base separada. Coincidieron los 29
registros de cuentas de Auth y las 13 migraciones registradas antes del cambio.
La restauración requirió reponer el `search_path` de `auth_service` para esa
base. El digest anterior arrancó sobre la base restaurada y respondió HTTP 200
en `/health/db` con TLS verificado por la red privada. El respaldo permanece
en un directorio privado de la VM.

La primera actualización detectó CRLF en cuatro migraciones históricas y
permisos insuficientes para la migración 0014. Se recuperó temporalmente el
digest anterior, se verificaron los checksums en LF contra SQLx y se ensayó la
migración en transacciones revertidas sobre la copia y la base activa. Sobre la
base activa se transfirió `auth.session_revocation_outbox` a `auth_service` y
se otorgaron únicamente `REFERENCES` y `TRIGGER` sobre `auth.accounts`. La
candidata actualizada arrancó y pasó `/health/db` y las colecciones.

El ensayo cubrió el respaldo y la restauración lógica de PostgreSQL dentro de
Vagrant. La restauración de una imagen completa de la VM queda sin verificar.

## Avisos de dependencias de Core

La compilación de Core informó avisos de severidad alta en `db_connection`
2.10.2, `ecto` 3.14.2 y `phoenix` 1.8.16, y de severidad media en `plug`
1.20.3. Revisar su aplicabilidad o actualizar las dependencias y repetir la
integración sobre la imagen resultante antes del despliegue. [DBConnection](https://cna.erlef.org/cves/CVE-2026-133555.html),
[Ecto](https://osv.dev/vulnerability/EEF-CVE-2026-118391),
[Phoenix Presence](https://osv.dev/vulnerability/EEF-CVE-2026-128361),
[Phoenix Channels](https://osv.dev/vulnerability/EEF-CVE-2026-129344),
[Plug](https://osv.dev/vulnerability/EEF-CVE-2026-120287).

## Prueba pendiente en el teléfono Android

Conecta el teléfono a la misma red que Windows, instala el APK de pruebas y
abre `https://auth-pruebas.sonimbus.app/health` en el navegador. Usa Mailpit en
Windows en `http://localhost:18025` para leer los códigos.

1. Entra con una cuenta de Google de pruebas y confirma que el navegador vuelve
   al menú de Sonimbus con la sesión iniciada.
2. Registra una cuenta local nueva, recibe el código en Mailpit y verifícala.
3. Entra con correo y contraseña y comprueba que una contraseña errónea se rechaza.
4. Recupera la contraseña con el código de Mailpit, entra con la nueva e intenta
   usar la anterior o repetir el código.
5. Cierra sesión y vuelve a abrir la app. Debe pedir iniciar sesión.
