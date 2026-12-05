#!/usr/bin/env sh
# make nas-backup-schedule with a stand-in crontab: adds this repository's lines once, keeps
# everyone else's, and removes only its own.
set -eu
source_dir=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
temp=$(mktemp -d)
trap 'rm -rf "$temp"' EXIT HUP INT TERM
mkdir -p "$temp/repo/scripts" "$temp/bin"
cp "$source_dir/scripts/nas-backup-schedule.sh" "$temp/repo/scripts/"
cat > "$temp/bin/crontab" <<'CRON'
#!/bin/sh
table="$CRON_TABLE"
case "$1" in
  -l) [ -f "$table" ] && cat "$table" || exit 1 ;;
  -r) rm -f "$table" ;;
  *) content=$(cat); printf '%s\n' "$content" > "$table" ;;
esac
CRON
chmod +x "$temp/bin/crontab"
export CRON_TABLE="$temp/table" PATH="$temp/bin:$PATH"
schedule() { (cd "$temp/repo" && YES=1 sh scripts/nas-backup-schedule.sh "$@"); }

printf '15 2 * * * /usr/local/bin/something-else\n' > "$CRON_TABLE"
if schedule install 2>/dev/null; then echo 'Scheduled without backup.env' >&2; exit 1; fi
touch "$temp/repo/backup.env"
if TIME=25:00 schedule install 2>/dev/null; then echo 'Accepted an invalid time' >&2; exit 1; fi
TIME=04:05 schedule install >/dev/null
TIME=04:05 schedule install >/dev/null
grep -q 'something-else' "$CRON_TABLE"
[ "$(grep -c 'multisuite-nas-backup:' "$CRON_TABLE")" = 2 ] || { cat "$CRON_TABLE"; echo 'Not exactly two lines' >&2; exit 1; }
grep -q '^5 4 \* \* \* cd .* nas-backup >> local/backup.log 2>&1 # multisuite-nas-backup:' "$CRON_TABLE"
grep -q '^5 6 \* \* 0 cd .* nas-backup-verify >> local/backup.log' "$CRON_TABLE"
schedule show | grep -q 'nas-backup-verify'
schedule remove >/dev/null
[ "$(cat "$CRON_TABLE")" = '15 2 * * * /usr/local/bin/something-else' ] || { cat "$CRON_TABLE"; exit 1; }
schedule remove | grep -q 'No había'
echo 'PASS nas-backup-schedule: once, validated, only this repository, removable'
