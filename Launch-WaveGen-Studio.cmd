@echo off
if not exist "%~dp0.studio-install.json" (
  echo Run Install-WaveGen-Studio.cmd first to download the runtime and models.
  pause
  exit /b 1
)
(
  powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\launch.ps1"
  if errorlevel 1 pause
)
