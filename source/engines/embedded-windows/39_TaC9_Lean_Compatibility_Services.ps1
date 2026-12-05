. "$PSScriptRoot\_Common.ps1"
Start-TaC9Log "39_TaC9_Lean_Compatibility_Services"
Assert-Admin

$ErrorActionPreference = "Continue"

function Get-TaC9MatchingServiceNames {
    param([Parameter(Mandatory)][string]$BaseName)

    $names = New-Object System.Collections.Generic.List[string]
    $exact = Get-Service -Name $BaseName -ErrorAction SilentlyContinue
    if ($exact) { [void]$names.Add([string]$exact.Name) }

    Get-Service -Name "$BaseName`_*" -ErrorAction SilentlyContinue | ForEach-Object {
        if (-not $names.Contains([string]$_.Name)) { [void]$names.Add([string]$_.Name) }
    }

    return @($names)
}

function Set-TaC9ServicePolicy {
    param(
        [Parameter(Mandatory)][string]$BaseName,
        [Parameter(Mandatory)][ValidateSet('Disabled','Manual','Auto')][string]$Mode
    )

    $startValue = switch ($Mode) { 'Disabled' { 4 } 'Auto' { 2 } default { 3 } }
    $scMode = switch ($Mode) { 'Disabled' { 'disabled' } 'Auto' { 'auto' } default { 'demand' } }
    $registryTargets = New-Object System.Collections.Generic.List[string]
    $templatePath = "HKLM:\SYSTEM\CurrentControlSet\Services\$BaseName"
    if (Test-Path -LiteralPath $templatePath) { [void]$registryTargets.Add($templatePath) }

    $serviceNames = @(Get-TaC9MatchingServiceNames -BaseName $BaseName)
    foreach ($serviceName in $serviceNames) {
        $instancePath = "HKLM:\SYSTEM\CurrentControlSet\Services\$serviceName"
        if ((Test-Path -LiteralPath $instancePath) -and -not $registryTargets.Contains($instancePath)) {
            [void]$registryTargets.Add($instancePath)
        }
    }

    foreach ($registryPath in $registryTargets) {
        try {
            New-ItemProperty -LiteralPath $registryPath -Name Start -PropertyType DWord -Value $startValue -Force | Out-Null
        } catch {
            Write-Host "REGISTRY WARNING: $BaseName | $($_.Exception.Message)" -ForegroundColor Yellow
        }
    }

    foreach ($serviceName in $serviceNames) {
        try {
            & sc.exe config $serviceName start= $scMode | Out-Null
            if ($LASTEXITCODE -ne 0) { throw "sc.exe exit code $LASTEXITCODE" }
            Write-Host "SERVICE POLICY: $serviceName -> $Mode" -ForegroundColor Green
        } catch {
            Write-Host "SERVICE STARTUP WARNING: $serviceName | $($_.Exception.Message)" -ForegroundColor Yellow
        }

        if ($Mode -eq 'Disabled') {
            try { Stop-Service -Name $serviceName -Force -ErrorAction SilentlyContinue } catch {}
        }
    }

    if ($serviceNames.Count -eq 0 -and $registryTargets.Count -eq 0) {
        Write-Host "SERVICE NOT PRESENT: $BaseName" -ForegroundColor DarkYellow
    }
}

function Start-TaC9ServiceIfPresent {
    param([Parameter(Mandatory)][string]$BaseName)

    foreach ($serviceName in @(Get-TaC9MatchingServiceNames -BaseName $BaseName)) {
        try {
            $service = Get-Service -Name $serviceName -ErrorAction Stop
            if ($service.Status -ne 'Running') { Start-Service -Name $serviceName -ErrorAction Stop }
            Write-Host "SERVICE AVAILABLE: $serviceName" -ForegroundColor Green
        } catch {
            Write-Host "SERVICE START WARNING: $serviceName | $($_.Exception.Message)" -ForegroundColor Yellow
        }
    }
}

function Remove-TaC9WuMgrSystemDeny {
    param([string]$Name)

    $key = $null
    try {
        $rights = [Security.AccessControl.RegistryRights]::ReadPermissions -bor [Security.AccessControl.RegistryRights]::ChangePermissions
        $key = [Microsoft.Win32.Registry]::LocalMachine.OpenSubKey(
            "SYSTEM\CurrentControlSet\Services\$Name",
            [Microsoft.Win32.RegistryKeyPermissionCheck]::ReadWriteSubTree,
            $rights
        )
        if ($null -eq $key) { return }
        $acl = $key.GetAccessControl([Security.AccessControl.AccessControlSections]::Access)
        $rules = $acl.GetAccessRules($true, $false, [Security.Principal.SecurityIdentifier])
        $removed = 0
        foreach ($rule in @($rules)) {
            if ($rule.IdentityReference.Value -eq 'S-1-5-18' -and $rule.AccessControlType -eq [Security.AccessControl.AccessControlType]::Deny) {
                [void]$acl.RemoveAccessRuleSpecific($rule)
                $removed++
            }
        }
        if ($removed -gt 0) { $key.SetAccessControl($acl) }
        Write-Host "WUMGR ACL: $Name SYSTEM deny rules removed: $removed" -ForegroundColor Green
    } catch {
        Write-Host "WUMGR ACL WARNING: $Name | $($_.Exception.Message)" -ForegroundColor Yellow
    } finally {
        if ($null -ne $key) { $key.Dispose() }
    }
}

function Merge-TaC9HiddenWindowsUpdatePage {
    $path = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer'
    if (-not (Test-Path -LiteralPath $path)) { New-Item -Path $path -Force | Out-Null }
    $registryKey = Get-Item -LiteralPath $path -ErrorAction Stop
    try {
        $current = [string]$registryKey.GetValue('SettingsPageVisibility', $null, [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
    } finally {
        $registryKey.Close()
    }
    if ([string]::IsNullOrWhiteSpace($current)) {
        $updated = 'hide:windowsupdate'
    } elseif ($current.StartsWith('hide:', [StringComparison]::OrdinalIgnoreCase)) {
        $pages = New-Object System.Collections.Generic.List[string]
        foreach ($page in @($current.Substring(5) -split ';')) {
            $clean = ([string]$page).Trim()
            if ($clean -and -not $pages.Contains($clean)) { [void]$pages.Add($clean) }
        }
        if (-not $pages.Contains('windowsupdate')) { [void]$pages.Add('windowsupdate') }
        $updated = 'hide:' + ($pages.ToArray() -join ';')
    } elseif ($current.StartsWith('showonly:', [StringComparison]::OrdinalIgnoreCase)) {
        $pages = @($current.Substring(9) -split ';' | Where-Object { $_ -and $_ -ne 'windowsupdate' })
        $updated = if ($pages.Count -gt 0) { 'showonly:' + ($pages -join ';') } else { 'hide:windowsupdate' }
    } else {
        $updated = 'hide:windowsupdate'
    }
    New-ItemProperty -LiteralPath $path -Name 'SettingsPageVisibility' -PropertyType String -Value $updated -Force | Out-Null
}

try {
    Write-Host "=== TaC9 Lean Compatibility Services ===" -ForegroundColor Cyan
    Write-Host "Reducing background service activity while preserving Wi-Fi, RustDesk, Xbox, Store, notifications, USB phones, cameras, capture cards, audio, and streaming." -ForegroundColor Yellow

    $adobeMode = ($env:TAC9_ADOBE_COMPATIBILITY_MODE -eq '1')
    if ($adobeMode) {
        Write-Host 'Adobe/content mode selected: font, audio, installer, removable-media, diagnostics, and application inventory dependencies will remain available.' -ForegroundColor Cyan
    }

    # Only services with no Store, identity, networking, or sign-in role are
    # disabled automatically. Everything else remains available on demand.
    $disabledServices = if ($adobeMode) { @('TrkWks') } else { @('TrkWks','InventorySvc') }

    $manualServices = @(
        'BITS',
        'wuauserv',
        'WaaSMedicSvc',
        'DoSvc',
        'InstallService',
        'ClipSVC',
        'AppXSvc',
        'LicenseManager',
        'CDPSvc',
        'CDPUserSvc',
        'TrustedInstaller',
        'msiserver',
        'NgcSvc',
        'NgcCtnrSvc',
        'KeyIso',
        'VaultSvc',
        'TokenBroker',
        'wlidsvc',
        'NaturalAuthentication',
        'WbioSrvc',
        'cloudidsvc',
        'NcbService',
        'CredentialEnrollmentManagerUserSvc',
        'netprofm',
        'NcdAutoSetup',
        'Netman',
        'WinHttpAutoProxySvc',
        'EapHost',
        'WdiServiceHost',
        'WdiSystemHost',
        'diagsvc',
        'LanmanServer',
        'PhoneSvc',
        'OneSyncSvc',
        'UserDataSvc',
        'UnistoreSvc',
        'PimIndexMaintenanceSvc',
        'MessagingService',
        'WpnUserService',
        'TermService',
        'UmRdpService',
        'SessionEnv',
        'WinRM',
        'Wecsvc',
        'SCardSvr',
        'ScDeviceEnum',
        'SCPolicySvc',
        'CertPropSvc',
        'WMPNetworkSvc',
        'WebClient',
        'seclogon',
        'MSDTC',
        'KtmRm',
        'cbdhsvc',
        'StiSvc',
        'WiaRpc',
        'WPDBusEnum',
        'FontCache3.0.0.0',
        'PcaSvc'
    )

    if ($adobeMode) {
        $manualServices += @('InventorySvc','Spooler')
    }

    $automaticServices = @(
        'UsoSvc',
        'BFE',
        'CryptSvc',
        'Dhcp',
        'Dnscache',
        'NlaSvc',
        'nsi',
        'Wcmsvc',
        'WlanSvc',
        'LanmanWorkstation',
        'iphlpsvc',
        'UserManager',
        'ProfSvc',
        'StateRepository',
        'BrokerInfrastructure',
        'CoreMessagingRegistrar',
        'SystemEventsBroker',
        'ShellHWDetection',
        'DPS',
        'WpnService',
        'FontCache',
        'Audiosrv',
        'AudioEndpointBuilder',
        'EventSystem',
        'Schedule',
        'Winmgmt'
    )

    try {
        $windowsUpdatePolicy = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate'
        $automaticUpdatePolicy = Join-Path $windowsUpdatePolicy 'AU'
        if (-not (Test-Path -LiteralPath $automaticUpdatePolicy)) { New-Item -Path $automaticUpdatePolicy -Force | Out-Null }
        foreach ($entry in @(
            @{ Path=$windowsUpdatePolicy; Name='SetDisableUXWUAccess' },
            @{ Path=$windowsUpdatePolicy; Name='DisableWindowsUpdateAccess' },
            @{ Path=$windowsUpdatePolicy; Name='DoNotConnectToWindowsUpdateInternetLocations' },
            @{ Path=$windowsUpdatePolicy; Name='WUServer' },
            @{ Path=$windowsUpdatePolicy; Name='WUStatusServer' },
            @{ Path=$windowsUpdatePolicy; Name='UpdateServiceUrlAlternate' },
            @{ Path=$automaticUpdatePolicy; Name='UseWUServer' },
            @{ Path=$automaticUpdatePolicy; Name='AUOptions' }
        )) {
            Remove-ItemProperty -LiteralPath $entry.Path -Name $entry.Name -Force -ErrorAction SilentlyContinue
        }
        New-ItemProperty -Path $automaticUpdatePolicy -Name 'NoAutoUpdate' -PropertyType DWord -Value 1 -Force | Out-Null
        Merge-TaC9HiddenWindowsUpdatePage
        Remove-TaC9WuMgrSystemDeny -Name 'UsoSvc'
        Remove-TaC9WuMgrSystemDeny -Name 'WaaSMedicSvc'
        Write-Host 'WINDOWS UPDATE POLICY: automatic updates disabled, Settings page hidden, Xanatos WuMgr servicing API preserved.' -ForegroundColor Green
    } catch {
        Write-Host "WINDOWS UPDATE POLICY WARNING: $($_.Exception.Message)" -ForegroundColor Yellow
    }

    foreach ($serviceName in $disabledServices) {
        Set-TaC9ServicePolicy -BaseName $serviceName -Mode Disabled
    }
    foreach ($serviceName in $manualServices) {
        Set-TaC9ServicePolicy -BaseName $serviceName -Mode Manual
    }
    foreach ($serviceName in $automaticServices) {
        Set-TaC9ServicePolicy -BaseName $serviceName -Mode Auto
    }

    # Older TaC9 builds disabled this task as telemetry. Windows also uses it
    # while provisioning account and Windows Hello/PIN experiences.
    try {
        $cloudTask = Get-ScheduledTask -TaskPath '\Microsoft\Windows\CloudExperienceHost\' -TaskName 'CreateObjectTask' -ErrorAction SilentlyContinue
        if ($cloudTask) {
            Enable-ScheduledTask -TaskPath '\Microsoft\Windows\CloudExperienceHost\' -TaskName 'CreateObjectTask' -ErrorAction Stop | Out-Null
            Write-Host 'TASK ENABLED: CloudExperienceHost CreateObjectTask' -ForegroundColor Green
        }
    } catch {
        Write-Host "WINDOWS HELLO TASK WARNING: $($_.Exception.Message)" -ForegroundColor Yellow
    }

    # Undo only the destructive full-IPv6 state used by older Personal
    # Settings builds. Preserve the supported Prefer IPv4 value (32).
    try {
        $tcpip6Path = 'HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip6\Parameters'
        $disabledComponents = Get-ItemPropertyValue -LiteralPath $tcpip6Path -Name 'DisabledComponents' -ErrorAction SilentlyContinue
        if ($null -ne $disabledComponents -and [uint32]$disabledComponents -eq [uint32]255) {
            Remove-ItemProperty -LiteralPath $tcpip6Path -Name 'DisabledComponents' -Force -ErrorAction Stop
            Write-Host 'NETWORK REPAIRED: destructive full-IPv6 disable policy removed.' -ForegroundColor Green
        }
        Get-NetAdapterBinding -ComponentID ms_tcpip6 -ErrorAction SilentlyContinue | Where-Object { -not $_.Enabled } | ForEach-Object {
            Enable-NetAdapterBinding -Name $_.Name -ComponentID ms_tcpip6 -ErrorAction SilentlyContinue | Out-Null
        }
        Write-Host 'NETWORK VERIFIED: IPv6 adapter bindings are available.' -ForegroundColor Green
    } catch {
        Write-Host "IPV6 COMPATIBILITY WARNING: $($_.Exception.Message)" -ForegroundColor Yellow
    }

    # Remove the old global Store/background-app block. Individual Windows
    # privacy settings remain controllable without disabling the app platform.
    try {
        $backgroundPath = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\BackgroundAccessApplications'
        Remove-ItemProperty -LiteralPath $backgroundPath -Name 'GlobalUserDisabled' -Force -ErrorAction SilentlyContinue
        Write-Host 'STORE COMPATIBILITY: global background-app block removed.' -ForegroundColor Green
    } catch {
        Write-Host "STORE BACKGROUND WARNING: $($_.Exception.Message)" -ForegroundColor Yellow
    }

    foreach ($serviceName in @('BFE','Dhcp','Dnscache','NlaSvc','nsi','Wcmsvc','WlanSvc','CryptSvc','UserManager','ProfSvc','StateRepository','BrokerInfrastructure','FontCache','Audiosrv','AudioEndpointBuilder','EventSystem','Schedule','Winmgmt')) {
        Start-TaC9ServiceIfPresent -BaseName $serviceName
    }

    Write-Host "TaC9 compatibility-safe service policy applied. A restart is recommended." -ForegroundColor Green
} catch {
    Write-Host "TaC9 lean compatibility service policy failed: $($_.Exception.Message)" -ForegroundColor Red
} finally {
    Stop-TaC9Log
}
