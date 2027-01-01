[CmdletBinding()]
param([switch]$CompatibilityFixtureOnly,[string]$StagedEngine)
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'Test-VirtualizationProfile.ps1') -SecurityFixtureOnly
. (Join-Path $projectRoot 'src\PremiumPersonalValorant.ps1')
$stagedHash=$null
if($StagedEngine){
    $stagedPath=(Resolve-Path -LiteralPath $StagedEngine).Path
    $parseErrors=$null
    $stagedAst=[Management.Automation.Language.Parser]::ParseFile($stagedPath,[ref]$null,[ref]$parseErrors)
    Assert-That ($parseErrors.Count -eq 0) 'staged Windows engine parses'
    $stagedByName=@{}
    foreach($fn in $stagedAst.EndBlock.Statements|Where-Object {$_ -is [Management.Automation.Language.FunctionDefinitionAst]}){$stagedByName[$fn.Name]=$fn}
    foreach($module in 'PremiumPersonalValorant.ps1','PremiumPersonalSettingsV2.ps1','PremiumValorantChecker.ps1','PremiumVirtualizationControl.ps1'){
        $actual=[Management.Automation.Language.Parser]::ParseFile((Join-Path $projectRoot ('src\'+$module)),[ref]$null,[ref]$parseErrors)
        Assert-That ($parseErrors.Count -eq 0) ('source parses: '+$module)
        foreach($fn in $actual.EndBlock.Statements|Where-Object {$_ -is [Management.Automation.Language.FunctionDefinitionAst]}){
            Assert-That ($stagedByName.ContainsKey($fn.Name) -and $stagedByName[$fn.Name].Extent.Text.Replace("`r",'') -ceq $fn.Extent.Text.Replace("`r",'')) ('staged function matches exercised production source: '+$fn.Name)
        }
    }
    $stagedHash=(Get-FileHash -LiteralPath $stagedPath).Hash
}
$realRiotIdentity=${function:Test-TaC9RpsRiotServiceIdentity}

# Run the production planner, backup reader, validator, worker, and restore.
# Only Windows/firmware/SCM reads and writes are replaced. Firmware and vgk
# have no writable fixture operations.
function Get-TaC9VbsManagement { [pscustomobject]@{Known=$true;Managed=$script:securityManaged} }
function Get-TaC9VcBackupRoot {return (Join-Path $script:caseRoot 'StandaloneChecker')}
function Get-TaC9VcBoot {
    $elements=@{}
    foreach ($key in 'hypervisorlaunchtype','testsigning','nointegritychecks') { $elements[$key]=Copy-Object $script:boot[$key] }
    [pscustomobject]@{Known=$true;Identifier=$script:loader;Elements=$elements}
}
function Get-TaC9VcService {
    param($Name)
    if($Name -notin @('vgc','vgk','HvHost')) {throw "Unexpected service read: $Name"}
    if($Name -eq 'vgk'){return (Copy-Object $script:vanguardDriver)}
    $exists=$script:services.ContainsKey($Name)
    $start=if($exists){[int](Get-TaC9RpsRegistry ('HKLM:\SYSTEM\CurrentControlSet\Services\'+$Name) 'Start').Value}else{-1}
    [pscustomobject]@{Known=$true;Exists=$exists;Start=$start;Running=($exists -and $script:services[$Name].Status -eq 'Running')}
}
function Get-TaC9VcRawState {
    $raw=(Get-TaC9VbsContext).Raw
    $raw.Platform|Add-Member NoteProperty BootTime '2026-12-01T12:00:00Z' -Force
    $raw.Boot=Get-TaC9VcBoot
    $raw.DeviceGuard=[pscustomobject]@{Known=$true;VbsStatus=$(if($script:hvciRunning){2}else{0});Available=@(1,2,3,5);Configured=@();Running=$(if($script:hvciRunning){@(2)}else{@()})}
    $raw.Tpm=[pscustomobject]@{Known=$true;Present=$true;Ready=$true;Enabled=$true;Version2=$true}
    $raw.Pending.Required=$script:pendingRestart
    foreach($name in 'HvHost','vgc','vgk'){ $raw.Services[$name]=Get-TaC9VcService $name }
    return $raw
}
function Test-TaC9RpsRiotServiceIdentity {return ($script:services.ContainsKey('vgc') -and $script:riotSigned)}
function Set-TaC9VcService {
    param($Name,$Start)
    Assert-That ($Name -in 'vgc','HvHost') 'only installed Vanguard user service or existing Hyper-V Host startup can be requested'
    if($Name -eq 'vgc'){Assert-That ($script:riotSigned -and $script:services.ContainsKey('vgc')) 'only verified installed Riot user service is updated'}
    $mode=@{2='Automatic';3='Manual';4='Disabled'}[[int]$Start]
    if(!$mode){throw "Unexpected fixture startup $Start"}
    Set-Service -Name $Name -StartupType $mode
}
function Set-TaC9VcBoot {
    param($Name,$State,$Identifier)
    if($Name -notin @('hypervisorlaunchtype','testsigning','nointegritychecks') -or $Identifier -ne $script:loader){throw 'Unexpected boot write'}
    Assert-SnapshotBeforeMutation
    $script:boot[$Name]=Copy-Object $State
    $script:events.Add('CheckerBoot:'+$Name)
}
# In a genuine No -> Yes transition the shared folder holds multiple legitimate
# backups. Bind fixture writes to the applying/restoring run's own journal.
function Assert-SnapshotBeforeMutation {
    $path=$script:restoreSnapshot
    if(!$path){$path=(Get-ChildItem -LiteralPath $script:caseRoot -Filter snapshot.json -Recurse -File | Sort-Object FullName -Descending | Select-Object -First 1).FullName}
    Assert-That ([bool]$path -and [IO.File]::Exists($path+'.sha256')) 'current mutation has its own sealed snapshot'
    $null=Read-TaC9RpsSnapshot $path $script:caseRoot
    $journal=Get-Content -LiteralPath (Join-Path (Split-Path $path) 'journal.json') -Raw | ConvertFrom-Json
    Assert-That (@($journal.Attempted).Count -gt 0) 'current mutation has durable intent'
    $script:mutationCount++
}
function Initialize-ValorantCase {
    param([string]$Case,[bool]$Yes=$true,[bool]$AlreadyOn=$false)
    Initialize-Fixture ('valorant-current-'+$Case) $Yes
    Reset-Security
    $script:restoreSnapshot='';$script:workerMode=$true;$script:pendingRestart=$false
    $script:hvciRunning=$AlreadyOn;$script:riotSigned=$true
    $script:vanguardDriver=[pscustomobject]@{Known=$true;Exists=$true;Start=0;Running=$true}
    foreach($definition in Get-TaC9VbsDefinitions){
        $script:registry.Remove($definition.Path+'|'+$definition.Name)
        if($AlreadyOn -and $definition.Id -in @('vbs','hvci','platform')){
            $script:registry[$definition.Path+'|'+$definition.Name]=[pscustomobject]@{Exists=$true;Kind='DWord';Value=1}
        }
    }
    foreach($name in 'hypervisorlaunchtype','vsmlaunchtype'){
        $script:boot[$name]=[pscustomobject]@{Exists=$true;Value=$(if($AlreadyOn){1}else{0})}
    }
    foreach($name in 'testsigning','nointegritychecks'){
        $script:boot[$name]=[pscustomobject]@{Exists=$false;Value=$null}
    }
    New-FakeService 'vgc' $(if($AlreadyOn){3}else{4}) $false
    $script:initialRegistry=Copy-Object $script:registry
    $script:bootInitial=Copy-Object $script:boot
    $script:driverInitial=Get-NormalizedJson $script:vanguardDriver
}
function Get-PlannedValorantChanges {
    $ops=New-Object 'Collections.Generic.List[object]'
    $warnings=New-Object 'Collections.Generic.List[string]'
    Add-TaC9RpsValorantOperations $ops $warnings $script:caseRoot | Out-Null
    [pscustomobject]@{Operations=@($ops.ToArray()); Warnings=@($warnings.ToArray())}
}
function Restore-ValorantCase {
    param($Applied)
    $script:restoreSnapshot=$Applied.SnapshotPath
    try {
        $cfg=Copy-Object $script:configuration
        $cfg.Mode='Restore';$cfg|Add-Member NoteProperty SnapshotPath $Applied.SnapshotPath
        $outcome=Invoke-TaC9RpsWorker $cfg
        Assert-That ($outcome.ExitCode -eq 0) ('restore verified: '+($outcome.Failures -join ', '))
    } finally {$script:restoreSnapshot=''}
}
function Assert-VanguardDriver {
    Assert-That ((Get-NormalizedJson $script:vanguardDriver) -ceq $script:driverInitial) 'Vanguard kernel driver stays exactly as Riot configured it'
}

if($CompatibilityFixtureOnly){return}
& {
    function Get-ItemProperty {param($LiteralPath,$ErrorAction); $registration}
    function Get-Item {param($LiteralPath,$ErrorAction); [pscustomobject]@{FullName=$LiteralPath;VersionInfo=[pscustomobject]@{OriginalFilename=$filename}}}
    function Get-AuthenticodeSignature {param($LiteralPath,$ErrorAction); [pscustomobject]@{Status=$status;SignerCertificate=$certificate}}
    $certificate=[pscustomobject]@{Publisher='Riot Games, Inc.'}
    $certificate|Add-Member ScriptMethod GetNameInfo {param($type,$issuer);$this.Publisher}
    $registration=[pscustomobject]@{Type=16;Start=4;ImagePath='"C:\Program Files\Riot Vanguard\vgc.exe"'}
    $status='Valid';$filename='vgc.exe'
    Assert-That (& $realRiotIdentity) 'positive fixture confirms Riot identity for the installed user-mode service'
    $certificate.Publisher='Other Vendor'
    Assert-That (-not (& $realRiotIdentity)) 'verified signatures from another vendor fail identity'
    $certificate.Publisher='Riot Games, Inc.';$status='HashMismatch'
    Assert-That (-not (& $realRiotIdentity)) 'invalid Riot signatures fail identity'
    $status='Valid';$filename='other.exe'
    Assert-That (-not (& $realRiotIdentity)) 'renamed files do not satisfy the verified binary identity'
    $filename='vgc.exe';$registration.Type=1
    Assert-That (-not (& $realRiotIdentity)) 'a kernel driver cannot be substituted for vgc'
}
Initialize-ValorantCase 'supported'
$applied=Invoke-TaC9RpsWorker $script:configuration
Assert-That ($applied.ExitCode -eq 0) ('supported Yes applies: '+($applied.Failures -join ', '))
$snapshot=Read-TaC9RpsSnapshot $applied.SnapshotPath $script:caseRoot
$changes=@($snapshot.Operations|Where-Object Type -eq 'ValorantRepair')
foreach($target in 'vbs','hvci','vgc','hypervisorlaunchtype','vsmlaunchtype'){
    Assert-That ($target -in @($changes|ForEach-Object {$_.Change.Target})) ('supported Yes journals '+$target)
}
Assert-That (@($snapshot.Operations|Where-Object Type -eq 'Virtualization').Count -eq 0) 'Yes never stages the No virtualization action'
foreach($name in 'hypervisorlaunchtype','vsmlaunchtype'){Assert-That ($script:boot[$name].Value -eq 1) ('verified automatic boot setting '+$name)}
foreach($id in 'vbs','hvci'){$def=Get-TaC9VcRegistryDefinitions|Where-Object Id -eq $id;Assert-That ((Get-TaC9VcRegistry $def.Path $def.Name).Value -eq 1) ('verified enabled registry target '+$id)}
Assert-That ((Get-TaC9VcService vgc).Start -eq 3 -and -not (Get-TaC9VcService vgc).Running) 'disabled verified Vanguard user service recovers to Manual without forcing it running'
Assert-VanguardDriver
$spoof=Copy-Object $snapshot
$spoof.ValorantCompatible=$false
Assert-Throws {Assert-TaC9RpsSnapshot $spoof $applied.SnapshotPath $script:caseRoot} 'No snapshot cannot authorize Yes actions'
$spoof=Copy-Object $snapshot
($spoof.Operations|Where-Object {$_.Type -eq 'ValorantRepair' -and $_.Change.Target -eq 'vgc'}).Change.Target='vgk'
Assert-Throws {Assert-TaC9RpsSnapshot $spoof $applied.SnapshotPath $script:caseRoot} 'user-service snapshot cannot be retargeted at the kernel driver'
Restore-ValorantCase $applied
Assert-RestoredRegistry
Assert-That ((Get-NormalizedJson $script:boot) -ceq (Get-NormalizedJson $script:bootInitial)) 'Yes restores the exact previous boot state'
Assert-VanguardDriver

Initialize-ValorantCase 'already-configured' $true $true
$preview=Get-PlannedValorantChanges
Assert-That ($preview.Operations.Count -eq 0) 'already-configured security and manual Vanguard require no writes'

foreach($state in 'missing','untrusted'){
    Initialize-ValorantCase ('vanguard-'+$state)
    if($state -eq 'missing'){$script:services.Remove('vgc')}else{$script:riotSigned=$false}
    $preview=Get-PlannedValorantChanges
    Assert-That ('vgc' -notin @($preview.Operations|ForEach-Object {$_.Change.Target})) ('no service write for '+$state+' Vanguard')
    Assert-VanguardDriver
}
foreach($block in 'firmware','incompatibleDriver','restart','managed','encrypted'){
    Initialize-ValorantCase ('restricted-'+$block)
    switch($block){
        'firmware'{$script:firmwareOn=$false}
        'incompatibleDriver'{$script:driverCompatible=$false}
        'restart'{$script:pendingRestart=$true}
        'managed'{$script:securityManaged=$true}
        'encrypted'{$script:securityEncrypted=$true}
    }
    $preview=Get-PlannedValorantChanges
    $blocked=if($block -eq 'encrypted'){@('hypervisorlaunchtype','vsmlaunchtype')}else{@('vbs','hvci','hypervisorlaunchtype','vsmlaunchtype')}
    Assert-That (@($preview.Operations|Where-Object {$_.Change.Target -in $blocked}).Count -eq 0) ('respects '+$block+' protection')
    Assert-That ($preview.Warnings.Count -gt 0) ('explains '+$block+' prerequisite')
    Assert-VanguardDriver
}

# Recreate an older No backup using only this fixture's mock registry and
# boot state. These legacy requests lack the modern explicit confirmation.
Initialize-ValorantCase 'no-then-yes' $false $true
$no=Invoke-TaC9RpsWorker $script:configuration
Assert-That ($no.ExitCode -eq 0) ('regular profile applies: '+($no.Failures -join ', '))
$noSnapshot=Read-TaC9RpsSnapshot $no.SnapshotPath $script:caseRoot
Assert-That (@($noSnapshot.Operations|Where-Object Type -eq 'ValorantRepair').Count -eq 0) 'No never adds a Vanguard repair'
Assert-That ((Get-TaC9VcService vgc).Start -eq 3) 'No leaves an existing Vanguard service alone'
Assert-That (@($noSnapshot.Operations | Where-Object Type -eq 'Virtualization').Count -eq 0) 'legacy payload creates no virtualization operation'
Assert-That ((Get-NormalizedJson $script:boot) -ceq (Get-NormalizedJson $script:bootInitial)) 'legacy payload preserves both boot entries'
$legacyPlan=New-TaC9VbsPlan Disable
$legacyOp=[pscustomobject]@{Id='virtualization-off';Type='Virtualization';Label='Legacy backup';Plan=$legacyPlan}
$noSnapshot.Operations+=@($legacyOp)
Assert-Throws {Assert-TaC9RpsSnapshot $noSnapshot $no.SnapshotPath $script:caseRoot -ForApply} 'legacy backup cannot authorize a new Apply'
Write-TaC9RpsJson $no.SnapshotPath $noSnapshot
[IO.File]::WriteAllText($no.SnapshotPath+'.sha256',(Get-TaC9RpsHash $no.SnapshotPath))
$legacyJournal=Join-Path (Split-Path $no.SnapshotPath -Parent) 'journal.json'
$journal=[IO.File]::ReadAllText($legacyJournal)|ConvertFrom-Json
$journal.Attempted+=@($legacyOp.Id)
$journal.Completed+=@($legacyOp.Id)
Write-TaC9RpsJson $legacyJournal $journal
foreach ($entry in $legacyPlan.Registry) {
    $key=$entry.Path+'|'+$entry.Name
    if ($entry.After.Exists) { $script:registry[$key]=Copy-Object $entry.After } else { $script:registry.Remove($key) }
}
foreach ($entry in $legacyPlan.Boot) { $script:boot[$entry.Name]=Copy-Object $entry.After }
$again=Invoke-TaC9RpsWorker $script:configuration
Assert-That ($again.ExitCode -eq 0) 'a second complete No run may encounter already-configured values'
$beforeSwitch=Get-NormalizedJson $script:boot
$script:configuration.ValorantCompatible=$true
$script:hvciRunning=$false
$yes=Invoke-TaC9RpsWorker $script:configuration
Assert-That ($yes.ExitCode -eq 0) ('No to Yes transition applies: '+($yes.Failures -join ', '))
$yesSnapshot=Read-TaC9RpsSnapshot $yes.SnapshotPath $script:caseRoot
$owned=@($yesSnapshot.Operations|Where-Object {$_.Type -eq 'ValorantRepair' -and $_.Change.Type -eq 'Policy'})
Assert-That ($owned.Count -eq 2) 'only the prior verified No can release both of its own policy overrides'
foreach($op in $owned) {
    Assert-That ($op.Owner.Id -eq [IO.Path]::GetFileName([IO.Path]::GetDirectoryName($no.SnapshotPath))) 'no-op repeat No preserves the earlier proof of who changed the policy'
    Assert-That (Test-TaC9RpsValorantPolicyProof $op $script:caseRoot) 'the retained private journal validates the exact origin and value'
    $untrusted=Copy-Object $op
    $untrusted.Owner.Hash='0'*64
    Assert-That (-not (Test-TaC9RpsValorantPolicyProof $untrusted $script:caseRoot)) 'changing the source hash invalidates the policy receipt'
}
foreach($name in 'hypervisorlaunchtype','vsmlaunchtype'){Assert-That ($script:boot[$name].Value -eq 1) ('No to Yes recovers '+$name)}
Assert-VanguardDriver
Restore-ValorantCase $yes
Assert-That ((Get-NormalizedJson $script:boot) -ceq $beforeSwitch) 'restoring Yes returns the previous regular preset boot configuration'
$afterRestorePlan=Get-PlannedValorantChanges
Assert-That (@($afterRestorePlan.Operations | Where-Object {$_.Change.Type -eq 'Policy'}).Count -eq 0) 'an intervening Yes blocks a second release against previously claimed No receipts'
Restore-ValorantCase $again
Restore-ValorantCase $no
Assert-RestoredRegistry
Assert-That ((Get-NormalizedJson $script:boot) -ceq (Get-NormalizedJson $script:bootInitial)) 'restoring the older No returns the exact original boot state'
Assert-VanguardDriver

Initialize-ValorantCase 'unowned-policy'
foreach($id in @('policyVbs','policyHvci')){
    $def=Get-TaC9VcRegistryDefinitions|Where-Object Id -eq $id
    $script:registry[$def.Path+'|'+$def.Name]=[pscustomobject]@{Exists=$true;Kind='DWord';Value=0}
}
$preview=Get-PlannedValorantChanges
Assert-That (@($preview.Operations|Where-Object {$_.Change.Type -eq 'Policy' -or $_.Change.Target -in @('vbs','hvci')}).Count -eq 0) 'unowned administrator policy is never overwritten'
Assert-That ($preview.Warnings.Count -gt 0) 'blocked unowned policy is reported'

# Older snapshots have no VALORANT operations. A restore must not invent them.
Initialize-ValorantCase 'legacy-yes' $true $true
$old=Invoke-TaC9RpsWorker $script:configuration
Assert-That ($old.ExitCode -eq 0) 'already-configured Yes produces an old-compatible operation list'
$record=Read-TaC9RpsSnapshot $old.SnapshotPath $script:caseRoot
Assert-That (@($record.Operations|Where-Object Type -eq 'ValorantRepair').Count -eq 0) 'legacy shape contains no new operation type'
$record.PSObject.Properties.Remove('ServiceStartupSummary')
Write-TaC9RpsJson $old.SnapshotPath $record
[IO.File]::WriteAllText($old.SnapshotPath+'.sha256',(Get-TaC9RpsHash $old.SnapshotPath))
Restore-ValorantCase $old
Assert-RestoredRegistry
Assert-VanguardDriver

# The subsequent copied service and Windows preference stages cannot rewrite
# VALORANT security targets, and the native post-preset stages remain limited to
# Recommended Debloat and Cleanup.
& {
    . (Join-Path $projectRoot 'src\PremiumPersonalServiceReference.ps1')
    . (Join-Path $projectRoot 'src\PremiumPersonalServiceStartup.ps1')
    $serviceMap=Get-TaC9RpsServiceStartupReferenceMap
    foreach($name in @('vgc','vgk','HvHost')+@(Get-TaC9VbsServiceNames)){
        Assert-That (!$serviceMap.ContainsKey($name)) ('copied service preset cannot overwrite '+$name)
    }
    $platform=[pscustomobject]@{KnownWindows=$true;Windows10=$true;Windows11=$true;Build=26200;Revision=7462}
    $settings=@((Get-TaC9RpsReferenceCatalog $platform).Definitions|Where-Object ownerChoice)
    Assert-That ($settings.Count -gt 0) 'inspected actual included preference catalog'
    foreach($pref in $settings){
        foreach($target in $pref.targets){
            Assert-That ($target.Path -notmatch '(?i)\\(DeviceGuard|Services\\(vgk|vgc|HvHost))(\\|$)') ('later Windows preference cannot undo compatibility: '+$pref.id)
        }
    }
    $shell=[IO.File]::ReadAllText((Join-Path $projectRoot 'src\PremiumShell.cs'))
    $stageRoutes=@([regex]::Matches($shell,'await RunPersonalMaintenanceStageAsync\("([^"]+)",\s*"([^"]+)"')|ForEach-Object {$_.Groups[1].Value+'/'+$_.Groups[2].Value})
    Assert-That (($stageRoutes -join ',') -ceq 'debloat/uninstall-recommended,windows/cleanup-recommended-personal') 'only expected maintenance routes follow the confirmed personal preset'
    foreach($module in @('PremiumDebloatAiSettings.ps1','PremiumDebloatAction.ps1','PremiumDebloatLeftovers.ps1','PremiumCleanupWorkspace.ps1','PremiumCacheCleanup.ps1')){
        $path=Join-Path $projectRoot ('src\'+$module)
        Assert-That ([IO.File]::ReadAllText($path) -notmatch '(?i)\b(vgc|vgk|hypervisorlaunchtype|vsmlaunchtype|nointegritychecks|testsigning|HypervisorEnforcedCodeIntegrity)\b') ('maintenance module has no Vanguard or virtualization targets: '+$module)
    }
}
$summary=[pscustomobject]@{Passed=$true; Checks=$script:checks; PowerShell=$PSVersionTable.PSVersion.ToString(); StagedEngineSHA256=$stagedHash; HostSettingsChanged=$false; VanguardDriverChanged=$false; FixtureRoot=$fixtureRoot}
Write-TaC9RpsJson (Join-Path $fixtureRoot 'valorant-verification.json') $summary
$summary|ConvertTo-Json
