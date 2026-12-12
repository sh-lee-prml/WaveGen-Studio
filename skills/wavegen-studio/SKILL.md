---
name: wavegen-studio
description: Generate local English speech, narration, or voiceovers as WAV files with WaveGen Studio on Windows. Use for WaveGen TTS, audio from a script, or speech with a saved voice clone. Also handles Korean requests for 영어 음성 생성, 나레이션, or 저장한 목소리로 읽기.
---

# WaveGen Studio

Run `scripts/speak.ps1` relative to this skill's directory in Windows PowerShell or PowerShell 7. Use the caller's working directory for outputs. The helper speaks to the local Studio installation and saves the recording in its library as well.

1. Use the requested saved voice. If unspecified, use Iris with Flash. For an unfamiliar name or a request to list voices, run the helper with `-ListVoices`. Use `-VoiceId` if names collide. To register a new speaker, use **Add your voice** in Studio with an authorized recording and its exact transcript, then use the saved profile.
2. Preserve the requested English words. For long or quoted scripts use a UTF-8 text file with `-TextFile`. Pass text as data, never as executable code. Studio accepts up to 5,000 UTF-8 bytes per request and splits long passages internally. If only non-English dialogue is provided, clarify whether an English adaptation is wanted.
3. Choose a free output filename in the requested folder. Return the completed WAV path and the voice and model used. Use V-Spec for a high-quality render when requested. On an uncertain timeout, check the Studio recordings before retrying.

For example, with `$skillDir` set to the folder containing this file, run

```powershell
& (Join-Path $skillDir 'scripts/speak.ps1') -ListVoices
& (Join-Path $skillDir 'scripts/speak.ps1') -Text 'The train leaves at noon.' -Voice Iris -OutputFile .\train.wav
& (Join-Path $skillDir 'scripts/speak.ps1') -TextFile .\script.txt -Voice Cairn -Model vspec -Speed 1.05 -Seed 23 -OutputFile .\narration.wav
```

The bundled installer records the local Studio directory so the helper can start the app without opening a browser. For a standalone skill installation, use an already running Studio on port 8765, pass the port shown in Studio's local URL with `-Port`, or supply the installed folder with `-StudioDirectory`. The host needs a local Windows x64 Studio installation with a compatible NVIDIA GPU. The WaveGen weights are licensed CC BY-NC 4.0.
