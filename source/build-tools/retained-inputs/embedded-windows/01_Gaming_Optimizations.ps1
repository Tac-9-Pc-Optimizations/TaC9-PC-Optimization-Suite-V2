. "$PSScriptRoot\_Common.ps1"
Start-TaC9Log "01_Gaming_Optimizations"
Assert-Admin

try {
    # =================================================
    # SAFE WINDOWS + MICROSOFT STORE + GAMING OPTIMIZATION
    # =================================================
    Write-Host "Starting Safe Windows Optimization..." -ForegroundColor Cyan
    $inApplyAll = ($env:TAC9_APPLY_ALL_MODE -eq '1')

    # Telemetry / Privacy (STORE SAFE)
    # Same settings as uploaded file; written with PowerShell registry calls so they apply correctly.
    if (-not $inApplyAll) {
        Set-Dword "HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection" "AllowTelemetry" 0
        Set-Dword "HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection" "DoNotShowFeedbackNotifications" 1
    } else {
        Write-Host "Apply All mode: telemetry registry values are handled by the Disable Telemetry step." -ForegroundColor DarkYellow
    }

    # This card is service-neutral. Custom-OS Windows Update and Store service
    # startup choices must survive Gaming Optimizations unchanged.
    Write-Host "Preserving the current Windows Update and Store service startup policy..." -ForegroundColor DarkYellow

    # Microsoft Store safe reset
    Write-Host "Re-registering Microsoft Store..." -ForegroundColor Cyan
    Get-AppxPackage -AllUsers Microsoft.WindowsStore | ForEach-Object {
        Add-AppxPackage -DisableDevelopmentMode -Register "$($_.InstallLocation)\AppXManifest.xml" -ErrorAction SilentlyContinue
    }

    if (-not $inApplyAll) {
        # Game Mode / Game Bar / Content Delivery
        Set-Dword "HKCU:\Software\Microsoft\Windows\CurrentVersion\GameDVR" "AppCaptureEnabled" 0
        Set-Dword "HKCU:\Software\Microsoft\Windows\CurrentVersion\GameDVR" "GameDVR_Enabled" 0
        Set-Dword "HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager" "SubscribedContent-338388Enabled" 0
        Set-Dword "HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager" "SubscribedContent-338389Enabled" 0
        Set-Dword "HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager" "SubscribedContent-338391Enabled" 0

        # Multimedia / MMCSS tweaks
        Set-Dword "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile" "NetworkThrottlingIndex" 0xFFFFFFFF
        Set-Dword "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile" "SystemResponsiveness" 10
    } else {
        Write-Host "Apply All mode: GameDVR, content delivery, and MMCSS latency values are handled by later dedicated steps." -ForegroundColor DarkYellow
    }

    # Power / Sleep
    powercfg /h off
    powercfg /x -standby-timeout-ac 0
    powercfg /x -hibernate-timeout-ac 0

    if (-not $inApplyAll) {
        # Keyboard & Mouse / KBM tweaks
        Set-StringValue "HKCU:\Control Panel\Mouse" "MouseSpeed" "0"
        Set-StringValue "HKCU:\Control Panel\Mouse" "MouseThreshold1" "0"
        Set-StringValue "HKCU:\Control Panel\Mouse" "MouseThreshold2" "0"
        Set-StringValue "HKCU:\Control Panel\Keyboard" "KeyboardSpeed" "31"
        Set-StringValue "HKCU:\Control Panel\Keyboard" "KeyboardDelay" "0"

        # USB / KBM safe tweak
        Set-Dword "HKLM:\SYSTEM\CurrentControlSet\Services\USB" "DisableSelectiveSuspend" 1
    } else {
        Write-Host "Apply All mode: KBM and USB values are handled by the Input / USB step." -ForegroundColor DarkYellow
    }

    if (-not $inApplyAll) {
        # Restart Manager & AutoRestart Apps off
        Ensure-RegPath "HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\RestartManager"
        Set-Dword "HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\RestartManager" "AutoRestartApps" 0
    } else {
        Write-Host "Apply All mode: Restart Manager value is handled by the latency step." -ForegroundColor DarkYellow
    }

    Write-Host "Safe Windows + Store + Gaming optimization complete. REBOOT RECOMMENDED." -ForegroundColor Green
} catch {
    Write-Host "SCRIPT ERROR:" -ForegroundColor Red
    Write-Host ($_ | Out-String) -ForegroundColor Red
} finally {
    Stop-TaC9Log
}
