[CmdletBinding()]
param([switch]$FixtureDefinitionsOnly)
$ErrorActionPreference='Stop'
$projectRoot=Split-Path $PSScriptRoot -Parent
$modulePath=Join-Path $projectRoot 'src\PremiumPersonalSettingsV2.ps1'
$fixtureRoot=Join-Path $projectRoot ('test-artifacts\reviewed-personal\' + [guid]::NewGuid().ToString('N'))
[IO.Directory]::CreateDirectory($fixtureRoot) | Out-Null
$script:checks=0
function Assert-That { param([bool]$Condition,[string]$Message); if (-not $Condition) { throw "ASSERT: $Message" }; $script:checks++ }
function Assert-Throws { param([scriptblock]$Action,[string]$Message); $threw=$false; try { & $Action | Out-Null } catch { $threw=$true }; Assert-That $threw $Message }
function Copy-Object { param($Value); return ($Value | ConvertTo-Json -Depth 35 | ConvertFrom-Json) }
function Get-NormalizedJson { param($Value); return ($Value | ConvertTo-Json -Depth 35 -Compress) }

# Load definitions only. Fail closed at every Windows mutation boundary, even if a
# later fixture forgets to install one of its in-memory substitutes.
function New-ItemProperty { throw 'HOST MUTATION BLOCKED: New-ItemProperty' }
function Set-ItemProperty { throw 'HOST MUTATION BLOCKED: Set-ItemProperty' }
function Remove-ItemProperty { throw 'HOST MUTATION BLOCKED: Remove-ItemProperty' }
function Start-Service { throw 'HOST MUTATION BLOCKED: Start-Service' }
function Stop-Service { throw 'HOST MUTATION BLOCKED: Stop-Service' }
function Start-Process { throw 'HOST PROCESS BLOCKED' }
function Set-Service { throw 'HOST MUTATION BLOCKED: Set-Service' }
function Set-NetAdapterRss { throw 'HOST MUTATION BLOCKED: Set-NetAdapterRss' }
function Checkpoint-Computer { throw 'HOST MUTATION BLOCKED: Checkpoint-Computer' }
function Enable-ComputerRestore { throw 'HOST MUTATION BLOCKED: Enable-ComputerRestore' }
function Invoke-CimMethod { throw 'HOST MUTATION BLOCKED: Invoke-CimMethod' }
function Invoke-WmiMethod { throw 'HOST MUTATION BLOCKED: Invoke-WmiMethod' }
function Disable-WindowsOptionalFeature { throw 'HOST MUTATION BLOCKED: Disable-WindowsOptionalFeature' }
function Enable-WindowsOptionalFeature { throw 'HOST MUTATION BLOCKED: Enable-WindowsOptionalFeature' }
function Remove-AppxPackage { throw 'HOST MUTATION BLOCKED: Remove-AppxPackage' }
function Set-DisplayResolution { throw 'HOST MUTATION BLOCKED: Set-DisplayResolution' }
function New-Item { throw 'HOST MUTATION BLOCKED: New-Item' }
. $modulePath
. (Join-Path $projectRoot 'src\PremiumValorantChecker.ps1')
. (Join-Path $projectRoot 'src\PremiumVirtualizationControl.ps1')
. (Join-Path $projectRoot 'src\PremiumWindowsPreferences.ps1')
. (Join-Path $projectRoot 'src\PremiumPersonalPreferences.ps1')
$tokens=$null; $errors=$null
$null=[Management.Automation.Language.Parser]::ParseFile($modulePath,[ref]$tokens,[ref]$errors)
Assert-That (@($errors).Count -eq 0) 'module parses in Windows PowerShell'
$originalRegistryReader=${function:Get-TaC9RpsRegistry}
$originalRegistryWriter=${function:Set-TaC9RpsRegistry}
$originalFullscreenLayerEntries=${function:Get-TaC9RpsFullscreenLayerEntries}
$originalNative=${function:Invoke-TaC9RpsNative}
$originalInputInitializer=${function:Initialize-TaC9RpsInput}
$originalHags=${function:Get-TaC9RpsHagsSupport}
$originalMapsReader=${function:Get-TaC9RpsMapsService}
$originalAnimationReader=${function:Get-TaC9RpsAnimation}
$originalAnimationWriter=${function:Set-TaC9RpsAnimation}
$originalRecallReader=${function:Get-TaC9RpsRecallFeature}
$originalRecallFeatureWriter=${function:Invoke-TaC9RpsRecallFeature}
$originalNagleReader=${function:Get-TaC9RpsNagle}

$script:fixedGuid='ff7a1d3e-da0a-4d65-8c24-e3cd43a9ab68'
$script:balancedGuid='381b4222-f694-41f0-9685-ff5bb260df2e'
$script:adapterGuid='2248e7d1-03ba-4b0e-863d-a72bdfaf6628'
$script:virtualGuid='a32196c4-dd5f-44f4-a0a0-7198c9986833'
function Get-TaC9RpsIdentity { [pscustomobject]@{ Computer='INERT-TEST-PC'; UserSid='S-1-5-21-1-2-3-1001' } }
function New-TaC9RpsRestorePoint {
    [pscustomobject]@{Description='TaC9 Personal Settings 0000';SequenceNumber=123;CreationTime='20261215123300.000000-000'}
}
function Get-TaC9VbsBoot { [pscustomobject]@{Known=$true;Elements=@{hypervisorlaunchtype=@{Exists=$false;Value=$null}}} }
function Enter-TaC9RpsWriteLock { [Threading.Mutex]::new($true,('Local\TaC9.ReviewedPersonal.Fixture.'+$PID)) }
function Initialize-TaC9RpsInput { throw 'Native input must never initialize in fixture execution.' }
function Get-TaC9PreferenceNumLock {return [bool]$script:fixtureNumLock}
function Set-TaC9PreferenceNumLock {param([bool]$Enabled); Assert-SnapshotBeforeMutation; $script:fixtureNumLock=$Enabled}
function Initialize-TaC9RpsSearchStartup { throw 'Native SCM must never initialize in fixture execution.' }
function Initialize-TaC9RpsAnimation { throw 'Native animation must never initialize in fixture execution.' }
function Initialize-TaC9RpsMapsStartup { throw 'Native Maps SCM must never initialize in fixture execution.' }
function Invoke-TaC9RpsRecallDism { throw 'DISM must never execute in fixture execution.' }
function Get-TaC9RpsPlatform { return (Copy-Object $script:platform) }
function Get-TaC9RpsBraveVersion { return $script:braveVersion }
function Get-TaC9RpsNotepadVersion { return $script:notepadVersion }
function Get-TaC9RpsRecallFeature { return (Copy-Object $script:recallFeature) }
function Invoke-TaC9RpsRecallFeature { throw 'Optional feature mutation requires an explicit in-memory fixture.' }
function Get-TaC9RpsAnimation { return $script:animationState }
function Set-TaC9RpsAnimation { param($State); Assert-SnapshotBeforeMutation; $script:animationState=@($State); $script:events.Add('Animation') }
function Send-TaC9RpsEnvironmentChange { Assert-SnapshotBeforeMutation; $script:events.Add('EnvironmentBroadcast') }
function Get-TaC9RpsMapsService { return $null }
function Get-TaC9RpsFullscreenLayerEntries { return @() }
# Adapter-specific buffering is exercised separately without changing legacy restore-status fixtures.
function Get-TaC9RpsNagle { return @() }
function Add-TaC9RpsIpv6Operations { } # IPv6 has an isolated adapter and registry fixture.
function Add-TaC9RpsReferencePreferences { } # Windows preference apply and restore use a dedicated registry fixture.
function Add-TaC9RpsValorantOperations { } # Dedicated compatibility tests supply simulated firmware, Riot, and boot state.
function Add-TaC9RpsServiceStartupOperations {
    # Independent fixture covers the captured service profile. Keep other
    # Personal Settings tests isolated from this PC's real service manager.
    [pscustomobject]@{Eligible=0; Matched=0; Planned=0; Skipped=0}
}
function Test-TaC9RpsExplicitServiceIdentity {
    # These legacy fixtures construct their Windows services in memory.
    # Test-ReviewedPersonalServiceStartup supplies matching/mismatched identities.
    param([string]$Name,[bool]$AllowRetiredInstance=$false)
    return $true
}
function Add-TaC9RpsValorantOperations {
    # Dedicated VALORANT repair fixtures supply boot, driver and security evidence.
    # Independent service tests should not read the real machine for that branch.
    param($Operations,$Warnings,$BackupRoot)
}
function Add-TaC9RpsGroupOperations { } # The additional system groups have their own fixtures.
function Get-TaC9RpsRegistry {
    param([string]$Path,[string]$Name)
    $key=$Path + '|' + $Name
    if ($script:registry.ContainsKey($key)) { return (Copy-Object $script:registry[$key]) }
    return [pscustomobject]@{ Exists=$false; Kind=''; Value=$null }
}
function Assert-SnapshotBeforeMutation {
    $files=@(Get-ChildItem -LiteralPath $script:caseRoot -Filter snapshot.json -Recurse -File)
    Assert-That ($files.Count -eq 1) 'snapshot exists before every simulated Windows mutation'
    Assert-That ([IO.File]::Exists($files[0].FullName + '.sha256')) 'snapshot is sealed before mutation'
    $snapshot=Read-TaC9RpsSnapshot $files[0].FullName $script:caseRoot
    $journal=[IO.File]::ReadAllText((Join-Path $files[0].DirectoryName 'journal.json')) | ConvertFrom-Json
    Assert-That (@($journal.Attempted).Count -gt 0) 'mutation intent is durable before mutation'
    $script:mutationCount++
}
function Set-TaC9RpsRegistry {
    param([string]$Path,[string]$Name,$State)
    Assert-SnapshotBeforeMutation
    if ($Path -match '\\Services\\PrintWorkflowUserSvc_[a-zA-Z0-9]+$') {
        $script:perUserRegistryWrites++
        throw 'Fixture rejects edits or recreation of ephemeral per-user service registry keys.'
    }
    if ($script:failTemplateWrite -and $Path -eq 'HKLM:\SYSTEM\CurrentControlSet\Services\PrintWorkflowUserSvc' -and $Name -eq 'Start') { throw 'Injected persistent print template failure.' }
    if ($Name -eq $script:failRegistryName) { throw 'Injected required registry failure.' }
    $key=$Path + '|' + $Name
    if ($State.Exists) { $script:registry[$key]=Copy-Object $State }
    else { $script:registry.Remove($key) }
    $script:events.Add('Registry:' + $key)
}
function Get-TaC9RpsInput { return (Copy-Object $script:inputState) }
function Set-TaC9RpsInput {
    param($State)
    Assert-SnapshotBeforeMutation
    $script:inputState=Copy-Object $State
    $script:events.Add('Input')
    # Mirror SPI persistence enough to prove exact absent/type restore after SPI.
    $script:registry['HKCU:\Control Panel\Keyboard|KeyboardSpeed']=[pscustomobject]@{ Exists=$true; Kind='String'; Value=[string]$State.KeyboardSpeed[0] }
    $script:registry['HKCU:\Control Panel\Desktop|MenuShowDelay']=[pscustomobject]@{ Exists=$true; Kind='String'; Value=[string]$State.MenuDelay[0] }
}
function Get-TaC9RpsHagsSupport {
    param([string]$Directory)
    [pscustomobject]@{ Supported=$script:hagsSupported; Reason='Fixture: driver capability unknown.' }
}
function Get-Service {
    param([string]$Name,$ErrorAction)
    if ($Name) {
        if (-not $script:services.ContainsKey($Name)) { throw 'Fixture service missing.' }
        return $script:services[$Name]
    }
    return @($script:services.Values)
}
function Set-Service {
    param([string]$Name,[string]$StartupType,$ErrorAction)
    Assert-SnapshotBeforeMutation
    if ($Name -match '^PrintWorkflowUserSvc_[a-zA-Z0-9]+$') {
        $script:perUserStartupAttempts++
        throw [UnauthorizedAccessException]::new('Access is denied changing the startup type of the per-user print instance.')
    }
    $value=switch ($StartupType) { 'Automatic' {2} 'Manual' {3} 'Disabled' {4} default {throw 'Invalid fixture startup'} }
    $script:registry['HKLM:\SYSTEM\CurrentControlSet\Services\' + $Name + '|Start']=[pscustomobject]@{ Exists=$true; Kind='DWord'; Value=$value }
    if ($script:services.ContainsKey($Name) -and $null -ne $script:services[$Name].PSObject.Properties['StartType']) { $script:services[$Name].StartType=$value }
    $script:events.Add('Startup:' + $Name + ':' + $value)
    if ($Name -eq 'vmicguestinterface' -and $value -eq 3 -and $script:triggerGuest) { $script:services[$Name].Status='Running' }
}
function Stop-Service {
    param([string]$Name,$ErrorAction,[switch]$Force)
    if ($Force) { throw 'Fixture rejects dependency cascade.' }
    Assert-SnapshotBeforeMutation
    if ($Name -eq $script:blockedStop) { throw [UnauthorizedAccessException]::new('Fixture per-user instance refuses a stop request.') }
    $script:services[$Name].Status='Stopped'; $script:events.Add('Stop:' + $Name)
}
function New-FakeService {
    param([string]$Name,[int]$Start,[bool]$Running)
    $serviceType=if ($Name -match '^PrintWorkflowUserSvc_[a-zA-Z0-9]+$') { 224 } else { 16 }
    $service=[pscustomobject]@{ Name=$Name; ServiceType=$serviceType; Status=$(if ($Running) {'Running'} else {'Stopped'}) }
    $service | Add-Member ScriptMethod Start {
        Assert-SnapshotBeforeMutation
        if ($script:registry['HKLM:\SYSTEM\CurrentControlSet\Services\' + $this.Name + '|Start'].Value -eq 4) { throw 'Fixture cannot start Disabled service.' }
        if ($this.Name -match '^PrintWorkflowUserSvc_[a-zA-Z0-9]+$') { Assert-That ($script:registry['HKLM:\SYSTEM\CurrentControlSet\Services\PrintWorkflowUserSvc|Start'].Value -eq 3) 'persistent template restored before resuming an existing per-user instance' }
        $this.Status='Running'; $script:events.Add('Start:' + $this.Name)
    }
    $service | Add-Member ScriptMethod Stop { throw 'Unsafe ServiceController.Stop dependency cascade must not be used.' }
    $service | Add-Member ScriptMethod Refresh { }
    $service | Add-Member ScriptMethod WaitForStatus { param($Expected,$Timeout); if ([string]$Expected -ne $this.Status) { throw 'Fixture service did not reach expected state.' } }
    $script:services[$Name]=$service
    $script:registry['HKLM:\SYSTEM\CurrentControlSet\Services\' + $Name + '|Start']=[pscustomobject]@{ Exists=$true; Kind='DWord'; Value=$Start }
    $script:registry['HKLM:\SYSTEM\CurrentControlSet\Services\' + $Name + '|Type']=[pscustomobject]@{ Exists=$true; Kind='DWord'; Value=$serviceType }
}
function Get-NetAdapter {
    param([switch]$Physical,$ErrorAction)
    # Include a virtual entry despite -Physical to verify defense in depth.
    @(
        [pscustomobject]@{ Name='Ethernet'; InterfaceGuid=$script:adapterGuid; HardwareInterface=$true; Virtual=$false }
        [pscustomobject]@{ Name='VPN'; InterfaceGuid=$script:virtualGuid; HardwareInterface=$false; Virtual=$true }
    )
}
function Get-NetAdapterRss {
    param([string]$Name,$ErrorAction)
    if ($Name -eq 'VPN') { throw 'Virtual adapter should never be queried.' }
    if (-not $script:rssSupported) { throw 'RSS not supported.' }
    [pscustomobject]@{ Enabled=$script:rssEnabled; NumberOfReceiveQueues=4; Profile='NUMAStatic'; BaseProcessorNumber=6; MaxProcessors=2 }
}
function Set-NetAdapterRss {
    param([string]$Name,[bool]$Enabled,$ErrorAction)
    Assert-SnapshotBeforeMutation
    Assert-That ($Name -eq 'Ethernet') 'RSS applies only to physical adapter identity'
    $script:rssEnabled=$Enabled; $script:events.Add('RSS:' + $Enabled)
}
function Invoke-TaC9RpsNative {
    param([string]$File,[string[]]$Arguments,[int]$TimeoutSeconds=45)
    if ($File -eq 'bcdedit.exe') {
        if (($Arguments -join '|') -eq '/enum|{current}|/v') {
            if ($script:tscReadDenied) { throw 'Simulated boot store read restriction.' }
            $result="Fixture boot entry`r`n-------------------`r`nIdentificateur           $script:bootEntry`r`n"
            if ($script:tscMode -ne 'Inherited') { $result += 'tscsyncpolicy           ' + $script:tscMode }
            return $result
        }
        Assert-SnapshotBeforeMutation
        Assert-That ($Arguments[1] -eq $script:bootEntry -and $Arguments[2] -eq 'tscsyncpolicy') 'BCD writes target only the saved active loader and TSC element'
        if ($script:tscWriteDenied) { throw 'Simulated boot store write restriction.' }
        if ($Arguments[0] -eq '/deletevalue' -and $Arguments.Count -eq 3) { $script:tscMode='Inherited' }
        elseif ($Arguments[0] -eq '/set' -and $Arguments.Count -eq 4 -and $Arguments[3] -in @('Default','Legacy','Enhanced')) { $script:tscMode=$Arguments[3] }
        else { throw 'Unexpected BCD fixture arguments.' }
        $script:events.Add('TSC:' + $script:tscMode)
        return ''
    }
    if ($File -eq 'fsutil.exe') {
        if ($Arguments[1] -eq 'query') { return ('NTFS DisableDeleteNotify = ' + $script:trim.NTFS + " (fixture)`r`nReFS DisableDeleteNotify = " + $script:trim.ReFS + ' (fixture)') }
        Assert-SnapshotBeforeMutation
        Assert-That ($Arguments.Count -eq 5 -and $Arguments[0] -eq 'behavior' -and $Arguments[2] -eq 'DisableDeleteNotify') 'TRIM uses narrow filesystem-scoped notification setter'
        $script:trim[$Arguments[3]]=[int]$Arguments[4]; $script:events.Add('TRIM:' + $Arguments[3]); return ''
    }
    if ($File -ne 'powercfg.exe') { throw "Unexpected native fixture call: $File" }
    switch ($Arguments[0]) {
        '/getactivescheme' { return ('Power Scheme GUID: ' + $script:activeGuid) }
        '/list' { return (@($script:power.Keys) -join "`r`n") }
        '/export' { [IO.File]::WriteAllText($Arguments[1],$script:power[$Arguments[2]]); return '' }
        '/query' { if (-not $script:power.ContainsKey($Arguments[1])) { throw 'Fixture scheme absent.' }; return 'All complete packaged values.' }
        '/qh' {
            $value=if ($Arguments[3] -eq '893dee8e-2bef-41e0-89c6-b55d0929964c') { 5 } else { 100 }
            return "Minimum: 0x00000000`r`nMaximum: 0x00000064`r`nIncrement: 0x00000001`r`nAC: 0x$($value.ToString('X8'))`r`nDC: 0x$($value.ToString('X8'))"
        }
    }
    Assert-SnapshotBeforeMutation
    $script:events.Add('Power:' + ($Arguments -join '|'))
    switch ($Arguments[0]) {
        '/import' {
            if ($script:power.ContainsKey($Arguments[2])) { throw 'Fixture refuses import over existing scheme.' }
            if ($script:failFixedImport -and $Arguments[2] -eq $script:fixedGuid -and $Arguments[1] -eq $script:powerFile) { throw 'Injected fixed-scheme import failure.' }
            $script:power[$Arguments[2]]=[IO.File]::ReadAllText($Arguments[1])
        }
        '/duplicatescheme' { $script:power[$Arguments[2]]=$script:power[$Arguments[1]] }
        '/setactive' { if (-not $script:power.ContainsKey($Arguments[1])) { throw 'Fixture active target absent.' }; $script:activeGuid=$Arguments[1] }
        '/delete' { if ($script:activeGuid -eq $Arguments[1]) { throw 'Fixture refuses deleting active scheme.' }; $script:power.Remove($Arguments[1]) }
        '/changename' { }
        '/setacvalueindex' { }
        '/setdcvalueindex' { }
        default { throw ('Unexpected power call: ' + ($Arguments -join ' ')) }
    }
    return ''
}

function Initialize-Fixture {
    param([string]$Name,[bool]$Valorant=$false)
    $script:caseRoot=Join-Path $fixtureRoot $Name
    $script:bootEntry='{01234567-1234-1234-1234-0123456789ab}'
    $script:tscMode='Enhanced'; $script:tscReadDenied=$false; $script:tscWriteDenied=$false
    [IO.Directory]::CreateDirectory($script:caseRoot) | Out-Null
    $script:LogsDir=$script:caseRoot
    $script:events=New-Object Collections.Generic.List[string]
    $script:registry=@{}; $script:services=@{}; $script:mutationCount=0
    $script:failRegistryName=''; $script:failFixedImport=$false; $script:failTemplateWrite=$false; $script:blockedStop=''
    $script:perUserStartupAttempts=0; $script:perUserRegistryWrites=0
    $script:hagsSupported=$true; $script:rssSupported=$true; $script:rssEnabled=$false; $script:triggerGuest=$false
    $script:trim=@{ NTFS=1; ReFS=0 }
    $script:platform=[pscustomobject]@{ KnownWindows=$true; Build=19045; Revision=0; Edition='Professional' }
    $script:braveVersion=$null; $script:notepadVersion=$null
    $script:recallFeature=[pscustomobject]@{ Present=$false; State='' }
    $script:animationState=@(8,1)
    $script:power=@{}; $script:power[$script:fixedGuid]='ORIGINAL-V2-WITH-CUSTOM-VALUES'; $script:power[$script:balancedGuid]='BALANCED'
    $script:activeGuid=$script:balancedGuid
    $script:powerFile=Join-Path $script:caseRoot 'packaged.pow'; [IO.File]::WriteAllText($script:powerFile,'COMPLETE-PACKAGED-V2')
    $script:inputState=[pscustomobject]@{ Mouse=@(6,10,1); KeyboardDelay=@(2); KeyboardSpeed=@(15); MenuDelay=@(400); Sticky=@(8,511); Toggle=@(8,63); Filter=@(24,127,100,400,50,0) }
    $script:registry['HKCU:\Control Panel\Keyboard|KeyboardSpeed']=[pscustomobject]@{ Exists=$true; Kind='String'; Value='15' }
    $script:registry['HKCU:\Control Panel\Mouse|SmoothMouseXCurve']=[pscustomobject]@{ Exists=$true; Kind='Binary'; Value=@(10,20,30) }
    $script:registry['HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion|EditionID']=[pscustomobject]@{ Exists=$true; Kind='String'; Value='Professional' }
    $script:registry['HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Power|HiberbootEnabled']=[pscustomobject]@{ Exists=$true; Kind='DWord'; Value=1 }
    $script:registry['HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection|AllowTelemetry']=[pscustomobject]@{ Exists=$true; Kind='DWord'; Value=3 }
    # Most fixtures isolate independent service/restore behavior. The advanced
    # regression below the same harness supplies different originals for these.
    foreach ($definition in Get-TaC9RpsAdvancedRegistryDefinitions) {
        if ($null -ne $definition.Value) {
            $script:registry[$definition.Path+'|'+$definition.Name]=[pscustomobject]@{Exists=$true;Kind='DWord';Value=$definition.Value}
        }
    }
    $plan=Get-TaC9ReviewedPersonalSettingsPlan -ValorantCompatible $Valorant
    foreach ($name in $plan.DisabledServices) {
        if ($name -eq 'PrintWorkflowUserSvc') {
            $script:registry['HKLM:\SYSTEM\CurrentControlSet\Services\' + $name + '|Start']=[pscustomobject]@{ Exists=$true; Kind='DWord'; Value=3 }
            $script:registry['HKLM:\SYSTEM\CurrentControlSet\Services\' + $name + '|Type']=[pscustomobject]@{ Exists=$true; Kind='DWord'; Value=96 }
        }
        else { New-FakeService $name 2 $true }
    }
    foreach ($name in $plan.HyperVServices) { New-FakeService $name 3 $false }
    New-FakeService 'vmicguestinterface' 4 $false
    New-FakeService 'HvHost' 2 $true
    New-FakeService 'GraphicsPerfSvc' 4 $true
    New-FakeService 'PrintWorkflowUserSvc_ab123' 3 $true
    New-FakeService 'PrintWorkflowUserSvc_ae0e3' 3 $false
    New-FakeService 'wuauserv' 3 $true
    New-FakeService 'WinDefend' 2 $true
    New-FakeService 'WSearch' 2 $true
    $script:registry['HKLM:\SYSTEM\CurrentControlSet\Services\SysMain|DelayedAutoStart']=[pscustomobject]@{ Exists=$true; Kind='DWord'; Value=1 }
    $script:configuration=[pscustomobject]@{ Mode='Apply'; ProgressPath=(Join-Path $script:caseRoot 'progress.txt'); BackupRoot=$script:caseRoot; PowerPlan=$script:powerFile; ValorantCompatible=$Valorant }
    $script:initialRegistry=Copy-Object $script:registry
    $script:initialInput=Copy-Object $script:inputState
    $script:initialModes=@{}; foreach ($name in $script:services.Keys) { $script:initialModes[$name]=$script:services[$name].Status }
}
function Assert-RestoredRegistry {
    foreach ($property in $script:initialRegistry.PSObject.Properties) {
        Assert-That ($script:registry.ContainsKey($property.Name)) ('original registry value exists: ' + $property.Name)
        Assert-That ((Get-NormalizedJson $script:registry[$property.Name]) -eq (Get-NormalizedJson $property.Value)) ('registry type/data restored: ' + $property.Name)
    }
    Assert-That ($script:registry.Count -eq @($script:initialRegistry.PSObject.Properties).Count) 'new registry values removed on restore'
}
function Get-FixtureBackup {
    function Get-TaC9RpsRoot { return $script:caseRoot }
    return (Get-TaC9ReviewedPersonalBackup)
}

if ($FixtureDefinitionsOnly) { return }

$normal=Get-TaC9ReviewedPersonalSettingsPlan -EditionID 'Professional'
$enterprise=Get-TaC9ReviewedPersonalSettingsPlan -EditionID 'EnterpriseS'
Assert-That (($normal.Registry | Where-Object Name -eq AllowTelemetry).Value -eq 1) 'Pro uses supported required diagnostics minimum'
Assert-That (($enterprise.Registry | Where-Object Name -eq AllowTelemetry).Value -eq 0) 'Enterprise supports diagnostic data off'
Assert-That (@($normal.DisabledServices | Where-Object { $_ -eq 'SysMain' }).Count -eq 1) 'SysMain deduplicated'
Assert-That (@($normal.DisabledServices).Count -eq 12 -and @($normal.DisabledServices | Where-Object { $_ -in 'WerSvc','wermgr','WSAIFabricSvc' }).Count -eq 3) 'exact common and approved privacy/AI service allowlist'
Assert-That (@($normal.HyperVServices).Count -eq 9) 'exact Hyper-V allowlist'
Assert-That (($normal.Registry | Where-Object Name -eq HiberbootEnabled).Value -eq 0) 'Fast Startup is disabled in the original registry group'

foreach ($valorant in @($false,$true)) {
    Initialize-Fixture $(if ($valorant) { 'valorant' } else { 'normal' }) $valorant
    $result=Invoke-TaC9RpsWorker $script:configuration
    Assert-That ($result.ExitCode -eq 0) ('apply succeeds: ' + ($result.Failures -join '; '))
    Assert-That ($result.Status -eq 'ApplyPendingRestart') 'saved profile remains visibly pending while per-user print sessions need refresh'
    $snapshot=Read-TaC9RpsSnapshot $result.SnapshotPath $script:caseRoot
    Assert-That ($script:mutationCount -gt 30) 'fixture actually exercises mutation paths'
    Assert-That ($script:activeGuid -eq $script:fixedGuid) 'suite fixed power GUID is active'
    Assert-That ($script:power.Count -eq 2) 'temporary power plan removed'
    Assert-That ($script:power[$script:fixedGuid] -eq 'COMPLETE-PACKAGED-V2') 'complete packaged power plan imported'
    Assert-That (@($script:events | Where-Object { $_ -like 'Power:/setdcvalueindex*' }).Count -eq 4) 'CPU DC min and max established in staged and fixed plan'
    Assert-That ($script:inputState.Mouse[2] -eq 0 -and $script:inputState.KeyboardSpeed[0] -eq 31 -and $script:inputState.KeyboardDelay[0] -eq 0) 'mouse acceleration off and fastest keyboard settings'
    foreach ($name in @('Sticky','Toggle','Filter')) {
        Assert-That (($script:inputState.$name[1] -band 1) -eq 1) ('enabled accessibility feature preserved: ' + $name)
        Assert-That (($script:inputState.$name[1] -band 4) -eq 0) ('accidental accessibility shortcut disabled: ' + $name)
        Assert-That ($script:inputState.$name[1] -eq ($script:initialInput.$name[1] -band (-bnot 4))) ('other accessibility flags preserved: ' + $name)
    }
    Assert-That ($script:inputState.Filter[3] -eq 400) 'Filter Keys custom delay preserved'
    Assert-That ($script:registry['HKCU:\Control Panel\Desktop|MenuShowDelay'].Kind -eq 'String') 'menu delay uses REG_SZ'
    Assert-That (($script:registry['HKCU:\Control Panel\Mouse|SmoothMouseXCurve'].Value -join ',') -eq '10,20,30') 'mouse curves preserved'
    foreach ($name in @($normal.DisabledServices)) {
        Assert-That ($script:registry['HKLM:\SYSTEM\CurrentControlSet\Services\' + $name + '|Start'].Value -eq 4) ('selected service/template disabled: ' + $name)
    }
    foreach ($name in @('PrintWorkflowUserSvc_ab123','PrintWorkflowUserSvc_ae0e3')) {
        Assert-That ($script:registry['HKLM:\SYSTEM\CurrentControlSet\Services\' + $name + '|Start'].Value -eq 3) ('ephemeral instance startup mode remains owned by Windows: ' + $name)
        Assert-That ($script:registry['HKLM:\SYSTEM\CurrentControlSet\Services\' + $name + '|Type'].Value -eq 224) 'fixture reproduces the per-user instance type'
        Assert-That ($script:services[$name].Status -eq 'Stopped') ('current per-user print instance stopped: ' + $name)
    }
    Assert-That ($script:perUserStartupAttempts -eq 0 -and $script:perUserRegistryWrites -eq 0) 'apply never changes ephemeral service startup mode or registry'
    Assert-That (@($result.Warnings | Where-Object { $_ -match 'PrintWorkflowUserSvc|sign.?in|sign.?out|restart' }).Count -gt 0) 'current Manual per-user instance reports pending session refresh honestly'
    Assert-That ([bool]$result.RestartRequired) 'remaining Manual instance marks session refresh as required'
    Assert-That ($script:registry['HKLM:\SYSTEM\CurrentControlSet\Services\HvHost|Start'].Value -eq 2) 'an enabled Hyper-V Host service stays enabled in both profiles'
    Assert-That (@($snapshot.Operations | Where-Object { $_.Type -in 'Virtualization','SampleConsent' }).Count -eq 0) 'no automatic security changes'
    if (!$valorant) {
        Assert-That (@($snapshot.Operations | Where-Object { $_.Type -in 'Service','ServiceStartup' -and $_.Name -in $normal.HyperVServices }).Count -eq 0) 'No preserves all Hyper-V services'
    }
    Assert-That ($script:registry['HKLM:\SYSTEM\CurrentControlSet\Services\vmicguestinterface|Start'].Value -eq $(if ($valorant) {3} else {4})) 'disabled HV service recovered to Manual for VALORANT'
    Assert-That (@($script:events | Where-Object { $_ -like 'Start:vmic*' }).Count -eq 0) 'apply never forces guest services running'
    foreach ($name in @('wuauserv','WinDefend','WSearch')) { Assert-That (@($script:events | Where-Object { $_ -like ('*:' + $name + '*') }).Count -eq 0) ('protected service untouched: ' + $name) }
    Assert-That $script:rssEnabled 'RSS enabled on supported physical adapter'
    Assert-That ($script:trim.NTFS -eq 0 -and $script:trim.ReFS -eq 0) 'TRIM notifications enabled, already-enabled filesystem preserved'
    $restore=[pscustomobject]@{ Mode='Restore'; ProgressPath=(Join-Path $script:caseRoot 'restore-progress.txt'); BackupRoot=$script:caseRoot; SnapshotPath=$result.SnapshotPath }
    $restored=Invoke-TaC9RpsWorker $restore
    Assert-That ($restored.ExitCode -eq 0) ('restore succeeds: ' + ($restored.Failures -join '; '))
    Assert-That ($restored.Status -eq 'Restored') 'restore completed status'
    Assert-RestoredRegistry
    Assert-That ((Get-NormalizedJson $script:inputState) -eq (Get-NormalizedJson $script:initialInput)) 'SPI state restored exactly'
    foreach ($name in $script:initialModes.Keys) { Assert-That ($script:services[$name].Status -eq $script:initialModes[$name]) ('service running state restored: ' + $name) }
    Assert-That ($script:perUserStartupAttempts -eq 0 -and $script:perUserRegistryWrites -eq 0) 'restore never changes ephemeral service startup mode or registry'
    Assert-That ($script:activeGuid -eq $script:balancedGuid -and $script:power.Count -eq 2 -and $script:power[$script:fixedGuid] -eq 'ORIGINAL-V2-WITH-CUSTOM-VALUES') 'power restore recovers prior active and complete overwritten V2'
    Assert-That (-not $script:rssEnabled -and $script:trim.NTFS -eq 1) 'RSS and TRIM original states restored'
}

Initialize-Fixture 'per-user-stop-refused'
$script:blockedStop='PrintWorkflowUserSvc_ab123'
$result=Invoke-TaC9RpsWorker $script:configuration
Assert-That ($result.ExitCode -eq 0 -and $result.Status -eq 'ApplyPendingRestart') 'a current-session per-user stop refusal leaves the saved persistent setting pending session refresh'
Assert-That ($script:registry['HKLM:\SYSTEM\CurrentControlSet\Services\PrintWorkflowUserSvc|Start'].Value -eq 4) 'persistent print template is verified disabled when stop is refused'
Assert-That ($script:services['PrintWorkflowUserSvc_ab123'].Status -eq 'Running') 'a refused stop is not misrepresented as stopped'
Assert-That (@($result.Warnings | Where-Object { $_ -match 'PrintWorkflowUserSvc_ab123' }).Count -gt 0) 'blocked instance is identified in warning details'
Assert-That ([bool]$result.RestartRequired) 'blocked stop remains explicitly pending session refresh'
Assert-That ([IO.File]::ReadAllText($script:configuration.ProgressPath) -match 'WARN\|.*PrintWorkflowUserSvc_ab123') 'blocked stop emits nonfatal warning progress'
Assert-That ($script:perUserStartupAttempts -eq 0 -and $script:perUserRegistryWrites -eq 0) 'stop refusal never triggers a startup or registry workaround'

Initialize-Fixture 'per-user-template-failure'
$script:failTemplateWrite=$true
$result=Invoke-TaC9RpsWorker $script:configuration
Assert-That ($result.ExitCode -eq 1 -and $result.Status -eq 'Failed') 'failure to change persistent template remains fatal'
Assert-That (@($result.Failures | Where-Object { $_ -match 'persistent print template failure|template' }).Count -gt 0) 'persistent template error retained in result'
Assert-That ($script:registry['HKLM:\SYSTEM\CurrentControlSet\Services\PrintWorkflowUserSvc|Start'].Value -eq 3) 'failed template is not reported as disabled'

Initialize-Fixture 'per-user-restore-template-failure'
$result=Invoke-TaC9RpsWorker $script:configuration
$script:failTemplateWrite=$true
$restore=[pscustomobject]@{ Mode='Restore'; ProgressPath=(Join-Path $script:caseRoot 'restore-progress.txt'); BackupRoot=$script:caseRoot; SnapshotPath=$result.SnapshotPath }
$restored=Invoke-TaC9RpsWorker $restore
Assert-That ($restored.ExitCode -eq 1 -and $restored.Status -eq 'Failed') 'failed persistent template restore cannot become deferred success'
Assert-That ($script:registry['HKLM:\SYSTEM\CurrentControlSet\Services\PrintWorkflowUserSvc|Start'].Value -eq 4) 'fixture retains disabled template when its restore fails'
Assert-That (@($restored.Failures | Where-Object { $_ -match 'saved Print Workflow template startup setting was not restored' }).Count -gt 0) 'instance restore requires verified original template state'
Assert-That ($script:services['PrintWorkflowUserSvc_ab123'].Status -eq 'Stopped') 'instance is not resumed before its template is restored'
Assert-That ([IO.File]::ReadAllText($restore.ProgressPath).Trim().Split("`n")[-1] -match '^FAIL\|') 'failed template restore ends in actual failure progress'

Initialize-Fixture 'per-user-type-not-instance'
$script:services['PrintWorkflowUserSvc_ae0e3'].ServiceType=96
$script:registry['HKLM:\SYSTEM\CurrentControlSet\Services\PrintWorkflowUserSvc_ae0e3|Type'].Value=96
$result=Invoke-TaC9RpsWorker $script:configuration
Assert-That ($result.ExitCode -eq 1 -and $result.Status -eq 'Failed') 'a suffixed name with template type is not trusted as an ephemeral instance'
Assert-That (@($result.Failures | Where-Object { $_ -match 'not a verified Windows per-user instance' }).Count -eq 1) 'instance bit 0x80 is required, not merely user-service bit 0x40'
Assert-That ($script:services['PrintWorkflowUserSvc_ae0e3'].Status -eq 'Stopped' -and $script:registry['HKLM:\SYSTEM\CurrentControlSet\Services\PrintWorkflowUserSvc_ae0e3|Start'].Value -eq 3) 'unverified instance remains untouched'
Assert-That ($script:perUserStartupAttempts -eq 0 -and $script:perUserRegistryWrites -eq 0) 'type rejection does not fall back to forbidden startup writes'

Initialize-Fixture 'per-user-disappeared-restore'
$result=Invoke-TaC9RpsWorker $script:configuration
$oldInstance='PrintWorkflowUserSvc_ab123'
$script:services.Remove($oldInstance)
foreach ($key in @($script:registry.Keys | Where-Object { $_ -like ('HKLM:\SYSTEM\CurrentControlSet\Services\' + $oldInstance + '|*') })) { $script:registry.Remove($key) }
$restore=[pscustomobject]@{ Mode='Restore'; ProgressPath=(Join-Path $script:caseRoot 'restore-progress.txt'); BackupRoot=$script:caseRoot; SnapshotPath=$result.SnapshotPath }
$restored=Invoke-TaC9RpsWorker $restore
Assert-That ($restored.ExitCode -eq 0 -and $restored.Status -eq 'Restored' -and -not [bool]$restored.RestartRequired) 'an expired instance is complete when all current instances match the restored template'
Assert-That (-not $script:services.ContainsKey($oldInstance)) 'expired instance is never recreated as a service'
Assert-That (@($script:registry.Keys | Where-Object { $_ -like ('HKLM:\SYSTEM\CurrentControlSet\Services\' + $oldInstance + '|*') }).Count -eq 0) 'expired instance registry key is never recreated'
Assert-That ($script:registry['HKLM:\SYSTEM\CurrentControlSet\Services\PrintWorkflowUserSvc|Start'].Value -eq 3) 'persistent print template restored despite expired instance'
Assert-That (@($restored.Warnings | Where-Object { $_ -match $oldInstance }).Count -gt 0) 'expired instance session-refresh note reaches result'
Assert-That ($script:perUserStartupAttempts -eq 0 -and $script:perUserRegistryWrites -eq 0) 'restore has no ephemeral startup mutation fallback'

Initialize-Fixture 'per-user-replacement-refresh'
$result=Invoke-TaC9RpsWorker $script:configuration
$oldInstance='PrintWorkflowUserSvc_ab123'
$script:services.Remove($oldInstance)
foreach ($key in @($script:registry.Keys | Where-Object { $_ -like ('HKLM:\SYSTEM\CurrentControlSet\Services\' + $oldInstance + '|*') })) { $script:registry.Remove($key) }
New-FakeService 'PrintWorkflowUserSvc_cc987' 4 $false
$replacementBefore=Get-NormalizedJson (Get-TaC9RpsRegistry 'HKLM:\SYSTEM\CurrentControlSet\Services\PrintWorkflowUserSvc_cc987' 'Start')
$restore=[pscustomobject]@{ Mode='Restore'; ProgressPath=(Join-Path $script:caseRoot 'restore-progress.txt'); BackupRoot=$script:caseRoot; SnapshotPath=$result.SnapshotPath }
$restored=Invoke-TaC9RpsWorker $restore
Assert-That ($restored.ExitCode -eq 0 -and $restored.Status -eq 'RestorePendingRestart' -and [bool]$restored.RestartRequired) 'a replacement still using the disabled template keeps restore pending'
Assert-That ((Get-NormalizedJson (Get-TaC9RpsRegistry 'HKLM:\SYSTEM\CurrentControlSet\Services\PrintWorkflowUserSvc_cc987' 'Start')) -eq $replacementBefore) 'restore only inspects the replacement startup setting'
Assert-That (@($script:events | Where-Object { $_ -match 'PrintWorkflowUserSvc_cc987' }).Count -eq 0) 'replacement instance is never started, stopped or reconfigured'
Assert-That ((Get-FixtureBackup).Path -eq $result.SnapshotPath) 'pending restore remains the current backup'
# Simulate Windows recreating the instance from the restored Manual template.
# This fixture state change is not performed by the profile or on the host.
$script:registry['HKLM:\SYSTEM\CurrentControlSet\Services\PrintWorkflowUserSvc_cc987|Start'].Value=3
$restored=Invoke-TaC9RpsWorker $restore
Assert-That ($restored.ExitCode -eq 0 -and $restored.Status -eq 'Restored' -and -not [bool]$restored.RestartRequired) 'a verified refreshed replacement completes the restore'
Assert-That ($null -eq (Get-FixtureBackup)) 'completed restore is no longer offered as pending'
Assert-That ($script:perUserStartupAttempts -eq 0 -and $script:perUserRegistryWrites -eq 0) 'refresh completion never writes an ephemeral service'
# Add a prior valid fixture after all simulated mutations, then verify selection
# advances past the completed record. Only fixture files are copied here.
$olderDirectory=Join-Path $script:caseRoot '0000-older-backup'
[IO.Directory]::CreateDirectory($olderDirectory) | Out-Null
$latestDirectory=[IO.Path]::GetDirectoryName($result.SnapshotPath)
foreach ($file in @('snapshot.json','snapshot.json.sha256','journal.json','previous-v2.pow')) { [IO.File]::Copy((Join-Path $latestDirectory $file),(Join-Path $olderDirectory $file)) }
$olderResult=Copy-Object $restored; $olderResult.Status='Complete'; $olderResult.Mode='Apply'; $olderResult.SnapshotPath=Join-Path $olderDirectory 'snapshot.json'
Write-TaC9RpsJson (Join-Path $olderDirectory 'result.json') $olderResult
Assert-That ((Get-FixtureBackup).Path -eq $olderResult.SnapshotPath) 'backup selection advances to the prior valid record after refresh completes'

Initialize-Fixture 'per-user-no-current-instances'
$result=Invoke-TaC9RpsWorker $script:configuration
foreach ($instance in @($script:services.Keys | Where-Object { $_ -match '^PrintWorkflowUserSvc_' })) {
    $script:services.Remove($instance)
    foreach ($key in @($script:registry.Keys | Where-Object { $_ -like ('HKLM:\SYSTEM\CurrentControlSet\Services\' + $instance + '|*') })) { $script:registry.Remove($key) }
}
$restore=[pscustomobject]@{ Mode='Restore'; ProgressPath=(Join-Path $script:caseRoot 'restore-progress.txt'); BackupRoot=$script:caseRoot; SnapshotPath=$result.SnapshotPath }
$restored=Invoke-TaC9RpsWorker $restore
Assert-That ($restored.ExitCode -eq 0 -and $restored.Status -eq 'Restored' -and -not [bool]$restored.RestartRequired) 'no current instances requires no additional sign-out after template restore'
Assert-That (@($script:services.Keys | Where-Object { $_ -match '^PrintWorkflowUserSvc_' }).Count -eq 0) 'restore does not recreate retired services when none remain'
Assert-That (@($script:registry.Keys | Where-Object { $_ -match '\\Services\\PrintWorkflowUserSvc_' }).Count -eq 0) 'restore does not recreate retired registry keys when none remain'
Assert-That ($null -eq (Get-FixtureBackup)) 'completed no-instance restore clears the pending backup'

Initialize-Fixture 'unsupported-and-trigger' $true
$script:hagsSupported=$false; $script:rssSupported=$false; $script:triggerGuest=$true
$script:services.Remove('PrintNotify'); $script:registry.Remove('HKLM:\SYSTEM\CurrentControlSet\Services\PrintNotify|Start')
$result=Invoke-TaC9RpsWorker $script:configuration
Assert-That ($result.ExitCode -eq 0 -and $result.Warnings.Count -ge 3) 'unsupported and missing capabilities skip honestly'
Assert-That (-not $script:registry.ContainsKey('HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers|HwSchMode')) 'unknown HAGS support never written'
Assert-That (@($script:events | Where-Object { $_ -like 'RSS:*' }).Count -eq 0) 'unsupported RSS never changed'
Assert-That ($script:services['vmicguestinterface'].Status -eq 'Running') 'host-triggered service start survives Manual recovery'
Assert-That ([IO.File]::ReadAllText($script:configuration.ProgressPath) -match 'DONE_WARN\|') 'skips produce done-with-notes progress'

Initialize-Fixture 'required-failure'
$script:failRegistryName='HiberbootEnabled'
$result=Invoke-TaC9RpsWorker $script:configuration
Assert-That ($result.ExitCode -eq 1 -and $result.Status -eq 'Failed') 'required write failure exits nonzero'
Assert-That (@($result.Failures | Where-Object { $_ -match 'required registry failure' }).Count -eq 1) 'failure details retained'
Assert-That ([IO.File]::ReadAllText($script:configuration.ProgressPath) -match 'ERROR\|.*Fast Startup') 'individual failure uses nonterminal progress'
Assert-That ([IO.File]::ReadAllText($script:configuration.ProgressPath).Trim().Split("`n")[-1] -match '^FAIL\|') 'final failure is terminal'
$journal=[IO.File]::ReadAllText((Join-Path ([IO.Path]::GetDirectoryName($result.SnapshotPath)) 'journal.json')) | ConvertFrom-Json
Assert-That (@($journal.Attempted).Count -gt @($journal.Completed).Count) 'failed mutation remains covered by restore intent'

Initialize-Fixture 'power-rollback'
$script:failFixedImport=$true
$result=Invoke-TaC9RpsWorker $script:configuration
Assert-That ($result.ExitCode -eq 1) 'failed power replacement is not success'
Assert-That ($script:power[$script:fixedGuid] -eq 'ORIGINAL-V2-WITH-CUSTOM-VALUES' -and $script:activeGuid -eq $script:balancedGuid -and $script:power.Count -eq 2) 'failed power replacement rolls back existing V2 and active plan without copies'

Initialize-Fixture 'first-install'
$script:power.Remove($script:fixedGuid)
$result=Invoke-TaC9RpsWorker $script:configuration
$restore=[pscustomobject]@{ Mode='Restore'; ProgressPath=(Join-Path $script:caseRoot 'restore.txt'); BackupRoot=$script:caseRoot; SnapshotPath=$result.SnapshotPath }
$restored=Invoke-TaC9RpsWorker $restore
Assert-That ($restored.ExitCode -eq 0 -and -not $script:power.ContainsKey($script:fixedGuid) -and $script:power.Count -eq 1) 'restore removes only V2 created by this profile'

Initialize-Fixture 'validation'
$result=Invoke-TaC9RpsWorker $script:configuration
$snapshot=Read-TaC9RpsSnapshot $result.SnapshotPath $script:caseRoot
$invalid=Copy-Object $snapshot; $invalid.Operations[1].Path='HKLM:\SYSTEM\CurrentControlSet\Control\DeviceGuard'
Assert-Throws { Assert-TaC9RpsSnapshot $invalid $result.SnapshotPath $script:caseRoot } 'arbitrary registry target rejected'
$invalid=Copy-Object $snapshot; ($invalid.Operations | Where-Object Type -eq Service | Select-Object -First 1).Name='WinDefend'
Assert-Throws { Assert-TaC9RpsSnapshot $invalid $result.SnapshotPath $script:caseRoot } 'non-profile service target rejected'
$invalid=Copy-Object $snapshot; $invalid.Identity.UserSid='S-1-5-18'
Assert-Throws { Assert-TaC9RpsSnapshot $invalid $result.SnapshotPath $script:caseRoot } 'another user snapshot rejected'
Assert-Throws { Assert-TaC9RpsSnapshot $snapshot (Join-Path $fixtureRoot 'outside\snapshot.json') $script:caseRoot } 'legacy or outside backup root rejected'
$invalid=Copy-Object $snapshot; $invalid.Operations[0].Before.ExportFile='..\unrelated.pow'
Assert-Throws { Assert-TaC9RpsSnapshot $invalid $result.SnapshotPath $script:caseRoot } 'power path traversal rejected'
[IO.File]::AppendAllText($result.SnapshotPath,' ')
Assert-Throws { Read-TaC9RpsSnapshot $result.SnapshotPath $script:caseRoot } 'snapshot corruption detected'

# Generate actual standalone workers with the REAL function definitions, then parse
# and inspect them; never execute generated workers against this PC.
. $modulePath
. (Join-Path $projectRoot 'src\PremiumPersonalPreferences.ps1')
$script:LogsDir=Join-Path $fixtureRoot 'generation'
$script:ScriptsDir=Join-Path $fixtureRoot 'bundle\Scripts'
$planDirectory=Join-Path (Split-Path $script:ScriptsDir -Parent) 'Included Files\PowerPlan'
[IO.Directory]::CreateDirectory($planDirectory) | Out-Null
[IO.File]::WriteAllText((Join-Path $planDirectory 'TaC-_-9s_PowerPlan.pow'),'INERT-PACKAGED-FIXTURE')
foreach ($valorant in @($false,$true)) {
    $runner=New-TaC9ReviewedPersonalSettingsRunner -ProgressPath (Join-Path $fixtureRoot 'generated-progress.txt') -ValorantCompatible $valorant
    $tokens=$null; $errors=$null
    $ast=[Management.Automation.Language.Parser]::ParseFile($runner,[ref]$tokens,[ref]$errors)
    Assert-That (@($errors).Count -eq 0) 'generated standalone worker parses'
    $functionNames=@($ast.FindAll({ param($node) $node -is [Management.Automation.Language.FunctionDefinitionAst] },$true) | ForEach-Object Name)
    foreach ($required in @('Invoke-TaC9RpsWorker','Get-TaC9RpsInput','Set-TaC9RpsPower','Set-TaC9RpsPrintUserService','Get-TaC9ReviewedPersonalSettingsPlan','Read-TaC9RpsSnapshot')) { Assert-That ($functionNames -contains $required) ('worker embeds dependency: ' + $required) }
    foreach ($required in @('Add-TaC9RpsReferencePreferences','Assert-TaC9RpsReferencePreference','Set-TaC9RpsReferencePreference','Get-TaC9PreferenceDefinitions','New-TaC9Preference','New-TaC9PreferenceTarget','Get-TaC9PreferenceCapabilities','Test-TaC9PreferenceHags','Get-TaC9PreferenceDesired','Get-TaC9PreferenceIconPath','Set-TaC9PreferenceRegistryValue','Get-TaC9ClassicMenuOriginalKeys','Remove-TaC9ClassicMenuCreatedKeys','Set-TaC9RpsTscPolicy')) {
        Assert-That ($functionNames -contains $required) ('worker embeds profile dependency: '+$required)
    }
    Assert-That ($functionNames -notcontains 'Set-TaC9WindowsPreference') 'bulk worker cannot create independent Windows Settings undo receipts'
    $text=[IO.File]::ReadAllText($runner)
    Assert-That ($text -match 'exit \(\[int\]\$result.ExitCode\)') 'worker returns actual result exit code'
    Assert-That ($text -notmatch 'Set-ProcessMitigation|sfc\.exe|netsh|Disable-WindowsOptionalFeature|Remove-AppxPackage|powercfg.*hibernate') 'worker excludes unapproved legacy actions'
    Assert-That ($functionNames -contains 'Set-TaC9VbsBoot' -and $functionNames -contains 'Set-TaC9VcBoot' -and $functionNames -contains 'Get-TaC9VcRepairPlan') 'worker includes the virtualization and VALORANT planning/boot functions needed by the explicit choice'
    foreach($entry in 'Invoke-TaC9VbsProfile','Invoke-TaC9ValorantWindowsRepair','Invoke-TaC9ValorantWindowsRestore'){
        Assert-That ($functionNames -notcontains $entry) ('standalone action is outside the Personal Settings worker: '+$entry)
    }
    Assert-That ($text -match '/FeatureName:Recall /NoRestart' -and $text -notmatch '/FeatureName:(?!Recall)') 'feature servicing stays limited to Recall and never restarts Windows automatically'
}

# Validate the actual registry reader fails closed on an access error, rather than
# claiming the pre-existing value was absent. Override Get-Item only in this scope.
function Test-RegistryReadFailure {
    function Get-Item { param($LiteralPath,$ErrorAction); throw [UnauthorizedAccessException]::new('Fixture access denied') }
    Assert-Throws { & $originalRegistryReader 'HKLM:\Denied' 'Value' } 'registry access failure cannot become an absent-value snapshot'
}
Test-RegistryReadFailure

# C# compilation only: no SystemParametersInfo call occurs here.
& $originalInputInitializer
Assert-That ($null -ne ('TaC9.ReviewedInput' -as [type])) 'native input interop compiles without invoking it'
$report=[pscustomobject]@{ Passed=$script:checks; FixtureRoot=$fixtureRoot; PowerShellVersion=$PSVersionTable.PSVersion.ToString(); HostSettingsChanged=$false }
Write-TaC9RpsJson (Join-Path $fixtureRoot 'test-summary.json') $report
$report | ConvertTo-Json
