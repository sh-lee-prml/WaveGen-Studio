param(
    [ValidateSet('Codex','Claude','Both')][string]$Target,
    [ValidateNotNullOrEmpty()][string]$ProfileDirectory = $env:USERPROFILE
)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'package-common.ps1')
$studio = Split-Path -Parent $PSScriptRoot
if (!(Test-Path -LiteralPath (Join-Path $studio 'WaveGen Studio.exe') -PathType Leaf)) {
    throw 'Run this installer from the WaveGen Studio app folder.'
}
if (!$Target) {
    Write-Host 'Install or refresh the WaveGen Studio skill for your Windows user.'
    Write-Host '1. Codex       2. Claude Code       3. Both       Enter to cancel'
    $choice = Read-Host 'Choose a destination'
    switch ($choice) {
        '1' { $Target = 'Codex' }
        '2' { $Target = 'Claude' }
        '3' { $Target = 'Both' }
        default { return }
    }
}

$source = Get-SafeChild $studio 'skills/wavegen-studio'
$payload = @('SKILL.md','scripts/speak.ps1')
$files = $payload + 'studio-path.txt'
$marker = '.wavegen-studio-install.json'
$roots = @()
if ($Target -in @('Codex','Both')) { $roots += '.agents/skills' }
if ($Target -in @('Claude','Both')) { $roots += '.claude/skills' }
$transaction = [Guid]::NewGuid().ToString('N')

# Validate both destinations before changing either. An ownership receipt is
# required even when the existing folder happens to have the same skill name.
$plans = foreach ($base in $roots) {
    $root = Get-SafeChild $ProfileDirectory $base
    $path = Get-SafeChild $root 'wavegen-studio'
    $exists = Test-Path -LiteralPath $path
    if ($exists) {
        $receipt = Get-SafeChild $path $marker
        if (!(Test-Path -LiteralPath $receipt -PathType Leaf)) {
            throw "An existing skill is already at $path. Move it before installing Studio's skill."
        }
        $state = Get-Content -Raw -LiteralPath $receipt | ConvertFrom-Json
        if ($state.owner -cne 'sh-lee-prml/WaveGen-Studio') { throw "Unknown skill owner at $path." }
        foreach ($relative in $files) {
            $managed = Get-SafeChild $path $relative
            if (!(Test-Path -LiteralPath $managed -PathType Leaf) -or
                (Get-FileDigest $managed) -cne $state.hashes.PSObject.Properties[$relative].Value) {
                throw "Found local skill edits at $managed. Move the skill folder before reinstalling."
            }
        }
        if (@(Get-ChildItem -LiteralPath $path -Force).Count -ne 4 -or
            @(Get-ChildItem -LiteralPath (Join-Path $path 'scripts') -Force).Count -ne 1) {
            throw "Extra files found at $path. Move the skill folder before reinstalling."
        }
    }
    [pscustomobject]@{
        Path = $path
        Stage = Get-SafeChild $root ".studio-stage-$transaction"
        Backup = Get-SafeChild $root ".studio-backup-$transaction"
        Exists = $exists
        Moved = $false
        Installed = $false
    }
}

function Remove-SkillTransactionFiles([string]$Folder) {
    if (!(Test-Path -LiteralPath $Folder)) { return }
    foreach ($relative in $files + $marker) {
        $item = Get-SafeChild $Folder $relative
        if (Test-Path -LiteralPath $item -PathType Leaf) { Remove-Item -LiteralPath $item -Force }
    }
    $scripts = Get-SafeChild $Folder 'scripts'
    if (Test-Path -LiteralPath $scripts) { [IO.Directory]::Delete($scripts) }
    [IO.Directory]::Delete($Folder)
}

try {
    foreach ($plan in $plans) {
        New-Item -ItemType Directory -Path (Join-Path $plan.Stage 'scripts') -Force | Out-Null
        foreach ($relative in $payload) {
            Copy-Item -LiteralPath (Get-SafeChild $source $relative) -Destination (Join-Path $plan.Stage $relative)
        }
        [IO.File]::WriteAllText((Join-Path $plan.Stage 'studio-path.txt'),$studio,[Text.UTF8Encoding]::new($false))
        $hashes = @{}
        foreach ($relative in $files) { $hashes[$relative] = Get-FileDigest (Join-Path $plan.Stage $relative) }
        $record = @{owner='sh-lee-prml/WaveGen-Studio';hashes=$hashes}
        [IO.File]::WriteAllText((Join-Path $plan.Stage $marker),($record | ConvertTo-Json))
    }
    foreach ($plan in $plans) {
        if ($plan.Exists) {
            [IO.Directory]::Move($plan.Path,$plan.Backup)
            $plan.Moved = $true
        }
        [IO.Directory]::Move($plan.Stage,$plan.Path)
        $plan.Installed = $true
    }
} catch {
    foreach ($plan in $plans) {
        if ($plan.Installed) { [IO.Directory]::Move($plan.Path,$plan.Stage) }
        if ($plan.Moved) { [IO.Directory]::Move($plan.Backup,$plan.Path) }
    }
    throw
} finally {
    foreach ($plan in $plans) { Remove-SkillTransactionFiles $plan.Stage }
}
foreach ($plan in $plans) {
    if ($plan.Moved) { Remove-SkillTransactionFiles $plan.Backup }
    Write-Host "Installed $($plan.Path)"
}
Write-Host 'Start a new session in your selected agent to use the wavegen-studio skill.'
