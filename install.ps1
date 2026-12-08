# install.ps1 - enable "screen lock -> DX1 II standby, unlock -> wake".
# This script does ONLY two things:
#   1) register a per-user autostart entry (HKCU Run key) so the watcher starts at logon,
#   2) start that watcher now, without a window.
# It does NOT send any command to the device, does NOT change any device setting,
# does NOT touch audio/driver/power settings, and needs no administrator rights.
#
# Usage (ExecutionPolicy Restricted is the Windows default, so use one of these):
#   install.cmd                                  <- recommended, bypasses policy for this call only
#   powershell -NoProfile -ExecutionPolicy Bypass -File .\install.ps1
$ErrorActionPreference = 'Stop'
$vbs = Join-Path $PSScriptRoot 'scripts\dx1lock.vbs'
if (-not (Test-Path $vbs)) { throw "missing: $vbs" }

# stop a previously started watcher so we do not run two copies
Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" |
  Where-Object { $_.CommandLine -like '*dx1lock.ps1*' } |
  ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
Start-Sleep -Milliseconds 800

$runKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
$cmd = 'wscript.exe "' + $vbs + '"'
New-ItemProperty -Path $runKey -Name 'DX1 Lock Standby' -Value $cmd -PropertyType String -Force | Out-Null
Write-Host "[1/2] autostart registered: $cmd"

(New-Object -ComObject WScript.Shell).Run($cmd, 0, $false) | Out-Null
Start-Sleep -Seconds 2
$p = @(Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" | Where-Object { $_.CommandLine -like '*dx1lock.ps1*' })
if ($p.Count -gt 0) { Write-Host ('[2/2] watcher running, pid=' + ($p.ProcessId -join ',')) }
else { throw 'watcher did not start; run scripts\dx1lock.cmd in a console to see the error' }

Write-Host ''
Write-Host 'Done. Lock the screen to test (standby), unlock to wake.'
Write-Host 'Uninstall with uninstall.cmd at any time.'