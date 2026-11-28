# Restore rehearsal on Windows PowerShell 5.1 with a stand-in for docker: an empty file is
# refused, a corrupt archive fails and the throwaway container is removed in every case.
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$script = (Resolve-Path (Join-Path $PSScriptRoot '../scripts/backup-verify.ps1')).Path
$tokens = $null; $parseErrors = $null
[void][System.Management.Automation.Language.Parser]::ParseFile($script, [ref]$tokens, [ref]$parseErrors)
if ($parseErrors.Count -gt 0) { throw ($parseErrors | Out-String) }
$temp = Join-Path ([System.IO.Path]::GetTempPath()) ('foundry-verify-' + [Guid]::NewGuid().ToString('N'))
try {
    [void](New-Item -ItemType Directory -Path $temp)
    $empty = Join-Path $temp 'postgres-empty.dump'
    [System.IO.File]::WriteAllText($empty, '')
    $failed = $false
    try { & $script -Path $empty 6>$null | Out-Null } catch { $failed = $true }
    if (-not $failed) { throw 'An empty dump was accepted' }

    $corrupt = Join-Path $temp 'postgres-corrupt.dump'
    [System.IO.File]::WriteAllText($corrupt, 'not a dump')
    $global:dockerCalls = New-Object System.Collections.ArrayList
    function global:docker {
        [void]$global:dockerCalls.Add(($args -join ' '))
        $global:LASTEXITCODE = 0
        if ($args[0] -eq 'compose') { return 'postgres:17-alpine' }
        if ($args[0] -eq 'exec' -and $args -contains '--list') { $global:LASTEXITCODE = 1 }
    }
    $failed = $false
    try { & $script -Path $corrupt 6>$null | Out-Null } catch { $failed = $true; $message = $_.Exception.Message }
    if (-not $failed) { throw 'A corrupt dump was accepted' }
    if ($message -notmatch 'not a readable pg_dump archive') { throw "Unexpected failure: $message" }
    if (-not ($global:dockerCalls | Where-Object { $_ -like 'rm -f foundry-backup-verify-*' })) { throw 'The throwaway container was not removed' }
    if (-not ($global:dockerCalls | Where-Object { $_ -like 'run -d *--network none*:/backup.dump:ro*' })) { throw 'The dump must be mounted read-only without network' }
    Write-Host 'PASS backup-verify on Windows: empty and corrupt dumps fail, cleanup always runs'
} finally {
    Remove-Item Function:\docker -ErrorAction SilentlyContinue
    if (Test-Path -LiteralPath $temp) { Remove-Item -LiteralPath $temp -Recurse -Force }
}
