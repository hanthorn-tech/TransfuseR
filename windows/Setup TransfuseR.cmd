@echo off
rem Installs TransfuseR for this Windows user (no administrator rights needed) and loads the data file.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0TransfuseR.ps1" -Action setup
echo.
pause
