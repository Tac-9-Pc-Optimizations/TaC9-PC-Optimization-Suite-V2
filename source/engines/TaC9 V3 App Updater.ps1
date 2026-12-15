# TAC9_STABLE_COMPILED_LICENSE_GUARD_BEGIN
function Get-TaC9GuardSha256 {
    param([string]$Text)
    $sha = [Security.Cryptography.SHA256]::Create()
    try {
        $bytes = [Text.Encoding]::UTF8.GetBytes([string]$Text)
        return (($sha.ComputeHash($bytes) | ForEach-Object { $_.ToString('x2') }) -join '').ToUpperInvariant()
    } finally {
        try { $sha.Dispose() } catch {}
    }
}

function Get-TaC9GuardHmacSha256 {
    param([string]$Text, [byte[]]$Key)
    $hmac = [Security.Cryptography.HMACSHA256]::new($Key)
    try {
        $bytes = [Text.Encoding]::UTF8.GetBytes([string]$Text)
        return (($hmac.ComputeHash($bytes) | ForEach-Object { $_.ToString('x2') }) -join '').ToUpperInvariant()
    } finally {
        try { $hmac.Dispose() } catch {}
    }
}

function Test-TaC9GuardFixedTimeText {
    param([string]$Left, [string]$Right)
    if ($null -eq $Left -or $null -eq $Right -or $Left.Length -ne $Right.Length) { return $false }
    $difference = 0
    for ($index = 0; $index -lt $Left.Length; $index++) {
        $difference = $difference -bor ([int]$Left[$index] -bxor [int]$Right[$index])
    }
    return ($difference -eq 0)
}

function Get-TaC9GuardHwid {
    $parts = New-Object Collections.Generic.List[string]
    try { $parts.Add('MachineGuid=' + (Get-ItemPropertyValue 'HKLM:\SOFTWARE\Microsoft\Cryptography' -Name 'MachineGuid' -ErrorAction Stop)) } catch {}
    try { $parts.Add('UUID=' + (Get-CimInstance Win32_ComputerSystemProduct -ErrorAction Stop).UUID) } catch {}
    try { $parts.Add('BIOS=' + (Get-CimInstance Win32_BIOS -ErrorAction Stop).SerialNumber) } catch {}
    try { $parts.Add('BOARD=' + (Get-CimInstance Win32_BaseBoard -ErrorAction Stop).SerialNumber) } catch {}
    try { $parts.Add('CPU=' + (Get-CimInstance Win32_Processor -ErrorAction Stop | Select-Object -First 1).ProcessorId) } catch {}
    try {
        $disk = Get-CimInstance Win32_DiskDrive -ErrorAction Stop | Sort-Object Index | Select-Object -First 1
        if ($disk) { $parts.Add('DISK=' + $disk.SerialNumber) }
    } catch {}
    if ($parts.Count -eq 0) {
        $parts.Add('FallbackComputer=' + $env:COMPUTERNAME)
        $parts.Add('FallbackUser=' + $env:USERNAME)
    }
    return Get-TaC9GuardSha256 (($parts | Where-Object { $_ }) -join '|')
}

# Compatibility helpers retained for the migrated Windows action engine.
function TaC9-FastSHA256Text {
    param([string]$Text)
    return Get-TaC9GuardSha256 $Text
}

function TaC9-FindRoot {
    param([string]$Start)
    $candidates = New-Object Collections.Generic.List[string]
    foreach ($candidate in @($env:TAC9_BUNDLE_ROOT, $Start, [AppDomain]::CurrentDomain.BaseDirectory, (Get-Location).Path)) {
        if (-not [string]::IsNullOrWhiteSpace([string]$candidate)) { $candidates.Add([string]$candidate) }
    }
    foreach ($candidate in $candidates) {
        try {
            $directory = [IO.DirectoryInfo]::new([IO.Path]::GetFullPath($candidate))
            for ($index = 0; $index -lt 16 -and $null -ne $directory; $index++) {
                if (Test-Path -LiteralPath (Join-Path $directory.FullName 'Apps') -PathType Container) { return $directory.FullName }
                $directory = $directory.Parent
            }
        } catch {}
    }
    return [AppDomain]::CurrentDomain.BaseDirectory.TrimEnd('\')
}

function TaC9-GetSavedLicenseKeyFast {
    param([string]$Root)
    $licenseFile = Join-Path $env:LOCALAPPDATA 'TaC9\License\license.tac9'
    try {
        if (Test-Path -LiteralPath $licenseFile -PathType Leaf) {
            $record = Get-Content -LiteralPath $licenseFile -Raw | ConvertFrom-Json
            if ($record.protected_key) {
                Add-Type -AssemblyName System.Security -ErrorAction SilentlyContinue
                $cipher = [Convert]::FromBase64String(([string]$record.protected_key).Trim())
                $entropy = [Text.Encoding]::UTF8.GetBytes('TaC9-License-v49')
                $plain = [Security.Cryptography.ProtectedData]::Unprotect($cipher, $entropy, [Security.Cryptography.DataProtectionScope]::CurrentUser)
                try { return ([Text.Encoding]::UTF8.GetString($plain)).Trim() }
                finally {
                    if ($plain) { [Array]::Clear($plain, 0, $plain.Length) }
                    if ($cipher) { [Array]::Clear($cipher, 0, $cipher.Length) }
                }
            }
            if ($record.license_key) { return ([string]$record.license_key).Trim() }
        }
    } catch {}
    if (-not [string]::IsNullOrWhiteSpace($Root)) {
        foreach ($path in @((Join-Path $Root 'license.tac9'), (Join-Path $Root 'License\Runtime\license.tac9'))) {
            try {
                if (Test-Path -LiteralPath $path -PathType Leaf) {
                    $record = Get-Content -LiteralPath $path -Raw | ConvertFrom-Json
                    if ($record.license_key) { return ([string]$record.license_key).Trim() }
                }
            } catch {}
        }
    }
    return ''
}

function TaC9-GetHWIDFast {
    return Get-TaC9GuardHwid
}

function Get-TaC9GuardArgument {
    param([object[]]$Values, [string]$Name)
    for ($index = 0; $index -lt ($Values.Count - 1); $index++) {
        if (([string]$Values[$index]).TrimStart('-') -eq $Name.TrimStart('-')) { return [string]$Values[$index + 1] }
    }
    return ''
}

function Get-TaC9GuardRuntimeKey {
    param([object]$Record)
    Add-Type -AssemblyName System.Security -ErrorAction SilentlyContinue
    $packagePid = 0
    $parsedBuildId = [Guid]::Empty
    if (-not [int]::TryParse([string]$Record.package_pid, [ref]$packagePid) -or $packagePid -le 0) { throw 'The protected package process is invalid.' }
    if (-not [Guid]::TryParse([string]$Record.build_id, [ref]$parsedBuildId)) { throw 'The protected package build identity is invalid.' }
    $packagePath = [IO.Path]::GetFullPath([string]$Record.package_exe)
    if (-not (Test-Path -LiteralPath $packagePath -PathType Leaf)) { throw 'The protected package EXE is unavailable.' }
    $packageProcess = Get-Process -Id $packagePid -ErrorAction Stop
    try {
        if ($packageProcess.HasExited) { throw 'The protected package process has ended.' }
        $runningPath = [IO.Path]::GetFullPath([string]$packageProcess.Path)
        if (-not [string]::Equals($runningPath, $packagePath, [StringComparison]::OrdinalIgnoreCase)) { throw 'The protected package process does not match this ticket.' }
    } finally {
        try { $packageProcess.Dispose() } catch {}
    }
    $pathHash = Get-TaC9GuardSha256 $packagePath.ToUpperInvariant()
    if (-not (Test-TaC9GuardFixedTimeText $pathHash ([string]$Record.package_exe_hash))) { throw 'The protected package path identity is invalid.' }
    $cipher = [Convert]::FromBase64String([string]$Record.protected_session)
    $entropy = [Text.Encoding]::UTF8.GetBytes(([string]$Record.build_id + '|TaC9.Runtime.Authorization.v1'))
    $sessionBytes = [Security.Cryptography.ProtectedData]::Unprotect($cipher, $entropy, [Security.Cryptography.DataProtectionScope]::CurrentUser)
    try {
        if ($sessionBytes.Length -ne 32) { throw 'The protected package session is invalid.' }
        $sessionText = [Convert]::ToBase64String($sessionBytes)
        if (-not (Test-TaC9GuardFixedTimeText (Get-TaC9GuardSha256 $sessionText) ([string]$Record.runtime_session_hash))) {
            throw 'The protected package session identity is invalid.'
        }
        $derivation = "$sessionText|$packagePid|$($Record.build_id)|TaC9.Runtime.Authorization.v1"
        $sha = [Security.Cryptography.SHA256]::Create()
        try { return ,$sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($derivation)) }
        finally { try { $sha.Dispose() } catch {} }
    } finally {
        if ($sessionBytes) { [Array]::Clear($sessionBytes, 0, $sessionBytes.Length) }
        if ($cipher) { [Array]::Clear($cipher, 0, $cipher.Length) }
    }
}

function Test-TaC9StableLauncherAuthorization {
    param([string]$AppId, [string]$TicketPath)
    if ([string]::IsNullOrWhiteSpace($TicketPath)) { return $false }
    $fullTicketPath = ''
    try {
        $ticketRoot = [IO.Path]::GetFullPath((Join-Path $env:LOCALAPPDATA 'TaC9\License\LaunchTickets')).TrimEnd('\') + '\'
        $fullTicketPath = [IO.Path]::GetFullPath($TicketPath)
        if (-not $fullTicketPath.StartsWith($ticketRoot, [StringComparison]::OrdinalIgnoreCase)) { return $false }
        if (-not (Test-Path -LiteralPath $fullTicketPath -PathType Leaf)) { return $false }
        $record = Get-Content -LiteralPath $fullTicketPath -Raw | ConvertFrom-Json
        if ([string]$record.app_id -ne [string]$AppId) { return $false }
        $expires = [DateTimeOffset]::Parse([string]$record.expires_at)
        $now = [DateTimeOffset]::UtcNow
        if ($now -gt $expires -or $expires -gt $now.AddMinutes(5)) { return $false }
        $runtimeKey = Get-TaC9GuardRuntimeKey -Record $record
        try {
            $canonical = "$AppId|$($record.hwid_hash)|$($record.license_key_hash)|$($record.expires_at)|$($record.nonce)|$($record.runtime_session_hash)|$($record.package_pid)|$($record.build_id)|$($record.package_exe_hash)"
            $expected = Get-TaC9GuardHmacSha256 -Text $canonical -Key $runtimeKey
            return (Test-TaC9GuardFixedTimeText $expected ([string]$record.token))
        } finally {
            if ($runtimeKey) { [Array]::Clear($runtimeKey, 0, $runtimeKey.Length) }
        }
    } catch {
        return $false
    } finally {
        if (-not [string]::IsNullOrWhiteSpace($fullTicketPath)) {
            try { Remove-Item -LiteralPath $fullTicketPath -Force -ErrorAction SilentlyContinue } catch {}
        }
    }
}

$taC9GuardTicket = Get-TaC9GuardArgument -Values @($args) -Name 'premium-ticket-file'
if (-not (Test-TaC9StableLauncherAuthorization -AppId 'windows' -TicketPath $taC9GuardTicket)) {
    if ([string]::IsNullOrWhiteSpace((Get-TaC9GuardArgument -Values @($args) -Name 'premium-action'))) {
        try {
            Add-Type -AssemblyName System.Windows.Forms -ErrorAction SilentlyContinue
            [System.Windows.Forms.MessageBox]::Show(
                "Open App Updater from the official protected TaC9 suite.",
                'TaC9 Protected Runtime',
                [System.Windows.Forms.MessageBoxButtons]::OK,
                [System.Windows.Forms.MessageBoxIcon]::Error) | Out-Null
        } catch {}
    }
    exit 66
}
# TAC9_STABLE_COMPILED_LICENSE_GUARD_END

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

# TaC9 App Updater. Importing this file defines functions only.
# Uses the pinned Microsoft.WinGet.Client objects; never parses console tables.
# No boot task, scheduled service, Store restoration, or implicit engine repair.

function Get-TaC9AppUpdaterValue {
    param($Object,[string]$Name,$Default=$null)
    if ($null -ne $Object -and $Object.PSObject.Properties[$Name]) { return $Object.$Name }
    return $Default
}
function ConvertTo-TaC9AppUpdaterText {
    param($Value,[int]$Limit=220)
    $s=([string]$Value -replace '[\x00-\x1f\x7f-\x9f\u202a-\u202e\u2066-\u2069]',' ').Trim()
    if($s.Length -gt $Limit){$s=$s.Substring(0,$Limit)}
    return $s
}
function Test-TaC9AppUpdaterId {
    param([string]$Id)
    return ($Id -cmatch '^[A-Za-z0-9][A-Za-z0-9._+()-]{0,199}$')
}
function Assert-TaC9AppUpdaterPath {
    param([string]$Path,[string]$Root)
    $base=[IO.Path]::GetFullPath($Root).TrimEnd('\')
    $full=[IO.Path]::GetFullPath($Path)
    if($full -ine $base -and -not $full.StartsWith($base+'\',[StringComparison]::OrdinalIgnoreCase)){throw 'App Updater path is outside its workspace.'}
    $cursor=$full
    while($cursor -and ($cursor -ieq $base -or $cursor.StartsWith($base+'\',[StringComparison]::OrdinalIgnoreCase))){
        if(Test-Path -LiteralPath $cursor){if(((Get-Item -LiteralPath $cursor -Force -ErrorAction Stop).Attributes -band [IO.FileAttributes]::ReparsePoint)-ne0){throw 'Linked App Updater files are not supported.'}}
        $cursor=Split-Path $cursor -Parent
    }
    return $full
}
function Write-TaC9AppUpdaterJson {
    param([string]$Path,$Value)
    $directory=Split-Path $Path -Parent
    New-Item -ItemType Directory -Path $directory -Force -ErrorAction Stop | Out-Null
    $temp=Join-Path $directory ([IO.Path]::GetFileName($Path)+'.'+[guid]::NewGuid().ToString('N')+'.tmp')
    try{[IO.File]::WriteAllText($temp,($Value|ConvertTo-Json -Depth 14),[Text.UTF8Encoding]::new($false)); Move-Item -LiteralPath $temp -Destination $Path -Force -ErrorAction Stop}
    finally{if(Test-Path -LiteralPath $temp){Remove-Item -LiteralPath $temp -Force -ErrorAction SilentlyContinue}}
}
function Read-TaC9AppUpdaterJson {
    param([string]$Path,[long]$Limit=4194304)
    if((Get-Item -LiteralPath $Path -ErrorAction Stop).Length -gt $Limit){throw 'App Updater data exceeds its supported size.'}
    return (Get-Content -LiteralPath $Path -Raw -ErrorAction Stop|ConvertFrom-Json -ErrorAction Stop)
}
function Write-TaC9AppUpdaterEvent {
    param([string]$LogPath,[string]$ProgressPath,[string]$Phase,[string]$Message,[string]$Id='',[int]$Current=0,[int]$Total=0)
    $event=[ordered]@{time=[datetime]::UtcNow.ToString('o');phase=$Phase;id=(ConvertTo-TaC9AppUpdaterText $Id 200);message=(ConvertTo-TaC9AppUpdaterText $Message 600);current=$Current;total=$Total}
    $line=($event|ConvertTo-Json -Compress)+[Environment]::NewLine
    if($LogPath){[IO.File]::AppendAllText($LogPath,$line,[Text.UTF8Encoding]::new($false))}
    if($ProgressPath -and $ProgressPath -ine $LogPath){[IO.File]::AppendAllText($ProgressPath,$line,[Text.UTF8Encoding]::new($false))}
}
function Send-TaC9AppUpdaterProgress {
    param([scriptblock]$OnProgress,[int]$Percent,[string]$Stage,[string]$Detail,[string]$State='running',[int]$Current=0,[int]$Total=0)
    if($OnProgress){& $OnProgress ([pscustomobject]@{percent=$Percent;stage=$Stage;detail=$Detail;state=$State;stepIndex=$Current;stepTotal=$Total}) | Out-Null}
}
function Get-TaC9AppUpdaterExcludedIds {
    param([string]$StateRoot)
    $file=Assert-TaC9AppUpdaterPath (Join-Path $StateRoot 'exclusions.json') $StateRoot
    if(-not(Test-Path -LiteralPath $file)){return @()}
    $data=Read-TaC9AppUpdaterJson $file 262144
    $ids=@(Get-TaC9AppUpdaterValue $data 'excludedIds' @())
    if($ids.Count -gt 1000 -or @($ids|Where-Object {-not(Test-TaC9AppUpdaterId ([string]$_))}).Count){throw 'Saved app exclusions are invalid. Review the saved exclusions file before updating.'}
    return @($ids|Sort-Object -Unique)
}
function Import-TaC9AppUpdaterEngine {
    param([string]$EngineRoot)
    if($PSVersionTable.PSEdition -ne 'Desktop' -or $PSVersionTable.PSVersion -lt [version]'5.1'){throw 'The App Updater worker requires Windows PowerShell 5.1.'}
    $manifestPath=Assert-TaC9AppUpdaterPath (Join-Path $EngineRoot 'tac9-engine-manifest.json') $EngineRoot
    if((Get-FileHash -LiteralPath $manifestPath -Algorithm SHA256 -ErrorAction Stop).Hash -cne 'AEFD066FD13FCE7FEAEAB24F49DC65C0B97E981679516B3BE22C20EDFD64DA3B'){throw 'The bundled Microsoft WinGet engine manifest failed verification.'}
    $manifest=Read-TaC9AppUpdaterJson $manifestPath
    foreach($entry in $manifest.files){
        $path=Assert-TaC9AppUpdaterPath (Join-Path $EngineRoot $entry.path) $EngineRoot
        if((Get-FileHash -LiteralPath $path -Algorithm SHA256 -ErrorAction Stop).Hash -ine $entry.sha256){throw 'A bundled Microsoft WinGet engine file failed verification.'}
    }
    $dll=Join-Path $EngineRoot 'net48\Microsoft.WinGet.Client.Cmdlets.dll'
    $signature=Get-AuthenticodeSignature -LiteralPath $dll -ErrorAction Stop
    if($signature.Status -ne 'Valid' -or $signature.SignerCertificate.Subject -notmatch '(^|, )O=Microsoft Corporation(,|$)'){throw 'The bundled Microsoft WinGet engine signature is not valid.'}
    Import-Module -Name (Join-Path $EngineRoot 'Microsoft.WinGet.Client.psd1') -Force -ErrorAction Stop -WarningAction SilentlyContinue
}
function Get-TaC9AppUpdaterPreflight {
    param([string]$EngineRoot)
    $r=[ordered]@{ready=$false;code='unavailable';message='WinGet is unavailable.';engineVersion='1.29.380';wingetVersion='';setupAllowed=$false;setupPlan=@();storeRequired=$false;coverage='Installed apps matched to the official winget catalog only. Store-only, unrecognized, unknown-version and unsupported apps are not updated.'}
    if([Environment]::OSVersion.Version.Build -lt 17763){$r.code='windows-not-supported';$r.message='WinGet requires Windows 10 version 1809 or later.';return [pscustomobject]$r}
    if([Security.Principal.WindowsIdentity]::GetCurrent().IsSystem){$r.code='user-context-required';$r.message='Open the Suite in the signed-in customer Windows account, not SYSTEM.';return [pscustomobject]$r}
    try{
        $session=[Diagnostics.Process]::GetCurrentProcess().SessionId
        foreach($explorer in @(Get-CimInstance Win32_Process -Filter "Name='explorer.exe'" -ErrorAction Stop|Where-Object SessionId -eq $session)){
            $owner=Invoke-CimMethod -InputObject $explorer -MethodName GetOwnerSid -ErrorAction Stop
            if($owner.Sid -and $owner.Sid -cne [Security.Principal.WindowsIdentity]::GetCurrent().User.Value){$r.code='user-context-required';$r.message='Open the Suite using the signed-in customer Windows account. This process is running under a different user, so installed apps and pins would not match.';return [pscustomobject]$r}
        }
    }catch{$r.code='user-context-unconfirmed';$r.message='The signed-in user context could not be checked. Restart the Suite in the customer Windows session.';return [pscustomobject]$r}
    try{Import-TaC9AppUpdaterEngine $EngineRoot}catch{$r.code='engine-unavailable';$r.message='The bundled WinGet engine or a Windows dependency could not load. Reinstall the complete Suite or review the App Updater log.';return [pscustomobject]$r}
    $package=Get-AppxPackage -Name Microsoft.DesktopAppInstaller -ErrorAction SilentlyContinue|Select-Object -First 1
    if(-not $package){
        $r.code='winget-missing';$r.message='Microsoft App Installer / WinGet is not registered for this Windows user. The Microsoft Store app is not required.';$r.setupAllowed=$true
    }else{
        try{$v=([string](Get-WinGetVersion -ErrorAction Stop)).TrimStart('v');$r.wingetVersion=$v;if([version]$v -lt [version]'1.29.380'){ $r.code='winget-outdated';$r.message='This App Updater requires WinGet 1.29.380 or later.';$r.setupAllowed=$true }}catch{$r.code='winget-unavailable';$r.message='WinGet is registered but could not start. An App Installer repair may be required.';$r.setupAllowed=$true}
        if(-not $r.setupAllowed){
            try{
                $source=@(Get-WinGetSource -ErrorAction Stop|Where-Object {$_.Name -ceq 'winget'})
                if($source.Count -ne 1 -or ([string]$source[0].Argument).TrimEnd('/') -cne 'https://cdn.winget.microsoft.com/cache' -or [string]$source[0].Type -cne 'Microsoft.PreIndexed.Package'){ $r.code='source-unavailable';$r.message='The official winget source is missing or has been changed. Review WinGet sources manually; the Suite will not replace your source settings.' }
                else{$r.ready=$true;$r.code='ready';$r.message='WinGet is ready. Microsoft Store UI is not required.'}
            }catch{$r.code='source-unavailable';$r.message='WinGet could not read its sources. Check the connection and WinGet source configuration, then scan again.'}
        }
    }
    if($r.setupAllowed){$r.setupPlan=@('Download the official stable Microsoft App Installer 1.29.380 bundle and its dependencies from microsoft/winget-cli.','Verify pinned SHA-256 checksums and Microsoft signatures before installation.','Register App Installer and its required Microsoft frameworks for this Windows user. Microsoft Store is not installed or restored.','No Windows services, security policies, update-blocking settings or restart settings are changed.')}
    return [pscustomobject]$r
}

function Set-TaC9AppUpdaterExclusions {
    param([string]$StateRoot,$Request)
    $scan=Read-TaC9AppUpdaterScan $StateRoot ([string](Get-TaC9AppUpdaterValue $Request 'scanId' ''))
    $requested=@(Get-TaC9AppUpdaterValue $Request 'excludedIds' @())
    $previous=@(Get-TaC9AppUpdaterExcludedIds $StateRoot)
    if($requested.Count -gt 1000 -or @($requested|Sort-Object -Unique).Count -ne $requested.Count){throw 'Invalid app exclusions.'}
    foreach($id in $requested){if(-not(Test-TaC9AppUpdaterId ([string]$id)) -or ($id -notin @($scan.apps.id) -and $id -notin $previous)){throw 'An exclusion does not match the current app scan.'}}
    # Preserve preferences for apps temporarily absent from this scan.
    $ids=@((@($previous|Where-Object {$_ -notin @($scan.apps.id)})+$requested)|Sort-Object -Unique)
    Write-TaC9AppUpdaterJson (Assert-TaC9AppUpdaterPath (Join-Path $StateRoot 'exclusions.json') $StateRoot) ([ordered]@{schemaVersion=1;excludedIds=$ids;updatedUtc=[datetime]::UtcNow.ToString('o')})
    foreach($app in $scan.apps){
        $app.excluded=($app.id -in $ids)
        if($app.excluded -and ($app.status -eq 'available' -or $app.status -eq 'excluded')){$app.eligible=$false;$app.status='excluded';$app.reason='Excluded by your saved App Updater preference.'}
        elseif(-not $app.excluded -and $app.status -eq 'excluded'){$app.eligible=$true;$app.status='available';$app.reason='Update available. Eligibility will be checked again before updating.'}
    }
    Write-TaC9AppUpdaterJson (Join-Path $StateRoot 'last-scan.json') $scan
    return [pscustomobject]@{success=$true;message='App exclusions saved.';scanId=$scan.scanId;apps=@($scan.apps);excludedIds=$ids;preflight=(Get-TaC9AppUpdaterValue $scan 'preflight');coverage=(Get-TaC9AppUpdaterValue $scan 'coverage' 'Installed apps matched to the official winget catalog only.');account=[Security.Principal.WindowsIdentity]::GetCurrent().Name}
}

function Get-TaC9AppUpdaterSetupSpecification {
    return [pscustomobject]@{
        version='1.29.380';baseUrl='https://github.com/microsoft/winget-cli/releases/download/v1.29.380/'
        bundleName='Microsoft.DesktopAppInstaller_8wekyb3d8bbwe.msixbundle';bundleSha256='65DEA9C01CE08EE7B763366B27C0E651F97DB857C11CA9B9C301826C10092F2E'
        dependenciesName='DesktopAppInstaller_Dependencies.zip';dependenciesSha256='BA875AFE9D190F61218985AC0292A99D1DB710BF93E13C68944CA9D89F0D82D1'
        allowedDependencies=@('Microsoft.VCLibs.140.00','Microsoft.VCLibs.140.00.UWPDesktop','Microsoft.WindowsAppRuntime.1.8')
    }
}
function Save-TaC9AppUpdaterOfficialDownload {
    param([string]$Uri,[string]$Path,[string]$Sha256)
    if($Uri -cnotmatch '^https://github\.com/microsoft/winget-cli/releases/download/v1\.29\.380/(Microsoft\.DesktopAppInstaller_8wekyb3d8bbwe\.msixbundle|DesktopAppInstaller_Dependencies\.zip)$'){throw 'Setup download is not an approved Microsoft release asset.'}
    if(Test-Path -LiteralPath $Path){if((Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash -ieq $Sha256){return}}
    [Net.ServicePointManager]::SecurityProtocol=[Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    Invoke-WebRequest -Uri $Uri -OutFile $Path -UseBasicParsing -TimeoutSec 600 -MaximumRedirection 5 -ErrorAction Stop
    if((Get-FileHash -LiteralPath $Path -Algorithm SHA256 -ErrorAction Stop).Hash -ine $Sha256){throw 'The Microsoft setup download checksum did not match. Nothing was installed.'}
}
function Get-TaC9AppUpdaterPackageIdentity {
    param([string]$Path,[switch]$Bundle)
    Add-Type -AssemblyName System.IO.Compression.FileSystem -ErrorAction Stop
    $zip=[IO.Compression.ZipFile]::OpenRead($Path)
    try{
        $name=if($Bundle){'AppxMetadata/AppxBundleManifest.xml'}else{'AppxManifest.xml'}
        $entry=$zip.GetEntry($name);if(-not $entry -or $entry.Length -gt 2097152){throw 'The Microsoft package manifest is unavailable.'}
        $stream=$entry.Open();$reader=[IO.StreamReader]::new($stream)
        try{$settings=[Xml.XmlReaderSettings]::new();$settings.DtdProcessing=[Xml.DtdProcessing]::Prohibit;$xmlReader=[Xml.XmlReader]::Create($reader,$settings);$xml=[Xml.XmlDocument]::new();$xml.XmlResolver=$null;$xml.Load($xmlReader)}finally{if($xmlReader){$xmlReader.Dispose()};$reader.Dispose();$stream.Dispose()}
        return $xml.DocumentElement.Identity
    }finally{$zip.Dispose()}
}
function Assert-TaC9AppUpdaterMicrosoftPackage {
    param([string]$Path,[string[]]$AllowedNames,[switch]$Bundle)
    $signature=Get-AuthenticodeSignature -LiteralPath $Path -ErrorAction Stop
    if($signature.Status -ne 'Valid' -or $signature.SignerCertificate.Subject -notmatch '(^|, )O=Microsoft Corporation(,|$)'){throw 'A Microsoft setup package signature failed validation. Nothing was installed.'}
    $identity=Get-TaC9AppUpdaterPackageIdentity $Path -Bundle:$Bundle
    if([string]$identity.Name -cnotin $AllowedNames -or [string]$identity.Publisher -cne 'CN=Microsoft Corporation, O=Microsoft Corporation, L=Redmond, S=Washington, C=US'){throw 'The setup package identity is not approved. Nothing was installed.'}
    return $identity
}
function Invoke-TaC9AppUpdaterSetup {
    param([string]$StateRoot,[string]$EngineRoot,$Request,[string]$LogPath,[string]$ProgressPath)
    if((Get-TaC9AppUpdaterValue $Request 'confirmSetup' $false) -ne $true){throw 'Approve the separate Microsoft WinGet setup plan before installing prerequisites.'}
    $before=Get-TaC9AppUpdaterPreflight $EngineRoot
    if($before.ready){return [pscustomobject]@{success=$true;message='WinGet is already ready. No setup changes were made.';preflight=$before}}
    if(-not $before.setupAllowed){return [pscustomobject]@{success=$false;message=$before.message;preflight=$before}}
    $spec=Get-TaC9AppUpdaterSetupSpecification
    $setupRoot=Assert-TaC9AppUpdaterPath (Join-Path $StateRoot ('setup-'+[guid]::NewGuid().ToString('N'))) $StateRoot
    New-Item -ItemType Directory -Path $setupRoot -ErrorAction Stop|Out-Null
    $bundle=Join-Path $setupRoot $spec.bundleName;$archive=Join-Path $setupRoot $spec.dependenciesName
    Write-TaC9AppUpdaterEvent $LogPath $ProgressPath 'setup-download' 'Downloading the approved stable Microsoft App Installer bundle and dependencies. No packages have been installed.'
    Save-TaC9AppUpdaterOfficialDownload ($spec.baseUrl+$spec.bundleName) $bundle $spec.bundleSha256
    Save-TaC9AppUpdaterOfficialDownload ($spec.baseUrl+$spec.dependenciesName) $archive $spec.dependenciesSha256
    $null=Assert-TaC9AppUpdaterMicrosoftPackage $bundle @('Microsoft.DesktopAppInstaller') -Bundle
    $architecture=if($env:PROCESSOR_ARCHITECTURE -eq 'ARM64' -or $env:PROCESSOR_ARCHITEW6432 -eq 'ARM64'){'arm64'}elseif([Environment]::Is64BitOperatingSystem){'x64'}else{'x86'}
    $dependencies=[Collections.Generic.List[string]]::new()
    $zip=[IO.Compression.ZipFile]::OpenRead($archive)
    try{
        foreach($entry in $zip.Entries){
            # Extract only the current architecture and neutral appx/msix
            # packages, with exact relative names and no archive path traversal.
            if($entry.FullName -notmatch ('^(?:'+$architecture+'|neutral)/[A-Za-z0-9._-]+\.(appx|msix)$')){continue}
            $file=Assert-TaC9AppUpdaterPath (Join-Path $setupRoot ([IO.Path]::GetFileName($entry.FullName))) $setupRoot
            [IO.Compression.ZipFileExtensions]::ExtractToFile($entry,$file,$false)
            $identity=Assert-TaC9AppUpdaterMicrosoftPackage $file $spec.allowedDependencies
            if([string]$identity.ProcessorArchitecture -notin @($architecture,'neutral')){throw 'A Microsoft dependency architecture did not match this PC.'}
            $dependencies.Add($file)
        }
    }finally{$zip.Dispose()}
    if($dependencies.Count -lt 1){throw 'The official archive did not contain supported dependencies. Nothing was installed.'}
    Write-TaC9AppUpdaterEvent $LogPath $ProgressPath 'setup-register' 'All downloaded packages passed checksum, signature and identity checks. Registering Microsoft App Installer and required frameworks for this user.'
    # No ForceApplicationShutdown, ForceUpdateFromAnyVersion, service changes,
    # Store package, OS update settings, or automatic restart.
    $script:TaC9AppUpdaterMutationStarted=$true
    Add-AppxPackage -Path $bundle -DependencyPath $dependencies.ToArray() -ErrorAction Stop
    $script:TaC9AppUpdaterMutationStarted=$false
    # Only these known download files are disposable after registration returns
    # successfully. Never recurse into a customer directory or follow a link.
    foreach($file in @($bundle,$archive)+@($dependencies.ToArray())){try{$safe=Assert-TaC9AppUpdaterPath $file $setupRoot;Remove-Item -LiteralPath $safe -Force -ErrorAction Stop}catch{}}
    try{$safe=Assert-TaC9AppUpdaterPath $setupRoot $StateRoot;Remove-Item -LiteralPath $safe -ErrorAction Stop}catch{}
    return [pscustomobject]@{success=$true;message='Microsoft App Installer setup completed. Scan again to verify WinGet and list app updates.';setupCompleted=$true;restartRequired=$false}
}
function ConvertTo-TaC9AppUpdaterRow {
    param($Package,[string[]]$ExcludedIds=@())
    $id=ConvertTo-TaC9AppUpdaterText (Get-TaC9AppUpdaterValue $Package 'Id') 200
    $name=ConvertTo-TaC9AppUpdaterText (Get-TaC9AppUpdaterValue $Package 'Name')
    $installed=ConvertTo-TaC9AppUpdaterText (Get-TaC9AppUpdaterValue $Package 'InstalledVersion') 100
    $source=ConvertTo-TaC9AppUpdaterText (Get-TaC9AppUpdaterValue $Package 'Source') 80
    $available=ConvertTo-TaC9AppUpdaterText (Get-TaC9AppUpdaterValue $Package 'AvailableVersion') 100
    $update=[bool](Get-TaC9AppUpdaterValue $Package 'IsUpdateAvailable' $false)
    $excluded=($id -in $ExcludedIds)
    $row=[ordered]@{id=$id;packageId=$id;name=$name;installedVersion=$installed;availableVersion=$available;source=$source;status='no-applicable-update';eligible=$false;pinned=$null;excluded=$excluded;reason='No applicable update is offered. The app may be current, pinned, or incompatible with available installers.'}
    $tags=@(Get-TaC9AppUpdaterValue $Package 'Tags' @()) -join ' '
    $license=[string](Get-TaC9AppUpdaterValue $Package 'License' '')
    $installer=[string](Get-TaC9AppUpdaterValue $Package 'InstallerType' '')
    if(-not(Test-TaC9AppUpdaterId $id) -or $source -cne 'winget' -or $id -match '^(ARP|MSIX)\\'){$row.status='unsupported';$row.reason='Not matched to an installed app in the official winget catalog.'}
    elseif(($id+' '+$name) -match '(?i)ta[cC][-_ ]?9|TaC-_-9'){$row.status='suite-managed';$row.reason='TaC9 Suite uses its own updater.'}
    elseif(($id+' '+$name+' '+$tags) -match '(?i)(^|[ ._-])(driver(s)?|firmware|bios|uefi)([ ._-]|$)|NVIDIA\.|AdvancedMicroDevices\.|AMD\.Ryzen|Intel\.(Arc|Graphics|Driver|Chipset)|DisplayDriver|GeForce|Windows(10|11|Update|InstallationAssistant|MediaCreationTool)|MediaCreationTool|Microsoft\.(AppInstaller|DesktopAppInstaller|WindowsSDK|WindowsADK|WindowsPCHealthCheck|UpdateAssistant|WSL|DirectX|VCRedist|DotNet|WindowsAppRuntime)'){$row.status='outside-scope';$row.reason='Drivers, firmware, Windows components, shared runtimes and engine setup are outside App Updater.'}
    elseif($installer -eq 'MSStore' -or $license -match '(?i)(^|\W)(paid|commercial|trial)(\W|$)'){$row.status='unsupported';$row.reason='Store or paid-package installation is not supported here. Use the publisher or Store updater.'}
    elseif([bool](Get-TaC9AppUpdaterValue $Package 'MetadataFailed' $false)){$row.status='unsupported';$row.reason='The available package metadata could not be verified.'}
    elseif(-not $installed -or $installed -match '^(?i:unknown|unspecified|n/a)$'){$row.status='unknown-version';$row.reason='The installed version is unknown. Automatic comparison is not reliable, so this app is skipped.'}
    elseif([bool](Get-TaC9AppUpdaterValue $Package 'Pinned' $false)){$row.status='pinned';$row.pinned=$true;$row.reason='This app is pinned in WinGet and will not be updated.'}
    elseif($update -and $available -and $available -notmatch '^(?i:unknown|unspecified|n/a)$'){$row.status='available';$row.eligible=$true;$row.reason='Update available. Review and select this app to update it.'}
    elseif($update){$row.status='unknown-version';$row.reason='The available version could not be confirmed, so this app is skipped.'}
    if($excluded -and $row.eligible){$row.status='excluded';$row.eligible=$false;$row.reason='Excluded by your saved App Updater preference.'}
    return [pscustomobject]$row
}
function Get-TaC9AppUpdaterPackages {
    param([string]$Id='')
    $parameters=@{Source='winget';ErrorAction='Stop'}
    if($Id){if(-not(Test-TaC9AppUpdaterId $Id)){throw 'Invalid package identifier.'};$parameters.Id=$Id;$parameters.MatchOption='Equals'}
    $packages=@(Get-WinGetPackage @parameters)
    foreach($package in $packages){
        $update=[bool]$package.IsUpdateAvailable
        $available='';$tags=@();$license='';$installer='';$failed=$false
        try{
            # The pinned official wrapper omits DefaultInstallVersion. Access its
            # typed COM package, not a localized console table or latest-version
            # guess. IsUpdateAvailable must be true: DefaultInstallVersion alone
            # falls back to an unpinned catalog version when nothing is eligible.
            if($update){
                $com=$package.GetType().BaseType.GetProperty('CatalogPackageCOM',[Reflection.BindingFlags]'Instance,NonPublic').GetValue($package)
                $version=$com.DefaultInstallVersion
                $available=[string]$version.Version
                $metadata=$version.GetCatalogPackageMetadata()
                $tags=@($metadata.Tags);$license=[string]$metadata.License
                $factoryType=$package.GetType().Assembly.GetType('Microsoft.WinGet.Client.Engine.Helpers.ManagementDeploymentFactory',$true)
                $factory=$factoryType.GetProperty('Instance',[Reflection.BindingFlags]'Static,Public').GetValue($null)
                $options=$factoryType.GetMethod('CreateInstallOptions',[Reflection.BindingFlags]'Instance,Public').Invoke($factory,@())
                $installer=[string]$version.GetApplicableInstaller($options).InstallerType
            }
        }catch{$failed=$true}
        [pscustomobject]@{Id=[string]$package.Id;Name=[string]$package.Name;InstalledVersion=[string]$package.InstalledVersion;Source=[string]$package.Source;IsUpdateAvailable=$update;AvailableVersion=$available;Tags=$tags;License=$license;InstallerType=$installer;MetadataFailed=$failed}
    }
}
function New-TaC9AppUpdaterScan {
    param([string]$StateRoot,$Preflight)
    $excluded=@(Get-TaC9AppUpdaterExcludedIds $StateRoot)
    $apps=@(Get-TaC9AppUpdaterPackages|ForEach-Object {ConvertTo-TaC9AppUpdaterRow $_ $excluded}|Sort-Object @{Expression={if($_.eligible){0}else{1}}},name,id)
    # Multiple installed registrations can share an ID. Never guess a scope.
    $unique=[Collections.Generic.List[object]]::new()
    foreach($group in @($apps|Group-Object id)){
        $row=$group.Group[0]
        if($group.Count -gt 1){$row.status='ambiguous';$row.eligible=$false;$row.reason='Multiple installed registrations match this identifier. Use the publisher updater.';$row.installedVersion='Multiple registrations'}
        $unique.Add($row)
    }
    $apps=@($unique.ToArray()|Sort-Object @{Expression={if($_.eligible){0}else{1}}},name,id)
    $scanId=[guid]::NewGuid().ToString('N')
    $scan=[pscustomobject]@{schemaVersion=1;scanId=$scanId;createdUtc=[datetime]::UtcNow.ToString('o');userSid=[Security.Principal.WindowsIdentity]::GetCurrent().User.Value;apps=$apps;preflight=$Preflight;coverage=$Preflight.coverage}
    Write-TaC9AppUpdaterJson (Assert-TaC9AppUpdaterPath (Join-Path $StateRoot 'last-scan.json') $StateRoot) $scan
    return [pscustomobject]@{success=$true;scanId=$scanId;preflight=$Preflight;apps=$apps;message=('Scan complete. '+@($apps|Where-Object eligible).Count+' supported app updates are available.');coverage=$Preflight.coverage}
}
function Read-TaC9AppUpdaterScan {
    param([string]$StateRoot,[string]$ScanId)
    if($ScanId -cnotmatch '^[a-f0-9]{32}$'){throw 'Scan apps again before reviewing updates.'}
    $scan=Read-TaC9AppUpdaterJson (Assert-TaC9AppUpdaterPath (Join-Path $StateRoot 'last-scan.json') $StateRoot)
    if($scan.scanId -cne $ScanId -or $scan.userSid -cne [Security.Principal.WindowsIdentity]::GetCurrent().User.Value -or ([datetime]::UtcNow-[datetime]::Parse($scan.createdUtc).ToUniversalTime()).TotalMinutes -gt 60){throw 'The app scan expired or changed. Scan again before updating.'}
    return $scan
}
function Get-TaC9AppUpdaterSelection {
    param($Scan,$Request)
    if((Get-TaC9AppUpdaterValue $Request 'confirmUpdates' $false) -ne $true){throw 'Review and confirm the selected app updates first.'}
    $ids=@(Get-TaC9AppUpdaterValue $Request 'selectedIds' @())
    if($ids.Count -lt 1 -or $ids.Count -gt 100 -or @($ids|Sort-Object -Unique).Count -ne $ids.Count){throw 'Select between one and 100 distinct supported apps.'}
    $selected=@()
    foreach($id in $ids){
        if(-not(Test-TaC9AppUpdaterId ([string]$id))){throw 'Invalid selected package identifier.'}
        $match=@($Scan.apps|Where-Object {$_.id -ceq $id})
        if($match.Count -ne 1 -or -not $match[0].eligible -or $match[0].source -cne 'winget'){throw 'The selection includes an unavailable or unreviewed app. Scan again.'}
        $selected+=$match[0]
    }
    return $selected
}
function Get-TaC9AppUpdaterInstalledVerification {
    [CmdletBinding()]
    param($Reviewed,[ValidateRange(1,3)][int]$Attempts=3,[ValidateRange(0,500)][int]$RetryDelayMilliseconds=500)
    $verification=[ordered]@{confirmed=$false;status='unavailable';installedVersionAfter='';message='The installed version could not be verified after the installer returned.';errorHResult=''}
    for($attempt=0;$attempt -lt $Attempts;$attempt++){
        if($attempt -gt 0 -and $RetryDelayMilliseconds -gt 0){Start-Sleep -Milliseconds $RetryDelayMilliseconds}
        $verification.installedVersionAfter=''
        try{
            # A successful installer/API return is not proof of registration.
            # Query a new package object after the operation: MSIX can stage an
            # update while a running old app prevents its registration, even
            # when WinGet returns Status=Ok and InstallerErrorCode=0.
            $installed=@(Get-WinGetPackage -Id $Reviewed.id -Source winget -MatchOption Equals -ErrorAction Stop)
            $verification.errorHResult=''
            if($installed.Count -ne 1){$verification.status=if($installed.Count -gt 1){'ambiguous'}else{'unavailable'};$verification.message='One exact installed app could not be verified after the installer returned.';continue}
            $current=$installed[0]
            if([string]$current.Id -cne $Reviewed.id -or [string]$current.Source -cne 'winget'){$verification.status='unavailable';$verification.message='The returned installed app did not match the reviewed package and source.';continue}
            $observed=ConvertTo-TaC9AppUpdaterText $current.InstalledVersion 100
            $verification.installedVersionAfter=$observed
            if(-not $observed -or $observed -match '^(?i:unknown|unspecified|n/a)$'){$verification.status='unrecognized-version';$verification.message='The app reports an unknown installed version after the installer returned.';continue}
            # WinGet compares publisher version formats and equivalent spellings
            # (for example 2.0 versus 2.0.0); string equality would reject these.
            $comparison=[string]$current.CompareToVersion([string]$Reviewed.availableVersion)
            if($comparison -in @('Equal','Greater')){$verification.confirmed=$true;$verification.status='confirmed';$verification.message='Verified installed version '+$observed+'.';break}
            if($observed -ceq $Reviewed.installedVersion){$verification.status='unchanged';$verification.message='The installed version is still '+$observed+'; the requested version '+$Reviewed.availableVersion+' is not registered.'}
            elseif($comparison -eq 'Lesser'){$verification.status='older-version';$verification.message='The installed version '+$observed+' is older than the requested version '+$Reviewed.availableVersion+'.'}
            else{$verification.status='unrecognized-version';$verification.message='The installed version could not be reliably compared with the requested version.'}
        }catch{
            $verification.status='unavailable';$verification.message='The installed-version check could not complete after the installer returned.';$verification.errorHResult=('0x{0:X8}' -f $_.Exception.HResult)
        }
    }
    return [pscustomobject]$verification
}
function Invoke-TaC9AppUpdaterPackageUpdate {
    param($Reviewed,[string[]]$ExcludedIds)
    $fresh=@(Get-TaC9AppUpdaterPackages -Id $Reviewed.id|ForEach-Object {ConvertTo-TaC9AppUpdaterRow $_ $ExcludedIds})
    if($fresh.Count -ne 1 -or -not $fresh[0].eligible -or $fresh[0].id -cne $Reviewed.id -or $fresh[0].source -cne 'winget' -or $fresh[0].installedVersion -cne $Reviewed.installedVersion -or $fresh[0].availableVersion -cne $Reviewed.availableVersion){return [pscustomobject]@{id=$Reviewed.id;name=$Reviewed.name;status='skipped';message='The installed app, applicable version, pin, or exclusion changed. Scan and review again.';restartRequired=$false}}
    # Do not pass force, unknown-version, pin bypass, custom installer arguments,
    # allow-hash-mismatch or reboot flags. Interactive mode requests publisher
    # interaction, rather than requesting silent app closure. Dependencies are
    # skipped so only the reviewed package is passed for installation.
    try{
        $script:TaC9AppUpdaterMutationStarted=$true
        $result=Update-WinGetPackage -Id $Reviewed.id -Source winget -MatchOption Equals -Version $Reviewed.availableVersion -Mode Interactive -SkipDependencies -ErrorAction Stop -Confirm:$false
        $script:TaC9AppUpdaterMutationStarted=$false
    }catch{
        return [pscustomobject]@{id=$Reviewed.id;name=$Reviewed.name;status='outcome-unknown';message=('WinGet stopped returning installation results (HRESULT 0x{0:X8}). The installer may still be running. Check it and the logs; remaining apps will not be started.' -f $_.Exception.HResult);restartRequired=$false;outcomeUnknown=$true}
    }
    if($null -eq $result -or @($result).Count -ne 1){$script:TaC9AppUpdaterMutationStarted=$true;return [pscustomobject]@{id=$Reviewed.id;name=$Reviewed.name;status='outcome-unknown';message='WinGet did not return one installation result. Check its installer and logs; remaining apps will not be started.';restartRequired=$false;outcomeUnknown=$true}}
    $ok=([string]$result.Status -eq 'Ok')
    $reboot=[bool]$result.RebootRequired
    $verification=if($ok){Get-TaC9AppUpdaterInstalledVerification $Reviewed}else{[pscustomobject]@{confirmed=$false;status='not-checked';installedVersionAfter='';message='Installed-version verification was not performed because WinGet reported an installation failure.';errorHResult=''}}
    $status=if(-not $ok){'failed'}elseif($reboot){'restart-required'}elseif($verification.confirmed){'success'}else{'not-confirmed'}
    if(-not $ok){$message='WinGet returned '+(ConvertTo-TaC9AppUpdaterText $result.Status 60)+' (installer code '+[uint32]$result.InstallerErrorCode+'). Review the publisher installer or WinGet logs.'}
    elseif($reboot -and -not $verification.confirmed){$message='WinGet reports a restart is required. The requested version is not yet verified. Restart Windows when convenient, then scan again; the Suite will not restart it.';$verification.status='restart-pending'}
    elseif($reboot){$message=$verification.message+' WinGet also reports a restart is required; restart Windows when convenient.'}
    elseif($verification.confirmed){$message=$verification.message}
    else{$message='Update not confirmed. '+$verification.message+' If the app is open, close it yourself, then scan and retry. Review WinGet logs if it still does not update.'}
    $extended='';$nativeError=Get-TaC9AppUpdaterValue $result 'ExtendedErrorCode'
    if($nativeError -and $nativeError.PSObject.Properties['HResult']){$extended=('0x{0:X8}' -f $nativeError.HResult)}
    return [pscustomobject]@{id=$Reviewed.id;name=$Reviewed.name;status=$status;message=$message;restartRequired=$reboot;installedVersion=$Reviewed.installedVersion;targetVersion=$Reviewed.availableVersion;installedVersionAfter=$verification.installedVersionAfter;verificationStatus=$verification.status;verificationMessage=$verification.message;verificationErrorHResult=$verification.errorHResult;installerErrorCode=[uint32]$result.InstallerErrorCode;installerStatus=(ConvertTo-TaC9AppUpdaterText $result.Status 60);extendedErrorHResult=$extended}
}
function Invoke-TaC9AppUpdaterUpdates {
    param([string]$StateRoot,$Request,[string]$LogPath,[string]$ProgressPath)
    $scan=Read-TaC9AppUpdaterScan $StateRoot ([string]$Request.scanId)
    $selected=@(Get-TaC9AppUpdaterSelection $scan $Request)
    $rows=[Collections.Generic.List[object]]::new();$index=0
    foreach($app in $selected){
        $index++
        Write-TaC9AppUpdaterEvent $LogPath $ProgressPath 'updating' ('Updating '+$app.name+' to '+$app.availableVersion+'. Keep the Suite open; the installer may require your attention.') $app.id $index $selected.Count
        try{$result=Invoke-TaC9AppUpdaterPackageUpdate $app @(Get-TaC9AppUpdaterExcludedIds $StateRoot)}
        catch{$result=[pscustomobject]@{id=$app.id;name=$app.name;status='failed';message=('WinGet could not complete this app update (HRESULT 0x{0:X8}). Review WinGet logs or the publisher updater.' -f $_.Exception.HResult);restartRequired=$false}}
        $rows.Add($result)
        Write-TaC9AppUpdaterEvent $LogPath $ProgressPath $result.status $result.message $app.id $index $selected.Count
        if($result.status -eq 'outcome-unknown'){break}
    }
    $fail=@($rows|Where-Object {$_.status -in @('failed','outcome-unknown','not-confirmed')}).Count -gt 0
    return [pscustomobject]@{success=(-not $fail);message='Selected app updates finished. Review each result; other apps were not updated.';scanId=$scan.scanId;results=@($rows.ToArray());restartRequired=(@($rows|Where-Object restartRequired).Count -gt 0);outcomeUnknown=(@($rows|Where-Object {$_.status -eq 'outcome-unknown'}).Count -gt 0)}
}

function Get-TaC9AppUpdaterBootId {
    return (Get-CimInstance Win32_OperatingSystem -ErrorAction Stop).LastBootUpTime.ToUniversalTime().ToString('o')
}
function Clear-TaC9AppUpdaterCompletedArtifacts {
    param([string]$StateRoot,[string]$LogRoot)
    # Keep failures/uncertain results for support. Only older, verified-success
    # receipts are disposable; no active worker can exist while this is called.
    foreach($group in @(@{root=(Join-Path $StateRoot 'jobs');pattern='result-*.json';kind='worker'},@{root=$LogRoot;pattern='app-updater-*.result.json';kind='run'})){
        if(-not(Test-Path -LiteralPath $group.root)){continue}
        $successful=[Collections.Generic.List[object]]::new()
        foreach($file in @(Get-ChildItem -LiteralPath $group.root -Filter $group.pattern -File -ErrorAction SilentlyContinue)){
            try{$safe=Assert-TaC9AppUpdaterPath $file.FullName $group.root;$record=Read-TaC9AppUpdaterJson $safe;if((Get-TaC9AppUpdaterValue $record 'success' $false) -eq $true -and -not(Get-TaC9AppUpdaterValue $record 'outcomeUnknown' $false)){$successful.Add($file)}}catch{}
        }
        foreach($old in @($successful|Sort-Object LastWriteTimeUtc -Descending|Select-Object -Skip 30)){
            if($group.kind -eq 'worker' -and $old.Name -match '^result-([a-f0-9]{32})\.json$'){$nonce=$matches[1];$names=@(('result-'+$nonce+'.json'),('job-'+$nonce+'.json'),('events-'+$nonce+'.jsonl'))}
            elseif($group.kind -eq 'run' -and $old.Name -match '^app-updater-[0-9]{8}-[0-9]{6}-[a-f0-9]{32}\.result\.json$'){$names=@($old.Name,$old.Name.Replace('.result.json','.jsonl'))}
            else{continue}
            foreach($name in $names){try{$safe=Assert-TaC9AppUpdaterPath (Join-Path $group.root $name) $group.root;if(Test-Path -LiteralPath $safe -PathType Leaf){Remove-Item -LiteralPath $safe -Force -ErrorAction Stop}}catch{}}
        }
    }
}
function Get-TaC9AppUpdaterActiveOperation {
    param([string]$StateRoot)
    $path=Assert-TaC9AppUpdaterPath (Join-Path $StateRoot 'active-worker.json') $StateRoot
    if(-not(Test-Path -LiteralPath $path)){return $null}
    $record=Read-TaC9AppUpdaterJson $path
    $process=Get-Process -Id ([int]$record.pid) -ErrorAction SilentlyContinue
    if($process -and $process.StartTime.ToUniversalTime().ToString('o') -ceq $record.startedUtc){return [pscustomobject]@{busy=$true;uncertain=$false;message='A previous App Updater operation is still running. Its installer may need your attention. Wait for it to finish before starting another operation.';resultPath=$record.resultPath}}
    $resultPath=Assert-TaC9AppUpdaterPath ([string]$record.resultPath) $StateRoot
    if(Test-Path -LiteralPath $resultPath){
        $previous=Read-TaC9AppUpdaterJson $resultPath
        if(-not(Get-TaC9AppUpdaterValue $previous 'outcomeUnknown' $false)){Remove-Item -LiteralPath $path -Force -ErrorAction Stop;return $null}
    }
    if($record.bootId -cne (Get-TaC9AppUpdaterBootId)){Remove-Item -LiteralPath $path -Force -ErrorAction Stop;return $null}
    return [pscustomobject]@{busy=$true;uncertain=$true;message='A previous installer ended without a verified result. Check the app and WinGet logs, then restart Windows before another App Updater run. The Suite will not restart it.';resultPath=$resultPath}
}
function Invoke-TaC9AppUpdaterWorkerProcess {
    param([string]$Action,$Request,[string]$StateRoot,[string]$LogPath,[string]$EngineRoot,[string]$BackendPath,[string]$WorkerPath,[int]$TimeoutSeconds=180,[scriptblock]$OnProgress)
    $foregroundPackage=$null
    if($Action -eq 'update-one'){
        $foregroundScan=Read-TaC9AppUpdaterScan $StateRoot ([string](Get-TaC9AppUpdaterValue $Request 'scanId' ''))
        $foregroundSelection=@(Get-TaC9AppUpdaterSelection $foregroundScan $Request)
        if($foregroundSelection.Count -ne 1){throw 'An app update worker requires one reviewed app.'}
        $foregroundPackage=$foregroundSelection[0]
    }
    $jobRoot=Assert-TaC9AppUpdaterPath (Join-Path $StateRoot 'jobs') $StateRoot
    New-Item -ItemType Directory -Path $jobRoot -Force -ErrorAction Stop|Out-Null
    $nonce=[guid]::NewGuid().ToString('N')
    $requestPath=Join-Path $jobRoot ('job-'+$nonce+'.json');$resultPath=Join-Path $jobRoot ('result-'+$nonce+'.json');$eventPath=Join-Path $jobRoot ('events-'+$nonce+'.jsonl')
    $self=[Diagnostics.Process]::GetCurrentProcess()
    $job=[ordered]@{schemaVersion=1;nonce=$nonce;action=$Action;request=$Request;stateRoot=$StateRoot;logPath=$LogPath;engineRoot=$EngineRoot;backendPath=$BackendPath;workerPath=$WorkerPath;resultPath=$resultPath;progressPath=$eventPath;parentPid=$PID;parentStartedUtc=$self.StartTime.ToUniversalTime().ToString('o');parentPath=$self.MainModule.FileName;userSid=[Security.Principal.WindowsIdentity]::GetCurrent().User.Value}
    Write-TaC9AppUpdaterJson $requestPath $job
    $ps=Join-Path $env:WINDIR 'System32\WindowsPowerShell\v1.0\powershell.exe'
    if($WorkerPath.Contains('"') -or $requestPath.Contains('"')){throw 'The App Updater worker path is not supported.'}
    $process=Start-Process -FilePath $ps -ArgumentList ('-NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "'+$WorkerPath+'" -RequestPath "'+$requestPath+'"') -WindowStyle Hidden -PassThru -ErrorAction Stop
    $mutable=$Action -in @('update-one','setup')
    if($mutable){Write-TaC9AppUpdaterJson (Join-Path $StateRoot 'active-worker.json') ([ordered]@{schemaVersion=1;pid=$process.Id;startedUtc=$process.StartTime.ToUniversalTime().ToString('o');resultPath=$resultPath;bootId=(Get-TaC9AppUpdaterBootId);action=$Action;requestId=(ConvertTo-TaC9AppUpdaterText (Get-TaC9AppUpdaterValue $Request 'requestId' '') 120);packageId=$(if($foregroundPackage){$foregroundPackage.id}else{''});targetVersion=$(if($foregroundPackage){$foregroundPackage.availableVersion}else{''})})}
    $watch=[Diagnostics.Stopwatch]::StartNew();$lastEvent='';$lastHeartbeat=0
    while(-not $process.WaitForExit(250)){
        if($watch.Elapsed.TotalSeconds -ge $TimeoutSeconds){
            if(-not $mutable){try{$process.Kill();$process.WaitForExit(5000)|Out-Null}catch{}}
            # Never terminate an updater/installer process tree. The one-app
            # worker may finish independently; the durable ledger blocks a new
            # run and this caller stops the remaining selection.
            $message=if($mutable){'This operation has not returned a result within the time limit and may still be running. Check its installer and logs. Remaining selected apps were not started.'}else{'The read-only WinGet check timed out. Check your connection and try scanning again.'}
            return [pscustomobject]@{success=$false;timedOut=$true;stillRunning=$mutable;message=$message;results=@();workerResultPath=$resultPath}
        }
        if(Test-Path -LiteralPath $eventPath){
            try{$line=Get-Content -LiteralPath $eventPath -Tail 1 -ErrorAction Stop;if($line -and $line -cne $lastEvent){$e=$line|ConvertFrom-Json -ErrorAction Stop;$lastEvent=$line;Send-TaC9AppUpdaterProgress $OnProgress 30 ([string]$e.phase) ([string]$e.message) 'running' ([int]$e.current) ([int]$e.total)}}catch{}
        }
        if($watch.Elapsed.TotalSeconds - $lastHeartbeat -gt 15){$lastHeartbeat=$watch.Elapsed.TotalSeconds;Send-TaC9AppUpdaterProgress $OnProgress 30 'App Updater' ('Waiting for WinGet. Elapsed '+[int]$watch.Elapsed.TotalSeconds+' seconds. An installer may require your attention.')}
    }
    if(-not(Test-Path -LiteralPath $resultPath)){
        return [pscustomobject]@{success=$false;message='The WinGet worker exited without a verified result. Review App Updater logs before retrying.';workerExitedWithoutResult=$true;stillRunning=$false;results=@()}
    }
    $result=Read-TaC9AppUpdaterJson $resultPath
    if($mutable){$null=Get-TaC9AppUpdaterActiveOperation $StateRoot}
    return $result
}
function Invoke-TaC9AppUpdater {
    [CmdletBinding()]
    param([Parameter(Mandatory=$true)][ValidateSet('preflight','scan','exclude','update','setup')][string]$Action,$Request,[Parameter(Mandatory=$true)][string]$StateRoot,[Parameter(Mandatory=$true)][string]$LogRoot,[Parameter(Mandatory=$true)][string]$EngineRoot,[Parameter(Mandatory=$true)][string]$BackendPath,[Parameter(Mandatory=$true)][string]$WorkerPath,[scriptblock]$OnProgress)
    $mutex=$null;$held=$false
    $result=$null;$logPath=''
    try{
        $stateBase=Join-Path $env:LOCALAPPDATA 'TaC9'
        $null=Assert-TaC9AppUpdaterPath $StateRoot $stateBase;$null=Assert-TaC9AppUpdaterPath $LogRoot $stateBase
        if([IO.Path]::GetFullPath($StateRoot).TrimEnd('\') -ine (Join-Path $stateBase 'AppUpdater')){throw 'App Updater requires its fixed user state folder.'}
        New-Item -ItemType Directory -Path $StateRoot -Force -ErrorAction Stop|Out-Null
        New-Item -ItemType Directory -Path $LogRoot -Force -ErrorAction Stop|Out-Null
        $appRoot=Split-Path $BackendPath -Parent
        if([IO.Path]::GetFullPath($WorkerPath) -ine (Join-Path $appRoot 'PremiumAppUpdaterWorker.ps1') -or [IO.Path]::GetFullPath($EngineRoot).TrimEnd('\') -ine (Join-Path $appRoot 'Microsoft.WinGet.Client')){throw 'App Updater runtime paths do not match the bundled engine.'}
        foreach($path in @($BackendPath,$WorkerPath)){$null=Assert-TaC9AppUpdaterPath $path $appRoot;if(-not(Test-Path -LiteralPath $path -PathType Leaf)){throw 'The App Updater worker is missing from this Suite build.'}}
        $mutex=[Threading.Mutex]::new($false,'Global\TaC9.AppUpdater.Parent.v1')
        try{$held=$mutex.WaitOne(0)}catch [Threading.AbandonedMutexException]{$held=$true}
        if(-not $held){throw 'Another App Updater check or operation is running. Let it finish first.'}
        $active=Get-TaC9AppUpdaterActiveOperation $StateRoot
        if($active){return [pscustomobject]@{success=$false;message=$active.message;preflight=[pscustomobject]@{ready=$false;code='operation-pending';message=$active.message;setupAllowed=$false;setupPlan=@()};pending=$true;logPath=$LogRoot}}
        $logPath=Join-Path $LogRoot ('app-updater-'+[datetime]::UtcNow.ToString('yyyyMMdd-HHmmss')+'-'+[guid]::NewGuid().ToString('N')+'.jsonl')
        Write-TaC9AppUpdaterEvent $logPath '' 'start' ('App Updater '+$Action+' started.')
        Send-TaC9AppUpdaterProgress $OnProgress 5 'App Updater' 'Checking the Microsoft WinGet engine and user context.'
        if($Action -eq 'exclude'){
            $result=Set-TaC9AppUpdaterExclusions $StateRoot $Request
        }elseif($Action -eq 'update'){
            $scan=Read-TaC9AppUpdaterScan $StateRoot ([string](Get-TaC9AppUpdaterValue $Request 'scanId' ''))
            $selected=@(Get-TaC9AppUpdaterSelection $scan $Request);$results=[Collections.Generic.List[object]]::new();$index=0;$stopped=$false
            foreach($app in $selected){
                $index++
                Send-TaC9AppUpdaterProgress $OnProgress ([int](5+90*($index-1)/$selected.Count)) 'Updating selected apps' ('Updating '+$app.name+'. The installer may require your attention.') 'running' $index $selected.Count
                $one=[pscustomobject]@{scanId=$scan.scanId;selectedIds=@($app.id);confirmUpdates=$true;requestId=(ConvertTo-TaC9AppUpdaterText (Get-TaC9AppUpdaterValue $Request 'requestId' '') 120)}
                $item=Invoke-TaC9AppUpdaterWorkerProcess -Action update-one -Request $one -StateRoot $StateRoot -LogPath $logPath -EngineRoot $EngineRoot -BackendPath $BackendPath -WorkerPath $WorkerPath -TimeoutSeconds 1800 -OnProgress $OnProgress
                foreach($row in @(Get-TaC9AppUpdaterValue $item 'results' @())){$results.Add($row)}
                if((Get-TaC9AppUpdaterValue $item 'timedOut' $false) -or (Get-TaC9AppUpdaterValue $item 'workerExitedWithoutResult' $false) -or (Get-TaC9AppUpdaterValue $item 'outcomeUnknown' $false)){
                    if(@($results|Where-Object {$_.id -eq $app.id -and $_.status -eq 'outcome-unknown'}).Count -eq 0){$results.Add([pscustomobject]@{id=$app.id;name=$app.name;status='outcome-unknown';message=$item.message;restartRequired=$false})};$stopped=$true
                    foreach($remaining in @($selected|Select-Object -Skip $index)){$results.Add([pscustomobject]@{id=$remaining.id;name=$remaining.name;status='not-started';message='Not started because the previous installer has no verified result.';restartRequired=$false})}
                    break
                }
                if(@(Get-TaC9AppUpdaterValue $item 'results' @()).Count -eq 0){$results.Add([pscustomobject]@{id=$app.id;name=$app.name;status='failed';message=$item.message;restartRequired=$false})}
            }
            $result=[pscustomobject]@{success=(@($results|Where-Object {$_.status -in @('failed','outcome-unknown','not-confirmed')}).Count -eq 0);message=$(if($stopped){'The run stopped while waiting for an installer result. Review the per-app results and logs before starting another run.'}else{'Selected app updates finished. Review each result; other apps were not updated.'});scanId=$scan.scanId;results=@($results.ToArray());restartRequired=(@($results|Where-Object restartRequired).Count -gt 0);stillRunning=$stopped}
        }else{
            if($Action -eq 'setup' -and (Get-TaC9AppUpdaterValue $Request 'confirmSetup' $false) -ne $true){throw 'Approve the separate Microsoft WinGet setup plan first.'}
            $timeout=if($Action -eq 'setup'){1800}else{240}
            $result=Invoke-TaC9AppUpdaterWorkerProcess -Action $Action -Request $Request -StateRoot $StateRoot -LogPath $logPath -EngineRoot $EngineRoot -BackendPath $BackendPath -WorkerPath $WorkerPath -TimeoutSeconds $timeout -OnProgress $OnProgress
        }
        $result|Add-Member -NotePropertyName logPath -NotePropertyValue $logPath -Force
        $result|Add-Member -NotePropertyName requestId -NotePropertyValue (ConvertTo-TaC9AppUpdaterText (Get-TaC9AppUpdaterValue $Request 'requestId' '') 120) -Force
        $notes=(@(Get-TaC9AppUpdaterValue $result 'results' @()|Where-Object {$_.status -ne 'success'}).Count -gt 0)
        $result|Add-Member -NotePropertyName warning -NotePropertyValue ($notes -or -not $result.success) -Force
        Write-TaC9AppUpdaterEvent $logPath '' 'finished' $result.message
        Write-TaC9AppUpdaterJson (Join-Path $LogRoot 'Last App Updater Result.json') $result
        Write-TaC9AppUpdaterJson ($logPath -replace '\.jsonl$','.result.json') $result
        if(-not(Get-TaC9AppUpdaterActiveOperation $StateRoot)){Clear-TaC9AppUpdaterCompletedArtifacts $StateRoot $LogRoot}
        Send-TaC9AppUpdaterProgress $OnProgress 100 'App Updater' $result.message $(if($result.success){'done'}else{'warning'})
        return $result
    }catch{
        # All operational exceptions produced by this module are bounded local
        # explanations. Native API exceptions are reduced to HRESULT in worker.
        $message=ConvertTo-TaC9AppUpdaterText $_.Exception.Message 600
        if($logPath){Write-TaC9AppUpdaterEvent $logPath '' 'failed' $message}
        return [pscustomobject]@{success=$false;message=$message;requestId=(ConvertTo-TaC9AppUpdaterText (Get-TaC9AppUpdaterValue $Request 'requestId' '') 120);logPath=$logPath}
    }finally{if($mutex){if($held){try{$mutex.ReleaseMutex()}catch{}};$mutex.Dispose()}}
}

# Compiled after the protected Windows launch guard, shared protocol and updater functions.
$ErrorActionPreference = 'Stop'
# App Updater owns its bounded receipts and detailed per-app log folder.
$script:TaC9PremiumSupportArea = ''
$request = $null
try {
    $request = Read-TaC9PremiumRequest
    $action = Get-TaC9PremiumAction
    if ($action -notin @('scan','exclude','update','setup','open-logs')) { throw 'Unsupported App Updater action.' }
    $appRoot = [AppDomain]::CurrentDomain.BaseDirectory.TrimEnd('\')
    $stateRoot = Join-Path $env:LOCALAPPDATA 'TaC9\AppUpdater'
    $logRoot = Join-Path $env:LOCALAPPDATA 'TaC9\Logs\AppUpdater'
    if ($action -eq 'open-logs') {
        $null = Assert-TaC9AppUpdaterPath $logRoot (Join-Path $env:LOCALAPPDATA 'TaC9')
        New-Item -ItemType Directory -Path $logRoot -Force | Out-Null
        Start-Process -FilePath (Join-Path $env:WINDIR 'explorer.exe') -ArgumentList ('"' + $logRoot + '"') | Out-Null
        $data = [pscustomobject]@{ success=$true; message='The App Updater logs folder opened.'; logPath=$logRoot }
    } else {
        $data = Invoke-TaC9AppUpdater -Action $action -Request $request -StateRoot $stateRoot -LogRoot $logRoot `
            -EngineRoot (Join-Path $appRoot 'Microsoft.WinGet.Client') `
            -BackendPath (Join-Path $appRoot 'PremiumAppUpdater.ps1') -WorkerPath (Join-Path $appRoot 'PremiumAppUpdaterWorker.ps1') `
            -OnProgress {
                param($event)
                Write-TaC9PremiumChildProgress -Percent $event.percent -Stage $event.stage -Detail $event.detail `
                    -State $event.state -StepIndex $event.stepIndex -StepTotal $event.stepTotal
            }
    }
    if ($null -eq $data) { throw 'App Updater did not return a verified result.' }
    $data | Add-Member -NotePropertyName requestId -NotePropertyValue ([string](Get-TaC9AppUpdaterValue $request 'requestId' '')) -Force
    $ok = ($data.success -is [bool] -and $data.success)
    $exitCode = if ($ok) { 0 } else { 12 }
    Write-TaC9PremiumResult -Success $ok -Message ([string]$data.message) -Data $data -ExitCode $exitCode
    exit $exitCode
} catch {
    $data = [pscustomobject]@{ requestId=[string](Get-TaC9AppUpdaterValue $request 'requestId' ''); success=$false; message=$_.Exception.Message }
    Write-TaC9PremiumResult -Success $false -Message $data.message -Data $data -ExitCode 12
    exit 12
}
