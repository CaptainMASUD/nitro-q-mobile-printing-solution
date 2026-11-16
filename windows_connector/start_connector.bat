@echo off
setlocal
title Universal Print v2.0 - Windows Print Connector

echo ==========================================================
echo  Universal Print v2.0 - Secure Windows Print Connector
echo ==========================================================
echo Starting companion service in Windows PowerShell...

powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0start_connector.ps1" %*

if %ERRORLEVEL% neq 0 (
    echo.
    echo Connector stopped with exit code: %ERRORLEVEL%
    pause
)
