# Cliente móvil

**Responsable principal:** `@roluva`

## Responsabilidad

Aplicación móvil de Sonimbus: interfaz de usuario, funcionamiento sin conexión y comunicación con el backend a través del gateway (REST y WebSocket). Incluye la voz con LiveKit.

Prioriza comunicación, consulta y participación básica (RES-05); la administración detallada se concentra en el escritorio (RES-06). El alcance propuesto por caso de uso está en [`docs/requirements/`](../../docs/requirements/README.md#cliente-móvil).

## Stack

- Flutter y Dart.
- SQLite mediante Drift para almacenamiento local y funcionamiento sin conexión.
- SDK oficial de LiveKit para Flutter (D-01).

## Fuera de alcance

- Lógica de negocio que pertenece a los servicios (permisos, validaciones de dominio).
- Generación de tokens de LiveKit: el cliente los recibe de Core (D-15).
- Notificaciones push: fase posterior.

## Contratos que consume

- [`contracts/openapi/`](../../contracts/openapi/)
- [`contracts/events/`](../../contracts/events/)

## Ejecutar en Android

### Emulador con la VM local

Al preparar la VM, ejecuta como usuario `vagrant` desde `/vagrant`:

```sh
python3 scripts/auth/dev/setup-gateway-tls.py
```

El script reutiliza la CA de esa VM y copia su certificado público al asset local
`clients/mobile/assets/development/gateway-ca.crt`, excluido de Git. Repite este
paso si cambias de VM o de CA y vuelve a compilar el cliente.

1. En la VM, con las variables de Auth configuradas, ejecuta
   `bash scripts/auth/dev/start-auth-dev.sh --published`.
2. En PowerShell, desde la raíz del repositorio, abre el túnel con
   `.\scripts\auth\dev\connect-auth-dev.ps1` y deja la terminal abierta.
3. Con el emulador iniciado, ejecuta `adb -s emulator-5554 reverse tcp:8443 tcp:8443`.
4. Desde `clients/mobile`, ejecuta:

   ```sh
   flutter run --flavor development -d emulator-5554 --dart-define=AUTH_BASE_URL=https://localhost:8443
   ```

El reenvío permite usar el nombre TLS `localhost` desde Android. El certificado
generado cubre `localhost` y `127.0.0.1`. Usar `10.0.2.2` o una IP de la LAN
en la URL falla la validación del nombre. Tras reiniciar el emulador, repite el
reenvío. Si solo cierras Flutter, basta con repetir el último comando.

### Teléfono físico

Usa el dominio de pruebas con un certificado válido para ese dominio y de
confianza para Android. Comprueba que el teléfono puede abrir
`https://auth-pruebas.sonimbus.app/health`. Si sirves el dominio desde la VM
en la LAN, configura el DNS de pruebas para apuntar a la IPv4 privada del PC
y abre el túnel con `connect-auth-dev.ps1 -LanAddress <IPv4-del-PC>`
una vez configurado el certificado del dominio en el gateway.

Desde `clients/mobile`, identifica el teléfono con `flutter devices` y ejecuta:

```sh
flutter run --flavor production -d ID_DEL_TELEFONO --dart-define=AUTH_BASE_URL=https://auth-pruebas.sonimbus.app
```

### APK de producción

`production` es el flavor predeterminado y usa la confianza TLS del sistema.
Desde `clients/mobile`, define la URL HTTPS del entorno de destino al compilar:

```sh
flutter build apk --release --flavor production --dart-define=AUTH_BASE_URL=https://gateway.example.com
```

El APK usa ese mismo gateway para subir y descargar adjuntos, consultar los
grupos y conectarse al chat por WebSocket. Si Core tiene otra entrada pública
HTTPS, define también `CORE_BASE_URL` al compilar. Android abre el selector de
documentos del sistema para adjuntar archivos y elegir dónde guardarlos.
