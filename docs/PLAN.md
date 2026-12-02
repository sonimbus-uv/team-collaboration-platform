# Plan de trabajo

Equipo, reparto de módulos, fases de implementación y tareas abiertas de Sonimbus. Es la referencia para saber quién hace qué y qué sigue.

- Qué debe hacer el sistema: [`docs/requirements/`](requirements/).
- Cómo está construido: [`docs/architecture/`](architecture/).
- Por qué se decidió así: [`docs/decisions/`](decisions/).

## Equipo

| Integrante | GitHub | CODEOWNERS |
|---|---|---|
| Guillermo Velázquez Rosiles | [@Maple-M136279841](https://github.com/Maple-M136279841) | Sí |
| Claudio Josué Trujillo Zepeda | [@tuzc0](https://github.com/tuzc0) | Sí |
| Rodrigo Luna Vázquez | [@roluva](https://github.com/roluva) | Sí (miembro) |

**Catedrático:** Dr. Saúl Domínguez-Isidro.

| Materia | NRC | Responsabilidad en el proyecto |
|---|---|---|
| Desarrollo de Sistemas en Red | 20226 | Aplicación de servicios (API) y cliente rico de escritorio |
| Despliegue de Software | 20222 | Cliente móvil y despliegue con contenedores sobre GNU/Linux |

## Reparto de módulos

Cada módulo tiene un responsable principal, indicado también en su `README.md`. El responsable decide dentro de su módulo y es quien lo implementa; los cambios de contrato se acuerdan en `contracts/` antes de implementarse.

| Módulo | Ruta | Responsable |
|---|---|---|
| Cliente de escritorio (incluye el fork de LiveKit) | `clients/desktop/` | @Maple-M136279841 |
| Core Service | `services/core/` | @Maple-M136279841 |
| File Service | `services/files/` | @Maple-M136279841 |
| Esquemas CQL de ScyllaDB | `database/scylla/` | @Maple-M136279841 |
| Auth Service | `services/auth/` | @tuzc0 |
| API Gateway | `gateway/nginx/` | @tuzc0 |
| Infraestructura, VM y LiveKit | `infrastructure/`, `Vagrantfile`, `scripts/` | @Maple-M136279841 (desde el 2026-10-21) |
| Inicialización de PostgreSQL | `database/postgres/` | @Maple-M136279841 (desde el 2026-10-21) |
| Cliente móvil | `clients/mobile/` | @roluva |
| Report Service | `services/reports/` | @roluva |
| Contratos | `contracts/` | El dueño de cada servicio escribe el suyo |
| Documentación general | `docs/` | Todo el equipo |

### Revisión

`.github/CODEOWNERS` asigna como revisores a @Maple-M136279841 y @tuzc0 en todo el repositorio, y `main` exige una aprobación. Mientras @roluva no sea codeowner, sus PR los revisa cualquiera de los dos, y él puede revisar PR de otros, aunque su aprobación no cuente para la regla de `main`.

## Calendario hacia la expo

Expo: **jueves 2026-12-10**. Congelamiento del código: **lunes 2026-12-07** (después solo se corrigen errores y se ensaya). Alcance de la demo: recorrido completo de Fase 5, voz y video de cámara con LiveKit (CU-22, D-31) y archivos. La voz va primero y la cámara después, cuando el cierre del fork esté confirmado. La pantalla compartida queda aparte (T-15).

| Semana | Fechas | Objetivo | Hito |
|---|---|---|---|
| 1 | 2026-11-18 a 11-23 | Integrar `main` en escritorio; cola local SQLite y reconexión; LiveKit en Compose con puertos validados (T-03 RabbitMQ en paralelo) | Dos clientes conversan con reconexión |
| 2 | 2026-11-24 a 11-30 | Voz: token de LiveKit en Core (D-15) con permisos explícitos, participantes y micrófono; fork de LiveKit con el cierre corregido (T-14) en el escritorio (SIM-05); File Service con MinIO (SIM-04) | Llamada de voz entre dos clientes |
| 3 | 2026-12-01 a 12-07 | Roles y permisos (CU-14, CU-15); perfil de producción del `compose`, TLS y puertos; video de cámara (D-31) si T-14 queda confirmada; congelamiento el 12-07 | `docker compose up` en *healthy* |
| Ensayo | 2026-12-08 y 12-09 | Ensayo completo en la laptop servidor, respaldos y plan de contingencia | Demo ensayada |
| Expo | 2026-12-10 | Demostración | — |

Se difieren a después de la expo si no alcanzan: Report Service (CU-29, CU-30), notificaciones (CU-31), proyectos y tareas (CU-25 a CU-28) y cliente móvil, salvo que @roluva los tenga avanzados.

## Fases

Estado al 2026-11-18. ✅ hecho · 🟡 en curso o parcial · ⬜ pendiente.

### Fase 1. Repositorio y organización — 🟡

- ✅ Monorepo con `clients/`, `services/`, `gateway/`, `contracts/`, `database/`, `infrastructure/` y `docs/`.
- ✅ Convención de ramas y Conventional Commits ([`CONTRIBUTING.md`](../CONTRIBUTING.md)).
- ✅ README, `.gitignore` y `.env.example` sin secretos.
- ✅ Documentación de requisitos, arquitectura y decisiones dentro del repositorio.
- 🟡 `services/reports/` existe solo como README (falta decidir su lenguaje).
- ⬜ Tablero de tareas con los casos de uso como *issues* (T-11).
- ⬜ Integración continua con GitHub Actions (T-07).

### Fase 2. Entorno de cada integrante — 🟡

- ⬜ VM de Vagrant funcionando para los tres integrantes (D-14).
- ⬜ Java 21 como predeterminado (no compilar con JDK 24).
- 🟡 Rust ✅ y Erlang/Elixir ✅ (versiones fijadas en `.tool-versions`, instalados con `mise`) en el aprovisionamiento de la VM; Flutter según el módulo de cada quien.
- ⬜ Herramientas: `mkcert`, `grpcurl`, `cqlsh`, `psql` y Postman o Bruno.

### Fase 3. Infraestructura en Docker Compose — 🟡 (@Maple-M136279841 desde el 2026-10-21)

- ✅ PostgreSQL, Redis, Mailpit y MinIO con volúmenes con nombre.
- ✅ Base de mensajes: ScyllaDB 2026.3.4 con memoria acotada (T-01); verificado en la VM el 2026-10-27.
- ✅ Esquema y usuario por servicio en PostgreSQL (T-04); verificado en la VM el 2026-10-27 (permisos por esquema y acceso de `core_service`).
- ✅ *Keyspace* de ScyllaDB creado por script de inicio (`scylla-init`).
- ⬜ RabbitMQ con plugin de administración y archivo de definiciones (T-03).
- 🟡 *Bucket* de MinIO creado al iniciar; implementado, falta verificarlo en la VM.
- ⬜ LiveKit con los puertos validados en la PoC.
- ⬜ Nginx: TLS con `mkcert`, rutas REST, `upgrade` de WebSocket, `limit_req` y `client_max_body_size`.
- 🟡 `healthcheck` en PostgreSQL, Redis, Mailpit, ScyllaDB y MinIO; falta Nginx.
- ⬜ **Hito:** `docker compose up` deja todo en estado *healthy*.

### Fase 4. Contratos — 🟡

- ⬜ Diagrama entidad-relación de PostgreSQL por servicio.
- ⬜ Tablas de ScyllaDB.
- ⬜ OpenAPI de Auth y Core (`/api/v1`).
- ⬜ Archivos `.proto` (`checkAccess` y, si aplica, transferencia de archivos).
- ⬜ Protocolo de WebSocket: canales de Phoenix y formato de cada evento.
- ⬜ Formato común de errores (Problem Details) y paginación por cursor.
- ⬜ Esquema JSON de cada evento de RabbitMQ.

### Fase 5. Primer recorrido completo — 🟡

CU-01, CU-03, CU-08, CU-11, CU-16 y CU-20.

- ✅ **Auth** (@tuzc0): identidad federada con Google, contactos verificados, recuperación de contraseña, avisos de seguridad y comprobación de sesión (#55, fusionado). Pendiente verificarlo contra el recorrido completo.
- ✅ **Core** (@Maple-M136279841): grupos, invitaciones, canales y mensajes en tiempo real (#51, fusionado). Por confirmar contra el código: cupo atómico, idempotencia e historial paginado.
- 🟡 **Escritorio** (@Maple-M136279841): ✅ inicio de sesión, grupos, canales y chat con Core (commit local `a5d1838`, sin PR); ⬜ cola local en SQLite y reconexión automática.
- ⬜ **Hito:** dos clientes de escritorio conversan a través de Nginx.

### Fase 6. Resto del MVP — ⬜ (voz y archivos primero; ver el calendario)

- Auth: inicio con Google (CU-04), recuperación de contraseña (CU-05), perfil y evento `user.updated` (CU-07).
- Core: roles, permisos y moderación con invalidación de la caché de permisos (CU-14, CU-15); configurar, archivar, eliminar y abandonar grupo (CU-09, CU-12); invitaciones y canales (CU-10, CU-13); respuestas, reacciones, edición y eliminación (CU-17 a CU-19); proyectos y tareas con control optimista por versión (CU-25 a CU-28); notificaciones internas (CU-31).
- Voz y video (CU-22, D-31): VoiceService emite el token de LiveKit con `canPublish`, `canSubscribe` y `canPublishSources` explícitos (micrófono y cámara); lista de participantes, estado del micrófono y de la cámara; desconexión al expulsar. Sin pantalla compartida (T-15).
- File Service (CU-23, CU-24): MinIO, vistas previas, estado pendiente con limpieza periódica, listado de archivos compartidos.
- Report Service (CU-29, CU-30): consumo de eventos, agregados y consultas; exportación a PDF y CSV (prioridad baja).

### Fase 7. Cliente móvil — ⬜ (@roluva)

- Flutter con Drift sobre la misma API.
- Funciones priorizadas según RES-05 (ver el alcance del móvil en [`docs/requirements/`](requirements/README.md#cliente-móvil)).
- Voz con el SDK oficial de LiveKit para Flutter.

### Fase 8. Calidad y verificación — ⬜

- Pruebas unitarias de la lógica de negocio y de integración contra la infraestructura real.
- Pruebas de los 8 escenarios de concurrencia ([`docs/architecture/`](architecture/README.md#escenarios-de-concurrencia)).
- Prueba de carga para RNF-REN-01 (menos de 2 s), por ejemplo con k6.
- Logs estructurados sin datos sensibles (RNF-SEG-04).
- Evidencia guardada de cada prueba.

### Fase 9. Despliegue y expo — ⬜

Ver [`docs/deployment/`](deployment/).

### Fase 10. Documentación — 🟡

- 🟡 Documento de diseño con las vistas 4+1 actualizadas a D-01 a D-15.
- ⬜ Reporte detallado de la PoC de voz.
- ⬜ Documentación de la API generada desde OpenAPI.
- ⬜ Documento de despliegue.

## Tareas abiertas

Detectadas en la revisión del repositorio del 2026-10-07. Cada una debe convertirse en *issue* con la plantilla de tarea técnica.

| ID | Tarea | Módulo | Responsable |
|---|---|---|---|
| T-01 | ✅ Reemplazar `cassandra:5.0.9` por ScyllaDB en `compose.yaml`, con memoria acotada (`--smp 1 --memory ... --overprovisioned 1`); conservar el perfil `messaging` y renombrar el volumen. Además `--reserve-memory 250M` y límite de 1200m: con 1g ScyllaDB no arrancaba. La variante de #47 (`2026.1.15`, 1G, límite 1536M, sin `--reserve-memory`) tampoco arranca (comprobado el 2026-10-29) | `infrastructure` | @Maple-M136279841 |
| T-02 | Alinear valores entre `infrastructure/.env.example` (`team_platform` / `team_platform_user`), los valores por defecto de `compose.yaml` y `services/auth/.env.example` (`team_collaboration` / `team_user`); agregar las variables que faltan (`POSTGRES_PORT`, `REDIS_PORT`, memoria de ScyllaDB). 🟡 Infraestructura alineada a `team_collaboration` / `team_user`; falta `services/auth/.env.example` (usuario `auth_service`) | `infrastructure` ✅, `auth` ⬜ | @Maple-M136279841, @tuzc0 (Auth) |
| T-03 | Agregar RabbitMQ a `compose.yaml` con archivo de definiciones (*exchange*, colas y cola de mensajes fallidos) | `infrastructure` | @Maple-M136279841 |
| T-04 | 🟡 Script de inicialización de PostgreSQL: esquemas `auth`, `core`, `files` y `reports` con un usuario por servicio (D-13) ✅; falta que Auth deje de conectarse con el superusuario y quite `CREATE SCHEMA` de su migración | `database` ✅, `auth` ⬜ | @Maple-M136279841, @tuzc0 (Auth) |
| T-05 | 🟡 `healthcheck` de Mailpit y MinIO; creación del *bucket* al iniciar | `infrastructure` | @Maple-M136279841 |
| T-06 | Auth: eliminar los archivos vacíos `src/routes/health.rs` y `src/handlers/` o moverles el código de salud; actualizar la estructura del README | `auth` | @tuzc0 |
| T-07 | CI con GitHub Actions: compilar, formatear y probar cada módulo en cada PR, empezando por Auth | `.github` | Por asignar |
| T-08 | Configurar la identidad de git dentro de la VM (el commit `d20dfd9` quedó firmado, not codeowner como `vagrant <vagrant@Nimbus-Box>`) y documentarlo en el README | `infrastructure` | @Maple-M136279841 |
| T-09 | Verificar que el stack completo (3–4.5 GB estimados más los servicios) cabe en la VM de 6 GB; si no, ajustar perfiles o memoria | `infrastructure` | @Maple-M136279841 |
| T-10 | Inicializar `services/reports/` cuando se decida su lenguaje | `reports` | @roluva |
| T-11 | Crear el tablero de GitHub Projects con un *issue* por caso de uso del MVP | — | Por asignar |
| T-12 | Actualizar el documento de diseño (4+1) con D-01, D-04, D-05 y D-13, que cambian respecto a la AR02 | `docs` | Por asignar |
| T-13 | Redis: no pasar la contraseña con `--requirepass` en `command` de `compose.yaml` (visible con `ps` y `docker inspect`); leerla desde un archivo de configuración | `infrastructure` | @Maple-M136279841 |
| T-14 | Adoptar el fork de LiveKit con `PeerConnectionEngine.close()` serializado e idempotente (causa del aborto y del cuelgue al cerrar, ver D-31). Punto de partida: la copia parcheada de la PoC. Confirmar con más pares de sesiones largas y con sesiones largas con video; corregir también lo de las secciones 7.1 a 7.3, 7.5 y 7.6 del `REPORT.md` de la PoC (publicación, orden de cierre, expulsión, errores tragados, fuente de la cámara) | `desktop` | @Maple-M136279841 |
| T-15 | Pantalla compartida, aparte del MVP: el SDK no expone la publicación y la captura de `webrtc-java` falló en Wayland (50 de 50). Probar bajo X11 y el diálogo del portal, o resolverla con navegador embebido; recibirla ya funciona | `desktop` | @Maple-M136279841 |
