[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$ProjectRoot,
    [Parameter(Mandatory)][string]$PreparedRoot,
    [Parameter(Mandatory)][string]$PackageRoot,
    [Parameter(Mandatory)][string]$OutputPath
)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 2
$sourceRoot = Join-Path $ProjectRoot 'src'
$files = [ordered]@{}
$topics = [ordered]@{}
$groups = [ordered]@{}
. (Join-Path $PSScriptRoot 'Stage-OptimizationSettingCode.ps1')
. (Join-Path $PSScriptRoot 'Stage-OptimizationCardCode.ps1')
. (Join-Path $PSScriptRoot 'Stage-OptimizationActionCode.ps1')
. (Join-Path $PSScriptRoot 'Stage-PersonalWorkerSource.ps1')
. (Join-Path $PSScriptRoot 'Stage-PersonalLauncherSource.ps1')

function Read-Source([string]$Path) {
    [IO.File]::ReadAllText($Path).Replace(([string][char]13 + [char]10),[string][char]10)
}
function Get-Syntax([string]$Source) {
    $tokens = $null; $errors = $null
    $ast = [Management.Automation.Language.Parser]::ParseInput($Source,[ref]$tokens,[ref]$errors)
    if ($errors.Count) { throw 'A source input is not valid PowerShell.' }
    return $ast
}
function Get-Functions($Ast) {
    $byName = @{}
    foreach ($node in $Ast.EndBlock.Statements) {
        if ($node -is [Management.Automation.Language.FunctionDefinitionAst]) { $byName[$node.Name] = $node }
    }
    return $byName
}
function Get-Assignment($Ast,[string]$Target) {
    $found = @($Ast.EndBlock.Statements | Where-Object {
        $_ -is [Management.Automation.Language.AssignmentStatementAst] -and $_.Left.Extent.Text -eq $Target
    })
    if ($found.Count -ne 1) { throw "Expected one staged assignment to $Target" }
    return $found[0]
}
function Assert-PublicSource([string]$Id,[string]$Text) {
    if ($Text -match '(?im)^\s*\$secret\s*=|PRIVATE KEY-----|<RSAKeyValue>\s*<Modulus>.*?<P>|discord(?:app)?\.com/api/webhooks/\d+/|TAC9(?:-[A-Z0-9]{4}){4}\b|Test-TaC9WindowsTweakLicensedSession|TaC9-ChildGetSavedLicenseKey|[A-Z]:\\Users\\(?!Public\\)|https?://[^\s/]+:[^\s/]+@') {
        throw "Private source marker in $Id"
    }
}
function Add-File([string]$Id,[string]$Text) {
    if ($files.Contains($Id) -or [string]::IsNullOrWhiteSpace($Text)) { throw "Invalid source entry: $Id" }
    Assert-PublicSource $Id $Text
    $files[$Id] = @{text=$Text}
}
function Add-GroupItem([string]$Group,[string]$Key,[string]$Label) {
    if (!$groups.Contains($Group)) { $groups[$Group] = [Collections.Generic.List[object]]::new() }
    $groups[$Group].Add([ordered]@{key=$Key;label=$Label})
}
function Add-Functions([string]$Id,[string]$Engine,$Map,[string[]]$Names) {
    $blocks = foreach ($name in $Names) {
        if (!$Map.ContainsKey($name)) { throw "Missing $Engine function $name" }
        $Map[$name].Extent.Text
    }
    Add-File $Id ($blocks -join ([string][char]10 + [char]10))
}

$windowsName = 'TaC9 V3 Windows.ps1'
$windows = Read-Source (Join-Path $PreparedRoot $windowsName)
$windowsAst = Get-Syntax $windows
$windowsFunctions = Get-Functions $windowsAst
$debloatName = 'TaC9 V3 Debloat.ps1'
$debloat = Read-Source (Join-Path $PreparedRoot $debloatName)
$debloatFunctions = Get-Functions (Get-Syntax $debloat)

# Load only pure catalog/formatting functions. Use representative builds and editions,
# avoiding any read of the packaging PC's registry, preferences, or saved originals.
foreach ($name in 'New-TaC9PreferenceTarget','New-TaC9Preference','Get-TaC9PreferenceDefinitions','Get-TaC9PreferenceDesired','Format-TaC9RpsTweakWrite',
    'Get-TaC9ReviewedPersonalSettingsPlan','Get-TaC9RpsDisplayDefaultDefinitions','Get-TaC9RpsReviewedRegistryDefinitions','Get-TaC9RpsTweakDefinitions') {
    . ([scriptblock]::Create($windowsFunctions[$name].Extent.Text))
}
function Get-TaC9PreferenceIconPath { '%CommonProgramFiles%\TaC9\WindowsPreferences\transparent.ico' }

# Check modules used for focused excerpts against the staged worker. Most excerpts
# use its function AST directly. Retain module text only when an excerpt reads it.
$textInputs=@('PremiumPersonalSettingsV2','PremiumPersonalIpv6','PremiumCleanupWorkspace','PremiumNicGaming')
foreach ($name in $textInputs + @('PremiumWindowsPreferences','PremiumValorantChecker','PremiumStartupApps',
        'PremiumScheduledTasks','PremiumNicConnection','PremiumNicSession','PremiumHeadlessCommon')) {
    $text = Read-Source (Join-Path $sourceRoot ($name+'.ps1'))
    if (!$windows.Contains($text.TrimEnd())) { throw "The staged $windowsName does not contain $name verbatim" }
    if ($textInputs -contains $name) { Add-File $name $text }
}

# The script catalog and the service definitions are stored in the compiled worker, not in the UI.
$cardTable = Get-Assignment $windowsAst '$script:Items'
$advancedTable = Get-Assignment $windowsAst '$script:TaC9AdvancedRegistryTweaks'
$serviceTable = Get-Assignment $windowsAst '$script:TaC9ServiceProfileB64'
$serviceJson = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($serviceTable.Right.Expression.Value))
$archiveNode = $windowsFunctions['Expand-TaC9EmbeddedWindowsScripts'].Body.Find({
    param($n) $n -is [Management.Automation.Language.AssignmentStatementAst] -and $n.Left.Extent.Text -eq '$b64'
}, $true)
$archiveBytes = [Convert]::FromBase64String($archiveNode.Right.Expression.Value)
Add-Type -AssemblyName System.IO.Compression
$memory = [IO.MemoryStream]::new($archiveBytes,$false)
$zip = [IO.Compression.ZipArchive]::new($memory,[IO.Compression.ZipArchiveMode]::Read)
function Add-CardScript([string]$Name) {
    if ($Name -notmatch '^(?:[0-9]{2}_[A-Za-z0-9_]+|_Common)\.ps1$') { throw 'Invalid card script name' }
    $entry = $zip.GetEntry($Name)
    if ($null -eq $entry) { throw "Missing staged card script $Name" }
    $reader = [IO.StreamReader]::new($entry.Open(),[Text.Encoding]::UTF8,$true)
    try { $text = $reader.ReadToEnd() } finally { $reader.Dispose() }
    if ($Name -eq '_Common.ps1') {
        # The shared script has a license guard before its optimization functions.
        $marker = '# V81_CHILD_SCRIPT_LICENSE_GUARD_END'
        $end = $text.IndexOf($marker,[StringComparison]::Ordinal)
        if ($end -lt 0 -or $end -ne $text.LastIndexOf($marker,[StringComparison]::Ordinal)) { throw "Review the guard boundary in $Name" }
        $text = $text.Substring($end+$marker.Length).TrimStart([char]13,[char]10)
    }
    Add-File $Name $text
}
function Get-Rows($Assignment,[string]$RequiredKey) {
    foreach ($hash in $Assignment.Right.FindAll({param($n) $n -is [Management.Automation.Language.HashtableAst]},$true)) {
        $fields = @{}
        foreach ($pair in $hash.KeyValuePairs) {
            $expression = $pair.Item2.PipelineElements[0].Expression
            if ($expression -is [Management.Automation.Language.ConstantExpressionAst]) {
                $fields[$pair.Item1.Value] = $expression.Value
            } elseif ($expression -is [Management.Automation.Language.VariableExpressionAst] -and $expression.VariablePath.UserPath -in 'true','false') {
                $fields[$pair.Item1.Value] = ($expression.VariablePath.UserPath -eq 'true')
            }
        }
        if ($fields.ContainsKey($RequiredKey)) { $fields }
    }
}
try {
    Add-CardScript '_Common.ps1'
    $cards = @(Get-Rows $cardTable 'Order' | Where-Object { $_.Order -ne 6 })
    foreach ($card in $cards) {
        # Card 17 executes the card 18 and 19 scripts in sequence.
        if ($card.Order -ne 17) { Add-CardScript $card.Script }
        $key = 'card:' + $card.Order
        Add-GroupItem 'cards' $key $card.Name
        if ($card.Category -match 'Windows Image Repair|Network Repair') { Add-GroupItem 'repair-tools' $key $card.Name }
        if (!$card['SoloOnly'] -and ($card.Order -ge 22 -or $card.Category -match 'Caution|Privacy|Debloat|Browser|File Explorer|System')) { Add-GroupItem 'caution' $key $card.Name }
    }
} finally { $zip.Dispose(); $memory.Dispose() }

# Reuse the real catalog filter. Evaluate only its static service-name list and its three pure filters.
$serviceFilter = $windowsAst.Find({param($n) $n -is [Management.Automation.Language.AssignmentStatementAst] -and $n.Left.Extent.Text -ceq '$script:TaC9ServiceProfile' -and $n.Right.Extent.Text.Contains('$decodedTaC9Services')},$true)
$protectedNames = $windowsAst.Find({param($n) $n -is [Management.Automation.Language.AssignmentStatementAst] -and $n.Left.Extent.Text -ceq '$script:TaC9UpdateProtectedServices'},$true)
$services = & {
    foreach ($name in 'Test-TaC9BlockedAsusService','Get-TaC9BaseServiceName','Test-TaC9ProtectedDualPcStreamingService') { . ([scriptblock]::Create($windowsFunctions[$name].Extent.Text)) }
    $script:TaC9UpdateProtectedServices = @($protectedNames.Right.FindAll({param($n) $n -is [Management.Automation.Language.StringConstantExpressionAst]},$true) | ForEach-Object Value)
    $decodedTaC9Services = $serviceJson | ConvertFrom-Json
    & ([scriptblock]::Create($serviceFilter.Right.Extent.Text))
}
# The stored runner is a PowerShell here-string. Work from its decoded commands.
$serviceTemplate = $windowsFunctions['New-TaC9ServicesRunner'].Body.Find({
    param($n) $n -is [Management.Automation.Language.AssignmentStatementAst] -and $n.Left.Extent.Text -eq '$cmd'
},$true)
$serviceRunnerSource = $serviceTemplate.Right.Expression.Value
foreach ($svc in @($services | Sort-Object DisplayName,Name)) {
    $key = 'service:' + $svc.Name
    $topics[$key] = @(Get-ServiceSourceSections $svc $serviceRunnerSource)
    Add-GroupItem 'services' $key $svc.DisplayName
}
# Read the generated runner as syntax. The disclosure follows the installed worker
# without executing it or starting a registry scan on the PC that packages the Suite.
$runnerTemplate = $windowsFunctions['New-TaC9AdvancedRegistryRunner'].Body.Find({
    param($n) $n -is [Management.Automation.Language.AssignmentStatementAst] -and $n.Left.Extent.Text -eq '$cmd'
},$true)
$runnerSyntax = Get-Syntax $runnerTemplate.Right.Expression.Value
$choiceSwitch = $runnerSyntax.Find({
    param($n) $n -is [Management.Automation.Language.SwitchStatementAst] -and $n.Condition.Extent.Text -eq '$TweakId'
},$true)
$advancedRegistryValues = [ordered]@{}
foreach ($control in Get-Rows $advancedTable 'Id') {
    $key = 'registry:' + $control.Id
    Add-GroupItem 'registry' $key $control.Name
    $branch = @($choiceSwitch.Clauses | Where-Object { $_.Item1.Value -eq $control.Id })
    if ($branch.Count -ne 1) { throw "Missing advanced source branch for $($control.Id)" }
    $body = $branch[0].Item2
    $controlMap = $advancedTable.Right.Find({param($n)
        $n -is [Management.Automation.Language.HashtableAst] -and @($n.KeyValuePairs | Where-Object {
            $_.Item1.Value -eq 'Id' -and $_.Item2.Extent.Text.Trim("'") -ceq $control.Id
        }).Count -eq 1
    },$true)
    $options = @($controlMap.KeyValuePairs | Where-Object { $_.Item1.Value -eq 'Options' })[0].Item2
    $choices = @(Get-Rows ([pscustomobject]@{Right=$options}) 'Label')
    if (!$choices.Count) { throw "No options found for $($control.Id)" }
    $topics[$key] = @(Get-AdvancedSourceSections $control $choices $body)
    $writes = @($body.FindAll({param($n) $n -is [Management.Automation.Language.CommandAst] -and $n.GetCommandName() -eq 'Set-TaC9Dword'},$true))
    if (!$writes.Count) { continue } # Boot configuration controls have no registry values.
    if ($writes.Count -eq 1 -and $writes[0].CommandElements[1].Extent.Text -eq '$path') {
        $address = @{}
        foreach ($statement in $body.Statements) {
            if ($statement -is [Management.Automation.Language.AssignmentStatementAst] -and $statement.Left.Extent.Text -in '$path','$name') {
                $address[$statement.Left.Extent.Text] = $statement.Right.Expression.Value
            }
        }
        if (!$address['$path'] -or !$address['$name']) { throw "Missing registry address for $($control.Id)" }
        $advancedRegistryValues[$control.Id] = @{valuePath=($address['$path'] + '\' + $address['$name'])}
        continue
    }
    # For multi-value controls show the direct writes grouped by choice. The full
    # worker also shows the conditional control-set writes and policy cleanup.
    $branches = $body.Find({param($n) $n -is [Management.Automation.Language.IfStatementAst] -and $n.Clauses[0].Item1.Extent.Text -match '^\$ChoiceValue -eq '},$true)
    if (!$branches) { throw "Review multi-value disclosure for $($control.Id)" }
    $byChoice = [ordered]@{}
    foreach ($clause in $branches.Clauses) {
        $choice = $clause.Item1.PipelineElements[0].Expression.Right.Value
        $rows = @(foreach ($write in $clause.Item2.FindAll({param($n) $n -is [Management.Automation.Language.CommandAst] -and $n.GetCommandName() -eq 'Set-TaC9Dword'},$true)) {
            $arguments = $write.CommandElements
            if ($arguments[1] -is [Management.Automation.Language.StringConstantExpressionAst]) {
                '{0}\{1} (DWORD) = {2}' -f $arguments[1].Value,$arguments[2].Value,$arguments[3].Value
            }
        })
        if (!$choice -or !$rows.Count) { throw "Review DWORD targets for $($control.Id)" }
        $byChoice[$choice] = $rows -join [char]10
    }
    $advancedRegistryValues[$control.Id] = @{directWrites=$byChoice}
}

foreach ($pref in Get-TaC9PreferenceDefinitions -Platform @{Build=[int]::MaxValue; Revision=0}) {
    $key = 'preference:' + $pref.id
    $topics[$key] = @(Get-PreferenceCodeSections $pref)
    Add-GroupItem 'windows-preferences' $key $pref.name
}
$standardTweaks=@{}
foreach ($tweak in Get-TaC9RpsTweakDefinitions @{Edition='Core'}) { $standardTweaks[$tweak.id]=$tweak }
foreach ($tweak in Get-TaC9RpsTweakDefinitions @{Edition='Enterprise'}) {
    $key='tweak:'+$tweak.id
    $apply=($tweak.targets | ForEach-Object { Format-TaC9RpsTweakWrite $_ $_.after }) -join [Environment]::NewLine
    $other=($standardTweaks[$tweak.id].targets | ForEach-Object { Format-TaC9RpsTweakWrite $_ $_.after }) -join [Environment]::NewLine
    $reset=($tweak.targets | ForEach-Object { Format-TaC9RpsTweakWrite $_ $_.reset }) -join [Environment]::NewLine
    $topics[$key]=@(if ($apply -ceq $other) { @{label='Apply';text=$apply} } else {
        @{label='Apply (Enterprise or Education)';text=$apply}
        @{label='Apply (other editions)';text=$other}
    }
    @{label='Reset to default';text=$reset})
    Add-GroupItem 'personal-tweaks' $key $tweak.label
}
$aiSource=Read-Source (Join-Path $sourceRoot 'PremiumDebloatAiSettings.ps1')
if (!$debloat.Contains($aiSource.TrimEnd())) { throw 'The staged Debloat engine does not contain PremiumDebloatAiSettings verbatim.' }
Add-Functions 'recommendedDebloat' $debloatName $debloatFunctions @('Invoke-TaC9PremiumPersonalDebloat','Remove-TaC9AppxPackage')
Add-Functions 'interactiveDebloat' $debloatName $debloatFunctions @('Invoke-TaC9UninstallCommand')
Add-Functions 'debloatAi' $debloatName $debloatFunctions @('Get-TaC9PremiumAiSettings','Invoke-TaC9PremiumDebloatAiSettings')
foreach ($part in @((Get-TaC9OptimizationCardCode -Files $files -CardRows $cards),(Get-TaC9OptimizationActionCode -Files $files -WindowsFunctions $windowsFunctions))) {
    foreach ($entry in $part.GetEnumerator()) {
        if ($topics.Contains($entry.Key)) { throw "Duplicate action source for $($entry.Key)." }
        $topics[$entry.Key] = $entry.Value
    }
}
$personal=@(Get-TaC9PersonalLauncherSections -ProjectRoot $ProjectRoot -PackageRoot $PackageRoot -PreparedRoot $PreparedRoot)
$personal+=@(Get-TaC9PersonalWorkerSections $ProjectRoot $PreparedRoot $PackageRoot)
$personalIds=@{}
$digest=[Security.Cryptography.SHA256]::Create()
try {
    foreach ($entry in $personal) {
        if ($personalIds.ContainsKey($entry.id)) { throw "Duplicate Personal Settings source ID $($entry.id)" }
        $personalIds[$entry.id]=$true
        $hash=[BitConverter]::ToString($digest.ComputeHash([Text.Encoding]::UTF8.GetBytes($entry.text))).Replace('-','')
        if ($entry -is [Collections.IDictionary]) { $entry['sha256']=$hash }
        else { $entry | Add-Member -NotePropertyName sha256 -NotePropertyValue $hash }
    }
} finally { $digest.Dispose() }
$topics['personal']=$personal
foreach ($group in $groups.Values) {
    foreach ($item in $group) {
        if (!$topics.Contains($item.key)) { throw "Missing action source for $($item.key)." }
    }
}
foreach ($topic in $topics.GetEnumerator()) {
    if (!@($topic.Value).Count) { throw "Empty action source for $($topic.Key)." }
    foreach ($entry in $topic.Value) {
        if ([string]::IsNullOrWhiteSpace($entry.label) -or [string]::IsNullOrWhiteSpace($entry.text)) { throw "Incomplete action source for $($topic.Key)." }
        Assert-PublicSource $topic.Key $entry.text
    }
}
$output = [ordered]@{version=2;topics=$topics;groups=$groups;advancedRegistryValues=$advancedRegistryValues} | ConvertTo-Json -Depth 9 -Compress
$parent = Split-Path -Parent $OutputPath
[void][IO.Directory]::CreateDirectory($parent)
[IO.File]::WriteAllText($OutputPath, $output, [Text.UTF8Encoding]::new($false))
Write-Host ("Staged offline Optimization source for {0} topics." -f $topics.Count)
