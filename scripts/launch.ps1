param([switch]$Check)
$ErrorActionPreference = 'Stop'
$directory = Split-Path -Parent $PSScriptRoot
. (Join-Path $PSScriptRoot 'package-common.ps1')
. (Join-Path $PSScriptRoot 'auto-update.ps1')
if ($Check) {
    $workerLock = Open-StudioLock $directory 'auto-check'
    try {
        Save-StudioUpdate $directory
    } catch {
        # A network outage must never interrupt a session.
        Write-Warning $_.Exception.Message
    } finally {
        $workerLock.Dispose()
    }
    return
}

$installLock = Open-StudioLock $directory 'install'
try {
    if (Test-AutoUpdateEnabled $directory) {
        try {
            Install-PendingStudioUpdate $directory
        } catch {
            Write-Warning "Studio could not apply its cached update. $($_.Exception.Message)"
        }
    }
    Start-Process -FilePath (Join-Path $directory 'WaveGen Studio.exe') -WorkingDirectory $directory -WindowStyle Hidden
} finally {
    $installLock.Dispose()
}
try {
    if (Test-StudioCheckDue $directory) {
        $shell = Join-Path $env:SystemRoot 'System32/WindowsPowerShell/v1.0/powershell.exe'
        Start-Process -FilePath $shell -WindowStyle Hidden -ArgumentList @(
            '-NoProfile','-NonInteractive','-ExecutionPolicy','Bypass','-File',"`"$PSCommandPath`"",'-Check'
        )
    }
} catch {
    Write-Warning 'Automatic update check unavailable. Use Update-WaveGen-Studio.cmd to check manually.'
}
