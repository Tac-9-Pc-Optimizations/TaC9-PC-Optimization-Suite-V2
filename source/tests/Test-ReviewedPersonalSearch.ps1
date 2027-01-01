[CmdletBinding()]
param([string]$StagedEngine,[string]$EvidenceDirectory)
$ErrorActionPreference='Stop'
$projectRoot=Split-Path $PSScriptRoot -Parent
$modulePath=Join-Path $projectRoot 'src\PremiumPersonalSettingsV2.ps1'
$fixtureRoot=Join-Path $projectRoot ('test-artifacts\reviewed-search\' + [guid]::NewGuid().ToString('N'))
[IO.Directory]::CreateDirectory($fixtureRoot) | Out-Null
$script:checks=0
function Assert-That { param([bool]$Condition,[string]$Message); if (-not $Condition) { throw "ASSERT: $Message" }; $script:checks++ }
function Assert-Throws { param([scriptblock]$Action,[string]$Message); $threw=$false; try { & $Action | Out-Null } catch { $threw=$true }; Assert-That $threw $Message }
function Copy-Object { param($Value); return ($Value | ConvertTo-Json -Depth 35 | ConvertFrom-Json) }
function Json { param($Value); return ($Value | ConvertTo-Json -Depth 35 -Compress) }

# Definitions only. Every route to host mutations is blocked or replaced with
# in-memory state. Native service interop is compiled but NEVER invoked.
function New-ItemProperty { throw 'HOST MUTATION BLOCKED' }
function Set-ItemProperty { throw 'HOST MUTATION BLOCKED' }
function Remove-ItemProperty { throw 'HOST MUTATION BLOCKED' }
function Start-Service { throw 'HOST MUTATION BLOCKED' }
function Stop-Service { throw 'HOST MUTATION BLOCKED' }
function Set-Service { throw 'HOST MUTATION BLOCKED' }
function Set-NetAdapterRss { throw 'HOST MUTATION BLOCKED' }
function Checkpoint-Computer { throw 'HOST MUTATION BLOCKED: Checkpoint-Computer' }
function Enable-ComputerRestore { throw 'HOST MUTATION BLOCKED: Enable-ComputerRestore' }
function Invoke-CimMethod { throw 'HOST MUTATION BLOCKED: Invoke-CimMethod' }
function Invoke-WmiMethod { throw 'HOST MUTATION BLOCKED: Invoke-WmiMethod' }
function Start-Process { throw 'HOST PROCESS BLOCKED' }
function Disable-WindowsOptionalFeature { throw 'HOST MUTATION BLOCKED' }
function Enable-WindowsOptionalFeature { throw 'HOST MUTATION BLOCKED' }
function Remove-AppxPackage { throw 'HOST MUTATION BLOCKED' }
function Set-DisplayResolution { throw 'HOST MUTATION BLOCKED' }
function New-Item { throw 'HOST MUTATION BLOCKED' }
. $modulePath
. (Join-Path $projectRoot 'src\PremiumPersonalServiceStartup.ps1')
if ($StagedEngine) {
    $tokens=$null; $errors=$null
    $localAst=[Management.Automation.Language.Parser]::ParseFile($modulePath,[ref]$tokens,[ref]$errors)
    $stagedAst=[Management.Automation.Language.Parser]::ParseFile((Resolve-Path -LiteralPath $StagedEngine),[ref]$tokens,[ref]$errors)
    if ($errors.Count) { throw 'The staged Windows engine did not parse.' }
    $index=@{}
    foreach($fn in $stagedAst.EndBlock.Statements) { if($fn -is [Management.Automation.Language.FunctionDefinitionAst]) { $index[$fn.Name]=$fn } }
    foreach($fn in $localAst.EndBlock.Statements) {
        if($fn -isnot [Management.Automation.Language.FunctionDefinitionAst]) { continue }
        if(!$index.ContainsKey($fn.Name)) { throw ('Staged Windows engine lacks '+$fn.Name) }
        . ([scriptblock]::Create($index[$fn.Name].Extent.Text))
    }
}
# Install this fixture after importing either the source or the staged worker.
function New-TaC9RpsRestorePoint {
    [pscustomobject]@{Description='TaC9 Personal Settings 0000';SequenceNumber=123;CreationTime='20261215123300.000000-000'}
}
function Add-TaC9RpsGroupOperations { }
function Add-TaC9RpsIpv6Operations { }
function Add-TaC9RpsReferencePreferences { }
function Add-TaC9RpsValorantOperations { } # This fixture exposes only the Windows Search service.
function Add-TaC9RpsServiceStartupOperations {
    # The Search fixture has no other installed service. Exercise the real
    # WSearch planner and prevent startup-profile reads from the host PC.
    [pscustomobject]@{Eligible=0; Matched=0; Planned=0; Skipped=0}
}
function Add-TaC9RpsAdvancedSettings { }
function Enter-TaC9RpsWriteLock { [Threading.Mutex]::new($true,('Local\TaC9.ReviewedSearch.Fixture.'+$PID)) }
$nativeInitializer=${function:Initialize-TaC9RpsSearchStartup}
$tokens=$null; $errors=$null
$null=[Management.Automation.Language.Parser]::ParseFile($modulePath,[ref]$tokens,[ref]$errors)
Assert-That (@($errors).Count -eq 0) 'module parses on Windows PowerShell 5.1'
& $nativeInitializer
Assert-That ($null -ne ('TaC9.ReviewedSearchStartup' -as [type])) 'SCM interop compiles without service calls'
function Initialize-TaC9RpsSearchStartup { throw 'Native service calls are forbidden in fixtures.' }
function Initialize-TaC9RpsInput { throw 'Native input calls are forbidden in fixtures.' }
function Initialize-TaC9RpsAnimation { throw 'Native animation calls are forbidden in fixtures.' }
function Initialize-TaC9RpsMapsStartup { throw 'Native Maps SCM calls are forbidden in fixtures.' }
function Invoke-TaC9RpsRecallDism { throw 'DISM calls are forbidden in fixtures.' }
function Invoke-TaC9RpsNative { throw 'Native programs are forbidden in fixtures.' }
function Get-TaC9RpsPlatform { [pscustomobject]@{ KnownWindows=$true; Build=19045; Revision=0; Edition='Professional' } }
function Get-TaC9RpsBraveVersion { return $null }
function Get-TaC9RpsNotepadVersion { return $null }
function Get-TaC9RpsRecallFeature { [pscustomobject]@{ Present=$false; State='' } }
function Invoke-TaC9RpsRecallFeature { throw 'Optional feature calls are forbidden in Search fixtures.' }
function Get-TaC9RpsMapsService { return $null }
function Get-TaC9RpsAnimation { return @(8,1) }
function Set-TaC9RpsAnimation { param($State); Assert-Durable }
function Send-TaC9RpsEnvironmentChange { Assert-Durable }
function Get-TaC9RpsIdentity { [pscustomobject]@{ Computer='SEARCH-FIXTURE'; UserSid='S-1-5-21-1-2-3-1001' } }
function Get-TaC9RpsRegistry {
    param([string]$Path,[string]$Name)
    $key=$Path + '|' + $Name
    if ($script:registry.ContainsKey($key)) { return (Copy-Object $script:registry[$key]) }
    [pscustomobject]@{ Exists=$false; Kind=''; Value=$null }
}
function Assert-Durable {
    param([switch]$Search)
    $files=@(Get-ChildItem -LiteralPath $script:caseRoot -Filter snapshot.json -Recurse -File)
    Assert-That ($files.Count -eq 1) 'snapshot exists before simulated mutation'
    $null=Read-TaC9RpsSnapshot $files[0].FullName $script:caseRoot
    $journal=[IO.File]::ReadAllText((Join-Path $files[0].DirectoryName 'journal.json')) | ConvertFrom-Json
    Assert-That (@($journal.Attempted).Count -gt 0) 'mutation intent is recorded before simulated mutation'
    if ($Search) { Assert-That ($journal.Attempted -contains 'windows-search') 'Search intent is durable before Search mutations' }
}
function Set-TaC9RpsRegistry {
    param([string]$Path,[string]$Name,$State)
    Assert-Durable -Search:($Path -eq $script:searchPath)
    if ($State.Exists) { $script:registry[$Path + '|' + $Name]=Copy-Object $State }
    else { $script:registry.Remove($Path + '|' + $Name) }
}
function Get-TaC9RpsServices { param($Plan) }
function Test-TaC9RpsExplicitServiceIdentity { param($Name); return ($Name -eq 'WSearch' -and $script:installed -and !$script:identityMismatch) }
function Test-TaC9RpsSearchRegistration { return $script:searchRegistered }
function Get-TaC9RpsPower { param($Directory); [pscustomobject]@{ ActiveGuid='381b4222-f694-41f0-9685-ff5bb260df2e'; Existing=$false; ExportFile=''; ExportHash='' } }
function Set-TaC9RpsPower { param($Operation,$Directory,$Restore); Assert-Durable }
function Get-TaC9RpsInput { [pscustomobject]@{ Mouse=@(6,10,1); KeyboardDelay=@(2); KeyboardSpeed=@(15); MenuDelay=@(400); Sticky=@(8,511); Toggle=@(8,63); Filter=@(24,127,100,400,50,0) } }
function Set-TaC9RpsInput { param($State); Assert-Durable }
function Get-TaC9RpsHagsSupport { param($Directory); [pscustomobject]@{ Supported=$false; Reason='Inert fixture omits HAGS.' } }
function Get-TaC9RpsRss { }
function Get-TaC9RpsNagle { }
function Get-TaC9RpsTrim { }
function Get-Service {
    param([string]$Name,$ErrorAction)
    if ($Name -and $Name -ne 'WSearch') { throw 'Unexpected service access in Search fixture.' }
    if ($script:installed) { return $script:service }
    if ($Name) { throw 'Fixture service no longer exists.' }
}
function Set-Service {
    param([string]$Name,[string]$StartupType,$ErrorAction)
    Assert-That ($Name -eq 'WSearch') 'only WSearch startup can change'
    Assert-Durable -Search
    if ($script:failStartup) { throw 'Injected Search startup access failure.' }
    if (-not $script:installed) { throw 'Fixture service no longer exists.' }
    $mode=switch ($StartupType) { 'Automatic' {2} 'Manual' {3} 'Disabled' {4} default {throw 'Unexpected startup mode.'} }
    if (-not $script:ignoreStartupWrite) {
        $script:service.StartType=$mode
        $script:registry[$script:searchPath + '|Start']=[pscustomobject]@{ Exists=$true; Kind='DWord'; Value=$mode }
    }
    $script:events.Add('Startup:' + $mode)
}
function Stop-Service {
    param([string]$Name,[switch]$Force,$ErrorAction)
    Assert-That ($Name -eq 'WSearch' -and -not $Force) 'stop is limited to Search without dependency cascade'
    Assert-Durable -Search
    if ($script:failStop) { throw 'Injected active-dependent service refusal.' }
    $script:service.Status='Stopped'
    $script:events.Add('Stop')
}
function Get-TaC9RpsSearchDelayedStart {
    if (!$script:installed -and $script:probeError) { throw [ComponentModel.Win32Exception]::new([int]$script:probeError) }
    if ($script:unsupportedQuery) { throw [ComponentModel.Win32Exception]::new(124) }
    return $script:delayedEnabled
}
function Set-TaC9RpsSearchDelayedStart {
    param([bool]$Enabled)
    Assert-Durable -Search
    if ($script:unsupportedChange -and $Enabled) { throw [ComponentModel.Win32Exception]::new(87) }
    if ($script:failDelayed) { throw 'Injected delayed startup failure.' }
    if (-not $script:ignoreDelayedWrite) { $script:delayedEnabled=$Enabled }
    # The native API persists the BOOL. The module must restore absence when that
    # was the original registry representation, while retaining the SCM value.
    $script:registry[$script:searchPath + '|DelayedAutoStart']=[pscustomobject]@{ Exists=$true; Kind='DWord'; Value=[int]$Enabled }
    $script:events.Add('Delayed:' + $Enabled)
}
function Initialize-SearchFixture {
    param([string]$Name,[int]$Start=3,[bool]$Running=$false,[int]$Delayed=-1)
    $script:caseRoot=Join-Path $fixtureRoot $Name
    [IO.Directory]::CreateDirectory($script:caseRoot) | Out-Null
    $script:searchPath='HKLM:\SYSTEM\CurrentControlSet\Services\WSearch'
    $script:registry=@{}
    $script:events=New-Object Collections.Generic.List[string]
    $script:installed=$true; $script:failStartup=$false; $script:failStop=$false; $script:failStart=$false; $script:failDelayed=$false; $script:ignoreStartupWrite=$false; $script:ignoreDelayedWrite=$false
    $script:unsupportedQuery=$false; $script:unsupportedChange=$false
    $script:searchRegistered=$true; $script:identityMismatch=$false; $script:probeError=1060
    $script:delayedEnabled=($Delayed -eq 1)
    $script:service=[pscustomobject]@{ Name='WSearch'; StartType=$Start; Status=$(if ($Running) {'Running'} else {'Stopped'}) }
    $script:service | Add-Member ScriptMethod Start {
        Assert-Durable -Search
        if ($script:failStart -or $this.StartType -eq 4) { throw 'Injected Search start refusal.' }
        $this.Status='Running'; $script:events.Add('Start')
    }
    $script:service | Add-Member ScriptMethod Stop { throw 'Unsafe dependency-cascading Stop was used.' }
    $script:service | Add-Member ScriptMethod WaitForStatus { param($Expected,$Timeout); if ([string]$Expected -ne $this.Status) { throw 'Search did not reach requested state.' } }
    $script:registry[$script:searchPath + '|Start']=[pscustomobject]@{ Exists=$true; Kind='DWord'; Value=$Start }
    if ($Delayed -ge 0) { $script:registry[$script:searchPath + '|DelayedAutoStart']=[pscustomobject]@{ Exists=$true; Kind='DWord'; Value=$Delayed } }
    $script:beforeSearch=Get-TaC9RpsSearchService
    $powerFile=Join-Path $script:caseRoot 'fixture.pow'
    [IO.File]::WriteAllText($powerFile,'INERT POWER FILE')
    $script:configuration=[pscustomobject]@{ Mode='Apply'; ProgressPath=(Join-Path $script:caseRoot 'apply.txt'); BackupRoot=$script:caseRoot; PowerPlan=$powerFile; ValorantCompatible=$false }
}
function Restore-SearchFixture {
    param($Result)
    Invoke-TaC9RpsWorker ([pscustomobject]@{ Mode='Restore'; ProgressPath=(Join-Path $script:caseRoot 'restore.txt'); BackupRoot=$script:caseRoot; SnapshotPath=$Result.SnapshotPath })
}

foreach ($choice in @('Enable','Disable')) {
    foreach ($start in @(2,3,4)) {
        foreach ($running in @($false,$true)) {
            foreach ($delayed in @(-1,0,1)) {
                Initialize-SearchFixture ($choice + '-' + $start + '-' + $running + '-' + $delayed) $start $running $delayed
                $script:configuration | Add-Member NoteProperty WindowsSearchChoice $choice
                $result=Invoke-TaC9RpsWorker $script:configuration
                Assert-That ($result.ExitCode -eq 0) ('Search apply succeeded: ' + $choice)
                $current=Get-TaC9RpsSearchService
                Assert-That ($current.Start.Value -eq $(if ($choice -eq 'Enable') {2} else {4}) -and $current.Running -eq ($choice -eq 'Enable')) 'choice sets verified startup and runtime state'
                if ($choice -eq 'Enable') { Assert-That ($current.DelayedEnabled -and $current.DelayedAutoStart.Value -eq 1) 'Enable uses automatic delayed startup' }
                else { Assert-That ((Json $current.DelayedAutoStart) -eq (Json $script:beforeSearch.DelayedAutoStart)) 'Disable preserves delayed metadata' }
                $restored=Restore-SearchFixture $result
                Assert-That ($restored.ExitCode -eq 0 -and $restored.Status -eq 'Restored') 'Search restore succeeds'
                Assert-That ((Json (Get-TaC9RpsSearchService)) -eq (Json $script:beforeSearch)) 'Search restore exactly matches saved startup, absent/value delayed metadata, SCM delayed mode and running state'
                if ($start -eq 4 -and $running) { Assert-That ($script:events -contains 'Startup:3') 'disabled but running restore uses temporary Manual before final Disabled' }
            }
        }
    }
}

foreach ($choice in @('Keep','MissingProperty')) {
    Initialize-SearchFixture ('keep-' + $choice) 3 $false 0
    if ($choice -eq 'Keep') { $script:configuration | Add-Member NoteProperty WindowsSearchChoice 'Keep' }
    $result=Invoke-TaC9RpsWorker $script:configuration
    $snapshot=Read-TaC9RpsSnapshot $result.SnapshotPath $script:caseRoot
    Assert-That ($result.ExitCode -eq 0 -and @($snapshot.Operations | Where-Object Type -eq WindowsSearch).Count -eq 0 -and $script:events.Count -eq 0) 'Keep and old caller configurations do not touch Search'
    $snapshot.PSObject.Properties.Remove('WindowsSearchChoice')
    Assert-TaC9RpsSnapshot $snapshot $result.SnapshotPath $script:caseRoot
    Assert-That $true 'schema2 snapshots lacking Search choice remain valid'
}

foreach ($choice in 'Disable','Enable') {
    foreach ($scenario in 'absent','denied','hidden','registration-only','mismatched') {
        Initialize-SearchFixture ("$choice-$scenario")
        $script:configuration | Add-Member NoteProperty WindowsSearchChoice $choice
        $script:installed=($scenario -eq 'mismatched')
        $script:identityMismatch=($scenario -eq 'mismatched')
        $script:searchRegistered=$script:installed -or $scenario -eq 'registration-only'
        if (!$script:searchRegistered) { $script:registry.Remove($script:searchPath + '|Start') }
        if ($scenario -eq 'denied') { $script:probeError=5 }
        if ($scenario -eq 'hidden') { $script:probeError=0 }
        $result=Invoke-TaC9RpsWorker $script:configuration
        $snapshot=Read-TaC9RpsSnapshot $result.SnapshotPath $script:caseRoot
        $progress=[IO.File]::ReadAllText($script:configuration.ProgressPath)
        $journal=Get-Content (Join-Path (Split-Path $result.SnapshotPath -Parent) 'journal.json') -Raw | ConvertFrom-Json
        Assert-That ($script:events.Count -eq 0 -and @($snapshot.Operations | Where-Object Type -eq WindowsSearch).Count -eq 0 -and 'windows-search' -notin $journal.Attempted) "no Search changes or undo on $choice-$scenario"
        if ($choice -eq 'Disable' -and $scenario -eq 'absent') {
            Assert-That ($result.ExitCode -eq 0 -and !$result.Failures.Count -and $progress -match 'OK\|0\|\d+\|Windows Search indexing is already off' -and !$result.AllowPartialMaintenance) 'confirmed absent Search already satisfies No'
            $restored=Restore-SearchFixture $result
            Assert-That ($restored.ExitCode -eq 0 -and !$script:events.Count) 'restore never recreates a missing service'
        } else {
            Assert-That ($result.ExitCode -eq 1 -and $result.Failures.Count -eq 1 -and $result.AllowPartialMaintenance) "one isolated Search failure on $choice-$scenario"
            if ($scenario -eq 'absent') {
                Assert-That ($result.Failures[0] -like '*Restore the missing Windows Search service*') 'missing Search cannot be enabled'
            } else {
                Assert-That ($result.Failures[0] -like 'Windows Search was left unchanged*' -and $progress -notmatch 'indexing is already off') "unverified service stays distinct from absent on $choice-$scenario"
                if ($scenario -eq 'registration-only') { Assert-That ($result.Failures[0] -like '*registry key still exists*') 'an orphan registration is explicitly identified' }
            }
        }
    }
}

Initialize-SearchFixture 'canceled-search-probe'
$script:installed=$false; $script:probeError=1223
$script:configuration | Add-Member NoteProperty WindowsSearchChoice Disable
$result=Invoke-TaC9RpsWorker $script:configuration
Assert-That ($result.ExitCode -eq 1 -and !$script:events.Count -and !$result.AllowPartialMaintenance -and !$result.WindowsRestorePoint) 'cancellation interrupts planning before any writes'

foreach ($limitation in 'unsupportedChange','unsupportedQuery') {
    Initialize-SearchFixture $limitation 3 $false 0
    Set-Variable -Scope Script -Name $limitation -Value $true
    $before=Get-TaC9RpsSearchService
    $script:configuration | Add-Member NoteProperty WindowsSearchChoice 'Enable'
    $result=Invoke-TaC9RpsWorker $script:configuration
    $current=Get-TaC9RpsSearchService
    Assert-That ($result.ExitCode -eq 0 -and $current.Start.Value -eq 2 -and $current.Running -and !$current.DelayedEnabled -and ($result.Warnings -join ' ') -like '*did not support delayed startup*') ('unsupported delay uses verified Automatic startup: '+$limitation)
    $restored=Restore-SearchFixture $result
    Assert-That ($restored.ExitCode -eq 0 -and (Json (Get-TaC9RpsSearchService)) -eq (Json $before)) 'restores exact state after delayed-start fallback'
}

# WSearch is frequently Automatic (Delayed Start) before choosing Off. Windows
# can refuse a delay write once Disabled; turning Off must never need one.
Initialize-SearchFixture 'disable-delayed-automatic' 2 $true 1
$script:failDelayed=$true
$script:configuration | Add-Member NoteProperty WindowsSearchChoice 'Disable'
$result=Invoke-TaC9RpsWorker $script:configuration
$current=Get-TaC9RpsSearchService
Assert-That ($result.ExitCode -eq 0 -and $current.Start.Value -eq 4 -and !$current.Running -and -not @($script:events|Where-Object {$_ -like 'Delayed:*'}).Count) 'turning Off never calls the delayed-start writer'
$script:failDelayed=$false
$restored=Restore-SearchFixture $result
Assert-That ($restored.ExitCode -eq 0 -and (Json (Get-TaC9RpsSearchService)) -eq (Json $script:beforeSearch)) 'restores the prior Automatic (Delayed Start) and Running service'

foreach ($valorant in $true,$false) {
    foreach ($xbox in $true,$false) {
        foreach ($search in 'Enable','Disable') {
            Initialize-SearchFixture ("compat-v$valorant-x$xbox-$search") $(if ($search -eq 'Enable') {4}else{2}) ($search -eq 'Disable') 0
            $script:configuration.ValorantCompatible=$valorant
            $script:configuration | Add-Member NoteProperty XboxCompatible $xbox
            $script:configuration | Add-Member NoteProperty WindowsSearchChoice $search
            $result=Invoke-TaC9RpsWorker $script:configuration
            $current=Get-TaC9RpsSearchService
            Assert-That ($result.ExitCode -eq 0 -and $current.Start.Value -eq $(if($search -eq 'Enable'){2}else{4}) -and $current.Running -eq ($search -eq 'Enable')) ("verified $search overrides the service profile in VALORANT=$valorant Xbox=$xbox")
            $restored=Restore-SearchFixture $result
            Assert-That ($restored.ExitCode -eq 0 -and (Json (Get-TaC9RpsSearchService)) -eq (Json $script:beforeSearch)) 'all eight preference combinations restore exact original startup and run state'
        }
    }
}

foreach ($failure in @('failStartup','failDelayed','failStart','failStop','ignoreStartupWrite','ignoreDelayedWrite')) {
    $choice=if ($failure -eq 'failStop') {'Disable'} else {'Enable'}
    Initialize-SearchFixture $failure 3 ($failure -eq 'failStop') 0
    Set-Variable -Scope Script -Name $failure -Value $true
    $script:configuration | Add-Member NoteProperty WindowsSearchChoice $choice
    $result=Invoke-TaC9RpsWorker $script:configuration
    Assert-That ($result.ExitCode -eq 1 -and ($result.Failures -join ' ') -match 'Windows Search') 'Search failures or ignored writes remain real errors'
    $journal=[IO.File]::ReadAllText((Join-Path ([IO.Path]::GetDirectoryName($result.SnapshotPath)) 'journal.json')) | ConvertFrom-Json
    Assert-That ($journal.Attempted -contains 'windows-search' -and $journal.Completed -notcontains 'windows-search') 'partially applied Search remains recoverable'
    Set-Variable -Scope Script -Name $failure -Value $false
    $restored=Restore-SearchFixture $result
    Assert-That ($restored.ExitCode -eq 0 -and (Json (Get-TaC9RpsSearchService)) -eq (Json $script:beforeSearch)) 'failed Search application restores its original state'
}

Initialize-SearchFixture 'validation'
$script:configuration | Add-Member NoteProperty WindowsSearchChoice 'Enable'
$result=Invoke-TaC9RpsWorker $script:configuration
$snapshot=Read-TaC9RpsSnapshot $result.SnapshotPath $script:caseRoot
foreach ($variation in @('missing-choice','keep-choice','wrong-choice','wrong-name','wrong-before-name','generic-service','wrong-id','invalid-running','invalid-delayed','invalid-start')) {
    $invalid=Copy-Object $snapshot
    $op=$invalid.Operations | Where-Object Type -eq WindowsSearch
    switch ($variation) {
        'missing-choice' { $invalid.PSObject.Properties.Remove('WindowsSearchChoice') }
        'keep-choice' { $invalid.WindowsSearchChoice='Keep' }
        'wrong-choice' { $op.Choice='Disable' }
        'wrong-name' { $op.Name='WinDefend' }
        'wrong-before-name' { $op.Before.Name='wuauserv' }
        'generic-service' { $op.Type='Service'; $op | Add-Member NoteProperty Target 4 }
        'wrong-id' { $op.Id='other-search' }
        'invalid-running' { $op.Before.Running='true' }
        'invalid-delayed' { $op.Before.DelayedAutoStart=[pscustomobject]@{ Exists=$true; Kind='String'; Value='1' } }
        'invalid-start' { $op.Before.Start.Value=0 }
    }
    Assert-Throws { Assert-TaC9RpsSnapshot $invalid $result.SnapshotPath $script:caseRoot } ('Search scope/state validation rejects ' + $variation)
}

# Test the public contract without executing a generated runner.
function Get-TaC9RpsRoot { return $fixtureRoot }
function Find-TaC9RpsPowerPlan { return 'inert-power.pow' }
function New-TaC9RpsRunnerFile { param($Configuration); return $Configuration }
Assert-Throws { New-TaC9ReviewedPersonalSettingsRunner -ProgressPath 'inert.txt' } 'missing VALORANT choice must not turn off virtualization'
$runnerConfiguration=New-TaC9ReviewedPersonalSettingsRunner -ProgressPath 'inert.txt' -ValorantCompatible $true
Assert-That (!$runnerConfiguration.WindowsVirtualizationOff) 'Yes keeps the compatible profile'
Assert-That ($runnerConfiguration.WindowsSearchChoice -eq 'Keep') 'public default is backward compatible Keep'
foreach ($choice in @('Enable','Disable')) {
    $runnerConfiguration=New-TaC9ReviewedPersonalSettingsRunner -ProgressPath 'inert.txt' -WindowsSearchChoice $choice -ValorantCompatible $false
    Assert-That ($runnerConfiguration.WindowsVirtualizationOff) 'Explicit No requests the local Windows virtualization change'
    Assert-That ($runnerConfiguration.WindowsSearchChoice -eq $choice) 'public runner forwards explicit Search choice'
}
Assert-Throws { New-TaC9ReviewedPersonalSettingsRunner -ProgressPath 'inert.txt' -WindowsSearchChoice 'Other' } 'public runner rejects invalid Search choices'
$report=[pscustomobject]@{ Passed=$script:checks; FixtureRoot=$fixtureRoot; PowerShellVersion=$PSVersionTable.PSVersion.ToString(); HostSettingsChanged=$false }
Write-TaC9RpsJson (Join-Path $fixtureRoot 'test-summary.json') $report
if ($EvidenceDirectory) {
    [IO.Directory]::CreateDirectory($EvidenceDirectory)|Out-Null
    if ($StagedEngine) { $report|Add-Member NoteProperty StagedSHA256 (Get-FileHash -LiteralPath $StagedEngine).Hash }
    $name=if ($StagedEngine) { 'windows-search-staged.json' } else { 'windows-search-source.json' }
    Write-TaC9RpsJson (Join-Path $EvidenceDirectory $name) $report
}
$report | ConvertTo-Json
