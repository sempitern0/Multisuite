#!/usr/bin/env sh
# `docker compose` for the portal with the host override (compose.override.yaml, written by
# `make up`/`make setup` through scripts/environment.sh) merged right after compose.yaml whenever
# it exists when the command runs. Make reads the Makefile before that file is generated, so a
# list built there missed it on the first run of a fresh clone. The Makefile passes the rest of
# the files (service overlays, compose.nas.yaml) as arguments. PowerShell twin: compose-host.ps1.
set -eu
cd "$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)"
if [ -f compose.override.yaml ]; then
  exec docker compose -f compose.yaml -f compose.override.yaml "$@"
fi
exec docker compose -f compose.yaml "$@"
