# WaveGen Studio · 0.4 (beta)

[한국어 안내](README_KO.md) · [Install](docs/INSTALL.md) · [User guide](docs/USER_GUIDE.md) · [Build](docs/BUILDING.md) · [Contribute a voice](docs/VOICE_CONTRIBUTIONS.md)

**A free, local voice studio — no subscription, no paid API.**

**Free for non-commercial use.** WaveGen model weights are licensed CC BY-NC 4.0; original Studio code is separately MIT-licensed.

Create and edit English and Mandarin Chinese speech on Windows with [WaveGen](https://github.com/sh-lee-prml/WaveGen). Enter either language or mix both in the same script. The native C++ app runs locally with a browser interface. **No Python installation is required.**

**For the original models, paper, training, and research implementation, please refer to [WaveGen](https://github.com/sh-lee-prml/WaveGen).**

**New in 0.4** · Type Chinese characters directly. When you add your own voice, [Cohere Transcribe 2 Nano](https://huggingface.co/CohereLabs/cohere-transcribe-2.0-nano) fills in the words spoken in the selected clip on your PC. Review the text before saving. [Codex and Claude Code](#use-studio-from-codex-or-claude-code) also support bilingual scripts.

![WaveGen Studio in its white theme with a voice selected and a generated recording ready to play](docs/images/studio-white.png)

[View the black theme](docs/images/studio-black.png)

## Get started

**[Download Windows beta](https://github.com/sh-lee-prml/WaveGen-Studio/releases/download/v0.4.0-beta.1/WaveGen-Studio-0.4.0-beta.1-app-windows-x64.zip)** · [Installation guide](docs/INSTALL.md)

**Upgrading from 0.3?** Update the app, then choose **Quit app** and run **Install-Transcription.cmd** once to enable local transcription. If you installed the bundled skill, rerun **Install-Agent-Skill.cmd** to refresh it. [Update instructions](docs/UPDATING.md)

1. Extract the app ZIP into a writable folder, then run **Install-WaveGen-Studio.cmd** to download the verified runtime and model packs. See the [installation guide](docs/INSTALL.md) for the NVIDIA driver and Microsoft runtime prerequisites.
2. Run **Launch-WaveGen-Studio.cmd**. Keep the complete application folder together.
3. Choose a voice and try `你好，欢迎使用 WaveGen Studio。` or your own script. Select **Generate**, then listen beside the editor. Earlier takes are in **Recordings**.
4. To add a voice, select **Add your voice** and import a recording you have permission to use. Try **Auto-optimize**, play the selected clip, and correct its transcript before saving.

The app and runtime come from GitHub Releases. Native Flash, V-Spec, and RE-USE model packs come from the original [LeeSangHoon/WaveGen Hugging Face repository](https://huggingface.co/LeeSangHoon/WaveGen), pinned to an immutable revision and verified by checksum. Already verified models are reused on updates.

The first request may need to load a model. Loaded models remain in memory for later requests. Closing the browser tab leaves the application running; **Quit app** releases its memory.

## Use Studio from Codex or Claude Code

After installing Studio, run **Install-Agent-Skill.cmd** and choose **Codex**, **Claude Code**, or **Both**. Open a new local session in any project on the same Windows PC. The skill can start Studio in the background and save a WAV to the project you are working in.

> Use WaveGen Studio to narrate script.txt with Iris in V-Spec and save it as intro.wav.

For a draft of an authorized voice prompt, ask the skill to transcribe a local mono 24 kHz PCM16 WAV. The `-TranscribeFile` command returns text without creating a profile.

The agent can select the skill from your request. To invoke it explicitly, use `$wavegen-studio` in Codex or `/wavegen-studio` in Claude Code. You can use the five starter voices and your saved profiles. [Standalone GitHub installation and usage](docs/USER_GUIDE.md#agent-skill)

## What you can do

| Area | Features |
| --- | --- |
| Generate | WaveGen-Flash (4 steps) or V-Spec (50 steps), automatic long-text splitting, fixed or random seed, speed, and target duration |
| Save voices | Named reference profiles, optional images, original audio preservation, edit history, trash and restore |
| Prepare a reference | WAV/MP3 import, automatic phrase selection and level adjustment, editable local transcription, waveform previews and undo |
| Enhance audio | Optional NVIDIA RE-USE **Prompt Enhancement** for references and **Speech Enhancement** for generated audio; compare before/after |
| Edit speech | Select a waveform region to keep, remove, or regenerate; save a new result while retaining the original |
| Keep working | Searchable recording history, text/settings reuse, draft persistence, cancellation, and recovery after interrupted connections |
| Choose the interface | English by default; 한국어, 简体中文, and 日本語 also available |

The five starter voices use CMU ARCTIC recordings. Listen to Iris and Cairn and see their [reference selection and evaluation results](docs/VOICE_EVALUATION.md).

## Add a voice that works well

Choose a clear **3–10 second** English or Mandarin sentence from one speaker. Studio accepts recordings up to 120 seconds long. The saved reference must be **under 30 seconds**.

**Reference Text** should match the selected audio word for word. Check names, repeated words and Chinese homophones. You can enter the text manually even without the transcription model. [Reference workflow](docs/USER_GUIDE.md#reference-audio)

## Current limits

- **Speech languages** include English and Mandarin Chinese. The interface language is independent. The built-in pinyin dictionary handles tone changes, but pronunciation can differ from the Python implementation for names and characters with several readings.
- **Windows NVIDIA CUDA runtime.** No supported CPU-only, AMD, Intel GPU, macOS, or Linux application build is provided in this beta.
- Studio has been tested on an RTX 5080 (16 GB) and an RTX 5090 (32 GB). Memory use depends on the models loaded, text length, and enhancement.
- The native ONNX path is numerically validated but is not bit-identical to upstream PyTorch. It uses BF16 TTS inference with selected FP32 operations. A fixed seed is useful within the same setup, not a promise of identical audio across versions or devices.
- Long text is generated in sections. Pronunciation, pacing, voice similarity, and edit seams can vary. Target duration can affect pauses and articulation.
- Enhancement is optional and may change breath, timbre, or other details. Compare with the original.
- This is a local desktop application, not an authenticated multi-user internet service. Initial downloads need internet access; normal synthesis uses local assets.

## Help improve it

Bug reports, small improvements, translations, and **voice contributions** are welcome. For a proposed voice, send an audio sample, its matching Reference Text, source and license details, and a clear account of the speaker's permission. Use the [voice submission form](https://github.com/sh-lee-prml/WaveGen-Studio/issues/new?template=voice_submission.yml). Accepted samples may be added to the library **after review**; submission does not automatically publish them in a release. Please do not submit recordings you cannot share publicly. [Submission guide →](docs/VOICE_CONTRIBUTIONS.md)

For code and bug reports, see [CONTRIBUTING.md](CONTRIBUTING.md). For an existing installation, see [Updating and backup](docs/UPDATING.md).

## Credits and licenses

Thank you to **Sang-Hoon Lee and Ha-Yeong Choi** and the [WaveGen project](https://github.com/sh-lee-prml/WaveGen), [NVIDIA RE-USE](https://huggingface.co/nvidia/NVIDIA-NemotronLabs-RE-USE), the Mamba authors, ONNX Runtime, CMU ARCTIC, and the open-source projects supporting this application.

Original Studio code is [MIT-licensed](LICENSE). WaveGen checkpoints remain **CC BY-NC 4.0**. RE-USE materials, third-party libraries, runtime redistributables, and reference recordings retain their own terms. [License map and notices](docs/LICENSING.md) explain the scope; the repository's MIT license is not a license for commercial use of the WaveGen models.
