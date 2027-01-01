param([string]$BaselineAdapter)
$ErrorActionPreference = 'Stop'
$project = Split-Path $PSScriptRoot -Parent
$testRoot = Join-Path $project ('test-artifacts\reviewed-personal-dispatch\' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $testRoot -Force | Out-Null
$script:checks = 0
function Assert-Dispatch([bool]$Value, [string]$Message) {
    $script:checks++
    if (-not $Value) { throw $Message }
}
function Read-DispatchAst([string]$Path) {
    $tokens = $null; $errors = $null
    $ast = [Management.Automation.Language.Parser]::ParseFile($Path, [ref]$tokens, [ref]$errors)
    Assert-Dispatch ($errors.Count -eq 0) ('Parse: ' + $Path)
    return $ast
}
function Find-DispatchSwitch($Ast) {
    # The individual tweak route also switches on $premiumAction. Locate the
    # outer action table by its reviewed query, then require every tested route.
    $matches = @($Ast.FindAll({ param($node)
        $node -is [Management.Automation.Language.SwitchStatementAst] -and
            $node.Condition.Extent.Text -eq '$premiumAction' -and
            @($node.Clauses | Where-Object { $_.Item1 -is [Management.Automation.Language.StringConstantExpressionAst] -and $_.Item1.Value -eq 'query-personal' }).Count -eq 1
    }, $true))
    Assert-Dispatch ($matches.Count -eq 1) 'Exactly one premium action table handles reviewed Personal Settings'
    return $matches[0]
}
function Find-DispatchClause($Switch, [string]$Name) {
    $matches = @($Switch.Clauses | Where-Object { $_.Item1.Value -eq $Name })
    Assert-Dispatch ($matches.Count -eq 1) ('Exactly one branch: ' + $Name)
    return $matches[0].Item2
}
function Find-DispatchFunction($Ast, [string]$Name) {
    $matches = @($Ast.EndBlock.Statements | Where-Object { $_ -is [Management.Automation.Language.FunctionDefinitionAst] -and $_.Name -eq $Name })
    Assert-Dispatch ($matches.Count -eq 1) ('Exactly one function: ' + $Name)
    return $matches[0]
}

$sourceAst = Read-DispatchAst (Join-Path $project 'src\PremiumWindowsAction.ps1')
$resolverAst = Read-DispatchAst (Join-Path $project 'src\PremiumValorantCompatibility.ps1')
# Load the real pure resolver alone. The compatibility module's baseline/readiness
# functions and the production adapter startup block are never executed.
. ([scriptblock]::Create((Find-DispatchFunction $resolverAst 'Resolve-TaC9ValorantChoice').Extent.Text))
$planAst=Read-DispatchAst (Join-Path $project 'src\PremiumPersonalSettingsV2.ps1')
. ([scriptblock]::Create((Find-DispatchFunction $planAst 'Get-TaC9RpsXboxChoice').Extent.Text))
$sourceSwitch = Find-DispatchSwitch $sourceAst
if (!$BaselineAdapter) { $BaselineAdapter=Join-Path $project 'backups\personal-rebuild-20260919\src\PremiumWindowsAction.ps1' }
$backupAst = Read-DispatchAst $BaselineAdapter
$names = @('query-personal', 'apply-personal', 'restore-personal')
$clauses = @{}
foreach ($name in $names) { $clauses[$name] = Find-DispatchClause $sourceSwitch $name }

# Fail closed if a future branch introduces an unmocked command. The production
# adapter, startup block, generator bodies and generated workers are never run.
$allowedCommands = @(
    'Get-TaC9ReviewedPersonalBackup', 'Get-TaC9LatestPersonalSettingsBackup',
    'Get-TaC9PremiumReviewedPersonalPreferences', 'Get-TaC9PremiumPersonalPreferences',
    'Write-TaC9PremiumResult', 'Resolve-TaC9ValorantChoice', 'Get-TaC9RpsXboxChoice', 'Test-TaC9SecurityEdition',
    'Join-Path', 'Get-Date', 'New-TaC9ReviewedPersonalSettingsRunner',
    'New-TaC9ReviewedPersonalRestoreRunner', 'New-TaC9PersonalSettingsRunner',
    'New-TaC9PersonalSettingsRestoreRunner', 'Start-TaC9ApplyProcessHidden',
    'Wait-TaC9PremiumProcess', 'Save-TaC9PremiumReviewedPersonalPreferences',
    'Save-TaC9PremiumPersonalPreferences', 'Test-Path', 'Get-Content', 'ConvertFrom-Json', 'Where-Object', 'Select-Object'
)
foreach ($name in $names) {
    foreach ($command in $clauses[$name].FindAll({ param($node) $node -is [Management.Automation.Language.CommandAst] }, $true)) {
        Assert-Dispatch ($command.GetCommandName() -in $allowedCommands) ('Inert command allowlist: ' + $command.Extent.Text)
    }
}
$outerTry = $sourceSwitch.Parent.Parent
Assert-Dispatch ($outerTry -is [Management.Automation.Language.TryStatementAst]) 'Dispatch catch is the real adapter catch'
$catchBody = $outerTry.CatchClauses[0].Body.Extent.Text
$switchBody = ($names | ForEach-Object { "'" + $_ + "' " + $clauses[$_].Extent.Text }) -join "`n"
$dispatch = [scriptblock]::Create('try { switch ($premiumAction) {' + "`n" + $switchBody + "`n" + '} } catch ' + $catchBody)

foreach ($name in @('query-old-personal','apply-old-personal','restore-old-personal')) {
    Assert-Dispatch (@($sourceSwitch.Clauses | Where-Object { $_.Item1.Value -eq $name }).Count -eq 0) ('Retired native route absent: '+$name)
}
foreach ($name in @('Save-TaC9PremiumPersonalPreferences')) {
    Assert-Dispatch ((Find-DispatchFunction $sourceAst $name).Extent.Text -ceq (Find-DispatchFunction $backupAst $name).Extent.Text) ('Original preference helper unchanged: ' + $name)
}

$LogsDir = Join-Path $testRoot 'logs'
$reviewedSnapshot = Join-Path $testRoot 'reviewed\snapshot.json'
$oldSnapshot = Join-Path $testRoot 'old'
New-Item -ItemType Directory -Path $LogsDir, (Split-Path $reviewedSnapshot), $oldSnapshot -Force | Out-Null
'{}' | Set-Content -LiteralPath $reviewedSnapshot -Encoding UTF8
function Reset-DispatchFixture {
    $script:fixture = [pscustomobject]@{
        ExitCode = 0; MissingRunner = $false; MissingBackup = $false
        ProgressLines = @('OK|1|1|Fixture setting', 'DONE|1|1|Finished')
        SecurityEdition = $false
        Calls = [Collections.Generic.List[object]]::new()
        Results = [Collections.Generic.List[object]]::new()
        Saved = [Collections.Generic.List[object]]::new()
    }
}
function Test-TaC9SecurityEdition { return [bool]$script:fixture.SecurityEdition }
function Get-TaC9ReviewedPersonalBackup { if (-not $script:fixture.MissingBackup) { [pscustomobject]@{ Path=$reviewedSnapshot } } }
function Get-TaC9LatestPersonalSettingsBackup { if (-not $script:fixture.MissingBackup) { [pscustomobject]@{ Path=$oldSnapshot } } }
function Get-TaC9PremiumReviewedPersonalPreferences { [pscustomobject]@{ windowsSearch='Disable'; valorant=$true; xboxCompatible=$false; securityEdition=$false } }
function Get-TaC9PremiumPersonalPreferences { [pscustomobject]@{ windowsSearch='Enable'; priority='38'; adobe=$true; valorant=$false; securityEdition=$false } }
function Add-RunnerFixture([string]$Kind, $Parameters) {
    $runner = Join-Path $testRoot ($Kind + '.ps1')
    $script:fixture.Calls.Add([pscustomobject]@{ Kind=$Kind; Parameters=$Parameters; Path=$runner })
    if (-not $script:fixture.MissingRunner) { return $runner }
}
function New-TaC9ReviewedPersonalSettingsRunner { param($ProgressPath, [bool]$ValorantCompatible, $WindowsSearchChoice,[bool]$XboxCompatible) Add-RunnerFixture 'reviewed-apply' $PSBoundParameters }
function New-TaC9ReviewedPersonalRestoreRunner { param($ProgressPath, $SnapshotPath) Add-RunnerFixture 'reviewed-restore' $PSBoundParameters }
function New-TaC9PersonalSettingsRunner { param($ProgressPath, $WindowsSearchChoice, $Win32PriorityChoice, $AdobeCompatibilityChoice, [bool]$ValorantCompatible) Add-RunnerFixture 'old-apply' $PSBoundParameters }
function New-TaC9PersonalSettingsRestoreRunner { param($ProgressPath, $SnapshotPath) Add-RunnerFixture 'old-restore' $PSBoundParameters }
function Start-TaC9ApplyProcessHidden { param($RunnerPath) $script:fixture.Calls.Add([pscustomobject]@{ Kind='start'; Path=$RunnerPath }); [pscustomobject]@{ TestOnly=$true; Path=$RunnerPath } }
function Wait-TaC9PremiumProcess {
    param($Process, $RetainedProgressPath, $StartStage, $StartDetail)
    Assert-Dispatch ([bool]$Process.TestOnly) 'Wait receives only inert process fixture'
    if ($script:fixture.ProgressLines.Count) { [IO.File]::WriteAllLines($RetainedProgressPath, [string[]]$script:fixture.ProgressLines) }
    return $script:fixture.ExitCode
}
function Save-TaC9PremiumReviewedPersonalPreferences { param([bool]$Valorant,$WindowsSearch,[bool]$XboxCompatible) $script:fixture.Saved.Add([pscustomobject]@{ Kind='reviewed'; Valorant=$Valorant; WindowsSearch=$WindowsSearch; XboxCompatible=$XboxCompatible }) }
function Save-TaC9PremiumPersonalPreferences { param($WindowsSearch, $Priority, [bool]$Adobe, [bool]$Valorant) $script:fixture.Saved.Add([pscustomobject]@{ Kind='old'; WindowsSearch=$WindowsSearch; Priority=$Priority; Adobe=$Adobe; Valorant=$Valorant }) }
function Write-TaC9PremiumResult { param([bool]$Success, [string]$Message, $Data, [int]$ExitCode) $script:fixture.Results.Add([pscustomobject]@{ Success=$Success; Message=$Message; Data=$Data; ExitCode=$ExitCode }) }
function Write-TaC9PremiumChildProgress { param($Percent, $Stage, $Detail) }
function Start-Process { throw 'Real process launch is forbidden in the dispatch fixture.' }
function Set-Service { throw 'Service mutation is forbidden in the dispatch fixture.' }
function Set-ItemProperty { throw 'Registry mutation is forbidden in the dispatch fixture.' }
function New-ItemProperty { throw 'Registry mutation is forbidden in the dispatch fixture.' }
function Remove-ItemProperty { throw 'Registry mutation is forbidden in the dispatch fixture.' }
function Get-ItemPropertyValue { throw 'Host security-edition lookup is forbidden in the dispatch fixture.' }

function Invoke-DispatchPayload([string]$Action, [object]$Payload) {
    $premiumAction = $Action
    $request = $Payload
    $exitCode = 0
    . $dispatch
    Assert-Dispatch ($script:fixture.Results.Count -eq 1) ($Action + ' reports exactly one result')
    return $script:fixture.Results[0]
}

function Invoke-DispatchFixture([string]$Action, [bool]$Valorant=$false, [string]$Search='Enable') {
    Invoke-DispatchPayload $Action ([pscustomobject]@{ valorant=$Valorant; windowsVirtualizationOff=(!$Valorant); windowsSearch=$Search; priority='38'; adobe=$true; xboxCompatible=$false; confirmRecommendedMaintenance=$false })
}

# The real resolver must retain its standalone security-edition behavior unless
# a Suite caller explicitly enables profile selection.
foreach ($securityEdition in @($false,$true)) {
    foreach ($valorant in @($false,$true)) {
        $payload=[pscustomobject]@{ valorant=$valorant }
        Assert-Dispatch ((Resolve-TaC9ValorantChoice -Request $payload -SecurityEdition $securityEdition -AllowProfileSelection) -eq $valorant) 'Actual selectable resolver honors both explicit Boolean answers on every edition'
        Assert-Dispatch ((Resolve-TaC9ValorantChoice -Request $payload -SecurityEdition $securityEdition) -eq ($securityEdition -or $valorant)) 'Standalone resolver retains its prior default contract without the opt-in switch'
    }
}
Assert-Dispatch (Resolve-TaC9ValorantChoice -Request $null -SecurityEdition $true) 'Standalone security-edition caller can retain its existing forced compatible default'

$invalidPayloads=@(
    $null,
    [pscustomobject]@{},
    [pscustomobject]@{valorant=$null},
    [pscustomobject]@{valorant='false'},
    [pscustomobject]@{valorant='true'},
    [pscustomobject]@{valorant=0},
    [pscustomobject]@{valorant=1},
    [pscustomobject]@{valorant=@($false)},
    [pscustomobject]@{valorant=[pscustomobject]@{value=$false}}
)
foreach ($securityEdition in @($false,$true)) {
    foreach ($payload in $invalidPayloads) {
        $threw=$false
        try { Resolve-TaC9ValorantChoice -Request $payload -SecurityEdition $securityEdition -AllowProfileSelection | Out-Null } catch { $threw=$true }
        Assert-Dispatch $threw 'Actual selectable resolver rejects missing/null/string/numeric/array/object answers'
    }
}

$expectedKinds = @{ 'apply-personal'='reviewed-apply'; 'restore-personal'='reviewed-restore' }
Reset-DispatchFixture
$script:fixture.ProgressLines = @('SKIP|0|3|Unrelated service absent.','WARN|1|3|VALORANT: TPM 2.0 needs review.','DONE_WARN|3|3|Finished with notes.')
$withNotes = Invoke-DispatchFixture 'apply-personal' $true
Assert-Dispatch ($withNotes.Success -and $withNotes.Data.windowsNotes -and $withNotes.Message.Contains('VALORANT: TPM 2.0 needs review.')) 'A successful run surfaces the actual Vanguard follow-up from its own progress log'
Assert-Dispatch ($withNotes.Data.completed -and $withNotes.Data.maintenanceAllowed -and $withNotes.Data.confirmRecommendedMaintenance -eq $false -and $withNotes.Data.failureCount -eq 0) 'Windows with notes confirms completion without preapproving maintenance'
$restoreWarning='No new Windows restore point confirmed. Windows recently created one.'
foreach ($vg in @($false,$true)) {
    Reset-DispatchFixture
    $script:fixture.ProgressLines=@("WARN|0|2|$restoreWarning",'OK|1|2|Power plan','WARN|2|2|VALORANT: Firmware needs review.','DONE_WARN|2|2|Finished with notes.')
    $result=Invoke-DispatchFixture 'apply-personal' $vg
    Assert-Dispatch ($result.Success -and $result.Data.windowsNotes -and $result.Data.failureCount -eq 0 -and $result.Message.StartsWith($restoreWarning)) 'A recent Windows restore point is a visible warning, not a failed setting'
    Assert-Dispatch ($result.Data.completed -and $result.Data.maintenanceAllowed -and !$result.Data.confirmRecommendedMaintenance -and $script:fixture.Saved.Count -eq 1) 'Completed Windows changes still require separate maintenance choices'
    Assert-Dispatch ($result.Message.Contains('VALORANT: Firmware needs review.') -eq $vg) 'A restore warning does not hide the selected Vanguard follow-up'
}
$searchError='Windows Search could not be verified.'
$otherError='Explorer preference denied.'
foreach ($code in @(1,13,0)) {
    Reset-DispatchFixture
    $script:fixture.ExitCode=$code
    $script:fixture.ProgressLines=@("WARN|0|2|$restoreWarning","FAIL|0|2|$searchError",'OK|1|2|Power plan',"ERROR|2|2|$otherError","ERROR|2|2|$otherError","FAIL|2|2|Personal Settings needs attention. $searchError $otherError")
    $result=Invoke-DispatchFixture 'apply-personal'
    Assert-Dispatch (!$result.Success -and !$script:fixture.Saved.Count -and $result.Message.Contains("2 Windows settings need attention. (1) $searchError (2) $otherError")) 'Separate Search and Explorer failures are both visible, excluding replayed events and the final summary'
    Assert-Dispatch ($result.Message.IndexOf($otherError) -eq $result.Message.LastIndexOf($otherError)) 'A replayed event appears once'
    if ($code -eq 13) {
        Assert-Dispatch ($result.Data.failureCount -eq 2 -and $result.Data.maintenanceAllowed -and $result.Message.Contains($restoreWarning)) 'A restore warning remains visible without inflating the failed setting count'
    } else { Assert-Dispatch ($null -eq $result.Data) 'Reporting all errors leaves hard failure handling intact' }
}
Reset-DispatchFixture
$script:fixture.ExitCode=13
$script:fixture.ProgressLines=@('OK|1|4|Power plan',"FAIL|0|4|$searchError",('ERROR|2|4|Long detail '+('x'*600)),"ERROR|3|4|$otherError","ERROR|4|4|$otherError",'FAIL|4|4|Personal Settings needs attention. Full summary')
$result=Invoke-DispatchFixture 'apply-personal'
Assert-Dispatch ($result.Data.failureCount -eq 4 -and $result.Message.Contains($otherError) -and !$result.Message.Contains('x'*180)) 'Identically worded errors on different steps count independently and long details leave room for other issues'
Assert-Dispatch ($result.Message.Contains($script:fixture.Calls[0].Parameters.ProgressPath)) 'A shortened list points to the retained progress log for this run'
foreach ($code in @(1,13,0)) {
    Reset-DispatchFixture
    $script:fixture.ExitCode=$code
    $script:fixture.ProgressLines=@('OK|1|2|Power plan','ERROR|2|2|Explorer preference denied','FAIL|2|2|Personal Settings needs attention. Explorer preference denied')
    $result=Invoke-DispatchFixture 'apply-personal'
    Assert-Dispatch (!$result.Success -and !$script:fixture.Saved.Count -and $result.Message.Contains('Explorer preference denied')) 'Preserve the actual failure, including a false zero exit'
    if ($code -eq 13) {
        Assert-Dispatch ($result.ExitCode -eq 1 -and $result.Data.completed -and $result.Data.maintenanceAllowed -and $result.Data.failureCount -eq 1) 'Only explicitly marked completed Windows errors permit independent maintenance'
    } else { Assert-Dispatch ($null -eq $result.Data) 'Hard errors do not authorize further changes' }
}
foreach ($code in @(13,0)) {
    Reset-DispatchFixture
    $script:fixture.ExitCode=$code
    $script:fixture.ProgressLines=@('OK|1|2|Power plan','ERROR|2|2|Interrupted')
    $result=Invoke-DispatchFixture 'apply-personal'
    Assert-Dispatch (!$result.Success -and $null -eq $result.Data) 'An interrupted worker cannot start maintenance'
}
foreach ($name in $expectedKinds.Keys) {
    foreach ($valorant in @($false, $true)) {
        Reset-DispatchFixture
        $result = Invoke-DispatchFixture $name $valorant
        Assert-Dispatch ($result.Success -and $result.ExitCode -eq 0) ($name + ' successful inert execution')
        Assert-Dispatch ($script:fixture.Calls.Count -eq 2 -and $script:fixture.Calls[0].Kind -eq $expectedKinds[$name] -and $script:fixture.Calls[1].Kind -eq 'start') ($name + ' chooses exactly the intended generator')
        Assert-Dispatch ($script:fixture.Calls[1].Path -ceq $script:fixture.Calls[0].Path) ($name + ' starts the exact returned runner path')
        $parameters = $script:fixture.Calls[0].Parameters
        if ($name -like 'apply-*') {
            Assert-Dispatch ($parameters.ValorantCompatible -eq $valorant) ($name + ' preserves Boolean VALORANT choice')
            Assert-Dispatch ($script:fixture.Saved.Count -eq 1 -and $script:fixture.Saved[0].Kind -eq $(if ($name -eq 'apply-personal') { 'reviewed' } else { 'old' })) ($name + ' saves only its own preferences')
            if ($name -eq 'apply-personal') { Assert-Dispatch ($parameters.Count -eq 4 -and !$parameters.XboxCompatible -and $parameters.WindowsSearchChoice -eq 'Enable' -and $script:fixture.Saved[0].WindowsSearch -eq 'Enable') 'Reviewed generator and separate preferences receive approved Search choice' }
            else { Assert-Dispatch ($parameters.WindowsSearchChoice -eq 'Enable' -and $parameters.Win32PriorityChoice -eq '38' -and $parameters.AdobeCompatibilityChoice -eq 'Yes') 'Old generator receives all original user choices' }
        } else {
            Assert-Dispatch ($parameters.SnapshotPath -ceq $(if ($name -eq 'restore-personal') { $reviewedSnapshot } else { $oldSnapshot })) ($name + ' passes only its own snapshot path')
        }
    }
    Reset-DispatchFixture
    $script:fixture.ExitCode = 37
    $result = Invoke-DispatchFixture $name
    Assert-Dispatch (-not $result.Success -and $result.ExitCode -eq 37) ($name + ' propagates runner failure without success')
    Assert-Dispatch ($script:fixture.Saved.Count -eq 0) ($name + ' does not save successful preferences after failure')
    Reset-DispatchFixture
    $script:fixture.MissingRunner = $true
    $result = Invoke-DispatchFixture $name
    Assert-Dispatch (-not $result.Success -and $result.ExitCode -eq 12 -and @($script:fixture.Calls | Where-Object Kind -eq 'start').Count -eq 0) ($name + ' missing runner cannot launch or report success')
}
foreach ($name in @('restore-personal')) {
    Reset-DispatchFixture
    $script:fixture.MissingBackup = $true
    $result = Invoke-DispatchFixture $name
    Assert-Dispatch (-not $result.Success -and $script:fixture.Calls.Count -eq 0) ($name + ' missing backup cannot generate a runner')
}
foreach ($name in @('apply-personal')) {
    foreach ($securityEdition in @($false,$true)) {
        foreach ($valorant in @($false,$true)) {
            Reset-DispatchFixture
            $script:fixture.SecurityEdition=$securityEdition
            $result=Invoke-DispatchFixture $name $valorant
            Assert-Dispatch ($result.Success -and $script:fixture.Calls[0].Parameters.ValorantCompatible -eq $valorant) ($name + ' uses the actual resolver and honors an explicit standard or compatible selection even on a marked security edition')
            Assert-Dispatch ($script:fixture.Saved.Count -eq 1 -and $script:fixture.Saved[0].Valorant -eq $valorant) ($name + ' persists exactly the selected Boolean after success')
        }
        foreach ($invalid in $invalidPayloads) {
            Reset-DispatchFixture
            $script:fixture.SecurityEdition=$securityEdition
            $payload=[pscustomobject]@{ windowsSearch='Enable'; priority='38'; adobe=$true; xboxCompatible=$false; confirmRecommendedMaintenance=$false }
            if ($null -ne $invalid -and $invalid.PSObject.Properties.Name -contains 'valorant') { $payload | Add-Member NoteProperty valorant $invalid.valorant }
            $result=Invoke-DispatchPayload $name $payload
            Assert-Dispatch (-not $result.Success -and $script:fixture.Calls.Count -eq 0 -and $script:fixture.Saved.Count -eq 0) ($name + ' invalid VALORANT payload cannot generate, launch, or save on any edition')
        }
    }
}
foreach ($xbox in @($false,$true)) {
    foreach ($vg in @($false,$true)) {
        Reset-DispatchFixture
        $payload=[pscustomobject]@{ windowsSearch='Enable'; valorant=$vg; windowsVirtualizationOff=(!$vg); xboxCompatible=$xbox; confirmRecommendedMaintenance=$false }
        $result=Invoke-DispatchPayload 'apply-personal' $payload
        Assert-Dispatch ($result.Success -and $script:fixture.Calls[0].Parameters.XboxCompatible -eq $xbox -and $script:fixture.Calls[0].Parameters.ValorantCompatible -eq $vg -and $script:fixture.Saved[0].XboxCompatible -eq $xbox -and $result.Data.xboxCompatible -eq $xbox) 'Xbox and VALORANT choices are dispatched, persisted and reported independently'
    }
}
foreach ($badRequest in @(
    @{valorant=$false;windowsSearch='Enable';xboxCompatible=$false;confirmRecommendedMaintenance=$false},
    @{valorant=$true;windowsVirtualizationOff=$true;windowsSearch='Enable';xboxCompatible=$false;confirmRecommendedMaintenance=$false},
    @{valorant=$false;windowsVirtualizationOff=$false;windowsSearch='Enable';xboxCompatible=$false;confirmRecommendedMaintenance=$false},
    @{valorant=$false;windowsSearch='Enable';confirmRecommendedMaintenance=$false},
    @{valorant=$false;windowsSearch='Enable';xboxCompatible=$false;confirmRecommendedMaintenance=$true},
    @{valorant=$false;windowsSearch='Enable';xboxCompatible=$false}
)) {
    Reset-DispatchFixture
    $result=Invoke-DispatchPayload 'apply-personal' ([pscustomobject]$badRequest)
    Assert-Dispatch (!$result.Success -and !$script:fixture.Calls.Count) 'Missing or conflicting choices and legacy automatic maintenance must not apply'
}
foreach ($invalidXbox in @($null,0,1,'false','true',@{})) {
    Reset-DispatchFixture
    $result=Invoke-DispatchPayload 'apply-personal' ([pscustomobject]@{ windowsSearch='Disable';valorant=$false;xboxCompatible=$invalidXbox;confirmRecommendedMaintenance=$false })
    Assert-Dispatch (!$result.Success -and !$script:fixture.Calls.Count) 'Invalid Xbox opt-in cannot launch an unprotected preset'
}
foreach ($choice in @('Disable','Enable')) {
    Reset-DispatchFixture
    $result=Invoke-DispatchFixture 'apply-personal' $false $choice
    Assert-Dispatch ($result.Success -and $script:fixture.Calls[0].Parameters.WindowsSearchChoice -eq $choice -and $script:fixture.Saved[0].WindowsSearch -eq $choice) 'Both explicit Search choices reach the reviewed runner and separate preferences'
}
foreach ($choice in @('','Keep','Invalid')) {
    Reset-DispatchFixture
    $result=Invoke-DispatchFixture 'apply-personal' $false $choice
    Assert-Dispatch (-not $result.Success -and $script:fixture.Calls.Count -eq 0 -and $script:fixture.Saved.Count -eq 0) 'Missing or unexpected UI Search choice cannot start an apply'
}
Reset-DispatchFixture
$script:fixture.ExitCode=1
$script:fixture.ProgressLines=@('RUN|0|2|Creating and verifying a Windows restore point before any changes','FAIL|0|1|Stopped before applying settings. Windows could not confirm a new restore point. Configure > Turn on system protection > Apply.','FAIL|0|1|Personal Settings needs attention.')
$result=Invoke-DispatchFixture 'apply-personal' $false 'Enable'
Assert-Dispatch (!$result.Success -and $result.ExitCode -eq 1 -and $result.Data.restorePointFailed -eq $true) 'Route failed restore point to the in-app help'
Assert-Dispatch (!$result.Data.completed -and !$result.Data.maintenanceAllowed -and $script:fixture.Saved.Count -eq 0) 'Restore point failure blocks maintenance and saving preferences'
Assert-Dispatch ($result.Message -match 'Turn on system protection') 'Preserve the System Protection instructions'
foreach ($name in @('query-personal')) {
    Reset-DispatchFixture
    $result = Invoke-DispatchFixture $name
    Assert-Dispatch ($result.Success -and $result.Data.backupAvailable) ($name + ' reports its backup')
    Assert-Dispatch ($result.Data.backupPath -ceq $(if ($name -eq 'query-personal') { $reviewedSnapshot } else { $oldSnapshot })) ($name + ' returns its own backup path')
    Assert-Dispatch ($script:fixture.Calls.Count -eq 0 -and $script:fixture.Saved.Count -eq 0) ($name + ' does not generate, start or save')
    if ($name -eq 'query-personal') { Assert-Dispatch ($result.Data.windowsSearch -eq 'Disable' -and $result.Data.PSObject.Properties.Name -notcontains 'priority') 'Reviewed query exposes its separate Search choice without old priority options' }
    else { Assert-Dispatch ($result.Data.windowsSearch -eq 'Enable' -and $result.Data.priority -eq '38' -and $result.Data.adobe) 'Old query preserves original option values' }
    Reset-DispatchFixture
    $script:fixture.MissingBackup = $true
    $result = Invoke-DispatchFixture $name
    Assert-Dispatch ($result.Success -and -not $result.Data.backupAvailable -and $result.Data.backupPath -eq '') ($name + ' no-backup state is separate and explicit')
}

# Exercise the actual preference helpers solely inside redirected test directories.
$originalProgramData = $env:ProgramData
$originalLocalAppData = $env:LOCALAPPDATA
try {
    $env:ProgramData = Join-Path $testRoot 'program-data'
    $env:LOCALAPPDATA = Join-Path $testRoot 'local-app-data'
    function Get-TaC9PersonalWin32PriorityTarget { '38' }
    function Get-CimInstance { param($ClassName, $Filter, $ErrorAction) [pscustomobject]@{ StartMode='Manual' } }
    foreach ($name in @('Get-TaC9PremiumPersonalPreferences', 'Save-TaC9PremiumPersonalPreferences', 'Get-TaC9PremiumReviewedPersonalPreferences', 'Save-TaC9PremiumReviewedPersonalPreferences')) {
        . ([scriptblock]::Create((Find-DispatchFunction $sourceAst $name).Extent.Text))
    }
    $previousDataRoot = $env:ProgramData
    $env:ProgramData = Join-Path $testRoot ('search-first-read-' + [guid]::NewGuid().ToString('N'))
    function Get-ItemPropertyValue {
        param($LiteralPath, $Name, $ErrorAction)
        if ($LiteralPath -ne 'HKLM:\SYSTEM\CurrentControlSet\Services\WSearch' -or $Name -ne 'Start') { throw 'Unexpected service configuration request.' }
        if ($null -eq $script:fixtureWSearchStart) { throw 'Windows Search is unavailable.' }
        $script:fixtureWSearchStart
    }
    foreach ($startCase in @(@(2,'Enable'),@(3,'Enable'),@(4,'Disable'),@(1,$null),@($null,$null))) {
        $script:fixtureWSearchStart = $startCase[0]
        Assert-Dispatch ((Get-TaC9PremiumReviewedPersonalPreferences).windowsSearch -eq $startCase[1]) 'Search reflects known SCM values and leaves unavailable or unrecognized state unanswered'
    }
    $env:ProgramData = $previousDataRoot
    Save-TaC9PremiumPersonalPreferences -WindowsSearch Enable -Priority 38 -Adobe $true -Valorant $false
    $oldPreferencesPath = Join-Path $env:ProgramData 'TaC9\PersonalSettings\premium-preferences.json'
    $oldPreferencesBefore = [IO.File]::ReadAllText($oldPreferencesPath)
    Save-TaC9PremiumReviewedPersonalPreferences -Valorant $true -WindowsSearch Disable -XboxCompatible $true
    $reviewedPreferencesPath = Join-Path $env:ProgramData 'TaC9\ReviewedPersonalSettings\premium-preferences.json'
    Assert-Dispatch (Test-Path -LiteralPath $reviewedPreferencesPath -PathType Leaf) 'Reviewed preferences use their separate actual path'
    Assert-Dispatch ([IO.File]::ReadAllText($oldPreferencesPath) -ceq $oldPreferencesBefore) 'Saving reviewed preferences leaves old preferences byte-for-byte unchanged'
    $oldPreferences = Get-TaC9PremiumPersonalPreferences
    $newPreferences = Get-TaC9PremiumReviewedPersonalPreferences
    Assert-Dispatch ($newPreferences.xboxCompatible -eq $true) 'Reviewed Xbox choice survives a save and reopen'
    Assert-Dispatch (-not $oldPreferences.valorant -and $newPreferences.valorant) 'Actual getters retain independent VALORANT values'
    Assert-Dispatch ($oldPreferences.windowsSearch -eq 'Enable' -and $oldPreferences.priority -eq '38' -and $oldPreferences.adobe) 'Actual old preference values remain intact'
    Assert-Dispatch ($newPreferences.windowsSearch -eq 'Disable' -and $newPreferences.PSObject.Properties.Name -notcontains 'priority') 'Actual reviewed Search preference remains independent of old choices'

    # Reopening either page must honor a saved false just as it honors true.
    # Only an unanswered value inherits the security edition's compatible default.
    foreach ($kind in @('reviewed','old')) {
        foreach ($securityEdition in @($false,$true)) {
            foreach ($savedChoice in @('Unanswered','False','True','InvalidString','Null')) {
                Reset-DispatchFixture
                $script:fixture.SecurityEdition=$securityEdition
                $caseRoot=Join-Path $testRoot ('preferences-' + $kind + '-' + $securityEdition + '-' + $savedChoice)
                $env:ProgramData=Join-Path $caseRoot 'program-data'
                $env:LOCALAPPDATA=Join-Path $caseRoot 'local-app-data'
                $getName=if ($kind -eq 'reviewed') {'Get-TaC9PremiumReviewedPersonalPreferences'} else {'Get-TaC9PremiumPersonalPreferences'}
                $relative=if ($kind -eq 'reviewed') {'TaC9\ReviewedPersonalSettings\premium-preferences.json'} else {'TaC9\PersonalSettings\premium-preferences.json'}
                $preferencePath=Join-Path $env:ProgramData $relative
                if ($savedChoice -in @('False','True')) {
                    if ($kind -eq 'reviewed') { Save-TaC9PremiumReviewedPersonalPreferences -Valorant ($savedChoice -eq 'True') -WindowsSearch Disable }
                    else { Save-TaC9PremiumPersonalPreferences -Valorant ($savedChoice -eq 'True') -WindowsSearch Disable -Priority 38 -Adobe $true }
                } elseif ($savedChoice -in @('InvalidString','Null')) {
                    [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($preferencePath)) | Out-Null
                    $data=if ($savedChoice -eq 'Null') {'{"valorant":null}'} else {'{"valorant":"false"}'}
                    [IO.File]::WriteAllText($preferencePath,$data)
                }
                $before=if ([IO.File]::Exists($preferencePath)) {[IO.File]::ReadAllText($preferencePath)} else {$null}
                foreach ($read in @(1,2)) {
                    $preference=& $getName
                    Assert-Dispatch ($preference.securityEdition -eq $securityEdition) 'Preference provider reports the marker without turning it into a profile lock'
                    if ($savedChoice -in @('False','True')) {
                        Assert-Dispatch ($preference.valorant -is [bool] -and $preference.valorant -eq ($savedChoice -eq 'True')) ($kind + ' saved false/true survives repeated queries on marked and unmarked editions')
                        Assert-Dispatch ($preference.windowsSearch -eq 'Disable') ($kind + ' saved Search choice stays independent of the VALORANT fix')
                        if ($kind -eq 'old') { Assert-Dispatch ($preference.priority -eq '38' -and $preference.adobe) 'Old priority and Adobe choices survive the preference fix' }
                    } elseif ($securityEdition) { Assert-Dispatch ($preference.valorant -is [bool] -and $preference.valorant) ($kind + ' compatible default is supplied only when no valid answer was saved') }
                    else { Assert-Dispatch ($null -eq $preference.valorant) ($kind + ' unmarked edition remains unanswered without a valid saved choice') }
                }
                if ($null -eq $before) { Assert-Dispatch (-not [IO.File]::Exists($preferencePath)) 'Reading an unanswered preference does not persist a manufactured answer' }
                else { Assert-Dispatch ([IO.File]::ReadAllText($preferencePath) -ceq $before) 'Preference reads preserve the saved file exactly' }
            }
        }
    }
} finally {
    $env:ProgramData = $originalProgramData
    $env:LOCALAPPDATA = $originalLocalAppData
}

[pscustomobject]@{ checks=$script:checks; nativeActionsWereMocked=$true; productionAdapterWasNotDotSourced=$true; actualResolverWasUsed=$true; preferenceWritesWereRedirected=$true; PowerShellVersion=$PSVersionTable.PSVersion.ToString() } |
    ConvertTo-Json | Set-Content -LiteralPath (Join-Path $testRoot 'results.json') -Encoding UTF8
Write-Host ('PASS: {0} inert dispatch and preference checks. Artifacts: {1}' -f $script:checks, $testRoot)
