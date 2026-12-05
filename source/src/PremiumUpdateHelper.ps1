param(
    [Parameter(Mandatory = $true)][string]$Target,
    [Parameter(Mandatory = $true)][string]$Package,
    [Parameter(Mandatory = $true)][string]$ExpectedHash,
    [int]$ParentPid = 0,
    [int]$OuterPid = 0,
    [string]$TargetVersion = ''
)

$ErrorActionPreference = 'Stop'

function Get-TaC9Hash {
    param([string]$Path)
    $stream = $null
    $sha = $null
    try {
        $stream = [IO.File]::Open($Path, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::Read)
        $sha = [Security.Cryptography.SHA256]::Create()
        return [BitConverter]::ToString($sha.ComputeHash($stream)).Replace('-', '')
    } finally {
        try { if ($null -ne $sha) { $sha.Dispose() } }
        finally { if ($null -ne $stream) { $stream.Dispose() } }
    }
}

function Wait-TaC9Process {
    param([int]$Id, [int]$Seconds = 90)
    if ($Id -le 0 -or $Id -eq $PID) { return }
    $process = Get-Process -Id $Id -ErrorAction SilentlyContinue
    if ($null -eq $process) { return }
    try {
        if (-not $process.WaitForExit($Seconds * 1000)) {
            throw 'The Suite is still closing. Close the Suite, then open it again to retry this update.'
        }
    } finally { $process.Dispose() }
}

function Move-TaC9WithRetry {
    param([string]$Source, [string]$Destination, [int]$Attempts = 60)
    for ($attempt = 1; $attempt -le $Attempts; $attempt++) {
        try {
            # Never overwrite a recovery file left by another update attempt.
            [IO.File]::Move($Source, $Destination)
            return
        } catch {
            if ($attempt -eq $Attempts -or [IO.File]::Exists($Destination)) { throw }
            Start-Sleep -Milliseconds 500
        }
    }
}

function Write-TaC9UpdateInstallReceipt {
    param([System.Collections.IDictionary]$Receipt, [string]$Path)
    $Receipt.updatedUtc = [DateTime]::UtcNow.ToString('o')
    $temporary = $null
    try {
        $folder = [IO.Path]::GetDirectoryName($Path)
        [void][IO.Directory]::CreateDirectory($folder)
        $temporary = Join-Path $folder ('LastUpdateInstall.' + [guid]::NewGuid().ToString('N') + '.tmp')
        [IO.File]::WriteAllText($temporary, ($Receipt | ConvertTo-Json -Depth 5), (New-Object Text.UTF8Encoding($false)))
        if ([IO.File]::Exists($Path)) { [IO.File]::Replace($temporary, $Path, [NullString]::Value) }
        else { [IO.File]::Move($temporary, $Path) }
    } catch {
        # A diagnostic write must never stop a verified update or its relaunch.
    } finally {
        try { if ($temporary -and [IO.File]::Exists($temporary)) { [IO.File]::Delete($temporary) } } catch {}
    }
}

function Test-TaC9InstalledUpdate {
    param([string]$Path)
    $verification = Start-Process -FilePath $Path -ArgumentList '--verify' -WindowStyle Hidden -PassThru -Wait
    if ($verification.ExitCode -ne 0) { throw 'The installed update failed its internal package verification.' }
}

function Start-TaC9InstalledSuite {
    param([string]$Path)
    # This launches the interactive Suite after the hidden helper has finished installing it.
    Start-Process -FilePath $Path -WorkingDirectory ([IO.Path]::GetDirectoryName($Path)) -ErrorAction Stop | Out-Null
}

function Invoke-TaC9UpdateInstall {
    param(
        [string]$Target, [string]$Package, [string]$ExpectedHash,
        [int]$ParentPid = 0, [int]$OuterPid = 0, [string]$TargetVersion = '',
        [string]$UpdateRoot = (Join-Path $env:ProgramData 'TaC9\V3\Update'),
        [string]$ReceiptPath = (Join-Path $env:LOCALAPPDATA 'TaC9\Logs\LastUpdateInstall.json')
    )
    $ErrorActionPreference = 'Stop'
    $runId = [guid]::NewGuid().ToString('N')
    $receipt = [ordered]@{
        schema = 1; id = $runId; startedUtc = [DateTime]::UtcNow.ToString('o'); updatedUtc = ''; finishedUtc = ''
        target = $Target; targetVersion = $TargetVersion; previousVersion = ''; outcome = 'starting'; error = ''
        rollbackError = ''; recoveryPath = ''; relaunchStarted = $false
    }
    $lock = $null
    $next = $null
    $old = $null
    $rollbackPending = $null
    $originalHash = ''
    $targetMoved = $false
    $installed = $false
    $exitCode = 1
    try {
        $Target = [IO.Path]::GetFullPath($Target)
        $Package = [IO.Path]::GetFullPath($Package)
        $receipt.target = $Target
        if ($Target.Equals($Package, [StringComparison]::OrdinalIgnoreCase)) { throw 'The installed app and staged update must be separate files.' }
        if ($ExpectedHash -notmatch '^[a-fA-F0-9]{64}$') { throw 'The update checksum is invalid.' }
        $ExpectedHash = $ExpectedHash.ToUpperInvariant()
        if (-not [IO.File]::Exists($Target)) { throw "Installed package is missing: $Target" }
        if (-not [IO.File]::Exists($Package)) { throw "Staged update is missing: $Package" }
        if ((Get-TaC9Hash $Package) -ne $ExpectedHash) { throw 'Staged update hash changed before installation.' }
        $receipt.previousVersion = [Diagnostics.FileVersionInfo]::GetVersionInfo($Target).FileVersion
        $packageVersion = [Diagnostics.FileVersionInfo]::GetVersionInfo($Package).FileVersion
        if (-not $TargetVersion) { $receipt.targetVersion = $packageVersion }
        elseif ($packageVersion -and ([version]$TargetVersion -ne [version]$packageVersion)) { throw 'The staged app version does not match the verified update offer.' }
        if ($packageVersion -and $receipt.previousVersion -and ([version]$packageVersion -lt [version]$receipt.previousVersion)) { throw 'This update is older than the installed app.' }
        # Keep the zero-byte lock file; deleting it after release would race another helper.
        $lock = [IO.File]::Open(($Target + '.tac9-update.lock'), [IO.FileMode]::OpenOrCreate, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None)
        $receipt.outcome = 'waiting-for-app'
        Write-TaC9UpdateInstallReceipt -Receipt $receipt -Path $ReceiptPath
        Wait-TaC9Process -Id $ParentPid
        if ($OuterPid -ne $ParentPid) { Wait-TaC9Process -Id $OuterPid }

        $rollbackRoot = Join-Path $UpdateRoot 'Rollback'
        [void][IO.Directory]::CreateDirectory($rollbackRoot)
        $rollback = Join-Path $rollbackRoot 'TaC9-previous.exe'
        $rollbackPending = Join-Path $rollbackRoot ('TaC9-previous-' + $runId + '.pending.exe')
        $next = $Target + '.tac9-' + $runId + '.new'
        $old = $Target + '.tac9-' + $runId + '.old'
        $originalHash = Get-TaC9Hash $Target
        [IO.File]::Copy($Package, $next, $false)
        if ((Get-TaC9Hash $next) -ne $ExpectedHash) { throw 'The verified package changed while staging beside the installed app.' }
        [IO.File]::Copy($Target, $rollbackPending, $false)
        if ((Get-TaC9Hash $rollbackPending) -ne $originalHash) { throw 'The previous app could not be backed up reliably.' }
        $receipt.outcome = 'installing'
        $receipt.recoveryPath = $rollbackPending
        Write-TaC9UpdateInstallReceipt -Receipt $receipt -Path $ReceiptPath

        Move-TaC9WithRetry -Source $Target -Destination $old
        $targetMoved = $true
        Move-TaC9WithRetry -Source $next -Destination $Target
        if ((Get-TaC9Hash $Target) -ne $ExpectedHash) { throw 'The installed update checksum does not match the verified download.' }
        Test-TaC9InstalledUpdate -Path $Target
        # Only replace the previous successful rollback copy after the new app verifies.
        if ([IO.File]::Exists($rollback)) { [IO.File]::Replace($rollbackPending, $rollback, [NullString]::Value) }
        else { [IO.File]::Move($rollbackPending, $rollback) }
        $receipt.recoveryPath = $rollback
        $installed = $true
        $receipt.outcome = 'installed-awaiting-relaunch'
        Write-TaC9UpdateInstallReceipt -Receipt $receipt -Path $ReceiptPath
        # These are this attempt's files. Existing .old/.new files are never touched.
        foreach ($completedFile in @($old, $Package)) {
            try { if ([IO.File]::Exists($completedFile)) { [IO.File]::Delete($completedFile) } } catch {}
        }
        try {
            Start-TaC9InstalledSuite -Path $Target
            $receipt.relaunchStarted = $true
            $receipt.outcome = 'installed'
            $exitCode = 0
        } catch {
            $receipt.outcome = 'relaunch-failed'
            $receipt.error = $_.Exception.Message
        }
    } catch {
        $receipt.error = $_.Exception.Message
        if ($installed) {
            # A receipt or relaunch failure cannot truthfully be described as a rollback.
            $receipt.outcome = 'relaunch-failed'
        } elseif ($targetMoved) {
            try {
                if ([IO.File]::Exists($Target)) { [IO.File]::Delete($Target) }
                if ([IO.File]::Exists($old)) { Move-TaC9WithRetry -Source $old -Destination $Target }
                elseif ([IO.File]::Exists($rollbackPending)) { [IO.File]::Copy($rollbackPending, $Target, $false) }
                else { throw 'The previous app backup is not available.' }
                if ((Get-TaC9Hash $Target) -ne $originalHash) { throw 'The restored previous app failed checksum verification.' }
                $receipt.outcome = 'rolled-back'
                $receipt.recoveryPath = $Target
            } catch {
                $receipt.outcome = 'rollback-failed'
                $receipt.rollbackError = $_.Exception.Message
                if ([IO.File]::Exists($old)) { $receipt.recoveryPath = $old }
                else { $receipt.recoveryPath = $rollbackPending }
            }
        } else { $receipt.outcome = 'failed' }
    } finally {
        # A failed rollback must retain its recovery files for a subsequent repair.
        if ($receipt.outcome -ne 'rollback-failed') {
            foreach ($temporaryFile in @($next, $rollbackPending)) {
                try { if ($temporaryFile -and [IO.File]::Exists($temporaryFile)) { [IO.File]::Delete($temporaryFile) } } catch {}
            }
        }
        $receipt.finishedUtc = [DateTime]::UtcNow.ToString('o')
        # Only a completed, verified install with a successful relaunch can prove
        # that this attempt's staged package and sibling .old file are disposable.
        # The rollback copy remains a required recovery resource and is never a
        # cleanup candidate. Older/failure receipts intentionally have no proof.
        if ($receipt.outcome -eq 'installed' -and $receipt.relaunchStarted -and $installed) {
            try {
                if ((Get-TaC9Hash $Target) -eq $ExpectedHash -and (Get-TaC9Hash $rollback) -eq $originalHash) {
                    $receipt.completedFileDisposal = [ordered]@{
                        schema = 1; installedTargetHash = $ExpectedHash; originalHash = $originalHash
                        packagePath = $Package; packageHash = $ExpectedHash
                        previousSiblingPath = $old; previousSiblingHash = $originalHash
                        retainedRollbackPath = $rollback; retainedRollbackHash = $originalHash
                    }
                }
            } catch {
                # Failure to establish cleanup evidence preserves any leftovers;
                # it must not change the outcome of the completed app update.
            }
        }
        try { Write-TaC9UpdateInstallReceipt -Receipt $receipt -Path $ReceiptPath } catch {}
        if ($null -ne $lock) { $lock.Dispose() }
    }
    return [pscustomobject]@{ ExitCode = $exitCode; Outcome = $receipt.outcome; Receipt = [pscustomobject]$receipt }
}

$result = Invoke-TaC9UpdateInstall -Target $Target -Package $Package -ExpectedHash $ExpectedHash -ParentPid $ParentPid -OuterPid $OuterPid -TargetVersion $TargetVersion
if ($result.ExitCode -ne 0) {
    Add-Type -AssemblyName System.Windows.Forms
    $message = switch ($result.Outcome) {
        'relaunch-failed' { 'TaC9 was updated, but could not reopen automatically. Open the Suite again.' }
        'rolled-back' { 'The update could not finish. The previous app was restored; open it again to retry.' }
        'rollback-failed' { "The update could not finish, and automatic recovery could not restore the app. Your saved license and settings remain unchanged. Recovery copy: $($result.Receipt.recoveryPath)" }
        default { 'The update could not finish. The installed app was not replaced; close the Suite and open it again to retry.' }
    }
    [System.Windows.Forms.MessageBox]::Show(($message + "`r`n`r`n" + $result.Receipt.error), 'TaC9 V3 Update', 'OK', 'Warning') | Out-Null
}
exit $result.ExitCode
