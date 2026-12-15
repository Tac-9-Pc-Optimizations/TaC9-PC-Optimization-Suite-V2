# TaC9 CLEAN NPI PROFILE UPDATE
$script:TaC9NpiProfileDescription = "Step 11 automatically applies the approved 617.42.txt NVIDIA full-driver profile and saves it through NVAPI. No manual import is required."
$script:TaC9NpiProfilePopup = "Step 11 automatically imports and saves the approved 617.42.txt NVIDIA profile. No file picker or manual Apply Changes step is required."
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

# Free actions retain signed, expiring, single-use Suite runtime tickets.
# An NPI/status ticket cannot authorize driver installation or another action.
$taC9GuardTicket = Get-TaC9GuardArgument -Values @($args) -Name 'premium-ticket-file'
$taC9GuardAction = ([string](Get-TaC9GuardArgument -Values @($args) -Name 'premium-action')).Trim().ToLowerInvariant()
$taC9GuardApp = switch ($taC9GuardAction) {
    'npi' { 'gpu_npi_free' }
    'query-state' { 'gpu_state_free' }
    default { 'gpu_debloat' }
}
if (-not (Test-TaC9StableLauncherAuthorization -AppId $taC9GuardApp -TicketPath $taC9GuardTicket)) {
    if ([string]::IsNullOrWhiteSpace($taC9GuardAction)) {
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
$NpiBundledProfile = Join-Path $ScriptRoot "Included Files\NVIDIA Profile Inspector\617.42.txt"
$NpiProfile = if ((Get-TaC9GuardArgument -Values @($args) -Name 'premium-action').Trim() -in @('npi','auto-select')) {
    $NpiBundledProfile
} else { Initialize-TaC9GpuNpiProfile -BundledProfile $NpiBundledProfile }
$NpiDesktopFolder = Join-Path $TaC9DesktopRoot "NVIDIA Profile Inspector"
$NpiDesktopExe = Join-Path $NpiDesktopFolder "nvidiaProfileInspector.exe"
$NpiDesktopProfile = Join-Path $NpiDesktopFolder "617.42.txt"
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
            return "ONE-CLICK NVIDIA PROFILE APPLY:`r`n`r`nClick Step 11 once. TaC9 automatically imports the approved 617.42.txt full-driver profile through NVAPI, saves the NVIDIA driver profile database, and confirms success.`r`n`r`nNo NPI window, file picker, Import menu, or Apply Changes click is required."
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
        $profileSource = Join-Path $bundledNpiFolder '617.42.txt'
        if (-not (Test-Path -LiteralPath $profileSource -PathType Leaf)) { throw 'The bundled 617.42.txt NVIDIA profile is missing.' }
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
        $desktopExe = Join-Path $desktopRoot 'nvidiaProfileInspector.exe'
        $desktopVersion = Get-TaC9NpiExecutableVersion $desktopExe
        $desktopHash = (Get-FileHash -LiteralPath $desktopExe -Algorithm SHA256 -ErrorAction Stop).Hash
        if ($desktopVersion -ne $srcVersion -or $desktopHash -ne $srcHash) { throw 'NVIDIA Profile Inspector copy verification failed.' }
        $profileDestination = Join-Path $desktopRoot '617.42.txt'
        $existingHash = if (Test-Path -LiteralPath $profileDestination -PathType Leaf) {
            (Get-FileHash -LiteralPath $profileDestination -Algorithm SHA256 -ErrorAction Stop).Hash
        }
        if ($existingHash -ne $profileHash) {
            # This release reuses an older filename. Preserve a custom same-name
            # export atomically, and retire only the known original Suite bytes.
            $suffix = [guid]::NewGuid().ToString('N')
            $temporary = Join-Path $desktopRoot ("617.42-$suffix.tmp")
            try {
                [IO.File]::Copy($profileSource, $temporary)
                if ((Get-FileHash -LiteralPath $temporary -ErrorAction Stop).Hash -ne $profileHash) { throw 'NVIDIA profile staging failed.' }
                if ($existingHash) {
                    $preserved = Join-Path $desktopRoot ("617.42 - previous $suffix.txt")
                    [IO.File]::Replace($temporary, $profileDestination, $preserved)
                    if ((Get-FileHash -LiteralPath $preserved -ErrorAction Stop).Hash -eq '58B8859112FBA87B5923133B19F9A707D3C0E5C3649CA0387662D76BADF97D97') {
                        Remove-Item -LiteralPath $preserved -Force -ErrorAction Stop
                    }
                } else {
                    [IO.File]::Move($temporary, $profileDestination)
                }
            } finally {
                if ([IO.File]::Exists($temporary)) { [IO.File]::Delete($temporary) }
            }
        }
        if ((Get-FileHash -LiteralPath $profileDestination -Algorithm SHA256 -ErrorAction Stop).Hash -ne $profileHash) { throw 'NVIDIA profile copy verification failed.' }
        # Retire only byte-identical Suite exports after the replacement verifies.
        # Other user exports, including modified files with these names, stay intact.
        $retiredProfiles = @{
            '621.24.txt' = '865DA97C8EF232D6424CC69BA166F75D0BF0D047ACB6EC37A2D8B2674365434E'
            '621.14.txt' = '6C36D24C7395F6BE12AB37F4DB103CE2540189625F68E9264A939175CB2CBE9D'
            '620.21.txt' = '0A4D1558A5EDC7736D895AFC902BD666CBBD36617CCB139FB6D7F122C12CE8C8'
            '617.21.txt' = 'F1AE0B7B1DAF8744AA3E8A37B304B43A6DEB9F80F5533310FB7E6782A3F5E0FC'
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
        @('TaC9 NVIDIA Profile Inspector', '', 'Suite profile: 617.42.txt', ('SHA-256: ' + $profileHash), '', 'Use Apply NVIDIA Profile Inspector in GPU Studio to apply this profile.', 'Opening Inspector by itself lets you review or edit the saved driver settings.') | Set-Content -LiteralPath (Join-Path $desktopRoot 'READ_ME_IMPORT_PROFILE.txt') -Encoding UTF8
        return [pscustomobject]@{Success=$true;Message='Copied and verified NVIDIA Profile Inspector and 617.42.txt.';Folder=$desktopRoot;Exe=$desktopExe;Profile=$profileDestination;Source=$srcInfo.Source;Version=$desktopVersion;Sha256=$desktopHash}
    } catch {
        return [pscustomobject]@{Success=$false;Message=$_.Exception.Message;Folder=$NpiDesktopFolder;Exe=$null;Profile=$NpiBundledProfile;Source='Error';Version=$null;Sha256=$null}
    }
}


# Shared NVIDIA text importer. Staging installs this function into the GPU engine.
# Loading this source only declares a function; it does not apply settings.

function Invoke-TaC9NvidiaTextProfileImport {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory=$true)][string]$NpiExecutable,
        [Parameter(Mandatory=$true)][string]$ProfilePath,
        [switch]$ProfileOnly
    )
    Assert-TaC9GpuProfileMutationReady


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
    # Standalone Apply must import the exact approved export, with no hardware
    # selector rewrite or additional setting mutation. Driver workflows keep
    # their established portable import unless this explicit switch is set.
    $portableProfiles = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    $portableText = $null
    if (-not $ProfileOnly) {
        # The full export may contain the exporting PC's OpenGL GPU identity.
        # Keep the approved file intact and omit that hardware-specific selector
        # from the import. The shared finalizer selects this PC's physical GPU;
        # if it cannot, the driver default must remain usable.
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
        "ONE-CLICK NVIDIA PROFILE APPLY:`r`n`r`n1. Step 11 prepares the current NVIDIA Profile Inspector package and the approved 617.42.txt TaC9 profile.`r`n2. It imports and saves the full profile automatically through NVAPI.`r`n3. The NVIDIA driver supplies the valid physical-GPU choices, and TaC9 selects the installed GPU for OpenGL.`r`n4. NVIDIA Control Panel is set to Use the advanced 3D image settings.`r`n5. No file picker, Import menu, or manual Apply Changes click is required."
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
            $status.Text = "STEP 11 COMPLETE:`r`n`r`nThe approved TaC9 NVIDIA profile was imported and saved automatically.`r`n`r`n$openGlDescription`r`nProfile: 617.42.txt`r`nSHA256: $profileHash`r`nNVIDIA Profile Inspector engine: $($result.NpiVersion)`r`n`r`nContinue to Step 12 - NVIDIA CP."
        } catch {}
        Show-Info "TaC9 NVIDIA Profile Applied" "The approved 617.42.txt NVIDIA profile was imported and saved automatically.`n`n$openGlDescription`n`nContinue to Step 12 - NVIDIA CP."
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
    $bundled = Get-Item -LiteralPath (Join-Path $bundledFolder '617.42.txt') -ErrorAction Stop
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
            public string MonitorPrefix;
            public string MonitorSuffix;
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
                string key, prefix, suffix;
                if (string.IsNullOrWhiteSpace(sources[i]) || !TryScalingDatabaseIdentity(monitorPaths[i], edidHex[i], out prefix, out suffix))
                {
                    _scalingTargetWarnings.Add((sources[i] ?? "Display") + ": monitor identity could not be matched safely; scaling override was preserved.");
                    if (!string.IsNullOrWhiteSpace(sources[i])) _unresolvedScalingSources.Add(sources[i]);
                    continue;
                }
                // A text serial descriptor is optional in EDID. Match the
                // driver's existing record below rather than inventing one.
                TryScalingDatabaseKey(monitorPaths[i], edidHex[i], out key);
                string identity = key ?? (prefix + "|" + suffix);
                bool enable = !custom.Contains(sources[i]) && !custom.Contains("*");
                ScalingTarget existing;
                if (identities.TryGetValue(identity, out existing))
                {
                    ambiguous.Add(identity);
                    _unresolvedScalingSources.Add(sources[i]);
                    _unresolvedScalingSources.Add(existing.DeviceName);
                    _scalingTargetWarnings.Add(sources[i] + ": more than one active monitor shares a scaling database identity; scaling override was preserved.");
                    continue;
                }
                identities.Add(identity, new ScalingTarget { DeviceName = sources[i], RegistryKey = key, MonitorPrefix = prefix, MonitorSuffix = suffix, OverrideEnabled = enable });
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

        public static bool TryScalingDatabaseIdentity(string monitorPath, string edidHex, out string prefix, out string suffix)
        {
            prefix = suffix = null;
            if (String.IsNullOrWhiteSpace(monitorPath) || String.IsNullOrWhiteSpace(edidHex) || edidHex.Length < 256 || edidHex.Length % 2 != 0) return false;
            byte[] edid = new byte[128];
            for (int i=0;i<128;i++)
                if (!Byte.TryParse(edidHex.Substring(i*2,2), System.Globalization.NumberStyles.AllowHexSpecifier, System.Globalization.CultureInfo.InvariantCulture, out edid[i])) return false;
            byte[] header = new byte[] {0,255,255,255,255,255,255,0};
            int sum=0;
            for (int i=0;i<128;i++) sum+=edid[i];
            for (int i=0;i<header.Length;i++) if(edid[i]!=header[i]) return false;
            if ((sum&255)!=0 || edid[18]!=1) return false;
            int serialDescriptors=0;
            for(int offset=54;offset<=108;offset+=18)
            {
                if(edid[offset]!=0||edid[offset+1]!=0||edid[offset+2]!=0||edid[offset+3]!=255||edid[offset+4]!=0) continue;
                if(++serialDescriptors>1) return false;
                string serial=Encoding.ASCII.GetString(edid,offset+5,13).Trim(' ','\r','\n','\0');
                foreach(char value in serial) if(value<32||value>126||value=='\\'||value=='/'||value=='?') return false;
            }
            int manufacturer=edid[8]<<8|edid[9];
            int a=(manufacturer>>10)&31,b=(manufacturer>>5)&31,c=manufacturer&31;
            if(a<1||a>26||b<1||b>26||c<1||c>26) return false;
            string pnp=new string(new char[]{(char)(64+a),(char)(64+b),(char)(64+c)})+(edid[10]|edid[11]<<8).ToString("X4");
            if(monitorPath.Replace('\\','#').IndexOf("#"+pnp+"#",StringComparison.OrdinalIgnoreCase)<0) return false;
            prefix=pnp;
            suffix="_"+edid[16].ToString("X2")+"_"+(1990+edid[17]).ToString("X4")+"_"+edid[127].ToString("X2");
            return true;
        }

        private static string FindExistingScalingKey(ScalingTarget target, IDictionary<string,byte[]> values)
        {
            if(values==null) return null;
            if(target.RegistryKey!=null) return values.ContainsKey(target.RegistryKey) ? target.RegistryKey : null;
            // An alternative serial representation must still match the monitor
            // model, manufacture date and EDID checksum, and be unambiguous.
            string match=null;
            foreach(string name in values.Keys)
            {
                if(name==null || name.IndexOfAny(new char[]{'\\','/'})>=0 || !name.StartsWith(target.MonitorPrefix,StringComparison.OrdinalIgnoreCase) || !name.EndsWith(target.MonitorSuffix,StringComparison.OrdinalIgnoreCase)) continue;
                if(match!=null) return null;
                match=name;
            }
            return match;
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
                foreach (string name in root.GetSubKeyNames())
                {
                    using (RegistryKey display = root.OpenSubKey(name, false))
                    {
                        if (display != null) values[name] = display.GetValue("ScalingConfig", null) as byte[];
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
            Dictionary<string,int> matchedCounts = new Dictionary<string,int>(StringComparer.OrdinalIgnoreCase);
            foreach(ScalingTarget monitor in _scalingTargets)
            {
                string matched=FindExistingScalingKey(monitor,values);
                if(matched!=null) {if(!matchedCounts.ContainsKey(matched))matchedCounts[matched]=0;matchedCounts[matched]++;}
            }
            foreach (ScalingTarget monitor in _scalingTargets)
            {
                byte[] before;
                byte[] target;
                string matched=FindExistingScalingKey(monitor,values);
                if (matched == null || matchedCounts[matched]!=1 || !values.TryGetValue(matched, out before) || before == null)
                {
                    warnings.Add(monitor.DeviceName + ": no unique matching NVIDIA scaling record was found; scaling override was preserved.");
                    continue;
                }
                if (!TryBuildScalingOverride(before, monitor.OverrideEnabled, out target))
                {
                    warnings.Add(monitor.DeviceName + ": unsupported NVIDIA ScalingConfig format or checksum was preserved.");
                    continue;
                }
                records.Add(new NvidiaScalingOverrideRecord
                {
                    RegistryPath = ScalingDatabasePath + "\\" + matched,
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

        public static void ApplyFinalScalingOverride(NvidiaTuneResult result, bool dryRun)
        {
            if(result==null) return;
            try
            {
                List<NvidiaScalingOverrideRecord> records=EnableScalingOverride(dryRun,result.Warnings);
                result.ScalingOverrides.Clear();
                result.ScalingOverrides.AddRange(records);
                foreach(NvidiaDisplayResult display in result.Displays)
                {
                    if(!ScalingOverrideComplete(display.DeviceName,records,dryRun))
                    {
                        display.Warnings.Add("Scaling override was not verified for every monitor on this output; unmatched settings were preserved.");
                        continue;
                    }
                    bool custom=NvidiaDisplayTuner.DesiredScalingMode(display.DeviceName)==1;
                    display.Applied.Add(dryRun
                        ? (custom ? "Would leave Override the scaling mode set by games and programs unchecked for the custom resolution." : "Would enable Override the scaling mode set by games and programs.")
                        : (custom ? "Scaling override is off in the NVIDIA display database for the custom resolution. Restart Windows to load the persisted setting." : "Scaling override saved and read back from the NVIDIA display database. Restart Windows to load the persisted setting."));
                }
            }
            catch(Exception ex) {result.Warnings.Add("Scaling override: "+ex.Message);}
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

        public sealed class RecoveryDisplayState
        {
            public string DeviceName;
            public string MonitorInterface;
            public uint DisplayId;
            public uint NvidiaLuid;
            public uint SourceGroup;
            public byte[] WindowsMode;
            public byte[] OutputColor;
            public byte[] SourceMode;
            public byte[] TargetMode;
            public int DigitalVibrance;
            public int Hue;
            public int[] GammaRegistry;
            public int OutputMode;
        }

        [UnmanagedFunctionPointer(CallingConvention.Cdecl)]
        private delegate int RecoveryGetOutputMode(uint displayId, out int mode);

        private static byte[] RecoveryStructBytes(object value)
        {
            int size = Marshal.SizeOf(value);
            IntPtr memory = AllocateZero(size);
            try {
                Marshal.StructureToPtr(value, memory, false);
                byte[] data = new byte[size];
                Marshal.Copy(memory, data, 0, size);
                return data;
            } finally { Marshal.FreeHGlobal(memory); }
        }

        public static RecoveryDisplayState[] CaptureRecoveryState()
        {
            InitializeNvApi();
            NvidiaTuneResult result = new NvidiaTuneResult();
            List<DisplayContext> displays = EnumerateNvidiaDisplays(result);
            if (displays.Count == 0) throw new InvalidOperationException("No active NVIDIA displays were found.");
            Dictionary<uint, RecoveryDisplayState> saved = new Dictionary<uint, RecoveryDisplayState>();
            RecoveryGetOutputMode getOutputMode = Load<RecoveryGetOutputMode>(0x81fed88d, false);
            foreach (DisplayContext display in displays) {
                if (!display.HasColorBefore || !display.HasDvcBefore || !display.HasHueBefore)
                    throw new InvalidOperationException("A required NVIDIA display setting could not be read.");
                DisplayDevice monitor = new DisplayDevice();
                monitor.cb = Marshal.SizeOf(typeof(DisplayDevice));
                if (!EnumDisplayDevices(display.Result.DeviceName, 0, ref monitor, 1) || String.IsNullOrEmpty(monitor.DeviceID))
                    throw new InvalidOperationException("The physical monitor identity could not be read.");
                RecoveryDisplayState state = new RecoveryDisplayState();
                state.DeviceName = display.Result.DeviceName;
                state.MonitorInterface = monitor.DeviceID;
                state.DisplayId = display.Result.DisplayId;
                state.NvidiaLuid = display.Luid;
                state.WindowsMode = RecoveryStructBytes(display.CurrentMode);
                state.OutputColor = RecoveryStructBytes(display.ColorBefore);
                state.DigitalVibrance = display.DvcBefore.CurrentLevel;
                state.Hue = display.HueBefore.CurrentAngle;
                state.GammaRegistry = display.GammaRegistryBefore;
                state.OutputMode = -1;
                int outputMode;
                if (getOutputMode != null && getOutputMode(state.DisplayId, out outputMode) == NvApiOk) state.OutputMode = outputMode;
                saved.Add(state.DisplayId, state);
            }
            using (DisplayConfigBuffer buffer = GetDisplayConfig()) {
                if (buffer == null) throw new InvalidOperationException("NVIDIA display topology could not be read.");
                for (int i = 0; i < buffer.Count; i++) {
                    PathInfoV2 path = (PathInfoV2)Marshal.PtrToStructure(Add(buffer.Paths, i * 48), typeof(PathInfoV2));
                    for (int j = 0; j < path.TargetInfoCount; j++) {
                        PathTargetInfoV2 target = (PathTargetInfoV2)Marshal.PtrToStructure(Add(path.TargetInfo, j * 24), typeof(PathTargetInfoV2));
                        RecoveryDisplayState state;
                        if (!saved.TryGetValue(target.DisplayId, out state)) throw new InvalidOperationException("An active NVIDIA target has no monitor identity.");
                        if (path.SourceModeInfo == IntPtr.Zero || target.Details == IntPtr.Zero) throw new InvalidOperationException("Incomplete NVIDIA display topology.");
                        if (state.TargetMode != null) throw new InvalidOperationException("Duplicate NVIDIA display target.");
                        state.SourceGroup = path.SourceId;
                        state.SourceMode = new byte[32];
                        state.TargetMode = new byte[128];
                        Marshal.Copy(path.SourceModeInfo, state.SourceMode, 0, 32);
                        Marshal.Copy(target.Details, state.TargetMode, 0, 128);
                    }
                }
            }
            foreach (RecoveryDisplayState state in saved.Values)
                if (state.TargetMode == null) throw new InvalidOperationException("A monitor has no saved NVIDIA mode.");
            RecoveryDisplayState[] output = new RecoveryDisplayState[saved.Count];
            saved.Values.CopyTo(output, 0);
            return output;
        }

        public static void ValidateRecoveryState(RecoveryDisplayState[] states)
        {
            ConfigureRecoveryState(states, false);
        }

        public static void RestoreRecoveryState(RecoveryDisplayState[] states)
        {
            ConfigureRecoveryState(states, true);
        }

        private static T RecoveryReadStruct<T>(byte[] bytes) where T : struct
        {
            if (bytes == null || bytes.Length != Marshal.SizeOf(typeof(T))) throw new InvalidOperationException("Invalid saved display structure size.");
            IntPtr memory = AllocateZero(bytes.Length);
            try {
                Marshal.Copy(bytes, 0, memory, bytes.Length);
                return (T)Marshal.PtrToStructure(memory, typeof(T));
            } finally { Marshal.FreeHGlobal(memory); }
        }

        private static void ConfigureRecoveryState(RecoveryDisplayState[] states, bool apply)
        {
            RecoveryDisplayState[] current = CaptureRecoveryState();
            if (states == null || states.Length != current.Length) throw new InvalidOperationException("The connected monitor count changed.");
            Dictionary<uint, RecoveryDisplayState> byId = new Dictionary<uint, RecoveryDisplayState>();
            Dictionary<uint, uint> groupMap = new Dictionary<uint, uint>();
            HashSet<uint> usedGroups = new HashSet<uint>();
            foreach (RecoveryDisplayState state in states) {
                if (state == null || state.WindowsMode == null || state.WindowsMode.Length != 220 || state.OutputColor == null || state.OutputColor.Length != 24 || state.SourceMode == null || state.SourceMode.Length != 32 || state.TargetMode == null || state.TargetMode.Length != 128)
                    throw new InvalidOperationException("The saved display record is incomplete.");
                if (BitConverter.ToUInt32(state.TargetMode, 0) != AdvancedTargetVersion1 || BitConverter.ToUInt32(state.OutputColor, 0) != ColorVersion5)
                    throw new InvalidOperationException("The saved display record uses an unsupported version.");
                if (state.GammaRegistry == null || state.GammaRegistry.Length != 10 || Array.Exists(state.GammaRegistry, value => value < 0))
                    throw new InvalidOperationException("The original desktop gamma settings are unavailable.");
                if (state.GammaRegistry[9] != 1) throw new InvalidOperationException("Default or externally managed gamma requires additional recovery support.");
                for (int channel = 0; channel < 3; channel++)
                    if (state.GammaRegistry[channel] > 200 || state.GammaRegistry[channel + 3] >= 200 || state.GammaRegistry[channel + 6] < 1 || state.GammaRegistry[channel + 6] > 1000)
                        throw new InvalidOperationException("Saved desktop gamma values are outside the supported range.");
                if (state.Hue < 0 || state.Hue > 359) throw new InvalidOperationException("Saved hue is outside the supported range.");
                if (state.OutputMode != 0) throw new InvalidOperationException("HDR or an unknown output mode requires additional recovery support.");
                RecoveryDisplayState match = null;
                foreach (RecoveryDisplayState candidate in current) {
                    if (!String.Equals(candidate.MonitorInterface, state.MonitorInterface, StringComparison.OrdinalIgnoreCase)) continue;
                    if (match != null) throw new InvalidOperationException("Monitor identity is ambiguous.");
                    match = candidate;
                }
                if (match == null || byId.ContainsKey(match.DisplayId)) throw new InvalidOperationException("An original monitor is missing or duplicated.");
                uint existingGroup;
                if (groupMap.TryGetValue(state.SourceGroup, out existingGroup)) {
                    if (existingGroup != match.SourceGroup) throw new InvalidOperationException("Monitor clone grouping changed.");
                } else {
                    if (!usedGroups.Add(match.SourceGroup)) throw new InvalidOperationException("Monitor clone grouping changed.");
                    groupMap.Add(state.SourceGroup, match.SourceGroup);
                }
                byId.Add(match.DisplayId, state);
                ColorData color = RecoveryReadStruct<ColorData>(state.OutputColor);
                color.Command = 3;
                if (_colorControl(match.DisplayId, ref color) != NvApiOk) throw new InvalidOperationException("The saved output color failed NVIDIA validation.");
            }
            if (_setDisplayConfig == null) throw new InvalidOperationException("NVIDIA display restoration is unavailable.");
            using (DisplayConfigBuffer buffer = GetDisplayConfig()) {
                for (int i = 0; i < buffer.Count; i++) {
                    PathInfoV2 path = (PathInfoV2)Marshal.PtrToStructure(Add(buffer.Paths, i * 48), typeof(PathInfoV2));
                    byte[] groupSource = null;
                    for (int j = 0; j < path.TargetInfoCount; j++) {
                        PathTargetInfoV2 target = (PathTargetInfoV2)Marshal.PtrToStructure(Add(path.TargetInfo, j * 24), typeof(PathTargetInfoV2));
                        RecoveryDisplayState state;
                        if (!byId.TryGetValue(target.DisplayId, out state)) throw new InvalidOperationException("Unexpected display target.");
                        if (groupSource != null && Convert.ToBase64String(groupSource) != Convert.ToBase64String(state.SourceMode)) throw new InvalidOperationException("Cloned monitors have inconsistent source modes.");
                        groupSource = state.SourceMode;
                        Marshal.Copy(state.SourceMode, 0, path.SourceModeInfo, 32);
                        Marshal.Copy(state.TargetMode, 0, target.Details, 128);
                    }
                }
                // NVIDIA validates only. This flag does not apply or persist it.
                int status = _setDisplayConfig(buffer.Count, buffer.Paths, DisplayConfigValidateOnly);
                if (status != NvApiOk) throw new InvalidOperationException("The saved monitor configuration failed NVIDIA validation: " + status);
                if (apply) {
                    status = _setDisplayConfig(buffer.Count, buffer.Paths, DisplayConfigSaveToPersistence | DisplayConfigDriverReloadAllowed);
                    if (status != NvApiOk) throw new InvalidOperationException("The saved monitor configuration could not be applied: " + status);
                }
            }
            if (!apply) return;
            NvidiaTuneResult afterMode = new NvidiaTuneResult();
            foreach (DisplayContext display in EnumerateNvidiaDisplays(afterMode)) {
                RecoveryDisplayState state;
                if (!byId.TryGetValue(display.Result.DisplayId, out state)) throw new InvalidOperationException("Display identity changed during restoration.");
                ColorData color = RecoveryReadStruct<ColorData>(state.OutputColor);
                color.Command = 2;
                if (_colorControl(display.Result.DisplayId, ref color) != NvApiOk) throw new InvalidOperationException("Output color restoration failed.");
                DvcInfo vibrance = display.DvcBefore;
                if (!display.HasDvcBefore || state.DigitalVibrance < vibrance.MinimumLevel || state.DigitalVibrance > vibrance.MaximumLevel) throw new InvalidOperationException("Saved vibrance is outside the monitor's supported range.");
                vibrance.CurrentLevel = state.DigitalVibrance;
                if (_setDvc(display.DisplayHandle, 0, ref vibrance) != NvApiOk) throw new InvalidOperationException("Digital vibrance restoration failed.");
                if (_setHue(display.DisplayHandle, 0, state.Hue) != NvApiOk) throw new InvalidOperationException("Hue restoration failed.");
                GammaCorrection gamma = new GammaCorrection();
                gamma.Version = GammaVersion1; gamma.Unknown = 1; gamma.Ramp = new float[3072];
                for (int point = 0; point < 1024; point++)
                    for (int channel = 0; channel < 3; channel++)
                        gamma.Ramp[point * 3 + channel] = CalculateGammaPoint(point, state.GammaRegistry[channel], state.GammaRegistry[channel + 3], state.GammaRegistry[channel + 6]);
                if (_setGamma(display.Result.DisplayId, ref gamma) != NvApiOk) throw new InvalidOperationException("Desktop gamma restoration failed.");
                string keyPath = "Software\\NVIDIA Corporation\\Global\\NVTweak\\Devices\\" + display.Luid + "-0\\Color";
                using (RegistryKey key = Registry.CurrentUser.CreateSubKey(keyPath)) {
                    if (key == null) throw new InvalidOperationException("Desktop color registry could not be opened.");
                    for (int index = 0; index < 9; index++) key.SetValue((3538946 + index).ToString(), state.GammaRegistry[index], RegistryValueKind.DWord);
                    key.SetValue("NvCplGammaSet", state.GammaRegistry[9], RegistryValueKind.DWord);
                }
            }
        }

        // Capture never calls Apply, any display setter, or Control Panel UI.
        public static NvidiaTuneResult Capture(string backupRoot)
        {
            InitializeNvApi();
            NvidiaTuneResult result = new NvidiaTuneResult();
            result.DryRun = true;
            List<DisplayContext> displays = EnumerateNvidiaDisplays(result);
            if (displays.Count == 0) throw new InvalidOperationException("No NVIDIA monitor state could be captured.");
            Dictionary<uint, int> scaling = new Dictionary<uint, int>();
            CaptureScaling(scaling);
            foreach (DisplayContext display in displays)
            {
                if (!display.HasColorBefore || !display.HasDvcBefore || !display.HasHueBefore || !scaling.ContainsKey(display.Result.DisplayId))
                    result.Warnings.Add(display.Result.DeviceName + ": at least one NVIDIA display setting is unavailable.");
                if (display.GammaRegistryBefore == null || display.GammaRegistryBefore.Length != 10 || Array.Exists(display.GammaRegistryBefore, value => value < 0))
                    result.Warnings.Add(display.Result.DeviceName + ": saved desktop gamma settings are unavailable.");
            }
            List<NvidiaScalingOverrideRecord> overrides = NvidiaControlPanelUserSettings.GetScalingOverrideRecords(result.Warnings);
            result.BackupPath = WriteBackup(backupRoot, displays, scaling, ReadPhysxAuto(), overrides);
            result.ScalingOverrides.AddRange(overrides);
            return result;
        }

        // Windows exposes one source name for a clone group. NVIDIA exposes
        // separate targets, each with its own output-color policy.
        public static uint[] GetRelatedDisplayTargets(uint[] sourceIds, uint[] pathIds)
        {
            bool related = false;
            foreach (uint id in pathIds) if (Array.IndexOf(sourceIds, id) >= 0) related = true;
            if (!related) return new uint[0];
            HashSet<uint> unique = new HashSet<uint>();
            foreach (uint id in pathIds) if (id != 0) unique.Add(id);
            uint[] result = new uint[unique.Count];
            unique.CopyTo(result);
            return result;
        }

        private static void TryExpandClonedDisplayTargets(List<DisplayContext> displays, NvidiaTuneResult result)
        {
            try { ExpandClonedDisplayTargets(displays, result); }
            catch (Exception exception)
            {
                result.Warnings.Add("Additional NVIDIA display targets could not be checked. Settings will still be applied to the mapped outputs; not every connected output can be verified. " + exception.Message);
            }
        }

        private static void ExpandClonedDisplayTargets(List<DisplayContext> displays, NvidiaTuneResult result)
        {
            Dictionary<uint, DisplayContext> known = new Dictionary<uint, DisplayContext>();
            foreach (DisplayContext display in displays) known[display.Result.DisplayId] = display;
            using (DisplayConfigBuffer buffer = GetDisplayConfig()) {
                if (buffer == null) throw new InvalidOperationException("NVIDIA target mapping is unavailable.");
                for (int i = 0; i < buffer.Count; i++) {
                    PathInfoV2 path = (PathInfoV2)Marshal.PtrToStructure(Add(buffer.Paths, i * 48), typeof(PathInfoV2));
                    uint[] ids = new uint[path.TargetInfoCount];
                    DisplayContext source = null;
                    for (int j = 0; j < ids.Length; j++) {
                        PathTargetInfoV2 target = (PathTargetInfoV2)Marshal.PtrToStructure(Add(path.TargetInfo, j * 24), typeof(PathTargetInfoV2));
                        ids[j] = target.DisplayId;
                        DisplayContext candidate;
                        if (known.TryGetValue(ids[j], out candidate)) source = candidate;
                    }
                    if (source == null) continue;
                    foreach (uint id in GetRelatedDisplayTargets(new uint[] { source.Result.DisplayId }, ids)) {
                        if (known.ContainsKey(id)) continue;
                        NvidiaDisplayResult item = new NvidiaDisplayResult();
                        item.DeviceName = source.Result.DeviceName;
                        item.DisplayId = id;
                        item.Width = source.Result.Width; item.Height = source.Result.Height;
                        item.RefreshBefore = source.Result.RefreshBefore;
                        item.RefreshTarget = source.Result.RefreshTarget;
                        item.RefreshAfter = source.Result.RefreshAfter;
                        item.ScalingBefore = -1; item.ScalingAfter = -1;
                        item.DigitalVibranceBefore = -1; item.DigitalVibranceAfter = -1;
                        item.HueBefore = -1; item.HueAfter = -1;
                        DisplayContext clone = new DisplayContext();
                        clone.Result = item; clone.CurrentMode = source.CurrentMode; clone.TargetMode = source.TargetMode;
                        if (_getDisplayHandle != null) _getDisplayHandle(id, out clone.DisplayHandle);
                        try { CaptureColorState(clone); }
                        catch (Exception exception) { item.Warnings.Add("Reading existing display color: " + exception.Message); }
                        known.Add(id, clone); displays.Add(clone); result.Displays.Add(item);
                    }
                }
            }
        }

        public static bool IsRequestedOutputColor(int status, int format, int range, int policy, int bits, int expectedBits)
        {
            return status == 0 && format == 0 && range == 0 && policy == 0 && bits == expectedBits;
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

function Set-TaC9NvidiaAdvanced3DPreviewMode {
    [CmdletBinding()]
    param([switch]$DryRun)

    $mode = 'Use the advanced 3D image settings'
    if ($DryRun.IsPresent) {
        return [pscustomobject]@{ Success=$true; Verified=$false; DryRun=$true; Skipped=$false; Warning=''; Mode=$mode; ApplyResult=$null; VerifyResult=$null }
    }
    # A direct helper call must obey the same current-run hardware guard as
    # profile import. Do not downgrade a failed mutation boundary to a note.
    Assert-TaC9GpuProfileMutationReady
    $applyResult=$null; $verifyResult=$null
    try {
        $applyResult = Initialize-TaC9AutoControlPanelBackground -Advanced3DMode
        foreach ($field in @('Completed','Closed','Advanced3DModeVerified')) {
            if (-not $applyResult -or -not $applyResult.PSObject.Properties[$field] -or $applyResult.$field -ne $true) {
                throw ('The NVIDIA Control Panel apply session did not confirm '+$field+'.')
            }
        }
        # Reopen after the owned apply window is closed. Merely reading the
        # selected radio in its unsaved session cannot prove persistence.
        $verifyResult = Initialize-TaC9AutoControlPanelBackground -Advanced3DMode -VerifyOnly
        foreach ($field in @('Completed','Closed','Advanced3DModeVerified')) {
            if (-not $verifyResult -or -not $verifyResult.PSObject.Properties[$field] -or $verifyResult.$field -ne $true) {
                throw ('A fresh NVIDIA Control Panel session did not confirm '+$field+'.')
            }
        }
        if (Get-Command Write-TaC9AutoLog -ErrorAction SilentlyContinue) {
            Write-TaC9AutoLog ('NVIDIA Control Panel: '+$mode+' was saved and verified after reopening Control Panel.')
        }
        return [pscustomobject]@{ Success=$true; Verified=$true; DryRun=$false; Skipped=$false; Warning=''; Mode=$mode; ApplyResult=$applyResult; VerifyResult=$verifyResult }
    } catch {
        $failure=$_
        $diagnostics=New-Object 'Collections.Generic.List[string]'
        $diagnostics.Add([string]$failure.Exception.Message)
        $exception=$failure.Exception
        for ($depth=0; $exception -and $depth -lt 8; $depth++) {
            $detail=[string]$exception.Data['TaC9GpuBackgroundUiDiagnostics']
            if ($detail) { $diagnostics.Add($detail) }
            $exception=$exception.InnerException
        }
        foreach ($result in @($applyResult,$verifyResult)) {
            if ($result -and $result.PSObject.Properties['Diagnostics'] -and [string]$result.Diagnostics) { $diagnostics.Add([string]$result.Diagnostics) }
        }
        try {
            if (Get-Command Write-TaC9AutoLog -ErrorAction SilentlyContinue) {
                Write-TaC9AutoLog ('ADVANCED 3D PREVIEW DETAIL: '+(($diagnostics | Select-Object -Unique) -join ' '))
            }
        } catch {}
        $warning='NVIDIA Control Panel could not confirm "Use the advanced 3D image settings". Open Adjust image settings with preview, select that option, and click Apply. The remaining NVIDIA profile settings continue.'
        return [pscustomobject]@{ Success=$false; Verified=$false; DryRun=$false; Skipped=$true; Warning=$warning; Mode=$mode; ApplyResult=$applyResult; VerifyResult=$verifyResult }
    }
}

function Set-TaC9NvidiaProfileControlPanelSettings {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory=$true)][string]$NpiExecutable,
        [switch]$DryRun
    )
    if (-not $DryRun.IsPresent) { Assert-TaC9GpuProfileMutationReady }

    # Stage-V3-Gpu injects the existing current-run mutation guard here.
    if (-not $DryRun.IsPresent) { Stop-TaC9NvidiaControlPanelForSettings }
    $advanced = Set-TaC9NvidiaAdvanced3DPreviewMode -DryRun:$DryRun.IsPresent
    # These verified native settings intentionally follow the last Control
    # Panel close, so a cached UI session cannot overwrite them afterward.
    $openGl = Set-TaC9NvidiaOpenGlRenderingGpu -NpiExecutable $NpiExecutable -DryRun:$DryRun.IsPresent
    $preferredRefreshRate = Set-TaC9NvidiaPreferredRefreshRate -NpiExecutable $NpiExecutable -DryRun:$DryRun.IsPresent
    $warnings=@(
        if ($advanced.Skipped -and [string]$advanced.Warning) { [string]$advanced.Warning }
        if ($openGl.Skipped -and [string]$openGl.Warning) { [string]$openGl.Warning }
    )
    return [pscustomobject]@{
        Success = [bool]$openGl.Success
        Skipped = [bool]($advanced.Skipped -or $openGl.Skipped)
        Warning = ($warnings -join ' ')
        DryRun = $DryRun.IsPresent
        OpenGlSelectionSkipped = [bool]$openGl.Skipped
        OpenGlGpuName = $openGl.GpuName
        OpenGlDriverValue = $openGl.DriverValue
        OpenGlCandidateCount = $openGl.CandidateCount
        PreferredRefreshRate = $preferredRefreshRate
        Advanced3DPreview = $advanced
    }
}


function Get-TaC9NvidiaDisplayBackupRoot {
    $root = Join-Path (Get-TaC9AutoDataRoot) 'Backups\NVIDIA Display Settings'
    if (-not (Test-Path -LiteralPath $root -PathType Container)) {
        New-Item -ItemType Directory -Path $root -Force | Out-Null
    }
    return $root
}

# A display-mode snapshot belongs only to this running installation. It is not
# a rollback checkpoint and is never written into the previous-driver record.
function Initialize-TaC9InstallDisplayModes {
    if ('TaC9.Gpu.InstallDisplayModes' -as [type]) { return }
    $source = @'
using System;
using System.Collections.Generic;
using System.IO;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using Microsoft.Win32;

namespace TaC9.Gpu
{
    // One installation's display choices live in memory only. They are not a
    // recovery checkpoint or a capture of unrelated NVIDIA settings.
    public static class InstallDisplayModes
    {
        public sealed class Mode
        {
            public uint Width, Height, Bits, Orientation, DisplayFlags, Frequency;
            public int PositionX,PositionY;
            public byte[] NativeBytes;
        }
        public sealed class Target
        {
            public string MonitorPath, EdidHash;
            public byte[] Edid;
            public uint DisplayId, PreferredWidth, PreferredHeight, SignalWidth, SignalHeight;
            public uint RefreshNumerator, RefreshDenominator, HTotal, VTotal;
            public ulong PixelRate;
        }
        public sealed class Source
        {
            public string DeviceName;
            public bool Primary;
            public bool IsNvidia=true;
            public Mode Mode;
            public Target[] Targets;
        }
        public sealed class SavedSource
        {
            public Source Source;
            public bool Protected;
            public bool IsCustom;
            public byte[] CustomTiming;
            // This snapshot belongs to one install. Never repeat a custom save in
            // its second verification pass if registration was not confirmed.
            internal bool CustomCommitAttempted, CustomCommitSucceeded, PositionRecoveryFailed;
        }
        public sealed class Snapshot
        {
            public SavedSource[] Sources = new SavedSource[0];
            public string[] Warnings = new string[0];
        }
        public sealed class SourceOutcome
        {
            public string DeviceName;
            public Target[] Targets;
            public int Width, Height;
            public uint RefreshNumerator, RefreshDenominator;
            public double Hz;
            public bool Restored;
            public bool IsCustom;
            public bool CustomDefinitionVerified, ModeListed;
        }
        public sealed class Outcome
        {
            public string[] Warnings = new string[0], Applied = new string[0], ProtectedSources = new string[0], CustomSources = new string[0];
            public SourceOutcome[] Sources = new SourceOutcome[0];
        }
        public interface IBackend : IDisposable
        {
            Source[] ReadSources();
            byte[][] EnumerateCustomModes(uint displayId);
            bool IsModeListed(string sourceName, Mode mode);
            void WaitForModeChange();
            int TestMode(string sourceName, Mode mode);
            int SetMode(string sourceName, Mode mode);
            int TryCustomMode(uint displayId, byte[] custom);
            int SaveCustomMode(uint displayId);
            int RevertCustomMode(uint displayId);
            int RestorePositions(string[] sourceNames,int[] x,int[] y);
        }
        public static Func<IBackend> BackendFactory = delegate { return new NativeBackend(); };

        static double Rate(Target target)
        {
            return target != null && target.RefreshDenominator != 0
                ? (double)target.RefreshNumerator / target.RefreshDenominator : 0;
        }
        static bool ValidSource(Source source)
        {
            return source != null && !String.IsNullOrEmpty(source.DeviceName) && source.Mode != null
                && source.Mode.Width > 0 && source.Mode.Height > 0 && source.Mode.Width <= 32768
                && source.Mode.Height <= 32768 && source.Mode.Orientation <= 3
                && source.Targets != null && source.Targets.Length > 0;
        }
        static Mode Copy(Mode value)
        {
            return new Mode { Width=value.Width, Height=value.Height, Bits=value.Bits, Orientation=value.Orientation,
                PositionX=value.PositionX,PositionY=value.PositionY,
                DisplayFlags=value.DisplayFlags, Frequency=value.Frequency,
                NativeBytes=value.NativeBytes == null ? null : (byte[])value.NativeBytes.Clone() };
        }
        static Target Copy(Target value)
        {
            return new Target { MonitorPath=value.MonitorPath, EdidHash=value.EdidHash, Edid=value.Edid==null?null:(byte[])value.Edid.Clone(), DisplayId=value.DisplayId,
                PreferredWidth=value.PreferredWidth, PreferredHeight=value.PreferredHeight,
                SignalWidth=value.SignalWidth, SignalHeight=value.SignalHeight,
                RefreshNumerator=value.RefreshNumerator, RefreshDenominator=value.RefreshDenominator,
                HTotal=value.HTotal, VTotal=value.VTotal, PixelRate=value.PixelRate };
        }
        static Source Copy(Source value)
        {
            Target[] targets = new Target[value.Targets.Length];
            for (int i=0;i<targets.Length;i++) targets[i]=Copy(value.Targets[i]);
            return new Source { DeviceName=value.DeviceName, Primary=value.Primary, IsNvidia=value.IsNvidia, Mode=Copy(value.Mode), Targets=targets };
        }
        static bool IsNative(Source source)
        {
            foreach (Target target in source.Targets)
            {
                uint width=target.PreferredWidth, height=target.PreferredHeight;
                if (source.Mode.Orientation == 1 || source.Mode.Orientation == 3) { uint swap=width; width=height; height=swap; }
                if (width == 0 || height == 0 || width != source.Mode.Width || height != source.Mode.Height) return false;
            }
            return true;
        }
        static bool HasKnownCustomSize(Source source)
        {
            foreach(Target target in source.Targets)
            {
                uint width=target.PreferredWidth,height=target.PreferredHeight;
                if(source.Mode.Orientation==1 || source.Mode.Orientation==3){uint swap=width;width=height;height=swap;}
                if(width!=0 && height!=0 && (width!=source.Mode.Width || height!=source.Mode.Height)) return true;
            }
            return false;
        }
        static bool MatchesCustom(byte[] bytes, Source source)
        {
            if (bytes == null || bytes.Length != 144 || BitConverter.ToUInt32(bytes,0) != 0x00010090) return false;
            if (BitConverter.ToUInt32(bytes,4) != source.Mode.Width || BitConverter.ToUInt32(bytes,8) != source.Mode.Height) return false;
            uint depth=BitConverter.ToUInt32(bytes,12);
            if (depth != 0 && depth != source.Mode.Bits) return false;
            Target target=source.Targets[0];
            uint width=BitConverter.ToUInt16(bytes,44), height=BitConverter.ToUInt16(bytes,56);
            uint htotal=BitConverter.ToUInt16(bytes,52), vtotal=BitConverter.ToUInt16(bytes,64);
            if (width == 0 || height == 0 || htotal < width || vtotal < height) return false;
            if (target.SignalWidth != 0 && target.SignalWidth != width) return false;
            if (target.SignalHeight != 0 && target.SignalHeight != height) return false;
            if (target.HTotal != 0 && target.HTotal != htotal) return false;
            if (target.VTotal != 0 && target.VTotal != vtotal) return false;
            ulong pixel=(ulong)BitConverter.ToUInt32(bytes,72)*10000UL;
            if (target.PixelRate != 0 && (pixel == 0 || Math.Abs((double)target.PixelRate-pixel) > 10000)) return false;
            double expected=Rate(target);
            if (expected <= 0) return false; // An integer DEVMODE Hz cannot identify a fractional custom timing.
            double actual=BitConverter.ToUInt32(bytes,84)/1000.0;
            if (actual <= 0) actual=BitConverter.ToUInt16(bytes,80);
            return Math.Abs(expected-actual) <= 0.002;
        }
        public static Snapshot Capture()
        {
            List<SavedSource> saved=new List<SavedSource>();
            List<string> warnings=new List<string>();
            try
            {
                using (IBackend backend=BackendFactory())
                {
                    Source[] sources=backend.ReadSources() ?? new Source[0];
                    foreach (Source source in sources)
                    {
                        if(source!=null && !source.IsNvidia)continue;
                        if (!ValidSource(source)) { warnings.Add("A display mode could not be read before cleanup."); continue; }
                        try
                        {
                            foreach (Target target in source.Targets)
                                if (target == null || (String.IsNullOrEmpty(target.MonitorPath) && String.IsNullOrEmpty(target.EdidHash)))
                                    throw new InvalidOperationException("The physical monitor identity was unavailable.");
                            SavedSource item=new SavedSource { Source=Copy(source), Protected=!IsNative(source),IsCustom=HasKnownCustomSize(source) };
                            List<byte[]> customMatches=new List<byte[]>();
                            bool customRead=true;
                            try
                            {
                                foreach(Target target in source.Targets)
                                {
                                    if(target.DisplayId==0){customRead=false;continue;}
                                    Source oneTarget=new Source {DeviceName=source.DeviceName,Mode=source.Mode,Targets=new Target[]{target}};
                                    foreach(byte[] custom in backend.EnumerateCustomModes(target.DisplayId) ?? new byte[0][])
                                        if(MatchesCustom(custom,oneTarget)) customMatches.Add((byte[])custom.Clone());
                                }
                            }
                            catch (Exception ex) { customRead=false; warnings.Add(source.DeviceName+": custom timing lookup was unavailable: "+ex.Message); }
                            if (!customRead) item.Protected=true;
                            if (customMatches.Count > 0) {item.Protected=true;item.IsCustom=true;}
                            if (customMatches.Count == 1 && source.Targets.Length == 1) item.CustomTiming=customMatches[0];
                            else if (customMatches.Count > 1) warnings.Add(source.DeviceName+": several custom timings matched; none will be recreated by guessing.");
                            else if (customMatches.Count == 1) warnings.Add(source.DeviceName+": its cloned custom timing will only be restored if the new driver already lists it.");
                            saved.Add(item);
                        }
                        catch (Exception ex) { warnings.Add(source.DeviceName+": display choice could not be recorded: "+ex.Message); }
                    }
                    if (sources.Length == 0) warnings.Add("No connected NVIDIA display choices were available before cleanup.");
                }
            }
            catch (Exception ex) { warnings.Add("Display choices could not be read before cleanup: "+ex.Message); }
            return new Snapshot { Sources=saved.ToArray(), Warnings=warnings.ToArray() };
        }

        sealed class Match { public Source Source; public Target Target; }
        static List<Match> FindTargets(Source[] sources, string identity, bool byPath)
        {
            List<Match> matches=new List<Match>();
            if (String.IsNullOrEmpty(identity)) return matches;
            foreach (Source source in sources)
                if (ValidSource(source) && source.IsNvidia) foreach (Target target in source.Targets)
                    if (target != null && String.Equals(identity,byPath?target.MonitorPath:target.EdidHash,StringComparison.OrdinalIgnoreCase))
                        matches.Add(new Match { Source=source,Target=target });
            return matches;
        }
        static Source FindSource(SavedSource saved, Source[] sources, Snapshot snapshot, List<string> warnings, HashSet<string> protect)
        {
            Source match=null;
            HashSet<Target> used=new HashSet<Target>();
            foreach (Target target in saved.Source.Targets)
            {
                List<Match> candidates=FindTargets(sources,target.MonitorPath,true);
                if(candidates.Count == 1 && !String.IsNullOrEmpty(target.EdidHash) && !String.IsNullOrEmpty(candidates[0].Target.EdidHash)
                    && !String.Equals(target.EdidHash,candidates[0].Target.EdidHash,StringComparison.OrdinalIgnoreCase))
                {
                    if(saved.Protected) protect.Add(candidates[0].Source.DeviceName);
                    warnings.Add(saved.Source.DeviceName+": the monitor on its old display path changed; its timing was not applied to a replacement monitor.");
                    return null;
                }
                if (candidates.Count == 0 && !String.IsNullOrEmpty(target.EdidHash))
                {
                    int originals=0;
                    foreach (SavedSource old in snapshot.Sources) if (old != null && ValidSource(old.Source))
                        foreach (Target other in old.Source.Targets)
                            if (other != null && String.Equals(other.EdidHash,target.EdidHash,StringComparison.OrdinalIgnoreCase)) originals++;
                    if (originals == 1) candidates=FindTargets(sources,target.EdidHash,false);
                }
                foreach (Match candidate in candidates) if (saved.Protected) protect.Add(candidate.Source.DeviceName);
                if (candidates.Count != 1 || !used.Add(candidates[0].Target))
                {
                    warnings.Add(saved.Source.DeviceName+": its original monitor is missing or ambiguous; no guessed display was changed.");
                    return null;
                }
                if (match != null && match != candidates[0].Source)
                {
                    warnings.Add(saved.Source.DeviceName+": its clone grouping changed; the new layout was kept."); return null;
                }
                match=candidates[0].Source;
            }
            if (match == null || match.Targets.Length != saved.Source.Targets.Length)
            {
                warnings.Add(saved.Source.DeviceName+": its clone grouping changed; the new layout was kept."); return null;
            }
            return match;
        }
        static bool SameMode(Source expected, Source actual)
        {
            if (!ValidSource(actual) || expected.Mode.Width != actual.Mode.Width || expected.Mode.Height != actual.Mode.Height
                || expected.Mode.Orientation != actual.Mode.Orientation || expected.Mode.Bits != actual.Mode.Bits
                || (expected.Mode.DisplayFlags&2)!=(actual.Mode.DisplayFlags&2) || expected.Targets.Length != actual.Targets.Length) return false;
            bool haveRates=false;
            foreach (Target wanted in expected.Targets)
            {
                Target current=null;
                foreach (Target target in actual.Targets)
                    if (!String.IsNullOrEmpty(wanted.MonitorPath) && String.Equals(wanted.MonitorPath,target.MonitorPath,StringComparison.OrdinalIgnoreCase)) current=target;
                if(current==null && !String.IsNullOrEmpty(wanted.EdidHash))
                {
                    int matches=0;
                    foreach(Target target in actual.Targets)
                        if(String.Equals(wanted.EdidHash,target.EdidHash,StringComparison.OrdinalIgnoreCase)){current=target;matches++;}
                    if(matches!=1)current=null;
                }
                if (current == null && expected.Targets.Length == 1) current=actual.Targets[0];
                double rate=Rate(wanted);
                if (rate > 0)
                {
                    haveRates=true;
                    if (current == null || Rate(current) <= 0 || Math.Abs(rate-Rate(current)) > 0.002) return false;
                }
            }
            return haveRates || expected.Mode.Frequency == actual.Mode.Frequency;
        }
        static Source ReadMatched(IBackend backend, SavedSource saved, Snapshot snapshot, List<string> warnings, HashSet<string> protect)
        {
            return FindSource(saved,backend.ReadSources() ?? new Source[0],snapshot,warnings,protect);
        }
        static SourceOutcome Report(Source source, bool restored)
        {
            Target target=source.Targets[0];
            return new SourceOutcome { DeviceName=source.DeviceName,Targets=Copy(source).Targets,Width=(int)source.Mode.Width,Height=(int)source.Mode.Height,
                RefreshNumerator=target.RefreshNumerator,RefreshDenominator=target.RefreshDenominator,
                Hz=Rate(target)>0?Rate(target):source.Mode.Frequency,Restored=restored };
        }
        static int LayoutIdentityCount(Source[] sources,string identity,bool byEdid)
        {
            int count=0;
            foreach(Source source in sources)
                if(ValidSource(source))foreach(Target target in source.Targets)
                    if(target!=null && String.Equals(byEdid?target.EdidHash:target.MonitorPath,identity,StringComparison.OrdinalIgnoreCase))count++;
            return count;
        }
        static bool MatchLayout(Source[] before,Source[] after,Source restoring,uint restoredOrientation,
            bool allowPositionDrift,out string reason,out Dictionary<Source,Source> matches)
        {
            matches=new Dictionary<Source,Source>();
            reason="active display count changed";
            if(before==null || after==null || before.Length!=after.Length)return false;
            HashSet<Source> matchedSources=new HashSet<Source>();
            HashSet<Target> matchedTargets=new HashSet<Target>();
            foreach(Source old in before)
            {
                reason="an original display identity is unavailable";
                if(!ValidSource(old))return false;
                Source match=null;
                foreach(Target target in old.Targets)
                {
                    if(target==null)return false;
                    bool byEdid=false;
                    string identity=target.MonitorPath;
                    if(!String.IsNullOrEmpty(identity))
                    {
                        reason="a monitor path is ambiguous";
                        if(LayoutIdentityCount(before,identity,false)!=1)return false;
                    }
                    if(String.IsNullOrEmpty(identity) || LayoutIdentityCount(after,identity,false)==0)
                    {
                        identity=target.EdidHash;byEdid=true;
                        reason="a monitor identity is missing or ambiguous";
                        if(String.IsNullOrEmpty(identity) || LayoutIdentityCount(before,identity,true)!=1
                            || LayoutIdentityCount(after,identity,true)!=1)return false;
                    }
                    int found=0;
                    Source targetSource=null;Target targetMatch=null;
                    foreach(Source source in after)
                        if(ValidSource(source))foreach(Target current in source.Targets)
                            if(current!=null && String.Equals(byEdid?current.EdidHash:current.MonitorPath,identity,StringComparison.OrdinalIgnoreCase))
                            {found++;targetSource=source;targetMatch=current;}
                    reason="a monitor identity is missing or ambiguous";
                    if(found!=1 || !matchedTargets.Add(targetMatch))return false;
                    // An unchanged connection path must not hide a replacement screen,
                    // including screens driven by another graphics adapter.
                    reason="a monitor EDID changed or became unavailable";
                    if(!String.Equals(target.EdidHash ?? "",targetMatch.EdidHash ?? "",StringComparison.OrdinalIgnoreCase))return false;
                    reason="the cloned display grouping changed";
                    if(match!=null && match!=targetSource)return false;
                    match=targetSource;
                }
                reason="the cloned display grouping changed";
                if(match==null || !matchedSources.Add(match) || match.Targets.Length!=old.Targets.Length)return false;
                reason=old.DeviceName+": desktop position changed";
                if(!allowPositionDrift && (match.Mode.PositionX!=old.Mode.PositionX || match.Mode.PositionY!=old.Mode.PositionY))return false;
                reason=old.DeviceName+": primary display changed";
                if(match.Primary!=old.Primary)return false;
                reason=old.DeviceName+": orientation changed";
                if(match.Mode.Orientation!=(old==restoring?restoredOrientation:old.Mode.Orientation))return false;
                reason=old.DeviceName+": graphics adapter identity changed";
                if(match.IsNvidia!=old.IsNvidia)return false;
                reason=old.DeviceName+": another display's resolution or exact refresh changed";
                if(old!=restoring && !SameMode(old,match))return false;
                matches.Add(old,match);
            }
            reason=null;
            return true;
        }
        static bool SameLayout(Source[] before,Source[] after,Source restoring,uint restoredOrientation,bool allowPositionDrift,out string reason)
        {
            Dictionary<Source,Source> matches;
            return MatchLayout(before,after,restoring,restoredOrientation,allowPositionDrift,out reason,out matches);
        }
        static string LayoutText(Source[] sources)
        {
            if(sources==null)return "unavailable";
            List<string> values=new List<string>();
            for(int i=0;i<sources.Length && i<6;i++)
            {
                Source source=sources[i];
                if(!ValidSource(source)){values.Add("incomplete display");continue;}
                List<string> ids=new List<string>();
                foreach(Target target in source.Targets)
                {
                    string id=target==null?"missing":target.EdidHash;
                    if(String.IsNullOrEmpty(id))id=target.MonitorPath ?? "missing";
                    if(id.Length>24)id=id.Substring(0,24);
                    ids.Add(id);
                }
                values.Add(source.DeviceName+"@"+source.Mode.PositionX+","+source.Mode.PositionY
                    +" primary="+source.Primary+" rotation="+source.Mode.Orientation+" ["+String.Join(",",ids.ToArray())+"]");
            }
            if(sources.Length>6)values.Add("+"+(sources.Length-6)+" displays");
            return String.Join("; ",values.ToArray());
        }
        static bool ZeroSourcePartition(byte[] timing)
        {
            return BitConverter.ToSingle(timing,20)==0 && BitConverter.ToSingle(timing,24)==0
                && BitConverter.ToSingle(timing,28)==0 && BitConverter.ToSingle(timing,32)==0;
        }
        static bool FullSourcePartition(byte[] timing)
        {
            return BitConverter.ToSingle(timing,20)==0 && BitConverter.ToSingle(timing,24)==0
                && BitConverter.ToSingle(timing,28)==1 && BitConverter.ToSingle(timing,32)==1;
        }
        static bool SameCustomDefinition(byte[] first,byte[] second)
        {
            if(first==null || second==null || first.Length!=144 || second.Length!=144) return false;
            // Presentation names and timing-standard labels may change with the driver;
            // the source dimensions, scaling ratios, and actual timing must not.
            // EnumCustomDisplay can return an all-zero default viewport. TryCustomDisplay
            // requires the full (0,0,1,1) viewport on multiple monitors. Only those two
            // representations are equivalent; arbitrary partitions remain significant.
            bool defaultPartition=(ZeroSourcePartition(first)||FullSourcePartition(first))
                && (ZeroSourcePartition(second)||FullSourcePartition(second));
            for(int i=4;i<76;i++)
                if(!(defaultPartition && i>=20 && i<36) && first[i]!=second[i])return false;
            return BitConverter.ToUInt32(first,84)==BitConverter.ToUInt32(second,84);
        }
        sealed class Verification
        {
            public Source Source;
            public bool Active, Listed;
            public int Definitions;
            public bool Complete(SavedSource saved)
            {
                return Active && Listed && (saved.CustomTiming==null || Definitions==1)
                    && (!saved.CustomCommitAttempted || saved.CustomCommitSucceeded) && !saved.PositionRecoveryFailed;
            }
        }
        static Verification Verify(IBackend backend,SavedSource saved,Source source)
        {
            Verification result=new Verification {Source=source};
            if(!ValidSource(source))return result;
            result.Active=SameMode(saved.Source,source);
            result.Listed=backend.IsModeListed(source.DeviceName,Copy(saved.Source.Mode));
            if(saved.CustomTiming!=null && source.Targets.Length==1 && source.Targets[0].DisplayId!=0)
                foreach(byte[] existing in backend.EnumerateCustomModes(source.Targets[0].DisplayId) ?? new byte[0][])
                    if(SameCustomDefinition(existing,saved.CustomTiming))result.Definitions++;
            return result;
        }
        static Verification ReadSettled(IBackend backend,SavedSource saved,Snapshot snapshot,
            List<string> warnings,HashSet<string> protect,Source[] layoutBefore,bool requireRegistration,bool allowPositionDrift=false)
        {
            Verification result=new Verification();
            List<string> lastWarnings=new List<string>();
            Source[] lastSources=null;
            bool layoutAccepted=layoutBefore==null;
            string layoutReason=null;
            Source restoring=layoutBefore==null?null:FindSource(saved,layoutBefore,snapshot,new List<string>(),protect);
            for(int attempt=0;attempt<8;attempt++)
            {
                if(attempt!=0)backend.WaitForModeChange();
                Source[] sources;
                try {sources=backend.ReadSources() ?? new Source[0];}
                catch(Exception ex)
                {
                    result=new Verification();lastSources=null;layoutAccepted=false;
                    layoutReason="display query failed: "+ex.Message;
                    continue;
                }
                lastSources=sources;
                lastWarnings=new List<string>();
                Source source=FindSource(saved,sources,snapshot,lastWarnings,protect);
                layoutAccepted=layoutBefore==null || SameLayout(layoutBefore,sources,restoring,saved.Source.Mode.Orientation,allowPositionDrift,out layoutReason);
                // Modesets can briefly mix old and newly numbered source/path records.
                // Never accept timing from one sample and layout from a different sample.
                if(!layoutAccepted){result=new Verification();continue;}
                result=requireRegistration?Verify(backend,saved,source):new Verification {Source=source,Active=source!=null && SameMode(saved.Source,source)};
                if(requireRegistration?result.Complete(saved):result.Active)break;
            }
            if(!layoutAccepted)
                throw new InvalidOperationException("The custom timing trial changed the desktop arrangement or its identity did not settle after 8 checks ("+layoutReason+"). Before: "+LayoutText(layoutBefore)+". After: "+LayoutText(lastSources)+".");
            warnings.AddRange(lastWarnings);
            return result;
        }
        static void RecoverPositions(IBackend backend,SavedSource saved,Snapshot snapshot,Source[] before,
            List<string> applied,HashSet<string> protect,bool requireCapturedMode)
        {
            Source restoring=FindSource(saved,before,snapshot,new List<string>(),protect);
            Source[] current=null;
            Dictionary<Source,Source> matches=null;
            string reason="display identities unavailable";
            bool compatible=false;
            for(int attempt=0;attempt<8;attempt++)
            {
                if(attempt!=0)backend.WaitForModeChange();
                try
                {
                    current=backend.ReadSources() ?? new Source[0];
                    Source target=FindSource(saved,current,snapshot,new List<string>(),protect);
                    if(restoring==null || target==null)continue;
                    uint orientation=target.Mode.Orientation;
                    if(orientation!=restoring.Mode.Orientation && orientation!=saved.Source.Mode.Orientation)
                    {reason="the target orientation changed unexpectedly";continue;}
                    if(requireCapturedMode && !SameMode(saved.Source,target))
                    {reason="the original custom timing is no longer active";continue;}
                    if(MatchLayout(before,current,restoring,orientation,true,out reason,out matches))
                    {compatible=true;break;}
                }
                catch(Exception ex){reason="display query failed: "+ex.Message;}
            }
            if(!compatible)throw new InvalidOperationException("Display position recovery was skipped: "+reason+". Before: "+LayoutText(before)+". After: "+LayoutText(current)+".");
            List<string> names=new List<string>();List<int> xs=new List<int>(),ys=new List<int>();
            List<Source> expected=new List<Source>();
            bool changed=false;
            foreach(Source old in before)
            {
                Source mapped=matches[old];Source target=Copy(mapped);
                changed|=mapped.Mode.PositionX!=old.Mode.PositionX || mapped.Mode.PositionY!=old.Mode.PositionY;
                target.Mode.PositionX=old.Mode.PositionX;target.Mode.PositionY=old.Mode.PositionY;
                expected.Add(target);names.Add(mapped.DeviceName);xs.Add(old.Mode.PositionX);ys.Add(old.Mode.PositionY);
            }
            if(!changed)return;
            int status=backend.RestorePositions(names.ToArray(),xs.ToArray(),ys.ToArray());
            applied.Add("Windows display position restore="+status+".");
            if(status!=0)throw new InvalidOperationException("Windows could not restore the monitor positions ("+status+").");
            Source[] wanted=expected.ToArray();
            for(int attempt=0;attempt<8;attempt++)
            {
                if(attempt!=0)backend.WaitForModeChange();
                try
                {
                    current=backend.ReadSources() ?? new Source[0];
                    // Position repair must not change any current mode, including the
                    // fractional target refresh and monitors driven by other adapters.
                    if(SameLayout(wanted,current,null,0,false,out reason))
                    {applied.Add("Original monitor positions restored; active display modes are unchanged.");return;}
                }
                catch(Exception ex){reason="display query failed: "+ex.Message;}
            }
            throw new InvalidOperationException("Monitor position recovery could not be verified: "+reason+". Before: "+LayoutText(wanted)+". After: "+LayoutText(current)+".");
        }
        static SourceOutcome ReportVerified(SavedSource saved,Verification verification,bool allowed)
        {
            SourceOutcome result=Report(verification.Source,allowed && verification.Complete(saved));
            result.IsCustom=saved.IsCustom;
            result.CustomDefinitionVerified=saved.CustomTiming!=null && verification.Definitions==1;
            result.ModeListed=verification.Listed;
            return result;
        }
        public static Outcome Restore(Snapshot snapshot, bool dryRun) { return Restore(snapshot,dryRun,false); }
        public static Outcome Restore(Snapshot snapshot, bool dryRun, bool customOnly)
        {
            List<string> warnings=new List<string>(),applied=new List<string>();
            HashSet<string> protect=new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            HashSet<string> customSources=new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            HashSet<SavedSource> verified=new HashSet<SavedSource>();
            List<SourceOutcome> reports=new List<SourceOutcome>();
            if (snapshot == null || snapshot.Sources == null) return new Outcome();
            try
            {
                using (IBackend backend=BackendFactory())
                {
                    foreach (SavedSource saved in snapshot.Sources)
                    {
                        if (saved == null || !ValidSource(saved.Source)) continue;
                        Source current=null;
                        try
                        {
                            current=FindSource(saved,backend.ReadSources() ?? new Source[0],snapshot,warnings,protect);
                            if (current == null) continue;
                            if (saved.Protected) protect.Add(current.DeviceName);
                            if (saved.IsCustom) customSources.Add(current.DeviceName);
                            if (customOnly && !saved.Protected) continue;
                            if(saved.PositionRecoveryFailed)
                            {
                                warnings.Add(current.DeviceName+": monitor position recovery failed earlier in this install; the restore remains incomplete.");
                                continue;
                            }
                            Verification state=Verify(backend,saved,current);
                            if(state.Complete(saved))
                            {
                                verified.Add(saved);
                                applied.Add(current.DeviceName+(saved.CustomTiming==null
                                    ?": original resolution and refresh are active."
                                    :": original custom timing is saved, listed by Windows, and active."));
                                continue;
                            }
                            if(dryRun)
                            {
                                applied.Add(current.DeviceName+": would restore and verify its original resolution and refresh.");
                                continue;
                            }
                            if(state.Definitions>1)
                            {
                                warnings.Add(current.DeviceName+": several identical custom definitions are registered; no additional definition was saved.");
                                continue;
                            }
                            int test=-1,set=-1;
                            // A cached active mode does not prove its custom definition survived
                            // DDU. Skip unnecessary GDI writes, but still repair registration below.
                            if(!state.Active)
                            {
                                test=backend.TestMode(current.DeviceName,Copy(saved.Source.Mode));
                                if(test==0)set=backend.SetMode(current.DeviceName,Copy(saved.Source.Mode));
                                if(set==1)
                                {
                                    warnings.Add(current.DeviceName+": Windows saved the original mode; restart Windows to activate it.");
                                    continue;
                                }
                                Source after=ReadSettled(backend,saved,snapshot,warnings,protect,null,false).Source;
                                state=Verify(backend,saved,after);
                                if(state.Complete(saved))
                                {
                                    verified.Add(saved);
                                    applied.Add(after.DeviceName+": original resolution and refresh restored; saved custom timing and mode availability checked.");
                                    continue;
                                }
                            }
                            bool restored=false;
                            // Replay only the exact captured NVIDIA timing, including its scaling
                            // and physical clock. Never synthesize it from width and integer Hz.
                            if(saved.CustomTiming!=null && state.Source!=null && state.Source.Targets.Length==1
                                && state.Source.Targets[0].DisplayId!=0)
                            {
                                if(saved.CustomCommitAttempted)
                                {
                                    warnings.Add(current.DeviceName+": custom timing registration was already attempted during this install; it was not saved again.");
                                    continue;
                                }
                                Source[] layoutBefore=backend.ReadSources() ?? new Source[0];
                                Source stable=FindSource(saved,layoutBefore,snapshot,warnings,protect);
                                if(stable==null || stable.Targets.Length!=1 || stable.Targets[0].DisplayId==0)
                                {
                                    warnings.Add(current.DeviceName+": its display identity changed before custom timing restoration; the new layout was kept.");
                                    continue;
                                }
                                uint id=stable.Targets[0].DisplayId;
                                Verification beforeTrial=Verify(backend,saved,stable);
                                if(beforeTrial.Complete(saved))
                                {
                                    verified.Add(saved);
                                    applied.Add(stable.DeviceName+": original custom timing is saved, listed by Windows, and active.");
                                    continue;
                                }
                                if(beforeTrial.Definitions>1)
                                {
                                    warnings.Add(current.DeviceName+": several identical custom definitions are registered; no additional definition was saved.");
                                    continue;
                                }
                                byte[] timing=(byte[])saved.CustomTiming.Clone();
                                if(ZeroSourcePartition(timing))
                                {
                                    Array.Copy(BitConverter.GetBytes(1.0f),0,timing,28,4);
                                    Array.Copy(BitConverter.GetBytes(1.0f),0,timing,32,4);
                                    applied.Add(stable.DeviceName+": NVIDIA's default custom viewport was expanded to the full display for its timing trial.");
                                }
                                uint flags=BitConverter.ToUInt32(timing,140)&~1U; // Include the OS mode update.
                                Array.Copy(BitConverter.GetBytes(flags),0,timing,140,4);
                                bool trialActive=false;
                                try
                                {
                                    int tried=backend.TryCustomMode(id,timing);
                                    applied.Add(stable.DeviceName+": NVIDIA custom timing TRY="+tried+" (display "+id+").");
                                    trialActive=tried==0;
                                    if(trialActive)
                                    {
                                        Verification trial=ReadSettled(backend,saved,snapshot,warnings,protect,layoutBefore,false,true);
                                        if(trial.Active && trial.Source.Targets.Length==1 && trial.Source.Targets[0].DisplayId==id)
                                        {
                                            // Save is required after Try even when activating an existing
                                            // definition. Verify the count afterward instead of assuming
                                            // NVIDIA deduplicates it, and never repeat this commit in-run.
                                            saved.CustomCommitAttempted=true;
                                            int persisted=backend.SaveCustomMode(id);
                                            applied.Add(trial.Source.DeviceName+": NVIDIA custom timing SAVE="+persisted+" (display "+id+").");
                                            if(persisted==0)
                                            {
                                                trialActive=false;
                                                saved.CustomCommitSucceeded=true;
                                                try
                                                {
                                                    try {RecoverPositions(backend,saved,snapshot,layoutBefore,applied,protect,true);}
                                                    catch {saved.PositionRecoveryFailed=true;throw;}
                                                    state=ReadSettled(backend,saved,snapshot,warnings,protect,layoutBefore,true);
                                                }
                                                catch {saved.CustomCommitSucceeded=false;throw;}
                                                restored=state.Complete(saved);
                                                if(!restored)
                                                    warnings.Add(current.DeviceName+": NVIDIA returned success while saving, but the original custom timing is not fully registered and active (matching definitions="+state.Definitions+", Windows mode listed="+state.Listed+").");
                                            }
                                            else warnings.Add(current.DeviceName+": NVIDIA could not save the original custom timing ("+persisted+").");
                                        }
                                        else warnings.Add(current.DeviceName+": NVIDIA did not activate the original custom timing; the trial was reverted.");
                                    }
                                    else warnings.Add(current.DeviceName+": NVIDIA rejected the original custom timing ("+tried+").");
                                }
                                finally
                                {
                                    if(trialActive)
                                    {
                                        try
                                        {
                                            int reverted=backend.RevertCustomMode(id);
                                            applied.Add(stable.DeviceName+": NVIDIA custom timing REVERT="+reverted+".");
                                            if(reverted!=0)warnings.Add(current.DeviceName+": NVIDIA could not revert its custom-timing trial ("+reverted+").");
                                        }
                                        catch(Exception ex){warnings.Add(current.DeviceName+": NVIDIA custom timing revert failed: "+ex.Message);}
                                    }
                                    // Try can move other screens even on failure, and NVIDIA
                                    // Revert has returned an error on otherwise valid layouts.
                                    // Restore only positions after rechecking every identity/mode.
                                    try {if(!saved.PositionRecoveryFailed)RecoverPositions(backend,saved,snapshot,layoutBefore,applied,protect,false);}
                                    catch(Exception ex)
                                    {
                                        saved.PositionRecoveryFailed=true;saved.CustomCommitSucceeded=false;restored=false;
                                        warnings.Add(current.DeviceName+": "+ex.Message);
                                    }
                                }
                            }
                            if(restored)
                            {
                                verified.Add(saved);
                                applied.Add(state.Source.DeviceName+": original custom timing restored, saved once, listed by Windows, and read back.");
                            }
                            else warnings.Add(current.DeviceName+": the original resolution/refresh could not be fully restored; no replacement custom timing was guessed (Windows TEST="+test+", SET="+set+").");
                        }
                        catch(Exception ex)
                        {
                            if(current!=null && saved.Protected)protect.Add(current.DeviceName);
                            else if(saved.Protected)protect.Add("*");
                            warnings.Add(saved.Source.DeviceName+": original display mode restoration could not finish: "+ex.Message);
                        }
                    }
                    // Final readback must retain both persistence and mode-list evidence.
                    // A cached active source must never overwrite a failed registration result.
                    Source[] actual=backend.ReadSources() ?? new Source[0];
                    foreach(Source source in actual)
                    {
                        if(!ValidSource(source) || !source.IsNvidia)continue;
                        SourceOutcome final=Report(source,false);
                        foreach(SavedSource saved in snapshot.Sources)
                        {
                            if(saved==null || !ValidSource(saved.Source))continue;
                            Source mapped=FindSource(saved,actual,snapshot,new List<string>(),protect);
                            if(mapped!=source)continue;
                            if(saved.IsCustom)customSources.Add(source.DeviceName);
                            final.IsCustom=saved.IsCustom;
                            try
                            {
                                final=ReportVerified(saved,Verify(backend,saved,source),verified.Contains(saved));
                                if(verified.Contains(saved) && !final.Restored)
                                    warnings.Add(source.DeviceName+": final resolution, refresh, or custom-mode registration changed after restoration.");
                            }
                            catch(Exception ex)
                            {
                                final.Restored=false;
                                warnings.Add(source.DeviceName+": final mode registration could not be verified: "+ex.Message);
                            }
                        }
                        reports.Add(final);
                    }
                }
            }
            catch(Exception ex)
            {
                foreach(SavedSource saved in snapshot.Sources)if(saved!=null && saved.Protected){protect.Add("*");break;}
                warnings.Add("Original display choices could not be checked: "+ex.Message);
            }
            string[] protectedNames=new string[protect.Count];protect.CopyTo(protectedNames);
            string[] customNames=new string[customSources.Count];customSources.CopyTo(customNames);
            return new Outcome {Warnings=warnings.ToArray(),Applied=applied.ToArray(),ProtectedSources=protectedNames,CustomSources=customNames,Sources=reports.ToArray()};
        }
        internal static byte[] PositionModeBytes(Mode current,int x,int y)
        {
            byte[] bytes=(byte[])current.NativeBytes.Clone();
            Array.Copy(BitConverter.GetBytes((ushort)220),0,bytes,68,2);
            Array.Copy(BitConverter.GetBytes((ushort)0),0,bytes,70,2);
            Array.Copy(BitConverter.GetBytes(0x20),0,bytes,72,4); // DM_POSITION only.
            Array.Copy(BitConverter.GetBytes(x),0,bytes,76,4);Array.Copy(BitConverter.GetBytes(y),0,bytes,80,4);
            return bytes;
        }
        internal static int RestorePositionBatch(string[] names,int[] xs,int[] ys,Func<string,Mode> readCurrent,
            Func<string,Mode,int,int,uint,int> stagePosition,Func<int> apply)
        {
            if(names==null || xs==null || ys==null || names.Length==0 || names.Length>128
                || names.Length!=xs.Length || names.Length!=ys.Length)return -5;
            HashSet<string> unique=new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            Mode[] modes=new Mode[names.Length];
            // Resolve every current DEVMODE before staging any registry change.
            for(int i=0;i<names.Length;i++)
            {
                if(String.IsNullOrEmpty(names[i]) || !unique.Add(names[i]))return -5;
                modes[i]=readCurrent(names[i]);
                if(modes[i]==null || modes[i].NativeBytes==null || modes[i].NativeBytes.Length!=220)return -100;
            }
            int staged=0;bool discarded=false;
            Action discard=delegate
            {
                if(discarded)return;
                discarded=true;
                bool failed=false;
                for(int i=0;i<staged;i++)
                {
                    try {if(stagePosition(names[i],modes[i],modes[i].PositionX,modes[i].PositionY,0x10000001)!=0)failed=true;}
                    catch {failed=true;}
                }
                // Remove a partial staged layout before another modeset can apply it.
                if(failed)throw new InvalidOperationException("Windows could not discard an incomplete staged position change.");
            };
            try
            {
                for(int i=0;i<names.Length;i++)
                {
                    staged=i+1;
                    int status=stagePosition(names[i],modes[i],xs[i],ys[i],0x10000001);
                    if(status!=0){discard();return status;}
                }
                int applied=apply();
                if(applied!=0){discard();if(apply()!=0)throw new InvalidOperationException("Windows could not recover from a failed position commit.");}
                return applied;
            }
            catch {discard();throw;}
        }
        // The native adapter holds no delegates or NVIDIA handles across DDU.
        // Every Capture/Restore creates it, balances Initialize/Unload, and releases its module.
        sealed class NativeBackend : IBackend
        {
            IntPtr module;
            NvInitialize initialize,unload;
            NvDisplayId displayId;
            NvEnumCustom enumCustom;
            NvTryCustom tryCustom;
            NvSaveCustom saveCustom;
            NvRevertCustom revertCustom;
            bool initialized;
            [UnmanagedFunctionPointer(CallingConvention.Cdecl)] delegate IntPtr NvQuery(uint id);
            [UnmanagedFunctionPointer(CallingConvention.Cdecl)] delegate int NvInitialize();
            [UnmanagedFunctionPointer(CallingConvention.Cdecl)] delegate int NvDisplayId([MarshalAs(UnmanagedType.LPStr)] string name,out uint id);
            [UnmanagedFunctionPointer(CallingConvention.Cdecl)] delegate int NvEnumCustom(uint id,uint index,IntPtr custom);
            [UnmanagedFunctionPointer(CallingConvention.Cdecl)] delegate int NvTryCustom([In] uint[] ids,uint count,IntPtr custom);
            [UnmanagedFunctionPointer(CallingConvention.Cdecl)] delegate int NvSaveCustom([In] uint[] ids,uint count,uint outputOnly,uint monitorOnly);
            [UnmanagedFunctionPointer(CallingConvention.Cdecl)] delegate int NvRevertCustom([In] uint[] ids,uint count);
            [DllImport("kernel32.dll",CharSet=CharSet.Unicode,SetLastError=true)] static extern IntPtr LoadLibraryEx(string path,IntPtr file,uint flags);
            [DllImport("kernel32.dll",CharSet=CharSet.Ansi)] static extern IntPtr GetProcAddress(IntPtr library,string name);
            [DllImport("kernel32.dll")] static extern bool FreeLibrary(IntPtr library);
            [DllImport("user32.dll",CharSet=CharSet.Unicode)] static extern bool EnumDisplayDevices(string device,uint index,ref DisplayDevice output,uint flags);
            [DllImport("user32.dll",EntryPoint="EnumDisplaySettingsExW",CharSet=CharSet.Unicode)] static extern bool EnumDisplaySettings(string name,int index,IntPtr mode,uint flags);
            [DllImport("user32.dll",EntryPoint="ChangeDisplaySettingsExW",CharSet=CharSet.Unicode)] static extern int ChangeDisplaySettings(string name,IntPtr mode,IntPtr window,uint flags,IntPtr param);
            [DllImport("user32.dll")] static extern int GetDisplayConfigBufferSizes(uint flags,out uint paths,out uint modes);
            [DllImport("user32.dll")] static extern int QueryDisplayConfig(uint flags,ref uint pathCount,IntPtr paths,ref uint modeCount,IntPtr modes,IntPtr topology);
            [DllImport("user32.dll")] static extern int DisplayConfigGetDeviceInfo(IntPtr packet);
            [StructLayout(LayoutKind.Sequential,CharSet=CharSet.Unicode)] struct DisplayDevice
            {
                public uint Size;
                [MarshalAs(UnmanagedType.ByValTStr,SizeConst=32)] public string DeviceName;
                [MarshalAs(UnmanagedType.ByValTStr,SizeConst=128)] public string DeviceString;
                public uint StateFlags;
                [MarshalAs(UnmanagedType.ByValTStr,SizeConst=128)] public string DeviceId;
                [MarshalAs(UnmanagedType.ByValTStr,SizeConst=128)] public string DeviceKey;
            }
            static T Load<T>(NvQuery query,uint id) where T:class
            {
                IntPtr address=query(id);
                return address == IntPtr.Zero?null:Marshal.GetDelegateForFunctionPointer(address,typeof(T)) as T;
            }
            public NativeBackend()
            {
                try
                {
                    module=LoadLibraryEx(Path.Combine(Environment.SystemDirectory,Environment.Is64BitProcess?"nvapi64.dll":"nvapi.dll"),IntPtr.Zero,0x800);
                    if (module == IntPtr.Zero) return;
                    IntPtr entry=GetProcAddress(module,"nvapi_QueryInterface");
                    if (entry == IntPtr.Zero) return;
                    NvQuery query=(NvQuery)Marshal.GetDelegateForFunctionPointer(entry,typeof(NvQuery));
                    initialize=Load<NvInitialize>(query,0x0150e828); unload=Load<NvInitialize>(query,0xd22bdd7e);
                    if (initialize == null || unload == null || initialize()!=0) return;
                    initialized=true;
                    displayId=Load<NvDisplayId>(query,0xae457190);
                    enumCustom=Load<NvEnumCustom>(query,0xa2072d59);
                    tryCustom=Load<NvTryCustom>(query,0x1f7db630);
                    saveCustom=Load<NvSaveCustom>(query,0x49882876);
                    revertCustom=Load<NvRevertCustom>(query,0xcbbd40f0);
                }
                catch { Dispose(); }
            }
            public void Dispose()
            {
                if (initialized) { initialized=false; try { unload(); } catch {} }
                if (module != IntPtr.Zero) { IntPtr handle=module;module=IntPtr.Zero;FreeLibrary(handle); }
            }
            static IntPtr Zero(int size)
            {
                IntPtr pointer=Marshal.AllocHGlobal(size); for(int i=0;i<size;i++) Marshal.WriteByte(pointer,i,0); return pointer;
            }
            static IntPtr Add(IntPtr pointer,int offset) { return new IntPtr(pointer.ToInt64()+offset); }
            static uint U32(IntPtr pointer,int offset) { return unchecked((uint)Marshal.ReadInt32(pointer,offset)); }
            static byte[] Bytes(IntPtr pointer,int size) { byte[] data=new byte[size];Marshal.Copy(pointer,data,0,size);return data; }
            static string Text(IntPtr pointer,int offset,int chars) { return (Marshal.PtrToStringUni(Add(pointer,offset),chars)??"").TrimEnd('\0'); }
            static IntPtr Packet(uint type,int size,IntPtr path,int adapterOffset,int idOffset)
            {
                IntPtr packet=Zero(size);
                Marshal.WriteInt32(packet,0,(int)type);Marshal.WriteInt32(packet,4,size);
                Marshal.WriteInt64(packet,8,Marshal.ReadInt64(path,adapterOffset));
                Marshal.WriteInt32(packet,16,Marshal.ReadInt32(path,idOffset));return packet;
            }
            static byte[] ReadEdid(string monitorPath)
            {
                try
                {
                    string[] parts=(monitorPath??"").Split('#');
                    if(parts.Length<4 || !String.Equals(parts[0],"\\\\?\\DISPLAY",StringComparison.OrdinalIgnoreCase)) return null;
                    if(parts[1].IndexOfAny(new char[]{'\\','/'})>=0 || parts[2].IndexOfAny(new char[]{'\\','/'})>=0) return null;
                    using(RegistryKey key=Registry.LocalMachine.OpenSubKey("SYSTEM\\CurrentControlSet\\Enum\\DISPLAY\\"+parts[1]+"\\"+parts[2]+"\\Device Parameters",false))
                    {
                        byte[] bytes=key==null?null:key.GetValue("EDID") as byte[];
                        if(bytes==null || bytes.Length<128 || bytes.Length>32768) return null;
                        return bytes;
                    }
                }
                catch { return null; }
            }
            static Mode CurrentMode(string name)
            {
                IntPtr data=Zero(220);
                try
                {
                    Marshal.WriteInt16(data,68,220);
                    if(!EnumDisplaySettings(name,-1,data,0)) return null;
                    return new Mode { Width=U32(data,172),Height=U32(data,176),Bits=U32(data,168),Orientation=U32(data,84),
                        PositionX=Marshal.ReadInt32(data,76),PositionY=Marshal.ReadInt32(data,80),
                        DisplayFlags=U32(data,180),Frequency=U32(data,184),NativeBytes=Bytes(data,220) };
                }
                finally { Marshal.FreeHGlobal(data); }
            }
            public Source[] ReadSources()
            {
                HashSet<string> nvidia=new HashSet<string>(StringComparer.OrdinalIgnoreCase);
                HashSet<string> primary=new HashSet<string>(StringComparer.OrdinalIgnoreCase);
                for(uint i=0;i<64;i++)
                {
                    DisplayDevice device=new DisplayDevice();device.Size=(uint)Marshal.SizeOf(typeof(DisplayDevice));
                    if(!EnumDisplayDevices(null,i,ref device,0)) break;
                    if((device.StateFlags&1)!=0 && (device.DeviceId??"").IndexOf("VEN_10DE",StringComparison.OrdinalIgnoreCase)>=0) nvidia.Add(device.DeviceName);
                    if((device.StateFlags&4)!=0)primary.Add(device.DeviceName);
                }
                const uint flags=2;
                for(int attempt=0;attempt<4;attempt++)
                {
                    uint pathCount,modeCount;
                    int status=GetDisplayConfigBufferSizes(flags,out pathCount,out modeCount);
                    if(status!=0) throw new InvalidOperationException("Windows display topology query returned "+status+".");
                    if(pathCount>128 || modeCount>512) throw new InvalidOperationException("Windows returned an excessive display topology.");
                    IntPtr paths=Zero(Math.Max(1,(int)pathCount)*72),modes=Zero(Math.Max(1,(int)modeCount)*64);
                    try
                    {
                        status=QueryDisplayConfig(flags,ref pathCount,paths,ref modeCount,modes,IntPtr.Zero);
                        if(status==122) continue;
                        if(status!=0) throw new InvalidOperationException("Windows active display query returned "+status+".");
                        Dictionary<string,Source> byName=new Dictionary<string,Source>(StringComparer.OrdinalIgnoreCase);
                        Dictionary<string,List<Target>> targets=new Dictionary<string,List<Target>>(StringComparer.OrdinalIgnoreCase);
                        for(int index=0;index<pathCount;index++)
                        {
                            IntPtr path=Add(paths,index*72);
                            string name="";
                            IntPtr sourcePacket=Packet(1,84,path,0,8);
                            try { if(DisplayConfigGetDeviceInfo(sourcePacket)==0) name=Text(sourcePacket,20,32); }
                            finally { Marshal.FreeHGlobal(sourcePacket); }
                            if(String.IsNullOrEmpty(name)) continue;
                            Source source;
                            if(!byName.TryGetValue(name,out source))
                            {
                                Mode mode=CurrentMode(name); if(mode==null) continue;
                                source=new Source {DeviceName=name,Primary=primary.Contains(name),IsNvidia=nvidia.Contains(name),Mode=mode};byName.Add(name,source);targets.Add(name,new List<Target>());
                            }
                            Target target=new Target();
                            IntPtr targetPacket=Packet(2,420,path,20,28);
                            try { if(DisplayConfigGetDeviceInfo(targetPacket)==0) target.MonitorPath=Text(targetPacket,164,128); }
                            finally { Marshal.FreeHGlobal(targetPacket); }
                            target.Edid=ReadEdid(target.MonitorPath);
                            if(target.Edid!=null) using(SHA256 hash=SHA256.Create()) target.EdidHash=Convert.ToBase64String(hash.ComputeHash(target.Edid));
                            IntPtr preferred=Packet(3,80,path,20,28);
                            try { if(DisplayConfigGetDeviceInfo(preferred)==0) {target.PreferredWidth=U32(preferred,20);target.PreferredHeight=U32(preferred,24);} }
                            finally { Marshal.FreeHGlobal(preferred); }
                            target.RefreshNumerator=U32(path,48);target.RefreshDenominator=U32(path,52);
                            uint modeIndex=U32(path,32);
                            if(modeIndex<modeCount)
                            {
                                IntPtr timing=Add(modes,(int)modeIndex*64);
                                if(U32(timing,0)==2)
                                {
                                    target.PixelRate=unchecked((ulong)Marshal.ReadInt64(timing,16));
                                    target.RefreshNumerator=U32(timing,32);target.RefreshDenominator=U32(timing,36);
                                    target.SignalWidth=U32(timing,40);target.SignalHeight=U32(timing,44);
                                    target.HTotal=U32(timing,48);target.VTotal=U32(timing,52);
                                }
                            }
                            // GDI-to-NVAPI resolves the primary target for a cloned source.
                            // Cloned custom recreation is deliberately unsupported below.
                            if(source.IsNvidia && initialized && displayId!=null && targets[name].Count==0)
                            { uint id; if(displayId(name,out id)==0) target.DisplayId=id; }
                            targets[name].Add(target);
                        }
                        List<Source> output=new List<Source>();
                        foreach(KeyValuePair<string,Source> entry in byName)
                        {entry.Value.Targets=targets[entry.Key].ToArray();output.Add(entry.Value);}
                        return output.ToArray();
                    }
                    finally { Marshal.FreeHGlobal(paths);Marshal.FreeHGlobal(modes); }
                }
                throw new InvalidOperationException("The connected display list did not settle.");
            }
            public byte[][] EnumerateCustomModes(uint id)
            {
                if(!initialized || enumCustom==null) throw new InvalidOperationException("NVIDIA custom timing API is unavailable.");
                List<byte[]> result=new List<byte[]>();
                IntPtr memory=Zero(144);
                try
                {
                    for(uint index=0;index<256;index++)
                    {
                        for(int j=0;j<144;j++) Marshal.WriteByte(memory,j,0);
                        Marshal.WriteInt32(memory,0,0x10090);
                        int status=enumCustom(id,index,memory);
                        if(status==-7) return result.ToArray();
                        if(status!=0) throw new InvalidOperationException("NVIDIA custom timing enumeration returned "+status+".");
                        result.Add(Bytes(memory,144));
                    }
                    throw new InvalidOperationException("NVIDIA returned too many custom timings.");
                }
                finally {Marshal.FreeHGlobal(memory);}
            }
            static int Change(string name,Mode mode,uint flags)
            {
                if(mode==null || mode.NativeBytes==null || mode.NativeBytes.Length!=220) return -5;
                IntPtr memory=Zero(220);
                try
                {
                    Marshal.Copy(mode.NativeBytes,0,memory,220);
                    Marshal.WriteInt16(memory,68,220);Marshal.WriteInt16(memory,70,0);
                    // Include orientation, but never move a screen or change the primary display.
                    Marshal.WriteInt32(memory,72,unchecked((int)0x007C0080));
                    Marshal.WriteInt32(memory,84,(int)mode.Orientation);
                    Marshal.WriteInt32(memory,168,(int)mode.Bits);Marshal.WriteInt32(memory,172,(int)mode.Width);
                    Marshal.WriteInt32(memory,176,(int)mode.Height);Marshal.WriteInt32(memory,180,(int)mode.DisplayFlags);
                    Marshal.WriteInt32(memory,184,(int)mode.Frequency);
                    return ChangeDisplaySettings(name,memory,IntPtr.Zero,flags,IntPtr.Zero);
                }
                finally { Marshal.FreeHGlobal(memory); }
            }
            public bool IsModeListed(string name,Mode mode)
            {
                if(mode==null)return false;
                IntPtr memory=Zero(220);
                try
                {
                    // Index zero refreshes Windows' cached supported-mode list.
                    // Do not mistake ENUM_CURRENT_SETTINGS for a usable entry.
                    for(int index=0;index<16384;index++)
                    {
                        for(int offset=0;offset<220;offset++)Marshal.WriteByte(memory,offset,0);
                        Marshal.WriteInt16(memory,68,220);
                        if(!EnumDisplaySettings(name,index,memory,0))return false;
                        if(U32(memory,172)==mode.Width && U32(memory,176)==mode.Height
                            && U32(memory,168)==mode.Bits && U32(memory,84)==mode.Orientation
                            && (U32(memory,180)&2)==(mode.DisplayFlags&2) && U32(memory,184)==mode.Frequency)return true;
                    }
                    return false;
                }
                finally {Marshal.FreeHGlobal(memory);}
            }
            public void WaitForModeChange() { System.Threading.Thread.Sleep(500); }
            static int StagePosition(string name,Mode current,int x,int y,uint flags)
            {
                IntPtr memory=Zero(220);
                try
                {
                    byte[] bytes=PositionModeBytes(current,x,y);
                    Marshal.Copy(bytes,0,memory,220);
                    return ChangeDisplaySettings(name,memory,IntPtr.Zero,flags,IntPtr.Zero);
                }
                finally {Marshal.FreeHGlobal(memory);}
            }
            public int RestorePositions(string[] names,int[] x,int[] y)
            {
                return RestorePositionBatch(names,x,y,CurrentMode,StagePosition,
                    delegate {return ChangeDisplaySettings(null,IntPtr.Zero,IntPtr.Zero,0,IntPtr.Zero);});
            }
            public int TestMode(string name,Mode mode) { return Change(name,mode,2); }
            public int SetMode(string name,Mode mode) { return Change(name,mode,1); }
            public int TryCustomMode(uint id,byte[] custom)
            {
                if(!initialized || tryCustom==null || saveCustom==null || revertCustom==null || custom==null || custom.Length!=144) return -3;
                IntPtr memory=Zero(144);
                try {Marshal.Copy(custom,0,memory,144);return tryCustom(new uint[]{id},1,memory);}
                finally {Marshal.FreeHGlobal(memory);}
            }
            public int SaveCustomMode(uint id) { return initialized && saveCustom!=null?saveCustom(new uint[]{id},1,1,1):-3; }
            public int RevertCustomMode(uint id) { return initialized && revertCustom!=null?revertCustom(new uint[]{id},1):-3; }
        }
    }
}

'@
    Add-Type -TypeDefinition $source -Language CSharp -ErrorAction Stop
}

function Save-TaC9InstallDisplayModes {
    $script:TaC9InstallDisplaySnapshot = $null
    $script:TaC9InstallDisplayCaptureWarnings = @()
    $installStart = Get-Variable -Name TaC9GpuInstallStart -Scope Script -ErrorAction SilentlyContinue
    if ($installStart -and $installStart.Value -and $installStart.Value.NoNvidiaDriver -eq $true) {
        Write-TaC9AutoLog 'Starting without an NVIDIA driver; monitor settings will be detected after installation.'
        return
    }
    try {
        Initialize-TaC9InstallDisplayModes
        $script:TaC9InstallDisplaySnapshot = [TaC9.Gpu.InstallDisplayModes]::Capture()
        foreach ($warning in $script:TaC9InstallDisplaySnapshot.Warnings) {
            $script:TaC9InstallDisplayCaptureWarnings += [string]$warning
            Write-TaC9AutoLog ('DISPLAY CAPTURE: ' + [string]$warning)
        }
        foreach ($saved in $script:TaC9InstallDisplaySnapshot.Sources) {
            $timingBytes = if ($saved.CustomTiming) { $saved.CustomTiming.Length } else { 0 }
            $refresh = [double]$saved.Source.Mode.Frequency
            if ($saved.Source.Targets.Length -eq 1 -and $saved.Source.Targets[0].RefreshDenominator -gt 0) {
                $refresh = [double]$saved.Source.Targets[0].RefreshNumerator / [double]$saved.Source.Targets[0].RefreshDenominator
            }
            Write-TaC9AutoLog ('DISPLAY CAPTURE: {0}: {1}x{2} at {3:0.###} Hz; custom={4}; captured timing bytes={5}.' -f $saved.Source.DeviceName,$saved.Source.Mode.Width,$saved.Source.Mode.Height,$refresh,$saved.IsCustom,$timingBytes)
        }
        Write-TaC9AutoLog 'Read the current monitor modes before DDU. Custom resolution and refresh settings will be kept where supported.'
    } catch {
        $script:TaC9InstallDisplayCaptureWarnings = @('The display modes could not be read before cleanup: ' + $_.Exception.Message)
        Write-TaC9AutoLog ('DISPLAY WARNING: ' + $script:TaC9InstallDisplayCaptureWarnings[0])
    }
}

function Restore-TaC9InstallDisplayModes {
    param([bool]$DryRun, [bool]$CustomOnly)
    $snapshot = Get-Variable -Name TaC9InstallDisplaySnapshot -Scope Script -ErrorAction SilentlyContinue
    if (-not $snapshot -or $null -eq $snapshot.Value) { return $null }
    [TaC9.Gpu.InstallDisplayModes]::Restore($snapshot.Value, $DryRun, $CustomOnly)
}

function Invoke-TaC9AdaptiveNvidiaDisplaySettings {
    param([switch]$DryRun)
    if (-not $DryRun.IsPresent -and $env:TAC9_GPU_DISPLAY_DRY_RUN -ne '1') { Assert-TaC9GpuInstallReady }

    $effectiveDryRun = $DryRun.IsPresent -or $env:TAC9_GPU_DISPLAY_DRY_RUN -eq '1'
    if (-not $effectiveDryRun) { Stop-TaC9NvidiaControlPanelForSettings }
    $modeWarnings = New-Object 'Collections.Generic.List[string]'
    $captureWarnings = Get-Variable -Name TaC9InstallDisplayCaptureWarnings -Scope Script -ErrorAction SilentlyContinue
    if ($captureWarnings) { foreach ($warning in @($captureWarnings.Value)) { $modeWarnings.Add([string]$warning) } }
    $protectedSources = @()
    $customSources = @()
    $policySources = New-Object 'Collections.Generic.List[string]'
    $policyPaths = New-Object 'Collections.Generic.List[string]'
    $policyEdids = New-Object 'Collections.Generic.List[string]'
    if ($captureWarnings -and @($captureWarnings.Value).Count -gt 0) { $protectedSources = @('*') }
    try {
        $before = Restore-TaC9InstallDisplayModes -DryRun $effectiveDryRun -CustomOnly $false
        if ($before) {
            $protectedSources = @($before.ProtectedSources)
            $snapshotVariable = Get-Variable -Name TaC9InstallDisplaySnapshot -Scope Script -ErrorAction SilentlyContinue
            if ($captureWarnings -and @($captureWarnings.Value).Count -gt 0 -and $snapshotVariable -and $snapshotVariable.Value.PSObject.Properties['Sources'] -and @($snapshotVariable.Value.Sources).Count -eq 0) {
                $protectedSources = @('*')
            }
            $customSources = @($before.CustomSources)
            foreach ($source in $before.Sources) {
                foreach ($target in $source.Targets) {
                    $policySources.Add([string]$source.DeviceName)
                    $policyPaths.Add([string]$target.MonitorPath)
                    $policyEdids.Add($(if ($target.Edid) { [BitConverter]::ToString([byte[]]$target.Edid).Replace('-','') } else { '' }))
                }
            }
            foreach ($warning in $before.Warnings) { $modeWarnings.Add([string]$warning) }
            foreach ($line in $before.Applied) { Write-TaC9AutoLog ('DISPLAY MODE: ' + [string]$line) }
        } else {
            # Fresh installs have no pre-DDU NVIDIA snapshot. Read identities
            # after the driver is present instead of leaving Override untargeted.
            Initialize-TaC9InstallDisplayModes
            $current = [TaC9.Gpu.InstallDisplayModes]::Capture()
            foreach ($saved in $current.Sources) {
                $source = $saved.Source
                if ($saved.IsCustom) { $customSources += [string]$source.DeviceName }
                if ($saved.Protected) { $protectedSources += [string]$source.DeviceName }
                foreach ($target in $source.Targets) {
                    $policySources.Add([string]$source.DeviceName)
                    $policyPaths.Add([string]$target.MonitorPath)
                    $policyEdids.Add($(if ($target.Edid) { [BitConverter]::ToString([byte[]]$target.Edid).Replace('-','') } else { '' }))
                }
            }
            foreach ($warning in $current.Warnings) { $modeWarnings.Add([string]$warning) }
        }
    } catch {
        $protectedSources = @('*')
        $modeWarnings.Add('The pre-install display mode could not be restored: ' + $_.Exception.Message)
    }

    $result = $null
    $applyError = $null
    try {
        Initialize-TaC9NvidiaDisplayTuner
        [TaC9.Gpu.NvidiaDisplayTuner]::SetPreservedRefreshSources([string[]]$protectedSources)
        [TaC9.Gpu.NvidiaDisplayTuner]::SetCustomScalingSources([string[]]$customSources, [string[]]$protectedSources)
        [TaC9.Gpu.NvidiaControlPanelUserSettings]::SetScalingOverrideTargets($policySources.ToArray(), $policyPaths.ToArray(), $policyEdids.ToArray(), [string[]]$customSources, [string[]]$protectedSources)
        $result = [TaC9.Gpu.NvidiaDisplayTuner]::Apply((Get-TaC9NvidiaDisplayBackupRoot), $effectiveDryRun)
    } catch { $applyError = $_ }

    # Scaling and output-color operations may change the active mode. Restore
    # custom modes last, then report actual readback rather than an earlier SET.
    try {
        $final = Restore-TaC9InstallDisplayModes -DryRun $effectiveDryRun -CustomOnly $true
        if ($final) {
            foreach ($warning in $final.Warnings) { $modeWarnings.Add([string]$warning) }
            foreach ($line in $final.Applied) { Write-TaC9AutoLog ('DISPLAY MODE: ' + [string]$line) }
            if (-not $effectiveDryRun -and $result) {
                foreach ($display in $result.Displays) {
                    $source = @($final.Sources | Where-Object { $_.DeviceName -ieq $display.DeviceName })
                    if ($source.Count -ne 1 -or $source[0].Width -le 0 -or $source[0].Height -le 0 -or $source[0].Hz -le 0) { continue }
                    $actual = $source[0]
                    $wasProtected = $protectedSources -icontains $display.DeviceName
                    if (-not $wasProtected -and ($display.Width -ne $actual.Width -or $display.Height -ne $actual.Height -or [Math]::Abs([double]$display.RefreshAfter - [double]$actual.Hz) -gt 1.0)) {
                        $display.Warnings.Add('The final display mode changed during monitor setup. The active mode is shown below.')
                    }
                    $display.Width = [int]$actual.Width
                    $display.Height = [int]$actual.Height
                    $display.RefreshAfter = [int][Math]::Round([double]$actual.Hz)
                    $display.Applied.Add(('Final active mode: {0}x{1} at {2:0.###} Hz.' -f $actual.Width,$actual.Height,[double]$actual.Hz))
                    if ($actual.IsCustom) {
                        if ($actual.Restored -and $actual.CustomDefinitionVerified -and $actual.ModeListed) {
                            $display.Applied.Add('The custom resolution is saved in NVIDIA and its refresh rate is listed in Windows.')
                        } else {
                            $display.Warnings.Add('The active display mode was read, but its saved custom resolution and refresh-rate entry could not be verified.')
                        }
                    }
                }
            }
        }
    } catch { $modeWarnings.Add('The final display mode could not be checked: ' + $_.Exception.Message) }
    try {
        # NVIDIA can rewrite ScalingConfig when a display mode or output color
        # changes. Persist and read back Override after the final mode restore.
        if ($result) { [TaC9.Gpu.NvidiaControlPanelUserSettings]::ApplyFinalScalingOverride($result, $effectiveDryRun) }
    } catch { $modeWarnings.Add('The final scaling override could not be checked: ' + $_.Exception.Message) }
    finally {
        if ('TaC9.Gpu.NvidiaDisplayTuner' -as [type]) {
            [TaC9.Gpu.NvidiaDisplayTuner]::SetPreservedRefreshSources([string[]]@())
            [TaC9.Gpu.NvidiaDisplayTuner]::SetCustomScalingSources([string[]]@(), [string[]]@())
            [TaC9.Gpu.NvidiaControlPanelUserSettings]::SetScalingOverrideTargets([string[]]@(), [string[]]@(), [string[]]@(), [string[]]@(), [string[]]@())
        }
    }
    if ($applyError) {
        foreach ($warning in $modeWarnings) { Write-TaC9AutoLog ('DISPLAY WARNING: ' + [string]$warning) }
        throw $applyError
    }
    foreach ($warning in @($modeWarnings | Select-Object -Unique)) { $result.Warnings.Add([string]$warning) }
    Write-TaC9AutoLog ('NVIDIA display-settings backup: ' + $result.BackupPath)
    foreach ($display in $result.Displays) {
        $prefix = '{0} ({1}x{2})' -f $display.DeviceName,$display.Width,$display.Height
        Write-TaC9AutoLog ('DISPLAY: {0}; refresh {1} -> {2} Hz; output {3} bpc.' -f $prefix,$display.RefreshBefore,$display.RefreshAfter,$display.OutputBitsPerComponent)
        foreach ($line in $display.Applied) { Write-TaC9AutoLog ('DISPLAY OK: ' + $prefix + ': ' + $line) }
        foreach ($line in $display.Warnings) { Write-TaC9AutoLog ('DISPLAY WARNING: ' + $prefix + ': ' + $line) }
    }
    foreach ($record in $result.ScalingOverrides) {
        $selected = if ($record.OverrideEnabled) { 'enabled' } else { 'disabled' }
        $state = if ($effectiveDryRun) { 'would be ' + $selected } elseif ($record.Applied) { $selected } else { 'not verified' }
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

    $matchingProcesses = New-Object System.Collections.Generic.List[object]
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
            $matchingProcesses.Add([pscustomobject]@{ Process=$process; Name=$label; ProcessName=$name }) | Out-Null
        }
    }
    return @($matchingProcesses.ToArray())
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

# Read-only observations for the retained NVCleanstall package builder.
function Initialize-TaC9NvActivityReader {
    if ('TaC9.NvProcessActivity' -as [type]) { return }
    Add-Type -TypeDefinition @'
using System;
using System.Diagnostics;
using System.Runtime.InteropServices;
namespace TaC9 {
    public sealed class NvActivitySample {
        public ulong ReadBytes, WriteBytes;
        public double CpuSeconds;
    }
    public static class NvProcessActivity {
        [StructLayout(LayoutKind.Sequential)]
        private struct Counters {
            public ulong ReadOperations, WriteOperations, OtherOperations;
            public ulong ReadBytes, WriteBytes, OtherBytes;
        }
        [DllImport("kernel32.dll", SetLastError=true)]
        [return: MarshalAs(UnmanagedType.Bool)]
        private static extern bool GetProcessIoCounters(IntPtr process, out Counters counters);
        public static NvActivitySample Read(Process process) {
            try {
                Counters counters;
                if (!GetProcessIoCounters(process.Handle, out counters)) return null;
                process.Refresh();
                return new NvActivitySample { ReadBytes=counters.ReadBytes, WriteBytes=counters.WriteBytes,
                    CpuSeconds=process.TotalProcessorTime.TotalSeconds };
            } catch { return null; }
        }
    }
}
'@ -ErrorAction Stop
}

function Get-TaC9NvActivitySample {
    param([Diagnostics.Process]$Process)
    try {
        Initialize-TaC9NvActivityReader
        return [TaC9.NvProcessActivity]::Read($Process)
    } catch { return $null }
}

function Get-TaC9NvWaitPhase {
    param([string]$AutomationId)
    switch ($AutomationId) {
        'ButtonMinimum' { return [pscustomobject]@{ Key='COMPONENTS'; Title='Loading NVIDIA driver components'; Minimum=20; Maximum=21 } }
        'DisableInstallerTelemetry' { return [pscustomobject]@{ Key='PACKAGE'; Title='Downloading / extracting NVIDIA package'; Minimum=22; Maximum=31 } }
        'ShowInFolder' { return [pscustomobject]@{ Key='FINALIZE'; Title='Finalizing clean NVIDIA package'; Minimum=32; Maximum=38 } }
    }
    return $null
}

function ConvertTo-TaC9NvRangePercent {
    param([double]$Minimum, [double]$Maximum, [double]$Value)
    foreach ($number in @($Minimum,$Maximum,$Value)) {
        if ([double]::IsNaN($number) -or [double]::IsInfinity($number)) { return $null }
    }
    if ($Maximum -le $Minimum -or $Value -lt $Minimum -or $Value -gt $Maximum) { return $null }
    return [Math]::Round(100 * (($Value - $Minimum) / ($Maximum - $Minimum)), 1)
}

function Get-TaC9NvObservedProgress {
    param([System.Windows.Automation.AutomationElement]$Root)
    $percent = $null
    $messages = New-Object 'System.Collections.Generic.List[string]'
    if ($Root) {
        try {
            $condition = New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::ControlTypeProperty,[System.Windows.Automation.ControlType]::ProgressBar)
            $bars = $Root.FindAll([System.Windows.Automation.TreeScope]::Descendants,$condition)
            # Multiple bars may represent different tasks; do not guess an aggregate.
            if ($bars.Count -eq 1) {
                $pattern = $null
                if ($bars[0].TryGetCurrentPattern([System.Windows.Automation.RangeValuePattern]::Pattern,[ref]$pattern)) {
                    $range = $pattern.Current
                    $percent = ConvertTo-TaC9NvRangePercent $range.Minimum $range.Maximum $range.Value
                }
            }
            $condition = New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::ControlTypeProperty,[System.Windows.Automation.ControlType]::Text)
            $labels = $Root.FindAll([System.Windows.Automation.TreeScope]::Descendants,$condition)
            foreach ($label in $labels) {
                $text = ([string]$label.Current.Name -replace '[\r\n|]+',' ').Trim()
                if ($text.Length -gt 0 -and $text.Length -le 220 -and
                    $text -match '(?i)download(?:ing)?|extract(?:ing|ion)?|preparing|building|copying|\b[KMGT]i?B\s*/\s*s\b' -and
                    -not $messages.Contains($text)) {
                    $messages.Add($text)
                    if ($messages.Count -ge 2) { break }
                }
            }
        } catch { }
    }
    return [pscustomobject]@{ Percent=$percent; Text=($messages -join ' - ') }
}

function New-TaC9NvProgressState {
    param([object]$Phase)
    return [pscustomobject]@{ Percent=[int]$Phase.Minimum; LastActivity=0.0; LastObservation=''; PreviousSample=$null; PreviousElapsed=0.0 }
}

function Get-TaC9NvProgressUpdate {
    param([object]$Phase, [object]$State, [object]$Observation, [object]$Sample, [double]$ElapsedSeconds)
    $parts = New-Object 'System.Collections.Generic.List[string]'
    $parts.Add($Phase.Title)
    $activity = $false
    $observedPercent = $Observation.Percent
    if ($null -ne $observedPercent) {
        $valid = ConvertTo-TaC9NvRangePercent 0 100 ([double]$observedPercent)
        if ($null -ne $valid) {
            $State.Percent = [Math]::Max($State.Percent, [int][Math]::Floor($Phase.Minimum + ($valid / 100) * ($Phase.Maximum - $Phase.Minimum)))
            $parts.Add(('Tool step: {0:0.0}%' -f $valid))
        } else { $observedPercent = $null }
    }
    if ($null -eq $observedPercent) { $parts.Add('Tool percentage unavailable') }
    if (-not [string]::IsNullOrWhiteSpace($Observation.Text)) { $parts.Add([string]$Observation.Text) }
    $signature = [string]$observedPercent + ':' + [string]$Observation.Text
    if ($signature -ne $State.LastObservation) { $activity = $true }
    $State.LastObservation = $signature
    $interval = $ElapsedSeconds - $State.PreviousElapsed
    if ($Sample -and $State.PreviousSample -and $interval -gt 0) {
        $read = [Math]::Max(0, [double]$Sample.ReadBytes - [double]$State.PreviousSample.ReadBytes)
        $write = [Math]::Max(0, [double]$Sample.WriteBytes - [double]$State.PreviousSample.WriteBytes)
        $cpu = [Math]::Max(0, [double]$Sample.CpuSeconds - [double]$State.PreviousSample.CpuSeconds)
        # Process I/O includes disk/device/network traffic; it is not download speed.
        $parts.Add(('Process I/O read {0:0.00} MiB/s, write {1:0.00} MiB/s' -f ($read / $interval / 1MB),($write / $interval / 1MB)))
        if ($read -gt 0 -or $write -gt 0 -or $cpu -gt 0.02) { $activity = $true }
        if ($activity) { $parts.Add('Activity observed') }
        elseif ($ElapsedSeconds - $State.LastActivity -ge 60) {
            $parts.Add(('No new activity observed for {0:0}s; waiting on NVCleanstall. Check the connection if this continues' -f ($ElapsedSeconds - $State.LastActivity)))
        } else { $parts.Add('Waiting on NVCleanstall') }
    } elseif (-not $Sample) { $parts.Add('Process activity unavailable; waiting on NVCleanstall') }
    else { $parts.Add('Sampling process activity') }
    if ($activity) { $State.LastActivity = $ElapsedSeconds }
    $State.PreviousSample = $Sample
    $State.PreviousElapsed = $ElapsedSeconds
    $parts.Add(('Elapsed {0:mm\:ss}' -f [TimeSpan]::FromSeconds($ElapsedSeconds)))
    return [pscustomobject]@{ Percent=[Math]::Min($Phase.Maximum,$State.Percent); Stage=$Phase.Title;
        Detail=('NVCleanstall ' + $Phase.Key + ': ' + ($parts -join ' | ')) }
}

function Wait-TaC9NvControl {
    param(
        [Parameter(Mandatory=$true)][Diagnostics.Process]$Process,
        [string]$AutomationId,
        [string]$Name,
        [int]$TimeoutSeconds = 900,
        [string]$WaitingText = 'Waiting for NVCleanstall...'
    )
    $timer = [Diagnostics.Stopwatch]::StartNew()
    $lastUiUpdate = -10.0
    $lastLogUpdate = -30.0
    $phase = Get-TaC9NvWaitPhase $AutomationId
    $state = if ($phase) { New-TaC9NvProgressState $phase } else { $null }
    $lastDetail = $WaitingText
    try {
        while ($timer.Elapsed.TotalSeconds -lt $TimeoutSeconds) {
            $root = Get-TaC9NvRoot $Process
            if ($root) {
                Assert-TaC9NvNoError -Root $root
                $found = Find-TaC9NvControl -Root $root -AutomationId $AutomationId -Name $Name
                if ($found -and $found.Current.IsEnabled) { return $found }
            }
            $elapsed = $timer.Elapsed.TotalSeconds
            if ($elapsed - $lastUiUpdate -ge 1) {
                if ($phase) {
                    $observation = Get-TaC9NvObservedProgress -Root $root
                    $sample = Get-TaC9NvActivitySample -Process $Process
                    $update = Get-TaC9NvProgressUpdate $phase $state $observation $sample $elapsed
                    $lastDetail = $update.Detail
                    Set-TaC9AutoUiStatus -Text $update.Detail -Percent $update.Percent -Stage $update.Stage
                    if ($elapsed - $lastLogUpdate -ge 15) {
                        Write-TaC9AutoLog $update.Detail
                        $lastLogUpdate = $elapsed
                    }
                } else { Set-TaC9AutoUiStatus $WaitingText }
                $lastUiUpdate = $elapsed
            }
            [System.Windows.Forms.Application]::DoEvents()
            Start-Sleep -Milliseconds 250
        }
        throw "Timed out waiting for NVCleanstall control '$AutomationId$Name'. Last activity: $lastDetail. DDU and driver installation have not started in this package-build stage."
    } catch {
        if ($phase) { Write-TaC9AutoLog ('NVCleanstall wait stopped: ' + $_.Exception.Message + ' Last observation: ' + $lastDetail) }
        throw
    } finally { $timer.Stop() }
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

# DDU 18.1.5.7 loads CommonApplicationData\DisplayDriverUninstaller\Settings.xml
# before the portable Settings\Settings.xml, then sets UseRoamingConfig from
# the file it loaded. Do not infer the effective file from that XML checkbox.
# Verified against Wagnard/display-drivers-uninstaller commit
# ef48ce6a0571019b73a226e18eb2ab131d3a6a48: AppPaths.vb and AppSettings.vb.
# PreventWinUpdate is also a DDU UI reflection of Windows driver-search state;
# verifying XML alone does not prove Windows Update is currently blocked.
# The Suite's separately owned temporary update pause remains responsible for
# that protection. This helper does not change Windows registry settings.

function Get-TaC9AutoDduManagedSettingNames {
    @('RemoveNvidiaDirs','RemoveGFE','RemoveNVBROADCAST','RemoveNVCP','SaveLogs','PreventWinUpdate')
}

function Get-TaC9AutoDduRoamingSettingsPath {
    $common = [Environment]::GetFolderPath([Environment+SpecialFolder]::CommonApplicationData)
    if ([string]::IsNullOrWhiteSpace($common)) { throw 'The DDU shared settings location could not be determined.' }
    Join-Path $common 'DisplayDriverUninstaller\Settings.xml'
}

function Get-TaC9AutoDduEffectiveSettingsPath {
    param([Parameter(Mandatory=$true)][string]$ExecutablePath)
    $roaming = Get-TaC9AutoDduRoamingSettingsPath
    # Inspect with Get-Item rather than silently treating access denied as absent.
    $readError=@()
    $item = Get-Item -LiteralPath $roaming -Force -ErrorAction SilentlyContinue -ErrorVariable readError
    if ($readError -and @($readError | Where-Object { $_.CategoryInfo.Category -ne 'ObjectNotFound' }).Count) {
        throw 'The DDU shared settings location could not be inspected.'
    }
    if ($item) {
        if ($item.PSIsContainer) { throw 'The DDU shared settings path is a directory, not a settings file.' }
        return $item.FullName
    }
    $portable = Join-Path (Split-Path -Parent ([IO.Path]::GetFullPath($ExecutablePath))) 'settings\Settings.xml'
    $item = Get-Item -LiteralPath $portable -Force -ErrorAction Stop
    if ($item.PSIsContainer) { throw 'The DDU portable settings path is a directory, not a settings file.' }
    return $item.FullName
}

function Read-TaC9AutoDduSettingsFile {
    param([Parameter(Mandatory=$true)][string]$Path)
    $attributes = [IO.File]::GetAttributes($Path)
    if (($attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) { throw 'DDU settings cannot be a file link.' }
    $bytes = [IO.File]::ReadAllBytes($Path)
    if ($bytes.Length -gt 1048576) { throw 'The DDU settings file is unexpectedly large.' }
    $stream = $null; $reader = $null
    try {
        $stream = [IO.MemoryStream]::new($bytes, $false)
        $options = [Xml.XmlReaderSettings]::new()
        $options.DtdProcessing = [Xml.DtdProcessing]::Prohibit
        $options.XmlResolver = $null
        $reader = [Xml.XmlReader]::Create($stream, $options)
        $document = [Xml.XmlDocument]::new()
        $document.PreserveWhitespace = $true
        $document.XmlResolver = $null
        $document.Load($reader)
    } finally {
        if ($reader) { $reader.Dispose() }
        if ($stream) { $stream.Dispose() }
    }
    $root = $document.DocumentElement
    if (-not $root -or $root.Name -ine 'DisplayDriverUninstaller' -or $root.NamespaceURI) { throw 'The DDU settings root is not recognized.' }
    $versions = @($root.Attributes | Where-Object Name -ieq 'Version')
    $version=$null
    if ($versions.Count -ne 1 -or [string]$versions[0].Value -notmatch '^\d+\.\d+\.\d+\.\d+$' -or -not [version]::TryParse([string]$versions[0].Value,[ref]$version)) { throw 'The DDU settings version is missing or invalid.' }
    $children = @($root.ChildNodes | Where-Object NodeType -eq ([Xml.XmlNodeType]::Element))
    if ($children.Count -ne 1 -or $children[0].Name -ine 'Settings' -or $children[0].NamespaceURI) { throw 'The DDU settings layout is not recognized.' }
    $settings = $children[0]
    $names = @{}
    foreach ($node in @($settings.ChildNodes | Where-Object NodeType -eq ([Xml.XmlNodeType]::Element))) {
        if ($node.NamespaceURI -or $names.ContainsKey($node.Name) -or @($node.ChildNodes | Where-Object NodeType -eq ([Xml.XmlNodeType]::Element)).Count) {
            throw 'The DDU settings contain duplicate, nested, or namespaced entries.'
        }
        $names[$node.Name] = $node
    }
    [pscustomobject]@{ Path=$Path; Bytes=$bytes; Document=$document; Settings=$settings; Entries=$names; Attributes=$attributes }
}

function Assert-TaC9AutoDduManagedSettings {
    param([Parameter(Mandatory=$true)]$SettingsFile)
    foreach ($name in Get-TaC9AutoDduManagedSettingNames) {
        $entry = $SettingsFile.Entries[$name]
        if (-not $entry -or ([string]$entry.InnerText).Trim() -ine 'True') { throw ('DDU did not retain the required setting: ' + $name + '.') }
    }
}

function Save-TaC9AutoDduSettingsFile {
    param([Parameter(Mandatory=$true)]$SettingsFile)
    if (($SettingsFile.Attributes -band [IO.FileAttributes]::ReadOnly) -ne 0) { throw 'The DDU settings file is read-only.' }
    $path = [string]$SettingsFile.Path
    $temporary = $path + '.tac9-' + [guid]::NewGuid().ToString('N') + '.tmp'
    $writer = $null
    try {
        $options = [Xml.XmlWriterSettings]::new()
        $options.Encoding = [Text.UTF8Encoding]::new($false)
        $options.Indent = $false
        $options.NewLineHandling = [Xml.NewLineHandling]::None
        $writer = [Xml.XmlWriter]::Create($temporary, $options)
        $SettingsFile.Document.Save($writer)
        $writer.Dispose(); $writer = $null
        Assert-TaC9AutoDduManagedSettings (Read-TaC9AutoDduSettingsFile $temporary)
        $current = [IO.File]::ReadAllBytes($path)
        if ([Convert]::ToBase64String($current) -cne [Convert]::ToBase64String([byte[]]$SettingsFile.Bytes)) {
            throw 'DDU settings changed while they were being prepared. Close DDU and try again.'
        }
        # Replace an existing file atomically; never truncate it in place or
        # fall back to a non-atomic overwrite when permissions prevent repair.
        [IO.File]::Replace($temporary, $path, [NullString]::Value)
    } finally {
        if ($writer) { $writer.Dispose() }
        if ([IO.File]::Exists($temporary)) { [IO.File]::Delete($temporary) }
    }
}

function Confirm-TaC9AutoDduNvidiaRemovalSettings {
    try {
        $path = Get-TaC9AutoDduEffectiveSettingsPath -ExecutablePath $DduExe
        $file = Read-TaC9AutoDduSettingsFile -Path $path
        $changed = [Collections.Generic.List[string]]::new()
        foreach ($name in Get-TaC9AutoDduManagedSettingNames) {
            $node = $file.Entries[$name]
            if (-not $node) {
                $node = $file.Document.CreateElement($name)
                $null = $file.Settings.AppendChild($node)
                $file.Entries[$name] = $node
            }
            if ([string]$node.InnerText -cne 'True') {
                $node.InnerText = 'True'
                $changed.Add($name)
            }
        }
        if ($changed.Count) { Save-TaC9AutoDduSettingsFile -SettingsFile $file }
        # Always reread the effective file, including the no-change case.
        $effectivePath = Get-TaC9AutoDduEffectiveSettingsPath -ExecutablePath $DduExe
        if (-not [string]::Equals($path, $effectivePath, [StringComparison]::OrdinalIgnoreCase)) { throw 'The effective DDU settings location changed during preparation.' }
        Assert-TaC9AutoDduManagedSettings (Read-TaC9AutoDduSettingsFile -Path $path)
        if ($changed.Count) { Write-TaC9AutoLog ('DDU SETTINGS PREPARED: ' + ($changed -join ', ') + '=True in ' + $path + '. Unrelated options were preserved.') }
        Write-TaC9AutoLog ('DDU SETTINGS VERIFIED: ' + ((Get-TaC9AutoDduManagedSettingNames) -join '=True; ') + '=True. Effective settings: ' + $path + '. Windows Update protection is handled separately by this run.')
        return $true
    } catch {
        throw ('DDU settings could not be prepared and verified: ' + $_.Exception.Message + ' No cleanup was started.')
    }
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
    Assert-TaC9GpuInstallReady
    if ($script:TaC9DriverOnly61742) { Assert-TaC9DriverOnlyPackage -Folder $DebloatGpuFolder -State (Read-TaC9AutoState) }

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
    Save-TaC9InstallDisplayModes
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
    Assert-TaC9GpuInstallReady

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
    $result | Add-Member -NotePropertyName OpenGlSelectionSkipped -NotePropertyValue ([bool]$controlPanelSettings.OpenGlSelectionSkipped) -Force
    $result | Add-Member -NotePropertyName Advanced3DPreview -NotePropertyValue $controlPanelSettings.Advanced3DPreview -Force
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
        if ($script:TaC9DriverOnly61742) { Assert-TaC9DriverOnlyPackage -Folder $DebloatGpuFolder -State $state }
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
            "Preparing DDU settings for NVIDIA cleanup. Cleanup starts only after configuration is verified."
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
    Assert-TaC9GpuInstallReady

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

        if ($script:TaC9DriverOnly61742) { Complete-TaC9DriverOnlyInstall -State $state; return }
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

function Get-TaC9CompatibleDriverChoices {
    param([string[]]$Names, [string]$Platform)
    $choices = foreach ($name in @($Names | Select-Object -Unique)) {
        try { Get-TaC9NvLatestWhqlGameReadyDriver -PackageNames @($name) -Platform $Platform } catch { }
    }
    return @($choices | Sort-Object @{Expression={ [version]$_.Version }; Descending=$true})
}

# The notice is an exact-version request. Bind it to the verified hardware
# selection from this run, then re-read the final package before launching DDU.
function Assert-TaC9DriverOnlyPackage {
    param([Parameter(Mandatory)][string]$Folder, [Parameter(Mandatory)][object]$State)
    $selection = $script:TaC9DriverOnlySelection
    if (-not $selection -or $selection.Version -cne '617.42' -or $State.SelectedDriverVersion -cne '617.42' -or
        $State.SelectedDriverPackage -cne $selection.PackageName -or $State.SelectedDriverPlatform -cne $selection.Platform -or
        -not $State.PackageReady -or -not $State.NvCleanstallPackageVerified -or -not (Test-TaC9AutoVerifiedGameReadyState $State)) {
        throw 'The selected package does not match Game Ready 617.42 WHQL for this GPU. DDU was not started.'
    }
    $verified = Confirm-TaC9NvGameReadyPackage -Folder $Folder -Selection $selection
    if ($verified.Version -cne '617.42' -or -not $verified.MatchingInfFiles.Count) {
        throw 'The downloaded package is missing the requested 617.42 driver. DDU was not started.'
    }
    foreach ($inf in $verified.MatchingInfFiles) {
        $path = Join-Path (Join-Path $Folder 'Display.Driver') $inf
        $versions = @(Select-String -LiteralPath $path -Pattern '^\s*DriverVer\s*=' -ErrorAction Stop)
        if ($versions.Count -ne 1 -or $versions[0].Line -notmatch '^\s*DriverVer\s*=\s*[^,]+,\s*32\.0\.16\.1742\s*(?:;.*)?$') {
            throw "The display driver in $inf could not be verified as 617.42. DDU was not started."
        }
    }
    Write-TaC9AutoLog 'Verified the 617.42 Game Ready package and matching display INF versions before DDU.'
}

function Complete-TaC9DriverOnlyInstall {
    param([Parameter(Mandatory)][object]$State)
    # Preserve the user's modes after DDU, without any adaptive tuning,
    # Control Panel overrides, NPI import or per-game settings.
    $warnings = @($script:TaC9InstallDisplayCaptureWarnings)
    try {
        $restored = Restore-TaC9InstallDisplayModes -DryRun $false -CustomOnly $false
        if ($restored) { $warnings += @($restored.Warnings) }
    } catch {
        $warnings += 'Some original display modes could not be restored. ' + $_.Exception.Message
    }
    $State.DisplaySettingsWarnings = $warnings
    $State.DriverAfter = Get-TaC9AutoCurrentDriverVersion
    if ($State.SelectedDriverVersion -cne '617.42' -or $State.DriverAfter -cne '32.0.16.1742') {
        throw 'Windows did not confirm NVIDIA driver 617.42 at the final check.'
    }
    $State.Status = if (@(Get-TaC9GpuCompletionWarnings $State).Count) { 'CompletedWithWarnings' } else { 'Completed' }
    $State.Stage = 'Completed'
    $State.LastError = $null
    $State.CompletedUtc = (Get-Date).ToUniversalTime().ToString('o')
    Save-TaC9AutoState $State
    Set-TaC9AutoUiStatus 'NVIDIA driver 617.42 verified. Restart Windows normally when convenient.' 100
    Write-TaC9AutoLog 'Completed driver-only installation of 617.42. Profile import and display tuning skipped.'
}

function Select-TaC9SavedDriverChoice {
    param([Parameter(Mandatory)][object[]]$Choices,[Parameter(Mandatory)][string]$Version)
    if ($Version -notmatch '^\d{3}\.\d{2}$') { throw 'The saved NVIDIA driver version is invalid.' }
    $matches=@($Choices | Where-Object { [string]$_.Version -ceq $Version })
    if ($matches.Count -ne 1) { throw "The previous driver $Version is not uniquely available in the compatible driver list. DDU has not been started." }
    $matches[0]
}

function Show-TaC9DriverVersionPicker {
    param([object[]]$Choices, [string]$GpuName)
    if (!$Choices.Count) { throw 'No compatible Game Ready drivers are available.' }
    $dialog = New-Object Windows.Forms.Form
    try {
        $dialog.Text = 'TaC9 - Choose Game Ready Driver'
        $dialog.StartPosition = 'CenterScreen'
        $dialog.Size = New-Object Drawing.Size(760, 520)
        $dialog.MinimumSize = New-Object Drawing.Size(540, 360)
        $dialog.AutoScaleMode = 'Dpi'
        $dialog.Font = New-Object Drawing.Font('Segoe UI', 11)
        $dialog.BackColor = [Drawing.Color]::FromArgb(10, 14, 18)
        $dialog.ForeColor = [Drawing.Color]::Gainsboro
        $dialog.MinimizeBox = $false
        $dialog.TopMost = $true
        $layout = New-Object Windows.Forms.TableLayoutPanel
        $layout.Dock = 'Fill'; $layout.Padding = New-Object Windows.Forms.Padding(16)
        $layout.ColumnCount = 1; $layout.RowCount = 3
        [void]$layout.RowStyles.Add((New-Object Windows.Forms.RowStyle('AutoSize')))
        [void]$layout.RowStyles.Add((New-Object Windows.Forms.RowStyle('Percent', 100)))
        [void]$layout.RowStyles.Add((New-Object Windows.Forms.RowStyle('AutoSize')))
        $label = New-Object Windows.Forms.Label
        $label.Text = $GpuName + ' - Game Ready / WHQL'
        $label.AutoSize = $true; $label.Dock = 'Fill'; $label.Padding = New-Object Windows.Forms.Padding(0,0,0,12)
        $list = New-Object Windows.Forms.ListBox
        $list.Dock = 'Fill'; $list.IntegralHeight = $false
        $list.BackColor = [Drawing.Color]::FromArgb(18, 24, 29); $list.ForeColor = [Drawing.Color]::White
        $list.HorizontalScrollbar = $true
        foreach ($choice in $Choices) { [void]$list.Items.Add($choice.PackageName) }
        $list.SelectedIndex = 0
        $buttons = New-Object Windows.Forms.FlowLayoutPanel
        $buttons.Dock = 'Fill'; $buttons.AutoSize = $true; $buttons.FlowDirection = 'RightToLeft'
        $install = New-Object Windows.Forms.Button
        $install.Text = 'Use selected driver'; $install.AutoSize = $true; $install.DialogResult = 'OK'
        $cancel = New-Object Windows.Forms.Button
        $cancel.Text = 'Cancel'; $cancel.AutoSize = $true; $cancel.DialogResult = 'Cancel'
        $suiteTheme = Get-Variable -Name TaC9DriverPickerTheme -Scope Script -ValueOnly -ErrorAction SilentlyContinue
        if ($suiteTheme -ceq 'christmas' -and -not [Windows.Forms.SystemInformation]::HighContrast) {
            $dialog.BackColor = [Drawing.ColorTranslator]::FromHtml('#0b1712')
            $dialog.ForeColor = [Drawing.ColorTranslator]::FromHtml('#fff3dd')
            $dialog.ShowIcon = $false
            $label.ForeColor = [Drawing.ColorTranslator]::FromHtml('#e6c992')
            $list.BackColor = [Drawing.ColorTranslator]::FromHtml('#11271d')
            $list.ForeColor = $dialog.ForeColor
            $list.BorderStyle = 'FixedSingle'
            $list.DrawMode = 'OwnerDrawFixed'
            $list.ItemHeight = $list.Font.Height + 6
            $list.HorizontalExtent = ($Choices | ForEach-Object {
                [Windows.Forms.TextRenderer]::MeasureText($_.PackageName, $list.Font).Width + 12
            } | Measure-Object -Maximum).Maximum
            $list.Add_DrawItem({
                param($control, $row)
                if ($row.Index -lt 0) { return }
                $background = $control.BackColor
                if (($row.State -band [Windows.Forms.DrawItemState]::Selected) -ne 0) {
                    $background = [Drawing.ColorTranslator]::FromHtml('#723344')
                }
                $brush = New-Object Drawing.SolidBrush($background)
                try { $row.Graphics.FillRectangle($brush, $row.Bounds) } finally { $brush.Dispose() }
                $bounds = $row.Bounds
                $bounds.X += 4
                [Windows.Forms.TextRenderer]::DrawText($row.Graphics, [string]$control.Items[$row.Index], $control.Font,
                    $bounds, $control.ForeColor, [Windows.Forms.TextFormatFlags]'Left,VerticalCenter,NoPrefix,SingleLine')
                $row.DrawFocusRectangle()
            })
            foreach ($button in @($install,$cancel)) {
                $button.FlatStyle = 'Flat'
                $button.ForeColor = $dialog.ForeColor
                $button.FlatAppearance.BorderColor = [Drawing.ColorTranslator]::FromHtml('#917b55')
            }
            $install.BackColor = [Drawing.ColorTranslator]::FromHtml('#5c2635')
            $cancel.BackColor = [Drawing.ColorTranslator]::FromHtml('#1b392b')
        }
        $buttons.Controls.Add($install); $buttons.Controls.Add($cancel)
        $layout.Controls.Add($label,0,0); $layout.Controls.Add($list,0,1); $layout.Controls.Add($buttons,0,2)
        $dialog.Controls.Add($layout); $dialog.AcceptButton = $install; $dialog.CancelButton = $cancel
        if ($dialog.ShowDialog() -ne [Windows.Forms.DialogResult]::OK -or $list.SelectedIndex -lt 0) {
            throw 'Driver selection cancelled. DDU and driver installation were not started.'
        }
        return $Choices[$list.SelectedIndex]
    } finally { $dialog.Dispose() }
}

function Get-TaC9NvSelectionIdentity {
    param([string]$DeviceName)
    # Names can resolve from Basic Display to the model while NVCleanstall loads.
    # Only present NVIDIA display devices may establish package compatibility.
    $devices=@(Get-TaC9PresentNvidiaDisplayDevices | ForEach-Object { ([string]$_).ToUpperInvariant() } | Sort-Object -Unique)
    if (-not $devices.Count) { throw 'The NVIDIA display hardware could not be verified during driver selection.' }
    $codes=@($devices | ForEach-Object { [regex]::Match($_,'^PCI\\VEN_10DE&DEV_([0-9A-F]{4})(?:&|\\|$)').Groups[1].Value } | Sort-Object -Unique)
    if ($codes -contains '') { throw 'An NVIDIA display device reported an invalid PCI identity.' }
    $code=$null
    $explicit=[regex]::Match([string]$DeviceName,'\(([0-9A-Fa-f]{4})\)\s*$')
    if ($explicit.Success) {
        $code=$explicit.Groups[1].Value.ToUpperInvariant()
        if ($codes -cnotcontains $code) { throw 'NVCleanstall selected a GPU device ID that does not match the present NVIDIA display hardware.' }
    } elseif ($codes.Count -eq 1) {
        $code=$codes[0]
    }
    # Different GPU models need an explicit selection; never choose the first
    # generic PnP entry (which could have been an audio or disconnected device).
    [pscustomobject]@{NvidiaDevices=[string[]]$devices;DeviceCode=$code}
}

function Assert-TaC9NvSelectionIdentityUnchanged {
    param([Parameter(Mandatory)][object]$Expected,[Parameter(Mandatory)][object]$Current)
    if ((ConvertTo-Json -InputObject @($Expected.NvidiaDevices) -Compress) -cne (ConvertTo-Json -InputObject @($Current.NvidiaDevices) -Compress)) {
        throw 'The NVIDIA display hardware changed during driver selection.'
    }
    if ($Expected.DeviceCode -and $Current.DeviceCode -and $Expected.DeviceCode -cne $Current.DeviceCode) {
        throw 'The selected NVIDIA GPU device ID changed during driver selection.'
    }
}

function Wait-TaC9NvDriverListReady {
    param([Parameter(Mandatory)][Diagnostics.Process]$Process,[int]$TimeoutSeconds=60)
    $deadline=(Get-Date).AddSeconds($TimeoutSeconds)
    do {
        $root=Get-TaC9NvRoot $Process
        Assert-TaC9NvNoError -Root $root
        $combo=Find-TaC9NvControl -Root $root -AutomationId 'ComboVersion'
        $loading=Get-TaC9NvControlText -Root $root -AutomationId 'ComboVersionLoading'
        if ($combo -and $combo.Current.IsEnabled -and [string]::IsNullOrWhiteSpace($loading)) { return $root }
        Start-Sleep -Milliseconds 500
    } while ((Get-Date) -lt $deadline)
    throw 'The compatible NVIDIA driver list did not finish refreshing. No driver download was started.'
}

function Select-TaC9NvLatestWhqlGameReadyDriver {
    param([Parameter(Mandatory=$true)][Diagnostics.Process]$Process,[int]$TimeoutSeconds = 60)
    [void](Wait-TaC9NvControl -Process $Process -AutomationId 'RadioPickVersion' -TimeoutSeconds 30 -WaitingText 'Loading the compatible NVIDIA driver list...')
    $root = Get-TaC9NvRoot $Process
    Select-TaC9NvRadio -Root $root -AutomationId 'RadioPickVersion'
    # Never let a saved NVCleanstall setting expose drivers for unsupported hardware.
    $showAll = Find-TaC9NvControl -Root $root -AutomationId 'CheckShowAllVersions'
    if (!$showAll) { throw 'The driver compatibility filter could not be verified. No driver was selected.' }
    $toggle = $showAll.GetCurrentPattern([Windows.Automation.TogglePattern]::Pattern)
    if ($toggle.Current.ToggleState -ne [Windows.Automation.ToggleState]::Off) {
        $toggle.Toggle(); Start-Sleep -Milliseconds 750
    }
    if ($toggle.Current.ToggleState -ne [Windows.Automation.ToggleState]::Off) { throw 'NVCleanstall did not enable its hardware compatibility filter.' }
    $initialName = Get-TaC9NvControlText -Root $root -AutomationId 'DeviceName'
    $initialIdentity = Get-TaC9NvSelectionIdentity -DeviceName $initialName
    $deadline = (Get-Date).AddSeconds($TimeoutSeconds)
    $choices = @()
    $identity=$null; $deviceName=$null; $platform=$null
    do {
        $root = Get-TaC9NvRoot $Process
        Assert-TaC9NvNoError -Root $root
        $combo = Find-TaC9NvControl -Root $root -AutomationId 'ComboVersion'
        $loading = Get-TaC9NvControlText -Root $root -AutomationId 'ComboVersionLoading'
        if ($combo -and $combo.Current.IsEnabled -and [string]::IsNullOrWhiteSpace($loading)) {
            $mobile = ([string](Get-TaC9NvControlText -Root $root -AutomationId 'CurrentHardwareMobile')).Trim()
            if ($mobile -match '^(Yes|No)$') {
                $deviceName = Get-TaC9NvControlText -Root $root -AutomationId 'DeviceName'
                $identity = Get-TaC9NvSelectionIdentity -DeviceName $deviceName
                Assert-TaC9NvSelectionIdentityUnchanged -Expected $initialIdentity -Current $identity
                if ($identity.DeviceCode) {
                    $platform = if ($mobile -eq 'Yes') { 'notebook' } else { 'desktop' }
                    $choices = @(Get-TaC9CompatibleDriverChoices -Names @(Get-TaC9NvComboItemNames -Root $root -AutomationId 'ComboVersion') -Platform $platform)
                }
            }
        }
        if (!$choices.Count) { Start-Sleep -Milliseconds 500 }
    } while (!$choices.Count -and (Get-Date) -lt $deadline)
    if (!$choices.Count) { throw 'The NVIDIA device ID, platform, or compatible WHQL Game Ready driver list did not finish loading. No driver was selected.' }
    $choice = $choices[0]
    if ($script:TaC9DriverOnly61742) {
        $target = @($choices | Where-Object { $_.Version -ceq '617.42' })
        if ($target.Count -ne 1) {
            throw 'NVCleanstall did not offer a unique compatible 617.42 WHQL Game Ready driver for this GPU. No alternative was selected and DDU was not started.'
        }
        $choice = $target[0]
    }
    elseif ($script:TaC9RollbackDriverVersion) { $choice=Select-TaC9SavedDriverChoice -Choices $choices -Version $script:TaC9RollbackDriverVersion }
    elseif ($script:TaC9ChooseDriverVersion) { $choice = Show-TaC9DriverVersionPicker -Choices $choices -GpuName $deviceName }
    $root = Wait-TaC9NvDriverListReady -Process $Process -TimeoutSeconds $TimeoutSeconds
    $currentName = Get-TaC9NvControlText -Root $root -AutomationId 'DeviceName'
    $currentIdentity = Get-TaC9NvSelectionIdentity -DeviceName $currentName
    Assert-TaC9NvSelectionIdentityUnchanged -Expected $identity -Current $currentIdentity
    if (-not $currentIdentity.DeviceCode) { throw 'The selected NVIDIA PCI device ID is unavailable. No driver was selected.' }
    $currentMobile = ([string](Get-TaC9NvControlText -Root $root -AutomationId 'CurrentHardwareMobile')).Trim()
    if ($currentMobile -notmatch '^(Yes|No)$' -or $currentMobile -ne $mobile) { throw 'The detected GPU platform changed during driver selection.' }
    $combo = Find-TaC9NvControl -Root $root -AutomationId 'ComboVersion'
    if (-not $combo -or -not $combo.Current.IsEnabled -or -not [string]::IsNullOrWhiteSpace((Get-TaC9NvControlText -Root $root -AutomationId 'ComboVersionLoading'))) { throw 'The compatible NVIDIA driver list is still changing. No driver was selected.' }
    $showAll = Find-TaC9NvControl -Root $root -AutomationId 'CheckShowAllVersions'
    if (!$showAll -or $showAll.GetCurrentPattern([Windows.Automation.TogglePattern]::Pattern).Current.ToggleState -ne [Windows.Automation.ToggleState]::Off) { throw 'The driver compatibility filter changed during selection.' }
    $currentNames = @(Get-TaC9NvComboItemNames -Root $root -AutomationId 'ComboVersion')
    if ($currentNames -notcontains $choice.PackageName) { throw 'The selected driver is no longer in the compatible driver list.' }
    Set-TaC9NvComboValue -Root $root -AutomationId 'ComboVersion' -Value $choice.PackageName
    # Recheck after the combo write as well, before the caller can download.
    $root = Wait-TaC9NvDriverListReady -Process $Process -TimeoutSeconds $TimeoutSeconds
    $finalName = Get-TaC9NvControlText -Root $root -AutomationId 'DeviceName'
    $finalIdentity = Get-TaC9NvSelectionIdentity -DeviceName $finalName
    Assert-TaC9NvSelectionIdentityUnchanged -Expected $identity -Current $finalIdentity
    if (-not $finalIdentity.DeviceCode -or ([string](Get-TaC9NvControlText -Root $root -AutomationId 'CurrentHardwareMobile')).Trim() -ne $mobile) { throw 'The selected NVIDIA device ID or platform could not be confirmed.' }
    $showAll = Find-TaC9NvControl -Root $root -AutomationId 'CheckShowAllVersions'
    if (!$showAll -or $showAll.GetCurrentPattern([Windows.Automation.TogglePattern]::Pattern).Current.ToggleState -ne [Windows.Automation.ToggleState]::Off) { throw 'The driver compatibility filter changed during selection.' }
    if (@(Get-TaC9NvComboItemNames -Root $root -AutomationId 'ComboVersion') -notcontains $choice.PackageName) { throw 'The selected driver is no longer in the compatible driver list.' }
    $combo = Find-TaC9NvControl -Root $root -AutomationId 'ComboVersion'
    $selected = @($combo.GetCurrentPattern([Windows.Automation.SelectionPattern]::Pattern).Current.GetSelection() | ForEach-Object { $_.Current.Name })
    if ($selected -notcontains $choice.PackageName) { throw 'NVCleanstall did not retain the selected driver after its list refreshed.' }
    $deviceName = if ([string]::IsNullOrWhiteSpace($finalName)) { 'NVIDIA display adapter ('+$finalIdentity.DeviceCode+')' } else { $finalName.Trim() }
    $choice | Add-Member -NotePropertyName GpuName -NotePropertyValue $deviceName -Force
    $choice | Add-Member -NotePropertyName DeviceCode -NotePropertyValue $finalIdentity.DeviceCode -Force
    if ($script:TaC9DriverOnly61742) { $script:TaC9DriverOnlySelection = $choice }
    Write-TaC9AutoLog ('Selected compatible Game Ready driver: ' + $choice.PackageName + '; NVIDIA PCI device ID=' + $finalIdentity.DeviceCode + '; GPU=' + $deviceName)
    return $choice
}

function Get-TaC9UpdatePauseNames {
    return @('PauseUpdatesStartTime','PauseUpdatesExpiryTime','PauseQualityUpdatesStartTime','PauseQualityUpdatesEndTime','PauseFeatureUpdatesStartTime','PauseFeatureUpdatesEndTime')
}

function Invoke-TaC9AutoPauseUpdates {
    $statePath = Join-Path (Get-TaC9AutoDataRoot) 'update-pause.json'
    $result = [pscustomobject]@{ OwnsPause=$false; StatePath=$statePath; Reason='No change' }
    if ($env:TAC9_GPU_AUTO_VALIDATE_PACKAGE_ONLY -eq '1' -or $env:TAC9_GPU_AUTO_VALIDATE_MANUAL_DDU_FLOW -eq '1' -or $env:TAC9_GPU_AUTO_VALIDATE_DDU_SELECTION_ONLY -eq '1') {
        $result.Reason = 'Validation mode: Windows Update is unchanged.'
        return $result
    }
    if (Test-Path -LiteralPath $statePath -PathType Leaf) {
        if ($script:TaC9ActivePause -and $script:TaC9ActivePause.OwnsPause) { return $script:TaC9ActivePause }
        # Recover an interrupted run before creating a new ownership record.
        Restore-TaC9AutoUpdatePause ([pscustomobject]@{ OwnsPause=$true; StatePath=$statePath })
    }
    $check = Test-TaC9WindowsUpdateUsable
    if (!$check.Usable) {
        if ($check.Reason -match 'could not be read') { throw ('Windows Update status could not be verified: ' + $check.Reason) }
        $result.Reason = $check.Reason; return $result
    }
    if (Test-TaC9WindowsUpdateAlreadyPaused) { $result.Reason = 'Windows Update was already paused; its existing schedule is preserved.'; return $result }
    $path = 'HKLM:\SOFTWARE\Microsoft\WindowsUpdate\UX\Settings'
    $key = $null
    try { $key = Get-Item -LiteralPath $path -ErrorAction Stop }
    catch { if ($_.CategoryInfo.Category -ne [Management.Automation.ErrorCategory]::ObjectNotFound) { throw } }
    $previous = @(foreach ($name in Get-TaC9UpdatePauseNames) {
        $exists = $false; $value = $null; $kind = 'String'
        if ($key -and $key.GetValueNames() -contains $name) {
            $exists = $true; $value = $key.GetValue($name); $kind = [string]$key.GetValueKind($name)
        }
        [pscustomobject]@{ Name=$name; Exists=$exists; Value=$value; Kind=$kind }
    })
    $start = (Get-Date).ToUniversalTime()
    $saved = [pscustomobject]@{ SchemaVersion=2; OwnsPause=$true; Path=$path; Previous=$previous; CreatedUtc=$start.ToString('o') }
    $temporary = $statePath + '.tmp'
    $saved | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $temporary -Encoding UTF8 -ErrorAction Stop
    Move-Item -LiteralPath $temporary -Destination $statePath -Force -ErrorAction Stop
    $result.OwnsPause = $true
    try {
        New-Item -Path $path -Force -ErrorAction Stop | Out-Null
        foreach ($name in Get-TaC9UpdatePauseNames) {
            $when = if ($name -like '*StartTime') { $start } else { $start.AddDays(7) }
            $value = $when.ToString('yyyy-MM-ddTHH:mm:ssZ')
            New-ItemProperty -Path $path -Name $name -Value $value -PropertyType String -Force -ErrorAction Stop | Out-Null
            if ((Get-ItemPropertyValue -LiteralPath $path -Name $name -ErrorAction Stop) -ne $value) { throw 'Windows Update did not retain the temporary pause.' }
        }
        $result.Reason = 'Windows Update temporarily paused; original settings saved.'
        $script:TaC9ActivePause = $result
        return $result
    } catch {
        $failure = $_
        Restore-TaC9AutoUpdatePause $result
        throw $failure
    }
}

function Restore-TaC9AutoUpdatePause {
    param([object]$PauseResult)
    if (!$PauseResult -or !$PauseResult.OwnsPause) { return }
    $statePath = Join-Path (Get-TaC9AutoDataRoot) 'update-pause.json'
    if ([IO.Path]::GetFullPath([string]$PauseResult.StatePath) -ne [IO.Path]::GetFullPath($statePath)) { throw 'Unrecognized update recovery location.' }
    if (!(Test-Path -LiteralPath $statePath -PathType Leaf)) { return }
    $saved = Get-Content -LiteralPath $statePath -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
    $path = 'HKLM:\SOFTWARE\Microsoft\WindowsUpdate\UX\Settings'
    $names = @(Get-TaC9UpdatePauseNames)
    if (!$saved.OwnsPause -or $saved.Path -ne $path -or @($saved.Previous).Count -ne $names.Count -or
        @($saved.Previous.Name | Select-Object -Unique).Count -ne $names.Count -or
        @($saved.Previous | Where-Object { $_.Name -notin $names }).Count) { throw 'Invalid Windows Update recovery record; no registry data was restored.' }
    foreach ($entry in $saved.Previous) {
        if ($entry.Exists) {
            $kind = if ($entry.Kind) { [string]$entry.Kind } else { 'String' }
            New-ItemProperty -Path $path -Name $entry.Name -Value $entry.Value -PropertyType $kind -Force -ErrorAction Stop | Out-Null
            $actual = Get-ItemPropertyValue -LiteralPath $path -Name $entry.Name -ErrorAction Stop
            if (($actual | ConvertTo-Json -Compress) -ne ($entry.Value | ConvertTo-Json -Compress)) { throw 'Windows Update restoration could not be verified.' }
        } else {
            $key = Get-Item -LiteralPath $path -ErrorAction SilentlyContinue
            if ($key -and $key.GetValueNames() -contains $entry.Name) { Remove-ItemProperty -LiteralPath $path -Name $entry.Name -Force -ErrorAction Stop }
        }
    }
    Remove-Item -LiteralPath $statePath -Force -ErrorAction Stop
    $script:TaC9ActivePause = $null
    Write-TaC9AutoLog 'Restored the original Windows Update pause state.'
}

# Capture only: this file contains no driver installation, deletion, profile
# import, display setter, or restart commands. Integrity is not restorability.
function Write-TaC9GpuBackupJson {
    param([Parameter(Mandatory)][string]$Path,[Parameter(Mandatory)]$Value)
    $temporary = $Path + '.' + [guid]::NewGuid().ToString('N') + '.tmp'
    $bytes=[Text.UTF8Encoding]::new($false).GetBytes(($Value | ConvertTo-Json -Depth 32))
    try {
        $stream=[IO.File]::Open($temporary,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
        try { $stream.Write($bytes,0,$bytes.Length);$stream.Flush($true) } finally { $stream.Dispose() }
        if ([IO.File]::Exists($Path)) { [IO.File]::Replace($temporary,$Path,[NullString]::Value) }
        else { [IO.File]::Move($temporary,$Path) }
    } finally { if ([IO.File]::Exists($temporary)) { [IO.File]::Delete($temporary) } }
}

function Assert-TaC9GpuDriverReplacementIdle {
    if (@(Get-Process -Name 'Display Driver Uninstaller','NVCleanstall*','setup' -ErrorAction SilentlyContinue).Count) {
        throw 'Close DDU, NVCleanstall, or the running driver installer before replacing the saved driver record.'
    }
}

function Assert-TaC9GpuDriverRecordRetirementIdentity {
    param([Parameter(Mandatory)][string]$BackupPath)
    $manifestPath=Join-Path $BackupPath 'manifest.json'
    $null=[TaC9.GpuBackupFileApi]::PlainPath($manifestPath)
    $manifest=Get-Content -LiteralPath $manifestPath -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
    if ($manifest.scope -cne 'PreviousDriverVersion') { return }
    $entries=@($manifest.files)
    if ($manifest.schemaVersion -ne 1 -or $manifest.id -cne (Split-Path $BackupPath -Leaf) -or $manifest.status -cne 'CapturedPartial' -or $manifest.canRestore -ne $false -or
        $entries.Count -ne 1 -or $entries[0].path -cne 'inventory.json' -or $entries[0].sha256 -notmatch '^[A-Fa-f0-9]{64}$') {
        throw 'The previous driver record is invalid. Its files were preserved.'
    }
    $inventoryPath=Join-Path $BackupPath 'payload\inventory.json'
    $null=[TaC9.GpuBackupFileApi]::PlainPath($inventoryPath)
    if ((Get-Item -LiteralPath $inventoryPath -ErrorAction Stop).Length -ne [long]$entries[0].bytes -or
        (Get-FileHash -LiteralPath $inventoryPath -Algorithm SHA256 -ErrorAction Stop).Hash -cne $entries[0].sha256) {
        throw 'The previous driver record changed. Its files were preserved.'
    }
    $null=Assert-TaC9GpuRecoveryOwner $BackupPath
    Assert-TaC9GpuRecoveryFiles $BackupPath
    # Extra legacy files are never used to identify or restore this driver.
    # They can be retired only after a verified replacement is durably recorded.
}

function Assert-TaC9GpuCheckpointRetirementAllowed {
    param([Parameter(Mandatory)][string]$BackupPath,[switch]$PublicDriverReplacement)
    if ($PublicDriverReplacement) { Assert-TaC9GpuDriverReplacementIdle }
    $recoveryComplete=$false
    $operationPath=Join-Path $BackupPath 'recovery-operation.json'
    $receiptPath=Join-Path $BackupPath 'recovery-step-results.json'
    $componentRecovery=@('application-folders-restore.json','driver-restore.json','companion-restore.json' | Where-Object { Test-Path -LiteralPath (Join-Path $BackupPath $_) }).Count -gt 0
    if ((-not $PublicDriverReplacement -or $componentRecovery) -and (Test-Path -LiteralPath $operationPath) -and (Test-Path -LiteralPath $receiptPath)) {
        $operation=Get-Content -LiteralPath $operationPath -Raw -ErrorAction Stop | ConvertFrom-Json
        $receipts=Get-Content -LiteralPath $receiptPath -Raw -ErrorAction Stop | ConvertFrom-Json
        $verified=@($receipts.steps | Where-Object stage -EQ 'VerifyingRestore')
        $recoveryComplete=$operation.stage -eq 'Completed' -and $operation.schemaVersion -eq 1 -and $receipts.schemaVersion -eq 1 -and $receipts.operationId -ceq $operation.operationId -and $verified.Count -eq 1 -and $verified[0].result.verified -eq $true -and $verified[0].revision -eq ($operation.revision-1)
    }
    foreach ($name in @('application-folders-restore.json','driver-restore.json','companion-restore.json','recovery-operation.json')) {
        $path=Join-Path $BackupPath $name
        if (-not (Test-Path -LiteralPath $path)) { continue }
        # Install journals are obsolete in the public version-only workflow.
        # Their status or readability cannot lock a verified driver record.
        # Explicit component-recovery data below retains its private safeguards.
        if ($PublicDriverReplacement -and $name -eq 'recovery-operation.json') { continue }
        $journal=Get-Content -LiteralPath $path -Raw -ErrorAction Stop | ConvertFrom-Json
        # Component completion alone is not proof that recovery was successful.
        # The operation coordinator must close its journal after verification.
        if ($name -eq 'application-folders-restore.json' -and $journal.stage -in @('Finalized','Reverted')) { continue }
        if ($name -eq 'recovery-operation.json' -and $journal.stage -in @('Prepared','Completed','CancelledBeforeChanges')) { continue }
        if ($recoveryComplete -and $name -eq 'driver-restore.json' -and $journal.stage -in @('OriginalDriversVerified','AwaitingRestart')) { continue }
        if ($recoveryComplete -and $name -eq 'companion-restore.json' -and $journal.stage -eq 'CompanionInstallersVerified') { continue }
        throw 'An unfinished GPU recovery owns this backup. It cannot be replaced or deleted.'
    }
    foreach ($name in @('registry-before-restore.json','display-before-restore.json','services-before-stop.json')) {
        if (Test-Path -LiteralPath (Join-Path $BackupPath $name)) { throw 'GPU recovery has saved unfinished work. Its backup must be preserved.' }
    }
    if (@(Get-ChildItem -LiteralPath $BackupPath -Directory -Force -Filter 'profile-restore-*' -ErrorAction Stop).Count) { throw 'Unfinished profile recovery must be resolved before replacing the GPU backup.' }
}

function Get-TaC9GpuBackupFiles {
    param([Parameter(Mandatory)][string]$Root)
    $resolved = [IO.Path]::GetFullPath($Root).TrimEnd('\') + '\'
    $directory = [IO.DirectoryInfo]::new($resolved)
    if (-not $directory.Exists) { throw "Backup source does not exist: $resolved" }
    if ($directory.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'Backup folders cannot be links or junctions.' }
    $pending = [Collections.Generic.Queue[string]]::new()
    $pending.Enqueue($resolved)
    while ($pending.Count) {
        foreach ($item in [IO.DirectoryInfo]::new($pending.Dequeue()).GetFileSystemInfos()) {
            if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'Backup contents cannot contain links or junctions.' }
            if ($item -is [IO.DirectoryInfo]) { $pending.Enqueue($item.FullName); continue }
            $relative = $item.FullName.Substring($resolved.Length)
            $stream=[IO.File]::Open($item.FullName,[IO.FileMode]::Open,[IO.FileAccess]::Read,([IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete))
            $algorithm=[Security.Cryptography.SHA256]::Create()
            try {
                $length=$stream.Length
                $hash=[BitConverter]::ToString($algorithm.ComputeHash($stream)).Replace('-','')
                if ($stream.Position -ne $length -or $stream.Length -ne $length) { throw 'A backup source changed while it was being hashed.' }
            }
            finally { $stream.Dispose(); $algorithm.Dispose() }
            [pscustomobject]@{ path=$relative; bytes=[long]$length; sha256=$hash }
        }
    }
}

function Get-TaC9GpuBackupInventory {
    $gpu = @(Get-CimInstance Win32_VideoController -ErrorAction Stop | Where-Object PNPDeviceID -Like 'PCI\VEN_10DE*' | Select-Object Name,PNPDeviceID,DriverVersion)
    if (-not $gpu.Count) { throw 'No NVIDIA GPU was found. No backup was marked complete.' }
    $drivers = @(Get-WindowsDriver -Online -ErrorAction Stop | Where-Object ProviderName -Match '^NVIDIA' | Select-Object Driver,OriginalFileName,ProviderName,ClassName,@{n='Version';e={[string]$_.Version}})
    if (-not $drivers.Count) { throw 'Windows did not return any NVIDIA driver packages.' }
    $devices = @(Get-CimInstance Win32_PnPSignedDriver -ErrorAction Stop | Where-Object DriverProviderName -Match '^NVIDIA' | Select-Object DeviceName,DeviceID,InfName,DriverVersion)
    foreach ($adapter in $gpu) {
        $bound = @($devices | Where-Object { $_.DeviceID -eq $adapter.PNPDeviceID -and $_.DriverVersion -eq $adapter.DriverVersion })
        if ($bound.Count -ne 1 -or $bound[0].InfName -notin @($drivers.Driver)) { throw 'The active GPU driver could not be matched to its installed package.' }
    }
    $programs = foreach ($root in @('HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall','HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall')) {
        if (Test-Path -LiteralPath $root) {
            Get-ChildItem -LiteralPath $root -ErrorAction Stop | ForEach-Object {
                $entry = Get-ItemProperty -LiteralPath $_.PSPath -ErrorAction Stop
                if ($entry.DisplayName -match '^NVIDIA') { [pscustomobject]@{ name=$entry.DisplayName; version=$entry.DisplayVersion; productId=$_.PSChildName; location=$entry.InstallLocation } }
            }
        }
    }
    $apps = @(Get-AppxPackage -AllUsers -ErrorAction Stop | Where-Object Name -Match '^NVIDIACorp\.' | Select-Object Name,@{n='Version';e={[string]$_.Version}},PackageFullName,InstallLocation)
    $os = Get-CimInstance Win32_OperatingSystem -ErrorAction Stop
    $identity=[pscustomobject]@{machineGuid=[string](Get-ItemPropertyValue -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Cryptography' -Name MachineGuid -ErrorAction Stop);userSid=[Security.Principal.WindowsIdentity]::GetCurrent().User.Value}
    foreach ($profile in @(Get-CimInstance Win32_UserProfile -ErrorAction Stop | Where-Object { -not $_.Special -and $_.SID -ne $identity.userSid })) {
        foreach ($relative in @('AppData\Local\NVIDIA Corporation','AppData\Roaming\NVIDIA Corporation','AppData\Local\Packages\NVIDIACorp.NVIDIAControlPanel_56jybvy8sckqj')) {
            if (Test-Path -LiteralPath (Join-Path $profile.LocalPath $relative) -ErrorAction Stop) { throw 'Another Windows account has NVIDIA application data. Complete multi-user recovery is not supported yet, so GPU cleanup is blocked.' }
        }
    }
    [pscustomobject]@{
        gpu=$gpu; driverPackages=$drivers; devices=$devices; programs=@($programs); storeApps=$apps
        identity=$identity;services=@(Get-TaC9GpuServiceInventory)
        windows=[pscustomobject]@{ version=$os.Version; build=$os.BuildNumber; architecture=$os.OSArchitecture }
    }
}

function Export-TaC9GpuBackupDriver {
    param([Parameter(Mandatory)][string]$Inf,[Parameter(Mandatory)][string]$Destination)
    if ($Inf -notmatch '^oem[0-9]+\.inf$') { throw 'Invalid installed driver package name.' }
    if ($Destination.Contains('"')) { throw 'Invalid backup destination.' }
    $start=[Diagnostics.ProcessStartInfo]::new()
    $start.FileName=Join-Path $env:WINDIR 'System32\pnputil.exe'
    $start.Arguments='/export-driver '+$Inf+' "'+$Destination+'"'
    $start.UseShellExecute=$false; $start.CreateNoWindow=$true; $start.WindowStyle='Hidden'
    $start.RedirectStandardOutput=$true; $start.RedirectStandardError=$true
    $process=[Diagnostics.Process]::new(); $process.StartInfo=$start
    try {
        if (-not $process.Start()) { throw 'Windows driver export could not start.' }
        $stdout=$process.StandardOutput.ReadToEndAsync(); $stderr=$process.StandardError.ReadToEndAsync()
        if (-not $process.WaitForExit(120000)) {
            $process.Kill(); $process.WaitForExit()
            throw 'Driver export did not finish within two minutes; the backup remains incomplete.'
        }
        [IO.File]::WriteAllText(($Destination+'.stdout.txt'),$stdout.GetAwaiter().GetResult())
        [IO.File]::WriteAllText(($Destination+'.stderr.txt'),$stderr.GetAwaiter().GetResult())
        if ($process.ExitCode -ne 0) { throw "Windows could not export driver package $Inf (exit $($process.ExitCode))." }
    } finally { $process.Dispose() }
}

function Export-TaC9GpuBackupProfiles {
    param([Parameter(Mandatory)][string]$NpiExecutable,[Parameter(Mandatory)][string]$Destination,[string]$TextDestination)
    if (Test-Path -LiteralPath $Destination) { throw 'A profile capture cannot overwrite an earlier export.' }
    $assembly = [Reflection.Assembly]::LoadFrom((Resolve-Path -LiteralPath $NpiExecutable -ErrorAction Stop).Path)
    $type = $assembly.GetType('nvidiaProfileInspector.Native.NVAPI2.NvapiDrsWrapper', $true)
    $flags = [Reflection.BindingFlags]::Public -bor [Reflection.BindingFlags]::Instance
    $instance = $type.GetProperty('Instance', ([Reflection.BindingFlags]::Public -bor [Reflection.BindingFlags]::Static)).GetValue($null,$null)
    $delegates = @{}
    foreach ($name in @('DRS_CreateSession','DRS_DestroySession','DRS_LoadSettings','DRS_SaveSettingsToFile')) {
        $field = $type.GetField($name,$flags)
        if (-not $field) { throw "The bundled NVAPI wrapper does not expose $name." }
        $delegates[$name] = $field.GetValue($instance)
        if (-not $delegates[$name]) { throw "NVAPI $name is unavailable." }
    }
    if ($TextDestination) {
        if (Test-Path -LiteralPath $TextDestination) { throw 'A text profile capture cannot overwrite an earlier export.' }
        $field=$type.GetField('DRS_SaveSettingsToFileEx',$flags)
        if (-not $field) { throw 'NVAPI text export is unavailable.' }
        $delegates['DRS_SaveSettingsToFileEx']=$field.GetValue($instance)
        if (-not $delegates.DRS_SaveSettingsToFileEx) { throw 'NVAPI text export is unavailable.' }
    }
    $session = [IntPtr]::Zero
    try {
        $arguments = [object[]]@([IntPtr]::Zero)
        $status = $delegates.DRS_CreateSession.DynamicInvoke($arguments)
        $session = [IntPtr]$arguments[0]
        if ([int]$status -ne 0 -or $session -eq [IntPtr]::Zero) { throw "NVAPI session creation failed: $status" }
        $status = $delegates.DRS_LoadSettings.DynamicInvoke([object[]]@($session))
        if ([int]$status -ne 0) { throw "NVAPI profile read failed: $status" }
        $status = $delegates.DRS_SaveSettingsToFile.DynamicInvoke([object[]]@($session,[Text.StringBuilder]::new($Destination)))
        if ([int]$status -ne 0) { throw "NVAPI profile export failed: $status" }
        if ($TextDestination) {
            $status=$delegates.DRS_SaveSettingsToFileEx.DynamicInvoke([object[]]@($session,[Text.StringBuilder]::new($TextDestination)))
            if ([int]$status -ne 0) { throw "NVAPI text export failed: $status" }
        }
    } finally {
        if ($session -ne [IntPtr]::Zero) { [void]$delegates.DRS_DestroySession.DynamicInvoke([object[]]@($session)) }
    }
    if (-not (Test-Path -LiteralPath $Destination -PathType Leaf) -or (Get-Item -LiteralPath $Destination).Length -eq 0) { throw 'NVAPI did not create a nonempty profile export.' }
}

function Test-TaC9GpuBackupIntegrity {
    param([Parameter(Mandatory)][string]$BackupPath)
    try {
        $manifest = Get-Content -LiteralPath (Join-Path $BackupPath 'manifest.json') -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
        if ($manifest.schemaVersion -ne 1 -or $manifest.status -ne 'CapturedPartial' -or $manifest.canRestore -ne $false) { throw 'Unsupported or unfinished backup manifest.' }
        if ([IO.Path]::GetFileName($BackupPath.TrimEnd('\')) -cne [string]$manifest.id) { throw 'Backup identity does not match its folder.' }
        if (-not @($manifest.files).Count) { throw 'The backup contains no verified files.' }
        $actual = @(Get-TaC9GpuBackupFiles -Root (Join-Path $BackupPath 'payload'))
        if ($actual.Count -ne @($manifest.files).Count) { throw 'The backup file count has changed.' }
        $index = @{}
        foreach ($entry in $actual) { $index[$entry.path] = $entry }
        $seen = @{}
        foreach ($expected in $manifest.files) {
            $name = [string]$expected.path
            if ([IO.Path]::IsPathRooted($name) -or $name -match '(^|[\\/])\.\.([\\/]|$)|:' -or $seen.ContainsKey($name)) { throw 'Invalid or duplicate backup path.' }
            $seen[$name] = $true
            if (-not $index.ContainsKey($name) -or $expected.sha256 -notmatch '^[0-9A-Fa-f]{64}$' -or $index[$name].sha256 -cne $expected.sha256 -or [long]$index[$name].bytes -ne [long]$expected.bytes) { throw "Backup file is missing or changed: $name" }
        }
        [pscustomobject]@{ valid=$true; canRestore=$false; fileCount=$actual.Count; reason='Captured files passed integrity checks. Complete GPU recovery is not yet available.' }
    } catch { [pscustomobject]@{ valid=$false; canRestore=$false; fileCount=0; reason=$_.Exception.Message } }
}

function Initialize-TaC9GpuBackupFileApi {
    if ('TaC9.GpuBackupFileApi' -as [type]) { return }
    Add-Type -TypeDefinition @'
using System;
using System.IO;
using System.ComponentModel;
using System.Collections.Generic;
using System.Runtime.InteropServices;
namespace TaC9 {
    public static class GpuBackupFileApi {
        [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
        struct FindData {
            public uint Attributes;
            public System.Runtime.InteropServices.ComTypes.FILETIME Creation, Access, Write;
            public uint SizeHigh, SizeLow, Reserved0, Reserved1;
            [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 260)] public string Name;
            [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 14)] public string Alternate;
        }
        [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)] static extern IntPtr FindFirstFileW(string path, out FindData data);
        [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)] static extern bool FindNextFileW(IntPtr handle, out FindData data);
        [DllImport("kernel32.dll", SetLastError = true)] static extern bool FindClose(IntPtr handle);
        [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)] static extern uint GetFileAttributesW(string path);
        [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)] static extern bool SetFileAttributesW(string path, uint attributes);
        [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)] static extern bool DeleteFileW(string path);
        [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)] static extern bool RemoveDirectoryW(string path);
        const uint Missing = 0xffffffff, Reparse = 0x400, DirectoryFlag = 0x10, ReadOnly = 1;
        static string Extended(string path) { return @"\\?\" + path; }
        static Exception Failure(string path, int error) { return new IOException("Old GPU backup cleanup could not finish for '" + path + "': " + new Win32Exception(error).Message, new Win32Exception(error)); }
        static uint Attributes(string path) {
            uint value = GetFileAttributesW(Extended(path));
            if (value == Missing) throw Failure(path, Marshal.GetLastWin32Error());
            return value;
        }
        public static string PlainPath(string path) {
            string absolute = Path.GetFullPath(path).TrimEnd('\\');
            if (absolute.Length < 4 || absolute[1] != ':' || absolute[2] != '\\' || !Char.IsLetter(absolute[0]))
                throw new IOException("Backup deletion requires a local folder below a drive root.");
            for (string cursor = absolute; !String.IsNullOrEmpty(cursor); cursor = Path.GetDirectoryName(cursor)) {
                if ((Attributes(cursor) & Reparse) != 0) throw new IOException("Backup deletion refused: linked paths are not supported.");
            }
            return absolute;
        }
        public static bool Exists(string path) {
            uint value = GetFileAttributesW(Extended(path));
            if (value != Missing) return true;
            int error = Marshal.GetLastWin32Error();
            if (error == 2 || error == 3) return false;
            throw Failure(path, error);
        }
        public static string[] Tree(string root) {
            root = PlainPath(root);
            if ((Attributes(root) & DirectoryFlag) == 0) throw new IOException("Backup deletion requires a folder.");
            var entries = new List<string>();
            var pending = new Queue<string>(); pending.Enqueue(root);
            while (pending.Count > 0) {
                string folder = pending.Dequeue(); PlainPath(folder);
                FindData data;
                IntPtr handle = FindFirstFileW(Extended(folder + @"\*"), out data);
                if (handle == new IntPtr(-1)) {
                    int error = Marshal.GetLastWin32Error();
                    if (error == 2) continue;
                    throw Failure(folder, error);
                }
                try {
                    do {
                        if (data.Name == "." || data.Name == "..") continue;
                        string path = folder + "\\" + data.Name;
                        if (!path.StartsWith(root + "\\", StringComparison.OrdinalIgnoreCase) || (data.Attributes & Reparse) != 0)
                            throw new IOException("Backup deletion refused: contents contain linked paths or leave the managed folder.");
                        entries.Add(path);
                        if ((data.Attributes & DirectoryFlag) != 0) pending.Enqueue(path);
                    } while (FindNextFileW(handle, out data));
                    int error = Marshal.GetLastWin32Error();
                    if (error != 18) throw Failure(folder, error);
                } finally { FindClose(handle); }
            }
            return entries.ToArray();
        }
        // Preflight the entire tree before changing anything. Each deletion uses
        // an absolute extended path; no recursive PowerShell provider operation.
        public static void RemoveTree(string root) {
            root = PlainPath(root);
            string[] entries = Tree(root);
            var files = new List<string>(); var folders = new List<string>();
            foreach (string path in entries) {
                if ((Attributes(path) & DirectoryFlag) != 0) folders.Add(path); else files.Add(path);
            }
            string inventory = root + @"\payload\inventory.json";
            files.Sort(delegate(string a, string b) {
                int am = String.Equals(a, inventory, StringComparison.OrdinalIgnoreCase) || String.Equals(Path.GetDirectoryName(a), root, StringComparison.OrdinalIgnoreCase) ? 1 : 0;
                int bm = String.Equals(b, inventory, StringComparison.OrdinalIgnoreCase) || String.Equals(Path.GetDirectoryName(b), root, StringComparison.OrdinalIgnoreCase) ? 1 : 0;
                int result = am.CompareTo(bm); return result != 0 ? result : b.Length.CompareTo(a.Length);
            });
            foreach (string path in files) {
                PlainPath(path);
                uint attributes = Attributes(path);
                if ((attributes & ReadOnly) != 0 && !SetFileAttributesW(Extended(path), attributes & ~ReadOnly)) throw Failure(path, Marshal.GetLastWin32Error());
                if (!DeleteFileW(Extended(path))) throw Failure(path, Marshal.GetLastWin32Error());
            }
            folders.Sort(delegate(string a, string b) { return b.Length.CompareTo(a.Length); });
            folders.Add(root);
            foreach (string path in folders) {
                PlainPath(path);
                if (!RemoveDirectoryW(Extended(path))) throw Failure(path, Marshal.GetLastWin32Error());
            }
        }
    }
}
'@ -ErrorAction Stop
}

function Get-TaC9GpuDriverRetirement {
    param([Parameter(Mandatory)][string]$Root)
    Initialize-TaC9GpuBackupFileApi
    $Root=[TaC9.GpuBackupFileApi]::PlainPath($Root)
    $path=Join-Path $Root 'retirement.json'
    if (-not [TaC9.GpuBackupFileApi]::Exists($path)) { return $null }
    $null=[TaC9.GpuBackupFileApi]::PlainPath($path)
    $saved=Get-Content -LiteralPath $path -Raw -ErrorAction Stop | ConvertFrom-Json
    $identity=Get-TaC9GpuRecoveryHostIdentity
    $ids=@($saved.previousIds)
    if ($saved.schemaVersion -ne 1 -or $saved.kind -cne 'PreviousDriverReplacement' -or
        $saved.replacementId -cnotmatch '^[a-f0-9]{32}$' -or -not $ids.Count -or
        @($ids | Where-Object {$_ -cnotmatch '^[a-f0-9]{32}$' -or $_ -ceq $saved.replacementId}).Count -or
        @($ids | Sort-Object -Unique).Count -ne $ids.Count -or
        $saved.identity.machineGuid -ine $identity.machineGuid -or $saved.identity.userSid -cne $identity.userSid) {
        throw 'The saved GPU backup replacement is invalid or belongs to another Windows account. Its files were preserved.'
    }
    $replacement=Join-Path $Root $saved.replacementId
    $null=[TaC9.GpuBackupFileApi]::PlainPath($replacement)
    $verified=Test-TaC9GpuBackupIntegrity $replacement
    if (-not $verified.valid) { throw ('The replacement driver record could not be verified. Old files were preserved. ' + $verified.reason) }
    $manifest=Get-Content -LiteralPath (Join-Path $replacement 'manifest.json') -Raw -ErrorAction Stop | ConvertFrom-Json
    if ($manifest.scope -cne 'PreviousDriverVersion') { throw 'The pending replacement is not a driver-version record.' }
    $null=Assert-TaC9GpuRecoveryOwner $replacement
    Assert-TaC9GpuRecoveryFiles $replacement
    Assert-TaC9GpuCheckpointRetirementAllowed $replacement -PublicDriverReplacement
    $saved
}

function Initialize-TaC9GpuLegacyRetirement {
    param([Parameter(Mandatory)][string]$Root)
    Initialize-TaC9GpuBackupFileApi
    $Root=[TaC9.GpuBackupFileApi]::PlainPath($Root)
    if ([TaC9.GpuBackupFileApi]::Exists((Join-Path $Root 'retirement.json'))) { return }
    $folders=@(Get-ChildItem -LiteralPath $Root -Directory -Force -ErrorAction Stop | Where-Object Name -Match '^[a-f0-9]{32}$')
    if ($folders.Count -lt 2) { return }
    $partial=@($folders | Where-Object {-not [TaC9.GpuBackupFileApi]::Exists((Join-Path $_.FullName 'manifest.json')) -or -not [TaC9.GpuBackupFileApi]::Exists((Join-Path $_.FullName 'payload\inventory.json'))})
    if (-not $partial.Count) { return }
    # Earlier builds could remove ownership metadata before hitting a locked
    # legacy file. Adopt that interrupted replacement only with one intact,
    # owned driver record and recognizable metadata on every old folder.
    $candidates=@()
    foreach ($folder in $folders) {
        $null=[TaC9.GpuBackupFileApi]::PlainPath($folder.FullName)
        $manifestPath=Join-Path $folder.FullName 'manifest.json'
        if (-not [TaC9.GpuBackupFileApi]::Exists($manifestPath)) { continue }
        $null=[TaC9.GpuBackupFileApi]::PlainPath($manifestPath)
        $manifest=Get-Content -LiteralPath $manifestPath -Raw -ErrorAction Stop | ConvertFrom-Json
        if ($manifest.scope -cne 'PreviousDriverVersion' -or -not (Test-TaC9GpuBackupIntegrity $folder.FullName).valid) { continue }
        $null=Assert-TaC9GpuRecoveryOwner $folder.FullName
        Assert-TaC9GpuRecoveryFiles $folder.FullName
        $candidates+=[pscustomobject]@{folder=$folder;manifest=$manifest}
    }
    if ($candidates.Count -ne 1) { throw 'The interrupted old backup cleanup could not be matched to one verified driver record. Its files were preserved.' }
    $replacement=$candidates[0]
    $created=[datetime]::Parse([string]$replacement.manifest.createdUtc).ToUniversalTime()
    $current=Get-TaC9GpuDriverRecordInventory
    $saved=Get-Content -LiteralPath (Join-Path $replacement.folder.FullName 'payload\inventory.json') -Raw -ErrorAction Stop | ConvertFrom-Json
    if (($current.gpu | Sort-Object PNPDeviceID | ConvertTo-Json -Compress) -cne ($saved.gpu | Sort-Object PNPDeviceID | ConvertTo-Json -Compress)) { throw 'The installed driver changed after the interrupted old backup cleanup. Its files were preserved.' }
    Assert-TaC9GpuCheckpointRetirementAllowed $replacement.folder.FullName -PublicDriverReplacement
    $rootOwner=(Get-Acl -LiteralPath $Root -ErrorAction Stop).Owner
    $replacementOwner=(Get-Acl -LiteralPath $replacement.folder.FullName -ErrorAction Stop).Owner
    $previous=@($folders | Where-Object Name -CNE $replacement.folder.Name)
    foreach ($folder in $previous) {
        $manifestPath=Join-Path $folder.FullName 'manifest.json'
        $inventoryPath=Join-Path $folder.FullName 'payload\inventory.json'
        $hasManifest=[TaC9.GpuBackupFileApi]::Exists($manifestPath)
        $hasInventory=[TaC9.GpuBackupFileApi]::Exists($inventoryPath)
        if (-not $hasManifest -and -not $hasInventory) { throw 'An old GPU folder has no remaining ownership metadata. Automatic cleanup refused; the verified driver record was preserved.' }
        if ($hasManifest) {
            $null=[TaC9.GpuBackupFileApi]::PlainPath($manifestPath)
            $manifest=Get-Content -LiteralPath $manifestPath -Raw -ErrorAction Stop | ConvertFrom-Json
            if ($manifest.schemaVersion -ne 1 -or $manifest.id -cne $folder.Name -or $manifest.status -notin @('CapturedPartial','Failed','Capturing') -or $manifest.canRestore -ne $false -or [datetime]::Parse([string]$manifest.createdUtc).ToUniversalTime() -gt $created) { throw 'An old GPU capture is not a recognized earlier backup. Its files were preserved.' }
        } elseif ($folder.CreationTimeUtc -gt $created) { throw 'An unidentified GPU folder is newer than the verified replacement. Its files were preserved.' }
        if ($hasInventory) {
            $null=[TaC9.GpuBackupFileApi]::PlainPath($inventoryPath)
            $null=Assert-TaC9GpuRecoveryOwner $folder.FullName
        } else {
            $owner=(Get-Acl -LiteralPath $folder.FullName -ErrorAction Stop).Owner
            if (-not $owner -or $owner -cne $rootOwner -or $owner -cne $replacementOwner) { throw 'The old GPU folder has different filesystem ownership. Its files were preserved.' }
        }
        Assert-TaC9GpuCheckpointRetirementAllowed $folder.FullName -PublicDriverReplacement
        $null=[TaC9.GpuBackupFileApi]::Tree($folder.FullName)
    }
    Write-TaC9GpuBackupJson (Join-Path $Root 'retirement.json') ([pscustomobject]@{schemaVersion=1;kind='PreviousDriverReplacement';replacementId=$replacement.folder.Name;previousIds=@($previous.Name);identity=$saved.identity;createdUtc=[datetime]::UtcNow.ToString('o')})
}

function Complete-TaC9GpuDriverRetirement {
    param([Parameter(Mandatory)][string]$Root)
    $pending=Get-TaC9GpuDriverRetirement $Root
    if (-not $pending) { return $null }
    $errors=@()
    foreach ($id in @($pending.previousIds)) {
        $path=Join-Path $Root $id
        try { if ([TaC9.GpuBackupFileApi]::Exists($path)) { Remove-TaC9ManagedGpuBackup -Root $Root -BackupPath $path } }
        catch { $errors+=$_.Exception.Message }
    }
    if (-not $errors.Count) { [IO.File]::Delete((Join-Path $Root 'retirement.json')) }
    [pscustomobject]@{backupPath=(Join-Path $Root $pending.replacementId);retentionComplete=($errors.Count -eq 0);retentionErrors=$errors}
}

function Remove-TaC9ManagedGpuBackup {
    param([Parameter(Mandatory)][string]$Root,[Parameter(Mandatory)][string]$BackupPath)
    $absoluteRoot = [IO.Path]::GetFullPath($Root).TrimEnd('\')
    $absoluteTarget = [IO.Path]::GetFullPath($BackupPath).TrimEnd('\')
    $id = [IO.Path]::GetFileName($absoluteTarget)
    if ([IO.Path]::GetDirectoryName($absoluteTarget) -ine $absoluteRoot -or $id -cnotmatch '^[a-f0-9]{32}$') { throw 'Backup deletion refused: the folder is outside the managed backup root.' }
    Initialize-TaC9GpuBackupFileApi
    $null=[TaC9.GpuBackupFileApi]::PlainPath($absoluteRoot)
    $null=[TaC9.GpuBackupFileApi]::PlainPath($absoluteTarget)
    # A durable replacement journal permits retries even if a previous attempt
    # reached the final metadata removals before a file-system error or shutdown.
    $pending=Get-TaC9GpuDriverRetirement $absoluteRoot
    $retiring=$pending -and $id -cin @($pending.previousIds)
    $manifestPath=Join-Path $absoluteTarget 'manifest.json'
    if ([TaC9.GpuBackupFileApi]::Exists($manifestPath)) {
        $null=[TaC9.GpuBackupFileApi]::PlainPath($manifestPath)
        $manifest=Get-Content -LiteralPath $manifestPath -Raw -ErrorAction Stop | ConvertFrom-Json
        if ($manifest.schemaVersion -ne 1 -or $manifest.id -cne $id -or $manifest.status -notin @('CapturedPartial','Failed','Capturing') -or $manifest.canRestore -ne $false) { throw 'Backup deletion refused: this is not a recognized capture.' }
    } elseif (-not $retiring) { throw 'Backup deletion refused: the capture manifest is missing.' }
    Assert-TaC9GpuCheckpointRetirementAllowed $absoluteTarget -PublicDriverReplacement:([bool]$retiring)
    [TaC9.GpuBackupFileApi]::RemoveTree($absoluteTarget)
}

function Invoke-TaC9GpuBackupCaptureCore {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Root,[Parameter(Mandatory)][string]$NpiExecutable,[string]$SourceInstaller)
    $ErrorActionPreference = 'Stop'
    $id = [guid]::NewGuid().ToString('N')
    $folder = Join-Path ([IO.Path]::GetFullPath($Root)) $id
    [void](New-Item -ItemType Directory -Path $folder)
    $payload = Join-Path $folder 'payload'
    [void](New-Item -ItemType Directory -Path $payload)
    $manifest = [ordered]@{ schemaVersion=1; id=$id; createdUtc=[datetime]::UtcNow.ToString('o'); status='Capturing'; canRestore=$false; files=@(); missing=@('Original full driver installer','NVIDIA application installers and saved data','Complete display settings restoration','Exact profile restoration and end-to-end recovery verification'); error=$null }
    $manifestPath = Join-Path $folder 'manifest.json'
    Write-TaC9GpuBackupJson $manifestPath $manifest
    try {
        $inventory = Get-TaC9GpuBackupInventory
        if (@($inventory.services | Where-Object {$_.name -eq 'NVDisplay.ContainerLocalSystem' -and $_.state -ne 'Running'}).Count) { throw 'The NVIDIA container service must be running for complete profile backup and recovery verification.' }
        Write-TaC9GpuBackupJson (Join-Path $payload 'inventory.json') $inventory
        $resourceResult=Export-TaC9GpuRecoveryResources -Inventory $inventory -Destination (Join-Path $payload 'recovery-resources') -NpiExecutable $NpiExecutable -SourceInstaller $SourceInstaller
        $manifest.recoveryResources=$resourceResult
        foreach ($driver in $inventory.driverPackages) {
            if ([string]$driver.Driver -notmatch '^oem[0-9]+\.inf$') { throw 'Invalid driver inventory.' }
            $destination = Join-Path $payload ('drivers\' + $driver.Driver)
            [void](New-Item -ItemType Directory -Path $destination -Force)
            $source = Split-Path ([string]$driver.OriginalFileName) -Parent
            $before = @(Get-TaC9GpuBackupFiles -Root $source)
            Export-TaC9GpuBackupDriver -Inf $driver.Driver -Destination $destination
            # PnPUtil omits the installed INF's compiled companion. Preserve that
            # file too, rather than weakening the exact source/export comparison.
            $compiledName = [IO.Path]::ChangeExtension([IO.Path]::GetFileName([string]$driver.OriginalFileName), '.PNF')
            $compiledSource = Join-Path $source $compiledName
            $compiledTarget = Join-Path $destination $compiledName
            if ((Test-Path -LiteralPath $compiledSource -PathType Leaf) -and -not (Test-Path -LiteralPath $compiledTarget)) {
                Copy-Item -LiteralPath $compiledSource -Destination $compiledTarget -ErrorAction Stop
            }
            $exported = @(Get-TaC9GpuBackupFiles -Root $destination | Sort-Object path)
            $after = @(Get-TaC9GpuBackupFiles -Root $source | Sort-Object path)
            $expected = @($before | Sort-Object path)
            $baselineJson = ConvertTo-Json -InputObject $expected -Compress
            if ($baselineJson -cne (ConvertTo-Json -InputObject $after -Compress) -or $baselineJson -cne (ConvertTo-Json -InputObject $exported -Compress)) { throw 'Driver files changed during capture or the export is incomplete.' }
        }
        Export-TaC9GpuBackupProfiles -NpiExecutable $NpiExecutable -Destination (Join-Path $payload 'profiles.nvapi') -TextDestination (Join-Path $payload 'profiles.txt')
        $manifest.profileContentFingerprint=Get-TaC9GpuProfileContentFingerprint (Join-Path $payload 'profiles.txt')
        Export-TaC9GpuApplicationState -Destination (Join-Path $payload 'application-state')
        Export-TaC9GpuDisplayState -Destination (Join-Path $payload 'display-state')
        $current = Get-TaC9GpuBackupInventory
        if (($inventory | ConvertTo-Json -Depth 12 -Compress) -cne ($current | ConvertTo-Json -Depth 12 -Compress)) { throw 'The GPU configuration changed during capture. Take a fresh backup before proceeding.' }
        $manifest.files = @(Get-TaC9GpuBackupFiles -Root $payload | Sort-Object path)
        $manifest.status = 'CapturedPartial'
        Write-TaC9GpuBackupJson $manifestPath $manifest
        $verification = Test-TaC9GpuBackupIntegrity -BackupPath $folder
        if (-not $verification.valid) { throw $verification.reason }
        $preview = Test-TaC9GpuProfileRestorePreview -BackupPath $folder -NpiExecutable $NpiExecutable -WorkingDirectory (Join-Path $folder 'verification')
        if (-not $preview.previewMatchesBackup -or -not $preview.textMatchesBackup -or -not $preview.liveProfilesUnchanged -or -not $preview.liveMatchesBackup) { throw 'The saved NVIDIA profiles did not pass the isolated restore preview.' }
        $manifest.profilePreview=$preview
        Write-TaC9GpuBackupJson $manifestPath $manifest
        # Keep the previous verified capture until replacement integrity passes.
        # Unknown folders and future, fully-restorable formats are never removed.
        $retentionErrors = @()
        foreach ($old in @(Get-ChildItem -LiteralPath $Root -Directory -Force -ErrorAction Stop)) {
            if ($old.FullName -ieq $folder -or $old.Name -notmatch '^[a-f0-9]{32}$') { continue }
            try { Remove-TaC9ManagedGpuBackup -Root $Root -BackupPath $old.FullName }
            catch { $retentionErrors += $_.Exception.Message }
        }
        if ($retentionErrors.Count) {
            # Never discard the newly verified capture if retiring an old folder
            # fails. Surface the failure instead of claiming retention succeeded.
            return [pscustomobject]@{ backupPath=$folder; status=$manifest.status; canRestore=$false; verification=$verification; missing=$manifest.missing; retentionComplete=$false; retentionErrors=$retentionErrors }
        }
        [pscustomobject]@{ backupPath=$folder; status=$manifest.status; canRestore=$false; verification=$verification; missing=$manifest.missing; retentionComplete=$true; retentionErrors=@() }
    } catch {
        $manifest.status = 'Failed'; $manifest.error=$_.Exception.Message
        Write-TaC9GpuBackupJson $manifestPath $manifest
        $failureMessage = $_.Exception.Message
        Write-TaC9GpuBackupJson (Join-Path $Root 'last-failure.json') ([pscustomobject]@{ id=$id; failedUtc=[datetime]::UtcNow.ToString('o'); error=$failureMessage })
        try { Remove-TaC9ManagedGpuBackup -Root $Root -BackupPath $folder }
        catch { throw "GPU backup failed: $failureMessage Temporary backup cleanup also needs attention: $($_.Exception.Message)" }
        throw "GPU backup capture failed. The previous backup was kept. $failureMessage"
    }
}

function New-TaC9GpuBackupCapture {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Root,[Parameter(Mandatory)][string]$NpiExecutable,[string]$SourceInstaller)
    $absoluteRoot = [IO.Path]::GetFullPath($Root)
    [void](New-Item -ItemType Directory -Path $absoluteRoot -Force -ErrorAction Stop)
    if ((Get-Item -LiteralPath $absoluteRoot -Force).Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'Backup roots cannot be links or junctions.' }
    $lock = $null
    try {
        # Serialize capture and retirement so concurrent runs cannot delete each
        # other's backup. A crash releases the handle; the small lock file remains.
        $lock = [IO.File]::Open((Join-Path $absoluteRoot 'capture.lock'),[IO.FileMode]::OpenOrCreate,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)
        foreach ($existing in @(Get-ChildItem -LiteralPath $absoluteRoot -Directory -Force -ErrorAction Stop | Where-Object Name -Match '^[a-f0-9]{32}$')) {
            Assert-TaC9GpuCheckpointRetirementAllowed $existing.FullName
        }
        Invoke-TaC9GpuBackupCaptureCore -Root $absoluteRoot -NpiExecutable $NpiExecutable -SourceInstaller $SourceInstaller
    } finally { if ($lock) { $lock.Dispose() } }
}

# Public driver rollback records identifiers only. No driver exports, downloads,
# registry/application data, profiles, or display capture occur here.
function Get-TaC9GpuDriverRecordInventory {
    $gpu=@(Get-CimInstance Win32_VideoController -ErrorAction Stop | Where-Object PNPDeviceID -Like 'PCI\VEN_10DE*' | Select-Object Name,PNPDeviceID,DriverVersion)
    $versions=@($gpu.DriverVersion | Sort-Object -Unique)
    if(-not $gpu.Count -or $versions.Count -ne 1 -or $versions[0] -notmatch '^\d+\.\d+\.\d+\.\d+$') {throw 'Windows could not identify one installed NVIDIA driver version. Cleanup has not started.'}
    $null=Get-TaC9NvidiaPublicVersion $versions[0]
    [pscustomobject]@{gpu=$gpu;identity=(Get-TaC9GpuRecoveryHostIdentity)}
}

function New-TaC9GpuPreviousDriverRecord {
    param([Parameter(Mandatory)][string]$Root, [object[]]$ExpectedGpu=@())
    function Assert-ExpectedDriverInventory($Inventory) {
        if (-not $ExpectedGpu.Count) { return }
        $expected=@($ExpectedGpu | Sort-Object PNPDeviceID | ForEach-Object { ([string]$_.PNPDeviceID).ToUpperInvariant()+'|'+[string]$_.DriverVersion })
        $detected=@($Inventory.gpu | Sort-Object PNPDeviceID | ForEach-Object { ([string]$_.PNPDeviceID).ToUpperInvariant()+'|'+[string]$_.DriverVersion })
        if ((ConvertTo-Json -InputObject $expected -Compress) -cne (ConvertTo-Json -InputObject $detected -Compress)) {
            throw 'Windows driver inventories disagree. The previous driver record was kept; cleanup has not started.'
        }
    }
    Assert-TaC9GpuDriverReplacementIdle
    if ($ExpectedGpu.Count) { Assert-ExpectedDriverInventory (Get-TaC9GpuDriverRecordInventory) }
    $Root=[IO.Path]::GetFullPath($Root)
    [void](New-Item -ItemType Directory -Path $Root -Force -ErrorAction Stop)
    $null=Assert-TaC9GpuPlainPath $Root
    $lock=[IO.File]::Open((Join-Path $Root 'capture.lock'),[IO.FileMode]::OpenOrCreate,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)
    try {
        Initialize-TaC9GpuLegacyRetirement $Root
        # Finish an interrupted replacement first. Do not accumulate a new
        # record on every retry while an older copied file remains locked.
        $resumed=Complete-TaC9GpuDriverRetirement $Root
        if ($resumed -and -not $resumed.retentionComplete) {
            return [pscustomobject]@{backupPath=$resumed.backupPath;status='DriverVersionSaved';canRestore=$true;verification=(Test-TaC9GpuBackupIntegrity $resumed.backupPath);missing=@();retentionComplete=$false;retentionErrors=@($resumed.retentionErrors)}
        }
        if ($resumed) {
            $current=Get-TaC9GpuDriverRecordInventory
            Assert-ExpectedDriverInventory $current
            $saved=Get-Content -LiteralPath (Join-Path $resumed.backupPath 'payload\inventory.json') -Raw -ErrorAction Stop | ConvertFrom-Json
            if (($current.gpu | Sort-Object PNPDeviceID | ConvertTo-Json -Compress) -ceq ($saved.gpu | Sort-Object PNPDeviceID | ConvertTo-Json -Compress)) {
                return [pscustomobject]@{backupPath=$resumed.backupPath;status='DriverVersionSaved';canRestore=$true;verification=(Test-TaC9GpuBackupIntegrity $resumed.backupPath);missing=@();retentionComplete=$true;retentionErrors=@()}
            }
        }
        $old=@(Get-ChildItem -LiteralPath $Root -Directory -Force | Where-Object Name -Match '^[a-f0-9]{32}$')
        foreach($item in $old) {
            $null=[TaC9.GpuBackupFileApi]::PlainPath($item.FullName)
            $null=[TaC9.GpuBackupFileApi]::PlainPath((Join-Path $item.FullName 'payload\inventory.json'))
            $null=Assert-TaC9GpuRecoveryOwner $item.FullName
            Assert-TaC9GpuDriverRecordRetirementIdentity $item.FullName
            Assert-TaC9GpuCheckpointRetirementAllowed $item.FullName -PublicDriverReplacement
        }
        # Validate detection before creating a replacement directory.
        $inventory=Get-TaC9GpuDriverRecordInventory
        Assert-ExpectedDriverInventory $inventory
        $id=[guid]::NewGuid().ToString('N')
        $folder=Join-Path $Root $id
        $payload=Join-Path $folder 'payload'
        [void](New-Item -ItemType Directory -Path $payload -Force -ErrorAction Stop)
        $manifest=[ordered]@{schemaVersion=1;id=$id;createdUtc=[datetime]::UtcNow.ToString('o');status='Capturing';canRestore=$false;scope='PreviousDriverVersion';files=@();missing=@();error=$null}
        try {
            Write-TaC9GpuBackupJson (Join-Path $folder 'manifest.json') $manifest
            Write-TaC9GpuBackupJson (Join-Path $payload 'inventory.json') $inventory
            $manifest.files=@(Get-TaC9GpuBackupFiles $payload)
            $manifest.status='CapturedPartial'
            Write-TaC9GpuBackupJson (Join-Path $folder 'manifest.json') $manifest
            $verification=Test-TaC9GpuBackupIntegrity $folder
            if(-not $verification.valid) {throw $verification.reason}
            Assert-TaC9GpuRecoveryFiles $folder
            $null=Assert-TaC9GpuRecoveryOwner $folder
        } catch {
            # Leave the previous valid record untouched if replacement fails.
            if(Test-Path -LiteralPath (Join-Path $folder 'manifest.json')) {Remove-TaC9ManagedGpuBackup -Root $Root -BackupPath $folder}
            throw
        }
        $errors=@()
        if ($old.Count) {
            # Publish intent only after verification; it contains owned direct
            # child IDs, never arbitrary deletion paths. Keep it until cleanup
            # finishes so missing metadata cannot strand a partial retirement.
            try {
                Write-TaC9GpuBackupJson (Join-Path $Root 'retirement.json') ([pscustomobject]@{schemaVersion=1;kind='PreviousDriverReplacement';replacementId=$id;previousIds=@($old.Name);identity=$inventory.identity;createdUtc=[datetime]::UtcNow.ToString('o')})
            } catch {
                $failure=$_
                Remove-TaC9ManagedGpuBackup -Root $Root -BackupPath $folder
                throw $failure
            }
            $retirement=Complete-TaC9GpuDriverRetirement $Root
            $errors=@($retirement.retentionErrors)
        }
        [pscustomobject]@{backupPath=$folder;status='DriverVersionSaved';canRestore=$true;verification=$verification;missing=@();retentionComplete=($errors.Count -eq 0);retentionErrors=$errors}
    } finally {$lock.Dispose()}
}

function Get-TaC9NvidiaPublicVersion {
    param([Parameter(Mandatory)][string]$WindowsVersion)
    if ($WindowsVersion -notmatch '^\d+\.\d+\.(\d+)\.(\d+)$') { throw 'Unrecognized NVIDIA driver version.' }
    $number=(([int]$Matches[1] % 10)*10000)+[int]$Matches[2]
    '{0}.{1:00}' -f [int][math]::Floor($number/100),($number % 100)
}

function Assert-TaC9NvidiaInstallerSignature {
    param([Parameter(Mandatory)][string]$Path)
    $signature=Get-AuthenticodeSignature -LiteralPath $Path -ErrorAction Stop
    if ($signature.Status -ne 'Valid' -or $signature.SignerCertificate.Subject -notmatch '(^|,\s*)O=NVIDIA Corporation(,|$)') {
        throw 'The original driver installer does not have a valid NVIDIA signature.'
    }
}

function Test-TaC9GpuRecoveryResourceContents {
    param([Parameter(Mandatory)]$Inventory,[Parameter(Mandatory)][string]$ExpandedPath)
    $versions=@($Inventory.gpu.DriverVersion | Sort-Object -Unique)
    if ($versions.Count -ne 1) { throw 'Mixed installed GPU driver versions require separate recovery support.' }
    $publicVersion=Get-TaC9NvidiaPublicVersion $versions[0]
    $matchesFound=@()
    foreach ($gpu in $Inventory.gpu) {
        $binding=@($Inventory.devices | Where-Object DeviceID -EQ $gpu.PNPDeviceID)
        if ($binding.Count -ne 1) { throw 'The original GPU driver binding is ambiguous.' }
        $package=@($Inventory.driverPackages | Where-Object Driver -EQ $binding[0].InfName)
        if ($package.Count -ne 1) { throw 'The original GPU package is missing.' }
        $infName=[IO.Path]::GetFileName($package[0].OriginalFileName)
        $inf=Join-Path $ExpandedPath ('Display.Driver\'+$infName)
        $text=[IO.File]::ReadAllText($inf)
        $versionMatch=[regex]::Match($text,'(?im)^\s*DriverVer\s*=\s*[^,]+,\s*([0-9.]+)\s*$')
        if (-not $versionMatch.Success -or $versionMatch.Groups[1].Value -ne $gpu.DriverVersion) { throw 'The recovery installer has a different driver version.' }
        $exactInf=(Get-FileHash -LiteralPath $inf -Algorithm SHA256).Hash -eq (Get-FileHash -LiteralPath $package[0].OriginalFileName -Algorithm SHA256).Hash
        $matchesFound+=[pscustomobject]@{device=$gpu.PNPDeviceID;inf=$infName;version=$gpu.DriverVersion;installerInfMatches=$exactInf;requiresExportedDriver=(-not $exactInf)}
    }
    # Companion installers must match, not merely be the latest available.
    $components=@()
    foreach ($program in $Inventory.programs) {
        switch -Regex ($program.name) {
            '^NVIDIA Graphics Driver ' { $expected=$publicVersion; $component='Display.Driver' }
            '^NVIDIA PhysX System Software' {
                $nvi=[xml][IO.File]::ReadAllText((Join-Path $ExpandedPath 'PhysX\PhysX.nvi'))
                $expected=[string]$nvi.SelectSingleNode('/nvi/strings/string[@name="version"]').value
                $component='PhysX'
            }
            '^NVIDIA Install Application$' {
                $expected=[Diagnostics.FileVersionInfo]::GetVersionInfo((Join-Path $ExpandedPath 'NVI2\NVI2.dll')).FileVersion
                $component='NVI2'
            }
            default { throw ('No exact recovery installer is available for '+$program.name+'. GPU cleanup is blocked.') }
        }
        if (-not $expected -or $expected -ne $program.version) { throw ('The recovery component version does not match '+$program.name+'.') }
        $components+=[pscustomobject]@{name=$program.name;version=$expected;component=$component}
    }
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $apps=@()
    foreach ($app in $Inventory.storeApps) {
        $candidates=@()
        foreach ($file in @(Get-ChildItem -LiteralPath (Join-Path $ExpandedPath 'Display.Driver\NVCPL') -Filter '*.appx' -File -ErrorAction Stop)) {
            $archive=[IO.Compression.ZipFile]::OpenRead($file.FullName)
            try {
                $entry=$archive.GetEntry('AppxManifest.xml')
                if (-not $entry) { throw 'The Control Panel installer has no package manifest.' }
                $reader=[IO.StreamReader]::new($entry.Open())
                try { $xml=[xml]$reader.ReadToEnd() } finally { $reader.Dispose() }
                $identity=$xml.Package.Identity
                if ($identity.Name -eq $app.Name -and $identity.Version -eq $app.Version -and $identity.ProcessorArchitecture -eq 'x64') {
                    $signature=Get-AuthenticodeSignature -LiteralPath $file.FullName
                    if ($signature.Status -ne 'Valid') { throw 'The Control Panel package signature is invalid.' }
                    $license=Join-Path $file.DirectoryName ($file.BaseName+'_License1.xml')
                    if (-not (Test-Path -LiteralPath $license -PathType Leaf)) { throw 'The offline Control Panel license is missing.' }
                    $candidates+=[pscustomobject]@{name=$app.Name;version=$app.Version;file=('Display.Driver\NVCPL\'+$file.Name);license=('Display.Driver\NVCPL\'+[IO.Path]::GetFileName($license))}
                }
            } finally { $archive.Dispose() }
        }
        if ($candidates.Count -ne 1) { throw ('The original Store package is not available offline: '+$app.Name+' '+$app.Version) }
        $apps+=$candidates[0]
    }
    $exactInstaller=@($matchesFound | Where-Object requiresExportedDriver).Count -eq 0
    [pscustomobject]@{schemaVersion=1;driverVersion=$versions[0];publicVersion=$publicVersion;drivers=$matchesFound;components=$components;storeApps=$apps;companionResourcesMatched=$true;originalDriverInstallerMatched=$exactInstaller;canRestore=$false}
}

function Export-TaC9GpuRecoveryResources {
    param([Parameter(Mandatory)]$Inventory,[Parameter(Mandatory)][string]$Destination,[string]$Extractor,[string]$NpiExecutable,[string]$SourceInstaller)
    if (-not $Extractor) {
        if (-not $NpiExecutable) { throw 'The bundled recovery extractor could not be located.' }
        if (Get-Command TaC9-FindRoot -ErrorAction SilentlyContinue) {
            $suiteRoot=TaC9-FindRoot -Start (Split-Path $NpiExecutable -Parent)
            $Extractor=Join-Path $suiteRoot 'Update\Extractor\7z.exe'
        }
        if (-not $Extractor -or -not (Test-Path -LiteralPath $Extractor -PathType Leaf)) {
            $suiteRoot=Split-Path $NpiExecutable -Parent
            foreach ($level in 1..4) { $suiteRoot=Split-Path $suiteRoot -Parent }
            $Extractor=Join-Path $suiteRoot 'Update\Extractor\7z.exe'
        }
    }
    if (-not (Test-Path -LiteralPath $Extractor -PathType Leaf)) { throw 'The bundled recovery extractor is missing.' }
    if (Test-Path -LiteralPath $Destination) { throw 'Recovery resource destination must be new.' }
    [void](New-Item -ItemType Directory -Path $Destination -ErrorAction Stop)
    $versions=@($Inventory.gpu.DriverVersion | Sort-Object -Unique)
    if ($versions.Count -ne 1) { throw 'Mixed GPU versions are not supported.' }
    $version=Get-TaC9NvidiaPublicVersion $versions[0]
    $name=$version+'-desktop-win10-win11-64bit-international-dch-whql.exe'
    $installer=Join-Path $Destination 'original-driver.exe'
    $url='https://us.download.nvidia.com/Windows/'+$version+'/'+$name
    if ($SourceInstaller) { Copy-Item -LiteralPath $SourceInstaller -Destination $installer -ErrorAction Stop }
    else {
        $previousProtocol=[Net.ServicePointManager]::SecurityProtocol
        try {
            [Net.ServicePointManager]::SecurityProtocol=$previousProtocol -bor [Net.SecurityProtocolType]::Tls12
            Invoke-WebRequest -Uri $url -OutFile $installer -UseBasicParsing -TimeoutSec 600 -ErrorAction Stop
        } finally { [Net.ServicePointManager]::SecurityProtocol=$previousProtocol }
    }
    Assert-TaC9NvidiaInstallerSignature $installer
    $expanded=Join-Path $Destination 'expanded'
    # Extract data with the bundled archive tool; never launch the installer.
    & $Extractor x $installer ('-o'+$expanded) -y -bso0 -bsp0
    if ($LASTEXITCODE -ne 0) { throw 'The original driver installer could not be extracted.' }
    $result=Test-TaC9GpuRecoveryResourceContents -Inventory $Inventory -ExpandedPath $expanded
    $result | Add-Member NoteProperty installerSha256 (Get-FileHash -LiteralPath $installer -Algorithm SHA256).Hash
    $result | Add-Member NoteProperty sourceUrl $url
    Write-TaC9GpuBackupJson (Join-Path $Destination 'resources.json') $result
    $result
}

function New-TaC9GpuBackupInWorker {
    param([Parameter(Mandatory)][string]$Root,[Parameter(Mandatory)][string]$NpiExecutable,[string]$SourceInstaller)
    $ErrorActionPreference='Stop'
    $names=@(
        'Write-TaC9GpuBackupJson','Assert-TaC9GpuCheckpointRetirementAllowed','Assert-TaC9GpuDriverReplacementIdle','Get-TaC9GpuBackupFiles','Get-TaC9GpuBackupInventory',
        'Export-TaC9GpuBackupDriver','Export-TaC9GpuBackupProfiles','Test-TaC9GpuBackupIntegrity',
        'Remove-TaC9ManagedGpuBackup','Invoke-TaC9GpuBackupCaptureCore','New-TaC9GpuBackupCapture',
        'Initialize-TaC9GpuBackupFileApi','Get-TaC9GpuDriverRetirement',
        'Get-TaC9GpuRecoveryHostIdentity','Assert-TaC9GpuRecoveryOwner','Assert-TaC9GpuRecoveryFiles',
        'Get-TaC9NvidiaPublicVersion','Assert-TaC9NvidiaInstallerSignature','Test-TaC9GpuRecoveryResourceContents','Export-TaC9GpuRecoveryResources',
        'Get-TaC9GpuStateDirectories','Get-TaC9GpuStatePermissions','Copy-TaC9GpuStateFolder','Get-TaC9GpuRegistryTree',
        'Export-TaC9GpuApplicationState','Export-TaC9GpuDisplayState','Test-TaC9GpuProfileRestorePreview',
        'Initialize-TaC9NvidiaDisplayTuner','Get-TaC9GpuServiceInventory','Get-TaC9GpuProfileContentFingerprint'
    )
    $definitions=[Collections.Generic.List[string]]::new()
    foreach ($name in $names) {
        $command=Get-Command -Name $name -CommandType Function -ErrorAction Stop
        $definitions.Add(('function '+$name+" {`r`n"+$command.Definition+"`r`n}"))
    }
    $finder=Get-Command TaC9-FindRoot -CommandType Function -ErrorAction SilentlyContinue
    if ($finder) { $definitions.Add("function TaC9-FindRoot {`r`n"+$finder.Definition+"`r`n}") }
    $work=Join-Path ([IO.Path]::GetTempPath()) ('TaC9-GpuBackup-'+[guid]::NewGuid().ToString('N'))
    [void](New-Item -ItemType Directory -Path $work -ErrorAction Stop)
    $scriptPath=Join-Path $work 'capture.ps1'
    $requestPath=Join-Path $work 'request.json'
    $resultPath=Join-Path $work 'result.json'
    $source="param([Parameter(Mandatory)][string]`$RequestPath)`r`n`$ErrorActionPreference='Stop'`r`n"+($definitions -join "`r`n")+@'

$configuration=Get-Content -LiteralPath $RequestPath -Raw | ConvertFrom-Json
try {
    $result=New-TaC9GpuBackupCapture -Root $configuration.root -NpiExecutable $configuration.npiExecutable -SourceInstaller $configuration.sourceInstaller
    Write-TaC9GpuBackupJson $configuration.resultPath ([pscustomobject]@{success=$true;capture=$result})
    exit 0
} catch {
    Write-TaC9GpuBackupJson $configuration.resultPath ([pscustomobject]@{success=$false;error=$_.Exception.Message})
    exit 1
}
'@
    $process=$null
    try {
        [IO.File]::WriteAllText($scriptPath,$source,[Text.UTF8Encoding]::new($true))
        Write-TaC9GpuBackupJson $requestPath ([pscustomobject]@{root=[IO.Path]::GetFullPath($Root);npiExecutable=$NpiExecutable;sourceInstaller=$SourceInstaller;resultPath=$resultPath})
        $start=[Diagnostics.ProcessStartInfo]::new()
        $start.FileName=Join-Path $env:WINDIR 'System32\WindowsPowerShell\v1.0\powershell.exe'
        $start.Arguments='-NoProfile -NonInteractive -ExecutionPolicy Bypass -File "'+$scriptPath+'" -RequestPath "'+$requestPath+'"'
        $start.WorkingDirectory=$work
        $start.UseShellExecute=$false;$start.CreateNoWindow=$true;$start.WindowStyle='Hidden'
        $start.RedirectStandardOutput=$true;$start.RedirectStandardError=$true
        $process=[Diagnostics.Process]::new();$process.StartInfo=$start
        if (-not $process.Start()) { throw 'The GPU backup helper could not start.' }
        $stdout=$process.StandardOutput.ReadToEndAsync();$stderr=$process.StandardError.ReadToEndAsync()
        if (-not $process.WaitForExit(1800000)) {
            # This child only captures data. Stop its own extraction/capture
            # process tree on timeout; no driver installer runs in this worker.
            if (-not $process.HasExited) { & (Join-Path $env:WINDIR 'System32\taskkill.exe') /PID $process.Id /T /F | Out-Null }
            throw 'GPU backup timed out. Driver changes were not started; check the retained backup before retrying.'
        }
        $null=$stdout.Result
        $errorText=$stderr.Result
        if (-not (Test-Path -LiteralPath $resultPath -PathType Leaf)) { throw ('The GPU backup helper did not return a result. '+$errorText) }
        $response=Get-Content -LiteralPath $resultPath -Raw | ConvertFrom-Json
        if ($process.ExitCode -ne 0 -or -not $response.success) { throw [string]$response.error }
        $capture=$response.capture
        $absoluteRoot=[IO.Path]::GetFullPath($Root).TrimEnd('\')
        $absoluteCapture=[IO.Path]::GetFullPath([string]$capture.backupPath).TrimEnd('\')
        if ([IO.Path]::GetDirectoryName($absoluteCapture) -ine $absoluteRoot -or [IO.Path]::GetFileName($absoluteCapture) -notmatch '^[a-f0-9]{32}$') { throw 'The backup helper returned a path outside the managed backup folder.' }
        $verification=Test-TaC9GpuBackupIntegrity $absoluteCapture
        if (-not $verification.valid) { throw $verification.reason }
        $capture
    } finally {
        if ($process) { $process.Dispose() }
        # Remove only the three files created by this invocation. No recursive
        # removal of a caller-supplied path or another application's temp files.
        foreach ($file in @($scriptPath,$requestPath,$resultPath)) {
            if (Test-Path -LiteralPath $file -PathType Leaf) { Remove-Item -LiteralPath $file -Force -ErrorAction SilentlyContinue }
        }
        if (Test-Path -LiteralPath $work -PathType Container) { Remove-Item -LiteralPath $work -ErrorAction SilentlyContinue }
    }
}

function Get-TaC9GpuStateDirectories {
    param([Parameter(Mandatory)][string]$Root)
    $pending=[Collections.Generic.Queue[IO.DirectoryInfo]]::new()
    $pending.Enqueue([IO.DirectoryInfo]::new($Root))
    $prefix=$Root.TrimEnd('\')+'\'
    ''
    while ($pending.Count) {
        foreach ($directory in $pending.Dequeue().EnumerateDirectories()) {
            if ($directory.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'Linked NVIDIA data folders are unsupported.' }
            $directory.FullName.Substring($prefix.Length)
            $pending.Enqueue($directory)
        }
    }
}

function Get-TaC9GpuStatePermissions {
    param([Parameter(Mandatory)][string]$Root,[Parameter(Mandatory)]$Files,[Parameter(Mandatory)]$Directories)
    $section=[Security.AccessControl.AccessControlSections]::Access -bor [Security.AccessControl.AccessControlSections]::Owner -bor [Security.AccessControl.AccessControlSections]::Group
    foreach ($entry in @(@($Directories | ForEach-Object {[pscustomobject]@{path=$_;directory=$true}})+@($Files | ForEach-Object {[pscustomobject]@{path=$_.path;directory=$false}}))) {
        $path=if ($entry.path) { $Root.TrimEnd('\')+'\'+$entry.path } else { $Root }
        $item=if ($entry.directory) { [IO.DirectoryInfo]::new($path) } else { [IO.FileInfo]::new($path) }
        if ($item.Attributes -band [IO.FileAttributes]::Encrypted) { throw 'Encrypted NVIDIA data requires additional recovery support.' }
        $security=if ($PSVersionTable.PSEdition -eq 'Desktop') { $item.GetAccessControl($section) } else { [IO.FileSystemAclExtensions]::GetAccessControl($item,$section) }
        [pscustomobject]@{path=$entry.path;directory=$entry.directory;sddl=$security.GetSecurityDescriptorSddlForm($section)}
    }
}

function Copy-TaC9GpuStateFolder {
    param([Parameter(Mandatory)][string]$Source,[Parameter(Mandatory)][string]$Destination)
    if (-not [IO.Directory]::Exists($Source)) { return [pscustomobject]@{exists=$false;files=0} }
    $before=@(Get-TaC9GpuBackupFiles -Root $Source | Sort-Object path)
    $directories=@(Get-TaC9GpuStateDirectories $Source | Sort-Object)
    $permissions=@(Get-TaC9GpuStatePermissions -Root $Source -Files $before -Directories $directories)
    [void](New-Item -ItemType Directory -Path $Destination -Force -ErrorAction Stop)
    foreach ($directory in $directories) { if ($directory) { [void][IO.Directory]::CreateDirectory((Join-Path $Destination $directory)) } }
    foreach ($file in $before) {
        $target = Join-Path $Destination $file.path
        [void](New-Item -ItemType Directory -Path (Split-Path $target -Parent) -Force -ErrorAction Stop)
        $inputStream=[IO.File]::Open(($Source.TrimEnd('\')+'\'+$file.path),[IO.FileMode]::Open,[IO.FileAccess]::Read,([IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete))
        try {
            $outputStream=[IO.File]::Open($target,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
            try { $inputStream.CopyTo($outputStream);$outputStream.Flush($true) } finally { $outputStream.Dispose() }
        } finally { $inputStream.Dispose() }
    }
    $after=@(Get-TaC9GpuBackupFiles -Root $Source | Sort-Object path)
    $copied=@(Get-TaC9GpuBackupFiles -Root $Destination | Sort-Object path)
    $expected=ConvertTo-Json -InputObject $before -Compress
    if ($expected -cne (ConvertTo-Json -InputObject $after -Compress) -or $expected -cne (ConvertTo-Json -InputObject $copied -Compress)) {
        $differences=@(Compare-Object $before $copied -Property path,bytes,sha256 | Select-Object -First 3)
        throw ("NVIDIA data capture mismatch: $Source; source=$($before.Count), copy=$($copied.Count); " + ($differences | ConvertTo-Json -Compress))
    }
    $afterDirectories=@(Get-TaC9GpuStateDirectories $Source | Sort-Object)
    if ((ConvertTo-Json -InputObject $directories -Compress) -cne (ConvertTo-Json -InputObject $afterDirectories -Compress)) { throw 'NVIDIA folder structure changed during capture.' }
    [pscustomobject]@{exists=$true;files=$copied.Count;directories=$directories;permissions=$permissions}
}

function Get-TaC9GpuRegistryTree {
    param([Parameter(Mandatory)][Microsoft.Win32.RegistryHive]$Hive,[Parameter(Mandatory)][string]$SubKey)
    $base=[Microsoft.Win32.RegistryKey]::OpenBaseKey($Hive,[Microsoft.Win32.RegistryView]::Registry64)
    try {
        $root=$base.OpenSubKey($SubKey,$false)
        if (-not $root) { return [pscustomobject]@{hive=[string]$Hive;path=$SubKey;exists=$false;keys=@()} }
        $root.Dispose()
        $pending=[Collections.Generic.Queue[string]]::new()
        $pending.Enqueue('')
        $records=[Collections.Generic.List[object]]::new()
        while ($pending.Count) {
            $relative=$pending.Dequeue()
            $path=if ($relative) { $SubKey+'\'+$relative } else { $SubKey }
            $key=$base.OpenSubKey($path,$false)
            if (-not $key) { throw 'Registry state changed during capture.' }
            try {
                $values=@(foreach ($name in @($key.GetValueNames() | Sort-Object)) {
                    $kind=$key.GetValueKind($name)
                    $value=$key.GetValue($name,$null,[Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
                    [pscustomobject]@{name=$name;kind=[string]$kind;value=$value}
                })
                $records.Add([pscustomobject]@{path=$relative;values=$values})
                foreach ($child in @($key.GetSubKeyNames() | Sort-Object)) { $pending.Enqueue($(if ($relative) { $relative+'\'+$child } else { $child })) }
            } finally { $key.Dispose() }
        }
        [pscustomobject]@{hive=[string]$Hive;path=$SubKey;exists=$true;keys=@($records)}
    } finally { $base.Dispose() }
}

function Export-TaC9GpuApplicationState {
    param([Parameter(Mandatory)][string]$Destination)
    # Do not create or delete Windows shadow copies. Stable shared reads avoid
    # a Volsnap retention side effect observed with temporary snapshots.
    $scopes=@(
        @{id='common-nvidia';path=(Join-Path $env:ProgramData 'NVIDIA Corporation')},
        @{id='local-nvidia';path=(Join-Path $env:LOCALAPPDATA 'NVIDIA Corporation')},
        @{id='roaming-nvidia';path=(Join-Path $env:APPDATA 'NVIDIA Corporation')}
    )
    $packagesRoot=Join-Path $env:LOCALAPPDATA 'Packages'
    foreach ($package in @(Get-ChildItem -LiteralPath $packagesRoot -Directory -Force -ErrorAction Stop | Where-Object Name -Like 'NVIDIACorp.*')) {
        $scopes+=@{id=('store-'+$package.Name);path=$package.FullName}
    }
    $rows=@()
    foreach ($scope in $scopes) {
        $absolute=[IO.Path]::GetFullPath($scope.path)
        if ($absolute -notmatch '^[A-Za-z]:\\') { throw 'GPU app data on network paths is not supported.' }
        $copy=Copy-TaC9GpuStateFolder -Source $absolute -Destination (Join-Path $Destination $scope.id)
        if ((Test-Path -LiteralPath $absolute -PathType Container) -and -not $copy.exists) { throw 'An existing NVIDIA data folder was not readable.' }
        $rows+=[pscustomobject]@{id=$scope.id;source=$absolute;exists=$copy.exists;files=$copy.files;directories=@($copy.directories);permissions=@($copy.permissions)}
    }
    $registry=@(
        @{hive='LocalMachine';path='SOFTWARE\NVIDIA Corporation'},
        @{hive='LocalMachine';path='SOFTWARE\WOW6432Node\NVIDIA Corporation'},
        @{hive='CurrentUser';path='SOFTWARE\NVIDIA Corporation'},
        @{hive='LocalMachine';path='SYSTEM\CurrentControlSet\Services\nvlddmkm'}
    )
    $trees=@(foreach ($scope in $registry) { Get-TaC9GpuRegistryTree -Hive $scope.hive -SubKey $scope.path })
    $recheck=@(foreach ($scope in $registry) { Get-TaC9GpuRegistryTree -Hive $scope.hive -SubKey $scope.path })
    if (($trees | ConvertTo-Json -Depth 16 -Compress) -cne ($recheck | ConvertTo-Json -Depth 16 -Compress)) { throw 'NVIDIA registry settings changed during capture.' }
    [void](New-Item -ItemType Directory -Path $Destination -Force)
    Write-TaC9GpuBackupJson (Join-Path $Destination 'state.json') ([pscustomobject]@{schemaVersion=1;folders=$rows;registry=$trees;consistency='Shared reads with identical source hashes before and after copying; changes or locked files fail the capture. No Windows snapshots are used. Application recovery has not been verified.';coverage='Current user NVIDIA data and selected machine settings; installers and other user profiles are not included in this state section.';canRestore=$false})
}

function Export-TaC9GpuDisplayState {
    param([Parameter(Mandatory)][string]$Destination)
    Initialize-TaC9NvidiaDisplayTuner
    $result=[TaC9.Gpu.NvidiaDisplayTuner]::Capture($Destination)
    $nativeState=[TaC9.Gpu.NvidiaDisplayTuner]::CaptureRecoveryState()
    [TaC9.Gpu.NvidiaDisplayTuner]::ValidateRecoveryState($nativeState)
    Write-TaC9GpuBackupJson (Join-Path $Destination 'native-display-state.json') ([pscustomobject]@{schemaVersion=1;displays=@($nativeState);canRestore=$false})
    $monitors=@(Get-CimInstance -Namespace root\wmi -ClassName WmiMonitorID -ErrorAction Stop | Select-Object InstanceName,Active,ManufacturerName,ProductCodeID,SerialNumberID,UserFriendlyName)
    Write-TaC9GpuBackupJson (Join-Path $Destination 'capture.json') ([pscustomobject]@{schemaVersion=1;monitors=$monitors;warnings=@($result.Warnings);displayCount=$result.Displays.Count;canRestore=$false})
}

function Test-TaC9GpuProfileRestorePreview {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$BackupPath,[Parameter(Mandatory)][string]$NpiExecutable,[Parameter(Mandatory)][string]$WorkingDirectory,[ValidateSet('Binary','Text')][string]$Format='Text')
    $integrity=Test-TaC9GpuBackupIntegrity -BackupPath $BackupPath
    if (-not $integrity.valid) { throw $integrity.reason }
    $profile=Join-Path $BackupPath 'payload\profiles.nvapi'
    $temporary=Join-Path ([IO.Path]::GetFullPath($WorkingDirectory)) ([guid]::NewGuid().ToString('N'))
    [void](New-Item -ItemType Directory -Path $temporary -Force -ErrorAction Stop)
    $before=Join-Path $temporary 'live-before.nvapi'
    $after=Join-Path $temporary 'live-after.nvapi'
    $preview=Join-Path $temporary 'preview.nvapi'
    $previewText=Join-Path $temporary 'preview.txt'
    $session=[IntPtr]::Zero
    $delegates=@{}
    try {
        Export-TaC9GpuBackupProfiles -NpiExecutable $NpiExecutable -Destination $before -TextDestination ($before+'.txt')
        $assembly=[Reflection.Assembly]::LoadFrom((Resolve-Path -LiteralPath $NpiExecutable -ErrorAction Stop).Path)
        $type=$assembly.GetType('nvidiaProfileInspector.Native.NVAPI2.NvapiDrsWrapper',$true)
        $flags=[Reflection.BindingFlags]::Public -bor [Reflection.BindingFlags]::Instance
        $instance=$type.GetProperty('Instance',([Reflection.BindingFlags]::Public -bor [Reflection.BindingFlags]::Static)).GetValue($null,$null)
        # SaveSettings (the live commit operation) is deliberately not loaded.
        foreach ($name in @('DRS_CreateSession','DRS_DestroySession','DRS_LoadSettings','DRS_RestoreAllDefaults','DRS_LoadSettingsFromFile','DRS_LoadSettingsFromFileEx','DRS_SaveSettingsToFile','DRS_SaveSettingsToFileEx')) {
            $field=$type.GetField($name,$flags)
            if (-not $field) { throw "NVAPI recovery function is missing: $name" }
            $delegates[$name]=$field.GetValue($instance)
            if (-not $delegates[$name]) { throw "NVAPI recovery function is unavailable: $name" }
        }
        $arguments=[object[]]@([IntPtr]::Zero)
        $status=$delegates.DRS_CreateSession.DynamicInvoke($arguments)
        $session=[IntPtr]$arguments[0]
        if ([int]$status -ne 0 -or $session -eq [IntPtr]::Zero) { throw 'NVAPI recovery session could not be created.' }
        foreach ($name in @('DRS_LoadSettings','DRS_RestoreAllDefaults')) {
            $status=$delegates[$name].DynamicInvoke([object[]]@($session))
            if ([int]$status -ne 0) { throw "$name failed with status $status." }
        }
        $importPath=if ($Format -eq 'Text') { Join-Path $BackupPath 'payload\profiles.txt' } else { $profile }
        $importMethod=if ($Format -eq 'Text') { 'DRS_LoadSettingsFromFileEx' } else { 'DRS_LoadSettingsFromFile' }
        $status=$delegates[$importMethod].DynamicInvoke([object[]]@($session,[Text.StringBuilder]::new($importPath)))
        if ([int]$status -ne 0) { throw "The saved NVIDIA profiles could not be loaded: $status" }
        $status=$delegates.DRS_SaveSettingsToFile.DynamicInvoke([object[]]@($session,[Text.StringBuilder]::new($preview)))
        if ([int]$status -ne 0) { throw "The recovery preview could not be exported: $status" }
        $status=$delegates.DRS_SaveSettingsToFileEx.DynamicInvoke([object[]]@($session,[Text.StringBuilder]::new($previewText)))
        if ([int]$status -ne 0) { throw "The recovery text preview could not be exported: $status" }
        $status=$delegates.DRS_DestroySession.DynamicInvoke([object[]]@($session))
        $session=[IntPtr]::Zero
        if ([int]$status -ne 0) { throw 'NVAPI recovery preview session did not close successfully.' }
        Export-TaC9GpuBackupProfiles -NpiExecutable $NpiExecutable -Destination $after -TextDestination ($after+'.txt')
        $originalHash=(Get-FileHash -LiteralPath $profile -Algorithm SHA256).Hash
        $previewHash=(Get-FileHash -LiteralPath $preview -Algorithm SHA256).Hash
        $savedText=Join-Path $BackupPath 'payload\profiles.txt'
        # NVAPI can reorder records without changing a profile. Compare every
        # exported setting within its owning profile; retain binary hashes only
        # as diagnostics. This preview never commits changes to the live DRS.
        $savedFingerprint=Get-TaC9GpuProfileContentFingerprint $savedText
        $beforeFingerprint=Get-TaC9GpuProfileContentFingerprint ($before+'.txt')
        $afterFingerprint=Get-TaC9GpuProfileContentFingerprint ($after+'.txt')
        $previewFingerprint=Get-TaC9GpuProfileContentFingerprint $previewText
        $unchanged=$beforeFingerprint -ceq $afterFingerprint
        $liveMatchesBackup=$beforeFingerprint -ceq $savedFingerprint
        $textMatches=$savedFingerprint -ceq $previewFingerprint
        $differenceCount=if (Test-Path -LiteralPath $savedText) { @(Compare-Object ([IO.File]::ReadAllLines($savedText)) ([IO.File]::ReadAllLines($previewText))).Count } else { -1 }
        [pscustomobject]@{format=$Format;previewMatchesBackup=$textMatches;textMatchesBackup=$textMatches;textLineDifferences=$differenceCount;liveProfilesUnchanged=$unchanged;liveMatchesBackup=$liveMatchesBackup;binaryPreviewMatchesBackup=($originalHash -ceq $previewHash);originalHash=$originalHash;previewHash=$previewHash;committed=$false;canRestore=$false}
    } finally {
        if ($session -ne [IntPtr]::Zero -and $delegates.DRS_DestroySession) { [void]$delegates.DRS_DestroySession.DynamicInvoke([object[]]@($session)) }
        # Fixed generated files only; do not recursively delete a supplied path.
        foreach ($file in @($before,($before+'.txt'),$after,($after+'.txt'),$preview,$previewText)) { if (Test-Path -LiteralPath $file -PathType Leaf) { Remove-Item -LiteralPath $file -Force -ErrorAction Stop } }
        if (Test-Path -LiteralPath $temporary) { Remove-Item -LiteralPath $temporary -ErrorAction Stop }
    }
}

function Get-TaC9GpuProfileContentFingerprint {
    param([Parameter(Mandatory)][string]$Path)
    # NVIDIA may reorder database entries when loading the saved raw files.
    # Preserve every exported value and its owning profile, including internal
    # flags, while ignoring only record order and blank formatting lines.
    $profiles=[Collections.Generic.Dictionary[string,object]]::new([StringComparer]::Ordinal)
    $globals=[Collections.Generic.List[string]]::new()
    $name=$null;$body=$null
    foreach ($line in [IO.File]::ReadAllLines($Path)) {
        $record=$line.TrimStart()
        if (-not $record.Trim().Length) { continue }
        if ($record -match '^Profile "') {
            if ($null -ne $name -or $profiles.ContainsKey($record)) { throw 'Invalid or duplicate NVIDIA profile record.' }
            $name=$record;$body=[Collections.Generic.List[string]]::new()
        } elseif ($record -eq 'EndProfile') {
            if ($null -eq $name) { throw 'Unexpected NVIDIA profile terminator.' }
            $profiles.Add($name,$body);$name=$null;$body=$null
        } elseif ($null -ne $name) { $body.Add($record) }
        else { $globals.Add($record) }
    }
    if ($null -ne $name -or $profiles.Count -eq 0 -or $globals.Count -ne 2 -or -not @($globals | Where-Object {$_ -match '^BaseProfile "'}).Count -or -not @($globals | Where-Object {$_ -match '^SelectedGlobalProfile "'}).Count) { throw 'The NVIDIA profile export is incomplete.' }
    $text=[Text.StringBuilder]::new()
    $globals.Sort([StringComparer]::Ordinal)
    foreach ($record in $globals) { [void]$text.Append($record.Length).Append(':').Append($record) }
    $names=[string[]]@($profiles.Keys);[array]::Sort($names,[StringComparer]::Ordinal)
    foreach ($key in $names) {
        [void]$text.Append($key.Length).Append(':').Append($key)
        $items=$profiles[$key];$items.Sort([StringComparer]::Ordinal)
        [void]$text.Append('[').Append($items.Count).Append(']')
        foreach ($record in $items) { [void]$text.Append($record.Length).Append(':').Append($record) }
    }
    $algorithm=[Security.Cryptography.SHA256]::Create()
    try { [BitConverter]::ToString($algorithm.ComputeHash([Text.Encoding]::UTF8.GetBytes($text.ToString()))).Replace('-','') }
    finally { $algorithm.Dispose() }
}

function Invoke-TaC9GpuProfileSessionRestore {
    param([Parameter(Mandatory)][string]$NpiExecutable,[Parameter(Mandatory)][string]$TextPath,[Parameter(Mandatory)][string]$ExpectedBinaryPath,[Parameter(Mandatory)][string]$PreviewPath)
    Assert-TaC9GpuRollbackReady
    # Live testing showed that text import can differ after DRS_SaveSettings
    # despite matching in an isolated session. It cannot provide exact rollback.
    throw 'Text-based profile rollback is disabled. Restore the saved NVIDIA database files instead.'
}

function Restore-TaC9GpuProfiles {
    param([Parameter(Mandatory)][string]$BackupPath,[Parameter(Mandatory)][string]$NpiExecutable)
    Assert-TaC9GpuRollbackReady
    $ErrorActionPreference='Stop'
    $root=Split-Path ([IO.Path]::GetFullPath($BackupPath)) -Parent
    $lock=[IO.File]::Open((Join-Path $root 'capture.lock'),[IO.FileMode]::OpenOrCreate,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)
    $temporary=$null
    try {
        if (@(Get-ChildItem -LiteralPath $BackupPath -Directory -Force -Filter 'profile-restore-*' -ErrorAction Stop).Count) { throw 'An unfinished profile restore must be recovered before trying again.' }
        $integrity=Test-TaC9GpuBackupIntegrity $BackupPath
        if (-not $integrity.valid) { throw $integrity.reason }
        $saved=Get-Content -LiteralPath (Join-Path $BackupPath 'payload\inventory.json') -Raw | ConvertFrom-Json
        $current=Get-TaC9GpuBackupInventory
        $expected=@($saved.gpu | Sort-Object PNPDeviceID | Select-Object PNPDeviceID,DriverVersion)
        $actual=@($current.gpu | Sort-Object PNPDeviceID | Select-Object PNPDeviceID,DriverVersion)
        if ((ConvertTo-Json -InputObject $expected -Compress) -cne (ConvertTo-Json -InputObject $actual -Compress)) { throw 'Restore the original GPU driver and hardware before restoring its profiles.' }
        # The application-data phase restores Drs before this process loads NPI.
        # Export for verification only; never import text or commit a DRS session.
        $temporary=Join-Path $BackupPath ('profile-verify-'+[guid]::NewGuid().ToString('N')+'.nvapi')
        Export-TaC9GpuBackupProfiles -NpiExecutable $NpiExecutable -Destination $temporary -TextDestination ($temporary+'.txt')
        if ((Get-TaC9GpuProfileContentFingerprint ($temporary+'.txt')) -cne (Get-TaC9GpuProfileContentFingerprint (Join-Path $BackupPath 'payload\profiles.txt'))) {
            throw 'Restore the saved NVIDIA database files before continuing. The live profiles were not changed by this verification.'
        }
        [pscustomobject]@{profilesRestored=$true;verified=$true;method='SavedDatabaseFiles';fullGpuRestore=$false}
    } finally {
        try { if ($temporary) { foreach ($file in @($temporary,($temporary+'.txt'))) { if (Test-Path -LiteralPath $file) { Remove-Item -LiteralPath $file -Force -ErrorAction Stop } } } }
        finally { $lock.Dispose() }
    }
}

function Read-TaC9GpuProfileRecords {
    param([Parameter(Mandatory)][string]$Path,[switch]$Defaults)
    $profiles=[Collections.Generic.Dictionary[string,object]]::new([StringComparer]::Ordinal)
    $globals=[Collections.Generic.Dictionary[string,int]]::new([StringComparer]::Ordinal)
    $name=$null;$body=$null;$settingIds=$null
    foreach($line in [IO.File]::ReadAllLines($Path)) {
        $record=$line.TrimStart()
        if(-not $record.Trim().Length) {continue}
        if($record -match '^Profile "') {
            if($null -ne $name -or $profiles.ContainsKey($record)) {throw 'Invalid or duplicate NVIDIA profile.'}
            $name=$record;$body=[Collections.Generic.Dictionary[string,int]]::new([StringComparer]::Ordinal)
            $settingIds=[Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
        } elseif($record -eq 'EndProfile') {
            if($null -eq $name) {throw 'Unexpected NVIDIA profile terminator.'}
            $profiles.Add($name,$body);$name=$null
        } else {
            if($null -ne $name -and $record -match '^Setting(?:String|Binary)? (ID_0x[0-9a-fA-F]+) =') {
                $settingKey=$Matches[1]+':'+[string]($record -match 'UserSpecified=true')
                # NVAPI exports the predefined value and its user override as
                # separate records with the same setting ID.
                if(-not $settingIds.Add($settingKey)) {throw 'Duplicate NVIDIA setting in the same default/override scope.'}
            }
            $target=if($null -ne $name) {$body} else {$globals}
            if($target.ContainsKey($record)) {$target[$record]++} else {$target.Add($record,1)}
        }
    }
    $base=@($globals.Keys | Where-Object {$_ -match '^BaseProfile "'})
    $selected=@($globals.Keys | Where-Object {$_ -match '^SelectedGlobalProfile "'})
    if($null -ne $name -or -not $profiles.Count -or $base.Count -ne 1 -or
       (-not $Defaults -and ($selected.Count -ne 1 -or $globals.Count -ne 2)) -or
       ($Defaults -and ($selected.Count -gt 1 -or $globals.Count -ne (1+$selected.Count)))) {throw 'The NVIDIA profile export is incomplete.'}
    [pscustomobject]@{globals=$globals;profiles=$profiles}
}

function Test-TaC9InstalledProfileRecords {
    param([Parameter(Mandatory)][string]$ExpectedPath,[Parameter(Mandatory)][string]$ActualPath,[Parameter(Mandatory)][string]$DefaultsPath)
    $expected=Read-TaC9GpuProfileRecords $ExpectedPath
    $actual=Read-TaC9GpuProfileRecords $ActualPath
    $defaults=Read-TaC9GpuProfileRecords $DefaultsPath -Defaults
    foreach($key in $expected.globals.Keys) {
        if(-not $actual.globals.ContainsKey($key) -or $actual.globals[$key] -ne $expected.globals[$key]) {throw 'The selected NVIDIA global profile changed after restart.'}
    }
    if($actual.globals.Count -ne $expected.globals.Count) {throw 'Unexpected NVIDIA global profile metadata.'}
    foreach($name in $expected.profiles.Keys) {
        if(-not $actual.profiles.ContainsKey($name)) {throw 'An installed NVIDIA profile is missing after restart.'}
        foreach($record in $expected.profiles[$name].Keys) {
            if(-not $actual.profiles[$name].ContainsKey($record) -or $actual.profiles[$name][$record] -lt $expected.profiles[$name][$record]) {throw ('An installed NVIDIA profile setting changed after restart: '+$name)}
        }
    }
    $added=0
    foreach($name in $actual.profiles.Keys) {
        if(-not $expected.profiles.ContainsKey($name) -and -not $defaults.profiles.ContainsKey($name)) {throw 'An unexpected NVIDIA profile appeared after restart.'}
        foreach($record in $actual.profiles[$name].Keys) {
            $count=$actual.profiles[$name][$record]
            if($expected.profiles.ContainsKey($name) -and $expected.profiles[$name].ContainsKey($record)) {$count-=$expected.profiles[$name][$record]}
            if($count -le 0) {continue}
            if($record -match 'UserSpecified=true' -or -not $defaults.profiles.ContainsKey($name) -or
               -not $defaults.profiles[$name].ContainsKey($record) -or $defaults.profiles[$name][$record] -lt $count) {throw ('Unexpected NVIDIA profile data appeared after restart: '+$name)}
            $added+=$count
        }
    }
    [pscustomobject]@{verified=$true;predefinedRecordsAdded=$added}
}

function Export-TaC9GpuPredefinedProfiles {
    param([Parameter(Mandatory)][string]$NpiExecutable,[Parameter(Mandatory)][string]$Destination)
    if(Test-Path -LiteralPath $Destination) {throw 'The default-profile export already exists.'}
    $assembly=[Reflection.Assembly]::LoadFrom((Resolve-Path -LiteralPath $NpiExecutable).Path)
    $type=$assembly.GetType('nvidiaProfileInspector.Native.NVAPI2.NvapiDrsWrapper',$true)
    $flags=[Reflection.BindingFlags]'Public,Instance,Static'
    $instance=$type.GetProperty('Instance',$flags).GetValue($null,$null)
    $delegates=@{}
    # Never load DRS_SaveSettings. Defaults exist only in an isolated session;
    # SaveSettingsToFileEx writes the diagnostic file, not the live database.
    foreach($name in @('DRS_CreateSession','DRS_DestroySession','DRS_LoadSettings','DRS_RestoreAllDefaults','DRS_SaveSettingsToFileEx')) {
        $field=$type.GetField($name,$flags)
        if(-not $field) {throw ('Missing NVAPI function: '+$name)}
        $delegates[$name]=$field.GetValue($instance)
        if(-not $delegates[$name]) {throw ('Unavailable NVAPI function: '+$name)}
    }
    $session=[IntPtr]::Zero
    try {
        $arguments=[object[]]@([IntPtr]::Zero)
        $status=$delegates.DRS_CreateSession.DynamicInvoke($arguments);$session=$arguments[0]
        if([int]$status -ne 0 -or $session -eq [IntPtr]::Zero) {throw 'Cannot create the default-profile inspection session.'}
        foreach($name in @('DRS_LoadSettings','DRS_RestoreAllDefaults')) {
            $status=$delegates[$name].DynamicInvoke([object[]]@($session))
            if([int]$status -ne 0) {throw ('Default-profile inspection failed at '+$name)}
        }
        $status=$delegates.DRS_SaveSettingsToFileEx.DynamicInvoke([object[]]@($session,[Text.StringBuilder]::new($Destination)))
        if([int]$status -ne 0) {throw 'Cannot export the NVIDIA predefined profiles.'}
    } finally {if($session -ne [IntPtr]::Zero) {$null=$delegates.DRS_DestroySession.DynamicInvoke([object[]]@($session))}}
    $null=Read-TaC9GpuProfileRecords $Destination -Defaults
}

function Get-TaC9GpuDriverRestorePlan {
    param([Parameter(Mandatory)][string]$BackupPath)
    $integrity=Test-TaC9GpuBackupIntegrity $BackupPath
    if (-not $integrity.valid) { throw $integrity.reason }
    $saved=Get-Content -LiteralPath (Join-Path $BackupPath 'payload\inventory.json') -Raw | ConvertFrom-Json
    $rows=@()
    foreach ($device in $saved.devices) {
        $package=@($saved.driverPackages | Where-Object Driver -EQ $device.InfName)
        if ($package.Count -ne 1 -or $package[0].Driver -notmatch '^oem[0-9]+\.inf$') { throw 'The original device package is missing or ambiguous.' }
        $infName=[IO.Path]::GetFileName($package[0].OriginalFileName)
        if ($infName -notmatch '^[a-zA-Z0-9_.-]+\.inf$') { throw 'Invalid original INF name.' }
        $folder=Join-Path $BackupPath ('payload\drivers\'+$package[0].Driver)
        $inf=Join-Path $folder $infName
        $text=[IO.File]::ReadAllText($inf)
        $version=[regex]::Match($text,'(?im)^\s*DriverVer\s*=\s*[^,]+,\s*([0-9.]+)\s*$')
        if (-not $version.Success -or $version.Groups[1].Value -ne $device.DriverVersion) { throw 'The exported driver has a different version from the saved device.' }
        $catalogs=@([regex]::Matches($text,'(?im)^\s*CatalogFile(?:\.[a-zA-Z0-9_.]+)?\s*=\s*([a-zA-Z0-9_.-]+\.cat)\s*$') | ForEach-Object {$_.Groups[1].Value} | Sort-Object -Unique)
        if (-not $catalogs.Count) { throw 'The exported driver has no catalog.' }
        foreach ($catalog in $catalogs) {
            $signature=Get-AuthenticodeSignature -LiteralPath (Join-Path $folder $catalog)
            if ($signature.Status -ne 'Valid') { throw 'The exported driver catalog is no longer trusted by Windows.' }
        }
        $hardwareIds=@((Get-PnpDeviceProperty -InstanceId $device.DeviceID -KeyName 'DEVPKEY_Device_HardwareIds' -ErrorAction Stop).Data)
        $hardwareId=@($hardwareIds | Where-Object { $_ -match '^(PCI\\VEN_10DE&DEV_[0-9A-F]{4}|HDAUDIO\\FUNC_01&VEN_10DE&DEV_[0-9A-F]{4})' } | Select-Object -First 1)
        $compatibleIds=@((Get-PnpDeviceProperty -InstanceId $device.DeviceID -KeyName 'DEVPKEY_Device_CompatibleIds' -ErrorAction Stop).Data)
        $infMatches=@(@($hardwareIds+$compatibleIds) | Where-Object { $_ -match '^(PCI\\VEN_10DE&DEV_[0-9A-F]{4}|HDAUDIO\\FUNC_01&VEN_10DE&DEV_[0-9A-F]{4})' -and [regex]::IsMatch($text,([regex]::Escape($_)+'(?=\s|$)'),'IgnoreCase') })
        # An INF can bind a generic compatible ID. The install call still uses
        # the most specific hardware ID so it cannot target unrelated models.
        if ($hardwareId.Count -ne 1 -or -not $infMatches.Count) { throw 'The connected device could not be matched to the original driver INF.' }
        $rows+=[pscustomobject]@{deviceId=$device.DeviceID;hardwareId=$hardwareId[0];version=$device.DriverVersion;infPath=$inf;infSha256=(Get-FileHash -LiteralPath $inf -Algorithm SHA256).Hash}
    }
    if (-not $rows.Count) { throw 'No original driver devices were found.' }
    [pscustomobject]@{devices=$rows;canRestore=$false;hardwareMatched=$true}
}

function Initialize-TaC9GpuDriverRestoreApi {
    if ('TaC9.Gpu.OriginalDriverInstaller' -as [type]) { return }
    Add-Type -TypeDefinition @'
using System;
using System.ComponentModel;
using System.Runtime.InteropServices;
namespace TaC9.Gpu {
    public static class OriginalDriverInstaller {
        [DllImport("newdev.dll", CharSet=CharSet.Unicode, SetLastError=true, ExactSpelling=true)]
        [return: MarshalAs(UnmanagedType.Bool)]
        private static extern bool UpdateDriverForPlugAndPlayDevicesW(IntPtr parent, string hardwareId, string infPath, uint flags, [MarshalAs(UnmanagedType.Bool)] out bool reboot);
        public static bool Install(string hardwareId, string infPath) {
            bool reboot;
            // FORCE permits restoration of an older version. NONINTERACTIVE
            // prevents an unattended restore from hiding an installer prompt.
            if (!UpdateDriverForPlugAndPlayDevicesW(IntPtr.Zero, hardwareId, infPath, 5, out reboot))
                throw new Win32Exception(Marshal.GetLastWin32Error());
            return reboot;
        }
    }
}
'@
}

function Restore-TaC9OriginalGpuDrivers {
    param([Parameter(Mandatory)][string]$BackupPath)
    Assert-TaC9GpuRollbackReady
    $ErrorActionPreference='Stop'
    $root=Split-Path ([IO.Path]::GetFullPath($BackupPath)) -Parent
    $lock=[IO.File]::Open((Join-Path $root 'capture.lock'),[IO.FileMode]::OpenOrCreate,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)
    try {
        $plan=Get-TaC9GpuDriverRestorePlan $BackupPath
        Initialize-TaC9GpuDriverRestoreApi
        $journal=[ordered]@{schemaVersion=1;backupId=[IO.Path]::GetFileName($BackupPath);stage='RestoringOriginalDrivers';startedUtc=[datetime]::UtcNow.ToString('o');devices=@();rebootRequired=$false;verified=$false}
        $journalPath=Join-Path $BackupPath 'driver-restore.json'
        Write-TaC9GpuBackupJson $journalPath $journal
        foreach ($device in $plan.devices) {
            $reboot=[TaC9.Gpu.OriginalDriverInstaller]::Install($device.hardwareId,$device.infPath)
            $journal.rebootRequired=$journal.rebootRequired -or $reboot
            $journal.devices+=@([pscustomobject]@{deviceId=$device.deviceId;requestedVersion=$device.version;rebootRequired=$reboot})
            Write-TaC9GpuBackupJson $journalPath $journal
        }
        if ($journal.rebootRequired) {
            $journal.stage='AwaitingRestart'
            Write-TaC9GpuBackupJson $journalPath $journal
            return [pscustomobject]@{driverRestored=$false;rebootRequired=$true;verified=$false}
        }
        $current=Get-TaC9GpuBackupInventory
        foreach ($device in $plan.devices) {
            $bound=@($current.devices | Where-Object DeviceID -EQ $device.deviceId)
            if ($bound.Count -ne 1 -or $bound[0].DriverVersion -ne $device.version) { throw 'The original driver version did not become active.' }
            $package=@($current.driverPackages | Where-Object Driver -EQ $bound[0].InfName)
            if ($package.Count -ne 1 -or (Get-FileHash -LiteralPath $package[0].OriginalFileName -Algorithm SHA256).Hash -cne $device.infSha256) { throw 'Windows did not activate the exact original driver package.' }
        }
        $journal.stage='OriginalDriversVerified';$journal.verified=$true
        Write-TaC9GpuBackupJson $journalPath $journal
        [pscustomobject]@{driverRestored=$true;rebootRequired=$false;verified=$true}
    } finally { $lock.Dispose() }
}

function Restore-TaC9GpuCompanionInstallers {
    param([Parameter(Mandatory)][string]$BackupPath)
    Assert-TaC9GpuRollbackReady
    $root=Split-Path ([IO.Path]::GetFullPath($BackupPath)) -Parent
    $lock=[IO.File]::Open((Join-Path $root 'capture.lock'),[IO.FileMode]::OpenOrCreate,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)
    try { Invoke-TaC9GpuCompanionRestoreCore -BackupPath $BackupPath } finally { $lock.Dispose() }
}

function Invoke-TaC9GpuCompanionRestoreCore {
    param([Parameter(Mandatory)][string]$BackupPath)
    Assert-TaC9GpuRollbackReady
    $ErrorActionPreference='Stop'
    $integrity=Test-TaC9GpuBackupIntegrity $BackupPath
    if (-not $integrity.valid) { throw $integrity.reason }
    $payload=Join-Path $BackupPath 'payload'
    $inventory=Get-Content -LiteralPath (Join-Path $payload 'inventory.json') -Raw | ConvertFrom-Json
    $resources=Join-Path $payload 'recovery-resources'
    Assert-TaC9NvidiaInstallerSignature (Join-Path $resources 'original-driver.exe')
    $expanded=Join-Path $resources 'expanded'
    # Content/version matching was recorded before DDU. Do not compare to the
    # old live DriverStore path here: it may no longer exist after cleanup.
    $metadata=Get-Content -LiteralPath (Join-Path $resources 'resources.json') -Raw | ConvertFrom-Json
    if (-not $metadata.companionResourcesMatched) { throw 'The original companion installers were not verified.' }
    $selected=[Collections.Generic.List[string]]::new()
    foreach ($component in $metadata.components) {
        switch ($component.component) {
            'Display.Driver' { if (-not $selected.Contains('Display.Driver')) { $selected.Add('Display.Driver') } }
            'PhysX' { if (-not $selected.Contains('Display.PhysX')) { $selected.Add('Display.PhysX') } }
            'NVI2' { } # The selected NVIDIA installer supplies its own core.
            default { throw 'This companion installer is not supported for restoration.' }
        }
    }
    if (-not $selected.Contains('Display.Driver')) { throw 'The original graphics installer component is missing.' }
    $journal=[ordered]@{schemaVersion=1;stage='RestoringCompanionInstallers';startedUtc=[datetime]::UtcNow.ToString('o');rebootRequired=$false;verified=$false}
    $journalPath=Join-Path $BackupPath 'companion-restore.json'
    Write-TaC9GpuBackupJson $journalPath $journal
    $start=[Diagnostics.ProcessStartInfo]::new()
    $start.FileName=Join-Path $expanded 'setup.exe'
    $start.WorkingDirectory=$expanded
    $start.Arguments='-s -n '+($selected -join ' ')
    $start.UseShellExecute=$false;$start.CreateNoWindow=$true;$start.WindowStyle='Hidden'
    $process=[Diagnostics.Process]::new();$process.StartInfo=$start
    try {
        if (-not $process.Start()) { throw 'The original NVIDIA installer could not start.' }
        $journal.processId=$process.Id
        Write-TaC9GpuBackupJson $journalPath $journal
        if (-not $process.WaitForExit(1800000)) {
            # Never kill a driver installer midway through a system change.
            $journal.stage='InstallerStillRunning'
            Write-TaC9GpuBackupJson $journalPath $journal
            throw 'The original NVIDIA installer is still running. Recovery must wait for that process to finish.'
        }
        if ($process.ExitCode -notin @(0,1)) { throw "The original NVIDIA installer failed with exit code $($process.ExitCode)." }
        $journal.rebootRequired=$process.ExitCode -eq 1
    } finally { $process.Dispose() }
    foreach ($app in $metadata.storeApps) {
        if ($app.name -ne 'NVIDIACorp.NVIDIAControlPanel' -or $app.file -notmatch '^Display\.Driver\\NVCPL\\[a-fA-F0-9]+\.appx$') { throw 'The saved app package is unsupported.' }
        $current=@(Get-AppxPackage -Name $app.name -ErrorAction Stop)
        if ($current.Count -eq 1 -and [string]$current[0].Version -eq $app.version) { continue }
        $package=Join-Path $expanded $app.file
        if ((Get-AuthenticodeSignature -LiteralPath $package).Status -ne 'Valid') { throw 'The original Control Panel package signature is invalid.' }
        Add-AppxPackage -Path $package -ForceUpdateFromAnyVersion -ErrorAction Stop
        $current=@(Get-AppxPackage -Name $app.name -ErrorAction Stop)
        if ($current.Count -ne 1 -or [string]$current[0].Version -ne $app.version) { throw 'The original Control Panel version was not restored.' }
    }
    # Verify every previously installed NVIDIA program, not just the exit code.
    $currentInventory=Get-TaC9GpuBackupInventory
    $expected=@($inventory.programs | Sort-Object name | Select-Object name,version)
    $actual=@($currentInventory.programs | Sort-Object name | Select-Object name,version)
    if ((ConvertTo-Json -InputObject $expected -Compress) -cne (ConvertTo-Json -InputObject $actual -Compress)) { throw 'The NVIDIA application inventory differs from the original setup.' }
    $journal.stage='CompanionInstallersVerified';$journal.verified=$true
    Write-TaC9GpuBackupJson $journalPath $journal
    [pscustomobject]@{companionInstallersRestored=$true;rebootRequired=$journal.rebootRequired;applicationDataRestored=$false;verified=$true}
}

function ConvertTo-TaC9GpuDisplayRecords {
    param([Parameter(Mandatory)]$Records)
    Initialize-TaC9NvidiaDisplayTuner
    foreach ($record in $Records) {
        $state=New-Object 'TaC9.Gpu.NvidiaDisplayTuner+RecoveryDisplayState'
        foreach ($name in @('DeviceName','MonitorInterface','DisplayId','NvidiaLuid','SourceGroup','WindowsMode','OutputColor','SourceMode','TargetMode','DigitalVibrance','Hue','GammaRegistry','OutputMode')) {
            if (-not $record.PSObject.Properties[$name]) { throw "The saved monitor record is missing $name." }
            $state.$name=$record.$name
        }
        $state
    }
}

function Get-TaC9GpuDisplayFingerprint {
    param([Parameter(Mandatory)]$Records)
    $normalized=@(foreach ($record in @($Records | Sort-Object MonitorInterface)) {
        $mode=[byte[]]$record.WindowsMode.Clone()
        # DISPLAY1/DISPLAY2 may be renamed on reinstallation. Monitor identity
        # is checked separately; the rest of DEVMODE must still match exactly.
        for ($index=0;$index -lt 64;$index++) { $mode[$index]=0 }
        [pscustomobject]@{
            monitor=$record.MonitorInterface.ToLowerInvariant()
            windowsMode=[Convert]::ToBase64String($mode)
            outputColor=[Convert]::ToBase64String($record.OutputColor)
            sourceMode=[Convert]::ToBase64String($record.SourceMode)
            targetMode=[Convert]::ToBase64String($record.TargetMode)
            vibrance=$record.DigitalVibrance;hue=$record.Hue;gamma=@($record.GammaRegistry);outputMode=$record.OutputMode
        }
    })
    ConvertTo-Json -InputObject $normalized -Depth 5 -Compress
}

function Restore-TaC9GpuDisplays {
    param([Parameter(Mandatory)][string]$BackupPath)
    Assert-TaC9GpuRollbackReady
    $ErrorActionPreference='Stop'
    $root=Split-Path ([IO.Path]::GetFullPath($BackupPath)) -Parent
    $lock=[IO.File]::Open((Join-Path $root 'capture.lock'),[IO.FileMode]::OpenOrCreate,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)
    try {
        $emergency=Join-Path $BackupPath 'display-before-restore.json'
        if (Test-Path -LiteralPath $emergency) { throw 'An unfinished monitor restore must be recovered before trying again.' }
        $integrity=Test-TaC9GpuBackupIntegrity $BackupPath
        if (-not $integrity.valid) { throw $integrity.reason }
        $saved=Get-Content -LiteralPath (Join-Path $BackupPath 'payload\display-state\native-display-state.json') -Raw | ConvertFrom-Json
        if ($saved.schemaVersion -ne 1) { throw 'Unsupported display recovery format.' }
        $records=@(ConvertTo-TaC9GpuDisplayRecords $saved.displays)
        [TaC9.Gpu.NvidiaDisplayTuner]::ValidateRecoveryState($records)
        $before=[TaC9.Gpu.NvidiaDisplayTuner]::CaptureRecoveryState()
        [TaC9.Gpu.NvidiaDisplayTuner]::ValidateRecoveryState($before)
        Write-TaC9GpuBackupJson $emergency ([pscustomobject]@{schemaVersion=1;displays=@($before)})
        try {
            [TaC9.Gpu.NvidiaDisplayTuner]::RestoreRecoveryState($records)
            $after=[TaC9.Gpu.NvidiaDisplayTuner]::CaptureRecoveryState()
            if ((Get-TaC9GpuDisplayFingerprint $records) -cne (Get-TaC9GpuDisplayFingerprint $after)) { throw 'The monitor settings did not match after restoration.' }
        } catch {
            $failure=$_.Exception.Message
            try {
                [TaC9.Gpu.NvidiaDisplayTuner]::RestoreRecoveryState($before)
                $after=[TaC9.Gpu.NvidiaDisplayTuner]::CaptureRecoveryState()
                if ((Get-TaC9GpuDisplayFingerprint $before) -cne (Get-TaC9GpuDisplayFingerprint $after)) { throw 'The immediate previous display settings could not be verified.' }
            } catch { throw "Display recovery needs attention. $failure The previous settings remain saved at $emergency. $($_.Exception.Message)" }
            Remove-Item -LiteralPath $emergency -Force
            throw "Display restore failed; the immediate previous settings were recovered. $failure"
        }
        Remove-Item -LiteralPath $emergency -Force
        [pscustomobject]@{displaySettingsRestored=$true;verified=$true;fullGpuRestore=$false}
    } finally { $lock.Dispose() }
}

function Undo-TaC9GpuDisplays {
    param([Parameter(Mandatory)][string]$BackupPath)
    Assert-TaC9GpuRollbackReady
    $ErrorActionPreference='Stop'
    $root=Split-Path ([IO.Path]::GetFullPath($BackupPath)) -Parent
    $lock=[IO.File]::Open((Join-Path $root 'capture.lock'),[IO.FileMode]::OpenOrCreate,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)
    try {
        $null=Assert-TaC9GpuRecoveryOwner $BackupPath
        $path=Join-Path $BackupPath 'display-before-restore.json'
        $saved=Get-Content -LiteralPath $path -Raw -ErrorAction Stop | ConvertFrom-Json
        if ($saved.schemaVersion -ne 1) { throw 'Unsupported previous monitor snapshot.' }
        $records=@(ConvertTo-TaC9GpuDisplayRecords $saved.displays)
        [TaC9.Gpu.NvidiaDisplayTuner]::ValidateRecoveryState($records)
        [TaC9.Gpu.NvidiaDisplayTuner]::RestoreRecoveryState($records)
        $after=@([TaC9.Gpu.NvidiaDisplayTuner]::CaptureRecoveryState())
        if ((Get-TaC9GpuDisplayFingerprint $records) -cne (Get-TaC9GpuDisplayFingerprint $after)) { throw 'Previous monitor settings did not verify; the recovery snapshot was preserved.' }
        Remove-Item -LiteralPath $path -Force -ErrorAction Stop
        [pscustomobject]@{previousDisplaysRestored=$true;verified=$true}
    } finally { $lock.Dispose() }
}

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

function ConvertTo-TaC9GpuRegistryValue {
    param([Parameter(Mandatory)]$Record)
    switch ([string]$Record.kind) {
        'String' { [string]$Record.value }
        'ExpandString' { [string]$Record.value }
        'DWord' { [int]$Record.value }
        'QWord' { [long]$Record.value }
        'Binary' { ,([byte[]]$Record.value) }
        'None' { ,([byte[]]$Record.value) }
        'MultiString' { ,([string[]]$Record.value) }
        default { throw 'Unsupported NVIDIA registry value type.' }
    }
}

function Get-TaC9GpuRegistrySubtree {
    param([Parameter(Mandatory)]$Tree,[Parameter(Mandatory)][string]$RelativeRoot)
    $keys=@(foreach ($key in $Tree.keys) {
        if ($key.path -ieq $RelativeRoot) { [pscustomobject]@{path='';values=@($key.values)} }
        elseif ($key.path.StartsWith($RelativeRoot+'\',[StringComparison]::OrdinalIgnoreCase)) {
            [pscustomobject]@{path=$key.path.Substring($RelativeRoot.Length+1);values=@($key.values)}
        }
    })
    [pscustomobject]@{hive=$Tree.hive;path=($Tree.path+'\'+$RelativeRoot);exists=($Tree.exists -and $keys.Count -gt 0);keys=$keys}
}

function Get-TaC9GpuRestorableRegistrySnapshot {
    param([Parameter(Mandatory)]$Tree)
    $copy=$Tree | ConvertTo-Json -Depth 32 | ConvertFrom-Json
    if ($copy.hive -eq 'LocalMachine' -and $copy.path -eq 'SYSTEM\CurrentControlSet\Services\nvlddmkm') {
        if (-not $copy.exists) { throw 'The installed NVIDIA driver service cannot be removed by settings recovery.' }
        # State/Enum/Video are generated driver and device state. Display modes
        # are restored through NVAPI, not by rewriting those runtime bindings.
        $copy.keys=@($copy.keys | Where-Object {$_.path -notmatch '^(State|Enum|Video)(\\|$)'})
    }
    $copy
}

function Assert-TaC9GpuRegistrySnapshot {
    param([Parameter(Mandatory)]$Tree)
    $allowed=@{
        'CurrentUser'=@('SOFTWARE\NVIDIA Corporation')
        'LocalMachine'=@('SOFTWARE\NVIDIA Corporation\Global','SOFTWARE\WOW6432Node\NVIDIA Corporation\Global','SYSTEM\CurrentControlSet\Services\nvlddmkm')
    }
    if (-not $allowed.ContainsKey([string]$Tree.hive) -or [string]$Tree.path -notin $allowed[[string]$Tree.hive]) { throw 'Registry restore is outside the supported NVIDIA settings scope.' }
    $seen=@{}
    foreach ($key in $Tree.keys) {
        if ($key.path -match '^\\|/|(^|\\)\.\.(\\|$)' -or $seen.ContainsKey([string]$key.path)) { throw 'Invalid or duplicated NVIDIA registry key.' }
        $seen[[string]$key.path]=$true
        $values=@{}
        foreach ($value in $key.values) {
            if ($values.ContainsKey([string]$value.name)) { throw 'Duplicate NVIDIA registry value.' }
            $values[[string]$value.name]=$true
            $null=ConvertTo-TaC9GpuRegistryValue $value
        }
    }
    if ($Tree.exists -and -not $seen.ContainsKey('')) { throw 'The saved NVIDIA registry root is missing.' }
    if (-not $Tree.exists -and @($Tree.keys).Count) { throw 'An absent registry root contains inconsistent records.' }
}

function Set-TaC9GpuRegistrySnapshot {
    param([Parameter(Mandatory)]$Tree)
    Assert-TaC9GpuRollbackReady
    $Tree=Get-TaC9GpuRestorableRegistrySnapshot $Tree
    Assert-TaC9GpuRegistrySnapshot $Tree
    $base=[Microsoft.Win32.RegistryKey]::OpenBaseKey([Microsoft.Win32.RegistryHive]([string]$Tree.hive),[Microsoft.Win32.RegistryView]::Registry64)
    try {
        if (-not $Tree.exists) { $base.DeleteSubKeyTree([string]$Tree.path,$false);return }
        $wanted=@{}
        foreach ($savedKey in @($Tree.keys | Sort-Object {$_.path.Length})) {
            $wanted[[string]$savedKey.path]=$true
            $path=if ($savedKey.path) { $Tree.path+'\'+$savedKey.path } else { $Tree.path }
            $key=$base.CreateSubKey($path,$true)
            if (-not $key) { throw 'A saved NVIDIA registry key could not be opened for restoration.' }
            try {
                $names=@{}
                foreach ($value in $savedKey.values) {
                    $names[[string]$value.name]=$true
                    $kind=[Microsoft.Win32.RegistryValueKind]([string]$value.kind)
                    $data=ConvertTo-TaC9GpuRegistryValue $value
                    $key.SetValue([string]$value.name,$data,$kind)
                }
                foreach ($name in $key.GetValueNames()) { if (-not $names.ContainsKey($name)) { $key.DeleteValue($name,$false) } }
            } finally { $key.Dispose() }
        }
        $current=Get-TaC9GpuRestorableRegistrySnapshot (Get-TaC9GpuRegistryTree -Hive $Tree.hive -SubKey $Tree.path)
        foreach ($key in @($current.keys | Sort-Object {$_.path.Length} -Descending)) {
            if ($key.path -and -not $wanted.ContainsKey([string]$key.path)) { $base.DeleteSubKeyTree(($Tree.path+'\'+$key.path),$false) }
        }
    } finally { $base.Dispose() }
}

function Get-TaC9GpuRegistryFingerprint {
    param([Parameter(Mandatory)]$Tree)
    $Tree=Get-TaC9GpuRestorableRegistrySnapshot $Tree
    $keys=@(foreach ($key in @($Tree.keys | Sort-Object path)) {
        [pscustomobject]@{path=([string]$key.path).ToLowerInvariant();values=@($key.values | Sort-Object name | Select-Object name,kind,value)}
    })
    [pscustomobject]@{exists=[bool]$Tree.exists;keys=$keys} | ConvertTo-Json -Depth 12 -Compress
}

function Convert-TaC9GpuMonitorRegistry {
    param([Parameter(Mandatory)]$Tree,[Parameter(Mandatory)]$SavedDisplays,[Parameter(Mandatory)]$CurrentDisplays)
    # Driver reinstalls can assign different NVIDIA IDs to the same monitors.
    # Match physical monitor interfaces, then rewrite only the device segment.
    $map=@{};$identities=@{};$currentIds=@{}
    if (@($SavedDisplays).Count -ne @($CurrentDisplays).Count) { throw 'The connected monitors differ from the backup.' }
    foreach ($display in $SavedDisplays) {
        $identity=[string]$display.MonitorInterface
        if (-not $identity -or $identities.ContainsKey($identity) -or -not $display.NvidiaLuid) { throw 'Saved monitor identity is missing or duplicated.' }
        $identities[$identity]=$true
        $current=@($CurrentDisplays | Where-Object MonitorInterface -IEQ $identity)
        if ($current.Count -ne 1 -or -not $current[0].NvidiaLuid) { throw 'A saved monitor could not be matched to its current NVIDIA ID.' }
        $oldId=[string]$display.NvidiaLuid;$newId=[string]$current[0].NvidiaLuid
        if ($map.ContainsKey($oldId) -or $currentIds.ContainsKey($newId)) { throw 'NVIDIA monitor IDs are ambiguous.' }
        $map[$oldId]=$newId;$currentIds[$newId]=$true
    }
    $copy=$Tree | ConvertTo-Json -Depth 32 | ConvertFrom-Json
    if ($copy.hive -eq 'CurrentUser') {
        foreach ($key in $copy.keys) {
            if ($key.path -match '^Global\\NVTweak\\Devices\\([^\\]+)(.*)$') {
                $device=$Matches[1];$suffix=$Matches[2]
                if ($device -notmatch '^(\d+)-0$' -or -not $map.ContainsKey($Matches[1])) { throw 'The backup contains NVIDIA settings for an unmatched display.' }
                $key.path='Global\NVTweak\Devices\'+$map[$Matches[1]]+'-0'+$suffix
            }
        }
    }
    Assert-TaC9GpuRegistrySnapshot $copy
    $copy
}

function Restore-TaC9GpuRegistrySettings {
    param([Parameter(Mandatory)][string]$BackupPath)
    Assert-TaC9GpuRollbackReady
    $root=Split-Path ([IO.Path]::GetFullPath($BackupPath)) -Parent
    $lock=[IO.File]::Open((Join-Path $root 'capture.lock'),[IO.FileMode]::OpenOrCreate,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)
    try { Invoke-TaC9GpuRegistryRestoreCore -BackupPath $BackupPath } finally { $lock.Dispose() }
}

function Undo-TaC9GpuRegistrySettings {
    param([Parameter(Mandatory)][string]$BackupPath)
    Assert-TaC9GpuRollbackReady
    $ErrorActionPreference='Stop'
    $root=Split-Path ([IO.Path]::GetFullPath($BackupPath)) -Parent
    $lock=[IO.File]::Open((Join-Path $root 'capture.lock'),[IO.FileMode]::OpenOrCreate,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)
    try {
        $null=Assert-TaC9GpuRecoveryOwner $BackupPath
        $path=Join-Path $BackupPath 'registry-before-restore.json'
        $saved=Get-Content -LiteralPath $path -Raw -ErrorAction Stop | ConvertFrom-Json
        if ($saved.schemaVersion -ne 1 -or @($saved.trees).Count -ne 4 -or @($saved.trees | ForEach-Object {$_.hive+'\'+$_.path} | Sort-Object -Unique).Count -ne 4) { throw 'The immediate previous registry snapshot is incomplete.' }
        foreach ($tree in $saved.trees) { Assert-TaC9GpuRegistrySnapshot $tree }
        foreach ($tree in $saved.trees) {
            Set-TaC9GpuRegistrySnapshot $tree
            $actual=Get-TaC9GpuRegistryTree -Hive $tree.hive -SubKey $tree.path
            if ((Get-TaC9GpuRegistryFingerprint $actual) -cne (Get-TaC9GpuRegistryFingerprint $tree)) { throw 'Previous registry settings did not verify; the recovery snapshot was preserved.' }
        }
        Remove-Item -LiteralPath $path -Force -ErrorAction Stop
        [pscustomobject]@{previousRegistryRestored=$true;verified=$true}
    } finally { $lock.Dispose() }
}

function Invoke-TaC9GpuRegistryRestoreCore {
    param([Parameter(Mandatory)][string]$BackupPath)
    Assert-TaC9GpuRollbackReady
    $ErrorActionPreference='Stop'
    $emergency=Join-Path $BackupPath 'registry-before-restore.json'
    if (Test-Path -LiteralPath $emergency) { throw 'An unfinished registry restore must be recovered before trying again.' }
    $integrity=Test-TaC9GpuBackupIntegrity $BackupPath
    if (-not $integrity.valid) { throw $integrity.reason }
    $state=Get-Content -LiteralPath (Join-Path $BackupPath 'payload\application-state\state.json') -Raw | ConvertFrom-Json
    $trees=@(foreach ($tree in $state.registry) {
        if ($tree.hive -eq 'CurrentUser') { $tree }
        elseif ($tree.path -in @('SOFTWARE\NVIDIA Corporation','SOFTWARE\WOW6432Node\NVIDIA Corporation')) { Get-TaC9GpuRegistrySubtree $tree 'Global' }
        elseif ($tree.path -eq 'SYSTEM\CurrentControlSet\Services\nvlddmkm') { $tree }
        else { throw 'Unsupported registry capture scope.' }
    })
    if ($trees.Count -ne 4 -or @($trees | ForEach-Object {$_.hive+'\'+$_.path} | Sort-Object -Unique).Count -ne 4) { throw 'The complete supported NVIDIA registry capture is missing.' }
    foreach ($tree in $trees) { Assert-TaC9GpuRegistrySnapshot $tree }
    $displayState=Get-Content -LiteralPath (Join-Path $BackupPath 'payload\display-state\native-display-state.json') -Raw | ConvertFrom-Json
    Initialize-TaC9NvidiaDisplayTuner
    $currentDisplays=@([TaC9.Gpu.NvidiaDisplayTuner]::CaptureRecoveryState())
    $trees=@(foreach ($tree in $trees) { Convert-TaC9GpuMonitorRegistry -Tree $tree -SavedDisplays $displayState.displays -CurrentDisplays $currentDisplays })
    # Do not restore a stale service path over a newly installed driver binding.
    $service=@($trees | Where-Object path -EQ 'SYSTEM\CurrentControlSet\Services\nvlddmkm')[0]
    $imagePath=@(@($service.keys | Where-Object path -EQ '')[0].values | Where-Object name -EQ 'ImagePath')[0].value
    $currentService=Get-TaC9GpuRegistryTree -Hive LocalMachine -SubKey $service.path
    $currentImagePath=@(@($currentService.keys | Where-Object path -EQ '')[0].values | Where-Object name -EQ 'ImagePath')[0].value
    if (-not $imagePath -or $imagePath -ine $currentImagePath) { throw 'The original driver service path must be restored before its registry settings.' }
    $before=@(foreach ($tree in $trees) { Get-TaC9GpuRegistryTree -Hive $tree.hive -SubKey $tree.path })
    Write-TaC9GpuBackupJson $emergency ([pscustomobject]@{schemaVersion=1;trees=$before})
    try {
        foreach ($tree in $trees) {
            Set-TaC9GpuRegistrySnapshot $tree
            $actual=Get-TaC9GpuRegistryTree -Hive $tree.hive -SubKey $tree.path
            if ((Get-TaC9GpuRegistryFingerprint $actual) -cne (Get-TaC9GpuRegistryFingerprint $tree)) { throw 'NVIDIA registry restoration did not verify.' }
        }
    } catch {
        $failure=$_.Exception.Message
        try {
            foreach ($tree in $before) {
                Set-TaC9GpuRegistrySnapshot $tree
                $actual=Get-TaC9GpuRegistryTree -Hive $tree.hive -SubKey $tree.path
                if ((Get-TaC9GpuRegistryFingerprint $actual) -cne (Get-TaC9GpuRegistryFingerprint $tree)) { throw 'Previous registry settings did not verify.' }
            }
        } catch { throw "Registry recovery needs attention. $failure The immediate previous values remain saved at $emergency. $($_.Exception.Message)" }
        Remove-Item -LiteralPath $emergency -Force
        throw "Registry restore failed; the immediate previous values were recovered. $failure"
    }
    Remove-Item -LiteralPath $emergency -Force
    [pscustomobject]@{registrySettingsRestored=$true;verified=$true;fullGpuRestore=$false}
}

function Get-TaC9GpuServiceInventory {
    $rows=@()
    foreach ($service in @(Get-CimInstance Win32_Service -ErrorAction Stop | Where-Object {$_.Name -like 'NV*' -or $_.DisplayName -like 'NVIDIA*'})) {
        if ($service.Name -ne 'NVDisplay.ContainerLocalSystem') { throw ('Recovery does not yet support the NVIDIA service '+$service.Name+'.') }
        if ($service.StartName -notin @('LocalSystem','NT AUTHORITY\LocalSystem') -or $service.State -notin @('Running','Stopped') -or $service.StartMode -notin @('Auto','Manual','Disabled')) { throw 'The NVIDIA service uses an unsupported account or state.' }
        $match=[regex]::Match($service.PathName,'^(?:"([^"]+\.exe)"|(.+?\.exe))(?:\s|$)','IgnoreCase')
        if (-not $match.Success) { throw 'The NVIDIA service executable could not be identified.' }
        $binary=if ($match.Groups[1].Success) { $match.Groups[1].Value } else { $match.Groups[2].Value }
        Assert-TaC9NvidiaInstallerSignature $binary
        $key=Get-ItemProperty -LiteralPath ('HKLM:\SYSTEM\CurrentControlSet\Services\'+$service.Name) -ErrorAction Stop
        $rows+=[pscustomobject]@{name=$service.Name;state=$service.State;startMode=$service.StartMode;startName=$service.StartName;pathName=$service.PathName;binary=$binary;binarySha256=(Get-FileHash -LiteralPath $binary -Algorithm SHA256).Hash;delayedAutoStart=$(if ($key.PSObject.Properties['DelayedAutoStart']) { [int]$key.DelayedAutoStart } else { $null })}
    }
    $rows
}

function Stop-TaC9GpuRecoveryServices {
    param([Parameter(Mandatory)][string]$BackupPath)
    Assert-TaC9GpuRollbackReady
    $integrity=Test-TaC9GpuBackupIntegrity $BackupPath
    if (-not $integrity.valid) { throw $integrity.reason }
    $checkpoint=Join-Path $BackupPath 'services-before-stop.json'
    if (Test-Path -LiteralPath $checkpoint) { throw 'An unfinished NVIDIA service stop must be recovered before trying again.' }
    $current=@(Get-TaC9GpuServiceInventory)
    Write-TaC9GpuBackupJson $checkpoint ([pscustomobject]@{schemaVersion=1;services=$current})
    try {
    foreach ($service in $current) {
        if ($service.state -eq 'Running') {
            Stop-Service -Name $service.name -ErrorAction Stop
            (Get-Service -Name $service.name).WaitForStatus([ServiceProcess.ServiceControllerStatus]::Stopped,[timespan]::FromSeconds(30))
        }
    }
    # Only the NVIDIA Control Panel application is closed. Its applied settings
    # were captured already; games, browsers and unrelated apps are untouched.
    foreach ($process in @(Get-Process -Name nvcplui -ErrorAction SilentlyContinue)) {
        if (-not $process.Path) { throw 'The Control Panel process identity could not be verified.' }
        Assert-TaC9NvidiaInstallerSignature $process.Path
        [void]$process.CloseMainWindow()
        if (-not $process.WaitForExit(10000)) { throw 'Close NVIDIA Control Panel before restoring its saved data.' }
    }
    } catch {
        $failure=$_.Exception.Message
        try { $null=Set-TaC9GpuServiceState -Services $current }
        catch { throw "NVIDIA service recovery needs attention. $failure Previous service state remains saved. $($_.Exception.Message)" }
        Remove-Item -LiteralPath $checkpoint -Force -ErrorAction Stop
        throw "GPU recovery stopped; the previous NVIDIA service state was restored. $failure"
    }
    [pscustomobject]@{servicesStopped=$true}
}

function Restore-TaC9GpuServiceState {
    param([Parameter(Mandatory)][string]$BackupPath)
    Assert-TaC9GpuRollbackReady
    $integrity=Test-TaC9GpuBackupIntegrity $BackupPath
    if (-not $integrity.valid) { throw $integrity.reason }
    $saved=Get-Content -LiteralPath (Join-Path $BackupPath 'payload\inventory.json') -Raw | ConvertFrom-Json
    if (-not $saved.PSObject.Properties['services']) { throw 'The original NVIDIA service state was not captured.' }
    Set-TaC9GpuServiceState -Services @($saved.services)
}

function Undo-TaC9GpuServiceStop {
    param([Parameter(Mandatory)][string]$BackupPath)
    Assert-TaC9GpuRollbackReady
    $ErrorActionPreference='Stop'
    $root=Split-Path ([IO.Path]::GetFullPath($BackupPath)) -Parent
    $lock=[IO.File]::Open((Join-Path $root 'capture.lock'),[IO.FileMode]::OpenOrCreate,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)
    try {
        $null=Assert-TaC9GpuRecoveryOwner $BackupPath
        $path=Join-Path $BackupPath 'services-before-stop.json'
        $saved=Get-Content -LiteralPath $path -Raw -ErrorAction Stop | ConvertFrom-Json
        if ($saved.schemaVersion -ne 1 -or -not $saved.PSObject.Properties['services']) { throw 'The previous NVIDIA service snapshot is invalid.' }
        $null=Set-TaC9GpuServiceState -Services @($saved.services)
        Remove-Item -LiteralPath $path -Force -ErrorAction Stop
        [pscustomobject]@{previousServicesRestored=$true;verified=$true}
    } finally { $lock.Dispose() }
}

function Set-TaC9GpuServiceState {
    param([AllowEmptyCollection()][Parameter(Mandatory)][object[]]$Services)
    Assert-TaC9GpuRollbackReady
    $ErrorActionPreference='Stop'
    $saved=[pscustomobject]@{services=$Services}
    $current=@(Get-TaC9GpuServiceInventory)
    if (@($saved.services).Count -ne $current.Count) { throw 'The NVIDIA service inventory does not match the original setup.' }
    if (@($Services | Select-Object -ExpandProperty name -Unique).Count -ne $Services.Count) { throw 'Duplicate NVIDIA service recovery records.' }
    foreach ($service in $saved.services) {
        if ($service.name -ne 'NVDisplay.ContainerLocalSystem') { throw 'Unsupported NVIDIA recovery service.' }
        if ($service.state -notin @('Running','Stopped') -or $service.startMode -notin @('Auto','Manual','Disabled') -or ($null -ne $service.delayedAutoStart -and $service.delayedAutoStart -notin @(0,1))) { throw 'Invalid saved NVIDIA service state.' }
        $match=@($current | Where-Object name -EQ $service.name)
        if ($match.Count -ne 1 -or $match[0].binarySha256 -cne $service.binarySha256 -or $match[0].pathName -ine $service.pathName -or $match[0].startName -ine $service.startName) { throw 'The exact original NVIDIA service executable and account must be restored first.' }
        $startType=switch ($service.startMode) { 'Auto' {'Automatic'} 'Manual' {'Manual'} 'Disabled' {'Disabled'} default {throw 'Invalid NVIDIA service startup mode.'} }
        if ($service.state -eq 'Running') {
            # A service may have been disabled after it was started. Recreate
            # that state by starting it first and then restoring Disabled.
            Set-Service -Name $service.name -StartupType Manual -ErrorAction Stop
            Start-Service -Name $service.name -ErrorAction Stop
            (Get-Service -Name $service.name).WaitForStatus([ServiceProcess.ServiceControllerStatus]::Running,[timespan]::FromSeconds(30))
        } else {
            Stop-Service -Name $service.name -ErrorAction Stop
            (Get-Service -Name $service.name).WaitForStatus([ServiceProcess.ServiceControllerStatus]::Stopped,[timespan]::FromSeconds(30))
        }
        Set-Service -Name $service.name -StartupType $startType -ErrorAction Stop
        $key='HKLM:\SYSTEM\CurrentControlSet\Services\'+$service.name
        if ($null -eq $service.delayedAutoStart) { Remove-ItemProperty -LiteralPath $key -Name DelayedAutoStart -ErrorAction SilentlyContinue }
        else { New-ItemProperty -LiteralPath $key -Name DelayedAutoStart -Value ([int]$service.delayedAutoStart) -PropertyType DWord -Force -ErrorAction Stop | Out-Null }
    }
    $after=@(Get-TaC9GpuServiceInventory | Sort-Object name)
    $expected=@($saved.services | Sort-Object name)
    if ((ConvertTo-Json -InputObject $after -Compress) -cne (ConvertTo-Json -InputObject $expected -Compress)) { throw 'The original NVIDIA service state did not verify.' }
    [pscustomobject]@{servicesRestored=$true;verified=$true}
}

function Get-TaC9GpuRecoveryHostIdentity {
    [pscustomobject]@{
        machineGuid=[string](Get-ItemPropertyValue -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Cryptography' -Name MachineGuid -ErrorAction Stop)
        userSid=[Security.Principal.WindowsIdentity]::GetCurrent().User.Value
        bootUtc=(Get-CimInstance Win32_OperatingSystem -ErrorAction Stop).LastBootUpTime.ToUniversalTime().ToString('o')
    }
}

function Assert-TaC9GpuRecoveryOwner {
    param([Parameter(Mandatory)][string]$BackupPath)
    $saved=Get-Content -LiteralPath (Join-Path $BackupPath 'payload\inventory.json') -Raw -ErrorAction Stop | ConvertFrom-Json
    $identity=Get-TaC9GpuRecoveryHostIdentity
    if (-not $saved.identity.machineGuid -or -not $saved.identity.userSid -or $saved.identity.machineGuid -ine $identity.machineGuid -or $saved.identity.userSid -cne $identity.userSid) {
        throw 'This GPU backup belongs to a different Windows installation or user account.'
    }
    $identity
}

function Get-TaC9GpuRecoveryTransitions {
    @{
        Prepared=@('Cleaning','Installing','RestoringCompanions','PreparingRollback','CancelledBeforeChanges')
        PreparingRollback=@('Cleaning','CancelledBeforeChanges','NeedsAttention')
        Cleaning=@('Installing','PreparingRollback','CancelledBeforeChanges','NeedsAttention')
        Installing=@('AwaitingInstallRestart','VerifyingInstall','PreparingRollback','NeedsAttention')
        AwaitingInstallRestart=@('VerifyingInstall','NeedsAttention')
        VerifyingInstall=@('Completed','RestoringCompanions','PreparingRollback','NeedsAttention')
        RestoringCompanions=@('AwaitingCompanionRestart','RestoringDriver','NeedsAttention')
        AwaitingCompanionRestart=@('RestoringDriver','NeedsAttention')
        RestoringDriver=@('AwaitingDriverRestart','StoppingServices','NeedsAttention')
        AwaitingDriverRestart=@('StoppingServices','NeedsAttention')
        StoppingServices=@('RestoringFolders','NeedsAttention')
        RestoringFolders=@('RestoringRegistry','NeedsAttention')
        RestoringRegistry=@('RestoringProfiles','NeedsAttention')
        RestoringProfiles=@('RestoringDisplays','NeedsAttention')
        RestoringDisplays=@('RestoringServices','NeedsAttention')
        RestoringServices=@('VerifyingRestore','NeedsAttention')
        VerifyingRestore=@('AwaitingRestoreRestart','Completed','NeedsAttention')
        AwaitingRestoreRestart=@('VerifyingRestore','NeedsAttention')
        NeedsAttention=@()
        Completed=@('RestoringCompanions','PreparingRollback')
        CancelledBeforeChanges=@('PreparingRollback')
    }
}

function Get-TaC9GpuRecoveryOperation {
    param([Parameter(Mandatory)][string]$BackupPath)
    $identity=Assert-TaC9GpuRecoveryOwner $BackupPath
    $path=Join-Path $BackupPath 'recovery-operation.json'
    if (-not (Test-Path -LiteralPath $path)) { return $null }
    $state=Get-Content -LiteralPath $path -Raw -ErrorAction Stop | ConvertFrom-Json
    $transitions=Get-TaC9GpuRecoveryTransitions
    if ($state.schemaVersion -ne 1 -or $state.operationId -notmatch '^[a-f0-9]{32}$' -or $state.backupId -cne (Split-Path $BackupPath -Leaf) -or -not $transitions.ContainsKey([string]$state.stage) -or $state.revision -lt 1) { throw 'The GPU operation record is invalid. Its backup has been preserved.' }
    if ($state.machineGuid -ine $identity.machineGuid -or $state.userSid -cne $identity.userSid) { throw 'The GPU operation belongs to another Windows installation or user.' }
    $state
}

function New-TaC9GpuRecoveryOperation {
    param([Parameter(Mandatory)][string]$BackupPath)
    Assert-TaC9GpuRollbackReady
    $root=Split-Path ([IO.Path]::GetFullPath($BackupPath)) -Parent
    $lock=[IO.File]::Open((Join-Path $root 'capture.lock'),[IO.FileMode]::OpenOrCreate,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)
    try {
        $integrity=Test-TaC9GpuBackupIntegrity $BackupPath
        if (-not $integrity.valid) { throw $integrity.reason }
        $identity=Assert-TaC9GpuRecoveryOwner $BackupPath
        if (Test-Path -LiteralPath (Join-Path $BackupPath 'recovery-operation.json')) { throw 'This backup already has an operation record; resume it instead of starting over.' }
        $state=[pscustomobject]@{schemaVersion=1;operationId=[guid]::NewGuid().ToString('N');backupId=(Split-Path $BackupPath -Leaf);machineGuid=$identity.machineGuid;userSid=$identity.userSid;revision=1;stage='Prepared';bootUtc=$identity.bootUtc;updatedUtc=[datetime]::UtcNow.ToString('o');previousStage=$null;detail=$null}
        Write-TaC9GpuBackupJson (Join-Path $BackupPath 'recovery-operation.json') $state
        $state
    } finally { $lock.Dispose() }
}

function Set-TaC9GpuRecoveryStage {
    param([Parameter(Mandatory)][string]$BackupPath,[Parameter(Mandatory)][string]$OperationId,[Parameter(Mandatory)][int]$ExpectedRevision,[Parameter(Mandatory)][string]$Stage,[string]$Detail)
    Assert-TaC9GpuRollbackReady
    $root=Split-Path ([IO.Path]::GetFullPath($BackupPath)) -Parent
    $lock=[IO.File]::Open((Join-Path $root 'capture.lock'),[IO.FileMode]::OpenOrCreate,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)
    try {
        $state=Get-TaC9GpuRecoveryOperation $BackupPath
        if (-not $state -or $state.operationId -cne $OperationId -or $state.revision -ne $ExpectedRevision) { throw 'The GPU operation changed. Reload its saved state before continuing.' }
        $transitions=Get-TaC9GpuRecoveryTransitions
        if ($Stage -notin $transitions[[string]$state.stage]) { throw 'This GPU recovery step is out of order.' }
        $identity=Get-TaC9GpuRecoveryHostIdentity
        if($Stage -eq 'PreparingRollback' -and $state.stage -in @('Cleaning','Installing') -and $state.bootUtc -eq $identity.bootUtc) {throw 'Restart Windows before recovering an interrupted GPU cleanup or installation.'}
        if ($state.stage -like 'Awaiting*Restart' -and $Stage -ne 'NeedsAttention' -and $state.bootUtc -eq $identity.bootUtc) { throw 'Restart Windows before continuing this GPU recovery step.' }
        $state.previousStage=$state.stage;$state.stage=$Stage;$state.revision++
        $state.bootUtc=$identity.bootUtc;$state.updatedUtc=[datetime]::UtcNow.ToString('o');$state.detail=$Detail
        Write-TaC9GpuBackupJson (Join-Path $BackupPath 'recovery-operation.json') $state
        $state
    } finally { $lock.Dispose() }
}

function Assert-TaC9OriginalGpuDriverActive {
    param([Parameter(Mandatory)][string]$BackupPath)
    $plan=Get-TaC9GpuDriverRestorePlan $BackupPath
    $current=Get-TaC9GpuBackupInventory
    foreach ($device in $plan.devices) {
        $bound=@($current.devices | Where-Object DeviceID -EQ $device.deviceId)
        if ($bound.Count -ne 1 -or $bound[0].DriverVersion -ne $device.version) { throw 'The original GPU driver has not become active.' }
        $package=@($current.driverPackages | Where-Object Driver -EQ $bound[0].InfName)
        if ($package.Count -ne 1 -or (Get-FileHash -LiteralPath $package[0].OriginalFileName -Algorithm SHA256).Hash -cne $device.infSha256) { throw 'The active driver does not match the original customized package.' }
    }
}

function Test-TaC9GpuRestoredSetup {
    param([Parameter(Mandatory)][string]$BackupPath,[Parameter(Mandatory)][string]$NpiExecutable)
    $ErrorActionPreference='Stop'
    $null=Assert-TaC9GpuRecoveryOwner $BackupPath
    $integrity=Test-TaC9GpuBackupIntegrity $BackupPath
    if (-not $integrity.valid) { throw $integrity.reason }
    Assert-TaC9OriginalGpuDriverActive $BackupPath
    $saved=Get-Content -LiteralPath (Join-Path $BackupPath 'payload\inventory.json') -Raw | ConvertFrom-Json
    $current=Get-TaC9GpuBackupInventory
    foreach ($property in @('programs','storeApps','services')) {
        $expected=switch ($property) {
            programs { @($saved.programs | Sort-Object name | Select-Object name,version) }
            storeApps { @($saved.storeApps | Sort-Object Name | Select-Object Name,Version,PackageFullName) }
            services { @($saved.services | Sort-Object name) }
        }
        $actual=switch ($property) {
            programs { @($current.programs | Sort-Object name | Select-Object name,version) }
            storeApps { @($current.storeApps | Sort-Object Name | Select-Object Name,Version,PackageFullName) }
            services { @($current.services | Sort-Object name) }
        }
        if ((ConvertTo-Json -InputObject @($expected) -Depth 8 -Compress) -cne (ConvertTo-Json -InputObject @($actual) -Depth 8 -Compress)) { throw "The restored NVIDIA $property do not match the backup." }
    }
    $profile=Join-Path $BackupPath ('verify-profile-'+[guid]::NewGuid().ToString('N')+'.nvapi')
    try {
        Export-TaC9GpuBackupProfiles -NpiExecutable $NpiExecutable -Destination $profile -TextDestination ($profile+'.txt')
        if ((Get-TaC9GpuProfileContentFingerprint ($profile+'.txt')) -cne (Get-TaC9GpuProfileContentFingerprint (Join-Path $BackupPath 'payload\profiles.txt'))) { throw 'The restored profile contents do not match the backup.' }
    } finally { foreach ($file in @($profile,($profile+'.txt'))) { if (Test-Path -LiteralPath $file) { Remove-Item -LiteralPath $file -Force -ErrorAction Stop } } }
    $display=Get-Content -LiteralPath (Join-Path $BackupPath 'payload\display-state\native-display-state.json') -Raw | ConvertFrom-Json
    $records=@(ConvertTo-TaC9GpuDisplayRecords $display.displays)
    $actual=@([TaC9.Gpu.NvidiaDisplayTuner]::CaptureRecoveryState())
    if ((Get-TaC9GpuDisplayFingerprint $records) -cne (Get-TaC9GpuDisplayFingerprint $actual)) { throw 'The restored monitor settings do not match the backup.' }
    [pscustomobject]@{verified=$true;driver=$true;programs=$true;services=$true;profiles=$true;displays=$true}
}

function Invoke-TaC9GpuRecoveryStep {
    param([Parameter(Mandatory)][string]$Stage,[Parameter(Mandatory)][string]$BackupPath,[Parameter(Mandatory)][string]$NpiExecutable)
    Assert-TaC9GpuRollbackReady
    $null=Assert-TaC9GpuRecoveryOwner $BackupPath
    switch ($Stage) {
        RestoringCompanions { Restore-TaC9GpuCompanionInstallers $BackupPath }
        RestoringDriver { Restore-TaC9OriginalGpuDrivers $BackupPath }
        StoppingServices { Assert-TaC9OriginalGpuDriverActive $BackupPath;Stop-TaC9GpuRecoveryServices $BackupPath }
        RestoringFolders {
            $null=Restore-TaC9GpuApplicationFolders $BackupPath
            Complete-TaC9GpuApplicationFolders $BackupPath
            [pscustomobject]@{verified=$true}
        }
        RestoringRegistry {
            $result=Restore-TaC9GpuRegistrySettings $BackupPath
            # Live testing showed profile verification waits on the container.
            # Restart it only after all saved folders and registry values land.
            $null=Restore-TaC9GpuServiceState $BackupPath
            $result
        }
        RestoringProfiles { Restore-TaC9GpuProfiles -BackupPath $BackupPath -NpiExecutable $NpiExecutable }
        RestoringDisplays { Restore-TaC9GpuDisplays $BackupPath }
        RestoringServices {
            $result=Restore-TaC9GpuServiceState $BackupPath
            if (-not $result.verified) { throw 'NVIDIA service restoration was not verified.' }
            Remove-Item -LiteralPath (Join-Path $BackupPath 'services-before-stop.json') -Force -ErrorAction Stop
            $result
        }
        VerifyingRestore { Test-TaC9GpuRestoredSetup -BackupPath $BackupPath -NpiExecutable $NpiExecutable }
        default { throw 'Unsupported GPU recovery step.' }
    }
}

function Restore-TaC9GpuSetup {
    param([Parameter(Mandatory)][string]$BackupPath,[Parameter(Mandatory)][string]$NpiExecutable)
    Assert-TaC9GpuRollbackReady
    $ErrorActionPreference='Stop'
    $null=Assert-TaC9GpuRecoveryOwner $BackupPath
    $root=Split-Path ([IO.Path]::GetFullPath($BackupPath)) -Parent
    # Separate from the per-component capture lock to avoid nested acquisition.
    $controller=[IO.File]::Open((Join-Path $root 'recovery.lock'),[IO.FileMode]::OpenOrCreate,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)
    try {
        $state=Get-TaC9GpuRecoveryOperation $BackupPath
        if (-not $state) { $state=New-TaC9GpuRecoveryOperation $BackupPath }
        $stages=@('RestoringCompanions','RestoringDriver','StoppingServices','RestoringFolders','RestoringRegistry','RestoringProfiles','RestoringDisplays','RestoringServices','VerifyingRestore')
        $restartStages=@{RestoringCompanions='AwaitingCompanionRestart';RestoringDriver='AwaitingDriverRestart'}
        $receiptPath=Join-Path $BackupPath 'recovery-step-results.json'
        $receipts=[pscustomobject]@{schemaVersion=1;operationId=$state.operationId;steps=@()}
        if (Test-Path -LiteralPath $receiptPath) {
            $receipts=Get-Content -LiteralPath $receiptPath -Raw | ConvertFrom-Json
            if ($receipts.schemaVersion -ne 1 -or $receipts.operationId -cne $state.operationId -or @($receipts.steps | Group-Object stage | Where-Object Count -GT 1).Count) { throw 'Invalid GPU recovery step receipts.' }
        }
        if ($state.stage -eq 'Completed') {
            if (@($receipts.steps | Where-Object stage -EQ 'VerifyingRestore').Count) {
                $null=Test-TaC9GpuRestoredSetup -BackupPath $BackupPath -NpiExecutable $NpiExecutable
                return [pscustomobject]@{restored=$true;verified=$true;rebootRequired=$false}
            }
        }
        $index=0
        if ($state.stage -in @('Prepared','VerifyingInstall','Completed')) { $index=0 }
        elseif ($state.stage -in @('AwaitingCompanionRestart','AwaitingDriverRestart')) {
            $previous=if ($state.stage -eq 'AwaitingCompanionRestart') { 'RestoringCompanions' } else { 'RestoringDriver' }
            $receipt=@($receipts.steps | Where-Object stage -EQ $previous)
            if ($receipt.Count -ne 1 -or -not $receipt[0].result.rebootRequired -or $receipt[0].revision -ne ($state.revision-1)) { throw 'The installer restart checkpoint has no matching completion receipt.' }
            $index=if ($state.stage -eq 'AwaitingCompanionRestart') { 1 } else { 2 }
            # Set-stage below requires a different Windows boot identifier.
        } elseif ($state.stage -in $stages) {
            $receipt=@($receipts.steps | Where-Object stage -EQ $state.stage)
            if ($receipt.Count -ne 1 -or $receipt[0].revision -ne $state.revision) { throw 'GPU recovery was interrupted inside a step. Its original backup and recovery records were preserved; resolve that step before continuing.' }
            if ($receipt[0].result.rebootRequired) {
                $state=Set-TaC9GpuRecoveryStage $BackupPath $state.operationId $state.revision $restartStages[$state.stage]
                return [pscustomobject]@{restored=$false;verified=$false;rebootRequired=$true;stage=$state.stage}
            }
            $index=[array]::IndexOf($stages,[string]$state.stage)+1
        } else { throw 'The saved GPU operation is not at a supported recovery checkpoint.' }
        for (; $index -lt $stages.Count; $index++) {
            $state=Set-TaC9GpuRecoveryStage $BackupPath $state.operationId $state.revision $stages[$index]
            $result=Invoke-TaC9GpuRecoveryStep -Stage $state.stage -BackupPath $BackupPath -NpiExecutable $NpiExecutable
            if (-not $result -or (-not $result.verified -and -not $result.rebootRequired -and -not $result.servicesStopped)) { throw 'A GPU recovery step did not report verified completion.' }
            $receipts.steps+=@([pscustomobject]@{stage=$state.stage;revision=$state.revision;completedUtc=[datetime]::UtcNow.ToString('o');result=$result})
            Write-TaC9GpuBackupJson $receiptPath $receipts
            if ($result.rebootRequired) {
                $state=Set-TaC9GpuRecoveryStage $BackupPath $state.operationId $state.revision $restartStages[$state.stage]
                return [pscustomobject]@{restored=$false;verified=$false;rebootRequired=$true;stage=$state.stage}
            }
        }
        $state=Set-TaC9GpuRecoveryStage $BackupPath $state.operationId $state.revision Completed
        [pscustomobject]@{restored=$true;verified=$true;rebootRequired=$false;operationId=$state.operationId}
    } finally { $controller.Dispose() }
}

# Public rollback restores the previous NVIDIA driver using the normal Suite
# pipeline and settings. Exact application/profile restoration is a separate
# recovery scope. Mutable UI state and validation flags cannot authorize DDU.
function Test-TaC9GpuDisplayStepFinished {
    param([Parameter(Mandatory)][object]$State)
    $applied=$State.PSObject.Properties['DisplaySettingsApplied']
    $attempted=$State.PSObject.Properties['DisplaySettingsAttempted']
    return (($applied -and [bool]$applied.Value) -or ($attempted -and [bool]$attempted.Value))
}

function Get-TaC9GpuDisplayWarnings {
    param([Parameter(Mandatory)][object]$State)
    $property=$State.PSObject.Properties['DisplaySettingsWarnings']
    $warnings=@(if ($property) {
        @($property.Value) | ForEach-Object { if (-not [string]::IsNullOrWhiteSpace([string]$_)) { ([string]$_).Trim() } } | Select-Object -Unique
    })
    if ($warnings.Count) { $warnings; return }
    $attempted=$State.PSObject.Properties['DisplaySettingsAttempted']
    $applied=$State.PSObject.Properties['DisplaySettingsApplied']
    if ($attempted -and [bool]$attempted.Value -and -not ($applied -and [bool]$applied.Value)) {
        'Some monitor settings could not be confirmed. Details are in the install log.'
    }
}

function Get-TaC9GpuCompanionWarnings {
    param([Parameter(Mandatory)][object]$State)
    $property=$State.PSObject.Properties['NvidiaCompanionWarnings']
    if ($property) { @($property.Value) | ForEach-Object { if (-not [string]::IsNullOrWhiteSpace([string]$_)) { ([string]$_).Trim() } } | Select-Object -Unique }
}

function Get-TaC9GpuProfileWarnings {
    param([Parameter(Mandatory)][object]$State)
    $property=$State.PSObject.Properties['NvidiaProfileWarnings']
    if ($property) { @($property.Value) | ForEach-Object { if (-not [string]::IsNullOrWhiteSpace([string]$_)) { ([string]$_).Trim() } } | Select-Object -Unique }
}

function Get-TaC9GpuCompletionWarnings {
    param([Parameter(Mandatory)][object]$State)
    @(Get-TaC9GpuDisplayWarnings -State $State) + @(Get-TaC9GpuCompanionWarnings -State $State) + @(Get-TaC9GpuProfileWarnings -State $State) | Select-Object -Unique
}

function Invoke-TaC9GpuDisplaySetupStep {
    param([Parameter(Mandatory)][object]$State)
    foreach ($name in @('DriverInstalled','ControlPanelReady','ProfileApplied')) {
        if (-not $State.PSObject.Properties[$name] -or -not [bool]$State.$name) {
            throw ('Display setup cannot run before '+$name+' has been verified.')
        }
    }
    if (Test-TaC9GpuDisplayStepFinished $State) { return }

    $warnings=New-Object 'Collections.Generic.List[string]'
    $displayResult=$null
    $displays=@()
    try {
        $displayResult=Invoke-TaC9AdaptiveNvidiaDisplaySettings
        $displays=@(if ($displayResult -and $displayResult.PSObject.Properties['Displays']) { $displayResult.Displays | Where-Object { $null -ne $_ } })
        if (-not $displays.Count) {
            $warnings.Add('The driver installed, but connected display settings could not be checked.')
        } else {
            # The original apply path trusts an accepted NVIDIA SET. It does
            # not require GET readback or claim that the policy was read back.
            $notApplied=@($displays | Where-Object {
                $applied=$_.PSObject.Properties['OutputColorApplied']
                if ($applied) { return (-not [bool]$applied.Value) }
                $verified=$_.PSObject.Properties['OutputColorVerified']
                return (-not ($verified -and [bool]$verified.Value))
            })
            $unavailable=@($notApplied | Where-Object { $_.PSObject.Properties['OutputColorStatus'] -and $_.OutputColorStatus -in @('Unavailable','Unsupported') })
            $unknownCount=$notApplied.Count-$unavailable.Count
            if ($unavailable.Count) { $warnings.Add(('NVIDIA color settings are unavailable on {0} display output{1}.' -f $unavailable.Count,$(if ($unavailable.Count -eq 1) { '' } else { 's' }))) }
            if ($unknownCount) { $warnings.Add(('NVIDIA color settings could not be applied on {0} display output{1}.' -f $unknownCount,$(if ($unknownCount -eq 1) { '' } else { 's' }))) }
        }
        $overrides=@(if ($displayResult -and $displayResult.PSObject.Properties['ScalingOverrides']) { $displayResult.ScalingOverrides | Where-Object { $null -ne $_ } })
        if (-not $overrides.Count) {
            $warnings.Add('The scaling override is unavailable for this display setup.')
        } elseif (@($overrides | Where-Object { -not $_.PSObject.Properties['Applied'] -or -not [bool]$_.Applied }).Count) {
            $warnings.Add('The scaling override could not be confirmed for every display.')
        }
        $diagnostics=@(if ($displayResult -and $displayResult.PSObject.Properties['Warnings']) { $displayResult.Warnings })
        $diagnostics+=@($displays | ForEach-Object { if ($_.PSObject.Properties['Warnings']) { $_.Warnings } })
        $diagnostics=@($diagnostics | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_) })
        foreach ($diagnostic in $diagnostics) { Write-TaC9AutoLog ('DISPLAY DETAIL: '+[string]$diagnostic) }
        if ($diagnostics.Count -and -not $warnings.Count) {
            $warnings.Add('Some monitor settings could not be confirmed. Details are in the install log.')
        }
    } catch {
        Write-TaC9AutoLog ('DISPLAY WARNING: '+$_.Exception.Message)
        $warnings.Add('The driver installed, but automatic monitor setup could not finish. Details are in the install log.')
    }

    $State | Add-Member -NotePropertyName DisplaySettingsAttempted -NotePropertyValue $true -Force
    $State | Add-Member -NotePropertyName DisplaySettingsApplied -NotePropertyValue ($warnings.Count -eq 0) -Force
    $State | Add-Member -NotePropertyName DisplaySettingsWarnings -NotePropertyValue @($warnings.ToArray()) -Force
    # Keep the current run outcome in memory for final reporting.

    Save-TaC9AutoState $State
    if ($warnings.Count) {
        foreach ($warning in $warnings) { Write-TaC9AutoLog ('DISPLAY WARNING: '+$warning) }
    } else {
        Write-TaC9AutoLog ('NVIDIA accepted the output-color settings for '+$displays.Count+' active display(s). Scaling override saved; restart Windows to load it.')
    }
}

function Get-TaC9GpuRollbackCurrentDriver {
    # Read the driver bound to each present NVIDIA device. A stale video
    # controller entry must not make an already-installed version look older.
    $devices=@(Get-TaC9PresentNvidiaDisplayDevices | ForEach-Object { ([string]$_).ToUpperInvariant() } | Sort-Object -Unique)
    $drivers=@(Get-CimInstance -ClassName Win32_PnPSignedDriver -Filter "DeviceClass = 'DISPLAY'" -ErrorAction Stop)
    $versions=@(foreach($device in $devices) {
        $bound=@($drivers | Where-Object { [string]$_.DeviceID -ieq $device })
        if ($bound.Count -gt 1) { throw 'A present NVIDIA device reported more than one active driver. Its rollback version could not be checked.' }
        if (-not $bound.Count) { continue }
        $provider=([string]$bound[0].DriverProviderName).Trim()
        if ($provider -match '(?i)^Microsoft(?: Corporation)?$') { continue }
        if ($provider -notmatch '(?i)^NVIDIA(?: Corporation)?$' -or [string]$bound[0].DriverVersion -notmatch '^\d+\.\d+\.\d+\.\d+$') {
            throw 'The installed NVIDIA driver could not be identified. Its rollback version could not be checked.'
        }
        Get-TaC9NvidiaPublicVersion ([string]$bound[0].DriverVersion)
    })
    $unique=@($versions | Sort-Object -Unique)
    if ($unique.Count -gt 1 -or ($versions.Count -gt 0 -and $versions.Count -ne $devices.Count)) {
        throw 'The present NVIDIA devices do not report one consistent installed driver. Rollback is unavailable until their driver state can be verified.'
    }
    [pscustomobject]@{Devices=[string[]]$devices;DriverVersion=$(if($unique.Count){[string]$unique[0]}else{''})}
}

function Get-TaC9GpuRollbackStatus {
    $result=[ordered]@{
        schemaVersion=1;policy='RequirePreviousDriverRecord';available=$true
        canRestore=$false;status='BackupRequired';previousDriver='';currentDriver=''
        scope='PreviousDriverWithSuiteSettings'
        reason='No previous NVIDIA driver is saved. Auto Install saves the installed version before changing drivers.'
        missing=@('A verified previous-driver record')
    }
    try {
        $current=Get-TaC9GpuRollbackCurrentDriver
        $result.currentDriver=[string]$current.DriverVersion
        $root=Join-Path (Get-TaC9AutoDataRoot) 'Backups\GPU Recovery'
        if (-not (Test-Path -LiteralPath $root -PathType Container)) { return [pscustomobject]$result }
        $records=@(Get-ChildItem -LiteralPath $root -Directory -Force -ErrorAction Stop | Where-Object Name -Match '^[a-f0-9]{32}$')
        if (-not $records.Count) { return [pscustomobject]$result }
        # Status must use the same integrity and owner checks as rollback,
        # rather than presenting an unchecked record as a usable target.
        $backup=Get-TaC9GpuManagedRecoveryBackup
        Assert-TaC9GpuRecoveryFiles $backup
        $inventory=Get-Content -LiteralPath (Join-Path $backup 'payload\inventory.json') -Raw -ErrorAction Stop | ConvertFrom-Json
        $savedDevices=@($inventory.gpu | ForEach-Object { ([string]$_.PNPDeviceID).ToUpperInvariant() } | Sort-Object)
        if ((ConvertTo-Json -InputObject $savedDevices -Compress) -cne (ConvertTo-Json -InputObject @($current.Devices) -Compress)) {
            throw 'The GPU hardware differs from the saved previous-driver record.'
        }
        $versions=@($inventory.gpu.DriverVersion | Sort-Object -Unique)
        $result.previousDriver=Get-TaC9NvidiaPublicVersion ([string]$versions[0])
        $result.missing=@()
        if ($result.currentDriver -and $result.previousDriver -eq $result.currentDriver) {
            $result.status='AlreadyInstalled'
            $result.reason='The saved driver '+$result.previousDriver+' is already installed. No earlier driver is saved for Roll Back.'
        } else {
            $result.status='BackupSaved'
            $result.canRestore=$true
            $result.reason='Reinstall saved NVIDIA driver '+$result.previousDriver+' with the Suite settings.'
        }
    } catch {
        $result.status='Unavailable'
        $result.previousDriver=''
        $result.canRestore=$false
        $result.reason=$_.Exception.Message
        $result.missing=@('A verified previous-driver record for this PC and GPU')
    }
    [pscustomobject]$result
}

function Assert-TaC9GpuRecoveryFiles {
    param([Parameter(Mandatory)][string]$BackupPath)
    $inventory=Get-Content -LiteralPath (Join-Path $BackupPath 'payload\inventory.json') -Raw -ErrorAction Stop | ConvertFrom-Json
    $versions=@($inventory.gpu.DriverVersion | Sort-Object -Unique)
    if (-not @($inventory.gpu).Count -or $versions.Count -ne 1) {throw 'The previous driver version is missing or ambiguous.'}
    $null=Get-TaC9NvidiaPublicVersion $versions[0]
    foreach($gpu in $inventory.gpu) {
        if($gpu.PNPDeviceID -notlike 'PCI\VEN_10DE*' -or $gpu.DriverVersion -cne $versions[0]) {throw 'The saved NVIDIA GPU identity is invalid.'}
    }
}

function Assert-TaC9GpuRollbackReady {
    try {
        # The managed lookup checks every saved file hash and machine/user
        # ownership. Validate required recovery content again before mutation.
        $backup=Get-TaC9GpuManagedRecoveryBackup
        Assert-TaC9GpuRecoveryFiles $backup
        # DDU temporarily removes the display device while its owned cleanup
        # runs. At every other boundary, require the captured physical GPUs.
        if(-not @(Get-Process -Name 'Display Driver Uninstaller' -ErrorAction SilentlyContinue).Count) {
            $inventory=Get-Content -LiteralPath (Join-Path $backup 'payload\inventory.json') -Raw | ConvertFrom-Json
            $saved=@($inventory.gpu.PNPDeviceID | Sort-Object)
            $present=@(Get-TaC9PresentNvidiaDisplayDevices)
            if((ConvertTo-Json -InputObject $saved -Compress) -cne (ConvertTo-Json -InputObject $present -Compress)) {throw 'The GPU hardware differs from the saved backup.'}
        }
    } catch {
        throw [InvalidOperationException]::new(('GPU changes are blocked because the previous driver record could not be verified. '+$_.Exception.Message))
    }
}


function Backup-TaC9NvidiaProfileIfNeeded {
    # Reuse the pre-install capture, including during rollback. Do not create
    # a second backup of the fresh/default driver after DDU.
    Assert-TaC9GpuProfileMutationReady
    return $null # Driver rollback deliberately does not back up custom profiles.
}


function Get-TaC9GpuProfileHardware {
    # A profile import edits the installed driver's settings. A saved driver
    # record belongs to rollback and must not decide whether this is allowed.
    $present=@(Get-TaC9PresentNvidiaDisplayDevices | ForEach-Object { ([string]$_).ToUpperInvariant() } | Sort-Object -Unique)
    if (-not $present.Count -or @($present | Where-Object { $_ -notmatch '^PCI\\VEN_10DE&DEV_[0-9A-F]{4}(?:&|\\|$)' }).Count) {
        throw 'No present NVIDIA display device could be verified for profile apply.'
    }
    $drivers=@(Get-CimInstance -ClassName Win32_PnPSignedDriver -Filter "DeviceClass = 'DISPLAY'" -ErrorAction Stop)
    $verified=@(foreach ($device in $present) {
        $bound=@($drivers | Where-Object { [string]$_.DeviceID -ieq $device })
        if ($bound.Count -ne 1) { throw 'The installed NVIDIA driver could not be identified for every NVIDIA GPU. Finish the driver installation before applying its profile.' }
        if (([string]$bound[0].DriverProviderName).Trim() -notmatch '(?i)^NVIDIA(?: Corporation)?$' -or
            [string]$bound[0].DriverVersion -notmatch '^\d+\.\d+\.\d+\.\d+$') {
            throw 'Install an NVIDIA driver before applying the NVIDIA profile. Microsoft Basic Display Adapter cannot load NVIDIA profile settings.'
        }
        [pscustomobject][ordered]@{ DeviceId=$device; DriverVersion=[string]$bound[0].DriverVersion }
    })
    return [pscustomobject]@{ Devices=$verified }
}

function Initialize-TaC9GpuProfileApply {
    $script:TaC9GpuProfileApplyContext=$null
    Assert-TaC9GpuToolsIdle
    $script:TaC9GpuProfileApplyContext=Get-TaC9GpuProfileHardware
}

function Assert-TaC9GpuProfileMutationReady {
    $contextVariable=Get-Variable -Name TaC9GpuProfileApplyContext -Scope Script -ErrorAction SilentlyContinue
    $context=if ($contextVariable) { $contextVariable.Value } else { $null }
    if (-not $context) {
        # Install and rollback still use their existing driver-record guards.
        Assert-TaC9GpuInstallReady
        return
    }
    Assert-TaC9GpuToolsIdle
    $current=Get-TaC9GpuProfileHardware
    if ((ConvertTo-Json -InputObject @($context.Devices) -Compress) -cne (ConvertTo-Json -InputObject @($current.Devices) -Compress)) {
        throw 'The NVIDIA hardware or installed driver changed during profile apply. Finish the driver installation and try applying the profile again.'
    }
}



function Test-TaC9GpuToolsIdle {
    return (@(Get-Process -Name 'Display Driver Uninstaller','NVCleanstall*','setup' -ErrorAction SilentlyContinue).Count -eq 0)
}

function Assert-TaC9GpuToolsIdle {
    if (-not (Test-TaC9GpuToolsIdle)) { throw 'A driver tool is already running. Close or finish it before starting another GPU installation.' }
}

function Assert-TaC9GpuInstallReady {
    # A normal install keeps the old record during package preparation. Commit
    # its replacement only at a guarded driver boundary, with a verified target.
    Complete-TaC9GpuInstallBackup
    # An automatic install can start without a previous driver only after
    # physical NVIDIA display hardware and its current provider were checked.
    $startVariable=Get-Variable -Name TaC9GpuInstallStart -Scope Script -ErrorAction SilentlyContinue
    $start=if($startVariable){$startVariable.Value}else{$null}
    if ($start -and $start.NoNvidiaDriver -eq $true) {
        $saved=@($start.NvidiaDevices | Sort-Object -Unique)
        if (-not $saved.Count -or @($saved | Where-Object { $_ -notmatch '^PCI\\VEN_10DE&DEV_[0-9A-F]{4}(?:&|\\|$)' }).Count) {
            throw 'The NVIDIA hardware for this installation could not be verified.'
        }
        # DDU can temporarily remove display enumeration during its cleanup.
        if(-not @(Get-Process -Name 'Display Driver Uninstaller' -ErrorAction SilentlyContinue).Count) {
            $present=@(Get-TaC9PresentNvidiaDisplayDevices)
            if((ConvertTo-Json -InputObject $saved -Compress) -cne (ConvertTo-Json -InputObject $present -Compress)) {
                throw 'The NVIDIA hardware changed after this installation started.'
            }
        }
        return
    }
    Assert-TaC9GpuRollbackReady
}

function Initialize-TaC9GpuInstallBackup {
    param([switch]$DeferCapture)
    $script:TaC9GpuInstallStart=$null
    $script:TaC9GpuInstallRecoveryPath=$null
    Assert-TaC9GpuToolsIdle
    Write-TaC9PremiumChildProgress 6 'Checking previous driver version' 'Reading the installed NVIDIA driver provider and GPU identity.'
    try {
        $present=@(Get-TaC9PresentNvidiaDisplayDevices)
        $displayDrivers=@(Get-CimInstance -ClassName Win32_PnPSignedDriver -Filter "DeviceClass = 'DISPLAY'" -ErrorAction Stop)
        $current=@($displayDrivers | Where-Object { $present -icontains [string]$_.DeviceID })
        foreach($device in $present) {
            if(@($current | Where-Object { [string]$_.DeviceID -ieq $device }).Count -gt 1) {
                throw 'A present display device reported more than one active driver.'
            }
        }
        if (@($current | Where-Object { [string]::IsNullOrWhiteSpace([string]$_.DriverProviderName) }).Count) {
            throw 'A present display driver did not report its provider.'
        }
        $nvidia=@($current | Where-Object { ([string]$_.DriverProviderName).Trim() -match '(?i)^NVIDIA(?: Corporation)?$' })
        if (@($nvidia | Where-Object { [string]$_.DriverVersion -notmatch '^\d+\.\d+\.\d+\.\d+$' }).Count) {
            throw 'The installed NVIDIA driver version could not be identified.'
        }
        if (-not $nvidia.Count -and @($current | Where-Object { ([string]$_.DriverProviderName).Trim() -notmatch '(?i)^Microsoft(?: Corporation)?$' }).Count) {
            throw 'The display driver provider is neither NVIDIA nor Microsoft.'
        }
    } catch {
        throw [InvalidOperationException]::new(('The installed GPU driver could not be checked. The previous driver record was kept. '+$_.Exception.Message))
    }
    if (-not $nvidia.Count) {
        # Basic Display (or no bound driver) is a valid first-install start.
        # Keep a usable old record, but never save Microsoft's version as one.
        $script:TaC9GpuInstallStart=[pscustomobject]@{NoNvidiaDriver=$true;NvidiaDevices=[string[]]$present}
        try {
            Assert-TaC9GpuRollbackReady
            $script:TaC9GpuInstallRecoveryPath=Get-TaC9GpuManagedRecoveryBackup
        } catch { $script:TaC9GpuInstallRecoveryPath=$null }
        if($script:TaC9GpuInstallRecoveryPath) {
            Write-TaC9PremiumChildProgress 6 'Using saved previous driver' 'The NVIDIA driver is currently removed. Your verified previous-driver record was kept for this new installation.'
        } else {
            Write-TaC9PremiumChildProgress 6 'Installing NVIDIA driver' 'No NVIDIA driver is installed yet. Continuing without a previous-driver record. Any existing recovery files were left unchanged.'
        }
        return
    }
    if ($nvidia.Count -ne $present.Count -or @($nvidia.DriverVersion | Sort-Object -Unique).Count -ne 1) {
        throw 'One NVIDIA driver version could not be verified for every present GPU. The previous driver record was kept.'
    }
    if ($DeferCapture) {
        # This context exists only for this request. It cannot authorize DDU
        # until the selected package is verified and the record is committed.
        $script:TaC9GpuInstallStart=[pscustomobject]@{
            NoNvidiaDriver=$false; SnapshotPending=$true
            NvidiaDevices=[string[]]$present; DriverVersion=[string]$nvidia[0].DriverVersion
        }
        Write-TaC9PremiumChildProgress 6 'Previous driver checked' 'Keeping the saved rollback driver while the selected driver package is prepared.'
        return
    }
    Write-TaC9PremiumChildProgress 6 'Saving previous driver version' 'Saving the installed NVIDIA driver version before cleanup.'
    $root = Join-Path (Get-TaC9AutoDataRoot) 'Backups\GPU Recovery'
    $capture = New-TaC9GpuPreviousDriverRecord -Root $root
    if (-not $capture.retentionComplete) { throw ('Previous driver record replacement needs attention: ' + ($capture.retentionErrors -join ' ')) }
    Assert-TaC9GpuRollbackReady
    $script:TaC9GpuInstallRecoveryPath=$capture.backupPath
}

function Complete-TaC9GpuInstallBackup {
    $contextVariable=Get-Variable -Name TaC9GpuInstallStart -Scope Script -ErrorAction SilentlyContinue
    $context=if($contextVariable){$contextVariable.Value}else{$null}
    if (-not $context -or -not $context.PSObject.Properties['SnapshotPending'] -or -not $context.SnapshotPending) { return }
    Assert-TaC9GpuToolsIdle
    $state=Read-TaC9AutoState
    if (-not $state.PackageReady -or -not (Test-TaC9AutoVerifiedGameReadyState $state)) {
        throw 'The selected driver package must be verified before saving a rollback driver or starting cleanup.'
    }
    $target=[string]$state.SelectedDriverVersion
    if ($target -notmatch '^\d{3,4}\.\d{2}$') { throw 'The selected NVIDIA driver version is invalid. The previous driver record was kept.' }
    $present=@(Get-TaC9PresentNvidiaDisplayDevices)
    $bound=@(Get-CimInstance -ClassName Win32_PnPSignedDriver -Filter "DeviceClass = 'DISPLAY'" -ErrorAction Stop | Where-Object { $present -icontains [string]$_.DeviceID })
    $expected=@($context.NvidiaDevices | Sort-Object -Unique)
    if ((ConvertTo-Json -InputObject $expected -Compress) -cne (ConvertTo-Json -InputObject @($present | Sort-Object -Unique) -Compress) -or
        $bound.Count -ne $expected.Count -or @($bound.DeviceID | Sort-Object -Unique).Count -ne $expected.Count -or
        @($bound | Where-Object { ([string]$_.DriverProviderName).Trim() -notmatch '(?i)^NVIDIA(?: Corporation)?$' -or [string]$_.DriverVersion -cne $context.DriverVersion }).Count) {
        throw 'The installed GPU or driver changed during package preparation. The previous driver record was kept; start a new install.'
    }
    $currentVersion=Get-TaC9NvidiaPublicVersion $context.DriverVersion
    $root=Join-Path (Get-TaC9AutoDataRoot) 'Backups\GPU Recovery'
    $records=@(Get-ChildItem -LiteralPath $root -Directory -Force -ErrorAction SilentlyContinue | Where-Object Name -Match '^[a-f0-9]{32}$')
    if ($target -ceq $currentVersion -and $records.Count -eq 1) {
        # Reinstalling B must not replace the A saved by the prior A -> B run.
        Assert-TaC9GpuRollbackReady
        $script:TaC9GpuInstallRecoveryPath=Get-TaC9GpuManagedRecoveryBackup
        $script:TaC9GpuInstallStart=$null
        Write-TaC9PremiumChildProgress 47 'Previous driver kept' ('Reinstalling '+$target+'. Your existing verified rollback driver was kept.')
        return
    }
    $expectedGpu=@($bound | ForEach-Object { [pscustomobject]@{PNPDeviceID=[string]$_.DeviceID;DriverVersion=[string]$_.DriverVersion} })
    Write-TaC9PremiumChildProgress 47 'Saving previous driver version' ('Saving '+$currentVersion+' before installing '+$target+'.')
    $capture=New-TaC9GpuPreviousDriverRecord -Root $root -ExpectedGpu $expectedGpu
    if (-not $capture.retentionComplete) { throw ('Previous driver record replacement needs attention: '+($capture.retentionErrors -join ' ')) }
    Assert-TaC9GpuRollbackReady
    $script:TaC9GpuInstallRecoveryPath=$capture.backupPath
    $script:TaC9GpuInstallStart=$null
}

function Get-TaC9GpuManagedRecoveryBackup {
    param([switch]$ForStatus)
    $root=Join-Path (Get-TaC9AutoDataRoot) 'Backups\GPU Recovery'
    $candidates=@(Get-ChildItem -LiteralPath $root -Directory -Force -ErrorAction Stop | Where-Object Name -Match '^[a-f0-9]{32}$')
    if ($candidates.Count -ne 1) { throw 'A single verified GPU backup is required. Check the saved recovery records before continuing.' }
    $backup=Assert-TaC9GpuPlainPath $candidates[0].FullName
    if (-not $ForStatus) {
        $integrity=Test-TaC9GpuBackupIntegrity $backup
        if (-not $integrity.valid) { throw $integrity.reason }
    }
    $null=Assert-TaC9GpuRecoveryOwner $backup
    $backup
}





function Get-TaC9PresentNvidiaDisplayDevices {
    # PnP identity survives DDU even when Windows has no NVIDIA driver package.
    $devices=@(Get-CimInstance Win32_PnPEntity -ErrorAction Stop | Where-Object {
        $_.Present -ne $false -and $_.PNPDeviceID -match '^PCI\\VEN_10DE&DEV_[0-9A-F]{4}(?:&|\\|$)' -and
        ($_.PNPClass -eq 'Display' -or @($_.CompatibleID | Where-Object { $_ -match '^PCI\\CC_03' }).Count -gt 0)
    } | Select-Object -ExpandProperty PNPDeviceID | Sort-Object -Unique)
    if (-not $devices.Count) { throw 'No present NVIDIA display device could be identified. The saved backup was kept.' }
    $devices
}



function Initialize-TaC9PreviousDriverInstall {
    $script:TaC9GpuInstallStart=$null
    $script:TaC9GpuInstallRecoveryPath=$null
    $script:TaC9RollbackDriverVersion=$null
    Assert-TaC9GpuToolsIdle
    Assert-TaC9GpuRollbackReady
    $availability=Get-TaC9GpuRollbackStatus
    if (-not $availability.canRestore) { throw ([string]$availability.reason) }
    $backup=Get-TaC9GpuManagedRecoveryBackup
    $saved=Get-Content -LiteralPath (Join-Path $backup 'payload\inventory.json') -Raw -ErrorAction Stop | ConvertFrom-Json
    $savedDevices=@($saved.gpu | ForEach-Object {$_.PNPDeviceID} | Sort-Object)
    $currentDevices=@(Get-TaC9PresentNvidiaDisplayDevices)
    if ((ConvertTo-Json -InputObject $savedDevices -Compress) -cne (ConvertTo-Json -InputObject $currentDevices -Compress)) { throw 'The GPU hardware differs from the saved previous-driver record.' }
    $versions=@($saved.gpu | ForEach-Object {$_.DriverVersion} | Sort-Object -Unique)
    if ($versions.Count -ne 1) { throw 'The previous driver version is missing or ambiguous.' }
    $script:TaC9RollbackDriverVersion=Get-TaC9NvidiaPublicVersion $versions[0]
    $script:TaC9GpuInstallRecoveryPath=$backup
}



# The automatic driver flow owns only the windows it launches here. The caller
# verifies the NPI package and imports its profile before the GUI Apply step.
function Initialize-TaC9GpuBackgroundUi {
    if ('TaC9.Gpu.BackgroundUiSession' -as [type]) { return }
    $source=@'
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;
using System.Windows.Automation;

namespace TaC9.Gpu {
    public sealed class BackgroundUiResult {
        public bool Ready;
        public bool Accepted;
        public bool ApplyInvoked;
        public bool Completed;
        public bool Closed;
        public bool Advanced3DModeVerified;
        public int ProcessId;
        public string Diagnostics;
    }

    public sealed class BackgroundUiSession : IDisposable {
        private readonly string expectedPath;
        private readonly bool useAutomation;
        private readonly HashSet<int> before = new HashSet<int>();
        private readonly HashSet<int> owned = new HashSet<int>();
        private readonly Dictionary<int,long> ownedStarts = new Dictionary<int,long>();
        // Keep launch handles until disposal: a dead parent's PID must not be
        // recycled while it is being used to verify a successor's lineage.
        private readonly Dictionary<int,Process> ownedPanelProcesses = new Dictionary<int,Process>();
        private readonly Dictionary<int,int> ownedPanelSessions = new Dictionary<int,int>();
        private readonly Dictionary<IntPtr,Rectangle> originalBounds = new Dictionary<IntPtr,Rectangle>();
        private readonly object sync = new object();
        private volatile bool stopped;
        private volatile bool closing;
        private volatile bool launchStarted;
        private volatile bool brokerLaunch;
        private volatile int launchedPid;
        private long launchedAt;
        private Thread guard;
        private WinEventDelegate eventCallback;
        private IntPtr hook;
        private IntPtr foregroundHook;
        private BackgroundUiResult result;
        private Exception failure;
        private Exception guardFailure;
        private IntPtr previousForeground;
        private volatile string diagnostics="Background UI launch has not started.";
        private string automationNote="not queried";
        private string npiButtonDiagnostics="not queried";
        private bool nativePanelMode;
        private int panelRetryCount;
        private int panelSuccessorCount;
        private int panelConsentClicks;
        private long panelLastScan=-1000;
        private long panelEmptySince=-1;
        private bool panelScanSucceeded;
        private int panelCandidateCount;
        private string panelCandidates="not scanned";
        private string panelTransition="initial launch";
        private bool advancedPreviewMode;
        private bool verifyPreviewOnly;
        private bool previewLabelsLoaded;
        private long previewLabelsAttempt;
        private bool previewRadioInvoked;
        private bool previewApplyInvoked;
        private bool previewApplyNotified;
        private long previewSelectedAt;
        private long previewAppliedAt;
        private IntPtr previewTreeItem;
        private readonly HashSet<string> previewTitles=new HashSet<string>(StringComparer.OrdinalIgnoreCase) { "Adjust image settings with preview" };
        private readonly HashSet<string> applyTitles=new HashSet<string>(StringComparer.OrdinalIgnoreCase) { "Apply" };
        public string Diagnostics { get { return diagnostics; } }
        private delegate bool EnumWindowDelegate(IntPtr hwnd, IntPtr value);
        private delegate void WinEventDelegate(IntPtr hook, uint evt, IntPtr hwnd, int objectId, int childId, uint thread, uint time);
        [StructLayout(LayoutKind.Sequential)] private struct Message { public IntPtr hwnd; public uint message; public IntPtr wParam; public IntPtr lParam; public uint time; public int x; public int y; }
        [StructLayout(LayoutKind.Sequential)] private struct Rectangle { public int Left,Top,Right,Bottom; }
        [DllImport("user32.dll")] private static extern bool EnumWindows(EnumWindowDelegate callback, IntPtr value);
        [DllImport("user32.dll")] private static extern bool EnumChildWindows(IntPtr parent, EnumWindowDelegate callback, IntPtr value);
        [DllImport("user32.dll")] private static extern bool IsWindowEnabled(IntPtr hwnd);
        [DllImport("user32.dll")] private static extern bool IsWindowVisible(IntPtr hwnd);
        [DllImport("user32.dll")] private static extern bool EnableWindow(IntPtr hwnd,bool enable);
        [DllImport("user32.dll")] private static extern IntPtr GetParent(IntPtr hwnd);
        [DllImport("user32.dll")] private static extern int GetDlgCtrlID(IntPtr hwnd);
        [DllImport("user32.dll",CharSet=CharSet.Unicode)] private static extern int GetWindowText(IntPtr hwnd,StringBuilder text,int capacity);
        [DllImport("user32.dll")] private static extern uint GetWindowThreadProcessId(IntPtr hwnd, out int pid);
        [DllImport("user32.dll")] private static extern bool SetWindowPos(IntPtr hwnd, IntPtr after, int x, int y, int width, int height, uint flags);
        [DllImport("user32.dll")] private static extern bool GetWindowRect(IntPtr hwnd, out Rectangle rectangle);
        [DllImport("user32.dll")] private static extern int GetWindowLong(IntPtr hwnd,int index);
        [DllImport("user32.dll",CharSet=CharSet.Auto)] private static extern int GetClassName(IntPtr hwnd,StringBuilder name,int capacity);
        [DllImport("user32.dll")] private static extern int SetWindowLong(IntPtr hwnd,int index,int value);
        [DllImport("user32.dll")] private static extern bool ShowWindow(IntPtr hwnd,int command);
        [DllImport("user32.dll")] private static extern int GetSystemMetrics(int index);
        [DllImport("user32.dll")] private static extern IntPtr GetForegroundWindow();
        [DllImport("user32.dll")] private static extern bool SetForegroundWindow(IntPtr hwnd);
        [DllImport("user32.dll")] private static extern bool PostMessage(IntPtr hwnd, uint message, IntPtr wParam, IntPtr lParam);
        [DllImport("user32.dll")] private static extern IntPtr SendMessageTimeout(IntPtr hwnd, uint message, IntPtr wParam, IntPtr lParam, uint flags, uint timeout, out IntPtr result);
        [DllImport("user32.dll",EntryPoint="SendMessageTimeoutW",CharSet=CharSet.Unicode)] private static extern IntPtr SendMessageTextTimeout(IntPtr hwnd, uint message, IntPtr wParam, StringBuilder text, uint flags, uint timeout, out IntPtr result);
        [DllImport("user32.dll")] private static extern IntPtr SetWinEventHook(uint min, uint max, IntPtr module, WinEventDelegate callback, uint pid, uint thread, uint flags);
        [DllImport("user32.dll")] private static extern bool UnhookWinEvent(IntPtr hook);
        [DllImport("user32.dll")] private static extern bool PeekMessage(out Message message, IntPtr hwnd, uint min, uint max, uint remove);
        [DllImport("user32.dll")] private static extern bool TranslateMessage(ref Message message);
        [DllImport("user32.dll")] private static extern IntPtr DispatchMessage(ref Message message);
        [DllImport("kernel32.dll")] private static extern IntPtr OpenProcess(uint access,bool inherit,int pid);
        [DllImport("kernel32.dll")] private static extern bool CloseHandle(IntPtr handle);
        [DllImport("kernel32.dll")] private static extern bool IsWow64Process(IntPtr process,out bool wow64);
        [DllImport("kernel32.dll")] private static extern IntPtr VirtualAllocEx(IntPtr process,IntPtr address,UIntPtr size,uint allocation,uint protection);
        [DllImport("kernel32.dll")] private static extern bool VirtualFreeEx(IntPtr process,IntPtr address,UIntPtr size,uint freeType);
        [DllImport("kernel32.dll")] private static extern bool WriteProcessMemory(IntPtr process,IntPtr address,byte[] data,int size,out IntPtr written);
        [DllImport("kernel32.dll")] private static extern bool ReadProcessMemory(IntPtr process,IntPtr address,byte[] data,int size,out IntPtr read);
        [DllImport("kernel32.dll",CharSet=CharSet.Unicode)] private static extern IntPtr LoadLibraryEx(string path,IntPtr file,uint flags);
        [DllImport("kernel32.dll")] private static extern bool FreeLibrary(IntPtr module);
        [StructLayout(LayoutKind.Sequential,CharSet=CharSet.Unicode)] private struct ProcessEntry {
            public uint Size,Usage,Pid;
            public UIntPtr Heap;
            public uint Module,Threads,ParentPid;
            public int Priority;
            public uint Flags;
            [MarshalAs(UnmanagedType.ByValTStr,SizeConst=260)] public string Exe;
        }
        [DllImport("kernel32.dll",SetLastError=true)] private static extern IntPtr CreateToolhelp32Snapshot(uint flags,uint pid);
        [DllImport("kernel32.dll",EntryPoint="Process32FirstW",CharSet=CharSet.Unicode,SetLastError=true)] private static extern bool Process32First(IntPtr snapshot,ref ProcessEntry entry);
        [DllImport("kernel32.dll",EntryPoint="Process32NextW",CharSet=CharSet.Unicode,SetLastError=true)] private static extern bool Process32Next(IntPtr snapshot,ref ProcessEntry entry);
        private delegate bool ResourceLanguageCallback(IntPtr module,IntPtr type,IntPtr name,ushort language,IntPtr parameter);
        [DllImport("kernel32.dll",CharSet=CharSet.Unicode)] private static extern bool EnumResourceLanguages(IntPtr module,IntPtr type,IntPtr name,ResourceLanguageCallback callback,IntPtr parameter);
        [DllImport("kernel32.dll",CharSet=CharSet.Unicode)] private static extern IntPtr FindResourceEx(IntPtr module,IntPtr type,IntPtr name,ushort language);
        [DllImport("kernel32.dll")] private static extern IntPtr LoadResource(IntPtr module,IntPtr resource);
        [DllImport("kernel32.dll")] private static extern IntPtr LockResource(IntPtr resource);
        [DllImport("kernel32.dll")] private static extern uint SizeofResource(IntPtr module,IntPtr resource);

        public BackgroundUiSession(string executable) : this(executable,true) { }
        public BackgroundUiSession(string executable,bool useAutomation) {
            expectedPath=Path.GetFullPath(executable);
            this.useAutomation=useAutomation;
            foreach (Process process in Process.GetProcessesByName(Path.GetFileNameWithoutExtension(expectedPath))) {
                using(process) { before.Add(process.Id); }
            }
        }
        private bool Owns(int pid) {
            if (!launchStarted || pid<=0 || before.Contains(pid)) return false;
            if(!brokerLaunch && pid!=launchedPid) {
                lock(sync) { if(!nativePanelMode || !ownedPanelProcesses.ContainsKey(pid)) return false; }
            }
            lock(sync) { if (owned.Contains(pid)) return IsExpectedProcess(pid); }
            if (!IsExpectedProcess(pid)) return false;
            lock(sync) {
                // A brokered activation has no useful launcher PID. Claim only
                // its first new exact-path process, never later unrelated ones.
                if(brokerLaunch && owned.Count>0) return false;
                owned.Add(pid);
                using(Process process=Process.GetProcessById(pid)) ownedStarts[pid]=process.StartTime.ToUniversalTime().Ticks;
            }
            return true;
        }
        private void RememberPanelProcess(Process process) {
            // Open the handle before reading identity; keep it alive after exit
            // so this PID cannot be mistaken for a subsequently reused parent.
            IntPtr handle=process.Handle;
            int pid=process.Id,session=process.SessionId;
            long started=process.StartTime.ToUniversalTime().Ticks;
            lock(sync) {
                owned.Add(pid);ownedStarts[pid]=started;
                ownedPanelProcesses.Add(pid,process);ownedPanelSessions.Add(pid,session);
            }
        }
        private bool PanelProcessesExited() {
            lock(sync) {
                if(ownedPanelProcesses.Count==0) return false;
                foreach(Process process in ownedPanelProcesses.Values) {
                    try { if(!process.HasExited) return false; } catch { return false; }
                }
            }
            return true;
        }
        private string PanelProcessStatus() {
            List<string> states=new List<string>();
            lock(sync) { foreach(KeyValuePair<int,Process> item in ownedPanelProcesses) {
                try { states.Add(item.Key+":"+(item.Value.HasExited ? "exited(exit="+item.Value.ExitCode+")" : "alive")); }
                catch { states.Add(item.Key+":unavailable"); }
            } }
            return String.Join(",",states.ToArray());
        }
        private void RefreshPanelProcesses(long elapsed,bool force) {
            if(!nativePanelMode || brokerLaunch || stopped || closing || (!force && elapsed-panelLastScan<250)) return;
            panelLastScan=elapsed;panelScanSucceeded=false;panelCandidateCount=0;
            List<string> notes=new List<string>();
            IntPtr snapshot=CreateToolhelp32Snapshot(2,0);
            if(snapshot==new IntPtr(-1)) {panelCandidates="process snapshot unavailable";return;}
            try {
                ProcessEntry entry=new ProcessEntry();entry.Size=(uint)Marshal.SizeOf(typeof(ProcessEntry));
                if(!Process32First(snapshot,ref entry)) {panelCandidates="process snapshot unreadable";return;}
                do {
                    if(!String.Equals(entry.Exe,Path.GetFileName(expectedPath),StringComparison.OrdinalIgnoreCase)) continue;
                    int pid=unchecked((int)entry.Pid),parentPid=unchecked((int)entry.ParentPid);
                    panelCandidateCount++;
                    string reason=null;
                    lock(sync) { if(ownedPanelProcesses.ContainsKey(pid)) reason="owned"; }
                    if(reason!=null) {if(notes.Count<8) notes.Add(pid+":"+reason);continue;}
                    if(before.Contains(pid)) reason="preexisting";
                    else if(panelSuccessorCount>=4) reason="successor limit";
                    Process parent=null;long parentStart=0;int parentSession=0;
                    lock(sync) {
                        if(ownedPanelProcesses.TryGetValue(parentPid,out parent)) {
                            parentStart=ownedStarts[parentPid];parentSession=ownedPanelSessions[parentPid];
                        }
                    }
                    if(reason==null && parent==null) reason="unrelated parent";
                    Process candidate=null;
                    if(reason==null) try {
                        candidate=Process.GetProcessById(pid);
                        IntPtr handle=candidate.Handle;
                        long started=candidate.StartTime.ToUniversalTime().Ticks;
                        if(candidate.HasExited) reason="exited before verification";
                        else if(started<launchedAt || started<parentStart || (parent.HasExited && started>parent.ExitTime.ToUniversalTime().Ticks)) reason="outside parent lifetime";
                        else if(candidate.SessionId!=parentSession) reason="different session";
                        else if(!String.Equals(Path.GetFullPath(candidate.MainModule.FileName),expectedPath,StringComparison.OrdinalIgnoreCase)) reason="different executable path";
                        else {
                            RememberPanelProcess(candidate);candidate=null;panelSuccessorCount++;
                            reason="verified child of "+parentPid;panelTransition="followed successor "+pid+" from "+parentPid;
                        }
                    } catch {reason="identity unavailable";}
                    finally {if(candidate!=null) candidate.Dispose();}
                    if(notes.Count<8) notes.Add(pid+":"+reason);
                } while(Process32Next(snapshot,ref entry));
                panelScanSucceeded=Marshal.GetLastWin32Error()==18;
                panelCandidates=String.Join(",",notes.ToArray());
                if(!panelScanSucceeded) panelCandidates+="; incomplete snapshot";
            } finally {CloseHandle(snapshot);}
        }
        private bool RetryPanelInitialization(string launchFile,string arguments,long elapsed,int timeoutMilliseconds) {
            // Retry only a vanished initialization process. A live, unknown,
            // preexisting, or unrelated Control Panel always blocks relaunch.
            // The original overall deadline stays in force.
            if(!nativePanelMode || advancedPreviewMode || brokerLaunch || panelRetryCount!=0 || !PanelProcessesExited() ||
               !panelScanSucceeded || panelCandidateCount!=0) {panelEmptySince=-1;return false;}
            if(panelEmptySince<0) {panelEmptySince=elapsed;return false;}
            if(elapsed-panelEmptySince<500 || timeoutMilliseconds-elapsed<1000) return false;
            RefreshPanelProcesses(elapsed,true);
            if(!panelScanSucceeded || panelCandidateCount!=0 || !PanelProcessesExited()) return false;
            panelRetryCount++;panelTransition="one initialization relaunch after owned process exit";
            ProcessStartInfo start=new ProcessStartInfo(launchFile,arguments??String.Empty);
            start.UseShellExecute=false;start.WindowStyle=ProcessWindowStyle.Hidden;start.WorkingDirectory=Path.GetDirectoryName(expectedPath);
            Process process=Process.Start(start);
            if(process==null) throw new InvalidOperationException("NVIDIA Control Panel could not be restarted after its initial process exited.");
            try {RememberPanelProcess(process);launchedPid=process.Id;process=null;}
            finally {if(process!=null)process.Dispose();}
            return true;
        }
        private bool IsExpectedProcess(int pid) {
            try { using(Process process=Process.GetProcessById(pid)) {
                long started=process.StartTime.ToUniversalTime().Ticks;
                lock(sync) { long expected; if(ownedStarts.TryGetValue(pid,out expected) && started!=expected) return false; }
                return !process.HasExited && started>=launchedAt && String.Equals(Path.GetFullPath(process.MainModule.FileName),expectedPath,StringComparison.OrdinalIgnoreCase);
            }} catch { return false; }
        }
        private void PutBehind(IntPtr hwnd) {
            if (hwnd==IntPtr.Zero) return;
            int pid; GetWindowThreadProcessId(hwnd,out pid);
            if (!Owns(pid)) return;
            int style=GetWindowLong(hwnd,-20);
            if((style&0x08000000)==0) SetWindowLong(hwnd,-20,(style|0x08000000|0x00000080)&~0x00040000);
            // Keep the window rendered for UI Automation, but off-screen and
            // non-activating. Minimizing/hiding can remove its accessible UI.
            Rectangle rectangle;
            bool foreground=GetForegroundWindow()==hwnd;
            bool hasBounds=GetWindowRect(hwnd,out rectangle);
            if(hasBounds && rectangle.Right-rectangle.Left>100 && rectangle.Bottom-rectangle.Top>80) {
                lock(sync) { if(!originalBounds.ContainsKey(hwnd)) originalBounds[hwnd]=rectangle; }
            }
            if(!closing && (!hasBounds || rectangle.Left!=-32000 || rectangle.Top!=-32000 || foreground))
                SetWindowPos(hwnd,new IntPtr(1),-32000,-32000,0,0,0x0001|0x0010|0x0400);
            if(closing) {EnableWindow(hwnd,false);ShowWindow(hwnd,0);}
            if(foreground && previousForeground!=IntPtr.Zero) SetForegroundWindow(previousForeground);
        }
        private IntPtr[] Windows() {
            List<IntPtr> windows=new List<IntPtr>();
            EnumWindows(delegate(IntPtr hwnd, IntPtr unused) {
                int pid; GetWindowThreadProcessId(hwnd,out pid);
                if (Owns(pid)) windows.Add(hwnd);
                return true;
            },IntPtr.Zero);
            return windows.ToArray();
        }
        private void StartGuard() {
            previousForeground=GetForegroundWindow();
            ManualResetEvent started=new ManualResetEvent(false);
            guard=new Thread(delegate() {
                try {
                    eventCallback=delegate(IntPtr h,uint e,IntPtr hwnd,int obj,int child,uint thread,uint time) {
                        try { if (!stopped && obj==0 && child==0) PutBehind(hwnd); }
                        catch(Exception exception) { guardFailure=exception; }
                    };
                    hook=SetWinEventHook(0x8000,0x8002,IntPtr.Zero,eventCallback,0,0,0);
                    foregroundHook=SetWinEventHook(3,3,IntPtr.Zero,eventCallback,0,0,0);
                    if(hook==IntPtr.Zero || foregroundHook==IntPtr.Zero) throw new InvalidOperationException("The background window event hook could not be installed.");
                    started.Set();
                    while(!stopped) {
                        IntPtr foreground=GetForegroundWindow(); int pid;
                        GetWindowThreadProcessId(foreground,out pid);
                        // Process.Start can return after a new WPF window has
                        // activated. Until its PID is known, do not mistake
                        // that window for the user's prior foreground app.
                        bool assigningLaunchPid=launchStarted && !brokerLaunch && launchedPid==0;
                        if(!assigningLaunchPid && foreground!=IntPtr.Zero && pid>0 && !Owns(pid)) previousForeground=foreground;
                        Message message;
                        while(PeekMessage(out message,IntPtr.Zero,0,0,1)) { TranslateMessage(ref message); DispatchMessage(ref message); }
                        foreach(IntPtr window in Windows()) PutBehind(window);
                        Thread.Sleep(15);
                    }
                } catch(Exception exception) { guardFailure=exception; }
                finally { started.Set(); if(hook!=IntPtr.Zero) UnhookWinEvent(hook); if(foregroundHook!=IntPtr.Zero) UnhookWinEvent(foregroundHook); }
            });
            guard.IsBackground=true;
            guard.SetApartmentState(ApartmentState.STA);
            guard.Start();
            if(!started.WaitOne(3000)) throw new InvalidOperationException("The background window guard did not start.");
            if(guardFailure!=null) throw new InvalidOperationException("The background window guard failed.",guardFailure);
        }
        private static string Normalize(string value) { return (value??String.Empty).Replace("&",String.Empty).Trim(); }
        private static string WindowClass(IntPtr hwnd) {
            StringBuilder value=new StringBuilder(256);GetClassName(hwnd,value,value.Capacity);return value.ToString();
        }
        private static string WindowTitle(IntPtr hwnd) {
            StringBuilder value=new StringBuilder(256);GetWindowText(hwnd,value,value.Capacity);return Normalize(value.ToString());
        }
        private static string ControlText(IntPtr hwnd) {
            StringBuilder value=new StringBuilder(256);IntPtr reply;
            if(SendMessageTextTimeout(hwnd,0x000D,new IntPtr(value.Capacity),value,2,100,out reply)==IntPtr.Zero) return String.Empty;
            return Normalize(value.ToString());
        }
        private static bool IsNativeButtonClass(string name) {
            return String.Equals(name,"Button",StringComparison.OrdinalIgnoreCase) || name.IndexOf(".BUTTON.",StringComparison.OrdinalIgnoreCase)>=0;
        }
        private IntPtr[] ChildWindows(IntPtr parent) {
            List<IntPtr> children=new List<IntPtr>();
            EnumChildWindows(parent,delegate(IntPtr hwnd,IntPtr unused) {
                int pid;GetWindowThreadProcessId(hwnd,out pid);
                if(Owns(pid)) children.Add(hwnd);
                return children.Count<256;
            },IntPtr.Zero);
            return children.ToArray();
        }
        private IntPtr FindNativeConsentButton(IntPtr parent) {return FindNativeConsentButton(parent,true);}
        private IntPtr FindNativeConsentButton(IntPtr parent,bool requireVisible) {
            if(requireVisible && !IsWindowVisible(parent)) return IntPtr.Zero;
            foreach(IntPtr child in ChildWindows(parent)) {
                if((requireVisible && !IsWindowVisible(child)) || !IsNativeButtonClass(WindowClass(child))) continue;
                string text=ControlText(child);
                if(String.Equals(text,"Agree and Continue",StringComparison.OrdinalIgnoreCase) ||
                   String.Equals(text,"I Agree",StringComparison.OrdinalIgnoreCase) ||
                   String.Equals(text,"Accept",StringComparison.OrdinalIgnoreCase)) return child;
            }
            return IntPtr.Zero;
        }
        private void InvokeNativeButton(IntPtr hwnd) {
            int pid;GetWindowThreadProcessId(hwnd,out pid);
            if(stopped || !Owns(pid) || !IsNativeButtonClass(WindowClass(hwnd))) throw new InvalidOperationException("The application button is not owned by this background operation.");
            if(!IsWindowEnabled(hwnd)) throw new InvalidOperationException("The expected application button is disabled.");
            IntPtr reply;
            if(SendMessageTimeout(hwnd,0x00F5,IntPtr.Zero,IntPtr.Zero,2,1500,out reply)==IntPtr.Zero)
                throw new InvalidOperationException("The background application button did not respond.");
        }
        private bool NotifyNativeConsent(IntPtr button) {
            int pid;GetWindowThreadProcessId(button,out pid);
            IntPtr parent=GetParent(button);int parentPid;GetWindowThreadProcessId(parent,out parentPid);
            int id=GetDlgCtrlID(button);
            if(stopped || !Owns(pid) || !Owns(parentPid) || parent==IntPtr.Zero ||
               !IsWindowVisible(parent) || !IsWindowVisible(button) || !IsWindowEnabled(parent) || !IsWindowEnabled(button) ||
               !IsNativeButtonClass(WindowClass(button)) || id<0 || id>65535) return false;
            IntPtr reply;
            // BM_CLICK can be ignored by an inactive native dialog. Send its
            // existing enabled consent button's own BN_CLICKED notification,
            // without activating the dialog or clicking any other control.
            return SendMessageTimeout(parent,0x0111,new IntPtr(id),button,2,1500,out reply)!=IntPtr.Zero;
        }
        private bool HasNativePanelNavigation(IntPtr hwnd) {return HasNativePanelNavigation(hwnd,true);}
        private bool HasNativePanelNavigation(IntPtr hwnd,bool requireVisible) {
            if((!advancedPreviewMode && !String.Equals(WindowTitle(hwnd),"NVIDIA Control Panel",StringComparison.OrdinalIgnoreCase)) || (requireVisible && !IsWindowVisible(hwnd)) || !IsWindowEnabled(hwnd)) return false;
            bool taskLabel=false, populatedTree=false;
            Stopwatch budget=Stopwatch.StartNew();
            foreach(IntPtr child in ChildWindows(hwnd)) {
                if(budget.ElapsedMilliseconds>=800) break;
                string name=WindowClass(child);
                if(name.IndexOf("SysTreeView32",StringComparison.OrdinalIgnoreCase)>=0 && (!requireVisible || IsWindowVisible(child)) && IsWindowEnabled(child)) {
                    IntPtr count;
                    if(SendMessageTimeout(child,0x1105,IntPtr.Zero,IntPtr.Zero,2,250,out count)!=IntPtr.Zero && count.ToInt64()>0) populatedTree=true;
                } else if(!requireVisible || IsWindowVisible(child)) {
                    string text=ControlText(child).TrimEnd(' ','.',':','\u2026');
                    if(String.Equals(text,"Select a Task",StringComparison.OrdinalIgnoreCase)) taskLabel=true;
                }
            }
            IntPtr reply;
            return (taskLabel || advancedPreviewMode) && populatedTree && SendMessageTimeout(hwnd,0,IntPtr.Zero,IntPtr.Zero,2,250,out reply)!=IntPtr.Zero;
        }
        private static void ReadResourceLabels(string path,int id,HashSet<string> labels) {
            if(!File.Exists(path)) return;
            // Data/image resources only: never execute code from a resource DLL.
            IntPtr module=LoadLibraryEx(path,IntPtr.Zero,0x22);
            if(module==IntPtr.Zero) return;
            try {
                IntPtr type=new IntPtr(6),block=new IntPtr((id/16)+1);
                ResourceLanguageCallback callback=delegate(IntPtr m,IntPtr t,IntPtr n,ushort language,IntPtr unused) {
                    IntPtr resource=FindResourceEx(m,t,n,language);
                    uint size=SizeofResource(m,resource);
                    IntPtr data=LockResource(LoadResource(m,resource));
                    if(data==IntPtr.Zero || size>65536) return true;
                    int offset=0;
                    for(int index=0;index<16 && offset+2<=size;index++) {
                        int length=(ushort)Marshal.ReadInt16(data,offset);offset+=2;
                        if(offset+length*2>size) break;
                        if(index==(id%16) && length>0) labels.Add(Normalize(Marshal.PtrToStringUni(IntPtr.Add(data,offset),length)));
                        offset+=length*2;
                    }
                    return true;
                };
                EnumResourceLanguages(module,type,block,callback,IntPtr.Zero);
                GC.KeepAlive(callback);
            } finally {FreeLibrary(module);}
        }
        private void LoadPreviewLabels(int pid) {
            if(previewLabelsLoaded) return;
            long now=DateTime.UtcNow.Ticks;
            if(now-previewLabelsAttempt<TimeSpan.TicksPerSecond)return;
            previewLabelsAttempt=now;
            HashSet<string> roots=new HashSet<string>(StringComparer.OrdinalIgnoreCase) {Path.GetDirectoryName(expectedPath)};
            using(Process process=Process.GetProcessById(pid)) {
                foreach(ProcessModule module in process.Modules) {
                    string name=Path.GetFileName(module.FileName);
                    if(name.StartsWith("nv",StringComparison.OrdinalIgnoreCase)) roots.Add(Path.GetDirectoryName(module.FileName));
                }
            }
            foreach(string root in roots) {
                ReadResourceLabels(Path.Combine(root,"nvgamesr.dll"),306,previewTitles);
                ReadResourceLabels(Path.Combine(root,"nvgames.dll"),306,previewTitles);
                ReadResourceLabels(Path.Combine(root,"nvcpluir.dll"),133,applyTitles);
                ReadResourceLabels(Path.Combine(root,"nvcpluir.dll"),134,applyTitles);
            }
            previewLabelsLoaded=previewTitles.Count>1;
        }
        private IntPtr TreeNext(IntPtr tree,int relation,IntPtr item) {
            IntPtr reply;
            if(SendMessageTimeout(tree,0x110A,new IntPtr(relation),item,2,250,out reply)==IntPtr.Zero)
                throw new TimeoutException("NVIDIA Control Panel's task navigation did not respond.");
            return reply;
        }
        private IntPtr FindPreviewTreeItem(IntPtr tree) {
            int pid;GetWindowThreadProcessId(tree,out pid);
            if(stopped || !Owns(pid)) throw new InvalidOperationException("The preview task tree is not owned by this operation.");
            // TVM_GETITEMW needs a buffer in the tree's process. Allocate data
            // only; its architecture determines the native TVITEM offsets.
            IntPtr process=OpenProcess(0x0438,false,pid),memory=IntPtr.Zero;
            if(process==IntPtr.Zero) throw new InvalidOperationException("The NVIDIA task labels could not be read.");
            try {
                bool wow64;if(!IsWow64Process(process,out wow64)) throw new InvalidOperationException("The NVIDIA Control Panel architecture could not be verified.");
                bool x64=Environment.Is64BitOperatingSystem && !wow64;
                if(x64 && IntPtr.Size!=8) throw new InvalidOperationException("The 64-bit NVIDIA Control Panel requires the 64-bit Suite helper.");
                int structureSize=x64?56:40,textOffset=64,capacity=512;
                memory=VirtualAllocEx(process,IntPtr.Zero,new UIntPtr(1152),0x3000,4);
                if(memory==IntPtr.Zero) throw new InvalidOperationException("The NVIDIA task-label buffer could not be allocated.");
                Stack<IntPtr> pending=new Stack<IntPtr>();HashSet<IntPtr> visited=new HashSet<IntPtr>();
                IntPtr first=TreeNext(tree,0,IntPtr.Zero);if(first!=IntPtr.Zero)pending.Push(first);
                IntPtr found=IntPtr.Zero;
                while(pending.Count>0 && visited.Count<128 && !stopped) {
                    IntPtr item=pending.Pop();if(!visited.Add(item))continue;
                    byte[] request=new byte[structureSize];Buffer.BlockCopy(BitConverter.GetBytes(1),0,request,0,4);
                    Buffer.BlockCopy(x64?BitConverter.GetBytes(item.ToInt64()):BitConverter.GetBytes(item.ToInt32()),0,request,x64?8:4,x64?8:4);
                    IntPtr text=IntPtr.Add(memory,textOffset);
                    Buffer.BlockCopy(x64?BitConverter.GetBytes(text.ToInt64()):BitConverter.GetBytes(text.ToInt32()),0,request,x64?24:16,x64?8:4);
                    Buffer.BlockCopy(BitConverter.GetBytes(capacity),0,request,x64?32:20,4);
                    IntPtr count,reply;
                    if(!WriteProcessMemory(process,memory,request,request.Length,out count) || count.ToInt64()!=request.Length ||
                       SendMessageTimeout(tree,0x113E,IntPtr.Zero,memory,2,250,out reply)==IntPtr.Zero || reply==IntPtr.Zero)
                        throw new InvalidOperationException("A NVIDIA task label could not be read.");
                    byte[] characters=new byte[capacity*2];
                    if(!ReadProcessMemory(process,text,characters,characters.Length,out count) || count.ToInt64()!=characters.Length)
                        throw new InvalidOperationException("The NVIDIA task label was incomplete.");
                    string title=Encoding.Unicode.GetString(characters).Split('\0')[0];
                    if(previewTitles.Contains(Normalize(title))) {
                        if(found!=IntPtr.Zero) throw new InvalidOperationException("More than one NVIDIA preview task matched.");
                        found=item;
                    }
                    IntPtr next=TreeNext(tree,1,item),child=TreeNext(tree,4,item);
                    if(next!=IntPtr.Zero)pending.Push(next);if(child!=IntPtr.Zero)pending.Push(child);
                }
                if(stopped || pending.Count>0) throw new InvalidOperationException("The NVIDIA preview task inventory did not finish within its bounds.");
                return found;
            } finally {if(memory!=IntPtr.Zero)VirtualFreeEx(process,memory,UIntPtr.Zero,0x8000);CloseHandle(process);}
        }
        private bool IsChecked(IntPtr button) {
            IntPtr value;if(SendMessageTimeout(button,0x00F0,IntPtr.Zero,IntPtr.Zero,2,250,out value)==IntPtr.Zero)
                throw new TimeoutException("The NVIDIA preview option did not respond.");
            return value.ToInt64()==1;
        }
        private void RejectPreviewDialogs(IntPtr main) {
            foreach(IntPtr window in Windows()) {
                if(window==main || !IsWindowVisible(window))continue;
                Rectangle bounds;
                if(GetWindowRect(window,out bounds) && bounds.Right-bounds.Left>80 && bounds.Bottom-bounds.Top>40)
                    throw new InvalidOperationException("NVIDIA Control Panel opened an additional dialog while applying advanced 3D settings: "+WindowTitle(window));
            }
        }
        private bool AdvancePreview(IntPtr main,long elapsed) {
            if(stopped)throw new InvalidOperationException("The NVIDIA preview operation has stopped.");
            int pid;GetWindowThreadProcessId(main,out pid);LoadPreviewLabels(pid);
            IntPtr[] children=ChildWindows(main);
            IntPtr advanced=IntPtr.Zero,decide=IntPtr.Zero,preference=IntPtr.Zero,apply=IntPtr.Zero;
            foreach(IntPtr child in children) {
                if(!IsWindowVisible(child) || !IsNativeButtonClass(WindowClass(child))) continue;
                int id=GetDlgCtrlID(child),style=GetWindowLong(child,-16)&15;
                // NVIDIA's preview resource 302 uses these three auto-radio
                // IDs in all localized resources. Never click by position.
                if(style==9) {
                    if(id==320) {if(decide!=IntPtr.Zero)throw new InvalidOperationException("The NVIDIA preview radio group is ambiguous.");decide=child;}
                    else if(id==321) {if(advanced!=IntPtr.Zero)throw new InvalidOperationException("The NVIDIA preview radio group is ambiguous.");advanced=child;}
                    else if(id==322) {if(preference!=IntPtr.Zero)throw new InvalidOperationException("The NVIDIA preview radio group is ambiguous.");preference=child;}
                } else if(applyTitles.Contains(ControlText(child))) {
                    if(apply!=IntPtr.Zero) throw new InvalidOperationException("More than one visible NVIDIA Apply button matched.");
                    apply=child;
                }
            }
            if(advanced==IntPtr.Zero || decide==IntPtr.Zero || preference==IntPtr.Zero ||
               GetParent(advanced)!=GetParent(decide) || GetParent(advanced)!=GetParent(preference)) {
                if(previewTreeItem!=IntPtr.Zero) {automationNote="waiting for the preview radio group";return false;}
                foreach(IntPtr child in children) {
                    if(WindowClass(child).IndexOf("SysTreeView32",StringComparison.OrdinalIgnoreCase)<0 || !IsWindowEnabled(child))continue;
                    IntPtr item=FindPreviewTreeItem(child);if(item==IntPtr.Zero)continue;
                    IntPtr reply;
                    if(SendMessageTimeout(child,0x110B,new IntPtr(9),item,2,1500,out reply)==IntPtr.Zero || reply==IntPtr.Zero)
                        throw new InvalidOperationException("NVIDIA Control Panel could not open its preview task.");
                    // NVIDIA's task tree separates selection from activation.
                    // TVM_SELECTITEM can highlight a task without opening its
                    // page (including an already-selected task after startup).
                    // Enter activates that exact owned, selected tree item.
                    if(TreeNext(child,9,IntPtr.Zero)!=item)throw new InvalidOperationException("NVIDIA Control Panel did not select the preview task.");
                    if(SendMessageTimeout(child,0x0100,new IntPtr(13),new IntPtr(1),2,1500,out reply)==IntPtr.Zero ||
                       SendMessageTimeout(child,0x0101,new IntPtr(13),new IntPtr(unchecked((int)0xC0000001)),2,1500,out reply)==IntPtr.Zero)
                        throw new InvalidOperationException("NVIDIA Control Panel did not activate the preview task.");
                    previewTreeItem=item;automationNote="activated preview task; waiting for radio group";
                    return false;
                }
                automationNote="waiting for the preview task label";return false;
            }
            if(!IsWindowEnabled(advanced)) throw new InvalidOperationException("NVIDIA Control Panel disabled the advanced 3D option.");
            bool selected=IsChecked(advanced) && !IsChecked(decide) && !IsChecked(preference);
            if(verifyPreviewOnly) {
                if(!selected) throw new InvalidOperationException("The advanced 3D selection was not saved by NVIDIA Control Panel.");
                automationNote="advanced 3D verified in a fresh Control Panel window";return true;
            }
            if(!previewRadioInvoked && !previewApplyInvoked && selected && (apply==IntPtr.Zero || !IsWindowEnabled(apply))) {
                automationNote="advanced 3D already selected";return true;
            }
            if(!previewRadioInvoked && !selected) {
                InvokeNativeButton(advanced);previewRadioInvoked=true;previewSelectedAt=elapsed;
                if(!IsChecked(advanced)) {
                    if(stopped)throw new InvalidOperationException("The NVIDIA preview operation has stopped.");
                    // Inactive native dialogs may ignore BM_CLICK. Set the
                    // radio state and notify only its validated parent/ID.
                    IntPtr reply;
                    SendMessageTimeout(decide,0x00F1,IntPtr.Zero,IntPtr.Zero,2,250,out reply);
                    SendMessageTimeout(preference,0x00F1,IntPtr.Zero,IntPtr.Zero,2,250,out reply);
                    SendMessageTimeout(advanced,0x00F1,new IntPtr(1),IntPtr.Zero,2,250,out reply);
                    if(!NotifyNativeConsent(advanced))throw new InvalidOperationException("The advanced 3D option could not be selected in the background.");
                }
                automationNote="advanced 3D selected; waiting for Apply";return false;
            }
            if(!selected) throw new InvalidOperationException("NVIDIA Control Panel did not retain the advanced 3D selection.");
            if(!previewApplyInvoked) {
                if(apply==IntPtr.Zero || !IsWindowEnabled(apply)) {
                    if(elapsed-previewSelectedAt>2500) throw new InvalidOperationException("NVIDIA Control Panel did not enable Apply for the advanced 3D change.");
                    return false;
                }
                InvokeNativeButton(apply);previewApplyInvoked=true;previewAppliedAt=elapsed;
                automationNote="advanced 3D Apply invoked";return false;
            }
            if(elapsed-previewAppliedAt<750)return false;
            if(apply!=IntPtr.Zero && IsWindowEnabled(apply)) {
                if(!previewApplyNotified && elapsed-previewAppliedAt>=1500) {
                    previewApplyNotified=true;
                    if(NotifyNativeConsent(apply))automationNote="advanced 3D Apply notified; waiting for save";
                }
                if(elapsed-previewAppliedAt>4000)throw new InvalidOperationException("NVIDIA Control Panel did not finish saving the advanced 3D choice.");
                return false;
            }
            automationNote="advanced 3D applied and selected";return true;
        }
        private void RenderInitialPanelWindows(IntPtr[] windows,HashSet<IntPtr> observedVisible,HashSet<IntPtr> revealed,bool accepted) {
            foreach(IntPtr hwnd in windows) {
                if(IsWindowVisible(hwnd) && (advancedPreviewMode || String.Equals(WindowTitle(hwnd),"NVIDIA Control Panel",StringComparison.OrdinalIgnoreCase))) observedVisible.Add(hwnd);
            }
            foreach(IntPtr hwnd in windows) {
                if(IsWindowVisible(hwnd) || observedVisible.Contains(hwnd) || revealed.Contains(hwnd) ||
                   (!advancedPreviewMode && !String.Equals(WindowTitle(hwnd),"NVIDIA Control Panel",StringComparison.OrdinalIgnoreCase))) continue;
                bool hasConsent=FindNativeConsentButton(hwnd,false)!=IntPtr.Zero;
                // A desktop application may honor the launch's SW_HIDE. Render
                // only a recognized initial consent/main window, once and off
                // screen. A retained hidden consent window is never reopened.
                bool initialConsent=hasConsent && !accepted && observedVisible.Count==0 && revealed.Count==0;
                bool newMain=!hasConsent && HasNativePanelNavigation(hwnd,false);
                if(!initialConsent && !newMain) continue;
                PutBehind(hwnd);revealed.Add(hwnd);ShowWindow(hwnd,4);PutBehind(hwnd);
                if(IsWindowVisible(hwnd)) observedVisible.Add(hwnd);
            }
        }
        private void CaptureDiagnostics(IntPtr[] windows,bool accepted,bool invoked) {
            StringBuilder detail=new StringBuilder();int ownedCount;lock(sync){ownedCount=owned.Count;}
            detail.Append("launch=").Append(brokerLaunch?"broker":"direct").Append("; executable=").Append(expectedPath)
                .Append("; launchedPid=").Append(launchedPid).Append("; ownedProcesses=").Append(ownedCount)
                .Append("; ownedWindows=").Append(windows.Length).Append("; accepted=").Append(accepted)
                .Append("; applyInvoked=").Append(invoked).Append("; UI=").Append(nativePanelMode?"native CP path: "+automationNote:(useAutomation?automationNote:"disabled for fixture"));
            if(nativePanelMode) detail.Append("; ownedStatus=").Append(PanelProcessStatus())
                .Append("; successors=").Append(panelSuccessorCount).Append("; initializationRetries=").Append(panelRetryCount)
                .Append("; consentClicks=").Append(panelConsentClicks).Append("; transition=").Append(panelTransition)
                .Append("; candidates=").Append(panelCandidates);
            Stopwatch budget=Stopwatch.StartNew();
            for(int index=0;index<windows.Length && index<8 && budget.ElapsedMilliseconds<700;index++) {
                IntPtr hwnd=windows[index];int pid;GetWindowThreadProcessId(hwnd,out pid);
                detail.Append("; window[").Append(pid).Append('/').Append(hwnd.ToInt64()).Append("]=").Append(WindowClass(hwnd)).Append('|').Append(WindowTitle(hwnd));
                int sampled=0;
                foreach(IntPtr child in ChildWindows(hwnd)) {
                    if(sampled>=32 || budget.ElapsedMilliseconds>=700) break;
                    string name=WindowClass(child);
                    if(name.IndexOf("SysTreeView32",StringComparison.OrdinalIgnoreCase)>=0) {
                        IntPtr count;bool responds=SendMessageTimeout(child,0x1105,IntPtr.Zero,IntPtr.Zero,2,100,out count)!=IntPtr.Zero;
                        detail.Append("; tree=").Append(name).Append("|count=").Append(responds?count.ToInt64().ToString():"unresponsive").Append(IsWindowEnabled(child)?"|enabled":"|disabled");sampled++;
                    } else {
                        detail.Append("; control=").Append(name).Append('|').Append(ControlText(child)).Append(IsWindowEnabled(child)?"|enabled":"|disabled").Append(IsWindowVisible(child)?"|visible":"|hidden");sampled++;
                    }
                }
                if(advancedPreviewMode) {
                    foreach(IntPtr child in ChildWindows(hwnd)) {
                        int id=GetDlgCtrlID(child);
                        if(id>=320 && id<=322)
                            detail.Append("; previewRadio[").Append(id).Append("]=").Append(WindowClass(child)).Append('|').Append(ControlText(child))
                                .Append("|style=").Append((GetWindowLong(child,-16)&15).ToString()).Append("|parent=").Append(GetParent(child).ToInt64())
                                .Append(IsWindowVisible(child)?"|visible":"|hidden").Append(IsWindowEnabled(child)?"|enabled":"|disabled");
                    }
                }
            }
            if(!nativePanelMode) detail.Append("; buttons=").Append(npiButtonDiagnostics);
            diagnostics=detail.ToString(0,Math.Min(detail.Length,6000));
        }
        private static bool Named(AutomationElement element, string value) {
            return String.Equals(Normalize(element.Current.Name),value,StringComparison.OrdinalIgnoreCase);
        }
        private AutomationElement FindNpiApplyButton(AutomationElement root) {
            AutomationElementCollection buttons;
            CacheRequest cache=new CacheRequest();cache.TreeScope=TreeScope.Element;
            cache.Add(AutomationElement.NameProperty);cache.Add(AutomationElement.HelpTextProperty);
            cache.Add(AutomationElement.AutomationIdProperty);cache.Add(AutomationElement.ClassNameProperty);
            cache.Add(AutomationElement.IsEnabledProperty);cache.Add(InvokePattern.Pattern);
            using(cache.Activate()) buttons=root.FindAll(TreeScope.Descendants,new PropertyCondition(AutomationElement.ControlTypeProperty,ControlType.Button));
            List<AutomationElement> named=new List<AutomationElement>();
            List<AutomationElement> described=new List<AutomationElement>();
            StringBuilder snapshot=new StringBuilder();int sampled=0;
            foreach(AutomationElement button in buttons) {
                AutomationElement.AutomationElementInformation info=button.Cached;
                string name=Normalize(info.Name),help=Normalize(info.HelpText);
                if(sampled<32 && snapshot.Length<3500) {
                    snapshot.Append('[').Append("Name=").Append(name).Append(";HelpText=").Append(help)
                        .Append(";AutomationId=").Append(info.AutomationId).Append(";Class=").Append(info.ClassName)
                        .Append(";Enabled=").Append(info.IsEnabled).Append(']');sampled++;
                }
                object invoke;
                if(!button.TryGetCachedPattern(InvokePattern.Pattern,out invoke)) continue;
                bool namedApply=String.Equals(name,"Apply changes",StringComparison.OrdinalIgnoreCase) || String.Equals(name,"Apply",StringComparison.OrdinalIgnoreCase);
                // NPI 3.x uses a custom Text property in its control template,
                // leaving Button.Content and its UIA Name/children empty. WPF
                // exposes the actual button's tooltip as its UIA HelpText.
                bool describedApply=String.Equals(help,"Apply all changes and save",StringComparison.OrdinalIgnoreCase);
                if(!namedApply && !describedApply) {
                    AutomationElementCollection children=button.FindAll(TreeScope.Descendants,new PropertyCondition(AutomationElement.ControlTypeProperty,ControlType.Text));
                    foreach(AutomationElement child in children) if(Named(child,"Apply changes") || Named(child,"Apply")) {namedApply=true;break;}
                }
                if(namedApply) named.Add(button);
                if(describedApply) described.Add(button);
            }
            npiButtonDiagnostics="count="+buttons.Count+" "+snapshot.ToString();
            HashSet<AutomationElement> matches=new HashSet<AutomationElement>(named);
            foreach(AutomationElement button in described) matches.Add(button);
            if(matches.Count>1) throw new InvalidOperationException("Profile Inspector exposed more than one matching Apply button.");
            if(named.Count==1) return named[0];
            if(described.Count==1) return described[0];
            return null;
        }
        private void InvokeButton(AutomationElement button) {
            if(stopped || !Owns(button.Current.ProcessId)) throw new InvalidOperationException("The application button is not owned by this background operation.");
            if(!button.Current.IsEnabled) throw new InvalidOperationException("The expected application button is disabled.");
            IntPtr hwnd=new IntPtr(button.Current.NativeWindowHandle);
            if(hwnd!=IntPtr.Zero) {
                int pid;GetWindowThreadProcessId(hwnd,out pid);
                StringBuilder name=new StringBuilder(256);GetClassName(hwnd,name,name.Capacity);
                string windowClass=name.ToString();
                if(Owns(pid) && (String.Equals(windowClass,"Button",StringComparison.OrdinalIgnoreCase) || windowClass.IndexOf(".BUTTON.",StringComparison.OrdinalIgnoreCase)>=0)) {
                    // Native button click avoids the focus change performed by
                    // WinForms' accessibility Invoke implementation.
                    IntPtr reply;
                    if(SendMessageTimeout(hwnd,0x00F5,IntPtr.Zero,IntPtr.Zero,2,1500,out reply)==IntPtr.Zero)
                        throw new InvalidOperationException("The background application button did not respond.");
                    return;
                }
            }
            object pattern;
            if(!button.TryGetCurrentPattern(InvokePattern.Pattern,out pattern)) throw new InvalidOperationException("The expected application button cannot be invoked in the background.");
            ((InvokePattern)pattern).Invoke();
        }
        private static void RejectErrorWindow(AutomationElement root, bool npi) {
            string name=Normalize(root.Current.Name);
            if(name.IndexOf("error",StringComparison.OrdinalIgnoreCase)>=0 || name.IndexOf("exception",StringComparison.OrdinalIgnoreCase)>=0 || name.IndexOf("not available",StringComparison.OrdinalIgnoreCase)>=0)
                throw new InvalidOperationException("The application reported: "+name);
            object pattern;
            if(npi && root.TryGetCurrentPattern(WindowPattern.Pattern,out pattern) && ((WindowPattern)pattern).Current.IsModal)
                throw new InvalidOperationException("Profile Inspector opened a dialog before Apply completed: "+name);
        }
        private void RunCore(string launchFile,string arguments,bool shell,bool npi,int timeoutMilliseconds) {
            nativePanelMode=!npi;
            ProcessStartInfo start=new ProcessStartInfo(launchFile,arguments??String.Empty);
            start.UseShellExecute=shell;
            start.WindowStyle=ProcessWindowStyle.Hidden;
            start.WorkingDirectory=Path.GetDirectoryName(expectedPath);
            brokerLaunch=shell;
            launchedAt=DateTime.UtcNow.AddSeconds(-1).Ticks;
            launchStarted=true;
            Process launched=Process.Start(start);
            try {
                if(launched==null && !shell) throw new InvalidOperationException("The background application process did not start.");
                if(!shell) {
                    if(nativePanelMode) {RememberPanelProcess(launched);launchedPid=launched.Id;launched=null;}
                    else {launchedPid=launched.Id;lock(sync){owned.Add(launchedPid);ownedStarts[launchedPid]=launched.StartTime.ToUniversalTime().Ticks;}}
                }
            } finally {if(launched!=null)launched.Dispose();}
            Stopwatch watch=Stopwatch.StartNew();
            bool accepted=false, invoked=false;
            long invokedAt=0,diagnosedAt=-1000;
            IntPtr nativeConsent=IntPtr.Zero;
            long nativeConsentAt=0;
            bool nativeConsentNotified=false;
            HashSet<IntPtr> observedPanelWindows=new HashSet<IntPtr>();
            HashSet<IntPtr> revealedPanelWindows=new HashSet<IntPtr>();
            while(!stopped && watch.ElapsedMilliseconds<timeoutMilliseconds) {
                if(guardFailure!=null) throw new InvalidOperationException("The background window guard failed.",guardFailure);
                if(!npi) {
                    RefreshPanelProcesses(watch.ElapsedMilliseconds,false);
                    if(RetryPanelInitialization(launchFile,arguments,watch.ElapsedMilliseconds,timeoutMilliseconds)) {
                        accepted=false;nativeConsent=IntPtr.Zero;nativeConsentAt=0;nativeConsentNotified=false;
                        observedPanelWindows.Clear();revealedPanelWindows.Clear();
                        automationNote="initial process exited; waiting for relaunched task navigation";
                    }
                }
                IntPtr[] windows=Windows();
                if(!npi) RenderInitialPanelWindows(windows,observedPanelWindows,revealedPanelWindows,accepted);
                if(watch.ElapsedMilliseconds-diagnosedAt>=1000) {CaptureDiagnostics(windows,accepted,invoked);diagnosedAt=watch.ElapsedMilliseconds;}
                if(!npi) {
                    // The real NVIDIA consent dialog and task tree can expose
                    // no UI Automation children. Inspect its native controls
                    // first, before any potentially unresponsive UIA provider.
                    bool consentPending=false;
                    foreach(IntPtr hwnd in windows) {
                        PutBehind(hwnd);
                        IntPtr agree=FindNativeConsentButton(hwnd);
                        if(agree==IntPtr.Zero) continue;
                        consentPending=true;
                        if(!accepted && IsWindowEnabled(agree)) {
                            InvokeNativeButton(agree);accepted=true;panelConsentClicks++;nativeConsent=agree;nativeConsentAt=watch.ElapsedMilliseconds;automationNote="native consent clicked; waiting for task navigation";
                        } else if(agree==nativeConsent && !nativeConsentNotified && watch.ElapsedMilliseconds-nativeConsentAt>=1500 && IsWindowEnabled(agree)) {
                            nativeConsentNotified=true;
                            if(NotifyNativeConsent(agree)) automationNote="native consent notified; waiting for task navigation";
                        }
                    }
                    if(consentPending) {Thread.Sleep(100);continue;}
                    foreach(IntPtr hwnd in windows) {
                        if(!HasNativePanelNavigation(hwnd)) continue;
                        int pid;GetWindowThreadProcessId(hwnd,out pid);
                        if(advancedPreviewMode) {
                            RejectPreviewDialogs(hwnd);
                            bool complete=AdvancePreview(hwnd,watch.ElapsedMilliseconds);
                            invoked=previewApplyInvoked;
                            if(!complete)continue;
                            RejectPreviewDialogs(hwnd);
                            CaptureDiagnostics(windows,accepted,invoked);
                            result=new BackgroundUiResult {Ready=true,Accepted=accepted,ApplyInvoked=invoked,Completed=true,Advanced3DModeVerified=true,ProcessId=pid,Diagnostics=diagnostics};
                            return;
                        }
                        automationNote="native populated task navigation ready";
                        CaptureDiagnostics(windows,accepted,invoked);
                        result=new BackgroundUiResult { Ready=true, Accepted=accepted, Completed=true, ProcessId=pid, Diagnostics=diagnostics };
                        return;
                    }
                }
                // Control Panel's native polling must not wait on an absent or
                // hung UIA provider. Profile Inspector is WPF and uses UIA.
                if(!npi || !useAutomation) {Thread.Sleep(100);continue;}
                foreach(IntPtr hwnd in windows) {
                    if(stopped) return;
                    PutBehind(hwnd);
                    // Query the actual owned main window, not WPF's invisible
                    // resource, input-method, popup, or notification HWNDs.
                    if(!IsWindowVisible(hwnd) || !IsWindowEnabled(hwnd) || !String.Equals(WindowTitle(hwnd),"NVIDIA PROFILE INSPECTOR",StringComparison.OrdinalIgnoreCase)) continue;
                    AutomationElement root;
                    try { root=AutomationElement.FromHandle(hwnd); }
                    catch(ElementNotAvailableException) {automationNote="window unavailable";continue;}
                    catch(COMException exception) {automationNote="provider error "+exception.ErrorCode;if(npi)throw;continue;}
                    if(root==null) {automationNote="no root";continue;}
                    automationNote="root available; waiting for expected controls";
                    RejectErrorWindow(root,npi);
                    if(npi) {
                        AutomationElement apply=FindNpiApplyButton(root);
                        if(apply==null) continue;
                        if(!invoked) {
                            if(!apply.Current.IsEnabled) continue;
                            invoked=true; invokedAt=watch.ElapsedMilliseconds;
                            InvokeButton(apply);
                        }
                        if(watch.ElapsedMilliseconds-invokedAt<750) continue;
                        IntPtr reply;
                        if(SendMessageTimeout(hwnd,0,IntPtr.Zero,IntPtr.Zero,2,500,out reply)==IntPtr.Zero) continue;
                        if(!root.Current.IsEnabled) continue;
                        foreach(IntPtr candidate in Windows()) {
                            AutomationElement other=AutomationElement.FromHandle(candidate);
                            if(other!=null) RejectErrorWindow(other,true);
                        }
                        // Invoke returned, the UI thread responds, and no owned
                        // modal/error is open. The caller separately verifies NVAPI.
                        int pid; GetWindowThreadProcessId(hwnd,out pid);
                        automationNote="Apply invoked and UI responsive";CaptureDiagnostics(windows,accepted,invoked);
                        result=new BackgroundUiResult { Ready=true, ApplyInvoked=true, Completed=true, ProcessId=pid, Diagnostics=diagnostics };
                        return;
                    }
                }
                Thread.Sleep(100);
            }
            if(!stopped) {
                CaptureDiagnostics(Windows(),accepted,invoked);
                TimeoutException timeout=new TimeoutException(npi ? "Profile Inspector did not finish its background Apply step." : (advancedPreviewMode ? "NVIDIA Control Panel did not finish its advanced 3D preview step." : "The driver is installed, but NVIDIA Control Panel initialization did not finish."));
                timeout.Data["TaC9GpuBackgroundUiDiagnostics"]=diagnostics;throw timeout;
            }
        }
        public BackgroundUiResult Run(string launchFile,string arguments,bool shell,bool npi,int timeoutMilliseconds) {
            StartGuard();
            Thread worker=new Thread(delegate() { try { RunCore(launchFile,arguments,shell,npi,timeoutMilliseconds); } catch(Exception exception) { failure=exception; } });
            worker.IsBackground=true; worker.SetApartmentState(ApartmentState.STA); worker.Start();
            if(!worker.Join(timeoutMilliseconds+3000)) { stopped=true;TimeoutException timeout=new TimeoutException("The application's background UI did not respond before the deadline.");timeout.Data["TaC9GpuBackgroundUiDiagnostics"]=diagnostics;throw timeout; }
            if(failure!=null) {InvalidOperationException wrapped=new InvalidOperationException(failure.Message,failure);wrapped.Data["TaC9GpuBackgroundUiDiagnostics"]=diagnostics;throw wrapped;}
            if(result==null || !result.Completed) throw new InvalidOperationException("The background application step did not finish.");
            return result;
        }
        public BackgroundUiResult RunAdvancedPreview(string launchFile,string arguments,bool shell,bool verifyOnly,int timeoutMilliseconds) {
            advancedPreviewMode=true;verifyPreviewOnly=verifyOnly;
            return Run(launchFile,arguments,shell,false,timeoutMilliseconds);
        }
        public void Dispose() {
            // Close only new processes with the exact verified executable path.
            closing=true;
            IntPtr[] closingWindows=Windows();
            // Closing a modal window can activate its owner. Disable and hide
            // every owned window before closing any one of them.
            foreach(IntPtr hwnd in closingWindows) EnableWindow(hwnd,false);
            foreach(IntPtr hwnd in closingWindows) ShowWindow(hwnd,0);
            foreach(IntPtr hwnd in closingWindows) {
                Rectangle bounds;
                lock(sync) { if(!originalBounds.TryGetValue(hwnd,out bounds)) GetWindowRect(hwnd,out bounds); }
                int left=GetSystemMetrics(76),top=GetSystemMetrics(77),width=GetSystemMetrics(78),height=GetSystemMetrics(79);
                if(bounds.Right<=left || bounds.Bottom<=top || bounds.Left>=left+width || bounds.Top>=top+height) {
                    int w=Math.Max(320,Math.Min(1200,bounds.Right-bounds.Left));
                    int h=Math.Max(200,Math.Min(900,bounds.Bottom-bounds.Top));
                    bounds.Left=left+60;bounds.Top=top+60;bounds.Right=bounds.Left+w;bounds.Bottom=bounds.Top+h;
                }
                // NPI saves its window coordinates on closing. Restore usable
                // bounds while hidden so its next manual launch stays on-screen.
                SetWindowPos(hwnd,new IntPtr(1),bounds.Left,bounds.Top,Math.Max(100,bounds.Right-bounds.Left),Math.Max(80,bounds.Bottom-bounds.Top),0x0010|0x0400);
            }
            // Restore every window before closing any: closing an auxiliary
            // HWND can end the process before its main bounds are restored.
            // On failure, do not dismiss modal/error dialogs that may activate
            // their owner. Terminate only the exact process this session owns.
            if(result!=null && result.Completed) foreach(IntPtr hwnd in closingWindows) PostMessage(hwnd,0x0010,IntPtr.Zero,IntPtr.Zero);
            Stopwatch wait=Stopwatch.StartNew();
            while(result!=null && result.Completed && wait.ElapsedMilliseconds<1500) {
                bool alive=false; lock(sync) { foreach(int pid in owned) if(IsExpectedProcess(pid)) alive=true; }
                if(!alive) break;
                Thread.Sleep(50);
            }
            List<int> stillOpen=new List<int>();
            lock(sync) { foreach(int pid in owned) if(IsExpectedProcess(pid)) {
                try { using(Process process=Process.GetProcessById(pid)) { process.Kill(); process.WaitForExit(1500); } } catch {}
                if(IsExpectedProcess(pid)) stillOpen.Add(pid);
            } }
            stopped=true;
            if(guard!=null && guard.IsAlive) guard.Join(1000);
            lock(sync) {foreach(Process process in ownedPanelProcesses.Values) process.Dispose();ownedPanelProcesses.Clear();}
            if(stillOpen.Count>0) throw new InvalidOperationException("The background application could not be closed after its setup step.");
            if(result!=null) result.Closed=true;
        }
    }
}
'@
    $framework=Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\WPF'
    if(-not (Test-Path -LiteralPath $framework)) {$framework=Join-Path $env:WINDIR 'Microsoft.NET\Framework\v4.0.30319\WPF'}
    Add-Type -TypeDefinition $source -ReferencedAssemblies @((Join-Path $framework 'UIAutomationClient.dll'),(Join-Path $framework 'UIAutomationTypes.dll'),(Join-Path $framework 'WindowsBase.dll')) -ErrorAction Stop
}

function Initialize-TaC9AutoControlPanelBackground {
    [CmdletBinding()]
    param([ValidateRange(10,120)][int]$TimeoutSeconds=45,[switch]$Advanced3DMode,[switch]$VerifyOnly)
    if($VerifyOnly -and -not $Advanced3DMode) {throw 'Preview verification requires the advanced 3D mode operation.'}
    Initialize-TaC9GpuBackgroundUi
    $candidates=New-Object 'Collections.Generic.List[object]'
    foreach($package in @(Get-AppxPackage -Name 'NVIDIACorp.NVIDIAControlPanel' -ErrorAction SilentlyContinue)) {
        foreach($file in @(Get-ChildItem -LiteralPath $package.InstallLocation -Filter 'nvcplui.exe' -File -Recurse -ErrorAction SilentlyContinue)) {
            # Launch the verified desktop executable directly. AppsFolder
            # activation can return only Explorer's PID or hand off to another
            # process, leaving consent outside the operation's ownership.
            $candidates.Add([pscustomobject]@{Exe=$file.FullName;Launch=$file.FullName;Arguments='';Shell=$false})
        }
    }
    foreach($root in @($env:ProgramFiles,${env:ProgramFiles(x86)})) {
        if($root) {$exe=Join-Path $root 'NVIDIA Corporation\Control Panel Client\nvcplui.exe';if(Test-Path -LiteralPath $exe -PathType Leaf){$candidates.Add([pscustomobject]@{Exe=$exe;Launch=$exe;Arguments='';Shell=$false})}}
    }
    $candidate=$null
    foreach($item in $candidates) {
        $signature=Get-AuthenticodeSignature -LiteralPath $item.Exe -ErrorAction SilentlyContinue
        if($signature.Status -eq 'Valid' -and $signature.SignerCertificate.Subject -match 'NVIDIA') {$candidate=$item;break}
    }
    if(-not $candidate) {throw 'The signed NVIDIA Control Panel application could not be located for initialization.'}
    if(@(Get-Process -Name nvcplui -ErrorAction SilentlyContinue).Count) {throw 'NVIDIA Control Panel is already open. Close it before running automatic initialization.'}
    $session=New-Object TaC9.Gpu.BackgroundUiSession -ArgumentList ([string]$candidate.Exe)
    try {
        if($Advanced3DMode) {return $session.RunAdvancedPreview([string]$candidate.Launch,[string]$candidate.Arguments,[bool]$candidate.Shell,[bool]$VerifyOnly,($TimeoutSeconds*1000))}
        return $session.Run([string]$candidate.Launch,[string]$candidate.Arguments,[bool]$candidate.Shell,$false,($TimeoutSeconds*1000))
    }
    catch {
        $failure=[InvalidOperationException]::new($_.Exception.GetBaseException().Message,$_.Exception)
        $failure.Data['TaC9GpuBackgroundUiDiagnostics']=[string]$session.Diagnostics
        if(Get-Command Write-TaC9AutoLog -ErrorAction SilentlyContinue) {Write-TaC9AutoLog ('NVIDIA Control Panel initialization diagnostics: '+$session.Diagnostics)}
        throw $failure
    }
    finally {$session.Dispose()}
}

function Invoke-TaC9AutoNpiApplyBackground {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$NpiExecutable,[ValidateRange(10,120)][int]$TimeoutSeconds=45)
    Initialize-TaC9GpuBackgroundUi
    $exe=(Resolve-Path -LiteralPath $NpiExecutable -ErrorAction Stop).ProviderPath
    if([IO.Path]::GetFileName($exe) -ine 'nvidiaProfileInspector.exe') {throw 'The background Apply step requires the verified NVIDIA Profile Inspector executable.'}
    if(@(Get-Process -Name nvidiaProfileInspector -ErrorAction SilentlyContinue).Count) {throw 'NVIDIA Profile Inspector is already open. Close it before running the automatic Apply step.'}
    $session=New-Object TaC9.Gpu.BackgroundUiSession -ArgumentList $exe
    try {return $session.Run($exe,'',$false,$true,($TimeoutSeconds*1000))}
    catch {
        $failure=[InvalidOperationException]::new($_.Exception.GetBaseException().Message,$_.Exception)
        $failure.Data['TaC9GpuBackgroundUiDiagnostics']=[string]$session.Diagnostics
        if(Get-Command Write-TaC9AutoLog -ErrorAction SilentlyContinue) {Write-TaC9AutoLog ('Profile Inspector background Apply diagnostics: '+$session.Diagnostics)}
        throw $failure
    }
    finally {$session.Dispose()}
}

function Read-TaC9GpuBo7ProfileState {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory=$true)][string]$NpiExecutable,
        [string[]]$ApplicationPaths = @(),
        [ValidateSet(0,1)][uint32]$ExpectedRebarValue = 0,
        [switch]$AllowUnconfiguredRebar
    )

    # A system-level ReBAR capability indicator does not verify this game's
    # driver profile. Read the saved database in a new session after Apply.
    $profileName = 'Call of Duty: Black Ops 7'
    $settingId = [uint32]0x000f00ba
    $requiredMappings = @(
        @{Name='1-game_test.exe';FindFile='cod25.txt'},
        @{Name='38985ca0.corebase_5bkah9njm3e9g';FindFile='cod25.txt'},
        @{Name='cod25-cod.exe';FindFile=''},
        @{Name='mp25-cod.exe';FindFile=''},
        @{Name='cod.exe';FindFile='cod25.txt'},
        @{Name='4-game_profile.exe';FindFile='cod25.txt'}
    )
    if (-not [Environment]::Is64BitProcess) { throw 'The Black Ops 7 profile check requires a 64-bit process.' }
    $resolved = (Resolve-Path -LiteralPath $NpiExecutable -ErrorAction Stop).Path
    $assembly = [Reflection.Assembly]::LoadFrom($resolved)
    $wrapperType = $assembly.GetType('nvidiaProfileInspector.Native.NVAPI2.NvapiDrsWrapper', $true)
    $flags = [Reflection.BindingFlags]'Public,NonPublic,Instance,Static'
    $instance = $wrapperType.GetProperty('Instance', $flags).GetValue($null, $null)
    $delegates = @{}
    # Deliberately load no write, import, restore, or save functions.
    foreach ($name in @('DRS_CreateSession','DRS_DestroySession','DRS_LoadSettings','DRS_FindProfileByName','DRS_GetProfileInfo')) {
        $field = $wrapperType.GetField($name, $flags)
        if (-not $field) { throw ('Black Ops 7 profile readback is unavailable: ' + $name + '.') }
        $delegates[$name] = $field.GetValue($instance)
        if (-not $delegates[$name]) { throw ('Black Ops 7 profile readback is unavailable: ' + $name + '.') }
    }
    $paths = @($ApplicationPaths | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | Select-Object -Unique)
    if ($AllowUnconfiguredRebar -and $paths.Count -gt 0) { throw 'Executable ReBAR verification requires an explicit saved game setting.' }
    if ($paths.Count -gt 0) {
        $field = $wrapperType.GetField('DRS_FindApplicationByName', $flags)
        if (-not $field) { throw 'NVIDIA cannot read back the Black Ops 7 executable profile.' }
        $delegates.DRS_FindApplicationByName = $field.GetValue($instance)
        if (-not $delegates.DRS_FindApplicationByName) { throw 'NVIDIA cannot read back the Black Ops 7 executable profile.' }
    }
    $profileType = $assembly.GetType('nvidiaProfileInspector.Native.NVAPI2.NVDRS_PROFILE', $true)
    $applicationType = $assembly.GetType('nvidiaProfileInspector.Native.NVAPI2.NVDRS_APPLICATION_V4', $true)
    $settingType = $assembly.GetType('nvidiaProfileInspector.Native.NVAPI2.NVDRS_SETTING', $true)
    $enumMethod = $wrapperType.GetMethod('DRS_EnumApplications', $flags)
    if (-not $enumMethod -or -not $enumMethod.IsGenericMethodDefinition) { throw 'NVIDIA cannot enumerate the Black Ops 7 executable mappings.' }
    $enumMethod = $enumMethod.MakeGenericMethod([type[]]@($applicationType))
    $profileVersion = [uint32]$wrapperType.GetField('NVDRS_PROFILE_VER', $flags).GetValue($instance)
    $applicationVersion = [uint32]$wrapperType.GetField('NVDRS_APPLICATION_VER_V4', $flags).GetValue($instance)
    $settingVersion = [uint32]$wrapperType.GetField('NVDRS_SETTING_VER', $flags).GetValue($instance)
    $statuses = [ordered]@{}
    $session = [IntPtr]::Zero
    $result = $null
    try {
        $arguments = [object[]]@([IntPtr]::Zero)
        $statuses.CreateSession = [int]$delegates.DRS_CreateSession.DynamicInvoke($arguments)
        $session = [IntPtr]$arguments[0]
        if ($statuses.CreateSession -ne 0 -or $session -eq [IntPtr]::Zero) { throw ('Black Ops 7 profile session could not be created. NVIDIA status ' + $statuses.CreateSession + '.') }
        $statuses.LoadSettings = [int]$delegates.DRS_LoadSettings.DynamicInvoke([object[]]@($session))
        if ($statuses.LoadSettings -ne 0) { throw ('The saved NVIDIA profiles could not be read. NVIDIA status ' + $statuses.LoadSettings + '.') }
        $arguments = [object[]]@($session, [Text.StringBuilder]::new($profileName), [IntPtr]::Zero)
        $statuses.FindProfile = [int]$delegates.DRS_FindProfileByName.DynamicInvoke($arguments)
        $profile = [IntPtr]$arguments[2]
        if ($statuses.FindProfile -ne 0 -or $profile -eq [IntPtr]::Zero) { throw ('The saved Black Ops 7 NVIDIA profile was not found. NVIDIA status ' + $statuses.FindProfile + '.') }

        $info = [Activator]::CreateInstance($profileType)
        $info.version = $profileVersion
        $arguments = [object[]]@($session, $profile, $info)
        $statuses.GetProfileInfo = [int]$delegates.DRS_GetProfileInfo.DynamicInvoke($arguments)
        $info = $arguments[2]
        if ($statuses.GetProfileInfo -ne 0 -or [string]$info.profileName -cne $profileName) { throw ('NVIDIA did not confirm the Black Ops 7 profile identity. NVIDIA status ' + $statuses.GetProfileInfo + '.') }
        $count = [uint32]$info.numOfApps
        if ($count -lt $requiredMappings.Count -or $count -gt 256) { throw 'The saved Black Ops 7 profile has an incomplete or unexpected executable list.' }
        $applications = [Array]::CreateInstance($applicationType, [int]$count)
        for ($index = 0; $index -lt $applications.Length; $index++) {
            $application = [Activator]::CreateInstance($applicationType)
            $application.version = $applicationVersion
            $applications.SetValue($application, $index)
        }
        $arguments = [object[]]@($session, $profile, [uint32]0, $count, $applications)
        $statuses.EnumApplications = [int]$enumMethod.Invoke($instance, $arguments)
        $count = [uint32]$arguments[3]
        $applications = $arguments[4]
        if ($statuses.EnumApplications -ne 0 -or $count -ne [uint32]$info.numOfApps -or $null -eq $applications -or $applications.Length -lt $count) {
            throw ('The Black Ops 7 executable mappings could not be read completely. NVIDIA status ' + $statuses.EnumApplications + '.')
        }
        $mappings = @(
            for ($index = 0; $index -lt $count; $index++) {
                [pscustomobject]@{ Name=[string]$applications[$index].appName; FindFile=[string]$applications[$index].fileInFolder }
            }
        )
        foreach ($required in $requiredMappings) {
            if (@($mappings | Where-Object { $_.Name -ieq $required.Name -and $_.FindFile -ieq $required.FindFile }).Count -ne 1) {
                throw ('The saved Black Ops 7 profile is missing its expected mapping for ' + $required.Name + '.')
            }
        }
        $setting = [Activator]::CreateInstance($settingType)
        $setting.version = $settingVersion
        $statuses.GetSetting = [int]$instance.DRS_GetSetting($session, $profile, $settingId, [ref]$setting)
        # The imported profile may omit ReBAR. Before the refresh, accept
        # absent/default/inherited values, but still validate the game mappings.
        $settingMissing = $statuses.GetSetting -eq -160 # NVAPI_SETTING_NOT_FOUND
        if ($statuses.GetSetting -ne 0 -and -not ($AllowUnconfiguredRebar -and $settingMissing)) { throw ('Black Ops 7 ReBAR could not be read back. NVIDIA status ' + $statuses.GetSetting + '.') }
        if (-not $settingMissing -and ([uint32]$setting.settingId -ne $settingId -or [int]$setting.settingType -ne 0)) { throw 'NVIDIA returned an unexpected Black Ops 7 ReBAR setting.' }
        $value = if ($settingMissing) { $null } else { [uint32]$setting.currentValue.dwordValue }
        # After each commit, only an explicit game override is sufficient.
        if (-not $AllowUnconfiguredRebar -and
            ([int]$setting.settingLocation -ne 0 -or [uint32]$setting.isCurrentPredefined -ne 0 -or $value -ne $ExpectedRebarValue)) {
            throw ('Black Ops 7 ReBAR was not saved as the requested explicit game setting. Expected=' + $ExpectedRebarValue + ', value=' + $value +
                ', location=' + [int]$setting.settingLocation + ', predefined=' + [uint32]$setting.isCurrentPredefined + '.')
        }

        $checks = @(
            foreach ($path in $paths) {
                if (-not [IO.Path]::IsPathRooted($path)) { throw 'Black Ops 7 executable verification requires the full game executable path.' }
                $application = [Activator]::CreateInstance($applicationType)
                $application.version = $applicationVersion
                $arguments = [object[]]@($session, [Text.StringBuilder]::new($path), [IntPtr]::Zero, $application)
                $status = [int]$delegates.DRS_FindApplicationByName.DynamicInvoke($arguments)
                $resolvedProfile = [IntPtr]$arguments[2]
                $application = $arguments[3]
                if ($status -ne 0 -or $resolvedProfile -ne $profile) { throw ('The Black Ops 7 executable did not resolve to the verified game profile: ' + [IO.Path]::GetFileName($path) + '. NVIDIA status ' + $status + '.') }
                $applicationSetting = [Activator]::CreateInstance($settingType)
                $applicationSetting.version = $settingVersion
                $readStatus = [int]$instance.DRS_GetSetting($session, $resolvedProfile, $settingId, [ref]$applicationSetting)
                if ($readStatus -ne 0 -or [uint32]$applicationSetting.settingId -ne $settingId -or [int]$applicationSetting.settingType -ne 0 -or
                    [int]$applicationSetting.settingLocation -ne 0 -or [uint32]$applicationSetting.isCurrentPredefined -ne 0 -or [uint32]$applicationSetting.currentValue.dwordValue -ne $ExpectedRebarValue) {
                    throw ('The Black Ops 7 executable ReBAR setting could not be verified. NVIDIA status ' + $readStatus + '.')
                }
                [pscustomobject]@{ Executable=[IO.Path]::GetFileName($path); ProfileName=$profileName; MappedName=[string]$application.appName; FindFile=[string]$application.fileInFolder; FindStatus=$status; ReadStatus=$readStatus; RebarValue=$ExpectedRebarValue }
            }
        )
        $result = [pscustomobject]@{
            Verified=$true; RebarVerified=(-not $AllowUnconfiguredRebar); ProfileName=$profileName; SettingId='0x000f00ba'; RebarValue=$value
            SettingLocation=[int]$setting.settingLocation; IsCurrentPredefined=[uint32]$setting.isCurrentPredefined
            MappedApplications=$mappings; ApplicationChecks=$checks; RuntimeExecutableVerified=($checks.Count -gt 0)
            NativeStatuses=$statuses
        }
    } finally {
        if ($session -ne [IntPtr]::Zero) {
            $statuses.DestroySession = [int]$delegates.DRS_DestroySession.DynamicInvoke([object[]]@($session))
        }
    }
    if ($statuses.DestroySession -ne 0) { throw ('The Black Ops 7 readback session did not close cleanly. NVIDIA status ' + $statuses.DestroySession + '.') }
    return $result
}

function Assert-TaC9GpuBo7ProfileApplied {
    [CmdletBinding()]
    param([Parameter(Mandatory=$true)][string]$NpiExecutable,[string[]]$ApplicationPaths=@())
    Read-TaC9GpuBo7ProfileState -NpiExecutable $NpiExecutable -ApplicationPaths $ApplicationPaths -ExpectedRebarValue 0
}

function Set-TaC9GpuBo7RebarProfileValue {
    [CmdletBinding()]
    param([Parameter(Mandatory=$true)][string]$NpiExecutable,[Parameter(Mandatory=$true)][ValidateSet(0,1)][uint32]$Value)

    $profileName = 'Call of Duty: Black Ops 7'
    $settingId = [uint32]0x000f00ba
    if (-not [Environment]::Is64BitProcess) { throw 'The Black Ops 7 profile refresh requires a 64-bit process.' }
    $assembly = [Reflection.Assembly]::LoadFrom((Resolve-Path -LiteralPath $NpiExecutable -ErrorAction Stop).Path)
    $wrapperType = $assembly.GetType('nvidiaProfileInspector.Native.NVAPI2.NvapiDrsWrapper', $true)
    $flags = [Reflection.BindingFlags]'Public,NonPublic,Instance,Static'
    $instance = $wrapperType.GetProperty('Instance', $flags).GetValue($null, $null)
    $delegates = @{}
    foreach ($name in @('DRS_CreateSession','DRS_DestroySession','DRS_LoadSettings','DRS_FindProfileByName','DRS_GetProfileInfo','DRS_SaveSettings')) {
        $field = $wrapperType.GetField($name, $flags)
        if (-not $field) { throw ('Black Ops 7 profile refresh is unavailable: ' + $name + '.') }
        $delegates[$name] = $field.GetValue($instance)
        if (-not $delegates[$name]) { throw ('Black Ops 7 profile refresh is unavailable: ' + $name + '.') }
    }
    $statuses = [ordered]@{}
    $session = [IntPtr]::Zero
    try {
        $arguments = [object[]]@([IntPtr]::Zero)
        $statuses.CreateSession = [int]$delegates.DRS_CreateSession.DynamicInvoke($arguments)
        $session = [IntPtr]$arguments[0]
        if ($statuses.CreateSession -ne 0 -or $session -eq [IntPtr]::Zero) { throw ('Black Ops 7 profile refresh could not create a session. NVIDIA status ' + $statuses.CreateSession + '.') }
        $statuses.LoadSettings = [int]$delegates.DRS_LoadSettings.DynamicInvoke([object[]]@($session))
        if ($statuses.LoadSettings -ne 0) { throw ('Black Ops 7 profile refresh could not load settings. NVIDIA status ' + $statuses.LoadSettings + '.') }
        $arguments = [object[]]@($session, [Text.StringBuilder]::new($profileName), [IntPtr]::Zero)
        $statuses.FindProfile = [int]$delegates.DRS_FindProfileByName.DynamicInvoke($arguments)
        $profile = [IntPtr]$arguments[2]
        if ($statuses.FindProfile -ne 0 -or $profile -eq [IntPtr]::Zero) { throw ('Black Ops 7 profile refresh could not find the game profile. NVIDIA status ' + $statuses.FindProfile + '.') }
        $info = [Activator]::CreateInstance($assembly.GetType('nvidiaProfileInspector.Native.NVAPI2.NVDRS_PROFILE', $true))
        $info.version = [uint32]$wrapperType.GetField('NVDRS_PROFILE_VER', $flags).GetValue($instance)
        $arguments = [object[]]@($session, $profile, $info)
        $statuses.GetProfileInfo = [int]$delegates.DRS_GetProfileInfo.DynamicInvoke($arguments)
        if ($statuses.GetProfileInfo -ne 0 -or [string]$arguments[2].profileName -cne $profileName) { throw 'Black Ops 7 profile refresh could not confirm the game profile identity.' }
        $setting = [Activator]::CreateInstance($assembly.GetType('nvidiaProfileInspector.Native.NVAPI2.NVDRS_SETTING', $true))
        $setting.version = [uint32]$wrapperType.GetField('NVDRS_SETTING_VER', $flags).GetValue($instance)
        $statuses.GetSetting = [int]$instance.DRS_GetSetting($session, $profile, $settingId, [ref]$setting)
        if ($statuses.GetSetting -eq -160) { # NVAPI_SETTING_NOT_FOUND: create only this game's override.
            $setting.settingId = $settingId
            $setting.settingType = 0
        } elseif ($statuses.GetSetting -ne 0 -or [uint32]$setting.settingId -ne $settingId -or [int]$setting.settingType -ne 0) {
            throw ('Black Ops 7 profile refresh could not read the ReBAR feature. NVIDIA status ' + $statuses.GetSetting + '.')
        }
        $currentValue = $setting.currentValue
        $currentValue.dwordValue = $Value
        $setting.currentValue = $currentValue
        $setting.isCurrentPredefined = [uint32]0
        $setting.settingLocation = 0
        $statuses.SetSetting = [int]$instance.DRS_SetSetting($session, $profile, [ref]$setting)
        if ($statuses.SetSetting -ne 0) { throw ('Black Ops 7 ReBAR value ' + $Value + ' could not be applied. NVIDIA status ' + $statuses.SetSetting + '.') }
        $statuses.SaveSettings = [int]$delegates.DRS_SaveSettings.DynamicInvoke([object[]]@($session))
        if ($statuses.SaveSettings -ne 0) { throw ('Black Ops 7 ReBAR value ' + $Value + ' could not be saved. NVIDIA status ' + $statuses.SaveSettings + '.') }
    } finally {
        if ($session -ne [IntPtr]::Zero) { $statuses.DestroySession = [int]$delegates.DRS_DestroySession.DynamicInvoke([object[]]@($session)) }
    }
    if ($statuses.DestroySession -ne 0) { throw ('The Black Ops 7 profile write session did not close cleanly. NVIDIA status ' + $statuses.DestroySession + '.') }
    [pscustomobject]@{ Saved=$true; ProfileName=$profileName; SettingId='0x000f00ba'; RebarValue=$Value; NativeStatuses=$statuses }
}

function Read-TaC9GpuGlobalRebarState {
    [CmdletBinding()]
    param([Parameter(Mandatory=$true)][string]$NpiExecutable)
    $assembly = [Reflection.Assembly]::LoadFrom((Resolve-Path -LiteralPath $NpiExecutable -ErrorAction Stop).Path)
    $wrapperType = $assembly.GetType('nvidiaProfileInspector.Native.NVAPI2.NvapiDrsWrapper', $true)
    $flags = [Reflection.BindingFlags]'Public,NonPublic,Instance,Static'
    $instance = $wrapperType.GetProperty('Instance', $flags).GetValue($null, $null)
    $delegates = @{}
    # This helper observes the global value only. It loads no write functions.
    foreach ($name in @('DRS_CreateSession','DRS_DestroySession','DRS_LoadSettings','DRS_GetBaseProfile')) {
        $field = $wrapperType.GetField($name, $flags)
        if (-not $field) { throw ('The global ReBAR comparison is unavailable: ' + $name + '.') }
        $delegates[$name] = $field.GetValue($instance)
        if (-not $delegates[$name]) { throw ('The global ReBAR comparison is unavailable: ' + $name + '.') }
    }
    $session = [IntPtr]::Zero
    $statuses = [ordered]@{}
    $result = $null
    try {
        $arguments = [object[]]@([IntPtr]::Zero)
        $statuses.CreateSession = [int]$delegates.DRS_CreateSession.DynamicInvoke($arguments)
        $session = [IntPtr]$arguments[0]
        if ($statuses.CreateSession -ne 0 -or $session -eq [IntPtr]::Zero) { throw 'The global ReBAR comparison could not create a read session.' }
        $statuses.LoadSettings = [int]$delegates.DRS_LoadSettings.DynamicInvoke([object[]]@($session))
        if ($statuses.LoadSettings -ne 0) { throw 'The global ReBAR comparison could not load settings.' }
        $arguments = [object[]]@($session, [IntPtr]::Zero)
        $statuses.GetBaseProfile = [int]$delegates.DRS_GetBaseProfile.DynamicInvoke($arguments)
        $profile = [IntPtr]$arguments[1]
        if ($statuses.GetBaseProfile -ne 0 -or $profile -eq [IntPtr]::Zero) { throw 'The global ReBAR comparison could not find the base profile.' }
        $setting = [Activator]::CreateInstance($assembly.GetType('nvidiaProfileInspector.Native.NVAPI2.NVDRS_SETTING', $true))
        $setting.version = [uint32]$wrapperType.GetField('NVDRS_SETTING_VER', $flags).GetValue($instance)
        $statuses.GetSetting = [int]$instance.DRS_GetSetting($session, $profile, [uint32]0x000f00ba, [ref]$setting)
        $settingMissing = $statuses.GetSetting -eq -160 # An absent global setting must stay absent.
        if (-not $settingMissing -and ($statuses.GetSetting -ne 0 -or [uint32]$setting.settingId -ne [uint32]0x000f00ba -or [int]$setting.settingType -ne 0)) { throw 'The global ReBAR value could not be read for comparison.' }
        $result = [pscustomobject]@{
            RebarValue=$(if ($settingMissing) { $null } else { [uint32]$setting.currentValue.dwordValue })
            SettingLocation=$(if ($settingMissing) { -1 } else { [int]$setting.settingLocation })
            IsCurrentPredefined=$(if ($settingMissing) { [uint32]0 } else { [uint32]$setting.isCurrentPredefined }); NativeStatuses=$statuses
        }
    } finally {
        if ($session -ne [IntPtr]::Zero) { $statuses.DestroySession = [int]$delegates.DRS_DestroySession.DynamicInvoke([object[]]@($session)) }
    }
    if ($statuses.DestroySession -ne 0) { throw 'The global ReBAR read session did not close cleanly.' }
    return $result
}

function Invoke-TaC9GpuBo7RebarRefresh {
    [CmdletBinding()]
    param([Parameter(Mandatory=$true)][string]$NpiExecutable)

    # Match the user's Enable > Apply > Disable > Apply workaround for BO7.
    # Each commit and readback has its own session; never change Base Profile.
    $null = Assert-TaC9GpuProfileMutationReady
    $initial = Read-TaC9GpuBo7ProfileState -NpiExecutable $NpiExecutable -AllowUnconfiguredRebar
    $globalBefore = Read-TaC9GpuGlobalRebarState -NpiExecutable $NpiExecutable
    $events = [Collections.Generic.List[object]]::new()
    $enableError = $null
    $disableError = $null
    $final = $null
    try {
        $enabledWrite = Set-TaC9GpuBo7RebarProfileValue -NpiExecutable $NpiExecutable -Value 1
        $events.Add([pscustomobject]@{ Step='EnableSaved'; RebarValue=1; NativeStatuses=$enabledWrite.NativeStatuses })
        $enabledRead = Read-TaC9GpuBo7ProfileState -NpiExecutable $NpiExecutable -ExpectedRebarValue 1
        $events.Add([pscustomobject]@{ Step='EnableVerified'; RebarValue=1; NativeStatuses=$enabledRead.NativeStatuses })
    } catch {
        $enableError = $_.Exception.Message
        $events.Add([pscustomobject]@{ Step='EnableFailed'; Message=$enableError })
    } finally {
        # A failed save can have an uncertain outcome. Always attempt the
        # disabled commit, even when the enable operation returned an error.
        try {
            $disabledWrite = Set-TaC9GpuBo7RebarProfileValue -NpiExecutable $NpiExecutable -Value 0
            $events.Add([pscustomobject]@{ Step='DisableSaved'; RebarValue=0; NativeStatuses=$disabledWrite.NativeStatuses })
            $final = Assert-TaC9GpuBo7ProfileApplied -NpiExecutable $NpiExecutable
            $events.Add([pscustomobject]@{ Step='DisableVerified'; RebarValue=0; NativeStatuses=$final.NativeStatuses })
        } catch {
            $disableError = $_.Exception.Message
            $events.Add([pscustomobject]@{ Step='DisableFailed'; Message=$disableError })
        }
    }
    if ($disableError) {
        $failure = [InvalidOperationException]::new('Black Ops 7 ReBAR refresh could not confirm the final Disabled setting. ' + $disableError)
        $failure.Data['NativeEvents'] = $events.ToArray()
        if ($enableError) { $failure.Data['EnableError'] = $enableError }
        throw $failure
    }
    if ($enableError) {
        $failure = [InvalidOperationException]::new('Black Ops 7 ReBAR is Disabled, but its refresh did not finish. ' + $enableError)
        $failure.Data['NativeEvents'] = $events.ToArray()
        throw $failure
    }
    $globalAfter = Read-TaC9GpuGlobalRebarState -NpiExecutable $NpiExecutable
    if ($globalAfter.RebarValue -ne $globalBefore.RebarValue -or
        $globalAfter.SettingLocation -ne $globalBefore.SettingLocation -or
        $globalAfter.IsCurrentPredefined -ne $globalBefore.IsCurrentPredefined) {
        throw 'The global ReBAR setting changed during the Black Ops 7 refresh. The Suite only wrote to the Black Ops 7 profile.'
    }
    [pscustomobject]@{
        Success=$true; Verified=$true; ProfileName=$final.ProfileName; SettingId=$final.SettingId; RebarValue=$final.RebarValue
        MappedApplications=$final.MappedApplications; RuntimeExecutableVerified=$false
        ChangedValues=@([uint32]1,[uint32]0); NativeEvents=$events.ToArray()
        GlobalUnchanged=$true; GlobalRebarBefore=$globalBefore.RebarValue; GlobalRebarAfter=$globalAfter.RebarValue
    }
}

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

# Standalone profile Apply is deliberately separate from driver-install finalizers.
# Only the bundled file is imported; no extra per-setting overrides are appended.
function Invoke-TaC9StandaloneNpiProfile {
    [CmdletBinding()]
    param()
    Assert-TaC9GpuProfileMutationReady
    if (-not (Test-Path -LiteralPath $NpiBundledProfile -PathType Leaf) -or
        -not (Test-Path -LiteralPath $NpiBundledExe -PathType Leaf)) {
        throw 'The bundled NVIDIA Profile Inspector or TaC9 profile is missing.'
    }
    $hash = (Get-FileHash -LiteralPath $NpiBundledProfile -Algorithm SHA256 -ErrorAction Stop).Hash
    $result = Invoke-TaC9NvidiaTextProfileImport -NpiExecutable $NpiBundledExe -ProfilePath $NpiBundledProfile -ProfileOnly
    if (-not $result -or $result.Success -ne $true) { throw 'NVIDIA did not confirm that the bundled profile was saved.' }
    $result | Add-Member -NotePropertyName ProfileHash -NotePropertyValue $hash -Force
    $result | Add-Member -NotePropertyName ProfileOnly -NotePropertyValue $true -Force
    return $result
}

# Premium GPU commands run before the retained WinForms message loop. The old
# guide never appears; only required third-party GPU tools may show a window.
$script:TaC9PremiumSupportArea = 'GPU'
$premiumAction = Get-TaC9PremiumAction
if (-not [string]::IsNullOrWhiteSpace($premiumAction)) {
    $exitCode = 0
    $premiumPause = $null
    $workflowLock = $null
    $script:TaC9GpuCleanSuccessAction = ''
    $script:TaC9ChooseDriverVersion = $premiumAction -eq 'auto-select'
    $script:TaC9DriverOnly61742 = $false
    $script:TaC9DriverOnlySelection = $null
    $script:TaC9RollbackDriverVersion = $null
    $script:TaC9PremiumGpuNotice = ''
    $script:TaC9InstallDisplaySnapshot = $null
    $script:TaC9InstallDisplayCaptureWarnings = @()
    $script:TaC9GpuInstallStart=$null
    $script:TaC9GpuInstallRecoveryPath=$null
    $script:TaC9GpuProfileApplyContext=$null
    try {
        $request = Read-TaC9PremiumRequest
        # The release notice may request exactly one pinned package. Never
        # reinterpret a malformed request as a normal Auto or Choose install.
        if ($request.PSObject.Properties['nvidiaUpdate']) {
            if ($premiumAction -cne 'auto-select' -or $request.nvidiaUpdate -isnot [string] -or $request.nvidiaUpdate -cne '617.42-driver-only') {
                throw 'Invalid NVIDIA driver update request. No driver or profile changes were started.'
            }
            $script:TaC9DriverOnly61742 = $true
        }
        $script:TaC9DriverPickerTheme = if ($request.PSObject.Properties['suiteTheme']) { [string]$request.suiteTheme } else { 'classic' }
        if ($premiumAction -in @('backup-create','auto-start','auto-select','gpu-restore','npi') -and $env:TAC9_GPU_AUTO_VALIDATE_PACKAGE_ONLY -ne '1') {
            $workflowRoot=Join-Path (Get-TaC9AutoDataRoot) 'Backups\GPU Recovery'
            [void](New-Item -ItemType Directory -Path $workflowRoot -Force -ErrorAction Stop)
            $workflowLock=[IO.File]::Open((Join-Path $workflowRoot 'workflow.lock'),[IO.FileMode]::OpenOrCreate,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)
        }
        if ($premiumAction -ne 'npi') { Save-TaC9AutoState (New-TaC9AutoState) }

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
            param([Alias('Message')][string]$Text, [int]$Percent = -1, [string]$Stage = 'Automatic GPU Debloat')
            $mapped = if ($Percent -ge 0) { $Percent } else { [int]$script:TaC9PremiumLastProgress }
            Write-TaC9PremiumChildProgress $mapped $Stage $Text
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
                companionWarnings = @(Get-TaC9GpuCompanionWarnings -State $State)
                profileWarnings = @(Get-TaC9GpuProfileWarnings -State $State)
                dduMode = [string]$State.DduMode
                dduCompleted = -not [string]::IsNullOrWhiteSpace([string]$State.DduCompletedUtc)
                dduVerified = [bool]$State.DduVerified
                driverInstalled = [bool]$State.DriverInstalled
                driverInstallExitCode = $State.DriverInstallExitCode
                controlPanelReady = [bool]$State.ControlPanelReady
                profileApplied = [bool]$State.ProfileApplied
                displaySettingsApplied = [bool]$State.DisplaySettingsApplied
                displaySettingsAttempted = [bool](Test-TaC9GpuDisplayStepFinished -State $State)
                displaySettingsWarnings = @(Get-TaC9GpuDisplayWarnings -State $State)
            }
        }
        function Write-TaC9GpuCompletedResult {
            param([object]$State, [string]$Message, [object]$Data)
            $warnings = @(Get-TaC9GpuCompletionWarnings -State $State)
            if ($warnings.Count) {
                $Message += ' The driver installation is complete. ' + ($warnings -join ' ')
            }
            $Data | Add-Member -NotePropertyName warning -NotePropertyValue ([bool]$warnings.Count) -Force
            $Data | Add-Member -NotePropertyName warnings -NotePropertyValue $warnings -Force
            $Data | Add-Member -NotePropertyName displayWarnings -NotePropertyValue @(Get-TaC9GpuDisplayWarnings -State $State) -Force
            $Data | Add-Member -NotePropertyName companionWarnings -NotePropertyValue @(Get-TaC9GpuCompanionWarnings -State $State) -Force
            $Data | Add-Member -NotePropertyName profileWarnings -NotePropertyValue @(Get-TaC9GpuProfileWarnings -State $State) -Force
            $Data | Add-Member -NotePropertyName displaySettingsApplied -NotePropertyValue ([bool]$State.DisplaySettingsApplied) -Force
            $Data | Add-Member -NotePropertyName displaySettingsAttempted -NotePropertyValue ([bool](Test-TaC9GpuDisplayStepFinished -State $State)) -Force
            $Data | Add-Member -NotePropertyName currentRun -NotePropertyValue $true -Force
            $Data | Add-Member -NotePropertyName audit -NotePropertyValue (Get-TaC9PremiumGpuAudit -State $State) -Force
            Write-TaC9PremiumResult $true $Message $Data 0
            if (Test-TaC9GpuCleanCompletionEligibility -Action $premiumAction -State $State -Warnings $warnings) {
                $script:TaC9GpuCleanSuccessAction = $premiumAction
            }
        }

        Write-TaC9PremiumChildProgress 4 'GPU engine ready' 'Checking the NVIDIA driver version and hardware.'
        switch ($premiumAction) {
            'backup-create' {
                Assert-TaC9GpuToolsIdle
                Write-TaC9PremiumChildProgress 10 'Saving previous driver version' 'Reading the installed NVIDIA driver version and GPU identity. The previous record stays saved until its replacement is verified.'
                $backupRoot = Join-Path (Get-TaC9AutoDataRoot) 'Backups\GPU Recovery'
                $capture = New-TaC9GpuPreviousDriverRecord -Root $backupRoot
                if (-not $capture.retentionComplete) { throw ('The new capture was verified, but the old backup could not be removed. ' + ($capture.retentionErrors -join ' ')) }
                Assert-TaC9GpuRollbackReady
                $capture | Add-Member -NotePropertyName driverRollbackReady -NotePropertyValue $true -Force
                $capture.canRestore=$true
                $capture.status='DriverRollbackReady'
                $capture.missing=@()
                $capture | Add-Member -NotePropertyName scope -NotePropertyValue 'PreviousDriverWithSuiteSettings' -Force
                Write-TaC9PremiumResult $true 'GPU backup verified. Only the latest verified backup was kept. Roll Back reinstalls its driver with the Suite settings.' $capture 0
            }
            'query-state' {
                $state = Read-TaC9AutoState
                $preflight = Get-TaC9AutoPreflight
                $rollbackStatus = Get-TaC9GpuRollbackStatus
                $recoveryError=if($rollbackStatus.status -eq 'Unavailable'){[string]$rollbackStatus.reason}else{''}
                Write-TaC9PremiumResult $true 'GPU Studio state loaded.' ([pscustomobject]@{
                    status = [string]$state.Status
                    stage = [string]$state.Stage
                    currentRun = $false
                    recoveryError = $recoveryError
                    previousDriver = [string]$rollbackStatus.previousDriver
                    rollbackStatus = [string]$rollbackStatus.status
                    rollbackReason = [string]$rollbackStatus.reason
                    canRollback = [bool]($rollbackStatus.canRestore -and (Test-TaC9GpuToolsIdle))
                    dduRunning = [bool](Test-TaC9AutoDduRunning)
                    preflightSuccess = [bool]$preflight.Success
                    problems = @($preflight.Problems | ForEach-Object { [string]$_ })
                    gpu = if ($preflight.Detection) { [string]$preflight.Detection.Name } else { '' }
                    currentDriver = [string]$rollbackStatus.currentDriver
                    selectedDriver = [string]$state.SelectedDriverVersion
                    lastError = [string]$state.LastError
                    warning = (@(Get-TaC9GpuCompletionWarnings -State $state).Count -gt 0)
                    warnings = @(Get-TaC9GpuCompletionWarnings -State $state)
                    companionWarnings = @(Get-TaC9GpuCompanionWarnings -State $state)
                    profileWarnings = @(Get-TaC9GpuProfileWarnings -State $state)
                    displayWarnings = @(Get-TaC9GpuDisplayWarnings -State $state)
                    audit = Get-TaC9PremiumGpuAudit -State $state
                    rollback = $rollbackStatus
                }) 0
            }
            { $_ -in @('auto-start','auto-select','gpu-restore') } {
                $rollingBack=$premiumAction -eq 'gpu-restore'
                # Stop before update pause, package deletion, app closure, or DDU.
                # Package-only validation remains read-only; the retained mutation
                # functions verify the current install context before changes.
                if ($rollingBack) { Initialize-TaC9PreviousDriverInstall }
                elseif ($env:TAC9_GPU_AUTO_VALIDATE_PACKAGE_ONLY -ne '1') { Initialize-TaC9GpuInstallBackup -DeferCapture }
                $preflight = Get-TaC9AutoPreflight
                if (-not $preflight.Success) { throw (($preflight.Problems | ForEach-Object { [string]$_ }) -join ' ') }
                $script:TaC9PremiumOneClick = ($env:TAC9_GPU_AUTO_VALIDATE_DDU_SELECTION_ONLY -ne '1' -and $env:TAC9_GPU_AUTO_VALIDATE_MANUAL_DDU_FLOW -ne '1')
                if ($env:TAC9_GPU_AUTO_VALIDATE_PACKAGE_ONLY -ne '1' -and $env:TAC9_GPU_AUTO_VALIDATE_MANUAL_DDU_FLOW -ne '1' -and $env:TAC9_GPU_AUTO_VALIDATE_DDU_SELECTION_ONLY -ne '1') {
                    $premiumPause = Invoke-TaC9AutoPauseUpdates
                    Write-TaC9AutoLog ('Windows Update: ' + $premiumPause.Reason)
                }
                $selectionText = if ($script:TaC9DriverOnly61742) { 'Checking whether Game Ready 617.42 WHQL is available for this GPU.' } elseif ($rollingBack) { 'Preparing your previous driver '+$script:TaC9RollbackDriverVersion+' with NVCleanstall.' } elseif ($script:TaC9ChooseDriverVersion) { 'Loading compatible Game Ready versions for your selection.' } else { 'Selecting and validating the newest compatible WHQL Game Ready package.' }
                Write-TaC9PremiumChildProgress 12 'GPU preflight passed' $selectionText
                Invoke-TaC9AutomaticNormalInstall
                $state = Read-TaC9AutoState
                if ($script:TaC9DriverOnly61742 -and ($state.SelectedDriverVersion -cne '617.42' -or -not $state.PackageReady -or -not (Test-TaC9AutoVerifiedGameReadyState $state))) {
                    throw 'The requested 617.42 Game Ready WHQL package was not verified.'
                }
                if ($env:TAC9_GPU_AUTO_VALIDATE_PACKAGE_ONLY -eq '1') {
                    Write-TaC9PremiumResult $true 'The compatible WHQL Game Ready package passed non-destructive validation.' ([pscustomobject]@{ status=[string]$state.Status; stage=[string]$state.Stage; canContinue=$false }) 0
                    break
                }
                if ($env:TAC9_GPU_AUTO_VALIDATE_MANUAL_DDU_FLOW -eq '1') {
                    Write-TaC9PremiumResult $true 'GPU package preparation passed non-destructive validation.' ([pscustomobject]@{ status=[string]$state.Status; stage=[string]$state.Stage }) 0
                    break
                }
                Write-TaC9PremiumChildProgress 50 'Starting verified DDU cleanup' 'Selecting GPU / NVIDIA and Clean and do NOT restart automatically.'
                $dduResult = Invoke-TaC9AutomaticDduCleanup
                $state = Read-TaC9AutoState
                if ($dduResult.SelectionOnly) {
                    Write-TaC9PremiumResult $true 'DDU selection automation passed without cleaning or changing the driver.' ([pscustomobject]@{ status=[string]$state.Status; stage=[string]$state.Stage; canContinue=$false }) 0
                    break
                }
                $installText = if ($script:TaC9DriverOnly61742) { 'Installing driver 617.42 and restoring NVIDIA Control Panel.' } else { 'Installing the prepared driver, validating NVIDIA Control Panel, and applying the TaC9 profile.' }
                Write-TaC9PremiumChildProgress 65 'DDU cleanup verified' $installText
                Invoke-TaC9InstallPreparedDriver
                $state = Read-TaC9AutoState
                if ($script:TaC9DriverOnly61742 -and ($state.Status -notin @('Completed','CompletedWithWarnings') -or -not $state.DduVerified -or -not $state.DriverInstalled -or -not $state.ControlPanelReady -or $state.DriverAfter -cne '32.0.16.1742' -or $state.ProfileApplied -or (Test-TaC9GpuDisplayStepFinished $state))) {
                    throw 'The 617.42 driver-only installation could not be verified. Check GPU Activity for details.'
                }
                $completedMessage=if ($script:TaC9DriverOnly61742) { 'NVIDIA driver 617.42 installed and verified. The TaC9 profile was skipped. Restart Windows normally when convenient.' } elseif ($rollingBack) { 'Your previous driver and the TaC9 profile were installed. Restart Windows normally when convenient. Your previous-driver record was kept.' } else { 'Automatic GPU Debloat completed. Restart Windows normally when convenient.' }
                Write-TaC9GpuCompletedResult -State $state -Message $completedMessage -Data ([pscustomobject]@{ status=[string]$state.Status; stage=[string]$state.Stage; driver=[string]$state.DriverAfter; rebootRequired=$true;rollback=$rollingBack;driverOnly=$script:TaC9DriverOnly61742 })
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
            'npi' {
                Initialize-TaC9GpuProfileApply
                Write-TaC9PremiumChildProgress 30 'Checking NVIDIA profile' 'Using the bundled TaC9 profile exactly as supplied.'
                Write-TaC9PremiumChildProgress 65 'Importing NVIDIA profile' 'Importing and saving the settings contained in the profile through NVIDIA Profile Inspector.'
                $npiResult = Invoke-TaC9StandaloneNpiProfile
                Write-TaC9PremiumChildProgress 95 'NVIDIA profile saved' 'NVIDIA confirmed the profile import and save.'
                Write-TaC9PremiumResult $true 'The bundled TaC9 NVIDIA profile was imported and saved. Only the settings contained in the profile were applied.' ([pscustomobject]@{
                    profile='617.42.txt';profileHash=$npiResult.ProfileHash;npiVersion=$npiResult.NpiVersion;profileOnly=$true
                    warning=$false;warnings=@();profileWarnings=@()
                }) 0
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
        if ($premiumPause) { Restore-TaC9AutoUpdatePause $premiumPause }
        Write-TaC9PremiumChildProgress 100 'GPU operation complete' 'The premium GPU workspace received the verified engine result.'
    } catch {
        $exitCode = 12
        $failure = $_
        $lastProgress = [Math]::Min(99, [int]$script:TaC9PremiumLastProgress)
        Write-TaC9PremiumChildProgress $lastProgress 'GPU operation stopped' $failure.Exception.Message
        $diagnostic = [pscustomobject]@{
            action = $premiumAction
            errorId = [string]$failure.FullyQualifiedErrorId
            scriptLine = [int]$failure.InvocationInfo.ScriptLineNumber
            stack = [string]$failure.ScriptStackTrace
            progress = $lastProgress
        }
        $backgroundException = $failure.Exception
        for ($depth = 0; $backgroundException -and $depth -lt 8; $depth++) {
            $backgroundDetails = [string]$backgroundException.Data['TaC9GpuBackgroundUiDiagnostics']
            if ($backgroundDetails) {
                $diagnostic | Add-Member -NotePropertyName backgroundUi -NotePropertyValue $backgroundDetails -Force
                break
            }
            $backgroundException = $backgroundException.InnerException
        }
        try {
            $diagnosticPath = Join-Path (Get-TaC9PremiumSupportLogRoot) 'GPU Last Error.json'
            $diagnostic | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath $diagnosticPath -Encoding UTF8 -Force
        } catch {}
        Write-TaC9PremiumResult $false $failure.Exception.Message $diagnostic $exitCode
    } finally {
        try { if ($premiumPause) { Restore-TaC9AutoUpdatePause $premiumPause } }
        catch {
            $exitCode = 12
            $message = 'Windows Update recovery needs attention: ' + $_.Exception.Message + ' The recovery record has been kept.'
            Write-TaC9PremiumChildProgress ([Math]::Min(99, [int]$script:TaC9PremiumLastProgress)) 'Update recovery incomplete' $message
            Write-TaC9PremiumResult $false $message $null $exitCode
        } finally {
            # A result can be published before update-pause restoration fails.
            # Retire diagnostics only after the final restoration has succeeded,
            # under the same workflow lock that protects the verified mutation.
            if ($exitCode -eq 0 -and $workflowLock -and $script:TaC9GpuCleanSuccessAction -eq $premiumAction -and
                $env:TAC9_GPU_AUTO_VALIDATE_PACKAGE_ONLY -ne '1' -and $env:TAC9_GPU_AUTO_VALIDATE_MANUAL_DDU_FLOW -ne '1' -and
                $env:TAC9_GPU_AUTO_VALIDATE_DDU_SELECTION_ONLY -ne '1') {
                try {
                    $logCleanup = Complete-TaC9GpuSuccessLogCleanup -Action $premiumAction -AutoRoot (Get-TaC9AutoDataRoot) -SupportRoot (Get-TaC9PremiumSupportLogRoot)
                    if ($logCleanup.Error) { Write-TaC9AutoLog ('Diagnostic log cleanup deferred: ' + $logCleanup.Error) }
                } catch { Write-TaC9AutoLog ('Diagnostic log cleanup deferred: ' + $_.Exception.Message) }
            }
            $script:TaC9GpuCleanSuccessAction = ''
            $script:TaC9InstallDisplaySnapshot = $null
            $script:TaC9InstallDisplayCaptureWarnings = @()
            $script:TaC9GpuInstallStart=$null
            $script:TaC9GpuInstallRecoveryPath=$null
            $script:TaC9GpuProfileApplyContext=$null
            $script:TaC9DriverOnly61742=$false
            $script:TaC9DriverOnlySelection=$null
            if ($workflowLock) { $workflowLock.Dispose() }
        }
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




