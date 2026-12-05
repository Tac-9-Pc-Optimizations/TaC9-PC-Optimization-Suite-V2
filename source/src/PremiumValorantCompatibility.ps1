# Shared by the Suite's Personal Settings branch and the clean security ISO.
# Loading this file defines policy only; it never changes the running OS.
function Test-TaC9SecurityEdition {
    try {
        return ((Get-ItemPropertyValue -LiteralPath 'HKLM:\SOFTWARE\TaC9\OS' -Name SecurityEdition -ErrorAction Stop) -eq 1)
    } catch { return $false }
}

function Resolve-TaC9ValorantChoice {
    param([object]$Request, [bool]$SecurityEdition, [switch]$AllowProfileSelection)
    # Suite profile pickers supply an explicit choice. Other security-ISO callers
    # retain their original compatible-only default unless they opt into selection.
    if ($SecurityEdition -and -not $AllowProfileSelection) { return $true }
    if ($null -eq $Request -or $Request.PSObject.Properties.Name -notcontains 'valorant' -or $Request.valorant -isnot [bool]) {
        throw 'Choose Yes or No for Do you play VALORANT? before applying Personal Settings.'
    }
    return [bool]$Request.valorant
}

function Get-TaC9ValorantServicePolicy {
    # Existing Automatic/Manual/trigger configuration is preserved. These are
    # recovery fallbacks only for installed services currently set to Disabled.
    $automatic = @('BFE','mpssvc','WinDefend','wscsvc','EventLog','Winmgmt','RpcSs','RpcEptMapper',
        'DcomLaunch','CryptSvc','Schedule','Power','ProfSvc','UserManager','SamSs','LSM',
        'Dhcp','Dnscache','nsi','NlaSvc','Wcmsvc','WlanSvc','LanmanWorkstation',
        'AudioEndpointBuilder','Audiosrv','FontCache','UsoSvc','DoSvc')
    $manual = @('WdNisSvc','SecurityHealthService','TBS','KeyIso','VaultSvc','Appinfo',
        'BITS','wuauserv','WaaSMedicSvc','TrustedInstaller','msiserver',
        'AppXSvc','ClipSVC','InstallService','LicenseManager','AppReadiness',
        'PlugPlay','DeviceInstall','DsmSvc','DeviceAssociationService','DeviceSetupManager',
        'hidserv','BthServ','BluetoothUserService','WFDSConMgrSvc','EapHost','Netman','netprofm',
        'NcdAutoSetup','iphlpsvc','WinHttpAutoProxySvc','W32Time','PcaSvc','InventorySvc',
        'GameInputSvc','GameInputRedistService','GamingServices','GamingServicesNet',
        'XblAuthManager','XblGameSave','XboxNetApiSvc','XboxGipSvc','TokenBroker','wlidsvc')
    foreach ($name in $automatic) { [pscustomobject]@{Name=$name;RecoveryStart='Automatic'} }
    foreach ($name in $manual) { [pscustomobject]@{Name=$name;RecoveryStart='Manual'} }
    # Riot owns vgc/vgk startup policy, including its optional on-demand mode.
    # Never invent, disable, stop, or change the boot type of an anti-cheat driver.
}

function Get-TaC9ValorantOptimizationServiceNames {
    # Reviewed Windows entries from the existing TaC9 profile. An allowlist keeps
    # a future vendor, security, or anti-cheat entry out of this path by default.
    @('Themes','TrkWks','AppVClient','AssignedAccessManagerSvc','DiagTrack','DialogBlockingService',
      'DusmSvc','lfsvc','NetTcpPortSharing','RemoteRegistry','SensrSvc','shpamsvc','SysMain',
      'tzautoupdate','UevAgentService','wercplsupport','WerSvc','WSAIFabricSvc','WSearch',
      'AarSvc','ADPSvc','ALG','autotimesvc','AxInstSV','BcastDVRUserService','CloudBackupRestoreSvc',
      'COMSysApp','dcsvc','defragsvc','diagsvc','DsSvc','embeddedmode','LxpSvc','MapsBroker',
      'McmSvc','P9RdrService','PeerDistSvc','perceptionsimulation','PerfHost','pla','PushToInstall',
      'QWAVE','refsdedupsvc','RetailDemo','RpcLocator','SEMgrSvc','SensorDataService','SensorService',
      'SmsRouter','SNMPTrap','svsvc','TapiSrv','TieringEngineService','TroubleshootingSvc',
      'UdkUserSvc','WalletService','WarpJITSvc','wisvc','wlpasvc','WManSvc','wmiApSrv','WpcMonSvc','wuqisvc')
}

function Get-TaC9ValorantOptimizationServices {
    param([object[]]$SelectedServices)
    $allowed = @(Get-TaC9ValorantOptimizationServiceNames)
    $protected = @((Get-TaC9ValorantServicePolicy).Name) + @('vgc','vgk')
    $seen = @{}
    foreach ($entry in @($SelectedServices)) {
        if ($null -eq $entry) { continue }
        $name = [string]$entry.Name
        $base = $name -replace '_[0-9a-fA-F]+$',''
        if ($allowed -notcontains $base -or $protected -contains $base -or $seen.ContainsKey($name)) { continue }
        if ([string]$entry.StartMode -notin @('Auto','Automatic','Manual','Disabled')) { throw ('Invalid service target: ' + $name) }
        $seen[$name] = $true
        # Preserve an on-demand service's current running state. Only explicit
        # Disabled/Automatic targets request stop/start through the bounded runner.
        $state = if ([string]$entry.StartMode -eq 'Manual') { 'Any' } else { [string]$entry.State }
        [pscustomobject]@{Name=$name;DisplayName=[string]$entry.DisplayName;StartMode=[string]$entry.StartMode;State=$state}
    }
    if (-not $seen.ContainsKey('WSearch')) {
        [pscustomobject]@{Name='WSearch';DisplayName='Windows Search';StartMode='Auto';State='Running'}
    }
}

function Assert-TaC9ValorantRunProfiles {
    param([string]$ServicesPath,[string]$AdvancedPath,[string]$ScriptStepsPath,[bool]$Adobe)
    # The retained general loader permits empty/malformed files. This path must
    # stop instead of silently skipping all settings and proceeding to DISM.
    $profiles = @{}
    foreach ($entry in @(@{Key='services';Path=$ServicesPath},@{Key='advanced';Path=$AdvancedPath},@{Key='scripts';Path=$ScriptStepsPath})) {
        $raw = Get-Content -LiteralPath $entry.Path -Raw -ErrorAction Stop
        if ([string]::IsNullOrWhiteSpace($raw)) { throw ('Missing VALORANT ' + $entry.Key + ' profile contents.') }
        $decoded = ConvertFrom-Json -InputObject $raw -ErrorAction Stop
        $profiles[$entry.Key] = @($decoded | ForEach-Object { $_ })
    }
    $services = @($profiles.services)
    if ($services.Count -lt 1 -or @($services | Where-Object Name -eq 'WSearch').Count -ne 1) { throw 'VALORANT service profile is incomplete.' }
    $allowed = @(Get-TaC9ValorantOptimizationServiceNames)
    foreach ($service in $services) {
        if ($allowed -notcontains ([string]$service.Name -replace '_[0-9a-fA-F]+$','') -or
            [string]$service.StartMode -notin @('Auto','Automatic','Manual','Disabled') -or
            [string]$service.State -notin @('Running','Stopped','Any')) { throw 'VALORANT service profile contains an unreviewed target.' }
    }
    $advancedIds = @('DISABLE_INTERRUPT_STEERING','THREADED_DPC','IO_LATENCY_CAP','IO_PAGE_LOCK_LIMIT','QUEUED_PRESENT_LIMIT')
    $actualIds = @($profiles.advanced | ForEach-Object { [string]$_.Id })
    if ((($actualIds | Sort-Object) -join '|') -ne (($advancedIds | Sort-Object) -join '|')) { throw 'VALORANT advanced profile is incomplete or contains an unreviewed target.' }
    $expected = @((Get-TaC9ValorantScriptSteps -Adobe $Adobe).Script)
    $actual = @($profiles.scripts | ForEach-Object { [string]$_.Script })
    if (($expected -join '|') -ne ($actual -join '|')) { throw 'VALORANT settings profile is incomplete or has changed.' }
}

function Get-TaC9ValorantScriptSteps {
    param([bool]$Adobe)
    @(
        [pscustomobject]@{Name='TaC-_-9 Power Plan V2';Script='07_Power_Plan_CPU_Responsiveness.ps1'},
        [pscustomobject]@{Name='Fullscreen Optimizations and Latency Settings';Script='04_Latency_FSO_MPO_BCD.ps1'},
        [pscustomobject]@{Name='Telemetry Preferences';Script='02_Disable_Telemetry.ps1'},
        [pscustomobject]@{Name='Custom Performance Visual Effects';Script='13_Adjust_For_Best_Performance.ps1'},
        [pscustomobject]@{Name='Game Bar Capture and Overlay Settings';Script='16_Disable_Xbox_Game_Bar.ps1'},
        [pscustomobject]@{Name='Widgets, Copilot and Windows AI';Script='23_Widgets_Copilot_Windows_AI_Remove.ps1'},
        [pscustomobject]@{Name='Microsoft Edge Preferences';Script='24_Microsoft_Edge_Debloat.ps1'},
        [pscustomobject]@{Name='File Explorer Performance Layout';Script='25_File_Explorer_Performance_Layout.ps1'},
        [pscustomobject]@{Name='MSIX x64 Framework Compatibility';Script='41_TaC9_MSIX_Framework_Repair.ps1'}
    )
    if ($Adobe) { [pscustomobject]@{Name='Microsoft Runtime Compatibility';Script='42_TaC9_Adobe_Content_Compatibility.ps1'} }
    [pscustomobject]@{Name='Start and Search Suggestion Protection';Script='44_TaC9_Start_Search_Suggestion_Protection.ps1'}
    [pscustomobject]@{Name='Mouse/USB/HID Safety Restore';Script='99_Final_Mouse_USB_HID_Safety_Restore.ps1'}
}

function Get-TaC9ValorantScriptHashes {
    # Re-audit these scripts before accepting an updated embedded payload.
    return @{
        '_Common.ps1'='C96C7562FCD6D21C5ABC7DEB49A2AE97C0C5BC272AED788F9910FBF82922EAFC'
        '02_Disable_Telemetry.ps1'='A3F661E13C4958FF47A7EE564A7CDB08382F570A88BF607F6DC0F499FC02D0C4'
        '04_Latency_FSO_MPO_BCD.ps1'='C92FC83739E91C4C99C209040F77D3BE4CCE1C02846774A7CA186A796D94D637'
        '07_Power_Plan_CPU_Responsiveness.ps1'='94236313D5E1EB9A4909F27F46C57380F0264D32E3EAFAC1F766F227DC18722A'
        '13_Adjust_For_Best_Performance.ps1'='113D87C2A613A712AD254BD1A2C76572C2BC55489DF1AEDCB663BD9CC3E00715'
        '16_Disable_Xbox_Game_Bar.ps1'='44D8FDF5206594251DBADB985F50C4383D03FD81C9BA203AE8E5BCAE6D70394C'
        '23_Widgets_Copilot_Windows_AI_Remove.ps1'='645498E265784A609515C0F7A4D62C37754B8D5DA929874F4CE2EAFE36FE13AE'
        '24_Microsoft_Edge_Debloat.ps1'='A4969AA710AB97D3370CE0FF858315B06306909A80D78AC5616C629D83D582EA'
        '25_File_Explorer_Performance_Layout.ps1'='50E5FCF8BE980F514545DF97328F4836F913D099A449E9EA1516553D32739D3F'
        '40_TaC9_Personal_Settings_Snapshot.ps1'='E6E78381551D98A7C644DECF01B92772147A2F7139AF2FD27F26F57D3C09090F'
        '41_TaC9_MSIX_Framework_Repair.ps1'='FB6E1AA525B8EF0C27507A6D6C7A9D8FE8D1F51E2B1E3EE661FF9265B7203153'
        '42_TaC9_Adobe_Content_Compatibility.ps1'='012BFC692177C74A0AEB4E447AC800113D5E5037D225EACA571D2464EFE32407'
        '44_TaC9_Start_Search_Suggestion_Protection.ps1'='51C02BB53169F89737B548EE24785B53976C6AFD052EE0E216864A9FB43E7898'
        '99_Final_Mouse_USB_HID_Safety_Restore.ps1'='8BDC99C3076CE2C271D0733379149ABB7C6FE5764BE9E3581C704717AD2937C7'
    }
}

function Assert-TaC9ValorantScripts {
    param([string]$ScriptsDirectory)
    foreach ($entry in (Get-TaC9ValorantScriptHashes).GetEnumerator()) {
        $hash = Get-FileHash -LiteralPath (Join-Path $ScriptsDirectory $entry.Key) -Algorithm SHA256 -ErrorAction Stop
        if ($hash.Hash -ne $entry.Value) { throw ('The VALORANT profile requires a reviewed script version: ' + $entry.Key) }
    }
}

function Get-TaC9VisibleUpdatePages {
    param([string]$Value)
    if ($Value.StartsWith('hide:',[StringComparison]::OrdinalIgnoreCase)) {
        $pages = @($Value.Substring(5) -split ';' | Where-Object { $_ -and $_ -notmatch '^(windowsupdate.*|windowsdefender|deviceencryption)$' })
        if ($pages.Count) { return 'hide:' + ($pages -join ';') }
        return ''
    }
    if ($Value.StartsWith('showonly:',[StringComparison]::OrdinalIgnoreCase)) {
        $pages = @($Value.Substring(9) -split ';' | Where-Object { $_ })
        return 'showonly:' + ((@($pages) + @('windowsupdate','windowsupdate-options','windowsupdate-history','windowsdefender') | Select-Object -Unique) -join ';')
    }
    return $Value
}

function Invoke-TaC9ValorantBaseline {
    # Called only AFTER the existing, validated Personal Settings snapshot.
    $failures = New-Object 'Collections.Generic.List[string]'
    foreach ($entry in @(Get-TaC9ValorantServicePolicy)) {
        $services = @(Get-Service -Name $entry.Name,($entry.Name + '_*') -ErrorAction SilentlyContinue)
        foreach ($service in $services) {
            try {
                if ([string]$service.StartType -ne 'Disabled') { continue }
                Set-Service -Name $service.Name -StartupType $entry.RecoveryStart -ErrorAction Stop
                $check = Get-Service -Name $service.Name -ErrorAction Stop
                if ([string]$check.StartType -eq 'Disabled') { throw 'Service remains disabled after read-back.' }
                Write-Host ('COMPATIBILITY: Re-enabled ' + $service.Name + ' as ' + $entry.RecoveryStart + '; restart required.')
            } catch { $failures.Add($service.Name + ': ' + $_.Exception.Message) }
        }
    }
    # Do not remove an organization's WSUS/MDM policy. The clean TaC9 edition
    # starts unmanaged; managed PCs need their administrator to resolve blocks.
    $wu = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate'
    $managed = $true
    try {
        $computer = Get-CimInstance -ClassName Win32_ComputerSystem -ErrorAction Stop
        $wsus = Get-ItemProperty -LiteralPath ($wu + '\AU') -ErrorAction SilentlyContinue
        $enrollment = @(Get-ChildItem -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Provisioning\OMADM\Accounts' -ErrorAction SilentlyContinue)
        $managed = [bool]$computer.PartOfDomain -or ($wsus -and $wsus.UseWUServer -eq 1) -or ($enrollment.Count -gt 0)
    } catch { $failures.Add('Management state could not be verified; update policies were left unchanged.') }
    if (-not $managed) {
        foreach ($rule in @(
            @{Path=($wu + '\AU');Name='NoAutoUpdate'},
            @{Path=$wu;Name='DisableWindowsUpdateAccess'},
            @{Path=$wu;Name='SetDisableUXWUAccess'},
            @{Path=$wu;Name='DoNotConnectToWindowsUpdateInternetLocations'}
        )) {
            try {
                $item = Get-ItemProperty -LiteralPath $rule.Path -ErrorAction SilentlyContinue
                if ($item -and $item.PSObject.Properties.Name -contains $rule.Name -and $item.($rule.Name) -eq 1) {
                    Remove-ItemProperty -LiteralPath $rule.Path -Name $rule.Name -ErrorAction Stop
                    $after = Get-ItemProperty -LiteralPath $rule.Path -ErrorAction Stop
                    if ($after.PSObject.Properties.Name -contains $rule.Name) { throw 'Policy removal did not verify.' }
                }
            } catch { $failures.Add($rule.Name + ': ' + $_.Exception.Message) }
        }
        $path = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer'
        try {
            $item = Get-ItemProperty -LiteralPath $path -ErrorAction SilentlyContinue
            if ($item -and $item.PSObject.Properties.Name -contains 'SettingsPageVisibility') {
                $updated = Get-TaC9VisibleUpdatePages ([string]$item.SettingsPageVisibility)
                if ($updated -ne [string]$item.SettingsPageVisibility) {
                    if ($updated) { Set-ItemProperty -LiteralPath $path -Name SettingsPageVisibility -Value $updated -ErrorAction Stop }
                    else { Remove-ItemProperty -LiteralPath $path -Name SettingsPageVisibility -ErrorAction Stop }
                }
            }
        } catch { $failures.Add('Windows Settings visibility: ' + $_.Exception.Message) }
    } else { Write-Host 'COMPATIBILITY: Managed update policy preserved; availability needs administrator verification.' }
    if ($failures.Count) { throw ('Compatibility baseline needs attention: ' + ($failures -join '; ')) }
}

function Get-TaC9ValorantReadiness {
    $issues = New-Object 'Collections.Generic.List[string]'
    $secureBoot = $null; $tpm20 = $null; $hvci = $null; $vbs = $null
    try { $secureBoot = [bool](Confirm-SecureBootUEFI -ErrorAction Stop) } catch {}
    if ($secureBoot -ne $true) { $issues.Add('Secure Boot is off or could not be verified. Check UEFI firmware settings.') }
    try {
        $tpm = Get-CimInstance -Namespace 'root\CIMV2\Security\MicrosoftTpm' -ClassName Win32_Tpm -ErrorAction Stop
        $tpm20 = $tpm -and ([string]$tpm.SpecVersion -match '(^|[,\s])2\.0([,\s]|$)') -and $tpm.IsEnabled_InitialValue -and $tpm.IsActivated_InitialValue
    } catch {}
    if ($tpm20 -ne $true) { $issues.Add('An enabled TPM 2.0 could not be verified. Check firmware and TPM readiness.') }
    try {
        $guard = Get-CimInstance -Namespace 'root\Microsoft\Windows\DeviceGuard' -ClassName Win32_DeviceGuard -ErrorAction Stop
        $vbs = $guard.VirtualizationBasedSecurityStatus -eq 2
        $hvci = @($guard.SecurityServicesRunning) -contains 2
    } catch {}
    if ($hvci -ne $true -or $vbs -ne $true) { $issues.Add('Memory Integrity/VBS is not verified running. Review Core isolation and incompatible drivers; this profile does not force-enable it.') }
    foreach ($name in @('WinDefend','SecurityHealthService','wscsvc','BFE','mpssvc','wuauserv','BITS','UsoSvc','CryptSvc','PlugPlay','AudioEndpointBuilder','Audiosrv')) {
        $service = Get-Service -Name $name -ErrorAction SilentlyContinue
        if (-not $service) { $issues.Add($name + ' is missing; this profile cannot restore stripped Windows components.') }
        elseif ([string]$service.StartType -eq 'Disabled') { $issues.Add($name + ' is still disabled.') }
    }
    $vanguard = @(foreach ($name in @('vgc','vgk')) {
        $key = Get-ItemProperty -LiteralPath ('HKLM:\SYSTEM\CurrentControlSet\Services\' + $name) -ErrorAction SilentlyContinue
        if (-not $key) { $issues.Add($name + ' is not installed. Install VALORANT/Vanguard through Riot.') }
        elseif ($key.Start -eq 4) { $issues.Add($name + ' is disabled. Repair Vanguard through Riot; its driver mode was not changed.') }
        [pscustomobject]@{Name=$name;Installed=($null -ne $key);Start=if($key){$key.Start}else{$null}}
    })
    try {
        $mp = Get-MpComputerStatus -ErrorAction Stop
        if (-not $mp.AntivirusEnabled -or -not $mp.RealTimeProtectionEnabled) { $issues.Add('Microsoft Defender is not actively protecting this PC. Review Windows Security or the registered antivirus provider.') }
    } catch { $issues.Add('Microsoft Defender protection status could not be verified.') }
    try {
        $boot = (& (Join-Path $env:WINDIR 'System32\bcdedit.exe') /enum '{current}' 2>&1 | Out-String)
        if ($LASTEXITCODE -ne 0) { throw 'Boot configuration query failed.' }
        if ($boot -match '(?im)^\s*(testsigning|nointegritychecks)\s+Yes\s*$|^\s*(hypervisorlaunchtype|vsmlaunchtype)\s+Off\s*$|^\s*nx\s+AlwaysOff\s*$') {
            $issues.Add('Boot configuration contains a security-disabling override. Review it before playing; no boot settings were silently changed.')
        }
    } catch { $issues.Add('Boot integrity configuration could not be verified.') }
    [pscustomobject]@{
        Profile='ValorantCompatible';CheckedAt=(Get-Date).ToString('o');SecureBoot=$secureBoot;Tpm20=$tpm20
        VbsRunning=$vbs;MemoryIntegrityRunning=$hvci;Vanguard=$vanguard;Issues=@($issues.ToArray())
        Note='Configuration check only, not a VALORANT certification. Firmware/IOMMU, driver compatibility and Riot restrictions still require on-device verification.'
    }
}

function Get-TaC9ValorantRuntimeSource {
    # Embed only the reviewed runtime helpers in the generated signed-engine job.
    $names = @('Get-TaC9ValorantServicePolicy','Get-TaC9ValorantOptimizationServiceNames','Get-TaC9ValorantScriptSteps','Assert-TaC9ValorantRunProfiles','Get-TaC9VisibleUpdatePages','Invoke-TaC9ValorantBaseline','Get-TaC9ValorantReadiness','Get-TaC9ValorantScriptHashes','Assert-TaC9ValorantScripts')
    return (($names | ForEach-Object { 'function ' + $_ + ' {' + [Environment]::NewLine + (Get-Command $_ -CommandType Function).Definition + [Environment]::NewLine + '}' }) -join [Environment]::NewLine)
}
