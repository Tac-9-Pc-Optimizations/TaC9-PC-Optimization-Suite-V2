function ConvertTo-TaC9GpuDisplayRecords {
    param([Parameter(Mandatory)]$Records)
    Initialize-TaC9NvidiaDisplayTuner
    foreach ($record in $Records) {
        $state=New-Object 'TaC9.Gpu.NvidiaDisplayTuner+RecoveryDisplayState'
        foreach ($name in @('DeviceName','MonitorInterface','DisplayId','NvidiaLuid','SourceGroup','WindowsMode','OutputColor','SourceMode','TargetMode','DigitalVibrance','Hue','GammaRegistry','OutputMode')) {
            if (-not $record.PSObject.Properties[$name]) { throw "The saved monitor record is missing $name." }
            $state.$name=$record.$name
        }
        $state
    }
}

function Get-TaC9GpuDisplayFingerprint {
    param([Parameter(Mandatory)]$Records)
    $normalized=@(foreach ($record in @($Records | Sort-Object MonitorInterface)) {
        $mode=[byte[]]$record.WindowsMode.Clone()
        # DISPLAY1/DISPLAY2 may be renamed on reinstallation. Monitor identity
        # is checked separately; the rest of DEVMODE must still match exactly.
        for ($index=0;$index -lt 64;$index++) { $mode[$index]=0 }
        [pscustomobject]@{
            monitor=$record.MonitorInterface.ToLowerInvariant()
            windowsMode=[Convert]::ToBase64String($mode)
            outputColor=[Convert]::ToBase64String($record.OutputColor)
            sourceMode=[Convert]::ToBase64String($record.SourceMode)
            targetMode=[Convert]::ToBase64String($record.TargetMode)
            vibrance=$record.DigitalVibrance;hue=$record.Hue;gamma=@($record.GammaRegistry);outputMode=$record.OutputMode
        }
    })
    ConvertTo-Json -InputObject $normalized -Depth 5 -Compress
}

function Restore-TaC9GpuDisplays {
    param([Parameter(Mandatory)][string]$BackupPath)
    Assert-TaC9GpuRollbackReady
    $ErrorActionPreference='Stop'
    $root=Split-Path ([IO.Path]::GetFullPath($BackupPath)) -Parent
    $lock=[IO.File]::Open((Join-Path $root 'capture.lock'),[IO.FileMode]::OpenOrCreate,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)
    try {
        $emergency=Join-Path $BackupPath 'display-before-restore.json'
        if (Test-Path -LiteralPath $emergency) { throw 'An unfinished monitor restore must be recovered before trying again.' }
        $integrity=Test-TaC9GpuBackupIntegrity $BackupPath
        if (-not $integrity.valid) { throw $integrity.reason }
        $saved=Get-Content -LiteralPath (Join-Path $BackupPath 'payload\display-state\native-display-state.json') -Raw | ConvertFrom-Json
        if ($saved.schemaVersion -ne 1) { throw 'Unsupported display recovery format.' }
        $records=@(ConvertTo-TaC9GpuDisplayRecords $saved.displays)
        [TaC9.Gpu.NvidiaDisplayTuner]::ValidateRecoveryState($records)
        $before=[TaC9.Gpu.NvidiaDisplayTuner]::CaptureRecoveryState()
        [TaC9.Gpu.NvidiaDisplayTuner]::ValidateRecoveryState($before)
        Write-TaC9GpuBackupJson $emergency ([pscustomobject]@{schemaVersion=1;displays=@($before)})
        try {
            [TaC9.Gpu.NvidiaDisplayTuner]::RestoreRecoveryState($records)
            $after=[TaC9.Gpu.NvidiaDisplayTuner]::CaptureRecoveryState()
            if ((Get-TaC9GpuDisplayFingerprint $records) -cne (Get-TaC9GpuDisplayFingerprint $after)) { throw 'The monitor settings did not match after restoration.' }
        } catch {
            $failure=$_.Exception.Message
            try {
                [TaC9.Gpu.NvidiaDisplayTuner]::RestoreRecoveryState($before)
                $after=[TaC9.Gpu.NvidiaDisplayTuner]::CaptureRecoveryState()
                if ((Get-TaC9GpuDisplayFingerprint $before) -cne (Get-TaC9GpuDisplayFingerprint $after)) { throw 'The immediate previous display settings could not be verified.' }
            } catch { throw "Display recovery needs attention. $failure The previous settings remain saved at $emergency. $($_.Exception.Message)" }
            Remove-Item -LiteralPath $emergency -Force
            throw "Display restore failed; the immediate previous settings were recovered. $failure"
        }
        Remove-Item -LiteralPath $emergency -Force
        [pscustomobject]@{displaySettingsRestored=$true;verified=$true;fullGpuRestore=$false}
    } finally { $lock.Dispose() }
}

function Undo-TaC9GpuDisplays {
    param([Parameter(Mandatory)][string]$BackupPath)
    Assert-TaC9GpuRollbackReady
    $ErrorActionPreference='Stop'
    $root=Split-Path ([IO.Path]::GetFullPath($BackupPath)) -Parent
    $lock=[IO.File]::Open((Join-Path $root 'capture.lock'),[IO.FileMode]::OpenOrCreate,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)
    try {
        $null=Assert-TaC9GpuRecoveryOwner $BackupPath
        $path=Join-Path $BackupPath 'display-before-restore.json'
        $saved=Get-Content -LiteralPath $path -Raw -ErrorAction Stop | ConvertFrom-Json
        if ($saved.schemaVersion -ne 1) { throw 'Unsupported previous monitor snapshot.' }
        $records=@(ConvertTo-TaC9GpuDisplayRecords $saved.displays)
        [TaC9.Gpu.NvidiaDisplayTuner]::ValidateRecoveryState($records)
        [TaC9.Gpu.NvidiaDisplayTuner]::RestoreRecoveryState($records)
        $after=@([TaC9.Gpu.NvidiaDisplayTuner]::CaptureRecoveryState())
        if ((Get-TaC9GpuDisplayFingerprint $records) -cne (Get-TaC9GpuDisplayFingerprint $after)) { throw 'Previous monitor settings did not verify; the recovery snapshot was preserved.' }
        Remove-Item -LiteralPath $path -Force -ErrorAction Stop
        [pscustomobject]@{previousDisplaysRestored=$true;verified=$true}
    } finally { $lock.Dispose() }
}
