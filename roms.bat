@echo off
setlocal enabledelayedexpansion
set "ROMS_RAW_ARGS=!CMDCMDLINE!"
REM pwsh (PowerShell 7+) is required - no 5.1 fallback. This check only turns a confusing
REM failure into one clear message when pwsh is missing.
where /q pwsh.exe
if errorlevel 1 (
    echo [FATAL] PowerShell 7+ ^(pwsh^) is required but was not found on PATH.
    echo         Install it from https://aka.ms/powershell, then re-run this command.
    exit /b 1
)
pwsh -ExecutionPolicy Bypass -File "%~dp0roms.ps1" %*
endlocal
