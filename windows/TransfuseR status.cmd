@echo off
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0TransfuseR.ps1" -Action status
echo.
pause
