[CmdletBinding()]
param([string]$EvidenceDirectory,[string]$StagedEngine)
$ErrorActionPreference='Stop'
$project=Split-Path -Parent $PSScriptRoot
. (Join-Path $PSScriptRoot 'Test-ReviewedPersonalSettings.ps1') -FixtureDefinitionsOnly
. (Join-Path $project 'src\PremiumValorantCompatibility.ps1')
. (Join-Path $project 'src\PremiumPersonalServiceReference.ps1')
. (Join-Path $project 'src\PremiumPersonalServiceStartup.ps1')
if($StagedEngine) {
    $expected=@('Get-TaC9ReviewedPersonalSettingsPlan','Get-TaC9RpsXboxChoice','Test-TaC9RpsXboxProtectedTarget','Test-TaC9RpsXboxProtectedOperation','Get-TaC9ValorantServicePolicy','New-TaC9RpsSnapshot','Assert-TaC9RpsSnapshot','Get-TaC9RpsServices','Invoke-TaC9RpsOperation','Invoke-TaC9RpsProfileWorker','Invoke-TaC9RpsWorker','Get-TaC9ReviewedPersonalBackup')
    foreach($module in 'PremiumPersonalServiceReference.ps1','PremiumPersonalServiceStartup.ps1') {
        $tokens=$null;$errors=$null
        $ast=[Management.Automation.Language.Parser]::ParseFile((Join-Path $project ('src\'+$module)),[ref]$tokens,[ref]$errors)
        if($errors.Count){throw ($errors.Message -join ' ')}
        $expected+=@($ast.EndBlock.Statements | Where-Object {$_ -is [Management.Automation.Language.FunctionDefinitionAst]} | ForEach-Object Name)
    }
    $staged=[Management.Automation.Language.Parser]::ParseFile($StagedEngine,[ref]$tokens,[ref]$errors)
    if($errors.Count){throw ($errors.Message -join ' ')}
    foreach($name in $expected) {
        $definition=@($staged.EndBlock.Statements | Where-Object {$_ -is [Management.Automation.Language.FunctionDefinitionAst] -and $_.Name -ceq $name})
        if($definition.Count -ne 1){throw ('Staged engine is missing a single definition for '+$name)}
        . ([scriptblock]::Create($definition[0].Extent.Text))
    }
}

# Source data and operation guards remain real. Intercept only the customer's
# service inventory, identity lookup, SCM access check and startup-mode I/O.
$catalog=@(Get-TaC9RpsServiceReference)
$byService=@{}
foreach($row in $catalog) {
    Assert-That (!$byService.ContainsKey($row.Name)) ('one reference per service: '+$row.Name)
    Assert-That ($row.Start -in 2,3,4) ('safe SCM startup range: '+$row.Name)
    Assert-That (!(Test-TaC9RpsServiceProtected $row.Name)) ('protected service excluded: '+$row.Name)
    Assert-That ($row.Name -notmatch '_[0-9a-f]+$') ('user session suffix excluded: '+$row.Name)
    Assert-That ([bool]$row.ImageComponent -and [bool]$row.Image) ('OS executable identity: '+$row.Name)
    $byService[$row.Name]=$row
}
foreach($name in 'RpcSs','WinDefend','wuauserv','LanmanServer','LanmanWorkstation','BITS','TermService','W32Time') {
    Assert-That (Test-TaC9RpsServiceProtected $name) ('critical service protected: '+$name)
    Assert-That ($null -eq (Get-TaC9RpsServiceIdentity $name)) ('identity reader excludes '+$name)
}
Assert-That ($null -eq (Get-TaC9RpsServiceIdentity 'CaptureService_abcde')) 'ephemeral service is excluded by identity reader'
Assert-That ($null -eq (Get-TaC9RpsServiceIdentity 'TaC9_No_Such_Service_Fixture')) 'uninstalled service has no identity'

function Get-TestReference($Name) {
    if(!$byService.ContainsKey($Name)){throw ('Missing test reference: '+$Name)}
    return $byService[$Name]
}
function New-TestStartup([int]$Start,[bool]$Delayed,[bool]$Exists) {
    [pscustomobject]@{Start=$Start;Delayed=$Delayed;DelayedExists=$Exists}
}
function Assert-SameStartup($Actual,$Expected,[string]$Message) {
    Assert-That ($null -ne $Actual -and $Actual.Start -eq $Expected.Start -and [bool]$Actual.Delayed -eq [bool]$Expected.Delayed -and [bool]$Actual.DelayedExists -eq [bool]$Expected.DelayedExists) $Message
}
function Get-TaC9RpsServiceIdentity {
    param([string]$Name)
    if($script:identities.ContainsKey($Name)){return $script:identities[$Name]}
}
function Test-TaC9RpsServiceStartupWritable {
    param([string]$Name)
    return ($script:identities.ContainsKey($Name) -and $Name -ne $script:lockedService)
}
function Get-TaC9RpsServiceStartupState {
    param([string]$Name)
    if($script:deferred.ContainsKey($Name)) {
        $script:readCount[$Name]=1+[int]$script:readCount[$Name]
        if($script:readCount[$Name] -eq 2){$script:startup[$Name]=Copy-Object $script:deferred[$Name]}
    }
    if($script:startup.ContainsKey($Name)){return Copy-Object $script:startup[$Name]}
}
function Write-TaC9RpsServiceStartupState {
    param([string]$Name,$Before,$After)
    Assert-That ($script:startup.ContainsKey($Name) -and $Name -ne $script:lockedService) ('SCM write only to writable registered service: '+$Name)
    Assert-SameStartup $Before $script:startup[$Name] ('writer saw current state of '+$Name)
    Assert-SnapshotBeforeMutation
    $script:referenceWrites.Add($Name)
    $script:startup[$Name]=Copy-Object $After
    if($script:interruptName -eq $Name){$script:interruptName='';throw 'Simulated interruption after SCM accepted the change'}
}

function Get-RestoreConfiguration($Apply,[string]$Label) {
    return [pscustomobject]@{Mode='Restore';SnapshotPath=$Apply.SnapshotPath;BackupRoot=$script:caseRoot;ProgressPath=(Join-Path $script:caseRoot ($Label+'.txt'))}
}
function Add-TestService($Reference,$State) {
    $script:identities[$Reference.Name]=Copy-Object $Reference
    $script:startup[$Reference.Name]=Copy-Object $State
    $script:startupBefore[$Reference.Name]=Copy-Object $State
}
function Initialize-ServiceCase([string]$Label) {
    Initialize-Fixture $Label $true
    $script:failRegistryName='NO_FIXTURE_WRITE_FAILURE'
    $script:referenceWrites=New-Object 'Collections.Generic.List[string]'
    $script:identities=@{}; $script:startup=@{}; $script:startupBefore=@{}
    $script:lockedService=''; $script:interruptName=''
    $script:deferred=@{}; $script:readCount=@{}
}
function Assert-OriginalStartup([string[]]$Names) {
    foreach($name in $Names){Assert-SameStartup $script:startup[$name] $script:startupBefore[$name] ('exact original startup and raw delay restored: '+$name)}
}

Initialize-ServiceCase 'startup-reference'
# These template instances are already retired on this fixture PC. Isolate the
# service-restore retry from the unrelated sign-out requirement for printing.
foreach($svc in 'PrintWorkflowUserSvc_ab123','PrintWorkflowUserSvc_ae0e3'){$script:services.Remove($svc)}
$active=@('TrkWks','Themes','bthserv','BluetoothUserService')
Add-TestService (Get-TestReference 'TrkWks') (New-TestStartup 2 $true $true)
Add-TestService (Get-TestReference 'Themes') (New-TestStartup 3 $false $false)
Add-TestService (Get-TestReference 'bthserv') (New-TestStartup 4 $false $true)
Add-TestService (Get-TestReference 'BluetoothUserService') (New-TestStartup 4 $false $false)
Add-TestService (Get-TestReference 'BTAGService') (New-TestStartup 4 $false $false)
$script:lockedService='BTAGService'
Add-TestService (Get-TestReference 'DsSvc') (New-TestStartup 4 $false $false)
$script:identities['DsSvc'].DllComponent='fixture-other-component'
$script:startup['BluetoothUserService_abcde']=New-TestStartup 4 $false $true
$script:startupBefore['BluetoothUserService_abcde']=Copy-Object $script:startup['BluetoothUserService_abcde']

$plan=New-TaC9RpsSnapshot $script:configuration $script:caseRoot
$entries=@($plan.Operations | Where-Object Type -eq 'ServiceStartup')
Assert-That ($script:referenceWrites.Count -eq 0) 'snapshot planning performs no startup write'
foreach($name in $active){Assert-That (@($entries|Where-Object Name -eq $name).Count -eq 1) ('one planned service operation: '+$name)}
foreach($name in 'BTAGService','DsSvc','BluetoothUserService_abcde','RpcSs','WSearch','AppVClient') {
    Assert-That (@($entries|Where-Object Name -eq $name).Count -eq 0) ('unwritable, mismatched, suffixed, protected or absent entry excluded: '+$name)
}
$applied=Invoke-TaC9RpsWorker $script:configuration
Assert-That ($applied.ExitCode -eq 0) ('normal worker applies the captured preset: '+($applied.Failures -join ' '))
$snapshot=Read-TaC9RpsSnapshot $applied.SnapshotPath $script:caseRoot
$ops=@($snapshot.Operations|Where-Object Type -eq 'ServiceStartup')
$ledger=Get-Content -LiteralPath (Join-Path (Split-Path $applied.SnapshotPath -Parent) 'journal.json') -Raw|ConvertFrom-Json
foreach($name in $active) {
    $op=@($ops|Where-Object Name -eq $name)[0]
    Assert-SameStartup $op.Before $script:startupBefore[$name] ('persisted customer baseline for '+$name)
    Assert-That ($op.After.Start -eq $byService[$name].Start -and $script:startup[$name].Start -eq $byService[$name].Start) ('actual owner startup applied to '+$name)
    Assert-That ($op.Id -in $ledger.Attempted -and $op.Id -in $ledger.Completed) ('durable completion recorded for '+$name)
}
Assert-That ($script:startup['TrkWks'].Delayed -and $script:startup['TrkWks'].DelayedExists) 'nonautomatic target preserves dormant delayed-auto flag'
Assert-OriginalStartup @('DsSvc','BTAGService','BluetoothUserService_abcde')
$writesAfterApply=$script:referenceWrites.Count
foreach($op in $ops) {$null=Set-TaC9RpsServiceStartup $op $false}
Assert-That ($script:referenceWrites.Count -eq $writesAfterApply) 'retry of a verified application is a no-op'
$wrongName=Copy-Object $snapshot
($wrongName.Operations|Where-Object Type -eq ServiceStartup|Select-Object -First 1).Name='RpcSs'
Assert-Throws {Assert-TaC9RpsSnapshot $wrongName $applied.SnapshotPath $script:caseRoot} 'out-of-scope service rejected from saved operation'
$wrongMode=Copy-Object $snapshot
($wrongMode.Operations|Where-Object Type -eq ServiceStartup|Select-Object -First 1).ValorantCompatible=$false
Assert-Throws {Assert-TaC9RpsSnapshot $wrongMode $applied.SnapshotPath $script:caseRoot} 'a negative-mode entry is rejected from a positive-mode snapshot'
$wrongMode=Copy-Object $snapshot
$wrongMode.ValorantCompatible='false'
Assert-Throws {Assert-TaC9RpsSnapshot $wrongMode $applied.SnapshotPath $script:caseRoot} 'snapshot must specify a real boolean'

# The originally matched service has been replaced or uninstalled since Apply.
$originalBth=Copy-Object $script:identities['bthserv']
$script:identities['bthserv'].ImageComponent='fixture-different-publisher-component'
$removed=Copy-Object $script:identities['Themes']
$script:identities.Remove('Themes')
$stale=Invoke-TaC9RpsWorker (Get-RestoreConfiguration $applied 'stale')
Assert-That ($stale.ExitCode -eq 0) ('unavailable or replaced services are skipped: '+($stale.Failures -join ' '))
Assert-That ($script:startup['bthserv'].Start -eq $byService['bthserv'].Start -and $script:startup['Themes'].Start -eq $byService['Themes'].Start) 'restore leaves a same-name replacement and absent service alone'
Assert-That (@($stale.Warnings|Where-Object {$_ -match 'bthserv|Themes'}).Count -ge 2) 'both skipped restores remain visible in the result'
Assert-That ($stale.Status -eq 'RestoreIncomplete') 'a previously changed service that cannot be verified keeps the backup incomplete'
Assert-That ((Get-FixtureBackup).Path -eq $applied.SnapshotPath) 'the normal backup picker offers the original snapshot again'
$script:identities['bthserv']=$originalBth
$script:identities['Themes']=$removed
$restored=Invoke-TaC9RpsWorker (Get-RestoreConfiguration $applied 'retry')
Assert-That ($restored.ExitCode -eq 0) ('restore can be retried: '+($restored.Failures -join ' '))
Assert-OriginalStartup $active

Initialize-ServiceCase 'journal-interruption'
Add-TestService (Get-TestReference 'TrkWks') (New-TestStartup 2 $true $true)
$script:interruptName='TrkWks'
$incomplete=Invoke-TaC9RpsWorker $script:configuration
Assert-That ($incomplete.ExitCode -ne 0) 'interrupted write is reported'
$ledger=Get-Content -LiteralPath (Join-Path (Split-Path $incomplete.SnapshotPath -Parent) 'journal.json') -Raw|ConvertFrom-Json
$opId='service-startup-TrkWks'
Assert-That ($opId -in $ledger.Attempted -and $opId -notin $ledger.Completed) 'interrupted operation retains only its attempted journal entry'
$recovered=Invoke-TaC9RpsWorker (Get-RestoreConfiguration $incomplete 'recover')
Assert-That ($recovered.ExitCode -eq 0) ('restores interrupted startup change: '+($recovered.Failures -join ' '))
Assert-OriginalStartup @('TrkWks')

Initialize-ServiceCase 'changed-after-plan'
Add-TestService (Get-TestReference 'TrkWks') (New-TestStartup 2 $true $true)
Add-TestService (Get-TestReference 'bthserv') (New-TestStartup 4 $false $false)
# Another writer picks a different mode on the first service and independently
# applies the desired mode on the second, after capture and before execution.
$script:deferred['TrkWks']=New-TestStartup 3 $true $true
$script:deferred['bthserv']=New-TestStartup 3 $false $false
$skipped=Invoke-TaC9RpsWorker $script:configuration
Assert-That ($skipped.ExitCode -eq 0 -and $script:referenceWrites.Count -eq 0) 'neither intervening change causes an SCM write'
$journal=Get-Content -LiteralPath (Join-Path (Split-Path $skipped.SnapshotPath -Parent) 'journal.json') -Raw|ConvertFrom-Json
foreach($id in 'service-startup-TrkWks','service-startup-bthserv') {
    Assert-That ($id -notin $journal.Attempted -and $id -notin $journal.Completed) ('journal omits untouched setting: '+$id)
}
$undone=Invoke-TaC9RpsWorker (Get-RestoreConfiguration $skipped 'unchanged')
Assert-That ($undone.ExitCode -eq 0 -and $script:referenceWrites.Count -eq 0) 'Restore respects both independent changes'

Initialize-ServiceCase 'legacy-record'
$prior=Invoke-TaC9RpsWorker $script:configuration
Assert-That ($prior.ExitCode -eq 0) 'create legacy-compatible customer snapshot'
$legacy=Read-TaC9RpsSnapshot $prior.SnapshotPath $script:caseRoot
Assert-That (@($legacy.Operations|Where-Object Type -eq ServiceStartup).Count -eq 0) 'old-style snapshot contains no new service operations'
$legacy.PSObject.Properties.Remove('ServiceStartupSummary')
Write-TaC9RpsJson $prior.SnapshotPath $legacy
[IO.File]::WriteAllText(($prior.SnapshotPath+'.sha256'),(Get-TaC9RpsHash $prior.SnapshotPath))
$priorRestore=Invoke-TaC9RpsWorker (Get-RestoreConfiguration $prior 'old-format')
Assert-That ($priorRestore.ExitCode -eq 0 -and $script:referenceWrites.Count -eq 0) 'a pre-feature backup restores without introducing any new service'

Initialize-ServiceCase 'existing-personal-service-choices'
foreach($name in 'SysMain','DiagTrack','WSearch','HvHost'){$script:identities[$name]=Copy-Object (Get-TestReference $name)}
$script:identities['DiagTrack'].DllComponent='fixture-replaced-registration'
$script:identities['WSearch'].Image='fixture-other-application.exe'
$script:configuration|Add-Member -NotePropertyName WindowsSearchChoice -NotePropertyValue Disable -Force
$explicit=Invoke-TaC9RpsWorker $script:configuration
Assert-That ($explicit.ExitCode -eq 1 -and $explicit.Failures.Count -eq 1 -and $explicit.Failures[0] -like 'Windows Search was left unchanged*identity check*') 'unverified explicit Search reports exactly one failure while eligible service choices apply'
$snapshot=Read-TaC9RpsSnapshot $explicit.SnapshotPath $script:caseRoot
Assert-That (@($snapshot.Operations|Where-Object {$_.Type -eq 'Service' -and $_.Name -eq 'SysMain'}).Count -eq 1) 'the verified previously supported service uses its existing operation exactly once'
Assert-That (@($snapshot.Operations|Where-Object {$_.Type -in 'Service','WindowsSearch','ServiceStartup' -and $_.Name -in 'DiagTrack','WSearch'}).Count -eq 0) 'same-name replacements are also excluded by existing service and Search choices'
Assert-That (@($snapshot.Operations|Where-Object {$_.Type -eq 'ServiceStartup' -and $_.Name -in 'SysMain','DiagTrack','WSearch','HvHost'}).Count -eq 0) 'captured profile does not duplicate explicit choices'
$sysmain='HKLM:\SYSTEM\CurrentControlSet\Services\SysMain'
Assert-That ((Get-TaC9RpsRegistry $sysmain 'Start').Value -eq 4) 'verified explicit service actually changed in the fixture'
$original=Copy-Object $script:identities['SysMain']
$script:identities['SysMain'].Name='FixtureReplacement'
$explicitUndo=Invoke-TaC9RpsWorker (Get-RestoreConfiguration $explicit 'changed-owner')
Assert-That ($explicitUndo.Status -eq 'RestoreIncomplete' -and (Get-TaC9RpsRegistry $sysmain 'Start').Value -eq 4) 'a replaced explicit service is preserved and the backup retained'
$script:identities['SysMain']=$original
$explicitUndo=Invoke-TaC9RpsWorker (Get-RestoreConfiguration $explicit 'owner-restored')
Assert-That ($explicitUndo.ExitCode -eq 0 -and (Get-TaC9RpsRegistry $sysmain 'Start').Value -eq 2) 'restores the genuine service when its ownership is confirmed'

$dependencies=@((Get-TaC9ValorantServicePolicy)|Where-Object {$byService.ContainsKey($_.Name)})
$eligible=Get-TaC9RpsServiceStartupReferenceMap
$yesMap=Get-TaC9RpsServiceStartupReferenceMap $true
Assert-That ($yesMap.Count -eq $eligible.Count) 'VALORANT does not expand the eligible service set'
foreach($row in $dependencies){
    Assert-That ($yesMap.ContainsKey($row.Name) -and $yesMap[$row.Name].ValorantRecoveryStart -eq $(if($row.RecoveryStart -eq 'Automatic'){2}else{3})) ('exact shared recovery choice for '+$row.Name)
}
foreach($mode in $true,$false){
    Initialize-ServiceCase ('valorant-policy-'+$mode)
    $script:configuration.ValorantCompatible=$mode
    for($i=0;$i -lt $dependencies.Count;$i++){
        $row=Get-TestReference $dependencies[$i].Name
        $initial=switch($i%3){
            0 {New-TestStartup 2 $true $true}
            1 {New-TestStartup 3 $false $true}
            2 {New-TestStartup 4 $false $false}
        }
        Add-TestService $row $initial
    }
    $run=Invoke-TaC9RpsWorker $script:configuration
    Assert-That ($run.ExitCode -eq 0) ('service dependencies apply with mode '+$mode+': '+($run.Failures -join ' '))
    foreach($row in $dependencies){
        $name=$row.Name;$initial=$script:startupBefore[$name]
        if($mode -and $initial.Start -ne 4){
            Assert-SameStartup $script:startup[$name] $initial ('enabled dependency retains customer mode/delay: '+$name)
            Assert-That ($name -notin $script:referenceWrites) ('enabled dependency received no write: '+$name)
        }else{
            $expected=if($mode){$yesMap[$name].ValorantRecoveryStart}else{$byService[$name].Start}
            Assert-That ($script:startup[$name].Start -eq $expected) ('planned startup for '+$name+' in mode '+$mode)
        }
    }
    $undo=Invoke-TaC9RpsWorker (Get-RestoreConfiguration $run 'undo-dependencies')
    Assert-That ($undo.ExitCode -eq 0) ('dependency restoration in mode '+$mode+': '+($undo.Failures -join ' '))
    Assert-OriginalStartup @($dependencies.Name)
}
$xboxNames=@('XblAuthManager','XblGameSave','XboxNetApiSvc','XboxGipSvc','BcastDVRUserService','GamingServices','GamingServicesNet','GameInputSvc','GameInputRedistService','wlidsvc','TokenBroker','InstallService','BITS','wuauserv','hidserv','bthserv','DeviceAssociationService','DsmSvc','PushToInstall','IpxlatCfgSvc','QWAVE','CaptureService')
foreach ($name in $xboxNames) {
    Assert-That (Test-TaC9RpsXboxServiceProtected $name) ('Xbox compatibility preserves '+$name)
}
foreach ($name in 'BcastDVRUserService_a012b','BluetoothUserService_FA207','CaptureService_0089','DevicePickerUserSvc_187c2') {
    Assert-That (Test-TaC9RpsXboxServiceProtected $name) ('Xbox compatibility preserves per-user instance '+$name)
}
Assert-That (!(Test-TaC9RpsXboxServiceProtected 'Themes')) 'an unrelated service remains eligible'
foreach ($valorant in $false,$true) {
    $normal=Get-TaC9RpsServiceStartupReferenceMap $valorant $false
    $protectedNames=@($normal.Keys | Where-Object {Test-TaC9RpsXboxServiceProtected $_} | Sort-Object)
    Assert-That ('DusmSvc' -in $protectedNames -and 'lltdsvc' -in $protectedNames -and 'QWAVE' -in $protectedNames -and $protectedNames.Count -ge 15) 'fixture includes network cost, local discovery, QoS, controller, Xbox and Store dependencies in the reference profile'
    foreach ($xbox in $false,$true) {
        Initialize-ServiceCase ("service-matrix-v$valorant-x$xbox")
        $script:configuration.ValorantCompatible=$valorant
        $script:configuration|Add-Member -NotePropertyName XboxCompatible -NotePropertyValue $xbox -Force
        for ($i=0;$i -lt $protectedNames.Count;$i++) {
            $row=$normal[$protectedNames[$i]]
            $state=switch ($i%3) {
                0 { New-TestStartup 4 $false $false }
                1 { New-TestStartup 2 $true $true }
                2 { New-TestStartup 3 $false $true }
            }
            Add-TestService $row $state
        }
        Add-TestService $normal['TrkWks'] (New-TestStartup 2 $true $true)
        $run=Invoke-TaC9RpsWorker $script:configuration
        Assert-That ($run.ExitCode -eq 0) ("Apply VALORANT=$valorant Xbox=$xbox : "+($run.Failures -join ' '))
        $snapshot=Read-TaC9RpsSnapshot $run.SnapshotPath $script:caseRoot
        $startupOps=@($snapshot.Operations|Where-Object Type -eq ServiceStartup)
        $other=@($startupOps|Where-Object Name -eq TrkWks)
        Assert-That ($other.Count -eq 1 -and 'TrkWks' -in $script:referenceWrites) 'unrelated service still applied'
        Assert-That ($other[0].XboxCompatible -is [bool] -and $other[0].XboxCompatible -eq $xbox) 'saved service operation records the Xbox choice'
        if ($xbox) {
            Assert-That (@($startupOps|Where-Object {$_.Name -in $protectedNames}).Count -eq 0) 'protected services are absent from the snapshot'
            Assert-That (@($script:referenceWrites|Where-Object {$_ -in $protectedNames}).Count -eq 0) 'no write to Xbox-related services, including pre-disabled dependencies'
            Assert-OriginalStartup $protectedNames
            $bad=Copy-Object $other[0]
            $bad.XboxCompatible='true'
            Assert-Throws {Assert-TaC9RpsServiceStartup $bad $normal['TrkWks'] $valorant $xbox} 'string mode rejected'
        } else {
            Assert-That (@($script:referenceWrites|Where-Object {$_ -in $protectedNames}).Count -gt 0) 'standard profile still applies its eligible services'
            $old=Copy-Object $other[0]
            $old.PSObject.Properties.Remove('XboxCompatible')
            Assert-TaC9RpsServiceStartup $old $normal['TrkWks'] $valorant
            Assert-Throws {Assert-TaC9RpsServiceStartup $old $normal['TrkWks'] $valorant $true} 'older service record cannot be reassigned to an Xbox-compatible snapshot'
            $bad=Copy-Object (@($startupOps|Where-Object {$_.Name -in $protectedNames})[0])
            $bad.XboxCompatible=$true
            Assert-Throws {Assert-TaC9RpsServiceStartup $bad $normal[$bad.Name] $valorant $true} 'even an unfiltered reference cannot authorize a protected service'
        }
        $undo=Invoke-TaC9RpsWorker (Get-RestoreConfiguration $run 'undo-service-matrix')
        Assert-That ($undo.ExitCode -eq 0) ("Restore VALORANT=$valorant Xbox=$xbox : "+($undo.Failures -join ' '))
        Assert-OriginalStartup (@($protectedNames)+@('TrkWks'))
        if ($xbox) { Assert-That (@($script:referenceWrites|Where-Object {$_ -in $protectedNames}).Count -eq 0) 'Restore also leaves excluded services untouched' }
    }
}
$report=[ordered]@{passed=$true;assertions=$script:checks;catalogRows=$catalog.Count;valorantDependencyCount=$dependencies.Count;xboxCatalogExclusions=$protectedNames.Count;cases=@('plan','apply','restore','restore retry','partial write recovery','post-plan drift','pre-feature backup','existing service ownership','VALORANT Yes and No','Xbox and VALORANT four-way Apply and Restore');hostSettingsChanged=$false;engine=$PSVersionTable.PSVersion.ToString()}
if($StagedEngine){$report.stagedEngineSHA256=(Get-FileHash -LiteralPath $StagedEngine).Hash}
if($EvidenceDirectory){
    [IO.Directory]::CreateDirectory($EvidenceDirectory)|Out-Null
    $file=if($StagedEngine){'service-staged-fixture.json'}else{'service-fixture.json'}
    [IO.File]::WriteAllText((Join-Path $EvidenceDirectory $file),($report|ConvertTo-Json -Depth 4))
}
$report|ConvertTo-Json -Depth 4
