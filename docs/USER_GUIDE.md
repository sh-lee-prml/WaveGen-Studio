# Using WaveGen Studio

[Install](INSTALL.md) · [한국어](USER_GUIDE_KO.md) · [Back to README](../README.md)

## Generate and listen

In **Create**, choose a voice and use the preview button to listen to its reference. On a narrow screen, choose **Change** beside the selected voice to open the library. Enter English, Mandarin Chinese or a mix of both or choose **Try a sample** to fill the empty script. Select **Generate** or press Ctrl+Enter. Flash uses four steps and V-Spec uses 50. By default Studio keeps used models in GPU memory until you release them or quit.

Type Mandarin in Chinese characters, for example `今天的 meeting 改到下午三点。` Studio converts the characters to pinyin and applies tone sandhi, the changes in tone that occur in connected speech. Its built-in dictionary may choose a different reading from the Python implementation, especially for names and characters with several pronunciations. Listen to a short take before rendering a long script.

The player below the script shows your most recent take and shortcuts to the last five results. Download a 24 kHz mono WAV, open **Speech Edit**, or expand the recording details. A finished render does not start playback automatically.

Open **Recordings** to find earlier takes, or return to **Create** to continue your draft. The theme control in the header lets you choose white, black or your system theme. Your draft, theme choice, and interface language are saved in the browser. The app stores audio separately in `data/`.

Select **Generated** and **Saved reference** to compare the output with the voice used for that recording. The reference is the current saved version of that profile. Click or drag on the waveform to seek. With the waveform focused, use the arrow keys to scrub and Space to play or pause.

## Workspace and queue

- Star frequently used voices or filter by **Recent**. Select a voice and open **Tags** to add up to six comma-separated search terms. On a wide screen, drag a side panel divider or focus it and use the arrow keys. Double-click to reset its width. The browser remembers tags, favorites and layout.
- Select **Add to queue** for each take. The queue starts when Studio is free. Each of the 24 slots holds an independent copy of the script and settings including the seed, model and voice revision. You can change the draft while a job runs. A changed or missing voice requires a new job.
- Keep this tab open. **Pause after current** holds the next job. Resume, retry a failed job, or remove an entry without deleting an existing recording. **Clear finished** frees completed and cancelled slots. After a reload, Studio checks the current request against recording history. Check **Recordings** before retrying an interrupted job.
- For a long split script, turn on **Listen while generating** and use **Generate**. You hear completed sections before any speech enhancement. **Stop preview** leaves generation running. Queued jobs and character effects skip this preview.

### Review a take

Select a waveform marker or open **Audio checks** to jump to a long pause, low or high level, or possible clipping. Listen to the surrounding phrase before editing. The checks inspect signal levels and leave the recording intact. They cannot judge the words spoken or the identity of the speaker.

### Models and memory

Open **Models** in the header. On a standard installation you can install or remove V-Spec, RE-USE and local transcription while Studio is idle. Flash is required. Installing downloads verified files from Hugging Face. Removing a component keeps your voices and recordings. The GPU meter includes other applications on that device.

| GPU memory setting | Behavior |
| --- | --- |
| Performance (default) | Keep used models in memory for the next request. |
| Balanced | Release each unused GPU model after ten minutes of inactivity. |
| Low VRAM | Keep one GPU model at a time, including enhancement. Switching reloads the next model. |

**Release GPU models** frees loaded engines until the next request. The memory policy persists across restarts. Transcription runs separately on the CPU.

## Agent skill

After installing Studio, double-click **Install-Agent-Skill.cmd** and choose Codex, Claude Code, or both. This installs the skill for your Windows account. The saved local Studio path lets the skill start the app without opening a browser. Run the installer again after upgrading from 0.3 to enable Mandarin in your bundled skill, or if you move Studio. Open a new agent session. The normal app updater leaves your agent directories alone.

**Example requests**

- Codex · `$wavegen-studio List the voices available on this PC.`
- Claude Code · `/wavegen-studio Read script.txt with Iris in Flash and save intro.wav.`
- Either agent · “Read `大家好，欢迎来到 WaveGen Studio。` with my saved narrator voice and save it as `hello.wav`.”

Alternatively, install the skill from this repository with a GitHub CLI that supports `gh skill`. Run the command for your agent. With this method, start Studio first or tell the agent your installed Studio directory.

```powershell
gh skill install sh-lee-prml/WaveGen-Studio wavegen-studio --agent codex --scope user --pin v0.5.0-beta.1
gh skill install sh-lee-prml/WaveGen-Studio wavegen-studio --agent claude-code --scope user --pin v0.5.0-beta.1
```

Use English or Mandarin directly, or save a mixed-language script in a UTF-8 text file. Studio runs on the same Windows PC. New recordings appear in Studio as well as at the requested WAV path. The helper refuses to overwrite an existing output. To uninstall the skill, remove only the `wavegen-studio` folder under `~/.agents/skills/` for Codex or `~/.claude/skills/` for Claude Code. [Skill source](../skills/wavegen-studio/SKILL.md)

## Length, speed, and seed

The length preview estimates the audio duration. After at least two suitable takes with the same model, a separate render estimate uses the median processing time per frame. Loading and enhancement time are excluded. Expand it to see the proposed text sections. Long-text splitting is enabled by default; text is divided at sentence or word boundaries and joined into one output. The current request limit is 5,000 UTF-8 bytes. Speech may vary at section boundaries.

Under **More settings**, set a seed, choose a new random seed, or enable a new seed for every generation. History stores the value actually used. Reusing an earlier result restores its seed and settings without generating immediately, with an undo option for your overwritten draft.

Automatic duration uses the text and reference. Target duration accepts 0.2–600 seconds for the new output, including section gaps; it disables speed control. This controls synthesis duration rather than stretching finished audio. Very short targets may be rejected; excessive targets can create unusual pauses. Start near the estimated duration.

## Reference audio

**Auto-optimize** analyzes the selected audio locally. For clips longer than ten seconds it looks for a continuous 3–10 second passage bounded by pauses. If it cannot find a reliable break, select the phrase yourself. It trims the edges and can adjust the peak of a very quiet or loud clip. Listen to both versions, then keep or undo the changes. When the selected words change, update the transcript before saving. For an existing profile, open **Settings → Edit / optimize reference**.

Choose **Add your voice** to register a new voice, or open an existing voice's settings. Use one speaker, a complete English or Mandarin sentence, and a clean 3–10 second reference. Use your own recording or one you have permission to use. Reference Text must match what is spoken, including the selected words after any cut.

1. Choose **Microphone** or select or drop WAV/MP3 audio. The import limit is 50 MB and 120 seconds. The browser converts it to 24 kHz mono PCM WAV.
2. Open the reference editor. Drag the waveform or enter start/end times to keep a region. The saved reference must be **under 30 seconds**.
3. Preview the selected source and prepared version. Edge-silence trimming preserves pauses inside the retained speech. Optional peak adjustment aims for −3 dBFS with at most +12 dB gain; it can raise noise and affect later generated loudness.
4. With [local transcription](INSTALL.md#local-transcription) installed, Studio fills **Reference Text** from the selected clip. Listen and fix any missed or extra words, including repetitions, names and Chinese homophones. Confirm the text matches the selection when prompted.
5. Choose English or Mandarin and select **Test with Flash** to hear a short sample without adding a recording to history. Add a name and optional image, then save. Merely opening an existing profile does not alter its audio.

**Record on this PC** · Choose the input device and an English or Mandarin reading prompt. Select **Start recording** to request microphone access. Watch the level meter and adjust your distance if the audio is very quiet or clips. Select **Stop** and review the take. Recording stops automatically just before 30 seconds or if you hide the tab. **Use recording** sends the clip to the same local editor as a file upload. **Discard** lets you try again.

**Suggested clips** · For a longer selection, compare up to three phrases by their level, pauses and length. Studio skips candidates with full-scale peaks. Listen to each choice, select **Use clip**, and review the matching transcript again. If there are no suitable suggestions, select a region manually.

**How transcription works** · Cohere Transcribe 2 Nano runs in verbatim mode on the CPU. It processes the selected audio in memory on this PC. When you change the selection, check the new transcript. If you have already edited the text, Studio keeps your edits and can show a suggestion. Choose **Use this transcript** to accept it, or keep typing. Use **Transcribe** to run another pass. If recognition fails or the model is missing, enter the words manually.

Undo/redo and reset are available while editing. The source preserved for later edits is the decoded 24 kHz mono WAV, not the original MP3 bytes. A failed file replacement can be discarded while keeping the current recording. Unresolved enhancement previews must be applied or dismissed before saving. Unsaved edits prompt before closing the dialog or leaving the page.

Images are optional PNG/JPEG/WebP files up to 10 MB; the browser creates a centered 512×512 PNG. An image does not change the generated voice. Profile deletion moves it to trash and keeps its recordings available for restoration; it does not delete previously generated audio.

## Enhancement

Both enhancement features use the local NVIDIA RE-USE model and are off by default.

- **Prompt Enhancement:** process a prepared reference, listen before/after, and explicitly apply the result before saving the profile. It processes audio, not the written Reference Text.
- **Speech Enhancement:** process a finished generation or an older result. The original and enhanced recording are retained separately and can be compared. If enhancement fails after generation, the completed TTS original remains in history.

Enhancement can change timbre, breath, and other details. It is not guaranteed to improve a clean recording. Changing the reference range or processing invalidates an old enhancement preview; run it again for the new selection if needed.

## Speech Edit

Open a result's **Speech Edit** button. Select a region with the waveform, keyboard, or time fields. Listen to the selection, then keep it, remove it, or regenerate it using an English, Mandarin or mixed-language sentence and your chosen voice and model. Maintaining the selected duration keeps later audio at its original position; automatic replacement duration may move it.

Save to create a new recording. The original remains intact. Undo/redo is available in the open edit session. A short boundary fade is applied, but regenerated speech may not match surrounding prosody perfectly. The displayed full text remains the original transcript after an edit; it is marked accordingly and may no longer describe the whole recording.

## History, cancellation, and recovery

Search history by text or voice name and load earlier pages. Original and enhanced versions are grouped. Switching filters does not deliberately restart the active player. Loading text/settings does not start synthesis; if the original voice is unavailable, select an available voice before generating.

**Stop** asks an active operation to cancel at its supported processing boundary. Model preparation may need to finish first. Once saving begins, the completed result may be returned instead. Cancelled partial TTS output is not saved. For a temporary disconnection or page refresh, the application checks the request again; use the visible retry/status action if automatic recovery stops. Browser-storage restrictions can limit recovery across a reload.

## Storage and backup

Profiles, source/prepared audio, images, generated WAVs, metadata, trash, and profile revisions are stored in the installation's `data/` folder. The application does not upload these to a speech service. Installation and updates download release assets. You can [disable automatic checks](UPDATING.md#automatic-app-updates).

Choose **Quit app**, then copy the whole `data/` folder for backup. Keep the complete application folder when moving an installation. Trash and past revisions are not automatically purged, so disk use grows over time. See [Updating and backup](UPDATING.md).
