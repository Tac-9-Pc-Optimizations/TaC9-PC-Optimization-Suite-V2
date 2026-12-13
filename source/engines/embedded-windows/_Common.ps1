# V81_CHILD_SCRIPT_LICENSE_GUARD_BEGIN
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
function Get-TaC9CardProofText($Record) {
    return ('TaC9.WindowsCard.v1|{0}|{1}|{2}|{3}|{4}|{5}|{6}' -f $Record.app_id,
        $Record.runtime_session_hash,$Record.package_pid,$Record.build_id,$Record.engine_pid,
        $Record.engine_start_ticks,$Record.engine_path)
}
function Test-TaC9CardParentContext {
    $key = $null; $engine = $null
    try {
        $raw = [Environment]::GetEnvironmentVariable('TAC9_WINDOWS_CARD_CONTEXT','Process')
        if ([string]::IsNullOrWhiteSpace($raw) -or $raw.Length -gt 8192) { return $false }
        $record = ConvertFrom-Json -InputObject $raw
        if ($record.app_id -cne 'windows') { return $false }
        $key = Get-TaC9GuardRuntimeKey -Record $record
        $expected = Get-TaC9GuardHmacSha256 -Text (Get-TaC9CardProofText $record) -Key $key
        if (-not (Test-TaC9GuardFixedTimeText $expected ([string]$record.proof))) { return $false }
        $engine = [Diagnostics.Process]::GetProcessById([int]$record.engine_pid)
        if ($engine.HasExited -or $engine.StartTime.ToUniversalTime().Ticks.ToString() -ne $record.engine_start_ticks -or
            $engine.MainModule.FileName -ine $record.engine_path -or
            [IO.Path]::GetFileName($engine.MainModule.FileName) -ine 'TaC9 Windows Engine.exe') { return $false }
        $ancestor = $PID
        for ($depth=0; $depth -lt 24 -and $ancestor -gt 0; $depth++) {
            if ($ancestor -eq $engine.Id) { return $true }
            $row = Get-CimInstance Win32_Process -Filter ("ProcessId = " + [int]$ancestor) -Property ParentProcessId -ErrorAction Stop
            if (-not $row) { return $false }
            $ancestor = [int]$row.ParentProcessId
        }
        return $false
    } catch { return $false }
    finally { if ($key) { [Array]::Clear($key,0,$key.Length) }; if ($engine) { $engine.Dispose() } }
}
if (-not (Test-TaC9CardParentContext)) { throw 'Open this card from the TaC9 Suite.' }
# V81_CHILD_SCRIPT_LICENSE_GUARD_END

# ============================================================
# TaC9 Fresh Admin PowerShell App - Common Helpers
# ============================================================
$ErrorActionPreference = "Continue"

$ScriptDir = if ($PSScriptRoot) { $PSScriptRoot } else { Split-Path -Parent $MyInvocation.MyCommand.Path }
$AppRoot = Split-Path -Parent $ScriptDir
$LogsDir = if (-not [string]::IsNullOrWhiteSpace($env:TAC9_LOGS_DIR)) {
    [string]$env:TAC9_LOGS_DIR
} else {
    Join-Path $env:ProgramData 'TaC9\Logs\Windows'
}
if (-not (Test-Path -LiteralPath $LogsDir)) { New-Item -ItemType Directory -Path $LogsDir -Force | Out-Null }

function Start-TaC9Log {
    param([string]$Name)
    $safe = ($Name -replace '[^\w\-. ]','_')
    $script:TaC9LogPath = Join-Path $LogsDir ($safe + "_" + (Get-Date -Format "yyyyMMdd_HHmmss") + ".log")
    try { Start-Transcript -Path $script:TaC9LogPath -Force | Out-Null } catch {}
    Write-Host ""
    Write-Host "Log: $script:TaC9LogPath" -ForegroundColor DarkCyan
}

function Stop-TaC9Log {
    try { Stop-Transcript | Out-Null } catch {}
}

function Ensure-RegPath {
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) {
        New-Item -Path $Path -Force | Out-Null
    }
}

function ConvertTo-TaC9DwordBits {
    param([int64]$Value)
    if ($Value -lt [int32]::MinValue -or $Value -gt [uint32]::MaxValue) {
        throw "Value $Value is outside the 32-bit DWORD range."
    }
    # Registry providers can return the same DWORD as Int32 or UInt32.
    return [uint32]($Value -band [int64]4294967295)
}

function Set-Dword {
    param([string]$Path,[string]$Name,[int64]$Value)
    try {
        $expected = ConvertTo-TaC9DwordBits $Value
        $signedValue = [BitConverter]::ToInt32([BitConverter]::GetBytes($expected), 0)
        Ensure-RegPath $Path
        New-ItemProperty -LiteralPath $Path -Name $Name -Value $signedValue -PropertyType DWord -Force -ErrorAction Stop | Out-Null
        $actual = (Get-ItemProperty -LiteralPath $Path -Name $Name -ErrorAction Stop).$Name
        if ($null -eq $actual -or (ConvertTo-TaC9DwordBits ([int64]$actual)) -ne $expected) {
            throw "read-back returned $actual instead of $Value"
        }
        Write-Host "REG DWORD: $Path\$Name = $Value" -ForegroundColor DarkGreen
    } catch {
        Write-Host "WARN: REG DWORD did not apply: $Path\$Name = $Value | $($_.Exception.Message)" -ForegroundColor DarkYellow
    }
}

function Set-StringValue {
    param([string]$Path,[string]$Name,[string]$Value)
    try {
        Ensure-RegPath $Path
        New-ItemProperty -LiteralPath $Path -Name $Name -Value $Value -PropertyType String -Force -ErrorAction Stop | Out-Null
        $actual = [string](Get-ItemProperty -LiteralPath $Path -Name $Name -ErrorAction Stop).$Name
        if ($actual -cne [string]$Value) {
            throw "read-back returned '$actual' instead of '$Value'"
        }
        Write-Host "REG STRING: $Path\$Name = $Value" -ForegroundColor DarkGreen
    } catch {
        Write-Host "WARN: REG STRING did not apply: $Path\$Name | $($_.Exception.Message)" -ForegroundColor DarkYellow
    }
}

function Disable-TaskFullPath {
    param([string]$FullTaskPath)
    try {
        $taskName = Split-Path $FullTaskPath -Leaf
        $taskPath = (Split-Path $FullTaskPath -Parent).Replace("/", "\")
        if (-not $taskPath.EndsWith("\")) { $taskPath += "\" }

        $task = Get-ScheduledTask -TaskPath $taskPath -TaskName $taskName -ErrorAction SilentlyContinue
        if ($task) {
            Stop-ScheduledTask -TaskPath $taskPath -TaskName $taskName -ErrorAction SilentlyContinue
            Disable-ScheduledTask -TaskPath $taskPath -TaskName $taskName -ErrorAction Stop | Out-Null
            $verified = Get-ScheduledTask -TaskPath $taskPath -TaskName $taskName -ErrorAction Stop
            if ([string]$verified.State -ne 'Disabled' -and [bool]$verified.Settings.Enabled) {
                throw "read-back state is $($verified.State) and Enabled=$($verified.Settings.Enabled)"
            }
            Write-Host "TASK DISABLED + VERIFIED: $FullTaskPath" -ForegroundColor DarkGreen
        } else {
            Write-Host "TASK NOT PRESENT: $FullTaskPath" -ForegroundColor DarkGray
        }
    } catch {
        Write-Host "WARN: TASK did not disable: $FullTaskPath | $($_.Exception.Message)" -ForegroundColor DarkYellow
    }
}

function Set-ServiceAutoAndStart {
    param([string]$Name)
    try {
        sc.exe config $Name start= auto | Out-Null
        Start-Service $Name -ErrorAction SilentlyContinue
        Write-Host "SERVICE AUTO/RUNNING: $Name" -ForegroundColor DarkGreen
    } catch {
        Write-Host "SERVICE SKIPPED: $Name | $($_.Exception.Message)" -ForegroundColor DarkYellow
    }
}

function Stop-And-Disable-Service {
    param([string]$Name)
    try {
        if (Get-Service -Name $Name -ErrorAction SilentlyContinue) {
            # V66 audited-safe mode: stop for this session, but leave Manual so the feature can be used again.
            Stop-Service -Name $Name -Force -ErrorAction SilentlyContinue
            Set-Service -Name $Name -StartupType Manual -ErrorAction SilentlyContinue
            Write-Host "SERVICE SOFT-OFF/MANUAL: $Name" -ForegroundColor DarkGreen
        }
    } catch {
        Write-Host "SERVICE SOFT-OFF SKIPPED: $Name | $($_.Exception.Message)" -ForegroundColor DarkYellow
    }
}

function Initialize-TaC9ExplorerShellInterop {
    if ('TaC9ExplorerShellNativeV1' -as [type]) { return }

    Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;

public static class TaC9ExplorerShellNativeV1
{
    [DllImport("user32.dll")]
    public static extern IntPtr GetShellWindow();

    [DllImport("user32.dll")]
    public static extern uint GetWindowThreadProcessId(IntPtr hWnd, out uint processId);
}
"@ -ErrorAction Stop
}

function Get-TaC9ExplorerShellProcess {
    try {
        Initialize-TaC9ExplorerShellInterop
        $shellWindow = [TaC9ExplorerShellNativeV1]::GetShellWindow()
        if ($shellWindow -eq [IntPtr]::Zero) { return $null }

        [uint32]$shellProcessId = 0
        [void][TaC9ExplorerShellNativeV1]::GetWindowThreadProcessId($shellWindow, [ref]$shellProcessId)
        if ($shellProcessId -eq 0) { return $null }
        return Get-Process -Id ([int]$shellProcessId) -ErrorAction SilentlyContinue
    } catch {
        return $null
    }
}

function Wait-TaC9ExplorerShellProcess {
    param(
        [int]$PreviousProcessId = 0,
        [int]$TimeoutMilliseconds = 8000
    )

    $deadline = [DateTime]::UtcNow.AddMilliseconds([Math]::Max(250, $TimeoutMilliseconds))
    do {
        $shellProcess = Get-TaC9ExplorerShellProcess
        if ($shellProcess -and ($PreviousProcessId -le 0 -or $shellProcess.Id -ne $PreviousProcessId)) {
            return $shellProcess
        }
        Start-Sleep -Milliseconds 150
    } while ([DateTime]::UtcNow -lt $deadline)

    return $null
}

function Invoke-TaC9ExplorerShellRefresh {
    [CmdletBinding()]
    param(
        [string]$Reason = 'TaC9 Explorer setting change',
        [switch]$IgnoreDefer
    )

    if (-not $IgnoreDefer -and [string]$env:TAC9_DEFER_EXPLORER_RESTART -eq '1') {
        Write-Host "Explorer shell refresh deferred until the required restart: $Reason" -ForegroundColor DarkCyan
        return $true
    }

    $previousShell = Get-TaC9ExplorerShellProcess
    $previousProcessId = if ($previousShell) { [int]$previousShell.Id } else { 0 }

    if ($previousShell) {
        try {
            Write-Host "Refreshing the Windows shell once: $Reason" -ForegroundColor Yellow
            Stop-Process -Id $previousProcessId -Force -ErrorAction Stop
            try { [void]$previousShell.WaitForExit(5000) } catch {}
        } catch {
            Write-Host "WARN: Windows shell refresh was skipped because Explorer could not be stopped: $($_.Exception.Message)" -ForegroundColor DarkYellow
            return $false
        }
    }

    $restartedShell = Wait-TaC9ExplorerShellProcess -PreviousProcessId $previousProcessId -TimeoutMilliseconds 8000
    if ($restartedShell) {
        Write-Host "Windows shell refreshed without opening a File Explorer window." -ForegroundColor DarkGreen
        return $true
    }

    # If Explorer is still present with the old PID, never launch a second copy.
    # Launching explorer.exe while the shell is alive opens a folder window.
    $currentShell = Get-TaC9ExplorerShellProcess
    if ($currentShell) {
        Write-Host "WARN: Windows kept the existing shell process. No second Explorer instance was opened." -ForegroundColor DarkYellow
        return $false
    }

    try {
        $explorerPath = Join-Path $env:WINDIR 'explorer.exe'
        if (-not (Test-Path -LiteralPath $explorerPath -PathType Leaf)) { throw "Explorer was not found at $explorerPath" }
        Start-Process -FilePath $explorerPath -ErrorAction Stop | Out-Null
        $startedShell = Wait-TaC9ExplorerShellProcess -TimeoutMilliseconds 8000
        if (-not $startedShell) { throw 'Windows did not report a new shell process.' }
        Write-Host "Windows shell started without opening a File Explorer window." -ForegroundColor DarkGreen
        return $true
    } catch {
        Write-Host "WARN: Windows shell did not restart automatically: $($_.Exception.Message). Sign out or restart Windows." -ForegroundColor DarkYellow
        return $false
    }
}

function Assert-Admin {
    try {
        $admin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
        if (-not $admin) {
            Write-Host "WARNING: This script should be run as Administrator." -ForegroundColor Red
        }
    } catch {}
}
