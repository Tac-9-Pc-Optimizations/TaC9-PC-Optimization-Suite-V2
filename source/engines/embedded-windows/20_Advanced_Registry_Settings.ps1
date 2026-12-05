. "$PSScriptRoot\_Common.ps1"
Start-TaC9Log "20_Advanced_Registry_Settings_Reversible"
Assert-Admin

try {
    Write-Host "=== TaC-_-9s Advanced Registry Settings - Reversible / No Defender Hard Locks ===" -ForegroundColor Cyan
    Write-Host "This applies advanced gaming/performance registry settings while keeping Windows toggles manually reversible." -ForegroundColor Yellow
    Write-Host "Defender services, Defender policies, Defender scheduled tasks, and Defender real-time protection are NOT touched." -ForegroundColor Green
    $inApplyAll = ($env:TAC9_APPLY_ALL_MODE -eq '1')
    $inPersonalSettings = ($env:TAC9_PERSONAL_SETTINGS_MODE -eq '1')

    function Remove-RegValueSoft { param([string]$Path,[string]$Name)
        try {
            if (Test-Path -LiteralPath $Path) {
                Remove-ItemProperty -Path $Path -Name $Name -Force -ErrorAction SilentlyContinue
                Write-Host "REMOVED LOCK/VALUE IF PRESENT: $Path\$Name" -ForegroundColor DarkYellow
            }
        } catch {}
    }
    function Remove-RegKeySoft { param([string]$Path)
        try {
            if (Test-Path -LiteralPath $Path) {
                Remove-Item -Path $Path -Recurse -Force -ErrorAction SilentlyContinue
                Write-Host "REMOVED POLICY KEY IF PRESENT: $Path" -ForegroundColor DarkYellow
            }
        } catch {}
    }
    function Set-DwordSoft { param([string]$Path,[string]$Name,[int64]$Value)
        try { Set-Dword $Path $Name $Value } catch { Write-Host "REG SKIP: $Path\$Name | $($_.Exception.Message)" -ForegroundColor DarkYellow }
    }
    function Set-StringSoft { param([string]$Path,[string]$Name,[string]$Value)
        try { Set-StringValue $Path $Name $Value } catch { Write-Host "REG SKIP: $Path\$Name | $($_.Exception.Message)" -ForegroundColor DarkYellow }
    }

    # ------------------------------------------------------------
    # Core Isolation / Memory Integrity + Microsoft Vulnerable Driver Blocklist OFF, but NOT locked.
    # Uses normal runtime values, removes policy/MDM locks, and keeps hypervisorlaunchtype AUTO
    # so Windows Security can still show the toggles instead of "managed by your administrator".
    # ------------------------------------------------------------
    Write-Host "Applying reversible Core Isolation / Memory Integrity + Vulnerable Driver Blocklist OFF state..." -ForegroundColor Cyan

    $deviceGuardPolicyKeys = @(
        'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DeviceGuard',
        'HKCU:\SOFTWARE\Policies\Microsoft\Windows\DeviceGuard',
        'HKLM:\SOFTWARE\Policies\Microsoft\Windows Defender Security Center\Device security',
        'HKLM:\SOFTWARE\Policies\Microsoft\Windows Defender Security Center\Device Security'
    )
    foreach ($p in $deviceGuardPolicyKeys) { Remove-RegKeySoft $p }

    $policyManagerPaths = @(
        'HKLM:\SOFTWARE\Microsoft\PolicyManager\current\device\DeviceGuard',
        'HKLM:\SOFTWARE\Microsoft\PolicyManager\current\device\VirtualizationBasedSecurity',
        'HKLM:\SOFTWARE\Microsoft\PolicyManager\default\DeviceGuard',
        'HKLM:\SOFTWARE\Microsoft\PolicyManager\default\VirtualizationBasedSecurity'
    )
    foreach ($p in $policyManagerPaths) {
        foreach ($n in @(
            'EnableVirtualizationBasedSecurity','RequirePlatformSecurityFeatures','HVCIMATRequired',
            'HypervisorEnforcedCodeIntegrity','LsaCfgFlags','ConfigureSystemGuardLaunch',
            'Locked','WasEnabledBy','ManagedByPolicy','DisableHypervisorEnforcedCodeIntegrity',
            'DisableCoreIsolation','DisableMemoryIntegrity','DisableLocalAdminMerge',
            'ConfigureKernelShadowStacksLaunch','KernelShadowStacks','VulnerableDriverBlocklistEnable'
        )) { Remove-RegValueSoft $p $n }
    }

    foreach ($cs in @('CurrentControlSet','ControlSet001','ControlSet002')) {
        if ($cs -ne 'CurrentControlSet' -and -not (Test-Path -LiteralPath "HKLM:\SYSTEM\$cs")) { continue }
        $dg = "HKLM:\SYSTEM\$cs\Control\DeviceGuard"
        $hvci = "$dg\Scenarios\HypervisorEnforcedCodeIntegrity"
        $kss = "$dg\Scenarios\KernelShadowStacks"
        $ci = "HKLM:\SYSTEM\$cs\Control\CI\Config"

        # Remove stale lock/managed flags first.
        foreach ($n in @('Locked','WasEnabledBy','ManagedByPolicy','DisableHypervisorEnforcedCodeIntegrity','DisableMemoryIntegrity','DisableCoreIsolation')) {
            Remove-RegValueSoft $hvci $n
            Remove-RegValueSoft $kss $n
        }
        foreach ($n in @('Locked','WasEnabledBy','ManagedByPolicy')) { Remove-RegValueSoft $ci $n }

        # Disable the features using the normal runtime values, not policy keys.
        Set-DwordSoft $dg 'EnableVirtualizationBasedSecurity' 0
        Set-DwordSoft $dg 'RequirePlatformSecurityFeatures' 0
        Set-DwordSoft $hvci 'Enabled' 0
        Set-DwordSoft $kss 'Enabled' 0
        Set-DwordSoft $ci 'VulnerableDriverBlocklistEnable' 0
    }

    Set-DwordSoft 'HKLM:\SYSTEM\CurrentControlSet\Control\Lsa' 'LsaCfgFlags' 0
    try { bcdedit /set hypervisorlaunchtype auto 2>$null | Out-Null; Write-Host "BCD: hypervisorlaunchtype kept AUTO so Windows Security toggles stay usable." -ForegroundColor Green } catch {}

    # ------------------------------------------------------------
    # Advanced gaming/performance registry values - no Defender touch.
    # ------------------------------------------------------------
    Write-Host "Applying advanced gaming/latency registry settings..." -ForegroundColor Cyan

    if (-not $inApplyAll) {
        Set-DwordSoft 'HKLM:\SYSTEM\CurrentControlSet\Control\PriorityControl' 'Win32PrioritySeparation' 42
    } else {
        Write-Host "Apply All mode: Win32PrioritySeparation is handled once by the latency step." -ForegroundColor DarkYellow
    }

    Set-DwordSoft 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Memory Management' 'LargeSystemCache' 0
    Set-DwordSoft 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Memory Management' 'DisablePagingExecutive' 1
    Set-DwordSoft 'HKLM:\SYSTEM\CurrentControlSet\Control\Power\PowerThrottling' 'PowerThrottlingOff' 1

    if (-not $inApplyAll) {
        Set-DwordSoft 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile' 'SystemResponsiveness' 10
        Set-DwordSoft 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile' 'NetworkThrottlingIndex' 0xFFFFFFFF
    } else {
        Write-Host "Apply All mode: SystemResponsiveness and NetworkThrottlingIndex are handled once by the latency step." -ForegroundColor DarkYellow
    }
    Set-DwordSoft 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile\Tasks\Games' 'GPU Priority' 8
    Set-DwordSoft 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile\Tasks\Games' 'Priority' 6
    Set-StringSoft 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile\Tasks\Games' 'Scheduling Category' 'High'
    Set-StringSoft 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile\Tasks\Games' 'SFIO Priority' 'High'

    if (-not $inApplyAll) {
        Set-DwordSoft 'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers' 'HwSchMode' 2
        Set-DwordSoft 'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers' 'TdrDelay' 10
    } else {
        Write-Host "Apply All mode: HAGS and TdrDelay are handled by graphics/latency steps." -ForegroundColor DarkYellow
    }
    Set-DwordSoft 'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers' 'TdrDdiDelay' 10
    if (-not $inApplyAll) {
        Set-DwordSoft 'HKLM:\SOFTWARE\Microsoft\Windows\Dwm' 'OverlayTestMode' 5
    } else {
        Write-Host "Apply All mode: MPO is handled once by the latency step." -ForegroundColor DarkYellow
    }

    if (-not $inApplyAll -and -not $inPersonalSettings) {
        Set-DwordSoft 'HKCU:\System\GameConfigStore' 'GameDVR_FSEBehaviorMode' 2
        Set-DwordSoft 'HKCU:\System\GameConfigStore' 'GameDVR_FSEBehavior' 2
        Set-DwordSoft 'HKCU:\System\GameConfigStore' 'GameDVR_HonorUserFSEBehaviorMode' 1
        Set-DwordSoft 'HKCU:\System\GameConfigStore' 'GameDVR_DXGIHonorFSEWindowsCompatible' 1
        Set-DwordSoft 'HKCU:\System\GameConfigStore' 'GameDVR_EFSEFeatureFlags' 0
        Set-DwordSoft 'HKCU:\System\GameConfigStore' 'GameDVR_HonorUserFSEBehaviorMode' 1
        Set-DwordSoft 'HKCU:\System\GameConfigStore' 'GameDVR_Enabled' 0
        Set-DwordSoft 'HKCU:\Software\Microsoft\Windows\CurrentVersion\GameDVR' 'AppCaptureEnabled' 0
        Set-DwordSoft 'HKCU:\Software\Microsoft\Windows\CurrentVersion\GameDVR' 'GameDVR_Enabled' 0
    } else {
        Write-Host "Bundled mode: GameDVR values are handled by the latency or Xbox/Game Bar step." -ForegroundColor DarkYellow
    }
    if (-not $inPersonalSettings) {
        Remove-RegValueSoft 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\GameDVR' 'AllowGameDVR'
        Remove-RegValueSoft 'HKCU:\SOFTWARE\Policies\Microsoft\Windows\GameDVR' 'AllowGameDVR'
    } else {
        Write-Host "Personal Settings mode: GameDVR policy cleanup is handled by the Xbox/Game Bar step." -ForegroundColor DarkYellow
    }

    if (-not $inApplyAll) {
        Set-DwordSoft 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Memory Management\PrefetchParameters' 'EnablePrefetcher' 3
        Set-DwordSoft 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Memory Management\PrefetchParameters' 'EnableSuperfetch' 3
        Set-DwordSoft 'HKLM:\SYSTEM\CurrentControlSet\Control\FileSystem' 'NtfsDisableLastAccessUpdate' 1
        Set-DwordSoft 'HKLM:\SYSTEM\CurrentControlSet\Control\FileSystem' 'LongPathsEnabled' 1
    } else {
        Write-Host "Apply All mode: Prefetch and file-system values are handled by latency/storage steps." -ForegroundColor DarkYellow
    }

    if (-not $inApplyAll -and -not $inPersonalSettings) {
        Set-StringSoft 'HKCU:\Control Panel\Mouse' 'MouseSpeed' '0'
        Set-StringSoft 'HKCU:\Control Panel\Mouse' 'MouseThreshold1' '0'
        Set-StringSoft 'HKCU:\Control Panel\Mouse' 'MouseThreshold2' '0'
    } else {
        Write-Host "Bundled mode: mouse acceleration values are handled by the Input/USB or final safety step." -ForegroundColor DarkYellow
    }
    Set-DwordSoft 'HKCU:\Control Panel\Desktop' 'MenuShowDelay' 0
    Set-DwordSoft 'HKCU:\Control Panel\Accessibility\AnimationEffects' 'AnimationEffects' 0

    if (-not $inApplyAll -and -not $inPersonalSettings) {
        try { powercfg -setacvalueindex SCHEME_CURRENT SUB_PROCESSOR PROCTHROTTLEMIN 5 | Out-Null } catch {}
        try { powercfg -setacvalueindex SCHEME_CURRENT SUB_PROCESSOR PROCTHROTTLEMAX 100 | Out-Null } catch {}
        try { powercfg -setactive SCHEME_CURRENT | Out-Null } catch {}
    } else {
        Write-Host "Bundled mode: CPU min/max power settings are handled by the TaC-_-9 Power Plan V2 step." -ForegroundColor DarkYellow
    }

    # Keep Core Isolation toggles usable after disabling MI/VBS.
    foreach ($p in @(
        'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DeviceGuard',
        'HKCU:\SOFTWARE\Policies\Microsoft\Windows\DeviceGuard'
    )) {
        foreach ($n in @('EnableVirtualizationBasedSecurity','HypervisorEnforcedCodeIntegrity','Locked','ManagedByPolicy','DisableMemoryIntegrity','DisableCoreIsolation')) { Remove-RegValueSoft $p $n }
    }

    Write-Host "Advanced registry settings applied. Reboot required for Memory Integrity/VBS, HAGS/MPO, and some latency settings." -ForegroundColor Green
    Write-Host "Memory Integrity/Core Isolation has been set OFF in a reversible way. The Settings toggle should remain available after reboot." -ForegroundColor Green
    Write-Host "No Defender hard locks were written." -ForegroundColor Green
} catch {
    Write-Host "SCRIPT ERROR:" -ForegroundColor Red
    Write-Host ($_ | Out-String) -ForegroundColor Red
    exit 1
} finally {
    Stop-TaC9Log
}
