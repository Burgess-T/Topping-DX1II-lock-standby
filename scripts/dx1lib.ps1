# dx1lib.ps1 - shared helpers for TOPPING DX1 II HID control
Add-Type -TypeDefinition (Get-Content -Raw (Join-Path $PSScriptRoot "hidlib.cs"))

function Get-Dx1ControlPath {
  [HidDev]::FindPaths() | Where-Object { ($_ -match "vid_152a") -and ($_ -match "mi_04") } | Select-Object -First 1
}

function New-Dx1Payload([int]$Cmd, [long]$Data, [int]$Proto = 0x20, [int]$Tfl = 1, [int]$Cur = 1) {
  $b = New-Object byte[] 17
  $b[0] = 0x00
  $b[1] = 0x22; $b[2] = 0x33; $b[3] = $Proto; $b[4] = $Tfl; $b[5] = $Cur
  $b[6] = ($Cmd -shr 8) -band 0xFF; $b[7] = $Cmd -band 0xFF
  $b[8] = ($Data -shr 24) -band 0xFF; $b[9] = ($Data -shr 16) -band 0xFF
  $b[10] = ($Data -shr 8) -band 0xFF; $b[11] = $Data -band 0xFF
  $b[12] = 0; $b[13] = 0; $b[14] = 0x66; $b[15] = 0x77; $b[16] = 0x00
  return $b
}

function Send-Dx1Cmd([int]$Cmd, [long]$Data, [int]$Proto = 0x20) {
  # 设备在待机/唤醒切换的瞬间会短暂重新枚举，故失败后重试
  $lastErr = ""
  for ($attempt = 1; $attempt -le 8; $attempt++) {
    $path = Get-Dx1ControlPath
    if (-not $path) { $lastErr = "interface not present"; Start-Sleep -Milliseconds 400; continue }
    $h = [HidDev]::Open($path, $false)
    try {
      if (-not [HidDev]::IsValid($h)) { $lastErr = "open failed"; Start-Sleep -Milliseconds 400; continue }
      $r = [HidDev]::WriteSync($h, (New-Dx1Payload $Cmd $Data $Proto))
      if ($r -match "^ok") { return $true }
      $lastErr = $r
    } finally { [HidDev]::Close($h) }
    Start-Sleep -Milliseconds 400
  }
  throw "write failed after retries: $lastErr"
}

# ---- high level ----
function Set-Dx1Standby { Send-Dx1Cmd 28928 2 | Out-Null }   # dx1State = STANDBY
function Set-Dx1Wake    { Send-Dx1Cmd 28928 1 | Out-Null }   # dx1State = WORKING
function Set-Dx1AutoStandby([bool]$Enabled) { Send-Dx1Cmd 30976 ($(if ($Enabled) { 0 } else { 1 })) | Out-Null }
