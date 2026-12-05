function Restore-TaC9GpuCompanionInstallers {
    param([Parameter(Mandatory)][string]$BackupPath)
    Assert-TaC9GpuRollbackReady
    $root=Split-Path ([IO.Path]::GetFullPath($BackupPath)) -Parent
    $lock=[IO.File]::Open((Join-Path $root 'capture.lock'),[IO.FileMode]::OpenOrCreate,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)
    try { Invoke-TaC9GpuCompanionRestoreCore -BackupPath $BackupPath } finally { $lock.Dispose() }
}

function Invoke-TaC9GpuCompanionRestoreCore {
    param([Parameter(Mandatory)][string]$BackupPath)
    Assert-TaC9GpuRollbackReady
    $ErrorActionPreference='Stop'
    $integrity=Test-TaC9GpuBackupIntegrity $BackupPath
    if (-not $integrity.valid) { throw $integrity.reason }
    $payload=Join-Path $BackupPath 'payload'
    $inventory=Get-Content -LiteralPath (Join-Path $payload 'inventory.json') -Raw | ConvertFrom-Json
    $resources=Join-Path $payload 'recovery-resources'
    Assert-TaC9NvidiaInstallerSignature (Join-Path $resources 'original-driver.exe')
    $expanded=Join-Path $resources 'expanded'
    # Content/version matching was recorded before DDU. Do not compare to the
    # old live DriverStore path here: it may no longer exist after cleanup.
    $metadata=Get-Content -LiteralPath (Join-Path $resources 'resources.json') -Raw | ConvertFrom-Json
    if (-not $metadata.companionResourcesMatched) { throw 'The original companion installers were not verified.' }
    $selected=[Collections.Generic.List[string]]::new()
    foreach ($component in $metadata.components) {
        switch ($component.component) {
            'Display.Driver' { if (-not $selected.Contains('Display.Driver')) { $selected.Add('Display.Driver') } }
            'PhysX' { if (-not $selected.Contains('Display.PhysX')) { $selected.Add('Display.PhysX') } }
            'NVI2' { } # The selected NVIDIA installer supplies its own core.
            default { throw 'This companion installer is not supported for restoration.' }
        }
    }
    if (-not $selected.Contains('Display.Driver')) { throw 'The original graphics installer component is missing.' }
    $journal=[ordered]@{schemaVersion=1;stage='RestoringCompanionInstallers';startedUtc=[datetime]::UtcNow.ToString('o');rebootRequired=$false;verified=$false}
    $journalPath=Join-Path $BackupPath 'companion-restore.json'
    Write-TaC9GpuBackupJson $journalPath $journal
    $start=[Diagnostics.ProcessStartInfo]::new()
    $start.FileName=Join-Path $expanded 'setup.exe'
    $start.WorkingDirectory=$expanded
    $start.Arguments='-s -n '+($selected -join ' ')
    $start.UseShellExecute=$false;$start.CreateNoWindow=$true;$start.WindowStyle='Hidden'
    $process=[Diagnostics.Process]::new();$process.StartInfo=$start
    try {
        if (-not $process.Start()) { throw 'The original NVIDIA installer could not start.' }
        $journal.processId=$process.Id
        Write-TaC9GpuBackupJson $journalPath $journal
        if (-not $process.WaitForExit(1800000)) {
            # Never kill a driver installer midway through a system change.
            $journal.stage='InstallerStillRunning'
            Write-TaC9GpuBackupJson $journalPath $journal
            throw 'The original NVIDIA installer is still running. Recovery must wait for that process to finish.'
        }
        if ($process.ExitCode -notin @(0,1)) { throw "The original NVIDIA installer failed with exit code $($process.ExitCode)." }
        $journal.rebootRequired=$process.ExitCode -eq 1
    } finally { $process.Dispose() }
    foreach ($app in $metadata.storeApps) {
        if ($app.name -ne 'NVIDIACorp.NVIDIAControlPanel' -or $app.file -notmatch '^Display\.Driver\\NVCPL\\[a-fA-F0-9]+\.appx$') { throw 'The saved app package is unsupported.' }
        $current=@(Get-AppxPackage -Name $app.name -ErrorAction Stop)
        if ($current.Count -eq 1 -and [string]$current[0].Version -eq $app.version) { continue }
        $package=Join-Path $expanded $app.file
        if ((Get-AuthenticodeSignature -LiteralPath $package).Status -ne 'Valid') { throw 'The original Control Panel package signature is invalid.' }
        Add-AppxPackage -Path $package -ForceUpdateFromAnyVersion -ErrorAction Stop
        $current=@(Get-AppxPackage -Name $app.name -ErrorAction Stop)
        if ($current.Count -ne 1 -or [string]$current[0].Version -ne $app.version) { throw 'The original Control Panel version was not restored.' }
    }
    # Verify every previously installed NVIDIA program, not just the exit code.
    $currentInventory=Get-TaC9GpuBackupInventory
    $expected=@($inventory.programs | Sort-Object name | Select-Object name,version)
    $actual=@($currentInventory.programs | Sort-Object name | Select-Object name,version)
    if ((ConvertTo-Json -InputObject $expected -Compress) -cne (ConvertTo-Json -InputObject $actual -Compress)) { throw 'The NVIDIA application inventory differs from the original setup.' }
    $journal.stage='CompanionInstallersVerified';$journal.verified=$true
    Write-TaC9GpuBackupJson $journalPath $journal
    [pscustomobject]@{companionInstallersRestored=$true;rebootRequired=$journal.rebootRequired;applicationDataRestored=$false;verified=$true}
}
