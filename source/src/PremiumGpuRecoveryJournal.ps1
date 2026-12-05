function Get-TaC9GpuRecoveryHostIdentity {
    [pscustomobject]@{
        machineGuid=[string](Get-ItemPropertyValue -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Cryptography' -Name MachineGuid -ErrorAction Stop)
        userSid=[Security.Principal.WindowsIdentity]::GetCurrent().User.Value
        bootUtc=(Get-CimInstance Win32_OperatingSystem -ErrorAction Stop).LastBootUpTime.ToUniversalTime().ToString('o')
    }
}

function Assert-TaC9GpuRecoveryOwner {
    param([Parameter(Mandatory)][string]$BackupPath)
    $saved=Get-Content -LiteralPath (Join-Path $BackupPath 'payload\inventory.json') -Raw -ErrorAction Stop | ConvertFrom-Json
    $identity=Get-TaC9GpuRecoveryHostIdentity
    if (-not $saved.identity.machineGuid -or -not $saved.identity.userSid -or $saved.identity.machineGuid -ine $identity.machineGuid -or $saved.identity.userSid -cne $identity.userSid) {
        throw 'This GPU backup belongs to a different Windows installation or user account.'
    }
    $identity
}

function Get-TaC9GpuRecoveryTransitions {
    @{
        Prepared=@('Cleaning','Installing','RestoringCompanions','PreparingRollback','CancelledBeforeChanges')
        PreparingRollback=@('Cleaning','CancelledBeforeChanges','NeedsAttention')
        Cleaning=@('Installing','PreparingRollback','CancelledBeforeChanges','NeedsAttention')
        Installing=@('AwaitingInstallRestart','VerifyingInstall','PreparingRollback','NeedsAttention')
        AwaitingInstallRestart=@('VerifyingInstall','NeedsAttention')
        VerifyingInstall=@('Completed','RestoringCompanions','PreparingRollback','NeedsAttention')
        RestoringCompanions=@('AwaitingCompanionRestart','RestoringDriver','NeedsAttention')
        AwaitingCompanionRestart=@('RestoringDriver','NeedsAttention')
        RestoringDriver=@('AwaitingDriverRestart','StoppingServices','NeedsAttention')
        AwaitingDriverRestart=@('StoppingServices','NeedsAttention')
        StoppingServices=@('RestoringFolders','NeedsAttention')
        RestoringFolders=@('RestoringRegistry','NeedsAttention')
        RestoringRegistry=@('RestoringProfiles','NeedsAttention')
        RestoringProfiles=@('RestoringDisplays','NeedsAttention')
        RestoringDisplays=@('RestoringServices','NeedsAttention')
        RestoringServices=@('VerifyingRestore','NeedsAttention')
        VerifyingRestore=@('AwaitingRestoreRestart','Completed','NeedsAttention')
        AwaitingRestoreRestart=@('VerifyingRestore','NeedsAttention')
        NeedsAttention=@()
        Completed=@('RestoringCompanions','PreparingRollback')
        CancelledBeforeChanges=@('PreparingRollback')
    }
}

function Get-TaC9GpuRecoveryOperation {
    param([Parameter(Mandatory)][string]$BackupPath)
    $identity=Assert-TaC9GpuRecoveryOwner $BackupPath
    $path=Join-Path $BackupPath 'recovery-operation.json'
    if (-not (Test-Path -LiteralPath $path)) { return $null }
    $state=Get-Content -LiteralPath $path -Raw -ErrorAction Stop | ConvertFrom-Json
    $transitions=Get-TaC9GpuRecoveryTransitions
    if ($state.schemaVersion -ne 1 -or $state.operationId -notmatch '^[a-f0-9]{32}$' -or $state.backupId -cne (Split-Path $BackupPath -Leaf) -or -not $transitions.ContainsKey([string]$state.stage) -or $state.revision -lt 1) { throw 'The GPU operation record is invalid. Its backup has been preserved.' }
    if ($state.machineGuid -ine $identity.machineGuid -or $state.userSid -cne $identity.userSid) { throw 'The GPU operation belongs to another Windows installation or user.' }
    $state
}

function New-TaC9GpuRecoveryOperation {
    param([Parameter(Mandatory)][string]$BackupPath)
    Assert-TaC9GpuRollbackReady
    $root=Split-Path ([IO.Path]::GetFullPath($BackupPath)) -Parent
    $lock=[IO.File]::Open((Join-Path $root 'capture.lock'),[IO.FileMode]::OpenOrCreate,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)
    try {
        $integrity=Test-TaC9GpuBackupIntegrity $BackupPath
        if (-not $integrity.valid) { throw $integrity.reason }
        $identity=Assert-TaC9GpuRecoveryOwner $BackupPath
        if (Test-Path -LiteralPath (Join-Path $BackupPath 'recovery-operation.json')) { throw 'This backup already has an operation record; resume it instead of starting over.' }
        $state=[pscustomobject]@{schemaVersion=1;operationId=[guid]::NewGuid().ToString('N');backupId=(Split-Path $BackupPath -Leaf);machineGuid=$identity.machineGuid;userSid=$identity.userSid;revision=1;stage='Prepared';bootUtc=$identity.bootUtc;updatedUtc=[datetime]::UtcNow.ToString('o');previousStage=$null;detail=$null}
        Write-TaC9GpuBackupJson (Join-Path $BackupPath 'recovery-operation.json') $state
        $state
    } finally { $lock.Dispose() }
}

function Set-TaC9GpuRecoveryStage {
    param([Parameter(Mandatory)][string]$BackupPath,[Parameter(Mandatory)][string]$OperationId,[Parameter(Mandatory)][int]$ExpectedRevision,[Parameter(Mandatory)][string]$Stage,[string]$Detail)
    Assert-TaC9GpuRollbackReady
    $root=Split-Path ([IO.Path]::GetFullPath($BackupPath)) -Parent
    $lock=[IO.File]::Open((Join-Path $root 'capture.lock'),[IO.FileMode]::OpenOrCreate,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)
    try {
        $state=Get-TaC9GpuRecoveryOperation $BackupPath
        if (-not $state -or $state.operationId -cne $OperationId -or $state.revision -ne $ExpectedRevision) { throw 'The GPU operation changed. Reload its saved state before continuing.' }
        $transitions=Get-TaC9GpuRecoveryTransitions
        if ($Stage -notin $transitions[[string]$state.stage]) { throw 'This GPU recovery step is out of order.' }
        $identity=Get-TaC9GpuRecoveryHostIdentity
        if($Stage -eq 'PreparingRollback' -and $state.stage -in @('Cleaning','Installing') -and $state.bootUtc -eq $identity.bootUtc) {throw 'Restart Windows before recovering an interrupted GPU cleanup or installation.'}
        if ($state.stage -like 'Awaiting*Restart' -and $Stage -ne 'NeedsAttention' -and $state.bootUtc -eq $identity.bootUtc) { throw 'Restart Windows before continuing this GPU recovery step.' }
        $state.previousStage=$state.stage;$state.stage=$Stage;$state.revision++
        $state.bootUtc=$identity.bootUtc;$state.updatedUtc=[datetime]::UtcNow.ToString('o');$state.detail=$Detail
        Write-TaC9GpuBackupJson (Join-Path $BackupPath 'recovery-operation.json') $state
        $state
    } finally { $lock.Dispose() }
}
