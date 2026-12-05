. "$PSScriptRoot\_Common.ps1"
Start-TaC9Log "10_Storage_NVMe_Game_Loads"
Assert-Admin

try {
    Write-Host "=== TaC9 Storage / NVMe / Game Load Tuning ===" -ForegroundColor Cyan
    Write-Host "Optimizes storage behavior without disabling Windows Update, Xbox, or Store services." -ForegroundColor Yellow
    $inApplyAll = ($env:TAC9_APPLY_ALL_MODE -eq '1')

    # Keep TRIM enabled for SSD/NVMe.
    fsutil behavior set DisableDeleteNotify 0 | Out-Null
    fsutil behavior set disablelastaccess 1 | Out-Null

    # Reduce noisy indexing on common game/cache paths without disabling Search globally.
    Set-Dword "HKLM:\SYSTEM\CurrentControlSet\Control\FileSystem" "NtfsDisableLastAccessUpdate" 1
    Set-Dword "HKLM:\SYSTEM\CurrentControlSet\Control\FileSystem" "LongPathsEnabled" 1

    if (-not $inApplyAll) {
        # Keep SysMain present but reduce aggressive prefetcher settings to Windows default/performance-friendly values.
        Set-Dword "HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Memory Management\PrefetchParameters" "EnablePrefetcher" 3
        Set-Dword "HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Memory Management\PrefetchParameters" "EnableSuperfetch" 3
    } else {
        Write-Host "Apply All mode: Prefetch/SysMain values are handled by the latency step." -ForegroundColor DarkYellow
    }

    try {
        Get-Volume -ErrorAction SilentlyContinue | Where-Object { $_.DriveLetter -and $_.DriveType -eq 'Fixed' } | ForEach-Object {
            $dl = $_.DriveLetter + ':'
            Write-Host "Requesting TRIM/Optimize pass for $dl" -ForegroundColor DarkCyan
            Optimize-Volume -DriveLetter $_.DriveLetter -ReTrim -ErrorAction SilentlyContinue
        }
    } catch {
        Write-Host "Optimize-Volume pass skipped: $($_.Exception.Message)" -ForegroundColor Yellow
    }

    Write-Host "Storage/NVMe game-load tuning complete." -ForegroundColor Green
} catch {
    Write-Host "SCRIPT ERROR:" -ForegroundColor Red
    Write-Host ($_ | Out-String) -ForegroundColor Red
} finally {
    Stop-TaC9Log
}
