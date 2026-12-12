param(
    [string]$InstallDirectory = (Split-Path -Parent $PSScriptRoot),
    [string]$CacheDirectory = ''
)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'package-common.ps1')
. (Join-Path $PSScriptRoot 'transcription.ps1')
$InstallDirectory = (Resolve-Path -LiteralPath $InstallDirectory).Path
$receipt = Get-SafeChild $InstallDirectory '.studio-install.json'
if (!(Test-Path -LiteralPath $receipt -PathType Leaf) -or
    (Get-Content -Raw -LiteralPath $receipt | ConvertFrom-Json).repository -cne 'sh-lee-prml/WaveGen-Studio') {
    throw 'Run Install-WaveGen-Studio.cmd in the app folder first.'
}
$lock = Open-StudioLock $InstallDirectory 'install'
try {
    Install-TranscriptionFiles -InstallDirectory $InstallDirectory -CacheDirectory $CacheDirectory
} finally {
    $lock.Dispose()
}
