# Install on Windows

[한국어](INSTALL_KO.md) · [README](../README.md) · [Update an installation](UPDATING.md)

## Requirements

- Windows x64 and an NVIDIA GPU with a compatible driver. We tested 0.5 on an RTX 5090 (32 GB) and 0.1 on an RTX 5080 (16 GB). The minimum VRAM requirement is still unknown.
- A modern browser for the local interface and Windows PowerShell for the installer.
- The [Microsoft Visual C++ x64 Redistributable](https://aka.ms/vc14/vc_redist.x64.exe). Install it from Microsoft if it is missing; see [Microsoft's download guidance](https://learn.microsoft.com/en-us/cpp/windows/latest-supported-vc-redist).
- Several GB of free space for the application, CUDA/cuDNN runtime, and model packs, plus space for download caches, backups, and your recordings.

**Python, Node.js, Visual Studio, and the CUDA Toolkit are not needed to run the release.** The necessary application runtime components are downloaded as release packs. The NVIDIA driver and Microsoft runtime are separate prerequisites.

WaveGen checkpoints are **CC BY-NC 4.0 (non-commercial)**. Read the [license map](LICENSING.md) before using the models.

## First installation

1. **[Download the Windows app ZIP](https://github.com/sh-lee-prml/WaveGen-Studio/releases/download/v0.5.0-beta.1/WaveGen-Studio-0.5.0-beta.1-app-windows-x64.zip)**, or find the app ZIP on this project's [Releases page](https://github.com/sh-lee-prml/WaveGen-Studio/releases). Extract it to a writable folder such as `C:\Apps\WaveGen Studio`. GitHub's **Source code** archives are for developers and are not needed to run the app.
2. Install the Microsoft runtime prerequisite above if it is missing, and ensure your NVIDIA driver is installed.
3. Double-click **Install-WaveGen-Studio.cmd**. The installer gets the latest published release, including betas, and verifies the runtime and model downloads. A new installation includes Flash, V-Spec, RE-USE and local transcription.
4. Double-click **Launch-WaveGen-Studio.cmd**. A local browser page opens. Choose a starter voice, enter a short English or Mandarin sentence, and generate.

The full download is about **4.4 GB**, including **520 MiB** for automatic transcription. Allow **15 GB of free space** for download and extraction. Backups and recordings need additional space.

GitHub Releases hosts the app and runtime. For Flash, V-Spec and RE-USE, the installer checks the revision and SHA-256 digest of the [WaveGen model configuration](https://huggingface.co/LeeSangHoon/WaveGen) against the release manifest and uses that configuration to fetch the selected packs. Verified models are reused.

## Local transcription

The installer downloads the [Cohere Transcribe 2 Nano Q4 files](https://huggingface.co/onnx-community/cohere-transcribe-2.0-nano-ONNX/tree/772ddbc4c50b683b944afd58dc48e1bbc9040797) from a fixed revision and checks each file against its SHA-256 digest. Transcription runs on your CPU. No API key is required and Studio keeps your recordings on this PC.

To skip the download, run `.\Install-WaveGen-Studio.cmd -SkipTranscription` in PowerShell. To add it later, open **Models** and install local transcription. You can also choose **Quit app** and run **Install-Transcription.cmd**. You can always enter Reference Text by hand.

Choose a short installation path. The installer limits the resolved folder path to **128 characters** to leave room for Windows filenames; `C:\Apps\WaveGen Studio` is a suitable example.

If PowerShell blocks downloaded scripts, review the scripts and use your organization's approved script-running policy. Do not change a machine-wide policy just to use this application. A complete installation needs the app and its supporting folders, not only the EXE.

## Choose a folder or a smaller installation

For a small installation with Flash only, open PowerShell in the extracted folder and run the following command.

```powershell
.\Install-WaveGen-Studio.cmd -Models flash -SkipTranscription
```

In a standard installation, open **Models** when Studio is idle to add V-Spec, RE-USE or local transcription later. Flash stays installed. Cancel a download before the final application step. Files are checked before activation. If Studio finds unknown or modified files in a model folder, it stops and leaves them in place. Keep a copy of any custom files before repairing the pack.

To choose the installation folder from PowerShell, use the following command.

```powershell
& .\scripts\install.ps1 -InstallDirectory 'C:\Apps\WaveGen Studio' -Models flash -SkipTranscription
```

When calling `scripts/install.ps1` directly without a destination, its default is `%LOCALAPPDATA%\WaveGen Studio`; the CMD wrapper instead uses its own folder. `-Models` accepts `flash`, `vspec`, and `reuse`; the default is all three. Omitting V-Spec or RE-USE means those features do not have their required model assets. You can install the remaining packs later using the same destination. Each TTS model occupies about 1.4 GB when extracted; the release manifest lists exact download sizes.

To let the script download and run Microsoft's signed official runtime installer when required, opt in explicitly:

```powershell
& .\scripts\install.ps1 -InstallVcRuntime
```

Microsoft's own installer may request system permissions. Studio does not bundle copied Microsoft runtime DLLs or install a GPU driver.

## Pin a release

Use the exact tag shown on the release page to avoid selecting a newer release:

```powershell
& .\scripts\install.ps1 -ReleaseTag 'v0.5.0-beta.1'
```

`manifest.json` lists the assets and their SHA-256 hashes. The installer checks downloaded bytes against that manifest. A checksum is an integrity check, not a digital signature or independent guarantee of the publisher's identity; obtain scripts and the manifest from the official repository/release.

For offline installation, use `-ManifestPath` and `-CacheDirectory`. Prepopulate the cache with the exact release assets. For automatic transcription, put the five files listed in [transcription.ps1](../scripts/transcription.ps1) directly under `transcription/` inside that cache. To add them later, run `.\Install-Transcription.cmd -CacheDirectory C:\Cache\transcription` with the path to the folder containing those five files.

## If it does not start

| Symptom | Check |
| --- | --- |
| Missing `VCRUNTIME`/`MSVCP` DLL | Install Microsoft's current x64 Visual C++ Redistributable from the official link above |
| Missing ORT/CUDA/cuDNN DLL or provider error | Keep all runtime packs from the same release together; do not mix DLLs from other applications; check the NVIDIA driver |
| Model unavailable or missing file | Install the selected model pack into the same destination and retain its external weight files/constants |
| GPU memory error | Quit the app to release loaded models, close other GPU applications, and retry a shorter request with the needed model only; lower-VRAM hardware is not qualified |
| A download fails or hash does not match | Retry the installer using the same official release; do not bypass a failed hash check |

For a reproducible problem, use the [bug report form](https://github.com/sh-lee-prml/WaveGen-Studio/issues/new?template=bug_report.yml) with version, GPU/driver, selected model, and visible error. Do not attach your private `data/` folder.

For the original models, paper, training, and research implementation, please refer to [WaveGen](https://github.com/sh-lee-prml/WaveGen).
