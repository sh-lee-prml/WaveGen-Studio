# Update and back up

## Automatic app updates

**Upgrading to 0.4** · Mandarin and mixed-language synthesis work with the existing Flash and V-Spec packs. To update immediately from 0.2 or 0.3, choose **Quit app** and run **Update-WaveGen-Studio.cmd**. If you already see **0.4 (beta)**, the app update is complete.

- **Automatic Reference Text** · With 0.4 closed, run **Install-Transcription.cmd** once to add [Cohere Transcribe 2 Nano](INSTALL.md#local-transcription) (520 MiB). App updates preserve installed models and leave this download optional. Manual text entry remains available.
- **Codex and Claude Code** · If you used the bundled installer, run **Install-Agent-Skill.cmd** again and open a new agent session. The app updater leaves user-installed skills untouched. [Skill guide](USER_GUIDE.md#agent-skill)

Starting with 0.3, the launcher opens Studio and checks GitHub in the background at most once every 24 hours. It downloads a newer compatible app ZIP, including published betas, and verifies the manifest and archive against the SHA-256 digests in the GitHub release. The next time you launch after quitting, Studio installs the cached update before opening. Your model selection, recordings, and voices stay in place. Releases that require a different runtime or model pack need a manual update.

For a single session without update checks or installation, run **WaveGen Studio.exe** directly. To disable automatic updates for this installation, create an empty file named `Disable-Auto-Update.txt` beside the EXE. Remove it to resume. Setting `WAVEGEN_STUDIO_AUTO_UPDATE=0` in the launcher's environment has the same effect. Manual updates remain available. The update check sends no recordings, voice profiles, or scripts to GitHub.

## Manual update

1. Choose **Quit app**. Closing only the browser tab is not enough.
2. Back up the installation's complete `data/` folder. It contains voices, recordings, originals, images, trash, and revisions. Browser draft/language preferences are separate browser storage.
3. Read the new release notes and use its update script. From the folder containing `scripts/`, run:

   ```powershell
   & .\scripts\update.ps1 -InstallDirectory 'C:\Apps\WaveGen Studio'
   ```

   Use your actual installation path. If omitted, a bundled updater infers its application root; a source-checkout updater defaults to `%LOCALAPPDATA%\WaveGen Studio`.
4. Wait for download, checksum validation, backup, and replacement to finish, then run **Launch-WaveGen-Studio.cmd**.

The updater requires the application to be closed, keeps `data/` and unmanaged files, and backs up replaced managed files under `backups/`. Keep a separate copy of `data/` as well. Do not merge your private data into a release archive or source contribution.

## Select the version and models

```powershell
& .\scripts\update.ps1 -InstallDirectory 'C:\Apps\WaveGen Studio' -ReleaseTag 'v0.4.0-beta.1' -Models flash,vspec,reuse
```

Without a tag the script selects the latest published release, including betas. Since 0.2, the updater keeps the models you already installed. To choose specific packs, pass `-Models`. If your 0.1 installation has only some packs, extract the new app ZIP to a separate folder. Run the new folder's update script with `-InstallDirectory` pointing to the existing installation and omit `-Models` to keep your selection. The install script can also add missing model packs to an existing destination. `-ManifestPath` and `-CacheDirectory` support a local manifest/cache. `-InstallVcRuntime` opts into running Microsoft's official runtime installer if needed.

An older unmanaged installation without `.studio-install.json` cannot be updated in place by this script. Install the public release into a new folder, keep the old installation and its data backup, and migrate a copy of `data/` only after both apps are closed and the release's data compatibility is confirmed. Do not use the installer to overwrite an older private development folder.

App/runtime assets come from GitHub Releases; Flash, V-Spec and RE-USE packs come from the original [LeeSangHoon/WaveGen Hugging Face repository](https://huggingface.co/LeeSangHoon/WaveGen). The release manifest pins the model repository revision and `config.json` hash. When model downloads are needed, that configuration is verified and used to resolve the actual packs. An app-only update reuses unchanged, verified model files instead of downloading them again; valid cached assets are also reused.

The release manifest pins the runtime and the three WaveGen repository packs. The separate transcription installer pins its own files. Keep matching DLLs and weight files together. A SHA-256 checksum identifies the expected file contents.

## If an update fails

Keep the error message and do not delete `data/` or the backup. Correct a download, disk-space, or prerequisite problem and retry the same release. For manual rollback, quit the app and restore a complete compatible application/runtime/model set with the corresponding backup; preserve a copy of the current `data/` first. A future data-format change may require its own migration notes, so downgrading is not universally guaranteed.

Report the release version, target version, and error through the [bug form](https://github.com/sh-lee-prml/WaveGen-Studio/issues/new?template=bug_report.yml), with private paths removed. See [Build and developer workflow](BUILDING.md) for preparing a tested source change.
