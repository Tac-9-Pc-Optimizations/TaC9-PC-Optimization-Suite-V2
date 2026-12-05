# TaC9 CLEAN NPI PROFILE UPDATE
$script:TaC9NpiProfileDescription = "Step 11 automatically applies the approved 621.24.txt NVIDIA full-driver profile and saves it through NVAPI. No manual import is required."
$script:TaC9NpiProfilePopup = "Step 11 automatically imports and saves the approved 621.24.txt NVIDIA profile. No file picker or manual Apply Changes step is required."
$env:TAC9_ALLOW_BASIC_DISPLAY = "1"
$env:TAC9_GPU_UNLOCKED = "1"
$script:TaC9AllowBasicDisplay = $true
$script:TaC9GpuUnlocked = $true


# V87_EXTERNAL_SNAP_HELPER_RIGHT_UNLOCKED_BEGIN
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
if (-not (Test-TaC9StableLauncherAuthorization -AppId 'gpu_debloat' -TicketPath $taC9GuardTicket)) {
    if ([string]::IsNullOrWhiteSpace((Get-TaC9GuardArgument -Values @($args) -Name 'premium-action'))) {
        try {
            Add-Type -AssemblyName System.Windows.Forms -ErrorAction SilentlyContinue
            [System.Windows.Forms.MessageBox]::Show(
                "Open TaC9 GPU Studio from the official protected TaC9 suite.",
                'TaC9 Protected Runtime',
                [System.Windows.Forms.MessageBoxButtons]::OK,
                [System.Windows.Forms.MessageBoxIcon]::Error) | Out-Null
        } catch {}
    }
    exit 66
}
# TAC9_STABLE_COMPILED_LICENSE_GUARD_END

Add-Type -AssemblyName System.Windows.Forms -ErrorAction SilentlyContinue
Add-Type -AssemblyName System.Drawing -ErrorAction SilentlyContinue


# TaC9 V9: flicker-free WinForms helper for smoother dragging/resizing on full-screen image backgrounds.
try {
Add-Type -TypeDefinition @"
using System;
using System.Windows.Forms;
using System.Drawing;
public class TaC9BlueProgressBar : Control {
    private int minimumValue = 0, maximumValue = 100, currentValue = 0;
    public int Minimum { get { return minimumValue; } set { minimumValue = value; if (currentValue < value) currentValue = value; Invalidate(); } }
    public int Maximum { get { return maximumValue; } set { maximumValue = Math.Max(value, minimumValue + 1); if (currentValue > maximumValue) currentValue = maximumValue; Invalidate(); } }
    public int Value { get { return currentValue; } set { currentValue = Math.Max(minimumValue, Math.Min(maximumValue, value)); Invalidate(); } }
    public ProgressBarStyle Style { get; set; }
    public TaC9BlueProgressBar() { DoubleBuffered = true; BackColor = Color.FromArgb(225,229,235); ForeColor = Color.FromArgb(0,132,255); }
    protected override void OnPaint(PaintEventArgs e) {
        e.Graphics.Clear(BackColor);
        double ratio = (double)(currentValue - minimumValue) / Math.Max(1, maximumValue - minimumValue);
        int width = (int)Math.Round(ClientSize.Width * ratio);
        using (Brush fill = new SolidBrush(ForeColor)) e.Graphics.FillRectangle(fill, 0, 0, width, ClientSize.Height);
        using (Pen border = new Pen(Color.FromArgb(76,91,113))) e.Graphics.DrawRectangle(border, 0, 0, Math.Max(0,ClientSize.Width-1), Math.Max(0,ClientSize.Height-1));
    }
}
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

function Set-TaC9BackgroundImage {
    param([System.Windows.Forms.Form]$Form)
    try {
        $bg = Join-Path $ScriptRoot "Assets\Correct_TaC9_Background.png"
        $header = Join-Path $ScriptRoot "Assets\TaC9_App_Header.png"
        if (Test-Path -LiteralPath $bg) {
            $script:TaC9BackgroundImage = [System.Drawing.Image]::FromFile($bg)
            if (Test-Path -LiteralPath $header) {
                $script:TaC9HeaderImage = [System.Drawing.Image]::FromFile($header)
            } else {
                $script:TaC9HeaderImage = $script:TaC9BackgroundImage
            }
            $Form.BackgroundImage = $null
            $Form.BackColor = [System.Drawing.Color]::FromArgb(0,0,0)
            $Form.Add_Paint({
                param($sender, $e)
                try {
                    $img = if ($script:TaC9HeaderImage -ne $null) { $script:TaC9HeaderImage } else { $script:TaC9BackgroundImage }
                    if ($img -eq $null) { return }
                    $e.Graphics.Clear([System.Drawing.Color]::FromArgb(0,0,0))
                    $e.Graphics.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
                    $e.Graphics.CompositingQuality = [System.Drawing.Drawing2D.CompositingQuality]::HighQuality
                    $e.Graphics.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
                    $e.Graphics.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::HighQuality
                    $w = [Math]::Max(1, [int]$sender.ClientSize.Width)
                    $headerH = [Math]::Min(260, [Math]::Max(185, [int]($sender.ClientSize.Height * 0.22)))
                    $clip = New-Object System.Drawing.Rectangle(0, 0, $w, $headerH)
                    $state = $e.Graphics.Save()
                    $e.Graphics.SetClip($clip)
                    $scale = [Math]::Max($w / [double]$img.Width, $headerH / [double]$img.Height)
                    $drawW = [int][Math]::Ceiling($img.Width * $scale)
                    $drawH = [int][Math]::Ceiling($img.Height * $scale)
                    $dest = New-Object System.Drawing.Rectangle([int](($w - $drawW) / 2), [int](($headerH - $drawH) / 2), $drawW, $drawH)
                    $e.Graphics.DrawImage($img, $dest)
                    $e.Graphics.Restore($state)
                } catch {}
            })
            $Form.Add_Resize({ try { $this.Invalidate() } catch {} })
        }
    } catch {}
}
# END_TaC9_TEST_NO_KEY_BYPASS

function Add-TaC9TopTitleImage {
    param([System.Windows.Forms.Form]$Form,[int]$HeaderHeight=245)
    # V7: old separate title/header PictureBox removed. The new title is part of the fullscreen background.
    return $null
}



# --- TaC-_-9s SINGLE PS1 RELIABLE BOOTSTRAP ---
# Run this file only:
#   open in powershell if it dosent work run as admin.ps1
#
# This bootstraps itself so users do NOT need START_APP.bat or extra PS1 files.
# It applies process policy bypass, attempts CurrentUser RemoteSigned, unblocks the folder,
# and relaunches itself once in STA mode if needed for WinForms.

$script:TaC9Root = [AppDomain]::CurrentDomain.BaseDirectory.TrimEnd('\')
$script:TaC9LogFile = Join-Path $script:TaC9Root "TaC9_GPU_Debloat_App_ERROR_LOG.txt"

function Write-TaC9BootLog {
    param([string]$Message)
    try {
        $stamp = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
        Add-Content -LiteralPath $script:TaC9LogFile -Value "$stamp  $Message" -Encoding UTF8
    } catch {}
}

try { Write-TaC9BootLog "Single PS1 bootstrap started." } catch {}

# Apply policy for THIS process first. This does not need admin.
try {
    Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass -Force -ErrorAction SilentlyContinue
    Write-TaC9BootLog "Process policy set to Bypass."
} catch {
    Write-TaC9BootLog "Process policy set failed: $($_.Exception.Message)"
}

# Try to make future launches easier. This can be blocked by Group Policy; if so, continue.
try {
    $cuPolicy = Get-ExecutionPolicy -Scope CurrentUser -ErrorAction SilentlyContinue
    if ($cuPolicy -eq "Undefined" -or $cuPolicy -eq "Restricted" -or $cuPolicy -eq "AllSigned") {
        Set-ExecutionPolicy -Scope CurrentUser -ExecutionPolicy RemoteSigned -Force -ErrorAction Stop
        Write-TaC9BootLog "CurrentUser policy set to RemoteSigned."
    } else {
        Write-TaC9BootLog "CurrentUser policy is $cuPolicy."
    }
} catch {
    Write-TaC9BootLog "CurrentUser policy set skipped/blocked: $($_.Exception.Message)"
}

# Unblock all downloaded files in the extracted app folder.
try {
    Get-ChildItem -LiteralPath $script:TaC9Root -Recurse -File -ErrorAction SilentlyContinue |
        ForEach-Object {
            try { Unblock-File -LiteralPath $_.FullName -ErrorAction SilentlyContinue } catch {}
        }
    Write-TaC9BootLog "Attempted Unblock-File on app folder."
} catch {
    Write-TaC9BootLog "Unblock attempt failed: $($_.Exception.Message)"
}

# If PowerShell was not started in STA, relaunch this same PS1 once with the correct flags.
# This is still a single-PS1 workflow. It just restarts itself correctly.
$alreadyRelaunched = ($env:TAC9_SINGLE_PS1_RELAUNCHED -eq "1")
$needsSta = ([System.Threading.Thread]::CurrentThread.ApartmentState -ne "STA")

if ($needsSta -and -not $alreadyRelaunched) {
    try {
        $env:TAC9_SINGLE_PS1_RELAUNCHED = "1"
        $scriptPath = if ($PSCommandPath) { $PSCommandPath } else { $MyInvocation.MyCommand.Path }
        $psExe = (Get-Command powershell.exe -ErrorAction Stop).Source

        $staRelaunchArgs = @(
            "-NoLogo",
            "-NoProfile",
            "-ExecutionPolicy", "Bypass",
            "-STA",
            "-File", "`"$scriptPath`""
        ) -join " "

        if ([string]::IsNullOrWhiteSpace($staRelaunchArgs)) { throw "GPU STA relaunch argument string was empty." }
        Write-TaC9BootLog "Self-relaunching in STA with Bypass only because current run is not STA."
        Start-Process -FilePath $psExe -ArgumentList $staRelaunchArgs -WorkingDirectory $script:TaC9Root
        exit
    } catch {
        Write-TaC9BootLog "Self-relaunch failed: $($_.Exception.Message)"
        try {
            Add-Type -AssemblyName System.Windows.Forms -ErrorAction SilentlyContinue
            [System.Windows.Forms.MessageBox]::Show(
                "TaC-_-9s GPU Debloat APP could not relaunch PowerShell correctly.`n`nTry right-clicking the PS1 and choosing Run with PowerShell.`n`nError: $($_.Exception.Message)",
                "TaC-_-9s GPU Debloat APP Launch Error",
                [System.Windows.Forms.MessageBoxButtons]::OK,
                [System.Windows.Forms.MessageBoxIcon]::Error
            ) | Out-Null
        } catch {}
        throw
    }
}

# Hide the PowerShell console after the correct STA process is running.
# If there is an error, the app shows a message box and writes a log.
try {
Add-Type @"
using System;
using System.Runtime.InteropServices;
public class TaC9SinglePs1Console {
    [DllImport("kernel32.dll")]
    public static extern IntPtr GetConsoleWindow();

    [DllImport("user32.dll")]
    public static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);
}
"@ -ErrorAction SilentlyContinue

    $consoleHwnd = [TaC9SinglePs1Console]::GetConsoleWindow()
    if ($consoleHwnd -ne [IntPtr]::Zero) {
        [void][TaC9SinglePs1Console]::ShowWindow($consoleHwnd, 0)
        Write-TaC9BootLog "Console hidden."
    }
} catch {
    Write-TaC9BootLog "Console hide skipped: $($_.Exception.Message)"
}

trap {
    try {
        Add-Content -LiteralPath $script:TaC9LogFile -Value ("FATAL ERROR:`r`n" + ($_ | Out-String)) -Encoding UTF8
    } catch {}

    try {
        Add-Type -AssemblyName System.Windows.Forms -ErrorAction SilentlyContinue
        [System.Windows.Forms.MessageBox]::Show(
            "TaC-_-9s GPU Debloat APP hit an error.`n`nCheck TaC9_GPU_Debloat_App_ERROR_LOG.txt in the app folder.",
            "TaC-_-9s GPU Debloat APP Error",
            [System.Windows.Forms.MessageBoxButtons]::OK,
            [System.Windows.Forms.MessageBoxIcon]::Error
        ) | Out-Null
    } catch {}

    break
}

# --- END TaC-_-9s SINGLE PS1 RELIABLE BOOTSTRAP ---

# TaC-_-9s GPU Debloat APP
# DETAILED PER-PAGE DESCRIPTION VERSION
# Run with RUN_GPU_DEBLOAT_APP.bat

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

# V83_GPU_EXTERNAL_TOOLS_RIGHT_SNAP_EVERY_CLICK_UNLOCKED
# External tools opened by GPU steps snap to the RIGHT side on every click, then the snap timer stops so the tool is fully unlocked.
# V11 TaC9 brand theme: electric blue + yellow/gold.
$script:TaC9Blue       = [System.Drawing.Color]::FromArgb(0,96,255)
$script:TaC9Blue2      = [System.Drawing.Color]::FromArgb(0,72,210)
$script:TaC9BlueDark   = [System.Drawing.Color]::FromArgb(1,1,3)
$script:TaC9Yellow     = [System.Drawing.Color]::FromArgb(255,202,28)
$script:TaC9Dark       = [System.Drawing.Color]::FromArgb(6,7,10)
$script:TaC9Panel      = [System.Drawing.Color]::FromArgb(3, 3, 4)
$script:TaC9Panel2     = [System.Drawing.Color]::FromArgb(5, 5, 6)
$script:TaC9Text       = [System.Drawing.Color]::FromArgb(238,241,247)
$script:TaC9Muted      = [System.Drawing.Color]::FromArgb(194,204,220)

function Set-TaC9ButtonHover {
    param([System.Windows.Forms.Button]$Button)
    try {
        $Button.UseVisualStyleBackColor = $false
        $Button.FlatAppearance.MouseOverBackColor = [System.Drawing.Color]::FromArgb(30,24,4)
        $Button.FlatAppearance.MouseDownBackColor = [System.Drawing.Color]::FromArgb(45,34,2)
        $Button.Add_MouseEnter({ try { $this.BackColor = [System.Drawing.Color]::FromArgb(30,24,4) } catch {} })
        $Button.Add_MouseLeave({ try { $this.BackColor = [System.Drawing.Color]::FromArgb(2,2,4) } catch {} })
    } catch {}
}


# V79_NVIDIA_ONLY_GPU_DETECTION_VRAM_FIX_BEGIN
# Detect the user's GPU on startup. This GPU guide is NVIDIA-only.
# V79 fix: Win32_VideoController.AdapterRAM is often capped/wrong on modern GPUs,
# so NVIDIA VRAM now uses nvidia-smi first, registry second, and only shows WMI as a last resort.
function Format-TaC9GpuVramBytes {
    param([object]$Bytes)
    try {
        if ($null -eq $Bytes) { return "" }
        $b = [int64]$Bytes
        if ($b -le 0) { return "" }
        $gb = [Math]::Round(($b / 1GB), 0)
        if ($gb -le 0 -or $gb -gt 256) { return "" }
        return ("{0} GB VRAM" -f $gb)
    } catch { return "" }
}

function Format-TaC9GpuVramMB {
    param([object]$MB)
    try {
        if ($null -eq $MB) { return "" }
        $m = [double]$MB
        if ($m -le 0) { return "" }
        $gb = [Math]::Round(($m / 1024), 0)
        if ($gb -le 0 -or $gb -gt 256) { return "" }
        return ("{0} GB VRAM" -f $gb)
    } catch { return "" }
}

function Get-TaC9NvidiaSmiPath {
    $candidates = New-Object System.Collections.Generic.List[string]
    try {
        $cmd = Get-Command "nvidia-smi.exe" -ErrorAction SilentlyContinue
        if ($cmd -and $cmd.Source) { $candidates.Add([string]$cmd.Source) }
    } catch {}
    foreach ($p in @(
        (Join-Path $env:ProgramFiles "NVIDIA Corporation\NVSMI\nvidia-smi.exe"),
        (Join-Path ${env:ProgramFiles(x86)} "NVIDIA Corporation\NVSMI\nvidia-smi.exe"),
        (Join-Path $env:SystemRoot "System32\nvidia-smi.exe")
    )) {
        try { if ($p -and (Test-Path -LiteralPath $p)) { $candidates.Add([string]$p) } } catch {}
    }
    try {
        $driverStore = Join-Path $env:SystemRoot "System32\DriverStore\FileRepository"
        if (Test-Path -LiteralPath $driverStore) {
            $found = Get-ChildItem -LiteralPath $driverStore -Filter "nvidia-smi.exe" -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1
            if ($found) { $candidates.Add([string]$found.FullName) }
        }
    } catch {}
    return ($candidates | Where-Object { $_ -and (Test-Path -LiteralPath $_) } | Select-Object -First 1)
}

function Get-TaC9NvidiaSmiInfo {
    $smi = Get-TaC9NvidiaSmiPath
    if ([string]::IsNullOrWhiteSpace($smi)) { return @() }
    try {
        $lines = & $smi --query-gpu=name,memory.total,driver_version --format=csv,noheader,nounits 2>$null
        $list = New-Object System.Collections.Generic.List[object]
        foreach ($line in @($lines)) {
            if ([string]::IsNullOrWhiteSpace($line)) { continue }
            $parts = ([string]$line).Split(',') | ForEach-Object { $_.Trim() }
            if ($parts.Count -lt 2) { continue }
            $name = [string]$parts[0]
            $memText = [string]$parts[1]
            $drv = if ($parts.Count -ge 3) { [string]$parts[2] } else { "" }
            $mem = 0.0
            if ([double]::TryParse($memText, [ref]$mem)) {
                $list.Add([pscustomobject]@{
                    Name = $name
                    MemoryMB = $mem
                    Vram = (Format-TaC9GpuVramMB $mem)
                    Driver = $drv
                }) | Out-Null
            }
        }
        return @($list)
    } catch { return @() }
}

function Get-TaC9RegistryGpuVram {
    param([string]$GpuName)
    try {
        $base = "HKLM:\SYSTEM\CurrentControlSet\Control\Video"
        if (-not (Test-Path $base)) { return "" }
        $best = ""
        $keys = Get-ChildItem -Path $base -ErrorAction SilentlyContinue | ForEach-Object {
            Get-ChildItem -Path $_.PsPath -ErrorAction SilentlyContinue
        }
        foreach ($k in @($keys)) {
            try {
                $props = Get-ItemProperty -LiteralPath $k.PSPath -ErrorAction SilentlyContinue
                $desc = @($props.DriverDesc, $props."HardwareInformation.AdapterString", $props."HardwareInformation.ChipType") -join " "
                if ($GpuName -and $desc -and (($desc -like "*NVIDIA*") -or ($GpuName -like "*NVIDIA*") -or ($desc -like "*GeForce*"))) {
                    $bytes = $null
                    if ($null -ne $props."HardwareInformation.qwMemorySize") { $bytes = $props."HardwareInformation.qwMemorySize" }
                    elseif ($null -ne $props."HardwareInformation.MemorySize") { $bytes = $props."HardwareInformation.MemorySize" }
                    $formatted = Format-TaC9GpuVramBytes $bytes
                    if ($formatted) { $best = $formatted; break }
                }
            } catch {}
        }
        return $best
    } catch { return "" }
}

function Get-TaC9GpuDetection {
    $allAdapters = @()
    try {
        $allAdapters = @(Get-CimInstance -ClassName Win32_VideoController -ErrorAction SilentlyContinue |
            Where-Object {
                $_ -and $_.Name -and
                ([string]$_.Name -notmatch '(?i)Remote Display|RDP|Parsec|Virtual Display|Indirect Display|Dummy')
            })
    } catch { $allAdapters = @() }

    $nvidiaSmi = @(Get-TaC9NvidiaSmiInfo)
    $pnpDisplays = @()
    try {
        $pnpDisplays = @(Get-CimInstance -ClassName Win32_PnPEntity -ErrorAction SilentlyContinue |
            Where-Object {
                $_ -and $_.PNPDeviceID -and
                (([string]$_.PNPClass -eq 'Display') -or ([string]$_.PNPDeviceID -match '(?i)VEN_(10DE|1002|8086)'))
            })
    } catch { $pnpDisplays = @() }

    $nvidia = $allAdapters | Where-Object { [string]$_.Name -match '(?i)NVIDIA|GeForce|RTX|GTX|Quadro|TITAN' } | Select-Object -First 1
    $amd = $allAdapters | Where-Object { [string]$_.Name -match '(?i)AMD|Radeon|RX\s|Vega|FirePro' } | Select-Object -First 1
    $intel = $allAdapters | Where-Object { [string]$_.Name -match '(?i)Intel|UHD|Iris|Arc' } | Select-Object -First 1

    if (-not $nvidia) {
        $pnpNvidia = $pnpDisplays | Where-Object { ([string]$_.Name -match '(?i)NVIDIA|GeForce|RTX|GTX|Quadro|TITAN') -or ([string]$_.PNPDeviceID -match '(?i)VEN_10DE') } | Select-Object -First 1
        if ($pnpNvidia) {
            $detectedName = if ([string]$pnpNvidia.Name -match '(?i)Microsoft Basic|Video Controller') { 'NVIDIA display adapter (driver not installed)' } else { [string]$pnpNvidia.Name }
            $nvidia = [pscustomobject]@{ Name = $detectedName; DriverVersion = $null; AdapterRAM = $null }
        }
    }
    if (-not $amd) {
        $pnpAmd = $pnpDisplays | Where-Object { ([string]$_.Name -match '(?i)AMD|Radeon') -or ([string]$_.PNPDeviceID -match '(?i)VEN_1002') } | Select-Object -First 1
        if ($pnpAmd) { $amd = [pscustomobject]@{ Name = [string]$pnpAmd.Name; DriverVersion = $null; AdapterRAM = $null } }
    }
    if (-not $intel) {
        $pnpIntel = $pnpDisplays | Where-Object { ([string]$_.Name -match '(?i)Intel|UHD|Iris|Arc') -or ([string]$_.PNPDeviceID -match '(?i)VEN_8086') } | Select-Object -First 1
        if ($pnpIntel) { $intel = [pscustomobject]@{ Name = [string]$pnpIntel.Name; DriverVersion = $null; AdapterRAM = $null } }
    }
    if (-not $nvidia -and $nvidiaSmi.Count -gt 0) {
        $nvidia = [pscustomobject]@{ Name = $nvidiaSmi[0].Name; DriverVersion = $nvidiaSmi[0].Driver; AdapterRAM = $null }
    }

    $basic = $allAdapters | Where-Object { [string]$_.Name -match '(?i)Microsoft Basic Display' } | Select-Object -First 1
    $first = $allAdapters | Where-Object { [string]$_.Name -notmatch '(?i)Microsoft Basic Display' } | Select-Object -First 1
    $gpu = $null
    $kind = 'None'
    $ok = $false
    $warning = 'No display adapter was reported by Windows yet. The driver-install workflow remains available.'

    if ($nvidia) {
        $gpu = $nvidia; $kind = 'NVIDIA'; $ok = $true
        $warning = 'NVIDIA GPU detected. Continue with the NVIDIA optimization guide.'
    } elseif ($amd) {
        $gpu = $amd; $kind = 'AMD'
        $warning = 'AMD GPU detected. Use NVIDIA-specific steps only on an NVIDIA PC.'
    } elseif ($intel) {
        $gpu = $intel; $kind = 'Intel'
        $warning = 'Intel graphics detected. Use NVIDIA-specific steps only on an NVIDIA PC.'
    } elseif ($first) {
        $gpu = $first; $kind = 'Display adapter'
        $warning = 'A display adapter was detected but its vendor was not recognized.'
    } elseif ($basic) {
        $gpu = $basic; $kind = 'Basic Display'
        $warning = 'Microsoft Basic Display is active. Install the correct GPU driver, then reopen this page to refresh detection.'
    }

    $name = if ($gpu -and $gpu.Name) { [string]$gpu.Name } else { 'No display adapter detected' }
    $driver = if ($gpu -and $gpu.DriverVersion) { [string]$gpu.DriverVersion } else { 'Not installed / unavailable' }
    $vram = ''
    $vramSource = ''

    if ($kind -eq 'NVIDIA') {
        $smiPick = $null
        if ($nvidiaSmi.Count -gt 0) {
            $cleanWmi = ($name -replace '(?i)NVIDIA|GeForce|Graphics|GPU', '').Trim()
            $smiPick = $nvidiaSmi | Where-Object { $_.Name -eq $name -or ($cleanWmi -and $_.Name -like "*$cleanWmi*") } | Select-Object -First 1
            if (-not $smiPick) { $smiPick = $nvidiaSmi | Select-Object -First 1 }
        }
        if ($smiPick) {
            if ($smiPick.Name) { $name = [string]$smiPick.Name }
            if ($smiPick.Driver) { $driver = [string]$smiPick.Driver }
            if ($smiPick.Vram) { $vram = [string]$smiPick.Vram; $vramSource = 'nvidia-smi' }
        }
        if ([string]::IsNullOrWhiteSpace($vram)) {
            $regVram = Get-TaC9RegistryGpuVram -GpuName $name
            if ($regVram) { $vram = $regVram; $vramSource = 'registry' }
        }
        if ([string]::IsNullOrWhiteSpace($vram) -and $gpu -and $gpu.AdapterRAM) {
            $wmiVram = Format-TaC9GpuVramBytes $gpu.AdapterRAM
            if ($wmiVram -and ([int64]$gpu.AdapterRAM -gt 0) -and ([int64]$gpu.AdapterRAM -lt 4294967296)) {
                $vram = $wmiVram; $vramSource = 'WMI fallback'
            }
        }
    }

    $extra = if ([string]::IsNullOrWhiteSpace($vram)) { "Driver: $driver | VRAM: unavailable" } else { "Driver: $driver | $vram" }
    return [pscustomobject]@{
        Kind = $kind; IsNvidia = [bool]$ok; Name = $name; Driver = $driver; Vram = $vram
        VramSource = $vramSource; Summary = $extra; Warning = $warning; DisplayLine = ("{0}: {1}" -f $kind,$name)
    }
}

function Get-TaC9GpuInfoHeaderText {
    param([int]$AvailableWidth = 560)

    $gpuName = if ($script:TaC9GpuDetection -and $script:TaC9GpuDetection.Name) { [string]$script:TaC9GpuDetection.Name } else { 'GPU unavailable' }
    $summary = if ($script:TaC9GpuDetection -and $script:TaC9GpuDetection.Summary) { [string]$script:TaC9GpuDetection.Summary } else { 'Driver / VRAM unavailable' }
    $display = if ([string]::IsNullOrWhiteSpace([string]$script:TaC9DisplayInfo)) { 'Display unavailable' } else { [string]$script:TaC9DisplayInfo }

    if ($AvailableWidth -lt 480) {
        return ("GPU: {0}`r`n{1}`r`nDisplay: {2}" -f $gpuName,$summary,$display)
    }
    if ($AvailableWidth -lt 760) {
        return ("GPU: {0}`r`n{1} | Display: {2}" -f $gpuName,$summary,$display)
    }
    return ("GPU: {0} | {1} | Display: {2}" -f $gpuName,$summary,$display)
}


function Get-TaC9DisplayInfo {
    try {
        if (-not ('TaC9NativeDisplayMode' -as [type])) {
            Add-Type @"
using System;
using System.Runtime.InteropServices;
public static class TaC9NativeDisplayMode {
    [StructLayout(LayoutKind.Sequential, CharSet=CharSet.Unicode)]
    private struct DEVMODE {
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst=32)] public string dmDeviceName;
        public short dmSpecVersion, dmDriverVersion, dmSize, dmDriverExtra;
        public int dmFields, dmPositionX, dmPositionY, dmDisplayOrientation, dmDisplayFixedOutput;
        public short dmColor, dmDuplex, dmYResolution, dmTTOption, dmCollate;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst=32)] public string dmFormName;
        public short dmLogPixels;
        public int dmBitsPerPel, dmPelsWidth, dmPelsHeight, dmDisplayFlags, dmDisplayFrequency;
        public int dmICMMethod, dmICMIntent, dmMediaType, dmDitherType, dmReserved1, dmReserved2, dmPanningWidth, dmPanningHeight;
    }
    [DllImport("user32.dll", CharSet=CharSet.Unicode)] private static extern bool EnumDisplaySettings(string name, int mode, ref DEVMODE value);
    public static string Current() {
        DEVMODE value = new DEVMODE(); value.dmSize = (short)Marshal.SizeOf(typeof(DEVMODE));
        if (!EnumDisplaySettings(null, -1, ref value)) return null;
        string refresh = value.dmDisplayFrequency > 1 && value.dmDisplayFrequency <= 1000 ? value.dmDisplayFrequency + "Hz" : "refresh unavailable";
        return value.dmPelsWidth + "x" + value.dmPelsHeight + " @ " + refresh;
    }
}
"@ -ErrorAction Stop
        }
        $native = [TaC9NativeDisplayMode]::Current()
        if (-not [string]::IsNullOrWhiteSpace($native)) { return $native }
    } catch {}

    try {
        $screen = [System.Windows.Forms.Screen]::PrimaryScreen
        $w = if ($screen -and $screen.Bounds) { [int]$screen.Bounds.Width } else { 0 }
        $h = if ($screen -and $screen.Bounds) { [int]$screen.Bounds.Height } else { 0 }
        $video = Get-CimInstance -ClassName Win32_VideoController -ErrorAction SilentlyContinue |
            Where-Object { $_ -and $_.CurrentRefreshRate -and ([int]$_.CurrentRefreshRate -gt 1) -and ([int]$_.CurrentRefreshRate -le 1000) } |
            Sort-Object @{Expression={[int]$_.CurrentRefreshRate};Descending=$true} | Select-Object -First 1
        $resolution = if ($w -gt 0 -and $h -gt 0) { "${w}x${h}" } else { 'Resolution unavailable' }
        if ($video) { return ("{0} @ {1}Hz" -f $resolution,[int]$video.CurrentRefreshRate) }
        return "$resolution @ refresh unavailable"
    } catch { return 'Display info unavailable' }
}

$script:TaC9GpuDetection = Get-TaC9GpuDetection
$script:TaC9DisplayInfo = Get-TaC9DisplayInfo
$script:TaC9GpuGateOk = $true # TaC9 unlock: allow Microsoft Basic Display / driver install workflow
$script:TaC9WorkflowButtons = New-Object System.Collections.Generic.List[System.Windows.Forms.Button]
$script:TaC9LeftButtonStartY = 118
# V79_NVIDIA_ONLY_GPU_DETECTION_VRAM_FIX_END

# --- TaC-_-9s stay-behind / hide-console helper ---
# Keeps the PowerShell console minimized/hidden and pushes the GUI behind tools it opens.
try {
Add-Type @"
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
public class TaC9WindowTools {
    [StructLayout(LayoutKind.Sequential)]
    public struct NativePoint { public int X; public int Y; }

    [DllImport("kernel32.dll")]
    public static extern IntPtr GetConsoleWindow();

    [DllImport("user32.dll")]
    public static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);

    [DllImport("user32.dll")]
    public static extern bool SetWindowPos(IntPtr hWnd, IntPtr hWndInsertAfter, int X, int Y, int cx, int cy, UInt32 uFlags);

    [DllImport("user32.dll")]
    public static extern bool SetForegroundWindow(IntPtr hWnd);

    [DllImport("user32.dll")]
    public static extern bool BringWindowToTop(IntPtr hWnd);

    [DllImport("user32.dll")]
    public static extern bool MoveWindow(IntPtr hWnd, int X, int Y, int nWidth, int nHeight, bool bRepaint);

    [DllImport("user32.dll")]
    public static extern bool GetCursorPos(out NativePoint point);

    [DllImport("user32.dll")]
    public static extern bool SetCursorPos(int x, int y);

    [DllImport("user32.dll")]
    public static extern void mouse_event(UInt32 flags, UInt32 dx, UInt32 dy, UInt32 data, UIntPtr extraInfo);

    public static void ClickScreenPoint(int x, int y) {
        NativePoint original;
        GetCursorPos(out original);
        SetCursorPos(x, y);
        mouse_event(0x0002, 0, 0, 0, UIntPtr.Zero);
        mouse_event(0x0004, 0, 0, 0, UIntPtr.Zero);
        SetCursorPos(original.X, original.Y);
    }

    [DllImport("user32.dll")]
    public static extern bool IsWindowVisible(IntPtr hWnd);

    [DllImport("user32.dll")]
    public static extern int GetWindowTextLength(IntPtr hWnd);

    [DllImport("user32.dll", CharSet = CharSet.Auto)]
    public static extern int GetWindowText(IntPtr hWnd, System.Text.StringBuilder text, int count);

    public delegate bool EnumChildWindowsProc(IntPtr hWnd, IntPtr lParam);

    [DllImport("user32.dll")]
    public static extern bool EnumChildWindows(IntPtr hWndParent, EnumChildWindowsProc callback, IntPtr lParam);

    [DllImport("user32.dll", SetLastError = true)]
    private static extern IntPtr SendMessageTimeout(IntPtr hWnd, uint message, IntPtr wParam, IntPtr lParam, uint flags, uint timeout, out IntPtr result);

    [DllImport("user32.dll")]
    public static extern uint GetWindowThreadProcessId(IntPtr hWnd, out int lpdwProcessId);

    public delegate bool EnumWindowsProc(IntPtr hWnd, IntPtr lParam);

    [DllImport("user32.dll")]
    public static extern bool EnumWindows(EnumWindowsProc lpEnumFunc, IntPtr lParam);

    public static IntPtr[] GetVisibleTopLevelWindowsForPids(int[] pids) {
        List<IntPtr> result = new List<IntPtr>();
        HashSet<int> pidSet = new HashSet<int>(pids);
        EnumWindows(delegate(IntPtr hWnd, IntPtr lParam) {
            int pid = 0;
            try { GetWindowThreadProcessId(hWnd, out pid); } catch { pid = 0; }
            if (pid != 0 && pidSet.Contains(pid)) {
                bool visible = false;
                int textLen = 0;
                try { visible = IsWindowVisible(hWnd); } catch { visible = false; }
                try { textLen = GetWindowTextLength(hWnd); } catch { textLen = 0; }
                if (visible && textLen > 0) { result.Add(hWnd); }
            }
            return true;
        }, IntPtr.Zero);
        return result.ToArray();
    }

    private static volatile bool hdAudioDialogGuardRunning;
    private static System.Threading.Thread hdAudioDialogGuardThread;
    private static int hdAudioDialogDismissCount;

    private static string ReadWindowText(IntPtr hWnd) {
        int length = 0;
        try { length = GetWindowTextLength(hWnd); } catch { length = 0; }
        if (length < 1) return String.Empty;
        System.Text.StringBuilder text = new System.Text.StringBuilder(length + 2);
        try { GetWindowText(hWnd, text, text.Capacity); } catch { return String.Empty; }
        return text.ToString();
    }

    private static void HideAndDismissHdAudioDialog() {
        EnumWindows(delegate(IntPtr hWnd, IntPtr lParam) {
            bool visible = false;
            try { visible = IsWindowVisible(hWnd); } catch { visible = false; }
            if (!visible) return true;

            System.Text.StringBuilder combined = new System.Text.StringBuilder(ReadWindowText(hWnd));
            IntPtr okButton = IntPtr.Zero;
            try {
                EnumChildWindows(hWnd, delegate(IntPtr child, IntPtr childParam) {
                    string childText = ReadWindowText(child);
                    if (!String.IsNullOrWhiteSpace(childText)) {
                        combined.Append(' ').Append(childText);
                        if (String.Equals(childText.Trim(), "OK", StringComparison.OrdinalIgnoreCase)) okButton = child;
                    }
                    return true;
                }, IntPtr.Zero);
            } catch { }

            if (combined.ToString().IndexOf("Changing HD Audio Power Timeout failed", StringComparison.OrdinalIgnoreCase) < 0) return true;

            try {
                SetWindowPos(hWnd, HWND_BOTTOM, -32000, -32000, 0, 0, SWP_NOSIZE | SWP_NOACTIVATE);
                ShowWindow(hWnd, 0);
                IntPtr result;
                if (okButton != IntPtr.Zero) SendMessageTimeout(okButton, 0x00F5, IntPtr.Zero, IntPtr.Zero, 0x0002, 250, out result);
                SendMessageTimeout(hWnd, 0x0010, IntPtr.Zero, IntPtr.Zero, 0x0002, 250, out result);
                System.Threading.Interlocked.Increment(ref hdAudioDialogDismissCount);
            } catch { }
            return true;
        }, IntPtr.Zero);
    }

    public static void StartHdAudioDialogGuard() {
        if (hdAudioDialogGuardRunning) return;
        System.Threading.Interlocked.Exchange(ref hdAudioDialogDismissCount, 0);
        hdAudioDialogGuardRunning = true;
        hdAudioDialogGuardThread = new System.Threading.Thread(delegate() {
            while (hdAudioDialogGuardRunning) {
                try { HideAndDismissHdAudioDialog(); } catch { }
                System.Threading.Thread.Sleep(20);
            }
        });
        hdAudioDialogGuardThread.IsBackground = true;
        hdAudioDialogGuardThread.Name = "TaC9 HD Audio Dialog Guard";
        hdAudioDialogGuardThread.Start();
    }

    public static int StopHdAudioDialogGuard() {
        hdAudioDialogGuardRunning = false;
        try {
            if (hdAudioDialogGuardThread != null && hdAudioDialogGuardThread.IsAlive) hdAudioDialogGuardThread.Join(750);
        } catch { }
        hdAudioDialogGuardThread = null;
        return System.Threading.Interlocked.Exchange(ref hdAudioDialogDismissCount, 0);
    }

    public static readonly IntPtr HWND_TOPMOST = new IntPtr(-1);
    public static readonly IntPtr HWND_NOTOPMOST = new IntPtr(-2);
    public static readonly IntPtr HWND_BOTTOM = new IntPtr(1);
    public const UInt32 SWP_NOSIZE = 0x0001;
    public const UInt32 SWP_NOMOVE = 0x0002;
    public const UInt32 SWP_NOACTIVATE = 0x0010;
    public const UInt32 SWP_SHOWWINDOW = 0x0040;
}
"@ -ErrorAction SilentlyContinue
} catch {}

function Hide-PowerShellConsole {
    try {
        $hwnd = [TaC9WindowTools]::GetConsoleWindow()
        if ($hwnd -ne [IntPtr]::Zero) {
            # 0 = hide. Keeps the background PowerShell window off-screen.
            [void][TaC9WindowTools]::ShowWindow($hwnd, 0)
            [void][TaC9WindowTools]::SetWindowPos($hwnd, [TaC9WindowTools]::HWND_BOTTOM, 0, 0, 0, 0, ([TaC9WindowTools]::SWP_NOMOVE -bor [TaC9WindowTools]::SWP_NOSIZE -bor [TaC9WindowTools]::SWP_NOACTIVATE))
        }
    } catch {}
}

function Send-MainAppBehind {
    # V70: only hide the PowerShell console and release TopMost.
    # Never restore, resize, move, snap, or send the GPU app behind after the user has moved it.
    try {
        Hide-PowerShellConsole
        Release-TaC9MainWindow
    } catch {}
}

function Open-ToolBehindApp {
    param(
        [Parameter(Mandatory=$true)][string]$FilePath,
        [string]$ArgumentList = "",
        [bool]$Admin = $false,
        [string]$WorkingDirectory = "",
        [bool]$SnapRightOnce = $false,
        [string[]]$SnapProcessNames = @(),
        [int]$SnapMaxAttempts = 70
    )

    # V65: single-click reliable opener.
    # Uses ShellExecute first so EXEs, folders, shell:AppsFolder, ms-settings, Store links,
    # and webpages open from one click without the app needing to be clicked again.
    try { Release-TaC9MainWindow } catch {}
    Send-MainAppBehind

    $p = $null
    $opened = $false
    $snapStartTime = Get-Date

    try {
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName = $FilePath
        if (-not [string]::IsNullOrWhiteSpace($ArgumentList)) { $psi.Arguments = $ArgumentList }
        if (-not [string]::IsNullOrWhiteSpace($WorkingDirectory) -and (Test-Path -LiteralPath $WorkingDirectory)) { $psi.WorkingDirectory = $WorkingDirectory }
        $psi.UseShellExecute = $true
        if ($Admin) { $psi.Verb = "runas" }
        $p = [System.Diagnostics.Process]::Start($psi)
        $opened = $true
    } catch {}

    if (-not $opened) {
        $params = @{ FilePath = $FilePath }
        if (-not [string]::IsNullOrWhiteSpace($ArgumentList)) { $params.ArgumentList = $ArgumentList }
        if ($Admin) { $params.Verb = "RunAs" }
        if (-not [string]::IsNullOrWhiteSpace($WorkingDirectory) -and (Test-Path -LiteralPath $WorkingDirectory)) { $params.WorkingDirectory = $WorkingDirectory }
        try {
            $p = Microsoft.PowerShell.Management\Start-Process @params -PassThru
            $opened = $true
        } catch {
            try {
                Microsoft.PowerShell.Management\Start-Process @params
                $opened = $true
            } catch {}
        }
    }

    if (-not $opened) {
        try {
            if (-not [string]::IsNullOrWhiteSpace($ArgumentList)) {
                $cmdArgs = '/c start "" "' + $FilePath + '" ' + $ArgumentList
            } else {
                $cmdArgs = '/c start "" "' + $FilePath + '"'
            }
            Microsoft.PowerShell.Management\Start-Process -FilePath "cmd.exe" -ArgumentList $cmdArgs -WindowStyle Hidden | Out-Null
            $opened = $true
        } catch {}
    }

    if (-not $opened) {
        Show-Warn "Open Failed" "Could not open:`n$FilePath"
    }

    # V82: optional one-time right-side placement for selected GPU workflow tools.
    # Every step click can move the opened/existing tool to the right once, then the timer stops so it stays fully movable/unlocked.
    if ($SnapRightOnce -and $opened) {
        try {
            if ($SnapProcessNames -eq $null -or $SnapProcessNames.Count -eq 0) {
                $SnapProcessNames = Get-TaC9SnapProcessNamesForPath -FilePath $FilePath
            }
            Schedule-MoveExternalWindowRight -ProcessObj $p -FilePath $FilePath -ProcessNames $SnapProcessNames -MaxAttempts $SnapMaxAttempts -NotBefore $snapStartTime
        } catch {}
    }

    try { $script:TaC9MainWindowReleased = $true; Release-TaC9MainWindow } catch {}
    return $p
}


function Get-PrimaryWorkArea {
    try {
        return [System.Windows.Forms.Screen]::PrimaryScreen.WorkingArea
    } catch {
        return [System.Drawing.Rectangle]::new(0,0,1920,1040)
    }
}

# V70_GPU_TRUE_FREE_MOVE: after the first startup placement, the GPU app is fully released.
# No later button, popup, external app opener, or timer is allowed to resize/reposition the main GPU app.
$script:TaC9MainWindowReleased = $false

function Release-TaC9MainWindow {
    try {
        if ($script:MainFormRef -ne $null -and -not $script:MainFormRef.IsDisposed) {
            $script:MainFormRef.TopMost = $false
            $script:MainFormRef.FormBorderStyle = [System.Windows.Forms.FormBorderStyle]::Sizable
            $script:MainFormRef.MaximizeBox = $true
            $script:MainFormRef.MinimizeBox = $true
            # Do NOT set Location, Bounds, Size, WindowState, BringToFront, or SendToBack here.
            # This keeps user movement/resizing/minimizing untouched after startup.
        }
    } catch {}
}

function Set-AppToLeftHalf {
    # V86: exact left-half placement for the TaC GPU app.
    # Uses direct bounds instead of a soft inset so it matches the requested screenshot.
    try {
        if ($script:TaC9MainWindowReleased -eq $true) {
            Release-TaC9MainWindow
            return
        }
        [void](Move-TaC9GuideWindowToLeftHalfExact)
    } catch {}
}

function Stop-TaC9WindowMoveTimers {
    # Safety release: stop any old split-screen timers so the GPU app/browser are not kept in place.
    try {
        if ($script:WindowMoveTimers -ne $null) {
            foreach ($tm in @($script:WindowMoveTimers)) {
                try { $tm.Stop() } catch {}
                try { $tm.Dispose() } catch {}
            }
            try { $script:WindowMoveTimers.Clear() } catch { $script:WindowMoveTimers = $null }
        }
    } catch {}
}


function Move-TaC9GuideWindowToLeftHalfExact {
    # V86: exact startup placement for the GPU app itself.
    # Matches the requested split-screen look: TaC GPU app on the LEFT half, opened tools/websites on the RIGHT half.
    # This is NOT a Windows snap lock. It only moves/resizes once and then the form is released.
    try {
        if ($script:MainFormRef -eq $null -or $script:MainFormRef.IsDisposed) { return $false }
        $wa = Get-PrimaryWorkArea
        $leftX = [int]$wa.Left
        $topY  = [int]$wa.Top
        $leftW = [int]([Math]::Floor($wa.Width / 2))
        $fullH = [int]$wa.Height
        if ($leftW -lt 640) { $leftW = [Math]::Max(520, [int]($wa.Width * 0.50)) }
        if ($fullH -lt 520) { $fullH = [Math]::Max(420, [int]$wa.Height) }

        $script:MainFormRef.WindowState = [System.Windows.Forms.FormWindowState]::Normal
        $script:MainFormRef.StartPosition = [System.Windows.Forms.FormStartPosition]::Manual
        $script:MainFormRef.FormBorderStyle = [System.Windows.Forms.FormBorderStyle]::Sizable
        $script:MainFormRef.MaximizeBox = $true
        $script:MainFormRef.MinimizeBox = $true
        $script:MainFormRef.TopMost = $false
        $script:MainFormRef.Bounds = New-Object System.Drawing.Rectangle($leftX, $topY, $leftW, $fullH)
        try { Update-ResponsiveLayout } catch {}
        try { $script:MainFormRef.Refresh() } catch {}
        return $true
    } catch { return $false }
}

function Snap-AppLeftExactOnceThenRelease {
    # V86: tries a few times after startup so Windows/layout creation is complete, then stops.
    # After it stops, the GPU app is fully movable/resizable/minimizable.
    try { Stop-TaC9WindowMoveTimers } catch {}
    try {
        if ($script:MainFormRef -eq $null -or $script:MainFormRef.IsDisposed) { return }
        $script:TaC9MainWindowReleased = $false
        [void](Move-TaC9GuideWindowToLeftHalfExact)
        try { $script:MainFormRef.Activate(); $script:MainFormRef.BringToFront() } catch {}

        $attempts = 0
        $releaseTimer = New-Object System.Windows.Forms.Timer
        $releaseTimer.Interval = 250
        $releaseTimer.Add_Tick({
            try {
                $attempts++
                if ($attempts -le 8) { [void](Move-TaC9GuideWindowToLeftHalfExact) }
                if ($attempts -ge 9) {
                    $script:TaC9MainWindowReleased = $true
                    Release-TaC9MainWindow
                    $releaseTimer.Stop()
                    $releaseTimer.Dispose()
                }
            } catch {
                try { $script:TaC9MainWindowReleased = $true; Release-TaC9MainWindow } catch {}
                try { $releaseTimer.Stop(); $releaseTimer.Dispose() } catch {}
            }
        })
        $releaseTimer.Start()
    } catch {
        try { $script:TaC9MainWindowReleased = $true; Release-TaC9MainWindow } catch {}
    }
}

function Snap-AppLeftOnceThenRelease {
    # V70_GPU_TRUE_FREE_MOVE: position the GPU app once at startup, then fully release it.
    # No keep-in-place loop, no TopMost lock, no repeated bounds enforcement.
    try { Stop-TaC9WindowMoveTimers } catch {}
    try {
        if ($script:MainFormRef -ne $null -and -not $script:MainFormRef.IsDisposed) {
            $script:TaC9MainWindowReleased = $false
            Set-AppToLeftHalf
            try { $script:MainFormRef.Activate(); $script:MainFormRef.BringToFront() } catch {}

            $releaseTimer = New-Object System.Windows.Forms.Timer
            $releaseTimer.Interval = 900
            $releaseTimer.Add_Tick({
                try {
                    $script:TaC9MainWindowReleased = $true
                    Release-TaC9MainWindow
                    $releaseTimer.Stop()
                    $releaseTimer.Dispose()
                } catch {}
            })
            $releaseTimer.Start()
        }
    } catch {
        try { $script:TaC9MainWindowReleased = $true; Release-TaC9MainWindow } catch {}
    }
}

function Snap-Step1BrowserRightOnceThenRelease {
    # Step 1 requested behavior: NVIDIA/browser window snaps to the RIGHT side once.
    # The GPU app itself is NEVER re-snapped after startup; it stays fully movable/resizable/minimizable.
    try { $script:TaC9MainWindowReleased = $true; Release-TaC9MainWindow } catch {}
    try { Schedule-MoveExternalWindowRight -ProcessObj $null -FilePath "Step1NvidiaDriverPage" -MaxAttempts 80 } catch {}
    try { Release-TaC9MainWindow } catch {}
}



function Move-WindowHandleToRightHalf {
    param([IntPtr]$Hwnd)

    if ($Hwnd -eq [IntPtr]::Zero) { return $false }

    try {
        $wa = Get-PrimaryWorkArea
        $leftW = [int]($wa.Width / 2)
        $rightX = [int]($wa.Left + $leftW)
        $rightW = [int]($wa.Width - $leftW)
        $h = [int]$wa.Height

        # Restore the tool/app, place it on the right half once, bring it forward,
        # then force NOTOPMOST so the user can move/minimize/resize/close it normally.
        [void][TaC9WindowTools]::ShowWindow($Hwnd, 9) # SW_RESTORE
        [void][TaC9WindowTools]::MoveWindow($Hwnd, $rightX, $wa.Top, $rightW, $h, $true)
        try { [void][TaC9WindowTools]::BringWindowToTop($Hwnd) } catch {}
        try { [void][TaC9WindowTools]::SetForegroundWindow($Hwnd) } catch {}
        try {
            [void][TaC9WindowTools]::SetWindowPos(
                $Hwnd,
                [TaC9WindowTools]::HWND_NOTOPMOST,
                0,0,0,0,
                ([TaC9WindowTools]::SWP_NOMOVE -bor [TaC9WindowTools]::SWP_NOSIZE -bor [TaC9WindowTools]::SWP_SHOWWINDOW)
            )
        } catch {}
        return $true
    } catch {
        return $false
    }
}

function Move-ProcessMainWindowToRightHalf {
    param($ProcessObj, [int]$TimeoutSeconds = 10)

    if ($ProcessObj -eq $null) { return $false }

    $end = (Get-Date).AddSeconds($TimeoutSeconds)
    while ((Get-Date) -lt $end) {
        try {
            $ProcessObj.Refresh()
            if ($ProcessObj.MainWindowHandle -ne 0) {
                return (Move-WindowHandleToRightHalf -Hwnd ([IntPtr]$ProcessObj.MainWindowHandle))
            }
        } catch {}
        Start-Sleep -Milliseconds 300
    }

    return $false
}

function Get-TaC9SnapProcessNamesForPath {
    param([string]$FilePath = "")

    $f = [string]$FilePath
    if ($f -match '(?i)nvidia\.com|http|https') {
        return @("msedge","chrome","brave","firefox","opera","vivaldi","iexplore")
    }
    if ($f -match '(?i)Display Driver Uninstaller|DDU') {
        return @("Display Driver Uninstaller","DDU")
    }
    if ($f -match '(?i)nvidiaProfileInspector') {
        return @("nvidiaProfileInspector","nvidiaProfileInspectorDmW")
    }
    if ($f -match '(?i)nvcpl|NVIDIA Control Panel|AppsFolder|9NF8H0H7WMLT') {
        return @("nvcplui","ApplicationFrameHost","WinStore.App","Microsoft Store")
    }
    if ($f -match '(?i)setup\.exe') {
        return @("setup")
    }
    if ($f -match '(?i)explorer\.exe') {
        return @("explorer")
    }
    return @("ApplicationFrameHost","explorer","setup","nvcplui","nvidiaProfileInspector","nvidiaProfileInspectorDmW","Display Driver Uninstaller","DDU","msedge","chrome","brave","firefox")
}


function Get-TaC9SnapCandidateProcesses {
    param(
        [string[]]$ProcessNames = @(),
        [datetime]$NotBefore = [datetime]::MinValue,
        [bool]$AllowExisting = $true
    )

    $patterns = @()
    foreach ($n in @($ProcessNames)) {
        if (-not [string]::IsNullOrWhiteSpace($n)) { $patterns += ([string]$n).Trim() }
    }
    if ($patterns.Count -eq 0) { return @() }

    try {
        $all = Get-Process -ErrorAction SilentlyContinue | Where-Object {
            $pn = $_.ProcessName
            if ([string]::IsNullOrWhiteSpace($pn)) { return $false }
            $match = $false
            foreach ($pat in $patterns) {
                $clean = $pat -replace '\.exe$',''
                if ($pn -like $clean -or $pn -like ($clean + '*') -or $pn -like ('*' + $clean + '*')) { $match = $true; break }
            }
            if (-not $match) { return $false }

            if ($AllowExisting -or $NotBefore -eq [datetime]::MinValue) { return $true }
            try { return ($_.StartTime -ge $NotBefore.AddSeconds(-8)) } catch { return $true }
        }
        return @($all | Sort-Object StartTime -Descending)
    } catch {
        return @()
    }
}

function Move-NewExternalWindowToRightHalf {
    param(
        [string[]]$ProcessNames = @(),
        [int]$TimeoutSeconds = 10,
        [datetime]$NotBefore = [datetime]::MinValue,
        [bool]$AllowExisting = $false
    )

    # V83: stronger external-app snap.
    # Uses process MainWindowHandle first, then enumerates visible top-level windows for the process.
    # This catches tools that launch child windows, UWP/Store windows, browsers, NPI, DDU, NVCleanstall, Settings, etc.
    $end = (Get-Date).AddSeconds($TimeoutSeconds)

    while ((Get-Date) -lt $end) {
        $procs = @(Get-TaC9SnapCandidateProcesses -ProcessNames $ProcessNames -NotBefore $NotBefore -AllowExisting $AllowExisting)

        foreach ($proc in $procs) {
            try {
                $proc.Refresh()
                if ($proc.MainWindowHandle -ne 0) {
                    if (Move-WindowHandleToRightHalf -Hwnd ([IntPtr]$proc.MainWindowHandle)) { return $true }
                }
            } catch {}
        }

        try {
            $ids = @($procs | ForEach-Object { try { [int]$_.Id } catch {} } | Where-Object { $_ -gt 0 } | Select-Object -Unique)
            if ($ids.Count -gt 0) {
                $handles = [TaC9WindowTools]::GetVisibleTopLevelWindowsForPids([int[]]$ids)
                foreach ($h in @($handles)) {
                    if ($h -ne [IntPtr]::Zero) {
                        if (Move-WindowHandleToRightHalf -Hwnd ([IntPtr]$h)) { return $true }
                    }
                }
            }
        } catch {}

        Start-Sleep -Milliseconds 250
    }

    return $false
}

function Move-KnownExternalAppsRight {
    param([string]$FilePath = "")

    # URI launches often do not return a useful process object. This catches common apps
    # opened by this guide and pushes them to the right half.
    $names = @(
        "explorer",
        "msedge",
        "chrome",
        "brave",
        "firefox",
        "ApplicationFrameHost",
        "SystemSettings",
        "NVCleanstall",
        "Display Driver Uninstaller",
        "DDU",
        "nvidiaProfileInspector",
        "nvidiaProfileInspectorDmW",
        "nvcplui",
        "control",
        "setup",
        "Microsoft Store",
        "WinStore.App"
    )

    # Store and Settings usually sit behind ApplicationFrameHost.
    [void](Move-NewExternalWindowToRightHalf -ProcessNames $names -TimeoutSeconds 8)
}


function Move-KnownExternalAppsRightOnce {
    param([string]$FilePath = "")

    $names = @(
        "explorer",
        "msedge",
        "chrome",
        "brave",
        "firefox",
        "ApplicationFrameHost",
        "SystemSettings",
        "NVCleanstall",
        "Display Driver Uninstaller",
        "DDU",
        "nvidiaProfileInspector",
        "nvidiaProfileInspectorDmW",
        "nvcplui",
        "control",
        "setup",
        "WinStore.App"
    )

    foreach ($name in $names) {
        try {
            $proc = Get-Process -Name $name -ErrorAction SilentlyContinue |
                Where-Object { $_.MainWindowHandle -ne 0 } |
                Sort-Object StartTime -Descending |
                Select-Object -First 1

            if ($proc -and $proc.MainWindowHandle -ne 0) {
                if (Move-WindowHandleToRightHalf -Hwnd ([IntPtr]$proc.MainWindowHandle)) {
                    return $true
                }
            }
        } catch {}
    }

    return $false
}

function Schedule-MoveExternalWindowRight {
    param(
        $ProcessObj,
        [string]$FilePath = "",
        [int]$MaxAttempts = 20,
        [string[]]$ProcessNames = @(),
        [datetime]$NotBefore = [datetime]::MinValue,
        [bool]$AllowExistingFallback = $true
    )

    # Runs small quick attempts on a timer so the app does not freeze while waiting
    # for slow apps like Microsoft Store, Settings, NVCleanstall, DDU, or browsers.
    # V87 also launches an independent hidden helper so the snap still works while the main UI is busy.
    try {
        if ($ProcessNames -eq $null -or $ProcessNames.Count -eq 0) { $ProcessNames = Get-TaC9SnapProcessNamesForPath -FilePath $FilePath }
        Start-TaC9ExternalRightSnapHelper -ProcessNames $ProcessNames -NotBefore $NotBefore -MaxAttempts ([Math]::Max($MaxAttempts, 90)) -AllowExistingAfterAttempts 8
    } catch {}
    try {
        if ($script:WindowMoveTimers -eq $null) {
            $script:WindowMoveTimers = New-Object System.Collections.ArrayList
        }

        $attempts = 0
        $timer = New-Object System.Windows.Forms.Timer
        $timer.Interval = 300

        $timer.Add_Tick({
            try {
                $moved = $false

                if ($ProcessObj -ne $null) {
                    try {
                        $ProcessObj.Refresh()
                        if ($ProcessObj.MainWindowHandle -ne 0) {
                            $moved = Move-WindowHandleToRightHalf -Hwnd ([IntPtr]$ProcessObj.MainWindowHandle)
                        }
                    } catch {}
                }

                if (-not $moved) {
                    if ($ProcessNames -eq $null -or $ProcessNames.Count -eq 0) {
                        $ProcessNames = Get-TaC9SnapProcessNamesForPath -FilePath $FilePath
                    }
                    $moved = Move-NewExternalWindowToRightHalf -ProcessNames $ProcessNames -TimeoutSeconds 1 -NotBefore $NotBefore -AllowExisting $false

                    # If the tool/app was already open before this click, StartTime may be older than NotBefore.
                    # After a couple quick tries, also allow matching existing windows to move right once.
                    # This makes every step click re-snap the tool to the right side, then unlocks it completely.
                    if (-not $moved -and $AllowExistingFallback -and $attempts -ge 1) {
                        $moved = Move-NewExternalWindowToRightHalf -ProcessNames $ProcessNames -TimeoutSeconds 1 -NotBefore ([datetime]::MinValue) -AllowExisting $true
                    }
                }

                $attempts++

                if ($moved -or $attempts -ge $MaxAttempts) {
                    try { $timer.Stop() } catch {}
                    try { [void]$script:WindowMoveTimers.Remove($timer) } catch {}
                    try { $timer.Dispose() } catch {}
                }
            } catch {
                try { $timer.Stop() } catch {}
                try { [void]$script:WindowMoveTimers.Remove($timer) } catch {}
                try { $timer.Dispose() } catch {}
            }
        })

        [void]$script:WindowMoveTimers.Add($timer)
        $timer.Start()
    } catch {}
}


function Get-TaC9BroadExternalStepSnapNames {
    # V86: broad list used after every GPU workflow step click.
    # This catches websites, NVCleanstall, DDU, NPI, NVIDIA CP, Store, Settings, and installer windows.
    return @(
        "msedge","chrome","brave","firefox","opera","vivaldi","iexplore",
        "ApplicationFrameHost","SystemSettings","WinStore.App","Microsoft Store",
        "NVCleanstall","Display Driver Uninstaller","DDU",
        "nvidiaProfileInspector","nvidiaProfileInspectorDmW",
        "nvcplui","control","setup","NVIDIA app","NVIDIAApp","explorer"
    )
}


function Start-TaC9ExternalRightSnapHelper {
    param(
        [string[]]$ProcessNames = @(),
        [datetime]$NotBefore = [datetime]::MinValue,
        [int]$MaxAttempts = 80,
        [int]$AllowExistingAfterAttempts = 10
    )

    # V87: independent snap helper.  WinForms timers can pause while the app is opening tools,
    # so this launches a tiny hidden PowerShell helper that snaps the opened tool/browser to
    # the RIGHT half one time and then exits.  After it exits the tool is fully unlocked.
    try {
        if ($ProcessNames -eq $null -or $ProcessNames.Count -eq 0) { $ProcessNames = Get-TaC9BroadExternalStepSnapNames }
        $cleanNames = @()
        foreach ($n in @($ProcessNames)) {
            if (-not [string]::IsNullOrWhiteSpace([string]$n)) { $cleanNames += ([string]$n).Trim() }
        }
        if ($cleanNames.Count -eq 0) { return }

        $helperPath = Join-Path $env:TEMP "TaC9_GPU_Snap_Right_Helper.ps1"
        $namesEncoded = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes(($cleanNames -join '|')))
        $ticks = 0
        try { if ($NotBefore -ne [datetime]::MinValue) { $ticks = $NotBefore.Ticks } } catch { $ticks = 0 }

        $helperCode = @'
param(
    [string]$NamesB64,
    [long]$NotBeforeTicks = 0,
    [int]$MaxAttempts = 80,
    [int]$IntervalMs = 180,
    [int]$AllowExistingAfterAttempts = 10
)

try { Add-Type -AssemblyName System.Windows.Forms -ErrorAction SilentlyContinue } catch {}
try {
Add-Type @"
using System;
using System.Text;
using System.Collections.Generic;
using System.Runtime.InteropServices;
public class TaC9SnapWin {
    [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
    [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);
    [DllImport("user32.dll")] public static extern bool MoveWindow(IntPtr hWnd, int X, int Y, int nWidth, int nHeight, bool bRepaint);
    [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr hWnd, IntPtr hWndInsertAfter, int X, int Y, int cx, int cy, UInt32 uFlags);
    [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr hWnd);
    [DllImport("user32.dll")] public static extern int GetWindowTextLength(IntPtr hWnd);
    [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetWindowText(IntPtr hWnd, StringBuilder text, int count);
    [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr hWnd, out int lpdwProcessId);
    public delegate bool EnumWindowsProc(IntPtr hWnd, IntPtr lParam);
    [DllImport("user32.dll")] public static extern bool EnumWindows(EnumWindowsProc lpEnumFunc, IntPtr lParam);
    public static readonly IntPtr HWND_NOTOPMOST = new IntPtr(-2);
    public const UInt32 SWP_NOSIZE = 0x0001;
    public const UInt32 SWP_NOMOVE = 0x0002;
    public const UInt32 SWP_SHOWWINDOW = 0x0040;
}
"@ -ErrorAction SilentlyContinue
} catch {}
try { [void][TaC9SnapWin]::SetProcessDPIAware() } catch {}

function Get-WindowTitle([IntPtr]$h) {
    try {
        $len = [TaC9SnapWin]::GetWindowTextLength($h)
        if ($len -le 0) { return "" }
        $sb = New-Object System.Text.StringBuilder($len + 2)
        [void][TaC9SnapWin]::GetWindowText($h, $sb, $sb.Capacity)
        return $sb.ToString()
    } catch { return "" }
}

function Get-VisibleTopWindowsForPids([int[]]$pids) {
    $result = New-Object System.Collections.Generic.List[System.IntPtr]
    $pidSet = New-Object 'System.Collections.Generic.HashSet[int]'
    foreach ($id in @($pids)) { try { [void]$pidSet.Add([int]$id) } catch {} }
    if ($pidSet.Count -eq 0) { return @() }
    $callback = [TaC9SnapWin+EnumWindowsProc]{
        param([IntPtr]$hwnd, [IntPtr]$lparam)
        try {
            $pid = 0
            [void][TaC9SnapWin]::GetWindowThreadProcessId($hwnd, [ref]$pid)
            if ($pid -gt 0 -and $pidSet.Contains([int]$pid)) {
                if ([TaC9SnapWin]::IsWindowVisible($hwnd) -and [TaC9SnapWin]::GetWindowTextLength($hwnd) -gt 0) {
                    $title = Get-WindowTitle $hwnd
                    if ($title -notmatch '(?i)TaC-_-9s GPU Debloat APP|TaC-_-9s User|User License Launcher|App Installer Hub') {
                        $result.Add($hwnd)
                    }
                }
            }
        } catch {}
        return $true
    }
    [void][TaC9SnapWin]::EnumWindows($callback, [IntPtr]::Zero)
    return @($result.ToArray())
}

function Test-NameMatch([string]$procName, [string[]]$names) {
    if ([string]::IsNullOrWhiteSpace($procName)) { return $false }
    foreach ($raw in @($names)) {
        if ([string]::IsNullOrWhiteSpace($raw)) { continue }
        $n = ([string]$raw).Trim() -replace '\.exe$',''
        if ($procName -ieq $n) { return $true }
        if ($procName -like ($n + '*')) { return $true }
        if ($procName -like ('*' + $n + '*')) { return $true }
    }
    return $false
}

function Move-ToRight([IntPtr]$hwnd) {
    try {
        if ($hwnd -eq [IntPtr]::Zero) { return $false }
        $wa = [System.Windows.Forms.Screen]::PrimaryScreen.WorkingArea
        $leftW = [int][Math]::Floor($wa.Width / 2)
        $x = [int]($wa.Left + $leftW)
        $y = [int]$wa.Top
        $w = [int]($wa.Width - $leftW)
        $h = [int]$wa.Height
        [void][TaC9SnapWin]::ShowWindow($hwnd, 9)
        Start-Sleep -Milliseconds 70
        [void][TaC9SnapWin]::MoveWindow($hwnd, $x, $y, $w, $h, $true)
        [void][TaC9SnapWin]::SetWindowPos($hwnd, [TaC9SnapWin]::HWND_NOTOPMOST, 0,0,0,0, ([TaC9SnapWin]::SWP_NOMOVE -bor [TaC9SnapWin]::SWP_NOSIZE -bor [TaC9SnapWin]::SWP_SHOWWINDOW))
        return $true
    } catch { return $false }
}

try {
    $namesText = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($NamesB64))
    $names = @($namesText -split '\|' | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
} catch { $names = @() }
if ($names.Count -eq 0) { exit }

$notBefore = [datetime]::MinValue
try { if ($NotBeforeTicks -gt 0) { $notBefore = [datetime]::new($NotBeforeTicks) } } catch { $notBefore = [datetime]::MinValue }

for ($i=0; $i -lt $MaxAttempts; $i++) {
    try {
        $allowExisting = ($i -ge $AllowExistingAfterAttempts)
        $procs = @(Get-Process -ErrorAction SilentlyContinue | Where-Object {
            try {
                if (-not (Test-NameMatch $_.ProcessName $names)) { return $false }
                if ($allowExisting -or $notBefore -eq [datetime]::MinValue) { return $true }
                try { return ($_.StartTime -ge $notBefore.AddSeconds(-10)) } catch { return $true }
            } catch { return $false }
        })

        # Prefer the most recently launched matching tool. This avoids moving old browser windows when DDU/NPI/NVCleanstall just opened.
        $procs = @($procs | Sort-Object @{Expression={ try { $_.StartTime } catch { [datetime]::MinValue } }; Descending=$true})

        foreach ($p in $procs) {
            try {
                $p.Refresh()
                if ($p.MainWindowHandle -ne 0) {
                    if (Move-ToRight ([IntPtr]$p.MainWindowHandle)) { exit }
                }
            } catch {}
        }

        $ids = @($procs | ForEach-Object { try { [int]$_.Id } catch {} } | Where-Object { $_ -gt 0 } | Select-Object -Unique)
        if ($ids.Count -gt 0) {
            foreach ($h in @(Get-VisibleTopWindowsForPids ([int[]]$ids))) {
                if (Move-ToRight ([IntPtr]$h)) { exit }
            }
        }
    } catch {}
    Start-Sleep -Milliseconds $IntervalMs
}
'@
        Set-Content -LiteralPath $helperPath -Value $helperCode -Encoding UTF8 -Force
        $argList = @(
            '-NoProfile','-ExecutionPolicy','Bypass','-WindowStyle','Hidden','-File',"`"$helperPath`"",
            '-NamesB64',"`"$namesEncoded`"",
            '-NotBeforeTicks',"$ticks",
            '-MaxAttempts',"$MaxAttempts",
            '-IntervalMs','180',
            '-AllowExistingAfterAttempts',"$AllowExistingAfterAttempts"
        ) -join ' '
        Start-Process -FilePath 'powershell.exe' -ArgumentList $argList -WindowStyle Hidden | Out-Null
    } catch {}
}

function Schedule-TaC9ExternalStepSnapRightStrong {
    param(
        [datetime]$NotBefore = [datetime]::MinValue,
        [int]$MaxAttempts = 140
    )

    # V86/V87: safety net for all step-opened external windows.
    # It tries repeatedly, moves the matching external tool/browser to the RIGHT half, then stops.
    # Stopping the timer/helper is what unlocks the window after placement.
    try {
        if ($script:WindowMoveTimers -eq $null) {
            $script:WindowMoveTimers = New-Object System.Collections.ArrayList
        }
        $names = Get-TaC9BroadExternalStepSnapNames
        try { Start-TaC9ExternalRightSnapHelper -ProcessNames $names -NotBefore $NotBefore -MaxAttempts ([Math]::Max($MaxAttempts, 140)) -AllowExistingAfterAttempts 14 } catch {}
        $attempts = 0
        $timer = New-Object System.Windows.Forms.Timer
        $timer.Interval = 300
        $timer.Add_Tick({
            try {
                $attempts++
                $allowExisting = $false
                if ($attempts -ge 4) { $allowExisting = $true }
                $moved = Move-NewExternalWindowToRightHalf -ProcessNames $names -TimeoutSeconds 1 -NotBefore $NotBefore -AllowExisting:$allowExisting
                if ($moved -or $attempts -ge $MaxAttempts) {
                    try { $timer.Stop() } catch {}
                    try { [void]$script:WindowMoveTimers.Remove($timer) } catch {}
                    try { $timer.Dispose() } catch {}
                    try { $script:TaC9MainWindowReleased = $true; Release-TaC9MainWindow } catch {}
                }
            } catch {
                try { $timer.Stop() } catch {}
                try { [void]$script:WindowMoveTimers.Remove($timer) } catch {}
                try { $timer.Dispose() } catch {}
            }
        })
        [void]$script:WindowMoveTimers.Add($timer)
        $timer.Start()
    } catch {}
}


function Schedule-MoveExplorerFolderRightOnce {
    param(
        [Parameter(Mandatory=$true)][string]$FolderPath,
        [int]$MaxAttempts = 50
    )

    # V77: Explorer folder snap helper for Step 4.
    # Explorer often reuses an existing process, so Process.Start may not return a new MainWindowHandle.
    # This uses Shell.Application to find the exact folder window by path, moves it to the right once,
    # then stops. It does not keep Explorer locked and it does not touch the main TaC9 app position.
    try {
        if ($script:WindowMoveTimers -eq $null) {
            $script:WindowMoveTimers = New-Object System.Collections.ArrayList
        }

        $target = [System.IO.Path]::GetFullPath($FolderPath).TrimEnd('\')
        $attempts = 0
        $timer = New-Object System.Windows.Forms.Timer
        $timer.Interval = 300

        $timer.Add_Tick({
            try {
                $moved = $false
                $attempts++

                try {
                    $shell = New-Object -ComObject Shell.Application
                    foreach ($w in @($shell.Windows())) {
                        try {
                            $p = ""
                            try { $p = [string]$w.Document.Folder.Self.Path } catch {}
                            if (-not [string]::IsNullOrWhiteSpace($p)) {
                                $full = [System.IO.Path]::GetFullPath($p).TrimEnd('\')
                                if ($full -ieq $target) {
                                    $hwndNum = 0
                                    try { $hwndNum = [int64]$w.HWND } catch { $hwndNum = 0 }
                                    if ($hwndNum -ne 0) {
                                        $moved = Move-WindowHandleToRightHalf -Hwnd ([IntPtr]$hwndNum)
                                        if ($moved) { break }
                                    }
                                }
                            }
                        } catch {}
                    }
                } catch {}

                # Fallback: if COM did not find the exact folder yet, move the newest visible Explorer window once.
                if (-not $moved -and $attempts -ge 6) {
                    try {
                        $proc = Get-Process -Name explorer -ErrorAction SilentlyContinue |
                            Where-Object { $_.MainWindowHandle -ne 0 } |
                            Sort-Object StartTime -Descending |
                            Select-Object -First 1
                        if ($proc -and $proc.MainWindowHandle -ne 0) {
                            $moved = Move-WindowHandleToRightHalf -Hwnd ([IntPtr]$proc.MainWindowHandle)
                        }
                    } catch {}
                }

                if ($moved -or $attempts -ge $MaxAttempts) {
                    try { $timer.Stop() } catch {}
                    try { [void]$script:WindowMoveTimers.Remove($timer) } catch {}
                    try { $timer.Dispose() } catch {}
                    try { $script:TaC9MainWindowReleased = $true; Release-TaC9MainWindow } catch {}
                }
            } catch {
                try { $timer.Stop() } catch {}
                try { [void]$script:WindowMoveTimers.Remove($timer) } catch {}
                try { $timer.Dispose() } catch {}
            }
        })

        [void]$script:WindowMoveTimers.Add($timer)
        $timer.Start()
    } catch {}
}


# --- end split-screen helper ---




$ScriptRoot = [AppDomain]::CurrentDomain.BaseDirectory.TrimEnd('\')
# --- TaC-_-9s startup error logging ---
$ErrorActionPreference = "Stop"
$TaC9LogFile = Join-Path $ScriptRoot "TaC9_GPU_Debloat_App_ERROR_LOG.txt"

function Write-TaC9StartupLog {
    param([string]$Message)
    try {
        $stamp = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
        Add-Content -Path $TaC9LogFile -Value "$stamp  $Message" -Encoding UTF8
    } catch {}
}

Write-TaC9StartupLog "GPU app launch started."
# --- end startup error logging ---

if ([string]::IsNullOrWhiteSpace($ScriptRoot)) { $ScriptRoot = (Get-Location).Path }

$Desktop = [Environment]::GetFolderPath("Desktop")
$TaC9DesktopRoot = Join-Path $Desktop "TaC-_-9s Opti Folder"
$DebloatGpuFolder = Join-Path $TaC9DesktopRoot "DEBLOAT GPU"
$NvidiaDriverUrl = "https://www.nvidia.com/en-us/drivers/"

function Get-TaC9UpdatedToolExe {
    param([string]$ToolId,[string]$Filter,[string]$BundledPath)

    $bundledVersion = [version]'0.0.0.0'
    if (Test-Path -LiteralPath $BundledPath -PathType Leaf) {
        try {
            $rawBundledVersion = [Diagnostics.FileVersionInfo]::GetVersionInfo($BundledPath).ProductVersion
            $bundledMatch = [regex]::Match([string]$rawBundledVersion, '\d+(?:\.\d+){1,3}')
            if ($bundledMatch.Success) { $bundledVersion = [version]$bundledMatch.Value }
        } catch {}
    }

    try {
        $localData = [Environment]::GetFolderPath('LocalApplicationData')
        $updatedRoot = Join-Path $localData "TaC9\Tools\$ToolId\Current"
        if (Test-Path -LiteralPath $updatedRoot -PathType Container) {
            $updated = Get-ChildItem -LiteralPath $updatedRoot -Recurse -File -Filter $Filter -ErrorAction SilentlyContinue |
                Sort-Object LastWriteTime -Descending | Select-Object -First 1
            if ($updated -and $updated.Length -gt 0) {
                $rawUpdatedVersion = [Diagnostics.FileVersionInfo]::GetVersionInfo($updated.FullName).ProductVersion
                $updatedMatch = [regex]::Match([string]$rawUpdatedVersion, '\d+(?:\.\d+){1,3}')
                $updatedVersion = if ($updatedMatch.Success) { [version]$updatedMatch.Value } else { [version]'0.0.0.0' }
                if ($updatedVersion -gt $bundledVersion) { return $updated.FullName }
            }
        }
    } catch {}

    return $BundledPath
}

function Initialize-TaC9GpuNpiProfile {
    param([string]$BundledProfile)
    try {
        if (-not (Test-Path -LiteralPath $BundledProfile -PathType Leaf)) { return $BundledProfile }
        $localData = [Environment]::GetFolderPath('LocalApplicationData')
        $profileRoot = Join-Path $localData 'TaC9\Profiles\NVIDIA Profile Inspector'
        $active = Join-Path $profileRoot 'TaC9-Current-Profile.txt'
        $statePath = Join-Path $profileRoot 'profile-state.json'
        New-Item -ItemType Directory -Force -Path $profileRoot | Out-Null
        $bundledHash = (Get-FileHash -LiteralPath $BundledProfile -Algorithm SHA256).Hash.ToUpperInvariant()
        $previousBundledHash = $null
        if (Test-Path -LiteralPath $statePath -PathType Leaf) {
            try { $previousBundledHash = [string](Get-Content -LiteralPath $statePath -Raw | ConvertFrom-Json).BundledHash } catch {}
        }
        $replace = -not (Test-Path -LiteralPath $active -PathType Leaf)
        if (-not $replace) {
            $activeHash = (Get-FileHash -LiteralPath $active -Algorithm SHA256).Hash.ToUpperInvariant()
            if ($activeHash -ne $bundledHash.ToUpperInvariant()) { $replace = $true }
        }
        if ($replace) { Copy-Item -LiteralPath $BundledProfile -Destination $active -Force }
        [ordered]@{
            SchemaVersion=1
            BundledHash=$bundledHash
            BundledFileName=(Split-Path -Leaf $BundledProfile)
            ActiveFile=$active
            UpdatedAt=(Get-Date).ToUniversalTime().ToString('o')
        } | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $statePath -Encoding UTF8
        if (Test-Path -LiteralPath $active -PathType Leaf) { return $active }
    } catch {}
    return $BundledProfile
}

$NvCleanstallBundled = Join-Path $ScriptRoot "Included Files\01_NVCleanstall\NVCleanstall_1.19.0.exe"
$NvCleanstall = Get-TaC9UpdatedToolExe -ToolId 'nvcleanstall' -Filter 'NVCleanstall*.exe' -BundledPath $NvCleanstallBundled
$NvCleanstallSettings = Join-Path $ScriptRoot "Text Notes\04_NVCLEANSTALL_SETTINGS_TO_APPLY.txt"
$DduBundledExe = Join-Path $ScriptRoot "Included Files\02_DDU\Display Driver Uninstaller.exe"
$DduExe = Get-TaC9UpdatedToolExe -ToolId 'ddu' -Filter 'Display Driver Uninstaller.exe' -BundledPath $DduBundledExe
$NpiBundledFolder = Join-Path $ScriptRoot "Included Files\NVIDIA Profile Inspector"
$NpiBundledExe = Join-Path $NpiBundledFolder "nvidiaProfileInspector.exe"
$NpiExe = Get-TaC9UpdatedToolExe -ToolId 'npi' -Filter 'nvidiaProfileInspector.exe' -BundledPath $NpiBundledExe
$NpiBundledProfile = Join-Path $ScriptRoot "Included Files\NVIDIA Profile Inspector\621.24.txt"
$NpiProfile = Initialize-TaC9GpuNpiProfile -BundledProfile $NpiBundledProfile
$NpiDesktopFolder = Join-Path $TaC9DesktopRoot "NVIDIA Profile Inspector"
$NpiDesktopExe = Join-Path $NpiDesktopFolder "nvidiaProfileInspector.exe"
$NpiDesktopProfile = Join-Path $NpiDesktopFolder "621.24.txt"
$NpiBundledSource = "Bundled offline nvidiaProfileInspector.zip"
$MicrosoftStoreInstaller = Join-Path $ScriptRoot "Included Files\05_Microsoft_Store_Installer\Microsoft Store Installer.exe"
$TaC9NvidiaInstaller = Join-Path $ScriptRoot "Included Files\TaC9 NVIDIA Control Panel Installer.exe"
$CleanDriverSetup = Join-Path $DebloatGpuFolder "setup.exe"
$HtmlGuide = Join-Path $ScriptRoot "APP GUIDE.html"
$BackgroundPath = Join-Path $ScriptRoot "assets\Correct_TaC9_Background.png"
$ImagesFolder = Join-Path $ScriptRoot "images"

$script:StepImages = @()
$script:StepDescriptions = @()
$script:StepImageIndex = 0
$script:CurrentImageObject = $null

function Show-Info($title, $msg) {
    [System.Windows.Forms.MessageBox]::Show($msg, $title, [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information) | Out-Null
}

function Show-Warn($title, $msg) {
    [System.Windows.Forms.MessageBox]::Show($msg, $title, [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Warning) | Out-Null
}


function Ask-YesNo($title, $msg) {
    return [System.Windows.Forms.MessageBox]::Show($msg, $title, [System.Windows.Forms.MessageBoxButtons]::YesNo, [System.Windows.Forms.MessageBoxIcon]::Question)
}


function Show-TopMostMessageBox {
    param(
        [string]$Title,
        [string]$Message,
        [System.Windows.Forms.MessageBoxIcon]$Icon = [System.Windows.Forms.MessageBoxIcon]::Information
    )

    $owner = New-Object System.Windows.Forms.Form
    try {
        $owner.Size = New-Object System.Drawing.Size(1,1)
        $owner.StartPosition = "Manual"
        $owner.Location = New-Object System.Drawing.Point(-32000,-32000)
        $owner.ShowInTaskbar = $false
        $owner.TopMost = $true
        $owner.Opacity = 0
        $owner.Show()
        $owner.Activate()
        $owner.BringToFront()
        return [System.Windows.Forms.MessageBox]::Show(
            $owner,
            $Message,
            $Title,
            [System.Windows.Forms.MessageBoxButtons]::OK,
            $Icon
        )
    } finally {
        try { $owner.Close() } catch {}
        try { $owner.Dispose() } catch {}
    }
}


function Open-WindowsUpdateUnlocked {
    # Opens Windows Update without any keep-on-top popup, invisible owner window, or repeated window-position timer.
    # It leaves the TaC9 app movable/minimizable immediately after the click.
    try {
        if ($script:MainFormRef -ne $null -and -not $script:MainFormRef.IsDisposed) {
            Release-TaC9MainWindow
        }
    } catch {}

    $snapStartTime = Get-Date
    try {
        Microsoft.PowerShell.Management\Start-Process -FilePath "ms-settings:windowsupdate" -WindowStyle Normal | Out-Null
        try { Schedule-MoveExternalWindowRight -ProcessObj $null -FilePath "ms-settings:windowsupdate" -ProcessNames @("SystemSettings","ApplicationFrameHost") -MaxAttempts 60 -NotBefore $snapStartTime | Out-Null } catch {}
    } catch {
        Show-Warn "Windows Update Open Failed" "Could not open Windows Update settings automatically.`n`nOpen Settings > Windows Update manually."
    }

    try {
        if ($script:MainFormRef -ne $null -and -not $script:MainFormRef.IsDisposed) {
            $script:MainFormRef.TopMost = $false
        }
    } catch {}
}

function Get-TaC9UpdatePauseStatePath {
    $root = Join-Path $env:ProgramData "TaC9\GPU"
    try { New-Item -ItemType Directory -Path $root -Force | Out-Null } catch {}
    return (Join-Path $root "Step5_UpdatePause_State.json")
}

function Get-TaC9WUValue {
    param([string]$Path,[string]$Name)
    try {
        $item = Get-ItemProperty -Path $Path -Name $Name -ErrorAction Stop
        return $item.$Name
    } catch {
        return $null
    }
}

function Test-TaC9DateInFuture {
    param([object]$Value)
    if ($null -eq $Value) { return $false }
    try {
        $s = [string]$Value
        if ([string]::IsNullOrWhiteSpace($s)) { return $false }
        $dt = [datetime]::Parse($s, [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::AssumeUniversal)
        return ($dt.ToUniversalTime() -gt (Get-Date).ToUniversalTime().AddMinutes(5))
    } catch {
        return $false
    }
}

function Test-TaC9WindowsUpdateUsable {
    $reasons = New-Object System.Collections.Generic.List[string]

    try {
        $wua = Get-CimInstance -ClassName Win32_Service -Filter "Name='wuauserv'" -ErrorAction Stop
        if ($null -eq $wua) { $reasons.Add("Windows Update service is missing") }
        elseif ($wua.StartMode -eq "Disabled") { $reasons.Add("Windows Update service is already disabled") }
    } catch {
        $reasons.Add("Windows Update service could not be read or is missing")
    }

    try {
        $uso = Get-CimInstance -ClassName Win32_Service -Filter "Name='UsoSvc'" -ErrorAction Stop
        if ($null -eq $uso) { $reasons.Add("Update Orchestrator service is missing") }
        elseif ($uso.StartMode -eq "Disabled") { $reasons.Add("Update Orchestrator service is already disabled") }
    } catch {
        # Some custom Windows builds remove or rename Update Orchestrator. Treat that as a skip so Step 10 never re-enables it.
        $reasons.Add("Update Orchestrator service could not be read or is missing")
    }

    try {
        $au = "HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU"
        $noAuto = Get-TaC9WUValue -Path $au -Name "NoAutoUpdate"
        if ($noAuto -eq 1) { $reasons.Add("Windows Update is disabled by policy") }
    } catch {}

    return [pscustomobject]@{
        Usable = ($reasons.Count -eq 0)
        Reason = (($reasons | Select-Object -Unique) -join "; ")
    }
}

function Test-TaC9WindowsUpdateAlreadyPaused {
    $ux = "HKLM:\SOFTWARE\Microsoft\WindowsUpdate\UX\Settings"
    $names = @(
        "PauseUpdatesExpiryTime",
        "PauseQualityUpdatesEndTime",
        "PauseFeatureUpdatesEndTime"
    )
    foreach ($name in $names) {
        if (Test-TaC9DateInFuture (Get-TaC9WUValue -Path $ux -Name $name)) { return $true }
    }
    return $false
}

function Invoke-TaC9Step5PauseUpdatesSilent {
    $statePath = Get-TaC9UpdatePauseStatePath
    $ux = "HKLM:\SOFTWARE\Microsoft\WindowsUpdate\UX\Settings"
    $check = Test-TaC9WindowsUpdateUsable

    if (-not $check.Usable) {
        $state = [ordered]@{
            Version = 1
            Action = "Skipped"
            Reason = $check.Reason
            CreatedUtc = (Get-Date).ToUniversalTime().ToString("o")
            OwnsPause = $false
        }
        try { $state | ConvertTo-Json -Depth 4 | Set-Content -Path $statePath -Encoding UTF8 -Force } catch {}
        Show-Info "TaC-_-9s Step 5" "Windows Update already appears paused or disabled on this PC.`n`nNo changes were made.`n`nYou can continue to Step 6 - Open DDU."
        try { $status.Text = "STEP 5 SKIPPED:`r`n`r`nWindows Update already appears paused or disabled on this PC.`r`nReason: $($check.Reason)`r`n`r`nNo changes were made. Continue to Step 6 - Open DDU." } catch {}
        return
    }

    if (Test-TaC9WindowsUpdateAlreadyPaused) {
        $state = [ordered]@{
            Version = 1
            Action = "AlreadyPaused"
            Reason = "Windows Update was already paused before Step 5."
            CreatedUtc = (Get-Date).ToUniversalTime().ToString("o")
            OwnsPause = $false
        }
        try { $state | ConvertTo-Json -Depth 4 | Set-Content -Path $statePath -Encoding UTF8 -Force } catch {}
        Show-Info "TaC-_-9s Step 5" "Windows Update was already paused before this step.`n`nNo extra changes were made.`n`nContinue to Step 6 - Open DDU."
        try { $status.Text = "STEP 5 DETECTED EXISTING PAUSE:`r`n`r`nWindows Update was already paused before this step.`r`nNo extra pause was applied.`r`n`r`nContinue to Step 6 - Open DDU." } catch {}
        return
    }

    try {
        New-Item -Path $ux -Force | Out-Null
        $start = (Get-Date).ToUniversalTime()
        $end = $start.AddDays(7)
        $startText = $start.ToString("yyyy-MM-ddTHH:mm:ssZ")
        $endText = $end.ToString("yyyy-MM-ddTHH:mm:ssZ")

        $valueNames = @(
            "PauseUpdatesStartTime",
            "PauseUpdatesExpiryTime",
            "PauseQualityUpdatesStartTime",
            "PauseQualityUpdatesEndTime",
            "PauseFeatureUpdatesStartTime",
            "PauseFeatureUpdatesEndTime"
        )

        $previous = @{}
        foreach ($name in $valueNames) {
            $previous[$name] = Get-TaC9WUValue -Path $ux -Name $name
        }

        New-ItemProperty -Path $ux -Name "PauseUpdatesStartTime" -Value $startText -PropertyType String -Force | Out-Null
        New-ItemProperty -Path $ux -Name "PauseUpdatesExpiryTime" -Value $endText -PropertyType String -Force | Out-Null
        New-ItemProperty -Path $ux -Name "PauseQualityUpdatesStartTime" -Value $startText -PropertyType String -Force | Out-Null
        New-ItemProperty -Path $ux -Name "PauseQualityUpdatesEndTime" -Value $endText -PropertyType String -Force | Out-Null
        New-ItemProperty -Path $ux -Name "PauseFeatureUpdatesStartTime" -Value $startText -PropertyType String -Force | Out-Null
        New-ItemProperty -Path $ux -Name "PauseFeatureUpdatesEndTime" -Value $endText -PropertyType String -Force | Out-Null

        $state = [ordered]@{
            Version = 1
            Action = "Paused"
            CreatedUtc = $start.ToString("o")
            ExpiresUtc = $end.ToString("o")
            OwnsPause = $true
            PreviousValues = $previous
        }
        $state | ConvertTo-Json -Depth 6 | Set-Content -Path $statePath -Encoding UTF8 -Force

        Show-Info "TaC-_-9s Step 5" "Windows Update was paused for 7 days.`n`nThis helps stop Windows from replacing the NVIDIA driver during the cleanup/install process.`n`nContinue to Step 6 - Open DDU."
        try { $status.Text = "STEP 5 COMPLETE:`r`n`r`nWindows Update was paused for 7 days.`r`nThis helps keep Windows from replacing the NVIDIA driver during this guide.`r`n`r`nContinue to Step 6 - Open DDU." } catch {}
    } catch {
        Show-Warn "TaC-_-9s Step 5" "Windows Update could not be paused automatically.`n`nYou can still continue, but check Windows Update manually before using DDU.`n`nError: $($_.Exception.Message)"
        try { $status.Text = "STEP 5 ERROR:`r`n`r`nWindows Update could not be paused automatically.`r`nCheck Windows Update manually before using DDU.`r`nError: $($_.Exception.Message)" } catch {}
    }
}

function Invoke-TaC9Step10ResumeUpdatesSilent {
    $statePath = Get-TaC9UpdatePauseStatePath
    $ux = "HKLM:\SOFTWARE\Microsoft\WindowsUpdate\UX\Settings"

    if (-not (Test-Path $statePath)) {
        Show-Info "TaC-_-9s Step 10" "No temporary update pause from this app was found.`n`nNothing was changed.`n`nContinue to Step 11 - Apply NVIDIA Profile."
        try { $status.Text = "STEP 10 SKIPPED:`r`n`r`nNo temporary update pause from this app was found.`r`nNothing was changed.`r`n`r`nContinue to Step 11 - Apply NVIDIA Profile." } catch {}
        return
    }

    try {
        $state = Get-Content -Path $statePath -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
    } catch {
        Show-Warn "TaC-_-9s Step 10" "The app could not read the temporary update pause file.`n`nNothing was changed.`n`nYou can continue to Step 11 - Apply NVIDIA Profile."
        try { $status.Text = "STEP 10 SKIPPED:`r`n`r`nThe temporary update pause file could not be read.`r`nNothing was changed.`r`n`r`nContinue to Step 11 - Apply NVIDIA Profile." } catch {}
        return
    }

    if (-not [bool]$state.OwnsPause) {
        Show-Info "TaC-_-9s Step 10" "This app did not pause Windows Update in Step 5.`n`nNothing was changed.`n`nContinue to Step 11 - Apply NVIDIA Profile."
        try { Remove-Item $statePath -Force -ErrorAction SilentlyContinue } catch {}
        try { $status.Text = "STEP 10 SKIPPED:`r`n`r`nThis app did not pause Windows Update in Step 5.`r`nNothing was changed.`r`n`r`nContinue to Step 11 - Apply NVIDIA Profile." } catch {}
        return
    }

    try {
        $names = @(
            "PauseUpdatesStartTime",
            "PauseUpdatesExpiryTime",
            "PauseQualityUpdatesStartTime",
            "PauseQualityUpdatesEndTime",
            "PauseFeatureUpdatesStartTime",
            "PauseFeatureUpdatesEndTime"
        )
        foreach ($name in $names) {
            Remove-ItemProperty -Path $ux -Name $name -ErrorAction SilentlyContinue
        }

        # Do NOT touch wuauserv/UsoSvc startup types, Windows Update policy keys, WaaSMedic, Registry.pol, or custom OS update removals.
        try { Remove-Item $statePath -Force -ErrorAction SilentlyContinue } catch {}

        Show-Info "TaC-_-9s Step 10" "The temporary Windows Update pause was cleared.`n`nContinue to Step 11 - Apply NVIDIA Profile."
        try { $status.Text = "STEP 10 COMPLETE:`r`n`r`nThe temporary Windows Update pause was cleared.`r`n`r`nContinue to Step 11 - Apply NVIDIA Profile." } catch {}
    } catch {
        Show-Warn "TaC-_-9s Step 10" "The temporary Windows Update pause could not be cleared automatically.`n`nYou can continue to Step 11 - Apply NVIDIA Profile.`n`nError: $($_.Exception.Message)"
        try { $status.Text = "STEP 10 ERROR:`r`n`r`nThe temporary Windows Update pause could not be cleared automatically.`r`nYou can continue to Step 11 - Apply NVIDIA Profile.`r`nError: $($_.Exception.Message)" } catch {}
    }
}


function Open-UrlNormal {
    param([Parameter(Mandatory=$true)][string]$Url)

    # V65 Step 1 web opener:
    # - one click opens the NVIDIA driver page
    # - snaps the NVIDIA/browser window to the RIGHT side once
    # - keeps the GPU app usable on the left
    # - releases all TopMost/positioning behavior afterward
    try { Stop-TaC9WindowMoveTimers } catch {}
    try { Release-TaC9MainWindow } catch {}

    $opened = $false
    $snapStartTime = Get-Date

    # Use the Windows shell/default browser first. This is more reliable than explorer.exe on some PCs.
    try {
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName = $Url
        $psi.UseShellExecute = $true
        [System.Diagnostics.Process]::Start($psi) | Out-Null
        $opened = $true
    } catch {}

    if (-not $opened) {
        try {
            Microsoft.PowerShell.Management\Start-Process -FilePath "explorer.exe" -ArgumentList $Url -WindowStyle Normal | Out-Null
            $opened = $true
        } catch {}
    }

    if (-not $opened) {
        try {
            $cmdArgs = '/c start "" "' + $Url + '"'
            Microsoft.PowerShell.Management\Start-Process -FilePath "cmd.exe" -ArgumentList $cmdArgs -WindowStyle Hidden | Out-Null
            $opened = $true
        } catch {}
    }

    if ($opened) {
        # V75: Step 1 browser snaps to the right side once, then fully unlocks.
        # The timer stops after the first successful placement or after the retry limit.
        try {
            Schedule-MoveExternalWindowRight -ProcessObj $null -FilePath $Url -ProcessNames @("msedge","chrome","brave","firefox","opera","vivaldi","iexplore") -MaxAttempts 180 -NotBefore $snapStartTime
        } catch {}
        try { $script:TaC9MainWindowReleased = $true; Release-TaC9MainWindow } catch {}
    } else {
        Show-Warn "Open Failed" "Could not open:`n$Url`n`nOpen the browser manually and go to NVIDIA Drivers."
    }
}


function Open-Safe($path, [bool]$admin=$false, [bool]$SnapRightOnce=$false, [string[]]$SnapProcessNames=@()) {
    if (-not (Test-Path $path)) {
        Show-Warn "Missing File" "Could not find:`n$path"
        return
    }

    Open-ToolBehindApp -FilePath $path -Admin $admin -SnapRightOnce:$SnapRightOnce -SnapProcessNames $SnapProcessNames | Out-Null
}

function Load-ImageNoLock($path) {
    if (-not (Test-Path $path)) { return $null }
    try {
        $bytes = [System.IO.File]::ReadAllBytes($path)
        $ms = New-Object System.IO.MemoryStream(,$bytes)
        $img = [System.Drawing.Image]::FromStream($ms)
        return $img
    } catch {
        return $null
    }
}



function Get-SimpleDescription {
    param(
        [string]$Title,
        [int]$ImageIndex
    )

    if ([string]::IsNullOrWhiteSpace($Title)) { return "" }

    switch -Regex ($Title) {
        "Welcome" {
            return "START HERE:`r`n`r`nThis GPU app is a guided NVIDIA driver cleanup and configuration workflow. Use the buttons on the left in order from Step 1 through Step 12.`r`n`r`nRead the description box before each step. Some tools open outside TaC9; when they do, the app places them on the right side once, then unlocks them so you can move, resize, minimize, or close them normally.`r`n`r`nDo not skip ahead unless the user already completed the earlier step. The clean-driver setup depends on the NVIDIA download, NVCleanstall output folder, and DDU order being correct."
        }

        "Step\s*1\b" {
            switch ($ImageIndex) {
                0 { return "NVIDIA DRIVER PAGE:`r`n`r`nUse Manual Driver Search instead of automatic detection. Select the user's exact NVIDIA GPU family/model, Windows version, driver type, and language.`r`n`r`nFor most gaming builds choose Game Ready Driver. For creator/workstation users choose Studio Driver only if that is what they want.`r`n`r`nClick Find/Search after every field matches the user's hardware." }
                default { return "NVIDIA DRIVER DOWNLOAD:`r`n`r`nDownload the NVIDIA driver EXE, but do not run the normal NVIDIA installer yet.`r`n`r`nThe downloaded EXE is only the source file for NVCleanstall. NVCleanstall will rebuild it into a cleaner driver package with fewer background services and extras.`r`n`r`nAfter the download finishes, return to this app and continue to Step 2." }
            }
        }

        "Step\s*2\b" {
            return "CREATE CLEAN GPU WORK FOLDER:`r`n`r`nThis creates a fresh Desktop\TaC-_-9s Opti Folder\DEBLOAT GPU folder for the rebuilt driver package.`r`n`r`nIf an old DEBLOAT GPU folder exists, the app removes it first so old setup files do not mix with the new driver package.`r`n`r`nThis step only prepares the folder. Step 4 copies or opens the NVCleanstall output after it is built."
        }

        "Step\s*3\b|NVCleanstall" {
            switch ($ImageIndex) {
                0 { return "NVCLEANSTALL DRIVER FILE:`r`n`r`nNVCleanstall opens as administrator. Choose the option to use driver files on disk, then select the NVIDIA driver EXE downloaded in Step 1.`r`n`r`nDo not select a random extracted folder or an older driver. The file should match the user GPU and Windows version from Step 1." }
                1 { return "NVCLEANSTALL COMPONENTS:`r`n`r`nKeep only the core pieces the user needs: Display Driver, Microsoft Visual C++ Runtime, and PhysX.`r`n`r`nRemove NVIDIA App / GeForce Experience, overlay, telemetry, FrameView, Virtual Audio, and extra backend components unless the user specifically asked for one of them. Less driver bloat usually means fewer background tasks and fewer overlay conflicts." }
                2 { return "INSTALLATION TWEAKS - TOP SECTION:`r`n`r`nEnable clean install, installer telemetry/advertising removal, Ansel disable, and Show Expert Tweaks. Leave Disable Multiplane Overlay (MPO) unchecked, even if an older reference image shows it checked.`r`n`r`nThese options prepare the driver package for a clean gaming-focused install before DDU removes the old driver." }
                3 { return "INSTALLATION TWEAKS - BOTTOM SECTION:`r`n`r`nMatch the screenshot carefully. Disable driver telemetry, enable MSI mode, set interrupt priority to High, rebuild the driver signature, and use the Easy Anti-Cheat compatible options.`r`n`r`nDo not use options that conflict with anti-cheat unless the user understands the risk." }
                4 { return "NVCLEANSTALL FINISHED SCREEN:`r`n`r`nDo not click Install inside NVCleanstall. Click Show in Folder and leave that output folder open.`r`n`r`nThe folder contains the clean driver installer that Step 4 copies/prepares. Running Install too early skips the DDU cleanup order." }
                default { return "NVCLEANSTALL FINISHED SCREEN:`r`n`r`nDo not click Install here. Click Show in Folder, keep that folder open, then continue to Step 4." }
            }
        }

        "Step\s*4\b" {
            return "PREPARE DEBLOAT GPU FOLDER:`r`n`r`nThis step prepares Desktop\TaC-_-9s Opti Folder\DEBLOAT GPU with the clean NVCleanstall output.`r`n`r`nThe app tries to auto-copy the full output first. If auto-copy succeeds, continue to Step 5. If it cannot detect the output folder, manually copy every file and folder from the NVCleanstall output into Desktop\TaC-_-9s Opti Folder\DEBLOAT GPU.`r`n`r`nDo not run setup.exe yet. The old driver still needs to be cleaned with DDU first."
        }

        "Step\s*5\b" {
            return "PAUSE WINDOWS UPDATES:`r`n`r`nThis temporarily pauses Windows Update for 7 days so Windows is less likely to auto-install a display driver while DDU is cleaning the old one.`r`n`r`nIf updates are already paused, managed, or disabled, this step skips safely. Resume is handled later in Step 10."
        }

        "Step\s*6\b|DDU" {
            switch ($ImageIndex) {
                0 { return "DDU OPTIONS:`r`n`r`nDDU v18.1.5.7 opens for this step. Use the options shown in the screenshot before running the cleanup.`r`n`r`nOnly use DDU after the clean driver files are ready in Desktop\TaC-_-9s Opti Folder\DEBLOAT GPU and Windows Updates are paused. Running DDU first can leave the user without the prepared installer." }
                default { return "DDU CLEAN:`r`n`r`nSelect Device type: GPU, then Vendor: NVIDIA. Click Clean and do NOT restart.`r`n`r`nDo not click Clean and restart, Clean and shutdown, or Clean shader cache only. Wait until DDU fully finishes, then continue to Step 7 and install the clean driver." }
            }
        }

        "Step\s*7\b|Install Clean Driver|Run Clean Setup" {
            return "INSTALL CLEAN DRIVER:`r`n`r`nThis opens Desktop\TaC-_-9s Opti Folder\DEBLOAT GPU\setup.exe as administrator after DDU finishes.`r`n`r`nChoose Custom (Advanced), not Express. Install the cleaned NVIDIA driver package from NVCleanstall, wait for it to finish, then continue to Step 8.`r`n`r`nA screen flash or temporary low resolution during install is normal."
        }

        "Step\s*8\b|NVIDIA Control Panel From Microsoft Store|NVIDIA Control Panel" {
            return "NVIDIA CONTROL PANEL CHECK:`r`n`r`nThis checks for the NVIDIA Control Panel app. If it is already installed, TaC9 opens it so the user can click Agree and Continue if needed.`r`n`r`nIf it is missing, the app attempts a silent Microsoft Store/App Installer repair path, then opens NVIDIA Control Panel afterward."
        }

        "Step\s*9\b|Microsoft Store Installer" {
            return "MICROSOFT STORE INSTALLER:`r`n`r`nTaC9 checks for Microsoft Store first. If it is installed, Step 9 is skipped and the guide moves to Step 10.`r`n`r`nIf Store is missing, TaC9 asks before opening the included Microsoft-signed installer."
        }

        "Step\s*10\b|Resume Windows Updates" {
            return "RESUME WINDOWS UPDATES:`r`n`r`nThis clears the temporary Windows Update pause from Step 5 after the clean NVIDIA driver is installed.`r`n`r`nIf Step 5 skipped because the system was already managed, this step skips safely too. Continue to Step 11 after this."
        }

        "Step\s*11\b|NVIDIA Profile Inspector|Apply NVIDIA Profile" {
            return "ONE-CLICK NVIDIA PROFILE APPLY:`r`n`r`nClick Step 11 once. TaC9 automatically imports the approved 621.24.txt full-driver profile through NVAPI, saves the NVIDIA driver profile database, and confirms success.`r`n`r`nNo NPI window, file picker, Import menu, or Apply Changes click is required."
        }
        "Step\s*12\b|NVIDIA Control Panel" {
            switch ($ImageIndex) {
                0 { return "NVIDIA CONTROL PANEL - ADVANCED 3D SETTINGS:`r`n`r`nOpen Adjust image settings with preview.`r`n`r`nChange the selection from Let the 3D application decide to Use the advanced 3D image settings.`r`n`r`nClick Apply if NVIDIA Control Panel asks. This makes Manage 3D settings the active control page for the driver profile instead of leaving the simple preview mode in charge." }
                1 { return "NVIDIA CONTROL PANEL - PHYSX:`r`n`r`nOpen Configure Surround, PhysX and set PhysX processor to the actual NVIDIA GPU, not Auto-select.`r`n`r`nClick Apply if NVIDIA Control Panel asks." }
                2 { return "NVIDIA CONTROL PANEL - RESOLUTION:`r`n`r`nSelect the user's main monitor, then choose the native resolution from the PC section, not the Ultra HD, HD, SD section.`r`n`r`nThe Ultra HD section often does not show the monitor's highest refresh rate. Use the PC section so the max stable Hz appears, then set NVIDIA color settings to RGB, Full dynamic range, and the highest color depth available at that refresh rate." }
                3 { return "NVIDIA CONTROL PANEL - DESKTOP COLOR:`r`n`r`nAdjust color per monitor. Digital Vibrance around 70-80% is common for gaming visibility, but do not force a value if the user's monitor looks washed out, crushed, or oversaturated.`r`n`r`nClick Apply after the user approves the look." }
                default { return "NVIDIA CONTROL PANEL - SIZE/POSITION:`r`n`r`nSet Scaling mode to No scaling, Perform scaling on Display, and check Override the scaling mode set by games and programs.`r`n`r`nFinal step: reboot once if needed, then verify the resolution, refresh rate, and game settings after Windows comes back up." }
            }
        }

        default { return "" }
    }
}


function Get-NextStepText {
    param([string]$Title)

    if ([string]::IsNullOrWhiteSpace($Title)) {
        return "NEXT STEP: Use the left-side buttons in order."
    }

    switch -Regex ($Title) {
        "Welcome" { return "NEXT STEP: Go to Step 1 - NVIDIA Driver Page." }
        "Step\s*1\b" { return "NEXT STEP: Go to Step 2 - Create DEBLOAT GPU." }
        "Step\s*2\b" { return "NEXT STEP: Go to Step 3 - Open NVCleanstall." }
        "Step\s*3\b|NVCleanstall" { return "NEXT STEP: Go to Step 4 - Prepare GPU Folder." }
        "Step\s*4\b" { return "NEXT STEP: Go to Step 5 - Pause Updates." }
        "Step\s*5\b" { return "NEXT STEP: Go to Step 6 - Open DDU." }
        "Step\s*6\b|DDU" { return "NEXT STEP: Go to Step 7 - Run Clean Setup." }
        "Step\s*7\b|Install Clean Driver" { return "NEXT STEP: Go to Step 8 - NVIDIA Control Panel." }
        "Step\s*8\b|NVIDIA Control Panel From Microsoft Store|NVIDIA Control Panel" { return "NEXT STEP: If NVIDIA Control Panel opened/initialized, go to Step 10 - Resume Updates. If Store is missing/broken, use Step 9 first." }
        "Step\s*9\b|Microsoft Store Installer" { return "NEXT STEP: Go to Step 10 - Resume Updates." }
        "Step\s*10\b|Resume Windows Updates" { return "NEXT STEP: Go to Step 11 - Apply NVIDIA Profile." }
        "Step\s*11\b|NVIDIA Profile Inspector" { return "NEXT STEP: Go to Step 12 - NVIDIA CP." }
        "Step\s*12\b|NVIDIA Control Panel" { return "NEXT STEP: Workflow complete. Now reboot/restart once if needed, then verify game/driver settings." }
        default { return "NEXT STEP: Continue with the next left-side button in order." }
    }
}

function Set-StepView {
    param(
        [string]$Title,
        [string[]]$Images,
        [string[]]$Descriptions
    )

    $stepTitle.Text = $Title
    $script:CurrentStepTitle = $Title

    $script:StepImages = @()
    foreach ($img in $Images) {
        $p = Join-Path $ImagesFolder $img
        if (Test-Path $p) {
            $script:StepImages += $p
        }
    }

    $script:StepDescriptions = @()
    foreach ($d in $Descriptions) {
        $script:StepDescriptions += $d
    }

    if ($script:StepDescriptions.Count -eq 0) {
        $script:StepDescriptions += "No description was provided for this page."
    }

    $script:StepImageIndex = 0
    Show-CurrentStepImage
}

function Show-CurrentStepImage {
    if ($script:CurrentImageObject -ne $null) {
        try { $script:CurrentImageObject.Dispose() } catch {}
        $script:CurrentImageObject = $null
    }

    if ($script:StepImages.Count -gt 0) {
        $img = Load-ImageNoLock $script:StepImages[$script:StepImageIndex]
        if ($img -ne $null) {
            $script:CurrentImageObject = $img
            $pictureBox.Image = $script:CurrentImageObject
            $imageCounter.Text = ("Image {0} of {1}" -f ($script:StepImageIndex + 1), $script:StepImages.Count)
        } else {
            $pictureBox.Image = $null
            $imageCounter.Text = "Image failed to load"
        }
    } else {
        $pictureBox.Image = $null
        $imageCounter.Text = "No image for this step"
    }

    $descIndex = $script:StepImageIndex
    if ($descIndex -ge $script:StepDescriptions.Count) {
        $descIndex = $script:StepDescriptions.Count - 1
    }
    if ($descIndex -lt 0) { $descIndex = 0 }

    $baseDescription = $script:StepDescriptions[$descIndex]

    $simpleDescription = Get-SimpleDescription -Title $script:CurrentStepTitle -ImageIndex $script:StepImageIndex
    if (-not [string]::IsNullOrWhiteSpace($simpleDescription)) {
        $baseDescription = $simpleDescription
    }

    # If this step has multiple images, every image except the last one should tell
    # the user to click Next Image. The final image tells them the next main step.
    if ($script:StepImages.Count -gt 1 -and $script:StepImageIndex -lt ($script:StepImages.Count - 1)) {
        $nextStepLine = "NEXT IMAGE: Click Next Image to continue this same step."
    } else {
        $nextStepLine = Get-NextStepText $script:CurrentStepTitle
    }

    # Remove any older auto-added NEXT line from the base text, then append the current correct one.
    $baseDescription = ($baseDescription -replace "(?is)\r?\n\r?\nNEXT (STEP|IMAGE):.*$", "").TrimEnd()
    $baseDescription = $baseDescription + "`r`n`r`n" + $nextStepLine

    $status.Text = "DESCRIPTION FOR THIS IMAGE:`r`n`r`n" + $baseDescription
}

function Next-StepImage {
    if ($script:StepImages.Count -le 1) { return }
    $script:StepImageIndex++
    if ($script:StepImageIndex -ge $script:StepImages.Count) { $script:StepImageIndex = 0 }
    Show-CurrentStepImage
}

function Prev-StepImage {
    if ($script:StepImages.Count -le 1) { return }
    $script:StepImageIndex--
    if ($script:StepImageIndex -lt 0) { $script:StepImageIndex = $script:StepImages.Count - 1 }
    Show-CurrentStepImage
}

function Get-NvCleanChecklist {
    if (Test-Path $NvCleanstallSettings) {
        return ((Get-Content $NvCleanstallSettings) -join "`r`n")
    }

    # Built-in fallback so the NVClean Checklist button still works even if the text file is missing.
    return @"
TaC-_-9s NVCleanstall Settings Checklist

COMPONENTS TO KEEP:
- Display Driver
- Microsoft Visual C++ Runtime
- PhysX

COMPONENTS TO REMOVE / LEAVE UNCHECKED:
- NVIDIA App / GeForce Experience
- ShadowPlay / Overlay components
- Telemetry
- FrameView / Virtual Audio / extra backend components
- HD Audio if user does not use GPU HDMI/DP audio
- USB-C driver unless needed

INSTALLATION TWEAKS:
- Disable Installer Telemetry and Advertising
- Perform Clean Installation
- Leave Disable Multiplane Overlay (MPO) unchecked
- Disable Ansel
- Show Expert Tweaks
- Disable Driver Telemetry
- Disable NVIDIA HD Audio sleep timer
- Enable Message Signaled Interrupts
- Interrupt Policy: Default
- Interrupt Priority: High
- Rebuild digital signature
- Use Easy Anti-Cheat compatible method
- Automatically accept driver unsigned warning

FINISH SCREEN:
- Do NOT click Install in NVCleanstall.
- Click Show in Folder.
- Copy the full output folder contents to Desktop\TaC-_-9s Opti Folder\DEBLOAT GPU.
"@.Trim()
}

function Create-DebloatFolder {
    Set-StepView "Step 2 - Create DEBLOAT GPU Folder" @(
        "08_NVCleanstall_Built_Driver_Folder.png"
    ) @(
        "WHAT TO DO ON THIS PAGE:`r`n`r`n1. The app creates a fresh Desktop\TaC-_-9s Opti Folder\DEBLOAT GPU folder automatically.`r`n2. If an old Desktop\TaC-_-9s Opti Folder\DEBLOAT GPU folder already exists, this step deletes it first so the new driver package starts clean.`r`n3. This step does NOT open the folder anymore.`r`n4. Leave the workflow here and continue to NVCleanstall.`r`n5. Later, Step 4 - Prepare GPU Folder will open the folder when it is time to verify/copy files.`r`n`r`nFolder path:`r`n$DebloatGpuFolder`r`n`r`nDo not copy only setup.exe later. The NVIDIA installer needs the full NVCleanstall output with folders like Display.Driver, NVI2, PhysX, MSVCRT, and setup files."
    )

    try {
        if (Test-Path -LiteralPath $DebloatGpuFolder) {
            Remove-Item -LiteralPath $DebloatGpuFolder -Recurse -Force -ErrorAction Stop
            Start-Sleep -Milliseconds 200
        }
        New-Item -ItemType Directory -Path $DebloatGpuFolder -Force -ErrorAction Stop | Out-Null
        Show-Info "GPU Debloat Folder Created" "GPU Debloat folder was created successfully:`n$DebloatGpuFolder`n`nIf an older DEBLOAT GPU folder existed, it was replaced with a fresh folder.`n`nNext: Step 3 - Open NVCleanstall."
    } catch {
        Show-Warn "DEBLOAT GPU Folder Error" "Could not recreate:`n$DebloatGpuFolder`n`n$($_.Exception.Message)`n`nClose any windows or files using the folder, then click Create DEBLOAT GPU again."
    }
}


function Test-TaC9CleanDriverFolderCandidate {
    param([string]$Folder)
    try {
        if ([string]::IsNullOrWhiteSpace($Folder)) { return $false }
        if (-not (Test-Path -LiteralPath $Folder -PathType Container)) { return $false }
        $destFull = [System.IO.Path]::GetFullPath($DebloatGpuFolder).TrimEnd('\')
        $folderFull = [System.IO.Path]::GetFullPath($Folder).TrimEnd('\')
        if ($folderFull -ieq $destFull) { return $false }

        $requiredFiles = @(
            "setup.exe",
            "setup.cfg",
            "setup.nv",
            "NVCleanstall.ini"
        )
        foreach ($file in $requiredFiles) {
            if (-not (Test-Path -LiteralPath (Join-Path $Folder $file) -PathType Leaf)) { return $false }
        }

        if (-not (Test-Path -LiteralPath (Join-Path $Folder "Display.Driver") -PathType Container)) { return $false }
        return $true
    } catch {
        return $false
    }
}

function Find-TaC9LatestNVCleanstallOutputFolder {
    # First check currently open Explorer windows. This catches the NVCleanstall "Show in Folder" window instantly.
    try {
        $shell = New-Object -ComObject Shell.Application
        foreach ($win in @($shell.Windows())) {
            try {
                $path = $win.Document.Folder.Self.Path
                if (Test-TaC9CleanDriverFolderCandidate -Folder $path) { return $path }
            } catch {}
        }
    } catch {}

    # Finds the most recent NVCleanstall built-driver output on the current user PC.
    # Bounded to common folders so Step 4 does not freeze while scanning the whole drive.
    $roots = New-Object System.Collections.Generic.List[string]

    foreach ($r in @(
        $env:TEMP,
        (Join-Path $env:LOCALAPPDATA "Temp"),
        (Join-Path $env:LOCALAPPDATA "NVCleanstall"),
        (Join-Path $env:APPDATA "NVCleanstall"),
        (Join-Path $env:USERPROFILE "Downloads"),
        (Join-Path $env:USERPROFILE "Desktop")
    )) {
        try {
            if (-not [string]::IsNullOrWhiteSpace($r) -and (Test-Path -LiteralPath $r -PathType Container) -and -not $roots.Contains($r)) {
                [void]$roots.Add($r)
            }
        } catch {}
    }

    $candidates = New-Object System.Collections.Generic.List[object]
    $cutoff = (Get-Date).AddDays(-14)

    foreach ($root in $roots) {
        try {
            Get-ChildItem -LiteralPath $root -Recurse -Force -Filter "NVCleanstall.ini" -ErrorAction SilentlyContinue |
                Where-Object { $_.LastWriteTime -ge $cutoff } |
                ForEach-Object {
                    try {
                        $folder = $_.DirectoryName
                        if (Test-TaC9CleanDriverFolderCandidate -Folder $folder) {
                            [void]$candidates.Add([pscustomobject]@{
                                Folder = $folder
                                LastWriteTime = $_.LastWriteTime
                            })
                        }
                    } catch {}
                }
        } catch {}
    }

    if ($candidates.Count -gt 0) {
        return ($candidates | Sort-Object LastWriteTime -Descending | Select-Object -First 1).Folder
    }

    return $null
}

function Copy-TaC9NVCleanstallOutputToGpuFolder {
    param([string]$SourceFolder)
    try {
        if (-not (Test-TaC9CleanDriverFolderCandidate -Folder $SourceFolder)) {
            return [pscustomobject]@{ Success = $false; Message = "NVCleanstall output folder was not valid."; Source = $SourceFolder }
        }

        if (-not (Test-Path -LiteralPath $DebloatGpuFolder -PathType Container)) {
            New-Item -ItemType Directory -Path $DebloatGpuFolder -Force | Out-Null
        }

        # Copy every file/folder from the NVCleanstall output. Do not copy only setup.exe.
        Get-ChildItem -LiteralPath $SourceFolder -Force -ErrorAction Stop |
            Copy-Item -Destination $DebloatGpuFolder -Recurse -Force -ErrorAction Stop

        return [pscustomobject]@{ Success = $true; Message = "Copied full NVCleanstall output to Desktop\TaC-_-9s Opti Folder\DEBLOAT GPU."; Source = $SourceFolder }
    } catch {
        return [pscustomobject]@{ Success = $false; Message = $_.Exception.Message; Source = $SourceFolder }
    }
}

function Open-GPUFolderStep {
    Set-StepView "Step 4 - Prepare GPU Folder" @(
        "08_NVCleanstall_Built_Driver_Folder.png"
    ) @(
        "WHAT THIS STEP DOES:`r`n`r`n1. This step prepares Desktop\TaC-_-9s Opti Folder\DEBLOAT GPU without opening the folder on the Desktop.`r`n2. The app searches common NVCleanstall output locations and any Show in Folder window that NVCleanstall opened.`r`n3. If the finished NVCleanstall output is found, the app auto-copies ALL files and folders into Desktop\TaC-_-9s Opti Folder\DEBLOAT GPU.`r`n4. The full driver package is required, not just setup.exe.`r`n5. After the popup confirms the files copied, continue to Step 5 - Pause Updates.`r`n6. If auto-copy cannot find the output, use NVCleanstall Show in Folder and manually copy everything into Desktop\TaC-_-9s Opti Folder\DEBLOAT GPU.`r`n`r`nThis step no longer opens File Explorer automatically."
    )

    if (-not (Test-Path -LiteralPath $DebloatGpuFolder -PathType Container)) {
        New-Item -ItemType Directory -Path $DebloatGpuFolder -Force | Out-Null
    }

    $foundOutput = Find-TaC9LatestNVCleanstallOutputFolder
    if ($foundOutput) {
        $copyResult = Copy-TaC9NVCleanstallOutputToGpuFolder -SourceFolder $foundOutput
        if ($copyResult.Success) {
            Show-Info "GPU Folder Prepared" "The full NVCleanstall output was copied into:`n$DebloatGpuFolder`n`nSource detected:`n$foundOutput`n`nNo folder was opened. Continue to Step 5 - Pause Updates."
            try {
                $status.Text = "STEP 4 COMPLETE:`r`n`r`nThe clean NVCleanstall driver files were copied into Desktop\TaC-_-9s Opti Folder\DEBLOAT GPU.`r`nNo File Explorer window was opened.`r`nContinue to Step 5 - Pause Updates."
            } catch {}
        } else {
            Show-Warn "NVCleanstall Auto-Copy Failed" "The app found a possible NVCleanstall folder, but could not copy it automatically.`n`nSource:`n$foundOutput`n`nError:`n$($copyResult.Message)`n`nUse Show in Folder inside NVCleanstall, then manually copy ALL files and folders into:`n$DebloatGpuFolder`n`nDo not copy only setup.exe."
        }
    } else {
        Show-Warn "NVCleanstall Output Not Found" "The app could not auto-detect the finished NVCleanstall output folder.`n`nUse Show in Folder inside NVCleanstall, then manually copy ALL files and folders into:`n$DebloatGpuFolder`n`nDo not copy only setup.exe.`n`nThis step does not open File Explorer automatically."
    }

    try { $script:TaC9MainWindowReleased = $true; Release-TaC9MainWindow } catch {}
}

function Show-NVCleanstallChecklistInApp {
    $fullChecklist = Get-NvCleanChecklist

    Set-StepView "Step 3 - NVCleanstall Settings" @(
        "03_NVCleanstall_Driver_Selection.png",
        "04_NVCleanstall_Component_Selection.png",
        "05_NVCleanstall_Installation_Tweaks_Top.png",
        "06_NVCleanstall_Installation_Tweaks_Bottom.png",
        "07_NVCleanstall_Finished_Show_In_Folder.png"
    ) @(
        "PAGE 1 - DRIVER SELECTION:`r`n`r`n1. Choose Use driver files on disk.`r`n2. Click Browse / Select and pick the NVIDIA driver EXE you downloaded from NVIDIA.`r`n3. Make sure you are using the correct driver for the user's exact GPU and Windows version.`r`n4. Continue to the component screen after the driver is loaded.`r`n`r`nThis step is where NVCleanstall reads the NVIDIA installer before you remove extra components.",
        "PAGE 2 - COMPONENT SELECTION:`r`n`r`nKEEP CHECKED:`r`n- Display Driver`r`n- Microsoft Visual C++ Runtime`r`n- PhysX`r`n`r`nLEAVE UNCHECKED / REMOVE:`r`n- NVIDIA App / GeForce Experience type components`r`n- ShadowPlay / overlay components`r`n- Telemetry`r`n- HD Audio if the user does not use GPU HDMI/DP audio`r`n- USB-C driver unless needed`r`n- FrameView / Virtual Audio / extra backend components`r`n`r`nGoal: keep the driver functional while removing bloat.",
        "PAGE 3 - INSTALLATION TWEAKS TOP:`r`n`r`nUse the options below; older reference images may show MPO checked.`r`n`r`nRecommended here:`r`n1. Disable Installer Telemetry and Advertising.`r`n2. Perform a Clean Installation.`r`n3. Leave Disable Multiplane Overlay (MPO) unchecked.`r`n4. Disable Ansel.`r`n5. Show Expert Tweaks so the extra settings appear.`r`n`r`nConfirm Disable Multiplane Overlay (MPO) is unchecked before continuing.",
        "PAGE 4 - INSTALLATION TWEAKS BOTTOM:`r`n`r`nRecommended here:`r`n1. Disable Driver Telemetry.`r`n2. Disable NVIDIA HD Audio device sleep timer.`r`n3. Enable Message Signaled Interrupts.`r`n4. Set Interrupt Policy to Default.`r`n5. Set Interrupt Priority to High.`r`n6. Rebuild digital signature.`r`n7. Use the Easy Anti-Cheat compatible method.`r`n8. Automatically accept the driver unsigned warning.`r`n`r`nLeave Disable HDCP unchecked unless the user specifically needs HDCP disabled.",
        "PAGE 5 - FINISHED SCREEN:`r`n`r`nIMPORTANT:`r`n1. Do NOT click Install in NVCleanstall for this guide.`r`n2. Click Show in Folder.`r`n3. Leave the folder that opens on screen.`r`n4. Go to the next main step: Step 4 - Prepare GPU Folder.`r`n`r`nIn Step 4 the app tries to auto-copy the full output into Desktop\TaC-_-9s Opti Folder\DEBLOAT GPU. If auto-copy cannot find it, manually copy all files and folders from the Show in Folder window."
    )
}

function Open-NVCleanstallChecklistFile {
    try {
        if (-not (Test-Path $NvCleanstallSettings)) {
            $parent = Split-Path -Parent $NvCleanstallSettings
            if (-not (Test-Path -LiteralPath $parent)) { New-Item -ItemType Directory -Path $parent -Force | Out-Null }
            Get-NvCleanChecklist | Set-Content -LiteralPath $NvCleanstallSettings -Encoding UTF8
        }
        if (Test-Path $NvCleanstallSettings) {
            Start-Process notepad.exe $NvCleanstallSettings
        } else {
            Show-Warn "Missing Checklist" "Could not find or create:`n$NvCleanstallSettings"
        }
    } catch {
        Show-Warn "Checklist Error" "Could not open/create the NVCleanstall checklist:`n$($_.Exception.Message)"
    }
}

function Open-NVCleanstallWithSettings {
    Show-NVCleanstallChecklistInApp
    Open-Safe $NvCleanstall $true $true @("NVCleanstall")
}


function Test-CleanDriverFolderReady {
    $missing = New-Object System.Collections.Generic.List[string]

    $requiredFiles = @(
        "setup.exe",
        "setup.cfg",
        "setup.nv",
        "NVCleanstall.ini"
    )

    $requiredFolders = @(
        "Display.Driver",
        "NVI2"
    )

    foreach ($file in $requiredFiles) {
        $p = Join-Path $DebloatGpuFolder $file
        if (-not (Test-Path $p)) {
            $missing.Add($file)
        }
    }

    foreach ($folder in $requiredFolders) {
        $p = Join-Path $DebloatGpuFolder $folder
        if (-not (Test-Path $p)) {
            $missing.Add($folder)
        }
    }

    if ($missing.Count -gt 0) {
        $msg = "The clean driver folder is missing required NVCleanstall files.`n`n"
        $msg += "Missing:`n"
        foreach ($m in $missing) { $msg += "- $m`n" }
        $msg += "`nThis usually means only setup.exe was copied, or the wrong folder was copied.`n`n"
        $msg += "Fix:`n"
        $msg += "1. Go back to NVCleanstall.`n"
        $msg += "2. On the Finished screen, click Show in Folder.`n"
        $msg += "3. Select EVERYTHING in that folder.`n"
        $msg += "4. Copy ALL files and folders into:`n$DebloatGpuFolder`n`n"
        $msg += "The folder must include NVCleanstall.ini, setup.cfg, setup.nv, setup.exe, Display.Driver, NVI2, and other folders."

        Show-Warn "Clean Driver Folder Not Ready" $msg
        Open-ToolBehindApp -FilePath "explorer.exe" -ArgumentList "`"$DebloatGpuFolder`"" | Out-Null
        return $false
    }

    return $true
}

function Install-CleanDriver {
    Set-StepView "Step 7 - Install Clean Driver" @(
        "12_NVIDIA_Installer_Custom_Install.png"
    ) @(
        "WHAT TO DO ON THIS PAGE:`r`n`r`n1. Only do this after DDU finishes.`r`n2. The folder Desktop\TaC-_-9s Opti Folder\DEBLOAT GPU must contain the FULL NVCleanstall output, not just setup.exe.`r`n3. Required files include:`r`n   - setup.exe`r`n   - setup.cfg`r`n   - setup.nv`r`n   - NVCleanstall.ini`r`n   - Display.Driver folder`r`n   - NVI2 folder`r`n4. Run setup.exe as administrator.`r`n5. In the NVIDIA installer, choose Custom (Advanced).`r`n6. Do NOT choose Express.`r`n7. Install and continue.`r`n`r`nIf you see 'NVCleanstall settings file not found' even though NVCleanstall.ini is present, the installer was likely launched without Desktop\TaC-_-9s Opti Folder\DEBLOAT GPU as its working folder. This updated app launches setup.exe with Desktop\TaC-_-9s Opti Folder\DEBLOAT GPU as the working directory."
    )

    if (-not (Test-Path $DebloatGpuFolder)) {
        New-Item -ItemType Directory -Path $DebloatGpuFolder -Force | Out-Null
    }

    if (-not (Test-Path $CleanDriverSetup)) {
        Show-Warn "setup.exe Missing" "setup.exe was not found in:`n$DebloatGpuFolder`n`nIn NVCleanstall, click Show in Folder, then drag/copy ALL files and folders into Desktop\TaC-_-9s Opti Folder\DEBLOAT GPU."
        Open-ToolBehindApp -FilePath "explorer.exe" -ArgumentList "`"$DebloatGpuFolder`"" | Out-Null
        return
    }

    if (-not (Test-CleanDriverFolderReady)) {
        return
    }

    Show-Warn "NVIDIA Installer" "The clean driver folder looks ready.`n`nNVIDIA Installer will open now.`n`nChoose Custom (Advanced), not Express."
    Open-ToolBehindApp -FilePath $CleanDriverSetup -WorkingDirectory $DebloatGpuFolder -Admin $true -SnapRightOnce $true -SnapProcessNames @("setup") -SnapMaxAttempts 50 | Out-Null
}


function Open-DDU {
    Set-StepView "Step 6 - DDU v18.1.5.7 Clean" @(
        "10_DDU_Options_Settings.png",
        "11_DDU_Main_Clean_Do_Not_Restart.png"
    ) @(
        "PAGE 1 - DDU OPTIONS:`r`n`r`nBefore using this page, confirm:`r`n1. Desktop\TaC-_-9s Opti Folder\DEBLOAT GPU already contains the cleaned NVCleanstall driver files.`r`n2. Windows Updates are paused for 1 week.`r`n`r`nOn this DDU options page:`r`n- Use the cleanup options shown in the screenshot.`r`n- Keep NVIDIA cleanup options checked.`r`n- Keep the option enabled that prevents Windows Update from downloading drivers while Windows searches for a driver.`r`n`r`nAfter options match, go to the DDU main screen.",
        "PAGE 2 - DDU MAIN SCREEN:`r`n`r`n1. Set Device type to GPU.`r`n2. Set Vendor to NVIDIA.`r`n3. Click Clean and do NOT restart.`r`n4. Do NOT click Clean and restart.`r`n5. Do NOT click Clean and shutdown.`r`n6. Do NOT click Clean Shader Cache Only.`r`n`r`nAfter DDU finishes, go to Desktop\TaC-_-9s Opti Folder\DEBLOAT GPU and run setup.exe."
    )

    Show-Warn "DDU v18.1.5.7 Warning" "Only run DDU AFTER:`n`n1. Clean NVCleanstall files are copied into Desktop\TaC-_-9s Opti Folder\DEBLOAT GPU`n2. Windows Updates are paused for 1 week`n`nInside DDU choose GPU / NVIDIA, then Clean and do NOT restart."
    Open-Safe $DduExe $true $true @("Display Driver Uninstaller","DDU")
}


function Test-TaC9NpiCleanupName {
    param([string]$Name, [bool]$IsDirectory)

    if ([string]::IsNullOrWhiteSpace($Name)) { return $false }
    if ($Name -match '(?i)^(TaC-_-9s[ _-]*)?NVIDIA[ _-]*Profile[ _-]*Inspector(?:[ _.-].*)?$') { return $true }
    if ($Name -match '(?i)^nvidiaprofileinspector(?:[ _.-].*)?$') { return $true }
    if (-not $IsDirectory -and $Name -match '(?i)^610\.74\.(txt|nip)$') { return $true }
    return $false
}

function Stop-TaC9NpiInstances {
    $stopped = 0
    try {
        Get-Process -ErrorAction SilentlyContinue | Where-Object {
            $processName = [string]$_.ProcessName
            $windowTitle = [string]$_.MainWindowTitle
            $processPath = ''
            try { $processPath = [string]$_.Path } catch {}
            ($processName -ieq 'nvidiaProfileInspector') -or
            ($windowTitle -like '*NVIDIA Profile Inspector*') -or
            ((Split-Path -Leaf $processPath) -ieq 'nvidiaProfileInspector.exe')
        } | ForEach-Object {
            try {
                Stop-Process -Id $_.Id -Force -ErrorAction Stop
                $stopped++
            } catch {}
        }
    } catch {}
    if ($stopped -gt 0) { Start-Sleep -Milliseconds 350 }
    return $stopped
}

function Remove-TaC9NpiOldCopies {
    # Step 11 closes old NPI instances, removes targeted stale copies, then recreates one current Desktop copy.
    [void](Stop-TaC9NpiInstances)

    $excludedRoots = @(
        $ScriptRoot,
        (Split-Path -Parent $ScriptRoot),
        (Split-Path -Parent (Split-Path -Parent $ScriptRoot)),
        (Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'TaC9')
    ) | ForEach-Object {
        try { (Resolve-Path -LiteralPath $_ -ErrorAction Stop).Path.TrimEnd('\') } catch { $null }
    } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | Select-Object -Unique

    function Test-TaC9NpiExcludedPath {
        param([string]$Path)
        foreach ($excluded in $excludedRoots) {
            if ($Path.Equals($excluded, [StringComparison]::OrdinalIgnoreCase) -or
                $Path.StartsWith($excluded + '\', [StringComparison]::OrdinalIgnoreCase)) {
                return $true
            }
        }
        return $false
    }

    function Remove-TaC9NpiCandidate {
        param($Item)
        try {
            $fullPath = [IO.Path]::GetFullPath([string]$Item.FullName).TrimEnd('\')
            if (Test-TaC9NpiExcludedPath $fullPath) { return }
            if (-not (Test-TaC9NpiCleanupName -Name ([string]$Item.Name) -IsDirectory ([bool]$Item.PSIsContainer))) { return }
            Remove-Item -LiteralPath $fullPath -Recurse -Force -ErrorAction SilentlyContinue
        } catch {}
    }

    $userProfile = [Environment]::GetFolderPath('UserProfile')
    $publicProfile = $env:PUBLIC
    $scanSpecs = @(
        [pscustomobject]@{ Path = $Desktop; MaxDepth = 3 },
        [pscustomobject]@{ Path = (Join-Path $userProfile 'Downloads'); MaxDepth = 3 },
        [pscustomobject]@{ Path = ([Environment]::GetFolderPath('MyDocuments')); MaxDepth = 3 },
        [pscustomobject]@{ Path = $userProfile; MaxDepth = 1 },
        [pscustomobject]@{ Path = (Join-Path $publicProfile 'Desktop'); MaxDepth = 2 },
        [pscustomobject]@{ Path = (Join-Path $publicProfile 'Documents'); MaxDepth = 2 },
        [pscustomobject]@{ Path = (Join-Path $env:ProgramData 'TaC9'); MaxDepth = 2 }
    )

    $seen = New-Object 'Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    foreach ($spec in $scanSpecs) {
        $root = [string]$spec.Path
        if ([string]::IsNullOrWhiteSpace($root) -or -not (Test-Path -LiteralPath $root -PathType Container)) { continue }
        try { $root = [IO.Path]::GetFullPath($root).TrimEnd('\') } catch { continue }
        if (Test-TaC9NpiExcludedPath $root) { continue }
        if (-not $seen.Add($root)) { continue }

        $queue = New-Object 'Collections.Generic.Queue[object]'
        $queue.Enqueue([pscustomobject]@{ Path = $root; Depth = 0 })
        while ($queue.Count -gt 0) {
            $current = $queue.Dequeue()
            Get-ChildItem -LiteralPath $current.Path -Force -ErrorAction SilentlyContinue | ForEach-Object {
                $itemPath = [string]$_.FullName
                if (Test-TaC9NpiExcludedPath $itemPath) { return }
                if (Test-TaC9NpiCleanupName -Name ([string]$_.Name) -IsDirectory ([bool]$_.PSIsContainer)) {
                    Remove-TaC9NpiCandidate $_
                    return
                }
                if ($_.PSIsContainer -and [int]$current.Depth -lt [int]$spec.MaxDepth) {
                    $queue.Enqueue([pscustomobject]@{ Path = $itemPath; Depth = ([int]$current.Depth + 1) })
                }
            }
        }
    }

    # Also remove specifically named copies placed directly at a drive root.
    try {
        Get-PSDrive -PSProvider FileSystem | ForEach-Object {
            Get-ChildItem -LiteralPath $_.Root -Force -ErrorAction SilentlyContinue | ForEach-Object {
                if (Test-TaC9NpiCleanupName -Name ([string]$_.Name) -IsDirectory ([bool]$_.PSIsContainer)) {
                    Remove-TaC9NpiCandidate $_
                }
            }
        }
    } catch {}
}

function Get-TaC9NpiExecutableVersion {
    param([string]$Path)
    try {
        if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return [version]'0.0.0.0' }
        $raw = [Diagnostics.FileVersionInfo]::GetVersionInfo($Path).ProductVersion
        $match = [regex]::Match([string]$raw, '\d+(?:\.\d+){1,3}')
        if ($match.Success) { return [version]$match.Value }
    } catch {}
    return [version]'0.0.0.0'
}

function Get-TaC9LatestNpiSourceFolder {
    param([string]$BundledFolder,[string]$UpdatedFolder = '')

    $bundledExe = Join-Path $BundledFolder 'nvidiaProfileInspector.exe'
    $bundledVersion = Get-TaC9NpiExecutableVersion $bundledExe
    if ($bundledVersion -eq [version]'0.0.0.0') {
        throw "The bundled NVIDIA Profile Inspector executable is missing or has no valid version: $bundledExe"
    }

    if ([string]::IsNullOrWhiteSpace($UpdatedFolder)) {
        $UpdatedFolder = Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'TaC9\Tools\npi\Current'
    }
    try {
        $updatedExe = Join-Path $UpdatedFolder 'nvidiaProfileInspector.exe'
        $updatedVersion = Get-TaC9NpiExecutableVersion $updatedExe
        if ($updatedVersion -gt $bundledVersion) {
            return [pscustomobject]@{
                Folder = $UpdatedFolder
                Exe = $updatedExe
                Version = $updatedVersion
                Source = 'Verified TaC9 Update'
                Message = "Using verified NVIDIA Profile Inspector $updatedVersion from the TaC9 tool updater."
            }
        }
    } catch {}

    return [pscustomobject]@{
        Folder = $BundledFolder
        Exe = $bundledExe
        Version = $bundledVersion
        Source = 'Bundled Fallback'
        Message = "Using bundled NVIDIA Profile Inspector $bundledVersion because it is current or newer than the persistent copy."
    }
}

function Copy-TaC9NpiPackageToDesktop {
    param([string]$UpdatedFolderOverride = '',[switch]$SkipBroadCleanup)
    try {
        $bundledNpiFolder = Join-Path $ScriptRoot 'Included Files\NVIDIA Profile Inspector'
        $bundledExe = Join-Path $bundledNpiFolder 'nvidiaProfileInspector.exe'
        # Every apply route uses the profile supplied with this Suite build.
        # A separately updated Inspector engine must not bring an old TXT back.
        $profileSource = Join-Path $bundledNpiFolder '621.24.txt'
        if (-not (Test-Path -LiteralPath $profileSource -PathType Leaf)) { throw 'The bundled 621.24.txt NVIDIA profile is missing.' }
        [void](Stop-TaC9NpiInstances)
        $srcInfo = Get-TaC9LatestNpiSourceFolder -BundledFolder $bundledNpiFolder -UpdatedFolder $UpdatedFolderOverride
        $srcNpiFolder = [IO.Path]::GetFullPath([string]$srcInfo.Folder).TrimEnd('\')
        $srcExe = [string]$srcInfo.Exe
        $srcVersion = Get-TaC9NpiExecutableVersion $srcExe
        $bundledVersion = Get-TaC9NpiExecutableVersion $bundledExe
        if ($srcVersion -lt $bundledVersion) { throw "Refusing NVIDIA Profile Inspector $srcVersion because the bundled engine is $bundledVersion." }
        $srcHash = (Get-FileHash -LiteralPath $srcExe -Algorithm SHA256 -ErrorAction Stop).Hash
        $profileHash = (Get-FileHash -LiteralPath $profileSource -Algorithm SHA256 -ErrorAction Stop).Hash
        $desktopRoot = [IO.Path]::GetFullPath($NpiDesktopFolder).TrimEnd('\')
        [void](New-Item -ItemType Directory -Path $desktopRoot -Force)
        # Refresh only tool files. Do not delete the user's folder or other exports.
        foreach ($file in Get-ChildItem -LiteralPath $srcNpiFolder -Recurse -File -ErrorAction Stop) {
            if ($file.Extension -ieq '.nip' -or ($file.Extension -ieq '.txt' -and $file.Name -ine 'LICENSE.txt')) { continue }
            $relative = $file.FullName.Substring($srcNpiFolder.Length + 1)
            $destination = [IO.Path]::GetFullPath((Join-Path $desktopRoot $relative))
            if (-not $destination.StartsWith($desktopRoot + '\',[StringComparison]::OrdinalIgnoreCase)) { throw 'Unexpected NVIDIA tool destination.' }
            [void](New-Item -ItemType Directory -Path (Split-Path $destination -Parent) -Force)
            if ($file.FullName -ine $destination) { Copy-Item -LiteralPath $file.FullName -Destination $destination -Force -ErrorAction Stop }
        }
        $profileDestination = Join-Path $desktopRoot '621.24.txt'
        if ([IO.Path]::GetFullPath($profileSource) -ine $profileDestination) { Copy-Item -LiteralPath $profileSource -Destination $profileDestination -Force -ErrorAction Stop }
        $desktopExe = Join-Path $desktopRoot 'nvidiaProfileInspector.exe'
        $desktopVersion = Get-TaC9NpiExecutableVersion $desktopExe
        $desktopHash = (Get-FileHash -LiteralPath $desktopExe -Algorithm SHA256 -ErrorAction Stop).Hash
        if ($desktopVersion -ne $srcVersion -or $desktopHash -ne $srcHash) { throw 'NVIDIA Profile Inspector copy verification failed.' }
        if ((Get-FileHash -LiteralPath $profileDestination -Algorithm SHA256 -ErrorAction Stop).Hash -ne $profileHash) { throw 'NVIDIA profile copy verification failed.' }
        # Retire only byte-identical Suite exports after the replacement verifies.
        # Other user exports, including modified files with these names, stay intact.
        $retiredProfiles = @{
            '621.14.txt' = '6C36D24C7395F6BE12AB37F4DB103CE2540189625F68E9264A939175CB2CBE9D'
            '620.21.txt' = '0A4D1558A5EDC7736D895AFC902BD666CBBD36617CCB139FB6D7F122C12CE8C8'
            '617.21.txt' = 'F1AE0B7B1DAF8744AA3E8A37B304B43A6DEB9F80F5533310FB7E6782A3F5E0FC'
            '617.42.txt' = '58B8859112FBA87B5923133B19F9A707D3C0E5C3649CA0387662D76BADF97D97'
            '617.14_.txt' = 'A104E72E6D21AE7EC5391AAEDB4868471B1510B29C6E6CBC9D37FC5E369F8F3E'
            '616.56.txt' = '30FEED3F1E10A1EE4723DC826A545F7B9177D4193143825E87E1D36DEE9A89B6'
            'best.txt' = '5F719CE4B7CF25718952E4360BD7CA7C89AC662F2B8F566C4BF8B99A292D7EFB'
        }
        foreach ($entry in $retiredProfiles.GetEnumerator()) {
            $retired = Join-Path $desktopRoot $entry.Key
            if ((Test-Path -LiteralPath $retired -PathType Leaf) -and (Get-FileHash -LiteralPath $retired).Hash -eq $entry.Value) {
                Remove-Item -LiteralPath $retired -Force -ErrorAction Stop
            }
        }
        @('TaC9 NVIDIA Profile Inspector', '', 'Suite profile: 621.24.txt', ('SHA-256: ' + $profileHash), '', 'Use Apply NVIDIA Profile Inspector in GPU Studio to apply this profile.', 'Opening Inspector by itself lets you review or edit the saved driver settings.') | Set-Content -LiteralPath (Join-Path $desktopRoot 'READ_ME_IMPORT_PROFILE.txt') -Encoding UTF8
        return [pscustomobject]@{Success=$true;Message='Copied and verified NVIDIA Profile Inspector and 621.24.txt.';Folder=$desktopRoot;Exe=$desktopExe;Profile=$profileDestination;Source=$srcInfo.Source;Version=$desktopVersion;Sha256=$desktopHash}
    } catch {
        return [pscustomobject]@{Success=$false;Message=$_.Exception.Message;Folder=$NpiDesktopFolder;Exe=$null;Profile=$NpiBundledProfile;Source='Error';Version=$null;Sha256=$null}
    }
}

function Invoke-TaC9NvidiaTextProfileImport {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory=$true)][string]$NpiExecutable,
        [Parameter(Mandatory=$true)][string]$ProfilePath
    )

    if (-not [Environment]::Is64BitProcess) {
        throw "The NVIDIA profile importer must run in a 64-bit process."
    }
    if (-not (Test-Path -LiteralPath $NpiExecutable -PathType Leaf)) {
        throw "NVIDIA Profile Inspector is missing: $NpiExecutable"
    }
    if (-not (Test-Path -LiteralPath $ProfilePath -PathType Leaf)) {
        throw "The TaC9 NVIDIA profile is missing: $ProfilePath"
    }
    if ([IO.Path]::GetExtension($ProfilePath) -ine '.txt') {
        throw "The TaC9 full-driver profile must be an NVIDIA .txt profile export."
    }

    $profileHeader = ((Get-Content -LiteralPath $ProfilePath -TotalCount 8 -ErrorAction Stop) -join "`n")
    if ($profileHeader -notmatch '(?m)^BaseProfile\s+"' -or $profileHeader -notmatch '(?m)^SelectedGlobalProfile\s+"') {
        throw "The selected file is not a valid NVIDIA full-driver profile export."
    }

    $resolvedExe = (Resolve-Path -LiteralPath $NpiExecutable -ErrorAction Stop).Path
    $resolvedProfile = (Resolve-Path -LiteralPath $ProfilePath -ErrorAction Stop).Path
    # The full export may contain the exporting PC's OpenGL GPU identity.
    # Keep the approved file intact and omit that hardware-specific selector
    # from the import. The shared finalizer selects this PC's physical GPU;
    # if it cannot, the driver default must remain usable.
    $portableProfiles = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    $portableText = [Text.StringBuilder]::new()
    $profileName = $null
    foreach ($line in [regex]::Split([IO.File]::ReadAllText($resolvedProfile), '(?<=\n)')) {
        $record = $line.Trim()
        if ($record -match '^Profile "(.*)"(?:\s+UserSpecified=true)?$') { $profileName = $Matches[1] }
        if ($record -match '(?i)^SettingString\s+ID_0x20d0f3e6\s*=') {
            if ($null -eq $profileName) { throw 'The OpenGL GPU selector is outside an NVIDIA profile.' }
            [void]$portableProfiles.Add($profileName)
            continue
        }
        [void]$portableText.Append($line)
        if ($record -eq 'EndProfile') { $profileName = $null }
    }
    $assembly = [Reflection.Assembly]::LoadFrom($resolvedExe)
    $wrapperType = $assembly.GetType('nvidiaProfileInspector.Native.NVAPI2.NvapiDrsWrapper', $true)
    $flags = [Reflection.BindingFlags]::Public -bor [Reflection.BindingFlags]::Instance
    $instance = $wrapperType.GetProperty('Instance', ([Reflection.BindingFlags]::Public -bor [Reflection.BindingFlags]::Static)).GetValue($null, $null)

    $createDelegate = $wrapperType.GetField('DRS_CreateSession', $flags).GetValue($instance)
    $destroyDelegate = $wrapperType.GetField('DRS_DestroySession', $flags).GetValue($instance)
    $saveDelegate = $wrapperType.GetField('DRS_SaveSettings', $flags).GetValue($instance)
    $loadDelegate = $wrapperType.GetField('DRS_LoadSettingsFromFileEx', $flags).GetValue($instance)
    $loadOperation = 'DRS_LoadSettingsFromFileEx'
    if ($null -eq $loadDelegate) {
        $loadDelegate = $wrapperType.GetField('DRS_LoadSettingsFromFile', $flags).GetValue($instance)
        $loadOperation = 'DRS_LoadSettingsFromFile'
    }
    if ($null -eq $createDelegate -or $null -eq $destroyDelegate -or $null -eq $saveDelegate -or $null -eq $loadDelegate) {
        throw "The bundled NVIDIA Profile Inspector does not expose the required NVAPI import functions."
    }
    $findProfileDelegate = $null
    $deleteSettingDelegate = $null
    if ($portableProfiles.Count -gt 0) {
        $findProfileField = $wrapperType.GetField('DRS_FindProfileByName', $flags)
        $deleteSettingField = $wrapperType.GetField('DRS_DeleteProfileSetting', $flags)
        if ($null -ne $findProfileField) { $findProfileDelegate = $findProfileField.GetValue($instance) }
        if ($null -ne $deleteSettingField) { $deleteSettingDelegate = $deleteSettingField.GetValue($instance) }
        if ($null -eq $findProfileDelegate -or $null -eq $deleteSettingDelegate) {
            throw 'NVIDIA Profile Inspector cannot reset the exported OpenGL GPU selector safely.'
        }
    }

    $session = [IntPtr]::Zero
    $destroyStatus = $null
    $temporaryProfile = $null
    try {
        $importProfile = $resolvedProfile
        if ($portableProfiles.Count -gt 0) {
            $temporaryProfile = [IO.Path]::Combine([IO.Path]::GetTempPath(), ('TaC9-Npi-Import-' + [guid]::NewGuid().ToString('N') + '.txt'))
            [IO.File]::WriteAllText($temporaryProfile, $portableText.ToString(), [Text.Encoding]::Unicode)
            $importProfile = $temporaryProfile
        }
        $createArgs = [object[]]@([IntPtr]::Zero)
        $createStatus = $createDelegate.DynamicInvoke($createArgs)
        $session = [IntPtr]$createArgs[0]
        if ([int]$createStatus -ne 0 -or $session -eq [IntPtr]::Zero) {
            throw "DRS_CreateSession failed with NVAPI status $([int]$createStatus) ($createStatus)."
        }

        $profileBuilder = [Text.StringBuilder]::new($importProfile)
        $loadStatus = $loadDelegate.DynamicInvoke([object[]]@($session, $profileBuilder))
        if ([int]$loadStatus -ne 0) {
            throw "$loadOperation failed with NVAPI status $([int]$loadStatus) ($loadStatus)."
        }

        foreach ($portableProfileName in $portableProfiles) {
            $findArgs = [object[]]@($session, [Text.StringBuilder]::new($portableProfileName), [IntPtr]::Zero)
            $findStatus = $findProfileDelegate.DynamicInvoke($findArgs)
            $profileHandle = [IntPtr]$findArgs[2]
            if ([int]$findStatus -ne 0 -or $profileHandle -eq [IntPtr]::Zero) {
                throw "The imported OpenGL profile could not be resolved (NVAPI status $findStatus)."
            }
            # Removing the override returns only this setting to its predefined
            # value. Do not reset the profile or assume the file load replaced
            # an existing device-specific override. -160 means already absent.
            $deleteStatus = $deleteSettingDelegate.DynamicInvoke([object[]]@($session, $profileHandle, [uint32]0x20D0F3E6))
            if ([int]$deleteStatus -notin @(0, -160)) {
                throw "The exported OpenGL GPU selector could not be reset (NVAPI status $deleteStatus)."
            }
        }

        $saveStatus = $saveDelegate.DynamicInvoke([object[]]@($session))
        if ([int]$saveStatus -ne 0) {
            throw "DRS_SaveSettings failed with NVAPI status $([int]$saveStatus) ($saveStatus)."
        }
    } finally {
        if ($session -ne [IntPtr]::Zero) {
            try { $destroyStatus = $destroyDelegate.DynamicInvoke([object[]]@($session)) } catch {}
        }
        if ($temporaryProfile -and [IO.File]::Exists($temporaryProfile)) {
            [IO.File]::Delete($temporaryProfile)
        }
    }

    if ($null -ne $destroyStatus -and [int]$destroyStatus -ne 0) {
        throw "The NVIDIA profile was saved, but DRS_DestroySession returned NVAPI status $([int]$destroyStatus) ($destroyStatus)."
    }

    return [pscustomobject]@{
        Success = $true
        Profile = $resolvedProfile
        ImportOperation = $loadOperation
        PortableOpenGlProfiles = $portableProfiles.Count
        NpiVersion = [Diagnostics.FileVersionInfo]::GetVersionInfo($resolvedExe).ProductVersion
    }
}

function Open-NPI {
    Set-StepView "Step 11 - Apply NVIDIA Profile" @(
        "13_NVIDIA_Profile_Inspector_Global_Profile.png"
    ) @(
        "ONE-CLICK NVIDIA PROFILE APPLY:`r`n`r`n1. Step 11 prepares the current NVIDIA Profile Inspector package and the approved 621.24.txt TaC9 profile.`r`n2. It imports and saves the full profile automatically through NVAPI.`r`n3. The NVIDIA driver supplies the valid physical-GPU choices, and TaC9 selects the installed GPU for OpenGL.`r`n4. NVIDIA Control Panel is set to Use the advanced 3D image settings.`r`n5. No file picker, Import menu, or manual Apply Changes click is required."
    )

    try {
        $status.Text = "APPLYING NVIDIA PROFILE:`r`n`r`nPreparing the current NVIDIA Profile Inspector package and approved TaC9 profile..."
        [System.Windows.Forms.Application]::DoEvents()
    } catch {}

        [void](Backup-TaC9NvidiaProfileIfNeeded)
    $copy = Copy-TaC9NpiPackageToDesktop
    $profileToUse = $NpiProfile
    if ($copy.Success -and (Test-Path -LiteralPath ([string]$copy.Profile) -PathType Leaf)) {
        $profileToUse = [string]$copy.Profile
    }

    try {
        $profileHash = (Get-FileHash -LiteralPath $profileToUse -Algorithm SHA256 -ErrorAction Stop).Hash.ToUpperInvariant()
                if (-not $copy.Success -or -not $copy.Exe -or -not (Test-Path -LiteralPath ([string]$copy.Exe) -PathType Leaf)) {
            throw "TaC9 could not prepare a verified current NVIDIA Profile Inspector copy. $($copy.Message)"
        }
        $npiImportExe = [string]$copy.Exe
        $minimumNpiVersion = Get-TaC9NpiExecutableVersion $NpiBundledExe
        $selectedNpiVersion = Get-TaC9NpiExecutableVersion $npiImportExe
        if ($selectedNpiVersion -lt $minimumNpiVersion) {
            throw "TaC9 refused NVIDIA Profile Inspector $selectedNpiVersion because this suite requires $minimumNpiVersion or newer."
        }
        $result = Invoke-TaC9NvidiaTextProfileImport -NpiExecutable $npiImportExe -ProfilePath $profileToUse
        $controlPanelSettings = Set-TaC9NvidiaProfileControlPanelSettings -NpiExecutable $npiImportExe
        $result | Add-Member -NotePropertyName PreferredRefreshRate -NotePropertyValue $controlPanelSettings.PreferredRefreshRate -Force
        $result | Add-Member -NotePropertyName OpenGlGpuName -NotePropertyValue $controlPanelSettings.OpenGlGpuName -Force
        $openGlDescription = if ($controlPanelSettings.Skipped) { [string]$controlPanelSettings.Warning } else { 'OpenGL rendering GPU: ' + $result.OpenGlGpuName }
        $openGlDescription += "`r`nPreferred refresh rate: Application-controlled (saved and verified)."
        Write-TaC9StartupLog ("Step 11 applied NVIDIA text profile automatically. Profile=" + $result.Profile + " SHA256=" + $profileHash + " NPI=" + $result.NpiVersion + " Operation=" + $result.ImportOperation)
        Write-TaC9StartupLog $openGlDescription
        Set-TaC9AutoNpiAppliedMarker -ProfileHash $profileHash -NpiVersion $result.NpiVersion
        try {
            $status.Text = "STEP 11 COMPLETE:`r`n`r`nThe approved TaC9 NVIDIA profile was imported and saved automatically.`r`n`r`n$openGlDescription`r`nProfile: 621.24.txt`r`nSHA256: $profileHash`r`nNVIDIA Profile Inspector engine: $($result.NpiVersion)`r`n`r`nContinue to Step 12 - NVIDIA CP."
        } catch {}
        Show-Info "TaC9 NVIDIA Profile Applied" "The approved 621.24.txt NVIDIA profile was imported and saved automatically.`n`n$openGlDescription`n`nContinue to Step 12 - NVIDIA CP."
    } catch {
        try { Write-TaC9StartupLog ("Step 11 automatic NVIDIA profile import failed: " + $_.Exception.Message) } catch {}
        try { $status.Text = "STEP 11 ERROR:`r`n`r`nThe NVIDIA profile was not marked complete because NVAPI did not confirm the import and save.`r`n`r`n$($_.Exception.Message)" } catch {}
        throw "Automatic NVIDIA profile apply failed. $($_.Exception.Message)"
    }
}

function Open-NvidiaControlPanel {
    Set-StepView "Step 12 - NVIDIA Control Panel" @(
        "16_NVIDIA_Control_Panel_Advanced_3D_Settings.png",
        "17_NVIDIA_Control_Panel_PhysX.png",
        "18_NVIDIA_Control_Panel_Resolution_Color.png",
        "19_NVIDIA_Control_Panel_Desktop_Color.png",
        "20_NVIDIA_Control_Panel_Size_Position.png"
    ) @(
        "PAGE 1 - ADVANCED 3D IMAGE SETTINGS:`r`n`r`n1. Open Adjust image settings with preview.`r`n2. Change Let the 3D application decide to Use the advanced 3D image settings.`r`n3. Click Apply if NVIDIA Control Panel asks.`r`n4. This keeps the full Manage 3D settings/profile configuration in control instead of the simple preview slider.",
        "PAGE 2 - PHYSX:`r`n`r`n1. Open Configure Surround, PhysX.`r`n2. Set PhysX processor to the actual NVIDIA GPU.`r`n3. Select the exact NVIDIA GPU detected by Windows.`r`n4. Do not leave it on Auto-select for this guide.`r`n5. Click Apply if NVIDIA Control Panel asks.",
        "PAGE 3 - CHANGE RESOLUTION / COLOR:`r`n`r`n1. Select the user's main monitor.`r`n2. Under Resolution, choose the native resolution listed under PC, not Ultra HD, HD, SD.`r`n3. Pick the highest stable refresh rate/Hz supported by that monitor/cable/GPU. The Ultra HD section often does not show the monitor's max refresh rate.`r`n4. Check Use NVIDIA color settings.`r`n5. Set Output color format to RGB.`r`n6. Set Output dynamic range to Full.`r`n7. Use the highest output color depth available at that refresh rate.`r`n`r`nDo not blindly copy 2560x1440 or 480 Hz unless that monitor supports it.",
        "PAGE 4 - DESKTOP COLOR SETTINGS:`r`n`r`n1. Select the correct monitor.`r`n2. Brightness, contrast, and gamma are monitor/user preference.`r`n3. Digital Vibrance around 70-80% is common for gaming visibility.`r`n4. Do not force these exact values if the monitor looks washed out or crushed.`r`n5. Click Apply after changes.",
        "PAGE 5 - DESKTOP SIZE AND POSITION:`r`n`r`n1. Select the main display.`r`n2. Set Scaling mode to No scaling.`r`n3. Set Perform scaling on to Display.`r`n4. Check Override the scaling mode set by games and programs.`r`n5. Confirm the current resolution and refresh rate are correct.`r`n6. Click Apply."
    )

    # Try Microsoft Store/DCH app first.
    try {
        $storeApp = Get-StartApps | Where-Object { $_.Name -like "*NVIDIA Control Panel*" } | Select-Object -First 1
        if ($storeApp -and $storeApp.AppID) {
            Open-ToolBehindApp -FilePath "explorer.exe" -ArgumentList ("shell:AppsFolder\" + $storeApp.AppID) -SnapRightOnce $true -SnapProcessNames @("ApplicationFrameHost","nvcplui","control") -SnapMaxAttempts 70 | Out-Null
            return
        }
    } catch {}

    $knownAumids = @(
        "NVIDIACorp.NVIDIAControlPanel_56jybvy8sckqj!App",
        "NVIDIACorp.NVIDIAControlPanel_56jybvy8sckqj!NVIDIAControlPanel"
    )

    foreach ($aumid in $knownAumids) {
        try {
            Open-ToolBehindApp -FilePath "explorer.exe" -ArgumentList ("shell:AppsFolder\" + $aumid) -SnapRightOnce $true -SnapProcessNames @("ApplicationFrameHost","nvcplui","control") -SnapMaxAttempts 70 | Out-Null
            Start-Sleep -Milliseconds 100
            return
        } catch {}
    }

    $possiblePaths = @(
        (Join-Path $env:ProgramFiles "NVIDIA Corporation\Control Panel Client\nvcplui.exe"),
        (Join-Path ${env:ProgramFiles(x86)} "NVIDIA Corporation\Control Panel Client\nvcplui.exe")
    )

    foreach ($p in $possiblePaths) {
        if (Test-Path $p) {
            Open-ToolBehindApp -FilePath $p -SnapRightOnce $true -SnapProcessNames @("nvcplui") -SnapMaxAttempts 50 | Out-Null
            return
        }
    }

    $cmd = Get-Command "nvcplui.exe" -ErrorAction SilentlyContinue
    if ($cmd) {
        Open-ToolBehindApp -FilePath $cmd.Source -SnapRightOnce $true -SnapProcessNames @("nvcplui") -SnapMaxAttempts 50 | Out-Null
        return
    }

    try {
        Open-ToolBehindApp -FilePath "control.exe" -ArgumentList "nvcpl.cpl" -SnapRightOnce $true -SnapProcessNames @("control","nvcplui") -SnapMaxAttempts 50 | Out-Null
        return
    } catch {}

    Show-Warn "NVIDIA Control Panel Not Found" "Manual options:`n1. Press Start and search NVIDIA Control Panel.`n2. Right-click desktop and click NVIDIA Control Panel if shown.`n3. Click the NVIDIA Control Panel/App button in this app.`n4. Use the official Microsoft Apps page for NVIDIA Control Panel."
}



function Test-MicrosoftStoreInstalled {
    try {
        if (Get-AppxPackage -Name Microsoft.WindowsStore -ErrorAction SilentlyContinue) { return $true }
    } catch {}
    try {
        if (Get-AppxPackage -AllUsers -Name Microsoft.WindowsStore -ErrorAction SilentlyContinue | Select-Object -First 1) { return $true }
    } catch {}
    try {
        if (Get-StartApps | Where-Object { $_.Name -like "*Microsoft Store*" } | Select-Object -First 1) { return $true }
    } catch {}
    return $false
}

function Show-TaC9Step10View {
    Set-StepView "Step 10 - Resume Windows Updates" @(
        "09_Windows_Update_Pause_Resume.png"
    ) @(
        "RESUME WINDOWS UPDATE:`r`n`r`n1. Microsoft Store is already installed, so Step 9 was skipped.`r`n2. Click Step 10 when you are ready to clear the temporary update pause created in Step 5.`r`n3. If Step 5 was skipped, Step 10 safely skips its update action too.`r`n4. Continue to Step 11 - Apply NVIDIA Profile afterward."
    )
    try { $status.Text = "MICROSOFT STORE DETECTED:`r`n`r`nMicrosoft Store is already installed. Step 9 was skipped and the guide moved to Step 10 - Resume Updates." } catch {}
}

function Install-MicrosoftStoreForCustomOSStep {
    Set-StepView "Step 9 - Microsoft Store Installer" @(
        "13_Microsoft_Store_Installer_Custom_OS.png"
    ) @(
        "MICROSOFT STORE INSTALLER:`r`n`r`n1. TaC9 checks whether Microsoft Store is already installed before doing anything.`r`n2. If Store is already installed, this step is skipped and the guide moves to Step 10.`r`n3. If Store is missing, TaC9 asks for confirmation before opening the included Microsoft-signed installer.`r`n4. Finish the Store installer, then click Step 9 again to verify it and continue.`r`n5. Return to Step 8 only if NVIDIA Control Panel still needs to be installed or opened."
    )

    if (Test-MicrosoftStoreInstalled) {
        Show-Info "Microsoft Store Already Installed" "Microsoft Store is already installed.`n`nStep 9 will be skipped and the guide will move to Step 10 - Resume Updates."
        Show-TaC9Step10View
        return
    }

    if (-not (Test-Path -LiteralPath $MicrosoftStoreInstaller -PathType Leaf)) {
        Show-Warn "Microsoft Store Installer Missing" "The included Microsoft Store installer could not be found:`n`n$MicrosoftStoreInstaller"
        return
    }

    $choice = Ask-YesNo "Install Microsoft Store?" "Microsoft Store is not installed on this PC.`n`nDo you want to run the included Microsoft-signed Store Installer now?"
    if ($choice -ne [System.Windows.Forms.DialogResult]::Yes) {
        try { $status.Text = "MICROSOFT STORE INSTALL CANCELED:`r`n`r`nNo changes were made. Click Step 9 again when you are ready to install Microsoft Store." } catch {}
        return
    }

    try {
        Open-ToolBehindApp -FilePath $MicrosoftStoreInstaller -WorkingDirectory (Split-Path $MicrosoftStoreInstaller -Parent) -Admin $true -SnapRightOnce $true -SnapProcessNames @("setup","Microsoft Store Installer","DesktopAppInstaller","ApplicationFrameHost") -SnapMaxAttempts 70 | Out-Null
        try { $status.Text = "MICROSOFT STORE INSTALLER OPENED:`r`n`r`nFinish the installer, then click Step 9 again. TaC9 will detect Microsoft Store and move the guide to Step 10." } catch {}
    } catch {
        Show-Warn "Microsoft Store Installer" "The Microsoft Store installer could not be opened:`n`n$($_.Exception.Message)"
    }
}

function Test-NvidiaControlPanelInstalled {
    # Checks both Store/DCH NVIDIA Control Panel and classic NVIDIA Control Panel paths.
    try {
        $pkg = Get-AppxPackage -Name "NVIDIACorp.NVIDIAControlPanel" -ErrorAction SilentlyContinue
        if ($pkg) { return $true }
    } catch {}

    try {
        $pkgAll = Get-AppxPackage -AllUsers -Name "NVIDIACorp.NVIDIAControlPanel" -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($pkgAll) { return $true }
    } catch {}

    try {
        $startApp = Get-StartApps | Where-Object { $_.Name -like "*NVIDIA Control Panel*" } | Select-Object -First 1
        if ($startApp) { return $true }
    } catch {}

    $possiblePaths = @(
        (Join-Path $env:ProgramFiles "NVIDIA Corporation\Control Panel Client\nvcplui.exe"),
        (Join-Path ${env:ProgramFiles(x86)} "NVIDIA Corporation\Control Panel Client\nvcplui.exe")
    )

    foreach ($p in $possiblePaths) {
        if ($p -and (Test-Path -LiteralPath $p)) { return $true }
    }

    try {
        $cmd = Get-Command "nvcplui.exe" -ErrorAction SilentlyContinue
        if ($cmd -and $cmd.Source) { return $true }
    } catch {}

    return $false
}

function Open-NvidiaControlPanelForInitialize {
    # Opens NVIDIA Control Panel once after Step 8 so the Store/DCH app initializes.
    # Returns true when a launch path was attempted.
    try {
        $storeApp = Get-StartApps | Where-Object { $_.Name -like "*NVIDIA Control Panel*" } | Select-Object -First 1
        if ($storeApp -and $storeApp.AppID) {
            Open-ToolBehindApp -FilePath "explorer.exe" -ArgumentList ("shell:AppsFolder\" + $storeApp.AppID) -SnapRightOnce $true -SnapProcessNames @("ApplicationFrameHost","nvcplui","control") -SnapMaxAttempts 70 | Out-Null
            return $true
        }
    } catch {}

    $knownAumids = @(
        "NVIDIACorp.NVIDIAControlPanel_56jybvy8sckqj!App",
        "NVIDIACorp.NVIDIAControlPanel_56jybvy8sckqj!NVIDIAControlPanel"
    )

    foreach ($aumid in $knownAumids) {
        try {
            Open-ToolBehindApp -FilePath "explorer.exe" -ArgumentList ("shell:AppsFolder\" + $aumid) -SnapRightOnce $true -SnapProcessNames @("ApplicationFrameHost","nvcplui","control") -SnapMaxAttempts 70 | Out-Null
            return $true
        } catch {}
    }

    $possiblePaths = @(
        (Join-Path $env:ProgramFiles "NVIDIA Corporation\Control Panel Client\nvcplui.exe"),
        (Join-Path ${env:ProgramFiles(x86)} "NVIDIA Corporation\Control Panel Client\nvcplui.exe")
    )

    foreach ($p in $possiblePaths) {
        if ($p -and (Test-Path -LiteralPath $p)) {
            Open-ToolBehindApp -FilePath $p -SnapRightOnce $true -SnapProcessNames @("nvcplui") -SnapMaxAttempts 50 | Out-Null
            return $true
        }
    }

    try {
        $cmd = Get-Command "nvcplui.exe" -ErrorAction SilentlyContinue
        if ($cmd -and $cmd.Source) {
            Open-ToolBehindApp -FilePath $cmd.Source -SnapRightOnce $true -SnapProcessNames @("nvcplui","control") -SnapMaxAttempts 70 | Out-Null
            return $true
        }
    } catch {}

    try {
        Open-ToolBehindApp -FilePath "control.exe" -ArgumentList "nvcpl.cpl" -SnapRightOnce $true -SnapProcessNames @("control","nvcplui") -SnapMaxAttempts 50 | Out-Null
        return $true
    } catch {}

    return $false
}

function Start-NvidiaControlPanelStoreInstall {
    try {
        if (-not (Test-Path -LiteralPath $TaC9NvidiaInstaller -PathType Leaf)) { return $false }
        Start-Process -FilePath $TaC9NvidiaInstaller -WorkingDirectory (Split-Path -Parent $TaC9NvidiaInstaller) | Out-Null
        return $true
    } catch {
        return $false
    }
}

function Install-NvidiaControlPanelFromStoreStep {
    Set-StepView "Step 8 - NVIDIA Control Panel Check / Store Install" @(
        "12_NVIDIA_Control_Panel_Store_Install.png"
    ) @(
        "WHAT THIS STEP DOES NOW:`r`n`r`n1. Do this AFTER Desktop\TaC-_-9s Opti Folder\DEBLOAT GPU\setup.exe finishes installing the NVIDIA driver.`r`n2. The app checks if NVIDIA Control Panel is already installed on this PC.`r`n3. If it IS installed, a popup tells the user it was detected, then NVIDIA Control Panel opens once to initialize.`r`n4. If it is NOT installed, the app starts a TaC9 NVIDIA Control Panel installer in the background. No PowerShell/cmd window should appear.`r`n5. When the install finishes, a popup says NVIDIA Control Panel is installed/detected and tells the user it is going to open.`r`n6. When NVIDIA Control Panel opens, click Agree and Continue if it asks, let it fully load, then close it and continue to Step 10 - Resume Updates unless Store is missing/broken and Step 9 is needed.`r`n`r`nWHY: after a clean DCH driver install, NVIDIA Control Panel may be missing until the Microsoft Store package is installed and opened once."
    )

    try { Release-TaC9MainWindow } catch {}

    $nvcplInstalled = Test-NvidiaControlPanelInstalled

    if ($nvcplInstalled) {
        Show-Info "NVIDIA Control Panel Detected" "NVIDIA Control Panel is already installed on this PC.`n`nThe app is going to open NVIDIA Control Panel now so it can initialize once.`n`nIf it asks, click Agree and Continue. Let it open fully, then close it and continue to Resume Updates / NPI."
        $opened = Open-NvidiaControlPanelForInitialize
        if ($opened) {
            try {
                $status.Text = "NVIDIA CONTROL PANEL DETECTED:`r`n`r`nThe app opened NVIDIA Control Panel so it can initialize once.`r`nLet it fully open, close it after it loads, then continue to Step 10 - Resume Updates.`r`n`r`nIf it did not appear, press Start and search NVIDIA Control Panel or click Step 8 again."
            } catch {}
        } else {
            Show-Warn "NVIDIA Control Panel Open Failed" "NVIDIA Control Panel appears installed, but the app could not open it automatically.`n`nOpen Start Menu and search NVIDIA Control Panel, or open it from the Start menu."
        }
        return
    }

    Show-Info "NVIDIA Control Panel Not Installed" "NVIDIA Control Panel was NOT detected on this PC.`n`nThe app is going to start a TaC9 NVIDIA Control Panel installer in the background now.`n`nNo PowerShell or cmd window should pop up.`n`nWhen the install finishes, a popup will say it is installed/detected and that NVIDIA Control Panel is going to open. When it opens, click Agree and Continue if it asks, let it load, then close it."

    if (-not (Test-MicrosoftStoreInstalled)) {
        $choice = Ask-YesNo "Microsoft Store Not Detected" "Microsoft Store does not appear to be installed.`n`nDo you want to run the included Microsoft Store Installer before trying NVIDIA Control Panel install?"
        if ($choice -eq [System.Windows.Forms.DialogResult]::Yes) {
            Install-MicrosoftStoreForCustomOSStep
            return
        }
    }

    $started = Start-NvidiaControlPanelStoreInstall
    if ($started) {
        try { Schedule-MoveExternalWindowRight -ProcessObj $null -FilePath "NvidiaControlPanelStep8" -ProcessNames @("ApplicationFrameHost","WinStore.App","nvcplui","control") -MaxAttempts 1800 -NotBefore (Get-Date) -AllowExistingFallback $true } catch {}
        try {
            $status.Text = "NVIDIA CONTROL PANEL NOT DETECTED:`r`n`r`nThe app started the TaC9 NVIDIA Control Panel installer in the background.`r`nNo PowerShell window should appear.`r`nWhen it finishes, a popup should say it is installed/detected and that NVIDIA Control Panel is going to open.`r`nThe opened Store/NVIDIA Control Panel window can be moved or closed normally.`r`nClick Agree and Continue if NVIDIA Control Panel asks, let it load, then close it.`r`n`r`nIf Store is missing or broken, use Step 9 - MS Store Installer."
        } catch {}
    } else {
        Show-Warn "NVIDIA Control Panel Install Failed" "The app could not start the TaC9 NVIDIA Control Panel installer automatically.`n`nUse the official Microsoft Apps page for NVIDIA Control Panel, or use Step 9 if Store is missing/broken."
    }
}

function Open-NvidiaControlPanelStore {
    Set-StepView "NVIDIA Control Panel Store / Installed App" @(
        "17_NVIDIA_Control_Panel_PhysX.png"
    ) @(
        "WHAT TO DO ON THIS PAGE:`r`n`r`n1. This backup button tries to open the installed NVIDIA Control Panel app first.`r`n2. If NVIDIA Control Panel is not installed, use Step 8 so it can check/install from Store and show the correct popup.`r`n3. If Store says it is installed, click Open in the Store app, let NVIDIA Control Panel launch once, then close it.`r`n`r`nManual open methods:`r`n- Start Menu > search NVIDIA Control Panel.`r`n- Right-click desktop > NVIDIA Control Panel if shown.`r`n- Microsoft Store > search NVIDIA Control Panel."
    )

    try {
        $storeApp = Get-StartApps | Where-Object { $_.Name -like "*NVIDIA Control Panel*" } | Select-Object -First 1
        if ($storeApp -and $storeApp.AppID) {
            Open-ToolBehindApp -FilePath "explorer.exe" -ArgumentList ("shell:AppsFolder\" + $storeApp.AppID) -SnapRightOnce $true -SnapProcessNames @("ApplicationFrameHost","nvcplui","control") -SnapMaxAttempts 70 | Out-Null
            return
        }
    } catch {}

    $knownAumids = @(
        "NVIDIACorp.NVIDIAControlPanel_56jybvy8sckqj!App",
        "NVIDIACorp.NVIDIAControlPanel_56jybvy8sckqj!NVIDIAControlPanel"
    )

    foreach ($aumid in $knownAumids) {
        try {
            Open-ToolBehindApp -FilePath "explorer.exe" -ArgumentList ("shell:AppsFolder\" + $aumid) -SnapRightOnce $true -SnapProcessNames @("ApplicationFrameHost","nvcplui","control") -SnapMaxAttempts 70 | Out-Null
            Start-Sleep -Milliseconds 100
            return
        } catch {}
    }

    try {
        Open-ToolBehindApp -FilePath "https://apps.microsoft.com/detail/9nf8h0h7wmlt" -SnapRightOnce $true -SnapProcessNames @("ApplicationFrameHost","WinStore.App","Microsoft Store") -SnapMaxAttempts 70 | Out-Null
    } catch {
        Open-ToolBehindApp -FilePath "https://apps.microsoft.com/detail/9nf8h0h7wmlt" -SnapRightOnce $true -SnapProcessNames @("msedge","chrome","brave","firefox") -SnapMaxAttempts 70 | Out-Null
    }
}

# TAC9_VERIFIED_TOOL_UPDATER_BEGIN
$script:TaC9ToolUpdaterSchema = 1
$script:TaC9ToolUpdaterUserAgent = 'TaC9-PC-Optimization-Suite/12.2.13.0'
$script:TaC9ToolUpdaterSevenZipExeHash = '83967F1B02B43C4EFEDA302795722C809E0E81B8307DE73558D10484D5676A7D'
$script:TaC9ToolUpdaterSevenZipDllHash = '69FD4DF057985C40E510E2FAC182881C7F85E90AA13EC703F763A8FDB2CE61F8'
$script:TaC9ToolUpdaterWebCache = @{}

function ConvertTo-TaC9NormalizedVersion {
    param([string]$Value)

    $match = [regex]::Match([string]$Value, '\d+(?:\.\d+){1,3}')
    if (-not $match.Success) { return [version]'0.0.0.0' }
    $parts = New-Object 'Collections.Generic.List[int]'
    foreach ($part in $match.Value.Split('.')) { $parts.Add([int]$part) }
    while ($parts.Count -lt 4) { $parts.Add(0) }
    return [version](('{0}.{1}.{2}.{3}' -f $parts[0],$parts[1],$parts[2],$parts[3]))
}

function Get-TaC9ToolDataRoot {
    if (-not [string]::IsNullOrWhiteSpace([string]$script:TaC9ToolDataRootOverride)) {
        return [IO.Path]::GetFullPath([string]$script:TaC9ToolDataRootOverride).TrimEnd('\')
    }
    $localData = [Environment]::GetFolderPath('LocalApplicationData')
    if ([string]::IsNullOrWhiteSpace($localData)) { $localData = $env:LOCALAPPDATA }
    if ([string]::IsNullOrWhiteSpace($localData)) { throw 'The local application data folder could not be found.' }
    return (Join-Path $localData 'TaC9')
}

function Get-TaC9ToolsRoot {
    return (Join-Path (Get-TaC9ToolDataRoot) 'Tools')
}

function Get-TaC9ProfilesRoot {
    return (Join-Path (Get-TaC9ToolDataRoot) 'Profiles')
}

function Test-TaC9ToolChildPath {
    param([string]$Path,[string]$Parent)
    try {
        $childFull = [IO.Path]::GetFullPath($Path).TrimEnd('\')
        $parentFull = [IO.Path]::GetFullPath($Parent).TrimEnd('\')
        return $childFull.StartsWith($parentFull + '\', [StringComparison]::OrdinalIgnoreCase)
    } catch { return $false }
}

function Remove-TaC9ToolSafeTree {
    param([string]$Path,[string]$Parent)
    if (-not (Test-Path -LiteralPath $Path -ErrorAction SilentlyContinue)) { return }
    if (-not (Test-TaC9ToolChildPath -Path $Path -Parent $Parent)) {
        throw "Refusing to remove a path outside the TaC9 data root: $Path"
    }
    Remove-Item -LiteralPath $Path -Recurse -Force -ErrorAction Stop
}

function Get-TaC9ToolFileSha256 {
    param([string]$Path)
    return (Get-FileHash -LiteralPath $Path -Algorithm SHA256 -ErrorAction Stop).Hash.ToUpperInvariant()
}

function Get-TaC9ToolTextResponse {
    param([string]$Uri,[hashtable]$Headers)
    $requestHeaders = @{ 'User-Agent' = $script:TaC9ToolUpdaterUserAgent }
    if ($Headers) {
        foreach ($key in $Headers.Keys) { $requestHeaders[$key] = $Headers[$key] }
    }
    $response = Invoke-WebRequest -UseBasicParsing -Uri $Uri -Headers $requestHeaders -TimeoutSec 45 -ErrorAction Stop
    if ($response.Content -is [byte[]]) { return [Text.Encoding]::UTF8.GetString($response.Content) }
    return [string]$response.Content
}

function Assert-TaC9ToolHttpsHost {
    param([string]$Uri,[string[]]$AllowedHosts)
    $parsed = [uri]$Uri
    if ($parsed.Scheme -ne 'https') { throw "A tool download did not use HTTPS: $Uri" }
    $allowed = $false
    foreach ($hostName in $AllowedHosts) {
        if ($parsed.DnsSafeHost.Equals($hostName, [StringComparison]::OrdinalIgnoreCase)) { $allowed = $true; break }
    }
    if (-not $allowed) { throw "A tool download used an unexpected host: $($parsed.DnsSafeHost)" }
    return $parsed
}

function Test-TaC9ToolPublisher {
    param([string]$Path,[string]$PublisherPattern)
    try {
        $signature = Get-AuthenticodeSignature -LiteralPath $Path -ErrorAction Stop
        if ($signature.Status -ne [Management.Automation.SignatureStatus]::Valid) { return $false }
        $subject = [string]$signature.SignerCertificate.Subject
        return [regex]::IsMatch($subject, $PublisherPattern, [Text.RegularExpressions.RegexOptions]::IgnoreCase)
    } catch { return $false }
}

function Get-TaC9ToolExecutableVersion {
    param([string]$Path)
    try {
        $info = [Diagnostics.FileVersionInfo]::GetVersionInfo($Path)
        $raw = if (-not [string]::IsNullOrWhiteSpace([string]$info.ProductVersion)) { [string]$info.ProductVersion } else { [string]$info.FileVersion }
        return ConvertTo-TaC9NormalizedVersion $raw
    } catch { return [version]'0.0.0.0' }
}

function Get-TaC9ToolExecutableInFolder {
    param([string]$ToolId,[string]$Folder)
    if (-not (Test-Path -LiteralPath $Folder -PathType Container)) { return $null }
    switch ($ToolId) {
        'ddu' {
            return Get-ChildItem -LiteralPath $Folder -Recurse -File -Filter 'Display Driver Uninstaller.exe' -ErrorAction SilentlyContinue | Select-Object -First 1
        }
        'nvcleanstall' {
            return Get-ChildItem -LiteralPath $Folder -Recurse -File -Filter 'NVCleanstall*.exe' -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 1
        }
        'islc' {
            return Get-ChildItem -LiteralPath $Folder -Recurse -File -Filter 'Intelligent standby list cleaner ISLC.exe' -ErrorAction SilentlyContinue | Select-Object -First 1
        }
        'npi' {
            return Get-ChildItem -LiteralPath $Folder -Recurse -File -Filter 'nvidiaProfileInspector.exe' -ErrorAction SilentlyContinue | Select-Object -First 1
        }
    }
    return $null
}

function Get-TaC9BundledToolFolder {
    param([string]$ToolId,[string]$PackageRoot)
    switch ($ToolId) {
        'ddu' { return (Join-Path $PackageRoot 'Apps\GPU\Included Files\02_DDU') }
        'nvcleanstall' { return (Join-Path $PackageRoot 'Apps\GPU\Included Files\01_NVCleanstall') }
        'islc' { return (Join-Path $PackageRoot 'Apps\ISLC\Included Files\01_ISLC\ISLC_PreExtracted') }
        'npi' { return (Join-Path $PackageRoot 'Apps\GPU\Included Files\NVIDIA Profile Inspector') }
    }
    throw "Unknown TaC9 tool id: $ToolId"
}

function Get-TaC9InstalledToolInfo {
    param([string]$ToolId,[string]$PackageRoot)

    $persistent = Join-Path (Join-Path (Get-TaC9ToolsRoot) $ToolId) 'Current'
    $candidateFolders = @(
        [pscustomobject]@{ Folder = $persistent; Source = 'Updated' },
        [pscustomobject]@{ Folder = (Get-TaC9BundledToolFolder -ToolId $ToolId -PackageRoot $PackageRoot); Source = 'Bundled' }
    )
    foreach ($candidate in $candidateFolders) {
        $exe = Get-TaC9ToolExecutableInFolder -ToolId $ToolId -Folder $candidate.Folder
        if ($exe) {
            $version = Get-TaC9ToolExecutableVersion $exe.FullName
            if ($version -gt [version]'0.0.0.0') {
                return [pscustomobject]@{
                    Id = $ToolId
                    Version = $version
                    VersionText = $version.ToString()
                    Path = $exe.FullName
                    Folder = [string]$candidate.Folder
                    Source = [string]$candidate.Source
                }
            }
        }
    }
    return [pscustomobject]@{ Id=$ToolId; Version=[version]'0.0.0.0'; VersionText='missing'; Path=$null; Folder=$null; Source='Missing' }
}

function Get-TaC9WagnardHome {
    if (-not $script:TaC9ToolUpdaterWebCache.ContainsKey('WagnardHome')) {
        $script:TaC9ToolUpdaterWebCache['WagnardHome'] = Get-TaC9ToolTextResponse -Uri 'https://www.wagnardsoft.com/'
    }
    return [string]$script:TaC9ToolUpdaterWebCache['WagnardHome']
}

function Get-TaC9WagnardRelease {
    param([ValidateSet('ddu','islc')][string]$ToolId)
    $html = Get-TaC9WagnardHome
    if ($ToolId -eq 'ddu') {
        $displayName = 'Display Driver Uninstaller'
        $pattern = 'Download\s+Display\s+Driver\s+Uninstaller\s*\(DDU\)\s*(?<version>\d+(?:\.\d+){3})'
        $baseUri = 'https://download.wagnardsoft.com/DDU/'
        $filePrefix = 'DDU v'
    } else {
        $displayName = 'Intelligent Standby List Cleaner'
        $pattern = 'Download\s+Intelligent\s+standby\s+list\s+cleaner\s*\(ISLC\)\s*(?<version>\d+(?:\.\d+){3})'
        $baseUri = 'https://download.wagnardsoft.com/ISLC/'
        $filePrefix = 'ISLC v'
    }

    $bestText = $null
    $best = [version]'0.0.0.0'
    foreach ($match in [regex]::Matches($html, $pattern, [Text.RegularExpressions.RegexOptions]::IgnoreCase)) {
        $parsed = ConvertTo-TaC9NormalizedVersion $match.Groups['version'].Value
        if ($parsed -gt $best) { $best = $parsed; $bestText = $match.Groups['version'].Value }
    }
    if ([string]::IsNullOrWhiteSpace($bestText)) { throw "Could not read the latest $displayName version from Wagnardsoft." }
    $fileName = "$filePrefix$bestText.exe"
    $downloadUri = $baseUri + [uri]::EscapeDataString($fileName)
    [void](Assert-TaC9ToolHttpsHost -Uri $downloadUri -AllowedHosts @('download.wagnardsoft.com'))
    return [pscustomobject]@{
        Id = $ToolId
        Name = $displayName
        Version = $best
        VersionText = $bestText
        Uri = $downloadUri
        FileName = $fileName
        Sha256 = $null
        PackageType = 'WagnardSfx'
    }
}

function Get-TaC9NVCleanstallRelease {
    $pageUri = 'https://www.techpowerup.com/download/techpowerup-nvcleanstall/'
    $html = Get-TaC9ToolTextResponse -Uri $pageUri
    $pattern = '(?is)<div\s+class="version\s*">.*?<h3\s+class="title">\s*NVCleanstall\s+v(?<version>\d+(?:\.\d+){2,3}).*?<div\s+class="filename"[^>]*>(?<filename>NVCleanstall_[^<]+\.exe)</div>.*?<div\s+class="hash-name">SHA256:</div>\s*<div\s+class="hash-value">(?<sha>[A-Fa-f0-9]{64})</div>.*?<input\s+type="hidden"\s+name="id"\s+value="(?<id>\d+)"'
    $match = [regex]::Match($html, $pattern)
    if (-not $match.Success) { throw 'Could not read the latest NVCleanstall metadata from TechPowerUp.' }
    $versionText = $match.Groups['version'].Value
    return [pscustomobject]@{
        Id = 'nvcleanstall'
        Name = 'NVCleanstall'
        Version = ConvertTo-TaC9NormalizedVersion $versionText
        VersionText = $versionText
        Uri = $pageUri
        FileName = [Net.WebUtility]::HtmlDecode($match.Groups['filename'].Value)
        Sha256 = $match.Groups['sha'].Value.ToUpperInvariant()
        DownloadId = $match.Groups['id'].Value
        PackageType = 'TechPowerUpPost'
    }
}

function Get-TaC9NvidiaProfileInspectorRelease {
    $approvedTag = 'v3.0.2.2'
    $apiUri = 'https://api.github.com/repos/Orbmu2k/nvidiaProfileInspector/releases/tags/' + $approvedTag
    $json = Get-TaC9ToolTextResponse -Uri $apiUri -Headers @{ 'Accept'='application/vnd.github+json' }
    $release = $json | ConvertFrom-Json
    if ($null -eq $release -or [bool]$release.draft -or [string]$release.tag_name -ne $approvedTag) { throw 'The approved NVIDIA Profile Inspector release metadata was not valid.' }
    $asset = $release.assets | Where-Object { $_.name -ieq 'nvidiaProfileInspector.zip' } | Select-Object -First 1
    if ($null -eq $asset) { throw 'The NVIDIA Profile Inspector release ZIP was not found.' }
    $digest = [string]$asset.digest
    if ($digest -notmatch '^sha256:(?<sha>[A-Fa-f0-9]{64})$') { throw 'The NVIDIA Profile Inspector release did not provide a SHA-256 digest.' }
    $downloadUri = [string]$asset.browser_download_url
    [void](Assert-TaC9ToolHttpsHost -Uri $downloadUri -AllowedHosts @('github.com'))
    $versionText = ([string]$release.tag_name).TrimStart('v','V')
    return [pscustomobject]@{
        Id = 'npi'
        Name = 'NVIDIA Profile Inspector'
        Version = ConvertTo-TaC9NormalizedVersion $versionText
        VersionText = $versionText
        Uri = $downloadUri
        FileName = [string]$asset.name
        Sha256 = $Matches['sha'].ToUpperInvariant()
        PackageType = 'Zip'
    }
}

function Get-TaC9ToolReleaseCatalog {
    $releases = New-Object 'Collections.Generic.List[object]'
    $errors = New-Object 'Collections.Generic.List[string]'
    foreach ($spec in @(
        [pscustomobject]@{ Id='ddu'; Action={ Get-TaC9WagnardRelease -ToolId 'ddu' } },
        [pscustomobject]@{ Id='nvcleanstall'; Action={ Get-TaC9NVCleanstallRelease } },
        [pscustomobject]@{ Id='islc'; Action={ Get-TaC9WagnardRelease -ToolId 'islc' } },
        [pscustomobject]@{ Id='npi'; Action={ Get-TaC9NvidiaProfileInspectorRelease } }
    )) {
        try { $releases.Add((& $spec.Action)) } catch { $errors.Add("$($spec.Id): $($_.Exception.Message)") }
    }
    return [pscustomobject]@{ Releases=$releases.ToArray(); Errors=$errors.ToArray() }
}

function Save-TaC9WagnardPackage {
    param($Release,[string]$Destination)
    [void](Assert-TaC9ToolHttpsHost -Uri $Release.Uri -AllowedHosts @('download.wagnardsoft.com'))
    Invoke-WebRequest -UseBasicParsing -Uri $Release.Uri -OutFile $Destination -Headers @{
        'User-Agent'=$script:TaC9ToolUpdaterUserAgent
        'Referer'='https://www.wagnardsoft.com/'
    } -TimeoutSec 300 -ErrorAction Stop
    if (-not (Test-TaC9ToolPublisher -Path $Destination -PublisherPattern '^(?=.*(?:^|,\s*)CN=Wagnardsoft(?:,|$))(?=.*(?:^|,\s*)O=Wagnardsoft(?:,|$)).*$')) {
        throw 'The Wagnardsoft package did not have a valid Wagnardsoft code signature.'
    }
}

function Save-TaC9NVCleanstallPackage {
    param($Release,[string]$Destination)
    [void](Assert-TaC9ToolHttpsHost -Uri $Release.Uri -AllowedHosts @('www.techpowerup.com'))
    $headers = @{ 'User-Agent'=$script:TaC9ToolUpdaterUserAgent; 'Referer'=$Release.Uri }
    $session = New-Object Microsoft.PowerShell.Commands.WebRequestSession
    $mirrorResponse = Invoke-WebRequest -UseBasicParsing -Uri $Release.Uri -Method Post -Body @{ id=[string]$Release.DownloadId } -Headers $headers -WebSession $session -TimeoutSec 45 -ErrorAction Stop
    $mirrorHtml = if ($mirrorResponse.Content -is [byte[]]) { [Text.Encoding]::UTF8.GetString($mirrorResponse.Content) } else { [string]$mirrorResponse.Content }
    $mirror = [regex]::Match($mirrorHtml, 'name="server_id"\s+value="(?<id>\d+)"', [Text.RegularExpressions.RegexOptions]::IgnoreCase)
    if (-not $mirror.Success) { throw 'TechPowerUp did not return a NVCleanstall download server.' }
    Invoke-WebRequest -UseBasicParsing -Uri $Release.Uri -Method Post -Body @{
        id=[string]$Release.DownloadId
        server_id=$mirror.Groups['id'].Value
    } -Headers $headers -WebSession $session -OutFile $Destination -TimeoutSec 300 -ErrorAction Stop
    if ((Get-TaC9ToolFileSha256 $Destination) -ne [string]$Release.Sha256) { throw 'The NVCleanstall SHA-256 did not match TechPowerUp.' }
    if (-not (Test-TaC9ToolPublisher -Path $Destination -PublisherPattern '(?:CN|O)=TechPowerUp LLC')) {
        throw 'The NVCleanstall package did not have a valid TechPowerUp code signature.'
    }
}

function Save-TaC9GitHubPackage {
    param($Release,[string]$Destination)
    [void](Assert-TaC9ToolHttpsHost -Uri $Release.Uri -AllowedHosts @('github.com'))
    Invoke-WebRequest -UseBasicParsing -Uri $Release.Uri -OutFile $Destination -Headers @{
        'User-Agent'=$script:TaC9ToolUpdaterUserAgent
        'Accept'='application/octet-stream'
    } -TimeoutSec 300 -ErrorAction Stop
    if ((Get-TaC9ToolFileSha256 $Destination) -ne [string]$Release.Sha256) { throw 'The NVIDIA Profile Inspector SHA-256 did not match GitHub release metadata.' }
}

function Expand-TaC9ToolArchive {
    param([string]$Archive,[string]$Destination,[string]$PackageRoot)
    $extractorRoot = Join-Path $PackageRoot 'Update\Extractor'
    $sevenZip = Join-Path $extractorRoot '7z.exe'
    $sevenZipDll = Join-Path $extractorRoot '7z.dll'
    if (-not (Test-Path -LiteralPath $sevenZip -PathType Leaf) -or -not (Test-Path -LiteralPath $sevenZipDll -PathType Leaf)) {
        throw 'The bundled TaC9 archive extractor is missing.'
    }
    if ((Get-TaC9ToolFileSha256 $sevenZip) -ne $script:TaC9ToolUpdaterSevenZipExeHash -or
        (Get-TaC9ToolFileSha256 $sevenZipDll) -ne $script:TaC9ToolUpdaterSevenZipDllHash) {
        throw 'The bundled TaC9 archive extractor failed its integrity check.'
    }
    New-Item -ItemType Directory -Force -Path $Destination | Out-Null
    $safeArchive = $Archive.Replace('"','')
    $safeDestination = $Destination.Replace('"','')
    $arguments = 'x -y -bb0 -bso0 -bsp0 -o"{0}" "{1}"' -f $safeDestination,$safeArchive
    $process = Start-Process -FilePath $sevenZip -ArgumentList $arguments -WorkingDirectory $extractorRoot -WindowStyle Hidden -Wait -PassThru -ErrorAction Stop
    if ($process.ExitCode -ne 0) { throw "Archive extraction failed with exit code $($process.ExitCode)." }
}

function Copy-TaC9ToolFolderContents {
    param([string]$Source,[string]$Destination)
    New-Item -ItemType Directory -Force -Path $Destination | Out-Null
    Get-ChildItem -LiteralPath $Source -Force -ErrorAction Stop | ForEach-Object {
        Copy-Item -LiteralPath $_.FullName -Destination (Join-Path $Destination $_.Name) -Recurse -Force -ErrorAction Stop
    }
}

function Get-TaC9IslcSettingsSnapshot {
    $snapshot = @{}
    if ([bool]$script:TaC9SkipUserSettingsImport) { return $snapshot }
    $desktop = [Environment]::GetFolderPath('Desktop')
    $roots = @(
        (Join-Path (Join-Path (Join-Path (Get-TaC9ToolsRoot) 'islc') 'Current') ''),
        (Join-Path $desktop 'TaC-_-9s Opti Folder\ISLC'),
        (Join-Path $env:LOCALAPPDATA 'Wagnardsoft\ISLC'),
        (Join-Path $env:APPDATA 'Wagnardsoft\ISLC')
    ) | Where-Object { -not [string]::IsNullOrWhiteSpace($_) -and (Test-Path -LiteralPath $_ -PathType Container) }
    foreach ($root in $roots) {
        Get-ChildItem -LiteralPath $root -File -ErrorAction SilentlyContinue | Where-Object {
            $_.Name -ieq 'config.json' -or $_.Extension -in @('.ini','.cfg','.xml')
        } | ForEach-Object {
            if (-not $snapshot.ContainsKey($_.Name)) {
                try { $snapshot[$_.Name] = [IO.File]::ReadAllBytes($_.FullName) } catch {}
            }
        }
    }
    return $snapshot
}

function Initialize-TaC9PersistentNpiProfile {
    param([string]$PackageRoot)
    $bundledFolder = Get-TaC9BundledToolFolder -ToolId 'npi' -PackageRoot $PackageRoot
    $bundled = Get-Item -LiteralPath (Join-Path $bundledFolder '621.24.txt') -ErrorAction Stop
    if (-not $bundled) { throw 'The bundled TaC9 NVIDIA profile was not found.' }

    $profileRoot = Join-Path (Get-TaC9ProfilesRoot) 'NVIDIA Profile Inspector'
    $active = Join-Path $profileRoot 'TaC9-Current-Profile.txt'
    $statePath = Join-Path $profileRoot 'profile-state.json'
    New-Item -ItemType Directory -Force -Path $profileRoot | Out-Null
    $bundledHash = Get-TaC9ToolFileSha256 $bundled.FullName
    $previousBundledHash = $null
    if (Test-Path -LiteralPath $statePath -PathType Leaf) {
        try { $previousBundledHash = [string](Get-Content -LiteralPath $statePath -Raw | ConvertFrom-Json).BundledHash } catch {}
    }

    $replace = -not (Test-Path -LiteralPath $active -PathType Leaf)
    if (-not $replace) {
        try {
            $activeHash = Get-TaC9ToolFileSha256 $active
            if ($activeHash -ne $bundledHash.ToUpperInvariant()) { $replace = $true }
        } catch {}
    }
    if ($replace) { Copy-Item -LiteralPath $bundled.FullName -Destination $active -Force }

    $state = [ordered]@{
        SchemaVersion = 1
        BundledHash = $bundledHash
        BundledFileName = $bundled.Name
        ActiveFile = $active
        UpdatedAt = (Get-Date).ToUniversalTime().ToString('o')
    }
    $tempState = "$statePath.$([guid]::NewGuid().ToString('N')).tmp"
    $state | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $tempState -Encoding UTF8
    Move-Item -LiteralPath $tempState -Destination $statePath -Force
    return [pscustomobject]@{ Path=$active; DisplayName=$bundled.Name; Sha256=(Get-TaC9ToolFileSha256 $active) }
}

function Commit-TaC9ToolDirectory {
    param([string]$ToolId,[string]$Candidate,[version]$ExpectedVersion,[string]$PackageRoot,$Release)
    $toolsRoot = Get-TaC9ToolsRoot
    $toolRoot = Join-Path $toolsRoot $ToolId
    $current = Join-Path $toolRoot 'Current'
    $previous = Join-Path $toolRoot 'Previous'
    New-Item -ItemType Directory -Force -Path $toolRoot | Out-Null
    if (-not (Test-TaC9ToolChildPath -Path $current -Parent $toolsRoot) -or -not (Test-TaC9ToolChildPath -Path $previous -Parent $toolsRoot)) {
        throw 'The TaC9 tool destination did not pass its path safety check.'
    }

    if (Test-Path -LiteralPath $previous) { Remove-TaC9ToolSafeTree -Path $previous -Parent $toolsRoot }
    $hadCurrent = Test-Path -LiteralPath $current -PathType Container
    try {
        if ($hadCurrent) { Move-Item -LiteralPath $current -Destination $previous -Force }
        Move-Item -LiteralPath $Candidate -Destination $current -Force
        $verified = Get-TaC9ToolExecutableInFolder -ToolId $ToolId -Folder $current
        if (-not $verified) { throw 'The committed tool executable could not be found.' }
        $verifiedVersion = Get-TaC9ToolExecutableVersion $verified.FullName
        if ($verifiedVersion -ne $ExpectedVersion) { throw "The committed version was $verifiedVersion instead of $ExpectedVersion." }

        $statePath = Join-Path $toolRoot 'state.json'
        $state = [ordered]@{
            SchemaVersion = $script:TaC9ToolUpdaterSchema
            ToolId = $ToolId
            Version = [string]$Release.VersionText
            PackageSha256 = if ($Release.Sha256) { [string]$Release.Sha256 } else { $null }
            SourceUri = [string]$Release.Uri
            Executable = $verified.FullName.Substring($current.Length).TrimStart('\')
            InstalledAt = (Get-Date).ToUniversalTime().ToString('o')
        }
        $tempState = "$statePath.$([guid]::NewGuid().ToString('N')).tmp"
        $state | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $tempState -Encoding UTF8
        Move-Item -LiteralPath $tempState -Destination $statePath -Force
        return $verified.FullName
    } catch {
        $commitError = $_.Exception.Message
        if (Test-Path -LiteralPath $current) { Remove-TaC9ToolSafeTree -Path $current -Parent $toolsRoot }
        if (Test-Path -LiteralPath $previous -PathType Container) { Move-Item -LiteralPath $previous -Destination $current -Force }
        throw "Tool replacement was rolled back: $commitError"
    }
}

function Install-TaC9ToolRelease {
    param($Release,[string]$PackageRoot)
    $toolsRoot = Get-TaC9ToolsRoot
    $stagingRoot = Join-Path $toolsRoot '_Staging'
    New-Item -ItemType Directory -Force -Path $stagingRoot | Out-Null
    $work = Join-Path $stagingRoot ("{0}-{1}" -f $Release.Id,[guid]::NewGuid().ToString('N'))
    $download = Join-Path $work ([string]$Release.FileName)
    $expanded = Join-Path $work 'Expanded'
    $candidate = Join-Path $work 'Candidate'
    New-Item -ItemType Directory -Force -Path $work | Out-Null

    try {
        switch ([string]$Release.PackageType) {
            'WagnardSfx' { Save-TaC9WagnardPackage -Release $Release -Destination $download }
            'TechPowerUpPost' { Save-TaC9NVCleanstallPackage -Release $Release -Destination $download }
            'Zip' { Save-TaC9GitHubPackage -Release $Release -Destination $download }
            default { throw "Unsupported tool package type: $($Release.PackageType)" }
        }

        switch ([string]$Release.Id) {
            'ddu' {
                Expand-TaC9ToolArchive -Archive $download -Destination $expanded -PackageRoot $PackageRoot
                $exe = Get-TaC9ToolExecutableInFolder -ToolId 'ddu' -Folder $expanded
                if (-not $exe) { throw 'The DDU executable was not found after extraction.' }
                if (-not (Test-TaC9ToolPublisher -Path $exe.FullName -PublisherPattern '(?:CN|O)=Wagnardsoft')) { throw 'The extracted DDU executable was not signed by Wagnardsoft.' }
                if ((Get-TaC9ToolExecutableVersion $exe.FullName) -ne $Release.Version) { throw 'The extracted DDU version did not match the official release.' }
                Copy-TaC9ToolFolderContents -Source $exe.Directory.FullName -Destination $candidate
                Get-ChildItem -LiteralPath $candidate -Recurse -File -Filter '*.pdb' -ErrorAction SilentlyContinue | Remove-Item -Force -ErrorAction SilentlyContinue

                $persistentSettings = Join-Path (Join-Path (Join-Path (Join-Path $toolsRoot 'ddu') 'Current') 'settings') 'Settings.xml'
                $bundledSettings = Join-Path (Get-TaC9BundledToolFolder -ToolId 'ddu' -PackageRoot $PackageRoot) 'settings\Settings.xml'
                $settingsSource = if (Test-Path -LiteralPath $persistentSettings -PathType Leaf) { $persistentSettings } elseif (Test-Path -LiteralPath $bundledSettings -PathType Leaf) { $bundledSettings } else { $null }
                if ($settingsSource) {
                    $settingsTarget = Join-Path $candidate 'settings\Settings.xml'
                    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $settingsTarget) | Out-Null
                    Copy-Item -LiteralPath $settingsSource -Destination $settingsTarget -Force
                }
            }
            'nvcleanstall' {
                if ((Get-TaC9ToolExecutableVersion $download) -ne $Release.Version) { throw 'The NVCleanstall executable version did not match the official release.' }
                New-Item -ItemType Directory -Force -Path $candidate | Out-Null
                Copy-Item -LiteralPath $download -Destination (Join-Path $candidate $Release.FileName) -Force
            }
            'islc' {
                $settingsSnapshot = Get-TaC9IslcSettingsSnapshot
                Expand-TaC9ToolArchive -Archive $download -Destination $expanded -PackageRoot $PackageRoot
                $exe = Get-TaC9ToolExecutableInFolder -ToolId 'islc' -Folder $expanded
                if (-not $exe) { throw 'The ISLC executable was not found after extraction.' }
                if (-not (Test-TaC9ToolPublisher -Path $exe.FullName -PublisherPattern '(?:CN|O)=Wagnardsoft')) { throw 'The extracted ISLC executable was not signed by Wagnardsoft.' }
                if ((Get-TaC9ToolExecutableVersion $exe.FullName) -ne $Release.Version) { throw 'The extracted ISLC version did not match the official release.' }
                Copy-TaC9ToolFolderContents -Source $exe.Directory.FullName -Destination $candidate
                Get-ChildItem -LiteralPath $candidate -Recurse -File -Filter '*.pdb' -ErrorAction SilentlyContinue | Remove-Item -Force -ErrorAction SilentlyContinue
                foreach ($entry in $settingsSnapshot.GetEnumerator()) {
                    try { [IO.File]::WriteAllBytes((Join-Path $candidate ([string]$entry.Key)), [byte[]]$entry.Value) } catch {}
                }
            }
            'npi' {
                New-Item -ItemType Directory -Force -Path $expanded | Out-Null
                Expand-Archive -LiteralPath $download -DestinationPath $expanded -Force
                $exe = Get-TaC9ToolExecutableInFolder -ToolId 'npi' -Folder $expanded
                if (-not $exe) { throw 'The NVIDIA Profile Inspector executable was not found after extraction.' }
                if ((Get-TaC9ToolExecutableVersion $exe.FullName) -ne $Release.Version) { throw 'The NVIDIA Profile Inspector executable version did not match the approved release.' }
                Copy-TaC9ToolFolderContents -Source $exe.Directory.FullName -Destination $candidate
                Get-ChildItem -LiteralPath $candidate -Recurse -File -Filter '*.pdb' -ErrorAction SilentlyContinue | Remove-Item -Force -ErrorAction SilentlyContinue
                [void](Initialize-TaC9PersistentNpiProfile -PackageRoot $PackageRoot)
            }
            default { throw "Unsupported TaC9 tool id: $($Release.Id)" }
        }

        $committed = Commit-TaC9ToolDirectory -ToolId $Release.Id -Candidate $candidate -ExpectedVersion $Release.Version -PackageRoot $PackageRoot -Release $Release
        return [pscustomobject]@{ Id=$Release.Id; Name=$Release.Name; Version=$Release.VersionText; Path=$committed; Success=$true; Message='Updated and verified.' }
    } finally {
        if (Test-Path -LiteralPath $work) {
            try { Remove-TaC9ToolSafeTree -Path $work -Parent $toolsRoot } catch {}
        }
    }
}

function Stop-TaC9ToolProcessesForUpdate {
    param([string]$ToolId)
    if ([bool]$script:TaC9SkipToolProcessStop) { return }
    $patterns = switch ($ToolId) {
        'ddu' { @('Display Driver Uninstaller','DDU') }
        'nvcleanstall' { @('NVCleanstall') }
        'islc' { @('Intelligent standby list cleaner ISLC','ISLC') }
        'npi' { @('nvidiaProfileInspector','nvidiaProfileInspectorDmW') }
    }
    if ($ToolId -in @('ddu','nvcleanstall')) {
        foreach ($name in $patterns) {
            if (Get-Process -Name $name -ErrorAction SilentlyContinue) { throw "$ToolId is currently open. Close it and check for updates again." }
        }
        return
    }
    foreach ($name in $patterns) { Get-Process -Name $name -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue }
    Start-Sleep -Milliseconds 250
}

function Set-TaC9ToolUpdateStatus {
    param([string]$Text)
    try {
        if ($script:TaC9AutoStatusLabel -and -not $script:TaC9AutoStatusLabel.IsDisposed) {
            $script:TaC9AutoStatusLabel.Text = $Text
            [System.Windows.Forms.Application]::DoEvents()
        }
    } catch {}
}

function Show-TaC9ToolUpdateMessage {
    param([string]$Text,[string]$Title='TaC9 Tool Updates',[string]$Icon='Information')
    [Windows.Forms.MessageBox]::Show($Text,$Title,'OK',$Icon) | Out-Null
}

function Invoke-TaC9ToolUpdateCheck {
    param(
        [string]$PackageRoot = $Root,
        [switch]$ForceInstall,
        [switch]$NonInteractive
    )
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    $script:TaC9ToolUpdaterWebCache = @{}
    New-Item -ItemType Directory -Force -Path (Get-TaC9ToolsRoot),(Get-TaC9ProfilesRoot) | Out-Null
    try { [void](Initialize-TaC9PersistentNpiProfile -PackageRoot $PackageRoot) } catch {}

    Set-TaC9ToolUpdateStatus 'Checking TaC9 app tools...'
    $catalog = Get-TaC9ToolReleaseCatalog
    $pending = New-Object 'Collections.Generic.List[object]'
    $currentLines = New-Object 'Collections.Generic.List[string]'
    foreach ($release in $catalog.Releases) {
        $installed = Get-TaC9InstalledToolInfo -ToolId $release.Id -PackageRoot $PackageRoot
        $currentLines.Add(("{0}: {1} -> {2}" -f $release.Name,$installed.VersionText,$release.VersionText))
        if ($ForceInstall -or $installed.Version -lt $release.Version) {
            $pending.Add([pscustomobject]@{ Release=$release; Installed=$installed })
        }
    }

    if ($pending.Count -eq 0) {
        Set-TaC9ToolUpdateStatus 'UP TO DATE'
        $message = "TaC9 $($script:TaC9AppVersion) and all verified app tools are current.`r`n`r`n" + ($currentLines -join "`r`n")
        if ($catalog.Errors.Count -gt 0) { $message += "`r`n`r`nChecks unavailable:`r`n" + ($catalog.Errors -join "`r`n") }
        if (-not $NonInteractive) { Show-TaC9ToolUpdateMessage -Text $message }
        return [pscustomobject]@{ Success=($catalog.Errors.Count -eq 0); Updated=@(); Pending=@(); Errors=$catalog.Errors; Current=$currentLines.ToArray() }
    }

    if (-not $NonInteractive) {
        $updateLines = $pending | ForEach-Object { "{0}: {1} -> {2}" -f $_.Release.Name,$_.Installed.VersionText,$_.Release.VersionText }
        $answer = [Windows.Forms.MessageBox]::Show(
            "Verified tool updates are available:`r`n`r`n$($updateLines -join "`r`n")`r`n`r`nInstall them now? Existing tool settings and the TaC9 NVIDIA profile will be preserved.",
            'TaC9 Tool Updates',
            [Windows.Forms.MessageBoxButtons]::YesNo,
            [Windows.Forms.MessageBoxIcon]::Question)
        if ($answer -ne [Windows.Forms.DialogResult]::Yes) {
            Set-TaC9ToolUpdateStatus 'Tool updates postponed'
            return [pscustomobject]@{ Success=$true; Updated=@(); Pending=$pending.ToArray(); Errors=$catalog.Errors; Current=$currentLines.ToArray() }
        }
    }

    $updated = New-Object 'Collections.Generic.List[object]'
    $errors = New-Object 'Collections.Generic.List[string]'
    foreach ($catalogError in $catalog.Errors) { $errors.Add($catalogError) }
    foreach ($item in $pending) {
        $release = $item.Release
        try {
            Set-TaC9ToolUpdateStatus ("Updating {0} {1}..." -f $release.Name,$release.VersionText)
            Stop-TaC9ToolProcessesForUpdate -ToolId $release.Id
            $result = Install-TaC9ToolRelease -Release $release -PackageRoot $PackageRoot
            $updated.Add($result)
        } catch {
            $errors.Add(("{0}: {1}" -f $release.Name,$_.Exception.Message))
        }
    }

    $success = $errors.Count -eq 0
    Set-TaC9ToolUpdateStatus $(if ($success) { 'TOOLS UPDATED' } else { 'TOOL UPDATE INCOMPLETE' })
    if (-not $NonInteractive) {
        $message = if ($updated.Count -gt 0) { "Updated and verified:`r`n" + (($updated | ForEach-Object { "$($_.Name) $($_.Version)" }) -join "`r`n") } else { 'No tool was replaced.' }
        if ($errors.Count -gt 0) { $message += "`r`n`r`nNot changed:`r`n" + ($errors -join "`r`n") }
        $icon = if ($success) { 'Information' } else { 'Warning' }
        Show-TaC9ToolUpdateMessage -Text $message -Icon $icon
    }
    return [pscustomobject]@{ Success=$success; Updated=$updated.ToArray(); Pending=$pending.ToArray(); Errors=$errors.ToArray(); Current=$currentLines.ToArray() }
}
# TAC9_VERIFIED_TOOL_UPDATER_END


$script:TaC9NvidiaDisplayTunerType = 'TaC9.Gpu.NvidiaDisplayTuner'

function Initialize-TaC9NvidiaDisplayTuner {
    if ($script:TaC9NvidiaDisplayTunerType -as [type]) { return }

    $source = @'
using System;
using System.ComponentModel;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;
using System.Windows.Automation;
using Microsoft.Win32;
using Microsoft.Win32.SafeHandles;

namespace TaC9.Gpu
{
    public sealed class NvidiaDisplayResult
    {
        public string DeviceName;
        public uint DisplayId;
        public int Width;
        public int Height;
        public int RefreshBefore;
        public int RefreshTarget;
        public int RefreshAfter;
        public int OutputBitsPerComponent;
        public bool OutputColorApplied;
        public bool OutputColorVerified;
        public string OutputColorStatus = "NotAttempted";
        public int? OutputColorCheckStatus;
        public int? OutputColorSetStatus;
        public int? OutputColorReadStatus;
        public int? OutputColorCheckVersion;
        public int? OutputColorSetVersion;
        public int? OutputColorReadVersion;
        public int? OutputColorActualFormat;
        public int? OutputColorActualRange;
        public int? OutputColorActualPolicy;
        public int? OutputColorActualBits;
        public int ScalingBefore;
        public int ScalingAfter;
        public int DigitalVibranceBefore;
        public int DigitalVibranceAfter;
        public int HueBefore;
        public int HueAfter;
        public readonly List<string> Applied = new List<string>();
        public readonly List<string> Warnings = new List<string>();
    }

    public sealed class NvidiaTuneResult
    {
        public bool DryRun;
        public string BackupPath;
        public bool PhysXAutoSelect;
        public readonly List<NvidiaDisplayResult> Displays = new List<NvidiaDisplayResult>();
        public readonly List<NvidiaScalingOverrideRecord> ScalingOverrides = new List<NvidiaScalingOverrideRecord>();
        public readonly List<string> Warnings = new List<string>();
    }

    public sealed class NvidiaScalingOverrideRecord
    {
        public string RegistryPath;
        public string DeviceName;
        public bool OverrideEnabled;
        public byte[] Before;
        public byte[] Target;
        public bool Changed;
        public bool Applied;
    }

    public static class NvidiaControlPanelUserSettings
    {
        private static readonly UIntPtr HkeyLocalMachine = new UIntPtr(0x80000002u);

        private const int ErrorSuccess = 0;
        private const int ErrorNotAllAssigned = 1300;
        private const int TokenAdjustPrivileges = 0x0020;
        private const int TokenQuery = 0x0008;
        private const int SePrivilegeEnabled = 0x00000002;
        private const int RegOptionBackupRestore = 0x00000004;
        private const int KeyQueryValue = 0x0001;
        private const int KeySetValue = 0x0002;
        private const int RegBinary = 3;
        private const uint ScalingOverrideFlag = 0x00000020;
        private const string ScalingDatabasePath = @"SYSTEM\CurrentControlSet\Services\nvlddmkm\State\DisplayDatabase";
        private sealed class ScalingTarget
        {
            public string DeviceName;
            public string RegistryKey;
            public bool OverrideEnabled;
        }
        private static List<ScalingTarget> _scalingTargets = new List<ScalingTarget>();
        private static List<string> _scalingTargetWarnings = new List<string>();
        private static HashSet<string> _unresolvedScalingSources = new HashSet<string>(StringComparer.OrdinalIgnoreCase);

        public static void SetScalingOverrideTargets(string[] sources, string[] monitorPaths, string[] edidHex, string[] customSources)
        {
            SetScalingOverrideTargets(sources, monitorPaths, edidHex, customSources, new string[0]);
        }

        public static void SetScalingOverrideTargets(string[] sources, string[] monitorPaths, string[] edidHex, string[] customSources, string[] protectedSources)
        {
            _scalingTargets = new List<ScalingTarget>();
            _scalingTargetWarnings = new List<string>();
            _unresolvedScalingSources = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            if (sources == null || monitorPaths == null || edidHex == null || sources.Length != monitorPaths.Length || sources.Length != edidHex.Length)
            {
                _scalingTargetWarnings.Add("Current monitor identities were unavailable; scaling override was preserved.");
                return;
            }
            HashSet<string> custom = new HashSet<string>(customSources ?? new string[0], StringComparer.OrdinalIgnoreCase);
            HashSet<string> protect = new HashSet<string>(protectedSources ?? new string[0], StringComparer.OrdinalIgnoreCase);
            if (custom.Contains("*") || protect.Contains("*"))
            {
                _scalingTargetWarnings.Add("Custom display detection was incomplete; scaling override was preserved on every monitor.");
                return;
            }
            Dictionary<string, ScalingTarget> identities = new Dictionary<string, ScalingTarget>(StringComparer.OrdinalIgnoreCase);
            HashSet<string> ambiguous = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            for (int i = 0; i < sources.Length; i++)
            {
                if (!string.IsNullOrWhiteSpace(sources[i]) && protect.Contains(sources[i]) && !custom.Contains(sources[i]))
                {
                    _unresolvedScalingSources.Add(sources[i]);
                    _scalingTargetWarnings.Add(sources[i] + ": custom display detection was incomplete; scaling override was preserved.");
                    continue;
                }
                string key;
                if (string.IsNullOrWhiteSpace(sources[i]) || !TryScalingDatabaseKey(monitorPaths[i], edidHex[i], out key))
                {
                    _scalingTargetWarnings.Add((sources[i] ?? "Display") + ": monitor identity could not be matched safely; scaling override was preserved.");
                    if (!string.IsNullOrWhiteSpace(sources[i])) _unresolvedScalingSources.Add(sources[i]);
                    continue;
                }
                bool enable = !custom.Contains(sources[i]) && !custom.Contains("*");
                ScalingTarget existing;
                if (identities.TryGetValue(key, out existing))
                {
                    ambiguous.Add(key);
                    _unresolvedScalingSources.Add(sources[i]);
                    _unresolvedScalingSources.Add(existing.DeviceName);
                    _scalingTargetWarnings.Add(sources[i] + ": more than one active monitor shares a scaling database identity; scaling override was preserved.");
                    continue;
                }
                identities.Add(key, new ScalingTarget { DeviceName = sources[i], RegistryKey = key, OverrideEnabled = enable });
            }
            foreach (KeyValuePair<string, ScalingTarget> item in identities)
                if (!ambiguous.Contains(item.Key)) _scalingTargets.Add(item.Value);
        }

        public static bool TryScalingDatabaseKey(string monitorPath, string edidHex, out string key)
        {
            key = null;
            if (string.IsNullOrWhiteSpace(monitorPath) || string.IsNullOrWhiteSpace(edidHex) || edidHex.Length < 256 || edidHex.Length % 2 != 0) return false;
            byte[] edid = new byte[128];
            for (int i = 0; i < edid.Length; i++)
                if (!byte.TryParse(edidHex.Substring(i * 2, 2), System.Globalization.NumberStyles.AllowHexSpecifier, System.Globalization.CultureInfo.InvariantCulture, out edid[i])) return false;
            byte[] header = new byte[] { 0, 255, 255, 255, 255, 255, 255, 0 };
            int sum = 0;
            for (int i = 0; i < 128; i++) sum += edid[i];
            for (int i = 0; i < header.Length; i++) if (edid[i] != header[i]) return false;
            if ((sum & 255) != 0 || edid[18] != 1) return false;
            int manufacturer = edid[8] << 8 | edid[9];
            int a = (manufacturer >> 10) & 31, b = (manufacturer >> 5) & 31, c = manufacturer & 31;
            if (a < 1 || a > 26 || b < 1 || b > 26 || c < 1 || c > 26) return false;
            string pnp = new string(new char[] { (char)(64 + a), (char)(64 + b), (char)(64 + c) }) + (edid[10] | edid[11] << 8).ToString("X4");
            if (monitorPath.Replace('\\', '#').IndexOf("#" + pnp + "#", StringComparison.OrdinalIgnoreCase) < 0) return false;
            string serial = null;
            for (int offset = 54; offset <= 108; offset += 18)
            {
                if (edid[offset] != 0 || edid[offset + 1] != 0 || edid[offset + 2] != 0 || edid[offset + 3] != 255 || edid[offset + 4] != 0) continue;
                string candidate = Encoding.ASCII.GetString(edid, offset + 5, 13).Trim(' ', '\r', '\n', '\0');
                if (candidate.Length == 0 || serial != null) return false;
                for (int j = 0; j < candidate.Length; j++)
                    if (candidate[j] < 32 || candidate[j] > 126 || candidate[j] == '\\' || candidate[j] == '/' || candidate[j] == '?') return false;
                serial = candidate;
            }
            if (string.IsNullOrEmpty(serial)) return false;
            key = pnp + serial + "_" + edid[16].ToString("X2") + "_" + (1990 + edid[17]).ToString("X4") + "_" + edid[127].ToString("X2");
            return true;
        }

        public static bool TryBuildScalingOverride(byte[] before, bool enable, out byte[] target)
        {
            target = null;
            // Observed NVIDIA 0x2DB records contain a 16-byte payload and a byte-sum checksum.
            // Accept only this verified format; preserve every other version unchanged.
            if (before == null || before.Length != 16 || BitConverter.ToUInt32(before, 0) != 0x2DB || BitConverter.ToUInt32(before, 4) != 16) return false;
            uint checksum = 0;
            for (int i = 0; i < 12; i++) checksum += before[i];
            if (BitConverter.ToUInt32(before, 12) != checksum) return false;
            target = (byte[])before.Clone();
            uint mode = BitConverter.ToUInt32(before, 8);
            uint selected = enable ? mode | ScalingOverrideFlag : mode & ~ScalingOverrideFlag;
            Array.Copy(BitConverter.GetBytes(selected), 0, target, 8, sizeof(uint));
            checksum = 0;
            for (int i = 0; i < 12; i++) checksum += target[i];
            Array.Copy(BitConverter.GetBytes(checksum), 0, target, 12, sizeof(uint));
            return true;
        }

        [StructLayout(LayoutKind.Sequential)]
        private struct Luid
        {
            public uint LowPart;
            public int HighPart;
        }

        [StructLayout(LayoutKind.Sequential)]
        private struct TokenPrivileges
        {
            public uint PrivilegeCount;
            public Luid Luid;
            public uint Attributes;
        }

        [DllImport("advapi32.dll", SetLastError = true)]
        private static extern bool OpenProcessToken(IntPtr processHandle, int desiredAccess, out IntPtr tokenHandle);

        [DllImport("advapi32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
        private static extern bool LookupPrivilegeValue(string systemName, string name, out Luid luid);

        [DllImport("advapi32.dll", SetLastError = true)]
        private static extern bool AdjustTokenPrivileges(
            IntPtr tokenHandle,
            bool disableAllPrivileges,
            ref TokenPrivileges newState,
            int bufferLength,
            IntPtr previousState,
            IntPtr returnLength);

        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern bool CloseHandle(IntPtr handle);

        [DllImport("kernel32.dll")]
        private static extern void SetLastError(uint errorCode);



        [DllImport("advapi32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
        private static extern int RegCreateKeyEx(
            UIntPtr key,
            string subKey,
            int reserved,
            string keyClass,
            int options,
            int desiredAccess,
            IntPtr securityAttributes,
            out SafeRegistryHandle result,
            out int disposition);

        [DllImport("advapi32.dll", EntryPoint = "RegSetValueExW", CharSet = CharSet.Unicode, SetLastError = true)]
        private static extern int RegSetValueExBinary(
            SafeRegistryHandle key,
            string valueName,
            int reserved,
            int type,
            byte[] data,
            int dataSize);

        [DllImport("advapi32.dll", SetLastError = true)]
        private static extern int RegFlushKey(SafeRegistryHandle key);

        private static void EnablePrivilege(string name)
        {
            IntPtr token;
            if (!OpenProcessToken(Process.GetCurrentProcess().Handle, TokenAdjustPrivileges | TokenQuery, out token))
            {
                throw new Win32Exception(Marshal.GetLastWin32Error(), "OpenProcessToken failed");
            }

            try
            {
                Luid luid;
                if (!LookupPrivilegeValue(null, name, out luid))
                {
                    throw new Win32Exception(Marshal.GetLastWin32Error(), "LookupPrivilegeValue failed");
                }

                TokenPrivileges privileges = new TokenPrivileges
                {
                    PrivilegeCount = 1,
                    Luid = luid,
                    Attributes = SePrivilegeEnabled
                };

                SetLastError(0);
                if (!AdjustTokenPrivileges(token, false, ref privileges, 0, IntPtr.Zero, IntPtr.Zero))
                {
                    throw new Win32Exception(Marshal.GetLastWin32Error(), "AdjustTokenPrivileges failed");
                }

                int status = Marshal.GetLastWin32Error();
                if (status == ErrorNotAllAssigned)
                {
                    throw new Win32Exception(status, "The process does not hold " + name);
                }
            }
            finally
            {
                CloseHandle(token);
            }
        }

        private static bool BytesEqual(byte[] left, byte[] right)
        {
            if (left == null || right == null || left.Length != right.Length) return false;
            for (int i = 0; i < left.Length; i++) if (left[i] != right[i]) return false;
            return true;
        }

        private static List<NvidiaScalingOverrideRecord> ReadScalingOverrideRecords(List<string> warnings)
        {
            Dictionary<string, byte[]> values = new Dictionary<string, byte[]>(StringComparer.OrdinalIgnoreCase);
            using (RegistryKey root = Registry.LocalMachine.OpenSubKey(ScalingDatabasePath, false))
            {
                if (root == null)
                {
                    warnings.Add("NVIDIA display database is unavailable; scaling override was not changed.");
                    return new List<NvidiaScalingOverrideRecord>();
                }
                foreach (ScalingTarget monitor in _scalingTargets)
                {
                    using (RegistryKey display = root.OpenSubKey(monitor.RegistryKey, false))
                    {
                        if (display != null) values[monitor.RegistryKey] = display.GetValue("ScalingConfig", null) as byte[];
                    }
                }
            }
            return PlanScalingOverrides(values, warnings);
        }

        public static List<NvidiaScalingOverrideRecord> PlanScalingOverrides(IDictionary<string, byte[]> values, List<string> warnings)
        {
            List<NvidiaScalingOverrideRecord> records = new List<NvidiaScalingOverrideRecord>();
            warnings.AddRange(_scalingTargetWarnings);
            if (_scalingTargets.Count == 0 && _scalingTargetWarnings.Count == 0)
                warnings.Add("Current monitor identities were unavailable; scaling override was preserved.");
            foreach (ScalingTarget monitor in _scalingTargets)
            {
                byte[] before;
                byte[] target;
                if (values == null || !values.TryGetValue(monitor.RegistryKey, out before) || before == null)
                {
                    warnings.Add(monitor.DeviceName + ": no matching NVIDIA scaling record was found; scaling override was preserved.");
                    continue;
                }
                if (!TryBuildScalingOverride(before, monitor.OverrideEnabled, out target))
                {
                    warnings.Add(monitor.DeviceName + ": unsupported NVIDIA ScalingConfig format or checksum was preserved.");
                    continue;
                }
                records.Add(new NvidiaScalingOverrideRecord
                {
                    RegistryPath = ScalingDatabasePath + "\\" + monitor.RegistryKey,
                    DeviceName = monitor.DeviceName, OverrideEnabled = monitor.OverrideEnabled,
                    Before = (byte[])before.Clone(), Target = target,
                    Changed = !BytesEqual(before, target), Applied = BytesEqual(before, target)
                });
            }
            return records;
        }

        public static bool ScalingOverrideComplete(string source, IList<NvidiaScalingOverrideRecord> records, bool dryRun)
        {
            if (string.IsNullOrWhiteSpace(source) || _unresolvedScalingSources.Contains(source)) return false;
            int expected = 0, verified = 0;
            foreach (ScalingTarget target in _scalingTargets)
                if (string.Equals(target.DeviceName, source, StringComparison.OrdinalIgnoreCase)) expected++;
            foreach (NvidiaScalingOverrideRecord record in records)
                if (string.Equals(record.DeviceName, source, StringComparison.OrdinalIgnoreCase) && (dryRun || record.Applied)) verified++;
            return expected > 0 && expected == verified;
        }

        private static void WriteProtectedBinary(string subKey, string valueName, byte[] value)
        {
            SafeRegistryHandle key;
            int disposition;
            int createStatus = RegCreateKeyEx(
                HkeyLocalMachine,
                subKey,
                0,
                null,
                RegOptionBackupRestore,
                KeyQueryValue | KeySetValue,
                IntPtr.Zero,
                out key,
                out disposition);
            if (createStatus != ErrorSuccess)
            {
                throw new Win32Exception(createStatus, "RegCreateKeyEx failed for NVIDIA ScalingConfig");
            }

            using (key)
            {
                int setStatus = RegSetValueExBinary(key, valueName, 0, RegBinary, value, value.Length);
                if (setStatus != ErrorSuccess)
                {
                    throw new Win32Exception(setStatus, "RegSetValueEx failed for NVIDIA ScalingConfig");
                }
                int flushStatus = RegFlushKey(key);
                if (flushStatus != ErrorSuccess)
                {
                    throw new Win32Exception(flushStatus, "RegFlushKey failed for NVIDIA ScalingConfig");
                }
            }
        }

        public static List<NvidiaScalingOverrideRecord> GetScalingOverrideRecords(List<string> warnings)
        {
            return ReadScalingOverrideRecords(warnings);
        }

        public static List<NvidiaScalingOverrideRecord> EnableScalingOverride(bool dryRun, List<string> warnings)
        {
            List<NvidiaScalingOverrideRecord> records = ReadScalingOverrideRecords(warnings);
            if (dryRun) return records;

            bool needsWrite = false;
            for (int i = 0; i < records.Count; i++) if (records[i].Changed) needsWrite = true;
            if (needsWrite)
            {
                EnablePrivilege("SeBackupPrivilege");
                EnablePrivilege("SeRestorePrivilege");
            }

            for (int i = 0; i < records.Count; i++)
            {
                NvidiaScalingOverrideRecord record = records[i];
                if (!record.Changed) continue;
                try
                {
                    using (RegistryKey current = Registry.LocalMachine.OpenSubKey(record.RegistryPath, false))
                    {
                        byte[] value = current == null ? null : current.GetValue("ScalingConfig", null) as byte[];
                        if (!BytesEqual(value, record.Before)) throw new InvalidOperationException("The monitor's scaling settings changed during this operation; its current value was preserved.");
                    }
                    WriteProtectedBinary(record.RegistryPath, "ScalingConfig", record.Target);
                    using (RegistryKey verify = Registry.LocalMachine.OpenSubKey(record.RegistryPath, false))
                    {
                        byte[] saved = verify == null ? null : verify.GetValue("ScalingConfig", null) as byte[];
                        if (!BytesEqual(saved, record.Target))
                        {
                            throw new InvalidOperationException("NVIDIA did not retain the scaling override value.");
                        }
                    }
                    record.Applied = true;
                }
                catch (Exception ex)
                {
                    warnings.Add(record.RegistryPath + ": scaling override could not be saved: " + ex.Message);
                }
            }
            return records;
        }

    }

    public static class NvidiaDisplayTuner
    {
        private const int NvApiOk = 0;
        private const uint AttachedToDesktop = 0x00000001;
        private const int EnumCurrentSettings = -1;
        private const uint DmBitsPerPel = 0x00040000;
        private const uint DmPelsWidth = 0x00080000;
        private const uint DmPelsHeight = 0x00100000;
        private const uint DmDisplayFlags = 0x00200000;
        private const uint DmDisplayFrequency = 0x00400000;
        private const uint DmInterlaced = 0x00000002;
        private const uint CdsUpdateRegistry = 0x00000001;
        private const uint CdsTest = 0x00000002;
        private const int DispChangeSuccessful = 0;
        private const int DispChangeRestart = 1;
        private const uint ColorVersion5 = 0x00050018;
        private const uint DvcVersion1 = 0x00010014;
        private const uint HueVersion1 = 0x0001000C;
        private const uint GammaVersion1 = 0x00013008;
        private const uint PathVersion2 = 0x00020030;
        private const uint AdvancedTargetVersion1 = 0x00010080;
        private const uint DisplayConfigValidateOnly = 0x00000001;
        private const uint DisplayConfigSaveToPersistence = 0x00000002;
        private const uint DisplayConfigDriverReloadAllowed = 0x00000004;
        private const int DisplayNoScaling = 7;
        private const int DisplayFullScreenScaling = 1;

        [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
        private struct DisplayDevice
        {
            public int cb;
            [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string DeviceName;
            [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)] public string DeviceString;
            public uint StateFlags;
            [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)] public string DeviceID;
            [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)] public string DeviceKey;
        }

        [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
        private struct DevMode
        {
            [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string dmDeviceName;
            public short dmSpecVersion;
            public short dmDriverVersion;
            public short dmSize;
            public short dmDriverExtra;
            public uint dmFields;
            public int dmPositionX;
            public int dmPositionY;
            public uint dmDisplayOrientation;
            public uint dmDisplayFixedOutput;
            public short dmColor;
            public short dmDuplex;
            public short dmYResolution;
            public short dmTTOption;
            public short dmCollate;
            [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string dmFormName;
            public short dmLogPixels;
            public uint dmBitsPerPel;
            public uint dmPelsWidth;
            public uint dmPelsHeight;
            public uint dmDisplayFlags;
            public uint dmDisplayFrequency;
            public uint dmICMMethod;
            public uint dmICMIntent;
            public uint dmMediaType;
            public uint dmDitherType;
            public uint dmReserved1;
            public uint dmReserved2;
            public uint dmPanningWidth;
            public uint dmPanningHeight;
        }

        [StructLayout(LayoutKind.Explicit, Size = 24)]
        private struct ColorData
        {
            [FieldOffset(0)] public uint Version;
            [FieldOffset(4)] public ushort Size;
            [FieldOffset(6)] public byte Command;
            [FieldOffset(8)] public byte ColorFormat;
            [FieldOffset(9)] public byte Colorimetry;
            [FieldOffset(10)] public byte DynamicRange;
            [FieldOffset(12)] public int BitsPerComponent;
            [FieldOffset(16)] public int SelectionPolicy;
            [FieldOffset(20)] public int DesktopDepth;
        }

        [StructLayout(LayoutKind.Sequential, Pack = 8)]
        private struct DvcInfo
        {
            public uint Version;
            public int CurrentLevel;
            public int MinimumLevel;
            public int MaximumLevel;
            public int DefaultLevel;
        }

        [StructLayout(LayoutKind.Sequential, Pack = 8)]
        private struct HueInfo
        {
            public uint Version;
            public int CurrentAngle;
            public int DefaultAngle;
        }

        [StructLayout(LayoutKind.Sequential, Pack = 8)]
        private struct GammaCorrection
        {
            public uint Version;
            [MarshalAs(UnmanagedType.ByValArray, SizeConst = 3072)] public float[] Ramp;
            public uint Unknown;
        }

        [StructLayout(LayoutKind.Explicit, Size = 48)]
        private struct PathInfoV2
        {
            [FieldOffset(0)] public uint Version;
            [FieldOffset(4)] public uint SourceId;
            [FieldOffset(8)] public uint TargetInfoCount;
            [FieldOffset(16)] public IntPtr TargetInfo;
            [FieldOffset(24)] public IntPtr SourceModeInfo;
            [FieldOffset(32)] public uint Reserved;
            [FieldOffset(40)] public IntPtr OsAdapterId;
        }

        [StructLayout(LayoutKind.Explicit, Size = 24)]
        private struct PathTargetInfoV2
        {
            [FieldOffset(0)] public uint DisplayId;
            [FieldOffset(8)] public IntPtr Details;
            [FieldOffset(16)] public uint TargetId;
        }

        [UnmanagedFunctionPointer(CallingConvention.Cdecl)] private delegate int InitializeDelegate();
        [UnmanagedFunctionPointer(CallingConvention.Cdecl)] private delegate int GetDisplayIdByNameDelegate([MarshalAs(UnmanagedType.LPStr)] string name, out uint displayId);
        [UnmanagedFunctionPointer(CallingConvention.Cdecl)] private delegate int GetDisplayHandleDelegate(uint displayId, out IntPtr displayHandle);
        [UnmanagedFunctionPointer(CallingConvention.Cdecl)] private delegate int ColorControlDelegate(uint displayId, ref ColorData data);
        [UnmanagedFunctionPointer(CallingConvention.Cdecl)] private delegate int GetDvcDelegate(IntPtr displayHandle, uint outputId, ref DvcInfo info);
        [UnmanagedFunctionPointer(CallingConvention.Cdecl)] private delegate int SetDvcDelegate(IntPtr displayHandle, uint outputId, ref DvcInfo info);
        [UnmanagedFunctionPointer(CallingConvention.Cdecl)] private delegate int GetHueDelegate(IntPtr displayHandle, uint outputId, ref HueInfo info);
        [UnmanagedFunctionPointer(CallingConvention.Cdecl)] private delegate int SetHueDelegate(IntPtr displayHandle, uint outputId, int angle);
        [UnmanagedFunctionPointer(CallingConvention.Cdecl)] private delegate int SetGammaDelegate(uint displayId, ref GammaCorrection gamma);
        [UnmanagedFunctionPointer(CallingConvention.Cdecl)] private delegate int GetLuidDelegate(uint displayId, uint version, out Guid luid);
        [UnmanagedFunctionPointer(CallingConvention.Cdecl)] private delegate int GetDisplayConfigDelegate(ref uint pathCount, IntPtr pathInfo);
        [UnmanagedFunctionPointer(CallingConvention.Cdecl)] private delegate int SetDisplayConfigDelegate(uint pathCount, IntPtr pathInfo, uint flags);

        [DllImport("nvapi64.dll", EntryPoint = "nvapi_QueryInterface", CallingConvention = CallingConvention.Cdecl)]
        private static extern IntPtr QueryInterface64(uint id);

        [DllImport("nvapi.dll", EntryPoint = "nvapi_QueryInterface", CallingConvention = CallingConvention.Cdecl)]
        private static extern IntPtr QueryInterface32(uint id);

        [DllImport("user32.dll", CharSet = CharSet.Unicode)]
        private static extern bool EnumDisplayDevices(string device, uint index, ref DisplayDevice displayDevice, uint flags);

        [DllImport("user32.dll", EntryPoint = "EnumDisplaySettingsExW", CharSet = CharSet.Unicode)]
        private static extern bool NativeEnumDisplaySettingsEx(string deviceName, int modeNum, ref DevMode devMode, uint flags);

        [DllImport("user32.dll", EntryPoint = "ChangeDisplaySettingsExW", CharSet = CharSet.Unicode)]
        private static extern int NativeChangeDisplaySettingsEx(string deviceName, ref DevMode devMode, IntPtr hwnd, uint flags, IntPtr lParam);

        private delegate bool EnumDisplaySettingsDelegate(string deviceName, int modeNum, ref DevMode devMode, uint flags);
        private delegate int ChangeDisplaySettingsDelegate(string deviceName, ref DevMode devMode, IntPtr hwnd, uint flags, IntPtr lParam);
        private static EnumDisplaySettingsDelegate _enumDisplaySettings = NativeEnumDisplaySettingsEx;
        private static ChangeDisplaySettingsDelegate _changeDisplaySettings = NativeChangeDisplaySettingsEx;

        private static bool EnumDisplaySettingsEx(string deviceName, int modeNum, ref DevMode devMode, uint flags)
        {
            return _enumDisplaySettings(deviceName, modeNum, ref devMode, flags);
        }

        private static int ChangeDisplaySettingsEx(string deviceName, ref DevMode devMode, IntPtr hwnd, uint flags, IntPtr lParam)
        {
            return _changeDisplaySettings(deviceName, ref devMode, hwnd, flags, lParam);
        }

        private sealed class DisplayContext
        {
            public NvidiaDisplayResult Result;
            public IntPtr DisplayHandle;
            public DevMode CurrentMode;
            public DevMode TargetMode;
            public readonly List<DevMode> RefreshCandidates = new List<DevMode>();
            public ColorData ColorBefore;
            public bool HasColorBefore;
            public DvcInfo DvcBefore;
            public bool HasDvcBefore;
            public HueInfo HueBefore;
            public bool HasHueBefore;
            public uint Luid;
            public int[] GammaRegistryBefore;
        }

        private sealed class DisplayConfigBuffer : IDisposable
        {
            public uint Count;
            public IntPtr Paths;
            public readonly List<IntPtr> Targets = new List<IntPtr>();
            public readonly List<IntPtr> Details = new List<IntPtr>();
            public readonly List<IntPtr> Sources = new List<IntPtr>();

            public void Dispose()
            {
                for (int i = 0; i < Details.Count; i++) Marshal.FreeHGlobal(Details[i]);
                for (int i = 0; i < Targets.Count; i++) Marshal.FreeHGlobal(Targets[i]);
                for (int i = 0; i < Sources.Count; i++) Marshal.FreeHGlobal(Sources[i]);
                if (Paths != IntPtr.Zero) Marshal.FreeHGlobal(Paths);
                Paths = IntPtr.Zero;
            }
        }

        private static InitializeDelegate _initialize;
        private static GetDisplayIdByNameDelegate _getDisplayIdByName;
        private static GetDisplayHandleDelegate _getDisplayHandle;
        private static ColorControlDelegate _colorControl;
        private static GetDvcDelegate _getDvc;
        private static SetDvcDelegate _setDvc;
        private static GetHueDelegate _getHue;
        private static SetHueDelegate _setHue;
        private static SetGammaDelegate _setGamma;
        private static GetLuidDelegate _getLuid;
        private static GetDisplayConfigDelegate _getDisplayConfig;
        private static SetDisplayConfigDelegate _setDisplayConfig;

        private static IntPtr Query(uint id)
        {
            return Environment.Is64BitProcess ? QueryInterface64(id) : QueryInterface32(id);
        }

        private static T Load<T>(uint id, bool required) where T : class
        {
            IntPtr pointer = Query(id);
            if (pointer == IntPtr.Zero)
            {
                if (required) throw new InvalidOperationException("Required NVIDIA API 0x" + id.ToString("X8") + " is unavailable.");
                return null;
            }
            return Marshal.GetDelegateForFunctionPointer(pointer, typeof(T)) as T;
        }

        private static void InitializeNvApi()
        {
            if (_initialize != null) return;
            _initialize = Load<InitializeDelegate>(0x0150E828, true);
            int status = _initialize();
            if (status != NvApiOk) throw new InvalidOperationException("NvAPI initialization failed with status " + status + ".");
            _getDisplayIdByName = Load<GetDisplayIdByNameDelegate>(0xAE457190, true);
            _getDisplayHandle = Load<GetDisplayHandleDelegate>(0x96437923, false);
            _colorControl = Load<ColorControlDelegate>(0x92F9D80D, false);
            _getDvc = Load<GetDvcDelegate>(0x0E45002D, false);
            _setDvc = Load<SetDvcDelegate>(0x4A82C2B1, false);
            _getHue = Load<GetHueDelegate>(0x95B64341, false);
            _setHue = Load<SetHueDelegate>(0xF5A0F22C, false);
            _setGamma = Load<SetGammaDelegate>(0x7082A053, false);
            _getLuid = Load<GetLuidDelegate>(0xD4A859F2, false);
            _getDisplayConfig = Load<GetDisplayConfigDelegate>(0x11ABCCF8, false);
            _setDisplayConfig = Load<SetDisplayConfigDelegate>(0x5D8CF8DE, false);
        }

        private static DevMode NewDevMode()
        {
            DevMode mode = new DevMode();
            mode.dmDeviceName = String.Empty;
            mode.dmFormName = String.Empty;
            mode.dmSize = (short)Marshal.SizeOf(typeof(DevMode));
            return mode;
        }

        private static bool SameRefreshModeShape(DevMode candidate, DevMode current)
        {
            return candidate.dmPelsWidth == current.dmPelsWidth && candidate.dmPelsHeight == current.dmPelsHeight
                && candidate.dmBitsPerPel == current.dmBitsPerPel
                && candidate.dmDisplayOrientation == current.dmDisplayOrientation
                && (candidate.dmDisplayFlags & DmInterlaced) == (current.dmDisplayFlags & DmInterlaced);
        }

        private static List<DevMode> GetRefreshCandidates(string deviceName, DevMode current)
        {
            List<DevMode> candidates = new List<DevMode>();
            HashSet<uint> rates = new HashSet<uint>();
            for (int modeIndex = 0; modeIndex < 8192; modeIndex++)
            {
                DevMode candidate = NewDevMode();
                if (!EnumDisplaySettingsEx(deviceName, modeIndex, ref candidate, 0)) break;
                if (!SameRefreshModeShape(candidate, current)) continue;
                uint refresh = candidate.dmDisplayFrequency;
                if (refresh <= current.dmDisplayFrequency || refresh > 1000 || !rates.Add(refresh)) continue;
                candidates.Add(candidate);
            }
            candidates.Sort(delegate(DevMode left, DevMode right) { return right.dmDisplayFrequency.CompareTo(left.dmDisplayFrequency); });
            return candidates;
        }

        private static List<DisplayContext> EnumerateNvidiaDisplays(NvidiaTuneResult result)
        {
            List<DisplayContext> displays = new List<DisplayContext>();
            for (uint index = 0; index < 64; index++)
            {
                DisplayDevice device = new DisplayDevice();
                device.cb = Marshal.SizeOf(typeof(DisplayDevice));
                if (!EnumDisplayDevices(null, index, ref device, 0)) break;
                if ((device.StateFlags & AttachedToDesktop) == 0 || String.IsNullOrEmpty(device.DeviceName)) continue;

                uint displayId;
                if (_getDisplayIdByName(device.DeviceName, out displayId) != NvApiOk || displayId == 0) continue;

                DevMode current = NewDevMode();
                if (!EnumDisplaySettingsEx(device.DeviceName, EnumCurrentSettings, ref current, 0))
                {
                    result.Warnings.Add(device.DeviceName + ": Windows did not return the current display mode.");
                    continue;
                }

                List<DevMode> candidates = GetRefreshCandidates(device.DeviceName, current);
                DevMode target = candidates.Count > 0 ? candidates[0] : current;
                int bestRefresh = (int)target.dmDisplayFrequency;

                NvidiaDisplayResult displayResult = new NvidiaDisplayResult();
                displayResult.DeviceName = device.DeviceName;
                displayResult.DisplayId = displayId;
                displayResult.Width = (int)current.dmPelsWidth;
                displayResult.Height = (int)current.dmPelsHeight;
                displayResult.RefreshBefore = (int)current.dmDisplayFrequency;
                displayResult.RefreshTarget = bestRefresh;
                displayResult.RefreshAfter = (int)current.dmDisplayFrequency;
                displayResult.OutputBitsPerComponent = 0;
                displayResult.ScalingBefore = -1;
                displayResult.ScalingAfter = -1;
                displayResult.DigitalVibranceBefore = -1;
                displayResult.DigitalVibranceAfter = -1;
                displayResult.HueBefore = -1;
                displayResult.HueAfter = -1;

                DisplayContext context = new DisplayContext();
                context.Result = displayResult;
                context.CurrentMode = current;
                context.TargetMode = target;
                context.RefreshCandidates.AddRange(candidates);
                if (_getDisplayHandle != null) _getDisplayHandle(displayId, out context.DisplayHandle);
                try { CaptureColorState(context); }
                catch (Exception ex) { displayResult.Warnings.Add("Reading existing display color: " + ex.Message); }
                result.Displays.Add(displayResult);
                displays.Add(context);
            }
            return displays;
        }

        private static void CaptureColorState(DisplayContext context)
        {
            if (_colorControl != null)
            {
                ColorData color = NewColorData(1, 0);
                if (_colorControl(context.Result.DisplayId, ref color) == NvApiOk)
                {
                    context.ColorBefore = color;
                    context.HasColorBefore = true;
                }
            }

            if (context.DisplayHandle != IntPtr.Zero && _getDvc != null)
            {
                DvcInfo info = new DvcInfo();
                info.Version = DvcVersion1;
                if (_getDvc(context.DisplayHandle, 0, ref info) == NvApiOk)
                {
                    context.DvcBefore = info;
                    context.HasDvcBefore = true;
                    context.Result.DigitalVibranceBefore = info.CurrentLevel;
                }
            }

            if (context.DisplayHandle != IntPtr.Zero && _getHue != null)
            {
                HueInfo info = new HueInfo();
                info.Version = HueVersion1;
                if (_getHue(context.DisplayHandle, 0, ref info) == NvApiOk)
                {
                    context.HueBefore = info;
                    context.HasHueBefore = true;
                    context.Result.HueBefore = info.CurrentAngle;
                }
            }

            if (_getLuid != null)
            {
                Guid guid;
                if (_getLuid(context.Result.DisplayId, 1, out guid) == NvApiOk)
                {
                    byte[] bytes = guid.ToByteArray();
                    context.Luid = BitConverter.ToUInt32(bytes, 4) ^ 0xF0000000;
                    context.GammaRegistryBefore = ReadGammaRegistry(context.Luid);
                }
            }
        }

        private static ColorData NewColorData(byte command, int bitsPerComponent)
        {
            ColorData data = new ColorData();
            data.Version = ColorVersion5;
            data.Size = 24;
            data.Command = command;
            data.ColorFormat = 0;
            data.Colorimetry = 0;
            data.DynamicRange = 0;
            data.BitsPerComponent = bitsPerComponent;
            data.SelectionPolicy = 0;
            data.DesktopDepth = 0;
            return data;
        }

        private static int[] ReadGammaRegistry(uint luid)
        {
            int[] values = new int[10];
            for (int i = 0; i < values.Length; i++) values[i] = -1;
            if (luid == 0) return values;
            string path = "Software\\NVIDIA Corporation\\Global\\NVTweak\\Devices\\" + luid + "-0\\Color";
            using (RegistryKey key = Registry.CurrentUser.OpenSubKey(path, false))
            {
                if (key == null) return values;
                for (int i = 0; i < 9; i++)
                {
                    object value = key.GetValue((3538946 + i).ToString(), null);
                    if (value != null) values[i] = Convert.ToInt32(value);
                }
                object gammaSet = key.GetValue("NvCplGammaSet", null);
                if (gammaSet != null) values[9] = Convert.ToInt32(gammaSet);
            }
            return values;
        }

        private static void WriteGammaRegistry(uint luid, int brightness, int contrast, int gamma)
        {
            if (luid == 0) return;
            string path = "Software\\NVIDIA Corporation\\Global\\NVTweak\\Devices\\" + luid + "-0\\Color";
            using (RegistryKey key = Registry.CurrentUser.CreateSubKey(path))
            {
                for (int i = 0; i < 3; i++) key.SetValue((3538946 + i).ToString(), brightness, RegistryValueKind.DWord);
                for (int i = 3; i < 6; i++) key.SetValue((3538946 + i).ToString(), contrast, RegistryValueKind.DWord);
                for (int i = 6; i < 9; i++) key.SetValue((3538946 + i).ToString(), gamma, RegistryValueKind.DWord);
                key.SetValue("NvCplGammaSet", 1, RegistryValueKind.DWord);
            }
        }

        private static float CalculateGammaPoint(int index, float brightness, float contrast, float gamma)
        {
            double normalizedContrast = (contrast - 100.0) / 100.0;
            double centered = ((double)index / 1023.0) - 0.5;
            double adjusted = normalizedContrast <= 0.0
                ? (normalizedContrast + 1.0) * centered
                : centered / (1.0 - normalizedContrast);
            double level = ((brightness - 100.0) / 100.0) + adjusted + 0.5;
            level = Math.Max(0.0, Math.Min(1.0, level));
            double exponent = 100.0 / gamma;
            return (float)Math.Max(0.0, Math.Min(1.0, Math.Pow(level, exponent)));
        }

        private static bool ApplyGamma(DisplayContext context, int brightness, int contrast, int gamma)
        {
            WriteGammaRegistry(context.Luid, brightness, contrast, gamma);
            if (_setGamma == null) return false;
            GammaCorrection correction = new GammaCorrection();
            correction.Version = GammaVersion1;
            correction.Unknown = 1;
            correction.Ramp = new float[3072];
            for (int index = 0; index < 1024; index++)
            {
                float value = CalculateGammaPoint(index, brightness, contrast, gamma);
                int start = index * 3;
                correction.Ramp[start] = value;
                correction.Ramp[start + 1] = value;
                correction.Ramp[start + 2] = value;
            }
            return _setGamma(context.Result.DisplayId, ref correction) == NvApiOk;
        }

        private static HashSet<string> _preservedRefreshSources = new HashSet<string>(StringComparer.OrdinalIgnoreCase);

        public static void SetPreservedRefreshSources(string[] sources)
        {
            _preservedRefreshSources = new HashSet<string>(sources ?? new string[0], StringComparer.OrdinalIgnoreCase);
        }

        private static void ApplyRefresh(DisplayContext context, bool dryRun)
        {
            NvidiaDisplayResult result = context.Result;
            try
            {
                result.RefreshAfter = result.RefreshBefore;
                if (_preservedRefreshSources.Contains(result.DeviceName) || _preservedRefreshSources.Contains("*"))
                {
                    result.RefreshTarget = result.RefreshBefore;
                    result.Applied.Add("Automatic refresh adjustment skipped to keep the selected display mode.");
                    return;
                }
                if (context.RefreshCandidates.Count == 0)
                {
                    result.Applied.Add("Resolution preserved at " + result.Width + "x" + result.Height + "; refresh already " + result.RefreshBefore + " Hz.");
                    return;
                }
                if (dryRun)
                {
                    result.Applied.Add("Would preserve " + result.Width + "x" + result.Height + " and try compatible refresh rates up to " + result.RefreshTarget + " Hz.");
                    return;
                }

                DevMode before = NewDevMode();
                if (!EnumDisplaySettingsEx(result.DeviceName, EnumCurrentSettings, ref before, 0))
                {
                    result.Warnings.Add("Windows could not read the active mode before the refresh change; existing settings were kept.");
                    return;
                }
                result.RefreshAfter = (int)before.dmDisplayFrequency;
                if (!SameRefreshModeShape(before, context.CurrentMode))
                {
                    result.Warnings.Add("The display mode changed during setup; its current resolution and refresh were kept.");
                    return;
                }

                List<string> rejected = new List<string>();
                for (int index = 0; index < context.RefreshCandidates.Count; index++)
                {
                    DevMode mode = context.RefreshCandidates[index];
                    if (!SameRefreshModeShape(mode, before) || mode.dmDisplayFrequency <= before.dmDisplayFrequency) continue;
                    uint requestedRefresh = mode.dmDisplayFrequency;
                    mode.dmFields = DmPelsWidth | DmPelsHeight | DmBitsPerPel | DmDisplayFlags | DmDisplayFrequency;
                    // Keep orientation and monitor placement untouched. These
                    // fields are not part of this refresh-only request.
                    mode.dmDisplayOrientation = 0;
                    mode.dmDisplayFixedOutput = 0;
                    int testStatus = ChangeDisplaySettingsEx(result.DeviceName, ref mode, IntPtr.Zero, CdsTest, IntPtr.Zero);
                    if (testStatus != DispChangeSuccessful)
                    {
                        rejected.Add(requestedRefresh + " Hz TEST=" + testStatus);
                        continue;
                    }
                    int setStatus = ChangeDisplaySettingsEx(result.DeviceName, ref mode, IntPtr.Zero, CdsUpdateRegistry, IntPtr.Zero);
                    if (setStatus != DispChangeSuccessful && setStatus != DispChangeRestart)
                    {
                        rejected.Add(requestedRefresh + " Hz SET=" + setStatus);
                        continue;
                    }

                    result.RefreshTarget = (int)requestedRefresh;
                    DevMode active = NewDevMode();
                    bool read = EnumDisplaySettingsEx(result.DeviceName, EnumCurrentSettings, ref active, 0);
                    if (read) result.RefreshAfter = (int)active.dmDisplayFrequency;
                    if (setStatus == DispChangeRestart)
                    {
                        result.Warnings.Add("Windows saved " + requestedRefresh + " Hz; restart Windows to activate it. The active refresh was not assumed to change.");
                        return;
                    }
                    if (!read)
                    {
                        result.Warnings.Add("Windows accepted " + requestedRefresh + " Hz, but its active mode could not be read back.");
                        return;
                    }
                    if (!SameRefreshModeShape(active, before) || active.dmDisplayFrequency != requestedRefresh)
                    {
                        result.Warnings.Add("Windows accepted " + requestedRefresh + " Hz, but reported " + active.dmPelsWidth + "x" + active.dmPelsHeight + " at " + active.dmDisplayFrequency + " Hz afterward.");
                        return;
                    }
                    result.Applied.Add("Resolution preserved at " + result.Width + "x" + result.Height + "; active refresh is " + result.RefreshAfter + " Hz." + (rejected.Count > 0 ? " Higher listed modes were unavailable (" + String.Join(", ", rejected.ToArray()) + ")." : ""));
                    return;
                }
                if (rejected.Count > 0)
                    result.Warnings.Add("Windows could not apply a higher compatible refresh (" + String.Join(", ", rejected.ToArray()) + "); the current mode was kept.");
                else
                    result.Applied.Add("Resolution preserved; the active " + result.RefreshAfter + " Hz refresh was kept.");
            }
            catch (Exception ex)
            {
                result.Warnings.Add("Refresh setup for " + result.DeviceName + " could not finish: " + ex.Message);
            }
        }

        private static void ApplyRefreshSources(List<DisplayContext> displays, bool dryRun)
        {
            Dictionary<string, DisplayContext> sources = new Dictionary<string, DisplayContext>(StringComparer.OrdinalIgnoreCase);
            for (int index = 0; index < displays.Count; index++)
            {
                DisplayContext context = displays[index];
                DisplayContext existing;
                if (sources.TryGetValue(context.Result.DeviceName, out existing))
                {
                    context.Result.RefreshAfter = existing.Result.RefreshAfter;
                    context.Result.RefreshTarget = existing.Result.RefreshTarget;
                    context.Result.Applied.Add("Refresh follows the shared Windows display source " + context.Result.DeviceName + ".");
                    continue;
                }
                sources[context.Result.DeviceName] = context;
                ApplyRefresh(context, dryRun);
            }
        }

        private static int CallCompatibleColorControl(uint displayId, ref ColorData data, out int structureVersion)
        {
            // V4 retains the user color-selection policy. Earlier versions do not.
            // Keep the original request because a failed driver call can mutate it.
            ColorData request = data;
            request.Version = ColorVersion5;
            request.Size = 24;
            data = request;
            structureVersion = 5;
            int status = _colorControl(displayId, ref data);
            if (status != -9) return status;
            request.Version = 0x00040014;
            request.Size = 20;
            request.DesktopDepth = 0;
            data = request;
            structureVersion = 4;
            return _colorControl(displayId, ref data);
        }

        private static void ApplyOutputColor(DisplayContext context, bool dryRun)
        {
            NvidiaDisplayResult result = context.Result;
            result.OutputColorApplied = false;
            result.OutputColorVerified = false;
            result.OutputColorStatus = "NotAttempted";
            result.OutputBitsPerComponent = 0;
            result.OutputColorCheckStatus = result.OutputColorSetStatus = result.OutputColorReadStatus = null;
            result.OutputColorCheckVersion = result.OutputColorSetVersion = result.OutputColorReadVersion = null;
            result.OutputColorActualFormat = result.OutputColorActualRange = result.OutputColorActualPolicy = result.OutputColorActualBits = null;
            if (_colorControl == null)
            {
                result.OutputColorStatus = "Unavailable";
                result.Warnings.Add("NVIDIA output-color API is unavailable for target " + result.DisplayId + "; existing output color was kept.");
                return;
            }
            List<string> attempts = new List<string>();
            bool setAttempted = false;
            bool allChecksUnsupported = true;
            foreach (int bpc in new int[] { 3, 2 })
            {
                int selectedBpc = bpc == 3 ? 10 : 8;
                int structureVersion;
                ColorData supported = NewColorData(3, bpc);
                int checkStatus = CallCompatibleColorControl(result.DisplayId, ref supported, out structureVersion);
                result.OutputColorCheckStatus = checkStatus;
                result.OutputColorCheckVersion = structureVersion;
                attempts.Add(selectedBpc + " bpc CHECK=" + checkStatus + " (V" + structureVersion + ")");
                if (checkStatus != -104) allChecksUnsupported = false;
                if (checkStatus != NvApiOk) continue;
                if (dryRun)
                {
                    result.OutputColorStatus = "Supported";
                    result.Applied.Add("Would set NVIDIA RGB, Full dynamic range, and " + selectedBpc + " bpc.");
                    return;
                }

                ColorData set = NewColorData(2, bpc);
                setAttempted = true;
                int setStatus = CallCompatibleColorControl(result.DisplayId, ref set, out structureVersion);
                result.OutputColorSetStatus = setStatus;
                result.OutputColorSetVersion = structureVersion;
                attempts.Add(selectedBpc + " bpc SET=" + setStatus + " (V" + structureVersion + ")");
                if (setStatus != NvApiOk) continue;

                result.OutputColorApplied = true;
                result.OutputColorStatus = "Applied";
                result.OutputBitsPerComponent = selectedBpc;
                result.Applied.Add("NVIDIA accepted RGB, Full dynamic range, " + selectedBpc + " bpc for this output. " + String.Join("; ", attempts.ToArray()) + ".");

                // Readback is useful evidence, but cannot invalidate an accepted
                // SET or cause an accepted 10-bit mode to be replaced with 8-bit.
                ColorData actual = NewColorData(1, 0);
                actual.ColorFormat = actual.DynamicRange = 0xFF;
                actual.SelectionPolicy = 0xFF;
                int readStatus = CallCompatibleColorControl(result.DisplayId, ref actual, out structureVersion);
                result.OutputColorReadStatus = readStatus;
                result.OutputColorReadVersion = structureVersion;
                if (readStatus == NvApiOk)
                {
                    result.OutputColorActualFormat = actual.ColorFormat;
                    result.OutputColorActualRange = actual.DynamicRange;
                    result.OutputColorActualPolicy = actual.SelectionPolicy;
                    result.OutputColorActualBits = actual.BitsPerComponent;
                    result.OutputColorVerified = actual.ColorFormat == 0 && actual.DynamicRange == 0 && actual.SelectionPolicy == 0 && actual.BitsPerComponent == bpc;
                    if (result.OutputColorVerified)
                    {
                        result.OutputColorStatus = "Verified";
                        result.Applied.Add("NVIDIA readback also confirmed RGB, Full dynamic range, the user color policy, and " + selectedBpc + " bpc (V" + structureVersion + ").");
                    }
                    else
                    {
                        result.Applied.Add("NVIDIA accepted the color setting; readback did not confirm every requested value (format=" + actual.ColorFormat + ", range=" + actual.DynamicRange + ", policy=" + actual.SelectionPolicy + ", bpc=" + actual.BitsPerComponent + ", V" + structureVersion + ").");
                    }
                }
                else
                {
                    result.Applied.Add("NVIDIA accepted the color setting; readback is unavailable (GET=" + readStatus + ", V" + structureVersion + ").");
                }
                return;
            }
            result.OutputColorStatus = setAttempted ? "SetFailed" : (allChecksUnsupported ? "Unsupported" : "CapabilityCheckFailed");
            result.Warnings.Add("NVIDIA output color could not be applied for target " + result.DisplayId + " (" + result.OutputColorStatus + "). " + String.Join("; ", attempts.ToArray()) + ". Existing output color may remain active.");
        }

        private static void ApplyDesktopColor(DisplayContext context, bool dryRun)
        {
            NvidiaDisplayResult result = context.Result;
            if (dryRun)
            {
                result.DigitalVibranceAfter = 80;
                result.HueAfter = 0;
                result.Applied.Add("Would set brightness 60%, contrast 57%, gamma 1.12, digital vibrance 80%, and hue 0 degrees.");
                return;
            }

            // A mode change can invalidate NVIDIA display handles. Get a new
            // handle after refresh, scaling, and output color have been set.
            context.DisplayHandle = IntPtr.Zero;
            if (_getDisplayHandle != null)
            {
                IntPtr currentHandle;
                if (_getDisplayHandle(result.DisplayId, out currentHandle) == NvApiOk)
                    context.DisplayHandle = currentHandle;
            }

            try
            {
                bool immediate = ApplyGamma(context, 104, 103, 112);
                if (immediate)
                    result.Applied.Add(context.Luid != 0
                        ? "Brightness 60%, contrast 57%, and gamma 1.12 applied and saved."
                        : "Brightness 60%, contrast 57%, and gamma 1.12 applied for this session.");
                else if (context.Luid != 0)
                    result.Applied.Add("Brightness 60%, contrast 57%, and gamma 1.12 saved for the NVIDIA driver.");
                else
                    result.Warnings.Add("Desktop brightness, contrast, and gamma could not be applied or saved for this output.");
            }
            catch (Exception ex)
            {
                result.Warnings.Add("Desktop brightness/contrast/gamma: " + ex.Message);
            }

            if (context.DisplayHandle != IntPtr.Zero && _setDvc != null)
            {
                DvcInfo dvc = context.HasDvcBefore ? context.DvcBefore : new DvcInfo();
                dvc.Version = DvcVersion1;
                int minimum = context.HasDvcBefore ? dvc.MinimumLevel : 0;
                int maximum = context.HasDvcBefore && dvc.MaximumLevel > minimum ? dvc.MaximumLevel : 100;
                dvc.CurrentLevel = Math.Max(minimum, Math.Min(maximum, 80));
                int status = _setDvc(context.DisplayHandle, 0, ref dvc);
                if (status == NvApiOk)
                {
                    result.DigitalVibranceAfter = dvc.CurrentLevel;
                    result.Applied.Add("Digital vibrance set to " + dvc.CurrentLevel + "%.");
                }
                else result.Warnings.Add("Digital vibrance apply returned NVIDIA status " + status + ".");
            }
            else result.Warnings.Add("Digital vibrance API is unavailable; existing value was kept.");

            if (context.DisplayHandle != IntPtr.Zero && _setHue != null)
            {
                int status = _setHue(context.DisplayHandle, 0, 0);
                if (status == NvApiOk)
                {
                    result.HueAfter = 0;
                    result.Applied.Add("Hue set to 0 degrees.");
                }
                else result.Warnings.Add("Hue apply returned NVIDIA status " + status + ".");
            }
            else result.Warnings.Add("Hue API is unavailable; existing value was kept.");
        }

        private static IntPtr Add(IntPtr pointer, int offset)
        {
            return new IntPtr(pointer.ToInt64() + offset);
        }

        private static IntPtr AllocateZero(int bytes)
        {
            IntPtr pointer = Marshal.AllocHGlobal(bytes);
            for (int offset = 0; offset < bytes; offset += 4) Marshal.WriteInt32(pointer, offset, 0);
            return pointer;
        }

        private static DisplayConfigBuffer GetDisplayConfig()
        {
            if (_getDisplayConfig == null) return null;
            uint count = 0;
            if (_getDisplayConfig(ref count, IntPtr.Zero) != NvApiOk || count == 0) return null;
            DisplayConfigBuffer buffer = new DisplayConfigBuffer();
            buffer.Count = count;
            try
            {
                buffer.Paths = AllocateZero(checked((int)count * 48));
                for (int i = 0; i < count; i++) Marshal.WriteInt32(buffer.Paths, i * 48, unchecked((int)PathVersion2));
                if (_getDisplayConfig(ref count, buffer.Paths) != NvApiOk) throw new InvalidOperationException("NVIDIA display-config count query failed.");
                buffer.Count = count;

                for (int i = 0; i < count; i++)
                {
                    IntPtr pathPointer = Add(buffer.Paths, i * 48);
                    PathInfoV2 path = (PathInfoV2)Marshal.PtrToStructure(pathPointer, typeof(PathInfoV2));
                    int targetCount = checked((int)path.TargetInfoCount);
                    IntPtr targets = AllocateZero(Math.Max(1, targetCount) * 24);
                    IntPtr source = AllocateZero(32);
                    buffer.Targets.Add(targets);
                    buffer.Sources.Add(source);
                    path.TargetInfo = targets;
                    path.SourceModeInfo = source;
                    Marshal.StructureToPtr(path, pathPointer, false);
                    for (int j = 0; j < targetCount; j++)
                    {
                        IntPtr detail = AllocateZero(128);
                        Marshal.WriteInt32(detail, 0, unchecked((int)AdvancedTargetVersion1));
                        buffer.Details.Add(detail);
                        PathTargetInfoV2 target = new PathTargetInfoV2();
                        target.Details = detail;
                        Marshal.StructureToPtr(target, Add(targets, j * 24), false);
                    }
                }

                if (_getDisplayConfig(ref count, buffer.Paths) != NvApiOk) throw new InvalidOperationException("NVIDIA full display-config query failed.");
                buffer.Count = count;
                return buffer;
            }
            catch
            {
                buffer.Dispose();
                throw;
            }
        }

        private static void CaptureScaling(Dictionary<uint, int> scalingByDisplay)
        {
            using (DisplayConfigBuffer buffer = GetDisplayConfig())
            {
                if (buffer == null) return;
                for (int i = 0; i < buffer.Count; i++)
                {
                    PathInfoV2 path = (PathInfoV2)Marshal.PtrToStructure(Add(buffer.Paths, i * 48), typeof(PathInfoV2));
                    for (int j = 0; j < path.TargetInfoCount; j++)
                    {
                        PathTargetInfoV2 target = (PathTargetInfoV2)Marshal.PtrToStructure(Add(path.TargetInfo, j * 24), typeof(PathTargetInfoV2));
                        if (target.Details != IntPtr.Zero) scalingByDisplay[target.DisplayId] = Marshal.ReadInt32(target.Details, 8);
                    }
                }
            }
        }

        private static HashSet<string> _customScalingSources = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        private static HashSet<string> _preservedScalingSources = new HashSet<string>(StringComparer.OrdinalIgnoreCase);

        public static void SetCustomScalingSources(string[] customSources, string[] protectedSources)
        {
            _customScalingSources = new HashSet<string>(customSources ?? new string[0], StringComparer.OrdinalIgnoreCase);
            _preservedScalingSources = new HashSet<string>(protectedSources ?? new string[0], StringComparer.OrdinalIgnoreCase);
        }

        public static int DesiredScalingMode(string deviceName)
        {
            if (_preservedScalingSources.Contains("*") || _customScalingSources.Contains("*")) return -1;
            if (!string.IsNullOrWhiteSpace(deviceName) && _customScalingSources.Contains(deviceName)) return DisplayFullScreenScaling;
            if (!string.IsNullOrWhiteSpace(deviceName) && _preservedScalingSources.Contains(deviceName)) return -1;
            return DisplayNoScaling;
        }

        private static bool ApplyDisplayNoScaling(Dictionary<uint, NvidiaDisplayResult> results, bool dryRun, List<string> warnings)
        {
            if (_preservedScalingSources.Contains("*") || _customScalingSources.Contains("*"))
            {
                warnings.Add("Custom display detection was incomplete; current scaling modes were kept.");
                return false;
            }
            if (_getDisplayConfig == null || _setDisplayConfig == null)
            {
                warnings.Add("NVIDIA scaling API is unavailable; current scaling modes were kept.");
                return false;
            }
            using (DisplayConfigBuffer buffer = GetDisplayConfig())
            {
                if (buffer == null)
                {
                    warnings.Add("NVIDIA display configuration could not be read; current scaling modes were kept.");
                    return false;
                }
                bool changed = false;
                HashSet<uint> matched = new HashSet<uint>();
                for (int i = 0; i < buffer.Count; i++)
                {
                    PathInfoV2 path = (PathInfoV2)Marshal.PtrToStructure(Add(buffer.Paths, i * 48), typeof(PathInfoV2));
                    for (int j = 0; j < path.TargetInfoCount; j++)
                    {
                        PathTargetInfoV2 target = (PathTargetInfoV2)Marshal.PtrToStructure(Add(path.TargetInfo, j * 24), typeof(PathTargetInfoV2));
                        NvidiaDisplayResult result;
                        if (!results.TryGetValue(target.DisplayId, out result) || target.Details == IntPtr.Zero) continue;
                        int before = Marshal.ReadInt32(target.Details, 8);
                        int desired = DesiredScalingMode(result.DeviceName);
                        result.ScalingBefore = before;
                        result.ScalingAfter = before;
                        if (desired < 0)
                        {
                            result.Warnings.Add("Custom display detection was incomplete for this output; its current scaling was preserved.");
                            continue;
                        }
                        matched.Add(target.DisplayId);
                        if (before != desired)
                        {
                            changed = true;
                            Marshal.WriteInt32(target.Details, 8, desired);
                        }
                    }
                }
                foreach (KeyValuePair<uint, NvidiaDisplayResult> item in results)
                    if (!matched.Contains(item.Key)) item.Value.Warnings.Add("NVIDIA did not expose a compatible scaling target for this output; its current scaling was kept.");
                if (matched.Count == 0) return false;
                if (!changed || dryRun)
                {
                    if (dryRun) foreach (uint id in matched) results[id].ScalingAfter = DesiredScalingMode(results[id].DeviceName);
                    return true;
                }
                int validation = _setDisplayConfig(buffer.Count, buffer.Paths, DisplayConfigValidateOnly);
                if (validation != NvApiOk)
                {
                    warnings.Add("Display scaling configuration failed NVIDIA validation with status " + validation + "; current scaling was kept.");
                    return false;
                }
                int status = _setDisplayConfig(buffer.Count, buffer.Paths, DisplayConfigSaveToPersistence | DisplayConfigDriverReloadAllowed);
                if (status != NvApiOk)
                {
                    warnings.Add("Display scaling configuration returned NVIDIA status " + status + "; current scaling may remain active.");
                    return false;
                }
                Dictionary<uint, int> saved = new Dictionary<uint, int>();
                CaptureScaling(saved);
                bool verified = false;
                foreach (uint id in matched)
                {
                    NvidiaDisplayResult result = results[id];
                    int actual;
                    if (saved.TryGetValue(id, out actual))
                    {
                        result.ScalingAfter = actual;
                        if (actual == DesiredScalingMode(result.DeviceName)) verified = true;
                        else result.Warnings.Add("NVIDIA did not retain the requested scaling mode for this monitor.");
                    }
                    else
                    {
                        result.ScalingAfter = -1;
                        result.Warnings.Add("NVIDIA could not read back scaling for this monitor after applying it.");
                    }
                }
                return verified;
            }
        }

        private static int ReadPhysxAuto()
        {
            using (RegistryKey key = Registry.LocalMachine.OpenSubKey("SYSTEM\\CurrentControlSet\\Services\\nvlddmkm\\Parameters\\Global\\NVTweak", false))
            {
                if (key == null) return -1;
                object value = key.GetValue("NvCplPhysxAuto", null);
                return value == null ? -1 : Convert.ToInt32(value);
            }
        }

        private static bool SetPhysxAuto(bool dryRun, List<string> warnings)
        {
            if (dryRun) return true;
            try
            {
                using (RegistryKey key = Registry.LocalMachine.CreateSubKey("SYSTEM\\CurrentControlSet\\Services\\nvlddmkm\\Parameters\\Global\\NVTweak"))
                {
                    key.SetValue("NvCplPhysxAuto", 1, RegistryValueKind.DWord);
                }
                return true;
            }
            catch (Exception ex)
            {
                warnings.Add("PhysX auto-select could not be saved: " + ex.Message);
                return false;
            }
        }

        private static string Escape(string value)
        {
            if (value == null) return "";
            return value.Replace("\\", "\\\\").Replace("\"", "\\\"").Replace("\r", "\\r").Replace("\n", "\\n");
        }

        private static string IntArrayJson(int[] values)
        {
            if (values == null) return "null";
            StringBuilder text = new StringBuilder("[");
            for (int i = 0; i < values.Length; i++)
            {
                if (i > 0) text.Append(',');
                text.Append(values[i]);
            }
            return text.Append(']').ToString();
        }

        private static string ByteArrayHex(byte[] values)
        {
            return values == null ? "" : BitConverter.ToString(values).Replace("-", "");
        }

        private static string WriteBackup(
            string backupRoot,
            List<DisplayContext> displays,
            Dictionary<uint, int> scaling,
            int physxAuto,
            List<NvidiaScalingOverrideRecord> scalingOverrides)
        {
            Directory.CreateDirectory(backupRoot);
            string path = Path.Combine(backupRoot, "nvidia-display-settings-" + DateTime.Now.ToString("yyyyMMdd-HHmmss") + ".json");
            StringBuilder json = new StringBuilder();
            json.Append("{\r\n  \"schemaVersion\": 1,\r\n  \"createdUtc\": \"").Append(DateTime.UtcNow.ToString("o")).Append("\",");
            json.Append("\r\n  \"physxAutoBefore\": ").Append(physxAuto).Append(",\r\n  \"displays\": [");
            for (int i = 0; i < displays.Count; i++)
            {
                DisplayContext context = displays[i];
                NvidiaDisplayResult result = context.Result;
                int scalingValue;
                if (!scaling.TryGetValue(result.DisplayId, out scalingValue)) scalingValue = -1;
                if (i > 0) json.Append(',');
                json.Append("\r\n    {\"deviceName\":\"").Append(Escape(result.DeviceName)).Append("\"");
                json.Append(",\"displayId\":").Append(result.DisplayId);
                json.Append(",\"width\":").Append(result.Width).Append(",\"height\":").Append(result.Height);
                json.Append(",\"refresh\":").Append(result.RefreshBefore).Append(",\"highestRefresh\":").Append(result.RefreshTarget);
                json.Append(",\"scaling\":").Append(scalingValue);
                json.Append(",\"colorFormat\":").Append(context.HasColorBefore ? context.ColorBefore.ColorFormat : -1);
                json.Append(",\"dynamicRange\":").Append(context.HasColorBefore ? context.ColorBefore.DynamicRange : -1);
                json.Append(",\"bpc\":").Append(context.HasColorBefore ? context.ColorBefore.BitsPerComponent : -1);
                json.Append(",\"digitalVibrance\":").Append(context.HasDvcBefore ? context.DvcBefore.CurrentLevel : -1);
                json.Append(",\"hue\":").Append(context.HasHueBefore ? context.HueBefore.CurrentAngle : -1);
                json.Append(",\"nvidiaLuid\":").Append(context.Luid);
                json.Append(",\"gammaRegistry\":").Append(IntArrayJson(context.GammaRegistryBefore)).Append('}');
            }
            json.Append("\r\n  ],\r\n  \"scalingOverrideRegistry\": [");
            for (int i = 0; i < scalingOverrides.Count; i++)
            {
                NvidiaScalingOverrideRecord record = scalingOverrides[i];
                if (i > 0) json.Append(',');
                json.Append("\r\n    {\"path\":\"").Append(Escape(record.RegistryPath)).Append("\"");
                json.Append(",\"before\":\"").Append(ByteArrayHex(record.Before)).Append("\"");
                json.Append(",\"target\":\"").Append(ByteArrayHex(record.Target)).Append("\"}");
            }
            json.Append("\r\n  ]\r\n}\r\n");
            File.WriteAllText(path, json.ToString(), new UTF8Encoding(false));
            return path;
        }

        public static NvidiaTuneResult Apply(string backupRoot, bool dryRun)
        {
            if (String.IsNullOrWhiteSpace(backupRoot)) throw new ArgumentException("A backup folder is required.", "backupRoot");
            InitializeNvApi();
            NvidiaTuneResult result = new NvidiaTuneResult();
            result.DryRun = dryRun;
            List<DisplayContext> displays = EnumerateNvidiaDisplays(result);
            if (displays.Count == 0) throw new InvalidOperationException("No active NVIDIA-connected monitors were found.");
            TryExpandClonedDisplayTargets(displays, result);

            Dictionary<uint, int> scaling = new Dictionary<uint, int>();
            try { CaptureScaling(scaling); }
            catch (Exception ex) { result.Warnings.Add("Scaling backup: " + ex.Message); }
            for (int i = 0; i < displays.Count; i++)
            {
                int value;
                if (scaling.TryGetValue(displays[i].Result.DisplayId, out value)) displays[i].Result.ScalingBefore = value;
            }
            int physxAutoBefore = ReadPhysxAuto();
            List<NvidiaScalingOverrideRecord> scalingOverrideBefore = NvidiaControlPanelUserSettings.GetScalingOverrideRecords(result.Warnings);
            result.BackupPath = WriteBackup(backupRoot, displays, scaling, physxAutoBefore, scalingOverrideBefore);

            ApplyRefreshSources(displays, dryRun);

            Dictionary<uint, NvidiaDisplayResult> byId = new Dictionary<uint, NvidiaDisplayResult>();
            for (int i = 0; i < displays.Count; i++) byId[displays[i].Result.DisplayId] = displays[i].Result;
            try
            {
                bool scalingApplied = ApplyDisplayNoScaling(byId, dryRun, result.Warnings);
                if (scalingApplied)
                {
                    for (int i = 0; i < displays.Count; i++)
                    {
                        NvidiaDisplayResult display = displays[i].Result;
                        int desired = DesiredScalingMode(display.DeviceName);
                        if (display.ScalingAfter == desired)
                            display.Applied.Add(desired == DisplayFullScreenScaling
                                ? (dryRun ? "Would use Full-screen scaling for the custom resolution." : "Full-screen scaling verified for the custom resolution.")
                                : (dryRun ? "Would use Display - No scaling." : "Scaling set to Display - No scaling."));
                    }
                }
            }
            catch (Exception ex) { result.Warnings.Add("Display scaling: " + ex.Message); }


            try
            {
                List<NvidiaScalingOverrideRecord> overrides = NvidiaControlPanelUserSettings.EnableScalingOverride(dryRun, result.Warnings);
                result.ScalingOverrides.AddRange(overrides);
                if (overrides.Count == 0)
                {
                    result.Warnings.Add("No compatible NVIDIA scaling-override records were found.");
                }
                for (int i = 0; i < displays.Count; i++)
                {
                    NvidiaDisplayResult display = displays[i].Result;
                    if (!NvidiaControlPanelUserSettings.ScalingOverrideComplete(display.DeviceName, overrides, dryRun))
                    {
                        display.Warnings.Add("Scaling override was not verified for every monitor on this output; unmatched settings were preserved.");
                        continue;
                    }
                    bool custom = DesiredScalingMode(display.DeviceName) == DisplayFullScreenScaling;
                    display.Applied.Add(dryRun
                        ? (custom ? "Would leave Override the scaling mode set by games and programs unchecked for the custom resolution." : "Would enable Override the scaling mode set by games and programs.")
                        : (custom ? "Scaling override is off in the NVIDIA display database for the custom resolution. Restart Windows to load the persisted setting." : "Scaling override saved and read back from the NVIDIA display database. Restart Windows to load the persisted setting."));
                }
            }
            catch (Exception ex) { result.Warnings.Add("Scaling override: " + ex.Message); }

            for (int i = 0; i < displays.Count; i++)
            {
                try { ApplyOutputColor(displays[i], dryRun); }
                catch (Exception ex) { displays[i].Result.Warnings.Add("Output color: " + ex.Message); }
                try { ApplyDesktopColor(displays[i], dryRun); }
                catch (Exception ex) { displays[i].Result.Warnings.Add("Desktop color: " + ex.Message); }
            }

            result.PhysXAutoSelect = SetPhysxAuto(dryRun, result.Warnings);
            return result;
        }
    }
}
'@

    $frameworkRoots = @(
        (Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\WPF'),
        (Join-Path $env:WINDIR 'Microsoft.NET\Framework\v4.0.30319\WPF')
    )
    $automationReferences = @(
        foreach ($assemblyName in @('UIAutomationClient.dll','UIAutomationTypes.dll')) {
            $match = $frameworkRoots | ForEach-Object { Join-Path $_ $assemblyName } | Where-Object { Test-Path -LiteralPath $_ -PathType Leaf } | Select-Object -First 1
            if (-not $match) { throw "Windows UI Automation is unavailable: $assemblyName" }
            $match
        }
    )
    Add-Type -TypeDefinition $source -Language CSharp -ReferencedAssemblies $automationReferences -ErrorAction Stop
}

function Stop-TaC9NvidiaControlPanelForSettings {
    $processes = @(Get-Process -Name 'nvcplui' -ErrorAction SilentlyContinue)
    foreach ($process in $processes) {
        try { if ($process.MainWindowHandle -ne [IntPtr]::Zero) { [void]$process.CloseMainWindow() } } catch {}
    }

    if ($processes.Count -gt 0) {
        $deadline = (Get-Date).AddSeconds(2)
        while ((Get-Date) -lt $deadline -and (Get-Process -Name 'nvcplui' -ErrorAction SilentlyContinue)) {
            Start-Sleep -Milliseconds 100
        }
        Get-Process -Name 'nvcplui' -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
        Start-Sleep -Milliseconds 350
    }
}

function Set-TaC9NvidiaOpenGlRenderingGpu {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory=$true)][string]$NpiExecutable,
        [switch]$DryRun
    )

    function New-OpenGlSkippedResult([string]$Reason, [int]$CandidateCount = 0) {
        return [pscustomobject]@{
            Success=$false; Skipped=$true; DryRun=$DryRun.IsPresent
            GpuName='unchanged (driver default)'; DriverValue=$null; CandidateCount=$CandidateCount
            Warning=('OpenGL GPU selection was left unchanged; NVIDIA keeps its existing/default choice. ' + $Reason)
        }
    }

    if (-not (Test-Path -LiteralPath $NpiExecutable -PathType Leaf)) {
        throw "NVIDIA Profile Inspector is missing: $NpiExecutable"
    }

    $resolvedExe = (Resolve-Path -LiteralPath $NpiExecutable -ErrorAction Stop).Path
    $assembly = [Reflection.Assembly]::LoadFrom($resolvedExe)
    $wrapperType = $assembly.GetType('nvidiaProfileInspector.Native.NVAPI2.NvapiDrsWrapper', $true)
    $bindingFlags = [Reflection.BindingFlags]::Public -bor [Reflection.BindingFlags]::NonPublic -bor [Reflection.BindingFlags]::Static -bor [Reflection.BindingFlags]::Instance
    $instance = $wrapperType.GetProperty('Instance', ([Reflection.BindingFlags]::Public -bor [Reflection.BindingFlags]::Static)).GetValue($null, $null)

    $valuesType = $assembly.GetType('nvidiaProfileInspector.Native.NVAPI2.NVDRS_SETTING_VALUES', $true)
    $values = [Activator]::CreateInstance($valuesType)
    $values.version = [uint32]$wrapperType.GetField('NVDRS_SETTING_VALUES_VER', $bindingFlags).GetValue($instance)
    [uint32]$valueCount = 100
    $settingId = [uint32]0x20D0F3E6
    try { $enumStatus = $instance.DRS_EnumAvailableSettingValues($settingId, [ref]$valueCount, [ref]$values) }
    catch { return (New-OpenGlSkippedResult ('The driver GPU list could not be read: ' + $_.Exception.Message)) }
    if ([int]$enumStatus -ne 0) {
        return (New-OpenGlSkippedResult "The driver GPU list was unavailable (NVAPI status $enumStatus).")
    }
    if ([int]$values.settingType -ne 3 -or $null -eq $values.settingValues) {
        return (New-OpenGlSkippedResult 'The driver did not return a supported GPU selection format.')
    }

    $driverValues = New-Object 'Collections.Generic.List[string]'
    $reportedCount = [Math]::Min([int]$values.numSettingValues, [int]$values.settingValues.Length)
    for ($index = 0; $index -lt $reportedCount; $index++) {
        $value = [string]$values.settingValues[$index].stringValue
        if (-not [string]::IsNullOrWhiteSpace($value) -and $value -ine 'autoselect' -and -not $driverValues.Contains($value)) { $driverValues.Add($value) }
    }
    if ($driverValues.Count -eq 0) {
        return (New-OpenGlSkippedResult 'The driver did not expose a specific physical GPU.')
    }

    $selectedValue = $null
    $selectedName = $null
    $matchedValues = @{}
    try {
        $controllers = @(Get-CimInstance Win32_VideoController -ErrorAction Stop | Where-Object { $_.PNPDeviceID -match '(?i)VEN_10DE&DEV_[0-9A-F]{4}' })
        foreach ($controller in $controllers) {
            if ([string]$controller.PNPDeviceID -match '(?i)VEN_10DE&DEV_([0-9A-F]{4})') {
                $deviceToken = ($Matches[1].ToUpperInvariant() + '10DE')
                foreach ($candidate in $driverValues) {
                    if ($candidate -match [regex]::Escape($deviceToken)) {
                        $matchedValues[$candidate] = [string]$controller.Name
                    }
                }
            }
        }
    } catch {}
    if ($matchedValues.Count -eq 1) {
        $selectedValue = [string]@($matchedValues.Keys)[0]
        $selectedName = [string]$matchedValues[$selectedValue]
    } elseif ($driverValues.Count -eq 1) {
        # A single driver-enumerated physical GPU is unambiguous even when CIM is unavailable.
        $selectedValue = [string]$driverValues[0]
    } else {
        return (New-OpenGlSkippedResult 'The available GPUs could not be matched unambiguously.' $driverValues.Count)
    }
    if (-not $selectedName) { $selectedName = 'NVIDIA physical GPU' }

    if ($DryRun.IsPresent) {
        return [pscustomobject]@{ Success=$true; Skipped=$false; Warning=$null; DryRun=$true; GpuName=$selectedName; DriverValue=$selectedValue; CandidateCount=$driverValues.Count }
    }

    $createDelegate = $wrapperType.GetField('DRS_CreateSession', $bindingFlags).GetValue($instance)
    $destroyDelegate = $wrapperType.GetField('DRS_DestroySession', $bindingFlags).GetValue($instance)
    $loadDelegate = $wrapperType.GetField('DRS_LoadSettings', $bindingFlags).GetValue($instance)
    $baseProfileDelegate = $wrapperType.GetField('DRS_GetBaseProfile', $bindingFlags).GetValue($instance)
    $saveDelegate = $wrapperType.GetField('DRS_SaveSettings', $bindingFlags).GetValue($instance)
    if ($null -eq $createDelegate -or $null -eq $destroyDelegate -or $null -eq $loadDelegate -or $null -eq $baseProfileDelegate -or $null -eq $saveDelegate) {
        throw 'NVIDIA Profile Inspector does not expose the required NVAPI setting functions.'
    }

    $session = [IntPtr]::Zero
    try {
        $createArgs = [object[]]@([IntPtr]::Zero)
        $createStatus = $createDelegate.DynamicInvoke($createArgs)
        $session = [IntPtr]$createArgs[0]
        if ([int]$createStatus -ne 0 -or $session -eq [IntPtr]::Zero) { throw "DRS_CreateSession failed with NVAPI status $createStatus." }

        $loadStatus = $loadDelegate.DynamicInvoke([object[]]@($session))
        if ([int]$loadStatus -ne 0) { throw "DRS_LoadSettings failed with NVAPI status $loadStatus." }

        $profileArgs = [object[]]@($session, [IntPtr]::Zero)
        $profileStatus = $baseProfileDelegate.DynamicInvoke($profileArgs)
        $profile = [IntPtr]$profileArgs[1]
        if ([int]$profileStatus -ne 0 -or $profile -eq [IntPtr]::Zero) { throw "DRS_GetBaseProfile failed with NVAPI status $profileStatus." }

        $settingType = $assembly.GetType('nvidiaProfileInspector.Native.NVAPI2.NVDRS_SETTING', $true)
        $setting = [Activator]::CreateInstance($settingType)
        $setting.version = [uint32]$wrapperType.GetField('NVDRS_SETTING_VER', $bindingFlags).GetValue($instance)
        try { $getStatus = $instance.DRS_GetSetting($session, $profile, $settingId, [ref]$setting) }
        catch { return (New-OpenGlSkippedResult ('The current GPU selection could not be read: ' + $_.Exception.Message) $driverValues.Count) }
        if ([int]$getStatus -eq -160) {
            # SETTING_NOT_FOUND is normal when no explicit selection has been saved.
            # Do not reuse the undefined output of the unsuccessful read.
            $setting = [Activator]::CreateInstance($settingType)
        } elseif ([int]$getStatus -ne 0) {
            return (New-OpenGlSkippedResult "The current GPU selection could not be read (NVAPI status $getStatus)." $driverValues.Count)
        } elseif ([uint32]$setting.settingId -ne $settingId -or [int]$setting.settingType -ne 3) {
            return (New-OpenGlSkippedResult 'The current GPU selection had an unexpected format.' $driverValues.Count)
        }

        $setting.version = [uint32]$wrapperType.GetField('NVDRS_SETTING_VER', $bindingFlags).GetValue($instance)
        $setting.settingId = $settingId
        $setting.settingType = 3 # NVDRS_WSTRING_TYPE; stringValue is UTF-16.
        $setting.settingLocation = 0 # NVDRS_CURRENT_PROFILE_LOCATION
        $setting.isCurrentPredefined = 0

        $settingValue = $setting.currentValue
        $settingValue.stringValue = $selectedValue
        $setting.currentValue = $settingValue
        $setStatus = $instance.DRS_SetSetting($session, $profile, [ref]$setting)
        if ([int]$setStatus -ne 0) { throw "DRS_SetSetting failed for OpenGL rendering GPU with NVAPI status $setStatus." }

        $saveStatus = $saveDelegate.DynamicInvoke([object[]]@($session))
        if ([int]$saveStatus -ne 0) { throw "DRS_SaveSettings failed for OpenGL rendering GPU with NVAPI status $saveStatus." }

        # Reload in an independent session so verification cannot accept an unsaved cache.
        $destroyStatus = $destroyDelegate.DynamicInvoke([object[]]@($session))
        if ([int]$destroyStatus -ne 0) { throw "DRS_DestroySession failed with NVAPI status $destroyStatus." }
        $session = [IntPtr]::Zero
        $createArgs = [object[]]@([IntPtr]::Zero)
        $createStatus = $createDelegate.DynamicInvoke($createArgs)
        $session = [IntPtr]$createArgs[0]
        if ([int]$createStatus -ne 0 -or $session -eq [IntPtr]::Zero) { throw "DRS_CreateSession failed during verification with NVAPI status $createStatus." }
        $loadStatus = $loadDelegate.DynamicInvoke([object[]]@($session))
        if ([int]$loadStatus -ne 0) { throw "DRS_LoadSettings failed during verification with NVAPI status $loadStatus." }
        $profileArgs = [object[]]@($session, [IntPtr]::Zero)
        $profileStatus = $baseProfileDelegate.DynamicInvoke($profileArgs)
        $profile = [IntPtr]$profileArgs[1]
        if ([int]$profileStatus -ne 0 -or $profile -eq [IntPtr]::Zero) { throw "DRS_GetBaseProfile failed during verification with NVAPI status $profileStatus." }

        $verifySetting = [Activator]::CreateInstance($settingType)
        $verifySetting.version = [uint32]$wrapperType.GetField('NVDRS_SETTING_VER', $bindingFlags).GetValue($instance)
        $verifyStatus = $instance.DRS_GetSetting($session, $profile, $settingId, [ref]$verifySetting)
        if ([int]$verifyStatus -ne 0 -or [uint32]$verifySetting.settingId -ne $settingId -or [int]$verifySetting.settingType -ne 3 -or [string]$verifySetting.currentValue.stringValue -cne $selectedValue) {
            throw 'NVAPI did not verify the selected physical GPU after saving the OpenGL rendering GPU setting.'
        }
    } finally {
        if ($session -ne [IntPtr]::Zero) { try { [void]$destroyDelegate.DynamicInvoke([object[]]@($session)) } catch {} }
    }

    return [pscustomobject]@{ Success=$true; Skipped=$false; Warning=$null; DryRun=$false; GpuName=$selectedName; DriverValue=$selectedValue; CandidateCount=$driverValues.Count }
}

function Set-TaC9NvidiaPreferredRefreshRate {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory=$true)][string]$NpiExecutable,
        [switch]$DryRun
    )

    if (-not (Test-Path -LiteralPath $NpiExecutable -PathType Leaf)) {
        throw "NVIDIA Profile Inspector is missing: $NpiExecutable"
    }
    if ($DryRun.IsPresent) {
        return [pscustomobject]@{ Success=$true; Verified=$false; DryRun=$true; Value=0; Setting='Application-controlled'; ProfileCount=0 }
    }

    # Control Panel can retain an older settings session. Close it before the
    # final commit; callers also finish and close Inspector before this step.
    Stop-TaC9NvidiaControlPanelForSettings
    $assembly = [Reflection.Assembly]::LoadFrom((Resolve-Path -LiteralPath $NpiExecutable -ErrorAction Stop).Path)
    $wrapperType = $assembly.GetType('nvidiaProfileInspector.Native.NVAPI2.NvapiDrsWrapper', $true)
    $flags = [Reflection.BindingFlags]::Public -bor [Reflection.BindingFlags]::NonPublic -bor [Reflection.BindingFlags]::Static -bor [Reflection.BindingFlags]::Instance
    $instance = $wrapperType.GetProperty('Instance', $flags).GetValue($null, $null)
    $delegates = @{}
    foreach ($name in @('DRS_CreateSession','DRS_DestroySession','DRS_LoadSettings','DRS_SaveSettings','DRS_GetBaseProfile','DRS_GetCurrentGlobalProfile')) {
        $field = $wrapperType.GetField($name, $flags)
        if (-not $field) { throw "Preferred refresh rate cannot be configured: $name is unavailable." }
        $delegates[$name] = $field.GetValue($instance)
        if (-not $delegates[$name]) { throw "Preferred refresh rate cannot be configured: $name is unavailable." }
    }
    $settingType = $assembly.GetType('nvidiaProfileInspector.Native.NVAPI2.NVDRS_SETTING', $true)
    $settingVersion = [uint32]$wrapperType.GetField('NVDRS_SETTING_VER', $flags).GetValue($instance)
    $settingId = [uint32]0x0064B541 # REFRESH_RATE_OVERRIDE_ID; DWORD 0 = Application-controlled.
    $profileCount = 0
    foreach ($phase in @('apply','verify')) {
        $session = [IntPtr]::Zero
        try {
            $arguments = [object[]]@([IntPtr]::Zero)
            $status = $delegates.DRS_CreateSession.DynamicInvoke($arguments)
            $session = [IntPtr]$arguments[0]
            if ([int]$status -ne 0 -or $session -eq [IntPtr]::Zero) { throw "Preferred refresh rate $phase could not create a session. NVIDIA status $status." }
            $status = $delegates.DRS_LoadSettings.DynamicInvoke([object[]]@($session))
            if ([int]$status -ne 0) { throw "Preferred refresh rate $phase could not load settings. NVIDIA status $status." }

            # An active global profile can override the base profile. Resolve
            # both again in the verification session; native handles are local.
            $profiles = New-Object 'Collections.Generic.List[IntPtr]'
            foreach ($name in @('DRS_GetBaseProfile','DRS_GetCurrentGlobalProfile')) {
                $arguments = [object[]]@($session, [IntPtr]::Zero)
                $status = $delegates[$name].DynamicInvoke($arguments)
                $profile = [IntPtr]$arguments[1]
                if ([int]$status -ne 0 -or $profile -eq [IntPtr]::Zero) { throw "Preferred refresh rate $phase failed at $name. NVIDIA status $status." }
                if (-not $profiles.Contains($profile)) { $profiles.Add($profile) }
            }
            $profileCount = $profiles.Count
            # Validate all reads before writing either target. A failed native
            # read has undefined output and must never become a setting write.
            foreach ($profile in $profiles) {
                $setting = [Activator]::CreateInstance($settingType)
                $setting.version = $settingVersion
                $status = $instance.DRS_GetSetting($session, $profile, $settingId, [ref]$setting)
                if ($phase -eq 'apply' -and [int]$status -eq -160) { continue }
                if ([int]$status -ne 0 -or [uint32]$setting.settingId -ne $settingId -or [int]$setting.settingType -ne 0) {
                    throw "Preferred refresh rate $phase could not read the DWORD setting. NVIDIA status $status."
                }
                if ($phase -eq 'verify' -and [uint32]$setting.currentValue.dwordValue -ne 0) {
                    throw 'NVIDIA did not retain Preferred refresh rate = Application-controlled after saving. The profile was not marked complete.'
                }
            }
            if ($phase -eq 'apply') {
                foreach ($profile in $profiles) {
                    $setting = [Activator]::CreateInstance($settingType)
                    $setting.version = $settingVersion
                    $setting.settingId = $settingId
                    $setting.settingType = 0 # NVDRS_DWORD_TYPE
                    $setting.settingLocation = 0 # NVDRS_CURRENT_PROFILE_LOCATION
                    $setting.isCurrentPredefined = [uint32]0
                    $value = $setting.currentValue
                    $value.dwordValue = [uint32]0
                    $setting.currentValue = $value
                    $status = $instance.DRS_SetSetting($session, $profile, [ref]$setting)
                    if ([int]$status -ne 0) { throw "Preferred refresh rate could not be set to Application-controlled. NVIDIA status $status." }
                }
                $status = $delegates.DRS_SaveSettings.DynamicInvoke([object[]]@($session))
                if ([int]$status -ne 0) { throw "Preferred refresh rate could not be saved. NVIDIA status $status." }
            }
        } finally {
            if ($session -ne [IntPtr]::Zero) {
                $destroyStatus = $delegates.DRS_DestroySession.DynamicInvoke([object[]]@($session))
                if ([int]$destroyStatus -ne 0) { throw "Preferred refresh rate $phase session did not close cleanly. NVIDIA status $destroyStatus." }
            }
        }
    }
    return [pscustomobject]@{ Success=$true; Verified=$true; DryRun=$false; Value=0; Setting='Application-controlled'; ProfileCount=$profileCount }
}

function Set-TaC9NvidiaProfileControlPanelSettings {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory=$true)][string]$NpiExecutable,
        [switch]$DryRun
    )

    if (-not $DryRun.IsPresent) { Stop-TaC9NvidiaControlPanelForSettings }
    $openGl = Set-TaC9NvidiaOpenGlRenderingGpu -NpiExecutable $NpiExecutable -DryRun:$DryRun.IsPresent
    $preferredRefreshRate = Set-TaC9NvidiaPreferredRefreshRate -NpiExecutable $NpiExecutable -DryRun:$DryRun.IsPresent
    return [pscustomobject]@{
        Success = [bool]$openGl.Success
        Skipped = [bool]$openGl.Skipped
        Warning = [string]$openGl.Warning
        DryRun = $DryRun.IsPresent
        OpenGlGpuName = $openGl.GpuName
        OpenGlDriverValue = $openGl.DriverValue
        OpenGlCandidateCount = $openGl.CandidateCount
        PreferredRefreshRate = $preferredRefreshRate
    }
}

function Get-TaC9NvidiaDisplayBackupRoot {
    $root = Join-Path (Get-TaC9AutoDataRoot) 'Backups\NVIDIA Display Settings'
    if (-not (Test-Path -LiteralPath $root -PathType Container)) {
        New-Item -ItemType Directory -Path $root -Force | Out-Null
    }
    return $root
}

function Invoke-TaC9AdaptiveNvidiaDisplaySettings {
    param([switch]$DryRun)

    Initialize-TaC9NvidiaDisplayTuner
    $effectiveDryRun = $DryRun.IsPresent -or $env:TAC9_GPU_DISPLAY_DRY_RUN -eq '1'
    if (-not $effectiveDryRun) { Stop-TaC9NvidiaControlPanelForSettings }
    $result = [TaC9.Gpu.NvidiaDisplayTuner]::Apply((Get-TaC9NvidiaDisplayBackupRoot), $effectiveDryRun)
    Write-TaC9AutoLog ('NVIDIA display-settings backup: ' + $result.BackupPath)
    foreach ($display in $result.Displays) {
        $prefix = '{0} ({1}x{2})' -f $display.DeviceName,$display.Width,$display.Height
        Write-TaC9AutoLog ('DISPLAY: {0}; refresh {1} -> {2} Hz; output {3} bpc.' -f $prefix,$display.RefreshBefore,$display.RefreshAfter,$display.OutputBitsPerComponent)
        foreach ($line in $display.Applied) { Write-TaC9AutoLog ('DISPLAY OK: ' + $prefix + ': ' + $line) }
        foreach ($line in $display.Warnings) { Write-TaC9AutoLog ('DISPLAY WARNING: ' + $prefix + ': ' + $line) }
    }
    foreach ($record in $result.ScalingOverrides) {
        $state = if ($effectiveDryRun) { 'would enable' } elseif ($record.Applied) { 'enabled' } else { 'not verified' }
        Write-TaC9AutoLog ('DISPLAY SCALING OVERRIDE: {0}: {1}.' -f $record.RegistryPath,$state)
    }
    foreach ($line in $result.Warnings) { Write-TaC9AutoLog ('DISPLAY WARNING: ' + $line) }
    return $result
}


$script:TaC9AutoAppVersion = '12.2.13.0'
$script:TaC9AutoDialog = $null
$script:TaC9AutoStatusLabel = $null
$script:TaC9AutoProgress = $null
$script:TaC9AutoLogBox = $null
$script:TaC9AutoStartButton = $null
$script:TaC9AutoContinueButton = $null
$script:TaC9AutoCloseButton = $null
$script:TaC9AutoBusy = $false
$script:TaC9AutoLastPreflight = $null
$script:TaC9AutoDduProcess = $null
$script:TaC9AutoDduStartedUtc = $null
$script:TaC9AutoDduBaselineLog = $null

function Get-TaC9AutoDataRoot {
    $root = Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'TaC9\GPU Auto Install'
    if (-not (Test-Path -LiteralPath $root -PathType Container)) {
        New-Item -ItemType Directory -Path $root -Force | Out-Null
    }
    return $root
}



function Get-TaC9AutoLogPath {
    return (Join-Path (Get-TaC9AutoDataRoot) 'install.log')
}

function Get-TaC9AutoProfileMarkerPath {
    return (Join-Path (Get-TaC9AutoDataRoot) 'nvidia-profile.json')
}

function Get-TaC9AutoBackupRoot {
    $root = Join-Path (Get-TaC9AutoDataRoot) 'Backups\NVIDIA Profiles'
    if (-not (Test-Path -LiteralPath $root -PathType Container)) {
        New-Item -ItemType Directory -Path $root -Force | Out-Null
    }
    return $root
}

function New-TaC9AutoState {
    return [pscustomobject][ordered]@{
        SchemaVersion = 7
        AppVersion = $script:TaC9AutoAppVersion
        Status = 'Ready'
        Stage = 'Ready'
        PackageReady = $false
        StartedUtc = $null
        UpdatedUtc = (Get-Date).ToUniversalTime().ToString('o')
        CompletedUtc = $null
        DriverBefore = $null
        DriverAfterDdu = $null
        DriverAfter = $null
        SelectedGpu = $null
        SelectedDriverPackage = $null
        SelectedDriverVersion = $null
        SelectedDriverBranch = $null
        SelectedDriverCertification = $null
        SelectedDriverPlatform = $null
        SelectedDriverType = $null
        SelectedDriverCompatibility = $null
        DriverSelectionVerified = $false
        NvCleanstallVersion = $null
        NvCleanstallLaunchedUtc = $null
        NvCleanstallCompletedUtc = $null
        NvCleanstallPackageVerified = $false
        GpuAppsClosedUtc = $null
        ClosedGpuApps = @()
        NvidiaCompanionCleanupUtc = $null
        NvidiaCompanionCleanupVerified = $false
        NvidiaCompanionInventoryAfterDdu = @()
        RemainingNvidiaCompanionPackages = @()
        NvidiaCompanionWarnings = @()
        NvidiaProfileWarnings = @()
        RemovedNvidiaCompanionPackages = @()
        NpiBackupPath = $null
        DduOpenedUtc = $null
        DduCompletedUtc = $null
        DduMode = $null
        DduLogPath = $null
        DduVerified = $false
        DriverInstalled = $false
        DriverInstallExitCode = $null
        ControlPanelReady = $false
        ProfileApplied = $false
        DisplaySettingsApplied = $false
        DisplaySettingsAttempted = $false
        DisplaySettingsWarnings = @()
        LastError = $null
    }
}

function Read-TaC9AutoState {
    # Run state exists only in this engine process. Old state.json files are
    # deliberately not read, and cannot block or resume a new installation.
    if (-not $script:TaC9SessionAutoState) { $script:TaC9SessionAutoState=New-TaC9AutoState }
    return $script:TaC9SessionAutoState
}

function Save-TaC9AutoState {
    param([Parameter(Mandatory=$true)][object]$State)
    $State.UpdatedUtc=(Get-Date).ToUniversalTime().ToString('o')
    $script:TaC9SessionAutoState=$State
}

function Write-TaC9AutoLog {
    param([string]$Message)
    try {
        $line = ('{0}  {1}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'),$Message)
        Add-Content -LiteralPath (Get-TaC9AutoLogPath) -Value $line -Encoding UTF8
        if ($script:TaC9AutoLogBox -and -not $script:TaC9AutoLogBox.IsDisposed) {
            $script:TaC9AutoLogBox.AppendText($line + [Environment]::NewLine)
            $script:TaC9AutoLogBox.SelectionStart = $script:TaC9AutoLogBox.TextLength
            $script:TaC9AutoLogBox.ScrollToCaret()
        }
        [System.Windows.Forms.Application]::DoEvents()
    } catch {}
}

function Set-TaC9AutoUiStatus {
    param([string]$Text,[int]$Percent = -1)
    try {
        if ($script:TaC9AutoStatusLabel -and -not $script:TaC9AutoStatusLabel.IsDisposed) {
            $script:TaC9AutoStatusLabel.Text = $Text
        }
        if ($Percent -ge 0 -and $script:TaC9AutoProgress -and -not $script:TaC9AutoProgress.IsDisposed) {
            $script:TaC9AutoProgress.Value = [Math]::Max(0,[Math]::Min(100,$Percent))
        }
        [System.Windows.Forms.Application]::DoEvents()
    } catch {}
}

function Set-TaC9AutoStage {
    param([Parameter(Mandatory=$true)][object]$State,[string]$Stage,[string]$Message,[int]$Percent)
    $State.Stage = $Stage
    Save-TaC9AutoState $State
    Set-TaC9AutoUiStatus -Text $Message -Percent $Percent
    Write-TaC9AutoLog $Message
}

function Get-TaC9AutoCurrentDriverVersion {
    try {
        $gpu = Get-CimInstance Win32_VideoController -ErrorAction SilentlyContinue |
            Where-Object { $_.Name -match '(?i)NVIDIA' } | Select-Object -First 1
        if ($gpu -and $gpu.DriverVersion) { return [string]$gpu.DriverVersion }
    } catch {}
    return $null
}

function Test-TaC9AutoAdministrator {
    try {
        $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
        $principal = New-Object Security.Principal.WindowsPrincipal($identity)
        return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    } catch { return $false }
}

function Test-TaC9AutoSafeMode {
    try {
        $option = Get-ItemPropertyValue -LiteralPath 'HKLM:\SYSTEM\CurrentControlSet\Control\SafeBoot\Option' -Name OptionValue -ErrorAction Stop
        return ([int]$option -ne 0)
    } catch {}
    return -not [string]::IsNullOrWhiteSpace([string]$env:SAFEBOOT_OPTION)
}

function Get-TaC9AutoPreflight {
    $problems = New-Object System.Collections.Generic.List[string]
    if (-not (Test-TaC9AutoAdministrator)) { $problems.Add('Run the TaC9 app as administrator.') }
    if (Test-TaC9AutoSafeMode) { $problems.Add('Restart into normal Windows first. This workflow does not run in Safe Mode.') }
    try {
        if (Get-Process -Name 'Display Driver Uninstaller' -ErrorAction SilentlyContinue) {
            $problems.Add('Close the existing DDU window first. TaC9 will reopen DDU after the clean package is ready.')
        }
    } catch {}
    $detected = $script:TaC9GpuDetection
    if (-not $detected) {
        try { $detected = Get-TaC9GpuDetection } catch {}
    }
    if (-not $detected -or -not $detected.IsNvidia) { $problems.Add('A supported NVIDIA GPU was not detected.') }
    if (-not (Test-Path -LiteralPath $NvCleanstallBundled -PathType Leaf)) { $problems.Add('The bundled NVCleanstall v1.19.0 executable is missing.') }
    if (-not (Test-Path -LiteralPath $DduExe -PathType Leaf)) { $problems.Add('Display Driver Uninstaller is missing.') }
    return [pscustomobject]@{ Success=($problems.Count -eq 0); Problems=@($problems); Detection=$detected }
}

function Get-TaC9GpuInterferenceProcesses {
    $catalog = [ordered]@{
        'msiafterburner' = 'MSI Afterburner'
        'rtss' = 'RivaTuner Statistics Server'
        'rtsshooksloader' = 'RivaTuner hook loader'
        'rtsshooksloader64' = 'RivaTuner hook loader'
        'mvolt' = 'mVOLT'
        'gputweakii' = 'ASUS GPU Tweak II'
        'gputweakiii' = 'ASUS GPU Tweak III'
        'gpu tweak ii' = 'ASUS GPU Tweak II'
        'gpu tweak iii' = 'ASUS GPU Tweak III'
        'precisionx' = 'EVGA Precision X'
        'precisionx_x64' = 'EVGA Precision X1'
        'evgaprecisionx' = 'EVGA Precision X'
        'aorus engine' = 'AORUS Engine'
        'firestorm' = 'ZOTAC FireStorm'
        'sapphiretrixx' = 'SAPPHIRE TriXX'
        'trixx' = 'SAPPHIRE TriXX'
        'thundermaster' = 'ThunderMaster'
        'asrockphantomgamingtweak' = 'ASRock Phantom Gaming Tweak'
        'capframex' = 'CapFrameX'
        'occt' = 'OCCT'
        'hwinfo32' = 'HWiNFO'
        'hwinfo64' = 'HWiNFO'
        'openhardwaremonitor' = 'Open Hardware Monitor'
        'librehardwaremonitor' = 'Libre Hardware Monitor'
        'fancontrol' = 'Fan Control'
        'nvidiaprofileinspector' = 'NVIDIA Profile Inspector'
        'nvcplui' = 'NVIDIA Control Panel'
        'nvidia app' = 'NVIDIA App'
        'nvidia share' = 'NVIDIA Overlay'
        'nvidia overlay' = 'NVIDIA Overlay'
    }

    $matches = New-Object System.Collections.Generic.List[object]
    foreach ($process in @(Get-Process -ErrorAction SilentlyContinue)) {
        $name = [string]$process.ProcessName
        if ([string]::IsNullOrWhiteSpace($name)) { continue }
        $key = $name.ToLowerInvariant()
        $label = $null
        if ($catalog.Contains($key)) {
            $label = [string]$catalog[$key]
        } elseif ($name -match '(?i)^GPU-Z(?:\.[0-9.]+)?(?:-x64)?$') {
            $label = 'GPU-Z'
        } elseif ($name -match '(?i)^HWiNFO(?:32|64|64A)?$') {
            $label = 'HWiNFO'
        }
        if ($label) {
            $matches.Add([pscustomobject]@{ Process=$process; Name=$label; ProcessName=$name }) | Out-Null
        }
    }
    return @($matches.ToArray())
}

function Stop-TaC9GpuInterferenceApps {
    $closed = New-Object System.Collections.Generic.List[object]
    foreach ($match in @(Get-TaC9GpuInterferenceProcesses | Sort-Object { $_.Process.Id } -Unique)) {
        $process = $match.Process
        $forced = $false
        try {
            $process.Refresh()
            if ($process.HasExited) { continue }
            if ($process.MainWindowHandle -ne [IntPtr]::Zero) {
                try { [void]$process.CloseMainWindow() } catch {}
                try { [void]$process.WaitForExit(2500) } catch {}
                try { $process.Refresh() } catch {}
            }
            if (-not $process.HasExited) {
                $forced = $true
                Stop-Process -Id $process.Id -Force -ErrorAction Stop
                try { [void]$process.WaitForExit(5000) } catch {}
                try { $process.Refresh() } catch {}
            }
            if (-not $process.HasExited) { throw "$($match.Name) remained open after the close request." }
            $closed.Add([pscustomobject]@{ Name=[string]$match.Name; ProcessName=[string]$match.ProcessName; Forced=$forced }) | Out-Null
            Write-TaC9AutoLog ('GPU PREFLIGHT: closed ' + $match.Name + $(if ($forced) { ' (forced after a normal close timed out).' } else { '.' }))
        } catch {
            throw "Close $($match.Name) before continuing. TaC9 could not stop its process safely: $($_.Exception.Message)"
        }
    }
    return @($closed.ToArray())
}

function Invoke-TaC9AutoGpuAppPreflight {
    Set-TaC9AutoUiStatus 'Closing GPU tuning, overclocking, overlay, and monitoring utilities...' 6
    $closed = @(Stop-TaC9GpuInterferenceApps)
    $state = Read-TaC9AutoState
    $existing = @($state.ClosedGpuApps | ForEach-Object { [string]$_ })
    $names = @($existing + @($closed | ForEach-Object { [string]$_.Name }) | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | Sort-Object -Unique)
    $state.ClosedGpuApps = $names
    $state.GpuAppsClosedUtc = (Get-Date).ToUniversalTime().ToString('o')
    Save-TaC9AutoState $state
    if ($closed.Count -eq 0) {
        Write-TaC9AutoLog 'GPU PREFLIGHT: no known tuning, overclocking, overlay, or monitoring utilities were running.'
    }
    return @($closed)
}

function Test-TaC9AutoNvidiaCompanionDisplayName {
    param([string]$DisplayName)
    if ([string]::IsNullOrWhiteSpace($DisplayName)) { return $false }
    return [bool]($DisplayName.Trim() -match '(?i)^(?:NVIDIA App|(?:NVIDIA )?GeForce Experience|NVIDIA FrameView SDK|NVIDIA Video Effects|NVIDIA Broadcast)(?:\s+\d+(?:\.\d+)*)?$')
}

function Get-TaC9AutoNvidiaCompanionPackages {
    param([string[]]$RegistryRoots = @(
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall',
        'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall',
        'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall'
    ))

    $packages = New-Object System.Collections.Generic.List[object]
    $seen = New-Object 'System.Collections.Generic.HashSet[string]' -ArgumentList ([StringComparer]::OrdinalIgnoreCase)
    foreach ($root in $RegistryRoots) {
        if (-not (Test-Path -LiteralPath $root -PathType Container)) { continue }
        foreach ($key in @(Get-ChildItem -LiteralPath $root -ErrorAction SilentlyContinue)) {
            try {
                $props = Get-ItemProperty -LiteralPath $key.PSPath -ErrorAction Stop
                $displayName = [string]$props.DisplayName
                if (-not (Test-TaC9AutoNvidiaCompanionDisplayName -DisplayName $displayName)) { continue }
                $publisher = [string]$props.Publisher
                if (-not [string]::IsNullOrWhiteSpace($publisher) -and $publisher -notmatch '(?i)NVIDIA') { continue }
                $identity = [string]$key.PSPath
                if (-not $seen.Add($identity)) { continue }
                $packages.Add([pscustomobject][ordered]@{
                    DisplayName = $displayName.Trim()
                    DisplayVersion = [string]$props.DisplayVersion
                    Publisher = $publisher
                    RegistryPath = $identity
                }) | Out-Null
            } catch {}
        }
    }
    return @($packages.ToArray() | Sort-Object DisplayName, RegistryPath)
}

function Write-TaC9AutoNvidiaCompanionInventory {
    param([string]$Phase = 'Before DDU')
    $packages = @(Get-TaC9AutoNvidiaCompanionPackages)
    if ($packages.Count -eq 0) {
        Write-TaC9AutoLog ('NVIDIA COMPANION INVENTORY (' + $Phase + '): no NVIDIA App, GeForce Experience, FrameView SDK, Video Effects, or Broadcast package is registered.')
    } else {
        Write-TaC9AutoLog ('NVIDIA COMPANION INVENTORY (' + $Phase + '): found ' + $packages.Count + ' registered package(s): ' + (($packages | ForEach-Object DisplayName) -join ', ') + '.')
    }
    return @($packages)
}

function Confirm-TaC9AutoNvidiaCompanionsAbsent {
    param([string]$Phase = 'After DDU')
    $remaining = @(Get-TaC9AutoNvidiaCompanionPackages)
    $state = Read-TaC9AutoState
    # Optional companion registrations are reported as notes. Their presence
    # does not override the separate DDU and graphics-driver verification.

    if ($Phase -eq 'After DDU') {
        $state | Add-Member -NotePropertyName NvidiaCompanionInventoryAfterDdu -NotePropertyValue @($remaining | Select-Object DisplayName,DisplayVersion,RegistryPath,Publisher) -Force
    }
    $names = @($remaining | ForEach-Object DisplayName | Sort-Object -Unique)
    $warnings = @(if ($remaining.Count) {
        'Optional NVIDIA software is still registered: ' + ($names -join ', ') + '. These packages were left in place.'
    })
    $state | Add-Member -NotePropertyName RemainingNvidiaCompanionPackages -NotePropertyValue $names -Force
    $state | Add-Member -NotePropertyName NvidiaCompanionWarnings -NotePropertyValue $warnings -Force
    $state.NvidiaCompanionCleanupUtc = (Get-Date).ToUniversalTime().ToString('o')
    $state.NvidiaCompanionCleanupVerified = ($remaining.Count -eq 0)
    Save-TaC9AutoState $state
    if ($remaining.Count) {
        Write-TaC9AutoLog ('NVIDIA COMPANION WARNING (' + $Phase + '): ' + ($warnings -join ' ') + ' Registered: ' + ($names -join ', ') + '.')
        return $false
    }
    Write-TaC9AutoLog ('NVIDIA COMPANION VERIFICATION (' + $Phase + '): NVIDIA App, GeForce Experience, FrameView SDK, Video Effects, and Broadcast are absent. No individual NVIDIA uninstall wizard was launched by TaC9.')
    return $true
}

function Test-TaC9AutoNonDestructiveValidationMode {
    return ($env:TAC9_GPU_AUTO_VALIDATE_PACKAGE_ONLY -eq '1' -or
        $env:TAC9_GPU_AUTO_VALIDATE_MANUAL_DDU_FLOW -eq '1' -or
        $env:TAC9_GPU_AUTO_VALIDATE_DDU_SELECTION_ONLY -eq '1')
}

function Test-TaC9AutoDduRunning {
    try {
        return [bool](Get-Process -Name 'Display Driver Uninstaller' -ErrorAction SilentlyContinue | Select-Object -First 1)
    } catch { return $false }
}

function Test-TaC9AutoInstallReady {
    param([object]$State=(Read-TaC9AutoState))
    return ($State.PackageReady -and $State.DduVerified -and $State.DduCompletedUtc -and
        (Test-TaC9AutoVerifiedGameReadyState -State $State) -and (Test-TaC9AutoCleanPackage $DebloatGpuFolder))
}

function Update-TaC9AutoButtonState {
    $state = Read-TaC9AutoState
    $canContinue = Test-TaC9AutoInstallReady -State $state
    if ($script:TaC9AutoStartButton -and -not $script:TaC9AutoStartButton.IsDisposed) {
        $script:TaC9AutoStartButton.Enabled = (-not $script:TaC9AutoBusy -and -not $canContinue)
    }
    if ($script:TaC9AutoContinueButton -and -not $script:TaC9AutoContinueButton.IsDisposed) {
        $script:TaC9AutoContinueButton.Enabled = (-not $script:TaC9AutoBusy -and $canContinue)
    }
    if ($script:TaC9AutoCloseButton -and -not $script:TaC9AutoCloseButton.IsDisposed) {
        $script:TaC9AutoCloseButton.Enabled = -not $script:TaC9AutoBusy
    }
}

function Initialize-TaC9UiAutomation {
    Add-Type -AssemblyName UIAutomationClient -ErrorAction Stop
    Add-Type -AssemblyName UIAutomationTypes -ErrorAction Stop
}

function Get-TaC9NvErrorMessage {
    param([System.Windows.Automation.AutomationElement]$Root)
    if (-not $Root) { return $null }
    try {
        $nameCondition = New-Object System.Windows.Automation.PropertyCondition(
            [System.Windows.Automation.AutomationElement]::NameProperty,
            'NVCleanstall Error')
        $errorWindow = $Root.FindFirst([System.Windows.Automation.TreeScope]::Descendants,$nameCondition)
        if (-not $errorWindow) { return $null }
        $children = $errorWindow.FindAll([System.Windows.Automation.TreeScope]::Descendants,[System.Windows.Automation.Condition]::TrueCondition)
        foreach ($child in $children) {
            $name = [string]$child.Current.Name
            if ($name -match '^Error:\s*') { return $name }
        }
        return 'NVCleanstall reported an error while preparing the driver package.'
    } catch { return $null }
}

function Assert-TaC9NvNoError {
    param([System.Windows.Automation.AutomationElement]$Root)
    $message = Get-TaC9NvErrorMessage -Root $Root
    if ($message) { throw $message }
}

function Set-TaC9NvBackgroundWindow {
    param([Parameter(Mandatory=$true)][Diagnostics.Process]$Process)
    try { $Process.Refresh() } catch {}
    if ($Process.HasExited -or $Process.MainWindowHandle -eq [IntPtr]::Zero) { return $false }
    [void][TaC9WindowTools]::SetWindowPos(
        $Process.MainWindowHandle,
        [TaC9WindowTools]::HWND_BOTTOM,
        -32000,-32000,0,0,
        ([TaC9WindowTools]::SWP_NOSIZE -bor [TaC9WindowTools]::SWP_NOACTIVATE -bor [TaC9WindowTools]::SWP_SHOWWINDOW))
    return $true
}

function Get-TaC9NvRoot {
    param([Parameter(Mandatory=$true)][Diagnostics.Process]$Process)
    try { $Process.Refresh() } catch {}
    if ($Process.HasExited) { throw 'NVCleanstall closed before the clean driver package was ready.' }
    if ($Process.MainWindowHandle -eq [IntPtr]::Zero) { return $null }
    [void](Set-TaC9NvBackgroundWindow -Process $Process)
    return [System.Windows.Automation.AutomationElement]::FromHandle($Process.MainWindowHandle)
}

function Find-TaC9NvControl {
    param([Parameter(Mandatory=$true)][System.Windows.Automation.AutomationElement]$Root,[string]$AutomationId,[string]$Name)
    if (-not [string]::IsNullOrWhiteSpace($AutomationId)) {
        $condition = New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::AutomationIdProperty,$AutomationId)
        $found = $Root.FindFirst([System.Windows.Automation.TreeScope]::Descendants,$condition)
        if ($found) { return $found }
    }
    if (-not [string]::IsNullOrWhiteSpace($Name)) {
        $condition = New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::NameProperty,$Name)
        return $Root.FindFirst([System.Windows.Automation.TreeScope]::Descendants,$condition)
    }
    return $null
}

function Wait-TaC9NvControl {
    param(
        [Parameter(Mandatory=$true)][Diagnostics.Process]$Process,
        [string]$AutomationId,
        [string]$Name,
        [int]$TimeoutSeconds = 900,
        [string]$WaitingText = 'Waiting for NVCleanstall...'
    )
    $deadline = (Get-Date).AddSeconds($TimeoutSeconds)
    $lastUiUpdate = [datetime]::MinValue
    while ((Get-Date) -lt $deadline) {
        $root = Get-TaC9NvRoot $Process
        if ($root) {
            Assert-TaC9NvNoError -Root $root
            $found = Find-TaC9NvControl -Root $root -AutomationId $AutomationId -Name $Name
            if ($found -and $found.Current.IsEnabled) { return $found }
        }
        if (((Get-Date) - $lastUiUpdate).TotalSeconds -ge 1) {
            Set-TaC9AutoUiStatus $WaitingText
            $lastUiUpdate = Get-Date
        }
        [System.Windows.Forms.Application]::DoEvents()
        Start-Sleep -Milliseconds 250
    }
    throw "Timed out waiting for NVCleanstall control '$AutomationId$Name'."
}

function Invoke-TaC9NvButton {
    param([Parameter(Mandatory=$true)][System.Windows.Automation.AutomationElement]$Element)
    $pattern = $Element.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern)
    $pattern.Invoke()
    Start-Sleep -Milliseconds 250
}

function Set-TaC9NvToggle {
    param([Parameter(Mandatory=$true)][System.Windows.Automation.AutomationElement]$Root,[string]$AutomationId,[bool]$Enabled)
    $element = Find-TaC9NvControl -Root $Root -AutomationId $AutomationId
    if (-not $element) { throw "NVCleanstall option '$AutomationId' was not found." }
    try { $element.GetCurrentPattern([System.Windows.Automation.ScrollItemPattern]::Pattern).ScrollIntoView() } catch {}
    $pattern = $element.GetCurrentPattern([System.Windows.Automation.TogglePattern]::Pattern)
    $target = if ($Enabled) { [System.Windows.Automation.ToggleState]::On } else { [System.Windows.Automation.ToggleState]::Off }
    if ($pattern.Current.ToggleState -ne $target) {
        $pattern.Toggle()
        Start-Sleep -Milliseconds 150
    }
    if ($pattern.Current.ToggleState -ne $target) { throw "NVCleanstall option '$AutomationId' did not accept the requested value." }
}

function Select-TaC9NvRadio {
    param([Parameter(Mandatory=$true)][System.Windows.Automation.AutomationElement]$Root,[string]$AutomationId)
    $element = Find-TaC9NvControl -Root $Root -AutomationId $AutomationId
    if (-not $element) { throw "NVCleanstall choice '$AutomationId' was not found." }
    try { $element.GetCurrentPattern([System.Windows.Automation.SelectionItemPattern]::Pattern).Select() }
    catch {
        try { $element.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke() }
        catch { throw "NVCleanstall choice '$AutomationId' could not be selected." }
    }
    Start-Sleep -Milliseconds 150
}

function Get-TaC9NvControlText {
    param(
        [Parameter(Mandatory=$true)][System.Windows.Automation.AutomationElement]$Root,
        [Parameter(Mandatory=$true)][string]$AutomationId
    )
    $element = Find-TaC9NvControl -Root $Root -AutomationId $AutomationId
    if (-not $element) { return $null }
    $value = [string]$element.Current.Name
    if ([string]::IsNullOrWhiteSpace($value)) {
        try { $value = [string]$element.GetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern).Current.Value } catch {}
    }
    if ([string]::IsNullOrWhiteSpace($value)) { return $null }
    return $value.Trim()
}

function Get-TaC9NvComboItemNames {
    param(
        [Parameter(Mandatory=$true)][System.Windows.Automation.AutomationElement]$Root,
        [Parameter(Mandatory=$true)][string]$AutomationId
    )
    $combo = Find-TaC9NvControl -Root $Root -AutomationId $AutomationId
    if (-not $combo) { throw "NVCleanstall list '$AutomationId' was not found." }
    $expand = $combo.GetCurrentPattern([System.Windows.Automation.ExpandCollapsePattern]::Pattern)
    try {
        if ($expand.Current.ExpandCollapseState -ne [System.Windows.Automation.ExpandCollapseState]::Expanded) {
            $expand.Expand()
            Start-Sleep -Milliseconds 250
        }
        $condition = New-Object System.Windows.Automation.PropertyCondition(
            [System.Windows.Automation.AutomationElement]::ControlTypeProperty,
            [System.Windows.Automation.ControlType]::ListItem)
        $items = $combo.FindAll([System.Windows.Automation.TreeScope]::Descendants,$condition)
        $names = New-Object System.Collections.Generic.List[string]
        foreach ($item in $items) {
            $name = [string]$item.Current.Name
            if (-not [string]::IsNullOrWhiteSpace($name) -and -not $names.Contains($name)) {
                $names.Add($name) | Out-Null
            }
        }
        return @($names.ToArray())
    } finally {
        try { $expand.Collapse() } catch {}
    }
}

function Get-TaC9NvLatestWhqlGameReadyDriver {
    param(
        [Parameter(Mandatory=$true)][string[]]$PackageNames,
        [Parameter(Mandatory=$true)][string]$Platform
    )
    $normalizedPlatform = $Platform.Trim().ToLowerInvariant()
    if ($normalizedPlatform -notin @('desktop','notebook')) {
        throw "Unsupported NVIDIA driver platform '$Platform'."
    }

    $candidates = New-Object System.Collections.Generic.List[object]
    foreach ($packageName in @($PackageNames | Sort-Object -Unique)) {
        if ([string]::IsNullOrWhiteSpace($packageName)) { continue }
        $name = $packageName.Trim()
        $lower = $name.ToLowerInvariant()
        if ($lower -notmatch '^(?<version>[0-9]{3,4}[.][0-9]{2})-') { continue }
        $driverVersion = $matches.version
        if ($lower -notmatch ('-' + [regex]::Escape($normalizedPlatform) + '-')) { continue }
        if ($lower -notmatch '-dch-whql$') { continue }
        if ($lower -match '-(nsd|studio|beta|hotfix)-') { continue }

        $candidates.Add([pscustomobject][ordered]@{
            PackageName = $name
            Version = $driverVersion
            Branch = 'Game Ready'
            Certification = 'WHQL'
            Platform = $normalizedPlatform
            PackageType = 'DCH'
        }) | Out-Null
    }

    if ($candidates.Count -eq 0) {
        throw "NVCleanstall did not offer a compatible WHQL Game Ready DCH driver for the detected $normalizedPlatform GPU. No driver was downloaded and DDU was not opened."
    }
    return @($candidates | Sort-Object @{Expression={ [version]$_.Version }; Descending=$true}, @{Expression={ $_.PackageName }; Descending=$false})[0]
}

function Get-TaC9NvDeviceCode {
    param([string]$DeviceName)
    if (-not [string]::IsNullOrWhiteSpace($DeviceName) -and $DeviceName -match '[(](?<code>[0-9A-Fa-f]{4})[)]\s*$') {
        return $matches.code.ToUpperInvariant()
    }
    try {
        $devices = @(Get-CimInstance -ClassName Win32_PnPEntity -ErrorAction SilentlyContinue |
            Where-Object { [string]$_.PNPDeviceID -match '(?i)^PCI\\VEN_10DE&DEV_[0-9A-F]{4}' })
        foreach ($device in $devices) {
            if ([string]$device.PNPDeviceID -match '(?i)VEN_10DE&DEV_(?<code>[0-9A-F]{4})') {
                return $matches.code.ToUpperInvariant()
            }
        }
    } catch {}
    return $null
}

function Select-TaC9NvLatestWhqlGameReadyDriver {
    param([Parameter(Mandatory=$true)][Diagnostics.Process]$Process,[int]$TimeoutSeconds = 60)
    $manual = Wait-TaC9NvControl -Process $Process -AutomationId 'RadioPickVersion' -TimeoutSeconds 30 -WaitingText 'Loading the compatible NVIDIA driver list...'
    $root = Get-TaC9NvRoot $Process
    Select-TaC9NvRadio -Root $root -AutomationId 'RadioPickVersion'

    $mobileText = Get-TaC9NvControlText -Root $root -AutomationId 'CurrentHardwareMobile'
    $platform = if ($mobileText -match '(?i)^Yes$') { 'notebook' } else { 'desktop' }
    $deviceName = Get-TaC9NvControlText -Root $root -AutomationId 'DeviceName'
    $deviceCode = Get-TaC9NvDeviceCode -DeviceName $deviceName
    if ([string]::IsNullOrWhiteSpace($deviceCode)) {
        throw 'TaC9 could not identify the NVIDIA PCI device ID, so driver compatibility could not be proven. No driver was downloaded and DDU was not opened.'
    }

    $deadline = (Get-Date).AddSeconds($TimeoutSeconds)
    $choice = $null
    $lastError = $null
    while ((Get-Date) -lt $deadline -and -not $choice) {
        $root = Get-TaC9NvRoot $Process
        Assert-TaC9NvNoError -Root $root
        try {
            $names = @(Get-TaC9NvComboItemNames -Root $root -AutomationId 'ComboVersion')
            $choice = Get-TaC9NvLatestWhqlGameReadyDriver -PackageNames $names -Platform $platform
        } catch {
            $lastError = $_.Exception.Message
            Set-TaC9AutoUiStatus 'Waiting for the compatible WHQL Game Ready driver list...'
            [System.Windows.Forms.Application]::DoEvents()
            Start-Sleep -Milliseconds 500
        }
    }
    if (-not $choice) {
        if ([string]::IsNullOrWhiteSpace($lastError)) { $lastError = 'The compatible NVIDIA driver list did not finish loading.' }
        throw $lastError
    }

    $root = Get-TaC9NvRoot $Process
    Set-TaC9NvComboValue -Root $root -AutomationId 'ComboVersion' -Value $choice.PackageName
    $combo = Find-TaC9NvControl -Root $root -AutomationId 'ComboVersion'
    $selected = @()
    try { $selected = @($combo.GetCurrentPattern([System.Windows.Automation.SelectionPattern]::Pattern).Current.GetSelection() | ForEach-Object { $_.Current.Name }) } catch {}
    if ($selected -notcontains $choice.PackageName) {
        throw 'NVCleanstall did not retain the verified Game Ready driver selection. No driver was downloaded and DDU was not opened.'
    }

    $choice | Add-Member -NotePropertyName GpuName -NotePropertyValue $deviceName -Force
    $choice | Add-Member -NotePropertyName DeviceCode -NotePropertyValue $deviceCode -Force
    Write-TaC9AutoLog ('Selected latest compatible NVIDIA driver: GPU=' + $deviceName + '; Branch=Game Ready; Version=' + $choice.Version + '; Certification=WHQL; Platform=' + $choice.Platform + '; Type=DCH; Package=' + $choice.PackageName + '.')
    return $choice
}

function Set-TaC9NvComponent {
    param([Parameter(Mandatory=$true)][System.Windows.Automation.AutomationElement]$Root,[string]$Component,[bool]$Enabled)
    $list = Find-TaC9NvControl -Root $Root -AutomationId 'List'
    if (-not $list) { throw 'NVCleanstall component list was not found.' }
    $items = $list.FindAll([System.Windows.Automation.TreeScope]::Children,[System.Windows.Automation.Condition]::TrueCondition)
    $item = $null
    foreach ($candidate in $items) {
        if ($candidate.Current.Name -eq $Component) { $item = $candidate; break }
    }
    if (-not $item) { throw "NVCleanstall component '$Component' was not found." }
    $condition = New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::ControlTypeProperty,[System.Windows.Automation.ControlType]::CheckBox)
    $checkbox = $item.FindFirst([System.Windows.Automation.TreeScope]::Descendants,$condition)
    if (-not $checkbox) { throw "NVCleanstall component '$Component' does not expose a checkbox." }
    $pattern = $checkbox.GetCurrentPattern([System.Windows.Automation.TogglePattern]::Pattern)
    $target = if ($Enabled) { [System.Windows.Automation.ToggleState]::On } else { [System.Windows.Automation.ToggleState]::Off }
    if ($pattern.Current.ToggleState -ne $target) { $pattern.Toggle(); Start-Sleep -Milliseconds 120 }
    if ($pattern.Current.ToggleState -ne $target) { throw "NVCleanstall component '$Component' did not accept the requested value." }
}

function Get-TaC9NvComponentStates {
    param([Parameter(Mandatory=$true)][System.Windows.Automation.AutomationElement]$Root)
    $list = Find-TaC9NvControl -Root $Root -AutomationId 'List'
    if (-not $list) { throw 'NVCleanstall component list was not found.' }
    $condition = New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::ControlTypeProperty,[System.Windows.Automation.ControlType]::CheckBox)
    $items = $list.FindAll([System.Windows.Automation.TreeScope]::Children,[System.Windows.Automation.Condition]::TrueCondition)
    $states = New-Object System.Collections.Generic.List[object]
    foreach ($candidate in $items) {
        $name = [string]$candidate.Current.Name
        if ([string]::IsNullOrWhiteSpace($name)) { continue }
        $checkbox = $candidate.FindFirst([System.Windows.Automation.TreeScope]::Descendants,$condition)
        if (-not $checkbox) { continue }
        $pattern = $checkbox.GetCurrentPattern([System.Windows.Automation.TogglePattern]::Pattern)
        $states.Add([pscustomobject][ordered]@{
            Name = $name
            Enabled = ($pattern.Current.ToggleState -ne [System.Windows.Automation.ToggleState]::Off)
        }) | Out-Null
    }
    if ($states.Count -eq 0) { throw 'NVCleanstall did not expose any selectable driver components.' }
    return @($states.ToArray())
}

function Set-TaC9NvDriverOnlyComponents {
    param([Parameter(Mandatory=$true)][System.Windows.Automation.AutomationElement]$Root)
    $allowed = @('Display Driver','Microsoft Visual C 2017 Runtimes','PhysX')
    $before = @(Get-TaC9NvComponentStates -Root $Root)
    foreach ($component in $before) {
        Set-TaC9NvComponent -Root $Root -Component ([string]$component.Name) -Enabled ($allowed -contains [string]$component.Name)
    }
    Start-Sleep -Milliseconds 250
    $after = @(Get-TaC9NvComponentStates -Root $Root)
    $missing = @($allowed | Where-Object { $required = $_; -not ($after | Where-Object { $_.Name -eq $required -and $_.Enabled }) })
    $unexpected = @($after | Where-Object { $_.Enabled -and $allowed -notcontains $_.Name } | Select-Object -ExpandProperty Name)
    if ($missing.Count -gt 0 -or $unexpected.Count -gt 0) {
        $details = @()
        if ($missing.Count -gt 0) { $details += ('required component(s) not enabled: ' + ($missing -join ', ')) }
        if ($unexpected.Count -gt 0) { $details += ('unapproved component(s) still enabled: ' + ($unexpected -join ', ')) }
        throw ('NVCleanstall driver-only selection verification failed; ' + ($details -join '; ') + '. DDU was not opened.')
    }
    return @($after)
}

function Set-TaC9NvComboValue {
    param([Parameter(Mandatory=$true)][System.Windows.Automation.AutomationElement]$Root,[string]$AutomationId,[string]$Value)
    $combo = Find-TaC9NvControl -Root $Root -AutomationId $AutomationId
    if (-not $combo) { throw "NVCleanstall list '$AutomationId' was not found." }
    Assert-TaC9NvNoError -Root $Root
    $expand = $combo.GetCurrentPattern([System.Windows.Automation.ExpandCollapsePattern]::Pattern)
    if ($expand.Current.ExpandCollapseState -ne [System.Windows.Automation.ExpandCollapseState]::Expanded) {
        $expand.Expand()
        Start-Sleep -Milliseconds 200
    }
    $container = $combo.GetCurrentPattern([System.Windows.Automation.ItemContainerPattern]::Pattern)
    $item = $container.FindItemByProperty($null,[System.Windows.Automation.AutomationElement]::NameProperty,$Value)
    if (-not $item) { throw "NVCleanstall list '$AutomationId' does not contain '$Value'." }
    $item.GetCurrentPattern([System.Windows.Automation.SelectionItemPattern]::Pattern).Select()
    try { $expand.Collapse() } catch {}
    Start-Sleep -Milliseconds 150
    $selected = @()
    try { $selected = @($combo.GetCurrentPattern([System.Windows.Automation.SelectionPattern]::Pattern).Current.GetSelection() | ForEach-Object { $_.Current.Name }) } catch {}
    if ($selected -notcontains $Value) { throw "NVCleanstall list '$AutomationId' did not select '$Value'." }
}

function Get-TaC9NvWorkspace {
    return (Join-Path ([IO.Path]::GetTempPath()) 'NVCleanstall')
}

function Clear-TaC9NvWorkspace {
    $tempRoot = [IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')
    $workspace = [IO.Path]::GetFullPath((Get-TaC9NvWorkspace)).TrimEnd('\')
    if (-not $workspace.StartsWith($tempRoot + '\',[StringComparison]::OrdinalIgnoreCase) -or
        [IO.Path]::GetFileName($workspace) -ine 'NVCleanstall') {
        throw "Refusing to clear an unsafe NVCleanstall workspace path: $workspace"
    }
    if (Test-Path -LiteralPath $workspace) {
        Remove-Item -LiteralPath $workspace -Recurse -Force -ErrorAction Stop
    }
}

function Wait-TaC9NvDriverInfSet {
    param([Parameter(Mandatory=$true)][Diagnostics.Process]$Process,[int]$TimeoutSeconds = 180)
    $displayDriver = Join-Path (Get-TaC9NvWorkspace) 'Display.Driver'
    $deadline = (Get-Date).AddSeconds($TimeoutSeconds)
    while ((Get-Date) -lt $deadline) {
        $root = Get-TaC9NvRoot $Process
        Assert-TaC9NvNoError -Root $root
        $infFiles = @(Get-ChildItem -LiteralPath $displayDriver -File -Filter '*.inf' -ErrorAction SilentlyContinue)
        if ($infFiles.Count -ge 5) { return $infFiles }
        Set-TaC9AutoUiStatus 'Waiting for the complete NVIDIA driver dependency set...'
        [System.Windows.Forms.Application]::DoEvents()
        Start-Sleep -Milliseconds 500
    }
    throw 'NVCleanstall did not download a complete NVIDIA INF set. The optimized download path was not used.'
}

function Get-TaC9NvPackagePayloadAudit {
    param([string]$Folder)
    $allowedDirectories = @('Display.Driver','MSVCRT','NVI2','PhysX')
    $directories = if (Test-Path -LiteralPath $Folder -PathType Container) {
        @(Get-ChildItem -LiteralPath $Folder -Directory -Force -ErrorAction Stop | Select-Object -ExpandProperty Name)
    } else { @() }
    $missing = @($allowedDirectories | Where-Object { $directories -notcontains $_ })
    $unexpected = @($directories | Where-Object { $allowedDirectories -notcontains $_ })
    $nvidiaAppPayloads = @($unexpected | Where-Object {
        $_ -match '(?i)(?:^|[._ -])(?:NvApp|NVIDIA[._ -]?App|GeForce[._ -]?Experience|GFExperience|ShadowPlay|FrameView|Broadcast|VirtualAudio|NvTelemetry|NvCamera|NvBackend)(?:$|[._ -])'
    })
    return [pscustomobject][ordered]@{
        Valid = ($missing.Count -eq 0 -and $unexpected.Count -eq 0)
        AllowedDirectories = @($allowedDirectories)
        Directories = @($directories | Sort-Object)
        Missing = @($missing)
        Unexpected = @($unexpected)
        NvidiaAppPayloads = @($nvidiaAppPayloads)
    }
}

function Test-TaC9AutoCleanPackage {
    param([string]$Folder,[switch]$BasicOnly)
    if ([string]::IsNullOrWhiteSpace($Folder) -or -not (Test-Path -LiteralPath $Folder -PathType Container)) { return $false }
    foreach ($relative in @('setup.exe','setup.cfg','setup.nv','NVCleanstall.ini','Display.Driver','NVI2')) {
        if (-not (Test-Path -LiteralPath (Join-Path $Folder $relative))) { return $false }
    }
    if ($BasicOnly) { return $true }
    return [bool](Get-TaC9NvPackagePayloadAudit -Folder $Folder).Valid
}

function Confirm-TaC9NvGameReadyPackage {
    param(
        [Parameter(Mandatory=$true)][string]$Folder,
        [Parameter(Mandatory=$true)][object]$Selection
    )
    if (-not (Test-TaC9AutoCleanPackage $Folder -BasicOnly)) { throw 'The selected NVIDIA package is incomplete.' }
    $payloadAudit = Get-TaC9NvPackagePayloadAudit -Folder $Folder
    if ($payloadAudit.NvidiaAppPayloads.Count -gt 0) {
        throw ('The prepared NVIDIA package contains NVIDIA App or related payloads: ' + ($payloadAudit.NvidiaAppPayloads -join ', ') + '. The package was rejected and DDU was not opened.')
    }
    if ($payloadAudit.Missing.Count -gt 0) {
        throw ('The prepared NVIDIA package is missing required driver-only payloads: ' + ($payloadAudit.Missing -join ', ') + '. DDU was not opened.')
    }
    if ($payloadAudit.Unexpected.Count -gt 0) {
        throw ('The prepared NVIDIA package contains unapproved component payloads: ' + ($payloadAudit.Unexpected -join ', ') + '. The package was rejected and DDU was not opened.')
    }

    $setupConfig = Join-Path $Folder 'setup.cfg'
    try { [xml]$setupXml = Get-Content -LiteralPath $setupConfig -Raw -ErrorAction Stop }
    catch { throw 'The NVIDIA package setup.cfg could not be read for version verification.' }
    $packageVersion = [string]$setupXml.setup.version
    if ([string]::IsNullOrWhiteSpace($packageVersion) -or $packageVersion -ne [string]$Selection.Version) {
        throw "NVIDIA package version verification failed. Selected $($Selection.Version), package contains $packageVersion. DDU was not opened."
    }

    $deviceListPath = Join-Path $Folder 'ListDevices.txt'
    if (-not (Test-Path -LiteralPath $deviceListPath -PathType Leaf)) {
        throw 'The NVIDIA package device manifest is missing. DDU was not opened.'
    }
    $deviceList = Get-Content -LiteralPath $deviceListPath -Raw -ErrorAction Stop
    if ($deviceList -notmatch '(?i)Package name:\s*GeForce') {
        throw 'The prepared package is not identified as a GeForce package. DDU was not opened.'
    }
    if ($deviceList -notmatch '"NSD"\s*:\s*\{\s*"State"\s*:\s*"0"') {
        throw 'The prepared package is not verified as Game Ready (NSD must be disabled). DDU was not opened.'
    }
    if ($deviceList -notmatch '"DCH"\s*:\s*\{\s*"State"\s*:\s*"1"') {
        throw 'The prepared package is not verified as DCH. DDU was not opened.'
    }

    $deviceCode = [string]$Selection.DeviceCode
    if ([string]::IsNullOrWhiteSpace($deviceCode) -or $deviceCode -notmatch '^[0-9A-Fa-f]{4}$') {
        throw 'The selected GPU device ID is unavailable for package compatibility verification. DDU was not opened.'
    }
    $deviceToken = 'DEV_' + $deviceCode.ToUpperInvariant()
    $matchingInfFiles = New-Object System.Collections.Generic.List[string]
    foreach ($inf in @(Get-ChildItem -LiteralPath (Join-Path $Folder 'Display.Driver') -File -Filter '*.inf' -ErrorAction Stop)) {
        if (Select-String -LiteralPath $inf.FullName -SimpleMatch -Pattern $deviceToken -Quiet) {
            $matchingInfFiles.Add($inf.Name) | Out-Null
        }
    }
    if ($matchingInfFiles.Count -eq 0) {
        throw "The latest Game Ready package does not contain support for NVIDIA device $deviceToken. DDU was not opened."
    }

    return [pscustomobject][ordered]@{
        Version = $packageVersion
        Branch = 'Game Ready'
        Certification = 'WHQL'
        PackageType = 'DCH'
        Compatibility = ('Verified ' + $deviceToken + ' in ' + $matchingInfFiles.Count + ' NVIDIA INF file(s)')
        Payload = ($payloadAudit.Directories -join ', ')
        NvidiaAppExcluded = $true
        MatchingInfFiles = @($matchingInfFiles.ToArray())
    }
}

function Set-TaC9AutoDriverSelectionState {
    param(
        [Parameter(Mandatory=$true)][object]$State,
        [Parameter(Mandatory=$true)][object]$Selection,
        [Parameter(Mandatory=$true)][object]$Validation
    )
    $State.SelectedGpu = [string]$Selection.GpuName
    $State.SelectedDriverPackage = [string]$Selection.PackageName
    $State.SelectedDriverVersion = [string]$Selection.Version
    $State.SelectedDriverBranch = 'Game Ready'
    $State.SelectedDriverCertification = 'WHQL'
    $State.SelectedDriverPlatform = [string]$Selection.Platform
    $State.SelectedDriverType = 'DCH'
    $State.SelectedDriverCompatibility = [string]$Validation.Compatibility
    $State.DriverSelectionVerified = $true
}

function Test-TaC9AutoVerifiedGameReadyState {
    param([Parameter(Mandatory=$true)][object]$State)
    return ([bool]$State.DriverSelectionVerified -and
        [string]$State.SelectedDriverBranch -eq 'Game Ready' -and
        [string]$State.SelectedDriverCertification -eq 'WHQL' -and
        [string]$State.SelectedDriverType -eq 'DCH' -and
        -not [string]::IsNullOrWhiteSpace([string]$State.SelectedDriverVersion) -and
        -not [string]::IsNullOrWhiteSpace([string]$State.SelectedDriverCompatibility))
}

function Reset-TaC9AutoCleanPackageDestination {
    $desktopRoot = [IO.Path]::GetFullPath((Join-Path ([Environment]::GetFolderPath('Desktop')) 'TaC-_-9s Opti Folder')).TrimEnd('\')
    $destination = [IO.Path]::GetFullPath($DebloatGpuFolder).TrimEnd('\')
    $expectedDestination = [IO.Path]::GetFullPath((Join-Path $desktopRoot 'DEBLOAT GPU')).TrimEnd('\')
    if (-not [string]::Equals($destination,$expectedDestination,[StringComparison]::OrdinalIgnoreCase)) {
        throw "Refusing to clear an unexpected GPU package path: $destination"
    }

    New-Item -ItemType Directory -Path $desktopRoot -Force -ErrorAction Stop | Out-Null
    if (Test-Path -LiteralPath $destination -PathType Container) {
        Get-ChildItem -LiteralPath $destination -Force -ErrorAction Stop |
            Remove-Item -Recurse -Force -ErrorAction Stop
    } elseif (Test-Path -LiteralPath $destination) {
        throw "The GPU package destination is not a folder: $destination"
    } else {
        New-Item -ItemType Directory -Path $destination -Force -ErrorAction Stop | Out-Null
    }

    if (@(Get-ChildItem -LiteralPath $destination -Force -ErrorAction Stop).Count -ne 0) {
        throw 'The old DEBLOAT GPU package could not be cleared completely. NVCleanstall and DDU were not started.'
    }
    Write-TaC9AutoLog 'Cleared the existing DEBLOAT GPU package. A fresh NVCleanstall build is required for this run.'
    return $destination
}

function Install-TaC9AutoCleanPackage {
    param([Parameter(Mandatory=$true)][string]$SourceFolder)
    if (-not (Test-TaC9AutoCleanPackage $SourceFolder)) { throw 'The NVCleanstall output is incomplete.' }
    $desktopRoot = Join-Path ([Environment]::GetFolderPath('Desktop')) 'TaC-_-9s Opti Folder'
    $destination = Join-Path $desktopRoot 'DEBLOAT GPU'
    $staging = Join-Path $desktopRoot ('DEBLOAT GPU.staging.' + [guid]::NewGuid().ToString('N'))
    $backup = Join-Path $desktopRoot 'DEBLOAT GPU.previous'
    New-Item -ItemType Directory -Path $desktopRoot -Force | Out-Null
    New-Item -ItemType Directory -Path $staging -Force | Out-Null
    try {
        Get-ChildItem -LiteralPath $SourceFolder -Force -ErrorAction Stop | Copy-Item -Destination $staging -Recurse -Force -ErrorAction Stop
        if (-not (Test-TaC9AutoCleanPackage $staging)) { throw 'The copied clean-driver package failed validation.' }
        if (Test-Path -LiteralPath $backup) { Remove-Item -LiteralPath $backup -Recurse -Force -ErrorAction Stop }
        if (Test-Path -LiteralPath $destination) { Move-Item -LiteralPath $destination -Destination $backup -Force -ErrorAction Stop }
        Move-Item -LiteralPath $staging -Destination $destination -Force -ErrorAction Stop
        if (Test-Path -LiteralPath $backup) { Remove-Item -LiteralPath $backup -Recurse -Force -ErrorAction SilentlyContinue }
        return $destination
    } catch {
        if (-not (Test-Path -LiteralPath $destination) -and (Test-Path -LiteralPath $backup)) {
            try { Move-Item -LiteralPath $backup -Destination $destination -Force } catch {}
        }
        throw
    } finally {
        if (Test-Path -LiteralPath $staging) { Remove-Item -LiteralPath $staging -Recurse -Force -ErrorAction SilentlyContinue }
    }
}

function Start-TaC9AutoNvCleanPackageBuild {
    Initialize-TaC9UiAutomation
    $version = [Diagnostics.FileVersionInfo]::GetVersionInfo($NvCleanstallBundled).ProductVersion
    if ([string]::IsNullOrWhiteSpace($version) -or -not $version.StartsWith('1.19.0')) {
        throw "Automatic mode is validated for bundled NVCleanstall v1.19.0. Found: $version"
    }
    if (Get-Process -Name 'NVCleanstall*' -ErrorAction SilentlyContinue) {
        throw 'Close the existing NVCleanstall window, then start Automatic Normal Install again.'
    }

    Clear-TaC9NvWorkspace
    $buildStartedUtc = [datetime]::UtcNow
    Set-TaC9AutoUiStatus ("Starting verified NVCleanstall {0} package builder..." -f $version) 11
    $process = Start-Process -FilePath $NvCleanstallBundled -WorkingDirectory (Split-Path $NvCleanstallBundled -Parent) -WindowStyle Hidden -PassThru
    $backgroundDeadline = (Get-Date).AddSeconds(15)
    while ((Get-Date) -lt $backgroundDeadline) {
        try { $process.Refresh() } catch {}
        if ($process.HasExited) { throw 'NVCleanstall closed before its background package builder was ready.' }
        if (Set-TaC9NvBackgroundWindow -Process $process) { break }
        Start-Sleep -Milliseconds 50
    }
    if ($process.MainWindowHandle -eq [IntPtr]::Zero) {
        throw 'NVCleanstall did not expose its background automation window within 15 seconds.'
    }
    Write-TaC9AutoLog ('Started NVCleanstall ' + $version + ' in the background for a fresh package build.')
    $runState = Read-TaC9AutoState
    $runState.NvCleanstallVersion = [string]$version
    $runState.NvCleanstallLaunchedUtc = (Get-Date).ToUniversalTime().ToString('o')
    $runState.NvCleanstallCompletedUtc = $null
    $runState.NvCleanstallPackageVerified = $false
    Save-TaC9AutoState $runState
    try {
        [void](Wait-TaC9NvControl -Process $process -AutomationId 'RadioPickVersion' -TimeoutSeconds 30 -WaitingText 'Opening NVCleanstall...')
        $root = Get-TaC9NvRoot $process
        Set-TaC9NvToggle -Root $root -AutomationId 'UseFallbackServers' -Enabled $true
        Write-TaC9AutoLog 'Enabled the dependency-safe full NVIDIA driver download path.'
        $selection = Select-TaC9NvLatestWhqlGameReadyDriver -Process $process
        Invoke-TaC9NvButton (Wait-TaC9NvControl -Process $process -AutomationId 'ButtonNext' -TimeoutSeconds 30)

        [void](Wait-TaC9NvControl -Process $process -AutomationId 'ButtonMinimum' -TimeoutSeconds 1800 -WaitingText ('Downloading NVIDIA Game Ready ' + $selection.Version + ' WHQL...'))
        $root = Get-TaC9NvRoot $process
        Write-TaC9AutoLog 'NVCleanstall component page is ready. TaC9 is not using the Minimum, Recommended, or All preset buttons.'
        $componentSelection = @(Set-TaC9NvDriverOnlyComponents -Root $root)
        $enabledComponents = @($componentSelection | Where-Object Enabled | ForEach-Object { [string]$_.Name })
        $disabledComponents = @($componentSelection | Where-Object { -not $_.Enabled } | ForEach-Object { [string]$_.Name })
        Write-TaC9AutoLog ('NVCleanstall component verification: ENABLED=[' + ($enabledComponents -join ', ') + ']; DISABLED=[' + ($disabledComponents -join ', ') + '].')
        Write-TaC9AutoLog ('Enforced the driver-only NVCleanstall allowlist across ' + $componentSelection.Count + ' selectable component(s). NVIDIA App and all other optional components are disabled.')
        Invoke-TaC9NvButton (Wait-TaC9NvControl -Process $process -AutomationId 'ButtonNext' -TimeoutSeconds 30)

        [void](Wait-TaC9NvControl -Process $process -AutomationId 'DisableInstallerTelemetry' -TimeoutSeconds 1800 -WaitingText 'Building the clean NVIDIA component list...')
        $infFiles = @(Wait-TaC9NvDriverInfSet -Process $process)
        Write-TaC9AutoLog ('Validated the full NVIDIA INF dependency set: ' + $infFiles.Count + ' files.')
        $root = Get-TaC9NvRoot $process
        Set-TaC9NvToggle -Root $root -AutomationId 'ShowExpertOptions' -Enabled $true
        Set-TaC9NvToggle -Root $root -AutomationId 'DisableInstallerTelemetry' -Enabled $true
        Set-TaC9NvToggle -Root $root -AutomationId 'Unattended' -Enabled $true
        Set-TaC9NvToggle -Root $root -AutomationId 'UnattendedReboot' -Enabled $false
        Set-TaC9NvToggle -Root $root -AutomationId 'CleanInstall' -Enabled $true
        Set-TaC9NvToggle -Root $root -AutomationId 'InstallDCHControlPanel' -Enabled $false
        Set-TaC9NvToggle -Root $root -AutomationId 'DisableMPO' -Enabled $false
        Write-TaC9AutoLog 'Verified Disable Multiplane Overlay (MPO) is unchecked; the driver package will not disable MPO.'
        Set-TaC9NvToggle -Root $root -AutomationId 'DisableNvCamera' -Enabled $true
        Set-TaC9NvToggle -Root $root -AutomationId 'DisableDriverTelemetry' -Enabled $true
        Set-TaC9NvToggle -Root $root -AutomationId 'DisableNvContainer' -Enabled $false
        Set-TaC9NvToggle -Root $root -AutomationId 'DisableHDAudioSleepTimer' -Enabled $true
        Set-TaC9NvToggle -Root $root -AutomationId 'EnableMSI' -Enabled $true
        Set-TaC9NvComboValue -Root $root -AutomationId 'MSIPolicy' -Value 'Default'
        Set-TaC9NvComboValue -Root $root -AutomationId 'MSIPriority' -Value 'High'
        Set-TaC9NvToggle -Root $root -AutomationId 'DisableHDCP' -Enabled $false
        Set-TaC9NvToggle -Root $root -AutomationId 'NvEncPatch' -Enabled $false
        Set-TaC9NvToggle -Root $root -AutomationId 'RebuildSignatureEAC' -Enabled $true
        Set-TaC9NvToggle -Root $root -AutomationId 'SkipUnsignedDriverWarning' -Enabled $true
        Assert-TaC9NvNoError -Root $root
        Invoke-TaC9NvButton (Wait-TaC9NvControl -Process $process -AutomationId 'ButtonNext' -TimeoutSeconds 30)

        [void](Wait-TaC9NvControl -Process $process -AutomationId 'ShowInFolder' -TimeoutSeconds 1800 -WaitingText 'Finalizing the clean NVIDIA package...')
        $deadline = (Get-Date).AddSeconds(60)
        $output = $null
        while ((Get-Date) -lt $deadline -and -not $output) {
            $workspace = Get-TaC9NvWorkspace
            if (Test-TaC9AutoCleanPackage $workspace -BasicOnly) {
                $marker = Get-Item -LiteralPath (Join-Path $workspace 'NVCleanstall.ini') -ErrorAction SilentlyContinue
                if ($marker -and $marker.LastWriteTimeUtc -ge $buildStartedUtc.AddSeconds(-5)) { $output = $workspace }
            }
            if (-not $output) {
                try {
                    $candidate = Find-TaC9LatestNVCleanstallOutputFolder
                    if ($candidate) {
                        $marker = Get-Item -LiteralPath (Join-Path $candidate 'NVCleanstall.ini') -ErrorAction SilentlyContinue
                        if ($marker -and $marker.LastWriteTimeUtc -ge $buildStartedUtc.AddSeconds(-5)) { $output = $candidate }
                    }
                } catch {}
            }
            if (-not $output) { Start-Sleep -Milliseconds 500; [System.Windows.Forms.Application]::DoEvents() }
        }
        if (-not $output -or -not (Test-TaC9AutoCleanPackage $output -BasicOnly)) {
            throw 'NVCleanstall finished, but TaC9 could not validate a package created by this run. DDU was not opened.'
        }
        $validation = Confirm-TaC9NvGameReadyPackage -Folder $output -Selection $selection
        Write-TaC9AutoLog ('Verified downloaded NVIDIA package: Branch=' + $validation.Branch + '; Version=' + $validation.Version + '; Certification=' + $validation.Certification + '; Type=' + $validation.PackageType + '; Payload=' + $validation.Payload + '; NVIDIA App=Excluded; Compatibility=' + $validation.Compatibility + '.')
        $installedPath = Install-TaC9AutoCleanPackage -SourceFolder $output
        $installedValidation = Confirm-TaC9NvGameReadyPackage -Folder $installedPath -Selection $selection
        Write-TaC9AutoLog ('Verified copied driver-only NVIDIA package before DDU: Payload=' + $installedValidation.Payload + '; NVIDIA App=Excluded; ' + $installedValidation.Compatibility + '.')
        $runState = Read-TaC9AutoState
        $runState.NvCleanstallCompletedUtc = (Get-Date).ToUniversalTime().ToString('o')
        $runState.NvCleanstallPackageVerified = $true
        Save-TaC9AutoState $runState
        Set-TaC9AutoUiStatus ("NVCleanstall {0} completed and its clean package passed compatibility validation." -f $version) 39
        return [pscustomobject][ordered]@{
            Path = $installedPath
            Selection = $selection
            Validation = $installedValidation
        }
    } finally {
        try {
            if ($process -and -not $process.HasExited) {
                [void]$process.CloseMainWindow()
                if (-not $process.WaitForExit(3000)) {
                    Stop-Process -Id $process.Id -Force -ErrorAction Stop
                    [void]$process.WaitForExit(3000)
                }
            }
        } catch {}
    }
}

function Invoke-TaC9AutoPauseUpdates {
    $result = [pscustomobject]@{ OwnsPause=$false; StatePath=(Join-Path (Get-TaC9AutoDataRoot) 'update-pause.json'); Reason='No change' }
    try {
        $check = Test-TaC9WindowsUpdateUsable
        if (-not $check.Usable) { $result.Reason = $check.Reason; return $result }
        if (Test-TaC9WindowsUpdateAlreadyPaused) { $result.Reason = 'Windows Update was already paused.'; return $result }
        $path = 'HKLM:\SOFTWARE\Microsoft\WindowsUpdate\UX\Settings'
        New-Item -Path $path -Force | Out-Null
        $names = @('PauseUpdatesStartTime','PauseUpdatesExpiryTime','PauseQualityUpdatesStartTime','PauseQualityUpdatesEndTime','PauseFeatureUpdatesStartTime','PauseFeatureUpdatesEndTime')
        $previous = @()
        foreach ($name in $names) {
            $exists = $false; $value = $null
            try { $value = Get-ItemPropertyValue -Path $path -Name $name -ErrorAction Stop; $exists = $true } catch {}
            $previous += [pscustomobject]@{ Name=$name; Exists=$exists; Value=$value }
        }
        $start = (Get-Date).ToUniversalTime(); $end = $start.AddDays(7)
        $startText = $start.ToString('yyyy-MM-ddTHH:mm:ssZ'); $endText = $end.ToString('yyyy-MM-ddTHH:mm:ssZ')
        foreach ($name in @('PauseUpdatesStartTime','PauseQualityUpdatesStartTime','PauseFeatureUpdatesStartTime')) { New-ItemProperty -Path $path -Name $name -Value $startText -PropertyType String -Force | Out-Null }
        foreach ($name in @('PauseUpdatesExpiryTime','PauseQualityUpdatesEndTime','PauseFeatureUpdatesEndTime')) { New-ItemProperty -Path $path -Name $name -Value $endText -PropertyType String -Force | Out-Null }
        [pscustomobject]@{ SchemaVersion=1; OwnsPause=$true; Path=$path; Previous=$previous; CreatedUtc=$start.ToString('o') } | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $result.StatePath -Encoding UTF8 -Force
        $result.OwnsPause = $true
        $result.Reason = 'Temporarily paused by TaC9.'
        return $result
    } catch {
        $result.Reason = 'Pause skipped: ' + $_.Exception.Message
        return $result
    }
}

function Restore-TaC9AutoUpdatePause {
    param([object]$PauseResult)
    if (-not $PauseResult -or -not $PauseResult.OwnsPause) { return }
    $statePath = [string]$PauseResult.StatePath
    if (-not (Test-Path -LiteralPath $statePath -PathType Leaf)) { return }
    try {
        $saved = Get-Content -LiteralPath $statePath -Raw | ConvertFrom-Json
        if (-not $saved.OwnsPause) { return }
        foreach ($entry in @($saved.Previous)) {
            if ($entry.Exists) { New-ItemProperty -Path $saved.Path -Name $entry.Name -Value $entry.Value -PropertyType String -Force | Out-Null }
            else { Remove-ItemProperty -Path $saved.Path -Name $entry.Name -Force -ErrorAction SilentlyContinue }
        }
        Remove-Item -LiteralPath $statePath -Force -ErrorAction SilentlyContinue
        Write-TaC9AutoLog 'Restored the Windows Update pause values changed by this run.'
    } catch {
        Write-TaC9AutoLog ('Could not restore temporary update values automatically: ' + $_.Exception.Message)
    }
}

function Get-TaC9AutoPersistedPause {
    $statePath = Join-Path (Get-TaC9AutoDataRoot) 'update-pause.json'
    return [pscustomobject]@{
        OwnsPause = (Test-Path -LiteralPath $statePath -PathType Leaf)
        StatePath = $statePath
        Reason = 'Loaded the temporary Windows Update pause for this installation.'
    }
}

function Get-TaC9AutoDduLogFolder {
    return (Join-Path (Split-Path -Parent $DduExe) 'DDU Logs')
}

function Confirm-TaC9AutoDduNvidiaRemovalSettings {
    $settingsPath = Join-Path (Split-Path -Parent $DduExe) 'settings\Settings.xml'
    if (-not (Test-Path -LiteralPath $settingsPath -PathType Leaf)) {
        throw 'DDU settings are missing. TaC9 cannot prove that NVIDIA App removal is enabled.'
    }
    try { [xml]$settingsDocument = Get-Content -LiteralPath $settingsPath -Raw -ErrorAction Stop }
    catch { throw ('DDU settings could not be read: ' + $_.Exception.Message) }

    $settingsNode = $settingsDocument.DisplayDriverUninstaller.Settings
    $required = @('RemoveNvidiaDirs','RemoveGFE','RemoveNVBROADCAST','RemoveNVCP','SaveLogs','PreventWinUpdate')
    $invalid = @($required | Where-Object {
        $node = $settingsNode.SelectSingleNode([string]$_)
        -not $node -or [string]$node.InnerText -notmatch '(?i)^true$'
    })
    if ($invalid.Count -gt 0) {
        throw ('DDU is not configured for the required NVIDIA cleanup options: ' + ($invalid -join ', ') + '. No cleanup was started.')
    }
    Write-TaC9AutoLog ('DDU SETTINGS VERIFIED: ' + ($required -join '=True; ') + '=True. DDU is responsible for removing NVIDIA App and related NVIDIA packages.')
    return $true
}

function Get-TaC9AutoLatestDduLog {
    $folder = Get-TaC9AutoDduLogFolder
    if (-not (Test-Path -LiteralPath $folder -PathType Container)) { return $null }
    return @(Get-ChildItem -LiteralPath $folder -File -Filter '*DDULog.xml' -ErrorAction SilentlyContinue |
        Sort-Object LastWriteTimeUtc -Descending | Select-Object -First 1)[0]
}

function Test-TaC9AutoDduLogSuccess {
    param([Parameter(Mandatory=$true)][string]$Path)
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return $false }
    try {
        [xml]$document = Get-Content -LiteralPath $Path -Raw -ErrorAction Stop
        $messages = @($document.SelectNodes('//Message') | ForEach-Object { [string]$_.InnerText }) -join "`n"
        return ($messages -match '(?i)Clean uninstall completed!' -and
            $messages -match '(?i)GPU:\s*Nvidia' -and
            $messages -match '(?i)Successfully saved log to file!')
    } catch {
        return $false
    }
}

function Dismiss-TaC9AutomaticHdAudioDialog {
    param([Diagnostics.Process]$RelatedProcess = $null)
    try {
        Initialize-TaC9UiAutomation
        $relatedProcessId = 0
        if ($RelatedProcess) {
            try {
                $RelatedProcess.Refresh()
                $relatedProcessId = [int]$RelatedProcess.Id
            } catch {}
        }
        $windows = [System.Windows.Automation.AutomationElement]::RootElement.FindAll(
            [System.Windows.Automation.TreeScope]::Children,
            [System.Windows.Automation.Condition]::TrueCondition)
        foreach ($window in $windows) {
            try {
                $windowProcessId = [int]$window.Current.ProcessId
                $elements = $window.FindAll(
                    [System.Windows.Automation.TreeScope]::Descendants,
                    [System.Windows.Automation.Condition]::TrueCondition)
                $names = New-Object System.Collections.Generic.List[string]
                foreach ($element in $elements) {
                    try {
                        $name = [string]$element.Current.Name
                        if (-not [string]::IsNullOrWhiteSpace($name)) { $names.Add($name) | Out-Null }
                    } catch {}
                }
                $dialogText = (([string]$window.Current.Name) + ' ' + ($names -join ' ')).Trim()
                $knownPowerTimeout = $dialogText -match '(?i)Changing\s+HD\s+Audio\s+Power\s+Timeout\s+failed'
                $trackedDduAudioDialog = ($relatedProcessId -gt 0 -and $windowProcessId -eq $relatedProcessId -and
                    $dialogText -match '(?i)HD\s*audio|HDAUDIO|high definition audio')
                if (-not $knownPowerTimeout -and -not $trackedDduAudioDialog) { continue }

                $buttonCondition = New-Object System.Windows.Automation.PropertyCondition(
                    [System.Windows.Automation.AutomationElement]::ControlTypeProperty,
                    [System.Windows.Automation.ControlType]::Button)
                $buttons = $window.FindAll([System.Windows.Automation.TreeScope]::Descendants,$buttonCondition)
                $dismiss = $null
                foreach ($button in $buttons) {
                    $buttonName = [string]$button.Current.Name
                    if ($buttonName -match '(?i)^(OK|Close|Continue)$') { $dismiss = $button; break }
                }
                if (-not $dismiss -and $buttons.Count -eq 1) { $dismiss = $buttons.Item(0) }
                if (-not $dismiss) { continue }

                $dialogHandle = [IntPtr][int]$window.Current.NativeWindowHandle
                if ($dialogHandle -ne [IntPtr]::Zero) {
                    [void][TaC9WindowTools]::SetWindowPos(
                        $dialogHandle,
                        [TaC9WindowTools]::HWND_BOTTOM,
                        -32000,
                        -32000,
                        0,
                        0,
                        ([TaC9WindowTools]::SWP_NOSIZE -bor [TaC9WindowTools]::SWP_NOACTIVATE))
                }
                Invoke-TaC9DduButton -Element $dismiss -AllowVerifiedPhysicalFallback
                Write-TaC9AutoLog ('GPU AUTOMATION: acknowledged the blocking NVIDIA HD Audio dialog: ' + $dialogText + '.')
                return $true
            } catch {}
        }
    } catch {}
    return $false
}

function Wait-TaC9AutomaticDduCommandLine {
    param([Parameter(Mandatory=$true)][Diagnostics.Process]$Process,[int]$TimeoutSeconds = 1200)
    $started = if ($script:TaC9AutoDduStartedUtc) { [datetime]$script:TaC9AutoDduStartedUtc } else { [datetime]::UtcNow }
    $deadline = (Get-Date).AddSeconds($TimeoutSeconds)
    $nextDialogCheck = [datetime]::MinValue
    [TaC9WindowTools]::StartHdAudioDialogGuard()
    try {
        while ((Get-Date) -lt $deadline) {
            try { $Process.Refresh() } catch {}
            if ($Process.HasExited) { break }
            if ((Get-Date) -ge $nextDialogCheck) {
                [void](Dismiss-TaC9AutomaticHdAudioDialog -RelatedProcess $Process)
                $nextDialogCheck = (Get-Date).AddMilliseconds(750)
            }
            $elapsed = [int]([datetime]::UtcNow - $started).TotalSeconds
            Set-TaC9AutoUiStatus "DDU is removing the NVIDIA driver. TaC9 is waiting for DDU's signed completion log." ([Math]::Min(63,52 + [int]($elapsed / 20)))
            [System.Windows.Forms.Application]::DoEvents()
            Start-Sleep -Milliseconds 500
        }
    } finally {
        $hiddenDialogs = [TaC9WindowTools]::StopHdAudioDialogGuard()
        if ($hiddenDialogs -gt 0) { Write-TaC9AutoLog ('GPU AUTOMATION: invisibly dismissed ' + $hiddenDialogs + ' HD Audio timeout dialog(s) during DDU cleanup.') }
    }
    try { $Process.Refresh() } catch {}
    if (-not $Process.HasExited) {
        throw 'DDU did not exit within the 20-minute safety limit. The driver install was not started.'
    }
    if ((([datetime]::UtcNow - $started).TotalSeconds) -lt 3) {
        throw 'DDU closed before a cleanup could be completed. The driver install was not started.'
    }
    try {
        if ($Process.ExitCode -ne 0) { throw "DDU returned exit code $($Process.ExitCode). The driver install was not started." }
    } catch {
        if ($_.Exception.Message -match '^DDU returned exit code') { throw }
    }

    $logDeadline = (Get-Date).AddSeconds(30)
    $verifiedLog = $null
    while ((Get-Date) -lt $logDeadline -and -not $verifiedLog) {
        $candidate = Get-TaC9AutoLatestDduLog
        if ($candidate -and $candidate.LastWriteTimeUtc -ge $started.AddSeconds(-2)) {
            $sameBaseline = ($script:TaC9AutoDduBaselineLog -and
                [string]$candidate.FullName -eq [string]$script:TaC9AutoDduBaselineLog.FullName -and
                $candidate.LastWriteTimeUtc -le $script:TaC9AutoDduBaselineLog.LastWriteTimeUtc)
            if (-not $sameBaseline -and (Test-TaC9AutoDduLogSuccess -Path $candidate.FullName)) { $verifiedLog = $candidate }
        }
        if (-not $verifiedLog) { Start-Sleep -Milliseconds 500 }
    }
    if (-not $verifiedLog) {
        throw 'DDU did not produce a fresh successful NVIDIA cleanup log. The clean-driver install was blocked.'
    }

    $driverAfterDdu = Get-TaC9AutoCurrentDriverVersion
    $driverRemovalDeadline = (Get-Date).AddSeconds(30)
    while (-not [string]::IsNullOrWhiteSpace([string]$driverAfterDdu) -and (Get-Date) -lt $driverRemovalDeadline) {
        Set-TaC9AutoUiStatus 'DDU selected NVIDIA and completed. Waiting for Windows to release the removed NVIDIA driver...' 63
        [System.Windows.Forms.Application]::DoEvents()
        Start-Sleep -Milliseconds 500
        $driverAfterDdu = Get-TaC9AutoCurrentDriverVersion
    }
    if (-not [string]::IsNullOrWhiteSpace([string]$driverAfterDdu)) {
        throw ("DDU's fresh log selected GPU: Nvidia, but Windows still reports NVIDIA driver $driverAfterDdu. The clean-driver install was blocked instead of continuing after an incomplete cleanup.")
    }
    [void](Confirm-TaC9AutoNvidiaCompanionsAbsent -Phase 'After DDU')

    $state = Read-TaC9AutoState
    $state.Status = 'Running'
    $state.Stage = 'DduCompleted'
    $state.DduCompletedUtc = (Get-Date).ToUniversalTime().ToString('o')
    $state.DduMode = 'Signed silent command line'
    $state.DduLogPath = [string]$verifiedLog.FullName
    $state.DduVerified = $true
    $state.DriverAfterDdu = $null
    Save-TaC9AutoState $state
    Set-TaC9AutoUiStatus 'DDU selected NVIDIA, completed successfully, and the NVIDIA driver is absent. Continuing with the clean driver install...' 64
    Write-TaC9AutoLog ('DDU AUTOMATION VERIFIED: selected vendor=NVIDIA; fresh completion log=' + $verifiedLog.Name + '; NVIDIA driver absent after cleanup=true.')
    return [pscustomobject]@{ Success=$true; SelectionOnly=$false; DriverAfterDdu=[string]$state.DriverAfterDdu; Log=[string]$verifiedLog.FullName }
}

function Start-TaC9AutoManualDdu {
    if (-not (Test-Path -LiteralPath $DduExe -PathType Leaf)) { throw 'Display Driver Uninstaller is missing.' }
    if (Test-TaC9AutoDduRunning) { throw 'DDU is already open.' }
    [void](Confirm-TaC9AutoDduNvidiaRemovalSettings)
    $workingDirectory = Split-Path -Parent $DduExe
    $oneClickVariable = Get-Variable -Name TaC9PremiumOneClick -Scope Script -ErrorAction SilentlyContinue
    $premiumOneClick = ($null -ne $oneClickVariable -and [bool]$oneClickVariable.Value)
    $script:TaC9AutoDduStartedUtc = [datetime]::UtcNow
    $script:TaC9AutoDduBaselineLog = Get-TaC9AutoLatestDduLog
    $arguments = if ($premiumOneClick) {
        @('-silent','-logging','-nosafemodemsg','-RemoveNvidiaDirs','-RemoveGFE','-RemoveNVBROADCAST','-RemoveNVCP','-CleanNvidia')
    } else { @() }
    if ($premiumOneClick) {
        Write-TaC9AutoLog 'DDU AUTOMATION: DDU owns removal; explicit NVIDIA directories, NVIDIA App/GFE, Broadcast, and Control Panel removal switches are enabled.'
    }
    $launch = @{ FilePath=$DduExe; WorkingDirectory=$workingDirectory; PassThru=$true }
    if ($arguments.Count -gt 0) { $launch.ArgumentList = $arguments }
    $process = Start-Process @launch
    if (-not $process) { throw 'TaC9 could not open Display Driver Uninstaller.' }
    $script:TaC9AutoDduProcess = $process
    $state = Read-TaC9AutoState
    $state.DduMode = if ($premiumOneClick) { 'Signed silent command line' } else { 'Interactive recovery' }
    $state.DduVerified = $false
    $state.DduLogPath = $null
    Save-TaC9AutoState $state
    $launchMessage = if ($premiumOneClick) { 'Started DDU signed silent NVIDIA cleanup.' } else { 'Opened DDU for manual GPU / NVIDIA cleanup.' }
    Write-TaC9AutoLog ($launchMessage + ' Process ID=' + $process.Id + '.')
    return $process
}

function Get-TaC9DduRoot {
    param([Parameter(Mandatory=$true)][Diagnostics.Process]$Process,[int]$TimeoutSeconds = 30)
    Initialize-TaC9UiAutomation
    $deadline = (Get-Date).AddSeconds($TimeoutSeconds)
    while ((Get-Date) -lt $deadline) {
        try {
            $Process.Refresh()
            if ($Process.HasExited) { throw 'DDU closed before the automatic cleanup started.' }
            if ($Process.MainWindowHandle -ne [IntPtr]::Zero) {
                return [System.Windows.Automation.AutomationElement]::FromHandle($Process.MainWindowHandle)
            }
        } catch {
            if ($_.Exception.Message -match 'closed before') { throw }
        }
        Start-Sleep -Milliseconds 250
    }
    throw 'DDU did not expose its verified window within 30 seconds.'
}

function Get-TaC9DduElementNames {
    param([Parameter(Mandatory=$true)][System.Windows.Automation.AutomationElement]$Root)
    $names = New-Object System.Collections.Generic.List[string]
    $elements = $Root.FindAll([System.Windows.Automation.TreeScope]::Descendants,[System.Windows.Automation.Condition]::TrueCondition)
    foreach ($element in $elements) {
        try {
            $name = [string]$element.Current.Name
            if (-not [string]::IsNullOrWhiteSpace($name)) { $names.Add($name) | Out-Null }
        } catch {}
    }
    return @($names.ToArray())
}

function Invoke-TaC9DduButton {
    param(
        [Parameter(Mandatory=$true)][System.Windows.Automation.AutomationElement]$Element,
        [switch]$AllowVerifiedPhysicalFallback
    )
    for ($attempt=0; $attempt -lt 20; $attempt++) {
        try {
            $pattern = $null
            if ($Element.TryGetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern,[ref]$pattern) -and $pattern) {
                $pattern.Invoke()
                Start-Sleep -Milliseconds 300
                return
            }
        } catch {}
        Start-Sleep -Milliseconds 100
    }
    if ($AllowVerifiedPhysicalFallback) {
        $bounds = $Element.Current.BoundingRectangle
        if ($bounds.IsEmpty -or $bounds.Width -lt 2 -or $bounds.Height -lt 2) { throw 'The verified DDU dialog button is not interactable.' }
        [TaC9WindowTools]::ClickScreenPoint(
            [int][Math]::Round($bounds.Left + ($bounds.Width / 2)),
            [int][Math]::Round($bounds.Top + ($bounds.Height / 2)))
        Start-Sleep -Milliseconds 400
        return
    }
    throw 'The verified DDU action does not expose the required Invoke control pattern.'
}

function Select-TaC9DduComboItem {
    param(
        [Parameter(Mandatory=$true)][Diagnostics.Process]$Process,
        [Parameter(Mandatory=$true)][System.Windows.Automation.AutomationElement]$Root,
        [Parameter(Mandatory=$true)][string]$AutomationId,
        [Parameter(Mandatory=$true)][string]$ItemName,
        [string]$EnabledControlId = ''
    )
    $combo = Find-TaC9NvControl -Root $Root -AutomationId $AutomationId
    if (-not $combo -or -not $combo.Current.IsEnabled) { throw "DDU list '$AutomationId' is unavailable." }
    $expand = $combo.GetCurrentPattern([System.Windows.Automation.ExpandCollapsePattern]::Pattern)
    if ($expand.Current.ExpandCollapseState -ne [System.Windows.Automation.ExpandCollapseState]::Expanded) {
        $expand.Expand()
        Start-Sleep -Milliseconds 500
    }
    $condition = New-Object System.Windows.Automation.PropertyCondition(
        [System.Windows.Automation.AutomationElement]::ControlTypeProperty,
        [System.Windows.Automation.ControlType]::ListItem)
    $items = [System.Windows.Automation.AutomationElement]::RootElement.FindAll(
        [System.Windows.Automation.TreeScope]::Descendants,
        $condition)
    $item = $null
    foreach ($candidate in $items) {
        try {
            if ([int]$candidate.Current.ProcessId -eq [int]$Process.Id -and [string]$candidate.Current.Name -eq $ItemName) {
                $item = $candidate
                break
            }
        } catch {}
    }
    if (-not $item) { throw "DDU list '$AutomationId' does not contain '$ItemName'." }
    $bounds = $item.Current.BoundingRectangle
    if ($bounds.IsEmpty -or $bounds.Width -lt 2 -or $bounds.Height -lt 2) { throw "DDU item '$ItemName' is not interactable." }
    [TaC9WindowTools]::ClickScreenPoint(
        [int][Math]::Round($bounds.Left + ($bounds.Width / 2)),
        [int][Math]::Round($bounds.Top + ($bounds.Height / 2)))
    Start-Sleep -Milliseconds 700
    if (-not [string]::IsNullOrWhiteSpace($EnabledControlId)) {
        $updatedRoot = Get-TaC9DduRoot -Process $Process -TimeoutSeconds 5
        $enabledControl = Find-TaC9NvControl -Root $updatedRoot -AutomationId $EnabledControlId
        if (-not $enabledControl -or -not $enabledControl.Current.IsEnabled) {
            throw "DDU did not retain the '$ItemName' selection."
        }
    }
}

function Close-TaC9AutomaticDduWindow {
    param([Parameter(Mandatory=$true)][Diagnostics.Process]$Process,[switch]$ConfirmedComplete)
    try { $Process.Refresh() } catch {}
    if ($Process.HasExited) { return }
    try { [void]$Process.CloseMainWindow() } catch {}
    try { [void]$Process.WaitForExit(10000) } catch {}
    try { $Process.Refresh() } catch {}
    if (-not $Process.HasExited -and $ConfirmedComplete) {
        Stop-Process -Id $Process.Id -Force -ErrorAction Stop
    }
}

function Invoke-TaC9AutomaticDduCleanup {
    param([int]$TimeoutSeconds = 1200)
    $process = $script:TaC9AutoDduProcess
    if (-not $process) {
        $process = @(Get-Process -Name 'Display Driver Uninstaller' -ErrorAction SilentlyContinue |
            Sort-Object StartTime -Descending | Select-Object -First 1)[0]
    }
    if (-not $process) { throw 'The verified DDU process is not running.' }

    $state = Read-TaC9AutoState
    if (-not $state.PackageReady -or -not (Test-TaC9AutoVerifiedGameReadyState -State $state) -or
        -not (Test-TaC9AutoCleanPackage $DebloatGpuFolder)) {
        throw 'The compatible WHQL Game Ready package is not verified. Automatic DDU was not started.'
    }

    $oneClickVariable = Get-Variable -Name TaC9PremiumOneClick -Scope Script -ErrorAction SilentlyContinue
    $premiumOneClick = ($null -ne $oneClickVariable -and [bool]$oneClickVariable.Value)
    if ($premiumOneClick) {
        return (Wait-TaC9AutomaticDduCommandLine -Process $process -TimeoutSeconds $TimeoutSeconds)
    }

    $root = Get-TaC9DduRoot -Process $process
    $names = @(Get-TaC9DduElementNames -Root $root)
    $warningOk = Find-TaC9NvControl -Root $root -AutomationId '2'
    if ($warningOk) {
        $warningDeadline = (Get-Date).AddSeconds(5)
        $expectedWarning = $false
        while ((Get-Date) -lt $warningDeadline -and -not $expectedWarning) {
            $names = @(Get-TaC9DduElementNames -Root $root)
            $expectedWarning = [bool]@($names | Where-Object { [string]$_ -match '(?i)NOT in Safe Mode' }).Count
            if (-not $expectedWarning) { Start-Sleep -Milliseconds 200 }
        }
        if (-not $expectedWarning) {
            throw 'DDU opened an unexpected confirmation window. Automatic cleanup was not started.'
        }
        Write-TaC9AutoLog 'DDU AUTOMATION: dismissing the verified Normal Mode notice.'
        Invoke-TaC9DduButton -Element $warningOk -AllowVerifiedPhysicalFallback
        $root = Get-TaC9DduRoot -Process $process -TimeoutSeconds 10
        $names = @(Get-TaC9DduElementNames -Root $root)
    }
    if (-not ($names -match '(?i)DDU Version:\s*[0-9]+[.]') -or
        -not ($names -match '(?i)GPU\s*#\d+\s*-\s*Detected:\s*NVIDIA')) {
        throw 'DDU did not verify its version and the detected NVIDIA GPU. Automatic cleanup was not started.'
    }

    try { [void][TaC9WindowTools]::ShowWindow($process.MainWindowHandle,9) } catch {}
    try { [void][TaC9WindowTools]::SetForegroundWindow($process.MainWindowHandle) } catch {}
    Start-Sleep -Milliseconds 300
    Write-TaC9AutoLog 'DDU AUTOMATION: selecting device type GPU.'
    Select-TaC9DduComboItem -Process $process -Root $root -AutomationId 'cbSelectedType' -ItemName 'GPU' -EnabledControlId 'cbSelectedGPU'
    $root = Get-TaC9DduRoot -Process $process -TimeoutSeconds 5
    Write-TaC9AutoLog 'DDU AUTOMATION: selecting NVIDIA.'
    Select-TaC9DduComboItem -Process $process -Root $root -AutomationId 'cbSelectedGPU' -ItemName 'NVIDIA' -EnabledControlId 'btnClean'
    $root = Get-TaC9DduRoot -Process $process -TimeoutSeconds 5
    $clean = Find-TaC9NvControl -Root $root -AutomationId 'btnClean'
    if (-not $clean -or -not $clean.Current.IsEnabled -or [string]$clean.Current.Name -notmatch '(?i)^Clean and do NOT restart') {
        throw 'DDU did not expose the verified Clean and do NOT restart action.'
    }

    if ($env:TAC9_GPU_AUTO_VALIDATE_DDU_SELECTION_ONLY -eq '1') {
        Write-TaC9AutoLog 'DDU SELECTION VALIDATION PASSED: GPU / NVIDIA and Clean and do NOT restart were verified. Cleanup was intentionally not invoked.'
        Close-TaC9AutomaticDduWindow -Process $process -ConfirmedComplete
        Restore-TaC9AutoUpdatePause (Get-TaC9AutoPersistedPause)
        $state.Status = 'Validated'
        $state.Stage = 'DduSelectionValidated'
        $state.CompletedUtc = (Get-Date).ToUniversalTime().ToString('o')
        Save-TaC9AutoState $state
        Set-TaC9AutoUiStatus 'Validation complete. DDU controls were verified without cleaning the driver.' 100
        $versionLine = @($names | Where-Object { $_ -match '(?i)DDU Version:' } | Select-Object -First 1)[0]
        return [pscustomobject]@{ Success=$true; SelectionOnly=$true; Version=[string]$versionLine }
    }

    $state.Status = 'Running'
    Set-TaC9AutoStage $state 'RunningDdu' 'DDU is cleaning the NVIDIA driver automatically. The display may flicker or briefly go black...' 52
    Write-TaC9AutoLog 'DDU AUTOMATION: Verified GPU / NVIDIA and invoked Clean and do NOT restart.'
    Invoke-TaC9DduButton -Element $clean
    try { [void][TaC9WindowTools]::ShowWindow($process.MainWindowHandle,6) } catch {}

    $deadline = (Get-Date).AddSeconds($TimeoutSeconds)
    $sawDisabled = $false
    $readyChecks = 0
    $completionSeen = $false
    $started = Get-Date
    while ((Get-Date) -lt $deadline) {
        try {
            $process.Refresh()
            if ($process.HasExited) {
                if (((Get-Date) - $started).TotalSeconds -lt 3) { throw 'DDU closed before cleanup could be verified.' }
                $completionSeen = $true
                break
            }
            $root = Get-TaC9DduRoot -Process $process -TimeoutSeconds 3
            $names = @(Get-TaC9DduElementNames -Root $root)
            $dialogOk = Find-TaC9NvControl -Root $root -AutomationId '2'
            if ($dialogOk) {
                $dialogText = ($names -join ' ')
                if ($dialogText -match '(?i)error|failed|could not') { throw 'DDU reported an error during automatic cleanup.' }
                if ($dialogText -match '(?i)complete|finished|cleaned|restart') {
                    $completionSeen = $true
                    Invoke-TaC9DduButton -Element $dialogOk -AllowVerifiedPhysicalFallback
                }
            }
            $cleanNow = Find-TaC9NvControl -Root $root -AutomationId 'btnClean'
            if ($cleanNow) {
                if (-not $cleanNow.Current.IsEnabled) {
                    $sawDisabled = $true
                    $readyChecks = 0
                } elseif ($sawDisabled) {
                    $readyChecks++
                    if ($readyChecks -ge 3) { $completionSeen = $true }
                }
            }
            if ($completionSeen -and ($readyChecks -ge 1 -or $dialogOk)) { break }
        } catch {
            if ($_.Exception.Message -match 'reported an error|closed before cleanup') { throw }
        }
        $elapsed = [int]((Get-Date) - $started).TotalSeconds
        $percent = [Math]::Min(64,53 + [int]($elapsed / 20))
        Set-TaC9AutoUiStatus 'DDU cleanup is running. TaC9 will continue automatically when it finishes.' $percent
        [System.Windows.Forms.Application]::DoEvents()
        Start-Sleep -Milliseconds 750
    }
    if (-not $completionSeen) {
        throw 'DDU did not report completion within the 20-minute safety limit. Finish or close DDU before starting another installation.'
    }

    Close-TaC9AutomaticDduWindow -Process $process -ConfirmedComplete
    $state = Read-TaC9AutoState
    $state.Status = 'Running'
    $state.Stage = 'DduCompleted'
    $state.DduCompletedUtc = (Get-Date).ToUniversalTime().ToString('o')
    $state.DriverAfterDdu = Get-TaC9AutoCurrentDriverVersion
    Save-TaC9AutoState $state
    Set-TaC9AutoUiStatus 'DDU cleanup verified. Continuing with the clean NVIDIA driver install...' 64
    Write-TaC9AutoLog ('DDU AUTOMATION COMPLETE. Driver reported after cleanup=' + $state.DriverAfterDdu + '.')
    return [pscustomobject]@{ Success=$true; SelectionOnly=$false; DriverAfterDdu=[string]$state.DriverAfterDdu }
}

function Wait-TaC9AutoNvidiaControlPanel {
    param([int]$TimeoutSeconds = 90)
    $deadline = (Get-Date).AddSeconds($TimeoutSeconds)
    while ((Get-Date) -lt $deadline) {
        if (Test-NvidiaControlPanelInstalled) { return $true }
        [System.Windows.Forms.Application]::DoEvents()
        Start-Sleep -Milliseconds 500
    }
    return (Test-NvidiaControlPanelInstalled)
}

function Ensure-TaC9AutoNvidiaControlPanel {
    if (Test-NvidiaControlPanelInstalled) {
        Write-TaC9AutoLog 'NVIDIA Control Panel is already installed.'
        return $true
    }
    if (-not (Test-Path -LiteralPath $TaC9NvidiaInstaller -PathType Leaf)) {
        throw 'The TaC9 NVIDIA Control Panel installer is missing.'
    }
    $helperTimeoutSeconds = 600
    $parentTimeoutSeconds = $helperTimeoutSeconds + 30
    Write-TaC9AutoLog ('NVIDIA Control Panel is missing. Starting one bounded Microsoft Store install; maximum wait=' + $helperTimeoutSeconds + ' seconds.')
    Set-TaC9AutoUiStatus 'Starting the NVIDIA Control Panel download from Microsoft Store. First-time Store setup can take several minutes...' 80
    $process = Start-Process -FilePath $TaC9NvidiaInstaller -WorkingDirectory (Split-Path -Parent $TaC9NvidiaInstaller) -ArgumentList @('-Quiet','-TimeoutSeconds',[string]$helperTimeoutSeconds) -WindowStyle Hidden -PassThru
    $watch = [Diagnostics.Stopwatch]::StartNew()
    $nextLogSecond = 30
    $detectedWhileRunning = $false
    while ($process -and -not $process.HasExited -and $watch.Elapsed.TotalSeconds -lt $parentTimeoutSeconds) {
        $detected = Test-NvidiaControlPanelInstalled
        if ($detected -and -not $detectedWhileRunning) {
            $detectedWhileRunning = $true
            Write-TaC9AutoLog 'NVIDIA Control Panel was detected; waiting briefly for Microsoft Store registration to finish.'
        }
        $elapsedText = $watch.Elapsed.ToString('mm\:ss')
        $progressValue = 80 + [Math]::Min(8,[int]($watch.Elapsed.TotalSeconds / 75))
        if ($detectedWhileRunning) {
            Set-TaC9AutoUiStatus 'NVIDIA Control Panel detected. Finishing Microsoft Store registration.' $progressValue
        } else {
            Set-TaC9AutoUiStatus 'Installing NVIDIA Control Panel from Microsoft Store. First-time Store setup can take several minutes.' $progressValue
        }
        if ($watch.Elapsed.TotalSeconds -ge $nextLogSecond) {
            Write-TaC9AutoLog ('NVIDIA Control Panel Store install is still running; elapsed=' + $elapsedText + '.')
            $nextLogSecond += 30
        }
        [System.Windows.Forms.Application]::DoEvents()
        Start-Sleep -Milliseconds 500
        try { $process.Refresh() } catch {}
    }
    if ($process -and -not $process.HasExited) {
        Write-TaC9AutoLog ('NVIDIA Control Panel helper exceeded the parent deadline after ' + $watch.Elapsed.ToString('mm\:ss') + '.')
        try { $process.Kill() } catch {}
        try { [void]$process.WaitForExit(10000) } catch {}
    }
    $helperExitCode = $null
    if ($process -and $process.HasExited) {
        try { $helperExitCode = $process.ExitCode } catch {}
    }
    Write-TaC9AutoLog ('NVIDIA Control Panel installer exit code: ' + [string]$helperExitCode + '; elapsed=' + $watch.Elapsed.ToString('mm\:ss') + '.')
    if (-not (Wait-TaC9AutoNvidiaControlPanel -TimeoutSeconds 30)) {
        throw 'The NVIDIA driver was installed, but NVIDIA Control Panel could not be installed automatically within the 10-minute limit. Use the NVIDIA Control Panel button in GPU Studio to install it.'
    }
    Write-TaC9AutoLog 'NVIDIA Control Panel installation was verified.'
    return $true
}

function Set-TaC9AutoNpiAppliedMarker {
    param([string]$ProfileHash,[string]$NpiVersion)
    [pscustomobject][ordered]@{
        SchemaVersion=1
        ProfileHash=$ProfileHash
        NpiVersion=$NpiVersion
        AppliedUtc=(Get-Date).ToUniversalTime().ToString('o')
    } | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath (Get-TaC9AutoProfileMarkerPath) -Encoding UTF8 -Force
}

function Export-TaC9AutoNvidiaProfileBackup {
    param([string]$NpiExecutable = $NpiExe)
    if (-not (Test-Path -LiteralPath $NpiExecutable -PathType Leaf)) { throw 'NVIDIA Profile Inspector is unavailable for backup.' }
    $backupPath = Join-Path (Get-TaC9AutoBackupRoot) ('NVIDIA-Profiles-Before-TaC9-' + (Get-Date -Format 'yyyyMMdd-HHmmss') + '.txt')
    $assembly = [Reflection.Assembly]::LoadFrom((Resolve-Path -LiteralPath $NpiExecutable -ErrorAction Stop).Path)
    $wrapperType = $assembly.GetType('nvidiaProfileInspector.Native.NVAPI2.NvapiDrsWrapper', $true)
    $flags = [Reflection.BindingFlags]::Public -bor [Reflection.BindingFlags]::Instance
    $instance = $wrapperType.GetProperty('Instance', ([Reflection.BindingFlags]::Public -bor [Reflection.BindingFlags]::Static)).GetValue($null, $null)
    $createDelegate = $wrapperType.GetField('DRS_CreateSession', $flags).GetValue($instance)
    $destroyDelegate = $wrapperType.GetField('DRS_DestroySession', $flags).GetValue($instance)
    $loadDelegate = $wrapperType.GetField('DRS_LoadSettings', $flags).GetValue($instance)
    $exportDelegate = $wrapperType.GetField('DRS_SaveSettingsToFileEx', $flags).GetValue($instance)
    if ($null -eq $exportDelegate) { $exportDelegate = $wrapperType.GetField('DRS_SaveSettingsToFile', $flags).GetValue($instance) }
    if ($null -eq $createDelegate -or $null -eq $destroyDelegate -or $null -eq $loadDelegate -or $null -eq $exportDelegate) {
        throw 'NVIDIA Profile Inspector does not expose the required profile-backup functions.'
    }
    $session = [IntPtr]::Zero
    try {
        $arguments = [object[]]@([IntPtr]::Zero)
        $createStatus = $createDelegate.DynamicInvoke($arguments)
        $session = [IntPtr]$arguments[0]
        if ([int]$createStatus -ne 0 -or $session -eq [IntPtr]::Zero) { throw "DRS_CreateSession failed with status $createStatus." }
        $loadStatus = $loadDelegate.DynamicInvoke([object[]]@($session))
        if ([int]$loadStatus -ne 0) { throw "DRS_LoadSettings failed with status $loadStatus." }
        $pathBuilder = [Text.StringBuilder]::new($backupPath)
        $exportStatus = $exportDelegate.DynamicInvoke([object[]]@($session,$pathBuilder))
        if ([int]$exportStatus -ne 0) { throw "NVIDIA profile export failed with status $exportStatus." }
    } finally {
        if ($session -ne [IntPtr]::Zero) { try { [void]$destroyDelegate.DynamicInvoke([object[]]@($session)) } catch {} }
    }
    if (-not (Test-Path -LiteralPath $backupPath -PathType Leaf)) { throw 'NVIDIA profile backup was not created.' }
    return $backupPath
}

function Backup-TaC9NvidiaProfileIfNeeded {
    try {
        $state = Read-TaC9AutoState
        if ($state.NpiBackupPath -and (Test-Path -LiteralPath ([string]$state.NpiBackupPath) -PathType Leaf)) {
            return [string]$state.NpiBackupPath
        }
        $backup = Export-TaC9AutoNvidiaProfileBackup
        $state.NpiBackupPath = $backup
        Save-TaC9AutoState $state
        Write-TaC9AutoLog ('Saved the pre-TaC9 NVIDIA profile backup: ' + $backup)
        return $backup
    } catch {
        Write-TaC9AutoLog ('NVIDIA profile backup was unavailable: ' + $_.Exception.Message)
        return $null
    }
}

function Invoke-TaC9AutoNpiProfile {
    [void](Backup-TaC9NvidiaProfileIfNeeded)
    $copy = Copy-TaC9NpiPackageToDesktop
    $profile = $NpiProfile
    $exe = $NpiExe
    if ($copy.Success) {
        if ($copy.Profile -and (Test-Path -LiteralPath ([string]$copy.Profile) -PathType Leaf)) { $profile = [string]$copy.Profile }
        if ($copy.Exe -and (Test-Path -LiteralPath ([string]$copy.Exe) -PathType Leaf)) { $exe = [string]$copy.Exe }
    }
    $hash = (Get-FileHash -LiteralPath $profile -Algorithm SHA256).Hash.ToUpperInvariant()
    $result = Invoke-TaC9NvidiaTextProfileImport -NpiExecutable $exe -ProfilePath $profile
    Write-TaC9AutoLog 'Reapplying the Black Ops 7 ReBAR setting; the final setting will be Disabled.'
    $rebarRefresh = Invoke-TaC9GpuBo7RebarRefresh -NpiExecutable $exe
    $result | Add-Member -NotePropertyName Bo7RebarRefresh -NotePropertyValue $rebarRefresh -Force
    Write-TaC9AutoLog 'Black Ops 7 ReBAR was enabled and saved, then disabled and saved. Global ReBAR was left unchanged.'
    Write-TaC9AutoLog 'Opening NVIDIA Profile Inspector in the background and applying the saved profile.'
    $inspectorApply = Invoke-TaC9AutoNpiApplyBackground -NpiExecutable $exe
    # Final native settings must follow Inspector's last Apply/close so its
    # cached session cannot overwrite the verified Control Panel values.
    $controlPanelSettings = Set-TaC9NvidiaProfileControlPanelSettings -NpiExecutable $exe
    $result | Add-Member -NotePropertyName PreferredRefreshRate -NotePropertyValue $controlPanelSettings.PreferredRefreshRate -Force
    $result | Add-Member -NotePropertyName OpenGlGpuName -NotePropertyValue $controlPanelSettings.OpenGlGpuName -Force
    $profileWarnings = @(if ($controlPanelSettings.Skipped) { [string]$controlPanelSettings.Warning })
    $result | Add-Member -NotePropertyName OpenGlSelectionSkipped -NotePropertyValue ([bool]$controlPanelSettings.Skipped) -Force
    $result | Add-Member -NotePropertyName ProfileWarnings -NotePropertyValue $profileWarnings -Force
    if ($profileWarnings.Count) { Write-TaC9AutoLog ($profileWarnings -join ' ') }
    else { Write-TaC9AutoLog ('NVIDIA Control Panel profile settings: OpenGL rendering GPU=' + $controlPanelSettings.OpenGlGpuName + '.') }
    Write-TaC9AutoLog 'NVIDIA Control Panel Preferred refresh rate: Application-controlled. Saved and verified in a fresh NVIDIA settings session.'
    $bo7 = Assert-TaC9GpuBo7ProfileApplied -NpiExecutable $exe
    $result | Add-Member -NotePropertyName Bo7Rebar -NotePropertyValue $bo7 -Force
    $result | Add-Member -NotePropertyName InspectorApply -NotePropertyValue $inspectorApply -Force
    Write-TaC9AutoLog 'Black Ops 7 NVIDIA profile readback: ReBAR Disabled. Profile Inspector was closed.'
    Set-TaC9AutoNpiAppliedMarker -ProfileHash $hash -NpiVersion $result.NpiVersion
    $profileState = Read-TaC9AutoState
    $profileState | Add-Member -NotePropertyName NvidiaProfileWarnings -NotePropertyValue $profileWarnings -Force
    Save-TaC9AutoState $profileState
    return $result
}

function Get-TaC9AutoExpectedWmiDriverVersion {
    param([Parameter(Mandatory=$true)][string]$NvidiaVersion)
    try {
        $parsed = [version]$NvidiaVersion
        $third = 10 + [int][Math]::Floor($parsed.Major / 100)
        $fourth = ('{0:D2}{1:D2}' -f ($parsed.Major % 100),$parsed.Minor)
        return ('32.0.{0}.{1}' -f $third,$fourth)
    } catch {
        return $null
    }
}

function Wait-TaC9AutoDriverInstallVerification {
    param([Parameter(Mandatory=$true)][string]$SelectedVersion,[int]$TimeoutSeconds = 90)
    $expected = Get-TaC9AutoExpectedWmiDriverVersion -NvidiaVersion $SelectedVersion
    if ([string]::IsNullOrWhiteSpace($expected)) { throw "The selected NVIDIA driver version '$SelectedVersion' could not be normalized for verification." }
    $deadline = (Get-Date).AddSeconds($TimeoutSeconds)
    do {
        [void](Dismiss-TaC9AutomaticHdAudioDialog)
        $current = Get-TaC9AutoCurrentDriverVersion
        if ([string]$current -eq $expected) {
            return [pscustomobject]@{ Success=$true; Expected=$expected; Current=[string]$current }
        }
        Set-TaC9AutoUiStatus ("Waiting for Windows to publish NVIDIA driver {0}; current={1}." -f $expected,$current) 76
        [System.Windows.Forms.Application]::DoEvents()
        Start-Sleep -Milliseconds 750
    } while ((Get-Date) -lt $deadline)
    throw "The NVIDIA installer exited, but Windows did not verify expected driver $expected within $TimeoutSeconds seconds. The current reported version is $current."
}

function Invoke-TaC9AutomaticNormalInstall {
    if ($script:TaC9AutoBusy) { return }
    $preflight = Get-TaC9AutoPreflight
    if (-not $preflight.Success) { throw (($preflight.Problems | ForEach-Object { '- ' + $_ }) -join "`r`n") }
    $state = Read-TaC9AutoState
    $state.PackageReady = $false
    $state.SelectedGpu = $null
    $state.SelectedDriverPackage = $null
    $state.SelectedDriverVersion = $null
    $state.SelectedDriverBranch = $null
    $state.SelectedDriverCertification = $null
    $state.SelectedDriverPlatform = $null
    $state.SelectedDriverType = $null
    $state.SelectedDriverCompatibility = $null
    $state.DriverSelectionVerified = $false
    $state.NvCleanstallVersion = $null
    $state.NvCleanstallLaunchedUtc = $null
    $state.NvCleanstallCompletedUtc = $null
    $state.NvCleanstallPackageVerified = $false
    $state.GpuAppsClosedUtc = $null
    $state.ClosedGpuApps = @()
    $state.NvidiaCompanionCleanupUtc = $null
    $state.NvidiaCompanionCleanupVerified = $false
    $state | Add-Member -NotePropertyName NvidiaCompanionInventoryAfterDdu -NotePropertyValue @() -Force
    $state | Add-Member -NotePropertyName RemainingNvidiaCompanionPackages -NotePropertyValue @() -Force
    $state | Add-Member -NotePropertyName NvidiaCompanionWarnings -NotePropertyValue @() -Force
    $state | Add-Member -NotePropertyName NvidiaProfileWarnings -NotePropertyValue @() -Force
    $state.RemovedNvidiaCompanionPackages = @()
    $state.Status = 'Running'
    $state.StartedUtc = (Get-Date).ToUniversalTime().ToString('o')
    $state.CompletedUtc = $null
    $state.LastError = $null
    $state.DriverBefore = Get-TaC9AutoCurrentDriverVersion
    $state.DriverAfterDdu = $null
    $state.DriverAfter = $null
    $state.DduOpenedUtc = $null
    $state.DduCompletedUtc = $null
    $state.DduMode = $null
    $state.DduLogPath = $null
    $state.DduVerified = $false
    $state.DriverInstalled = $false
    $state.DriverInstallExitCode = $null
    $state.ControlPanelReady = $false
    $state.ProfileApplied = $false
    $state.DisplaySettingsApplied = $false
    $state.DisplaySettingsAttempted = $false
    $state.DisplaySettingsWarnings = @()
    Save-TaC9AutoState $state
    $pause = $null
    $preservePauseForDdu = $false
    $script:TaC9AutoBusy = $true
    Update-TaC9AutoButtonState
    try {
        [void](Invoke-TaC9AutoGpuAppPreflight)
        $state = Read-TaC9AutoState
        Set-TaC9AutoStage $state 'PreparingPackage' 'Clearing the previous GPU package before starting NVCleanstall...' 8
        [void](Reset-TaC9AutoCleanPackageDestination)
        Set-TaC9AutoStage $state 'PreparingPackage' 'Building a fresh compatible WHQL Game Ready package in the background...' 10
        $buildResult = Start-TaC9AutoNvCleanPackageBuild
        $package = [string]$buildResult.Path
        $state = Read-TaC9AutoState
        Set-TaC9AutoDriverSelectionState -State $state -Selection $buildResult.Selection -Validation $buildResult.Validation
        $state.PackageReady = $true
        Set-TaC9AutoStage $state 'PackageReady' ('Fresh Game Ready ' + $state.SelectedDriverVersion + ' WHQL package verified for ' + $state.SelectedGpu + '.') 40

        if ($env:TAC9_GPU_AUTO_VALIDATE_PACKAGE_ONLY -eq '1') {
            $state.Status = 'Validated'
            $state.Stage = 'PackageReady'
            $state.CompletedUtc = (Get-Date).ToUniversalTime().ToString('o')
            Save-TaC9AutoState $state
            Set-TaC9AutoUiStatus 'Validation complete. Driver installation was intentionally skipped.' 100
            Write-TaC9AutoLog 'PACKAGE-ONLY VALIDATION PASSED. No driver installation or NVIDIA profile change was started.'
            return
        }

        if ($env:TAC9_GPU_AUTO_VALIDATE_MANUAL_DDU_FLOW -eq '1') {
            $state.Status = 'WaitingForDdu'
            $state.Stage = 'AwaitingDdu'
            $state.DduOpenedUtc = (Get-Date).ToUniversalTime().ToString('o')
            Save-TaC9AutoState $state
            Set-TaC9AutoUiStatus 'Package preparation validation completed without changing the driver.' 50
            Write-TaC9AutoLog 'VALIDATION: Driver package preparation passed. DDU launch and all system changes were intentionally skipped.'
            return
        }

        Set-TaC9AutoStage $state 'InventoryingNvidiaCompanions' 'Recording installed NVIDIA companion packages before cleanup...' 43
        [void](Write-TaC9AutoNvidiaCompanionInventory -Phase 'Before DDU')

        Set-TaC9AutoStage $state 'PausingUpdates' 'Protecting the DDU cleanup and clean driver install from Windows Update...' 45
        $pause = Invoke-TaC9AutoPauseUpdates
        Write-TaC9AutoLog ('Windows Update: ' + $pause.Reason)

        $state.Status = 'WaitingForDdu'
        $state.DduOpenedUtc = (Get-Date).ToUniversalTime().ToString('o')
        $oneClickVariable = Get-Variable -Name TaC9PremiumOneClick -Scope Script -ErrorAction SilentlyContinue
        $premiumOneClick = ($null -ne $oneClickVariable -and [bool]$oneClickVariable.Value)
        $dduStageMessage = if ($premiumOneClick) {
            "DDU's signed silent NVIDIA cleanup started. TaC9 will require its fresh successful XML log before installing the driver."
        } else {
            'DDU opened. Choose GPU / NVIDIA, then Clean and do NOT restart.'
        }
        Set-TaC9AutoStage $state 'AwaitingDdu' $dduStageMessage 50
        [void](Start-TaC9AutoManualDdu)
        $preservePauseForDdu = $true
        Write-TaC9AutoLog $(if ($premiumOneClick) { 'DDU AUTOMATION STARTED: waiting for signed completion evidence.' } else { 'DDU is ready for the current installation.' })
    } catch {
        $state.Status = 'Failed'
        $state.Stage = 'Failed'
        $state.LastError = $_.Exception.Message
        Save-TaC9AutoState $state
        Set-TaC9AutoUiStatus ('Stopped: ' + $_.Exception.Message)
        Write-TaC9AutoLog ('FAILED: ' + $_.Exception.Message)
        throw
    } finally {
        if (-not $preservePauseForDdu) { Restore-TaC9AutoUpdatePause $pause }
        $script:TaC9AutoBusy = $false
        Update-TaC9AutoButtonState
    }
}

function Invoke-TaC9InstallPreparedDriver {
    if ($script:TaC9AutoBusy) { return }
    $state = Read-TaC9AutoState
    if (-not (Test-TaC9AutoInstallReady -State $state)) {
        throw 'The current run has not verified its driver package and DDU cleanup. Start Auto Install again after any running driver tools finish.'
    }
    if (Test-TaC9AutoDduRunning) {
        throw 'DDU is still open. Finish the manual cleanup and close DDU before continuing.'
    }

    $package = $DebloatGpuFolder
    $pause = Get-TaC9AutoPersistedPause
    $script:TaC9AutoBusy = $true
    Update-TaC9AutoButtonState
    try {
        [void](Invoke-TaC9AutoGpuAppPreflight)
        $state = Read-TaC9AutoState
        $state.Status = 'Running'
        $state.LastError = $null
        if ([string]::IsNullOrWhiteSpace([string]$state.DduCompletedUtc)) {
            $state.DduCompletedUtc = (Get-Date).ToUniversalTime().ToString('o')
        }
        $state.DriverAfterDdu = Get-TaC9AutoCurrentDriverVersion
        Save-TaC9AutoState $state
        Write-TaC9AutoLog ('DDU cleanup confirmed. Driver reported after DDU=' + $state.DriverAfterDdu + '.')

        if ($env:TAC9_GPU_AUTO_VALIDATE_MANUAL_DDU_FLOW -eq '1') {
            Set-TaC9AutoStage $state 'InstallingDriver' 'VALIDATION: Driver-install stage reached without changing the driver.' 65
            $state.DriverInstalled = $true
            Set-TaC9AutoStage $state 'InstallingControlPanel' 'VALIDATION: NVIDIA Control Panel stage reached without installing anything.' 80
            $state.ControlPanelReady = $true
            Set-TaC9AutoStage $state 'ApplyingProfile' 'VALIDATION: NPI profile stage reached without applying a profile.' 90
            $state.ProfileApplied = $true
            Set-TaC9AutoStage $state 'ApplyingDisplaySettings' 'VALIDATION: Adaptive monitor-settings stage reached without changing any display.' 95
            $state.DisplaySettingsApplied = $true
            $state.DisplaySettingsAttempted = $true
            $state.DisplaySettingsWarnings = @()
            $state.Status = 'Validated'
            $state.Stage = 'Completed'
            $state.CompletedUtc = (Get-Date).ToUniversalTime().ToString('o')
            Save-TaC9AutoState $state
            Set-TaC9AutoUiStatus 'Validation complete. The two-stage manual DDU flow passed without system changes.' 100
            Write-TaC9AutoLog 'MANUAL-DDU FLOW VALIDATION PASSED. No DDU, driver installer, Control Panel installer, profile import, update pause, or restart was started.'
            return
        }

        if (-not [bool]$state.DduVerified) {
            if (-not [string]::IsNullOrWhiteSpace([string]$state.DriverAfterDdu)) {
                throw ("Windows still reports NVIDIA driver $($state.DriverAfterDdu) after DDU cleanup. The clean-driver install was blocked.")
            }
            [void](Confirm-TaC9AutoNvidiaCompanionsAbsent -Phase 'After DDU')
            $state = Read-TaC9AutoState
        }

        if (-not $pause.OwnsPause) {
            Set-TaC9AutoStage $state 'PausingUpdates' 'Protecting the driver install from Windows Update...' 55
            $pause = Invoke-TaC9AutoPauseUpdates
            Write-TaC9AutoLog ('Windows Update: ' + $pause.Reason)
        } else {
            Write-TaC9AutoLog 'The temporary Windows Update pause is active for this installation.'
        }

        if (-not $state.DriverInstalled) {
            $setup = Join-Path $package 'setup.exe'
            if (-not (Test-Path -LiteralPath $setup -PathType Leaf)) { throw 'The clean NVIDIA setup.exe is missing.' }
            Set-TaC9AutoStage $state 'InstallingDriver' 'Installing the clean NVIDIA driver. The screen may flicker...' 65
            $installer = $null
            $exitCode = $null
            [TaC9WindowTools]::StartHdAudioDialogGuard()
            try {
                $installer = Start-Process -FilePath $setup -ArgumentList '-y' -WorkingDirectory $package -PassThru
                $nextAudioDialogCheck = [datetime]::MinValue
                while (-not $installer.HasExited) {
                    if ((Get-Date) -ge $nextAudioDialogCheck) {
                        [void](Dismiss-TaC9AutomaticHdAudioDialog -RelatedProcess $installer)
                        $nextAudioDialogCheck = (Get-Date).AddMilliseconds(250)
                    }
                    [System.Windows.Forms.Application]::DoEvents()
                    Start-Sleep -Milliseconds 250
                    try { $installer.Refresh() } catch {}
                }
                [void](Dismiss-TaC9AutomaticHdAudioDialog -RelatedProcess $installer)
                $exitCode = $installer.ExitCode
            } finally {
                $hiddenDialogs = [TaC9WindowTools]::StopHdAudioDialogGuard()
                if ($hiddenDialogs -gt 0) { Write-TaC9AutoLog ('GPU AUTOMATION: invisibly dismissed ' + $hiddenDialogs + ' HD Audio timeout dialog(s) during driver installation.') }
            }
            Write-TaC9AutoLog ('NVIDIA installer exit code: ' + $exitCode)
            if ($exitCode -notin @(0,1)) { throw "The NVIDIA installer returned exit code $exitCode." }
            $state.DriverInstallExitCode = [int]$exitCode
            $driverVerification = Wait-TaC9AutoDriverInstallVerification -SelectedVersion ([string]$state.SelectedDriverVersion)
            Write-TaC9AutoLog ('NVIDIA driver install verified: expected=' + $driverVerification.Expected + '; current=' + $driverVerification.Current + '.')
            $state.DriverInstalled = $true
            $state.DriverAfter = [string]$driverVerification.Current
            Save-TaC9AutoState $state
        } else {
            Write-TaC9AutoLog 'The clean NVIDIA driver stage already completed; skipping a duplicate installation.'
        }

        Set-TaC9AutoStage $state 'VerifyingNvidiaCompanions' 'Verifying that the clean driver did not install NVIDIA App or optional companion packages...' 79
        [void](Confirm-TaC9AutoNvidiaCompanionsAbsent -Phase 'After driver install')
        $state = Read-TaC9AutoState

        if (-not $state.ControlPanelReady) {
            Set-TaC9AutoStage $state 'InstallingControlPanel' 'Checking and installing NVIDIA Control Panel...' 80
            [void](Ensure-TaC9AutoNvidiaControlPanel)
            Set-TaC9AutoStage $state 'InstallingControlPanel' 'Initializing NVIDIA Control Panel in the background...' 89
            $controlPanelInit = Initialize-TaC9AutoControlPanelBackground
            Write-TaC9AutoLog 'NVIDIA Control Panel initialization finished and its window was closed.'
            $state.ControlPanelReady = $true
            Save-TaC9AutoState $state
        } else {
            Write-TaC9AutoLog 'NVIDIA Control Panel was already verified for this run.'
        }

        if (-not $state.ProfileApplied) {
            Set-TaC9AutoStage $state 'ApplyingProfile' 'Applying the approved TaC9 NVIDIA profile...' 90
            $npiResult = Invoke-TaC9AutoNpiProfile
            Write-TaC9AutoLog ('Applied NVIDIA profile with NPI ' + $npiResult.NpiVersion + '.')
            $state.ProfileApplied = $true
            Save-TaC9AutoState $state
        } else {
            Write-TaC9AutoLog 'The TaC9 NVIDIA profile was already applied for this run.'
        }

        if (-not (Test-TaC9GpuDisplayStepFinished $state)) {
            Set-TaC9AutoStage $state 'ApplyingDisplaySettings' 'Applying adaptive NVIDIA settings for each connected monitor...' 95
            Invoke-TaC9GpuDisplaySetupStep $state
        } else {
            Write-TaC9AutoLog 'The monitor-settings step already ran during this installation.'
        }

        # Reassert after monitor setup as well, including a resumed run whose
        # profile marker was written by an older build without this readback.
        $preferredRefreshRate = Set-TaC9NvidiaPreferredRefreshRate -NpiExecutable $NpiExe
        Write-TaC9AutoLog 'Final NVIDIA Control Panel check: Preferred refresh rate is Application-controlled (saved and verified).'
        try { Refresh-TaC9HardwareHeader } catch {}
        $state.DriverAfter = Get-TaC9AutoCurrentDriverVersion
        $displayWarnings=@(Get-TaC9GpuDisplayWarnings $state)
        $completionWarnings=@(Get-TaC9GpuCompletionWarnings $state)
        $state.Status = if ($completionWarnings.Count) { 'CompletedWithWarnings' } else { 'Completed' }
        $state.Stage = 'Completed'
        $state.LastError = $null
        $state.CompletedUtc = (Get-Date).ToUniversalTime().ToString('o')
        Save-TaC9AutoState $state
        $completionText=if ($completionWarnings.Count) { 'Driver installed. Review the setup notes below. Restart Windows normally when convenient.' } else { 'Complete. Restart Windows normally when convenient.' }
        Set-TaC9AutoUiStatus $completionText 100
        Write-TaC9AutoLog ('Completed. Selected=' + $state.SelectedDriverVersion + ' ' + $state.SelectedDriverBranch + ' ' + $state.SelectedDriverCertification + '; compatibility=' + $state.SelectedDriverCompatibility + '; driver before=' + $state.DriverBefore + '; after DDU=' + $state.DriverAfterDdu + '; final=' + $state.DriverAfter + '.')
        $displayMessage = if ($displayWarnings.Count) { "`n`n" + ($displayWarnings -join "`n") } else { ' Monitor setup finished. NVIDIA accepted the output-color settings and the scaling override was saved.' }
        $companionWarnings=@(Get-TaC9GpuCompanionWarnings $state)
        if ($companionWarnings.Count) { $displayMessage += "`n`n" + ($companionWarnings -join "`n") }
        $profileWarnings=@(Get-TaC9GpuProfileWarnings $state)
        if ($profileWarnings.Count) { $displayMessage += "`n`n" + ($profileWarnings -join "`n") }
        Show-Info 'TaC9 NVIDIA Install Complete' ("DDU cleanup was verified, the clean NVIDIA driver was installed, NVIDIA Control Panel was verified, and the TaC9 NPI profile was applied." + $displayMessage + "`n`nSafe Mode was not used and the PC was not restarted automatically.`n`nRestart Windows normally when convenient.")
    } catch {
        $state.Status = 'Failed'
        $state.Stage = 'Failed'
        $state.LastError = $_.Exception.Message
        Save-TaC9AutoState $state
        Set-TaC9AutoUiStatus ('Stopped: ' + $_.Exception.Message)
        Write-TaC9AutoLog ('FAILED AFTER DDU: ' + $_.Exception.Message)
        throw
    } finally {
        Restore-TaC9AutoUpdatePause $pause
        $script:TaC9AutoBusy = $false
        Update-TaC9AutoButtonState
    }
}

function New-TaC9AutoButton {
    param([string]$Text,[int]$X,[int]$Y,[int]$Width)
    $button = New-Object System.Windows.Forms.Button
    $button.Text = $Text
    $button.Location = New-Object Drawing.Point($X,$Y)
    $button.Size = New-Object Drawing.Size($Width,42)
    $button.BackColor = [Drawing.Color]::FromArgb(3,8,16)
    $button.ForeColor = [Drawing.Color]::FromArgb(255,208,0)
    $button.FlatStyle = [Windows.Forms.FlatStyle]::Flat
    $button.FlatAppearance.BorderColor = [Drawing.Color]::FromArgb(0,153,255)
    $button.FlatAppearance.BorderSize = 2
    $button.Font = New-Object Drawing.Font('Segoe UI',9,[Drawing.FontStyle]::Bold)
    return $button
}

function Show-TaC9AutomaticNormalInstall {
    if ($script:TaC9AutoDialog -and -not $script:TaC9AutoDialog.IsDisposed) {
        $script:TaC9AutoDialog.Show(); $script:TaC9AutoDialog.Activate(); $script:TaC9AutoDialog.BringToFront(); return
    }
    $dialog = New-Object System.Windows.Forms.Form
    $script:TaC9AutoDialog = $dialog
    $dialog.Text = 'TaC-_-9s Game Ready Driver + Manual DDU'
    $dialog.StartPosition = [Windows.Forms.FormStartPosition]::CenterScreen
    $dialog.ClientSize = New-Object Drawing.Size(760,520)
    $dialog.MinimumSize = New-Object Drawing.Size(720,500)
    $dialog.BackColor = [Drawing.Color]::FromArgb(3,6,11)
    $dialog.ForeColor = [Drawing.Color]::White
    $dialog.AutoScaleMode = [Windows.Forms.AutoScaleMode]::Dpi
    $dialog.MaximizeBox = $false

    $title = New-Object Windows.Forms.Label
    $title.Text = 'GAME READY DRIVER + MANUAL DDU'
    $title.Location = New-Object Drawing.Point(22,18)
    $title.Size = New-Object Drawing.Size(710,32)
    $title.Font = New-Object Drawing.Font('Segoe UI',18,[Drawing.FontStyle]::Bold)
    $title.ForeColor = [Drawing.Color]::FromArgb(0,163,255)
    $dialog.Controls.Add($title)

    $policy = New-Object Windows.Forms.Label
    $policy.Text = 'WHQL Game Ready only  |  Manual DDU  |  No Safe Mode  |  No automatic reboot'
    $policy.Location = New-Object Drawing.Point(24,56)
    $policy.Size = New-Object Drawing.Size(710,24)
    $policy.Font = New-Object Drawing.Font('Segoe UI',9,[Drawing.FontStyle]::Bold)
    $policy.ForeColor = [Drawing.Color]::FromArgb(255,208,0)
    $dialog.Controls.Add($policy)

    $explain = New-Object Windows.Forms.Label
    $explain.Text = 'TaC9 locks the newest compatible WHQL Game Ready driver, verifies its GPU support, prepares the clean package, then opens DDU. After manual DDU cleanup, return here and continue.'
    $explain.Location = New-Object Drawing.Point(24,86)
    $explain.Size = New-Object Drawing.Size(710,45)
    $explain.Font = New-Object Drawing.Font('Segoe UI',9)
    $dialog.Controls.Add($explain)

    $script:TaC9AutoStatusLabel = New-Object Windows.Forms.Label
    $script:TaC9AutoStatusLabel.Text = 'Ready for preflight.'
    $script:TaC9AutoStatusLabel.Location = New-Object Drawing.Point(24,140)
    $script:TaC9AutoStatusLabel.Size = New-Object Drawing.Size(710,26)
    $script:TaC9AutoStatusLabel.Font = New-Object Drawing.Font('Segoe UI',10,[Drawing.FontStyle]::Bold)
    $dialog.Controls.Add($script:TaC9AutoStatusLabel)

    $script:TaC9AutoProgress = New-Object TaC9BlueProgressBar
    $script:TaC9AutoProgress.Location = New-Object Drawing.Point(24,172)
    $script:TaC9AutoProgress.Size = New-Object Drawing.Size(710,20)
    $script:TaC9AutoProgress.Minimum = 0
    $script:TaC9AutoProgress.Maximum = 100
    $script:TaC9AutoProgress.Value = 0
    $dialog.Controls.Add($script:TaC9AutoProgress)

    $script:TaC9AutoLogBox = New-Object Windows.Forms.TextBox
    $script:TaC9AutoLogBox.Location = New-Object Drawing.Point(24,208)
    $script:TaC9AutoLogBox.Size = New-Object Drawing.Size(710,230)
    $script:TaC9AutoLogBox.Multiline = $true
    $script:TaC9AutoLogBox.ReadOnly = $true
    $script:TaC9AutoLogBox.ScrollBars = [Windows.Forms.ScrollBars]::Vertical
    $script:TaC9AutoLogBox.BackColor = [Drawing.Color]::FromArgb(1,3,7)
    $script:TaC9AutoLogBox.ForeColor = [Drawing.Color]::FromArgb(225,235,245)
    $script:TaC9AutoLogBox.Font = New-Object Drawing.Font('Consolas',8.5)
    $dialog.Controls.Add($script:TaC9AutoLogBox)

    $script:TaC9AutoStartButton = New-TaC9AutoButton 'PREPARE + OPEN DDU' 24 456 230
    $script:TaC9AutoStartButton.Add_Click({
        try {
            Write-TaC9AutoLog 'Start button clicked.'
            Write-TaC9AutoLog 'Running automatic-install preflight...'
            $preflight = Get-TaC9AutoPreflight
            $script:TaC9AutoLastPreflight = $preflight
            if (-not $preflight.Success) {
                $details = (($preflight.Problems | ForEach-Object { '- ' + $_ }) -join "`r`n")
                Write-TaC9AutoLog ('Preflight blocked the start: ' + ($preflight.Problems -join ' '))
                [void][Windows.Forms.MessageBox]::Show(
                    $script:TaC9AutoDialog,
                    $details,
                    'Automatic Install Preflight',
                    [Windows.Forms.MessageBoxButtons]::OK,
                    [Windows.Forms.MessageBoxIcon]::Warning)
                return
            }
            Write-TaC9AutoLog 'Automatic-install preflight passed.'

            $message = "Select and verify the newest compatible WHQL Game Ready driver, prepare its clean package, and open DDU now?`r`n`r`nTaC9 will stop before DDU if the branch, WHQL status, version, DCH type, or GPU compatibility cannot be proven.`r`n`r`nDDU remains completely manual. Inside DDU choose GPU / NVIDIA, then Clean and do NOT restart. Close DDU when it finishes and return here to click Continue After DDU.`r`n`r`nSafe Mode will not be used and TaC9 will not restart the PC automatically."
            $answer = [Windows.Forms.MessageBox]::Show(
                $script:TaC9AutoDialog,
                $message,
                'Prepare NVIDIA Driver and Open DDU?',
                [Windows.Forms.MessageBoxButtons]::YesNo,
                [Windows.Forms.MessageBoxIcon]::Question)
            if ($answer -ne [Windows.Forms.DialogResult]::Yes) {
                Write-TaC9AutoLog 'Automatic install canceled at confirmation.'
                return
            }

            Write-TaC9AutoLog 'Automatic install confirmed.'
            Invoke-TaC9AutomaticNormalInstall
        } catch {
            $errorMessage = [string]$_.Exception.Message
            Write-TaC9AutoLog ('Start button failed: ' + $errorMessage)
            [void][Windows.Forms.MessageBox]::Show(
                $script:TaC9AutoDialog,
                $errorMessage,
                'Automatic NVIDIA Install Stopped',
                [Windows.Forms.MessageBoxButtons]::OK,
                [Windows.Forms.MessageBoxIcon]::Warning)
        }
    })
    $dialog.Controls.Add($script:TaC9AutoStartButton)

    $script:TaC9AutoContinueButton = New-TaC9AutoButton 'CONTINUE AFTER DDU' 266 456 250
    $script:TaC9AutoContinueButton.Enabled = $false
    $script:TaC9AutoContinueButton.Add_Click({
        try {
            Write-TaC9AutoLog 'Continue After DDU button clicked.'
            $state = Read-TaC9AutoState
            if (-not (Test-TaC9AutoInstallReady -State $state)) {
                throw 'No validated NVIDIA package is waiting at the manual DDU checkpoint.'
            }
            if (Test-TaC9AutoDduRunning) {
                throw 'DDU is still open. Finish the manual cleanup and close DDU before continuing.'
            }
            $currentDriver = Get-TaC9AutoCurrentDriverVersion
            $driverStatus = if ([string]::IsNullOrWhiteSpace([string]$currentDriver)) {
                'Windows no longer reports an active NVIDIA driver.'
            } elseif ([string]$currentDriver -eq [string]$state.DriverBefore) {
                "WARNING: Windows still reports the same NVIDIA driver version ($currentDriver). Continue only if DDU finished successfully."
            } else {
                "Windows currently reports NVIDIA driver version: $currentDriver"
            }
            $message = "Confirm the manual DDU step is finished:`r`n`r`n1. Device type was GPU.`r`n2. Vendor was NVIDIA.`r`n3. You clicked Clean and do NOT restart.`r`n4. DDU finished and is now closed.`r`n`r`n$driverStatus`r`n`r`nContinue with the clean driver installation, NVIDIA Control Panel, and the TaC9 NPI profile?"
            $answer = [Windows.Forms.MessageBox]::Show(
                $script:TaC9AutoDialog,
                $message,
                'Continue After Manual DDU?',
                [Windows.Forms.MessageBoxButtons]::YesNo,
                [Windows.Forms.MessageBoxIcon]::Warning,
                [Windows.Forms.MessageBoxDefaultButton]::Button2)
            if ($answer -ne [Windows.Forms.DialogResult]::Yes) {
                Write-TaC9AutoLog 'Continue After DDU canceled at confirmation.'
                return
            }
            Write-TaC9AutoLog 'Manual DDU completion confirmed by the user.'
            Invoke-TaC9InstallPreparedDriver
        } catch {
            $errorMessage = [string]$_.Exception.Message
            Write-TaC9AutoLog ('Continue After DDU failed: ' + $errorMessage)
            [void][Windows.Forms.MessageBox]::Show(
                $script:TaC9AutoDialog,
                $errorMessage,
                'Continue After DDU Stopped',
                [Windows.Forms.MessageBoxButtons]::OK,
                [Windows.Forms.MessageBoxIcon]::Warning)
        }
    })
    $dialog.Controls.Add($script:TaC9AutoContinueButton)

    $script:TaC9AutoCloseButton = New-TaC9AutoButton 'CLOSE' 528 456 204
    $script:TaC9AutoCloseButton.Add_Click({
        if (-not $script:TaC9AutoBusy -and $script:TaC9AutoDialog -and -not $script:TaC9AutoDialog.IsDisposed) {
            $script:TaC9AutoDialog.Close()
        }
    })
    $dialog.Controls.Add($script:TaC9AutoCloseButton)

    $dialog.Add_FormClosing({ param($sender,$eventArgs); if ($script:TaC9AutoBusy) { $eventArgs.Cancel = $true } })
    $dialog.Add_Shown({
        $state = Read-TaC9AutoState
        if (Test-TaC9AutoInstallReady -State $state) {
            if (Test-TaC9AutoDduRunning) {
                Set-TaC9AutoUiStatus 'Waiting: finish the manual DDU cleanup and close DDU.' 50
            } else {
                Set-TaC9AutoUiStatus 'DDU checkpoint ready. Click Continue After DDU.' 50
            }
        } else {
            $preflight = Get-TaC9AutoPreflight
            $script:TaC9AutoLastPreflight = $preflight
            if ($preflight.Success) {
                $gpuName = if ($preflight.Detection) { $preflight.Detection.Name } else { 'NVIDIA GPU' }
                Set-TaC9AutoUiStatus ("Ready: $gpuName") 0
            } else {
                Set-TaC9AutoUiStatus ('Preflight needs attention: ' + ($preflight.Problems -join ' ')) 0
            }
        }
        Update-TaC9AutoButtonState
        Write-TaC9AutoLog ('Automatic installer opened. Previous state: ' + $state.Status + ' / ' + $state.Stage + '.')
    })
    [void]$dialog.ShowDialog($form)
}


# V80_GPU_INFO_PROGRESS_BEGIN
# Tracks visual step completion in the GPU guide. This is UI-only and does not change the driver workflow.
$script:TaC9TotalSteps = 12
$script:TaC9CompletedSteps = @{}
$script:TaC9StepButtons = @{}
$script:TaC9TopGpuInfoPanel = $null
$script:TaC9TopGpuInfoLine = $null
$script:TaC9TopGpuStatusBadge = $null
$script:TaC9StepProgressBar = $null
$script:TaC9StepProgressLabel = $null

function Get-TaC9StepNumberFromText {
    param([string]$Text)
    try {
        if ([string]::IsNullOrWhiteSpace($Text)) { return 0 }
        $m = [regex]::Match($Text, '^\s*(\d{1,2})\s*\.')
        if ($m.Success) { return [int]$m.Groups[1].Value }
    } catch {}
    return 0
}

function Update-TaC9StepProgressUi {
    try {
        $count = 0
        if ($script:TaC9CompletedSteps -ne $null) { $count = [int]$script:TaC9CompletedSteps.Keys.Count }
        if ($script:TaC9StepProgressBar -ne $null) {
            $script:TaC9StepProgressBar.Maximum = [int]$script:TaC9TotalSteps
            $script:TaC9StepProgressBar.Minimum = 0
            $script:TaC9StepProgressBar.Value = [Math]::Min([int]$script:TaC9TotalSteps, [Math]::Max(0,$count))
        }
        if ($script:TaC9StepProgressLabel -ne $null) {
            $script:TaC9StepProgressLabel.Text = ("Step {0} of {1} complete" -f $count, $script:TaC9TotalSteps)
        }
        foreach ($key in @($script:TaC9StepButtons.Keys)) {
            try {
                $btn = $script:TaC9StepButtons[$key]
                if ($btn -eq $null -or $btn.IsDisposed) { continue }
                $baseText = [string]$btn.Tag
                if ([string]::IsNullOrWhiteSpace($baseText)) { $baseText = [string]$btn.Text -replace '^\s*\[OK\]\s*','' }
                if ($script:TaC9CompletedSteps.ContainsKey([int]$key)) {
                    $btn.Text = "[OK] $baseText"
                    if ($btn.Enabled) {
                        $btn.BackColor = [System.Drawing.Color]::FromArgb(8,47,92)
                        $btn.FlatAppearance.BorderColor = [System.Drawing.Color]::FromArgb(72,181,255)
                    }
                } else {
                    $btn.Text = $baseText
                }
            } catch {}
        }
    } catch {}
}

function Mark-TaC9StepComplete {
    param([int]$StepNumber, [System.Windows.Forms.Button]$Button)
    try {
        if ($StepNumber -le 0 -or $StepNumber -gt $script:TaC9TotalSteps) { return }
        $script:TaC9CompletedSteps[$StepNumber] = $true
        if ($Button -ne $null) { $script:TaC9StepButtons[$StepNumber] = $Button }
        Update-TaC9StepProgressUi
    } catch {}
}
# V80_GPU_INFO_PROGRESS_END

# Main form
$form = New-Object TaC9FlickerFreeForm
$form.AutoScaleMode = [System.Windows.Forms.AutoScaleMode]::Dpi
try { $form.Icon = [System.Drawing.Icon]::ExtractAssociatedIcon([Environment]::GetCommandLineArgs()[0]) } catch {}
# V58_GPU_OPEN_ON_TOP
try { $form.TopMost = $true } catch {}
$script:MainFormRef = $form
Set-AppToLeftHalf # startup split
$form.TopMost = $false
$form.Text = "TaC-_-9s GPU Debloat"
$form.Size = New-Object System.Drawing.Size(960,1040)
$form.StartPosition = "Manual"
$form.FormBorderStyle = "Sizable"
$form.MaximizeBox = $true
$form.WindowState = [System.Windows.Forms.FormWindowState]::Normal
$form.BackColor = $script:TaC9Dark
try { $form.MinimumSize = New-Object System.Drawing.Size(640,500); $form.AutoScroll = $true } catch {}


    Set-TaC9BackgroundImage $form
$script:TaC9TopTitleHeader = $null  # V7: no separate title picture
# Left background panel only
$leftPanel = New-Object System.Windows.Forms.Panel
$leftPanel.Location = New-Object System.Drawing.Point(0,245)
$leftPanel.Size = New-Object System.Drawing.Size(330,1020)
$leftPanel.BackColor = $script:TaC9Dark
$leftPanel.Anchor = "Top,Bottom,Left"
$form.Controls.Add($leftPanel)

if (Test-Path $BackgroundPath) {
    try {
        $bg = [System.Drawing.Image]::FromFile($BackgroundPath)
        $leftPanel.BackgroundImage = $null
    } catch {}
}

# Dark shade on left so buttons are readable but background is still visible
$leftShade = New-Object System.Windows.Forms.Panel
$leftShade.Location = New-Object System.Drawing.Point(0,0)
$leftShade.Size = New-Object System.Drawing.Size(330,1020)
$leftShade.BackColor = [System.Drawing.Color]::FromArgb(3, 3, 5)
$leftShade.Dock = [System.Windows.Forms.DockStyle]::Fill
$leftPanel.Controls.Add($leftShade)
# V10_EMBLEM_BEGIN: circular TaC9 emblem in the empty bottom-left panel space.
$EmblemPath = Join-Path $ScriptRoot "Assets\TaC9_Emblem.png"
$emblemBox = New-Object System.Windows.Forms.PictureBox
$emblemBox.SizeMode = [System.Windows.Forms.PictureBoxSizeMode]::Zoom
$emblemBox.BackColor = [System.Drawing.Color]::Transparent
$emblemBox.Visible = $false
try {
    if (Test-Path -LiteralPath $EmblemPath) {
        $emblemBox.Image = [System.Drawing.Image]::FromFile($EmblemPath)
        $emblemBox.Visible = $true
    }
} catch {}
try {
    $leftShade.Controls.Add($emblemBox)
    $emblemBox.SendToBack()
} catch {}
# V10_EMBLEM_END

# V78_GPU_STATUS_CARD_BEGIN: visible NVIDIA-only GPU detection card.
$script:TaC9GpuStatusPanel = New-Object System.Windows.Forms.Panel
$script:TaC9GpuStatusPanel.Location = New-Object System.Drawing.Point(12,10)
$script:TaC9GpuStatusPanel.Size = New-Object System.Drawing.Size(306,92)
$script:TaC9GpuStatusPanel.BackColor = [System.Drawing.Color]::FromArgb(225, 4, 4, 6)
try { $script:TaC9GpuStatusPanel.BorderStyle = [System.Windows.Forms.BorderStyle]::FixedSingle } catch {}
$leftShade.Controls.Add($script:TaC9GpuStatusPanel)

$script:TaC9GpuStatusTitle = New-Object System.Windows.Forms.Label
$script:TaC9GpuStatusTitle.Text = "DETECTED GPU"
$script:TaC9GpuStatusTitle.Font = New-Object System.Drawing.Font("Segoe UI", 9.5, [System.Drawing.FontStyle]::Bold)
$script:TaC9GpuStatusTitle.ForeColor = $script:TaC9Yellow
$script:TaC9GpuStatusTitle.BackColor = [System.Drawing.Color]::Transparent
$script:TaC9GpuStatusTitle.Location = New-Object System.Drawing.Point(8,5)
$script:TaC9GpuStatusTitle.Size = New-Object System.Drawing.Size(288,18)
$script:TaC9GpuStatusTitle.TextAlign = "MiddleLeft"
$script:TaC9GpuStatusPanel.Controls.Add($script:TaC9GpuStatusTitle)

$script:TaC9GpuStatusName = New-Object System.Windows.Forms.Label
$script:TaC9GpuStatusName.Text = $script:TaC9GpuDetection.Name
$script:TaC9GpuStatusName.Font = New-Object System.Drawing.Font("Segoe UI", 9, [System.Drawing.FontStyle]::Bold)
$script:TaC9GpuStatusName.ForeColor = if ($script:TaC9GpuGateOk) { [System.Drawing.Color]::FromArgb(72,181,255) } else { [System.Drawing.Color]::FromArgb(255,120,120) }
$script:TaC9GpuStatusName.BackColor = [System.Drawing.Color]::Transparent
$script:TaC9GpuStatusName.Location = New-Object System.Drawing.Point(8,25)
$script:TaC9GpuStatusName.Size = New-Object System.Drawing.Size(288,22)
$script:TaC9GpuStatusName.AutoEllipsis = $true
$script:TaC9GpuStatusName.TextAlign = "MiddleLeft"
$script:TaC9GpuStatusPanel.Controls.Add($script:TaC9GpuStatusName)

$script:TaC9GpuStatusDetails = New-Object System.Windows.Forms.Label
$script:TaC9GpuStatusDetails.Text = $script:TaC9GpuDetection.Summary
$script:TaC9GpuStatusDetails.Font = New-Object System.Drawing.Font("Segoe UI", 7.8, [System.Drawing.FontStyle]::Regular)
$script:TaC9GpuStatusDetails.ForeColor = $script:TaC9Text
$script:TaC9GpuStatusDetails.BackColor = [System.Drawing.Color]::Transparent
$script:TaC9GpuStatusDetails.Location = New-Object System.Drawing.Point(8,48)
$script:TaC9GpuStatusDetails.Size = New-Object System.Drawing.Size(288,18)
$script:TaC9GpuStatusDetails.AutoEllipsis = $true
$script:TaC9GpuStatusPanel.Controls.Add($script:TaC9GpuStatusDetails)

$script:TaC9GpuStatusNote = New-Object System.Windows.Forms.Label
$script:TaC9GpuStatusNote.Text = if ($script:TaC9GpuGateOk) { "NVIDIA guide enabled" } else { "GPU guide enabled" }
$script:TaC9GpuStatusNote.Font = New-Object System.Drawing.Font("Segoe UI", 8, [System.Drawing.FontStyle]::Bold)
$script:TaC9GpuStatusNote.ForeColor = if ($script:TaC9GpuGateOk) { [System.Drawing.Color]::FromArgb(72,181,255) } else { $script:TaC9Yellow }
$script:TaC9GpuStatusNote.BackColor = [System.Drawing.Color]::Transparent
$script:TaC9GpuStatusNote.Location = New-Object System.Drawing.Point(8,68)
$script:TaC9GpuStatusNote.Size = New-Object System.Drawing.Size(288,18)
$script:TaC9GpuStatusNote.AutoEllipsis = $true
$script:TaC9GpuStatusPanel.Controls.Add($script:TaC9GpuStatusNote)
# V78_GPU_STATUS_CARD_END


$title = New-Object System.Windows.Forms.Label
$title.Text = ""
$title.Font = New-Object System.Drawing.Font("Segoe UI", 15, [System.Drawing.FontStyle]::Bold)
$title.ForeColor = $script:TaC9Yellow
$title.BackColor = [System.Drawing.Color]::FromArgb(0, 0, 0)
$title.Location = New-Object System.Drawing.Point(10,220)
$title.Size = New-Object System.Drawing.Size(310,70)
$title.TextAlign = "MiddleCenter"
$title.Visible = $false

$sub = New-Object System.Windows.Forms.Label
$sub.Text = ""
$sub.Font = New-Object System.Drawing.Font("Segoe UI", 8.5, [System.Drawing.FontStyle]::Bold)
$sub.ForeColor = $script:TaC9Text
$sub.BackColor = [System.Drawing.Color]::FromArgb(0, 0, 0)
$sub.Location = New-Object System.Drawing.Point(10,295)
$sub.Size = New-Object System.Drawing.Size(310,28)
$sub.TextAlign = "MiddleCenter"
$sub.Visible = $false

# Left title safety fix: keep title/subtitle inside the compact left panel.
try {
    $title.MaximumSize = New-Object System.Drawing.Size(310,70)
    $sub.MaximumSize = New-Object System.Drawing.Size(310,28)
} catch {}


# Right solid guide panel
$rightPanel = New-Object System.Windows.Forms.Panel
$rightPanel.Location = New-Object System.Drawing.Point(335,245)
$rightPanel.Size = New-Object System.Drawing.Size(610,1020)
$rightPanel.BackColor = $script:TaC9Panel
$rightPanel.Anchor = "Top,Bottom,Left,Right"
$form.Controls.Add($rightPanel)

# V80_TOP_GPU_INFO_CARD_BEGIN
$script:TaC9TopGpuInfoPanel = New-Object System.Windows.Forms.Panel
$script:TaC9TopGpuInfoPanel.Location = New-Object System.Drawing.Point(25,10)
$script:TaC9TopGpuInfoPanel.Size = New-Object System.Drawing.Size(580,92)
$script:TaC9TopGpuInfoPanel.BackColor = [System.Drawing.Color]::FromArgb(235, 4, 4, 6)
try { $script:TaC9TopGpuInfoPanel.BorderStyle = [System.Windows.Forms.BorderStyle]::FixedSingle } catch {}
$rightPanel.Controls.Add($script:TaC9TopGpuInfoPanel)

$script:TaC9TopGpuTitle = New-Object System.Windows.Forms.Label
$script:TaC9TopGpuTitle.Text = "GPU INFO / NVIDIA STATUS"
$script:TaC9TopGpuTitle.Font = New-Object System.Drawing.Font("Segoe UI", 10.5, [System.Drawing.FontStyle]::Bold)
$script:TaC9TopGpuTitle.ForeColor = $script:TaC9Yellow
$script:TaC9TopGpuTitle.BackColor = [System.Drawing.Color]::Transparent
$script:TaC9TopGpuTitle.Location = New-Object System.Drawing.Point(10,6)
$script:TaC9TopGpuTitle.Size = New-Object System.Drawing.Size(260,20)
$script:TaC9TopGpuInfoPanel.Controls.Add($script:TaC9TopGpuTitle)

$script:TaC9TopGpuStatusBadge = New-Object System.Windows.Forms.Label
$script:TaC9TopGpuStatusBadge.Text = if ($script:TaC9GpuGateOk) { "GPU GUIDE UNLOCKED" } else { "GPU GUIDE UNLOCKED" }
$script:TaC9TopGpuStatusBadge.Font = New-Object System.Drawing.Font("Segoe UI", 9, [System.Drawing.FontStyle]::Bold)
$script:TaC9TopGpuStatusBadge.ForeColor = if ($script:TaC9GpuGateOk) { [System.Drawing.Color]::FromArgb(72,181,255) } else { [System.Drawing.Color]::FromArgb(255,160,100) }
$script:TaC9TopGpuStatusBadge.BackColor = [System.Drawing.Color]::Transparent
$script:TaC9TopGpuStatusBadge.Location = New-Object System.Drawing.Point(292,6)
$script:TaC9TopGpuStatusBadge.Size = New-Object System.Drawing.Size(278,20)
$script:TaC9TopGpuStatusBadge.TextAlign = "MiddleRight"
$script:TaC9TopGpuInfoPanel.Controls.Add($script:TaC9TopGpuStatusBadge)

$script:TaC9TopGpuInfoLine = New-Object System.Windows.Forms.Label
$script:TaC9TopGpuInfoLine.Text = Get-TaC9GpuInfoHeaderText -AvailableWidth 560
$script:TaC9TopGpuInfoLine.Font = New-Object System.Drawing.Font("Segoe UI", 9.5, [System.Drawing.FontStyle]::Bold)
$script:TaC9TopGpuInfoLine.ForeColor = $script:TaC9Text
$script:TaC9TopGpuInfoLine.BackColor = [System.Drawing.Color]::Transparent
$script:TaC9TopGpuInfoLine.Location = New-Object System.Drawing.Point(10,30)
$script:TaC9TopGpuInfoLine.Size = New-Object System.Drawing.Size(560,22)
$script:TaC9TopGpuInfoLine.AutoEllipsis = $false
$script:TaC9TopGpuInfoPanel.Controls.Add($script:TaC9TopGpuInfoLine)

$script:TaC9StepProgressLabel = New-Object System.Windows.Forms.Label
$script:TaC9StepProgressLabel.Text = ("Step 0 of {0} complete" -f $script:TaC9TotalSteps)
$script:TaC9StepProgressLabel.Font = New-Object System.Drawing.Font("Segoe UI", 9, [System.Drawing.FontStyle]::Bold)
$script:TaC9StepProgressLabel.ForeColor = $script:TaC9Yellow
$script:TaC9StepProgressLabel.BackColor = [System.Drawing.Color]::Transparent
$script:TaC9StepProgressLabel.Location = New-Object System.Drawing.Point(10,58)
$script:TaC9StepProgressLabel.Size = New-Object System.Drawing.Size(160,22)
$script:TaC9TopGpuInfoPanel.Controls.Add($script:TaC9StepProgressLabel)

$script:TaC9StepProgressBar = New-Object TaC9BlueProgressBar
$script:TaC9StepProgressBar.Location = New-Object System.Drawing.Point(175,60)
$script:TaC9StepProgressBar.Size = New-Object System.Drawing.Size(395,18)
$script:TaC9StepProgressBar.Minimum = 0
$script:TaC9StepProgressBar.Maximum = [int]$script:TaC9TotalSteps
$script:TaC9StepProgressBar.Value = 0
try { $script:TaC9StepProgressBar.Style = [System.Windows.Forms.ProgressBarStyle]::Continuous } catch {}
$script:TaC9TopGpuInfoPanel.Controls.Add($script:TaC9StepProgressBar)
# V80_TOP_GPU_INFO_CARD_END

$stepTitle = New-Object System.Windows.Forms.Label
$stepTitle.Text = "Step Preview"
$stepTitle.Font = New-Object System.Drawing.Font("Segoe UI", 20, [System.Drawing.FontStyle]::Bold)
$stepTitle.ForeColor = $script:TaC9Yellow
$stepTitle.BackColor = $script:TaC9Panel2
$stepTitle.Location = New-Object System.Drawing.Point(25,20)
$stepTitle.Anchor = "Top,Left,Right"
$stepTitle.Size = New-Object System.Drawing.Size(580,45)
$rightPanel.Controls.Add($stepTitle)

$pictureBox = New-Object System.Windows.Forms.PictureBox
$pictureBox.Location = New-Object System.Drawing.Point(25,75)
$pictureBox.Anchor = "Top,Left,Right"
$pictureBox.Size = New-Object System.Drawing.Size(580,520)
$pictureBox.BackColor = [System.Drawing.Color]::FromArgb(1,1,3)
$pictureBox.BorderStyle = "FixedSingle"
$pictureBox.SizeMode = "Zoom"
try { $pictureBox.MinimumSize = New-Object System.Drawing.Size(120,80) } catch {}
$rightPanel.Controls.Add($pictureBox)

$prevImg = New-Object System.Windows.Forms.Button
$prevImg.Text = "< Prev Image"
$prevImg.Location = New-Object System.Drawing.Point(25,610)
$prevImg.Size = New-Object System.Drawing.Size(135,38)
$prevImg.BackColor = [System.Drawing.Color]::FromArgb(2,2,4)
$prevImg.ForeColor = $script:TaC9Yellow
$prevImg.FlatStyle = "Flat"
$prevImg.FlatAppearance.BorderSize = 2
$prevImg.FlatAppearance.BorderColor = $script:TaC9Yellow
Set-TaC9ButtonHover $prevImg
$prevImg.Add_Click({ Prev-StepImage })
$rightPanel.Controls.Add($prevImg)

$imageCounter = New-Object System.Windows.Forms.Label
$imageCounter.Text = "No image selected"
$imageCounter.Font = New-Object System.Drawing.Font("Segoe UI", 12, [System.Drawing.FontStyle]::Bold)
$imageCounter.ForeColor = $script:TaC9Text
$imageCounter.BackColor = $script:TaC9Panel2
$imageCounter.Location = New-Object System.Drawing.Point(315,610)
$imageCounter.Size = New-Object System.Drawing.Size(140,38)
$imageCounter.TextAlign = "MiddleCenter"
$rightPanel.Controls.Add($imageCounter)

$nextImg = New-Object System.Windows.Forms.Button
$nextImg.Text = "Next Image >"
$nextImg.Location = New-Object System.Drawing.Point(170,610)
$nextImg.Size = New-Object System.Drawing.Size(135,38)
$nextImg.BackColor = [System.Drawing.Color]::FromArgb(2,2,4)
$nextImg.ForeColor = $script:TaC9Yellow
$nextImg.FlatStyle = "Flat"
$nextImg.FlatAppearance.BorderSize = 2
$nextImg.FlatAppearance.BorderColor = $script:TaC9Yellow
Set-TaC9ButtonHover $nextImg
$nextImg.Add_Click({ Next-StepImage })
$rightPanel.Controls.Add($nextImg)

$fullImg = New-Object System.Windows.Forms.Button
$fullImg.Text = "Open Full Image"
$fullImg.Location = New-Object System.Drawing.Point(465,610)
$fullImg.Size = New-Object System.Drawing.Size(140,38)
$fullImg.BackColor = [System.Drawing.Color]::FromArgb(2,2,4)
$fullImg.ForeColor = $script:TaC9Yellow
$fullImg.FlatStyle = "Flat"
$fullImg.FlatAppearance.BorderSize = 2
$fullImg.FlatAppearance.BorderColor = $script:TaC9Yellow
Set-TaC9ButtonHover $fullImg
$fullImg.Add_Click({ Open-CurrentImageFullSize })
$rightPanel.Controls.Add($fullImg)


$descLabel = New-Object System.Windows.Forms.Label
$descLabel.Text = "Step Description"
$descLabel.Font = New-Object System.Drawing.Font("Segoe UI", 14, [System.Drawing.FontStyle]::Bold)
$descLabel.ForeColor = $script:TaC9Yellow
$descLabel.BackColor = $script:TaC9Panel2
$descLabel.Location = New-Object System.Drawing.Point(25,660)
$descLabel.Anchor = "Top,Left,Right"
$descLabel.Size = New-Object System.Drawing.Size(580,30)
$rightPanel.Controls.Add($descLabel)

$status = New-Object System.Windows.Forms.TextBox
$status.Multiline = $true
$status.ReadOnly = $true
$status.ScrollBars = "Vertical"
$status.BackColor = $script:TaC9Panel2
$status.ForeColor = $script:TaC9Text
$status.Font = New-Object System.Drawing.Font("Segoe UI", 12)
$status.Location = New-Object System.Drawing.Point(25,695)
$status.Anchor = "Top,Bottom,Left,Right"
$status.Size = New-Object System.Drawing.Size(580,300)
$status.Text = "DESCRIPTION FOR THIS IMAGE:`r`n`r`nClick a step button on the left. This box shows the instructions for the exact picture currently displayed above."
$rightPanel.Controls.Add($status)


function Open-CurrentImageFullSize {
    try {
        if ($script:StepImages -eq $null -or $script:StepImages.Count -eq 0) {
            Show-Warn "No Image" "No image is selected yet."
            return
        }

        $imgPath = $script:StepImages[$script:StepImageIndex]
        if (-not (Test-Path $imgPath)) {
            Show-Warn "Missing Image" "Could not find:`n$imgPath"
            return
        }

        Open-ToolBehindApp -FilePath $imgPath | Out-Null
        Send-MainAppBehind
    } catch {
        Show-Warn "Open Image Failed" "Could not open the current image full size.`n`n$($_.Exception.Message)"
    }
}


function Open-HtmlGuideFixed {
    Set-StepView "App HTML Guide" @(
        "01_NVIDIA_Website_Manual_Driver_Search.png"
    ) @(
        "WHAT THIS OPENS:`r`n`r`n1. This opens APP GUIDE.html from the app folder.`r`n2. This is the app/button version of the HTML guide.`r`n3. The separate MANUAL GUIDE.html is included in the folder for manual written instructions.`r`n4. Only these two HTML files should be in the app folder."
    )

    $guideToOpen = Join-Path $ScriptRoot "APP GUIDE.html"

    if (-not (Test-Path $guideToOpen)) {
        Show-Warn "App HTML Guide Missing" "Could not find:`n$guideToOpen`n`nThe app folder will open now."
        Open-ToolBehindApp -FilePath "explorer.exe" -ArgumentList "`"$ScriptRoot`"" | Out-Null
        return
    }

    $opened = $false

    try {
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName = $guideToOpen
        $psi.UseShellExecute = $true
        [System.Diagnostics.Process]::Start($psi) | Out-Null
        $opened = $true
    } catch {}

    if (-not $opened) {
        try { Invoke-Item -LiteralPath $guideToOpen; $opened = $true } catch {}
    }

    if (-not $opened) {
        try {
            $cmdArgs = '/c start "" "' + $guideToOpen + '"'
            Start-Process -FilePath "cmd.exe" -ArgumentList $cmdArgs -WindowStyle Hidden
            $opened = $true
        } catch {}
    }

    if (-not $opened) {
        Show-Warn "HTML Open Failed" "Could not open:`n$guideToOpen`n`nThe app folder will open now. Double-click APP GUIDE.html manually."
        Open-ToolBehindApp -FilePath "explorer.exe" -ArgumentList "`"$ScriptRoot`"" | Out-Null
        return
    }

    try { $script:TaC9MainWindowReleased = $true; Release-TaC9MainWindow } catch {}
}


# V9_DOUBLEBUFFER_GPU_LAYOUT
try {
    foreach ($c in @($form,$leftPanel,$leftShade,$emblemBox,$rightPanel,$script:TaC9TopGpuInfoPanel,$stepTitle,$pictureBox,$descLabel,$status)) { Enable-TaC9DoubleBuffer $c }
} catch {}

function Add-Button($text, $x, $y, $action) {
    $btn = New-Object System.Windows.Forms.Button
    $btn.Text = $text
    $btn.Tag = $text
    $stepNum = Get-TaC9StepNumberFromText $text
    $btn.Location = New-Object System.Drawing.Point($x,[Math]::Max($script:TaC9LeftButtonStartY,($y - 320 + ($script:TaC9LeftButtonStartY - 22))))
    $btn.Size = New-Object System.Drawing.Size(135,38)
    $btn.Font = New-Object System.Drawing.Font("Segoe UI", 8.5, [System.Drawing.FontStyle]::Bold)
    $btn.BackColor = [System.Drawing.Color]::FromArgb(2,2,4)
    $btn.ForeColor = $script:TaC9Yellow
    $btn.FlatStyle = "Flat"
    $btn.FlatAppearance.BorderSize = 2
    $btn.FlatAppearance.BorderColor = $script:TaC9Yellow
    Set-TaC9ButtonHover $btn

    # V65: single-click wrapper. Prevents hidden click errors from making the user click twice.
    $clickAction = $action.GetNewClosure()
    $btn.Add_Click({
        try {
            try { [System.Windows.Forms.Application]::DoEvents() } catch {}
            $snapClickTime = Get-Date
            try { Release-TaC9MainWindow } catch {}
            if ($stepNum -gt 0) { try { Schedule-TaC9ExternalStepSnapRightStrong -NotBefore $snapClickTime -MaxAttempts 180 } catch {} }
            & $clickAction
            if ($stepNum -gt 0) {
                try { Schedule-TaC9ExternalStepSnapRightStrong -NotBefore $snapClickTime -MaxAttempts 180 } catch {}
                Mark-TaC9StepComplete -StepNumber $stepNum -Button $this
            }
        } catch {
            try { Write-TaC9StartupLog ("Button failed: " + $this.Text + " :: " + $_.Exception.Message) } catch {}
            try { Show-Warn "Button Action Failed" "This button hit an error:`n$($this.Text)`n`n$($_.Exception.Message)`n`nTry once more. If it repeats, send this error." } catch {}
        } finally {
            try { Release-TaC9MainWindow } catch {}
        }
    }.GetNewClosure())
    $leftShade.Controls.Add($btn)
    # V78_TRACK_WORKFLOW_BUTTONS: only allow NVIDIA workflow buttons when NVIDIA GPU is detected.
    try {
        if ($stepNum -gt 0) { $script:TaC9StepButtons[$stepNum] = $btn }
        if ($text -notin @("Open HTML Guide", "Exit")) {
            [void]$script:TaC9WorkflowButtons.Add($btn)
        }
    } catch {}
}

function Apply-TaC9GpuGateToUi {
    try {
        if ($false) { # TaC9 unlock
            foreach ($b in @($script:TaC9WorkflowButtons)) {
                try {
                    $b.Enabled = $true # TaC9 unlock
                    $b.BackColor = [System.Drawing.Color]::FromArgb(45,45,45)
                    $b.ForeColor = [System.Drawing.Color]::FromArgb(175,175,175)
                    $b.FlatAppearance.BorderColor = [System.Drawing.Color]::FromArgb(105,105,105)
                } catch {}
            }
        }
    } catch {}
}


Add-Button "Automatic Normal Install" 15 295 { Show-TaC9AutomaticNormalInstall }
Add-Button "Apply NPI Profile Only" 175 295 { Open-NPI }
Add-Button "1. NVIDIA Driver Page" 15 350 {
    # Open the website FIRST so one click feels instant, then update the guide image/text.
    Open-UrlNormal -Url $NvidiaDriverUrl | Out-Null
    try { [System.Windows.Forms.Application]::DoEvents() } catch {}

    Set-StepView "Step 1 - NVIDIA Driver Page" @(
        "01_NVIDIA_Website_Manual_Driver_Search.png",
        "02_NVIDIA_Website_Driver_Results.png"
    ) @(
        "PAGE 1 - MANUAL DRIVER SEARCH:`r`n`r`n1. The NVIDIA driver page opens on the right side.`r`n2. Use Manual Driver Search on the page.`r`n3. Pick the exact Product Type, GPU Series, GPU model, Windows version, and language.`r`n4. Laptop users should pick the notebook/laptop GPU option if NVIDIA shows one.`r`n5. Click Find/Search to get the matching driver.`r`n`r`nDo not use the top Downloads menu. The correct driver page is already open.",
        "PAGE 2 - DRIVER RESULT:`r`n`r`n1. For gaming PCs, choose GeForce Game Ready Driver.`r`n2. For creator/workstation PCs, choose NVIDIA Studio Driver.`r`n3. Click View/Download.`r`n4. Save the NVIDIA driver EXE.`r`n5. After the driver is downloaded, go to the NVCleanstall step."
    )
}
Add-Button "2. Create DEBLOAT GPU" 175 350 { Create-DebloatFolder }

Add-Button "3. Open NVCleanstall" 15 405 { Open-NVCleanstallWithSettings }
Add-Button "4. Prepare GPU Folder" 175 405 { Open-GPUFolderStep }

Add-Button "5. Pause Updates" 15 460 {
    Set-StepView "Step 5 - Pause Windows Updates" @(
        "09_Windows_Update_Pause_Resume.png"
    ) @(
        "PAUSE WINDOWS UPDATE:`r`n`r`n1. This pauses Windows Update for 7 days.`r`n2. This helps stop Windows from replacing the NVIDIA driver during cleanup/install.`r`n3. If updates are already paused or disabled, this step skips safely.`r`n`r`nAfter it finishes, continue to Step 6 - Open DDU."
    )
    Invoke-TaC9Step5PauseUpdatesSilent
}
Add-Button "6. Open DDU" 175 460 { Open-DDU }

Add-Button "7. Run Clean Setup" 15 515 { Install-CleanDriver }
Add-Button "8. NVIDIA Control Panel" 175 515 { Install-NvidiaControlPanelFromStoreStep }

Add-Button "9. Microsoft Store Installer" 15 570 { Install-MicrosoftStoreForCustomOSStep }
Add-Button "10. Resume Updates" 175 570 {
    Set-StepView "Step 10 - Resume Windows Updates" @(
        "09_Windows_Update_Pause_Resume.png"
    ) @(
        "RESUME WINDOWS UPDATE:`r`n`r`n1. This clears the temporary update pause created in Step 5.`r`n2. If Step 5 skipped, this step skips too.`r`n3. After this step, continue to Step 11 - Apply NVIDIA Profile."
    )
    Invoke-TaC9Step10ResumeUpdatesSilent
}

Add-Button "11. Apply NPI Profile" 15 625 { Open-NPI }
Add-Button "12. NVIDIA CP" 175 625 { Open-NvidiaControlPanel }

Add-Button "Open HTML Guide" 15 680 { Open-HtmlGuideFixed }

Add-Button "NVClean Checklist" 15 735 {
    Show-NVCleanstallChecklistInApp
    Open-NVCleanstallChecklistFile
}
Add-Button "Exit" 175 735 { $form.Close() }

Apply-TaC9GpuGateToUi
Update-TaC9StepProgressUi



function Show-AppOnTopAtStartupOnly {
    try {
        if ($form -eq $null -or $form.IsDisposed) { return }

        # Bring the guide to the front when it first opens only, but do not keep it locked TopMost.
        $form.TopMost = $false
        $form.Activate()
        $form.BringToFront()

        # Then turn TopMost off so browsers, Store, DDU, NVCleanstall, NPI, etc. can open above it.
        $startupTopTimer = New-Object System.Windows.Forms.Timer
        $startupTopTimer.Interval = 1200
        $startupTopTimer.Add_Tick({
            try {
                $form.TopMost = $false
                $startupTopTimer.Stop()
                $startupTopTimer.Dispose()
            } catch {}
        })
        $startupTopTimer.Start()
    } catch {}
}

function Update-ResponsiveLayout {
    try {
        if ($form -eq $null -or $rightPanel -eq $null) { return }

        $clientW = [int]$form.ClientSize.Width
        $clientH = [int]$form.ClientSize.Height
        $wa = Get-PrimaryWorkArea
        $screenW = [Math]::Max(1, [int]$wa.Width)
        $screenH = [Math]::Max(1, [int]$wa.Height)
        $clientW = [Math]::Max(620, $clientW)
        $clientH = [Math]::Max(500, $clientH)

        # Read the active monitor working area and choose a layout that fits the real resolution.
        $shortDisplay = ($screenH -lt 900 -or $clientH -lt 720)
        $headerH = if ($shortDisplay) {
            [Math]::Min(205, [Math]::Max(145, [int]($clientH * 0.19)))
        } else {
            [Math]::Min(260, [Math]::Max(185, [int]($clientH * 0.22)))
        }
        $leftW = if ($clientW -lt 760) { 235 } elseif ($clientW -lt 950) { 300 } else { 330 }
        $gap = 10
        $rightX = $leftW + $gap
        $contentTop = $headerH
        $contentH = [Math]::Max(600, $clientH - $headerH - 8)
        $rightW = [Math]::Max(320, $clientW - $rightX - 12)
        $rightH = $contentH

        if ($script:TaC9TopTitleHeader) {
            $script:TaC9TopTitleHeader.Visible = $false
        }
        if ($leftPanel -ne $null) {
            $leftPanel.Location = New-Object System.Drawing.Point(0,$contentTop)
            $leftPanel.Size = New-Object System.Drawing.Size($leftW,$contentH)
        }
        if ($leftShade -ne $null) {
            $leftShade.Size = New-Object System.Drawing.Size($leftW,$contentH)
        }
        # Keep left-side buttons usable on lower resolutions / smaller app windows.
        try {
            # V78_GPU_STATUS_LAYOUT_BEGIN
            $buttonStartY = if ($script:TaC9LeftButtonStartY -gt 0) { [int]$script:TaC9LeftButtonStartY } else { 118 }
            if ($script:TaC9GpuStatusPanel -ne $null) {
                $script:TaC9GpuStatusPanel.Location = New-Object System.Drawing.Point(12,10)
                $gpuStatusW = [Math]::Max(190, $leftW - 24)
                $script:TaC9GpuStatusPanel.Size = New-Object System.Drawing.Size($gpuStatusW,92)
                foreach ($lbl in @($script:TaC9GpuStatusTitle,$script:TaC9GpuStatusName,$script:TaC9GpuStatusDetails,$script:TaC9GpuStatusNote)) {
                    try { $lbl.Size = New-Object System.Drawing.Size([Math]::Max(170, $gpuStatusW - 18), $lbl.Height) } catch {}
                }
            }
            # V78_GPU_STATUS_LAYOUT_END
            $btns = @($leftShade.Controls | Where-Object { $_ -is [System.Windows.Forms.Button] })
            if ($leftW -lt 320) {
                $bw = [Math]::Max(110, $leftW - 24)
                for ($i=0; $i -lt $btns.Count; $i++) {
                    $btns[$i].Location = New-Object System.Drawing.Point(12, ($buttonStartY + ($i * 42)))
                    $btns[$i].Size = New-Object System.Drawing.Size($bw,36)
                    $btns[$i].Font = New-Object System.Drawing.Font("Segoe UI", 7.5, [System.Drawing.FontStyle]::Bold)
                }
            } else {
                for ($i=0; $i -lt $btns.Count; $i++) {
                    $col = $i % 2; $row = [Math]::Floor($i / 2)
                    $btns[$i].Location = New-Object System.Drawing.Point((15 + ($col * 160)), ($buttonStartY + ($row * 55)))
                    $btns[$i].Size = New-Object System.Drawing.Size(135,38)
                    $btns[$i].Font = New-Object System.Drawing.Font("Segoe UI", 8.5, [System.Drawing.FontStyle]::Bold)
                }
            }
            try { $leftShade.AutoScroll = $true; $leftShade.AutoScrollMinSize = New-Object System.Drawing.Size($leftW, [Math]::Max($contentH, ($buttonStartY + 90 + ([Math]::Ceiling($btns.Count / 2) * 55)))) } catch {}
        } catch {}
        # V10_EMBLEM_LAYOUT_BEGIN: keep emblem scalable and locked to the bottom of the left empty space.
        try {
            if ($emblemBox -ne $null) {
                $emblemSize = [Math]::Min(($leftW - 30), [Math]::Max(225, [int]($contentH * 0.32)))
                if ($emblemSize -gt 300) { $emblemSize = 300 }
                $emblemX = [Math]::Max(15, [int](($leftW - $emblemSize) / 2))
                $buttonRows = if ($leftW -lt 320) { [Math]::Max(1,$btns.Count) } else { [Math]::Max(1,[Math]::Ceiling($btns.Count / 2)) }
                $buttonPitch = if ($leftW -lt 320) { 42 } else { 55 }
                $buttonsBottom = $buttonStartY + ($buttonRows * $buttonPitch)
                $emblemY = [Math]::Max(($buttonsBottom + 18), [int]($contentH - $emblemSize - 18))
                $emblemBox.Location = New-Object System.Drawing.Point($emblemX, $emblemY)
                $emblemBox.Size = New-Object System.Drawing.Size($emblemSize, $emblemSize)
                $emblemBox.SendToBack()
                $requiredLeftHeight = [Math]::Max($contentH, ($emblemY + $emblemSize + 18))
                $leftShade.AutoScroll = $true
                $leftShade.AutoScrollMinSize = New-Object System.Drawing.Size(0,$requiredLeftHeight)
            }
        } catch {}
        # V10_EMBLEM_LAYOUT_END


        $rightPanel.Location = New-Object System.Drawing.Point($rightX, $contentTop)
        $rightPanel.Size = New-Object System.Drawing.Size($rightW, $rightH)

        $pad = 25
        $innerW = [Math]::Max(260, $rightW - ($pad * 2))

        $topInfoH = if ($innerW -lt 480) { 136 } elseif ($innerW -lt 760) { 116 } else { 92 }
        if ($script:TaC9TopGpuInfoPanel -ne $null) {
            $script:TaC9TopGpuInfoPanel.Location = New-Object System.Drawing.Point($pad, 10)
            $script:TaC9TopGpuInfoPanel.Size = New-Object System.Drawing.Size($innerW, $topInfoH)
            try {
                $veryCompactInfo = $innerW -lt 480
                $compactInfo = $innerW -lt 760
                $script:TaC9TopGpuTitle.Location = New-Object System.Drawing.Point(10,6)
                $titleWidth = if ($veryCompactInfo) { [Math]::Max(180,$innerW - 20) } else { [Math]::Max(180, [int]($innerW * 0.45)) }
                $script:TaC9TopGpuTitle.Size = New-Object System.Drawing.Size($titleWidth,20)
                $script:TaC9TopGpuStatusBadge.Visible = -not $veryCompactInfo
                $script:TaC9TopGpuStatusBadge.Location = New-Object System.Drawing.Point([int]($innerW * 0.48),6)
                $script:TaC9TopGpuStatusBadge.Size = New-Object System.Drawing.Size([Math]::Max(150, [int]($innerW * 0.50)),20)

                $infoHeight = if ($veryCompactInfo) { 58 } elseif ($compactInfo) { 40 } else { 22 }
                $script:TaC9TopGpuInfoLine.Location = New-Object System.Drawing.Point(10,30)
                $script:TaC9TopGpuInfoLine.Size = New-Object System.Drawing.Size([Math]::Max(220, $innerW - 20),$infoHeight)
                $script:TaC9TopGpuInfoLine.AutoEllipsis = $false
                $script:TaC9TopGpuInfoLine.Text = Get-TaC9GpuInfoHeaderText -AvailableWidth $innerW
                $desiredInfoFont = if ($veryCompactInfo) { 8.0 } elseif ($compactInfo) { 8.5 } else { 9.5 }
                if ([Math]::Abs($script:TaC9TopGpuInfoLine.Font.Size - $desiredInfoFont) -gt 0.1) {
                    $oldInfoFont = $script:TaC9TopGpuInfoLine.Font
                    $script:TaC9TopGpuInfoLine.Font = New-Object System.Drawing.Font("Segoe UI", $desiredInfoFont, [System.Drawing.FontStyle]::Bold)
                    try { $oldInfoFont.Dispose() } catch {}
                }

                $progressY = if ($veryCompactInfo) { 108 } elseif ($compactInfo) { 88 } else { 60 }
                $script:TaC9StepProgressLabel.Location = New-Object System.Drawing.Point(10,($progressY - 2))
                $progressLabelWidth = if ($veryCompactInfo) { 140 } else { 165 }
                $script:TaC9StepProgressLabel.Size = New-Object System.Drawing.Size($progressLabelWidth,22)
                $progressX = if ($veryCompactInfo) { 155 } else { 180 }
                $script:TaC9StepProgressBar.Location = New-Object System.Drawing.Point($progressX,$progressY)
                $script:TaC9StepProgressBar.Size = New-Object System.Drawing.Size([Math]::Max(80, $innerW - $progressX - 10),18)
            } catch {}
        }

        $stepTitleY = 10 + $topInfoH + 10
        $stepTitleH = if ($innerW -lt 480) { 58 } elseif ($innerW -lt 760) { 46 } else { 34 }
        $stepTitle.Location = New-Object System.Drawing.Point($pad, $stepTitleY)
        $stepTitle.Size = New-Object System.Drawing.Size($innerW, $stepTitleH)
        $stepTitle.AutoEllipsis = $false
        $stepTitle.TextAlign = [System.Drawing.ContentAlignment]::MiddleLeft
        $desiredTitleFont = if ($innerW -lt 480) { 13.5 } elseif ($innerW -lt 760) { 16.0 } else { 20.0 }
        if ([Math]::Abs($stepTitle.Font.Size - $desiredTitleFont) -gt 0.1) {
            $oldTitleFont = $stepTitle.Font
            $stepTitle.Font = New-Object System.Drawing.Font("Segoe UI", $desiredTitleFont, [System.Drawing.FontStyle]::Bold)
            try { $oldTitleFont.Dispose() } catch {}
        }

        $pictureTop = $stepTitleY + $stepTitleH + 6
        $buttonH = 38
        $descLabelH = 30
        $bottomPad = 12
        # V9: bigger description box while keeping the screenshot scalable.
        if ($rightH -ge 800) {
            $minDescH = 180
            $preferredDescH = [Math]::Max(200, [Math]::Min(260, [int]($rightH * 0.24)))
        } elseif ($rightH -ge 650) {
            $minDescH = 140
            $preferredDescH = 170
        } else {
            $minDescH = 95
            $preferredDescH = 120
        }

                $navBlockH = if ($innerW -lt 440) { ($buttonH * 2) + 6 } else { $buttonH }
        $availableForPicture = $rightH - $pictureTop - 15 - $navBlockH - 15 - $descLabelH - 5 - $preferredDescH - $bottomPad
        $pictureH = [Math]::Max(120, $availableForPicture)
        if ($pictureH -gt [int]($rightH * 0.70)) { $pictureH = [int]($rightH * 0.70) }

        $pictureBox.Location = New-Object System.Drawing.Point($pad, $pictureTop)
        $pictureBox.Size = New-Object System.Drawing.Size($innerW, $pictureH)

        $buttonY = $pictureTop + $pictureH + 15
        if ($innerW -ge 780) {
            $prevImg.Location = New-Object System.Drawing.Point($pad, $buttonY)
            $prevImg.Size = New-Object System.Drawing.Size(120, $buttonH)
            $counterW = [Math]::Min(260, [Math]::Max(170, [int]($innerW * 0.25)))
            $imageCounter.Location = New-Object System.Drawing.Point([int]($pad + (($innerW - $counterW) / 2)), $buttonY)
            $imageCounter.Size = New-Object System.Drawing.Size($counterW, $buttonH)
            $fullW = 145
            $nextW = 130
            $nextImg.Location = New-Object System.Drawing.Point([int]($pad + $innerW - $nextW), $buttonY)
            $nextImg.Size = New-Object System.Drawing.Size($nextW, $buttonH)
            $fullImg.Location = New-Object System.Drawing.Point([int]($pad + $innerW - $nextW - $fullW - 15), $buttonY)
            $fullImg.Size = New-Object System.Drawing.Size($fullW, $buttonH)
            $fullImg.Text = 'Open Full Image'
        } elseif ($innerW -ge 440) {
            $navGap = 8
            $prevW = 90
            $counterW = 125
            $fullW = 100
            $nextW = [Math]::Min(130,[Math]::Max(85,$innerW - $prevW - $counterW - $fullW - ($navGap * 3)))
            $navTotal = $prevW + $counterW + $fullW + $nextW + ($navGap * 3)
            $navX = $pad + [Math]::Max(0,[int](($innerW - $navTotal) / 2))
            $prevImg.Location = New-Object System.Drawing.Point($navX,$buttonY)
            $prevImg.Size = New-Object System.Drawing.Size($prevW,$buttonH)
            $navX += $prevW + $navGap
            $imageCounter.Location = New-Object System.Drawing.Point($navX,$buttonY)
            $imageCounter.Size = New-Object System.Drawing.Size($counterW,$buttonH)
            $navX += $counterW + $navGap
            $fullImg.Location = New-Object System.Drawing.Point($navX,$buttonY)
            $fullImg.Size = New-Object System.Drawing.Size($fullW,$buttonH)
            $fullImg.Text = 'Full Image'
            $navX += $fullW + $navGap
            $nextImg.Location = New-Object System.Drawing.Point($navX,$buttonY)
            $nextImg.Size = New-Object System.Drawing.Size([Math]::Max(85,[Math]::Min($nextW,($pad + $innerW - $navX))),$buttonH)
        } else {
            $navGap = 6
            $cellW = [Math]::Max(105,[int](($innerW - $navGap) / 2))
            $rightCellX = $pad + $cellW + $navGap
            $secondRowY = $buttonY + $buttonH + $navGap
            $prevImg.Location = New-Object System.Drawing.Point($pad,$buttonY)
            $prevImg.Size = New-Object System.Drawing.Size($cellW,$buttonH)
            $nextImg.Location = New-Object System.Drawing.Point($rightCellX,$buttonY)
            $nextImg.Size = New-Object System.Drawing.Size([Math]::Max(105,$innerW - $cellW - $navGap),$buttonH)
            $imageCounter.Location = New-Object System.Drawing.Point($pad,$secondRowY)
            $imageCounter.Size = New-Object System.Drawing.Size($cellW,$buttonH)
            $fullImg.Location = New-Object System.Drawing.Point($rightCellX,$secondRowY)
            $fullImg.Size = New-Object System.Drawing.Size([Math]::Max(105,$innerW - $cellW - $navGap),$buttonH)
            $fullImg.Text = 'Open Full Image'
    }
        $descY = $buttonY + $navBlockH + 15
        $descLabel.Location = New-Object System.Drawing.Point($pad, $descY)
        $descLabel.Size = New-Object System.Drawing.Size($innerW, $descLabelH)

        $statusY = $descY + $descLabelH + 5
        $statusH = [Math]::Max($minDescH, $rightH - $statusY - $bottomPad)
        $status.Location = New-Object System.Drawing.Point($pad, $statusY)
        $status.Size = New-Object System.Drawing.Size($innerW, $statusH)
    } catch {
        # Do not crash the app from a resize event.
    }
}


function Resize-TaC9TopHeaderOnly {
    try { Update-ResponsiveLayout } catch {}
}
$form.Add_Resize({ Resize-TaC9TopHeaderOnly })
Resize-TaC9TopHeaderOnly

Set-StepView "Welcome" @(
    "01_NVIDIA_Website_Manual_Driver_Search.png"
) @(
    ("DETECTED GPU:`r`n" + $script:TaC9GpuDetection.DisplayLine + "`r`n" + $script:TaC9GpuDetection.Summary + "`r`nDISPLAY: " + $script:TaC9DisplayInfo + "`r`n`r`nWELCOME:`r`n`r`nThis NVIDIA guide walks through the driver cleanup and setup process step by step.`r`n`r`nUse the left-side buttons in order from Step 1 to Step 12.`r`nRead the description box before each step.`r`nWhen a tool or website opens, it will be placed on the right side once and then unlocked so it can be moved, resized, minimized, or closed normally.`r`n`r`nSTART WITH:`r`nStep 1 - NVIDIA Driver Page.")
)

function Refresh-TaC9HardwareHeader {
    try {
        $script:TaC9GpuDetection = Get-TaC9GpuDetection
        $script:TaC9DisplayInfo = Get-TaC9DisplayInfo
        if ($script:TaC9GpuStatusName -ne $null) { $script:TaC9GpuStatusName.Text = $script:TaC9GpuDetection.Name }
        if ($script:TaC9GpuStatusDetails -ne $null) { $script:TaC9GpuStatusDetails.Text = $script:TaC9GpuDetection.Summary }
        if ($script:TaC9TopGpuInfoLine -ne $null) {
            $script:TaC9TopGpuInfoLine.Text = Get-TaC9GpuInfoHeaderText -AvailableWidth ([Math]::Max(220,[int]$script:TaC9TopGpuInfoLine.Width))
        }
        try { Update-ResponsiveLayout } catch {}
    } catch {}
}
$form.Add_Shown({
    Refresh-TaC9HardwareHeader
    # Startup behavior: snap left once, then release TopMost/positioning so the user can move/minimize freely.
    try { Snap-AppLeftExactOnceThenRelease } catch {}
    # V78_NVIDIA_ONLY_WARNING: lock guide if no NVIDIA GPU is detected.
    try {
        if ($false) { # TaC9 unlock
            Show-Warn "NVIDIA GPU Required" ($script:TaC9GpuDetection.Warning + "`n`nDetected: " + $script:TaC9GpuDetection.Name + "`n`nThis GPU app will not run AMD/Intel GPU steps. Use this guide only on NVIDIA PCs.")
        }
    } catch {}
})

Write-TaC9StartupLog "Showing main form."


try {
    $rightPanel.Anchor = [System.Windows.Forms.AnchorStyles]::Top -bor [System.Windows.Forms.AnchorStyles]::Bottom -bor [System.Windows.Forms.AnchorStyles]::Left -bor [System.Windows.Forms.AnchorStyles]::Right
    $pictureBox.Anchor = [System.Windows.Forms.AnchorStyles]::Top -bor [System.Windows.Forms.AnchorStyles]::Left -bor [System.Windows.Forms.AnchorStyles]::Right
    $status.Anchor = [System.Windows.Forms.AnchorStyles]::Top -bor [System.Windows.Forms.AnchorStyles]::Bottom -bor [System.Windows.Forms.AnchorStyles]::Left -bor [System.Windows.Forms.AnchorStyles]::Right
} catch {}

$form.Add_Resize({ Update-ResponsiveLayout })

$script:TaC9MainDisplayHandler = $null
try {
    $script:TaC9MainDisplayHandler = [System.EventHandler]{ param($sender,$eventArgs); try { Update-ResponsiveLayout; Refresh-TaC9HardwareHeader } catch {} }
    [Microsoft.Win32.SystemEvents]::add_DisplaySettingsChanged($script:TaC9MainDisplayHandler)
} catch {}
$form.Add_FormClosing({
    try { [void](Confirm-TaC9ConsumerExitSafety) } catch {}
})
$form.Add_FormClosed({
    try {
        if ($script:TaC9MainDisplayHandler) { [Microsoft.Win32.SystemEvents]::remove_DisplaySettingsChanged($script:TaC9MainDisplayHandler) }
    } catch {}
    $script:TaC9MainDisplayHandler = $null
})
# Run once at startup so the layout fills the current window size.
Update-ResponsiveLayout

# Startup snap/topmost duplicate removed. The single Add_Shown handler above snaps once and releases.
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

# Premium GPU commands run before the retained WinForms message loop. The old
# guide never appears; only required third-party GPU tools may show a window.
$script:TaC9PremiumSupportArea = 'GPU'
$premiumAction = Get-TaC9PremiumAction
if (-not [string]::IsNullOrWhiteSpace($premiumAction)) {
    $exitCode = 0
    $script:TaC9PremiumGpuNotice = ''
    try {
        $request = Read-TaC9PremiumRequest

        # Retained workflows use these helpers for user-facing messages. In the
        # premium route those messages belong in the operation overlay.
        function Show-Info([string]$title, [string]$message) {
            $script:TaC9PremiumGpuNotice = $message
            Write-TaC9PremiumChildProgress 92 $title $message
        }
        function Show-Warn([string]$title, [string]$message) {
            $script:TaC9PremiumGpuNotice = $message
            Write-TaC9PremiumChildProgress 88 $title $message
        }
        function Set-TaC9AutoUiStatus {
            param([string]$Message, [int]$Percent = -1)
            $mapped = if ($Percent -ge 0) { $Percent } else { 35 }
            Write-TaC9PremiumChildProgress $mapped 'Automatic GPU Debloat' $Message
        }
        function Get-TaC9PremiumNpiLaunchPackage {
            $bundledFolder = Join-Path $ScriptRoot 'Included Files\NVIDIA Profile Inspector'
            $bundledExe = Join-Path $bundledFolder 'nvidiaProfileInspector.exe'
            $source = Get-TaC9LatestNpiSourceFolder -BundledFolder $bundledFolder
            $sourceExe = [string]$source.Exe
            $sourceVersion = Get-TaC9NpiExecutableVersion $sourceExe
            $minimumVersion = Get-TaC9NpiExecutableVersion $bundledExe
            if (-not (Test-Path -LiteralPath $sourceExe -PathType Leaf)) { throw 'The verified NVIDIA Profile Inspector executable is missing.' }
            if ($sourceVersion -lt $minimumVersion) { throw "NVIDIA Profile Inspector $sourceVersion is older than the required $minimumVersion engine." }
            [void](Get-FileHash -LiteralPath $sourceExe -Algorithm SHA256 -ErrorAction Stop)
            return [pscustomobject]@{ Exe=$sourceExe; Version=$sourceVersion }
        }
        function Get-TaC9PremiumGpuAudit {
            param([Parameter(Mandatory=$true)][object]$State)
            return [pscustomobject][ordered]@{
                nvCleanstallVersion = [string]$State.NvCleanstallVersion
                nvCleanstallLaunched = -not [string]::IsNullOrWhiteSpace([string]$State.NvCleanstallLaunchedUtc)
                nvCleanstallCompleted = -not [string]::IsNullOrWhiteSpace([string]$State.NvCleanstallCompletedUtc)
                packageVerified = [bool]$State.NvCleanstallPackageVerified
                gpuAppsClosed = -not [string]::IsNullOrWhiteSpace([string]$State.GpuAppsClosedUtc)
                gpuAppsClosedUtc = [string]$State.GpuAppsClosedUtc
                closedGpuApps = @($State.ClosedGpuApps | ForEach-Object { [string]$_ })
                nvidiaCompanionCleanupVerified = [bool]$State.NvidiaCompanionCleanupVerified
                nvidiaCompanionCleanupUtc = [string]$State.NvidiaCompanionCleanupUtc
                removedNvidiaCompanionPackages = @($State.RemovedNvidiaCompanionPackages | ForEach-Object { [string]$_ })
                dduMode = [string]$State.DduMode
                dduCompleted = -not [string]::IsNullOrWhiteSpace([string]$State.DduCompletedUtc)
                dduVerified = [bool]$State.DduVerified
                driverInstalled = [bool]$State.DriverInstalled
                driverInstallExitCode = $State.DriverInstallExitCode
                controlPanelReady = [bool]$State.ControlPanelReady
                profileApplied = [bool]$State.ProfileApplied
                displaySettingsApplied = [bool]$State.DisplaySettingsApplied
            }
        }

        Write-TaC9PremiumChildProgress 4 'GPU engine ready' 'Reading the NVIDIA driver checkpoint, verified profile, and hardware preflight.'
        switch ($premiumAction) {
            'query-state' {
                $state = Read-TaC9AutoState
                $preflight = Get-TaC9AutoPreflight
                Write-TaC9PremiumResult $true 'GPU Studio state loaded.' ([pscustomobject]@{
                    status = [string]$state.Status
                    stage = [string]$state.Stage
                    canContinue = [bool](Test-TaC9AutoInstallReady -State $state)
                    dduRunning = [bool](Test-TaC9AutoDduRunning)
                    preflightSuccess = [bool]$preflight.Success
                    problems = @($preflight.Problems | ForEach-Object { [string]$_ })
                    gpu = if ($preflight.Detection) { [string]$preflight.Detection.Name } else { '' }
                    currentDriver = [string](Get-TaC9AutoCurrentDriverVersion)
                    selectedDriver = [string]$state.SelectedDriverVersion
                    lastError = [string]$state.LastError
                    audit = Get-TaC9PremiumGpuAudit -State $state
                }) 0
            }
            'auto-start' {
                $preflight = Get-TaC9AutoPreflight
                if (-not $preflight.Success) { throw (($preflight.Problems | ForEach-Object { [string]$_ }) -join ' ') }
                $script:TaC9PremiumOneClick = ($env:TAC9_GPU_AUTO_VALIDATE_DDU_SELECTION_ONLY -ne '1' -and $env:TAC9_GPU_AUTO_VALIDATE_MANUAL_DDU_FLOW -ne '1')
                Write-TaC9PremiumChildProgress 12 'GPU preflight passed' 'Selecting and validating the newest compatible WHQL Game Ready package.'
                Invoke-TaC9AutomaticNormalInstall
                $state = Read-TaC9AutoState
                if ($env:TAC9_GPU_AUTO_VALIDATE_PACKAGE_ONLY -eq '1') {
                    Write-TaC9PremiumResult $true 'The compatible WHQL Game Ready package passed non-destructive validation.' ([pscustomobject]@{ status=[string]$state.Status; stage=[string]$state.Stage; canContinue=$false }) 0
                    break
                }
                if ($env:TAC9_GPU_AUTO_VALIDATE_MANUAL_DDU_FLOW -eq '1') {
                    Write-TaC9PremiumResult $true 'The recoverable DDU checkpoint passed non-destructive validation.' ([pscustomobject]@{ status=[string]$state.Status; stage=[string]$state.Stage; canContinue=[bool](Test-TaC9AutoInstallReady -State $state) }) 0
                    break
                }
                Write-TaC9PremiumChildProgress 50 'Starting verified DDU cleanup' 'Selecting GPU / NVIDIA and Clean and do NOT restart automatically.'
                $dduResult = Invoke-TaC9AutomaticDduCleanup
                $state = Read-TaC9AutoState
                if ($dduResult.SelectionOnly) {
                    Write-TaC9PremiumResult $true 'DDU selection automation passed without cleaning or changing the driver.' ([pscustomobject]@{ status=[string]$state.Status; stage=[string]$state.Stage; canContinue=$false }) 0
                    break
                }
                Write-TaC9PremiumChildProgress 65 'DDU cleanup verified' 'Installing the prepared driver, validating NVIDIA Control Panel, and applying the TaC9 profile.'
                Invoke-TaC9InstallPreparedDriver
                $state = Read-TaC9AutoState
                Write-TaC9PremiumResult $true 'One-click Automatic GPU Debloat completed. Restart Windows normally when convenient.' ([pscustomobject]@{ status=[string]$state.Status; stage=[string]$state.Stage; driver=[string]$state.DriverAfter; canContinue=$false }) 0
            }
            'gpu-preflight' {
                Write-TaC9PremiumChildProgress 10 'GPU utility preflight' 'Closing known GPU tuning, overclocking, overlay, and monitoring utilities.'
                $closed = @(Invoke-TaC9AutoGpuAppPreflight)
                $state = Read-TaC9AutoState
                Write-TaC9PremiumResult $true ('GPU utility preflight completed. Closed ' + $closed.Count + ' running tool(s).') ([pscustomobject]@{
                    closed = @($closed)
                    audit = Get-TaC9PremiumGpuAudit -State $state
                }) 0
            }
            'auto-continue' {
                $state = Read-TaC9AutoState
                if (-not (Test-TaC9AutoInstallReady -State $state)) { throw 'No validated NVIDIA package is waiting at the DDU checkpoint.' }
                if (Test-TaC9AutoDduRunning) { throw 'DDU is still open. Finish the manual cleanup and close DDU before continuing.' }
                Write-TaC9PremiumChildProgress 52 'Continuing after DDU' 'Installing the prepared driver, validating NVIDIA Control Panel, and applying the TaC9 profile.'
                Invoke-TaC9InstallPreparedDriver
                $state = Read-TaC9AutoState
                Write-TaC9PremiumResult $true 'Automatic GPU Debloat completed. Restart Windows normally when convenient.' ([pscustomobject]@{ status=[string]$state.Status; stage=[string]$state.Stage; driver=[string]$state.DriverAfter }) 0
            }
            'npi' {
                Write-TaC9PremiumChildProgress 18 'Preparing NVIDIA profile' 'Backing up the current profile and verifying the bundled Profile Inspector engine.'
                Open-NPI
                $message = if ([string]::IsNullOrWhiteSpace($script:TaC9PremiumGpuNotice)) { 'The approved NVIDIA profile was imported, saved, and verified through NVAPI.' } else { $script:TaC9PremiumGpuNotice }
                Write-TaC9PremiumResult $true $message ([pscustomobject]@{ profile='621.24.txt' }) 0
            }
            'ncp' {
                Open-NvidiaControlPanel
                Write-TaC9PremiumResult $true 'NVIDIA Control Panel was opened in the foreground.' $null 0
            }
            'npi-open' {
                $existing = @(Get-Process -Name 'nvidiaProfileInspector' -ErrorAction SilentlyContinue | Where-Object { $_.MainWindowHandle -ne [IntPtr]::Zero } | Select-Object -First 1)
                if ($existing.Count -gt 0) {
                    [void][TaC9WindowTools]::ShowWindow($existing[0].MainWindowHandle, 9)
                    [void][TaC9WindowTools]::SetForegroundWindow($existing[0].MainWindowHandle)
                    Write-TaC9PremiumResult $true 'The running NVIDIA Profile Inspector window was brought to the foreground.' $null 0
                    break
                }
                $package = Get-TaC9PremiumNpiLaunchPackage
                $process = Start-Process -FilePath ([string]$package.Exe) -WorkingDirectory (Split-Path -Parent ([string]$package.Exe)) -PassThru
                try {
                    for ($attempt=0; $attempt -lt 12 -and $process.MainWindowHandle -eq [IntPtr]::Zero; $attempt++) { Start-Sleep -Milliseconds 100; $process.Refresh() }
                    if ($process.MainWindowHandle -ne [IntPtr]::Zero) { [void][TaC9WindowTools]::ShowWindow($process.MainWindowHandle, 9); [void][TaC9WindowTools]::SetForegroundWindow($process.MainWindowHandle) }
                } catch {}
                Write-TaC9PremiumResult $true 'The verified portable NVIDIA Profile Inspector was opened.' ([pscustomobject]@{ version=[string]$package.Version }) 0
            }
            default { throw "Unknown GPU premium action: $premiumAction" }
        }
        Write-TaC9PremiumChildProgress 100 'GPU operation complete' 'The premium GPU workspace received the verified engine result.'
    } catch {
        $exitCode = 12
        Write-TaC9PremiumChildProgress 100 'GPU operation stopped safely' $_.Exception.Message
        Write-TaC9PremiumResult $false $_.Exception.Message $null $exitCode
    }
    exit $exitCode
}
exit 4
[void]$form.ShowDialog()
Write-TaC9StartupLog "Main form closed."

# V56_EXTERNAL_TOPMOST_APPLIED: external GPU tools/websites are promoted TopMost so Next Image cannot bury them behind the GPU app, without minimizing the app.

# V74_GPU_STEP11_NPI_COPY_DELETE_LATEST_FIX

# TaC9 clean final force-enable NPI/GPU workflow
try {
$script:TaC9GpuGateOk = $true # TaC9 unlock: allow Microsoft Basic Display / driver install workflow
    foreach ($b in @($script:TaC9WorkflowButtons)) {
        try {
            $b.Enabled = $true
            $b.BackColor = [System.Drawing.Color]::FromArgb(2,2,4)
            $b.ForeColor = $script:TaC9Yellow
            $b.FlatAppearance.BorderColor = $script:TaC9Yellow
        } catch {}
    }
    try { $script:TaC9GpuStatusNote.Text = "GPU guide enabled" } catch {}
    try { $script:TaC9TopGpuStatusBadge.Text = "GPU GUIDE UNLOCKED" } catch {}
} catch {}
# TaC9 clean final force-enable NPI/GPU workflow




