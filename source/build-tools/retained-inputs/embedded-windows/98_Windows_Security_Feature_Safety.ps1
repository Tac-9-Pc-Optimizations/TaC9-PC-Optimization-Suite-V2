. "$PSScriptRoot\_Common.ps1"
Start-TaC9Log "98_Safe_Disable_Guard_No_Defender_Touch"
Assert-Admin

try {
    Write-Host "=== TaC9 Safe Disable Guard: no Defender touch ===" -ForegroundColor Cyan
    Write-Host "This guard keeps core Windows features reversible without changing Defender policies, Defender preferences, Defender services, or Defender scheduled tasks." -ForegroundColor Yellow

    function Ensure-RegPathSafe { param([string]$Path) try { if (-not (Test-Path -LiteralPath $Path)) { New-Item -Path $Path -Force | Out-Null } } catch {} }
    function Remove-RegValueSafe { param([string]$Path,[string]$Name) try { if (Test-Path -LiteralPath $Path) { Remove-ItemProperty -Path $Path -Name $Name -Force -ErrorAction SilentlyContinue; Write-Host "REMOVED HARD LOCK: $Path\$Name" -ForegroundColor DarkYellow } } catch {} }
    function Set-ServiceStartupSafe { param([string]$Name,[string]$Start)
        try {
            $svc = Get-Service -Name $Name -ErrorAction SilentlyContinue
            if (-not $svc) { return }
            $actual = $svc.Name
            $arg = switch -Regex ($Start) { '^disabled$' {'disabled'} '^auto$' {'auto'} '^delayed$' {'delayed-auto'} default {'demand'} }
            & sc.exe config $actual start= $arg 2>&1 | Out-Null
            Write-Host "SERVICE SAFE MODE: $actual -> $arg" -ForegroundColor DarkGreen
        } catch { Write-Host "SERVICE SKIP: $Name | $($_.Exception.Message)" -ForegroundColor DarkYellow }
    }
    function Set-ServiceFamilyStartupSafe { param([string]$Prefix,[int]$StartValue)
        try {
            Get-ChildItem 'HKLM:\SYSTEM\CurrentControlSet\Services' -ErrorAction SilentlyContinue |
                Where-Object { $_.PSChildName -like ($Prefix + '*') } |
                ForEach-Object { try { New-ItemProperty -Path $_.PSPath -Name 'Start' -Value $StartValue -PropertyType DWord -Force | Out-Null; Write-Host "SERVICE FAMILY SAFE MODE: $($_.PSChildName) Start=$StartValue" -ForegroundColor DarkGreen } catch {} }
        } catch {}
    }

    # Let Windows use the hypervisor again if the user chooses Memory Integrity / Core Isolation.
    # This does not enable Memory Integrity by itself.
    try { bcdedit /set hypervisorlaunchtype auto 2>$null | Out-Null; Write-Host "BCD: hypervisorlaunchtype set to auto so Core Isolation can be enabled later." -ForegroundColor Green } catch {}

    # Remove policy/MDM style locks for Device Guard/Core Isolation only. Defender policy keys are intentionally untouched here.
    $policyPaths = @(
        'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DeviceGuard',
        'HKLM:\SOFTWARE\Microsoft\PolicyManager\current\device\DeviceGuard',
        'HKLM:\SOFTWARE\Microsoft\PolicyManager\current\device\VirtualizationBasedSecurity'
    )
    $lockNames = @(
        'EnableVirtualizationBasedSecurity','RequirePlatformSecurityFeatures','HVCIMATRequired',
        'HypervisorEnforcedCodeIntegrity','LsaCfgFlags','ConfigureSystemGuardLaunch',
        'Locked','WasEnabledBy','ManagedByPolicy','DisableHypervisorEnforcedCodeIntegrity',
        'DisableCoreIsolation','DisableMemoryIntegrity','DisableLocalAdminMerge'
    )
    foreach ($p in $policyPaths) { foreach ($n in $lockNames) { Remove-RegValueSafe $p $n } }

    # Remove stale direct locks for Core Isolation while NOT forcing Memory Integrity ON.
    foreach ($p in @(
        'HKLM:\SYSTEM\CurrentControlSet\Control\DeviceGuard\Scenarios\HypervisorEnforcedCodeIntegrity',
        'HKLM:\SYSTEM\CurrentControlSet\Control\DeviceGuard\Scenarios\KernelShadowStacks',
        'HKLM:\SYSTEM\ControlSet001\Control\DeviceGuard\Scenarios\HypervisorEnforcedCodeIntegrity',
        'HKLM:\SYSTEM\ControlSet001\Control\DeviceGuard\Scenarios\KernelShadowStacks',
        'HKLM:\SYSTEM\ControlSet002\Control\DeviceGuard\Scenarios\HypervisorEnforcedCodeIntegrity',
        'HKLM:\SYSTEM\ControlSet002\Control\DeviceGuard\Scenarios\KernelShadowStacks'
    )) {
        foreach ($n in @('Locked','WasEnabledBy','ManagedByPolicy','DisableHypervisorEnforcedCodeIntegrity','DisableMemoryIntegrity','DisableCoreIsolation')) { Remove-RegValueSafe $p $n }
    }

    # Keep user-facing Windows/Store services reversible while preserving the
    # custom OS Windows Update policy. No Defender/Windows Security services are changed here.
    Set-ServiceStartupSafe 'AppXSvc' 'demand'
    Set-ServiceStartupSafe 'ClipSVC' 'demand'
    Set-ServiceStartupSafe 'InstallService' 'demand'
    Set-ServiceStartupSafe 'LicenseManager' 'demand'
    Set-ServiceStartupSafe 'BITS' 'demand'
    Set-ServiceStartupSafe 'TrustedInstaller' 'demand'
    Set-ServiceStartupSafe 'CryptSvc' 'auto'
    Set-ServiceStartupSafe 'msiserver' 'demand'
    Set-ServiceStartupSafe 'HvHost' 'demand'

    Set-ServiceStartupSafe 'WpnService' 'auto'
    Set-ServiceFamilyStartupSafe 'WpnUserService' 3

    foreach ($pair in @(
        @('Spooler','disabled'), @('WSearch','demand'), @('bthserv','demand'), @('camsvc','demand'),
        @('TokenBroker','demand'), @('StateRepository','demand'), @('FontCache','demand'), @('SysMain','demand')
    )) { Set-ServiceStartupSafe $pair[0] $pair[1] }

    Write-Host "Safe Disable Guard complete. Defender and the current Windows Update policy were not touched. Reboot once for Settings/Security UI to refresh." -ForegroundColor Green
} catch {
    Write-Host "SCRIPT ERROR:" -ForegroundColor Red
    Write-Host ($_ | Out-String) -ForegroundColor Red
    exit 1
} finally {
    Stop-TaC9Log
}
