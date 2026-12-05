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
if (-not (Test-TaC9StableLauncherAuthorization -AppId 'islc' -TicketPath $taC9GuardTicket)) {
    if ([string]::IsNullOrWhiteSpace((Get-TaC9GuardArgument -Values @($args) -Name 'premium-action'))) {
        try {
            Add-Type -AssemblyName System.Windows.Forms -ErrorAction SilentlyContinue
            [System.Windows.Forms.MessageBox]::Show(
                "Open TaC9 ISLC Setup from the official protected TaC9 suite.",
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

function Get-PrimaryWorkArea {
    try {
        return [System.Windows.Forms.Screen]::PrimaryScreen.WorkingArea
    } catch {
        return [System.Drawing.Rectangle]::new(0,0,1920,1040)
    }
}

function Set-AppToLeftHalf {
    # Open the TaC9 ISLC app snapped to the LEFT side like the guide/reference picture.
    try {
        if ($form -ne $null -and -not $form.IsDisposed) {
            $wa = Get-PrimaryWorkArea
            $w = [int]([Math]::Floor($wa.Width * 0.50))
            if ($w -lt 640) { $w = [Math]::Min([int]$wa.Width, 640) }
            $h = [int]$wa.Height
            $form.WindowState = [System.Windows.Forms.FormWindowState]::Normal
            $form.StartPosition = [System.Windows.Forms.FormStartPosition]::Manual
            $form.Bounds = New-Object System.Drawing.Rectangle([int]$wa.Left, [int]$wa.Top, $w, $h)
            $form.TopMost = $false
        }
    } catch {}
}


function Add-TaC9TopTitleImage {
    param([System.Windows.Forms.Form]$Form,[int]$HeaderHeight=245)
    # V7: old separate title/header PictureBox removed. The new title is part of the fullscreen background.
    return $null
}



# TaC-_-9s ISLC Setup GUI App
# Run with RUN_ISLC_APP.bat

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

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

$ScriptRoot = [AppDomain]::CurrentDomain.BaseDirectory.TrimEnd('\')
if ([string]::IsNullOrWhiteSpace($ScriptRoot)) { $ScriptRoot = (Get-Location).Path }

$Desktop = [Environment]::GetFolderPath("Desktop")
$TaC9DesktopRoot = Join-Path $Desktop "TaC-_-9s Opti Folder"
$BackgroundPath = Join-Path $ScriptRoot "assets\Correct_TaC9_Background.png"
$ImagesFolder = Join-Path $ScriptRoot "images"
$HtmlGuide = Join-Path $ScriptRoot "OPEN_THIS_ISLC_SETUP_GUIDE_IMAGES_EMBEDDED.html"

$ISLCInstaller = Join-Path $ScriptRoot "Included Files\01_ISLC\ISLC v1.0.4.7.exe"
$ISLCBundledPreExtractedSource = Join-Path $ScriptRoot "Included Files\01_ISLC\ISLC_PreExtracted"
$ISLCUpdatedSource = Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'TaC9\Tools\islc\Current'
$ISLCUpdatedExe = Join-Path $ISLCUpdatedSource 'Intelligent standby list cleaner ISLC.exe'
$ISLCPreExtractedSource = if (Test-Path -LiteralPath $ISLCUpdatedExe -PathType Leaf) {
    try {
        $updatedVersion = [Diagnostics.FileVersionInfo]::GetVersionInfo($ISLCUpdatedExe).ProductVersion
        if (-not [string]::IsNullOrWhiteSpace([string]$updatedVersion)) { $ISLCUpdatedSource } else { $ISLCBundledPreExtractedSource }
    } catch { $ISLCBundledPreExtractedSource }
} else { $ISLCBundledPreExtractedSource }
$ISLCDesktopFolder = Join-Path $TaC9DesktopRoot "ISLC"

$script:StepImages = @()
$script:StepDescriptions = @()
$script:StepImageIndex = 0
$script:CurrentImageObject = $null
$script:ISLCPresetOverride = $null


$ISLCFixLog = Join-Path $ScriptRoot "TaC9_ISLC_Step1_Fix_Log.txt"
function Write-TaC9ISLCFixLog {
    param([string]$Text)
    try {
        ("{0}  {1}" -f (Get-Date -Format "yyyy-MM-dd HH:mm:ss"), $Text) | Add-Content -LiteralPath $ISLCFixLog -Encoding UTF8
    } catch {}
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

function Show-TopMostYesNo {
    param(
        [string]$Title,
        [string]$Message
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
            [System.Windows.Forms.MessageBoxButtons]::YesNo,
            [System.Windows.Forms.MessageBoxIcon]::Question
        )
    } finally {
        try { $owner.Close() } catch {}
        try { $owner.Dispose() } catch {}
    }
}

function Show-Info($title, $msg) {
    [void](Show-TopMostMessageBox -Title $title -Message $msg -Icon ([System.Windows.Forms.MessageBoxIcon]::Information))
}

function Show-Warn($title, $msg) {
    [void](Show-TopMostMessageBox -Title $title -Message $msg -Icon ([System.Windows.Forms.MessageBoxIcon]::Warning))
}


# V41: external-app topmost helper. Any app opened by the ISLC guide is promoted above the guide until it is closed.
try {
Add-Type @"
using System;
using System.Runtime.InteropServices;
using System.Text;
public class TaC9ExternalTopTools {
    public delegate bool EnumWindowsProc(IntPtr hWnd, IntPtr lParam);
    [DllImport("user32.dll")]
    public static extern bool EnumWindows(EnumWindowsProc callback, IntPtr lParam);
    [DllImport("user32.dll")]
    public static extern uint GetWindowThreadProcessId(IntPtr hWnd, out uint processId);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    public static extern int GetWindowText(IntPtr hWnd, StringBuilder text, int maximumCount);
    [DllImport("user32.dll")]
    public static extern bool SetWindowPos(IntPtr hWnd, IntPtr hWndInsertAfter, int X, int Y, int cx, int cy, UInt32 uFlags);
    [DllImport("user32.dll")]
    public static extern bool SetForegroundWindow(IntPtr hWnd);
    [DllImport("user32.dll")]
    public static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);
    [DllImport("user32.dll")]
    public static extern bool IsWindowVisible(IntPtr hWnd);
    [DllImport("user32.dll")]
    public static extern bool IsIconic(IntPtr hWnd);
    public static readonly IntPtr HWND_TOPMOST = new IntPtr(-1);
    public const UInt32 SWP_NOSIZE = 0x0001;
    public const UInt32 SWP_NOMOVE = 0x0002;
    public const UInt32 SWP_SHOWWINDOW = 0x0040;

    public static IntPtr FindWindowForProcess(int processId, string titleFragment) {
        IntPtr result = IntPtr.Zero;
        IntPtr fallback = IntPtr.Zero;
        EnumWindows(delegate(IntPtr hWnd, IntPtr lParam) {
            uint windowProcessId;
            GetWindowThreadProcessId(hWnd, out windowProcessId);
            if ((int)windowProcessId != processId) { return true; }
            StringBuilder title = new StringBuilder(512);
            GetWindowText(hWnd, title, title.Capacity);
            string windowTitle = title.ToString();
            if (String.Equals(windowTitle, titleFragment, StringComparison.OrdinalIgnoreCase)) {
                result = hWnd;
                return false;
            }
            if (fallback == IntPtr.Zero &&
                windowTitle.IndexOf(titleFragment, StringComparison.OrdinalIgnoreCase) >= 0 &&
                !windowTitle.StartsWith("GDI+ Window", StringComparison.OrdinalIgnoreCase)) {
                fallback = hWnd;
            }
            return true;
        }, IntPtr.Zero);
        return result != IntPtr.Zero ? result : fallback;
    }
}
"@ -ErrorAction SilentlyContinue
} catch {}
function Get-TaC9ExternalProcessWindowHandle {
    param($ProcessObj)
    if ($ProcessObj -eq $null) { return [IntPtr]::Zero }
    try {
        $processId = [int]$ProcessObj.Id
        if ($processId -gt 0) {
            $preferred = [TaC9ExternalTopTools]::FindWindowForProcess($processId, 'Intelligent Standby List Cleaner')
            if ($preferred -ne [IntPtr]::Zero) { return $preferred }
        }
    } catch {}
    try {
        $ProcessObj.Refresh()
        $h = [IntPtr]$ProcessObj.MainWindowHandle
        if ($h -ne [IntPtr]::Zero) { return $h }
    } catch {}
    return [IntPtr]::Zero
}
function Show-TaC9ExternalProcessWindow {
    param($ProcessObj)
    $h = Get-TaC9ExternalProcessWindowHandle -ProcessObj $ProcessObj
    if ($h -eq [IntPtr]::Zero) { return $false }
    try {
        [void][TaC9ExternalTopTools]::ShowWindow($h, 9)
        [void][TaC9ExternalTopTools]::SetWindowPos($h, [TaC9ExternalTopTools]::HWND_TOPMOST, 0, 0, 0, 0, ([TaC9ExternalTopTools]::SWP_NOMOVE -bor [TaC9ExternalTopTools]::SWP_NOSIZE -bor [TaC9ExternalTopTools]::SWP_SHOWWINDOW))
        [void][TaC9ExternalTopTools]::SetForegroundWindow($h)
        Start-Sleep -Milliseconds 120
        return ([TaC9ExternalTopTools]::IsWindowVisible($h) -and -not [TaC9ExternalTopTools]::IsIconic($h))
    } catch {
        return $false
    }
}
function Set-TaC9ExternalWindowTopMost {
    param($ProcessObj, [string[]]$FallbackNames = @(), [int]$TimeoutSeconds = 8)
    $end = (Get-Date).AddSeconds($TimeoutSeconds)
    while ((Get-Date) -lt $end) {
        try {
            if ($ProcessObj -ne $null) {
                if (Show-TaC9ExternalProcessWindow -ProcessObj $ProcessObj) { return $true }
            }
            foreach ($n in $FallbackNames) {
                $fallbackProcesses = @(Get-Process -Name $n -ErrorAction SilentlyContinue | Sort-Object StartTime -Descending)
                foreach ($p in $fallbackProcesses) {
                    if (Show-TaC9ExternalProcessWindow -ProcessObj $p) { return $true }
                }
            }
        } catch {}
        Start-Sleep -Milliseconds 250
    }
    return $false
}
function Start-TaC9ExternalTopMost {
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
    try { [void](Set-TaC9ExternalWindowTopMost -ProcessObj $p -FallbackNames $FallbackNames -TimeoutSeconds 8) } catch {}
    return $p
}

function Open-Safe($path, [bool]$admin=$false) {
    if (-not (Test-Path $path)) {
        Show-Warn "Missing File" "Could not find:`n$path"
        return
    }
    if ($admin) {
        Start-TaC9ExternalTopMost -FilePath $path -Admin -FallbackNames @("ApplicationFrameHost","explorer","ISLC","Intelligent standby list cleaner") | Out-Null
    } else {
        Start-TaC9ExternalTopMost -FilePath $path -FallbackNames @("ApplicationFrameHost","explorer","ISLC","Intelligent standby list cleaner") | Out-Null
    }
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

function Set-StepView {
    param(
        [string]$Title,
        [string[]]$Images,
        [string[]]$Descriptions
    )

    $stepTitle.Text = $Title

    $script:StepImages = @()
    foreach ($img in $Images) {
        $p = Join-Path $ImagesFolder $img
        if (Test-Path $p) { $script:StepImages += $p }
    }

    $script:StepDescriptions = @()
    foreach ($d in $Descriptions) { $script:StepDescriptions += $d }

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
$script:ISLCPresetOverride = $null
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
    if ($descIndex -ge $script:StepDescriptions.Count) { $descIndex = $script:StepDescriptions.Count - 1 }
    if ($descIndex -lt 0) { $descIndex = 0 }

    $status.Text = "DESCRIPTION FOR THIS IMAGE:`r`n`r`n" + $script:StepDescriptions[$descIndex]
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

function Get-RecommendedISLCValues {
    $totalBytes = 0
    try {
        $totalBytes = (Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory
    } catch {}

    $totalGB = [math]::Round($totalBytes / 1GB)

    if ($totalGB -le 20) {
        return [PSCustomObject]@{ RamGB = $totalGB; ListSize = "14000"; FreeMemory = "1024"; Timer = "0.5000"; Polling = "1000" }
    } elseif ($totalGB -le 48) {
        return [PSCustomObject]@{ RamGB = $totalGB; ListSize = "18000"; FreeMemory = "15000"; Timer = "0.5000"; Polling = "1000" }
    } else {
        return [PSCustomObject]@{ RamGB = $totalGB; ListSize = "32768"; FreeMemory = "30000"; Timer = "0.5000"; Polling = "1000" }
    }
}

function Find-ISLCExe {
    $roots = @(
        $ISLCDesktopFolder,
        $ISLCPreExtractedSource,
        (Join-Path $ScriptRoot "Included Files\01_ISLC"),
        $ScriptRoot
    )

    $namePatterns = @(
        "*Intelligent standby list cleaner ISLC*.exe",
        "*Intelligent*standby*list*cleaner*.exe",
        "*ISLC*.exe"
    )

    # Prefer the real pre-extracted app, not the old self-extractor.
    foreach ($rootItem in $roots) {
        try {
            $rootPath = [string]$rootItem
            if ([string]::IsNullOrWhiteSpace($rootPath)) { continue }
            if (-not (Test-Path -LiteralPath $rootPath -ErrorAction SilentlyContinue)) { continue }

            foreach ($pattern in $namePatterns) {
                $match = Get-ChildItem -LiteralPath $rootPath -Recurse -File -Filter $pattern -ErrorAction SilentlyContinue |
                    Where-Object { $_.Name -notlike "ISLC v*.exe" } |
                    Sort-Object Length -Descending |
                    Select-Object -First 1

                if ($match) { return $match.FullName }
            }
        } catch {
            try { Write-TaC9ISLCFixLog "Find-ISLCExe skipped root: $rootItem | $($_.Exception.Message)" } catch {}
        }
    }

    # Fallback only if there is no extracted child exe.
    $desktopCopy = Join-Path $ISLCDesktopFolder "ISLC v1.0.4.7.exe"
    if (Test-Path -LiteralPath $desktopCopy -ErrorAction SilentlyContinue) {
        return $desktopCopy
    }

    return $null
}




function Add-TaC9WindowClickType {
    try {
        Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
using System.Text;

public class TaC9Win32Click {
    [DllImport("user32.dll", SetLastError=true, CharSet=CharSet.Auto)]
    public static extern IntPtr FindWindow(string lpClassName, string lpWindowName);

    [DllImport("user32.dll", SetLastError=true, CharSet=CharSet.Auto)]
    public static extern IntPtr FindWindowEx(IntPtr hwndParent, IntPtr hwndChildAfter, string lpszClass, string lpszWindow);

    [DllImport("user32.dll", SetLastError=true)]
    public static extern bool SetForegroundWindow(IntPtr hWnd);

    [DllImport("user32.dll", SetLastError=true)]
    public static extern IntPtr SendMessage(IntPtr hWnd, UInt32 Msg, IntPtr wParam, IntPtr lParam);
}
"@ -ErrorAction SilentlyContinue
    } catch {}
}

function Invoke-TaC9Click7ZipExtract {
    Add-TaC9WindowClickType
    $BM_CLICK = 0x00F5

    try {
        $hWnd = [TaC9Win32Click]::FindWindow("#32770", "7-Zip self-extracting archive")
        if ($hWnd -eq [IntPtr]::Zero) {
            return $false
        }

        [TaC9Win32Click]::SetForegroundWindow($hWnd) | Out-Null
        Start-Sleep -Milliseconds 150

        $button = [TaC9Win32Click]::FindWindowEx($hWnd, [IntPtr]::Zero, "Button", "Extract")
        if ($button -ne [IntPtr]::Zero) {
            [TaC9Win32Click]::SendMessage($button, $BM_CLICK, [IntPtr]::Zero, [IntPtr]::Zero) | Out-Null
            Write-TaC9ISLCFixLog "Clicked 7-Zip Extract button through Win32 BM_CLICK."
            return $true
        }

        # Fallback: keyboard route. Alt+E often triggers Extract; Tab+Enter covers focused text box cases.
        try {
            Add-Type -AssemblyName System.Windows.Forms -ErrorAction SilentlyContinue
            [System.Windows.Forms.SendKeys]::SendWait("%e")
            Start-Sleep -Milliseconds 150
            [System.Windows.Forms.SendKeys]::SendWait("{TAB}{TAB}{ENTER}")
            Write-TaC9ISLCFixLog "Sent fallback keys to 7-Zip extract dialog."
            return $true
        } catch {}
    } catch {
        Write-TaC9ISLCFixLog "7-Zip click helper failed: $($_.Exception.Message)"
    }

    return $false
}


function Invoke-TaC9SfxAutoExtract {
    param(
        [string]$SfxPath,
        [string]$Destination
    )

    Write-TaC9ISLCFixLog "Starting SFX auto-extract with Win32 button click. Sfx=$SfxPath Destination=$Destination"

    try {
        Add-Type -AssemblyName Microsoft.VisualBasic -ErrorAction SilentlyContinue
        Add-Type -AssemblyName System.Windows.Forms -ErrorAction SilentlyContinue
    } catch {}

    # Use the GUI SFX directly because this ISLC build still opens the 7-Zip prompt
    # even when -y/-o arguments are passed. We auto-click Extract instead.
    try {
        $proc = Start-Process -FilePath $SfxPath -WorkingDirectory $Destination -PassThru -ErrorAction Stop
    } catch {
        Write-TaC9ISLCFixLog "SFX launch failed: $($_.Exception.Message)"
        return $false
    }

    $sw = [Diagnostics.Stopwatch]::StartNew()
    $clicked = $false

    while ($sw.Elapsed.TotalSeconds -lt 30) {
        Start-Sleep -Milliseconds 400

        # Click Extract if prompt exists.
        if (Invoke-TaC9Click7ZipExtract) {
            $clicked = $true
            Start-Sleep -Milliseconds 900
        }

        # If a real extracted EXE appears, success.
        $found = Get-ChildItem -LiteralPath $Destination -Recurse -File -Filter "*ISLC*.exe" -ErrorAction SilentlyContinue |
            Where-Object { $_.Name -notlike "ISLC v*.exe" } |
            Sort-Object Length -Descending |
            Select-Object -First 1

        if ($found) {
            Write-TaC9ISLCFixLog "SFX extraction produced extracted ISLC exe: $($found.FullName)"
            try { if (-not $proc.HasExited) { $proc.CloseMainWindow() | Out-Null } } catch {}
            return $true
        }

        # If the SFX closed and no child exe exists, stop waiting.
        try {
            if ($proc.HasExited -and $clicked) { break }
        } catch {}
    }

    # Final check.
    $foundAfter = Get-ChildItem -LiteralPath $Destination -Recurse -File -Filter "*ISLC*.exe" -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -notlike "ISLC v*.exe" } |
        Sort-Object Length -Descending |
        Select-Object -First 1

    if ($foundAfter) {
        Write-TaC9ISLCFixLog "SFX extraction produced extracted ISLC exe after final check: $($foundAfter.FullName)"
        return $true
    }

    # Kill stuck extractor dialog so user is not left with the prompt.
    try {
        if (-not $proc.HasExited) {
            Write-TaC9ISLCFixLog "SFX still open after auto-click wait; closing/killing it."
            try { $proc.CloseMainWindow() | Out-Null } catch {}
            Start-Sleep -Milliseconds 700
            if (-not $proc.HasExited) { Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue }
        }
    } catch {}

    Write-TaC9ISLCFixLog "SFX auto-extract did not create extracted child exe."
    return $false
}


function Remove-OldISLCFromPC {
    # V60 launch-only ISLC cleanup:
    # The old version did a recursive scan through USERPROFILE / PUBLIC / ProgramData / TEMP.
    # On user PCs that can make the ISLC app look frozen the first time it runs.
    # This version only cleans targeted ISLC paths when an ISLC launch action is running.
    Write-TaC9ISLCFixLog "Quick ISLC cleanup started from ISLC launch action. Recursive full-profile scan disabled for faster first launch."

    $deleted = New-Object System.Collections.Generic.List[string]
    $skipped = New-Object System.Collections.Generic.List[string]

    # Never delete the app bundle's own included/source files.
    $BundleRootForCleanup = Split-Path -Parent (Split-Path -Parent $ScriptRoot)

    $excludeRoots = @(
        (Resolve-Path -LiteralPath $ScriptRoot -ErrorAction SilentlyContinue).Path,
        (Resolve-Path -LiteralPath (Split-Path -Parent $ScriptRoot) -ErrorAction SilentlyContinue).Path,
        (Resolve-Path -LiteralPath $BundleRootForCleanup -ErrorAction SilentlyContinue).Path
    ) | Where-Object { -not [string]::IsNullOrWhiteSpace($_) }

    function Test-IsExcludedPath {
        param([string]$Path)
        foreach ($ex in $excludeRoots) {
            if (-not [string]::IsNullOrWhiteSpace($ex) -and $Path.StartsWith($ex, [System.StringComparison]::OrdinalIgnoreCase)) {
                return $true
            }
        }
        return $false
    }

    function Test-TaC9ISLCNameSpecific {
        param(
            [string]$Name,
            [string]$FullName
        )

        if ([string]::IsNullOrWhiteSpace($Name)) { return $false }

        return (
            ($Name -match '^ISLC( v[0-9.]+)?(\.exe)?$') -or
            ($Name -match '^ISLC v[0-9.]+') -or
            ($Name -like '*Intelligent standby list cleaner*') -or
            ($Name -like '*Wagnard*ISLC*') -or
            ($FullName -like '*\Intelligent standby list cleaner ISLC*') -or
            ($FullName -match '\\ISLC v[0-9.]+(\\|$|\.exe$)')
        )
    }

    function Remove-TaC9ISLCPathQuick {
        param([string]$Path)
        try {
            if ([string]::IsNullOrWhiteSpace($Path)) { return }
            if (-not (Test-Path -LiteralPath $Path -ErrorAction SilentlyContinue)) { return }
            $full = (Resolve-Path -LiteralPath $Path -ErrorAction SilentlyContinue).Path
            if ([string]::IsNullOrWhiteSpace($full)) { $full = $Path }

            if (Test-IsExcludedPath $full) {
                $skipped.Add("SKIP included/source: $full") | Out-Null
                return
            }

            $leaf = Split-Path -Leaf $full
            $isSafeName = Test-TaC9ISLCNameSpecific -Name $leaf -FullName $full

            if (-not $isSafeName) {
                $skipped.Add("SKIP name not specific enough: $full") | Out-Null
                return
            }

            try {
                Get-Process -ErrorAction SilentlyContinue | Where-Object {
                    $_.Path -and $_.Path.StartsWith($full, [System.StringComparison]::OrdinalIgnoreCase)
                } | Stop-Process -Force -ErrorAction SilentlyContinue
            } catch {}

            Remove-Item -LiteralPath $full -Recurse -Force -ErrorAction SilentlyContinue

            if (-not (Test-Path -LiteralPath $full -ErrorAction SilentlyContinue)) {
                $deleted.Add($full) | Out-Null
                Write-TaC9ISLCFixLog "Quick cleanup deleted old ISLC path: $full"
            } else {
                $skipped.Add("COULD NOT DELETE: $full") | Out-Null
                Write-TaC9ISLCFixLog "Quick cleanup could not delete old ISLC path: $full"
            }
        } catch {
            try { Write-TaC9ISLCFixLog "Quick cleanup error for $Path | $($_.Exception.Message)" } catch {}
        }
    }

    $DownloadsPathForCleanup = Join-Path ([Environment]::GetFolderPath("UserProfile")) "Downloads"

    $known = @(
        (Join-Path ([Environment]::GetFolderPath("Desktop")) "ISLC v1.0.4.7"),
        (Join-Path ([Environment]::GetFolderPath("Desktop")) "ISLC v1.0.4.5"),
        (Join-Path ([Environment]::GetFolderPath("Desktop")) "ISLC"),
        (Join-Path ([Environment]::GetFolderPath("Desktop")) "Intelligent standby list cleaner ISLC"),
        (Join-Path $DownloadsPathForCleanup "ISLC v1.0.4.7"),
        (Join-Path $DownloadsPathForCleanup "ISLC v1.0.4.7.exe"),
        (Join-Path $DownloadsPathForCleanup "ISLC v1.0.4.5"),
        (Join-Path $DownloadsPathForCleanup "ISLC v1.0.4.5.exe"),
        (Join-Path $DownloadsPathForCleanup "ISLC"),
        (Join-Path $env:ProgramData "TaC9\ISLC v1.0.4.7"),
        (Join-Path $env:ProgramData "TaC9\ISLC v1.0.4.5"),
        (Join-Path $env:TEMP "ISLC v1.0.4.7"),
        (Join-Path $env:TEMP "ISLC v1.0.4.5")
    )

    foreach ($p in $known) {
        Remove-TaC9ISLCPathQuick -Path $p
    }

    $topLevelCleanupRoots = @(
        ([Environment]::GetFolderPath("Desktop")),
        $DownloadsPathForCleanup,
        $env:TEMP,
        (Join-Path $env:LOCALAPPDATA "Temp"),
        (Join-Path $env:LOCALAPPDATA "Wagnardsoft"),
        (Join-Path $env:APPDATA "Wagnardsoft"),
        (Join-Path $env:ProgramData "Wagnardsoft"),
        (Join-Path $env:ProgramData "TaC9")
    ) | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | Select-Object -Unique

    foreach ($root in $topLevelCleanupRoots) {
        try {
            if (-not (Test-Path -LiteralPath $root -ErrorAction SilentlyContinue)) { continue }
            if (Test-IsExcludedPath ((Resolve-Path -LiteralPath $root -ErrorAction SilentlyContinue).Path)) { continue }

            Get-ChildItem -LiteralPath $root -Force -ErrorAction SilentlyContinue |
                Where-Object { Test-TaC9ISLCNameSpecific -Name $_.Name -FullName $_.FullName } |
                ForEach-Object { Remove-TaC9ISLCPathQuick -Path $_.FullName }
        } catch {
            try { Write-TaC9ISLCFixLog "Quick cleanup top-level scan skipped $root | $($_.Exception.Message)" } catch {}
        }
    }
    # Search common user locations to a bounded depth for old ISLC folders and installers.
    # This catches nested Downloads/Documents copies without recursively scanning an entire drive.
    $boundedRoots = @(
        [pscustomobject]@{ Path = ([Environment]::GetFolderPath('Desktop')); MaxDepth = 3 },
        [pscustomobject]@{ Path = $DownloadsPathForCleanup; MaxDepth = 3 },
        [pscustomobject]@{ Path = ([Environment]::GetFolderPath('MyDocuments')); MaxDepth = 3 },
        [pscustomobject]@{ Path = ([Environment]::GetFolderPath('UserProfile')); MaxDepth = 1 },
        [pscustomobject]@{ Path = (Join-Path $env:PUBLIC 'Desktop'); MaxDepth = 2 },
        [pscustomobject]@{ Path = (Join-Path $env:PUBLIC 'Documents'); MaxDepth = 2 }
    )

    $seenCleanupRoots = New-Object 'Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    foreach ($spec in $boundedRoots) {
        $root = [string]$spec.Path
        if ([string]::IsNullOrWhiteSpace($root) -or -not (Test-Path -LiteralPath $root -PathType Container)) { continue }
        try { $root = [IO.Path]::GetFullPath($root).TrimEnd('\') } catch { continue }
        if (Test-IsExcludedPath $root) { continue }
        if (-not $seenCleanupRoots.Add($root)) { continue }

        $queue = New-Object 'Collections.Generic.Queue[object]'
        $queue.Enqueue([pscustomobject]@{ Path = $root; Depth = 0 })
        while ($queue.Count -gt 0) {
            $current = $queue.Dequeue()
            Get-ChildItem -LiteralPath $current.Path -Force -ErrorAction SilentlyContinue | ForEach-Object {
                if (Test-IsExcludedPath ([string]$_.FullName)) { return }
                if (Test-TaC9ISLCNameSpecific -Name ([string]$_.Name) -FullName ([string]$_.FullName)) {
                    Remove-TaC9ISLCPathQuick -Path $_.FullName
                    return
                }
                if ($_.PSIsContainer -and [int]$current.Depth -lt [int]$spec.MaxDepth) {
                    $queue.Enqueue([pscustomobject]@{ Path = $_.FullName; Depth = ([int]$current.Depth + 1) })
                }
            }
        }
    }
    # Only check the root of each drive, never recurse the whole drive.
    try {
        Get-PSDrive -PSProvider FileSystem | ForEach-Object {
            $driveRoot = $_.Root
            if (-not (Test-Path -LiteralPath $driveRoot -ErrorAction SilentlyContinue)) { return }

            Get-ChildItem -LiteralPath $driveRoot -Force -ErrorAction SilentlyContinue |
                Where-Object { $_.PSIsContainer -and (Test-TaC9ISLCNameSpecific -Name $_.Name -FullName $_.FullName) } |
                ForEach-Object { Remove-TaC9ISLCPathQuick -Path $_.FullName }
        }
    } catch {}

    Write-TaC9ISLCFixLog "Quick ISLC cleanup complete. DeletedCount=$($deleted.Count) SkippedCount=$($skipped.Count)"
}

function Copy-PreExtractedISLCToDesktop {
    Write-TaC9ISLCFixLog "Fresh pre-extracted ISLC copy requested. Source=$ISLCPreExtractedSource Destination=$ISLCDesktopFolder"

    # Keep the user's ISLC configuration while replacing the program files.
    $preservedIslcSettings = @{}
    try {
        if (Test-Path -LiteralPath $ISLCDesktopFolder -PathType Container) {
            Get-ChildItem -LiteralPath $ISLCDesktopFolder -File -ErrorAction SilentlyContinue |
                Where-Object { $_.Name -ieq 'config.json' -or $_.Extension -in @('.ini','.cfg','.xml') } |
                ForEach-Object { $preservedIslcSettings[$_.Name] = [IO.File]::ReadAllBytes($_.FullName) }
        }
    } catch {}

    # A fresh launch always replaces any running or stale ISLC copy.
    $stopped = Stop-TaC9ISLCInstances
    Write-TaC9ISLCFixLog "Stopped old ISLC instances before replacement. Closed=$($stopped.Closed) Killed=$($stopped.Killed)"
    [void](Remove-TaC9ISLCDuplicateStartup)
    Remove-OldISLCFromPC
    try {
        if (Test-Path -LiteralPath $ISLCDesktopFolder -ErrorAction SilentlyContinue) {
            Write-TaC9ISLCFixLog "Deleting old Desktop ISLC folder: $ISLCDesktopFolder"
            Remove-Item -LiteralPath $ISLCDesktopFolder -Recurse -Force -ErrorAction SilentlyContinue
            Start-Sleep -Milliseconds 500
        }
    } catch {
        Write-TaC9ISLCFixLog "Could not delete old Desktop ISLC folder: $($_.Exception.Message)"
    }

    try {
        New-Item -ItemType Directory -Path $ISLCDesktopFolder -Force | Out-Null
    } catch {
        Show-Warn "ISLC Folder Error" "Could not create Desktop ISLC folder:`n$ISLCDesktopFolder`n`n$($_.Exception.Message)"
        return $false
    }

    if (-not (Test-Path -LiteralPath $ISLCPreExtractedSource -ErrorAction SilentlyContinue)) {
        Show-Warn "ISLC Missing" "Could not find pre-extracted ISLC source folder:`n$ISLCPreExtractedSource"
        return $false
    }

    try {
        Get-ChildItem -LiteralPath $ISLCPreExtractedSource -Force -ErrorAction Stop | ForEach-Object {
            $dest = Join-Path $ISLCDesktopFolder $_.Name
            if ($_.PSIsContainer) {
                Copy-Item -LiteralPath $_.FullName -Destination $dest -Recurse -Force
            } else {
                Copy-Item -LiteralPath $_.FullName -Destination $dest -Force
            }
        }

        Get-ChildItem -LiteralPath $ISLCDesktopFolder -Recurse -File -ErrorAction SilentlyContinue | ForEach-Object {
            try { Unblock-File -Path $_.FullName -ErrorAction SilentlyContinue } catch {}
        }

        foreach ($entry in $preservedIslcSettings.GetEnumerator()) {
            try { [IO.File]::WriteAllBytes((Join-Path $ISLCDesktopFolder ([string]$entry.Key)), [byte[]]$entry.Value) } catch {}
        }
        Write-TaC9ISLCFixLog "Copied ISLC 1.0.4.7 to Desktop and restored $($preservedIslcSettings.Count) user setting file(s)."
        return $true
    } catch {
        Show-Warn "ISLC Copy Failed" "Could not copy pre-extracted ISLC to Desktop:`n$ISLCDesktopFolder`n`n$($_.Exception.Message)"
        return $false
    }
}

function Extract-ISLCToDesktopFolder {
    # V35: no extraction needed anymore. This function now copies the already-extracted folder.
    return (Copy-PreExtractedISLCToDesktop)
}

function Get-FreshISLCExeForLaunch {
    param([string]$Reason = "Open ISLC")

    Write-TaC9ISLCFixLog "$Reason requested a launch-ready fresh ISLC Desktop copy."
    $ok = Copy-PreExtractedISLCToDesktop
    if (-not $ok) { return $null }

    Start-Sleep -Milliseconds 600

    $desktopExe = Get-ChildItem -LiteralPath $ISLCDesktopFolder -Recurse -File -Filter "*ISLC*.exe" -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -notlike "ISLC v*.exe" } |
        Sort-Object LastWriteTime -Descending |
        Select-Object -First 1

    if ($desktopExe) { return $desktopExe.FullName }

    return (Find-ISLCExe)
}


function Test-TaC9RealISLCProcess {
    param($Process)

    try {
        if ($null -eq $Process) { return $false }
        if ($Process.Id -eq $PID) { return $false }

        $pname = [string]$Process.ProcessName
        $title = [string]$Process.MainWindowTitle
        $path = ""
        try { $path = [string]$Process.Path } catch {}
        try {
            if ([string]::IsNullOrWhiteSpace($path)) {
                $path = [string]$Process.MainModule.FileName
            }
        } catch {}

        # Never close the TaC GUI, launcher, PowerShell host, or build/admin windows.
        if ($title -like "*TaC-_-9s*" -or $title -like "*TaC9*" -or $title -like "*Licensed App Launcher*" -or $title -like "*ISLC Setup*") { return $false }
        if ($pname -like "*powershell*" -or $pname -like "*pwsh*" -or $pname -like "*cmd*" -or $pname -like "*conhost*") { return $false }

        # Real ISLC window title normally contains the full Intelligent Standby List Cleaner name.
        if ($title -like "*Intelligent*Standby*List*Cleaner*") { return $true }

        # The canonical TaC9 copy lives under "TaC-_-9s Opti Folder", so identify
        # the vendor executable by its exact filename before excluding wrappers.
        $leaf = try { [IO.Path]::GetFileName($path) } catch { '' }
        if ($leaf -ieq 'Intelligent standby list cleaner ISLC.exe') { return $true }

        # Real extracted ISLC process/exe names can include ISLC, but avoid TaC wrappers.
        if (($pname -like "*ISLC*" -or $path -like "*\ISLC*.exe") -and
            ($path -notlike "*TaC-_-9s*" -and $path -notlike "*Licensed*Launcher*")) {
            return $true
        }

        return $false
    } catch {
        return $false
    }
}

function Stop-TaC9ISLCInstances {
    $closedCount = 0
    $killedCount = 0

    try {
        $procs = Get-Process -ErrorAction SilentlyContinue | Where-Object {
            Test-TaC9RealISLCProcess $_
        }

        foreach ($p in $procs) {
            try {
                if ($p.MainWindowHandle -ne 0) {
                    [void]$p.CloseMainWindow()
                    $closedCount++
                    Start-Sleep -Milliseconds 500
                }
            } catch {}
        }

        Start-Sleep -Seconds 1

        $left = Get-Process -ErrorAction SilentlyContinue | Where-Object {
            Test-TaC9RealISLCProcess $_
        }

        foreach ($p in $left) {
            try {
                Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue
                $killedCount++
            } catch {}
        }
    } catch {}

    return [PSCustomObject]@{
        Closed = $closedCount
        Killed = $killedCount
    }
}

function Remove-TaC9ISLCDuplicateStartup {
    $removed = New-Object System.Collections.Generic.List[string]

    # Remove duplicate startup tasks created by older TaC app builds.
    # Keep ISLC's own Launch-on-logon task alone.
    $taskNames = @(
        "TaC9 ISLC AutoStart",
        "TaC-_-9s ISLC AutoStart",
        "TaC9_ISLC_AutoStart",
        "TaC ISLC AutoStart"
    )

    foreach ($taskName in $taskNames) {
        try {
            $task = Get-ScheduledTask -TaskName $taskName -ErrorAction SilentlyContinue
            if ($task) {
                Unregister-ScheduledTask -TaskName $taskName -Confirm:$false -ErrorAction SilentlyContinue
                $removed.Add("Scheduled Task: $taskName")
            }
        } catch {}
    }

    # Remove Startup-folder shortcuts from old testing.
    $startupPaths = @(
        [Environment]::GetFolderPath("Startup"),
        (Join-Path $env:ProgramData "Microsoft\Windows\Start Menu\Programs\StartUp")
    )

    foreach ($sp in $startupPaths) {
        if (Test-Path $sp) {
            Get-ChildItem -Path $sp -File -ErrorAction SilentlyContinue |
                Where-Object { $_.Name -match "ISLC|Intelligent|TaC|Tac9|TaC9" } |
                ForEach-Object {
                    try {
                        Remove-Item -Path $_.FullName -Force -ErrorAction SilentlyContinue
                        $removed.Add("Startup item: $($_.Name)")
                    } catch {}
                }
        }
    }

    return $removed
}

function Remove-TaC9ISLCOldConfigs {
    $removed = New-Object System.Collections.Generic.List[string]

    # Main ISLC desktop folder used by the app.
    $roots = @(
        $ISLCDesktopFolder,
        (Join-Path $Desktop "ISLC"),
        (Join-Path $ScriptRoot "Included Files\01_ISLC")
    )

    foreach ($root in $roots) {
        if (Test-Path $root) {
            Get-ChildItem -Path $root -Recurse -File -ErrorAction SilentlyContinue |
                Where-Object {
                    # Only remove config-type files, not the ISLC EXE or guide files.
                    $_.Name -match "^(config.*\.json|.*\.ini|.*\.cfg)$"
                } |
                ForEach-Object {
                    try {
                        Remove-Item -Path $_.FullName -Force -ErrorAction SilentlyContinue
                        $removed.Add($_.FullName)
                    } catch {}
                }
        }
    }

    return $removed
}

function Reset-TaC9ISLCBeforeApply {
    param([bool]$DeleteConfigs = $true)

    $stopped = Stop-TaC9ISLCInstances
    $startupRemoved = Remove-TaC9ISLCDuplicateStartup

    $configsRemoved = New-Object System.Collections.Generic.List[string]
    if ($DeleteConfigs) {
        $configsRemoved = Remove-TaC9ISLCOldConfigs
    }

    return [PSCustomObject]@{
        Closed = $stopped.Closed
        Killed = $stopped.Killed
        StartupRemoved = $startupRemoved.Count
        ConfigsRemoved = $configsRemoved.Count
    }
}

function Open-ExtractISLC {
    Write-TaC9ISLCFixLog "Step 1 clicked. Fresh pre-extracted Desktop copy starting. Source=$ISLCPreExtractedSource Destination=$ISLCDesktopFolder"

    $ok = Copy-PreExtractedISLCToDesktop
    if (-not $ok) {
        Write-TaC9ISLCFixLog "Step 1 pre-extracted copy failed."
        return
    }

    $exePath = Find-ISLCExe
    if ($exePath -and (Test-Path -LiteralPath $exePath -ErrorAction SilentlyContinue)) {
        Write-TaC9ISLCFixLog "Step 1 opening ISLC exe directly without opening the Desktop folder: $exePath"
        # V56: Do NOT open the extracted ISLC folder on Fresh Open ISLC.
        # Explorer was taking the whole screen and covering the guide. Only open the ISLC EXE.
        try {
            Start-TaC9ExternalTopMost -FilePath $exePath -WorkingDirectory (Split-Path -Parent $exePath) -Admin -FallbackNames @("ISLC","Intelligent standby list cleaner") | Out-Null
            Write-TaC9ISLCFixLog "ISLC opened successfully from: $exePath"
        } catch {
            Show-Warn "ISLC Open Failed" "Found ISLC but could not open it:`n$exePath`n`n$($_.Exception.Message)"
        }
    } else {
        Write-TaC9ISLCFixLog "Step 1 could not find ISLC executable after copying pre-extracted folder. Folder not opened automatically in V56."
        Show-Warn "ISLC Not Found" "Fresh Desktop folder was created, but no ISLC executable was found.`n`nFolder:`n$ISLCDesktopFolder`n`nThe folder was not opened automatically so it does not cover the TaC9 guide. Use Open Guide Folder only if you need to inspect it."
    }
}


function Open-ISLC {
    $exe = Get-FreshISLCExeForLaunch -Reason "Open ISLC"

    if ($exe) {
        Set-StepView "Open ISLC" @(
            "02_ISLC_Monitor_Tab.png"
        ) @(
            "The old ISLC process and stale copies were removed. Opening the fresh bundled ISLC copy as administrator from:`r`n$exe`r`n`r`nAfter it opens, use Auto Apply Settings."
        )
        Start-TaC9ExternalTopMost -FilePath $exe -WorkingDirectory (Split-Path $exe -Parent) -Admin -FallbackNames @("ISLC","Intelligent standby list cleaner") | Out-Null
    } else {
        Show-Warn "ISLC Not Found" "Could not prepare the fresh bundled ISLC copy.`n`nExpected Desktop folder:`n$ISLCDesktopFolder"
    }
}

function Show-MonitorSettings {
    $rec = Get-RecommendedISLCValues
    Set-StepView "Step 2 - ISLC Monitor Tab" @(
        "02_ISLC_Monitor_Tab.png"
    ) @(
        "FOR DUMMIES / WHAT TO CLICK:`r`n`r`n1. Open ISLC and go to the Monitor tab.`r`n2. Set The list size is at least to:`r`n   $($rec.ListSize) MB`r`n3. Set Free memory is lower than to:`r`n   $($rec.FreeMemory) MB`r`n4. Check Enable custom timer resolution.`r`n5. Set Wanted timer resolution to:`r`n   $($rec.Timer)`r`n6. Set ISLC polling rate to:`r`n   $($rec.Polling) ms`r`n7. Click Start after values are set.`r`n`r`nSelected config: $($rec.RamGB).`r`n`r`nCommon values:`r`n16 GB RAM = 14000 / 1024`r`n32 GB RAM = 18000 / 15000`r`n64 GB RAM = 32768 / 30000"
    )
}

function Show-StartupSettings {
    Set-StepView "Step 3 - ISLC Settings / Startup" @(
        "03_ISLC_Settings_Tab.png"
    ) @(
        "FOR DUMMIES / WHAT TO CLICK:`r`n`r`n1. Open ISLC.`r`n2. Go to the Settings tab.`r`n3. Check Start ISLC minimized and auto-start monitoring.`r`n4. Check Launch ISLC on user logon. (Task Scheduler).`r`n5. Leave Always on top OFF unless you want it always visible.`r`n6. Dark mode is optional.`r`n7. Leave Enable purge hotkey OFF unless the user wants a manual purge key.`r`n`r`nAfter this, reboot once and confirm ISLC starts with Windows and monitoring starts automatically."
    )
}

function Start-ISLCManual {
    $exe = Get-FreshISLCExeForLaunch -Reason "Start ISLC Monitoring"
    if (-not $exe) {
        Show-Warn "ISLC Not Found" "Could not prepare a fresh ISLC copy. Try again."
        return
    }

    Set-StepView "Start ISLC Monitoring" @(
        "02_ISLC_Monitor_Tab.png"
    ) @(
        "The old ISLC process and stale copies were removed. The fresh bundled ISLC copy is opening now.`r`n`r`n1. Check the Monitor tab values.`r`n2. Click Start in ISLC.`r`n3. Leave ISLC running while gaming."
    )

    Start-TaC9ExternalTopMost -FilePath $exe -WorkingDirectory (Split-Path $exe -Parent) -Admin -FallbackNames @("ISLC","Intelligent standby list cleaner") | Out-Null
}

function Create-ISLCScheduledTask {
    # No longer creates a second TaC9 startup task.
    # ISLC's own "Launch ISLC on user logon (Task Scheduler)" checkbox handles startup.
    # A second task can cause the "already an instance is running" message after reboot.
    $removed = Remove-TaC9ISLCDuplicateStartup
    if ($removed.Count -gt 0) {
        Show-Info "Duplicate Startup Cleaned" "Removed old duplicate ISLC startup entries:`n`n$($removed -join "`n")`n`nThe app will use ISLC's own Launch on user logon option only."
    } else {
        Show-Info "Startup OK" "No duplicate TaC9 ISLC startup entries were found.`n`nThe app will use ISLC's own Launch on user logon option only."
    }
}


function Remove-ISLCScheduledTask {
    $removed = Remove-TaC9ISLCDuplicateStartup
    if ($removed.Count -gt 0) {
        Show-Info "Duplicate Startup Removed" "Removed duplicate ISLC startup entries:`n`n$($removed -join "`n")"
    } else {
        Show-Info "No Duplicate Startup Found" "No old TaC9 duplicate ISLC startup task/shortcut was found."
    }
}


function Get-WindowByTitleLike {
    param([string]$TitleLike, [int]$TimeoutSeconds = 10)

    $end = (Get-Date).AddSeconds($TimeoutSeconds)
    while ((Get-Date) -lt $end) {
        try {
            $root = [System.Windows.Automation.AutomationElement]::RootElement
            $windows = $root.FindAll([System.Windows.Automation.TreeScope]::Children, [System.Windows.Automation.Condition]::TrueCondition)
            foreach ($w in $windows) {
                if ($w.Current.Name -like $TitleLike) { return $w }
            }
        } catch {}
        Start-Sleep -Milliseconds 250
    }
    return $null
}

function Invoke-ButtonByPartialName {
    param($Root, [string]$PartialName, [int]$TimeoutSeconds = 5)

    $end = (Get-Date).AddSeconds($TimeoutSeconds)
    while ((Get-Date) -lt $end) {
        try {
            $cond = New-Object System.Windows.Automation.PropertyCondition(
                [System.Windows.Automation.AutomationElement]::ControlTypeProperty,
                [System.Windows.Automation.ControlType]::Button
            )
            $buttons = $Root.FindAll([System.Windows.Automation.TreeScope]::Descendants, $cond)
            foreach ($b in $buttons) {
                if ($b.Current.Name -like "*$PartialName*") {
                    $p = $null
                    if ($b.TryGetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern, [ref]$p)) {
                        $p.Invoke()
                        return $true
                    }
                }
            }
        } catch {}
        Start-Sleep -Milliseconds 250
    }
    return $false
}

function Toggle-CheckboxByPartialName {
    param($Root, [string]$PartialName, [bool]$DesiredOn = $true)

    try {
        $cond = New-Object System.Windows.Automation.PropertyCondition(
            [System.Windows.Automation.AutomationElement]::ControlTypeProperty,
            [System.Windows.Automation.ControlType]::CheckBox
        )
        $boxes = $Root.FindAll([System.Windows.Automation.TreeScope]::Descendants, $cond)
        foreach ($box in $boxes) {
            if ($box.Current.Name -like "*$PartialName*") {
                $p = $null
                if ($box.TryGetCurrentPattern([System.Windows.Automation.TogglePattern]::Pattern, [ref]$p)) {
                    $isOn = ($p.Current.ToggleState -eq [System.Windows.Automation.ToggleState]::On)
                    if ($isOn -ne $DesiredOn) {
                        $p.Toggle()
                    }
                    return $true
                }
            }
        }
    } catch {}
    return $false
}

function Set-EditValuesInOrder {
    param($Root, [string[]]$Values)

    $setCount = 0
    try {
        $cond = New-Object System.Windows.Automation.PropertyCondition(
            [System.Windows.Automation.AutomationElement]::ControlTypeProperty,
            [System.Windows.Automation.ControlType]::Edit
        )
        $edits = $Root.FindAll([System.Windows.Automation.TreeScope]::Descendants, $cond)

        foreach ($edit in $edits) {
            if ($setCount -ge $Values.Count) { break }

            $p = $null
            if ($edit.TryGetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern, [ref]$p)) {
                if (-not $p.Current.IsReadOnly) {
                    try {
                        $p.SetValue($Values[$setCount])
                        $setCount++
                    } catch {}
                }
            }
        }
    } catch {}

    return $setCount
}


function Select-TabByPartialName {
    param($Root, [string]$PartialName, [int]$TimeoutSeconds = 5)

    $end = (Get-Date).AddSeconds($TimeoutSeconds)
    while ((Get-Date) -lt $end) {
        try {
            $cond = New-Object System.Windows.Automation.PropertyCondition(
                [System.Windows.Automation.AutomationElement]::ControlTypeProperty,
                [System.Windows.Automation.ControlType]::TabItem
            )
            $tabs = $Root.FindAll([System.Windows.Automation.TreeScope]::Descendants, $cond)
            foreach ($t in $tabs) {
                if ($t.Current.Name -like "*$PartialName*") {
                    $p = $null
                    if ($t.TryGetCurrentPattern([System.Windows.Automation.SelectionItemPattern]::Pattern, [ref]$p)) {
                        $p.Select()
                        return $true
                    }
                    $ip = $null
                    if ($t.TryGetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern, [ref]$ip)) {
                        $ip.Invoke()
                        return $true
                    }
                }
            }
        } catch {}
        Start-Sleep -Milliseconds 250
    }

    # Some WinForms tabs expose as buttons or text controls, so try button fallback too.
    return (Invoke-ButtonByPartialName -Root $Root -PartialName $PartialName -TimeoutSeconds 1)
}

function Set-CheckboxByIndex {
    param($Root, [int]$Index, [bool]$DesiredOn = $true)

    try {
        $cond = New-Object System.Windows.Automation.PropertyCondition(
            [System.Windows.Automation.AutomationElement]::ControlTypeProperty,
            [System.Windows.Automation.ControlType]::CheckBox
        )
        $boxes = $Root.FindAll([System.Windows.Automation.TreeScope]::Descendants, $cond)
        if ($boxes.Count -le $Index) { return $false }

        $box = $boxes.Item($Index)
        $p = $null
        if ($box.TryGetCurrentPattern([System.Windows.Automation.TogglePattern]::Pattern, [ref]$p)) {
            $isOn = ($p.Current.ToggleState -eq [System.Windows.Automation.ToggleState]::On)
            if ($isOn -ne $DesiredOn) {
                $p.Toggle()
            }
            return $true
        }
    } catch {}
    return $false
}

function Invoke-ButtonExactName {
    param($Root, [string]$ExactName, [int]$TimeoutSeconds = 5)

    $end = (Get-Date).AddSeconds($TimeoutSeconds)
    while ((Get-Date) -lt $end) {
        try {
            $cond = New-Object System.Windows.Automation.PropertyCondition(
                [System.Windows.Automation.AutomationElement]::ControlTypeProperty,
                [System.Windows.Automation.ControlType]::Button
            )
            $buttons = $Root.FindAll([System.Windows.Automation.TreeScope]::Descendants, $cond)
            foreach ($b in $buttons) {
                if ($b.Current.Name -eq $ExactName) {
                    $p = $null
                    if ($b.TryGetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern, [ref]$p)) {
                        $p.Invoke()
                        return $true
                    }
                }
            }
        } catch {}
        Start-Sleep -Milliseconds 250
    }
    return $false
}

function Add-MouseClickSupport {
    if ("TaC9MouseClicker" -as [type]) { return }
    Add-Type @"
using System;
using System.Runtime.InteropServices;

public class TaC9MouseClicker {
    [StructLayout(LayoutKind.Sequential)]
    public struct RECT { public int Left; public int Top; public int Right; public int Bottom; }

    [DllImport("user32.dll")]
    public static extern bool GetWindowRect(IntPtr hWnd, out RECT lpRect);

    [DllImport("user32.dll")]
    public static extern bool SetForegroundWindow(IntPtr hWnd);

    [DllImport("user32.dll")]
    public static extern bool SetCursorPos(int X, int Y);

    [DllImport("user32.dll")]
    public static extern void mouse_event(int dwFlags, int dx, int dy, int dwData, int dwExtraInfo);

    public const int MOUSEEVENTF_LEFTDOWN = 0x0002;
    public const int MOUSEEVENTF_LEFTUP = 0x0004;
}
"@
}

function Click-ISLCRelative {
    param($Root, [double]$XRatio, [double]$YRatio)

    try {
        Add-MouseClickSupport
        $hwnd = [IntPtr]$Root.Current.NativeWindowHandle
        if ($hwnd -eq [IntPtr]::Zero) { return $false }

        $rect = New-Object TaC9MouseClicker+RECT
        [void][TaC9MouseClicker]::GetWindowRect($hwnd, [ref]$rect)
        [void][TaC9MouseClicker]::SetForegroundWindow($hwnd)
        Start-Sleep -Milliseconds 150

        $w = $rect.Right - $rect.Left
        $h = $rect.Bottom - $rect.Top
        $x = [int]($rect.Left + ($w * $XRatio))
        $y = [int]($rect.Top + ($h * $YRatio))

        [void][TaC9MouseClicker]::SetCursorPos($x, $y)
        Start-Sleep -Milliseconds 80
        [TaC9MouseClicker]::mouse_event([TaC9MouseClicker]::MOUSEEVENTF_LEFTDOWN, 0, 0, 0, 0)
        Start-Sleep -Milliseconds 80
        [TaC9MouseClicker]::mouse_event([TaC9MouseClicker]::MOUSEEVENTF_LEFTUP, 0, 0, 0, 0)
        Start-Sleep -Milliseconds 250
        return $true
    } catch {
        return $false
    }
}


function Get-TaC9ISLCWindow {
    try {
        Add-Type -AssemblyName UIAutomationClient -ErrorAction SilentlyContinue
        Add-Type -AssemblyName UIAutomationTypes -ErrorAction SilentlyContinue
        Add-Type -AssemblyName System.Windows.Forms -ErrorAction SilentlyContinue
    } catch {}

    # Important: do NOT use a generic "*ISLC*" title match here.
    # The TaC setup window title contains ISLC too, so that can make the app detect/close itself.
    $win = Get-WindowByTitleLike "*Intelligent Standby List Cleaner*" -TimeoutSeconds 1
    if ($win -ne $null) { return $win }

    $win = Get-WindowByTitleLike "*Intelligent standby list cleaner*" -TimeoutSeconds 1
    if ($win -ne $null) { return $win }

    return $null
}

function Start-OrGet-TaC9ISLCWindow {
    $existing = Get-TaC9ISLCWindow
    if ($existing -ne $null) { return $existing }

    # Auto Apply must never replace a live ISLC process just because its window
    # is minimized or temporarily hidden from UI Automation.
    $running = Get-Process -ErrorAction SilentlyContinue |
        Where-Object { Test-TaC9RealISLCProcess $_ } |
        Sort-Object StartTime -Descending |
        Select-Object -First 1
    if ($running -ne $null) {
        [void](Set-TaC9ExternalWindowTopMost -ProcessObj $running -FallbackNames @('ISLC','Intelligent standby list cleaner') -TimeoutSeconds 4)
        Start-Sleep -Milliseconds 750
        $existing = Get-TaC9ISLCWindow
        if ($existing -ne $null) { return $existing }
        throw "ISLC is already running, but its window is hidden and could not be controlled. Open ISLC from its notification-area icon, leave its window visible, then click Auto Detect Config again. TaC9 left the running ISLC process unchanged."
    }

    $exe = Get-FreshISLCExeForLaunch -Reason "Auto Apply ISLC Settings"
    if (-not $exe) {
        throw "ISLC EXE was not found after preparing a fresh Desktop copy."
    }

    Start-TaC9ExternalTopMost -FilePath $exe -WorkingDirectory (Split-Path $exe -Parent) -Admin -FallbackNames @("ISLC","Intelligent standby list cleaner") | Out-Null
    Start-Sleep -Seconds 3

    $win = Get-WindowByTitleLike "*Intelligent Standby List Cleaner*" -TimeoutSeconds 10
    if ($win -eq $null) {
        $win = Get-WindowByTitleLike "*Intelligent standby list cleaner*" -TimeoutSeconds 5
    }
    if ($win -eq $null) {
        throw "Could not detect the fresh ISLC window after opening it."
    }
    return $win
}

function Minimize-TaC9ISLCWindowAfterApply {
    param($Root)

    try {
        if ($Root -eq $null) { return $false }

        $wp = $null
        if ($Root.TryGetCurrentPattern([System.Windows.Automation.WindowPattern]::Pattern, [ref]$wp)) {
            $wp.SetWindowVisualState([System.Windows.Automation.WindowVisualState]::Minimized)
            Start-Sleep -Milliseconds 500
            return $true
        }
    } catch {}

    try {
        $hwnd = [IntPtr]$Root.Current.NativeWindowHandle
        if ($hwnd -ne [IntPtr]::Zero) {
            [void][TaC9ExternalTopTools]::ShowWindow($hwnd, 6)
            Start-Sleep -Milliseconds 500
            return $true
        }
    } catch {}

    return $false
}


function Apply-ISLC16GBConfig {
    $script:ISLCPresetOverride = [PSCustomObject]@{
        RamGB = "16GB"
        ListSize = "14000"
        FreeMemory = "1024"
        Timer = "0.5000"
        Polling = "1000"
    }

    Set-StepView "16GB ISLC Config" @(
        "02_ISLC_Monitor_Tab.png"
    ) @(
        "16GB CONFIG:`r`n`r`nThis will auto apply these ISLC values:`r`n`r`nThe list size is at least: 14000 MB`r`nFree memory is lower than: 1024 MB`r`nWanted timer resolution: 0.5000`r`nISLC polling rate: 1000 ms`r`n`r`nIt will also enable:`r`n- Start ISLC minimized and auto-start monitoring`r`n- Launch ISLC on user logon using ISLC's own option`r`n`r`nAfter applying, ISLC will stay running and minimize instead of closing."
    )

    AutoApplyISLCSettings
}

function Apply-ISLC32GBConfig {
    $script:ISLCPresetOverride = [PSCustomObject]@{
        RamGB = "32GB"
        ListSize = "18000"
        FreeMemory = "15000"
        Timer = "0.5000"
        Polling = "1000"
    }

    Set-StepView "32GB ISLC Config" @(
        "02_ISLC_Monitor_Tab.png"
    ) @(
        "32GB CONFIG:`r`n`r`nThis will auto apply these ISLC values:`r`n`r`nThe list size is at least: 18000 MB`r`nFree memory is lower than: 15000 MB`r`nWanted timer resolution: 0.5000`r`nISLC polling rate: 1000 ms`r`n`r`nThis is the main recommended config for 32GB RAM systems.`r`n`r`nIt will also enable startup/auto-start monitoring. After applying, ISLC will stay running and minimize instead of closing."
    )

    AutoApplyISLCSettings
}

function Apply-ISLC64GBConfig {
    $script:ISLCPresetOverride = [PSCustomObject]@{
        RamGB = "64GB"
        ListSize = "32768"
        FreeMemory = "30000"
        Timer = "0.5000"
        Polling = "1000"
    }

    Set-StepView "64GB ISLC Config" @(
        "02_ISLC_Monitor_Tab.png"
    ) @(
        "64GB CONFIG:`r`n`r`nThis will auto apply these ISLC values:`r`n`r`nThe list size is at least: 32768 MB`r`nFree memory is lower than: 30000 MB`r`nWanted timer resolution: 0.5000`r`nISLC polling rate: 1000 ms`r`n`r`nThis is for 64GB RAM systems where the standby list can grow much larger.`r`n`r`nIt will also enable startup/auto-start monitoring. After applying, ISLC will stay running and minimize instead of closing."
    )

    AutoApplyISLCSettings
}

function AutoApplyISLCSettings {
    if ($script:ISLCPresetOverride -ne $null) {
        $rec = $script:ISLCPresetOverride
        $script:ISLCPresetOverride = $null
    } else {
        $rec = Get-RecommendedISLCValues
    }

    Set-StepView "Auto Apply ISLC Settings" @(
        "02_ISLC_Monitor_Tab.png",
        "03_ISLC_Settings_Tab.png"
    ) @(
        "AUTO APPLY:`r`n`r`nThis uses a fresh ISLC copy when it needs to open ISLC, then removes old duplicate startup entries so ISLC will not try to start twice after reboot.`r`n`r`nSelected config: $($rec.RamGB)`r`nList size: $($rec.ListSize) MB`r`nFree memory: $($rec.FreeMemory) MB`r`nTimer: $($rec.Timer)`r`nPolling: $($rec.Polling) ms",
        "SAVE / STARTUP:`r`n`r`nAuto Apply enables ISLC's own Launch on user logon option, but it does NOT create the extra TaC9 backup startup task anymore.`r`n`r`nThat prevents the double-start / already-running-instance message after reboot."
    )

    $exe = Find-ISLCExe
    if (-not $exe) {
        Show-Warn "ISLC Not Found" "Extract ISLC first using Fresh Open ISLC, then click Auto Apply again."
        return
    }

    $confirm = Show-TopMostYesNo -Title "Auto Apply ISLC Settings" -Message "Auto apply selected ISLC config now?`n`nSelected config: $($rec.RamGB)`nList size: $($rec.ListSize) MB`nFree memory: $($rec.FreeMemory) MB`nTimer: $($rec.Timer)`nPolling: $($rec.Polling) ms`n`nThis will use a fresh ISLC copy if ISLC needs to open and remove old duplicate TaC9 startup tasks so ISLC does not start twice after reboot."

    if ($confirm -ne [System.Windows.Forms.DialogResult]::Yes) { return }

    try {
        Add-Type -AssemblyName UIAutomationClient -ErrorAction SilentlyContinue
        Add-Type -AssemblyName UIAutomationTypes -ErrorAction SilentlyContinue
        Add-Type -AssemblyName System.Windows.Forms -ErrorAction SilentlyContinue
    } catch {}

    try {
        # Remove old duplicate startup items every time Auto Apply runs.
        $removedStartup = Remove-TaC9ISLCDuplicateStartup

        # Use the existing ISLC window if open, otherwise open one.
        $win = Start-OrGet-TaC9ISLCWindow
        if ($win -eq $null) {
            throw "Could not find or open ISLC."
        }

        # Monitor tab.
        $monitorSelected = Select-TabByPartialName -Root $win -PartialName "Monitor" -TimeoutSeconds 3
        if (-not $monitorSelected) {
            [void](Click-ISLCRelative -Root $win -XRatio 0.055 -YRatio 0.585)
        }
        Start-Sleep -Milliseconds 500

        # Set text boxes: list size, free memory, wanted timer, polling.
        $values = @($rec.ListSize, $rec.FreeMemory, $rec.Timer, $rec.Polling)
        $changed = Set-EditValuesInOrder -Root $win -Values $values

        [void](Toggle-CheckboxByPartialName -Root $win -PartialName "custom timer" -DesiredOn $true)

        # Settings tab.
        $settingsSelected = Select-TabByPartialName -Root $win -PartialName "Settings" -TimeoutSeconds 3
        if (-not $settingsSelected) {
            [void](Click-ISLCRelative -Root $win -XRatio 0.135 -YRatio 0.585)
        }
        Start-Sleep -Milliseconds 500

        # Use ISLC's own user-logon option, but do not create our duplicate task.
        $startMinByText = Toggle-CheckboxByPartialName -Root $win -PartialName "Start ISLC minimized" -DesiredOn $true
        $launchByText = Toggle-CheckboxByPartialName -Root $win -PartialName "Launch ISLC on user logon" -DesiredOn $true

        if (-not $startMinByText) {
            [void](Set-CheckboxByIndex -Root $win -Index 0 -DesiredOn $true)
        }
        if (-not $launchByText) {
            [void](Set-CheckboxByIndex -Root $win -Index 1 -DesiredOn $true)
        }

        # Back to Monitor tab and click Start.
        $monitorSelected2 = Select-TabByPartialName -Root $win -PartialName "Monitor" -TimeoutSeconds 3
        if (-not $monitorSelected2) {
            [void](Click-ISLCRelative -Root $win -XRatio 0.055 -YRatio 0.585)
        }
        Start-Sleep -Milliseconds 600

        $startClicked = Invoke-ButtonExactName -Root $win -ExactName "Start" -TimeoutSeconds 3
        if (-not $startClicked) {
            $startClicked = Invoke-ButtonByPartialName -Root $win -PartialName "Start" -TimeoutSeconds 2
        }
        if (-not $startClicked) {
            [void](Click-ISLCRelative -Root $win -XRatio 0.710 -YRatio 0.615)
        }

        Start-Sleep -Seconds 1

        # Keep ISLC running after applying so monitoring stays active.
        $minimizedAfterApply = Minimize-TaC9ISLCWindowAfterApply -Root $win

        Show-Info "Settings Applied and ISLC Left Running" "ISLC settings were applied.`n`nSelected config: $($rec.RamGB)`nList size: $($rec.ListSize) MB`nFree memory: $($rec.FreeMemory) MB`nTimer: $($rec.Timer)`nPolling: $($rec.Polling) ms`n`nOld duplicate TaC9 startup entries removed: $($removedStartup.Count)`n`nThe app now uses ISLC's own Launch on user logon option only.`nIt does NOT create the extra TaC9 startup task anymore, so it should not start twice after reboot.`n`nISLC was left running and minimized instead of being closed."

    } catch {
        Show-Warn "Auto Apply Could Not Finish" "Automation could not finish.`n`nReason:`n$($_.Exception.Message)`n`nManual fallback:`n1. Click Fresh Open ISLC.`n2. Apply the correct RAM config again.`n3. Make sure only ISLC's built-in Launch on user logon is used.`n4. Do not create a second TaC9 startup task."
        Open-ISLC
    }
}


function Show-Revert {
    Set-StepView "Revert / Disable ISLC Startup" @(
        "03_ISLC_Settings_Tab.png"
    ) @(
        "HOW TO REVERT:`r`n`r`n1. Open ISLC.`r`n2. Click Stop if monitoring is running.`r`n3. Go to Settings tab.`r`n4. Uncheck Start ISLC minimized and auto-start monitoring.`r`n5. Uncheck Launch ISLC on user logon.`r`n6. Close ISLC.`r`n7. Click Remove Startup Task in this app to remove the backup scheduled task.`r`n`r`nIf timer resolution causes issues, uncheck Enable custom timer resolution on the Monitor tab."
    )
}

# Main form
$form = New-Object TaC9FlickerFreeForm
try { $form.Icon = [System.Drawing.Icon]::ExtractAssociatedIcon([Environment]::GetCommandLineArgs()[0]) } catch {}
# V58_ISLC_OPEN_ON_TOP
try { $form.TopMost = $true } catch {}
$form.Text = "TaC-_-9s ISLC"
$form.Size = New-Object System.Drawing.Size(960,1040)
$form.StartPosition = "Manual"
$form.FormBorderStyle = "Sizable"
$form.MaximizeBox = $true
$form.WindowState = [System.Windows.Forms.FormWindowState]::Normal
$form.BackColor = $script:TaC9Dark
try { $form.MinimumSize = New-Object System.Drawing.Size(640,500); $form.AutoScroll = $true } catch {}
Set-AppToLeftHalf


    Set-TaC9BackgroundImage $form
$script:TaC9TopTitleHeader = $null  # V7: no separate title picture
$leftPanel = New-Object System.Windows.Forms.Panel
$leftPanel.Location = New-Object System.Drawing.Point(0,245)
$leftPanel.Size = New-Object System.Drawing.Size(590,960)
$leftPanel.BackColor = $script:TaC9Dark
$leftPanel.Anchor = "Top,Bottom,Left"
$form.Controls.Add($leftPanel)

if (Test-Path $BackgroundPath) {
    try {
        $bg = [System.Drawing.Image]::FromFile($BackgroundPath)
        $leftPanel.BackgroundImage = $null
    } catch {}
}

$leftShade = New-Object System.Windows.Forms.Panel
$leftShade.Location = New-Object System.Drawing.Point(0,0)
$leftShade.Size = New-Object System.Drawing.Size(590,960)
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
$emblemBoxAccent = New-Object System.Windows.Forms.PictureBox
$emblemBoxAccent.SizeMode = [System.Windows.Forms.PictureBoxSizeMode]::Zoom
$emblemBoxAccent.BackColor = [System.Drawing.Color]::Transparent
$emblemBoxAccent.Visible = $false
try {
    if ($emblemBox.Image -ne $null) {
        $emblemBoxAccent.Image = $emblemBox.Image
        $emblemBoxAccent.Visible = $true
        $leftShade.Controls.Add($emblemBoxAccent)
        $emblemBoxAccent.SendToBack()
    }
} catch {}
# V10_EMBLEM_END


$title = New-Object System.Windows.Forms.Label
$title.Text = ""
$title.Font = New-Object System.Drawing.Font("Segoe UI", 21, [System.Drawing.FontStyle]::Bold)
$title.ForeColor = $script:TaC9Yellow
$title.BackColor = [System.Drawing.Color]::FromArgb(0, 0, 0)
$title.Location = New-Object System.Drawing.Point(24,235)
$title.Size = New-Object System.Drawing.Size(535,52)
$title.TextAlign = "MiddleCenter"
$title.Visible = $false

$sub = New-Object System.Windows.Forms.Label
$sub.Text = ""
$sub.Font = New-Object System.Drawing.Font("Segoe UI", 11, [System.Drawing.FontStyle]::Bold)
$sub.ForeColor = $script:TaC9Text
$sub.BackColor = [System.Drawing.Color]::FromArgb(0, 0, 0)
$sub.Location = New-Object System.Drawing.Point(24,292)
$sub.Size = New-Object System.Drawing.Size(535,28)
$sub.TextAlign = "MiddleCenter"
$sub.Visible = $false

$rightPanel = New-Object System.Windows.Forms.Panel
$rightPanel.Location = New-Object System.Drawing.Point(590,245)
$rightPanel.Size = New-Object System.Drawing.Size(1090,960)
$rightPanel.BackColor = $script:TaC9Panel
$rightPanel.Anchor = "Top,Bottom,Left,Right"
$form.Controls.Add($rightPanel)

$stepTitle = New-Object System.Windows.Forms.Label
$stepTitle.Text = "Step Preview"
$stepTitle.Font = New-Object System.Drawing.Font("Segoe UI", 20, [System.Drawing.FontStyle]::Bold)
$stepTitle.ForeColor = $script:TaC9Yellow
$stepTitle.BackColor = $script:TaC9Panel2
$stepTitle.Location = New-Object System.Drawing.Point(25,20)
$stepTitle.Anchor = "Top,Left,Right"
$stepTitle.Size = New-Object System.Drawing.Size(1040,45)
$rightPanel.Controls.Add($stepTitle)

$pictureBox = New-Object System.Windows.Forms.PictureBox
$pictureBox.Location = New-Object System.Drawing.Point(25,75)
$pictureBox.Anchor = "Top,Left,Right"
$pictureBox.Size = New-Object System.Drawing.Size(1040,610)
$pictureBox.BackColor = [System.Drawing.Color]::FromArgb(1,1,3)
$pictureBox.BorderStyle = "FixedSingle"
$pictureBox.SizeMode = "Zoom"
try { $pictureBox.MinimumSize = New-Object System.Drawing.Size(120,80) } catch {}
$rightPanel.Controls.Add($pictureBox)

$prevImg = New-Object System.Windows.Forms.Button
$prevImg.Text = "< Prev Image"
$prevImg.Location = New-Object System.Drawing.Point(25,700)
$prevImg.Size = New-Object System.Drawing.Size(160,38)
$prevImg.BackColor = [System.Drawing.Color]::FromArgb(2,2,4)
$prevImg.ForeColor = $script:TaC9Yellow
$prevImg.FlatStyle = "Flat"
$prevImg.FlatAppearance.BorderSize = 2
$prevImg.FlatAppearance.BorderColor = $script:TaC9Yellow
$prevImg.FlatAppearance.MouseOverBackColor = [System.Drawing.Color]::FromArgb(30,24,4)
$prevImg.FlatAppearance.MouseDownBackColor = [System.Drawing.Color]::FromArgb(45,34,2)
Set-TaC9ButtonHover $prevImg
$prevImg.Add_Click({ Prev-StepImage })
$rightPanel.Controls.Add($prevImg)

$imageCounter = New-Object System.Windows.Forms.Label
$imageCounter.Text = "No image selected"
$imageCounter.Font = New-Object System.Drawing.Font("Segoe UI", 12, [System.Drawing.FontStyle]::Bold)
$imageCounter.ForeColor = $script:TaC9Text
$imageCounter.BackColor = $script:TaC9Panel2
$imageCounter.Location = New-Object System.Drawing.Point(390,700)
$imageCounter.Size = New-Object System.Drawing.Size(300,38)
$imageCounter.TextAlign = "MiddleCenter"
$rightPanel.Controls.Add($imageCounter)

$nextImg = New-Object System.Windows.Forms.Button
$nextImg.Text = "Next Image >"
$nextImg.Location = New-Object System.Drawing.Point(905,700)
$nextImg.Size = New-Object System.Drawing.Size(160,38)
$nextImg.BackColor = [System.Drawing.Color]::FromArgb(2,2,4)
$nextImg.ForeColor = $script:TaC9Yellow
$nextImg.FlatStyle = "Flat"
$nextImg.FlatAppearance.BorderSize = 2
$nextImg.FlatAppearance.BorderColor = $script:TaC9Yellow
$nextImg.FlatAppearance.MouseOverBackColor = [System.Drawing.Color]::FromArgb(30,24,4)
$nextImg.FlatAppearance.MouseDownBackColor = [System.Drawing.Color]::FromArgb(45,34,2)
Set-TaC9ButtonHover $nextImg
$nextImg.Add_Click({ Next-StepImage })
$rightPanel.Controls.Add($nextImg)

$descLabel = New-Object System.Windows.Forms.Label
$descLabel.Text = "Step Description"
$descLabel.Font = New-Object System.Drawing.Font("Segoe UI", 14, [System.Drawing.FontStyle]::Bold)
$descLabel.ForeColor = $script:TaC9Yellow
$descLabel.BackColor = $script:TaC9Panel2
$descLabel.Location = New-Object System.Drawing.Point(25,750)
$descLabel.Anchor = "Top,Left,Right"
$descLabel.Size = New-Object System.Drawing.Size(1040,30)
$rightPanel.Controls.Add($descLabel)

$status = New-Object System.Windows.Forms.TextBox
$status.Multiline = $true
$status.ReadOnly = $true
$status.ScrollBars = "Vertical"
$status.BackColor = $script:TaC9Panel2
$status.ForeColor = $script:TaC9Text
$status.Font = New-Object System.Drawing.Font("Segoe UI", 12)
$status.Location = New-Object System.Drawing.Point(25,785)
$status.Anchor = "Top,Bottom,Left,Right"
$status.Size = New-Object System.Drawing.Size(1040,135)
$status.Text = "DESCRIPTION FOR THIS IMAGE:`r`n`r`nClick a step button on the left."
$rightPanel.Controls.Add($status)

# V9_DOUBLEBUFFER_ISLC_LAYOUT
try {
    foreach ($c in @($form,$leftPanel,$leftShade,$emblemBox,$rightPanel,$stepTitle,$pictureBox,$descLabel,$status)) { Enable-TaC9DoubleBuffer $c }
} catch {}

function Add-Button($text, $x, $y, $action) {
    $btn = New-Object System.Windows.Forms.Button
    $btn.Text = $text
    $btn.Location = New-Object System.Drawing.Point($x,[Math]::Max(22,($y - 320)))
    $btn.Size = New-Object System.Drawing.Size(245,44)
    $btn.Font = New-Object System.Drawing.Font("Segoe UI", 10.5, [System.Drawing.FontStyle]::Bold)
    $btn.BackColor = [System.Drawing.Color]::FromArgb(2,2,4)
    $btn.ForeColor = $script:TaC9Yellow
    $btn.FlatStyle = "Flat"
    $btn.FlatAppearance.BorderSize = 2
    $btn.FlatAppearance.BorderColor = $script:TaC9Yellow
    Set-TaC9ButtonHover $btn
    $btn.Add_Click($action)
    $leftShade.Controls.Add($btn)
}

Add-Button "1. Fresh Open ISLC" 38 350 { Open-ExtractISLC }
Add-Button "2. Auto Detect Config" 305 350 { AutoApplyISLCSettings }

Add-Button "3. Apply 16GB Config" 38 430 { Apply-ISLC16GBConfig }
Add-Button "4. Apply 32GB Config" 305 430 { Apply-ISLC32GBConfig }

Add-Button "5. Apply 64GB Config" 38 510 { Apply-ISLC64GBConfig }
Add-Button "6. Open ISLC" 305 510 { Open-ISLC }

Add-Button "7. Revert Guide" 38 590 { Show-Revert }
Add-Button "Open HTML Guide" 305 590 {
    Set-StepView "HTML Guide" @(
        "02_ISLC_Monitor_Tab.png"
    ) @(
        "WHAT TO DO:`r`n`r`n1. Opens the full ISLC HTML guide.`r`n2. Use it as a backup reference while the app stays open.`r`n3. The app is the main step-by-step launcher."
    )
    Open-Safe $HtmlGuide $false
}

Add-Button "Open Guide Folder" 38 670 {
    Set-StepView "Guide Folder" @(
        "01_ISLC_Extracted_Folder.png"
    ) @(
        "WHAT TO DO:`r`n`r`n1. Opens the extracted guide folder.`r`n2. Use it to find Included Files, images, Text Notes, HTML guide, and launchers.`r`n3. Do not run tools from inside the ZIP preview. Always extract the ZIP first."
    )
    Start-TaC9ExternalTopMost -FilePath "explorer.exe" -ArgumentList "`"$ScriptRoot`"" -FallbackNames @("explorer") | Out-Null
}

Add-Button "Exit" 305 670 { $form.Close() }


function Update-ResponsiveLayout {
    try {
        if ($form -eq $null -or $rightPanel -eq $null) { return }
        $clientW = [int]$form.ClientSize.Width
        $clientH = [int]$form.ClientSize.Height
        if ($clientW -lt 640) { $clientW = 640 }
        if ($clientH -lt 500) { $clientH = 500 }

        # V7: title/header is built into the fullscreen background image.
        # Responsive fix: do not force a 1180px virtual width, because that cut off the right side on lower resolutions.
        $headerH = [Math]::Min(260, [Math]::Max(185, [int]($clientH * 0.22)))
        if ($clientW -lt 900) {
            $leftW = [Math]::Max(245, [Math]::Min(320, [int]($clientW * 0.38)))
        } elseif ($clientW -lt 1280) {
            $leftW = 360
        } else {
            $leftW = 590
        }
        $contentTop = $headerH
        $contentH = [Math]::Max(330, $clientH - $headerH - 8)
        $rightX = $leftW
        $rightW = [Math]::Max(280, $clientW - $rightX - 8)
        $rightH = $contentH

        if ($script:TaC9TopTitleHeader) {
            $script:TaC9TopTitleHeader.Visible = $false
        }
        if ($leftPanel) {
            $leftPanel.Location = New-Object System.Drawing.Point(0,$contentTop)
            $leftPanel.Size = New-Object System.Drawing.Size($leftW,$contentH)
        }
        if ($leftShade) {
            $leftShade.Size = New-Object System.Drawing.Size($leftW,$contentH)
        }
        # Responsive left buttons: 2 columns on wide screens, 1 column on lower resolutions.
        try {
            $btns = @($leftShade.Controls | Where-Object { $_ -is [System.Windows.Forms.Button] })
            if ($leftW -lt 500) {
                $bw = [Math]::Max(205, $leftW - 28)
                for ($i=0; $i -lt $btns.Count; $i++) {
                    $btns[$i].Location = New-Object System.Drawing.Point(14, (20 + ($i * 45)))
                    $btns[$i].Size = New-Object System.Drawing.Size($bw,38)
                    $btns[$i].Font = New-Object System.Drawing.Font("Segoe UI", 8.5, [System.Drawing.FontStyle]::Bold)
                }
            } else {
                $colW = [Math]::Max(245, [int](($leftW - 68) / 2))
                for ($i=0; $i -lt $btns.Count; $i++) {
                    $col = $i % 2; $row = [Math]::Floor($i / 2)
                    $btns[$i].Location = New-Object System.Drawing.Point((24 + ($col * ($colW + 22))), (22 + ($row * 80)))
                    $btns[$i].Size = New-Object System.Drawing.Size($colW,44)
                    $btns[$i].Font = New-Object System.Drawing.Font("Segoe UI", 10.5, [System.Drawing.FontStyle]::Bold)
                }
            }
            try { $leftShade.AutoScroll = $true; $leftShade.AutoScrollMinSize = New-Object System.Drawing.Size($leftW, [Math]::Max($contentH, (70 + ($btns.Count * 48)))) } catch {}
        } catch {}
        # V10_EMBLEM_LAYOUT_BEGIN: keep emblem scalable and locked to the bottom-left empty space.
        try {
            if ($emblemBox -ne $null) {
                $emblemSize = [Math]::Min([Math]::Max(145, [int]($leftW * 0.34)), [Math]::Max(145, [int]($contentH * 0.24)))
                $accentSize = [Math]::Max(110, [int]($emblemSize * 0.72))
                if ($contentH -lt 560) {
                    $emblemBox.Visible = $false
                    if ($emblemBoxAccent -ne $null) { $emblemBoxAccent.Visible = $false }
                } else {
                    $emblemBox.Visible = $true
                    if ($emblemBoxAccent -ne $null) { $emblemBoxAccent.Visible = ($leftW -ge 500) }
                    if ($leftW -lt 500) {
                        $emblemSize = [Math]::Min([Math]::Max(180, [int]($leftW * 0.72)), [Math]::Max(180, [int]($contentH * 0.28)))
                        $emblemX = [Math]::Max(18, [int](($leftW - $emblemSize) / 2))
                    } else {
                        $emblemX = 22
                    }
                    $emblemY = [Math]::Max(395, [int]($contentH - $emblemSize - 18))
                    $emblemBox.Location = New-Object System.Drawing.Point($emblemX, $emblemY)
                    $emblemBox.Size = New-Object System.Drawing.Size($emblemSize, $emblemSize)
                    $emblemBox.SendToBack()
                    if ($emblemBoxAccent -ne $null) {
                        $accentX = [Math]::Min([Math]::Max(22, $emblemX + $emblemSize + 18), [Math]::Max(22, $leftW - $accentSize - 22))
                        $accentY = [Math]::Max(395, [int]($contentH - $accentSize - 34))
                        $emblemBoxAccent.Location = New-Object System.Drawing.Point($accentX, $accentY)
                        $emblemBoxAccent.Size = New-Object System.Drawing.Size($accentSize, $accentSize)
                        $emblemBoxAccent.SendToBack()
                    }
                }
            }
        } catch {}
        # V10_EMBLEM_LAYOUT_END


        $rightPanel.Location = New-Object System.Drawing.Point($rightX,$contentTop)
        $rightPanel.Size = New-Object System.Drawing.Size($rightW,$rightH)

        $pad = if ($rightW -lt 420) { 12 } else { 25 }
        $innerW = [Math]::Max(220, $rightW - ($pad * 2))
        $stepTitle.Location = New-Object System.Drawing.Point($pad,10)
        $stepTitle.Size = New-Object System.Drawing.Size($innerW,34)

        $pictureTop = 50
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
        $availableForPicture = $rightH - $pictureTop - 15 - $buttonH - 15 - $descLabelH - 5 - $preferredDescH - $bottomPad
        $pictureH = [Math]::Max(110, $availableForPicture)
        if ($pictureH -gt [int]($rightH * 0.70)) { $pictureH = [int]($rightH * 0.70) }

        $pictureBox.Location = New-Object System.Drawing.Point($pad,$pictureTop)
        $pictureBox.Size = New-Object System.Drawing.Size($innerW,$pictureH)

        $buttonY = $pictureTop + $pictureH + 15
        $navW = if ($innerW -lt 420) { [Math]::Max(85, [int](($innerW - 20) / 3)) } else { 160 }
        $prevImg.Location = New-Object System.Drawing.Point($pad,$buttonY)
        $prevImg.Size = New-Object System.Drawing.Size($navW,$buttonH)
        $nextImg.Location = New-Object System.Drawing.Point([int]($pad + $innerW - $navW),$buttonY)
        $nextImg.Size = New-Object System.Drawing.Size($navW,$buttonH)
        $counterW = [Math]::Min(300,[Math]::Max(95,[int]($innerW * 0.28)))
        $imageCounter.Location = New-Object System.Drawing.Point([int]($pad + (($innerW - $counterW) / 2)),$buttonY)
        $imageCounter.Size = New-Object System.Drawing.Size($counterW,$buttonH)

        $descY = $buttonY + $buttonH + 15
        $descLabel.Location = New-Object System.Drawing.Point($pad,$descY)
        $descLabel.Size = New-Object System.Drawing.Size($innerW,$descLabelH)
        $statusY = $descY + $descLabelH + 5
        $statusH = [Math]::Max($minDescH, $rightH - $statusY - $bottomPad)
        $status.Location = New-Object System.Drawing.Point($pad,$statusY)
        $status.Size = New-Object System.Drawing.Size($innerW,$statusH)
    } catch {}
}

function Resize-TaC9TopHeaderOnly {
    try { Update-ResponsiveLayout } catch {}
}
$form.Add_Resize({ Resize-TaC9TopHeaderOnly })
Resize-TaC9TopHeaderOnly

Set-StepView "Welcome" @(
    "02_ISLC_Monitor_Tab.png"
) @(
    "WELCOME:`r`n`r`nThis version has dedicated ISLC RAM config buttons.`r`n`r`nRecommended order:`r`n1. Click Fresh Open ISLC. This removes old ISLC leftovers, makes a clean Desktop copy, and opens ISLC only, not the folder.`r`n2. Click the RAM config that matches the system:`r`n   - Apply 16GB Config`r`n   - Apply 32GB Config`r`n   - Apply 64GB Config`r`n3. Let the app apply settings, click Start, and minimize ISLC so it keeps running.`r`n4. Reopen ISLC later to verify settings stayed if needed.`r`n`r`nYou can also use Auto Detect Config if you want the app to pick based on installed RAM."
)

try {
    $form.Add_Shown({
        try { Set-AppToLeftHalf; $form.Activate(); $form.BringToFront(); $form.TopMost = $true } catch {}
        $script:TaC9StartupTopTimer = New-Object System.Windows.Forms.Timer
        $script:TaC9StartupTopTimer.Interval = 2500
        $script:TaC9StartupTopTimer.Add_Tick({ try { $form.TopMost = $false; $this.Stop(); $this.Dispose() } catch {} })
        $script:TaC9StartupTopTimer.Start()
    })
} catch {}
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

# Premium ISLC commands run before the retained guide message loop. Only the
# real ISLC utility (or Explorer for an explicitly requested folder) may show.
function Remove-TaC9PremiumIslcMutableState {
    $removedConfigs = 0
    $removedTasks = 0
    $removedRunValues = 0
    $configRoots = @(
        $ISLCDesktopFolder,
        (Join-Path ([Environment]::GetFolderPath('Desktop')) 'ISLC'),
        (Join-Path $env:LOCALAPPDATA 'Wagnardsoft\ISLC'),
        (Join-Path $env:APPDATA 'Wagnardsoft\ISLC'),
        (Join-Path $env:LOCALAPPDATA 'TaC9\ISLC')
    ) | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_) } | Select-Object -Unique

    foreach ($root in $configRoots) {
        if (-not (Test-Path -LiteralPath $root -PathType Container)) { continue }
        Get-ChildItem -LiteralPath $root -Recurse -File -ErrorAction SilentlyContinue |
            Where-Object { $_.Name -match '(?i)^(config.*\.json|.*\.(ini|cfg|xml))$' } |
            ForEach-Object {
                try {
                    Remove-Item -LiteralPath $_.FullName -Force -ErrorAction Stop
                    $removedConfigs++
                } catch {}
            }
    }

    try {
        Get-ScheduledTask -ErrorAction SilentlyContinue | Where-Object {
            $task = $_
            $actionText = (@($task.Actions) | ForEach-Object { ([string]$_.Execute + ' ' + [string]$_.Arguments) }) -join ' '
            ([string]$task.TaskName -match '(?i)ISLC|Intelligent\s+standby\s+list') -and $actionText -match '(?i)ISLC|Intelligent\s+standby\s+list'
        } | ForEach-Object {
            try {
                Unregister-ScheduledTask -TaskName $_.TaskName -TaskPath $_.TaskPath -Confirm:$false -ErrorAction Stop
                $removedTasks++
            } catch {}
        }
    } catch {}

    foreach ($runPath in @(
        'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run',
        'HKLM:\Software\Microsoft\Windows\CurrentVersion\Run'
    )) {
        try {
            $runKey = Get-ItemProperty -LiteralPath $runPath -ErrorAction Stop
            foreach ($property in $runKey.PSObject.Properties) {
                if ($property.Name -match '^PS' -or [string]$property.Value -notmatch '(?i)ISLC|Intelligent\s+standby\s+list') { continue }
                Remove-ItemProperty -LiteralPath $runPath -Name $property.Name -Force -ErrorAction Stop
                $removedRunValues++
            }
        } catch {}
    }

    return [pscustomobject]@{
        ConfigsRemoved = $removedConfigs
        TasksRemoved = $removedTasks
        RunValuesRemoved = $removedRunValues
    }
}

function Get-TaC9PremiumIslcConfig {
    param([string]$ExePath)
    if ([string]::IsNullOrWhiteSpace($ExePath)) { return $null }
    $path = Join-Path (Split-Path -Parent $ExePath) 'config.json'
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { return $null }
    try { return (Get-Content -LiteralPath $path -Raw -ErrorAction Stop | ConvertFrom-Json) } catch { return $null }
}

function Write-TaC9PremiumIslcConfig {
    param([Parameter(Mandatory)][string]$ExePath, [Parameter(Mandatory)]$Profile)
    $configPath = Join-Path (Split-Path -Parent $ExePath) 'config.json'
    $timer = 0.5
    [void][double]::TryParse(([string]$Profile.Timer).Replace(',', '.'), [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$timer)
    $settings = [ordered]@{
        StandbyListValue = [string]$Profile.ListSize
        FreeMemoryValue = [string]$Profile.FreeMemory
        StartMinimized = $true
        AlwaysOnTop = $false
        CustomTimer = $true
        WantedResolution = [single]$timer
        PollingRateSTR = [string]$Profile.Polling
        ExclusionList = @()
        DarkMode = $false
        HotkeyEnabled = $false
        HotkeyModifiers = 3
        HotkeyVKey = 80
    }
    $temporary = $configPath + '.tac9-' + [guid]::NewGuid().ToString('N')
    try {
        $json = $settings | ConvertTo-Json -Depth 5
        [IO.File]::WriteAllText($temporary, $json, [Text.UTF8Encoding]::new($false))
        Move-Item -LiteralPath $temporary -Destination $configPath -Force
    } finally {
        Remove-Item -LiteralPath $temporary -Force -ErrorAction SilentlyContinue
    }
    return $configPath
}

function Set-TaC9PremiumIslcStartup {
    param([Parameter(Mandatory)][string]$ExePath)
    $taskName = 'Intelligent StandbyList Cleaner'
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent().Name
    $action = New-ScheduledTaskAction -Execute $ExePath -WorkingDirectory (Split-Path -Parent $ExePath)
    $trigger = New-ScheduledTaskTrigger -AtLogOn -User $identity
    $principal = New-ScheduledTaskPrincipal -UserId $identity -LogonType Interactive -RunLevel Highest
    $settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -MultipleInstances IgnoreNew
    Register-ScheduledTask -TaskName $taskName -Action $action -Trigger $trigger -Principal $principal -Settings $settings -Description 'Starts the verified ISLC utility minimized with monitoring enabled.' -Force -ErrorAction Stop | Out-Null
    return $taskName
}

function Get-TaC9PremiumTimerResolutionMs {
    try {
        if (-not ('TaC9PremiumTimerResolution' -as [type])) {
            Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class TaC9PremiumTimerResolution {
    [DllImport("ntdll.dll")]
    public static extern uint NtQueryTimerResolution(out uint minimum, out uint maximum, out uint current);
}
'@ -ErrorAction Stop
        }
        [uint32]$minimum = 0
        [uint32]$maximum = 0
        [uint32]$current = 0
        $status = [TaC9PremiumTimerResolution]::NtQueryTimerResolution([ref]$minimum, [ref]$maximum, [ref]$current)
        if ($status -ne 0) { return $null }
        return ([double]$current / 10000.0)
    } catch { return $null }
}

function Invoke-TaC9PremiumIslcProfile {
    param([Parameter(Mandatory)]$Profile)

    Write-TaC9PremiumChildProgress 16 'Resetting old ISLC state' 'Closing old copies and removing ISLC-owned configuration and duplicate startup entries.'
    $reset = Reset-TaC9ISLCBeforeApply -DeleteConfigs $false
    $clearedBefore = Remove-TaC9PremiumIslcMutableState

    Write-TaC9PremiumChildProgress 34 'Preparing current verified ISLC' 'Replacing stale program files with the newest verified portable tool copy.'
    $prepared = Copy-PreExtractedISLCToDesktop
    if (-not $prepared) { throw 'The current verified ISLC package could not be prepared.' }
    $exe = Find-ISLCExe
    if ([string]::IsNullOrWhiteSpace([string]$exe) -or -not (Test-Path -LiteralPath $exe -PathType Leaf)) {
        throw 'ISLC could not be prepared from the verified current copy.'
    }
    $clearedAfter = Remove-TaC9PremiumIslcMutableState

    Write-TaC9PremiumChildProgress 52 'Applying detected RAM profile' ("Writing {0} MB list, {1} MB free memory, {2} ms timer, and {3} ms polling to a clean ISLC configuration." -f $Profile.ListSize,$Profile.FreeMemory,$Profile.Timer,$Profile.Polling)
    $configPath = Write-TaC9PremiumIslcConfig -ExePath $exe -Profile $Profile
    $taskName = Set-TaC9PremiumIslcStartup -ExePath $exe

    Write-TaC9PremiumChildProgress 74 'Starting ISLC monitoring' 'Launching the verified utility with its built-in minimized auto-start monitoring mode.'
    $launched = Start-Process -FilePath $exe -WorkingDirectory (Split-Path -Parent $exe) -PassThru -ErrorAction Stop
    $running = @()
    $deadline = (Get-Date).AddSeconds(15)
    do {
        Start-Sleep -Milliseconds 250
        $running = @(Get-Process -ErrorAction SilentlyContinue | Where-Object {
            try {
                (Test-TaC9RealISLCProcess $_) -and [string]::Equals([string]$_.Path, [string]$exe, [StringComparison]::OrdinalIgnoreCase)
            } catch { $false }
        })
    } while ($running.Count -eq 0 -and (Get-Date) -lt $deadline)
    if ($running.Count -ne 1) { throw "Fresh ISLC did not leave exactly one verified utility instance running. Count: $($running.Count)" }

    $timerResolution = $null
    $timerDeadline = (Get-Date).AddSeconds(8)
    do {
        Start-Sleep -Milliseconds 250
        $timerResolution = Get-TaC9PremiumTimerResolutionMs
    } while (($null -eq $timerResolution -or $timerResolution -gt 0.51) -and (Get-Date) -lt $timerDeadline)

    Write-TaC9PremiumChildProgress 94 'Verifying and minimizing ISLC' 'Reading back the clean configuration, confirming the active timer, and checking the real utility window state.'
    $saved = Get-TaC9PremiumIslcConfig -ExePath $exe
    if ($null -eq $saved) { throw 'ISLC started, but its clean configuration could not be read back.' }
    $valuesVerified =
        [string]$saved.StandbyListValue -eq [string]$Profile.ListSize -and
        [string]$saved.FreeMemoryValue -eq [string]$Profile.FreeMemory -and
        [string]$saved.PollingRateSTR -eq [string]$Profile.Polling -and
        [math]::Abs(([double]$saved.WantedResolution) - 0.5) -lt 0.00001 -and
        [bool]$saved.CustomTimer -and
        [bool]$saved.StartMinimized
    if (-not $valuesVerified) {
        throw ("ISLC configuration read-back did not match the selected profile: {0} / {1} / {2} / {3}" -f $saved.StandbyListValue,$saved.FreeMemoryValue,$saved.WantedResolution,$saved.PollingRateSTR)
    }

    $minimized = $true
    foreach ($item in $running) {
        try {
            $item.Refresh()
            if ($item.MainWindowHandle -ne [IntPtr]::Zero) {
                [void][TaC9ExternalTopTools]::ShowWindow($item.MainWindowHandle, 6)
                Start-Sleep -Milliseconds 250
            }
        } catch { $minimized = $false }
    }
    $monitoring = $valuesVerified -and $running.Count -eq 1 -and $null -ne $timerResolution -and $timerResolution -le 0.51
    if (-not $monitoring) { throw 'ISLC started with the clean profile, but active 0.5 ms monitoring could not be verified.' }

    return [pscustomobject]@{
        path = [string]$exe
        configPath = [string]$configPath
        ram = [string]$Profile.RamGB
        listSize = [string]$Profile.ListSize
        freeMemory = [string]$Profile.FreeMemory
        timer = [string]$Profile.Timer
        polling = [string]$Profile.Polling
        timerResolutionMs = [double]$timerResolution
        closed = [int]$reset.Closed
        killed = [int]$reset.Killed
        startupRemoved = ([int]$reset.StartupRemoved + [int]$clearedBefore.TasksRemoved + [int]$clearedBefore.RunValuesRemoved + [int]$clearedAfter.TasksRemoved + [int]$clearedAfter.RunValuesRemoved)
        configsRemoved = ([int]$clearedBefore.ConfigsRemoved + [int]$clearedAfter.ConfigsRemoved)
        startupTask = [string]$taskName
        monitoring = [bool]$monitoring
        minimized = [bool]$minimized
        processIds = @($running | ForEach-Object { [int]$_.Id })
    }
}

$script:TaC9PremiumSupportArea = 'ISLC'
$premiumAction = Get-TaC9PremiumAction
if (-not [string]::IsNullOrWhiteSpace($premiumAction)) {
    $exitCode = 0
    $script:TaC9PremiumIslcNotice = ''
    try {
        [void](Read-TaC9PremiumRequest)
        function Show-TopMostYesNo {
            param([string]$Title, [string]$Message)
            Write-TaC9PremiumChildProgress $(if ($premiumAction -eq 'fresh') { 58 } else { 18 }) $Title $Message
            return [System.Windows.Forms.DialogResult]::Yes
        }
        function Show-Info([string]$title, [string]$message) {
            $script:TaC9PremiumIslcNotice = $message
            Write-TaC9PremiumChildProgress 92 $title $message
        }
        function Show-Warn([string]$title, [string]$message) {
            $script:TaC9PremiumIslcNotice = $message
            Write-TaC9PremiumChildProgress 88 $title $message
        }

        Write-TaC9PremiumChildProgress 5 'ISLC engine ready' 'Checking the verified signed utility, saved thresholds, and startup state.'
        switch ($premiumAction) {
            'query-state' {
                $recommended = Get-RecommendedISLCValues
                $exe = Find-ISLCExe
                $saved = Get-TaC9PremiumIslcConfig -ExePath $exe
                $running = $false
                try { $running = @((Get-Process -ErrorAction SilentlyContinue | Where-Object { Test-TaC9RealISLCProcess $_ })).Count -gt 0 } catch {}
                Write-TaC9PremiumResult $true 'ISLC state loaded.' ([pscustomobject]@{
                    ram = [string]$recommended.RamGB
                    listSize = $(if ($null -ne $saved) { [string]$saved.StandbyListValue } else { [string]$recommended.ListSize })
                    freeMemory = $(if ($null -ne $saved) { [string]$saved.FreeMemoryValue } else { [string]$recommended.FreeMemory })
                    timer = $(if ($null -ne $saved) { ([double]$saved.WantedResolution).ToString('0.0000', [Globalization.CultureInfo]::InvariantCulture) } else { [string]$recommended.Timer })
                    polling = $(if ($null -ne $saved) { [string]$saved.PollingRateSTR } else { [string]$recommended.Polling })
                    prepared = (-not [string]::IsNullOrWhiteSpace([string]$exe))
                    running = $running
                    monitoring = ($running -and $null -ne $saved -and [bool]$saved.StartMinimized)
                    path = [string]$exe
                }) 0
            }
            'fresh' {
                $recommended = Get-RecommendedISLCValues
                $data = Invoke-TaC9PremiumIslcProfile -Profile $recommended
                Write-TaC9PremiumResult $true 'Fresh ISLC was reset, configured from detected RAM, started, verified, and minimized.' $data 0
            }
            'auto' {
                $data = Invoke-TaC9PremiumIslcProfile -Profile (Get-RecommendedISLCValues)
                Write-TaC9PremiumResult $true 'The detected RAM profile was applied. ISLC is monitoring and minimized.' $data 0
            }
            '16' {
                $data = Invoke-TaC9PremiumIslcProfile -Profile ([pscustomobject]@{ RamGB='16'; ListSize='14000'; FreeMemory='1024'; Timer='0.5000'; Polling='1000' })
                Write-TaC9PremiumResult $true 'The 16 GB ISLC profile was applied and monitoring was started.' $data 0
            }
            '32' {
                $data = Invoke-TaC9PremiumIslcProfile -Profile ([pscustomobject]@{ RamGB='32'; ListSize='18000'; FreeMemory='15000'; Timer='0.5000'; Polling='1000' })
                Write-TaC9PremiumResult $true 'The 32 GB ISLC profile was applied and monitoring was started.' $data 0
            }
            '64' {
                $data = Invoke-TaC9PremiumIslcProfile -Profile ([pscustomobject]@{ RamGB='64'; ListSize='32768'; FreeMemory='30000'; Timer='0.5000'; Polling='1000' })
                Write-TaC9PremiumResult $true 'The 64 GB ISLC profile was applied and monitoring was started.' $data 0
            }
            'open' {
                Open-ISLC
                Write-TaC9PremiumResult $true 'ISLC was opened in the foreground.' $null 0
            }
            'revert' {
                Write-TaC9PremiumChildProgress 32 'Disabling ISLC startup' 'Stopping current ISLC instances and removing duplicate TaC9 startup entries.'
                $reset = Reset-TaC9ISLCBeforeApply -DeleteConfigs $false
                Write-TaC9PremiumResult $true 'ISLC was stopped and duplicate TaC9 startup entries were removed. Its own startup option can be changed in the real ISLC Settings tab.' ([pscustomobject]@{
                    closed=[int]$reset.Closed
                    killed=[int]$reset.Killed
                    startupRemoved=[int]$reset.StartupRemoved
                }) 0
            }
            'guide' {
                Start-TaC9ExternalTopMost -FilePath 'explorer.exe' -ArgumentList ('"' + $ScriptRoot + '"') -FallbackNames @('explorer') | Out-Null
                Write-TaC9PremiumResult $true 'The current ISLC reference folder was opened.' ([pscustomobject]@{ path=$ScriptRoot }) 0
            }
            default { throw "Unknown ISLC premium action: $premiumAction" }
        }
        Write-TaC9PremiumChildProgress 100 'ISLC operation complete' 'The premium ISLC workspace received the verified engine result.'
    } catch {
        $exitCode = 12
        Write-TaC9PremiumChildProgress 100 'ISLC operation stopped safely' $_.Exception.Message
        Write-TaC9PremiumResult $false $_.Exception.Message $null $exitCode
    }
    exit $exitCode
}
exit 4
[void]$form.ShowDialog()

# V56_EXTERNAL_TOPMOST_ISLC_NO_FOLDER_FRESH_OPEN: launched ISLC/tools/folders are promoted TopMost without minimizing the app. Fresh Open ISLC opens only ISLC, not the folder.



