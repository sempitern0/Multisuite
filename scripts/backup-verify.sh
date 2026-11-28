#!/usr/bin/env sh
# Restore rehearsal for a PostgreSQL backup made by `make backup` (docs/STORAGE.md § Copia local de la base de datos; ported from Laravel Foundry).
# The dump is mounted read-only into a throwaway PostgreSQL of the same image as the project's
# (so the same major version), with no network and data in tmpfs, and restored with
# --exit-on-error: a truncated or corrupt copy fails. The container is removed on success and on
# failure. PowerShell twin: scripts/backup-verify.ps1.
#   sh scripts/backup-verify.sh [backups/postgres-YYYYMMDD-HHMMSS.dump]   (default: newest)
set -eu
cd "$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)"
DOCKER=${DOCKER:-docker}

file=${1:-}
if [ -z "$file" ]; then
  # Dated names from make backup only: a hand-named copy must not win the alphabetical sort.
  file=$(ls -1 backups/postgres-[0-9]*.dump 2>/dev/null | sort | tail -n 1 || true)
  [ -n "$file" ] || { echo 'backup-verify: no backups/postgres-*.dump found; run make backup first.' >&2; exit 1; }
fi
[ -f "$file" ] || { echo "backup-verify: $file does not exist." >&2; exit 1; }
[ -s "$file" ] || { echo "backup-verify: $file is empty." >&2; exit 1; }
case "$(basename "$file")" in
  *[!A-Za-z0-9._-]*) echo 'backup-verify: use a file name made of letters, digits, . _ -' >&2; exit 1 ;;
esac
dump="$(CDPATH= cd -- "$(dirname -- "$file")" && pwd)/$(basename "$file")"

# Same image the project runs, whatever profiles are active now.
image=$("$DOCKER" compose --profile postgres config --images 2>/dev/null | grep '^postgres:' | head -n 1 || true)
[ -n "$image" ] || { echo 'backup-verify: cannot read the postgres image from the Compose files.' >&2; exit 1; }

name="foundry-backup-verify-$$"
trap '"$DOCKER" rm -f "$name" >/dev/null 2>&1 || true' EXIT HUP INT TERM
echo "Restoring $(basename "$file") into a throwaway $image ..."
"$DOCKER" run -d --name "$name" --network none --tmpfs /var/lib/postgresql/data \
  -e POSTGRES_PASSWORD=restore-rehearsal -e PGPASSWORD=restore-rehearsal -e POSTGRES_DB=restore \
  -v "$dump:/backup.dump:ro" "$image" >/dev/null

# The image's first start runs a temporary server on the socket only; TCP answers once the real
# server is up, so the restore never races the initialisation restart.
ready=0
for attempt in $(seq 1 60); do
  if "$DOCKER" exec "$name" pg_isready -q -h 127.0.0.1 -U postgres -d restore 2>/dev/null; then ready=1; break; fi
  sleep 1
done
[ "$ready" = 1 ] || { "$DOCKER" logs --tail=40 "$name" >&2; echo 'backup-verify: the throwaway PostgreSQL did not start.' >&2; exit 1; }

"$DOCKER" exec "$name" pg_restore --list /backup.dump >/dev/null \
  || { echo "backup-verify: $file is not a readable pg_dump archive (truncated or corrupt)." >&2; exit 1; }
"$DOCKER" exec "$name" pg_restore --exit-on-error --no-owner --no-acl -h 127.0.0.1 -U postgres -d restore /backup.dump \
  || { echo "backup-verify: restoring $file failed." >&2; exit 1; }
tables=$("$DOCKER" exec "$name" psql -h 127.0.0.1 -U postgres -d restore -tAc \
  "SELECT count(*) FROM information_schema.tables WHERE table_schema NOT IN ('pg_catalog', 'information_schema')")
printf '[OK] %s restores cleanly into %s (%s tables).\n' "$file" "$image" "$(printf '%s' "$tables" | tr -d '[:space:]')"
