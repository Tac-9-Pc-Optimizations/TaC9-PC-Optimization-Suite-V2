[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$RetainedSource,
    [Parameter(Mandatory)][string]$SourceRoot,
    [Parameter(Mandatory)][string]$OutputPath
)
$ErrorActionPreference = 'Stop'
$tokens = $null; $errors = $null
$ast = [Management.Automation.Language.Parser]::ParseFile($RetainedSource, [ref]$tokens, [ref]$errors)
if ($errors.Count) { throw 'Retained GPU source did not parse.' }
$function = @($ast.FindAll({param($node)
    $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Get-TaC9GpuInterferenceProcesses'
}, $false))
if ($function.Count -ne 1) { throw 'Expected exactly one GPU process inventory function.' }
$variables = @($function[0].FindAll({param($node)
    $node -is [Management.Automation.Language.VariableExpressionAst] -and $node.VariablePath.UserPath -ieq 'matches'
}, $true))
if ($variables.Count -ne 3) { throw 'GPU process inventory changed; review the automatic-variable collision fix.' }
$text = [IO.File]::ReadAllText($RetainedSource)
# Regex operators assign PowerShell's automatic $Matches variable. Rename only the inventory's three AST references.
foreach ($variable in ($variables | Sort-Object { $_.Extent.StartOffset } -Descending)) {
    $text = $text.Remove($variable.Extent.StartOffset, $variable.Extent.EndOffset - $variable.Extent.StartOffset).Insert($variable.Extent.StartOffset, '$matchingProcesses')
}
# Refresh retained profile paths and status text before inserting the current
# package copier, whose hash table still recognizes retired export names.
if (-not $text.Contains('NVIDIA Profile Inspector\621.24.txt')) { throw 'Retained NVIDIA profile path changed.' }
$text = $text.Replace('621.24.txt', '617.42.txt')
# Preserve ticket verification helpers while making the action identity explicit.
# This runs before any retained GPU UI or command dispatcher.
$accessStart = $text.IndexOf('$taC9GuardTicket = Get-TaC9GuardArgument', [StringComparison]::Ordinal)
$accessEnd = $text.IndexOf('# TAC9_STABLE_COMPILED_LICENSE_GUARD_END', [StringComparison]::Ordinal)
if ($accessStart -lt 0 -or $accessEnd -le $accessStart -or $text.IndexOf('$taC9GuardTicket = Get-TaC9GuardArgument', $accessStart + 1, [StringComparison]::Ordinal) -ge 0) {
    throw 'GPU access guard boundary changed.'
}
$accessSource = [IO.File]::ReadAllText((Join-Path $SourceRoot 'PremiumGpuAccessGuard.ps1'))
$text = $text.Remove($accessStart, $accessEnd - $accessStart).Insert($accessStart, $accessSource.TrimEnd() + "`r`n")
$updatedAst = [Management.Automation.Language.Parser]::ParseInput($text, [ref]$tokens, [ref]$errors)
if ($errors.Count) { throw 'GPU access source did not parse.' }
$waitFunction = @($updatedAst.FindAll({param($node)
    $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Wait-TaC9NvControl'
}, $false))
if ($waitFunction.Count -ne 1) { throw 'Expected exactly one NVCleanstall wait function.' }
$progress = [IO.File]::ReadAllText((Join-Path $SourceRoot 'PremiumNvProgress.ps1'))
$waitExtent = $waitFunction[0].Extent
$text = $text.Remove($waitExtent.StartOffset, $waitExtent.EndOffset - $waitExtent.StartOffset).Insert($waitExtent.StartOffset, $progress)
$packageAst = [Management.Automation.Language.Parser]::ParseInput($text, [ref]$tokens, [ref]$errors)
$packageFunction = @($packageAst.FindAll({param($node)
    $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Copy-TaC9NpiPackageToDesktop'
}, $false))
if ($packageFunction.Count -ne 1) { throw 'Expected exactly one NVIDIA Profile Inspector package function.' }
$packageSource = [IO.File]::ReadAllText((Join-Path $SourceRoot 'PremiumGpuNpiPackage.ps1'))
$packageExtent = $packageFunction[0].Extent
$text = $text.Remove($packageExtent.StartOffset, $packageExtent.EndOffset - $packageExtent.StartOffset).Insert($packageExtent.StartOffset, $packageSource)
# The driver path retains portable import behavior. Standalone Apply opts into
# an exact file import with no additional OpenGL/ReBAR/Control Panel overrides.
$importAst = [Management.Automation.Language.Parser]::ParseInput($text, [ref]$tokens, [ref]$errors)
$importFunction = @($importAst.FindAll({param($node)
    $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Invoke-TaC9NvidiaTextProfileImport'
}, $false))
if ($errors.Count -or $importFunction.Count -ne 1) { throw 'Expected exactly one NVIDIA text profile importer.' }
$importSource = [IO.File]::ReadAllText((Join-Path $SourceRoot 'PremiumGpuProfileImport.ps1'))
$importExtent = $importFunction[0].Extent
$text = $text.Remove($importExtent.StartOffset, $importExtent.EndOffset - $importExtent.StartOffset).Insert($importExtent.StartOffset, $importSource)
$profileCacheMarker = '$NpiProfile = Initialize-TaC9GpuNpiProfile -BundledProfile $NpiBundledProfile'
if ($text.IndexOf($profileCacheMarker) -lt 0 -or $text.IndexOf($profileCacheMarker) -ne $text.LastIndexOf($profileCacheMarker)) { throw 'NVIDIA profile startup cache boundary changed.' }
$profileCacheReplacement = @'
$NpiProfile = if ((Get-TaC9GuardArgument -Values @($args) -Name 'premium-action').Trim() -in @('npi','auto-select')) {
    $NpiBundledProfile
} else { Initialize-TaC9GpuNpiProfile -BundledProfile $NpiBundledProfile }
'@
$text = $text.Replace($profileCacheMarker, $profileCacheReplacement)
# Keep the display snapshot in this process, and capture before DDU's silent
# launch (cleanup has already started by the later DDU wait stage).
$displayModes = [IO.File]::ReadAllText((Join-Path $SourceRoot 'PremiumGpuInstallDisplayModes.ps1'))
$displayModeSource = [IO.File]::ReadAllText((Join-Path $SourceRoot 'PremiumGpuInstallDisplayModes.cs'))
$displayToken = '__TAC9_INSTALL_DISPLAY_MODE_SOURCE__'
if ($displayModes.IndexOf($displayToken) -lt 0 -or $displayModes.IndexOf($displayToken) -ne $displayModes.LastIndexOf($displayToken)) { throw 'Display-mode source boundary changed.' }
$displayModes = $displayModes.Replace($displayToken, $displayModeSource)
$modeAst = [Management.Automation.Language.Parser]::ParseInput($text, [ref]$tokens, [ref]$errors)
$displayFunction = @($modeAst.FindAll({param($node)
    $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Invoke-TaC9AdaptiveNvidiaDisplaySettings'
}, $false))
if ($displayFunction.Count -ne 1) { throw 'Expected exactly one NVIDIA display apply function.' }
$displayExtent = $displayFunction[0].Extent
$text = $text.Remove($displayExtent.StartOffset, $displayExtent.EndOffset - $displayExtent.StartOffset).Insert($displayExtent.StartOffset, $displayModes)
$dduCaptureMarker = '    $launch = @{ FilePath=$DduExe; WorkingDirectory=$workingDirectory; PassThru=$true }'
if ($text.IndexOf($dduCaptureMarker) -lt 0 -or $text.IndexOf($dduCaptureMarker) -ne $text.LastIndexOf($dduCaptureMarker)) { throw 'Pre-DDU display capture boundary changed.' }
$text = $text.Replace($dduCaptureMarker, "    Save-TaC9InstallDisplayModes`r`n" + $dduCaptureMarker)
# Check and repair the effective DDU configuration before the guarded launch.
# Keep this replacement in source staging so a package rebuild retains the fix.
$dduAst = [Management.Automation.Language.Parser]::ParseInput($text, [ref]$tokens, [ref]$errors)
$dduSettingsFunction = @($dduAst.FindAll({param($node)
    $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Confirm-TaC9AutoDduNvidiaRemovalSettings'
}, $false))
if ($dduSettingsFunction.Count -ne 1) { throw 'Expected exactly one DDU settings preflight function.' }
$dduSettingsSource = [IO.File]::ReadAllText((Join-Path $SourceRoot 'PremiumGpuDduSettings.ps1'))
$dduExtent = $dduSettingsFunction[0].Extent
$text = $text.Remove($dduExtent.StartOffset, $dduExtent.EndOffset - $dduExtent.StartOffset).Insert($dduExtent.StartOffset, $dduSettingsSource)
$dduPreparingOld = "DDU's signed silent NVIDIA cleanup started. TaC9 will require its fresh successful XML log before installing the driver."
if (-not $text.Contains($dduPreparingOld)) { throw 'DDU preparation status boundary changed.' }
$text = $text.Replace($dduPreparingOld, 'Preparing DDU settings for NVIDIA cleanup. Cleanup starts only after configuration is verified.')
$captureMarker = '        public static NvidiaTuneResult Apply(string backupRoot, bool dryRun)'
if ($text.IndexOf($captureMarker) -lt 0 -or $text.IndexOf($captureMarker) -ne $text.LastIndexOf($captureMarker)) { throw 'NVIDIA display capture insertion boundary changed.' }
$captureSource = [IO.File]::ReadAllText((Join-Path $SourceRoot 'PremiumGpuDisplayCapture.cs'))
$text = $text.Replace($captureMarker, $captureSource + "`r`n" + $captureMarker)
# Keep per-monitor scaling identity and final persistence independent of the
# retained engine. A later custom-mode/color commit must not overwrite Override.
$scalingStart = $text.IndexOf('    public static class NvidiaControlPanelUserSettings')
$scalingEnd = $text.IndexOf('    public static class NvidiaDisplayTuner', $scalingStart)
if ($scalingStart -lt 0 -or $scalingEnd -le $scalingStart) { throw 'NVIDIA scaling helper boundary changed.' }
$scalingSource = [IO.File]::ReadAllText((Join-Path $SourceRoot 'PremiumGpuScalingOverride.cs'))
$text = $text.Remove($scalingStart, $scalingEnd - $scalingStart).Insert($scalingStart, $scalingSource + "`r`n")
$overrideStartMarker = '                List<NvidiaScalingOverrideRecord> overrides = NvidiaControlPanelUserSettings.EnableScalingOverride(dryRun, result.Warnings);'
$overrideEndMarker = '            catch (Exception ex) { result.Warnings.Add("Scaling override: " + ex.Message); }'
$overrideAnchor = $text.IndexOf($overrideStartMarker)
if ($overrideAnchor -lt 0) { throw 'NVIDIA final scaling override call changed.' }
$overrideStart = $text.LastIndexOf('            try', $overrideAnchor)
$overrideEnd = $text.IndexOf($overrideEndMarker, $overrideStart)
if ($overrideStart -lt 0 -or $overrideEnd -le $overrideStart) { throw 'NVIDIA final scaling override boundary changed.' }
$text = $text.Remove($overrideStart, $overrideEnd + $overrideEndMarker.Length - $overrideStart)
# The retained preview-page automation was removed in 13.0.8. Restore this
# explicit user choice through an owned Control Panel session, followed by a
# fresh read-only session. The shared hook covers install and standalone NPI.
$previewAst = [Management.Automation.Language.Parser]::ParseInput($text, [ref]$tokens, [ref]$errors)
$previewWrapper = @($previewAst.FindAll({param($node)
    $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Set-TaC9NvidiaProfileControlPanelSettings'
}, $false))
if ($errors.Count -or $previewWrapper.Count -ne 1) { throw 'Expected exactly one NVIDIA profile settings wrapper.' }
$previewSource = [IO.File]::ReadAllText((Join-Path $SourceRoot 'PremiumGpuAdvancedPreview.ps1'))
$previewExtent = $previewWrapper[0].Extent
$text = $text.Remove($previewExtent.StartOffset, $previewExtent.EndOffset - $previewExtent.StartOffset).Insert($previewExtent.StartOffset, $previewSource)
# Keep the OpenGL-only flag independent of preview-mode completion notes.
$openGlSkippedMarker = '$result | Add-Member -NotePropertyName OpenGlSelectionSkipped -NotePropertyValue ([bool]$controlPanelSettings.Skipped) -Force'
if ($text.IndexOf($openGlSkippedMarker) -lt 0 -or $text.IndexOf($openGlSkippedMarker) -ne $text.LastIndexOf($openGlSkippedMarker)) { throw 'NVIDIA profile warning result boundary changed.' }
$text = $text.Replace($openGlSkippedMarker, '$result | Add-Member -NotePropertyName OpenGlSelectionSkipped -NotePropertyValue ([bool]$controlPanelSettings.OpenGlSelectionSkipped) -Force' + "`r`n    " + '$result | Add-Member -NotePropertyName Advanced3DPreview -NotePropertyValue $controlPanelSettings.Advanced3DPreview -Force')
# The notice uses the same validated package and DDU pipeline as Choose.
# Check before validation-only completion and again before cleanup can start.
$readyMarker = '        $state.PackageReady = $true'
$profileMarker = '        if (-not $state.ProfileApplied) {'
foreach ($boundary in @($readyMarker,$profileMarker)) {
    if ($text.IndexOf($boundary) -lt 0 -or $text.IndexOf($boundary) -ne $text.LastIndexOf($boundary)) { throw 'The driver-only install boundary changed.' }
}
$text = $text.Replace($readyMarker, $readyMarker + "`r`n" + '        if ($script:TaC9DriverOnly61742) { Assert-TaC9DriverOnlyPackage -Folder $DebloatGpuFolder -State $state }')
$text = $text.Replace($profileMarker, '        if ($script:TaC9DriverOnly61742) { Complete-TaC9DriverOnlyInstall -State $state; return }' + "`r`n" + $profileMarker)
# Guard the retained entry points as well as the premium action dispatcher.
# Test environment flags cannot bypass these checks and reach a destructive
# operation. Dry-run display/profile inspection does not require recovery.
$guarded = @{
    'Start-TaC9AutoManualDdu' = 'Assert-TaC9GpuInstallReady' + "`r`n    " + 'if ($script:TaC9DriverOnly61742) { Assert-TaC9DriverOnlyPackage -Folder $DebloatGpuFolder -State (Read-TaC9AutoState) }'
    'Invoke-TaC9AutomaticDduCleanup' = 'Assert-TaC9GpuInstallReady'
    'Invoke-TaC9InstallPreparedDriver' = 'Assert-TaC9GpuInstallReady'
    'Invoke-TaC9NvidiaTextProfileImport' = 'Assert-TaC9GpuProfileMutationReady'
    'Set-TaC9NvidiaProfileControlPanelSettings' = 'if (-not $DryRun.IsPresent) { Assert-TaC9GpuProfileMutationReady }'
    'Invoke-TaC9AdaptiveNvidiaDisplaySettings' = 'if (-not $DryRun.IsPresent -and $env:TAC9_GPU_DISPLAY_DRY_RUN -ne ''1'') { Assert-TaC9GpuInstallReady }'
}
$guardAst = [Management.Automation.Language.Parser]::ParseInput($text, [ref]$tokens, [ref]$errors)
if ($errors.Count) { throw 'GPU source did not parse before rollback guard insertion.' }
$insertions = foreach ($name in $guarded.Keys) {
    $matchesForGuard = @($guardAst.FindAll({param($node)
        $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq $name
    }, $false))
    if ($matchesForGuard.Count -ne 1) { throw "Expected exactly one GPU rollback boundary: $name" }
    $body = $matchesForGuard[0].Body
    $offset = if ($body.ParamBlock) { $body.ParamBlock.Extent.EndOffset } else { $body.Extent.StartOffset + 1 }
    [pscustomobject]@{ Offset = $offset; Code = "`r`n    " + $guarded[$name] + "`r`n" }
}
foreach ($insertion in ($insertions | Sort-Object Offset -Descending)) {
    $text = $text.Insert($insertion.Offset, $insertion.Code)
}
$marker = '# Shared protocol used by retained TaC9 engines when they are called by the'
$start = $text.IndexOf($marker, [StringComparison]::Ordinal)
$end = $text.LastIndexOf('[void]$form.ShowDialog()', [StringComparison]::Ordinal)
if ($start -lt 0 -or $end -le $start -or $text.IndexOf($marker, $start + 1, [StringComparison]::Ordinal) -ge 0) { throw 'GPU headless adapter boundary changed.' }
$common = [IO.File]::ReadAllText((Join-Path $SourceRoot 'PremiumHeadlessCommon.ps1'))
$adapter = [IO.File]::ReadAllText((Join-Path $SourceRoot 'PremiumGpuAction.ps1'))
$adapter = [IO.File]::ReadAllText((Join-Path $SourceRoot 'PremiumGpuStandaloneProfile.ps1')) + "`r`n" + $adapter
$driverChoice = [IO.File]::ReadAllText((Join-Path $SourceRoot 'PremiumGpuDriverChoice.ps1'))
$updatePause = [IO.File]::ReadAllText((Join-Path $SourceRoot 'PremiumGpuUpdatePause.ps1'))
$rollback = [IO.File]::ReadAllText((Join-Path $SourceRoot 'PremiumGpuRollback.ps1'))
$backgroundInit = [IO.File]::ReadAllText((Join-Path $SourceRoot 'PremiumGpuBackgroundInit.ps1'))
$bo7Verification = [IO.File]::ReadAllText((Join-Path $SourceRoot 'PremiumGpuBo7Verification.ps1'))
$gpuLogCleanup = [IO.File]::ReadAllText((Join-Path $SourceRoot 'PremiumGpuLogCleanup.ps1'))
$backup = [IO.File]::ReadAllText((Join-Path $SourceRoot 'PremiumGpuBackup.ps1'))
$stateCapture = [IO.File]::ReadAllText((Join-Path $SourceRoot 'PremiumGpuStateCapture.ps1'))
$profileRecovery = [IO.File]::ReadAllText((Join-Path $SourceRoot 'PremiumGpuProfileRecovery.ps1'))
$profileRecovery += "`r`n" + [IO.File]::ReadAllText((Join-Path $SourceRoot 'PremiumGpuProfileRestore.ps1'))
$profileRecovery += "`r`n" + [IO.File]::ReadAllText((Join-Path $SourceRoot 'PremiumGpuProfileVerification.ps1'))
$profileRecovery += "`r`n" + [IO.File]::ReadAllText((Join-Path $SourceRoot 'PremiumGpuDriverRestore.ps1'))
$profileRecovery += "`r`n" + [IO.File]::ReadAllText((Join-Path $SourceRoot 'PremiumGpuCompanionRestore.ps1'))
$profileRecovery += "`r`n" + [IO.File]::ReadAllText((Join-Path $SourceRoot 'PremiumGpuDisplayRestore.ps1'))
$profileRecovery += "`r`n" + [IO.File]::ReadAllText((Join-Path $SourceRoot 'PremiumGpuApplicationRestore.ps1'))
$profileRecovery += "`r`n" + [IO.File]::ReadAllText((Join-Path $SourceRoot 'PremiumGpuRegistryRestore.ps1'))
$profileRecovery += "`r`n" + [IO.File]::ReadAllText((Join-Path $SourceRoot 'PremiumGpuServices.ps1'))
$profileRecovery += "`r`n" + [IO.File]::ReadAllText((Join-Path $SourceRoot 'PremiumGpuRecoveryJournal.ps1'))
$profileRecovery += "`r`n" + [IO.File]::ReadAllText((Join-Path $SourceRoot 'PremiumGpuRecoveryCoordinator.ps1'))
$backup += "`r`n" + [IO.File]::ReadAllText((Join-Path $SourceRoot 'PremiumGpuRecoveryResources.ps1'))
$backup += "`r`n" + [IO.File]::ReadAllText((Join-Path $SourceRoot 'PremiumGpuBackupWorker.ps1'))
$text = $text.Substring(0, $start) + $common + "`r`n" + $driverChoice + "`r`n" + $updatePause + "`r`n" + $backup + "`r`n" + $stateCapture + "`r`n" + $profileRecovery + "`r`n" + $rollback + "`r`n" + $backgroundInit + "`r`n" + $bo7Verification + "`r`n" + $gpuLogCleanup + "`r`n" + $adapter + "`r`n" + $text.Substring($end)
$null = [Management.Automation.Language.Parser]::ParseInput($text, [ref]$tokens, [ref]$errors)
if ($errors.Count) { throw 'Updated GPU source did not parse.' }
New-Item -ItemType Directory -Path (Split-Path $OutputPath -Parent) -Force | Out-Null
[IO.File]::WriteAllText($OutputPath, $text, [Text.UTF8Encoding]::new($false))
Write-Host 'Staged V3 GPU engine: measured NVCleanstall progress; process-inventory fix and protected launch guard retained.'
