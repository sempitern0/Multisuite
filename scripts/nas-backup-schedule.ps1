# Daily `make nas-backup` and a weekly restore rehearsal with the Windows Task Scheduler.
# POSIX twin (crontab) and details: scripts/nas-backup-schedule.sh.
#   powershell -File scripts/nas-backup-schedule.ps1 install|remove|show [-Time HH:MM] [-Yes]
param(
    [ValidateSet('install', 'remove', 'show')][string]$Action = 'show',
    [string]$Time = '03:30',
    [switch]$Yes
)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$hash = ([BitConverter]::ToString([System.Security.Cryptography.SHA256]::Create().ComputeHash([Text.Encoding]::UTF8.GetBytes($root.ToLowerInvariant()))) -replace '-', '').Substring(0, 8)
$daily = "Multisuite nas-backup $hash"
$weekly = "Multisuite nas-backup-verify $hash"

# schtasks writes to stderr when a task does not exist: not an error here.
function Invoke-Tasks([string[]]$Arguments) {
    $previous = $ErrorActionPreference
    try {
        $ErrorActionPreference = 'Continue'
        $output = @(& schtasks @Arguments 2>&1)
        return @{ Ok = ($LASTEXITCODE -eq 0); Output = $output }
    } finally { $ErrorActionPreference = $previous }
}
function Confirm-Step([string]$Question) {
    if ($Yes) { return }
    $answer = Read-Host "$Question [s/N]"
    if ($answer -notmatch '^(s|si|sí|y)$') { throw 'Cancelado.' }
}
function Test-Task([string]$Name) { return (Invoke-Tasks @('/Query', '/TN', $Name)).Ok }

switch ($Action) {
    'install' {
        if (-not (Test-Path -LiteralPath (Join-Path $root 'backup.env'))) { throw 'Falta backup.env (copia backup.env.example y rellénalo; prueba antes make nas-backup).' }
        if ($Time -notmatch '^([01][0-9]|2[0-3]):[0-5][0-9]$') { throw "Time=${Time}: usa HH:MM." }
        $make = (Get-Command make -ErrorAction SilentlyContinue)
        if ($null -eq $make) { throw 'make no está instalado.' }
        [void](New-Item -ItemType Directory -Force -Path (Join-Path $root 'local'))
        $verifyTime = '{0:00}:{1}' -f (([int]$Time.Substring(0, 2) + 2) % 24), $Time.Substring(3, 2)
        $run = { param($target) "cmd /c cd /d `"$root`" && `"$($make.Source)`" $target >> local\backup.log 2>&1" }
        Write-Host "Se programarán: «$daily» cada día a las $Time y «$weekly» los domingos a las $verifyTime."
        Confirm-Step '¿Continuar?'
        foreach ($task in @(@($daily, (& $run 'nas-backup'), @('/SC', 'DAILY', '/ST', $Time)), @($weekly, (& $run 'nas-backup-verify'), @('/SC', 'WEEKLY', '/D', 'SUN', '/ST', $verifyTime)))) {
            $result = Invoke-Tasks (@('/Create', '/F', '/TN', $task[0], '/TR', $task[1]) + $task[2])
            if (-not $result.Ok) { throw "No se pudo programar «$($task[0])»: $($result.Output -join ' ')" }
        }
        Write-Host 'Programada. Registro en local\backup.log; el estado aparece en Almacenamiento del portal.'
    }
    'remove' {
        $present = @($daily, $weekly) | Where-Object { Test-Task $_ }
        if ($present.Count -eq 0) { Write-Host 'No había copia programada para este repositorio.'; break }
        Confirm-Step '¿Quitar la copia programada de este repositorio?'
        foreach ($name in $present) { [void](Invoke-Tasks @('/Delete', '/F', '/TN', $name)) }
        Write-Host 'Quitada.'
    }
    'show' {
        $present = @($daily, $weekly) | Where-Object { Test-Task $_ }
        if ($present.Count -eq 0) { Write-Host 'No hay copia programada para este repositorio.' } else { $present | ForEach-Object { Write-Host $_ } }
    }
}
