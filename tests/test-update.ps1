$ErrorActionPreference='Stop'
. (Join-Path (Split-Path -Parent $PSScriptRoot) 'scripts/package-common.ps1')
$caseRoot=Join-Path (Split-Path -Parent $PSScriptRoot) ('test-output/u'+[Guid]::NewGuid().ToString('N').Substring(0,6))
$cache=Join-Path $caseRoot 'cache';$installation=Join-Path $caseRoot 'app'
New-Item -ItemType Directory -Force -Path $cache | Out-Null
$checks=0
function Check([bool]$Value,[string]$Message){if(!$Value){throw $Message};$script:checks++}
function New-Release([string]$Version,[hashtable]$AppFiles){
    $assets=@()
    foreach($id in @('app','runtime','flash')){
        $dir=Join-Path $caseRoot ($Version+'-'+$id);New-Item -ItemType Directory -Force -Path $dir|Out-Null
        $contents=if($id-eq'app'){$AppFiles}elseif($id-eq'runtime'){@{'runtime.txt'='runtime'}}else{@{'model/test.bin'='model'}}
        $hashes=@{}
        foreach($name in $contents.Keys){$p=Get-SafeChild $dir $name;New-Item -ItemType Directory -Force -Path (Split-Path -Parent $p)|Out-Null;[IO.File]::WriteAllText($p,$contents[$name]);$hashes[$name]=Get-FileDigest $p}
        $archive=Join-Path $cache ($Version+'-'+$id+'.zip');[IO.Compression.ZipFile]::CreateFromDirectory($dir,$archive)
        $assets+=[pscustomobject]@{id=$id;name=(Split-Path -Leaf $archive);url='https://example.invalid/not-used';sha256=(Get-FileDigest $archive);size=(Get-Item $archive).Length;required=$true;files=[pscustomobject]$hashes}
    }
    return [pscustomobject]@{schema_version=1;version=$Version;repository='sh-lee-prml/WaveGen-Studio';assets=$assets}
}
function Apply([object]$Manifest){Install-VerifiedRelease -Manifest $Manifest -InstallDirectory $installation -CacheDirectory $cache -Models flash -Offline}
function Must-Fail([scriptblock]$Action,[string]$Message){$failed=$false;try{&$Action}catch{$failed=$true};Check $failed $Message}
$one=New-Release '0.1.0-beta.1' @{'first.txt'='old';'obsolete.txt'='retire me';'second.txt'='second old'}
Must-Fail {Install-VerifiedRelease -Manifest $one -InstallDirectory (Join-Path $caseRoot ('x'*129)) -CacheDirectory $cache -Models flash -Offline} 'Excessive installation path was accepted'
Apply $one
Check ((Get-Content -Raw (Join-Path $installation 'first.txt'))-eq'old') 'Fresh offline installation failed'
New-Item -ItemType Directory -Force -Path (Join-Path $installation 'data/voices')|Out-Null
[IO.File]::WriteAllText((Join-Path $installation 'data/voices/private.json'),'private voice sentinel')
[IO.File]::WriteAllText((Join-Path $installation 'user-note.txt'),'keep unrelated file')
$privateHash=Get-FileDigest (Join-Path $installation 'data/voices/private.json')
$two=New-Release '0.1.0-beta.2' @{'first.txt'='new';'second.txt'='second new'}
Apply $two
Check ((Get-FileDigest (Join-Path $installation 'data/voices/private.json'))-eq$privateHash) 'Update changed user data'
Check ((Get-Content -Raw (Join-Path $installation 'user-note.txt'))-eq'keep unrelated file') 'Update removed an unmanaged file'
Check (!(Test-Path (Join-Path $installation 'obsolete.txt'))) 'Retired managed file was not removed'
Check (@(Get-ChildItem -LiteralPath (Join-Path $installation 'backups') -Recurse -Filter obsolete.txt).Count-eq1) 'Retired file was not backed up'
$appOnly=New-Release '0.1.0-beta.21' @{'first.txt'='new';'second.txt'='second new';'version.txt'='app-only update'}
$appOnly|Add-Member -NotePropertyName model_config -NotePropertyValue ([pscustomobject]@{repository='LeeSangHoon/WaveGen';revision=('a'*40);url='https://huggingface.co/LeeSangHoon/WaveGen/resolve/'+('a'*40)+'/config.json';sha256=('f'*64)})
foreach($asset in $appOnly.assets|Where-Object {$_.id-ne'app'}){
    Remove-Item -LiteralPath (Join-Path $cache $asset.name)
    $asset.name='renamed-no-cache-'+$asset.name
}
Apply $appOnly
Check ((Get-Content -Raw (Join-Path $installation 'version.txt'))-eq'app-only update') 'App-only update failed when unchanged model/runtime archives were absent'
Check ((Get-Content -Raw (Join-Path $installation 'model/test.bin'))-eq'model') 'App-only update changed the model'
Check (!(Test-Path -LiteralPath (Join-Path $cache ('model-config-'+('f'*64)+'.json')))) 'Unchanged installed models unnecessarily downloaded a configuration'
$appManifest = Join-Path $caseRoot 'app-update.json'
$appOnly | ConvertTo-Json -Depth 20 | Set-Content -LiteralPath $appManifest -Encoding utf8
& (Join-Path $PSScriptRoot '../scripts/update.ps1') -InstallDirectory $installation -ManifestPath $appManifest -CacheDirectory $cache
$installed = Get-Content -Raw (Join-Path $installation '.studio-install.json') | ConvertFrom-Json
Check (@($installed.assets | Where-Object { $_.id -in @('vspec','reuse') }).Count -eq 0) 'A Flash-only update added an optional model'
$snapshot=Get-FileDigest (Join-Path $installation 'first.txt')
$bad=($two|ConvertTo-Json -Depth 20|ConvertFrom-Json);$bad.assets[0].sha256='0'*64;$bad.assets[0].files.'first.txt'='0'*64
Must-Fail {Apply $bad} 'Invalid archive checksum was accepted'
Check ((Get-FileDigest (Join-Path $installation 'first.txt'))-eq$snapshot) 'Failed verification changed installed files'
$bad=New-Release '0.1.0-beta.3' @{'data/voices/private.json'='destroy'}
Must-Fail {Apply $bad} 'A package was allowed to write data/'
$bad=($two|ConvertTo-Json -Depth 20|ConvertFrom-Json);$bad.assets[0].files|Add-Member -NotePropertyName '../outside.txt' -NotePropertyValue ('0'*64)
Must-Fail {Apply $bad} 'Path traversal was accepted'
$zip=Join-Path $caseRoot 'traversal.zip';$stream=[IO.File]::Open($zip,[IO.FileMode]::Create);$archive=[IO.Compression.ZipArchive]::new($stream,[IO.Compression.ZipArchiveMode]::Create)
$entry=$archive.CreateEntry('../outside.txt');$writer=[IO.StreamWriter]::new($entry.Open());$writer.Write('bad');$writer.Dispose();$archive.Dispose();$stream.Dispose()
Must-Fail {Expand-SafeZip -Archive $zip -Destination (Join-Path $caseRoot 'bad-expand')} 'ZIP traversal was accepted'
# Override just the filesystem copy command to inject one mid-commit I/O error.
# Production installer has no test bypass or fault flag.
$three=New-Release '0.1.0-beta.4' @{'first.txt'='third';'second.txt'='third second'}
$script:inject=$true;$script:copies=0
function Copy-Item {
    param([string]$LiteralPath,[string]$Destination,[switch]$Force)
    if($Destination.StartsWith($installation+[IO.Path]::DirectorySeparatorChar) -and !$Destination.Contains('backups') -and $script:inject){$script:copies++;if($script:copies-eq2){$script:inject=$false;throw 'Injected write failure'}}
    Microsoft.PowerShell.Management\Copy-Item -LiteralPath $LiteralPath -Destination $Destination -Force:$Force
}
Must-Fail {Apply $three} 'Injected commit error did not fail'
Remove-Item Function:\Copy-Item
Check ((Get-Content -Raw (Join-Path $installation 'first.txt'))-eq'new' -and (Get-Content -Raw (Join-Path $installation 'second.txt'))-eq'second new') 'Failed commit was not rolled back'
Check ((Get-FileDigest (Join-Path $installation 'data/voices/private.json'))-eq$privateHash) 'Rollback touched private data'
. (Join-Path $PSScriptRoot '../scripts/auto-update.ps1')
Check (Test-NewerStudioRelease '0.3.0-beta.10' '0.3.0-beta.2') 'Beta numbers must be compared numerically'
Check (Test-NewerStudioRelease '0.3.0' '0.3.0-beta.10') 'Stable release did not supersede beta'
Check (!(Test-NewerStudioRelease '0.3.0-beta.10' '0.3.0')) 'Stable release regressed to its own beta'
Check (!(Test-NewerStudioRelease '0.2.0' '0.3.0-beta.1')) 'Older stable release was accepted'
Check (!(Test-NewerStudioRelease '0.3.0-beta.1' '0.3.0-beta.1')) 'Same version was accepted'
Check (!(Test-NewerStudioRelease '0.3.0-preview' '0.2.0-beta.1')) 'Unknown release channel was accepted'
$lock = Open-StudioLock $installation 'install'
try {
    Must-Fail { Open-StudioLock $installation 'install' } 'A second concurrent installer acquired the lock'
} finally { $lock.Dispose() }

# Simulate the public releases endpoint. The test still verifies a real ZIP and
# hands it to the ordinary offline installer without contacting the network.
$upgrade = New-Release '0.3.0-beta.1' @{'first.txt'='automatic';'second.txt'='test'}
$upgrade | Add-Member -NotePropertyName tag -NotePropertyValue ('v'+$upgrade.version)
$app = $upgrade.assets[0]
$zipName = "WaveGen-Studio-$($upgrade.version)-app-windows-x64.zip"
$autoCache = Join-Path $installation 'downloads/auto-update'
New-Item -ItemType Directory -Path $autoCache -Force | Out-Null
Copy-Item -LiteralPath (Join-Path $cache $app.name) -Destination (Join-Path $autoCache $zipName)
$app.name = $zipName
$app.url = "https://github.com/sh-lee-prml/WaveGen-Studio/releases/download/$($upgrade.tag)/$zipName"
$upgrade.assets[1].sha256 = 'a'*64
Check (!(Get-CompatibleStudioApp $upgrade $installed)) 'Changed runtime triggered an automatic download'
$upgrade.assets[1].sha256 = $installed.assets[1].sha256
$upgrade.assets[2].sha256 = $installed.assets[2].sha256
$manifestFile = Join-Path $caseRoot 'auto.json'
$upgrade | ConvertTo-Json -Depth 20 | Set-Content -LiteralPath $manifestFile -Encoding utf8
$digest = Get-FileDigest $manifestFile
$cached = Join-Path $autoCache "$digest.json"
Copy-Item -LiteralPath $manifestFile -Destination $cached
$pending = Join-Path $autoCache 'pending.json'
$script:releaseRequests = 0
function Invoke-RestMethod {
    param($Uri, $TimeoutSec, $Headers)
    $script:releaseRequests++
    return [pscustomobject]@{draft=$false;tag_name=$upgrade.tag;assets=@(
        [pscustomobject]@{name='manifest.json';size=(Get-Item $cached).Length;digest="sha256:$digest"},
        [pscustomobject]@{name=$app.name;size=$app.size;digest="sha256:$($app.sha256)"}
    )}
}
$optOut = Join-Path $installation 'Disable-Auto-Update.txt'
New-Item -ItemType File -Path $optOut | Out-Null
Save-StudioUpdate $installation
Check ($script:releaseRequests -eq 0) 'Disabled update still contacted GitHub'
Remove-Item -LiteralPath $optOut
Save-StudioUpdate $installation
Check ((Test-Path -LiteralPath $pending) -and (Get-FileDigest (Join-Path $installation 'first.txt')) -eq $snapshot) 'Background check installed a release or did not stage it'
New-Item -ItemType File -Path $optOut | Out-Null
Install-PendingStudioUpdate $installation
Check (Test-Path -LiteralPath $pending) 'Opt-out did not suspend the pending update'
Remove-Item -LiteralPath $optOut
$ticket = Get-Content -Raw -LiteralPath $pending
[IO.File]::AppendAllText($cached, ' ')
Must-Fail {Install-PendingStudioUpdate $installation} 'A modified cached manifest was accepted'
Check ((Get-FileDigest (Join-Path $installation 'first.txt')) -eq $snapshot) 'Invalid update changed the installation'
Copy-Item -LiteralPath $manifestFile -Destination $cached -Force
[IO.File]::WriteAllText($pending, $ticket)
Install-PendingStudioUpdate $installation
Check ((Get-Content -Raw (Join-Path $installation 'first.txt')) -eq 'automatic') 'Staged update did not apply'
Check ((Get-FileDigest (Join-Path $installation 'data/voices/private.json')) -eq $privateHash) 'Automatic update modified voice data'
Save-StudioUpdate $installation
Check ($script:releaseRequests -eq 1) 'Automatic check repeated within 24 hours'
Remove-Item Function:\Invoke-RestMethod
$withTranscription = New-Release '0.4.0-beta.1' @{'Install-Transcription.cmd'='synthetic';'first.txt'='fresh'}
$asrManifest = Join-Path $caseRoot 'fresh.json'
$withTranscription | ConvertTo-Json -Depth 20 | Set-Content -LiteralPath $asrManifest -Encoding utf8
$installArgs = @{ManifestPath=$asrManifest;CacheDirectory=$cache;Models='flash'}
$setup = Join-Path $PSScriptRoot '../scripts/install.ps1'
$fresh = Join-Path $caseRoot 'fresh'
$warnings = @(& $setup @installArgs -InstallDirectory $fresh 3>&1)
Check (@($warnings | Where-Object { "$_" -like '*Automatic transcription is unavailable*' }).Count -eq 1) 'A fresh install did not try the optional ASR pack'
Check ((Get-Content -Raw -LiteralPath (Join-Path $fresh 'model/test.bin')) -ceq 'model') 'Missing offline ASR pack blocked synthesis installation'
$warnings = @(& $setup @installArgs -InstallDirectory $fresh 3>&1)
Check (!@($warnings | Where-Object { "$_" -like '*transcription*' }).Count) 'Updating an existing app implicitly added the ASR pack'
$warnings = @(& $setup @installArgs -InstallDirectory (Join-Path $caseRoot 'skip') -SkipTranscription 3>&1)
Check (!@($warnings | Where-Object { "$_" -like '*transcription*' }).Count) 'An explicit ASR opt-out was ignored'
Write-Host "Passed $checks installer/update checks; offline synthetic archives only."
& (Join-Path $PSScriptRoot 'test-agent-skill.ps1')
& (Join-Path $PSScriptRoot 'test-transcription.ps1')
& (Join-Path $PSScriptRoot 'test-model-manager.ps1')
