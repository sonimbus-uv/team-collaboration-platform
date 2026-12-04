# Servicio Auth

Auth administra cuentas, registro y verificación de correo, contraseñas, sesiones
y emisión de tokens. PostgreSQL es la autoridad de cuentas y sesiones; Redis
coordina la protección distribuida. El servicio utiliza Rust, Axum, Tokio y SQLx.

## Documentación

| Documento | Contenido y audiencia |
|---|---|
| [Desarrollo en Vagrant](docs/development.md) | Arrancar Auth, acceder desde Windows y Android y configurar HTTPS y Google |
| [Configuración](docs/configuration.md) | Variables, secretos y funciones que requieren activación |
| [Arquitectura](docs/architecture.md) | Flujos internos, persistencia, migraciones y concurrencia |
| [Operación](docs/operations.md) | Redes, certificados, actualización, recuperación y eventos Auth–Core |
| [Pruebas](docs/testing.md) | Preparar entornos aislados y ejecutar Rust, Clippy y Newman |
| [Aceptación del MVP en Vagrant](docs/acceptance-mvp-2026-12-03.md) | Candidata probada, resultados y validaciones pendientes de esa ejecución |
| [API pública](../../contracts/auth/public-api.md), [API interna](../../contracts/auth/internal-api.md) y [tokens](../../contracts/auth/tokens.md) | Acuerdos para clientes y servicios consumidores |

## Estado funcional

El backend incluye registro por intento y código, login, rotación de refresh,
logout, JWT/JWKS, cambio y recuperación de contraseña, y consulta privada de
sesiones por HTTPS. El overlay proporciona entradas HTTPS separadas en Nginx.
Con `AUTH_AMQP_URL` configurada, Auth publica la revocación y los cambios de
perfil hacia los consumidores de RabbitMQ. Véase la [operación de eventos](docs/operations.md#publicación-de-eventos-y-transición-de-perfiles).

Login, contraseñas y API interna tienen banderas independientes. Login y
contraseñas permanecen deshabilitados por defecto; el script de desarrollo
aprovisiona credenciales para la entrada privada del overlay. La revisión de cuentas
heredadas y de enumeración sigue siendo una condición para habilitación productiva.

El [contrato Google y correo de contacto v1.0](../../contracts/auth/public-api.md#google-y-correo-de-contacto)
define el diseño aprobado. El esquema, adaptador OIDC y login Google están
implementados con activación explícita, junto con vinculación, conexiones y
reautenticación por contraseña. La verificación general de contacto y el worker
de avisos están implementados con banderas independientes, apagadas por defecto.
Consulta la [aceptación del MVP](docs/acceptance-mvp-2026-12-03.md) para ver los
entornos probados y los casos pendientes. Los requisitos se mantienen en
[requisitos de Auth](../../docs/requirements/requisitos.md#identidad-y-acceso--auth).

## Mantenimiento documental

Los contratos contienen entradas, respuestas, errores y garantías observables.
Las guías del servicio describen implementación y operación, enlazando al contrato
correspondiente sin repetir sus tablas HTTP. Los [ADR](../../docs/decisions/README.md)
conservan decisiones y alternativas. Los resultados de una ejecución se registran
en el PR o informe correspondiente.

Cada cambio de comportamiento actualiza su fuente documental principal y los
enlaces afectados. Los valores de referencia se mantienen en
[.env.example](.env.example), las estructuras HTTP en OpenAPI y las versiones de
dependencias en [Cargo.toml](Cargo.toml) y [Cargo.lock](Cargo.lock).
