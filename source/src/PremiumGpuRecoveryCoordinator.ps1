function Assert-TaC9OriginalGpuDriverActive {
    param([Parameter(Mandatory)][string]$BackupPath)
    $plan=Get-TaC9GpuDriverRestorePlan $BackupPath
    $current=Get-TaC9GpuBackupInventory
    foreach ($device in $plan.devices) {
        $bound=@($current.devices | Where-Object DeviceID -EQ $device.deviceId)
        if ($bound.Count -ne 1 -or $bound[0].DriverVersion -ne $device.version) { throw 'The original GPU driver has not become active.' }
        $package=@($current.driverPackages | Where-Object Driver -EQ $bound[0].InfName)
        if ($package.Count -ne 1 -or (Get-FileHash -LiteralPath $package[0].OriginalFileName -Algorithm SHA256).Hash -cne $device.infSha256) { throw 'The active driver does not match the original customized package.' }
    }
}

function Test-TaC9GpuRestoredSetup {
    param([Parameter(Mandatory)][string]$BackupPath,[Parameter(Mandatory)][string]$NpiExecutable)
    $ErrorActionPreference='Stop'
    $null=Assert-TaC9GpuRecoveryOwner $BackupPath
    $integrity=Test-TaC9GpuBackupIntegrity $BackupPath
    if (-not $integrity.valid) { throw $integrity.reason }
    Assert-TaC9OriginalGpuDriverActive $BackupPath
    $saved=Get-Content -LiteralPath (Join-Path $BackupPath 'payload\inventory.json') -Raw | ConvertFrom-Json
    $current=Get-TaC9GpuBackupInventory
    foreach ($property in @('programs','storeApps','services')) {
        $expected=switch ($property) {
            programs { @($saved.programs | Sort-Object name | Select-Object name,version) }
            storeApps { @($saved.storeApps | Sort-Object Name | Select-Object Name,Version,PackageFullName) }
            services { @($saved.services | Sort-Object name) }
        }
        $actual=switch ($property) {
            programs { @($current.programs | Sort-Object name | Select-Object name,version) }
            storeApps { @($current.storeApps | Sort-Object Name | Select-Object Name,Version,PackageFullName) }
            services { @($current.services | Sort-Object name) }
        }
        if ((ConvertTo-Json -InputObject @($expected) -Depth 8 -Compress) -cne (ConvertTo-Json -InputObject @($actual) -Depth 8 -Compress)) { throw "The restored NVIDIA $property do not match the backup." }
    }
    $profile=Join-Path $BackupPath ('verify-profile-'+[guid]::NewGuid().ToString('N')+'.nvapi')
    try {
        Export-TaC9GpuBackupProfiles -NpiExecutable $NpiExecutable -Destination $profile -TextDestination ($profile+'.txt')
        if ((Get-TaC9GpuProfileContentFingerprint ($profile+'.txt')) -cne (Get-TaC9GpuProfileContentFingerprint (Join-Path $BackupPath 'payload\profiles.txt'))) { throw 'The restored profile contents do not match the backup.' }
    } finally { foreach ($file in @($profile,($profile+'.txt'))) { if (Test-Path -LiteralPath $file) { Remove-Item -LiteralPath $file -Force -ErrorAction Stop } } }
    $display=Get-Content -LiteralPath (Join-Path $BackupPath 'payload\display-state\native-display-state.json') -Raw | ConvertFrom-Json
    $records=@(ConvertTo-TaC9GpuDisplayRecords $display.displays)
    $actual=@([TaC9.Gpu.NvidiaDisplayTuner]::CaptureRecoveryState())
    if ((Get-TaC9GpuDisplayFingerprint $records) -cne (Get-TaC9GpuDisplayFingerprint $actual)) { throw 'The restored monitor settings do not match the backup.' }
    [pscustomobject]@{verified=$true;driver=$true;programs=$true;services=$true;profiles=$true;displays=$true}
}

function Invoke-TaC9GpuRecoveryStep {
    param([Parameter(Mandatory)][string]$Stage,[Parameter(Mandatory)][string]$BackupPath,[Parameter(Mandatory)][string]$NpiExecutable)
    Assert-TaC9GpuRollbackReady
    $null=Assert-TaC9GpuRecoveryOwner $BackupPath
    switch ($Stage) {
        RestoringCompanions { Restore-TaC9GpuCompanionInstallers $BackupPath }
        RestoringDriver { Restore-TaC9OriginalGpuDrivers $BackupPath }
        StoppingServices { Assert-TaC9OriginalGpuDriverActive $BackupPath;Stop-TaC9GpuRecoveryServices $BackupPath }
        RestoringFolders {
            $null=Restore-TaC9GpuApplicationFolders $BackupPath
            Complete-TaC9GpuApplicationFolders $BackupPath
            [pscustomobject]@{verified=$true}
        }
        RestoringRegistry {
            $result=Restore-TaC9GpuRegistrySettings $BackupPath
            # Live testing showed profile verification waits on the container.
            # Restart it only after all saved folders and registry values land.
            $null=Restore-TaC9GpuServiceState $BackupPath
            $result
        }
        RestoringProfiles { Restore-TaC9GpuProfiles -BackupPath $BackupPath -NpiExecutable $NpiExecutable }
        RestoringDisplays { Restore-TaC9GpuDisplays $BackupPath }
        RestoringServices {
            $result=Restore-TaC9GpuServiceState $BackupPath
            if (-not $result.verified) { throw 'NVIDIA service restoration was not verified.' }
            Remove-Item -LiteralPath (Join-Path $BackupPath 'services-before-stop.json') -Force -ErrorAction Stop
            $result
        }
        VerifyingRestore { Test-TaC9GpuRestoredSetup -BackupPath $BackupPath -NpiExecutable $NpiExecutable }
        default { throw 'Unsupported GPU recovery step.' }
    }
}

function Restore-TaC9GpuSetup {
    param([Parameter(Mandatory)][string]$BackupPath,[Parameter(Mandatory)][string]$NpiExecutable)
    Assert-TaC9GpuRollbackReady
    $ErrorActionPreference='Stop'
    $null=Assert-TaC9GpuRecoveryOwner $BackupPath
    $root=Split-Path ([IO.Path]::GetFullPath($BackupPath)) -Parent
    # Separate from the per-component capture lock to avoid nested acquisition.
    $controller=[IO.File]::Open((Join-Path $root 'recovery.lock'),[IO.FileMode]::OpenOrCreate,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)
    try {
        $state=Get-TaC9GpuRecoveryOperation $BackupPath
        if (-not $state) { $state=New-TaC9GpuRecoveryOperation $BackupPath }
        $stages=@('RestoringCompanions','RestoringDriver','StoppingServices','RestoringFolders','RestoringRegistry','RestoringProfiles','RestoringDisplays','RestoringServices','VerifyingRestore')
        $restartStages=@{RestoringCompanions='AwaitingCompanionRestart';RestoringDriver='AwaitingDriverRestart'}
        $receiptPath=Join-Path $BackupPath 'recovery-step-results.json'
        $receipts=[pscustomobject]@{schemaVersion=1;operationId=$state.operationId;steps=@()}
        if (Test-Path -LiteralPath $receiptPath) {
            $receipts=Get-Content -LiteralPath $receiptPath -Raw | ConvertFrom-Json
            if ($receipts.schemaVersion -ne 1 -or $receipts.operationId -cne $state.operationId -or @($receipts.steps | Group-Object stage | Where-Object Count -GT 1).Count) { throw 'Invalid GPU recovery step receipts.' }
        }
        if ($state.stage -eq 'Completed') {
            if (@($receipts.steps | Where-Object stage -EQ 'VerifyingRestore').Count) {
                $null=Test-TaC9GpuRestoredSetup -BackupPath $BackupPath -NpiExecutable $NpiExecutable
                return [pscustomobject]@{restored=$true;verified=$true;rebootRequired=$false}
            }
        }
        $index=0
        if ($state.stage -in @('Prepared','VerifyingInstall','Completed')) { $index=0 }
        elseif ($state.stage -in @('AwaitingCompanionRestart','AwaitingDriverRestart')) {
            $previous=if ($state.stage -eq 'AwaitingCompanionRestart') { 'RestoringCompanions' } else { 'RestoringDriver' }
            $receipt=@($receipts.steps | Where-Object stage -EQ $previous)
            if ($receipt.Count -ne 1 -or -not $receipt[0].result.rebootRequired -or $receipt[0].revision -ne ($state.revision-1)) { throw 'The installer restart checkpoint has no matching completion receipt.' }
            $index=if ($state.stage -eq 'AwaitingCompanionRestart') { 1 } else { 2 }
            # Set-stage below requires a different Windows boot identifier.
        } elseif ($state.stage -in $stages) {
            $receipt=@($receipts.steps | Where-Object stage -EQ $state.stage)
            if ($receipt.Count -ne 1 -or $receipt[0].revision -ne $state.revision) { throw 'GPU recovery was interrupted inside a step. Its original backup and recovery records were preserved; resolve that step before continuing.' }
            if ($receipt[0].result.rebootRequired) {
                $state=Set-TaC9GpuRecoveryStage $BackupPath $state.operationId $state.revision $restartStages[$state.stage]
                return [pscustomobject]@{restored=$false;verified=$false;rebootRequired=$true;stage=$state.stage}
            }
            $index=[array]::IndexOf($stages,[string]$state.stage)+1
        } else { throw 'The saved GPU operation is not at a supported recovery checkpoint.' }
        for (; $index -lt $stages.Count; $index++) {
            $state=Set-TaC9GpuRecoveryStage $BackupPath $state.operationId $state.revision $stages[$index]
            $result=Invoke-TaC9GpuRecoveryStep -Stage $state.stage -BackupPath $BackupPath -NpiExecutable $NpiExecutable
            if (-not $result -or (-not $result.verified -and -not $result.rebootRequired -and -not $result.servicesStopped)) { throw 'A GPU recovery step did not report verified completion.' }
            $receipts.steps+=@([pscustomobject]@{stage=$state.stage;revision=$state.revision;completedUtc=[datetime]::UtcNow.ToString('o');result=$result})
            Write-TaC9GpuBackupJson $receiptPath $receipts
            if ($result.rebootRequired) {
                $state=Set-TaC9GpuRecoveryStage $BackupPath $state.operationId $state.revision $restartStages[$state.stage]
                return [pscustomobject]@{restored=$false;verified=$false;rebootRequired=$true;stage=$state.stage}
            }
        }
        $state=Set-TaC9GpuRecoveryStage $BackupPath $state.operationId $state.revision Completed
        [pscustomobject]@{restored=$true;verified=$true;rebootRequired=$false;operationId=$state.operationId}
    } finally { $controller.Dispose() }
}
