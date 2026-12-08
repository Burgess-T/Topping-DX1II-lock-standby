<#
  dx1lock.ps1  --  the ONLY automatic trigger for DX1 II standby.
    screen lock   -> DX1 II standby  (cmd 0x7100 data=2)
    screen unlock -> DX1 II wake     (cmd 0x7100 data=1)
  Detection: WTS session info (SessionFlags) of the current session, polled every $PollMs.
  Usage: powershell -ExecutionPolicy Bypass -File dx1lock.ps1 [-DryRun] [-RunSeconds N] [-PollMs 1000]
#>
param(
  [string]$Log = (Join-Path $PSScriptRoot "dx1lock.log"),
  [switch]$DryRun,
  [int]$RunSeconds = 0,
  [int]$PollMs = 1000
)
$ErrorActionPreference = "Stop"
. (Join-Path $PSScriptRoot "dx1lib.ps1")
Add-Type -TypeDefinition (Get-Content -Raw (Join-Path $PSScriptRoot "wtslock.cs"))

function Write-Log([string]$msg) {
  $line = "{0}  {1}" -f (Get-Date -Format "yyyy-MM-dd HH:mm:ss"), $msg
  Write-Host $line
  Add-Content -Path $Log -Value $line
}

function Test-Locked {
  $v = [WtsState]::IsLocked()
  if ($null -eq $v) { return [bool](Get-Process -Name LogonUI -ErrorAction SilentlyContinue) }
  return [bool]$v
}

# single instance
$mutex = [System.Threading.Mutex]::new($false, "Local\DX1LockStandby")
if (-not $mutex.WaitOne(0)) { Write-Host "another instance is already running"; exit 0 }

$locked = Test-Locked
Write-Log ("start: locked={0} dryrun={1} pollMs={2}" -f $locked, [bool]$DryRun, $PollMs)
$asleep = $false
if ($locked) {
  try { if (-not $DryRun) { Set-Dx1Standby }; $asleep = $true; Write-Log ("already locked at start -> STANDBY (flags=" + [WtsState]::RawFlags() + ")") }
  catch { Write-Log ("startup standby failed: " + $_.Exception.Message) }
}

$started = Get-Date
try {
  while ($true) {
    if ($RunSeconds -gt 0 -and ((Get-Date) - $started).TotalSeconds -ge $RunSeconds) { Write-Log "time limit reached, exit"; break }
    Start-Sleep -Milliseconds $PollMs
    $now = Test-Locked
    if ($now -eq $locked) { continue }
    $locked = $now
    if ($locked) {
      try {
        if (-not $DryRun) { Set-Dx1Standby }
        $asleep = $true
        Write-Log ("LOCK -> STANDBY (flags=" + [WtsState]::RawFlags() + ")")
      } catch { Write-Log ("LOCK standby failed: " + $_.Exception.Message) }
    } else {
      try {
        if (-not $DryRun) { Set-Dx1Wake }
        $asleep = $false
        Write-Log ("UNLOCK -> WAKE (flags=" + [WtsState]::RawFlags() + ")")
      } catch { Write-Log ("UNLOCK wake failed: " + $_.Exception.Message) }
    }
  }
} finally {
  $mutex.ReleaseMutex()
}
