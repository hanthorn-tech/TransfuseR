@echo off
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0TransfuseR.ps1" -Action stop
timeout /t 5 >nul
