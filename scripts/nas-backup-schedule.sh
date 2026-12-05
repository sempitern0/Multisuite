#!/usr/bin/env sh
# Daily `make nas-backup` and a weekly restore rehearsal (`make nas-backup-verify`) in the crontab
# of the user who runs Docker on this server (docs/STORAGE.md § Copia de seguridad). Only this
# repository's lines (marked with its path) are added or removed; anything else in the crontab
# stays. PowerShell twin (Windows Task Scheduler): scripts/nas-backup-schedule.ps1.
#   install [TIME=HH:MM] [YES=1]   remove [YES=1]   show
set -eu
cd "$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)"
CRONTAB=${CRONTAB:-crontab}
TIME=${TIME:-03:30}
YES=${YES:-0}
die() { echo "nas-backup-schedule: $*" >&2; exit 1; }
here=$(pwd)
case "$here" in *[!A-Za-z0-9/._-]*) die "la ruta del repositorio solo puede tener letras, números, / . _ -" ;; esac
marker="# multisuite-nas-backup:$here"
current() { "$CRONTAB" -l 2>/dev/null || true; }
others() { current | grep -vF "$marker" || true; }
confirm() {
  [ "$YES" = 1 ] && return 0
  printf '%s [s/N] ' "$1"
  read -r answer
  case "$answer" in s|S|si|SI|sí|y|Y) ;; *) die "cancelado." ;; esac
}

case "${1:-show}" in
  install)
    [ -f backup.env ] || die "falta backup.env (copia backup.env.example y rellénalo; prueba antes make nas-backup)."
    case "$TIME" in [0-2][0-9]:[0-5][0-9]) ;; *) die "TIME=$TIME: usa HH:MM." ;; esac
    hour=$(printf '%s' "$TIME" | cut -d: -f1 | sed 's/^0//'); minute=$(printf '%s' "$TIME" | cut -d: -f2 | sed 's/^0//')
    [ "${hour:-0}" -le 23 ] || die "TIME=$TIME: hora no válida."
    make=$(command -v make) || die "make no está instalado."
    mkdir -p local
    daily="${minute:-0} ${hour:-0} * * * cd $here && $make nas-backup >> local/backup.log 2>&1 $marker"
    weekly="${minute:-0} $(( (${hour:-0} + 2) % 24 )) * * 0 cd $here && $make nas-backup-verify >> local/backup.log 2>&1 $marker"
    printf 'Se programará en el crontab de %s:\n  %s\n  %s\n' "$(id -un)" "$daily" "$weekly"
    confirm '¿Continuar?'
    # Read the whole table before writing it back.
    table=$(others; printf '%s\n%s\n' "$daily" "$weekly")
    printf '%s\n' "$table" | "$CRONTAB" -
    echo "Programada. Registro en local/backup.log; el estado aparece en Almacenamiento del portal."
    ;;
  remove)
    current | grep -qF "$marker" || { echo "No había copia programada para este repositorio."; exit 0; }
    confirm '¿Quitar la copia programada de este repositorio?'
    table=$(others)
    if [ -n "$table" ]; then printf '%s\n' "$table" | "$CRONTAB" -; else "$CRONTAB" -r 2>/dev/null || printf '' | "$CRONTAB" -; fi
    echo "Quitada."
    ;;
  show)
    current | grep -F "$marker" || echo "No hay copia programada para este repositorio."
    ;;
  *) die "uso: install|remove|show" ;;
esac
