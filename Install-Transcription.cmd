@echo off
setlocal
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\install-transcription.ps1" -InstallDirectory "%~dp0." %*
set "result=%errorlevel%"
if "%~1"=="" pause
exit /b %result%
