function Assert-TaC9GpuPlainPath {
    param([Parameter(Mandatory)][string]$Path)
    $absolute=[IO.Path]::GetFullPath($Path).TrimEnd('\')
    if ($absolute -notmatch '^[A-Za-z]:\\.+') { throw 'Recovery requires a local folder below a drive root.' }
    $cursor=$absolute
    while ($cursor) {
        if (Test-Path -LiteralPath $cursor) {
            $item=Get-Item -LiteralPath $cursor -Force -ErrorAction Stop
            if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'Recovery cannot follow linked paths.' }
        }
        $cursor=[IO.Path]::GetDirectoryName($cursor)
    }
    $absolute
}

function Set-TaC9GpuSavedPermissions {
    param([Parameter(Mandatory)][string]$Root,[Parameter(Mandatory)]$Permissions)
    $absolute=Assert-TaC9GpuPlainPath $Root
    $section=[Security.AccessControl.AccessControlSections]::Access -bor [Security.AccessControl.AccessControlSections]::Owner -bor [Security.AccessControl.AccessControlSections]::Group
    foreach ($entry in @($Permissions | Sort-Object @{Expression={[bool]$_.directory}},@{Expression={$_.path.Length};Descending=$true})) {
        $relative=[string]$entry.path
        if ($relative -and ($relative -match '(^|[\\/])\.\.([\\/]|$)|:|^[/\\]')) { throw 'Invalid permission record path.' }
        $path=if ($relative) { Join-Path $absolute $relative } else { $absolute }
        [void](Assert-TaC9GpuPlainPath $path)
        $security=if ($entry.directory) { [Security.AccessControl.DirectorySecurity]::new() } else { [Security.AccessControl.FileSecurity]::new() }
        $security.SetSecurityDescriptorSddlForm([string]$entry.sddl,$section)
        $item=if ($entry.directory) { [IO.DirectoryInfo]::new($path) } else { [IO.FileInfo]::new($path) }
        if ($PSVersionTable.PSEdition -eq 'Desktop') { $item.SetAccessControl($security) }
        else { [IO.FileSystemAclExtensions]::SetAccessControl($item,$security) }
    }
}

function Get-TaC9GpuApplicationRestorePlan {
    param([Parameter(Mandatory)][string]$BackupPath)
    $integrity=Test-TaC9GpuBackupIntegrity $BackupPath
    if (-not $integrity.valid) { throw $integrity.reason }
    $state=Get-Content -LiteralPath (Join-Path $BackupPath 'payload\application-state\state.json') -Raw | ConvertFrom-Json
    $allowed=@{
        'common-nvidia'=(Join-Path $env:ProgramData 'NVIDIA Corporation')
        'local-nvidia'=(Join-Path $env:LOCALAPPDATA 'NVIDIA Corporation')
        'roaming-nvidia'=(Join-Path $env:APPDATA 'NVIDIA Corporation')
        'store-NVIDIACorp.NVIDIAControlPanel_56jybvy8sckqj'=(Join-Path $env:LOCALAPPDATA 'Packages\NVIDIACorp.NVIDIAControlPanel_56jybvy8sckqj')
    }
    $folders=@();$seen=@{}
    foreach ($folder in $state.folders) {
        if (-not $allowed.ContainsKey($folder.id) -or $seen.ContainsKey($folder.id)) { throw 'Unsupported or duplicated NVIDIA application data scope.' }
        $seen[$folder.id]=$true
        $target=Assert-TaC9GpuPlainPath $allowed[$folder.id]
        if ([IO.Path]::GetFullPath($folder.source).TrimEnd('\') -ine $target) { throw 'Application recovery belongs to a different user or folder layout.' }
        if ($folder.exists -and (-not $folder.permissions -or -not $folder.PSObject.Properties['directories'])) { throw 'This application backup predates permission and empty-folder capture.' }
        $folders+=[pscustomobject]@{id=$folder.id;target=$target;source=(Join-Path $BackupPath ('payload\application-state\'+$folder.id));exists=[bool]$folder.exists;permissions=@($folder.permissions);directories=@($folder.directories)}
    }
    foreach ($required in @('common-nvidia','local-nvidia','roaming-nvidia')) { if (-not $seen.ContainsKey($required)) { throw 'A required application data scope is missing.' } }
    [pscustomobject]@{folders=$folders;registry=@($state.registry);canRestore=$false}
}

function Restore-TaC9GpuApplicationFolders {
    param([Parameter(Mandatory)][string]$BackupPath)
    Assert-TaC9GpuRollbackReady
    $ErrorActionPreference='Stop'
    $root=Split-Path ([IO.Path]::GetFullPath($BackupPath)) -Parent
    $lock=[IO.File]::Open((Join-Path $root 'capture.lock'),[IO.FileMode]::OpenOrCreate,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)
    $changes=[Collections.Generic.List[object]]::new()
    $journalPath=Join-Path $BackupPath 'application-folders-restore.json'
    $started=$false
    try {
        if (Test-Path -LiteralPath $journalPath) {
            $previousJournal=Get-Content -LiteralPath $journalPath -Raw | ConvertFrom-Json
            if ($previousJournal.stage -notin @('Finalized','Reverted')) { throw 'An unfinished application-folder restore must be recovered before a new one starts.' }
        }
        $plan=Get-TaC9GpuApplicationRestorePlan $BackupPath
        $started=$true
        foreach ($folder in $plan.folders) {
            $parent=Split-Path $folder.target -Parent
            [void](New-Item -ItemType Directory -Path $parent -Force)
            $id=[guid]::NewGuid().ToString('N')
            $temporary=Join-Path $parent ('.tac9-new-'+$id)
            $previous=Join-Path $parent ('.tac9-before-'+$id)
            $record=[pscustomobject]@{target=$folder.target;temporary=$temporary;previous=$previous;hadPrevious=(Test-Path -LiteralPath $folder.target);beforeFiles=@();movedPrevious=$false;installed=$false}
            $changes.Add($record)
            # Persist paths before staging so a failed copy can be recovered.
            Write-TaC9GpuBackupJson $journalPath ([pscustomobject]@{stage='Applying';changes=@($changes)})
            if ($folder.exists) {
                $copy=Copy-TaC9GpuStateFolder -Source $folder.source -Destination $temporary
                if (-not $copy.exists) { throw 'Saved application data is missing.' }
                Set-TaC9GpuSavedPermissions -Root $temporary -Permissions $folder.permissions
                $expected=@(Get-TaC9GpuBackupFiles $folder.source | Sort-Object path)
                $actual=@(Get-TaC9GpuBackupFiles $temporary | Sort-Object path)
                if ((ConvertTo-Json -InputObject $expected -Compress) -cne (ConvertTo-Json -InputObject $actual -Compress)) { throw 'Staged application data failed verification.' }
            }
            Write-TaC9GpuBackupJson $journalPath ([pscustomobject]@{stage='Applying';changes=@($changes)})
            if ($record.hadPrevious) {
                $record.beforeFiles=@(Get-TaC9GpuBackupFiles $folder.target | Sort-Object path)
                Write-TaC9GpuBackupJson $journalPath ([pscustomobject]@{stage='Applying';changes=@($changes)})
                [IO.Directory]::Move($folder.target,$previous)
                $record.movedPrevious=$true
                Write-TaC9GpuBackupJson $journalPath ([pscustomobject]@{stage='Applying';changes=@($changes)})
            }
            if ($folder.exists) {
                [IO.Directory]::Move($temporary,$folder.target)
                $record.installed=$true
                $actual=@(Get-TaC9GpuBackupFiles $folder.target | Sort-Object path)
                if ((ConvertTo-Json -InputObject $expected -Compress) -cne (ConvertTo-Json -InputObject $actual -Compress)) { throw 'Installed application data failed verification.' }
            }
            Write-TaC9GpuBackupJson $journalPath ([pscustomobject]@{stage='Applying';changes=@($changes)})
        }
        # Old directories are kept until every replacement has succeeded.
        Write-TaC9GpuBackupJson $journalPath ([pscustomobject]@{stage='FoldersReplaced';changes=@($changes)})
        [pscustomobject]@{applicationFoldersReplaced=$true;previousFoldersRetained=$true;registryRestored=$false;fullGpuRestore=$false}
    } catch {
        # Preserve the manifest and staged/prior directories for controlled
        # recovery. Do not recursively delete a user's application directory.
        if ($started) { Write-TaC9GpuBackupJson $journalPath ([pscustomobject]@{stage='NeedsRecovery';error=$_.Exception.Message;changes=@($changes)}) }
        throw
    } finally { $lock.Dispose() }
}

function Get-TaC9GpuApplicationJournal {
    param([Parameter(Mandatory)][string]$BackupPath)
    $plan=Get-TaC9GpuApplicationRestorePlan $BackupPath
    $journal=Get-Content -LiteralPath (Join-Path $BackupPath 'application-folders-restore.json') -Raw | ConvertFrom-Json
    if ($journal.stage -notin @('Applying','NeedsRecovery','FoldersReplaced','Finalizing','Finalized','Reverting','Reverted')) { throw 'Unknown application recovery stage.' }
    $seen=@{}
    foreach ($change in $journal.changes) {
        $target=Assert-TaC9GpuPlainPath $change.target
        if (@($plan.folders | Where-Object target -EQ $target).Count -ne 1 -or $seen.ContainsKey($target)) { throw 'Application recovery journal contains an unexpected target.' }
        $seen[$target]=$true
        $parent=Split-Path $target -Parent
        $temporary=Assert-TaC9GpuPlainPath $change.temporary
        $previous=Assert-TaC9GpuPlainPath $change.previous
        $leaf=Split-Path $temporary -Leaf
        if ((Split-Path $temporary -Parent) -ine $parent -or $leaf -notmatch '^\.tac9-new-([a-f0-9]{32})$') { throw 'Invalid application staging path.' }
        $id=$Matches[1]
        if ((Split-Path $previous -Parent) -ine $parent -or (Split-Path $previous -Leaf) -cne ('.tac9-before-'+$id)) { throw 'Invalid application recovery path.' }
        foreach ($candidate in @($temporary,$previous,$target)) {
            if (Test-Path -LiteralPath $candidate) {
                if (-not (Test-Path -LiteralPath $candidate -PathType Container)) { throw 'Application recovery expected a directory.' }
                # The traversal rejects links anywhere beneath the directory.
                $null=Get-TaC9GpuBackupFiles $candidate
            }
        }
    }
    [pscustomobject]@{journal=$journal;plan=$plan}
}

function Assert-TaC9GpuFolderFiles {
    param([Parameter(Mandatory)][string]$Path,[AllowEmptyCollection()][Parameter(Mandatory)][object[]]$Expected)
    $actual=@(Get-TaC9GpuBackupFiles $Path | Sort-Object path)
    $wanted=@($Expected | Sort-Object path)
    if ((ConvertTo-Json -InputObject $actual -Depth 8 -Compress) -cne (ConvertTo-Json -InputObject $wanted -Depth 8 -Compress)) { throw 'Application recovery files changed; the saved folders have been preserved.' }
}

function Complete-TaC9GpuApplicationFolders {
    param([Parameter(Mandatory)][string]$BackupPath)
    Assert-TaC9GpuRollbackReady
    $ErrorActionPreference='Stop'
    $root=Split-Path ([IO.Path]::GetFullPath($BackupPath)) -Parent
    $lock=[IO.File]::Open((Join-Path $root 'capture.lock'),[IO.FileMode]::OpenOrCreate,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)
    try {
        $state=Get-TaC9GpuApplicationJournal $BackupPath
        $journal=$state.journal
        if ($journal.stage -eq 'Finalized') { return }
        if ($journal.stage -notin @('FoldersReplaced','Finalizing') -or @($journal.changes).Count -ne @($state.plan.folders).Count) { throw 'Application folders cannot be finalized before every replacement succeeds.' }
        # Verify every destination before removing any temporary previous copy.
        foreach ($change in $journal.changes) {
            $folder=@($state.plan.folders | Where-Object target -EQ $change.target)[0]
            if ($folder.exists) { Assert-TaC9GpuFolderFiles $change.target @(Get-TaC9GpuBackupFiles $folder.source) }
            elseif (Test-Path -LiteralPath $change.target) { throw 'An application folder that should be absent has reappeared.' }
            if (Test-Path -LiteralPath $change.temporary) { throw 'Unexpected staged application data remains.' }
            if (Test-Path -LiteralPath $change.previous) { Assert-TaC9GpuFolderFiles $change.previous @($change.beforeFiles) }
        }
        $journal.stage='Finalizing'
        Write-TaC9GpuBackupJson (Join-Path $BackupPath 'application-folders-restore.json') $journal
        foreach ($change in $journal.changes) {
            # Paths and descendants were checked against the fixed restore plan.
            if (Test-Path -LiteralPath $change.previous) { Remove-Item -LiteralPath $change.previous -Recurse -Force -ErrorAction Stop }
        }
        $journal.stage='Finalized'
        Write-TaC9GpuBackupJson (Join-Path $BackupPath 'application-folders-restore.json') $journal
    } finally { $lock.Dispose() }
}

function Undo-TaC9GpuApplicationFolders {
    param([Parameter(Mandatory)][string]$BackupPath)
    Assert-TaC9GpuRollbackReady
    $ErrorActionPreference='Stop'
    $root=Split-Path ([IO.Path]::GetFullPath($BackupPath)) -Parent
    $lock=[IO.File]::Open((Join-Path $root 'capture.lock'),[IO.FileMode]::OpenOrCreate,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)
    try {
        $state=Get-TaC9GpuApplicationJournal $BackupPath
        $journal=$state.journal
        if ($journal.stage -eq 'Reverted') { return }
        if ($journal.stage -in @('Finalizing','Finalized')) { throw 'Previous application folders have already been retired; restore from the retained GPU backup instead.' }
        $journal.stage='Reverting'
        $journalPath=Join-Path $BackupPath 'application-folders-restore.json'
        Write-TaC9GpuBackupJson $journalPath $journal
        $changes=@($journal.changes)
        [array]::Reverse($changes)
        foreach ($change in $changes) {
            $folder=@($state.plan.folders | Where-Object target -EQ $change.target)[0]
            if (Test-Path -LiteralPath $change.previous) {
                Assert-TaC9GpuFolderFiles $change.previous @($change.beforeFiles)
                if (Test-Path -LiteralPath $change.target) {
                    if (-not $folder.exists -or (Test-Path -LiteralPath $change.temporary)) { throw 'Application folders are in an ambiguous state; all copies were preserved.' }
                    Assert-TaC9GpuFolderFiles $change.target @(Get-TaC9GpuBackupFiles $folder.source)
                    [IO.Directory]::Move($change.target,$change.temporary)
                }
                [IO.Directory]::Move($change.previous,$change.target)
            } elseif ($change.hadPrevious) {
                # Either no original rename occurred, or a previous recovery
                # resumed after moving it back. Do not rely on rename flags.
                if (-not (Test-Path -LiteralPath $change.target)) { throw 'The previous application folder is missing.' }
                if ($change.beforeFiles.Count -or $change.movedPrevious) { Assert-TaC9GpuFolderFiles $change.target @($change.beforeFiles) }
            } elseif (Test-Path -LiteralPath $change.target) {
                if (-not $folder.exists -or (Test-Path -LiteralPath $change.temporary)) { throw 'An unexpected application folder appeared during recovery.' }
                Assert-TaC9GpuFolderFiles $change.target @(Get-TaC9GpuBackupFiles $folder.source)
                [IO.Directory]::Move($change.target,$change.temporary)
            }
            if (Test-Path -LiteralPath $change.temporary) {
                # This is our validated staging directory, never a user target.
                Remove-Item -LiteralPath $change.temporary -Recurse -Force -ErrorAction Stop
            }
        }
        $journal.stage='Reverted'
        Write-TaC9GpuBackupJson $journalPath $journal
    } finally { $lock.Dispose() }
}
