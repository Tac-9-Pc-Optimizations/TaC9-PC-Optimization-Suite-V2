. "$PSScriptRoot\_Common.ps1"
Start-TaC9Log "97_Core_Isolation_Full_Unlock_No_Defender_Touch"
Assert-Admin

try {
    Write-Host "=== TaC9 Core Isolation / Memory Integrity FULL UNLOCK ===" -ForegroundColor Cyan
    Write-Host "This enables Core Isolation prerequisites without changing Defender policies, Defender preferences, Defender services, or Defender scheduled tasks." -ForegroundColor Yellow

    function Ensure-RegPathSafe { param([string]$Path) try { if (-not (Test-Path -LiteralPath $Path)) { New-Item -Path $Path -Force | Out-Null } } catch {} }
    function Remove-RegValueSafe { param([string]$Path,[string]$Name) try { if (Test-Path -LiteralPath $Path) { Remove-ItemProperty -Path $Path -Name $Name -Force -ErrorAction SilentlyContinue; Write-Host "REMOVED LOCK: $Path\$Name" -ForegroundColor DarkYellow } } catch {} }
    function Set-RegDwordSafe { param([string]$Path,[string]$Name,[int]$Value) try { Ensure-RegPathSafe $Path; New-ItemProperty -Path $Path -Name $Name -Value $Value -PropertyType DWord -Force | Out-Null; Write-Host "REG DWORD: $Path\$Name = $Value" -ForegroundColor DarkGreen } catch { Write-Host "REG SKIP: $Path\$Name | $($_.Exception.Message)" -ForegroundColor DarkYellow } }
    function Set-ServiceStartupSafe { param([string]$Name,[string]$Start)
        try { $svc = Get-Service -Name $Name -ErrorAction SilentlyContinue; if (-not $svc) { return }; $arg = switch -Regex ($Start) { 'auto' {'auto'} 'delayed' {'delayed-auto'} default {'demand'} }; & sc.exe config $svc.Name start= $arg | Out-Null; Write-Host "SERVICE USABLE: $($svc.Name) -> $arg" -ForegroundColor DarkGreen } catch { Write-Host "SERVICE SKIP: $Name | $($_.Exception.Message)" -ForegroundColor DarkYellow }
    }

    try { bcdedit /set hypervisorlaunchtype auto 2>$null | Out-Null; Write-Host "BCD: hypervisorlaunchtype auto" -ForegroundColor Green } catch {}
    foreach ($val in @('nointegritychecks','testsigning','loadoptions','disableelamdrivers')) {
        try { bcdedit /deletevalue $val 2>$null | Out-Null; Write-Host "BCD: removed $val if it existed" -ForegroundColor DarkGreen } catch {}
    }

    $policyPaths = @(
        'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DeviceGuard',
        'HKLM:\SOFTWARE\Microsoft\PolicyManager\current\device\DeviceGuard',
        'HKLM:\SOFTWARE\Microsoft\PolicyManager\current\device\VirtualizationBasedSecurity'
    )
    $lockNames = @(
        'EnableVirtualizationBasedSecurity','RequirePlatformSecurityFeatures','HVCIMATRequired','HypervisorEnforcedCodeIntegrity',
        'LsaCfgFlags','ConfigureSystemGuardLaunch','Locked','WasEnabledBy','ManagedByPolicy','DisableHypervisorEnforcedCodeIntegrity',
        'DisableCoreIsolation','DisableMemoryIntegrity','DisableLocalAdminMerge','ConfigureKernelShadowStacksLaunch','KernelShadowStacks'
    )
    foreach ($p in $policyPaths) { foreach ($n in $lockNames) { Remove-RegValueSafe $p $n } }

    # Store/servicing support only. Defender services are intentionally untouched.
    Set-ServiceStartupSafe 'HvHost' 'demand'
    Set-ServiceStartupSafe 'vmcompute' 'demand'
    Set-ServiceStartupSafe 'AppXSvc' 'demand'
    Set-ServiceStartupSafe 'ClipSVC' 'demand'
    Set-ServiceStartupSafe 'InstallService' 'demand'
    Set-ServiceStartupSafe 'TrustedInstaller' 'demand'
    Set-ServiceStartupSafe 'CryptSvc' 'auto'

    # Turn ON the prerequisite Windows needs before Kernel-mode Hardware-enforced Stack Protection is available.
    Set-RegDwordSafe 'HKLM:\SYSTEM\CurrentControlSet\Control\DeviceGuard' 'EnableVirtualizationBasedSecurity' 1
    Set-RegDwordSafe 'HKLM:\SYSTEM\CurrentControlSet\Control\DeviceGuard' 'RequirePlatformSecurityFeatures' 1
    Set-RegDwordSafe 'HKLM:\SYSTEM\CurrentControlSet\Control\DeviceGuard\Scenarios\HypervisorEnforcedCodeIntegrity' 'Enabled' 1
    Remove-RegValueSafe 'HKLM:\SYSTEM\CurrentControlSet\Control\DeviceGuard\Scenarios\HypervisorEnforcedCodeIntegrity' 'Locked'
    Remove-RegValueSafe 'HKLM:\SYSTEM\CurrentControlSet\Control\DeviceGuard\Scenarios\HypervisorEnforcedCodeIntegrity' 'WasEnabledBy'
    Set-RegDwordSafe 'HKLM:\SYSTEM\CurrentControlSet\Control\CI\Config' 'VulnerableDriverBlocklistEnable' 1

    Set-RegDwordSafe 'HKLM:\SYSTEM\CurrentControlSet\Control\DeviceGuard\Scenarios\KernelShadowStacks' 'Enabled' 1
    Remove-RegValueSafe 'HKLM:\SYSTEM\CurrentControlSet\Control\DeviceGuard\Scenarios\KernelShadowStacks' 'Locked'
    Remove-RegValueSafe 'HKLM:\SYSTEM\CurrentControlSet\Control\DeviceGuard\Scenarios\KernelShadowStacks' 'WasEnabledBy'

    foreach ($cs in @('ControlSet001','ControlSet002')) {
        $base = "HKLM:\SYSTEM\$cs\Control\DeviceGuard"
        if (Test-Path -LiteralPath "HKLM:\SYSTEM\$cs") {
            Set-RegDwordSafe $base 'EnableVirtualizationBasedSecurity' 1
            Set-RegDwordSafe $base 'RequirePlatformSecurityFeatures' 1
            Set-RegDwordSafe "$base\Scenarios\HypervisorEnforcedCodeIntegrity" 'Enabled' 1
            Remove-RegValueSafe "$base\Scenarios\HypervisorEnforcedCodeIntegrity" 'Locked'
            Set-RegDwordSafe "$base\Scenarios\KernelShadowStacks" 'Enabled' 1
            Remove-RegValueSafe "$base\Scenarios\KernelShadowStacks" 'Locked'
        }
    }

    try { gpupdate /target:computer /force | Out-Null } catch {}

    Write-Host "FULL UNLOCK applied. Defender was not touched. RESTART THE PC before checking Core Isolation again." -ForegroundColor Green
    Write-Host "If Memory Integrity still refuses to turn on after reboot, the remaining cause is usually an incompatible driver." -ForegroundColor Yellow
} catch {
    Write-Host "SCRIPT ERROR:" -ForegroundColor Red
    Write-Host ($_ | Out-String) -ForegroundColor Red
    exit 1
} finally {
    Stop-TaC9Log
}
