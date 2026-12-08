' Launch dx1lock.ps1 with no window (used by HKCU\...\Run autostart)
Set sh = CreateObject("WScript.Shell")
base = Left(WScript.ScriptFullName, InStrRev(WScript.ScriptFullName, "\"))
sh.Run "powershell.exe -NoProfile -NoLogo -ExecutionPolicy Bypass -WindowStyle Hidden -File """ & base & "dx1lock.ps1""", 0, False