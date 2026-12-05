# A display-mode snapshot belongs only to this running installation. It is not
# a rollback checkpoint and is never written into the previous-driver record.
function Initialize-TaC9InstallDisplayModes {
    if ('TaC9.Gpu.InstallDisplayModes' -as [type]) { return }
    $source = @'
__TAC9_INSTALL_DISPLAY_MODE_SOURCE__
'@
    Add-Type -TypeDefinition $source -Language CSharp -ErrorAction Stop
}

function Save-TaC9InstallDisplayModes {
    $script:TaC9InstallDisplaySnapshot = $null
    $script:TaC9InstallDisplayCaptureWarnings = @()
    $installStart = Get-Variable -Name TaC9GpuInstallStart -Scope Script -ErrorAction SilentlyContinue
    if ($installStart -and $installStart.Value -and $installStart.Value.NoNvidiaDriver -eq $true) {
        Write-TaC9AutoLog 'Starting without an NVIDIA driver; monitor settings will be detected after installation.'
        return
    }
    try {
        Initialize-TaC9InstallDisplayModes
        $script:TaC9InstallDisplaySnapshot = [TaC9.Gpu.InstallDisplayModes]::Capture()
        foreach ($warning in $script:TaC9InstallDisplaySnapshot.Warnings) {
            $script:TaC9InstallDisplayCaptureWarnings += [string]$warning
            Write-TaC9AutoLog ('DISPLAY CAPTURE: ' + [string]$warning)
        }
        foreach ($saved in $script:TaC9InstallDisplaySnapshot.Sources) {
            $timingBytes = if ($saved.CustomTiming) { $saved.CustomTiming.Length } else { 0 }
            $refresh = [double]$saved.Source.Mode.Frequency
            if ($saved.Source.Targets.Length -eq 1 -and $saved.Source.Targets[0].RefreshDenominator -gt 0) {
                $refresh = [double]$saved.Source.Targets[0].RefreshNumerator / [double]$saved.Source.Targets[0].RefreshDenominator
            }
            Write-TaC9AutoLog ('DISPLAY CAPTURE: {0}: {1}x{2} at {3:0.###} Hz; custom={4}; captured timing bytes={5}.' -f $saved.Source.DeviceName,$saved.Source.Mode.Width,$saved.Source.Mode.Height,$refresh,$saved.IsCustom,$timingBytes)
        }
        Write-TaC9AutoLog 'Read the current monitor modes before DDU. Custom resolution and refresh settings will be kept where supported.'
    } catch {
        $script:TaC9InstallDisplayCaptureWarnings = @('The display modes could not be read before cleanup: ' + $_.Exception.Message)
        Write-TaC9AutoLog ('DISPLAY WARNING: ' + $script:TaC9InstallDisplayCaptureWarnings[0])
    }
}

function Restore-TaC9InstallDisplayModes {
    param([bool]$DryRun, [bool]$CustomOnly)
    $snapshot = Get-Variable -Name TaC9InstallDisplaySnapshot -Scope Script -ErrorAction SilentlyContinue
    if (-not $snapshot -or $null -eq $snapshot.Value) { return $null }
    [TaC9.Gpu.InstallDisplayModes]::Restore($snapshot.Value, $DryRun, $CustomOnly)
}

function Invoke-TaC9AdaptiveNvidiaDisplaySettings {
    param([switch]$DryRun)
    $effectiveDryRun = $DryRun.IsPresent -or $env:TAC9_GPU_DISPLAY_DRY_RUN -eq '1'
    if (-not $effectiveDryRun) { Stop-TaC9NvidiaControlPanelForSettings }
    $modeWarnings = New-Object 'Collections.Generic.List[string]'
    $captureWarnings = Get-Variable -Name TaC9InstallDisplayCaptureWarnings -Scope Script -ErrorAction SilentlyContinue
    if ($captureWarnings) { foreach ($warning in @($captureWarnings.Value)) { $modeWarnings.Add([string]$warning) } }
    $protectedSources = @()
    $customSources = @()
    $policySources = New-Object 'Collections.Generic.List[string]'
    $policyPaths = New-Object 'Collections.Generic.List[string]'
    $policyEdids = New-Object 'Collections.Generic.List[string]'
    if ($captureWarnings -and @($captureWarnings.Value).Count -gt 0) { $protectedSources = @('*') }
    try {
        $before = Restore-TaC9InstallDisplayModes -DryRun $effectiveDryRun -CustomOnly $false
        if ($before) {
            $protectedSources = @($before.ProtectedSources)
            $snapshotVariable = Get-Variable -Name TaC9InstallDisplaySnapshot -Scope Script -ErrorAction SilentlyContinue
            if ($captureWarnings -and @($captureWarnings.Value).Count -gt 0 -and $snapshotVariable -and $snapshotVariable.Value.PSObject.Properties['Sources'] -and @($snapshotVariable.Value.Sources).Count -eq 0) {
                $protectedSources = @('*')
            }
            $customSources = @($before.CustomSources)
            foreach ($source in $before.Sources) {
                foreach ($target in $source.Targets) {
                    $policySources.Add([string]$source.DeviceName)
                    $policyPaths.Add([string]$target.MonitorPath)
                    $policyEdids.Add($(if ($target.Edid) { [BitConverter]::ToString([byte[]]$target.Edid).Replace('-','') } else { '' }))
                }
            }
            foreach ($warning in $before.Warnings) { $modeWarnings.Add([string]$warning) }
            foreach ($line in $before.Applied) { Write-TaC9AutoLog ('DISPLAY MODE: ' + [string]$line) }
        } else {
            # Fresh installs have no pre-DDU NVIDIA snapshot. Read identities
            # after the driver is present instead of leaving Override untargeted.
            Initialize-TaC9InstallDisplayModes
            $current = [TaC9.Gpu.InstallDisplayModes]::Capture()
            foreach ($saved in $current.Sources) {
                $source = $saved.Source
                if ($saved.IsCustom) { $customSources += [string]$source.DeviceName }
                if ($saved.Protected) { $protectedSources += [string]$source.DeviceName }
                foreach ($target in $source.Targets) {
                    $policySources.Add([string]$source.DeviceName)
                    $policyPaths.Add([string]$target.MonitorPath)
                    $policyEdids.Add($(if ($target.Edid) { [BitConverter]::ToString([byte[]]$target.Edid).Replace('-','') } else { '' }))
                }
            }
            foreach ($warning in $current.Warnings) { $modeWarnings.Add([string]$warning) }
        }
    } catch {
        $protectedSources = @('*')
        $modeWarnings.Add('The pre-install display mode could not be restored: ' + $_.Exception.Message)
    }

    $result = $null
    $applyError = $null
    try {
        Initialize-TaC9NvidiaDisplayTuner
        [TaC9.Gpu.NvidiaDisplayTuner]::SetPreservedRefreshSources([string[]]$protectedSources)
        [TaC9.Gpu.NvidiaDisplayTuner]::SetCustomScalingSources([string[]]$customSources, [string[]]$protectedSources)
        [TaC9.Gpu.NvidiaControlPanelUserSettings]::SetScalingOverrideTargets($policySources.ToArray(), $policyPaths.ToArray(), $policyEdids.ToArray(), [string[]]$customSources, [string[]]$protectedSources)
        $result = [TaC9.Gpu.NvidiaDisplayTuner]::Apply((Get-TaC9NvidiaDisplayBackupRoot), $effectiveDryRun)
    } catch { $applyError = $_ }

    # Scaling and output-color operations may change the active mode. Restore
    # custom modes last, then report actual readback rather than an earlier SET.
    try {
        $final = Restore-TaC9InstallDisplayModes -DryRun $effectiveDryRun -CustomOnly $true
        if ($final) {
            foreach ($warning in $final.Warnings) { $modeWarnings.Add([string]$warning) }
            foreach ($line in $final.Applied) { Write-TaC9AutoLog ('DISPLAY MODE: ' + [string]$line) }
            if (-not $effectiveDryRun -and $result) {
                foreach ($display in $result.Displays) {
                    $source = @($final.Sources | Where-Object { $_.DeviceName -ieq $display.DeviceName })
                    if ($source.Count -ne 1 -or $source[0].Width -le 0 -or $source[0].Height -le 0 -or $source[0].Hz -le 0) { continue }
                    $actual = $source[0]
                    $wasProtected = $protectedSources -icontains $display.DeviceName
                    if (-not $wasProtected -and ($display.Width -ne $actual.Width -or $display.Height -ne $actual.Height -or [Math]::Abs([double]$display.RefreshAfter - [double]$actual.Hz) -gt 1.0)) {
                        $display.Warnings.Add('The final display mode changed during monitor setup. The active mode is shown below.')
                    }
                    $display.Width = [int]$actual.Width
                    $display.Height = [int]$actual.Height
                    $display.RefreshAfter = [int][Math]::Round([double]$actual.Hz)
                    $display.Applied.Add(('Final active mode: {0}x{1} at {2:0.###} Hz.' -f $actual.Width,$actual.Height,[double]$actual.Hz))
                    if ($actual.IsCustom) {
                        if ($actual.Restored -and $actual.CustomDefinitionVerified -and $actual.ModeListed) {
                            $display.Applied.Add('The custom resolution is saved in NVIDIA and its refresh rate is listed in Windows.')
                        } else {
                            $display.Warnings.Add('The active display mode was read, but its saved custom resolution and refresh-rate entry could not be verified.')
                        }
                    }
                }
            }
        }
    } catch { $modeWarnings.Add('The final display mode could not be checked: ' + $_.Exception.Message) }
    try {
        # NVIDIA can rewrite ScalingConfig when a display mode or output color
        # changes. Persist and read back Override after the final mode restore.
        if ($result) { [TaC9.Gpu.NvidiaControlPanelUserSettings]::ApplyFinalScalingOverride($result, $effectiveDryRun) }
    } catch { $modeWarnings.Add('The final scaling override could not be checked: ' + $_.Exception.Message) }
    finally {
        if ('TaC9.Gpu.NvidiaDisplayTuner' -as [type]) {
            [TaC9.Gpu.NvidiaDisplayTuner]::SetPreservedRefreshSources([string[]]@())
            [TaC9.Gpu.NvidiaDisplayTuner]::SetCustomScalingSources([string[]]@(), [string[]]@())
            [TaC9.Gpu.NvidiaControlPanelUserSettings]::SetScalingOverrideTargets([string[]]@(), [string[]]@(), [string[]]@(), [string[]]@(), [string[]]@())
        }
    }
    if ($applyError) {
        foreach ($warning in $modeWarnings) { Write-TaC9AutoLog ('DISPLAY WARNING: ' + [string]$warning) }
        throw $applyError
    }
    foreach ($warning in @($modeWarnings | Select-Object -Unique)) { $result.Warnings.Add([string]$warning) }
    Write-TaC9AutoLog ('NVIDIA display-settings backup: ' + $result.BackupPath)
    foreach ($display in $result.Displays) {
        $prefix = '{0} ({1}x{2})' -f $display.DeviceName,$display.Width,$display.Height
        Write-TaC9AutoLog ('DISPLAY: {0}; refresh {1} -> {2} Hz; output {3} bpc.' -f $prefix,$display.RefreshBefore,$display.RefreshAfter,$display.OutputBitsPerComponent)
        foreach ($line in $display.Applied) { Write-TaC9AutoLog ('DISPLAY OK: ' + $prefix + ': ' + $line) }
        foreach ($line in $display.Warnings) { Write-TaC9AutoLog ('DISPLAY WARNING: ' + $prefix + ': ' + $line) }
    }
    foreach ($record in $result.ScalingOverrides) {
        $selected = if ($record.OverrideEnabled) { 'enabled' } else { 'disabled' }
        $state = if ($effectiveDryRun) { 'would be ' + $selected } elseif ($record.Applied) { $selected } else { 'not verified' }
        Write-TaC9AutoLog ('DISPLAY SCALING OVERRIDE: {0}: {1}.' -f $record.RegistryPath,$state)
    }
    foreach ($line in $result.Warnings) { Write-TaC9AutoLog ('DISPLAY WARNING: ' + $line) }
    return $result
}
