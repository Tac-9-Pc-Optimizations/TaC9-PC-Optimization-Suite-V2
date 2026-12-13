[CmdletBinding()]
param()
$ErrorActionPreference='Stop'
$project=Split-Path $PSScriptRoot -Parent
$testParent=Join-Path $project 'test-artifacts\gpu-first-install-action'
$testRoot=Join-Path $testParent ([guid]::NewGuid().ToString('N'))
$DebloatGpuFolder=Join-Path $testRoot 'package'
$supportRoot=Join-Path $testRoot 'logs'
foreach($path in @($DebloatGpuFolder,$supportRoot,(Join-Path $DebloatGpuFolder 'Display.Driver'),(Join-Path $DebloatGpuFolder 'NVI2'))){[void][IO.Directory]::CreateDirectory($path)}
foreach($name in @('setup.exe','setup.cfg','setup.nv','NVCleanstall.ini')){[IO.File]::WriteAllText((Join-Path $DebloatGpuFolder $name),'fixture only; never execute')}
$NpiExe=Join-Path $testRoot 'fixture-npi.exe'
$NpiProfile=Join-Path $testRoot 'fixture-profile.nip'
$NvCleanstallBundled=Join-Path $testRoot 'fixture-nvcleanstall.exe'
$DduExe=Join-Path $testRoot 'fixture-ddu.exe'
foreach($path in @($NpiExe,$NpiProfile,$NvCleanstallBundled,$DduExe)){[IO.File]::WriteAllText($path,'fixture only; never execute')}
$checks=0
function Check($Condition,[string]$Message){if(-not $Condition){throw $Message};$script:checks++}
# Log deletion has separate lifecycle coverage; this fixture only exercises
# install and profile routing and must never retire real diagnostic files.
function Test-TaC9GpuCleanCompletionEligibility { param($Action,$State,$Warnings,$OpenGlSelectionSkipped) $false }
$staged=Join-Path $testRoot 'staged-GPU.ps1'
& (Join-Path $project 'tools\Stage-V3-Gpu.ps1') -RetainedSource (Join-Path $project 'build\release\prepared-sources\TaC9 GPU Premium.ps1') -SourceRoot (Join-Path $project 'src') -OutputPath $staged
$tokens=$null;$errors=$null
$stagedAst=[Management.Automation.Language.Parser]::ParseFile($staged,[ref]$tokens,[ref]$errors)
Check ($errors.Count -eq 0) 'The integrated GPU source did not parse.'
function Find-Function($Ast,[string]$Name){
    $definitions=@($Ast.FindAll({param($n)$n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq $Name},$false))
    if($Name -eq 'Backup-TaC9NvidiaProfileIfNeeded' -and $definitions.Count -eq 2){return $definitions[-1]}
    if($definitions.Count -ne 1){throw ('Expected one function: '+$Name)}
    $definitions[0]
}
# Load only functions needed by the action. Never execute the staged script's UI,
# startup inventory, or native initialization at top level.
$actualNames=@(
 'New-TaC9AutoState','Read-TaC9AutoState','Save-TaC9AutoState',
 'Test-TaC9AutoInstallReady','Test-TaC9AutoVerifiedGameReadyState','Test-TaC9AutoCleanPackage',
 'Assert-TaC9DriverOnlyPackage','Confirm-TaC9NvGameReadyPackage','Complete-TaC9DriverOnlyInstall',
 'Test-TaC9AutoDduLogSuccess','Invoke-TaC9InstallPreparedDriver','Invoke-TaC9AutoNpiProfile',
 'Confirm-TaC9AutoNvidiaCompanionsAbsent','Get-TaC9AutoPreflight',
 'Assert-TaC9GpuInstallReady','Complete-TaC9GpuInstallBackup','Assert-TaC9GpuProfileMutationReady','Initialize-TaC9GpuInstallBackup','Assert-TaC9GpuRollbackReady',
 'Assert-TaC9GpuRecoveryFiles','Get-TaC9GpuManagedRecoveryBackup',
 'Get-TaC9PresentNvidiaDisplayDevices','Test-TaC9GpuToolsIdle','Assert-TaC9GpuToolsIdle',
 'Backup-TaC9NvidiaProfileIfNeeded','Initialize-TaC9PreviousDriverInstall',
 'Get-TaC9GpuDisplayWarnings','Get-TaC9GpuCompanionWarnings','Get-TaC9GpuProfileWarnings','Get-TaC9GpuCompletionWarnings',
 'Test-TaC9GpuDisplayStepFinished','Invoke-TaC9GpuDisplaySetupStep','Invoke-TaC9GpuBo7RebarRefresh'
)
foreach($name in $actualNames){$definition=Find-Function $stagedAst $name;. ([scriptblock]::Create($definition.Extent.Text))}
# Reuse only established leaf mocks, not the old fixture's setup, dispatch,
# test cases, or cleanup. The initializer and recovery/install guards above stay real.
$helperAst=[Management.Automation.Language.Parser]::ParseFile((Join-Path $project 'tests\Test-PremiumGpuNoInstallCheckpoint.ps1'),[ref]$tokens,[ref]$errors)
$mockNames=@(
 'Get-TaC9AutoStatePath','Get-TaC9AutoDataRoot','Get-TaC9PremiumSupportLogRoot',
 'Get-TaC9GpuRecoveryOperation','New-TaC9GpuRecoveryOperation','Set-TaC9GpuInstallRecoveryStage',
 'Save-TaC9GpuInstalledCheckpoint','Complete-TaC9GpuInstalledCheckpoint',
 'Get-TaC9PremiumAction','Write-TaC9PremiumChildProgress','Write-TaC9PremiumResult',
 'Invoke-TaC9AutoPauseUpdates','Restore-TaC9AutoUpdatePause','Get-TaC9AutoPersistedPause','Write-TaC9AutoLog',
 'Get-TaC9NvPackagePayloadAudit','Test-TaC9AutoDduRunning','Invoke-TaC9AutoGpuAppPreflight',
 'Update-TaC9AutoButtonState','Get-TaC9AutoNvidiaCompanionPackages','Refresh-TaC9HardwareHeader',
 'Set-TaC9AutoStage','Set-TaC9AutoUiStatus','Dismiss-TaC9AutomaticHdAudioDialog',
 'Start-Process','Wait-TaC9AutoDriverInstallVerification','Ensure-TaC9AutoNvidiaControlPanel',
 'Initialize-TaC9AutoControlPanelBackground','Copy-TaC9NpiPackageToDesktop',
 'Invoke-TaC9NvidiaTextProfileImport','Set-TaC9NvidiaProfileControlPanelSettings','Set-TaC9NvidiaPreferredRefreshRate',
 'Invoke-TaC9AutoNpiApplyBackground','Assert-TaC9GpuBo7ProfileApplied',
 'Set-TaC9AutoNpiAppliedMarker','Invoke-TaC9AdaptiveNvidiaDisplaySettings'
)
foreach($name in $mockNames){
    $definition=Find-Function $helperAst $name
    $mock=$definition.Extent.Text
    if($name -in @('Invoke-TaC9NvidiaTextProfileImport','Set-TaC9NvidiaProfileControlPanelSettings','Invoke-TaC9AdaptiveNvidiaDisplaySettings')){
        $actual=Find-Function $stagedAst $name
        $guard=$actual.Body.EndBlock.Statements[0].Extent.Text
        $expectedGuard=if($name -eq 'Invoke-TaC9AdaptiveNvidiaDisplaySettings'){'Assert-TaC9GpuInstallReady'}else{'Assert-TaC9GpuProfileMutationReady'}
        Check ($guard -match $expectedGuard) ('The staged boundary lacks its current-run mutation guard: '+$name)
        $offset=if($definition.Body.ParamBlock){$definition.Body.ParamBlock.Extent.EndOffset-$definition.Extent.StartOffset}else{$definition.Body.Extent.StartOffset-$definition.Extent.StartOffset+1}
        $mock=$mock.Insert($offset,"`r`n"+$guard+"`r`n")
    }
    . ([scriptblock]::Create($mock))
}
foreach($name in @('Start-TaC9AutoManualDdu','Invoke-TaC9AutomaticDduCleanup','Invoke-TaC9InstallPreparedDriver')){
    $definition=Find-Function $stagedAst $name
    Check ($definition.Body.EndBlock.Statements[0].Extent.Text -match '^Assert-TaC9GpuInstallReady') ('A staged install boundary lacks the current-run guard: '+$name)
}
$dduGuard=(Find-Function $stagedAst 'Start-TaC9AutoManualDdu').Body.EndBlock.Statements[1].Extent.Text
Check ($dduGuard -match 'Assert-TaC9DriverOnlyPackage') 'The notice driver package was not rechecked immediately before DDU.'
Check ((Find-Function $stagedAst 'Invoke-TaC9AutomaticNormalInstall').Extent.Text -match '(?s)Assert-TaC9DriverOnlyPackage.+Start-TaC9AutoManualDdu') 'The package validation path skipped the driver-only guard.'
$adapter=[IO.File]::ReadAllText((Join-Path $project 'src\PremiumGpuAction.ps1'))
Check ([IO.File]::ReadAllText($staged).Contains($adapter)) 'The staged engine does not contain the current action dispatcher.'
$adapterAst=[Management.Automation.Language.Parser]::ParseInput($adapter,[ref]$tokens,[ref]$errors)
foreach($node in @($adapterAst.FindAll({param($n)$n -is [Management.Automation.Language.ExitStatementAst]},$true))|Sort-Object {$_.Extent.StartOffset} -Descending){$adapter=$adapter.Remove($node.Extent.StartOffset,$node.Extent.EndOffset-$node.Extent.StartOffset).Insert($node.Extent.StartOffset,'return')}
$adapterBlock=[scriptblock]::Create($adapter)
$script:events=New-Object 'Collections.Generic.List[string]'
$script:TaC9AutoAppVersion='fixture'
$script:fixtureVersions=@{'32.0.15.1234'='512.34';'32.0.16.1742'='617.42'}
$script:noticeRequest=[pscustomobject]@{}
function Read-TaC9PremiumRequest { $script:noticeRequest }
function Restore-TaC9InstallDisplayModes {param($DryRun,$CustomOnly) $script:events.Add('restore-original-modes')}
$script:gpuId='PCI\VEN_10DE&DEV_1234'
$script:captures=0;$script:checkpointCalls=0
function Get-Process {param($Name,$ErrorAction) @()}
function Test-TaC9AutoAdministrator {$true}
function Test-TaC9AutoSafeMode {$false}
function Get-CimInstance {
    param($ClassName,$Filter,$ErrorAction)
    if($ErrorAction -ne 'Stop'){throw 'GPU identity/provider inventory must fail on query errors.'}
    switch($ClassName){
        'Win32_PnPEntity' {
            [pscustomobject]@{Present=$true;PNPDeviceID=$script:gpuId;PNPClass='Display';CompatibleID=@('PCI\CC_030000')}
        }
        'Win32_PnPSignedDriver' {
            Check ($Filter -eq "DeviceClass = 'DISPLAY'") 'Provider query was not restricted to display drivers.'
            if($script:scenario -eq 'unbound'){return}
            [pscustomobject]@{DeviceID=$script:gpuId;DriverProviderName='Microsoft';DriverVersion='10.0.26100.1'}
        }
        default {throw ('Unexpected native inventory requested: '+$ClassName)}
    }
}
function New-TaC9GpuPreviousDriverRecord {param($Root)$script:captures++;throw 'A Microsoft/unbound driver must never become a previous NVIDIA driver record.'}
function Get-TaC9AutoCurrentDriverVersion {if((Read-TaC9AutoState).DriverInstalled){if($script:scenario -eq 'wrong-active'){'32.0.15.1234'}else{$script:fixtureDriver}}else{$null}}
function Invoke-TaC9AutomaticNormalInstall {
    Assert-TaC9GpuInstallReady
    Check ($script:TaC9GpuInstallStart.NoNvidiaDriver -and -not $script:TaC9GpuInstallRecoveryPath) 'Fresh install was not authorized by actual PCI/provider detection.'
    Check ($script:TaC9ChooseDriverVersion -eq ($script:action -eq 'auto-select')) 'Auto Select did not retain its explicit version-selection mode.'
    $script:events.Add('package')
    $state=Read-TaC9AutoState
    Check (-not $state.DriverInstalled -and -not $state.DduVerified -and -not $state.PackageReady) 'The fresh dispatcher reused prior completion flags.'
    $state.DriverBefore=Get-TaC9AutoCurrentDriverVersion
    $state.PackageReady=$true;$state.DriverSelectionVerified=$true
    $state.SelectedDriverBranch='Game Ready';$state.SelectedDriverCertification='WHQL'
    $state.SelectedDriverType='DCH';$state.SelectedDriverVersion='512.34';$state.SelectedDriverCompatibility='Fixture PCI-compatible'
    if ($script:TaC9DriverOnly61742) {
        $state.SelectedDriverVersion='617.42'
        $state.SelectedDriverPlatform='desktop'
        $state.SelectedDriverPackage='617.42-desktop-win10-win11-64bit-international-dch-whql'
        $state.NvCleanstallPackageVerified=$true
        $script:TaC9DriverOnlySelection=[pscustomobject]@{Version='617.42';Platform='desktop';PackageName=$state.SelectedDriverPackage;DeviceCode='1234'}
        $setupVersion=if ($script:scenario -eq 'wrong-setup') {'621.24'}else{'617.42'}
        $infVersion=if ($script:scenario -eq 'wrong-inf') {'32.0.16.2124'}else{'32.0.16.1742'}
        [IO.File]::WriteAllText((Join-Path $DebloatGpuFolder 'setup.cfg'),('<setup version="'+$setupVersion+'"/>'))
        [IO.File]::WriteAllText((Join-Path $DebloatGpuFolder 'ListDevices.txt'),'Package name: GeForce "NSD": {"State":"0"} "DCH": {"State":"1"}')
        [IO.File]::WriteAllLines((Join-Path $DebloatGpuFolder 'Display.Driver\nvfixture.inf'),@('[Version]',('DriverVer = 12/13/2026, '+$infVersion),'PCI\VEN_10DE&DEV_1234'))
        Assert-TaC9DriverOnlyPackage -Folder $DebloatGpuFolder -State $state
    }
    if($script:scenario -eq 'bad-selection'){$state.SelectedDriverCertification='wrong'}
    Save-TaC9AutoState $state
}
function Invoke-TaC9AutomaticDduCleanup {
    Assert-TaC9GpuInstallReady
    $state=Read-TaC9AutoState
    if(-not (Test-TaC9AutoVerifiedGameReadyState $state) -or -not (Test-TaC9AutoCleanPackage $DebloatGpuFolder)){throw 'Fixture DDU boundary refused an unverified NVIDIA package.'}
    $script:events.Add('ddu')
    $log=Join-Path $testRoot 'fresh-ddu.xml'
    $messages=if($script:scenario -eq 'bad-ddu-log'){'<Log><Message>GPU: Nvidia</Message></Log>'}else{'<Log><Message>GPU: Nvidia</Message><Message>Clean uninstall completed!</Message><Message>Successfully saved log to file!</Message></Log>'}
    [IO.File]::WriteAllText($log,$messages)
    if(-not (Test-TaC9AutoDduLogSuccess $log)){throw 'Fixture DDU completion was not verified.'}
    $state.DduVerified=$script:scenario -ne 'unverified-ddu'
    $state.DduCompletedUtc=[datetime]::UtcNow.ToString('o')
    Save-TaC9AutoState $state
    [pscustomobject]@{Success=$state.DduVerified;SelectionOnly=$false}
}
function Read-TaC9GpuGlobalRebarState {param($NpiExecutable)[pscustomobject]@{RebarValue=1;SettingLocation=0;IsCurrentPredefined=1}}
function Set-TaC9GpuBo7RebarProfileValue {param($NpiExecutable,$Value)$script:events.Add('bo7-save-'+$Value);[pscustomobject]@{NativeStatuses=@{Save=0}}}
function Read-TaC9GpuBo7ProfileState {param($NpiExecutable,$ExpectedRebarValue)[pscustomobject]@{RebarValue=$ExpectedRebarValue;NativeStatuses=@{Read=0}}}
Add-Type 'public static class TaC9WindowTools { public static void StartHdAudioDialogGuard() {} public static int StopHdAudioDialogGuard() { return 0; } }'
function Run-FirstInstall([string]$Action,[string]$Mode='basic'){
    $script:action=$Action;$script:scenario=$Mode;$script:events.Clear();$script:results=@()
    $script:captures=0;$script:checkpointCalls=0;$script:TaC9AutoBusy=$false;$script:TaC9PremiumLastProgress=0
    $script:TaC9SessionAutoState=$null
    $script:TaC9GpuInstallStart=[pscustomobject]@{NoNvidiaDriver=$true;NvidiaDevices=@('stale')}
    $script:TaC9GpuInstallRecoveryPath='stale'
    $script:TaC9GpuDetection=[pscustomobject]@{IsNvidia=$true;Name='NVIDIA display adapter (driver not installed)'}
    $script:gpuId=if($Mode -eq 'non-nvidia'){'PCI\VEN_1002&DEV_1234'}else{'PCI\VEN_10DE&DEV_1234'}
    & $adapterBlock
    Check ($null -eq $script:TaC9GpuInstallStart -and $null -eq $script:TaC9GpuInstallRecoveryPath) ('Install context leaked after '+$Action+'/'+$Mode)
    Check ($captures -eq 0 -and $checkpointCalls -eq 0) 'A fresh install saved a fake driver record or called a checkpoint helper.'
    Check (@(Get-ChildItem -LiteralPath (Join-Path $testRoot 'Backups\GPU Recovery') -Directory).Count -eq 0) 'Fresh install created a previous-driver backup directory.'
    $blocked=$false;try{Assert-TaC9GpuInstallReady}catch{$blocked=$true}
    Check $blocked 'The completed/failed action left permission to mutate GPU without a record.'
}
$flags=@('TAC9_GPU_AUTO_VALIDATE_PACKAGE_ONLY','TAC9_GPU_AUTO_VALIDATE_MANUAL_DDU_FLOW','TAC9_GPU_AUTO_VALIDATE_DDU_SELECTION_ONLY','TAC9_GPU_DISPLAY_DRY_RUN')
$previousFlags=@{}
foreach($flag in $flags){$previousFlags[$flag]=[Environment]::GetEnvironmentVariable($flag,'Process');[Environment]::SetEnvironmentVariable($flag,$null,'Process')}
try {
    foreach($action in @('auto-start','auto-select')){
        foreach($mode in @('basic','unbound')){
            Run-FirstInstall $action $mode
            Check ($results.Count -eq 1 -and $results[0].success -and $results[0].code -eq 0) ('First install failed: '+$action+'/'+$mode+' '+($results.message -join '|'))
            $state=Read-TaC9AutoState
            Check ($state.Status -eq 'Completed' -and $state.Stage -eq 'Completed' -and $state.DriverInstalled -and $state.ControlPanelReady -and $state.ProfileApplied -and $state.DisplaySettingsApplied) 'A first install skipped a required completion stage.'
            Check (-not $state.DriverBefore -and $state.DriverAfter -eq '32.0.15.1234') 'A first install used Microsoft version as the previous NVIDIA driver.'
            Check ($script:TaC9PremiumLastProgress -eq 100 -and $results[0].data.currentRun) 'Successful first install did not finish the current run at 100%.'
            foreach($stage in @('package','ddu','driver','control-panel-init','profile-import','profile-opengl','bo7-save-1','bo7-save-0','profile-apply','profile-marker','display')){Check ($events -contains $stage) ('First install missed stage '+$stage)}
        }
        Run-FirstInstall $action 'profile-opengl-skipped'
        $state=Read-TaC9AutoState
        Check ($results.Count -eq 1 -and $results[0].success -and $results[0].code -eq 0 -and $results[0].data.warning -and $script:TaC9PremiumLastProgress -eq 100) ('Unidentified OpenGL GPU stopped a Microsoft Basic Display first install: '+$action)
        Check ($state.Status -eq 'CompletedWithWarnings' -and $state.Stage -eq 'Completed' -and $state.DriverInstalled -and $state.ControlPanelReady -and $state.ProfileApplied -and $state.DisplaySettingsApplied -and -not $state.LastError) ('OpenGL fallback lost a required first-install completion stage: '+$action)
        foreach($stage in @('package','ddu','driver','control-panel-init','profile-import','profile-opengl','bo7-save-1','bo7-save-0','profile-apply','profile-bo7','profile-marker','display')){Check ($events -contains $stage) ('First-install OpenGL fallback skipped '+$stage)}
        Check ($events.IndexOf('bo7-save-1') -lt $events.IndexOf('bo7-save-0') -and $events.IndexOf('bo7-save-0') -lt $events.IndexOf('profile-apply') -and $events.IndexOf('profile-apply') -lt $events.IndexOf('profile-opengl') -and $events.IndexOf('profile-opengl') -lt $events.IndexOf('profile-refresh') -and $events.IndexOf('profile-refresh') -lt $events.LastIndexOf('profile-bo7') -and $events.LastIndexOf('profile-bo7') -lt $events.IndexOf('profile-marker') -and $events.IndexOf('profile-marker') -lt $events.IndexOf('display') -and $events.IndexOf('display') -lt $events.IndexOf('final-refresh')) 'OpenGL fallback reordered BO7, background Apply, saved readback, or final refresh verification.'
        Check (@($results[0].data.profileWarnings).Count -eq 1 -and @($results[0].data.warnings).Count -eq 1 -and @($state.NvidiaProfileWarnings).Count -eq 1 -and $results[0].message -match 'left unchanged') 'First-install OpenGL fallback warning did not reach the final result and state.'
        Check (@($results[0].data.displayWarnings).Count -eq 0 -and $results[0].data.displaySettingsApplied) 'OpenGL fallback incorrectly reported a failed monitor configuration.'
        Run-FirstInstall $action 'profile-preview-warning'
        $state=Read-TaC9AutoState
        Check ($results.Count -eq 1 -and $results[0].success -and $results[0].data.warning -and $state.Status -eq 'CompletedWithWarnings' -and $state.DriverInstalled -and $state.ProfileApplied -and $state.DisplaySettingsApplied) ('Unavailable preview mode must finish remaining first-install stages: '+$action)
        Check ($results[0].message -match 'advanced 3D image settings' -and @($state.NvidiaProfileWarnings).Count -eq 1 -and @($results[0].data.profileWarnings).Count -eq 1) 'First-install preview-mode note must reach final result and state.'
        Check (($events -contains 'profile-marker') -and ($events -contains 'display') -and ($events -contains 'final-refresh')) 'Preview-mode note must not skip profile marker, monitor setup, or final refresh verification.'
        Run-FirstInstall $action 'profile-refresh-failure'
        $state=Read-TaC9AutoState
        Check ($results.Count -eq 1 -and -not $results[0].success -and $results[0].code -eq 12 -and -not $state.ProfileApplied -and $state.Status -eq 'Failed') ('Failed refresh persistence reported completed first install: '+$action)
        Check (($events -contains 'profile-apply') -and ($events -contains 'profile-refresh') -and -not ($events -contains 'profile-marker') -and -not ($events -contains 'display')) ('Refresh failure did not stop after background Apply and before applied marker: '+$action)
        Run-FirstInstall $action 'final-refresh-failure'
        $state=Read-TaC9AutoState
        Check ($results.Count -eq 1 -and -not $results[0].success -and $results[0].code -eq 12 -and $state.Status -eq 'Failed' -and -not $state.CompletedUtc) ('Failed final refresh reported completed first install: '+$action)
        Check (($events -contains 'display') -and ($events -contains 'final-refresh') -and $events.IndexOf('display') -lt $events.IndexOf('final-refresh')) ('Final refresh verification did not follow display setup: '+$action)
        foreach($mode in @('bad-selection','bad-clean-package','bad-ddu-log','unverified-ddu','driver-failure','driver-verification-failure','non-nvidia')){
            Run-FirstInstall $action $mode
            Check ($results.Count -eq 1 -and -not $results[0].success -and $results[0].code -eq 12) ('Unsafe first install reported success: '+$action+'/'+$mode)
            Check (-not ($events -contains 'profile-import') -and -not ($events -contains 'display')) ('Failed first install reached profile/display writes: '+$mode)
            if($mode -in @('bad-selection','bad-clean-package','bad-ddu-log','unverified-ddu','non-nvidia')){Check (-not ($events -contains 'driver')) ('Unverified cleanup/package reached the driver installer: '+$mode)}
            if($mode -eq 'non-nvidia'){Check ($events.Count -eq 0) 'Non-NVIDIA hardware reached package or update-pause operations.'}
        }
    }
    foreach ($bad in @('617.42-driver-ONLY','621.24-driver-only','',42,@('617.42-driver-only'),$null)) {
        $script:noticeRequest=[pscustomobject]@{nvidiaUpdate=$bad}
        Run-FirstInstall 'auto-select'
        Check ($results.Count -eq 1 -and -not $results[0].success -and $events.Count -eq 0) 'A malformed driver-only request reached hardware preparation.'
    }
    $script:noticeRequest=[pscustomobject]@{nvidiaUpdate='617.42-driver-only'}
    foreach ($action in @('npi','auto-start','gpu-restore')) {
        Run-FirstInstall $action
        Check (-not $results[0].success -and $events.Count -eq 0) 'A 617.42 driver-only request reached another action.'
    }
    foreach ($mode in @('wrong-setup','wrong-inf','wrong-active','basic')) {
        Run-FirstInstall 'auto-select' $mode
        Check (-not (($events -join ',') -match 'profile|display|refresh|bo7')) 'The driver-only route attempted extra GPU tuning or a profile change.'
        if ($mode -eq 'basic') {
            Check ($results.Count -eq 1 -and $results[0].success -and $results[0].data.driverOnly -and $results[0].data.driver -ceq '32.0.16.1742') ('Driver-only receipt failed: '+$results[0].message)
            Check ($events -contains 'driver' -and $events -contains 'restore-original-modes' -and -not $results[0].data.audit.profileApplied -and -not $results[0].data.displaySettingsAttempted) 'Driver-only audit or saved display mode restoration is incorrect.'
        } else {
            Check (-not $results[0].success -and $results[0].message -match '617\.42') ('617.42 did not reject mismatch: '+$mode+' '+$results[0].message)
            if ($mode -ne 'wrong-active') {Check (-not ($events -contains 'ddu')) 'A package mismatch reached DDU.'}
        }
    }
    Write-Output ('Staged first-install actions passed: {0} checks; actual dispatch, initializer, install guards, package/DDU readiness, installer/profile workflow; native GPU/process boundaries mocked.' -f $checks)
} finally {
    foreach($flag in $flags){[Environment]::SetEnvironmentVariable($flag,$previousFlags[$flag],'Process')}
    $resolved=[IO.Path]::GetFullPath($testRoot)
    if(-not $resolved.StartsWith([IO.Path]::GetFullPath($testParent).TrimEnd('\')+'\',[StringComparison]::OrdinalIgnoreCase)){throw 'Unsafe fixture cleanup path.'}
    if(Test-Path -LiteralPath $resolved){Remove-Item -LiteralPath $resolved -Recurse -Force}
}
