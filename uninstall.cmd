@echo off
rem Run uninstall.ps1 without tripping the default ExecutionPolicy (no admin needed).
setlocal
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0uninstall.ps1"
if errorlevel 1 (
  echo.
  echo Uninstall failed. See the message above.
  pause
  exit /b 1
)
endlocal