# make nas-backup-schedule on Windows PowerShell 5.1 with a stand-in for schtasks.
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$script = (Resolve-Path (Join-Path $PSScriptRoot '../scripts/nas-backup-schedule.ps1')).Path
$tokens = $null; $parseErrors = $null
[void][System.Management.Automation.Language.Parser]::ParseFile($script, [ref]$tokens, [ref]$parseErrors)
if ($parseErrors.Count -gt 0) { throw ($parseErrors | Out-String) }
$repo = Split-Path -Parent $PSScriptRoot
$backupEnv = Join-Path $repo 'backup.env'
$hadBackupEnv = Test-Path -LiteralPath $backupEnv
$global:tasks = @{}
function global:schtasks {
    $name = $args[[array]::IndexOf($args, '/TN') + 1]
    switch ($args[0]) {
        '/Create' { $global:tasks[$name] = ($args -join ' '); $global:LASTEXITCODE = 0 }
        '/Query' { $global:LASTEXITCODE = $(if ($global:tasks.ContainsKey($name)) { 0 } else { 1 }) }
        '/Delete' { [void]$global:tasks.Remove($name); $global:LASTEXITCODE = 0 }
    }
}
function global:make { }
try {
    if (-not $hadBackupEnv) { [System.IO.File]::WriteAllText($backupEnv, '') }
    $failed = $false
    try { & $script -Action install -Time '25:00' -Yes 6>$null } catch { $failed = $true }
    if (-not $failed) { throw 'Accepted an invalid time' }
    & $script -Action install -Time '04:05' -Yes 6>$null
    & $script -Action install -Time '04:05' -Yes 6>$null
    if ($global:tasks.Count -ne 2) { throw "Expected two tasks, got $($global:tasks.Count)" }
    $daily = $global:tasks.Values | Where-Object { $_ -like '*nas-backup >>*' }
    $weekly = $global:tasks.Values | Where-Object { $_ -like '*nas-backup-verify*' }
    if ($daily -notlike '*/SC DAILY /ST 04:05*' -or $weekly -notlike '*/SC WEEKLY /D SUN /ST 06:05*') { throw "Unexpected schedule: $($global:tasks.Values -join ' | ')" }
    & $script -Action remove -Yes 6>$null
    if ($global:tasks.Count -ne 0) { throw 'Tasks left after remove' }
    Write-Host 'PASS nas-backup-schedule on Windows: once, validated, removable'
} finally {
    if (-not $hadBackupEnv -and (Test-Path -LiteralPath $backupEnv)) { Remove-Item -LiteralPath $backupEnv -Force }
    Remove-Item Function:\schtasks, Function:\make -ErrorAction SilentlyContinue
}
