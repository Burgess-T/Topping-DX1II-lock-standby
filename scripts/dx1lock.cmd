@echo off
rem Screen lock -> DX1 II standby, unlock -> DX1 II wake (single automatic trigger)
rem Autostart: scheduled task "DX1 Lock Standby" (ONLOGON)
powershell.exe -NoProfile -NoLogo -WindowStyle Hidden -ExecutionPolicy Bypass -File "%~dp0dx1lock.ps1" %*