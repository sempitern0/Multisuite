# Restore rehearsal for a PostgreSQL backup made by `make backup` (docs/STORAGE.md § Copia local de la base de datos; ported from Laravel Foundry).
# POSIX twin and details: scripts/backup-verify.sh. The dump is mounted read-only into a throwaway
# PostgreSQL of the project's image, with no network and data in tmpfs; a truncated or corrupt
# copy fails, and the container is removed on success and on failure.
#   powershell -File scripts/backup-verify.ps1 [-Path backups\postgres-YYYYMMDD-HHMMSS.dump]
[CmdletBinding()]
param([string]$Path)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$root = Split-Path -Parent $PSScriptRoot

# True when docker exits 0. Output goes to the console (or nowhere with -Quiet), never into the
# return value; Windows PowerShell 5.1 would turn native stderr into terminating errors under Stop.
function Invoke-Docker {
    param([string[]]$Arguments, [switch]$Quiet)
    $previous = $ErrorActionPreference
    try {
        $ErrorActionPreference = 'Continue'
        if ($Quiet) { & docker @Arguments 2>$null | Out-Null } else { & docker @Arguments | Out-Host }
        return ($LASTEXITCODE -eq 0)
    } finally { $ErrorActionPreference = $previous }
}
# Standard output of a docker command (stderr discarded) and its exit code.
function Read-Docker {
    param([string[]]$Arguments)
    $previous = $ErrorActionPreference
    try {
        $ErrorActionPreference = 'Continue'
        $lines = @(& docker @Arguments 2>$null)
        return @{ Ok = ($LASTEXITCODE -eq 0); Lines = $lines }
    } finally { $ErrorActionPreference = $previous }
}

Push-Location -LiteralPath $root
$name = 'foundry-backup-verify-' + $PID
try {
    if ([string]::IsNullOrWhiteSpace($Path)) {
        # Dated names from make backup only: a hand-named copy must not win the alphabetical sort.
        $latest = @(Get-ChildItem -LiteralPath 'backups' -Filter 'postgres-*.dump' -File -ErrorAction SilentlyContinue |
            Where-Object { $_.Name -match '^postgres-\d{8}-\d{6}\.dump$' } | Sort-Object Name | Select-Object -Last 1)
        if ($latest.Count -eq 0) { throw 'No backups\postgres-*.dump found; run make backup first.' }
        $Path = $latest[0].FullName
    }
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { throw "$Path does not exist." }
    $item = Get-Item -LiteralPath $Path
    if ($item.Length -le 0) { throw "$Path is empty." }
    if ($item.Name -notmatch '^[A-Za-z0-9._-]+$') { throw 'Use a file name made of letters, digits, . _ -' }

    $images = Read-Docker -Arguments @('compose', '--profile', 'postgres', 'config', '--images')
    $image = @($images.Lines | Where-Object { ([string]$_) -like 'postgres:*' } | Select-Object -First 1)
    if (-not $images.Ok -or $image.Count -eq 0) { throw 'Cannot read the postgres image from the Compose files.' }
    $image = ([string]$image[0]).Trim()

    Write-Host "Restoring $($item.Name) into a throwaway $image ..."
    $mount = $item.FullName + ':/backup.dump:ro'
    if (-not (Invoke-Docker -Quiet -Arguments @('run', '-d', '--name', $name, '--network', 'none', '--tmpfs', '/var/lib/postgresql/data',
            '-e', 'POSTGRES_PASSWORD=restore-rehearsal', '-e', 'PGPASSWORD=restore-rehearsal', '-e', 'POSTGRES_DB=restore',
            '-v', $mount, $image))) { throw 'Could not start the throwaway PostgreSQL container.' }

    # TCP answers only once the real server is up, never during the image's initialisation restart.
    $ready = $false
    for ($attempt = 0; $attempt -lt 60; $attempt++) {
        if (Invoke-Docker -Quiet -Arguments @('exec', $name, 'pg_isready', '-q', '-h', '127.0.0.1', '-U', 'postgres', '-d', 'restore')) { $ready = $true; break }
        Start-Sleep -Seconds 1
    }
    if (-not $ready) { [void](Invoke-Docker -Arguments @('logs', '--tail=40', $name)); throw 'The throwaway PostgreSQL did not start.' }

    if (-not (Invoke-Docker -Quiet -Arguments @('exec', $name, 'pg_restore', '--list', '/backup.dump'))) {
        throw "$Path is not a readable pg_dump archive (truncated or corrupt)."
    }
    if (-not (Invoke-Docker -Arguments @('exec', $name, 'pg_restore', '--exit-on-error', '--no-owner', '--no-acl', '-h', '127.0.0.1', '-U', 'postgres', '-d', 'restore', '/backup.dump'))) {
        throw "Restoring $Path failed."
    }
    $count = Read-Docker -Arguments @('exec', $name, 'psql', '-h', '127.0.0.1', '-U', 'postgres', '-d', 'restore', '-tAc',
        "SELECT count(*) FROM information_schema.tables WHERE table_schema NOT IN ('pg_catalog', 'information_schema')")
    $tables = ($count.Lines -join '').Trim()
    Write-Host "[OK] $Path restores cleanly into $image ($tables tables)."
}
finally {
    [void](Invoke-Docker -Quiet -Arguments @('rm', '-f', $name))
    Pop-Location
}
