#!/usr/bin/env sh
# Restore rehearsal end to end with a real engine (CI): a good dump restores, a truncated or
# non-dump file fails, and no throwaway container is left behind either way.
set -eu
source_dir=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
temp=$(mktemp -d)
source_db="foundry-backup-source-$$"
trap 'docker rm -f "$source_db" >/dev/null 2>&1 || true; rm -rf "$temp"' EXIT HUP INT TERM
mkdir -p "$temp/scripts" "$temp/backups"
cp "$source_dir/compose.yaml" "$temp/"
cp "$source_dir/scripts/backup-verify.sh" "$temp/scripts/"
image=$(cd "$temp" && docker compose --profile postgres config --images | grep '^postgres:' | head -n 1)

# Empty file: refused before Docker is involved.
: > "$temp/backups/postgres-empty.dump"
if sh "$temp/scripts/backup-verify.sh" backups/postgres-empty.dump 2>/dev/null; then echo 'Empty dump accepted' >&2; exit 1; fi
rm "$temp/backups/postgres-empty.dump"

docker run -d --name "$source_db" -e POSTGRES_PASSWORD=source -e PGPASSWORD=source "$image" >/dev/null
for attempt in $(seq 1 60); do docker exec "$source_db" pg_isready -q -h 127.0.0.1 -U postgres && break; sleep 1; done
docker exec "$source_db" psql -q -h 127.0.0.1 -U postgres -c 'CREATE TABLE notes (id serial PRIMARY KEY, body text NOT NULL)' \
  -c "INSERT INTO notes (body) SELECT md5(i::text) FROM generate_series(1, 5000) AS i"
docker exec "$source_db" pg_dump -Fc --no-owner --no-acl -h 127.0.0.1 -U postgres -d postgres > "$temp/backups/postgres-20260101-000000.dump"

# Default: the newest dated dump; a hand-named file sorts after digits but must not be picked.
printf 'not a dump\n' > "$temp/backups/postgres-before-upgrade.dump"
out=$(sh "$temp/scripts/backup-verify.sh")
rm "$temp/backups/postgres-before-upgrade.dump"
printf '%s\n' "$out"
printf '%s\n' "$out" | grep -q 'restores cleanly.*(1 tables)'

size=$(wc -c < "$temp/backups/postgres-20260101-000000.dump")
head -c $((size / 2)) "$temp/backups/postgres-20260101-000000.dump" > "$temp/backups/postgres-truncated.dump"
if sh "$temp/scripts/backup-verify.sh" backups/postgres-truncated.dump; then echo 'Truncated dump accepted' >&2; exit 1; fi
printf 'not a dump\n' > "$temp/backups/postgres-garbage.dump"
if sh "$temp/scripts/backup-verify.sh" backups/postgres-garbage.dump; then echo 'Garbage file accepted' >&2; exit 1; fi

left=$(docker ps -aq --filter name=foundry-backup-verify-)
[ -z "$left" ] || { echo "Throwaway containers left behind: $left" >&2; exit 1; }
echo 'PASS backup-verify restores good dumps, rejects broken ones and always cleans up'
