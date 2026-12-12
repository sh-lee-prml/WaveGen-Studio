$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '../scripts/package-common.ps1')
. (Join-Path $PSScriptRoot '../scripts/transcription.ps1')
$base = Join-Path (Split-Path -Parent $PSScriptRoot) ('test-output/t' + [guid]::NewGuid().ToString('N').Substring(0,6))
$app = Join-Path $base 'app'
$cache = Join-Path $base 'local cache'
$destination = Join-Path $app 'model/transcription'
New-Item -ItemType Directory -Force -Path $cache,$app | Out-Null
$files = @(Get-TranscriptionFiles)
if ($files.Count -ne 5) { throw 'Expected four model files plus one tokenizer.' }
foreach ($file in $files) {
    if ($file.Uri -cnotmatch '^https://huggingface\.co/onnx-community/cohere-transcribe-2\.0-nano-ONNX/resolve/[0-9a-f]{40}/(onnx/)?[a-z0-9_.]+$' -or
        $file.SHA256 -cnotmatch '^[a-f0-9]{64}$' -or $file.Name -cne $file.Uri.Split('/')[-1]) {
        throw 'Unpinned transcription asset.'
    }
    $path = Get-SafeChild $cache $file.Name
    [IO.File]::WriteAllText($path,$file.Name)
    $file.SHA256 = Get-FileDigest $path
}
# Exercise the real verifier and transaction with five tiny files and no network.
function Get-TranscriptionFiles { $script:files }
function Get-VerifiedDownload { throw 'Unexpected network request.' }
function Expect-Rejection([scriptblock]$Action) {
    try { & $Action } catch { return }
    throw 'An invalid transcription pack was accepted.'
}
$standalone = Join-Path $PSScriptRoot '../scripts/install-transcription.ps1'
Expect-Rejection { & $standalone -InstallDirectory $app -CacheDirectory $cache }
$last = Join-Path $cache $files[-1].Name
[IO.File]::WriteAllText($last,'corrupted')
Expect-Rejection { Install-TranscriptionFiles $app $cache }
if (Test-Path -LiteralPath $destination) { throw 'An unverified pack was activated.' }
[IO.File]::WriteAllText($last,$files[-1].Name)
Install-TranscriptionFiles $app $cache
Install-TranscriptionFiles $app
foreach ($file in $files) {
    if ((Get-FileDigest (Join-Path $destination $file.Name)) -cne $file.SHA256 -or
        (Get-FileDigest (Join-Path $cache $file.Name)) -cne $file.SHA256) {
        throw 'Installation used the wrong files or consumed the offline cache.'
    }
}
# Block the second replacement so the first one must be rolled back.
$firstTarget = Join-Path $destination $files[0].Name
$secondTarget = Join-Path $destination $files[1].Name
[IO.File]::WriteAllText($firstTarget,'first')
[IO.File]::WriteAllText($secondTarget,'second')
$lock = [IO.File]::OpenRead($secondTarget)
try { Expect-Rejection { Install-TranscriptionFiles $app $cache } } finally { $lock.Dispose() }
if ([IO.File]::ReadAllText($firstTarget) -cne 'first' -or [IO.File]::ReadAllText($secondTarget) -cne 'second') {
    throw 'Transcription rollback failed.'
}
Install-TranscriptionFiles $app $cache
if ((Get-FileDigest $firstTarget) -cne $files[0].SHA256 -or (Get-FileDigest $secondTarget) -cne $files[1].SHA256) {
    throw 'Transcription repair failed.'
}
Write-Host 'Passed local transcription pinning, offline cache, repair, reuse and rollback tests.'
