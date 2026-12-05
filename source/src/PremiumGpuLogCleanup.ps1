# Caller owns the operation lock, verified current-run result, validation-mode
# exclusion, and final Windows Update restoration. This helper only retires
# diagnostic files; backup and recovery files are never deletion candidates.
function Test-TaC9GpuCleanCompletionEligibility {
    param([string]$Action, [object]$State, [object[]]$Warnings = @(), [bool]$OpenGlSelectionSkipped = $false)
    if ($Action -notin @('auto-start','auto-select','gpu-restore','npi') -or $null -eq $State) { return $false }
    if ($OpenGlSelectionSkipped -or @($Warnings | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_) }).Count) { return $false }
    foreach ($name in @('Warnings','ProfileWarnings','NvidiaProfileWarnings','NvidiaCompanionWarnings','DisplaySettingsWarnings')) {
        if ($State.PSObject.Properties[$name] -and @($State.$name | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_) }).Count) { return $false }
    }
    if ($State.PSObject.Properties['warning'] -and $State.warning -eq $true) { return $false }
    if ($Action -eq 'npi') {
        # This is a result returned by the verified NPI operation, not a query.
        foreach ($name in @('Success','Verified')) {
            if ($State.PSObject.Properties[$name] -and $State.$name -ne $true) { return $false }
        }
        return -not ($State.PSObject.Properties['OpenGlSelectionSkipped'] -and $State.OpenGlSelectionSkipped -eq $true)
    }
    foreach ($name in @('Status','Stage','LastError')) { if (-not $State.PSObject.Properties[$name]) { return $false } }
    if ($State.Status -cne 'Completed' -or $State.Stage -cne 'Completed' -or -not [string]::IsNullOrWhiteSpace([string]$State.LastError)) { return $false }
    foreach ($name in @('DduVerified','DriverInstalled','ControlPanelReady','ProfileApplied','DisplaySettingsApplied')) {
        if (-not $State.PSObject.Properties[$name] -or $State.$name -ne $true) { return $false }
    }
    return $true
}

function Complete-TaC9GpuSuccessLogCleanup {
    param([string]$Action, [string]$AutoRoot, [string]$SupportRoot)
    $deleted = New-Object 'System.Collections.Generic.List[string]'
    $retained = New-Object 'System.Collections.Generic.List[string]'
    $opened = New-Object 'System.Collections.Generic.List[object]'
    $candidates = @()
    $reason = 'No diagnostic files need cleanup.'
    $cleanupError = ''
    function Assert-TaC9GpuCleanupPlainPath {
        param([string]$Path)
        if ([string]::IsNullOrWhiteSpace($Path) -or -not [IO.Path]::IsPathRooted($Path)) { throw 'GPU log cleanup requires absolute paths.' }
        $full = [IO.Path]::GetFullPath($Path)
        $cursor = $full
        while ($cursor) {
            try { $item = Get-Item -LiteralPath $cursor -Force -ErrorAction Stop }
            catch [System.Management.Automation.ItemNotFoundException] { $item = $null }
            if ($item -and ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw 'GPU log cleanup refused a reparse-point path.' }
            $parent = [IO.Path]::GetDirectoryName($cursor.TrimEnd([IO.Path]::DirectorySeparatorChar,[IO.Path]::AltDirectorySeparatorChar))
            if (-not $parent -or $parent -eq $cursor) { break }
            $cursor = $parent
        }
        return $full
    }
    try {
        if ($Action -notin @('auto-start','auto-select','gpu-restore','npi')) {
            $reason = 'This action cannot resolve saved GPU installation diagnostics.'
        } else {
            $auto = Assert-TaC9GpuCleanupPlainPath $AutoRoot
            $support = Assert-TaC9GpuCleanupPlainPath $SupportRoot
            foreach ($rootPath in @($auto,$support)) {
                if ((Test-Path -LiteralPath $rootPath) -and -not (Test-Path -LiteralPath $rootPath -PathType Container)) { throw 'GPU diagnostic root is not a directory.' }
            }
            $candidates = @(
                [pscustomobject]@{ Name='install.log'; Path=(Join-Path $auto 'install.log') },
                [pscustomobject]@{ Name='GPU Activity.log'; Path=(Join-Path $support 'GPU Activity.log') },
                [pscustomobject]@{ Name='GPU Last Error.json'; Path=(Join-Path $support 'GPU Last Error.json') }
            )
            foreach ($candidate in $candidates) {
                $null = Assert-TaC9GpuCleanupPlainPath $candidate.Path
                if (Test-Path -LiteralPath $candidate.Path) {
                    if (-not (Test-Path -LiteralPath $candidate.Path -PathType Leaf)) { throw 'A GPU diagnostic file path is a directory.' }
                    $retained.Add($candidate.Path)
                }
            }
            foreach ($name in @('update-pause.json','update-pause.json.tmp')) {
                $pendingPath = Join-Path $auto $name
                $null = Assert-TaC9GpuCleanupPlainPath $pendingPath
                if (Test-Path -LiteralPath $pendingPath) { throw 'Windows Update recovery is pending; GPU diagnostics were preserved.' }
            }
            $recoveryRoot = Join-Path $auto 'Backups\GPU Recovery'
            $null = Assert-TaC9GpuCleanupPlainPath $recoveryRoot
            if (Test-Path -LiteralPath $recoveryRoot) {
                if (-not (Test-Path -LiteralPath $recoveryRoot -PathType Container)) { throw 'The GPU recovery root could not be checked.' }
                foreach ($name in @('retirement.json','retirement.json.tmp')) {
                    $retirementPath = Join-Path $recoveryRoot $name
                    $null = Assert-TaC9GpuCleanupPlainPath $retirementPath
                    if (Test-Path -LiteralPath $retirementPath) { throw 'GPU backup retirement is pending; diagnostics were preserved.' }
                }
                $backupFolders = @(Get-ChildItem -LiteralPath $recoveryRoot -Directory -Force -ErrorAction Stop)
                foreach ($backup in $backupFolders) {
                    $null = Assert-TaC9GpuCleanupPlainPath $backup.FullName
                    if ($backup.Name -notmatch '^[a-f0-9]{32}$') { throw 'An unrecognized GPU recovery folder needs to be preserved.' }
                    foreach ($name in @('recovery-operation.json','recovery-step-results.json','application-folders-restore.json','driver-restore.json','companion-restore.json','registry-before-restore.json','display-before-restore.json','services-before-stop.json')) {
                        $null = Assert-TaC9GpuCleanupPlainPath (Join-Path $backup.FullName $name)
                    }
                    foreach ($profileFolder in @(Get-ChildItem -LiteralPath $backup.FullName -Directory -Filter 'profile-restore-*' -Force -ErrorAction Stop)) {
                        $null = Assert-TaC9GpuCleanupPlainPath $profileFolder.FullName
                    }
                    $operationPath = Join-Path $backup.FullName 'recovery-operation.json'
                    $receiptPath = Join-Path $backup.FullName 'recovery-step-results.json'
                    $operation = $null
                    if (Test-Path -LiteralPath $operationPath) {
                        $operation = Get-Content -LiteralPath $operationPath -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
                        if ($null -eq $operation -or $operation -is [array] -or $operation.schemaVersion -ne 1 -or $operation.stage -cne 'Completed' -or $operation.operationId -notmatch '^[a-f0-9]{32}$' -or $operation.revision -lt 1) {
                            throw 'GPU recovery has not reached verified completion; diagnostics were preserved.'
                        }
                    }
                    if (Test-Path -LiteralPath $receiptPath) {
                        $receipts = Get-Content -LiteralPath $receiptPath -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
                        if ($null -eq $receipts -or $receipts -is [array] -or $null -eq $operation -or $receipts.schemaVersion -ne 1 -or $receipts.operationId -cne $operation.operationId -or -not $receipts.PSObject.Properties['steps']) {
                            throw 'GPU recovery receipts could not be verified; diagnostics were preserved.'
                        }
                    }
                    if (-not (Get-Command Assert-TaC9GpuCheckpointRetirementAllowed -CommandType Function -ErrorAction SilentlyContinue)) { throw 'GPU recovery status could not be checked; diagnostics were preserved.' }
                    # This existing guard only reads checkpoints. Do not pass
                    # PublicDriverReplacement, which relaxes legacy safeguards.
                    $null = Assert-TaC9GpuCheckpointRetirementAllowed -BackupPath $backup.FullName
                }
            }
            $contents = @{}
            foreach ($candidate in $candidates) {
                if (-not (Test-Path -LiteralPath $candidate.Path -PathType Leaf)) { continue }
                # Acquire all files before deleting any. Deny concurrent reads
                # and writes while allowing our exact-file deletion on Windows.
                $stream = [IO.File]::Open($candidate.Path,[IO.FileMode]::Open,[IO.FileAccess]::ReadWrite,[IO.FileShare]::Delete)
                $opened.Add($stream)
                if ($stream.Length -gt 16MB) { throw 'GPU diagnostic evidence is too large to classify safely; it was preserved.' }
                $reader = New-Object IO.StreamReader($stream,[Text.Encoding]::UTF8,$true,4096,$true)
                try { $contents[$candidate.Name] = $reader.ReadToEnd() } finally { $reader.Dispose() }
            }
            $resolvedActions = if ($Action -eq 'npi') { @('npi') } else { @('auto-start','auto-select','gpu-restore') }
            $resolvedFailureEvidence = $false
            if ($contents.ContainsKey('GPU Last Error.json')) {
                $errorRecord = $contents['GPU Last Error.json'] | ConvertFrom-Json -ErrorAction Stop
                if ($null -eq $errorRecord -or $errorRecord -is [array] -or -not $errorRecord.PSObject.Properties['action'] -or [string]$errorRecord.action -notin $resolvedActions) {
                    throw 'An unresolved or unrecognized GPU error belongs to another operation; diagnostics were preserved.'
                }
                $resolvedFailureEvidence = $true
            }
            $labelActions = @{
                'Start Automatic GPU Debloat'='auto-start'
                'Install selected NVIDIA driver'='auto-select'
                'Roll back NVIDIA driver'='gpu-restore'
                'Apply NVIDIA profile'='npi'
                'Open NVIDIA Control Panel'='ncp'
                'Open NVIDIA Profile Inspector'='npi-open'
            }
            if ($contents.ContainsKey('GPU Activity.log')) {
                foreach ($line in ($contents['GPU Activity.log'] -split '\r?\n')) {
                    if ([string]::IsNullOrWhiteSpace($line)) { continue }
                    if ($line -notmatch '^\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}\s*\|\s*(?<label>[^|]+?)\s*\|\s*(?<status>SUCCESS|STOPPED SAFELY)\s*\|\s*code (?<code>-?\d+)\s*$') { throw 'Unrecognized GPU activity evidence was preserved.' }
                    $label = $Matches['label'].Trim()
                    if ($Matches['status'] -eq 'SUCCESS' -and $Matches['code'] -eq '0') { continue }
                    if (-not $labelActions.ContainsKey($label) -or $labelActions[$label] -notin $resolvedActions) { throw 'A different GPU operation has an unresolved failure; diagnostics were preserved.' }
                    $resolvedFailureEvidence = $true
                }
            }
            if ($contents.ContainsKey('install.log') -and $contents['install.log'] -match '(?im)\b(?:FAILED(?: AFTER DDU)?|ERROR|WARN(?:ING)?)\s*:') {
                # A standalone profile apply does not repair an installation.
                # Missing structured evidence leaves old failures unclassified.
                if ($Action -eq 'npi' -or -not $resolvedFailureEvidence) {
                    throw 'Saved installation errors or warnings still need their diagnostic log.'
                }
            }
            foreach ($candidate in $candidates) {
                if (-not $retained.Contains($candidate.Path)) { continue }
                # Legacy install.log mixes installation and profile messages,
                # including warnings without a marker. A standalone NPI result
                # cannot prove that this shared history is no longer needed.
                if ($Action -eq 'npi' -and $candidate.Name -eq 'install.log') { continue }
                $null = Assert-TaC9GpuCleanupPlainPath $candidate.Path
                Remove-Item -LiteralPath $candidate.Path -Force -ErrorAction Stop
                $deleted.Add($candidate.Path)
                [void]$retained.Remove($candidate.Path)
            }
            if ($deleted.Count) { $reason = 'Clean GPU operation diagnostics were removed; backup and recovery data was kept.' }
            if ($Action -eq 'npi' -and $retained.Contains((Join-Path $auto 'install.log'))) {
                $reason = 'Resolved NVIDIA profile diagnostics were cleaned; the shared installation log was kept because its installation history may still be needed.'
            }
        }
    } catch {
        $cleanupError = $_.Exception.Message
        $reason = 'GPU diagnostic cleanup was skipped or could not finish; remaining files were preserved.'
        foreach ($candidate in $candidates) {
            if (-not $deleted.Contains($candidate.Path) -and -not $retained.Contains($candidate.Path)) { $retained.Add($candidate.Path) }
        }
    } finally {
        foreach ($stream in $opened) { try { $stream.Dispose() } catch {} }
    }
    return [pscustomobject]@{ Deleted=@($deleted.ToArray()); Retained=@($retained.ToArray()); Reason=$reason; Error=$cleanupError }
}
