# Desarrollo de Auth en la VM

Desde el repositorio ya aprovisionado en la VM, seleccionar un directorio
privado de material TLS y un archivo de entorno de Auth fuera de `/vagrant`.

```bash
cd /vagrant
export AUTH_RUNTIME_ENV="$HOME/.local/share/sonimbus-auth.env"
export AUTH_PKI_DIR=/etc/sonimbus/auth-dev-pki
python3 scripts/auth/dev/setup-gateway-tls.py
sudo bash scripts/auth/dev/prepare-auth-pki.sh "$AUTH_PKI_DIR"
bash scripts/auth/dev/setup-auth-dev.sh
```

El último comando prepara un entorno nuevo, e indica el directorio de claves
JWT y credenciales. Si existe `services/auth/.env` de la ejecución anterior,
copiar sus valores al archivo protegido indicado por `AUTH_RUNTIME_ENV`.
Conservar HMAC, clave Ed25519, JWKS, `kid`, emisor y configuración de funciones.
Cambiar `DATABASE_URL` a `postgres://auth_service:<contraseña-codificada>@postgres:5432/<base>`,
`REDIS_URL` al puerto interno de `redis:6379` y SMTP a `mailpit:1025`.
Antes de migrar un volumen existente, verificar que `auth_service` puede
administrar el esquema `auth` y su historial SQLx. Si los objetos pertenecen
al administrador anterior, coordinar la corrección con respaldo.

Preparar copias de los tres archivos para el UID numérico 10001. Sustituir
`ORIGEN` por el directorio indicado en la preparación. Los bearer de cada
servicio permanecen en un almacén propio y no se montan en Auth.

```bash
export AUTH_MATERIAL_DIR=/etc/sonimbus/auth-material
sudo install -d -m 0755 "$AUTH_MATERIAL_DIR"
sudo install -o 10001 -g 10001 -m 0400 "$ORIGEN/jwt-private.pem" "$AUTH_MATERIAL_DIR/"
sudo install -o 10001 -g 10001 -m 0400 "$ORIGEN/internal-credentials.json" "$AUTH_MATERIAL_DIR/"
sudo install -m 0444 "$ORIGEN/jwt-public-jwks.json" "$AUTH_MATERIAL_DIR/"
export AUTH_IMAGE='ghcr.io/<owner>/<repo>/auth@sha256:<digest>'
bash scripts/auth/dev/start-auth-dev.sh
```

La preparación de desarrollo habilita la API interna explícitamente. Login
sigue apagado por defecto y se habilita con `AUTH_LOGIN_ENABLED=true` solo
en un entorno desechable. Las demás funciones conservan sus banderas. El
script descarga y ejecuta la imagen elegida y mantiene el esquema y los
volúmenes. Los puertos de Auth no se publican.

Desde Windows, el script `scripts/auth/dev/connect-auth-dev.ps1` mantiene el
túnel de Nginx público (`https://localhost:8443`) y Mailpit (`http://localhost:18025`).
Para diagnóstico interno, ejecutar un cliente temporal en la red de
consumidores, montando únicamente la CA pública y un archivo protegido de
configuración de curl con el bearer del servicio. El archivo debe contener
`header = "Authorization: Bearer …"` y tener permisos de lectura exclusivos.
Enviar un par de UUID de prueba por stdin.

```bash
printf '%s' '{"sid":"12345678-1234-1234-1234-123456789abc","account_id":"12345678-1234-1234-1234-123456789abc"}' |
  docker run --rm -i --user 0 --network team-collaboration-platform_auth_consumers \
    -v "$AUTH_PKI_DIR/public/ca.crt:/ca.crt:ro" \
    -v "$AUTH_PROBE_CONFIG:/probe.conf:ro" curlimages/curl:8.12.1 \
    --cacert /ca.crt --config /probe.conf -H 'Content-Type: application/json' \
    --data-binary @- https://auth-gateway:8444/internal/v1/sessions/check
```

El túnel directo a Auth y las URLs a `localhost:18443` se retiran. Los clientes
internos requieren URL, CA y bearer propios. Core obtiene JWKS mediante el
endpoint HTTPS dedicado sin credencial de sesión. Véanse
[Operación](operations.md) y [Diseño del contenedor](container-design.md).

## Ejecutar la colección interna de Postman

Ejecutar una sola iteración en un entorno de desarrollo desechable con
`AUTH_LOGIN_ENABLED=true`, `AUTH_INTERNAL_ENABLED=true` y Mailpit. Preparar
`NEWMAN_ENV` con la ruta absoluta a un entorno JSON de Postman que contenga
`core_service_token` y `files_service_token` con permiso `sessions:check`.
Guardar el archivo fuera del repositorio y con permisos `0600`.

Desde `/vagrant` en la VM, usar Newman en un contenedor temporal conectado a
`auth_consumers` para las consultas privadas y a `backend` para Mailpit. Un
relay TCP escucha en loopback del contenedor temporal y lleva el TLS público
intacto a Nginx en el puerto `443`. La URL pública verifica el SAN `127.0.0.1`
del certificado de desarrollo. La URL privada verifica `auth-gateway` en
`8444`. El contenedor no publica puertos.

```bash
docker pull postman/newman:alpine
(
  umask 077
  ca_bundle=$(mktemp)
  trap 'rm -f -- "$ca_bundle"' EXIT
  cat "${GATEWAY_TLS_DIR:-$HOME/.local/share/sonimbus-gateway-dev}/ca.crt" > "$ca_bundle"
  sudo cat "$AUTH_PKI_DIR/public/ca.crt" >> "$ca_bundle"

  project=${COMPOSE_PROJECT_NAME:-team-collaboration-platform}
  docker run --rm -i --user "$(id -u):$(id -g)" \
    --network "${project}_auth_consumers" --network "${project}_backend" \
    -v "$PWD/postman/automated/auth-internal.postman_collection.json:/collection.json:ro" \
    -v "${NEWMAN_ENV:?Indica la ruta al entorno JSON}:/environment.json:ro" \
    -v "$ca_bundle:/ca-bundle.pem:ro" \
    --entrypoint node postman/newman:alpine - <<'JS'
const net = require('node:net');
const { spawn } = require('node:child_process');
const relay = net.createServer(client => {
  const upstream = net.connect(443, 'auth-gateway');
  client.on('error', () => upstream.destroy());
  upstream.on('error', () => client.destroy());
  client.pipe(upstream).pipe(client);
});
relay.listen(8443, '127.0.0.1', () => {
  const run = spawn('newman', ['run', '/collection.json', '-e', '/environment.json',
    '--ssl-extra-ca-certs', '/ca-bundle.pem', '--delay-request', '150',
    '--bail', 'failure'], { stdio: 'inherit' });
  run.on('exit', code => process.exit(code ?? 1));
  run.on('error', () => process.exit(1));
});
JS
)
```

El bundle contiene únicamente las CA públicas. Newman conserva la
verificación de cadena y nombre. [Configuración TLS de Newman](https://github.com/postmanlabs/newman#trusted-ca)

## HTTPS del gateway y callback Google

La CA del gateway es independiente de la API interna. El script
`setup-gateway-tls.py` conserva CA y claves exclusivamente en
`~/.local/share/sonimbus-gateway-dev`, con directorio `0700` y archivos `0600`.
Nginx recibe solo su certificado y clave de servidor, mediante montajes de solo
lectura. La exportación `secrets/gateway-dev/ca.crt` contiene únicamente la CA
pública y permanece ignorada por Git.

La CA dura un año; el certificado de servidor dura 30 días e incluye `localhost`
y `127.0.0.1`. Al ejecutar explícitamente el preparador, conserva certificados
válidos y renueva el del servidor cuando quedan menos de 24 horas o no supera
la validación. Una CA con
menos de 30 días restantes exige renovación operativa explícita; el script no
sustituye silenciosamente la raíz de confianza. Tras renovar el certificado,
Nginx debe reiniciarse para cargarlo.

Tras renovar la hoja pública, recrear Nginx con los tres archivos Compose
para que vuelva a montar el certificado actualizado y conserve las entradas
privadas:

```bash
cd /vagrant
python3 scripts/auth/dev/setup-gateway-tls.py
export GATEWAY_TLS_DIR="$HOME/.local/share/sonimbus-gateway-dev"
docker compose --env-file infrastructure/.env \
  -f infrastructure/compose.yaml -f infrastructure/compose.auth-tls.yaml \
  -f infrastructure/compose.auth.yaml up -d --no-deps --force-recreate nginx
docker compose --env-file infrastructure/.env \
  -f infrastructure/compose.yaml -f infrastructure/compose.auth-tls.yaml \
  -f infrastructure/compose.auth.yaml exec -T nginx nginx -t
```

Para confiar en esta CA en el almacén del usuario actual de Windows:

```powershell
.\scripts\auth\dev\trust-gateway-dev-ca.ps1
.\scripts\auth\dev\connect-auth-dev.ps1
```

El primer comando agrega una raíz de confianza de desarrollo al usuario actual;
no modifica el almacén de equipo. No se ejecuta con certificados de terceros.
Para retirarla, se elimina de `Cert:\CurrentUser\Root` la huella mostrada por
el script. Postman y clientes con almacén propio importan esta misma CA pública,
manteniendo habilitada la validación TLS.

Google debe registrar exactamente esta URI de redireccionamiento autorizada:

```text
https://localhost:8443/api/v1/auth/google/callback
```

`AUTH_GOOGLE_CALLBACK_URL` utiliza el mismo valor. El cliente inicia el recorrido
del navegador en este origen HTTPS para que la cookie segura de correlación
regrese al callback. El puerto TLS de Compose se publica solo en loopback de la VM y el túnel
lo lleva a loopback de Windows; no se agrega exposición en la red local.

El acceso OAuth usa HTTPS desde el inicio. Un despliegue utiliza su propio
dominio, certificado público y URI de retorno registrada.


## Prueba manual de Google con una cuenta real

Con Google habilitado en Auth, las credenciales configuradas, el callback
registrado y el túnel HTTPS activo, Windows puede ejecutar:

```powershell
python scripts/auth/dev/smoke-google-login.py
```

El receptor temporal usa `sonimbus://auth/google`, por lo que el destino
`desktop` debe conservar esa URL en `AUTH_GOOGLE_RETURN_TARGETS`. El script se
niega a reemplazar un manejador `sonimbus` existente. Si no existe, registra uno
para el usuario actual durante la prueba y lo elimina al terminar. La aplicación
de escritorio mantiene su integración independiente de este receptor.

La selección de cuenta y el consentimiento se realizan en el navegador del
sistema. Cuando este solicita abrir Sonimbus, se permite la apertura del receptor
local. El script conserva el secreto del intento, PKCE y los tokens solo en
memoria; comprueba exchange, sesión autenticada, rechazo del canje repetido,
renovación y revocación. Cierra la sesión de prueba al terminar. La cuenta creada
permanece en la base de desarrollo; el login puede reemplazar una sesión desktop
previa de esa misma cuenta, según la política habitual del servicio.

La prueba no solicita contraseñas de Google en terminal ni imprime tokens.
Un correo ya verificado en otra cuenta Sonimbus produce `account-link-required`;
ese caso requiere el flujo explícito de vinculación desde la cuenta existente.
El receptor espera hasta nueve minutos. Debe permitirse que finalice para retirar
su registro temporal; no se utiliza como manejador permanente de escritorio.


Si se requiere vincular una cuenta existente, la ejecución debe solicitarlo
explícitamente:

```powershell
python scripts/auth/dev/smoke-google-login.py --link
```

Este modo abre un diálogo local para las credenciales de Sonimbus, inicia una
sesión con contraseña y solicita la vinculación autenticada. Después comprueba
la conexión, cierra esa sesión y abre un nuevo recorrido Google, verificando que
el login corresponde al mismo `account_id`. El correo y la contraseña no se
escriben en archivos ni argumentos de procesos. La vinculación permanece en la
cuenta; solo se cierran las sesiones creadas por la prueba. Si Google presenta
selector de cuentas en ambos recorridos, debe elegirse la misma identidad.
