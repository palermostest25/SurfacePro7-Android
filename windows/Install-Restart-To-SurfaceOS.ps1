#Requires -RunAsAdministrator
<#
.SYNOPSIS
  Adds a "Restart to SurfaceOS" shortcut to the desktop and Start menu.

.DESCRIPTION
  The shortcut restarts straight into SurfaceOS once (firmware BootNext via
  {fwbootmgr} bootsequence), whatever the default boot entry is. It runs a
  scheduled task with admin rights, so it does not ask for UAC each time.
#>
$ErrorActionPreference = 'Stop'
$dir = "$env:ProgramData\SurfaceOS"
New-Item -ItemType Directory -Force -Path $dir | Out-Null
@'
$fw = ((bcdedit /enum firmware) -join "`n") -split "`n`n"
$id = $null
foreach ($b in $fw) {
    if ($b -match 'description\s+SurfaceOS' -and $b -match 'identifier\s+(\{[0-9a-fA-F-]{36}\})') { $id = $Matches[1]; break }
}
if (-not $id) {
    foreach ($b in $fw) {
        if ($b -match 'description\s+BlissOS' -and $b -match 'identifier\s+(\{[0-9a-fA-F-]{36}\})') { $id = $Matches[1]; break }
    }
}
if (-not $id) { exit 1 }
bcdedit /set '{fwbootmgr}' bootsequence $id
shutdown /r /t 0
'@ | Set-Content -Encoding UTF8 "$dir\restart-to-surfaceos.ps1"

$action = New-ScheduledTaskAction -Execute 'powershell.exe' `
    -Argument "-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$dir\restart-to-surfaceos.ps1`""
$principal = New-ScheduledTaskPrincipal -UserId 'SYSTEM' -RunLevel Highest
Register-ScheduledTask -TaskPath '\SurfaceOS\' -TaskName 'Restart to SurfaceOS' -Action $action `
    -Principal $principal -Force | Out-Null

$ws = New-Object -ComObject WScript.Shell
foreach ($p in "$env:PUBLIC\Desktop", "$env:ProgramData\Microsoft\Windows\Start Menu\Programs") {
    $lnk = $ws.CreateShortcut("$p\Restart to SurfaceOS.lnk")
    $lnk.TargetPath = "$env:SystemRoot\System32\schtasks.exe"
    $lnk.Arguments = '/Run /TN "SurfaceOS\Restart to SurfaceOS"'
    $lnk.IconLocation = "$env:SystemRoot\System32\shell32.dll,27"
    $lnk.WindowStyle = 7
    $lnk.Save()
}
Write-Host 'Added "Restart to SurfaceOS" to the desktop and Start menu.'
