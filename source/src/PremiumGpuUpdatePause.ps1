function Get-TaC9UpdatePauseNames {
    return @('PauseUpdatesStartTime','PauseUpdatesExpiryTime','PauseQualityUpdatesStartTime','PauseQualityUpdatesEndTime','PauseFeatureUpdatesStartTime','PauseFeatureUpdatesEndTime')
}

function Invoke-TaC9AutoPauseUpdates {
    $statePath = Join-Path (Get-TaC9AutoDataRoot) 'update-pause.json'
    $result = [pscustomobject]@{ OwnsPause=$false; StatePath=$statePath; Reason='No change' }
    if ($env:TAC9_GPU_AUTO_VALIDATE_PACKAGE_ONLY -eq '1' -or $env:TAC9_GPU_AUTO_VALIDATE_MANUAL_DDU_FLOW -eq '1' -or $env:TAC9_GPU_AUTO_VALIDATE_DDU_SELECTION_ONLY -eq '1') {
        $result.Reason = 'Validation mode: Windows Update is unchanged.'
        return $result
    }
    if (Test-Path -LiteralPath $statePath -PathType Leaf) {
        if ($script:TaC9ActivePause -and $script:TaC9ActivePause.OwnsPause) { return $script:TaC9ActivePause }
        # Recover an interrupted run before creating a new ownership record.
        Restore-TaC9AutoUpdatePause ([pscustomobject]@{ OwnsPause=$true; StatePath=$statePath })
    }
    $check = Test-TaC9WindowsUpdateUsable
    if (!$check.Usable) {
        if ($check.Reason -match 'could not be read') { throw ('Windows Update status could not be verified: ' + $check.Reason) }
        $result.Reason = $check.Reason; return $result
    }
    if (Test-TaC9WindowsUpdateAlreadyPaused) { $result.Reason = 'Windows Update was already paused; its existing schedule is preserved.'; return $result }
    $path = 'HKLM:\SOFTWARE\Microsoft\WindowsUpdate\UX\Settings'
    $key = $null
    try { $key = Get-Item -LiteralPath $path -ErrorAction Stop }
    catch { if ($_.CategoryInfo.Category -ne [Management.Automation.ErrorCategory]::ObjectNotFound) { throw } }
    $previous = @(foreach ($name in Get-TaC9UpdatePauseNames) {
        $exists = $false; $value = $null; $kind = 'String'
        if ($key -and $key.GetValueNames() -contains $name) {
            $exists = $true; $value = $key.GetValue($name); $kind = [string]$key.GetValueKind($name)
        }
        [pscustomobject]@{ Name=$name; Exists=$exists; Value=$value; Kind=$kind }
    })
    $start = (Get-Date).ToUniversalTime()
    $saved = [pscustomobject]@{ SchemaVersion=2; OwnsPause=$true; Path=$path; Previous=$previous; CreatedUtc=$start.ToString('o') }
    $temporary = $statePath + '.tmp'
    $saved | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $temporary -Encoding UTF8 -ErrorAction Stop
    Move-Item -LiteralPath $temporary -Destination $statePath -Force -ErrorAction Stop
    $result.OwnsPause = $true
    try {
        New-Item -Path $path -Force -ErrorAction Stop | Out-Null
        foreach ($name in Get-TaC9UpdatePauseNames) {
            $when = if ($name -like '*StartTime') { $start } else { $start.AddDays(7) }
            $value = $when.ToString('yyyy-MM-ddTHH:mm:ssZ')
            New-ItemProperty -Path $path -Name $name -Value $value -PropertyType String -Force -ErrorAction Stop | Out-Null
            if ((Get-ItemPropertyValue -LiteralPath $path -Name $name -ErrorAction Stop) -ne $value) { throw 'Windows Update did not retain the temporary pause.' }
        }
        $result.Reason = 'Windows Update temporarily paused; original settings saved.'
        $script:TaC9ActivePause = $result
        return $result
    } catch {
        $failure = $_
        Restore-TaC9AutoUpdatePause $result
        throw $failure
    }
}

function Restore-TaC9AutoUpdatePause {
    param([object]$PauseResult)
    if (!$PauseResult -or !$PauseResult.OwnsPause) { return }
    $statePath = Join-Path (Get-TaC9AutoDataRoot) 'update-pause.json'
    if ([IO.Path]::GetFullPath([string]$PauseResult.StatePath) -ne [IO.Path]::GetFullPath($statePath)) { throw 'Unrecognized update recovery location.' }
    if (!(Test-Path -LiteralPath $statePath -PathType Leaf)) { return }
    $saved = Get-Content -LiteralPath $statePath -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
    $path = 'HKLM:\SOFTWARE\Microsoft\WindowsUpdate\UX\Settings'
    $names = @(Get-TaC9UpdatePauseNames)
    if (!$saved.OwnsPause -or $saved.Path -ne $path -or @($saved.Previous).Count -ne $names.Count -or
        @($saved.Previous.Name | Select-Object -Unique).Count -ne $names.Count -or
        @($saved.Previous | Where-Object { $_.Name -notin $names }).Count) { throw 'Invalid Windows Update recovery record; no registry data was restored.' }
    foreach ($entry in $saved.Previous) {
        if ($entry.Exists) {
            $kind = if ($entry.Kind) { [string]$entry.Kind } else { 'String' }
            New-ItemProperty -Path $path -Name $entry.Name -Value $entry.Value -PropertyType $kind -Force -ErrorAction Stop | Out-Null
            $actual = Get-ItemPropertyValue -LiteralPath $path -Name $entry.Name -ErrorAction Stop
            if (($actual | ConvertTo-Json -Compress) -ne ($entry.Value | ConvertTo-Json -Compress)) { throw 'Windows Update restoration could not be verified.' }
        } else {
            $key = Get-Item -LiteralPath $path -ErrorAction SilentlyContinue
            if ($key -and $key.GetValueNames() -contains $entry.Name) { Remove-ItemProperty -LiteralPath $path -Name $entry.Name -Force -ErrorAction Stop }
        }
    }
    Remove-Item -LiteralPath $statePath -Force -ErrorAction Stop
    $script:TaC9ActivePause = $null
    Write-TaC9AutoLog 'Restored the original Windows Update pause state.'
}
