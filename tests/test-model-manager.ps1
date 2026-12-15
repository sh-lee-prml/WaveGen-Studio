# Exercise the same PowerShell child and shared progress channel as the native
# application, using a disposable installation and tiny, local, pinned packages.
$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
. (Join-Path $repo 'scripts/package-common.ps1')
. (Join-Path $repo 'scripts/transcription.ps1')
$base = Join-Path $repo ('test-output/m' + [guid]::NewGuid().ToString('N').Substring(0,6))
$app = Join-Path $base 'Studio App'
$scripts = Join-Path $app 'scripts'
$cache = Join-Path $app 'downloads'
$asr = Join-Path $cache 'asr-pending'
$model = Join-Path $app 'model'
$stage = Join-Path $base 'source'
$receipt = Join-Path $app '.studio-install.json'
$voice = Join-Path $app 'data/voice.wav'
$flash = Join-Path $model 'flash.bin'
foreach ($path in @($scripts,$asr,$model,(Join-Path $app 'data'),(Join-Path $stage 'model/vspec'))) {
    [void][IO.Directory]::CreateDirectory($path)
}
foreach ($name in @('manage-model.ps1','package-common.ps1')) {
    Copy-Item -LiteralPath (Join-Path $repo "scripts/$name") -Destination $scripts
}
[IO.File]::WriteAllText($voice,'personal')
[IO.File]::WriteAllText($flash,'required')
[IO.File]::WriteAllText($receipt,'{"schema_version":1,"repository":"sh-lee-prml/WaveGen-Studio","assets":[{"id":"flash"}]}')
$original = Get-FileDigest $receipt
$files = @(Get-TranscriptionFiles)
foreach ($file in $files) {
    $inputPath = Join-Path $asr $file.Name
    [IO.File]::WriteAllText($inputPath,$file.Name)
    $file.SHA256 = Get-FileDigest $inputPath
}
[IO.File]::WriteAllText((Join-Path $scripts 'files.json'),($files | ConvertTo-Json))
[IO.File]::WriteAllText((Join-Path $scripts 'transcription.ps1'),
    'function Get-TranscriptionFiles { $items = Get-Content -Raw -LiteralPath (Join-Path $PSScriptRoot "files.json") | ConvertFrom-Json; return $items }')

function Invoke-ModelChange([string]$Pack, [string]$Action, [int]$Expected, [switch]$Cancel) {
    $ticket = [guid]::NewGuid().ToString('N')
    $map = [IO.MemoryMappedFiles.MemoryMappedFile]::CreateNew("Local\WaveGenStudio-$ticket",12)
    $progress = $map.CreateViewAccessor(0,12)
    try {
        if ($Cancel) { $progress.Write(8,[int]1) }
        $shell = Join-Path ([Environment]::SystemDirectory) 'WindowsPowerShell/v1.0/powershell.exe'
        $PSNativeCommandUseErrorActionPreference = $false
        $log = & $shell -NoProfile -NonInteractive -ExecutionPolicy Bypass -File (Join-Path $scripts 'manage-model.ps1') -Pack $Pack -Operation $Action -Ticket $ticket
        if ($LASTEXITCODE -ne $Expected) { throw "Unexpected $Pack $Action result $LASTEXITCODE (wanted $Expected). $log" }
        if (!$Expected -and $progress.ReadInt32(0) -ne 4) { throw 'Commit phase not reached.' }
        if (Test-Path -LiteralPath (Join-Path $cache "transaction-$ticket")) { throw 'Staging folder was left behind.' }
        if ([IO.File]::ReadAllText($voice) -cne 'personal' -or [IO.File]::ReadAllText($flash) -cne 'required') {
            throw 'A model change touched a voice or the required model.'
        }
    } finally {
        $progress.Dispose()
        $map.Dispose()
    }
}

$badFile = Join-Path $asr $files[-1].Name
$installed = Join-Path $model 'transcription'
Invoke-ModelChange transcription install 2 -Cancel
[IO.File]::WriteAllText($badFile,'corrupt')
Invoke-ModelChange transcription install 4
if (Test-Path -LiteralPath $installed) { throw 'A cancelled or corrupt package was activated.' }
[IO.File]::WriteAllText($badFile,$files[-1].Name)
Invoke-ModelChange transcription install 0
$changed = Join-Path $installed $files[-1].Name
if ((Get-FileDigest $changed) -cne $files[-1].SHA256) { throw 'Wrong installed model.' }
[IO.File]::WriteAllText($changed,'mine')
Invoke-ModelChange transcription remove 5
if ([IO.File]::ReadAllText($changed) -cne 'mine') { throw 'User file lost.' }
[IO.File]::WriteAllText($changed,$files[-1].Name)
Invoke-ModelChange transcription remove 0
if ((Test-Path -LiteralPath $installed) -or (Get-FileDigest $receipt) -cne $original) {
    throw 'Transcription removal left model files or changed component selection.'
}

# V-Spec also updates the install receipt. Block just its replacement to test
# that a failed commit puts the entire model directory back in place.
$relative = 'model/vspec/step.bin'
$bin = Join-Path $stage $relative
[IO.File]::WriteAllText($bin,'synth')
$zip = Join-Path $cache 'vspec.zip'
[IO.Compression.ZipFile]::CreateFromDirectory($stage,$zip)
$asset = @{id='vspec'; name='vspec.zip'; path='studio/vspec.zip'; size=(Get-Item $zip).Length;
    sha256=(Get-FileDigest $zip); files=@{$relative=(Get-FileDigest $bin)}}
$config = @{wavegen_studio=@{schema_version=1; releases=@{test=@{assets=@($asset)}}}}
$configPath = Join-Path $base 'config.json'
[IO.File]::WriteAllText($configPath,($config | ConvertTo-Json -Depth 12))
$digest = Get-FileDigest $configPath
Copy-Item -LiteralPath $configPath -Destination (Join-Path $cache "model-config-$digest.json")
$revision = 'a'*40
$catalog = @{version='test'; assets=@($asset); model_config=@{repository='LeeSangHoon/WaveGen'; revision=$revision;
    sha256=$digest; url="https://huggingface.co/LeeSangHoon/WaveGen/resolve/$revision/config.json"}}
[IO.File]::WriteAllText((Join-Path $scripts 'model-catalog.json'),($catalog | ConvertTo-Json -Depth 12))
Invoke-ModelChange vspec install 0
$target = Join-Path $app $relative
$receiptHash = Get-FileDigest $receipt
if ('vspec' -notin (Get-Content -Raw $receipt | ConvertFrom-Json).assets.id) { throw 'Missing installed component.' }
$lock = [IO.File]::OpenRead($receipt)
try { Invoke-ModelChange vspec remove 1 } finally { $lock.Dispose() }
if ((Get-FileDigest $receipt) -cne $receiptHash -or [IO.File]::ReadAllText($target) -cne 'synth') { throw 'Model swap failed to roll back.' }
Invoke-ModelChange vspec remove 0
if ((Test-Path -LiteralPath $target) -or 'vspec' -in (Get-Content -Raw $receipt | ConvertFrom-Json).assets.id) { throw 'Bad component removal.' }
Write-Host 'Passed pack cancellation, hash checks, protecting edits, install, rollback and removal offline.'
