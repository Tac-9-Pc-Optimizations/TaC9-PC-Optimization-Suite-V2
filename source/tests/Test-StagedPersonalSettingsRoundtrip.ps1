[CmdletBinding()]
param([string]$StagedEngine)
$ErrorActionPreference='Stop'

function Read-Definitions([string]$File) {
    $tokens=$null; $errors=$null
    $syntax=[Management.Automation.Language.Parser]::ParseFile($File,[ref]$tokens,[ref]$errors)
    if ($errors.Count) { throw ($errors.Message -join ' ') }
    @($syntax.EndBlock.Statements | Where-Object { $_ -is [Management.Automation.Language.FunctionDefinitionAst] })
}

# Generate the real standalone worker from the staged engine, loading function
# declarations only. Never execute the engine's license, UI or action dispatch.
$project=Split-Path $PSScriptRoot -Parent
if (!$StagedEngine) { $StagedEngine=Join-Path $project 'build\v3\prepared\TaC9 V3 Windows.ps1' }
$proof=Join-Path $project ('test-artifacts\staged-personal-roundtrip\'+[guid]::NewGuid().ToString('N'))
[IO.Directory]::CreateDirectory($proof) | Out-Null
$staged=@(Read-Definitions $StagedEngine)
$runner=& {
    $LogsDir=$proof
    foreach ($fn in $staged) {
        if ($fn.Name -like '*-TaC9Rps*' -or $fn.Name -like '*-TaC9Vbs*' -or $fn.Name -like '*-TaC9Vc*' -or $fn.Name -like '*-TaC9*Preference*' -or $fn.Name -like '*-TaC9ClassicMenu*' -or $fn.Name -in @('Get-TaC9ReviewedPersonalSettingsPlan','Get-TaC9ValorantServicePolicy')) {
            . ([scriptblock]::Create($fn.Extent.Text))
        }
    }
    New-TaC9RpsRunnerFile ([pscustomobject]@{Mode='Apply';BackupRoot=$proof})
}
$generated=@(Read-Definitions $runner)
$byName=@{}; foreach($fn in $generated){$byName[$fn.Name]=$fn}
foreach ($name in 'Initialize-TaC9PreferenceNumLock','Get-TaC9PreferenceNumLock','Set-TaC9PreferenceNumLock') {
    if(!$byName.ContainsKey($name)) {throw ('Missing staged keyboard worker dependency: '+$name)}
}
$keyboardNative=$byName['Initialize-TaC9PreferenceNumLock'].Extent.Text
foreach($required in 'OpenInputDesktop','shell.User.Equals(self.User)','GetForegroundWindow','SendInput(2','submitted!=2') {
    if(!$keyboardNative.Contains($required)) {throw ('Missing keyboard desktop, identity or input verification: '+$required)}
}
$visited=@{}; $work=New-Object 'Collections.Generic.Stack[string]'; $work.Push('Invoke-TaC9RpsWorker')
while($work.Count) {
    $name=$work.Pop()
    if($visited.ContainsKey($name)){continue}
    if(!$byName.ContainsKey($name)){throw ('Generated worker is missing a called function: '+$name)}
    $visited[$name]=$true
    foreach($command in $byName[$name].FindAll({param($n) $n -is [Management.Automation.Language.CommandAst]},$true)) {
        $dependency=$command.GetCommandName()
        if ($dependency -like '*-TaC9*'){ $work.Push($dependency) }
    }
}
foreach ($name in 'Add-TaC9RpsValorantOperations','Assert-TaC9RpsValorantOperation','Set-TaC9RpsValorantOperation','Test-TaC9RpsRiotServiceIdentity','Get-TaC9VcRepairPlan') {
    if(!$visited.ContainsKey($name)) {throw ('Packaged Personal Settings worker cannot reach its VALORANT dependency: '+$name)}
}

# The common fixture blocks host mutation and supplies simulated native APIs.
# Keep those boundaries in place while loading the actual generated functions.
$fixtureScript=Join-Path $PSScriptRoot 'Test-ReviewedPersonalSettings.ps1'
. $fixtureScript -FixtureDefinitionsOnly
$restorePointFixture=${function:New-TaC9RpsRestorePoint}
$fixtureNames=@((Read-Definitions $fixtureScript).Name)
$groupPlanners=@('Add-TaC9RpsGroupOperations','Add-TaC9RpsReferencePreferences','Add-TaC9RpsIpv6Operations')
foreach($fn in $generated) {
    if ($fixtureNames -notcontains $fn.Name -or $groupPlanners -contains $fn.Name) { . ([scriptblock]::Create($fn.Extent.Text)) }
}
if (!$restorePointFixture -or ![object]::ReferenceEquals($restorePointFixture,${function:New-TaC9RpsRestorePoint})) {
    throw 'Staged worker must use the inert Windows restore point fixture.'
}
function Get-TaC9PreferenceCapabilities { @{} }
function Get-TaC9PreferenceAppNotificationSetting {
    param($Package,$AppId)
    if ($script:fixtureNotifications) { return 'Enabled' }
    return 'DisabledForUser'
}
function Set-TaC9PreferenceNotifications {
    param([bool]$Enabled)
    Assert-SnapshotBeforeMutation
    $script:fixtureNotifications=$Enabled
}
function Get-TaC9ClassicMenuOriginalKeys { [pscustomobject]@{clsid=$false;inproc=$false} }
function Remove-TaC9ClassicMenuCreatedKeys { param($Original) Assert-That (!$Original.clsid -and !$Original.inproc) 'base keys initialized absent' }
function Set-TaC9PreferenceRegistryValue { param($Target,$State) Set-TaC9RpsRegistry $Target.path $Target.name $State }
function Get-TaC9RpsAiPackages { return @() }
function Get-TaC9RpsSampleConsent {return 0}
function Set-MpPreference { throw 'Unexpected Defender write' }
function Get-TaC9RpsHibernation { [pscustomobject]@{FileType=0} }
function Get-TaC9RpsIpv6Bindings {
    [pscustomobject]@{Guid=$script:adapterGuid;PnpId='FIXTURE\ADAPTER';BindingId='fixture-binding';Binding=$script:ipv6}
}
function Set-NetAdapterBinding {
    param($InputObject,[bool]$Enabled,[switch]$Confirm,$ErrorAction)
    Assert-SnapshotBeforeMutation
    Assert-That ([object]::ReferenceEquals($InputObject,$script:ipv6)) 'binding writer scoped to fake adapter'
    $InputObject.Enabled=$Enabled
}
function Test-Path {
    [CmdletBinding()]param([string]$LiteralPath,[string]$Path,[string]$PathType)
    if($LiteralPath -like 'Registry::*' -or $LiteralPath -match '^HK(CU|LM):') {return $false}
    Microsoft.PowerShell.Management\Test-Path @PSBoundParameters
}
function Remove-Item {throw 'Unexpected host delete'}
function Remove-AppxProvisionedPackage {throw 'Unexpected package removal'}

# The common fixture deeply checks each mutation's entire sealed snapshot.
# Here verify the seal once and the on-disk write-ahead journal on every call.
function Assert-SnapshotBeforeMutation {
    $paths=@(Get-ChildItem $script:caseRoot -Filter snapshot.json -Recurse -File)
    Assert-That ($paths.Count -eq 1) 'exactly one snapshot before mutations'
    $snapshotPath=$paths[0].FullName
    if ($script:checkedSeal -ne $snapshotPath) {
        $null=Read-TaC9RpsSnapshot $snapshotPath $script:caseRoot
        $script:checkedSeal=$snapshotPath
    }
    $receipt=[IO.File]::ReadAllText((Join-Path $paths[0].DirectoryName 'journal.json')) | ConvertFrom-Json
    Assert-That (@($receipt.Attempted).Count -gt 0) 'operation in durable journal'
    $script:mutationCount++
}

$results=foreach ($profile in @(@{xbox=$false;valorant=$false},@{xbox=$false;valorant=$true},@{xbox=$true;valorant=$false},@{xbox=$true;valorant=$true})) {
    $valorant=$profile.valorant; $xbox=$profile.xbox
    Initialize-Fixture ('staged-'+$valorant+'-xbox-'+$xbox) $valorant
    $script:configuration | Add-Member -NotePropertyName XboxCompatible -NotePropertyValue $xbox
    $script:fixtureNumLock=$false
    $originalNotificationPermission=(!$xbox -or $valorant)
    $script:fixtureNotifications=$originalNotificationPermission
    $script:platform.Build=26200;$script:platform.Revision=7462
    $script:failRegistryName='NOT_A_FIXTURE_TARGET'
    $originalNetworkEnabled=(!$xbox -or $valorant)
    $script:ipv6=[pscustomobject]@{Name='Ethernet';Enabled=$originalNetworkEnabled}
    $script:registry['HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced|LaunchTo']=[pscustomobject]@{Exists=$true;Kind='QWord';Value=2}
    $script:registry['HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip6\Parameters|DisabledComponents']=[pscustomobject]@{Exists=$true;Kind='DWord';Value=32}
    $script:initialRegistry=Copy-Object $script:registry
    $saved=Invoke-TaC9RpsWorker $script:configuration
    Assert-That ($saved.ExitCode -eq 0) ('staged apply: '+($saved.Failures -join ' '))
    $snapshot=Read-TaC9RpsSnapshot $saved.SnapshotPath $script:caseRoot
    $jobs=@($snapshot.Operations)
    $references=@($jobs|Where-Object Type -eq ReferencePreference)
    Assert-That ($snapshot.XboxCompatible -is [bool] -and $snapshot.XboxCompatible -eq $xbox) 'Staged snapshot records the requested Xbox mode'
    if ($xbox) {
        $protectedPreferences='game-bar','game-mode','background-recording','fullscreen-optimizations','notifications','dns-resolution'
        foreach ($id in $protectedPreferences) { Assert-That ($references.Id -notcontains ('preference-'+$id)) ('Xbox leaves '+$id+' alone') }
        Assert-That (@($jobs | Where-Object { Test-TaC9RpsXboxProtectedOperation $_ }).Count -eq 0) 'No Xbox-owned or shared multiplayer targets reach Apply or Restore'
        Assert-That ($references.Count -eq 40) 'All other owner Windows settings still apply'
        Assert-That (@($jobs | Where-Object Type -eq GroupRegistry).Count -eq 35) 'Online speech and background app access survive Xbox mode'
        Assert-That ($script:ipv6.Enabled -eq $originalNetworkEnabled -and (Get-TaC9RpsRegistry 'HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip6\Parameters' DisabledComponents).Value -eq 32) 'Preserve IPv6 policy and current adapter state'
        Assert-That ($script:fixtureNotifications -eq $originalNotificationPermission) 'Preserve invitations whether already enabled or disabled'
        foreach ($prohibited in 'Rss','Nagle','Ipv6Binding','Ipv6Policy','FullscreenLayers') {
            $changed=Copy-Object $snapshot
            $changed.Operations+=@([pscustomobject]@{Id='injected-test-only';Type=$prohibited})
            $rejection=try {Assert-TaC9RpsSnapshot $changed $saved.SnapshotPath $script:caseRoot -SkipIdentity; ''} catch {$_.Exception.Message}
            Assert-That ($rejection -like '*protected operation*') ('Reject protected '+$prohibited+' from a forged Xbox restore record')
        }
    } else {
        Assert-That ($references.Count -eq 46) 'all 46 supported owner choices present'
        $toast=@($references | Where-Object Id -ceq 'preference-notifications')[0]
        Assert-That ($toast.originalNotificationPermission -eq $true -and !$script:fixtureNotifications) 'staged Apply captures the original live notification permission and turns it off'
        Assert-That (@($jobs|Where-Object Type -eq GroupRegistry).Count -eq 37) '37 remaining settings from five groups after two targets deduplicate'
        Assert-That ($script:ipv6.Enabled -eq $false -and (Get-TaC9RpsRegistry 'HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip6\Parameters' DisabledComponents).Value -eq 255) 'IPv6 policy and adapter both disabled'
    }
    $catalog=Get-TaC9RpsReferenceCatalog $script:platform
    $keyOp=@($references | Where-Object Id -ceq 'preference-num-lock')[0]
    Assert-That ($keyOp.originalNumLock -is [bool] -and !$keyOp.originalNumLock -and $script:fixtureNumLock) 'staged Apply independently captures and enables the live toggle'
    foreach($r in $references){
        $def=$catalog.ById[$r.Id]
        for($i=0;$i -lt $def.targets.Count;$i++){
            $target=$def.targets[$i]
            $expected=Get-TaC9PreferenceDesired $def $target $def.recommendedChoice $r.Targets[$i].original
            Assert-That (Test-TaC9RpsTweakStateEqual (Get-TaC9RpsRegistry $target.path $target.name) $expected) ('reference read-back '+$def.id+'/'+$target.name)
        }
    }
    $groups=Get-TaC9RpsGroupRegistry
    foreach($g in @($jobs|Where-Object Type -eq GroupRegistry)){
        $expected=$groups|Where-Object {$_.Path -eq $g.Path -and $_.Name -eq $g.Name}
        Assert-That (Test-TaC9RpsTweakStateEqual (Get-TaC9RpsRegistry $g.Path $g.Name) $expected.Desired) ('group read-back '+$g.Name)
    }
    $restored=Invoke-TaC9RpsWorker ([pscustomobject]@{Mode='Restore';ProgressPath=(Join-Path $script:caseRoot 'restore.txt');BackupRoot=$script:caseRoot;SnapshotPath=$saved.SnapshotPath})
    Assert-That ($restored.ExitCode -eq 0) ('staged restore: '+($restored.Failures -join ' '))
    Assert-RestoredRegistry
    Assert-That (!$script:fixtureNumLock) 'staged Restore also restores the independent original toggle'
    Assert-That ($script:fixtureNotifications -eq $originalNotificationPermission) 'staged Restore returns the original live notification permission'
    $older=Copy-Object $keyOp; $older.PSObject.Properties.Remove('originalNumLock')
    $script:fixtureNumLock=$true
    Set-TaC9RpsReferencePreference $older $true | Out-Null
    Assert-That $script:fixtureNumLock 'legacy staged registry-only Undo preserves an independently changed session toggle'
    Assert-That ($script:ipv6.Enabled -eq $originalNetworkEnabled -and $script:activeGuid -eq $script:balancedGuid) 'adapter and power scheme restored'
    [pscustomobject]@{Xbox=$xbox;Valorant=$valorant;Apply=$saved.Status;Restore=$restored.Status;Operations=$jobs.Count;References=$references.Count;Warnings=$saved.Warnings;Execution='In-memory Windows fixture'}
}
$summary=[pscustomobject]@{Checks=$script:checks;ReachableGeneratedFunctions=$visited.Count;StagedEngineSHA256=(Get-FileHash $StagedEngine).Hash;HostSettingsChanged=$false;Cases=@($results)}
$summaryPath=Join-Path $proof 'verification.json'
[IO.File]::WriteAllText($summaryPath,($summary|ConvertTo-Json -Depth 6))
Write-Output ("Verified {0} staged functions, {1} assertions, {2} profile choices. {3}" -f $visited.Count,$script:checks,@($results).Count,$summaryPath)
