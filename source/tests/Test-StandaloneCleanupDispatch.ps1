$ErrorActionPreference='Stop'
$project=Split-Path $PSScriptRoot -Parent
$tokens=$null;$errors=$null
$ast=[Management.Automation.Language.Parser]::ParseFile((Join-Path $project 'src\PremiumWindowsAction.ps1'),[ref]$tokens,[ref]$errors)
if($errors.Count){throw 'Adapter parse failed'}
$checks=0
function Check([bool]$Value,[string]$Message){$script:checks++;if(-not $Value){throw $Message}}
$switch=@($ast.FindAll({param($n)$n -is [Management.Automation.Language.SwitchStatementAst] -and $n.Condition.Extent.Text -eq '$premiumAction'},$true))[0]
function Get-Clause([string]$Name) {
    $matches=@($switch.Clauses|Where-Object {$_.Item1.Value -eq $Name})
    Check ($matches.Count -eq 1) ('Expected one adapter route: '+$Name)
    return $matches[0].Item2
}
function New-InertBlock($Clause) { [scriptblock]::Create(($Clause.Statements.Extent.Text -join [Environment]::NewLine)) }
$cleanup=Get-Clause 'cleanup-selected'
$scan=Get-Clause 'query-cleanup-scan'
$folder=Get-Clause 'cleanup-open-folder'
$retired=Get-Clause 'cache-cleanup'
$catalog=Get-Clause 'query-catalog'
# Every command in these routes is mocked or pure path composition.
$safeCommands=@('Invoke-TaC9CleanupWorkspace','Get-TaC9CleanupWorkspaceScan','Open-TaC9CleanupWorkspaceFolder','Join-Path','Write-TaC9PremiumChildProgress','Write-TaC9PremiumResult')
foreach($clause in @($cleanup,$scan,$folder,$retired)) {
    foreach($command in $clause.FindAll({param($n)$n -is [Management.Automation.Language.CommandAst]},$true)) {
        Check ($command.GetCommandName() -in $safeCommands) ('Unmocked cleanup command: '+$command.Extent.Text)
    }
}
foreach($name in @('apply-personal','apply-old-personal','restore-personal','restore-old-personal')) {
    foreach($clause in @($switch.Clauses|Where-Object {$_.Item1.Value -eq $name})) {
        Check ($clause.Item2.Extent.Text -notmatch '(?i)Invoke-TaC9(?:PremiumCacheCleanup|CleanupWorkspace)|cache-cleanup|cleanup-selected') ('Cleanup leaked into '+$name)
    }
}
$LogsDir=Join-Path $project 'test-artifacts\cleanup-dispatch-inert'
$script:invocations=0;$script:result=$null;$script:events=@();$script:backendFail=$false;$script:backendThrow=$false;$script:lastCall=$null
$script:scanCalls=0;$script:folderCalls=0
function Invoke-TaC9CleanupWorkspace {
    param($ScanId,$SelectedIds,[bool]$ConfirmRecycleBin,[bool]$ConfirmShaderReset,[bool]$ConfirmDeepCleanup,$LogRoot,$OnProgress)
    $script:invocations++
    Check ($LogRoot -eq (Join-Path $LogsDir 'Cleanup')) 'Cleanup uses the fixed report root'
    $script:lastCall=[pscustomobject]@{ScanId=$ScanId;SelectedIds=@($SelectedIds);Recycle=$ConfirmRecycleBin;Shaders=$ConfirmShaderReset;Deep=$ConfirmDeepCleanup}
    if($script:backendThrow){throw 'Fixture backend failure'}
    & $OnProgress 50 'Fixture retained files' 'WARN' 2 4
    [pscustomobject]@{Success=(-not $script:backendFail);ExitCode=$(if($script:backendFail){12}else{0});Message='Fixture only';Results=@([pscustomobject]@{id='user-temp';removedFiles=2;removedBytes=19;skippedFiles=1})}
}
function Get-TaC9CleanupWorkspaceScan {
    param($LogRoot)
    $script:scanCalls++
    Check ($LogRoot -eq (Join-Path $LogsDir 'Cleanup')) 'Scan uses the fixed report root'
    if($script:backendThrow){throw 'Fixture scan failure'}
    [pscustomobject]@{scanId='fixture-scan';categories=@([pscustomobject]@{id='user-temp';bytes=19})}
}
function Open-TaC9CleanupWorkspaceFolder {
    param($ScanId,$CategoryId,$LogRoot)
    $script:folderCalls++
    Check ($LogRoot -eq (Join-Path $LogsDir 'Cleanup')) 'Folder resolver uses the fixed report root'
    Check ($ScanId -eq 'fixture-scan' -and $CategoryId -eq 'user-temp') 'Only scan and category identifiers reach folder backend'
    if($script:backendThrow){throw 'Fixture folder failure'}
    [pscustomobject]@{opened=$true;categoryId=$CategoryId}
}
function Write-TaC9PremiumChildProgress {param($Percent,$Stage,$Detail,$State,$StepIndex,$StepTotal);$script:events+=,[pscustomobject]@{Stage=$Stage;State=$State;Step=$StepIndex;Total=$StepTotal}}
function Write-TaC9PremiumResult {param($Success,$Message,$Data,$ExitCode);$script:result=[pscustomobject]@{Success=$Success;Message=$Message;ExitCode=$ExitCode;Data=$Data}}
$cleanupBlock=New-InertBlock $cleanup
$scanBlock=New-InertBlock $scan
$folderBlock=New-InertBlock $folder
foreach($confirmation in @($null,$false,'true',1)) {
    $request=[pscustomobject]@{confirmCleanup=$confirmation;scanId='fixture-scan';selectedIds=@('user-temp')};$blocked=$false
    try{& $cleanupBlock}catch{$blocked=$true}
    Check $blocked 'Cleanup requires explicit Boolean confirmation'
}
foreach($missingField in @('scanId','selectedIds')) {
    $payload=@{confirmCleanup=$true;scanId='fixture-scan';selectedIds=@('user-temp')};$payload.Remove($missingField)
    $request=[pscustomobject]$payload;$blocked=$false
    try{& $cleanupBlock}catch{$blocked=$true}
    Check $blocked ('Missing '+$missingField+' blocks backend invocation')
}
$request=[pscustomobject]@{confirmCleanup=$true};$blocked=$false
try{& (New-InertBlock $retired)}catch{$blocked=$true}
Check $blocked 'Retired all-in-one cleanup cannot be run through a stale client'
Check ($script:invocations -eq 0) 'Invalid or retired requests never invoke cleanup'
foreach($fail in @($false,$true)) {
    $script:backendFail=$fail
    $request=[pscustomobject]@{confirmCleanup=$true;scanId='fixture-scan';selectedIds=@('user-temp','browser-brave');path='C:\';orders=@(6)}
    & $cleanupBlock
    Check ($script:lastCall.ScanId -eq 'fixture-scan' -and ($script:lastCall.SelectedIds -join ',') -eq 'user-temp,browser-brave') 'Selection forwarded exactly without arbitrary paths or legacy card orders'
    Check (-not $script:lastCall.Recycle -and -not $script:lastCall.Shaders -and -not $script:lastCall.Deep) 'Absent secondary confirmations default false'
    Check ($script:result.Success -eq (-not $fail) -and $script:result.ExitCode -eq $(if($fail){12}else{0})) 'Actual cleanup result and exit code propagate'
    Check ($script:result.Data.Results[0].removedBytes -eq 19 -and $script:result.Data.Results[0].skippedFiles -eq 1) 'Per-category removal and skip data preserved'
    Check ($script:events[-1].Stage -eq 'Cleanup' -and $script:events[-1].State -eq 'WARN' -and $script:events[-1].Step -eq 2 -and $script:events[-1].Total -eq 4) 'Structured callback preserves state and progress'
}
$script:backendFail=$false
foreach($confirmation in @($null,$false,'true',1,$true)) {
    $request=[pscustomobject]@{confirmCleanup=$true;scanId='fixture-scan';selectedIds=@('user-temp');confirmRecycleBin=$confirmation;confirmShaderReset=$confirmation;confirmDeepCleanup=$confirmation}
    & $cleanupBlock
    $expected=($confirmation -is [bool] -and $confirmation)
    Check ($script:lastCall.Recycle -eq $expected -and $script:lastCall.Shaders -eq $expected -and $script:lastCall.Deep -eq $expected) 'Secondary confirmation requires true Boolean rather than truthy string or number'
}
$request=[pscustomobject]@{confirmCleanup=$true;scanId='fixture-scan';selectedIds=@('user-temp');ConfirmDeepCleanup=$true}
& $cleanupBlock
Check (-not $script:lastCall.Deep) 'Deep cleanup confirmation must use the exact same field as the native warning gate'
$request=[pscustomobject]@{scanId='fixture-scan';categoryId='user-temp';path='C:\';confirmCleanup=$true}
& $scanBlock
Check ($script:scanCalls -eq 1 -and $script:result.Success -and $script:result.Data.scanId -eq 'fixture-scan') 'Scan returns backend snapshot'
& $folderBlock
Check ($script:folderCalls -eq 1 -and $script:result.Success -and $script:result.Data.opened) 'Folder route returns confirmed backend result'
$script:backendThrow=$true
foreach($block in @($cleanupBlock,$scanBlock,$folderBlock)) {
    $request=[pscustomobject]@{confirmCleanup=$true;scanId='fixture-scan';selectedIds=@('user-temp');categoryId='user-temp'}
    $script:result=$null;$blocked=$false
    try{& $block}catch{$blocked=$true}
    Check ($blocked -and $null -eq $script:result) 'Backend exceptions cannot produce false success'
}
$script:backendThrow=$false
$resolver=@($ast.EndBlock.Statements|Where-Object {$_ -is [Management.Automation.Language.FunctionDefinitionAst] -and $_.Name -eq 'Resolve-TaC9PremiumWindowsCard'})[0]
. ([scriptblock]::Create($resolver.Extent.Text))
$script:Items=@([pscustomobject]@{Order=6;Name='Old cleanup'},[pscustomobject]@{Order=7;Name='Power Plan V2';Category='Power';Desc='Fixture';SoloOnly=$false})
$blocked=$false;try{$null=Resolve-TaC9PremiumWindowsCard 6}catch{$blocked=$true}
Check $blocked 'Old card cannot run through handcrafted selections'
Check ((Resolve-TaC9PremiumWindowsCard 7).Order -eq 7) 'Other cards remain selectable'
function Read-TaC9PremiumWindowsCatalogCache {if($script:useCache){return @([pscustomobject]@{order=6},[pscustomobject]@{order=7})};return $null}
function Get-TaC9LiveCardState {param($CardOrder);[pscustomobject]@{State='Applied';Summary='Fixture'}}
function Get-TaC9ToggleState {param($Order);$false}
function Test-TaC9LiveActionCard {param($Order);$false}
function Save-TaC9PremiumWindowsCatalogCache {param($Rows);Check (@($Rows|Where-Object order -eq 6).Count -eq 0) 'Old cleanup absent from fresh cache'}
foreach($cache in @($false,$true)) {
    $script:useCache=$cache;& (New-InertBlock $catalog)
    Check ($script:result.Success -and @($script:result.Data).Count -eq 1 -and $script:result.Data[0].order -eq 7) 'Old cleanup excluded from fresh and cached catalog'
}
# Only the progress protocol writes to disk, inside test-artifacts.
. (Join-Path $project 'src\PremiumHeadlessCommon.ps1')
[IO.Directory]::CreateDirectory($LogsDir)|Out-Null
$progress=Join-Path $LogsDir ([guid]::NewGuid().ToString('N')+'.progress')
$script:TaC9PremiumCommandLine=@('premium-action','cleanup-selected','progress-file',$progress)
Write-TaC9PremiumChildProgress 50 'Cleanup' 'Fixture skipped' 'SKIP' 2 4
$record=Get-Content -LiteralPath ($progress+'.events') -Raw|ConvertFrom-Json
Check ($record.state -eq 'SKIP' -and $record.stepIndex -eq 2 -and $record.stepTotal -eq 4) 'Selected cleanup uses ordered progress event stream'
[pscustomobject]@{Passed=$true;Checks=$checks;ActualCleanupExecuted=$false}|ConvertTo-Json
