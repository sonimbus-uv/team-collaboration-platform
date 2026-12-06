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

Android es la plataforma móvil del MVP. Desde `clients/mobile`, conecta un dispositivo y ejecuta lo siguiente con la URL HTTPS del gateway de pruebas.

```sh
flutter pub get
flutter devices
flutter run -d ID_DEL_DISPOSITIVO --dart-define=AUTH_BASE_URL=https://gateway.example.com
```

El APK usa ese mismo gateway para subir y descargar adjuntos, consultar los
grupos y conectarse al chat por WebSocket. Si Core tiene otra entrada pública
HTTPS, define también `CORE_BASE_URL` al compilar. Android abre el selector de
documentos del sistema para adjuntar archivos y elegir dónde guardarlos.
