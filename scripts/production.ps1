# Production mode on this server (docs/ENVIRONMENTS.md § Producción). POSIX twin and details: scripts/production.sh.
#   powershell -File scripts/production.ps1 init|build
param([Parameter(Mandatory = $true)][ValidateSet('init', 'build')][string]$Action)
$ErrorActionPreference = 'Stop'
Set-Location (Split-Path -Parent $PSScriptRoot)

function Get-Setting([string]$Key, [string]$File) {
    if (-not (Test-Path -LiteralPath $File)) { return '' }
    $line = Get-Content -LiteralPath $File -Encoding UTF8 | Where-Object { $_ -match "^$Key=" } | Select-Object -Last 1
    if ($null -eq $line) { return '' }
    return $line.Substring($Key.Length + 1).Trim()
}
# Replace KEY=... (or a commented "# KEY=...") in a file, appending it when absent.
function Set-Setting([string]$File, [string]$Key, [string]$Value) {
    $lines = [System.Collections.Generic.List[string]](Get-Content -LiteralPath $File -Encoding UTF8)
    $index = -1
    for ($i = 0; $i -lt $lines.Count; $i++) { if ($lines[$i] -match "^#? ?$Key=") { $index = $i; break } }
    if ($index -ge 0) { $lines[$index] = "$Key=$Value" } else { $lines.Add("$Key=$Value") }
    [System.IO.File]::WriteAllLines((Join-Path (Get-Location) $File), $lines, (New-Object System.Text.UTF8Encoding $false))
}
function New-Secret([int]$Bytes) {
    $buffer = New-Object byte[] $Bytes
    [System.Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($buffer)
    return [Convert]::ToBase64String($buffer)
}
function New-Password { return ((New-Secret 24) -replace '[/+=]', '').Substring(0, 30) }
function Invoke-Native([string[]]$Arguments) {
    & docker @Arguments
    if ($LASTEXITCODE -ne 0) { throw "docker $($Arguments[0]) falló ($LASTEXITCODE)." }
}

if ($Action -eq 'init') {
    if (-not (Test-Path -LiteralPath 'app/.env.example')) { throw 'Falta app/.env.example.' }
    $created = @()
    if (-not (Test-Path -LiteralPath '.env')) {
        Copy-Item -LiteralPath '.env.example' -Destination '.env'
        Set-Setting '.env' 'PROJECT_NAME' 'multisuite'
        Set-Setting '.env' 'COMPOSE_PROFILES' 'postgres'
        Set-Setting '.env' 'DB_DATABASE' 'multisuite'
        Set-Setting '.env' 'DB_USERNAME' 'multisuite'
        Set-Setting '.env' 'DB_PASSWORD' (New-Password)
        $created += '.env'
    } elseif ((Get-Setting 'DB_PASSWORD' '.env') -eq 'local-only-change-me') {
        throw '.env usa la contraseña de base de datos de desarrollo: cámbiala (DB_PASSWORD) antes de seguir.'
    }
    if (-not (Test-Path -LiteralPath 'app.production.env')) {
        Copy-Item -LiteralPath 'app/.env.example' -Destination 'app.production.env'
        $values = [ordered]@{
            APP_ENV = 'production'; APP_DEBUG = 'false'; APP_KEY = 'base64:' + (New-Secret 32); NAS_FILES_KEY = 'base64:' + (New-Secret 32)
            LOG_CHANNEL = 'stderr'; LOG_LEVEL = 'warning'; SESSION_SECURE_COOKIE = 'true'; DB_CONNECTION = 'pgsql'; DB_HOST = 'postgres'; DB_PORT = '5432'
            DB_DATABASE = (Get-Setting 'DB_DATABASE' '.env'); DB_USERNAME = (Get-Setting 'DB_USERNAME' '.env'); DB_PASSWORD = (Get-Setting 'DB_PASSWORD' '.env')
        }
        foreach ($key in $values.Keys) { Set-Setting 'app.production.env' $key $values[$key] }
        $created += 'app.production.env'
    }
    if (-not (Test-Path -LiteralPath 'production.env')) {
        Copy-Item -LiteralPath 'production.env.example' -Destination 'production.env'
        $created += 'production.env'
    }
    Write-Host ('Listo: ' + $(if ($created.Count -gt 0) { $created -join ', ' } else { 'nada nuevo (los archivos ya existían)' }) + '.')
    Write-Host 'Revisa APP_URL en app.production.env (la dirección privada del portal, VPN_PORTAL_HOST).'
    Write-Host 'Guarda fuera del servidor APP_KEY y NAS_FILES_KEY de app.production.env: sin ellas los archivos no se pueden abrir.'
    Write-Host 'Siguiente: discos (make nas-apply en Linux), make prod-build y make up.'
    exit 0
}

if (-not (Test-Path -LiteralPath 'production.env')) { throw 'Falta production.env: ejecuta make prod-init.' }
# Windows PowerShell 5.1 turns native stderr into errors under Stop: git outside a repository writes there.
$ErrorActionPreference = 'Continue'
$release = (& git rev-parse --short=12 HEAD 2>$null)
$ok = $LASTEXITCODE -eq 0
$dirty = (& git status --porcelain --untracked-files=no 2>$null)
$ErrorActionPreference = 'Stop'
if (-not $ok -or [string]::IsNullOrWhiteSpace($release)) { $release = (Get-Date).ToUniversalTime().ToString('yyyyMMddHHmmss'); $dirty = '' }
if (-not [string]::IsNullOrWhiteSpace(($dirty | Out-String))) { $release = "$release-dirty" }
$uid = Get-Setting 'DEV_UID' '.env'; if ($uid -eq '') { $uid = '1000' }
$gid = Get-Setting 'DEV_GID' '.env'; if ($gid -eq '') { $gid = '1000' }
Write-Host 'Compilando assets (Composer y Vite en las herramientas de desarrollo)...'
Invoke-Native @('compose', '-f', 'compose.yaml', 'run', '--rm', '--no-deps', 'composer', 'composer', 'install', '--no-interaction', '--prefer-dist', '--no-progress')
Invoke-Native @('compose', '-f', 'compose.yaml', 'run', '--rm', '--no-deps', '--entrypoint', 'sh', 'node', '-c', 'sh /opt/letsgo/npm-ensure.sh && rm -f public/hot && npm run build')
Write-Host "Construyendo multisuite-app:$release y multisuite-web:$release..."
Invoke-Native @('build', '-f', 'docker/php/Production.Dockerfile', '--target', 'production', '--build-arg', "APP_UID=$uid", '--build-arg', "APP_GID=$gid", '-t', "multisuite-app:$release", '.')
Invoke-Native @('build', '-f', 'docker/nginx/Dockerfile', '-t', "multisuite-web:$release", '.')
Set-Setting 'production.env' 'MULTISUITE_RELEASE' $release
Write-Host "Release $release lista. Arráncala con make up."
