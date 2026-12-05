#!/usr/bin/env sh
# Production mode on this server (docs/ENVIRONMENTS.md § Producción). PowerShell twin: scripts/production.ps1.
#   init   create production.env, app.production.env (from app/.env.example, with new APP_KEY and
#          NAS_FILES_KEY) and a production-safe .env; never overwrites an existing file or secret
#   build  compile the assets with the development toolchain, build multisuite-app/-web images
#          tagged with the git commit and record that release in production.env
set -eu
cd "$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)"
die() { echo "production: $*" >&2; exit 1; }
setting() { sed -n "s/^$1=//p" "$2" 2>/dev/null | tail -n 1 | tr -d '\r'; }
# Replace KEY=... (or a commented "# KEY=...") in a file, appending it when absent.
put() {
  file=$1 key=$2 value=$3
  if grep -Eq "^#? ?$key=" "$file"; then
    awk -v k="$key" -v v="$value" 'BEGIN { done = 0 } { if (!done && $0 ~ "^#? ?" k "=") { print k "=" v; done = 1 } else print }' "$file" > "$file.tmp"
    mv "$file.tmp" "$file"
  else
    printf '%s=%s\n' "$key" "$value" >> "$file"
  fi
}
secret() { head -c 32 /dev/urandom | base64 | tr -d '\n'; }
password() { head -c 24 /dev/urandom | base64 | tr -d '\n/+=' | cut -c1-32; }

case "${1:-}" in
  init)
    [ -f app/.env.example ] || die "falta app/.env.example."
    created=''
    if [ ! -f .env ]; then
      cp .env.example .env
      put .env PROJECT_NAME multisuite
      put .env COMPOSE_PROFILES postgres
      put .env DB_DATABASE multisuite
      put .env DB_USERNAME multisuite
      put .env DB_PASSWORD "$(password)"
      put .env DEV_UID "$(id -u)"
      put .env DEV_GID "$(id -g)"
      created="$created .env"
    elif [ "$(setting DB_PASSWORD .env)" = local-only-change-me ]; then
      die ".env usa la contraseña de base de datos de desarrollo: cámbiala (DB_PASSWORD) antes de seguir."
    fi
    chmod 600 .env
    if [ ! -f app.production.env ]; then
      cp app/.env.example app.production.env
      put app.production.env APP_ENV production
      put app.production.env APP_DEBUG false
      put app.production.env APP_KEY "base64:$(secret)"
      put app.production.env NAS_FILES_KEY "base64:$(secret)"
      put app.production.env LOG_CHANNEL stderr
      put app.production.env LOG_LEVEL warning
      put app.production.env SESSION_SECURE_COOKIE true
      put app.production.env DB_CONNECTION pgsql
      put app.production.env DB_HOST postgres
      put app.production.env DB_PORT 5432
      put app.production.env DB_DATABASE "$(setting DB_DATABASE .env)"
      put app.production.env DB_USERNAME "$(setting DB_USERNAME .env)"
      put app.production.env DB_PASSWORD "$(setting DB_PASSWORD .env)"
      created="$created app.production.env"
    fi
    chmod 600 app.production.env
    if [ ! -f production.env ]; then
      cp production.env.example production.env
      created="$created production.env"
    fi
    echo "Listo:${created:- nada nuevo (los archivos ya existían)}."
    echo "Revisa APP_URL en app.production.env (la dirección privada del portal, VPN_PORTAL_HOST)."
    echo "Guarda fuera del servidor APP_KEY y NAS_FILES_KEY de app.production.env: sin ellas los archivos no se pueden abrir."
    echo "Siguiente: make nas-apply TARGETS=... (discos), make prod-build y make up."
    ;;
  build)
    [ -f production.env ] || die "falta production.env: ejecuta make prod-init."
    release=$(git rev-parse --short=12 HEAD 2>/dev/null || date -u +%Y%m%d%H%M%S)
    if [ -n "$(git status --porcelain --untracked-files=no 2>/dev/null)" ]; then release="$release-dirty"; fi
    uid=$(setting DEV_UID .env); gid=$(setting DEV_GID .env)
    echo "Compilando assets (Composer y Vite en las herramientas de desarrollo)..."
    docker compose -f compose.yaml run --rm --no-deps composer composer install --no-interaction --prefer-dist --no-progress
    docker compose -f compose.yaml run --rm --no-deps --entrypoint sh node -c 'sh /opt/letsgo/npm-ensure.sh && rm -f public/hot && npm run build'
    echo "Construyendo multisuite-app:$release y multisuite-web:$release..."
    docker build -f docker/php/Production.Dockerfile --target production --build-arg "APP_UID=${uid:-1000}" --build-arg "APP_GID=${gid:-1000}" -t "multisuite-app:$release" .
    docker build -f docker/nginx/Dockerfile -t "multisuite-web:$release" .
    put production.env MULTISUITE_RELEASE "$release"
    echo "Release $release lista. Arráncala con make up."
    ;;
  *) die "uso: sh scripts/production.sh init|build" ;;
esac
