. "$PSScriptRoot\_Common.ps1"
Start-TaC9Log "08_Graphics_GPU_Scheduling"
Assert-Admin

try {
    Write-Host "=== TaC9 Graphics / GPU Scheduling ===" -ForegroundColor Cyan
    Write-Host "Enables gaming-oriented Windows graphics settings without installing/removing GPU drivers." -ForegroundColor Yellow
    $inApplyAll = ($env:TAC9_APPLY_ALL_MODE -eq '1')

    Set-Dword "HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers" "HwSchMode" 2
    Set-Dword "HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers" "DpiMapIommuContiguous" 1

    if (-not $inApplyAll) {
        Set-Dword "HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers" "TdrDelay" 10
        Set-Dword "HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers" "TdrDdiDelay" 20
    } else {
        Write-Host "Apply All mode: TDR values are handled by latency/advanced registry steps." -ForegroundColor DarkYellow
    }

    Set-Dword "HKCU:\Software\Microsoft\GameBar" "AutoGameModeEnabled" 1
    Set-Dword "HKCU:\Software\Microsoft\GameBar" "AllowAutoGameMode" 1
    if (-not $inApplyAll) {
        Set-Dword "HKCU:\Software\Microsoft\Windows\CurrentVersion\GameDVR" "AppCaptureEnabled" 0
        Set-Dword "HKCU:\Software\Microsoft\Windows\CurrentVersion\GameDVR" "GameDVR_Enabled" 0
        # V66 audited-safe: do not set HKLM GameDVR policy lock. Use HKCU soft toggles only.

        # Keep MPO setting consistent with the latency pack.
        Set-Dword "HKLM:\SOFTWARE\Microsoft\Windows\Dwm" "OverlayTestMode" 5
    } else {
        Write-Host "Apply All mode: GameDVR and MPO values are handled by the latency step." -ForegroundColor DarkYellow
    }

    Write-Host "Graphics scheduling/HAGS/GameDVR tuning complete. Reboot required for HAGS/MPO changes." -ForegroundColor Green
} catch {
    Write-Host "SCRIPT ERROR:" -ForegroundColor Red
    Write-Host ($_ | Out-String) -ForegroundColor Red
} finally {
    Stop-TaC9Log
}
