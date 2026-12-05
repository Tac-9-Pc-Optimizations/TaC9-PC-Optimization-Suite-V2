# TaC9 emergency startup trace - writes before UI loads
try {
  $tac9TempLog = Join-Path $env:TEMP "TaC9_Windows_App_EarlyStart.log"
  Add-Content -LiteralPath $tac9TempLog -Value ("[{0}] Windows app started." -f (Get-Date).ToString("yyyy-MM-dd HH:mm:ss")) -Encoding UTF8 -Force
} catch {}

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
function Get-TaC9WindowsFreeActionIdentity {
    param([string]$Action)
    switch -Exact ($Action) {
        { $_ -in @('query-personal-tweaks','apply-personal-tweak','undo-personal-tweak',
                'query-startup-apps','set-startup-app','query-scheduled-tasks','set-scheduled-task',
                'query-preferences','set-preference','query-cleanup-scan','cleanup-selected','cleanup-open-folder') } {
            return ('windows_free_' + $Action.ToLowerInvariant())
        }
    }
    return ''
}

$taC9GuardIdentity = Get-TaC9WindowsFreeActionIdentity (Get-TaC9GuardArgument -Values @($args) -Name 'premium-action')
if (-not $taC9GuardIdentity) { $taC9GuardIdentity = 'windows' }
if (-not (Test-TaC9StableLauncherAuthorization -AppId $taC9GuardIdentity -TicketPath $taC9GuardTicket)) {
    if ([string]::IsNullOrWhiteSpace((Get-TaC9GuardArgument -Values @($args) -Name 'premium-action'))) {
        try {
            Add-Type -AssemblyName System.Windows.Forms -ErrorAction SilentlyContinue
            [System.Windows.Forms.MessageBox]::Show(
                "Open TaC9 Windows from the official protected TaC9 suite.",
                'TaC9 Protected Runtime',
                [System.Windows.Forms.MessageBoxButtons]::OK,
                [System.Windows.Forms.MessageBoxIcon]::Error) | Out-Null
        } catch {}
    }
    exit 66
}
# TAC9_STABLE_COMPILED_LICENSE_GUARD_END
# TAC9_PREMIUM_WINDOWS_FAST_START_BEGIN
$script:TaC9PremiumCommandLine = @($args)
$script:TaC9PremiumStartupAction = Get-TaC9GuardArgument -Values $script:TaC9PremiumCommandLine -Name 'premium-action'
$script:TaC9PremiumCommandMode = -not [string]::IsNullOrWhiteSpace($script:TaC9PremiumStartupAction)
# TAC9_PREMIUM_WINDOWS_FAST_START_END


# ============================================================
# TaC9 Fresh Windows Optimization App
# Licensed 3-App you build
# Embedded protected scripts. Full screen + scalable UI. Background PNG.
# ============================================================

$ErrorActionPreference = "Continue"

function Get-AppRoot {
    return [AppDomain]::CurrentDomain.BaseDirectory.TrimEnd('\\')
}

$AppRoot = Get-AppRoot
# V67: do not create/expose Windows tweak scripts inside the you bundle folder.
# They extract to a hidden ProgramData runtime folder instead.
$RuntimeBase = Join-Path $env:ProgramData "TaC9\WindowsRuntime"
if ([string]::IsNullOrWhiteSpace($env:ProgramData)) { $RuntimeBase = Join-Path $env:LOCALAPPDATA "TaC9\WindowsRuntime" }
$ScriptsDir = Join-Path $RuntimeBase "Scripts_v3_7e78824e9e074928"
$LogsDir = if (-not [string]::IsNullOrWhiteSpace($env:ProgramData)) {
    Join-Path $env:ProgramData 'TaC9\Logs\Windows'
} else {
    Join-Path $AppRoot 'Logs'
}
$env:TAC9_LOGS_DIR = $LogsDir
$RawDir = Join-Path $AppRoot "Raw_Source_Files"
$AssetsDir = Join-Path $AppRoot "Assets"
foreach ($d in @($RuntimeBase,$LogsDir,$RawDir,$AssetsDir)) {
    if (-not (Test-Path -LiteralPath $d)) { New-Item -ItemType Directory -Path $d -Force | Out-Null }
    try {
        $di = Get-Item -LiteralPath $d -Force -ErrorAction SilentlyContinue
        if ($di -and ($d -like "*WindowsRuntime*")) { $di.Attributes = $di.Attributes -bor [System.IO.FileAttributes]::Hidden -bor [System.IO.FileAttributes]::System }
    } catch {}
}


# TaC9 silent restore-point protection prep.
# Runs once when the Windows app starts so restore points do not get deleted from tiny shadow-copy storage.
# Does NOT delete restore points and does NOT create a restore point just for opening the app.
function Invoke-TaC9SilentRestoreProtectionPrep {
    try {
        $log = Join-Path $LogsDir 'TaC9_Restore_Protection_Prep.log'
        $ts = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
        Add-Content -LiteralPath $log -Value "[$ts] Starting silent restore protection prep." -Encoding UTF8 -Force

        $sysDrive = if ($env:SystemDrive) { $env:SystemDrive } else { 'C:' }
        $driveRoot = $sysDrive + '\'

        try { New-Item -Path 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\SystemRestore' -Force | Out-Null } catch {}
        try {
            Set-ItemProperty -Path 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\SystemRestore' -Name 'SystemRestorePointCreationFrequency' -Type DWord -Value 0 -Force -ErrorAction SilentlyContinue
            Add-Content -LiteralPath $log -Value "[$ts] Set SystemRestorePointCreationFrequency=0." -Encoding UTF8 -Force
        } catch { Add-Content -LiteralPath $log -Value "[$ts] Frequency set warning: $($_.Exception.Message)" -Encoding UTF8 -Force }

        try {
            Enable-ComputerRestore -Drive $driveRoot -ErrorAction SilentlyContinue | Out-Null
            Add-Content -LiteralPath $log -Value "[$ts] Enable-ComputerRestore attempted on $driveRoot." -Encoding UTF8 -Force
        } catch { Add-Content -LiteralPath $log -Value "[$ts] Enable restore warning: $($_.Exception.Message)" -Encoding UTF8 -Force }

        try { & sc.exe config VSS start= demand | Out-Null } catch {}
        try { & sc.exe config swprv start= demand | Out-Null } catch {}
        try { Start-Service -Name VSS -ErrorAction SilentlyContinue } catch {}
        try { Start-Service -Name swprv -ErrorAction SilentlyContinue } catch {}

        try {
            $resizeOut = & vssadmin.exe Resize ShadowStorage /For=$sysDrive /On=$sysDrive /MaxSize=10% 2>&1 | Out-String
            Add-Content -LiteralPath $log -Value "[$ts] vssadmin resize output: $($resizeOut.Trim())" -Encoding UTF8 -Force
        } catch { Add-Content -LiteralPath $log -Value "[$ts] vssadmin resize warning: $($_.Exception.Message)" -Encoding UTF8 -Force }

        try {
            $listOut = & vssadmin.exe list shadowstorage 2>&1 | Out-String
            Add-Content -LiteralPath $log -Value "[$ts] shadowstorage after prep:`r`n$listOut" -Encoding UTF8 -Force
        } catch {}

        Add-Content -LiteralPath $log -Value "[$ts] Silent restore protection prep finished." -Encoding UTF8 -Force
    } catch {
        try { Add-Content -LiteralPath (Join-Path $LogsDir 'TaC9_Restore_Protection_Prep.log') -Value ("[{0}] Restore prep failed: {1}" -f (Get-Date).ToString('yyyy-MM-dd HH:mm:ss'), $_.Exception.Message) -Encoding UTF8 -Force } catch {}
    }
}
# Queries and individual settings use their immutable per-setting baseline.
# Preserve restore protection setup for workflows that create restore points.
$taC9PrepareRestoreProtection = -not $script:TaC9PremiumCommandMode
if ($script:TaC9PremiumStartupAction -eq 'apply-services') { $taC9PrepareRestoreProtection = $true }
if ($script:TaC9PremiumStartupAction -eq 'apply-cards') {
    $taC9PrepareRestoreProtection = -not (Test-Path -LiteralPath (Join-Path $LogsDir 'TaC9_First_Tweak_Restore_Point_Created.flag'))
}
if ($taC9PrepareRestoreProtection) { Invoke-TaC9SilentRestoreProtectionPrep }


# TaC9 V67: scripts are embedded inside this Windows app file and extracted to a hidden ProgramData runtime folder.
# This removes visible you-facing Scripts folders from the bundle and stops easy copy/paste stealing.
function Expand-TaC9EmbeddedWindowsScripts {
    # Each payload has its own cache. An old release's marker cannot select an
    # old DISM/SFC script, and missing or modified repair files are refreshed.
    $expectedDirectory = Join-Path $RuntimeBase 'Scripts_v3_7e78824e9e074928'
    if ([IO.Path]::GetFullPath($ScriptsDir) -ne [IO.Path]::GetFullPath($expectedDirectory)) {
        throw 'Windows repair cache path does not match this Suite payload.'
    }
    $marker=Join-Path $ScriptsDir '.tac9_7e78824e9e07492848362d727b1c4ceb7cc8b38561bc4dbec841a389bd0c829b.marker'
    $expected=@{
            '_Common.ps1' = 'C96C7562FCD6D21C5ABC7DEB49A2AE97C0C5BC272AED788F9910FBF82922EAFC'
            '18_Dism_RestoreHealth_SOLO.ps1' = 'DC535ED80220DDEA86A0C40C4EC25504DB5ED76EBEBC6605845CE7D809709DF4'
            '19_SFC_Scannow_SOLO.ps1' = '6E8E3935BEB6E6D0421182FF4A8B6E1BFD35E36E4CEE264B5B5317432BD83697'
    }
    function Test-TaC9RepairCache {
        foreach ($item in $expected.GetEnumerator()) {
            $file=Join-Path $ScriptsDir $item.Key
            if (-not [IO.File]::Exists($file)) { return $false }
            if (([IO.File]::GetAttributes($file) -band [IO.FileAttributes]::ReparsePoint) -ne 0) { throw 'Windows repair cache contains a linked file.' }
            $sha=[Security.Cryptography.SHA256]::Create(); $stream=[IO.File]::OpenRead($file)
            try { $actual=[BitConverter]::ToString($sha.ComputeHash($stream)).Replace('-','') }
            finally { $stream.Dispose(); $sha.Dispose() }
            if ($actual -ne $item.Value) { return $false }
        }
        return $true
    }
    if ([IO.Directory]::Exists($ScriptsDir) -and (([IO.File]::GetAttributes($ScriptsDir) -band [IO.FileAttributes]::ReparsePoint) -ne 0)) {
        throw 'Windows repair cache must be a regular directory.'
    }
    if ([IO.File]::Exists($marker) -and (Test-TaC9RepairCache)) { return }
    [void][IO.Directory]::CreateDirectory($ScriptsDir)
    Add-Type -AssemblyName System.IO.Compression
    $publicZipMemory = New-Object IO.MemoryStream
    $publicArchive = [IO.Compression.ZipArchive]::new($publicZipMemory,[IO.Compression.ZipArchiveMode]::Create,$true)
    try {
        foreach ($publicScript in Get-ChildItem -LiteralPath (Join-Path $PSScriptRoot 'embedded-windows') -File -Filter '*.ps1') {
            $publicEntry = $publicArchive.CreateEntry($publicScript.Name)
            $publicStream = $publicEntry.Open()
            try { $publicBytes = [IO.File]::ReadAllBytes($publicScript.FullName); $publicStream.Write($publicBytes,0,$publicBytes.Length) } finally { $publicStream.Dispose() }
        }
    } finally { $publicArchive.Dispose() }
    $b64 = [Convert]::ToBase64String($publicZipMemory.ToArray())
    $publicZipMemory.Dispose()
    Add-Type -AssemblyName System.IO.Compression
    $memory=[IO.MemoryStream]::new([Convert]::FromBase64String($b64))
    $zip=[IO.Compression.ZipArchive]::new($memory)
    try {
        $root=[IO.Path]::GetFullPath($ScriptsDir).TrimEnd('\')+'\'
        foreach ($entry in $zip.Entries) {
            $target=[IO.Path]::GetFullPath((Join-Path $ScriptsDir $entry.FullName))
            if (-not $target.StartsWith($root,[StringComparison]::OrdinalIgnoreCase)) { throw 'Windows script archive contains an invalid path.' }
            # Refuse links anywhere below the designated runtime directory.
            $probe=$target
            while ($probe.Length -ge $root.Length) {
                if (([IO.File]::Exists($probe) -or [IO.Directory]::Exists($probe)) -and (([IO.File]::GetAttributes($probe) -band [IO.FileAttributes]::ReparsePoint) -ne 0)) { throw 'Windows script extraction encountered a linked path.' }
                $probe=[IO.Path]::GetDirectoryName($probe)
            }
            if ([string]::IsNullOrEmpty($entry.Name)) { [void][IO.Directory]::CreateDirectory($target); continue }
            [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($target))
            $inputStream=$entry.Open(); $outputStream=[IO.File]::Open($target,[IO.FileMode]::Create,[IO.FileAccess]::Write)
            try { $inputStream.CopyTo($outputStream) } finally { $inputStream.Dispose(); $outputStream.Dispose() }
        }
    } finally { $zip.Dispose(); $memory.Dispose() }
    if (-not (Test-TaC9RepairCache)) { throw 'Windows repair scripts failed verification after extraction.' }
    # Retain the shared power-plan assets without deleting an existing runtime.
    $srcIncluded=Join-Path $AppRoot 'Included Files'
    $dstIncluded=Join-Path $RuntimeBase 'Included Files'
    if (Test-Path -LiteralPath $srcIncluded) {
        if ((Test-Path -LiteralPath $dstIncluded) -and (([IO.File]::GetAttributes($dstIncluded) -band [IO.FileAttributes]::ReparsePoint) -ne 0)) { throw 'Included Files cache must be a regular directory.' }
        Copy-Item -LiteralPath $srcIncluded -Destination $RuntimeBase -Recurse -Force -ErrorAction Stop
    }
    [IO.File]::WriteAllText($marker,'7e78824e9e07492848362d727b1c4ceb7cc8b38561bc4dbec841a389bd0c829b')
    try { [IO.File]::SetAttributes($ScriptsDir,([IO.File]::GetAttributes($ScriptsDir) -bor [IO.FileAttributes]::Hidden -bor [IO.FileAttributes]::System)) } catch {}
}
Expand-TaC9EmbeddedWindowsScripts


# V62: active Windows app marker. Long Apply All / Services runs can outlive the original launcher ticket.
# The Windows app creates this marker only after it was opened from a valid licensed launcher session.
function Write-TaC9WindowsAppActiveMarker {
    try {
        $root = TaC9-FindRoot -Start $AppRoot
        if ([string]::IsNullOrWhiteSpace($root)) { return }
        $runtime = Join-Path $root "License\Runtime"
        New-Item -ItemType Directory -Path $runtime -Force | Out-Null
        $key = TaC9-GetSavedLicenseKeyFast -Root $root
        if ([string]::IsNullOrWhiteSpace($key)) { return }
        $hwid = TaC9-GetHWIDFast
        $expires = (Get-Date).AddHours(8).ToString("o")
        $keyHash = TaC9-FastSHA256Text $key
        $secret = "PUBLIC_SOURCE_SESSION_SECRET"
        $token = TaC9-FastSHA256Text ("windows|$hwid|$keyHash|$expires|$secret")
        [pscustomobject]@{
            app_id="windows"
            hwid_hash=$hwid
            license_key_hash=$keyHash
            issued_at=(Get-Date).ToString("o")
            expires_at=$expires
            token=$token
            created_by="TaC9 Windows App V62 Active Marker"
        } | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath (Join-Path $runtime "WindowsAppActive.json") -Encoding UTF8 -Force
    } catch {}
}
Write-TaC9WindowsAppActiveMarker

# V73: root hint for hidden child tweak scripts extracted to ProgramData.
# Embedded scripts cannot find the bundle root from ProgramData by walking parents, so child PowerShell processes inherit this.
try { $env:TAC9_BUNDLE_ROOT = (TaC9-FindRoot -Start $AppRoot) } catch {}

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing


if (-not $script:TaC9PremiumCommandMode) {
# TaC9 V9: flicker-free WinForms helper for smoother dragging/resizing on full-screen image backgrounds.
try {
Add-Type -TypeDefinition @"
using System;
using System.Windows.Forms;
using System.Drawing;
public class TaC9FlickerFreeForm : Form {
    public void TaC9Ready() { }
    public TaC9FlickerFreeForm() {
        this.DoubleBuffered = true;
        this.SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.UserPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
        this.UpdateStyles();
    }
    protected override CreateParams CreateParams {
        get {
            CreateParams cp = base.CreateParams;
            cp.ExStyle |= 0x02000000; // WS_EX_COMPOSITED - reduces flicker while dragging/resizing.
            return cp;
        }
    }
}
public class TaC9TransparentPanel : Panel {
    public void TaC9Ready() { }
    public TaC9TransparentPanel() {
        this.DoubleBuffered = true;
        this.SetStyle(ControlStyles.SupportsTransparentBackColor | ControlStyles.AllPaintingInWmPaint | ControlStyles.UserPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
        this.BackColor = Color.Transparent;
        this.UpdateStyles();
    }
}

public class TaC9Switch : Control {
    public void TaC9Ready() { }
    private bool _isOn = true;
    public bool IsOn {
        get { return _isOn; }
        set { _isOn = value; this.Invalidate(); }
    }
    public TaC9Switch() {
        this.DoubleBuffered = true;
        this.Cursor = Cursors.Hand;
        this.Font = new Font("Segoe UI", 10, FontStyle.Bold);
        this.SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.UserPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
        this.BackColor = Color.FromArgb(4, 8, 18);
        this.UpdateStyles();
    }
    protected override void OnPaint(PaintEventArgs e) {
        base.OnPaint(e);
        e.Graphics.SmoothingMode = System.Drawing.Drawing2D.SmoothingMode.AntiAlias;
        Rectangle r = new Rectangle(1, 1, Math.Max(1, this.Width - 3), Math.Max(1, this.Height - 3));
        Color fill = IsOn ? Color.FromArgb(0, 95, 210) : Color.FromArgb(45, 50, 62);
        Color border = IsOn ? Color.FromArgb(255, 213, 45) : Color.FromArgb(120, 125, 140);
        using (SolidBrush b = new SolidBrush(fill)) { FillRound(e.Graphics, b, r, r.Height - 2); }
        using (Pen p = new Pen(border, 2)) { DrawRound(e.Graphics, p, r, r.Height - 2); }
        int knob = Math.Max(18, this.Height - 14);
        int kx = IsOn ? this.Width - knob - 8 : 8;
        Rectangle kr = new Rectangle(kx, (this.Height - knob) / 2, knob, knob);
        using (SolidBrush kb = new SolidBrush(Color.FromArgb(245,245,245))) { e.Graphics.FillEllipse(kb, kr); }
        string label = IsOn ? "SELECTED" : "SKIPPED";
        Rectangle tr = IsOn ? new Rectangle(8, 0, this.Width - knob - 18, this.Height) : new Rectangle(knob + 14, 0, this.Width - knob - 22, this.Height);
        using (SolidBrush tb = new SolidBrush(Color.White)) {
            using (StringFormat sf = new StringFormat()) {
                sf.Alignment = StringAlignment.Center;
                sf.LineAlignment = StringAlignment.Center;
                e.Graphics.DrawString(label, this.Font, tb, tr, sf);
            }
        }
    }
    private static System.Drawing.Drawing2D.GraphicsPath RoundPath(Rectangle bounds, int radius) {
        int d = Math.Max(2, radius);
        System.Drawing.Drawing2D.GraphicsPath path = new System.Drawing.Drawing2D.GraphicsPath();
        path.AddArc(bounds.X, bounds.Y, d, d, 180, 90);
        path.AddArc(bounds.Right - d, bounds.Y, d, d, 270, 90);
        path.AddArc(bounds.Right - d, bounds.Bottom - d, d, d, 0, 90);
        path.AddArc(bounds.X, bounds.Bottom - d, d, d, 90, 90);
        path.CloseFigure();
        return path;
    }
    private static void FillRound(Graphics g, Brush brush, Rectangle bounds, int radius) {
        using (System.Drawing.Drawing2D.GraphicsPath path = RoundPath(bounds, radius)) { g.FillPath(brush, path); }
    }
    private static void DrawRound(Graphics g, Pen pen, Rectangle bounds, int radius) {
        using (System.Drawing.Drawing2D.GraphicsPath path = RoundPath(bounds, radius)) { g.DrawPath(pen, path); }
    }
}
"@ -ReferencedAssemblies System.Windows.Forms,System.Drawing -ErrorAction SilentlyContinue
} catch {}

# TaC9 V17: unique safe switch class. Uses an opaque BackColor so WinForms never throws
# "Control does not support transparent background colors" during construction.
try {
Add-Type -TypeDefinition @"
using System;
using System.Windows.Forms;
using System.Drawing;
public class TaC9SwitchV17 : Control {
    public void TaC9Ready() { }
    private bool _isOn = true;
    public bool IsOn {
        get { return _isOn; }
        set { _isOn = value; this.Invalidate(); }
    }
    public TaC9SwitchV17() {
        this.DoubleBuffered = true;
        this.Cursor = Cursors.Hand;
        this.Font = new Font("Segoe UI", 10, FontStyle.Bold);
        this.BackColor = Color.FromArgb(4, 8, 18);
        this.SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.UserPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
        this.UpdateStyles();
    }
    protected override void OnPaint(PaintEventArgs e) {
        base.OnPaint(e);
        e.Graphics.SmoothingMode = System.Drawing.Drawing2D.SmoothingMode.AntiAlias;
        Rectangle r = new Rectangle(1, 1, Math.Max(1, this.Width - 3), Math.Max(1, this.Height - 3));
        Color fill = IsOn ? Color.FromArgb(0, 95, 210) : Color.FromArgb(42, 45, 55);
        Color border = IsOn ? Color.FromArgb(255, 213, 45) : Color.FromArgb(120, 125, 140);
        using (SolidBrush b = new SolidBrush(fill)) { FillRound(e.Graphics, b, r, r.Height - 2); }
        using (Pen p = new Pen(border, 2)) { DrawRound(e.Graphics, p, r, r.Height - 2); }
        int knob = Math.Max(18, this.Height - 14);
        int kx = IsOn ? this.Width - knob - 8 : 8;
        Rectangle kr = new Rectangle(kx, (this.Height - knob) / 2, knob, knob);
        using (SolidBrush kb = new SolidBrush(Color.FromArgb(245,245,245))) { e.Graphics.FillEllipse(kb, kr); }
        string label = IsOn ? "SELECTED" : "SKIPPED";
        Rectangle tr = IsOn ? new Rectangle(8, 0, this.Width - knob - 18, this.Height) : new Rectangle(knob + 14, 0, this.Width - knob - 22, this.Height);
        using (SolidBrush tb = new SolidBrush(Color.White)) {
            using (StringFormat sf = new StringFormat()) {
                sf.Alignment = StringAlignment.Center;
                sf.LineAlignment = StringAlignment.Center;
                e.Graphics.DrawString(label, this.Font, tb, tr, sf);
            }
        }
    }
    private static System.Drawing.Drawing2D.GraphicsPath RoundPath(Rectangle bounds, int radius) {
        int d = Math.Max(2, radius);
        System.Drawing.Drawing2D.GraphicsPath path = new System.Drawing.Drawing2D.GraphicsPath();
        path.AddArc(bounds.X, bounds.Y, d, d, 180, 90);
        path.AddArc(bounds.Right - d, bounds.Y, d, d, 270, 90);
        path.AddArc(bounds.Right - d, bounds.Bottom - d, d, d, 0, 90);
        path.AddArc(bounds.X, bounds.Bottom - d, d, d, 90, 90);
        path.CloseFigure();
        return path;
    }
    private static void FillRound(Graphics g, Brush brush, Rectangle bounds, int radius) {
        using (System.Drawing.Drawing2D.GraphicsPath path = RoundPath(bounds, radius)) { g.FillPath(brush, path); }
    }
    private static void DrawRound(Graphics g, Pen pen, Rectangle bounds, int radius) {
        using (System.Drawing.Drawing2D.GraphicsPath path = RoundPath(bounds, radius)) { g.DrawPath(pen, path); }
    }
}
"@ -ReferencedAssemblies System.Windows.Forms,System.Drawing -ErrorAction SilentlyContinue
} catch {}


# TaC9 V18: stable non-transparent scroll containers.
# WinForms transparent controls over a stretched Form background can smear/glitch while AutoScroll repaints.
# These containers use opaque dark paint + double buffering so scrolling stays clean.
try {
Add-Type -TypeDefinition @"
using System;
using System.Windows.Forms;
using System.Drawing;
public class TaC9StablePanelV18 : Panel {
    public void TaC9Ready() { }
    public TaC9StablePanelV18() {
        this.DoubleBuffered = true;
        this.BackColor = Color.FromArgb(4, 4, 6);
        this.SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.UserPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
        this.UpdateStyles();
    }
}
public class TaC9StableFlowPanelV18 : FlowLayoutPanel {
    public void TaC9Ready() { }
    public TaC9StableFlowPanelV18() {
        this.DoubleBuffered = true;
        this.BackColor = Color.FromArgb(4, 4, 6);
        this.SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.UserPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
        this.UpdateStyles();
    }
    protected override void OnScroll(ScrollEventArgs se) {
        base.OnScroll(se);
        this.Invalidate(true);
    }
    protected override void OnMouseWheel(MouseEventArgs e) {
        base.OnMouseWheel(e);
        this.Invalidate(true);
    }
}
"@ -ReferencedAssemblies System.Windows.Forms,System.Drawing -ErrorAction SilentlyContinue
} catch {}

# TaC9 V19: smooth-scroll background painter.
# This keeps the V16/V17 glass transparency look WITHOUT using true transparent scrolling containers.
# Each scroll/card panel repaints the correct piece of the main background image behind itself.
try {
Add-Type -TypeDefinition @"
using System;
using System.Drawing;
using System.Windows.Forms;
using System.Drawing.Drawing2D;

public static class TaC9BgPainterV19 {
    public static Image BackgroundSource;
    public static Control RootControl;
    private static Bitmap BackgroundCache;
    private static Size CachedSize = Size.Empty;

    public static void InvalidateCache() {
        try {
            if (BackgroundCache != null) { BackgroundCache.Dispose(); BackgroundCache = null; }
            CachedSize = Size.Empty;
        } catch { }
    }

    private static void EnsureCache() {
        try {
            if (BackgroundSource == null || RootControl == null || RootControl.IsDisposed) { return; }
            int w = Math.Max(1, RootControl.ClientSize.Width);
            int h = Math.Max(1, RootControl.ClientSize.Height);
            if (BackgroundCache != null && CachedSize.Width == w && CachedSize.Height == h) { return; }
            InvalidateCache();
            BackgroundCache = new Bitmap(w, h);
            CachedSize = new Size(w, h);
            using (Graphics cg = Graphics.FromImage(BackgroundCache)) {
                cg.SmoothingMode = SmoothingMode.HighSpeed;
                cg.InterpolationMode = InterpolationMode.Low;
                cg.PixelOffsetMode = PixelOffsetMode.HighSpeed;
                cg.CompositingQuality = CompositingQuality.HighSpeed;
                using (SolidBrush fallback = new SolidBrush(Color.FromArgb(4, 10, 24))) {
                    cg.FillRectangle(fallback, new Rectangle(0, 0, w, h));
                }
                float scale = Math.Min((float)w / Math.Max(1, BackgroundSource.Width), (float)h / Math.Max(1, BackgroundSource.Height));
                int dw = Math.Max(1, (int)(BackgroundSource.Width * scale));
                int dh = Math.Max(1, (int)(BackgroundSource.Height * scale));
                int dx = (w - dw) / 2;
                int dy = (h - dh) / 2;
                cg.DrawImage(BackgroundSource, new Rectangle(dx, dy, dw, dh));
            }
        } catch { }
    }

    public static void PaintBackground(Control c, Graphics g, int overlayAlpha) {
        g.SmoothingMode = SmoothingMode.HighSpeed;
        g.InterpolationMode = InterpolationMode.Low;
        g.PixelOffsetMode = PixelOffsetMode.HighSpeed;
        g.CompositingQuality = CompositingQuality.HighSpeed;

        Rectangle local = new Rectangle(0, 0, Math.Max(1, c.Width), Math.Max(1, c.Height));
        using (SolidBrush fallback = new SolidBrush(Color.FromArgb(4, 10, 24))) {
            g.FillRectangle(fallback, local);
        }

        try {
            EnsureCache();
            if (BackgroundCache != null && RootControl != null && !RootControl.IsDisposed) {
                Point p = RootControl.PointToClient(c.PointToScreen(Point.Empty));
                int sx = p.X; int sy = p.Y; int dx = 0; int dy = 0;
                int sw = Math.Max(1, c.Width); int sh = Math.Max(1, c.Height);
                if (sx < 0) { dx = -sx; sw += sx; sx = 0; }
                if (sy < 0) { dy = -sy; sh += sy; sy = 0; }
                if (sx + sw > BackgroundCache.Width) { sw = BackgroundCache.Width - sx; }
                if (sy + sh > BackgroundCache.Height) { sh = BackgroundCache.Height - sy; }
                if (sw > 0 && sh > 0) {
                    Rectangle src = new Rectangle(sx, sy, sw, sh);
                    Rectangle dest = new Rectangle(dx, dy, sw, sh);
                    g.DrawImage(BackgroundCache, dest, src, GraphicsUnit.Pixel);
                }
            }
        } catch { }

        if (overlayAlpha > 0) {
            using (SolidBrush shade = new SolidBrush(Color.FromArgb(Math.Max(0, Math.Min(255, overlayAlpha)), 4, 10, 24))) {
                g.FillRectangle(shade, local);
            }
        }
    }
}

public class TaC9BackgroundPanelV19 : Panel {
    public int OverlayAlpha = 45;
    public void TaC9Ready() { }
    public TaC9BackgroundPanelV19() {
        this.DoubleBuffered = true;
        this.BackColor = Color.FromArgb(4, 10, 24);
        this.SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.UserPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
        this.UpdateStyles();
    }
    protected override void OnPaintBackground(PaintEventArgs e) {
        TaC9BgPainterV19.PaintBackground(this, e.Graphics, OverlayAlpha);
    }
    protected override void OnScroll(ScrollEventArgs se) { base.OnScroll(se); this.Invalidate(true); this.Update(); }
}

public class TaC9BackgroundFlowPanelV19 : FlowLayoutPanel {
    public int OverlayAlpha = 38;
    public void TaC9Ready() { }
    public TaC9BackgroundFlowPanelV19() {
        this.DoubleBuffered = true;
        this.BackColor = Color.FromArgb(4, 10, 24);
        this.SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.UserPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
        this.UpdateStyles();
    }
    protected override void OnPaintBackground(PaintEventArgs e) {
        TaC9BgPainterV19.PaintBackground(this, e.Graphics, OverlayAlpha);
    }
    protected override void OnScroll(ScrollEventArgs se) { base.OnScroll(se); this.Invalidate(true); this.Update(); }
    protected override void OnMouseWheel(MouseEventArgs e) { base.OnMouseWheel(e); this.Invalidate(true); this.Update(); }
}

public class TaC9GlassPanelV19 : Panel {
    public int GlassAlpha = 172;
    public void TaC9Ready() { }
    public TaC9GlassPanelV19() {
        this.DoubleBuffered = true;
        this.BackColor = Color.FromArgb(4, 10, 24);
        this.SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.UserPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
        this.UpdateStyles();
    }
    protected override void OnPaintBackground(PaintEventArgs e) {
        TaC9BgPainterV19.PaintBackground(this, e.Graphics, 0);
    }
    protected override void OnPaint(PaintEventArgs e) {
        base.OnPaint(e);
        Graphics g = e.Graphics;
        g.SmoothingMode = SmoothingMode.AntiAlias;
        Rectangle r = new Rectangle(0, 0, Math.Max(1, this.Width - 1), Math.Max(1, this.Height - 1));
        using (SolidBrush fill = new SolidBrush(Color.FromArgb(Math.Max(0, Math.Min(255, GlassAlpha)), 4, 4, 6))) {
            g.FillRectangle(fill, r);
        }
        using (Pen blue = new Pen(Color.FromArgb(210, 0, 96, 255), 1)) {
            g.DrawRectangle(blue, r);
        }
        using (Pen gold = new Pen(Color.FromArgb(185, 255, 213, 45), 2)) {
            g.DrawLine(gold, 0, 0, this.Width, 0);
        }
    }
}
"@ -ReferencedAssemblies System.Windows.Forms,System.Drawing -ErrorAction SilentlyContinue
} catch {}

# TaC9 V29: deterministic metallic one-line Windows title. The control keeps a
# stable vertical size and compresses only horizontally when a smaller desktop
# needs it, so the title never collides with the flanking emblems or buttons.
try {
Add-Type -TypeDefinition @"
using System;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Windows.Forms;

public sealed class TaC9WindowsBrandTitleV29 : Control {
    public void TaC9Ready() { }

    public TaC9WindowsBrandTitleV29() {
        this.DoubleBuffered = true;
        this.TabStop = false;
        this.SetStyle(
            ControlStyles.SupportsTransparentBackColor |
            ControlStyles.AllPaintingInWmPaint |
            ControlStyles.UserPaint |
            ControlStyles.OptimizedDoubleBuffer |
            ControlStyles.ResizeRedraw,
            true);
        this.BackColor = Color.Transparent;
        this.UpdateStyles();
    }

    private static GraphicsPath MakeSegment(FontFamily family, string text, float x, float emSize) {
        GraphicsPath path = new GraphicsPath();
        path.AddString(
            text,
            family,
            (int)(FontStyle.Bold | FontStyle.Italic),
            emSize,
            new PointF(x, 0.0f),
            StringFormat.GenericTypographic);
        return path;
    }

    private static RectangleF Union(RectangleF a, RectangleF b) {
        float left = Math.Min(a.Left, b.Left);
        float top = Math.Min(a.Top, b.Top);
        float right = Math.Max(a.Right, b.Right);
        float bottom = Math.Max(a.Bottom, b.Bottom);
        return RectangleF.FromLTRB(left, top, right, bottom);
    }

    private static void PaintSegment(Graphics g, GraphicsPath path, Color top, Color bottom) {
        using (GraphicsPath shadow = (GraphicsPath)path.Clone()) {
            using (Matrix shadowMove = new Matrix(1, 0, 0, 1, 4, 5)) {
                shadow.Transform(shadowMove);
            }
            using (SolidBrush shadowBrush = new SolidBrush(Color.FromArgb(205, 0, 0, 0))) {
                g.FillPath(shadowBrush, shadow);
            }
        }

        RectangleF bounds = path.GetBounds();
        if (bounds.Width < 1.0f || bounds.Height < 1.0f) { return; }
        using (Pen darkEdge = new Pen(Color.FromArgb(245, 0, 0, 0), 7.0f)) {
            darkEdge.LineJoin = LineJoin.Round;
            g.DrawPath(darkEdge, path);
        }
        using (Pen goldEdge = new Pen(Color.FromArgb(255, 220, 35), 2.6f)) {
            goldEdge.LineJoin = LineJoin.Round;
            g.DrawPath(goldEdge, path);
        }
        using (LinearGradientBrush fill = new LinearGradientBrush(bounds, top, bottom, LinearGradientMode.Vertical)) {
            g.FillPath(fill, path);
        }
        using (Pen highlight = new Pen(Color.FromArgb(190, 255, 255, 255), 0.9f)) {
            highlight.LineJoin = LineJoin.Round;
            g.DrawPath(highlight, path);
        }
    }

    protected override void OnPaint(PaintEventArgs e) {
        base.OnPaint(e);
        if (this.Width < 80 || this.Height < 28) { return; }

        Graphics g = e.Graphics;
        g.SmoothingMode = SmoothingMode.AntiAlias;
        g.InterpolationMode = InterpolationMode.HighQualityBicubic;
        g.PixelOffsetMode = PixelOffsetMode.HighQuality;
        g.CompositingQuality = CompositingQuality.HighQuality;

        using (FontFamily family = new FontFamily("Arial"))
        using (GraphicsPath silverLeft = MakeSegment(family, "TaC-_-9s", 0.0f, 72.0f)) {
            RectangleF leftBounds = silverLeft.GetBounds();
            float secondX = leftBounds.Right + 18.0f;
            using (GraphicsPath blueMiddle = MakeSegment(family, "FPS", secondX, 72.0f)) {
                RectangleF middleBounds = blueMiddle.GetBounds();
                float thirdX = middleBounds.Right + 20.0f;
                using (GraphicsPath silverRight = MakeSegment(family, "WINDOWS OPTI APP", thirdX, 72.0f)) {
                    RectangleF all = Union(Union(leftBounds, middleBounds), silverRight.GetBounds());
                    float availableWidth = Math.Max(1.0f, this.Width - 22.0f);
                    float scaleX = Math.Min(1.0f, availableWidth / Math.Max(1.0f, all.Width));
                    float drawnWidth = all.Width * scaleX;
                    float dx = ((this.Width - drawnWidth) / 2.0f) - (all.X * scaleX);
                    float dy = ((this.Height - all.Height) / 2.0f) - all.Y - 1.0f;

                    using (Matrix fit = new Matrix(scaleX, 0, 0, 1, dx, dy)) {
                        silverLeft.Transform(fit);
                        blueMiddle.Transform(fit);
                        silverRight.Transform(fit);
                    }

                    PaintSegment(g, silverLeft, Color.FromArgb(255, 255, 255), Color.FromArgb(150, 154, 164));
                    PaintSegment(g, blueMiddle, Color.FromArgb(25, 145, 255), Color.FromArgb(0, 42, 176));
                    PaintSegment(g, silverRight, Color.FromArgb(255, 255, 255), Color.FromArgb(150, 154, 164));
                }
            }
        }
    }
}
"@ -ReferencedAssemblies System.Windows.Forms,System.Drawing -ErrorAction SilentlyContinue
} catch {}

}

function Enable-TaC9DoubleBuffer {
    param([System.Windows.Forms.Control]$Control)
    try {
        if ($Control -eq $null) { return }
        $prop = $Control.GetType().GetProperty("DoubleBuffered", [Reflection.BindingFlags] "NonPublic,Instance")
        if ($prop) { $prop.SetValue($Control, $true, $null) }
    } catch {}
}

function Is-Admin {
    try { return ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator) } catch { return $false }
}
function FontT([float]$Size,[System.Drawing.FontStyle]$Style=[System.Drawing.FontStyle]::Regular) {
    if ($script:TaC9WindowsFontCache -eq $null) { $script:TaC9WindowsFontCache = @{} }
    $key = ('{0:0.00}|{1}' -f $Size,[int]$Style)
    if (-not $script:TaC9WindowsFontCache.ContainsKey($key)) {
        try { $script:TaC9WindowsFontCache[$key] = New-Object System.Drawing.Font('Segoe UI', $Size, $Style) }
        catch { $script:TaC9WindowsFontCache[$key] = New-Object System.Drawing.Font('Arial', $Size, $Style) }
    }
    return $script:TaC9WindowsFontCache[$key]
}
function Pt([int]$x,[int]$y) { return New-Object System.Drawing.Point($x,$y) }
function Sz([int]$w,[int]$h) { return New-Object System.Drawing.Size($w,$h) }


# ============================================================
# TaC9 V16 stable brand theme: blue/yellow semi-glass layout, restore-point safety, switch toggles
# ============================================================

# V55: external-app topmost helper. Helper windows/folders/websites opened by the app are promoted above it without minimizing the app.
try {
Add-Type @"
using System;
using System.Runtime.InteropServices;
public class TaC9WinExternalTopTools {
    [DllImport("user32.dll")]
    public static extern bool SetWindowPos(IntPtr hWnd, IntPtr hWndInsertAfter, int X, int Y, int cx, int cy, UInt32 uFlags);
    [DllImport("user32.dll")]
    public static extern bool SetForegroundWindow(IntPtr hWnd);
    [DllImport("user32.dll")]
    public static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);
    public static readonly IntPtr HWND_TOPMOST = new IntPtr(-1);
    public const UInt32 SWP_NOSIZE = 0x0001;
    public const UInt32 SWP_NOMOVE = 0x0002;
    public const UInt32 SWP_SHOWWINDOW = 0x0040;
}
"@ -ErrorAction SilentlyContinue
} catch {}
function Set-TaC9WinExternalTopMost {
    param($ProcessObj, [string[]]$FallbackNames = @(), [int]$TimeoutSeconds = 6)
    $end = (Get-Date).AddSeconds($TimeoutSeconds)
    while ((Get-Date) -lt $end) {
        try {
            if ($ProcessObj -ne $null) {
                $ProcessObj.Refresh()
                if ($ProcessObj.MainWindowHandle -ne 0) {
                    $h = [IntPtr]$ProcessObj.MainWindowHandle
                    [void][TaC9WinExternalTopTools]::ShowWindow($h, 9)
                    [void][TaC9WinExternalTopTools]::SetWindowPos($h, [TaC9WinExternalTopTools]::HWND_TOPMOST, 0, 0, 0, 0, ([TaC9WinExternalTopTools]::SWP_NOMOVE -bor [TaC9WinExternalTopTools]::SWP_NOSIZE -bor [TaC9WinExternalTopTools]::SWP_SHOWWINDOW))
                    [void][TaC9WinExternalTopTools]::SetForegroundWindow($h)
                    return $true
                }
            }
            foreach ($n in $FallbackNames) {
                $p = Get-Process -Name $n -ErrorAction SilentlyContinue | Where-Object { $_.MainWindowHandle -ne 0 } | Sort-Object StartTime -Descending | Select-Object -First 1
                if ($p -and $p.MainWindowHandle -ne 0) {
                    $h = [IntPtr]$p.MainWindowHandle
                    [void][TaC9WinExternalTopTools]::ShowWindow($h, 9)
                    [void][TaC9WinExternalTopTools]::SetWindowPos($h, [TaC9WinExternalTopTools]::HWND_TOPMOST, 0, 0, 0, 0, ([TaC9WinExternalTopTools]::SWP_NOMOVE -bor [TaC9WinExternalTopTools]::SWP_NOSIZE -bor [TaC9WinExternalTopTools]::SWP_SHOWWINDOW))
                    [void][TaC9WinExternalTopTools]::SetForegroundWindow($h)
                    return $true
                }
            }
        } catch {}
        Start-Sleep -Milliseconds 250
    }
    return $false
}
function Start-TaC9WinExternalTopMost {
    param([string]$FilePath, [string]$ArgumentList = "", [string]$WorkingDirectory = "", [switch]$Admin, [string[]]$FallbackNames = @())
    $p = $null
    try {
        $splat = @{ FilePath = $FilePath; PassThru = $true }
        if ($ArgumentList) { $splat.ArgumentList = $ArgumentList }
        if ($WorkingDirectory) { $splat.WorkingDirectory = $WorkingDirectory }
        if ($Admin) { $splat.Verb = "RunAs" }
        $p = Start-Process @splat
    } catch {
        try {
            $splat = @{ FilePath = $FilePath }
            if ($ArgumentList) { $splat.ArgumentList = $ArgumentList }
            if ($WorkingDirectory) { $splat.WorkingDirectory = $WorkingDirectory }
            if ($Admin) { $splat.Verb = "RunAs" }
            Start-Process @splat
        } catch { throw }
    }
    try { [void](Set-TaC9WinExternalTopMost -ProcessObj $p -FallbackNames $FallbackNames -TimeoutSeconds 6) } catch {}
    return $p
}

$script:TaC9Blue       = [System.Drawing.Color]::FromArgb(0, 96, 255)
$script:TaC9Blue2      = [System.Drawing.Color]::FromArgb(0, 72, 210)
$script:TaC9BlueDark   = [System.Drawing.Color]::FromArgb(2, 10, 24)
$script:TaC9Yellow     = [System.Drawing.Color]::FromArgb(255, 202, 28)
$script:TaC9Yellow2    = [System.Drawing.Color]::FromArgb(255, 166, 0)
$script:TaC9Dark       = [System.Drawing.Color]::FromArgb(6, 7, 10)
$script:TaC9Panel      = [System.Drawing.Color]::FromArgb(5, 5, 7)
$script:TaC9Panel2     = [System.Drawing.Color]::FromArgb(8, 8, 10)
$script:TaC9PanelSoft  = [System.Drawing.Color]::FromArgb(12, 12, 14)
$script:TaC9Text       = [System.Drawing.Color]::FromArgb(238, 241, 247)
$script:TaC9Muted      = [System.Drawing.Color]::FromArgb(194, 204, 220)
$script:TaC9GlassBorder = [System.Drawing.Color]::FromArgb(255, 202, 28)

function Style-TaC9FlatButton {
    param([System.Windows.Forms.Button]$Button, [string]$Mode = "Blue")
    try {
        $Button.FlatStyle = "Flat"
        $Button.UseVisualStyleBackColor = $false
        $Button.Cursor = [System.Windows.Forms.Cursors]::Hand
        $Button.FlatAppearance.BorderSize = 2
        $Button.BackColor = [System.Drawing.Color]::FromArgb(3,5,9)
        $Button.ForeColor = $script:TaC9Yellow
        $Button.FlatAppearance.BorderColor = $script:TaC9Yellow
        $Button.FlatAppearance.MouseOverBackColor = [System.Drawing.Color]::FromArgb(30,24,4)
        $Button.FlatAppearance.MouseDownBackColor = [System.Drawing.Color]::FromArgb(45,34,2)
        $Button.Add_MouseEnter({ try { $this.BackColor = [System.Drawing.Color]::FromArgb(30,24,4) } catch {} })
        $Button.Add_MouseLeave({ try { $this.BackColor = [System.Drawing.Color]::FromArgb(3,5,9) } catch {} })
    } catch {}
}

function Enable-DoubleBuffer {
    param([System.Windows.Forms.Control]$Control)
    try {
        $prop = $Control.GetType().GetProperty("DoubleBuffered", [Reflection.BindingFlags] "NonPublic,Instance")
        if ($prop) { $prop.SetValue($Control, $true, $null) }
    } catch {}
}

function Set-BackgroundImageSafe {
    param([System.Windows.Forms.Form]$Form)
    $candidates = @(
        (Join-Path $AssetsDir "Correct_TaC9_Background.png"),
        (Join-Path $AssetsDir "You_Background.png"),
        (Join-Path $AssetsDir "TaC9_Background.png"),
        (Join-Path $AssetsDir "background.png")
    )
    foreach ($p in $candidates) {
        try {
            if (Test-Path -LiteralPath $p) {
                $img = [System.Drawing.Image]::FromFile($p)
                $Form.BackgroundImage = $img
                $Form.BackgroundImageLayout = [System.Windows.Forms.ImageLayout]::Zoom
                return
            }
        } catch {}
    }
}

function Get-TaC9ProgressWatermarkImage {
    try {
        if ($script:TaC9ProgressWatermarkImage -ne $null) { return $script:TaC9ProgressWatermarkImage }
        $candidates = @(
            (Join-Path $AssetsDir "Correct_TaC9_Background.png"),
            (Join-Path $AssetsDir "You_Background.png"),
            (Join-Path $AssetsDir "TaC9_Background.png"),
            (Join-Path $AssetsDir "background.png")
        )
        foreach ($p in $candidates) {
            if (Test-Path -LiteralPath $p) {
                $script:TaC9ProgressWatermarkImage = [System.Drawing.Image]::FromFile($p)
                return $script:TaC9ProgressWatermarkImage
            }
        }
    } catch {}
    return $null
}

function Get-TaC9ProgressLogoImage {
    try {
        if ($script:TaC9ProgressLogoImage -ne $null) { return $script:TaC9ProgressLogoImage }
        $candidates = @(
            (Join-Path $AssetsDir "TaC9_Emblem.png"),
            (Join-Path $AssetsDir "TaC9_Opti_App_Transparent.png"),
            (Join-Path $AssetsDir "UserEmblem.png")
        )
        foreach ($p in $candidates) {
            if (Test-Path -LiteralPath $p) {
                $script:TaC9ProgressLogoImage = [System.Drawing.Image]::FromFile($p)
                return $script:TaC9ProgressLogoImage
            }
        }
    } catch {}
    return $null
}

function Add-TaC9ProgressLogo {
    param([System.Windows.Forms.Form]$Form)
    try {
        $logoImg = Get-TaC9ProgressLogoImage
        if ($logoImg -eq $null) { return $null }
        $logo = New-Object System.Windows.Forms.PictureBox
        $logo.Image = $logoImg
        $logo.SizeMode = [System.Windows.Forms.PictureBoxSizeMode]::Zoom
        $logo.BackColor = [System.Drawing.Color]::Transparent
        $logo.Location = Pt 72 70
        $logo.Size = Sz 92 92
        $logo.Anchor = "Top,Left"
        $Form.Controls.Add($logo)
        return $logo
    } catch { return $null }
}

function New-TaC9ProgressCard {
    param([int]$X,[int]$Y,[int]$W,[int]$H)
    $card = New-Object System.Windows.Forms.Panel
    $card.Location = Pt $X $Y
    $card.Size = Sz $W $H
    $card.BackColor = [System.Drawing.Color]::FromArgb(210, 5, 7, 12)
    try { $card.BorderStyle = [System.Windows.Forms.BorderStyle]::FixedSingle } catch {}
    return $card
}

function Show-TaC9TopMostMessageBox {
    param(
        [System.Windows.Forms.Form]$Owner,
        [string]$Text,
        [string]$Title,
        [System.Windows.Forms.MessageBoxButtons]$Buttons = [System.Windows.Forms.MessageBoxButtons]::OK,
        [System.Windows.Forms.MessageBoxIcon]$Icon = [System.Windows.Forms.MessageBoxIcon]::Information,
        [System.Windows.Forms.MessageBoxDefaultButton]$DefaultButton = [System.Windows.Forms.MessageBoxDefaultButton]::Button1
    )
    $shim = $null
    $oldTopMost = $false
    $hadOwnerTopMost = $false
    $result = [System.Windows.Forms.DialogResult]::None
    try {
        if ($Owner -ne $null -and -not $Owner.IsDisposed) {
            try {
                $oldTopMost = [bool]$Owner.TopMost
                $hadOwnerTopMost = $true
                $Owner.TopMost = $true
                [void]$Owner.BringToFront()
                [void]$Owner.Activate()
            } catch {}
        }
        $shim = New-Object System.Windows.Forms.Form
        $shim.Text = $Title
        $shim.ShowInTaskbar = $false
        $shim.FormBorderStyle = [System.Windows.Forms.FormBorderStyle]::None
        $shim.Size = Sz 1 1
        $shim.StartPosition = [System.Windows.Forms.FormStartPosition]::Manual
        $shim.Opacity = 0.01
        $shim.TopMost = $true
        try {
            if ($Owner -ne $null -and -not $Owner.IsDisposed) {
                $shim.Location = Pt ([Math]::Max(0, $Owner.Left + [int]($Owner.Width / 2))) ([Math]::Max(0, $Owner.Top + [int]($Owner.Height / 2)))
            } else {
                $shim.StartPosition = [System.Windows.Forms.FormStartPosition]::CenterScreen
            }
        } catch {}
        [void]$shim.Show()
        try {
            [void]$shim.BringToFront()
            [void]$shim.Activate()
            [void]$shim.Focus()
        } catch {}
        $result = [System.Windows.Forms.MessageBox]::Show($shim, $Text, $Title, $Buttons, $Icon, $DefaultButton)
    } catch {
        try {
            $result = [System.Windows.Forms.MessageBox]::Show($Text, $Title, $Buttons, $Icon, $DefaultButton)
        } catch {
            $result = [System.Windows.Forms.DialogResult]::None
        }
    } finally {
        try {
            if ($shim -ne $null -and -not $shim.IsDisposed) {
                [void]$shim.Close()
                [void]$shim.Dispose()
            }
        } catch {}
        if ($hadOwnerTopMost -and $Owner -ne $null -and -not $Owner.IsDisposed) {
            try {
                $Owner.TopMost = $oldTopMost
                [void]$Owner.BringToFront()
                [void]$Owner.Activate()
            } catch {}
        }
    }
    return [System.Windows.Forms.DialogResult]$result
}

function Test-TaC9ExplicitRestartApproval {
    [OutputType([bool])]
    param([object]$Decision)

    # Fail closed: only one strongly typed DialogResult.Yes may authorize a restart.
    if ($Decision -isnot [System.Windows.Forms.DialogResult]) { return $false }
    return ([System.Windows.Forms.DialogResult]$Decision -eq [System.Windows.Forms.DialogResult]::Yes)
}

function Add-TaC9InstallerProgressChrome {
    param(
        [System.Windows.Forms.Form]$Form,
        [string]$ModeLabel = "WINDOWS APP"
    )
    if ($Form -eq $null) { return }
    try {
        $Form.BackColor = [System.Drawing.Color]::FromArgb(0,0,0)
        $Form.BackgroundImage = $null
        $Form.Add_Paint({
            try {
                $g = $_.Graphics
                $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
                $g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
                $cw = [Math]::Max(1, $this.ClientSize.Width)
                $ch = [Math]::Max(1, $this.ClientSize.Height)

                $outer = New-Object System.Drawing.Rectangle(45,40,([Math]::Max(1,$cw-90)),([Math]::Max(1,$ch-80)))
                $fill = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(244,3,4,7))
                $g.FillRectangle($fill, $outer)
                $fill.Dispose()

                $img = Get-TaC9ProgressWatermarkImage
                if ($img -ne $null) {
                    $scale = [Math]::Min($outer.Width / [double][Math]::Max(1,$img.Width), $outer.Height / [double][Math]::Max(1,$img.Height))
                    $dw = [int][Math]::Max(1, [Math]::Round($img.Width * $scale))
                    $dh = [int][Math]::Max(1, [Math]::Round($img.Height * $scale))
                    $dx = [int]($outer.Left + (($outer.Width - $dw) / 2))
                    $dy = [int]($outer.Top + (($outer.Height - $dh) / 2))
                    $dest = New-Object System.Drawing.Rectangle($dx,$dy,$dw,$dh)
                    $cm = New-Object System.Drawing.Imaging.ColorMatrix
                    $cm.Matrix33 = 0.16
                    $ia = New-Object System.Drawing.Imaging.ImageAttributes
                    $ia.SetColorMatrix($cm, [System.Drawing.Imaging.ColorMatrixFlag]::Default, [System.Drawing.Imaging.ColorAdjustType]::Bitmap)
                    $g.DrawImage($img, $dest, 0, 0, $img.Width, $img.Height, [System.Drawing.GraphicsUnit]::Pixel, $ia)
                    $ia.Dispose()
                }

                $shade = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(126,0,0,0))
                $g.FillRectangle($shade, $outer)
                $shade.Dispose()

                $logoImg = Get-TaC9ProgressLogoImage
                if ($logoImg -ne $null) {
                    $logoRect = New-Object System.Drawing.Rectangle(($outer.Left + 34),($outer.Top + 28),96,96)
                    $g.DrawImage($logoImg, $logoRect)
                }

                $gold = New-Object System.Drawing.Pen($script:TaC9Yellow, 2)
                $blue = New-Object System.Drawing.Pen($script:TaC9Yellow, 1)
                $soft = New-Object System.Drawing.Pen([System.Drawing.Color]::FromArgb(80,238,241,247), 1)
                $g.DrawRectangle($gold, $outer)
                $g.DrawLine($soft, $outer.Left + 35, $outer.Top + 150, $outer.Right - 35, $outer.Top + 150)
                $g.DrawLine($blue, $outer.Left + 35, $outer.Bottom - 76, $outer.Right - 35, $outer.Bottom - 76)

                $chipRect = New-Object System.Drawing.Rectangle(([Math]::Max($outer.Left + 40, $outer.Right - 260)),($outer.Top + 48),210,34)
                $chipFill = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(210,5,7,12))
                $g.FillRectangle($chipFill, $chipRect)
                $chipFill.Dispose()
                $g.DrawRectangle($gold, $chipRect)
                $chipFont = FontT 9 ([System.Drawing.FontStyle]::Bold)
                $chipBrush = New-Object System.Drawing.SolidBrush($script:TaC9Yellow)
                $sf = New-Object System.Drawing.StringFormat
                $sf.Alignment = [System.Drawing.StringAlignment]::Center
                $sf.LineAlignment = [System.Drawing.StringAlignment]::Center
                $g.DrawString(([string]$ModeLabel).ToUpperInvariant(), $chipFont, $chipBrush, $chipRect, $sf)
                $sf.Dispose()
                $chipBrush.Dispose()
                $chipFont.Dispose()
                $gold.Dispose()
                $blue.Dispose()
                $soft.Dispose()
            } catch {}
        })
        $Form.Add_Resize({ try { $this.Invalidate() } catch {} })
    } catch {}
}

function Start-VisiblePowerShell {
    param([string]$ScriptPath,[string]$Title="TaC9 Script")
    if (-not (Test-Path -LiteralPath $ScriptPath)) {
        [System.Windows.Forms.MessageBox]::Show("Missing script:`n$ScriptPath","Missing Script","OK","Error") | Out-Null
        return
    }

    # V21 fix: do NOT pass the whole runner through powershell.exe -Command.
    # Fast quoting inside -Command can break when paths have spaces or when C:\ style drives are inside strings.
    # Instead, write a real runner .ps1 file and launch it with -File. This fixes: The string is missing the terminator: ".
    $safeTitle = ([string]$Title).Replace("'","")
    $safeName = ($safeTitle -replace '[^A-Za-z0-9_\-. ]','_')
    if ([string]::IsNullOrWhiteSpace($safeName)) { $safeName = "TaC9_Script" }
    $runner = Join-Path $LogsDir ("TaC9_RUN_" + $safeName + "_" + (Get-Date -Format "yyyyMMdd_HHmmss") + ".ps1")
    $scriptLiteral = ([string]$ScriptPath).Replace("'", "''")
    $logsLiteral = ([string]$LogsDir).Replace("'", "''")

    $cmd = @"
`$host.UI.RawUI.WindowTitle = '$safeTitle'
Clear-Host
Write-Host 'TaC9 Fresh Windows Optimization App' -ForegroundColor Cyan
Write-Host 'Running: $safeTitle' -ForegroundColor Yellow
Write-Host 'Script: $scriptLiteral' -ForegroundColor DarkCyan
Write-Host ''
`$ScriptToRun = '$scriptLiteral'
# V90: verified restore point creation. Do not claim success unless a new restore point appears.
`$TaC9RestoreFlag = Join-Path '$logsLiteral' 'TaC9_First_Tweak_Restore_Point_Created.flag'
`$TaC9RestoreHistory = Join-Path '$logsLiteral' 'TaC9_Restore_Point_History.log'
`$TaC9RunAllowed = `$true
if (-not (Test-Path -LiteralPath `$TaC9RestoreFlag)) {
    Write-Host ''
    Write-Host 'TaC9 safety step: creating and VERIFYING a Windows restore point before the first tweak...' -ForegroundColor Yellow
    try {
        `$rpDrive = (`$env:SystemDrive + '\')
        try { New-Item -Path 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\SystemRestore' -Force | Out-Null } catch {}
        try { Set-ItemProperty -Path 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\SystemRestore' -Name 'SystemRestorePointCreationFrequency' -Type DWord -Value 0 -Force -ErrorAction SilentlyContinue } catch {}
        try { Enable-ComputerRestore -Drive `$rpDrive -ErrorAction SilentlyContinue | Out-Null } catch {}
        try { Set-Service -Name VSS -StartupType Manual -ErrorAction SilentlyContinue; Start-Service -Name VSS -ErrorAction SilentlyContinue } catch {}
        try { Set-Service -Name swprv -StartupType Manual -ErrorAction SilentlyContinue; Start-Service -Name swprv -ErrorAction SilentlyContinue } catch {}
        `$beforeSeq = `$null
        try { `$beforeSeq = (Get-ComputerRestorePoint | Sort-Object SequenceNumber -Descending | Select-Object -First 1).SequenceNumber } catch {}
        `$rpName = 'TaC9 Before Optimization ' + (Get-Date -Format 'yyyy-MM-dd HH:mm:ss')
        `$oldWarningPreference = `$WarningPreference
        try {
            `$WarningPreference = 'Stop'
            Checkpoint-Computer -Description `$rpName -RestorePointType 'MODIFY_SETTINGS' -ErrorAction Stop
        } catch {
            `$rpWarn = `$_.Exception.Message
            Write-Host ('Restore point command warning/error: ' + `$rpWarn) -ForegroundColor Yellow
        } finally {
            `$WarningPreference = `$oldWarningPreference
        }
        Start-Sleep -Seconds 2
        `$latest = `$null
        try { `$latest = Get-ComputerRestorePoint | Sort-Object SequenceNumber -Descending | Select-Object -First 1 } catch {}
        `$verified = `$false
        try { if (`$latest -and (`$null -eq `$beforeSeq -or [int]`$latest.SequenceNumber -gt [int]`$beforeSeq)) { `$verified = `$true } } catch {}
        if (`$verified) {
            `$rpLine = 'Created/verified: ' + (Get-Date).ToString('yyyy-MM-dd HH:mm:ss') + ' | ' + `$rpName + ' | Sequence=' + `$latest.SequenceNumber
            `$rpLine | Set-Content -LiteralPath `$TaC9RestoreFlag -Encoding UTF8 -Force
            try { Add-Content -LiteralPath `$TaC9RestoreHistory -Value `$rpLine -Encoding UTF8 -Force } catch {}
            Write-Host ('Restore point created and verified. Sequence=' + `$latest.SequenceNumber) -ForegroundColor Green
        } else {
            `$desc = if (`$latest) { [string]`$latest.Description } else { 'none' }
            `$seq = if (`$latest) { [string]`$latest.SequenceNumber } else { 'none' }
            `$rpLine = 'NOT VERIFIED: ' + (Get-Date).ToString('yyyy-MM-dd HH:mm:ss') + ' | Latest=' + `$desc + ' | Sequence=' + `$seq
            try { Add-Content -LiteralPath `$TaC9RestoreHistory -Value `$rpLine -Encoding UTF8 -Force } catch {}
            Write-Host 'Restore point was NOT verified. Continuing, but logger will show it.' -ForegroundColor Yellow
        }
    } catch {
        `$msg = `$_.Exception.Message
        try { Add-Content -LiteralPath `$TaC9RestoreHistory -Value ('FAILED: ' + (Get-Date).ToString('yyyy-MM-dd HH:mm:ss') + ' | ' + `$msg) -Encoding UTF8 -Force } catch {}
        Write-Host ('Restore point failed. Continuing: ' + `$msg) -ForegroundColor Yellow
    }
} else {
    Write-Host 'Restore point safety step already completed for this extracted app folder.' -ForegroundColor DarkGreen
}
Write-Host ''
if (`$TaC9RunAllowed) {
    & `$ScriptToRun
} else {
    Write-Host 'Stopped before running tweak because restore point was not created.' -ForegroundColor Red
    exit 1
}
Write-Host ''
`$TaC9ExitCode = 0
try { if (`$global:LASTEXITCODE -ne `$null) { `$TaC9ExitCode = [int]`$global:LASTEXITCODE } } catch { `$TaC9ExitCode = 0 }
Write-Host 'DONE: $safeTitle' -ForegroundColor Green
Write-Host 'TaC9 will close this PowerShell window automatically.' -ForegroundColor Yellow
Start-Sleep -Seconds 2
exit `$TaC9ExitCode
"@

    try {
        Set-Content -LiteralPath $runner -Value $cmd -Encoding UTF8 -Force
    } catch {
        [System.Windows.Forms.MessageBox]::Show("Could not write runner script:`n$runner`n`n$($_.Exception.Message)","Runner Write Error","OK","Error") | Out-Null
        return
    }

    # V22: quote the runner path as one argument. Without this, paths/titles with spaces can make PowerShell open then instantly close.
    $quotedRunner = '"' + ([string]$runner).Replace('"','\"') + '"'
    $runnerArguments = "-NoLogo -NoProfile -ExecutionPolicy Bypass -File $quotedRunner"
    if ([string]::IsNullOrWhiteSpace($runnerArguments)) {
        [System.Windows.Forms.MessageBox]::Show("Internal runner argument string was empty. The tweak was not started.","TaC9 Runner Error","OK","Error") | Out-Null
        return
    }
    if (Is-Admin) {
        Start-Process -FilePath "powershell.exe" -ArgumentList $runnerArguments -WorkingDirectory $ScriptsDir -WindowStyle Normal | Out-Null
    } else {
        Start-Process -FilePath "powershell.exe" -ArgumentList $runnerArguments -Verb RunAs -WorkingDirectory $ScriptsDir -WindowStyle Normal | Out-Null
    }
}

# ============================================================
# TaC9 Windows live-state engine
# Reads Windows itself. Selection/history JSON is never used as truth.
# ============================================================

$script:TaC9LiveStateSchema = 2
$script:TaC9LiveBaselineRoot = Join-Path $env:ProgramData 'TaC9\WindowsSettingsBaseline'
if ([string]::IsNullOrWhiteSpace($env:ProgramData)) {
    $script:TaC9LiveBaselineRoot = Join-Path $env:LOCALAPPDATA 'TaC9\WindowsSettingsBaseline'
}
$script:TaC9LiveBaselinePath = Join-Path $script:TaC9LiveBaselineRoot 'first-seen-baseline.json'
$script:TaC9LiveBaselineHashPath = Join-Path $script:TaC9LiveBaselineRoot 'first-seen-baseline.sha256'
$script:TaC9LiveAuditPath = Join-Path $LogsDir 'TaC9_Live_Settings_Audit.log'
$script:TaC9LiveManifest = $null
$script:TaC9LiveBaseline = $null
$script:TaC9LiveCache = @{}
$script:TaC9LiveCacheSeconds = 12
$script:TaC9LiveBcdCache = $null
$script:TaC9LiveBcdCacheAt = [datetime]::MinValue
$script:TaC9LiveMpCache = $null
$script:TaC9LiveMpCacheAt = [datetime]::MinValue
$script:TaC9LiveServiceCache = $null
$script:TaC9LiveServiceCacheAt = [datetime]::MinValue
$script:TaC9LivePowerCache = @{}
$script:TaC9PersonalTargetRoot = Join-Path $env:ProgramData 'TaC9\PersonalSettings'
if ([string]::IsNullOrWhiteSpace($env:ProgramData)) {
    $script:TaC9PersonalTargetRoot = Join-Path $env:LOCALAPPDATA 'TaC9\PersonalSettings'
}
$script:TaC9PersonalTargetPath = Join-Path $script:TaC9PersonalTargetRoot 'last-profile-target.json'

function Save-TaC9PersonalProfileTarget {
    param([ValidateSet(38,42)][int]$Win32PrioritySeparation)
    try {
        New-Item -ItemType Directory -Path $script:TaC9PersonalTargetRoot -Force | Out-Null
        $value = [PSCustomObject]@{
            Schema = 1
            Win32PrioritySeparation = $Win32PrioritySeparation
            SavedAt = (Get-Date).ToString('o')
        }
        $tmp = $script:TaC9PersonalTargetPath + '.tmp'
        [IO.File]::WriteAllText($tmp, ($value | ConvertTo-Json -Depth 4), [Text.UTF8Encoding]::new($false))
        Move-Item -LiteralPath $tmp -Destination $script:TaC9PersonalTargetPath -Force
    } catch {
        Write-TaC9LiveAudit ('Could not save the Personal Settings target: ' + $_.Exception.Message)
    }
}

function Get-TaC9PersonalWin32PriorityTarget {
    try {
        if (Test-Path -LiteralPath $script:TaC9PersonalTargetPath -PathType Leaf) {
            $saved = [IO.File]::ReadAllText($script:TaC9PersonalTargetPath) | ConvertFrom-Json -ErrorAction Stop
            $value = [int]$saved.Win32PrioritySeparation
            if ($value -in @(38,42)) { return $value }
        }
    } catch {}

    # Older builds did not save a stable target file. Recover the last explicit choice
    # from any retained generated runner so an existing 38/42 profile is not mislabeled.
    try {
        $runnerRoots = @(
            $LogsDir,
            (Join-Path $env:LOCALAPPDATA 'TaC9\ProtectedRuntime'),
            (Join-Path $env:ProgramData 'TaC9\WindowsRuntime')
        ) | Where-Object { $_ -and (Test-Path -LiteralPath $_ -PathType Container) } | Select-Object -Unique
        $latestRunner = $runnerRoots | ForEach-Object {
            Get-ChildItem -LiteralPath $_ -Filter 'TaC9_PERSONAL_SETTINGS_PROFILE_*.ps1' -File -Recurse -ErrorAction SilentlyContinue
        } | Sort-Object LastWriteTime -Descending | Select-Object -First 1
        if ($latestRunner) {
            $runnerText = [IO.File]::ReadAllText($latestRunner.FullName)
            if ($runnerText -match '(?m)^\$Win32PrioritySeparation\s*=\s*\[UInt32\](38|42)\s*$') {
                return [int]$Matches[1]
            }
        }
    } catch {}

    # A pre-v11.2.0.21 install may have applied the profile without leaving its
    # generated runner behind. Both 38 and 42 are intentional TaC9 choices, so
    # preserve the currently applied choice rather than relabeling 38 as wrong.
    try {
        $current = (Get-ItemProperty -LiteralPath 'HKLM:\SYSTEM\CurrentControlSet\Control\PriorityControl' -Name 'Win32PrioritySeparation' -ErrorAction Stop).Win32PrioritySeparation
        if ([int]$current -in @(38,42)) { return [int]$current }
    } catch {}
    return 42
}

function Write-TaC9LiveAudit {
    param([string]$Message)
    try {
        Add-Content -LiteralPath $script:TaC9LiveAuditPath -Value ('[{0}] {1}' -f (Get-Date).ToString('yyyy-MM-dd HH:mm:ss'), [string]$Message) -Encoding UTF8 -Force
    } catch {}
}

function New-TaC9LiveRegistryProbe {
    param(
        [int]$Card,
        [string]$Id,
        [string]$Name,
        [string]$Path,
        [string]$ValueName,
        [object]$Target,
        [string]$ValueKind = 'DWord',
        [string]$Note = ''
    )
    return [PSCustomObject]@{
        Card=$Card; Id=$Id; Name=$Name; Type='Registry'; Path=$Path; ValueName=$ValueName
        Target=$Target; ValueKind=$ValueKind; Note=$Note; Reversible=$true; CanApply=$true
    }
}

function New-TaC9LiveRegistryAbsentProbe {
    param([int]$Card,[string]$Id,[string]$Name,[string]$Path,[string]$ValueName,[string]$Note='')
    return [PSCustomObject]@{
        Card=$Card; Id=$Id; Name=$Name; Type='RegistryAbsent'; Path=$Path; ValueName=$ValueName
        Target='Not configured'; ValueKind=''; Note=$Note; Reversible=$true; CanApply=$true
    }
}

function New-TaC9LiveRegistryTokenProbe {
    param([int]$Card,[string]$Id,[string]$Name,[string]$Path,[string]$ValueName,[string]$Token,[string]$Note='')
    return [PSCustomObject]@{
        Card=$Card; Id=$Id; Name=$Name; Type='RegistryToken'; Path=$Path; ValueName=$ValueName
        Target=$Token; ValueKind='String'; Note=$Note; Reversible=$true; CanApply=$true
    }
}

function New-TaC9LiveServiceProbe {
    param([int]$Card,[string]$Id,[string]$Name,[string]$ServiceName,[string]$StartMode,[string]$RunState='Any',[string]$Note='')
    return [PSCustomObject]@{
        Card=$Card; Id=$Id; Name=$Name; Type='Service'; ServiceName=$ServiceName
        Target=($StartMode + ' / ' + $RunState); StartMode=$StartMode; RunState=$RunState
        Note=$Note; Reversible=$true; CanApply=$true
    }
}

function New-TaC9LiveBcdProbe {
    param([int]$Card,[string]$Id,[string]$Name,[string]$Element,[string]$Target,[string]$Note='')
    return [PSCustomObject]@{
        Card=$Card; Id=$Id; Name=$Name; Type='Bcd'; Element=$Element; Target=$Target
        Note=$Note; Reversible=$true; CanApply=$true
    }
}

function New-TaC9LiveMpProbe {
    param([int]$Card,[string]$Id,[string]$Name,[string]$Property,[object]$Target,[string]$Note='')
    return [PSCustomObject]@{
        Card=$Card; Id=$Id; Name=$Name; Type='MpPreference'; Property=$Property; Target=$Target
        Note=$Note; Reversible=$true; CanApply=$true
    }
}

function New-TaC9LivePowerSettingProbe {
    param([int]$Card,[string]$Id,[string]$Name,[string]$SubGroup,[string]$Setting,[Nullable[int64]]$AcTarget,[Nullable[int64]]$DcTarget,[string]$Note='')
    return [PSCustomObject]@{
        Card=$Card; Id=$Id; Name=$Name; Type='PowerSetting'; SubGroup=$SubGroup; Setting=$Setting
        AcTarget=$AcTarget; DcTarget=$DcTarget; Note=$Note; Reversible=$true; CanApply=$true
    }
}

function New-TaC9LiveSpecialProbe {
    param([int]$Card,[string]$Id,[string]$Name,[string]$SpecialType,[object]$Target,[bool]$Reversible=$false,[bool]$CanApply=$false,[string]$Note='')
    return [PSCustomObject]@{
        Card=$Card; Id=$Id; Name=$Name; Type=$SpecialType; Target=$Target
        Note=$Note; Reversible=$Reversible; CanApply=$CanApply
    }
}

function ConvertTo-TaC9LiveRegistryPath {
    param([string]$Path)
    if ([string]::IsNullOrWhiteSpace($Path)) { return '' }
    $value = $Path.Trim()
    if ($value -match '^HKCU\\') { return 'HKCU:\' + $value.Substring(5) }
    if ($value -match '^HKLM\\') { return 'HKLM:\' + $value.Substring(5) }
    if ($value -match '^HKEY_CURRENT_USER\\') { return 'HKCU:\' + $value.Substring(18) }
    if ($value -match '^HKEY_LOCAL_MACHINE\\') { return 'HKLM:\' + $value.Substring(19) }
    return $value
}

function Get-TaC9LiveAstLiteral {
    param([System.Management.Automation.Language.Ast]$Ast)
    if (-not $Ast) { return [PSCustomObject]@{Success=$false;Value=$null} }
    try {
        $value = $Ast.SafeGetValue()
        return [PSCustomObject]@{Success=$true;Value=$value}
    } catch {
        return [PSCustomObject]@{Success=$false;Value=$null}
    }
}

function Add-TaC9DiscoveredLiteralRegistryProbes {
    param([object]$ProbeList)
    if (-not $ProbeList -or [string]::IsNullOrWhiteSpace([string]$ScriptsDir)) { return }

    $itemSource = @()
    try { $itemSource = @($script:Items | Where-Object { $null -ne $_ }) } catch {}
    if ($itemSource.Count -eq 0) {
        foreach ($cardOrder in Get-TaC9LivePersistentCardOrders) {
            $fallbackItem = Get-TaC9LiveCardDefinition -CardOrder ([int]$cardOrder)
            if ($fallbackItem) { $itemSource += $fallbackItem }
        }
    }
    if ($itemSource.Count -eq 0) { return }

    $commandKinds = @{
        'set-dword' = [PSCustomObject]@{Kind='DWord';Relative=$false;Absent=$false}
        'set-tac9dwordsafe' = [PSCustomObject]@{Kind='DWord';Relative=$false;Absent=$false}
        'regadddword' = [PSCustomObject]@{Kind='DWord';Relative=$false;Absent=$false}
        'set-stringvalue' = [PSCustomObject]@{Kind='String';Relative=$false;Absent=$false}
        'set-tac9stringsafe' = [PSCustomObject]@{Kind='String';Relative=$false;Absent=$false}
        'regaddstring' = [PSCustomObject]@{Kind='String';Relative=$false;Absent=$false}
        'set-dwordforloadedusers' = [PSCustomObject]@{Kind='DWord';Relative=$true;Absent=$false}
        'remove-regvaluesoft' = [PSCustomObject]@{Kind='';Relative=$false;Absent=$true}
    }

    $known = @{}
    foreach ($existing in @($ProbeList | ForEach-Object { $_ })) {
        if ([string]$existing.Type -notin @('Registry','RegistryAbsent')) { continue }
        $known[('{0}|{1}|{2}' -f [int]$existing.Card,([string]$existing.Path).ToLowerInvariant(),([string]$existing.ValueName).ToLowerInvariant())] = $true
    }

    $sequence = 0
    foreach ($item in $itemSource) {
        $cardOrder = [int]$item.Order
        if ((Get-TaC9LiveActionCardOrders) -contains $cardOrder) { continue }
        $scriptPath = Join-Path $ScriptsDir ([string]$item.Script)
        if (-not (Test-Path -LiteralPath $scriptPath -PathType Leaf)) { continue }

        try {
            $tokens = $null
            $parseErrors = $null
            $ast = [System.Management.Automation.Language.Parser]::ParseFile($scriptPath,[ref]$tokens,[ref]$parseErrors)
            if (@($parseErrors).Count -gt 0) { continue }
            $commands = @($ast.FindAll({param($node) $node -is [System.Management.Automation.Language.CommandAst]},$true))
            foreach ($command in $commands) {
                $commandName = [string]$command.GetCommandName()
                if ([string]::IsNullOrWhiteSpace($commandName)) { continue }
                $keyName = $commandName.ToLowerInvariant()
                if (-not $commandKinds.ContainsKey($keyName)) { continue }
                if ($command.CommandElements.Count -lt 4) { continue }

                $pathLiteral = Get-TaC9LiveAstLiteral $command.CommandElements[1]
                $nameLiteral = Get-TaC9LiveAstLiteral $command.CommandElements[2]
                $valueLiteral = if ($commandKinds[$keyName].Absent) { [PSCustomObject]@{Success=$true;Value=$null} } else { Get-TaC9LiveAstLiteral $command.CommandElements[3] }
                if (-not $pathLiteral.Success -or -not $nameLiteral.Success -or -not $valueLiteral.Success) { continue }

                $path = [string]$pathLiteral.Value
                if ($commandKinds[$keyName].Relative) { $path = 'HKCU:\' + $path.TrimStart('\') }
                $path = ConvertTo-TaC9LiveRegistryPath $path
                $valueName = [string]$nameLiteral.Value
                if ($path -notmatch '^HK(LM|CU):\\' -or [string]::IsNullOrWhiteSpace($valueName)) { continue }

                $dedupeKey = '{0}|{1}|{2}' -f $cardOrder,$path.ToLowerInvariant(),$valueName.ToLowerInvariant()
                if ($known.ContainsKey($dedupeKey)) { continue }
                $known[$dedupeKey] = $true

                $sequence++
                $safeName = ($valueName -replace '[^A-Za-z0-9]+','_').Trim('_').ToUpperInvariant()
                if ([string]::IsNullOrWhiteSpace($safeName)) { $safeName = 'VALUE' }
                $probeId = 'AUTO_{0}_{1}_{2:000}' -f $cardOrder,$safeName,$sequence
                $displayName = (($valueName -creplace '([a-z0-9])([A-Z])','$1 $2') -replace '[_-]+',' ').Trim()
                $note = 'Detected from the exact literal setting in ' + [string]$item.Script
                if ($commandKinds[$keyName].Absent) {
                    $ProbeList.Add((New-TaC9LiveRegistryAbsentProbe $cardOrder $probeId $displayName $path $valueName $note)) | Out-Null
                } else {
                    $ProbeList.Add((New-TaC9LiveRegistryProbe $cardOrder $probeId $displayName $path $valueName $valueLiteral.Value ([string]$commandKinds[$keyName].Kind) $note)) | Out-Null
                }
            }
        } catch {
            Write-TaC9LiveAudit ('Literal probe discovery skipped ' + [string]$item.Script + ': ' + $_.Exception.Message)
        }
    }
}

function Initialize-TaC9LiveManifest {
    if ($null -ne $script:TaC9LiveManifest) { return }

    $p = New-Object System.Collections.Generic.List[object]
    function Add-LiveProbe { param([object]$Probe) if ($null -ne $Probe) { $p.Add($Probe) | Out-Null } }

    # 1 - Gaming Optimizations
    Add-LiveProbe (New-TaC9LiveRegistryProbe 1 'GAMING_CAPTURE' 'Game DVR app capture' 'HKCU:\Software\Microsoft\Windows\CurrentVersion\GameDVR' 'AppCaptureEnabled' 0)
    Add-LiveProbe (New-TaC9LiveRegistryProbe 1 'GAMING_DVR' 'Game DVR recording' 'HKCU:\Software\Microsoft\Windows\CurrentVersion\GameDVR' 'GameDVR_Enabled' 0)
    Add-LiveProbe (New-TaC9LiveRegistryProbe 1 'GAMING_MMCSS' 'MMCSS system responsiveness' 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile' 'SystemResponsiveness' 10)
    Add-LiveProbe (New-TaC9LiveRegistryProbe 1 'GAMING_NET_THROTTLE' 'MMCSS network throttling' 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile' 'NetworkThrottlingIndex' ([uint32]::MaxValue))
    Add-LiveProbe (New-TaC9LiveRegistryProbe 1 'GAMING_MOUSE_SPEED' 'Mouse acceleration' 'HKCU:\Control Panel\Mouse' 'MouseSpeed' '0' 'String')
    Add-LiveProbe (New-TaC9LiveRegistryProbe 1 'GAMING_KEYBOARD_SPEED' 'Keyboard repeat speed' 'HKCU:\Control Panel\Keyboard' 'KeyboardSpeed' '31' 'String')
    Add-LiveProbe (New-TaC9LiveRegistryProbe 1 'GAMING_USB_SUSPEND' 'USB selective suspend service override' 'HKLM:\SYSTEM\CurrentControlSet\Services\USB' 'DisableSelectiveSuspend' 1)
    Add-LiveProbe (New-TaC9LiveRegistryProbe 1 'GAMING_RESTART_APPS' 'Restart Manager auto-restart apps' 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\RestartManager' 'AutoRestartApps' 0)
    Add-LiveProbe (New-TaC9LiveRegistryProbe 1 'GAMING_HIBERNATION' 'Hibernation' 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Power' 'HibernateEnabled' 0)
    Add-LiveProbe (New-TaC9LivePowerSettingProbe 1 'GAMING_STANDBY_AC' 'AC sleep timeout' 'SUB_SLEEP' 'STANDBYIDLE' 0 $null)
    Add-LiveProbe (New-TaC9LivePowerSettingProbe 1 'GAMING_HIBERNATE_AC' 'AC hibernate timeout' 'SUB_SLEEP' 'HIBERNATEIDLE' 0 $null)

    # 2 - Telemetry
    $telemetryRegistryTargets = @(
        @('HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Device Metadata','PreventDeviceMetadataFromNetwork',1),
        @('HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\DataCollection','AllowTelemetry',0),
        @('HKCU:\SOFTWARE\Microsoft\InputPersonalization','RestrictImplicitInkCollection',1),
        @('HKCU:\SOFTWARE\Microsoft\InputPersonalization','RestrictImplicitTextCollection',1),
        @('HKCU:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Sensor\Permissions\{BFA794E4-F964-4FDB-90F6-51056BFE4B44}','SensorPermissionState',0),
        @('HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Sensor\Overrides\{BFA794E4-F964-4FDB-90F6-51056BFE4B44}','SensorPermissionState',0),
        @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection','AllowTelemetry',0),
        @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection','DoNotShowFeedbackNotifications',1),
        @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection','AllowCommercialDataPipeline',0),
        @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection','AllowDeviceNameInTelemetry',0),
        @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection','LimitEnhancedDiagnosticDataWindowsAnalytics',0),
        @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection','MicrosoftEdgeDataOptIn',0),
        @('HKCU:\SOFTWARE\Microsoft\Siuf\Rules','NumberOfSIUFInPeriod',0),
        @('HKCU:\SOFTWARE\Microsoft\Siuf\Rules','PeriodInNanoSeconds',0),
        @('HKCU:\Software\Microsoft\Windows\CurrentVersion\AdvertisingInfo','Enabled',0),
        @('HKCU:\Software\Microsoft\Windows\CurrentVersion\Privacy','TailoredExperiencesWithDiagnosticDataEnabled',0),
        @('HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager','SubscribedContent-338388Enabled',0),
        @('HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager','SubscribedContent-338389Enabled',0),
        @('HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager','SubscribedContent-338391Enabled',0),
        @('HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager','SubscribedContent-338393Enabled',0),
        @('HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager','SubscribedContent-353694Enabled',0),
        @('HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager','SubscribedContent-353696Enabled',0),
        @('HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager','SystemPaneSuggestionsEnabled',0)
    )
    $telemetryIndex = 0
    foreach ($target in $telemetryRegistryTargets) {
        $telemetryIndex++
        Add-LiveProbe (New-TaC9LiveRegistryProbe 2 ('TELEMETRY_REG_{0:00}' -f $telemetryIndex) ([string]$target[1]) ([string]$target[0]) ([string]$target[1]) $target[2])
    }
    Add-LiveProbe (New-TaC9LiveServiceProbe 2 'TELEMETRY_DIAGTRACK' 'Connected User Experiences service' 'DiagTrack' 'Disabled' 'Stopped')
    Add-LiveProbe (New-TaC9LiveServiceProbe 2 'TELEMETRY_WAP' 'WAP push service compatibility mode' 'dmwappushservice' 'Manual' 'Any')
    Add-LiveProbe (New-TaC9LiveServiceProbe 2 'TELEMETRY_DIAGNOSTIC_HUB' 'Diagnostic Hub compatibility mode' 'diagnosticshub.standardcollector.service' 'Manual' 'Any')
    Add-LiveProbe (New-TaC9LiveSpecialProbe 2 'TELEMETRY_TASKS' 'Telemetry scheduled tasks' 'TelemetryTasks' 'Disabled (StartupAppTask remains enabled)' $true $true)

    # 3 - Defender scheduled scan behavior
    Add-LiveProbe (New-TaC9LiveMpProbe 3 'DEFENDER_CPU' 'Scheduled scan CPU limit' 'ScanAvgCPULoadFactor' 10)
    Add-LiveProbe (New-TaC9LiveMpProbe 3 'DEFENDER_IDLE' 'Scheduled scans idle-only' 'ScanOnlyIfIdleEnabled' $true)
    Add-LiveProbe (New-TaC9LiveMpProbe 3 'DEFENDER_QUICK_CATCHUP' 'Missed quick-scan catch-up' 'DisableCatchupQuickScan' $true)
    Add-LiveProbe (New-TaC9LiveMpProbe 3 'DEFENDER_FULL_CATCHUP' 'Missed full-scan catch-up' 'DisableCatchupFullScan' $true)

    # 4 - Latency / FSO / MPO / BCD
    Add-LiveProbe (New-TaC9LiveRegistryProbe 4 'LATENCY_PRIORITY' 'Foreground scheduler priority' 'HKLM:\SYSTEM\CurrentControlSet\Control\PriorityControl' 'Win32PrioritySeparation' (Get-TaC9PersonalWin32PriorityTarget) 'DWord' 'Uses the most recently selected TaC9 gaming-only (42) or gaming/streaming (38) profile.')
    Add-LiveProbe (New-TaC9LiveRegistryProbe 4 'LATENCY_MPO' 'Multiplane overlay path' 'HKLM:\SOFTWARE\Microsoft\Windows\Dwm' 'OverlayTestMode' 5)
    Add-LiveProbe (New-TaC9LiveRegistryProbe 4 'LATENCY_FSO_POLICY' 'Device-wide gaming fullscreen experience' 'HKLM:\SOFTWARE\Policies\Microsoft\Games' 'DisableGamingFullScreenExperience' 1 'DWord' 'Microsoft Games policy exposed by supported Windows builds; 1 disables the gaming fullscreen experience device-wide.')
    Add-LiveProbe (New-TaC9LiveRegistryProbe 4 'LATENCY_FSO_MODE' 'Fullscreen optimization behavior' 'HKCU:\System\GameConfigStore' 'GameDVR_FSEBehaviorMode' 2)
    Add-LiveProbe (New-TaC9LiveRegistryProbe 4 'LATENCY_FSO_BEHAVIOR' 'Fullscreen optimization compatibility behavior' 'HKCU:\System\GameConfigStore' 'GameDVR_FSEBehavior' 2)
    Add-LiveProbe (New-TaC9LiveRegistryProbe 4 'LATENCY_FSO_HONOR' 'Honor user fullscreen optimization override' 'HKCU:\System\GameConfigStore' 'GameDVR_HonorUserFSEBehaviorMode' 1)
    Add-LiveProbe (New-TaC9LiveRegistryProbe 4 'LATENCY_FSO_DXGI_HONOR' 'Honor DXGI fullscreen compatibility' 'HKCU:\System\GameConfigStore' 'GameDVR_DXGIHonorFSEWindowsCompatible' 1)
    Add-LiveProbe (New-TaC9LiveRegistryProbe 4 'LATENCY_FSO_EFSE' 'Enhanced fullscreen optimization feature flags' 'HKCU:\System\GameConfigStore' 'GameDVR_EFSEFeatureFlags' 0)
    Add-LiveProbe (New-TaC9LiveRegistryProbe 4 'LATENCY_TDR' 'GPU timeout delay' 'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers' 'TdrDelay' 10)
    Add-LiveProbe (New-TaC9LiveBcdProbe 4 'LATENCY_BCD_CLOCK' 'BCD useplatformclock' 'useplatformclock' 'ABSENT')
    Add-LiveProbe (New-TaC9LiveBcdProbe 4 'LATENCY_BCD_TICK' 'BCD useplatformtick' 'useplatformtick' 'ABSENT')
    Add-LiveProbe (New-TaC9LiveBcdProbe 4 'LATENCY_BCD_DYNAMIC' 'BCD dynamic tick' 'disabledynamictick' 'ABSENT' 'Windows default; TaC9 does not force dynamic tick on or off.')

    # 7 - Power plan
    Add-LiveProbe (New-TaC9LiveSpecialProbe 7 'POWER_ACTIVE' 'Active power plan' 'ActivePowerPlan' 'ff7a1d3e-da0a-4d65-8c24-e3cd43a9ab68' $true $false 'TaC-_-9 Power Plan V2')
    Add-LiveProbe (New-TaC9LiveSpecialProbe 38 'POWER_ORIGINAL_ACTIVE' 'Active power plan' 'ActivePowerPlan' '4c3cb9dc-17c2-4504-b684-96782ee696a7' $false $false 'TaC-_-9 Power Plan (Original)')
    Add-LiveProbe (New-TaC9LivePowerSettingProbe 7 'POWER_CPU_MIN' 'Processor minimum state' 'SUB_PROCESSOR' 'PROCTHROTTLEMIN' 5 5)
    Add-LiveProbe (New-TaC9LivePowerSettingProbe 7 'POWER_CPU_MAX' 'Processor maximum state' 'SUB_PROCESSOR' 'PROCTHROTTLEMAX' 100 100)
    Add-LiveProbe (New-TaC9LivePowerSettingProbe 7 'POWER_IDLE_PROMOTE' 'Processor idle promote threshold (plugged in)' 'SUB_PROCESSOR' 'IDLEPROMOTE' 60 $null)
    Add-LiveProbe (New-TaC9LivePowerSettingProbe 7 'POWER_IDLE_DEMOTE' 'Processor idle demote threshold (plugged in)' 'SUB_PROCESSOR' 'IDLEDEMOTE' 40 $null)

    # 8 - Graphics
    Add-LiveProbe (New-TaC9LiveRegistryProbe 8 'GRAPHICS_HAGS' 'Hardware-accelerated GPU scheduling' 'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers' 'HwSchMode' 2)
    Add-LiveProbe (New-TaC9LiveRegistryProbe 8 'GRAPHICS_IOMMU_MAP' 'GPU IOMMU contiguous mapping' 'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers' 'DpiMapIommuContiguous' 1)
    Add-LiveProbe (New-TaC9LiveRegistryProbe 8 'GRAPHICS_TDR' 'GPU TDR delay' 'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers' 'TdrDelay' 10)
    Add-LiveProbe (New-TaC9LiveRegistryProbe 8 'GRAPHICS_TDR_DDI' 'GPU TDR DDI delay' 'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers' 'TdrDdiDelay' 20)
    Add-LiveProbe (New-TaC9LiveRegistryProbe 8 'GRAPHICS_GAME_MODE' 'Windows Game Mode' 'HKCU:\Software\Microsoft\GameBar' 'AutoGameModeEnabled' 1)
    Add-LiveProbe (New-TaC9LiveRegistryProbe 8 'GRAPHICS_GAME_MODE_ALLOWED' 'Automatic Game Mode allowed' 'HKCU:\Software\Microsoft\GameBar' 'AllowAutoGameMode' 1)

    # 9 - Input / USB
    Add-LiveProbe (New-TaC9LiveRegistryProbe 9 'INPUT_MOUSE_SPEED' 'Mouse acceleration speed' 'HKCU:\Control Panel\Mouse' 'MouseSpeed' '0' 'String')
    Add-LiveProbe (New-TaC9LiveRegistryProbe 9 'INPUT_MOUSE_T1' 'Mouse acceleration threshold 1' 'HKCU:\Control Panel\Mouse' 'MouseThreshold1' '0' 'String')
    Add-LiveProbe (New-TaC9LiveRegistryProbe 9 'INPUT_MOUSE_T2' 'Mouse acceleration threshold 2' 'HKCU:\Control Panel\Mouse' 'MouseThreshold2' '0' 'String')
    Add-LiveProbe (New-TaC9LiveRegistryProbe 9 'INPUT_KEY_SPEED' 'Keyboard repeat speed' 'HKCU:\Control Panel\Keyboard' 'KeyboardSpeed' '31' 'String')
    Add-LiveProbe (New-TaC9LiveRegistryProbe 9 'INPUT_KEY_DELAY' 'Keyboard repeat delay' 'HKCU:\Control Panel\Keyboard' 'KeyboardDelay' '0' 'String')
    Add-LiveProbe (New-TaC9LiveRegistryProbe 9 'INPUT_HID_SUSPEND' 'HID USB selective suspend' 'HKLM:\SYSTEM\CurrentControlSet\Services\HidUsb\Parameters' 'SelectiveSuspendEnabled' 0)
    Add-LiveProbe (New-TaC9LiveSpecialProbe 9 'INPUT_DEVICE_POWER' 'Present USB/HID device power flags' 'InputDevicePower' 'SelectiveSuspend=0 / EnhancedPowerManagement=0' $true $true)
    Add-LiveProbe (New-TaC9LivePowerSettingProbe 9 'INPUT_USB_POWER_PLAN' 'Active-plan USB selective suspend' '2a737441-1930-4402-8d77-b2bebba308a3' '48e6b7a6-50f5-4782-a5d4-53bb8f07e226' 0 $null)

    # 10 - Storage
    Add-LiveProbe (New-TaC9LiveSpecialProbe 10 'STORAGE_TRIM' 'SSD/NVMe TRIM' 'Trim' 'Enabled' $false $true)
    Add-LiveProbe (New-TaC9LiveSpecialProbe 10 'STORAGE_LAST_ACCESS' 'NTFS last-access updates' 'LastAccess' 'Disabled' $false $true)
    Add-LiveProbe (New-TaC9LiveRegistryProbe 10 'STORAGE_LONG_PATHS' 'Long Win32 paths' 'HKLM:\SYSTEM\CurrentControlSet\Control\FileSystem' 'LongPathsEnabled' 1)
    Add-LiveProbe (New-TaC9LiveRegistryProbe 10 'STORAGE_PREFETCH' 'Application prefetch' 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Memory Management\PrefetchParameters' 'EnablePrefetcher' 3)

    # 12 - Background noise
    Add-LiveProbe (New-TaC9LiveRegistryProbe 12 'VISUAL_SUGGESTIONS' 'Windows suggestions' 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager' 'SystemPaneSuggestionsEnabled' 0)
    Add-LiveProbe (New-TaC9LiveRegistryProbe 12 'VISUAL_SYNC_PROVIDER' 'Explorer sync-provider suggestions' 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' 'ShowSyncProviderNotifications' 0)
    Add-LiveProbe (New-TaC9LiveRegistryProbe 12 'VISUAL_NEWS' 'News and interests' 'HKLM:\SOFTWARE\Policies\Microsoft\Dsh' 'AllowNewsAndInterests' 0)
    Add-LiveProbe (New-TaC9LiveRegistryProbe 12 'VISUAL_CONTENT_338388' 'Suggested app content' 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager' 'SubscribedContent-338388Enabled' 0)

    # 13 - Custom visual effects
    Add-LiveProbe (New-TaC9LiveRegistryProbe 13 'FX_PROFILE' 'Performance Options profile' 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\VisualEffects' 'VisualFXSetting' 3)
    Add-LiveProbe (New-TaC9LiveRegistryProbe 13 'FX_DRAG_WINDOWS' 'Show window contents while dragging' 'HKCU:\Control Panel\Desktop' 'DragFullWindows' '0' 'String')
    Add-LiveProbe (New-TaC9LiveRegistryProbe 13 'FX_FONT_SMOOTH' 'Smooth screen-font edges' 'HKCU:\Control Panel\Desktop' 'FontSmoothing' '2' 'String')
    Add-LiveProbe (New-TaC9LiveRegistryProbe 13 'FX_ANIMATION' 'Window animation' 'HKCU:\Control Panel\Desktop\WindowMetrics' 'MinAnimate' '0' 'String')
    Add-LiveProbe (New-TaC9LiveRegistryProbe 13 'FX_TASKBAR' 'Taskbar animations' 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' 'TaskbarAnimations' 0)
    Add-LiveProbe (New-TaC9LiveRegistryProbe 13 'FX_CURSOR_SHADOW' 'Mouse pointer shadow' 'HKCU:\Control Panel\Cursors' 'CursorShadow' 1)
    $visualEffectsBase = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\VisualEffects'
    foreach ($effect in @('AnimateMinMax','ComboBoxAnimation','ControlAnimations','CursorShadow','DragFullWindows','DropShadow','DWMAeroPeekEnabled','DWMEnabled','DWMSaveThumbnailEnabled','FontSmoothing','ListBoxSmoothScrolling','ListviewAlphaSelect','ListviewShadow','MenuAnimation','SelectionFade','TaskbarAnimations','Themes','ThumbnailsOrIcon','TooltipAnimation')) {
        Add-LiveProbe (New-TaC9LiveRegistryProbe 13 ('FX_DEFAULT_' + $effect.ToUpperInvariant()) ($effect + ' custom-state marker') (Join-Path $visualEffectsBase $effect) 'DefaultApplied' 0)
    }

    # 14 - Soft notifications
    Add-LiveProbe (New-TaC9LiveRegistryProbe 14 'NOTIFY_TOAST' 'Toast notifications' 'HKCU:\Software\Microsoft\Windows\CurrentVersion\PushNotifications' 'ToastEnabled' 0)
    Add-LiveProbe (New-TaC9LiveRegistryProbe 14 'NOTIFY_GLOBAL' 'Global notification setting' 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Notifications\Settings' 'NOC_GLOBAL_SETTING_TOASTS_ENABLED' 0)
    Add-LiveProbe (New-TaC9LiveRegistryProbe 14 'NOTIFY_SOUND' 'Notification sounds' 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Notifications\Settings' 'NOC_GLOBAL_SETTING_SOUND_ENABLED' 0)
    foreach ($entry in @(
        @('HKCU:\Software\Microsoft\Windows\CurrentVersion\Notifications\Settings','NOC_GLOBAL_SETTING_BADGE_ENABLED'),
        @('HKCU:\Software\Microsoft\Windows\CurrentVersion\Notifications\Settings','NOC_GLOBAL_SETTING_ALLOW_CRITICAL_TOASTS_ABOVE_LOCK'),
        @('HKCU:\Software\Microsoft\Windows\CurrentVersion\Notifications\Settings','NOC_GLOBAL_SETTING_ALLOW_TOASTS_ABOVE_LOCK'),
        @('HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced','ShowSyncProviderNotifications'),
        @('HKCU:\Software\Microsoft\Windows\CurrentVersion\UserProfileEngagement','ScoobeSystemSettingEnabled')
    )) {
        Add-LiveProbe (New-TaC9LiveRegistryProbe 14 ('NOTIFY_' + ([string]$entry[1]).ToUpperInvariant()) ([string]$entry[1]) ([string]$entry[0]) ([string]$entry[1]) 0)
    }
    foreach ($valueName in @('SubscribedContent-338389Enabled','SubscribedContent-338393Enabled','SubscribedContent-353694Enabled','SubscribedContent-353696Enabled','SubscribedContent-310093Enabled','SubscribedContent-338387Enabled','SubscribedContent-338388Enabled','SystemPaneSuggestionsEnabled','SoftLandingEnabled','RotatingLockScreenOverlayEnabled')) {
        Add-LiveProbe (New-TaC9LiveRegistryProbe 14 ('NOTIFY_CDM_' + $valueName.ToUpperInvariant()) $valueName 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager' $valueName 0)
    }
    foreach ($policyPath in @('HKCU:\Software\Policies\Microsoft\Windows\CurrentVersion\PushNotifications','HKLM:\Software\Policies\Microsoft\Windows\CurrentVersion\PushNotifications','HKCU:\Software\Policies\Microsoft\Windows\Explorer','HKLM:\Software\Policies\Microsoft\Windows\Explorer')) {
        foreach ($valueName in @('NoToastApplicationNotification','DisableNotificationCenter')) {
            $policyId = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($policyPath + '|' + $valueName)).Replace('=','').Replace('/','_').Replace('+','-')
            Add-LiveProbe (New-TaC9LiveRegistryAbsentProbe 14 ('NOTIFY_POLICY_' + $policyId) ('Policy lock absent: ' + $valueName) $policyPath $valueName)
        }
    }
    Add-LiveProbe (New-TaC9LiveSpecialProbe 14 'NOTIFY_SENDERS' 'Per-app notification sender settings' 'NotificationSenders' 'Enabled=0 / ShowInActionCenter=0 / AllowNotificationSound=0' $false $false 'Dynamic sender keys are managed by the full card.')
    Add-LiveProbe (New-TaC9LiveSpecialProbe 14 'NOTIFY_USER_SERVICES' 'Per-user push notification services' 'WpnUserServices' 'Manual / Stopped' $false $false 'Dynamic per-user services are managed by the full card.')
    Add-LiveProbe (New-TaC9LiveServiceProbe 14 'NOTIFY_SERVICE' 'Push-notification service compatibility' 'WpnService' 'Auto' 'Any')

    # 15 - Resume / cross-device
    $resumePath = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\CrossDeviceResume\Configuration'
    Add-LiveProbe (New-TaC9LiveRegistryProbe 15 'RESUME_MAIN' 'Apps Resume' $resumePath 'IsResumeAllowed' 0)
    Add-LiveProbe (New-TaC9LiveRegistryProbe 15 'RESUME_ONEDRIVE' 'OneDrive Resume' $resumePath 'IsOneDriveResumeAllowed' 0)
    Add-LiveProbe (New-TaC9LiveRegistryProbe 15 'RESUME_SPOTIFY' 'Spotify Resume' $resumePath 'IsSpotifyResumeAllowed' 0)
    Add-LiveProbe (New-TaC9LiveRegistryProbe 15 'RESUME_WHATSAPP' 'WhatsApp Resume' $resumePath 'IsWhatsAppResumeAllowed' 0)
    Add-LiveProbe (New-TaC9LiveRegistryProbe 15 'RESUME_CDP' 'Cross-device session authorization' 'HKCU:\Software\Microsoft\Windows\CurrentVersion\CDP' 'CdpSessionUserAuthzPolicy' 0)
    Add-LiveProbe (New-TaC9LiveRegistryAbsentProbe 15 'RESUME_POLICY' 'Managed Resume policy lock' 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\System' 'DisableCrossDeviceResume')
    Add-LiveProbe (New-TaC9LiveRegistryAbsentProbe 15 'RESUME_POLICY_MDM_DEVICE' 'Managed Resume device-policy lock' 'HKLM:\SOFTWARE\Microsoft\PolicyManager\current\device\Connectivity' 'DisableCrossDeviceResume')
    Add-LiveProbe (New-TaC9LiveRegistryAbsentProbe 15 'RESUME_POLICY_MDM_USER' 'Managed Resume user-policy lock' 'HKLM:\SOFTWARE\Microsoft\PolicyManager\current\user\Connectivity' 'DisableCrossDeviceResume')
    Add-LiveProbe (New-TaC9LiveRegistryAbsentProbe 15 'RESUME_POLICY_USER' 'Managed Resume current-user lock' 'HKCU:\Software\Policies\Microsoft\Windows\System' 'DisableCrossDeviceResume')

    # 16 - Xbox Game Bar (Game Mode remains enabled)
    Add-LiveProbe (New-TaC9LiveRegistryProbe 16 'GAMEBAR_CAPTURE' 'Xbox Game Bar capture' 'HKCU:\Software\Microsoft\Windows\CurrentVersion\GameDVR' 'AppCaptureEnabled' 0)
    Add-LiveProbe (New-TaC9LiveRegistryProbe 16 'GAMEBAR_DVR' 'Xbox Game DVR' 'HKCU:\System\GameConfigStore' 'GameDVR_Enabled' 0)
    Add-LiveProbe (New-TaC9LiveRegistryProbe 16 'GAMEBAR_NEXUS' 'Game Bar overlay hot path' 'HKCU:\Software\Microsoft\GameBar' 'UseNexusForGameBarEnabled' 0)
    Add-LiveProbe (New-TaC9LiveRegistryProbe 16 'GAMEBAR_MODE' 'Game Mode kept enabled' 'HKCU:\Software\Microsoft\GameBar' 'AutoGameModeEnabled' 1)
    Add-LiveProbe (New-TaC9LiveSpecialProbe 16 'GAMEBAR_PROTOCOLS' 'Missing Game Bar protocol popup handler' 'GameBarProtocols' 'TaC9 silent handler when Game Bar is absent' $false $false 'The complete handler is managed by the full Xbox Game Bar card.')

    # 22 - Privacy
    Add-LiveProbe (New-TaC9LiveRegistryProbe 22 'PRIVACY_ACTIVITY' 'Activity History feed' 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\System' 'EnableActivityFeed' 0)
    Add-LiveProbe (New-TaC9LiveRegistryProbe 22 'PRIVACY_UPLOAD' 'Activity upload' 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\System' 'UploadUserActivities' 0)
    Add-LiveProbe (New-TaC9LiveRegistryProbe 22 'PRIVACY_CONSUMER' 'Windows consumer suggestions' 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\CloudContent' 'DisableWindowsConsumerFeatures' 1)
    Add-LiveProbe (New-TaC9LiveRegistryProbe 22 'PRIVACY_LOCATION' 'Location consent' 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore\location' 'Value' 'Deny' 'String')
    Add-LiveProbe (New-TaC9LiveServiceProbe 22 'PRIVACY_LOCATION_SVC' 'Geolocation service' 'lfsvc' 'Disabled' 'Stopped')
    Add-LiveProbe (New-TaC9LiveServiceProbe 22 'PRIVACY_DIAGTRACK' 'Connected User Experiences service' 'DiagTrack' 'Disabled' 'Stopped')
    Add-LiveProbe (New-TaC9LiveServiceProbe 22 'PRIVACY_WER' 'Windows Error Reporting service' 'WerSvc' 'Disabled' 'Stopped')
    Add-LiveProbe (New-TaC9LiveServiceProbe 22 'PRIVACY_WERMGR' 'Windows Error Reporting manager service' 'wermgr' 'Disabled' 'Stopped')
    Add-LiveProbe (New-TaC9LiveMpProbe 22 'PRIVACY_DEFENDER_SAMPLES' 'Defender automatic sample submission' 'SubmitSamplesConsent' 2)
    Add-LiveProbe (New-TaC9LiveSpecialProbe 22 'PRIVACY_PS_TELEMETRY' 'PowerShell telemetry opt-out' 'MachineEnvironment' 'POWERSHELL_TELEMETRY_OPTOUT=1' $true $true)

    # 23 - Widgets / Copilot / Windows AI
    Add-LiveProbe (New-TaC9LiveSpecialProbe 23 'AI_PACKAGES' 'Removable Widgets, Copilot, and Windows AI packages' 'AppxAbsent' @('Microsoft.WidgetsPlatformRuntime*','MicrosoftWindows.Client.WebExperience*','*Copilot*','Microsoft.MicrosoftOfficeHub*','Microsoft.Windows.Ai.Copilot.Provider*') $false $false 'Removed packages can only be restored when Windows still has their payload.')
    Add-LiveProbe (New-TaC9LiveSpecialProbe 23 'AI_COREAI_INFO' 'Windows protected CoreAI component' 'AppxInformational' @('MicrosoftWindows.Client.CoreAI*') $false $false 'CoreAI is a protected Windows component on supported builds. It is reported for accuracy but is not counted as a failed optimization.')
    Add-LiveProbe (New-TaC9LiveRegistryTokenProbe 23 'AI_SETTINGS_PAGE' 'Windows AI settings page hidden' 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer' 'SettingsPageVisibility' 'hide:aicomponents' 'Other hidden Settings pages are preserved.')
    Add-LiveProbe (New-TaC9LiveRegistryProbe 23 'AI_NOTEPAD' 'Notepad AI features' 'HKLM:\SOFTWARE\Policies\WindowsNotepad' 'DisableAIFeatures' 1)
    Add-LiveProbe (New-TaC9LiveRegistryProbe 23 'AI_COPILOT_USER' 'Copilot user policy' 'HKCU:\Software\Policies\Microsoft\Windows\WindowsCopilot' 'TurnOffWindowsCopilot' 1)
    Add-LiveProbe (New-TaC9LiveServiceProbe 23 'AI_FABRIC' 'Windows AI Fabric service' 'WSAIFabricSvc' 'Disabled' 'Stopped')
    Add-LiveProbe (New-TaC9LiveSpecialProbe 23 'AI_RECALL' 'Recall optional feature' 'OptionalFeature' 'Recall=Disabled' $true $true)

    # 24 - Edge policies
    $edgePath = 'HKLM:\SOFTWARE\Policies\Microsoft\Edge'
    foreach ($edgeName in @('PersonalizationReportingEnabled','ShowRecommendationsEnabled','AlternateErrorPagesEnabled','EdgeCollectionsEnabled','EdgeShoppingAssistantEnabled','MicrosoftEdgeInsiderPromotionEnabled','EdgeAssetDeliveryServiceEnabled','WalletDonationEnabled','DefaultBrowserSettingsCampaignEnabled')) {
        Add-LiveProbe (New-TaC9LiveRegistryProbe 24 ('EDGE_' + $edgeName.ToUpperInvariant()) ('Edge: ' + ($edgeName -replace 'Enabled$','')) $edgePath $edgeName 0)
    }

    # 25 - File Explorer
    Add-LiveProbe (New-TaC9LiveRegistryProbe 25 'EXPLORER_FOLDER_TYPE' 'Automatic folder type discovery' 'HKCU:\Software\Classes\Local Settings\Software\Microsoft\Windows\Shell\Bags\AllFolders\Shell' 'FolderType' 'NotSpecified' 'String')
    Add-LiveProbe (New-TaC9LiveRegistryProbe 25 'EXPLORER_HOME_PIN' 'File Explorer Home/Gallery namespace pin' 'HKCU:\Software\Classes\CLSID\{f874310e-b6b7-47dc-bc84-b9e6b38f5903}' 'System.IsPinnedToNameSpaceTree' 0)
    Add-LiveProbe (New-TaC9LiveRegistryProbe 25 'EXPLORER_LAUNCH' 'File Explorer start page' 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' 'LaunchTo' 1)

    # 26 / 27 - IPv6 policy choices
    Add-LiveProbe (New-TaC9LiveRegistryProbe 26 'IPV4_PREFERRED' 'IPv4 preferred over IPv6' 'HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip6\Parameters' 'DisabledComponents' 32)
    Add-LiveProbe (New-TaC9LiveSpecialProbe 26 'TEREDO_DISABLED' 'Teredo tunneling' 'Teredo' 'Disabled' $false $true)
    Add-LiveProbe (New-TaC9LiveRegistryProbe 27 'IPV6_DISABLED_POLICY' 'IPv6 disabled-components policy' 'HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip6\Parameters' 'DisabledComponents' 255)
    Add-LiveProbe (New-TaC9LiveSpecialProbe 27 'IPV6_BINDINGS' 'IPv6 adapter bindings' 'IPv6Bindings' 'All disabled' $true $true)

    # 28 - Hibernation / Storage Sense / WPBT. Store background access is
    # intentionally preserved for downloads, licensing, and account flows.
    Add-LiveProbe (New-TaC9LiveRegistryProbe 28 'SYSTEM_HIBERNATE' 'Hibernation' 'HKLM:\System\CurrentControlSet\Control\Session Manager\Power' 'HibernateEnabled' 0)
    Add-LiveProbe (New-TaC9LiveRegistryProbe 28 'SYSTEM_HIBERNATE_MENU' 'Hibernate menu option' 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\FlyoutMenuSettings' 'ShowHibernateOption' 0)
    Add-LiveProbe (New-TaC9LiveRegistryProbe 28 'SYSTEM_STORAGE_SENSE' 'Storage Sense automatic cleanup' 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\StorageSense\Parameters\StoragePolicy' '01' 0)
    Add-LiveProbe (New-TaC9LiveRegistryProbe 28 'SYSTEM_WPBT' 'WPBT vendor app execution' 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager' 'DisableWpbtExecution' 1)

    # 29 / 30 - Hard notification center and RDP warning choice
    Add-LiveProbe (New-TaC9LiveRegistryProbe 29 'NOTIFICATION_CENTER' 'Notification Center' 'HKCU:\Software\Policies\Microsoft\Windows\Explorer' 'DisableNotificationCenter' 1)
    Add-LiveProbe (New-TaC9LiveRegistryProbe 29 'NOTIFICATION_CENTER_TOAST' 'Toast notifications' 'HKCU:\Software\Microsoft\Windows\CurrentVersion\PushNotifications' 'ToastEnabled' 0)
    Add-LiveProbe (New-TaC9LiveRegistryProbe 30 'RDP_UNSIGNED_WARNING' 'Unsigned RDP file warning' 'HKLM:\SOFTWARE\Policies\Microsoft\Windows NT\Terminal Services\Client' 'RedirectionWarningDialogVersion' 1)

    Add-TaC9DiscoveredLiteralRegistryProbes -ProbeList $p
    $script:TaC9LiveManifest = @($p | ForEach-Object { $_ })
}

function Get-TaC9LiveActionCardOrders {
    return @(5,6,17,18,19,31,32,33,34,35,36,37)
}

function Get-TaC9LivePersistentCardOrders {
    return @(1,2,3,4,7,8,9,10,12,13,14,15,16,22,23,24,25,26,27,28,29,30)
}

function Get-TaC9LiveCardDefinition {
    param([int]$CardOrder)

    $itemSources = New-Object System.Collections.Generic.List[object]
    foreach ($scope in @('Script','Global',1,2,3)) {
        try {
            $value = Get-Variable -Name Items -Scope $scope -ValueOnly -ErrorAction Stop
            foreach ($item in @($value)) {
                if ($null -ne $item) { $itemSources.Add($item) | Out-Null }
            }
        } catch {}
    }
    $liveItem = @($itemSources | Where-Object { [int]$_.Order -eq $CardOrder } | Select-Object -First 1)
    if ($liveItem.Count -gt 0) { return $liveItem[0] }

    # PS2EXE can isolate event-handler scope from the main item list. Keep a small,
    # self-contained catalog so the overview and whole-card controls never go blank.
    $catalog = @{
        1  = @('Gaming Optimizations','01_Gaming_Optimizations.ps1')
        2  = @('Disable Telemetry','02_Disable_Telemetry.ps1')
        3  = @('Defender Safe Scan CPU / Idle Only','03_Defender_Scan_CPU.ps1')
        4  = @('Disable FSO + Latency Registry Edits','04_Latency_FSO_MPO_BCD.ps1')
        7  = @('TaC-_-9 Power Plan V2','07_Power_Plan_CPU_Responsiveness.ps1')
        38 = @('TaC-_-9 Power Plan (Original)','38_Power_Plan_Original.ps1')
        8  = @('Graphics / GPU Scheduling','08_Graphics_GPU_Scheduling.ps1')
        9  = @('Input / USB / Controller Latency','09_Input_USB_Controller_Latency.ps1')
        10 = @('Storage / NVMe Game Loads','10_Storage_NVMe_Game_Loads.ps1')
        12 = @('Background Noise Reduction','12_Visual_Background_Noise_Reduction.ps1')
        13 = @('Custom Performance Visual Effects','13_Adjust_For_Best_Performance.ps1')
        14 = @('Disable Notifications','14_Disable_Notifications.ps1')
        15 = @('Disable Resume','15_Disable_Resume.ps1')
        16 = @('Disable Xbox Game Bar','16_Disable_Xbox_Game_Bar.ps1')
        22 = @('Privacy: Activity / Location / Consumer Features','22_Privacy_Activity_Location_ConsumerFeatures.ps1')
        23 = @('Remove Widgets / Copilot / Windows AI','23_Widgets_Copilot_Windows_AI_Remove.ps1')
        24 = @('Microsoft Edge Debloat','24_Microsoft_Edge_Debloat.ps1')
        25 = @('Explorer Auto Discovery / Home / Gallery Cleanup','25_File_Explorer_Performance_Layout.ps1')
        26 = @('Prefer IPv4 + Disable Teredo','26_Network_IPv4_Preferred_Teredo_Disable.ps1')
        27 = @('FULL Disable IPv6 - Caution','27_Network_FULL_Disable_IPv6_CAUTION.ps1')
        28 = @('Hibernation / Storage Sense / WPBT','28_System_Background_Apps_Hibernation_Storage_WPBT.ps1')
        29 = @('Hard Disable Notification Center','29_Hard_Notification_Center_Disable.ps1')
        30 = @('Disable RDP Unsigned File Warnings','30_RDP_Unsigned_File_Warnings_Disable_CAUTION.ps1')
    }
    if (-not $catalog.ContainsKey($CardOrder)) { return $null }
    return [PSCustomObject]@{
        Order = $CardOrder
        Name = [string]$catalog[$CardOrder][0]
        Script = [string]$catalog[$CardOrder][1]
        Category = 'Live Windows Settings'
        Desc = 'Fallback live-settings card definition.'
    }
}

function Get-TaC9TelemetryTaskPaths {
    return @(
        '\Microsoft\Windows\Customer Experience Improvement Program\Consolidator',
        '\Microsoft\Windows\Customer Experience Improvement Program\BthSQM',
        '\Microsoft\Windows\Customer Experience Improvement Program\KernelCeipTask',
        '\Microsoft\Windows\Customer Experience Improvement Program\UsbCeip',
        '\Microsoft\Windows\Customer Experience Improvement Program\Uploader',
        '\Microsoft\Windows\Application Experience\Microsoft Compatibility Appraiser',
        '\Microsoft\Windows\Application Experience\ProgramDataUpdater',
        '\Microsoft\Windows\DiskDiagnostic\Microsoft-Windows-DiskDiagnosticDataCollector',
        '\Microsoft\Windows\DiskDiagnostic\Microsoft-Windows-DiskDiagnosticResolver',
        '\Microsoft\Windows\Power Efficiency Diagnostics\AnalyzeSystem',
        '\Microsoft\Windows\Shell\FamilySafetyMonitor',
        '\Microsoft\Windows\Shell\FamilySafetyRefresh',
        '\Microsoft\Windows\Shell\FamilySafetyUpload',
        '\Microsoft\Windows\Autochk\Proxy',
        '\Microsoft\Windows\Maintenance\WinSAT',
        '\Microsoft\Windows\Application Experience\AitAgent',
        '\Microsoft\Windows\Windows Error Reporting\QueueReporting',
        '\Microsoft\Windows\DiskFootprint\Diagnostics',
        '\Microsoft\Windows\PI\Sqm-Tasks',
        '\Microsoft\Windows\NetTrace\GatherNetworkInfo',
        '\Microsoft\Office\OfficeTelemetryAgentFallBack2016',
        '\Microsoft\Office\OfficeTelemetryAgentLogOn2016',
        '\Microsoft\Office\OfficeTelemetryAgentLogOn',
        '\Microsoft\Office\OfficeTelemetryAgentFallBack',
        '\Microsoft\Office\Office 15 Subscription Heartbeat',
        '\Microsoft\Windows\Device Information\Device'
    )
}

function Get-TaC9TelemetryTaskStates {
    $targets = @(Get-TaC9TelemetryTaskPaths)
    $taskMap = @{}
    try {
        foreach ($task in @(Get-ScheduledTask -ErrorAction SilentlyContinue)) {
            $key = (([string]$task.TaskPath) + ([string]$task.TaskName)).ToLowerInvariant()
            if (-not [string]::IsNullOrWhiteSpace($key)) { $taskMap[$key] = $task }
        }
    } catch {}

    foreach ($full in $targets) {
        $key = ([string]$full).ToLowerInvariant()
        if ($taskMap.ContainsKey($key)) {
            $task = $taskMap[$key]
            [PSCustomObject]@{FullPath=$full;Exists=$true;Path=[string]$task.TaskPath;Name=[string]$task.TaskName;State=[string]$task.State}
        } else {
            $slash = $full.LastIndexOf('\')
            [PSCustomObject]@{FullPath=$full;Exists=$false;Path=$full.Substring(0,$slash+1);Name=$full.Substring($slash+1);State='Missing'}
        }
    }
}

function Test-TaC9LiveActionCard {
    param([int]$CardOrder)
    return ((Get-TaC9LiveActionCardOrders) -contains $CardOrder)
}

function Clear-TaC9LiveStateCache {
    $script:TaC9LiveCache = @{}
    $script:TaC9LiveBcdCache = $null
    $script:TaC9LiveBcdCacheAt = [datetime]::MinValue
    $script:TaC9LiveMpCache = $null
    $script:TaC9LiveMpCacheAt = [datetime]::MinValue
    $script:TaC9LiveServiceCache = $null
    $script:TaC9LiveServiceCacheAt = [datetime]::MinValue
    $script:TaC9LivePowerCache = @{}
}

function Get-TaC9LiveRegistryRaw {
    param([string]$Path,[string]$ValueName)
    $exists = $false; $value = $null; $kind = ''
    try {
        if (Test-Path -LiteralPath $Path) {
            $key = Get-Item -LiteralPath $Path -ErrorAction SilentlyContinue
            if ($key -and @($key.GetValueNames()) -contains $ValueName) {
                $exists = $true
                $value = $key.GetValue($ValueName, $null, [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
                try { $kind = $key.GetValueKind($ValueName).ToString() } catch {}
            }
        }
    } catch {}
    return [PSCustomObject]@{Exists=$exists; Value=$value; Kind=$kind}
}

function ConvertTo-TaC9LiveUnsignedDword {
    param([Parameter(Mandatory=$true)][object]$Value)
    if ($Value -is [uint32]) { return [uint64][uint32]$Value }
    if ($Value -is [int32]) {
        $bytes = [BitConverter]::GetBytes([int32]$Value)
        return [uint64][BitConverter]::ToUInt32($bytes,0)
    }
    $number = [decimal]$Value
    if ([decimal]::Truncate($number) -ne $number -or $number -lt [int32]::MinValue -or $number -gt [uint32]::MaxValue) {
        throw "Value is outside the DWORD range: $Value"
    }
    if ($number -lt 0) {
        $bytes = [BitConverter]::GetBytes([int32]$number)
        return [uint64][BitConverter]::ToUInt32($bytes,0)
    }
    return [uint64]$number
}

function Test-TaC9LiveValueEqual {
    param([object]$Actual,[object]$Target,[string]$ValueKind='')
    if ($null -eq $Actual -and $null -eq $Target) { return $true }
    if ($null -eq $Actual -or $null -eq $Target) { return $false }
    if ($ValueKind -ieq 'DWord') {
        try {
            return ((ConvertTo-TaC9LiveUnsignedDword $Actual) -eq (ConvertTo-TaC9LiveUnsignedDword $Target))
        } catch {}
    }
    try {
        if (($Actual -is [byte]) -or ($Actual -is [int16]) -or ($Actual -is [int32]) -or ($Actual -is [int64]) -or ($Actual -is [uint16]) -or ($Actual -is [uint32]) -or ($Actual -is [uint64])) {
            return ([decimal]$Actual -eq [decimal]$Target)
        }
    } catch {}
    return ([string]$Actual -ceq [string]$Target)
}

function ConvertTo-TaC9LiveDisplay {
    param([object]$Value,[bool]$Exists=$true)
    if (-not $Exists) { return 'Not configured' }
    if ($null -eq $Value) { return '(null)' }
    if ($Value -is [array]) { return (($Value | ForEach-Object { [string]$_ }) -join ', ') }
    if ($Value -is [bool]) { if ([bool]$Value) { return 'On' } else { return 'Off' } }
    return [string]$Value
}

function ConvertTo-TaC9LiveRegistryDisplay {
    param([object]$Value,[bool]$Exists,[string]$ValueKind,[string]$ValueName)
    if (-not $Exists) { return 'Not configured' }
    if ($ValueKind -ieq 'DWord') {
        try {
            $bits = ConvertTo-TaC9LiveUnsignedDword $Value
            if ($ValueName -ieq 'NetworkThrottlingIndex' -and $bits -eq [uint32]::MaxValue) {
                return 'Disabled (0xFFFFFFFF)'
            }
            if ($bits -gt [int32]::MaxValue) {
                return ('{0} (0x{1:X8})' -f $bits,[uint32]$bits)
            }
        } catch {}
    }
    return (ConvertTo-TaC9LiveDisplay $Value $Exists)
}

function Get-TaC9LiveBcdMap {
    if ($script:TaC9LiveBcdCache -and (((Get-Date) - $script:TaC9LiveBcdCacheAt).TotalSeconds -lt $script:TaC9LiveCacheSeconds)) { return $script:TaC9LiveBcdCache }
    $map = @{}
    try {
        $text = (& bcdedit.exe /enum '{current}' 2>$null | Out-String)
        foreach ($line in ($text -split '\r?\n')) {
            if ($line -match '^\s*([A-Za-z0-9_]+)\s+(.+?)\s*$') { $map[$Matches[1].ToLowerInvariant()] = $Matches[2].Trim() }
        }
    } catch {}
    $script:TaC9LiveBcdCache = $map
    $script:TaC9LiveBcdCacheAt = Get-Date
    return $map
}

function Get-TaC9LiveMpPreference {
    if ($script:TaC9LiveMpCache -and (((Get-Date) - $script:TaC9LiveMpCacheAt).TotalSeconds -lt $script:TaC9LiveCacheSeconds)) { return $script:TaC9LiveMpCache }
    try { $script:TaC9LiveMpCache = Get-MpPreference -ErrorAction Stop } catch { $script:TaC9LiveMpCache = $null }
    $script:TaC9LiveMpCacheAt = Get-Date
    return $script:TaC9LiveMpCache
}

function Get-TaC9LiveServiceMap {
    if ($script:TaC9LiveServiceCache -and (((Get-Date) - $script:TaC9LiveServiceCacheAt).TotalSeconds -lt $script:TaC9LiveCacheSeconds)) {
        return $script:TaC9LiveServiceCache
    }
    $map = @{}
    try {
        foreach ($service in @(Get-CimInstance Win32_Service -ErrorAction SilentlyContinue)) {
            $name = [string]$service.Name
            if (-not [string]::IsNullOrWhiteSpace($name)) { $map[$name.ToLowerInvariant()] = $service }
        }
    } catch {}
    $script:TaC9LiveServiceCache = $map
    $script:TaC9LiveServiceCacheAt = Get-Date
    return $map
}

function Get-TaC9LiveServiceInventory {
    $map = Get-TaC9LiveServiceMap
    return @($map.Values)
}

function Get-TaC9LiveServiceObject {
    param([string]$ServiceName)
    if ([string]::IsNullOrWhiteSpace($ServiceName)) { return $null }
    $map = Get-TaC9LiveServiceMap
    $key = $ServiceName.ToLowerInvariant()
    if ($map.ContainsKey($key)) { return $map[$key] }
    if ($ServiceName -match '^(.*)_[0-9A-Fa-f]+$') {
        $prefix = $Matches[1].ToLowerInvariant() + '_'
        foreach ($entry in $map.GetEnumerator()) {
            if ([string]$entry.Key -like ($prefix + '*')) { return $entry.Value }
        }
    }
    return $null
}

function Get-TaC9LiveServiceSnapshot {
    param([object]$ServiceItem)
    $wanted = [string]$ServiceItem.Name
    $s = Get-TaC9LiveServiceObject -ServiceName $wanted
    if (-not $s) {
        return [PSCustomObject]@{State='Unavailable'; Current='Not installed'; Target=('Startup=' + [string]$ServiceItem.StartMode + ' / State=' + [string]$ServiceItem.State); Detail='This service is not present on this PC.'; ActualName=''}
    }
    $currentStart = [string]$s.StartMode
    $currentState = [string]$s.State
    $targetStart = [string]$ServiceItem.StartMode
    $targetState = [string]$ServiceItem.State
    $startMatch = ($currentStart -ieq $targetStart) -or (($targetStart -ieq 'Auto') -and ($currentStart -ieq 'Automatic'))
    # Startup type is the persistent setting. Manual/Automatic services can be
    # started by Windows triggers after TaC9 stops them, so their momentary state
    # must not make a correctly configured service look broken after a reboot.
    $stateMatch = [string]::IsNullOrWhiteSpace($targetState) -or ($targetState -ieq 'Any') -or
        ($targetStart -notmatch '^(Disabled)$') -or ($currentState -ieq $targetState)
    $state = if ($startMatch -and $stateMatch) {
        'Applied'
    } elseif ($startMatch -or $stateMatch) {
        'Mixed'
    } else {
        'NotApplied'
    }
    return [PSCustomObject]@{
        State=$state; Current=('Startup=' + $currentStart + ' / State=' + $currentState)
        Target=('Startup=' + $targetStart + ' / State=' + $targetState)
        Detail=('Live service: ' + [string]$s.Name); ActualName=[string]$s.Name
    }
}

function Get-TaC9LivePowerSettingRaw {
    param([string]$SubGroup,[string]$Setting)
    $cacheKey = ([string]$SubGroup + '|' + [string]$Setting).ToLowerInvariant()
    if ($script:TaC9LivePowerCache.ContainsKey($cacheKey)) {
        $cached = $script:TaC9LivePowerCache[$cacheKey]
        if ($cached -and (((Get-Date) - [datetime]$cached.At).TotalSeconds -lt $script:TaC9LiveCacheSeconds)) { return $cached.Value }
    }
    $text = ''
    try { $text = (& powercfg.exe /qh SCHEME_CURRENT $SubGroup $Setting 2>$null | Out-String) } catch {}
    $ac = $null
    $dc = $null
    if ($text -match '(?im)Current AC Power Setting Index:\s*0x([0-9a-f]+)') {
        try { $ac = [Convert]::ToInt64($Matches[1],16) } catch {}
    }
    if ($text -match '(?im)Current DC Power Setting Index:\s*0x([0-9a-f]+)') {
        try { $dc = [Convert]::ToInt64($Matches[1],16) } catch {}
    }
    $result = [PSCustomObject]@{Available=($null -ne $ac -or $null -ne $dc);Ac=$ac;Dc=$dc;Raw=$text.Trim()}
    $script:TaC9LivePowerCache[$cacheKey] = [PSCustomObject]@{At=Get-Date;Value=$result}
    return $result
}

function Get-TaC9LiveProbeSnapshot {
    param([object]$Probe,[switch]$NoCache)
    Initialize-TaC9LiveManifest
    $cacheKey = [string]$Probe.Id
    if (-not $NoCache -and $script:TaC9LiveCache.ContainsKey($cacheKey)) {
        $cached = $script:TaC9LiveCache[$cacheKey]
        if ($cached -and (((Get-Date) - [datetime]$cached.At).TotalSeconds -lt $script:TaC9LiveCacheSeconds)) { return $cached.Value }
    }

    $result = $null
    try {
        switch ([string]$Probe.Type) {
            'Registry' {
                $raw = Get-TaC9LiveRegistryRaw -Path ([string]$Probe.Path) -ValueName ([string]$Probe.ValueName)
                $match = $raw.Exists -and (Test-TaC9LiveValueEqual $raw.Value $Probe.Target ([string]$Probe.ValueKind))
                $currentDisplay = ConvertTo-TaC9LiveRegistryDisplay $raw.Value $raw.Exists ([string]$Probe.ValueKind) ([string]$Probe.ValueName)
                $targetDisplay = ConvertTo-TaC9LiveRegistryDisplay $Probe.Target $true ([string]$Probe.ValueKind) ([string]$Probe.ValueName)
                $result = [PSCustomObject]@{State=if($match){'Applied'}else{'NotApplied'}; Current=$currentDisplay; Target=$targetDisplay; Detail=([string]$Probe.Path + '\' + [string]$Probe.ValueName); Reversible=$true; CanApply=$true}
            }
            'RegistryAbsent' {
                $raw = Get-TaC9LiveRegistryRaw -Path ([string]$Probe.Path) -ValueName ([string]$Probe.ValueName)
                $result = [PSCustomObject]@{State=if(-not $raw.Exists){'Applied'}else{'NotApplied'}; Current=(ConvertTo-TaC9LiveDisplay $raw.Value $raw.Exists); Target='Not configured'; Detail=([string]$Probe.Path + '\' + [string]$Probe.ValueName); Reversible=$true; CanApply=$true}
            }
            'RegistryToken' {
                $raw = Get-TaC9LiveRegistryRaw -Path ([string]$Probe.Path) -ValueName ([string]$Probe.ValueName)
                $tokens = @([string]$raw.Value -split ';' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
                $match = $raw.Exists -and @($tokens | Where-Object { $_ -ieq [string]$Probe.Target }).Count -gt 0
                $result = [PSCustomObject]@{State=if($match){'Applied'}else{'NotApplied'}; Current=(ConvertTo-TaC9LiveDisplay $raw.Value $raw.Exists); Target=('Contains ' + [string]$Probe.Target); Detail=([string]$Probe.Path + '\' + [string]$Probe.ValueName + ' (semicolon-delimited policy list)'); Reversible=$true; CanApply=$true}
            }
            'Service' {
                $fake = [PSCustomObject]@{Name=[string]$Probe.ServiceName; StartMode=[string]$Probe.StartMode; State=[string]$Probe.RunState}
                $svc = Get-TaC9LiveServiceSnapshot -ServiceItem $fake
                $result = [PSCustomObject]@{State=$svc.State; Current=$svc.Current; Target=$svc.Target; Detail=$svc.Detail; Reversible=$true; CanApply=$true}
            }
            'Bcd' {
                $map = Get-TaC9LiveBcdMap
                $key = ([string]$Probe.Element).ToLowerInvariant()
                $exists = $map.ContainsKey($key)
                $actual = if ($exists) { [string]$map[$key] } else { '' }
                $effectiveDefault = ([string]$Probe.Target -eq 'ABSENT' -and $key -eq 'useplatformclock' -and $actual -ieq 'No')
                $match = if ([string]$Probe.Target -eq 'ABSENT') { (-not $exists) -or $effectiveDefault } else { $exists -and ($actual -ieq [string]$Probe.Target) }
                $currentText = if($exists){if($effectiveDefault){$actual + ' (effective default; cleanup available)'}else{$actual}}else{'Not configured'}
                $result = [PSCustomObject]@{State=if($match){'Applied'}else{'NotApplied'}; Current=$currentText; Target=if([string]$Probe.Target -eq 'ABSENT'){'Windows default (not configured)'}else{[string]$Probe.Target}; Detail=('BCD {current} ' + [string]$Probe.Element); Reversible=$true; CanApply=$true}
            }
            'MpPreference' {
                $mp = Get-TaC9LiveMpPreference
                if (-not $mp -or -not ($mp.PSObject.Properties.Name -contains [string]$Probe.Property)) {
                    $result = [PSCustomObject]@{State='Unavailable'; Current='Defender preference unavailable'; Target=(ConvertTo-TaC9LiveDisplay $Probe.Target); Detail='Defender may be removed or unavailable on this Windows build.'; Reversible=$true; CanApply=$false}
                } else {
                    $actual = $mp.([string]$Probe.Property)
                    $match = Test-TaC9LiveValueEqual $actual $Probe.Target
                    $result = [PSCustomObject]@{State=if($match){'Applied'}else{'NotApplied'}; Current=(ConvertTo-TaC9LiveDisplay $actual); Target=(ConvertTo-TaC9LiveDisplay $Probe.Target); Detail=('Microsoft Defender: ' + [string]$Probe.Property); Reversible=$true; CanApply=$true}
                }
            }
            'PowerSetting' {
                $raw = Get-TaC9LivePowerSettingRaw -SubGroup ([string]$Probe.SubGroup) -Setting ([string]$Probe.Setting)
                if (-not $raw.Available) {
                    $result = [PSCustomObject]@{State='Unavailable';Current='Power setting unavailable';Target='';Detail=([string]$Probe.SubGroup + ' / ' + [string]$Probe.Setting);Reversible=$true;CanApply=$false}
                } else {
                    $acRequired = $null -ne $Probe.AcTarget
                    $dcRequired = $null -ne $Probe.DcTarget
                    $acMatch = (-not $acRequired) -or ($null -ne $raw.Ac -and [int64]$raw.Ac -eq [int64]$Probe.AcTarget)
                    $dcMatch = (-not $dcRequired) -or ($null -ne $raw.Dc -and [int64]$raw.Dc -eq [int64]$Probe.DcTarget)
                    $stateValue = if ($acMatch -and $dcMatch) { 'Applied' } elseif ($acMatch -or $dcMatch) { 'Mixed' } else { 'NotApplied' }
                    $targetParts = @()
                    if ($acRequired) { $targetParts += ('AC=' + [int64]$Probe.AcTarget) }
                    if ($dcRequired) { $targetParts += ('DC=' + [int64]$Probe.DcTarget) }
                    $result = [PSCustomObject]@{State=$stateValue;Current=('AC=' + $raw.Ac + ' / DC=' + $raw.Dc);Target=($targetParts -join ' / ');Detail=([string]$Probe.SubGroup + ' / ' + [string]$Probe.Setting);Reversible=$true;CanApply=$true}
                    if ([int]$Probe.Card -eq 7) {
                        $activeText = (& powercfg.exe /getactivescheme 2>$null | Out-String)
                        if ($activeText -notmatch 'ff7a1d3e-da0a-4d65-8c24-e3cd43a9ab68') {
                            $result.CanApply = $false
                            $result.Reversible = $false
                            $result.Detail += '. Apply Power Plan V2 before editing its individual settings.'
                        }
                    }
                }
            }
            'ActivePowerPlan' {
                $text = (& powercfg.exe /getactivescheme 2>$null | Out-String)
                $match = ($text -match [regex]::Escape([string]$Probe.Target))
                $guid = if ($text -match '[a-fA-F0-9-]{36}') { $Matches[0] } else { 'Unknown' }
                $name = if ($text -match '\((.*)\)\s*(?:\*)?\s*$') { $Matches[1] } else { $guid }
                $result = [PSCustomObject]@{State=if($match){'Applied'}else{'NotApplied'}; Current=$name; Target=[string]$Probe.Note; Detail=('Active scheme GUID: ' + $guid); Reversible=[bool]$Probe.Reversible; CanApply=$false}
            }
            'TelemetryTasks' {
                $taskStates = @(Get-TaC9TelemetryTaskStates)
                $disabled = @($taskStates | Where-Object { $_.Exists -and [string]$_.State -eq 'Disabled' }).Count
                $enabled = @($taskStates | Where-Object { $_.Exists -and [string]$_.State -ne 'Disabled' }).Count
                $missing = @($taskStates | Where-Object { -not $_.Exists }).Count
                $stateValue = if ($enabled -eq 0 -and $disabled -gt 0) { 'Applied' } elseif ($disabled -eq 0 -and $enabled -gt 0) { 'NotApplied' } elseif ($disabled -gt 0 -and $enabled -gt 0) { 'Mixed' } else { 'Unavailable' }
                $result = [PSCustomObject]@{State=$stateValue; Current=("$disabled disabled / $enabled enabled / $missing unavailable"); Target='Telemetry tasks disabled'; Detail='StartupAppTask is intentionally kept enabled.'; Reversible=$true; CanApply=$true}
            }
            'Trim' {
                $text = (& fsutil.exe behavior query DisableDeleteNotify 2>$null | Out-String)
                $match = ($text -match '(?im)NTFS\s+DisableDeleteNotify\s*=\s*0')
                $result = [PSCustomObject]@{State=if($match){'Applied'}else{'NotApplied'}; Current=if($match){'Enabled'}else{($text.Trim())}; Target='Enabled'; Detail='fsutil DisableDeleteNotify'; Reversible=$false; CanApply=$true}
            }
            'LastAccess' {
                $text = (& fsutil.exe behavior query disablelastaccess 2>$null | Out-String)
                $match = ($text -match '(?im)DisableLastAccess\s*=\s*(1|3)')
                $result = [PSCustomObject]@{State=if($match){'Applied'}else{'NotApplied'}; Current=($text.Trim()); Target='Disabled'; Detail='fsutil DisableLastAccess'; Reversible=$false; CanApply=$true}
            }
            'InputDevicePower' {
                $total=0; $applied=0
                try {
                    Get-PnpDevice -PresentOnly -ErrorAction SilentlyContinue | Where-Object { $_.InstanceId -match '^(USB|HID)\\' } | ForEach-Object {
                        $path = 'HKLM:\SYSTEM\CurrentControlSet\Enum\' + $_.InstanceId + '\Device Parameters'
                        if (Test-Path -LiteralPath $path) {
                            foreach ($vn in @('SelectiveSuspendEnabled','EnhancedPowerManagementEnabled')) {
                                $raw = Get-TaC9LiveRegistryRaw $path $vn
                                if ($raw.Exists) { $total++; if (([int64]$raw.Value) -eq 0) { $applied++ } }
                            }
                        }
                    }
                } catch {}
                $stateValue = if ($total -eq 0) { 'Unavailable' } elseif ($applied -eq $total) { 'Applied' } elseif ($applied -eq 0) { 'NotApplied' } else { 'Mixed' }
                $result = [PSCustomObject]@{State=$stateValue; Current=("$applied of $total exposed device flags disabled"); Target='All exposed flags disabled'; Detail='Present USB/HID devices only.'; Reversible=$true; CanApply=$true}
            }
            'GameBarProtocols' {
                $overlay = Get-AppxPackage -Name 'Microsoft.XboxGamingOverlay' -ErrorAction SilentlyContinue
                if ($overlay) {
                    $result = [PSCustomObject]@{State='Applied';Current='Game Bar installed; native protocols retained';Target='Native handler when installed';Detail='TaC9 only adds its silent handler when Game Bar is absent.';Reversible=$false;CanApply=$false}
                } else {
                    $managed=0
                    foreach ($protocol in @('ms-gamebar','ms-gamebarservices')) {
                        $raw = Get-TaC9LiveRegistryRaw ('HKCU:\Software\Classes\' + $protocol) 'TaC9MissingGameBarHandler'
                        if ($raw.Exists -and ([int64]$raw.Value -eq 1)) { $managed++ }
                    }
                    $stateValue = if ($managed -eq 2) { 'Applied' } elseif ($managed -eq 0) { 'NotApplied' } else { 'Mixed' }
                    $result = [PSCustomObject]@{State=$stateValue;Current=("$managed of 2 protocols managed");Target='2 of 2 when Game Bar is absent';Detail='Prevents ms-gamebar missing-app popups.';Reversible=$false;CanApply=$false}
                }
            }
            'NotificationSenders' {
                $root = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Notifications\Settings'
                $keys = if (Test-Path -LiteralPath $root) { @(Get-ChildItem -LiteralPath $root -ErrorAction SilentlyContinue) } else { @() }
                $total = 0
                $applied = 0
                foreach ($key in $keys) {
                    foreach ($valueName in @('Enabled','ShowInActionCenter','AllowNotificationSound')) {
                        $total++
                        $raw = Get-TaC9LiveRegistryRaw -Path ([string]$key.PSPath) -ValueName $valueName
                        if ($raw.Exists -and [int64]$raw.Value -eq 0) { $applied++ }
                    }
                }
                $stateValue = if ($total -eq 0 -or $applied -eq $total) { 'Applied' } elseif ($applied -eq 0) { 'NotApplied' } else { 'Mixed' }
                $result = [PSCustomObject]@{State=$stateValue;Current=if($total -eq 0){'No sender keys present'}else{"$applied of $total sender flags disabled"};Target='All existing sender flags disabled';Detail='Current-user notification sender keys.';Reversible=$false;CanApply=$false}
            }
            'WpnUserServices' {
                $services = @(Get-TaC9LiveServiceInventory | Where-Object { $_.Name -like 'WpnUserService*' })
                if ($services.Count -eq 0) {
                    $result = [PSCustomObject]@{State='Unavailable';Current='No per-user push service found';Target='Manual startup';Detail='WpnUserService_*';Reversible=$false;CanApply=$false}
                } else {
                    # WpnUserService_* is trigger-started by Windows. Running briefly
                    # after sign-in is normal; its persistent startup mode is what the
                    # card controls and what survives a reboot.
                    $applied = @($services | Where-Object { [string]$_.StartMode -eq 'Manual' }).Count
                    $stateValue = if ($applied -eq $services.Count) { 'Applied' } elseif ($applied -eq 0) { 'NotApplied' } else { 'Mixed' }
                    $running = @($services | Where-Object { [string]$_.State -eq 'Running' }).Count
                    $result = [PSCustomObject]@{State=$stateValue;Current=("$applied of $($services.Count) Manual; $running currently trigger-started");Target='All Manual startup';Detail='Live WpnUserService_* instances. A trigger-started Running state is compatible with Manual startup.';Reversible=$false;CanApply=$false}
                }
            }
            'MachineEnvironment' {
                $actual = [Environment]::GetEnvironmentVariable('POWERSHELL_TELEMETRY_OPTOUT','Machine')
                $match = ([string]$actual -eq '1')
                $result = [PSCustomObject]@{State=if($match){'Applied'}else{'NotApplied'}; Current=if([string]::IsNullOrWhiteSpace($actual)){'Not configured'}else{$actual}; Target='1'; Detail='Machine environment: POWERSHELL_TELEMETRY_OPTOUT'; Reversible=$true; CanApply=$true}
            }
            'AppxAbsent' {
                $found = New-Object System.Collections.Generic.List[string]
                foreach ($pattern in @($Probe.Target)) {
                    try { Get-AppxPackage -AllUsers $pattern -ErrorAction SilentlyContinue | ForEach-Object { if (-not $found.Contains([string]$_.Name)) { $found.Add([string]$_.Name) | Out-Null } } } catch {}
                    try { Get-AppxProvisionedPackage -Online -ErrorAction SilentlyContinue | Where-Object { $_.DisplayName -like $pattern -or $_.PackageName -like $pattern } | ForEach-Object { if (-not $found.Contains([string]$_.DisplayName)) { $found.Add([string]$_.DisplayName) | Out-Null } } } catch {}
                }
                $match = ($found.Count -eq 0)
                $result = [PSCustomObject]@{State=if($match){'Applied'}else{'NotApplied'}; Current=if($match){'No targeted packages installed'}else{(($found | Select-Object -First 5) -join ', ')}; Target='Targeted packages absent'; Detail=if($found.Count -gt 5){("$($found.Count) packages detected") }else{'Live installed + provisioned package scan'}; Reversible=$false; CanApply=$false}
            }
            'AppxInformational' {
                $found = New-Object System.Collections.Generic.List[string]
                foreach ($pattern in @($Probe.Target)) {
                    try { Get-AppxPackage -AllUsers $pattern -ErrorAction SilentlyContinue | ForEach-Object { if (-not $found.Contains([string]$_.Name)) { $found.Add([string]$_.Name) | Out-Null } } } catch {}
                    try { Get-AppxProvisionedPackage -Online -ErrorAction SilentlyContinue | Where-Object { $_.DisplayName -like $pattern -or $_.PackageName -like $pattern } | ForEach-Object { if (-not $found.Contains([string]$_.DisplayName)) { $found.Add([string]$_.DisplayName) | Out-Null } } } catch {}
                }
                $result = [PSCustomObject]@{State='Unavailable'; Current=if($found.Count -eq 0){'Not installed'}else{('Windows-protected component retained: ' + (($found | Select-Object -First 3) -join ', '))}; Target='Informational only'; Detail='This status is not counted against the card or Personal Settings profile.'; Reversible=$false; CanApply=$false}
            }
            'OptionalFeature' {
                $featureName = ([string]$Probe.Target -split '=')[0]
                $feature = Get-WindowsOptionalFeature -Online -FeatureName $featureName -ErrorAction SilentlyContinue
                if (-not $feature) {
                    $result = [PSCustomObject]@{State='Unavailable'; Current='Feature not present'; Target='Disabled'; Detail=$featureName; Reversible=$true; CanApply=$false}
                } else {
                    $match = ([string]$feature.State -eq 'Disabled')
                    $result = [PSCustomObject]@{State=if($match){'Applied'}else{'NotApplied'}; Current=[string]$feature.State; Target='Disabled'; Detail=$featureName; Reversible=$true; CanApply=$true}
                }
            }
            'Teredo' {
                $text = (& netsh.exe interface teredo show state 2>$null | Out-String)
                $match = ($text -match '(?im)^\s*Type\s*:\s*disabled\s*$') -or ($text -match '(?im)^\s*State\s*:\s*offline\s*$' -and $text -match '(?i)disabled')
                $result = [PSCustomObject]@{State=if($match){'Applied'}else{'NotApplied'}; Current=if($match){'Disabled'}else{(($text -split '\r?\n' | Where-Object { $_ -match 'Type|State' }) -join ' / ')}; Target='Disabled'; Detail='netsh interface teredo'; Reversible=$false; CanApply=$true}
            }
            'IPv6Bindings' {
                $bindings = @(Get-NetAdapterBinding -ComponentID ms_tcpip6 -ErrorAction SilentlyContinue)
                if ($bindings.Count -eq 0) {
                    $result = [PSCustomObject]@{State='Unavailable'; Current='No adapter bindings reported'; Target='All disabled'; Detail='Get-NetAdapterBinding ms_tcpip6'; Reversible=$true; CanApply=$false}
                } else {
                    $disabled = @($bindings | Where-Object { -not $_.Enabled }).Count
                    $stateValue = if ($disabled -eq $bindings.Count) { 'Applied' } elseif ($disabled -eq 0) { 'NotApplied' } else { 'Mixed' }
                    $result = [PSCustomObject]@{State=$stateValue; Current=("$disabled of $($bindings.Count) disabled"); Target='All disabled'; Detail='Physical and virtual adapters reported by Windows.'; Reversible=$true; CanApply=$true}
                }
            }
            default {
                $result = [PSCustomObject]@{State='Unavailable'; Current='Unsupported detector'; Target=(ConvertTo-TaC9LiveDisplay $Probe.Target); Detail=[string]$Probe.Type; Reversible=$false; CanApply=$false}
            }
        }
    } catch {
        $result = [PSCustomObject]@{State='Unavailable'; Current='Read failed'; Target=(ConvertTo-TaC9LiveDisplay $Probe.Target); Detail=$_.Exception.Message; Reversible=[bool]$Probe.Reversible; CanApply=$false}
    }

    if (-not $result.PSObject.Properties['Reversible']) { $result | Add-Member -NotePropertyName Reversible -NotePropertyValue ([bool]$Probe.Reversible) }
    if (-not $result.PSObject.Properties['CanApply']) { $result | Add-Member -NotePropertyName CanApply -NotePropertyValue ([bool]$Probe.CanApply) }
    $script:TaC9LiveCache[$cacheKey] = [PSCustomObject]@{At=Get-Date; Value=$result}
    return $result
}

function Get-TaC9LiveProbeBaselineRaw {
    param([object]$Probe)
    try {
        switch ([string]$Probe.Type) {
            'Registry' { $r=Get-TaC9LiveRegistryRaw $Probe.Path $Probe.ValueName; return [PSCustomObject]@{Id=$Probe.Id; Type=$Probe.Type; Exists=$r.Exists; Value=$r.Value; Kind=$r.Kind} }
            'RegistryToken' { $r=Get-TaC9LiveRegistryRaw $Probe.Path $Probe.ValueName; return [PSCustomObject]@{Id=$Probe.Id; Type=$Probe.Type; Exists=$r.Exists; Value=$r.Value; Kind=$r.Kind} }
            'RegistryAbsent' { $r=Get-TaC9LiveRegistryRaw $Probe.Path $Probe.ValueName; return [PSCustomObject]@{Id=$Probe.Id; Type=$Probe.Type; Exists=$r.Exists; Value=$r.Value; Kind=$r.Kind} }
            'Service' { $s=Get-TaC9LiveServiceObject $Probe.ServiceName; return [PSCustomObject]@{Id=$Probe.Id; Type=$Probe.Type; Exists=($null -ne $s); ActualName=if($s){[string]$s.Name}else{''}; StartMode=if($s){[string]$s.StartMode}else{''}; State=if($s){[string]$s.State}else{''}} }
            'Bcd' { $m=Get-TaC9LiveBcdMap; $k=([string]$Probe.Element).ToLowerInvariant(); return [PSCustomObject]@{Id=$Probe.Id; Type=$Probe.Type; Exists=$m.ContainsKey($k); Value=if($m.ContainsKey($k)){[string]$m[$k]}else{''}} }
            'MpPreference' { $mp=Get-TaC9LiveMpPreference; $exists=($mp -and $mp.PSObject.Properties.Name -contains [string]$Probe.Property); return [PSCustomObject]@{Id=$Probe.Id; Type=$Probe.Type; Exists=$exists; Value=if($exists){$mp.([string]$Probe.Property)}else{$null}} }
            'PowerSetting' { $raw=Get-TaC9LivePowerSettingRaw -SubGroup ([string]$Probe.SubGroup) -Setting ([string]$Probe.Setting); return [PSCustomObject]@{Id=$Probe.Id;Type=$Probe.Type;Exists=[bool]$raw.Available;Ac=$raw.Ac;Dc=$raw.Dc} }
            'ActivePowerPlan' { $t=(& powercfg.exe /getactivescheme 2>$null | Out-String); $g=if($t -match '[a-fA-F0-9-]{36}'){$Matches[0]}else{''}; return [PSCustomObject]@{Id=$Probe.Id; Type=$Probe.Type; Exists=(-not [string]::IsNullOrWhiteSpace($g)); Value=$g} }
            'MachineEnvironment' {
                $value = [Environment]::GetEnvironmentVariable('POWERSHELL_TELEMETRY_OPTOUT','Machine')
                return [PSCustomObject]@{Id=$Probe.Id; Type=$Probe.Type; Exists=($null -ne $value); Value=$value}
            }
            'OptionalFeature' { $n=([string]$Probe.Target -split '=')[0]; $f=Get-WindowsOptionalFeature -Online -FeatureName $n -ErrorAction SilentlyContinue; return [PSCustomObject]@{Id=$Probe.Id; Type=$Probe.Type; Exists=($null -ne $f); Value=if($f){[string]$f.State}else{''}} }
            'IPv6Bindings' { $b=@(Get-NetAdapterBinding -ComponentID ms_tcpip6 -ErrorAction SilentlyContinue | ForEach-Object { [PSCustomObject]@{Name=$_.Name; ComponentID=$_.ComponentID; Enabled=[bool]$_.Enabled} }); return [PSCustomObject]@{Id=$Probe.Id; Type=$Probe.Type; Exists=($b.Count -gt 0); Value=$b} }
            'InputDevicePower' {
                $values = New-Object System.Collections.Generic.List[object]
                Get-PnpDevice -PresentOnly -ErrorAction SilentlyContinue | Where-Object { $_.InstanceId -match '^(USB|HID)\\' } | ForEach-Object {
                    $path = 'HKLM:\SYSTEM\CurrentControlSet\Enum\' + $_.InstanceId + '\Device Parameters'
                    if (Test-Path -LiteralPath $path) {
                        foreach ($valueName in @('SelectiveSuspendEnabled','EnhancedPowerManagementEnabled')) {
                            $raw = Get-TaC9LiveRegistryRaw -Path $path -ValueName $valueName
                            $values.Add([PSCustomObject]@{Path=$path; ValueName=$valueName; Exists=$raw.Exists; Value=$raw.Value; Kind=$raw.Kind}) | Out-Null
                        }
                    }
                }
                return [PSCustomObject]@{Id=$Probe.Id; Type=$Probe.Type; Exists=($values.Count -gt 0); Value=@($values | ForEach-Object { $_ })}
            }
            'TelemetryTasks' {
                $states = @(Get-TaC9TelemetryTaskStates | Where-Object Exists | ForEach-Object { [PSCustomObject]@{Path=$_.Path;Name=$_.Name;State=$_.State} })
                return [PSCustomObject]@{Id=$Probe.Id;Type=$Probe.Type;Exists=($states.Count -gt 0);Value=$states}
            }
        }
    } catch {}
    return $null
}

function Test-TaC9LegacySettingsHistory {
    $historyPatterns = @(
        'TaC9_RUN_*.ps1',
        '00_APPLY_SELECTED_*.log',
        'TaC9_SERVICES_*.log',
        'TaC9_ADVANCED_*.log',
        'TaC9_PERSONAL_SETTINGS_PROFILE_*.log',
        'TaC9_PERSONAL_SETTINGS_RESTORE_*.log',
        'TaC9_SINGLE_SERVICE_CONTROL.log',
        'TaC9_First_Tweak_Restore_Point_Created.flag'
    )
    try {
        foreach ($root in @($LogsDir,(Join-Path $env:ProgramData 'TaC9\WindowsRuntime\Logs'))) {
            if (-not $root -or -not (Test-Path -LiteralPath $root -PathType Container)) { continue }
            foreach ($pattern in $historyPatterns) {
                if (Get-ChildItem -LiteralPath $root -Filter $pattern -File -ErrorAction SilentlyContinue | Select-Object -First 1) { return $true }
            }
        }
    } catch {}
    return $false
}

function Get-TaC9LiveFileSha256 {
    param([string]$Path)
    try { return (Get-FileHash -LiteralPath $Path -Algorithm SHA256 -ErrorAction Stop).Hash.ToUpperInvariant() } catch { return '' }
}

function Initialize-TaC9LiveBaseline {
    Initialize-TaC9LiveManifest
    if ($script:TaC9LiveBaseline) { return $script:TaC9LiveBaseline }
    try {
        if (Test-Path -LiteralPath $script:TaC9LiveBaselinePath -PathType Leaf) {
            $hash = Get-TaC9LiveFileSha256 $script:TaC9LiveBaselinePath
            $expected = ''
            try { $expected = (Get-Content -LiteralPath $script:TaC9LiveBaselineHashPath -Raw -ErrorAction SilentlyContinue).Trim().ToUpperInvariant() } catch {}
            if ($expected -and $hash -ne $expected) { throw 'The immutable live-settings baseline failed its integrity check.' }
            $script:TaC9LiveBaseline = Get-Content -LiteralPath $script:TaC9LiveBaselinePath -Raw | ConvertFrom-Json
            return $script:TaC9LiveBaseline
        }

        New-Item -ItemType Directory -Path $script:TaC9LiveBaselineRoot -Force | Out-Null
        $entries = New-Object System.Collections.Generic.List[object]
        foreach ($probe in @($script:TaC9LiveManifest | Where-Object { $_.Reversible })) {
            $entry = Get-TaC9LiveProbeBaselineRaw -Probe $probe
            if ($entry) { $entries.Add($entry) | Out-Null }
        }
        $legacy = Test-TaC9LegacySettingsHistory
        $baseline = [PSCustomObject]@{
            Schema=$script:TaC9LiveStateSchema
            CapturedAt=(Get-Date).ToString('o')
            BaselineKind=if($legacy){'FirstSeenAfterExistingTaC9History'}else{'FirstSeenBeforeTaC9Changes'}
            Warning=if($legacy){'TaC9 history already existed when this baseline was created. This is first-seen state, not guaranteed factory/original state.'}else{'Captured before this app session changed any tracked setting.'}
            ComputerName=$env:COMPUTERNAME
            Entries=@($entries | ForEach-Object { $_ })
        }
        $tmp = $script:TaC9LiveBaselinePath + '.tmp'
        $baseline | ConvertTo-Json -Depth 12 | Set-Content -LiteralPath $tmp -Encoding UTF8 -Force
        Move-Item -LiteralPath $tmp -Destination $script:TaC9LiveBaselinePath -Force
        $hash = Get-TaC9LiveFileSha256 $script:TaC9LiveBaselinePath
        Set-Content -LiteralPath $script:TaC9LiveBaselineHashPath -Value $hash -Encoding ASCII -Force
        try { (Get-Item -LiteralPath $script:TaC9LiveBaselineRoot -Force).Attributes = [IO.FileAttributes]::Hidden -bor [IO.FileAttributes]::System -bor [IO.FileAttributes]::Directory } catch {}
        $script:TaC9LiveBaseline = $baseline
        Write-TaC9LiveAudit ('Created immutable baseline: ' + $baseline.BaselineKind)
    } catch {
        Write-TaC9LiveAudit ('Baseline warning: ' + $_.Exception.Message)
        $script:TaC9LiveBaseline = [PSCustomObject]@{Schema=$script:TaC9LiveStateSchema;CapturedAt='';BaselineKind='Unavailable';Warning=$_.Exception.Message;Entries=@()}
    }
    return $script:TaC9LiveBaseline
}

function Get-TaC9LiveBaselineEntry {
    param([string]$ProbeId)
    $baseline = Initialize-TaC9LiveBaseline
    return @($baseline.Entries | Where-Object { [string]$_.Id -eq $ProbeId } | Select-Object -First 1)
}

function Set-TaC9LiveRegistryTarget {
    param([object]$Probe)
    if (-not (Test-Path -LiteralPath $Probe.Path)) { New-Item -Path $Probe.Path -Force | Out-Null }
    if ([string]$Probe.Type -eq 'RegistryAbsent') {
        Remove-ItemProperty -LiteralPath $Probe.Path -Name $Probe.ValueName -Force -ErrorAction SilentlyContinue
        $removed = Get-TaC9LiveRegistryRaw -Path ([string]$Probe.Path) -ValueName ([string]$Probe.ValueName)
        if ($removed.Exists) { throw "Registry value still exists after removal: $($Probe.Path)\$($Probe.ValueName)" }
        return
    }
    $propertyType = switch ([string]$Probe.ValueKind) {
        'String' { 'String' }
        'ExpandString' { 'ExpandString' }
        'Binary' { 'Binary' }
        'MultiString' { 'MultiString' }
        'QWord' { 'QWord' }
        default { 'DWord' }
    }
    $writeValue = $Probe.Target
    if ($propertyType -eq 'DWord') {
        [uint32]$dwordBits = ConvertTo-TaC9LiveUnsignedDword $Probe.Target
        $writeValue = [BitConverter]::ToInt32([BitConverter]::GetBytes($dwordBits),0)
    }
    New-ItemProperty -LiteralPath ([string]$Probe.Path) -Name ([string]$Probe.ValueName) -PropertyType $propertyType -Value $writeValue -Force -ErrorAction Stop | Out-Null
    $written = Get-TaC9LiveRegistryRaw -Path ([string]$Probe.Path) -ValueName ([string]$Probe.ValueName)
    if (-not $written.Exists -or -not (Test-TaC9LiveValueEqual $written.Value $Probe.Target ([string]$Probe.ValueKind))) {
        throw "Registry read-back did not match: $($Probe.Path)\$($Probe.ValueName)"
    }
}

function Set-TaC9LiveServiceTarget {
    param([object]$Probe)
    $s = Get-TaC9LiveServiceObject $Probe.ServiceName
    if (-not $s) { throw 'Service is not installed.' }
    $name=[string]$s.Name
    switch -Regex ([string]$Probe.StartMode) {
        '^(Auto|Automatic)$' { Set-Service -Name $name -StartupType Automatic -ErrorAction Stop }
        '^Manual$' { Set-Service -Name $name -StartupType Manual -ErrorAction Stop }
        '^Disabled$' { Set-Service -Name $name -StartupType Disabled -ErrorAction Stop }
    }
    if ([string]$Probe.RunState -eq 'Running') { Start-Service -Name $name -ErrorAction SilentlyContinue }
    if ([string]$Probe.RunState -eq 'Stopped') { Stop-Service -Name $name -Force -ErrorAction SilentlyContinue }
}

function Invoke-TaC9LiveProbeApply {
    param([object]$Probe)
    Initialize-TaC9LiveBaseline | Out-Null
    try {
        switch ([string]$Probe.Type) {
            'Registry' { Set-TaC9LiveRegistryTarget $Probe }
            'RegistryAbsent' { Set-TaC9LiveRegistryTarget $Probe }
            'RegistryToken' {
                if (-not (Test-Path -LiteralPath ([string]$Probe.Path))) { New-Item -Path ([string]$Probe.Path) -Force -ErrorAction Stop | Out-Null }
                $raw = Get-TaC9LiveRegistryRaw -Path ([string]$Probe.Path) -ValueName ([string]$Probe.ValueName)
                $tokens = New-Object System.Collections.Generic.List[string]
                foreach ($token in @([string]$raw.Value -split ';')) {
                    $clean = ([string]$token).Trim()
                    if ($clean -and -not @($tokens | Where-Object { $_ -ieq $clean })) { $tokens.Add($clean) | Out-Null }
                }
                if (-not @($tokens | Where-Object { $_ -ieq [string]$Probe.Target })) { $tokens.Add([string]$Probe.Target) | Out-Null }
                New-ItemProperty -LiteralPath ([string]$Probe.Path) -Name ([string]$Probe.ValueName) -PropertyType String -Value (($tokens.ToArray() -join ';') + ';') -Force -ErrorAction Stop | Out-Null
            }
            'Service' { Set-TaC9LiveServiceTarget $Probe }
            'Bcd' {
                if ([string]$Probe.Target -eq 'ABSENT') { & bcdedit.exe /deletevalue ([string]$Probe.Element) 2>$null | Out-Null }
                else { & bcdedit.exe /set ([string]$Probe.Element) ([string]$Probe.Target) | Out-Null }
            }
            'MpPreference' {
                $args=@{}; $args[[string]$Probe.Property]=$Probe.Target; Set-MpPreference @args -ErrorAction Stop
            }
            'PowerSetting' {
                if ($null -ne $Probe.AcTarget) { & powercfg.exe /setacvalueindex SCHEME_CURRENT ([string]$Probe.SubGroup) ([string]$Probe.Setting) ([int64]$Probe.AcTarget) | Out-Null }
                if ($null -ne $Probe.DcTarget) { & powercfg.exe /setdcvalueindex SCHEME_CURRENT ([string]$Probe.SubGroup) ([string]$Probe.Setting) ([int64]$Probe.DcTarget) | Out-Null }
                & powercfg.exe /setactive SCHEME_CURRENT | Out-Null
            }
            'TelemetryTasks' {
                foreach($full in Get-TaC9TelemetryTaskPaths){try{$i=$full.LastIndexOf('\');Disable-ScheduledTask -TaskPath $full.Substring(0,$i+1) -TaskName $full.Substring($i+1) -ErrorAction SilentlyContinue|Out-Null}catch{}}
            }
            'Trim' { & fsutil.exe behavior set DisableDeleteNotify 0 | Out-Null }
            'LastAccess' { & fsutil.exe behavior set disablelastaccess 1 | Out-Null }
            'InputDevicePower' {
                Get-PnpDevice -PresentOnly -ErrorAction SilentlyContinue | Where-Object { $_.InstanceId -match '^(USB|HID)\\' } | ForEach-Object { $path='HKLM:\SYSTEM\CurrentControlSet\Enum\'+$_.InstanceId+'\Device Parameters'; if(Test-Path -LiteralPath $path){New-ItemProperty -LiteralPath $path -Name SelectiveSuspendEnabled -PropertyType DWord -Value 0 -Force -ErrorAction SilentlyContinue|Out-Null;New-ItemProperty -LiteralPath $path -Name EnhancedPowerManagementEnabled -PropertyType DWord -Value 0 -Force -ErrorAction SilentlyContinue|Out-Null} }
            }
            'GameBarProtocols' {
                foreach($protocol in @('ms-gamebar','ms-gamebarservices')){$path='HKCU:\Software\Classes\'+$protocol;if(-not(Test-Path $path)){New-Item -Path $path -Force|Out-Null};New-ItemProperty -Path $path -Name 'URL Protocol' -PropertyType String -Value '' -Force|Out-Null;New-ItemProperty -Path $path -Name 'TaC9MissingGameBarHandler' -PropertyType DWord -Value 1 -Force|Out-Null}
            }
            'MachineEnvironment' { [Environment]::SetEnvironmentVariable('POWERSHELL_TELEMETRY_OPTOUT','1','Machine') }
            'OptionalFeature' { $n=([string]$Probe.Target -split '=')[0]; Disable-WindowsOptionalFeature -Online -FeatureName $n -NoRestart -ErrorAction Stop | Out-Null }
            'Teredo' { & netsh.exe interface teredo set state disabled | Out-Null }
            'IPv6Bindings' { Get-NetAdapterBinding -ComponentID ms_tcpip6 -ErrorAction SilentlyContinue | Where-Object Enabled | Disable-NetAdapterBinding -ComponentID ms_tcpip6 -Confirm:$false -ErrorAction SilentlyContinue | Out-Null }
            default { throw 'This setting is applied by its full TaC9 card.' }
        }
        Clear-TaC9LiveStateCache
        $verified = Get-TaC9LiveProbeSnapshot -Probe $Probe -NoCache
        if ([string]$verified.State -ne 'Applied') {
            throw ('Windows read-back did not match the requested target. Current: {0}; target: {1}' -f [string]$verified.Current,[string]$verified.Target)
        }
        Write-TaC9LiveAudit ('Applied individual setting: ' + [string]$Probe.Id)
        return [PSCustomObject]@{Success=$true;Message='Setting applied and verified from live Windows state.'}
    } catch {
        Write-TaC9LiveAudit ('Individual apply failed ' + [string]$Probe.Id + ': ' + $_.Exception.Message)
        return [PSCustomObject]@{Success=$false;Message=$_.Exception.Message}
    }
}

function Restore-TaC9LiveRegistryEntry {
    param([object]$Probe,[object]$Entry)
    if ($Entry.Exists) {
        if (-not (Test-Path -LiteralPath $Probe.Path)) { New-Item -Path $Probe.Path -Force | Out-Null }
        $propertyType = switch ([string]$Entry.Kind) {
            'String' { 'String' }
            'ExpandString' { 'ExpandString' }
            'Binary' { 'Binary' }
            'MultiString' { 'MultiString' }
            'QWord' { 'QWord' }
            default { 'DWord' }
        }
        New-ItemProperty -LiteralPath ([string]$Probe.Path) -Name ([string]$Probe.ValueName) -PropertyType $propertyType -Value $Entry.Value -Force -ErrorAction Stop | Out-Null
    } elseif (Test-Path -LiteralPath $Probe.Path) {
        Remove-ItemProperty -LiteralPath $Probe.Path -Name $Probe.ValueName -Force -ErrorAction SilentlyContinue
    }
}

function Invoke-TaC9LiveProbeRestore {
    param([object]$Probe)
    $entry = @(Get-TaC9LiveBaselineEntry -ProbeId ([string]$Probe.Id) | Select-Object -First 1)
    if (-not $entry) { return [PSCustomObject]@{Success=$false;Message='No immutable baseline entry exists for this setting.'} }
    $entry=$entry[0]
    try {
        switch ([string]$Probe.Type) {
            {$_ -in @('Registry','RegistryAbsent','RegistryToken')} { Restore-TaC9LiveRegistryEntry $Probe $entry; break }
            'Service' {
                if (-not $entry.Exists) { throw 'The service did not exist when the baseline was captured.' }
                $fake=[PSCustomObject]@{ServiceName=[string]$entry.ActualName;StartMode=[string]$entry.StartMode;RunState=[string]$entry.State}
                Set-TaC9LiveServiceTarget $fake
            }
            'Bcd' {
                if ($entry.Exists) { & bcdedit.exe /set ([string]$Probe.Element) ([string]$entry.Value) | Out-Null }
                else { & bcdedit.exe /deletevalue ([string]$Probe.Element) 2>$null | Out-Null }
            }
            'MpPreference' { if($entry.Exists){$args=@{};$args[[string]$Probe.Property]=$entry.Value;Set-MpPreference @args -ErrorAction Stop} }
            'PowerSetting' {
                if(-not $entry.Exists){throw 'The power setting was not readable when the baseline was captured.'}
                if($null -ne $entry.Ac){& powercfg.exe /setacvalueindex SCHEME_CURRENT ([string]$Probe.SubGroup) ([string]$Probe.Setting) ([int64]$entry.Ac)|Out-Null}
                if($null -ne $entry.Dc){& powercfg.exe /setdcvalueindex SCHEME_CURRENT ([string]$Probe.SubGroup) ([string]$Probe.Setting) ([int64]$entry.Dc)|Out-Null}
                & powercfg.exe /setactive SCHEME_CURRENT|Out-Null
            }
            'ActivePowerPlan' { if($entry.Exists -and $entry.Value){& powercfg.exe /setactive ([string]$entry.Value)|Out-Null} }
            'MachineEnvironment' {
                $restoreValue = if ($entry.Exists) { [string]$entry.Value } else { $null }
                [Environment]::SetEnvironmentVariable('POWERSHELL_TELEMETRY_OPTOUT',$restoreValue,'Machine')
            }
            'OptionalFeature' {
                $n=([string]$Probe.Target -split '=')[0]
                if([string]$entry.Value -match '^Enabled'){Enable-WindowsOptionalFeature -Online -FeatureName $n -All -NoRestart -ErrorAction Stop|Out-Null}else{Disable-WindowsOptionalFeature -Online -FeatureName $n -NoRestart -ErrorAction Stop|Out-Null}
            }
            'IPv6Bindings' {
                foreach($b in @($entry.Value)){if([bool]$b.Enabled){Enable-NetAdapterBinding -Name ([string]$b.Name) -ComponentID ms_tcpip6 -Confirm:$false -ErrorAction SilentlyContinue|Out-Null}else{Disable-NetAdapterBinding -Name ([string]$b.Name) -ComponentID ms_tcpip6 -Confirm:$false -ErrorAction SilentlyContinue|Out-Null}}
            }
            'InputDevicePower' {
                foreach ($valueEntry in @($entry.Value)) {
                    if (-not (Test-Path -LiteralPath ([string]$valueEntry.Path))) { continue }
                    if ([bool]$valueEntry.Exists) {
                        $propertyType = switch ([string]$valueEntry.Kind) {
                            'String' { 'String' }
                            'ExpandString' { 'ExpandString' }
                            'Binary' { 'Binary' }
                            'MultiString' { 'MultiString' }
                            'QWord' { 'QWord' }
                            default { 'DWord' }
                        }
                        New-ItemProperty -LiteralPath ([string]$valueEntry.Path) -Name ([string]$valueEntry.ValueName) -PropertyType $propertyType -Value $valueEntry.Value -Force -ErrorAction Stop | Out-Null
                    } else {
                        Remove-ItemProperty -LiteralPath ([string]$valueEntry.Path) -Name ([string]$valueEntry.ValueName) -Force -ErrorAction SilentlyContinue
                    }
                }
            }
            'TelemetryTasks' {
                foreach($t in @($entry.Value)){if([string]$t.State -eq 'Disabled'){Disable-ScheduledTask -TaskPath ([string]$t.Path) -TaskName ([string]$t.Name) -ErrorAction SilentlyContinue|Out-Null}else{Enable-ScheduledTask -TaskPath ([string]$t.Path) -TaskName ([string]$t.Name) -ErrorAction SilentlyContinue|Out-Null}}
            }
            default { throw 'This setting cannot be individually reconstructed from the first-seen baseline.' }
        }
        Clear-TaC9LiveStateCache
        Write-TaC9LiveAudit ('Restored individual setting: ' + [string]$Probe.Id)
        return [PSCustomObject]@{Success=$true;Message='First-seen value restored.'}
    } catch {
        Write-TaC9LiveAudit ('Individual restore failed ' + [string]$Probe.Id + ': ' + $_.Exception.Message)
        return [PSCustomObject]@{Success=$false;Message=$_.Exception.Message}
    }
}

function Get-TaC9LiveCardState {
    param([int]$CardOrder,[switch]$NoCache)
    Initialize-TaC9LiveManifest
    Initialize-TaC9LiveBaseline | Out-Null
    if (Test-TaC9LiveActionCard $CardOrder) {
        return [PSCustomObject]@{State='Action';Applied=0;Total=0;Unavailable=0;Summary='Runs on demand; it has no persistent On/Off state.';Probes=@()}
    }
    $probes=@($script:TaC9LiveManifest | Where-Object { [int]$_.Card -eq $CardOrder })
    if($probes.Count -eq 0){return [PSCustomObject]@{State='Unavailable';Applied=0;Total=0;Unavailable=0;Summary='No live probes are defined for this card.';Probes=@()}}
    $rows=@();$applied=0;$notApplied=0;$mixed=0;$unavailable=0
    foreach($probe in $probes){$snap=Get-TaC9LiveProbeSnapshot -Probe $probe -NoCache:$NoCache;$rows+=[PSCustomObject]@{Probe=$probe;Snapshot=$snap};switch($snap.State){'Applied'{$applied++}'NotApplied'{$notApplied++}'Mixed'{$mixed++}default{$unavailable++}}}
    $known=$applied+$notApplied+$mixed
    $stateValue=if($known -eq 0){'Unavailable'}elseif($applied -eq $known -and $mixed -eq 0){'Applied'}elseif($notApplied -eq $known -and $mixed -eq 0){'NotApplied'}else{'Mixed'}
    $summary="$applied of $known tracked settings match"
    if($unavailable -gt 0){$summary += " | $unavailable unavailable"}
    return [PSCustomObject]@{State=$stateValue;Applied=$applied;Total=$known;Unavailable=$unavailable;Summary=$summary;Probes=$rows}
}

function Invoke-TaC9RestoreLiveCardBaseline {
    param([int]$CardOrder)
    Initialize-TaC9LiveManifest
    $probes=@($script:TaC9LiveManifest | Where-Object { [int]$_.Card -eq $CardOrder -and [bool]$_.Reversible })
    if($probes.Count -eq 0){[System.Windows.Forms.MessageBox]::Show('This card has no individually reversible first-seen settings.','TaC9 Live Settings','OK','Information')|Out-Null;return}
    $baseline=Initialize-TaC9LiveBaseline
    $warning=[string]$baseline.Warning
    $answer=[System.Windows.Forms.MessageBox]::Show("Restore the tracked settings in this card to the immutable first-seen baseline?`r`n`r`n$warning`r`n`r`nOnly this card's reversible settings are restored. Package removals, cleanup, repairs, and other one-shot actions are not undone.",'Restore First-Seen Card Settings',[System.Windows.Forms.MessageBoxButtons]::YesNo,[System.Windows.Forms.MessageBoxIcon]::Warning)
    if($answer -ne [System.Windows.Forms.DialogResult]::Yes){return}
    $ok=0;$failed=0
    foreach($probe in $probes){$r=Invoke-TaC9LiveProbeRestore $probe;if($r.Success){$ok++}else{$failed++}}
    Clear-TaC9LiveStateCache
    [System.Windows.Forms.MessageBox]::Show("Card restore finished.`r`n`r`nRestored: $ok`r`nWarnings/failures: $failed`r`n`r`nReopen or refresh the page to verify live state.",'TaC9 Live Settings','OK',$(if($failed){'Warning'}else{'Information'}))|Out-Null
}

function Get-TaC9LiveStateColor {
    param([string]$State)
    switch($State){
        'Applied' { return [System.Drawing.Color]::FromArgb(0,174,255) }
        'Mixed' { return [System.Drawing.Color]::FromArgb(255,202,28) }
        'NotApplied' { return [System.Drawing.Color]::FromArgb(88,104,124) }
        'Action' { return [System.Drawing.Color]::FromArgb(255,202,28) }
        default { return [System.Drawing.Color]::FromArgb(180,90,90) }
    }
}

function Update-TaC9LiveCardControl {
    param([System.Windows.Forms.Control]$Control,[int]$CardOrder,[System.Windows.Forms.Label]$DetailLabel)
    $cardState=Get-TaC9LiveCardState -CardOrder $CardOrder
    $state=[string]$cardState.State
    $Control.Text=switch($state){'Applied'{'ON - APPLIED'}'NotApplied'{'OFF - NOT APPLIED'}'Mixed'{'MIXED - REVIEW'}'Action'{'ACTION - ON DEMAND'}default{'STATUS UNAVAILABLE'}}
    $stateColor=Get-TaC9LiveStateColor $state
    $Control.BackColor=$stateColor
    $Control.ForeColor=if($state -eq 'Applied'){$script:TaC9Text}else{[System.Drawing.Color]::White}
    try{$Control.UseVisualStyleBackColor=$false;$Control.FlatAppearance.BorderColor=$stateColor;$Control.FlatAppearance.CheckedBackColor=$stateColor;$Control.FlatAppearance.MouseOverBackColor=$stateColor}catch{}
    try{$Control.Checked=($state -eq 'Applied');$Control.CheckState=if($state -eq 'Mixed'){[System.Windows.Forms.CheckState]::Indeterminate}elseif($state -eq 'Applied'){[System.Windows.Forms.CheckState]::Checked}else{[System.Windows.Forms.CheckState]::Unchecked}}catch{}
    if($DetailLabel){$DetailLabel.Text='LIVE: '+[string]$cardState.Summary}
    return $cardState
}

function Show-TaC9LiveCardDetails {
    param([int]$CardOrder)
    Initialize-TaC9LiveManifest
    $item=Get-TaC9LiveCardDefinition -CardOrder $CardOrder
    $titleText=if($item){[string]$item.Name}else{"Card $CardOrder"}
    $dialog=New-Object System.Windows.Forms.Form
    $dialog.Text='Live Settings - '+$titleText
    $dialog.StartPosition='CenterParent';$dialog.Size=Sz 1120 720;$dialog.MinimumSize=Sz 900 560
    $dialog.BackColor=[System.Drawing.Color]::FromArgb(3,7,16);$dialog.ForeColor=$script:TaC9Text
    try{$dialog.Icon=$form.Icon}catch{}

    $heading=New-Object System.Windows.Forms.Label
    $heading.Text=$titleText+' - LIVE WINDOWS STATE';$heading.Font=FontT 15 ([System.Drawing.FontStyle]::Bold);$heading.ForeColor=$script:TaC9Yellow;$heading.Location=Pt 18 14;$heading.Size=Sz 800 32
    $dialog.Controls.Add($heading)
    $base=Initialize-TaC9LiveBaseline
    $baselineLabel=New-Object System.Windows.Forms.Label
    $baselineLabel.Text=('Baseline: '+[string]$base.BaselineKind+' | '+[string]$base.CapturedAt);$baselineLabel.Font=FontT 8.5;$baselineLabel.ForeColor=[System.Drawing.Color]::FromArgb(145,205,255);$baselineLabel.Location=Pt 20 48;$baselineLabel.Size=Sz 1040 22
    $dialog.Controls.Add($baselineLabel)

    $grid=New-Object System.Windows.Forms.DataGridView
    $grid.Location=Pt 18 82;$grid.Size=Sz 1066 510;$grid.Anchor='Top,Bottom,Left,Right';$grid.BackgroundColor=[System.Drawing.Color]::FromArgb(3,7,16);$grid.GridColor=[System.Drawing.Color]::FromArgb(35,60,86);$grid.ForeColor=[System.Drawing.Color]::White;$grid.DefaultCellStyle.BackColor=[System.Drawing.Color]::FromArgb(6,14,28);$grid.DefaultCellStyle.ForeColor=[System.Drawing.Color]::White;$grid.DefaultCellStyle.SelectionBackColor=[System.Drawing.Color]::FromArgb(12,72,122);$grid.ColumnHeadersDefaultCellStyle.BackColor=[System.Drawing.Color]::FromArgb(5,20,40);$grid.ColumnHeadersDefaultCellStyle.ForeColor=$script:TaC9Yellow;$grid.EnableHeadersVisualStyles=$false;$grid.ReadOnly=$true;$grid.AllowUserToAddRows=$false;$grid.AllowUserToDeleteRows=$false;$grid.RowHeadersVisible=$false;$grid.AutoSizeRowsMode='AllCells';$grid.MultiSelect=$false;$grid.SelectionMode='FullRowSelect'
    [void]$grid.Columns.Add('Setting','SETTING');[void]$grid.Columns.Add('Current','CURRENT');[void]$grid.Columns.Add('Target','TaC9 TARGET');[void]$grid.Columns.Add('State','STATE')
    $buttonColumn=New-Object System.Windows.Forms.DataGridViewButtonColumn;$buttonColumn.Name='Control';$buttonColumn.HeaderText='CONTROL';$buttonColumn.UseColumnTextForButtonValue=$false;[void]$grid.Columns.Add($buttonColumn)
    $grid.Columns['Setting'].Width=255;$grid.Columns['Current'].Width=230;$grid.Columns['Target'].Width=220;$grid.Columns['State'].Width=105;$grid.Columns['Control'].Width=125
    $grid.Columns['Setting'].DefaultCellStyle.WrapMode='True';$grid.Columns['Current'].DefaultCellStyle.WrapMode='True';$grid.Columns['Target'].DefaultCellStyle.WrapMode='True'
    $dialog.Controls.Add($grid)

    $refreshGrid={
        Clear-TaC9LiveStateCache;$grid.Rows.Clear()
        $state=Get-TaC9LiveCardState -CardOrder $CardOrder -NoCache
        if($state.State -eq 'Action'){
            $idx=$grid.Rows.Add('On-demand operation','Runs only when requested','No persistent On/Off target','ACTION','RUN CARD');$grid.Rows[$idx].Tag=$null
        }else{
            foreach($row in @($state.Probes)){
                $probe=$row.Probe;$snap=$row.Snapshot
                $buttonText=if($snap.State -eq 'Applied' -and $probe.Reversible){'RESTORE'}elseif($snap.CanApply){'APPLY'}else{'CARD ONLY'}
                $idx=$grid.Rows.Add([string]$probe.Name,[string]$snap.Current,[string]$snap.Target,[string]$snap.State,$buttonText)
                $grid.Rows[$idx].Tag=$probe
                $grid.Rows[$idx].Cells['State'].Style.ForeColor=Get-TaC9LiveStateColor ([string]$snap.State)
                if(-not [string]::IsNullOrWhiteSpace([string]$probe.Note)){$grid.Rows[$idx].Cells['Setting'].ToolTipText=[string]$probe.Note}
                $grid.Rows[$idx].Cells['Current'].ToolTipText=[string]$snap.Detail
            }
        }
    }.GetNewClosure()

    $grid.Add_CellContentClick({param($sender,$e)if($e.RowIndex -lt 0 -or $e.ColumnIndex -ne $grid.Columns['Control'].Index){return};$row=$grid.Rows[$e.RowIndex];$probe=$row.Tag;if(-not $probe){$it=Get-TaC9LiveCardDefinition -CardOrder $CardOrder;if($it){Invoke-TaC9ApplyTweaksByItems -SelectedItems @($it) -RunLabel ('Solo: '+[string]$it.Name) -ConfirmTitle ('Run '+[string]$it.Name)};return};$snap=Get-TaC9LiveProbeSnapshot $probe -NoCache;$result=if($snap.State -eq 'Applied' -and $probe.Reversible){Invoke-TaC9LiveProbeRestore $probe}elseif($snap.CanApply){Invoke-TaC9LiveProbeApply $probe}else{$null};if($result -and -not $result.Success){[System.Windows.Forms.MessageBox]::Show([string]$result.Message,'TaC9 Live Setting','OK','Warning')|Out-Null};& $refreshGrid}.GetNewClosure())

    $refresh=New-Object System.Windows.Forms.Button;$refresh.Text='REFRESH LIVE STATE';$refresh.Font=FontT 9.2 ([System.Drawing.FontStyle]::Bold);$refresh.Size=Sz 205 42;$refresh.Location=Pt 18 610;$refresh.Anchor='Bottom,Left';$refresh.BackColor=[System.Drawing.Color]::FromArgb(3,5,9);$refresh.ForeColor=$script:TaC9Yellow;$refresh.FlatStyle='Flat';$refresh.FlatAppearance.BorderColor=[System.Drawing.Color]::FromArgb(0,174,255);$refresh.Add_Click({& $refreshGrid}.GetNewClosure());$dialog.Controls.Add($refresh)
    $applyCard=New-Object System.Windows.Forms.Button;$applyCard.Text='APPLY WHOLE CARD';$applyCard.Font=FontT 9.2 ([System.Drawing.FontStyle]::Bold);$applyCard.Size=Sz 205 42;$applyCard.Location=Pt 234 610;$applyCard.Anchor='Bottom,Left';$applyCard.BackColor=[System.Drawing.Color]::FromArgb(3,5,9);$applyCard.ForeColor=$script:TaC9Yellow;$applyCard.FlatStyle='Flat';$applyCard.FlatAppearance.BorderColor=$script:TaC9Yellow;$applyCard.Add_Click({$it=Get-TaC9LiveCardDefinition -CardOrder $CardOrder;if($it){Invoke-TaC9ApplyTweaksByItems -SelectedItems @($it) -RunLabel ('Solo: '+[string]$it.Name) -ConfirmTitle ('Run '+[string]$it.Name)}}.GetNewClosure());$dialog.Controls.Add($applyCard)
    $restoreCard=New-Object System.Windows.Forms.Button;$restoreCard.Text='RESTORE FIRST-SEEN';$restoreCard.Font=FontT 9.2 ([System.Drawing.FontStyle]::Bold);$restoreCard.Size=Sz 220 42;$restoreCard.Location=Pt 450 610;$restoreCard.Anchor='Bottom,Left';$restoreCard.BackColor=[System.Drawing.Color]::FromArgb(3,5,9);$restoreCard.ForeColor=[System.Drawing.Color]::FromArgb(84,194,255);$restoreCard.FlatStyle='Flat';$restoreCard.FlatAppearance.BorderColor=[System.Drawing.Color]::FromArgb(0,174,255);$restoreCard.Enabled=(-not(Test-TaC9LiveActionCard $CardOrder));$restoreCard.Add_Click({Invoke-TaC9RestoreLiveCardBaseline -CardOrder $CardOrder;& $refreshGrid}.GetNewClosure());$dialog.Controls.Add($restoreCard)
    $close=New-Object System.Windows.Forms.Button;$close.Text='CLOSE';$close.Font=FontT 9.2 ([System.Drawing.FontStyle]::Bold);$close.Size=Sz 150 42;$close.Location=Pt 934 610;$close.Anchor='Bottom,Right';$close.BackColor=[System.Drawing.Color]::FromArgb(3,5,9);$close.ForeColor=$script:TaC9Yellow;$close.FlatStyle='Flat';$close.FlatAppearance.BorderColor=$script:TaC9Yellow;$close.Add_Click({$dialog.Close()});$dialog.Controls.Add($close)
    & $refreshGrid
    [void]$dialog.ShowDialog($form)
}

function Get-TaC9AdvancedRegistryLiveChoice {
    param([object]$Tweak)
    $id=[string]$Tweak.Id;$value='DEFAULT';$detail='Live Windows state'
    try {
        switch($id){
            'CSRSS_PRIORITY'{$r=Get-TaC9LiveRegistryRaw 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Image File Execution Options\csrss.exe\PerfOptions' 'CpuPriorityClass';$value=if($r.Exists){[string]$r.Value}else{'DEFAULT'}}
            'TSC_SYNC_POLICY'{$m=Get-TaC9LiveBcdMap;$value=if($m.ContainsKey('tscsyncpolicy')){[string]$m['tscsyncpolicy']}else{'DEFAULT'}}
            'DISABLE_INTERRUPT_STEERING'{$r=Get-TaC9LiveRegistryRaw 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\kernel' 'InterruptSteeringDisabled';$value=if($r.Exists){[string]$r.Value}else{'DEFAULT'}}
            'THREADED_DPC'{$r=Get-TaC9LiveRegistryRaw 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\kernel' 'ThreadDpcEnable';$value=if($r.Exists){[string]$r.Value}else{'DEFAULT'}}
            'IO_LATENCY_CAP'{$r=Get-TaC9LiveRegistryRaw 'HKLM:\SYSTEM\CurrentControlSet\Services\storport\Parameters' 'IoLatencyCap';$value=if($r.Exists){[string]$r.Value}else{'DEFAULT'}}
            'IO_PAGE_LOCK_LIMIT'{$r=Get-TaC9LiveRegistryRaw 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Memory Management' 'IOPageLockLimit';$value=if($r.Exists){[string]$r.Value}else{'DEFAULT'}}
            'QUEUED_PRESENT_LIMIT'{$r=Get-TaC9LiveRegistryRaw 'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers' 'QueuedPresentLimit';$value=if($r.Exists){[string]$r.Value}else{'DEFAULT'}}
            'CORE_ISOLATION_MEMORY_INTEGRITY'{
                $vals=@(
                    (Get-TaC9LiveRegistryRaw 'HKLM:\SYSTEM\CurrentControlSet\Control\DeviceGuard' 'EnableVirtualizationBasedSecurity')
                    (Get-TaC9LiveRegistryRaw 'HKLM:\SYSTEM\CurrentControlSet\Control\DeviceGuard\Scenarios\HypervisorEnforcedCodeIntegrity' 'Enabled')
                    (Get-TaC9LiveRegistryRaw 'HKLM:\SYSTEM\CurrentControlSet\Control\CI\Config' 'VulnerableDriverBlocklistEnable')
                );$ones=@($vals|Where-Object{$_.Exists -and [int64]$_.Value -eq 1}).Count;$zeros=@($vals|Where-Object{$_.Exists -and [int64]$_.Value -eq 0}).Count
                $missing=$vals.Count-$ones-$zeros
                if($missing -eq $vals.Count){$value='DEFAULT'}elseif($ones -eq $vals.Count){$value='ON'}elseif($zeros -eq $vals.Count){$value='OFF'}else{$value='MIXED';$detail="$ones on / $zeros off / $missing not configured"}
            }
        }
        $option=@($Tweak.Options|Where-Object{[string]$_.Value -ieq $value}|Select-Object -First 1)
        $label=if($option){[string]$option[0].Label}elseif($value -eq 'MIXED'){'Mixed / Custom'}else{'Custom ('+$value+')'}
        return [PSCustomObject]@{Available=$true;Value=$value;Label=$label;Detail=$detail}
    }catch{return [PSCustomObject]@{Available=$false;Value='';Label='Unavailable';Detail=$_.Exception.Message}}
}

function Get-TaC9LivePersonalSummary {
    Initialize-TaC9LiveManifest
    # Personal Settings uses the supported IPv4 preference card instead of the
    # destructive full-IPv6 card. Card 29 supersedes card 14's request to leave
    # the DisableNotificationCenter policy unconfigured.
    $orders=@(2,4,7,13,14,15,16,22,23,24,25,26,29,30)
    $applied=0;$mixed=0;$off=0;$unavailable=0
    foreach($order in $orders){
        $probes=@($script:TaC9LiveManifest | Where-Object {
            [int]$_.Card -eq $order -and -not (
                $order -eq 14 -and [string]$_.Type -eq 'RegistryAbsent' -and [string]$_.ValueName -eq 'DisableNotificationCenter'
            )
        })
        $yes=0;$no=0;$partial=0;$unknown=0
        foreach($probe in $probes){
            $snap=Get-TaC9LiveProbeSnapshot -Probe $probe
            switch([string]$snap.State){'Applied'{$yes++}'NotApplied'{$no++}'Mixed'{$partial++}default{$unknown++}}
        }
        $known=$yes+$no+$partial
        $state=if($known -eq 0){'Unavailable'}elseif($yes -eq $known -and $partial -eq 0){'Applied'}elseif($no -eq $known -and $partial -eq 0){'NotApplied'}else{'Mixed'}
        switch($state){'Applied'{$applied++}'Mixed'{$mixed++}'NotApplied'{$off++}default{$unavailable++}}
    }
    return [PSCustomObject]@{Applied=$applied;Mixed=$mixed;NotApplied=$off;Unavailable=$unavailable;Total=$orders.Count;Text=("LIVE PROFILE: $applied applied | $mixed mixed | $off not applied | $unavailable unavailable")}
}

function Show-TaC9LiveProfileOverview {
    $dialog=New-Object System.Windows.Forms.Form
    $dialog.Text='TaC-_-9s Live Windows Settings'
    $dialog.StartPosition='CenterParent'
    $dialog.Size=Sz 1020 700
    $dialog.MinimumSize=Sz 840 560
    $dialog.BackColor=[System.Drawing.Color]::FromArgb(3,7,16)
    $dialog.ForeColor=$script:TaC9Text
    try{$dialog.Icon=$form.Icon}catch{}

    $heading=New-Object System.Windows.Forms.Label
    $heading.Text='LIVE WINDOWS SETTINGS OVERVIEW'
    $heading.Font=FontT 15 ([System.Drawing.FontStyle]::Bold)
    $heading.ForeColor=$script:TaC9Yellow
    $heading.Location=Pt 18 14
    $heading.Size=Sz 760 32
    $dialog.Controls.Add($heading)

    $baseline=Initialize-TaC9LiveBaseline
    $baselineLabel=New-Object System.Windows.Forms.Label
    $baselineLabel.Text=('Restore baseline: '+[string]$baseline.BaselineKind+' | '+[string]$baseline.Warning)
    $baselineLabel.Font=FontT 8.4
    $baselineLabel.ForeColor=[System.Drawing.Color]::FromArgb(145,205,255)
    $baselineLabel.Location=Pt 20 48
    $baselineLabel.Size=Sz 960 42
    $dialog.Controls.Add($baselineLabel)

    $grid=New-Object System.Windows.Forms.DataGridView
    $grid.Location=Pt 18 96
    $grid.Size=Sz 968 500
    $grid.Anchor='Top,Bottom,Left,Right'
    $grid.BackgroundColor=[System.Drawing.Color]::FromArgb(3,7,16)
    $grid.GridColor=[System.Drawing.Color]::FromArgb(35,60,86)
    $grid.ForeColor=[System.Drawing.Color]::White
    $grid.DefaultCellStyle.BackColor=[System.Drawing.Color]::FromArgb(6,14,28)
    $grid.DefaultCellStyle.ForeColor=[System.Drawing.Color]::White
    $grid.DefaultCellStyle.SelectionBackColor=[System.Drawing.Color]::FromArgb(12,72,122)
    $grid.ColumnHeadersDefaultCellStyle.BackColor=[System.Drawing.Color]::FromArgb(5,20,40)
    $grid.ColumnHeadersDefaultCellStyle.ForeColor=$script:TaC9Yellow
    $grid.EnableHeadersVisualStyles=$false
    $grid.ReadOnly=$true
    $grid.AllowUserToAddRows=$false
    $grid.AllowUserToDeleteRows=$false
    $grid.RowHeadersVisible=$false
    $grid.MultiSelect=$false
    $grid.SelectionMode='FullRowSelect'
    [void]$grid.Columns.Add('Order','#')
    [void]$grid.Columns.Add('Card','CARD')
    [void]$grid.Columns.Add('State','LIVE STATE')
    [void]$grid.Columns.Add('Summary','TRACKED SETTINGS')
    $openColumn=New-Object System.Windows.Forms.DataGridViewButtonColumn
    $openColumn.Name='Open'
    $openColumn.HeaderText='DETAILS'
    $openColumn.Text='OPEN'
    $openColumn.UseColumnTextForButtonValue=$true
    [void]$grid.Columns.Add($openColumn)
    $grid.Columns['Order'].Width=50
    $grid.Columns['Card'].Width=285
    $grid.Columns['State'].Width=125
    $grid.Columns['Summary'].AutoSizeMode='Fill'
    $grid.Columns['Open'].Width=105
    $dialog.Controls.Add($grid)

    $refreshGrid={
        try{$dialog.Cursor=[System.Windows.Forms.Cursors]::WaitCursor}catch{}
        Clear-TaC9LiveStateCache
        $grid.Rows.Clear()
        $grid.SuspendLayout()
        try {
            foreach($order in Get-TaC9LivePersistentCardOrders){
                try {
                    $item=Get-TaC9LiveCardDefinition -CardOrder ([int]$order)
                    if(-not $item){continue}
                    $liveState=Get-TaC9LiveCardState -CardOrder ([int]$order) -NoCache
                    $rowIndex=$grid.Rows.Add([int]$order,[string]$item.Name,[string]$liveState.State,[string]$liveState.Summary,'OPEN')
                    $grid.Rows[$rowIndex].Tag=[int]$order
                    $grid.Rows[$rowIndex].Cells['State'].Style.ForeColor=Get-TaC9LiveStateColor ([string]$liveState.State)
                } catch {
                    $rowIndex=$grid.Rows.Add([int]$order,('Card ' + [int]$order),'Unavailable',('Read error: ' + $_.Exception.Message),'OPEN')
                    $grid.Rows[$rowIndex].Tag=[int]$order
                    $grid.Rows[$rowIndex].Cells['State'].Style.ForeColor=Get-TaC9LiveStateColor 'Unavailable'
                    Write-TaC9LiveAudit ('Overview card ' + [int]$order + ' failed: ' + $_.Exception.Message)
                }
            }
            if ($grid.Rows.Count -eq 0) {
                [void]$grid.Rows.Add('', 'No persistent cards were discovered', 'Unavailable', 'Open Logs for the live-state audit.', '')
            }
        } finally {
            $grid.ResumeLayout()
        }
        try{$dialog.Cursor=[System.Windows.Forms.Cursors]::Default}catch{}
    }.GetNewClosure()

    $grid.Add_CellContentClick({
        param($sender,$e)
        if($e.RowIndex -lt 0 -or $e.ColumnIndex -ne $grid.Columns['Open'].Index){return}
        Show-TaC9LiveCardDetails -CardOrder ([int]$grid.Rows[$e.RowIndex].Tag)
        & $refreshGrid
    }.GetNewClosure())

    $refresh=New-Object System.Windows.Forms.Button
    $refresh.Text='REFRESH LIVE STATE'
    $refresh.Font=FontT 9.2 ([System.Drawing.FontStyle]::Bold)
    $refresh.Size=Sz 210 42
    $refresh.Location=Pt 18 612
    $refresh.Anchor='Bottom,Left'
    $refresh.BackColor=[System.Drawing.Color]::FromArgb(3,5,9)
    $refresh.ForeColor=[System.Drawing.Color]::FromArgb(120,215,255)
    $refresh.FlatStyle='Flat'
    $refresh.FlatAppearance.BorderColor=[System.Drawing.Color]::FromArgb(0,174,255)
    $refresh.Add_Click({& $refreshGrid}.GetNewClosure())
    $dialog.Controls.Add($refresh)

    $close=New-Object System.Windows.Forms.Button
    $close.Text='CLOSE'
    $close.Font=FontT 9.2 ([System.Drawing.FontStyle]::Bold)
    $close.Size=Sz 150 42
    $close.Location=Pt 836 612
    $close.Anchor='Bottom,Right'
    $close.BackColor=[System.Drawing.Color]::FromArgb(3,5,9)
    $close.ForeColor=$script:TaC9Yellow
    $close.FlatStyle='Flat'
    $close.FlatAppearance.BorderColor=$script:TaC9Yellow
    $close.Add_Click({$dialog.Close()})
    $dialog.Controls.Add($close)

    & $refreshGrid
    [void]$dialog.ShowDialog($form)
}

$script:Items = @(
    [PSCustomObject]@{Order=1; Category="Gaming"; Name="Gaming Optimizations"; Script="01_Gaming_Optimizations.ps1"; Desc="Improves Windows gaming responsiveness while keeping Xbox app and Microsoft Store support intact.`nApplies Game Mode/GameDVR cleanup, MMCSS game-priority values, USB selective suspend off, mouse/keyboard responsiveness, power/sleep behavior, Restart Manager, and Store health commands. Best first pass after fresh Windows."},
    [PSCustomObject]@{Order=2; Category="Telemetry"; Name="Disable Telemetry"; Script="02_Disable_Telemetry.ps1"; Desc="Reduces background data collection and noisy scheduled tasks that can wake the system or add CPU/disk/network activity.`nTargets telemetry services, scheduled tasks, and privacy registry values without intentionally ripping out Xbox/Store dependencies needed for gaming installs."},    [PSCustomObject]@{Order=3; Category="Defender"; Name="Defender Safe Scan CPU / Idle Only"; Script="03_Defender_Scan_CPU.ps1"; Desc="Safe Defender scan tweak. Keeps Defender and Windows Security usable. Does not disable real-time protection, Defender services, scheduled tasks, or policy keys. Only requests lighter scheduled scanning behavior: lower CPU, idle-only scheduled scans, and no missed-scan catch-up."},
    [PSCustomObject]@{Order=4; Category="Latency"; Name="Disable FSO + Latency Registry Edits"; Script="04_Latency_FSO_MPO_BCD.ps1"; Desc="Latency and frame-time consistency pack for fullscreen/borderless gaming.`nApplies GameConfigStore Fullscreen Optimization behavior, disables MPO overlay path, adjusts MMCSS/priorities, mouse responsiveness, prefetch/content-delivery noise, TDR, and selected BCDEdit timer values. Reboot required."},
    [PSCustomObject]@{Order=5; Category="Network"; Name="Network Tweaks"; Script="05_Network_Tweaks.ps1"; Desc="Applies connection-preserving Windows TCP defaults without interrupting the active network.`nKeeps DHCP leases, DNS, IP/Winsock, adapters, routes, VPNs, firewall, SMB, and weak-host settings untouched. It enables normal receive-window autotuning and RSS only; use the separately warned Full Network Reset card for deliberate repair."},
    [PSCustomObject]@{Order=6; Category="Cleanup"; Name="Full System Cleanup"; Script="06_Full_System_Cleanup.ps1"; Desc="Cleans temp/cache clutter that can waste space or cause stutters after updates and driver installs.`nTargets user temp, Windows temp, Prefetch entries, update cache files, Delivery Optimization cache files, WER reports, NVIDIA/AMD/DirectX shader caches, browser caches, Microsoft Store cache, and recycle bin. Preserves System Restore points / VSS shadow copies and does not start or enable Windows Update services. Store reset is silent on purpose: no Microsoft Store popup, no wsreset hang."},
    [PSCustomObject]@{Order=7; Category="Power"; Name="TaC-_-9 Power Plan V2"; Script="07_Power_Plan_CPU_Responsiveness.ps1"; Desc="Installs or updates TaC-_-9 Power Plan V2 and activates it for gaming.`nKeeps CPU minimum at 5% and maximum at 100%. Sets the plugged-in idle promote threshold to 60% and demote threshold to 40%, allowing deeper CPU idle states when supported. Updates an existing TaC9 plan without creating a duplicate."},
    [PSCustomObject]@{Order=38; Category="Power"; Name="TaC-_-9 Power Plan (Original)"; Script="38_Power_Plan_Original.ps1"; SoloOnly=$true; DefaultSelected=$false; Desc="Applies the original TaC9 power plan as its own saved Windows plan. Uses the original plugged-in idle promote and demote thresholds of 100% / 100%, with CPU minimum 5% and maximum 100%.`nV2 remains saved separately. Apply this card on its own to switch to the original plan; apply Power Plan V2 to switch back."},
    [PSCustomObject]@{Order=8; Category="Graphics"; Name="Graphics / GPU Scheduling"; Script="08_Graphics_GPU_Scheduling.ps1"; Desc="Applies Windows graphics-layer tweaks for smoother gaming and driver behavior.`nEnables HAGS, adjusts TDR delays, keeps Game Mode on, disables GameDVR capture policy, applies DpiMapIommuContiguous, and keeps MPO disabled to match the latency profile. Reboot required."},
    [PSCustomObject]@{Order=9; Category="Input"; Name="Input / USB / Controller Latency"; Script="09_Input_USB_Controller_Latency.ps1"; Desc="Reduces mouse, keyboard, controller, and USB power-saving delay without disabling devices.`nSets classic no-accel mouse values, fast keyboard repeat, disables USB selective suspend in the active power plan, and clears common HID/USB enhanced power-management flags. Replug or reboot after running."},
    [PSCustomObject]@{Order=10; Category="Storage"; Name="Storage / NVMe Game Loads"; Script="10_Storage_NVMe_Game_Loads.ps1"; Desc="Improves SSD/NVMe maintenance and game-load behavior without breaking Windows services.`nKeeps TRIM enabled, disables last-access timestamp overhead, enables long paths, confirms prefetch settings, and requests a safe ReTrim/Optimize pass for fixed drives."},
    [PSCustomObject]@{Order=12; Category="Visual"; Name="Background Noise Reduction"; Script="12_Visual_Background_Noise_Reduction.ps1"; Desc="Reduces Windows suggestions, ads, sync-provider notifications, and Widgets/news noise while keeping normal Windows 11 use intact.`nDoes not change Performance Options and does not touch Startup Apps entries."},
    [PSCustomObject]@{Order=13; Category="Windows Settings Performance"; Name="Custom Performance Visual Effects"; Script="13_Adjust_For_Best_Performance.ps1"; Desc="Applies a reversible Custom profile in Windows Performance Options with no policy lock.`nTurns off visual effects except Smooth edges of screen fonts, Show shadows under mouse pointer, and Show shadows under windows. The Performance Options window should show Custom, not a locked Best Performance profile."},    [PSCustomObject]@{Order=14; Category="Windows Settings Performance"; Name="Disable Notifications"; Script="14_Disable_Notifications.ps1"; Desc="Safe soft method for disabling Windows notifications.`nUses registry/user settings and per-app sender disable, but does not hard-disable Windows notification services. This keeps notification features reversible and avoids making the toggle unusable."},
    [PSCustomObject]@{Order=15; Category="Windows Settings Performance"; Name="Disable Resume"; Script="15_Disable_Resume.ps1"; Desc="Turns off Windows 11 Apps > Resume while keeping the Settings toggle controllable.`nRemoves CrossDeviceResume policy values that can cause the managed-by-organization banner, then disables current-user Resume/per-app Resume flags. Reboot once if Settings cached the old banner."},
    [PSCustomObject]@{Order=16; Category="Windows Settings Performance"; Name="Disable Xbox Game Bar"; Script="16_Disable_Xbox_Game_Bar.ps1"; Desc="Disables the Xbox Game Bar overlay/capture hooks without removing Xbox app, Store, or Gaming Services.`nTurns off GameDVR/App Capture policies, Game Bar startup panel, and overlay hotpath settings. Game Mode remains enabled for gaming performance."},
    [PSCustomObject]@{Order=17; Category="Windows Image Repair"; Name="DISM + SFC Full Repair"; Script="17_Dism_And_SFC_Full_Repair_SOLO.ps1"; SoloOnly=$true; Desc="Recommended one-click Windows repair. Runs DISM ScanHealth and RestoreHealth first, then automatically runs SFC /scannow with live percentages reported by Windows.`nNo close or restart prompt appears between phases. After both finish, TaC9 reports whether the component store was clean, corruption was repaired, repair failed, system files were clean, files were repaired, or violations remain."},
    [PSCustomObject]@{Order=18; Category="Windows Image Repair"; Name="DISM RestoreHealth"; Script="18_Dism_RestoreHealth_SOLO.ps1"; SoloOnly=$true; Desc="Repairs the Windows image/component store using DISM /Online /Cleanup-Image /RestoreHealth.`nTaC9 displays the live 0.0-100.0 percentage reported by Windows and records whether the image was clean, repaired, or could not be repaired. Leave it running until TaC9 reports the final result."},
    [PSCustomObject]@{Order=19; Category="Windows Image Repair"; Name="SFC Scannow"; Script="19_SFC_Scannow_SOLO.ps1"; SoloOnly=$true; Desc="Runs sfc /scannow to verify and repair protected Windows system files after the Windows image is healthy.`nTaC9 displays the live 0-100% verification percentage reported by Windows and records whether files were clean, repaired, or still damaged. Best order is DISM RestoreHealth first, then SFC Scannow."},
    [PSCustomObject]@{Order=31; Category="Windows Image Repair"; Name="Xanatos WuMgr + Windows Update Repair"; Script="31_Windows_Update_Reset_SOLO.ps1"; SoloOnly=$true; Desc="Repairs the retained Windows servicing components used by Xanatos WuMgr without enabling automatic Windows Update or exposing the Windows Update Settings page.`nRemoves only API/server blockers and WuMgr service locks, restores compatible service startup modes, and verifies the Windows Update Agent COM interface."},
    [PSCustomObject]@{Order=32; Category="Windows Image Repair"; Name="Microsoft Store Repair"; Script="32_Microsoft_Store_Repair_SOLO.ps1"; SoloOnly=$true; Desc="Repairs Microsoft Store, Store Purchase support, App Installer, and Store cache without removing user apps.`nUse when the Store will not open, app installs fail, or Store/Xbox dependencies are acting broken."},
    [PSCustomObject]@{Order=33; Category="Windows Image Repair"; Name="Xbox App Repair"; Script="33_Xbox_App_Repair_SOLO.ps1"; SoloOnly=$true; Desc="Repairs Xbox app, Gaming Services, Xbox identity packages, Game Bar dependencies, and related services.`nUse when Xbox app, Game Pass, Gaming Services, or Xbox sign-in will not work after Windows changes."},
    [PSCustomObject]@{Order=34; Category="Network Repair / Reset"; Name="Network Repair - Dual-PC / VPN Safe"; Script="34_Network_DualPC_VPN_Safe_Repair_SOLO.ps1"; SoloOnly=$true; Desc="Safely refreshes DNS and ARP cache only. This does not reset Winsock, TCP/IP, firewall rules, proxy, VPN adapters, IP leases, or static network settings.`nBest choice for dual-PC streaming, VPN users, OBS NDI/Teleport, VBAN, Voicemeeter network audio, LAN sharing, and users who only need a light connection refresh."},
    [PSCustomObject]@{Order=37; Category="Network Repair / Reset"; Name="Network Reset - Full Repair"; Script="37_Network_Full_Reset_SOLO.ps1"; SoloOnly=$true; Desc="Stronger network repair for broken internet, launchers, party chat, downloads, or corrupted network stack behavior.`nWarns first because it can affect VPN/static IP/custom DNS/remote sessions. TaC9 intentionally skips firewall reset so OBS, Discord, games, Steam, and NDI allow rules are preserved. Restart required."},
    [PSCustomObject]@{Order=35; Category="Windows Image Repair"; Name="Visual C++ Runtime Installer"; Script="35_Visual_Cpp_Runtime_Installer_SOLO.ps1"; SoloOnly=$true; Desc="Installs or repairs the Microsoft Visual C++ x64 and x86 runtimes used by many games and launchers.`nUse when a game says VCRUNTIME, MSVCP, or VC++ DLL files are missing."},
    [PSCustomObject]@{Order=36; Category="Windows Image Repair"; Name="DirectX Runtime Installer"; Script="36_DirectX_Runtime_Installer_SOLO.ps1"; SoloOnly=$true; Desc="Installs the DirectX End-User Runtime files used by many older games and game launchers.`nUse when a game reports missing DirectX, d3dx, XAudio, XInput, or legacy runtime files."},
    [PSCustomObject]@{Order=22; Category="Privacy"; Name="Privacy: Activity / Location / Consumer Features"; Script="22_Privacy_Activity_Location_ConsumerFeatures.ps1"; DefaultSelected=$false; Desc="User-safe advanced privacy pack. Disables Activity History upload/feed, Microsoft consumer app suggestions, location tracking/maps auto-update, advertising/personalization telemetry, PowerShell telemetry, DiagTrack/WER telemetry, and sample auto-submit where Windows allows it.`nNot included in Apply All 3 Sets by default; use when the user wants a stronger privacy profile."},
    [PSCustomObject]@{Order=23; Category="Debloat / AI"; Name="Remove Widgets / Copilot / Windows AI"; Script="23_Widgets_Copilot_Windows_AI_Remove.ps1"; DefaultSelected=$false; Desc="Removes Widgets/Web Experience, Copilot/Office Hub/Windows AI packages where present, hides the AI settings page, disables Notepad AI features, turns off Windows Copilot policy, disables WSAIFabricSvc, and disables Recall if that optional feature exists.`nAdvanced debloat card; Store/Xbox runtimes are not targeted."},
    [PSCustomObject]@{Order=24; Category="Browser"; Name="Microsoft Edge Debloat"; Script="24_Microsoft_Edge_Debloat.ps1"; DefaultSelected=$false; Desc="Applies Edge policies to reduce recommendations, shopping assistant, rewards, first-run prompts, diagnostics, alternate error pages, collections, web widget, and desktop shortcut spam.`nDoes not uninstall Edge or WebView2."},
    [PSCustomObject]@{Order=25; Category="File Explorer"; Name="Explorer Auto Discovery / Home / Gallery Cleanup"; Script="25_File_Explorer_Performance_Layout.ps1"; DefaultSelected=$false; Desc="Disables File Explorer automatic folder type discovery by resetting Bags/BagMRU and setting generic folder view. Also removes Home/Gallery namespace pin and opens Explorer to This PC.`nWarning: resets saved Explorer folder views/grouping."},
    [PSCustomObject]@{Order=26; Category="Network"; Name="Prefer IPv4 + Disable Teredo"; Script="26_Network_IPv4_Preferred_Teredo_Disable.ps1"; DefaultSelected=$false; Desc="Network advanced tweak for PCs where IPv6 is not configured well. Prefers IPv4 for dual-stack connections and disables Teredo tunneling without fully removing IPv6 adapter bindings.`nReboot recommended."},
    [PSCustomObject]@{Order=27; Category="Network"; Name="FULL Disable IPv6 - Caution"; Script="27_Network_FULL_Disable_IPv6_CAUTION.ps1"; DefaultSelected=$false; Desc="Advanced caution card. Fully disables IPv6 using DisabledComponents=255 and disables IPv6 adapter bindings. Can break some networks, VPNs, Xbox/Game Pass, LAN discovery, or ISP setups.`nOnly use when the user specifically asks for IPv6 fully off."},
    [PSCustomObject]@{Order=28; Category="System"; Name="Hibernation / Storage Sense / WPBT"; Script="28_System_Background_Apps_Hibernation_Storage_WPBT.ps1"; DefaultSelected=$false; Desc="Disables hibernation, Storage Sense auto-cleanup, and WPBT boot-time vendor app execution while preserving Microsoft Store background access.`nGood for lean desktops; not selected by default so laptop/custom workflows are not changed accidentally."},
    [PSCustomObject]@{Order=29; Category="Windows Settings Performance"; Name="Hard Disable Notification Center"; Script="29_Hard_Notification_Center_Disable.ps1"; DefaultSelected=$false; Desc="Harder notification-center disable than the regular soft notification card. Sets policy/user registry values for Notification Center and toast notifications.`nUse only when the user wants notifications fully off."},
    [PSCustomObject]@{Order=30; Category="Advanced / Caution"; Name="Disable RDP Unsigned File Warnings"; Script="30_RDP_Unsigned_File_Warnings_Disable_CAUTION.ps1"; DefaultSelected=$false; Desc="Advanced RDP tweak from the uploaded list. Disables unsigned RDP file warning prompts. This weakens a safety warning, so it is not selected by default and should only be used when the user understands the tradeoff."}
)
$script:CurrentCategory = "Gaming"

# ============================================================
# TaC9 Services Profile Section
# V73 Built from uploaded TaC9_Service_Profile.json. Disabled service startup types are applied except Defender/Windows Security. Missing services are skipped.
# ============================================================
$script:TaC9ServiceProfileB64 = [Convert]::ToBase64String([IO.File]::ReadAllBytes((Join-Path $PSScriptRoot '../settings/service-profile.json')))
function Test-TaC9BlockedAsusService {
    param([object]$ServiceItem)
    $n = ""; $d = ""
    try { $n = [string]$ServiceItem.Name } catch {}
    try { $d = [string]$ServiceItem.DisplayName } catch {}
    $combined = ($n + " " + $d)
    return ($combined -match '(?i)(asus|ascomsvc|asuscertservice|asusupdatecheck|armoury|armory|aura|lightingservice)')
}

function Get-TaC9BaseServiceName {
    param([string]$Name)
    return ([string]$Name -replace '_[0-9a-fA-F]+$','')
}
function Test-TaC9ProtectedDualPcStreamingService {
    param([object]$ServiceItem)
    $n = ""; $d = ""
    try { $n = [string]$ServiceItem.Name } catch {}
    try { $d = [string]$ServiceItem.DisplayName } catch {}
    $dualPcServicePattern = '^(fdPHost|FDResPub|SSDPSRV|upnphost|NlaSvc|netprofm|LanmanWorkstation|iphlpsvc|Dnscache|Dhcp)$'
    $dualPcDisplayPattern = '(?i)(Function Discovery Provider Host|Function Discovery Resource Publication|SSDP Discovery|UPnP Device Host|Network Location Awareness|Network List Service|^Workstation$|IP Helper|DNS Client|DHCP Client)'
    return (($n -match $dualPcServicePattern) -or ($d -match $dualPcDisplayPattern))
}

try {
    # PowerShell 5 can treat a JSON array as ONE Object[] item if wrapped directly in @(...).
    # Decode first, then pipe the decoded array through ForEach-Object so every service becomes its own row.
    $decodedTaC9Services = ([Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($script:TaC9ServiceProfileB64)) | ConvertFrom-Json)
    $script:TaC9UpdateProtectedServices = @('Appinfo','AppReadiness','AppXSvc','AudioEndpointBuilder','Audiosrv','BFE','BITS','BrokerInfrastructure','camsvc','cbdhsvc','CDPSvc','CDPUserSvc','CertPropSvc','ClipSVC','cloudidsvc','CoreMessagingRegistrar','CredentialEnrollmentManagerUserSvc','CryptSvc','DcomLaunch','Dhcp','Dnscache','DoSvc','DPS','EapHost','EventLog','EventSystem','FontCache','FontCache3.0.0.0','gpsvc','InstallService','iphlpsvc','KeyIso','KtmRm','LanmanServer','LanmanWorkstation','LicenseManager','LSM','MessagingService','MSDTC','msiserver','NaturalAuthentication','NcbService','NcdAutoSetup','netprofm','Netman','NgcCtnrSvc','NgcSvc','NlaSvc','nsi','OneSyncSvc','PimIndexMaintenanceSvc','PcaSvc','PhoneSvc','PlugPlay','Power','ProfSvc','RpcEptMapper','RpcSs','SamSs','SCardSvr','ScDeviceEnum','Schedule','SCPolicySvc','seclogon','SENS','SessionEnv','ShellHWDetection','StateRepository','StiSvc','SystemEventsBroker','TermService','TimeBrokerSvc','TokenBroker','TrustedInstaller','UmRdpService','UnistoreSvc','UserDataSvc','UserManager','UsoSvc','VaultSvc','W32Time','WaaSMedicSvc','WbioSrvc','Wcmsvc','WdiServiceHost','WdiSystemHost','WebClient','Wecsvc','WFDSConMgrSvc','WiaRpc','WinHttpAutoProxySvc','Winmgmt','WinRM','WlanSvc','wlidsvc','WMPNetworkSvc','WPDBusEnum','WpnService','WpnUserService','wuauserv')
    # TaC9 safety update: ASUS/Aura/Armoury services are intentionally removed from the Services category and Apply All flows.
    # These services can freeze/hang on some user PCs when forced on/off, so TaC9 skips them completely.
    # TaC9 safety update: ASUS/Aura/Armoury services are intentionally removed from the Services category and Apply All flows.
    # Dual-PC streaming/network discovery services are also removed from service controls so OBS/NDI/Teleport/VBAN/LAN sharing setups stay safe.
    # These services can freeze/hang or break stream-PC discovery when forced on/off, so TaC9 skips them completely.
    $script:TaC9ServiceProfile = @($decodedTaC9Services | Where-Object { ($script:TaC9UpdateProtectedServices -notcontains (Get-TaC9BaseServiceName ([string]$_.Name))) -and -not (Test-TaC9BlockedAsusService $_) -and -not (Test-TaC9ProtectedDualPcStreamingService $_) } | ForEach-Object { $_ })
} catch {
    $script:TaC9UpdateProtectedServices = @('Appinfo','AppReadiness','AppXSvc','AudioEndpointBuilder','Audiosrv','BFE','BITS','BrokerInfrastructure','camsvc','cbdhsvc','CDPSvc','CDPUserSvc','CertPropSvc','ClipSVC','cloudidsvc','CoreMessagingRegistrar','CredentialEnrollmentManagerUserSvc','CryptSvc','DcomLaunch','Dhcp','Dnscache','DoSvc','DPS','EapHost','EventLog','EventSystem','FontCache','FontCache3.0.0.0','gpsvc','InstallService','iphlpsvc','KeyIso','KtmRm','LanmanServer','LanmanWorkstation','LicenseManager','LSM','MessagingService','MSDTC','msiserver','NaturalAuthentication','NcbService','NcdAutoSetup','netprofm','Netman','NgcCtnrSvc','NgcSvc','NlaSvc','nsi','OneSyncSvc','PimIndexMaintenanceSvc','PcaSvc','PhoneSvc','PlugPlay','Power','ProfSvc','RpcEptMapper','RpcSs','SamSs','SCardSvr','ScDeviceEnum','Schedule','SCPolicySvc','seclogon','SENS','SessionEnv','ShellHWDetection','StateRepository','StiSvc','SystemEventsBroker','TermService','TimeBrokerSvc','TokenBroker','TrustedInstaller','UmRdpService','UnistoreSvc','UserDataSvc','UserManager','UsoSvc','VaultSvc','W32Time','WaaSMedicSvc','WbioSrvc','Wcmsvc','WdiServiceHost','WdiSystemHost','WebClient','Wecsvc','WFDSConMgrSvc','WiaRpc','WinHttpAutoProxySvc','Winmgmt','WinRM','WlanSvc','wlidsvc','WMPNetworkSvc','WPDBusEnum','WpnService','WpnUserService','wuauserv')
    $script:TaC9ServiceProfile = @()
}

$script:TaC9ServiceToggleStatePath = Join-Path $LogsDir "TaC9_Service_Toggle_State.json"
$script:TaC9ServiceToggleStates = @{}

function Get-TaC9ServiceKey {
    param([object]$ServiceItem)
    try { return [string]$ServiceItem.Name } catch { return "" }
}

function Initialize-TaC9ServiceToggleStates {
    try {
        if (Test-Path -LiteralPath $script:TaC9ServiceToggleStatePath) {
            $raw = Get-Content -LiteralPath $script:TaC9ServiceToggleStatePath -Raw -ErrorAction SilentlyContinue
            if (-not [string]::IsNullOrWhiteSpace($raw)) {
                $obj = $raw | ConvertFrom-Json -ErrorAction SilentlyContinue
                if ($obj) {
                    foreach ($p in $obj.PSObject.Properties) { $script:TaC9ServiceToggleStates[[string]$p.Name] = [bool]$p.Value }
                }
            }
        }
    } catch {}
    foreach ($svc in @($script:TaC9ServiceProfile)) {
        $k = Get-TaC9ServiceKey $svc
        if ($k -and -not $script:TaC9ServiceToggleStates.ContainsKey($k)) { $script:TaC9ServiceToggleStates[$k] = $true }
    }
    Save-TaC9ServiceToggleStates
}

function Save-TaC9ServiceToggleStates {
    try {
        $o = [ordered]@{}
        foreach ($svc in @($script:TaC9ServiceProfile)) {
            $k = Get-TaC9ServiceKey $svc
            if ($k) { $o[$k] = [bool]$script:TaC9ServiceToggleStates[$k] }
        }
        ($o | ConvertTo-Json) | Set-Content -LiteralPath $script:TaC9ServiceToggleStatePath -Encoding UTF8
    } catch {}
}

function Get-TaC9ServiceToggleState {
    param([string]$Name)
    if (-not $script:TaC9ServiceToggleStates.ContainsKey($Name)) { $script:TaC9ServiceToggleStates[$Name] = $true }
    return [bool]$script:TaC9ServiceToggleStates[$Name]
}

function Set-TaC9ServiceToggleState {
    param([string]$Name, [bool]$Value)
    $script:TaC9ServiceToggleStates[$Name] = $Value
    Save-TaC9ServiceToggleStates
}

function New-TaC9ServicesRunner {
    param(
        [object[]]$SelectedServices,
        [bool]$CreateRestorePoint,
        [string]$RunLabel,
        [string]$ProgressPath = ""
    )
    $SelectedServices = @($SelectedServices | Where-Object { ($script:TaC9UpdateProtectedServices -notcontains (Get-TaC9BaseServiceName ([string]$_.Name))) -and -not (Test-TaC9BlockedAsusService $_) -and -not (Test-TaC9ProtectedDualPcStreamingService $_) })
    if (-not $SelectedServices -or @($SelectedServices).Count -lt 1) { return $null }

    $safeName = (($RunLabel -replace '[^A-Za-z0-9_ -]', '') -replace '\s+', '_')
    if ([string]::IsNullOrWhiteSpace($safeName)) { $safeName = "Services" }
    $stamp = Get-Date -Format "yyyyMMdd_HHmmss"
    $runner = Join-Path $LogsDir ("TaC9_SERVICES_" + $safeName + "_" + $stamp + ".ps1")
    $runLog = Join-Path $LogsDir ("TaC9_SERVICES_" + $safeName + "_" + $stamp + ".log")
    if ([string]::IsNullOrWhiteSpace($ProgressPath)) {
        $ProgressPath = Join-Path $LogsDir ("TaC9_SERVICES_PROGRESS_" + $safeName + "_" + $stamp + ".txt")
    }
    $selectedJson = ($SelectedServices | Select-Object Name, DisplayName, State, StartMode | ConvertTo-Json -Depth 6 -Compress)
    $selectedB64 = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($selectedJson))
    $restoreLiteral = if ($CreateRestorePoint) { '$true' } else { '$false' }
    $logLiteral = ([string]$runLog).Replace("'", "''")
    $progressLiteral = ([string]$ProgressPath).Replace("'", "''")

    $cmd = @"
`$ErrorActionPreference = 'Continue'
Add-Type -AssemblyName System.Windows.Forms
`$LogPath = '$logLiteral'
`$ProgressPath = '$progressLiteral'

function Write-TaC9ServiceProgress {
    param([string]`$Line)
    try {
        if (-not [string]::IsNullOrWhiteSpace(`$ProgressPath)) {
            Add-Content -LiteralPath `$ProgressPath -Value `$Line -Encoding UTF8
        }
    } catch {}
}

try { Start-Transcript -Path `$LogPath -Append | Out-Null } catch {}
Write-Host 'TaC9 Services Profile starting...' -ForegroundColor Yellow
Write-Host 'Missing services are skipped automatically. Locked/protected Windows services are reported cleanly.' -ForegroundColor Cyan
`$CreateRestorePoint = $restoreLiteral
`$json = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String('$selectedB64'))
# PowerShell 5 ConvertFrom-Json can return a JSON array as one Object[] wrapper.
# Decode, then explicitly enumerate so each service is applied individually.
`$decodedProfile = (`$json | ConvertFrom-Json)
`$Profile = @(`$decodedProfile | ForEach-Object { `$_ })
`$total = [Math]::Max(1, @(`$Profile).Count)
Write-TaC9ServiceProgress ("STATE|0|{0}|Starting TaC9 Services Profile..." -f `$total)

function Find-TaC9ServiceMatch {
    param([string]`$WantedName)
    if ([string]::IsNullOrWhiteSpace(`$WantedName)) { return `$null }
    try {
        `$escaped = `$WantedName.Replace("'", "''")
        `$s = Get-CimInstance Win32_Service -Filter "Name='`$escaped'" -ErrorAction SilentlyContinue | Select-Object -First 1
        if (`$s) { return `$s }
    } catch {}
    # Per-user services have random suffixes on every Windows install, example: OneSyncSvc_7d7f7.
    # If the exact name does not exist, match by the base name and skip if still missing.
    if (`$WantedName -match '^(.*)_[0-9A-Fa-f]+$') {
        `$base = `$Matches[1]
        try {
            `$s = Get-CimInstance Win32_Service -ErrorAction SilentlyContinue | Where-Object { `$_.Name -like (`$base + '_*') } | Select-Object -First 1
            if (`$s) { return `$s }
        } catch {}
    }
    return `$null
}

function Invoke-TaC9ScConfigQuiet {
    param([string]`$ServiceName, [string]`$StartValue)
    try {
        `$output = & sc.exe config `$ServiceName start= `$StartValue 2>&1 | Out-String
        `$code = `$LASTEXITCODE
        if (`$code -eq 0 -and `$output -match 'SUCCESS') { return 'OK' }
        if (`$output -match 'OpenService FAILED 5|FAILED 5|Access is denied') { return 'LOCKED' }
        if (`$output -match 'FAILED 87|parameter is incorrect') { return 'UNSUPPORTED' }
        return 'FAILED'
    } catch {
        return 'FAILED'
    }
}

function Set-TaC9StartupTypeSafe {
    param([string]`$ServiceName, [string]`$StartMode)
    `$mode = ([string]`$StartMode).Trim()

    # V73 EXACT PROFILE MODE: Disabled startup types from the uploaded profile are applied.
    # This is reversible through services.msc/System Restore and does not use policy hard locks.
    # Defender / Windows Security services are never changed here.
    `$defenderPattern = '^(mpssvc|WinDefend|WdNisSvc|SecurityHealthService|wscsvc|Sense|webthreatdef.*)$'
    `$wifiPattern = '^(WlanSvc|WFDSConMgrSvc)$'
    if (`$ServiceName -match `$defenderPattern) {
        Write-Host "  SKIP: `$ServiceName is Defender/Windows Security protected." -ForegroundColor Yellow
        return 'SKIPPED_DEFENDER'
    }
    if (`$ServiceName -match `$wifiPattern) {
        Write-Host "  SKIP: `$ServiceName is Wi-Fi protected so wireless stays usable." -ForegroundColor Yellow
        return 'SKIPPED_WIFI'
    }

    try {
        switch -Regex (`$mode) {
            '^(Auto|Automatic)$' { Set-Service -Name `$ServiceName -StartupType Automatic -ErrorAction Stop; return 'OK' }
            '^Manual$' { Set-Service -Name `$ServiceName -StartupType Manual -ErrorAction Stop; return 'OK' }
            '^Disabled$' { Set-Service -Name `$ServiceName -StartupType Disabled -ErrorAction Stop; return 'OK' }
            default { Set-Service -Name `$ServiceName -StartupType Manual -ErrorAction Stop; return 'OK' }
        }
    } catch {
        switch -Regex (`$mode) {
            '^(Auto|Automatic)$' { return (Invoke-TaC9ScConfigQuiet -ServiceName `$ServiceName -StartValue 'auto') }
            '^Manual$' { return (Invoke-TaC9ScConfigQuiet -ServiceName `$ServiceName -StartValue 'demand') }
            '^Disabled$' { return (Invoke-TaC9ScConfigQuiet -ServiceName `$ServiceName -StartValue 'disabled') }
            default { return (Invoke-TaC9ScConfigQuiet -ServiceName `$ServiceName -StartValue 'demand') }
        }
    }
}

function Invoke-TaC9StopServiceAfterStartupChange {
    param([string]`$ServiceName)
    try {
        if ([string]::IsNullOrWhiteSpace(`$ServiceName)) { return }
        # Windows Search can restart if it is stopped before startup type is changed.
        # Disable first, then stop the service and SearchIndexer after the startup type is already set.
        if (`$ServiceName -eq 'WSearch') {
            try { & sc.exe config WSearch start= disabled 2>&1 | Out-Null } catch {}
            try { Set-ItemProperty -Path 'HKLM:\SYSTEM\CurrentControlSet\Services\WSearch' -Name Start -Type DWord -Value 4 -Force -ErrorAction SilentlyContinue } catch {}
            try { Stop-Service -Name WSearch -Force -ErrorAction SilentlyContinue } catch {}
            try { Stop-Process -Name SearchIndexer -Force -ErrorAction SilentlyContinue } catch {}
            try { Stop-Process -Name SearchProtocolHost -Force -ErrorAction SilentlyContinue } catch {}
            try { Stop-Process -Name SearchFilterHost -Force -ErrorAction SilentlyContinue } catch {}
            Start-Sleep -Milliseconds 500
            try { Stop-Service -Name WSearch -Force -ErrorAction SilentlyContinue } catch {}
            return
        }
        try { Stop-Service -Name `$ServiceName -Force -ErrorAction SilentlyContinue } catch {}
    } catch {}
}

if (`$CreateRestorePoint) {
    Write-Host 'Creating and VERIFYING one restore point before Apply All Services Profile...' -ForegroundColor Yellow
    Write-TaC9ServiceProgress ("STATE|0|{0}|Creating and verifying one restore point before services..." -f `$total)
    try {
        try { New-Item -Path 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\SystemRestore' -Force | Out-Null } catch {}
        try { Set-ItemProperty -Path 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\SystemRestore' -Name 'SystemRestorePointCreationFrequency' -Type DWord -Value 0 -Force -ErrorAction SilentlyContinue } catch {}
        try { Enable-ComputerRestore -Drive (`$env:SystemDrive + '\') -ErrorAction SilentlyContinue | Out-Null } catch {}
        try { Set-Service -Name VSS -StartupType Manual -ErrorAction SilentlyContinue; Start-Service -Name VSS -ErrorAction SilentlyContinue } catch {}
        try { Set-Service -Name swprv -StartupType Manual -ErrorAction SilentlyContinue; Start-Service -Name swprv -ErrorAction SilentlyContinue } catch {}
        `$beforeSeq = `$null; try { `$beforeSeq = (Get-ComputerRestorePoint | Sort-Object SequenceNumber -Descending | Select-Object -First 1).SequenceNumber } catch {}
        `$oldWarningPreference = `$WarningPreference
        try { `$WarningPreference = 'Stop'; Checkpoint-Computer -Description ('TaC9 Services Profile Before Apply All ' + (Get-Date -Format 'yyyy-MM-dd HH:mm:ss')) -RestorePointType 'MODIFY_SETTINGS' -ErrorAction Stop } catch { `$rpWarn = `$_.Exception.Message; Write-Host ('Restore point warning/error: ' + `$rpWarn) -ForegroundColor Yellow } finally { `$WarningPreference = `$oldWarningPreference }
        Start-Sleep -Seconds 2
        `$latest = `$null; try { `$latest = Get-ComputerRestorePoint | Sort-Object SequenceNumber -Descending | Select-Object -First 1 } catch {}
        `$verified = `$false; try { if (`$latest -and (`$null -eq `$beforeSeq -or [int]`$latest.SequenceNumber -gt [int]`$beforeSeq)) { `$verified = `$true } } catch {}
        if (`$verified) {
            Write-Host ('Restore point verified. Sequence=' + `$latest.SequenceNumber) -ForegroundColor Green
            Write-TaC9ServiceProgress ("STATE|0|{0}|Restore point verified. Starting services..." -f `$total)
        } else {
            Write-Host 'Restore point was not verified. Continuing and logging.' -ForegroundColor Yellow
            Write-TaC9ServiceProgress ("STATE|0|{0}|Restore point was not verified. Continuing and logging." -f `$total)
        }
    } catch {
        Write-Host "Restore point could not be created: `$(`$_.Exception.Message)" -ForegroundColor Yellow
        `$rpMsg = (`$_.Exception.Message -replace '[\r\n\|]+',' ')
        Write-TaC9ServiceProgress ("STATE|0|{0}|Restore point could not be created. Continuing. {1}" -f `$total, `$rpMsg)
    }
}

`$applied = 0; `$skipped = 0; `$locked = 0; `$unsupported = 0; `$failed = 0; `$idx = 0
foreach (`$entry in `$Profile) {
    `$idx++
    `$wanted = [string]`$entry.Name
    `$display = ([string]`$entry.DisplayName -replace '[\r\n\|]+',' ')
    `$desiredMode = [string]`$entry.StartMode
    `$desiredState = [string]`$entry.State
    Write-TaC9ServiceProgress ("SERVICE|{0}|{1}|{2}|Applying startup={3}, target state={4}" -f `$idx, `$total, `$display, `$desiredMode, `$desiredState)
    `$svc = Find-TaC9ServiceMatch -WantedName `$wanted
    if (-not `$svc) {
        `$skipped++
        Write-Host "SKIP missing: `$wanted (`$display)" -ForegroundColor DarkYellow
        Write-TaC9ServiceProgress ("RESULT|{0}|{1}|{2}|SKIPPED missing on this PC" -f `$idx, `$total, `$display)
        continue
    }
    `$actualName = [string]`$svc.Name
    if (`$actualName -match '^(WlanSvc|WFDSConMgrSvc)$') {
        `$locked++
        Write-Host "SKIP Wi-Fi protected: `$display [`$actualName]" -ForegroundColor Yellow
        Write-TaC9ServiceProgress ("RESULT|{0}|{1}|{2}|SKIPPED Wi-Fi protected so wireless stays usable" -f `$idx, `$total, `$display)
        continue
    }
    Write-Host "SET: `$display [`$actualName] -> Startup=`$desiredMode, TargetState=`$desiredState" -ForegroundColor Cyan
    try {
        # Set startup type BEFORE stopping. Some services, especially WSearch, can relaunch if stopped while still Manual/Auto.
        `$startupResult = Set-TaC9StartupTypeSafe -ServiceName `$actualName -StartMode `$desiredMode
        switch (`$startupResult) {
            'OK' { }
            'LOCKED' {
                `$locked++
                Write-Host "  Locked/protected by Windows. Skipped startup change. This is normal for core services." -ForegroundColor DarkYellow
                Write-TaC9ServiceProgress ("RESULT|{0}|{1}|{2}|LOCKED/PROTECTED by Windows" -f `$idx, `$total, `$display)
                continue
            }
            'UNSUPPORTED' {
                `$unsupported++
                Write-Host "  Windows does not allow that startup mode for this per-user/special service. Skipped." -ForegroundColor DarkYellow
                Write-TaC9ServiceProgress ("RESULT|{0}|{1}|{2}|UNSUPPORTED startup mode for this service type" -f `$idx, `$total, `$display)
                continue
            }
            default {
                `$failed++
                Write-Host "  Could not change startup type. Skipped." -ForegroundColor Red
                Write-TaC9ServiceProgress ("RESULT|{0}|{1}|{2}|FAILED to change startup type" -f `$idx, `$total, `$display)
                continue
            }
        }
        if (`$desiredState -ne 'Running') {
            Invoke-TaC9StopServiceAfterStartupChange -ServiceName `$actualName
        }
        if (`$desiredMode -ne 'Disabled' -and `$desiredState -eq 'Running') {
            try { Start-Service -Name `$actualName -ErrorAction SilentlyContinue } catch {}
        }
        `$applied++
        Write-Host "  OK" -ForegroundColor Green
        Write-TaC9ServiceProgress ("RESULT|{0}|{1}|{2}|APPLIED startup={3}, target={4}" -f `$idx, `$total, `$display, `$desiredMode, `$desiredState)
    } catch {
        `$failed++
        `$err = (`$_.Exception.Message -replace '[\r\n\|]+',' ')
        Write-Host "  Failed cleanly: `$err" -ForegroundColor Red
        Write-TaC9ServiceProgress ("RESULT|{0}|{1}|{2}|FAILED {3}" -f `$idx, `$total, `$display, `$err)
    }
}
Write-Host ''
Write-Host "TaC9 Services Profile complete. Applied=`$applied SkippedMissing=`$skipped LockedProtected=`$locked Unsupported=`$unsupported Failed=`$failed" -ForegroundColor Green
Write-TaC9ServiceProgress ("DONE|{0}|{1}|{2}|{3}|{4}|{5}" -f `$applied, `$skipped, `$locked, `$unsupported, `$failed, `$LogPath)
try { Stop-Transcript | Out-Null } catch {}
Start-Sleep -Seconds 1
"@
    try {
        Set-Content -LiteralPath $runner -Value $cmd -Encoding UTF8 -Force
        return $runner
    } catch {
        [System.Windows.Forms.MessageBox]::Show("Could not write Services runner:`n$runner`n`n$($_.Exception.Message)","Services Runner Error","OK","Error") | Out-Null
        return $null
    }
}

function Start-TaC9ServicesRunner {
    param([string]$RunnerPath)
    if (-not (Test-Path -LiteralPath $RunnerPath)) { return $null }
    $quotedRunner = '"' + ([string]$RunnerPath).Replace('"','\"') + '"'
    $args = "-NoLogo -NoProfile -ExecutionPolicy Bypass -File $quotedRunner"
    try {
        if (Is-Admin) { return (Start-Process -FilePath "powershell.exe" -ArgumentList $args -WindowStyle Hidden -PassThru) }
        else { return (Start-Process -FilePath "powershell.exe" -ArgumentList $args -Verb RunAs -WindowStyle Hidden -PassThru) }
    } catch {
        [System.Windows.Forms.MessageBox]::Show("Could not start Services runner:`n$($_.Exception.Message)","TaC9 Services Error","OK","Error") | Out-Null
        return $null
    }
}

function Show-TaC9ServicesProgressWindow {
    param(
        [string]$RunnerPath,
        [string]$ProgressPath,
        [int]$TotalCount = 1
    )
    if ([string]::IsNullOrWhiteSpace($ProgressPath)) { return }
    try { if (Test-Path -LiteralPath $ProgressPath) { Remove-Item -LiteralPath $ProgressPath -Force -ErrorAction SilentlyContinue } } catch {}

    $pf = New-Object TaC9FlickerFreeForm
    $pf.Text = "TaC9 Apply All Services Progress"
    $pf.StartPosition = "CenterParent"
    $pf.Size = Sz 1180 700
    $pf.MinimumSize = Sz 980 620
    $pf.BackColor = $script:TaC9Dark
    try { Add-TaC9InstallerProgressChrome -Form $pf -ModeLabel "SERVICES PROFILE" } catch { try { Set-BackgroundImageSafe $pf } catch {} }
    try { $pf.Icon = $form.Icon } catch {}
    try { Enable-TaC9DoubleBuffer $pf } catch {}


    $title = New-Object System.Windows.Forms.Label
    $title.Text = "TaC-_-9s Windows Setup"
    $title.Font = FontT 25 ([System.Drawing.FontStyle]::Bold)
    $title.ForeColor = $script:TaC9Text
    $title.BackColor = [System.Drawing.Color]::Transparent
    $title.Location = Pt 184 74
    $title.Size = Sz 620 44
    $title.Anchor = "Top,Left,Right"
    $pf.Controls.Add($title)

    $subTitle = New-Object System.Windows.Forms.Label
    $subTitle.Text = "Applying selected service startup profile safely"
    $subTitle.Font = FontT 13 ([System.Drawing.FontStyle]::Regular)
    $subTitle.ForeColor = $script:TaC9Muted
    $subTitle.BackColor = [System.Drawing.Color]::Transparent
    $subTitle.Location = Pt 186 118
    $subTitle.Size = Sz 620 30
    $subTitle.Anchor = "Top,Left,Right"
    $pf.Controls.Add($subTitle)

    $statusLbl = New-Object System.Windows.Forms.Label
    $statusLbl.Text = "Creating restore point, then applying services one by one..."
    $statusLbl.Font = FontT 15 ([System.Drawing.FontStyle]::Bold)
    $statusLbl.ForeColor = $script:TaC9Text
    $statusLbl.BackColor = [System.Drawing.Color]::Transparent
    $statusLbl.Location = Pt 80 205
    $statusLbl.Size = Sz 650 64
    $statusLbl.Anchor = "Top,Left,Right"
    $pf.Controls.Add($statusLbl)

    $pctLbl = New-Object System.Windows.Forms.Label
    $pctLbl.Text = "0%"
    $pctLbl.Font = FontT 24 ([System.Drawing.FontStyle]::Bold)
    $pctLbl.ForeColor = $script:TaC9Yellow
    $pctLbl.BackColor = [System.Drawing.Color]::Transparent
    $pctLbl.TextAlign = [System.Drawing.ContentAlignment]::MiddleRight
    $pctLbl.Location = Pt 640 232
    $pctLbl.Size = Sz 90 40
    $pctLbl.Anchor = "Top,Left"
    $pf.Controls.Add($pctLbl)

    $bar = New-Object System.Windows.Forms.ProgressBar
    $bar.Location = Pt 80 302
    $bar.Size = Sz 650 26
    $bar.Anchor = "Top,Left,Right"
    $bar.Minimum = 0
    $bar.Maximum = 100
    $bar.Value = 0
    $bar.Anchor = "Top,Left,Right"
    $pf.Controls.Add($bar)

    $taskCard = New-TaC9ProgressCard 745 205 350 155
    $taskTitle = New-Object System.Windows.Forms.Label
    $taskTitle.Text = "Current task"
    $taskTitle.Font = FontT 14 ([System.Drawing.FontStyle]::Bold)
    $taskTitle.ForeColor = $script:TaC9Text
    $taskTitle.BackColor = [System.Drawing.Color]::Transparent
    $taskTitle.Location = Pt 16 14
    $taskTitle.Size = Sz 310 26
    $taskCard.Controls.Add($taskTitle)
    $taskDetail = New-Object System.Windows.Forms.Label
    $taskDetail.Text = "Waiting for service runner"
    $taskDetail.Font = FontT 11 ([System.Drawing.FontStyle]::Regular)
    $taskDetail.ForeColor = $script:TaC9Muted
    $taskDetail.BackColor = [System.Drawing.Color]::Transparent
    $taskDetail.Location = Pt 16 48
    $taskDetail.Size = Sz 310 98
    $taskDetail.AutoEllipsis = $false
    $taskCard.Controls.Add($taskDetail)
    $pf.Controls.Add($taskCard)

    $policyCard = New-TaC9ProgressCard 745 375 350 126
    $policyTitle = New-Object System.Windows.Forms.Label
    $policyTitle.Text = "Setup policy"
    $policyTitle.Font = FontT 14 ([System.Drawing.FontStyle]::Bold)
    $policyTitle.ForeColor = $script:TaC9Text
    $policyTitle.BackColor = [System.Drawing.Color]::Transparent
    $policyTitle.Location = Pt 16 14
    $policyTitle.Size = Sz 310 26
    $policyCard.Controls.Add($policyTitle)
    $policy = New-Object System.Windows.Forms.Label
    $policy.Text = "Restore point: first run only`r`nMissing services: skip cleanly`r`nRestart: recommended"
    $policy.Font = FontT 9.5 ([System.Drawing.FontStyle]::Regular)
    $policy.ForeColor = $script:TaC9Muted
    $policy.BackColor = [System.Drawing.Color]::Transparent
    $policy.Location = Pt 16 48
    $policy.Size = Sz 310 68
    $policyCard.Controls.Add($policy)
    $pf.Controls.Add($policyCard)

    $list = New-Object System.Windows.Forms.ListBox
    $list.Font = New-Object System.Drawing.Font("Consolas", 9)
    $list.ForeColor = [System.Drawing.Color]::FromArgb(235,246,255)
    $list.BackColor = [System.Drawing.Color]::FromArgb(3, 5, 9)
    $list.Location = Pt 80 348
    $list.Size = Sz 650 166
    $list.Anchor = "Top,Bottom,Left,Right"
    $pf.Controls.Add($list)

    $note = New-Object System.Windows.Forms.Label
    $note.Text = "Please be patient as these optimizations take time to apply. If it takes more than 45 minutes, shut down and DM @TaC-_-9 on Discord."
    $note.Font = FontT 9.5 ([System.Drawing.FontStyle]::Bold)
    $note.ForeColor = $script:TaC9Yellow
    $note.BackColor = [System.Drawing.Color]::Transparent
    $note.Location = Pt 80 548
    $note.Size = Sz 760 42
    $note.Anchor = "Bottom,Left,Right"
    $note.Anchor = "Bottom,Left,Right"
    $pf.Controls.Add($note)

    $close = New-Object System.Windows.Forms.Button
    $close.Text = "CLOSE"
    $close.Font = FontT 10 ([System.Drawing.FontStyle]::Bold)
    $close.Size = Sz 130 38
    $close.Location = Pt 955 600
    $close.Anchor = "Bottom,Left"
    $close.Enabled = $false
    $close.BackColor = [System.Drawing.Color]::FromArgb(3,5,9)
    $close.ForeColor = $script:TaC9Yellow
    $close.FlatStyle = "Flat"
    $close.Add_Click({ $pf.Close() })
    $pf.Controls.Add($close)

    $openLog = New-Object System.Windows.Forms.Button
    $openLog.Text = "OPEN LOGS"
    $openLog.Font = FontT 10 ([System.Drawing.FontStyle]::Bold)
    $openLog.Size = Sz 140 38
    $openLog.Location = Pt 800 600
    $openLog.Anchor = "Bottom,Left"
    $openLog.Enabled = $false
    $openLog.BackColor = [System.Drawing.Color]::FromArgb(3,5,9)
    $openLog.ForeColor = $script:TaC9Yellow
    $openLog.FlatStyle = "Flat"
    try {
        $openLog.FlatAppearance.BorderColor = $script:TaC9Yellow
        $openLog.FlatAppearance.BorderSize = 2
        $openLog.FlatAppearance.MouseOverBackColor = [System.Drawing.Color]::FromArgb(30,24,4)
        $openLog.FlatAppearance.MouseDownBackColor = [System.Drawing.Color]::FromArgb(45,34,2)
    } catch {}
    $openLog.Add_Click({ try { Start-Process explorer.exe -ArgumentList ('"' + $LogsDir + '"') } catch {} })
    $pf.Controls.Add($openLog)

    $script:TaC9SvcSeenLines = 0
    $script:TaC9SvcProc = Start-TaC9ServicesRunner -RunnerPath $RunnerPath
    $script:TaC9SvcDone = $false
    $script:TaC9SvcSummary = $null

    $updateProgressLayout = {
        try {
            $clientW=[Math]::Max(900,$pf.ClientSize.Width)
            $rightW=[Math]::Min(350,[Math]::Max(300,[int]($clientW * 0.30)))
            $rightX=$clientW-$rightW-85
            $leftW=[Math]::Max(430,$rightX-95)
            $status.Width=$leftW
            $bar.Width=$leftW
            $list.Width=$leftW
            $pctLbl.Left=[Math]::Max(80,$rightX-105)
            $taskCard.Left=$rightX; $taskCard.Width=$rightW
            $policyCard.Left=$rightX; $policyCard.Width=$rightW
            $taskTitle.Width=[Math]::Max(250,$rightW-32)
            $taskDetail.Width=[Math]::Max(250,$rightW-32)
            $policyTitle.Width=[Math]::Max(250,$rightW-32)
            $policy.Width=[Math]::Max(250,$rightW-32)
        } catch {}
    }.GetNewClosure()
    $pf.Add_Resize({ & $updateProgressLayout }.GetNewClosure())
    & $updateProgressLayout
    $timer = New-Object System.Windows.Forms.Timer
    $timer.Interval = 650
    $timer.Add_Tick({
        try {
            if (Test-Path -LiteralPath $ProgressPath) {
                $lines = @(Read-TaC9SharedProgressLines -Path $ProgressPath)
                if ($lines.Count -gt $script:TaC9SvcSeenLines) {
                    for ($i = $script:TaC9SvcSeenLines; $i -lt $lines.Count; $i++) {
                        $line = [string]$lines[$i]
                        if ([string]::IsNullOrWhiteSpace($line)) { continue }
                        $p = $line -split '\|', 6
                        if ($p.Count -lt 1) { continue }
                        switch ($p[0]) {
                            'STATE' {
                                if ($p.Count -ge 4) {
                                    $statusLbl.Text = [string]$p[3]
                                    try { $taskDetail.Text = [string]$p[3] } catch {}
                                    [void]$list.Items.Add("INFO    " + [string]$p[3])
                                }
                            }
                            'SERVICE' {
                                if ($p.Count -ge 5) {
                                    $idx = 0; $tot = 1
                                    [int]::TryParse([string]$p[1], [ref]$idx) | Out-Null
                                    [int]::TryParse([string]$p[2], [ref]$tot) | Out-Null
                                    if ($tot -lt 1) { $tot = 1 }
                                    $pct = [Math]::Min(99, [Math]::Max(1, [int](($idx / [double]$tot) * 100)))
                                    $bar.Value = $pct
                                    try { $pctLbl.Text = "$pct%" } catch {}
                                    $statusLbl.Text = "Applying service $idx of ${tot}: " + [string]$p[3]
                                    try { $taskDetail.Text = "Service $idx of ${tot}`r`n" + [string]$p[3] } catch {}
                                    [void]$list.Items.Add(("APPLY  {0}/{1}  {2}  ->  {3}" -f $idx,$tot,[string]$p[3],[string]$p[4]))
                                }
                            }
                            'RESULT' {
                                if ($p.Count -ge 5) {
                                    [void]$list.Items.Add(("RESULT         {0}  ->  {1}" -f [string]$p[3],[string]$p[4]))
                                }
                            }
                            'DONE' {
                                $script:TaC9SvcDone = $true
                                $bar.Value = 100
                                try { $pctLbl.Text = "100%" } catch {}
                                $applied = if ($p.Count -gt 1) { [string]$p[1] } else { '0' }
                                $skipped = if ($p.Count -gt 2) { [string]$p[2] } else { '0' }
                                $locked = if ($p.Count -gt 3) { [string]$p[3] } else { '0' }
                                $unsupported = if ($p.Count -gt 4) { [string]$p[4] } else { '0' }
                                $failed = if ($p.Count -gt 5) { [string]$p[5] } else { '0' }
                                $script:TaC9SvcSummary = "Applied: $applied   Skipped missing: $skipped   Locked/protected: $locked   Unsupported: $unsupported   Failed: $failed"
                                $statusLbl.Text = "Services finished. " + $script:TaC9SvcSummary
                                try { $taskDetail.Text = "Services finished`r`nRestart recommended" } catch {}
                                [void]$list.Items.Add("DONE    " + $script:TaC9SvcSummary)
                            }
                            default {
                                [void]$list.Items.Add($line)
                            }
                        }
                    }
                    $script:TaC9SvcSeenLines = $lines.Count
                    try { $list.TopIndex = [Math]::Max(0, $list.Items.Count - 1) } catch {}
                }
            }

            $procExited = $false
            try { if ($script:TaC9SvcProc -ne $null -and $script:TaC9SvcProc.HasExited) { $procExited = $true } } catch {}
            if (($script:TaC9SvcDone -or $procExited) -and $close.Enabled -eq $false) {
                $timer.Stop()
                $bar.Value = 100
                try { $pctLbl.Text = "100%" } catch {}
                if (-not $script:TaC9SvcSummary) { $script:TaC9SvcSummary = "Process finished. Open Logs for details."; $statusLbl.Text = $script:TaC9SvcSummary }
                try { $taskDetail.Text = "Process finished`r`nOpen logs for details" } catch {}
                $close.Enabled = $true
                $openLog.Enabled = $true
                [System.Windows.Forms.MessageBox]::Show("TaC9 Apply All Services finished.`n`n$script:TaC9SvcSummary`n`nRestart is recommended after service changes.","TaC9 Services Finished","OK","Information") | Out-Null
            }
        } catch {}
    })
    $timer.Start()
    [void]$pf.ShowDialog($form)
}

function Invoke-TaC9ApplyAllServicesProfile {
    Write-Host 'Defender/Windows Security, Wi-Fi, ASUS/Aura/Armoury, and dual-PC streaming/LAN discovery services are excluded from Apply All Services Profile. Uploaded service profile is honored for all other services, including Disabled startup types.' -ForegroundColor Yellow
    $selected = @($script:TaC9ServiceProfile | Where-Object { (Get-TaC9ServiceToggleState ([string]$_.Name)) -and -not (Test-TaC9BlockedAsusService $_) -and -not (Test-TaC9ProtectedDualPcStreamingService $_) })
    $TaC9DefenderServiceSkipPattern = '^(mpssvc|WinDefend|WdNisSvc|SecurityHealthService|wscsvc|Sense|webthreatdef.*)$'
    $TaC9WifiServiceSkipPattern = '^(WlanSvc|WFDSConMgrSvc)$'
    $selected = @($selected | Where-Object { ([string]$_.Name) -notmatch $TaC9DefenderServiceSkipPattern -and ([string]$_.Name) -notmatch $TaC9WifiServiceSkipPattern -and ([string]$_.DisplayName) -notmatch 'Windows Defender|Microsoft Defender|Web Threat Defense|Windows Security' })
    Write-Host 'Defender/Windows Security, Wi-Fi, and ASUS/Aura/Armoury services are excluded from Apply All Services Profile. Uploaded service profile is honored for all other services, including Disabled startup types.' -ForegroundColor Yellow
    if (-not $selected -or $selected.Count -lt 1) {
        [System.Windows.Forms.MessageBox]::Show("No services are selected for Apply All Services Profile.","TaC9 Services","OK","Information") | Out-Null
        return
    }

    $ws = @($selected | Where-Object { [string]$_.Name -eq 'WSearch' } | Select-Object -First 1)
    if ($ws -and $ws.Count -gt 0) {
        $wsChoice = [System.Windows.Forms.MessageBox]::Show(
            "Do you want to DISABLE Windows Search?`n`nWindows Search indexes files, apps, settings, and Start Menu results.`n`nYES = DISABLE Windows Search for a leaner gaming profile.`nNO = keep Windows Search ENABLED/RUNNING for normal Start Menu/File Explorer/Outlook search.`nCANCEL = stop Apply All Services.",
            "Windows Search Choice",
            [System.Windows.Forms.MessageBoxButtons]::YesNoCancel,
            [System.Windows.Forms.MessageBoxIcon]::Question
        )
        if ($wsChoice -eq [System.Windows.Forms.DialogResult]::Cancel) { return }
        if ($wsChoice -eq [System.Windows.Forms.DialogResult]::Yes) {
            $ws.StartMode = 'Disabled'
            $ws.State = 'Stopped'
        } else {
            $ws.StartMode = 'Auto'
            $ws.State = 'Running'
        }
    }

    $confirm = [System.Windows.Forms.MessageBox]::Show(
        "Apply TaC9 Services Profile to this PC?`n`nThis mirrors your tuned services profile. Missing services are skipped automatically.`n`nApply All Services creates ONE restore point first. If Windows blocks restore point creation, TaC9 logs it and continues instead of stopping the run.`nSingle service buttons do NOT create restore points.`n`nDisabled startup types are applied for your profile, but Defender/Windows Security, Wi-Fi, ASUS/Aura/Armoury, and dual-PC streaming/LAN discovery services are protected/excluded. WLAN AutoConfig / Wi-Fi Direct are excluded and will not be disabled. Function Discovery, SSDP/UPnP, Network Location/List, Workstation, IP Helper, DNS Client, and DHCP Client are skipped so dual-PC streaming/LAN discovery stays working.",
        "Apply All Services Profile",
        [System.Windows.Forms.MessageBoxButtons]::YesNo,
        [System.Windows.Forms.MessageBoxIcon]::Warning
    )
    if ($confirm -ne [System.Windows.Forms.DialogResult]::Yes) { return }
    $progressPath = Join-Path $LogsDir ("TaC9_SERVICES_PROGRESS_Apply_All_" + (Get-Date -Format "yyyyMMdd_HHmmss") + ".txt")
    $runner = New-TaC9ServicesRunner -SelectedServices $selected -CreateRestorePoint $true -RunLabel "Apply_All_Services_Profile" -ProgressPath $progressPath
    if ($runner) {
        Show-TaC9ServicesProgressWindow -RunnerPath $runner -ProgressPath $progressPath -TotalCount (@($selected).Count)
        $status.Text = "Services Apply All finished or is running in the progress window. Missing/locked services skip cleanly. Log saved in Logs."
    }
}

function Invoke-TaC9ApplySingleServiceProfile {
    param([object]$ServiceItem)
    if (-not $ServiceItem) { return }
    if (Test-TaC9BlockedAsusService $ServiceItem) {
        [System.Windows.Forms.MessageBox]::Show("ASUS/Aura/Armoury services were removed from TaC9 service controls to prevent freezes on user PCs.","TaC9 ASUS Services Removed","OK","Information") | Out-Null
        return
    }
    if (Test-TaC9ProtectedDualPcStreamingService $ServiceItem) {
        [System.Windows.Forms.MessageBox]::Show("This dual-PC streaming / LAN discovery service is protected and will not be changed by this version of TaC9.`n`nThis helps keep OBS NDI, OBS Teleport, VBAN, Voicemeeter network audio, client file access and stream-PC discovery working.","TaC9 Dual-PC Streaming Service Protected","OK","Information") | Out-Null
        return
    }
    $confirm = [System.Windows.Forms.MessageBox]::Show(
        "Apply this one service setting with NO restore point?`n`n$($ServiceItem.DisplayName)`n$($ServiceItem.Name)`n`nTarget Startup: $($ServiceItem.StartMode)`nTarget State: $($ServiceItem.State)`n`nIf this service does not exist on the PC it will be skipped.",
        "Apply Single Service",
        [System.Windows.Forms.MessageBoxButtons]::YesNo,
        [System.Windows.Forms.MessageBoxIcon]::Question
    )
    if ($confirm -ne [System.Windows.Forms.DialogResult]::Yes) { return }
    $progressPath = Join-Path $LogsDir ("TaC9_SERVICES_PROGRESS_Single_" + ([string]$ServiceItem.Name -replace "[^a-zA-Z0-9_-]","_") + "_" + (Get-Date -Format "yyyyMMdd_HHmmss") + ".txt")
    $runner = New-TaC9ServicesRunner -SelectedServices @($ServiceItem) -CreateRestorePoint $false -RunLabel ("Service_" + [string]$ServiceItem.Name) -ProgressPath $progressPath
    if ($runner) {
        Show-TaC9ServicesProgressWindow -RunnerPath $runner -ProgressPath $progressPath -TotalCount 1
        $status.Text = "Single service apply finished or is running in the progress window. No restore point for single service."
    }
}


function Get-TaC9LiveServiceMatchName {
    param([string]$WantedName)
    if ([string]::IsNullOrWhiteSpace($WantedName)) { return $null }
    try {
        $escaped = $WantedName.Replace("'", "''")
        $svc = Get-CimInstance Win32_Service -Filter "Name='$escaped'" -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($svc) { return [string]$svc.Name }
    } catch {}
    try {
        if ($WantedName -match '^(.*)_[0-9A-Fa-f]+$') {
            $base = $Matches[1]
            $svc = Get-CimInstance Win32_Service -ErrorAction SilentlyContinue | Where-Object { $_.Name -like ($base + '_*') } | Select-Object -First 1
            if ($svc) { return [string]$svc.Name }
        }
    } catch {}
    return $null
}

function Test-TaC9ServiceControlAllowed {
    param([object]$ServiceItem,[string]$Mode)
    $n = ""; $d = ""
    try { $n = [string]$ServiceItem.Name } catch {}
    try { $d = [string]$ServiceItem.DisplayName } catch {}
    $baseName = Get-TaC9BaseServiceName $n
    if (($Mode -eq 'Disable') -and ($script:TaC9UpdateProtectedServices -contains $baseName)) {
        [System.Windows.Forms.MessageBox]::Show("This Windows dependency is protected from being disabled.`n`n$($d)`n$($n)`n`nTaC9 keeps Microsoft Store, Windows Hello/PIN, networking, account sign-in, and repair services available.","TaC9 Windows Dependency Protected","OK","Information") | Out-Null
        return $false
    }
    if (Test-TaC9BlockedAsusService $ServiceItem) {
        [System.Windows.Forms.MessageBox]::Show("ASUS/Aura/Armoury services were removed from TaC9 service controls to prevent freezes on user PCs.`n`n$($d)`n$($n)","TaC9 ASUS Services Removed","OK","Information") | Out-Null
        return $false
    }
    if (Test-TaC9ProtectedDualPcStreamingService $ServiceItem) {
        [System.Windows.Forms.MessageBox]::Show("This dual-PC streaming / LAN discovery service is protected and will not be changed by this version of TaC9.`n`n$($d)`n$($n)`n`nProtected for OBS NDI, OBS Teleport, VBAN, Voicemeeter network audio, client file access and stream-PC discovery.","TaC9 Dual-PC Streaming Service Protected","OK","Information") | Out-Null
        return $false
    }
    $defenderPattern = '^(mpssvc|WinDefend|WdNisSvc|SecurityHealthService|wscsvc|Sense|WdBoot|WdFilter|WdNisDrv|webthreatdef.*)$'
    if ($n -match $defenderPattern -or $d -match 'Windows Defender|Microsoft Defender|Windows Security|Web Threat Defense') {
        [System.Windows.Forms.MessageBox]::Show("This service is protected and will not be changed by TaC9 service controls.`n`n$($d)`n$($n)`n`nThis avoids Defender/Windows Security hard-lock issues.","TaC9 Protected Service","OK","Warning") | Out-Null
        return $false
    }
    if (($n -match '^(WlanSvc|WFDSConMgrSvc)$') -and $Mode -eq 'Disable') {
        $ans = [System.Windows.Forms.MessageBox]::Show("WARNING: Disabling this service can break Wi-Fi/wireless features.`n`n$($d)`n$($n)`n`nClick YES only if you intentionally want to disable it from this one-service button.","TaC9 Wi-Fi Service Warning",[System.Windows.Forms.MessageBoxButtons]::YesNo,[System.Windows.Forms.MessageBoxIcon]::Warning)
        if ($ans -ne [System.Windows.Forms.DialogResult]::Yes) { return $false }
    }
    return $true
}

function Invoke-TaC9DirectServiceControl {
    param([object]$ServiceItem,[string]$Mode)
    if (-not $ServiceItem) { return }
    if (-not (Test-TaC9ServiceControlAllowed -ServiceItem $ServiceItem -Mode $Mode)) { return }

    $wanted = [string]$ServiceItem.Name
    $display = [string]$ServiceItem.DisplayName
    $actual = Get-TaC9LiveServiceMatchName -WantedName $wanted
    if ([string]::IsNullOrWhiteSpace($actual)) {
        [System.Windows.Forms.MessageBox]::Show("Service was not found on this PC and was skipped.`n`n$display`n$wanted","TaC9 Service Not Found","OK","Information") | Out-Null
        return
    }

    $targetStartup = 'Manual'
    $targetState = 'Stopped'
    $friendly = 'Manual'
    switch ($Mode) {
        'Enable'  { $targetStartup = 'Auto';     $targetState = 'Running'; $friendly = 'Enabled / Automatic + Running' }
        'Manual'  { $targetStartup = 'Manual';   $targetState = 'Current'; $friendly = 'Manual startup only' }
        'Disable' { $targetStartup = 'Disabled'; $targetState = 'Stopped'; $friendly = 'Disabled + Stopped' }
        default   { $targetStartup = 'Manual';   $targetState = 'Current'; $friendly = 'Manual startup only' }
    }

    $confirm = [System.Windows.Forms.MessageBox]::Show(
        "Apply this service change with NO restore point?`n`n$display`n$actual`n`nTarget: $friendly`n`nENABLE = Automatic and start service.`nMANUAL = Manual startup, does not force stop.`nDISABLE = Disabled and stop service.",
        "TaC9 Service Control",
        [System.Windows.Forms.MessageBoxButtons]::YesNo,
        [System.Windows.Forms.MessageBoxIcon]::Question
    )
    if ($confirm -ne [System.Windows.Forms.DialogResult]::Yes) { return }

    $log = Join-Path $LogsDir 'TaC9_SINGLE_SERVICE_CONTROL.log'
    try { Add-Content -LiteralPath $log -Value ("[{0}] {1} -> {2} ({3})" -f (Get-Date).ToString('yyyy-MM-dd HH:mm:ss'), $actual, $Mode, $friendly) -Encoding UTF8 -Force } catch {}

    $ok = $true
    $msg = ""
    try {
        switch ($targetStartup) {
            'Auto'     { try { Set-Service -Name $actual -StartupType Automatic -ErrorAction Stop } catch { & sc.exe config $actual start= auto | Out-Null } }
            'Manual'   { try { Set-Service -Name $actual -StartupType Manual -ErrorAction Stop } catch { & sc.exe config $actual start= demand | Out-Null } }
            'Disabled' { try { Set-Service -Name $actual -StartupType Disabled -ErrorAction Stop } catch { & sc.exe config $actual start= disabled | Out-Null } }
        }
        if ($Mode -eq 'Disable') {
            try { Stop-Service -Name $actual -Force -ErrorAction SilentlyContinue } catch {}
            if ($actual -eq 'WSearch') {
                try { Stop-Process -Name SearchIndexer -Force -ErrorAction SilentlyContinue } catch {}
                try { Stop-Process -Name SearchProtocolHost -Force -ErrorAction SilentlyContinue } catch {}
                try { Stop-Process -Name SearchFilterHost -Force -ErrorAction SilentlyContinue } catch {}
                Start-Sleep -Milliseconds 500
                try { Stop-Service -Name WSearch -Force -ErrorAction SilentlyContinue } catch {}
            }
        }
        if ($Mode -eq 'Enable') {
            try { Start-Service -Name $actual -ErrorAction SilentlyContinue } catch {}
        }
    } catch {
        $ok = $false
        $msg = $_.Exception.Message
    }

    $live = $null
    try { $live = Get-Service -Name $actual -ErrorAction SilentlyContinue } catch {}
    $startValue = "Unknown"
    try {
        $cim = Get-CimInstance Win32_Service -Filter ("Name='{0}'" -f $actual.Replace("'","''")) -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($cim) { $startValue = [string]$cim.StartMode }
    } catch {}
    $stateValue = if ($live) { [string]$live.Status } else { "Unknown" }
    try { Add-Content -LiteralPath $log -Value ("    Result OK={0}; Startup={1}; Status={2}; Error={3}" -f $ok, $startValue, $stateValue, $msg) -Encoding UTF8 -Force } catch {}

    if ($ok) {
        [System.Windows.Forms.MessageBox]::Show("Service control finished.`n`n$display`n$actual`n`nStartup: $startValue`nStatus: $stateValue`n`nLog: $log","TaC9 Service Control","OK","Information") | Out-Null
        $status.Text = "$actual changed: Startup=$startValue, Status=$stateValue"
    } else {
        [System.Windows.Forms.MessageBox]::Show("Service control failed.`n`n$display`n$actual`n`n$msg`n`nLog: $log","TaC9 Service Control Error","OK","Error") | Out-Null
        $status.Text = "$actual service change failed. Check Logs folder."
    }
}



# ============================================================
# TaC9 Advanced Registry Tweaks Section
# Optional one-by-one system-dependent tweaks. Not included in Apply All.
# ============================================================
$script:TaC9AdvancedRegistryTweaks = @(
    [PSCustomObject]@{
        Id='CSRSS_PRIORITY'; Name='CSRSS Priority'; Reboot=$true;
        Desc="Changes Client/Server Runtime Subsystem CPU priority through IFEO PerfOptions. Can improve responsiveness on some systems. RealTime is advanced and can cause instability on some PCs.";
        Recommended="Recommended: High for safer you use. RealTime only for advanced users/testing.";
        Options=@(
            [PSCustomObject]@{Label='Default / Remove setting'; Value='DEFAULT'},
            [PSCustomObject]@{Label='RealTime'; Value='4'},
            [PSCustomObject]@{Label='High'; Value='3'},
            [PSCustomObject]@{Label='AboveNormal'; Value='6'},
            [PSCustomObject]@{Label='Normal'; Value='2'},
            [PSCustomObject]@{Label='BelowNormal'; Value='5'}
        )
    },
    [PSCustomObject]@{
        Id='TSC_SYNC_POLICY'; Name='TSC Sync Policy'; Reboot=$true;
        Desc="Controls how Windows synchronizes the Time Stamp Counter across CPU cores. Can affect timing consistency, latency, and stability.";
        Recommended="Best for max performance: Enhanced (Default). Use Legacy only for timing troubleshooting.";
        Options=@(
            [PSCustomObject]@{Label='Enhanced (Default)'; Value='Enhanced'},
            [PSCustomObject]@{Label='Legacy'; Value='Legacy'},
            [PSCustomObject]@{Label='Default / Delete setting'; Value='DEFAULT'}
        )
    },
    [PSCustomObject]@{
        Id='DISABLE_INTERRUPT_STEERING'; Name='Disable Interrupt Steering'; Reboot=$true;
        Desc="Disables dynamic hardware interrupt steering across CPU cores. Can improve latency consistency on some systems, but may reduce load balancing efficiency.";
        Recommended="Recommended: Disabled/default for most you. Enable only for advanced testing.";
        Options=@(
            [PSCustomObject]@{Label='Default / Delete setting'; Value='DEFAULT'},
            [PSCustomObject]@{Label='Enabled (Disable Interrupt Steering)'; Value='1'},
            [PSCustomObject]@{Label='Disabled (Allow Windows Steering)'; Value='0'}
        )
    },
    [PSCustomObject]@{
        Id='THREADED_DPC'; Name='Threaded DPC'; Reboot=$true;
        Desc="Changes Deferred Procedure Call behavior. Can improve responsiveness under load on some PCs, but may add scheduling overhead on others.";
        Recommended="Best for max performance: Enabled. Restore Default/Disabled if DPC latency or stutter gets worse.";
        Options=@(
            [PSCustomObject]@{Label='Default / Delete setting'; Value='DEFAULT'},
            [PSCustomObject]@{Label='Enabled'; Value='1'},
            [PSCustomObject]@{Label='Disabled'; Value='0'}
        )
    },
    [PSCustomObject]@{
        Id='IO_LATENCY_CAP'; Name='IoLatencyCap'; Reboot=$true;
        Desc="Controls StorPort I/O latency cap behavior. Can affect storage request handling and latency consistency.";
        Recommended="Best for max performance: Disable (0). Restore Default if storage/device behavior feels wrong.";
        Options=@(
            [PSCustomObject]@{Label='Default / Delete value'; Value='DEFAULT'},
            [PSCustomObject]@{Label='Disable (0)'; Value='0'},
            [PSCustomObject]@{Label='20'; Value='20'},
            [PSCustomObject]@{Label='25'; Value='25'},
            [PSCustomObject]@{Label='50'; Value='50'},
            [PSCustomObject]@{Label='500'; Value='500'}
        )
    },
    [PSCustomObject]@{
        Id='IO_PAGE_LOCK_LIMIT'; Name='IOPageLockLimit'; Reboot=$true;
        Desc="Controls memory reserved for certain I/O operations. This is an older Windows tweak and may have limited effect on modern Windows.";
        Recommended="Best for max performance: Default / Delete value. 50 MB is only for optional testing and may not improve modern Windows.";
        Options=@(
            [PSCustomObject]@{Label='Default / Delete value'; Value='DEFAULT'},
            [PSCustomObject]@{Label='10 MB (0x00A00000)'; Value='10485760'},
            [PSCustomObject]@{Label='25 MB (0x01900000)'; Value='26214400'},
            [PSCustomObject]@{Label='50 MB (0x03200000)'; Value='52428800'},
            [PSCustomObject]@{Label='75 MB (0x04B00000)'; Value='78643200'},
            [PSCustomObject]@{Label='100 MB (0x06400000)'; Value='104857600'}
        )
    },
    [PSCustomObject]@{
        Id='QUEUED_PRESENT_LIMIT'; Name='Queued Present Limit'; Reboot=$true;
        Desc="Controls how many rendered frames can be queued before presentation. Lower values can reduce input latency but may increase stutter on some systems.";
        Recommended="Best for max performance/lowest latency: 1. Restore Default if stutter appears.";
        Options=@(
            [PSCustomObject]@{Label='Default / Delete setting'; Value='DEFAULT'},
            [PSCustomObject]@{Label='1'; Value='1'},
            [PSCustomObject]@{Label='2'; Value='2'},
            [PSCustomObject]@{Label='3'; Value='3'},
            [PSCustomObject]@{Label='4'; Value='4'}
        )
    },
    [PSCustomObject]@{
        Id='CORE_ISOLATION_MEMORY_INTEGRITY'; Name='Core Isolation / Memory Integrity + Driver Blocklist'; Reboot=$true;
        Desc="Disables or enables Core Isolation / Memory Integrity in a reversible way only when this card is run manually or selected directly. OFF is used for performance. TaC9 changes the same runtime values Windows Security uses, removes policy/managed lock markers first, and does not write a policy lock, so the Windows Security toggle stays usable after reboot.";
        Recommended="Best for max performance: OFF (Reversible / No Lock). Use ON when you want to restore Memory Integrity prerequisites. Closing the app alone will not change this setting. No Defender services are touched.";
        Options=@(
            [PSCustomObject]@{Label='OFF for Performance (Reversible / No Lock)'; Value='OFF'},
            [PSCustomObject]@{Label='ON / Enable Prereq (No Defender Touch)'; Value='ON'},
            [PSCustomObject]@{Label='Default / Remove Locks Only'; Value='DEFAULT'}
        )
    }
)


$script:TaC9AdvancedRegistryStatePath = Join-Path $LogsDir "TaC9_Advanced_Registry_State.json"
$script:TaC9AdvancedRegistryStates = @{}

function Initialize-TaC9AdvancedRegistryStates {
    try {
        if (Test-Path -LiteralPath $script:TaC9AdvancedRegistryStatePath) {
            $raw = Get-Content -LiteralPath $script:TaC9AdvancedRegistryStatePath -Raw -ErrorAction SilentlyContinue
            if (-not [string]::IsNullOrWhiteSpace($raw)) {
                $obj = $raw | ConvertFrom-Json -ErrorAction SilentlyContinue
                if ($obj) {
                    foreach ($p in $obj.PSObject.Properties) {
                        $v = $p.Value
                        $label = ""; $value = ""; $at = ""
                        try { $label = [string]$v.Label } catch {}
                        try { $value = [string]$v.Value } catch {}
                        try { $at = [string]$v.AppliedAt } catch {}
                        $script:TaC9AdvancedRegistryStates[[string]$p.Name] = [PSCustomObject]@{ Label=$label; Value=$value; AppliedAt=$at }
                    }
                }
            }
        }
    } catch {}
}

function Save-TaC9AdvancedRegistryStates {
    try {
        if (-not (Test-Path -LiteralPath $LogsDir)) { New-Item -ItemType Directory -Path $LogsDir -Force | Out-Null }
        $o = [ordered]@{}
        foreach ($tw in @($script:TaC9AdvancedRegistryTweaks)) {
            $id = [string]$tw.Id
            if ($id -and $script:TaC9AdvancedRegistryStates.ContainsKey($id)) { $o[$id] = $script:TaC9AdvancedRegistryStates[$id] }
        }
        ($o | ConvertTo-Json -Depth 5) | Set-Content -LiteralPath $script:TaC9AdvancedRegistryStatePath -Encoding UTF8 -Force
    } catch {}
}

function Get-TaC9AdvancedRegistryState {
    param([string]$TweakId)
    try {
        if ($script:TaC9AdvancedRegistryStates.ContainsKey($TweakId)) { return $script:TaC9AdvancedRegistryStates[$TweakId] }
    } catch {}
    return $null
}

function Set-TaC9AdvancedRegistryState {
    param([string]$TweakId,[string]$Label,[string]$Value)
    try {
        $script:TaC9AdvancedRegistryStates[$TweakId] = [PSCustomObject]@{ Label=$Label; Value=$Value; AppliedAt=(Get-Date).ToString('yyyy-MM-dd HH:mm:ss') }
        Save-TaC9AdvancedRegistryStates
    } catch {}
}

function New-TaC9AdvancedRegistryRunner {
    param([string]$TweakId,[string]$ChoiceLabel,[string]$ChoiceValue)
    try {
        if (-not (Test-Path -LiteralPath $LogsDir)) { New-Item -ItemType Directory -Path $LogsDir -Force | Out-Null }
        $safe = ([string]$TweakId) -replace '[^a-zA-Z0-9_\-]', '_'
        $stamp = Get-Date -Format 'yyyyMMdd_HHmmss'
        $runner = Join-Path $LogsDir ("TaC9_ADVANCED_${safe}_${stamp}.ps1")
        $log = Join-Path $LogsDir ("TaC9_ADVANCED_${safe}_${stamp}.log")
        $backup = Join-Path $LogsDir ("TaC9_ADVANCED_${safe}_${stamp}_backup.json")
        $state = $script:TaC9AdvancedRegistryStatePath
        $tid = ([string]$TweakId).Replace("'","''")
        $cl = ([string]$ChoiceLabel).Replace("'","''")
        $cv = ([string]$ChoiceValue).Replace("'","''")
        $lg = ([string]$log).Replace("'","''")
        $bk = ([string]$backup).Replace("'","''")
        $st = ([string]$state).Replace("'","''")
        $cmd = @"
`$ErrorActionPreference = 'Continue'
try { Start-Transcript -LiteralPath '$lg' -Force | Out-Null } catch {}
`$TweakId = '$tid'
`$ChoiceLabel = '$cl'
`$ChoiceValue = '$cv'
`$BackupPath = '$bk'
`$StatePath = '$st'
`$changes = New-Object System.Collections.Generic.List[object]

function Add-TaC9BackupEntry {
    param([string]`$Path,[string]`$Name)
    try {
        `$exists = `$false; `$value = `$null; `$kind = `$null
        if (Test-Path -LiteralPath `$Path) {
            `$prop = Get-ItemProperty -LiteralPath `$Path -Name `$Name -ErrorAction SilentlyContinue
            if (`$null -ne `$prop -and `$prop.PSObject.Properties.Name -contains `$Name) {
                `$exists = `$true
                `$value = `$prop.`$Name
                try { `$kind = (Get-Item -LiteralPath `$Path).GetValueKind(`$Name).ToString() } catch {}
            }
        }
        `$changes.Add([PSCustomObject]@{Path=`$Path; Name=`$Name; Exists=`$exists; Value=`$value; Kind=`$kind}) | Out-Null
    } catch {}
}
function Save-TaC9Backup { try { `$changes | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath `$BackupPath -Encoding UTF8 -Force } catch {} }
function Save-TaC9AppliedChoice {
    try {
        `$stateObj = [ordered]@{}
        if (Test-Path -LiteralPath `$StatePath) {
            `$rawState = Get-Content -LiteralPath `$StatePath -Raw -ErrorAction SilentlyContinue
            if (-not [string]::IsNullOrWhiteSpace(`$rawState)) {
                `$old = `$rawState | ConvertFrom-Json -ErrorAction SilentlyContinue
                if (`$old) { foreach (`$p in `$old.PSObject.Properties) { `$stateObj[`$p.Name] = `$p.Value } }
            }
        }
        `$stateObj[`$TweakId] = [PSCustomObject]@{ Label=`$ChoiceLabel; Value=`$ChoiceValue; AppliedAt=(Get-Date).ToString('yyyy-MM-dd HH:mm:ss') }
        (`$stateObj | ConvertTo-Json -Depth 5) | Set-Content -LiteralPath `$StatePath -Encoding UTF8 -Force
    } catch {}
}
function Ensure-TaC9Key { param([string]`$Path) if (-not (Test-Path -LiteralPath `$Path -ErrorAction Stop)) { New-Item -Path `$Path -Force -ErrorAction Stop | Out-Null } }
function Set-TaC9Dword {
    param([string]`$Path,[string]`$Name,[UInt32]`$Value)
    Add-TaC9BackupEntry `$Path `$Name
    Ensure-TaC9Key `$Path
    `$signedValue=[BitConverter]::ToInt32([BitConverter]::GetBytes(`$Value),0)
    New-ItemProperty -LiteralPath `$Path -Name `$Name -PropertyType DWord -Value `$signedValue -Force -ErrorAction Stop | Out-Null
    `$property=Get-ItemProperty -LiteralPath `$Path -Name `$Name -ErrorAction Stop
    if (`$null -eq `$property -or `$property.PSObject.Properties.Name -notcontains `$Name -or `$null -eq `$property.`$Name) {
        throw "Registry read-back value missing: `$Path\`$Name"
    }
    `$actual=[int64]`$property.`$Name
    if (`$actual -lt [int32]::MinValue -or `$actual -gt [uint32]::MaxValue -or [uint32](`$actual -band [int64]4294967295) -ne `$Value) {
        throw "Registry read-back mismatch: `$Path\`$Name returned `$actual instead of `$Value"
    }
    Write-Host "VERIFIED DWORD: `$Path\`$Name = `$Value" -ForegroundColor Green
}
function Remove-TaC9Value {
    param([string]`$Path,[string]`$Name)
    Add-TaC9BackupEntry `$Path `$Name
    if (Test-Path -LiteralPath `$Path -ErrorAction Stop) {
        `$before=Get-ItemProperty -LiteralPath `$Path -ErrorAction Stop
        if (`$null -ne `$before -and `$before.PSObject.Properties.Name -contains `$Name) {
            Remove-ItemProperty -LiteralPath `$Path -Name `$Name -ErrorAction Stop
        }
        if (Test-Path -LiteralPath `$Path -ErrorAction Stop) {
            `$after=Get-ItemProperty -LiteralPath `$Path -ErrorAction Stop
            if (`$null -ne `$after -and `$after.PSObject.Properties.Name -contains `$Name) {
                throw "Registry removal read-back mismatch: `$Path\`$Name remains present"
            }
        }
    }
    Write-Host "VERIFIED DEFAULT: `$Path\`$Name is absent" -ForegroundColor Yellow
}
function Invoke-TaC9Bcd {
    param([string[]]`$Arguments)
    if (`$Arguments.Count -eq 2 -and `$Arguments[0] -eq '/deletevalue') {
        `$current=@(& bcdedit.exe /enum '{current}' 2>&1)
        if (`$LASTEXITCODE -ne 0) { throw ('BCDEDIT could not inspect the current loader: '+(`$current -join ' ')) }
        `$pattern='(?im)^\s*'+[regex]::Escape(`$Arguments[1])+'\s+'
        if ((`$current -join "`n") -notmatch `$pattern) {
            Write-Host ('VERIFIED DEFAULT: BCD '+`$Arguments[1]+' is already absent') -ForegroundColor Green
            return 0
        }
    }
    Write-Host ('BCDEDIT ' + (`$Arguments -join ' ')) -ForegroundColor Cyan
    `$output=@(& bcdedit.exe @Arguments 2>&1)
    `$nativeExitCode=`$LASTEXITCODE
    if (`$nativeExitCode -ne 0) {
        throw ('BCDEDIT failed (exit '+`$nativeExitCode+'): '+((`$output | ForEach-Object { [string]`$_ }) -join ' '))
    }
    foreach (`$line in `$output) { Write-Host ([string]`$line) }
    return 0
}

Write-Host "TaC9 Advanced Registry Tweak" -ForegroundColor Yellow
Write-Host "Tweak: `$TweakId" -ForegroundColor Cyan
Write-Host "Choice: `$ChoiceLabel" -ForegroundColor Cyan
Write-Host "Backup: `$BackupPath" -ForegroundColor DarkCyan

try {
    switch (`$TweakId) {
        'CSRSS_PRIORITY' {
            `$path = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Image File Execution Options\csrss.exe\PerfOptions'
            `$name = 'CpuPriorityClass'
            if (`$ChoiceValue -eq 'DEFAULT') { Remove-TaC9Value `$path `$name } else { Set-TaC9Dword `$path `$name ([UInt32]`$ChoiceValue) }
        }
        'TSC_SYNC_POLICY' {
            if (`$ChoiceValue -eq 'DEFAULT') { [void](Invoke-TaC9Bcd @('/deletevalue','tscsyncpolicy')) }
            else { [void](Invoke-TaC9Bcd @('/set','tscsyncpolicy',`$ChoiceValue)) }
        }
        'DISABLE_INTERRUPT_STEERING' {
            `$path = 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\kernel'
            `$name = 'InterruptSteeringDisabled'
            if (`$ChoiceValue -eq 'DEFAULT') { Remove-TaC9Value `$path `$name } else { Set-TaC9Dword `$path `$name ([UInt32]`$ChoiceValue) }
        }
        'THREADED_DPC' {
            `$path = 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\kernel'
            `$name = 'ThreadDpcEnable'
            if (`$ChoiceValue -eq 'DEFAULT') { Remove-TaC9Value `$path `$name } else { Set-TaC9Dword `$path `$name ([UInt32]`$ChoiceValue) }
        }
        'IO_LATENCY_CAP' {
            `$path = 'HKLM:\SYSTEM\CurrentControlSet\Services\storport\Parameters'
            `$name = 'IoLatencyCap'
            if (`$ChoiceValue -eq 'DEFAULT') { Remove-TaC9Value `$path `$name } else { Set-TaC9Dword `$path `$name ([UInt32]`$ChoiceValue) }
        }
        'IO_PAGE_LOCK_LIMIT' {
            `$path = 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Memory Management'
            `$name = 'IOPageLockLimit'
            if (`$ChoiceValue -eq 'DEFAULT') { Remove-TaC9Value `$path `$name } else { Set-TaC9Dword `$path `$name ([UInt32]`$ChoiceValue) }
        }
        'QUEUED_PRESENT_LIMIT' {
            `$path = 'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers'
            `$name = 'QueuedPresentLimit'
            if (`$ChoiceValue -eq 'DEFAULT') { Remove-TaC9Value `$path `$name } else { Set-TaC9Dword `$path `$name ([UInt32]`$ChoiceValue) }
        }

        'CORE_ISOLATION_MEMORY_INTEGRITY' {
            # TaC9 V95: selected-card only, no-lock method.
            # This changes Memory Integrity / HVCI and Microsoft Vulnerable Driver Blocklist
            # WITHOUT leaving Windows Security locked by DeviceGuard/PolicyManager policy keys.
            `$ErrorActionPreference = 'SilentlyContinue'

            `$regBackupDir = Join-Path (Split-Path -Parent `$BackupPath) ("TaC9_CoreIsolation_RegBackups_" + (Get-Date -Format 'yyyyMMdd_HHmmss'))
            New-Item -ItemType Directory -Path `$regBackupDir -Force | Out-Null
            foreach (`$regPath in @(
                'HKLM\SOFTWARE\Policies\Microsoft\Windows\DeviceGuard',
                'HKLM\SOFTWARE\Microsoft\PolicyManager\current\device\DeviceGuard',
                'HKLM\SOFTWARE\Microsoft\PolicyManager\current\device\VirtualizationBasedSecurity',
                'HKLM\SYSTEM\CurrentControlSet\Control\DeviceGuard',
                'HKLM\SYSTEM\CurrentControlSet\Control\CI\Config'
            )) {
                try {
                    `$file = Join-Path `$regBackupDir ((`$regPath -replace '[\\/:*?"<>| ]','_') + '.reg')
                    & reg.exe export `$regPath `$file /y | Out-Null
                } catch {}
            }

            Write-Host 'Removing Core Isolation / Device Guard policy locks...' -ForegroundColor Yellow
            foreach (`$kp in @(
                'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DeviceGuard',
                'HKCU:\SOFTWARE\Policies\Microsoft\Windows\DeviceGuard',
                'HKLM:\SOFTWARE\Policies\Microsoft\Windows Defender Security Center\Device security',
                'HKLM:\SOFTWARE\Policies\Microsoft\Windows Defender Security Center\Device Security',
                'HKLM:\SOFTWARE\Microsoft\PolicyManager\current\device\DeviceGuard',
                'HKLM:\SOFTWARE\Microsoft\PolicyManager\current\device\VirtualizationBasedSecurity',
                'HKLM:\SOFTWARE\Microsoft\PolicyManager\default\DeviceGuard',
                'HKLM:\SOFTWARE\Microsoft\PolicyManager\default\VirtualizationBasedSecurity'
            )) {
                try { if (Test-Path -LiteralPath `$kp) { Remove-Item -LiteralPath `$kp -Recurse -Force -ErrorAction SilentlyContinue; Write-Host "Removed policy/cache key: `$kp" -ForegroundColor Yellow } } catch {}
            }

            `$gpBackupDir = Join-Path `$regBackupDir 'GroupPolicy_Backup'
            New-Item -ItemType Directory -Path `$gpBackupDir -Force | Out-Null
            foreach (`$file in @(
                "$env:SystemRoot\System32\GroupPolicy\Machine\Registry.pol",
                "$env:SystemRoot\System32\GroupPolicy\User\Registry.pol"
            )) {
                try {
                    if (Test-Path -LiteralPath `$file) {
                        Copy-Item -LiteralPath `$file -Destination `$gpBackupDir -Force -ErrorAction SilentlyContinue
                        Remove-Item -LiteralPath `$file -Force -ErrorAction SilentlyContinue
                        Write-Host "Removed local policy cache: `$file" -ForegroundColor Yellow
                    }
                } catch {}
            }

            foreach (`$sp in @(
                'HKLM:\SYSTEM\CurrentControlSet\Control\DeviceGuard\Scenarios\HypervisorEnforcedCodeIntegrity',
                'HKLM:\SYSTEM\CurrentControlSet\Control\DeviceGuard\Scenarios\KernelShadowStacks',
                'HKLM:\SYSTEM\ControlSet001\Control\DeviceGuard\Scenarios\HypervisorEnforcedCodeIntegrity',
                'HKLM:\SYSTEM\ControlSet001\Control\DeviceGuard\Scenarios\KernelShadowStacks',
                'HKLM:\SYSTEM\ControlSet002\Control\DeviceGuard\Scenarios\HypervisorEnforcedCodeIntegrity',
                'HKLM:\SYSTEM\ControlSet002\Control\DeviceGuard\Scenarios\KernelShadowStacks'
            )) {
                foreach (`$vn in @('Locked','ManagedByPolicy','WasEnabledBy','DisableHypervisorEnforcedCodeIntegrity','DisableMemoryIntegrity','DisableCoreIsolation')) { Remove-TaC9Value `$sp `$vn }
            }
            foreach (`$dgPath in @(
                'HKLM:\SYSTEM\CurrentControlSet\Control\DeviceGuard',
                'HKLM:\SYSTEM\ControlSet001\Control\DeviceGuard',
                'HKLM:\SYSTEM\ControlSet002\Control\DeviceGuard'
            )) {
                foreach (`$vn in @('Locked','ManagedByPolicy','WasEnabledBy')) { Remove-TaC9Value `$dgPath `$vn }
            }

            if (`$ChoiceValue -eq 'OFF') {
                Set-TaC9Dword 'HKLM:\SYSTEM\CurrentControlSet\Control\DeviceGuard' 'EnableVirtualizationBasedSecurity' 0
                Set-TaC9Dword 'HKLM:\SYSTEM\CurrentControlSet\Control\DeviceGuard' 'RequirePlatformSecurityFeatures' 0
                Set-TaC9Dword 'HKLM:\SYSTEM\CurrentControlSet\Control\DeviceGuard\Scenarios\HypervisorEnforcedCodeIntegrity' 'Enabled' 0
                Set-TaC9Dword 'HKLM:\SYSTEM\CurrentControlSet\Control\DeviceGuard\Scenarios\KernelShadowStacks' 'Enabled' 0
                Set-TaC9Dword 'HKLM:\SYSTEM\CurrentControlSet\Control\CI\Config' 'VulnerableDriverBlocklistEnable' 0
                foreach (`$cs in @('ControlSet001','ControlSet002')) {
                    try {
                        if (Test-Path -LiteralPath "HKLM:\SYSTEM\`$cs") {
                            Set-TaC9Dword "HKLM:\SYSTEM\`$cs\Control\DeviceGuard" 'EnableVirtualizationBasedSecurity' 0
                            Set-TaC9Dword "HKLM:\SYSTEM\`$cs\Control\DeviceGuard" 'RequirePlatformSecurityFeatures' 0
                            Set-TaC9Dword "HKLM:\SYSTEM\`$cs\Control\CI\Config" 'VulnerableDriverBlocklistEnable' 0
                            Set-TaC9Dword "HKLM:\SYSTEM\`$cs\Control\DeviceGuard\Scenarios\HypervisorEnforcedCodeIntegrity" 'Enabled' 0
                            Set-TaC9Dword "HKLM:\SYSTEM\`$cs\Control\DeviceGuard\Scenarios\KernelShadowStacks" 'Enabled' 0
                        }
                    } catch {}
                }
                [void](Invoke-TaC9Bcd @('/set','hypervisorlaunchtype','auto'))
                try { & gpupdate.exe /force | Out-Null } catch {}
                Write-Host 'Core Isolation / Memory Integrity and Microsoft Vulnerable Driver Blocklist set OFF with confirmed policy unlock method. Reboot required.' -ForegroundColor Green
            } elseif (`$ChoiceValue -eq 'ON') {
                Set-TaC9Dword 'HKLM:\SYSTEM\CurrentControlSet\Control\DeviceGuard' 'EnableVirtualizationBasedSecurity' 1
                Set-TaC9Dword 'HKLM:\SYSTEM\CurrentControlSet\Control\DeviceGuard' 'RequirePlatformSecurityFeatures' 1
                Set-TaC9Dword 'HKLM:\SYSTEM\CurrentControlSet\Control\DeviceGuard\Scenarios\HypervisorEnforcedCodeIntegrity' 'Enabled' 1
                Set-TaC9Dword 'HKLM:\SYSTEM\CurrentControlSet\Control\DeviceGuard\Scenarios\KernelShadowStacks' 'Enabled' 1
                Set-TaC9Dword 'HKLM:\SYSTEM\CurrentControlSet\Control\CI\Config' 'VulnerableDriverBlocklistEnable' 1
                [void](Invoke-TaC9Bcd @('/set','hypervisorlaunchtype','auto'))
                try { & gpupdate.exe /force | Out-Null } catch {}
                Write-Host 'Core Isolation / Memory Integrity prerequisites and Microsoft Vulnerable Driver Blocklist set ON without Defender touch. Reboot required.' -ForegroundColor Green
            } else {
                [void](Invoke-TaC9Bcd @('/set','hypervisorlaunchtype','auto'))
                try { & gpupdate.exe /force | Out-Null } catch {}
                Write-Host 'Core Isolation / Memory Integrity policy locks removed. No hard lock applied.' -ForegroundColor Green
            }
            Write-Host "Core Isolation policy backup folder: `$regBackupDir" -ForegroundColor DarkCyan
        }
        default { throw "Unknown tweak id: `$TweakId" }
    }
    Save-TaC9Backup
    Save-TaC9AppliedChoice
    Write-Host "DONE: `$ChoiceLabel applied. Reboot recommended." -ForegroundColor Green

} catch {
    Save-TaC9Backup
    Write-Host "FAILED: `$(`$_.Exception.Message)" -ForegroundColor Red

    exit 1
} finally {
    try { Stop-Transcript | Out-Null } catch {}
}
exit 0
"@
        Set-Content -LiteralPath $runner -Value $cmd -Encoding UTF8 -Force
        return $runner
    } catch {
        throw
        return $null
    }
}

function Start-TaC9AdvancedRegistryRunner {
    param([string]$RunnerPath)
    if (-not (Test-Path -LiteralPath $RunnerPath)) { return }
    $quotedRunner = '"' + ([string]$RunnerPath).Replace('"','\"') + '"'
    $args = "-NoLogo -NoProfile -ExecutionPolicy Bypass -File $quotedRunner"
    try {
        if (Is-Admin) { Start-Process -FilePath "powershell.exe" -ArgumentList $args -WindowStyle Hidden | Out-Null }
        else { Start-Process -FilePath "powershell.exe" -ArgumentList $args -Verb RunAs -WindowStyle Hidden | Out-Null }
    } catch {
        [System.Windows.Forms.MessageBox]::Show("Could not start advanced registry tweak:`n$($_.Exception.Message)","TaC9 Advanced Registry Error","OK","Error") | Out-Null
    }
}

function Invoke-TaC9AdvancedRegistryApply {
    param([object]$Tweak,[string]$ChoiceLabel,[string]$ChoiceValue)
    if (-not $Tweak) { return }
    $warn = "Apply this advanced registry tweak?`n`n$($Tweak.Name)`nChoice: $ChoiceLabel`n`n$($Tweak.Desc)`n`n$($Tweak.Recommended)`n`nThese tweaks are NOT part of Apply All. Apply one at a time and test. Reboot is recommended."
    $answer = [System.Windows.Forms.MessageBox]::Show($warn,"Apply Advanced Registry Tweak",[System.Windows.Forms.MessageBoxButtons]::YesNo,[System.Windows.Forms.MessageBoxIcon]::Warning)
    if ($answer -ne [System.Windows.Forms.DialogResult]::Yes) { return }
    $runner = New-TaC9AdvancedRegistryRunner -TweakId ([string]$Tweak.Id) -ChoiceLabel $ChoiceLabel -ChoiceValue $ChoiceValue
    if ($runner) {
        Set-TaC9AdvancedRegistryState -TweakId ([string]$Tweak.Id) -Label $ChoiceLabel -Value $ChoiceValue
        Start-TaC9AdvancedRegistryRunner -RunnerPath $runner
        $status.Text = "Advanced tweak applying silently: $($Tweak.Name) -> $ChoiceLabel. Done popup will show when finished."
    }
}

function Add-TaC9AdvancedRegistryIntroCard {
    $w = [Math]::Max(760, $cards.ClientSize.Width - 38)
    $p = New-Object TaC9GlassPanelV19
    $p.Size = Sz $w 170
    $p.Margin = New-Object System.Windows.Forms.Padding(8,8,8,8)
    $p.BackColor = [System.Drawing.Color]::FromArgb(4, 10, 24)
    try { $p.GlassAlpha = 178 } catch {}
    Add-TaC9CardGlass $p
    try { Enable-DoubleBuffer $p; Enable-TaC9DoubleBuffer $p } catch {}

    $l = New-Object System.Windows.Forms.Label
    $l.Text = "Advanced Registry Tweaks"
    $l.Font = FontT 15 ([System.Drawing.FontStyle]::Bold)
    $l.ForeColor = $script:TaC9Yellow
    $l.BackColor = [System.Drawing.Color]::Transparent
    $l.Location = Pt 18 14
    $l.Size = Sz ([Math]::Max(520, $w - 40)) 30
    $p.Controls.Add($l)

    $d = New-Object System.Windows.Forms.Label
    $d.Text = "READ ADVANCED SETTINGS FIRST. These are optional max-performance tweaks and are NOT included in normal Apply All / Set 1 / Set 2 / Set 3. TaC-_-9s recommended values are listed on each card. Apply one setting at a time, test, and reboot when required. Each apply writes a backup into Logs and has a Default / Delete option where possible."
    $d.Font = FontT 10
    $d.ForeColor = [System.Drawing.Color]::FromArgb(235,246,255)
    $d.BackColor = [System.Drawing.Color]::Transparent
    $d.Location = Pt 18 52
    $d.Size = Sz ([Math]::Max(600, $w - 40)) 68
    $p.Controls.Add($d)

    $n = New-Object System.Windows.Forms.Label
    $n.Text = "Start with recommended values only. If stutter, lag, input issues, or weird behavior appears, restore Default and reboot."
    $n.Font = FontT 9.5 ([System.Drawing.FontStyle]::Bold)
    $n.ForeColor = [System.Drawing.Color]::FromArgb(255,225,70)
    $n.BackColor = [System.Drawing.Color]::Transparent
    $n.Location = Pt 18 124
    $n.Size = Sz ([Math]::Max(600, $w - 40)) 28
    $p.Controls.Add($n)

    $cards.Controls.Add($p)
}

function Add-TaC9AdvancedRegistryCard {
    param([object]$tweak)
    $w = [Math]::Max(760, $cards.ClientSize.Width - 38)
    $panel = New-Object TaC9GlassPanelV19
    $panel.Size = Sz $w 280
    $panel.Margin = New-Object System.Windows.Forms.Padding(8,8,8,6)
    $panel.BackColor = [System.Drawing.Color]::FromArgb(4,10,24)
    try { $panel.GlassAlpha = 174 } catch {}
    Add-TaC9CardGlass $panel
    try { Enable-DoubleBuffer $panel; Enable-TaC9DoubleBuffer $panel } catch {}

    $name = New-Object System.Windows.Forms.Label
    $name.Text = [string]$tweak.Name
    $name.Font = FontT 13 ([System.Drawing.FontStyle]::Bold)
    $name.ForeColor = $script:TaC9Yellow
    $name.BackColor = [System.Drawing.Color]::Transparent
    $name.Location = Pt 18 12
    $name.Size = Sz ([Math]::Max(420, $w - 260)) 28
    $name.Anchor = 'Top,Left,Right'
    $panel.Controls.Add($name)

    $desc = New-Object System.Windows.Forms.Label
    $desc.Text = [string]$tweak.Desc
    $desc.Font = FontT 9.5
    $desc.ForeColor = [System.Drawing.Color]::FromArgb(235,246,255)
    $desc.BackColor = [System.Drawing.Color]::Transparent
    $desc.Location = Pt 18 44
    $desc.Size = Sz ([Math]::Max(500, $w - 36)) 58
    $desc.Anchor = 'Top,Left,Right'
    $panel.Controls.Add($desc)

    $rec = New-Object System.Windows.Forms.Label
    $rec.Text = [string]$tweak.Recommended
    $rec.Font = FontT 9.2 ([System.Drawing.FontStyle]::Bold)
    $rec.ForeColor = [System.Drawing.Color]::FromArgb(255,225,70)
    $rec.BackColor = [System.Drawing.Color]::Transparent
    $rec.Location = Pt 18 108
    $rec.Size = Sz ([Math]::Max(500, $w - 36)) 40
    $rec.Anchor = 'Top,Left,Right'
    $panel.Controls.Add($rec)

    $combo = New-Object System.Windows.Forms.ComboBox
    $combo.DropDownStyle = [System.Windows.Forms.ComboBoxStyle]::DropDownList
    $combo.Font = FontT 10
    $combo.BackColor = [System.Drawing.Color]::FromArgb(4,10,24)
    $combo.ForeColor = $script:TaC9Text
    $combo.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
    $combo.Location = Pt 18 160
    $combo.Size = Sz ([Math]::Max(300, $w - 466)) 34
    $combo.Anchor = 'Top,Left,Right'
    foreach ($opt in @($tweak.Options)) { [void]$combo.Items.Add([string]$opt.Label) }
    if ($combo.Items.Count -gt 0) { $combo.SelectedIndex = 0 }
    $panel.Controls.Add($combo)

    $current = New-Object System.Windows.Forms.Label
    $current.Font = FontT 9 ([System.Drawing.FontStyle]::Bold)
    $current.BackColor = [System.Drawing.Color]::Transparent
    $current.Location = Pt 18 204
    $current.Size = Sz ([Math]::Max(500, $w - 36)) 34
    $current.Anchor = 'Top,Left,Right'
    $panel.Controls.Add($current)

    $refreshLive = {
        param([bool]$Force = $false)
        if ($Force) { Clear-TaC9LiveStateCache }
        $liveChoice = Get-TaC9AdvancedRegistryLiveChoice -Tweak $tweak
        if ($liveChoice.Available) {
            $current.Text = 'LIVE CURRENT: ' + [string]$liveChoice.Label
            $current.ForeColor = if ([string]$liveChoice.Value -eq 'MIXED') { [System.Drawing.Color]::FromArgb(255,202,28) } else { [System.Drawing.Color]::FromArgb(90,205,255) }
            for ($i = 0; $i -lt @($tweak.Options).Count; $i++) {
                if ([string]$tweak.Options[$i].Value -ieq [string]$liveChoice.Value) {
                    $combo.SelectedIndex = $i
                    break
                }
            }
            $current.Tag = $liveChoice
            $current.Text += ' | Read directly from Windows'
        } else {
            $current.Text = 'LIVE CURRENT: Unavailable - ' + [string]$liveChoice.Detail
            $current.ForeColor = [System.Drawing.Color]::FromArgb(220,120,120)
        }
    }.GetNewClosure()

    $apply = New-Object System.Windows.Forms.Button
    $apply.Text = 'APPLY CHOICE'
    $apply.Font = FontT 8.8 ([System.Drawing.FontStyle]::Bold)
    $apply.Size = Sz 128 40
    $apply.Location = Pt ($w - 432) 158
    $apply.Anchor = 'Top,Right'
    $apply.BackColor = [System.Drawing.Color]::FromArgb(3,5,9)
    $apply.ForeColor = $script:TaC9Yellow
    $apply.FlatStyle = 'Flat'
    $apply.FlatAppearance.BorderColor = $script:TaC9Yellow
    $apply.FlatAppearance.BorderSize = 2
    $apply.Tag = [PSCustomObject]@{Tweak=$tweak; Combo=$combo; CurrentLabel=$current}
    $apply.Add_Click({
        $data = $this.Tag
        $tw = $data.Tweak
        $cb = $data.Combo
        $label = [string]$cb.SelectedItem
        $opt = @($tw.Options | Where-Object { [string]$_.Label -eq $label } | Select-Object -First 1)
        if (-not $opt) { return }
        Invoke-TaC9AdvancedRegistryApply -Tweak $tw -ChoiceLabel ([string]$opt[0].Label) -ChoiceValue ([string]$opt[0].Value)
        $data.CurrentLabel.Text = 'LIVE CURRENT: apply requested; click REFRESH LIVE after the completion popup.'
        $data.CurrentLabel.ForeColor = [System.Drawing.Color]::FromArgb(255,202,28)
    })
    $panel.Controls.Add($apply)

    $restore = New-Object System.Windows.Forms.Button
    $restore.Text = 'RESTORE DEFAULT'
    $restore.Font = FontT 8.2 ([System.Drawing.FontStyle]::Bold)
    $restore.Size = Sz 136 40
    $restore.Location = Pt ($w - 296) 158
    $restore.Anchor = 'Top,Right'
    $restore.BackColor = [System.Drawing.Color]::FromArgb(35,35,45)
    $restore.ForeColor = $script:TaC9Text
    $restore.FlatStyle = 'Flat'
    $restore.FlatAppearance.BorderColor = [System.Drawing.Color]::FromArgb(255,202,28)
    $restore.FlatAppearance.BorderSize = 1
    $restore.Tag = [PSCustomObject]@{Tweak=$tweak; CurrentLabel=$current}
    $restore.Add_Click({
        $data = $this.Tag
        Invoke-TaC9AdvancedRegistryApply -Tweak $data.Tweak -ChoiceLabel 'Default / Delete setting' -ChoiceValue 'DEFAULT'
        $data.CurrentLabel.Text = 'LIVE CURRENT: restore requested; click REFRESH LIVE after the completion popup.'
        $data.CurrentLabel.ForeColor = [System.Drawing.Color]::FromArgb(255,202,28)
    })
    $panel.Controls.Add($restore)

    $refresh = New-Object System.Windows.Forms.Button
    $refresh.Text = 'REFRESH LIVE'
    $refresh.Font = FontT 8.5 ([System.Drawing.FontStyle]::Bold)
    $refresh.Size = Sz 136 40
    $refresh.Location = Pt ($w - 152) 158
    $refresh.Anchor = 'Top,Right'
    $refresh.BackColor = [System.Drawing.Color]::FromArgb(3,5,9)
    $refresh.ForeColor = [System.Drawing.Color]::FromArgb(120,215,255)
    $refresh.FlatStyle = 'Flat'
    $refresh.FlatAppearance.BorderColor = [System.Drawing.Color]::FromArgb(0,174,255)
    $refresh.FlatAppearance.BorderSize = 1
    $refresh.Add_Click({ & $refreshLive $true }.GetNewClosure())
    $panel.Controls.Add($refresh)

    $reb = New-Object System.Windows.Forms.Label
    $reb.Text = 'REBOOT RECOMMENDED - ADVANCED ONLY - NOT INCLUDED IN APPLY ALL'
    $reb.Font = FontT 8.4 ([System.Drawing.FontStyle]::Bold)
    $reb.ForeColor = [System.Drawing.Color]::FromArgb(255,225,70)
    $reb.BackColor = [System.Drawing.Color]::Transparent
    $reb.Location = Pt 18 246
    $reb.Size = Sz ([Math]::Max(500, $w - 40)) 20
    $reb.Anchor = 'Top,Left,Right'
    $panel.Controls.Add($reb)

    & $refreshLive $false
    $cards.Controls.Add($panel)
}

function Add-TaC9AdvancedRegistrySection {
    Add-TaC9AdvancedRegistryIntroCard
    foreach ($tw in @($script:TaC9AdvancedRegistryTweaks)) { Add-TaC9AdvancedRegistryCard -tweak $tw }
}


# V16: Windows Optimization switch toggles with stable styling. First tweak creates a restore point.
# SELECTED = included when using APPLY SELECTED CARDS. SKIPPED = ignored. SKIPPED does not revert existing Windows changes.
$script:TaC9ToggleStatePath = Join-Path $LogsDir "TaC9_Windows_Toggle_State.json"
$script:TaC9ToggleStates = @{}

function Initialize-TaC9ToggleStates {
    try {
        if (Test-Path -LiteralPath $script:TaC9ToggleStatePath) {
            $raw = Get-Content -LiteralPath $script:TaC9ToggleStatePath -Raw -ErrorAction SilentlyContinue
            if (-not [string]::IsNullOrWhiteSpace($raw)) {
                $obj = $raw | ConvertFrom-Json -ErrorAction SilentlyContinue
                if ($obj) {
                    foreach ($p in $obj.PSObject.Properties) {
                        $script:TaC9ToggleStates[[string]$p.Name] = [bool]$p.Value
                    }
                }
            }
        }
    } catch {}

    foreach ($item in $script:Items) {
        $k = [string]$item.Order
        if (-not $script:TaC9ToggleStates.ContainsKey($k)) {
            $defaultSelected = $true
            try {
                if ($item.PSObject.Properties.Match('DefaultSelected').Count -gt 0) { $defaultSelected = [bool]$item.DefaultSelected }
            } catch {}
            $script:TaC9ToggleStates[$k] = $defaultSelected
        }
    }
    Save-TaC9ToggleStates
}

function Save-TaC9ToggleStates {
    try {
        $o = [ordered]@{}
        foreach ($item in ($script:Items | Sort-Object Order)) {
            $k = [string]$item.Order
            $o[$k] = [bool]$script:TaC9ToggleStates[$k]
        }
        ($o | ConvertTo-Json) | Set-Content -LiteralPath $script:TaC9ToggleStatePath -Encoding UTF8
    } catch {}
}

function Get-TaC9ToggleState {
    param([int]$Order)
    $k = [string]$Order
    if (-not $script:TaC9ToggleStates.ContainsKey($k)) {
        $defaultSelected = $true
        try {
            $matchItem = @($script:Items | Where-Object { [int]$_.Order -eq [int]$Order } | Select-Object -First 1)
            if ($matchItem -and $matchItem[0].PSObject.Properties.Match('DefaultSelected').Count -gt 0) { $defaultSelected = [bool]$matchItem[0].DefaultSelected }
        } catch {}
        $script:TaC9ToggleStates[$k] = $defaultSelected
    }
    return [bool]$script:TaC9ToggleStates[$k]
}

function Set-TaC9ToggleState {
    param([int]$Order, [bool]$Value)
    $script:TaC9ToggleStates[[string]$Order] = $Value
    Save-TaC9ToggleStates
}

function Style-TaC9ToggleButton {
    param([System.Windows.Forms.Control]$Button, [bool]$IsOn)
    try {
        $isOnProp = $null
        try { $isOnProp = $Button.GetType().GetProperty("IsOn") } catch {}
        if ($isOnProp -ne $null) {
            try { $isOnProp.SetValue($Button, [bool]$IsOn, $null) } catch { try { $Button.IsOn = $IsOn } catch {} }
            $Button.Cursor = [System.Windows.Forms.Cursors]::Hand
            try { $Button.Font = FontT 10 ([System.Drawing.FontStyle]::Bold) } catch {}
            $Button.Invalidate()
            return
        }

        # Fallback styling if the custom switch control cannot load.
        $Button.FlatStyle = "Flat"
        $Button.Cursor = [System.Windows.Forms.Cursors]::Hand
        $Button.Font = FontT 10.5 ([System.Drawing.FontStyle]::Bold)
        $Button.FlatAppearance.BorderSize = 2
        if ($IsOn) {
            $Button.Text = "SELECTED"
            $Button.BackColor = [System.Drawing.Color]::FromArgb(3,5,9)
            $Button.ForeColor = $script:TaC9Yellow
            $Button.FlatAppearance.BorderColor = $script:TaC9Yellow
        } else {
            $Button.Text = "SKIPPED"
            $Button.BackColor = [System.Drawing.Color]::FromArgb(45, 50, 62)
            $Button.ForeColor = [System.Drawing.Color]::FromArgb(220,220,220)
            $Button.FlatAppearance.BorderColor = [System.Drawing.Color]::FromArgb(120,125,140)
        }
    } catch {}
}


function Sort-TaC9ItemsForRun {
    param([object[]]$Items, [bool]$CleanupLast = $false)
    if ($Items -eq $null) { return @() }
    if ($CleanupLast) {
        return @($Items | Sort-Object @{ Expression = { if ([int]$_.Order -eq 6) { 999 } else { [int]$_.Order } } }, @{ Expression = { [int]$_.Order } })
    }
    return @($Items | Sort-Object Order)
}

function New-TaC9ApplySelectedScript {
    param(
        [string]$ProgressPath = $null,
        [object[]]$SelectedItems = $null,
        [string]$RunLabel = "Selected Cards",
        [bool]$ForceExtraRestorePoint = $false,
        [bool]$CleanupLast = $false,
        [bool]$AskImageRepairAfterCleanup = $false
    )

    if ($SelectedItems -ne $null -and @($SelectedItems).Count -gt 0) {
        $selected = @(Sort-TaC9ItemsForRun -Items $SelectedItems -CleanupLast $CleanupLast)
    } else {
        $selected = @(Sort-TaC9ItemsForRun -Items @($script:Items | Where-Object { -not $_.SoloOnly -and (Get-TaC9ToggleState ([int]$_.Order)) }) -CleanupLast $CleanupLast)
    }
    if ($selected.Count -lt 1) { return $null }
    if ($selected.Count -gt 1 -and @($selected | Where-Object { [int]$_.Order -eq 38 }).Count) { throw 'Apply the Original power plan on its own. Choose Power Plan V2 for grouped settings.' }

    $runner = Join-Path $LogsDir "00_APPLY_ENABLED_TWEAKS.ps1"
    try { if (Test-Path -LiteralPath $runner) { Remove-Item -LiteralPath $runner -Force -ErrorAction SilentlyContinue } } catch {}
    if ([string]::IsNullOrWhiteSpace($ProgressPath)) {
        $ProgressPath = Join-Path $LogsDir "00_APPLY_ENABLED_PROGRESS.txt"
    }

    $stepLines = New-Object System.Collections.Generic.List[string]
    foreach ($it in $selected) {
        $n = ([string]("{0}. {1}" -f $it.Order, $it.Name)).Replace("'", "''")
        $sc = ([string]$it.Script).Replace("'", "''")
        $stepLines.Add("    @{Name='$n'; Script='$sc'}") | Out-Null
    }
    $stepsText = ($stepLines -join ",`r`n")
    $scriptDirLiteral = ([string]$ScriptsDir).Replace("'", "''")
    $progressLiteral = ([string]$ProgressPath).Replace("'", "''")
    $runLabelLiteral = ([string]$RunLabel).Replace("'", "''")
    $bundleRootLiteral = ([string](TaC9-FindRoot -Start $AppRoot)).Replace("'", "''")
    $forceExtraRestoreLiteral = if ($ForceExtraRestorePoint) { '$true' } else { '$false' }
    $askImageRepairLiteral = if ($AskImageRepairAfterCleanup) { '$true' } else { '$false' }
    $imageChoiceLiteral = ([string]($ProgressPath + ".image_repair_choice.txt")).Replace("'", "''")

    $content = @"
# ============================================================
# TaC9 Apply Selected Cards - auto-created by Windows app toggles
# V57: Silent runner. Set 3 is Windows Settings Performance; Image Repair cards are solo-only and excluded from apply buttons
# ============================================================
`$ErrorActionPreference = "Continue"
`$ScriptDir = '$scriptDirLiteral'
`$BundleRoot = '$bundleRootLiteral'
`$env:TAC9_BUNDLE_ROOT = '$bundleRootLiteral'
`$AppRoot = Split-Path -Parent `$ScriptDir
`$LogsDir = Join-Path `$AppRoot "Logs"
if (-not (Test-Path -LiteralPath `$LogsDir)) { New-Item -ItemType Directory -Path `$LogsDir -Force | Out-Null }
`$ProgressFile = '$progressLiteral'
`$RunLabel = '$runLabelLiteral'
`$ForceExtraRestorePoint = $forceExtraRestoreLiteral
`$AskImageRepairAfterCleanup = $askImageRepairLiteral
`$ImageRepairChoiceFile = '$imageChoiceLiteral'
`$MasterLog = Join-Path `$LogsDir ("00_APPLY_SELECTED_" + (Get-Date -Format "yyyyMMdd_HHmmss") + ".log")

function Write-TaC9Progress {
    param([string]`$State,[int]`$Index,[int]`$Total,[string]`$Message)
    try {
        `$safe = ([string]`$Message).Replace([string][char]13, ' ').Replace([string][char]10, ' ').Replace('|', ' ')
        `$line = ("{0}|{1}|{2}|{3}" -f `$State, `$Index, `$Total, `$safe) + [Environment]::NewLine
        `$bytes = [Text.UTF8Encoding]::new(`$false).GetBytes(`$line)
        for (`$attempt=0; `$attempt -lt 8; `$attempt++) {
            try {
                `$stream=[IO.FileStream]::new(`$ProgressFile,[IO.FileMode]::Append,[IO.FileAccess]::Write,[IO.FileShare]::ReadWrite)
                try { `$stream.Write(`$bytes,0,`$bytes.Length); `$stream.Flush() } finally { `$stream.Dispose() }
                break
            } catch { if (`$attempt -ge 7) { throw }; Start-Sleep -Milliseconds (20 * (`$attempt + 1)) }
        }
    } catch {}
}

try { "INIT|0|0|Starting TaC9 selected cards..." | Set-Content -LiteralPath `$ProgressFile -Encoding UTF8 -Force } catch {}
try { if (Test-Path -LiteralPath `$ImageRepairChoiceFile) { Remove-Item -LiteralPath `$ImageRepairChoiceFile -Force -ErrorAction SilentlyContinue } } catch {}
try { `$oldSfcChoice = `$ProgressFile + ".sfc_choice.txt"; if (Test-Path -LiteralPath `$oldSfcChoice) { Remove-Item -LiteralPath `$oldSfcChoice -Force -ErrorAction SilentlyContinue } } catch {}
try { Start-Transcript -Path `$MasterLog -Force | Out-Null } catch {}

trap {
    `$fatalMsg = `$_.Exception.Message
    try { Write-TaC9Progress "FAIL" 0 1 ("Fatal runner error: " + `$fatalMsg) } catch {}
    try { Add-Content -LiteralPath `$MasterLog -Value ("FATAL: " + `$fatalMsg) -Encoding UTF8 -Force } catch {}
    try { Stop-Transcript | Out-Null } catch {}
    exit 99
}

`$steps = @(
$stepsText
)
`$total = @(`$steps).Count
Write-TaC9Progress "START" 0 `$total ("Preparing to apply " + `$RunLabel + " - " + `$total + " Windows tweak pack(s)...")

Write-Host "============================================================" -ForegroundColor Cyan
Write-Host ("TaC9 APPLY: " + `$RunLabel) -ForegroundColor Cyan
Write-Host "============================================================" -ForegroundColor Cyan
Write-Host "Only selected Windows Opti card(s) are running silently. No visible PowerShell windows are needed." -ForegroundColor Yellow
Write-Host "One restore point is created only before the first tweak. Later solo/apply runs skip extra restore points." -ForegroundColor Yellow
Write-Host "Reboot after everything finishes." -ForegroundColor Yellow
Write-Host ""

# Restore point safety step. V90 verifies a new restore point appears and bypasses Windows 24-hour throttle.
`$TaC9RestoreFlag = Join-Path `$LogsDir 'TaC9_First_Tweak_Restore_Point_Created.flag'
`$TaC9RestoreHistory = Join-Path `$LogsDir 'TaC9_Restore_Point_History.log'
`$TaC9NeedsFirstRestore = -not (Test-Path -LiteralPath `$TaC9RestoreFlag)
`$TaC9ShouldCreateRestore = `$TaC9NeedsFirstRestore
if (`$TaC9ShouldCreateRestore) {
    `$restoreReason = 'before the first tweak'
    Write-TaC9Progress "RESTORE" 0 `$total ("Creating and verifying Windows restore point " + `$restoreReason + "...")
    Write-Host ("Creating and verifying Windows restore point " + `$restoreReason + "...") -ForegroundColor Yellow
    try {
        `$rpDrive = (`$env:SystemDrive + '\')
        try { New-Item -Path 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\SystemRestore' -Force | Out-Null } catch {}
        try { Set-ItemProperty -Path 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\SystemRestore' -Name 'SystemRestorePointCreationFrequency' -Type DWord -Value 0 -Force -ErrorAction SilentlyContinue } catch {}
        try { Enable-ComputerRestore -Drive `$rpDrive -ErrorAction SilentlyContinue | Out-Null } catch {}
        try { Set-Service -Name VSS -StartupType Manual -ErrorAction SilentlyContinue; Start-Service -Name VSS -ErrorAction SilentlyContinue } catch {}
        try { Set-Service -Name swprv -StartupType Manual -ErrorAction SilentlyContinue; Start-Service -Name swprv -ErrorAction SilentlyContinue } catch {}
        `$beforeSeq = `$null
        try { `$beforeSeq = (Get-ComputerRestorePoint | Sort-Object SequenceNumber -Descending | Select-Object -First 1).SequenceNumber } catch {}
        `$rpPrefix = 'TaC9 Before Optimization '
        `$rpName = `$rpPrefix + (Get-Date -Format 'yyyy-MM-dd HH:mm:ss')
        `$oldWarningPreference = `$WarningPreference
        try { `$WarningPreference = 'Stop'; Checkpoint-Computer -Description `$rpName -RestorePointType 'MODIFY_SETTINGS' -ErrorAction Stop } catch { `$rpWarn = `$_.Exception.Message; Write-Host ('Restore point command warning/error: ' + `$rpWarn) -ForegroundColor Yellow } finally { `$WarningPreference = `$oldWarningPreference }
        Start-Sleep -Seconds 2
        `$latest = `$null
        try { `$latest = Get-ComputerRestorePoint | Sort-Object SequenceNumber -Descending | Select-Object -First 1 } catch {}
        `$verified = `$false
        try { if (`$latest -and (`$null -eq `$beforeSeq -or [int]`$latest.SequenceNumber -gt [int]`$beforeSeq)) { `$verified = `$true } } catch {}
        if (`$verified) {
            `$rpLine = 'Created/verified: ' + (Get-Date).ToString('yyyy-MM-dd HH:mm:ss') + ' | ' + `$rpName + ' | Sequence=' + `$latest.SequenceNumber
            `$rpLine | Set-Content -LiteralPath `$TaC9RestoreFlag -Encoding UTF8 -Force
            try { Add-Content -LiteralPath `$TaC9RestoreHistory -Value `$rpLine -Encoding UTF8 -Force } catch {}
            Write-TaC9Progress "RESTORE_OK" 0 `$total ("Restore point verified. Sequence=" + `$latest.SequenceNumber + ". Starting tweaks...")
            Write-Host ("Restore point verified. Sequence=" + `$latest.SequenceNumber) -ForegroundColor Green
        } else {
            `$desc = if (`$latest) { [string]`$latest.Description } else { 'none' }
            `$seq = if (`$latest) { [string]`$latest.SequenceNumber } else { 'none' }
            `$rpLine = 'NOT VERIFIED: ' + (Get-Date).ToString('yyyy-MM-dd HH:mm:ss') + ' | Latest=' + `$desc + ' | Sequence=' + `$seq
            try { Add-Content -LiteralPath `$TaC9RestoreHistory -Value `$rpLine -Encoding UTF8 -Force } catch {}
            Write-TaC9Progress "RESTORE_WARN" 0 `$total "Restore point command ran but no NEW restore point was verified. Continuing and logging."
            Write-Host "Restore point command ran but no NEW restore point was verified. Continuing and logging." -ForegroundColor Yellow
        }
    } catch {
        `$msg = `$_.Exception.Message
        `$rpLine = 'FAILED: ' + (Get-Date).ToString('yyyy-MM-dd HH:mm:ss') + ' | ' + `$msg
        try { Add-Content -LiteralPath `$TaC9RestoreHistory -Value `$rpLine -Encoding UTF8 -Force } catch {}
        Write-TaC9Progress "RESTORE_WARN" 0 `$total ("Restore point failed or System Restore is off. Continuing: " + `$msg)
        Write-Host ("Restore point failed or System Restore is off. Continuing: " + `$msg) -ForegroundColor Yellow
    }
} else {
    Write-TaC9Progress "RESTORE_OK" 0 `$total "First restore point already exists. Extra restore point skipped for this run."
}

function Read-TaC9SelectedImageOutput {
    param([string]`$Path)

    try {
        if (-not (Test-Path -LiteralPath `$Path -PathType Leaf)) { return '' }
        `$stream = [IO.FileStream]::new(`$Path,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::ReadWrite)
        try {
            `$memory = New-Object IO.MemoryStream
            try { `$stream.CopyTo(`$memory); `$bytes = `$memory.ToArray() } finally { `$memory.Dispose() }
        } finally { `$stream.Dispose() }

        if (`$bytes.Length -ge 2 -and `$bytes[0] -eq 0xFF -and `$bytes[1] -eq 0xFE) { return [Text.Encoding]::Unicode.GetString(`$bytes,2,`$bytes.Length-2) }
        if (`$bytes.Length -ge 2 -and `$bytes[0] -eq 0xFE -and `$bytes[1] -eq 0xFF) { return [Text.Encoding]::BigEndianUnicode.GetString(`$bytes,2,`$bytes.Length-2) }
        if (`$bytes.Length -ge 3 -and `$bytes[0] -eq 0xEF -and `$bytes[1] -eq 0xBB -and `$bytes[2] -eq 0xBF) { return [Text.Encoding]::UTF8.GetString(`$bytes,3,`$bytes.Length-3) }

        return ([Text.Encoding]::UTF8.GetString(`$bytes)).Replace([string][char]0, '')
    } catch { return '' }
}

function Get-TaC9SelectedImagePercent {
    param([string]`$Text)

    try {
        `$matches = [regex]::Matches([string]`$Text, '([0-9]{1,3}(?:\.[0-9]+)?)\s*%')
        if (`$matches.Count -lt 1) { return `$null }
        `$match = `$matches[`$matches.Count - 1]
        `$value = 0.0
        if (-not [double]::TryParse(
            `$match.Groups[1].Value,
            [Globalization.NumberStyles]::Float,
            [Globalization.CultureInfo]::InvariantCulture,
            [ref]`$value)) { return `$null }
        if (`$value -lt 0.0 -or `$value -gt 100.0) { return `$null }
        return [PSCustomObject]@{
            Value = [double]`$value
            Text = ([double]`$value).ToString('0.0',[Globalization.CultureInfo]::InvariantCulture)
        }
    } catch { return `$null }
}

function Wait-TaC9SelectedImageExitTick {
    param([object]`$Process,[int]`$Milliseconds = 250)

    if (`$null -eq `$Process) { return `$true }
    try { return [bool]`$Process.WaitForExit([Math]::Max(0,`$Milliseconds)) } catch {}
    try { `$Process.Refresh(); return [bool]`$Process.HasExited } catch {}
    try { return (`$null -eq (Get-Process -Id ([int]`$Process.Id) -ErrorAction SilentlyContinue)) } catch { return `$true }
}

function Test-TaC9SelectedImageCompletionMarker {
    param([string]`$Text,[ValidateSet('DISM','SFC')][string]`$Phase)

    if ([string]::IsNullOrWhiteSpace(`$Text)) { return `$false }
    if (`$Phase -eq 'DISM') {
        # ScanHealth also writes "The operation completed successfully." Only
        # RestoreHealth's specific final line can finish the standalone DISM card.
        return [bool]([string]`$Text -match '(?im)^\s*The restore operation completed successfully\.\s*`$')
    }
    return [bool]([string]`$Text -match '(?i)Verification\s+100%\s+complete|Windows Resource Protection (?:did not find any integrity violations|found corrupt files|could not perform the requested operation)')
}

function Get-TaC9NativeRepairVerdict {
    param([ValidateSet('DISM','SFC')][string]`$Phase, [string]`$Text, [int]`$ExitCode)
    # SFC can emit UTF-16 characters through a PowerShell host/transcript.
    `$textClean = ([string]`$Text).Replace([string][char]0, '')
    `$t = (`$textClean -replace '\s+', ' ').Trim()
    if (`$Phase -eq 'SFC') {
        if (`$t -match '(?i)found corrupt files but was unable to fix some|unable to fix some of them') {
            return 'SFC RESULT: VIOLATIONS REMAIN - Windows found corrupt files but could not repair all of them.'
        }
        if (`$t -match '(?i)Windows Resource Protection could not|could not perform the requested operation') {
            return 'SFC RESULT: SCAN FAILED - Windows could not complete the system-file scan. Open Logs for details.'
        }
        if (`$ExitCode -eq 0 -and `$t -match '(?i)found corrupt files and successfully repaired them') {
            return 'SFC RESULT: REPAIRED - Windows found corrupt system files and successfully repaired them. Restart the PC.'
        }
        if (`$ExitCode -eq 0 -and `$t -match '(?i)Windows Resource Protection did not find any integrity violations') {
            return 'SFC RESULT: CLEAN - Windows found no integrity violations. No system-file repair was needed.'
        }
        if (`$ExitCode -ne 0) { return ('SFC RESULT: SCAN FAILED - SFC exited with code ' + `$ExitCode + '. Open Logs for details.') }
        return 'SFC RESULT: COMPLETED - SFC finished, but its corruption and repair result could not be read. Open Logs for the Windows output.'
    }
    # Only a successful ScanHealth baseline can establish the before-repair state.
    `$scan = [regex]::Match(`$textClean, '(?s)TAC9_SCANHEALTH_BEGIN\s*(.*?)TAC9_SCANHEALTH_END:([0-9-]+)')
    `$restore = [regex]::Match(`$textClean, '(?s)TAC9_RESTOREHEALTH_BEGIN\s*(.*)')
    `$restoreText = if (`$restore.Success) { `$restore.Groups[1].Value } else { `$textClean }
    `$restoreNormalized = (`$restoreText -replace '\s+', ' ').Trim()
    `$errorMatch = [regex]::Match(`$restoreText, '(?im)^\s*Error:\s*(0x[0-9a-f]+|[0-9]+)\b')
    `$errorCode = ''
    if (`$errorMatch.Success) {
        `$rawCode = `$errorMatch.Groups[1].Value
        if (`$rawCode -match '^0x') { `$errorCode = '0x' + `$rawCode.Substring(2).ToUpperInvariant() }
        else { `$errorCode = `$rawCode }
    } elseif (`$ExitCode -notin @(0,3010)) {
        # Process.ExitCode exposes HRESULTs as signed Int32 values. Preserve the
        # original 32 bits so the displayed code matches Windows documentation.
        if (`$ExitCode -lt 0) { `$errorCode = '0x{0:X8}' -f [BitConverter]::ToUInt32([BitConverter]::GetBytes(`$ExitCode),0) }
        else { `$errorCode = [string]`$ExitCode }
    }
    `$missingSource = `$errorCode -in @('0x800F0915','0x800F081F') -or `$restoreNormalized -match '(?i)source files could not be found|repair content could not be found'
    if (`$ExitCode -notin @(0,3010) -or `$errorMatch.Success -or `$missingSource -or `$restoreNormalized -match '(?i)DISM failed|failed processing command') {
        `$errorPrefix = if (`$errorCode) { 'Error ' + `$errorCode + ': ' } else { '' }
        if (`$missingSource) {
            return ('DISM RESULT: REPAIR FAILED - ' + `$errorPrefix + 'Windows could not find the repair files it needs. Check Windows Update access or provide a matching Windows repair source, then run DISM and SFC again.')
        }
        return ('DISM RESULT: REPAIR FAILED - ' + `$errorPrefix + 'Windows could not complete the component-store repair. Open Logs for the Windows error and repair details.')
    }
    if (`$restoreNormalized -notmatch '(?i)The restore operation completed successfully') {
        return 'DISM RESULT: UNCLEAR - Windows did not return a recognized RestoreHealth completion result. Open Logs for details.'
    }
    `$restartNote = if (`$ExitCode -eq 3010) { ' Restart Windows to finish the repair.' } else { '' }
    if (`$scan.Success -and `$scan.Groups[2].Value -eq '0') {
        `$before = `$scan.Groups[1].Value -replace '\s+', ' '
        if (`$before -match '(?i)The component store is repairable\.|component store corruption was detected|The component store is corrupted') {
            return ('DISM RESULT: REPAIRED - ScanHealth found component-store corruption and RestoreHealth completed successfully.' + `$restartNote)
        }
        if (`$before -match '(?i)No component store corruption detected\.') {
            return ('DISM RESULT: CLEAN - ScanHealth found no component-store corruption and RestoreHealth completed successfully.' + `$restartNote)
        }
    }
    return ('DISM RESULT: COMPLETED - RestoreHealth succeeded, but the scan did not establish whether corruption was present before repair.' + `$restartNote)
}

function Get-TaC9SelectedImageResult {
    param([string]`$Text,[ValidateSet('DISM','SFC')][string]`$Phase,[int]`$ExitCode)
    `$allText = ([string]`$Text).Replace([string][char]0, '')
    `$verdicts = [regex]::Matches(`$allText, '(?im)^\s*(' + `$Phase + ' RESULT:[^\r\n]+)')
    if (`$verdicts.Count -gt 0) {
        `$latest = `$verdicts[`$verdicts.Count-1].Groups[1].Value.Trim()
        if (`$ExitCode -notin @(0,3010) -and `$latest -match 'RESULT:\s*(CLEAN|REPAIRED|COMPLETED|FILES REPAIRED|CORRUPTION REPAIRED)\b') {
            return Get-TaC9NativeRepairVerdict -Phase `$Phase -Text `$allText -ExitCode `$ExitCode
        }
        return `$latest
    }
    return Get-TaC9NativeRepairVerdict -Phase `$Phase -Text `$allText -ExitCode `$ExitCode
}

function Watch-TaC9SelectedImageRepairChild {
    param(
        [Parameter(Mandatory)][object]`$Process,
        [Parameter(Mandatory)][string]`$Name,
        [Parameter(Mandatory)][ValidateSet('DISM','SFC')][string]`$Phase,
        [Parameter(Mandatory)][string]`$OutputPath,
        [Parameter(Mandatory)][string]`$ErrorPath,
        [int]`$TimeoutSeconds = 7200
    )

    Write-TaC9Progress 'IMAGE_PROGRESS' 0 100 (`$Name + ' started. Waiting for Windows to report the first percentage...')
    `$started = Get-Date
    `$lastToolPercent = -1.0
    `$lastReportedPercent = 0
    `$lastHeartbeat = Get-Date
    `$completionReported = `$false
    `$exited = `$false
    `$timedOut = `$false

    while (-not `$exited) {
        `$exited = Wait-TaC9SelectedImageExitTick -Process `$Process -Milliseconds 200
        `$liveText = (Read-TaC9SelectedImageOutput `$OutputPath) + [Environment]::NewLine + (Read-TaC9SelectedImageOutput `$ErrorPath)
        `$percent = Get-TaC9SelectedImagePercent -Text `$liveText
        `$windowsReportedCompletion = (Test-TaC9SelectedImageCompletionMarker -Text `$liveText -Phase `$Phase) -or (`$null -ne `$percent -and [double]`$percent.Value -ge 99.95)

        if (`$windowsReportedCompletion) {
            if (-not `$completionReported) {
                Write-TaC9Progress 'IMAGE_PROGRESS' 100 100 (`$Name + ' live progress: 100.0% reported by Windows. Finalizing the result...')
                `$completionReported = `$true
            }
            `$lastToolPercent = 100.0
            `$lastReportedPercent = 100
            `$lastHeartbeat = Get-Date
        } elseif (`$null -ne `$percent -and [Math]::Abs([double]`$percent.Value - `$lastToolPercent) -ge 0.05) {
            `$reported = [Math]::Min(99,[Math]::Max(0,[int][Math]::Round([double]`$percent.Value,0)))
            Write-TaC9Progress 'IMAGE_PROGRESS' `$reported 100 (`$Name + ' live progress: ' + [string]`$percent.Text + '% reported by Windows.')
            `$lastToolPercent = [double]`$percent.Value
            `$lastReportedPercent = `$reported
            `$lastHeartbeat = Get-Date
        } elseif (((Get-Date) - `$lastHeartbeat).TotalSeconds -ge 12) {
            `$displayPercent = if (`$lastToolPercent -ge 0.0) {
                `$lastToolPercent.ToString('0.0',[Globalization.CultureInfo]::InvariantCulture) + '%'
            } else { 'waiting for the first percentage' }
            Write-TaC9Progress 'IMAGE_PROGRESS' `$lastReportedPercent 100 (`$Name + ' is still running at ' + `$displayPercent + '. Waiting for the next update from Windows.')
            `$lastHeartbeat = Get-Date
        }

        if (((Get-Date) - `$started).TotalSeconds -gt `$TimeoutSeconds) {
            `$timedOut = `$true
            try { `$Process.Kill() } catch {}
            break
        }
        if (-not `$exited) { Start-Sleep -Milliseconds 100 }
    }

    try { `$Process.WaitForExit() } catch {}
    if (`$timedOut) {
        return [PSCustomObject]@{
            Finished = `$false
            TimedOut = `$true
            ExitCode = 124
            Result = (`$Phase + ' RESULT: TIMED OUT - the Windows process exceeded the two-hour safety limit. Open Logs.')
            Output = ''
            Error = ''
        }
    }

    `$finalText = (Read-TaC9SelectedImageOutput `$OutputPath) + [Environment]::NewLine + (Read-TaC9SelectedImageOutput `$ErrorPath)
    `$finalPercent = Get-TaC9SelectedImagePercent -Text `$finalText
    `$finalMarker = Test-TaC9SelectedImageCompletionMarker -Text `$finalText -Phase `$Phase
    `$exitCode = 0
    try { `$exitCode = [int]`$Process.ExitCode } catch {}
    `$resultSummary = Get-TaC9SelectedImageResult -Text `$finalText -Phase `$Phase -ExitCode `$exitCode
    if (`$exitCode -eq 0 -and (-not `$completionReported -or `$lastReportedPercent -lt 100)) {
        `$reportedText = if (`$null -ne `$finalPercent) { [string]`$finalPercent.Text + '%' } else { 'a successful exit' }
        Write-TaC9Progress 'IMAGE_PROGRESS' 100 100 (`$Name + ' finished. Windows reported ' + `$reportedText + '; the process exited successfully.')
    } elseif (`$exitCode -ne 0) {
        Write-TaC9Progress 'IMAGE_PROGRESS' `$lastReportedPercent 100 (`$Name + ' stopped with exit code ' + `$exitCode + '. Open Logs for the Windows result.')
    } elseif (-not `$finalMarker -and `$null -eq `$finalPercent) {
        Write-TaC9Progress 'IMAGE_PROGRESS' 100 100 (`$Name + ' finished successfully. The final Windows result was captured.')
    }

    return [PSCustomObject]@{
        Finished = `$true
        TimedOut = `$false
        ExitCode = `$exitCode
        Result = `$resultSummary
        Output = Read-TaC9SelectedImageOutput `$OutputPath
        Error = Read-TaC9SelectedImageOutput `$ErrorPath
    }
}

function Invoke-TaC9SelectedImageScript {
    param(
        [Parameter(Mandatory)][string]`$ScriptPath,
        [Parameter(Mandatory)][string]`$Name,
        [Parameter(Mandatory)][ValidateSet('DISM','SFC')][string]`$Phase,
        [Parameter(Mandatory)][string]`$OutputPath,
        [Parameter(Mandatory)][string]`$ErrorPath,
        [Parameter(Mandatory)][string]`$WorkingDirectory,
        [int]`$TimeoutSeconds = 7200
    )

    foreach (`$oldPath in @(`$OutputPath,`$ErrorPath)) {
        try { if (Test-Path -LiteralPath `$oldPath) { Remove-Item -LiteralPath `$oldPath -Force -ErrorAction SilentlyContinue } } catch {}
    }
    `$argumentLine = '-NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -WindowStyle Hidden -File "' + `$ScriptPath.Replace('"','\"') + '"'
    `$process = Start-Process -FilePath 'powershell.exe' -ArgumentList `$argumentLine -WorkingDirectory `$WorkingDirectory -WindowStyle Hidden -PassThru -RedirectStandardOutput `$OutputPath -RedirectStandardError `$ErrorPath
    return Watch-TaC9SelectedImageRepairChild -Process `$process -Name `$Name -Phase `$Phase -OutputPath `$OutputPath -ErrorPath `$ErrorPath -TimeoutSeconds `$TimeoutSeconds
}

`$i = 0
`$TaC9CleanupRan = `$false
`$TaC9NeedsInputSafety = @(`$steps | Where-Object { [string]`$_.Script -notmatch '^(17_Dism_And_SFC|18_Dism|19_SFC)' }).Count -gt 0
foreach (`$step in `$steps) {
    `$i++
    `$path = Join-Path `$ScriptDir `$step.Script
    Write-TaC9Progress "RUNNING" `$i `$total ("Applying: " + `$step.Name)

    Write-Host ""
    Write-Host "============================================================" -ForegroundColor Cyan
    Write-Host "RUNNING: `$(`$step.Name)" -ForegroundColor Cyan
    Write-Host "FILE: `$path" -ForegroundColor DarkCyan
    Write-Host "============================================================" -ForegroundColor Cyan

    if (-not (Test-Path -LiteralPath `$path)) {
        Write-TaC9Progress "WARN" `$i `$total ("Missing script skipped: " + `$step.Script)
        Write-Host "MISSING SCRIPT: `$path" -ForegroundColor Red
        continue
    }

    `$safeStepName = ([string]`$step.Name) -replace '[^a-zA-Z0-9_.-]', '_'
    `$childOut = Join-Path `$LogsDir ("STEP_{0:00}_" -f `$i + `$safeStepName + ".out.log")
    `$childErr = Join-Path `$LogsDir ("STEP_{0:00}_" -f `$i + `$safeStepName + ".err.log")
    `$childArgs = '-NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -WindowStyle Hidden -File "' + (`$path.Replace('"','\"')) + '"'
    try {
        # V57: Silent runner. No visible PowerShell windows for normal Windows Opti tweaks.
        # Full System Cleanup gets extra time and the Done/Reboot popup will not show until this child process exits.
        `$timeoutSeconds = 2700
        if (`$step.Script -eq '06_Full_System_Cleanup.ps1') {
            `$timeoutSeconds = 3600
            Write-TaC9Progress "WAIT_CLEANUP" `$i `$total "Full System Cleanup / disk cleanup is running. Waiting for cleanup to finish before showing the reboot message..."
        }
        `$isCombinedImageRepairStep = (`$step.Script -match '17_Dism_And_SFC')
        `$isImageRepairStep = (`$step.Script -match '17_Dism_And_SFC|18_Dism|19_SFC')
        if (`$isImageRepairStep) { `$timeoutSeconds = 7200 }
        `$p = `$null
        `$finished = `$false
        if (`$isCombinedImageRepairStep) {
            `$dismScriptPath = Join-Path `$ScriptDir '18_Dism_RestoreHealth_SOLO.ps1'
            `$sfcScriptPath = Join-Path `$ScriptDir '19_SFC_Scannow_SOLO.ps1'
            if (-not (Test-Path -LiteralPath `$dismScriptPath) -or -not (Test-Path -LiteralPath `$sfcScriptPath)) { throw 'The combined repair is missing its DISM or SFC child script.' }
            `$dismOut = `$childOut -replace '\.out\.log`$','.dism.out.log'
            `$dismErr = `$childErr -replace '\.err\.log`$','.dism.err.log'
            `$sfcOut = `$childOut -replace '\.out\.log`$','.sfc.out.log'
            `$sfcErr = `$childErr -replace '\.err\.log`$','.sfc.err.log'

            `$dismResult = Invoke-TaC9SelectedImageScript -ScriptPath `$dismScriptPath -Name 'DISM RestoreHealth (1 of 2)' -Phase DISM -OutputPath `$dismOut -ErrorPath `$dismErr -WorkingDirectory `$ScriptDir -TimeoutSeconds `$timeoutSeconds
            Write-TaC9Progress 'IMAGE_RESULT' 100 100 ([string]`$dismResult.Result)
            `$sfcResult = Invoke-TaC9SelectedImageScript -ScriptPath `$sfcScriptPath -Name 'SFC /scannow (2 of 2)' -Phase SFC -OutputPath `$sfcOut -ErrorPath `$sfcErr -WorkingDirectory `$ScriptDir -TimeoutSeconds `$timeoutSeconds
            Write-TaC9Progress 'IMAGE_RESULT' 100 100 ([string]`$sfcResult.Result)

            `$finished = [bool]`$dismResult.Finished -and [bool]`$sfcResult.Finished
            `$exit = if ([int]`$dismResult.ExitCode -ne 0) { [int]`$dismResult.ExitCode } else { [int]`$sfcResult.ExitCode }
        } elseif (`$isImageRepairStep) {
            `$imagePhase = if (`$step.Script -match '18_Dism') { 'DISM' } else { 'SFC' }
            `$monitorResult = Invoke-TaC9SelectedImageScript -ScriptPath `$path -Name ([string]`$step.Name) -Phase `$imagePhase -OutputPath `$childOut -ErrorPath `$childErr -WorkingDirectory `$ScriptDir -TimeoutSeconds `$timeoutSeconds
            `$finished = [bool]`$monitorResult.Finished
            `$exit = [int]`$monitorResult.ExitCode
            Write-TaC9Progress 'IMAGE_RESULT' 100 100 ([string]`$monitorResult.Result)
        } else {
            `$p = Start-Process -FilePath "powershell.exe" -ArgumentList `$childArgs -WorkingDirectory `$ScriptDir -WindowStyle Hidden -PassThru -RedirectStandardOutput `$childOut -RedirectStandardError `$childErr
            try { `$finished = `$p.WaitForExit(`$timeoutSeconds * 1000) } catch { `$finished = `$true }
        }
        if (-not `$finished) {
            try { if (`$null -ne `$p) { `$p.Kill() } } catch {}
            `$exit = 124
            try { ("Timed out after " + `$timeoutSeconds + " seconds: " + `$step.Name) | Set-Content -LiteralPath `$childErr -Encoding UTF8 -Force } catch {}
            Write-TaC9Progress "WARN" `$i `$total ("Timed out and skipped: " + `$step.Name + ". Check Logs folder.")
        } elseif (-not `$isImageRepairStep) {
            `$exit = 0
            try { `$exit = [int]`$p.ExitCode } catch { `$exit = 0 }
        }
    } catch {
        `$exit = 98
        try { `$_.Exception.Message | Set-Content -LiteralPath `$childErr -Encoding UTF8 -Force } catch {}
    }
    if (`$exit -eq `$null) { `$exit = 0 }
    if (`$exit -eq 0) {
        Write-TaC9Progress "STEP_DONE" `$i `$total ("Finished: " + `$step.Name)
    } else {
        Write-TaC9Progress "WARN" `$i `$total ("Finished with warning/exit code `${exit}: " + `$step.Name + ". Check Logs folder.")
    }
    Write-Host "FINISHED: `$(`$step.Name) | ExitCode=`$exit" -ForegroundColor Green
    if (`$step.Script -eq '06_Full_System_Cleanup.ps1') {
        `$TaC9CleanupRan = `$true
        try { Get-Process -Name 'cleanmgr','wsreset' -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue } catch {}
        Write-TaC9Progress "CLEANUP_DONE" `$i `$total "Full System Cleanup / disk cleanup finished and has been closed."
    }
    Start-Sleep -Milliseconds 500
}


# V70: After Full System Cleanup finishes, the visible TaC9 progress window asks to run DISM first.
# The hidden runner waits for the answer file. If DISM is skipped, the final reboot prompt happens after safety checks.
# If DISM runs, it uses direct dism.exe/sfc.exe so hidden child popup boxes cannot block the flow.
if (`$AskImageRepairAfterCleanup -and `$TaC9CleanupRan) {
    `$runImageRepair = `$false
    Write-TaC9Progress "ASK_IMAGE_REPAIR" `$total `$total "System Cleanup finished. Waiting for your DISM RestoreHealth choice..."

    `$choice = ''
    `$waitStart = Get-Date
    while ([string]::IsNullOrWhiteSpace(`$choice)) {
        try {
            if (Test-Path -LiteralPath `$ImageRepairChoiceFile) {
                `$choice = (Get-Content -LiteralPath `$ImageRepairChoiceFile -Raw -ErrorAction SilentlyContinue).Trim().ToUpperInvariant()
                break
            }
        } catch {}
        if (((Get-Date) - `$waitStart).TotalMinutes -gt 30) {
            Write-TaC9Progress "WARN" `$total `$total "Timed out waiting for DISM choice. Skipping Windows Image Repair."
            `$choice = 'NO'
            break
        }
        Start-Sleep -Milliseconds 500
    }
    if (`$choice -eq 'YES') { `$runImageRepair = `$true }

    if (`$runImageRepair) {
        `$SfcChoiceFile = `$ProgressFile + ".sfc_choice.txt"
        try { if (Test-Path -LiteralPath `$SfcChoiceFile) { Remove-Item -LiteralPath `$SfcChoiceFile -Force -ErrorAction SilentlyContinue } } catch {}

        function Get-TaC9LastPercentFromText {
            param([string]`$Text)
            `$best = `$null
            try {
                `$matches = [regex]::Matches([string]`$Text, '([0-9]{1,3}(?:\.[0-9]+)?)\s*%')
                foreach (`$m in `$matches) {
                    `$v = 0.0
                    if ([double]::TryParse(`$m.Groups[1].Value, [ref]`$v)) {
                        if (`$v -ge 0 -and `$v -le 100) { `$best = [int][Math]::Round(`$v,0) }
                    }
                }
            } catch {}
            return `$best
        }

function Get-TaC9NativeRepairVerdict {
    param([ValidateSet('DISM','SFC')][string]`$Phase, [string]`$Text, [int]`$ExitCode)
    # SFC can emit UTF-16 characters through a PowerShell host/transcript.
    `$textClean = ([string]`$Text).Replace([string][char]0, '')
    `$t = (`$textClean -replace '\s+', ' ').Trim()
    if (`$Phase -eq 'SFC') {
        if (`$t -match '(?i)found corrupt files but was unable to fix some|unable to fix some of them') {
            return 'SFC RESULT: VIOLATIONS REMAIN - Windows found corrupt files but could not repair all of them.'
        }
        if (`$t -match '(?i)Windows Resource Protection could not|could not perform the requested operation') {
            return 'SFC RESULT: SCAN FAILED - Windows could not complete the system-file scan. Open Logs for details.'
        }
        if (`$ExitCode -eq 0 -and `$t -match '(?i)found corrupt files and successfully repaired them') {
            return 'SFC RESULT: REPAIRED - Windows found corrupt system files and successfully repaired them. Restart the PC.'
        }
        if (`$ExitCode -eq 0 -and `$t -match '(?i)Windows Resource Protection did not find any integrity violations') {
            return 'SFC RESULT: CLEAN - Windows found no integrity violations. No system-file repair was needed.'
        }
        if (`$ExitCode -ne 0) { return ('SFC RESULT: SCAN FAILED - SFC exited with code ' + `$ExitCode + '. Open Logs for details.') }
        return 'SFC RESULT: COMPLETED - SFC finished, but its corruption and repair result could not be read. Open Logs for the Windows output.'
    }
    # Only a successful ScanHealth baseline can establish the before-repair state.
    `$scan = [regex]::Match(`$textClean, '(?s)TAC9_SCANHEALTH_BEGIN\s*(.*?)TAC9_SCANHEALTH_END:([0-9-]+)')
    `$restore = [regex]::Match(`$textClean, '(?s)TAC9_RESTOREHEALTH_BEGIN\s*(.*)')
    `$restoreText = if (`$restore.Success) { `$restore.Groups[1].Value } else { `$textClean }
    `$restoreNormalized = (`$restoreText -replace '\s+', ' ').Trim()
    `$errorMatch = [regex]::Match(`$restoreText, '(?im)^\s*Error:\s*(0x[0-9a-f]+|[0-9]+)\b')
    `$errorCode = ''
    if (`$errorMatch.Success) {
        `$rawCode = `$errorMatch.Groups[1].Value
        if (`$rawCode -match '^0x') { `$errorCode = '0x' + `$rawCode.Substring(2).ToUpperInvariant() }
        else { `$errorCode = `$rawCode }
    } elseif (`$ExitCode -notin @(0,3010)) {
        # Process.ExitCode exposes HRESULTs as signed Int32 values. Preserve the
        # original 32 bits so the displayed code matches Windows documentation.
        if (`$ExitCode -lt 0) { `$errorCode = '0x{0:X8}' -f [BitConverter]::ToUInt32([BitConverter]::GetBytes(`$ExitCode),0) }
        else { `$errorCode = [string]`$ExitCode }
    }
    `$missingSource = `$errorCode -in @('0x800F0915','0x800F081F') -or `$restoreNormalized -match '(?i)source files could not be found|repair content could not be found'
    if (`$ExitCode -notin @(0,3010) -or `$errorMatch.Success -or `$missingSource -or `$restoreNormalized -match '(?i)DISM failed|failed processing command') {
        `$errorPrefix = if (`$errorCode) { 'Error ' + `$errorCode + ': ' } else { '' }
        if (`$missingSource) {
            return ('DISM RESULT: REPAIR FAILED - ' + `$errorPrefix + 'Windows could not find the repair files it needs. Check Windows Update access or provide a matching Windows repair source, then run DISM and SFC again.')
        }
        return ('DISM RESULT: REPAIR FAILED - ' + `$errorPrefix + 'Windows could not complete the component-store repair. Open Logs for the Windows error and repair details.')
    }
    if (`$restoreNormalized -notmatch '(?i)The restore operation completed successfully') {
        return 'DISM RESULT: UNCLEAR - Windows did not return a recognized RestoreHealth completion result. Open Logs for details.'
    }
    `$restartNote = if (`$ExitCode -eq 3010) { ' Restart Windows to finish the repair.' } else { '' }
    if (`$scan.Success -and `$scan.Groups[2].Value -eq '0') {
        `$before = `$scan.Groups[1].Value -replace '\s+', ' '
        if (`$before -match '(?i)The component store is repairable\.|component store corruption was detected|The component store is corrupted') {
            return ('DISM RESULT: REPAIRED - ScanHealth found component-store corruption and RestoreHealth completed successfully.' + `$restartNote)
        }
        if (`$before -match '(?i)No component store corruption detected\.') {
            return ('DISM RESULT: CLEAN - ScanHealth found no component-store corruption and RestoreHealth completed successfully.' + `$restartNote)
        }
    }
    return ('DISM RESULT: COMPLETED - RestoreHealth succeeded, but the scan did not establish whether corruption was present before repair.' + `$restartNote)
}

function Get-TaC9DismSummary {
    param([string]`$Text,[int]`$ExitCode)
    return Get-TaC9NativeRepairVerdict -Phase DISM -Text `$Text -ExitCode `$ExitCode
}

        function Get-TaC9SfcSummary {
    param([string]`$Text,[int]`$ExitCode)
    return Get-TaC9NativeRepairVerdict -Phase SFC -Text `$Text -ExitCode `$ExitCode
}

        function Read-TaC9DirectProcessText {
            param([string]`$Path)
        
            try {
                if (-not (Test-Path -LiteralPath `$Path -PathType Leaf)) { return '' }
                `$stream = [IO.FileStream]::new(`$Path,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::ReadWrite)
                try {
                    `$memory = New-Object IO.MemoryStream
                    try { `$stream.CopyTo(`$memory); `$bytes = `$memory.ToArray() } finally { `$memory.Dispose() }
                } finally { `$stream.Dispose() }
                if (`$bytes.Length -ge 2 -and `$bytes[0] -eq 0xFF -and `$bytes[1] -eq 0xFE) { return [Text.Encoding]::Unicode.GetString(`$bytes,2,`$bytes.Length-2) }
                if (`$bytes.Length -ge 2 -and `$bytes[0] -eq 0xFE -and `$bytes[1] -eq 0xFF) { return [Text.Encoding]::BigEndianUnicode.GetString(`$bytes,2,`$bytes.Length-2) }
                if (`$bytes.Length -ge 3 -and `$bytes[0] -eq 0xEF -and `$bytes[1] -eq 0xBB -and `$bytes[2] -eq 0xBF) { return [Text.Encoding]::UTF8.GetString(`$bytes,3,`$bytes.Length-3) }
        
                `$zeroBytes = @(`$bytes | Where-Object { `$_ -eq 0 }).Count
                if (`$bytes.Length -gt 4 -and `$zeroBytes -gt [int](`$bytes.Length * 0.20)) {
                    return [Text.Encoding]::Unicode.GetString(`$bytes)
                }
                return [Text.Encoding]::UTF8.GetString(`$bytes)
            } catch { return '' }
        }
        
        function Get-TaC9DirectProcessPercent {
            param([string]`$Text)
        
            if ([string]::IsNullOrWhiteSpace(`$Text)) { return `$null }
            `$matches = [regex]::Matches([string]`$Text, '(?<!\d)(\d{1,3}(?:[\.,]\d+)?)\s*%')
            if (`$matches.Count -lt 1) { return `$null }
            `$raw = `$matches[`$matches.Count - 1].Groups[1].Value.Replace(',','.')
            `$value = 0.0
            if (-not [double]::TryParse(`$raw,[Globalization.NumberStyles]::Float,[Globalization.CultureInfo]::InvariantCulture,[ref]`$value)) { return `$null }
            return [Math]::Min(100.0,[Math]::Max(0.0,`$value))
        }
        
        function Wait-TaC9DirectProcessExitTick {
            param([object]`$Process,[int]`$Milliseconds = 250)
        
            if (`$null -eq `$Process) { return `$true }
            try { return [bool]`$Process.WaitForExit([Math]::Max(0,`$Milliseconds)) } catch {}
            try { `$Process.Refresh(); return [bool]`$Process.HasExited } catch {}
            try { return (`$null -eq (Get-Process -Id ([int]`$Process.Id) -ErrorAction SilentlyContinue)) } catch { return `$true }
        }
        
        function Test-TaC9DirectProcessCompletionMarker {
            param([string]`$Text,[ValidateSet('DISM','SFC')][string]`$Phase)
        
            if ([string]::IsNullOrWhiteSpace(`$Text)) { return `$false }
            if (`$Phase -eq 'DISM') {
                return [bool]([string]`$Text -match '(?im)^\s*(?:The restore operation completed successfully\.|The operation completed successfully\.)\s*`$')
            }
            return [bool]([string]`$Text -match '(?i)Verification\s+100%\s+complete|Windows Resource Protection (?:did not find any integrity violations|found corrupt files|could not perform the requested operation)')
        }
        
        function Invoke-TaC9DirectImageRepairStep {
            param([string]`$Name,[string]`$Phase,[string]`$FilePath,[string]`$Arguments,[int]`$StartPercent,[int]`$EndPercent)
            Write-TaC9Progress 'IMAGE_PROGRESS' 0 100 ('Starting ' + `$Name + '. Waiting for Windows to report progress...')
            if (-not (Test-Path -LiteralPath `$FilePath)) {
                Write-TaC9Progress 'WARN' 0 100 ('Missing executable skipped: ' + `$FilePath)
                return @{ ExitCode=404; Summary=('Missing executable: ' + `$FilePath); Out=''; Err='' }
            }
        
            `$safeImageName = ([string]`$Name) -replace '[^a-zA-Z0-9_.-]', '_'
            `$imageOut = Join-Path `$LogsDir ('IMAGE_REPAIR_' + `$Phase + '_' + `$safeImageName + '.out.log')
            `$imageErr = Join-Path `$LogsDir ('IMAGE_REPAIR_' + `$Phase + '_' + `$safeImageName + '.err.log')
            `$checkOut = Join-Path `$LogsDir ('IMAGE_REPAIR_' + `$Phase + '_CHECKHEALTH.out.log')
            `$checkErr = Join-Path `$LogsDir ('IMAGE_REPAIR_' + `$Phase + '_CHECKHEALTH.err.log')
            `$exitCode = 0
            `$checkText = ''
            try {
                foreach (`$oldPath in @(`$imageOut,`$imageErr,`$checkOut,`$checkErr)) {
                    try { if (Test-Path -LiteralPath `$oldPath) { Remove-Item -LiteralPath `$oldPath -Force -ErrorAction SilentlyContinue } } catch {}
                }
                if (`$Phase -eq 'DISM') {
                    Write-TaC9Progress 'IMAGE_PROGRESS' 0 100 'DISM ScanHealth is checking whether Windows image repair is needed...'
                    `$checkProcess = Start-Process -FilePath `$FilePath -ArgumentList '/Online /Cleanup-Image /ScanHealth /English' -WorkingDirectory `$env:SystemRoot -WindowStyle Hidden -PassThru -RedirectStandardOutput `$checkOut -RedirectStandardError `$checkErr
                    `$checkHeartbeat = Get-Date
                    `$checkExited = `$false
                    while (-not `$checkExited) {
                        `$checkExited = Wait-TaC9DirectProcessExitTick -Process `$checkProcess -Milliseconds 250
                        if (((Get-Date) - `$checkHeartbeat).TotalSeconds -ge 8) {
                            Write-TaC9Progress 'IMAGE_PROGRESS' 0 100 'DISM ScanHealth is still running. Windows has not returned a percentage for this short verification phase.'
                            `$checkHeartbeat = Get-Date
                        }
                        if (-not `$checkExited) { Start-Sleep -Milliseconds 150 }
                    }
                    try { `$checkProcess.WaitForExit() } catch {}
                    `$checkText = (Read-TaC9DirectProcessText `$checkOut) + [Environment]::NewLine + (Read-TaC9DirectProcessText `$checkErr)
                    `$checkText = "TAC9_SCANHEALTH_BEGIN`n" + `$checkText + "`nTAC9_SCANHEALTH_END:" + [int]`$checkProcess.ExitCode + "`nTAC9_RESTOREHEALTH_BEGIN`n"
                }
        
                `$argumentLine = if (`$Phase -eq 'DISM' -and `$Arguments -notmatch '(?i)(?:^|\s)/English(?:\s|`$)') { `$Arguments + ' /English' } else { `$Arguments }
                `$imageProcess = Start-Process -FilePath `$FilePath -ArgumentList `$argumentLine -WorkingDirectory `$env:SystemRoot -WindowStyle Hidden -PassThru -RedirectStandardOutput `$imageOut -RedirectStandardError `$imageErr
                `$lastToolPercent = -1.0
                `$lastReportedPercent = 0
                `$lastHeartbeat = [DateTime]::MinValue
                `$completionReported = `$false
                `$imageExited = `$false
                while (-not `$imageExited) {
                    `$imageExited = Wait-TaC9DirectProcessExitTick -Process `$imageProcess -Milliseconds 250
                    `$liveText = (Read-TaC9DirectProcessText `$imageOut) + [Environment]::NewLine + (Read-TaC9DirectProcessText `$imageErr)
                    `$rawPercent = Get-TaC9DirectProcessPercent -Text `$liveText
                    `$windowsReportedCompletion = (Test-TaC9DirectProcessCompletionMarker -Text `$liveText -Phase `$Phase) -or (`$null -ne `$rawPercent -and [double]`$rawPercent -ge 99.95)
                    if (`$windowsReportedCompletion) {
                        if (-not `$completionReported) {
                            Write-TaC9Progress 'IMAGE_PROGRESS' 100 100 (`$Name + ' reached 100%. Windows reported completion; TaC9 is finalizing the result...')
                            `$completionReported = `$true
                        }
                        if (`$null -ne `$rawPercent) { `$lastToolPercent = [double]`$rawPercent }
                        `$lastReportedPercent = 100
                        `$lastHeartbeat = Get-Date
                    } elseif (`$null -ne `$rawPercent -and [Math]::Abs([double]`$rawPercent - `$lastToolPercent) -ge 0.1) {
                        `$reported = [Math]::Min(99,[Math]::Max(0,[int][Math]::Round([double]`$rawPercent,0)))
                        `$reportedText = ([double]`$rawPercent).ToString('0.0',[Globalization.CultureInfo]::InvariantCulture)
                        Write-TaC9Progress 'IMAGE_PROGRESS' `$reported 100 (`$Name + ' live progress: ' + `$reportedText + '% reported by Windows.')
                        `$lastToolPercent = [double]`$rawPercent
                        `$lastReportedPercent = `$reported
                        `$lastHeartbeat = Get-Date
                    } elseif (((Get-Date) - `$lastHeartbeat).TotalSeconds -ge 12) {
                        `$displayPercent = if (`$lastToolPercent -ge 0.0) { `$lastToolPercent.ToString('0.0',[Globalization.CultureInfo]::InvariantCulture) + '%' } else { 'waiting for the first percentage' }
                        Write-TaC9Progress 'IMAGE_PROGRESS' `$lastReportedPercent 100 (`$Name + ' is still running at ' + `$displayPercent + '. Waiting for the next update from Windows.')
                        `$lastHeartbeat = Get-Date
                    }
                    if (-not `$imageExited) { Start-Sleep -Milliseconds 250 }
                }
                try { `$imageProcess.WaitForExit() } catch {}
                try { `$exitCode = [int]`$imageProcess.ExitCode } catch { `$exitCode = 0 }
            } catch {
                `$exitCode = 98
                try { `$_.Exception.Message | Set-Content -LiteralPath `$imageErr -Encoding UTF8 -Force } catch {}
            }
        
            `$outText = Read-TaC9DirectProcessText `$imageOut
            `$errText = Read-TaC9DirectProcessText `$imageErr
            `$allText = [string]`$checkText + [Environment]::NewLine + [string]`$outText + [Environment]::NewLine + [string]`$errText
            `$summary = if (`$Phase -eq 'DISM') { Get-TaC9DismSummary -Text `$allText -ExitCode `$exitCode } else { Get-TaC9SfcSummary -Text `$allText -ExitCode `$exitCode }
            if (`$exitCode -eq 0) {
                Write-TaC9Progress 'IMAGE_PROGRESS' 100 100 (`$Name + ' finished successfully. The final Windows result was captured.')
            } else {
                Write-TaC9Progress 'IMAGE_PROGRESS' 100 100 (`$Name + ' finished with exit code ' + `$exitCode + '. Open Logs for the Windows result.')
            }
            return @{ ExitCode=`$exitCode; Summary=`$summary; Out=`$imageOut; Err=`$imageErr }
        }

        `$dismExe = Join-Path `$env:WINDIR "System32\dism.exe"
        if (-not (Test-Path -LiteralPath `$dismExe)) { `$dismExe = "dism.exe" }
        `$dismResult = Invoke-TaC9DirectImageRepairStep -Name 'DISM RestoreHealth' -Phase 'DISM' -FilePath `$dismExe -Arguments '/Online /Cleanup-Image /RestoreHealth /English' -StartPercent 5 -EndPercent 50
        `$dismMsg = ([string]`$dismResult.Summary).Replace('|',' ')
        Write-TaC9Progress "DISM_DONE" 50 100 `$dismMsg
        Write-TaC9Progress "ASK_SFC" 50 100 "DISM finished. Waiting for your SFC /scannow choice..."

        `$sfcChoice = ''
        `$sfcWaitStart = Get-Date
        while ([string]::IsNullOrWhiteSpace(`$sfcChoice)) {
            try {
                if (Test-Path -LiteralPath `$SfcChoiceFile) {
                    `$sfcChoice = (Get-Content -LiteralPath `$SfcChoiceFile -Raw -ErrorAction SilentlyContinue).Trim().ToUpperInvariant()
                    break
                }
            } catch {}
            if (((Get-Date) - `$sfcWaitStart).TotalMinutes -gt 30) {
                Write-TaC9Progress "WARN" 50 100 "Timed out waiting for SFC choice. Skipping SFC /scannow."
                `$sfcChoice = 'NO'
                break
            }
            Start-Sleep -Milliseconds 500
        }

        if (`$sfcChoice -eq 'YES') {
            `$sfcExe = Join-Path `$env:WINDIR "System32\sfc.exe"
            if (-not (Test-Path -LiteralPath `$sfcExe)) { `$sfcExe = "sfc.exe" }
            `$sfcResult = Invoke-TaC9DirectImageRepairStep -Name 'SFC /scannow' -Phase 'SFC' -FilePath `$sfcExe -Arguments '/scannow' -StartPercent 55 -EndPercent 100
            `$sfcMsg = ([string]`$sfcResult.Summary).Replace('|',' ')
            Write-TaC9Progress "SFC_DONE" 100 100 `$sfcMsg
        } else {
            Write-TaC9Progress "SKIP_SFC" 100 100 "SFC /scannow was skipped by user choice."
        }
    } else {
        Write-TaC9Progress "SKIP_IMAGE_REPAIR" `$total `$total "DISM RestoreHealth and SFC Scannow were skipped by user choice."
    }
}



# V29 final safety pass: restore Mouse/USB/HID service defaults and rescan devices.
# Pure DISM/SFC image-repair cards do not change input settings, so they skip this pass.
if (`$TaC9NeedsInputSafety) {
try {
    Write-TaC9Progress "SAFETY" `$total `$total "Running final Mouse/USB/HID safety restore..."
    Write-Host ""
    Write-Host "============================================================" -ForegroundColor Cyan
    Write-Host "RUNNING FINAL SAFETY PASS: Mouse / USB / HID restore" -ForegroundColor Cyan
    Write-Host "============================================================" -ForegroundColor Cyan

    `$safetyScript = Join-Path `$ScriptDir '99_Final_Mouse_USB_HID_Safety_Restore.ps1'
    if (Test-Path -LiteralPath `$safetyScript) {
        `$safetyOut = Join-Path `$LogsDir '99_Final_Mouse_USB_HID_Safety_Restore.out.log'
        `$safetyErr = Join-Path `$LogsDir '99_Final_Mouse_USB_HID_Safety_Restore.err.log'
        `$safetyArgs = '-NoLogo -NoProfile -ExecutionPolicy Bypass -File "' + (`$safetyScript.Replace('"','\"')) + '"'
        `$sp = Start-Process -FilePath "powershell.exe" -ArgumentList `$safetyArgs -WorkingDirectory `$ScriptDir -WindowStyle Hidden -PassThru -RedirectStandardOutput `$safetyOut -RedirectStandardError `$safetyErr
        `$doneSafety = `$false
        try { `$doneSafety = `$sp.WaitForExit(180000) } catch { `$doneSafety = `$true }
        if (-not `$doneSafety) {
            try { `$sp.Kill() } catch {}
            Write-TaC9Progress "WARN" `$total `$total "Final Mouse/USB/HID safety restore timed out. Manual restore BAT is available."
            Write-Host "Final Mouse/USB/HID safety restore timed out. Manual restore BAT is available." -ForegroundColor Yellow
        } else {
            `$safetyExit = 0
            try { `$safetyExit = [int]`$sp.ExitCode } catch { `$safetyExit = 0 }
            if (`$safetyExit -eq 0) {
                Write-TaC9Progress "SAFETY_OK" `$total `$total "Final Mouse/USB/HID safety restore completed."
                Write-Host "Final Mouse/USB/HID safety restore completed." -ForegroundColor Green
            } else {
                Write-TaC9Progress "WARN" `$total `$total ("Final Mouse/USB/HID safety restore finished with exit code " + `$safetyExit + ". Check Logs folder.")
                Write-Host ("Final Mouse/USB/HID safety restore finished with exit code " + `$safetyExit) -ForegroundColor Yellow
            }
        }
    } else {
        Write-TaC9Progress "WARN" `$total `$total "Final Mouse/USB/HID safety script missing. Manual restore BAT is still available."
        Write-Host "Final Mouse/USB/HID safety script missing." -ForegroundColor Yellow
    }
} catch {
    Write-TaC9Progress "WARN" `$total `$total ("Final Mouse/USB/HID safety restore had a non-fatal warning: " + `$_.Exception.Message)
}
}

if (`$AskImageRepairAfterCleanup) {
    try {
        Write-TaC9Progress "NETWORK_SAFE" `$total `$total "Running Network Repair - Dual-PC / VPN Safe last..."
        Write-Host ""
        Write-Host "============================================================" -ForegroundColor Cyan
        Write-Host "RUNNING FINAL NETWORK REPAIR: Dual-PC / VPN Safe" -ForegroundColor Cyan
        Write-Host "============================================================" -ForegroundColor Cyan
        `$netScript = Join-Path `$ScriptDir '34_Network_DualPC_VPN_Safe_Repair_SOLO.ps1'
        if (Test-Path -LiteralPath `$netScript) {
            `$netOut = Join-Path `$LogsDir '34_Network_DualPC_VPN_Safe_Repair.out.log'
            `$netErr = Join-Path `$LogsDir '34_Network_DualPC_VPN_Safe_Repair.err.log'
            `$netArgs = '-NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -WindowStyle Hidden -File "' + (`$netScript.Replace('"','\"')) + '"'
            `$np = Start-Process -FilePath "powershell.exe" -ArgumentList `$netArgs -WorkingDirectory `$ScriptDir -WindowStyle Hidden -PassThru -RedirectStandardOutput `$netOut -RedirectStandardError `$netErr
            `$doneNet = `$false
            try { `$doneNet = `$np.WaitForExit(120000) } catch { `$doneNet = `$true }
            if (-not `$doneNet) {
                try { `$np.Kill() } catch {}
                Write-TaC9Progress "WARN" `$total `$total "Final network safe repair timed out."
            } else {
                `$netExit = 0; try { `$netExit = [int]`$np.ExitCode } catch { `$netExit = 0 }
                if (`$netExit -eq 0) { Write-TaC9Progress "NETWORK_SAFE_OK" `$total `$total "Network Repair - Dual-PC / VPN Safe completed last." }
                else { Write-TaC9Progress "WARN" `$total `$total ("Network safe repair finished with exit code " + `$netExit + ". Check Logs folder.") }
            }
        } else {
            Write-TaC9Progress "WARN" `$total `$total "Network safe repair script missing."
        }
    } catch {
        Write-TaC9Progress "WARN" `$total `$total ("Network safe repair had a non-fatal warning: " + `$_.Exception.Message)
    }
}

Write-Host ""
Write-Host "============================================================" -ForegroundColor Green
Write-Host "TAC9 APPLY DONE. REBOOT REQUIRED." -ForegroundColor Green
Write-Host "Master log: `$MasterLog" -ForegroundColor Cyan
Write-Host "============================================================" -ForegroundColor Green
Write-TaC9Progress "DONE" `$total `$total ("Done: " + `$RunLabel + ". Reboot your PC to apply everything.")
try { Stop-Transcript | Out-Null } catch {}
exit 0
"@
    Set-Content -LiteralPath $runner -Value $content -Encoding UTF8

    # V26: validate generated runner before launching so Apply Selected does not fail instantly.
    try {
        $tokens = $null
        $parseErrors = $null
        [System.Management.Automation.Language.Parser]::ParseFile($runner, [ref]$tokens, [ref]$parseErrors) | Out-Null
        if ($parseErrors -and $parseErrors.Count -gt 0) {
            $errText = ($parseErrors | Select-Object -First 3 | ForEach-Object { $_.Message }) -join " | "
            $parseLog = Join-Path $LogsDir "00_APPLY_SELECTED_RUNNER_PARSE_ERROR.log"
            ("Generated runner parse failed: " + $errText) | Set-Content -LiteralPath $parseLog -Encoding UTF8 -Force
            throw ("Generated runner parse failed: " + $errText)
        }
    } catch {
        [System.Windows.Forms.MessageBox]::Show(
            "TaC9 could not validate the generated apply runner.`n`nV30 checks the runner before launching. `n`n" + $_.Exception.Message + "`n`nOpen Logs and send the parse error log.",
            "TaC9 Runner Validation Error",
            [System.Windows.Forms.MessageBoxButtons]::OK,
            [System.Windows.Forms.MessageBoxIcon]::Error
        ) | Out-Null
        return $null
    }

    return $runner
}

function Start-TaC9ApplyProcessHidden {
    param(
        [Parameter(Mandatory)][string]$RunnerPath,
        [string]$StdoutPath = '',
        [string]$StderrPath = ''
    )

    if (-not (Test-Path -LiteralPath $RunnerPath -PathType Leaf)) {
        throw "TaC9 apply runner was not found: $RunnerPath"
    }

    $psExe = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    if (-not (Test-Path -LiteralPath $psExe -PathType Leaf)) { $psExe = 'powershell.exe' }
    $argLine = '-NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -WindowStyle Hidden -File "' + ([string]$RunnerPath).Replace('"','\"') + '"'
    $workingDirectory = if (Test-Path -LiteralPath $ScriptsDir -PathType Container) { $ScriptsDir } else { Split-Path -Parent $RunnerPath }

    if (-not (Is-Admin)) {
        $process = Start-Process -FilePath $psExe -ArgumentList $argLine -WorkingDirectory $workingDirectory -Verb RunAs -WindowStyle Hidden -PassThru -ErrorAction Stop
    } else {
        if ([string]::IsNullOrWhiteSpace($StdoutPath)) { $StdoutPath = $RunnerPath + '.worker.out.log' }
        if ([string]::IsNullOrWhiteSpace($StderrPath)) { $StderrPath = $RunnerPath + '.worker.err.log' }
        foreach ($path in @($StdoutPath,$StderrPath)) {
            $parent = Split-Path -Parent $path
            if ($parent) { New-Item -ItemType Directory -Path $parent -Force | Out-Null }
            Remove-Item -LiteralPath $path -Force -ErrorAction SilentlyContinue
        }
        foreach ($value in @($psExe,$RunnerPath,$StdoutPath,$StderrPath)) {
            if ([string]$value -match '[\x00\r\n"]') { throw 'A TaC9 worker path contains an unsupported character.' }
        }

        # Windows PowerShell 5.1 can return a Process object with a blank
        # ExitCode when Start-Process owns both redirected streams. Let cmd
        # perform only the file redirection so the returned wrapper retains
        # the worker's real exit code and still gives taskkill a complete tree.
        $cmdExe = Join-Path $env:SystemRoot 'System32\cmd.exe'
        if (-not (Test-Path -LiteralPath $cmdExe -PathType Leaf)) { $cmdExe = 'cmd.exe' }
        $safePsExe = ([string]$psExe).Replace('%','%%')
        $safeRunner = ([string]$RunnerPath).Replace('%','%%')
        $safeStdout = ([string]$StdoutPath).Replace('%','%%')
        $safeStderr = ([string]$StderrPath).Replace('%','%%')
        $cmdArguments = '/d /s /c ""' + $safePsExe + '" -NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -WindowStyle Hidden -File "' + $safeRunner + '" 1>"' + $safeStdout + '" 2>"' + $safeStderr + '""'
        $startInfo = New-Object System.Diagnostics.ProcessStartInfo
        $startInfo.FileName = $cmdExe
        $startInfo.Arguments = $cmdArguments
        $startInfo.WorkingDirectory = $workingDirectory
        $startInfo.UseShellExecute = $false
        $startInfo.CreateNoWindow = $true
        $startInfo.WindowStyle = [System.Diagnostics.ProcessWindowStyle]::Hidden
        $process = New-Object System.Diagnostics.Process
        $process.StartInfo = $startInfo
        if (-not $process.Start()) { throw 'Windows did not start the TaC9 apply worker.' }
    }

    if ($null -eq $process) { throw 'Windows did not return a process for the TaC9 apply worker.' }
    try { $process | Add-Member -NotePropertyName TaC9RunnerPath -NotePropertyValue $RunnerPath -Force } catch {}
    try { $process | Add-Member -NotePropertyName TaC9StdoutPath -NotePropertyValue $StdoutPath -Force } catch {}
    try { $process | Add-Member -NotePropertyName TaC9StderrPath -NotePropertyValue $StderrPath -Force } catch {}
    return $process
}

function Test-TaC9ApplyProcessExited {
    param([object]$Process)

    if ($null -eq $Process) { return $true }
    try {
        if ($Process.WaitForExit(0)) {
            try { $Process.WaitForExit() } catch {}
            return $true
        }
    } catch {}
    try { $Process.Refresh(); return [bool]$Process.HasExited } catch {}
    try { return ($null -eq (Get-Process -Id ([int]$Process.Id) -ErrorAction SilentlyContinue)) } catch { return $true }
}

function Stop-TaC9ApplyProcessTree {
    param([object]$Process)

    if ($null -eq $Process) { return $true }
    try { if (Test-TaC9ApplyProcessExited -Process $Process) { return $true } } catch { return $true }

    $processId = 0
    try { $processId = [int]$Process.Id } catch {}
    if ($processId -le 0) { return $false }

    try {
        $taskkill = Join-Path $env:SystemRoot 'System32\taskkill.exe'
        if (-not (Test-Path -LiteralPath $taskkill -PathType Leaf)) { $taskkill = 'taskkill.exe' }
        $killer = Start-Process -FilePath $taskkill -ArgumentList @('/PID',[string]$processId,'/T','/F') -WindowStyle Hidden -PassThru -Wait -ErrorAction Stop
        try { $Process.Refresh() } catch {}
        return ($killer.ExitCode -eq 0 -or $Process.HasExited)
    } catch {
        try { $Process.Kill(); $Process.WaitForExit(5000); return $Process.HasExited } catch { return $false }
    }
}

function Get-TaC9ApplyWorkerDiagnostic {
    param([object]$Process,[int]$MaximumCharacters = 1800)

    $parts = New-Object Collections.Generic.List[string]
    foreach ($propertyName in @('TaC9StderrPath','TaC9StdoutPath')) {
        $path = ''
        try { $path = [string]$Process.$propertyName } catch {}
        if ([string]::IsNullOrWhiteSpace($path) -or -not (Test-Path -LiteralPath $path -PathType Leaf)) { continue }
        try {
            $content = [IO.File]::ReadAllText($path)
            if (-not [string]::IsNullOrWhiteSpace($content)) {
                $label = if ($propertyName -eq 'TaC9StderrPath') { 'Worker error output' } else { 'Worker output' }
                $parts.Add($label + ' (' + $path + '):' + [Environment]::NewLine + $content.Trim())
            }
        } catch {}
    }

    $diagnostic = ($parts -join ([Environment]::NewLine + [Environment]::NewLine)).Trim()
    if ($diagnostic.Length -gt $MaximumCharacters) {
        $diagnostic = $diagnostic.Substring($diagnostic.Length - $MaximumCharacters)
    }
    return $diagnostic
}

function Read-TaC9SharedProgressLines {
    param([string]$Path)
    try {
        if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return @() }
        $stream=[IO.FileStream]::new($Path,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::ReadWrite)
        try {
            $reader=[IO.StreamReader]::new($stream,[Text.UTF8Encoding]::new($false),$true)
            try { $content=$reader.ReadToEnd() } finally { $reader.Dispose() }
        } finally { $stream.Dispose() }
        if ([string]::IsNullOrEmpty($content)) { return @() }
        $lastCompleteNewline = $content.LastIndexOf("`n", [StringComparison]::Ordinal)
        if ($lastCompleteNewline -lt 0) { return @() }
        $content = $content.Substring(0,$lastCompleteNewline).TrimEnd([char[]]@("`r","`n"))
        if ([string]::IsNullOrEmpty($content)) { return @() }
        return @($content -split '\r?\n')
    } catch { return @() }
}
function Show-TaC9ApplyProgressWindow {
    param([string]$RunnerPath, [object[]]$Selected, [string]$ProgressPath, [string]$RunLabel = "Selected Cards")

    try { New-Item -ItemType Directory -Path $LogsDir -Force | Out-Null } catch {}
    $safeRunLabel = ([string]$RunLabel -replace '[^A-Za-z0-9_-]','_').Trim('_')
    if ([string]::IsNullOrWhiteSpace($safeRunLabel)) { $safeRunLabel = 'Apply' }
    $sessionLog = Join-Path $LogsDir ("TaC9_UI_" + $safeRunLabel + '_' + (Get-Date -Format 'yyyyMMdd_HHmmss') + '.log')
    $workerStdout = $sessionLog + '.worker.out.log'
    $workerStderr = $sessionLog + '.worker.err.log'
    try {
        $initialLine = 'LAUNCH|0|100|Preparing and starting the TaC9 worker...' + [Environment]::NewLine
        [IO.File]::WriteAllText($ProgressPath, $initialLine, [Text.UTF8Encoding]::new($false))
    } catch {
        throw "TaC9 could not initialize its progress file: $ProgressPath`n$($_.Exception.Message)"
    }
    try {
        @(
            'TaC9 Windows Optimization App - apply session',
            ('Started: ' + (Get-Date).ToString('o')),
            ('Run: ' + $RunLabel),
            ('Runner: ' + $RunnerPath),
            ('Progress source: ' + $ProgressPath),
            ('Worker output: ' + $workerStdout),
            ('Worker errors: ' + $workerStderr),
            ''
        ) | Set-Content -LiteralPath $sessionLog -Encoding UTF8 -Force
    } catch {}

    $pf = New-Object TaC9FlickerFreeForm
    $pf.Text = 'TaC9 Applying - ' + $RunLabel
    $pf.Size = Sz 1240 800
    $pf.MinimumSize = Sz 1040 720
    $pf.StartPosition = 'Manual'
    try {
        $pf.Location = Pt ([Math]::Max(0, $form.Left + [int](($form.Width - $pf.Width) / 2))) ([Math]::Max(0, $form.Top + 40))
    } catch { $pf.StartPosition = 'CenterScreen' }
    $pf.BackColor = $script:TaC9Dark
    try { Add-TaC9InstallerProgressChrome -Form $pf -ModeLabel 'WINDOWS TWEAKS' } catch { try { Set-BackgroundImageSafe $pf } catch {} }
    $pf.FormBorderStyle = [System.Windows.Forms.FormBorderStyle]::Sizable
    $pf.MaximizeBox = $true
    $pf.MinimizeBox = $true
    try { $pf.TopMost = $false } catch {}

    $title = New-Object System.Windows.Forms.Label
    $title.Text = 'TaC-_-9s Windows Setup'
    $title.Font = FontT 25 ([System.Drawing.FontStyle]::Bold)
    $title.ForeColor = $script:TaC9Text
    $title.BackColor = [System.Drawing.Color]::Transparent
    $title.Location = Pt 184 72
    $title.Size = Sz 760 44
    $title.TextAlign = [System.Drawing.ContentAlignment]::MiddleLeft
    $pf.Controls.Add($title)

    $subTitle = New-Object System.Windows.Forms.Label
    $subTitle.Text = 'Applying TaC9 optimization cards silently'
    $subTitle.Font = FontT 13 ([System.Drawing.FontStyle]::Regular)
    $subTitle.ForeColor = $script:TaC9Muted
    $subTitle.BackColor = [System.Drawing.Color]::Transparent
    $subTitle.Location = Pt 186 116
    $subTitle.Size = Sz 760 30
    $subTitle.TextAlign = [System.Drawing.ContentAlignment]::MiddleLeft
    $pf.Controls.Add($subTitle)

    $statusLabel = New-Object System.Windows.Forms.Label
    $statusLabel.Text = 'Preparing the TaC9 worker...'
    $statusLabel.Font = FontT 14 ([System.Drawing.FontStyle]::Bold)
    $statusLabel.ForeColor = $script:TaC9Text
    $statusLabel.BackColor = [System.Drawing.Color]::Transparent
    $statusLabel.AutoEllipsis = $false
    $statusLabel.TextAlign = [System.Drawing.ContentAlignment]::MiddleLeft
    $statusLabel.Padding = New-Object System.Windows.Forms.Padding(4,0,8,0)
    $pf.Controls.Add($statusLabel)

    $pctLbl = New-Object System.Windows.Forms.Label
    $pctLbl.Text = '0%'
    $pctLbl.Font = FontT 22 ([System.Drawing.FontStyle]::Bold)
    $pctLbl.ForeColor = $script:TaC9Yellow
    $pctLbl.BackColor = [System.Drawing.Color]::Transparent
    $pctLbl.TextAlign = [System.Drawing.ContentAlignment]::MiddleRight
    $pf.Controls.Add($pctLbl)

    $bar = New-Object System.Windows.Forms.ProgressBar
    $bar.Minimum = 0
    $bar.Maximum = 100
    $bar.Value = 0
    $pf.Controls.Add($bar)

    $taskCard = New-TaC9ProgressCard 0 0 320 190
    $taskTitle = New-Object System.Windows.Forms.Label
    $taskTitle.Text = 'Current task'
    $taskTitle.Font = FontT 14 ([System.Drawing.FontStyle]::Bold)
    $taskTitle.ForeColor = $script:TaC9Text
    $taskTitle.BackColor = [System.Drawing.Color]::Transparent
    $taskTitle.Location = Pt 16 14
    $taskTitle.Size = Sz 288 26
    $taskTitle.TextAlign = [System.Drawing.ContentAlignment]::MiddleLeft
    $taskCard.Controls.Add($taskTitle)
    $taskDetail = New-Object System.Windows.Forms.Label
    $taskDetail.Text = 'Queued: ' + $RunLabel
    $taskDetail.Font = FontT 10.5 ([System.Drawing.FontStyle]::Regular)
    $taskDetail.ForeColor = $script:TaC9Muted
    $taskDetail.BackColor = [System.Drawing.Color]::Transparent
    $taskDetail.Location = Pt 16 48
    $taskDetail.Size = Sz 288 126
    $taskDetail.AutoEllipsis = $false
    $taskDetail.TextAlign = [System.Drawing.ContentAlignment]::TopLeft
    $taskDetail.Padding = New-Object System.Windows.Forms.Padding(0,4,0,0)
    $taskCard.Controls.Add($taskDetail)
    $pf.Controls.Add($taskCard)

    $policyCard = New-TaC9ProgressCard 0 0 320 145
    $policyTitle = New-Object System.Windows.Forms.Label
    $policyTitle.Text = 'Setup policy'
    $policyTitle.Font = FontT 14 ([System.Drawing.FontStyle]::Bold)
    $policyTitle.ForeColor = $script:TaC9Text
    $policyTitle.BackColor = [System.Drawing.Color]::Transparent
    $policyTitle.Location = Pt 16 14
    $policyTitle.Size = Sz 288 26
    $policyTitle.TextAlign = [System.Drawing.ContentAlignment]::MiddleLeft
    $policyCard.Controls.Add($policyTitle)
    $policy = New-Object System.Windows.Forms.Label
    $policy.Text = "Console windows: hidden`r`nLogs: C:\ProgramData\TaC9\Logs\Windows`r`nRestart: prompted at finish"
    $policy.Font = FontT 9.5 ([System.Drawing.FontStyle]::Regular)
    $policy.ForeColor = $script:TaC9Muted
    $policy.BackColor = [System.Drawing.Color]::Transparent
    $policy.Location = Pt 16 48
    $policy.Size = Sz 288 82
    $policy.AutoEllipsis = $false
    $policy.TextAlign = [System.Drawing.ContentAlignment]::TopLeft
    $policy.Padding = New-Object System.Windows.Forms.Padding(0,4,0,0)
    $policyCard.Controls.Add($policy)
    $pf.Controls.Add($policyCard)

    $logBox = New-Object System.Windows.Forms.RichTextBox
    $logBox.ReadOnly = $true
    $logBox.WordWrap = $true
    $logBox.ScrollBars = [System.Windows.Forms.RichTextBoxScrollBars]::Vertical
    $logBox.DetectUrls = $false
    $logBox.Font = FontT 10
    $logBox.BackColor = [System.Drawing.Color]::FromArgb(3, 5, 9)
    $logBox.ForeColor = $script:TaC9Text
    $logBox.BorderStyle = [System.Windows.Forms.BorderStyle]::FixedSingle
    foreach ($it in @($Selected)) {
        if ($null -ne $it) { $logBox.AppendText(('QUEUED   - ' + [string]$it.Name + [Environment]::NewLine)) }
    }
    $pf.Controls.Add($logBox)

    $note = New-Object System.Windows.Forms.Label
    $note.Text = 'Please leave TaC9 open while Windows repair tools are running. DISM and SFC can pause without being stuck; the percentage above comes directly from Windows.'
    $note.Font = FontT 9.5 ([System.Drawing.FontStyle]::Bold)
    $note.ForeColor = $script:TaC9Yellow
    $note.BackColor = [System.Drawing.Color]::Transparent
    $note.AutoEllipsis = $false
    $note.TextAlign = [System.Drawing.ContentAlignment]::MiddleLeft
    $pf.Controls.Add($note)

    $closeButton = New-Object System.Windows.Forms.Button
    $closeButton.Text = 'CANCEL RUN'
    $closeButton.Enabled = $true
    $closeButton.Size = Sz 150 40
    Style-TaC9FlatButton $closeButton 'Dark'
    $closeButton.Add_Click({ $pf.Close() })
    $pf.Controls.Add($closeButton)

    $openLog = New-Object System.Windows.Forms.Button
    $openLog.Text = 'OPEN LOGS'
    $openLog.Enabled = $true
    $openLog.Size = Sz 150 40
    Style-TaC9FlatButton $openLog 'Blue'
    $openLog.Add_Click({
        try { Start-TaC9WinExternalTopMost -FilePath 'explorer.exe' -ArgumentList ('"' + $LogsDir + '"') -FallbackNames @('explorer') | Out-Null } catch {}
    })
    $pf.Controls.Add($openLog)

    $appendLine = {
        param([string]$Line)
        if ([string]::IsNullOrWhiteSpace($Line)) { return }
        try {
            $logBox.AppendText($Line + [Environment]::NewLine)
            $logBox.SelectionStart = $logBox.TextLength
            $logBox.ScrollToCaret()
        } catch {}
        try { Add-Content -LiteralPath $sessionLog -Value $Line -Encoding UTF8 -Force } catch {}
    }.GetNewClosure()

    $updateProgressLayout = {
        try {
            $clientW = [Math]::Max(1000, $pf.ClientSize.Width)
            $clientH = [Math]::Max(680, $pf.ClientSize.Height)
            # Keep every interactive control one pixel inside the chrome's
            # 45-pixel yellow frame, including at the 1040x720 minimum size.
            $margin = 46
            $gap = 18
            $rightW = [Math]::Min(340, [Math]::Max(292, [int]($clientW * 0.29)))
            $rightX = $clientW - $margin - $rightW
            $leftX = $margin
            $leftW = [Math]::Max(590, $rightX - $gap - $leftX)
            $statusY = 184
            $statusH = 88
            $barY = 278
            $logY = 320
            $buttonY = $clientH - 58
            $noteY = $buttonY - 58
            $logH = [Math]::Max(220, $noteY - $logY - 12)

            $title.Width = [Math]::Max(520, $clientW - 260)
            $subTitle.Width = [Math]::Max(520, $clientW - 260)
            $statusLabel.Location = Pt $leftX $statusY
            $statusLabel.Size = Sz ($leftW - 100) $statusH
            $pctLbl.Location = Pt ($leftX + $leftW - 98) ($statusY + 14)
            $pctLbl.Size = Sz 98 48
            $bar.Location = Pt $leftX $barY
            $bar.Size = Sz $leftW 27
            $logBox.Location = Pt $leftX $logY
            $logBox.Size = Sz $leftW $logH

            $taskCard.Location = Pt $rightX $statusY
            $taskCard.Size = Sz $rightW 190
            $taskTitle.Width = $rightW - 32
            $taskDetail.Size = Sz ($rightW - 32) 128
            $policyCard.Location = Pt $rightX ($statusY + 207)
            $policyCard.Size = Sz $rightW 145
            $policyTitle.Width = $rightW - 32
            $policy.Size = Sz ($rightW - 32) 82

            $note.Location = Pt $leftX $noteY
            $note.Size = Sz ($clientW - (2 * $margin)) 48
            $closeButton.Location = Pt ($clientW - $margin - 150) $buttonY
            $openLog.Location = Pt ($clientW - $margin - 312) $buttonY
        } catch {}
    }.GetNewClosure()
    $pf.Add_Resize({ & $updateProgressLayout }.GetNewClosure())
    & $updateProgressLayout

    $timer = New-Object System.Windows.Forms.Timer
    $timer.Interval = 350
    $finalProgressDrainMilliseconds = 2000
    $runState = [pscustomobject]@{
        SeenLines = 0
        Process = $null
        FinalShown = $false
        ImagePromptShown = $false
        SfcPromptShown = $false
        HadWarnings = $false
        CompletionSeen = $false
        StartedUtc = [DateTime]::UtcNow
        LastProgressUtc = [DateTime]::UtcNow
        ExitObservedUtc = [DateTime]::MinValue
        LastMonitorError = ''
        VisibleImagePhase = ''
        ImageResults = New-Object System.Collections.Generic.List[string]
    }

    $pf.Add_Shown({
        try {
            $runState.Process = Start-TaC9ApplyProcessHidden -RunnerPath $RunnerPath -StdoutPath $workerStdout -StderrPath $workerStderr
            $runState.StartedUtc = [DateTime]::UtcNow
            $runState.LastProgressUtc = [DateTime]::UtcNow
            $statusLabel.Text = 'Started. Applying: ' + $RunLabel
            & $appendLine ('SESSION  - Worker PID ' + [string]$runState.Process.Id + ' started. Session log: ' + $sessionLog)
            $timer.Start()
        } catch {
            $runState.FinalShown = $true
            $statusLabel.Text = 'The TaC9 worker could not start.'
            & $appendLine ('ERROR    - ' + $_.Exception.Message)
            $closeButton.Text = 'CLOSE'
            $openLog.Enabled = $true
        }
    }.GetNewClosure())

    $timer.Add_Tick({
        try {
            if (Test-Path -LiteralPath $ProgressPath -PathType Leaf) {
                $lines = @(Read-TaC9SharedProgressLines -Path $ProgressPath)
                if ($lines.Count -lt $runState.SeenLines) { $runState.SeenLines = 0 }
                if ($lines.Count -gt $runState.SeenLines) {
                    for ($lineIndex = $runState.SeenLines; $lineIndex -lt $lines.Count; $lineIndex++) {
                        $line = [string]$lines[$lineIndex]
                        if ([string]::IsNullOrWhiteSpace($line)) { continue }
                        $parts = $line -split '\|', 4
                        if ($parts.Count -lt 4) { & $appendLine $line; continue }

                        $state = [string]$parts[0]
                        $index = 0
                        $total = 0
                        [void][int]::TryParse([string]$parts[1], [ref]$index)
                        [void][int]::TryParse([string]$parts[2], [ref]$total)
                        $message = [string]$parts[3]
                        $statusLabel.Text = $message
                        $taskDetail.Text = $message
                        $subTitle.Text = if ($state -eq 'IMAGE_PROGRESS') { 'Live DISM / SFC progress reported by Windows' } else { 'Overall TaC9 optimization progress' }
                        $runState.LastProgressUtc = [DateTime]::UtcNow

                        if ($total -gt 0) {
                            $percent = if ($state -eq 'IMAGE_PROGRESS') {
                                [Math]::Min(100, [Math]::Max(0, $index))
                            } else {
                                [Math]::Min(100, [Math]::Max(0, [int][Math]::Round(([double]$index / [double]$total) * 100, 0)))
                            }
                            $bar.Value = $percent
                            $percentText = [string]$percent + '%'
                            if ($state -eq 'IMAGE_PROGRESS') {
                                $reportedPercents = [regex]::Matches($message, '(?<!\d)(\d{1,3}(?:[\.,]\d+)?)%')
                                if ($reportedPercents.Count -gt 0) {
                                    $percentText = $reportedPercents[$reportedPercents.Count - 1].Groups[1].Value.Replace(',','.') + '%'
                                }
                            }
                            $pctLbl.Text = $percentText
                        }

                        if ($state -eq 'IMAGE_PROGRESS') {
                            $visiblePhase = if ($message -match '(?i)\bSFC\b') { 'SFC' } else { 'DISM' }
                            if ($runState.VisibleImagePhase -ne $visiblePhase) {
                                $runState.VisibleImagePhase = $visiblePhase
                                if ($visiblePhase -eq 'SFC') {
                                    & $appendLine 'STARTING   - SFC /scannow is starting. Do not close TaC9, end SFC, or restart until TaC9 reports that it finished. The exact live percentage is shown above.'
                                } else {
                                    & $appendLine 'STARTED    - DISM RestoreHealth started. Do not close TaC9, end DISM, or restart until TaC9 reports that it finished. The exact live percentage is shown above.'
                                }
                            }
                        } elseif ($state -notin @('IMAGE_RESULT','DISM_DONE','SFC_DONE','ASK_SFC')) {
                            & $appendLine (("{0,-10} - {1}" -f $state, $message))
                        }
                        if ($state -in @('WARN','DONE_WARN')) { $runState.HadWarnings = $true }
                        if ($state -in @('DONE','DONE_WARN')) { $runState.CompletionSeen = $true }
                        if ($state -in @('IMAGE_RESULT','DISM_DONE','SFC_DONE') -and $message -match '^(?:DISM|SFC) RESULT:') {
                            if (-not $runState.ImageResults.Contains($message)) { $runState.ImageResults.Add($message) | Out-Null }
                        }

                        if ($state -eq 'ASK_IMAGE_REPAIR' -and -not $runState.ImagePromptShown) {
                            $runState.ImagePromptShown = $true
                            $choice = 'NO'
                            try {
                                $answer = Show-TaC9TopMostMessageBox -Owner $pf -Text "System Cleanup is finished.`n`nRun DISM RestoreHealth and then SFC /scannow?`n`nThe progress bar will use the percentages reported by Windows. These tools can pause for several minutes without being stuck." -Title 'TaC9 Windows Image Repair' -Buttons ([System.Windows.Forms.MessageBoxButtons]::YesNo) -Icon ([System.Windows.Forms.MessageBoxIcon]::Question) -DefaultButton ([System.Windows.Forms.MessageBoxDefaultButton]::Button2)
                                if ($answer -eq [System.Windows.Forms.DialogResult]::Yes) { $choice = 'YES' }
                            } catch {}
                            $choicePath = [string]($ProgressPath + '.image_repair_choice.txt')
                            try { [IO.File]::WriteAllText($choicePath, $choice, [Text.Encoding]::ASCII) } catch { try { Set-Content -LiteralPath $choicePath -Value $choice -Encoding ASCII -Force } catch {} }
                            & $appendLine ('CHOICE    - DISM/SFC: ' + $choice)
                        }

                        if ($state -eq 'ASK_SFC' -and -not $runState.SfcPromptShown) {
                            $runState.SfcPromptShown = $true
                            $sfcChoicePath = [string]($ProgressPath + '.sfc_choice.txt')
                            try { [IO.File]::WriteAllText($sfcChoicePath, 'YES', [Text.Encoding]::ASCII) } catch { try { Set-Content -LiteralPath $sfcChoicePath -Value 'YES' -Encoding ASCII -Force } catch {} }
                            & $appendLine 'SFC       - Starting automatically after DISM.'
                        }
                    }
                    $runState.SeenLines = $lines.Count
                }
            }

            $workerExited = $false
            if ($null -ne $runState.Process) { $workerExited = Test-TaC9ApplyProcessExited -Process $runState.Process }

            if ($null -ne $runState.Process -and -not $workerExited) {
                $elapsed = [DateTime]::UtcNow - $runState.StartedUtc
                $quietFor = [DateTime]::UtcNow - $runState.LastProgressUtc
                if ($quietFor.TotalSeconds -ge 10) {
                    $taskDetail.Text = ('Worker active - elapsed {0:mm\:ss}{1}Waiting for the current Windows operation to report progress.' -f $elapsed,[Environment]::NewLine)
                }
            }

            if ($null -ne $runState.Process -and $workerExited -and -not $runState.FinalShown) {
                if ($runState.ExitObservedUtc -eq [DateTime]::MinValue) {
                    $runState.ExitObservedUtc = [DateTime]::UtcNow
                    try { $runState.Process.WaitForExit() } catch {}
                }
                $exitDrainElapsed = [DateTime]::UtcNow - $runState.ExitObservedUtc
                if (-not $runState.CompletionSeen -and $exitDrainElapsed.TotalMilliseconds -lt $finalProgressDrainMilliseconds) {
                    $statusLabel.Text = 'Windows finished the worker. TaC9 is reading the final completion record...'
                    $taskDetail.Text = "Finalizing`r`nReading the final Windows result"
                    return
                }
                $runState.FinalShown = $true
                $timer.Stop()
                $exitCode = 99
                try { $exitCode = [int]$runState.Process.ExitCode } catch {}
                try { Add-Content -LiteralPath $sessionLog -Value ('Finished: ' + (Get-Date).ToString('o') + '; Exit code: ' + $exitCode) -Encoding UTF8 -Force } catch {}
                $closeButton.Text = 'CLOSE'
                $openLog.Enabled = $true

                if ($exitCode -eq 0 -and $runState.CompletionSeen) {
                    $bar.Value = 100
                    $pctLbl.Text = '100%'
                    $isRestore = ($RunLabel -eq 'Restore Previous Personal Settings')
                    if ($runState.HadWarnings) {
                        $statusLabel.Text = 'Finished with warnings. Your settings were applied; open Logs to review skipped or unsupported items.'
                        $taskDetail.Text = "Complete with warnings`r`nOpen Logs for details"
                    } elseif ($isRestore) {
                        $statusLabel.Text = 'Previous Personal Settings were restored.'
                        $taskDetail.Text = "Restore complete`r`nRestart required"
                    } else {
                        $statusLabel.Text = 'Finished successfully. Restart to complete the selected changes.'
                        $taskDetail.Text = "Complete`r`nRestart recommended"
                    }

                    $imageResultText = if ($runState.ImageResults.Count -gt 0) {
                        "`n`nWindows repair results:`n" + ($runState.ImageResults.ToArray() -join "`n")
                    } else { '' }
                    $doneText = if ($isRestore) {
                        "TaC9 restored the saved Personal Settings state.`n`nRestart now to complete the rollback?"
                    } elseif ($runState.HadWarnings) {
                        "TaC9 finished with one or more skipped, unsupported, or partial items. This is not a fatal app error.$imageResultText`n`nLog folder:`n$LogsDir`n`nRestart now to complete the changes that applied?"
                    } else {
                        "TaC9 finished $RunLabel successfully.$imageResultText`n`nRestart now to complete the changes?"
                    }
                    $doneTitle = if ($runState.HadWarnings) { 'TaC9 Finished With Warnings' } elseif ($isRestore) { 'TaC9 Settings Restored' } else { 'TaC9 Finished' }
                    $doneIcon = if ($runState.HadWarnings) { [System.Windows.Forms.MessageBoxIcon]::Warning } else { [System.Windows.Forms.MessageBoxIcon]::Information }
                    $restartChoice = Show-TaC9TopMostMessageBox -Owner $pf -Text $doneText -Title $doneTitle -Buttons ([System.Windows.Forms.MessageBoxButtons]::YesNo) -Icon $doneIcon -DefaultButton ([System.Windows.Forms.MessageBoxDefaultButton]::Button2)
                    if (Test-TaC9ExplicitRestartApproval -Decision $restartChoice) {
                        $shutdownPath = Join-Path $env:SystemRoot 'System32\shutdown.exe'
                        Start-Process -FilePath $shutdownPath -ArgumentList '/r /t 15 /c "TaC9 optimization complete. Restarting to apply settings."' -WindowStyle Hidden -ErrorAction Stop
                        & $appendLine 'RESTART   - Explicit Yes received; restart scheduled in 15 seconds.'
                    } else {
                        $statusLabel.Text = 'Finished. Restart was not scheduled; restart manually when ready.'
                        & $appendLine 'RESTART - No restart scheduled because Yes was not explicitly selected.'
                    }
                } else {
                    $statusLabel.Text = 'The TaC9 worker stopped before it completed. Open Logs for the saved details.'
                    $taskDetail.Text = "Stopped`r`nExit code: $exitCode`r`nOpen Logs"
                    & $appendLine ('FATAL     - Worker exit code: ' + $exitCode)
                    if ($exitCode -eq 0 -and -not $runState.CompletionSeen) { & $appendLine 'FATAL     - Worker exited without writing a DONE progress record.' }
                    $diagnostic = Get-TaC9ApplyWorkerDiagnostic -Process $runState.Process
                    if (-not [string]::IsNullOrWhiteSpace($diagnostic)) { & $appendLine $diagnostic }
                    $diagnosticSummary = if ([string]::IsNullOrWhiteSpace($diagnostic)) { 'No console error text was reported. The runner, progress, and session paths are saved below.' } else { $diagnostic }
                    $failedImageResultText = if ($runState.ImageResults.Count -gt 0) { "`n`nWindows repair results:`n" + ($runState.ImageResults.ToArray() -join "`n") } else { '' }
                    $errorText = "TaC9 did not finish this run.`n`nRun: $RunLabel`nExit code: $exitCode$failedImageResultText`n`n$diagnosticSummary`n`nSession log:`n$sessionLog`n`nProgress log:`n$ProgressPath`n`nWorker error log:`n$workerStderr"
                    Show-TaC9TopMostMessageBox -Owner $pf -Text $errorText -Title 'TaC9 Apply Error' -Buttons ([System.Windows.Forms.MessageBoxButtons]::OK) -Icon ([System.Windows.Forms.MessageBoxIcon]::Warning) | Out-Null
                }
            }
        } catch {
            $monitorMessage = [string]$_.Exception.Message
            if ($monitorMessage -ne $runState.LastMonitorError) {
                $runState.LastMonitorError = $monitorMessage
                & $appendLine ('UI MONITOR WARNING - ' + $monitorMessage)
            }
        }
    }.GetNewClosure())

    $pf.Add_FormClosing({
        $workerActive = $false
        try { $workerActive = ($timer.Enabled -and -not $runState.FinalShown -and $null -ne $runState.Process -and -not (Test-TaC9ApplyProcessExited -Process $runState.Process)) } catch {}
        if ($workerActive) {
            $answer = Show-TaC9TopMostMessageBox -Owner $pf -Text "TaC9 is still applying settings.`n`nYES = stop the active worker and all of its child processes, then close.`nNO = keep the run active and leave this window open.`n`nStopping during DISM or SFC is not recommended unless the run is genuinely stuck." -Title 'Stop TaC9 Run?' -Buttons ([System.Windows.Forms.MessageBoxButtons]::YesNo) -Icon ([System.Windows.Forms.MessageBoxIcon]::Warning) -DefaultButton ([System.Windows.Forms.MessageBoxDefaultButton]::Button2)
            if ($answer -ne [System.Windows.Forms.DialogResult]::Yes) {
                $_.Cancel = $true
            } else {
                $statusLabel.Text = 'Stopping the active TaC9 worker...'
                & $appendLine ('CANCEL    - Stop requested for worker PID ' + [string]$runState.Process.Id + '.')
                $stopped = Stop-TaC9ApplyProcessTree -Process $runState.Process
                if ($stopped) {
                    $runState.FinalShown = $true
                    $timer.Stop()
                    & $appendLine 'CANCEL    - Worker process tree stopped.'
                } else {
                    & $appendLine 'ERROR     - Windows could not confirm that the worker process tree stopped.'
                    Show-TaC9TopMostMessageBox -Owner $pf -Text "Windows could not confirm that the TaC9 worker stopped.`n`nThe progress window will remain open. Use Open Logs and send the latest session log." -Title 'TaC9 Stop Warning' -Buttons ([System.Windows.Forms.MessageBoxButtons]::OK) -Icon ([System.Windows.Forms.MessageBoxIcon]::Warning) | Out-Null
                    $_.Cancel = $true
                }
            }
        }
    }.GetNewClosure())

    $pf.Add_FormClosed({ try { $timer.Stop(); $timer.Dispose() } catch {} }.GetNewClosure())

    [void]$pf.ShowDialog($form)
}

function Invoke-TaC9ApplyTweaksByItems {
    param(
        [object[]]$SelectedItems,
        [string]$RunLabel,
        [string]$ConfirmTitle,
        [bool]$CleanupLast = $false,
        [bool]$AskImageRepairAfterCleanup = $false
    )
    $selected = @(Sort-TaC9ItemsForRun -Items $SelectedItems -CleanupLast $CleanupLast)

    # Startup Apps handling is intentionally removed from Apply-All flows.
    # TaC9 no longer changes Windows Settings > Apps > Startup entries.
    $selectedOrdersForApplyAllCheck = @($selected | ForEach-Object { try { [int]$_.Order } catch { -1 } })
    $applyAllStyleRun = $false
    if ($RunLabel -match '^(Set 1|Set 2|Set 3|All 3 Sets)') { $applyAllStyleRun = $true }
    if ($selectedOrdersForApplyAllCheck -contains 23) { $applyAllStyleRun = $true }
    if ($applyAllStyleRun -and -not ($selectedOrdersForApplyAllCheck -contains 7)) {
        $powerPlanCard = $script:Items | Where-Object { [int]$_.Order -eq 7 } | Select-Object -First 1
        if ($powerPlanCard) {
            $selected = @($selected + $powerPlanCard)
            $selected = @(Sort-TaC9ItemsForRun -Items $selected -CleanupLast $CleanupLast)
            $selectedOrdersForApplyAllCheck = @($selected | ForEach-Object { try { [int]$_.Order } catch { -1 } })
        }
    }
    if ($selected.Count -lt 1) {
        [System.Windows.Forms.MessageBox]::Show("No Windows tweaks are selected.`n`nSelect at least one non-solo card, then run Apply Selected Cards. Windows Image Repair cards run solo only.","Nothing Selected","OK","Warning") | Out-Null
        return
    }

    # V67: Any apply-style run that includes Full System Cleanup should run Cleanup last
    # and then ask from the visible progress window whether to run DISM + SFC.
    $cleanupSelectedForRun = @($selected | Where-Object { [int]$_.Order -eq 6 }).Count -gt 0
    if ($cleanupSelectedForRun) {
        $CleanupLast = $true
        $AskImageRepairAfterCleanup = $true
        $selected = @(Sort-TaC9ItemsForRun -Items $selected -CleanupLast $true)
    }

    $names = ($selected | ForEach-Object { "- " + $_.Name }) -join "`r`n"
    $restoreFlag = Join-Path $LogsDir 'TaC9_First_Tweak_Restore_Point_Created.flag'
    $firstRestoreAlreadyCreated = Test-Path -LiteralPath $restoreFlag
    $forceExtraRestorePoint = $false
    $restoreText = if ($firstRestoreAlreadyCreated) {
        "TaC9 already created the first restore point for this extracted app folder.`nThis run will NOT create another restore point."
    } else {
        "FIRST RUN SAFETY: TaC9 will automatically create a Windows restore point before applying the first tweak."
    }
    $confirm = [System.Windows.Forms.MessageBox]::Show(
        "Run this TaC9 optimization?`n`n$RunLabel`n`n$names`n`n$restoreText`n`nTweaks run silently with a TaC9 progress popup.`nSkipped cards do not undo old changes.",
        $ConfirmTitle,
        [System.Windows.Forms.MessageBoxButtons]::YesNo,
        [System.Windows.Forms.MessageBoxIcon]::Warning
    )
    if ($confirm -ne [System.Windows.Forms.DialogResult]::Yes) { return }

    # TaC9 change: do not ask for or create extra restore points after the first one.
    # Solo tweaks and Apply runs reuse the first restore point flag for this extracted app folder.
    $forceExtraRestorePoint = $false

    $progressPath = Join-Path $LogsDir ("00_APPLY_SELECTED_PROGRESS_" + (Get-Date -Format "yyyyMMdd_HHmmss") + ".txt")
    $runner = New-TaC9ApplySelectedScript -ProgressPath $progressPath -SelectedItems $selected -RunLabel $RunLabel -ForceExtraRestorePoint $forceExtraRestorePoint -CleanupLast $CleanupLast -AskImageRepairAfterCleanup $AskImageRepairAfterCleanup
    if ($runner) { Show-TaC9ApplyProgressWindow -RunnerPath $runner -Selected $selected -ProgressPath $progressPath -RunLabel $RunLabel }
}

function Invoke-TaC9ApplySelectedTweaks {
    # V37: Windows Image Repair cards are Run Now / solo only. Never include SoloOnly cards in Apply Selected.
    $selected = @($script:Items | Where-Object { -not $_.SoloOnly -and (Get-TaC9ToggleState ([int]$_.Order)) } | Sort-Object Order)
    Invoke-TaC9ApplyTweaksByItems -SelectedItems $selected -RunLabel "Selected Cards" -ConfirmTitle "Apply Selected Cards"
}

function Invoke-TaC9FullSystemCleanup {
    $cleanup = @($script:Items | Where-Object { [int]$_.Order -eq 6 } | Select-Object -First 1)
    Invoke-TaC9ApplyTweaksByItems -SelectedItems $cleanup -RunLabel "Full System Cleanup" -ConfirmTitle "Run Full System Cleanup" -CleanupLast $true -AskImageRepairAfterCleanup $true
}

function Invoke-TaC9ApplySet1Tweaks {
    $selected = @($script:Items | Where-Object { [int]$_.Order -ge 1 -and [int]$_.Order -le 6 } | Sort-Object Order)
    Invoke-TaC9ApplyTweaksByItems -SelectedItems $selected -RunLabel "Set 1 Core Tweaks (1-6)" -ConfirmTitle "Apply Set 1 Core Tweaks"
}

function Invoke-TaC9ApplySet2Tweaks {
    $selected = @($script:Items | Where-Object { [int]$_.Order -ge 7 -and [int]$_.Order -le 12 } | Sort-Object Order)
    Invoke-TaC9ApplyTweaksByItems -SelectedItems $selected -RunLabel "Set 2 Extra Tweaks (7-12)" -ConfirmTitle "Apply Set 2 Extra Tweaks"
}

function Invoke-TaC9ApplySet3Tweaks {
    # V60: Set 3 also runs Full System Cleanup at the very end, then asks about DISM + SFC.
    $selected = @($script:Items | Where-Object { ([int]$_.Order -ge 13 -and [int]$_.Order -le 17) -or [int]$_.Order -eq 6 })
    Invoke-TaC9ApplyTweaksByItems -SelectedItems $selected -RunLabel "Set 3 Windows Settings Performance + Cleanup" -ConfirmTitle "Apply Set 3 Windows Settings Performance" -CleanupLast $true -AskImageRepairAfterCleanup $true
}

function Invoke-TaC9ApplyAll3SetsTweaks {
    # V60: Apply all three sets. Full System Cleanup is forced to the very end, then DISM/SFC is optional.
    $selected = @($script:Items | Where-Object { [int]$_.Order -ge 1 -and [int]$_.Order -le 17 })
    Invoke-TaC9ApplyTweaksByItems -SelectedItems $selected -RunLabel "All 3 Sets + Final Cleanup" -ConfirmTitle "Apply All 3 Sets" -CleanupLast $true -AskImageRepairAfterCleanup $true
}


# ============================================================
# TaC-_-9s Personal Settings Profile
# Services -> Advanced Registry best settings -> Power Plan -> Set 3 + Cleanup -> DISM -> SFC -> Dual-PC/VPN Safe Network Repair
# Core Isolation / Memory Integrity is intentionally NOT included in this profile.
# Does NOT change the normal Apply All buttons.
# ============================================================
$script:TaC9AdvancedRegistryReadPopupShown = $false

function Show-TaC9AdvancedRegistryReadPopup {
    try {
        if ($script:TaC9AdvancedRegistryReadPopupShown) { return }
        $script:TaC9AdvancedRegistryReadPopupShown = $true
        [System.Windows.Forms.MessageBox]::Show(
            "READ ADVANCED SETTINGS FIRST.`n`nTaC-_-9s recommended max-performance values are shown on each advanced tweak card.`n`nAdvanced registry tweaks are system-dependent. Apply one at a time unless you are using the TaC-_-9s Personal Settings profile. Reboot after applying.`n`nIf a PC gets stutter, lag, input issues, boot issues, or weird behavior, restore Default for that tweak and reboot.",
            "TaC-_-9s Advanced Settings",
            [System.Windows.Forms.MessageBoxButtons]::OK,
            [System.Windows.Forms.MessageBoxIcon]::Information
        ) | Out-Null
    } catch {}
}

$script:TaC9PersonalSettingsBackupRoot = Join-Path $env:ProgramData 'TaC9\PersonalSettingsBackups'
$script:TaC9PersonalSettingsBackupStatusLabel = $null

function Get-TaC9LatestPersonalSettingsBackup {
    try {
        if (-not (Test-Path -LiteralPath $script:TaC9PersonalSettingsBackupRoot -PathType Container)) { return $null }
        foreach ($folder in @(Get-ChildItem -LiteralPath $script:TaC9PersonalSettingsBackupRoot -Directory -ErrorAction SilentlyContinue | Sort-Object LastWriteTimeUtc -Descending)) {
            $manifestPath = Join-Path $folder.FullName 'manifest.json'
            $beforePath = Join-Path $folder.FullName 'before.json'
            if (-not (Test-Path -LiteralPath $manifestPath -PathType Leaf) -or -not (Test-Path -LiteralPath $beforePath -PathType Leaf)) { continue }
            try {
                $manifest = Get-Content -LiteralPath $manifestPath -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
                if ([int]$manifest.SchemaVersion -ne 2) { continue }
                if ([string]$manifest.Status -notin @('Ready','Applied','Restored','RestoredWithWarnings')) { continue }
                $expectedHash = ([string]$manifest.BeforeSha256).Trim().ToUpperInvariant()
                if ($expectedHash -notmatch '^[A-F0-9]{64}$') { continue }
                $actualHash = (Get-FileHash -LiteralPath $beforePath -Algorithm SHA256 -ErrorAction Stop).Hash.ToUpperInvariant()
                if ($actualHash -cne $expectedHash) { continue }
                return [pscustomobject]@{ Path=$folder.FullName; Manifest=$manifest; LastWriteTime=$folder.LastWriteTime }
            } catch {}
        }
    } catch {}
    return $null
}

function Get-TaC9PersonalSettingsBackupStatusText {
    $latest = Get-TaC9LatestPersonalSettingsBackup
    if (-not $latest) { return 'Rollback backup: none saved yet' }
    $stamp = ''
    try {
        $rawStamp = if ($latest.Manifest.BeforeCapturedAtUtc) { [string]$latest.Manifest.BeforeCapturedAtUtc } else { [string]$latest.Manifest.CreatedAtUtc }
        $stamp = ([datetimeoffset]::Parse($rawStamp)).ToLocalTime().ToString('MMM d, yyyy h:mm tt')
    } catch { $stamp = $latest.LastWriteTime.ToString('MMM d, yyyy h:mm tt') }
    $status = [string]$latest.Manifest.Status
    return "Rollback backup: $stamp  |  $status"
}

function Update-TaC9PersonalSettingsBackupStatus {
    try {
        if ($script:TaC9PersonalSettingsBackupStatusLabel) {
            $script:TaC9PersonalSettingsBackupStatusLabel.Text = Get-TaC9PersonalSettingsBackupStatusText
        }
    } catch {}
}

function New-TaC9PersonalSettingsRestoreRunner { throw 'The older profile is archived and is not available in this release.' }

function Invoke-TaC9RestorePersonalSettings {
    $latest = Get-TaC9LatestPersonalSettingsBackup
    if (-not $latest) {
        [System.Windows.Forms.MessageBox]::Show('No valid TaC9 Personal Settings backup was found on this PC. Apply Personal Settings once to create a rollback snapshot.','No TaC9 Backup','OK','Information') | Out-Null
        return
    }

    $when = Get-TaC9PersonalSettingsBackupStatusText
    $text = "Restore the settings saved before TaC9 Personal Settings was applied?`n`n$when`n`nTaC9 will restore the saved registry values, service startup/running states, scheduled tasks, startup approvals, active power plan, BCD setting, IPv6 adapter bindings, hibernation state, explicitly disabled input-device state, optional-feature state, available Windows app registrations, and TaC9 app state.`n`nCleanup-deleted cache/temp/prefetch files and Recycle Bin contents are not recreated, and DISM/SFC repairs are not undone. A removed Windows app can be re-registered only when its Windows package payload still exists.`n`nThe restore is logged and a restart is required."
    $answer = [System.Windows.Forms.MessageBox]::Show($text,'Restore Previous TaC9 Settings',[System.Windows.Forms.MessageBoxButtons]::YesNo,[System.Windows.Forms.MessageBoxIcon]::Warning)
    if ($answer -ne [System.Windows.Forms.DialogResult]::Yes) { return }

    $progressPath = Join-Path $LogsDir ("TaC9_PERSONAL_SETTINGS_RESTORE_PROGRESS_" + (Get-Date -Format 'yyyyMMdd_HHmmss') + '.txt')
    $runner = New-TaC9PersonalSettingsRestoreRunner -SnapshotPath $latest.Path -ProgressPath $progressPath
    if (-not $runner) { return }
    $pseudo = @(
        [PSCustomObject]@{ Name='Service startup configuration' },
        [PSCustomObject]@{ Name='Registry values and startup approvals' },
        [PSCustomObject]@{ Name='Scheduled tasks' },
        [PSCustomObject]@{ Name='Power plan and hibernation' },
        [PSCustomObject]@{ Name='BCD and IPv6 bindings' },
        [PSCustomObject]@{ Name='Optional features and available Windows apps' },
        [PSCustomObject]@{ Name='TaC9 state, input devices, and service running states' },
        [PSCustomObject]@{ Name='Rollback verification' }
    )
    $status.Text = 'Restoring settings saved before TaC-_-9s Personal Settings.'
    Show-TaC9ApplyProgressWindow -RunnerPath $runner -Selected $pseudo -ProgressPath $progressPath -RunLabel 'Restore Previous Personal Settings'
    Update-TaC9PersonalSettingsBackupStatus
}

function Get-TaC9PersonalAdvancedBestSettings {
    # Best settings requested by TaC-_-9s for max-performance profile.
    # Disable Interrupt Steering uses the dropdown meaning "Disabled / Allow Windows Steering" (value 0) per current recommendation text.
    return @(
        [PSCustomObject]@{ Id='CSRSS_PRIORITY'; Name='CSRSS Priority'; Label='RealTime'; Value='4' },
        [PSCustomObject]@{ Id='TSC_SYNC_POLICY'; Name='TSC Sync Policy'; Label='Enhanced (Default)'; Value='Enhanced' },
        [PSCustomObject]@{ Id='DISABLE_INTERRUPT_STEERING'; Name='Disable Interrupt Steering'; Label='Disabled (Allow Windows Steering)'; Value='0' },
        [PSCustomObject]@{ Id='THREADED_DPC'; Name='Threaded DPC'; Label='Enabled'; Value='1' },
        [PSCustomObject]@{ Id='IO_LATENCY_CAP'; Name='IoLatencyCap'; Label='Disable (0)'; Value='0' },
        [PSCustomObject]@{ Id='IO_PAGE_LOCK_LIMIT'; Name='IOPageLockLimit'; Label='Default / Delete value'; Value='DEFAULT' },
        [PSCustomObject]@{ Id='QUEUED_PRESENT_LIMIT'; Name='Queued Present Limit'; Label='1'; Value='1' }
    )
}

function New-TaC9PersonalSettingsRunner { throw 'The older profile is archived and is not available in this release.' }

function Invoke-TaC9PersonalSettingsProfile {
    $wsChoice = 'Disable'
    $wsAnswer = [System.Windows.Forms.MessageBox]::Show(
        "Do you want TaC-_-9s Personal Settings to DISABLE Windows Search?`n`nWindows Search indexes files, apps, settings, and Start Menu results.`n`nYES = DISABLE Windows Search for a leaner gaming profile.`nNO = keep Windows Search ENABLED/RUNNING for normal Start Menu/File Explorer/Outlook search.`nCANCEL = stop TaC-_-9s Personal Settings.",
        "Windows Search Choice",
        [System.Windows.Forms.MessageBoxButtons]::YesNoCancel,
        [System.Windows.Forms.MessageBoxIcon]::Question
    )
    if ($wsAnswer -eq [System.Windows.Forms.DialogResult]::Cancel) { return }
    if ($wsAnswer -eq [System.Windows.Forms.DialogResult]::Yes) { $wsChoice = 'Disable' } else { $wsChoice = 'Enable' }

    $win32PriorityChoice = '42'
    $streamAnswer = [System.Windows.Forms.MessageBox]::Show(
        "Do you stream, record gameplay, use OBS, or run a dual-PC/content-creation setup?`n`nYES = streamer/content profile: Win32PrioritySeparation 38 decimal.`nNO = gaming-only profile: Win32PrioritySeparation 42 decimal.`nCANCEL = stop TaC-_-9s Personal Settings.",
        "Streaming / Win32 Priority Choice",
        [System.Windows.Forms.MessageBoxButtons]::YesNoCancel,
        [System.Windows.Forms.MessageBoxIcon]::Question
    )
    if ($streamAnswer -eq [System.Windows.Forms.DialogResult]::Cancel) { return }
    if ($streamAnswer -eq [System.Windows.Forms.DialogResult]::Yes) { $win32PriorityChoice = '38' }
    $win32PriorityLabel = if ($win32PriorityChoice -eq '38') { 'Streaming / recording profile - 38 decimal' } else { 'Gaming-only profile - 42 decimal' }

    $adobeCompatibilityChoice = 'No'
    $adobeAnswer = [System.Windows.Forms.MessageBox]::Show(
        "Do you want TaC9 to check and repair the Microsoft runtimes commonly required by Adobe applications?`n`nYES = verify or repair signed Microsoft .NET 8 Desktop, Visual C++, WebView2, and optional .NET 3.5 support.`n`nNO = skip the Microsoft runtime repair step.`n`nCANCEL = stop TaC-_-9s Personal Settings.`n`nThis option never installs Creative Cloud, Acrobat, Photoshop, Premiere Pro, or any other Adobe application.",
        'Adobe Runtime Compatibility',
        [System.Windows.Forms.MessageBoxButtons]::YesNoCancel,
        [System.Windows.Forms.MessageBoxIcon]::Question
    )
    if ($adobeAnswer -eq [System.Windows.Forms.DialogResult]::Cancel) { return }
    if ($adobeAnswer -eq [System.Windows.Forms.DialogResult]::Yes) { $adobeCompatibilityChoice = 'Yes' }
    $adobeModeLabel = if ($adobeCompatibilityChoice -eq 'Yes') { 'Enabled - signed Microsoft runtimes only; no Adobe applications' } else { 'Not selected' }

    $msg = "Apply TaC-_-9s Personal Settings?`n`nTaC9 first saves and validates a rollback snapshot. It then applies the performance profile with Windows compatibility safeguards:`n`n1. Apply the current protected TaC9 Services profile`n2. Apply Advanced Registry recommended performance settings`n3. Apply the TaC-_-9 Power Plan V2 and fullscreen/latency profile`n4. Apply Set 3 and Startup Apps performance while preserving TaC9 essentials`n5. Apply privacy, Widgets/AI, Edge, Explorer, notification, and RDP-warning tweaks`n6. Run Full System Cleanup while preserving Store, Xbox, Delivery Optimization, and Windows Update caches/services`n7. Reapply compatibility services and register required x64 MSIX frameworks`n8. Optionally repair signed Microsoft runtimes commonly required by Adobe applications`n9. Run DISM RestoreHealth and SFC /scannow`n10. Run the Dual-PC / VPN safe DNS and ARP repair`n`nThe Adobe runtime option does not install or modify Adobe applications, Adobe startup items, Adobe services, or network policy.`n`nDuring DISM and SFC, the progress window shows the live percentage reported by Windows and waits for the real process exit before reporting completion. Do not close TaC9 or reboot while Windows repair is active.`n`nWindows Search choice: $wsChoice`nWin32PrioritySeparation choice: $win32PriorityLabel`nAdobe runtime repair: $adobeModeLabel`n`nCore Isolation / Memory Integrity is not changed. Windows automatic updates remain controlled by TaC9 policy while servicing APIs needed by Xanatos WuMgr, Microsoft Store, Xbox, and signed runtime downloads stay available.`n`nRestart is required when it finishes."
    $ans = [System.Windows.Forms.MessageBox]::Show($msg,"Apply TaC-_-9s Personal Settings",[System.Windows.Forms.MessageBoxButtons]::YesNo,[System.Windows.Forms.MessageBoxIcon]::Warning)
    if ($ans -ne [System.Windows.Forms.DialogResult]::Yes) { return }
    $progressPath = Join-Path $LogsDir ("TaC9_PERSONAL_SETTINGS_PROGRESS_" + (Get-Date -Format "yyyyMMdd_HHmmss") + ".txt")
    $runner = New-TaC9PersonalSettingsRunner -ProgressPath $progressPath -WindowsSearchChoice $wsChoice -Win32PriorityChoice $win32PriorityChoice -AdobeCompatibilityChoice $adobeCompatibilityChoice
    if ($runner) {
        $pseudo = @(
            [PSCustomObject]@{ Name='Validated Settings Backup' },
            [PSCustomObject]@{ Name='Compatibility-Safe Windows Services' },
            [PSCustomObject]@{ Name='Advanced Registry Best Settings' },
            [PSCustomObject]@{ Name='Win32PrioritySeparation Stream Choice' },
            [PSCustomObject]@{ Name='TaC-_-9 Power Plan V2' },
            [PSCustomObject]@{ Name='Set 3 Windows Performance Tweaks' },
            [PSCustomObject]@{ Name='Startup Apps Performance - RustDesk Safe' },
            [PSCustomObject]@{ Name='Adobe Microsoft Runtime Choice' },
            [PSCustomObject]@{ Name='Telemetry Privacy - Startup Apps Safe' },
            [PSCustomObject]@{ Name='Uploaded TaC9 Tweak Pack' },
            [PSCustomObject]@{ Name='Full System Cleanup' },
            [PSCustomObject]@{ Name='DISM RestoreHealth' },
            [PSCustomObject]@{ Name='SFC /scannow' },
            [PSCustomObject]@{ Name='Network Repair - Dual-PC/VPN Safe' }
        )
        try { if ($script:TaC9MainStatusControl -is [System.Windows.Forms.Control]) { $script:TaC9MainStatusControl.Text = "TaC-_-9s Personal Settings started with progress window." } } catch {}
        Show-TaC9ApplyProgressWindow -RunnerPath $runner -Selected $pseudo -ProgressPath $progressPath -RunLabel "TaC-_-9s Personal Settings"
    }
}

function Add-TaC9PersonalSettingsSection {
    $w = [Math]::Max(760, $cards.ClientSize.Width - 38)
    $p = New-Object TaC9GlassPanelV19
    $p.Size = Sz $w 510
    $p.Margin = New-Object System.Windows.Forms.Padding(8,8,8,8)
    $p.BackColor = [System.Drawing.Color]::FromArgb(4,10,24)
    try { $p.GlassAlpha = 180 } catch {}
    Add-TaC9CardGlass $p
    try { Enable-DoubleBuffer $p; Enable-TaC9DoubleBuffer $p } catch {}

    $title = New-Object System.Windows.Forms.Label
    $title.Text = 'TaC-_-9s Personal Settings'
    $title.Font = FontT 17 ([System.Drawing.FontStyle]::Bold)
    $title.ForeColor = $script:TaC9Yellow
    $title.BackColor = [System.Drawing.Color]::Transparent
    $title.Location = Pt 18 16
    $title.Size = Sz ([Math]::Max(520, $w - 40)) 34
    $title.Anchor = 'Top,Left,Right'
    $title.TextAlign = [System.Drawing.ContentAlignment]::MiddleCenter
    $p.Controls.Add($title)

    $desc = New-Object System.Windows.Forms.Label
    $desc.Text = 'One-click performance profile with a validated rollback snapshot. TaC9 asks whether this PC uses Adobe/content-creation apps and whether it uses Xbox App, then applies only the selected compatibility safeguards.'
    $desc.Font = FontT 9.5
    $desc.ForeColor = [System.Drawing.Color]::FromArgb(235,246,255)
    $desc.BackColor = [System.Drawing.Color]::Transparent
    $desc.Location = Pt 24 56
    $desc.Size = Sz ([Math]::Max(620, $w - 48)) 70
    $desc.Anchor = 'Top,Left,Right'
    $desc.TextAlign = [System.Drawing.ContentAlignment]::MiddleCenter
    $p.Controls.Add($desc)

    $settings = New-Object System.Windows.Forms.Label
    $settings.Text = "Personal Apply All includes:`r`nTelemetry privacy / Startup Apps performance / Privacy / Widgets+AI / Edge / Explorer`r`nOptional modes: Adobe runtimes/startup protection | Xbox sign-in, Gaming Services, Game Bar, and Teredo safeguards"
    $settings.Font = FontT 9 ([System.Drawing.FontStyle]::Bold)
    $settings.ForeColor = [System.Drawing.Color]::FromArgb(255,225,70)
    $settings.BackColor = [System.Drawing.Color]::Transparent
    $settings.Location = Pt 24 130
    $settings.Size = Sz ([Math]::Max(620, $w - 48)) 68
    $settings.Anchor = 'Top,Left,Right'
    $settings.TextAlign = [System.Drawing.ContentAlignment]::MiddleCenter
    $p.Controls.Add($settings)

    $warn = New-Object System.Windows.Forms.Label
    $warn.Text = 'Adobe runtime mode repairs signed Microsoft dependencies only and never installs Adobe applications. Restore does not uninstall runtimes or undo DISM/SFC repairs.'
    $warn.Font = FontT 8.9
    $warn.ForeColor = [System.Drawing.Color]::FromArgb(180,220,255)
    $warn.BackColor = [System.Drawing.Color]::Transparent
    $warn.Location = Pt 24 202
    $warn.Size = Sz ([Math]::Max(620, $w - 48)) 50
    $warn.Anchor = 'Top,Left,Right'
    $warn.TextAlign = [System.Drawing.ContentAlignment]::MiddleCenter
    $p.Controls.Add($warn)

    $liveStatus = New-Object System.Windows.Forms.Label
    $liveStatus.Font = FontT 9.4 ([System.Drawing.FontStyle]::Bold)
    $liveStatus.ForeColor = [System.Drawing.Color]::FromArgb(90,205,255)
    $liveStatus.BackColor = [System.Drawing.Color]::Transparent
    $liveStatus.Location = Pt 24 258
    $liveStatus.Size = Sz ([Math]::Max(620, $w - 48)) 30
    $liveStatus.Anchor = 'Top,Left,Right'
    $liveStatus.TextAlign = [System.Drawing.ContentAlignment]::MiddleCenter
    $p.Controls.Add($liveStatus)

    $updateLiveSummary = {
        param([bool]$Force = $false)
        try {
            $form.Cursor = [System.Windows.Forms.Cursors]::WaitCursor
            if ($Force) { Clear-TaC9LiveStateCache }
            $liveSummary = Get-TaC9LivePersonalSummary
            $liveStatus.Text = [string]$liveSummary.Text
            $liveStatus.ForeColor = if ($liveSummary.Mixed -gt 0) { [System.Drawing.Color]::FromArgb(255,202,28) } else { [System.Drawing.Color]::FromArgb(90,205,255) }
        } catch {
            $liveStatus.Text = 'LIVE PROFILE: Windows state could not be read - ' + $_.Exception.Message
            $liveStatus.ForeColor = [System.Drawing.Color]::FromArgb(220,120,120)
        } finally {
            try { $form.Cursor = [System.Windows.Forms.Cursors]::Default } catch {}
        }
    }.GetNewClosure()

    $viewLive = New-Object System.Windows.Forms.Button
    $viewLive.Text = 'VIEW / REFRESH ALL LIVE SETTINGS'
    $viewLive.Font = FontT 9 ([System.Drawing.FontStyle]::Bold)
    $viewLive.Size = Sz 330 38
    $viewLive.Location = Pt ([Math]::Max(12,[int](($w - 330) / 2))) 294
    $viewLive.Anchor = 'Top'
    $viewLive.BackColor = [System.Drawing.Color]::FromArgb(3,5,9)
    $viewLive.ForeColor = [System.Drawing.Color]::FromArgb(120,215,255)
    $viewLive.FlatStyle = 'Flat'
    $viewLive.FlatAppearance.BorderColor = [System.Drawing.Color]::FromArgb(0,174,255)
    $viewLive.FlatAppearance.BorderSize = 2
    $viewLive.Add_Click({ Show-TaC9LiveProfileOverview; & $updateLiveSummary $false }.GetNewClosure())
    $p.Controls.Add($viewLive)

    $backupStatus = New-Object System.Windows.Forms.Label
    $backupStatus.Font = FontT 9 ([System.Drawing.FontStyle]::Bold)
    $backupStatus.ForeColor = [System.Drawing.Color]::FromArgb(96,255,190)
    $backupStatus.BackColor = [System.Drawing.Color]::Transparent
    $backupStatus.Location = Pt 24 338
    $backupStatus.Size = Sz ([Math]::Max(620, $w - 48)) 30
    $backupStatus.Anchor = 'Top,Left,Right'
    $backupStatus.TextAlign = [System.Drawing.ContentAlignment]::MiddleCenter
    $p.Controls.Add($backupStatus)
    $script:TaC9PersonalSettingsBackupStatusLabel = $backupStatus
    Update-TaC9PersonalSettingsBackupStatus

    $buttonWidth = [Math]::Min(370, [Math]::Max(300, [int](($w - 54) / 2)))
    $buttonGap = 18
    $buttonGroupWidth = ($buttonWidth * 2) + $buttonGap
    $buttonStart = [Math]::Max(12, [int](($w - $buttonGroupWidth) / 2))

    $apply = New-Object System.Windows.Forms.Button
    $apply.Text = 'APPLY TaC-_-9s PERSONAL SETTINGS'
    $apply.Font = FontT 10.2 ([System.Drawing.FontStyle]::Bold)
    $apply.Size = Sz $buttonWidth 54
    $apply.Location = Pt $buttonStart 378
    $apply.Anchor = 'Top'
    $apply.BackColor = [System.Drawing.Color]::FromArgb(3,5,9)
    $apply.ForeColor = $script:TaC9Yellow
    $apply.FlatStyle = 'Flat'
    $apply.FlatAppearance.BorderColor = $script:TaC9Yellow
    $apply.FlatAppearance.BorderSize = 2
    $applyHandler = {
        try {
            if ($liveStatus -is [System.Windows.Forms.Control] -and -not $liveStatus.IsDisposed) {
                $liveStatus.Text = 'LIVE PROFILE: apply started; refresh after the completion popup.'
            }
            Invoke-TaC9PersonalSettingsProfile
            Update-TaC9PersonalSettingsBackupStatus
            & $updateLiveSummary $false
        } catch {
            Write-TaC9SidebarUiError -ErrorRecord $_
            throw
        }
    }.GetNewClosure()
    $apply.Add_Click($applyHandler)
    $p.Controls.Add($apply)

    $restore = New-Object System.Windows.Forms.Button
    $restore.Text = 'RESTORE PREVIOUS SETTINGS'
    $restore.Font = FontT 10.2 ([System.Drawing.FontStyle]::Bold)
    $restore.Size = Sz $buttonWidth 54
    $restore.Location = Pt ($buttonStart + $buttonWidth + $buttonGap) 378
    $restore.Anchor = 'Top'
    $restore.BackColor = [System.Drawing.Color]::FromArgb(3,5,9)
    $restore.ForeColor = [System.Drawing.Color]::FromArgb(84,194,255)
    $restore.FlatStyle = 'Flat'
    $restore.FlatAppearance.BorderColor = [System.Drawing.Color]::FromArgb(0,174,255)
    $restore.FlatAppearance.BorderSize = 2
    $restoreHandler = {
        try {
            if ($liveStatus -is [System.Windows.Forms.Control] -and -not $liveStatus.IsDisposed) {
                $liveStatus.Text = 'LIVE PROFILE: restore started; refresh after the completion popup.'
            }
            Invoke-TaC9RestorePersonalSettings
            Update-TaC9PersonalSettingsBackupStatus
            & $updateLiveSummary $false
        } catch {
            Write-TaC9SidebarUiError -ErrorRecord $_
            throw
        }
    }.GetNewClosure()
    $restore.Add_Click($restoreHandler)
    $p.Controls.Add($restore)

    $baseline = Initialize-TaC9LiveBaseline
    $baselineNote = New-Object System.Windows.Forms.Label
    $baselineNote.Text = 'FIRST-SEEN RESTORE BASELINE: ' + [string]$baseline.BaselineKind
    $baselineNote.Font = FontT 8 ([System.Drawing.FontStyle]::Bold)
    $baselineNote.ForeColor = [System.Drawing.Color]::FromArgb(145,205,255)
    $baselineNote.BackColor = [System.Drawing.Color]::Transparent
    $baselineNote.Location = Pt 24 448
    $baselineNote.Size = Sz ([Math]::Max(620, $w - 48)) 32
    $baselineNote.Anchor = 'Top,Left,Right'
    $baselineNote.TextAlign = [System.Drawing.ContentAlignment]::MiddleCenter
    $p.Controls.Add($baselineNote)

    & $updateLiveSummary $false
    $cards.Controls.Add($p)
}

Initialize-TaC9ToggleStates
Initialize-TaC9ServiceToggleStates
Initialize-TaC9AdvancedRegistryStates

# TAC9_PREMIUM_WINDOWS_EARLY_DISPATCH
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
        'restore-card' { return 'Restore Windows control' }
        'apply-services' { return 'Apply services profile' }
        'service-control' { return 'Apply service control' }
        'apply-registry' { return 'Apply advanced control' }
        'apply-personal' { return 'Apply Personal Settings' }
        'restore-personal' { return 'Restore Personal Settings' }
        'apply-personal-tweak' { return 'Apply Personal Settings tweak' }
        'undo-personal-tweak' { return 'Undo Personal Settings tweak' }
        'apply-old-personal' { return 'Apply Old TaC Settings' }
        'restore-old-personal' { return 'Restore Old TaC Settings' }
        'cache-cleanup' { return 'Full System Cleanup' }
        'cleanup-selected' { return 'Cleanup' }
        'query-cleanup-scan' { return 'Cleanup scan' }
        'cleanup-open-folder' { return 'Cleanup folder' }
        'valorant-repair' { return 'Repair VALORANT Windows settings' }
        'valorant-restore' { return 'Restore VALORANT repair backup' }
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
    param([string]$Area, [string]$Action, [bool]$Success, [int]$ExitCode)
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
    Write-TaC9PremiumSupportEvent -Area ([string]$script:TaC9PremiumSupportArea) -Action (Get-TaC9PremiumAction) -Success $Success -ExitCode $ExitCode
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

# Shared by the Suite's Personal Settings branch and the clean security ISO.
# Loading this file defines policy only; it never changes the running OS.
function Test-TaC9SecurityEdition {
    try {
        return ((Get-ItemPropertyValue -LiteralPath 'HKLM:\SOFTWARE\TaC9\OS' -Name SecurityEdition -ErrorAction Stop) -eq 1)
    } catch { return $false }
}

function Resolve-TaC9ValorantChoice {
    param([object]$Request, [bool]$SecurityEdition, [switch]$AllowProfileSelection)
    # Suite profile pickers supply an explicit choice. Other security-ISO callers
    # retain their original compatible-only default unless they opt into selection.
    if ($SecurityEdition -and -not $AllowProfileSelection) { return $true }
    if ($null -eq $Request -or $Request.PSObject.Properties.Name -notcontains 'valorant' -or $Request.valorant -isnot [bool]) {
        throw 'Choose Yes or No for Do you play VALORANT? before applying Personal Settings.'
    }
    return [bool]$Request.valorant
}

function Get-TaC9ValorantServicePolicy {
    # Existing Automatic/Manual/trigger configuration is preserved. These are
    # recovery fallbacks only for installed services currently set to Disabled.
    $automatic = @('BFE','mpssvc','WinDefend','wscsvc','EventLog','Winmgmt','RpcSs','RpcEptMapper',
        'DcomLaunch','CryptSvc','Schedule','Power','ProfSvc','UserManager','SamSs','LSM',
        'Dhcp','Dnscache','nsi','NlaSvc','Wcmsvc','WlanSvc','LanmanWorkstation',
        'AudioEndpointBuilder','Audiosrv','FontCache','UsoSvc','DoSvc')
    $manual = @('WdNisSvc','SecurityHealthService','TBS','KeyIso','VaultSvc','Appinfo',
        'BITS','wuauserv','WaaSMedicSvc','TrustedInstaller','msiserver',
        'AppXSvc','ClipSVC','InstallService','LicenseManager','AppReadiness',
        'PlugPlay','DeviceInstall','DsmSvc','DeviceAssociationService','DeviceSetupManager',
        'hidserv','BthServ','BluetoothUserService','WFDSConMgrSvc','EapHost','Netman','netprofm',
        'NcdAutoSetup','iphlpsvc','WinHttpAutoProxySvc','W32Time','PcaSvc','InventorySvc',
        'GameInputSvc','GameInputRedistService','GamingServices','GamingServicesNet',
        'XblAuthManager','XblGameSave','XboxNetApiSvc','XboxGipSvc','TokenBroker','wlidsvc')
    foreach ($name in $automatic) { [pscustomobject]@{Name=$name;RecoveryStart='Automatic'} }
    foreach ($name in $manual) { [pscustomobject]@{Name=$name;RecoveryStart='Manual'} }
    # Riot owns vgc/vgk startup policy, including its optional on-demand mode.
    # Never invent, disable, stop, or change the boot type of an anti-cheat driver.
}

function Get-TaC9ValorantOptimizationServiceNames {
    # Reviewed Windows entries from the existing TaC9 profile. An allowlist keeps
    # a future vendor, security, or anti-cheat entry out of this path by default.
    @('Themes','TrkWks','AppVClient','AssignedAccessManagerSvc','DiagTrack','DialogBlockingService',
      'DusmSvc','lfsvc','NetTcpPortSharing','RemoteRegistry','SensrSvc','shpamsvc','SysMain',
      'tzautoupdate','UevAgentService','wercplsupport','WerSvc','WSAIFabricSvc','WSearch',
      'AarSvc','ADPSvc','ALG','autotimesvc','AxInstSV','BcastDVRUserService','CloudBackupRestoreSvc',
      'COMSysApp','dcsvc','defragsvc','diagsvc','DsSvc','embeddedmode','LxpSvc','MapsBroker',
      'McmSvc','P9RdrService','PeerDistSvc','perceptionsimulation','PerfHost','pla','PushToInstall',
      'QWAVE','refsdedupsvc','RetailDemo','RpcLocator','SEMgrSvc','SensorDataService','SensorService',
      'SmsRouter','SNMPTrap','svsvc','TapiSrv','TieringEngineService','TroubleshootingSvc',
      'UdkUserSvc','WalletService','WarpJITSvc','wisvc','wlpasvc','WManSvc','wmiApSrv','WpcMonSvc','wuqisvc')
}

function Get-TaC9ValorantOptimizationServices {
    param([object[]]$SelectedServices)
    $allowed = @(Get-TaC9ValorantOptimizationServiceNames)
    $protected = @((Get-TaC9ValorantServicePolicy).Name) + @('vgc','vgk')
    $seen = @{}
    foreach ($entry in @($SelectedServices)) {
        if ($null -eq $entry) { continue }
        $name = [string]$entry.Name
        $base = $name -replace '_[0-9a-fA-F]+$',''
        if ($allowed -notcontains $base -or $protected -contains $base -or $seen.ContainsKey($name)) { continue }
        if ([string]$entry.StartMode -notin @('Auto','Automatic','Manual','Disabled')) { throw ('Invalid service target: ' + $name) }
        $seen[$name] = $true
        # Preserve an on-demand service's current running state. Only explicit
        # Disabled/Automatic targets request stop/start through the bounded runner.
        $state = if ([string]$entry.StartMode -eq 'Manual') { 'Any' } else { [string]$entry.State }
        [pscustomobject]@{Name=$name;DisplayName=[string]$entry.DisplayName;StartMode=[string]$entry.StartMode;State=$state}
    }
    if (-not $seen.ContainsKey('WSearch')) {
        [pscustomobject]@{Name='WSearch';DisplayName='Windows Search';StartMode='Auto';State='Running'}
    }
}

function Assert-TaC9ValorantRunProfiles {
    param([string]$ServicesPath,[string]$AdvancedPath,[string]$ScriptStepsPath,[bool]$Adobe)
    # The retained general loader permits empty/malformed files. This path must
    # stop instead of silently skipping all settings and proceeding to DISM.
    $profiles = @{}
    foreach ($entry in @(@{Key='services';Path=$ServicesPath},@{Key='advanced';Path=$AdvancedPath},@{Key='scripts';Path=$ScriptStepsPath})) {
        $raw = Get-Content -LiteralPath $entry.Path -Raw -ErrorAction Stop
        if ([string]::IsNullOrWhiteSpace($raw)) { throw ('Missing VALORANT ' + $entry.Key + ' profile contents.') }
        $decoded = ConvertFrom-Json -InputObject $raw -ErrorAction Stop
        $profiles[$entry.Key] = @($decoded | ForEach-Object { $_ })
    }
    $services = @($profiles.services)
    if ($services.Count -lt 1 -or @($services | Where-Object Name -eq 'WSearch').Count -ne 1) { throw 'VALORANT service profile is incomplete.' }
    $allowed = @(Get-TaC9ValorantOptimizationServiceNames)
    foreach ($service in $services) {
        if ($allowed -notcontains ([string]$service.Name -replace '_[0-9a-fA-F]+$','') -or
            [string]$service.StartMode -notin @('Auto','Automatic','Manual','Disabled') -or
            [string]$service.State -notin @('Running','Stopped','Any')) { throw 'VALORANT service profile contains an unreviewed target.' }
    }
    $advancedIds = @('DISABLE_INTERRUPT_STEERING','THREADED_DPC','IO_LATENCY_CAP','IO_PAGE_LOCK_LIMIT','QUEUED_PRESENT_LIMIT')
    $actualIds = @($profiles.advanced | ForEach-Object { [string]$_.Id })
    if ((($actualIds | Sort-Object) -join '|') -ne (($advancedIds | Sort-Object) -join '|')) { throw 'VALORANT advanced profile is incomplete or contains an unreviewed target.' }
    $expected = @((Get-TaC9ValorantScriptSteps -Adobe $Adobe).Script)
    $actual = @($profiles.scripts | ForEach-Object { [string]$_.Script })
    if (($expected -join '|') -ne ($actual -join '|')) { throw 'VALORANT settings profile is incomplete or has changed.' }
}

function Get-TaC9ValorantScriptSteps {
    param([bool]$Adobe)
    @(
        [pscustomobject]@{Name='TaC-_-9 Power Plan V2';Script='07_Power_Plan_CPU_Responsiveness.ps1'},
        [pscustomobject]@{Name='Fullscreen Optimizations and Latency Settings';Script='04_Latency_FSO_MPO_BCD.ps1'},
        [pscustomobject]@{Name='Telemetry Preferences';Script='02_Disable_Telemetry.ps1'},
        [pscustomobject]@{Name='Custom Performance Visual Effects';Script='13_Adjust_For_Best_Performance.ps1'},
        [pscustomobject]@{Name='Game Bar Capture and Overlay Settings';Script='16_Disable_Xbox_Game_Bar.ps1'},
        [pscustomobject]@{Name='Widgets, Copilot and Windows AI';Script='23_Widgets_Copilot_Windows_AI_Remove.ps1'},
        [pscustomobject]@{Name='Microsoft Edge Preferences';Script='24_Microsoft_Edge_Debloat.ps1'},
        [pscustomobject]@{Name='File Explorer Performance Layout';Script='25_File_Explorer_Performance_Layout.ps1'},
        [pscustomobject]@{Name='MSIX x64 Framework Compatibility';Script='41_TaC9_MSIX_Framework_Repair.ps1'}
    )
    if ($Adobe) { [pscustomobject]@{Name='Microsoft Runtime Compatibility';Script='42_TaC9_Adobe_Content_Compatibility.ps1'} }
    [pscustomobject]@{Name='Start and Search Suggestion Protection';Script='44_TaC9_Start_Search_Suggestion_Protection.ps1'}
    [pscustomobject]@{Name='Mouse/USB/HID Safety Restore';Script='99_Final_Mouse_USB_HID_Safety_Restore.ps1'}
}

function Get-TaC9ValorantScriptHashes {
    # Re-audit these scripts before accepting an updated embedded payload.
    return @{
        '_Common.ps1'='C96C7562FCD6D21C5ABC7DEB49A2AE97C0C5BC272AED788F9910FBF82922EAFC'
        '02_Disable_Telemetry.ps1'='A3F661E13C4958FF47A7EE564A7CDB08382F570A88BF607F6DC0F499FC02D0C4'
        '04_Latency_FSO_MPO_BCD.ps1'='C92FC83739E91C4C99C209040F77D3BE4CCE1C02846774A7CA186A796D94D637'
        '07_Power_Plan_CPU_Responsiveness.ps1'='94236313D5E1EB9A4909F27F46C57380F0264D32E3EAFAC1F766F227DC18722A'
        '13_Adjust_For_Best_Performance.ps1'='113D87C2A613A712AD254BD1A2C76572C2BC55489DF1AEDCB663BD9CC3E00715'
        '16_Disable_Xbox_Game_Bar.ps1'='44D8FDF5206594251DBADB985F50C4383D03FD81C9BA203AE8E5BCAE6D70394C'
        '23_Widgets_Copilot_Windows_AI_Remove.ps1'='645498E265784A609515C0F7A4D62C37754B8D5DA929874F4CE2EAFE36FE13AE'
        '24_Microsoft_Edge_Debloat.ps1'='A4969AA710AB97D3370CE0FF858315B06306909A80D78AC5616C629D83D582EA'
        '25_File_Explorer_Performance_Layout.ps1'='50E5FCF8BE980F514545DF97328F4836F913D099A449E9EA1516553D32739D3F'
        '40_TaC9_Personal_Settings_Snapshot.ps1'='E6E78381551D98A7C644DECF01B92772147A2F7139AF2FD27F26F57D3C09090F'
        '41_TaC9_MSIX_Framework_Repair.ps1'='FB6E1AA525B8EF0C27507A6D6C7A9D8FE8D1F51E2B1E3EE661FF9265B7203153'
        '42_TaC9_Adobe_Content_Compatibility.ps1'='012BFC692177C74A0AEB4E447AC800113D5E5037D225EACA571D2464EFE32407'
        '44_TaC9_Start_Search_Suggestion_Protection.ps1'='51C02BB53169F89737B548EE24785B53976C6AFD052EE0E216864A9FB43E7898'
        '99_Final_Mouse_USB_HID_Safety_Restore.ps1'='8BDC99C3076CE2C271D0733379149ABB7C6FE5764BE9E3581C704717AD2937C7'
    }
}

function Assert-TaC9ValorantScripts {
    param([string]$ScriptsDirectory)
    foreach ($entry in (Get-TaC9ValorantScriptHashes).GetEnumerator()) {
        $hash = Get-FileHash -LiteralPath (Join-Path $ScriptsDirectory $entry.Key) -Algorithm SHA256 -ErrorAction Stop
        if ($hash.Hash -ne $entry.Value) { throw ('The VALORANT profile requires a reviewed script version: ' + $entry.Key) }
    }
}

function Get-TaC9VisibleUpdatePages {
    param([string]$Value)
    if ($Value.StartsWith('hide:',[StringComparison]::OrdinalIgnoreCase)) {
        $pages = @($Value.Substring(5) -split ';' | Where-Object { $_ -and $_ -notmatch '^(windowsupdate.*|windowsdefender|deviceencryption)$' })
        if ($pages.Count) { return 'hide:' + ($pages -join ';') }
        return ''
    }
    if ($Value.StartsWith('showonly:',[StringComparison]::OrdinalIgnoreCase)) {
        $pages = @($Value.Substring(9) -split ';' | Where-Object { $_ })
        return 'showonly:' + ((@($pages) + @('windowsupdate','windowsupdate-options','windowsupdate-history','windowsdefender') | Select-Object -Unique) -join ';')
    }
    return $Value
}

function Invoke-TaC9ValorantBaseline {
    # Called only AFTER the existing, validated Personal Settings snapshot.
    $failures = New-Object 'Collections.Generic.List[string]'
    foreach ($entry in @(Get-TaC9ValorantServicePolicy)) {
        $services = @(Get-Service -Name $entry.Name,($entry.Name + '_*') -ErrorAction SilentlyContinue)
        foreach ($service in $services) {
            try {
                if ([string]$service.StartType -ne 'Disabled') { continue }
                Set-Service -Name $service.Name -StartupType $entry.RecoveryStart -ErrorAction Stop
                $check = Get-Service -Name $service.Name -ErrorAction Stop
                if ([string]$check.StartType -eq 'Disabled') { throw 'Service remains disabled after read-back.' }
                Write-Host ('COMPATIBILITY: Re-enabled ' + $service.Name + ' as ' + $entry.RecoveryStart + '; restart required.')
            } catch { $failures.Add($service.Name + ': ' + $_.Exception.Message) }
        }
    }
    # Do not remove an organization's WSUS/MDM policy. The clean TaC9 edition
    # starts unmanaged; managed PCs need their administrator to resolve blocks.
    $wu = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate'
    $managed = $true
    try {
        $computer = Get-CimInstance -ClassName Win32_ComputerSystem -ErrorAction Stop
        $wsus = Get-ItemProperty -LiteralPath ($wu + '\AU') -ErrorAction SilentlyContinue
        $enrollment = @(Get-ChildItem -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Provisioning\OMADM\Accounts' -ErrorAction SilentlyContinue)
        $managed = [bool]$computer.PartOfDomain -or ($wsus -and $wsus.UseWUServer -eq 1) -or ($enrollment.Count -gt 0)
    } catch { $failures.Add('Management state could not be verified; update policies were left unchanged.') }
    if (-not $managed) {
        foreach ($rule in @(
            @{Path=($wu + '\AU');Name='NoAutoUpdate'},
            @{Path=$wu;Name='DisableWindowsUpdateAccess'},
            @{Path=$wu;Name='SetDisableUXWUAccess'},
            @{Path=$wu;Name='DoNotConnectToWindowsUpdateInternetLocations'}
        )) {
            try {
                $item = Get-ItemProperty -LiteralPath $rule.Path -ErrorAction SilentlyContinue
                if ($item -and $item.PSObject.Properties.Name -contains $rule.Name -and $item.($rule.Name) -eq 1) {
                    Remove-ItemProperty -LiteralPath $rule.Path -Name $rule.Name -ErrorAction Stop
                    $after = Get-ItemProperty -LiteralPath $rule.Path -ErrorAction Stop
                    if ($after.PSObject.Properties.Name -contains $rule.Name) { throw 'Policy removal did not verify.' }
                }
            } catch { $failures.Add($rule.Name + ': ' + $_.Exception.Message) }
        }
        $path = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer'
        try {
            $item = Get-ItemProperty -LiteralPath $path -ErrorAction SilentlyContinue
            if ($item -and $item.PSObject.Properties.Name -contains 'SettingsPageVisibility') {
                $updated = Get-TaC9VisibleUpdatePages ([string]$item.SettingsPageVisibility)
                if ($updated -ne [string]$item.SettingsPageVisibility) {
                    if ($updated) { Set-ItemProperty -LiteralPath $path -Name SettingsPageVisibility -Value $updated -ErrorAction Stop }
                    else { Remove-ItemProperty -LiteralPath $path -Name SettingsPageVisibility -ErrorAction Stop }
                }
            }
        } catch { $failures.Add('Windows Settings visibility: ' + $_.Exception.Message) }
    } else { Write-Host 'COMPATIBILITY: Managed update policy preserved; availability needs administrator verification.' }
    if ($failures.Count) { throw ('Compatibility baseline needs attention: ' + ($failures -join '; ')) }
}

function Get-TaC9ValorantReadiness {
    $issues = New-Object 'Collections.Generic.List[string]'
    $secureBoot = $null; $tpm20 = $null; $hvci = $null; $vbs = $null
    try { $secureBoot = [bool](Confirm-SecureBootUEFI -ErrorAction Stop) } catch {}
    if ($secureBoot -ne $true) { $issues.Add('Secure Boot is off or could not be verified. Check UEFI firmware settings.') }
    try {
        $tpm = Get-CimInstance -Namespace 'root\CIMV2\Security\MicrosoftTpm' -ClassName Win32_Tpm -ErrorAction Stop
        $tpm20 = $tpm -and ([string]$tpm.SpecVersion -match '(^|[,\s])2\.0([,\s]|$)') -and $tpm.IsEnabled_InitialValue -and $tpm.IsActivated_InitialValue
    } catch {}
    if ($tpm20 -ne $true) { $issues.Add('An enabled TPM 2.0 could not be verified. Check firmware and TPM readiness.') }
    try {
        $guard = Get-CimInstance -Namespace 'root\Microsoft\Windows\DeviceGuard' -ClassName Win32_DeviceGuard -ErrorAction Stop
        $vbs = $guard.VirtualizationBasedSecurityStatus -eq 2
        $hvci = @($guard.SecurityServicesRunning) -contains 2
    } catch {}
    if ($hvci -ne $true -or $vbs -ne $true) { $issues.Add('Memory Integrity/VBS is not verified running. Review Core isolation and incompatible drivers; this profile does not force-enable it.') }
    foreach ($name in @('WinDefend','SecurityHealthService','wscsvc','BFE','mpssvc','wuauserv','BITS','UsoSvc','CryptSvc','PlugPlay','AudioEndpointBuilder','Audiosrv')) {
        $service = Get-Service -Name $name -ErrorAction SilentlyContinue
        if (-not $service) { $issues.Add($name + ' is missing; this profile cannot restore stripped Windows components.') }
        elseif ([string]$service.StartType -eq 'Disabled') { $issues.Add($name + ' is still disabled.') }
    }
    $vanguard = @(foreach ($name in @('vgc','vgk')) {
        $key = Get-ItemProperty -LiteralPath ('HKLM:\SYSTEM\CurrentControlSet\Services\' + $name) -ErrorAction SilentlyContinue
        if (-not $key) { $issues.Add($name + ' is not installed. Install VALORANT/Vanguard through Riot.') }
        elseif ($key.Start -eq 4) { $issues.Add($name + ' is disabled. Repair Vanguard through Riot; its driver mode was not changed.') }
        [pscustomobject]@{Name=$name;Installed=($null -ne $key);Start=if($key){$key.Start}else{$null}}
    })
    try {
        $mp = Get-MpComputerStatus -ErrorAction Stop
        if (-not $mp.AntivirusEnabled -or -not $mp.RealTimeProtectionEnabled) { $issues.Add('Microsoft Defender is not actively protecting this PC. Review Windows Security or the registered antivirus provider.') }
    } catch { $issues.Add('Microsoft Defender protection status could not be verified.') }
    try {
        $boot = (& (Join-Path $env:WINDIR 'System32\bcdedit.exe') /enum '{current}' 2>&1 | Out-String)
        if ($LASTEXITCODE -ne 0) { throw 'Boot configuration query failed.' }
        if ($boot -match '(?im)^\s*(testsigning|nointegritychecks)\s+Yes\s*$|^\s*(hypervisorlaunchtype|vsmlaunchtype)\s+Off\s*$|^\s*nx\s+AlwaysOff\s*$') {
            $issues.Add('Boot configuration contains a security-disabling override. Review it before playing; no boot settings were silently changed.')
        }
    } catch { $issues.Add('Boot integrity configuration could not be verified.') }
    [pscustomobject]@{
        Profile='ValorantCompatible';CheckedAt=(Get-Date).ToString('o');SecureBoot=$secureBoot;Tpm20=$tpm20
        VbsRunning=$vbs;MemoryIntegrityRunning=$hvci;Vanguard=$vanguard;Issues=@($issues.ToArray())
        Note='Configuration check only, not a VALORANT certification. Firmware/IOMMU, driver compatibility and Riot restrictions still require on-device verification.'
    }
}

function Get-TaC9ValorantRuntimeSource {
    # Embed only the reviewed runtime helpers in the generated signed-engine job.
    $names = @('Get-TaC9ValorantServicePolicy','Get-TaC9ValorantOptimizationServiceNames','Get-TaC9ValorantScriptSteps','Assert-TaC9ValorantRunProfiles','Get-TaC9VisibleUpdatePages','Invoke-TaC9ValorantBaseline','Get-TaC9ValorantReadiness','Get-TaC9ValorantScriptHashes','Assert-TaC9ValorantScripts')
    return (($names | ForEach-Object { 'function ' + $_ + ' {' + [Environment]::NewLine + (Get-Command $_ -CommandType Function).Definition + [Environment]::NewLine + '}' }) -join [Environment]::NewLine)
}

# Reviewed Personal Settings. Definitions only: loading this file never changes Windows.
# Deliberately independent of the retained Old TaC Settings scripts and snapshots.

function Get-TaC9ReviewedPersonalSettingsPlan {
    [CmdletBinding()]
    param([bool]$ValorantCompatible = $false, [string]$EditionID = '')
    $minimumDiagnostics = 1
    if ($EditionID -match '^(Enterprise|EnterpriseS|EnterpriseG|EnterpriseGN|EnterpriseSN|EnterpriseN|Education|EducationN|IoTEnterprise|IoTEnterpriseS|Server.*)$') { $minimumDiagnostics = 0 }
    $registry = @(
        @{ Path='HKCU:\Software\Microsoft\GameBar'; Name='AllowAutoGameMode'; Value=1; Kind='DWord'; Label='Game Mode' }
        @{ Path='HKCU:\Software\Microsoft\GameBar'; Name='AutoGameModeEnabled'; Value=1; Kind='DWord'; Label='Game Mode' }
        @{ Path='HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Power'; Name='HiberbootEnabled'; Value=0; Kind='DWord'; Label='Fast Startup off' }
        @{ Path='HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile'; Name='SystemResponsiveness'; Value=10; Kind='DWord'; Label='System Responsiveness: 10' }
        @{ Path='HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers'; Name='QueuedPresentLimit'; Value=1; Kind='DWord'; Label='Queued Present Limit: 1' }
        @{ Path='HKLM:\SYSTEM\CurrentControlSet\Services\storport\Parameters'; Name='IoLatencyCap'; Value=0; Kind='DWord'; Label='I/O Latency Cap: 0' }
        @{ Path='HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection'; Name='DoNotShowFeedbackNotifications'; Value=1; Kind='DWord'; Label='Feedback prompts off' }
        @{ Path='HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection'; Name='AllowDeviceNameInTelemetry'; Value=0; Kind='DWord'; Label='Exclude device name from diagnostics' }
        @{ Path='HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection'; Name='AllowTelemetry'; Value=$minimumDiagnostics; Kind='DWord'; Label='Minimum supported diagnostic data' }
        @{ Path='HKCU:\Software\Microsoft\InputPersonalization'; Name='RestrictImplicitInkCollection'; Value=1; Kind='DWord'; Label='Inking privacy' }
        @{ Path='HKCU:\Software\Microsoft\InputPersonalization'; Name='RestrictImplicitTextCollection'; Value=1; Kind='DWord'; Label='Typing privacy' }
        @{ Path='HKCU:\Software\Microsoft\InputPersonalization\TrainedDataStore'; Name='HarvestContacts'; Value=0; Kind='DWord'; Label='Contact dictionary privacy' }
    )
    $common = @('DiagTrack','lfsvc','WerSvc','wermgr','WSAIFabricSvc','GraphicsPerfSvc','SysMain','PrintDeviceConfigurationService','Spooler','PrintNotify','PrintScanBrokerService','PrintWorkflowUserSvc')
    $hyperV = @('HvHost','vmickvpexchange','vmicguestinterface','vmicshutdown','vmicheartbeat','vmicvmsession','vmicrdv','vmictimesync','vmicvss')
    [pscustomobject]@{
        Profile='ReviewedPersonalSettingsV2'; ValorantCompatible=$ValorantCompatible
        Registry=@($registry | ForEach-Object { [pscustomobject]$_ })
        DisabledServices=$common; HyperVServices=$hyperV
        HyperVPolicy=$(if ($ValorantCompatible) { 'RecoverDisabledToManual' } else { 'Disable' })
        PowerGuid='ff7a1d3e-da0a-4d65-8c24-e3cd43a9ab68'
        Notes=@('Restart Windows to finish applying settings.', 'Printing and location services are disabled by your selected profile.', 'Already enabled accessibility features stay enabled.')
    }
}

function Get-TaC9RpsReviewedRegistryDefinitions {
    # Explicit targets are shared by capability selection and the restore allowlist.
    @(
        @{ Path='HKLM:\SOFTWARE\Policies\Microsoft\Windows\System'; Name='EnableActivityFeed'; Value=0; Label='Activity History feed off'; Requirement='Windows10' }
        @{ Path='HKLM:\SOFTWARE\Policies\Microsoft\Windows\System'; Name='PublishUserActivities'; Value=0; Label='Activity History publishing off'; Requirement='Windows10' }
        @{ Path='HKLM:\SOFTWARE\Policies\Microsoft\Windows\System'; Name='UploadUserActivities'; Value=0; Label='Activity History uploading off'; Requirement='Windows10' }
        @{ Path='HKCU:\Software\Microsoft\Windows\CurrentVersion\AdvertisingInfo'; Name='Enabled'; Value=0; Label='Advertising ID off'; Requirement='Windows10' }
        @{ Path='HKCU:\Software\Microsoft\Windows\CurrentVersion\Privacy'; Name='TailoredExperiencesWithDiagnosticDataEnabled'; Value=0; Label='Tailored diagnostic experiences off'; Requirement='Windows10' }
        @{ Path='HKCU:\Software\Microsoft\Input\TIPC'; Name='Enabled'; Value=0; Label='Inking and typing improvement sharing off'; Requirement='Windows10' }
        @{ Path='HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'; Name='Start_TrackProgs'; Value=0; Label='App launch tracking off'; Requirement='Windows10' }
        @{ Path='HKLM:\SOFTWARE\Policies\Microsoft\Windows\DeliveryOptimization'; Name='DODownloadMode'; Value=0; Label='Update sharing with other PCs off'; Requirement='Windows10' }
        @{ Path='HKLM:\SOFTWARE\Policies\Microsoft\Windows\CloudContent'; Name='DisableWindowsConsumerFeatures'; Value=1; Label='Microsoft consumer experiences off'; Requirement='Consumer' }
        @{ Path='HKLM:\SOFTWARE\Policies\Microsoft\Windows\LocationAndSensors'; Name='DisableLocation'; Value=1; Label='Windows location policy off'; Requirement='Location' }
        @{ Path='HKLM:\SOFTWARE\Policies\Microsoft\Dsh'; Name='AllowNewsAndInterests'; Value=0; Label='Windows Widgets off'; Requirement='WidgetsPolicy' }
        @{ Path='HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'; Name='TaskbarDa'; Value=0; Label='Hide Widgets taskbar button'; Requirement='WidgetsHome' }
        @{ Path='HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'; Name='TaskbarAnimations'; Value=0; Label='Taskbar animations off'; Requirement='Windows10' }
        @{ Path='HKLM:\SOFTWARE\Policies\BraveSoftware\Brave'; Name='BraveP3AEnabled'; Value=0; Label='Brave P3A reporting off'; Requirement='Brave' }
        @{ Path='HKLM:\SOFTWARE\Policies\BraveSoftware\Brave'; Name='BraveStatsPingEnabled'; Value=0; Label='Brave usage ping reporting off'; Requirement='Brave' }
        @{ Path='HKLM:\SOFTWARE\Policies\WindowsNotepad'; Name='DisableAIFeatures'; Value=1; Label='Notepad AI features off'; Requirement='Notepad' }
        @{ Path='HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsAI'; Name='DisableAIDataAnalysis'; Value=1; Label='Recall snapshot saving off'; Requirement='RecallPolicy' }
    ) | ForEach-Object { $_.Kind='DWord'; [pscustomobject]$_ }
}

function Get-TaC9RpsPlatform {
    $path='HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
    $build=0; $revision=0
    $buildValue=Get-TaC9RpsRegistry $path 'CurrentBuildNumber'
    $revisionValue=Get-TaC9RpsRegistry $path 'UBR'
    $edition=[string](Get-TaC9RpsRegistry $path 'EditionID').Value
    $installation=[string](Get-TaC9RpsRegistry $path 'InstallationType').Value
    $known=[int]::TryParse([string]$buildValue.Value,[ref]$build) -and $build -ge 10240 -and $installation -eq 'Client' -and $edition -notmatch '^Server'
    if ($revisionValue.Exists) { $null=[int]::TryParse([string]$revisionValue.Value,[ref]$revision) }
    [pscustomobject]@{ KnownWindows=[bool]$known; Build=$build; Revision=$revision; Edition=$edition }
}

function Convert-TaC9RpsBraveVersion {
    param([string]$Text)
    $parsed=$null
    if (-not [version]::TryParse($Text.Trim(),[ref]$parsed)) { return $null }
    # Windows binaries prefix the Brave version with the Chromium major:
    # 153.1.95.104 is Brave 1.95.104, not Brave 153.1.
    if ($parsed.Major -ge 50 -and $parsed.Minor -eq 1 -and $parsed.Revision -ge 0) { return [version]('1.' + $parsed.Build + '.' + $parsed.Revision) }
    if ($parsed.Major -eq 1 -and $parsed.Build -ge 0) { return $parsed }
    return $null
}

function Get-TaC9RpsBraveVersion {
    # Only stable Brave's installed application registration is read, never a browser profile.
    $versions=New-Object Collections.Generic.List[version]
    foreach ($root in @('HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall','HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall','HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall')) {
        if (-not (Test-Path -LiteralPath $root)) { continue }
        foreach ($key in @(Get-ChildItem -LiteralPath $root -ErrorAction Stop)) {
            try {
                if ([string]$key.GetValue('DisplayName') -ne 'Brave') { continue }
                $location=[string]$key.GetValue('InstallLocation')
                $icon=([string]$key.GetValue('DisplayIcon') -replace ',\s*\d+$','').Trim('"')
                $candidates=@($icon)
                if ($location) { $candidates+=@(Join-Path $location 'brave.exe'); $candidates+=@(Join-Path $location 'Application\brave.exe') }
                foreach ($candidate in @($candidates | Select-Object -Unique)) {
                    if ($candidate -notmatch '(?i)\\Brave-Browser\\Application\\brave\.exe$' -or -not (Test-Path -LiteralPath $candidate -PathType Leaf)) { continue }
                    $file=[Diagnostics.FileVersionInfo]::GetVersionInfo($candidate)
                    if ($file.ProductName -ne 'Brave Browser') { continue }
                    $version=Convert-TaC9RpsBraveVersion ([string]$file.ProductVersion)
                    if ($null -ne $version) { $versions.Add($version) }
                }
            } finally { $key.Close() }
        }
    }
    if ($versions.Count -gt 0) { return ($versions | Sort-Object | Select-Object -First 1) }
    return $null
}

function Get-TaC9RpsNotepadVersion {
    if (-not (Get-Command Get-AppxPackage -ErrorAction SilentlyContinue)) { return $null }
    $packages=@(Get-AppxPackage -Name 'Microsoft.WindowsNotepad' -ErrorAction Stop | Where-Object { $_.Name -eq 'Microsoft.WindowsNotepad' -and -not $_.IsFramework -and -not $_.IsResourcePackage -and [string]$_.Status -eq 'Ok' })
    if ($packages.Count -eq 0) { return $null }
    return @($packages | ForEach-Object { [version]$_.Version } | Sort-Object)[0]
}

function Get-TaC9RpsAnimation {
    Initialize-TaC9RpsInput
    return ([int[]][TaC9.ReviewedInput]::Get(72,2,$true))
}

function Set-TaC9RpsAnimation {
    param([int[]]$State)
    if ($State.Count -ne 2 -or $State[0] -ne 8 -or @(0,1) -notcontains $State[1]) { throw 'Invalid animation setting.' }
    Initialize-TaC9RpsInput
    [TaC9.ReviewedInput]::Set(73,$State,$true,$false)
    if ((@(Get-TaC9RpsAnimation) -join ',') -ne ($State -join ',')) { throw 'Window animation setting did not verify.' }
}

function Send-TaC9RpsEnvironmentChange {
    if (-not ('TaC9.ReviewedEnvironment' -as [type])) {
        Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
namespace TaC9 { public static class ReviewedEnvironment {
 [DllImport("user32.dll",CharSet=CharSet.Unicode,SetLastError=true)]
 static extern IntPtr SendMessageTimeout(IntPtr window,uint message,UIntPtr wparam,string lparam,uint flags,uint timeout,out UIntPtr result);
 public static bool Notify() { UIntPtr result; return SendMessageTimeout(new IntPtr(0xffff),0x001a,UIntPtr.Zero,"Environment",2,1000,out result)!=IntPtr.Zero; }
} }
'@ -ErrorAction Stop
    }
    if (-not [TaC9.ReviewedEnvironment]::Notify()) { return [pscustomobject]@{ State='WARN'; RestartRequired=$true; Detail='The PowerShell telemetry preference was saved, but the environment notification did not finish. Restart Windows before starting new PowerShell sessions.' } }
}

function Invoke-TaC9RpsRecallDism {
    param([ValidateSet('Query','Enable','Disable')][string]$Action)
    $arguments=switch ($Action) {
        'Query' { '/Online /English /Get-FeatureInfo /FeatureName:Recall' }
        'Enable' { '/Online /English /Enable-Feature /FeatureName:Recall /NoRestart /LimitAccess' }
        'Disable' { '/Online /English /Disable-Feature /FeatureName:Recall /NoRestart' }
    }
    $info=New-Object Diagnostics.ProcessStartInfo
    $info.FileName=Join-Path $env:SystemRoot 'System32\dism.exe'; $info.Arguments=$arguments
    $info.UseShellExecute=$false; $info.CreateNoWindow=$true; $info.RedirectStandardOutput=$true; $info.RedirectStandardError=$true
    $process=New-Object Diagnostics.Process; $process.StartInfo=$info
    try {
        if (-not $process.Start()) { throw 'Windows could not start the Recall feature operation.' }
        $stdout=$process.StandardOutput.ReadToEndAsync(); $stderr=$process.StandardError.ReadToEndAsync()
        $timeout=if ($Action -eq 'Query') { 45000 } else { 300000 }
        if (-not $process.WaitForExit($timeout)) { try { $process.Kill() } catch {}; throw 'The Recall feature operation timed out. Windows servicing state must be checked before retrying.' }
        [pscustomobject]@{ ExitCode=$process.ExitCode; Output=($stdout.Result + [Environment]::NewLine + $stderr.Result) }
    } finally { $process.Dispose() }
}

function Get-TaC9RpsRecallFeature {
    $result=Invoke-TaC9RpsRecallDism 'Query'
    if ($result.ExitCode -ne 0) {
        if (($result.ExitCode.ToString('X8')) -eq '800F080C') { return [pscustomobject]@{ Present=$false; State='Absent' } }
        throw ('Recall feature detection failed: ' + $result.Output.Trim())
    }
    $match=[regex]::Match($result.Output,'(?im)^\s*State\s*:\s*(Enabled|Disabled with Payload Removed|Disabled|Enable Pending|Disable Pending)\s*$')
    if (-not $match.Success) { throw 'Windows did not return a recognized Recall feature state.' }
    [pscustomobject]@{ Present=$true; State=($match.Groups[1].Value -replace ' ','') }
}

function Invoke-TaC9RpsRecallFeature {
    param([bool]$Enable)
    $action=if ($Enable) { 'Enable' } else { 'Disable' }
    $result=Invoke-TaC9RpsRecallDism $action
    if (@(0,3010) -notcontains [int]$result.ExitCode) { throw ('The Recall feature operation failed: ' + $result.Output.Trim()) }
    [pscustomobject]@{ RestartNeeded=([int]$result.ExitCode -eq 3010) }
}

function Set-TaC9RpsRecall {
    param($Operation,[bool]$Restore,$BootPlan)
    # New profiles only change the snapshot policy. This reader/writer is kept
    # for journaled optional-feature changes made by earlier Suite versions.
    if (-not $Restore) { throw 'Optional Recall feature servicing is supported only when restoring an older backup.' }
    $target=[string]$Operation.Before.State
    if (@('Enabled','Disabled') -notcontains $target) { throw 'Invalid saved Recall feature state.' }
    $current=Get-TaC9RpsRecallFeature
    if (-not $current.Present) { throw 'The saved Recall feature is no longer present.' }
    if ($current.State -match 'Pending$') { return [pscustomobject]@{ State='WARN'; Verified=$false; RestartRequired=$true; Detail='Recall has a pending Windows feature change. Restart Windows, then retry this operation; the requested final feature state has not been verified.' } }
    if ($current.State -eq $target) { return }
    if ($current.State -eq 'DisabledwithPayloadRemoved' -or $current.State -eq 'DisabledWithPayloadRemoved') {
        if ($target -eq 'Disabled') { return }
        throw 'Recall feature payload is no longer present. Its earlier enabled state cannot be restored without a Windows feature source.'
    }
    # Windows feature servicing can remove an explicit hypervisorlaunchtype.
    # A preserve-only profile has no authority to put that boot value back.
    $boot=Get-TaC9VbsBoot
    if (-not $boot.Known -or $boot.Elements.hypervisorlaunchtype.Exists -isnot [bool]) {
        throw 'Windows could not verify the hypervisor boot setting before changing the Recall feature.'
    }
    if ($BootPlan) {
        Assert-TaC9VbsPlan $BootPlan
        $savedLaunch=$BootPlan.Boot | Where-Object Name -eq 'hypervisorlaunchtype'
        if ($target -eq 'Disabled' -and $savedLaunch.Before.Exists) {
            return [pscustomobject]@{ State='WARN'; Verified=$false; RestartRequired=$false; Detail='Kept the current Recall feature state. Restoring this older feature backup could erase the saved explicit hypervisor boot setting during restart.' }
        }
    }
    if ($boot.Elements.hypervisorlaunchtype.Exists) {
        if (-not $BootPlan) {
            return [pscustomobject]@{ State='WARN'; Verified=$false; RestartRequired=$false; Detail='Kept the Recall feature in its current state to preserve the explicit Windows hypervisor boot setting.' }
        }
        $context=Get-TaC9VbsContext
        $restoreEnabled=$Restore -and @($BootPlan.Registry | Where-Object { $_.Id -in @('vbs','hvci') -and $_.Before.Exists -and $_.Before.Value -eq 1 }).Count -gt 0
        Assert-TaC9VbsContext $context $restoreEnabled
        if ($context.Boot.Identifier -ne $BootPlan.BootIdentifier -or $boot.Identifier -ne $BootPlan.BootIdentifier) {
            throw 'The current Windows loader differs from the protected boot backup. Recall servicing was skipped.'
        }
    }
    $outcome=Invoke-TaC9RpsRecallFeature -Enable ($target -eq 'Enabled')
    $after=Get-TaC9RpsRecallFeature
    if (-not $after.Present) { throw 'Recall disappeared during feature verification.' }
    if ($after.State -match 'Pending$' -or ($outcome.RestartNeeded -and $after.State -ne $target)) { return [pscustomobject]@{ State='WARN'; Verified=$false; RestartRequired=$true; Detail=('Recall feature change requires a restart. The requested state (' + $target + ') is not yet verified; restart Windows and retry to confirm.') } }
    if ($after.State -ne $target) { throw ('Recall feature did not reach the requested state: ' + $after.State) }
    if ($outcome.RestartNeeded) { return [pscustomobject]@{ State='WARN'; RestartRequired=$true; Detail=('Recall reports ' + $target + '; Windows requires a restart to finish the feature change.') } }
}

function Get-TaC9RpsRoot {
    if (-not [string]::IsNullOrWhiteSpace([string]$LogsDir)) { return (Join-Path $LogsDir 'ReviewedPersonalSettingsV2') }
    return (Join-Path $env:LOCALAPPDATA 'TaC9\Support Logs\ReviewedPersonalSettingsV2')
}

function Get-TaC9RpsHash {
    param([string]$Path)
    $stream = [IO.File]::OpenRead($Path)
    $hash = [Security.Cryptography.SHA256]::Create()
    try { return [BitConverter]::ToString($hash.ComputeHash($stream)).Replace('-','') }
    finally { $hash.Dispose(); $stream.Dispose() }
}

function Write-TaC9RpsJson {
    param([string]$Path, $Value)
    $temporary = $Path + '.new'
    [IO.File]::WriteAllText($temporary, ($Value | ConvertTo-Json -Depth 40), (New-Object Text.UTF8Encoding($false)))
    if ([IO.File]::Exists($Path)) { [IO.File]::Replace($temporary, $Path, ($Path + '.previous')) }
    else { [IO.File]::Move($temporary, $Path) }
}

function Write-TaC9RpsProgress {
    param([string]$Path,[string]$State,[int]$Index,[int]$Total,[string]$Message)
    if ([string]::IsNullOrWhiteSpace($Path)) { return }
    $line = '{0}|{1}|{2}|{3}' -f $State,$Index,$Total,($Message -replace '[\r\n|]',' ')
    [IO.File]::AppendAllText($Path, $line + [Environment]::NewLine, (New-Object Text.UTF8Encoding($false)))
}

function Invoke-TaC9RpsNative {
    param([ValidateSet('powercfg.exe','fsutil.exe','dxdiag.exe','bcdedit.exe')][string]$File,[string[]]$Arguments,[int]$TimeoutSeconds=45)
    $quoted = foreach ($argument in $Arguments) {
        if ($argument -notmatch '[\s"]' -and $argument.Length -gt 0) { $argument }
        else { '"' + ([regex]::Replace([regex]::Replace($argument, '(\\*)"', '$1$1\"'), '(\\+)$', '$1$1')) + '"' }
    }
    $info = New-Object Diagnostics.ProcessStartInfo
    $info.FileName = Join-Path $env:SystemRoot ('System32\' + $File)
    $info.Arguments = $quoted -join ' '
    $info.UseShellExecute=$false; $info.CreateNoWindow=$true
    $info.RedirectStandardOutput=$true; $info.RedirectStandardError=$true
    $process=New-Object Diagnostics.Process
    $process.StartInfo=$info
    try {
        if (-not $process.Start()) { throw "Unable to start $File." }
        $stdout=$process.StandardOutput.ReadToEndAsync(); $stderr=$process.StandardError.ReadToEndAsync()
        if (-not $process.WaitForExit($TimeoutSeconds * 1000)) { try { $process.Kill() } catch {}; throw "$File timed out." }
        $output=$stdout.Result + [Environment]::NewLine + $stderr.Result
        if ($process.ExitCode -ne 0) { throw "$File returned $($process.ExitCode): $($output.Trim())" }
        return [string]$output
    } finally { $process.Dispose() }
}

function Get-TaC9RpsIdentity {
    [pscustomobject]@{ Computer=[Environment]::MachineName; UserSid=[Security.Principal.WindowsIdentity]::GetCurrent().User.Value }
}

function Get-TaC9RpsRegistry {
    param([string]$Path,[string]$Name)
    try { $key=Get-Item -LiteralPath $Path -ErrorAction Stop }
    catch [System.Management.Automation.ItemNotFoundException] { return [pscustomobject]@{ Exists=$false; Kind=''; Value=$null } }
    try {
        if ($key.GetValueNames() -notcontains $Name) { return [pscustomobject]@{ Exists=$false; Kind=''; Value=$null } }
        [pscustomobject]@{ Exists=$true; Kind=[string]$key.GetValueKind($Name); Value=$key.GetValue($Name,$null,[Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames) }
    }
    finally { $key.Close() }
}

function Set-TaC9RpsRegistry {
    param([string]$Path,[string]$Name,$State)
    if ($State.Exists) {
        if (-not (Test-Path -LiteralPath $Path)) { New-Item -Path $Path -Force -ErrorAction Stop | Out-Null }
        $value=$State.Value
        switch ([string]$State.Kind) {
            'DWord' { $value=[int]$value }
            'QWord' { $value=[long]$value }
            'Binary' { $value=[byte[]]@($value) }
            'MultiString' { $value=[string[]]@($value) }
            default { $value=[string]$value }
        }
        New-ItemProperty -LiteralPath $Path -Name $Name -Value $value -PropertyType $State.Kind -Force -ErrorAction Stop | Out-Null
    } else {
        $current=Get-TaC9RpsRegistry $Path $Name
        if ($current.Exists) { Remove-ItemProperty -LiteralPath $Path -Name $Name -ErrorAction Stop }
    }
    $after=Get-TaC9RpsRegistry $Path $Name
    if (($after | ConvertTo-Json -Compress -Depth 8) -ne ($State | ConvertTo-Json -Compress -Depth 8)) { throw "Registry verification failed: $Path\$Name" }
}

function Initialize-TaC9RpsInput {
    if ('TaC9.ReviewedInput' -as [type]) { return }
    Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
namespace TaC9 {
 public static class ReviewedInput {
  [DllImport("user32.dll", SetLastError=true)] static extern bool SystemParametersInfo(uint a,uint p,IntPtr v,uint f);
  public static int[] Get(uint action,int count,bool sized) {
   IntPtr p=Marshal.AllocHGlobal(count*4);
   try { for(int i=0;i<count;i++) Marshal.WriteInt32(p,i*4,0); if(sized) Marshal.WriteInt32(p,count*4);
    if(!SystemParametersInfo(action,(uint)(sized?count*4:0),p,0)) throw new System.ComponentModel.Win32Exception();
    int[] r=new int[count]; Marshal.Copy(p,r,0,count); return r;
   } finally { Marshal.FreeHGlobal(p); }
  }
  public static void Set(uint action,int[] values,bool sized,bool scalar) {
   IntPtr p=Marshal.AllocHGlobal(values.Length*4);
   try { Marshal.Copy(values,0,p,values.Length);
    uint parameter=scalar?(uint)values[0]:(uint)(sized?values.Length*4:0);
    if(!SystemParametersInfo(action,parameter,scalar?IntPtr.Zero:p,3)) throw new System.ComponentModel.Win32Exception();
   } finally { Marshal.FreeHGlobal(p); }
  }
 }
}
'@ -ErrorAction Stop
}

function Get-TaC9RpsInput {
    Initialize-TaC9RpsInput
    [pscustomobject]@{
        Mouse=@([TaC9.ReviewedInput]::Get(3,3,$false))
        KeyboardDelay=@([TaC9.ReviewedInput]::Get(22,1,$false))
        KeyboardSpeed=@([TaC9.ReviewedInput]::Get(10,1,$false))
        MenuDelay=@([TaC9.ReviewedInput]::Get(106,1,$false))
        Sticky=@([TaC9.ReviewedInput]::Get(58,2,$true))
        Toggle=@([TaC9.ReviewedInput]::Get(52,2,$true))
        Filter=@([TaC9.ReviewedInput]::Get(50,6,$true))
    }
}

function Set-TaC9RpsInput {
    param($State)
    Initialize-TaC9RpsInput
    [TaC9.ReviewedInput]::Set(4,[int[]]$State.Mouse,$false,$false)
    [TaC9.ReviewedInput]::Set(23,[int[]]$State.KeyboardDelay,$false,$true)
    [TaC9.ReviewedInput]::Set(11,[int[]]$State.KeyboardSpeed,$false,$true)
    [TaC9.ReviewedInput]::Set(107,[int[]]$State.MenuDelay,$false,$true)
    [TaC9.ReviewedInput]::Set(59,[int[]]$State.Sticky,$true,$false)
    [TaC9.ReviewedInput]::Set(53,[int[]]$State.Toggle,$true,$false)
    [TaC9.ReviewedInput]::Set(51,[int[]]$State.Filter,$true,$false)
    $after=Get-TaC9RpsInput
    foreach ($name in @('Mouse','KeyboardDelay','KeyboardSpeed','MenuDelay','Sticky','Toggle','Filter')) {
        if ((@($after.$name) -join ',') -ne (@($State.$name) -join ',')) { throw "Input verification failed: $name" }
    }
}

function Get-TaC9RpsInputValues {
    @(
        @{ Path='HKCU:\Control Panel\Mouse'; Names=@('MouseSpeed','MouseThreshold1','MouseThreshold2') }
        @{ Path='HKCU:\Control Panel\Keyboard'; Names=@('KeyboardDelay','KeyboardSpeed') }
        @{ Path='HKCU:\Control Panel\Desktop'; Names=@('MenuShowDelay') }
        @{ Path='HKCU:\Control Panel\Accessibility\StickyKeys'; Names=@('Flags') }
        @{ Path='HKCU:\Control Panel\Accessibility\ToggleKeys'; Names=@('Flags') }
        @{ Path='HKCU:\Control Panel\Accessibility\Keyboard Response'; Names=@('Flags','AutoRepeatDelay','AutoRepeatRate','BounceTime','DelayBeforeAcceptance') }
    )
}

function Get-TaC9RpsHagsSupport {
    param([string]$Directory)
    # DxDiag exposes driver capability. A mere GPU name, WDDM version or existing
    # HwSchMode preference does not prove support. Unknown/localized reports skip.
    if ([Environment]::OSVersion.Version.Build -lt 19041) { return [pscustomobject]@{ Supported=$false; Reason='Windows version does not support HAGS.' } }
    $report=Join-Path $Directory 'display-capabilities.txt'
    try {
        $null=Invoke-TaC9RpsNative 'dxdiag.exe' @('/whql:off','/t',$report)
        if (-not [IO.File]::Exists($report)) { throw 'The display capability report was not produced.' }
        $lines=@([IO.File]::ReadAllLines($report) | Where-Object { $_ -match '^\s*Hardware Scheduling\s*:' })
        $positive=@($lines | Where-Object { $_ -match '\bSupported\s*:\s*True\b|\bDriverSupportState\s*:\s*Stable\b' })
        if ($positive.Count -gt 0) { return [pscustomobject]@{ Supported=$true; Reason='The display driver explicitly reports HAGS support.' } }
        return [pscustomobject]@{ Supported=$false; Reason='HAGS support was not confirmed by the display driver.' }
    } catch { return [pscustomobject]@{ Supported=$false; Reason=('HAGS capability could not be checked: ' + $_.Exception.Message) } }
}

function Get-TaC9RpsServices {
    param($Plan)
    $live=@(Get-Service -ErrorAction Stop)
    $names=@($Plan.DisabledServices) + @($Plan.HyperVServices) + @($live | Where-Object { $_.Name -match '^PrintWorkflowUserSvc_[a-zA-Z0-9]+$' } | ForEach-Object { $_.Name })
    foreach ($name in @($names | Select-Object -Unique)) {
        $path='HKLM:\SYSTEM\CurrentControlSet\Services\' + $name
        $start=Get-TaC9RpsRegistry $path 'Start'
        if (-not $start.Exists) { continue }
        $service=@($live | Where-Object { $_.Name -eq $name } | Select-Object -First 1)
        [pscustomobject]@{ Name=$name; Start=$start; DelayedAutoStart=(Get-TaC9RpsRegistry $path 'DelayedAutoStart'); Live=($service.Count -gt 0); Running=($service.Count -gt 0 -and [string]$service[0].Status -eq 'Running') }
    }
}

function Set-TaC9RpsService {
    param($Operation,[bool]$Restore)
    $name=[string]$Operation.Name
    if ($name -match '^PrintWorkflowUserSvc_[a-zA-Z0-9]+$') {
        return (Set-TaC9RpsPrintUserService -Operation $Operation -Restore $Restore)
    }
    $desired=if ($Restore) { $Operation.Before.Start } else { [pscustomobject]@{ Exists=$true; Kind='DWord'; Value=[int]$Operation.Target } }
    $deferDisabled=($Restore -and $Operation.Before.Live -and $Operation.Before.Running -and [int]$desired.Value -eq 4)
    $initial=if ($deferDisabled) { [pscustomobject]@{ Exists=$true; Kind='DWord'; Value=3 } } else { $desired }
    if ($Operation.Before.Live) {
        $mode=switch ([int]$initial.Value) { 2 {'Automatic'} 3 {'Manual'} 4 {'Disabled'} default { throw "Unexpected service startup value: $name" } }
        Set-Service -Name $name -StartupType $mode -ErrorAction Stop
    }
    Set-TaC9RpsRegistry ('HKLM:\SYSTEM\CurrentControlSet\Services\' + $name) 'Start' $initial
    try {
        if (-not $Operation.Before.Live) { return }
        $service=Get-Service -Name $name -ErrorAction Stop
        $shouldRun=if ($Restore) { [bool]$Operation.Before.Running } else { [int]$Operation.Target -ne 4 -and [bool]$Operation.Before.Running }
        if ($Restore -and $shouldRun -and [string]$service.Status -ne 'Running') {
            $service.Start(); $service.WaitForStatus([ServiceProcess.ServiceControllerStatus]::Running,[TimeSpan]::FromSeconds(15))
        } elseif ((-not $shouldRun) -and ($Restore -or [int]$Operation.Target -eq 4) -and [string]$service.Status -ne 'Stopped') {
            # No -Force: never stop services outside the explicit profile through a dependency cascade.
            Stop-Service -Name $name -ErrorAction Stop
            $service.WaitForStatus([ServiceProcess.ServiceControllerStatus]::Stopped,[TimeSpan]::FromSeconds(15))
        }
    } finally {
        if ($deferDisabled) {
            # Windows permits a running service whose next-start mode is Disabled.
            # Recreate that captured combination without leaving it enabled.
            Set-Service -Name $name -StartupType Disabled -ErrorAction Stop
            Set-TaC9RpsRegistry ('HKLM:\SYSTEM\CurrentControlSet\Services\' + $name) 'Start' $desired
        }
        if ($Restore) { Set-TaC9RpsRegistry ('HKLM:\SYSTEM\CurrentControlSet\Services\' + $name) 'DelayedAutoStart' $Operation.Before.DelayedAutoStart }
    }
}

function Set-TaC9RpsPrintUserService {
    param($Operation,[bool]$Restore)
    # Windows owns the suffixed service's configuration/lifetime. Configure the
    # persistent template elsewhere; never rewrite or recreate an instance key.
    $name=[string]$Operation.Name
    if ($name -notmatch '^PrintWorkflowUserSvc_[a-zA-Z0-9]+$') { throw 'Unexpected per-user printing service.' }
    $template=Get-TaC9RpsRegistry 'HKLM:\SYSTEM\CurrentControlSet\Services\PrintWorkflowUserSvc' 'Start'
    if (-not $template.Exists -or ((-not $Restore) -and [int]$template.Value -ne 4)) { throw 'The Print Workflow template was not verified disabled; the user instance cannot be deferred.' }
    if ($Restore -and ($null -eq $Operation.ExpectedTemplateStart -or [int]$template.Value -ne [int]$Operation.ExpectedTemplateStart)) { throw 'The saved Print Workflow template startup setting was not restored; the user instance cannot be deferred.' }
    $liveServices=@(Get-Service -ErrorAction Stop)
    $service=@($liveServices | Where-Object { $_.Name -eq $name })
    if ($service.Count -eq 0) {
        if ($Restore) {
            # A completed sign-out retires the saved LUID. Check the replacement
            # instances before deciding another refresh is necessary; never
            # recreate or change a service belonging to a later sign-in.
            $pendingRefresh=$false
            foreach ($replacement in @($liveServices | Where-Object { $_.Name -match '^PrintWorkflowUserSvc_[a-zA-Z0-9]+$' })) {
                if (([int]$replacement.ServiceType -band 128) -ne 128) { throw 'A replacement printing service is not a verified Windows per-user instance.' }
                $replacementStart=Get-TaC9RpsRegistry ('HKLM:\SYSTEM\CurrentControlSet\Services\' + $replacement.Name) 'Start'
                if (-not $replacementStart.Exists -or [int]$replacementStart.Value -ne [int]$Operation.ExpectedTemplateStart) { $pendingRefresh=$true }
            }
            $detail=if ($pendingRefresh) { 'The saved Print Workflow template is restored, but a current sign-in instance still needs to refresh. Sign out of Windows and sign back in, or restart.' } else { 'The saved Print Workflow template is restored. The old sign-in instance has retired, and no current instance needs a startup-setting refresh.' }
            return [pscustomobject]@{ State='WARN'; RestartRequired=$pendingRefresh; Detail=($name + ': ' + $detail + ' No retired instance was recreated.') }
        }
        return [pscustomobject]@{ State='WARN'; RestartRequired=$true; Detail=($name + ': this sign-in instance no longer exists. The saved template controls the next sign-in; no instance was recreated.') }
    }
    if ($service.Count -ne 1 -or (([int]$service[0].ServiceType -band 128) -ne 128)) { throw 'The printing service is not a verified Windows per-user instance.' }
    $desiredRunning=($Restore -and [bool]$Operation.Before.Running)
    $detail=''
    try {
        if ($desiredRunning -and [string]$service[0].Status -ne 'Running') {
            $service[0].Start()
            $service[0].WaitForStatus([ServiceProcess.ServiceControllerStatus]::Running,[TimeSpan]::FromSeconds(15))
        } elseif ((-not $desiredRunning) -and [string]$service[0].Status -ne 'Stopped') {
            Stop-Service -Name $name -ErrorAction Stop
            $service[0].WaitForStatus([ServiceProcess.ServiceControllerStatus]::Stopped,[TimeSpan]::FromSeconds(15))
        }
    } catch { $detail=' Windows could not change this sign-in instance now: ' + $_.Exception.Message }
    $current=Get-TaC9RpsRegistry ('HKLM:\SYSTEM\CurrentControlSet\Services\' + $name) 'Start'
    $wantedStart=if ($Restore) { [int]$Operation.Before.Start.Value } else { 4 }
    if ($detail -or -not $current.Exists -or [int]$current.Value -ne $wantedStart) {
        $policy=if ($Restore) { 'The Print Workflow template was restored.' } else { 'The Print Workflow template is disabled.' }
        return [pscustomobject]@{ State='WARN'; RestartRequired=$true; Detail=($name + ': ' + $policy + $detail + ' Sign out of Windows and sign back in, or restart, to refresh the user service. Its temporary startup setting was not overwritten.') }
    }
}

function Initialize-TaC9RpsSearchStartup {
    if ('TaC9.ReviewedSearchStartup' -as [type]) { return }
    # PowerShell 5.1 cannot select AutomaticDelayedStart with Set-Service.
    # Use the documented SCM option, restricted to Windows Search only.
    Add-Type -TypeDefinition @'
using System;
using System.ComponentModel;
using System.Runtime.InteropServices;
namespace TaC9 {
    public static class ReviewedSearchStartup {
        [DllImport("advapi32.dll", CharSet=CharSet.Unicode, SetLastError=true)]
        static extern IntPtr OpenSCManager(string machine, string database, uint access);
        [DllImport("advapi32.dll", CharSet=CharSet.Unicode, SetLastError=true)]
        static extern IntPtr OpenService(IntPtr manager, string name, uint access);
        [DllImport("advapi32.dll", CharSet=CharSet.Unicode, SetLastError=true)]
        [return: MarshalAs(UnmanagedType.Bool)]
        static extern bool ChangeServiceConfig2(IntPtr service, uint level, ref int value);
        [DllImport("advapi32.dll", CharSet=CharSet.Unicode, SetLastError=true)]
        [return: MarshalAs(UnmanagedType.Bool)]
        static extern bool QueryServiceConfig2(IntPtr service, uint level, out int value, uint size, out uint needed);
        [DllImport("advapi32.dll")]
        [return: MarshalAs(UnmanagedType.Bool)]
        static extern bool CloseServiceHandle(IntPtr handle);
        static bool Access(bool change, bool value) {
            IntPtr manager=OpenSCManager(null, null, 1);
            if (manager==IntPtr.Zero) throw new Win32Exception(Marshal.GetLastWin32Error());
            try {
                IntPtr service=OpenService(manager, "WSearch", change ? 3u : 1u);
                if (service==IntPtr.Zero) throw new Win32Exception(Marshal.GetLastWin32Error());
                try {
                    int flag=value ? 1 : 0;
                    if (change && !ChangeServiceConfig2(service, 3, ref flag)) throw new Win32Exception(Marshal.GetLastWin32Error());
                    uint needed;
                    if (!QueryServiceConfig2(service, 3, out flag, 4, out needed)) throw new Win32Exception(Marshal.GetLastWin32Error());
                    if (change && (flag!=0)!=value) throw new InvalidOperationException("Windows Search delayed startup did not verify.");
                    return flag!=0;
                } finally { CloseServiceHandle(service); }
            } finally { CloseServiceHandle(manager); }
        }
        public static bool GetDelayed() { return Access(false, false); }
        public static void SetDelayed(bool value) { Access(true, value); }
    }
}
'@ -ErrorAction Stop
}

function Get-TaC9RpsSearchDelayedStart {
    Initialize-TaC9RpsSearchStartup
    return [TaC9.ReviewedSearchStartup]::GetDelayed()
}

function Set-TaC9RpsSearchDelayedStart {
    param([bool]$Enabled)
    Initialize-TaC9RpsSearchStartup
    [TaC9.ReviewedSearchStartup]::SetDelayed($Enabled)
}

function Get-TaC9RpsSearchService {
    $services=@(Get-Service -ErrorAction Stop | Where-Object { $_.Name -eq 'WSearch' })
    if ($services.Count -eq 0) { return $null }
    if ($services.Count -ne 1) { throw 'Windows Search could not be identified uniquely.' }
    $service=$services[0]
    if (@('Running','Stopped') -notcontains [string]$service.Status) { throw 'Windows Search is changing state or paused; retry after it settles.' }
    $path='HKLM:\SYSTEM\CurrentControlSet\Services\WSearch'
    $start=Get-TaC9RpsRegistry $path 'Start'
    if (-not $start.Exists -or $start.Kind -ne 'DWord' -or @(2,3,4) -notcontains [int]$start.Value -or [int]$service.StartType -ne [int]$start.Value) { throw 'Windows Search startup configuration could not be verified.' }
    [pscustomobject]@{ Name='WSearch'; Start=$start; DelayedAutoStart=(Get-TaC9RpsRegistry $path 'DelayedAutoStart'); DelayedEnabled=[bool](Get-TaC9RpsSearchDelayedStart); Running=([string]$service.Status -eq 'Running') }
}

function Set-TaC9RpsSearchService {
    param($Operation,[bool]$Restore)
    if ($Operation.Name -ne 'WSearch' -or @('Enable','Disable') -notcontains [string]$Operation.Choice) { throw 'Unauthorized Windows Search operation.' }
    $path='HKLM:\SYSTEM\CurrentControlSet\Services\WSearch'
    $enable=($Operation.Choice -eq 'Enable')
    $start=if ($Restore) { $Operation.Before.Start } else { [pscustomobject]@{ Exists=$true; Kind='DWord'; Value=$(if ($enable) {2} else {4}) } }
    $delayed=if ($Restore -or -not $enable) { $Operation.Before.DelayedAutoStart } else { [pscustomobject]@{ Exists=$true; Kind='DWord'; Value=1 } }
    $delayedEnabled=if ($Restore -or -not $enable) { [bool]$Operation.Before.DelayedEnabled } else { $true }
    $shouldRun=if ($Restore) { [bool]$Operation.Before.Running } else { $enable }
    $deferDisabled=($shouldRun -and [int]$start.Value -eq 4)
    $initial=if ($deferDisabled) { 3 } else { [int]$start.Value }
    $mode=switch ($initial) { 2 {'Automatic'} 3 {'Manual'} 4 {'Disabled'} default { throw 'Invalid Windows Search startup setting.' } }
    Set-Service -Name 'WSearch' -StartupType $mode -ErrorAction Stop
    try {
        Set-TaC9RpsSearchDelayedStart $delayedEnabled
        Set-TaC9RpsRegistry $path 'DelayedAutoStart' $delayed
        $service=Get-Service -Name 'WSearch' -ErrorAction Stop
        if ($shouldRun -and [string]$service.Status -ne 'Running') {
            $service.Start()
            $service.WaitForStatus([ServiceProcess.ServiceControllerStatus]::Running,[TimeSpan]::FromSeconds(15))
        } elseif (-not $shouldRun -and [string]$service.Status -ne 'Stopped') {
            Stop-Service -Name 'WSearch' -ErrorAction Stop
            $service.WaitForStatus([ServiceProcess.ServiceControllerStatus]::Stopped,[TimeSpan]::FromSeconds(15))
        }
    } finally {
        if ($deferDisabled) { Set-Service -Name 'WSearch' -StartupType Disabled -ErrorAction Stop }
    }
    $current=Get-TaC9RpsSearchService
    if ($null -eq $current -or [int]$current.Start.Value -ne [int]$start.Value -or $current.Running -ne $shouldRun -or $current.DelayedEnabled -ne $delayedEnabled -or ($current.DelayedAutoStart | ConvertTo-Json -Compress) -ne ($delayed | ConvertTo-Json -Compress)) { throw 'Windows Search settings or running state did not verify.' }
}

function Initialize-TaC9RpsMapsStartup {
    if ('TaC9.ReviewedMapsStartup' -as [type]) { return }
    Add-Type -TypeDefinition @'
using System;
using System.ComponentModel;
using System.Runtime.InteropServices;
namespace TaC9 { public static class ReviewedMapsStartup {
 [DllImport("advapi32.dll",CharSet=CharSet.Unicode,SetLastError=true)] static extern IntPtr OpenSCManager(string machine,string database,uint access);
 [DllImport("advapi32.dll",CharSet=CharSet.Unicode,SetLastError=true)] static extern IntPtr OpenService(IntPtr manager,string name,uint access);
 [DllImport("advapi32.dll",SetLastError=true)] static extern bool ChangeServiceConfig2(IntPtr service,uint level,ref int value);
 [DllImport("advapi32.dll",SetLastError=true)] static extern bool QueryServiceConfig2(IntPtr service,uint level,out int value,uint size,out uint needed);
 [DllImport("advapi32.dll")] static extern bool CloseServiceHandle(IntPtr handle);
 static bool Access(bool change,bool wanted) {
  IntPtr manager=OpenSCManager(null,null,1); if(manager==IntPtr.Zero) throw new Win32Exception(Marshal.GetLastWin32Error());
  try { IntPtr service=OpenService(manager,"MapsBroker",change?3u:1u); if(service==IntPtr.Zero) throw new Win32Exception(Marshal.GetLastWin32Error());
   try { int value=wanted?1:0; if(change&&!ChangeServiceConfig2(service,3,ref value)) throw new Win32Exception(Marshal.GetLastWin32Error());
    uint needed; if(!QueryServiceConfig2(service,3,out value,4,out needed)) throw new Win32Exception(Marshal.GetLastWin32Error());
    if(change&&(value!=0)!=wanted) throw new InvalidOperationException("Downloaded Maps delayed startup did not verify."); return value!=0;
   } finally { CloseServiceHandle(service); }
  } finally { CloseServiceHandle(manager); }
 }
 public static bool GetDelayed() { return Access(false,false); }
 public static void SetDelayed(bool value) { Access(true,value); }
} }
'@ -ErrorAction Stop
}

function Get-TaC9RpsMapsDelayedStart { Initialize-TaC9RpsMapsStartup; return [TaC9.ReviewedMapsStartup]::GetDelayed() }
function Set-TaC9RpsMapsDelayedStart { param([bool]$Enabled) Initialize-TaC9RpsMapsStartup; [TaC9.ReviewedMapsStartup]::SetDelayed($Enabled) }

function Get-TaC9RpsMapsService {
    $services=@(Get-Service -ErrorAction Stop | Where-Object { $_.Name -eq 'MapsBroker' })
    if ($services.Count -eq 0) { return $null }
    if ($services.Count -ne 1 -or @('Running','Stopped') -notcontains [string]$services[0].Status) { throw 'Downloaded Maps service state could not be captured.' }
    $path='HKLM:\SYSTEM\CurrentControlSet\Services\MapsBroker'
    $start=Get-TaC9RpsRegistry $path 'Start'
    if (-not $start.Exists -or $start.Kind -ne 'DWord' -or @(2,3,4) -notcontains [int]$start.Value -or [int]$services[0].StartType -ne [int]$start.Value) { throw 'Downloaded Maps startup configuration could not be verified.' }
    [pscustomobject]@{ Name='MapsBroker'; Start=$start; DelayedAutoStart=(Get-TaC9RpsRegistry $path 'DelayedAutoStart'); DelayedEnabled=[bool](Get-TaC9RpsMapsDelayedStart); Live=$true; Running=([string]$services[0].Status -eq 'Running') }
}

function Set-TaC9RpsMapsService {
    param($Operation,[bool]$Restore)
    if ($Operation.Name -ne 'MapsBroker' -or [int]$Operation.Target -ne 3) { throw 'Unauthorized Downloaded Maps operation.' }
    # SCM startup changes preserve triggers. Apply never starts/stops MapsBroker.
    if ($Restore) { Set-TaC9RpsService $Operation $true }
    else { Set-Service -Name 'MapsBroker' -StartupType Manual -ErrorAction Stop }
    Set-TaC9RpsMapsDelayedStart ([bool]$Operation.Before.DelayedEnabled)
    Set-TaC9RpsRegistry 'HKLM:\SYSTEM\CurrentControlSet\Services\MapsBroker' 'DelayedAutoStart' $Operation.Before.DelayedAutoStart
    $after=Get-TaC9RpsMapsService
    $target=if ($Restore) { [int]$Operation.Before.Start.Value } else { 3 }
    if ($null -eq $after -or [int]$after.Start.Value -ne $target -or $after.DelayedEnabled -ne $Operation.Before.DelayedEnabled -or ($after.DelayedAutoStart | ConvertTo-Json -Compress) -ne ($Operation.Before.DelayedAutoStart | ConvertTo-Json -Compress) -or ($Restore -and $after.Running -ne $Operation.Before.Running)) { throw 'Downloaded Maps startup or restored running state did not verify.' }
}

function Get-TaC9RpsRegistrySupport {
    param($Platform,$Warnings)
    $windows=([bool]$platform.KnownWindows -and [int]$platform.Build -ge 10240)
    $enterprise=([string]$platform.Edition -match '^(Enterprise|EnterpriseS|EnterpriseG|EnterpriseGN|EnterpriseSN|EnterpriseN|Education|EducationN|IoTEnterprise|IoTEnterpriseS|IoTEnterpriseK)$')
    $professional=([string]$platform.Edition -match '^(Professional|ProfessionalN|ProfessionalEducation|ProfessionalEducationN|ProfessionalWorkstation|ProfessionalWorkstationN)$')
    $homeEdition=([string]$platform.Edition -match '^Core(N|SingleLanguage|CountrySpecific)?$')
    $policyEdition=($enterprise -or $professional)
    $windows11=($windows -and [int]$platform.Build -ge 22000)
    $recallPolicy=($windows11 -and $policyEdition -and ([int]$platform.Build -gt 26100 -or ([int]$platform.Build -eq 26100 -and [int]$platform.Revision -ge 3915)))
    $brave=$null; $notepad=$null
    try { $brave=Get-TaC9RpsBraveVersion } catch { $Warnings.Add('Brave reporting skipped: installed stable version could not be verified. ' + $_.Exception.Message) }
    try { if ($windows11 -and [int]$platform.Build -ge 22621) { $notepad=Get-TaC9RpsNotepadVersion } } catch { $Warnings.Add('Notepad AI preference skipped: current-user app version could not be verified. ' + $_.Exception.Message) }
    return @{
        Windows10=$windows
        Consumer=($windows -and $enterprise -and [int]$platform.Build -ge 14393)
        Location=($windows -and $policyEdition)
        WidgetsPolicy=($windows11 -and $policyEdition)
        WidgetsHome=($windows11 -and $homeEdition)
        Brave=($null -ne $brave -and [version]$brave -ge [version]'1.83')
        Notepad=($null -ne $notepad -and [version]$notepad -ge [version]'11.2503.16.0')
        RecallPolicy=$recallPolicy
    }
}

function Get-TaC9RpsRequirementReason {
    param([string]$Requirement)
    switch ($Requirement) {
        'Windows10' { 'a supported Windows client version was not confirmed' }
        'Consumer' { 'this policy requires a supported Enterprise, Education or IoT Enterprise edition' }
        'Location' { 'a Windows edition supporting this policy was not confirmed; the existing location service choice is separate' }
        'WidgetsPolicy' { 'Widgets policy support requires Windows 11 Pro, Enterprise, Education or IoT Enterprise' }
        'WidgetsHome' { 'the hide-button fallback applies only to Windows 11 Home' }
        'Brave' { 'installed stable Brave 1.83 or later was not confirmed' }
        'Notepad' { 'Windows 11 build 22621+ and installed Notepad 11.2503.16.0+ were not confirmed' }
        'RecallPolicy' { 'supported edition and Windows 11 build 26100.3915+ were not confirmed' }
    }
}

function Get-TaC9RpsAdvancedRegistryDefinitions {
    $kernel='HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\kernel'
    @(
        @{Id='advanced-csrss'; Path='HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Image File Execution Options\csrss.exe\PerfOptions'; Name='CpuPriorityClass'; Value=2; Label='CSRSS CPU priority: Normal'}
        @{Id='advanced-interrupt-steering'; Path=$kernel; Name='InterruptSteeringDisabled'; Value=1; Label='Disable interrupt steering'}
        @{Id='advanced-threaded-dpc'; Path=$kernel; Name='ThreadDpcEnable'; Value=0; Label='Threaded DPC: Disabled'}
        @{Id='advanced-page-lock'; Path='HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Memory Management'; Name='IOPageLockLimit'; Value=$null; Label='I/O page lock limit: Windows default'}
    )
}

function Get-TaC9RpsTscPolicy {
    $output=Invoke-TaC9RpsNative 'bcdedit.exe' @('/enum','{current}','/v')
    # With /v the first field of the selected boot entry identifies the actual
    # loader. The localized display name of that field is immaterial.
    $entry=[regex]::Match($output,'(?im)^-+\s*[\r\n]+[^\r\n{]*?(\{[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}\})[ \t]*\r?$')
    if (-not $entry.Success) { throw 'Windows did not identify the current boot entry.' }
    $line=[regex]::Matches($output,'(?im)^[ \t]*tscsyncpolicy\b([^\r\n]*)')
    $mode='Inherited'
    if ($line.Count) {
        $mode=$line[0].Groups[1].Value.Trim()
        if ($line.Count -ne 1 -or $mode -notin @('Default','Legacy','Enhanced')) { throw 'Windows returned an unrecognized TSC sync policy.' }
    }
    [pscustomobject]@{Entry=$entry.Groups[1].Value; Mode=$mode}
}

function Set-TaC9RpsTscPolicy {
    param($Operation,[bool]$Restore)
    $before=$Operation.Before
    $target=if ($Restore) { $before.Mode } else { 'Enhanced' }
    $live=Get-TaC9RpsTscPolicy
    if ($live.Entry -ne $before.Entry) { throw 'The active Windows boot entry differs from the saved entry.' }
    if ($live.Mode -eq $target) { return }
    if ($target -eq 'Inherited') {
        $null=Invoke-TaC9RpsNative 'bcdedit.exe' @('/deletevalue',$live.Entry,'tscsyncpolicy')
    } else {
        $null=Invoke-TaC9RpsNative 'bcdedit.exe' @('/set',$live.Entry,'tscsyncpolicy',$target)
    }
    $verified=Get-TaC9RpsTscPolicy
    if ($verified.Entry -ne $live.Entry -or $verified.Mode -ne $target) { throw 'Windows did not confirm the requested TSC sync policy.' }
    [pscustomobject]@{RestartRequired=$true; Verified=$true; State='OK'}
}

function Add-TaC9RpsAdvancedSettings {
    param($Operations,$Warnings)
    foreach ($definition in Get-TaC9RpsAdvancedRegistryDefinitions) {
        try {
            $before=Get-TaC9RpsRegistry $definition.Path $definition.Name
            Assert-TaC9RpsRegistryState $before
            $Operations.Add([pscustomobject]@{
                Id=$definition.Id; Type='AdvancedRegistry'; Label=$definition.Label; Before=$before
                Path=$definition.Path; Name=$definition.Name
            })
        } catch { $Warnings.Add($definition.Label + ': original registry state could not be saved. ' + $_.Exception.Message) }
    }
    try {
        $before=Get-TaC9RpsTscPolicy
        $Operations.Add([pscustomobject]@{Id='advanced-tsc-sync'; Type='TscSyncPolicy'; Label='TSC sync policy: Enhanced'; Before=$before})
    } catch { $Warnings.Add('TSC sync policy skipped: ' + $_.Exception.Message) }
}

function Add-TaC9RpsReviewedAdditions {
    param($Operations,$Warnings)
    $platform=Get-TaC9RpsPlatform
    $supported=Get-TaC9RpsRegistrySupport $platform $Warnings
    if ($supported.Windows10) { Add-TaC9RpsAdvancedSettings $Operations $Warnings }
    else { $Warnings.Add('Advanced CPU, kernel and boot settings skipped because a supported Windows version could not be confirmed.') }
    $recallPolicy=$supported.RecallPolicy
    foreach ($entry in @(Get-TaC9RpsReviewedRegistryDefinitions)) {
        if (-not $supported[$entry.Requirement]) {
            # Home's hide-button fallback and policy are alternatives, not failures.
            if (($entry.Requirement -eq 'WidgetsHome' -and $supported.WidgetsPolicy) -or ($entry.Requirement -eq 'WidgetsPolicy' -and $supported.WidgetsHome)) { continue }
            $reason=Get-TaC9RpsRequirementReason $entry.Requirement
            $Warnings.Add($entry.Label + ': skipped because ' + $reason + '.')
            continue
        }
        $Operations.Add([pscustomobject]@{ Id=('reviewed-registry-' + $Operations.Count); Type='Registry'; Label=$entry.Label; Path=$entry.Path; Name=$entry.Name; Before=(Get-TaC9RpsRegistry $entry.Path $entry.Name); After=[pscustomobject]@{ Exists=$true; Kind='DWord'; Value=$entry.Value } })
    }
    $environmentPath='HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Environment'
    $Operations.Add([pscustomobject]@{ Id='powershell-telemetry'; Type='Environment'; Label='PowerShell telemetry opt-out for new sessions'; Path=$environmentPath; Name='POWERSHELL_TELEMETRY_OPTOUT'; Before=(Get-TaC9RpsRegistry $environmentPath 'POWERSHELL_TELEMETRY_OPTOUT'); After=[pscustomobject]@{ Exists=$true; Kind='String'; Value='1' } })
    $userEnvironment=Get-TaC9RpsRegistry 'HKCU:\Environment' 'POWERSHELL_TELEMETRY_OPTOUT'
    if ($userEnvironment.Exists) {
        $Operations.Add([pscustomobject]@{ Id='powershell-telemetry-user'; Type='Environment'; Label='PowerShell telemetry opt-out: existing user override'; Path='HKCU:\Environment'; Name='POWERSHELL_TELEMETRY_OPTOUT'; Before=$userEnvironment; After=[pscustomobject]@{ Exists=$true; Kind='String'; Value='1' } })
    }
    try {
        $animation=@(Get-TaC9RpsAnimation)
        if ($animation.Count -ne 2 -or [int]$animation[0] -ne 8 -or @(0,1) -notcontains [int]$animation[1]) { throw 'The animation API returned an unsupported state.' }
        $Operations.Add([pscustomobject]@{ Id='window-animation'; Type='Animation'; Label='Window minimize and maximize animations off'; Before=$animation; After=@(8,0); RegistryBefore=(Get-TaC9RpsRegistry 'HKCU:\Control Panel\Desktop\WindowMetrics' 'MinAnimate') })
    } catch { $Warnings.Add('Window animation preference skipped: ' + $_.Exception.Message) }
    try {
        $maps=Get-TaC9RpsMapsService
        if ($null -eq $maps) { $Warnings.Add('Downloaded Maps service is not installed; its startup preference was skipped.') }
        else { $Operations.Add([pscustomobject]@{ Id='maps-service'; Type='MapsService'; Label='Downloaded Maps service: Manual, on demand'; Name='MapsBroker'; Target=3; Before=$maps }) }
    } catch { $Warnings.Add('Downloaded Maps startup preference skipped: ' + $_.Exception.Message) }
    if ($recallPolicy) {
        $Warnings.Add('Recall history: turning off snapshot saving by policy can delete existing Recall snapshots. Restore returns the policy to its previous setting. Windows cannot recover deleted snapshot history.')
    }
    return $false
}

function Get-TaC9RpsRss {
    if (-not (Get-Command Get-NetAdapterRss -ErrorAction SilentlyContinue)) { return }
    foreach ($adapter in @(Get-NetAdapter -Physical -ErrorAction Stop)) {
        if ($adapter.Virtual -or -not $adapter.HardwareInterface) { continue }
        try {
            $rss=Get-NetAdapterRss -Name $adapter.Name -ErrorAction Stop
            if ($null -eq $rss -or $null -eq $rss.Enabled -or [int]$rss.NumberOfReceiveQueues -lt 1) { continue }
            [pscustomobject]@{ Guid=[string]$adapter.InterfaceGuid; Name=[string]$adapter.Name; Enabled=[bool]$rss.Enabled }
        } catch { continue }
    }
}

function Set-TaC9RpsRss {
    param([string]$Guid,[bool]$Enabled)
    $adapter=@(Get-NetAdapter -Physical -ErrorAction Stop | Where-Object { [string]$_.InterfaceGuid -eq $Guid -and $_.HardwareInterface -and -not $_.Virtual })
    if ($adapter.Count -ne 1) { throw 'The original physical RSS adapter is no longer available.' }
    Set-NetAdapterRss -Name $adapter[0].Name -Enabled $Enabled -ErrorAction Stop
    $current=Get-NetAdapterRss -Name $adapter[0].Name -ErrorAction Stop
    if ([bool]$current.Enabled -ne $Enabled) { throw 'RSS verification failed.' }
}

function Get-TaC9RpsNaglePath {
    param([string]$Guid)
    $parsed=[guid]::Parse($Guid)
    if ($parsed -eq [guid]::Empty) { throw 'Invalid network adapter identity.' }
    return ('HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip\Parameters\Interfaces\' + $parsed.ToString('B'))
}

function Get-TaC9RpsNagle {
    $seen=@{}
    foreach ($adapter in @(Get-NetAdapter -Physical -ErrorAction Stop)) {
        if ($adapter.Virtual -or -not $adapter.HardwareInterface) { continue }
        $guid=([guid]::Parse([string]$adapter.InterfaceGuid)).ToString('D')
        $path=Get-TaC9RpsNaglePath $guid
        if ($seen.ContainsKey($guid)) { continue }
        $seen[$guid]=$true
        foreach ($name in @('TcpAckFrequency','TCPNoDelay')) {
            [pscustomobject]@{ Id=('nagle-' + $guid + '-' + $name); Type='Nagle'; Label=('Disable Nagle Buffering: ' + $adapter.Name + ' / ' + $name); Guid=$guid; Path=$path; Name=$name; Before=(Get-TaC9RpsRegistry $path $name); After=[pscustomobject]@{ Exists=$true; Kind='DWord'; Value=1 } }
        }
    }
}

function Assert-TaC9RpsNagle {
    param($Operation)
    $guid=([guid]::Parse([string]$Operation.Guid)).ToString('D')
    if (@('TcpAckFrequency','TCPNoDelay') -notcontains $Operation.Name -or $Operation.Path -ne (Get-TaC9RpsNaglePath $guid) -or $Operation.Id -ne ('nagle-' + $guid + '-' + $Operation.Name)) { throw 'Out-of-scope Nagle target in restore record.' }
    Assert-TaC9RpsRegistryState $Operation.Before
    Assert-TaC9RpsRegistryState $Operation.After
    if (-not $Operation.After.Exists -or $Operation.After.Kind -ne 'DWord' -or [int]$Operation.After.Value -ne 1) { throw 'Invalid Nagle target.' }
}

function Set-TaC9RpsNagle {
    param($Operation,[bool]$Restore=$false)
    Assert-TaC9RpsNagle $Operation
    $guid=[guid]::Parse([string]$Operation.Guid)
    $adapter=@(Get-NetAdapter -Physical -ErrorAction Stop | Where-Object { $_.HardwareInterface -and -not $_.Virtual -and [guid]::Parse([string]$_.InterfaceGuid) -eq $guid })
    if ($adapter.Count -ne 1) { throw 'The original physical network adapter is no longer available.' }
    $state=if ($Restore) { $Operation.Before } else { $Operation.After }
    Set-TaC9RpsRegistry (Get-TaC9RpsNaglePath $guid.ToString('D')) $Operation.Name $state
    return [pscustomobject]@{ Verified=$true; RestartRequired=$true }
}

function Get-TaC9RpsTrim {
    $output=Invoke-TaC9RpsNative 'fsutil.exe' @('behavior','query','DisableDeleteNotify')
    foreach ($fileSystem in @('NTFS','ReFS')) {
        $match=[regex]::Match($output, '(?im)^\s*' + $fileSystem + '\s+DisableDeleteNotify\s*=\s*([01])\b')
        if ($match.Success) { [pscustomobject]@{ FileSystem=$fileSystem; Disabled=[int]$match.Groups[1].Value } }
    }
}

function Set-TaC9RpsTrim {
    param([ValidateSet('NTFS','ReFS')][string]$FileSystem,[ValidateRange(0,1)][int]$Disabled)
    $null=Invoke-TaC9RpsNative 'fsutil.exe' @('behavior','set','DisableDeleteNotify',$FileSystem,[string]$Disabled)
    $current=@(Get-TaC9RpsTrim | Where-Object { $_.FileSystem -eq $FileSystem })
    if ($current.Count -ne 1 -or [int]$current[0].Disabled -ne $Disabled) { throw "TRIM notification verification failed: $FileSystem" }
}

function Get-TaC9RpsPower {
    param([string]$Directory)
    $guid='ff7a1d3e-da0a-4d65-8c24-e3cd43a9ab68'
    $activeOutput=Invoke-TaC9RpsNative 'powercfg.exe' @('/getactivescheme')
    $active=[regex]::Match($activeOutput,'(?i)[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}').Value
    if (-not $active) { throw 'The active power scheme could not be captured.' }
    $list=Invoke-TaC9RpsNative 'powercfg.exe' @('/list')
    $exists=$list -match [regex]::Escape($guid)
    $export=''; $hash=''
    if ($exists) {
        $export=Join-Path $Directory 'previous-v2.pow'
        $null=Invoke-TaC9RpsNative 'powercfg.exe' @('/export',$export,$guid)
        if (-not (Test-Path -LiteralPath $export -PathType Leaf)) { throw 'The existing V2 power plan could not be backed up.' }
        $hash=Get-TaC9RpsHash $export
    }
    [pscustomobject]@{ ActiveGuid=$active; Existing=[bool]$exists; ExportFile=$(if ($exists) { 'previous-v2.pow' } else { '' }); ExportHash=$hash }
}

function Set-TaC9RpsPower {
    param($Operation,[string]$Directory,[bool]$Restore)
    $guid='ff7a1d3e-da0a-4d65-8c24-e3cd43a9ab68'
    $temporary=[guid]::NewGuid().ToString()
    $temporaryCreated=$false
    $currentOutput=Invoke-TaC9RpsNative 'powercfg.exe' @('/getactivescheme')
    $current=[regex]::Match($currentOutput,'(?i)[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}').Value
    if (-not $current) { throw 'The active power scheme cannot be identified.' }
    try {
        if ($Restore) {
            # A temporary copy lets Windows delete/replace an active fixed V2 scheme.
            $null=Invoke-TaC9RpsNative 'powercfg.exe' @('/duplicatescheme',$current,$temporary)
        } else {
            if ((Get-TaC9RpsHash $Operation.Source) -ne $Operation.SourceHash) { throw 'The packaged power plan changed after preparation.' }
            $null=Invoke-TaC9RpsNative 'powercfg.exe' @('/import',$Operation.Source,$temporary)
        }
        $temporaryCreated=$true
        if (-not $Restore) { Set-TaC9RpsCpuPowerValues $temporary }
        $null=Invoke-TaC9RpsNative 'powercfg.exe' @('/query',$temporary)
        $null=Invoke-TaC9RpsNative 'powercfg.exe' @('/setactive',$temporary)
        $list=Invoke-TaC9RpsNative 'powercfg.exe' @('/list')
        if ($list -match [regex]::Escape($guid)) { $null=Invoke-TaC9RpsNative 'powercfg.exe' @('/delete',$guid) }
        if ($Restore) {
            if ($Operation.Before.Existing) {
                $export=Join-Path $Directory 'previous-v2.pow'
                if ((Get-TaC9RpsHash $export) -ne $Operation.Before.ExportHash) { throw 'The power plan backup failed its integrity check.' }
                $null=Invoke-TaC9RpsNative 'powercfg.exe' @('/import',$export,$guid)
            }
            $target=[string]$Operation.Before.ActiveGuid
        } else {
            $null=Invoke-TaC9RpsNative 'powercfg.exe' @('/import',$Operation.Source,$guid)
            $null=Invoke-TaC9RpsNative 'powercfg.exe' @('/changename',$guid,'TaC-_-9 Power Plan V2')
            Set-TaC9RpsCpuPowerValues $guid
            $target=$guid
        }
        $null=Invoke-TaC9RpsNative 'powercfg.exe' @('/setactive',$target)
        $check=Invoke-TaC9RpsNative 'powercfg.exe' @('/getactivescheme')
        if ($check -notmatch [regex]::Escape($target)) { throw 'Power plan activation did not verify.' }
    } catch {
        $originalError=$_
        if (-not $Restore) {
            try { Set-TaC9RpsPower -Operation $Operation -Directory $Directory -Restore $true }
            catch { throw "Power plan apply failed: $originalError. Rollback also needs attention: $_" }
        } else {
            # Keep a working active temporary plan if restoring the original fails.
            try { $null=Invoke-TaC9RpsNative 'powercfg.exe' @('/setactive',$current) } catch {}
        }
        throw $originalError
    } finally {
        if ($temporaryCreated) {
            $activeNow=Invoke-TaC9RpsNative 'powercfg.exe' @('/getactivescheme')
            if ($activeNow -notmatch [regex]::Escape($temporary)) { $null=Invoke-TaC9RpsNative 'powercfg.exe' @('/delete',$temporary) }
        }
    }
}

function Set-TaC9RpsCpuPowerValues {
    param([string]$Guid)
    # Preserve the existing V2 card's CPU bounds. Its complete packaged plan has
    # the AC values but omits DC indices; importing alone does not establish DC.
    $processor='54533251-82be-4824-96c1-47b60b740d00'
    foreach ($pair in @(@('893dee8e-2bef-41e0-89c6-b55d0929964c',5),@('bc5038f7-23e0-4960-96da-33abaf5935ec',100))) {
        foreach ($source in @('/setacvalueindex','/setdcvalueindex')) { $null=Invoke-TaC9RpsNative 'powercfg.exe' @($source,$Guid,$processor,[string]$pair[0],[string]$pair[1]) }
        $output=Invoke-TaC9RpsNative 'powercfg.exe' @('/qh',$Guid,$processor,[string]$pair[0])
        $values=@([regex]::Matches($output,'(?im)0x([0-9a-f]+)\s*$') | ForEach-Object { [Convert]::ToInt32($_.Groups[1].Value,16) })
        if ($values.Count -ne 5 -or $values[3] -ne [int]$pair[1] -or $values[4] -ne [int]$pair[1]) { throw 'Power Plan V2 CPU bounds failed verification.' }
    }
}

function Get-TaC9RpsDisplayDefaultDefinitions {
    [pscustomobject]@{ Path='HKLM:\SOFTWARE\Microsoft\Windows\Dwm'; Name='OverlayTestMode'; Label='Restore default MPO behavior' }
    foreach ($name in @('GameDVR_FSEBehaviorMode','GameDVR_FSEBehavior','GameDVR_HonorUserFSEBehaviorMode','GameDVR_DXGIHonorFSEWindowsCompatible','GameDVR_EFSEFeatureFlags')) {
        [pscustomobject]@{ Path='HKCU:\System\GameConfigStore'; Name=$name; Label=('Remove fullscreen override: ' + $name) }
    }
}

function Get-TaC9RpsFullscreenLayerPaths {
    'HKCU:\Software\Microsoft\Windows NT\CurrentVersion\AppCompatFlags\Layers'
    'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\AppCompatFlags\Layers'
}

function Convert-TaC9RpsFullscreenLayerState {
    param($State)
    Assert-TaC9RpsRegistryState $State
    if (-not $State.Exists -or @('String','ExpandString') -notcontains [string]$State.Kind) { return $State }
    $tokens=@(([string]$State.Value -split '\s+') | Where-Object { $_ })
    if ($tokens -notcontains 'DISABLEDXMAXIMIZEDWINDOWEDMODE') { return $State }
    $remaining=@($tokens | Where-Object { $_ -ine 'DISABLEDXMAXIMIZEDWINDOWEDMODE' })
    if (@($remaining | Where-Object { $_ -notmatch '^[~^]+$' }).Count -eq 0) {
        return [pscustomobject]@{ Exists=$false; Kind=''; Value=$null }
    }
    [pscustomobject]@{ Exists=$true; Kind=[string]$State.Kind; Value=($remaining -join ' ') }
}

function Get-TaC9RpsFullscreenLayerEntries {
    foreach ($path in @(Get-TaC9RpsFullscreenLayerPaths)) {
        try { $key=Get-Item -LiteralPath $path -ErrorAction Stop }
        catch [System.Management.Automation.ItemNotFoundException] { continue }
        try { $names=@($key.GetValueNames()) } finally { $key.Close() }
        foreach ($name in $names) {
            if ($name -notmatch '(?i)\.exe$') { continue }
            $before=Get-TaC9RpsRegistry $path $name
            $after=Convert-TaC9RpsFullscreenLayerState $before
            if (($before | ConvertTo-Json -Compress -Depth 8) -ceq ($after | ConvertTo-Json -Compress -Depth 8)) { continue }
            [pscustomobject]@{ Path=$path; Name=$name; Before=$before; After=$after }
        }
    }
}

function Add-TaC9RpsDisplayDefaults {
    param($Operations)
    $restartRequired=$false
    # Capture these on EVERY Apply, including when an older tool has reintroduced
    # overrides since the last run. Absent values remain successful no-ops.
    foreach ($entry in @(Get-TaC9RpsDisplayDefaultDefinitions)) {
        $before=Get-TaC9RpsRegistry $entry.Path $entry.Name
        $Operations.Add([pscustomobject]@{ Id=('display-default-' + $entry.Name); Type='Registry'; Label=$entry.Label; Path=$entry.Path; Name=$entry.Name; Before=$before; After=[pscustomobject]@{ Exists=$false; Kind=''; Value=$null } })
        $restartRequired=$restartRequired -or $before.Exists
    }
    $entries=@(Get-TaC9RpsFullscreenLayerEntries)
    # A group keeps large game libraries within the existing operation limit.
    # Exact previous strings/types are sealed in the same backup as other tweaks.
    $Operations.Add([pscustomobject]@{ Id='fullscreen-app-overrides'; Type='FullscreenLayers'; Label='Restore per-app fullscreen optimization defaults'; Entries=$entries })
    return ($restartRequired -or $entries.Count -gt 0)
}

function Assert-TaC9RpsFullscreenLayers {
    param($Operation)
    if ($Operation.Id -ne 'fullscreen-app-overrides' -or $Operation.Type -ne 'FullscreenLayers' -or $null -eq $Operation.PSObject.Properties['Entries'] -or @($Operation.Entries).Count -gt 4096) { throw 'Invalid fullscreen compatibility snapshot.' }
    $paths=@(Get-TaC9RpsFullscreenLayerPaths)
    $seen=@{}
    foreach ($entry in @($Operation.Entries)) {
        if ($null -eq $entry -or $paths -notcontains [string]$entry.Path -or [string]$entry.Name -notmatch '(?i)\.exe$' -or [string]$entry.Name -match '\x00') { throw 'Out-of-scope fullscreen compatibility target.' }
        $identity=$entry.Path + '|' + $entry.Name
        if ($seen.ContainsKey($identity)) { throw 'Duplicate fullscreen compatibility target.' }
        $seen[$identity]=$true
        Assert-TaC9RpsRegistryState $entry.Before
        Assert-TaC9RpsRegistryState $entry.After
        if (-not $entry.Before.Exists -or @('String','ExpandString') -notcontains [string]$entry.Before.Kind) { throw 'Invalid fullscreen compatibility value type.' }
        $expected=Convert-TaC9RpsFullscreenLayerState $entry.Before
        $expectedJson=$expected | ConvertTo-Json -Compress -Depth 8
        if ($expectedJson -ceq ($entry.Before | ConvertTo-Json -Compress -Depth 8) -or $expectedJson -cne ($entry.After | ConvertTo-Json -Compress -Depth 8)) { throw 'Fullscreen cleanup must remove only the fullscreen-disable flag.' }
    }
}

function Set-TaC9RpsFullscreenLayers {
    param($Operation,[bool]$Restore=$false)
    Assert-TaC9RpsFullscreenLayers $Operation
    $failures=New-Object Collections.Generic.List[string]
    foreach ($entry in @($Operation.Entries)) {
        try {
            $state=if ($Restore) { $entry.Before } else { $entry.After }
            Set-TaC9RpsRegistry $entry.Path $entry.Name $state
        } catch { $failures.Add($entry.Name + ': ' + $_.Exception.Message) }
    }
    if ($failures.Count -gt 0) { throw ($failures -join '; ') }
    if (@($Operation.Entries).Count -gt 0) { return [pscustomobject]@{ State='OK'; Verified=$true; RestartRequired=$true } }
}

function Get-TaC9RpsTweakDefinitions {
    param($Platform)
    $plan=Get-TaC9ReviewedPersonalSettingsPlan -EditionID $Platform.Edition
    $entries=@($plan.Registry) + @(Get-TaC9RpsReviewedRegistryDefinitions | Where-Object Requirement -ne 'RecallPolicy') + @(Get-TaC9RpsDisplayDefaultDefinitions)
    $groups=[ordered]@{}
    foreach ($entry in $entries) {
        $name=[string]$entry.Name
        $id=$name.ToLowerInvariant()
        if ($entry.Path -like '*\GameBar') { $id='game-mode' }
        elseif ($name -eq 'Enabled') {
            if ($entry.Path -like '*\AdvertisingInfo') { $id='advertising-id' }
            elseif ($entry.Path -like '*\TIPC') { $id='typing-improvement' }
            else { throw 'An individual registry tweak needs a unique identifier.' }
        }
        $remove=$null -eq $entry.PSObject.Properties['Value']
        $requirement=if ($entry.PSObject.Properties['Requirement']) { [string]$entry.Requirement } else { 'Windows10' }
        if (-not $groups.Contains($id)) {
            $category=if ($remove) { 'Display defaults' }
                elseif ($name -match '^Brave|DisableAIFeatures') { 'Apps' }
                elseif ($id -eq 'game-mode' -or $name -in @('HiberbootEnabled','SystemResponsiveness','QueuedPresentLimit','IoLatencyCap','TaskbarAnimations','AllowNewsAndInterests','TaskbarDa')) { 'Windows' }
                elseif ($name -eq 'DODownloadMode') { 'Windows Update' }
                else { 'Privacy' }
            $groups[$id]=[pscustomobject]@{ id=$id; label=[string]$entry.Label; category=$category; requirement=$requirement; targets=@() }
        }
        $after=if ($remove) { [pscustomobject]@{ Exists=$false; Kind=''; Value=$null } }
            else { [pscustomobject]@{ Exists=$true; Kind=[string]$entry.Kind; Value=$entry.Value } }
        $groups[$id].targets += [pscustomobject]@{ path=[string]$entry.Path; name=$name; after=$after }
    }
    return $groups.Values
}

function Get-TaC9RpsTweakBackupPath {
    $sid=(Get-TaC9RpsIdentity).UserSid
    if ($sid -notmatch '^S-1-(\d+-)*\d+$') { throw 'Unable to identify the current Windows user.' }
    return ('HKLM:\SOFTWARE\TaC9\PersonalTweakBackups\' + $sid)
}

function Read-TaC9RpsTweakBackup {
    param($Definition,[string]$BackupPath)
    $value=Get-TaC9RpsRegistry $BackupPath $Definition.id
    if (-not $value.Exists) { return $null }
    if ($value.Kind -ne 'String') { throw 'The saved original settings have an unexpected registry type.' }
    $record=$value.Value | ConvertFrom-Json -ErrorAction Stop
    if ($record.schema -ne 1 -or $record.id -cne $Definition.id -or $record.phase -notin @('Applying','Applied','Undoing') -or @($record.targets).Count -ne $Definition.targets.Count) { throw 'The saved original settings failed validation.' }
    for ($i=0; $i -lt $Definition.targets.Count; $i++) {
        $expected=$Definition.targets[$i]
        $saved=$record.targets[$i]
        if ($saved.path -ine $expected.path -or $saved.name -ine $expected.name) { throw 'The saved original settings refer to a different tweak.' }
        Assert-TaC9RpsRegistryState $saved.original
    }
    return $record
}

function Write-TaC9RpsTweakBackup {
    param($Definition,[string]$BackupPath,$Record)
    if ($null -eq $Record) { $state=[pscustomobject]@{ Exists=$false; Kind=''; Value=$null } }
    else { $state=[pscustomobject]@{ Exists=$true; Kind='String'; Value=($Record | ConvertTo-Json -Compress -Depth 12) } }
    Set-TaC9RpsRegistry $BackupPath $Definition.id $state
}

function Test-TaC9RpsTweakStateEqual {
    param($Left,$Right)
    if ($Left.Exists -ne $Right.Exists) { return $false }
    if (-not $Left.Exists) { return $true }
    return ($Left.Kind -eq $Right.Kind -and (ConvertTo-Json -InputObject $Left.Value -Compress) -ceq (ConvertTo-Json -InputObject $Right.Value -Compress))
}

function Get-TaC9RpsTweakLiveTargets {
    param($Definition)
    foreach ($target in $Definition.targets) {
        $current=Get-TaC9RpsRegistry $target.path $target.name
        Assert-TaC9RpsRegistryState $current
        [pscustomobject]@{ path=$target.path; name=$target.name; original=$current }
    }
}

function Test-TaC9RpsTweakMatches {
    param($Definition,$Live)
    for ($i=0; $i -lt $Definition.targets.Count; $i++) {
        if (-not (Test-TaC9RpsTweakStateEqual $Live[$i].original $Definition.targets[$i].after)) { return $false }
    }
    return $true
}

function Set-TaC9RpsTweakTargets {
    param($Definition,$Record,[bool]$Restore)
    for ($i=0; $i -lt $Definition.targets.Count; $i++) {
        # Paths and names always come from the installed Suite's definitions.
        $target=$Definition.targets[$i]
        $state=if ($Restore) { $Record.targets[$i].original } else { $target.after }
        Set-TaC9RpsRegistry $target.path $target.name $state
    }
}

function Get-TaC9RpsTweakCatalog {
    [CmdletBinding()]
    param([bool]$ValorantCompatible=$true,[ValidateSet('Enable','Disable','Keep')][string]$WindowsSearchChoice='Keep')
    $ErrorActionPreference='Stop'
    $platform=Get-TaC9RpsPlatform
    $warnings=New-Object Collections.Generic.List[string]
    $support=Get-TaC9RpsRegistrySupport $platform $warnings
    $backupPath=Get-TaC9RpsTweakBackupPath
    $writerSource='function Set-TaC9RpsRegistry {' + [Environment]::NewLine + (Get-Command Set-TaC9RpsRegistry -CommandType Function).Definition.Trim() + [Environment]::NewLine + '}'
    $rows=foreach ($definition in @(Get-TaC9RpsTweakDefinitions $platform)) {
        $available=[bool]$support[$definition.requirement]
        $reason=''
        $canUndo=$false
        $state='Available'
        try {
            $record=Read-TaC9RpsTweakBackup $definition $backupPath
            $live=@(Get-TaC9RpsTweakLiveTargets $definition)
            $matches=Test-TaC9RpsTweakMatches $definition $live
            $canUndo=$null -ne $record
            if (-not $available) { $state='Unavailable'; $reason=Get-TaC9RpsRequirementReason $definition.requirement }
            elseif ($canUndo -and $record.phase -ne 'Applied') { $state='Pending'; $reason='The last operation was interrupted. Retry it or restore the saved original.' }
            elseif ($matches) {
                $state='Applied'
                if (-not $canUndo) { $reason='Windows already has this setting. No original was saved by this individual control.' }
            }
            elseif ($canUndo) { $state='Changed'; $reason='Windows has changed since this tweak was applied. The original is available to restore.' }
        } catch { $available=$false; $canUndo=$false; $state='Unavailable'; $reason=$_.Exception.Message }
        # Show the same fixed arguments and registry writer that the engine uses.
        $applyLines=@()
        $undoLines=@('# $record is the validated original saved before this individual tweak was applied.')
        $descriptions=@()
        for ($i=0; $i -lt $definition.targets.Count; $i++) {
            $target=$definition.targets[$i]
            $argsText=" -Path '" + $target.path + "' -Name '" + $target.name + "' -State "
            if ($target.after.Exists) {
                $value=[int]$target.after.Value
                $literal='([pscustomobject]@{ Exists=$true; Kind=''DWord''; Value=' + $value + ' })'
                $descriptions += ($target.name + ' = ' + $value + ' (DWORD)')
            } else {
                $literal='([pscustomobject]@{ Exists=$false; Kind=''''; Value=$null })'
                $descriptions += ('Remove the ' + $target.name + ' override')
            }
            $applyLines += ('Set-TaC9RpsRegistry' + $argsText + $literal)
            $undoLines += ('Set-TaC9RpsRegistry' + $argsText + '$record.targets[' + $i + '].original')
        }
        [pscustomobject]@{
            id=$definition.id; label=$definition.label; category=$definition.category; description=($descriptions -join ', ')
            available=$available; canUndo=$canUndo; state=$state; reason=$reason
            applySource=(($applyLines + @('',$writerSource)) -join [Environment]::NewLine)
            undoSource=(($undoLines + @('',$writerSource)) -join [Environment]::NewLine)
        }
    }
    return [pscustomobject]@{ items=@($rows) }
}

function Invoke-TaC9RpsTweak {
    [CmdletBinding()]
    param([Parameter(Mandatory=$true)][string]$Id,[Parameter(Mandatory=$true)][ValidateSet('Apply','Undo','Restore')][string]$Mode,[bool]$ValorantCompatible=$true,[ValidateSet('Enable','Disable','Keep')][string]$WindowsSearchChoice='Keep')
    $ErrorActionPreference='Stop'
    $mutex=Enter-TaC9RpsWriteLock
    try {
        $platform=Get-TaC9RpsPlatform
        $matches=@(Get-TaC9RpsTweakDefinitions $platform | Where-Object id -ceq $Id)
        if ($matches.Count -ne 1) { throw 'Unknown Personal Settings tweak.' }
        $definition=$matches[0]
        $backupPath=Get-TaC9RpsTweakBackupPath
        $record=Read-TaC9RpsTweakBackup $definition $backupPath
        $applied=$Mode -eq 'Apply'
        $changed=$false
        if ($applied) {
            $warnings=New-Object Collections.Generic.List[string]
            $support=Get-TaC9RpsRegistrySupport $platform $warnings
            if (-not $support[$definition.requirement]) { throw (Get-TaC9RpsRequirementReason $definition.requirement) }
            $live=@(Get-TaC9RpsTweakLiveTargets $definition)
            if (Test-TaC9RpsTweakMatches $definition $live) {
                $message='Windows already has the selected setting.'
            } else {
                if ($null -eq $record) { $record=[pscustomobject]@{ schema=1; id=$Id; phase='Applying'; targets=$live } }
                $record.phase='Applying'
                Write-TaC9RpsTweakBackup $definition $backupPath $record
                Set-TaC9RpsTweakTargets $definition $record $false
                $changed=$true
                $message='The selected setting was applied and verified.'
            }
            if ($null -ne $record -and $record.phase -ne 'Applied') {
                $record.phase='Applied'
                Write-TaC9RpsTweakBackup $definition $backupPath $record
            }
            $state='Applied'
        } elseif ($null -eq $record) {
            $live=@(Get-TaC9RpsTweakLiveTargets $definition)
            $state=if (Test-TaC9RpsTweakMatches $definition $live) { 'Applied' } else { 'Available' }
            $message='No individual backup exists. No settings were changed.'
        } else {
            $record.phase='Undoing'
            Write-TaC9RpsTweakBackup $definition $backupPath $record
            Set-TaC9RpsTweakTargets $definition $record $true
            Write-TaC9RpsTweakBackup $definition $backupPath $null
            $record=$null
            $changed=$true
            $state='Available'
            $message='The original setting was restored and verified.'
        }
        $restartRequired=$changed -and $definition.category -eq 'Display defaults'
        return [pscustomobject]@{ success=$true; id=$Id; mode=$Mode; message=$message; state=$state; canUndo=($null -ne $record); restartRequired=$restartRequired }
    } finally { $mutex.ReleaseMutex(); $mutex.Dispose() }
}
 
function Get-TaC9RpsAllowedRegistry {
    $plan=Get-TaC9ReviewedPersonalSettingsPlan
    $entries=@($plan.Registry | ForEach-Object { $_.Path + '|' + $_.Name })
    $entries += 'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers|HwSchMode'
    $entries += @(Get-TaC9RpsReviewedRegistryDefinitions | ForEach-Object { $_.Path + '|' + $_.Name })
    $entries += @(Get-TaC9RpsDisplayDefaultDefinitions | ForEach-Object { $_.Path + '|' + $_.Name })
    foreach ($group in @(Get-TaC9RpsInputValues)) { foreach ($name in $group.Names) { $entries += $group.Path + '|' + $name } }
    return $entries
}

function New-TaC9RpsSnapshot {
    param($Configuration,[string]$Directory)
    $searchChoice=if ($null -eq $Configuration.PSObject.Properties['WindowsSearchChoice']) { 'Keep' } else { [string]$Configuration.WindowsSearchChoice }
    if (@('Enable','Disable','Keep') -notcontains $searchChoice) { throw 'Invalid Windows Search choice.' }
    $edition=(Get-TaC9RpsRegistry 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion' 'EditionID').Value
    $plan=Get-TaC9ReviewedPersonalSettingsPlan -ValorantCompatible ([bool]$Configuration.ValorantCompatible) -EditionID $edition
    $operations=New-Object Collections.Generic.List[object]
    $warnings=New-Object Collections.Generic.List[string]
    $power=Get-TaC9RpsPower $Directory
    $operations.Add([pscustomobject]@{ Id='power'; Type='Power'; Label='Power Plan V2'; Before=$power; Source=$Configuration.PowerPlan; SourceHash=(Get-TaC9RpsHash $Configuration.PowerPlan) })
    foreach ($entry in $plan.Registry) {
        $operations.Add([pscustomobject]@{ Id=('registry-' + $operations.Count); Type='Registry'; Label=$entry.Label; Path=$entry.Path; Name=$entry.Name; Before=(Get-TaC9RpsRegistry $entry.Path $entry.Name); After=[pscustomobject]@{ Exists=$true; Kind=$entry.Kind; Value=$entry.Value } })
    }
    $virtualizationAllowed=$true
    if(-not $plan.ValorantCompatible){
        try{
            $virtualization=New-TaC9RpsVirtualizationOperation
            if($null -ne $virtualization){$operations.Add($virtualization)}
        }catch{
            $virtualizationAllowed=$false
            $warnings.Add('Virtualization off: '+$_.Exception.Message+' Hyper-V service changes were also skipped.')
        }
    }
    $hags=Get-TaC9RpsHagsSupport $Directory
    if ($hags.Supported) {
        $path='HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers'
        $operations.Add([pscustomobject]@{ Id='hags'; Type='Registry'; Label='Hardware GPU scheduling'; Path=$path; Name='HwSchMode'; Before=(Get-TaC9RpsRegistry $path 'HwSchMode'); After=[pscustomobject]@{ Exists=$true; Kind='DWord'; Value=2 } })
    } else { $warnings.Add($hags.Reason) }
    $input=Get-TaC9RpsInput
    $after=$input | ConvertTo-Json -Depth 8 | ConvertFrom-Json
    $after.Mouse=@(0,0,0); $after.KeyboardDelay=@(0); $after.KeyboardSpeed=@(31); $after.MenuDelay=@(0)
    foreach ($name in @('Sticky','Toggle','Filter')) { $after.$name[1]=[int]$after.$name[1] -band (-bnot 4) }
    $inputRegistry=@(foreach ($group in @(Get-TaC9RpsInputValues)) { foreach ($name in $group.Names) { [pscustomobject]@{ Path=$group.Path; Name=$name; Before=(Get-TaC9RpsRegistry $group.Path $name) } } })
    $operations.Add([pscustomobject]@{ Id='input'; Type='Input'; Label='Mouse, keyboard, menus and accessibility shortcuts'; Before=$input; After=$after; Registry=$inputRegistry })
    $services=@(Get-TaC9RpsServices $plan)
    foreach ($service in $services) {
        if(-not $virtualizationAllowed -and $plan.HyperVServices -contains $service.Name){continue}
        $target=4
        if ($plan.HyperVServices -contains $service.Name -and $plan.ValorantCompatible) {
            if ([int]$service.Start.Value -ne 4) { continue }
            $target=3
        }
        $operations.Add([pscustomobject]@{ Id=('service-' + $service.Name); Type='Service'; Label=('Service: ' + $service.Name); Name=$service.Name; Before=$service; Target=$target })
    }
    foreach ($name in @($plan.DisabledServices) + @($plan.HyperVServices)) {
        if (@($services | Where-Object { $_.Name -eq $name }).Count -eq 0) { $warnings.Add("Service not installed: $name") }
    }
    if ($searchChoice -ne 'Keep') {
        $search=Get-TaC9RpsSearchService
        if ($null -eq $search) { $warnings.Add('Windows Search is not installed; the selected Search change was skipped.') }
        else { $operations.Add([pscustomobject]@{ Id='windows-search'; Type='WindowsSearch'; Label=('Windows Search: ' + $searchChoice); Name='WSearch'; Choice=$searchChoice; Before=$search }) }
    }
    try {
        $rss=@(Get-TaC9RpsRss)
        if ($rss.Count -eq 0) { $warnings.Add('RSS: no supported physical network adapter was confirmed.') }
        foreach ($adapter in $rss) {
            if (-not $adapter.Enabled) { $operations.Add([pscustomobject]@{ Id=('rss-' + $adapter.Guid); Type='Rss'; Label=('RSS: ' + $adapter.Name); Guid=$adapter.Guid; Before=[bool]$adapter.Enabled }) }
        }
    } catch { $warnings.Add('RSS capability check was unavailable: ' + $_.Exception.Message) }
    try {
        $nagle=@(Get-TaC9RpsNagle)
        if ($nagle.Count -eq 0) { $warnings.Add('Nagle: no physical network adapter was confirmed; apply Personal Settings after installing its driver.') }
        foreach ($operation in $nagle) { $operations.Add($operation) }
    } catch { $warnings.Add('Nagle adapter check was unavailable: ' + $_.Exception.Message) }
    try {
        $trim=@(Get-TaC9RpsTrim)
        if ($trim.Count -eq 0) { $warnings.Add('TRIM notification support could not be confirmed.') }
        foreach ($item in $trim) {
            if ($item.Disabled -eq 1) { $operations.Add([pscustomobject]@{ Id=('trim-' + $item.FileSystem); Type='Trim'; Label=('TRIM notifications: ' + $item.FileSystem); FileSystem=$item.FileSystem; Before=[int]$item.Disabled }) }
        }
    } catch { $warnings.Add('TRIM capability check was unavailable: ' + $_.Exception.Message) }
    $restartRequired=Add-TaC9RpsReviewedAdditions $operations $warnings
    $displayRestart=Add-TaC9RpsDisplayDefaults $operations
    Add-TaC9RpsGroupOperations $operations $warnings
    Add-TaC9RpsIpv6Operations $operations $warnings
    $restartRequired=$restartRequired -or $displayRestart
    Add-TaC9RpsReferencePreferences $operations $warnings
    [pscustomobject]@{ Schema=2; Profile='ReviewedPersonalSettingsV2'; CreatedAt=[DateTime]::UtcNow.ToString('o'); Identity=(Get-TaC9RpsIdentity); ValorantCompatible=[bool]$plan.ValorantCompatible; WindowsSearchChoice=$searchChoice; Operations=@($operations.ToArray()); Warnings=@($warnings.ToArray()); Notes=$plan.Notes; RestartRequired=[bool]$restartRequired }
}

function New-TaC9RpsVirtualizationOperation {
    $saved=New-TaC9VbsPlan -Mode Disable
    [pscustomobject]@{Id='virtualization-off';Type='Virtualization';Label='Windows hypervisor, VBS and Memory Integrity off (restart required)';Plan=$saved}
}

function Assert-TaC9RpsRegistryState {
    param($State)
    if ($null -eq $State -or $State.Exists -isnot [bool]) { throw 'Invalid registry snapshot state.' }
    if (-not $State.Exists) { return }
    if (@('String','ExpandString','MultiString','Binary','DWord','QWord') -notcontains [string]$State.Kind) { throw 'Unsupported registry type in snapshot.' }
    switch ($State.Kind) {
        'DWord' { $null=[int]$State.Value }
        'QWord' { $null=[long]$State.Value }
        'Binary' { foreach ($item in @($State.Value)) { if ([long]$item -lt 0 -or [long]$item -gt 255) { throw 'Invalid registry binary value.' } } }
    }
}

function Assert-TaC9RpsSnapshot {
    param($Snapshot,[string]$Path,[string]$Root,[switch]$SkipIdentity)
    $full=[IO.Path]::GetFullPath($Path)
    $safeRoot=[IO.Path]::GetFullPath($Root).TrimEnd('\') + '\'
    if (-not $full.StartsWith($safeRoot,[StringComparison]::OrdinalIgnoreCase) -or [IO.Path]::GetFileName($full) -ne 'snapshot.json') { throw 'The restore record is outside Reviewed Personal Settings.' }
    if ($Snapshot.Schema -ne 2 -or $Snapshot.Profile -ne 'ReviewedPersonalSettingsV2') { throw 'This is not a Reviewed Personal Settings restore record.' }
    $searchChoice=if ($null -eq $Snapshot.PSObject.Properties['WindowsSearchChoice']) { 'Keep' } else { [string]$Snapshot.WindowsSearchChoice }
    if (@('Enable','Disable','Keep') -notcontains $searchChoice) { throw 'Invalid saved Windows Search choice.' }
    if (-not $SkipIdentity) {
        $identity=Get-TaC9RpsIdentity
        if ($identity.Computer -ne $Snapshot.Identity.Computer -or $identity.UserSid -ne $Snapshot.Identity.UserSid) { throw 'This restore record belongs to another Windows computer or user.' }
    }
    $allowed=@(Get-TaC9RpsAllowedRegistry)
    $plan=Get-TaC9ReviewedPersonalSettingsPlan
    $ids=@{}
    if (@($Snapshot.Operations).Count -lt 1 -or @($Snapshot.Operations).Count -gt 512) { throw 'Invalid operation count in restore record.' }
    if ($Snapshot.Operations.Type -contains 'ReferencePreference') { $referenceCatalog=Get-TaC9RpsReferenceCatalog (Get-TaC9RpsPlatform) }
    foreach ($op in $Snapshot.Operations) {
        if (-not $op.Id -or $ids.ContainsKey([string]$op.Id)) { throw 'Duplicate or absent snapshot operation identity.' }
        $ids[[string]$op.Id]=$true
        switch ($op.Type) {
            'ReferencePreference' { Assert-TaC9RpsReferencePreference $op $referenceCatalog.ById[[string]$op.Id] }
            'AdvancedRegistry' {
                $target=@(Get-TaC9RpsAdvancedRegistryDefinitions | Where-Object Id -eq $op.Id)
                if ($target.Count -ne 1 -or $target[0].Path -ne $op.Path -or $target[0].Name -ne $op.Name) { throw 'Invalid advanced registry target.' }
                Assert-TaC9RpsRegistryState $op.Before
            }
            'TscSyncPolicy' {
                if ($op.Id -ne 'advanced-tsc-sync' -or $op.Before.Entry -notmatch '^\{[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}\}$' -or $op.Before.Mode -notin @('Inherited','Default','Legacy','Enhanced')) { throw 'Invalid TSC sync policy snapshot.' }
            }
            'Virtualization' {
                if($op.Id -ne 'virtualization-off' -or $Snapshot.ValorantCompatible -isnot [bool] -or $Snapshot.ValorantCompatible -or $op.Plan.Mode -ne 'Disable' -or @($op.Plan.Services).Count -ne 0){throw 'Virtualization disable was not authorized by this profile.'}
                Assert-TaC9VbsPlan $op.Plan
            }
            'Registry' {
                if ($allowed -notcontains ($op.Path + '|' + $op.Name)) { throw 'Out-of-scope registry target in restore record.' }
                Assert-TaC9RpsRegistryState $op.Before
                Assert-TaC9RpsRegistryState $op.After
                if (@(Get-TaC9RpsDisplayDefaultDefinitions | Where-Object { $_.Path -eq $op.Path -and $_.Name -eq $op.Name }).Count -gt 0 -and $op.After.Exists) { throw 'Display default cleanup cannot force a replacement override.' }
            }
            { $_ -in 'GroupRegistry','AiVisibility','ExplorerViews','AiPackages','Hibernation','SampleConsent' } { Assert-TaC9RpsGroupOperation $op }
            'FullscreenLayers' { Assert-TaC9RpsFullscreenLayers $op }
            'Environment' {
                $machineTarget=($op.Id -eq 'powershell-telemetry' -and $op.Path -eq 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Environment')
                $userTarget=($op.Id -eq 'powershell-telemetry-user' -and $op.Path -eq 'HKCU:\Environment' -and $op.Before.Exists)
                if ((-not $machineTarget -and -not $userTarget) -or $op.Name -ne 'POWERSHELL_TELEMETRY_OPTOUT') { throw 'Out-of-scope environment target in restore record.' }
                Assert-TaC9RpsRegistryState $op.Before
                Assert-TaC9RpsRegistryState $op.After
                if (-not $op.After.Exists -or $op.After.Kind -ne 'String' -or [string]$op.After.Value -ne '1') { throw 'Invalid PowerShell telemetry target.' }
            }
            'Animation' {
                if ($op.Id -ne 'window-animation') { throw 'Invalid animation operation identity.' }
                foreach ($state in @($op.Before,$op.After)) { if (@($state).Count -ne 2 -or [int]$state[0] -ne 8 -or @(0,1) -notcontains [int]$state[1]) { throw 'Invalid window animation state.' } }
                if ([int]$op.After[1] -ne 0) { throw 'Invalid animation target.' }
                Assert-TaC9RpsRegistryState $op.RegistryBefore
            }
            'MapsService' {
                if ($op.Id -ne 'maps-service' -or $op.Name -ne 'MapsBroker' -or $op.Before.Name -ne 'MapsBroker' -or [int]$op.Target -ne 3 -or $op.Before.Live -isnot [bool] -or -not $op.Before.Live -or $op.Before.Running -isnot [bool] -or $op.Before.DelayedEnabled -isnot [bool]) { throw 'Invalid Downloaded Maps snapshot identity.' }
                Assert-TaC9RpsRegistryState $op.Before.Start
                Assert-TaC9RpsRegistryState $op.Before.DelayedAutoStart
                if (-not $op.Before.Start.Exists -or $op.Before.Start.Kind -ne 'DWord' -or @(2,3,4) -notcontains [int]$op.Before.Start.Value) { throw 'Invalid Downloaded Maps startup state.' }
                if ($op.Before.DelayedAutoStart.Exists -and ($op.Before.DelayedAutoStart.Kind -ne 'DWord' -or @(0,1) -notcontains [int]$op.Before.DelayedAutoStart.Value)) { throw 'Invalid Downloaded Maps delayed startup state.' }
            }
            'Recall' {
                if ($op.Id -ne 'recall-feature' -or @('Enabled','Disabled') -notcontains [string]$op.Before.State) { throw 'Invalid Recall feature snapshot.' }
            }
            'Input' {
                foreach ($state in @($op.Before,$op.After)) {
                    foreach ($pair in @(@('Mouse',3),@('KeyboardDelay',1),@('KeyboardSpeed',1),@('MenuDelay',1),@('Sticky',2),@('Toggle',2),@('Filter',6))) {
                        if (@($state.($pair[0])).Count -ne [int]$pair[1]) { throw 'Invalid input snapshot.' }
                        foreach ($value in $state.($pair[0])) { $null=[int]$value }
                    }
                    if ([int]$state.Sticky[0] -ne 8 -or [int]$state.Toggle[0] -ne 8 -or [int]$state.Filter[0] -ne 24) { throw 'Invalid accessibility snapshot size.' }
                }
                foreach ($entry in $op.Registry) {
                    if ($allowed -notcontains ($entry.Path + '|' + $entry.Name) -or $entry.Path -notlike 'HKCU:\Control Panel\*') { throw 'Out-of-scope input registry value.' }
                    Assert-TaC9RpsRegistryState $entry.Before
                }
            }
            'Service' {
                if ($plan.DisabledServices -notcontains $op.Name -and $plan.HyperVServices -notcontains $op.Name -and $op.Name -notmatch '^PrintWorkflowUserSvc_[a-zA-Z0-9]+$') { throw 'Out-of-scope service in restore record.' }
                if ($op.Before.Name -ne $op.Name -or @(2,3,4) -notcontains [int]$op.Before.Start.Value -or @(3,4) -notcontains [int]$op.Target) { throw 'Invalid service state.' }
                Assert-TaC9RpsRegistryState $op.Before.Start
                Assert-TaC9RpsRegistryState $op.Before.DelayedAutoStart
            }
            'WindowsSearch' {
                if (@('Enable','Disable') -notcontains $searchChoice -or $op.Choice -ne $searchChoice -or $op.Id -ne 'windows-search' -or $op.Name -ne 'WSearch' -or $op.Before.Name -ne 'WSearch') { throw 'Windows Search was not explicitly authorized by this restore record.' }
                if ($op.Before.Running -isnot [bool] -or $op.Before.DelayedEnabled -isnot [bool] -or -not $op.Before.Start.Exists -or $op.Before.Start.Kind -ne 'DWord' -or @(2,3,4) -notcontains [int]$op.Before.Start.Value) { throw 'Invalid Windows Search snapshot state.' }
                Assert-TaC9RpsRegistryState $op.Before.Start
                Assert-TaC9RpsRegistryState $op.Before.DelayedAutoStart
                if ($op.Before.DelayedAutoStart.Exists -and ($op.Before.DelayedAutoStart.Kind -ne 'DWord' -or @(0,1) -notcontains [int]$op.Before.DelayedAutoStart.Value)) { throw 'Invalid Windows Search delayed startup snapshot.' }
            }
            'Power' {
                $null=[guid]::Parse([string]$op.Before.ActiveGuid)
                if ($op.Before.Existing) {
                    if ($op.Before.ExportFile -ne 'previous-v2.pow' -or $op.Before.ExportHash -notmatch '^[A-Fa-f0-9]{64}$') { throw 'Invalid power backup metadata.' }
                    $powerPath=Join-Path ([IO.Path]::GetDirectoryName($full)) 'previous-v2.pow'
                    if (-not [IO.File]::Exists($powerPath) -or (Get-TaC9RpsHash $powerPath) -ne $op.Before.ExportHash) { throw 'The power plan backup failed its integrity check.' }
                }
            }
            'Rss' { $null=[guid]::Parse([string]$op.Guid); if ($op.Before -isnot [bool]) { throw 'Invalid RSS backup.' } }
            { $_ -in 'Ipv6Policy','Ipv6Binding' } { Assert-TaC9RpsIpv6Operation $op }
            'Nagle' { Assert-TaC9RpsNagle $op }
            'Trim' { if (@('NTFS','ReFS') -notcontains $op.FileSystem -or @(0,1) -notcontains [int]$op.Before) { throw 'Invalid TRIM backup.' } }
            default { throw 'Unknown operation in restore record.' }
        }
    }
}

function Read-TaC9RpsSnapshot {
    param([string]$Path,[string]$Root,[switch]$SkipIdentity)
    if (-not [IO.File]::Exists($Path) -or -not [IO.File]::Exists($Path + '.sha256')) { throw 'The reviewed restore record or integrity record is missing.' }
    if ([IO.File]::ReadAllText($Path + '.sha256').Trim() -ne (Get-TaC9RpsHash $Path)) { throw 'The reviewed restore record failed its integrity check.' }
    $snapshot=[IO.File]::ReadAllText($Path) | ConvertFrom-Json -ErrorAction Stop
    Assert-TaC9RpsSnapshot $snapshot $Path $Root -SkipIdentity:$SkipIdentity
    return $snapshot
}

function Invoke-TaC9RpsOperation {
    param($Operation,[string]$Directory,[bool]$Restore=$false,$RecallBootPlan)
    switch ($Operation.Type) {
        'AdvancedRegistry' {
            $definition=Get-TaC9RpsAdvancedRegistryDefinitions | Where-Object Id -eq $Operation.Id
            $target=if ($Restore) { $Operation.Before }
                elseif ($null -eq $definition.Value) { [pscustomobject]@{Exists=$false;Kind='';Value=$null} }
                else { [pscustomobject]@{Exists=$true;Kind='DWord';Value=$definition.Value} }
            $live=Get-TaC9RpsRegistry $definition.Path $definition.Name
            if (-not (Test-TaC9RpsTweakStateEqual $live $target)) {
                Set-TaC9RpsRegistry $definition.Path $definition.Name $target
                return [pscustomobject]@{RestartRequired=$true;Verified=$true;State='OK'}
            }
        }
        'TscSyncPolicy' { Set-TaC9RpsTscPolicy $Operation $Restore }
        'ReferencePreference' { Set-TaC9RpsReferencePreference $Operation $Restore }
        'Virtualization' { Set-TaC9VbsPlan $Operation.Plan $Restore }
        'Registry' { $state=if ($Restore) { $Operation.Before } else { $Operation.After }; Set-TaC9RpsRegistry $Operation.Path $Operation.Name $state }
        { $_ -in 'GroupRegistry','AiVisibility','ExplorerViews','AiPackages','Hibernation','SampleConsent' } { Set-TaC9RpsGroupOperation $Operation $Restore }
        'FullscreenLayers' { Set-TaC9RpsFullscreenLayers $Operation $Restore }
        'Environment' {
            $machineTarget=($Operation.Id -eq 'powershell-telemetry' -and $Operation.Path -eq 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Environment')
            $userTarget=($Operation.Id -eq 'powershell-telemetry-user' -and $Operation.Path -eq 'HKCU:\Environment' -and $Operation.Before.Exists)
            if ((-not $machineTarget -and -not $userTarget) -or $Operation.Name -ne 'POWERSHELL_TELEMETRY_OPTOUT') { throw 'Unauthorized environment target.' }
            $state=if ($Restore) { $Operation.Before } else { $Operation.After }
            Set-TaC9RpsRegistry $Operation.Path $Operation.Name $state
            Send-TaC9RpsEnvironmentChange
        }
        'Animation' {
            $state=if ($Restore) { $Operation.Before } else { $Operation.After }
            Set-TaC9RpsAnimation ([int[]]$state)
            $saved=if ($Restore) { $Operation.RegistryBefore } else { [pscustomobject]@{ Exists=$true; Kind='String'; Value='0' } }
            Set-TaC9RpsRegistry 'HKCU:\Control Panel\Desktop\WindowMetrics' 'MinAnimate' $saved
        }
        'MapsService' { Set-TaC9RpsMapsService $Operation $Restore }
        'Recall' { Set-TaC9RpsRecall $Operation $Restore $RecallBootPlan }
        'Input' {
            $state=if ($Restore) { $Operation.Before } else { $Operation.After }
            Set-TaC9RpsInput $state
            if ($Restore) { foreach ($entry in $Operation.Registry) { Set-TaC9RpsRegistry $entry.Path $entry.Name $entry.Before } }
            else {
                # SPI persists MenuShowDelay as text; explicitly retain the supported REG_SZ representation.
                Set-TaC9RpsRegistry 'HKCU:\Control Panel\Desktop' 'MenuShowDelay' ([pscustomobject]@{ Exists=$true; Kind='String'; Value='0' })
            }
        }
        'Service' { Set-TaC9RpsService $Operation $Restore }
        'WindowsSearch' { Set-TaC9RpsSearchService $Operation $Restore }
        'Power' { Set-TaC9RpsPower $Operation $Directory $Restore }
        'Rss' { $enabled=if ($Restore) { [bool]$Operation.Before } else { $true }; Set-TaC9RpsRss $Operation.Guid $enabled }
        { $_ -in 'Ipv6Policy','Ipv6Binding' } { Set-TaC9RpsIpv6Operation $Operation $Restore }
        'Nagle' { Set-TaC9RpsNagle $Operation $Restore }
        'Trim' { $disabled=if ($Restore) { [int]$Operation.Before } else { 0 }; Set-TaC9RpsTrim $Operation.FileSystem $disabled }
        default { throw 'Unknown reviewed operation.' }
    }
}

function Enter-TaC9RpsWriteLock {
    $mutex=[Threading.Mutex]::new($false,'Global\TaC9.ReviewedPersonalSettings.Write.v1')
    try {
        try { $held=$mutex.WaitOne(0) } catch [Threading.AbandonedMutexException] { $held=$true }
        if (-not $held) { throw 'Another Personal Settings operation is running. Wait for it to finish, then try again.' }
        return $mutex
    } catch { $mutex.Dispose(); throw }
}

function Invoke-TaC9RpsWorker {
    param($Configuration)
    $mutex=Enter-TaC9RpsWriteLock
    try { Invoke-TaC9RpsProfileWorker $Configuration }
    finally { $mutex.ReleaseMutex(); $mutex.Dispose() }
}

function Get-TaC9RpsExecutionOrder {
    param([object[]]$Operations)
    $types=@($Operations | ForEach-Object { $_.Type })
    $recall=[array]::IndexOf($types,'Recall')
    $protected=[array]::IndexOf($types,'Virtualization')
    if ($protected -lt 0 -or $recall -le $protected) { return $Operations }
    $ordered=[Collections.Generic.List[object]]::new($Operations)
    $feature=$ordered[$recall]
    $ordered.RemoveAt($recall)
    $ordered.Insert($protected,$feature)
    return $ordered.ToArray()
}

function Invoke-TaC9RpsProfileWorker {
    param($Configuration)
    $ErrorActionPreference='Stop'
    $warnings=New-Object Collections.Generic.List[string]
    $failures=New-Object Collections.Generic.List[string]
    $directory=''; $snapshotPath=''; $total=1; $index=0; $restartRequired=$false; $virtualizationFailed=$false
    try {
        if ($Configuration.Mode -eq 'Restore') {
            $snapshotPath=[string]$Configuration.SnapshotPath
            $directory=[IO.Path]::GetDirectoryName($snapshotPath)
            $snapshot=Read-TaC9RpsSnapshot $snapshotPath $Configuration.BackupRoot
            $journalPath=Join-Path $directory 'journal.json'
            if (-not [IO.File]::Exists($journalPath)) { throw 'The application journal is missing; there is no verified list of attempted changes.' }
            $journal=[IO.File]::ReadAllText($journalPath) | ConvertFrom-Json -ErrorAction Stop
            $attempted=@($journal.Attempted)
            foreach ($id in $attempted) { if (@($snapshot.Operations | Where-Object { $_.Id -eq $id }).Count -ne 1) { throw 'Invalid application journal.' } }
            $operations=@($snapshot.Operations | Where-Object { $attempted -contains $_.Id })
            [array]::Reverse($operations)
            # Restore persistent templates and dependencies before live user
            # instances. Old snapshots remain valid even after their LUID retires.
            $userInstances=@($operations | Where-Object { $_.Type -eq 'Service' -and $_.Name -match '^PrintWorkflowUserSvc_[a-zA-Z0-9]+$' })
            if ($userInstances.Count -gt 0) {
                $templateOperation=@($snapshot.Operations | Where-Object { $_.Type -eq 'Service' -and $_.Name -eq 'PrintWorkflowUserSvc' })
                if ($templateOperation.Count -ne 1) { throw 'The saved Print Workflow template is missing from this restore record.' }
                foreach ($instance in $userInstances) { $instance | Add-Member -NotePropertyName ExpectedTemplateStart -NotePropertyValue ([int]$templateOperation[0].Before.Start.Value) -Force }
            }
            $operations=@($operations | Where-Object { $_.Type -ne 'Service' -or $_.Name -notmatch '^PrintWorkflowUserSvc_[a-zA-Z0-9]+$' }) + $userInstances
        } else {
            $directory=Join-Path $Configuration.BackupRoot ([DateTime]::UtcNow.ToString('yyyyMMddTHHmmssfffZ') + '-' + [guid]::NewGuid().ToString('N'))
            [IO.Directory]::CreateDirectory($directory) | Out-Null
            $snapshotPath=Join-Path $directory 'snapshot.json'
            Write-TaC9RpsProgress $Configuration.ProgressPath 'RUN' 0 1 'Checking support and saving your current settings'
            $snapshot=New-TaC9RpsSnapshot $Configuration $directory
            Assert-TaC9RpsSnapshot $snapshot $snapshotPath $Configuration.BackupRoot
            Write-TaC9RpsJson $snapshotPath $snapshot
            [IO.File]::WriteAllText($snapshotPath + '.sha256',(Get-TaC9RpsHash $snapshotPath))
            $snapshot=Read-TaC9RpsSnapshot $snapshotPath $Configuration.BackupRoot
            $journal=[pscustomobject]@{ Attempted=@(); Completed=@() }
            $journalPath=Join-Path $directory 'journal.json'
            Write-TaC9RpsJson $journalPath $journal
            $operations=@($snapshot.Operations)
            if ($null -ne $snapshot.PSObject.Properties['RestartRequired']) { $restartRequired=[bool]$snapshot.RestartRequired }
            foreach ($warning in $snapshot.Warnings) {
                $warnings.Add($warning)
                $warningState=if ($warning -like 'Recall history:*') { 'WARN' } else { 'SKIP' }
                Write-TaC9RpsProgress $Configuration.ProgressPath $warningState 0 $operations.Count $warning
            }
        }
        $recallBootPlan=$null
        if ($Configuration.Mode -eq 'Restore' -and @($operations | Where-Object Type -eq 'Recall').Count) {
            $operations=@(Get-TaC9RpsExecutionOrder $operations)
            $protectedOperation=$operations | Where-Object Type -eq 'Virtualization'
            if ($protectedOperation) { $recallBootPlan=$protectedOperation.Plan }
        }
        $total=[Math]::Max(1,$operations.Count)
        foreach ($operation in $operations) {
            $index++
            Write-TaC9RpsProgress $Configuration.ProgressPath 'RUN' $index $total $operation.Label
            try {
                if($virtualizationFailed -and $Configuration.Mode -ne 'Restore' -and $operation.Type -eq 'Service' -and $operation.Name -in @(Get-TaC9VbsServiceNames)){throw 'Skipped because the virtualization security operation failed.'}
                if ($Configuration.Mode -ne 'Restore') {
                    $journal.Attempted=@($journal.Attempted) + @($operation.Id)
                    # Persist intent BEFORE mutation so interrupted and partially applied writes can be restored.
                    Write-TaC9RpsJson $journalPath $journal
                }
                $outcome=Invoke-TaC9RpsOperation $operation $directory ($Configuration.Mode -eq 'Restore') $recallBootPlan
                if ($null -ne $outcome -and $null -ne $outcome.PSObject.Properties['RestartRequired']) { $restartRequired=$restartRequired -or [bool]$outcome.RestartRequired }
                if ($Configuration.Mode -eq 'Restore' -and $operation.Type -eq 'Registry' -and @((Get-TaC9RpsDisplayDefaultDefinitions) | Where-Object { $_.Path -eq $operation.Path -and $_.Name -eq $operation.Name }).Count -gt 0 -and $operation.Before.Exists) { $restartRequired=$true }
                $verified=($null -eq $outcome -or $null -eq $outcome.PSObject.Properties['Verified'] -or [bool]$outcome.Verified)
                if ($Configuration.Mode -ne 'Restore' -and $verified) { $journal.Completed=@($journal.Completed) + @($operation.Id); Write-TaC9RpsJson $journalPath $journal }
                if ($outcome -and $outcome.State -eq 'WARN') {
                    $warnings.Add([string]$outcome.Detail)
                    $restartRequired=$restartRequired -or [bool]$outcome.RestartRequired
                    Write-TaC9RpsProgress $Configuration.ProgressPath 'WARN' $index $total ([string]$outcome.Detail)
                } else { Write-TaC9RpsProgress $Configuration.ProgressPath 'OK' $index $total $operation.Label }
            } catch {
                if($operation.Type -eq 'Virtualization'){$virtualizationFailed=$true}
                $message=$operation.Label + ': ' + $_.Exception.Message
                $failures.Add($message)
                Write-TaC9RpsProgress $Configuration.ProgressPath 'ERROR' $index $total $message
            }
        }
    } catch { $failures.Add($_.Exception.Message); Write-TaC9RpsProgress $Configuration.ProgressPath 'FAIL' $index $total $_.Exception.Message }
    $exitCode=if ($failures.Count -gt 0) { 1 } else { 0 }
    $status=if ($exitCode -ne 0) { 'Failed' } elseif ($Configuration.Mode -eq 'Restore' -and $restartRequired) { 'RestorePendingRestart' } elseif ($Configuration.Mode -eq 'Restore') { 'Restored' } elseif ($restartRequired) { 'ApplyPendingRestart' } else { 'Complete' }
    $result=[pscustomobject]@{ Status=$status; ExitCode=$exitCode; Mode=$Configuration.Mode; SnapshotPath=$snapshotPath; RestartRequired=$restartRequired; Warnings=@($warnings.ToArray()); Failures=@($failures.ToArray()); FinishedAt=[DateTime]::UtcNow.ToString('o') }
    if ($directory -and [IO.Directory]::Exists($directory)) { Write-TaC9RpsJson (Join-Path $directory 'result.json') $result }
    if ($exitCode -ne 0) { Write-TaC9RpsProgress $Configuration.ProgressPath 'FAIL' $total $total ('Personal Settings needs attention. ' + ($failures -join ' ')) }
    elseif ($warnings.Count -gt 0) { Write-TaC9RpsProgress $Configuration.ProgressPath 'DONE_WARN' $total $total 'Finished with notes. Review the skipped items and any sign-out or restart requirements above.' }
    else { Write-TaC9RpsProgress $Configuration.ProgressPath 'DONE' $total $total 'Finished. Restart Windows to finish applying settings.' }
    return $result
}

function Find-TaC9RpsPowerPlan {
    $candidates=New-Object Collections.Generic.List[string]
    if ($ScriptsDir) { $candidates.Add((Join-Path (Split-Path $ScriptsDir -Parent) 'Included Files\PowerPlan\TaC-_-9s_PowerPlan.pow')) }
    if ($env:TAC9_BUNDLE_ROOT) { $candidates.Add((Join-Path $env:TAC9_BUNDLE_ROOT 'Apps\Windows\Included Files\PowerPlan\TaC-_-9s_PowerPlan.pow')) }
    foreach ($path in $candidates) { if (Test-Path -LiteralPath $path -PathType Leaf) { return [IO.Path]::GetFullPath($path) } }
    throw 'The complete packaged Power Plan V2 is missing. No settings were changed.'
}

function New-TaC9RpsRunnerFile {
    param($Configuration)
    $root=Get-TaC9RpsRoot
    [IO.Directory]::CreateDirectory($root) | Out-Null
    $runner=Join-Path $root ('reviewed-' + $Configuration.Mode.ToLowerInvariant() + '-' + [guid]::NewGuid().ToString('N') + '.ps1')
    $securityReaders=@('Get-TaC9VcRegistryDefinitions','New-TaC9VcRawState','Get-TaC9VcRegistry','Set-TaC9VcRegistry','Test-TaC9VcStateEqual','Invoke-TaC9VcProcess','Invoke-TaC9VcReadScript','Get-TaC9VcBoot','Get-TaC9VcService','Get-TaC9VcRawState')
    $preferenceReaders=@('New-TaC9Preference','New-TaC9PreferenceTarget','Get-TaC9PreferenceDefinitions','Get-TaC9PreferenceIconPath','Get-TaC9PreferenceCapabilities','Test-TaC9PreferenceHags','Get-TaC9PreferenceDesired','Set-TaC9PreferenceRegistryValue','Get-TaC9ClassicMenuOriginalKeys','Remove-TaC9ClassicMenuCreatedKeys','Initialize-TaC9PreferenceNumLock','Get-TaC9PreferenceNumLock','Set-TaC9PreferenceNumLock')
    $functions=@(Get-Command -CommandType Function | Where-Object { $_.Name -like '*-TaC9Rps*' -or ($_.Name -like '*-TaC9Vbs*' -and $_.Name -notin @('Invoke-TaC9VbsProfile','Get-TaC9VbsBackupRoot','Get-TaC9VbsReport')) -or $_.Name -in $securityReaders -or $_.Name -in $preferenceReaders -or $_.Name -eq 'Get-TaC9ReviewedPersonalSettingsPlan' } | Sort-Object Name)
    $text="# Generated standalone Reviewed Personal Settings worker. Windows PowerShell 5.1.`r`n"
    foreach ($function in $functions) { $text += 'function ' + $function.Name + " {`r`n" + $function.Definition + "`r`n}`r`n" }
    $payload=[Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes(($Configuration | ConvertTo-Json -Depth 8 -Compress)))
    $text += "`r`n`$configuration = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String('$payload')) | ConvertFrom-Json`r`n"
    $text += "try { `$result = Invoke-TaC9RpsWorker `$configuration; exit ([int]`$result.ExitCode) } catch { Write-TaC9RpsProgress `$configuration.ProgressPath 'FAIL' 1 1 `$_.Exception.Message; exit 1 }`r`n"
    [IO.File]::WriteAllText($runner,$text,(New-Object Text.UTF8Encoding($true)))
    return $runner
}

function New-TaC9ReviewedPersonalSettingsRunner {
    [CmdletBinding()]
    param([Parameter(Mandatory=$true)][string]$ProgressPath,[bool]$ValorantCompatible=$false,[ValidateSet('Enable','Disable','Keep')][string]$WindowsSearchChoice='Keep')
    $configuration=[pscustomobject]@{ Mode='Apply'; ProgressPath=$ProgressPath; ValorantCompatible=$ValorantCompatible; WindowsSearchChoice=$WindowsSearchChoice; BackupRoot=(Get-TaC9RpsRoot); PowerPlan=(Find-TaC9RpsPowerPlan) }
    return (New-TaC9RpsRunnerFile $configuration)
}

function Get-TaC9ReviewedPersonalBackup {
    $root=Get-TaC9RpsRoot
    if (-not (Test-Path -LiteralPath $root -PathType Container)) { return $null }
    $directories=@(Get-ChildItem -LiteralPath $root -Directory -ErrorAction SilentlyContinue | Sort-Object Name -Descending)
    foreach ($directory in $directories) {
        $path=Join-Path $directory.FullName 'snapshot.json'
        $resultPath=Join-Path $directory.FullName 'result.json'
        $journalPath=Join-Path $directory.FullName 'journal.json'
        if (-not [IO.File]::Exists($journalPath)) { continue }
        try {
            $snapshot=Read-TaC9RpsSnapshot $path $root
            $journal=[IO.File]::ReadAllText($journalPath) | ConvertFrom-Json
            if (@($journal.Attempted).Count -eq 0) { continue }
            $status='Interrupted'
            if ([IO.File]::Exists($resultPath)) { $status=([IO.File]::ReadAllText($resultPath) | ConvertFrom-Json).Status }
            if ($status -eq 'Restored') { continue }
            return [pscustomobject]@{ Path=$path; Directory=$directory.FullName; CreatedAt=$snapshot.CreatedAt; Profile=$snapshot.Profile; Status=$status; ResultPath=$resultPath }
        } catch { continue }
    }
    return $null
}

function New-TaC9ReviewedPersonalRestoreRunner {
    [CmdletBinding()]
    param([Parameter(Mandatory=$true)][string]$ProgressPath,[Parameter(Mandatory=$true)][string]$SnapshotPath)
    $root=Get-TaC9RpsRoot
    $null=Read-TaC9RpsSnapshot $SnapshotPath $root
    return (New-TaC9RpsRunnerFile ([pscustomobject]@{ Mode='Restore'; ProgressPath=$ProgressPath; SnapshotPath=$SnapshotPath; BackupRoot=$root }))
}

# Additional groups applied by the main Personal Settings button. Registry targets
# and operations are fixed in the worker, never supplied by the WebView or backup.
function Get-TaC9RpsGroupRegistry {
    $machine='HKLM:\SOFTWARE'
    $user='HKCU:\Software\Microsoft'
    $explorer=$user+'\Windows\CurrentVersion\Explorer'
    $edge=$machine+'\Policies\Microsoft\Edge'
    $control='HKLM:\SYSTEM\CurrentControlSet\Control'
    $views='HKCU:\Software\Classes\Local Settings\Software\Microsoft\Windows\Shell'
    $definitions=@(
        ,@('Search suggestions','HKCU:\Software\Policies\Microsoft\Windows\Explorer','DisableSearchBoxSuggestions',1)
        ,@('Local Windows Search',($machine+'\Policies\Microsoft\Windows\Windows Search'),'ConnectedSearchUseWeb',0)
        ,@('Local Windows Search',($machine+'\Policies\Microsoft\Windows\Windows Search'),'DisableWebSearch',1)
        ,@('Local Windows Search',($machine+'\Policies\Microsoft\Windows\Windows Search'),'EnableDynamicContentInWSB',0)
        ,@('Location consent',($machine+'\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore\location'),'Value','Deny')
        ,@('Location sensor',($machine+'\Microsoft\Windows NT\CurrentVersion\Sensor\Overrides\{BFA794E4-F964-4FDB-90F6-51056BFE4B44}'),'SensorPermissionState',0)
        ,@('Offline maps','HKLM:\SYSTEM\Maps','AutoUpdateEnabled',0)
        ,@('Online speech',($user+'\Speech_OneCore\Settings\OnlineSpeechPrivacy'),'HasAccepted',0)
        ,@('Personalization',($user+'\Personalization\Settings'),'AcceptedPrivacyPolicy',0)
        ,@('Diagnostic data',($machine+'\Microsoft\Windows\CurrentVersion\Policies\DataCollection'),'AllowTelemetry',0)
        ,@('Feedback requests',($user+'\Siuf\Rules'),'NumberOfSIUFInPeriod',0)
        ,@('Feedback requests',($user+'\Siuf\Rules'),'PeriodInNanoSeconds',$null)
        ,@('Copilot user policy','HKCU:\Software\Policies\Microsoft\Windows\WindowsCopilot','TurnOffWindowsCopilot',1)
        ,@('Copilot machine policy',($machine+'\Policies\Microsoft\Windows\WindowsCopilot'),'TurnOffWindowsCopilot',1)
        ,@('Edge shortcut',($machine+'\Policies\Microsoft\EdgeUpdate'),'CreateDesktopShortcutDefault',0)
        ,@('Edge extension policy',($edge+'\ExtensionInstallBlocklist'),'1','ofefcgjbeghpigppfmkologfjadafddi')
        ,@('Explorer folder type',($views+'\Bags\AllFolders\Shell'),'FolderType','NotSpecified')
        ,@('Explorer Gallery pin','HKCU:\Software\Classes\CLSID\{f874310e-b6b7-47dc-bc84-b9e6b38f5903}','System.IsPinnedToNameSpaceTree',0)
        ,@('Explorer starts in This PC',($explorer+'\Advanced'),'LaunchTo',1)
        ,@('Hibernation menu',($machine+'\Microsoft\Windows\CurrentVersion\Explorer\FlyoutMenuSettings'),'ShowHibernateOption',0)
        ,@('Hibernation',($control+'\Session Manager\Power'),'HibernateEnabled',0)
        ,@('Background app access',($user+'\Windows\CurrentVersion\BackgroundAccessApplications'),'GlobalUserDisabled',$null)
        ,@('Automatic Storage Sense',($user+'\Windows\CurrentVersion\StorageSense\Parameters\StoragePolicy'),'01',0)
        ,@('Firmware app execution',($control+'\Session Manager'),'DisableWpbtExecution',1)
    )
    foreach ($name in 'PersonalizationReportingEnabled','ShowRecommendationsEnabled','UserFeedbackAllowed','AlternateErrorPagesEnabled','EdgeCollectionsEnabled','EdgeShoppingAssistantEnabled','MicrosoftEdgeInsiderPromotionEnabled','ShowMicrosoftRewards','WebWidgetAllowed','DiagnosticData','EdgeAssetDeliveryServiceEnabled','WalletDonationEnabled','DefaultBrowserSettingsCampaignEnabled') {
        $definitions+=,@('Microsoft Edge',$edge,$name,0)
    }
    foreach ($name in 'HideFirstRunExperience','ConfigureDoNotTrack') { $definitions+=,@('Microsoft Edge',$edge,$name,1) }
    foreach ($row in $definitions) {
        $kind=if ($null -eq $row[3]) { '' } elseif ($row[3] -is [string]) { 'String' } else { 'DWord' }
        [pscustomobject]@{ Label=$row[0]; Path=$row[1]; Name=$row[2]; Desired=[pscustomobject]@{ Exists=($null -ne $row[3]); Kind=$kind; Value=$row[3] } }
    }
}

function Get-TaC9RpsAiVisibility {
    param($Before)
    if (!$Before.Exists -or [string]::IsNullOrWhiteSpace($Before.Value)) { return 'hide:aicomponents' }
    if ($Before.Kind -ne 'String' -or $Before.Value -notmatch '^(hide|showonly):(.*)$') { throw 'Windows has an unrecognized Settings visibility policy.' }
    $mode=$Matches[1]; $pages=@($Matches[2] -split ';' | Where-Object { $_ -and $_ -ne 'aicomponents' })
    if ($mode -eq 'hide') { return ('hide:'+(($pages+@('aicomponents')) -join ';')) }
    if (!$pages.Count) { throw 'The existing policy only allows the AI page. Its restrictions were preserved.' }
    return ('showonly:'+($pages -join ';'))
}

function Get-TaC9RpsAiPackages {
    # Microsoft package family publisher IDs. A similarly named third-party app
    # or a shared dependency must never become eligible for this preset.
    $allowed=@('Microsoft.WidgetsPlatformRuntime','MicrosoftWindows.Client.WebExperience','Microsoft.MicrosoftOfficeHub','MicrosoftWindows.Client.CoreAI','Microsoft.Windows.Ai.Copilot.Provider','Microsoft.Copilot','Microsoft.Windows.Copilot','Microsoft.Windows.Ai.Copilot','Microsoft.365Copilot')
    $installed=@(Get-AppxPackage -AllUsers -PackageTypeFilter Bundle,Main -ErrorAction Stop | Where-Object {
        $allowed -contains $_.Name -and $_.PublisherId -in 'cw5n1h2txyewy','8wekyb3d8bbwe' -and !$_.IsFramework -and !$_.IsResourcePackage
    })
    $bundles=@($installed | Where-Object IsBundle | ForEach-Object PackageFamilyName)
    foreach ($pkg in $installed) {
        if (!$pkg.IsBundle -and $bundles -contains $pkg.PackageFamilyName) { continue }
        [pscustomobject]@{Id=$pkg.PackageFullName;Name=$pkg.Name;Kind='Installed'; Removable=(-not $pkg.NonRemovable)}
    }
    foreach ($pkg in @(Get-AppxProvisionedPackage -Online -ErrorAction Stop)) {
        if ($allowed -contains $pkg.DisplayName -and $pkg.PackageName -match '_(cw5n1h2txyewy|8wekyb3d8bbwe)$') {
            [pscustomobject]@{Id=$pkg.PackageName;Name=$pkg.DisplayName;Kind='Provisioned';Removable=$true}
        }
    }
}

function Get-TaC9RpsHibernation {
    if (-not ('TaC9.PersonalHibernation' -as [type])) {
        Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
namespace TaC9 {
    public static class PersonalHibernation {
        // SYSTEM_POWER_CAPABILITIES, Windows 10/11 SDK.
        [StructLayout(LayoutKind.Explicit, Size=76)]
        private struct Capabilities {
            [FieldOffset(8)] public byte FilePresent;
            [FieldOffset(22)] public byte FileType;
        }
        [DllImport("powrprof.dll", SetLastError=true)]
        [return: MarshalAs(UnmanagedType.U1)]
        private static extern bool GetPwrCapabilities(out Capabilities caps);
        public static int ReadType() {
            Capabilities caps;
            if (!GetPwrCapabilities(out caps)) throw new System.ComponentModel.Win32Exception();
            if (caps.FilePresent == 0) return 0;
            if (caps.FileType != 1 && caps.FileType != 2) throw new InvalidOperationException("Unknown hibernation file type.");
            return caps.FileType;
        }
    }
}
'@
    }
    $size=Get-TaC9RpsRegistry 'HKLM:\SYSTEM\CurrentControlSet\Control\Power' 'HiberFileSizePercent'
    [pscustomobject]@{ FileType=[TaC9.PersonalHibernation]::ReadType(); Size=$size }
}

function Get-TaC9RpsSampleConsent {
    $value=(Get-MpPreference -ErrorAction Stop).SubmitSamplesConsent
    if ($null -eq $value -or [int]$value -notin 0,1,2,3) { throw 'Windows did not report its sample consent setting.' }
    return [int]$value
}

function Add-TaC9RpsGroupOperations {
    param($Operations,$Warnings)
    $platform=Get-TaC9RpsPlatform
    if (!$platform.KnownWindows) { $Warnings.Add('Privacy, app, Explorer and power groups require a supported Windows client.'); return }
    # Reset the view database before setting AllFolders\Shell\FolderType.
    $Operations.Add([pscustomobject]@{Id='personal-explorer-views';Type='ExplorerViews';Label='Reset saved Explorer folder views'})
    try {
        $managed=Get-TaC9RpsRegistry 'HKLM:\SOFTWARE\Policies\Microsoft\Windows Defender\Spynet' 'SubmitSamplesConsent'
        if ($managed.Exists) { $Warnings.Add('Defender sample consent is managed by policy.') }
        else {
            $consent=Get-TaC9RpsSampleConsent
            if ($consent -in 1,3) { $Operations.Add([pscustomobject]@{Id='personal-sample-consent';Type='SampleConsent';Label='Ask before sending Defender samples';Before=$consent}) }
        }
    } catch { $Warnings.Add('Defender sample consent unavailable: '+$_.Exception.Message) }
    foreach ($definition in @(Get-TaC9RpsGroupRegistry)) {
        $label=$definition.Label+' / '+$definition.Name
        try {
            $before=Get-TaC9RpsRegistry $definition.Path $definition.Name
            Assert-TaC9RpsRegistryState $before
        } catch {
            $Warnings.Add($label+' skipped because its original value could not be saved: '+$_.Exception.Message)
            continue
        }
        $Operations.Add([pscustomobject]@{Id=('group-'+$Operations.Count);Type='GroupRegistry';Label=$label;Path=$definition.Path;Name=$definition.Name;Before=$before})
    }
    if ($platform.Build -ge 22000) {
        $path='HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer'
        try {
            $before=Get-TaC9RpsRegistry $path 'SettingsPageVisibility'
            $null=Get-TaC9RpsAiVisibility $before
            $Operations.Add([pscustomobject]@{Id='personal-ai-page';Type='AiVisibility';Label='Windows AI settings page';Before=$before})
        } catch { $Warnings.Add('Windows AI page skipped: '+$_.Exception.Message) }
    }
    try {
        $packages=@(Get-TaC9RpsAiPackages)
        foreach ($locked in @($packages | Where-Object { !$_.Removable })) { $Warnings.Add('Windows protects this app: '+$locked.Name) }
        $selected=@($packages | Where-Object Removable | ForEach-Object { $_.Kind+'|'+$_.Id } | Sort-Object -Unique)
        if ($selected.Count) { $Operations.Add([pscustomobject]@{Id='personal-ai-apps';Type='AiPackages'; Label='Remove installed Widgets, Copilot and Office Hub packages';Packages=$selected}) }
    } catch { $Warnings.Add('App package inventory unavailable: '+$_.Exception.Message) }
    try {
        $state=Get-TaC9RpsHibernation
        if ($state.FileType -gt 0) {
            $op=[pscustomobject]@{Id='personal-hibernation';Type='Hibernation';Label='Turn off hibernation';Before=$state}
            Assert-TaC9RpsGroupOperation $op
            $Operations.Add($op)
        }
    } catch { $Warnings.Add('Hibernation skipped: '+$_.Exception.Message) }
}

function Assert-TaC9RpsGroupOperation {
    param($Operation)
    switch ($Operation.Type) {
        'GroupRegistry' {
            $definition=@(Get-TaC9RpsGroupRegistry | Where-Object { $_.Path -eq $Operation.Path -and $_.Name -eq $Operation.Name })
            if ($definition.Count -ne 1) { throw 'Unknown Personal Settings registry target.' }
            Assert-TaC9RpsRegistryState $Operation.Before
        }
        'AiVisibility' {
            if ($Operation.Id -ne 'personal-ai-page') { throw 'Invalid AI visibility operation.' }
            Assert-TaC9RpsRegistryState $Operation.Before
            $null=Get-TaC9RpsAiVisibility $Operation.Before
        }
        'ExplorerViews' { if ($Operation.Id -ne 'personal-explorer-views') { throw 'Invalid folder view operation.' } }
        'SampleConsent' { if ($Operation.Id -ne 'personal-sample-consent' -or $Operation.Before -notin 1,3) { throw 'Invalid sample consent backup.' } }
        'AiPackages' {
            if ($Operation.Id -ne 'personal-ai-apps' -or !@($Operation.Packages).Count -or @($Operation.Packages).Count -gt 256) { throw 'Invalid app removal inventory.' }
            foreach ($id in $Operation.Packages) { if ($id -notmatch '^(Installed|Provisioned)\|[a-z0-9._~-]+_(cw5n1h2txyewy|8wekyb3d8bbwe)$') { throw 'Invalid saved package identity.' } }
        }
        'Hibernation' {
            if ($Operation.Id -ne 'personal-hibernation' -or $Operation.Before.FileType -notin 1,2) { throw 'Invalid hibernation backup.' }
            $size=$Operation.Before.Size
            Assert-TaC9RpsRegistryState $size
            if ($size.Exists -and ($size.Kind -ne 'DWord' -or [int]$size.Value -lt 0 -or [int]$size.Value -gt 100)) { throw 'Invalid hibernation size.' }
        }
        default { throw 'Unknown Personal Settings group operation.' }
    }
}

function Set-TaC9RpsGroupOperation {
    param($Operation,[bool]$Restore)
    Assert-TaC9RpsGroupOperation $Operation
    switch ($Operation.Type) {
        'SampleConsent' {
            $managed=Get-TaC9RpsRegistry 'HKLM:\SOFTWARE\Policies\Microsoft\Windows Defender\Spynet' 'SubmitSamplesConsent'
            if ($managed.Exists) { return [pscustomobject]@{State='WARN';Verified=$false;Detail='Windows policy manages Defender sample consent.'} }
            $desired=if ($Restore) { [int]$Operation.Before } else { 0 }
            try {
                if ((Get-TaC9RpsSampleConsent) -ne $desired) {
                    Set-MpPreference -SubmitSamplesConsent $desired -ErrorAction Stop
                    if ((Get-TaC9RpsSampleConsent) -ne $desired) { throw 'Windows did not confirm a change.' }
                }
            } catch { return [pscustomobject]@{State='WARN';Verified=$false;Detail=('Defender sample consent: '+$_.Exception.Message)} }
        }
        'GroupRegistry' {
            $definition=Get-TaC9RpsGroupRegistry | Where-Object { $_.Path -eq $Operation.Path -and $_.Name -eq $Operation.Name }
            $target=if ($Restore) { $Operation.Before } else { $definition.Desired }
            if (!(Test-TaC9RpsTweakStateEqual (Get-TaC9RpsRegistry $definition.Path $definition.Name) $target)) { Set-TaC9RpsRegistry $definition.Path $definition.Name $target }
        }
        'AiVisibility' {
            $path='HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer'
            $live=Get-TaC9RpsRegistry $path 'SettingsPageVisibility'
            $target=if ($Restore) { $Operation.Before } else { [pscustomobject]@{ Exists=$true;Kind='String';Value=(Get-TaC9RpsAiVisibility $live) } }
            if (!(Test-TaC9RpsTweakStateEqual $live $target)) { Set-TaC9RpsRegistry $path 'SettingsPageVisibility' $target }
        }
        'ExplorerViews' {
            if ($Restore) { return [pscustomobject]@{State='WARN';Detail='Explorer layout preferences were restored where captured. Reset folder-view history cannot be recovered.'} }
            foreach ($name in 'Bags','BagMRU') {
                $root='Registry::HKEY_CURRENT_USER\Software\Classes\Local Settings\Software\Microsoft\Windows\Shell'
                $path=$root+'\'+$name
                if (Test-Path -LiteralPath $path -ErrorAction Stop) {
                    $resolved=(Get-Item -LiteralPath $path -ErrorAction Stop).Name
                    if (('Registry::'+$resolved) -ine $path) { throw 'Explorer view database path did not match its fixed location.' }
                    Remove-Item -LiteralPath $path -Recurse -Force -ErrorAction Stop
                    if (Test-Path -LiteralPath $path -ErrorAction Stop) { throw "Explorer still reports the $name database." }
                }
            }
        }
        'AiPackages' {
            if ($Restore) { return [pscustomobject]@{State='WARN';Detail='Removed Windows apps may need to be reinstalled from their original source.'} }
            $failures=@()
            foreach ($pkg in @(Get-TaC9RpsAiPackages)) {
                if (!$pkg.Removable -or $Operation.Packages -notcontains ($pkg.Kind+'|'+$pkg.Id)) { continue }
                try {
                    if ($pkg.Kind -eq 'Installed') { Remove-AppxPackage -AllUsers -Package $pkg.Id -ErrorAction Stop }
                    else { Remove-AppxProvisionedPackage -Online -PackageName $pkg.Id -ErrorAction Stop | Out-Null }
                } catch { $failures+=($pkg.Name+': '+$_.Exception.Message) }
            }
            $remaining=@(Get-TaC9RpsAiPackages | Where-Object { $Operation.Packages -contains ($_.Kind+'|'+$_.Id) })
            if ($remaining.Count) { throw ('Windows retained '+(($remaining.Name | Sort-Object -Unique) -join ', ')+'. '+($failures -join ' ')) }
        }
        'Hibernation' {
            $type=[int]$Operation.Before.FileType
            $live=Get-TaC9RpsHibernation
            if (!$Restore) {
                if ($live.FileType -ne 0) { $null=Invoke-TaC9RpsNative 'powercfg.exe' @('/hibernate','off') }
                if ((Get-TaC9RpsHibernation).FileType -ne 0) { throw 'Windows still reports a hibernation file.' }
            } else {
                $size=$Operation.Before.Size
                if ($live.FileType -ne $type -or !(Test-TaC9RpsTweakStateEqual $live.Size $size)) {
                    $null=Invoke-TaC9RpsNative 'powercfg.exe' @('/hibernate','on')
                    $null=Invoke-TaC9RpsNative 'powercfg.exe' @('/hibernate','/size','0')
                    $mode=if ($type -eq 1) { 'reduced' } else { 'full' }
                    $null=Invoke-TaC9RpsNative 'powercfg.exe' @('/hibernate','/type',$mode)
                    if ($type -eq 2 -and $size.Exists -and [int]$size.Value -gt 0) { $null=Invoke-TaC9RpsNative 'powercfg.exe' @('/hibernate','/size',([string]$size.Value)) }
                    Set-TaC9RpsRegistry 'HKLM:\SYSTEM\CurrentControlSet\Control\Power' 'HiberFileSizePercent' $size
                }
                if ((Get-TaC9RpsHibernation).FileType -ne $type) { throw 'Windows did not restore the previous hibernation mode.' }
            }
        }
    }
}

# Direct IPv6 operations for the reviewed Personal Settings worker.
function Get-TaC9RpsIpv6Bindings {
    $adapters=@(Get-NetAdapter -ErrorAction Stop)
    foreach ($binding in @(Get-NetAdapterBinding -ComponentID ms_tcpip6 -ErrorAction Stop)) {
        if ($binding.ComponentID -ine 'ms_tcpip6') { continue }
        $match=@($adapters | Where-Object {
            $_.Name -eq $binding.Name -and $_.InterfaceDescription -eq $binding.InterfaceDescription -and
            -not $_.Hidden -and $_.Status -ne 'Not Present'
        })
        $guid=[guid]::Empty
        $identified=$match.Count -eq 1 -and [guid]::TryParse([string]$match[0].InterfaceGuid,[ref]$guid) -and $guid -ne [guid]::Empty
        [pscustomobject]@{
            Guid=$guid.ToString('D')
            PnpId=if ($identified) { [string]$match[0].PnPDeviceID } else { '' }
            BindingId=[string]$binding.InstanceID
            Binding=$binding
        }
    }
}

function Add-TaC9RpsIpv6Operations {
    param($Operations,$Warnings)
    $path='HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip6\Parameters'
    $policy=Get-TaC9RpsRegistry $path 'DisabledComponents'
    $Operations.Add([pscustomobject]@{ Id='ipv6-policy'; Type='Ipv6Policy'; Label='Disable IPv6 in Windows (restart required)'; Path=$path; Name='DisabledComponents'; Before=$policy })
    try {
        $bindings=@(Get-TaC9RpsIpv6Bindings)
        if ($bindings.Count -eq 0) { $Warnings.Add('IPv6 adapter bindings: Windows reported no visible IPv6 binding.') }
        foreach ($item in $bindings) {
            if ($item.Guid -eq [guid]::Empty.ToString() -or [string]::IsNullOrWhiteSpace($item.PnpId) -or [string]::IsNullOrWhiteSpace($item.BindingId) -or $item.Binding.Enabled -isnot [bool] -or @($bindings | Where-Object Guid -eq $item.Guid).Count -ne 1) {
                $Warnings.Add('IPv6 binding skipped, its adapter identity or original state could not be verified: ' + $item.Binding.Name)
                continue
            }
            $Operations.Add([pscustomobject]@{
                Id=('ipv6-binding-' + $item.Guid); Type='Ipv6Binding'; Label=('Disable IPv6 binding on ' + $item.Binding.Name)
                Guid=$item.Guid; PnpId=$item.PnpId; BindingId=$item.BindingId; Before=[bool]$item.Binding.Enabled
            })
        }
    } catch { $Warnings.Add('IPv6 adapter bindings could not be inventoried: ' + $_.Exception.Message) }
}

function Assert-TaC9RpsIpv6Operation {
    param($Operation)
    if ($Operation.Type -eq 'Ipv6Policy') {
        if ($Operation.Id -ne 'ipv6-policy' -or $Operation.Path -ne 'HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip6\Parameters' -or $Operation.Name -ne 'DisabledComponents') { throw 'Invalid IPv6 registry target.' }
        Assert-TaC9RpsRegistryState $Operation.Before
        return
    }
    $guid=[guid]::Empty
    if ($Operation.Type -ne 'Ipv6Binding' -or -not [guid]::TryParseExact([string]$Operation.Guid,'D',[ref]$guid) -or $guid -eq [guid]::Empty -or $Operation.Id -ne ('ipv6-binding-' + $guid.ToString('D')) -or $Operation.Before -isnot [bool]) { throw 'Invalid IPv6 binding identity or saved state.' }
    foreach ($identity in @($Operation.PnpId,$Operation.BindingId)) {
        if ($identity -isnot [string] -or [string]::IsNullOrWhiteSpace($identity) -or $identity.Length -gt 2048 -or $identity -match '[\x00-\x1F]') { throw 'Invalid saved IPv6 adapter identity.' }
    }
}

function Get-TaC9RpsSavedIpv6Binding {
    param($Operation)
    $match=@(Get-TaC9RpsIpv6Bindings | Where-Object {
        $_.Guid -eq $Operation.Guid -and $_.PnpId -eq $Operation.PnpId -and $_.BindingId -eq $Operation.BindingId
    })
    if ($match.Count -ne 1 -or $match[0].Binding.Enabled -isnot [bool]) { throw 'The original IPv6 adapter binding is unavailable. Reconnect the original adapter and retry.' }
    return $match[0].Binding
}

function Set-TaC9RpsIpv6Operation {
    param($Operation,[bool]$Restore)
    Assert-TaC9RpsIpv6Operation $Operation
    if ($Operation.Type -eq 'Ipv6Policy') {
        $desired=if ($Restore) { $Operation.Before } else { [pscustomobject]@{ Exists=$true; Kind='DWord'; Value=255 } }
        $current=Get-TaC9RpsRegistry $Operation.Path $Operation.Name
        if (Test-TaC9RpsTweakStateEqual $current $desired) { return }
        Set-TaC9RpsRegistry $Operation.Path $Operation.Name $desired
        return [pscustomobject]@{ RestartRequired=$true }
    }
    $desired=$Restore -and $Operation.Before
    $binding=Get-TaC9RpsSavedIpv6Binding $Operation
    if ($binding.Enabled -eq $desired) { return }
    # A freshly resolved CIM instance targets one binding even if the adapter
    # was renamed or its friendly name contains PowerShell wildcard characters.
    Set-NetAdapterBinding -InputObject $binding -Enabled $desired -Confirm:$false -ErrorAction Stop
    for ($attempt=1; $attempt -le 5; $attempt++) {
        try {
            $after=Get-TaC9RpsSavedIpv6Binding $Operation
            if ($after.Enabled -eq $desired) { return }
        } catch { if ($attempt -eq 5) { throw } }
        if ($attempt -lt 5) { Start-Sleep -Milliseconds 300 }
    }
    throw 'Windows did not confirm the requested IPv6 adapter binding state.'
}

# Sign-in applications registered through Run and the two Startup folders.
# Only the approval flag is writable. Launch targets are display data.
function Get-TaC9StartupLocations {
    $runKey = 'SOFTWARE\Microsoft\Windows\CurrentVersion\Run'
    $locations = @(
        @{ hive='HKCU'; source='Run'; path="HKCU:\$runKey"; folder=$false }
        @{ hive='HKLM'; source='Run'; path="HKLM:\$runKey"; folder=$false }
        @{ hive='HKCU'; source='StartupFolder'; path=[Environment]::GetFolderPath('Startup'); folder=$true }
        @{ hive='HKLM'; source='StartupFolder'; path=[Environment]::GetFolderPath('CommonStartup'); folder=$true }
    )
    if ([Environment]::Is64BitOperatingSystem) {
        $locations += @{ hive='HKLM'; source='Run32'; path='HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Run'; folder=$false }
    }
    $locations
}

function Get-TaC9StartupEntryId {
    param($Location, [string]$Name, [string]$Identity)
    $value = $Location.hive + [char]0 + $Location.source + [char]0 + $Name + [char]0 + $Identity
    $sha = [Security.Cryptography.SHA256]::Create()
    try { [BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($value))).Replace('-','').ToLowerInvariant() }
    finally { $sha.Dispose() }
}

function Get-TaC9StartupApproval {
    param($Key, [string]$Name)
    if ($null -eq $Key -or $Key.GetValueNames() -notcontains $Name) { return $true }
    $data = $Key.GetValue($Name)
    if ($data -isnot [byte[]] -or $data.Length -ne 12) { return $null }
    switch ([BitConverter]::ToUInt32($data,0)) {
        2 { return $true }
        3 { return $false }
    }
    return $null
}

function Get-TaC9StartupApps {
    $items = New-Object 'System.Collections.Generic.List[object]'
    $warnings = New-Object 'System.Collections.Generic.List[string]'
    foreach ($location in Get-TaC9StartupLocations) {
        $approval = $null
        $source = $null
        try {
            if (-not $location.path -or -not (Test-Path -LiteralPath $location.path -ErrorAction Stop)) { continue }
            $entries = @()
            if ($location.folder) {
                $entries = @(Get-ChildItem -LiteralPath $location.path -File -Force -ErrorAction Stop |
                    Where-Object { $_.Name -notin @('desktop.ini','Thumbs.db') -and -not ($_.Attributes -band [IO.FileAttributes]::System) } |
                    ForEach-Object { [pscustomobject]@{ name=$_.Name; action=$_.FullName; identity=($_.FullName + '|' + $_.Length + '|' + $_.LastWriteTimeUtc.Ticks) } })
            } else {
                $source = Get-Item -LiteralPath $location.path -ErrorAction Stop
                $entries = @(foreach ($name in $source.GetValueNames()) {
                    if (-not $name -or $source.GetValueKind($name) -notin @('String','ExpandString')) { continue }
                    $action = [string]$source.GetValue($name,$null,[Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
                    if (-not [string]::IsNullOrWhiteSpace($action)) { [pscustomobject]@{ name=$name; action=$action; identity=$action } }
                })
            }
            $approvalPath = $location.hive + ':\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\' + $location.source
            if (Test-Path -LiteralPath $approvalPath -ErrorAction Stop) { $approval = Get-Item -LiteralPath $approvalPath -ErrorAction Stop }
            foreach ($entry in $entries) {
                $enabled = Get-TaC9StartupApproval $approval $entry.name
                $scope = if ($location.hive -eq 'HKCU') { 'Current user' } else { 'All users' }
                $state = if ($null -eq $enabled) { 'Windows managed' } elseif ($enabled) { 'Enabled' } else { 'Disabled' }
                $items.Add([pscustomobject]@{
                    id=(Get-TaC9StartupEntryId $location $entry.name $entry.identity); name=$entry.name
                    path=$location.path; action=$entry.action; scope=$scope; state=$state; enabled=$enabled
                    type=$(if ($location.folder) { 'Startup folder' } else { 'Registry' })
                    canChange=($null -ne $enabled); reason=$(if ($null -eq $enabled) { 'Windows uses a different approval format for this entry.' } else { '' })
                    source=$location.source; hive=$location.hive
                })
            }
        } catch { $warnings.Add(('Could not read {0}: {1}' -f $location.path,$_.Exception.Message)) }
        finally { if ($null -ne $approval) { $approval.Close() }; if ($null -ne $source) { $source.Close() } }
    }
    [pscustomobject]@{ items=@($items.ToArray() | Sort-Object name,scope,source); warnings=$warnings.ToArray() }
}

function Set-TaC9StartupApp {
    param([Parameter(Mandatory)][ValidatePattern('^[0-9a-f]{64}$')][string]$Id, [Parameter(Mandatory)][bool]$Enabled)
    $matchesById = @((Get-TaC9StartupApps).items | Where-Object { $_.id -ceq $Id })
    if ($matchesById.Count -ne 1) { throw 'The startup entry changed or is no longer available. Refresh the list.' }
    $item = $matchesById[0]
    if (-not $item.canChange) { throw $item.reason }
    $root = $null
    $key = $null
    try {
        $root = Get-Item -LiteralPath ($item.hive + ':\') -ErrorAction Stop
        $path = 'SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\' + $item.source
        $key = $root.OpenSubKey($path,$true)
        $current = Get-TaC9StartupApproval $key $item.name
        if ($null -eq $current) { throw 'The Windows approval state changed. Refresh the list.' }
        if ($current -ne $Enabled) {
            if ($null -eq $key) {
                $software = $root.OpenSubKey('SOFTWARE',$true)
                if ($null -eq $software) { throw 'Windows could not open the startup approval location.' }
                try { $key = $software.CreateSubKey($path.Substring('SOFTWARE\'.Length)) }
                finally { $software.Close() }
            }
            $bytes = New-Object 'byte[]' 12
            if ($Enabled) { $bytes[0] = 2 }
            else {
                $bytes[0] = 3
                [BitConverter]::GetBytes([DateTime]::UtcNow.ToFileTimeUtc()).CopyTo($bytes,4)
            }
            $key.SetValue($item.name,$bytes,[Microsoft.Win32.RegistryValueKind]::Binary)
        }
        if ((Get-TaC9StartupApproval $key $item.name) -ne $Enabled) { throw 'Windows did not confirm the startup setting.' }
    } finally { if ($null -ne $key) { $key.Close() }; if ($null -ne $root) { $root.Close() } }
    $verb = if ($Enabled) { 'enabled' } else { 'disabled' }
    [pscustomobject]@{ success=$true; id=$Id; enabled=$Enabled; message=($item.name + ' ' + $verb + ' at sign-in.') }
}

# Task Scheduler owns these records. Only the Enabled flag is changed.
function Get-TaC9TaskTriggerText {
    param([object]$Trigger)
    $type = [string]$Trigger.CimClass.CimClassName
    $text = switch ($type) {
        'MSFT_TaskBootTrigger' { 'At startup' }
        'MSFT_TaskLogonTrigger' { 'At sign-in' }
        'MSFT_TaskIdleTrigger' { 'When idle' }
        'MSFT_TaskEventTrigger' { 'On an event' }
        'MSFT_TaskRegistrationTrigger' { 'On registration or update' }
        'MSFT_TaskSessionStateChangeTrigger' { 'On session state change' }
        'MSFT_TaskDailyTrigger' {
            if ($Trigger.DaysInterval -gt 1) { 'Every {0} days' -f $Trigger.DaysInterval } else { 'Daily' }
        }
        'MSFT_TaskWeeklyTrigger' {
            $days = @('Sun','Mon','Tue','Wed','Thu','Fri','Sat')
            $scheduledDays = for ($i=0; $i -lt $days.Count; $i++) {
                if (([int]$Trigger.DaysOfWeek -band (1 -shl $i)) -ne 0) { $days[$i] }
            }
            $interval = if ($Trigger.WeeksInterval -gt 1) { 'Every {0} weeks' -f $Trigger.WeeksInterval } else { 'Weekly' }
            if ($scheduledDays) { $interval += ' (' + ($scheduledDays -join ', ') + ')' }
            $interval
        }
        'MSFT_TaskMonthlyTrigger' { 'Monthly' }
        'MSFT_TaskMonthlyDOWTrigger' { 'Monthly by weekday' }
        'MSFT_TaskTimeTrigger' { 'At scheduled time' }
        default { 'Custom trigger' }
    }
    if ($Trigger.StartBoundary) { $text += ' from ' + [string]$Trigger.StartBoundary }
    if ($Trigger.Repetition.Interval) { $text += ' (repeat ' + [string]$Trigger.Repetition.Interval + ')' }
    if ($Trigger.Enabled -eq $false) { $text += ' (trigger disabled)' }
    return $text
}

function Get-TaC9TaskProtectionReason {
    param([object]$Task)
    if ($Task.TaskPath -match '^\\(Microsoft|Windows)(\\|$)' -or $Task.Author -match 'Microsoft (Corporation|Windows)' -or $Task.TaskName -match '^Microsoft') {
        return 'Managed by Windows or Microsoft.'
    }
    $actions = @($Task.Actions | Where-Object { $_ })
    $target = @($Task.TaskPath,$Task.TaskName) + @($actions | ForEach-Object { $_.Execute; $_.Arguments })
    $identity = $target -join ' '
    if ($identity -match 'TaC[-_ ]*9|Intelligent StandbyList Cleaner' -or $Task.Author -match '^TaC9( Suite| PC Optimizations)?$') {
        return 'Managed by the TaC9 Suite.'
    }
    if (($identity + ' ' + $Task.Author) -match 'Antimalware|Anti[- ]?virus|Defender|SecurityHealth|BitLocker|SecureBoot|MpCmdRun|MsMpEng|CrowdStrike|SentinelOne|Sophos|Malwarebytes|Kaspersky|McAfee|Symantec|Norton|Avast|\bESET\b|Endpoint[ -]?(Protection|Security)') {
        return 'Security or endpoint protection task.'
    }
    if ($Task.Principal.LogonType -eq 'ServiceAccount' -or $Task.Principal.UserId -match '^(SYSTEM|LOCAL ?SERVICE|NETWORK ?SERVICE|NT AUTHORITY\\.*|S-1-5-(18|19|20))$') {
        return 'Runs under a Windows service account.'
    }
    if ($Task.Settings.Enabled -isnot [bool] -or !$actions.Count) {
        return 'Windows did not return enough task information to change its state.'
    }
    return ''
}

function Get-TaC9ScheduledTasks {
    $items = foreach ($task in @(Get-ScheduledTask -ErrorAction Stop | Sort-Object TaskPath, TaskName)) {
        $actions = @(
            foreach ($action in @($task.Actions | Where-Object { $_ })) {
                if ($action.Execute) { [string]$action.Execute }
                elseif ($action.ClassId) { 'COM handler ' + [string]$action.ClassId }
                else { 'Custom task action' }
            }
        )
        $triggers = @($task.Triggers | Where-Object { $_ } | ForEach-Object { Get-TaC9TaskTriggerText $_ })
        $reason = Get-TaC9TaskProtectionReason $task
        [pscustomobject]@{
            id = [string]$task.TaskPath + [string]$task.TaskName
            name = [string]$task.TaskName
            path = [string]$task.TaskPath
            author = [string]$task.Author
            enabled = if ($task.Settings.Enabled -is [bool]) { $task.Settings.Enabled } else { $null }
            state = if ($task.State) { [string]$task.State } else { 'Unknown' }
            canChange = !$reason
            reason = $reason
            action = if ($actions.Count) { $actions -join ' | ' } else { 'Action unavailable' }
            schedule = if ($triggers.Count) { $triggers -join ' | ' } else { 'No automatic triggers' }
        }
    }
    return [pscustomobject]@{ items = @($items | Where-Object { $_ }) }
}

function Find-TaC9ScheduledTask {
    param([string]$Id)
    # Compare against the scheduler's complete identity without passing user input
    # through the TaskName / TaskPath wildcard filters.
    $matches = @(Get-ScheduledTask -ErrorAction Stop | Where-Object { ([string]$_.TaskPath + [string]$_.TaskName) -ieq $Id })
    if ($matches.Count -ne 1) { throw 'The selected scheduled task is no longer available. Refresh the list.' }
    return $matches[0]
}

function Set-TaC9ScheduledTask {
    param([Parameter(Mandatory=$true)][string]$Id, [Parameter(Mandatory=$true)][bool]$Enabled)
    $task = Find-TaC9ScheduledTask $Id
    $reason = Get-TaC9TaskProtectionReason $task
    if ($reason) { throw $reason }
    if ($task.Settings.Enabled -ne $Enabled) {
        if ($Enabled) { Enable-ScheduledTask -InputObject $task -ErrorAction Stop | Out-Null }
        else { Disable-ScheduledTask -InputObject $task -ErrorAction Stop | Out-Null }
        $task = Find-TaC9ScheduledTask $Id
    }
    if ($task.Settings.Enabled -isnot [bool] -or $task.Settings.Enabled -ne $Enabled) {
        throw 'Task Scheduler did not confirm the requested state. Refresh the list and try again.'
    }
    $status = if ($Enabled) { 'enabled' } else { 'disabled' }
    return [pscustomobject]@{ success=$true; id=$Id; enabled=$Enabled; message=('{0} is {1}.' -f $task.TaskName,$status) }
}

# Windows preference definitions. Only these registry paths, values and choices are writable.
function New-TaC9PreferenceTarget {
    param([string]$Path,[AllowEmptyString()][string]$Name,[hashtable]$Values,[string]$Kind='DWord')
    [pscustomobject]@{ path=$Path; name=$Name; kind=$Kind; values=$Values }
}
function New-TaC9Preference {
    param([string]$Id,[string]$Name,[string]$Category,[string]$Description,[object[]]$Targets,[string]$Gate='Windows',[string]$Effect='Sign out and back in to refresh the Windows shell.',[string[]]$Choices=@('on','off'),[string[]]$Labels=@('On','Off'),[string]$RecommendedChoice)
    $options=for ($i=0;$i -lt $Choices.Count;$i++) { [pscustomobject]@{id=$Choices[$i];label=$Labels[$i]} }
    # The reference is the owner's PC. Never derive a customer's recommendation from that customer's registry.
    if ($RecommendedChoice -eq 'windows-default') {
        $options += [pscustomobject]@{id='windows-default'; label='Windows default'; referenceOnly=$true}
    } elseif ($RecommendedChoice -eq 'tac9-custom') {
        foreach ($target in $Targets) {
            if (!$target.values.ContainsKey('tac9-custom')) { throw "Incomplete TaC9 reference for $Id." }
        }
        $options += [pscustomobject]@{id='tac9-custom'; label='TaC9 custom'; referenceOnly=$true}
    }
    # Available choices can differ by Windows build, as with taskbar Search.
    $recommended=if ($options.id -ccontains $RecommendedChoice) { $RecommendedChoice }
    [pscustomobject]@{id=$Id;name=$Name;category=$Category;description=$Description;targets=$Targets;gate=$Gate;effect=$Effect;options=@($options);ownerChoice=$RecommendedChoice;recommendedChoice=$recommended}
}
function Get-TaC9PreferenceIconPath {
    Join-Path ([Environment]::GetFolderPath('CommonProgramFiles')) 'TaC9\WindowsPreferences\transparent.ico'
}
function Get-TaC9PreferenceDefinitions {
    param($Platform)
    $explorer='HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer'
    $advanced=$explorer+'\Advanced'
    $ui='HKCU:\Software\Microsoft\Windows\CurrentVersion'
    $machine='HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion'
    $control='HKLM:\SYSTEM\CurrentControlSet\Control'
    $enabled=@{on=1;off=0}; $inverse=@{on=0;off=1}
    $restart='Restart Windows to apply this setting.'
    foreach ($icon in @(
        @('this-pc','This PC desktop icon','Open drives and attached devices from the desktop.','{20D04FE0-3AEA-1069-A2D8-08002B30309D}','off'),
        @('recycle-bin','Recycle Bin desktop icon','Show or hide the desktop link to deleted items.','{645FF040-5081-101B-9F08-00AA002F954E}','windows-default'),
        @('user-files','User folder desktop icon','Show your Windows profile folder on the desktop.','{59031a47-3f72-44a7-89c5-5595fe6b30ee}','windows-default'),
        @('network','Network desktop icon','Show the desktop shortcut for browsing network devices.','{F02C1A0D-BE21-4350-88B0-7367FC96EF3C}','off'),
        @('control-panel','Control Panel desktop icon','Open the classic Control Panel from your desktop.','{5399E694-6CE5-4D6C-8FCE-1D8870FDCBA0}','off')
    )) {
        New-TaC9Preference $icon[0] $icon[1] 'Desktop' $icon[2] (New-TaC9PreferenceTarget ($explorer+'\HideDesktopIcons\NewStartPanel') $icon[3] $inverse) -RecommendedChoice $icon[4]
    }
    New-TaC9Preference 'desktop-icons' 'Desktop icons' 'Desktop' 'Show or hide the icons already on your desktop.' (New-TaC9PreferenceTarget $advanced 'HideIcons' $inverse) -RecommendedChoice 'on'
    New-TaC9Preference 'shortcut-arrow' 'Shortcut arrows' 'Desktop' 'Show the standard arrow on shortcut icons, or use a transparent overlay.' (New-TaC9PreferenceTarget ($machine+'\Explorer\Shell Icons') '29' @{on=$null;off=(Get-TaC9PreferenceIconPath)} 'String') -RecommendedChoice 'on'

    $bar='HKCU:\Software\Microsoft\GameBar'
    $games='HKCU:\System\GameConfigStore'
    New-TaC9Preference 'game-mode' 'Game Mode' 'Gaming' 'Use Windows Game Mode while a game is running.' @(
        New-TaC9PreferenceTarget $bar 'AutoGameModeEnabled' $enabled
        New-TaC9PreferenceTarget $bar 'AllowAutoGameMode' $enabled
    ) -Effect 'Restart the game after changing this setting.' -RecommendedChoice 'on'
    New-TaC9Preference 'game-bar' 'Game Bar controls' 'Gaming' 'Control Game Bar startup prompts and its controller shortcut.' @(
        New-TaC9PreferenceTarget $games 'GameBarEnabled' @{on=1;off=0;'tac9-custom'=$null}
        New-TaC9PreferenceTarget $bar 'ShowStartupPanel' @{on=1;off=0;'tac9-custom'=0}
        New-TaC9PreferenceTarget $bar 'UseNexusForGameBarEnabled' @{on=1;off=0;'tac9-custom'=0}
    ) -Effect 'Reopen Game Bar or the game. Behavior varies with the installed Game Bar version.' -RecommendedChoice 'tac9-custom'
    New-TaC9Preference 'background-recording' 'Background game recording' 'Gaming' 'Allow Windows to keep recent gameplay available for clips. An administrator policy can override this choice.' @(
        New-TaC9PreferenceTarget ($ui+'\GameDVR') 'AppCaptureEnabled' @{on=1;off=0;'tac9-custom'=0}
        New-TaC9PreferenceTarget ($ui+'\GameDVR') 'HistoricalCaptureEnabled' @{on=1;off=0;'tac9-custom'=$null}
        New-TaC9PreferenceTarget $games 'GameDVR_Enabled' @{on=1;off=0;'tac9-custom'=0}
        New-TaC9PreferenceTarget $games 'GameDVR_HistoricalCaptureEnabled' @{on=1;off=0;'tac9-custom'=$null}
    ) -Effect 'Start a new game session to use the changed capture settings.' -RecommendedChoice 'tac9-custom'
    $mouse='HKCU:\Control Panel\Mouse'
    New-TaC9Preference 'pointer-precision' 'Enhance pointer precision' 'Gaming' 'Adjust Windows pointer acceleration. Games using raw input can ignore this preference.' @(
        New-TaC9PreferenceTarget $mouse 'MouseSpeed' @{on='1';off='0'} 'String'
        New-TaC9PreferenceTarget $mouse 'MouseThreshold1' @{on='6';off='0'} 'String'
        New-TaC9PreferenceTarget $mouse 'MouseThreshold2' @{on='10';off='0'} 'String'
    ) -RecommendedChoice 'off'
    New-TaC9Preference 'fullscreen-optimizations' 'Fullscreen optimizations' 'Gaming' 'Use Windows fullscreen defaults or request the legacy fullscreen behavior for this user.' @(
        New-TaC9PreferenceTarget $games 'GameDVR_FSEBehaviorMode' @{on=$null;off=2}
        New-TaC9PreferenceTarget $games 'GameDVR_FSEBehavior' @{on=$null;off=2}
        New-TaC9PreferenceTarget $games 'GameDVR_HonorUserFSEBehaviorMode' @{on=$null;off=1}
        New-TaC9PreferenceTarget $games 'GameDVR_DXGIHonorFSEWindowsCompatible' @{on=$null;off=1}
    ) -Effect 'Restart the game. The display mode and Windows build affect whether the game honors these values.' -RecommendedChoice 'on'
    New-TaC9Preference 'gpu-scheduling' 'Hardware GPU scheduling' 'Gaming' 'Hand more GPU scheduling work to a display adapter whose driver reports support.' (New-TaC9PreferenceTarget ($control+'\GraphicsDrivers') 'HwSchMode' @{on=2;off=1}) 'HAGS' $restart -RecommendedChoice 'on'
    New-TaC9Preference 'dlss-indicator' 'NVIDIA DLSS indicator' 'Gaming' 'Select when the NVIDIA driver may display its DLSS diagnostic overlay.' (New-TaC9PreferenceTarget 'HKLM:\SOFTWARE\NVIDIA Corporation\Global\NGXCore' 'ShowDlssIndicator' @{off=0;debug=1;all=1024}) 'NVIDIA' 'Restart the DLSS game to view the change.' @('off','debug','all') @('Off','Debug builds','All supported builds') -RecommendedChoice 'off'

    $prefs='Preferences'
    New-TaC9Preference 'taskbar-alignment' 'Taskbar alignment' $prefs 'Place the taskbar buttons at the left or center of the taskbar.' (New-TaC9PreferenceTarget $advanced 'TaskbarAl' @{left=0;center=1}) -Gate Win11 -Choices @('left','center') -Labels @('Left','Center') -RecommendedChoice 'center'
    $combine=@{always=0;full=1;never=2}
    New-TaC9Preference 'combine-buttons' 'Combine taskbar buttons' $prefs 'Choose how windows from the same app are grouped on the main taskbar and additional displays.' @(
        New-TaC9PreferenceTarget $advanced 'TaskbarGlomLevel' $combine
        New-TaC9PreferenceTarget $advanced 'MMTaskbarGlomLevel' $combine
    ) -Gate Combine -Choices @('always','full','never') -Labels @('Always','When full','Never') -RecommendedChoice 'windows-default'
    New-TaC9Preference 'widgets-button' 'Widgets button' $prefs 'Show or hide the Widgets entry on the Windows 11 taskbar.' (New-TaC9PreferenceTarget $advanced 'TaskbarDa' $enabled) -Gate Win11 -RecommendedChoice 'windows-default'
    New-TaC9Preference 'task-view' 'Task View button' $prefs 'Keep Task View accessible from the taskbar.' (New-TaC9PreferenceTarget $advanced 'ShowTaskViewButton' $enabled) -RecommendedChoice 'off'
    New-TaC9Preference 'end-task' 'End task in the taskbar menu' $prefs 'Add End task to the right-click menu for a running app.' (New-TaC9PreferenceTarget ($advanced+'\TaskbarDeveloperSettings') 'TaskbarEndTask' $enabled) -Gate EndTask -RecommendedChoice 'on'
    $theme=$ui+'\Themes\Personalize'
    New-TaC9Preference 'dark-mode' 'Dark mode' $prefs 'Switch the Windows shell and supported apps between dark and light colors.' @(
        New-TaC9PreferenceTarget $theme 'AppsUseLightTheme' $inverse
        New-TaC9PreferenceTarget $theme 'SystemUsesLightTheme' $inverse
    ) -RecommendedChoice 'on'
    New-TaC9Preference 'explorer-notices' 'File Explorer sync notices' $prefs 'Allow sync providers to show notices inside File Explorer.' (New-TaC9PreferenceTarget $advanced 'ShowSyncProviderNotifications' $enabled) -RecommendedChoice 'off'
    New-TaC9Preference 'system-suggestions' 'Windows suggestions' $prefs 'Allow promotional suggestions from the Windows content delivery service where supported.' (New-TaC9PreferenceTarget ($ui+'\ContentDeliveryManager') 'SystemPaneSuggestionsEnabled' $enabled) -RecommendedChoice 'off'
    New-TaC9Preference 'notifications' 'Notification banners' $prefs 'Choose whether Windows may display notification banners, including on the lock screen.' @(
        New-TaC9PreferenceTarget ($ui+'\PushNotifications') 'ToastEnabled' @{on=1;off=0;'tac9-custom'=0}
        New-TaC9PreferenceTarget ($ui+'\PushNotifications') 'LockScreenToastEnabled' @{on=1;off=0;'tac9-custom'=$null}
    ) -RecommendedChoice 'tac9-custom'
    New-TaC9Preference 'compact-explorer' 'Compact Explorer spacing' $prefs 'Reduce the gap between rows in the Windows 11 file list.' (New-TaC9PreferenceTarget $advanced 'UseCompactMode' $enabled) -Gate Win11 -RecommendedChoice 'on'
    New-TaC9Preference 'snap-layouts' 'Snap layout flyout' $prefs 'Show layout choices when hovering over a window maximize button.' (New-TaC9PreferenceTarget $advanced 'EnableSnapAssistFlyout' $enabled) -Gate Win11 -RecommendedChoice 'windows-default'
    New-TaC9Preference 'item-checkboxes' 'File selection checkboxes' $prefs 'Select files using checkboxes in Explorer.' (New-TaC9PreferenceTarget $advanced 'AutoCheckSelect' $enabled) -RecommendedChoice 'off'
    New-TaC9Preference 'file-extensions' 'File name extensions' $prefs 'Show extensions for known file types in Explorer.' (New-TaC9PreferenceTarget $advanced 'HideFileExt' $inverse) -RecommendedChoice 'on'
    New-TaC9Preference 'hidden-files' 'Hidden files' $prefs 'Include files and folders with the Hidden attribute in Explorer views.' (New-TaC9PreferenceTarget $advanced 'Hidden' @{on=1;off=2}) -RecommendedChoice 'on'
    New-TaC9Preference 'clipboard-history' 'Clipboard history' $prefs 'Keep recently copied items available in the Windows + V menu.' (New-TaC9PreferenceTarget 'HKCU:\Software\Microsoft\Clipboard' 'EnableClipboardHistory' $enabled) -Gate Clipboard -RecommendedChoice 'windows-default'
    New-TaC9Preference 'window-shake' 'Title bar window shake' $prefs 'Allow shaking a window title bar to minimize other windows.' (New-TaC9PreferenceTarget $advanced 'DisallowShaking' $inverse) -RecommendedChoice 'windows-default'
    New-TaC9Preference 'clock-seconds' 'Taskbar clock seconds' $prefs 'Include seconds in the Windows taskbar clock.' (New-TaC9PreferenceTarget $advanced 'ShowSecondsInSystemClock' $enabled) -Gate Clock -RecommendedChoice 'windows-default'
    New-TaC9Preference 'explorer-start' 'Open File Explorer to' $prefs 'Choose the initial view for a new File Explorer window.' (New-TaC9PreferenceTarget $advanced 'LaunchTo' @{pc=1;home=2}) -Choices @('pc','home') -Labels @('This PC','Home / Quick access') -RecommendedChoice 'pc'
    New-TaC9Preference 'web-search' 'Web results in Start search' $prefs 'Allow online suggestions in supported versions of Windows Search.' @(
        New-TaC9PreferenceTarget ($ui+'\Search') 'BingSearchEnabled' $enabled
        New-TaC9PreferenceTarget 'HKCU:\Software\Policies\Microsoft\Windows\Explorer' 'DisableSearchBoxSuggestions' $inverse
    ) -RecommendedChoice 'off'
    New-TaC9Preference 'classic-menu' 'Classic context menu' $prefs 'Request the expanded File Explorer context menu using the current user shell override.' (New-TaC9PreferenceTarget 'HKCU:\Software\Classes\CLSID\{86ca1aa0-34aa-4e8b-a509-50c905bae2a2}\InprocServer32' '' @{on='';off=$null} 'String') -Gate Win11 -RecommendedChoice 'on'
    $searchChoices=@('hidden','icon','box');$searchLabels=@('Hidden','Icon','Search box')
    $modernSearch=$Platform.Build -gt 22621 -or ($Platform.Build -eq 22621 -and $Platform.Revision -ge 1344)
    if ($Platform.Build -ge 22000 -and !$modernSearch) { $searchChoices=@('hidden','icon'); $searchLabels=@('Hidden','Icon') }
    if ($modernSearch) { $searchChoices+= 'label'; $searchLabels+= 'Icon and label' }
    New-TaC9Preference 'taskbar-search' 'Taskbar search appearance' $prefs 'Choose how much space Search occupies on the taskbar.' (New-TaC9PreferenceTarget ($ui+'\Search') 'SearchboxTaskbarMode' @{hidden=0;icon=1;box=2;label=3}) -Choices $searchChoices -Labels $searchLabels -RecommendedChoice 'box'
    New-TaC9Preference 'last-active' 'Taskbar last active window' $prefs 'Click a grouped taskbar icon to switch directly to its most recently used window.' (New-TaC9PreferenceTarget $advanced 'LastActiveClick' $enabled) -RecommendedChoice 'windows-default'

    $system='System features'
    New-TaC9Preference 'num-lock' 'Num Lock at sign-in' $system 'Set Num Lock in the current session and at sign-in. Preserve the other keyboard indicator bits.' @(
        New-TaC9PreferenceTarget 'Registry::HKEY_USERS\.DEFAULT\Control Panel\Keyboard' 'InitialKeyboardIndicators' $enabled 'String'
        New-TaC9PreferenceTarget 'HKCU:\Control Panel\Keyboard' 'InitialKeyboardIndicators' $enabled 'String'
    ) -Effect 'The current keyboard changes immediately. Windows uses the sign-in setting at the next login.' -RecommendedChoice 'on'
    New-TaC9Preference 'verbose-status' 'Detailed Windows status messages' $system 'Display more detail during sign-in, startup and shutdown.' (New-TaC9PreferenceTarget ($machine+'\Policies\System') 'VerboseStatus' $enabled) -Effect $restart -RecommendedChoice 'off'
    New-TaC9Preference 'utc-clock' 'Use UTC for the hardware clock' $system 'Interpret the firmware clock as UTC. This affects timekeeping when dual-booting operating systems.' (New-TaC9PreferenceTarget ($control+'\TimeZoneInformation') 'RealTimeIsUniversal' $enabled) -Effect $restart -RecommendedChoice 'windows-default'
    New-TaC9Preference 'dns-resolution' 'Turn off smart multi-homed DNS' $system 'Use Windows DNS client policy to suppress parallel name queries across network interfaces.' (New-TaC9PreferenceTarget 'HKLM:\SOFTWARE\Policies\Microsoft\Windows NT\DNSClient' 'DisableSmartNameResolution' $enabled) -Effect $restart -RecommendedChoice 'windows-default'
    New-TaC9Preference 'developer-mode' 'Developer Mode' $system 'Allow Windows development features for building and testing apps.' (New-TaC9PreferenceTarget ($machine+'\AppModelUnlock') 'AllowDevelopmentWithoutDevLicense' $enabled) -Effect 'Reopen the developer settings page to see the updated preference.' -RecommendedChoice 'on'
    New-TaC9Preference 'trusted-packages' 'Sideload trusted app packages' $system 'Allow installation of app packages signed by a trusted certificate.' (New-TaC9PreferenceTarget ($machine+'\AppModelUnlock') 'AllowAllTrustedApps' $enabled) -Effect 'Applies to subsequent app package installations.' -RecommendedChoice 'windows-default'
    New-TaC9Preference 'long-paths' 'Long Win32 file paths' $system 'Allow applications that opt in to open paths longer than 260 characters.' (New-TaC9PreferenceTarget ($control+'\FileSystem') 'LongPathsEnabled' $enabled) -Gate Anniversary -Effect 'Restart the affected applications. Some processes may need a Windows restart.' -RecommendedChoice 'on'
    New-TaC9Preference 'battery-percent' 'Taskbar battery percentage' $system 'Show the charge percentage beside the battery icon on supported Windows builds.' (New-TaC9PreferenceTarget $advanced 'IsBatteryPercentageEnabled' $enabled) -Gate Battery

    New-TaC9Preference 'full-explorer-path' 'Full folder path in the title bar' $prefs 'Show the full folder path in the File Explorer title bar where supported.' (New-TaC9PreferenceTarget ($explorer+'\CabinetState') 'FullPath' $enabled) -RecommendedChoice 'off'
    New-TaC9Preference 'restore-folders' 'Reopen folders after sign-in' $prefs 'Restore previously open Explorer folder windows at the next sign-in.' (New-TaC9PreferenceTarget $advanced 'PersistBrowsers' $enabled) -RecommendedChoice 'windows-default'
    New-TaC9Preference 'status-bar' 'Explorer status bar' $prefs 'Display the status bar along the bottom of File Explorer.' (New-TaC9PreferenceTarget $advanced 'ShowStatusBar' $enabled) -RecommendedChoice 'on'
}

function Test-TaC9PreferenceHags {
    # Ask the display kernel for WDDM 2.7 hardware scheduling capabilities.
    # A driver version or existing registry preference does not establish support.
    if (!('TaC9.PreferencesGraphics' -as [type])) {
        Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
namespace TaC9 {
    public static class PreferencesGraphics {
        [StructLayout(LayoutKind.Sequential)] private struct AdapterList { public uint Count; public IntPtr Items; }
        [StructLayout(LayoutKind.Sequential)] private struct Adapter { public uint Handle, LuidLow, LuidHigh, Sources, Regions; }
        [StructLayout(LayoutKind.Sequential)] private struct Query { public uint Handle, Type; public IntPtr Result; public uint Size; }
        [DllImport("gdi32.dll")] private static extern int D3DKMTEnumAdapters2(ref AdapterList list);
        [DllImport("gdi32.dll")] private static extern int D3DKMTQueryAdapterInfo(ref Query query);
        [DllImport("gdi32.dll")] private static extern int D3DKMTCloseAdapter(ref uint handle);
        public static bool SupportsScheduling() {
            AdapterList list = new AdapterList();
            if (D3DKMTEnumAdapters2(ref list) != 0 || list.Count == 0 || list.Count > 128) return false;
            int size = Marshal.SizeOf(typeof(Adapter));
            uint capacity = list.Count;
            list.Items = Marshal.AllocHGlobal(checked((int)capacity * size));
            IntPtr result = Marshal.AllocHGlobal(4);
            try {
                if (D3DKMTEnumAdapters2(ref list) != 0 || list.Count > capacity) return false;
                bool supported = false;
                for (int i = 0; i < list.Count; i++) {
                    var item = (Adapter)Marshal.PtrToStructure(IntPtr.Add(list.Items, i * size), typeof(Adapter));
                    try {
                        var query = new Query { Handle=item.Handle, Type=70, Result=result, Size=4 };
                        if (D3DKMTQueryAdapterInfo(ref query) == 0 && (Marshal.ReadInt32(result) & 1) != 0) supported=true;
                    } finally { D3DKMTCloseAdapter(ref item.Handle); }
                }
                return supported;
            } finally { Marshal.FreeHGlobal(result); Marshal.FreeHGlobal(list.Items); }
        }
    }
}
'@ -ErrorAction Stop
    }
    [TaC9.PreferencesGraphics]::SupportsScheduling()
}
function Get-TaC9PreferenceCapabilities {
    param($Platform,[string[]]$Gates)
    $caps=@{}
    $win11=$Platform.Build -ge 22000
    $grouping=$Platform.Build -gt 22621 -or ($Platform.Build -eq 22621 -and $Platform.Revision -ge 2361)
    if ($Platform.Build -lt 14393) { $caps.Anniversary='Requires Windows 10 version 1607 or newer.' }
    if ($Platform.Build -lt 17763) { $caps.Clipboard='Requires Windows 10 version 1809 or newer.' }
    if (!$win11) { $caps.Win11='Requires the Windows 11 shell.' }
    if (!$grouping) { $caps.EndTask='Requires Windows 11 build 22621.2361 or newer.' }
    if ($win11 -and !$grouping) { $caps.Combine=$caps.EndTask }
    if ($win11 -and ($Platform.Build -lt 22621 -or ($Platform.Build -eq 22621 -and $Platform.Revision -lt 1778))) {
        $caps.Clock='This Windows 11 build does not expose taskbar clock seconds.'
    }
    if ($Gates -contains 'HAGS') {
        $supported=$false
        if ($Platform.Build -ge 19041) { try { $supported=Test-TaC9PreferenceHags } catch {} }
        if (!$supported) { $caps.HAGS='An active display driver must report support for hardware GPU scheduling.' }
    }
    if ($Gates -contains 'NVIDIA') {
        $nvidia=@()
        try {
            $nvidia=@(Get-CimInstance Win32_VideoController -Property Name,PNPDeviceID -OperationTimeoutSec 10 -ErrorAction Stop | Where-Object { $_.PNPDeviceID -match '^PCI\\VEN_10DE' -and $_.Name -match 'NVIDIA' })
            if (!$nvidia.Count) { $caps.NVIDIA='Requires an active NVIDIA display driver.' }
        } catch { $caps.NVIDIA='Windows could not check the display driver. Refresh to try again.' }
    }
    if ($Gates -contains 'Battery') {
        if ($Platform.Build -lt 26100 -or ($Platform.Build -in @(26100,26200) -and $Platform.Revision -lt 7019)) {
            $caps.Battery='Requires the Windows 11 taskbar battery percentage update.'
        } else {
            $battery=@()
            try {
                $battery=@(Get-CimInstance Win32_Battery -Property DeviceID -OperationTimeoutSec 10 -ErrorAction Stop)
                if (!$battery.Count) { $caps.Battery='Windows did not report a battery for this PC.' }
            } catch { $caps.Battery='Windows could not check the battery. Refresh to try again.' }
        }
    }
    return $caps
}
function Get-TaC9PreferenceBackupRoot {
    $sid=(Get-TaC9RpsIdentity).UserSid
    if ($sid -notmatch '^S-1-(\d+-)*\d+$') { throw 'Windows user identity unavailable.' }
    return 'HKLM:\SOFTWARE\TaC9\WindowsPreferenceBackups\'+$sid
}
function Initialize-TaC9PreferenceNumLock {
    if ('TaC9.PreferenceNumLock' -as [type]) {return}
    Add-Type -TypeDefinition @'
using System;
using System.ComponentModel;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Security.Principal;
using System.Text;
using System.Threading;
namespace TaC9 {
    public static class PreferenceNumLock {
        [StructLayout(LayoutKind.Sequential)] struct KeyData {
            public ushort key, scan;
            public uint flags, time;
            public UIntPtr extra;
        }
        [StructLayout(LayoutKind.Sequential)] struct MouseData {
            public int x, y; public uint data, flags, time; public UIntPtr extra;
        }
        [StructLayout(LayoutKind.Explicit)] struct Data {
            [FieldOffset(0)] public MouseData mouse;
            [FieldOffset(0)] public KeyData keyboard;
        }
        [StructLayout(LayoutKind.Sequential)] struct Input {
            public uint type; public Data data;
        }
        [DllImport("user32.dll")] static extern short GetKeyState(int key);
        [DllImport("user32.dll")] static extern short GetAsyncKeyState(int key);
        [DllImport("user32.dll")] static extern IntPtr GetForegroundWindow();
        [DllImport("user32.dll")] static extern IntPtr GetShellWindow();
        [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr window,out uint process);
        [DllImport("user32.dll")] static extern IntPtr GetThreadDesktop(uint thread);
        [DllImport("kernel32.dll")] static extern uint GetCurrentThreadId();
        [DllImport("user32.dll")] static extern IntPtr OpenInputDesktop(uint flags,bool inherit,uint access);
        [DllImport("user32.dll")] static extern bool CloseDesktop(IntPtr desktop);
        [DllImport("user32.dll",CharSet=CharSet.Unicode)] static extern bool GetUserObjectInformation(IntPtr handle,int index,StringBuilder value,int bytes,out int needed);
        [DllImport("kernel32.dll")] static extern IntPtr OpenProcess(uint access,bool inherit,uint process);
        [DllImport("advapi32.dll")] static extern bool OpenProcessToken(IntPtr process,uint access,out IntPtr token);
        [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr handle);
        [DllImport("user32.dll", SetLastError=true)] static extern uint SendInput(uint count, Input[] inputs, int size);
        const int NumLock=0x90;
        static string DesktopName(IntPtr desktop) {
            StringBuilder name=new StringBuilder(256); int needed;
            if(desktop==IntPtr.Zero || !GetUserObjectInformation(desktop,2,name,name.Capacity*2,out needed)) return null;
            return name.ToString();
        }
        static bool OwnsInputDesktop() {
            IntPtr input=OpenInputDesktop(0,false,1);
            if(input==IntPtr.Zero) return false;
            try {
                string current=DesktopName(GetThreadDesktop(GetCurrentThreadId()));
                if(current==null || !String.Equals(current,DesktopName(input),StringComparison.OrdinalIgnoreCase)) return false;
            } finally {CloseDesktop(input);}
            uint pid; GetWindowThreadProcessId(GetShellWindow(),out pid);
            IntPtr process=OpenProcess(0x1000,false,pid),token=IntPtr.Zero;
            if(process==IntPtr.Zero) return false;
            try {
                if(!OpenProcessToken(process,8,out token)) return false;
                using(WindowsIdentity shell=new WindowsIdentity(token))
                using(WindowsIdentity self=WindowsIdentity.GetCurrent()) return shell.User.Equals(self.User);
            } finally {if(token!=IntPtr.Zero) CloseHandle(token); CloseHandle(process);}
        }
        public static bool Read() {
            if (!Environment.UserInteractive || Process.GetCurrentProcess().SessionId==0 || GetForegroundWindow()==IntPtr.Zero || !OwnsInputDesktop())
                throw new InvalidOperationException("An unlocked Windows desktop is required to read the current Num Lock state.");
            return (GetKeyState(NumLock) & 1)!=0;
        }
        public static void Set(bool enabled) {
            if (Read()==enabled) return;
            foreach(int key in new int[]{0x10,0x11,0x12,0x5b,0x5c,NumLock})
                if ((GetAsyncKeyState(key)&0x8000)!=0) throw new InvalidOperationException("Release Num Lock and modifier keys, then retry.");
            Input down=new Input(); down.type=1; down.data.keyboard=new KeyData{key=NumLock,scan=0x45,flags=1};
            Input up=down; up.data.keyboard.flags=3;
            uint submitted=SendInput(2,new Input[]{down,up},Marshal.SizeOf(typeof(Input)));
            if(submitted!=2) {
                int error=Marshal.GetLastWin32Error();
                if(submitted==1) SendInput(1,new Input[]{up},Marshal.SizeOf(typeof(Input)));
                throw new Win32Exception(error,"Windows did not accept the Num Lock input.");
            }
            // A newly created thread observes the current input state instead of
            // reusing the caller's keyboard state from a previous message.
            for(int attempt=0;attempt<20;attempt++) {
                Thread.Sleep(50);
                bool actual=false;
                Thread sample=new Thread(delegate(){actual=(GetKeyState(NumLock)&1)!=0;});
                sample.Start(); sample.Join();
                if(actual==enabled) return;
            }
            throw new InvalidOperationException("Windows did not confirm the requested Num Lock state in this session.");
        }
    }
}
'@
}
function Get-TaC9PreferenceNumLock {
    Initialize-TaC9PreferenceNumLock
    return [TaC9.PreferenceNumLock]::Read()
}
function Set-TaC9PreferenceNumLock {
    param([bool]$Enabled)
    Initialize-TaC9PreferenceNumLock
    [TaC9.PreferenceNumLock]::Set($Enabled)
}
function Get-TaC9PreferenceDesired {
    param($Definition,$Target,[string]$Choice,$Current)
    if ($Choice -ceq 'windows-default') { return [pscustomobject]@{Exists=$false;Kind='';Value=$null} }
    $value=$Target.values[$Choice]
    if ($Definition.id -eq 'num-lock') {
        [uint64]$bits=0
        if ($Current.Exists -and ![uint64]::TryParse([string]$Current.Value,[ref]$bits)) { throw 'Windows returned an unrecognized keyboard indicator bitmask.' }
        if ($Choice -eq 'on') { $bits=$bits -bor [uint64]2 } else { $bits=$bits -band (-bnot [uint64]2) }
        $value=$bits.ToString([Globalization.CultureInfo]::InvariantCulture)
    }
    if ($null -eq $value) { return [pscustomobject]@{Exists=$false;Kind='';Value=$null} }
    return [pscustomobject]@{Exists=$true;Kind=$Target.kind;Value=$value}
}
function Get-TaC9PreferenceSource {
    param($Definition)
    $lines=foreach ($target in $Definition.targets) {
        $name=if ($target.name) { $target.name } else { '(Default)' }
        $target.path+'\'+$name+'  ['+$target.kind+']'
        foreach ($option in $Definition.options) {
            $value=$target.values[$option.id]
            if ($Definition.id -eq 'num-lock') { $detail=if ($option.id -eq 'on') { 'Set bit 0x2; preserve other bits' } else { 'Clear bit 0x2; preserve other bits' } }
            elseif ($null -eq $value) { $detail='Remove this value' }
            elseif ($target.kind -eq 'String') { $detail="'"+$value+"'" }
            else { $detail=[string]$value }
            '  '+$option.label+' -> '+$detail
        }
    }
    if ($Definition.id -eq 'num-lock') { $lines+= 'Current desktop: read VK_NUMLOCK and send one Num Lock key press and release only if the state differs.' }
    return ($lines -join [Environment]::NewLine)
}
function Initialize-TaC9PreferenceIcon {
    $path=Get-TaC9PreferenceIconPath
    $bytes=[Convert]::FromBase64String('AAABAAEAAQEAAAEAIAAwAAAAFgAAACgAAAABAAAAAgAAAAEAIAAAAAAABAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAgAAAAA==')
    $directory=[IO.Path]::GetDirectoryName($path)
    [IO.Directory]::CreateDirectory($directory) | Out-Null
    if (![IO.File]::Exists($path)) {
        $stream=[IO.File]::Open($path,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
        try { $stream.Write($bytes,0,$bytes.Length) } finally { $stream.Dispose() }
    }
    if ((Get-Item -LiteralPath $path).Length -ne $bytes.Length -or [Convert]::ToBase64String([IO.File]::ReadAllBytes($path)) -cne [Convert]::ToBase64String($bytes)) {
        throw 'The installed transparent shortcut icon could not be verified.'
    }
}
function Set-TaC9PreferenceRegistryValue {
    param($Target,$State)
    if ($Target.name -ne '') { Set-TaC9RpsRegistry $Target.path $Target.name $State; return }
    # The Registry provider's New-ItemProperty does not bind an empty -Name.
    # Touch only the unnamed value in this fixed per-user CLSID.
    $relative='Software\Classes\CLSID\{86ca1aa0-34aa-4e8b-a509-50c905bae2a2}\InprocServer32'
    if ($Target.path -ine ('HKCU:\'+$relative)) { throw 'Unknown unnamed preference target.' }
    if ($State.Exists) {
        $key=[Microsoft.Win32.Registry]::CurrentUser.CreateSubKey($relative)
        try {
            $value=$State.Value
            if ($State.Kind -eq 'Binary') { $value=[byte[]]@($value) }
            elseif ($State.Kind -eq 'MultiString') { $value=[string[]]@($value) }
            elseif ($State.Kind -eq 'DWord') { $value=[int]$value }
            elseif ($State.Kind -eq 'QWord') { $value=[long]$value }
            $key.SetValue('',$value,[Microsoft.Win32.RegistryValueKind]$State.Kind)
        } finally { $key.Dispose() }
    } else {
        $key=[Microsoft.Win32.Registry]::CurrentUser.OpenSubKey($relative,$true)
        if ($key) { try { $key.DeleteValue('',$false) } finally { $key.Dispose() } }
    }
    if (!(Test-TaC9RpsTweakStateEqual (Get-TaC9RpsRegistry $Target.path '') $State)) { throw 'Windows did not confirm the shell preference.' }
}
function Get-TaC9ClassicMenuOriginalKeys {
    $clsid='HKCU:\Software\Classes\CLSID\{86ca1aa0-34aa-4e8b-a509-50c905bae2a2}'
    [pscustomobject]@{ clsid=[bool](Test-Path -LiteralPath $clsid); inproc=[bool](Test-Path -LiteralPath ($clsid+'\InprocServer32')) }
}
function Remove-TaC9ClassicMenuCreatedKeys {
    param($Original)
    if ($null -eq $Original -or $Original.clsid -isnot [bool] -or $Original.inproc -isnot [bool]) { return }
    $base='Software\Classes\CLSID'
    $clsid='{86ca1aa0-34aa-4e8b-a509-50c905bae2a2}'
    # Only remove empty keys originally created for this one shell override.
    foreach ($entry in @(@(($base+'\'+$clsid),'InprocServer32',$Original.inproc),@($base,$clsid,$Original.clsid))) {
        if ($entry[2]) { continue }
        $parent=[Microsoft.Win32.Registry]::CurrentUser.OpenSubKey($entry[0],$true)
        if (!$parent) { continue }
        try {
            $key=$parent.OpenSubKey($entry[1])
            if (!$key) { continue }
            try { $empty=$key.ValueCount -eq 0 -and $key.SubKeyCount -eq 0 } finally { $key.Dispose() }
            if ($empty) { $parent.DeleteSubKey($entry[1],$false) }
        } finally { $parent.Dispose() }
    }
}
function Get-TaC9WindowsPreferences {
    $platform=Get-TaC9RpsPlatform
    $defs=@(Get-TaC9PreferenceDefinitions $platform)
    $caps=Get-TaC9PreferenceCapabilities $platform @($defs.gate)
    $backup=Get-TaC9PreferenceBackupRoot
    $items=foreach ($def in $defs) {
        $reason=if (!$platform.KnownWindows) { 'Requires Windows 10 or Windows 11.' } else { $caps[$def.gate] }
        $value=$null; $current='Windows default'; $canUndo=$false
        try {
            $record=Read-TaC9RpsTweakBackup $def $backup
            $canUndo=$null -ne $record
            $live=@(Get-TaC9RpsTweakLiveTargets $def)
            $anyPresent=@($live | Where-Object { $_.original.Exists }).Count -gt 0
            if ($anyPresent -or $def.recommendedChoice -eq 'windows-default' -or $def.id -in @('classic-menu','shortcut-arrow','fullscreen-optimizations')) {
                $current='Mixed or custom'
                foreach ($opt in $def.options) {
                    $match=$true
                    for ($i=0;$i -lt $def.targets.Count;$i++) {
                        $want=Get-TaC9PreferenceDesired $def $def.targets[$i] $opt.id $live[$i].original
                        if (!(Test-TaC9RpsTweakStateEqual $live[$i].original $want)) { $match=$false; break }
                    }
                    if ($match) {
                        $value=$opt.id
                        $current=if ($anyPresent -or $opt.id -eq 'windows-default') { $opt.label } else { $opt.label+' (Windows default)' }
                        break
                    }
                }
            }
        } catch { $reason=$_.Exception.Message; $current='Unavailable' }
        $recommended=if (!$reason) { $def.recommendedChoice }
        [pscustomobject]@{
            id=$def.id;name=$def.name;category=$def.category;description=$def.description;effect=$def.effect
            value=$value;currentLabel=$current;options=$def.options;available= !$reason;reason=[string]$reason
            recommendedChoice=$recommended;matchesRecommendation=([bool]$recommended -and $value -ceq $recommended)
            canUndo=$canUndo;source=(Get-TaC9PreferenceSource $def)
        }
    }
    return [pscustomobject]@{items=@($items)}
}
function Set-TaC9WindowsPreference {
    [CmdletBinding()]
    param([Parameter(Mandatory=$true)][string]$Id,[Parameter(Mandatory=$true)][string]$Choice)
    $ErrorActionPreference='Stop'
    $lock=Enter-TaC9RpsWriteLock
    try {
        $platform=Get-TaC9RpsPlatform
        $defs=@(Get-TaC9PreferenceDefinitions $platform | Where-Object id -ceq $Id)
        if ($defs.Count -ne 1) { throw 'Unknown Windows preference.' }
        $def=$defs[0]
        $restore=$Choice -ceq 'restore'
        if (!$restore -and @($def.options.id) -cnotcontains $Choice) { throw 'Unknown preference option.' }
        $backup=Get-TaC9PreferenceBackupRoot
        $record=Read-TaC9RpsTweakBackup $def $backup
        $live=@(Get-TaC9RpsTweakLiveTargets $def)
        if ($restore) {
            if (!$record) { throw 'No original value is saved for this preference.' }
            $desired=@($record.targets | ForEach-Object { $_.original })
        } else {
            if (!$platform.KnownWindows) { throw 'This preference requires a Windows client installation.' }
            $caps=Get-TaC9PreferenceCapabilities $platform @($def.gate)
            if ($caps[$def.gate]) { throw $caps[$def.gate] }
            $desired=@(for ($i=0;$i -lt $def.targets.Count;$i++) { Get-TaC9PreferenceDesired $def $def.targets[$i] $Choice $live[$i].original })
            if ($Id -eq 'shortcut-arrow' -and $Choice -eq 'off') { Initialize-TaC9PreferenceIcon }
        }
        $changes=@(for ($i=0;$i -lt $def.targets.Count;$i++) { if (!(Test-TaC9RpsTweakStateEqual $live[$i].original $desired[$i])) { $i } })
        $toggle=$false
        if ($Id -eq 'num-lock') {
            $savedToggle=$record -and $record.PSObject.Properties['originalNumLock']
            if ($savedToggle -and $record.originalNumLock -isnot [bool]) {throw 'Invalid saved Num Lock toggle.'}
            # Older receipts contain registry originals only. Undo cannot
            # reconstruct the previous session toggle from the registry.
            if (!$restore -or $savedToggle) {
                $liveToggle=Get-TaC9PreferenceNumLock
                $wantedToggle=if ($restore) {$record.originalNumLock} else {$Choice -ceq 'on'}
                $toggle=$liveToggle -ne $wantedToggle
            }
        }
        if ($changes.Count -or $toggle) {
            if (!$record) {
                $record=[pscustomobject]@{schema=1;id=$Id;phase='Applying';targets=$live}
                if ($Id -eq 'classic-menu') { $record | Add-Member -NotePropertyName originalKeys -NotePropertyValue (Get-TaC9ClassicMenuOriginalKeys) }
            }
            if ($Id -eq 'num-lock' -and !$restore -and !$record.PSObject.Properties['originalNumLock']) { $record | Add-Member -NotePropertyName originalNumLock -NotePropertyValue $liveToggle }
            $record.phase=if ($restore) { 'Undoing' } else { 'Applying' }
            Write-TaC9RpsTweakBackup $def $backup $record
            # This receipt precedes every write. It remains available for Restore if a
            # process exits or Windows refuses one member of a multi-value preference.
            foreach ($index in $changes) { Set-TaC9PreferenceRegistryValue $def.targets[$index] $desired[$index] }
            if ($toggle) { Set-TaC9PreferenceNumLock $wantedToggle }
        }
        if ($Id -eq 'classic-menu' -and $record -and !$desired[0].Exists) { Remove-TaC9ClassicMenuCreatedKeys $record.originalKeys }
        if ($restore) { Write-TaC9RpsTweakBackup $def $backup $null }
        elseif ($record -and $record.phase -ne 'Applied') { $record.phase='Applied'; Write-TaC9RpsTweakBackup $def $backup $record }
        $status=if ($restore) { 'Original settings restored.' } elseif ($changes.Count -or $toggle) { 'Choice applied and verified.' } else { 'Windows already has this choice.' }
        return [pscustomobject]@{success=$true;id=$Id;choice=$Choice;message=($def.name+' - '+$status+' '+$def.effect)}
    } finally { $lock.ReleaseMutex(); $lock.Dispose() }
}

# Bulk Personal Settings owns its journal. The separate Windows Settings workspace
# keeps its own one-setting Undo receipts, even when a preset touches the same values.
function Get-TaC9RpsReferenceCatalog {
    param($Platform)
    $key=([string]$Platform.Build + '.' + [string]$Platform.Revision)
    if (!(Get-Variable -Name TaC9RpsPreferenceCatalog -Scope Script -ErrorAction SilentlyContinue) -or $script:TaC9RpsPreferenceCatalog.Build -ne $key) {
        $definitions=@(Get-TaC9PreferenceDefinitions $Platform)
        $byId=@{}
        foreach ($definition in $definitions) { $byId['preference-'+$definition.id]=$definition }
        $script:TaC9RpsPreferenceCatalog=[pscustomobject]@{Build=$key;Definitions=$definitions;ById=$byId}
    }
    return $script:TaC9RpsPreferenceCatalog
}

function Add-TaC9RpsReferencePreferences {
    param($Operations,$Warnings)
    $platform=Get-TaC9RpsPlatform
    if (!$platform.KnownWindows) { $Warnings.Add('Windows Settings reference skipped because the Windows client version could not be confirmed.'); return }
    $catalog=Get-TaC9RpsReferenceCatalog $platform
    $references=@($catalog.Definitions | Where-Object ownerChoice)
    $caps=Get-TaC9PreferenceCapabilities $platform @($references.gate)
    $replaced=@{}
    foreach ($def in $references) {
        # Respect this preference's capability/read checks even if an older
        # group included the same registry target using a different probe.
        foreach ($target in $def.targets) { $replaced[$target.path+'|'+$target.name]=$true }
        $reason=$caps[$def.gate]
        if (!$reason -and !$def.recommendedChoice) { $reason='This Windows build does not offer the saved TaC9 choice.' }
        if ($reason) { $Warnings.Add(('Windows Settings - '+$def.name+': '+$reason)); continue }
        try {
            $original=@(Get-TaC9RpsTweakLiveTargets $def)
            for ($i=0;$i -lt $original.Count;$i++) {
                # Check that Windows supplied a usable original, including bit-field preferences.
                $null=Get-TaC9PreferenceDesired $def $def.targets[$i] $def.recommendedChoice $original[$i].original
            }
            $keyState=if ($def.id -eq 'classic-menu') { Get-TaC9ClassicMenuOriginalKeys }
            $operation=[pscustomobject]@{
                Id=('preference-'+$def.id); Type='ReferencePreference'; Label=('Windows Settings - '+$def.name)
                Choice=$def.recommendedChoice; Targets=$original; OriginalKeys=$keyState
            }
            if ($def.id -eq 'num-lock') { $operation | Add-Member -NotePropertyName originalNumLock -NotePropertyValue (Get-TaC9PreferenceNumLock) }
            $Operations.Add($operation)
        } catch { $Warnings.Add(('Windows Settings - '+$def.name+': '+$_.Exception.Message)) }
    }
    # Standalone registry entries for the same target would apply an older value.
    # Grouped operations (for example live mouse acceleration) still run first.
    for ($i=$Operations.Count-1;$i -ge 0;$i--) {
        $op=$Operations[$i]
        if ($op.Type -in @('Registry','GroupRegistry') -and $replaced.ContainsKey($op.Path+'|'+$op.Name)) { $Operations.RemoveAt($i) }
    }
}

function Assert-TaC9RpsReferencePreference {
    param($Operation,$Definition)
    if (!$Definition -or $Operation.Id -cne ('preference-'+$Definition.id) -or @($Operation.Targets).Count -ne $Definition.targets.Count) { throw 'Invalid Windows Settings reference record.' }
    if ($Operation.Choice -cne 'windows-default' -and ($Operation.Choice -isnot [string] -or !$Definition.targets[0].values.ContainsKey($Operation.Choice))) { throw 'Invalid Windows Settings reference choice.' }
    for ($i=0;$i -lt $Definition.targets.Count;$i++) {
        $expected=$Definition.targets[$i]
        $saved=$Operation.Targets[$i]
        if ($saved.path -ine $expected.path -or $saved.name -isnot [string] -or $saved.name -ine $expected.name) { throw 'Unexpected Windows Settings registry target.' }
        Assert-TaC9RpsRegistryState $saved.original
    }
    if ($Definition.id -eq 'classic-menu' -and ($Operation.OriginalKeys.clsid -isnot [bool] -or $Operation.OriginalKeys.inproc -isnot [bool])) { throw 'Missing original context-menu keys.' }
    if ($Operation.PSObject.Properties['originalNumLock'] -and ($Definition.id -ne 'num-lock' -or $Operation.originalNumLock -isnot [bool])) {throw 'Invalid original Num Lock state.'}
}

function Set-TaC9RpsReferencePreference {
    param($Operation,[bool]$Restore)
    $catalog=Get-TaC9RpsReferenceCatalog (Get-TaC9RpsPlatform)
    $def=$catalog.ById[[string]$Operation.Id]
    Assert-TaC9RpsReferencePreference $Operation $def
    if (!$Restore -and (!$def.recommendedChoice -or $Operation.Choice -cne $def.recommendedChoice)) { throw 'The saved choice does not match the installed TaC9 reference.' }
    $live=@(Get-TaC9RpsTweakLiveTargets $def)
    $desired=@(for ($i=0;$i -lt $def.targets.Count;$i++) {
        if ($Restore) { $Operation.Targets[$i].original }
        else { Get-TaC9PreferenceDesired $def $def.targets[$i] $Operation.Choice $live[$i].original }
    })
    $changed=$false
    for ($i=0;$i -lt $def.targets.Count;$i++) {
        if (Test-TaC9RpsTweakStateEqual $live[$i].original $desired[$i]) { continue }
        $target=$def.targets[$i]
        Set-TaC9PreferenceRegistryValue $target $desired[$i]
        if (!(Test-TaC9RpsTweakStateEqual (Get-TaC9RpsRegistry $target.path $target.name) $desired[$i])) { throw ('Windows did not confirm '+$def.name+'.') }
        $changed=$true
    }
    if ($Restore -and $def.id -eq 'classic-menu' -and !$desired[0].Exists) { Remove-TaC9ClassicMenuCreatedKeys $Operation.OriginalKeys }
    if ($def.id -eq 'num-lock' -and $Operation.PSObject.Properties['originalNumLock']) {
        $sessionTarget=if ($Restore) {$Operation.originalNumLock} else {$Operation.Choice -ceq 'on'}
        Set-TaC9PreferenceNumLock $sessionTarget
    }
    [pscustomobject]@{Verified=$true;State='OK';RestartRequired=($changed -and $def.effect -eq 'Restart Windows to apply this setting.')}
}

# Standalone cache cleanup. Loading this file defines functions only; it never
# starts cleanup, changes service state, or executes a native utility.
function Get-TaC9CleanupKnownFolders {
    $folders = [ordered]@{
        Windows = [Environment]::GetFolderPath([Environment+SpecialFolder]::Windows)
        System = [Environment]::GetFolderPath([Environment+SpecialFolder]::System)
        LocalAppData = [Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
        RoamingAppData = [Environment]::GetFolderPath([Environment+SpecialFolder]::ApplicationData)
        ProgramData = [Environment]::GetFolderPath([Environment+SpecialFolder]::CommonApplicationData)
    }
    foreach ($name in @($folders.Keys)) {
        if ([string]::IsNullOrWhiteSpace([string]$folders[$name])) { throw ('Windows did not provide the ' + $name + ' known folder.') }
        $folders[$name] = [IO.Path]::GetFullPath([string]$folders[$name]).TrimEnd('\')
    }
    return [pscustomobject]$folders
}

function Assert-TaC9CleanupPath {
    param([Parameter(Mandatory=$true)][string]$Path, [Parameter(Mandatory=$true)][string]$BasePath)
    foreach ($candidate in @($Path, $BasePath)) {
        if ($candidate -notmatch '^[A-Za-z]:\\' -or $candidate -match '[\x00-\x1f]' -or $candidate.Substring(2).Contains(':')) { throw 'Cleanup requires an absolute local path.' }
        if (@($candidate -split '[\\/]' | Where-Object { $_ -eq '..' -or $_ -eq '.' }).Count) { throw 'Relative path segments are not allowed in cleanup targets.' }
    }
    $base = [IO.Path]::GetFullPath($BasePath).TrimEnd('\')
    $full = [IO.Path]::GetFullPath($Path).TrimEnd('\')
    if ($base.Length -le 3 -or $full.Length -le 3 -or -not $full.StartsWith($base + '\', [StringComparison]::OrdinalIgnoreCase)) { throw 'Cleanup target is outside its fixed allowed folder, or is the folder itself.' }
    # GetFullPath is lexical. Inspect every existing ancestor as well as the
    # target, because a junction above an ordinary-looking file is also unsafe.
    $current = $full
    while (-not [string]::IsNullOrWhiteSpace($current)) {
        $item = $null
        try { $item = Get-Item -LiteralPath $current -Force -ErrorAction Stop }
        catch { if ($_.CategoryInfo.Category -ne [Management.Automation.ErrorCategory]::ObjectNotFound) { throw } }
        if ($null -ne $item -and ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) { throw ('Reparse-point path is excluded: ' + $current) }
        $parent = [IO.Directory]::GetParent($current)
        if ($null -eq $parent) { break }
        $current = $parent.FullName
    }
    return $full
}

function New-TaC9CleanupResult {
    param([string]$Status='SKIP', [string]$Message='No eligible files were found.')
    return [pscustomobject]@{
        Status=$Status; Message=$Message
        DeletedFiles=[long]0; DeletedDirectories=[long]0; DeletedBytes=[long]0
        SkippedFiles=[long]0; LockedFiles=[long]0; FailedFiles=[long]0
        Details=@()
    }
}

function Test-TaC9CleanupProtectedPath {
    param([string]$Path, [string[]]$ProtectedPaths, [switch]$PreserveTaC9)
    $full = [IO.Path]::GetFullPath($Path).TrimEnd('\')
    foreach ($protected in @($ProtectedPaths)) {
        if ([string]::IsNullOrWhiteSpace($protected)) { continue }
        $reserved = [IO.Path]::GetFullPath($protected).TrimEnd('\')
        if ($full.Equals($reserved, [StringComparison]::OrdinalIgnoreCase) -or
            $full.StartsWith($reserved + '\', [StringComparison]::OrdinalIgnoreCase)) { return $true }
    }
    if ($PreserveTaC9 -and [IO.Path]::GetFileName($full) -match '(?i)tac[-_ ]*9|protectedruntime|ps2exe') { return $true }
    return $false
}

function Remove-TaC9CleanupContents {
    param(
        [Parameter(Mandatory=$true)][string]$Path,
        [Parameter(Mandatory=$true)][string]$BasePath,
        [int]$MinimumAgeHours=0,
        [string[]]$ProtectedPaths=@(),
        [switch]$PreserveTaC9,
        [switch]$FlatOnly
    )
    $result = New-TaC9CleanupResult
    $notes = [Collections.Generic.List[string]]::new()
    try { $root = Assert-TaC9CleanupPath -Path $Path -BasePath $BasePath }
    catch { $result.Status='WARN'; $result.SkippedFiles=1; $result.Message=$_.Exception.Message; return $result }
    if (-not (Test-Path -LiteralPath $root -PathType Container)) { $result.Message='Cache folder is not present.'; return $result }
    if (Test-TaC9CleanupProtectedPath -Path $root -ProtectedPaths $ProtectedPaths -PreserveTaC9:$PreserveTaC9) {
        $result.Message='The cache location overlaps a running TaC9 or report folder and was preserved.'; $result.SkippedFiles=1; return $result
    }
    $cutoff = [datetime]::UtcNow.AddHours(-[Math]::Max(0, $MinimumAgeHours))
    $pending = [Collections.Generic.Stack[string]]::new()
    $directories = [Collections.Generic.List[string]]::new()
    $pending.Push($root)
    while ($pending.Count) {
        $directory = $pending.Pop()
        try {
            $null = Assert-TaC9CleanupPath -Path $directory -BasePath $BasePath
            $children = @(Get-ChildItem -LiteralPath $directory -Force -ErrorAction Stop)
        } catch {
            $result.FailedFiles++; if ($notes.Count -lt 30) { $notes.Add('Could not inspect ' + $directory + ': ' + $_.Exception.Message) }; continue
        }
        foreach ($item in $children) {
            try {
                $candidate = Assert-TaC9CleanupPath -Path $item.FullName -BasePath $root
                if (Test-TaC9CleanupProtectedPath -Path $candidate -ProtectedPaths $ProtectedPaths -PreserveTaC9:$PreserveTaC9) { $result.SkippedFiles++; continue }
            } catch {
                $result.SkippedFiles++; if ($notes.Count -lt 30) { $notes.Add('Excluded path: ' + $item.FullName + '. ' + $_.Exception.Message) }; continue
            }
            if ($item.PSIsContainer) {
                if ($FlatOnly) { $result.SkippedFiles++; continue }
                $directories.Add($candidate); $pending.Push($candidate); continue
            }
            if ($MinimumAgeHours -gt 0 -and ($item.LastWriteTimeUtc -gt $cutoff -or $item.CreationTimeUtc -gt $cutoff)) { $result.SkippedFiles++; continue }
            try {
                # Revalidate the entire ancestry immediately before each literal
                # file deletion; links themselves are never cleaned or followed.
                $null = Assert-TaC9CleanupPath -Path $candidate -BasePath $root
                $length = [long]$item.Length
                Remove-Item -LiteralPath $candidate -Force -ErrorAction Stop
                $result.DeletedFiles++; $result.DeletedBytes += $length
            } catch {
                $exception = $_.Exception
                $locked = $false
                while ($null -ne $exception) {
                    if (($exception.HResult -band 0xffff) -in @(32,33)) { $locked=$true; break }
                    $exception=$exception.InnerException
                }
                if ($locked -or $_.Exception.Message -match '(?i)used by another process|sharing violation|being used') { $result.LockedFiles++; $result.SkippedFiles++ }
                else { $result.FailedFiles++ }
                if ($notes.Count -lt 30) { $notes.Add('File retained: ' + $candidate + '. ' + $_.Exception.Message) }
            }
        }
    }
    for ($index=$directories.Count-1; $index -ge 0; $index--) {
        $directory = $directories[$index]
        try {
            $null = Assert-TaC9CleanupPath -Path $directory -BasePath $root
            if (Test-TaC9CleanupProtectedPath -Path $directory -ProtectedPaths $ProtectedPaths -PreserveTaC9:$PreserveTaC9) { continue }
            $item = Get-Item -LiteralPath $directory -Force -ErrorAction Stop
            if ($MinimumAgeHours -gt 0 -and ($item.LastWriteTimeUtc -gt $cutoff -or $item.CreationTimeUtc -gt $cutoff)) { continue }
            if (@(Get-ChildItem -LiteralPath $directory -Force -ErrorAction Stop).Count -eq 0) {
                # Delete(path,false) is a literal, nonrecursive empty-directory
                # removal. It fails safely if another process creates a child.
                [IO.Directory]::Delete($directory, $false)
                $result.DeletedDirectories++
            }
        } catch {
            $result.SkippedFiles++; if ($notes.Count -lt 30) { $notes.Add('Directory retained: ' + $directory + '. ' + $_.Exception.Message) }
        }
    }
    $result.Details = @($notes.ToArray())
    $result.Status = if ($result.FailedFiles -gt 0 -or $result.LockedFiles -gt 0 -or $result.SkippedFiles -gt 0) { 'WARN' } elseif ($result.DeletedFiles -gt 0 -or $result.DeletedDirectories -gt 0) { 'OK' } else { 'SKIP' }
    $result.Message = 'Deleted {0} files and {1} empty folders; retained {2} excluded/recent/locked entries ({3} locked); {4} file or inspection failures.' -f $result.DeletedFiles,$result.DeletedDirectories,$result.SkippedFiles,$result.LockedFiles,$result.FailedFiles
    return $result
}

function Test-TaC9CleanupProcessRunning {
    param([string[]]$Names)
    return (@(Get-Process -Name $Names -ErrorAction SilentlyContinue).Count -gt 0)
}

function Get-TaC9CleanupPlan {
    $known = Get-TaC9CleanupKnownFolders
    function Target([string]$Base, [string]$Relative) { [pscustomobject]@{ BasePath=$Base; Path=(Join-Path $Base $Relative) } }
    $firefox = [Collections.Generic.List[object]]::new()
    $firefoxIssue = ''
    $firefoxRoot = Join-Path $known.LocalAppData 'Mozilla\Firefox\Profiles'
    try {
        $null = Assert-TaC9CleanupPath $firefoxRoot $known.LocalAppData
        if (Test-Path -LiteralPath $firefoxRoot -PathType Container) {
            foreach ($profile in @(Get-ChildItem -LiteralPath $firefoxRoot -Directory -Force -ErrorAction Stop)) {
                # Targets retain links so the common validator reports a skip.
                $firefox.Add((Target $known.LocalAppData ('Mozilla\Firefox\Profiles\' + $profile.Name + '\cache2')))
            }
        }
    } catch { $firefoxIssue = 'Firefox cache discovery could not be completed: ' + $_.Exception.Message }
    return @(
        [pscustomobject]@{ Id='user-temp'; Label='User temporary files'; Mode='Files'; Targets=@((Target $known.LocalAppData 'Temp')); MinimumAgeHours=24; PreserveTaC9=$true; FlatOnly=$false; Processes=@() },
        [pscustomobject]@{ Id='windows-temp'; Label='Windows temporary files'; Mode='Files'; Targets=@((Target $known.Windows 'Temp')); MinimumAgeHours=24; PreserveTaC9=$true; FlatOnly=$false; Processes=@() },
        [pscustomobject]@{ Id='prefetch'; Label='Prefetch cache'; Mode='Files'; Targets=@((Target $known.Windows 'Prefetch')); MinimumAgeHours=0; PreserveTaC9=$false; FlatOnly=$true; Processes=@() },
        [pscustomobject]@{ Id='update-download'; Label='Windows Update download cache'; Mode='Update'; Targets=@((Target $known.Windows 'SoftwareDistribution\Download')) },
        [pscustomobject]@{ Id='delivery-optimization'; Label='Delivery Optimization cache'; Mode='DeliveryOptimization'; Targets=@() },
        [pscustomobject]@{ Id='error-reports'; Label='Windows error reports'; Mode='Files'; Targets=@((Target $known.ProgramData 'Microsoft\Windows\WER')); MinimumAgeHours=0; PreserveTaC9=$false; FlatOnly=$false; Processes=@('WerFault','WerFaultSecure','wermgr') },
        [pscustomobject]@{ Id='directx-shaders'; Label='DirectX shader cache'; Mode='Files'; Targets=@((Target $known.LocalAppData 'D3DSCache')); MinimumAgeHours=0; PreserveTaC9=$false; FlatOnly=$false; Processes=@() },
        [pscustomobject]@{ Id='nvidia-shaders'; Label='NVIDIA shader caches'; Mode='Files'; Targets=@((Target $known.LocalAppData 'NVIDIA\DXCache'), (Target $known.LocalAppData 'NVIDIA\GLCache'), (Target $known.ProgramData 'NVIDIA Corporation\NV_Cache')); MinimumAgeHours=0; PreserveTaC9=$false; FlatOnly=$false; Processes=@() },
        [pscustomobject]@{ Id='amd-shaders'; Label='AMD shader caches'; Mode='Files'; Targets=@((Target $known.LocalAppData 'AMD\DxCache'), (Target $known.LocalAppData 'AMD\GLCache')); MinimumAgeHours=0; PreserveTaC9=$false; FlatOnly=$false; Processes=@() },
        [pscustomobject]@{ Id='chrome-cache'; Label='Chrome browser cache'; Mode='Files'; Targets=@((Target $known.LocalAppData 'Google\Chrome\User Data\Default\Cache')); MinimumAgeHours=0; PreserveTaC9=$false; FlatOnly=$false; Processes=@('chrome') },
        [pscustomobject]@{ Id='edge-cache'; Label='Edge browser cache'; Mode='Files'; Targets=@((Target $known.LocalAppData 'Microsoft\Edge\User Data\Default\Cache')); MinimumAgeHours=0; PreserveTaC9=$false; FlatOnly=$false; Processes=@('msedge') },
        [pscustomobject]@{ Id='firefox-cache'; Label='Firefox browser cache'; Mode='Files'; Targets=@($firefox.ToArray()); MinimumAgeHours=0; PreserveTaC9=$false; FlatOnly=$false; Processes=@('firefox'); DiscoveryError=$firefoxIssue },
        [pscustomobject]@{ Id='store-cache'; Label='Microsoft Store cache'; Mode='Native'; Targets=@(); FilePath=(Join-Path $known.System 'wsreset.exe'); ArgumentList=@(); TimeoutSeconds=120 },
        [pscustomobject]@{ Id='recycle-bin'; Label='Current-user Recycle Bin'; Mode='RecycleBin'; Targets=@() },
        [pscustomobject]@{ Id='disk-cleanup'; Label='Windows Disk Cleanup'; Mode='Native'; Targets=@(); FilePath=(Join-Path $known.System 'cleanmgr.exe'); ArgumentList=@('/verylowdisk'); TimeoutSeconds=300 }
    )
}

function Get-TaC9CleanupUpdateActivity {
    if (Test-TaC9CleanupProcessRunning @('TiWorker','TrustedInstaller','MoUsoCoreWorker','UsoClient','wuauclt','WindowsUpdateBox','SetupHost','SetupPrep','msiexec','DISM','DismHost')) { return [pscustomobject]@{ Busy=$true; Reason='An installer, servicing or Windows Update process is active.' } }
    $installer = $null
    try {
        $installer = New-Object -ComObject Microsoft.Update.Installer -ErrorAction Stop
        if ($installer.IsBusy) { return [pscustomobject]@{ Busy=$true; Reason='Windows Update reports an installation in progress.' } }
        if (-not (Get-Command Get-BitsTransfer -ErrorAction SilentlyContinue)) { return [pscustomobject]@{ Busy=$true; Reason='BITS activity could not be checked.' } }
        if (@(Get-BitsTransfer -AllUsers -ErrorAction Stop).Count) { return [pscustomobject]@{ Busy=$true; Reason='BITS has transfer jobs; their downloaded files were preserved.' } }
        if (Get-Command Get-DeliveryOptimizationStatus -ErrorAction SilentlyContinue) {
            $jobs = @(Get-DeliveryOptimizationStatus -ErrorAction Stop)
            if (@($jobs | Where-Object { $null -eq $_.Status -or [string]$_.Status -in @('Downloading','Connecting','Paused') }).Count) { return [pscustomobject]@{ Busy=$true; Reason='Delivery Optimization has active or unconfirmed downloads.' } }
        }
        return [pscustomobject]@{ Busy=$false; Reason='No active update, installer or BITS work was reported.' }
    } catch { return [pscustomobject]@{ Busy=$true; Reason=('Update activity could not be confirmed idle: ' + $_.Exception.Message) } }
    finally { if ($null -ne $installer -and [Runtime.InteropServices.Marshal]::IsComObject($installer)) { $null=[Runtime.InteropServices.Marshal]::FinalReleaseComObject($installer) } }
}

function Get-TaC9CleanupServiceState {
    param([ValidateSet('wuauserv','BITS')][string]$Name)
    $service = Get-Service -Name $Name -ErrorAction Stop
    return [pscustomobject]@{ Name=$Name; Status=[string]$service.Status; StartType=[string]$service.StartType }
}

function Stop-TaC9CleanupService {
    param([ValidateSet('wuauserv','BITS')][string]$Name)
    Stop-Service -Name $Name -ErrorAction Stop
    (Get-Service -Name $Name -ErrorAction Stop).WaitForStatus([ServiceProcess.ServiceControllerStatus]::Stopped, [timespan]::FromSeconds(30))
}

function Start-TaC9CleanupService {
    param([ValidateSet('wuauserv','BITS')][string]$Name)
    Start-Service -Name $Name -ErrorAction Stop
    (Get-Service -Name $Name -ErrorAction Stop).WaitForStatus([ServiceProcess.ServiceControllerStatus]::Running, [timespan]::FromSeconds(30))
}

function Invoke-TaC9CleanupUpdateDownload {
    param([Parameter(Mandatory=$true)]$Target, [string[]]$ProtectedPaths=@())
    $result = New-TaC9CleanupResult
    try { $null = Assert-TaC9CleanupPath -Path $Target.Path -BasePath $Target.BasePath }
    catch { $result.Status='WARN'; $result.SkippedFiles=1; $result.Message=$_.Exception.Message; return $result }
    if (-not (Test-Path -LiteralPath $Target.Path -PathType Container)) { $result.Message='Windows Update download folder is not present.'; return $result }
    $activity = Get-TaC9CleanupUpdateActivity
    if ($activity.Busy) { $result.Message=$activity.Reason; return $result }
    $before = @{}
    $stopped = [Collections.Generic.List[string]]::new()
    $notes = [Collections.Generic.List[string]]::new()
    try {
        foreach ($name in @('wuauserv','BITS')) {
            $before[$name] = Get-TaC9CleanupServiceState -Name $name
            if ($before[$name].Status -notin @('Running','Stopped')) { throw ($name + ' is transitioning or paused; the download cache was preserved.') }
            if ($before[$name].Status -eq 'Running' -and $before[$name].StartType -eq 'Disabled') { throw ($name + ' is running with a disabled startup mode; its current state was preserved.') }
        }
        foreach ($name in @('wuauserv','BITS')) {
            if ($before[$name].Status -eq 'Running') {
                try { Stop-TaC9CleanupService -Name $name }
                finally {
                    $afterStop = Get-TaC9CleanupServiceState -Name $name
                    if ($afterStop.Status -eq 'Stopped') { $stopped.Add($name) }
                }
            }
            if ((Get-TaC9CleanupServiceState -Name $name).Status -ne 'Stopped') { throw ($name + ' did not stop; the download cache was preserved.') }
        }
        foreach ($name in @('wuauserv','BITS')) {
            if ((Get-TaC9CleanupServiceState -Name $name).Status -ne 'Stopped') { throw ($name + ' restarted before cleanup; the download cache was preserved.') }
        }
        $result = Remove-TaC9CleanupContents -Path $Target.Path -BasePath $Target.BasePath -ProtectedPaths $ProtectedPaths
    } catch {
        $result.Status='FAIL'; $result.Message='Windows Update cache cleanup stopped: ' + $_.Exception.Message
    } finally {
        for ($index=$stopped.Count-1; $index -ge 0; $index--) {
            $name = $stopped[$index]
            try {
                if ((Get-TaC9CleanupServiceState -Name $name).Status -eq 'Stopped') { Start-TaC9CleanupService -Name $name }
                if ((Get-TaC9CleanupServiceState -Name $name).Status -ne 'Running') { throw 'The service did not return to its prior running state.' }
                $notes.Add($name + ': prior Running state restored; startup mode unchanged.')
            } catch {
                $result.Status='FAIL'; $result.Message='Cleanup could not restore a previously running update service.'
                $notes.Add($name + ': restore failed: ' + $_.Exception.Message)
            }
        }
    }
    $result.Details = @($result.Details) + @($notes.ToArray())
    return $result
}

function Invoke-TaC9CleanupDeliveryOptimization {
    if (-not (Get-Command Delete-DeliveryOptimizationCache -ErrorAction SilentlyContinue)) { return (New-TaC9CleanupResult 'SKIP' 'The supported Delivery Optimization cache API is unavailable.') }
    if (-not (Get-Command Get-DeliveryOptimizationStatus -ErrorAction SilentlyContinue)) { return (New-TaC9CleanupResult 'SKIP' 'Delivery Optimization activity could not be checked; cache preserved.') }
    try {
        $jobs = @(Get-DeliveryOptimizationStatus -ErrorAction Stop)
        if (@($jobs | Where-Object { $null -eq $_.Status -or [string]$_.Status -in @('Downloading','Connecting','Paused') }).Count) { return (New-TaC9CleanupResult 'SKIP' 'Delivery Optimization has active or unconfirmed downloads; cache preserved.') }
        # Official API preserves pinned files unless IncludePinnedFiles is supplied.
        # No DoSvc stop, raw cache-directory deletion, or BITS-job removal occurs.
        Delete-DeliveryOptimizationCache -Force -ErrorAction Stop | Out-Null
        return (New-TaC9CleanupResult 'OK' 'Delivery Optimization cache API completed; pinned files were retained. The API does not report deleted bytes.')
    } catch { return (New-TaC9CleanupResult 'FAIL' ('Delivery Optimization cleanup failed: ' + $_.Exception.Message)) }
}

function Test-TaC9CleanupSystemAccount {
    return [Security.Principal.WindowsIdentity]::GetCurrent().IsSystem
}

function Invoke-TaC9CleanupRecycleBin {
    if (Test-TaC9CleanupSystemAccount) { return (New-TaC9CleanupResult 'SKIP' 'Recycle Bin cleanup requires the signed-in user context; SYSTEM was skipped.') }
    if (-not (Get-Command Clear-RecycleBin -ErrorAction SilentlyContinue)) { return (New-TaC9CleanupResult 'SKIP' 'The current-user Recycle Bin API is unavailable.') }
    try {
        # Clear-RecycleBin applies to the current token user, not other users.
        # Tests must mock this API: Force can override WhatIf/Confirm behavior.
        Clear-RecycleBin -Force -ErrorAction Stop | Out-Null
        return (New-TaC9CleanupResult 'OK' 'The current user Recycle Bin API completed. The API does not report deleted bytes.')
    } catch { return (New-TaC9CleanupResult 'FAIL' ('Recycle Bin cleanup failed: ' + $_.Exception.Message)) }
}

function Invoke-TaC9CleanupNative {
    param([string]$FilePath, [string[]]$ArgumentList=@(), [int]$TimeoutSeconds=120, [scriptblock]$OnHeartbeat)
    $process = $null
    try {
        $known = Get-TaC9CleanupKnownFolders
        $full = Assert-TaC9CleanupPath -Path $FilePath -BasePath $known.System
        $name = [IO.Path]::GetFileName($full).ToLowerInvariant()
        if ($name -notin @('wsreset.exe','cleanmgr.exe') -or (Split-Path $full -Parent) -ine $known.System) { throw 'Only the fixed Windows cache-cleanup utilities may be launched.' }
        if (($name -eq 'wsreset.exe' -and $ArgumentList.Count -ne 0) -or ($name -eq 'cleanmgr.exe' -and ($ArgumentList.Count -ne 1 -or $ArgumentList[0] -cne '/verylowdisk'))) { throw 'The cleanup utility arguments do not match the fixed allowlist.' }
        if (-not (Test-Path -LiteralPath $full -PathType Leaf)) { return (New-TaC9CleanupResult 'SKIP' ($name + ' is not installed.')) }
        $startArguments = @{ FilePath=$full; PassThru=$true; WindowStyle='Hidden'; ErrorAction='Stop' }
        if ($ArgumentList.Count) { $startArguments.ArgumentList=$ArgumentList }
        $process = Start-Process @startArguments
        $deadline = [datetime]::UtcNow.AddSeconds([Math]::Max(1, [Math]::Min(600, $TimeoutSeconds)))
        $heartbeat = [datetime]::UtcNow.AddSeconds(5)
        while (-not $process.WaitForExit(500)) {
            if ([datetime]::UtcNow -ge $deadline) {
                try { $process.Kill(); $null=$process.WaitForExit(5000) } catch {}
                return (New-TaC9CleanupResult 'FAIL' ($name + ' timed out. Its cleanup outcome is unconfirmed; any separate Store window was left alone.'))
            }
            if ($OnHeartbeat -and [datetime]::UtcNow -ge $heartbeat) { & $OnHeartbeat ($name + ' is still running.') | Out-Null; $heartbeat=[datetime]::UtcNow.AddSeconds(5) }
        }
        if ($process.ExitCode -ne 0) { return (New-TaC9CleanupResult 'FAIL' ($name + ' exited with code ' + $process.ExitCode + '.')) }
        return (New-TaC9CleanupResult 'OK' ($name + ' exited successfully. Windows does not report per-file cleanup or deleted-byte totals through this command.'))
    } catch { return (New-TaC9CleanupResult 'FAIL' ('Windows cleanup utility failed: ' + $_.Exception.Message)) }
    finally { if ($null -ne $process) { $process.Dispose() } }
}

function Merge-TaC9CleanupResults {
    param([object[]]$Items)
    if (@($Items).Count -eq 0) { return (New-TaC9CleanupResult 'SKIP' 'No installed cache folders were found.') }
    $result = New-TaC9CleanupResult
    foreach ($item in $Items) {
        foreach ($name in @('DeletedFiles','DeletedDirectories','DeletedBytes','SkippedFiles','LockedFiles','FailedFiles')) { $result.$name += [long]$item.$name }
        $result.Details += @($item.Message) + @($item.Details)
    }
    $result.Status = if (@($Items | Where-Object Status -eq 'FAIL').Count) { 'FAIL' } elseif (@($Items | Where-Object Status -eq 'WARN').Count) { 'WARN' } elseif (@($Items | Where-Object Status -eq 'OK').Count) { 'OK' } else { 'SKIP' }
    $result.Message = '{0} files deleted; {1} entries retained ({2} locked); {3} failures. {4} bytes measured.' -f $result.DeletedFiles,$result.SkippedFiles,$result.LockedFiles,$result.FailedFiles,$result.DeletedBytes
    if ($Items.Count -eq 1) { $result.Message=$Items[0].Message }
    return $result
}

function Invoke-TaC9PremiumCacheCleanup {
    [CmdletBinding()]
    param([Parameter(Mandatory=$true)][string]$LogRoot, [scriptblock]$OnProgress)
    $results = [Collections.Generic.List[object]]::new()
    $reportPath = ''
    $deletedBytes = [long]0
    try {
        # LogRoot controls reports only. It is never used as a deletion target.
        if ($LogRoot -notmatch '^[A-Za-z]:\\') { throw 'The cleanup report folder must be an absolute local path.' }
        $reportRoot = [IO.Path]::GetFullPath($LogRoot).TrimEnd('\')
        $null = Assert-TaC9CleanupPath -Path (Join-Path $reportRoot 'CacheCleanup') -BasePath $reportRoot
        $reportDirectory = Join-Path $reportRoot 'CacheCleanup'
        New-Item -ItemType Directory -Path $reportDirectory -Force -ErrorAction Stop | Out-Null
        $reportPath = Join-Path $reportDirectory ('cleanup-' + (Get-Date -Format 'yyyyMMdd-HHmmss') + '-' + [guid]::NewGuid().ToString('N') + '.json')
        $protected = [Collections.Generic.List[string]]::new()
        $protected.Add($reportRoot)
        if ($PSScriptRoot) { $protected.Add($PSScriptRoot) }
        try { $protected.Add([Diagnostics.Process]::GetCurrentProcess().MainModule.FileName) } catch {}
        foreach ($process in @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -match '(?i)tac[-_ ]*9' })) {
            try { if ($process.Path) { $protected.Add((Split-Path $process.Path -Parent)) } } catch {}
        }
        $plan = @(Get-TaC9CleanupPlan)
        $total = $plan.Count
        $step = 0
        foreach ($item in $plan) {
            $step++
            $percent = [int][Math]::Floor(100 * ($step-1) / [double]$total)
            if ($OnProgress) { & $OnProgress $percent ('Starting ' + $item.Label) 'RUN' $step $total | Out-Null }
            try {
                switch ($item.Mode) {
                    'Files' {
                        $discoveryIssue = $item.PSObject.Properties['DiscoveryError']
                        if ($discoveryIssue -and $discoveryIssue.Value) {
                            $result = New-TaC9CleanupResult 'FAIL' ([string]$discoveryIssue.Value)
                        } elseif (@($item.Processes).Count -gt 0 -and (Test-TaC9CleanupProcessRunning -Names $item.Processes)) {
                            $result = New-TaC9CleanupResult 'SKIP' 'The application is running; its cache was preserved. Close it before a later cleanup.'
                        } else {
                            $parts = foreach ($target in @($item.Targets)) {
                                Remove-TaC9CleanupContents -Path $target.Path -BasePath $target.BasePath -MinimumAgeHours $item.MinimumAgeHours -ProtectedPaths $protected.ToArray() -PreserveTaC9:([bool]$item.PreserveTaC9) -FlatOnly:([bool]$item.FlatOnly)
                            }
                            $result = Merge-TaC9CleanupResults -Items @($parts)
                        }
                    }
                    'Update' { $result = Invoke-TaC9CleanupUpdateDownload -Target $item.Targets[0] -ProtectedPaths $protected.ToArray() }
                    'DeliveryOptimization' { $result = Invoke-TaC9CleanupDeliveryOptimization }
                    'RecycleBin' { $result = Invoke-TaC9CleanupRecycleBin }
                    'Native' {
                        $heartbeat = { param($detail) if ($OnProgress) { & $OnProgress $percent $detail 'RUN' $step $total | Out-Null } }.GetNewClosure()
                        $result = Invoke-TaC9CleanupNative -FilePath $item.FilePath -ArgumentList $item.ArgumentList -TimeoutSeconds $item.TimeoutSeconds -OnHeartbeat $heartbeat
                    }
                    default { throw 'Unknown fixed cleanup category.' }
                }
            } catch { $result = New-TaC9CleanupResult 'FAIL' ($item.Label + ': ' + $_.Exception.Message) }
            $result | Add-Member -NotePropertyName Id -NotePropertyValue $item.Id
            $result | Add-Member -NotePropertyName Label -NotePropertyValue $item.Label
            $results.Add($result)
            $deletedBytes += [long]$result.DeletedBytes
            if ($OnProgress) { & $OnProgress ([int][Math]::Floor(100*$step/[double]$total)) ($item.Label + ': ' + $result.Message) $result.Status $step $total | Out-Null }
        }
        $failed = @($results | Where-Object { $_.Status -eq 'FAIL' -or $_.FailedFiles -gt 0 }).Count
        $notes = @($results | Where-Object { $_.Status -in @('WARN','SKIP') }).Count
        $success = $failed -eq 0
        $message = if ($success) { 'Cleanup finished' + $(if ($notes) { ' with skipped or retained items' } else { '' }) + '. ' } else { 'Cleanup finished with ' + $failed + ' category failure(s). ' }
        $message += ([string]$deletedBytes + ' bytes were measured from deleted files; Windows API and utility totals are not included. Review the per-category report.')
        $report = [pscustomobject]@{ Schema=1; StartedForUser=[Environment]::UserName; CompletedAt=[datetime]::UtcNow.ToString('o'); Success=$success; Message=$message; ExitCode=$(if ($success) { 0 } else { 12 }); Results=@($results.ToArray()); DeletedBytes=$deletedBytes; ReportPath=$reportPath }
        $null = Assert-TaC9CleanupPath -Path $reportPath -BasePath $reportRoot
        $report | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $reportPath -Encoding UTF8 -ErrorAction Stop
        return $report
    } catch {
        $failure = [pscustomobject]@{ Success=$false; Message=('Cleanup stopped: ' + $_.Exception.Message); ExitCode=12; Results=@($results.ToArray()); DeletedBytes=$deletedBytes; ReportPath=$reportPath }
        try {
            if ([string]::IsNullOrWhiteSpace($reportPath)) { throw 'No report destination was prepared.' }
            $null = Assert-TaC9CleanupPath -Path $reportPath -BasePath $reportRoot
            $failure | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $reportPath -Encoding UTF8 -ErrorAction Stop
        } catch { $failure.ReportPath='' }
        return $failure
    }
}

# Cleanup workspace: importing defines functions only. Scans never clean files.
# Existing PremiumCacheCleanup.ps1 supplies fixed-path/update-activity helpers.
function Initialize-TaC9CleanupFileAccess {
    if ('TaC9CleanupV1.FileAccess' -as [type]) { return }
    Add-Type -TypeDefinition @'
using System;
using System.IO;
using System.Text;
using System.ComponentModel;
using System.Runtime.InteropServices;
using Microsoft.Win32.SafeHandles;
namespace TaC9CleanupV1 {
 public sealed class Entry { public string Identity; public long Length; public long Created; public long Modified; public bool Directory; }
 public static class FileAccess {
  [StructLayout(LayoutKind.Sequential)] struct Info { public uint Attributes; public System.Runtime.InteropServices.ComTypes.FILETIME Creation; public System.Runtime.InteropServices.ComTypes.FILETIME Access; public System.Runtime.InteropServices.ComTypes.FILETIME Write; public uint Volume; public uint SizeHigh; public uint SizeLow; public uint Links; public uint IndexHigh; public uint IndexLow; }
  [StructLayout(LayoutKind.Sequential)] struct Disposition { public int Delete; }
  [StructLayout(LayoutKind.Sequential)] struct DispositionEx { public uint Flags; }
  [DllImport("kernel32.dll", CharSet=CharSet.Unicode, SetLastError=true)] static extern SafeFileHandle CreateFile(string name,uint access,uint share,IntPtr security,uint creation,uint flags,IntPtr template);
  [DllImport("kernel32.dll", SetLastError=true)] static extern bool GetFileInformationByHandle(SafeFileHandle handle,out Info info);
  [DllImport("kernel32.dll", CharSet=CharSet.Unicode, SetLastError=true)] static extern uint GetFinalPathNameByHandle(SafeFileHandle handle,StringBuilder path,uint length,uint flags);
  [DllImport("kernel32.dll", SetLastError=true)] static extern bool SetFileInformationByHandle(SafeFileHandle handle,int kind,ref Disposition data,uint length);
  [DllImport("kernel32.dll", SetLastError=true)] static extern bool SetFileInformationByHandle(SafeFileHandle handle,int kind,ref DispositionEx data,uint length);
  static long Time(System.Runtime.InteropServices.ComTypes.FILETIME t) { return ((long)(uint)t.dwHighDateTime << 32) | (uint)t.dwLowDateTime; }
  static Entry Read(SafeFileHandle handle,string path) {
   Info info; if (!GetFileInformationByHandle(handle,out info)) throw new Win32Exception(Marshal.GetLastWin32Error());
   if ((info.Attributes & 0x400)!=0) throw new IOException("Reparse points are excluded.");
   var final = new StringBuilder(32768); uint n=GetFinalPathNameByHandle(handle,final,(uint)final.Capacity,0);
   if(n==0 || n>=final.Capacity) throw new IOException("The opened file path could not be verified.");
   string actual=final.ToString(); if(actual.StartsWith(@"\\?\")) actual=actual.Substring(4);
   if(!String.Equals(Path.GetFullPath(path).TrimEnd('\\'),actual.TrimEnd('\\'),StringComparison.OrdinalIgnoreCase)) throw new IOException("The file moved or its parent redirected.");
   return new Entry { Identity=info.Volume.ToString("X8")+":"+info.IndexHigh.ToString("X8")+info.IndexLow.ToString("X8"),Length=((long)info.SizeHigh<<32)|info.SizeLow,Created=Time(info.Creation),Modified=Time(info.Write),Directory=(info.Attributes&0x10)!=0 };
  }
  static SafeFileHandle Open(string path,bool remove) {
   // Delete handles deny write/delete sharing: validation and deletion operate on
   // the same immutable object. In-use files fail safely rather than being forced.
   var h=CreateFile(path,remove?0x10080u:0x80u,remove?1u:7u,IntPtr.Zero,3,0x02200000,IntPtr.Zero);
   if(h.IsInvalid) { int error=Marshal.GetLastWin32Error(); h.Dispose(); throw new Win32Exception(error); } return h;
  }
  public static Entry Snapshot(string path) { using(var h=Open(path,false)) return Read(h,path); }
  public static Entry SnapshotHandle(SafeFileHandle handle,string path) { return Read(handle,path); }
  static void MarkForDeletion(SafeFileHandle handle) {
   var d=new Disposition { Delete=1 }; if(SetFileInformationByHandle(handle,4,ref d,4)) return;
   int error=Marshal.GetLastWin32Error(); if(error!=5) throw new Win32Exception(error);
   Info info; if(!GetFileInformationByHandle(handle,out info)) throw new Win32Exception(Marshal.GetLastWin32Error());
   if((info.Attributes & 1)==0) throw new Win32Exception(error);
   // Retry only a read-only attribute failure, on the same verified DELETE
   // handle. FileDispositionInfoEx=21, DELETE|IGNORE_READONLY_ATTRIBUTE=0x11.
   // No POSIX semantics, attribute clearing or permission changes: in-use and
   // nonempty items still fail, and unsupported systems retain the file.
   var extended=new DispositionEx { Flags=0x11 };
   if(!SetFileInformationByHandle(handle,21,ref extended,4)) throw new Win32Exception(Marshal.GetLastWin32Error());
  }
  public static void DeleteVerified(string path,string identity,long created,long modified,long length,string expectedHash) {
   var h=CreateFile(path,0x80010080u,1u,IntPtr.Zero,3,0x02200000,IntPtr.Zero);
   if(h.IsInvalid) { int error=Marshal.GetLastWin32Error(); h.Dispose(); throw new Win32Exception(error); }
   using(h) {
    var now=Read(h,path);
    if(now.Directory || now.Identity!=identity || now.Created!=created || now.Modified!=modified || now.Length!=length) throw new IOException("The completed setup file changed since scanning.");
    using(var stream=new FileStream(h,System.IO.FileAccess.Read))
    using(var sha=System.Security.Cryptography.SHA256.Create()) {
     string hash=BitConverter.ToString(sha.ComputeHash(stream)).Replace("-","");
     if(!String.Equals(hash,expectedHash,StringComparison.OrdinalIgnoreCase)) throw new IOException("The completed setup checksum changed.");
     MarkForDeletion(h);
    }
   }
  }
  public static void Delete(string path,string identity,long created,long modified,long length,bool directory) {
   using(var h=Open(path,true)) {
    var now=Read(h,path);
    if(now.Identity!=identity || now.Created!=created || now.Directory!=directory || (!directory && (now.Modified!=modified || now.Length!=length))) throw new IOException("The item changed since the scan; scan again.");
    // Both disposition forms refuse nonempty directories; never recursive.
    MarkForDeletion(h);
   }
  }
 }
}
'@ -ErrorAction Stop | Out-Null
}

function Get-TaC9CleanupWorkspaceSid { return [Security.Principal.WindowsIdentity]::GetCurrent().User.Value }

function Get-TaC9CleanupWorkspaceStore {
    param([string]$LogRoot)
    $root = Assert-TaC9CleanupPath -Path (Join-Path $LogRoot 'Workspace') -BasePath $LogRoot
    New-Item -ItemType Directory -Path $root -Force -ErrorAction Stop | Out-Null
    # Scan paths are encrypted for this token. Every path is additionally checked
    # against a freshly discovered fixed category before it can be used.
    Add-Type -AssemblyName System.Security -ErrorAction Stop
    return $root
}

function New-TaC9CleanupWorkspaceTarget {
    param([string]$Base, [string]$Relative, [string]$Filter='*', [bool]$Flat=$false)
    return [pscustomobject]@{ Base=$Base; Path=(Join-Path $Base $Relative); Filter=$Filter; Flat=$Flat }
}

function Get-TaC9CleanupWorkspaceBrowserTargets {
    param([string]$Base, [string]$Relative, [switch]$Firefox)
    $root = Join-Path $Base $Relative
    try { $null = Assert-TaC9CleanupPath $root $Base } catch { return @() }
    if (-not (Test-Path -LiteralPath $root -PathType Container)) { return @() }
    $targets = [Collections.Generic.List[object]]::new()
    foreach ($profile in @(Get-ChildItem -LiteralPath $root -Directory -Force -ErrorAction SilentlyContinue)) {
        if (($profile.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) { continue }
        if (-not $Firefox -and $profile.Name -notmatch '^(Default|Profile [0-9]+|Guest Profile)$') { continue }
        $leaves = if ($Firefox) { @('cache2') } else { @('Cache','Code Cache','GPUCache') }
        foreach ($leaf in $leaves) { $targets.Add((New-TaC9CleanupWorkspaceTarget $Base ($Relative + '\' + $profile.Name + '\' + $leaf))) }
    }
    return @($targets.ToArray())
}

function Get-TaC9CleanupWorkspaceCodTargets {
    # Discovery is bounded to launcher-declared/default libraries and exact game
    # suffixes. Never recursively search disks for a folder named shadercache.
    $roots = [Collections.Generic.List[object]]::new()
    $pf86 = [Environment]::GetFolderPath([Environment+SpecialFolder]::ProgramFilesX86)
    if ($pf86) { $roots.Add([pscustomobject]@{ Launcher='battlenet'; Root=(Join-Path $pf86 'Call of Duty'); Marker='_retail_' }) }
    foreach ($registry in @('HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall','HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall','HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall','HKCU:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall')) {
        foreach ($entry in @(Get-ChildItem -LiteralPath $registry -ErrorAction SilentlyContinue)) {
            try {
                $value=Get-ItemProperty -LiteralPath $entry.PSPath -ErrorAction Stop
                if ($value.PSObject.Properties['DisplayName'] -and [string]$value.DisplayName -match '^Call of Duty' -and $value.PSObject.Properties['InstallLocation'] -and $value.InstallLocation) {
                    $location=([string]$value.InstallLocation).Trim().Trim('"').TrimEnd('\','/')
                    if ($location -match '^[A-Za-z]:\\') {
                        # Registry entries can name the game root or its retail/
                        # version/cache child; normalize at most three parents.
                        for ($level=0; $level -lt 4 -and $location; $level++) {
                            if ([IO.Path]::GetFileName($location) -ieq 'Call of Duty') { $roots.Add([pscustomobject]@{ Launcher='battlenet'; Root=$location; Marker='_retail_' }); break }
                            $location=Split-Path $location -Parent
                        }
                    }
                }
            } catch {}
        }
    }
    $steamRoots = [Collections.Generic.List[string]]::new()
    if ($pf86) { $steamRoots.Add((Join-Path $pf86 'Steam')) }
    foreach ($key in @('HKCU:\Software\Valve\Steam','HKLM:\SOFTWARE\WOW6432Node\Valve\Steam','HKLM:\SOFTWARE\Valve\Steam')) {
        try {
            $value=Get-ItemProperty -LiteralPath $key -ErrorAction Stop
            foreach ($name in @('SteamPath','InstallPath')) { if ($value.PSObject.Properties[$name] -and $value.$name) { $steamRoots.Add(([string]$value.$name).Replace('/','\')) } }
        } catch {}
    }
    foreach ($steam in @($steamRoots.ToArray())) {
      foreach ($libraryRelative in @('steamapps\libraryfolders.vdf','config\libraryfolders.vdf')) {
        $library=Join-Path $steam $libraryRelative
        if ((Test-Path -LiteralPath $library -PathType Leaf) -and (Get-Item -LiteralPath $library -ErrorAction SilentlyContinue).Length -le 1048576) {
            try {
                $content=[IO.File]::ReadAllText($library)
                foreach ($match in [regex]::Matches($content, '"(?:path|[0-9]+)"\s+"([^"\r\n]+)"')) {
                    $candidate=$match.Groups[1].Value.Replace('\\','\')
                    if ($candidate -match '^[A-Za-z]:\\') { $steamRoots.Add($candidate) }
                }
            } catch {}
        }
      }
    }
    foreach ($drive in [IO.DriveInfo]::GetDrives()) {
        if ($drive.IsReady -and $drive.DriveType -eq [IO.DriveType]::Fixed) {
            $steamRoots.Add((Join-Path $drive.RootDirectory.FullName 'SteamLibrary'))
            $roots.Add([pscustomobject]@{ Launcher='xbox'; Root=(Join-Path $drive.RootDirectory.FullName 'XboxGames\Call of Duty'); Marker='Content' })
            foreach ($relative in @('Program Files (x86)\Call of Duty','Program Files\Call of Duty','Games\Call of Duty','Battle.net\Call of Duty','Call of Duty')) {
                $roots.Add([pscustomobject]@{ Launcher='battlenet'; Root=(Join-Path $drive.RootDirectory.FullName $relative); Marker='_retail_' })
            }
        }
    }
    foreach ($steam in @($steamRoots.ToArray() | Select-Object -Unique)) {
        $common=Join-Path $steam 'steamapps\common'
        $roots.Add([pscustomobject]@{ Launcher='steam'; Root=(Join-Path $common 'Call of Duty HQ'); Marker='' })
        foreach ($manifest in @(Get-ChildItem -LiteralPath (Join-Path $steam 'steamapps') -File -Filter 'appmanifest_*.acf' -ErrorAction SilentlyContinue | Select-Object -First 512)) {
          if ($manifest.Length -le 1048576) {
            try {
                $content=[IO.File]::ReadAllText($manifest.FullName)
                $match=[regex]::Match($content, '"installdir"\s+"([^"\\/\r\n]+)"')
                $name=[regex]::Match($content, '"name"\s+"([^"\r\n]+)"')
                if ($name.Success -and $name.Groups[1].Value -match '(?i)Call of Duty' -and $name.Groups[1].Value -notmatch '(?i)beta' -and $match.Success -and $match.Groups[1].Value -notmatch '(?i)beta|^\.{1,2}$' -and $match.Groups[1].Value.IndexOfAny([IO.Path]::GetInvalidFileNameChars()) -lt 0) {
                    $roots.Add([pscustomobject]@{ Launcher='steam'; Root=(Join-Path $common $match.Groups[1].Value); Marker='' })
                }
            } catch {}
          }
        }
    }
    $result=@{}
    foreach ($launcher in @('battlenet','steam','xbox')) {
        foreach ($game in @('cod25','cod26')) {
            $targets=[Collections.Generic.List[object]]::new()
            foreach ($candidate in @($roots.ToArray() | Where-Object Launcher -eq $launcher)) {
                if ($launcher -eq 'steam' -and $game -eq 'cod25' -and [IO.Path]::GetFileName($candidate.Root) -ine 'Call of Duty HQ') { continue }
                $relative=if ($candidate.Marker) { $candidate.Marker + '\' + $game + '\shadercache' } else { $game + '\shadercache' }
                $path=Join-Path $candidate.Root $relative
                if ($game -eq 'cod25' -and $launcher -eq 'battlenet' -and -not (Test-Path -LiteralPath $path -PathType Container)) {
                    # Legacy Battle.net BO7 layouts are considered only when the
                    # retail cache is absent and never under XboxGames.
                    foreach ($fallback in @('cod25\shadercache','Content\cod25\shadercache')) {
                        if ($candidate.Root -notmatch '(?i)\\XboxGames\\' -and (Test-Path -LiteralPath (Join-Path $candidate.Root $fallback) -PathType Container)) { $relative=$fallback; $path=Join-Path $candidate.Root $relative; break }
                    }
                }
                if (Test-Path -LiteralPath $path -PathType Container) {
                    try { $null=Assert-TaC9CleanupPath $path $candidate.Root; $targets.Add((New-TaC9CleanupWorkspaceTarget $candidate.Root $relative)) } catch {}
                }
            }
            $result[($game + '-' + $launcher)]=@($targets.ToArray() | Sort-Object Path -Unique)
        }
    }
    return $result
}

function Initialize-TaC9CleanupRecycleBinNative {
    if ('TaC9CleanupRecycleBinV1.Shell' -as [type]) { return }
    Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
namespace TaC9CleanupRecycleBinV1 {
 public sealed class State { public int HResult; public long ItemCount; public long Bytes; }
 public static class Shell {
  // shellapi.h uses one-byte packing on x86 and normal alignment on x64.
  [StructLayout(LayoutKind.Sequential,Pack=1)] public struct QueryInfo32 { public uint Size; public long Bytes; public long Items; }
  [StructLayout(LayoutKind.Sequential)] public struct QueryInfo64 { public uint Size; public long Bytes; public long Items; }
  [DllImport("shell32.dll",EntryPoint="SHQueryRecycleBinW",CharSet=CharSet.Unicode,ExactSpelling=true,PreserveSig=true)] static extern int Query32(string root,ref QueryInfo32 info);
  [DllImport("shell32.dll",EntryPoint="SHQueryRecycleBinW",CharSet=CharSet.Unicode,ExactSpelling=true,PreserveSig=true)] static extern int Query64(string root,ref QueryInfo64 info);
  [DllImport("shell32.dll",CharSet=CharSet.Unicode,ExactSpelling=true,PreserveSig=true)] static extern int SHEmptyRecycleBinW(IntPtr parent,string root,uint flags);
  public static State QueryAll() {
   if(IntPtr.Size==8) { var info=new QueryInfo64 { Size=(uint)Marshal.SizeOf(typeof(QueryInfo64)) }; int hr=Query64(null,ref info); return new State { HResult=hr,ItemCount=info.Items,Bytes=info.Bytes }; }
   else { var info=new QueryInfo32 { Size=(uint)Marshal.SizeOf(typeof(QueryInfo32)) }; int hr=Query32(null,ref info); return new State { HResult=hr,ItemCount=info.Items,Bytes=info.Bytes }; }
  }
  // The Suite has already confirmed whole-bin scope. Let Windows own deletion;
  // never recurse into raw $Recycle.Bin paths or change permissions/attributes.
  public static int EmptyAll() { return SHEmptyRecycleBinW(IntPtr.Zero,null,7); }
 }
}
'@ -ErrorAction Stop | Out-Null
}

function Get-TaC9CleanupWorkspaceRecycleBinState {
    if (Test-TaC9CleanupSystemAccount) { throw 'Recycle Bin cleanup requires an interactive user account.' }
    Initialize-TaC9CleanupRecycleBinNative
    return [TaC9CleanupRecycleBinV1.Shell]::QueryAll()
}

function Invoke-TaC9CleanupWorkspaceEmptyRecycleBin {
    if (Test-TaC9CleanupSystemAccount) { throw 'Recycle Bin cleanup requires an interactive user account.' }
    Initialize-TaC9CleanupRecycleBinNative
    return [pscustomobject]@{ HResult=[TaC9CleanupRecycleBinV1.Shell]::EmptyAll() }
}

function Assert-TaC9CleanupWorkspaceRecycleBinState {
    param($State)
    foreach ($name in @('HResult','ItemCount','Bytes')) { if ($null -eq $State -or -not $State.PSObject.Properties[$name] -or $null -eq $State.$name) { throw 'Windows did not return a complete Recycle Bin state.' } }
    if ([int]$State.HResult -ne 0) { throw ('Windows could not query the Recycle Bin (HRESULT 0x{0:X8}).' -f [int]$State.HResult) }
    if ([long]$State.ItemCount -lt 0 -or [long]$State.Bytes -lt 0) { throw 'Windows returned an invalid Recycle Bin count or size.' }
}

function Invoke-TaC9CleanupWorkspaceWholeRecycleBin {
    param($Saved)
    $result=New-TaC9CleanupResult
    $result | Add-Member -NotePropertyMembers @{ RecycleBinScope='current-user-all-drives'; BeforeItemCount=$null; RemainingItemCount=$null; RemainingBytes=$null; EmptyHResult=$null; VerificationHResult=$null; BytesMeasured=$false }
    try {
        if (Test-TaC9CleanupSystemAccount) { throw 'Recycle Bin cleanup requires an interactive user account.' }
        if ($null -eq $Saved -or -not $Saved.PSObject.Properties['recycleBinScope'] -or $Saved.recycleBinScope -cne 'current-user-all-drives') { throw 'Scan again and confirm the entire current-user Recycle Bin before emptying it.' }
        $before=Get-TaC9CleanupWorkspaceRecycleBinState
        Assert-TaC9CleanupWorkspaceRecycleBinState $before
        $result.BeforeItemCount=[long]$before.ItemCount
    } catch { $result.Status='FAIL'; $result.Message=$_.Exception.Message; return $result }
    $emptyError=''
    try {
        $empty=Invoke-TaC9CleanupWorkspaceEmptyRecycleBin
        if ($null -eq $empty -or -not $empty.PSObject.Properties['HResult'] -or $null -eq $empty.HResult) { throw 'Windows did not return the Empty Recycle Bin result.' }
        $result.EmptyHResult=[int]$empty.HResult
        if ($result.EmptyHResult -ne 0) { $emptyError='Windows could not complete Empty Recycle Bin (HRESULT 0x{0:X8}).' -f $result.EmptyHResult }
    } catch { $emptyError=$_.Exception.Message }
    try {
        $after=Get-TaC9CleanupWorkspaceRecycleBinState
        if ($null -ne $after -and $after.PSObject.Properties['HResult'] -and $null -ne $after.HResult) { $result.VerificationHResult=[int]$after.HResult }
        Assert-TaC9CleanupWorkspaceRecycleBinState $after
        $result.RemainingItemCount=[long]$after.ItemCount; $result.RemainingBytes=[long]$after.Bytes
    } catch {
        $result.Status=if ($emptyError) { 'FAIL' } else { 'WARN' }
        $result.Message=($emptyError+' Windows could not verify the remaining Recycle Bin contents. '+$_.Exception.Message).Trim()
        return $result
    }
    if ($emptyError) { $result.Status='FAIL'; $result.Message=$emptyError+' Windows reports '+$result.RemainingItemCount+' item(s) remaining.' }
    elseif ($result.RemainingItemCount -gt 0) { $result.Status='WARN'; $result.Message='Windows completed the empty operation but reports '+$result.RemainingItemCount+' item(s) still in the Recycle Bin. Review the remaining items.' }
    elseif ($result.RemainingBytes -gt 0) { $result.Status='WARN'; $result.Message='Windows reports no remaining items but still reports '+$result.RemainingBytes+' bytes in the Recycle Bin. An empty state could not be confirmed.' }
    else { $result.Status='OK'; $result.Message="Windows reports the current user's Recycle Bin is empty on all drives. Items added since scanning were included. Exact deleted-file counts and freed bytes are not reported by Windows." }
    return $result
}

function Get-TaC9CleanupWorkspaceRecycleTargets {
    if (Test-TaC9CleanupSystemAccount) { return @() }
    $sid=Get-TaC9CleanupWorkspaceSid
    $targets=[Collections.Generic.List[object]]::new()
    foreach ($drive in [IO.DriveInfo]::GetDrives()) {
        if ($drive.IsReady -and $drive.DriveType -eq [IO.DriveType]::Fixed) {
            $base=Join-Path $drive.RootDirectory.FullName '$Recycle.Bin'
            $target=Join-Path $base $sid
            if (Test-Path -LiteralPath $target -PathType Container) { $targets.Add((New-TaC9CleanupWorkspaceTarget $base $sid)) }
        }
    }
    return @($targets.ToArray())
}

function Get-TaC9CleanupWorkspaceCatalog {
    $known=Get-TaC9CleanupKnownFolders
    $items=[Collections.Generic.List[object]]::new()
    function AddCategory([string]$Id,[string]$Label,[string]$Group,[string]$Description,[bool]$Default,[object[]]$Targets,[int]$Age=0,[string[]]$Processes=@(),[string]$Mode='Files',[string]$Confirm='',[string]$Unavailable='') {
        $items.Add([pscustomobject]@{ Id=$Id; Label=$Label; Group=$Group; Description=$Description; Default=$Default; Targets=@($Targets); Age=$Age; Processes=@($Processes); Mode=$Mode; Confirm=$Confirm; Unavailable=$Unavailable })
    }
    AddCategory 'user-temp' 'User temporary files' 'recommended' 'Temporary files and empty folders, with no age cutoff. Files in use, changed items and TaC9 setup or recovery work are retained.' $true @((New-TaC9CleanupWorkspaceTarget $known.LocalAppData 'Temp'))
    AddCategory 'windows-temp' 'Windows temporary files' 'recommended' 'Temporary files and empty folders, with no age cutoff. Running applications do not block cleanup; in-use, changed and protected items are retained.' $true @((New-TaC9CleanupWorkspaceTarget $known.Windows 'Temp'))
    AddCategory 'delivery-optimization' 'Delivery Optimization cache' 'recommended' 'Use the supported Windows cache API when Delivery Optimization is not downloading and Windows is not installing updates. Pinned content is retained; exact deleted bytes are not reported.' $true @() 0 @() 'DeliveryOptimization'
    AddCategory 'tac9-setup' 'TaC9 setup and recovery files' 'recommended' 'Remove verified leftovers from a completed Suite update. The installed Suite, saved rollback copy and recovery files are preserved.' $true @() 0 @() 'Setup'
    foreach ($browser in @(@('brave','Brave','BraveSoftware\Brave-Browser\User Data','brave'),@('chrome','Chrome','Google\Chrome\User Data','chrome'),@('edge','Edge','Microsoft\Edge\User Data','msedge'))) {
        AddCategory ($browser[0]+'-cache') ($browser[1]+' browser cache') 'browsers' 'Cached pages and code from detected profiles, with no age cutoff. Running browsers are allowed; files in use are skipped. Cookies, passwords, history and downloads are preserved.' $true @(Get-TaC9CleanupWorkspaceBrowserTargets $known.LocalAppData $browser[2]) 0 @($browser[3])
    }
    AddCategory 'firefox-cache' 'Firefox browser cache' 'browsers' 'Disk cache from detected profiles, with no age cutoff. Firefox may stay open; files in use are skipped. Cookies, passwords, history and downloads are preserved.' $true @(Get-TaC9CleanupWorkspaceBrowserTargets $known.LocalAppData 'Mozilla\Firefox\Profiles' -Firefox) 0 @('firefox')
    AddCategory 'nvidia-shaders' 'NVIDIA shader caches' 'shaders' 'Manual reset for graphics troubleshooting. Shaders rebuild and games may stutter or load longer initially. Closing games allows a fuller reset; in-use files are skipped.' $false @((New-TaC9CleanupWorkspaceTarget $known.LocalAppData 'NVIDIA\DXCache'),(New-TaC9CleanupWorkspaceTarget $known.LocalAppData 'NVIDIA\GLCache'),(New-TaC9CleanupWorkspaceTarget $known.LocalAppData 'NVIDIA Corporation\NV_Cache'),(New-TaC9CleanupWorkspaceTarget $known.ProgramData 'NVIDIA Corporation\NV_Cache')) 0 @('cod','cod22-cod','cod23-cod','cod24-cod','cod25','cod26','VALORANT-Win64-Shipping') 'Files' 'shader'
    AddCategory 'directx-shaders' 'Windows DirectX shader cache' 'shaders' 'Manual shader reset. Games rebuild these files; locked files are retained.' $false @((New-TaC9CleanupWorkspaceTarget $known.LocalAppData 'D3DSCache')) 0 @('cod','cod25','cod26','VALORANT-Win64-Shipping') 'Files' 'shader'
    AddCategory 'amd-shaders' 'AMD shader caches' 'shaders' 'Manual reset for AMD graphics troubleshooting. Games rebuild these files; locked files are retained.' $false @((New-TaC9CleanupWorkspaceTarget $known.LocalAppData 'AMD\DxCache'),(New-TaC9CleanupWorkspaceTarget $known.LocalAppData 'AMD\DxcCache'),(New-TaC9CleanupWorkspaceTarget $known.LocalAppData 'AMD\GLCache')) 0 @('cod','cod25','cod26','VALORANT-Win64-Shipping') 'Files' 'shader'
    $cod=Get-TaC9CleanupWorkspaceCodTargets
    foreach ($game in @('cod25','cod26')) {
        foreach ($launcher in @('battlenet','steam','xbox')) {
            $name=if ($game -eq 'cod25') { 'Black Ops 7' } else { 'MW4' }
            $store=if ($launcher -eq 'battlenet') { 'Battle.net' } elseif ($launcher -eq 'steam') { 'Steam' } else { 'Xbox' }
            AddCategory ($game+'-'+$launcher) ($name+' shaders - '+$store) 'shaders' 'Only the verified game shadercache folder. Configs and saves are preserved. Closing the game and launcher allows a fuller reset; in-use files are skipped. Shaders compile again.' $false @($cod[$game+'-'+$launcher]) 0 @('cod','cod25','cod26','cod22-cod','cod23-cod','cod24-cod','Battle.net','Agent','steam','XboxPcApp','GamingServicesUI') 'Files' 'shader'
        }
    }
    AddCategory 'thumbnails' 'Thumbnail cache' 'recommended' 'Windows rebuilds thumbnail previews. Explorer stays open; locked databases are skipped.' $true @((New-TaC9CleanupWorkspaceTarget $known.LocalAppData 'Microsoft\Windows\Explorer' 'thumbcache_*.db' $true))
    AddCategory 'archived-error-reports' 'Archived Windows error reports' 'review' 'Archived reports with no age cutoff. Queued and pending reports are preserved; files in use are skipped.' $false @((New-TaC9CleanupWorkspaceTarget $known.ProgramData 'Microsoft\Windows\WER\ReportArchive'),(New-TaC9CleanupWorkspaceTarget $known.LocalAppData 'Microsoft\Windows\WER\ReportArchive')) 0 @('WerFault','WerFaultSecure','wermgr')
    AddCategory 'crash-dumps' 'Crash dumps' 'recommended' 'Crash dumps with no age cutoff. Files in use are skipped. Uncheck this category if the dumps are needed for an unresolved support case.' $true @((New-TaC9CleanupWorkspaceTarget $known.LocalAppData 'CrashDumps' '*.dmp' $true),(New-TaC9CleanupWorkspaceTarget $known.Windows 'Minidump' '*.dmp' $true)) 0 @('WerFault','WerFaultSecure','wermgr')
    AddCategory 'recycle-bin' 'Recycle Bin' 'recommended' "Run last and use Windows to empty the current user's entire Recycle Bin on all drives, including items added since scanning. Permanent deletion requires confirmation." $true @() 0 @() 'RecycleBinNative' 'recycle'
    AddCategory 'component-cleanup' 'Windows component cleanup (DISM)' 'deep' 'DISM StartComponentCleanup removes superseded Windows components. This is cleanup, not RestoreHealth repair. Runs only when servicing is idle; ResetBase is never used.' $false @() 0 @() 'ComponentCleanup' 'deep'
    return @($items.ToArray())
}

function Get-TaC9CleanupWorkspaceServicingProcessNames {
    # Service hosts and unrelated application installers are not proof of active
    # Windows servicing. This list is deliberately narrower than legacy cleanup.
    return @(Get-Process -Name @('DISM','DismHost','SetupHost','SetupPrep') -ErrorAction SilentlyContinue | Select-Object -ExpandProperty ProcessName -Unique)
}

function Get-TaC9CleanupWorkspaceWuaInstallation {
    $installer=$null
    try {
        $installer=New-Object -ComObject Microsoft.Update.Installer -ErrorAction Stop
        return [pscustomobject]@{ Confirmed=$true; Busy=[bool]$installer.IsBusy; Reason='' }
    } catch {
        return [pscustomobject]@{ Confirmed=$false; Busy=$false; Reason=('Windows installation activity could not be confirmed: '+$_.Exception.Message) }
    } finally {
        if ($null -ne $installer -and [Runtime.InteropServices.Marshal]::IsComObject($installer)) { $null=[Runtime.InteropServices.Marshal]::FinalReleaseComObject($installer) }
    }
}

function Get-TaC9CleanupWorkspaceServicingActivity {
    # No BITS inspection: queued, paused or transferred jobs do not make the
    # machine busy, and ordinary file cleanup never depends on this probe.
    try {
        $processes=@(Get-TaC9CleanupWorkspaceServicingProcessNames)
        if ($processes.Count) { return [pscustomobject]@{ Confirmed=$true; Busy=$true; State='busy'; Reason=('Windows servicing is running ('+($processes -join ', ')+'). Try this category after it finishes.') } }
        $installation=Get-TaC9CleanupWorkspaceWuaInstallation
        if (-not $installation.Confirmed) { return [pscustomobject]@{ Confirmed=$false; Busy=$false; State='unsupported'; Reason=$installation.Reason } }
        if ($installation.Busy) { return [pscustomobject]@{ Confirmed=$true; Busy=$true; State='busy'; Reason='Windows Update confirms an installation in progress. Try this category after it finishes.' } }
        return [pscustomobject]@{ Confirmed=$true; Busy=$false; State='ready'; Reason='No active Windows installation or servicing tool was detected.' }
    } catch { return [pscustomobject]@{ Confirmed=$false; Busy=$false; State='unsupported'; Reason=('Windows servicing activity could not be confirmed: '+$_.Exception.Message) } }
}

function Get-TaC9CleanupWorkspaceDeliveryActivity {
    param($ServicingActivity=$null)
    if (-not (Get-Command Delete-DeliveryOptimizationCache -ErrorAction SilentlyContinue) -or -not (Get-Command Get-DeliveryOptimizationStatus -ErrorAction SilentlyContinue)) {
        return [pscustomobject]@{ Available=$false; State='unsupported'; Reason='The supported Windows Delivery Optimization API is unavailable.' }
    }
    if ($null -eq $ServicingActivity) { $ServicingActivity=Get-TaC9CleanupWorkspaceServicingActivity }
    if ($ServicingActivity.Confirmed -and $ServicingActivity.Busy) { return [pscustomobject]@{ Available=$false; State='busy'; Reason=$ServicingActivity.Reason } }
    try {
        $jobs=@(Get-DeliveryOptimizationStatus -ErrorAction Stop)
        foreach ($job in $jobs) {
            if (-not $job.PSObject.Properties['Status'] -or [string]::IsNullOrWhiteSpace([string]$job.Status)) {
                return [pscustomobject]@{ Available=$false; State='unsupported'; Reason='Delivery Optimization download activity could not be confirmed. Its cache was retained.' }
            }
            if ([string]$job.Status -in @('Downloading','Connecting')) { return [pscustomobject]@{ Available=$false; State='busy'; Reason='Delivery Optimization is downloading or connecting. Try this category after the download finishes.' } }
        }
        return [pscustomobject]@{ Available=$true; State='ready'; Reason='Delivery Optimization has no active download or connection. Pinned content will be retained.' }
    } catch { return [pscustomobject]@{ Available=$false; State='unsupported'; Reason=('Delivery Optimization activity could not be read: '+$_.Exception.Message) } }
}

function Invoke-TaC9CleanupWorkspaceDeliveryOptimization {
    $activity=Get-TaC9CleanupWorkspaceDeliveryActivity
    if (-not $activity.Available) { return (New-TaC9CleanupResult 'SKIP' $activity.Reason) }
    try {
        # The supported API excludes pinned files by default. Never stop DoSvc,
        # clear transfer jobs, supply IncludePinnedFiles, or delete raw cache paths.
        Delete-DeliveryOptimizationCache -Force -ErrorAction Stop | Out-Null
        return (New-TaC9CleanupResult 'OK' 'Delivery Optimization cache cleanup completed through Windows; pinned files were retained. Windows does not report deleted bytes.')
    } catch { return (New-TaC9CleanupResult 'FAIL' ('Delivery Optimization cleanup failed: '+$_.Exception.Message)) }
}

function Test-TaC9CleanupWorkspaceProtected {
    param([string]$Path,[string]$LogRoot,[switch]$RecycledItem,[string]$TargetRoot)
    $protected=@($LogRoot,$PSScriptRoot,(Join-Path ([Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)) 'TaC9'))
    if (Test-TaC9CleanupProtectedPath $Path $protected -PreserveTaC9:(-not $RecycledItem)) { return $true }
    # Only callers that validated a Recycle Bin category and $R/$I structure
    # may bypass naming heuristics. Already-recycled setup/backup/session names
    # are not live recovery work; the exact running/log paths above still win.
    if ($RecycledItem) { return $false }
    # Account, drive and library names outside this category's approved target
    # cannot mark its contents as a running installer or a rollback package.
    if ($TargetRoot) {
        $root=[IO.Path]::GetFullPath($TargetRoot).TrimEnd('\')
        if (!$Path.StartsWith($root+'\',[StringComparison]::OrdinalIgnoreCase)) { return $true }
        $Path=$Path.Substring($root.Length)
    }
    # Temporary directories bearing an installer/session/recovery marker are not
    # a routine-cleanup target, even when their files are old.
    return ($Path -match '(?i)[\\/](?:tac[-_ ]*9[^\\/]*|protectedruntime[^\\/]*|ps2exe[^\\/]*|[^\\/]*(?:rollback|recovery|backup|installer|setup)[^\\/]*)(?:[\\/]|$)')
}

function Test-TaC9CleanupWorkspacePathMissing {
    param([string]$Path)
    try { $null=Get-Item -LiteralPath $Path -Force -ErrorAction Stop; return $false }
    catch {
        # A lookup error is not evidence of absence. Keep the paired Recycle Bin
        # metadata unless the filesystem provider explicitly reports not found.
        if ($_.Exception -is [Management.Automation.ItemNotFoundException] -and $_.CategoryInfo.Category -eq [Management.Automation.ErrorCategory]::ObjectNotFound) { return $true }
        throw
    }
}

function Get-TaC9CleanupWorkspaceEntries {
    param($Category,[string]$LogRoot,[int]$Limit=20000,[datetime]$Deadline=[datetime]::MaxValue,[long]$MaxCharacters=12000000)
    Initialize-TaC9CleanupFileAccess
    $files=[Collections.Generic.List[object]]::new(); $dirs=[Collections.Generic.List[object]]::new()
    $notes=[Collections.Generic.List[string]]::new(); $skipped=0; $total=[long]0; $characters=[long]0; $limited=$false
    $cutoff=[datetime]::UtcNow.AddHours(-[int]$Category.Age).ToFileTimeUtc()
    $seen=[Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $recycleMetadata=[Collections.Generic.Dictionary[string,object]]::new([StringComparer]::OrdinalIgnoreCase)
    $removeEmptyTempFolders=($Category.Mode -eq 'Files' -and $Category.Id -in @('user-temp','windows-temp'))
    foreach ($target in @($Category.Targets)) {
        if ($limited) { break }
        try { $root=Assert-TaC9CleanupPath $target.Path $target.Base } catch { $notes.Add($_.Exception.Message); continue }
        if (-not (Test-Path -LiteralPath $root -PathType Container)) { continue }
        $pending=[Collections.Generic.Stack[string]]::new(); $pending.Push($root)
        while ($pending.Count -and -not $limited) {
            if ([datetime]::UtcNow -ge $Deadline) { $limited=$true; break }
            $folder=$pending.Pop()
            $children=$null
            try { $null=Assert-TaC9CleanupPath $folder $target.Base; $children=([IO.DirectoryInfo]::new($folder)).EnumerateFileSystemInfos().GetEnumerator() }
            catch { $skipped++; if ($notes.Count -lt 10) { $notes.Add('A folder could not be inspected: '+$_.Exception.Message) }; continue }
            try { while ($true) {
                if ([datetime]::UtcNow -ge $Deadline) { $limited=$true; break }
                try { if (-not $children.MoveNext()) { break }; $child=$children.Current }
                catch { $skipped++; break }
                try {
                    $path=Assert-TaC9CleanupPath $child.FullName $root
                    if ($Category.Mode -eq 'RecycleBin') {
                        $relative=$path.Substring($root.Length+1)
                        if ($relative -notmatch '^\$[RI][^\\]+(?:\\.*)?$' -or ($relative.StartsWith('$I') -and $relative.Contains('\'))) { continue }
                        $first=($relative -split '\\')[0]
                        if (-not (Test-Path -LiteralPath (Join-Path $root ('$I'+$first.Substring(2))) -PathType Leaf)) { $skipped++; continue }
                        # NTFS commonly enumerates all $I records before $R data.
                        # Let payloads use the bounded batch first, otherwise a
                        # metadata-only partial batch can repeat forever.
                        if ($first.StartsWith('$I') -and -not (Test-TaC9CleanupWorkspacePathMissing (Join-Path $root ('$R'+$first.Substring(2))))) { continue }
                    }
                    if (Test-TaC9CleanupWorkspaceProtected $path $LogRoot -RecycledItem:($Category.Mode -eq 'RecycleBin') -TargetRoot $root) { $skipped++; continue }
                    $isDirectory=($child -is [IO.DirectoryInfo])
                    if ($isDirectory -and $target.Flat) { continue }
                    if (-not $isDirectory -and $child.Name -notlike $target.Filter) { continue }
                    if ($seen.Contains($path)) { continue }
                    $state=[TaC9CleanupV1.FileAccess]::Snapshot($path)
                    if (-not $isDirectory -and $Category.Age -gt 0 -and ($state.Created -gt $cutoff -or $state.Modified -gt $cutoff)) { $skipped++; continue }
                    $entryCharacters=[long]($path.Length+$root.Length+$target.Base.Length+250)
                    # Bound every retained path, including queued directories
                    # which are traversed but too recent to remove. A separate
                    # visited-folder cap can stop before eligible files even
                    # when the scan still has time and memory available.
                    if ((-not $isDirectory -and $files.Count -ge $Limit) -or $entryCharacters -gt ($MaxCharacters-$characters)) { $limited=$true; break }
                    $null=$seen.Add($path); $characters+=$entryCharacters
                    $entry=[pscustomobject]@{ Path=$path; Root=$root; Base=$target.Base; Identity=$state.Identity; Length=$state.Length; Created=$state.Created; Modified=$state.Modified; Directory=$state.Directory }
                    if ($Category.Mode -eq 'RecycleBin' -and $first.StartsWith('$R')) {
                        $metadataPath=Join-Path $root ('$I'+$first.Substring(2))
                        if (-not $recycleMetadata.ContainsKey($metadataPath)) { $recycleMetadata.Add($metadataPath,[pscustomobject]@{ Path=$metadataPath; Root=$root; Base=$target.Base }) }
                    }
                    if ($isDirectory) {
                        # Temp folders are checked for nonrecursive removal
                        # after captured files. Any future age rule must also
                        # restrict directories, without stopping traversal.
                        if (-not $removeEmptyTempFolders -or $Category.Age -eq 0 -or ($state.Created -le $cutoff -and $state.Modified -le $cutoff)) {
                            $dirs.Add($entry)
                        }
                        $pending.Push($path); continue
                    }
                    $files.Add($entry); $total+=$state.Length
                } catch { $skipped++; if ($notes.Count -lt 10) { $notes.Add('An inaccessible, linked or changing item was retained.') } }
            } } finally { if ($children -is [IDisposable]) { $children.Dispose() } }
        }
    }
    # Paired metadata uses only capacity left after payload discovery. When a
    # batch fills up, $I stays untouched; after its payload is removed it becomes
    # an orphan record that the next scan can capture normally. This also allows
    # an empty captured $R directory and its metadata to be finalized together.
    foreach ($metadata in $recycleMetadata.Values) {
        if ([datetime]::UtcNow -ge $Deadline) { $limited=$true; break }
        try {
            $path=Assert-TaC9CleanupPath $metadata.Path $metadata.Root
            $null=Assert-TaC9CleanupPath $metadata.Root $metadata.Base
            if ($seen.Contains($path) -or (Test-TaC9CleanupWorkspaceProtected $path $LogRoot -RecycledItem)) { continue }
            $state=[TaC9CleanupV1.FileAccess]::Snapshot($path)
            if ($state.Directory) { continue }
            $entryCharacters=[long]($path.Length+$metadata.Root.Length+$metadata.Base.Length+250)
            if ($files.Count -ge $Limit -or $entryCharacters -gt ($MaxCharacters-$characters)) { $limited=$true; break }
            $null=$seen.Add($path)
            $files.Add([pscustomobject]@{ Path=$path; Root=$metadata.Root; Base=$metadata.Base; Identity=$state.Identity; Length=$state.Length; Created=$state.Created; Modified=$state.Modified; Directory=$false })
            $characters+=$entryCharacters
            $total+=$state.Length
        } catch { $skipped++; if ($notes.Count -lt 10) { $notes.Add('Recycle Bin metadata was retained because it could not be safely captured.') } }
    }
    if ($limited) {
        if ($removeEmptyTempFolders -and $dirs.Count -gt 0) { $notes.Add(('Partial scan: only these {0} scanned files and {1} folders can be cleaned. Folders are removed only when empty. Scan again afterward for remaining items.' -f $files.Count,$dirs.Count)) }
        elseif ($files.Count -gt 0) { $notes.Add(('Partial scan: only these {0} scanned files can be cleaned. Scan again afterward for remaining files.' -f $files.Count)) }
        else { $notes.Add('The scan limit was reached before any eligible files were captured. No cleanup is authorized for this category; scan again.') }
    }
    return [pscustomobject]@{ Files=@($files.ToArray()); Directories=@($dirs.ToArray()); Bytes=$total; Skipped=$skipped; Notes=@($notes.ToArray()); Limited=$limited; Characters=$characters }
}

function Write-TaC9CleanupWorkspaceManifest {
    param([string]$Path,$Value)
    $plain=[Text.Encoding]::UTF8.GetBytes(($Value | ConvertTo-Json -Depth 14 -Compress))
    if ($plain.Length -gt 67108864) { throw 'The cleanup scan exceeds the protected storage limit. Review large folders manually.' }
    $bytes=[Security.Cryptography.ProtectedData]::Protect($plain,[Text.Encoding]::UTF8.GetBytes('TaC9.Cleanup.Scan.v1'),[Security.Cryptography.DataProtectionScope]::CurrentUser)
    $stream=[IO.File]::Open($Path,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
    try { $stream.Write($bytes,0,$bytes.Length) } finally { $stream.Dispose() }
}

function Read-TaC9CleanupWorkspaceManifest {
    param([string]$LogRoot,[string]$ScanId,[switch]$Consume)
    if ($ScanId -notmatch '^[a-f0-9]{32}$') { throw 'Scan first: the cleanup scan identifier is invalid.' }
    $store=Get-TaC9CleanupWorkspaceStore $LogRoot
    $path=Assert-TaC9CleanupPath (Join-Path $store ($ScanId+'.scan')) $store
    $stream=$null
    try {
        $stream=[IO.File]::Open($path,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::None)
        if ($stream.Length -gt 134217728) { throw 'The saved cleanup scan is too large. Scan again.' }
        $bytes=New-Object byte[] ([int]$stream.Length)
        $offset=0; while ($offset -lt $bytes.Length) { $n=$stream.Read($bytes,$offset,$bytes.Length-$offset); if ($n -le 0) { throw 'The cleanup scan is incomplete.' }; $offset+=$n }
        $plain=[Security.Cryptography.ProtectedData]::Unprotect($bytes,[Text.Encoding]::UTF8.GetBytes('TaC9.Cleanup.Scan.v1'),[Security.Cryptography.DataProtectionScope]::CurrentUser)
        $manifest=[Text.Encoding]::UTF8.GetString($plain) | ConvertFrom-Json
        if ($manifest.schema -ne 1 -or $manifest.scanId -cne $ScanId -or $manifest.sid -cne (Get-TaC9CleanupWorkspaceSid)) { throw 'The saved cleanup scan does not match this session.' }
        if ([datetime]::Parse($manifest.expiresUtc).ToUniversalTime() -lt [datetime]::UtcNow) { throw 'This cleanup scan expired. Scan again before cleaning.' }
    } finally { if ($stream) { $stream.Dispose() } }
    if ($Consume) {
        # Atomic rename reserves this scan once. Two workers cannot both consume it.
        $used=Join-Path $store ($ScanId+'.used')
        [IO.File]::Move($path,$used)
        Remove-Item -LiteralPath $used -Force -ErrorAction Stop
    }
    return $manifest
}

function Get-TaC9CleanupSetupHash {
    param([IO.Stream]$Stream)
    $sha=[Security.Cryptography.SHA256]::Create()
    try { $null=$Stream.Seek(0,[IO.SeekOrigin]::Begin); return [BitConverter]::ToString($sha.ComputeHash($Stream)).Replace('-','') }
    finally { $sha.Dispose(); $null=$Stream.Seek(0,[IO.SeekOrigin]::Begin) }
}

function Close-TaC9CleanupSetupContext {
    param($Context)
    if ($null -eq $Context) { return }
    for ($index=$Context.Handles.Count-1; $index -ge 0; $index--) { try { $Context.Handles[$index].Dispose() } catch {} }
}

function Open-TaC9CleanupSetupProofFile {
    param([string]$Path,[string]$Base,$Handles)
    $path=Assert-TaC9CleanupPath $Path $Base
    $stream=[IO.File]::Open($path,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read)
    $Handles.Add($stream)
    # Validate the actual open handle, not a second path lookup after opening.
    $state=[TaC9CleanupV1.FileAccess]::SnapshotHandle($stream.SafeFileHandle,$path)
    if ($state.Directory) { throw 'A completed-update proof must be a regular file.' }
    return $stream
}

function Open-TaC9CleanupSetupContext {
    $context=[pscustomobject]@{ State='empty'; Reason='No verified completed-update leftovers. Installed Suite, rollback and recovery files are preserved.'; ReceiptHash=''; Candidates=@(); Handles=[Collections.Generic.List[IDisposable]]::new() }
    $keep=$false
    try {
        Initialize-TaC9CleanupFileAccess
        $known=Get-TaC9CleanupKnownFolders
        $receiptPath=Join-Path $known.LocalAppData 'TaC9\Logs\LastUpdateInstall.json'
        if (-not (Test-Path -LiteralPath $receiptPath -PathType Leaf)) { return $context }
        $receiptStream=Open-TaC9CleanupSetupProofFile $receiptPath $known.LocalAppData $context.Handles
        if ($receiptStream.Length -le 0 -or $receiptStream.Length -gt 1048576) { return $context }
        $raw=New-Object byte[] ([int]$receiptStream.Length)
        $offset=0; while ($offset -lt $raw.Length) { $count=$receiptStream.Read($raw,$offset,$raw.Length-$offset); if ($count -le 0) { throw 'Incomplete update receipt.' }; $offset+=$count }
        $receipt=[Text.Encoding]::UTF8.GetString($raw) | ConvertFrom-Json
        if ($receipt.schema -ne 1 -or $receipt.id -notmatch '^[a-f0-9]{32}$' -or $receipt.outcome -cne 'installed' -or $receipt.relaunchStarted -isnot [bool] -or -not $receipt.relaunchStarted -or -not $receipt.finishedUtc) { return $context }
        if (-not $receipt.PSObject.Properties['completedFileDisposal']) { return $context }
        $finished=[datetime]::Parse($receipt.finishedUtc).ToUniversalTime()
        if ($finished -gt [datetime]::UtcNow.AddMinutes(5) -or $finished -lt [datetime]::Parse($receipt.startedUtc).ToUniversalTime()) { return $context }
        $proof=$receipt.completedFileDisposal
        if ($proof.schema -ne 1 -or $proof.installedTargetHash -notmatch '^[a-fA-F0-9]{64}$' -or $proof.originalHash -notmatch '^[a-fA-F0-9]{64}$' -or $proof.packageHash -ine $proof.installedTargetHash -or $proof.previousSiblingHash -ine $proof.originalHash -or $proof.retainedRollbackHash -ine $proof.originalHash) { return $context }
        $target=[IO.Path]::GetFullPath([string]$receipt.target)
        $targetFolder=Split-Path $target -Parent
        $target=Assert-TaC9CleanupPath $target $targetFolder
        if ([IO.Path]::GetExtension($target) -ine '.exe' -or $receipt.target -ine $target) { return $context }
        $package=[IO.Path]::GetFullPath([string]$proof.packagePath)
        $staging=Split-Path $package -Parent
        $allowedStaging=@((Join-Path $known.ProgramData 'TaC9\V2\Update\Staging'),(Join-Path $known.ProgramData 'TaC9\V3\Update\Staging'))
        if ($staging -notin $allowedStaging -or [IO.Path]::GetFileName($package) -notmatch '^TaC9-(\d+\.\d+\.\d+(?:\.\d+)?)-[1-9]\d*-[a-fA-F0-9]{32}\.exe$') { return $context }
        $packageVersion=$Matches[1]
        if ([version]$packageVersion -ne [version]$receipt.targetVersion) { return $context }
        $package=Assert-TaC9CleanupPath $package $staging
        $old=$target+'.tac9-'+$receipt.id+'.old'
        if ($proof.previousSiblingPath -ine $old) { return $context }
        $old=Assert-TaC9CleanupPath $old $targetFolder
        # Upgrades can stage through V2 while the current helper retains recovery
        # under V3. Both exact rollback locations are independently allowlisted;
        # never infer a recovery path from a package directory or accept a wider
        # rollback folder supplied by the receipt.
        $rollback=[IO.Path]::GetFullPath([string]$proof.retainedRollbackPath)
        $allowedRollbacks=@((Join-Path $known.ProgramData 'TaC9\V2\Update\Rollback\TaC9-previous.exe'),(Join-Path $known.ProgramData 'TaC9\V3\Update\Rollback\TaC9-previous.exe'))
        if ($rollback -notin $allowedRollbacks -or $proof.retainedRollbackPath -ine $rollback -or $receipt.recoveryPath -ine $rollback) { return $context }
        $rollback=Assert-TaC9CleanupPath $rollback $known.ProgramData
        $lockPath=Assert-TaC9CleanupPath ($target+'.tac9-update.lock') $targetFolder
        if (-not (Test-Path -LiteralPath $lockPath -PathType Leaf)) { return $context }
        try { $lock=[IO.File]::Open($lockPath,[IO.FileMode]::Open,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None) }
        catch { $context.State='busy'; $context.Reason='The Suite updater is using its files, or its lock cannot be acquired. Completed-update leftovers were retained.'; return $context }
        $context.Handles.Add($lock)
        $null=[TaC9CleanupV1.FileAccess]::SnapshotHandle($lock.SafeFileHandle,$lockPath)
        $targetStream=Open-TaC9CleanupSetupProofFile $target $targetFolder $context.Handles
        if ((Get-TaC9CleanupSetupHash $targetStream) -ine $proof.installedTargetHash) { return $context }
        $candidates=[Collections.Generic.List[object]]::new()
        if (Test-Path -LiteralPath $package -PathType Leaf) { $candidates.Add([pscustomobject]@{ Path=$package; Root=$staging; Hash=[string]$proof.packageHash; Role='package' }) }
        # Only the sibling .old file depends on the retained rollback proof. The
        # rollback itself is never returned as a candidate or deleted.
        if ((Test-Path -LiteralPath $old -PathType Leaf) -and (Test-Path -LiteralPath $rollback -PathType Leaf)) {
            $rollbackStream=Open-TaC9CleanupSetupProofFile $rollback $known.ProgramData $context.Handles
            if ((Get-TaC9CleanupSetupHash $rollbackStream) -ieq $proof.originalHash) { $candidates.Add([pscustomobject]@{ Path=$old; Root=$targetFolder; Hash=[string]$proof.originalHash; Role='previous-sibling' }) }
        }
        $context.ReceiptHash=Get-TaC9CleanupSetupHash $receiptStream
        $context.Candidates=@($candidates.ToArray())
        if ($context.Candidates.Count -gt 0) { $context.State='ready'; $context.Reason='' }
        $keep=$true
        return $context
    } catch { return $context }
    finally { if (-not $keep) { Close-TaC9CleanupSetupContext $context } }
}

function Get-TaC9CleanupSetupEntries {
    $context=Open-TaC9CleanupSetupContext
    $files=[Collections.Generic.List[object]]::new(); $total=[long]0; $skipped=0
    try {
        foreach ($candidate in $context.Candidates) {
            $stream=$null
            try {
                $path=Assert-TaC9CleanupPath $candidate.Path $candidate.Root
                $stream=[IO.File]::Open($path,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read)
                $state=[TaC9CleanupV1.FileAccess]::SnapshotHandle($stream.SafeFileHandle,$path)
                if ($state.Directory -or (Get-TaC9CleanupSetupHash $stream) -ine $candidate.Hash) { $skipped++; continue }
                $files.Add([pscustomobject]@{ Path=$path; Root=$candidate.Root; Base=$candidate.Root; Identity=$state.Identity; Length=$state.Length; Created=$state.Created; Modified=$state.Modified; Directory=$false; Hash=$candidate.Hash; Role=$candidate.Role })
                $total+=$state.Length
            } catch { $skipped++ }
            finally { if ($stream) { $stream.Dispose() } }
        }
        $stateName=if ($files.Count -gt 0) { 'ready' } elseif ($context.State -eq 'busy') { 'busy' } else { 'empty' }
        $reason=if ($files.Count -gt 0) { '' } elseif ($stateName -eq 'busy') { $context.Reason } else { 'No verified completed-update leftovers. Installed Suite, rollback and recovery files are preserved.' }
        return [pscustomobject]@{ Files=@($files.ToArray()); Directories=@(); Bytes=$total; Skipped=$skipped; Notes=@(); Limited=$false; Characters=0; State=$stateName; Reason=$reason; ReceiptHash=$context.ReceiptHash }
    } finally { Close-TaC9CleanupSetupContext $context }
}

function Invoke-TaC9CleanupSetupFiles {
    param($Saved)
    $result=New-TaC9CleanupResult
    $context=Open-TaC9CleanupSetupContext
    try {
        if ($context.State -ne 'ready' -or -not $Saved.PSObject.Properties['setupReceiptHash'] -or $context.ReceiptHash -cne $Saved.setupReceiptHash) { return (New-TaC9CleanupResult 'SKIP' 'The completed-update receipt or recovery proof changed, or the updater is active. Setup files were retained; scan again.') }
        foreach ($entry in @($Saved.files)) {
            if (@($context.Candidates | Where-Object { $_.Path -ieq $entry.Path -and $_.Role -ceq $entry.Role -and $_.Hash -ieq $entry.Hash }).Count -ne 1) { return (New-TaC9CleanupResult 'SKIP' 'A completed-update file or its recovery proof changed. Setup files were retained; scan again.') }
        }
        foreach ($entry in @($Saved.files)) {
            try {
                $candidate=@($context.Candidates | Where-Object { $_.Path -ieq $entry.Path -and $_.Role -ceq $entry.Role -and $_.Hash -ieq $entry.Hash })
                if ($candidate.Count -ne 1) { throw 'The exact completed-update candidate is no longer verified.' }
                $path=Assert-TaC9CleanupPath $candidate[0].Path $candidate[0].Root
                # This is the sole narrow TaC9-protection exception: exact proof-
                # backed package/.old paths, never a directory or arbitrary file.
                [TaC9CleanupV1.FileAccess]::DeleteVerified($path,$entry.Identity,[long]$entry.Created,[long]$entry.Modified,[long]$entry.Length,$candidate[0].Hash)
                $result.DeletedFiles++; $result.DeletedBytes+=[long]$entry.Length
            } catch { $result.SkippedFiles++; if ($result.Details.Count -lt 5) { $result.Details+=('A setup file was retained: '+$_.Exception.Message) } }
        }
        $result.Status=if ($result.SkippedFiles -gt 0) { 'WARN' } elseif ($result.DeletedFiles -gt 0) { 'OK' } else { 'SKIP' }
        $result.Message='{0} verified completed-update leftovers removed; {1} bytes measured; {2} changed or locked files retained. Installed Suite and rollback/recovery files were preserved.' -f $result.DeletedFiles,$result.DeletedBytes,$result.SkippedFiles
        return $result
    } finally { Close-TaC9CleanupSetupContext $context }
}

function Get-TaC9CleanupWorkspaceScan {
    [CmdletBinding()]
    param([Parameter(Mandatory=$true)][string]$LogRoot,[scriptblock]$OnProgress)
    $store=Get-TaC9CleanupWorkspaceStore $LogRoot
    foreach ($old in @(Get-ChildItem -LiteralPath $store -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '^[a-f0-9]{32}\.(scan|used)$' -and $_.LastWriteTimeUtc -lt [datetime]::UtcNow.AddMinutes(-30) })) {
        try { $null=Assert-TaC9CleanupPath $old.FullName $store; Remove-Item -LiteralPath $old.FullName -Force -ErrorAction Stop } catch {}
    }
    $id=[guid]::NewGuid().ToString('N'); $created=[datetime]::UtcNow
    $public=[Collections.Generic.List[object]]::new(); $private=[Collections.Generic.List[object]]::new()
    $catalog=@(Get-TaC9CleanupWorkspaceCatalog); $index=0; $budget=20000; $charBudget=[long]12000000; $total=[long]0; $fileCount=[long]0; $directoryCount=[long]0
    $activity=Get-TaC9CleanupWorkspaceServicingActivity; $deadline=[datetime]::UtcNow.AddSeconds(90)
    foreach ($category in $catalog) {
        $index++
        if ($OnProgress) { & $OnProgress ([int](90*$index/$catalog.Count)) ('Scanning '+$category.Label) 'RUN' $index $catalog.Count | Out-Null }
        $available=$true; $reason=''; $estimate=$true; $availability='ready'
        if ($category.Unavailable) { $available=$false; $availability='protected'; $reason=$category.Unavailable }
        elseif ($category.Mode -eq 'ComponentCleanup' -and ($activity.Busy -or -not $activity.Confirmed)) { $available=$false; $availability=$activity.State; $reason=$activity.Reason }
        elseif ($category.Mode -eq 'DeliveryOptimization') {
            $delivery=Get-TaC9CleanupWorkspaceDeliveryActivity -ServicingActivity $activity
            $available=$delivery.Available; $availability=$delivery.State
            if (-not $available) { $reason=$delivery.Reason }
        }
        if ($category.Mode -in @('DeliveryOptimization','ComponentCleanup')) { $estimate=$false }
        $scan=[pscustomobject]@{ Files=@(); Directories=@(); Bytes=[long]0; Skipped=0; Notes=@(); Limited=$false }
        $actionableDirectories=0; $setupReceiptHash=''; $itemCount=$null; $recycleBinScope=''
        if ($category.Mode -eq 'RecycleBinNative') {
            $recycleBinScope='current-user-all-drives'
            try {
                if (Test-TaC9CleanupSystemAccount) { throw 'Recycle Bin cleanup requires an interactive user account.' }
                $state=Get-TaC9CleanupWorkspaceRecycleBinState
                Assert-TaC9CleanupWorkspaceRecycleBinState $state
                $itemCount=[long]$state.ItemCount; $scan.Bytes=[long]$state.Bytes
                $available=($itemCount -gt 0 -or $scan.Bytes -gt 0); $availability=if ($available) { 'ready' } else { 'empty' }
                $reason=if ($available) { 'Windows preview of the entire current-user Recycle Bin. Cleanup also includes items added after this scan.' } else { 'Windows reports the Recycle Bin is empty.' }
            } catch { $available=$false; $availability='unsupported'; $estimate=$false; $reason=$_.Exception.Message }
        }
        if ($category.Mode -eq 'Setup') {
            $scan=Get-TaC9CleanupSetupEntries
            $setupReceiptHash=$scan.ReceiptHash
            $available=($scan.Files.Count -gt 0); $availability=$scan.State; $reason=$scan.Reason
            $budget-=$scan.Files.Count
        }
        if ($available -and $category.Mode -in @('Files','RecycleBin')) {
            if ($budget -gt 0 -and $charBudget -gt 0 -and [datetime]::UtcNow -lt $deadline) { $scan=Get-TaC9CleanupWorkspaceEntries $category $LogRoot $budget $deadline $charBudget; $budget-=$scan.Files.Count; $charBudget-=$scan.Characters }
            else { $available=$false; $availability='limited'; $scan.Limited=$true; $estimate=$false; $reason='Scan limit reached. Clean scanned items and scan again.' }
            if ($category.Mode -eq 'RecycleBin' -or $category.Id -in @('user-temp','windows-temp')) { $actionableDirectories=$scan.Directories.Count }
            if ($scan.Limited) {
                $available=($scan.Files.Count -gt 0 -or $actionableDirectories -gt 0); $availability='limited'; $estimate=$available
                $reason=if ($actionableDirectories -gt 0) { 'Partial scan: only these {0} scanned files and {1} folders can be cleaned. Folders are removed only when empty. Scan again afterward for remaining items.' -f $scan.Files.Count,$actionableDirectories } elseif ($available) { 'Partial scan: only these {0} scanned files can be cleaned. Scan again afterward for remaining files.' -f $scan.Files.Count } else { 'The scan limit was reached before any eligible files were captured. No cleanup is authorized for this category; scan again.' }
            }
            if ($scan.Files.Count -eq 0 -and $actionableDirectories -eq 0) {
                $available=$false
                if (-not $reason) {
                    $availability='empty'
                    $reason=if ($category.Age -gt 0) { 'Nothing eligible to clean. Recent, protected, linked and inaccessible items are retained.' } else { 'Nothing eligible to clean. Protected, linked and inaccessible items are retained; this category has no age limit.' }
                }
            }
        }
        $paths=@($category.Targets | ForEach-Object { $_.Path } | Select-Object -Unique)
        $public.Add([pscustomobject]@{ id=$category.Id; label=$category.Label; group=$category.Group; description=$category.Description; recommended=[bool]$category.Default; selectedByDefault=($category.Default -and $available); available=$available; availabilityState=$availability; reason=$reason; fileCount=[long]$scan.Files.Count; directoryCount=[long]$actionableDirectories; itemCount=$itemCount; itemCountKnown=($null -ne $itemCount -and -not ($itemCount -eq 0 -and $scan.Bytes -gt 0)); recycleBinScope=$recycleBinScope; bytes=[long]$scan.Bytes; paths=$paths; estimateKnown=$estimate; confirmKind=$category.Confirm; skippedFiles=$scan.Skipped; notes=@($scan.Notes); limited=$scan.Limited })
        $private.Add([pscustomobject]@{ id=$category.Id; available=$available; paths=$paths; files=@($scan.Files); directories=@($scan.Directories); skipped=$scan.Skipped; limited=$scan.Limited; setupReceiptHash=$setupReceiptHash; recycleBinScope=$recycleBinScope })
        $total+=$scan.Bytes; $fileCount+=$scan.Files.Count; $directoryCount+=$actionableDirectories
    }
    $manifest=[pscustomobject]@{ schema=1; scanId=$id; sid=(Get-TaC9CleanupWorkspaceSid); createdUtc=$created.ToString('o'); expiresUtc=$created.AddMinutes(30).ToString('o'); categories=@($private.ToArray()) }
    Write-TaC9CleanupWorkspaceManifest (Join-Path $store ($id+'.scan')) $manifest
    foreach ($old in @(Get-ChildItem -LiteralPath $store -File -Filter '*.scan' -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '^[a-f0-9]{32}\.scan$' } | Sort-Object LastWriteTimeUtc -Descending | Select-Object -Skip 4)) {
        try { $null=Assert-TaC9CleanupPath $old.FullName $store; Remove-Item -LiteralPath $old.FullName -Force -ErrorAction Stop } catch {}
    }
    return [pscustomobject]@{ scanId=$id; createdUtc=$manifest.createdUtc; expiresUtc=$manifest.expiresUtc; categories=@($public.ToArray()); totalBytes=$total; totalFiles=$fileCount; totalDirectories=$directoryCount; message='Scan finished. Select categories to clean and review any partial-scan notes. File cleanup covers captured eligible items; temp folders are removed only when empty. Recycle Bin cleanup runs last and empties the entire current-user bin, including items added since this preview.' }
}

function Test-TaC9CleanupWorkspaceEntry {
    param($Entry,$Category,[string]$LogRoot)
    $target=@($Category.Targets | Where-Object { $_.Path -ieq $Entry.Root -and $_.Base -ieq $Entry.Base })
    if ($target.Count -ne 1) { throw 'The category location changed since the scan. Scan again.' }
    $path=Assert-TaC9CleanupPath $Entry.Path $target[0].Path
    $null=Assert-TaC9CleanupPath $target[0].Path $target[0].Base
    if ($Category.Mode -eq 'RecycleBin') {
        $relative=$path.Substring($Entry.Root.Length+1)
        if ($relative -notmatch '^\$[RI][^\\]+(?:\\.*)?$' -or ($relative.StartsWith('$I') -and $relative.Contains('\'))) { throw 'This is not a captured Recycle Bin item.' }
    }
    if (Test-TaC9CleanupWorkspaceProtected $path $LogRoot -RecycledItem:($Category.Mode -eq 'RecycleBin') -TargetRoot $target[0].Path) { throw 'This file is protected.' }
    if (-not $Entry.Directory -and [IO.Path]::GetFileName($path) -notlike $target[0].Filter) { throw 'This file no longer matches the cleanup category.' }
    if ($target[0].Flat -and (Split-Path $path -Parent) -ine $target[0].Path) { throw 'Nested files are excluded from this category.' }
    if ($Category.Age -gt 0 -and (-not $Entry.Directory -or $Category.Id -in @('user-temp','windows-temp'))) {
        $cutoff=[datetime]::UtcNow.AddHours(-[int]$Category.Age).ToFileTimeUtc()
        if ([long]$Entry.Created -gt $cutoff -or [long]$Entry.Modified -gt $cutoff) { throw 'This item is too recent for cleanup.' }
    }
    return $path
}

function Invoke-TaC9CleanupWorkspaceFiles {
    param($Saved,$Category,[string]$LogRoot)
    Initialize-TaC9CleanupFileAccess
    $result=New-TaC9CleanupResult; $result.SkippedFiles=[long]$Saved.skipped
    $metadata=[Collections.Generic.List[object]]::new()
    foreach ($entry in @($Saved.files)) {
        if ($Category.Mode -eq 'RecycleBin' -and (Split-Path $entry.Path -Parent) -ieq $entry.Root -and [IO.Path]::GetFileName($entry.Path).StartsWith('$I')) { $metadata.Add($entry); continue }
        try {
            $path=Test-TaC9CleanupWorkspaceEntry $entry $Category $LogRoot
            [TaC9CleanupV1.FileAccess]::Delete($path,$entry.Identity,[long]$entry.Created,[long]$entry.Modified,[long]$entry.Length,$false)
            $result.DeletedFiles++; $result.DeletedBytes+=[long]$entry.Length
        } catch { $result.SkippedFiles++; if ($result.Details.Count -lt 10) { $result.Details+=('Retained a changed, inaccessible or locked file: '+$_.Exception.Message) } }
    }
    # Browser/shader cache directories stay in place. Captured temp directories and
    # Recycle Bin payload directories may be removed only when empty. The root
    # is never captured; new or uncaptured children prevent directory deletion.
    if ($Category.Mode -eq 'RecycleBin' -or ($Category.Mode -eq 'Files' -and $Category.Id -in @('user-temp','windows-temp'))) {
        foreach ($entry in @($Saved.directories | Sort-Object { $_.Path.Length } -Descending)) {
            try {
                $path=Test-TaC9CleanupWorkspaceEntry $entry $Category $LogRoot
                [TaC9CleanupV1.FileAccess]::Delete($path,$entry.Identity,[long]$entry.Created,[long]$entry.Modified,[long]$entry.Length,$true)
                $result.DeletedDirectories++
            } catch { $result.SkippedFiles++; if ($result.Details.Count -lt 10) { $result.Details+=('Retained a nonempty, changed, inaccessible or locked folder: '+$_.Exception.Message) } }
        }
    }
    if ($Category.Mode -eq 'RecycleBin') {
        foreach ($entry in $metadata) {
            try {
                $payload=Join-Path $entry.Root ('$R'+[IO.Path]::GetFileName($entry.Path).Substring(2))
                $null=Assert-TaC9CleanupPath $payload $entry.Root
                if (-not (Test-TaC9CleanupWorkspacePathMissing $payload)) {
                    $result.SkippedFiles++
                    if ($result.Details.Count -lt 10) { $result.Details+='Retained Recycle Bin metadata because its corresponding content remains.' }
                    continue
                }
                $path=Test-TaC9CleanupWorkspaceEntry $entry $Category $LogRoot
                [TaC9CleanupV1.FileAccess]::Delete($path,$entry.Identity,[long]$entry.Created,[long]$entry.Modified,[long]$entry.Length,$false)
                $result.DeletedFiles++; $result.DeletedBytes+=[long]$entry.Length
            } catch { $result.SkippedFiles++; if ($result.Details.Count -lt 10) { $result.Details+=('Retained Recycle Bin metadata because content absence or metadata deletion could not be verified: '+$_.Exception.Message) } }
        }
    }
    $result.Status=if ($result.SkippedFiles -gt 0) { 'WARN' } elseif ($result.DeletedFiles -gt 0 -or $result.DeletedDirectories -gt 0) { 'OK' } else { 'SKIP' }
    $retainedReasons=if ($Category.Age -gt 0) { 'recent, protected, changed, nonempty or locked' } else { 'protected, changed, nonempty or locked' }
    $result.Message='{0} files and {1} empty folders removed; {2} bytes measured; {3} {4} items retained.' -f $result.DeletedFiles,$result.DeletedDirectories,$result.DeletedBytes,$result.SkippedFiles,$retainedReasons
    if ($Saved.PSObject.Properties['limited'] -and [bool]$Saved.limited) {
        $result.Status='WARN'
        $result.Message+=' This was a partial scan; only the captured items were considered. Scan again for remaining items.'
    }
    return $result
}

function Invoke-TaC9CleanupWorkspaceComponents {
    param([string]$LogRoot,[scriptblock]$OnHeartbeat)
    $activity=Get-TaC9CleanupWorkspaceServicingActivity
    if ($activity.Busy -or -not $activity.Confirmed) { return (New-TaC9CleanupResult 'SKIP' $activity.Reason) }
    $known=Get-TaC9CleanupKnownFolders
    $exe=Assert-TaC9CleanupPath (Join-Path $known.System 'dism.exe') $known.System
    $store=Get-TaC9CleanupWorkspaceStore $LogRoot
    $log=Assert-TaC9CleanupPath (Join-Path $store ('component-cleanup-'+[guid]::NewGuid().ToString('N')+'.log')) $store
    $placeholder=[IO.File]::Open($log,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None); $placeholder.Dispose()
    $arguments='/Online /Cleanup-Image /StartComponentCleanup /NoRestart /LogPath:"'+$log+'"'
    $process=Start-Process -FilePath $exe -ArgumentList $arguments -WindowStyle Hidden -PassThru -ErrorAction Stop
    try {
        while (-not $process.WaitForExit(5000)) { if ($OnHeartbeat) { & $OnHeartbeat 'Windows component cleanup is still running. Servicing is allowed to finish safely.' | Out-Null } }
        if ($process.ExitCode -in @(0,3010)) {
            try { $null=Assert-TaC9CleanupPath $log $store; Remove-Item -LiteralPath $log -Force -ErrorAction Stop } catch {}
            return (New-TaC9CleanupResult 'OK' ('Windows component cleanup completed'+$(if ($process.ExitCode -eq 3010) { '; restart Windows when convenient.' } else { '.' })+' Windows does not report per-file recovered bytes.'))
        }
        return (New-TaC9CleanupResult 'FAIL' ('Windows component cleanup exited with code '+$process.ExitCode+'. See '+$log))
    } finally {
        $process.Dispose()
        foreach ($old in @(Get-ChildItem -LiteralPath $store -File -Filter 'component-cleanup-*.log' -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '^component-cleanup-[a-f0-9]{32}\.log$' } | Sort-Object LastWriteTimeUtc -Descending | Select-Object -Skip 10)) {
            try { $null=Assert-TaC9CleanupPath $old.FullName $store; Remove-Item -LiteralPath $old.FullName -Force -ErrorAction Stop } catch {}
        }
    }
}

function Invoke-TaC9CleanupWorkspaceCore {
    [CmdletBinding()]
    param([Parameter(Mandatory=$true)][string]$ScanId,[Parameter(Mandatory=$true)][string[]]$SelectedIds,[bool]$ConfirmRecycleBin=$false,[bool]$ConfirmShaderReset=$false,[bool]$ConfirmDeepCleanup=$false,[Parameter(Mandatory=$true)][string]$LogRoot,[scriptblock]$OnProgress,[object[]]$DeferredCategories=@())
    $manifest=Read-TaC9CleanupWorkspaceManifest $LogRoot $ScanId
    $catalog=@(Get-TaC9CleanupWorkspaceCatalog)
    $ids=@($SelectedIds | Select-Object -Unique)
    if ($ids.Count -eq 0 -or $ids.Count -ne $SelectedIds.Count) { throw 'Select one or more distinct cleanup categories.' }
    foreach ($id in $ids) {
        $category=@($catalog | Where-Object Id -CEQ $id); $saved=@($manifest.categories | Where-Object id -CEQ $id)
        if ($category.Count -ne 1 -or $saved.Count -ne 1 -or -not $saved[0].available) { throw ('Category is unavailable or was not part of this scan: '+$id) }
        if (($category[0].Confirm -eq 'recycle' -and -not $ConfirmRecycleBin) -or ($category[0].Confirm -eq 'shader' -and -not $ConfirmShaderReset) -or ($category[0].Confirm -eq 'deep' -and -not $ConfirmDeepCleanup)) { throw ('Confirm the selected '+$category[0].Label+' cleanup first.') }
        if ($category[0].Mode -eq 'RecycleBinNative') {
            if (Test-TaC9CleanupSystemAccount) { throw 'Recycle Bin cleanup requires an interactive user account.' }
            if (-not $saved[0].PSObject.Properties['recycleBinScope'] -or $saved[0].recycleBinScope -cne 'current-user-all-drives') { throw 'This scan did not authorize emptying the entire current-user Recycle Bin. Scan again and confirm the whole-bin cleanup.' }
        }
    }
    # Run the whole-bin action after every other selected category, regardless
    # of caller order, while preserving the order of all other actions.
    $ids=@($ids | Where-Object { $_ -cne 'recycle-bin' })+@($ids | Where-Object { $_ -ceq 'recycle-bin' })
    $null=Read-TaC9CleanupWorkspaceManifest $LogRoot $ScanId -Consume
    $results=[Collections.Generic.List[object]]::new(); $step=0
    foreach ($id in $ids) {
        $category=@($catalog | Where-Object Id -CEQ $id)[0]; $saved=@($manifest.categories | Where-Object id -CEQ $id)[0]; $step++
        $percent=[int](100*($step-1)/$ids.Count)
        if ($OnProgress) { & $OnProgress $percent ('Cleaning '+$category.Label) 'RUN' $step $ids.Count | Out-Null }
        try {
                switch ($category.Mode) {
                    'Files' { $result=Invoke-TaC9CleanupWorkspaceFiles $saved $category $LogRoot }
                    'RecycleBin' { $result=Invoke-TaC9CleanupWorkspaceFiles $saved $category $LogRoot }
                    'RecycleBinNative' { $result=Invoke-TaC9CleanupWorkspaceWholeRecycleBin $saved }
                    'Setup' { $result=Invoke-TaC9CleanupSetupFiles $saved }
                    'DeliveryOptimization' { $result=Invoke-TaC9CleanupWorkspaceDeliveryOptimization }
                    'ComponentCleanup' {
                        $heartbeat={ param($message) if ($OnProgress) { & $OnProgress $percent $message 'RUN' $step $ids.Count | Out-Null } }.GetNewClosure()
                        $result=Invoke-TaC9CleanupWorkspaceComponents $LogRoot $heartbeat
                    }
                    default { throw 'Unsupported cleanup category.' }
                }
        } catch { $result=New-TaC9CleanupResult 'FAIL' $_.Exception.Message }
        if ($result.Status -eq 'FAIL' -and $result.FailedFiles -eq 0) { $result.FailedFiles=1 }
        $row=[pscustomobject]@{ Id=$id; Label=$category.Label; Status=$result.Status; Message=$result.Message; DeletedFiles=$result.DeletedFiles; DeletedDirectories=$result.DeletedDirectories; DeletedBytes=$result.DeletedBytes; SkippedFiles=$result.SkippedFiles; FailedFiles=$result.FailedFiles; BytesMeasured=($category.Mode -in @('Files','RecycleBin','Setup')); Details=@($result.Details) }
        foreach ($name in @('RecycleBinScope','BeforeItemCount','RemainingItemCount','RemainingBytes','EmptyHResult','VerificationHResult')) { if ($result.PSObject.Properties[$name]) { $row | Add-Member -NotePropertyName $name -NotePropertyValue $result.$name } }
        $results.Add($row)
        if ($OnProgress) { & $OnProgress ([int](100*$step/$ids.Count)) ($category.Label+': '+$row.Message) $row.Status $step $ids.Count | Out-Null }
    }
    $failed=@($results.ToArray() | Where-Object Status -eq 'FAIL').Count -gt 0
    $notes=$DeferredCategories.Count -gt 0 -or @($results.ToArray() | Where-Object Status -in @('WARN','SKIP')).Count -gt 0
    $totals=@{ DeletedFiles=[long]0; DeletedDirectories=[long]0; DeletedBytes=[long]0; SkippedFiles=[long]0; FailedFiles=[long]0 }
    foreach ($row in $results) { foreach ($key in @($totals.Keys)) { $totals[$key]+=[long]$row.$key } }
    $message=if ($failed) { 'Cleanup finished with errors. Review the category results.' } elseif ($notes) { 'Cleanup finished with notes. Review the category results for skipped items or partial scans.' } else { 'Selected cleanup completed.' }
    if ($DeferredCategories.Count) { $message+=' Recommended categories skipped during the scan: '+($DeferredCategories.Label -join ', ')+'.' }
    $store=Get-TaC9CleanupWorkspaceStore $LogRoot
    $report=Join-Path $store ('cleanup-'+[datetime]::UtcNow.ToString('yyyyMMdd-HHmmss')+'-'+$ScanId+'.json')
    $resultObject=[pscustomobject]@{ Success=(-not $failed); Warning=$notes; Message=$message; ExitCode=$(if ($failed) { 1 } else { 0 }); Results=@($results.ToArray()); DeletedFiles=$totals.DeletedFiles; DeletedDirectories=$totals.DeletedDirectories; DeletedBytes=$totals.DeletedBytes; SkippedFiles=$totals.SkippedFiles; FailedFiles=$totals.FailedFiles; ReportPath=$report; CompletedUtc=[datetime]::UtcNow.ToString('o') }
    if ($DeferredCategories.Count) {
        $resultObject | Add-Member -NotePropertyName DeferredCategories -NotePropertyValue $DeferredCategories
        foreach ($entry in $DeferredCategories) { $resultObject.SkippedFiles+=[long]$entry.SkippedFiles }
    }
    $null=Assert-TaC9CleanupPath $report $store
    $reportBytes=[Text.Encoding]::UTF8.GetBytes(($resultObject | ConvertTo-Json -Depth 8))
    $reportStream=[IO.File]::Open($report,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
    try { $reportStream.Write($reportBytes,0,$reportBytes.Length) } finally { $reportStream.Dispose() }
    # Reports contain bounded summaries, not the full per-file scan. Retain the
    # twenty newest reports; failed native servicing has its own Windows log.
    foreach ($old in @(Get-ChildItem -LiteralPath $store -File -Filter 'cleanup-*.json' | Sort-Object LastWriteTimeUtc -Descending | Select-Object -Skip 20)) {
        if ($old.Name -match '^cleanup-\d{8}-\d{6}-[a-f0-9]{32}\.json$') { try { $null=Assert-TaC9CleanupPath $old.FullName $store; Remove-Item -LiteralPath $old.FullName -Force -ErrorAction Stop } catch {} }
    }
    return $resultObject
}

function Invoke-TaC9CleanupWorkspace {
    [CmdletBinding()]
    param([Parameter(Mandatory=$true)][string]$ScanId,[Parameter(Mandatory=$true)][string[]]$SelectedIds,[bool]$ConfirmRecycleBin=$false,[bool]$ConfirmShaderReset=$false,[bool]$ConfirmDeepCleanup=$false,[Parameter(Mandatory=$true)][string]$LogRoot,[scriptblock]$OnProgress,[object[]]$DeferredCategories=@())
    $mutex=$null; $held=$false
    try {
        # The gate is machine-wide because DISM/Delivery Optimization affect the
        # machine even when two signed-in users have independent scan manifests.
        $mutex=[Threading.Mutex]::new($false,'Global\TaC9.Cleanup.Workspace.v1')
        try { $held=$mutex.WaitOne(0) } catch [Threading.AbandonedMutexException] { $held=$true }
        if (-not $held) { throw 'Another cleanup is still running. Let it finish before cleaning another selection.' }
        return (Invoke-TaC9CleanupWorkspaceCore @PSBoundParameters)
    } finally {
        if ($mutex) { if ($held) { try { $mutex.ReleaseMutex() } catch {} }; $mutex.Dispose() }
    }
}

function Invoke-TaC9PersonalRecommendedCleanup {
    param([string]$LogRoot,[scriptblock]$OnProgress)
    $scan=Get-TaC9CleanupWorkspaceScan -LogRoot $LogRoot
    if ($scan.scanId -notmatch '^[a-f0-9]{32}$' -or -not @($scan.categories).Count) { throw 'The recommended cleanup scan did not return a verified inventory.' }
    $selected=@($scan.categories | Where-Object {
        $_.available -is [bool] -and $_.available -and $_.selectedByDefault -is [bool] -and $_.selectedByDefault -and
        (-not $_.confirmKind -or ($_.id -ceq 'recycle-bin' -and $_.confirmKind -ceq 'recycle'))
    } | ForEach-Object { [string]$_.id })
    # An unavailable category falls out of the UI selection. Distinguish zero
    # eligible files from a partial/blocked scan, including with no work to run.
    $deferred=@(foreach ($row in $scan.categories) {
        if (!$row.recommended -or $row.available) { continue }
        if ($row.availabilityState -in @('limited','busy','unsupported') -or [long]$row.skippedFiles -gt 0 -or @($row.notes | Where-Object { $_ }).Count -gt 0) {
            [pscustomobject]@{ Id=$row.id; Label=$row.label; Reason=$row.reason; SkippedFiles=[long]$row.skippedFiles }
        }
    })
    if (-not $selected.Count) {
        $message='Recommended Cleanup: no eligible recommended items in this scan.'
        if ($deferred.Count) { $message+=' Recommended categories skipped during the scan: '+($deferred.Label -join ', ')+'.' }
        $skipped=($deferred | Measure-Object -Property SkippedFiles -Sum).Sum
        return [pscustomobject]@{ Success=$true; ExitCode=0; Warning=($deferred.Count -gt 0); Message=$message; DeletedBytes=[long]0; DeletedFiles=[long]0; SkippedFiles=[long]$skipped; DeferredCategories=$deferred; Results=@() }
    }
    # The native engine validates and atomically consumes this scan; it empties
    # the current user's entire Recycle Bin last, including newly recycled items.
    $result=Invoke-TaC9CleanupWorkspace -ScanId $scan.scanId -SelectedIds $selected -ConfirmRecycleBin ($selected -ccontains 'recycle-bin') -LogRoot $LogRoot -OnProgress $OnProgress -DeferredCategories $deferred
    $result.Message=('Recommended Cleanup: {0:N0} bytes removed where measured. {1}' -f $result.DeletedBytes,$result.Message)
    return $result
}

function Open-TaC9CleanupWorkspaceFolder {
    [CmdletBinding()]
    param([Parameter(Mandatory=$true)][string]$ScanId,[Parameter(Mandatory=$true)][string]$CategoryId,[Parameter(Mandatory=$true)][string]$LogRoot)
    $manifest=Read-TaC9CleanupWorkspaceManifest $LogRoot $ScanId
    $saved=@($manifest.categories | Where-Object id -CEQ $CategoryId)
    $category=@(Get-TaC9CleanupWorkspaceCatalog | Where-Object Id -CEQ $CategoryId)
    if ($saved.Count -ne 1 -or $category.Count -ne 1) { throw 'Scan this category before opening its folder.' }
    $paths=[Collections.Generic.List[string]]::new()
    foreach ($target in $category[0].Targets) {
        if ($target.Path -in @($saved[0].paths) -and (Test-Path -LiteralPath $target.Path -PathType Container)) {
            $path=Assert-TaC9CleanupPath $target.Path $target.Base
            if ($path.Contains('"')) { throw 'The folder name is not supported.' }
            $paths.Add($path)
        }
    }
    if ($paths.Count -eq 0) { throw 'This category has no available filesystem folder to open.' }
    # Opening a folder is a direct user action. One visible Explorer window avoids
    # flooding the desktop for browsers with many profiles; all paths stay in UI.
    $known=Get-TaC9CleanupKnownFolders
    $explorer=Assert-TaC9CleanupPath (Join-Path $known.Windows 'explorer.exe') $known.Windows
    Start-Process -FilePath $explorer -ArgumentList ('"'+$paths[0]+'"') -ErrorAction Stop | Out-Null
    return [pscustomobject]@{ Success=$true; Message=('Opened '+$paths[0]); paths=@($paths.ToArray()) }
}

# VALORANT Checker & Repair. Definitions only; dot-sourcing never changes Windows.
# Windows state is not proof that Riot has accepted a PC or that a game has launched.

function Get-TaC9VcRegistryDefinitions {
    $dg='HKLM:\SYSTEM\CurrentControlSet\Control\DeviceGuard'
    $hv="$dg\Scenarios\HypervisorEnforcedCodeIntegrity"
    @(
        @{Id='vbs';Path=$dg;Name='EnableVirtualizationBasedSecurity';Desired=1}
        @{Id='platformSecurity';Path=$dg;Name='RequirePlatformSecurityFeatures';Desired=1}
        @{Id='hvci';Path=$hv;Name='Enabled';Desired=1}
        @{Id='bootSafeguard';Path=$hv;Name='WasEnabledBy';Desired=1}
        @{Id='enabledBootId';Path=$hv;Name='EnabledBootId';Desired=$null}
        @{Id='vbsLock';Path=$dg;Name='Locked';Desired=$null}
        @{Id='hvciLock';Path=$hv;Name='Locked';Desired=$null}
        @{Id='mandatory';Path=$dg;Name='Mandatory';Desired=$null}
        @{Id='bootId';Path='HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Memory Management\PrefetchParameters';Name='BootId';Desired=$null}
        @{Id='policyVbs';Path='HKLM:\SOFTWARE\Policies\Microsoft\Windows\DeviceGuard';Name='EnableVirtualizationBasedSecurity';Desired=$null}
        @{Id='policyHvci';Path='HKLM:\SOFTWARE\Policies\Microsoft\Windows\DeviceGuard';Name='HypervisorEnforcedCodeIntegrity';Desired=$null}
        @{Id='policyPlatform';Path='HKLM:\SOFTWARE\Policies\Microsoft\Windows\DeviceGuard';Name='RequirePlatformSecurityFeatures';Desired=$null}
        @{Id='mdmVbs';Path='HKLM:\SOFTWARE\Microsoft\PolicyManager\current\device\VirtualizationBasedTechnology';Name='EnableVirtualizationBasedSecurity';Desired=$null}
        @{Id='mdmHvci';Path='HKLM:\SOFTWARE\Microsoft\PolicyManager\current\device\VirtualizationBasedTechnology';Name='HypervisorEnforcedCodeIntegrity';Desired=$null}
    ) | ForEach-Object { [pscustomobject]$_ }
}

function New-TaC9VcRawState {
    $registry=@{}; foreach($definition in Get-TaC9VcRegistryDefinitions){$registry[$definition.Id]=[pscustomobject]@{Known=$false;Exists=$false;Kind='';Value=$null}}
    $services=@{};foreach($name in @('HvHost','vgc','vgk')){$services[$name]=[pscustomobject]@{Known=$false;Exists=$false;Start=-1;Running=$false}}
    $elements=@{};foreach($name in @('hypervisorlaunchtype','testsigning','nointegritychecks')){$elements[$name]=[pscustomobject]@{Exists=$false;Value=$null}}
    [pscustomobject]@{
        Platform=[pscustomobject]@{Known=$false;Client=$false;Build=0;Version='Unknown';Architecture='';BootTime=$null}
        Firmware=[pscustomobject]@{Known=$false;Uefi=$false;SecureBootKnown=$false;SecureBoot=$false}
        Tpm=[pscustomobject]@{Known=$false;Present=$false;Enabled=$false;Ready=$false;Version2=$false}
        Cpu=[pscustomobject]@{Known=$false;VirtualizationFirmware=$false;Slat=$false}
        DeviceGuard=[pscustomobject]@{Known=$false;VbsStatus=-1;Available=@();Configured=@();Running=@()}
        Compatibility=[pscustomobject]@{Known=$false;ConflictCount=0;Detail='Driver compatibility evidence could not be read.'}
        Components=[pscustomobject]@{Known=$false;Present=$false;Missing=@()}
        Boot=[pscustomobject]@{Known=$false;Identifier='';Elements=$elements}
        BitLocker=[pscustomobject]@{Known=$false;ProtectionOn=$true}
        Pending=[pscustomobject]@{Known=$false;Required=$false}
        Services=$services; Registry=$registry;Errors=@()
    }
}

function Get-TaC9VcRegistry {
    param([Parameter(Mandatory=$true)][string]$Path,[Parameter(Mandatory=$true)][string]$Name)
    $key=$null
    try {
        if(-not (Test-Path -LiteralPath $Path -ErrorAction Stop)){return [pscustomobject]@{Known=$true;Exists=$false;Kind='';Value=$null}}
        $key=Get-Item -LiteralPath $Path -ErrorAction Stop
        if($key.GetValueNames() -notcontains $Name){return [pscustomobject]@{Known=$true;Exists=$false;Kind='';Value=$null}}
        [pscustomobject]@{Known=$true;Exists=$true;Kind=[string]$key.GetValueKind($Name);Value=$key.GetValue($Name,$null,[Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)}
    } finally {if($key -is [System.IDisposable]){$key.Dispose()}}
}

function Set-TaC9VcRegistry {
    param([string]$Path,[string]$Name,$State)
    if(-not $State.Known){throw 'Cannot write an unknown registry state.'}
    if($State.Exists){
        if(-not(Test-Path -LiteralPath $Path)){New-Item -Path $Path -Force -ErrorAction Stop|Out-Null}
        $value=$State.Value
        switch([string]$State.Kind){
            'DWord' {$value=[int]$value}
            'QWord' {$value=[long]$value}
            'Binary' {$value=[byte[]]$value}
            'MultiString' {$value=[string[]]$value}
            'String' {$value=[string]$value}
            'ExpandString' {$value=[string]$value}
            default {throw 'Unsupported registry value kind.'}
        }
        New-ItemProperty -LiteralPath $Path -Name $Name -PropertyType $State.Kind -Value $value -Force -ErrorAction Stop|Out-Null
    } elseif(Test-Path -LiteralPath $Path){Remove-ItemProperty -LiteralPath $Path -Name $Name -ErrorAction SilentlyContinue}
    if(-not(Test-TaC9VcStateEqual (Get-TaC9VcRegistry $Path $Name) $State)){throw "Registry verification failed for $Name."}
}

function Test-TaC9VcStateEqual {
    param($Left,$Right)
    if([bool]$Left.Exists -ne [bool]$Right.Exists){return $false}
    if(-not $Left.Exists){return $true}
    ([string]$Left.Kind -eq [string]$Right.Kind) -and (($Left.Value|ConvertTo-Json -Compress -Depth 6) -ceq ($Right.Value|ConvertTo-Json -Compress -Depth 6))
}

function Invoke-TaC9VcProcess {
    param([string]$FilePath,[string]$Arguments,[ValidateRange(1,120)][int]$TimeoutSeconds=25)
    $start=New-Object System.Diagnostics.ProcessStartInfo
    $start.FileName=$FilePath;$start.Arguments=$Arguments;$start.UseShellExecute=$false;$start.CreateNoWindow=$true
    $start.RedirectStandardOutput=$true;$start.RedirectStandardError=$true
    $process=New-Object System.Diagnostics.Process;$process.StartInfo=$start
    try {
        if(-not $process.Start()){throw 'The Windows check could not start.'}
        $out=$process.StandardOutput.ReadToEndAsync();$err=$process.StandardError.ReadToEndAsync()
        if(-not $process.WaitForExit($TimeoutSeconds*1000)){try{$process.Kill()}catch{};throw "Windows check exceeded $TimeoutSeconds seconds."}
        if(-not $out.Wait(2000) -or -not $err.Wait(2000)){throw 'Windows check output did not finish.'}
        [pscustomobject]@{ExitCode=$process.ExitCode;Output=[string]$out.Result;Error=[string]$err.Result}
    }finally{$process.Dispose()}
}

function Invoke-TaC9VcReadScript {
    param([string]$Script,[int]$TimeoutSeconds=25)
    $encoded=[Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes("`$ErrorActionPreference='Stop'; "+$Script))
    $result=Invoke-TaC9VcProcess (Join-Path $env:WINDIR 'System32\WindowsPowerShell\v1.0\powershell.exe') "-NoProfile -NonInteractive -EncodedCommand $encoded" $TimeoutSeconds
    if($result.ExitCode -ne 0){throw 'Windows could not complete this read-only check.'}
    $result.Output|ConvertFrom-Json -ErrorAction Stop
}

function Get-TaC9VcBoot {
    # Structured WMI data avoids localized BCDEdit labels and distinguishes absent values.
    Invoke-TaC9VcReadScript @'
$storeResult=([wmiclass]'root\WMI:BcdStore').OpenStore('')
if(-not $storeResult.ReturnValue){throw 'Cannot open BCD store.'}
$store=[wmi]'root\WMI:BcdStore.FilePath=""'
$objectResult=$store.OpenObject('{fa926493-6f1c-4193-a414-58f0b2456d1e}')
if(-not $objectResult.ReturnValue){throw 'Cannot open current boot entry.'}
$object=[wmi]('root\WMI:BcdObject.Id="'+$objectResult.Object.Id+'",StoreFilePath=""')
$all=$object.EnumerateElements()
if(-not $all.ReturnValue){throw 'Cannot enumerate current boot entry.'}
$values=@{}
foreach($pair in @(@('hypervisorlaunchtype',[uint32]0x250000F0),@('testsigning',[uint32]0x16000049),@('nointegritychecks',[uint32]0x16000048))){
  $element=@($all.Elements|Where-Object {[uint32]$_.Type -eq $pair[1]})
  if($element.Count -gt 1){throw 'Ambiguous boot element.'}
  $value=$null
  if($element.Count -eq 1){if($pair[0] -eq 'hypervisorlaunchtype'){$value=[int]$element[0].Integer}else{$value=[bool]$element[0].Boolean}}
  $values[$pair[0]]=@{Exists=($element.Count -eq 1);Value=$value}
}
@{Known=$true;Identifier=[string]$object.Id;Elements=$values}|ConvertTo-Json -Depth 8 -Compress
'@
}

function Set-TaC9VcBoot {
    param([string]$Name,$State,[string]$Identifier)
    if($Name -notin @('hypervisorlaunchtype','testsigning','nointegritychecks')){throw 'Boot setting is outside the checker scope.'}
    if($Identifier -notmatch '^\{[0-9a-fA-F-]{36}\}$'){throw 'Invalid boot identifier.'}
    $current=Get-TaC9VcBoot
    if(-not $current.Known -or $current.Identifier -ne $Identifier){throw 'The current Windows boot entry changed. No boot setting was written.'}
    if(-not $State.Exists){$arguments="/deletevalue $Identifier $Name"}else{
        $value=if($Name -eq 'hypervisorlaunchtype'){if([int]$State.Value -eq 1){'Auto'}elseif([int]$State.Value -eq 0){'Off'}else{throw 'Invalid hypervisor setting.'}}else{if([bool]$State.Value){'On'}else{'Off'}}
        $arguments="/set $Identifier $Name $value"
    }
    $before=$current.Elements.$Name
    if(-not $State.Exists -and -not $before.Exists){return}
    $result=Invoke-TaC9VcProcess (Join-Path $env:WINDIR 'System32\bcdedit.exe') $arguments 25
    if($result.ExitCode -ne 0){throw "Windows did not accept the $Name boot setting."}
    $after=(Get-TaC9VcBoot).Elements.$Name
    if([bool]$after.Exists -ne [bool]$State.Exists -or ($State.Exists -and $after.Value -ne $State.Value)){throw "Boot verification failed for $Name."}
}

function Get-TaC9VcService {
    param([string]$Name)
    if($Name -notin @('HvHost','vgc','vgk')){throw 'Unknown service.'}
    $start=Get-TaC9VcRegistry "HKLM:\SYSTEM\CurrentControlSet\Services\$Name" 'Start'
    if(-not $start.Exists){return [pscustomobject]@{Known=$true;Exists=$false;Start=-1;Running=$false}}
    if($start.Kind -ne 'DWord'){throw 'Service startup value is not a DWORD.'}
    if($Name -eq 'vgk'){
        $service=Get-CimInstance Win32_SystemDriver -Filter "Name='vgk'" -OperationTimeoutSec 10 -ErrorAction Stop
        if(-not $service){throw 'Vanguard driver registration could not be verified.'}
        $running=($service.State -eq 'Running')
    }else{$service=Get-Service -Name $Name -ErrorAction Stop;$running=($service.Status -eq 'Running')}
    [pscustomobject]@{Known=$true;Exists=$true;Start=[int]$start.Value;Running=$running}
}

function Set-TaC9VcService {
    param([string]$Name,[int]$Start)
    if($Name -notin @('HvHost','vgc') -or $Start -notin @(2,3,4)){throw 'Service change is outside the checker scope.'}
    $current=Get-TaC9VcService $Name
    if(-not $current.Known -or -not $current.Exists){throw "Installed service $Name could not be verified."}
    $mode=@{2='auto';3='demand';4='disabled'}[$Start]
    $result=Invoke-TaC9VcProcess (Join-Path $env:WINDIR 'System32\sc.exe') "config $Name start= $mode" 20
    if($result.ExitCode -ne 0 -or (Get-TaC9VcService $Name).Start -ne $Start){throw "Startup verification failed for $Name."}
    # Do not force-start or stop Vanguard: the optional on-demand mode owns its lifecycle.
}

function Get-TaC9VcRawState {
    $raw=New-TaC9VcRawState;$errors=New-Object System.Collections.Generic.List[string]
    try{
        $os=Get-CimInstance Win32_OperatingSystem -OperationTimeoutSec 10 -ErrorAction Stop
        $architecture=if($env:PROCESSOR_ARCHITEW6432){$env:PROCESSOR_ARCHITEW6432}else{$env:PROCESSOR_ARCHITECTURE}
        $raw.Platform=[pscustomobject]@{Known=$true;Client=([int]$os.ProductType -eq 1);Build=[int]$os.BuildNumber;Version=[string]$os.Caption;Architecture=[string]$architecture;BootTime=$os.LastBootUpTime}
    }catch{$errors.Add('Windows version could not be read.')}
    try{
        $firmware=Invoke-TaC9VcReadScript @'
Add-Type -TypeDefinition 'using System.Runtime.InteropServices; public static class TaC9VcFirmware { [DllImport("kernel32.dll", SetLastError=true)] public static extern bool GetFirmwareType(out uint type); }'
[uint32]$type=0
if(-not [TaC9VcFirmware]::GetFirmwareType([ref]$type)){throw 'Firmware query failed.'}
$secure=$false;$secureKnown=$false
if($type -eq 2){try{$secure=[bool](Confirm-SecureBootUEFI -ErrorAction Stop);$secureKnown=$true}catch{}}
@{Known=$true;Uefi=($type -eq 2);SecureBootKnown=($secureKnown -or $type -eq 1);SecureBoot=$secure}|ConvertTo-Json -Compress
'@
        $raw.Firmware=$firmware
    }catch{$errors.Add('Firmware state could not be read.')}
    try{
        $raw.Tpm=Invoke-TaC9VcReadScript @'
$t=Get-Tpm -ErrorAction Stop
if(-not $t.TpmPresent){@{Known=$true;Present=$false;Enabled=$false;Ready=$false;Version2=$false}|ConvertTo-Json -Compress;exit 0}
$w=Get-CimInstance -Namespace root\CIMV2\Security\MicrosoftTpm -ClassName Win32_Tpm -OperationTimeoutSec 10 -ErrorAction Stop
@{Known=$true;Present=[bool]$t.TpmPresent;Enabled=[bool]$t.TpmEnabled;Ready=[bool]$t.TpmReady;Version2=([string]$w.SpecVersion -match '(^|[,\s])2\.0([,\s]|$)')}|ConvertTo-Json -Compress
'@
    }catch{$errors.Add('TPM state could not be read.')}
    try{
        $cpus=@(Get-CimInstance Win32_Processor -OperationTimeoutSec 10 -ErrorAction Stop)
        if($cpus.Count -eq 0 -or @($cpus|Where-Object {$null -eq $_.VirtualizationFirmwareEnabled -or $null -eq $_.SecondLevelAddressTranslationExtensions}).Count){throw 'Incomplete CPU information.'}
        $raw.Cpu=[pscustomobject]@{Known=$true;VirtualizationFirmware=(@($cpus|Where-Object {-not $_.VirtualizationFirmwareEnabled}).Count -eq 0);Slat=(@($cpus|Where-Object {-not $_.SecondLevelAddressTranslationExtensions}).Count -eq 0)}
    }catch{$errors.Add('CPU virtualization state could not be read.')}
    try{
        $dg=Get-CimInstance -Namespace root\Microsoft\Windows\DeviceGuard -ClassName Win32_DeviceGuard -OperationTimeoutSec 10 -ErrorAction Stop|Select-Object -First 1
        if($null -eq $dg.VirtualizationBasedSecurityStatus){throw 'Device Guard returned incomplete information.'}
        $raw.DeviceGuard=[pscustomobject]@{Known=$true;VbsStatus=[int]$dg.VirtualizationBasedSecurityStatus;Available=@($dg.AvailableSecurityProperties);Configured=@($dg.SecurityServicesConfigured);Running=@($dg.SecurityServicesRunning)}
    }catch{$errors.Add('Windows security components could not report their running state.')}
    try{
        $raw.Compatibility=Invoke-TaC9VcReadScript @'
$boot=(Get-CimInstance Win32_OperatingSystem -OperationTimeoutSec 10 -ErrorAction Stop).LastBootUpTime
$log=Get-WinEvent -ListLog 'Microsoft-Windows-CodeIntegrity/Operational' -ErrorAction Stop
if(-not $log.IsEnabled){@{Known=$false;ConflictCount=0;Detail='The Windows Code Integrity Operational log is disabled, so driver evidence cannot be verified. Review Memory Integrity in Windows Security.'}|ConvertTo-Json -Compress;exit 0}
$events=@()
try{$events=@(Get-WinEvent -FilterHashtable @{LogName='Microsoft-Windows-CodeIntegrity/Operational';Id=3087;StartTime=$boot} -MaxEvents 30 -ErrorAction Stop)}catch{if($_.FullyQualifiedErrorId -notmatch 'NoMatchingEventsFound'){throw}}
@{Known=$true;ConflictCount=$events.Count;Detail='Current-boot Code Integrity events checked. This is not a complete compatibility certification for every driver.'}|ConvertTo-Json -Compress
'@
    }catch{$errors.Add('Driver compatibility evidence could not be checked.')}
    try{
        $missing=@();foreach($file in @('System32\securekernel.exe','System32\skci.dll')){if(-not(Test-Path -LiteralPath (Join-Path $env:WINDIR $file) -PathType Leaf -ErrorAction Stop)){$missing+=$file}}
        $raw.Components=[pscustomobject]@{Known=$true;Present=($missing.Count -eq 0);Missing=$missing}
    }catch{$errors.Add('Windows security component files could not be checked.')}
    try{$raw.Boot=Get-TaC9VcBoot}catch{$errors.Add('Current boot settings could not be read.')}
    try{
        $raw.BitLocker=Invoke-TaC9VcReadScript @'
$v=Get-CimInstance -Namespace root\CIMV2\Security\MicrosoftVolumeEncryption -ClassName Win32_EncryptableVolume -Filter ("DriveLetter='"+$env:SystemDrive+"'") -OperationTimeoutSec 10 -ErrorAction Stop
if(-not $v){throw 'Encryption protection status is unknown.'}
$s=Invoke-CimMethod -InputObject $v -MethodName GetProtectionStatus -OperationTimeoutSec 10 -ErrorAction Stop
if($s.ReturnValue -ne 0 -or $s.ProtectionStatus -notin @(0,1)){throw 'Encryption protection status is unknown.'}
@{Known=$true;ProtectionOn=($s.ProtectionStatus -eq 1)}|ConvertTo-Json -Compress
'@
    }catch{$errors.Add('Drive encryption protection could not be confirmed; boot changes will be skipped.')}
    try{
        $pending=(Test-Path -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending' -ErrorAction Stop) -or (Test-Path -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired' -ErrorAction Stop)
        $rename=Get-TaC9VcRegistry 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager' 'PendingFileRenameOperations'
        $raw.Pending=[pscustomobject]@{Known=$true;Required=($pending -or ($rename.Exists -and @($rename.Value).Count -gt 0))}
    }catch{$errors.Add('Pending restart state could not be read.')}
    foreach($name in @('HvHost','vgc','vgk')){try{$raw.Services[$name]=Get-TaC9VcService $name}catch{$errors.Add("Service $name could not be checked.")}}
    foreach($definition in Get-TaC9VcRegistryDefinitions){try{$raw.Registry[$definition.Id]=Get-TaC9VcRegistry $definition.Path $definition.Name}catch{$errors.Add("Security setting $($definition.Id) could not be read.")}}
    $raw.Errors=@($errors.ToArray());$raw
}

function Get-TaC9VcRepairPlan {
    param([Parameter(Mandatory=$true)]$RawState)
    $r=$RawState;$ops=New-Object System.Collections.Generic.List[object];$blocked=New-Object System.Collections.Generic.List[string]
    $supported=$r.Platform.Known -and $r.Platform.Client -and [int]$r.Platform.Build -ge 19045 -and $r.Platform.Architecture -match '^(AMD64|x64|64-bit)$'
    if(-not $supported){$blocked.Add('Windows 10 22H2 or newer on an x64 client installation must be confirmed. Follow the exact Windows version required by your Vanguard restriction.')}
    if(-not $r.Pending.Known){$blocked.Add('Pending restart state is unknown. Repair is paused until Windows can report it.')}
    if($r.Pending.Required){$blocked.Add('Restart Windows before applying another security repair.')}
    $base=$supported -and $r.Pending.Known -and -not $r.Pending.Required
    $vbsRunning=$r.DeviceGuard.Known -and [int]$r.DeviceGuard.VbsStatus -eq 2
    $hvciRunning=$r.DeviceGuard.Known -and @($r.DeviceGuard.Running) -contains 2
    $virtualization=$vbsRunning -or ($r.Cpu.Known -and $r.Cpu.VirtualizationFirmware -and $r.Cpu.Slat)
    $firmware=$r.Firmware.Known -and $r.Firmware.Uefi -and $r.Firmware.SecureBootKnown -and $r.Firmware.SecureBoot
    $policyOkay=$true
    foreach($id in @('policyVbs','policyHvci','policyPlatform','mdmVbs','mdmHvci','vbsLock','hvciLock','mandatory')){
        $state=$r.Registry.$id
        if(-not $state.Known){$policyOkay=$false;continue}
        if($state.Exists -and $state.Kind -ne 'DWord'){$policyOkay=$false;continue}
        if($id -in @('policyVbs','mdmVbs') -and $state.Exists -and [int]$state.Value -ne 1){$policyOkay=$false}
        if($id -in @('policyHvci','mdmHvci') -and $state.Exists -and [int]$state.Value -ne 2){$policyOkay=$false}
        if($id -eq 'policyPlatform' -and $state.Exists -and [int]$state.Value -notin @(1,3)){$policyOkay=$false}
        if($id -in @('vbsLock','hvciLock','mandatory') -and $state.Exists -and [int]$state.Value -ne 0){$policyOkay=$false}
    }
    if(-not $policyOkay){$blocked.Add('A security policy, UEFI lock, mandatory setting, or unreadable policy needs administrator review. Existing policy and lock settings will not be replaced.')}
    $security=$base -and $virtualization -and $firmware -and $r.DeviceGuard.Known -and $r.Components.Known -and $r.Components.Present -and $policyOkay
    if(-not $virtualization){$blocked.Add('Enable CPU virtualization in firmware, or resolve the unknown virtualization check first.')}
    if(-not $firmware){$blocked.Add('UEFI and enabled Secure Boot must be confirmed before enabling VBS or Memory Integrity.')}
    if(-not $r.Components.Known -or -not $r.Components.Present -or -not $r.DeviceGuard.Known){$blocked.Add('Windows security components could not be confirmed. Use the Suite DISM/SFC repair tools, then check again. A stripped Windows image may require a supported Windows repair installation.')}
    $compat=$hvciRunning -or ($r.Compatibility.Known -and [int]$r.Compatibility.ConflictCount -eq 0)
    if(-not $compat){$blocked.Add('Memory Integrity needs driver review in Windows Security. Update incompatible drivers; the checker will not remove or bypass them.')}
    $firstHvci=(-not $hvciRunning) -and (-not $r.Registry.hvci.Exists -or $r.Registry.hvci.Value -ne 1)
    $bootId=$r.Registry.bootId
    $safeguard=($bootId.Known -and $bootId.Exists -and $bootId.Kind -eq 'DWord' -and [long]$bootId.Value -ge 0)
    if($firstHvci -and -not $safeguard){$blocked.Add('Windows boot recovery safeguard could not be prepared. Enable Memory Integrity through Windows Security instead.')}
    # Enable the related settings as a single supported group; do not arm VBS around a known driver conflict.
    $enable=$security -and $compat -and (-not $firstHvci -or $safeguard)
    $targets=@('vbs','platformSecurity','hvci')
    if($firstHvci){$targets=@('bootSafeguard','enabledBootId')+$targets}
    foreach($id in $targets){
        $state=$r.Registry.$id
        if(-not $state.Known -or ($state.Exists -and $state.Kind -ne 'DWord')){$enable=$false;$blocked.Add("The security group needs a readable DWORD or absent value for $id.");continue}
        if($id -eq 'platformSecurity' -and $state.Exists -and [int]$state.Value -notin @(0,1,3)){$enable=$false;$blocked.Add('An unrecognized platform security requirement must be reviewed instead of replaced.')}
        if($id -in @('vbs','hvci') -and $state.Exists -and [int]$state.Value -notin @(0,1)){$enable=$false;$blocked.Add("The existing $id setting requires manual review.")}
    }
    if(($r.Registry.platformSecurity.Exists -and $r.Registry.platformSecurity.Value -eq 3) -or ($r.Registry.policyPlatform.Exists -and $r.Registry.policyPlatform.Value -eq 3)){
        if(-not $vbsRunning -and @($r.DeviceGuard.Available) -notcontains 3){$enable=$false;$blocked.Add('The existing stronger security requirement needs DMA protection, which Windows did not confirm. It will not be weakened.')}
    }
    if($enable){
        foreach($id in $targets){
            $definition=Get-TaC9VcRegistryDefinitions|Where-Object {$_.Id -eq $id}|Select-Object -First 1
            $before=$r.Registry.$id
            if(-not $before.Known -or ($before.Exists -and $before.Kind -ne 'DWord')){$blocked.Add("Security setting $id has an unknown or unexpected type.");continue}
            $desired=if($id -eq 'enabledBootId'){[int]$bootId.Value}else{[int]$definition.Desired}
            if($id -eq 'platformSecurity' -and $before.Exists -and [int]$before.Value -eq 3){continue}
            if($before.Exists -and [int]$before.Value -eq $desired){continue}
            $ops.Add([pscustomobject]@{Id=$id;Type='Registry';Target=$id;Desired=[pscustomobject]@{Known=$true;Exists=$true;Kind='DWord';Value=$desired};Before=$before;Label="Windows security: $id"})
        }
    }
    $bootOkay=$base -and $r.Boot.Known -and $r.BitLocker.Known -and -not $r.BitLocker.ProtectionOn
    foreach($name in @('hypervisorlaunchtype','testsigning','nointegritychecks')){
        $before=$r.Boot.Elements.$name
        $needs=if($name -eq 'hypervisorlaunchtype'){($before.Exists -and [int]$before.Value -eq 0) -or (-not $before.Exists -and -not $vbsRunning)}else{$before.Exists -and [bool]$before.Value}
        if(-not $needs){continue}
        if(-not $bootOkay){$blocked.Add("Boot setting $name needs review. Encryption protection and the current boot entry must be verified; this tool never suspends BitLocker.");continue}
        if($name -eq 'hypervisorlaunchtype' -and -not $enable){continue}
        $desired=if($name -eq 'hypervisorlaunchtype'){1}else{$false}
        $ops.Add([pscustomobject]@{Id="boot-$name";Type='Boot';Target=$name;Desired=[pscustomobject]@{Exists=$true;Value=$desired};Before=$before;Label="Boot security: $name"})
    }
    if($base){foreach($name in @('HvHost','vgc')){
        $service=$r.Services.$name
        if($service.Known -and $service.Exists -and [int]$service.Start -eq 4){
            if($name -eq 'HvHost' -and -not $enable){continue}
            $ops.Add([pscustomobject]@{Id="service-$name";Type='Service';Target=$name;Desired=3;Before=$service;Label="Allow installed service $name to start when needed"})
        }
    }}
    [pscustomobject]@{ops=@($ops.ToArray());blocked=@($blocked.ToArray()|Select-Object -Unique);securityEligible=$enable;policyOkay=$policyOkay;virtualizationConfirmed=$virtualization}
}

function New-TaC9VcRow {
    param([string]$Id,[string]$Label,[string]$Status,[string]$Value,[string]$Detail,[bool]$Fixable=$false,[string]$Category='Windows security')
    [pscustomobject]@{id=$Id;label=$Label;status=$Status;value=$Value;detail=$Detail;fixable=$Fixable;category=$Category;stateLabel='Could not verify';nextStep='Run Check PC again as administrator and review the check details.'}
}

function Set-TaC9VcChecklistGuidance {
    # Presentation only. Existing statuses, fixability, repair eligibility and reported evidence are unchanged.
    param($Report,$RawState,[ValidateSet('','SavedRestart','Backup')][string]$RepairBlockedBy='')
    $r=$RawState
    foreach($row in $Report.rows){
        $state='Could not verify';$step='Run Recheck PC again as administrator and review this check in Windows Security.'
        switch([string]$row.id){
            'windows' {
                if($row.status -eq 'Pass'){$state='Version baseline met';$step='No Windows version change is indicated by this check. If Vanguard names a newer required build, install that version through Windows Update.'}
                elseif($row.status -eq 'Unknown'){$step='Open Settings > System > About to confirm the Windows version, then run Recheck PC again as administrator.'}
                elseif($row.status -eq 'Unsupported'){$state='Unsupported Windows installation';$step='Use a supported x64 Windows client installation. Match the Windows version required by Riot; server and ARM installations do not pass this check.'}
                else{$state='Windows update needed';$step='Open Settings > Windows Update and install a supported Windows version. Follow the exact build requested by the Vanguard error, then run Recheck PC again.'}
            }
            'firmware' {
                if(-not $r.Firmware.Known){$step='Open System Information (msinfo32) and check BIOS Mode and Secure Boot State. Run Recheck PC again as administrator if these values are available.'}
                elseif(-not $r.Firmware.Uefi){$state='UEFI boot not enabled';$step='Follow the PC manufacturer instructions to prepare Windows for UEFI boot and Secure Boot. Do not simply change Legacy/CSM boot mode without checking the disk setup.'}
                elseif(-not $r.Firmware.SecureBootKnown){$step='Open System Information (msinfo32) and check Secure Boot State. If it is unavailable, review the manufacturer UEFI instructions before changing firmware settings.'}
                elseif(-not $r.Firmware.SecureBoot){$state='Secure Boot not enabled';$step='Open the manufacturer UEFI/BIOS setup, enable Secure Boot using its documented procedure, save and restart, then run Recheck PC again.'}
                else{$state='Secure Boot enabled';$step='No action needed for this check. Windows reports UEFI boot and Secure Boot enabled.'}
            }
            'tpm' {
                if(-not $r.Tpm.Known){$step='Open Windows Security > Device security > Security processor details, or run tpm.msc, to check TPM status. Then run Recheck PC again as administrator.'}
                elseif(-not $r.Tpm.Present){$state='TPM not detected';$step='Check the manufacturer BIOS instructions for Intel PTT, AMD fTPM or TPM support. Enable the supported TPM 2.0 option, restart, then run Recheck PC again.'}
                elseif(-not $r.Tpm.Version2){$state='TPM 2.0 not confirmed';$step='Run tpm.msc and check Specification Version. Ask the PC manufacturer about TPM 2.0 support or a supported firmware update; do not clear the TPM.'}
                elseif(-not $r.Tpm.Enabled){$state='TPM 2.0 not enabled';$step='Enable TPM, Intel PTT or AMD fTPM in the manufacturer BIOS setup, restart, then run Recheck PC again. Do not clear TPM security keys.'}
                elseif(-not $r.Tpm.Ready){$state='TPM enabled; not ready';$step='Open Windows Security > Device security > Security processor details and follow its status guidance. Use manufacturer or Microsoft support if provisioning remains incomplete; do not clear the TPM.'}
                else{$state='TPM 2.0 ready';$step='No action needed for this check. TPM 2.0 is present, enabled and ready.'}
            }
            'virtualization' {
                if($row.status -eq 'Pass'){$state='Virtualization enabled';$step='No action needed for this check. Firmware virtualization or running VBS provides the required evidence.'}
                elseif(-not $r.Cpu.Known){$step='Open Task Manager > Performance > CPU and check Virtualization. If the state is unavailable, review the manufacturer BIOS instructions and run Recheck PC again.'}
                elseif(-not $r.Cpu.VirtualizationFirmware){$state='Virtualization not enabled';$step='Enable Intel Virtualization Technology (VT-x) or AMD SVM in the manufacturer BIOS setup, save and restart, then run Recheck PC again.'}
                else{$state='Required CPU support not confirmed';$step='Confirm that the CPU supports second-level address translation (SLAT) with the PC manufacturer. Use a supported physical Windows PC for VALORANT; do not use a virtual machine as a workaround.'}
            }
            {$_ -in @('vbs','hvci')} {
                if($row.status -eq 'Pass'){
                    $state='Enabled and running'
                    $step=if($row.fixable){'This protection is running, but its saved Windows setting needs correction. Click Fix Windows Settings, restart, then click Recheck PC.'}else{'No action needed for this protection. Windows reports it running now.'}
                }
                elseif($row.status -eq 'RestartRequired'){$state='Configured; not running';$step='Restart Windows, then click Recheck PC. If it is still not running, review the firmware, driver, policy and Windows component checks below.'}
                elseif($row.status -eq 'Unknown'){$step='Open Windows Security > Device security > Core isolation details and System Information (msinfo32) to review the running security state. Run Recheck PC again as administrator.'}
                else{
                    $state='Not running'
                    if($row.fixable){$step='Click Fix Windows Settings, restart Windows when it finishes, then click Recheck PC to verify this protection is running.'}
                    elseif($r.Pending.Required){$step='Restart Windows to finish the pending changes, then click Recheck PC before trying Fix Windows Settings.'}
                    else{$step='Complete the firmware, driver, policy and Windows component checks that need attention, then click Recheck PC. Fix Windows Settings becomes available when its prerequisites can be verified.'}
                }
            }
            'dma' {
                if(-not $r.DeviceGuard.Known){$step='Open System Information (msinfo32) and check Kernel DMA Protection. Use Vanguard in the system tray to see whether Riot requires IOMMU on this PC.'}
                elseif(@($r.DeviceGuard.Available) -contains 3){$state='Capability detected; activation unverified';$step='Open System Information (msinfo32) and check Kernel DMA Protection, then review Vanguard Pre-Check. A detected DMA capability alone does not show that IOMMU protection is enabled.'}
                else{$state='DMA capability not confirmed';$step='If Vanguard requires IOMMU, follow the manufacturer BIOS instructions to check Intel VT-d or AMD IOMMU. Restart and review Kernel DMA Protection in System Information, then run Recheck PC.'}
            }
            'drivers' {
                if($r.Compatibility.Known -and [int]$r.Compatibility.ConflictCount -gt 0){$state='Driver conflicts recorded';$step='Open Windows Security > Device security > Core isolation details > Review incompatible drivers. Obtain compatible updates from the device manufacturer, restart and run Recheck PC again.'}
                elseif($r.Compatibility.Known){$state='No current-boot conflicts recorded';$step='No driver change is indicated by the current-boot log. If Memory Integrity still will not turn on, review incompatible drivers in Windows Security; this log is not a full compatibility guarantee.'}
                else{$step='Open Windows Security > Device security > Core isolation details and review incompatible drivers. If the Code Integrity log is disabled, ask your administrator to restore its logging before rechecking.'}
            }
            'components' {
                if($row.status -eq 'Pass'){$state='Required components found';$step='No component repair is indicated by this check. Core isolation is built into Windows.'}
                elseif($r.Components.Known -and -not $r.Components.Present){$state='Required components missing';$step='Use the Suite Repair, Reset & Runtime Tools to run DISM and SFC, restart, then run Recheck PC. If a custom Windows image removed these components, use a supported Windows repair installation.'}
                else{$step='Run Recheck PC as administrator. If Windows still cannot report its security components, run DISM and SFC from the Suite repair tools, restart and recheck.'}
            }
            'policy' {
                $policyUnknown=$false
                foreach($id in @('policyVbs','policyHvci','policyPlatform','mdmVbs','mdmHvci','vbsLock','hvciLock','mandatory')){if(-not $r.Registry.$id.Known){$policyUnknown=$true}}
                if($row.status -eq 'Pass'){$state='No blocking policy found';$step='No action needed for this check. Existing supported policies and stronger security requirements are preserved.'}
                elseif($policyUnknown){$step='Run Recheck PC as administrator. If security policies still cannot be read, ask the PC administrator to review the Windows Device Guard and Memory Integrity policies.'}
                else{$state='Policy or security lock needs review';$step='Ask the PC administrator to review the Device Guard and Memory Integrity policies or firmware security lock. The checker will not bypass or remove those protections.'}
            }
            {$_ -like 'boot-*'} {
                $name=$row.id.Substring(5);$element=$r.Boot.Elements.$name
                if(-not $r.Boot.Known){$step='Run Recheck PC again as administrator. If the current boot entry cannot be read, have the administrator review Windows boot configuration before attempting a repair.'}
                elseif($row.fixable){
                    $state=if($name -eq 'hypervisorlaunchtype'){'Hypervisor launch needs enabling'}elseif($name -eq 'testsigning'){'Test-signing override on'}else{'Integrity-check bypass on'}
                    $step='Click Fix Windows Settings to correct this current-entry boot setting, restart Windows, then click Recheck PC.'
                }
                elseif($row.status -eq 'NeedsFix'){
                    $state=if($name -eq 'hypervisorlaunchtype'){'Hypervisor launch disabled'}elseif($name -eq 'testsigning'){'Test-signing override on'}else{'Integrity-check bypass on'}
                    if($r.Pending.Required){$step='Restart Windows first, then click Recheck PC before changing boot settings.'}
                    elseif(-not $r.BitLocker.Known -or $r.BitLocker.ProtectionOn){$step='Review the Drive encryption and boot changes check with the PC administrator and have the BitLocker recovery key available. Then recheck; this tool will not suspend encryption protection.'}
                    else{$step='Resolve the security prerequisite checks that need attention, then click Recheck PC. Have the administrator review this boot setting if repair remains unavailable.'}
                }
                elseif(-not $element.Exists){$state='No explicit override';$step='No explicit override needs changing on this boot entry. Inherited flags are not audited; follow Riot troubleshooting if Vanguard still reports a boot security restriction.'}
                elseif($name -eq 'hypervisorlaunchtype'){$state='Hypervisor launch enabled';$step='No boot setting change needed. Restart after any recent repair and use the VBS check to confirm the protection is actually running.'}
                elseif($name -eq 'testsigning'){$state='Test-signing override off';$step='No action needed for this explicit boot setting. Restart after any recent change, then recheck Vanguard.'}
                else{$state='Integrity-check bypass off';$step='No action needed for this explicit boot setting. Restart after any recent change, then recheck Vanguard.'}
            }
            'encryption' {
                if(-not $r.BitLocker.Known){$step='Open Manage BitLocker or Settings > Privacy & security > Device encryption to review protection status. Have the recovery key available and ask the administrator to review boot changes.'}
                elseif($r.BitLocker.ProtectionOn){$state='BitLocker protection on';$step='Keep drive protection enabled and the recovery key available. If a boot setting needs repair, review it with the PC administrator; the checker does not suspend BitLocker.'}
                else{$state='Protection does not block boot repair';$step='No encryption change is needed for this checker. This result does not mean the drive is unencrypted; it only confirms protection is not blocking the supported boot repair.'}
            }
            {$_ -like 'service-*'} {
                $name=$row.id.Substring(8);$service=$r.Services.$name
                if(-not $service.Known){$step=if($name -eq 'HvHost'){'Open Services (services.msc) and check HV Host Service, then run Recheck PC as administrator.'}else{'Check Riot Vanguard in Installed apps and launch the Riot client. If service status still cannot be read, use Riot official Vanguard troubleshooting and run Recheck PC again.'}}
                elseif(-not $service.Exists){
                    $state='Not installed or missing'
                    $step=if($name -eq 'HvHost'){'Use the Suite repair tools to run DISM and SFC, restart, then run Recheck PC. A custom Windows image may need a supported repair installation.'}else{'Install or repair VALORANT through the official Riot client so it installs Riot Vanguard, then restart and click Recheck PC. Follow Riot official reinstall guidance if Vanguard is already listed but incomplete.'}
                }
                elseif([int]$service.Start -eq 4){
                    $state='Disabled'
                    if($row.fixable){$step='Click Fix Windows Settings to allow this installed service to start when needed, restart, then click Recheck PC.'}
                    elseif($name -eq 'vgk'){$step='Use the official Riot client and Riot Vanguard reinstall guidance, then restart and click Recheck PC. The checker does not change the Vanguard driver boot mode.'}
                    elseif($r.Pending.Required){$step='Restart Windows first, then click Recheck PC before repairing this service.'}
                    else{$step='Resolve the security prerequisite checks that need attention, then click Recheck PC to see whether this service can be repaired.'}
                }
                elseif($service.Running){$state='Running';$step='No action needed for this service check.'}
                else{
                    $state='Not running; allowed to start'
                    $step=if($name -eq 'HvHost'){'No forced start is needed. Windows can start this service when required; use the VBS check to verify the protection after restarting.'}else{'Launch VALORANT through the Riot client. A stopped component can be normal with optional Vanguard on-demand mode; check Vanguard in the system tray if the game reports an error.'}
                }
            }
            'restart' {
                if($row.status -eq 'RestartRequired'){$state='Restart required';$step='Save your work and restart Windows manually, then reopen the Suite and click Recheck PC. A configured setting is not verified as running until the new check confirms it.'}
                elseif(-not $r.Pending.Known){$step='Finish any Windows Update or installer work, restart Windows, then click Recheck PC to confirm the restart state.'}
                else{$state='No pending restart detected';$step='No restart is indicated by this check. Restart after any new security repair and check again before testing the game.'}
            }
            'precheck' {
                if(-not $r.Platform.Known){$state='Optional mode; eligibility unverified';$step='Use Vanguard in the system tray to check optional on-demand eligibility. It needs Windows 11 25H2 or newer plus its security requirements; it is not required for every VALORANT installation.'}
                elseif([int]$r.Platform.Build -ge 26200){$state='Optional mode; version baseline met';$step='Open Vanguard in the system tray and run Pre-Check for its final eligibility decision. This Windows version check alone does not confirm on-demand mode is enabled.'}
                else{$state='Optional mode needs newer Windows';$step='For optional on-demand mode, update to Windows 11 25H2 or newer and check Vanguard Pre-Check. Do not treat this optional version requirement as a universal requirement to play VALORANT.'}
            }
            'backup' {$state='Repair backup could not be verified';$step='Have the saved repair backup reviewed before another repair or restore. Do not delete it to bypass the validation; other Windows checks remain available.'}
        }
        if($RepairBlockedBy -ne '' -and $row.status -eq 'NeedsFix' -and ($row.id -in @('vbs','hvci') -or $row.id -like 'boot-*' -or $row.id -like 'service-*')){
            if($RepairBlockedBy -eq 'SavedRestart'){$step='Restart Windows to finish the previous repair or restore, then click Recheck PC before attempting another repair.'}
            else{$step='Have the Previous repair backup check resolved, then click Recheck PC. Repair remains unavailable while its saved backup cannot be verified.'}
        }
        $row.stateLabel=$state;$row.nextStep=$step
    }
}

function ConvertTo-TaC9VcReport {
    param([Parameter(Mandatory=$true)]$RawState)
    $r=$RawState;$plan=Get-TaC9VcRepairPlan $r;$rows=New-Object System.Collections.Generic.List[object]
    $ids=@($plan.ops|ForEach-Object {$_.Id})
    $vbs=$r.DeviceGuard.Known -and $r.DeviceGuard.VbsStatus -eq 2
    $hvci=$r.DeviceGuard.Known -and @($r.DeviceGuard.Running) -contains 2
    $windowsStatus=if(-not $r.Platform.Known){'Unknown'}elseif(-not $r.Platform.Client -or $r.Platform.Architecture -notmatch '^(AMD64|x64|64-bit)$'){'Unsupported'}elseif($r.Platform.Build -lt 19045){'NeedsFix'}else{'Pass'}
    $rows.Add((New-TaC9VcRow 'windows' 'Windows version' $windowsStatus "$($r.Platform.Version) - build $($r.Platform.Build)" 'This checks the general Windows baseline. Follow the exact Windows build specified by any Vanguard restriction; some restrictions require Windows 11 24H2 or newer.' $false 'System'))
    $firmwareStatus=if(-not $r.Firmware.Known -or -not $r.Firmware.SecureBootKnown){'Unknown'}elseif(-not $r.Firmware.Uefi -or -not $r.Firmware.SecureBoot){'BiosRequired'}else{'Pass'}
    $rows.Add((New-TaC9VcRow 'firmware' 'UEFI and Secure Boot' $firmwareStatus $(if($firmwareStatus -eq 'Pass'){'UEFI; Secure Boot enabled'}else{'Needs verification or firmware setup'}) 'Enable Secure Boot in the PC manufacturer firmware settings. The checker does not convert disks, change firmware, or clear security keys.'))
    $tpmStatus=if(-not $r.Tpm.Known){'Unknown'}elseif(-not $r.Tpm.Present -or -not $r.Tpm.Version2 -or -not $r.Tpm.Enabled){'BiosRequired'}elseif(-not $r.Tpm.Ready){'NeedsFix'}else{'Pass'}
    $rows.Add((New-TaC9VcRow 'tpm' 'TPM 2.0' $tpmStatus $(if($tpmStatus -eq 'Pass'){'Present, enabled and ready'}else{'TPM 2.0 readiness not confirmed'}) 'Use Windows Security and manufacturer guidance to enable or prepare TPM 2.0. This repair never clears the TPM.'))
    $virtualStatus=if($plan.virtualizationConfirmed){'Pass'}elseif(-not $r.Cpu.Known){'Unknown'}else{'BiosRequired'}
    $rows.Add((New-TaC9VcRow 'virtualization' 'CPU virtualization' $virtualStatus $(if($vbs){'Confirmed by running VBS'}elseif($plan.virtualizationConfirmed){'Firmware virtualization and SLAT available'}else{'Not confirmed'}) 'A running VBS environment takes priority over CPU flags hidden by the active hypervisor. Otherwise, enable Intel VT-x or AMD SVM in firmware.'))
    foreach($pair in @(@('vbs','Virtualization-based Security',$vbs),@('hvci','Memory Integrity / HVCI',$hvci))){
        $id=$pair[0];$running=[bool]$pair[2];$setting=$r.Registry.$id
        $configured=($setting.Known -and $setting.Exists -and $setting.Kind -eq 'DWord' -and [int]$setting.Value -eq 1) -or ($id -eq 'hvci' -and @($r.DeviceGuard.Configured) -contains 2) -or ($id -eq 'vbs' -and $r.DeviceGuard.VbsStatus -eq 1)
        $status=if($running){'Pass'}elseif(-not $r.DeviceGuard.Known){'Unknown'}elseif($configured){'RestartRequired'}else{'NeedsFix'}
        $detail=if($running){'Windows reports this protection running now.'}elseif($configured){'Requested but not running. Restart and check again. If it remains off, review firmware, drivers and Windows components; a configured registry value is not proof of protection.'}else{'Repair can enable supported Windows settings after its hardware, policy and driver checks. A restart and a new check are required.'}
        $rows.Add((New-TaC9VcRow $id $pair[1] $status $(if($running){'Running'}elseif($configured){'Configured; not running'}else{'Not running'}) $detail ($ids -contains $id)))
    }
    $dmaStatus=if(-not $r.DeviceGuard.Known){'Unknown'}else{'Info'}
    $rows.Add((New-TaC9VcRow 'dma' 'IOMMU / DMA protection' $dmaStatus $(if($r.DeviceGuard.Known -and @($r.DeviceGuard.Available) -contains 3){'DMA protection capability reported'}else{'DMA capability not confirmed'}) 'AvailableSecurityProperties reports capability, not proof that firmware IOMMU or Kernel DMA Protection is enabled. Check System Information and Vanguard Pre-Check; enable Intel VT-d or AMD IOMMU in firmware when Riot requires it.'))
    $driverStatus=if($hvci){'Info'}elseif(-not $r.Compatibility.Known){'Unknown'}elseif($r.Compatibility.ConflictCount -gt 0){'NeedsFix'}else{'Info'}
    $rows.Add((New-TaC9VcRow 'drivers' 'Memory Integrity driver review' $driverStatus $(if($r.Compatibility.Known){"$($r.Compatibility.ConflictCount) current-boot conflict event(s)"}else{'Compatibility check incomplete'}) ($r.Compatibility.Detail+' Review incompatible drivers in Windows Security. No recorded event does not certify every driver. The repair does not remove drivers.')))
    $componentStatus=if(-not $r.Components.Known){'Unknown'}elseif(-not $r.Components.Present){'Missing'}elseif(-not $r.DeviceGuard.Known){'Unknown'}else{'Pass'}
    $rows.Add((New-TaC9VcRow 'components' 'Windows security components' $componentStatus $(if($r.Components.Present){'Security files found'}else{'Required security files are missing or unknown'}) 'Core isolation is part of Windows, not a separate app to install. If components were removed from a custom ISO, use the Suite DISM/SFC tools and check again; a supported Windows repair installation may be needed. Missing Windows Security UI alone does not prove the security engine is absent.'))
    $rows.Add((New-TaC9VcRow 'policy' 'Security policies and firmware locks' $(if($plan.policyOkay){'Pass'}else{'NeedsFix'}) $(if($plan.policyOkay){'No blocking policy or lock found'}else{'Administrator review required'}) 'Existing policy, UEFI lock, mandatory security and stronger DMA requirements are preserved. Repair does not bypass managed restrictions.'))
    foreach($name in @('hypervisorlaunchtype','testsigning','nointegritychecks')){
        $element=$r.Boot.Elements.$name
        $bad=if($name -eq 'hypervisorlaunchtype'){$element.Exists -and [int]$element.Value -eq 0}else{$element.Exists -and [bool]$element.Value}
        $status=if(-not $r.Boot.Known){'Unknown'}elseif($bad){'NeedsFix'}elseif(-not $element.Exists -and ($name -ne 'hypervisorlaunchtype' -or -not $vbs)){'Info'}else{'Pass'}
        $value=if(-not $r.Boot.Known){'Could not read current boot entry'}elseif(-not $element.Exists){'No explicit override'}else{[string]$element.Value}
        $rows.Add((New-TaC9VcRow "boot-$name" "Boot setting: $name" $status $value 'Only explicit values on the current Windows boot entry are checked; inherited flags are not audited. Supported repairs enable hypervisor launch and turn off explicit test-signing or integrity-check bypass. Restart afterward.' ($ids -contains "boot-$name") 'Boot'))
    }
    $rows.Add((New-TaC9VcRow 'encryption' 'Drive encryption and boot changes' 'Info' $(if(-not $r.BitLocker.Known){'Protection state could not be confirmed'}elseif($r.BitLocker.ProtectionOn){'BitLocker protection is active'}else{'Encryption protection does not block boot repair'}) 'Boot changes are skipped while encryption protection is active or unknown. Keep your recovery key available and review boot changes with your administrator. The checker never suspends or decrypts a drive.' $false 'Boot'))
    foreach($name in @('HvHost','vgc','vgk')){
        $service=$r.Services.$name
        $status=if(-not $service.Known){'Unknown'}elseif(-not $service.Exists){'Missing'}elseif([int]$service.Start -eq 4){'NeedsFix'}elseif($service.Running){'Pass'}else{'Info'}
        $detail=if($name -eq 'vgk'){'Vanguard driver startup is managed by Riot. A stopped driver can be normal with optional on-demand Pre-Check. Launch Riot or use its official Vanguard repair; this tool never changes the driver boot mode.'}elseif($name -eq 'vgc'){'The repair only allows an already installed disabled Vanguard service to start on demand. A stopped on-demand service is not automatically a fault. Missing Vanguard must be installed or repaired through Riot.'}else{'The repair can return an installed disabled HV Host service to Manual. It does not force services to run or enable every Hyper-V guest service.'}
        $rows.Add((New-TaC9VcRow "service-$name" $(if($name -eq 'HvHost'){'HV Host service'}else{"Vanguard $name"}) $status $(if(-not $service.Exists){'Not found or unknown'}elseif($service.Start -eq 4){'Disabled'}elseif($service.Running){'Running'}else{'Stopped; allowed to start'}) $detail ($ids -contains "service-$name") 'Services'))
    }
    $restart=$r.Pending.Required -or @($rows|Where-Object {$_.status -eq 'RestartRequired'}).Count -gt 0
    $rows.Add((New-TaC9VcRow 'restart' 'Restart status' $(if(-not $r.Pending.Known){'Unknown'}elseif($restart){'RestartRequired'}else{'Pass'}) $(if($restart){'Restart and check again'}else{'No pending Windows restart found'}) 'Restart manually after security changes. The checker never restarts the PC automatically.' $false 'System'))
    $rows.Add((New-TaC9VcRow 'precheck' 'Optional Vanguard on-demand mode' 'Info' $(if($r.Platform.Known -and $r.Platform.Build -ge 26200){'Windows version baseline for Pre-Check is met'}else{'Pre-Check needs Windows 11 25H2 or newer'}) 'On-demand Pre-Check is optional. Its additional Windows version and security requirements are not a universal requirement for launching VALORANT. Use Vanguard in the system tray for the final eligibility decision.' $false 'Riot verification'))
    $attention=@($rows|Where-Object {$_.status -in @('NeedsFix','BiosRequired','Missing','Unknown','Unsupported')}).Count
    $summary=if($attention -gt 0){"$attention check(s) need attention. $(@($plan.ops).Count) supported Windows change(s) can be attempted."}elseif($restart){'Restart Windows and check again to verify protections are running.'}else{'Windows checks completed. Launch VALORANT or Vanguard Pre-Check to verify Riot accepts this PC.'}
    $report=[pscustomobject]@{schema=1;checkedAt=[DateTime]::UtcNow.ToString('o');summary=$summary;rows=@($rows.ToArray());backupAvailable=$false;backupId=$null;restartRequired=[bool]$restart;gameLaunchVerified=$false}
    Set-TaC9VcChecklistGuidance -Report $report -RawState $r
    $report
}

function Assert-TaC9VcAdmin {
    $identity=[Security.Principal.WindowsIdentity]::GetCurrent()
    try{if(-not (New-Object Security.Principal.WindowsPrincipal($identity)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){throw 'Run the Suite as administrator to repair or restore Windows settings.'}}finally{$identity.Dispose()}
}

function Get-TaC9VcIdentity {
    $machine=Get-TaC9VcRegistry 'HKLM:\SOFTWARE\Microsoft\Cryptography' 'MachineGuid'
    if(-not $machine.Exists -or [string]::IsNullOrWhiteSpace([string]$machine.Value)){throw 'Windows installation identity is unavailable.'}
    [pscustomobject]@{machineGuid=[string]$machine.Value;windowsDirectory=[IO.Path]::GetFullPath($env:WINDIR).TrimEnd('\').ToUpperInvariant()}
}

function Get-TaC9VcBackupRoot {
    if([string]::IsNullOrWhiteSpace($env:ProgramData)){throw 'Windows program data directory is unavailable.'}
    Join-Path $env:ProgramData 'TaC9\ValorantChecker\Backups'
}

function Initialize-TaC9VcBackupRoot {
    $root=Get-TaC9VcBackupRoot
    if(-not(Test-Path -LiteralPath $root)){New-Item -ItemType Directory -Path $root -Force -ErrorAction Stop|Out-Null}
    $item=Get-Item -LiteralPath $root -ErrorAction Stop
    if(($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0){throw 'The checker backup directory cannot be a link.'}
    $acl=New-Object Security.AccessControl.DirectorySecurity
    $acl.SetAccessRuleProtection($true,$false)
    foreach($sid in @('S-1-5-18','S-1-5-32-544')){
        $rule=New-Object Security.AccessControl.FileSystemAccessRule((New-Object Security.Principal.SecurityIdentifier($sid)),'FullControl','ContainerInherit,ObjectInherit','None','Allow')
        $acl.AddAccessRule($rule)
    }
    Set-Acl -LiteralPath $root -AclObject $acl -ErrorAction Stop
    $root
}

function Get-TaC9VcHash {
    param([string]$Text)
    $sha=[Security.Cryptography.SHA256]::Create()
    try{([BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($Text)))).Replace('-','').ToLowerInvariant()}finally{$sha.Dispose()}
}

function Write-TaC9VcAtomic {
    param([string]$Path,$Value)
    # Payload and its digest are one atomic file, avoiding detached-journal hash crash windows.
    $payload=ConvertTo-Json -InputObject $Value -Depth 18 -Compress
    $envelope=[ordered]@{schema=1;payload=$payload;sha256=(Get-TaC9VcHash $payload)}|ConvertTo-Json -Depth 3 -Compress
    $temporary=$Path+'.'+[guid]::NewGuid().ToString('N')+'.tmp'
    $previous=$temporary+'.previous'
    $stream=$null
    try{
        $bytes=[Text.Encoding]::UTF8.GetBytes($envelope)
        $stream=New-Object IO.FileStream($temporary,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None,4096,[IO.FileOptions]::WriteThrough)
        $stream.Write($bytes,0,$bytes.Length);$stream.Flush($true);$stream.Dispose();$stream=$null
        if(Test-Path -LiteralPath $Path){[IO.File]::Replace($temporary,$Path,$previous)}else{[IO.File]::Move($temporary,$Path)}
    }finally{if($stream){$stream.Dispose()};foreach($artifact in @($temporary,$previous)){if(Test-Path -LiteralPath $artifact){Remove-Item -LiteralPath $artifact -Force -ErrorAction SilentlyContinue}}}
}

function Read-TaC9VcEnvelope {
    param([string]$Path)
    $item=Get-Item -LiteralPath $Path -ErrorAction Stop
    if($item.Length -gt 1048576 -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0){throw 'Backup file is outside the allowed size or file type.'}
    $envelope=[IO.File]::ReadAllText($item.FullName)|ConvertFrom-Json -ErrorAction Stop
    if($envelope.schema -ne 1 -or [string]$envelope.sha256 -cne (Get-TaC9VcHash ([string]$envelope.payload))){throw 'Backup integrity verification failed.'}
    $envelope.payload|ConvertFrom-Json -ErrorAction Stop
}

function Assert-TaC9VcSnapshot {
    param($Snapshot,$Journal)
    if($Snapshot.schema -ne 1 -or $Snapshot.profile -ne 'TaC9ValorantWindowsRepair' -or $Snapshot.id -notmatch '^[0-9a-f]{32}$'){throw 'Unrecognized checker backup.'}
    $identity=Get-TaC9VcIdentity
    if($Snapshot.identity.machineGuid -ne $identity.machineGuid -or $Snapshot.identity.windowsDirectory -ne $identity.windowsDirectory){throw 'The backup belongs to another Windows installation.'}
    if(@($Snapshot.ops).Count -gt 10){throw 'The backup contains too many operations.'}
    $seen=@{}
    foreach($op in @($Snapshot.ops)){
        if($seen.ContainsKey([string]$op.Id)){throw 'Duplicate backup operation.'};$seen[[string]$op.Id]=$true
        switch($op.Type){
            'Registry' {
                if($op.Target -notin @('vbs','platformSecurity','hvci','bootSafeguard','enabledBootId') -or $op.Id -ne $op.Target){throw 'Registry operation is outside the checker scope.'}
                if(-not $op.Before.Known -or ($op.Before.Exists -and $op.Before.Kind -notin @('DWord','QWord','String','ExpandString','MultiString','Binary'))){throw 'Backup registry state is invalid.'}
                if(-not $op.Desired.Known -or -not $op.Desired.Exists -or $op.Desired.Kind -ne 'DWord'){throw 'Invalid desired security setting.'}
                if($op.Target -ne 'enabledBootId' -and [int]$op.Desired.Value -ne 1){throw 'Invalid desired security value.'}
                if($op.Target -eq 'enabledBootId' -and [long]$op.Desired.Value -lt 0){throw 'Invalid boot safeguard value.'}
            }
            'Boot' {
                if($op.Target -notin @('hypervisorlaunchtype','testsigning','nointegritychecks') -or $op.Id -ne ('boot-'+$op.Target) -or $Snapshot.bootIdentifier -notmatch '^\{[0-9a-fA-F-]{36}\}$'){throw 'Boot operation is outside the checker scope.'}
                if(-not $op.Desired.Exists){throw 'Invalid desired boot state.'}
                if($op.Target -eq 'hypervisorlaunchtype'){
                    if([int]$op.Desired.Value -ne 1 -or ($op.Before.Exists -and [int]$op.Before.Value -notin @(0,1))){throw 'Invalid hypervisor boot state.'}
                }elseif($op.Desired.Value -isnot [bool] -or $op.Desired.Value -or ($op.Before.Exists -and $op.Before.Value -isnot [bool])){throw 'Invalid boot integrity state.'}
            }
            'Service' {
                if($op.Target -notin @('HvHost','vgc') -or $op.Id -ne ('service-'+$op.Target) -or -not $op.Before.Known -or -not $op.Before.Exists -or [int]$op.Before.Start -ne 4 -or [int]$op.Desired -ne 3){throw 'Service operation is outside the checker scope.'}
            }
            default{throw 'Unknown backup operation type.'}
        }
    }
    if($Journal.backupId -ne $Snapshot.id -or $Journal.status -notin @('Prepared','Applying','PendingRestart','Failed','Restoring','RestoreFailed','Restored')){throw 'Invalid checker journal.'}
    foreach($list in @('attempted','completed','restored')){
        $unique=@{};foreach($id in @($Journal.$list)){if(-not $seen.ContainsKey([string]$id) -or $unique.ContainsKey([string]$id)){throw 'Journal contains an unknown or duplicate operation.'};$unique[[string]$id]=$true}
    }
    foreach($id in @($Journal.completed)+@($Journal.restored)){if(@($Journal.attempted) -notcontains $id){throw 'Journal completion has no prior attempt.'}}
}

function Get-TaC9VcLatestBackup {
    $root=Get-TaC9VcBackupRoot
    if(-not(Test-Path -LiteralPath $root)){return $null}
    $files=@(Get-ChildItem -LiteralPath $root -Filter '*.snapshot.json' -File -ErrorAction Stop|Sort-Object LastWriteTimeUtc -Descending)
    foreach($file in $files){
        if($file.BaseName -notmatch '^[0-9a-f]{32}\.snapshot$'){continue}
        $id=$file.Name.Substring(0,32);$journalPath=Join-Path $root ($id+'.journal.json')
        # The newest active backup must be valid; never silently restore an older baseline around corruption.
        $snapshot=Read-TaC9VcEnvelope $file.FullName
        $journal=Read-TaC9VcEnvelope $journalPath
        Assert-TaC9VcSnapshot $snapshot $journal
        if($journal.status -eq 'Restored' -or @($journal.attempted).Count -eq 0){continue}
        return [pscustomobject]@{snapshot=$snapshot;journal=$journal;snapshotPath=$file.FullName;journalPath=$journalPath}
    }
    $null
}

function Add-TaC9VcBackupReport {
    param($Report,$RawState)
    $repairBlockedBy=''
    try{
        $backup=Get-TaC9VcLatestBackup
        if($backup){
            $Report.backupAvailable=$true;$Report.backupId=$backup.snapshot.id
        }
        if(Test-TaC9VcSavedRestart ([string]$RawState.Platform.BootTime)){
            $repairBlockedBy='SavedRestart'
            $Report.restartRequired=$true
            foreach($check in $Report.rows){$check.fixable=$false}
            $row=$Report.rows|Where-Object {$_.id -eq 'restart'}|Select-Object -First 1
            $row.status='RestartRequired';$row.value='Restart after the saved repair or restore'
            $Report.summary+=' A repair or restore from this Windows session still needs a restart and recheck.'
        }
    }catch{
        $repairBlockedBy='Backup'
        foreach($row in $Report.rows){$row.fixable=$false}
        $Report.rows+=New-TaC9VcRow 'backup' 'Previous repair backup' 'Unknown' 'Backup could not be validated' 'The existing repair backup could not be verified. Restore and further repair are blocked until it is reviewed.'
        $Report.summary+=' The previous repair backup needs attention.'
    }
    Set-TaC9VcChecklistGuidance -Report $Report -RawState $RawState -RepairBlockedBy $repairBlockedBy
    $Report
}

function Test-TaC9VcSavedRestart {
    param([string]$BootTime)
    if([string]::IsNullOrWhiteSpace($BootTime)){return $false}
    $root=Get-TaC9VcBackupRoot
    if(-not(Test-Path -LiteralPath $root)){return $false}
    foreach($file in @(Get-ChildItem -LiteralPath $root -Filter '*.journal.json' -File -ErrorAction Stop|Sort-Object LastWriteTimeUtc -Descending)){
        if($file.Name -notmatch '^[0-9a-f]{32}\.journal\.json$'){continue}
        $journal=Read-TaC9VcEnvelope $file.FullName
        $snapshot=Read-TaC9VcEnvelope (Join-Path $root ($file.Name.Substring(0,32)+'.snapshot.json'))
        Assert-TaC9VcSnapshot $snapshot $journal
        if(@($journal.attempted).Count -gt 0 -and [string]$journal.mutationBootTime -eq $BootTime){return $true}
    }
    $false
}

function Test-TaC9VcRestoreSecurityAllowed {
    param($RawState)
    foreach($id in @('policyVbs','policyHvci','policyPlatform','mdmVbs','mdmHvci')){
        $state=$RawState.Registry.$id
        if(-not $state.Known -or $state.Exists){return $false}
    }
    foreach($id in @('vbsLock','hvciLock','mandatory')){
        $state=$RawState.Registry.$id
        if(-not $state.Known -or ($state.Exists -and ($state.Kind -ne 'DWord' -or [int]$state.Value -ne 0))){return $false}
    }
    $true
}

function Get-TaC9ValorantCheckReport {
    [CmdletBinding()]param()
    $raw=Get-TaC9VcRawState
    Add-TaC9VcBackupReport (ConvertTo-TaC9VcReport $raw) $raw
}

function Send-TaC9VcProgress {
    param([scriptblock]$Callback,[int]$Percent,[string]$Stage,[string]$Detail,[string]$State='RUN')
    if($Callback){& $Callback $Percent $Stage $Detail $State|Out-Null}
}

function Get-TaC9VcOperationState {
    param($Operation)
    switch($Operation.Type){
        'Registry'{$d=Get-TaC9VcRegistryDefinitions|Where-Object {$_.Id -eq $Operation.Target}|Select-Object -First 1;Get-TaC9VcRegistry $d.Path $d.Name}
        'Boot'{(Get-TaC9VcBoot).Elements.($Operation.Target)}
        'Service'{Get-TaC9VcService $Operation.Target}
        default{throw 'Unknown operation.'}
    }
}

function Test-TaC9VcOperationState {
    param($Operation,$Actual,$Expected)
    switch($Operation.Type){
        'Registry'{Test-TaC9VcStateEqual $Actual $Expected}
        'Boot'{([bool]$Actual.Exists -eq [bool]$Expected.Exists) -and (-not $Expected.Exists -or $Actual.Value -eq $Expected.Value)}
        'Service'{[bool]$Actual.Known -and [bool]$Actual.Exists -and ([int]$Actual.Start -eq [int]$(if($Expected -is [int] -or $Expected -is [long]){$Expected}else{$Expected.Start}))}
        default{$false}
    }
}

function Set-TaC9VcOperation {
    param($Operation,$State,[string]$BootIdentifier)
    switch($Operation.Type){
        'Registry'{$d=Get-TaC9VcRegistryDefinitions|Where-Object {$_.Id -eq $Operation.Target}|Select-Object -First 1;Set-TaC9VcRegistry $d.Path $d.Name $State}
        'Boot'{Set-TaC9VcBoot $Operation.Target $State $BootIdentifier}
        'Service'{$start=if($State -is [int] -or $State -is [long]){[int]$State}else{[int]$State.Start};Set-TaC9VcService $Operation.Target $start}
        default{throw 'Unknown operation.'}
    }
    if(-not(Test-TaC9VcOperationState $Operation (Get-TaC9VcOperationState $Operation) $State)){throw 'The Windows setting did not match the requested state after writing.'}
}

function Invoke-TaC9ValorantWindowsRepair {
    [CmdletBinding()]param([scriptblock]$ProgressCallback)
    Assert-TaC9VcAdmin
    Send-TaC9VcProgress $ProgressCallback 5 'Check PC' 'Reading hardware, running protections, driver evidence and Windows policies.'
    $raw=Get-TaC9VcRawState;$beforeReport=ConvertTo-TaC9VcReport $raw
    $previous=Get-TaC9VcLatestBackup
    if(Test-TaC9VcSavedRestart ([string]$raw.Platform.BootTime)){
        return [pscustomobject]@{success=$false;message='Restart and recheck the previous repair or restore before applying another one.';report=(Add-TaC9VcBackupReport $beforeReport $raw);backupId=$(if($previous){$previous.snapshot.id}else{$null});restartRequired=$true;changes=@();failures=@('Previous repair or restore is awaiting a restart.')}
    }
    $plan=Get-TaC9VcRepairPlan $raw
    foreach($note in $plan.blocked){Send-TaC9VcProgress $ProgressCallback 15 'Review' $note 'WARN'}
    if(@($plan.ops).Count -eq 0){
        $attention=@($beforeReport.rows|Where-Object {$_.status -in @('NeedsFix','Missing','Unknown','BiosRequired','Unsupported')}).Count -gt 0
        return [pscustomobject]@{success=(-not $attention);message='No supported Windows changes are available. Review the checks and required next steps.';report=(Add-TaC9VcBackupReport $beforeReport $raw);backupId=$null;restartRequired=$beforeReport.restartRequired;changes=@();failures=@($plan.blocked)}
    }
    $root=Initialize-TaC9VcBackupRoot;$id=[guid]::NewGuid().ToString('N')
    $snapshot=[pscustomobject]@{schema=1;profile='TaC9ValorantWindowsRepair';id=$id;createdAt=[DateTime]::UtcNow.ToString('o');identity=(Get-TaC9VcIdentity);bootIdentifier=$raw.Boot.Identifier;bootTime=[string]$raw.Platform.BootTime;ops=@($plan.ops)}
    $journal=[pscustomobject]@{backupId=$id;attempted=@();completed=@();restored=@();status='Prepared';mutationBootTime=[string]$raw.Platform.BootTime}
    Assert-TaC9VcSnapshot $snapshot $journal
    $snapshotPath=Join-Path $root ($id+'.snapshot.json');$journalPath=Join-Path $root ($id+'.journal.json')
    Write-TaC9VcAtomic $snapshotPath $snapshot;Write-TaC9VcAtomic $journalPath $journal
    # Verify both files before the first mutation, not just an in-memory backup.
    Assert-TaC9VcSnapshot (Read-TaC9VcEnvelope $snapshotPath) (Read-TaC9VcEnvelope $journalPath)
    $changes=New-Object System.Collections.Generic.List[string];$failures=New-Object System.Collections.Generic.List[string];$index=0;$securityFailed=$false
    foreach($op in $snapshot.ops){
        $index++;$percent=20+[int](65*$index/@($snapshot.ops).Count)
        Send-TaC9VcProgress $ProgressCallback $percent 'Fix Windows Settings' $op.Label
        try{
            if($securityFailed -and ($op.Type -eq 'Registry' -or $op.Id -in @('boot-hypervisorlaunchtype','service-HvHost'))){throw 'Skipped because an earlier security prerequisite could not be saved and verified.'}
            if(-not(Test-TaC9VcOperationState $op (Get-TaC9VcOperationState $op) $op.Before)){throw 'The setting changed after checking. It was not overwritten.'}
            $journal.attempted+=@($op.Id);$journal.status='Applying';Write-TaC9VcAtomic $journalPath $journal
            Set-TaC9VcOperation $op $op.Desired $snapshot.bootIdentifier
            $journal.completed+=@($op.Id);Write-TaC9VcAtomic $journalPath $journal
            $changes.Add($op.Label);Send-TaC9VcProgress $ProgressCallback $percent 'Fix Windows Settings' ($op.Label+' saved and verified; restart required.') 'OK'
        }catch{if($op.Type -eq 'Registry'){$securityFailed=$true};$failures.Add($op.Label+': '+$_.Exception.Message);Send-TaC9VcProgress $ProgressCallback $percent 'Fix Windows Settings' $failures[$failures.Count-1] 'ERROR'}
    }
    $journal.status=if($failures.Count){'Failed'}else{'PendingRestart'};Write-TaC9VcAtomic $journalPath $journal
    Send-TaC9VcProgress $ProgressCallback 95 'Verify' 'Rechecking requested settings and actual running protections separately.'
    $report=Get-TaC9ValorantCheckReport
    $restart=@($journal.attempted).Count -gt 0 -or $report.restartRequired
    $message=if($failures.Count){'Some Windows changes need attention. Review the activity log, restart if changes were made, and run Check PC again.'}else{'Supported Windows changes were saved and verified. Restart, run Check PC again, and launch VALORANT to verify Riot accepts the PC.'}
    Send-TaC9VcProgress $ProgressCallback 100 'Report' $message $(if($failures.Count){'WARN'}else{'OK'})
    [pscustomobject]@{success=($failures.Count -eq 0);message=$message;report=$report;backupId=$id;restartRequired=[bool]$restart;changes=@($changes.ToArray());failures=@($failures.ToArray())}
}

function Invoke-TaC9ValorantWindowsRestore {
    [CmdletBinding()]param([scriptblock]$ProgressCallback)
    Assert-TaC9VcAdmin
    Send-TaC9VcProgress $ProgressCallback 5 'Restore' 'Validating the latest repair backup and its Windows installation identity.'
    $backup=Get-TaC9VcLatestBackup
    if(-not $backup){return [pscustomobject]@{success=$false;message='No verified Windows repair backup is available.';report=(Get-TaC9ValorantCheckReport);backupId=$null;restartRequired=$false;changes=@();failures=@('No verified backup.') }}
    $snapshot=$backup.snapshot;$journal=$backup.journal
    $restoreRaw=Get-TaC9VcRawState
    $restoreSecurity=Test-TaC9VcRestoreSecurityAllowed $restoreRaw
    $ops=@($snapshot.ops|Where-Object {@($journal.attempted) -contains $_.Id -and @($journal.restored) -notcontains $_.Id});[array]::Reverse($ops)
    $changes=New-Object System.Collections.Generic.List[string];$failures=New-Object System.Collections.Generic.List[string];$index=0
    $journal.status='Restoring';$journal.mutationBootTime=[string]$restoreRaw.Platform.BootTime;Write-TaC9VcAtomic $backup.journalPath $journal
    foreach($op in $ops){
        $index++;$percent=10+[int](75*$index/[Math]::Max(1,$ops.Count))
        Send-TaC9VcProgress $ProgressCallback $percent 'Restore' $op.Label
        try{
            $current=Get-TaC9VcOperationState $op
            if(-not(Test-TaC9VcOperationState $op $current $op.Before)){
                if(-not(Test-TaC9VcOperationState $op $current $op.Desired)){throw 'The setting changed outside this repair. It was preserved instead of overwritten.'}
                if(($op.Type -eq 'Registry' -or $op.Id -eq 'boot-hypervisorlaunchtype') -and -not $restoreSecurity){throw 'A managed policy, security lock or unreadable security policy now protects these settings. Restore will not weaken it.'}
                if($op.Type -eq 'Boot'){
                    if(-not $restoreRaw.BitLocker.Known -or $restoreRaw.BitLocker.ProtectionOn){throw 'Boot restore needs encryption protection review. No BitLocker protection was suspended.'}
                }
                Set-TaC9VcOperation $op $op.Before $snapshot.bootIdentifier
            }
            $journal.restored+=@($op.Id);Write-TaC9VcAtomic $backup.journalPath $journal
            $changes.Add($op.Label);Send-TaC9VcProgress $ProgressCallback $percent 'Restore' ($op.Label+' restored and verified.') 'OK'
        }catch{$failures.Add($op.Label+': '+$_.Exception.Message);Send-TaC9VcProgress $ProgressCallback $percent 'Restore' $failures[$failures.Count-1] 'ERROR'}
    }
    $journal.status=if($failures.Count){'RestoreFailed'}else{'Restored'};Write-TaC9VcAtomic $backup.journalPath $journal
    $report=Get-TaC9ValorantCheckReport
    $restart=$changes.Count -gt 0 -or $report.restartRequired
    if($restart){$report.restartRequired=$true;$row=$report.rows|Where-Object {$_.id -eq 'restart'}|Select-Object -First 1;$row.status='RestartRequired';$row.value='Restart after restoring Windows settings'}
    Set-TaC9VcChecklistGuidance -Report $report -RawState $restoreRaw -RepairBlockedBy $(if($restart){'SavedRestart'}else{''})
    $message=if($failures.Count){'Restore needs attention. Changes made outside the repair were preserved; review the activity log.'}else{'The attempted Windows changes were restored to their saved values. Restart and check again.'}
    Send-TaC9VcProgress $ProgressCallback 100 'Report' $message $(if($failures.Count){'WARN'}else{'OK'})
    [pscustomobject]@{success=($failures.Count -eq 0);message=$message;report=$report;backupId=$snapshot.id;restartRequired=[bool]$restart;changes=@($changes.ToArray());failures=@($failures.ToArray())}
}

# Definitions only. The caller must explicitly choose Disable, Enable, or Restore.
# Uses the existing bounded, structured Windows readers from PremiumValorantChecker.

function Get-TaC9VbsDefinitions {
    $dg='HKLM:\SYSTEM\CurrentControlSet\Control\DeviceGuard'
    $hv="$dg\Scenarios\HypervisorEnforcedCodeIntegrity"
    $policy='HKLM:\SOFTWARE\Policies\Microsoft\Windows\DeviceGuard'
    @(
        @{ Id='vbs'; Path=$dg; Name='EnableVirtualizationBasedSecurity'; On=1; Off=0 }
        @{ Id='hvci'; Path=$hv; Name='Enabled'; On=1; Off=0 }
        @{ Id='policyVbs'; Path=$policy; Name='EnableVirtualizationBasedSecurity'; On=1; Off=0 }
        @{ Id='policyHvci'; Path=$policy; Name='HypervisorEnforcedCodeIntegrity'; On=2; Off=0 }
        @{ Id='platform'; Path=$dg; Name='RequirePlatformSecurityFeatures'; On=1; Off=$null }
        @{ Id='policyPlatform'; Path=$policy; Name='RequirePlatformSecurityFeatures'; On=1; Off=$null }
        @{ Id='safeguard'; Path=$hv; Name='WasEnabledBy'; On=1; Off=$null }
        @{ Id='enabledBootId'; Path=$hv; Name='EnabledBootId'; On=$null; Off=$null }
    ) | ForEach-Object { [pscustomobject]$_ }
}

function Get-TaC9VbsServiceNames {
    @('HvHost','vmickvpexchange','vmicguestinterface','vmicshutdown','vmicheartbeat','vmicvmsession','vmicrdv','vmictimesync','vmicvss')
}

function Get-TaC9VbsManagement {
    # The outer deadline includes starting Windows PowerShell and loading CIM.
    # Keep the management query itself bounded and request only the required field.
    try {
        Invoke-TaC9VcReadScript -TimeoutSeconds 60 -Script @'
$pc=Get-CimInstance Win32_ComputerSystem -Property PartOfDomain -OperationTimeoutSec 10 -ErrorAction Stop
if($null -eq $pc -or $pc.PartOfDomain -isnot [bool]){throw 'Cannot verify management status.'}
$aad='HKLM:\SYSTEM\CurrentControlSet\Control\CloudDomainJoin\JoinInfo'
$joined=(Test-Path -LiteralPath $aad -ErrorAction Stop) -and @(Get-ChildItem -LiteralPath $aad -ErrorAction Stop).Count -gt 0
$enrolled=$false
$root='HKLM:\SOFTWARE\Microsoft\Enrollments'
if(Test-Path -LiteralPath $root -ErrorAction Stop){
 foreach($key in Get-ChildItem -LiteralPath $root -ErrorAction Stop){
  try{if($key.GetValue('DiscoveryServiceFullURL') -or $key.GetValue('EnrollmentServiceFullURL')){$enrolled=$true}}
  finally{$key.Close()}
 }
}
@{Known=$true;Managed=([bool]$pc.PartOfDomain -or $joined -or $enrolled)}|ConvertTo-Json -Compress
'@
    } catch {
        throw ('Windows domain and MDM enrollment status could not be confirmed: '+$_.Exception.Message)
    }
}

function Get-TaC9VbsEncryption {
    # Same read-only native status layout used by the verified NVMe preparation tool.
    # Compiling the native status reader in a new PowerShell process can take over 25 seconds.
    Invoke-TaC9VcReadScript -TimeoutSeconds 60 -Script @'
if(-not [Environment]::Is64BitProcess -or -not(Test-Path -LiteralPath (Join-Path ([Environment]::SystemDirectory) 'fveapi.dll'))){throw 'Native encryption status is unavailable.'}
Add-Type @"
using System;
using System.Runtime.InteropServices;
namespace TaC9VbsEncryption {
 [StructLayout(LayoutKind.Sequential)] public struct Status {
  public uint Size; public uint Version; public uint Flags;
  public double ConversionPercent; public long ConversionStatus;
 }
 public static class Native {
  [DefaultDllImportSearchPaths(DllImportSearchPath.System32)]
  [DllImport("fveapi.dll",CharSet=CharSet.Unicode,ExactSpelling=true)]
  public static extern int FveGetStatusW(string volume,ref Status status);
 }
}
"@
$s=New-Object TaC9VbsEncryption.Status
$s.Size=[Runtime.InteropServices.Marshal]::SizeOf($s);$s.Version=1
$result=[TaC9VbsEncryption.Native]::FveGetStatusW(('\\.\'+$env:SystemDrive),[ref]$s)
$decrypted=$result -eq 0 -and $s.Size -eq 32 -and $s.Version -eq 1 -and $s.Flags -in @(4,0x4004) -and $s.ConversionPercent -eq 0 -and $s.ConversionStatus -eq 0
@{Known=$decrypted;ProtectionOn=(-not $decrypted)}|ConvertTo-Json -Compress
'@
}

function Get-TaC9VbsBoot {
    # The current OS loader only. Do not edit another Windows entry or the boot manager.
    # Cold Windows logon can spend most of the deadline starting PowerShell and WMI.
    try {
        Invoke-TaC9VcReadScript -TimeoutSeconds 60 -Script @'
$store=[wmi]'root\WMI:BcdStore.FilePath=""'
$store.Scope.Options.EnablePrivileges=$true
$opened=$store.OpenObject('{fa926493-6f1c-4193-a414-58f0b2456d1e}')
if(-not $opened.ReturnValue){throw 'Cannot open the current Windows loader.'}
$object=[wmi]('root\WMI:BcdObject.Id="'+$opened.Object.Id+'",StoreFilePath=""')
$object.Scope.Options.EnablePrivileges=$true
$all=$object.EnumerateElements()
if(-not $all.ReturnValue){throw 'Cannot enumerate the current Windows loader.'}
$values=@{}
foreach($pair in @(@('hypervisorlaunchtype',[uint32]0x250000F0),@('vsmlaunchtype',[uint32]0x25000142))){
 $found=@($all.Elements|Where-Object {[uint32]$_.Type -eq $pair[1]})
 if($found.Count -gt 1){throw 'Ambiguous boot setting.'}
 $value=$null;if($found.Count -eq 1){$value=[int]$found[0].Integer}
 $values[$pair[0]]=@{Exists=($found.Count -eq 1);Value=$value}
}
@{Known=$true;Identifier=[string]$object.Id;Elements=$values}|ConvertTo-Json -Depth 6 -Compress
'@
    } catch {
        throw ('The current Windows boot loader and virtualization launch settings could not be read: '+$_.Exception.Message)
    }
}

function Get-TaC9VbsContext {
    $raw=Get-TaC9VcRawState
    if(-not $raw.BitLocker.Known){
        try{$raw.BitLocker=Get-TaC9VbsEncryption}catch{}
    }
    [pscustomobject]@{ Raw=$raw; Management=(Get-TaC9VbsManagement); Boot=(Get-TaC9VbsBoot) }
}

function Assert-TaC9VbsContext {
    param($Context,[bool]$Enable=$false)
    $r=$Context.Raw
    if(-not $r.Platform.Known -or -not $r.Platform.Client -or $r.Platform.Architecture -ne 'AMD64' -or $r.Platform.Build -lt 19041){throw 'A supported x64 Windows client installation could not be confirmed.'}
    if(-not $Context.Management.Known -or $Context.Management.Managed){throw 'Managed or unreadable security policy: the virtualization settings were not changed.'}
    foreach($id in @('vbsLock','hvciLock','mandatory','mdmVbs','mdmHvci','policyVbs','policyHvci','policyPlatform')){
        $s=$r.Registry.$id
        if(-not $s.Known -or ($s.Exists -and $s.Kind -ne 'DWord')){throw 'A security policy or firmware lock could not be read safely.'}
        if($id -in @('vbsLock','hvciLock','mandatory') -and $s.Exists -and [int]$s.Value -ne 0){throw 'A firmware lock or mandatory security setting prevents this change.'}
        if($id -in @('mdmVbs','mdmHvci') -and $s.Exists){throw 'MDM virtualization policy is present; it will not be overwritten.'}
        if($id -eq 'policyVbs' -and $s.Exists -and [int]$s.Value -notin @(0,1)){throw 'Unrecognized VBS policy.'}
        if($id -eq 'policyHvci' -and $s.Exists -and [int]$s.Value -notin @(0,2)){throw 'Locked or unrecognized HVCI policy.'}
        if($id -eq 'policyPlatform' -and $s.Exists -and [int]$s.Value -notin @(0,1,3)){throw 'Unrecognized platform security policy.'}
    }
    $lsa=Get-TaC9VcRegistry 'HKLM:\SYSTEM\CurrentControlSet\Control\Lsa' 'LsaCfgFlags'
    if(-not $lsa.Known -or ($lsa.Exists -and ($lsa.Kind -ne 'DWord' -or [int]$lsa.Value -notin @(0,2)))){throw 'Credential Guard lock or unreadable security state requires administrator review.'}
    $lsaPolicy=Get-TaC9VcRegistry 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DeviceGuard' 'LsaCfgFlags'
    if(-not $lsaPolicy.Known -or ($lsaPolicy.Exists -and ($lsaPolicy.Kind -ne 'DWord' -or [int]$lsaPolicy.Value -notin @(0,2)))){throw 'Credential Guard policy lock requires administrator review.'}
    if(-not $Context.Boot.Known -or $Context.Boot.Identifier -notmatch '^\{[0-9a-fA-F]{8}(-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}\}$'){throw 'The current Windows boot entry could not be verified.'}
    if(-not $r.BitLocker.Known -or $r.BitLocker.ProtectionOn){throw 'Encryption protection is active or unknown. Boot changes are blocked; no encryption protection was suspended.'}
    if($Enable){
        if(-not $r.Pending.Known -or $r.Pending.Required){throw 'Restart Windows to finish pending system changes before enabling Memory Integrity.'}
        $vbsRunning=$r.DeviceGuard.Known -and $r.DeviceGuard.VbsStatus -eq 2
        $hvciRunning=$vbsRunning -and @($r.DeviceGuard.Running) -contains 2
        if(-not $vbsRunning -and (-not $r.Cpu.Known -or -not $r.Cpu.VirtualizationFirmware -or -not $r.Cpu.Slat)){throw 'Enable CPU virtualization in BIOS and recheck; no Windows settings were changed.'}
        if(-not $r.Firmware.Known -or -not $r.Firmware.Uefi -or -not $r.Firmware.SecureBootKnown -or -not $r.Firmware.SecureBoot){throw 'UEFI and Secure Boot need to be enabled before the Valorant Ready action.'}
        if(-not $r.Components.Known -or -not $r.Components.Present -or -not $r.DeviceGuard.Known){throw 'The required virtualization security components could not be confirmed.'}
        if(-not $hvciRunning -and (-not $r.Compatibility.Known -or $r.Compatibility.ConflictCount -ne 0)){throw 'Memory Integrity driver compatibility needs review before enabling it.'}
        if(-not $r.Registry.bootId.Known -or -not $r.Registry.bootId.Exists -or $r.Registry.bootId.Kind -ne 'DWord'){throw 'The Memory Integrity boot recovery safeguard could not be prepared.'}
    }
}

function New-TaC9VbsPlan {
    param([ValidateSet('Disable','Enable')][string]$Mode,[switch]$IncludeServices)
    $context=Get-TaC9VbsContext
    $enable=$Mode -eq 'Enable'
    Assert-TaC9VbsContext $context $enable
    $registry=New-Object Collections.Generic.List[object]
    $definitions=@(Get-TaC9VbsDefinitions)
    $platform=@(foreach($d in $definitions|Where-Object Id -in @('platform','policyPlatform')){(Get-TaC9VcRegistry $d.Path $d.Name).Value})
    foreach($d in $definitions){
        if(-not $enable -and $null -eq $d.Off){continue}
        $before=Get-TaC9VcRegistry $d.Path $d.Name
        if(-not $before.Known -or ($before.Exists -and $before.Kind -ne 'DWord')){throw "Unexpected security value type: $($d.Name)"}
        if($d.Id -in @('vbs','hvci') -and $before.Exists -and [int]$before.Value -notin @(0,1)){throw 'Unrecognized virtualization setting.'}
        $value=if($enable){$d.On}else{$d.Off}
        if($d.Id -in @('platform','policyPlatform')){$value=if($platform -contains 3){3}else{1}}
        if($d.Id -eq 'enabledBootId'){$value=[int]$context.Raw.Registry.bootId.Value}
        $registry.Add([pscustomobject]@{Id=$d.Id;Path=$d.Path;Name=$d.Name;Before=$before;After=[pscustomobject]@{Known=$true;Exists=$true;Kind='DWord';Value=[int]$value}})
    }
    $boot=@(foreach($name in @('hypervisorlaunchtype','vsmlaunchtype')){
        $before=$context.Boot.Elements.$name
        if($before.Exists -isnot [bool] -or ($before.Exists -and $before.Value -notin @(0,1))){throw 'Unexpected hypervisor boot state.'}
        [pscustomobject]@{Name=$name;Before=$before;After=[pscustomobject]@{Exists=$true;Value=$(if($enable){1}else{0})}}
    })
    $services=@(if($IncludeServices){foreach($name in Get-TaC9VbsServiceNames){
        $before=Get-TaC9VcRegistry "HKLM:\SYSTEM\CurrentControlSet\Services\$name" 'Start'
        if(-not $before.Exists){continue}
        if(-not $before.Known -or $before.Kind -ne 'DWord' -or $before.Value -notin @(2,3,4)){throw 'Unexpected virtualization service state.'}
        if($enable -and $before.Value -ne 4){continue}
        [pscustomobject]@{Name=$name;Before=$before;Target=$(if($enable){3}else{4})}
    }})
    [pscustomobject]@{Schema=1;Mode=$Mode;BootIdentifier=$context.Boot.Identifier;Registry=@($registry.ToArray());Boot=$boot;Services=$services}
}

function Assert-TaC9VbsPlan {
    param($Plan)
    if($Plan.Schema -ne 1 -or $Plan.Mode -notin @('Disable','Enable') -or $Plan.BootIdentifier -notmatch '^\{[0-9a-fA-F]{8}(-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}\}$'){throw 'Invalid virtualization snapshot.'}
    $definitions=@(Get-TaC9VbsDefinitions)
    $expected=if($Plan.Mode -eq 'Disable'){@($definitions|Where-Object {$null -ne $_.Off})}else{$definitions}
    if(@($Plan.Registry).Count -ne $expected.Count -or @($Plan.Boot).Count -ne 2){throw 'Incomplete virtualization snapshot.'}
    $seen=@{}
    foreach($op in $Plan.Registry){
        $d=@($expected|Where-Object Id -eq $op.Id)
        if($d.Count -ne 1 -or $seen.ContainsKey($op.Id) -or $op.Path -ne $d[0].Path -or $op.Name -ne $d[0].Name){throw 'Out-of-scope security registry target.'}
        $seen[$op.Id]=$true
        foreach($state in @($op.Before,$op.After)){
            if($state.Known -isnot [bool] -or -not $state.Known -or $state.Exists -isnot [bool] -or ($state.Exists -and ($state.Kind -ne 'DWord' -or $state.Value -isnot [int] -or $state.Value -lt 0))){throw 'Invalid security registry snapshot state.'}
        }
        if($op.Before.Exists){
            $allowedBefore=switch($op.Id){
                'policyHvci' {@(0,2)}
                {$_ -in @('platform','policyPlatform')} {@(0,1,3)}
                'safeguard' {@(0,1,2)}
                'enabledBootId' {@([int]$op.Before.Value)}
                default {@(0,1)}
            }
            if($op.Before.Value -notin $allowedBefore){throw 'Unrecognized saved security value.'}
        }
        $desired=if($Plan.Mode -eq 'Disable'){$d[0].Off}else{$d[0].On}
        if($op.Id -in @('platform','policyPlatform')){if($op.After.Value -notin @(1,3) -or ($op.Before.Exists -and $op.Before.Value -eq 3 -and $op.After.Value -ne 3)){throw 'A stronger platform security requirement cannot be weakened.'}}
        elseif($op.Id -ne 'enabledBootId' -and $op.After.Value -ne $desired){throw 'Invalid security target value.'}
        if(-not $op.After.Exists){throw 'Security target value must be explicit.'}
    }
    $seen=@{}
    foreach($op in $Plan.Boot){
        if($op.Name -notin @('hypervisorlaunchtype','vsmlaunchtype') -or $seen.ContainsKey($op.Name)){throw 'Out-of-scope boot target.'}
        $seen[$op.Name]=$true
        foreach($state in @($op.Before,$op.After)){if($state.Exists -isnot [bool] -or ($state.Exists -and ($state.Value -isnot [int] -or $state.Value -notin @(0,1)))){throw 'Invalid boot snapshot.'}}
        if(-not $op.After.Exists -or $op.After.Value -ne $(if($Plan.Mode -eq 'Enable'){1}else{0})){throw 'Invalid boot target value.'}
    }
    $seen=@{}
    foreach($op in @($Plan.Services)){
        if($op.Name -notin @(Get-TaC9VbsServiceNames) -or $seen.ContainsKey($op.Name) -or $op.Target -ne $(if($Plan.Mode -eq 'Enable'){3}else{4})){throw 'Out-of-scope virtualization service.'}
        $seen[$op.Name]=$true
        if(-not $op.Before.Known -or -not $op.Before.Exists -or $op.Before.Kind -ne 'DWord' -or $op.Before.Value -notin @(2,3,4)){throw 'Invalid virtualization service backup.'}
    }
}

function Set-TaC9VbsBoot {
    param([string]$Identifier,[string]$Name,$State)
    if($Name -notin @('hypervisorlaunchtype','vsmlaunchtype') -or $Identifier -notmatch '^\{[0-9a-fA-F]{8}(-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}\}$'){throw 'Unauthorized boot change.'}
    $current=Get-TaC9VbsBoot
    if(-not $current.Known -or $current.Identifier -ne $Identifier){throw 'The current Windows loader changed; boot settings were not written.'}
    if(-not $State.Exists -and -not $current.Elements.$Name.Exists){return}
    $arguments=if(-not $State.Exists){"/deletevalue $Identifier $Name"}else{
        if($State.Value -notin @(0,1)){throw 'Invalid boot value.'}
        "/set $Identifier $Name " + $(if($State.Value -eq 1){'Auto'}else{'Off'})
    }
    $result=Invoke-TaC9VcProcess (Join-Path $env:WINDIR 'System32\bcdedit.exe') $arguments 25
    if($result.ExitCode -ne 0){throw 'Windows rejected the virtualization boot setting.'}
    $after=Get-TaC9VbsBoot
    if($after.Identifier -ne $Identifier -or [bool]$after.Elements.$Name.Exists -ne [bool]$State.Exists -or ($State.Exists -and $after.Elements.$Name.Value -ne $State.Value)){throw 'Virtualization boot readback failed.'}
}

function Set-TaC9VbsPlan {
    param($Plan,[bool]$Restore=$false)
    Assert-TaC9VbsPlan $Plan
    $context=Get-TaC9VbsContext
    $enable=if($Restore){@($Plan.Registry|Where-Object {$_.Id -in @('vbs','hvci') -and $_.Before.Exists -and $_.Before.Value -eq 1}).Count -gt 0}else{$Plan.Mode -eq 'Enable'}
    Assert-TaC9VbsContext $context $enable
    if($context.Boot.Identifier -ne $Plan.BootIdentifier){throw 'The Windows loader no longer matches this backup.'}
    if(-not $Restore -and $Plan.Mode -eq 'Enable'){
        $bootId=@($Plan.Registry|Where-Object Id -eq 'enabledBootId')
        if($bootId.Count -ne 1 -or $bootId[0].After.Value -ne $context.Raw.Registry.bootId.Value){throw 'Windows restarted after the plan was saved; rerun the prerequisite checks.'}
    }
    foreach($op in $Plan.Registry){Set-TaC9VcRegistry $op.Path $op.Name $(if($Restore){$op.Before}else{$op.After})}
    foreach($op in $Plan.Boot){Set-TaC9VbsBoot $Plan.BootIdentifier $op.Name $(if($Restore){$op.Before}else{$op.After})}
    foreach($op in @($Plan.Services)){
        $start=if($Restore){$op.Before.Value}else{$op.Target}
        $mode=@{2='auto';3='demand';4='disabled'}[[int]$start]
        $result=Invoke-TaC9VcProcess (Join-Path $env:WINDIR 'System32\sc.exe') ("config $($op.Name) start= $mode") 20
        if($result.ExitCode -ne 0 -or (Get-TaC9VcRegistry "HKLM:\SYSTEM\CurrentControlSet\Services\$($op.Name)" 'Start').Value -ne $start){throw 'Virtualization service readback failed.'}
    }
    [pscustomobject]@{Verified=$true;RestartRequired=$true}
}

function Get-TaC9VbsReport {
    $c=Get-TaC9VbsContext
    $r=$c.Raw
    $vbs=Get-TaC9VcRegistry 'HKLM:\SYSTEM\CurrentControlSet\Control\DeviceGuard' 'EnableVirtualizationBasedSecurity'
    $hvci=Get-TaC9VcRegistry 'HKLM:\SYSTEM\CurrentControlSet\Control\DeviceGuard\Scenarios\HypervisorEnforcedCodeIntegrity' 'Enabled'
    $configured=$vbs.Known -and $vbs.Value -eq 1 -and $hvci.Known -and $hvci.Value -eq 1
    foreach($pair in @(@('policyVbs',1),@('policyHvci',2))){$policy=$r.Registry[$pair[0]];$configured=$configured -and $policy.Known -and (-not $policy.Exists -or $policy.Value -eq $pair[1])}
    foreach($name in @('hypervisorlaunchtype','vsmlaunchtype')){$configured=$configured -and $c.Boot.Known -and $c.Boot.Elements.$name.Exists -and $c.Boot.Elements.$name.Value -eq 1}
    $running=$r.DeviceGuard.Known -and $r.DeviceGuard.VbsStatus -eq 2 -and @($r.DeviceGuard.Running) -contains 2
    $notes=New-Object Collections.Generic.List[string]
    if(-not $running -and (-not $r.Cpu.Known -or -not $r.Cpu.VirtualizationFirmware)){$notes.Add('CPU virtualization needs checking in BIOS.')}
    if(-not $r.Firmware.SecureBootKnown -or -not $r.Firmware.SecureBoot){$notes.Add('Secure Boot needs checking in BIOS.')}
    if(-not $r.Tpm.Known -or -not $r.Tpm.Present -or -not $r.Tpm.Ready -or -not $r.Tpm.Version2){$notes.Add('TPM 2.0 readiness needs checking.')}
    if(-not $r.Compatibility.Known -or $r.Compatibility.ConflictCount -gt 0){$notes.Add('Memory Integrity driver compatibility needs review.')}
    if($configured -and -not $running){$notes.Add('Restart and recheck. Configured values do not prove these protections are running.')}
    if(-not $configured){$notes.Add('Windows virtualization settings are not all configured on.')}
    $message=if($configured -and $running){'Windows reports VBS and Memory Integrity running.'}elseif($configured){'Windows settings are configured on; running state is not confirmed.'}else{'Windows virtualization requirements are not all configured on.'}
    [pscustomobject]@{Configured=[bool]$configured;Running=[bool]$running;RunningStateKnown=[bool]$r.DeviceGuard.Known;Notes=@($notes.ToArray());Message=$message;GameLaunchVerified=$false}
}

function Get-TaC9VbsBackupRoot {
    param([ValidateSet('Toolbox','Install')][string]$Owner='Toolbox')
    $root=Join-Path $env:ProgramData ("TaC9\VirtualizationProfiles\$Owner")
    if(Test-Path -LiteralPath $root){
        if((Get-Item -LiteralPath $root -Force).Attributes -band [IO.FileAttributes]::ReparsePoint){throw 'Linked backup directories are not allowed.'}
    }else{[IO.Directory]::CreateDirectory($root)|Out-Null}
    $acl=New-Object Security.AccessControl.DirectorySecurity
    $acl.SetAccessRuleProtection($true,$false)
    foreach($sid in @('S-1-5-18','S-1-5-32-544')){
        $rule=New-Object Security.AccessControl.FileSystemAccessRule((New-Object Security.Principal.SecurityIdentifier($sid)),'FullControl','ContainerInherit,ObjectInherit','None','Allow')
        $acl.AddAccessRule($rule)
    }
    Set-Acl -LiteralPath $root -AclObject $acl -ErrorAction Stop
    $root
}

function Invoke-TaC9VbsProfile {
    param([ValidateSet('Enable','Disable','Check','Restore')][string]$Mode,[ValidateSet('Toolbox','Install')][string]$Owner='Toolbox')
    if($Mode -eq 'Check'){return (Get-TaC9VbsReport)}
    Assert-TaC9VcAdmin
    $root=Get-TaC9VbsBackupRoot $Owner
    $identity=Get-TaC9VcIdentity
    if($Mode -eq 'Restore'){
        $folders=@(Get-ChildItem -LiteralPath $root -Directory -ErrorAction Stop|Where-Object {$_.Name -match '^\d{8}T\d{9}Z-[0-9a-f]{32}$'}|Sort-Object Name -Descending)
        if($folders.Count -eq 0){throw 'No virtualization settings backup is available.'}
        $folder=$folders[0].FullName
        if($folders[0].Attributes -band [IO.FileAttributes]::ReparsePoint){throw 'Linked restore records are not allowed.'}
        $file=Join-Path $folder 'snapshot.json'
        $record=Read-TaC9VcEnvelope $file
        if($record.Schema -ne 1 -or [string]::IsNullOrWhiteSpace([string]$record.Identity.machineGuid) -or $record.Identity.machineGuid -ne $identity.machineGuid -or $record.Identity.windowsDirectory -ne $identity.windowsDirectory){throw 'The virtualization backup belongs to another Windows installation.'}
        if(-not(Test-Path -LiteralPath (Join-Path $folder 'attempted'))){throw 'This backup does not record an attempted change.'}
        $null=Set-TaC9VbsPlan $record.Plan $true
        $result=[pscustomobject]@{Verified=$true;RestartRequired=$true;Message='Previous Windows virtualization settings restored. Restart and recheck.'}
    }else{
        $plan=New-TaC9VbsPlan -Mode $Mode -IncludeServices
        Assert-TaC9VbsPlan $plan
        $folder=Join-Path $root ([DateTime]::UtcNow.ToString('yyyyMMddTHHmmssfffZ')+'-'+[guid]::NewGuid().ToString('N'))
        [IO.Directory]::CreateDirectory($folder)|Out-Null
        $file=Join-Path $folder 'snapshot.json'
        Write-TaC9VcAtomic $file ([pscustomobject]@{Schema=1;Identity=$identity;Plan=$plan})
        $saved=Read-TaC9VcEnvelope $file
        Assert-TaC9VbsPlan $saved.Plan
        [IO.File]::WriteAllText((Join-Path $folder 'attempted'),'1')
        $null=Set-TaC9VbsPlan $saved.Plan
        $result=[pscustomobject]@{Verified=$true;RestartRequired=$true;Message=$(if($Mode -eq 'Enable'){'Windows hypervisor, VBS and Memory Integrity configured on. Restart, then use Check status; Valorant launch is not verified.'}else{'Windows hypervisor, VBS and Memory Integrity configured off. Restart required; BIOS, TPM and Secure Boot were not changed.'})}
    }
    Write-TaC9VcAtomic (Join-Path $folder 'result.json') $result
    return $result
}

# This adapter is injected before the private engine's unused WinForms loop.
# Premium commands complete here and exit, so no former TaC9 interface exists
# in the user-facing execution path.
function Get-TaC9PremiumPersonalPreferences {
    $root = if ([string]::IsNullOrWhiteSpace($env:ProgramData)) { Join-Path $env:LOCALAPPDATA 'TaC9\PersonalSettings' } else { Join-Path $env:ProgramData 'TaC9\PersonalSettings' }
    $path = Join-Path $root 'premium-preferences.json'
    $preferences = [ordered]@{ windowsSearch='Disable'; priority='42'; adobe=$false; valorant=$null; securityEdition=(Test-TaC9SecurityEdition) }
    try { $preferences.priority = [string](Get-TaC9PersonalWin32PriorityTarget) } catch {}
    try {
        $service = Get-CimInstance -ClassName Win32_Service -Filter "Name='WSearch'" -ErrorAction Stop
        if ($service -and [string]$service.StartMode -ne 'Disabled') { $preferences.windowsSearch = 'Enable' }
    } catch {}
    try {
        $runnerRoots = @($LogsDir, (Join-Path $env:LOCALAPPDATA 'TaC9\ProtectedRuntime'), (Join-Path $env:ProgramData 'TaC9\WindowsRuntime')) |
            Where-Object { $_ -and (Test-Path -LiteralPath $_ -PathType Container) } | Select-Object -Unique
        $latestRunner = $runnerRoots | ForEach-Object {
            Get-ChildItem -LiteralPath $_ -Filter 'TaC9_PERSONAL_SETTINGS_PROFILE_*.ps1' -File -Recurse -ErrorAction SilentlyContinue
        } | Sort-Object LastWriteTimeUtc -Descending | Select-Object -First 1
        if ($latestRunner) {
            $runnerText = [IO.File]::ReadAllText($latestRunner.FullName)
            if ($runnerText -match "TAC9_ADOBE_COMPATIBILITY_MODE\s*=\s*'([01])'") { $preferences.adobe = ($Matches[1] -eq '1') }
        }
    } catch {}
    try {
        if (Test-Path -LiteralPath $path -PathType Leaf) {
            $saved = [IO.File]::ReadAllText($path) | ConvertFrom-Json -ErrorAction Stop
            if ([string]$saved.windowsSearch -in @('Enable','Disable')) { $preferences.windowsSearch = [string]$saved.windowsSearch }
            if ([string]$saved.priority -in @('38','42')) { $preferences.priority = [string]$saved.priority }
            $preferences.adobe = [bool]$saved.adobe
            if ($saved.PSObject.Properties.Name -contains 'valorant' -and $saved.valorant -is [bool]) { $preferences.valorant = $saved.valorant }
        }
    } catch {}
    if ($preferences.securityEdition -and $null -eq $preferences.valorant) { $preferences.valorant = $true }
    return [pscustomobject]$preferences
}

function Save-TaC9PremiumPersonalPreferences {
    param([string]$WindowsSearch, [string]$Priority, [bool]$Adobe, [bool]$Valorant)
    $root = if ([string]::IsNullOrWhiteSpace($env:ProgramData)) { Join-Path $env:LOCALAPPDATA 'TaC9\PersonalSettings' } else { Join-Path $env:ProgramData 'TaC9\PersonalSettings' }
    New-Item -ItemType Directory -Path $root -Force | Out-Null
    $path = Join-Path $root 'premium-preferences.json'
    $temporary = $path + '.tmp'
    [pscustomobject]@{ schema=3; windowsSearch=$WindowsSearch; priority=$Priority; adobe=$Adobe; valorant=$Valorant; savedAt=(Get-Date).ToString('o') } |
        ConvertTo-Json -Depth 4 | Set-Content -LiteralPath $temporary -Encoding UTF8 -Force
    Move-Item -LiteralPath $temporary -Destination $path -Force
}

function Get-TaC9PremiumReviewedPersonalPreferences {
    $root = if ([string]::IsNullOrWhiteSpace($env:ProgramData)) { Join-Path $env:LOCALAPPDATA 'TaC9\ReviewedPersonalSettings' } else { Join-Path $env:ProgramData 'TaC9\ReviewedPersonalSettings' }
    $preferences = [ordered]@{ windowsSearch=$null; valorant=$null; securityEdition=(Test-TaC9SecurityEdition) }
    try {
        $start = Get-ItemPropertyValue -LiteralPath 'HKLM:\SYSTEM\CurrentControlSet\Services\WSearch' -Name Start -ErrorAction Stop
        if ($start -eq 4) { $preferences.windowsSearch='Disable' }
        elseif ($start -in @(2,3)) { $preferences.windowsSearch='Enable' }
    } catch {}
    try {
        $path = Join-Path $root 'premium-preferences.json'
        if (Test-Path -LiteralPath $path -PathType Leaf) {
            $saved = [IO.File]::ReadAllText($path) | ConvertFrom-Json -ErrorAction Stop
            if ($saved.PSObject.Properties.Name -contains 'windowsSearch' -and [string]$saved.windowsSearch -in @('Enable','Disable')) { $preferences.windowsSearch=[string]$saved.windowsSearch }
            if ($saved.PSObject.Properties.Name -contains 'valorant' -and $saved.valorant -is [bool]) { $preferences.valorant = $saved.valorant }
        }
    } catch {}
    if ($preferences.securityEdition -and $null -eq $preferences.valorant) { $preferences.valorant = $true }
    return [pscustomobject]$preferences
}

function Save-TaC9PremiumReviewedPersonalPreferences {
    param([bool]$Valorant,[ValidateSet('Enable','Disable')][string]$WindowsSearch='Enable')
    $root = if ([string]::IsNullOrWhiteSpace($env:ProgramData)) { Join-Path $env:LOCALAPPDATA 'TaC9\ReviewedPersonalSettings' } else { Join-Path $env:ProgramData 'TaC9\ReviewedPersonalSettings' }
    New-Item -ItemType Directory -Path $root -Force | Out-Null
    $path = Join-Path $root 'premium-preferences.json'
    $temporary = $path + '.tmp'
    [pscustomobject]@{ schema=2; profile='ReviewedPersonalSettingsV2'; windowsSearch=$WindowsSearch; valorant=$Valorant; savedAt=(Get-Date).ToString('o') } |
        ConvertTo-Json -Depth 4 | Set-Content -LiteralPath $temporary -Encoding UTF8 -Force
    Move-Item -LiteralPath $temporary -Destination $path -Force
}

function Get-TaC9PremiumWindowsCatalogCachePath {
    $root = Join-Path $env:ProgramData 'TaC9\Cache'
    New-Item -ItemType Directory -Path $root -Force | Out-Null
    return (Join-Path $root 'windows-catalog-standalone-cleanup-v2.json')
}

function Read-TaC9PremiumWindowsCatalogCache {
    try {
        $path = Get-TaC9PremiumWindowsCatalogCachePath
        if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { return $null }
        if (((Get-Date) - (Get-Item -LiteralPath $path).LastWriteTime).TotalMinutes -gt 5) { return $null }
        return @((Get-Content -LiteralPath $path -Raw -Encoding UTF8 | ConvertFrom-Json -ErrorAction Stop))
    } catch { return $null }
}

function Save-TaC9PremiumWindowsCatalogCache {
    param([object[]]$Rows)
    try {
        $path = Get-TaC9PremiumWindowsCatalogCachePath
        $temporary = $path + '.tmp'
        @($Rows) | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $temporary -Encoding UTF8 -Force
        Move-Item -LiteralPath $temporary -Destination $path -Force
    } catch {}
}

function Clear-TaC9PremiumWindowsCatalogCache {
    try { Remove-Item -LiteralPath (Get-TaC9PremiumWindowsCatalogCachePath) -Force -ErrorAction SilentlyContinue } catch {}
}

function Resolve-TaC9PremiumWindowsCard {
    param([object]$Order)
    $text=[string]$Order
    if ($text -notmatch '^[1-9][0-9]*$') { throw 'The requested Windows control is invalid.' }
    $number=0
    if (-not [int]::TryParse($text,[ref]$number)) { throw 'The requested Windows control is invalid.' }
    if ($number -eq 6) { throw 'The old Full System Cleanup card was replaced. Open Full System Cleanup in the Windows command center.' }
    $cards=@($script:Items | Where-Object { [int]$_.Order -eq $number })
    if ($cards.Count -ne 1) { throw 'The requested Windows control is not in the Suite.' }
    return $cards[0]
}

function Resolve-TaC9PremiumWindowsProbe {
    param([object]$Order,[object]$ProbeId)
    $card=Resolve-TaC9PremiumWindowsCard $Order
    if (Test-TaC9LiveActionCard ([int]$card.Order)) { throw 'This action does not expose individual settings.' }
    $id=[string]$ProbeId
    if ([string]::IsNullOrWhiteSpace($id) -or $id.Length -gt 256) { throw 'The requested setting is invalid.' }
    Initialize-TaC9LiveManifest
    $probes=@($script:TaC9LiveManifest | Where-Object { [int]$_.Card -eq [int]$card.Order -and [string]$_.Id -ceq $id })
    if ($probes.Count -ne 1 -or @($script:TaC9LiveManifest | Where-Object { [string]$_.Id -ieq $id }).Count -ne 1) { throw 'The requested setting does not belong uniquely to this Windows control.' }
    return $probes[0]
}

function Resolve-TaC9PremiumWindowsCardSelection {
    param([object[]]$Orders)
    $selected=@($Orders | ForEach-Object { Resolve-TaC9PremiumWindowsCard -Order $_ } | Sort-Object Order -Unique)
    if (-not $selected.Count) { throw 'No Windows controls were selected.' }
    if ($selected.Count -gt 1 -and @($selected | Where-Object { [int]$_.Order -eq 38 }).Count) {
        throw 'Apply TaC-_-9 Power Plan (Original) on its own. It cannot run together with other Windows controls.'
    }
    [pscustomobject]@{orders=@($selected | ForEach-Object { [int]$_.Order });items=$selected}
}

function Assert-TaC9PremiumWindowsV2PowerPlan {
    $output=@(& powercfg.exe /getactivescheme 2>&1)
    if ($LASTEXITCODE -ne 0) { throw 'The active power plan could not be checked. This individual V2 operation cannot continue.' }
    $ids=@([regex]::Matches(($output -join "`n"),'[0-9a-fA-F]{8}(?:-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}'))
    if ($ids.Count -ne 1 -or $ids[0].Value -ine 'ff7a1d3e-da0a-4d65-8c24-e3cd43a9ab68') {
        throw 'Activate TaC-_-9 Power Plan V2 before applying or restoring its individual settings. Use Apply whole card to activate V2.'
    }
}

function Set-TaC9PremiumWindowsV2PowerSetting {
    param([ValidateSet('Apply','Restore')][string]$Mode,[object]$Probe,[object]$Entry)
    if ([int]$Probe.Card -ne 7 -or [string]$Probe.Type -ne 'PowerSetting') { throw 'This writer only accepts trusted V2 power settings.' }
    Assert-TaC9PremiumWindowsV2PowerPlan
    $guid='ff7a1d3e-da0a-4d65-8c24-e3cd43a9ab68'
    $ac=if ($Mode -eq 'Apply') { $Probe.AcTarget } else { $Entry.Ac }
    $dc=if ($Mode -eq 'Apply') { $Probe.DcTarget } else { $Entry.Dc }
    foreach ($value in @([pscustomobject]@{argument='/setacvalueindex';value=$ac},[pscustomobject]@{argument='/setdcvalueindex';value=$dc})) {
        if ($null -eq $value.value) { continue }
        # Pin writes to V2 even if another process changes the active plan after the guard.
        $output=@(& powercfg.exe $value.argument $guid ([string]$Probe.SubGroup) ([string]$Probe.Setting) ([int64]$value.value) 2>&1)
        if ($LASTEXITCODE -ne 0) { throw ('Windows did not accept this V2 power value. '+($output -join ' ')) }
    }
    Assert-TaC9PremiumWindowsV2PowerPlan
    $output=@(& powercfg.exe /setactive $guid 2>&1)
    if ($LASTEXITCODE -ne 0) { throw ('Windows could not refresh the active V2 power plan. '+($output -join ' ')) }
}

function Get-TaC9PremiumWindowsBaselineEntry {
    param([object]$Probe,[object]$Baseline)
    if (-not $Baseline -or [string]$Baseline.BaselineKind -eq 'Unavailable' -or -not $Baseline.CapturedAt) { return $null }
    if ($Baseline.ComputerName -and [string]$Baseline.ComputerName -ine $env:COMPUTERNAME) { return $null }
    $entries=@($Baseline.Entries | Where-Object { [string]$_.Id -ieq [string]$Probe.Id })
    if ($entries.Count -ne 1 -or [string]$entries[0].Id -cne [string]$Probe.Id -or [string]$entries[0].Type -cne [string]$Probe.Type -or $entries[0].Exists -isnot [bool]) { return $null }
    $entry=$entries[0]
    switch ([string]$Probe.Type) {
        {$_ -in @('Registry','RegistryAbsent','RegistryToken')} {
            if ($entry.Exists -and [string]$entry.Kind -notin @('DWord','QWord','String','ExpandString','Binary','MultiString')) { return $null }
        }
        'Service' {
            if (-not $entry.Exists -or [string]$entry.StartMode -notin @('Auto','Automatic','Manual','Disabled') -or [string]$entry.State -notin @('Running','Stopped')) { return $null }
            if ((Get-TaC9BaseServiceName ([string]$entry.ActualName)) -ine (Get-TaC9BaseServiceName ([string]$Probe.ServiceName))) { return $null }
        }
        'Bcd' { if ($entry.Exists -and [string]$entry.Value -notmatch '^[A-Za-z0-9_.+-]+$') { return $null } }
        'MpPreference' { if (-not $entry.Exists) { return $null } }
        'PowerSetting' {
            if (-not $entry.Exists -or ($null -eq $entry.Ac -and $null -eq $entry.Dc)) { return $null }
            foreach ($value in @($entry.Ac,$entry.Dc)) { if ($null -ne $value -and ([double]$value -lt 0 -or [double]$value -gt [uint32]::MaxValue -or [double]$value -ne [Math]::Truncate([double]$value))) { return $null } }
        }
        'ActivePowerPlan' { $guid=[guid]::Empty; if (-not $entry.Exists -or -not [guid]::TryParse([string]$entry.Value,[ref]$guid)) { return $null } }
        'MachineEnvironment' { }
        'OptionalFeature' { if (-not $entry.Exists -or [string]$entry.Value -notin @('Enabled','Disabled','DisabledWithPayloadRemoved')) { return $null } }
        'InputDevicePower' {
            if (-not $entry.Exists -or -not @($entry.Value).Count) { return $null }
            foreach ($value in @($entry.Value)) {
                if ([string]$value.Path -notmatch '^HKLM:\\SYSTEM\\CurrentControlSet\\Enum\\(?:USB|HID)\\[^\\.]+\\[^\\.]+\\Device Parameters$' -or [string]$value.ValueName -notin @('SelectiveSuspendEnabled','EnhancedPowerManagementEnabled') -or $value.Exists -isnot [bool]) { return $null }
                if ($value.Exists -and [string]$value.Kind -notin @('DWord','QWord','String','ExpandString','Binary','MultiString')) { return $null }
            }
        }
        'TelemetryTasks' {
            $allowed=@(Get-TaC9TelemetryTaskPaths)
            if (-not $entry.Exists -or -not @($entry.Value).Count) { return $null }
            foreach ($value in @($entry.Value)) { if (($allowed -notcontains ([string]$value.Path+[string]$value.Name)) -or [string]$value.State -notin @('Disabled','Ready','Running','Queued')) { return $null } }
        }
        'IPv6Bindings' {
            if (-not $entry.Exists -or -not @($entry.Value).Count) { return $null }
            foreach ($value in @($entry.Value)) { if ([string]::IsNullOrWhiteSpace([string]$value.Name) -or [string]$value.ComponentID -ine 'ms_tcpip6' -or $value.Enabled -isnot [bool]) { return $null } }
        }
        default { return $null }
    }
    return $entry
}

function Test-TaC9PremiumWindowsTypedValue {
    param([object]$Actual,[object]$Expected,[string]$Kind='')
    if ($Kind -in @('Binary','MultiString')) {
        $left=@($Actual);$right=@($Expected)
        if ($left.Count -ne $right.Count) { return $false }
        for ($index=0;$index -lt $left.Count;$index++) {
            if ($Kind -eq 'Binary') { if ([byte]$left[$index] -ne [byte]$right[$index]) { return $false } }
            elseif ([string]$left[$index] -cne [string]$right[$index]) { return $false }
        }
        return $true
    }
    return (Test-TaC9LiveValueEqual $Actual $Expected $Kind)
}

function Test-TaC9PremiumWindowsBaselineMatches {
    param([object]$Probe,[object]$Expected,[object]$Actual)
    if (-not $Expected -or -not $Actual -or $Actual.Exists -isnot [bool] -or [bool]$Expected.Exists -ne [bool]$Actual.Exists) { return $false }
    if (-not $Expected.Exists) { return $true }
    switch ([string]$Probe.Type) {
        {$_ -in @('Registry','RegistryAbsent','RegistryToken')} {
            return ([string]$Expected.Kind -ieq [string]$Actual.Kind -and (Test-TaC9PremiumWindowsTypedValue $Actual.Value $Expected.Value ([string]$Expected.Kind)))
        }
        'Service' { return ([string]$Actual.ActualName -ieq [string]$Expected.ActualName -and [string]$Actual.StartMode -ieq [string]$Expected.StartMode -and [string]$Actual.State -ieq [string]$Expected.State) }
        'PowerSetting' {
            return (($null -eq $Expected.Ac -or ($null -ne $Actual.Ac -and [int64]$Actual.Ac -eq [int64]$Expected.Ac)) -and ($null -eq $Expected.Dc -or ($null -ne $Actual.Dc -and [int64]$Actual.Dc -eq [int64]$Expected.Dc)))
        }
        'InputDevicePower' {
            foreach ($value in @($Expected.Value)) {
                $found=@($Actual.Value | Where-Object { [string]$_.Path -ieq [string]$value.Path -and [string]$_.ValueName -ieq [string]$value.ValueName })
                if ($found.Count -ne 1 -or [bool]$found[0].Exists -ne [bool]$value.Exists) { return $false }
                if ($value.Exists -and ([string]$found[0].Kind -ine [string]$value.Kind -or -not (Test-TaC9PremiumWindowsTypedValue $found[0].Value $value.Value ([string]$value.Kind)))) { return $false }
            }
            return $true
        }
        'TelemetryTasks' {
            foreach ($value in @($Expected.Value)) {
                $found=@($Actual.Value | Where-Object { [string]$_.Path -ieq [string]$value.Path -and [string]$_.Name -ieq [string]$value.Name })
                if ($found.Count -ne 1 -or ([string]$found[0].State -eq 'Disabled') -ne ([string]$value.State -eq 'Disabled')) { return $false }
            }
            return $true
        }
        'IPv6Bindings' {
            foreach ($value in @($Expected.Value)) {
                $found=@($Actual.Value | Where-Object { [string]$_.Name -ieq [string]$value.Name -and [string]$_.ComponentID -ieq 'ms_tcpip6' })
                if ($found.Count -ne 1 -or [bool]$found[0].Enabled -ne [bool]$value.Enabled) { return $false }
            }
            return $true
        }
        default { return (Test-TaC9LiveValueEqual $Actual.Value $Expected.Value) }
    }
}

function Get-TaC9PremiumWindowsProbeCapabilities {
    param([object]$Probe,[object]$Snapshot,[object]$Baseline)
    $entry=$null
    try { $entry=Get-TaC9PremiumWindowsBaselineEntry $Probe $Baseline } catch { }
    $available=($Snapshot -and [string]$Snapshot.State -in @('Applied','NotApplied','Mixed'))
    [pscustomobject]@{
        canApply=[bool]($available -and [bool]$Probe.CanApply -and [bool]$Snapshot.CanApply -and (-not [bool]$Probe.Reversible -or $null -ne $entry))
        canRestore=[bool]($available -and [bool]$Probe.Reversible -and [bool]$Snapshot.Reversible -and $null -ne $entry)
        entry=$entry
        reason=if (-not $available) { 'The current Windows value is unavailable.' } elseif ([bool]$Probe.Reversible -and $null -eq $entry) { 'No usable first-seen backup is available for this setting.' } else { '' }
    }
}

function Get-TaC9PremiumWindowsCardSettings {
    param([object]$Order)
    $card=Resolve-TaC9PremiumWindowsCard $Order
    Clear-TaC9LiveStateCache
    Initialize-TaC9LiveManifest
    $baseline=Initialize-TaC9LiveBaseline
    $live=Get-TaC9LiveCardState -CardOrder ([int]$card.Order) -NoCache
    $rows=@(foreach ($row in @($live.Probes)) {
        $probe=$row.Probe;$snapshot=$row.Snapshot
        $capabilities=Get-TaC9PremiumWindowsProbeCapabilities $probe $snapshot $baseline
        [pscustomobject]@{
            id=[string]$probe.Id;name=[string]$probe.Name;current=[string]$snapshot.Current;target=[string]$snapshot.Target
            state=[string]$snapshot.State;detail=[string]$snapshot.Detail;note=(@([string]$probe.Note,[string]$capabilities.reason) | Where-Object { $_ }) -join ' '
            canApply=[bool]$capabilities.canApply;canRestore=[bool]$capabilities.canRestore;reversible=[bool]$probe.Reversible
        }
    })
    [pscustomobject]@{
        order=[int]$card.Order;name=[string]$card.Name;state=[string]$live.State;summary=[string]$live.Summary
        baseline=[pscustomobject]@{kind=[string]$baseline.BaselineKind;capturedAt=[string]$baseline.CapturedAt;warning=[string]$baseline.Warning}
        rows=$rows;canApplyCard=$true;canRestoreCard=[bool]@($rows | Where-Object canRestore).Count
    }
}

function Get-TaC9PremiumWindowsRestoreSnapshot {
    param([object]$Probe)
    if ([string]$Probe.Type -notin @('Registry','RegistryAbsent','RegistryToken')) { return (Get-TaC9LiveProbeBaselineRaw -Probe $Probe) }
    # The legacy reader collapses access failures into an absent value. A
    # restore must distinguish an unreadable key from a confirmed absence.
    $key=$null
    try {
        if (-not (Test-Path -LiteralPath ([string]$Probe.Path) -ErrorAction Stop)) {
            return [pscustomobject]@{Id=$Probe.Id;Type=$Probe.Type;Exists=$false;Value=$null;Kind=''}
        }
        $key=Get-Item -LiteralPath ([string]$Probe.Path) -ErrorAction Stop
        $exists=@($key.GetValueNames()) -contains [string]$Probe.ValueName
        [pscustomobject]@{
            Id=$Probe.Id;Type=$Probe.Type;Exists=[bool]$exists
            Value=if ($exists) { $key.GetValue([string]$Probe.ValueName,$null,[Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames) } else { $null }
            Kind=if ($exists) { $key.GetValueKind([string]$Probe.ValueName).ToString() } else { '' }
        }
    } finally { if ($key -is [IDisposable]) { $key.Dispose() } }
}

function Invoke-TaC9PremiumWindowsProbeChange {
    param([ValidateSet('Apply','Restore')][string]$Mode,[object]$Probe)
    Clear-TaC9LiveStateCache
    $baseline=Initialize-TaC9LiveBaseline
    $snapshot=Get-TaC9LiveProbeSnapshot -Probe $probe -NoCache
    $capabilities=Get-TaC9PremiumWindowsProbeCapabilities $probe $snapshot $baseline
    $success=$false;$message=''
    try {
        if ([int]$probe.Card -eq 7) { Assert-TaC9PremiumWindowsV2PowerPlan }
        if ($Mode -eq 'Apply') {
            if (-not $capabilities.canApply) { throw 'This setting cannot be applied individually right now. Check its live state and first-seen backup.' }
            if ([int]$probe.Card -eq 7 -and [string]$probe.Type -eq 'PowerSetting') {
                Set-TaC9PremiumWindowsV2PowerSetting -Mode Apply -Probe $probe
                Clear-TaC9LiveStateCache
                $verified=Get-TaC9LiveProbeSnapshot -Probe $probe -NoCache
                Assert-TaC9PremiumWindowsV2PowerPlan
                if ([string]$verified.State -ne 'Applied') { throw 'Windows did not confirm that this V2 power setting applied.' }
                Write-TaC9LiveAudit ('Applied individual V2 setting: '+[string]$probe.Id)
                $result=[pscustomobject]@{Success=$true}
            } else { $result=Invoke-TaC9LiveProbeApply -Probe $probe }
            if (-not $result -or -not [bool]$result.Success) { throw $(if ($result.Message) { [string]$result.Message } else { 'Windows did not confirm that this setting applied.' }) }
            $success=$true;$message='Setting applied and checked against the current Windows value.'
        } else {
            if (-not $capabilities.canRestore) { throw 'This setting has no usable first-seen value to restore, or its live state is unavailable.' }
            if ([int]$probe.Card -eq 7 -and [string]$probe.Type -eq 'PowerSetting') {
                Set-TaC9PremiumWindowsV2PowerSetting -Mode Restore -Probe $probe -Entry $capabilities.entry
                $result=[pscustomobject]@{Success=$true}
            } else { $result=Invoke-TaC9LiveProbeRestore -Probe $probe }
            if (-not $result -or -not [bool]$result.Success) { throw $(if ($result.Message) { [string]$result.Message } else { 'Windows did not complete this setting restore.' }) }
            Clear-TaC9LiveStateCache
            $actual=Get-TaC9PremiumWindowsRestoreSnapshot -Probe $probe
            if ([int]$probe.Card -eq 7 -and [string]$probe.Type -eq 'PowerSetting') { Assert-TaC9PremiumWindowsV2PowerPlan }
            if (-not (Test-TaC9PremiumWindowsBaselineMatches $probe $capabilities.entry $actual)) { throw 'The restore ran, but the current Windows value does not match its first-seen backup. Review this setting before continuing.' }
            if ([int]$probe.Card -eq 7 -and [string]$probe.Type -eq 'PowerSetting') { Write-TaC9LiveAudit ('Restored individual V2 setting: '+[string]$probe.Id) }
            $success=$true;$message='First-seen value restored and checked against the current Windows value.'
        }
    } catch { $message=$_.Exception.Message }
    [pscustomobject]@{success=$success;message=$message}
}

function Invoke-TaC9PremiumWindowsSetting {
    param([ValidateSet('Apply','Restore')][string]$Mode,[object]$Order,[object]$ProbeId)
    $probe=Resolve-TaC9PremiumWindowsProbe -Order $Order -ProbeId $ProbeId
    $outcome=Invoke-TaC9PremiumWindowsProbeChange -Mode $Mode -Probe $probe
    Clear-TaC9LiveStateCache
    Clear-TaC9PremiumWindowsCatalogCache
    $card=Get-TaC9PremiumWindowsCardSettings -Order $Order
    [pscustomobject]@{success=[bool]$outcome.success;message=[string]$outcome.message;card=$card}
}

function Invoke-TaC9PremiumWindowsCardRestore {
    param([object]$Order)
    $trustedCard=Resolve-TaC9PremiumWindowsCard -Order $Order
    if ([int]$trustedCard.Order -eq 7) { Assert-TaC9PremiumWindowsV2PowerPlan }
    $card=Get-TaC9PremiumWindowsCardSettings -Order $Order
    $eligible=@($card.rows | Where-Object canRestore)
    if ([int]$trustedCard.Order -eq 7) {
        # Restore V2 values before restoring the original active-plan selection.
        $eligible=@($eligible | Sort-Object @{Expression={if ([string](Resolve-TaC9PremiumWindowsProbe -Order $Order -ProbeId $_.id).Type -eq 'ActivePowerPlan') { 1 } else { 0 }}})
    }
    if (-not $eligible.Count) { throw 'This control has no available settings with a usable first-seen backup.' }
    $results=New-Object 'Collections.Generic.List[object]'
    $index=0
    foreach ($row in $eligible) {
        $probe=Resolve-TaC9PremiumWindowsProbe -Order $Order -ProbeId $row.id
        $index++
        Write-TaC9PremiumChildProgress ([int](5+85*$index/[double]$eligible.Count)) 'Restoring first-seen settings' ([string]$probe.Name)
        $outcome=Invoke-TaC9PremiumWindowsProbeChange -Mode Restore -Probe $probe
        $results.Add([pscustomobject]@{id=[string]$probe.Id;name=[string]$probe.Name;success=[bool]$outcome.success;message=[string]$outcome.message})
    }
    Clear-TaC9LiveStateCache
    Clear-TaC9PremiumWindowsCatalogCache
    $updated=Get-TaC9PremiumWindowsCardSettings -Order $Order
    $updated | Add-Member -NotePropertyName restoreResults -NotePropertyValue @($results.ToArray())
    $failed=@($results | Where-Object { -not $_.success }).Count
    $ok=$results.Count-$failed
    $skipped=$card.rows.Count-$eligible.Count
    $message=if ($failed) { "$ok setting(s) restored and checked; $failed could not be confirmed. Review their current values." } else { "$ok first-seen setting(s) restored and checked against Windows." }
    if ($skipped) { $message+=" $skipped unavailable or non-reversible setting(s) were left unchanged." }
    [pscustomobject]@{success=($failed -eq 0);message=$message;card=$updated}
}

$script:TaC9PremiumSupportArea = 'Windows'
$premiumAction = Get-TaC9PremiumAction
if (-not [string]::IsNullOrWhiteSpace($premiumAction)) {
    $exitCode = 0
    try {
        $request = Read-TaC9PremiumRequest
        if ($premiumAction -notlike 'query-*' -and $premiumAction -ne 'open-logs') { Clear-TaC9PremiumWindowsCatalogCache }
        Write-TaC9PremiumChildProgress 2 'Windows engine ready' 'Loading saved choices, live settings, and protected operation definitions.'

        switch ($premiumAction) {
            'query-preferences' {
                Write-TaC9PremiumResult $true 'Windows preferences loaded.' (Get-TaC9WindowsPreferences) 0
            }
            'set-preference' {
                if ($request.id -isnot [string] -or [string]::IsNullOrWhiteSpace($request.id) -or $request.choice -isnot [string] -or [string]::IsNullOrWhiteSpace($request.choice)) {
                    throw 'Choose a Windows preference and one of its available options.'
                }
                $outcome = Set-TaC9WindowsPreference -Id $request.id -Choice $request.choice
                $exitCode = if ($outcome.success -eq $true) { 0 } else { 12 }
                Write-TaC9PremiumResult ($exitCode -eq 0) ([string]$outcome.message) $outcome $exitCode
            }
            'query-startup-apps' {
                Write-TaC9PremiumResult $true 'Startup apps loaded.' (Get-TaC9StartupApps) 0
            }
            'query-scheduled-tasks' {
                Write-TaC9PremiumResult $true 'Scheduled tasks loaded.' (Get-TaC9ScheduledTasks) 0
            }
            { $_ -in @('set-startup-app','set-scheduled-task') } {
                if ($request.id -isnot [string] -or [string]::IsNullOrWhiteSpace($request.id) -or $request.enabled -isnot [bool]) {
                    throw 'Select an entry and choose Enable or Disable.'
                }
                if ($premiumAction -eq 'set-startup-app') {
                    $outcome = Set-TaC9StartupApp -Id $request.id -Enabled $request.enabled
                } else {
                    $outcome = Set-TaC9ScheduledTask -Id $request.id -Enabled $request.enabled
                }
                $exitCode = if ($outcome.success -eq $true) { 0 } else { 12 }
                Write-TaC9PremiumResult ($exitCode -eq 0) ([string]$outcome.message) $outcome $exitCode
            }
            'query-personal-tweaks' {
                $catalog = Get-TaC9RpsTweakCatalog
                Write-TaC9PremiumResult $true 'Personal Settings tweaks loaded.' $catalog 0
            }
            { $_ -in @('apply-personal-tweak','undo-personal-tweak') } {
                if ($request.id -isnot [string] -or [string]::IsNullOrWhiteSpace($request.id)) {
                    throw 'Choose a Personal Settings tweak first.'
                }
                $mode = if ($premiumAction -eq 'apply-personal-tweak') { 'Apply' } else { 'Undo' }
                Write-TaC9PremiumChildProgress 25 'Personal Settings tweak' 'Checking the selected setting and its recorded state.'
                $outcome = Invoke-TaC9RpsTweak -Id $request.id -Mode $mode
                $exitCode = if ($outcome.success -eq $true) { 0 } else { 12 }
                Write-TaC9PremiumResult ($exitCode -eq 0) ([string]$outcome.message) $outcome $exitCode
            }
            'query-valorant-check' {
                $report = Get-TaC9ValorantCheckReport
                Write-TaC9PremiumResult $true ([string]$report.summary) $report 0
            }
            { $_ -in @('valorant-repair','valorant-restore') } {
                $progress = {
                    param($percent,$stage,$detail,$state)
                    Write-TaC9PremiumChildProgress $percent $stage $detail $state
                }
                $outcome = if ($premiumAction -eq 'valorant-repair') {
                    Invoke-TaC9ValorantWindowsRepair -ProgressCallback $progress
                } else {
                    Invoke-TaC9ValorantWindowsRestore -ProgressCallback $progress
                }
                $exitCode = if ($outcome.success) { 0 } else { 12 }
                Write-TaC9PremiumResult ([bool]$outcome.success) ([string]$outcome.message) $outcome $exitCode
            }
            'query-cleanup-scan' {
                $report=Get-TaC9CleanupWorkspaceScan -LogRoot (Join-Path $LogsDir 'Cleanup')
                Write-TaC9PremiumResult $true 'Cleanup scan finished. Select the items you want to remove.' $report 0
            }
            'cleanup-open-folder' {
                $outcome=Open-TaC9CleanupWorkspaceFolder -ScanId ([string]$request.scanId) -CategoryId ([string]$request.categoryId) -LogRoot (Join-Path $LogsDir 'Cleanup')
                Write-TaC9PremiumResult $true 'The selected cleanup location opened.' $outcome 0
            }
            'cache-cleanup' {
                throw 'Open the Cleanup category, scan your PC, and select the items to clean.'
            }
            'cleanup-recommended-personal' {
                if ($request.confirmRecommendedMaintenance -isnot [bool] -or -not $request.confirmRecommendedMaintenance) { throw 'Open Personal Settings and confirm Recommended Cleanup before removing files.' }
                Write-TaC9PremiumChildProgress 3 'Recommended Cleanup' 'Scanning current cleanup categories.'
                $outcome=Invoke-TaC9PersonalRecommendedCleanup -LogRoot (Join-Path $LogsDir 'Cleanup') -OnProgress {
                    param($percent,$detail,$state,$step,$total)
                    Write-TaC9PremiumChildProgress $percent 'Recommended Cleanup' $detail $state $step $total
                }
                $exitCode=[int]$outcome.ExitCode
                Write-TaC9PremiumResult $outcome.Success $outcome.Message $outcome $exitCode
            }
            'cleanup-selected' {
                if ($request.confirmCleanup -isnot [bool] -or -not $request.confirmCleanup) { throw 'Review and confirm the selected cleanup before running it.' }
                if (-not ($request.PSObject.Properties.Name -contains 'scanId') -or -not ($request.PSObject.Properties.Name -contains 'selectedIds')) { throw 'Scan your PC and select cleanup categories first.' }
                $confirmRecycle=$request.PSObject.Properties.Name -contains 'confirmRecycleBin' -and $request.confirmRecycleBin -is [bool] -and $request.confirmRecycleBin
                $confirmShaders=$request.PSObject.Properties.Name -contains 'confirmShaderReset' -and $request.confirmShaderReset -is [bool] -and $request.confirmShaderReset
                $confirmDeep=$request.PSObject.Properties.Name -contains 'confirmDeepCleanup' -and $request.confirmDeepCleanup -is [bool] -and $request.confirmDeepCleanup
                $outcome=Invoke-TaC9CleanupWorkspace -ScanId ([string]$request.scanId) -SelectedIds @($request.selectedIds) -ConfirmRecycleBin $confirmRecycle -ConfirmShaderReset $confirmShaders -ConfirmDeepCleanup $confirmDeep -LogRoot (Join-Path $LogsDir 'Cleanup') -OnProgress {
                    param($percent,$detail,$state,$step,$total)
                    Write-TaC9PremiumChildProgress $percent 'Cleanup' $detail $state $step $total
                }
                $exitCode=[int]$outcome.ExitCode
                Write-TaC9PremiumResult ([bool]$outcome.Success) ([string]$outcome.Message) $outcome $exitCode
            }
            'query-card-settings' {
                $card=Get-TaC9PremiumWindowsCardSettings -Order $request.order
                Write-TaC9PremiumResult $true 'Individual Windows settings loaded from the current system state.' $card 0
            }
            { $_ -in @('apply-setting','restore-setting') } {
                $mode=if ($premiumAction -eq 'apply-setting') { 'Apply' } else { 'Restore' }
                $outcome=Invoke-TaC9PremiumWindowsSetting -Mode $mode -Order $request.order -ProbeId $request.probeId
                $exitCode=if ($outcome.success) { 0 } else { 12 }
                Write-TaC9PremiumResult ([bool]$outcome.success) ([string]$outcome.message) $outcome.card $exitCode
            }
            'query-catalog' {
                $cached = Read-TaC9PremiumWindowsCatalogCache
                if ($cached -and $cached.Count -gt 0) {
                    Write-TaC9PremiumResult $true 'Windows controls loaded from the recent verified system scan.' @($cached | Where-Object { [int]$_.order -ne 6 }) 0
                } else {
                    $rows = foreach ($item in @($script:Items | Where-Object { [int]$_.Order -ne 6 } | Sort-Object Order)) {
                        $live = $null
                        try { $live = Get-TaC9LiveCardState -CardOrder ([int]$item.Order) } catch {}
                        [pscustomobject]@{
                            order = [int]$item.Order
                            category = [string]$item.Category
                            name = [string]$item.Name
                            description = [string]$item.Desc
                            selected = [bool](Get-TaC9ToggleState ([int]$item.Order))
                            soloOnly = [bool]$item.SoloOnly
                            state = if ($live) { [string]$live.State } else { 'Unavailable' }
                            summary = if ($live) { [string]$live.Summary } else { 'Live state unavailable.' }
                            reversible = ([int]$item.Order -ne 38 -and -not (Test-TaC9LiveActionCard ([int]$item.Order)))
                        }
                    }
                    Save-TaC9PremiumWindowsCatalogCache -Rows @($rows)
                    Write-TaC9PremiumResult $true 'Windows controls loaded from a new verified system scan.' @($rows) 0
                }
            }
            'query-services' {
                Clear-TaC9LiveStateCache
                $rows = foreach ($service in @($script:TaC9ServiceProfile | Sort-Object DisplayName, Name)) {
                    $snapshot = Get-TaC9LiveServiceSnapshot -ServiceItem $service
                    [pscustomobject]@{
                        name = [string]$service.Name
                        displayName = [string]$service.DisplayName
                        targetStartMode = [string]$service.StartMode
                        targetState = [string]$service.State
                        selected = [bool](Get-TaC9ServiceToggleState ([string]$service.Name))
                        liveState = [string]$snapshot.State
                        current = [string]$snapshot.Current
                        actualName = [string]$snapshot.ActualName
                    }
                }
                Write-TaC9PremiumResult $true 'Service targets loaded.' @($rows) 0
            }
            'query-registry' {
                $rows = foreach ($tweak in @($script:TaC9AdvancedRegistryTweaks)) {
                    $saved = Get-TaC9AdvancedRegistryState -TweakId ([string]$tweak.Id)
                    $live = $null
                    try { $live = Get-TaC9AdvancedRegistryLiveChoice -Tweak $tweak } catch {}
                    [pscustomobject]@{
                        id = [string]$tweak.Id
                        name = [string]$tweak.Name
                        description = [string]$tweak.Desc
                        recommended = [string]$tweak.Recommended
                        reboot = [bool]$tweak.Reboot
                        options = @($tweak.Options | ForEach-Object { [pscustomobject]@{ label=[string]$_.Label; value=[string]$_.Value } })
                        savedLabel = if ($saved) { [string]$saved.Label } else { '' }
                        savedValue = if ($saved) { [string]$saved.Value } else { '' }
                        liveValue = if ($live) { [string]$live.Value } else { '' }
                        liveLabel = if ($live) { [string]$live.Label } else { '' }
                    }
                }
                Write-TaC9PremiumResult $true 'Advanced registry controls loaded.' @($rows) 0
            }
            'query-personal' {
                $latest = $null
                try { $latest = Get-TaC9ReviewedPersonalBackup } catch {}
                $preferences = Get-TaC9PremiumReviewedPersonalPreferences
                Write-TaC9PremiumResult $true 'Personal Settings loaded.' ([pscustomobject]@{
                    profile = 'ReviewedPersonalSettingsV2'
                    windowsSearch = [string]$preferences.windowsSearch
                    valorant = $preferences.valorant
                    securityEdition = [bool]$preferences.securityEdition
                    backupAvailable = ($null -ne $latest)
                    backupPath = if ($latest) { [string]$latest.Path } else { '' }
                }) 0
            }
            'apply-cards' {
                $selection=Resolve-TaC9PremiumWindowsCardSelection -Orders @($request.orders)
                $orders=@($selection.orders)
                $selected=@($selection.items)
                foreach ($item in @($script:Items)) { Set-TaC9ToggleState ([int]$item.Order) ($orders -contains [int]$item.Order) }
                $retained = Join-Path $LogsDir ('TaC9_PREMIUM_WINDOWS_' + (Get-Date -Format 'yyyyMMdd_HHmmss') + '.progress')
                $runner = New-TaC9ApplySelectedScript -ProgressPath $retained -SelectedItems $selected -RunLabel 'Premium Windows Controls'
                if (-not $runner) { throw 'The Windows apply runner could not be created.' }
                $process = Start-TaC9ApplyProcessHidden -RunnerPath $runner
                $exitCode = Wait-TaC9PremiumProcess -Process $process -RetainedProgressPath $retained -StartStage 'Applying Windows controls' -StartDetail ("Applying {0} selected control(s) with validated backups and verification." -f $selected.Count)
                if ($exitCode -ne 0) { throw "The Windows runner exited with code $exitCode." }
                Write-TaC9PremiumResult $true ("Applied {0} Windows control(s)." -f $selected.Count) ([pscustomobject]@{ applied=$selected.Count; orders=$orders }) 0
            }
            'restore-card' {
                $outcome=Invoke-TaC9PremiumWindowsCardRestore -Order $request.order
                $exitCode=if ($outcome.success) { 0 } else { 12 }
                Write-TaC9PremiumResult ([bool]$outcome.success) ([string]$outcome.message) $outcome.card $exitCode
            }
            'apply-services' {
                $names = @($request.names | ForEach-Object { [string]$_ })
                $selected = @($script:TaC9ServiceProfile | Where-Object { $names -contains [string]$_.Name })
                if ($selected.Count -lt 1) { throw 'No services were selected.' }
                foreach ($service in @($script:TaC9ServiceProfile)) { Set-TaC9ServiceToggleState ([string]$service.Name) ($names -contains [string]$service.Name) }
                $searchChoice = [string]$request.windowsSearch
                $search = @($selected | Where-Object { [string]$_.Name -eq 'WSearch' } | Select-Object -First 1)
                if ($search.Count -gt 0 -and $searchChoice -eq 'Enable') { $search[0].StartMode='Auto'; $search[0].State='Running' }
                if ($search.Count -gt 0 -and $searchChoice -eq 'Disable') { $search[0].StartMode='Disabled'; $search[0].State='Stopped' }
                $retained = Join-Path $LogsDir ('TaC9_PREMIUM_SERVICES_' + (Get-Date -Format 'yyyyMMdd_HHmmss') + '.progress')
                $runner = New-TaC9ServicesRunner -SelectedServices $selected -CreateRestorePoint $true -RunLabel 'Premium_Services' -ProgressPath $retained
                if (-not $runner) { throw 'The services runner could not be created.' }
                $exitCode = Start-TaC9PremiumPowerShellRunner -RunnerPath $runner -RetainedProgressPath $retained
                if ($exitCode -ne 0) { throw "The services runner exited with code $exitCode." }
                Write-TaC9PremiumResult $true ("Applied {0} protected service target(s)." -f $selected.Count) ([pscustomobject]@{ applied=$selected.Count }) 0
            }
            'service-control' {
                $name = [string]$request.name
                $mode = ([string]$request.mode).Trim()
                $service = @($script:TaC9ServiceProfile | Where-Object { [string]$_.Name -ieq $name } | Select-Object -First 1)
                if ($service.Count -lt 1) { throw 'The requested service is not part of the protected TaC9 profile.' }
                if ((Test-TaC9BlockedAsusService $service[0]) -or (Test-TaC9ProtectedDualPcStreamingService $service[0])) { throw 'This service is protected from direct changes.' }
                if ($mode -notin @('Enable','Manual','Disable','Profile')) { throw 'The requested service mode is invalid.' }
                $copy = [pscustomobject]@{ Name=[string]$service[0].Name; DisplayName=[string]$service[0].DisplayName; StartMode=[string]$service[0].StartMode; State=[string]$service[0].State }
                if ($mode -eq 'Enable') { $copy.StartMode='Auto'; $copy.State='Running' }
                elseif ($mode -eq 'Manual') { $copy.StartMode='Manual'; $copy.State='Any' }
                elseif ($mode -eq 'Disable') {
                    if (($script:TaC9UpdateProtectedServices -contains (Get-TaC9BaseServiceName $copy.Name)) -or $copy.Name -match '^(WlanSvc|WFDSConMgrSvc|mpssvc|WinDefend|WdNisSvc|SecurityHealthService|wscsvc|Sense)$') { throw 'TaC9 protects this Windows dependency from being disabled.' }
                    $copy.StartMode='Disabled'; $copy.State='Stopped'
                }
                $retained = Join-Path $LogsDir ('TaC9_PREMIUM_SERVICE_' + ($copy.Name -replace '[^A-Za-z0-9_-]','_') + '.progress')
                $runner = New-TaC9ServicesRunner -SelectedServices @($copy) -CreateRestorePoint $false -RunLabel ('Premium_' + $copy.Name) -ProgressPath $retained
                if (-not $runner) { throw 'The single-service runner could not be created.' }
                $exitCode = Start-TaC9PremiumPowerShellRunner -RunnerPath $runner -RetainedProgressPath $retained
                if ($exitCode -ne 0) { throw "The service runner exited with code $exitCode." }
                Write-TaC9PremiumResult $true ("{0} updated to {1}." -f $copy.DisplayName, $mode) $copy 0
            }
            'apply-registry' {
                $id = [string]$request.id
                $value = [string]$request.value
                $tweak = @($script:TaC9AdvancedRegistryTweaks | Where-Object { [string]$_.Id -ieq $id } | Select-Object -First 1)
                if ($tweak.Count -lt 1) { throw 'The requested advanced registry control was not found.' }
                $option = @($tweak[0].Options | Where-Object { [string]$_.Value -eq $value } | Select-Object -First 1)
                if ($option.Count -lt 1) { throw 'The requested advanced registry value is not allowed.' }
                $runner = New-TaC9AdvancedRegistryRunner -TweakId $id -ChoiceLabel ([string]$option[0].Label) -ChoiceValue $value
                if (-not $runner) { throw 'The advanced registry runner could not be created.' }
                $exitCode = Start-TaC9PremiumPowerShellRunner -RunnerPath $runner
                if ($exitCode -ne 0) { throw "The registry runner exited with code $exitCode." }
                Set-TaC9AdvancedRegistryState -TweakId $id -Label ([string]$option[0].Label) -Value $value
                Write-TaC9PremiumResult $true ("{0} applied. Restart is recommended." -f [string]$tweak[0].Name) ([pscustomobject]@{ id=$id; value=$value; label=[string]$option[0].Label }) 0
            }
            'apply-personal' {
                if ($request.confirmRecommendedMaintenance -isnot [bool] -or -not $request.confirmRecommendedMaintenance) { throw 'Reopen Personal Settings and review the updated preset before applying it.' }
                $valorant = Resolve-TaC9ValorantChoice -Request $request -SecurityEdition (Test-TaC9SecurityEdition) -AllowProfileSelection
                $search=[string]$request.windowsSearch
                if ($search -notin @('Enable','Disable')) { throw 'Choose Enable or Disable for Windows Search before applying Personal Settings.' }
                $retained = Join-Path $LogsDir ('TaC9_PREMIUM_REVIEWED_PERSONAL_' + (Get-Date -Format 'yyyyMMdd_HHmmss') + '.progress')
                $runner = New-TaC9ReviewedPersonalSettingsRunner -ProgressPath $retained -ValorantCompatible $valorant -WindowsSearchChoice $search
                if (-not $runner) { throw 'The Personal Settings runner could not be created.' }
                $process = Start-TaC9ApplyProcessHidden -RunnerPath $runner
                $exitCode = Wait-TaC9PremiumProcess -Process $process -RetainedProgressPath $retained -StartStage 'Applying Personal Settings' -StartDetail 'Saving a separate backup before applying the reviewed settings.'
                if ($exitCode -ne 0) { throw "Personal Settings exited with code $exitCode. Check the activity log before retrying." }
                Save-TaC9PremiumReviewedPersonalPreferences -Valorant $valorant -WindowsSearch $search
                $message = 'Personal Settings run finished. Review the activity log for skipped settings and pending changes, then restart Windows to finish applying the profile.'
                if ($valorant) { $message += ' VALORANT compatibility mode was selected; game launch has not been tested.' }
                Write-TaC9PremiumResult $true $message ([pscustomobject]@{ profile='ReviewedPersonalSettingsV2'; valorant=$valorant; windowsSearch=$search }) 0
            }
            'restore-personal' {
                $latest = Get-TaC9ReviewedPersonalBackup
                if (-not $latest -or -not (Test-Path -LiteralPath ([string]$latest.Path) -PathType Leaf)) { throw 'No validated Personal Settings backup is available.' }
                $retained = Join-Path $LogsDir ('TaC9_PREMIUM_REVIEWED_PERSONAL_RESTORE_' + (Get-Date -Format 'yyyyMMdd_HHmmss') + '.progress')
                $runner = New-TaC9ReviewedPersonalRestoreRunner -SnapshotPath ([string]$latest.Path) -ProgressPath $retained
                if (-not $runner) { throw 'The Personal Settings restore runner could not be created.' }
                $process = Start-TaC9ApplyProcessHidden -RunnerPath $runner
                $exitCode = Wait-TaC9PremiumProcess -Process $process -RetainedProgressPath $retained -StartStage 'Restoring Personal Settings' -StartDetail 'Restoring and verifying the reviewed profile backup.'
                if ($exitCode -ne 0) { throw "Personal Settings restore exited with code $exitCode. Check the activity log." }
                Write-TaC9PremiumResult $true 'Personal Settings restore run finished. Review the activity log and restart Windows to finish pending changes. Deleted Recall snapshots cannot be recovered by restoring settings.' ([pscustomobject]@{ profile='ReviewedPersonalSettingsV2'; backup=[string]$latest.Path }) 0
            }
            'open-logs' {
                $supportRoot = Open-TaC9PremiumSupportLogs -Area 'Windows'
                Write-TaC9PremiumResult $true 'Support-safe Windows activity logs opened.' ([pscustomobject]@{ path=$supportRoot; redacted=$true }) 0
            }
            default {
                $repairOrders = @{ 'repair-full'=17; 'dism'=18; 'sfc'=19 }
                if (-not $repairOrders.ContainsKey($premiumAction)) { throw "Unknown Windows premium action: $premiumAction" }
                $order = [int]$repairOrders[$premiumAction]
                $item = @($script:Items | Where-Object { [int]$_.Order -eq $order } | Select-Object -First 1)
                if ($item.Count -lt 1) { throw 'The Windows repair definition is missing.' }
                $retained = Join-Path $LogsDir ('TaC9_PREMIUM_REPAIR_' + $order + '_' + (Get-Date -Format 'yyyyMMdd_HHmmss') + '.progress')
                $runner = New-TaC9ApplySelectedScript -ProgressPath $retained -SelectedItems @($item[0]) -RunLabel ([string]$item[0].Name)
                if (-not $runner) { throw 'The Windows repair runner could not be created.' }
                $repairStartedUtc = [datetime]::UtcNow
                $process = Start-TaC9ApplyProcessHidden -RunnerPath $runner
                $exitCode = Wait-TaC9PremiumProcess -Process $process -RetainedProgressPath $retained -StartStage ([string]$item[0].Name) -StartDetail 'Waiting for the real Windows servicing process and live percentage.'
                $repairReport = Get-TaC9PremiumWindowsRepairReport -Order $order -ProgressPath $retained -LogsDirectory $LogsDir -NotBeforeUtc $repairStartedUtc -WaitForResultMilliseconds 8000
                $repairReport = Complete-TaC9PremiumWindowsRepairReport -Report $repairReport -RunnerExitCode $exitCode
                if (-not $repairReport.completed -or -not $repairReport.healthy) {
                    Write-TaC9PremiumResult $false $repairReport.summary $repairReport 13
                    $exitCode = 13
                } else {
                    Write-TaC9PremiumResult $true $repairReport.summary $repairReport 0
                    $exitCode = 0
                }
            }
        }
        if ($exitCode -eq 0) {
            if ($premiumAction -in @('query-valorant-check','valorant-repair','valorant-restore')) {
                $detail = if ($premiumAction -eq 'query-valorant-check') { [string]$report.summary } else { [string]$outcome.message }
                Write-TaC9PremiumChildProgress 100 'VALORANT check finished' $detail
            } else {
                Write-TaC9PremiumChildProgress 100 'Verified complete' 'The Windows engine finished and returned control to the premium workspace.'
            }
        }
    } catch {
        $exitCode = if ($exitCode -ne 0) { $exitCode } else { 12 }
        $failureMessage = $_.Exception.Message
        $failureData = $null
        if ($premiumAction -in @('valorant-repair','valorant-restore')) {
            $currentReport = $null
            try { $currentReport = Get-TaC9ValorantCheckReport } catch {}
            $failureData = [pscustomobject]@{success=$false;message=$failureMessage;report=$currentReport;restartRequired=($null -ne $currentReport -and $currentReport.restartRequired);failures=@($failureMessage)}
        }
        Write-TaC9PremiumChildProgress 100 'Operation needs attention' $failureMessage
        Write-TaC9PremiumResult $false $failureMessage $failureData $exitCode
    }
    exit $exitCode
}
exit 4

$form = New-Object TaC9FlickerFreeForm
try { $form.Icon = [System.Drawing.Icon]::ExtractAssociatedIcon([Environment]::GetCommandLineArgs()[0]) } catch {}
# V58_START_ON_TOP_WINDOWS: open you app on top, then release TopMost so other tools can overlay when needed.
try { $form.TopMost = $true } catch {}
$form.Text = "TaC-_-9s Opti App"
$form.MinimumSize = Sz 1180 760
$form.Size = Sz 1600 1000
$form.WindowState = "Maximized"
$form.StartPosition = "CenterScreen"
$form.BackColor = $script:TaC9Dark
$form.AutoScaleMode = [System.Windows.Forms.AutoScaleMode]::Dpi
Set-BackgroundImageSafe $form
try {
    [TaC9BgPainterV19]::RootControl = $form
    [TaC9BgPainterV19]::BackgroundSource = $form.BackgroundImage
} catch {}
Enable-DoubleBuffer $form
# V9_NO_FLICKER_WINDOWS_LAYOUT
try { Enable-TaC9DoubleBuffer $form } catch {}
try { $form.SetStyle([System.Windows.Forms.ControlStyles]::ResizeRedraw, $true) } catch {}


function New-TaC9TitleHeaderBox {
    $paths = @(
        (Join-Path $AppRoot "Assets\TaC9_Title_Header.jpg"),
        (Join-Path $AppRoot "TaC9_Title_Header.jpg")
    )
    $imgPath = $paths | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
    $pb = New-Object System.Windows.Forms.PictureBox
    $pb.Dock = [System.Windows.Forms.DockStyle]::Fill
    $pb.BackColor = [System.Drawing.Color]::Black
    $pb.SizeMode = [System.Windows.Forms.PictureBoxSizeMode]::StretchImage
    if ($imgPath) {
        try { $pb.Image = [System.Drawing.Image]::FromFile($imgPath) } catch {}
    }
    return $pb
}

# Full-screen scalable overlay
$main = New-Object System.Windows.Forms.TableLayoutPanel
$main.Dock = [System.Windows.Forms.DockStyle]::Fill
$main.BackColor = [System.Drawing.Color]::Transparent
$main.ColumnCount = 2
$main.RowCount = 3
$main.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle([System.Windows.Forms.SizeType]::Absolute, 245))) | Out-Null
$main.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle([System.Windows.Forms.SizeType]::Percent, 100))) | Out-Null
$main.RowStyles.Add((New-Object System.Windows.Forms.RowStyle([System.Windows.Forms.SizeType]::Absolute, 520))) | Out-Null
$main.RowStyles.Add((New-Object System.Windows.Forms.RowStyle([System.Windows.Forms.SizeType]::Percent, 100))) | Out-Null
$main.RowStyles.Add((New-Object System.Windows.Forms.RowStyle([System.Windows.Forms.SizeType]::Absolute, 62))) | Out-Null
$form.Controls.Add($main)

$header = New-Object System.Windows.Forms.Panel
$header.Dock = [System.Windows.Forms.DockStyle]::Fill
$header.BackColor = [System.Drawing.Color]::Transparent
$main.Controls.Add($header, 0, 0)
$main.SetColumnSpan($header, 2)
$script:WindowsTitleHeader = $null  # V7: no separate title picture; fullscreen background contains the title

$script:WindowsHeaderTitle = New-Object System.Windows.Forms.PictureBox
$script:WindowsHeaderTitle.BackColor = [System.Drawing.Color]::Transparent
$script:WindowsHeaderTitle.SizeMode = [System.Windows.Forms.PictureBoxSizeMode]::Zoom
$script:WindowsHeaderTitle.Size = Sz 1300 112
$script:WindowsHeaderTitle.Anchor = "Top"
$script:WindowsHeaderTitle.TabStop = $false
$titleWordmarkCandidates = @(
    (Join-Path $AssetsDir "TaC9_Windows_Header_Wordmark.png"),
    (Join-Path $AppRoot "Assets\TaC9_Windows_Header_Wordmark.png")
)
foreach ($titleWordmarkPath in $titleWordmarkCandidates) {
    if (-not (Test-Path -LiteralPath $titleWordmarkPath -PathType Leaf)) { continue }
    $sourceTitleWordmark = $null
    try {
        $sourceTitleWordmark = [System.Drawing.Image]::FromFile($titleWordmarkPath)
        $script:WindowsHeaderTitle.Image = New-Object System.Drawing.Bitmap -ArgumentList $sourceTitleWordmark
        break
    } catch {
    } finally {
        if ($sourceTitleWordmark -ne $null) { try { $sourceTitleWordmark.Dispose() } catch {} }
    }
}
$header.Controls.Add($script:WindowsHeaderTitle)

function New-TaC9WindowsHeaderEmblem {
    $pb = New-Object System.Windows.Forms.PictureBox
    $pb.BackColor = [System.Drawing.Color]::Transparent
    $pb.SizeMode = [System.Windows.Forms.PictureBoxSizeMode]::Zoom
    $pb.Size = Sz 96 96
    $pb.TabStop = $false
    $emblemCandidates = @(
        (Join-Path $AssetsDir "TaC9_Emblem.png"),
        (Join-Path $AppRoot "Assets\TaC9_Emblem.png"),
        (Join-Path $AppRoot "..\..\Assets\TaC9_Emblem.png")
    )
    foreach ($emblemPath in $emblemCandidates) {
        if (-not (Test-Path -LiteralPath $emblemPath -PathType Leaf)) { continue }
        $sourceImage = $null
        try {
            $sourceImage = [System.Drawing.Image]::FromFile($emblemPath)
            $pb.Image = New-Object System.Drawing.Bitmap -ArgumentList $sourceImage
            break
        } catch {
        } finally {
            if ($sourceImage -ne $null) { try { $sourceImage.Dispose() } catch {} }
        }
    }
    return $pb
}

$script:WindowsHeaderEmblemLeft = New-TaC9WindowsHeaderEmblem
$script:WindowsHeaderEmblemRight = New-TaC9WindowsHeaderEmblem
$header.Controls.Add($script:WindowsHeaderEmblemLeft)
$header.Controls.Add($script:WindowsHeaderEmblemRight)

function New-TaC9HeaderApplyButton {
    param([string]$Text,[string]$Mode)
    $b = New-Object System.Windows.Forms.Button
    $b.Text = $Text
    $b.Font = FontT 9.4 ([System.Drawing.FontStyle]::Bold)
    $b.ForeColor = $script:TaC9Yellow
    $b.BackColor = [System.Drawing.Color]::FromArgb(3,5,9)
    $b.FlatStyle = "Flat"
    $b.FlatAppearance.BorderColor = [System.Drawing.Color]::FromArgb(255,202,28)
    $b.FlatAppearance.BorderSize = 2
    $b.Size = Sz 292 40
    $b.Anchor = "Top,Right"
    $b.Tag = $Mode
    $b.Add_Click({
        switch ([string]$this.Tag) {
            "Cleanup" { Invoke-TaC9FullSystemCleanup }
            "Personal" { Invoke-TaC9PersonalSettingsProfile }
            default { Invoke-TaC9ApplySelectedTweaks }
        }
    })
    return $b
}

$applyAll = New-TaC9HeaderApplyButton "APPLY SELECTED CARDS" "Selected"
$applyCleanup = New-TaC9HeaderApplyButton "FULL SYSTEM CLEANUP" "Cleanup"
$applyPersonal = New-TaC9HeaderApplyButton "TaC-_-9s PERSONAL SETTINGS" "Personal"
$header.Controls.Add($applyAll)
$header.Controls.Add($applyCleanup)
$header.Controls.Add($applyPersonal)
function Update-TaC9HeaderApplyButtons {
    try {
        $gap = 10
        $headerW = [Math]::Max(640, [int]$header.ClientSize.Width)
        $headerH = [Math]::Max(185, [int]$header.ClientSize.Height)

        # The three primary actions are always one centered command group.
        $w = [Math]::Min(300, [Math]::Max(210, [int](($headerW - 72 - ($gap * 2)) / 3)))
        $buttonTotalW = ($w * 3) + ($gap * 2)
        $buttonX = [Math]::Max(12, [int](($headerW - $buttonTotalW) / 2))
        $buttonY = [Math]::Max(137, $headerH - 48)
        foreach ($b in @($applyAll,$applyCleanup,$applyPersonal)) { $b.Width = $w; $b.Height = 40 }
        $applyAll.Left = $buttonX; $applyAll.Top = $buttonY
        $applyCleanup.Left = $buttonX + $w + $gap; $applyCleanup.Top = $buttonY
        $applyPersonal.Left = $buttonX + (($w + $gap) * 2); $applyPersonal.Top = $buttonY

        # Center one title group with the same Opti App emblem on both sides.
        $emblemSize = 112
        $emblemGap = 18
        $outerMargin = 26
        $titleW = [Math]::Min(1300, [Math]::Max(620, $headerW - (($emblemSize + $emblemGap) * 2) - ($outerMargin * 2)))
        $titleH = 112
        $brandTotalW = $titleW + (($emblemSize + $emblemGap) * 2)
        $brandX = [Math]::Max(8, [int](($headerW - $brandTotalW) / 2))
        $brandBottomY = [Math]::Max(123, $buttonY - 14)
        $brandY = [Math]::Max(5, [int](($brandBottomY - $emblemSize) / 2))
        $titleY = $brandY + [int](($emblemSize - $titleH) / 2)

        $script:WindowsHeaderEmblemLeft.SetBounds($brandX, $brandY, $emblemSize, $emblemSize)
        $script:WindowsHeaderTitle.SetBounds($brandX + $emblemSize + $emblemGap, $titleY, $titleW, $titleH)
        $script:WindowsHeaderEmblemRight.SetBounds($brandX + $emblemSize + $emblemGap + $titleW + $emblemGap, $brandY, $emblemSize, $emblemSize)

        $script:WindowsHeaderTitle.BringToFront()
        $script:WindowsHeaderEmblemLeft.BringToFront()
        $script:WindowsHeaderEmblemRight.BringToFront()
        foreach ($b in @($applyAll,$applyCleanup,$applyPersonal)) { $b.BringToFront() }
    } catch {}
}
$header.Add_Resize({ Update-TaC9HeaderApplyButtons })
Update-TaC9HeaderApplyButtons

function Update-TaC9WindowsTopSafeLayout {
    try {
        if ($form -eq $null -or $main -eq $null) { return }
        $clientH = [Math]::Max(760, [int]$form.ClientSize.Height)
        # V7: top/title is part of the fullscreen 16:9 background. Keep tweak cards below it.
        $topSafe = [Math]::Min(245, [Math]::Max(185, [int]($clientH * 0.22)))
        $main.RowStyles[0].Height = $topSafe
        if ($header -ne $null) { $header.BackColor = [System.Drawing.Color]::Transparent }
        if ($script:WindowsTitleHeader -ne $null) { $script:WindowsTitleHeader.Visible = $false }
    } catch {}
}
$form.Add_Resize({ try { [TaC9BgPainterV19]::InvalidateCache() } catch {}; Update-TaC9WindowsTopSafeLayout })
Update-TaC9WindowsTopSafeLayout

$sideShell = New-Object System.Windows.Forms.TableLayoutPanel
$sideShell.Dock = [System.Windows.Forms.DockStyle]::Fill
$sideShell.BackColor = [System.Drawing.Color]::FromArgb(3, 3, 5)
$sideShell.ColumnCount = 1
$sideShell.RowCount = 2
# V40: categories are larger and stretch down close to the emblem.
# The emblem row stays big, but the category section uses the space above it cleanly.
$sideShell.RowStyles.Add((New-Object System.Windows.Forms.RowStyle([System.Windows.Forms.SizeType]::Absolute, 560))) | Out-Null
$sideShell.RowStyles.Add((New-Object System.Windows.Forms.RowStyle([System.Windows.Forms.SizeType]::Absolute, 225))) | Out-Null
$main.Controls.Add($sideShell, 0, 1)

# V38: framed category section with a TaC9 yellow outline. The inner FlowLayoutPanel has AutoScroll off to remove the ugly scroll bars.
$categoryFrame = New-Object System.Windows.Forms.Panel
$categoryFrame.Dock = [System.Windows.Forms.DockStyle]::Fill
$categoryFrame.Padding = New-Object System.Windows.Forms.Padding(6,6,6,6)
$categoryFrame.BackColor = [System.Drawing.Color]::FromArgb(4, 4, 6)
$categoryFrame.Margin = New-Object System.Windows.Forms.Padding(3,3,6,6)
$categoryFrame.Add_Paint({
    try {
        $r = New-Object System.Drawing.Rectangle(0, 0, ([Math]::Max(1, $this.Width - 1)), ([Math]::Max(1, $this.Height - 1)))
        $pen = New-Object System.Drawing.Pen($script:TaC9Yellow, 2)
        $_.Graphics.DrawRectangle($pen, $r)
        $pen.Dispose()
    } catch {}
})
$sideShell.Controls.Add($categoryFrame, 0, 0)

$sidebar = New-Object TaC9StableFlowPanelV18
$sidebar.Dock = [System.Windows.Forms.DockStyle]::Fill
$sidebar.BackColor = [System.Drawing.Color]::FromArgb(4, 4, 6)
$sidebar.FlowDirection = [System.Windows.Forms.FlowDirection]::TopDown
$sidebar.WrapContents = $false
$sidebar.AutoScroll = $false
$sidebar.Padding = New-Object System.Windows.Forms.Padding(0,0,0,0)
$categoryFrame.Controls.Add($sidebar)

$script:WindowsEmblem = New-Object System.Windows.Forms.PictureBox
$script:WindowsEmblem.Dock = [System.Windows.Forms.DockStyle]::Fill
$script:WindowsEmblem.BackColor = [System.Drawing.Color]::Transparent
$script:WindowsEmblem.SizeMode = [System.Windows.Forms.PictureBoxSizeMode]::Zoom
# V40: transparent circular emblem asset removes the black square; minimal padding makes it bigger.
$script:WindowsEmblem.Padding = New-Object System.Windows.Forms.Padding(2,2,2,2)
$emblemCandidates = @(
    (Join-Path $AssetsDir "TaC9_Emblem.png"),
    (Join-Path $AppRoot "Assets\TaC9_Emblem.png"),
    (Join-Path $AppRoot "..\..\Assets\TaC9_Emblem.png")
)
foreach ($ep in $emblemCandidates) {
    try { if (Test-Path -LiteralPath $ep) { $script:WindowsEmblem.Image = [System.Drawing.Image]::FromFile($ep); break } } catch {}
}
$sideShell.Controls.Add($script:WindowsEmblem, 0, 1)

$cardsOuter = New-Object TaC9BackgroundPanelV19
$cardsOuter.Dock = [System.Windows.Forms.DockStyle]::Fill
try { $cardsOuter.OverlayAlpha = 28 } catch {}
$cardsOuter.BackColor = [System.Drawing.Color]::FromArgb(4, 10, 24)
$main.Controls.Add($cardsOuter, 1, 1)

$cards = New-Object TaC9BackgroundFlowPanelV19
$cards.Dock = [System.Windows.Forms.DockStyle]::Fill
try { $cards.OverlayAlpha = 24 } catch {}
$cards.BackColor = [System.Drawing.Color]::FromArgb(4, 10, 24)
$cards.AutoScroll = $true
$cards.TabStop = $true
$cards.FlowDirection = [System.Windows.Forms.FlowDirection]::TopDown
$cards.WrapContents = $false
$cards.Padding = New-Object System.Windows.Forms.Padding(12,10,12,10)
$cardsOuter.Controls.Add($cards)
try { $cards.Add_MouseEnter({ try { $cards.Focus() | Out-Null } catch {} }) } catch {}
try {
    foreach ($c in @($main,$header,$sideShell,$categoryFrame,$sidebar,$script:WindowsEmblem,$cardsOuter,$cards)) {
        Enable-DoubleBuffer $c
        Enable-TaC9DoubleBuffer $c
    }
} catch {}

$status = New-Object System.Windows.Forms.TextBox
$script:TaC9MainStatusControl = $status
$status.Dock = [System.Windows.Forms.DockStyle]::Fill
$status.ReadOnly = $true
$status.BackColor = [System.Drawing.Color]::FromArgb(4, 4, 6)
$status.ForeColor = $script:TaC9Text
$status.Font = FontT 10 ([System.Drawing.FontStyle]::Bold)
$status.Text = "Safety: first Windows tweak auto-creates ONE restore point for this extracted app folder. After that, solo tweaks and Apply runs do NOT create extra restore points. Selected = will run, Skipped = ignored."
$main.Controls.Add($status, 0, 2)
$main.SetColumnSpan($status, 2)

function Style-NavButton {
    param([System.Windows.Forms.Button]$b,[bool]$Active=$false)
    $b.FlatStyle = "Flat"
    $b.UseVisualStyleBackColor = $false
    $b.Font = FontT 10 ([System.Drawing.FontStyle]::Bold)
    $b.ForeColor = $script:TaC9Text
    $b.Cursor = [System.Windows.Forms.Cursors]::Hand
    $b.FlatAppearance.BorderSize = 2
    $b.FlatAppearance.MouseOverBackColor = [System.Drawing.Color]::FromArgb(30,24,4)
    $b.FlatAppearance.MouseDownBackColor = [System.Drawing.Color]::FromArgb(45,34,2)
    if ($Active) {
        $b.BackColor = [System.Drawing.Color]::FromArgb(3,5,9)
        $b.FlatAppearance.BorderColor = $script:TaC9Yellow
    } else {
        $b.BackColor = [System.Drawing.Color]::FromArgb(3,5,9)
        $b.FlatAppearance.BorderColor = $script:TaC9Yellow
    }
}

function Add-TaC9CardGlass {
    param([System.Windows.Forms.Control]$Control)
    try { $Control.BorderStyle = [System.Windows.Forms.BorderStyle]::None } catch {}
    # V19 cards paint their own background crop + glass overlay for smooth scrolling.
    if ($Control.GetType().Name -eq 'TaC9GlassPanelV19') { return }
    try {
        $Control.Add_Paint({
            try {
                $g = $_.Graphics
                $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
                $r = New-Object System.Drawing.Rectangle(0, 0, ([Math]::Max(1, $this.Width - 1)), ([Math]::Max(1, $this.Height - 1)))
                $fill = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(172, 4, 4, 6))
                $g.FillRectangle($fill, $r)
                $fill.Dispose()
                $bluePen = New-Object System.Drawing.Pen([System.Drawing.Color]::FromArgb(210, 0, 96, 255), 1)
                $g.DrawRectangle($bluePen, $r)
                $bluePen.Dispose()
                $goldPen = New-Object System.Drawing.Pen([System.Drawing.Color]::FromArgb(185, 255, 213, 45), 2)
                $g.DrawLine($goldPen, 0, 0, $this.Width, 0)
                $goldPen.Dispose()
            } catch {}
        })
    } catch {}
}


function Update-TaC9CategoryButtonLayout {
    try {
        $buttons = @($sidebar.Controls | Where-Object { $_ -is [System.Windows.Forms.Button] })
        if ($buttons.Count -le 0) { return }

        # V40: fill the left category section down to just above the emblem.
        # No scrollbars: row/button heights are calculated from the available space.
        $totalShellH = [Math]::Max(620, [int]$sideShell.ClientSize.Height)
        $emblemH = [Math]::Max(210, [Math]::Min(285, [int]($totalShellH * 0.30)))
        $catH = [Math]::Max(455, $totalShellH - $emblemH - 6)

        # Keep categories from stealing the whole side panel on very tall windows.
        $maxCatH = [Math]::Max(500, [int]($totalShellH * 0.76))
        if ($catH -gt $maxCatH) { $catH = $maxCatH }
        $emblemH = [Math]::Max(210, $totalShellH - $catH - 6)

        try {
            if ($sideShell.RowStyles.Count -ge 2) {
                $sideShell.RowStyles[0].SizeType = [System.Windows.Forms.SizeType]::Absolute
                $sideShell.RowStyles[0].Height = [single]$catH
                $sideShell.RowStyles[1].SizeType = [System.Windows.Forms.SizeType]::Absolute
                $sideShell.RowStyles[1].Height = [single]$emblemH
            }
        } catch {}

        $usableH = [Math]::Max(360, $categoryFrame.ClientSize.Height - 14)
        $h = [int][Math]::Floor(($usableH - ($buttons.Count * 3)) / $buttons.Count)
        if ($h -gt 38) { $h = 38 }
        if ($h -lt 26) { $h = 26 }

        $w = [Math]::Max(146, $sidebar.ClientSize.Width - 4)
        foreach ($btn in $buttons) {
            $btn.Width = $w
            $btn.Height = $h
            $btn.Margin = New-Object System.Windows.Forms.Padding(2,2,2,1)
            try {
                if ($h -le 27) { $btn.Font = FontT 8.2 ([System.Drawing.FontStyle]::Bold) }
                elseif ($h -le 32) { $btn.Font = FontT 8.8 ([System.Drawing.FontStyle]::Bold) }
                else { $btn.Font = FontT 9.4 ([System.Drawing.FontStyle]::Bold) }
            } catch {}
        }

        try { $categoryFrame.Invalidate() } catch {}
        try { $sidebar.Invalidate() } catch {}
        try { $script:WindowsEmblem.Invalidate() } catch {}
    } catch {}
}
try { $sidebar.Add_Resize({ Update-TaC9CategoryButtonLayout }) } catch {}
try { $categoryFrame.Add_Resize({ Update-TaC9CategoryButtonLayout }) } catch {}

function Write-TaC9SidebarUiError {
    param([System.Management.Automation.ErrorRecord]$ErrorRecord)

    $logPath = Join-Path $LogsDir ("TaC9_UI_SIDEBAR_ERROR_" + (Get-Date -Format 'yyyyMMdd_HHmmss') + '.log')
    try {
        New-Item -ItemType Directory -Path $LogsDir -Force | Out-Null
        @(
            'TaC9 Windows Optimization App - sidebar UI error'
            ('Time: ' + (Get-Date).ToString('o'))
            ('Category: ' + [string]$script:CurrentCategory)
            ('Message: ' + [string]$ErrorRecord.Exception.Message)
            ('Exception: ' + [string]$ErrorRecord.Exception.GetType().FullName)
            ('Position: ' + [string]$ErrorRecord.InvocationInfo.PositionMessage)
            ('Stack: ' + [string]$ErrorRecord.ScriptStackTrace)
        ) | Set-Content -LiteralPath $logPath -Encoding UTF8 -Force
    } catch {}
    return $logPath
}

function Set-TaC9MainStatusText {
    param([string]$Text)

    $control = $script:TaC9MainStatusControl
    if ($null -eq $control) { return }
    if ($control -isnot [System.Windows.Forms.Control]) {
        throw 'The main status control reference is invalid.'
    }
    if ($control.IsDisposed) { return }
    $control.Text = [string]$Text
}

function Update-TaC9CategoryStyles {
    try {
        $sidebar.SuspendLayout()
        foreach ($control in @($sidebar.Controls)) {
            if ($control -is [System.Windows.Forms.Button]) {
                Style-NavButton $control ([string]$control.Tag -eq [string]$script:CurrentCategory)
            }
        }
    } finally {
        try { $sidebar.ResumeLayout($true) } catch {}
    }
}

function Refresh-Categories {
    $sidebar.SuspendLayout()
    $sidebar.Controls.Clear()
    $cats = @("All","TaC-_-9s Personal Settings","Services","Advanced Registry","Gaming","Telemetry","Defender","Latency","Network","Network Repair / Reset","Cleanup","Windows Image Repair","Power","Graphics","Input","Storage","Visual","Windows Settings Performance")
    foreach ($cat in $cats) {
        $b = New-Object System.Windows.Forms.Button
        $b.Text = $cat
        # Actual size is recalculated so every category button fits without scrollbars.
        $b.Size = Sz 165 34
        $b.Margin = New-Object System.Windows.Forms.Padding(2,2,2,1)
        Style-NavButton $b ($cat -eq $script:CurrentCategory)
        $b.Tag = $cat
        $b.Add_Click({
            try {
                $script:CurrentCategory = [string]$this.Tag
                if ($script:CurrentCategory -eq "Services") { $script:TaC9ServicesPage = 0 }
                if ($script:CurrentCategory -eq "Advanced Registry") { Show-TaC9AdvancedRegistryReadPopup }
                Update-TaC9CategoryStyles
                Set-TaC9MainStatusText -Text ("Opening section: " + [string]$script:CurrentCategory + '...')
                [System.Windows.Forms.Application]::DoEvents()
                Refresh-Cards
                Set-TaC9MainStatusText -Text ("Section: " + [string]$script:CurrentCategory)
            } catch {
                $logPath = Write-TaC9SidebarUiError -ErrorRecord $_
                [System.Windows.Forms.MessageBox]::Show(
                    "The selected section could not open cleanly.`r`n`r`nA diagnostic log was saved here:`r`n$logPath",
                    'TaC9 Section Error',
                    [System.Windows.Forms.MessageBoxButtons]::OK,
                    [System.Windows.Forms.MessageBoxIcon]::Warning
                ) | Out-Null
            }
        })
        $sidebar.Controls.Add($b)
    }
    $sidebar.ResumeLayout($true)
    Update-TaC9CategoryButtonLayout
}

function Add-FolderCard {
    param([string]$Name,[string]$Path)
    $p = New-Object TaC9GlassPanelV19
    $p.Size = Sz ([Math]::Max(740, $cards.ClientSize.Width - 35)) 90
    $p.Margin = New-Object System.Windows.Forms.Padding(8,8,8,4)
    $p.BackColor = [System.Drawing.Color]::FromArgb(4, 10, 24)
    $p.BorderStyle = "None"
    try { $p.GlassAlpha = 172 } catch {}
    Add-TaC9CardGlass $p
    try { Enable-DoubleBuffer $p; Enable-TaC9DoubleBuffer $p } catch {}

    $l = New-Object System.Windows.Forms.Label
    $l.Text = $Name
    $l.Font = FontT 12 ([System.Drawing.FontStyle]::Bold)
    $l.Location = Pt 16 12
    $l.Size = Sz 560 26
    $l.ForeColor = $script:TaC9Yellow
    $l.BackColor = [System.Drawing.Color]::Transparent
    $p.Controls.Add($l)

    $d = New-Object System.Windows.Forms.Label
    $d.Text = $Path
    $d.Font = FontT 8.5
    $d.Location = Pt 16 42
    $d.Size = Sz ([Math]::Max(450, $p.Width - 190)) 24
    $d.ForeColor = [System.Drawing.Color]::FromArgb(220, 238, 255)
    $d.BackColor = [System.Drawing.Color]::Transparent
    $p.Controls.Add($d)

    $open = New-Object System.Windows.Forms.Button
    $open.Text = "Open"
    $open.Location = Pt ($p.Width - 145) 26
    $open.Size = Sz 110 34
    $open.Anchor = "Top,Right"
    $open.BackColor = [System.Drawing.Color]::FromArgb(3,5,9)
    $open.ForeColor = $script:TaC9Yellow
    $open.FlatStyle = "Flat"
    $open.FlatAppearance.BorderColor = $script:TaC9Yellow
    $open.FlatAppearance.BorderSize = 2
    $open.Tag = $Path
    $open.Add_Click({ Start-TaC9WinExternalTopMost -FilePath "explorer.exe" -ArgumentList ("`"" + [string]$this.Tag + "`"") -FallbackNames @("explorer") | Out-Null })
    $p.Controls.Add($open)
    $cards.Controls.Add($p)
}


function Add-TaC9ServicesIntroCard {
    $w = [Math]::Max(760, $cards.ClientSize.Width - 38)
    $p = New-Object TaC9GlassPanelV19
    $p.Size = Sz $w 205
    $p.Margin = New-Object System.Windows.Forms.Padding(8,8,8,6)
    $p.BackColor = [System.Drawing.Color]::FromArgb(4, 10, 24)
    $p.BorderStyle = "None"
    try { $p.GlassAlpha = 172 } catch {}
    Add-TaC9CardGlass $p
    try { Enable-DoubleBuffer $p; Enable-TaC9DoubleBuffer $p } catch {}

    $l = New-Object System.Windows.Forms.Label
    $l.Text = "TaC9 Services Profile"
    $l.Font = FontT 16 ([System.Drawing.FontStyle]::Bold)
    $l.ForeColor = $script:TaC9Yellow
    $l.BackColor = [System.Drawing.Color]::Transparent
    $l.Location = Pt 18 12
    $l.Size = Sz ([Math]::Max(500, $w - 36)) 32
    $l.TextAlign = [System.Drawing.ContentAlignment]::MiddleCenter
    $p.Controls.Add($l)

    $d = New-Object System.Windows.Forms.Label
    $d.Text = "Apply All Services Profile mirrors the TaC-_-9s Personal Settings service setup. Each service card shows the exact TaC-_-9s target applied by Personal Settings: Startup mode and Running/Stopped state. Missing services skip automatically. Defender/Windows Security and Wi-Fi services are protected. ASUS/Aura/Armoury services are removed from this category and skipped throughout the app to prevent freezes. Dual-PC streaming/LAN discovery services are also removed/protected so OBS NDI, OBS Teleport, VBAN, Voicemeeter network audio, client file access and stream-PC discovery stay working. Per-service buttons let you intentionally set each remaining service to ENABLED, MANUAL, or DISABLED."
    $d.Font = FontT 9.6
    $d.ForeColor = [System.Drawing.Color]::FromArgb(235, 246, 255)
    $d.BackColor = [System.Drawing.Color]::Transparent
    $d.Location = Pt 24 50
    $d.Size = Sz ([Math]::Max(500, $w - 48)) 58
    $d.TextAlign = [System.Drawing.ContentAlignment]::MiddleCenter
    $p.Controls.Add($d)

    $b = New-Object System.Windows.Forms.Button
    $b.Text = "APPLY ALL SERVICES PROFILE"
    $b.Font = FontT 10.5 ([System.Drawing.FontStyle]::Bold)
    $b.Size = Sz 360 48
    $b.Location = Pt ([Math]::Max(24, [int](($w - 360) / 2))) 118
    $b.Anchor = "Top"
    $b.BackColor = [System.Drawing.Color]::FromArgb(3,5,9)
    $b.ForeColor = $script:TaC9Yellow
    $b.FlatStyle = "Flat"
    $b.FlatAppearance.BorderColor = $script:TaC9Yellow
    $b.FlatAppearance.BorderSize = 2
    $b.Add_Click({ Invoke-TaC9ApplyAllServicesProfile })
    $p.Controls.Add($b)

    $n = New-Object System.Windows.Forms.Label
    $n.Text = "Services loaded: $(@($script:TaC9ServiceProfile).Count)    |    ENABLE = Automatic + Start    |    MANUAL = Manual startup only    |    DISABLE = Disabled + Stop"
    $n.Font = FontT 8.8 ([System.Drawing.FontStyle]::Bold)
    $n.ForeColor = [System.Drawing.Color]::FromArgb(190, 224, 255)
    $n.BackColor = [System.Drawing.Color]::Transparent
    $n.Location = Pt 18 176
    $n.Size = Sz ([Math]::Max(500, $w - 36)) 22
    $n.TextAlign = [System.Drawing.ContentAlignment]::MiddleCenter
    $p.Controls.Add($n)
    $cards.Controls.Add($p)
}

function Add-TaC9ServiceCard {
    param([object]$svc)
    $w = [Math]::Max(760, $cards.ClientSize.Width - 38)
    $panel = New-Object TaC9GlassPanelV19
    $panel.Size = Sz $w 218
    $panel.Margin = New-Object System.Windows.Forms.Padding(8,5,8,5)
    $panel.BackColor = [System.Drawing.Color]::FromArgb(4,10,24)
    $panel.BorderStyle = 'None'
    try { $panel.GlassAlpha = 172 } catch {}
    Add-TaC9CardGlass $panel
    try { Enable-DoubleBuffer $panel; Enable-TaC9DoubleBuffer $panel } catch {}

    $leftW = [Math]::Max(290, $w - 470)
    $x1 = $w - 438
    $buttonW = 126

    $title = New-Object System.Windows.Forms.Label
    $title.Text = [string]$svc.DisplayName
    $title.Font = FontT 11.2 ([System.Drawing.FontStyle]::Bold)
    $title.ForeColor = $script:TaC9Yellow
    $title.BackColor = [System.Drawing.Color]::Transparent
    $title.Location = Pt 18 10
    $title.Size = Sz $leftW 25
    $title.Anchor = 'Top,Left,Right'
    $panel.Controls.Add($title)

    $name = New-Object System.Windows.Forms.Label
    $name.Text = "Service: $($svc.Name)"
    $name.Font = FontT 8.7 ([System.Drawing.FontStyle]::Bold)
    $name.ForeColor = [System.Drawing.Color]::FromArgb(90,205,255)
    $name.BackColor = [System.Drawing.Color]::Transparent
    $name.Location = Pt 20 36
    $name.Size = Sz $leftW 20
    $name.Anchor = 'Top,Left,Right'
    $panel.Controls.Add($name)

    $target = New-Object System.Windows.Forms.Label
    $target.Text = "TaC9 target: Startup=$($svc.StartMode) / State=$($svc.State)"
    $target.Font = FontT 9.1
    $target.ForeColor = [System.Drawing.Color]::FromArgb(235,246,255)
    $target.BackColor = [System.Drawing.Color]::Transparent
    $target.Location = Pt 18 60
    $target.Size = Sz $leftW 40
    $target.Anchor = 'Top,Left,Right'
    $panel.Controls.Add($target)

    $live = New-Object System.Windows.Forms.Label
    $live.Font = FontT 9 ([System.Drawing.FontStyle]::Bold)
    $live.ForeColor = [System.Drawing.Color]::FromArgb(120,215,255)
    $live.BackColor = [System.Drawing.Color]::Transparent
    $live.Location = Pt 18 102
    $live.Size = Sz $leftW 42
    $live.Anchor = 'Top,Left,Right'
    $panel.Controls.Add($live)

    $note = New-Object System.Windows.Forms.Label
    $note.Text = 'The blue/yellow/gray state is read from the service manager. The lower switch only includes or skips this service in Apply All.'
    $note.Font = FontT 8
    $note.ForeColor = [System.Drawing.Color]::FromArgb(190,224,255)
    $note.BackColor = [System.Drawing.Color]::Transparent
    $note.Location = Pt 18 150
    $note.Size = Sz $leftW 54
    $note.Anchor = 'Top,Left,Right'
    $panel.Controls.Add($note)

    $enable = New-Object System.Windows.Forms.Button
    $enable.Text = 'ENABLE'
    $enable.Font = FontT 8.8 ([System.Drawing.FontStyle]::Bold)
    $enable.Size = Sz $buttonW 34
    $enable.Location = Pt $x1 14
    $enable.Anchor = 'Top,Right'
    $enable.BackColor = [System.Drawing.Color]::FromArgb(3,5,9)
    $enable.ForeColor = $script:TaC9Yellow
    $enable.FlatStyle = 'Flat'
    $enable.FlatAppearance.BorderColor = $script:TaC9Yellow
    $enable.FlatAppearance.BorderSize = 1
    $panel.Controls.Add($enable)

    $manual = New-Object System.Windows.Forms.Button
    $manual.Text = 'MANUAL'
    $manual.Font = FontT 8.8 ([System.Drawing.FontStyle]::Bold)
    $manual.Size = Sz $buttonW 34
    $manual.Location = Pt ($x1 + 136) 14
    $manual.Anchor = 'Top,Right'
    $manual.BackColor = [System.Drawing.Color]::FromArgb(3,5,9)
    $manual.ForeColor = $script:TaC9Yellow
    $manual.FlatStyle = 'Flat'
    $manual.FlatAppearance.BorderColor = [System.Drawing.Color]::FromArgb(255,202,28)
    $manual.FlatAppearance.BorderSize = 1
    $panel.Controls.Add($manual)

    $disable = New-Object System.Windows.Forms.Button
    $disable.Text = 'DISABLE'
    $disable.Font = FontT 8.8 ([System.Drawing.FontStyle]::Bold)
    $disable.Size = Sz $buttonW 34
    $disable.Location = Pt ($x1 + 272) 14
    $disable.Anchor = 'Top,Right'
    $disable.BackColor = [System.Drawing.Color]::FromArgb(3,5,9)
    $disable.ForeColor = $script:TaC9Yellow
    $disable.FlatStyle = 'Flat'
    $disable.FlatAppearance.BorderColor = $script:TaC9Yellow
    $disable.FlatAppearance.BorderSize = 1
    $panel.Controls.Add($disable)

    $apply = New-Object System.Windows.Forms.Button
    $apply.Text = 'APPLY PROFILE TARGET'
    $apply.Font = FontT 8.5 ([System.Drawing.FontStyle]::Bold)
    $apply.Size = Sz 190 36
    $apply.Location = Pt $x1 58
    $apply.Anchor = 'Top,Right'
    $apply.BackColor = [System.Drawing.Color]::FromArgb(3,5,9)
    $apply.ForeColor = $script:TaC9Yellow
    $apply.FlatStyle = 'Flat'
    $apply.FlatAppearance.BorderColor = $script:TaC9Yellow
    $apply.FlatAppearance.BorderSize = 2
    $panel.Controls.Add($apply)

    $stateButton = New-Object System.Windows.Forms.Button
    $stateButton.Font = FontT 8.2 ([System.Drawing.FontStyle]::Bold)
    $stateButton.Size = Sz 198 36
    $stateButton.Location = Pt ($x1 + 200) 58
    $stateButton.Anchor = 'Top,Right'
    $stateButton.FlatStyle = 'Flat'
    $stateButton.FlatAppearance.BorderSize = 2
    $panel.Controls.Add($stateButton)

    $refreshServiceState = {
        param([bool]$Force = $false)
        if ($Force) { Clear-TaC9LiveStateCache }
        $snapshot = Get-TaC9LiveServiceSnapshot -ServiceItem $svc
        $live.Text = 'LIVE NOW: ' + [string]$snapshot.Current
        $stateButton.Text = switch ([string]$snapshot.State) {
            'Applied' { 'TARGET APPLIED' }
            'Mixed' { 'PARTIAL MATCH' }
            'NotApplied' { 'TARGET DIFFERS' }
            default { 'NOT INSTALLED' }
        }
        $stateButton.BackColor = Get-TaC9LiveStateColor ([string]$snapshot.State)
        $stateButton.ForeColor = [System.Drawing.Color]::White
        $stateButton.FlatAppearance.BorderColor = Get-TaC9LiveStateColor ([string]$snapshot.State)
        $stateButton.Tag = $snapshot
    }.GetNewClosure()

    $enable.Tag = [PSCustomObject]@{Service=$svc; Refresh=$refreshServiceState}
    $enable.Add_Click({
        $data = $this.Tag
        Invoke-TaC9DirectServiceControl -ServiceItem $data.Service -Mode 'Enable'
        & $data.Refresh $true
    })
    $manual.Tag = [PSCustomObject]@{Service=$svc; Refresh=$refreshServiceState}
    $manual.Add_Click({
        $data = $this.Tag
        Invoke-TaC9DirectServiceControl -ServiceItem $data.Service -Mode 'Manual'
        & $data.Refresh $true
    })
    $disable.Tag = [PSCustomObject]@{Service=$svc; Refresh=$refreshServiceState}
    $disable.Add_Click({
        $data = $this.Tag
        Invoke-TaC9DirectServiceControl -ServiceItem $data.Service -Mode 'Disable'
        & $data.Refresh $true
    })
    $apply.Tag = [PSCustomObject]@{Service=$svc; Live=$live}
    $apply.Add_Click({
        $data = $this.Tag
        $data.Live.Text = 'LIVE NOW: profile apply started; click the state button after completion.'
        Invoke-TaC9ApplySingleServiceProfile -ServiceItem $data.Service
    })
    $stateButton.Add_Click({ & $refreshServiceState $true }.GetNewClosure())

    $toggle = $null
    try { $toggle = New-Object TaC9SwitchV17 } catch {}
    if ($null -eq $toggle) { try { $toggle = New-Object TaC9Switch } catch {} }
    if ($null -eq $toggle) { $toggle = New-Object System.Windows.Forms.Button }
    $toggle.Size = Sz 176 42
    $toggle.Location = Pt $x1 108
    $toggle.Anchor = 'Top,Right'
    $toggle.Tag = [string]$svc.Name
    $isOn = Get-TaC9ServiceToggleState ([string]$svc.Name)
    try { $toggle.IsOn = $isOn } catch {}
    Style-TaC9ToggleButton $toggle $isOn
    $toggle.Add_Click({
        $nm = [string]$this.Tag
        $newState = -not (Get-TaC9ServiceToggleState $nm)
        Set-TaC9ServiceToggleState $nm $newState
        try { $this.IsOn = $newState } catch {}
        Style-TaC9ToggleButton $this $newState
        if ($newState) { $status.Text = "$nm is INCLUDED in Apply All. This selection did not change the live service." }
        else { $status.Text = "$nm is SKIPPED from Apply All. This selection did not change the live service." }
    })
    $panel.Controls.Add($toggle)

    $selectNote = New-Object System.Windows.Forms.Label
    $selectNote.Text = 'SELECTION FOR APPLY ALL'
    $selectNote.Font = FontT 7.7 ([System.Drawing.FontStyle]::Bold)
    $selectNote.ForeColor = [System.Drawing.Color]::FromArgb(190,224,255)
    $selectNote.BackColor = [System.Drawing.Color]::Transparent
    $selectNote.Location = Pt $x1 152
    $selectNote.Size = Sz 176 18
    $selectNote.TextAlign = [System.Drawing.ContentAlignment]::MiddleCenter
    $selectNote.Anchor = 'Top,Right'
    $panel.Controls.Add($selectNote)

    $refresh = New-Object System.Windows.Forms.Button
    $refresh.Text = 'REFRESH LIVE SERVICE'
    $refresh.Font = FontT 8.2 ([System.Drawing.FontStyle]::Bold)
    $refresh.Size = Sz 212 42
    $refresh.Location = Pt ($x1 + 186) 108
    $refresh.Anchor = 'Top,Right'
    $refresh.BackColor = [System.Drawing.Color]::FromArgb(3,5,9)
    $refresh.ForeColor = [System.Drawing.Color]::FromArgb(120,215,255)
    $refresh.FlatStyle = 'Flat'
    $refresh.FlatAppearance.BorderColor = [System.Drawing.Color]::FromArgb(0,174,255)
    $refresh.FlatAppearance.BorderSize = 1
    $refresh.Add_Click({ & $refreshServiceState $true }.GetNewClosure())
    $panel.Controls.Add($refresh)

    & $refreshServiceState $false
    $cards.Controls.Add($panel)
}

function Add-TaC9ServicesPagerCard {
    param(
        [int]$Page,
        [int]$TotalPages,
        [int]$TotalCount,
        [int]$StartIndex,
        [int]$EndIndex
    )

    $w = [Math]::Max(760, $cards.ClientSize.Width - 38)
    $p = New-Object TaC9GlassPanelV19
    $p.Size = Sz $w 82
    $p.Margin = New-Object System.Windows.Forms.Padding(8,5,8,6)
    $p.BackColor = [System.Drawing.Color]::FromArgb(4, 10, 24)
    $p.BorderStyle = "None"
    try { $p.GlassAlpha = 172 } catch {}
    Add-TaC9CardGlass $p
    try { Enable-DoubleBuffer $p; Enable-TaC9DoubleBuffer $p } catch {}

    $label = New-Object System.Windows.Forms.Label
    $label.Text = "Showing services $StartIndex - $EndIndex of $TotalCount    |    Page $($Page + 1) of $TotalPages"
    $label.Font = FontT 10 ([System.Drawing.FontStyle]::Bold)
    $label.ForeColor = [System.Drawing.Color]::FromArgb(235, 246, 255)
    $label.BackColor = [System.Drawing.Color]::Transparent
    $label.Location = Pt 18 15
    $label.Size = Sz ([Math]::Max(360, $w - 360)) 26
    $label.TextAlign = [System.Drawing.ContentAlignment]::MiddleLeft
    $p.Controls.Add($label)

    $prev = New-Object System.Windows.Forms.Button
    $prev.Text = "PREVIOUS"
    $prev.Font = FontT 9 ([System.Drawing.FontStyle]::Bold)
    $prev.Size = Sz 130 34
    $prev.Location = Pt ($w - 300) 22
    $prev.Anchor = "Top,Right"
    $prev.BackColor = [System.Drawing.Color]::FromArgb(3,5,9)
    $prev.ForeColor = $script:TaC9Yellow
    $prev.FlatStyle = "Flat"
    $prev.FlatAppearance.BorderColor = $script:TaC9Yellow
    $prev.FlatAppearance.BorderSize = 1
    $prev.Enabled = ($Page -gt 0)
    $prev.Add_Click({
        if ($script:TaC9ServicesPage -gt 0) { $script:TaC9ServicesPage-- }
        Refresh-Cards
    })
    $p.Controls.Add($prev)

    $next = New-Object System.Windows.Forms.Button
    $next.Text = "NEXT"
    $next.Font = FontT 9 ([System.Drawing.FontStyle]::Bold)
    $next.Size = Sz 130 34
    $next.Location = Pt ($w - 156) 22
    $next.Anchor = "Top,Right"
    $next.BackColor = [System.Drawing.Color]::FromArgb(3,5,9)
    $next.ForeColor = $script:TaC9Yellow
    $next.FlatStyle = "Flat"
    $next.FlatAppearance.BorderColor = $script:TaC9Yellow
    $next.FlatAppearance.BorderSize = 1
    $next.Enabled = ($Page -lt ($TotalPages - 1))
    $next.Add_Click({
        $script:TaC9ServicesPage++
        Refresh-Cards
    })
    $p.Controls.Add($next)

    $hint = New-Object System.Windows.Forms.Label
    $hint.Text = "All services are still included. They are paged so the Services screen loads clean and does not hit Windows scroll/UI limits."
    $hint.Font = FontT 8.5
    $hint.ForeColor = [System.Drawing.Color]::FromArgb(190, 224, 255)
    $hint.BackColor = [System.Drawing.Color]::Transparent
    $hint.Location = Pt 18 48
    $hint.Size = Sz ([Math]::Max(420, $w - 340)) 22
    $hint.TextAlign = [System.Drawing.ContentAlignment]::MiddleLeft
    $p.Controls.Add($hint)

    $cards.Controls.Add($p)
}

function Add-TaC9ServicesSection {
    # Stable paged services load.
    # Loading hundreds of large service cards into one FlowLayoutPanel can exceed WinForms scroll limits
    # and make only part of the list reachable. Paging keeps every service accessible and prevents flicker.
    try {
        if ($script:TaC9ServicesLoadTimer -ne $null) {
            try { $script:TaC9ServicesLoadTimer.Stop() } catch {}
            try { $script:TaC9ServicesLoadTimer.Dispose() } catch {}
            $script:TaC9ServicesLoadTimer = $null
        }
    } catch {}

    try { $form.Cursor = [System.Windows.Forms.Cursors]::WaitCursor } catch {}
    try { $status.Text = "Loading Services section... please wait." } catch {}

    if ($null -eq $script:TaC9ServicesPage) { $script:TaC9ServicesPage = 0 }
    if ($null -eq $script:TaC9ServicesPageSize -or [int]$script:TaC9ServicesPageSize -lt 20) { $script:TaC9ServicesPageSize = 55 }

    Add-TaC9ServicesIntroCard

    $serviceList = @($script:TaC9ServiceProfile | Sort-Object StartMode, DisplayName)
    $total = @($serviceList).Count

    if ($total -lt 1) {
        $loadPanel = New-Object TaC9GlassPanelV19
        $loadPanel.Size = Sz ([Math]::Max(760, $cards.ClientSize.Width - 38)) 64
        $loadPanel.Margin = New-Object System.Windows.Forms.Padding(8,5,8,5)
        $loadPanel.BackColor = [System.Drawing.Color]::FromArgb(4,10,24)
        try { $loadPanel.GlassAlpha = 165 } catch {}
        Add-TaC9CardGlass $loadPanel

        $loadLabel = New-Object System.Windows.Forms.Label
        $loadLabel.Text = "No services loaded."
        $loadLabel.Font = FontT 10.5 ([System.Drawing.FontStyle]::Bold)
        $loadLabel.ForeColor = $script:TaC9Yellow
        $loadLabel.BackColor = [System.Drawing.Color]::Transparent
        $loadLabel.Location = Pt 18 18
        $loadLabel.Size = Sz ([Math]::Max(500, $loadPanel.Width - 36)) 26
        $loadLabel.TextAlign = [System.Drawing.ContentAlignment]::MiddleCenter
        $loadPanel.Controls.Add($loadLabel)
        $cards.Controls.Add($loadPanel)
        try { $status.Text = "Services loaded: 0" } catch {}
        try { $form.Cursor = [System.Windows.Forms.Cursors]::Default } catch {}
        return
    }

    $pageSize = [int]$script:TaC9ServicesPageSize
    $totalPages = [Math]::Max(1, [int][Math]::Ceiling($total / [double]$pageSize))
    if ([int]$script:TaC9ServicesPage -lt 0) { $script:TaC9ServicesPage = 0 }
    if ([int]$script:TaC9ServicesPage -ge $totalPages) { $script:TaC9ServicesPage = $totalPages - 1 }
    $page = [int]$script:TaC9ServicesPage

    $start = $page * $pageSize
    $end = [Math]::Min($total - 1, $start + $pageSize - 1)
    $displayStart = $start + 1
    $displayEnd = $end + 1

    Add-TaC9ServicesPagerCard -Page $page -TotalPages $totalPages -TotalCount $total -StartIndex $displayStart -EndIndex $displayEnd

    try { $cards.SuspendLayout() } catch {}
    for ($i = $start; $i -le $end; $i++) {
        Add-TaC9ServiceCard -svc $serviceList[$i]
    }
    try { $cards.ResumeLayout($false) } catch {}
    try { $cards.PerformLayout() } catch {}
    try { $cards.Invalidate($true) } catch {}
    try { $cardsOuter.Invalidate($true) } catch {}
    try { $form.Cursor = [System.Windows.Forms.Cursors]::Default } catch {}
    try { $status.Text = "Services loaded: $displayStart - $displayEnd of $total. Use NEXT/PREVIOUS to view all services." } catch {}
}


function Invoke-TaC9CardsMouseWheel {
    param([int]$Delta)
    try {
        if ($cards -eq $null -or $cards.IsDisposed) { return }
        try { $cards.Focus() | Out-Null } catch {}
        $lines = [System.Windows.Forms.SystemInformation]::MouseWheelScrollLines
        if ($lines -lt 1) { $lines = 3 }
        $step = [Math]::Max(90, [int]($lines * 42))
        $current = 0
        try { $current = [int]$cards.VerticalScroll.Value } catch { $current = [Math]::Abs([int]$cards.AutoScrollPosition.Y) }
        if ($Delta -gt 0) { $target = $current - $step } else { $target = $current + $step }
        $min = 0
        $max = 0
        try { $max = [Math]::Max(0, [int]$cards.VerticalScroll.Maximum - [int]$cards.ClientSize.Height + 60) } catch { $max = 50000 }
        if ($target -lt $min) { $target = $min }
        if ($target -gt $max) { $target = $max }
        $cards.AutoScrollPosition = New-Object System.Drawing.Point(0, $target)
        $cards.Invalidate($true)
        $cardsOuter.Invalidate($false)
    } catch {}
}

function Add-TaC9WheelForwarding {
    param([System.Windows.Forms.Control]$Control)
    try {
        if ($Control -eq $null) { return }
        $Control.Add_MouseEnter({ try { $cards.Focus() | Out-Null } catch {} }.GetNewClosure())
        $Control.Add_MouseWheel({ param($sender,$e) try { Invoke-TaC9CardsMouseWheel -Delta $e.Delta } catch {} }.GetNewClosure())
        foreach ($child in @($Control.Controls)) { Add-TaC9WheelForwarding -Control $child }
    } catch {}
}

function Show-TaC9CardsLoadingPlaceholder {
    $cards.SuspendLayout()
    $cards.Controls.Clear()
    $panel = New-Object System.Windows.Forms.Panel
    $panel.Size = Sz ([Math]::Max(760,$cards.ClientSize.Width - 38)) 120
    $panel.Margin = New-Object System.Windows.Forms.Padding(8,8,8,6)
    $panel.BackColor = [System.Drawing.Color]::FromArgb(4,10,24)
    $label = New-Object System.Windows.Forms.Label
    $label.Text = 'Loading live Windows settings...'
    $label.Font = FontT 12 ([System.Drawing.FontStyle]::Bold)
    $label.ForeColor = [System.Drawing.Color]::FromArgb(90,205,255)
    $label.BackColor = [System.Drawing.Color]::Transparent
    $label.Dock = [System.Windows.Forms.DockStyle]::Fill
    $label.TextAlign = [System.Drawing.ContentAlignment]::MiddleCenter
    $panel.Controls.Add($label)
    $cards.Controls.Add($panel)
    $cards.ResumeLayout($true)
}

function Update-TaC9VisibleCardWidths {
    try {
        $newWidth = [Math]::Max(760,$cards.ClientSize.Width - 38)
        $cards.SuspendLayout()
        foreach ($control in @($cards.Controls)) {
            if ($control -is [System.Windows.Forms.Control] -and $control.Width -ne $newWidth) {
                $control.Width = $newWidth
            }
        }
    } finally {
        try { $cards.ResumeLayout($true) } catch {}
    }
}

function Stop-TaC9LiveCardQueue {
    try {
        if ($script:TaC9LiveCardTimer -ne $null) {
            $script:TaC9LiveCardTimer.Stop()
            $script:TaC9LiveCardTimer.Dispose()
        }
    } catch {}
    $script:TaC9LiveCardTimer = $null
    $script:TaC9LiveCardQueue = @()
    $script:TaC9LiveCardQueueIndex = 0
}

function Start-TaC9LiveCardQueue {
    param([object[]]$Entries)
    Stop-TaC9LiveCardQueue
    $script:TaC9LiveCardQueue = @($Entries)
    if ($script:TaC9LiveCardQueue.Count -eq 0) {
        try { $form.Cursor = [System.Windows.Forms.Cursors]::Default } catch {}
        return
    }

    $script:TaC9LiveCardQueueIndex = 0
    $script:TaC9LiveCardTimer = New-Object System.Windows.Forms.Timer
    $script:TaC9LiveCardTimer.Interval = 25
    $script:TaC9LiveCardTimer.Add_Tick({
        try {
            if ($form.IsDisposed -or $script:TaC9LiveCardQueueIndex -ge $script:TaC9LiveCardQueue.Count) {
                Stop-TaC9LiveCardQueue
                try { $status.Text = 'Live Windows settings loaded. Blue means applied; yellow means mixed; gray means not applied.' } catch {}
                try { $form.Cursor = [System.Windows.Forms.Cursors]::Default } catch {}
                return
            }

            $entry = $script:TaC9LiveCardQueue[$script:TaC9LiveCardQueueIndex]
            $script:TaC9LiveCardQueueIndex++
            if ($entry.Control -ne $null -and -not $entry.Control.IsDisposed) {
                [void](Update-TaC9LiveCardControl -Control $entry.Control -CardOrder ([int]$entry.Order) -DetailLabel $entry.Detail)
            }
            try { $status.Text = "Checking live Windows state... $($script:TaC9LiveCardQueueIndex) of $($script:TaC9LiveCardQueue.Count)" } catch {}
        } catch {
            try {
                if ($entry.Control -ne $null -and -not $entry.Control.IsDisposed) { $entry.Control.Text = 'STATUS UNAVAILABLE' }
                if ($entry.Detail -ne $null -and -not $entry.Detail.IsDisposed) { $entry.Detail.Text = 'LIVE: status check failed' }
            } catch {}
        }
    })
    $script:TaC9LiveCardTimer.Start()
}

function Refresh-Cards {
    Stop-TaC9LiveCardQueue
    $cards.SuspendLayout()
    $cards.Controls.Clear()
    try { $cards.AutoScrollPosition = [System.Drawing.Point]::Empty } catch {}

    if ($script:CurrentCategory -eq 'Folders') {
        Add-FolderCard 'Logs Folder' $LogsDir
        try { foreach ($child in @($cards.Controls)) { Add-TaC9WheelForwarding -Control $child } } catch {}
        $cards.ResumeLayout()
        return
    }

    if ($script:CurrentCategory -eq 'TaC-_-9s Personal Settings') {
        Add-TaC9PersonalSettingsSection
        try { foreach ($child in @($cards.Controls)) { Add-TaC9WheelForwarding -Control $child } } catch {}
        $cards.ResumeLayout()
        return
    }

    if ($script:CurrentCategory -eq 'Services') {
        Add-TaC9ServicesSection
        try { foreach ($child in @($cards.Controls)) { Add-TaC9WheelForwarding -Control $child } } catch {}
        $cards.ResumeLayout()
        return
    }

    if ($script:CurrentCategory -eq 'Advanced Registry') {
        Add-TaC9AdvancedRegistrySection
        try { foreach ($child in @($cards.Controls)) { Add-TaC9WheelForwarding -Control $child } } catch {}
        $cards.ResumeLayout()
        return
    }

    try {
        $form.Cursor = [System.Windows.Forms.Cursors]::WaitCursor
        $status.Text = 'Reading live Windows settings...'
    } catch {}
    $visible = @($script:Items)
    if ($script:CurrentCategory -ne 'All') {
        $visible = @($visible | Where-Object { $_.Category -eq $script:CurrentCategory })
    }
    $visible = @($visible | Sort-Object Order)

    $visibleCount = $visible.Count
    $visibleIndex = 0
    $liveEntries = New-Object System.Collections.Generic.List[object]
    foreach ($item in $visible) {
        $visibleIndex++
        try {
            $status.Text = "Reading live Windows settings... $visibleIndex of $visibleCount"
            if ($visibleIndex -eq 1 -or ($visibleIndex % 2) -eq 0) { [System.Windows.Forms.Application]::DoEvents() }
        } catch {}
        $w = [Math]::Max(760, $cards.ClientSize.Width - 38)
        $panel = New-Object TaC9GlassPanelV19
        $panel.Size = Sz $w 318
        $panel.Margin = New-Object System.Windows.Forms.Padding(8,8,8,6)
        $panel.BackColor = [System.Drawing.Color]::FromArgb(4,10,24)
        $panel.BorderStyle = 'None'
        try { $panel.GlassAlpha = 172 } catch {}
        Add-TaC9CardGlass $panel
        try { Enable-DoubleBuffer $panel; Enable-TaC9DoubleBuffer $panel } catch {}

        $name = New-Object System.Windows.Forms.Label
        $name.Text = "$($item.Order). $($item.Name)"
        $name.Font = FontT 13 ([System.Drawing.FontStyle]::Bold)
        $name.ForeColor = $script:TaC9Yellow
        $name.BackColor = [System.Drawing.Color]::Transparent
        $name.Location = Pt 18 12
        $name.Size = Sz ([Math]::Max(450, $w - 260)) 28
        $name.Anchor = 'Top,Left,Right'
        $panel.Controls.Add($name)

        $cat = New-Object System.Windows.Forms.Label
        $cat.Text = [string]$item.Category
        $cat.Font = FontT 8.5 ([System.Drawing.FontStyle]::Bold)
        $cat.ForeColor = [System.Drawing.Color]::FromArgb(90,205,255)
        $cat.BackColor = [System.Drawing.Color]::Transparent
        $cat.Location = Pt 20 42
        $cat.Size = Sz ([Math]::Max(340, $w - 286)) 18
        $cat.Anchor = 'Top,Left,Right'
        $panel.Controls.Add($cat)

        $desc = New-Object System.Windows.Forms.Label
        $desc.Text = [string]$item.Desc
        $desc.Font = FontT 9.6
        $desc.ForeColor = [System.Drawing.Color]::FromArgb(235,246,255)
        $desc.BackColor = [System.Drawing.Color]::Transparent
        $desc.Location = Pt 18 64
        $desc.Size = Sz ([Math]::Max(450, $w - 286)) 204
        $desc.Anchor = 'Top,Left,Right'
        $panel.Controls.Add($desc)

        $btn = New-Object System.Windows.Forms.Button
        $btn.Text = 'RUN NOW'
        $btn.Font = FontT 9.8 ([System.Drawing.FontStyle]::Bold)
        $btn.Size = Sz 188 40
        $btn.Location = Pt ($w - 216) 52
        $btn.Anchor = 'Top,Right'
        $btn.BackColor = [System.Drawing.Color]::FromArgb(3,5,9)
        $btn.ForeColor = $script:TaC9Yellow
        $btn.FlatStyle = 'Flat'
        $btn.FlatAppearance.BorderColor = $script:TaC9Yellow
        $btn.FlatAppearance.BorderSize = 2
        $btn.Tag = $item
        $btn.Add_Click({
            $it = $this.Tag
            $sp = Join-Path $ScriptsDir ([string]$it.Script)
            if (-not (Test-Path -LiteralPath $sp)) {
                [System.Windows.Forms.MessageBox]::Show("Missing script:`r`n$sp",'Missing Script','OK','Error') | Out-Null
                return
            }
            $status.Text = "Running silently: $($it.Name)"
            Invoke-TaC9ApplyTweaksByItems -SelectedItems @($it) -RunLabel ('Solo: ' + [string]$it.Name) -ConfirmTitle ('Run ' + [string]$it.Name)
        })
        $panel.Controls.Add($btn)

        $liveDetail = New-Object System.Windows.Forms.Label
        $liveDetail.Font = FontT 8 ([System.Drawing.FontStyle]::Bold)
        $liveDetail.ForeColor = [System.Drawing.Color]::FromArgb(190,224,255)
        $liveDetail.BackColor = [System.Drawing.Color]::Transparent
        $liveDetail.Location = Pt ($w - 226) 148
        $liveDetail.Size = Sz 208 30
        $liveDetail.TextAlign = [System.Drawing.ContentAlignment]::MiddleCenter
        $liveDetail.Anchor = 'Top,Right'
        $panel.Controls.Add($liveDetail)

        $liveSwitch = New-Object System.Windows.Forms.CheckBox
        $liveSwitch.Appearance = [System.Windows.Forms.Appearance]::Button
        $liveSwitch.AutoCheck = $false
        $liveSwitch.ThreeState = $true
        $liveSwitch.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
        $liveSwitch.FlatAppearance.BorderSize = 2
        $liveSwitch.FlatAppearance.BorderColor = [System.Drawing.Color]::FromArgb(0,174,255)
        $liveSwitch.Font = FontT 8.7 ([System.Drawing.FontStyle]::Bold)
        $liveSwitch.TextAlign = [System.Drawing.ContentAlignment]::MiddleCenter
        $liveSwitch.Size = Sz 188 40
        $liveSwitch.Location = Pt ($w - 216) 102
        $liveSwitch.Anchor = 'Top,Right'
        $liveSwitch.Tag = [PSCustomObject]@{Order=[int]$item.Order; Detail=$liveDetail}
        $liveSwitch.Text = 'CHECKING...'
        $liveSwitch.BackColor = [System.Drawing.Color]::FromArgb(32,58,82)
        $liveSwitch.ForeColor = [System.Drawing.Color]::White
        $liveDetail.Text = 'LIVE: queued'
        $liveEntries.Add([PSCustomObject]@{ Control=$liveSwitch; Order=[int]$item.Order; Detail=$liveDetail }) | Out-Null
        $liveSwitch.Add_Click({
            $data = $this.Tag
            $order = [int]$data.Order
            $stateNow = Get-TaC9LiveCardState -CardOrder $order -NoCache
            switch ([string]$stateNow.State) {
                'Applied' {
                    Invoke-TaC9RestoreLiveCardBaseline -CardOrder $order
                    [void](Update-TaC9LiveCardControl -Control $this -CardOrder $order -DetailLabel $data.Detail)
                }
                'NotApplied' {
                    $it = @($script:Items | Where-Object { [int]$_.Order -eq $order } | Select-Object -First 1)
                    if ($it) {
                        $data.Detail.Text = 'LIVE: apply requested; refresh after completion'
                        Invoke-TaC9ApplyTweaksByItems -SelectedItems @($it[0]) -RunLabel ('Solo: ' + [string]$it[0].Name) -ConfirmTitle ('Enable ' + [string]$it[0].Name)
                    }
                }
                default { Show-TaC9LiveCardDetails -CardOrder $order }
            }
        })
        $panel.Controls.Add($liveSwitch)

        $view = New-Object System.Windows.Forms.Button
        $view.Text = 'VIEW EACH SETTING'
        $view.Font = FontT 8.5 ([System.Drawing.FontStyle]::Bold)
        $view.Size = Sz 188 36
        $view.Location = Pt ($w - 216) 184
        $view.Anchor = 'Top,Right'
        $view.BackColor = [System.Drawing.Color]::FromArgb(3,5,9)
        $view.ForeColor = [System.Drawing.Color]::FromArgb(120,215,255)
        $view.FlatStyle = 'Flat'
        $view.FlatAppearance.BorderColor = [System.Drawing.Color]::FromArgb(0,174,255)
        $view.FlatAppearance.BorderSize = 1
        $view.Tag = [int]$item.Order
        $view.Add_Click({ Show-TaC9LiveCardDetails -CardOrder ([int]$this.Tag) })
        $panel.Controls.Add($view)

        if ($item.SoloOnly) {
            $solo = New-Object System.Windows.Forms.Label
            $solo.Text = "ACTION ONLY`r`nNot a persistent On/Off setting"
            $solo.Font = FontT 8 ([System.Drawing.FontStyle]::Bold)
            $solo.ForeColor = $script:TaC9Yellow
            $solo.BackColor = [System.Drawing.Color]::Transparent
            $solo.Location = Pt ($w - 220) 232
            $solo.Size = Sz 196 50
            $solo.TextAlign = [System.Drawing.ContentAlignment]::MiddleCenter
            $solo.Anchor = 'Top,Right'
            $panel.Controls.Add($solo)
        } else {
            $toggle = $null
            try { $toggle = New-Object TaC9SwitchV17 } catch {}
            if ($null -eq $toggle) { try { $toggle = New-Object TaC9Switch } catch {} }
            if ($null -eq $toggle) { $toggle = New-Object System.Windows.Forms.Button }
            $toggle.Size = Sz 176 42
            $toggle.Location = Pt ($w - 210) 228
            $toggle.Anchor = 'Top,Right'
            $toggle.Tag = [int]$item.Order
            $isOn = Get-TaC9ToggleState ([int]$item.Order)
            try { $toggle.IsOn = $isOn } catch {}
            Style-TaC9ToggleButton $toggle $isOn
            $toggle.Add_Click({
                $ord = [int]$this.Tag
                $newState = -not (Get-TaC9ToggleState $ord)
                Set-TaC9ToggleState $ord $newState
                try { $this.IsOn = $newState } catch {}
                Style-TaC9ToggleButton $this $newState
                $scriptName = ($script:Items | Where-Object { [int]$_.Order -eq $ord } | Select-Object -First 1).Name
                if ($newState) { $status.Text = "$scriptName is SELECTED for Apply Selected Cards. This does not describe live Windows state." }
                else { $status.Text = "$scriptName is SKIPPED by Apply Selected Cards. This does not change Windows." }
            })
            $panel.Controls.Add($toggle)

            $selectNote = New-Object System.Windows.Forms.Label
            $selectNote.Text = 'SELECTION FOR BATCH APPLY'
            $selectNote.Font = FontT 7.5 ([System.Drawing.FontStyle]::Bold)
            $selectNote.ForeColor = [System.Drawing.Color]::FromArgb(190,224,255)
            $selectNote.BackColor = [System.Drawing.Color]::Transparent
            $selectNote.Location = Pt ($w - 216) 272
            $selectNote.Size = Sz 188 18
            $selectNote.TextAlign = [System.Drawing.ContentAlignment]::MiddleCenter
            $selectNote.Anchor = 'Top,Right'
            $panel.Controls.Add($selectNote)
        }

        $safety = New-Object System.Windows.Forms.Label
        $safety.Text = 'LIVE STATE COMES FROM WINDOWS - FIRST-SEEN RESTORE IS STORED SEPARATELY'
        $safety.Font = FontT 8.1 ([System.Drawing.FontStyle]::Bold)
        $safety.ForeColor = $script:TaC9Yellow
        $safety.BackColor = [System.Drawing.Color]::Transparent
        $safety.Location = Pt 18 286
        $safety.Size = Sz ([Math]::Max(450, $w - 286)) 20
        $safety.Anchor = 'Top,Left,Right'
        $panel.Controls.Add($safety)

        $cards.Controls.Add($panel)
    }

    try { foreach ($child in @($cards.Controls)) { Add-TaC9WheelForwarding -Control $child } } catch {}
    try { $status.Text = 'Cards ready. Checking live Windows state incrementally...' } catch {}
    $cards.ResumeLayout($true)
    try { [System.Windows.Forms.Application]::DoEvents() } catch {}
    Start-TaC9LiveCardQueue -Entries $liveEntries.ToArray()
}
# Resize existing cards in place. Rebuilding every card here would rerun live
# Windows probes and causes visible pauses while maximizing or dragging the form.
$script:TaC9CardResizeTimer = New-Object System.Windows.Forms.Timer
$script:TaC9CardResizeTimer.Interval = 90
$script:TaC9CardResizeTimer.Add_Tick({
    try {
        $script:TaC9CardResizeTimer.Stop()
        Update-TaC9VisibleCardWidths
    } catch {}
})
$cards.Add_Resize({
    try {
        if (-not $script:TaC9WindowsStartupComplete) { return }
        $script:TaC9CardResizeTimer.Stop()
        $script:TaC9CardResizeTimer.Start()
    } catch { Update-TaC9VisibleCardWidths }
})

$script:TaC9InitialCardLoadStarted = $false
function Initialize-TaC9FirstFrameCards {
    if ($script:TaC9InitialCardLoadStarted) { return }
    $script:TaC9InitialCardLoadStarted = $true
    try {
        Refresh-Cards
    } catch {
        try { Set-TaC9MainStatusText -Text ('Live-state load warning: ' + $_.Exception.Message) } catch {}
    }
}

# Repaint at most once per frame while scrolling. Calling Update() on every
# wheel/scroll event blocks the UI thread and makes fast scrolling feel sticky.
$script:TaC9CardsRepaintTimer = New-Object System.Windows.Forms.Timer
$script:TaC9CardsRepaintTimer.Interval = 16
$script:TaC9CardsRepaintTimer.Add_Tick({
    try {
        $script:TaC9CardsRepaintTimer.Stop()
        $cards.Invalidate($true)
        $cardsOuter.Invalidate($false)
    } catch {}
})
function Request-TaC9CardsRepaint {
    try {
        $script:TaC9CardsRepaintTimer.Stop()
        $script:TaC9CardsRepaintTimer.Start()
    } catch {}
}
try {
    $cards.Add_Scroll({ Request-TaC9CardsRepaint })
    $cards.Add_MouseWheel({ param($sender,$e) try { Invoke-TaC9CardsMouseWheel -Delta $e.Delta; Request-TaC9CardsRepaint } catch {} })
    $cardsOuter.Add_MouseWheel({ param($sender,$e) try { Invoke-TaC9CardsMouseWheel -Delta $e.Delta; Request-TaC9CardsRepaint } catch {} })
    $form.Add_MouseWheel({ param($sender,$e) try { Invoke-TaC9CardsMouseWheel -Delta $e.Delta; Request-TaC9CardsRepaint } catch {} })
} catch {}

Refresh-Categories
Show-TaC9CardsLoadingPlaceholder
# Build the complete first frame during Load, before WinForms makes the window
# visible. Shown only marks startup complete, so no post-paint layout pass can
# flash the loading placeholder or half-laid-out cards.
$script:TaC9WindowsStartupComplete = $false
try {
    $form.Opacity = 0
    $form.TopMost = $false
} catch {}
$form.Add_Load({
    try {
        $form.SuspendLayout()
        try { $form.WindowState = [System.Windows.Forms.FormWindowState]::Maximized } catch {}
        try { $script:TaC9CardResizeTimer.Stop() } catch {}
        try { Initialize-TaC9FirstFrameCards } catch {}
        try { Update-TaC9HeaderApplyButtons } catch {}
        try { Update-TaC9WindowsTopSafeLayout } catch {}
        try { $form.PerformLayout() } catch {}
    } finally {
        try { $form.ResumeLayout($true) } catch {}
        try {
            $form.Opacity = 1
        } catch {}
    }
})
$form.Add_Shown({
    if ($script:TaC9WindowsStartupComplete) { return }
    $script:TaC9WindowsStartupComplete = $true
    try { $form.Activate(); $form.BringToFront() } catch {}
})
[void]$form.ShowDialog()

# V56_EXTERNAL_TOPMOST_WINDOWS: helper windows/folders opened by Windows app are promoted TopMost without minimizing the app.

# V57_SILENT_TWEAK_RUNNER: RUN NOW and Apply buttons run hidden with the TaC9 progress popup; no tweak PowerShell windows stay visible.

# V64_RESOLUTION_SCALING_SAFE_TOPMOST_FALSE_APPLIED

# V71_WINDOWS_MOUSEWHEEL_SCROLL_FIX


# TaC9 V95: no Memory Integrity actions run after the app closes.
# Memory Integrity / VBS only changes when the Core Isolation card is run manually or selected directly.



