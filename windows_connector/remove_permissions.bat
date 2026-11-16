@echo off
setlocal
title Universal Print - Remove Windows Permissions
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0remove_permissions.ps1" %*
pause
