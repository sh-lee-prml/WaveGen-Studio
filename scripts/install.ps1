param(
    [string]$InstallDirectory = '',
    [string]$ReleaseTag = 'latest',
    [ValidateSet('flash','vspec','reuse')][string[]]$Models = @('flash','vspec','reuse'),
    [switch]$InstallVcRuntime,
    [string]$ManifestPath = '',
    [string]$CacheDirectory = '',
    [switch]$SkipTranscription
)
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'package-common.ps1')
if (!$InstallDirectory) { $InstallDirectory=Join-Path $env:LOCALAPPDATA 'WaveGen Studio' }
if (!$CacheDirectory) { $CacheDirectory=Join-Path $InstallDirectory 'downloads' }
if ($InstallVcRuntime) {
    New-Item -ItemType Directory -Force -Path $CacheDirectory | Out-Null
    $redist=Join-Path $CacheDirectory 'vc_redist.x64.exe'
    Write-Host 'Downloading the Microsoft Visual C++ x64 runtime directly from Microsoft. Windows may request administrator permission.'
    Invoke-WebRequest -UseBasicParsing -Uri 'https://aka.ms/vc14/vc_redist.x64.exe' -OutFile $redist
    $signature=Get-AuthenticodeSignature -LiteralPath $redist
    if ($signature.Status -ne 'Valid' -or $signature.SignerCertificate.Subject -notmatch 'Microsoft Corporation') { throw 'Microsoft runtime signature verification failed.' }
    $process=Start-Process -FilePath $redist -ArgumentList '/install','/passive','/norestart' -Wait -PassThru -WindowStyle Hidden
    if ($process.ExitCode -notin @(0,1638,3010)) { throw "Microsoft runtime installer failed: $($process.ExitCode)" }
}
if (!(Test-Path -LiteralPath (Join-Path $env:SystemRoot 'System32/vcruntime140.dll'))) {
    Write-Warning 'Microsoft Visual C++ x64 runtime is required. Install it from https://aka.ms/vc14/vc_redist.x64.exe or rerun with -InstallVcRuntime. It is not mirrored in this release.'
}
$manifest=Get-ReleaseManifest -ReleaseTag $ReleaseTag -ManifestPath $ManifestPath -CacheDirectory $CacheDirectory
$installLock = Open-StudioLock $InstallDirectory 'install'
try {
    $fresh = !(Test-Path -LiteralPath (Join-Path $InstallDirectory '.studio-install.json'))
    Install-VerifiedRelease -Manifest $manifest -InstallDirectory $InstallDirectory -CacheDirectory $CacheDirectory -Models $Models -Offline:([bool]$ManifestPath)
    # The optional ASR pack is separate from the synthesis packs. Updating the
    # app must never add a model or override a previous installation choice.
    if ($fresh -and !$SkipTranscription -and (Test-Path -LiteralPath (Join-Path $InstallDirectory 'Install-Transcription.cmd') -PathType Leaf)) {
        try {
            . (Join-Path $PSScriptRoot 'transcription.ps1')
            $localFiles = if ($ManifestPath) { Join-Path $CacheDirectory 'transcription' } else { '' }
            Install-TranscriptionFiles -InstallDirectory $InstallDirectory -CacheDirectory $localFiles
        } catch {
            Write-Warning "Studio is installed. Automatic transcription is unavailable. $($_.Exception.Message)"
            Write-Warning 'You can type reference text manually or close Studio and run Install-Transcription.cmd to retry.'
        }
    }
} finally {
    $installLock.Dispose()
}
