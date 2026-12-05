. "$PSScriptRoot\_Common.ps1"
Start-TaC9Log "33_Xbox_App_Repair_SOLO"
Assert-Admin

try {
    Add-Type -AssemblyName System.Windows.Forms -ErrorAction SilentlyContinue
    Write-Host "=== TaC9 Xbox App / Gaming Services Repair ===" -ForegroundColor Cyan
    Write-Host "This repairs Xbox app, Gaming Services, Game Bar support, and Xbox identity/network package registration." -ForegroundColor Yellow

    $gamingServicesPackage = Get-AppxPackage -AllUsers Microsoft.GamingServices -ErrorAction SilentlyContinue | Select-Object -First 1
    $gamingServiceNames = @('GamingServices','GamingServicesNet')
    $gamingServicesHealthy = [bool]$gamingServicesPackage -and
        @($gamingServiceNames | Where-Object { -not (Get-Service -Name $_ -ErrorAction SilentlyContinue) }).Count -eq 0

    $services = @('XboxGipSvc','XblAuthManager','XblGameSave','XboxNetApiSvc','InstallService','ClipSVC','AppXSvc','BITS','wuauserv')
    if (-not $gamingServicesHealthy) { $services = $gamingServiceNames + $services }
    foreach ($svc in $services) {
        try { if (Get-Service -Name $svc -ErrorAction SilentlyContinue) { & sc.exe config $svc start= demand | Out-Null } } catch {}
        try { Start-Service -Name $svc -ErrorAction SilentlyContinue } catch {}
    }

    $packages = @('Microsoft.GamingApp','Microsoft.XboxApp','Microsoft.XboxGamingOverlay','Microsoft.XboxIdentityProvider','Microsoft.XboxSpeechToTextOverlay','Microsoft.Xbox.TCUI')
    if (-not $gamingServicesHealthy) { $packages += 'Microsoft.GamingServices' }
    foreach ($pkg in $packages) {
        try {
            Get-AppxPackage -AllUsers $pkg -ErrorAction SilentlyContinue | ForEach-Object {
                $manifest = Join-Path $_.InstallLocation 'AppXManifest.xml'
                if (Test-Path -LiteralPath $manifest) {
                    Write-Host "Re-registering package: $($_.Name)" -ForegroundColor DarkCyan
                    Add-AppxPackage -DisableDevelopmentMode -Register $manifest -ErrorAction SilentlyContinue
                }
            }
        } catch { Write-Host "Package repair skipped for $pkg : $($_.Exception.Message)" -ForegroundColor Yellow }
    }

    try {
        if (-not $gamingServicesPackage) {
            Write-Host "Gaming Services was not detected. Opening the Microsoft Store Gaming Services page." -ForegroundColor Yellow
            Start-Process 'ms-windows-store://pdp/?productid=9MWPM2CQNLHN' -ErrorAction SilentlyContinue | Out-Null
        } elseif ($gamingServicesHealthy) {
            Write-Host "Gaming Services is already installed and healthy; its installer and package registration were left alone." -ForegroundColor Green
            Get-Process -Name GamingServicesInstaller,GamingServicesUI -ErrorAction SilentlyContinue |
                Stop-Process -Force -ErrorAction SilentlyContinue

            $inProgress = Test-Path -LiteralPath 'Registry::HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows\CurrentVersion\Installer\InProgress'
            $activeWorkers = @(Get-CimInstance Win32_Process -Filter "Name='msiexec.exe'" -ErrorAction SilentlyContinue |
                Where-Object { $_.CommandLine -and $_.CommandLine -notmatch '(?i)msiexec(?:\.exe)?"?\s+/V\s*$' })
            if (-not $inProgress -and $activeWorkers.Count -eq 0 -and (Get-Service msiserver -ErrorAction SilentlyContinue).Status -eq 'Running') {
                Stop-Service -Name msiserver -ErrorAction SilentlyContinue
                Write-Host "Stopped the idle Windows Installer service after Gaming Services completed." -ForegroundColor Green
            }
        }
    } catch {}

    Write-Host "Xbox app / Gaming Services repair finished." -ForegroundColor Green
    try { [System.Windows.Forms.MessageBox]::Show("Xbox app repair finished.`r`n`r`nIf Gaming Services was missing, the Microsoft Store page may open so it can be installed. Restart once if Xbox/Game Pass still does not open.", "TaC9 Xbox Repair", "OK", "Information") | Out-Null } catch {}
} catch {
    Write-Host "Xbox app repair failed: $($_.Exception.Message)" -ForegroundColor Red
    try { [System.Windows.Forms.MessageBox]::Show("Xbox app repair failed:`r`n`r`n$($_.Exception.Message)", "TaC9 Xbox Repair Error", "OK", "Error") | Out-Null } catch {}
    exit 1
} finally {
    Stop-TaC9Log
}
