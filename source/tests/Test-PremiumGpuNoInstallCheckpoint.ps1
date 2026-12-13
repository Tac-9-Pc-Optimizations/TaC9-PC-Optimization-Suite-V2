[CmdletBinding()]
param()
$ErrorActionPreference='Stop'
$project=Split-Path $PSScriptRoot -Parent
$testParent=Join-Path $project 'test-artifacts\gpu-no-install-checkpoint'
$testRoot=Join-Path $testParent ([guid]::NewGuid().ToString('N'))
$backup=Join-Path $testRoot 'Backups\GPU Recovery\0123456789abcdef0123456789abcdef'
$DebloatGpuFolder=Join-Path $testRoot 'package'
$supportRoot=Join-Path $testRoot 'logs'
foreach($path in @((Join-Path $backup 'payload'),$DebloatGpuFolder,$supportRoot,(Join-Path $DebloatGpuFolder 'Display.Driver'),(Join-Path $DebloatGpuFolder 'NVI2'))){[void][IO.Directory]::CreateDirectory($path)}
foreach($name in @('setup.exe','setup.cfg','setup.nv','NVCleanstall.ini')){[IO.File]::WriteAllText((Join-Path $DebloatGpuFolder $name),'fixture only')}
$NpiExe=Join-Path $testRoot 'fixture-npi.exe';$NpiProfile=Join-Path $testRoot 'fixture-profile.nip'
foreach($path in @($NpiExe,$NpiProfile)){[IO.File]::WriteAllText($path,'fixture only; never execute')}
$NpiBundledExe=$NpiExe;$NpiBundledProfile=$NpiProfile
$inventory=[pscustomobject]@{identity=[pscustomobject]@{machineGuid='fixture-machine';userSid='fixture-user'};gpu=@([pscustomobject]@{DriverVersion='32.0.15.1234';PNPDeviceID='PCI\VEN_10DE&DEV_1234'})}
$inventory|ConvertTo-Json -Depth 5|Set-Content -LiteralPath (Join-Path $backup 'payload\inventory.json') -Encoding UTF8
$legacy=@((Join-Path $testRoot 'state.json'),(Join-Path $backup 'recovery-operation.json'),(Join-Path $backup 'installed-checkpoint.json'))
foreach($path in $legacy){[IO.File]::WriteAllText($path,'{"Status":"Failed","Stage":"Failed","stage":"AwaitingInstallRestart","DduVerified":true,"DriverInstalled":true,"ProfileApplied":true,"LastError":"old checkpoint failure"}')}
$legacyHashes=@{};foreach($path in $legacy){$legacyHashes[$path]=(Get-FileHash -LiteralPath $path).Hash}
$checks=0
function Check($Condition,[string]$Message){if(-not $Condition){throw $Message};$script:checks++}
function Test-TaC9GpuCleanCompletionEligibility { param($Action,$State,$Warnings,$OpenGlSelectionSkipped) $false }
$tokens=$null;$errors=$null
$retained=[Management.Automation.Language.Parser]::ParseFile((Join-Path $project 'build\release\prepared-sources\TaC9 GPU Premium.ps1'),[ref]$tokens,[ref]$errors)
Check ($errors.Count -eq 0) 'Retained engine syntax failed.'
foreach($name in @('New-TaC9AutoState','Read-TaC9AutoState','Save-TaC9AutoState','Test-TaC9AutoInstallReady','Test-TaC9AutoVerifiedGameReadyState','Test-TaC9AutoCleanPackage','Invoke-TaC9InstallPreparedDriver','Invoke-TaC9AutoNpiProfile','Confirm-TaC9AutoNvidiaCompanionsAbsent')){
    $definition=@($retained.FindAll({param($n)$n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq $name},$false))
    Check ($definition.Count -eq 1) ('Missing retained function: '+$name)
    . ([scriptblock]::Create($definition[0].Extent.Text))
}
. (Join-Path $project 'src\PremiumGpuRollback.ps1')
. (Join-Path $project 'src\PremiumGpuStandaloneProfile.ps1')
$ownerAst=[Management.Automation.Language.Parser]::ParseFile((Join-Path $project 'src\PremiumGpuRecoveryJournal.ps1'),[ref]$tokens,[ref]$errors)
$owner=$ownerAst.Find({param($n)$n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq 'Assert-TaC9GpuRecoveryOwner'},$false)
. ([scriptblock]::Create($owner.Extent.Text))
$adapter=[IO.File]::ReadAllText((Join-Path $project 'src\PremiumGpuAction.ps1'))
$adapterAst=[Management.Automation.Language.Parser]::ParseInput($adapter,[ref]$tokens,[ref]$errors)
Check ($errors.Count -eq 0) 'Action syntax failed.'
foreach($node in @($adapterAst.FindAll({param($n)$n -is [Management.Automation.Language.ExitStatementAst]},$true))|Sort-Object {$_.Extent.StartOffset} -Descending){$adapter=$adapter.Remove($node.Extent.StartOffset,$node.Extent.EndOffset-$node.Extent.StartOffset).Insert($node.Extent.StartOffset,'return')}
$adapterBlock=[scriptblock]::Create($adapter)
$script:TaC9AutoAppVersion='13.0.9.3';$script:TaC9SessionAutoState=$null;$script:TaC9AutoBusy=$false
$script:events=New-Object 'Collections.Generic.List[string]'
$script:scenario='normal';$script:action='auto-start';$script:results=@();$script:captures=0;$script:checkpointCalls=0
$script:fixtureDriver='32.0.16.1742'
$script:fixtureVersions=@{'32.0.15.1234'='512.34';'32.0.16.1742'='617.42';'32.0.16.2101'='621.01'}
function Get-Process{param($Name,$ErrorAction) if($script:scenario -eq 'tools-busy'){[pscustomobject]@{Name='NVCleanstall'}}else{@()}}
function Get-TaC9AutoStatePath{throw 'An obsolete state.json path was requested.'}
function Get-TaC9AutoDataRoot{$testRoot}
function Get-TaC9PremiumSupportLogRoot{$supportRoot}
function Get-TaC9GpuRecoveryHostIdentity{[pscustomobject]@{machineGuid='fixture-machine';userSid='fixture-user';bootUtc='same-boot-as-old-operation'}}
function Get-TaC9GpuManagedRecoveryBackup{param([switch]$ForStatus) $null=Assert-TaC9GpuRecoveryOwner $backup;return $backup}
function Get-TaC9PresentNvidiaDisplayDevices{'PCI\VEN_10DE&DEV_1234'}
function Get-CimInstance { param($ClassName,$Filter,$ErrorAction) if($ClassName -ne 'Win32_PnPSignedDriver' -or $Filter -ne "DeviceClass = 'DISPLAY'" -or $ErrorAction -ne 'Stop'){throw 'Unexpected driver-provider inventory query.'};[pscustomobject]@{DeviceID='PCI\VEN_10DE&DEV_1234';DriverProviderName='NVIDIA';DriverVersion=$script:fixtureDriver} }
function Get-TaC9NvidiaPublicVersion($Version){Check ($script:fixtureVersions.ContainsKey([string]$Version)) ('Unexpected fixture driver version: '+$Version);$script:fixtureVersions[[string]$Version]}
function New-TaC9GpuPreviousDriverRecord{
    param($Root,$ExpectedGpu)
    Check ($Root -eq (Join-Path $testRoot 'Backups\GPU Recovery')) 'Capture targeted an unowned backup root.'
    Check ($script:events.Contains('package') -and -not $script:events.Contains('ddu')) 'Automatic driver capture did not wait for package preparation or ran after DDU.'
    Check (@($ExpectedGpu).Count -eq 1 -and $ExpectedGpu[0].DriverVersion -eq $script:fixtureDriver -and $ExpectedGpu[0].PNPDeviceID -eq 'PCI\VEN_10DE&DEV_1234') 'Deferred capture did not pass the checked pre-install driver identity.'
    $script:captures++;$script:events.Add('record')
    $captured=[pscustomobject]@{identity=$inventory.identity;gpu=@([pscustomobject]@{DriverVersion=$script:fixtureDriver;PNPDeviceID='PCI\VEN_10DE&DEV_1234'})}
    $captured|ConvertTo-Json -Depth 5|Set-Content -LiteralPath (Join-Path $backup 'payload\inventory.json') -Encoding UTF8
    [pscustomobject]@{retentionComplete=$true;backupPath=$backup}
}
function Get-TaC9GpuRecoveryOperation{$script:checkpointCalls++;throw 'Old operation read.'}
function New-TaC9GpuRecoveryOperation{$script:checkpointCalls++;throw 'Operation checkpoint created.'}
function Set-TaC9GpuInstallRecoveryStage{$script:checkpointCalls++;throw 'Operation checkpoint advanced.'}
function Save-TaC9GpuInstalledCheckpoint{$script:checkpointCalls++;throw 'Install checkpoint written.'}
function Complete-TaC9GpuInstalledCheckpoint{$script:checkpointCalls++;throw 'Restart checkpoint verified.'}
function Get-TaC9PremiumAction{$script:action}
function Read-TaC9PremiumRequest{[pscustomobject]@{}}
function Write-TaC9PremiumChildProgress($Percent,$Stage,$Detail){$script:TaC9PremiumLastProgress=$Percent}
function Write-TaC9PremiumResult($Success,$Message,$Data,$Code){$script:results+=[pscustomobject]@{success=$Success;message=$Message;data=$Data;code=$Code}}
function Get-TaC9AutoPreflight{[pscustomobject]@{Success=$true;Problems=@();Detection=[pscustomobject]@{Name='Fixture NVIDIA'}}}
function Invoke-TaC9AutoPauseUpdates{$script:events.Add('pause');[pscustomobject]@{OwnsPause=$true;Reason='fixture'}}
function Restore-TaC9AutoUpdatePause{param($Pause)}
function Get-TaC9AutoPersistedPause{[pscustomobject]@{OwnsPause=$true;Reason='fixture'}}
function Write-TaC9AutoLog{param($Message)}
function Get-TaC9AutoCurrentDriverVersion{$script:fixtureDriver}
function Get-TaC9NvPackagePayloadAudit{param($Folder)[pscustomobject]@{Valid=($script:scenario -ne 'bad-clean-package')}}
function Invoke-TaC9AutomaticNormalInstall{
    $script:events.Add('package');$state=Read-TaC9AutoState
    Check (-not $state.DriverInstalled -and -not $state.DduVerified -and -not $state.PackageReady -and -not $state.ProfileApplied) 'Fresh action reused completed flags.'
    if($script:scenario -eq 'package-failure'){throw 'Fixture package failure.'}
    $state.PackageReady=$true;$state.DriverSelectionVerified=$true;$state.SelectedDriverBranch='Game Ready';$state.SelectedDriverCertification='WHQL';$state.SelectedDriverType='DCH';$state.SelectedDriverVersion=$(if($script:action -eq 'gpu-restore'){$script:TaC9RollbackDriverVersion}elseif($script:scenario -eq 'same-version'){'617.42'}else{'621.01'});$state.SelectedDriverCompatibility='Fixture compatible'
    Save-TaC9AutoState $state
}
function Invoke-TaC9AutomaticDduCleanup{
    # Production Start-TaC9AutoManualDdu/cleanup guards commit the deferred
    # snapshot before DDU. Exercise that real guard at this mocked boundary.
    Assert-TaC9GpuInstallReady
    $script:events.Add('ddu');$state=Read-TaC9AutoState
    if($script:scenario -eq 'ddu-failure'){throw 'Fixture DDU failure.'}
    $state.DduVerified=($script:scenario -ne 'unverified-ddu');$state.DduCompletedUtc='2026-09-09T15:00:00Z'
    Save-TaC9AutoState $state
    if($state.DduVerified){[void](Confirm-TaC9AutoNvidiaCompanionsAbsent -Phase 'After DDU')}
    [pscustomobject]@{Success=$state.DduVerified;SelectionOnly=$false}
}
function Test-TaC9AutoDduRunning{$false}
function Invoke-TaC9AutoGpuAppPreflight{}
function Update-TaC9AutoButtonState{}
function Get-TaC9AutoNvidiaCompanionPackages {
    $afterInstall=[bool](Read-TaC9AutoState).DriverInstalled
    if($script:scenario -eq 'companion-all') {
        foreach($name in @('NVIDIA App','GeForce Experience','NVIDIA FrameView SDK','NVIDIA Video Effects','NVIDIA Broadcast')){[pscustomobject]@{DisplayName=$name;DisplayVersion='1.0';RegistryPath=('Registry::HKEY_LOCAL_MACHINE\Fixture\'+$name);Publisher='NVIDIA Corporation'}}
        return
    }
    if($script:scenario -eq 'companion-leftover' -or $script:scenario -eq 'companion-changed' -or ($script:scenario -eq 'companion-new' -and $afterInstall)) {
        [pscustomobject]@{DisplayName='NVIDIA Video Effects 0.7.6';DisplayVersion=$(if($script:scenario -eq 'companion-changed' -and $afterInstall){'0.8.0'}else{'0.7.6'});RegistryPath='Registry::HKEY_LOCAL_MACHINE\Fixture\VideoEffects';Publisher='NVIDIA Corporation'}
    }
}
function Refresh-TaC9HardwareHeader{}
function Set-TaC9AutoStage($State,$Stage,$Message,$Percent){$State.Stage=$Stage;Save-TaC9AutoState $State}
function Set-TaC9AutoUiStatus{param($Text,$Percent,$Stage)}
function Dismiss-TaC9AutomaticHdAudioDialog{param($RelatedProcess)}
function Start-Process{
    param($FilePath,$ArgumentList,$WorkingDirectory,[switch]$PassThru)
    Check ($FilePath -eq (Join-Path $DebloatGpuFolder 'setup.exe')) 'Unexpected process requested.'
    $script:events.Add('driver');[pscustomobject]@{HasExited=$true;ExitCode=$(if($script:scenario -eq 'driver-failure'){87}else{0})}
}
function Wait-TaC9AutoDriverInstallVerification{
    param($SelectedVersion)
    if($script:scenario -eq 'driver-verification-failure'){throw 'Fixture driver verification failure.'}
    $installed=@($script:fixtureVersions.Keys|Where-Object {$script:fixtureVersions[$_] -eq $SelectedVersion})
    Check ($installed.Count -eq 1) 'Unknown target selected by the fixture installer.'
    $script:fixtureDriver=$installed[0]
    [pscustomobject]@{Expected=$SelectedVersion;Current=$script:fixtureDriver}
}
function Ensure-TaC9AutoNvidiaControlPanel{
    $lockDenied=$false;$probe=$null
    try{$probe=[IO.File]::Open((Join-Path $testRoot 'Backups\GPU Recovery\workflow.lock'),[IO.FileMode]::Open,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)}catch{$lockDenied=$true}finally{if($probe){$probe.Dispose()}}
    Check $lockDenied 'GPU initialization ran without the exclusive workflow lock.'
    $script:events.Add('control-panel')
    if($script:scenario -eq 'control-panel-install-failure'){throw 'Fixture Control Panel install failure.'}
    $true
}
function Initialize-TaC9AutoControlPanelBackground{
    $script:events.Add('control-panel-init')
    Check (-not (Read-TaC9AutoState).ControlPanelReady) 'Control Panel marked ready before background initialization.'
    if($script:scenario -eq 'control-panel-init-failure'){
        $inner=New-Object InvalidOperationException 'Fixture Control Panel background initialization failure.'
        $inner.Data['TaC9GpuBackgroundUiDiagnostics']='fixture CP details'
        throw (New-Object InvalidOperationException -ArgumentList @('Fixture Control Panel initialization wrapper.',$inner))
    }
    [pscustomobject]@{Success=$true;Initialized=$true;Closed=$true}
}
function Copy-TaC9NpiPackageToDesktop{[pscustomobject]@{Success=$false}}
function Invoke-TaC9NvidiaTextProfileImport{
    param($NpiExecutable,$ProfilePath,[switch]$ProfileOnly)
    Check ($NpiExecutable -eq $NpiExe -and $ProfilePath -eq $NpiProfile) 'Profile import selected an unowned fixture path.'
    Check ($ProfileOnly.IsPresent -eq ($script:action -eq 'npi')) 'Only standalone Apply may request exact profile-only import.'
    if($ProfileOnly){Assert-TaC9GpuProfileMutationReady}
    $script:events.Add('profile-import')
    if($script:scenario -eq 'profile-import-failure'){throw 'Fixture profile import failure.'}
    [pscustomobject]@{Success=$true;Profile=$ProfilePath;NpiVersion='fixture'}
}
function Set-TaC9NvidiaProfileControlPanelSettings{
    param($NpiExecutable)
    Check ($NpiExecutable -eq $NpiExe) 'OpenGL settings selected an unowned fixture path.'
    $script:events.Add('profile-opengl')
    if($script:scenario -eq 'profile-opengl-failure'){throw 'Fixture OpenGL profile failure.'}
    $script:events.Add('profile-refresh')
    Check (-not (Read-TaC9AutoState).ProfileApplied) 'Refresh rate marked applied before final native verification.'
    if($script:scenario -eq 'profile-refresh-failure'){throw 'Fixture preferred refresh verification failure.'}
    $refresh=[pscustomobject]@{Success=$true;Verified=$true;Value=0;Setting='Application-controlled';ProfileCount=2}
    $advanced=[pscustomobject]@{Success=$true;Verified=$true;Skipped=$false;Warning=''}
    if($script:scenario -eq 'profile-preview-warning'){
        $warning='NVIDIA Control Panel could not confirm "Use the advanced 3D image settings". Select that option and click Apply.'
        $advanced=[pscustomobject]@{Success=$false;Verified=$false;Skipped=$true;Warning=$warning}
        return [pscustomobject]@{Success=$true;Skipped=$true;Warning=$warning;OpenGlSelectionSkipped=$false;OpenGlGpuName='Fixture NVIDIA';PreferredRefreshRate=$refresh;Advanced3DPreview=$advanced}
    }
    if($script:scenario -eq 'profile-opengl-skipped'){
        return [pscustomobject]@{Success=$false;Skipped=$true;Warning='OpenGL GPU selection was left unchanged; NVIDIA keeps its existing/default choice. Fixture GPU could not be identified.';OpenGlSelectionSkipped=$true;OpenGlGpuName='unchanged (driver default)';PreferredRefreshRate=$refresh;Advanced3DPreview=$advanced}
    }
    [pscustomobject]@{Success=$true;Skipped=$false;Warning='';OpenGlSelectionSkipped=$false;OpenGlGpuName='Fixture NVIDIA';PreferredRefreshRate=$refresh;Advanced3DPreview=$advanced}
}
function Set-TaC9NvidiaPreferredRefreshRate {
    param($NpiExecutable)
    Check ($NpiExecutable -eq $NpiExe) 'Final preferred refresh selected an unowned fixture path.'
    $script:events.Add('final-refresh')
    if($script:scenario -eq 'final-refresh-failure'){throw 'Fixture final refresh verification failure.'}
    [pscustomobject]@{Success=$true;Verified=$true;Value=0;Setting='Application-controlled';ProfileCount=2}
}
function Invoke-TaC9GpuBo7RebarRefresh{
    param($NpiExecutable)
    Check ($NpiExecutable -eq $NpiExe) 'ReBAR refresh selected an unowned fixture path.'
    $script:events.Add('profile-rebar-refresh')
    if($script:scenario -eq 'profile-rebar-refresh-failure'){throw 'Fixture BO7 ReBAR refresh failure.'}
    [pscustomobject]@{Verified=$true;ProfileName='Call of Duty: Black Ops 7';RebarValue=0}
}
function Invoke-TaC9AutoNpiApplyBackground{
    param($NpiExecutable)
    Check ($NpiExecutable -eq $NpiExe) 'Background Apply selected an unowned fixture path.'
    $script:events.Add('profile-apply')
    Check (-not (Read-TaC9AutoState).ProfileApplied) 'Profile marked applied before background Apply.'
    if($script:scenario -eq 'profile-apply-failure'){throw 'Fixture background Apply failure.'}
    [pscustomobject]@{Success=$true;Applied=$true;Closed=$true}
}
function Assert-TaC9GpuBo7ProfileApplied{
    param($NpiExecutable)
    Check ($NpiExecutable -eq $NpiExe) 'BO7 verification selected an unowned fixture path.'
    $script:events.Add('profile-bo7')
    Check (-not (Read-TaC9AutoState).ProfileApplied) 'Profile marked applied before BO7 readback.'
    if($script:scenario -eq 'profile-bo7-failure'){throw 'Fixture BO7 ReBAR readback failure.'}
    [pscustomobject]@{Verified=$true;ProfileName='Call of Duty: Black Ops 7';RebarValue=0;MappedApplications=@()}
}
function Set-TaC9AutoNpiAppliedMarker{
    param($ProfileHash,$NpiVersion)
    Check ($ProfileHash -ceq (Get-FileHash -LiteralPath $NpiProfile).Hash -and $NpiVersion -eq 'fixture') 'Wrong applied profile marker.'
    $script:events.Add('profile-marker')
}
function Invoke-TaC9AdaptiveNvidiaDisplaySettings{
    $script:events.Add('display');$applied=$script:scenario -ne 'display-warning'
    if($script:scenario -eq 'display-exception'){throw 'Fixture display enumeration failure.'}
    $warnings=if($script:scenario -eq 'resolution-warning'){@('Windows rejected the refresh change; the current mode was kept.')}else{@()}
    [pscustomobject]@{Displays=@([pscustomobject]@{OutputColorApplied=$applied;OutputColorVerified=$false;OutputColorStatus=$(if($applied){'Applied'}else{'SetFailed'});Warnings=@($warnings)});ScalingOverrides=@([pscustomobject]@{Applied=$true});Warnings=@()}
}
Add-Type 'public static class TaC9WindowTools { public static void StartHdAudioDialogGuard() {} public static int StopHdAudioDialogGuard() { return 0; } }'
function Run-Action([string]$Name,[string]$Mode='normal'){
    $script:action=$Name;$script:scenario=$Mode;$script:events.Clear();$script:results=@();$script:captures=0;$script:checkpointCalls=0;$script:TaC9AutoBusy=$false;$script:TaC9PremiumLastProgress=0
    $script:fixtureDriver=$(if($Mode -eq 'already-installed'){'32.0.15.1234'}else{'32.0.16.1742'})
    $inventory|ConvertTo-Json -Depth 5|Set-Content -LiteralPath (Join-Path $backup 'payload\inventory.json') -Encoding UTF8
    $script:recordHashBefore=(Get-FileHash -LiteralPath (Join-Path $backup 'payload\inventory.json')).Hash
    $stale=New-TaC9AutoState;$stale.DriverInstalled=$true;$stale.ProfileApplied=$true;$stale.DduVerified=$true;$stale.PackageReady=$true;$stale.Status='Failed';Save-TaC9AutoState $stale
    $stateBefore=$stale|ConvertTo-Json -Depth 8 -Compress
    & $adapterBlock
    if($Name -eq 'npi'){
        Check (((Read-TaC9AutoState)|ConvertTo-Json -Depth 8 -Compress) -ceq $stateBefore) 'Standalone profile Apply changed unrelated driver workflow state.'
        Check ((Get-FileHash -LiteralPath (Join-Path $backup 'payload\inventory.json')).Hash -ceq $script:recordHashBefore) 'Standalone profile Apply changed the previous-driver record.'
    }
    Check ($script:checkpointCalls -eq 0) 'Action called a saved-checkpoint helper.'
    foreach($path in $legacy){Check ((Get-FileHash -LiteralPath $path).Hash -ceq $legacyHashes[$path]) 'Legacy checkpoint was read-modify-written or deleted.'}
    if($Mode -eq 'package-failure'){
        Check ($script:captures -eq 0 -and (Get-FileHash -LiteralPath (Join-Path $backup 'payload\inventory.json')).Hash -ceq $script:recordHashBefore) 'Package failure replaced the previous-driver record.'
        Check (-not $script:events.Contains('ddu')) 'Package failure continued to cleanup.'
    }
}
$flags=@('TAC9_GPU_AUTO_VALIDATE_PACKAGE_ONLY','TAC9_GPU_AUTO_VALIDATE_MANUAL_DDU_FLOW','TAC9_GPU_AUTO_VALIDATE_DDU_SELECTION_ONLY');$previousFlags=@{}
foreach($flag in $flags){$previousFlags[$flag]=[Environment]::GetEnvironmentVariable($flag,'Process');[Environment]::SetEnvironmentVariable($flag,$null,'Process')}
try{
    $fresh=Read-TaC9AutoState;Check ($fresh.Status -eq 'Ready' -and -not $fresh.DriverInstalled) 'Legacy state.json influenced a fresh memory state.'
    $fresh.Status='Running';Save-TaC9AutoState $fresh;Check ((Read-TaC9AutoState).Status -eq 'Running') 'Memory state did not round-trip.'
    $script:TaC9SessionAutoState=$null;Check ((Read-TaC9AutoState).Status -eq 'Ready') 'A new engine session reused stale memory.'
    $ready=New-TaC9AutoState;$ready.PackageReady=$true;$ready.DduVerified=$true;$ready.DduCompletedUtc='current';$ready.DriverSelectionVerified=$true;$ready.SelectedDriverBranch='Game Ready';$ready.SelectedDriverCertification='WHQL';$ready.SelectedDriverType='DCH';$ready.SelectedDriverVersion='512.34';$ready.SelectedDriverCompatibility='fixture'
    Check (Test-TaC9AutoInstallReady $ready) 'Verified current package/DDU rejected.'
    foreach($field in @('PackageReady','DduVerified','DduCompletedUtc','DriverSelectionVerified','SelectedDriverVersion','SelectedDriverCompatibility')){$value=$ready.$field;$ready.$field=$null;Check (-not (Test-TaC9AutoInstallReady $ready)) ('Missing readiness field accepted: '+$field);$ready.$field=$value}
    foreach($field in @('SelectedDriverBranch','SelectedDriverCertification','SelectedDriverType')){$value=$ready.$field;$ready.$field='wrong';Check (-not (Test-TaC9AutoInstallReady $ready)) ('Invalid driver type accepted: '+$field);$ready.$field=$value}
    $script:scenario='bad-clean-package';Check (-not (Test-TaC9AutoInstallReady $ready)) 'Failed clean package audit accepted.';$script:scenario='normal'
    foreach($action in @('auto-start','auto-select','gpu-restore')){
        Run-Action $action
        Check ($results.Count -eq 1 -and $results[0].success -and $results[0].code -eq 0 -and $results[0].data.currentRun) ('Fresh install failed: '+$action)
        Check (($events|Where-Object {$_ -notin @('record','pause')}) -join ',' -eq 'package,ddu,driver,control-panel,control-panel-init,profile-import,profile-rebar-refresh,profile-apply,profile-opengl,profile-refresh,profile-bo7,profile-marker,display,final-refresh') 'A new run skipped or reordered required stages.'
        Check ($captures -eq $(if($action -eq 'gpu-restore'){0}else{1})) 'Rollback replaced its previous-driver record or auto install failed to capture.'
        $savedAfter=Get-Content -LiteralPath (Join-Path $backup 'payload\inventory.json') -Raw|ConvertFrom-Json
        Check ($savedAfter.gpu[0].DriverVersion -eq $(if($action -eq 'gpu-restore'){'32.0.15.1234'}else{'32.0.16.1742'})) ('The record contains the newly installed driver instead of the pre-install driver: '+$action)
        Check (-not $results[0].data.warning -and $results[0].data.displaySettingsApplied -and $script:TaC9PremiumLastProgress -eq 100) ('SET acceptance did not complete without a readback gate: '+$action)
        Run-Action $action 'profile-opengl-skipped'
        $completedState=Read-TaC9AutoState
        Check ($results.Count -eq 1 -and $results[0].success -and $results[0].code -eq 0 -and $results[0].data.warning -and $script:TaC9PremiumLastProgress -eq 100) ('Unidentified OpenGL GPU stopped the install: '+$action)
        Check ($completedState.Status -eq 'CompletedWithWarnings' -and $completedState.Stage -eq 'Completed' -and $completedState.ProfileApplied -and $completedState.DriverInstalled -and $completedState.DisplaySettingsApplied -and $completedState.CompletedUtc -and -not $completedState.LastError) ('Unidentified OpenGL GPU lost completed driver/profile/display state: '+$action)
        Check (($events|Where-Object {$_ -notin @('record','pause')}) -join ',' -eq 'package,ddu,driver,control-panel,control-panel-init,profile-import,profile-rebar-refresh,profile-apply,profile-opengl,profile-refresh,profile-bo7,profile-marker,display,final-refresh') ('OpenGL fallback skipped BO7 refresh, background Apply, readback, or monitor setup: '+$action)
        Check (@($results[0].data.profileWarnings).Count -eq 1 -and @($results[0].data.warnings).Count -eq 1 -and @($results[0].data.audit.profileWarnings).Count -eq 1 -and @($completedState.NvidiaProfileWarnings).Count -eq 1) ('OpenGL fallback note missing from final result, audit, or current state: '+$action)
        Check ($results[0].data.profileWarnings[0] -match 'left unchanged' -and $results[0].message -match 'left unchanged' -and @($results[0].data.displayWarnings).Count -eq 0 -and $results[0].data.displaySettingsApplied) ('OpenGL fallback was hidden or incorrectly marked as a monitor setup failure: '+$action)
        foreach($mode in @('display-warning','display-exception','resolution-warning')) {
            Run-Action $action $mode
            Check ($results.Count -eq 1 -and $results[0].success -and $results[0].code -eq 0 -and $results[0].data.warning -and -not $results[0].data.displaySettingsApplied -and $results[0].data.displaySettingsAttempted) ('Optional display issue hid driver completion: '+$action+'/'+$mode)
            $completedState=Read-TaC9AutoState
            Check ($completedState.Status -eq 'CompletedWithWarnings' -and $completedState.Stage -eq 'Completed' -and $completedState.CompletedUtc -and -not $completedState.LastError -and $script:TaC9PremiumLastProgress -eq 100) ('Optional display issue stopped below 100%: '+$action+'/'+$mode)
            Check (@($results[0].data.displayWarnings).Count -gt 0 -and $results[0].message -notmatch 'output color was verified') ('Display issue was hidden or falsely verified: '+$action+'/'+$mode)
        }
        Run-Action $action 'companion-leftover'
        $completedState=Read-TaC9AutoState
        Check ($results.Count -eq 1 -and $results[0].success -and $results[0].code -eq 0 -and $results[0].data.warning -and $completedState.Status -eq 'CompletedWithWarnings' -and $completedState.Stage -eq 'Completed' -and $script:TaC9PremiumLastProgress -eq 100) ('Unchanged Video Effects leftover stopped the install: '+$action)
        Check ($results[0].data.displaySettingsApplied -and @($results[0].data.displayWarnings).Count -eq 0 -and @($results[0].data.companionWarnings).Count -eq 1) ('Optional SDK warning was hidden or incorrectly classified as a display failure: '+$action)
        Check (-not $completedState.NvidiaCompanionCleanupVerified -and @($completedState.RemainingNvidiaCompanionPackages).Count -eq 1 -and @($completedState.RemovedNvidiaCompanionPackages).Count -eq 0 -and $completedState.CompletedUtc -and -not $completedState.LastError) ('Leftover completion falsely claimed companion removal: '+$action)
    }
    foreach($action in @('auto-start','auto-select')){
        Run-Action $action 'same-version'
        Check ($results.Count -eq 1 -and $results[0].success -and $captures -eq 0) ('Same-version reinstall replaced the previous-driver record: '+$action)
        Check ((Get-FileHash -LiteralPath (Join-Path $backup 'payload\inventory.json')).Hash -ceq $script:recordHashBefore) ('Same-version reinstall changed saved record bytes: '+$action)
        Check ($events.Contains('driver') -and $events.Contains('profile-marker')) ('Same-version reinstall stopped the requested install or profile: '+$action)
    }
    Run-Action 'gpu-restore' 'already-installed'
    Check ($results.Count -eq 1 -and -not $results[0].success -and $results[0].message -match 'already installed') 'Rollback to the current driver did not explain why it was blocked.'
    Check ($captures -eq 0 -and $events.Count -eq 0 -and (Get-FileHash -LiteralPath (Join-Path $backup 'payload\inventory.json')).Hash -ceq $script:recordHashBefore) 'Already-installed rollback mutated its record, paused updates, or began package/DDU work.'
    foreach($route in @('auto-start','auto-select','gpu-restore')) {
        foreach($mode in @('companion-new','companion-changed','companion-all')) {
            Run-Action $route $mode
            $completedState=Read-TaC9AutoState
            Check ($results.Count -eq 1 -and $results[0].success -and $results[0].code -eq 0 -and $completedState.DriverInstalled -and $completedState.CompletedUtc -and $completedState.Status -eq 'CompletedWithWarnings' -and $script:TaC9PremiumLastProgress -eq 100) ('Optional companion detection stopped the install: '+$route+'/'+$mode)
            Check (($events -contains 'control-panel-init') -and ($events -contains 'profile-import') -and ($events -contains 'profile-rebar-refresh') -and ($events -contains 'profile-apply') -and ($events -contains 'profile-bo7') -and ($events -contains 'display')) ('Optional companion detection skipped required remaining setup: '+$route+'/'+$mode)
            Check ($results[0].data.warning -and @($results[0].data.companionWarnings).Count -gt 0 -and @($results[0].data.displayWarnings).Count -eq 0 -and $completedState.DisplaySettingsApplied -and -not $completedState.NvidiaCompanionCleanupVerified) ('Optional companion result was hidden or mislabeled: '+$route+'/'+$mode)
            Check (@($completedState.RemainingNvidiaCompanionPackages).Count -eq $(if($mode -eq 'companion-all'){5}else{1}) -and @($completedState.RemovedNvidiaCompanionPackages).Count -eq 0) ('Optional companion result falsely claimed removal or lost package names: '+$route+'/'+$mode)
        }
    }
    foreach($mode in @('package-failure','ddu-failure','unverified-ddu','bad-clean-package','driver-failure','driver-verification-failure')){
        Run-Action 'auto-start' $mode
        Check ($results.Count -eq 1 -and -not $results[0].success -and $results[0].code -eq 12) ('Real stage failure was reported successful: '+$mode)
        Check (-not ($events -contains 'profile-import')) ('Failure continued into profile changes: '+$mode)
    }
    foreach($mode in @('control-panel-install-failure','control-panel-init-failure','profile-import-failure','profile-opengl-failure','profile-refresh-failure','profile-rebar-refresh-failure','profile-apply-failure','profile-bo7-failure')){
        Run-Action 'auto-start' $mode
        Check ($results.Count -eq 1 -and -not $results[0].success -and $results[0].code -eq 12) ('Required GPU initialization failure was reported successful: '+$mode)
        $failedState=Read-TaC9AutoState
        Check ($failedState.Status -eq 'Failed' -and -not $failedState.ProfileApplied -and -not $failedState.CompletedUtc) ('Required failure left successful state: '+$mode)
        Check (-not ($events -contains 'profile-marker') -and -not ($events -contains 'display')) ('Required failure reached applied marker or optional display setup: '+$mode)
        if($mode -like 'control-panel-*'){Check (-not $failedState.ControlPanelReady -and -not ($events -contains 'profile-import')) 'Failed Control Panel setup was marked ready or continued into profile import.'}
        if($mode -eq 'control-panel-init-failure'){
            $diagnostic=Get-Content -LiteralPath (Join-Path $supportRoot 'GPU Last Error.json') -Raw|ConvertFrom-Json
            Check ($diagnostic.backgroundUi -eq 'fixture CP details' -and $results[0].data.backgroundUi -eq 'fixture CP details') 'Nested background UI diagnostics were not saved in the error report and result.'
            Check ($results[0].message -notmatch 'fixture CP details') 'Technical background UI diagnostics leaked into the failure headline.'
        }
        if($mode -eq 'profile-rebar-refresh-failure'){Check (-not ($events -contains 'profile-apply') -and -not ($events -contains 'profile-bo7')) 'Failed ReBAR refresh continued into Apply or verification.'}
        if($mode -eq 'profile-apply-failure'){Check (-not ($events -contains 'profile-bo7')) 'Failed NPI Apply continued into readback.'}
    }
    # Standalone Apply imports exactly the supplied profile. Driver finalizer
    # failures above remain relevant to installation, but never run here.
    foreach($mode in @('normal','profile-opengl-skipped','profile-preview-warning','control-panel-install-failure','control-panel-init-failure','profile-opengl-failure','profile-refresh-failure','profile-rebar-refresh-failure','profile-apply-failure','profile-bo7-failure')){
        Run-Action 'npi' $mode
        Check ($results.Count -eq 1 -and $results[0].success -and $results[0].code -eq 0 -and $results[0].data.profileOnly) ('Standalone profile action was affected by an unrelated finalizer: '+$mode)
        Check (($events -join ',') -eq 'profile-import' -and $captures -eq 0) ('Standalone profile action invoked an extra mutation or changed its rollback record: '+$mode)
        Check ($results[0].data.profileHash -ceq (Get-FileHash -LiteralPath $NpiBundledProfile).Hash -and $results[0].data.npiVersion -eq 'fixture') ('Standalone profile action lost exact import metadata: '+$mode)
        Check (-not $results[0].data.warning -and @($results[0].data.profileWarnings).Count -eq 0 -and @($results[0].data.warnings).Count -eq 0) ('Standalone profile action inherited an unrelated warning: '+$mode)
        foreach($field in @('bo7Rebar','bo7RebarRefresh','preferredRefreshRate','openGlSelectionSkipped')){
            Check (-not $results[0].data.PSObject.Properties[$field]) ('Standalone profile result claims extra settings: '+$field)
        }
    }
    Run-Action 'npi' 'profile-import-failure'
    Check ($results.Count -eq 1 -and -not $results[0].success -and $results[0].code -eq 12 -and $results[0].message -eq 'Fixture profile import failure.') 'Standalone native import failure was reported successful or lost its error.'
    Check (($events -join ',') -eq 'profile-import' -and $captures -eq 0) 'Failed standalone import continued into finalizers or replaced the driver record.'
    Run-Action 'npi' 'tools-busy';Check (-not $results[0].success -and $events.Count -eq 0 -and $captures -eq 0) 'Standalone profile action ignored an active GPU tool.'
    # A current-run resume may already have applied its profile and monitors.
    # It must still verify the requested 3D refresh setting before completion.
    function Show-Info {param($Title,$Message)}
    foreach($mode in @('normal','final-refresh-failure')){
        Run-Action 'auto-start'
        $resume=Read-TaC9AutoState
        $resume.Status='Running';$resume.CompletedUtc=$null
        Save-TaC9AutoState $resume
        $script:scenario=$mode;$script:events.Clear()
        $caught=$null
        try{Invoke-TaC9InstallPreparedDriver}catch{$caught=$_.Exception.Message}
        $resume=Read-TaC9AutoState
        Check (($events -join ',') -eq 'final-refresh') ('Resumed install repeated already completed stages or skipped final refresh: '+$mode)
        if($mode -eq 'normal'){
            Check (-not $caught -and $resume.Status -eq 'Completed' -and $resume.CompletedUtc) 'Resume did not finish after refresh readback.'
        }else{
            Check ($caught -match 'final refresh' -and $resume.Status -eq 'Failed' -and -not $resume.CompletedUtc) 'Resume reported completion despite failed final refresh readback.'
        }
    }
    Run-Action 'auto-start' 'tools-busy';Check (-not $results[0].success -and $captures -eq 0 -and -not ($events -contains 'pause')) 'Running driver tool was not blocked before mutation.'
    Run-Action 'query-state';Check ($results[0].success -and -not $results[0].data.currentRun -and $results[0].data.status -eq 'Ready' -and -not $results[0].data.audit.driverInstalled) 'Status query reused old success/failure.'
    Run-Action 'auto-continue';Check (-not $results[0].success -and $results[0].message -match 'Unknown GPU premium action' -and $captures -eq 0) 'Removed checkpoint-resume action still ran.'
    [pscustomobject]@{passed=$true;checks=$checks;hostGpuModified=$false;legacyStateUnchanged=$true;savedCheckpointCalls=0;actualMemoryState=$true;actualCurrentRunInstaller=$true;actualProfileWorkflow=$true;actualCompanionVerification=$true;backgroundBoundariesMocked=$true}|ConvertTo-Json
}finally{
    foreach($flag in $flags){[Environment]::SetEnvironmentVariable($flag,$previousFlags[$flag],'Process')}
    $resolved=[IO.Path]::GetFullPath($testRoot)
    if(-not $resolved.StartsWith([IO.Path]::GetFullPath($testParent).TrimEnd('\')+'\',[StringComparison]::OrdinalIgnoreCase)){throw 'Unsafe fixture cleanup path.'}
    if(Test-Path -LiteralPath $resolved){Remove-Item -LiteralPath $resolved -Recurse -Force}
}
