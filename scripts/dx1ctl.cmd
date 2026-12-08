@echo off
rem Usage: dx1ctl.cmd standby | wake | auto-on | auto-off | listen
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0dx1ctl.ps1" -Action %*
if "%1"=="" pause
