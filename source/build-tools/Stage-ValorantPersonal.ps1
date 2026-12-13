function Assert-TaC9ValorantEmbeddedScripts {
    param($RetainedAst,[string]$PolicySource,[string]$PolicyText)
    if ($PolicyText) { . ([scriptblock]::Create($PolicyText)) } else { . $PolicySource }
    Add-Type -AssemblyName System.IO.Compression
    $expand = $RetainedAst.FindAll({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq 'Expand-TaC9EmbeddedWindowsScripts'},$true)
    if ($expand.Count -ne 1) { throw 'Embedded script boundary changed.' }
    $assignment = $expand[0].FindAll({param($n) $n -is [Management.Automation.Language.AssignmentStatementAst] -and $n.Left.Extent.Text -eq '$b64'},$true)
    if ($assignment.Count -ne 1) { throw 'Embedded script archive boundary changed.' }
    $literals = $assignment[0].FindAll({param($n) $n -is [Management.Automation.Language.StringConstantExpressionAst] -and $n.StringConstantType -eq 'SingleQuotedHereString'},$true)
    if ($literals.Count -ne 1) { throw 'Embedded script archive is not a constant.' }
    $memory = [IO.MemoryStream]::new([Convert]::FromBase64String($literals[0].Value))
    $zip = [IO.Compression.ZipArchive]::new($memory)
    try {
        foreach ($entry in (Get-TaC9ValorantScriptHashes).GetEnumerator()) {
            $file = $zip.GetEntry($entry.Key)
            if (-not $file) { throw ('Missing reviewed embedded script: ' + $entry.Key) }
            $stream = $file.Open(); $sha = [Security.Cryptography.SHA256]::Create()
            try { $hash = [BitConverter]::ToString($sha.ComputeHash($stream)).Replace('-','') }
            finally { $stream.Dispose(); $sha.Dispose() }
            if ($hash -ne $entry.Value) { throw ('Re-audit the VALORANT profile before shipping changed script: ' + $entry.Key) }
        }
    } finally { $zip.Dispose(); $memory.Dispose() }
}

function ConvertTo-TaC9ValorantPersonalGenerator {
    param([string]$Source)
    function Replace-Once([string]$Old,[string]$New) {
        if (($script:valorantGenerator.Split(@($Old),[StringSplitOptions]::None)).Count -ne 2) { throw "Personal Settings integration boundary changed: $Old" }
        $script:valorantGenerator = $script:valorantGenerator.Replace($Old,$New)
    }
    $script:valorantGenerator = $Source
    # Personal Settings must read actual registry values before saving an
    # applied label. A successful write alone is not a verified result.
    Replace-Once 'function Set-Dword { param([string]`$Path,[string]`$Name,[UInt32]`$Value) Ensure-Key `$Path; New-ItemProperty -LiteralPath `$Path -Name `$Name -PropertyType DWord -Value `$Value -Force | Out-Null }' @'
function Set-Dword {
  param([string]`$Path,[string]`$Name,[UInt32]`$Value)
  Ensure-Key `$Path
  `$signed = [BitConverter]::ToInt32([BitConverter]::GetBytes(`$Value),0)
  New-ItemProperty -LiteralPath `$Path -Name `$Name -PropertyType DWord -Value `$signed -Force -ErrorAction Stop | Out-Null
  `$actual = (Get-ItemProperty -LiteralPath `$Path -Name `$Name -ErrorAction Stop).`$Name
  if (`$null -eq `$actual -or ([int64]`$actual -band [int64]4294967295) -ne [int64]`$Value) {
    throw ('Registry read-back mismatch: ' + `$Path + '\' + `$Name + '; expected ' + `$Value + ', received ' + `$actual)
  }
}
'@
    Replace-Once 'function Remove-Val { param([string]`$Path,[string]`$Name) if (Test-Path -LiteralPath `$Path) { Remove-ItemProperty -LiteralPath `$Path -Name `$Name -ErrorAction SilentlyContinue } }' @'
function Remove-Val {
  param([string]`$Path,[string]`$Name)
  if (-not (Test-Path -LiteralPath `$Path)) { return }
  `$before = Get-ItemProperty -LiteralPath `$Path -ErrorAction Stop
  if (`$before.PSObject.Properties.Name -notcontains `$Name) { return }
  Remove-ItemProperty -LiteralPath `$Path -Name `$Name -ErrorAction Stop
  `$after = Get-ItemProperty -LiteralPath `$Path -ErrorAction Stop
  if (`$after.PSObject.Properties.Name -contains `$Name) { throw ('Registry value is still present: ' + `$Path + '\' + `$Name) }
}
'@
    Replace-Once "} catch { Write-TaC9Progress 'WARN' ```$idx ```$total ('Could not apply Win32PrioritySeparation: '" "} catch { ```$scriptFailureCount++; Write-TaC9Progress 'WARN' ```$idx ```$total ('Could not apply Win32PrioritySeparation: '"
    Replace-Once "} catch { Write-TaC9Progress 'WARN' ```$idx ```$total ('Advanced Registry warning: '" "} catch { ```$scriptFailureCount++; Write-TaC9Progress 'WARN' ```$idx ```$total ('Advanced Registry warning: '"
    Replace-Once "if (```$stateRequest -match 'TimedOut|Failed') {" "if (```$stateRequest -match 'TimedOut|Failed') { ```$scriptFailureCount++;"
    Replace-Once "Write-TaC9Progress 'WARN' ```$idx ```$total ('Failed/partial (' + ```$reason + '): ' + ```$name + '. Check Logs.')" @'
`$details = @(([string]`$stdout + "`n" + [string]`$stderr) -split '[\r\n]+' | Where-Object { `$_ -match '^\s*(SCRIPT ERROR|FATAL ERROR|ERROR:|WARN:)' } | Select-Object -First 1)
`$detail = if (`$details.Count) { ([string]`$details[0]).Trim() } else { '' }
if (`$detail.Length -gt 350) { `$detail = `$detail.Substring(0,350) + '...' }
Write-TaC9Progress 'WARN' `$idx `$total ('Failed/partial (' + `$reason + '): ' + `$name + '. ' + `$detail + ' Check Logs.')
'@
    Replace-Once '[string]$AdobeCompatibilityChoice = "No")' '[string]$AdobeCompatibilityChoice = "No", [bool]$ValorantCompatible = $false)'
    Replace-Once 'if ([string]::IsNullOrWhiteSpace($ProgressPath))' 'if ($ValorantCompatible) { Assert-TaC9ValorantScripts -ScriptsDirectory $ScriptsDir }; if ([string]::IsNullOrWhiteSpace($ProgressPath))'
    Replace-Once 'if (-not $selectedServices) { $selectedServices = @() }' @'
if ($ValorantCompatible) {
            $selectedServices = @(Get-TaC9ValorantOptimizationServices -SelectedServices $selectedServices)
        }
        if (-not $selectedServices) { $selectedServices = @() }
'@
    Replace-Once '$adv = @(Get-TaC9PersonalAdvancedBestSettings)' @'
$adv = @(Get-TaC9PersonalAdvancedBestSettings)
        if ($ValorantCompatible) {
            $adv = @($adv | Where-Object { $_.Id -in @('DISABLE_INTERRUPT_STEERING','THREADED_DPC','IO_LATENCY_CAP','IO_PAGE_LOCK_LIMIT','QUEUED_PRESENT_LIMIT') })
        }
'@
    Replace-Once '($adv | ConvertTo-Json -Depth 6) | Set-Content -LiteralPath $advancedPath -Encoding UTF8 -Force' '(ConvertTo-Json -InputObject @($adv | Where-Object { $null -ne $_ }) -Depth 6) | Set-Content -LiteralPath $advancedPath -Encoding UTF8 -Force'
    Replace-Once '($scriptSteps | ConvertTo-Json -Depth 6) | Set-Content -LiteralPath $scriptsPath -Encoding UTF8 -Force' @'
if ($ValorantCompatible) { $scriptSteps = @(Get-TaC9ValorantScriptSteps -Adobe ($AdobeCompatibilityChoice -eq 'Yes')) }
        ($scriptSteps | ConvertTo-Json -Depth 6) | Set-Content -LiteralPath $scriptsPath -Encoding UTF8 -Force
'@
    Replace-Once '$content = @"' @'
$valorantRuntime = if ($ValorantCompatible) { Get-TaC9ValorantRuntimeSource } else { '' }
        $valorantLiteral = if ($ValorantCompatible) { '$true' } else { '$false' }
        $content = @"
'@
    Replace-Once '`$env:TAC9_DEFER_EXPLORER_RESTART = ''1''' @'
`$env:TAC9_DEFER_EXPLORER_RESTART = '1'
$valorantRuntime
`$ValorantCompatible = $valorantLiteral
`$env:TAC9_VALORANT_COMPATIBLE = if (`$ValorantCompatible) { '1' } else { '0' }
'@
    Replace-Once '`$services = @(Read-TaC9JsonArray `$ServicesPath)' @'
if (`$ValorantCompatible) {
  try { Assert-TaC9ValorantRunProfiles -ServicesPath `$ServicesPath -AdvancedPath `$AdvancedPath -ScriptStepsPath `$ScriptStepsPath -Adobe (`$env:TAC9_ADOBE_COMPATIBILITY_MODE -eq '1') }
  catch { Write-TaC9Progress 'ERROR' 0 1 ('Personal Settings profiles could not be loaded: ' + `$_.Exception.Message); exit 72 }
}
`$valorantVerifiedServices = 0; `$valorantVerifiedAdvanced = 0; `$valorantVerifiedScripts = 0
`$services = @(Read-TaC9JsonArray `$ServicesPath)
'@
    Replace-Once '`$scriptFailureCount = 0' @'
`$scriptFailureCount = 0
if (`$ValorantCompatible) {
  Write-TaC9Progress 'INFO' 0 `$total ('VALORANT profile: ' + `$services.Count + ' service targets, ' + `$adv.Count + ' advanced settings and ' + `$steps.Count + ' settings steps queued before DISM/SFC.')
  Write-TaC9Progress 'INFO' 0 `$total 'Vanguard, security, update and device services are preserved. Startup-app disabling, CSRSS/TSC overrides and network resets are excluded.'
}
'@
    Replace-Once 'if (`$desiredState -ne ''Running'') { `$stateRequest=Stop-AfterStartupChangeSafe `$actual }' 'if ((-not `$ValorantCompatible -and `$desiredState -ne ''Running'') -or (`$ValorantCompatible -and (`$desiredState -eq ''Stopped'' -or `$wantedMode -eq ''Disabled''))) { `$stateRequest=Stop-AfterStartupChangeSafe `$actual }'
    Replace-Once 'elseif (`$wantedMode -ne ''Disabled'') { `$stateRequest=Invoke-ServiceStateBounded `$actual `$true 1500 }' 'elseif (`$desiredState -eq ''Running'' -and `$wantedMode -ne ''Disabled'') { `$stateRequest=Invoke-ServiceStateBounded `$actual `$true 1500 }'
    Replace-Once '  `$stateRequest=''NotRequested''' '  `$valorantVerifiedServices++; `$stateRequest=''NotRequested'''
    Replace-Once '    Save-AdvState `$a' '    Save-AdvState `$a; `$valorantVerifiedAdvanced++'
    Replace-Once 'Write-TaC9Progress ''OK'' `$idx `$total (''Finished and verified cleanly: '' + `$name)' '`$valorantVerifiedScripts++; Write-TaC9Progress ''OK'' `$idx `$total (''Finished and verified cleanly: '' + `$name)'
    Replace-Once '`$dismExe = Join-Path `$env:WINDIR' @'
if (`$ValorantCompatible) {
  Write-TaC9Progress 'INFO' `$idx `$total ('Before Windows repair: ' + `$valorantVerifiedServices + '/' + `$services.Count + ' service targets verified, ' + `$valorantVerifiedAdvanced + '/' + `$adv.Count + ' advanced settings applied, ' + `$valorantVerifiedScripts + '/' + `$steps.Count + ' settings scripts completed cleanly. Review any SKIP/WARN entries above.')
}
`$dismExe = Join-Path `$env:WINDIR
'@
    Replace-Once 'Write-TaC9Progress ''RESTORE'' `$idx `$total ''Creating and verifying one restore point' @'
if (`$ValorantCompatible) {
  Write-TaC9Progress 'RUN' `$idx `$total 'Applying the VALORANT-compatible Windows dependency baseline.'
  try { Assert-TaC9ValorantScripts -ScriptsDirectory `$ScriptDir; Invoke-TaC9ValorantBaseline }
  catch {
    Write-TaC9Progress 'ERROR' `$idx `$total (`$_.Exception.Message + ' The before-snapshot remains available.')
    try { Stop-Transcript | Out-Null } catch {}
    exit 71
  }
}
Write-TaC9Progress 'RESTORE' `$idx `$total 'Creating and verifying one restore point
'@
    Replace-Once '`$netSafeScript = Join-Path `$ScriptDir ''34_Network_DualPC_VPN_Safe_Repair_SOLO.ps1''' @'
if (-not `$ValorantCompatible) {
`$netSafeScript = Join-Path `$ScriptDir '34_Network_DualPC_VPN_Safe_Repair_SOLO.ps1'
'@
    # Close the compatibility gate before the common snapshot finalization.
    $boundary = "`r`ntry {`r`n" + '  `$finalizeItems = @(& `$SnapshotEngine -Mode Finalize'
    if (-not $script:valorantGenerator.Contains($boundary)) { $boundary = $boundary.Replace("`r`n","`n") }
    Replace-Once $boundary ("`r`n" + '} else { Write-TaC9Progress ''INFO'' `$idx `$total ''VALORANT profile: network reset and adapter policy changes skipped.'' }' + $boundary)
    Replace-Once '`$idx = `$total' @'
if (`$ValorantCompatible) {
  try {
    `$readiness = Get-TaC9ValorantReadiness
    `$readiness | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath (`$ProgressFile + '.valorant.json') -Encoding UTF8 -ErrorAction Stop
    foreach (`$issue in `$readiness.Issues) { Write-TaC9Progress 'WARN' `$idx `$total `$issue }
    if (`$readiness.Issues.Count) { `$scriptFailureCount++ }
  } catch {
    `$scriptFailureCount++
    Write-TaC9Progress 'WARN' `$idx `$total ('VALORANT readiness could not be verified: ' + `$_.Exception.Message)
  }
}
`$idx = `$total
'@
    return $script:valorantGenerator
}
