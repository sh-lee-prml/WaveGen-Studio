[CmdletBinding(DefaultParameterSetName='Text')]
param(
    [Parameter(Mandatory,ParameterSetName='List')][switch]$ListVoices,
    [Parameter(Mandatory,ParameterSetName='Transcribe')][string]$TranscribeFile,
    [Parameter(Mandatory,ParameterSetName='Text')][string]$Text,
    [Parameter(Mandatory,ParameterSetName='File')][string]$TextFile,
    [Parameter(Mandatory,ParameterSetName='Text')]
    [Parameter(Mandatory,ParameterSetName='File')][string]$OutputFile,
    [string]$Voice='Iris',
    [ValidatePattern('^[a-f0-9]{32}$')][string]$VoiceId,
    [ValidateSet('flash','vspec')][string]$Model='flash',
    [ValidateRange(0.25,4.0)][double]$Speed=1.0,
    [ValidateRange(0,2147483647)][int]$Seed=23,
    [ValidateRange(1024,65535)][int]$Port=8765,
    [string]$StudioDirectory
)
$ErrorActionPreference='Stop'
$ProgressPreference='SilentlyContinue'
if ($PSCmdlet.ParameterSetName -eq 'Transcribe') {
    $clip=Get-Item -LiteralPath $TranscribeFile
    if ($clip.PSIsContainer -or $clip.Extension -ne '.wav' -or $clip.Length -lt 44 -or $clip.Length -gt 2MB) {
        throw 'Select a mono 24 kHz PCM16 WAV reference under 30 seconds.'
    }
} elseif (!$ListVoices) {
    $destination=$ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputFile)
    if ([IO.Path]::GetExtension($destination) -ne '.wav') { throw 'Choose a .wav output file.' }
    if (Test-Path -LiteralPath $destination) { throw 'The output already exists. Use a new WAV filename.' }
    if (!(Test-Path -LiteralPath (Split-Path -Parent $destination) -PathType Container)) { throw 'Create the output directory first.' }
    if ($TextFile) { $Text=[IO.File]::ReadAllText((Resolve-Path -LiteralPath $TextFile).Path) }
    if (!$Text.Trim() -or [Text.Encoding]::UTF8.GetByteCount($Text) -gt 5000) { throw 'Enter 1 to 5,000 UTF-8 bytes of English or Mandarin Chinese text.' }
}
if ($StudioDirectory -and $PSBoundParameters.ContainsKey('Port')) { throw 'Choose either -Port or -StudioDirectory.' }
$config=Join-Path (Split-Path -Parent $PSScriptRoot) 'studio-path.txt'
if (!$StudioDirectory -and !$PSBoundParameters.ContainsKey('Port') -and (Test-Path -LiteralPath $config)) {
    $StudioDirectory=[IO.File]::ReadAllText($config).Trim()
}

function Get-StudioInstance([int]$LocalPort) {
    try {
        $status=Invoke-RestMethod -Uri "http://127.0.0.1:$LocalPort/api/status" -TimeoutSec 2 -MaximumRedirection 0
        if ($status.application -ceq 'WaveGen Studio' -and $status.port -eq $LocalPort) { return $status }
    } catch { return }
}

function Get-InstalledInstance([string]$Directory) {
    $record=Join-Path $Directory 'data/studio_instance.json'
    if (!(Test-Path -LiteralPath $record -PathType Leaf)) { return }
    try { $info=[IO.File]::ReadAllText($record) | ConvertFrom-Json } catch { return }
    if ($info.application -cne 'WaveGen Studio' -or $info.port -lt 1024 -or $info.port -gt 65535) { return }
    $instance=Get-StudioInstance $info.port
    if ($instance -and $instance.instance_id -ceq $info.instance_id) { return $instance }
}

if ($StudioDirectory) {
    $StudioDirectory=(Resolve-Path -LiteralPath $StudioDirectory).Path
    $status=Get-InstalledInstance $StudioDirectory
    if (!$status) {
        $exe=Join-Path $StudioDirectory 'WaveGen Studio.exe'
        $manifest=Join-Path $StudioDirectory '.studio-install.json'
        if (!(Test-Path -LiteralPath $exe -PathType Leaf) -or !(Test-Path -LiteralPath $manifest -PathType Leaf)) {
            throw 'Run Install-WaveGen-Studio.cmd first, or pass -Port for a running Studio.'
        }
        $installed=[IO.File]::ReadAllText($manifest) | ConvertFrom-Json
        if ($installed.repository -cne 'sh-lee-prml/WaveGen-Studio') { throw 'Unrecognized Studio installation.' }
        Start-Process -FilePath $exe -WorkingDirectory $StudioDirectory -ArgumentList '--no-browser' -WindowStyle Hidden
        $deadline=[DateTime]::UtcNow.AddSeconds(30)
        do {
            Start-Sleep -Milliseconds 300
            $status=Get-InstalledInstance $StudioDirectory
        } until ($status -or [DateTime]::UtcNow -ge $deadline)
    }
} else {
    $status=Get-StudioInstance $Port
}
if (!$status) { throw 'Start WaveGen Studio locally and supply its -Port, or pass -StudioDirectory with the installed folder.' }
if (!$ListVoices -and $status.state -eq 'loading') {
    $deadline=[DateTime]::UtcNow.AddSeconds(120)
    $instanceId=$status.instance_id
    while ($status.state -eq 'loading' -and [DateTime]::UtcNow -lt $deadline) {
        Start-Sleep -Milliseconds 400
        $status=Get-StudioInstance $status.port
        if (!$status -or $status.instance_id -cne $instanceId) { throw 'Studio restarted while loading. Check the app and try again.' }
    }
}
if ($status.state -eq 'error') { throw "Studio could not load the model. $($status.message)" }
$base="http://127.0.0.1:$([int]$status.port)"
$session=New-Object Microsoft.PowerShell.Commands.WebRequestSession
$session.Headers['X-WaveGen-Client']='studio'
$options=@{WebSession=$session;MaximumRedirection=0;UseBasicParsing=$true}
$null=Invoke-WebRequest @options -Uri "$base/" -TimeoutSec 10
if ($PSCmdlet.ParameterSetName -eq 'Transcribe') {
    if (!$status.transcription_available) { throw 'Enable local transcription in Studio 0.5 under Models, or quit Studio and run Install-Transcription.cmd.' }
    # Build the multipart body as bytes to preserve WAV data in Windows PowerShell 5.1.
    $boundary='studio'+[guid]::NewGuid().ToString('N')
    $header="--$boundary`r`nContent-Disposition: form-data; name=`"audio`"; filename=`"reference.wav`"`r`nContent-Type: audio/wav`r`n`r`n"
    $stream=[IO.MemoryStream]::new()
    try {
        foreach ($part in @([Text.Encoding]::ASCII.GetBytes($header),[IO.File]::ReadAllBytes($clip.FullName),[Text.Encoding]::ASCII.GetBytes("`r`n--$boundary--`r`n"))) {
            $stream.Write($part,0,$part.Length)
        }
        Invoke-RestMethod @options -Method Post -Uri "$base/api/transcribe" -ContentType "multipart/form-data; boundary=$boundary" -Body $stream.ToArray() -TimeoutSec 120
    } finally { $stream.Dispose() }
    return
}
$voices=(Invoke-RestMethod @options -Uri "$base/api/voices" -TimeoutSec 15).voices
if ($ListVoices) {
    $voices | Select-Object name,id,description,duration_seconds
    return
}
if ($status.state -ne 'ready') { throw "Studio is $($status.state). Wait until the current operation finishes." }
if (!($status.models | Where-Object { $_.id -eq $Model -and $_.available })) { throw "Install the $Model pack first." }
$chosen=@($voices | Where-Object { if ($VoiceId) { $_.id -eq $VoiceId } else { $_.name -eq $Voice } })
if ($chosen.Count -ne 1) { throw 'No unique saved voice found. Run -ListVoices and choose a -VoiceId.' }
$body=@{
    voice_id=$chosen[0].id; model_id=$Model.ToLowerInvariant(); text=$Text
    seed=$Seed; speed=$Speed; duration_seconds=0; split_long_text=$true
    enhance_output=$false; request_id=[guid]::NewGuid().ToString('N')
} | ConvertTo-Json -Compress
$result=Invoke-RestMethod @options -Uri "$base/api/generate" -Method Post -TimeoutSec 1800 -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body))
if ($result.cancelled -or $result.id -cnotmatch '^[a-f0-9]{32}$' -or $result.samples -le 0) { throw 'Studio did not complete this recording.' }
$tempFile="$destination.$([guid]::NewGuid().ToString('N')).partial"
try {
    $null=Invoke-WebRequest @options -Uri "$base/api/audio/outputs/$($result.id)" -OutFile $tempFile -TimeoutSec 120
    $reader=[IO.BinaryReader]::new([IO.File]::OpenRead($tempFile))
    try {
        if ($reader.BaseStream.Length -ne 44+2*$result.samples -or $reader.ReadUInt32() -ne 0x46464952) { throw 'Incomplete WAV download.' }
        $reader.BaseStream.Position=8
        if ($reader.ReadUInt32() -ne 0x45564157) { throw 'Invalid WAV header.' }
    } finally { $reader.Dispose() }
    [IO.File]::Move($tempFile,$destination)
} finally {
    if (Test-Path -LiteralPath $tempFile) { Remove-Item -LiteralPath $tempFile -Force }
}
[pscustomobject]@{File=$destination;Voice=$chosen[0].name;Model=$result.model_id;Seconds=$result.duration_seconds;RecordingId=$result.id}
