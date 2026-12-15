# Shared protocol used by retained TaC9 engines when they are called by the
# premium shell. It intentionally has no WinForms dependencies.
$script:TaC9PremiumCommandLine = @($args)
$script:TaC9PremiumLastProgress = 0

# PS2EXE's hosted runspace does not always auto-load Microsoft.PowerShell.Utility,
# so retained workflows cannot assume the Get-FileHash cmdlet is present. Keep a
# compatible, in-process implementation available for every private engine.
function Get-FileHash {
    [CmdletBinding(DefaultParameterSetName = 'Path')]
    param(
        [Parameter(ParameterSetName = 'Path', Position = 0, ValueFromPipeline = $true)]
        [string[]]$Path,

        [Parameter(ParameterSetName = 'LiteralPath')]
        [string[]]$LiteralPath,

        [ValidateSet('SHA1', 'SHA256', 'SHA384', 'SHA512', 'MD5')]
        [string]$Algorithm = 'SHA256'
    )

    process {
        $candidates = if ($PSCmdlet.ParameterSetName -eq 'LiteralPath') { @($LiteralPath) } else { @($Path) }
        foreach ($candidate in $candidates) {
            if ([string]::IsNullOrWhiteSpace([string]$candidate)) { continue }
            $resolved = if ($PSCmdlet.ParameterSetName -eq 'LiteralPath') {
                [IO.Path]::GetFullPath([string]$candidate)
            } else {
                (Resolve-Path -Path ([string]$candidate) -ErrorAction Stop).Path
            }
            $stream = $null
            $hasher = $null
            try {
                $stream = [IO.File]::Open($resolved, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::Read)
                switch ($Algorithm.ToUpperInvariant()) {
                    'SHA1' { $hasher = [Security.Cryptography.SHA1]::Create() }
                    'SHA384' { $hasher = [Security.Cryptography.SHA384]::Create() }
                    'SHA512' { $hasher = [Security.Cryptography.SHA512]::Create() }
                    'MD5' { $hasher = [Security.Cryptography.MD5]::Create() }
                    default { $hasher = [Security.Cryptography.SHA256]::Create() }
                }
                $hash = [BitConverter]::ToString($hasher.ComputeHash($stream)).Replace('-', '')
                [pscustomobject]@{ Algorithm = $Algorithm.ToUpperInvariant(); Hash = $hash; Path = $resolved }
            } finally {
                if ($null -ne $hasher) { $hasher.Dispose() }
                if ($null -ne $stream) { $stream.Dispose() }
            }
        }
    }
}

function Get-TaC9PremiumArg {
    param([string]$Name, [string]$Default = '')
    $values = @($script:TaC9PremiumCommandLine)
    for ($index = 0; $index -lt ($values.Count - 1); $index++) {
        if (([string]$values[$index]).TrimStart('-') -ieq $Name.TrimStart('-')) {
            return [string]$values[$index + 1]
        }
    }
    return $Default
}

function Read-TaC9PremiumRequest {
    $path = Get-TaC9PremiumArg 'premium-request-file'
    if ([string]::IsNullOrWhiteSpace($path) -or -not (Test-Path -LiteralPath $path -PathType Leaf)) {
        return [pscustomobject]@{}
    }
    try {
        $raw = Get-Content -LiteralPath $path -Raw -Encoding UTF8 -ErrorAction Stop
        if ([string]::IsNullOrWhiteSpace($raw)) { return [pscustomobject]@{} }
        return ($raw | ConvertFrom-Json -ErrorAction Stop)
    } catch {
        throw "The premium request payload is invalid: $($_.Exception.Message)"
    }
}

function Get-TaC9PremiumSupportLogRoot {
    $root = Join-Path $env:LOCALAPPDATA 'TaC9\Support Logs'
    New-Item -ItemType Directory -Path $root -Force | Out-Null
    return $root
}

function Get-TaC9PremiumSupportOperationLabel {
    param([string]$Action)
    switch (([string]$Action).Trim().ToLowerInvariant()) {
        'apply-cards' { return 'Apply Windows controls' }
        'set-startup-app' { return 'Change startup app' }
        'set-scheduled-task' { return 'Change scheduled task' }
        'set-preference' { return 'Change Windows preference' }
        'apply-nic-gaming' { return 'Apply network adapter profile' }
        'restore-nic-gaming' { return 'Restore network adapter settings' }
        'launch-mw4' { return 'Launch Call of Duty' }
        'enable-nic-teredo' { return 'Enable Teredo client' }
        'restore-nic-teredo' { return 'Restore Teredo mode' }
        'restore-card' { return 'Restore Windows control' }
        'apply-services' { return 'Apply services profile' }
        'service-control' { return 'Apply service control' }
        'apply-registry' { return 'Apply advanced control' }
        'apply-personal' { return 'Apply Personal Settings' }
        'uninstall-recommended' { return 'Personal Settings - Recommended Debloat' }
        'cleanup-recommended-personal' { return 'Personal Settings - Recommended Cleanup' }
        'restore-personal' { return 'Restore Personal Settings' }
        'apply-personal-tweak' { return 'Apply Personal Settings tweak' }
        'reset-personal-tweak' { return 'Reset Personal Settings tweak to default' }
        'undo-personal-tweak' { return 'Undo Personal Settings tweak' }
        'apply-old-personal' { return 'Apply Old TaC Settings' }
        'restore-old-personal' { return 'Restore Old TaC Settings' }
        'cache-cleanup' { return 'Full System Cleanup' }
        'cleanup-selected' { return 'Cleanup' }
        'query-cleanup-scan' { return 'Cleanup scan' }
        'cleanup-open-folder' { return 'Cleanup folder' }
        'valorant-repair' { return 'Repair VALORANT Windows settings' }
        'valorant-restore' { return 'Restore VALORANT repair backup' }
        'dism-check' { return 'DISM CheckHealth (flags only)' }
        'dism-scan' { return 'DISM ScanHealth (scan only)' }
        'sfc-verify' { return 'SFC VerifyOnly (scan only)' }
        'repair-full' { return 'DISM and SFC repair' }
        'dism' { return 'DISM repair' }
        'sfc' { return 'SFC repair' }
        'auto-start' { return 'Start Automatic GPU Debloat' }
        'auto-select' { return 'Install selected NVIDIA driver' }
        'gpu-restore' { return 'Roll back NVIDIA driver' }
        'npi' { return 'Apply NVIDIA profile' }
        'ncp' { return 'Open NVIDIA Control Panel' }
        'npi-open' { return 'Open NVIDIA Profile Inspector' }
        'fresh' { return 'Fresh Open ISLC' }
        'auto' { return 'Apply detected ISLC profile' }
        '16' { return 'Apply 16 GB ISLC profile' }
        '32' { return 'Apply 32 GB ISLC profile' }
        '64' { return 'Apply 64 GB ISLC profile' }
        'open' { return 'Open ISLC' }
        'revert' { return 'Revert ISLC startup' }
        'guide' { return 'Open ISLC guide' }
        'uninstall' { return 'Remove selected applications' }
        'cleanup' { return 'Remove approved leftovers' }
        'open-logs' { return 'Open support logs' }
        default { return 'Protected operation' }
    }
}

function Write-TaC9PremiumSupportEvent {
    param([string]$Area, [string]$Action, [bool]$Success, [int]$ExitCode, $Outcome=$null)
    try {
        if ([string]::IsNullOrWhiteSpace($Area) -or ([string]$Action).StartsWith('query-', [StringComparison]::OrdinalIgnoreCase)) { return }
        $safeArea = ([string]$Area -replace '[^A-Za-z0-9 _-]', '').Trim()
        if ([string]::IsNullOrWhiteSpace($safeArea)) { $safeArea = 'TaC9' }
        # GPU successes are shown in the current result. Persist failures only;
        # warning-bearing runs retain their detailed install/recovery evidence.
        if ($safeArea -eq 'GPU' -and $Success -and $ExitCode -eq 0) { return }
        $path = Join-Path (Get-TaC9PremiumSupportLogRoot) ($safeArea + ' Activity.log')
        $label = Get-TaC9PremiumSupportOperationLabel -Action $Action
        $status = if ($Success) { 'SUCCESS' } else { 'STOPPED SAFELY' }
        $line = '{0} | {1} | {2} | code {3}' -f (Get-Date).ToString('yyyy-MM-dd HH:mm:ss'), $label, $status, $ExitCode
        # Support logs stay shareable. Only fixed labels and numeric totals, never paths or payloads.
        if ($null -ne $Outcome) {
            if ($Action -in @('dism-check','dism-scan','sfc-verify') -and $Outcome.diagnosticOnly) {
                $result = switch ($Outcome.verdict) {
                    'clean' { if ($Action -eq 'dism-check') { 'no flag' } else { 'clean' } }
                    'remaining' { 'issue detected' }
                    default { 'unconfirmed' }
                }
                $line+=' | '+$result+' | no repair | native exit '+[int]$Outcome.nativeExitCode
            } elseif ($Action -eq 'apply-personal') {
                if ($Outcome.windowsNotes) { $line+=' | review notes' }
                if ($Outcome.failureCount) { $line+=' | failed settings '+[int]$Outcome.failureCount }
            } elseif ($Action -eq 'uninstall-recommended') {
                $line+=' | removed '+[int]$Outcome.removed+' | already absent '+@($Outcome.alreadyAbsentNames).Count+' | unresolved '+@($Outcome.failedNames).Count
            } elseif ($Action -eq 'cleanup-recommended-personal') {
                $line+=' | files '+[long]$Outcome.DeletedFiles+' | bytes '+[long]$Outcome.DeletedBytes+' | skipped '+[long]$Outcome.SkippedFiles+' | failed '+[long]$Outcome.FailedFiles
            }
        }
        Add-Content -LiteralPath $path -Value $line -Encoding UTF8 -Force
    } catch {}
}

function Open-TaC9PremiumSupportLogs {
    param([string]$Area)
    $root = Get-TaC9PremiumSupportLogRoot
    $readme = Join-Path $root 'ABOUT THESE LOGS.txt'
    @(
        'TaC9 Support-Safe Activity Logs',
        '',
        'These customer-facing logs record only operation names, timestamps, outcomes, and support exit codes.',
        'Registry paths, command lines, exact tweak values, private profile payloads, backup paths, and internal engine traces are intentionally excluded.',
        'Rollback and recovery data remains managed internally by TaC9 and is not exposed by the Open Logs button.'
    ) | Set-Content -LiteralPath $readme -Encoding UTF8 -Force
    Start-Process -FilePath 'explorer.exe' -ArgumentList ('"' + $root + '"') | Out-Null
    return $root
}

function Write-TaC9PremiumResult {
    param(
        [bool]$Success,
        [string]$Message,
        [object]$Data = $null,
        [int]$ExitCode = 0
    )
    $path = Get-TaC9PremiumArg 'premium-result-file'
    Write-TaC9PremiumSupportEvent -Area ([string]$script:TaC9PremiumSupportArea) -Action (Get-TaC9PremiumAction) -Success $Success -ExitCode $ExitCode -Outcome $Data
    if ([string]::IsNullOrWhiteSpace($path)) { return }
    try {
        $parent = Split-Path -Parent $path
        if ($parent) { New-Item -ItemType Directory -Path $parent -Force | Out-Null }
        [pscustomobject]@{
            success = $Success
            message = [string]$Message
            exitCode = $ExitCode
            data = $Data
            completedUtc = (Get-Date).ToUniversalTime().ToString('o')
        } | ConvertTo-Json -Depth 14 -Compress | Set-Content -LiteralPath $path -Encoding UTF8 -Force
    } catch {}
}

function Write-TaC9PremiumChildProgress {
    param([int]$Percent, [string]$Stage, [string]$Detail, [string]$State = 'INFO', [int]$StepIndex = -1, [int]$StepTotal = 0)
    $value = [Math]::Max(0, [Math]::Min(100, $Percent))
    $script:TaC9PremiumLastProgress = $value
    $path = Get-TaC9PremiumArg 'progress-file'
    if ([string]::IsNullOrWhiteSpace($path)) { return }
    try {
        $safeStage = ([string]$Stage).Replace('|', ' ').Replace("`r", ' ').Replace("`n", ' ').Trim()
        $safeDetail = ([string]$Detail).Replace('|', ' ').Replace("`r", ' ').Replace("`n", ' ').Trim()
        try { Set-Content -LiteralPath $path -Value ("{0}|{1}|{2}" -f $value, $safeStage, $safeDetail) -Encoding UTF8 -Force -ErrorAction Stop } catch {}
        # Personal Settings emits many service results between UI polls. Keep the
        # legacy latest-value file and an ordered stream for these actions only.
        if ((Get-TaC9PremiumArg 'premium-action') -in @('apply-personal','restore-personal','apply-old-personal','restore-old-personal','cache-cleanup','cleanup-selected','valorant-repair','valorant-restore')) {
            $eventLine = [ordered]@{ percent=$value; stage=$safeStage; detail=$safeDetail; state=$State; stepIndex=$StepIndex; stepTotal=$StepTotal } | ConvertTo-Json -Compress
            $bytes = [Text.UTF8Encoding]::new($false).GetBytes($eventLine + [Environment]::NewLine)
            for ($attempt = 0; $attempt -lt 4; $attempt++) {
                try {
                    $stream = [IO.FileStream]::new(($path + '.events'), [IO.FileMode]::Append, [IO.FileAccess]::Write, [IO.FileShare]::ReadWrite)
                    try { $stream.Write($bytes, 0, $bytes.Length); $stream.Flush() } finally { $stream.Dispose() }
                    break
                } catch { if ($attempt -ge 3) { throw }; Start-Sleep -Milliseconds 20 }
            }
        }
    } catch {}
}

function ConvertFrom-TaC9RetainedProgress {
    param([string]$Line)
    if ([string]::IsNullOrWhiteSpace($Line)) { return $null }
    $parts = @($Line -split '\|')
    if ($parts.Count -lt 1) { return $null }

    $state = ([string]$parts[0]).Trim().ToUpperInvariant()
    if ($state -match '^\d{1,3}$' -and $parts.Count -ge 3) {
        return [pscustomobject]@{ Percent=[int]$state; Stage=[string]$parts[1]; Detail=[string]$parts[2]; State='INFO'; StepIndex=-1; StepTotal=0 }
    }

    $index = 0
    $total = 1
    if ($parts.Count -ge 3) {
        [void][int]::TryParse([string]$parts[1], [ref]$index)
        [void][int]::TryParse([string]$parts[2], [ref]$total)
    }
    if ($total -lt 1) { $total = 1 }
    $percent = [Math]::Max(2, [Math]::Min(98, [int][Math]::Round(($index / [double]$total) * 100)))
    $detail = if ($parts.Count -ge 4) { [string]$parts[3] } else { $Line }
    $stage = switch ($state) {
        'INIT' { 'Preparing operation' }
        'START' { 'Preparing operation' }
        'STATE' { 'Preparing operation' }
        'RUN' { 'Applying settings' }
        'SERVICE' { 'Applying services' }
        'IMAGE_PROGRESS' { 'Windows servicing' }
        'IMAGE_RESULT' { 'Windows repair result' }
        'RESULT' { 'Verifying result' }
        'OK' { 'Verified setting' }
        'SKIP' { 'Setting skipped' }
        'WARN' { 'Completed with warning' }
        'ERROR' { 'Operation error' }
        'FAIL' { 'Operation stopped' }
        'DONE' { 'Worker finished' }
        'DONE_WARN' { 'Worker finished with notes' }
        'BACKUP_OK' { 'Rollback snapshot validated' }
        'BACKUP_FINAL' { 'Rollback snapshot finalized' }
        'RESTORE' { 'Preparing restore protection' }
        'HEARTBEAT' { 'Settings operation running' }
        default { 'Working' }
    }
    if ($state -in @('DONE','DONE_WARN','FAIL')) { $percent = 100 }
    return [pscustomobject]@{ Percent=$percent; Stage=$stage; Detail=$detail; State=$state; StepIndex=$index; StepTotal=$total }
}

function Read-TaC9PremiumCompleteProgressLines {
    param([string]$Path, [hashtable]$Cursor)
    if ([string]::IsNullOrWhiteSpace($Path) -or -not [IO.File]::Exists($Path)) { return }
    $stream = $null
    try {
        $stream = [IO.FileStream]::new($Path, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::ReadWrite)
        if ($stream.Length -lt [long]$Cursor.Offset) { $Cursor.Offset = [long]0 }
        $stream.Position = [long]$Cursor.Offset
        $remaining = $stream.Length - $stream.Position
        if ($remaining -lt 1) { return }
        $bytes = New-Object byte[] ([int]$remaining)
        $count = 0
        while ($count -lt $bytes.Length) {
            $read = $stream.Read($bytes, $count, $bytes.Length - $count)
            if ($read -le 0) { break }
            $count += $read
        }
        $complete = $count - 1
        while ($complete -ge 0 -and $bytes[$complete] -ne 10) { $complete-- }
        if ($complete -lt 0) { return }
        $text = [Text.Encoding]::UTF8.GetString($bytes, 0, $complete + 1).TrimStart([char]0xFEFF)
        $Cursor.Offset = [long]$Cursor.Offset + $complete + 1
        foreach ($line in @($text -split "`n")) {
            $line = $line.TrimEnd([char]13)
            if (-not [string]::IsNullOrWhiteSpace($line)) { $line }
        }
    } catch {} finally { if ($null -ne $stream) { $stream.Dispose() } }
}

function Publish-TaC9PremiumPersonalProgress {
    param([string]$Path, [hashtable]$Cursor)
    foreach ($line in @(Read-TaC9PremiumCompleteProgressLines -Path $Path -Cursor $Cursor)) {
        $mapped = ConvertFrom-TaC9RetainedProgress -Line $line
        if ($mapped) {
            Write-TaC9PremiumChildProgress $mapped.Percent $mapped.Stage $mapped.Detail -State $mapped.State -StepIndex $mapped.StepIndex -StepTotal $mapped.StepTotal
        }
    }
}

function Read-TaC9PremiumDiagnosticText {
    param([string]$Path)
    if ([string]::IsNullOrWhiteSpace($Path) -or -not (Test-Path -LiteralPath $Path -PathType Leaf)) { return '' }
    try {
        $bytes = [IO.File]::ReadAllBytes($Path)
        if ($bytes.Length -lt 1) { return '' }
        # PowerShell transcripts can contain UTF-8 headers followed by UTF-16
        # native-tool output. UTF-8 decoding plus NUL removal preserves the
        # ASCII Windows verdicts in either representation.
        return ([Text.Encoding]::UTF8.GetString($bytes)).Replace([string][char]0, '')
    } catch {
        try { return ((Get-Content -LiteralPath $Path -Raw -ErrorAction Stop) -replace [string][char]0, '') } catch { return '' }
    }
}

function Get-TaC9PremiumLatestDiagnosticLog {
    param(
        [string]$Directory,
        [string]$Filter,
        [datetime]$NotBeforeUtc
    )
    if ([string]::IsNullOrWhiteSpace($Directory) -or -not (Test-Path -LiteralPath $Directory -PathType Container)) { return $null }
    $lowerBound = if ($NotBeforeUtc -and $NotBeforeUtc -ne [datetime]::MinValue) { $NotBeforeUtc.ToUniversalTime() } else { [datetime]::MinValue }
    return @(Get-ChildItem -LiteralPath $Directory -Filter $Filter -File -ErrorAction SilentlyContinue |
        Where-Object { $_.LastWriteTimeUtc -ge $lowerBound } |
        Sort-Object LastWriteTimeUtc -Descending |
        Select-Object -First 1)[0]
}

function Get-TaC9PremiumRepairPhaseOutcome {
    param(
        [ValidateSet('DISM','SFC')][string]$Phase,
        [string]$Text
    )
    $normalized = (([string]$Text).Replace([string][char]0, '') -replace '\s+', ' ').Trim()
    $phaseMarkers = [regex]::Matches(([string]$Text).Replace([string][char]0, ''), '(?im)' + $Phase + ' RESULT:[^\r\n]+')
    if ($phaseMarkers.Count -gt 0) { $normalized = $phaseMarkers[$phaseMarkers.Count-1].Value.Trim() }
    $state = 'unknown'
    $corruptionFound = $null
    $repaired = $null
    $healthy = $false
    $message = ''
    $nativeDetail = ''
    $detailMatch = [regex]::Match($normalized, '^(?:DISM|SFC) RESULT:\s*[^\r\n]+?\s+-\s+(.+)$', 'IgnoreCase')
    if ($detailMatch.Success) { $nativeDetail = $detailMatch.Groups[1].Value.Trim() }
    $errorMatch = [regex]::Match($normalized, '(?i)\bError(?::|\s)\s*(0x[0-9a-f]+|[0-9]+)\b')
    $errorCode = if ($errorMatch.Success) { $errorMatch.Groups[1].Value } else { '' }
    if ($errorCode -match '^0x') { $errorCode = '0x' + $errorCode.Substring(2).ToUpperInvariant() }
    $restartRequired = $normalized -match '(?i)restart (?:Windows|the PC)|restart (?:is )?required'

    if ($Phase -eq 'DISM') {
        if ($normalized -match '(?i)DISM RESULT:\s*COMPLETED') {
            $message = 'DISM: The scan finished, but whether corruption was found or repaired is not confirmed. Open Logs for the Windows output.'
        } elseif ($normalized -match '(?i)DISM RESULT:\s*(?:REPAIR FAILED|WARNING|CHECK LOGS|UNCLEAR|TIMED OUT)') {
            $state = 'failed'
            $message = if ($nativeDetail) { 'DISM: ' + $nativeDetail } else { 'DISM: Windows could not complete or verify the component-store repair. Corruption status and repair status are not confirmed.' }
        } elseif ($normalized -match '(?i)DISM RESULT:\s*(?:CORRUPTION )?REPAIRED') {
            $state = 'repaired'
            $corruptionFound = $true
            $repaired = $true
            $healthy = $true
            $message = 'DISM: Windows component-store corruption was found and repaired successfully.'
        } elseif ($normalized -match '(?i)DISM RESULT:\s*CLEAN') {
            $state = 'clean'
            $corruptionFound = $false
            $repaired = $false
            $healthy = $true
            $message = 'DISM: No Windows component-store corruption was found. No repair was needed.'
        } elseif ($normalized -match '(?i)source files could not be found|repair content could not be found|DISM failed|failed processing command|Error:\s*(?:0x[0-9a-f]+|\d+)') {
            $state = 'failed'
            $errorPrefix = if ($errorCode) { 'Error ' + $errorCode + ': ' } else { '' }
            if ($errorCode -in @('0x800F0915','0x800F081F') -or $normalized -match '(?i)source files could not be found|repair content could not be found') {
                $message = 'DISM: ' + $errorPrefix + 'Windows could not find the repair files it needs. Check Windows Update access or provide a matching Windows repair source, then run DISM and SFC again.'
            } else {
                $message = 'DISM: ' + $errorPrefix + 'Windows could not complete or verify the component-store repair. Open Logs for the Windows error and repair details.'
            }
        } elseif ($normalized -match '(?i)component store is repairable|corruption (?:was )?(?:found|detected).{0,120}(?:not repaired|remains)' -and $normalized -notmatch '(?i)(?:The restore operation|RestoreHealth) completed successfully|successfully repaired') {
            $state = 'remaining'
            $corruptionFound = $true
            $repaired = $false
            $message = 'DISM: Windows component-store corruption was found, but it was not confirmed as repaired. Corruption may remain.'
        } elseif ($normalized -match '(?i)component[- ]store corruption (?:was )?(?:detected|found).{0,160}(?:successfully repaired|RestoreHealth completed successfully)|corruption repaired') {
            $state = 'repaired'
            $corruptionFound = $true
            $repaired = $true
            $healthy = $true
            $message = 'DISM: Windows component-store corruption was found and repaired successfully.'
        } elseif ($normalized -match '(?i)no (?:Windows image/)?component[- ]store corruption (?:was )?(?:reported|found|detected)|no component store corruption detected' -and $normalized -match '(?i)(?:The restore operation|RestoreHealth) completed successfully') {
            $state = 'clean'
            $corruptionFound = $false
            $repaired = $false
            $healthy = $true
            $message = 'DISM: No Windows component-store corruption was found. No repair was needed.'
        } elseif ($normalized -match '(?i)component store is repairable|corruption (?:was )?(?:found|detected).{0,120}(?:not repaired|remains)') {
            $state = 'remaining'
            $corruptionFound = $true
            $repaired = $false
            $message = 'DISM: Windows component-store corruption was found, but it was not confirmed as repaired. Corruption may remain.'
        } else {
            $message = 'DISM: The scan finished, but Windows did not provide a recognized corruption verdict. Whether corruption was found or repaired is not confirmed.'
        }
    } else {
        if ($normalized -match '(?i)SFC RESULT:\s*COMPLETED') {
            $message = 'SFC: The scan finished, but whether corruption was found or repaired is not confirmed. Open Logs for the Windows output.'
        } elseif ($normalized -match '(?i)SFC RESULT:\s*VIOLATIONS REMAIN') {
            $state = 'remaining'
            $corruptionFound = $true
            $repaired = $false
            $message = 'SFC: Protected system-file corruption was found, but some files were not repaired. Corruption remains.'
        } elseif ($normalized -match '(?i)SFC RESULT:\s*(?:SCAN FAILED|WARNING|CHECK LOGS|TIMED OUT)') {
            $state = 'failed'
            $message = if ($nativeDetail) { 'SFC: ' + $nativeDetail } else { 'SFC: Windows could not complete or verify the system-file scan. Corruption status and repair status are not confirmed.' }
        } elseif ($normalized -match '(?i)SFC RESULT:\s*(?:FILES )?REPAIRED') {
            $state = 'repaired'
            $corruptionFound = $true
            $repaired = $true
            $healthy = $true
            $message = 'SFC: Protected system-file corruption was found and repaired successfully.'
        } elseif ($normalized -match '(?i)SFC RESULT:\s*CLEAN') {
            $state = 'clean'
            $corruptionFound = $false
            $repaired = $false
            $healthy = $true
            $message = 'SFC: No protected system-file corruption was found. No repair was needed.'
        } elseif ($normalized -match '(?i)found corrupt files but was unable to fix some|unable to fix some of them|Cannot repair member file') {
            $state = 'remaining'
            $corruptionFound = $true
            $repaired = $false
            $message = 'SFC: Protected system-file corruption was found, but some files were not repaired. Corruption remains.'
        } elseif ($normalized -match '(?i)could not perform the requested operation|Windows Resource Protection could not') {
            $state = 'failed'
            $message = 'SFC: Windows could not complete or verify the system-file scan. Corruption status and repair status are not confirmed.'
        } elseif ($normalized -match '(?i)found corrupt files and successfully repaired them') {
            $state = 'repaired'
            $corruptionFound = $true
            $repaired = $true
            $healthy = $true
            $message = 'SFC: Protected system-file corruption was found and repaired successfully.'
        } elseif ($normalized -match '(?i)did not find any integrity violations') {
            $state = 'clean'
            $corruptionFound = $false
            $repaired = $false
            $healthy = $true
            $message = 'SFC: No protected system-file corruption was found. No repair was needed.'
        } else {
            $message = 'SFC: The scan finished, but Windows did not provide a recognized corruption verdict. Whether corruption was found or repaired is not confirmed.'
        }
    }

    if ($restartRequired -and $message -notmatch '(?i)restart') { $message += ' Restart Windows to finish the repair.' }
    return [pscustomobject]@{
        phase = $Phase
        state = $state
        corruptionFound = $corruptionFound
        repaired = $repaired
        healthy = $healthy
        message = $message
        errorCode = $errorCode
        restartRequired = [bool]$restartRequired
    }
}

function Get-TaC9PremiumWindowsRepairReport {
    param(
        [ValidateSet(17,18,19)][int]$Order,
        [string]$ProgressPath,
        [string]$LogsDirectory,
        [datetime]$NotBeforeUtc = [datetime]::MinValue,
        [ValidateRange(0,30000)][int]$WaitForResultMilliseconds = 0
    )
    $phaseNames = if ($Order -eq 18) { @('DISM') } elseif ($Order -eq 19) { @('SFC') } else { @('DISM','SFC') }
    $deadlineUtc = [datetime]::UtcNow.AddMilliseconds([Math]::Max(0, $WaitForResultMilliseconds))
    $outcomes = @()
    do {
        $progressText = Read-TaC9PremiumDiagnosticText -Path $ProgressPath
        $outcomes = @()
        foreach ($phase in $phaseNames) {
            $filter = if ($phase -eq 'DISM') { '18_Dism_RestoreHealth_SOLO_*.log' } else { '19_SFC_Scannow_SOLO_*.log' }
            $latestLog = Get-TaC9PremiumLatestDiagnosticLog -Directory $LogsDirectory -Filter $filter -NotBeforeUtc $NotBeforeUtc
            $logText = if ($latestLog) { Read-TaC9PremiumDiagnosticText -Path $latestLog.FullName } else { '' }
            $evidence = if ($progressText -match ($phase + ' RESULT:')) { $progressText } else { $logText }
            $outcomes += Get-TaC9PremiumRepairPhaseOutcome -Phase $phase -Text $evidence
        }
        $unknownCount = @($outcomes | Where-Object { $_.state -eq 'unknown' }).Count
        if ($unknownCount -eq 0 -or [datetime]::UtcNow -ge $deadlineUtc) { break }
        Start-Sleep -Milliseconds 250
    } while ($true)

    $completed = @($outcomes | Where-Object { $_.state -in @('unknown','failed') }).Count -eq 0
    $healthy = $completed -and @($outcomes | Where-Object { -not $_.healthy }).Count -eq 0
    $knownCorruption = @($outcomes | Where-Object { $null -ne $_.corruptionFound })
    $corruptionFound = if (@($knownCorruption | Where-Object { $_.corruptionFound }).Count -gt 0) { $true } elseif ($knownCorruption.Count -eq $outcomes.Count) { $false } else { $null }
    $repairPerformed = if (@($outcomes | Where-Object { $_.repaired -eq $true }).Count -gt 0) { $true } elseif (@($outcomes | Where-Object { $null -eq $_.repaired }).Count -gt 0) { $null } else { $false }
    $dism = @($outcomes | Where-Object { $_.phase -eq 'DISM' } | Select-Object -First 1)
    $sfc = @($outcomes | Where-Object { $_.phase -eq 'SFC' } | Select-Object -First 1)
    $verdict = if (-not $completed) {
        'unverified'
    } elseif (-not $healthy) {
        'remaining'
    } elseif ($corruptionFound -eq $true -and $repairPerformed) {
        'repaired'
    } else {
        'clean'
    }
    $verdictLabel = switch ($verdict) {
        'clean' { 'No corruption found' }
        'repaired' { 'Corruption found and repaired' }
        'remaining' { 'Corruption remains' }
        default { 'Corruption result not verified' }
    }

    return [pscustomobject]@{
        order = $Order
        completed = $completed
        healthy = $healthy
        corruptionFound = $corruptionFound
        repairPerformed = $repairPerformed
        verdict = $verdict
        verdictLabel = $verdictLabel
        restartRequired = @($outcomes | Where-Object { $_.restartRequired }).Count -gt 0
        summary = (@($outcomes | ForEach-Object { $_.message }) -join ' ')
        dism = if ($dism.Count -gt 0) { $dism[0] } else { $null }
        sfc = if ($sfc.Count -gt 0) { $sfc[0] } else { $null }
    }
}

function Complete-TaC9PremiumWindowsRepairReport {
    param([Parameter(Mandatory=$true)]$Report, [int]$RunnerExitCode)
    $Report | Add-Member -NotePropertyName runnerExitCode -NotePropertyValue $RunnerExitCode -Force
    if ($RunnerExitCode -notin @(0,3010)) {
        $Report.completed = $false
        $Report.healthy = $false
        $Report.verdict = 'unverified'
        $Report.verdictLabel = 'Corruption result not verified'
        $Report.summary = 'Windows repair runner exited with code ' + $RunnerExitCode + '. ' + $Report.summary
    } elseif ($RunnerExitCode -eq 3010) {
        $Report.restartRequired = $true
        if ($Report.summary -notmatch '(?i)restart') { $Report.summary += ' Restart Windows to finish the repair.' }
    }
    return $Report
}

function Wait-TaC9PremiumProcess {
    param(
        [Parameter(Mandatory=$true)]$Process,
        [string]$RetainedProgressPath = '',
        [string]$StartStage = 'Running premium engine',
        [string]$StartDetail = 'The premium workspace will remain open until the operation finishes.'
    )
    Write-TaC9PremiumChildProgress 8 $StartStage $StartDetail
    $personalProgress = (Get-TaC9PremiumArg 'premium-action') -in @('apply-personal','restore-personal','apply-old-personal','restore-old-personal')
    $retainedCursor = @{ Offset = [long]0 }
    $lastLine = ''
    $reportedResultLines = @()
    while ($null -ne $Process -and -not $Process.HasExited) {
        if ($personalProgress) {
            Publish-TaC9PremiumPersonalProgress -Path $RetainedProgressPath -Cursor $retainedCursor
        } elseif (-not [string]::IsNullOrWhiteSpace($RetainedProgressPath) -and (Test-Path -LiteralPath $RetainedProgressPath -PathType Leaf)) {
            try {
                $line = Get-Content -LiteralPath $RetainedProgressPath -Tail 1 -ErrorAction SilentlyContinue
                if (-not [string]::IsNullOrWhiteSpace($line) -and $line -ne $lastLine) {
                    $lastLine = [string]$line
                    if ($lastLine -match '^(?i)IMAGE_RESULT\|') { $reportedResultLines += $lastLine }
                    $mapped = ConvertFrom-TaC9RetainedProgress -Line $lastLine
                    if ($mapped) { Write-TaC9PremiumChildProgress $mapped.Percent $mapped.Stage $mapped.Detail }
                }
            } catch {}
        }
        Start-Sleep -Milliseconds 180
        try { $Process.Refresh() } catch {}
    }
    if ($null -eq $Process) { return 7 }
    if ($personalProgress) {
        # A short-lived worker can write every event after the last poll.
        Publish-TaC9PremiumPersonalProgress -Path $RetainedProgressPath -Cursor $retainedCursor
    } elseif (-not [string]::IsNullOrWhiteSpace($RetainedProgressPath) -and (Test-Path -LiteralPath $RetainedProgressPath -PathType Leaf)) {
        try {
            $finalResults = @(Get-Content -LiteralPath $RetainedProgressPath -ErrorAction SilentlyContinue | Where-Object { $_ -match '^(?i)IMAGE_RESULT\|' } | Select-Object -Unique)
            foreach ($resultLine in $finalResults) {
                if ($reportedResultLines -contains [string]$resultLine) { continue }
                $mapped = ConvertFrom-TaC9RetainedProgress -Line ([string]$resultLine)
                if ($mapped) {
                    Write-TaC9PremiumChildProgress $mapped.Percent $mapped.Stage $mapped.Detail
                    Start-Sleep -Milliseconds 220
                }
            }
        } catch {}
    }
    try { return [int]$Process.ExitCode } catch { return 7 }
}

function Start-TaC9PremiumPowerShellRunner {
    param([Parameter(Mandatory=$true)][string]$RunnerPath, [string]$RetainedProgressPath = '')
    if (-not (Test-Path -LiteralPath $RunnerPath -PathType Leaf)) { throw "Runner was not created: $RunnerPath" }
    $psExe = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    if (-not (Test-Path -LiteralPath $psExe -PathType Leaf)) { $psExe = 'powershell.exe' }
    $arguments = '-NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -WindowStyle Hidden -File "' + ([string]$RunnerPath).Replace('"','\"') + '"'
    $process = Start-Process -FilePath $psExe -ArgumentList $arguments -WorkingDirectory (Split-Path -Parent $RunnerPath) -WindowStyle Hidden -PassThru -ErrorAction Stop
    return (Wait-TaC9PremiumProcess -Process $process -RetainedProgressPath $RetainedProgressPath)
}

function Get-TaC9PremiumAction {
    return (Get-TaC9PremiumArg 'premium-action').Trim().ToLowerInvariant()
}
