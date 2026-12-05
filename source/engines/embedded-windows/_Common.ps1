# V81_CHILD_SCRIPT_LICENSE_GUARD_BEGIN
# User protection: child tweak/helper scripts may run only while the licensed Windows app is active.
# Fix: embedded scripts run from ProgramData, so use TAC9_BUNDLE_ROOT + WindowsAppActive marker instead of parent-walking only.
function TaC9-ChildSHA256Text {
    param([string]$Text)
    $sha = [Security.Cryptography.SHA256]::Create()
    try { return (($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes([string]$Text)) | ForEach-Object { $_.ToString('x2') }) -join '').ToUpperInvariant() }
    finally { try { $sha.Dispose() } catch {} }
}
function Test-TaC9ChildBundleRoot {
    param([string]$Path)
    try {
        if ([string]::IsNullOrWhiteSpace($Path)) { return $false }
        $full = [IO.Path]::GetFullPath($Path)
        if (-not (Test-Path -LiteralPath (Join-Path $full 'Apps') -PathType Container)) { return $false }
        foreach ($identity in @('TaC-_-9s Opti.exe','Update\channel.json','License\TaC9_License_Guard.ps1')) {
            if (Test-Path -LiteralPath (Join-Path $full $identity)) { return $true }
        }
    } catch {}
    return $false
}
function TaC9-ChildFindRoot {
    param([string]$Start)
    try {
        $hint = [string]$env:TAC9_BUNDLE_ROOT
        if (Test-TaC9ChildBundleRoot -Path $hint) { return [IO.Path]::GetFullPath($hint) }
    } catch {}
    try {
        $dir = [System.IO.DirectoryInfo]::new($Start)
        for ($i=0; $i -lt 14; $i++) {
            if (Test-TaC9ChildBundleRoot -Path $dir.FullName) { return $dir.FullName }
            if ($null -eq $dir.Parent) { break }
            $dir = $dir.Parent
        }
    } catch {}
    return ''
}
function TaC9-ChildGetSavedLicenseKey {
    param([string]$Root)
    $paths = New-Object Collections.Generic.List[string]
    if (-not [string]::IsNullOrWhiteSpace([string]$env:LOCALAPPDATA)) {
        $paths.Add((Join-Path $env:LOCALAPPDATA 'TaC9\License\license.tac9'))
    }
    if (-not [string]::IsNullOrWhiteSpace($Root)) {
        $paths.Add((Join-Path $Root 'license.tac9'))
        $paths.Add((Join-Path $Root 'License\Runtime\license.tac9'))
    }
    foreach ($p in $paths) {
        $cipher = $null
        $plain = $null
        try {
            if (-not (Test-Path -LiteralPath $p -PathType Leaf)) { continue }
            $o = Get-Content -LiteralPath $p -Raw | ConvertFrom-Json
            if ($o.protected_key) {
                Add-Type -AssemblyName System.Security -ErrorAction Stop
                $cipher = [Convert]::FromBase64String(([string]$o.protected_key).Trim())
                $entropy = [Text.Encoding]::UTF8.GetBytes('TaC9-License-v49')
                $plain = [Security.Cryptography.ProtectedData]::Unprotect(
                    $cipher,
                    $entropy,
                    [Security.Cryptography.DataProtectionScope]::CurrentUser)
                return ([Text.Encoding]::UTF8.GetString($plain)).Trim()
            }
            if ($o.license_key) { return ([string]$o.license_key).Trim() }
        } catch {
        } finally {
            if ($plain) { [Array]::Clear($plain, 0, $plain.Length) }
            if ($cipher) { [Array]::Clear($cipher, 0, $cipher.Length) }
        }
    }
    return ''
}
function TaC9-ChildGetHWID {
    $p = New-Object Collections.Generic.List[string]
    try { $p.Add('MachineGuid=' + (Get-ItemPropertyValue 'HKLM:\SOFTWARE\Microsoft\Cryptography' -Name 'MachineGuid' -ErrorAction Stop)) } catch {}
    try { $p.Add('UUID=' + ((Get-CimInstance Win32_ComputerSystemProduct -ErrorAction Stop).UUID)) } catch {}
    try { $p.Add('BIOS=' + ((Get-CimInstance Win32_BIOS -ErrorAction Stop).SerialNumber)) } catch {}
    try { $p.Add('BOARD=' + ((Get-CimInstance Win32_BaseBoard -ErrorAction Stop).SerialNumber)) } catch {}
    try { $p.Add('CPU=' + ((Get-CimInstance Win32_Processor -ErrorAction Stop | Select-Object -First 1).ProcessorId)) } catch {}
    try { $d = Get-CimInstance Win32_DiskDrive -ErrorAction Stop | Sort-Object Index | Select-Object -First 1; if ($d) { $p.Add('DISK=' + $d.SerialNumber) } } catch {}
    if ($p.Count -eq 0) { $p.Add('FallbackComputer=' + $env:COMPUTERNAME); $p.Add('FallbackUser=' + $env:USERNAME) }
    return (TaC9-ChildSHA256Text (($p | Where-Object { $_ }) -join '|'))
}
function Test-TaC9WindowsAppActiveMarker {
    param([string]$Root)
    try {
        if ([string]::IsNullOrWhiteSpace($Root)) { return $false }
        $marker = Join-Path $Root 'License\Runtime\WindowsAppActive.json'
        if (-not (Test-Path -LiteralPath $marker)) { return $false }
        $key = TaC9-ChildGetSavedLicenseKey -Root $Root
        if ([string]::IsNullOrWhiteSpace($key)) { return $false }
        $o = Get-Content -LiteralPath $marker -Raw | ConvertFrom-Json
        if ([string]$o.app_id -ne 'windows') { return $false }
        $expiresValue = $o.expires_at
        if ($expiresValue -is [datetime]) {
            $expiresText = ([datetime]$expiresValue).ToString('o', [Globalization.CultureInfo]::InvariantCulture)
        } elseif ($expiresValue -is [datetimeoffset]) {
            $expiresText = ([datetimeoffset]$expiresValue).ToString('o', [Globalization.CultureInfo]::InvariantCulture)
        } else {
            $expiresText = ([string]$expiresValue).Trim()
        }
        $expires = [datetimeoffset]::Parse($expiresText, [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::RoundtripKind)
        if ([datetimeoffset]::Now -gt $expires) { return $false }
        $hwid = TaC9-ChildGetHWID
        $keyHash = TaC9-ChildSHA256Text $key
        if ([string]$o.hwid_hash -ne [string]$hwid) { return $false }
        if ([string]$o.license_key_hash -ne [string]$keyHash) { return $false }
        $secret = 'PUBLIC_SOURCE_SESSION_SECRET'
        $expected = TaC9-ChildSHA256Text (('windows|{0}|{1}|{2}|{3}' -f $hwid,$keyHash,$expiresText,$secret))
        return ([string]$o.token -eq [string]$expected)
    } catch { return $false }
}
function Test-TaC9WindowsTweakLicensedSession {
    try {
        $start = if ($PSScriptRoot) { $PSScriptRoot } else { Split-Path -Parent $MyInvocation.MyCommand.Path }
        $root = TaC9-ChildFindRoot -Start $start
        if (Test-TaC9WindowsAppActiveMarker -Root $root) { return $true }
        if ([string]::IsNullOrWhiteSpace($root)) { throw 'TaC9 root folder was not found.' }
        $guard = Join-Path $root 'License\TaC9_License_Guard.ps1'
        if (-not (Test-Path -LiteralPath $guard)) { throw 'TaC9 license guard is missing.' }
        $p = Start-Process -FilePath 'powershell.exe' -ArgumentList @('-NoLogo','-NoProfile','-ExecutionPolicy','Bypass','-File',$guard,'-AppId','windows','-AppName','Windows App','-ValidateSession','-Silent') -WindowStyle Hidden -Wait -PassThru
        return ($p.ExitCode -eq 0)
    } catch {
        try { Write-Host ('TaC9 child license guard failed: ' + $_.Exception.Message) -ForegroundColor Red } catch {}
        return $false
    }
}
if (-not (Test-TaC9WindowsTweakLicensedSession)) {
    try {
        Add-Type -AssemblyName System.Windows.Forms -ErrorAction SilentlyContinue
        [System.Windows.Forms.MessageBox]::Show('This tweak is locked. Open the TaC9 Launcher, save a valid license key, open the Windows Optimization App, then run the tweak from inside the app. For HWID reset or renewal, DM tac-_-9 on Discord.','TaC9 License Required','OK','Error') | Out-Null
    } catch {}
    Write-Host 'TaC9 LICENSE REQUIRED: run this tweak from the licensed Windows Optimization App.' -ForegroundColor Red
    exit 66
}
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
