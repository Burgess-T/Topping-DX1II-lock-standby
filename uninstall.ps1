# uninstall.ps1 - stop the watcher and remove its autostart entry.
# Usage: powershell -NoProfile -ExecutionPolicy Bypass -File .\uninstall.ps1
$ErrorActionPreference = 'Continue'
Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" |
  Where-Object { $_.CommandLine -like '*dx1lock.ps1*' } |
  ForEach-Object { Write-Host ('stopping pid ' + $_.ProcessId); Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
Start-Sleep -Milliseconds 800
Remove-ItemProperty -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run' -Name 'DX1 Lock Standby' -ErrorAction SilentlyContinue
Write-Host 'autostart entry removed (if it existed).'
Write-Host 'The device keeps its current power state; use scripts\dx1ctl.cmd wake to force it back on.'