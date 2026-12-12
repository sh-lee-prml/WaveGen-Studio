# Cohere Transcribe 2 Nano, Apache-2.0. Pin the graphs, external tensors and
# tokenizer together. Only these public files are requested from Hugging Face.
function Get-TranscriptionFiles {
    $url = 'https://huggingface.co/onnx-community/cohere-transcribe-2.0-nano-ONNX/resolve/772ddbc4c50b683b944afd58dc48e1bbc9040797/'
    $hashes = [ordered]@{
        'tokenizer.json' = 'e1d0e811976d86979b8d4320d26b52c626b45588b1d9bb39846613bdb054fee5'
        'onnx/encoder_model_q4.onnx' = '785079b9d128be0c60875457f9d532d54a3877f9872a508618951c5806341030'
        'onnx/decoder_model_merged_q4.onnx' = '4cfefda868de8c21a6dc61f1b02866fa9a6a2a6adc665f3fa2ed7d7d4aae2a87'
        'onnx/encoder_model_q4.onnx_data' = '455bd3e0856f847048a851f46bdbd1ae1b4e270ba2b1f0e9268bfc94a5e4cfaa'
        'onnx/decoder_model_merged_q4.onnx_data' = 'f16753ba8f7be5743b85430768d2f956aee6cf88bd16ca858e2234488a385a67'
    }
    foreach ($entry in $hashes.GetEnumerator()) {
        [pscustomobject]@{Name=$entry.Key.Split('/')[-1]; Uri=$url+$entry.Key; SHA256=$entry.Value}
    }
}

function Install-TranscriptionFiles([string]$InstallDirectory, [string]$CacheDirectory) {
    $root = (Resolve-Path -LiteralPath $InstallDirectory).Path
    Assert-AppClosed $root
    $destination = Get-SafeChild $root 'model/transcription' -ProtectUserData
    $stage = Get-SafeChild $root 'downloads/asr-pending'
    $backup = Get-SafeChild $root ('backups/asr-' + [Guid]::NewGuid().ToString('N'))
    if ($CacheDirectory) {
        if (!(Test-Path -LiteralPath $CacheDirectory -PathType Container)) { throw 'Missing offline transcription cache.' }
        $cache = (Resolve-Path -LiteralPath $CacheDirectory).Path
    }
    Write-Host 'Preparing local English and Mandarin transcription with Cohere Transcribe 2 Nano (520 MiB, Apache 2.0).'
    $changes = foreach ($file in Get-TranscriptionFiles) {
        $target = Get-SafeChild $destination $file.Name
        $exists = Test-Path -LiteralPath $target
        if ($exists) {
            if (!(Test-Path -LiteralPath $target -PathType Leaf)) { throw "Expected a file at $target" }
            if ((Get-FileDigest $target) -ceq $file.SHA256) { continue }
        }
        $source = Get-SafeChild $stage $file.Name
        if ($CacheDirectory) {
            $local = Get-SafeChild $cache $file.Name
            if (!(Test-Path -LiteralPath $local -PathType Leaf) -or (Get-FileDigest $local) -cne $file.SHA256) {
                throw "Offline transcription file is missing or corrupt: $($file.Name)"
            }
            if ($source -eq $local) { throw 'Choose a separate offline transcription cache.' }
            New-Item -ItemType Directory -Force -Path $stage | Out-Null
            Copy-Item -LiteralPath $local -Destination $source -Force
        } else {
            [void](Get-SafeChild $stage ($file.Name+'.partial'))
            Get-VerifiedDownload -Uri $file.Uri -Destination $source -Sha256 $file.SHA256
        }
        if ((Get-FileDigest $source) -cne $file.SHA256) { throw "Transcription checksum failed for $($file.Name)" }
        [pscustomobject]@{Target=$target; Source=$source; Old=(Get-SafeChild $backup $file.Name); Exists=$exists}
    }

    # No write to the live pack until all five files have passed verification.
    # Move staged files on the same volume to avoid keeping a second model.
    Assert-AppClosed $root
    New-Item -ItemType Directory -Force -Path $destination | Out-Null
    $applied = [Collections.Stack]::new()
    try {
        foreach ($item in $changes) {
            if ($item.Exists) {
                New-Item -ItemType Directory -Force -Path $backup | Out-Null
                [IO.File]::Replace($item.Source, $item.Target, $item.Old)
            } else {
                [IO.File]::Move($item.Source, $item.Target)
            }
            $applied.Push($item)
        }
    } catch {
        while ($applied.Count) {
            $item = $applied.Pop()
            [IO.File]::Move($item.Target, $item.Source)
            if ($item.Exists) { [IO.File]::Move($item.Old, $item.Target) }
        }
        throw
    }
    Write-Host 'Local transcription is ready. Open Studio to add a reference recording.'
}
