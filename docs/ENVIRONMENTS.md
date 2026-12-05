# Entornos del portal y servicios
Portal Laravel/Livewire separado de servicios con interfaces propias.

## Archivos de entorno
`make env-list` muestra cada archivo, si existe y para qué sirve (nunca sus valores). Todos se crean copiando su plantilla (`cp X.example X`), están ignorados por git y empiezan con una cabecera: qué son, cómo se activan y dónde está su guía.

| Archivo | Para qué | Lo lee |
| --- | --- | --- |
| `.env` | Infraestructura de desarrollo: perfiles, base de datos, correo, puertos | `compose.yaml`, Make |
| `app/.env` | Laravel (el portal); `make up` lo crea y lo mantiene al día con `.env` | Laravel |
| `music.env` · `video.env` · `downloads.env` · `reading.env` | Un servicio cada uno; su existencia lo activa en `make up` | su `compose.*.yaml` y Make |
| `vpn.env` · `vpn.secrets.env` | Red privada (solo `make vpn-*`) y credenciales DNS para su HTTPS | `compose.vpn.yaml` |
| `backup.env` | Copia con restic en el servidor (secretos, modo 600) | `make nas-backup` |
| `production.env` | Activa el modo producción en este servidor y guarda la versión construida (`make prod-init`, `make prod-build`) | Make |
| `app.production.env` | Laravel en producción; `make prod-init` lo genera con claves propias (modo 600) | `deploy/compose.production.yaml` |
| `db.production.env` | Solo para el Compose heredado de Foundry (`compose.production.yaml`), sin uso en el modo producción | `compose.production.yaml` |

Reglas:
- Cada variable vive en **un** archivo. Si hace falta en otro sitio, la pasa Make o un overlay de `deploy/` (por ejemplo `PORTAL_VIDEO_URL` de `video.env` al portal).
- En desarrollo, lo que `make up` fija en los contenedores (overlays de `deploy/`) manda sobre `app/.env`; `app/.env` describe lo que vale sin overlay, como en producción. Komga, Vídeo y Descargas se configuran solos; **Música no**: su tarjeta y su gestión de cuentas (`PORTAL_MUSIC_*`, `NAVIDROME_*`) se rellenan a mano en `app/.env`. `NAVIDROME_SESSION_BRIDGE_ENABLED` y `NAVIDROME_AUTOLOGIN_ENABLED` del `.env` raíz mandan sobre los de `app/.env` cuando hay `music.env`.
- En `app/.env`, por servicio: `PORTAL_*_ENABLED`/`PORTAL_*_URL` son la tarjeta y la dirección del navegador; `*_PROVISIONING_ENABLED`, que el portal gestiona las cuentas; `*_INTERNAL_URL`, cómo llega el portal al servicio dentro de Docker (nunca `localhost`).
- Variable nueva: en la plantilla de su archivo, en su sección, con una línea de descripción si se presta a confusión. Los secretos nunca van en una plantilla con valor.

## Desarrollo
- `compose.yaml` es la base en ambos modos; el modo producción solo añade `deploy/compose.production.yaml` (§ Producción).
- compose.music.yaml es autónomo con nombre de proyecto propio. No combinar ambos archivos ni incorporar Navidrome al wizard/reset de Laravel.
- Navidrome puede probarse antes de instalar PHP/Laravel: seguir [NAVIDROME.md](NAVIDROME.md).
- Vídeo: `compose.video.yaml` autónomo (Jellyfin). `make video-detect` crea `video.env` con la GPU detectada (Intel, AMD, NVIDIA o procesador) y Make añade el override de dispositivos; el portal nunca recibe dispositivos ni el socket ([JELLYFIN.md](JELLYFIN.md)).
- `make status` (también al final de `make up` y `make up-wait`) muestra en **MULTISUITE SERVICES** la dirección de Música, Lectura (Komga o Kavita) y Vídeo con su puerto real (`music.env`, `.env`, `reading.env`, `video.env`) cuando su entrada está en marcha, o el comando para arrancarla si está parada, y la GPU detectada para Vídeo. Komga aparece siempre que se use el NAS de desarrollo (la misma regla que `make up`), y Kavita, configurado pero desactivado, se indica como tal sin proponer arrancarlo. Solo lee puertos y nombres, nunca secretos (`scripts/status.sh` y `scripts/status.ps1`).
- Descargas: `compose.downloads.yaml` opcional con `downloads.env`; `make up` lo arranca y monta en el portal el volumen de espera `multisuite-downloads` ([DOWNLOADS.md](DOWNLOADS.md)).
- Red privada: `compose.vpn.yaml` autónomo y opcional (Headscale, el NAS como dispositivo y la entrada privada). Sin `vpn.env` no se arranca y el desarrollo local no cambia; con él, `make vpn-up` y `make vpn-join` ([VPN.md](VPN.md)). `make status` muestra su estado y la dirección privada del portal.
- No guardar música ni DB del servicio en app/storage. Los datos locales están ignorados en /local/; producción usará directorios durables configurados.
- Windows con Docker Desktop; Linux con permisos UID/GID reales. Comprobar ambas plataformas, no asumir equivalencia.
- PORTAL: versiones/lockfiles y PostgreSQL si el starter requiere persistencia. No añadir colas/Redis para simples enlaces.
- Entorno local desechable mientras no haya producción: `make up` migra y prepara el NAS de desarrollo (`deploy/compose.nas-dev.yaml`, `NAS_DEV=0` para omitirlo); `make reset-project` + `make build` lo recrea desde cero.

## Producción
Mismo repositorio, mismos `make up`/`make down` y mismos servicios que en desarrollo; la existencia de `production.env` cambia el portal a imágenes de versión (`deploy/compose.production.yaml`). Estado: *implementado y validado en CI (render y scripts)*; sin desplegar todavía en un servidor real.

Primera instalación, en el servidor Linux que tiene los discos (Unix o PowerShell, mismos objetivos):
1. `make prod-init`: crea `.env` (perfil `postgres`, contraseña aleatoria de la base de datos, `DEV_UID`/`DEV_GID` del usuario actual), `app.production.env` (`APP_KEY` y `NAS_FILES_KEY` nuevas, `APP_DEBUG=false`, registro a stderr, cookies seguras) y `production.env`. Nunca sustituye un secreto existente y se niega si `.env` conserva la contraseña de desarrollo. Ajustar después `APP_URL` en `app.production.env`.
2. **Guardar fuera del servidor** `APP_KEY` y `NAS_FILES_KEY`: sin `NAS_FILES_KEY` los archivos cifrados de Mis archivos no se pueden leer, ni siquiera desde una copia.
3. `make nas-discover` y `make nas-apply` (docs/STORAGE.md): declara las ubicaciones y genera los montajes de medios de Navidrome, Kavita, Komga y Jellyfin (`compose.media.*.yaml`).
4. Copiar y rellenar los `*.env` de los servicios que se quieran (`music.env`, `video.env`, …), como en desarrollo.
5. `make prod-build`: instala dependencias, compila los assets y construye `multisuite-app:<commit>` y `multisuite-web:<commit>` en el propio servidor (sufijo `-dirty` si hay cambios sin confirmar); escribe la versión en `production.env`.
6. `make up`: arranca app, web, worker, scheduler y PostgreSQL; aplica migraciones hacia delante (`migrate --force`), crea las claves OAuth una vez (quedan en el volumen `app-storage`) y cachea la configuración. Sin `portal:dev-bootstrap` ni NAS de desarrollo.
7. Entrada privada: `make vpn-*` (docs/VPN.md). La web del portal solo se publica en loopback; ninguna herramienta de desarrollo (composer, node, mailpit, pgweb, adminer…) arranca en este modo.
8. Copia: `make nas-backup` y `make nas-backup-schedule` (docs/STORAGE.md § Copia de seguridad).

Actualizar: `git pull`, `make prod-build`, `make up`. Volver a una versión anterior: poner su `MULTISUITE_RELEASE` en `production.env` y `make up` (las migraciones no se deshacen solas). Salir del modo producción: retirar `production.env`.

Contenedores del portal: sin código montado, como el usuario dueño del NAS (`DEV_UID`/`DEV_GID`), `restart: unless-stopped`; el almacenamiento de Laravel vive en el volumen `app-storage`.
Servicios: imágenes fijadas, datos/usuarios propios, autenticación y backups por servicio. `compose.music.yaml` mantiene loopback también en servidor.
Entrada VPN + TLS: `compose.vpn.yaml` (VPN.md). Solo Headscale publica 80/443; la entrada privada vive en el espacio de red del NAS dentro de la VPN y llega al portal y a las pasarelas por `multisuite-accounts`. El portal confía en `X-Forwarded-*` solo de `TRUSTED_PROXIES`.
El operador aporta dominio/resolución DNS, secretos, VPN y destinos de almacenamiento/backup, sin editar código. Nunca copiar datos personales a otro entorno.
Asistente: `MCP_REDIRECT_DOMAINS` en `app.production.env`; el endpoint `/mcp` solo debe ser accesible por la red privada (docs/MCP.md § MCP-05).
`compose.production.yaml` (raíz) y `db.production.env` son el Compose de imágenes inmutables heredado de Foundry; se conservan como referencia y CI los valida, pero el modo producción de Multisuite no los usa.

## Operación
Las altas y contraseñas de cuentas nuevas pueden aprovisionarse desde el portal mediante SERVICE_ACCOUNTS.md. Sesión web unificada y baja integral siguen pendientes; la red privada está en VPN.md.
Backup de cada DB de forma consistente y de archivos originales. Ensayar restore con versión compatible antes de actualizar.
Despliegue real, cambios de secretos y operaciones destructivas requieren autorización aplicable. down -v o reset no son procedimientos de actualización.
No se afirma que producción esté lista hasta completar P03 y P05 (incluye la prueba en un servidor real). Guía Foundry: [DEPLOYMENT.md](foundry/DEPLOYMENT.md); adaptar al alcance actual.
