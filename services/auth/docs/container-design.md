# Auth en Docker Compose

| Origen | Destino | Verificación |
|---|---|---|
| Cliente | Nginx público, HTTPS 8443 de la VM | El cliente verifica el certificado público existente y su nombre. |
| Nginx público | Auth público, HTTPS `auth-upstream:3001` | Nginx verifica la CA y el SAN `auth-upstream`, con SNI. |
| Core, Files y Reports | Nginx interno, HTTPS `auth-gateway:8444` | El consumidor verifica la CA y el SAN `auth-gateway`. |
| Nginx interno | Auth interno, HTTPS `auth-upstream:3443` | Nginx verifica la CA y el SAN. Auth autentica el bearer de cada consumidor. |
| Core | JWKS en `https://auth-gateway:8445/.well-known/jwks.json` | Core verifica CA y nombre. Esta entrada solo ofrece JWKS y usa el listener público de Auth. |

Un contenedor Nginx sirve las tres entradas. Los puertos 8444 y 8445 escuchan
solo en `172.30.251.2` y no se publican. La lista de rutas internas admite
exclusivamente POST a `/internal/v1/sessions/check` y `check-batch`. Las entradas
pública y JWKS tienen listas propias. El gateway no reintenta peticiones que
fallan contra Auth ni almacena respuestas de sesión. Ambos tramos hacia Auth
requieren TLS y nunca intentan HTTP como alternativa. No se usa mTLS.

## Redes y ejecución

- `auth_gateway` une Nginx (`.2`) con Auth (`.3`). Ambos listeners de Auth
  se enlazan a la interfaz de ese bridge y aceptan únicamente la IP `.2`
  antes del handshake. Esto también excluye conexiones directas desde la VM,
  redes no autorizadas y la interfaz `backend`. El administrador de Docker
  sigue dentro del perímetro de confianza.
- `auth_consumers` aloja Core y los consumidores autorizados existentes. Files
  y Reports se unirán al desplegar sus propios contenedores. Nginx limita el
  origen a esa red y rechaza su gateway del host. La identidad se verifica en
  Auth con un bearer independiente y permiso `sessions:check`. Las cuotas y
  concurrencia siguen por servicio; el presupuesto previo por IP es compartido
  por las conexiones del proxy.
- `backend` permite a Auth llegar a `postgres:5432`, `redis:6379` y
  `mailpit:1025` en desarrollo. El egress a los proveedores autorizados usa la
  red Docker no interna. Auth utiliza `auth_service` y el esquema `auth`.
- `compose.yaml` continúa aprovisionando la VM sin seleccionar Auth.
  `compose.auth-tls.yaml` aporta el HTTPS público existente y
  `compose.auth.yaml` activa Auth y sus rutas HTTPS. El overlay requiere ambos.
  Nginx usa DNS de Docker con caché breve, sin depender de la salud de Auth.
- La imagen `linux/amd64` usa Rust 1.95.0 y bases Bookworm. Cargo compila
  con el lockfile e incorpora migraciones SQLx y recursos. La imagen final
  ejecuta el binario como UID/GID 10001, con sistema de archivos de solo
  lectura en Compose y sin capacidades. Se estiman inicialmente 1 CPU y
  512 MiB. La compilación corre en CI con recursos independientes.
- PostgreSQL debe inicializar su esquema y Redis estar saludable antes del
  arranque. Auth migra antes de servir. Su sonda local comprueba la apertura de
  puerto; las sondas HTTPS de Nginx comprueban la aplicación y el acceso a DB y
  Redis. SIGTERM/SIGINT inician drenaje coordinado de hasta 20 s y el runtime
  recibe hasta 1 s adicional. Compose reserva 30 s.
- Se conserva `auth-firewall.service` durante la transición para el puerto
  histórico del host. Retirar su dependencia systemd y la regla solo tras
  validar el overlay y dejar de usar el procedimiento anterior. Esa regla
  no protege el tráfico entre contenedores.

## Material TLS

Se requieren tres certificados de servidor. Se conserva el público existente.
El certificado `auth-gateway` cubre ambos puertos del mismo nombre para
consumidores. Un único certificado `auth-upstream` cubre ambos listeners de
Auth porque usan el mismo nombre y proceso. Los routers, los puertos y sus
orígenes siguen siendo independientes.

| Ruta bajo `AUTH_PKI_DIR` | Uso |
|---|---|
| `auth/auth.crt`, `auth/auth.key` | Certificado de servidor y clave de Auth. Clave `0400`, UID/GID 10001. |
| `nginx/nginx.crt`, `nginx/nginx.key` | Certificado y clave de Nginx interno. Clave `0400`, propietario root para el master de Nginx. |
| `nginx/ca.crt` | CA pública para verificar Auth. |
| `public/ca.crt` | CA pública para verificar Nginx desde consumidores. |

Compose monta los directorios en solo lectura. La clave CA vive fuera de
todos los montajes. Certificados con cadena intermedia deben incluirla
en el PEM servido. En desarrollo se usa una CA dedicada, que puede firmar
las dos hojas privadas. En despliegue se instalan hojas de una PKI interna
aprobada. El gateway público conserva su certificado y su CA habitual.

Para emitir o comprobar el material de desarrollo, ejecutar
`sudo bash scripts/auth/dev/prepare-auth-pki.sh "$AUTH_PKI_DIR"`. Un segundo
uso verifica el material existente. Respaldar las parejas actuales antes de
usar `--renew`, que emite nuevas hojas con la CA original. En despliegue
solicitar las mismas extensiones SAN a la PKI,
verificar cadena, nombre, vigencia y correspondencia clave/certificado,
y reemplazar las parejas durante una ventana coordinada. Recargar Nginx con
`docker compose ... exec nginx nginx -t` y luego `nginx -s reload`.
Recrear Auth con `docker compose ... up -d --no-deps --force-recreate auth`
para reabrir sus certificados. Una rotación de CA requiere distribuir primero
un bundle transitorio de confianza y retirar la CA antigua tras validar
todos los consumidores.

## Publicación y recuperación

### Historial SQLx en el volumen de desarrollo existente

Durante la activación del commit `95315e5`, el historial original de 13
migraciones estaba en `public._sqlx_migrations` y los objetos de `auth`
pertenecían al rol anterior. Se concedieron permisos al servicio dentro del
esquema `auth` y se copió el historial a `auth._sqlx_migrations`, que resuelve
`auth_service` mediante su `search_path`. El historial original y los
propietarios de los objetos existentes se conservaron.

Los archivos `0002_session_revocation_outbox.sql`,
`0003_session_lifetime_and_locking.sql`, `0004_session_elapsed_duration.sql` y
`0005_registration_attempts.sql` se habían aplicado desde una copia CRLF.
Se comprobó que los SHA-384 de los archivos CRLF coincidían con el historial
original y que, tras cambiar solo CRLF por LF, sus bytes coincidían con los
blobs Git del commit aprobado. Solo se ajustaron esos cuatro checksums en la
copia `auth._sqlx_migrations`. No se editaron ni reaplicaron migraciones
históricas. `.gitattributes` ya exige `*.sql text eol=lf`.

El respaldo anterior al cambio se leyó completo con `pg_restore` y se guardó
fuera del repositorio. Sigue pendiente probar la restauración en una instancia
aislada. La equivalencia se verificó para este volumen y este commit. El
despliegue sigue rechazando discrepancias de checksum.

### Validación funcional en la VM

Se probó la imagen del commit `95315e5` con el login habilitado en el entorno
privado de desarrollo y los demás indicadores conservados. Newman verificó
`auth-local` (16 solicitudes y 32 aserciones) y `auth-passwords` (22 y 39).
La variante temporal de `auth-internal` con Files pasó 23 solicitudes y 59
aserciones, incluida la consulta autoritativa tras logout. Queda pendiente
la corrida de la colección original con credenciales activas de Core y Files.

Una copia temporal de la configuración de credenciales contenía una identidad
Reports nueva sin `sessions:check`. Auth devolvió `403 service-forbidden` por
Nginx. Al restaurar el montaje original, la misma credencial obtuvo `401`.
El documento original de credenciales se conservó byte por byte.

Los módulos de Core ya compilados se ejecutaron en un contenedor temporal de
Elixir, desde `auth_consumers`, sin construir ni iniciar Phoenix. Descargaron
JWKS de `https://auth-gateway:8445/.well-known/jwks.json` tras verificar la CA y
el nombre, y validaron la firma y los claims de un JWT emitido por Auth. Se
revocó esa sesión de prueba al terminar. La ruta protegida de un Core completo
sigue pendiente. Su responsable debe usar una imagen de Core ya construida,
activar los perfiles `messaging` y `core`, configurar `CORE_JWT_ISSUER` con el
emisor de Auth y usar el JWKS HTTPS y el montaje `CORE_JWKS_CA_FILE` del
overlay. Core necesita sus credenciales de PostgreSQL, ScyllaDB disponible y
su propio `SECRET_KEY_BASE`.

Estos resultados corresponden a la imagen aprobada. Los registros de
validación y los ajustes privados de la VM no requieren reconstruirla.

### Publicación de la imagen

En GitHub, definir `AUTH_PUBLISH_OWNER` con el propietario autorizado.
Limitar quién puede hacer push a ramas del repositorio y conceder escritura
del paquete GHCR al workflow oficial. El workflow valida ramas y PR. Solo
los pushes autorizados publican `sha-<SHA completo>`. `stable` se actualiza
solo desde el HEAD vigente de `main` después de las verificaciones. Configurar
en GitHub los checks obligatorios `Auth tests`, `Auth gateway` y
`Auth image and TLS integration`. La configuración del repositorio remoto
se realiza fuera del código.

Para la primera publicación, una vez revisada la rama y configurado GitHub,
un push autorizado dispara el workflow:

```sh
git push -u origin tech/auth-container-images
```

La publicación anota el digest en el
resumen de Actions. La VM selecciona `ghcr.io/<owner>/<repo>/auth@sha256:<digest>`.
Si el paquete es privado, autenticar Docker con un token de solo lectura
con acceso al paquete, mediante `docker login ghcr.io --password-stdin`.
Los pasos de preparación y activación están en [Desarrollo](development.md).

Guardar el digest anterior y respaldar PostgreSQL antes de una actualización.
Para recuperar, elegir ese digest y volver a iniciar con el mismo material
JWT y TLS, después de comprobar que el binario anterior admite las migraciones
ya aplicadas. Si no es compatible, usar una imagen correctiva compatible o
coordinar recuperación de datos desde un respaldo. Cambiar la imagen no
revierte el esquema.
