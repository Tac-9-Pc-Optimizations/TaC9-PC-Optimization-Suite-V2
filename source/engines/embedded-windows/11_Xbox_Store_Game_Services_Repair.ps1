. "$PSScriptRoot\_Common.ps1"
Start-TaC9Log "11_Xbox_Store_Game_Services_Repair"
Assert-Admin

try {
    Write-Host "=== TaC9 Xbox / Store / Gaming Services Repair ===" -ForegroundColor Cyan
    Write-Host "Keeps Microsoft Store and Xbox dependencies healthy after debloat/tuning." -ForegroundColor Yellow

    $services = @(
        'wuauserv','bits','dosvc','InstallService','ClipSVC','AppXSvc','GamingServices','GamingServicesNet','XboxGipSvc','XblAuthManager','XblGameSave','XboxNetApiSvc'
    )
    foreach ($svc in $services) {
        try {
            if (Get-Service -Name $svc -ErrorAction SilentlyContinue) {
                sc.exe config $svc start= demand | Out-Null
                Write-Host "Service preserved/set demand: $svc" -ForegroundColor DarkGreen
            }
        } catch {}
    }

    # Re-register Store/Xbox app manifests if present. This avoids Store/Xbox being broken by debloat.
    $packages = @(
        'Microsoft.WindowsStore','Microsoft.StorePurchaseApp','Microsoft.GamingApp','Microsoft.XboxApp','Microsoft.XboxGamingOverlay','Microsoft.XboxIdentityProvider','Microsoft.GamingServices'
    )
    foreach ($pkg in $packages) {
        try {
            Get-AppxPackage -AllUsers $pkg -ErrorAction SilentlyContinue | ForEach-Object {
                $manifest = Join-Path $_.InstallLocation 'AppXManifest.xml'
                if (Test-Path -LiteralPath $manifest) {
                    Write-Host "Re-registering package: $pkg" -ForegroundColor DarkCyan
                    Add-AppxPackage -DisableDevelopmentMode -Register $manifest -ErrorAction SilentlyContinue
                }
            }
        } catch { Write-Host "Package repair skipped for $pkg : $($_.Exception.Message)" -ForegroundColor Yellow }
    }

    Write-Host "Xbox/Store/Gaming Services repair pass complete." -ForegroundColor Green
} catch {
    Write-Host "SCRIPT ERROR:" -ForegroundColor Red
    Write-Host ($_ | Out-String) -ForegroundColor Red
} finally {
    Stop-TaC9Log
}
