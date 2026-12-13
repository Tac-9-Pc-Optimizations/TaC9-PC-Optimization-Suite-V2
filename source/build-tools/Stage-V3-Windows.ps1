param([string]$RetainedSource,[string]$SourceRoot,[string]$OutputPath,[switch]$FreeSuiteEdition)
$ErrorActionPreference = 'Stop'
$text = [IO.File]::ReadAllText($RetainedSource)
. (Join-Path $PSScriptRoot 'Stage-WindowsRepair.ps1')
$freeCardHashes = if ($FreeSuiteEdition) { @{} }
$text = ConvertTo-TaC9CurrentWindowsRepair -Source $text -SourceRoot $SourceRoot -FreeCardHashes $freeCardHashes
$tokens = $null; $errors = $null
$retainedAst = [Management.Automation.Language.Parser]::ParseInput($text,[ref]$tokens,[ref]$errors)
if ($errors.Count) { throw 'Retained Windows source did not parse.' }
$start = $text.IndexOf('# Shared protocol used by retained TaC9 engines when they are called by the')
$end = $text.LastIndexOf('[void]$form.ShowDialog()')
if ($start -lt 0 -or $end -le $start) { throw 'Windows protocol insertion boundaries changed.' }
$formMarker = '$form = New-Object TaC9FlickerFreeForm'
$formStart = $text.IndexOf($formMarker)
if ($formStart -lt 0 -or $formStart -ge $start -or $formStart -ne $text.LastIndexOf($formMarker)) { throw 'Windows early adapter boundary changed.' }
$guardMarker = '# TAC9_STABLE_COMPILED_LICENSE_GUARD_END'
$guardEnd = $text.IndexOf($guardMarker)
if ($guardEnd -lt 0 -or $guardEnd -ge $formStart -or $guardEnd -ne $text.LastIndexOf($guardMarker)) { throw 'Windows license guard boundary changed.' }
$guardEnd += $guardMarker.Length
$uiStart = $text.IndexOf('# TaC9 V9: flicker-free WinForms helper')
$uiEnd = $text.IndexOf('function Enable-TaC9DoubleBuffer {')
if ($uiStart -lt $guardEnd -or $uiEnd -le $uiStart -or $uiEnd -ge $formStart) { throw 'Windows legacy drawing helper boundaries changed.' }
$uiStatements = @($retainedAst.EndBlock.Statements | Where-Object { $_.Extent.StartOffset -ge $uiStart -and $_.Extent.EndOffset -le $uiEnd })
if ($uiStatements.Count -ne 5 -or @($uiStatements | Where-Object { $_ -isnot [Management.Automation.Language.TryStatementAst] }).Count) { throw 'Review the five Windows legacy drawing initializers before staging.' }
foreach ($initializer in $uiStatements) {
    $commands = @($initializer.FindAll({param($node) $node -is [Management.Automation.Language.CommandAst]},$true))
    if ($commands.Count -ne 1 -or $commands[0].GetCommandName() -ne 'Add-Type') { throw 'A legacy drawing initializer now contains non-drawing work.' }
}
$prepCalls = @($retainedAst.EndBlock.Statements | Where-Object { $_.Extent.Text.Trim() -eq 'Invoke-TaC9SilentRestoreProtectionPrep' })
if ($prepCalls.Count -ne 1) { throw 'Windows restore protection startup boundary changed.' }
$markerCalls = @($retainedAst.EndBlock.Statements | Where-Object { $_.Extent.Text.Trim() -eq 'Write-TaC9WindowsAppActiveMarker' })
if ($markerCalls.Count -ne 1 -or $markerCalls[0].Extent.StartOffset -le $guardEnd) { throw 'Windows active marker startup boundary changed.' }
$common = [IO.File]::ReadAllText((Join-Path $SourceRoot 'PremiumHeadlessCommon.ps1'))
$adapter = [IO.File]::ReadAllText((Join-Path $SourceRoot 'PremiumWindowsAction.ps1'))
$compatibility = [IO.File]::ReadAllText((Join-Path $SourceRoot 'PremiumValorantCompatibility.ps1'))
if ($FreeSuiteEdition) {
    foreach ($name in @('_Common.ps1','99_Final_Mouse_USB_HID_Safety_Restore.ps1')) {
        $pattern=[regex]::Escape("'"+$name+"'=")+"'[0-9A-F]{64}'"
        if ([regex]::Matches($compatibility,$pattern).Count -ne 1) { throw "VALORANT card fingerprint missing for $name" }
        $compatibility=[regex]::Replace($compatibility,$pattern,("'"+$name+"'='"+$freeCardHashes[$name]+"'"))
    }
}
$reviewedPersonal = [IO.File]::ReadAllText((Join-Path $SourceRoot 'PremiumPersonalSettingsV2.ps1'))
$reviewedPersonal += [Environment]::NewLine + [IO.File]::ReadAllText((Join-Path $SourceRoot 'PremiumPersonalValorant.ps1'))
$reviewedPersonal += [Environment]::NewLine + [IO.File]::ReadAllText((Join-Path $SourceRoot 'PremiumPersonalServiceReference.ps1'))
$reviewedPersonal += [Environment]::NewLine + [IO.File]::ReadAllText((Join-Path $SourceRoot 'PremiumPersonalServiceStartup.ps1'))
$reviewedPersonal += [Environment]::NewLine + [IO.File]::ReadAllText((Join-Path $SourceRoot 'PremiumPersonalGroups.ps1'))
$reviewedPersonal += [Environment]::NewLine + [IO.File]::ReadAllText((Join-Path $SourceRoot 'PremiumPersonalIpv6.ps1'))
$startupManager = [IO.File]::ReadAllText((Join-Path $SourceRoot 'PremiumStartupApps.ps1')) + "`r`n" + [IO.File]::ReadAllText((Join-Path $SourceRoot 'PremiumScheduledTasks.ps1'))
$cacheCleanup = [IO.File]::ReadAllText((Join-Path $SourceRoot 'PremiumCacheCleanup.ps1'))
$windowsPreferences = [IO.File]::ReadAllText((Join-Path $SourceRoot 'PremiumWindowsPreferences.ps1'))
$windowsPreferences += [Environment]::NewLine + [IO.File]::ReadAllText((Join-Path $SourceRoot 'PremiumPreferenceShellRefresh.ps1'))
$networkGaming = [IO.File]::ReadAllText((Join-Path $SourceRoot 'PremiumNicGaming.ps1')) + [Environment]::NewLine + [IO.File]::ReadAllText((Join-Path $SourceRoot 'PremiumNicConnection.ps1'))
$networkGaming += [Environment]::NewLine + [IO.File]::ReadAllText((Join-Path $SourceRoot 'PremiumMw4Launcher.ps1'))
$networkGaming += [Environment]::NewLine + [IO.File]::ReadAllText((Join-Path $SourceRoot 'PremiumNicSession.ps1'))
$networkGaming += [Environment]::NewLine + [IO.File]::ReadAllText((Join-Path $SourceRoot 'PremiumMw4FrameTiming.ps1'))
$windowsPreferences += [Environment]::NewLine + [IO.File]::ReadAllText((Join-Path $SourceRoot 'PremiumPersonalPreferences.ps1'))
$cleanupWorkspace = [IO.File]::ReadAllText((Join-Path $SourceRoot 'PremiumCleanupWorkspace.ps1'))
$valorantChecker = [IO.File]::ReadAllText((Join-Path $SourceRoot 'PremiumValorantChecker.ps1'))
$virtualizationControl = [IO.File]::ReadAllText((Join-Path $SourceRoot 'PremiumVirtualizationControl.ps1'))
. (Join-Path $PSScriptRoot 'Stage-ValorantPersonal.ps1')
Assert-TaC9ValorantEmbeddedScripts -RetainedAst $retainedAst -PolicyText $compatibility
$personalGenerator = @($retainedAst.EndBlock.Statements | Where-Object { $_ -is [Management.Automation.Language.FunctionDefinitionAst] -and $_.Name -eq 'New-TaC9PersonalSettingsRunner' })
if ($personalGenerator.Count -ne 1) { throw 'Personal Settings generator boundary changed.' }
$compatibleGenerator = "function New-TaC9PersonalSettingsRunner { throw 'The older profile is archived and is not available in this release.' }"
$personalRestoreGenerator = @($retainedAst.EndBlock.Statements | Where-Object { $_ -is [Management.Automation.Language.FunctionDefinitionAst] -and $_.Name -eq 'New-TaC9PersonalSettingsRestoreRunner' })
if ($personalRestoreGenerator.Count -ne 1) { throw 'Archived Personal Settings restore generator boundary changed.' }
. (Join-Path $PSScriptRoot 'Stage-AdvancedRegistry.ps1')
$advancedGenerator = @($retainedAst.EndBlock.Statements | Where-Object { $_ -is [Management.Automation.Language.FunctionDefinitionAst] -and $_.Name -eq 'New-TaC9AdvancedRegistryRunner' })
if ($advancedGenerator.Count -ne 1) { throw 'Advanced Registry generator boundary changed.' }
$verifiedAdvancedGenerator = ConvertTo-TaC9VerifiedAdvancedGenerator $advancedGenerator[0].Extent.Text
# Verify that moving dispatch forward cannot omit a helper called by the
# premium adapter or any retained function reachable from its command graph.
$lateFunctions = @($retainedAst.EndBlock.Statements | Where-Object { $_ -is [Management.Automation.Language.FunctionDefinitionAst] -and $_.Extent.StartOffset -ge $formStart -and $_.Extent.StartOffset -lt $start })
$functionMap = @{}
foreach ($definition in @($retainedAst.EndBlock.Statements | Where-Object { $_ -is [Management.Automation.Language.FunctionDefinitionAst] })) { $functionMap[$definition.Name] = $definition }
$protocolSource = @($common,$compatibility,$reviewedPersonal,$startupManager,$windowsPreferences,$networkGaming,$cacheCleanup,$cleanupWorkspace,$valorantChecker,$virtualizationControl,$adapter) -join "`r`n"
$protocolAst = [Management.Automation.Language.Parser]::ParseInput($protocolSource,[ref]$tokens,[ref]$errors)
if ($errors.Count) { throw 'Current Windows protocol did not parse.' }
foreach ($definition in @($protocolAst.EndBlock.Statements | Where-Object { $_ -is [Management.Automation.Language.FunctionDefinitionAst] })) { $functionMap[$definition.Name] = $definition }
$pending = New-Object 'Collections.Generic.Queue[string]'
foreach ($command in @($protocolAst.FindAll({param($node) $node -is [Management.Automation.Language.CommandAst]},$true))) { $name=$command.GetCommandName();if($name){$pending.Enqueue($name)} }
$visited=@{}
while ($pending.Count) {
    $name=$pending.Dequeue()
    if ($visited.ContainsKey($name)) { continue }
    $visited[$name]=$true
    if (@($lateFunctions | Where-Object Name -eq $name).Count) { throw ('Premium Windows requires a helper after the early dispatch boundary: '+$name) }
    if ($functionMap.ContainsKey($name)) { foreach ($command in @($functionMap[$name].FindAll({param($node) $node -is [Management.Automation.Language.CommandAst]},$true))) { $dependency=$command.GetCommandName();if($dependency){$pending.Enqueue($dependency)} } }
}
$bootstrap = @'

# TAC9_PREMIUM_WINDOWS_FAST_START_BEGIN
$script:TaC9PremiumCommandLine = @($args)
$script:TaC9PremiumStartupAction = Get-TaC9GuardArgument -Values $script:TaC9PremiumCommandLine -Name 'premium-action'
$script:TaC9PremiumCommandMode = -not [string]::IsNullOrWhiteSpace($script:TaC9PremiumStartupAction)
# TAC9_PREMIUM_WINDOWS_FAST_START_END

'@
$prepGate = @'
# Queries and individual settings use their immutable per-setting baseline.
# Preserve restore protection setup for workflows that create restore points.
$taC9PrepareRestoreProtection = -not $script:TaC9PremiumCommandMode
if ($script:TaC9PremiumStartupAction -eq 'apply-services') { $taC9PrepareRestoreProtection = $true }
if ($script:TaC9PremiumStartupAction -eq 'apply-cards') {
    $taC9PrepareRestoreProtection = -not (Test-Path -LiteralPath (Join-Path $LogsDir 'TaC9_First_Tweak_Restore_Point_Created.flag'))
}
if ($taC9PrepareRestoreProtection) { Invoke-TaC9SilentRestoreProtectionPrep }
'@
$markerGate = @'
# These allowlisted routes already passed the scoped launcher ticket check.
# They do not launch legacy components that consume the licensed active marker.
if (!$taC9GuardIdentity.StartsWith('windows_free_query-',[StringComparison]::Ordinal) -and $taC9GuardIdentity -cne 'windows_free_set-preference') {
    Write-TaC9WindowsAppActiveMarker
}
'@
$changes=@(
    [pscustomobject]@{Start=$start;Length=($end-$start);Text=''},
    [pscustomobject]@{Start=$formStart;Length=0;Text=("# TAC9_PREMIUM_WINDOWS_EARLY_DISPATCH`r`n"+$protocolSource+"`r`n")},
    [pscustomobject]@{Start=$personalGenerator[0].Extent.StartOffset;Length=($personalGenerator[0].Extent.EndOffset-$personalGenerator[0].Extent.StartOffset);Text=$compatibleGenerator},
    [pscustomobject]@{Start=$personalRestoreGenerator[0].Extent.StartOffset;Length=($personalRestoreGenerator[0].Extent.EndOffset-$personalRestoreGenerator[0].Extent.StartOffset);Text="function New-TaC9PersonalSettingsRestoreRunner { throw 'The older profile is archived and is not available in this release.' }"},
    [pscustomobject]@{Start=$advancedGenerator[0].Extent.StartOffset;Length=($advancedGenerator[0].Extent.EndOffset-$advancedGenerator[0].Extent.StartOffset);Text=$verifiedAdvancedGenerator},
    [pscustomobject]@{Start=$uiStart;Length=($uiEnd-$uiStart);Text=("if (-not `$script:TaC9PremiumCommandMode) {`r`n"+$text.Substring($uiStart,$uiEnd-$uiStart)+"}`r`n`r`n")},
    [pscustomobject]@{Start=$prepCalls[0].Extent.StartOffset;Length=($prepCalls[0].Extent.EndOffset-$prepCalls[0].Extent.StartOffset);Text=$prepGate},
    [pscustomobject]@{Start=$markerCalls[0].Extent.StartOffset;Length=($markerCalls[0].Extent.EndOffset-$markerCalls[0].Extent.StartOffset);Text=$markerGate},
    [pscustomobject]@{Start=$guardEnd;Length=0;Text=$bootstrap}
)
foreach($change in @($changes | Sort-Object Start -Descending)) { $text=$text.Remove($change.Start,$change.Length).Insert($change.Start,$change.Text) }
$freeWindowsPolicy = [IO.File]::ReadAllText((Join-Path $SourceRoot 'PremiumWindowsFreeActions.ps1'))
$guardCheck = "if (-not (Test-TaC9StableLauncherAuthorization -AppId 'windows' -TicketPath `$taC9GuardTicket)) {"
if (-not $text.Contains($guardCheck)) { throw 'Expected exactly the retained Windows engine authorization check.' }
$guardSelection = @'
$taC9GuardIdentity = Get-TaC9WindowsFreeActionIdentity (Get-TaC9GuardArgument -Values @($args) -Name 'premium-action')
if (-not $taC9GuardIdentity) { $taC9GuardIdentity = 'windows' }
if (-not (Test-TaC9StableLauncherAuthorization -AppId $taC9GuardIdentity -TicketPath $taC9GuardTicket)) {
'@
$text = $text.Replace($guardCheck,($freeWindowsPolicy + [Environment]::NewLine + $guardSelection))
if ($FreeSuiteEdition) {
    $guardReturn='return (Test-TaC9GuardFixedTimeText $expected ([string]$record.token))'
    if ($text.IndexOf($guardReturn) -lt 0 -or $text.IndexOf($guardReturn) -ne $text.LastIndexOf($guardReturn)) { throw 'Windows ticket verification boundary changed.' }
    $contextSource=[IO.File]::ReadAllText((Join-Path $SourceRoot 'PremiumWindowsCardSession.ps1'))
    $text=$text.Replace('function Test-TaC9StableLauncherAuthorization {',$contextSource+[Environment]::NewLine+'function Test-TaC9StableLauncherAuthorization {')
    $text=$text.Replace($guardReturn, 'if (-not (Test-TaC9GuardFixedTimeText $expected ([string]$record.token))) { return $false }; if ($AppId -ceq ''windows'') { Set-TaC9CardParentContext $record $runtimeKey }; return $true')
    $text=$text.Replace($markerGate,'# Nested free-edition cards verify the live Windows engine.')
}
[Management.Automation.Language.Parser]::ParseInput($text,[ref]$tokens,[ref]$errors) | Out-Null
if ($errors.Count) { throw ($errors.Message -join '; ') }
[IO.File]::WriteAllText($OutputPath,$text,[Text.UTF8Encoding]::new($false))
Write-Host 'Staged Windows engine with early premium dispatch, current actions, and preserved license checks.'
