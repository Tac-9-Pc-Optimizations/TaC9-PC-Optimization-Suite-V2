function Set-TaC9NvidiaAdvanced3DPreviewMode {
    [CmdletBinding()]
    param([switch]$DryRun)

    $mode = 'Use the advanced 3D image settings'
    if ($DryRun.IsPresent) {
        return [pscustomobject]@{ Success=$true; Verified=$false; DryRun=$true; Skipped=$false; Warning=''; Mode=$mode; ApplyResult=$null; VerifyResult=$null }
    }
    # A direct helper call must obey the same current-run hardware guard as
    # profile import. Do not downgrade a failed mutation boundary to a note.
    Assert-TaC9GpuProfileMutationReady
    $applyResult=$null; $verifyResult=$null
    try {
        $applyResult = Initialize-TaC9AutoControlPanelBackground -Advanced3DMode
        foreach ($field in @('Completed','Closed','Advanced3DModeVerified')) {
            if (-not $applyResult -or -not $applyResult.PSObject.Properties[$field] -or $applyResult.$field -ne $true) {
                throw ('The NVIDIA Control Panel apply session did not confirm '+$field+'.')
            }
        }
        # Reopen after the owned apply window is closed. Merely reading the
        # selected radio in its unsaved session cannot prove persistence.
        $verifyResult = Initialize-TaC9AutoControlPanelBackground -Advanced3DMode -VerifyOnly
        foreach ($field in @('Completed','Closed','Advanced3DModeVerified')) {
            if (-not $verifyResult -or -not $verifyResult.PSObject.Properties[$field] -or $verifyResult.$field -ne $true) {
                throw ('A fresh NVIDIA Control Panel session did not confirm '+$field+'.')
            }
        }
        if (Get-Command Write-TaC9AutoLog -ErrorAction SilentlyContinue) {
            Write-TaC9AutoLog ('NVIDIA Control Panel: '+$mode+' was saved and verified after reopening Control Panel.')
        }
        return [pscustomobject]@{ Success=$true; Verified=$true; DryRun=$false; Skipped=$false; Warning=''; Mode=$mode; ApplyResult=$applyResult; VerifyResult=$verifyResult }
    } catch {
        $failure=$_
        $diagnostics=New-Object 'Collections.Generic.List[string]'
        $diagnostics.Add([string]$failure.Exception.Message)
        $exception=$failure.Exception
        for ($depth=0; $exception -and $depth -lt 8; $depth++) {
            $detail=[string]$exception.Data['TaC9GpuBackgroundUiDiagnostics']
            if ($detail) { $diagnostics.Add($detail) }
            $exception=$exception.InnerException
        }
        foreach ($result in @($applyResult,$verifyResult)) {
            if ($result -and $result.PSObject.Properties['Diagnostics'] -and [string]$result.Diagnostics) { $diagnostics.Add([string]$result.Diagnostics) }
        }
        try {
            if (Get-Command Write-TaC9AutoLog -ErrorAction SilentlyContinue) {
                Write-TaC9AutoLog ('ADVANCED 3D PREVIEW DETAIL: '+(($diagnostics | Select-Object -Unique) -join ' '))
            }
        } catch {}
        $warning='NVIDIA Control Panel could not confirm "Use the advanced 3D image settings". Open Adjust image settings with preview, select that option, and click Apply. The remaining NVIDIA profile settings continue.'
        return [pscustomobject]@{ Success=$false; Verified=$false; DryRun=$false; Skipped=$true; Warning=$warning; Mode=$mode; ApplyResult=$applyResult; VerifyResult=$verifyResult }
    }
}

function Set-TaC9NvidiaProfileControlPanelSettings {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory=$true)][string]$NpiExecutable,
        [switch]$DryRun
    )
    # Stage-V3-Gpu injects the existing current-run mutation guard here.
    if (-not $DryRun.IsPresent) { Stop-TaC9NvidiaControlPanelForSettings }
    $advanced = Set-TaC9NvidiaAdvanced3DPreviewMode -DryRun:$DryRun.IsPresent
    # These verified native settings intentionally follow the last Control
    # Panel close, so a cached UI session cannot overwrite them afterward.
    $openGl = Set-TaC9NvidiaOpenGlRenderingGpu -NpiExecutable $NpiExecutable -DryRun:$DryRun.IsPresent
    $preferredRefreshRate = Set-TaC9NvidiaPreferredRefreshRate -NpiExecutable $NpiExecutable -DryRun:$DryRun.IsPresent
    $warnings=@(
        if ($advanced.Skipped -and [string]$advanced.Warning) { [string]$advanced.Warning }
        if ($openGl.Skipped -and [string]$openGl.Warning) { [string]$openGl.Warning }
    )
    return [pscustomobject]@{
        Success = [bool]$openGl.Success
        Skipped = [bool]($advanced.Skipped -or $openGl.Skipped)
        Warning = ($warnings -join ' ')
        DryRun = $DryRun.IsPresent
        OpenGlSelectionSkipped = [bool]$openGl.Skipped
        OpenGlGpuName = $openGl.GpuName
        OpenGlDriverValue = $openGl.DriverValue
        OpenGlCandidateCount = $openGl.CandidateCount
        PreferredRefreshRate = $preferredRefreshRate
        Advanced3DPreview = $advanced
    }
}
