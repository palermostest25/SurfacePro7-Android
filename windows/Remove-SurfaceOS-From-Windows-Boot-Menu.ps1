#Requires -RunAsAdministrator
<# Removes what the other scripts here added (the SurfaceOS rEFInd firmware entry stays). #>
$ErrorActionPreference = 'Stop'
$blocks = ((bcdedit /enum all) -join "`n") -split "`n`n"
foreach ($b in $blocks) {
    if ($b.TrimStart() -like 'Windows Boot Manager*' -and $b -match 'description\s+SurfaceOS' -and $b -match 'identifier\s+(\{[0-9a-fA-F-]{36}\})') {
        bcdedit /delete $Matches[1] | Out-Null
        Write-Host "Removed $($Matches[1])"
    }
}
schtasks /Delete /TN 'SurfaceOS\Restart to SurfaceOS' /F 2>$null | Out-Null
Remove-Item "$env:PUBLIC\Desktop\Restart to SurfaceOS.lnk" -ErrorAction SilentlyContinue
bcdedit /timeout 0 | Out-Null
Write-Host 'Done.'
