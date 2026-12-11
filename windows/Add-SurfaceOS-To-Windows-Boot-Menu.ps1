#Requires -RunAsAdministrator
<#
.SYNOPSIS
  Use the Windows boot menu (works with touch) to choose between Windows and
  SurfaceOS, instead of the SurfaceOS (rEFInd) menu.

.DESCRIPTION
  Adds a "SurfaceOS" entry to the Windows Boot Manager, turns on the
  graphical boot menu with a 5 second timeout, and makes Windows Boot
  Manager the first firmware boot entry. Run it from an elevated PowerShell
  after installing SurfaceOS. Undo with Remove-SurfaceOS-From-Windows-Boot-Menu.ps1.

  BitLocker: the boot sequence changes, so if BitLocker / Device Encryption
  is on, suspend it first (Manage BitLocker > Suspend protection) or have
  your recovery key ready for the next start.
#>
param([int]$Timeout = 5)
$ErrorActionPreference = 'Stop'

function Find-Loader {
    $drive = 'S:'
    mountvol $drive /S | Out-Null
    try {
        foreach ($p in '\EFI\SurfaceOS\refind_x64.efi', '\EFI\BlissOS\grubx64.efi') {
            if (Test-Path "$drive$p") { return $p }
        }
    } finally { mountvol $drive /D | Out-Null }
    throw 'SurfaceOS was not found on the EFI system partition. Install SurfaceOS first.'
}

$existing = (bcdedit /enum all) -join "`n"
if ($existing -match 'description\s+SurfaceOS') {
    Write-Host 'SurfaceOS is already in the Windows boot menu.'; exit 0
}
$loader = Find-Loader
$out = bcdedit /copy '{bootmgr}' /d 'SurfaceOS'
if ($out -notmatch '\{[0-9a-fA-F-]{36}\}') { throw "bcdedit /copy failed: $out" }
$id = $Matches[0]
bcdedit /set $id path $loader | Out-Null
bcdedit /displayorder $id /addlast | Out-Null
bcdedit /timeout $Timeout | Out-Null
# "standard" = the Windows 8+ touch-friendly menu
bcdedit /set '{default}' bootmenupolicy standard | Out-Null
# Windows Boot Manager first in the firmware boot order
bcdedit /set '{fwbootmgr}' displayorder '{bootmgr}' /addfirst | Out-Null
Write-Host "Added SurfaceOS ($loader) to the Windows boot menu as $id."
Write-Host 'Restart to see the menu.'
