. "$PSScriptRoot\_Common.ps1"
Start-TaC9Log "03_Defender_Scan_Safe_No_Hard_Lock"
Assert-Admin

try {
    Write-Host "=== TaC9 Defender Scan Frequency / CPU SAFE tweak ===" -ForegroundColor Cyan
    Write-Host "This keeps Microsoft Defender installed/usable. It does NOT disable real-time protection, services, scheduled tasks, or write policy locks." -ForegroundColor Green
    Write-Host "It only requests lighter scheduled scanning behavior: lower scan CPU, idle-only scheduled scans, and no catch-up scans after missed schedules." -ForegroundColor Yellow

    $changed = 0
    try {
        Set-MpPreference -ScanAvgCPULoadFactor 10 -ErrorAction Stop
        Write-Host "OK: Defender scheduled scan CPU limit requested: 10%." -ForegroundColor DarkGreen
        $changed++
    } catch {
        Write-Host "SKIP: Could not set ScanAvgCPULoadFactor. Defender/Tamper Protection may block it." -ForegroundColor DarkYellow
    }

    try {
        Set-MpPreference -ScanOnlyIfIdleEnabled $true -ErrorAction Stop
        Write-Host "OK: Defender scheduled scans set to run only when idle." -ForegroundColor DarkGreen
        $changed++
    } catch {
        Write-Host "SKIP: Could not set ScanOnlyIfIdleEnabled." -ForegroundColor DarkYellow
    }

    try {
        Set-MpPreference -DisableCatchupQuickScan $true -ErrorAction Stop
        Write-Host "OK: Defender missed quick-scan catch-up disabled." -ForegroundColor DarkGreen
        $changed++
    } catch {
        Write-Host "SKIP: Could not set DisableCatchupQuickScan." -ForegroundColor DarkYellow
    }

    try {
        Set-MpPreference -DisableCatchupFullScan $true -ErrorAction Stop
        Write-Host "OK: Defender missed full-scan catch-up disabled." -ForegroundColor DarkGreen
        $changed++
    } catch {
        Write-Host "SKIP: Could not set DisableCatchupFullScan." -ForegroundColor DarkYellow
    }

    Write-Host "" 
    Write-Host "Safe Defender scan tweak finished. Changed/requested settings: $changed" -ForegroundColor Green
    Write-Host "No Defender policy keys, no 'managed by organization' locks, no service disables, and no scheduled task disables were applied." -ForegroundColor Green
} catch {
    Write-Host "SCRIPT ERROR:" -ForegroundColor Red
    Write-Host ($_ | Out-String) -ForegroundColor Red
} finally {
    Stop-TaC9Log
}
