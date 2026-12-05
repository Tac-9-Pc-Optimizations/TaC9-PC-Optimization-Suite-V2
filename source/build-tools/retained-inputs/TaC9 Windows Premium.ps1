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
if (-not (Test-TaC9StableLauncherAuthorization -AppId 'windows' -TicketPath $taC9GuardTicket)) {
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
$ScriptsDir = Join-Path $RuntimeBase "Scripts_v12_0_0_3"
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
Invoke-TaC9SilentRestoreProtectionPrep


# TaC9 V67: scripts are embedded inside this Windows app file and extracted to a hidden ProgramData runtime folder.
# This removes visible you-facing Scripts folders from the bundle and stops easy copy/paste stealing.
function Expand-TaC9EmbeddedWindowsScripts {
    try {
        $marker = Join-Path $ScriptsDir ".tac9_embedded_scripts_v13_0_12_2.marker"
        $common = Join-Path $ScriptsDir "_Common.ps1"
        if ((Test-Path -LiteralPath $marker) -and (Test-Path -LiteralPath $common)) {
            try {
                $si = Get-Item -LiteralPath $ScriptsDir -Force -ErrorAction SilentlyContinue
                if ($si) { $si.Attributes = $si.Attributes -bor [System.IO.FileAttributes]::Hidden -bor [System.IO.FileAttributes]::System }
            } catch {}
            return
        }

        if (Test-Path -LiteralPath $ScriptsDir) {
            try { Remove-Item -LiteralPath $ScriptsDir -Recurse -Force -ErrorAction SilentlyContinue } catch {}
        }
        New-Item -ItemType Directory -Path $ScriptsDir -Force | Out-Null

        $zipPath = Join-Path ([System.IO.Path]::GetTempPath()) ("TaC9_Windows_Scripts_V120003_RUNTIME_ONLY_" + [Guid]::NewGuid().ToString("N") + ".zip")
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
        [System.IO.File]::WriteAllBytes($zipPath, [Convert]::FromBase64String(($b64 -replace "\s", "")))
        try { Add-Type -AssemblyName System.IO.Compression.FileSystem -ErrorAction SilentlyContinue } catch {}
        [System.IO.Compression.ZipFile]::ExtractToDirectory($zipPath, $ScriptsDir)
        # V82: make Included Files available in hidden runtime so the power plan imports from every Apply route.
        try {
            $srcIncluded = Join-Path $AppRoot "Included Files"
            $dstIncluded = Join-Path $RuntimeBase "Included Files"
            if (Test-Path -LiteralPath $srcIncluded) {
                if (Test-Path -LiteralPath $dstIncluded) { Remove-Item -LiteralPath $dstIncluded -Recurse -Force -ErrorAction SilentlyContinue }
                Copy-Item -LiteralPath $srcIncluded -Destination $dstIncluded -Recurse -Force -ErrorAction SilentlyContinue
            }
        } catch {}
        Set-Content -LiteralPath $marker -Value ("TaC9 embedded scripts extracted for Personal Apply All: " + (Get-Date).ToString("o")) -Encoding UTF8 -Force
        try { Remove-Item -LiteralPath $zipPath -Force -ErrorAction SilentlyContinue } catch {}
        try {
            $si = Get-Item -LiteralPath $ScriptsDir -Force -ErrorAction SilentlyContinue
            if ($si) { $si.Attributes = $si.Attributes -bor [System.IO.FileAttributes]::Hidden -bor [System.IO.FileAttributes]::System }
        } catch {}
    } catch {
        try {
            Add-Type -AssemblyName System.Windows.Forms -ErrorAction SilentlyContinue
            [System.Windows.Forms.MessageBox]::Show("TaC9 could not prepare the protected Windows tweak scripts.`n`n$($_.Exception.Message)","TaC9 Script Prep Error","OK","Error") | Out-Null
        } catch {}
        throw
    }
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
    return @(5,6,18,19,31,32,33,34,35,36,37)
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
$script:TaC9ServiceProfileB64 = [Convert]::ToBase64String([IO.File]::ReadAllBytes((Join-Path $PSScriptRoot 'service-profile.json')))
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
function Ensure-TaC9Key { param([string]`$Path) if (-not (Test-Path -LiteralPath `$Path)) { New-Item -Path `$Path -Force | Out-Null } }
function Set-TaC9Dword { param([string]`$Path,[string]`$Name,[UInt32]`$Value) Add-TaC9BackupEntry `$Path `$Name; Ensure-TaC9Key `$Path; New-ItemProperty -LiteralPath `$Path -Name `$Name -PropertyType DWord -Value `$Value -Force | Out-Null; Write-Host "SET `$Path\`$Name = `$Value" -ForegroundColor Green }
function Remove-TaC9Value { param([string]`$Path,[string]`$Name) Add-TaC9BackupEntry `$Path `$Name; if (Test-Path -LiteralPath `$Path) { Remove-ItemProperty -LiteralPath `$Path -Name `$Name -ErrorAction SilentlyContinue; Write-Host "DEFAULT `$Path\`$Name removed" -ForegroundColor Yellow } else { Write-Host "DEFAULT `$Path does not exist" -ForegroundColor Yellow } }
function Invoke-TaC9Bcd { param([string[]]`$Args) try { Write-Host ('BCDEDIT ' + (`$Args -join ' ')) -ForegroundColor Cyan; & bcdedit.exe @Args; return `$LASTEXITCODE } catch { Write-Host `$_.Exception.Message -ForegroundColor Red; return 1 } }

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
    try { Add-Type -AssemblyName System.Windows.Forms; [System.Windows.Forms.MessageBox]::Show("Advanced tweak applied:`n`n`$TweakId`n`$ChoiceLabel`n`nBackup saved:`n`$BackupPath`n`nReboot recommended.","TaC9 Advanced Tweak Applied",'OK','Information') | Out-Null } catch {}
} catch {
    Save-TaC9Backup
    Write-Host "FAILED: `$(`$_.Exception.Message)" -ForegroundColor Red
    try { Add-Type -AssemblyName System.Windows.Forms; [System.Windows.Forms.MessageBox]::Show("Advanced tweak failed:`n`n`$TweakId`n`n`$(`$_.Exception.Message)","TaC9 Advanced Tweak Error",'OK','Error') | Out-Null } catch {}
}
try { Stop-Transcript | Out-Null } catch {}
Start-Sleep -Seconds 2
"@
        Set-Content -LiteralPath $runner -Value $cmd -Encoding UTF8 -Force
        return $runner
    } catch {
        [System.Windows.Forms.MessageBox]::Show("Could not create advanced registry runner:`n$($_.Exception.Message)","TaC9 Advanced Registry Error","OK","Error") | Out-Null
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
        if (`$t -match '(?i)found corrupt files and successfully repaired them') {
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
    if (`$ExitCode -notin @(0,3010) -or `$restoreText -match '(?im)^\s*Error:\s*\d+|source files could not be found|DISM failed|failed processing command') {
        return 'DISM RESULT: REPAIR FAILED - Windows could not complete the component-store repair. Open Logs for the error or repair source needed.'
    }
    if (`$restoreText -notmatch '(?i)The restore operation completed successfully') {
        return 'DISM RESULT: UNCLEAR - Windows did not return a recognized RestoreHealth completion result. Open Logs for details.'
    }
    if (`$scan.Success -and `$scan.Groups[2].Value -eq '0') {
        `$before = `$scan.Groups[1].Value -replace '\s+', ' '
        if (`$before -match '(?i)The component store is repairable\.|component store corruption was detected|The component store is corrupted') {
            return 'DISM RESULT: REPAIRED - ScanHealth found component-store corruption and RestoreHealth completed successfully.'
        }
        if (`$before -match '(?i)No component store corruption detected\.') {
            return 'DISM RESULT: CLEAN - ScanHealth found no component-store corruption and RestoreHealth completed successfully.'
        }
    }
    return 'DISM RESULT: COMPLETED - RestoreHealth succeeded, but the scan did not establish whether corruption was present before repair.'
}

function Get-TaC9SelectedImageResult {
    param([string]`$Text,[ValidateSet('DISM','SFC')][string]`$Phase,[int]`$ExitCode)
    `$allText = ([string]`$Text).Replace([string][char]0, '')
    `$verdicts = [regex]::Matches(`$allText, '(?im)^\s*(' + `$Phase + ' RESULT:[^\r\n]+)')
    if (`$verdicts.Count -gt 0) { return `$verdicts[`$verdicts.Count-1].Groups[1].Value.Trim() }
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
        if (`$t -match '(?i)found corrupt files and successfully repaired them') {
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
    if (`$ExitCode -notin @(0,3010) -or `$restoreText -match '(?im)^\s*Error:\s*\d+|source files could not be found|DISM failed|failed processing command') {
        return 'DISM RESULT: REPAIR FAILED - Windows could not complete the component-store repair. Open Logs for the error or repair source needed.'
    }
    if (`$restoreText -notmatch '(?i)The restore operation completed successfully') {
        return 'DISM RESULT: UNCLEAR - Windows did not return a recognized RestoreHealth completion result. Open Logs for details.'
    }
    if (`$scan.Success -and `$scan.Groups[2].Value -eq '0') {
        `$before = `$scan.Groups[1].Value -replace '\s+', ' '
        if (`$before -match '(?i)The component store is repairable\.|component store corruption was detected|The component store is corrupted') {
            return 'DISM RESULT: REPAIRED - ScanHealth found component-store corruption and RestoreHealth completed successfully.'
        }
        if (`$before -match '(?i)No component store corruption detected\.') {
            return 'DISM RESULT: CLEAN - ScanHealth found no component-store corruption and RestoreHealth completed successfully.'
        }
    }
    return 'DISM RESULT: COMPLETED - RestoreHealth succeeded, but the scan did not establish whether corruption was present before repair.'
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

function New-TaC9PersonalSettingsRestoreRunner {
    param([Parameter(Mandatory=$true)][string]$SnapshotPath,[Parameter(Mandatory=$true)][string]$ProgressPath)
    try {
        $stamp = Get-Date -Format 'yyyyMMdd_HHmmss'
        $runner = Join-Path $LogsDir ("TaC9_PERSONAL_SETTINGS_RESTORE_" + $stamp + '.ps1')
        $runLog = Join-Path $LogsDir ("TaC9_PERSONAL_SETTINGS_RESTORE_" + $stamp + '.log')
        $engine = Join-Path $ScriptsDir '40_TaC9_Personal_Settings_Snapshot.ps1'
        if (-not (Test-Path -LiteralPath $engine -PathType Leaf)) { throw "Snapshot engine is missing: $engine" }

        $snapshotLit = ([string]$SnapshotPath).Replace("'","''")
        $progressLit = ([string]$ProgressPath).Replace("'","''")
        $engineLit = ([string]$engine).Replace("'","''")
        $runLogLit = ([string]$runLog).Replace("'","''")
        $content = @"
`$ErrorActionPreference = 'Stop'
`$SnapshotPath = '$snapshotLit'
`$ProgressPath = '$progressLit'
`$SnapshotEngine = '$engineLit'
`$RunLog = '$runLogLit'
try { 'INIT|0|8|Starting saved Personal Settings restore...' | Set-Content -LiteralPath `$ProgressPath -Encoding UTF8 -Force } catch {}
try { Start-Transcript -Path `$RunLog -Force | Out-Null } catch {}
try {
    `$resultItems = @(& `$SnapshotEngine -Mode Restore -SnapshotPath `$SnapshotPath -ProgressPath `$ProgressPath)
    `$result = @(`$resultItems | Where-Object { `$null -ne `$_ -and `$_.PSObject.Properties.Name -contains 'Success' } | Select-Object -Last 1)
    if (-not `$result -or `$result.Count -lt 1 -or -not [bool]`$result[0].Success) { throw 'The snapshot engine did not return a successful restore result.' }
    try { Stop-Transcript | Out-Null } catch {}
    exit 0
} catch {
    `$message = 'Restore failed: ' + `$_.Exception.Message
    try { Add-Content -LiteralPath `$ProgressPath -Value ('ERROR|8|8|' + (`$message -replace '[\r\n\|]+',' ')) -Encoding UTF8 -Force } catch {}
    try { `$message | Add-Content -LiteralPath `$RunLog -Encoding UTF8 -Force } catch {}
    try { Stop-Transcript | Out-Null } catch {}
    exit 71
}
"@
        Set-Content -LiteralPath $runner -Value $content -Encoding UTF8 -Force
        $tokens = $null
        $parseErrors = $null
        [System.Management.Automation.Language.Parser]::ParseFile($runner, [ref]$tokens, [ref]$parseErrors) | Out-Null
        if ($parseErrors -and $parseErrors.Count -gt 0) {
            throw (($parseErrors | Select-Object -First 3 | ForEach-Object { $_.Message }) -join ' | ')
        }
        return $runner
    } catch {
        [System.Windows.Forms.MessageBox]::Show("Could not create the Personal Settings restore runner:`n$($_.Exception.Message)",'TaC9 Restore Error','OK','Error') | Out-Null
        return $null
    }
}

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

function New-TaC9PersonalSettingsRunner {
    param([string]$ProgressPath, [string]$WindowsSearchChoice = "", [string]$Win32PriorityChoice = "42", [string]$AdobeCompatibilityChoice = "No")
    try {
        if ([string]::IsNullOrWhiteSpace($ProgressPath)) { $ProgressPath = Join-Path $LogsDir ("TaC9_PERSONAL_PROFILE_PROGRESS_" + (Get-Date -Format "yyyyMMdd_HHmmss") + ".txt") }
        $stamp = Get-Date -Format "yyyyMMdd_HHmmss"
        $runner = Join-Path $LogsDir ("TaC9_PERSONAL_SETTINGS_PROFILE_" + $stamp + ".ps1")
        $runLog = Join-Path $LogsDir ("TaC9_PERSONAL_SETTINGS_PROFILE_" + $stamp + ".log")
        $servicesPath = Join-Path $LogsDir ("TaC9_PERSONAL_SERVICES_PROFILE_" + $stamp + ".json")
        $advancedPath = Join-Path $LogsDir ("TaC9_PERSONAL_ADVANCED_PROFILE_" + $stamp + ".json")
        $scriptsPath = Join-Path $LogsDir ("TaC9_PERSONAL_SCRIPT_STEPS_" + $stamp + ".json")
        $snapshotPath = Join-Path $script:TaC9PersonalSettingsBackupRoot ("PersonalSettings_" + $stamp + "_" + [guid]::NewGuid().ToString("N").Substring(0,8))

        $selectedServices = @($script:TaC9ServiceProfile | Where-Object { ($script:TaC9UpdateProtectedServices -notcontains (Get-TaC9BaseServiceName ([string]$_.Name))) -and -not (Test-TaC9BlockedAsusService $_) -and -not (Test-TaC9ProtectedDualPcStreamingService $_) -and (Get-TaC9ServiceToggleState ([string]$_.Name)) })
        if (-not $selectedServices) { $selectedServices = @() }
        # Personal Settings asks before running whether Windows Search should stay enabled or be disabled.
        # This modifies only the generated Personal Settings services profile for this run.
        try {
            $ws = @($selectedServices | Where-Object { [string]$_.Name -eq 'WSearch' } | Select-Object -First 1)
            if ($ws -and $ws.Count -gt 0) {
                if ([string]$WindowsSearchChoice -eq 'Enable') {
                    $ws[0].StartMode = 'Auto'
                    $ws[0].State = 'Running'
                } elseif ([string]$WindowsSearchChoice -eq 'Disable') {
                    $ws[0].StartMode = 'Disabled'
                    $ws[0].State = 'Stopped'
                }
            }
        } catch {}

        ($selectedServices | Select-Object Name,DisplayName,State,StartMode | ConvertTo-Json -Depth 6) | Set-Content -LiteralPath $servicesPath -Encoding UTF8 -Force

        $adv = @(Get-TaC9PersonalAdvancedBestSettings)
        ($adv | ConvertTo-Json -Depth 6) | Set-Content -LiteralPath $advancedPath -Encoding UTF8 -Force

        # Power plan is included here even though Set 3 alone normally would not include it.
        # Then Set 3 scripts run, with Full System Cleanup forced last before DISM/SFC and final safe network repair.
        $scriptSteps = @(
            [PSCustomObject]@{ Name='TaC-_-9 Power Plan V2'; Script='07_Power_Plan_CPU_Responsiveness.ps1' },
            [PSCustomObject]@{ Name='Disable Fullscreen Optimizations + Latency Profile'; Script='04_Latency_FSO_MPO_BCD.ps1' },
            [PSCustomObject]@{ Name='Disable Telemetry - Startup Apps Safe'; Script='02_Disable_Telemetry.ps1' },
            [PSCustomObject]@{ Name='Custom Performance Visual Effects'; Script='13_Adjust_For_Best_Performance.ps1' },
            [PSCustomObject]@{ Name='Disable Notifications'; Script='14_Disable_Notifications.ps1' },
            [PSCustomObject]@{ Name='Disable Resume'; Script='15_Disable_Resume.ps1' },
            [PSCustomObject]@{ Name='Disable Xbox Game Bar'; Script='16_Disable_Xbox_Game_Bar.ps1' },
            [PSCustomObject]@{ Name='Startup Apps Performance - RustDesk/TaC9/ISLC Safe'; Script='17_Disable_All_Startup_Apps.ps1' },
            [PSCustomObject]@{ Name='Privacy / Activity / Location / Consumer Features'; Script='22_Privacy_Activity_Location_ConsumerFeatures.ps1' },
            [PSCustomObject]@{ Name='Remove Widgets / Copilot / Windows AI'; Script='23_Widgets_Copilot_Windows_AI_Remove.ps1' },
            [PSCustomObject]@{ Name='Microsoft Edge Debloat'; Script='24_Microsoft_Edge_Debloat.ps1' },
            [PSCustomObject]@{ Name='File Explorer Performance Layout'; Script='25_File_Explorer_Performance_Layout.ps1' },
            [PSCustomObject]@{ Name='Network IPv4 Preferred + Teredo Disabled'; Script='26_Network_IPv4_Preferred_Teredo_Disable.ps1' },


            [PSCustomObject]@{ Name='Hard Notification Center Disable'; Script='29_Hard_Notification_Center_Disable.ps1' },
            [PSCustomObject]@{ Name='RDP Unsigned File Warnings Disable - CAUTION'; Script='30_RDP_Unsigned_File_Warnings_Disable_CAUTION.ps1' },
            [PSCustomObject]@{ Name='Full System Cleanup - Store/Update Safe'; Script='06_Full_System_Cleanup.ps1' },
            [PSCustomObject]@{ Name='Compatibility-Safe Windows Services'; Script='39_TaC9_Lean_Compatibility_Services.ps1' },
            [PSCustomObject]@{ Name='MSIX x64 Framework Compatibility'; Script='41_TaC9_MSIX_Framework_Repair.ps1' },
            [PSCustomObject]@{ Name='Start / Search Suggestion Protection'; Script='44_TaC9_Start_Search_Suggestion_Protection.ps1' },
            [PSCustomObject]@{ Name='Final Mouse/USB/HID Safety Restore'; Script='99_Final_Mouse_USB_HID_Safety_Restore.ps1' }

        )
        $optionalCompatibilitySteps = New-Object System.Collections.Generic.List[object]
        if ([string]$AdobeCompatibilityChoice -eq 'Yes') {
            $optionalCompatibilitySteps.Add([PSCustomObject]@{ Name='Adobe Microsoft Runtime Compatibility'; Script='42_TaC9_Adobe_Content_Compatibility.ps1' }) | Out-Null
        }
        if ($optionalCompatibilitySteps.Count -gt 0) {
            $orderedSteps = New-Object System.Collections.Generic.List[object]
            $optionalStepsInserted = $false
            foreach ($scriptStep in @($scriptSteps)) {
                if (-not $optionalStepsInserted -and [string]$scriptStep.Script -eq '44_TaC9_Start_Search_Suggestion_Protection.ps1') {
                    foreach ($optionalStep in $optionalCompatibilitySteps) { $orderedSteps.Add($optionalStep) | Out-Null }
                    $optionalStepsInserted = $true
                }
                $orderedSteps.Add($scriptStep) | Out-Null
            }
            if (-not $optionalStepsInserted) {
                foreach ($optionalStep in $optionalCompatibilitySteps) { $orderedSteps.Add($optionalStep) | Out-Null }
            }
            $scriptSteps = @($orderedSteps.ToArray())
        }
        ($scriptSteps | ConvertTo-Json -Depth 6) | Set-Content -LiteralPath $scriptsPath -Encoding UTF8 -Force

        $scriptDirLit = ([string]$ScriptsDir).Replace("'","''")
        $logsLit = ([string]$LogsDir).Replace("'","''")
        $progressLit = ([string]$ProgressPath).Replace("'","''")
        $runLogLit = ([string]$runLog).Replace("'","''")
        $servicesLit = ([string]$servicesPath).Replace("'","''")
        $advancedLit = ([string]$advancedPath).Replace("'","''")
        $scriptsLit = ([string]$scriptsPath).Replace("'","''")
        $stateLit = ([string]$script:TaC9AdvancedRegistryStatePath).Replace("'","''")
        $snapshotLit = ([string]$snapshotPath).Replace("'","''")
        $bundleRootLit = ([string](TaC9-FindRoot -Start $AppRoot)).Replace("'","''")
        $win32PriorityValue = 42
        if ([string]$Win32PriorityChoice -eq '38') { $win32PriorityValue = 38 }
        $adobeModeValue = if ([string]$AdobeCompatibilityChoice -eq 'Yes') { '1' } else { '0' }
        Save-TaC9PersonalProfileTarget -Win32PrioritySeparation $win32PriorityValue

        $content = @"
`$ErrorActionPreference = 'Continue'
`$ScriptDir = '$scriptDirLit'
`$BundleRoot = '$bundleRootLit'
`$env:TAC9_BUNDLE_ROOT = '$bundleRootLit'
`$LogsDir = '$logsLit'
`$ProgressFile = '$progressLit'
`$MasterLog = '$runLogLit'
`$ServicesPath = '$servicesLit'
`$AdvancedPath = '$advancedLit'
`$ScriptStepsPath = '$scriptsLit'
`$AdvStatePath = '$stateLit'
`$SnapshotPath = '$snapshotLit'
`$SnapshotEngine = Join-Path `$ScriptDir '40_TaC9_Personal_Settings_Snapshot.ps1'
`$Win32PrioritySeparation = [UInt32]$win32PriorityValue
`$env:TAC9_WIN32_PRIORITY_SEPARATION = [string]`$Win32PrioritySeparation
`$env:TAC9_ADOBE_COMPATIBILITY_MODE = '$adobeModeValue'
`$env:TAC9_DEFER_EXPLORER_RESTART = '1'

function Write-TaC9Progress {
  param([string]`$State,[int]`$Index,[int]`$Total,[string]`$Message)
  try {
    `$safe = ([string]`$Message).Replace([string][char]13,' ').Replace([string][char]10,' ').Replace('|',' ')
    `$line = ("{0}|{1}|{2}|{3}" -f `$State,`$Index,`$Total,`$safe) + [Environment]::NewLine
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
function Ensure-Key { param([string]`$Path) if (-not (Test-Path -LiteralPath `$Path)) { New-Item -Path `$Path -Force | Out-Null } }
function Set-Dword { param([string]`$Path,[string]`$Name,[UInt32]`$Value) Ensure-Key `$Path; New-ItemProperty -LiteralPath `$Path -Name `$Name -PropertyType DWord -Value `$Value -Force | Out-Null }
function Remove-Val { param([string]`$Path,[string]`$Name) if (Test-Path -LiteralPath `$Path) { Remove-ItemProperty -LiteralPath `$Path -Name `$Name -ErrorAction SilentlyContinue } }
function Save-AdvState { param([object]`$Item) try { `$stateObj = [ordered]@{}; if (Test-Path -LiteralPath `$AdvStatePath) { `$raw = Get-Content -LiteralPath `$AdvStatePath -Raw -ErrorAction SilentlyContinue; if (-not [string]::IsNullOrWhiteSpace(`$raw)) { `$old = `$raw | ConvertFrom-Json -ErrorAction SilentlyContinue; if (`$old) { foreach (`$p in `$old.PSObject.Properties) { `$stateObj[`$p.Name] = `$p.Value } } } }; `$stateObj[[string]`$Item.Id] = [PSCustomObject]@{ Label=[string]`$Item.Label; Value=[string]`$Item.Value; AppliedAt=(Get-Date).ToString('yyyy-MM-dd HH:mm:ss') }; (`$stateObj | ConvertTo-Json -Depth 6) | Set-Content -LiteralPath `$AdvStatePath -Encoding UTF8 -Force } catch {} }
function Find-ServiceMatch { param([string]`$WantedName) if ([string]::IsNullOrWhiteSpace(`$WantedName)) { return `$null }; try { `$escaped=`$WantedName.Replace("'","''"); `$s=Get-CimInstance Win32_Service -Filter "Name='`$escaped'" -ErrorAction SilentlyContinue | Select-Object -First 1; if (`$s) { return `$s } } catch {}; if (`$WantedName -match '^(.*)_[0-9A-Fa-f]+$') { `$base=`$Matches[1]; try { return (Get-CimInstance Win32_Service -ErrorAction SilentlyContinue | Where-Object { `$_.Name -like (`$base + '_*') } | Select-Object -First 1) } catch {} }; return `$null }
function Invoke-ServiceStateBounded { param([string]`$ServiceName,[bool]`$ShouldRun,[int]`$TimeoutMilliseconds=1500) if ([string]::IsNullOrWhiteSpace(`$ServiceName)) { return 'Missing' }; `$before=Find-ServiceMatch `$ServiceName; if (`$before) { `$beforeState=[string]`$before.State; if (`$ShouldRun -and `$beforeState -eq 'Running') { return 'Running' }; if (-not `$ShouldRun -and `$beforeState -eq 'Stopped') { return 'Stopped' } }; `$scExe=Join-Path `$env:WINDIR 'System32\sc.exe'; if (-not (Test-Path -LiteralPath `$scExe -PathType Leaf)) { `$scExe='sc.exe' }; `$verb=if(`$ShouldRun){'start'}else{'stop'}; try { `$control=Start-Process -FilePath `$scExe -ArgumentList @(`$verb,`$ServiceName) -WindowStyle Hidden -PassThru -ErrorAction Stop; if (-not `$control.WaitForExit([Math]::Max(250,`$TimeoutMilliseconds))) { try { Stop-Process -Id `$control.Id -Force -ErrorAction SilentlyContinue } catch {}; return 'RequestTimedOut' } } catch { return 'RequestFailed' }; `$deadline=(Get-Date).AddMilliseconds([Math]::Max(250,`$TimeoutMilliseconds)); do { `$current=Find-ServiceMatch `$ServiceName; if (`$current) { `$state=[string]`$current.State; if (`$ShouldRun -and `$state -eq 'Running') { return 'Running' }; if (-not `$ShouldRun -and `$state -eq 'Stopped') { return 'Stopped' } }; Start-Sleep -Milliseconds 100 } while ((Get-Date) -lt `$deadline); if (`$current) { return [string]`$current.State }; return 'Unknown' }
function ScConfigQuiet { param([string]`$ServiceName,[string]`$StartValue) try { `$out = & sc.exe config `$ServiceName start= `$StartValue 2>&1 | Out-String; `$code=`$LASTEXITCODE; if (`$code -eq 0 -and `$out -match 'SUCCESS') { return 'OK' }; if (`$out -match 'OpenService FAILED 5|FAILED 5|Access is denied') { return 'LOCKED' }; if (`$out -match 'FAILED 87|parameter is incorrect') { return 'UNSUPPORTED' }; return 'FAILED' } catch { return 'FAILED' } }
function Set-StartupSafe { param([string]`$ServiceName,[string]`$StartMode) `$m=([string]`$StartMode).Trim(); `$defenderPattern='^(mpssvc|WinDefend|WdNisSvc|SecurityHealthService|wscsvc|Sense|webthreatdef.*)$'; `$wifiPattern='^(WlanSvc|WFDSConMgrSvc)$'; if (`$ServiceName -match `$defenderPattern) { Write-Host ('SKIP: ' + `$ServiceName + ' is Defender/Windows Security protected.') -ForegroundColor Yellow; return 'SKIPPED_DEFENDER' }; if (`$ServiceName -match `$wifiPattern) { Write-Host ('SKIP: ' + `$ServiceName + ' is Wi-Fi protected.') -ForegroundColor Yellow; return 'SKIPPED_WIFI' }; try { switch -Regex (`$m) { '^(Auto|Automatic)$' { Set-Service -Name `$ServiceName -StartupType Automatic -ErrorAction Stop; return 'OK' } '^Manual$' { Set-Service -Name `$ServiceName -StartupType Manual -ErrorAction Stop; return 'OK' } '^Disabled$' { Set-Service -Name `$ServiceName -StartupType Disabled -ErrorAction Stop; return 'OK' } default { Set-Service -Name `$ServiceName -StartupType Manual -ErrorAction Stop; return 'OK' } } } catch { switch -Regex (`$m) { '^(Auto|Automatic)$' { return (ScConfigQuiet `$ServiceName 'auto') } '^Manual$' { return (ScConfigQuiet `$ServiceName 'demand') } '^Disabled$' { return (ScConfigQuiet `$ServiceName 'disabled') } default { return (ScConfigQuiet `$ServiceName 'demand') } } } }
function Stop-AfterStartupChangeSafe { param([string]`$ServiceName) try { if ([string]::IsNullOrWhiteSpace(`$ServiceName)) { return 'Missing' }; if (`$ServiceName -eq 'WSearch') { try { & sc.exe config WSearch start= disabled 2>&1 | Out-Null } catch {}; try { Set-ItemProperty -Path 'HKLM:\SYSTEM\CurrentControlSet\Services\WSearch' -Name Start -Type DWord -Value 4 -Force -ErrorAction SilentlyContinue } catch {}; `$request=Invoke-ServiceStateBounded `$ServiceName `$false 1200; try { Stop-Process -Name SearchIndexer -Force -ErrorAction SilentlyContinue } catch {}; try { Stop-Process -Name SearchProtocolHost -Force -ErrorAction SilentlyContinue } catch {}; try { Stop-Process -Name SearchFilterHost -Force -ErrorAction SilentlyContinue } catch {}; return `$request }; return (Invoke-ServiceStateBounded `$ServiceName `$false 1200) } catch { return 'RequestFailed' } }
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
        if (`$t -match '(?i)found corrupt files and successfully repaired them') {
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
    if (`$ExitCode -notin @(0,3010) -or `$restoreText -match '(?im)^\s*Error:\s*\d+|source files could not be found|DISM failed|failed processing command') {
        return 'DISM RESULT: REPAIR FAILED - Windows could not complete the component-store repair. Open Logs for the error or repair source needed.'
    }
    if (`$restoreText -notmatch '(?i)The restore operation completed successfully') {
        return 'DISM RESULT: UNCLEAR - Windows did not return a recognized RestoreHealth completion result. Open Logs for details.'
    }
    if (`$scan.Success -and `$scan.Groups[2].Value -eq '0') {
        `$before = `$scan.Groups[1].Value -replace '\s+', ' '
        if (`$before -match '(?i)The component store is repairable\.|component store corruption was detected|The component store is corrupted') {
            return 'DISM RESULT: REPAIRED - ScanHealth found component-store corruption and RestoreHealth completed successfully.'
        }
        if (`$before -match '(?i)No component store corruption detected\.') {
            return 'DISM RESULT: CLEAN - ScanHealth found no component-store corruption and RestoreHealth completed successfully.'
        }
    }
    return 'DISM RESULT: COMPLETED - RestoreHealth succeeded, but the scan did not establish whether corruption was present before repair.'
}

function Get-DismSummary {
    param([string]`$Text,[int]`$ExitCode)
    return Get-TaC9NativeRepairVerdict -Phase DISM -Text `$Text -ExitCode `$ExitCode
}
function Get-SfcSummary {
    param([string]`$Text,[int]`$ExitCode)
    return Get-TaC9NativeRepairVerdict -Phase SFC -Text `$Text -ExitCode `$ExitCode
}
function Read-TaC9ProcessText {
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

function Get-TaC9ProcessPercent {
    param([string]`$Text,[ValidateSet('DISM','SFC')][string]`$Phase)

    if ([string]::IsNullOrWhiteSpace(`$Text)) { return `$null }
    `$pattern = if (`$Phase -eq 'SFC') {
        '(?i)(?:verification(?:\s+phase\s+of\s+system\s+scan)?|scan)\s+(\d{1,3})\s*%'
    } else {
        '(?<!\d)(\d{1,3}(?:[\.,]\d+)?)\s*%'
    }
    `$matches = [regex]::Matches([string]`$Text,`$pattern)
    if (`$matches.Count -lt 1) { return `$null }
    `$raw = `$matches[`$matches.Count - 1].Groups[1].Value.Replace(',','.')
    `$value = 0.0
    if (-not [double]::TryParse(`$raw,[Globalization.NumberStyles]::Float,[Globalization.CultureInfo]::InvariantCulture,[ref]`$value)) { return `$null }
    return [Math]::Min(100.0,[Math]::Max(0.0,`$value))
}

function Wait-TaC9ProcessExitTick {
    param([object]`$Process,[int]`$Milliseconds = 250)

    if (`$null -eq `$Process) { return `$true }
    try { return [bool]`$Process.WaitForExit([Math]::Max(0,`$Milliseconds)) } catch {}
    try { `$Process.Refresh(); return [bool]`$Process.HasExited } catch {}
    try { return (`$null -eq (Get-Process -Id ([int]`$Process.Id) -ErrorAction SilentlyContinue)) } catch { return `$true }
}

function Test-TaC9ProcessCompletionMarker {
    param([string]`$Text,[ValidateSet('DISM','SFC')][string]`$Phase)

    if ([string]::IsNullOrWhiteSpace(`$Text)) { return `$false }
    if (`$Phase -eq 'DISM') {
        return [bool]([string]`$Text -match '(?im)^\s*(?:The restore operation completed successfully\.|The operation completed successfully\.)\s*`$')
    }
    return [bool]([string]`$Text -match '(?i)Verification\s+100%\s+complete|Windows Resource Protection (?:did not find any integrity violations|found corrupt files|could not perform the requested operation)')
}

function Run-ProcessStep {
    param([string]`$Name,[string]`$File,[string]`$ArgLine,[int]`$StartPct,[int]`$EndPct,[string]`$Phase)

    `$out = Join-Path `$LogsDir (('TaC9_PERSONAL_' + `$Phase + '_' + (Get-Date -Format 'yyyyMMdd_HHmmss') + '.out.log'))
    `$err = Join-Path `$LogsDir (('TaC9_PERSONAL_' + `$Phase + '_' + (Get-Date -Format 'yyyyMMdd_HHmmss') + '.err.log'))
    `$checkOut = Join-Path `$LogsDir (('TaC9_PERSONAL_' + `$Phase + '_CHECKHEALTH_' + (Get-Date -Format 'yyyyMMdd_HHmmss') + '.out.log'))
    `$checkErr = Join-Path `$LogsDir (('TaC9_PERSONAL_' + `$Phase + '_CHECKHEALTH_' + (Get-Date -Format 'yyyyMMdd_HHmmss') + '.err.log'))
    `$checkText = ''
    `$exit = 98

    try {
        if ([string]::IsNullOrWhiteSpace(`$ArgLine)) { throw 'Missing process arguments for ' + `$Name }
        if (`$Phase -eq 'DISM') {
            Write-TaC9Progress 'IMAGE_PROGRESS' 0 100 'DISM ScanHealth is checking whether Windows image repair is needed...'
            `$checkProcess = Start-Process -FilePath `$File -ArgumentList '/Online /Cleanup-Image /ScanHealth /English' -WindowStyle Hidden -PassThru -RedirectStandardOutput `$checkOut -RedirectStandardError `$checkErr
            `$checkHeartbeat = Get-Date
            `$checkExited = `$false
            while (-not `$checkExited) {
                `$checkExited = Wait-TaC9ProcessExitTick -Process `$checkProcess -Milliseconds 250
                if (((Get-Date) - `$checkHeartbeat).TotalSeconds -ge 8) {
                    Write-TaC9Progress 'IMAGE_PROGRESS' 0 100 'DISM ScanHealth is still running. Windows has not returned a percentage for this short verification phase.'
                    `$checkHeartbeat = Get-Date
                }
                if (-not `$checkExited) { Start-Sleep -Milliseconds 150 }
            }
            try { `$checkProcess.WaitForExit() } catch {}
            `$checkText = (Read-TaC9ProcessText `$checkOut) + [Environment]::NewLine + (Read-TaC9ProcessText `$checkErr)
                    `$checkText = "TAC9_SCANHEALTH_BEGIN`n" + `$checkText + "`nTAC9_SCANHEALTH_END:" + [int]`$checkProcess.ExitCode + "`nTAC9_RESTOREHEALTH_BEGIN`n"
        } else {
            Write-TaC9Progress 'IMAGE_PROGRESS' 0 100 'SFC /scannow is starting. Waiting for Windows to report verification progress...'
        }

        `$process = Start-Process -FilePath `$File -ArgumentList `$ArgLine -WindowStyle Hidden -PassThru -RedirectStandardOutput `$out -RedirectStandardError `$err
        `$lastToolPercent = -1.0
        `$lastReportedPercent = 0
        `$lastHeartbeat = [DateTime]::MinValue
        `$completionReported = `$false
        `$processExited = `$false
        while (-not `$processExited) {
            `$processExited = Wait-TaC9ProcessExitTick -Process `$process -Milliseconds 250
            `$liveText = (Read-TaC9ProcessText `$out) + [Environment]::NewLine + (Read-TaC9ProcessText `$err)
            `$toolPercent = Get-TaC9ProcessPercent -Text `$liveText -Phase `$Phase
            `$windowsReportedCompletion = (Test-TaC9ProcessCompletionMarker -Text `$liveText -Phase `$Phase) -or (`$null -ne `$toolPercent -and [double]`$toolPercent -ge 99.95)
            if (`$windowsReportedCompletion) {
                if (-not `$completionReported) {
                    Write-TaC9Progress 'IMAGE_PROGRESS' 100 100 (`$Name + ' reached 100%. Windows reported completion; TaC9 is finalizing the result...')
                    `$completionReported = `$true
                }
                if (`$null -ne `$toolPercent) { `$lastToolPercent = [double]`$toolPercent }
                `$lastReportedPercent = 100
                `$lastHeartbeat = Get-Date
            } elseif (`$null -ne `$toolPercent -and [Math]::Abs([double]`$toolPercent - `$lastToolPercent) -ge 0.1) {
                `$reported = [Math]::Min(99,[Math]::Max(0,[int][Math]::Round([double]`$toolPercent,0)))
                Write-TaC9Progress 'IMAGE_PROGRESS' `$reported 100 (`$Name + ' live progress: ' + ([Math]::Round([double]`$toolPercent,1)) + '% reported by Windows.')
                `$lastToolPercent = [double]`$toolPercent
                `$lastReportedPercent = `$reported
                `$lastHeartbeat = Get-Date
            } elseif (((Get-Date) - `$lastHeartbeat).TotalSeconds -ge 12) {
                `$displayPercent = if (`$lastToolPercent -ge 0.0) { `$lastToolPercent.ToString('0.0',[Globalization.CultureInfo]::InvariantCulture) + '%' } else { 'waiting for the first percentage' }
                Write-TaC9Progress 'IMAGE_PROGRESS' `$lastReportedPercent 100 (`$Name + ' is still running at ' + `$displayPercent + '. Waiting for the next update from Windows.')
                `$lastHeartbeat = Get-Date
            }
            if (-not `$processExited) { Start-Sleep -Milliseconds 250 }
        }
        try { `$process.WaitForExit() } catch {}
        `$exit = [int]`$process.ExitCode
    } catch {
        `$exit = 98
        try { `$_.Exception.Message | Set-Content -LiteralPath `$err -Encoding UTF8 -Force } catch {}
    }

    `$text = [string]`$checkText + [Environment]::NewLine + (Read-TaC9ProcessText `$out) + [Environment]::NewLine + (Read-TaC9ProcessText `$err)
    if (`$exit -eq 0) {
        Write-TaC9Progress 'IMAGE_PROGRESS' 100 100 (`$Name + ' finished successfully. The final Windows result was captured.')
    } else {
        Write-TaC9Progress 'IMAGE_PROGRESS' 100 100 (`$Name + ' finished with exit code ' + `$exit + '. Open Logs for the Windows result.')
    }
    if (`$Phase -eq 'DISM') {
        return @{ ExitCode=`$exit; Summary=(Get-DismSummary `$text `$exit) }
    }
    return @{ ExitCode=`$exit; Summary=(Get-SfcSummary `$text `$exit) }
}

`$applyLockPath = Join-Path `$LogsDir 'TaC9_PERSONAL_SETTINGS_ACTIVE.lock'
try {
  `$applyLockStream = [IO.FileStream]::new(`$applyLockPath,[IO.FileMode]::OpenOrCreate,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)
  `$lockText = 'PID=' + `$PID + '; Started=' + (Get-Date).ToString('o') + '; Runner=' + `$MyInvocation.MyCommand.Path
  `$lockBytes = [Text.UTF8Encoding]::new(`$false).GetBytes(`$lockText)
  `$applyLockStream.SetLength(0)
  `$applyLockStream.Write(`$lockBytes,0,`$lockBytes.Length)
  `$applyLockStream.Flush()
} catch {
  Write-TaC9Progress 'ERROR' 0 100 'Another TaC-_-9s Personal Settings run is already active. The duplicate run was blocked.'
  try { ('Duplicate Personal Settings run blocked: ' + `$_.Exception.Message) | Set-Content -LiteralPath (`$ProgressFile + '.duplicate-run.log') -Encoding UTF8 -Force } catch {}
  exit 73
}
Write-TaC9Progress 'INIT' 0 100 'Starting TaC-_-9s Personal Settings worker...'
try { Start-Transcript -Path `$MasterLog -Force | Out-Null } catch {}
function Read-TaC9JsonArray {
  param([string]`$Path)
  try {
    if (-not (Test-Path -LiteralPath `$Path)) { return @() }
    `$raw = Get-Content -LiteralPath `$Path -Raw -ErrorAction Stop
    if ([string]::IsNullOrWhiteSpace(`$raw)) { return @() }
    `$obj = `$raw | ConvertFrom-Json -ErrorAction Stop
    `$list = New-Object System.Collections.ArrayList
    foreach (`$x in @(`$obj)) {
      if (`$null -eq `$x) { continue }
      if (`$x -is [System.Array]) {
        foreach (`$y in `$x) { if (`$null -ne `$y) { [void]`$list.Add(`$y) } }
      } else {
        [void]`$list.Add(`$x)
      }
    }
    return @(`$list.ToArray())
  } catch { return @() }
}
`$services = @(Read-TaC9JsonArray `$ServicesPath)
`$adv = @(Read-TaC9JsonArray `$AdvancedPath)
try {
  if (Test-Path -LiteralPath `$AdvStatePath) {
    `$stateRaw = Get-Content -LiteralPath `$AdvStatePath -Raw -ErrorAction SilentlyContinue
    if (-not [string]::IsNullOrWhiteSpace(`$stateRaw)) {
      `$state = `$stateRaw | ConvertFrom-Json -ErrorAction SilentlyContinue
      if (`$state -and (`$state.PSObject.Properties.Name -contains 'CSRSS_PRIORITY TSC_SYNC_POLICY DISABLE_INTERRUPT_STEERING THREADED_DPC IO_LATENCY_CAP IO_PAGE_LOCK_LIMIT QUEUED_PRESENT_LIMIT')) {
        `$state.PSObject.Properties.Remove('CSRSS_PRIORITY TSC_SYNC_POLICY DISABLE_INTERRUPT_STEERING THREADED_DPC IO_LATENCY_CAP IO_PAGE_LOCK_LIMIT QUEUED_PRESENT_LIMIT')
        `$state | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath `$AdvStatePath -Encoding UTF8 -Force
      }
    }
  }
} catch {}
`$steps = @(Read-TaC9JsonArray `$ScriptStepsPath)
`$total = [Math]::Max(1, @(`$services).Count + @(`$adv).Count + @(`$steps).Count + 6)
`$idx = 0
`$scriptFailureCount = 0

try {
  `$runtimeBase = Split-Path -Parent `$ScriptDir
  `$srcIncluded = Join-Path `$BundleRoot 'Apps\Windows\Included Files'
  `$dstIncluded = Join-Path `$runtimeBase 'Included Files'
  if (Test-Path -LiteralPath `$srcIncluded) {
    if (-not (Test-Path -LiteralPath `$dstIncluded)) { New-Item -ItemType Directory -Path `$dstIncluded -Force | Out-Null }
    Copy-Item -LiteralPath (Join-Path `$srcIncluded '*') -Destination `$dstIncluded -Recurse -Force -ErrorAction SilentlyContinue
    Write-TaC9Progress 'OK' `$idx `$total 'Included Files copied to hidden runtime so the TaC-_-9s power plan can import correctly.'
  } else {
    Write-TaC9Progress 'WARN' `$idx `$total ('Included Files source missing, power plan may be skipped: ' + `$srcIncluded)
  }
} catch {
  Write-TaC9Progress 'WARN' `$idx `$total ('Could not copy Included Files to runtime: ' + `$_.Exception.Message)
}

Write-TaC9Progress 'START' `$idx `$total 'TaC-_-9s Personal Settings started. Saving and validating a rollback snapshot before any setting changes...'
`$idx++
try {
  if (-not (Test-Path -LiteralPath `$SnapshotEngine -PathType Leaf)) { throw 'Personal Settings snapshot engine is missing.' }
  `$backupItems = @(& `$SnapshotEngine -Mode Backup -SnapshotPath `$SnapshotPath -AdvancedStatePath `$AdvStatePath -ProgressPath `$ProgressFile)
  `$backupResult = @(`$backupItems | Where-Object { `$null -ne `$_ -and `$_.PSObject.Properties.Name -contains 'Success' } | Select-Object -Last 1)
  if (-not `$backupResult -or `$backupResult.Count -lt 1 -or -not [bool]`$backupResult[0].Success) { throw 'The Personal Settings snapshot did not return a validated result.' }
  Write-TaC9Progress 'BACKUP_OK' `$idx `$total ('Validated rollback snapshot saved: ' + `$SnapshotPath)
} catch {
  Write-TaC9Progress 'ERROR' `$idx `$total ('Personal Settings was stopped before any optimization because the rollback snapshot failed: ' + `$_.Exception.Message)
  try { Stop-Transcript | Out-Null } catch {}
  exit 70
}

Write-TaC9Progress 'RESTORE' `$idx `$total 'Creating and verifying one restore point before TaC-_-9s Personal Settings...'
try {
  try { New-Item -Path 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\SystemRestore' -Force | Out-Null } catch {}
  try { Set-ItemProperty -Path 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\SystemRestore' -Name 'SystemRestorePointCreationFrequency' -Type DWord -Value 0 -Force -ErrorAction SilentlyContinue } catch {}
  try { Enable-ComputerRestore -Drive (`$env:SystemDrive + '\') -ErrorAction SilentlyContinue | Out-Null } catch {}
  try { Set-Service -Name VSS -StartupType Manual -ErrorAction SilentlyContinue; [void](Invoke-ServiceStateBounded 'VSS' `$true 1500) } catch {}
  try { Set-Service -Name swprv -StartupType Manual -ErrorAction SilentlyContinue; [void](Invoke-ServiceStateBounded 'swprv' `$true 1500) } catch {}
  `$beforeSeq = `$null; try { `$beforeSeq = (Get-ComputerRestorePoint | Sort-Object SequenceNumber -Descending | Select-Object -First 1).SequenceNumber } catch {}
  `$oldWarningPreference = `$WarningPreference
  try { `$WarningPreference = 'Stop'; Checkpoint-Computer -Description ('TaC-_-9s Personal Settings Before Apply ' + (Get-Date -Format 'yyyy-MM-dd HH:mm:ss')) -RestorePointType 'MODIFY_SETTINGS' -ErrorAction Stop } catch { `$rpWarn = `$_.Exception.Message; Write-TaC9Progress 'WARN' `$idx `$total ('Restore point command warning/error: ' + `$rpWarn) } finally { `$WarningPreference = `$oldWarningPreference }
  Start-Sleep -Seconds 2
  `$latest = `$null; try { `$latest = Get-ComputerRestorePoint | Sort-Object SequenceNumber -Descending | Select-Object -First 1 } catch {}
  `$verified = `$false; try { if (`$latest -and (`$null -eq `$beforeSeq -or [int]`$latest.SequenceNumber -gt [int]`$beforeSeq)) { `$verified = `$true } } catch {}
  if (`$verified) { Write-TaC9Progress 'RESTORE' `$idx `$total ('Restore point verified. Sequence=' + `$latest.SequenceNumber + '. Starting services profile...') } else { Write-TaC9Progress 'WARN' `$idx `$total 'Restore point was not verified. Continuing and logging.' }
} catch { Write-TaC9Progress 'WARN' `$idx `$total ('Restore point could not be created or was blocked by Windows. Continuing. ' + `$_.Exception.Message) }

`$idx++
Write-TaC9Progress 'RUN' `$idx `$total ('Win32PrioritySeparation: applying decimal ' + `$Win32PrioritySeparation + ' based on streamer choice.')
try {
  Set-Dword 'HKLM:\SYSTEM\CurrentControlSet\Control\PriorityControl' 'Win32PrioritySeparation' ([UInt32]`$Win32PrioritySeparation)
  Write-TaC9Progress 'OK' `$idx `$total ('Win32PrioritySeparation applied as decimal ' + `$Win32PrioritySeparation + '.')
} catch { Write-TaC9Progress 'WARN' `$idx `$total ('Could not apply Win32PrioritySeparation: ' + `$_.Exception.Message) }

foreach (`$svcEntry in `$services) {
  `$idx++
  `$display = ([string]`$svcEntry.DisplayName -replace '[\r\n\|]+',' ')
  `$wanted = [string]`$svcEntry.Name; `$desiredMode=[string]`$svcEntry.StartMode; `$desiredState=[string]`$svcEntry.State
  Write-TaC9Progress 'RUN' `$idx `$total ('Service: ' + `$display + ' -> Startup=' + `$desiredMode + ', requested state=' + `$desiredState)
  `$svc = Find-ServiceMatch `$wanted
  if (-not `$svc) { Write-TaC9Progress 'SKIP' `$idx `$total ('Not installed on this PC: ' + `$display); continue }
  `$actual=[string]`$svc.Name
  `$baseName=([string]`$actual -replace '_[0-9A-Fa-f]+$','')
  if (`$baseName -match '^(WlanSvc|WFDSConMgrSvc)$') { Write-TaC9Progress 'SKIP' `$idx `$total ('Wi-Fi protected, skipped: ' + `$display); continue }
  `$wantedMode = switch -Regex (`$desiredMode) { '^(Auto|Automatic)$' {'Auto'} '^Manual$' {'Manual'} '^Disabled$' {'Disabled'} default {'Manual'} }
  `$currentMode=[string]`$svc.StartMode
  `$res = if (`$currentMode -eq `$wantedMode) { 'OK' } else { Set-StartupSafe `$actual `$desiredMode }
  if (`$res -match '^SKIPPED_') { Write-TaC9Progress 'SKIP' `$idx `$total ('Protected service skipped: ' + `$display); continue }
  if (`$res -ne 'OK') { `$scriptFailureCount++; Write-TaC9Progress 'WARN' `$idx `$total ('Startup type could not be changed (' + `$res + '): ' + `$display); continue }
  `$verify = Find-ServiceMatch `$actual
  if (-not `$verify -or [string]`$verify.StartMode -ne `$wantedMode) {
    `$scriptFailureCount++
    `$actualMode=if(`$verify){[string]`$verify.StartMode}else{'missing'}
    Write-TaC9Progress 'WARN' `$idx `$total ('Service startup read-back mismatch: ' + `$display + ' is ' + `$actualMode + ', target ' + `$wantedMode)
    continue
  }
  `$stateRequest='NotRequested'
  try {
    if (`$desiredState -ne 'Running') { `$stateRequest=Stop-AfterStartupChangeSafe `$actual }
    elseif (`$wantedMode -ne 'Disabled') { `$stateRequest=Invoke-ServiceStateBounded `$actual `$true 1500 }
  } catch { `$stateRequest='RequestFailed' }
  `$stateNow='Unknown'; try { `$stateNow=[string](Find-ServiceMatch `$actual).State } catch {}
  if (`$stateRequest -match 'TimedOut|Failed') {
    Write-TaC9Progress 'WARN' `$idx `$total ('Verified startup=' + `$wantedMode + ' for ' + `$display + '; current state=' + `$stateNow + '. The state request was released without blocking Personal Settings (' + `$stateRequest + ').')
  } else {
    Write-TaC9Progress 'OK' `$idx `$total ('Verified startup=' + `$wantedMode + ' for ' + `$display + '; current state=' + `$stateNow + ' (running state may be trigger-controlled).')
  }
}

foreach (`$a in `$adv) {
  `$idx++
  `$id=[string]`$a.Id; `$label=[string]`$a.Label; `$val=[string]`$a.Value
  Write-TaC9Progress 'RUN' `$idx `$total ('Advanced Registry: ' + [string]`$a.Name + ' -> ' + `$label)
  try {
    switch (`$id) {
      'CSRSS_PRIORITY' { `$p='HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Image File Execution Options\csrss.exe\PerfOptions'; if (`$val -eq 'DEFAULT') { Remove-Val `$p 'CpuPriorityClass' } else { Set-Dword `$p 'CpuPriorityClass' ([UInt32]`$val) } }
      'TSC_SYNC_POLICY' { if (`$val -eq 'DEFAULT') { & bcdedit.exe /deletevalue tscsyncpolicy 2>&1 | Out-Null } else { & bcdedit.exe /set tscsyncpolicy `$val 2>&1 | Out-Null } }
      'DISABLE_INTERRUPT_STEERING' { `$p='HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\kernel'; if (`$val -eq 'DEFAULT') { Remove-Val `$p 'InterruptSteeringDisabled' } else { Set-Dword `$p 'InterruptSteeringDisabled' ([UInt32]`$val) } }
      'THREADED_DPC' { `$p='HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\kernel'; if (`$val -eq 'DEFAULT') { Remove-Val `$p 'ThreadDpcEnable' } else { Set-Dword `$p 'ThreadDpcEnable' ([UInt32]`$val) } }
      'IO_LATENCY_CAP' { `$p='HKLM:\SYSTEM\CurrentControlSet\Services\storport\Parameters'; if (`$val -eq 'DEFAULT') { Remove-Val `$p 'IoLatencyCap' } else { Set-Dword `$p 'IoLatencyCap' ([UInt32]`$val) } }
      'IO_PAGE_LOCK_LIMIT' { `$p='HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Memory Management'; if (`$val -eq 'DEFAULT') { Remove-Val `$p 'IOPageLockLimit' } else { Set-Dword `$p 'IOPageLockLimit' ([UInt32]`$val) } }
      'QUEUED_PRESENT_LIMIT' { `$p='HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers'; if (`$val -eq 'DEFAULT') { Remove-Val `$p 'QueuedPresentLimit' } else { Set-Dword `$p 'QueuedPresentLimit' ([UInt32]`$val) } }
    }
    Save-AdvState `$a
    Write-TaC9Progress 'OK' `$idx `$total ('Applied Advanced Registry: ' + [string]`$a.Name + ' -> ' + `$label)
  } catch { Write-TaC9Progress 'WARN' `$idx `$total ('Advanced Registry warning: ' + [string]`$a.Name + ' - ' + `$_.Exception.Message) }
}

foreach (`$st in `$steps) {
  `$idx++
  `$name=[string]`$st.Name; `$sp=Join-Path `$ScriptDir ([string]`$st.Script)
  Write-TaC9Progress 'RUN' `$idx `$total ('Running: ' + `$name)
  if (-not (Test-Path -LiteralPath `$sp)) { `$scriptFailureCount++; Write-TaC9Progress 'WARN' `$idx `$total ('Missing script, skipped: ' + `$name); continue }
  try {
    `$out=Join-Path `$LogsDir (('TaC9_PERSONAL_' + (`$name -replace '[^A-Za-z0-9_-]','_') + '.out.log'))
    `$er=Join-Path `$LogsDir (('TaC9_PERSONAL_' + (`$name -replace '[^A-Za-z0-9_-]','_') + '.err.log'))
    `$psArgLine='-NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -WindowStyle Hidden -File "' + `$sp.Replace('"','\"') + '"'
    if ([string]::IsNullOrWhiteSpace(`$psArgLine)) { throw 'Missing PowerShell arguments for ' + `$name }
    `$env:TAC9_BUNDLE_ROOT = '$bundleRootLit'; `$p=Start-Process -FilePath 'powershell.exe' -ArgumentList `$psArgLine -WorkingDirectory `$ScriptDir -WindowStyle Hidden -PassThru -RedirectStandardOutput `$out -RedirectStandardError `$er
    `$childHeartbeat = Get-Date
    while (-not `$p.HasExited) {
      if (((Get-Date) - `$childHeartbeat).TotalSeconds -ge 8) {
        Write-TaC9Progress 'HEARTBEAT' `$idx `$total ('Still running: ' + `$name + '. Windows is working; elapsed time continues in the progress window.')
        `$childHeartbeat = Get-Date
      }
      Start-Sleep -Milliseconds 500
    }
    `$stdout=Read-TaC9ProcessText `$out; `$stderr=Read-TaC9ProcessText `$er
    `$failureMarker=(([string]`$stdout + "`n" + [string]`$stderr) -match '(?im)^\s*(SCRIPT ERROR|FATAL ERROR|ERROR:|WARN:)')
    if ([int]`$p.ExitCode -eq 0 -and [string]::IsNullOrWhiteSpace([string]`$stderr) -and -not `$failureMarker) {
      Write-TaC9Progress 'OK' `$idx `$total ('Finished and verified cleanly: ' + `$name)
    } else {
      `$scriptFailureCount++
      `$reason = if ([int]`$p.ExitCode -ne 0) { 'exit ' + [int]`$p.ExitCode } elseif (-not [string]::IsNullOrWhiteSpace([string]`$stderr)) { 'error output was written' } else { 'warning or error marker was reported' }
      Write-TaC9Progress 'WARN' `$idx `$total ('Failed/partial (' + `$reason + '): ' + `$name + '. Check Logs.')
    }
  } catch { `$scriptFailureCount++; Write-TaC9Progress 'WARN' `$idx `$total ('Could not run ' + `$name + ': ' + `$_.Exception.Message) }
}
Write-TaC9Progress 'INFO' `$idx `$total 'Explorer shell refresh was deferred until the required restart. No File Explorer window was opened by Personal Settings.'

`$idx++
`$dismExe = Join-Path `$env:WINDIR 'System32\dism.exe'; if (-not (Test-Path -LiteralPath `$dismExe)) { `$dismExe='dism.exe' }
Write-TaC9Progress 'INFO' `$idx `$total 'DISM RestoreHealth is starting. The progress window will show the live percentage reported by Windows and the final clean, repaired, or failed result.'
Write-TaC9Progress 'RUN' `$idx `$total 'Running DISM RestoreHealth automatically. Waiting for Windows to report the first live percentage...'
`$dismResult = Run-ProcessStep 'DISM RestoreHealth' `$dismExe '/Online /Cleanup-Image /RestoreHealth /English' 82 91 'DISM'
Write-TaC9Progress 'DISM_DONE' 91 100 ([string]`$dismResult.Summary)

`$idx++
`$sfcExe = Join-Path `$env:WINDIR 'System32\sfc.exe'; if (-not (Test-Path -LiteralPath `$sfcExe)) { `$sfcExe='sfc.exe' }
Write-TaC9Progress 'RUN' `$idx `$total 'Running SFC /scannow automatically. It can appear paused while protected files are checked...'
`$sfcResult = Run-ProcessStep 'SFC /scannow' `$sfcExe '/scannow' 92 96 'SFC'
Write-TaC9Progress 'SFC_DONE' 97 100 ([string]`$sfcResult.Summary)

`$idx++
`$netSafeScript = Join-Path `$ScriptDir '34_Network_DualPC_VPN_Safe_Repair_SOLO.ps1'
Write-TaC9Progress 'RUN' `$idx `$total 'Running Network Repair - Dual-PC / VPN Safe last...'
if (Test-Path -LiteralPath `$netSafeScript) {
  try {
    `$netOut=Join-Path `$LogsDir 'TaC9_PERSONAL_Network_Safe_Repair.out.log'
    `$netErr=Join-Path `$LogsDir 'TaC9_PERSONAL_Network_Safe_Repair.err.log'
    `$netArgLine='-NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -WindowStyle Hidden -File "' + `$netSafeScript.Replace('"','"') + '"'
    `$np=Start-Process -FilePath 'powershell.exe' -ArgumentList `$netArgLine -WorkingDirectory `$ScriptDir -WindowStyle Hidden -PassThru -RedirectStandardOutput `$netOut -RedirectStandardError `$netErr
    `$networkHeartbeat = Get-Date
    while (-not `$np.HasExited) {
      if (((Get-Date) - `$networkHeartbeat).TotalSeconds -ge 8) {
        Write-TaC9Progress 'HEARTBEAT' `$idx `$total 'Network Repair is still running. Waiting for Windows networking commands to finish.'
        `$networkHeartbeat = Get-Date
      }
      Start-Sleep -Milliseconds 300
    }
    if ([int]`$np.ExitCode -eq 0) { Write-TaC9Progress 'OK' `$idx `$total 'Network Repair - Dual-PC / VPN Safe finished last.' } else { Write-TaC9Progress 'WARN' `$idx `$total ('Network safe repair finished with warning/exit ' + [int]`$np.ExitCode + '. Check Logs.') }
  } catch { Write-TaC9Progress 'WARN' `$idx `$total ('Network safe repair could not run: ' + `$_.Exception.Message) }
} else { Write-TaC9Progress 'WARN' `$idx `$total 'Network safe repair script missing, skipped.' }

try {
  `$finalizeItems = @(& `$SnapshotEngine -Mode Finalize -SnapshotPath `$SnapshotPath -AdvancedStatePath `$AdvStatePath -ProgressPath `$ProgressFile -ApplyWarningCount `$scriptFailureCount)
  `$finalizeResult = @(`$finalizeItems | Where-Object { `$null -ne `$_ -and `$_.PSObject.Properties.Name -contains 'Success' } | Select-Object -Last 1)
  if (-not `$finalizeResult -or `$finalizeResult.Count -lt 1 -or -not [bool]`$finalizeResult[0].Success) { throw 'Snapshot finalization did not return success.' }
  Write-TaC9Progress 'BACKUP_FINAL' (`$total - 1) `$total 'Rollback snapshot finalized. Restore Previous Settings is ready.'
} catch {
  Write-TaC9Progress 'WARN' (`$total - 1) `$total ('Settings were applied, but snapshot finalization had a warning. The original before-snapshot remains restorable. ' + `$_.Exception.Message)
}
`$idx = `$total
if (`$scriptFailureCount -gt 0) {
  Write-TaC9Progress 'DONE_WARN' `$idx `$total ('TaC-_-9s Personal Settings finished with ' + `$scriptFailureCount + ' skipped, unsupported, or partial step(s). Applied settings remain valid. The rollback snapshot is ready; open Logs for details.')
} else {
  Write-TaC9Progress 'DONE' `$idx `$total 'TaC-_-9s Personal Settings finished and every child step reported cleanly. The rollback snapshot is ready. Restart required.'
}
try { Stop-Transcript | Out-Null } catch {}
try { if (`$applyLockStream) { `$applyLockStream.Dispose() } } catch {}
exit 0
"@
        Set-Content -LiteralPath $runner -Value $content -Encoding UTF8 -Force
        $runnerTokens = $null
        $runnerParseErrors = $null
        [System.Management.Automation.Language.Parser]::ParseFile($runner, [ref]$runnerTokens, [ref]$runnerParseErrors) | Out-Null
        if ($runnerParseErrors -and $runnerParseErrors.Count -gt 0) {
            $parseText = @($runnerParseErrors | ForEach-Object { 'Line ' + $_.Extent.StartLineNumber + ': ' + $_.Message }) -join [Environment]::NewLine
            $parseLog = $runner + '.parse-error.log'
            $parseText | Set-Content -LiteralPath $parseLog -Encoding UTF8 -Force
            throw "Generated Personal Settings runner did not pass validation. Parse log: $parseLog`n$parseText"
        }
        return $runner
    } catch {
        [System.Windows.Forms.MessageBox]::Show("Could not create TaC-_-9s Personal Settings runner:`n$($_.Exception.Message)","TaC-_-9s Personal Settings Error","OK","Error") | Out-Null
        return $null
    }
}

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
# Shared protocol used by retained TaC9 engines when they are called by the
# premium shell. It intentionally has no WinForms dependencies.
$script:TaC9PremiumCommandLine = @($args)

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
        'restore-card' { return 'Restore Windows control' }
        'apply-services' { return 'Apply services profile' }
        'service-control' { return 'Apply service control' }
        'apply-registry' { return 'Apply advanced control' }
        'apply-personal' { return 'Apply Personal Settings' }
        'restore-personal' { return 'Restore Personal Settings' }
        'repair-full' { return 'DISM and SFC repair' }
        'dism' { return 'DISM repair' }
        'sfc' { return 'SFC repair' }
        'auto-start' { return 'Start Automatic GPU Debloat' }
        'auto-continue' { return 'Continue Automatic GPU Debloat' }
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
    param([int]$Percent, [string]$Stage, [string]$Detail)
    $path = Get-TaC9PremiumArg 'progress-file'
    if ([string]::IsNullOrWhiteSpace($path)) { return }
    try {
        $safeStage = ([string]$Stage).Replace('|', ' ').Replace("`r", ' ').Replace("`n", ' ').Trim()
        $safeDetail = ([string]$Detail).Replace('|', ' ').Replace("`r", ' ').Replace("`n", ' ').Trim()
        $value = [Math]::Max(0, [Math]::Min(100, $Percent))
        Set-Content -LiteralPath $path -Value ("{0}|{1}|{2}" -f $value, $safeStage, $safeDetail) -Encoding UTF8 -Force
    } catch {}
}

function ConvertFrom-TaC9RetainedProgress {
    param([string]$Line)
    if ([string]::IsNullOrWhiteSpace($Line)) { return $null }
    $parts = @($Line -split '\|')
    if ($parts.Count -lt 1) { return $null }

    $state = ([string]$parts[0]).Trim().ToUpperInvariant()
    if ($state -match '^\d{1,3}$' -and $parts.Count -ge 3) {
        return [pscustomobject]@{ Percent=[int]$state; Stage=[string]$parts[1]; Detail=[string]$parts[2] }
    }

    if ($state -eq 'DONE') {
        return [pscustomobject]@{ Percent=100; Stage='Verified complete'; Detail=($parts -join ' ') }
    }
    if ($state -eq 'FAIL') {
        return [pscustomobject]@{ Percent=100; Stage='Operation stopped'; Detail=($parts -join ' ') }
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
        'WARN' { 'Completed with warning' }
        default { 'Working' }
    }
    return [pscustomobject]@{ Percent=$percent; Stage=$stage; Detail=$detail }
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
    $lowerBound = if ($NotBeforeUtc -and $NotBeforeUtc -ne [datetime]::MinValue) { $NotBeforeUtc.ToUniversalTime().AddMinutes(-2) } else { [datetime]::MinValue }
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
    $state = 'unknown'
    $corruptionFound = $null
    $repaired = $null
    $healthy = $false
    $message = ''

    if ($Phase -eq 'DISM') {
        if ($normalized -match '(?i)DISM RESULT:\s*(?:REPAIR FAILED|WARNING|CHECK LOGS|UNCLEAR)') {
            $state = 'failed'
            $message = 'DISM: Windows could not complete or verify the component-store repair. Corruption status and repair status are not confirmed.'
        } elseif ($normalized -match '(?i)DISM RESULT:\s*REPAIRED') {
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
        } elseif ($normalized -match '(?i)source files could not be found|DISM failed|failed processing command|Error:\s*\d+') {
            $state = 'failed'
            $message = 'DISM: Windows could not complete or verify the component-store repair. Corruption status and repair status are not confirmed.'
        } elseif ($normalized -match '(?i)component[- ]store corruption (?:was )?(?:detected|found).{0,160}(?:repaired|RestoreHealth completed successfully)|corruption repaired') {
            $state = 'repaired'
            $corruptionFound = $true
            $repaired = $true
            $healthy = $true
            $message = 'DISM: Windows component-store corruption was found and repaired successfully.'
        } elseif ($normalized -match '(?i)no (?:Windows image/)?component[- ]store corruption (?:was )?(?:reported|found|detected)|no component store corruption detected') {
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
        if ($normalized -match '(?i)SFC RESULT:\s*VIOLATIONS REMAIN') {
            $state = 'remaining'
            $corruptionFound = $true
            $repaired = $false
            $message = 'SFC: Protected system-file corruption was found, but some files were not repaired. Corruption remains.'
        } elseif ($normalized -match '(?i)SFC RESULT:\s*(?:SCAN FAILED|WARNING|CHECK LOGS)') {
            $state = 'failed'
            $message = 'SFC: Windows could not complete or verify the system-file scan. Corruption status and repair status are not confirmed.'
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

    return [pscustomobject]@{
        phase = $Phase
        state = $state
        corruptionFound = $corruptionFound
        repaired = $repaired
        healthy = $healthy
        message = $message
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
            $outcomes += Get-TaC9PremiumRepairPhaseOutcome -Phase $phase -Text ($progressText + [Environment]::NewLine + $logText)
        }
        $unknownCount = @($outcomes | Where-Object { $_.state -eq 'unknown' }).Count
        if ($unknownCount -eq 0 -or [datetime]::UtcNow -ge $deadlineUtc) { break }
        Start-Sleep -Milliseconds 250
    } while ($true)

    $completed = @($outcomes | Where-Object { $_.state -in @('unknown','failed') }).Count -eq 0
    $healthy = $completed -and @($outcomes | Where-Object { -not $_.healthy }).Count -eq 0
    $knownCorruption = @($outcomes | Where-Object { $null -ne $_.corruptionFound })
    $corruptionFound = if (@($knownCorruption | Where-Object { $_.corruptionFound }).Count -gt 0) { $true } elseif ($knownCorruption.Count -eq $outcomes.Count) { $false } else { $null }
    $repairPerformed = @($outcomes | Where-Object { $_.repaired -eq $true }).Count -gt 0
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
        summary = (@($outcomes | ForEach-Object { $_.message }) -join ' ')
        dism = if ($dism.Count -gt 0) { $dism[0] } else { $null }
        sfc = if ($sfc.Count -gt 0) { $sfc[0] } else { $null }
    }
}

function Wait-TaC9PremiumProcess {
    param(
        [Parameter(Mandatory=$true)]$Process,
        [string]$RetainedProgressPath = '',
        [string]$StartStage = 'Running premium engine',
        [string]$StartDetail = 'The premium workspace will remain open until the operation finishes.'
    )
    Write-TaC9PremiumChildProgress 8 $StartStage $StartDetail
    $lastLine = ''
    $reportedResultLines = @()
    while ($null -ne $Process -and -not $Process.HasExited) {
        if (-not [string]::IsNullOrWhiteSpace($RetainedProgressPath) -and (Test-Path -LiteralPath $RetainedProgressPath -PathType Leaf)) {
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
    if (-not [string]::IsNullOrWhiteSpace($RetainedProgressPath) -and (Test-Path -LiteralPath $RetainedProgressPath -PathType Leaf)) {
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

# This adapter is injected before the private engine's unused WinForms loop.
# Premium commands complete here and exit, so no former TaC9 interface exists
# in the user-facing execution path.
function Get-TaC9PremiumPersonalPreferences {
    $root = if ([string]::IsNullOrWhiteSpace($env:ProgramData)) { Join-Path $env:LOCALAPPDATA 'TaC9\PersonalSettings' } else { Join-Path $env:ProgramData 'TaC9\PersonalSettings' }
    $path = Join-Path $root 'premium-preferences.json'
    $preferences = [ordered]@{ windowsSearch='Disable'; priority='42'; adobe=$false }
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
        }
    } catch {}
    return [pscustomobject]$preferences
}

function Save-TaC9PremiumPersonalPreferences {
    param([string]$WindowsSearch, [string]$Priority, [bool]$Adobe)
    $root = if ([string]::IsNullOrWhiteSpace($env:ProgramData)) { Join-Path $env:LOCALAPPDATA 'TaC9\PersonalSettings' } else { Join-Path $env:ProgramData 'TaC9\PersonalSettings' }
    New-Item -ItemType Directory -Path $root -Force | Out-Null
    $path = Join-Path $root 'premium-preferences.json'
    $temporary = $path + '.tmp'
    [pscustomobject]@{ schema=2; windowsSearch=$WindowsSearch; priority=$Priority; adobe=$Adobe; savedAt=(Get-Date).ToString('o') } |
        ConvertTo-Json -Depth 4 | Set-Content -LiteralPath $temporary -Encoding UTF8 -Force
    Move-Item -LiteralPath $temporary -Destination $path -Force
}

function Get-TaC9PremiumWindowsCatalogCachePath {
    $root = Join-Path $env:ProgramData 'TaC9\Cache'
    New-Item -ItemType Directory -Path $root -Force | Out-Null
    return (Join-Path $root 'windows-catalog-power-plans-v2.json')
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

$script:TaC9PremiumSupportArea = 'Windows'
$premiumAction = Get-TaC9PremiumAction
if (-not [string]::IsNullOrWhiteSpace($premiumAction)) {
    $exitCode = 0
    try {
        $request = Read-TaC9PremiumRequest
        if ($premiumAction -notlike 'query-*' -and $premiumAction -ne 'open-logs') { Clear-TaC9PremiumWindowsCatalogCache }
        Write-TaC9PremiumChildProgress 2 'Windows engine ready' 'Loading saved choices, live settings, and protected operation definitions.'

        switch ($premiumAction) {
            'query-catalog' {
                $cached = Read-TaC9PremiumWindowsCatalogCache
                if ($cached -and $cached.Count -gt 0) {
                    Write-TaC9PremiumResult $true 'Windows controls loaded from the recent verified system scan.' @($cached) 0
                } else {
                    $rows = foreach ($item in @($script:Items | Sort-Object Order)) {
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
                try { $latest = Get-TaC9LatestPersonalSettingsBackup } catch {}
                $preferences = Get-TaC9PremiumPersonalPreferences
                Write-TaC9PremiumResult $true 'Personal settings loaded.' ([pscustomobject]@{
                    windowsSearch = [string]$preferences.windowsSearch
                    priority = [string]$preferences.priority
                    adobe = [bool]$preferences.adobe
                    backupAvailable = ($null -ne $latest)
                    backupPath = if ($latest) { [string]$latest.Path } else { '' }
                }) 0
            }
            'apply-cards' {
                $orders = @($request.orders | ForEach-Object { [int]$_ } | Select-Object -Unique)
                $selected = @($script:Items | Where-Object { $orders -contains [int]$_.Order })
                if ($selected.Count -lt 1) { throw 'No Windows controls were selected.' }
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
                $order = [int]$request.order
                Initialize-TaC9LiveManifest
                [void](Initialize-TaC9LiveBaseline)
                $probes = @($script:TaC9LiveManifest | Where-Object { [int]$_.Card -eq $order -and [bool]$_.Reversible })
                if ($probes.Count -lt 1) { throw 'This control has no reversible first-seen settings.' }
                $ok = 0; $failed = 0; $index = 0
                foreach ($probe in $probes) {
                    $index++
                    Write-TaC9PremiumChildProgress ([int](5 + (($index / [double]$probes.Count) * 90))) 'Restoring first-seen settings' ([string]$probe.Name)
                    $result = Invoke-TaC9LiveProbeRestore $probe
                    if ($result.Success) { $ok++ } else { $failed++ }
                }
                Clear-TaC9LiveStateCache
                if ($failed -gt 0) { throw "$failed setting(s) could not be restored; $ok were restored." }
                Write-TaC9PremiumResult $true ("Restored {0} first-seen setting(s)." -f $ok) ([pscustomobject]@{ restored=$ok; order=$order }) 0
            }
            'apply-services' {
                $names = @($request.names | ForEach-Object { [string]$_ })
                $selected = @($script:TaC9ServiceProfile | Where-Object { $names.Count -eq 0 -or $names -contains [string]$_.Name })
                if ($selected.Count -lt 1) { throw 'No services were selected.' }
                foreach ($service in @($script:TaC9ServiceProfile)) { Set-TaC9ServiceToggleState ([string]$service.Name) ($names.Count -eq 0 -or $names -contains [string]$service.Name) }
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
                $search = if ([string]$request.windowsSearch -eq 'Enable') { 'Enable' } else { 'Disable' }
                $priority = if ([string]$request.priority -eq '38') { '38' } else { '42' }
                $adobe = if ([bool]$request.adobe) { 'Yes' } else { 'No' }
                $retained = Join-Path $LogsDir ('TaC9_PREMIUM_PERSONAL_' + (Get-Date -Format 'yyyyMMdd_HHmmss') + '.progress')
                $runner = New-TaC9PersonalSettingsRunner -ProgressPath $retained -WindowsSearchChoice $search -Win32PriorityChoice $priority -AdobeCompatibilityChoice $adobe
                if (-not $runner) { throw 'The Personal Settings runner could not be created.' }
                $process = Start-TaC9ApplyProcessHidden -RunnerPath $runner
                $exitCode = Wait-TaC9PremiumProcess -Process $process -RetainedProgressPath $retained -StartStage 'Applying Personal Settings' -StartDetail 'Creating the validated rollback snapshot before applying compatibility-safe settings.'
                if ($exitCode -ne 0) { throw "Personal Settings exited with code $exitCode." }
                Save-TaC9PremiumPersonalPreferences -WindowsSearch $search -Priority $priority -Adobe ([bool]$request.adobe)
                Write-TaC9PremiumResult $true 'TaC9 Personal Settings completed. Restart Windows to finish every change.' ([pscustomobject]@{ windowsSearch=$search; priority=$priority; adobe=$adobe }) 0
            }
            'restore-personal' {
                $latest = Get-TaC9LatestPersonalSettingsBackup
                if (-not $latest -or -not (Test-Path -LiteralPath ([string]$latest.Path) -PathType Container)) { throw 'No validated Personal Settings backup is available.' }
                $retained = Join-Path $LogsDir ('TaC9_PREMIUM_PERSONAL_RESTORE_' + (Get-Date -Format 'yyyyMMdd_HHmmss') + '.progress')
                $runner = New-TaC9PersonalSettingsRestoreRunner -SnapshotPath ([string]$latest.Path) -ProgressPath $retained
                if (-not $runner) { throw 'The Personal Settings restore runner could not be created.' }
                $process = Start-TaC9ApplyProcessHidden -RunnerPath $runner
                $exitCode = Wait-TaC9PremiumProcess -Process $process -RetainedProgressPath $retained -StartStage 'Restoring Personal Settings' -StartDetail 'Restoring the latest validated first-seen snapshot.'
                if ($exitCode -ne 0) { throw "Personal Settings restore exited with code $exitCode." }
                Write-TaC9PremiumResult $true 'The latest Personal Settings backup was restored.' ([pscustomobject]@{ backup=[string]$latest.Path }) 0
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
                if ($exitCode -ne 0) { throw "Windows repair exited with code $exitCode." }
                $repairReport = Get-TaC9PremiumWindowsRepairReport -Order $order -ProgressPath $retained -LogsDirectory $LogsDir -NotBeforeUtc $repairStartedUtc -WaitForResultMilliseconds 8000
                if (-not $repairReport.completed) {
                    Write-TaC9PremiumResult $false $repairReport.summary $repairReport 13
                    $exitCode = 13
                } else {
                    Write-TaC9PremiumResult $true $repairReport.summary $repairReport 0
                }
            }
        }
        if ($exitCode -eq 0) { Write-TaC9PremiumChildProgress 100 'Verified complete' 'The Windows engine finished and returned control to the premium workspace.' }
    } catch {
        $exitCode = if ($exitCode -ne 0) { $exitCode } else { 12 }
        Write-TaC9PremiumChildProgress 100 'Operation stopped safely' $_.Exception.Message
        Write-TaC9PremiumResult $false $_.Exception.Message $null $exitCode
    }
    exit $exitCode
}
exit 4
[void]$form.ShowDialog()

# V56_EXTERNAL_TOPMOST_WINDOWS: helper windows/folders opened by Windows app are promoted TopMost without minimizing the app.

# V57_SILENT_TWEAK_RUNNER: RUN NOW and Apply buttons run hidden with the TaC9 progress popup; no tweak PowerShell windows stay visible.

# V64_RESOLUTION_SCALING_SAFE_TOPMOST_FALSE_APPLIED

# V71_WINDOWS_MOUSEWHEEL_SCROLL_FIX


# TaC9 V95: no Memory Integrity actions run after the app closes.
# Memory Integrity / VBS only changes when the Core Isolation card is run manually or selected directly.



