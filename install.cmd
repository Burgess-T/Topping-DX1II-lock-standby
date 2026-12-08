@echo off
rem Run install.ps1 without tripping the default ExecutionPolicy (no admin needed).
setlocal
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0install.ps1"
if errorlevel 1 (
  echo.
  echo Install failed. See the message above.
  pause
  exit /b 1
)
endlocal