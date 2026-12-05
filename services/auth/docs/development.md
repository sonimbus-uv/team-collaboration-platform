# Desarrollo de Auth en la VM

Desde la raíz del repositorio, arranca Vagrant y abre una sesión con `vagrant ssh`.
Dentro de la VM, selecciona un directorio privado para TLS y un archivo de
entorno de Auth fuera de `/vagrant`.

```powershell
vagrant up --provider=virtualbox
vagrant ssh
```

## Arranque de Auth y Nginx

Comprueba que `infrastructure/.env` tenga valores para `RABBITMQ_ADMIN_PASSWORD`,
`RABBITMQ_AUTH_PASSWORD` y `RABBITMQ_CORE_PASSWORD`. Compose valida las variables
de `compose.yaml` incluso con el perfil `broker` desactivado. Si tu VM es anterior
a la incorporación de RabbitMQ, añade las tres entradas al archivo existente.
Para un broker nuevo, genera tres secretos distintos con `openssl rand -hex 32`.
Si el volumen de RabbitMQ ya está inicializado, recupera las credenciales de ese
entorno y usa los mismos valores de servicio en las URL AMQP cuando habilites
[los eventos de Auth y Core](operations.md#publicación-de-eventos-y-transición-de-perfiles).

Si reutilizas `services/auth/.env`, copia primero su configuración a la ruta
privada de `AUTH_RUNTIME_ENV` y conserva las claves e identificadores de JWT, los
secretos HMAC y las banderas. Configura `DATABASE_URL` con el rol `auth_service`
y el host `postgres:5432`, `REDIS_URL` con `redis:6379` y SMTP con `mailpit:1025`.
Antes de arrancar con un volumen existente, revisa el esquema, el historial SQLx
y el respaldo según [actualización y recuperación](operations.md#actualización-y-recuperación).

```bash
cd /vagrant
export AUTH_RUNTIME_ENV="$HOME/.local/share/sonimbus-auth.env"
export AUTH_PKI_DIR=/etc/sonimbus/auth-dev-pki
export GATEWAY_TLS_DIR="$HOME/.local/share/sonimbus-gateway-dev"
python3 scripts/auth/dev/setup-gateway-tls.py
sudo bash scripts/auth/dev/prepare-auth-pki.sh "$AUTH_PKI_DIR"
bash scripts/auth/dev/setup-auth-dev.sh
```

El último comando prepara un entorno nuevo e indica el directorio de claves
JWT y credenciales. Prepara copias de los tres archivos para el UID `10001`.
Si reutilizas el entorno, usa el directorio de material de la ejecución previa.
Los bearer de los consumidores permanecen en sus propios almacenes.

```bash
ORIGEN='/ruta/al/directorio-de-material'
export AUTH_MATERIAL_DIR=/etc/sonimbus/auth-material
sudo install -d -m 0755 "$AUTH_MATERIAL_DIR"
sudo install -o 10001 -g 10001 -m 0400 "$ORIGEN/jwt-private.pem" "$AUTH_MATERIAL_DIR/"
sudo install -o 10001 -g 10001 -m 0400 "$ORIGEN/internal-credentials.json" "$AUTH_MATERIAL_DIR/"
sudo install -m 0444 "$ORIGEN/jwt-public-jwks.json" "$AUTH_MATERIAL_DIR/"
```

Selecciona el digest publicado por el workflow de Auth. Si el paquete es
privado, inicia sesión en GHCR con un token de lectura antes del arranque.
La imagen debe incluir todas las migraciones registradas en la base. Si vas a
reiniciar la candidata del MVP, usa la [configuración con la que se probó](#reiniciar-la-candidata-del-mvp).

```bash
export AUTH_IMAGE='ghcr.io/<owner>/<repo>/auth@sha256:<digest>'
bash scripts/auth/dev/start-auth-dev.sh --published
```

Para probar el código de tu checkout sin publicar una imagen, ejecuta el
siguiente bloque en la VM después de preparar el entorno y los montajes. Usa un
volumen de pruebas si el esquema existente debe conservarse.

```bash
cd /vagrant
docker build --platform linux/amd64 -t sonimbus-auth:dev services/auth
export AUTH_IMAGE=sonimbus-auth:dev
cd infrastructure
docker compose --env-file .env -f compose.yaml -f compose.auth-tls.yaml \
  -f compose.auth.yaml up -d --no-build --wait auth nginx mailpit
```

Si usas el certificado local de desarrollo, comprueba el gateway desde la VM
con la CA generada por el script de preparación.

```bash
curl --fail --cacert "$HOME/.local/share/sonimbus-gateway-dev/ca.crt" \
  https://127.0.0.1:8443/health
```

La preparación de desarrollo habilita la API interna explícitamente. Login
sigue apagado por defecto y se habilita con `AUTH_LOGIN_ENABLED=true` solo
en un entorno desechable. Las demás funciones conservan sus banderas. El
script descarga y ejecuta la imagen elegida y mantiene el esquema y los
volúmenes. Los puertos de Auth no se publican.

### Reiniciar la candidata del MVP

En la VM del ensayo, `$HOME/.local/share/sonimbus-auth-mvp-acceptance/compose.env`
selecciona la imagen local de la candidata, el certificado del dominio de pruebas
y la configuración de eventos. El script selecciona este entorno cuando el
archivo existe. Para recuperar Auth y Nginx en la VM de aceptación:

```bash
cd /vagrant
bash scripts/auth/dev/start-auth-dev.sh
```

Para usar una imagen publicada en esa VM, selecciona un digest compatible con
la base según el [arranque de Auth y Nginx](#arranque-de-auth-y-nginx) y usa
`--published`.

### Acceso y diagnóstico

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

Los clientes internos usan su URL, CA y bearer propios. Core obtiene JWKS en la
entrada HTTPS dedicada descrita en [redes y entradas HTTPS](operations.md#redes-y-entradas-https).

## Ejecutar las colecciones con Newman

Ejecuta una iteración por colección en un entorno desechable con Mailpit y
`AUTH_LOGIN_ENABLED=true`, `AUTH_PASSWORDS_ENABLED=true` y
`AUTH_INTERNAL_ENABLED=true`. Para la colección interna, prepara
`NEWMAN_ENV` con la ruta absoluta a un entorno JSON de Postman que contenga
`core_service_token` y `files_service_token` con permiso `sessions:check`.
Guardar el archivo fuera del repositorio y con permisos `0600`.

Desde `/vagrant` en la VM, usar Newman en un contenedor temporal conectado a
`auth_consumers` para las consultas privadas y a `backend` para Mailpit. Un
relay TCP escucha en loopback del contenedor temporal y lleva el TLS público
intacto a Nginx en el puerto `443`. La URL pública verifica el SAN `127.0.0.1`
del certificado de desarrollo. La URL privada verifica `auth-gateway` en
`8444`. El contenedor no publica puertos.
Este ejemplo usa el certificado local de desarrollo. Si Nginx ya presenta el
certificado del dominio de pruebas, usa ese nombre como `base_url` y su CA de
confianza desde una red que alcance el gateway.

```bash
docker pull postman/newman:alpine
(
  umask 077
  ca_bundle=$(mktemp)
  trap 'rm -f -- "$ca_bundle"' EXIT
  cat "${GATEWAY_TLS_DIR:-$HOME/.local/share/sonimbus-gateway-dev}/ca.crt" > "$ca_bundle"
  sudo cat "$AUTH_PKI_DIR/public/ca.crt" >> "$ca_bundle"

  project=${COMPOSE_PROJECT_NAME:-team-collaboration-platform}
  for collection in auth-local auth-internal auth-passwords; do
    docker run --rm -i --user "$(id -u):$(id -g)" \
      --network "${project}_auth_consumers" --network "${project}_backend" \
      -v "$PWD/postman/automated/$collection.postman_collection.json:/collection.json:ro" \
      -v "${NEWMAN_ENV:?Indica la ruta al entorno JSON}:/environment.json:ro" \
      -v "$ca_bundle:/ca-bundle.pem:ro" \
      --entrypoint node postman/newman:alpine - <<'JS' || exit "$?"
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
    '--env-var', 'base_url=https://127.0.0.1:8443',
    '--env-var', 'mailpit_url=http://mailpit:8025',
    '--env-var', 'internal_url=https://auth-gateway:8444',
    '--ssl-extra-ca-certs', '/ca-bundle.pem', '--delay-request', '1000',
    '--bail', 'failure'], { stdio: 'inherit' });
  run.on('exit', code => process.exit(code ?? 1));
  run.on('error', () => process.exit(1));
});
JS
  done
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

### HTTPS en la red de pruebas de Windows y Android

1. En la zona DNS de `sonimbus.app`, crea un registro `A` con el nombre
   `auth-pruebas` y la IPv4 de la interfaz de Windows en la red de pruebas.
   Si cambia la IP al pasar al hotspot, actualiza el registro. Si hay un CNAME
   creado específicamente para `auth-pruebas`, reemplázalo por el registro `A`.
2. Emite un certificado de confianza pública para `auth-pruebas.sonimbus.app`
   con el desafío DNS-01. El cliente ACME indica el valor del registro `TXT`
   `_acme-challenge.auth-pruebas`. Guarda la cadena completa como `gateway.crt`
   y la clave como `gateway.key` en `~/.local/share/sonimbus-gateway-shared`
   dentro de la VM, fuera de `/vagrant`. Usa permisos `0700` para el directorio
   y `0600` para la clave. Tras cada renovación, recrea Nginx con la cadena y la
   clave actualizadas.
3. Registra `https://auth-pruebas.sonimbus.app/api/v1/auth/google/callback` como
   URI de redireccionamiento autorizada del cliente OAuth web en Google Cloud.
   Conserva `https://localhost:8443/api/v1/auth/google/callback` para poder
   volver al modo local de Windows. Cada instancia de Auth usa una URI a la vez.
4. En el archivo protegido indicado por `AUTH_RUNTIME_ENV`, configura
   `AUTH_GOOGLE_CALLBACK_URL` con el callback compartido. En
   `AUTH_GOOGLE_RETURN_TARGETS`, incluye `desktop` y `mobile` conservando los
   demás destinos existentes. Ambos vuelven a `sonimbus://auth/google`, con sus
   respectivos valores de `client_type`. Con la configuración de Compose ya
   aprovisionada en Vagrant, selecciona el certificado y recrea Auth y Nginx.
   Usa los mismos archivos, perfiles y nombre de proyecto de la ejecución
   activa, incluido `compose.auth-events.yaml` si está habilitado.

   ```bash
   cd /vagrant
   export GATEWAY_TLS_DIR="$HOME/.local/share/sonimbus-gateway-shared"
   docker compose --env-file infrastructure/.env \
     -f infrastructure/compose.yaml -f infrastructure/compose.auth-tls.yaml \
     -f infrastructure/compose.auth.yaml up -d --no-deps --force-recreate auth nginx
   ```

5. En Windows, cierra el túnel anterior antes de iniciar el túnel con la IP
   configurada en DNS. Sustituye la IP del ejemplo por la de la interfaz de
   pruebas. Mantén la terminal abierta.
   El script verifica HTTPS en Vagrant antes de abrir el puerto 443 en esa
   interfaz. Los puertos de Mailpit y los demás reenvíos quedan en loopback.

   ```powershell
   .\scripts\auth\dev\connect-auth-dev.ps1 -LanAddress 192.168.1.71
   ```

6. Abre `https://auth-pruebas.sonimbus.app/health` desde el teléfono conectado a
   la misma red. Si el firewall de Windows bloquea el puerto 443, permite solo
   conexiones desde la subred de pruebas hacia esa interfaz. Usa el dominio
   compartido como origen de Auth y Google en los clientes durante esta prueba.
   Para volver al modo local, restaura el callback de localhost y
   `GATEWAY_TLS_DIR="$HOME/.local/share/sonimbus-gateway-dev"`, recrea Auth y
   Nginx con el mismo Compose y ejecuta el túnel sin `-LanAddress`.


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
