[CmdletBinding()]
param([string]$ReportPath,[string]$EnginePath)
$ErrorActionPreference = 'Stop'
$project = Split-Path -Parent $PSScriptRoot
function Read-Ast([string]$path) {
    $tokens=$null; $errors=$null
    $ast=[Management.Automation.Language.Parser]::ParseFile($path,[ref]$tokens,[ref]$errors)
    if ($errors.Count) {throw ('Parse failed: '+$path)}
    return $ast
}
function Check([bool]$ok,[string]$message) {
    if (!$ok) {throw $message}
    $script:checks++
}
function Reject([scriptblock]$action,[string]$reason) {
    $caught=$false
    try {& $action | Out-Null} catch {$caught=$true}
    Check $caught $reason
}
function Definition($ast,[string]$name) {
    $match=$ast.Find({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq $name},$true)
    if (!$match) {throw ('Missing definition: '+$name)}
    return $match
}
function Load-Branch($ast,[string]$name,[string[]]$commands) {
    $clauses=@(foreach ($sw in $ast.FindAll({param($n) $n -is [Management.Automation.Language.SwitchStatementAst]},$true)) {
        foreach ($clause in $sw.Clauses) {if($clause.Item1.Value -ceq $name){$clause.Item2}}
    })
    if($clauses.Count -ne 1){throw ('Unrecognized action: '+$name)}
    foreach($command in $clauses[0].FindAll({param($n)$n -is [Management.Automation.Language.CommandAst]},$true)) {
        if ($command.GetCommandName() -notin $commands){throw ('Unmocked command in action: '+$command.Extent.Text)}
    }
    return [scriptblock]::Create($clauses[0].Extent.Text.Trim().Substring(1,$clauses[0].Extent.Text.Trim().Length-2))
}
$script:checks=0
if (!$EnginePath) {$EnginePath=Join-Path $project 'build\v3\prepared\TaC9 V3 Windows.ps1'}
$engine=Read-Ast $EnginePath
$adapter=Read-Ast (Join-Path $project 'src\PremiumWindowsAction.ps1')
foreach($name in @('Items','TaC9AdvancedRegistryTweaks','TaC9ServiceProfileB64','TaC9UpdateProtectedServices')) {
    $literal=$engine.Find({param($n)$n -is [Management.Automation.Language.AssignmentStatementAst] -and $n.Left.Extent.Text -ceq ('$script:'+$name)},$true)
    if(!$literal -or $literal.Find({param($n)$n -is [Management.Automation.Language.CommandAst] -or $n -is [Management.Automation.Language.InvokeMemberExpressionAst]},$true)) {throw ('Expected a literal catalog: '+$name)}
    . ([scriptblock]::Create($literal.Extent.Text))
}
foreach($name in @('Get-TaC9BaseServiceName','Test-TaC9BlockedAsusService','Test-TaC9ProtectedDualPcStreamingService')) {
    . ([scriptblock]::Create((Definition $engine $name).Extent.Text))
}
foreach($name in @('Resolve-TaC9PremiumWindowsCard','Resolve-TaC9PremiumWindowsCardSelection','Resolve-TaC9PremiumWindowsProbe','Get-TaC9PremiumWindowsCardSettings')) {
    . ([scriptblock]::Create((Definition $adapter $name).Extent.Text))
}
$decodedTaC9Services=[Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($script:TaC9ServiceProfileB64))|ConvertFrom-Json
$profileAssignment=$engine.Find({param($n)$n -is [Management.Automation.Language.AssignmentStatementAst] -and $n.Left.Extent.Text -ceq '$script:TaC9ServiceProfile'},$true)
foreach($command in $profileAssignment.FindAll({param($n)$n -is [Management.Automation.Language.CommandAst]},$true)){
    if($command.GetCommandName() -notin @('Get-TaC9BaseServiceName','Test-TaC9BlockedAsusService','Test-TaC9ProtectedDualPcStreamingService','Where-Object','ForEach-Object')){throw 'Unexpected service filter'}
}
. ([scriptblock]::Create($profileAssignment.Extent.Text))
$LogsDir=$PSScriptRoot
function New-TaC9ServicesRunner {param($SelectedServices,$CreateRestorePoint,$RunLabel,$ProgressPath) $script:lastServices=@($SelectedServices);return 'inert'}
function Start-TaC9PremiumPowerShellRunner {param($RunnerPath,$RetainedProgressPath) if($RunnerPath -cne 'inert'){throw 'Unexpected worker'};return 0}
function Write-TaC9PremiumResult {param($Success,$Message,$Data,$ExitCode) $script:lastResult=@{success=$Success;data=$Data;exit=$ExitCode}}
function Set-TaC9ServiceToggleState {param($Name,$Value) $script:selections[$Name]=$Value}
function New-TaC9AdvancedRegistryRunner {param($TweakId,$ChoiceLabel,$ChoiceValue) $script:lastOption=@{id=$TweakId;value=$ChoiceValue};return 'inert'}
function Set-TaC9AdvancedRegistryState {param($TweakId,$Label,$Value)}
$script:selections=@{}
$safe=@('Where-Object','Get-Date','Join-Path','Select-Object','ForEach-Object','Start-TaC9PremiumPowerShellRunner','Write-TaC9PremiumResult')
$service=Load-Branch $adapter 'service-control' ($safe+@('Test-TaC9BlockedAsusService','Test-TaC9ProtectedDualPcStreamingService','Get-TaC9BaseServiceName','New-TaC9ServicesRunner'))
$batch=Load-Branch $adapter 'apply-services' ($safe+@('Set-TaC9ServiceToggleState','New-TaC9ServicesRunner'))
$registry=Load-Branch $adapter 'apply-registry' ($safe+@('Set-TaC9AdvancedRegistryState','New-TaC9AdvancedRegistryRunner'))
$serviceRoutes=0; $protectedRejections=0
foreach ($row in $script:TaC9ServiceProfile) {
    foreach ($mode in @('Enable','Manual','Disable','Profile')) {
        $request=@{name=$row.Name;mode=$mode}
        if ($mode -eq 'Disable' -and $row.Name -match '^(WlanSvc|WFDSConMgrSvc|mpssvc|WinDefend|WdNisSvc|SecurityHealthService|wscsvc|Sense)$') {
            Reject $service ('A protected service cannot be disabled: '+$row.Name); $protectedRejections++; continue
        }
        $script:lastResult=$null; & $service
        $value=$script:lastResult.data
        $expected=@{Enable=@('Auto','Running');Manual=@('Manual','Any');Disable=@('Disabled','Stopped');Profile=@($row.StartMode,$row.State)}[$mode]
        Check ($script:lastResult.success -and $value.Name -ceq $row.Name -and $value.StartMode -ceq $expected[0] -and $value.State -ceq $expected[1]) ('Unexpected service target: '+$row.Name+' '+$mode)
        $serviceRoutes++
    }
}
$allNames=@($script:TaC9ServiceProfile | ForEach-Object Name)
$request=@{names=@(); windowsSearch='Disable'}
Reject $batch 'An empty selection must not target every service.'
Check (!$script:selections.Count) 'Reject an empty request before touching any saved selection.'
$request.names=@('__not_an_installed_target__')
Reject $batch 'A wholly unknown selection must be rejected.'
$request.names=@($allNames[0]); &$batch
Check ($script:lastServices.Count -eq 1 -and $script:lastServices[0].Name -ceq $allNames[0]) 'Only the requested service should be selected.'
$request.names=$allNames; &$batch
Check ($script:lastServices.Count -eq $allNames.Count) 'An explicit selection of all profile targets still works.'
foreach($outside in @('WinDefend','ASUSUpdateCheck','WlanSvc','FDResPub')) {
    $request=@{name=$outside;mode='Disable'}
    Reject $service ('An excluded system or vendor service must never reach a worker: '+$outside)
}
$optionCount=0
foreach ($row in $script:TaC9AdvancedRegistryTweaks) {
    foreach ($option in $row.Options) {
        $request=@{id=$row.Id;value=$option.Value}
        & $registry
        Check ($script:lastResult.success -and $script:lastOption.id -ceq $row.Id -and $script:lastOption.value -ceq $option.Value) ('Registry choice mismatch: '+$row.Id)
        $optionCount++
    }
    $request=@{id=$row.Id;value='not an option'}; Reject $registry ('Allowlist rejected invalid choice: '+$row.Id)
}
Add-Type -AssemblyName System.IO.Compression
$ScriptsDir=Join-Path $project ('test-artifacts\optimization-control-dispatch\'+[guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($ScriptsDir)
$zipFunction=Definition $engine 'Expand-TaC9EmbeddedWindowsScripts'
$archiveData=$zipFunction.Find({param($n)$n -is [Management.Automation.Language.AssignmentStatementAst] -and $n.Left.Extent.Text -ceq '$b64'},$true).Right.Expression.Value
$stream=[IO.MemoryStream]::new([Convert]::FromBase64String($archiveData))
$zip=[IO.Compression.ZipArchive]::new($stream,[IO.Compression.ZipArchiveMode]::Read)
try {
    $cards=@(foreach ($row in $script:Items) {
        $entry=@($zip.Entries | Where-Object Name -eq $row.Script)
        Check ($entry.Count -eq 1) ('Expected bundled script for '+$row.Name)
        $reader=[IO.StreamReader]::new($entry[0].Open()); try {$content=$reader.ReadToEnd()} finally {$reader.Dispose()}
        Check ($row.Script -cmatch '^[0-9]{2}_[A-Za-z0-9_]+\.ps1$') 'Fixture extraction accepts only the named optimization script.'
        [IO.File]::WriteAllText((Join-Path $ScriptsDir $row.Script),$content)
        $tokens=$null;$errors=$null
        [void][Management.Automation.Language.Parser]::ParseInput($content,[ref]$tokens,[ref]$errors)
        Check (!$errors.Count) ('Bundled script does not parse: '+$row.Script)
        if($row.Order -eq 6){Reject {Resolve-TaC9PremiumWindowsCardSelection -Orders @(6)} 'Cleanup is a separate action';continue}
        $selected=Resolve-TaC9PremiumWindowsCardSelection -Orders @($row.Order)
        Check (@($selected.orders).Count -eq 1 -and $selected.orders[0] -eq $row.Order) ('Card cannot be selected: '+$row.Order)
        [ordered]@{order=$row.Order;name=$row.Name;script=$entry[0].FullName;soloOnly=[bool]$row.SoloOnly}
    })
} finally {$zip.Dispose();$stream.Dispose()}
foreach($name in @('Initialize-TaC9LiveManifest','Add-TaC9DiscoveredLiteralRegistryProbes','ConvertTo-TaC9LiveRegistryPath','Get-TaC9LiveAstLiteral','Get-TaC9LiveActionCardOrders','Get-TaC9LivePersistentCardOrders','Get-TaC9LiveCardDefinition','Test-TaC9LiveActionCard','New-TaC9LiveRegistryProbe','New-TaC9LiveRegistryAbsentProbe','New-TaC9LiveRegistryTokenProbe','New-TaC9LiveServiceProbe','New-TaC9LiveBcdProbe','New-TaC9LiveMpProbe','New-TaC9LivePowerSettingProbe','New-TaC9LiveSpecialProbe')) {
    . ([scriptblock]::Create((Definition $engine $name).Extent.Text))
}
function Get-TaC9PersonalWin32PriorityTarget {return 42}
function Write-TaC9LiveAudit {param($Message) throw $Message}
Initialize-TaC9LiveManifest
$visibleOrders=@($cards|ForEach-Object {$_.order})
$probes=@($script:TaC9LiveManifest|Where-Object {$visibleOrders -contains $_.Card -and !(Test-TaC9LiveActionCard $_.Card)})
foreach($probe in $probes) {
    $resolved=Resolve-TaC9PremiumWindowsProbe -Order $probe.Card -ProbeId $probe.Id
    Check ($resolved.Id -ceq $probe.Id -and $resolved.Card -eq $probe.Card) ('Resolve each actual card setting: '+$probe.Id)
}
foreach($row in $cards) {
    $row.probeCount=@($probes|Where-Object Card -eq $row.order).Count
    $row.onDemand=Test-TaC9LiveActionCard $row.order
    Check ($row.onDemand -or $row.probeCount -gt 0) ('Every catalog card must return an on-demand action or track at least one setting: '+$row.name)
}
. ([scriptblock]::Create((Definition $engine 'Get-TaC9LiveCardState').Extent.Text))
function Initialize-TaC9LiveBaseline {return @{BaselineKind='Fixture';CapturedAt='Fixture';Warning='Fixture'}}
function Clear-TaC9LiveStateCache {}
foreach ($repair in @(17,18,19)) {
    $detail=Get-TaC9PremiumWindowsCardSettings $repair
    Check ($detail.state -eq 'Action' -and $detail.canApplyCard -and !$detail.canRestoreCard -and $detail.rows.Count -eq 0) ('The live repair details must route Run and hide Restore: '+$repair)
}
$uiSets=@{}
function Invoke-TaC9ApplyTweaksByItems {param($SelectedItems,$RunLabel,$ConfirmTitle,$CleanupLast,$AskImageRepairAfterCleanup) $script:batchSelection=[ordered]@{requestedOrders=@($SelectedItems | ForEach-Object Order);cleanupLast=[bool]$CleanupLast;offerImageRepair=[bool]$AskImageRepairAfterCleanup}}
foreach($name in @('Invoke-TaC9ApplySet1Tweaks','Invoke-TaC9ApplySet2Tweaks','Invoke-TaC9ApplySet3Tweaks','Invoke-TaC9ApplyAll3SetsTweaks')){
    $definition=Definition $engine $name
    foreach($cmd in $definition.FindAll({param($n)$n -is [Management.Automation.Language.CommandAst]},$true)){
        if($cmd.GetCommandName() -notin @('Where-Object','Sort-Object','Invoke-TaC9ApplyTweaksByItems')){throw 'Unexpected action in batch planner'}
    }
    . ([scriptblock]::Create($definition.Extent.Text)); & $name; $uiSets[$name]=$script:batchSelection
}
$report=[ordered]@{success=$true;checks=$script:checks;runtime='Windows PowerShell fixture';cards=$cards;resolvedLiveSettings=$probes.Count;services=$allNames;serviceRoutesAccepted=$serviceRoutes;protectedDisableRejections=$protectedRejections;registrySelections=$optionCount;registryControls=@($script:TaC9AdvancedRegistryTweaks|ForEach-Object {[ordered]@{id=$_.Id;name=$_.Name;choiceCount=$_.Options.Count}});legacyBatchPlanners=$uiSets;liveSystemWrites=$false}
if($ReportPath){$report|ConvertTo-Json -Depth 8|Set-Content -LiteralPath $ReportPath -Encoding UTF8}
Write-Output ('PASS '+$script:checks+' inert optimization route, service mode, advanced option and bundled payload checks.')
