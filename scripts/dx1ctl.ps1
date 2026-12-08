<#
  dx1ctl.ps1 - TOPPING DX1 II local HID control (reverse engineered from https://home.toppingaudio.com/)
  Usage:
    powershell -ExecutionPolicy Bypass -File dx1ctl.ps1 -Action standby
    ...  -Action wake
    ...  -Action auto-on      (enable auto standby / A01..A10 timing modes)
    ...  -Action auto-off     (disable auto standby = AOF)
    ...  -Action listen -Seconds 5
    ...  -Action raw -Cmd 28928 -Data 1
#>
param(
  [ValidateSet("standby","wake","auto-on","auto-off","listen","raw","info")]
  [string]$Action = "info",
  [int]$Cmd = 0,
  [long]$Data = 0,
  [int]$Seconds = 3
)
$ErrorActionPreference = "Stop"
Add-Type -TypeDefinition (Get-Content -Raw (Join-Path $PSScriptRoot "hidlib.cs"))

function New-Payload([int]$cmd, [long]$data, [int]$proto = 0x20, [int]$tfl = 1, [int]$cur = 1) {
  $b = New-Object byte[] 17
  $b[0] = 0x00
  $b[1] = 0x22; $b[2] = 0x33; $b[3] = $proto; $b[4] = $tfl; $b[5] = $cur
  $b[6] = ($cmd -shr 8) -band 0xFF; $b[7] = $cmd -band 0xFF
  $b[8] = ($data -shr 24) -band 0xFF; $b[9] = ($data -shr 16) -band 0xFF
  $b[10] = ($data -shr 8) -band 0xFF; $b[11] = $data -band 0xFF
  $b[12] = 0; $b[13] = 0; $b[14] = 0x66; $b[15] = 0x77; $b[16] = 0x00
  return $b
}
function Hex([byte[]]$b) { ($b | ForEach-Object { $_.ToString("X2") }) -join " " }

# parse "RECV xx xx .." lines emitted by HidDev and decode protocol frames
function Parse-Frame([string]$line) {
  if ($line -notmatch "^RECV (.*)$") { return $null }
  $bytes = $Matches[1].Trim().Split(" ") | ForEach-Object { [Convert]::ToByte($_, 16) }
  if ($bytes.Count -lt 14) { return $null }
  $i = -1
  for ($k = 0; $k -lt $bytes.Count - 1; $k++) {
    if ($bytes[$k] -eq 0x22 -and $bytes[$k + 1] -eq 0x33) { $i = $k; break }
  }
  if ($i -lt 0 -or ($i + 9) -ge $bytes.Count) { return $null }
  $proto = $bytes[$i + 2]; $tfl = $bytes[$i + 3]; $cur = $bytes[$i + 4]
  $cmd = ([int]$bytes[$i + 5] -shl 8) -bor [int]$bytes[$i + 6]
  $data = 0L
  for ($j = 0; $j -lt 4; $j++) { $data = ($data -shl 8) -bor [long]$bytes[$i + 7 + $j] }
  [pscustomobject]@{ Cmd = $cmd; CmdHex = ("0x{0:X4}" -f $cmd); Proto = $proto; Tfl = $tfl; Cur = $cur; Data = $data }
}

$path = [HidDev]::FindPaths() | Where-Object { ($_ -match "vid_152a") -and ($_ -match "mi_04") } | Select-Object -First 1
if (-not $path) { Write-Host "DX1 II control interface (MI_04) not found."; exit 1 }
if ($Action -eq "info") {
  Write-Host "interface: $path"
  $ih = [HidDev]::Open($path, $false)
  if ([HidDev]::IsValid($ih)) { Write-Host ([HidDev]::Info($ih)); [HidDev]::Close($ih) } else { Write-Host "open failed" }
  exit 0
}

$wh = [HidDev]::Open($path, $false)
$rh = [HidDev]::Open($path, $true)
if (-not [HidDev]::IsValid($wh) -or -not [HidDev]::IsValid($rh)) { Write-Host "open failed"; exit 1 }

$payloads = New-Object System.Collections.Generic.List[byte[]]
switch ($Action) {
  "standby"  { $payloads.Add((New-Payload 28928 2)) }   # dx1State = 2  (STANDBY)
  "wake"     { $payloads.Add((New-Payload 28928 1)) }   # dx1State = 1  (WORKING)
  "auto-on"  { $payloads.Add((New-Payload 30976 0)) }   # dx1AutoStandby, data 0 = enabled
  "auto-off" { $payloads.Add((New-Payload 30976 1)) }   # dx1AutoStandby, data 1 = disabled
  "raw"      { $payloads.Add((New-Payload $Cmd $Data)) }
  "listen"   { }
}
foreach ($p in $payloads) { Write-Host ("SEND " + (Hex $p)) }

foreach ($p in $payloads) { Write-Host ("WRITE " + ([HidDev]::WriteSync($wh, $p))) ; Start-Sleep -Milliseconds 120 }
$res = [HidDev]::Listen($rh, ($Seconds * 1000), 17)
$seen = @{}
foreach ($line in $res) {
  $f = Parse-Frame $line
  if ($null -eq $f) { continue }
  if ($f.Cmd -eq 4378) { continue }          # skip heartbeats from the web page
  $key = "$($f.CmdHex)/$($f.Data)/$($f.Cur)"
  if ($f.Tfl -gt 1) { $key = "$($f.CmdHex) frag $($f.Cur)/$($f.Tfl)" }
  if ($seen.ContainsKey($key)) { continue }
  $seen[$key] = 1
  Write-Host ("RECV cmd={0} data={1} proto=0x{2:X2} frame={3}/{4}" -f $f.CmdHex, $f.Data, $f.Proto, $f.Cur, $f.Tfl)
}
[HidDev]::Close($wh); [HidDev]::Close($rh)
