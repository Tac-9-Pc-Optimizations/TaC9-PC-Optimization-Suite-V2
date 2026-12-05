. "$PSScriptRoot\_Common.ps1"
Start-TaC9Log "32_Microsoft_Store_Repair_SOLO"
Assert-Admin

try {
    Add-Type -AssemblyName System.Windows.Forms -ErrorAction SilentlyContinue
    Write-Host "=== TaC9 Microsoft Store Repair ===" -ForegroundColor Cyan
    Write-Host "This repairs Microsoft Store registration, Store Purchase support, App Installer, and common Store cache issues." -ForegroundColor Yellow

    foreach ($svc in @('InstallService','ClipSVC','AppXSvc','BITS','wuauserv')) {
        try { if (Get-Service -Name $svc -ErrorAction SilentlyContinue) { & sc.exe config $svc start= demand | Out-Null } } catch {}
        try { Start-Service -Name $svc -ErrorAction SilentlyContinue } catch {}
    }

    $packages = @('Microsoft.WindowsStore','Microsoft.StorePurchaseApp','Microsoft.DesktopAppInstaller','Microsoft.WindowsAppRuntime*')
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
        $storeCache = Join-Path $env:LOCALAPPDATA 'Packages\Microsoft.WindowsStore_8wekyb3d8bbwe\LocalCache'
        if (Test-Path -LiteralPath $storeCache) {
            Write-Host "Clearing Microsoft Store local cache..." -ForegroundColor DarkCyan
            Remove-Item -LiteralPath (Join-Path $storeCache '*') -Recurse -Force -ErrorAction SilentlyContinue
        }
    } catch {}

    try {
        $ws = Join-Path $env:WINDIR 'System32\wsreset.exe'
        if (Test-Path -LiteralPath $ws) {
            Write-Host "Running silent Store cache reset..." -ForegroundColor DarkCyan
            $p = Start-Process -FilePath $ws -WindowStyle Hidden -PassThru -ErrorAction SilentlyContinue
            if ($p) { Wait-Process -Id $p.Id -Timeout 30 -ErrorAction SilentlyContinue }
        }
    } catch {}

    Write-Host "Microsoft Store repair finished." -ForegroundColor Green
    try { [System.Windows.Forms.MessageBox]::Show("Microsoft Store repair finished.`r`n`r`nOpen the Store and Xbox app again. If they still do not load, restart the PC once.", "TaC9 Microsoft Store Repair", "OK", "Information") | Out-Null } catch {}
} catch {
    Write-Host "Microsoft Store repair failed: $($_.Exception.Message)" -ForegroundColor Red
    try { [System.Windows.Forms.MessageBox]::Show("Microsoft Store repair failed:`r`n`r`n$($_.Exception.Message)", "TaC9 Store Repair Error", "OK", "Error") | Out-Null } catch {}
    exit 1
} finally {
    Stop-TaC9Log
}
