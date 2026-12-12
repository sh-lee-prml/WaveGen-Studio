# Loaded by launch.ps1. Only the worker contacts GitHub. Installation always uses
# a complete local archive and the same transactional installer as a manual update.
function Test-AutoUpdateEnabled([string]$Directory) {
    return $env:WAVEGEN_STUDIO_AUTO_UPDATE -ne '0' -and
        !(Test-Path -LiteralPath (Join-Path $Directory 'Disable-Auto-Update.txt'))
}

function Test-NewerStudioRelease([string]$Candidate, [string]$Installed) {
    $pattern = '^(\d+\.\d+\.\d+)(?:-beta\.(\d+))?$'
    if ($Installed -cnotmatch $pattern) { return $false }
    $current = [version]$Matches[1]
    $currentBeta = $Matches[2]
    if ($Candidate -cnotmatch $pattern) { return $false }
    $next = [version]$Matches[1]
    if ($next -ne $current) { return $next -gt $current }
    if (!$currentBeta) { return $false }
    return !$Matches[2] -or [long]$Matches[2] -gt [long]$currentBeta
}

function Get-CompatibleStudioApp($Manifest, $Installed) {
    if ($Installed.repository -cne 'sh-lee-prml/WaveGen-Studio' -or
        $Manifest.repository -cne $Installed.repository -or $Manifest.schema_version -ne 1 -or
        $Manifest.tag -cne "v$($Manifest.version)" -or
        !(Test-NewerStudioRelease $Manifest.version $Installed.version)) { return }

    # Leave multi-gigabyte model or runtime changes to an explicit manual update.
    $selected = @($Installed.assets.id)
    foreach ($asset in $Manifest.assets) {
        if ($asset.required -and $asset.id -notin $selected) { return }
    }
    foreach ($previous in $Installed.assets) {
        if ($previous.id -eq 'app') { continue }
        $replacement = @($Manifest.assets | Where-Object { $_.id -eq $previous.id })
        if ($replacement.Count -ne 1 -or $replacement[0].sha256 -cne $previous.sha256) { return }
    }
    $apps = @($Manifest.assets | Where-Object { $_.id -eq 'app' })
    $name = "WaveGen-Studio-$($Manifest.version)-app-windows-x64.zip"
    $uri = "https://github.com/sh-lee-prml/WaveGen-Studio/releases/download/$($Manifest.tag)/$name"
    if ($apps.Count -ne 1 -or !$apps[0].required -or $apps[0].name -cne $name -or
        $apps[0].url -cne $uri -or $apps[0].size -le 0 -or $apps[0].size -gt 128MB) { return }
    return $apps[0]
}

function Test-StudioCheckDue([string]$Directory) {
    if (!(Test-AutoUpdateEnabled $Directory)) { return $false }
    $cache = Get-SafeChild $Directory 'downloads/auto-update'
    $marker = Get-SafeChild $cache 'last-check'
    $pending = Get-SafeChild $cache 'pending.json'
    if (Test-Path -LiteralPath $pending) { return $false }
    if (!(Test-Path -LiteralPath $marker)) { return $true }
    $elapsed = [DateTime]::UtcNow - (Get-Item -LiteralPath $marker).LastWriteTimeUtc
    return $elapsed.TotalHours -lt 0 -or $elapsed.TotalHours -ge 24
}

function Save-StudioUpdate([string]$Directory) {
    if (!(Test-StudioCheckDue $Directory)) { return }
    $cache = Get-SafeChild $Directory 'downloads/auto-update'
    $marker = Get-SafeChild $cache 'last-check'
    $pending = Get-SafeChild $cache 'pending.json'
    $installed = Get-Content -LiteralPath (Join-Path $Directory '.studio-install.json') -Raw | ConvertFrom-Json
    New-Item -ItemType Directory -Force -Path $cache | Out-Null
    [IO.File]::WriteAllText($marker, [DateTime]::UtcNow.ToString('o'))
    $releases = Invoke-RestMethod -Uri 'https://api.github.com/repos/sh-lee-prml/WaveGen-Studio/releases' -TimeoutSec 10 -Headers @{
        'User-Agent' = 'WaveGen-Studio-Updater'
        Accept = 'application/vnd.github+json'
    }
    $release = $releases | Where-Object { !$_.draft } | Select-Object -First 1
    if (!$release -or $release.tag_name -cnotmatch '^v(.+)$' -or
        !(Test-NewerStudioRelease $Matches[1] $installed.version)) { return }

    $asset = @($release.assets | Where-Object { $_.name -ceq 'manifest.json' })
    if ($asset.Count -ne 1 -or $asset[0].size -gt 2MB -or
        $asset[0].digest -cnotmatch '^sha256:([a-f0-9]{64})$') { return }
    $digest = $Matches[1]
    $manifestPath = Get-SafeChild $cache "$digest.json"
    $uri = "https://github.com/sh-lee-prml/WaveGen-Studio/releases/download/$($release.tag_name)/manifest.json"
    Get-VerifiedDownload -Uri $uri -Destination $manifestPath -Sha256 $digest -TimeoutSec 20 -Fresh
    $manifest = Get-Content -LiteralPath $manifestPath -Raw | ConvertFrom-Json
    $app = Get-CompatibleStudioApp $manifest $installed
    if (!$app -or $manifest.tag -cne $release.tag_name) { return }
    $zip = @($release.assets | Where-Object { $_.name -ceq $app.name })
    if ($zip.Count -ne 1 -or $zip[0].digest -cne "sha256:$($app.sha256)" -or $zip[0].size -ne $app.size) { return }
    $archive = Get-SafeChild $cache $app.name
    Get-VerifiedDownload -Uri $app.url -Destination $archive -Sha256 $app.sha256 -TimeoutSec 90 -Fresh
    if (!(Test-AutoUpdateEnabled $Directory)) { return }
    $temp = Get-SafeChild $cache 'pending.tmp'
    [IO.File]::WriteAllText($temp, (@{sha256=$digest;from=$installed.version} | ConvertTo-Json))
    [IO.File]::Move($temp,$pending)
}

function Install-PendingStudioUpdate([string]$Directory) {
    $cache = Get-SafeChild $Directory 'downloads/auto-update'
    $pending = Get-SafeChild $cache 'pending.json'
    if (!(Test-Path -LiteralPath $pending) -or !(Test-AutoUpdateEnabled $Directory)) { return }
    Assert-AppClosed $Directory
    try {
        $ticket = Get-Content -Raw -LiteralPath $pending | ConvertFrom-Json
        $installed = Get-Content -Raw -LiteralPath (Join-Path $Directory '.studio-install.json') | ConvertFrom-Json
        if ($ticket.from -cne $installed.version -or $ticket.sha256 -cnotmatch '^[a-f0-9]{64}$') { return }
        $file = Get-SafeChild $cache "$($ticket.sha256).json"
        if ((Get-FileDigest $file) -cne $ticket.sha256) { throw 'Cached release manifest checksum failed.' }
        $manifest = Get-Content -Raw -LiteralPath $file | ConvertFrom-Json
        if (!(Get-CompatibleStudioApp $manifest $installed)) { return }
        $models = @($installed.assets.id | Where-Object { $_ -in @('flash','vspec','reuse') })
        Write-Host "Applying Studio $($manifest.version) before launch..."
        Install-VerifiedRelease -Manifest $manifest -InstallDirectory $Directory -CacheDirectory $cache -Models $models -Offline
    } finally {
        Remove-Item -LiteralPath $pending -Force
    }
}
