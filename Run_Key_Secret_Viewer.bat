@echo off
setlocal
title Key and Secret File Viewer - Developed by Netra Chettri

cd /d "%~dp0"

echo ======================================================================
echo  Launching Key and Secret File Viewer GUI...
echo  Developed by Netra Chettri
echo ======================================================================
echo.

powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Key_Secret_Viewer.ps1"

if %ERRORLEVEL% neq 0 (
    echo.
    echo [ERROR] Application exited with code %ERRORLEVEL%.
    pause
)
