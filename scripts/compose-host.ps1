# `docker compose` for the portal with the host override merged right after compose.yaml whenever
# it exists when the command runs. POSIX twin and reasons: scripts/compose-host.sh.
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
Push-Location -LiteralPath $root
try {
    $files = @('-f', 'compose.yaml')
    if (Test-Path -LiteralPath (Join-Path $root 'compose.override.yaml') -PathType Leaf) { $files += @('-f', 'compose.override.yaml') }
    & docker compose @files @args
} finally { Pop-Location }
exit $LASTEXITCODE
