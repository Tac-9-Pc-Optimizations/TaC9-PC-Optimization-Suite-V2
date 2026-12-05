. "$PSScriptRoot\_Common.ps1"
Start-TaC9Log "04_Latency_FSO_MPO_BCD"
Assert-Admin

function Invoke-TaC9BcdEdit {
    param([string[]]$Arguments)
    $exe = Join-Path $env:WINDIR 'System32\bcdedit.exe'
    $output = @(& $exe @Arguments 2>&1)
    $code = $LASTEXITCODE
    [pscustomobject]@{ ExitCode = [int]$code; Output = ($output | ForEach-Object { [string]$_ }) -join "`n" }
}

function Reset-TaC9BcdTimerOverrides {
    # Only remove explicit timer overrides on the current OS loader. An absent
    # element already has the intended default; never change inherited stores.
    $current = Invoke-TaC9BcdEdit -Arguments @('/enum','{current}')
    if ($current.ExitCode -ne 0) {
        throw "Could not read the current boot timer settings (exit $($current.ExitCode)): $($current.Output)"
    }
    $changed = 0
    foreach ($name in @('useplatformclock','useplatformtick','disabledynamictick')) {
        $pattern = '(?im)^\s*' + [regex]::Escape($name) + '\s+'
        if ([string]$current.Output -notmatch $pattern) { continue }
        $deleted = Invoke-TaC9BcdEdit -Arguments @('/deletevalue','{current}',$name)
        if ($deleted.ExitCode -ne 0) {
            throw "Could not reset boot timer $name (exit $($deleted.ExitCode)): $($deleted.Output)"
        }
        $current = Invoke-TaC9BcdEdit -Arguments @('/enum','{current}')
        if ($current.ExitCode -ne 0 -or [string]$current.Output -match $pattern) {
            throw "Could not verify the default for boot timer ${name}: $($current.Output)"
        }
        $changed++
    }
    if ($changed -eq 0) {
        Write-Host 'BCD timer settings already use the current loader defaults.' -ForegroundColor DarkGreen
    } else {
        Write-Host "BCD timer overrides removed and verified: $changed. Reboot recommended." -ForegroundColor DarkGreen
    }
}

try {
    Write-Host "=== Disable FSO + Latency Registry Edits ===" -ForegroundColor Cyan
    $inApplyAll = ($env:TAC9_APPLY_ALL_MODE -eq '1')

    $win32PrioritySeparation = 42
    try {
        if ($env:TAC9_WIN32_PRIORITY_SEPARATION -match '^(38|42)$') {
            $win32PrioritySeparation = [UInt32]$env:TAC9_WIN32_PRIORITY_SEPARATION
        }
    } catch { $win32PrioritySeparation = 42 }
    Set-Dword "HKLM:\SYSTEM\CurrentControlSet\Control\PriorityControl" "Win32PrioritySeparation" ([UInt32]$win32PrioritySeparation)
    Write-Host "Win32PrioritySeparation applied as decimal $win32PrioritySeparation." -ForegroundColor Green
    # Supported device policy on Windows builds that expose the Games CSP. The
    # legacy per-user values below remain as a compatibility fallback.
    Set-Dword "HKLM:\SOFTWARE\Policies\Microsoft\Games" "DisableGamingFullScreenExperience" 1
    Set-Dword "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile" "SystemResponsiveness" 10
    Set-Dword "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile" "NetworkThrottlingIndex" 0xFFFFFFFF
    Set-Dword "HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Memory Management\PrefetchParameters" "EnablePrefetcher" 3
    Set-Dword "HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Memory Management\PrefetchParameters" "EnableSuperfetch" 3
    Set-Dword "HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers" "TdrDelay" 10
    Set-Dword "HKCU:\Software\Microsoft\Windows\CurrentVersion\GameDVR" "AppCaptureEnabled" 0
    Set-Dword "HKCU:\Software\Microsoft\Windows\CurrentVersion\GameDVR" "GameDVR_Enabled" 0

    # V66 audited-safe: do not set HKLM GameDVR policy lock. Use HKCU soft toggles only.
    Ensure-RegPath "HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\RestartManager"
    Set-Dword "HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\RestartManager" "AutoRestartApps" 0

    if (-not $inApplyAll) {
        Set-StringValue "HKCU:\Control Panel\Mouse" "MouseSpeed" "0"
        Set-StringValue "HKCU:\Control Panel\Mouse" "MouseThreshold1" "0"
        Set-StringValue "HKCU:\Control Panel\Mouse" "MouseThreshold2" "0"
    } else {
        Write-Host "Apply All mode: mouse acceleration values are handled by the Input / USB step." -ForegroundColor DarkYellow
    }

    Set-Dword "HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager" "SubscribedContent-338388Enabled" 0
    Set-Dword "HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager" "SubscribedContent-338389Enabled" 0
    Set-Dword "HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager" "SubscribedContent-338391Enabled" 0

    # Disable MPO
    Set-Dword "HKLM:\SOFTWARE\Microsoft\Windows\Dwm" "OverlayTestMode" 5

    # Disable FSO / GameConfigStore values
    Set-Dword "HKCU:\System\GameConfigStore" "GameDVR_FSEBehaviorMode" 2
    Set-Dword "HKCU:\System\GameConfigStore" "GameDVR_FSEBehavior" 2
    Set-Dword "HKCU:\System\GameConfigStore" "GameDVR_HonorUserFSEBehaviorMode" 1
    Set-Dword "HKCU:\System\GameConfigStore" "GameDVR_DXGIHonorFSEWindowsCompatible" 1
    Set-Dword "HKCU:\System\GameConfigStore" "GameDVR_EFSEFeatureFlags" 0

    Reset-TaC9BcdTimerOverrides

    Write-Host "Latency/FSO/MPO/BCD edits complete. Reboot recommended." -ForegroundColor Green
} catch {
    Write-Host "SCRIPT ERROR:" -ForegroundColor Red
    Write-Host ($_ | Out-String) -ForegroundColor Red
} finally {
    Stop-TaC9Log
}

