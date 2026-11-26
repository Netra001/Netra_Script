@echo off
setlocal
title RMP Package Tool - Verification and Upload

:: 1. Check for Administrator privileges
net session >nul 2>&1
if %ERRORLEVEL% equ 0 goto :RunScript

:: 2. Not running as Administrator: Relaunch elevated and terminate this process immediately
echo Requesting Administrator privileges...
powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "Start-Process -FilePath '%comspec%' -ArgumentList '/c \"\"%~f0\" %*\"' -WorkingDirectory '%~dp0' -Verb RunAs"
exit

:RunScript
:: Set working directory to batch file location
cd /d "%~dp0"

:: Save and clean batch directory (strip trailing backslash for safe PowerShell parameter passing)
set "BAT_DIR=%~dp0"
if "%BAT_DIR:~-1%"=="\" set "BAT_DIR=%BAT_DIR:~0,-1%"
set "BAT_LAUNCHER_DIR=%BAT_DIR%"

:: Locate PowerShell script (same directory or PS subfolder)
set "PS_SCRIPT=%~dp0RMP_Package_Verification5.0.ps1"
if not exist "%PS_SCRIPT%" (
    if exist "%~dp0PS\RMP_Package_Verification5.0.ps1" set "PS_SCRIPT=%~dp0PS\RMP_Package_Verification5.0.ps1"
)

if not exist "%PS_SCRIPT%" (
    echo ======================================================================
    echo  [ERROR] Could not find RMP_Package_Verification5.0.ps1!
    echo ======================================================================
    echo Looked at:
    echo   - %~dp0RMP_Package_Verification5.0.ps1
    echo   - %~dp0PS\RMP_Package_Verification5.0.ps1
    echo.
    pause
    exit /b 1
)

for %%I in ("%PS_SCRIPT%") do cd /d "%%~dpI"

powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%PS_SCRIPT%" -BatDir "%BAT_DIR%" %*

echo.
echo ======================================================================
echo  Process completed. Press any key to exit...
echo ======================================================================
pause >nul
