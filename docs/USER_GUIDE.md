# Using WaveGen Studio

[Install](INSTALL.md) · [한국어](USER_GUIDE_KO.md) · [Back to README](../README.md)

## Generate and listen

In **Create**, choose a voice and use the preview button to listen to its reference. On a narrow screen, choose **Change** beside the selected voice to open the library. Enter English text or choose **Try a sample** to fill the empty script. Select **Generate** or press Ctrl+Enter. Flash uses four steps and V-Spec uses 50. A model stays loaded after its first use until you quit the application.

The latest output is beside the composer on wide screens and immediately below Generate on narrower screens. Use **View audio** to jump to it when needed. Generation does not automatically play audio or move your focus. Download the WAV, open **Speech Edit**, or expand the result details. Generated files use 24 kHz mono audio.

Open **Recordings** to find earlier takes, or return to **Create** to continue your draft. The theme control in the header lets you switch between white and black. Your draft, theme choice, and interface language are saved in the browser. The app stores audio separately in `data/`.

Select **Generated** and **Saved reference** to compare the output with the voice used for that recording. The reference is the current saved version of that profile. Click or drag on the waveform to seek. With the waveform focused, use the arrow keys to scrub and Space to play or pause.

## Agent skill

After installing Studio, double-click **Install-Agent-Skill.cmd** and choose Codex, Claude Code, or both. This installs the skill for your Windows account. The saved local Studio path lets the skill start the app without opening a browser. Run the installer again to refresh the skill or point it to a moved installation. The normal app updater leaves your agent directories alone.

**Example requests**

- Codex · `$wavegen-studio List the voices available on this PC.`
- Claude Code · `/wavegen-studio Read script.txt with Iris in Flash and save intro.wav.`
- Either agent · “Use WaveGen Studio to narrate this English paragraph in my saved narrator voice.”

Alternatively, install the skill from this repository with a GitHub CLI that supports `gh skill`. Run the command for your agent. With this method, start Studio first or tell the agent your installed Studio directory.

```powershell
gh skill install sh-lee-prml/WaveGen-Studio wavegen-studio --agent codex --scope user --pin v0.3.0-beta.1
gh skill install sh-lee-prml/WaveGen-Studio wavegen-studio --agent claude-code --scope user --pin v0.3.0-beta.1
```

The skill uses English text and WaveGen Studio on the same Windows PC. New recordings appear in Studio as well as at the requested WAV path. The helper refuses to overwrite an existing output. To uninstall the skill, remove only the `wavegen-studio` folder under `~/.agents/skills/` for Codex or `~/.claude/skills/` for Claude Code. [Skill source](../skills/wavegen-studio/SKILL.md)

## Length, speed, and seed

The length preview estimates the output audio, not processing time. Expand it to see the proposed text sections. Long-text splitting is enabled by default; text is divided at sentence or word boundaries and joined into one output. The current request limit is 5,000 UTF-8 bytes. Speech may vary at section boundaries.

Under **More settings**, set a seed, choose a new random seed, or enable a new seed for every generation. History stores the value actually used. Reusing an earlier result restores its seed and settings without generating immediately, with an undo option for your overwritten draft.

Automatic duration uses the text and reference. Target duration accepts 0.2–600 seconds for the new output, including section gaps; it disables speed control. This controls synthesis duration rather than stretching finished audio. Very short targets may be rejected; excessive targets can create unusual pauses. Start near the estimated duration.

## Reference audio

**Auto-optimize** analyzes the selected audio locally. For clips longer than ten seconds it looks for a continuous 3–10 second passage bounded by pauses. If it cannot find a reliable break, select the phrase yourself. It trims the edges and can adjust the peak of a very quiet or loud clip. Listen to both versions, then keep or undo the changes. When the selected words change, update the transcript before saving. For an existing profile, open **Settings → Edit / optimize reference**.

Choose **Add your voice** to register a new voice, or open an existing voice's settings. Use one speaker, a complete English sentence, and a clean 3–10 second reference. Use your own recording or one you have permission to use. Reference Text must match what is spoken, including the selected words after any cut.

1. Select or drop WAV/MP3 audio. The import limit is 50 MB and 120 seconds. The browser converts it to 24 kHz mono PCM WAV.
2. Open the reference editor. Drag the waveform or enter start/end times to keep a region. The saved reference must be **under 30 seconds**.
3. Preview the selected source and prepared version. Edge-silence trimming preserves pauses inside the retained speech. Optional peak adjustment aims for −3 dBFS with at most +12 dB gain; it can raise noise and affect later generated loudness.
4. Correct Reference Text to match the retained audio and confirm that it matches when requested. The application does not recognize or verify the words for you.
5. Add a name and optional image, then save. Merely opening an existing profile does not alter its audio.

Undo/redo and reset are available while editing. The source preserved for later edits is the decoded 24 kHz mono WAV, not the original MP3 bytes. A failed file replacement can be discarded while keeping the current recording. Unresolved enhancement previews must be applied or dismissed before saving. Unsaved edits prompt before closing the dialog or leaving the page.

Images are optional PNG/JPEG/WebP files up to 10 MB; the browser creates a centered 512×512 PNG. An image does not change the generated voice. Profile deletion moves it to trash and keeps its recordings available for restoration; it does not delete previously generated audio.

## Enhancement

Both enhancement features use the local NVIDIA RE-USE model and are off by default.

- **Prompt Enhancement:** process a prepared reference, listen before/after, and explicitly apply the result before saving the profile. It processes audio, not the written Reference Text.
- **Speech Enhancement:** process a finished generation or an older result. The original and enhanced recording are retained separately and can be compared. If enhancement fails after generation, the completed TTS original remains in history.

Enhancement can change timbre, breath, and other details. It is not guaranteed to improve a clean recording. Changing the reference range or processing invalidates an old enhancement preview; run it again for the new selection if needed.

## Speech Edit

Open a result's **Speech Edit** button. Select a region with the waveform, keyboard, or time fields. Listen to the selection, then keep it, remove it, or regenerate it using an English replacement sentence and a selected voice/model. Maintaining the selected duration keeps later audio at its original position; automatic replacement duration may move it.

Save to create a new recording. The original remains intact. Undo/redo is available in the open edit session. A short boundary fade is applied, but regenerated speech may not match surrounding prosody perfectly. The displayed full text remains the original transcript after an edit; it is marked accordingly and may no longer describe the whole recording.

## History, cancellation, and recovery

Search history by text or voice name and load earlier pages. Original and enhanced versions are grouped. Switching filters does not deliberately restart the active player. Loading text/settings does not start synthesis; if the original voice is unavailable, select an available voice before generating.

**Stop** asks an active operation to cancel at its supported processing boundary. Model preparation may need to finish first. Once saving begins, the completed result may be returned instead. Cancelled partial TTS output is not saved. For a temporary disconnection or page refresh, the application checks the request again; use the visible retry/status action if automatic recovery stops. Browser-storage restrictions can limit recovery across a reload.

## Storage and backup

Profiles, source/prepared audio, images, generated WAVs, metadata, trash, and profile revisions are stored in the installation's `data/` folder. The application does not upload these to a speech service. Initial installation and explicit updates download release assets.

Choose **Quit app**, then copy the whole `data/` folder for backup. Keep the complete application folder when moving an installation. Trash and past revisions are not automatically purged, so disk use grows over time. See [Updating and backup](UPDATING.md).
