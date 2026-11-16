@echo off
setlocal enabledelayedexpansion
title Universal Print v2.0 - System Permissions Setup

set "SCRIPT_DIR=%~dp0"
set "USER_ACCOUNT=%USERDOMAIN%\%USERNAME%"
set "PORT=9123"

if not "%~1"=="" set "PORT=%~1"

echo ==========================================================
echo  Universal Print v2.0 - Windows Connector Permissions
echo ==========================================================
echo Target Account:  %USER_ACCOUNT%
echo Target Port:     %PORT%
echo.
echo Launching elevated HTTPS and restricted-firewall configuration...
echo If Windows reports a Public network, add -AllowPublicProfile only when this is trusted Wi-Fi.

powershell -NoProfile -ExecutionPolicy Bypass -File "%SCRIPT_DIR%setup_permissions.ps1" -Port %PORT% -User "%USER_ACCOUNT%" %*

if %ERRORLEVEL% equ 0 (
    echo.
    echo Permissions configured successfully.
) else (
    echo.
    echo Configuration exited with error code: %ERRORLEVEL%
)

pause
