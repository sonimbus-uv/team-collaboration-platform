# Despliegue

Procedimientos de despliegue fuera del entorno de desarrollo: servidor, puertos expuestos, certificados y respaldos. El entorno de desarrollo (VM de Vagrant) está descrito en el [README](../../README.md) y en el [ADR-006](../decisions/ADR-006-vagrant-docker-compose.md).

## Servidor de la expo (D-10, D-14)

- El ensayo se realiza en la máquina Windows del equipo con Vagrant y VirtualBox.
- Expo usa [`compose.expo-auth.yaml`](../../infrastructure/compose.expo-auth.yaml) y [`compose.expo-backend.yaml`](../../infrastructure/compose.expo-backend.yaml), con secretos fuera del repositorio.
- Migración posterior a un VPS: copiar el `compose`, el `.env` y los volúmenes.

### Elegir las imágenes para la demo

Desde `infrastructure/`, copia [`.env.expo-auth-example`](../../infrastructure/.env.expo-auth-example) como `.env.expo-auth` y [`.env.expo-backend-example`](../../infrastructure/.env.expo-backend-example) como `.env.expo-backend`. Completa los valores de ejemplo y conserva los archivos reales fuera de Git. Carga `.env` antes de cada archivo específico de Expo.

Los dos proyectos de Compose comparten redes de Docker en el mismo anfitrión. Si usas Vagrant, las rutas de certificados y credenciales de las plantillas se ajustan a Ubuntu dentro de la VM.

Al integrar cambios en `main`, GitHub Actions ejecuta las pruebas de Core, Files y Reports. Cada servicio que pasa sus pruebas se publica en GHCR para `linux/amd64` con la etiqueta `sha-<SHA completo>`. La configuración usa la misma variable de organización `AUTH_PUBLISH_OWNER` que Auth. El resumen de cada ejecución muestra la etiqueta y el digest de su imagen.

Una vez publicadas las tres imágenes del mismo commit, usa el mismo `EXPO_IMAGE_TAG=sha-<SHA completo>` en el `.env.expo-backend` de todos los equipos. Para seleccionar imágenes por digest también puedes definir `CORE_IMAGE`, `FILES_IMAGE` y `REPORTS_IMAGE` con sus referencias completas. El valor predeterminado `stable` sigue la publicación más reciente de cada servicio. Para la demo, fija la versión de Auth con `AUTH_IMAGE` en `.env.expo-auth`.

Si los paquetes son privados, autentica Docker en `ghcr.io` con una cuenta con permiso de lectura. Desde `infrastructure/` en el host Linux o en la VM que ejecuta Docker:

```bash
docker compose --env-file .env --env-file .env.expo-backend \
  -f compose.expo-backend.yaml up -d --no-build --wait --wait-timeout 240
```

Para compilar localmente durante el desarrollo, carga también el archivo [`compose.expo-backend.local.yaml`](../../infrastructure/compose.expo-backend.local.yaml):

```bash
docker compose --env-file .env --env-file .env.expo-backend \
  -f compose.expo-backend.yaml -f compose.expo-backend.local.yaml \
  up -d --build --wait --wait-timeout 240
```

### Host y sincronización de hora

En Windows, ejecuta Docker dentro de Ubuntu y confirma que `vagrant ssh` siga respondiendo con Expo completo. Si más adelante hay un host Linux disponible, puedes ejecutar Docker directamente en Ubuntu o levantar la VM con `vagrant up --provider=libvirt`. [Configuración de Vagrant y libvirt](../decisions/ADR-006-vagrant-docker-compose.md)

Antes del ensayo, ejecuta `timedatectl status` en cada host Linux que ejecuta los servicios y confirma que el reloj esté sincronizado. Si usas Vagrant, comprueba también el reloj dentro de la VM. Un desfase puede afectar las comprobaciones de vigencia de JWT y certificados TLS. Prueba el inicio de sesión y las operaciones protegidas con Expo completo.

## Recursos estimados

| Componente | RAM aproximada |
|---|---|
| ScyllaDB (1 nodo, memoria acotada) | 1–1.5 GB |
| PostgreSQL | 200–400 MB |
| RabbitMQ | 150–300 MB |
| LiveKit | 100–300 MB |
| MinIO | 150–250 MB |
| Servicios Elixir | 300–500 MB en total |
| Auth (Rust), Redis y Nginx | Menos de 150 MB |
| **Total** | **Unos 2.5–3.5 GB** |

La estimación original de 3–4.5 GB suponía Cassandra con 1 GB de *heap*; con ScyllaDB (D-05) baja. Debe confirmarse con una medición real (T-09 en [`docs/PLAN.md`](../PLAN.md)).

## Checklist de la expo

- [ ] Perfil de producción del `compose`, con secretos fuera del repositorio.
- [ ] Laptop servidor con IP fija, suspensión desactivada, conectada a la corriente y `ufw` abriendo solo el 443, el puerto TCP de LiveKit y su rango UDP.
- [ ] Router o hotspot propio: el Wi-Fi de la universidad puede aislar clientes o bloquear el UDP que LiveKit necesita.
- [ ] TLS: si los certificados son autofirmados (`mkcert`), instalar la autoridad en los clientes.
- [ ] Respaldos (`pg_dump` y `nodetool snapshot` de ScyllaDB) y restauración probada.
- [ ] Guía de operación: levantar, verificar salud, reiniciar y restaurar.
- [ ] Ensayo completo de la demostración.
- [ ] Plan de migración a un VPS.
