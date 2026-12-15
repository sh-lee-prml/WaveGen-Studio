# Runs only against the portable installation containing this script.
# An explicit model change never touches data/, Flash or a shared license.
param(
    [Parameter(Mandatory=$true)][ValidateSet('vspec','reuse','transcription')][string]$Pack,
    [Parameter(Mandatory=$true)][ValidateSet('install','remove')][string]$Operation,
    [Parameter(Mandatory=$true)][ValidatePattern('^[0-9a-f]{32}$')][string]$Ticket
)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'package-common.ps1')
. (Join-Path $PSScriptRoot 'transcription.ps1')
$root = Split-Path -Parent $PSScriptRoot
$mapping = [IO.MemoryMappedFiles.MemoryMappedFile]::OpenExisting("Local\WaveGenStudio-$Ticket")
$progress = $mapping.CreateViewAccessor(0,12)
$script:failure = 1
$installLock = $null
$stage = ''
$created = $false
$committed = $false
$rollbackNeeded = $false
$script:completed = 0L
$script:total = 0L

function Set-ModelProgress([int]$Phase, [long]$Current=0) {
    $percent = if ($script:total -gt 0) { [int][math]::Min(100,[math]::Floor(($script:completed+$Current)*100.0/$script:total)) } else { 0 }
    $progress.Write(4,[int]$percent)
    $progress.Write(0,[int]$Phase)
    if ($progress.ReadInt32(8) -ne 0) { $script:failure=2; throw 'Cancelled.' }
}

function Get-ModelFile([string]$Uri, [string]$Name, [string]$Sha256, [long]$Size, [switch]$Config) {
    if ($Uri -cnotmatch '^https://huggingface\.co/[A-Za-z0-9_./-]+$' -or $Name -cnotmatch '^[A-Za-z0-9_.-]+$' -or $Sha256 -cnotmatch '^[a-f0-9]{64}$') { throw 'Invalid pinned artifact.' }
    $target = Get-SafeChild $cache $Name
    $partial = Get-SafeChild $cache ($Name+'.partial')
    Set-ModelProgress 2
    if (Test-Path -LiteralPath $target -PathType Leaf) {
        if ((Get-FileDigest $target) -cne $Sha256) { $script:failure=4; throw 'Unrecognized cached package.' }
    } else {
        # Only a verified complete artifact moves out of the resumable cache.
        $start = [Diagnostics.ProcessStartInfo]::new()
        $start.FileName = Join-Path ([Environment]::SystemDirectory) 'curl.exe'
        $start.UseShellExecute = $false
        $start.CreateNoWindow = $true
        $start.WorkingDirectory = $cache
        $start.Arguments = "--disable --fail --silent --location --proto =https --proto-redir =https --connect-timeout 20 --max-time 3600 --speed-limit 1024 --speed-time 60 --retry 1 --continue-at - --output $Name.partial $Uri"
        $process = [Diagnostics.Process]::Start($start)
        try {
            while (!$process.WaitForExit(200)) {
                $bytes = if (!$Config -and (Test-Path -LiteralPath $partial)) { (Get-Item -LiteralPath $partial).Length } else { 0 }
                Set-ModelProgress 1 $bytes
            }
            if ($process.ExitCode -ne 0) { $script:failure=3; throw 'Unable to download package.' }
        } finally {
            if (!$process.HasExited) { $process.Kill(); $process.WaitForExit() }
            $process.Dispose()
        }
        Set-ModelProgress 2
        if ((Get-FileDigest $partial) -cne $Sha256) {
            $script:failure=4
            Remove-Item -LiteralPath $partial -Force
            throw 'Download verification failed.'
        }
        [IO.File]::Move($partial,$target)
    }
    if (!$Config) {
        $actual=(Get-Item -LiteralPath $target).Length
        if ($Size -gt 0 -and $actual -ne $Size) { $script:failure=4; throw 'Wrong package length.' }
        $script:completed += $actual
    }
    return $target
}

function Test-ModelDirectory([string]$Path, [hashtable]$Files) {
    # A changed, additional or linked entry belongs to the user. Never move
    # the folder out of the live model tree if any such entry is present.
    foreach ($file in Get-ChildItem -LiteralPath $Path -Force) {
        if ($file.PSIsContainer -or ($file.Attributes -band [IO.FileAttributes]::ReparsePoint) -or
            !$Files.ContainsKey($file.Name) -or (Get-FileDigest $file.FullName) -cne $Files[$file.Name]) {
            $script:failure=5
            throw 'Unrecognized file in model directory.'
        }
    }
}

try {
    $installLock = Open-StudioLock $root 'install'
    Set-ModelProgress 0
    $receipt = Get-SafeChild $root '.studio-install.json'
    $record = Get-Content -Raw -LiteralPath $receipt | ConvertFrom-Json
    if ($record.schema_version -ne 1 -or $record.repository -cne 'sh-lee-prml/WaveGen-Studio' -or 'flash' -notin $record.assets.id) { throw 'Unrecognized installation.' }
    $destination = Get-SafeChild $root "model/$Pack" -ProtectUserData
    $stage = Get-SafeChild $root "downloads/transaction-$Ticket"
    if (Test-Path -LiteralPath $stage) { throw 'Staging collision.' }
    [void](New-Item -ItemType Directory -Path $stage)
    $created=$true
    $old = Join-Path $stage 'previous'
    $pending = Join-Path $stage "model/$Pack"
    $cache = Get-SafeChild $root 'downloads'
    $expected = @{}
    $cached = @{}
    if ($Pack -eq 'transcription') {
        $cache = Get-SafeChild $root 'downloads/asr-pending'
        $script:total = 545625179
        foreach ($file in Get-TranscriptionFiles) {
            $expected[$file.Name]=$file.SHA256
            $cached[$file.Name]=$file.SHA256
        }
    } else {
        $catalog = Get-Content -Raw -LiteralPath (Get-SafeChild $root 'scripts/model-catalog.json') | ConvertFrom-Json
        $asset = $catalog.assets | Where-Object { $_.id -ceq $Pack }
        $script:total = $asset.size
        foreach ($entry in $asset.files.PSObject.Properties) {
            if ($entry.Name.StartsWith("model/$Pack/")) { $expected[$entry.Name.Split('/')[-1]]=$entry.Value }
        }
        $cached[$asset.name] = $asset.sha256
        $record.assets = @($record.assets | Where-Object { $_.id -ne $Pack })
        if ($Operation -eq 'install') { $record.assets += $asset }
    }
    if ($expected.Count -eq 0) { throw 'Empty component.' }
    $exists = Test-Path -LiteralPath $destination -PathType Container
    if ($exists) { Test-ModelDirectory $destination $expected }
    if ($Operation -eq 'install') {
        [void][IO.Directory]::CreateDirectory($cache)
        if ($Pack -eq 'transcription') {
            [void][IO.Directory]::CreateDirectory($pending)
            foreach ($file in Get-TranscriptionFiles) {
                $source = Get-ModelFile $file.Uri $file.Name $file.SHA256 0
                [IO.File]::Copy($source,(Get-SafeChild $pending $file.Name))
            }
        } else {
            $config = $catalog.model_config
            [void](Get-ModelFile $config.url ("model-config-"+$config.sha256+".json") $config.sha256 0 -Config)
            $resolved = Resolve-ModelPackages -Manifest $catalog -PendingAssets @($asset) -CacheDirectory $cache -Offline
            $archive = Get-ModelFile $resolved.url $asset.name $asset.sha256 $asset.size
            Set-ModelProgress 3
            Expand-SafeZip -Archive $archive -Destination $stage -ProtectUserData
            foreach ($entry in $asset.files.PSObject.Properties) {
                Set-ModelProgress 2
                $filePath = Get-SafeChild $stage $entry.Name -ProtectUserData
                if (!(Test-Path -LiteralPath $filePath -PathType Leaf) -or (Get-FileDigest $filePath) -cne $entry.Value) { $script:failure=4; throw 'File verification failed.' }
            }
        }
        if (@(Get-ChildItem -LiteralPath $pending -Force).Count -ne $expected.Count) { $script:failure=4; throw 'Incorrect file count.' }
        if ($Pack -eq 'transcription') { Test-ModelDirectory $pending $expected }
    }
    $next = Join-Path $stage 'receipt.json'
    if ($Pack -ne 'transcription') { [IO.File]::WriteAllText($next,($record | ConvertTo-Json -Depth 12),[Text.UTF8Encoding]::new($false)) }
    # Finish all validation and cancellation before the two short atomic swaps.
    if ($exists) { Test-ModelDirectory $destination $expected }
    Set-ModelProgress 4
    if ($exists) { [IO.Directory]::Move($destination,$old); $rollbackNeeded=$true }
    $placed = $false
    try {
        if ($Operation -eq 'install') { [IO.Directory]::Move($pending,$destination); $placed=$true }
        if ($Pack -ne 'transcription') { [IO.File]::Replace($next,$receipt,(Join-Path $stage 'receipt.previous')) }
        $committed=$true
    } catch {
        if ($placed) { [IO.Directory]::Move($destination,$pending) }
        if ($rollbackNeeded) { [IO.Directory]::Move($old,$destination); $rollbackNeeded=$false }
        throw
    }
    # Discard only an exact verified duplicate. A user's offline cache outside
    # the installation directory is never inspected or modified.
    foreach ($name in $cached.Keys) {
        try {
            $copy = Get-SafeChild $cache $name
            if ((Test-Path -LiteralPath $copy -PathType Leaf) -and (Get-FileDigest $copy) -ceq $cached[$name]) { Remove-Item -LiteralPath $copy -Force }
        } catch { Write-Warning 'Optional package cache cleanup skipped.' }
    }
    $script:failure=0
} catch {
    Write-Warning $_.Exception.Message
} finally {
    if ($created -and $stage -and ($committed -or !$rollbackNeeded)) {
        $transaction = Get-SafeChild $root "downloads/transaction-$Ticket"
        if ($stage -ceq $transaction -and (Test-Path -LiteralPath $transaction -PathType Container)) {
            Remove-Item -LiteralPath $transaction -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
    if ($installLock) { $installLock.Dispose() }
    $progress.Dispose()
    $mapping.Dispose()
}
exit $script:failure
