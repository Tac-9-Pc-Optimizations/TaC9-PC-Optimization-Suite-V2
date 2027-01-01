
$ErrorActionPreference = "Stop"
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
try {
    Add-Type @"
using System;
using System.Runtime.InteropServices;
public static class TaC9ShellIdentity {
    [DllImport("shell32.dll", CharSet = CharSet.Unicode)]
    public static extern int SetCurrentProcessExplicitAppUserModelID(string appID);
}
"@ -ErrorAction SilentlyContinue
    [void][TaC9ShellIdentity]::SetCurrentProcessExplicitAppUserModelID('TaC9.PCOptimizationSuite.Launcher')
} catch {}
try {
Add-Type @"
using System;
using System.Runtime.InteropServices;
public class TaC9LauncherWin32 {
    [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);
    [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr hWnd);
    [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr hWnd, IntPtr hWndInsertAfter, int X, int Y, int cx, int cy, UInt32 uFlags);
    public static readonly IntPtr HWND_TOPMOST = new IntPtr(-1);
    public static readonly IntPtr HWND_NOTOPMOST = new IntPtr(-2);
    public const UInt32 SWP_NOSIZE = 0x0001;
    public const UInt32 SWP_NOMOVE = 0x0002;
    public const UInt32 SWP_SHOWWINDOW = 0x0040;
}
"@ -ErrorAction SilentlyContinue
} catch {}
function Set-TaC9ProcessWindowOnTop {
    param([object]$Process,[int]$TimeoutMs = 4500)
    try {
        if ($null -eq $Process) { return }
        $deadline = [DateTime]::Now.AddMilliseconds($TimeoutMs)
        while ([DateTime]::Now -lt $deadline) {
            try { $Process.Refresh() } catch {}
            $h = [IntPtr]::Zero
            try { $h = [IntPtr]$Process.MainWindowHandle } catch {}
            if ($h -ne [IntPtr]::Zero) {
                [void][TaC9LauncherWin32]::ShowWindow($h, 9)
                [void][TaC9LauncherWin32]::SetWindowPos($h, [TaC9LauncherWin32]::HWND_TOPMOST, 0, 0, 0, 0, ([TaC9LauncherWin32]::SWP_NOMOVE -bor [TaC9LauncherWin32]::SWP_NOSIZE -bor [TaC9LauncherWin32]::SWP_SHOWWINDOW))
                [void][TaC9LauncherWin32]::SetForegroundWindow($h)
                Start-Sleep -Milliseconds 350
                [void][TaC9LauncherWin32]::SetWindowPos($h, [TaC9LauncherWin32]::HWND_NOTOPMOST, 0, 0, 0, 0, ([TaC9LauncherWin32]::SWP_NOMOVE -bor [TaC9LauncherWin32]::SWP_NOSIZE -bor [TaC9LauncherWin32]::SWP_SHOWWINDOW))
                return
            }
            Start-Sleep -Milliseconds 120
        }
    } catch {}
}
function Get-Root {
    try { $p = $MyInvocation.MyCommand.Path; if ($p -and (Test-Path $p)) { return Split-Path -Parent $p } } catch {}
    try { $a = [Environment]::GetCommandLineArgs()[0]; if ($a -and (Test-Path $a)) { return Split-Path -Parent $a } } catch {}
    try { $b = [AppDomain]::CurrentDomain.BaseDirectory; if ($b -and (Test-Path $b)) { return $b.TrimEnd('\') } } catch {}
    return (Get-Location).Path
}
$Root = Get-Root
# TAC9_STABLE_DPAPI_LICENSE_BEGIN
try { Add-Type -AssemblyName System.Security -ErrorAction Stop } catch {}
$script:TaC9LicenseRoot = Join-Path $env:LOCALAPPDATA 'TaC9\License'
$script:TaC9LicenseFile = Join-Path $script:TaC9LicenseRoot 'license.tac9'
$script:TaC9LicenseCache = Join-Path $script:TaC9LicenseRoot 'Cache'
$script:TaC9SessionRoot = Join-Path $script:TaC9LicenseRoot 'Sessions'
$script:TaC9TicketRoot = Join-Path $script:TaC9LicenseRoot 'LaunchTickets'
$script:TaC9LicenseEntropy = [Text.Encoding]::UTF8.GetBytes('TaC9-License-v49')
$script:TaC9OfflineGraceDays = 7

function Initialize-TaC9StableData {
    foreach ($path in @(
        $script:TaC9LicenseRoot,
        $script:TaC9LicenseCache,
        $script:TaC9SessionRoot,
        $script:TaC9TicketRoot,
        (Join-Path $env:LOCALAPPDATA 'TaC9\Settings'),
        (Join-Path $env:ProgramData 'TaC9\V3\Update')
    )) {
        try { New-Item -ItemType Directory -Force -Path $path | Out-Null } catch {}
    }

    $settingsFile = Join-Path $env:LOCALAPPDATA 'TaC9\Settings\settings.json'
    if (-not (Test-Path -LiteralPath $settingsFile -PathType Leaf)) {
        try {
            [pscustomobject]@{
                schema_version = 1
                created_at = (Get-Date).ToString('o')
            } | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $settingsFile -Encoding UTF8 -Force
        } catch {}
    }
}

function Get-TaC9LicenseSha256 {
    param([string]$Text)
    $sha = [Security.Cryptography.SHA256]::Create()
    try {
        return (($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes([string]$Text)) | ForEach-Object { $_.ToString('x2') }) -join '').ToUpperInvariant()
    } finally {
        try { $sha.Dispose() } catch {}
    }
}





function Get-TaC9CachePath {
    param([string]$AppId, [string]$HwidHash)
    Initialize-TaC9StableData
    $safeApp = ([string]$AppId) -replace '[^a-zA-Z0-9_\-]', '_'
    $safeHwid = ([string]$HwidHash) -replace '[^a-zA-Z0-9]', ''
    return Join-Path $script:TaC9LicenseCache "$safeApp`_$safeHwid.json"
}





Initialize-TaC9StableData
# TAC9_STABLE_DPAPI_LICENSE_END

$LicenseFile = $script:TaC9LicenseFile
$Endpoint = "https://example.invalid/tac9/configure-locally"
$Version = "13.0.31.10"

$script:Key = ""
$InstallSavedMarker = Join-Path $script:TaC9LicenseRoot "customer_key_saved.flag"
$script:Status = "Not checked"
$script:Allowed = @()
function Font([float]$s,[System.Drawing.FontStyle]$st=[System.Drawing.FontStyle]::Regular) { try { New-Object Drawing.Font("Segoe UI Semibold",$s,$st) } catch { New-Object Drawing.Font("Segoe UI",$s,$st) } }
function Pt($x,$y){ New-Object Drawing.Point($x,$y) }
function Sz($w,$h){ New-Object Drawing.Size($w,$h) }
$script:TaC9Blue       = [Drawing.Color]::FromArgb(0,174,255)
$script:TaC9Blue2      = [Drawing.Color]::FromArgb(0,95,210)
$script:TaC9BlueDark   = [Drawing.Color]::FromArgb(7,24,54)
$script:TaC9Yellow     = [Drawing.Color]::FromArgb(255,213,45)
$script:TaC9Dark       = [Drawing.Color]::FromArgb(5,8,16)
$script:TaC9Panel      = [Drawing.Color]::FromArgb(6, 12, 28)
$script:TaC9Text       = [Drawing.Color]::FromArgb(255,213,45 )
function BtnStyle($b,$kind){
    try {
        $b.FlatStyle = "Flat"
        $b.Font = Font 9 ([Drawing.FontStyle]::Bold)
        $b.Cursor = [Windows.Forms.Cursors]::Hand
        $b.FlatAppearance.BorderSize = 2
        if ($kind -eq "green") {
            $b.BackColor = $script:TaC9Blue2
            $b.ForeColor = [Drawing.Color]::Gold 
            $b.FlatAppearance.BorderColor = $script:TaC9Yellow
        } elseif ($kind -eq "blue") {
            $b.BackColor = $script:TaC9BlueDark
            $b.ForeColor = $script:TaC9Text
            $b.FlatAppearance.BorderColor = $script:TaC9Blue
        } else {
            $b.BackColor = [Drawing.Color]::FromArgb(35,38,50)
            $b.ForeColor = $script:TaC9Text
            $b.FlatAppearance.BorderColor = $script:TaC9Yellow
        }
    } catch {}
}
function SHA([string]$t){ $sha=[Security.Cryptography.SHA256]::Create(); try{(($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($t))|%{$_.ToString("x2")})-join"").ToUpperInvariant()}finally{$sha.Dispose()} }
function HWID {
    if (-not [string]::IsNullOrWhiteSpace([string]$script:TaC9CachedHwid)) {
        return [string]$script:TaC9CachedHwid
    }

    $parts = New-Object Collections.Generic.List[string]
    try { $parts.Add('MachineGuid=' + (Get-ItemPropertyValue 'HKLM:\SOFTWARE\Microsoft\Cryptography' -Name 'MachineGuid' -ErrorAction Stop)) } catch {}
    try { $parts.Add('UUID=' + ((Get-CimInstance Win32_ComputerSystemProduct -ErrorAction Stop).UUID)) } catch {}
    try { $parts.Add('BIOS=' + ((Get-CimInstance Win32_BIOS -ErrorAction Stop).SerialNumber)) } catch {}
    try { $parts.Add('BOARD=' + ((Get-CimInstance Win32_BaseBoard -ErrorAction Stop).SerialNumber)) } catch {}
    try { $parts.Add('CPU=' + ((Get-CimInstance Win32_Processor -ErrorAction Stop | Select-Object -First 1).ProcessorId)) } catch {}
    try {
        $disk = Get-CimInstance Win32_DiskDrive -ErrorAction Stop | Sort-Object Index | Select-Object -First 1
        if ($disk) { $parts.Add('DISK=' + $disk.SerialNumber) }
    } catch {}
    if ($parts.Count -eq 0) {
        $parts.Add('FallbackComputer=' + $env:COMPUTERNAME)
        $parts.Add('FallbackUser=' + $env:USERNAME)
    }

    $script:TaC9CachedHwid = SHA (($parts | Where-Object { $_ }) -join '|')
    return [string]$script:TaC9CachedHwid
}
function Get-TaC9LauncherSessionDir {
    Initialize-TaC9StableData
    return $script:TaC9SessionRoot
}

function Initialize-UserKeyStorage {
    Initialize-TaC9StableData
}
function Mark-UserKeySaved {
    try {
        $d = Split-Path -Parent $InstallSavedMarker
        New-Item -ItemType Directory -Path $d -Force | Out-Null
        Set-Content -LiteralPath $InstallSavedMarker -Value ((Get-Date).ToString("o")) -Encoding UTF8 -Force
    } catch {}
}
function LoadKey {
    try {
        Initialize-UserKeyStorage
        if (Get-Command Get-TaC9SavedLicenseKey -ErrorAction SilentlyContinue) {
            $script:Key = Get-TaC9SavedLicenseKey -Root $Root
        } elseif (Test-Path $LicenseFile) {
            $o = Get-Content $LicenseFile -Raw | ConvertFrom-Json
            if ($o.license_key) { $script:Key = [string]$o.license_key }
        }
    } catch {}
}
function SaveKey($k) {
    $c = $k.Trim()
    if ($c) {
        if (Get-Command Save-TaC9LicensePersistent -ErrorAction SilentlyContinue) {
            Save-TaC9LicensePersistent -Root $Root -LicenseKey $c
        } else {
            [pscustomobject]@{license_key=$c;saved_at=(Get-Date).ToString("o")} | ConvertTo-Json | Set-Content $LicenseFile -Encoding UTF8
        }
        Mark-UserKeySaved
        $script:Key=$c
    }
}

function Err($e){ try{ if($e.ErrorDetails.Message){$j=$e.ErrorDetails.Message|ConvertFrom-Json; if($j.message){return [string]$j.message}}}catch{}; return $e.Exception.Message }
function Check($app) {
    try {
        if (!$script:Key) { throw "No license key saved. Click Save Key first." }
        $script:Status="Checking license..."; UI; try { [Windows.Forms.Application]::DoEvents() } catch {}
        $hwidNow = HWID
        $body = @{action="check";license_key=$script:Key;hwid_hash=$hwidNow;app_id=$app;launcher_version=$Version} | ConvertTo-Json -Depth 5
        try {
            $r = Invoke-RestMethod -Method Post -Uri $Endpoint -Body $body -ContentType "application/json" -TimeoutSec 20
            if ($r.ok -ne $true) { throw $r.message }
            $script:Allowed=@($r.apps_allowed)
            $script:Status=$r.message
            if (Get-Command Save-TaC9LicensePersistent -ErrorAction SilentlyContinue) { Save-TaC9LicensePersistent -Root $Root -LicenseKey $script:Key }
            if (Get-Command Save-TaC9LicenseOfflineCache -ErrorAction SilentlyContinue) { Save-TaC9LicenseOfflineCache -Root $Root -AppId $app -LicenseKey $script:Key -HwidHash $hwidNow }
            try { [void](New-TaC9LauncherSession -App $app -LicenseKey $script:Key -HwidHash $hwidNow) } catch { throw "License was accepted, but the local app session could not be created: $($_.Exception.Message)" }
            try { [void](New-TaC9LaunchTicket -App $app -LicenseKey $script:Key -HwidHash $hwidNow) } catch { throw }
            UI
            return $true
        } catch {
            if (Get-Command Test-TaC9OfflineLicenseCache -ErrorAction SilentlyContinue) {
                if (Test-TaC9OfflineLicenseCache -AppId $app -LicenseKey $script:Key -HwidHash $hwidNow) {
                    try { [void](New-TaC9LauncherSession -App $app -LicenseKey $script:Key -HwidHash $hwidNow) } catch { throw "Offline license was accepted, but the local app session could not be created: $($_.Exception.Message)" }
                    try { [void](New-TaC9LaunchTicket -App $app -LicenseKey $script:Key -HwidHash $hwidNow) } catch { throw }
                    $script:Status="OFFLINE GRACE"
                    UI
                    [Windows.Forms.MessageBox]::Show("License server/network was unreachable, but this PC has a recent valid license check. Opening with same-PC offline grace.","TaC9 Offline License Grace","OK","Information") | Out-Null
                    return $true
                }
            }
            throw
        }
    } catch {
        $script:Status="BLOCKED"
        UI
        [Windows.Forms.MessageBox]::Show("License check failed:`n`n$(Err $_)","License Blocked","OK","Error")|Out-Null
        return $false
    }
}
function Minimize-TaC9Launcher {
    try {
        if ($script:LauncherForm -ne $null -and -not $script:LauncherForm.IsDisposed) {
            $script:LauncherForm.WindowState = [Windows.Forms.FormWindowState]::Minimized
        }
    } catch {}
}
$script:TaC9OpenAppProcess = $null
$script:TaC9OpenAppName = ""
$script:TaC9AppReturnTimer = New-Object Windows.Forms.Timer
$script:TaC9AppReturnTimer.Interval = 1500
$script:TaC9AppReturnTimer.Add_Tick({
    try {
        if ($script:TaC9OpenAppProcess -ne $null) {
            try { $closed = $script:TaC9OpenAppProcess.HasExited } catch { $closed = $true }
            if ($closed) {
                try { $script:TaC9AppReturnTimer.Stop() } catch {}
                $script:TaC9OpenAppProcess = $null
                if ($script:LauncherForm -ne $null -and -not $script:LauncherForm.IsDisposed) {
                    $script:Status = "READY - previous app closed"
                    UI
                    $script:LauncherForm.WindowState = [Windows.Forms.FormWindowState]::Maximized
                    $script:LauncherForm.Show()
                    $script:LauncherForm.Activate()
                    $script:LauncherForm.BringToFront()
                    try { $script:LauncherForm.TopMost = $true; $script:LauncherForm.TopMost = $false } catch {}
                }
            }
        }
    } catch {}
})
function Watch-TaC9OpenedApp {
    param([object]$Process,[string]$AppName)
    try {
        if ($Process -ne $null) {
            $script:TaC9OpenAppProcess = $Process
            $script:TaC9OpenAppName = $AppName
            $script:TaC9AppReturnTimer.Start()
        }
    } catch {}
}
function Quote-TaC9Arg {
    param([object]$Arg)
    $s = [string]$Arg
    if ($null -eq $s) { return '""' }
    $s = $s -replace '"','\"'
    return '"' + $s + '"'
}
function Join-TaC9Args {
    param([object[]]$Items)
    return (($Items | ForEach-Object { Quote-TaC9Arg $_ }) -join ' ')
}

function Test-TaC9IsAdmin {
    try {
        $id = [Security.Principal.WindowsIdentity]::GetCurrent()
        $p = New-Object Security.Principal.WindowsPrincipal($id)
        return $p.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    } catch { return $false }
}
function Start-TaC9CompiledApp {
    param([string]$TargetExe,[string]$WorkingDir,[string]$AppName,[string]$AppId)
    if (-not (Test-Path -LiteralPath $TargetExe -PathType Leaf)) { throw "Missing compiled app:`n$TargetExe" }
    try {
        return Start-Process -FilePath $TargetExe -WorkingDirectory $WorkingDir -Verb RunAs -PassThru
    } catch {
        throw "$AppName could not be started: $($_.Exception.Message)"
    }
}
function StartApp($app,$name,$rel) {
    if ($script:TaC9LaunchBusy) {
        $script:Status = 'Please wait - an app launch is already in progress.'
        UI
        return
    }

    if ($script:TaC9OpenAppProcess -ne $null) {
        $isOpen = $false
        try { $isOpen = -not $script:TaC9OpenAppProcess.HasExited } catch {}
        if ($isOpen) {
            try {
                $script:TaC9OpenAppProcess.Refresh()
                $handle = [IntPtr]$script:TaC9OpenAppProcess.MainWindowHandle
                if ($handle -ne [IntPtr]::Zero) {
                    [void][TaC9LauncherWin32]::ShowWindow($handle, 9)
                    [void][TaC9LauncherWin32]::SetForegroundWindow($handle)
                }
            } catch {}
            $script:Status = "$($script:TaC9OpenAppName) is already open."
            UI
            return
        }
    }

    $script:TaC9LaunchBusy = $true
    $launchButtons = @($bw,$bg,$bi,$bd)
    try {
        foreach ($button in $launchButtons) {
            if ($button -is [Windows.Forms.Control] -and -not $button.IsDisposed) { $button.Enabled = $false }
        }

        $target = Join-Path $Root $rel
        if (-not (Test-Path -LiteralPath $target -PathType Leaf)) {
            [Windows.Forms.MessageBox]::Show("Missing compiled app:`n$target",'Missing','OK','Error') | Out-Null
            return
        }
        if (-not (Check $app)) { return }

        try {
            $script:Status = "Opening $name..."
            UI
            try { [Windows.Forms.Application]::DoEvents() } catch {}
            $workingDirectory = Split-Path -Parent $target
            $appProcess = Start-TaC9CompiledApp -TargetExe $target -WorkingDir $workingDirectory -AppName $name -AppId $app
            $script:Status = "VALIDATED - $name app started"
            UI
            try { [Windows.Forms.Application]::DoEvents() } catch {}
            try {
                $processForTop = $appProcess
                $topTimer = New-Object Windows.Forms.Timer
                $topTimer.Interval = 180
                $script:TaC9TopTimerTicks = 0
                $topTimer.Add_Tick({
                    try {
                        $script:TaC9TopTimerTicks++
                        if ($processForTop -ne $null) {
                            $processForTop.Refresh()
                            $windowHandle = [IntPtr]$processForTop.MainWindowHandle
                        } else {
                            $windowHandle = [IntPtr]::Zero
                        }
                        if ($windowHandle -ne [IntPtr]::Zero) {
                            [void][TaC9LauncherWin32]::ShowWindow($windowHandle, 9)
                            [void][TaC9LauncherWin32]::SetWindowPos($windowHandle, [TaC9LauncherWin32]::HWND_TOPMOST, 0, 0, 0, 0, ([TaC9LauncherWin32]::SWP_NOMOVE -bor [TaC9LauncherWin32]::SWP_NOSIZE -bor [TaC9LauncherWin32]::SWP_SHOWWINDOW))
                            [void][TaC9LauncherWin32]::SetForegroundWindow($windowHandle)
                            try { $this.Stop(); $this.Dispose() } catch {}
                        } elseif ($script:TaC9TopTimerTicks -gt 35) {
                            try { $this.Stop(); $this.Dispose() } catch {}
                        }
                    } catch {}
                })
                $topTimer.Start()
            } catch {}
            Watch-TaC9OpenedApp -Process $appProcess -AppName $name
            Minimize-TaC9Launcher
        } catch {
            [Windows.Forms.MessageBox]::Show("License was accepted, but $name could not be opened:`n`n$($_.Exception.Message)`n`nRun the TaC9 suite once as administrator and try again.",'TaC9 Launch Error','OK','Error') | Out-Null
        }
    } finally {
        foreach ($button in $launchButtons) {
            try { if ($button -is [Windows.Forms.Control] -and -not $button.IsDisposed) { $button.Enabled = $true } } catch {}
        }
        $script:TaC9LaunchBusy = $false
    }
}
function ShowHWID { $h=HWID; [Windows.Forms.Clipboard]::SetText($h); [Windows.Forms.MessageBox]::Show("HWID copied:`n`n$h","HWID","OK","Information")|Out-Null }
function RequestFile {$h=HWID;$k=([string]$keyBox.Text).Trim();if(!$k){$k=$script:Key};if(!$k){try{$k=[string]((gc (Join-Path $Root "license.tac9") -Raw|ConvertFrom-Json).license_key)}catch{}};$d="";if($k){try{$b=@{action="check";license_key=$k;hwid_hash=$h;app_id="windows"}|ConvertTo-Json;$r=irm -Method Post -Uri $Endpoint -Body $b -ContentType "application/json" -TimeoutSec 20;if($r.ok){$d=[string]$r.customer_discord}}catch{}};$p=Join-Path $Root "TaC9_License_Request.txt";$body=@"
TaC9 License / HWID Request
Discord username: $d
License key: $k
Request type: HWID reset / Renewal / Activation help
Purchased app(s): Windows / GPU / ISLC / Debloat / Bundle
HWID:
$h
Instructions:
Make a Discord ticket and send this file.
"@;$body|Set-Content $p -Encoding UTF8;ii $p;[Windows.Forms.MessageBox]::Show("Created and opened:`n$p")|Out-Null}
function ShowLicenseHelp { Start-Process -FilePath (Join-Path $Root 'Apps\Socials\TaC9 Socials.exe') -WorkingDirectory (Join-Path $Root 'Apps\Socials') | Out-Null }
function Start-TaC9CodConfigInstaller {
    $target = Join-Path $Root 'Apps\COD Config Installer\TaC-_-9s COD Config Installer.exe'
    if (-not (Test-Path -LiteralPath $target -PathType Leaf)) {
        [Windows.Forms.MessageBox]::Show("Missing COD Config Installer:`n$target", "TaC9 COD Config Installer", "OK", "Error") | Out-Null
        return
    }
    try {
        $script:Status = 'Opening COD Config Installer...'
        UI
        try { [Windows.Forms.Application]::DoEvents() } catch {}
        $workingDirectory = Split-Path -Parent $target
        $appProcess = Start-Process -FilePath $target -WorkingDirectory $workingDirectory -PassThru
        $script:Status = 'COD Config Installer started'
        UI
        try { Watch-TaC9OpenedApp -Process $appProcess -AppName 'COD Config Installer' } catch {}
        Minimize-TaC9Launcher
    } catch {
        [Windows.Forms.MessageBox]::Show("COD Config Installer could not be opened:`n`n$($_.Exception.Message)", "TaC9 Launch Error", "OK", "Error") | Out-Null
    }
}
                                                              # TAC9_VERIFIED_TOOL_UPDATER_BEGIN
$script:TaC9ToolUpdaterSchema = 1
$script:TaC9ToolUpdaterUserAgent = 'TaC9-PC-Optimization-Suite/13.0.31.10'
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
    $stream = $null
    $sha = $null
    try {
        $stream = [IO.File]::Open($Path, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::Read)
        $sha = [Security.Cryptography.SHA256]::Create()
        return [BitConverter]::ToString($sha.ComputeHash($stream)).Replace('-', '')
    } finally {
        try { if ($null -ne $sha) { $sha.Dispose() } }
        finally { if ($null -ne $stream) { $stream.Dispose() } }
    }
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
        $script:Status = $Text
        if (Get-Command UI -ErrorAction SilentlyContinue) { UI }
        [Windows.Forms.Application]::DoEvents()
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


# TAC9_SIGNED_MANUAL_UPDATE_BEGIN
$script:TaC9AppVersion = [version]'13.0.31.10'
$script:TaC9UpdatePublicKeyXml = @'
<RSAKeyValue><Modulus>o/eq8qWnibwa1E+DpZdlI3ssXslY18+MgYMM5eRir3M8LG3iD70stzDYEzkyOZggHVdGgb7dH6j3eUAFFpITwqF5ygiSzxQvFji0hZoVFrzjHHwsNSt6Wivbs483gBgRoCbuynjjFWuoknIAoOdwkvNpS5xMNxTJOjSlBEQ/pYpUTLTQZYzBlsMNwpECs2pVO6Atw5/K/Q549vlduww9obNS4YQ4pr2ieVXN6foDJUxPhMnqN3u689+IVePmeixaszjjeNRZCEfKFmGjxtvurdbxhkKiex9y6SUfOvpHLy1l2QodJhZDITYStx1r8AwCAAVSoFRCpnEip3T9Ai6oTk84BbP7RBdlq97rVL1QIJ08wewqHsHmfGLojiAEmC/+K9qhLVVQZ/mmquAi+w6I3+L6HLSOoPK2kz8wADYlSIucYT1RlZfHbd/fR/j6s+dOrUFfiZ6+nmcfjgjEal3L61BqOTdd0d7Fk3ISqZb+9csqNNjVV3XeiZiWu1+P/zH1</Modulus><Exponent>AQAB</Exponent></RSAKeyValue>
'@

function Get-TaC9FileSha256 {
    param([string]$Path)
    $stream = $null
    $sha = $null
    try {
        $stream = [IO.File]::Open($Path, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::Read)
        $sha = [Security.Cryptography.SHA256]::Create()
        return [BitConverter]::ToString($sha.ComputeHash($stream)).Replace('-', '')
    } finally {
        try { if ($null -ne $sha) { $sha.Dispose() } }
        finally { if ($null -ne $stream) { $stream.Dispose() } }
    }
}

function Test-TaC9ManifestSignature {
    param($Manifest)
    try {
        $signedText = '{0}|{1}|{2}|{3}' -f (
            [string]$Manifest.version,
            [string]$Manifest.package_url,
            ([string]$Manifest.sha256).ToUpperInvariant(),
            [string]$Manifest.published_at)
        $data = [Text.Encoding]::UTF8.GetBytes($signedText)
        $signature = [Convert]::FromBase64String([string]$Manifest.signature)
        $rsa = New-Object Security.Cryptography.RSACryptoServiceProvider
        try {
            $rsa.PersistKeyInCsp = $false
            $rsa.FromXmlString($script:TaC9UpdatePublicKeyXml)
            return $rsa.VerifyData($data, 'SHA256', $signature)
        } finally {
            $rsa.Dispose()
        }
    } catch { return $false }
}

function Get-TaC9UpdateChannel {
    $dataRoot = Join-Path $env:ProgramData 'TaC9\V3\Update'
    $channelPath = Join-Path $dataRoot 'channel.json'
    $bundled = Join-Path $Root 'Update\channel.json'

    if (Test-Path -LiteralPath $bundled -PathType Leaf) {
        try {
            $bundledChannel = Get-Content -LiteralPath $bundled -Raw | ConvertFrom-Json
            if (-not [string]::IsNullOrWhiteSpace([string]$bundledChannel.manifest_url)) {
                try {
                    New-Item -ItemType Directory -Force -Path $dataRoot | Out-Null
                    Copy-Item -LiteralPath $bundled -Destination $channelPath -Force
                } catch {}
                return $bundledChannel
            }
        } catch {}
    }

    if (-not (Test-Path -LiteralPath $channelPath -PathType Leaf)) { return $null }
    try { return Get-Content -LiteralPath $channelPath -Raw | ConvertFrom-Json } catch { return $null }
}

function Resolve-TaC9InstalledPackagePath {
    foreach ($candidate in @(
        [Environment]::GetEnvironmentVariable('TAC9_PACKAGE_EXE', 'Process'),
        (Join-Path $env:ProgramFiles 'TaC9\App\TaC-_-9s PC Optimization Suite.exe'),
        (Join-Path $env:ProgramFiles 'TaC9\TaC-_-9s PC Optimization Suite.exe')
    )) {
        if ($candidate -and (Test-Path -LiteralPath $candidate -PathType Leaf)) { return $candidate }
    }
    return $null
}

function Invoke-TaC9UpdateCheck {
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        $channel = Get-TaC9UpdateChannel
        if ($null -eq $channel -or [string]::IsNullOrWhiteSpace([string]$channel.manifest_url)) {
            if (Get-Command Invoke-TaC9ToolUpdateCheck -ErrorAction SilentlyContinue) {
                [void](Invoke-TaC9ToolUpdateCheck -PackageRoot $Root)
            } else {
                [Windows.Forms.MessageBox]::Show(
                    'The signed TaC9 update channel is not published yet. Your app and saved license remain unchanged.',
                    'TaC9 Updates', 'OK', 'Information') | Out-Null
            }
            return
        }

        $manifestUri = [uri]([string]$channel.manifest_url)
        if ($manifestUri.Scheme -ne 'https') { throw 'The update manifest must use HTTPS.' }
        $script:Status = 'Checking for signed update...'
        UI
        [Windows.Forms.Application]::DoEvents()

        $manifestResponse = Invoke-WebRequest -UseBasicParsing -Uri $manifestUri.AbsoluteUri -TimeoutSec 30
        $manifestText = if ($manifestResponse.Content -is [byte[]]) {
            [Text.Encoding]::UTF8.GetString($manifestResponse.Content)
        } else {
            [string]$manifestResponse.Content
        }
        $manifest = $manifestText | ConvertFrom-Json
        foreach ($required in @('version','package_url','sha256','published_at','signature')) {
            if ([string]::IsNullOrWhiteSpace([string]$manifest.$required)) { throw "Manifest field is missing: $required" }
        }
        if (-not (Test-TaC9ManifestSignature -Manifest $manifest)) { throw 'The update manifest signature is invalid.' }

        $remoteVersion = [version]([string]$manifest.version)
        if ($remoteVersion -le $script:TaC9AppVersion) {
            if (Get-Command Invoke-TaC9ToolUpdateCheck -ErrorAction SilentlyContinue) {
                [void](Invoke-TaC9ToolUpdateCheck -PackageRoot $Root)
            } else {
                $script:Status = 'UP TO DATE'
                UI
                [Windows.Forms.MessageBox]::Show(
                    "TaC9 $($script:TaC9AppVersion) is current.",
                    'TaC9 Updates', 'OK', 'Information') | Out-Null
            }
            return
        }

        $packageUri = [uri]([string]$manifest.package_url)
        if ($packageUri.Scheme -ne 'https') { throw 'The update package must use HTTPS.' }
        $answer = [Windows.Forms.MessageBox]::Show(
            "TaC9 $remoteVersion is available.`r`n`r`nDownload, verify, and install it now? Your license, app settings, saved tool settings, and TaC9 NVIDIA profile will be preserved.",
            'TaC9 Update Available',
            [Windows.Forms.MessageBoxButtons]::YesNo,
            [Windows.Forms.MessageBoxIcon]::Question)
        if ($answer -ne [Windows.Forms.DialogResult]::Yes) {
            $script:Status = 'Update postponed'
            UI
            return
        }

        $updateRoot = Join-Path $env:ProgramData 'TaC9\V3\Update\Staging'
        New-Item -ItemType Directory -Force -Path $updateRoot | Out-Null
        $staged = Join-Path $updateRoot ("TaC9-$remoteVersion.exe")
        $script:Status = "Downloading TaC9 $remoteVersion..."
        UI
        [Windows.Forms.Application]::DoEvents()
        Invoke-WebRequest -UseBasicParsing -Uri $packageUri.AbsoluteUri -OutFile $staged -TimeoutSec 900

        $actualHash = Get-TaC9FileSha256 $staged
        $expectedHash = ([string]$manifest.sha256).ToUpperInvariant()
        if ($actualHash -ne $expectedHash) {
            Remove-Item -LiteralPath $staged -Force -ErrorAction SilentlyContinue
            throw 'The downloaded update hash does not match the signed manifest.'
        }

        $verify = Start-Process -FilePath $staged -ArgumentList '--verify' -WindowStyle Hidden -PassThru -Wait
        if ($verify.ExitCode -ne 0) {
            Remove-Item -LiteralPath $staged -Force -ErrorAction SilentlyContinue
            throw 'The downloaded TaC9 package failed its internal authentication check.'
        }

        $target = Resolve-TaC9InstalledPackagePath
        if ([string]::IsNullOrWhiteSpace($target)) { throw 'The installed TaC9 package path could not be found.' }
        $helper = Join-Path $Root 'Update\TaC9 Update Helper.exe'
        if (-not (Test-Path -LiteralPath $helper -PathType Leaf)) { throw 'The compiled TaC9 update helper is missing.' }

        $outerPid = 0
        try { $outerPid = [int][Environment]::GetEnvironmentVariable('TAC9_PACKAGE_PID', 'Process') } catch {}
        $arguments = @(
            '-Target', ('"' + $target + '"'),
            '-Package', ('"' + $staged + '"'),
            '-ExpectedHash', $expectedHash,
            '-ParentPid', $PID,
            '-OuterPid', $outerPid
        ) -join ' '
        Start-Process -FilePath $helper -ArgumentList $arguments -Verb RunAs -WorkingDirectory (Split-Path -Parent $helper) | Out-Null
        $script:Status = 'Update verified; installing...'
        UI
        $form.Close()
    } catch {
        $script:Status = 'UPDATE FAILED'
        UI
        [Windows.Forms.MessageBox]::Show(
            "TaC9 update failed safely. The installed app was not replaced.`r`n`r`n$($_.Exception.Message)",
            'TaC9 Update Failed', 'OK', 'Error') | Out-Null
    }
}
# TAC9_SIGNED_MANUAL_UPDATE_END


# TaC-_-9s Main Launcher - Read Only System Info Dashboard
# Stable visual layer: original background quality, darker text panels, fixed visible buttons.
# This file is loaded by TaC9 Launcher.exe.

function Start-TaC9WallpaperOnceOnLauncherOpen {
    try {
        if ($script:TaC9WallpaperOnceStarted) { return }
        $script:TaC9WallpaperOnceStarted = $true
        $marker = Join-Path $env:LOCALAPPDATA 'TaC9\wallpaper_applied_once.flag'
        if (Test-Path -LiteralPath $marker -PathType Leaf) { return }
        $appRoot = if ([string]::IsNullOrWhiteSpace($Root)) { $PSScriptRoot } else { $Root }
        if ([string]::IsNullOrWhiteSpace($appRoot)) { return }
        $helper = Join-Path $appRoot 'Apps\Wallpaper\TaC9 Wallpaper.exe'
        if (-not (Test-Path -LiteralPath $helper -PathType Leaf)) { return }
        Start-Process -FilePath $helper -WorkingDirectory (Split-Path -Parent $helper) -WindowStyle Hidden | Out-Null
    } catch {}
}

Start-TaC9WallpaperOnceOnLauncherOpen

function Get-TaC9ShortText {
    param([string]$Text,[int]$Max=70)
    try {
        $t = ([string]$Text -replace '\s+',' ').Trim()
        if ($t.Length -gt $Max) { return $t.Substring(0,$Max-3) + '...' }
        return $t
    } catch { return [string]$Text }
}
function Get-TaC9SafeValue {
    param([scriptblock]$Script,[string]$Fallback='N/A')
    try {
        $v = & $Script
        if ($null -eq $v) { return $Fallback }
        $s = ([string]$v).Trim()
        if ([string]::IsNullOrWhiteSpace($s)) { return $Fallback }
        return $s
    } catch { return $Fallback }
}
function Get-TaC9SystemDashboardText {
    if (@($script:TaC9SystemDashboardTextCache).Count -eq 4) {
        return @($script:TaC9SystemDashboardTextCache)
    }

    $admin = Get-TaC9SafeValue { if (Test-TaC9IsAdmin) { 'Yes' } else { 'No' } } 'N/A'
    $windows = 'Windows N/A'
    try {
        $currentVersion = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion' -ErrorAction Stop
        $product = [string]$currentVersion.ProductName
        $build = [string]$currentVersion.CurrentBuildNumber
        $ubr = if ($null -ne $currentVersion.UBR) { '.' + [string]$currentVersion.UBR } else { '' }
        if ($product -and $build) { $windows = "$product Build $build$ubr" }
    } catch {
        try {
            $osObject = Get-CimInstance Win32_OperatingSystem -ErrorAction Stop
            if ($osObject) { $windows = "$($osObject.Caption) Build $($osObject.BuildNumber)" }
        } catch {}
    }

    $cpu = Get-TaC9SafeValue {
        (Get-ItemPropertyValue 'HKLM:\HARDWARE\DESCRIPTION\System\CentralProcessor\0' -Name 'ProcessorNameString' -ErrorAction Stop)
    } ''
    if ([string]::IsNullOrWhiteSpace($cpu)) {
        $cpu = Get-TaC9SafeValue { (Get-CimInstance Win32_Processor -ErrorAction Stop | Select-Object -First 1).Name } 'CPU N/A'
    }
    $cpu = Get-TaC9ShortText ($cpu -replace '\(R\)|\(TM\)|CPU|Processor','') 42

    $videoControllers = @()
    try {
        $videoControllers = @(Get-CimInstance Win32_VideoController -ErrorAction Stop)
    } catch {}
    $graphics = @($videoControllers | Where-Object { $_.Name -and $_.Name -notmatch 'Microsoft Basic|Remote Display' } | Sort-Object @{Expression={if($_.Name -match 'NVIDIA|RTX|GTX|GeForce'){0}else{1}}} | Select-Object -First 1)
    $gpu = if ($graphics.Count -gt 0) { [string]$graphics[0].Name } else { 'GPU N/A' }
    $gpu = Get-TaC9ShortText ($gpu -replace 'NVIDIA GeForce ','') 42

    $ram = Get-TaC9SafeValue {
        $bytes = (Get-CimInstance Win32_PhysicalMemory -ErrorAction Stop | Measure-Object Capacity -Sum).Sum
        if ($bytes) { [string]([int][Math]::Round($bytes / 1GB)) + 'GB' } else { $null }
    } 'RAM N/A'
    $secureBoot = Get-TaC9SafeValue { if (Confirm-SecureBootUEFI -ErrorAction Stop) { 'On' } else { 'Off' } } 'N/A'
    $tpm = Get-TaC9SafeValue {
        $tpmObject = Get-Tpm -ErrorAction Stop
        if ($tpmObject.TpmPresent -and $tpmObject.TpmReady) { 'Ready' } elseif ($tpmObject.TpmPresent) { 'Present' } else { 'Not Found' }
    } 'N/A'
    $bitlocker = Get-TaC9SafeValue {
        $volume = Get-BitLockerVolume -MountPoint $env:SystemDrive -ErrorAction Stop
        if ($volume.ProtectionStatus -eq 'On') { 'On' } else { 'Off' }
    } 'N/A'
    $display = Get-TaC9SafeValue {
        $controller = @($videoControllers | Where-Object { $_.CurrentHorizontalResolution -gt 0 -and $_.CurrentVerticalResolution -gt 0 } | Select-Object -First 1)
        if ($controller.Count -gt 0) {
            $refresh = if ($controller[0].CurrentRefreshRate) { " @ $($controller[0].CurrentRefreshRate)Hz" } else { '' }
            "$($controller[0].CurrentHorizontalResolution)x$($controller[0].CurrentVerticalResolution)$refresh"
        } else {
            $screen = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
            "$($screen.Width)x$($screen.Height)"
        }
    } 'Display N/A'
    $monitors = Get-TaC9SafeValue { [string]([System.Windows.Forms.Screen]::AllScreens.Count) + ' display(s)' } 'N/A'
    $power = Get-TaC9SafeValue {
        $powerText = (& powercfg.exe /GETACTIVESCHEME 2>$null) -join ' '
        if ($powerText -match '\(([^\)]+)\)') { $matches[1] } else { $powerText }
    } 'Power N/A'
    $power = Get-TaC9ShortText $power 38

    $script:TaC9SystemDashboardTextCache = @(
        "System: $(Get-TaC9ShortText $windows 48) | Admin: $admin",
        "Hardware: CPU $cpu | GPU $gpu | RAM $ram",
        "Security: Secure Boot $secureBoot | TPM $tpm | BitLocker $bitlocker",
        "Display/Power: $display | $monitors | $power"
    )
    return @($script:TaC9SystemDashboardTextCache)
}

function Get-TaC9AllControlsFinal {
    param($RootControl)
    $list = New-Object System.Collections.Generic.List[object]
    function Add-Ctrl([object]$c) {
        try {
            if ($null -eq $c) { return }
            $list.Add($c) | Out-Null
            foreach ($child in $c.Controls) { Add-Ctrl $child }
        } catch {}
    }
    Add-Ctrl $RootControl
    return $list
}
function Enable-TaC9DoubleBufferFinal {
    param($Control)
    try {
        if ($null -eq $Control) { return }
        $p = $Control.GetType().GetProperty('DoubleBuffered', [Reflection.BindingFlags] 'Instance,NonPublic')
        if ($p -ne $null) { $p.SetValue($Control, $true, $null) }
    } catch {}
}
function Get-TaC9ImageNoLockFinal {
    param([string]$Path)
    try {
        if ([string]::IsNullOrWhiteSpace($Path) -or -not (Test-Path -LiteralPath $Path -PathType Leaf)) { return $null }
        $bytes = [System.IO.File]::ReadAllBytes($Path)
        $ms = New-Object System.IO.MemoryStream(,$bytes)
        try {
            $tmp = [Drawing.Image]::FromStream($ms)
            $clone = New-Object Drawing.Bitmap $tmp
            $tmp.Dispose()
            return $clone
        } finally {
            $ms.Dispose()
        }
    } catch { return $null }
}
function Get-TaC9LauncherEmblemImageFinal {
    try {
        if ($script:TaC9LauncherEmblemImageFinal -ne $null) { return $script:TaC9LauncherEmblemImageFinal }
        $emblemCandidates = @(
            (Join-Path $Root 'Assets\TaC9_Emblem.png'),
            (Join-Path $Root 'Assets\TaC9_Opti_App_Transparent.png'),
            (Join-Path $Root 'Apps\Windows\Assets\TaC9_Emblem.png')
        )
        $emblemPath = $emblemCandidates | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
        if ($emblemPath) { $script:TaC9LauncherEmblemImageFinal = Get-TaC9ImageNoLockFinal $emblemPath }
        return $script:TaC9LauncherEmblemImageFinal
    } catch { return $null }
}
function Ensure-TaC9LauncherCornerEmblemsFinal {
    param($Form)
    try {
        if ($Form -eq $null) { return }
        $img = Get-TaC9LauncherEmblemImageFinal
        if ($img -eq $null) { return }

        $cornerSpecs = @(
            @{ Var = 'TaC9TopLeftCornerEmblemFinal'; Name = 'TaC9TopLeftCornerEmblem' },
            @{ Var = 'TaC9TopRightCornerEmblemFinal'; Name = 'TaC9TopRightCornerEmblem' },
            @{ Var = 'TaC9LeftCornerEmblemFinal'; Name = 'TaC9BottomLeftCornerEmblem' },
            @{ Var = 'TaC9RightCornerEmblemFinal'; Name = 'TaC9BottomRightCornerEmblem' }
        )
        foreach ($spec in $cornerSpecs) {
            $existing = Get-Variable -Name $spec.Var -Scope Script -ValueOnly -ErrorAction SilentlyContinue
            if ($existing -eq $null -or $existing.IsDisposed) {
                $pb = New-Object Windows.Forms.PictureBox
                $pb.Name = $spec.Name
                $pb.SizeMode = [Windows.Forms.PictureBoxSizeMode]::Zoom
                $pb.BackColor = [Drawing.Color]::Transparent
                $pb.Image = $img
                Set-Variable -Name $spec.Var -Scope Script -Value $pb
                $Form.Controls.Add($pb)
            }
        }

        $clientW = [Math]::Max(520, [int]$Form.ClientSize.Width)
        $clientH = [Math]::Max(560, [int]$Form.ClientSize.Height)
        $size = [int]([Math]::Min([Math]::Min($clientW * 0.165, $clientH * 0.30), 440))
        $size = [Math]::Max(220, $size)
        $topSize = [int]([Math]::Min([Math]::Min($clientW * 0.115, $clientH * 0.22), 280))
        $topSize = [Math]::Max(150, $topSize)
        $bottomReserve = 108
        $sideMargin = [int]([Math]::Max(40, [Math]::Min(130, $clientW * 0.045)))
        $topMargin = [int]([Math]::Max(42, [Math]::Min(92, $clientH * 0.055)))
        $top = [int]([Math]::Max(430, $clientH - $size - $bottomReserve))

        foreach ($pb in @($script:TaC9TopLeftCornerEmblemFinal,$script:TaC9TopRightCornerEmblemFinal)) {
            if ($pb -eq $null) { continue }
            $pb.Size = New-Object Drawing.Size($topSize,$topSize)
            $pb.Visible = $true
        }
        foreach ($pb in @($script:TaC9LeftCornerEmblemFinal,$script:TaC9RightCornerEmblemFinal)) {
            if ($pb -eq $null) { continue }
            $pb.Size = New-Object Drawing.Size($size,$size)
            $pb.Visible = $true
        }
        $script:TaC9TopLeftCornerEmblemFinal.Location = New-Object Drawing.Point($sideMargin,$topMargin)
        $script:TaC9TopRightCornerEmblemFinal.Location = New-Object Drawing.Point(($clientW - $topSize - $sideMargin),$topMargin)
        $script:TaC9LeftCornerEmblemFinal.Location = New-Object Drawing.Point($sideMargin,$top)
        $script:TaC9RightCornerEmblemFinal.Location = New-Object Drawing.Point(($clientW - $size - $sideMargin),$top)
        foreach ($pb in @($script:TaC9TopLeftCornerEmblemFinal,$script:TaC9TopRightCornerEmblemFinal,$script:TaC9LeftCornerEmblemFinal,$script:TaC9RightCornerEmblemFinal)) {
            try { $pb.SendToBack() } catch {}
        }
    } catch {}
}
function Get-TaC9FontFinal {
    param([single]$Size,[System.Drawing.FontStyle]$Style=[System.Drawing.FontStyle]::Bold)
    if ($script:TaC9FontCacheFinal -eq $null) { $script:TaC9FontCacheFinal = @{} }
    $key = ('{0:0.00}|{1}' -f $Size,[int]$Style)
    if (-not $script:TaC9FontCacheFinal.ContainsKey($key)) {
        try { $script:TaC9FontCacheFinal[$key] = New-Object Drawing.Font('Segoe UI Semibold',$Size,$Style,[Drawing.GraphicsUnit]::Point) }
        catch { $script:TaC9FontCacheFinal[$key] = New-Object Drawing.Font('Segoe UI',$Size,$Style,[Drawing.GraphicsUnit]::Point) }
    }
    return $script:TaC9FontCacheFinal[$key]
}
function Set-TaC9LauncherBackgroundFinal {
    try {
        $frm = $script:LauncherForm
        if ($frm -eq $null) { $frm = $form }
        if ($frm -eq $null) { return }
        $bgCandidates = @(
            (Join-Path $Root 'Assets\Correct_TaC9_Background.png'),
            (Join-Path $Root 'Assets\Customer_Background.png'),
            (Join-Path $Root 'Assets\TaC9_Background.png'),
            (Join-Path $Root 'Assets\background.png')
        )
        $bgPath = $bgCandidates | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
        if ($bgPath) {
            if ($script:TaC9FinalLauncherBg -eq $null) { $script:TaC9FinalLauncherBg = [Drawing.Image]::FromFile($bgPath) }
            $frm.BackgroundImage = $script:TaC9FinalLauncherBg
            $frm.BackgroundImageLayout = [Windows.Forms.ImageLayout]::Stretch
            $frm.BackColor = [Drawing.Color]::FromArgb(6,7,10)
        }
        try { $frm.SetStyle([Windows.Forms.ControlStyles]::OptimizedDoubleBuffer -bor [Windows.Forms.ControlStyles]::AllPaintingInWmPaint -bor [Windows.Forms.ControlStyles]::UserPaint, $true) } catch {}
        Enable-TaC9DoubleBufferFinal $frm
    } catch {}
}
function Set-TaC9PanelDarkFinal {
    param($Panel,[int]$Border=1)
    try {
        if ($null -eq $Panel) { return }
        $Panel.BackgroundImage = $null
        try { $Panel.SetStyle([Windows.Forms.ControlStyles]::SupportsTransparentBackColor -bor [Windows.Forms.ControlStyles]::OptimizedDoubleBuffer -bor [Windows.Forms.ControlStyles]::AllPaintingInWmPaint, $true) } catch {}
        $Panel.BackColor = [Drawing.Color]::FromArgb(176,3,4,6)
        try { $Panel.BorderStyle = 'FixedSingle' } catch {}
        Enable-TaC9DoubleBufferFinal $Panel
    } catch {}
}
function Set-TaC9LabelFinal {
    param($Label, [single]$Size = 10.0)
    try {
        if ($null -eq $Label) { return }
        $Label.ForeColor = [Drawing.Color]::FromArgb(255,202,28)
        try { $Label.BackColor = [Drawing.Color]::Transparent } catch { $Label.BackColor = [Drawing.Color]::FromArgb(10,12,18) }
        $Label.Font = Get-TaC9FontFinal $Size ([Drawing.FontStyle]::Bold)
        try { $Label.UseCompatibleTextRendering = $false } catch {}
        try { $Label.AutoEllipsis = $true } catch {}
    } catch {}
}
function Set-TaC9TextboxFinal {
    param($Box)
    try {
        if ($null -eq $Box) { return }
        $Box.ForeColor = [Drawing.Color]::FromArgb(238,241,247)
        $Box.BackColor = [Drawing.Color]::FromArgb(8,10,15)
        $Box.Font = Get-TaC9FontFinal 11.0 ([Drawing.FontStyle]::Bold)
        try { $Box.BorderStyle = 'FixedSingle' } catch {}
        $Box.Visible = $true
        $Box.BringToFront()
    } catch {}
}
function Set-TaC9ButtonFinal {
    param($Button, [single]$Size = 11.4)
    try {
        if ($null -eq $Button) { return }
        $Button.FlatStyle = 'Flat'
        $Button.UseVisualStyleBackColor = $false
        $Button.BackColor = [Drawing.Color]::FromArgb(3,5,9)
        $Button.ForeColor = [Drawing.Color]::FromArgb(255,202,28)
        $Button.Font = Get-TaC9FontFinal $Size ([Drawing.FontStyle]::Bold)
        $Button.FlatAppearance.BorderColor = [Drawing.Color]::FromArgb(255,202,28)
        $Button.FlatAppearance.BorderSize = 2
        $Button.FlatAppearance.MouseOverBackColor = [Drawing.Color]::FromArgb(2,10,24)
        $Button.FlatAppearance.MouseDownBackColor = [Drawing.Color]::FromArgb(2,14,34)
        $Button.BackgroundImage = $null
        $Button.Image = $null
        $Button.TextAlign = [Drawing.ContentAlignment]::MiddleCenter
        $Button.Padding = New-Object Windows.Forms.Padding(0,0,0,0)
        $Button.Visible = $true
        $Button.BringToFront()
    } catch {}
}
function Get-TaC9VarValueFinal {
    param([string]$Name)
    try { return (Get-Variable -Name $Name -ValueOnly -ErrorAction SilentlyContinue) } catch { return $null }
}
function Get-TaC9OpenButtonsFinal {
    $buttons = @()
    foreach ($n in @('bw','bg','bi','bd','bc','h')) {
        try {
            $v = Get-TaC9VarValueFinal $n
            if ($v -ne $null -and $v -is [Windows.Forms.Button]) { $buttons += $v }
        } catch {}
    }
    if ($buttons.Count -eq 0) {
        try {
            $frm = $script:LauncherForm; if ($frm -eq $null) { $frm = $form }
            foreach ($c in (Get-TaC9AllControlsFinal $frm)) {
                if ($c -is [Windows.Forms.Button] -and ([string]$c.Text -match 'Open Windows App|Open GPU App|Open ISLC App|Open Debloat App|Open COD Config Installer|TaC-_-9\+FPS Socials')) { $buttons += $c }
            }
        } catch {}
    }
    return $buttons
}
function Get-TaC9OrderedOpenButtonsFinal {
    param($Buttons)
    $ordered = @()
    foreach ($pattern in @('Windows','GPU','ISLC','Debloat','COD Config','Socials')) {
        try {
            $match = @($Buttons | Where-Object { $_ -ne $null -and [string]$_.Text -match $pattern } | Select-Object -First 1)
            if ($match.Count -gt 0 -and ($ordered -notcontains $match[0])) { $ordered += $match[0] }
        } catch {}
    }
    foreach ($b in $Buttons) {
        try { if ($b -ne $null -and ($ordered -notcontains $b)) { $ordered += $b } } catch {}
    }
    return $ordered
}
function Get-TaC9ControlHelpTextFinal {
    param($Control)
    try {
        $txt = [string]$Control.Text
        if ($txt -match 'Windows') { return 'Windows App: power plan, services, cleanup, privacy, and performance settings.' }
        if ($txt -match 'GPU') { return 'GPU App: driver cleanup/setup, NVCleanstall, DDU, and NVIDIA profile guide.' }
        if ($txt -match 'ISLC') { return 'ISLC App: standby memory cleaner setup for smoother gameplay.' }
        if ($txt -match 'Debloat') { return 'Debloat App: review selectable apps and remove only what you choose.' }
        if ($txt -match 'COD Config') { return 'COD Config Installer: back up and install the TaC9 player config, then safely clear the selected shader cache.' }
        if ($txt -match 'Socials') { return 'Socials: official TaC-_-9 links and support.' }
        if ($txt -match 'Save Key') { return 'Save the pasted license key, then open your purchased apps.' }
        if ($txt -match 'Show HWID') { return 'Show this PC hardware ID for license help.' }
        if ($txt -match 'Clear Key') { return 'Remove the saved key so a new key can be entered.' }
        if ($txt -match 'Create License Request') { return 'Create the license request file for support.' }
        return ''
    } catch { return '' }
}
function Set-TaC9AppHelpTextFinal {
    param([string]$Text = '')
    try {
        if ($script:TaC9AppHelpLabel -eq $null -or $script:TaC9AppHelpLabel.IsDisposed) { return }
        if ([string]::IsNullOrWhiteSpace($Text)) { $Text = 'Choose an app below. Hover over any button for a quick description.' }
        $script:TaC9AppHelpLabel.Text = $Text
    } catch {}
}
function Ensure-TaC9AppHelpLabelFinal {
    param($Panel)
    try {
        if ($Panel -eq $null) { return $null }
        if ($script:TaC9AppHelpLabel -ne $null -and -not $script:TaC9AppHelpLabel.IsDisposed) { return $script:TaC9AppHelpLabel }
        foreach ($c in $Panel.Controls) {
            try {
                if ($c -is [Windows.Forms.Label] -and [string]$c.Name -eq 'TaC9AppHelpLabel') {
                    $script:TaC9AppHelpLabel = $c
                    return $c
                }
            } catch {}
        }
        $label = New-Object Windows.Forms.Label
        $label.Name = 'TaC9AppHelpLabel'
        $label.AutoSize = $false
        $label.TextAlign = [Drawing.ContentAlignment]::MiddleCenter
        $label.ForeColor = [Drawing.Color]::FromArgb(214,222,236)
        try { $label.BackColor = [Drawing.Color]::Transparent } catch { $label.BackColor = [Drawing.Color]::FromArgb(10,12,18) }
        $label.Font = Get-TaC9FontFinal 9.2 ([Drawing.FontStyle]::Regular)
        $label.AutoEllipsis = $true
        $Panel.Controls.Add($label)
        $script:TaC9AppHelpLabel = $label
        Set-TaC9AppHelpTextFinal
        return $label
    } catch { return $null }
}
function Set-TaC9ControlHelpFinal {
    param($Control,[string]$HelpText,[bool]$UseHelpStrip=$false)
    try {
        if ($Control -eq $null -or [string]::IsNullOrWhiteSpace($HelpText)) { return }
        if ($script:TaC9ToolTipFinal -eq $null) {
            $script:TaC9ToolTipFinal = New-Object Windows.Forms.ToolTip
            $script:TaC9ToolTipFinal.InitialDelay = 350
            $script:TaC9ToolTipFinal.ReshowDelay = 100
            $script:TaC9ToolTipFinal.AutoPopDelay = 8000
            $script:TaC9ToolTipFinal.ShowAlways = $true
        }
        $Control.AccessibleDescription = $HelpText
        try { $script:TaC9ToolTipFinal.SetToolTip($Control, $HelpText) } catch {}
        if ($UseHelpStrip) {
            if ($script:TaC9HelpHookedControls -eq $null) { $script:TaC9HelpHookedControls = @{} }
            $key = [string]$Control.GetHashCode()
            if (-not $script:TaC9HelpHookedControls.ContainsKey($key)) {
                $script:TaC9HelpHookedControls[$key] = $true
                $Control.Add_MouseEnter({ try { Set-TaC9AppHelpTextFinal ([string]$this.AccessibleDescription) } catch {} })
                $Control.Add_GotFocus({ try { Set-TaC9AppHelpTextFinal ([string]$this.AccessibleDescription) } catch {} })
                $Control.Add_MouseLeave({ try { Set-TaC9AppHelpTextFinal } catch {} })
            }
        }
    } catch {}
}
function Get-TaC9LauncherButtonLayoutFinal {
    param($Form,[int]$Count=6)
    try {
        $clientW = [Math]::Max(520, [int]$Form.ClientSize.Width)
        $clientH = [Math]::Max(560, [int]$Form.ClientSize.Height)
        $single = ($clientW -lt 920)
        $pad = 18
        $gap = 12
        $buttonH = 42
        $helpH = 42
        $buttonTop = $pad + $helpH + $gap
        if ($single) {
            $panelW = [Math]::Min([Math]::Max(420, $clientW - 36), 620)
            $fullW = [Math]::Max(320, $panelW - ($pad * 2))
            $panelH = ($pad * 2) + $helpH + $gap + ([Math]::Max(1,$Count) * $buttonH) + ([Math]::Max(0,$Count - 1) * $gap)
        } else {
            $panelW = [Math]::Min(820, [Math]::Max(680, [int]($clientW * 0.42)))
            $fullW = $panelW - ($pad * 2)
            $cellW = [int](($fullW - $gap) / 2)
            $panelH = ($pad * 2) + $helpH + $gap + (3 * $buttonH) + (2 * $gap)
        }
        $preferredTop = [int]($clientH * 0.66)
        $clearTop = if ($single) { [int]($clientH * 0.61) } else { [Math]::Max(705, [int]($clientH * 0.63)) }
        $maxTop = [Math]::Max(360, $clientH - $panelH - 126)
        $top = [Math]::Min([Math]::Max($preferredTop, $clearTop), $maxTop)
        return [pscustomobject]@{
            Single = $single
            PanelW = [int]$panelW
            PanelH = [int]$panelH
            Left = [int](($clientW - $panelW) / 2)
            Top = [int]$top
            Pad = [int]$pad
            Gap = [int]$gap
            ButtonH = [int]$buttonH
            HelpH = [int]$helpH
            ButtonTop = [int]$buttonTop
            FullW = [int]$fullW
            CellW = [int]$(if ($single) { $fullW } else { $cellW })
        }
    } catch { return $null }
}
function Set-TaC9TopInfoLayoutFinal {
    param($Form)
    try {
        if ($Form -eq $null) { return }
        $clientW = [Math]::Max(720, [int]$Form.ClientSize.Width)
        $clientH = [Math]::Max(560, [int]$Form.ClientSize.Height)
        $left = [int]([Math]::Max(28, [Math]::Min(42, $clientW * 0.018)))
        $rightPad = $left
        $keyTop = [int]([Math]::Min([Math]::Max(470, $clientH * 0.455), $clientH - 420))
        if ($clientH -lt 920) { $keyTop = [int]([Math]::Max(365, $clientH * 0.43)) }
        $rowH = 30
        $gap = 12

        $lbl = Get-TaC9VarValueFinal 'lbl'
        $key = Get-TaC9VarValueFinal 'keyBox'
        $save = Get-TaC9VarValueFinal 'save'
        $hw = Get-TaC9VarValueFinal 'hw'
        $clear = Get-TaC9VarValueFinal 'clear'
        $update = Get-TaC9VarValueFinal 'update'

        if ($lbl -ne $null) {
            $lbl.AutoSize = $false
            $lbl.Left = $left
            $lbl.Top = $keyTop + 4
            $lbl.Width = 100
            $lbl.Height = 24
            $lbl.Visible = $true
            $lbl.BringToFront()
        }

        $keyLeft = $left + 112
        $buttonW = 112
        $updateW = 170
        $buttonGap = 14
        $buttonsTotal = (3 * $buttonW) + $updateW + (3 * $buttonGap)
        $maxKeyW = [Math]::Max(260, $clientW - $keyLeft - $buttonsTotal - $rightPad - 26)
        $keyW = [int]([Math]::Min([Math]::Max(340, $clientW * 0.18), $maxKeyW))
        if ($key -ne $null) {
            $key.Left = $keyLeft
            $key.Top = $keyTop
            $key.Width = $keyW
            $key.Height = $rowH
            $key.Visible = $true
            $key.BringToFront()
        }

        $buttonLeft = $keyLeft + $keyW + 18
        foreach ($b in @($save,$hw,$clear)) {
            if ($b -eq $null) { continue }
            $b.Left = $buttonLeft
            $b.Top = $keyTop - 1
            $b.Width = $buttonW
            $b.Height = $rowH + 2
            $b.Visible = $true
            $b.BringToFront()
            $buttonLeft += $buttonW + $buttonGap
        }
        if ($update -ne $null) {
            $update.Left = $buttonLeft
            $update.Top = $keyTop - 1
            $update.Width = $updateW
            $update.Height = $rowH + 2
            $update.Visible = $true
            $update.BringToFront()
        }

        $statPanel = Get-TaC9VarValueFinal 'statPanel'
        if ($statPanel -ne $null) {
            $statPanel.Left = $left
            $statPanel.Top = $keyTop + 48
            $statPanel.Width = $clientW - ($left + $rightPad)
            $statPanel.Height = 132
            $statPanel.Visible = $true
            $statPanel.BringToFront()
        }
    } catch {}
}
function Repair-TaC9LauncherVisibleFast {
    try {
        $frm = $script:LauncherForm; if ($frm -eq $null) { $frm = $form }
        if ($frm -eq $null) { return }
        foreach ($p in @((Get-TaC9VarValueFinal 'statPanel'), (Get-TaC9VarValueFinal 'appPanel'), $script:TaC9DashPanel)) {
            if ($p -ne $null) { $p.Visible = $true; $p.BringToFront() }
        }
        foreach ($b in @((Get-TaC9VarValueFinal 'save'),(Get-TaC9VarValueFinal 'hw'),(Get-TaC9VarValueFinal 'clear'),(Get-TaC9VarValueFinal 'update'),(Get-TaC9VarValueFinal 'req')) + @(Get-TaC9OpenButtonsFinal)) {
            if ($b -ne $null) { $b.Visible = $true; $b.BringToFront() }
        }
        foreach ($l in @((Get-TaC9VarValueFinal 'lbl'),(Get-TaC9VarValueFinal 'stat'),(Get-TaC9VarValueFinal 'allow'),(Get-TaC9VarValueFinal 'guide1'),(Get-TaC9VarValueFinal 'guide2'),(Get-TaC9VarValueFinal 'note')) + @($script:TaC9DashTitle) + @($script:TaC9DashLines)) {
            if ($l -ne $null) { $l.Visible = $true; $l.BringToFront() }
        }
        try { $frm.Invalidate() } catch {}
    } catch {}
}
function Test-TaC9LauncherLayoutBrokenFinal {
    try {
        $frm = $script:LauncherForm; if ($frm -eq $null) { $frm = $form }
        if ($frm -eq $null) { return $false }
        $openButtons = @(Get-TaC9OpenButtonsFinal)
        if ($openButtons.Count -eq 0) { return $false }
        $buttonPanel = $openButtons[0].Parent
        if ($buttonPanel -eq $null) { return $false }
        $layout = Get-TaC9LauncherButtonLayoutFinal $frm $openButtons.Count
        if ($layout -eq $null) { return $false }
        if ([Math]::Abs([int]$buttonPanel.Width - [int]$layout.PanelW) -gt 10) { return $true }
        if ([Math]::Abs([int]$buttonPanel.Left - [int]$layout.Left) -gt 10) { return $true }
        foreach ($b in @(Get-TaC9OrderedOpenButtonsFinal $openButtons)) {
            if ($b -ne $null -and -not $b.IsDisposed -and [int]$b.Width -gt ([int]$layout.FullW + 12)) { return $true }
        }
    } catch {}
    return $false
}
function Request-TaC9LayoutRefreshFinal {
    param([int]$DelayMs = 450)
    try {
        if ($script:TaC9LayoutRefreshTimer -eq $null) {
            $script:TaC9LayoutRefreshTimer = New-Object Windows.Forms.Timer
            $script:TaC9LayoutRefreshTimer.Add_Tick({
                try {
                    $script:TaC9LayoutRefreshTimer.Stop()
                    Apply-TaC9LauncherFinalVisualFix
                } catch {}
            })
        }
        $script:TaC9LayoutRefreshTimer.Interval = [Math]::Max(100, $DelayMs)
        $script:TaC9LayoutRefreshTimer.Stop()
        $script:TaC9LayoutRefreshTimer.Start()
    } catch {}
}
function Start-TaC9LayoutWatchdogFinal {
    try {
        if ($script:TaC9LayoutWatchdogTimer -ne $null -and $script:TaC9LayoutWatchdogTimer.Enabled) { return }
        try { if ($script:TaC9LayoutWatchdogTimer -ne $null) { $script:TaC9LayoutWatchdogTimer.Dispose() } } catch {}
        $script:TaC9LayoutWatchdogTicks = 0
        $script:TaC9LayoutHealthyTicks = 0
        $script:TaC9LayoutWatchdogTimer = New-Object Windows.Forms.Timer
        $script:TaC9LayoutWatchdogTimer.Interval = 700
        $script:TaC9LayoutWatchdogTimer.Add_Tick({
            try {
                $script:TaC9LayoutWatchdogTicks++
                if (Test-TaC9LauncherLayoutBrokenFinal) {
                    $script:TaC9LayoutHealthyTicks = 0
                    Apply-TaC9LauncherFinalVisualFix
                } else {
                    $script:TaC9LayoutHealthyTicks++
                }
                if ($script:TaC9LayoutHealthyTicks -ge 3 -or $script:TaC9LayoutWatchdogTicks -ge 8) {
                    try { $this.Stop(); $this.Dispose() } catch {}
                    $script:TaC9LayoutWatchdogTimer = $null
                }
            } catch {}
        })
        $script:TaC9LayoutWatchdogTimer.Start()
    } catch {}
}
function Show-TaC9AdvancedConfiguratorWarningFinal {
    try {
        if ($script:TaC9AdvancedConfiguratorWarningShown) { return }
        $script:TaC9AdvancedConfiguratorWarningShown = $true
        $frm = $script:LauncherForm
        if ($frm -eq $null) { $frm = $form }
        [Windows.Forms.MessageBox]::Show(
            $frm,
            "Advanced Configurator Warning`n`nTaC9 includes advanced Windows, driver, cleanup, and performance configuration tools.`n`nDo not use this app if you do not know how to create or use a System Restore point.`n`nCreate or confirm a restore point first, and make sure you know how to roll the PC back before applying changes.",
            "TaC9 Advanced Configurator",
            [Windows.Forms.MessageBoxButtons]::OK,
            [Windows.Forms.MessageBoxIcon]::Warning
        ) | Out-Null
    } catch {}
}
function Request-TaC9AdvancedConfiguratorWarningFinal {
    param([int]$DelayMs = 900)
    try {
        if ($script:TaC9AdvancedConfiguratorWarningQueued -or $script:TaC9AdvancedConfiguratorWarningShown) { return }
        $script:TaC9AdvancedConfiguratorWarningQueued = $true
        $script:TaC9AdvancedConfiguratorWarningTimer = New-Object Windows.Forms.Timer
        $script:TaC9AdvancedConfiguratorWarningTimer.Interval = [Math]::Max(250, $DelayMs)
        $script:TaC9AdvancedConfiguratorWarningTimer.Add_Tick({
            try { $script:TaC9AdvancedConfiguratorWarningTimer.Stop(); $script:TaC9AdvancedConfiguratorWarningTimer.Dispose() } catch {}
            $script:TaC9AdvancedConfiguratorWarningTimer = $null
            try { Show-TaC9AdvancedConfiguratorWarningFinal } catch {}
        })
        $script:TaC9AdvancedConfiguratorWarningTimer.Start()
    } catch {
        try { Show-TaC9AdvancedConfiguratorWarningFinal } catch {}
    }
}
function Update-TaC9MainDashboard {
    try {
        if ($script:TaC9DashPanel -eq $null -or $script:TaC9DashParent -eq $null) { return }
        $w = [int]$script:TaC9DashParent.Width
        $rightW = [Math]::Min(560,[Math]::Max(440,[int]($w * 0.38)))
        $x = [Math]::Max(660, $w - $rightW - 14)
        $leftW = [Math]::Max(500, $x - 32)
        $script:TaC9DashPanel.Location = New-Object Drawing.Point($x,9)
        $script:TaC9DashPanel.Size = New-Object Drawing.Size($rightW,108)
        foreach ($c in @($script:TaC9DashStatus,$script:TaC9DashAllowed,$script:TaC9DashGuide1,$script:TaC9DashGuide2)) {
            if ($c -ne $null) { $c.Size = New-Object Drawing.Size($leftW,$c.Height) }
        }
        foreach ($l in $script:TaC9DashLines) { if ($l -ne $null) { $l.Size = New-Object Drawing.Size(($rightW-22),19) } }
        if ($script:TaC9DashTitle -ne $null) { $script:TaC9DashTitle.Size = New-Object Drawing.Size(($rightW-22),20) }
    } catch {}
}
function Add-TaC9MainDashboard {
    param($Root,$Panel,$StatusLabel,$AllowedLabel,$Guide1,$Guide2)
    try {
        $script:TaC9DashParent = $Panel
        $script:TaC9DashStatus = $StatusLabel
        $script:TaC9DashAllowed = $AllowedLabel
        $script:TaC9DashGuide1 = $Guide1
        $script:TaC9DashGuide2 = $Guide2
        $dash = New-Object Windows.Forms.Panel
        $dash.Name = 'TaC9ReadOnlySystemInfoDashboard'
        $dash.BackColor = [Drawing.Color]::FromArgb(3,4,6)
        $dash.BorderStyle = 'FixedSingle'
        $dash.Cursor = [Windows.Forms.Cursors]::Default
        $Panel.Controls.Add($dash)
        $script:TaC9DashPanel = $dash
        $title = New-Object Windows.Forms.Label
        $title.Text = 'READ-ONLY SYSTEM INFO'
        $title.Location = New-Object Drawing.Point(10,5)
        $dash.Controls.Add($title)
        $script:TaC9DashTitle = $title
        Set-TaC9LabelFinal $title 9.5
        $lines = Get-TaC9SystemDashboardText
        $script:TaC9DashLines = @()
        for ($i=0; $i -lt 4; $i++) {
            $l = New-Object Windows.Forms.Label
            $l.Text = [string]$lines[$i]
            $l.Location = New-Object Drawing.Point(10,(27 + ($i*19)))
            $l.AutoEllipsis = $true
            $l.Cursor = [Windows.Forms.Cursors]::Default
            $dash.Controls.Add($l)
            Set-TaC9LabelFinal $l 8.8
            $script:TaC9DashLines += $l
        }
        Update-TaC9MainDashboard
    } catch {}
}
function Apply-TaC9LauncherFinalVisualFix {
    if ($script:TaC9ApplyingFinalVisualFix) { return }
    $script:TaC9ApplyingFinalVisualFix = $true
    try {
        $frm = $script:LauncherForm
        if ($frm -eq $null) { $frm = $form }
        if ($frm -eq $null) { return }
        try { $frm.SuspendLayout() } catch {}
        Set-TaC9LauncherBackgroundFinal
        Ensure-TaC9LauncherCornerEmblemsFinal $frm

        # Main known controls from the launcher. Using these avoids accidentally showing/covering hidden controls.
        $knownPanels = @((Get-TaC9VarValueFinal 'statPanel'), (Get-TaC9VarValueFinal 'appPanel')) | Where-Object { $_ -ne $null }
        foreach ($p in $knownPanels) { Set-TaC9PanelDarkFinal $p; $p.Visible = $true }

        $labels = @((Get-TaC9VarValueFinal 'lbl'), (Get-TaC9VarValueFinal 'stat'), (Get-TaC9VarValueFinal 'allow'), (Get-TaC9VarValueFinal 'guide1'), (Get-TaC9VarValueFinal 'guide2'), (Get-TaC9VarValueFinal 'note')) | Where-Object { $_ -ne $null }
        foreach ($l in $labels) {
            $txt = [string]$l.Text; $sz = 10.0
            if ($txt -match '^Status:') { $sz = 12.0 }
            elseif ($txt -match 'License Key') { $sz = 10.2 }
            elseif ($txt -match 'Allowed apps|How to use|License/HWID') { $sz = 9.8 }
            elseif ($txt -match 'Licensed user build') { $sz = 9.0 }
            Set-TaC9LabelFinal $l $sz
            if ($txt -match '^Status:') {
                if ($txt -match 'READY') { $l.ForeColor = [Drawing.Color]::FromArgb(128,255,164) }
                elseif ($txt -match 'Not checked') { $l.ForeColor = [Drawing.Color]::FromArgb(255,202,28) }
                else { $l.ForeColor = [Drawing.Color]::FromArgb(255,135,105) }
            }
            $l.Visible = $true
            $l.BringToFront()
        }
        $key = Get-TaC9VarValueFinal 'keyBox'; if ($key -ne $null) { Set-TaC9TextboxFinal $key }
        if ($key -ne $null) { Set-TaC9ControlHelpFinal $key 'Paste the user license key here.' $false }
        foreach ($b in @((Get-TaC9VarValueFinal 'save'),(Get-TaC9VarValueFinal 'hw'),(Get-TaC9VarValueFinal 'clear'),(Get-TaC9VarValueFinal 'update'))) {
            if ($b -ne $null) {
                Set-TaC9ButtonFinal $b 10.2
                Set-TaC9ControlHelpFinal $b (Get-TaC9ControlHelpTextFinal $b) $false
            }
        }
        Set-TaC9TopInfoLayoutFinal $frm

        # Style the dashboard only; do not move/hide unrelated controls.
        if ($script:TaC9DashPanel -ne $null) { Set-TaC9PanelDarkFinal $script:TaC9DashPanel; $script:TaC9DashPanel.Visible = $true }
        if ($script:TaC9DashTitle -ne $null) { Set-TaC9LabelFinal $script:TaC9DashTitle 9.3; $script:TaC9DashTitle.Visible = $true }
        foreach ($l in $script:TaC9DashLines) { if ($l -ne $null) { Set-TaC9LabelFinal $l 8.6; $l.Visible = $true } }
        Update-TaC9MainDashboard

        # Fixed button layout: set panel width FIRST, then button Left, so buttons cannot be clipped off-screen.
        $openButtons = @(Get-TaC9OpenButtonsFinal)
        if ($openButtons.Count -gt 0) {
            $buttonPanel = $openButtons[0].Parent
            if ($buttonPanel -ne $null) {
                Set-TaC9PanelDarkFinal $buttonPanel
                $layout = Get-TaC9LauncherButtonLayoutFinal $frm $openButtons.Count
                if ($layout -eq $null) { return }
                $buttonPanel.Width = $layout.PanelW
                $buttonPanel.Height = $layout.PanelH
                $buttonPanel.Left = $layout.Left
                $buttonPanel.Top = $layout.Top
                $buttonPanel.Visible = $true
                $buttonPanel.BringToFront()
                $helpLabel = Ensure-TaC9AppHelpLabelFinal $buttonPanel
                if ($helpLabel -ne $null) {
                    $helpLabel.Left = $layout.Pad
                    $helpLabel.Top = $layout.Pad
                    $helpLabel.Width = $layout.FullW
                    $helpLabel.Height = $layout.HelpH
                    $helpLabel.Visible = $true
                    $helpLabel.BringToFront()
                    Set-TaC9AppHelpTextFinal
                }
                $orderedButtons = @(Get-TaC9OrderedOpenButtonsFinal $openButtons)
                for ($i=0; $i -lt $orderedButtons.Count; $i++) {
                    $b = $orderedButtons[$i]
                    if ($b -eq $null) { continue }
                    Set-TaC9ButtonFinal $b 11.6
                    Set-TaC9ControlHelpFinal $b (Get-TaC9ControlHelpTextFinal $b) $true
                    if ($layout.Single) {
                        $b.Left = $layout.Pad
                        $b.Top = $layout.ButtonTop + ($i * ($layout.ButtonH + $layout.Gap))
                        $b.Width = $layout.FullW
                    } elseif ($orderedButtons.Count -eq 5 -and $i -eq 4) {
                        $b.Left = $layout.Pad
                        $b.Top = $layout.ButtonTop + (2 * ($layout.ButtonH + $layout.Gap))
                        $b.Width = $layout.FullW
                    } else {
                        $col = $i % 2
                        $row = [Math]::Floor($i / 2)
                        $b.Left = $layout.Pad + ($col * ($layout.CellW + $layout.Gap))
                        $b.Top = $layout.ButtonTop + ($row * ($layout.ButtonH + $layout.Gap))
                        $b.Width = $layout.CellW
                    }
                    $b.Height = $layout.ButtonH
                    $b.Visible = $true
                    $b.BringToFront()
                }
            }
        }

        $reqButton = Get-TaC9VarValueFinal 'req'
        if ($reqButton -ne $null) {
            Set-TaC9ButtonFinal $reqButton 10.0
            $reqButton.Width = 250; $reqButton.Height = 34
            $reqButton.Left = 10; $reqButton.Top = [Math]::Max(10, $frm.ClientSize.Height - 78)
            Set-TaC9ControlHelpFinal $reqButton (Get-TaC9ControlHelpTextFinal $reqButton) $false
            $reqButton.Visible = $true; $reqButton.BringToFront()
        }
        $noteLabel = Get-TaC9VarValueFinal 'note'
        if ($noteLabel -ne $null) {
            $noteLabel.AutoSize = $false
            $noteLabel.Text = 'Licensed optimization apps require a saved valid key. COD Config Installer and Socials are available without a license. For HWID/license help, make a Discord ticket.'
            $noteLabel.Left = 10; $noteLabel.Top = [Math]::Max(10, $frm.ClientSize.Height - 36)
            $noteLabel.Width = [Math]::Min(1380, $frm.ClientSize.Width - 20)
            $noteLabel.Height = 30
            Set-TaC9LabelFinal $noteLabel 8.8
            $noteLabel.Visible = $true; $noteLabel.BringToFront()
        }
        Ensure-TaC9LauncherCornerEmblemsFinal $frm

        if (-not $script:TaC9StableEventsAdded) {
            $script:TaC9StableEventsAdded = $true
            # Child apps can reset launcher control bounds when they close, so restore the polished layout on return.
            try { $frm.Add_Activated({ try { if ($script:TaC9LauncherStartupComplete) { Apply-TaC9LauncherFinalVisualFix; Request-TaC9LayoutRefreshFinal 650 } } catch {} }) } catch {}
            try { $frm.Add_ResizeEnd({ try { if ($script:TaC9LauncherStartupComplete) { Apply-TaC9LauncherFinalVisualFix; Request-TaC9LayoutRefreshFinal 250 } } catch {} }) } catch {}
        }
        try { $frm.Invalidate() } catch {}
    } catch {}
    finally {
        try { $frm.ResumeLayout($true) } catch {}
        $script:TaC9ApplyingFinalVisualFix = $false
    }
}



function Set-TaC9LauncherBackground($Form) {
    $paths = @(
        (Join-Path $Root "Assets\Correct_TaC9_Background.png"),
        (Join-Path $Root "Assets\Customer_Background.png"),
        (Join-Path $Root "Assets\TaC9_Background.png"),
        (Join-Path $Root "Assets\background.png")
    )
    $bgPath = $paths | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
    if ($bgPath) {
        try {
            $Form.BackgroundImage = [Drawing.Image]::FromFile($bgPath)
            $Form.BackgroundImageLayout = [Windows.Forms.ImageLayout]::Stretch
        } catch {}
    }
}
function Add-TaC9TitleHeader($Form, [int]$HeaderHeight=245) {
    $paths = @(
        (Join-Path $Root "Assets\TaC9_Title_Header.jpg"),
        (Join-Path $Root "TaC9_Title_Header.jpg")
    )
    $imgPath = $paths | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
    $pb = New-Object Windows.Forms.PictureBox
    $pb.Name = "TaC9TitleHeader"
    $pb.Location = Pt 0 0
    $pb.Size = Sz ([Math]::Max(1200,$Form.ClientSize.Width)) $HeaderHeight
    $pb.Anchor = "Top,Left,Right"
    $pb.BackColor = [Drawing.Color]::Black
    $pb.SizeMode = [Windows.Forms.PictureBoxSizeMode]::StretchImage
    if ($imgPath) {
        try { $pb.Image = [Drawing.Image]::FromFile($imgPath) } catch {}
    }
    $Form.Controls.Add($pb)
    $pb.BringToFront()
    return $pb
}
# This command surface is injected into the private premium gateway after all
# license and updater functions are defined. It never exposes a legacy TaC9 UI.
$ProgressPreference = 'SilentlyContinue'

function Write-TaC9PremiumProgress {
    param([string]$Path, [int]$Percent, [string]$Stage, [string]$Detail)
    if ([string]::IsNullOrWhiteSpace($Path)) { return }
    try {
        $safeStage = ([string]$Stage).Replace('|', ' ').Replace("`r", ' ').Replace("`n", ' ').Trim()
        $safeDetail = ([string]$Detail).Replace('|', ' ').Replace("`r", ' ').Replace("`n", ' ').Trim()
        Set-Content -LiteralPath $Path -Value ("{0}|{1}|{2}" -f ([Math]::Max(0, [Math]::Min(100, $Percent))), $safeStage, $safeDetail) -Encoding UTF8 -Force
    } catch {}
}

function Get-TaC9PremiumArgument {
    param([object[]]$Values, [string]$Name)
    for ($index = 0; $index -lt ($Values.Count - 1); $index++) {
        if (([string]$Values[$index]).TrimStart('-') -eq $Name.TrimStart('-')) { return [string]$Values[$index + 1] }
    }
    return ''
}

function Write-TaC9PremiumErrorLog {
    param([string]$Area, [string]$Message)
    try {
        $logRoot = Join-Path $env:LOCALAPPDATA 'TaC9\Logs'
        New-Item -ItemType Directory -Force -Path $logRoot | Out-Null
        Add-Content -LiteralPath (Join-Path $logRoot 'PremiumGateway.log') -Value ("[{0}] {1}: {2}" -f (Get-Date).ToString('o'), $Area, $Message) -Encoding UTF8 -Force
    } catch {}
}

function Get-TaC9PremiumAtomicMutexName {
    param([Parameter(Mandatory=$true)][string]$Path)
    $fullPath = [IO.Path]::GetFullPath($Path).ToUpperInvariant()
    $sha = [Security.Cryptography.SHA256]::Create()
    try {
        $hash = (($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($fullPath)) | ForEach-Object { $_.ToString('x2') }) -join '')
        return 'Local\TaC9AtomicFile_' + $hash.Substring(0, 32)
    } finally {
        $sha.Dispose()
    }
}

function Write-TaC9PremiumAtomicJsonFile {
    param(
        [Parameter(Mandatory=$true)][string]$Path,
        [Parameter(Mandatory=$true)][object]$Value,
        [int]$Depth = 8
    )

    $directory = Split-Path -Parent $Path
    New-Item -ItemType Directory -Force -Path $directory | Out-Null
    $temporaryPath = Join-Path $directory ((Split-Path -Leaf $Path) + '.tmp.' + $PID + '.' + [Guid]::NewGuid().ToString('N'))
    $backupPath = $temporaryPath + '.bak'
    $mutex = New-Object Threading.Mutex($false, (Get-TaC9PremiumAtomicMutexName -Path $Path))
    $acquired = $false
    try {
        $jsonText = $Value | ConvertTo-Json -Depth $Depth
        [IO.File]::WriteAllText($temporaryPath, $jsonText, (New-Object Text.UTF8Encoding($false)))
        try {
            $acquired = $mutex.WaitOne(10000)
        } catch [Threading.AbandonedMutexException] {
            $acquired = $true
        }
        if (-not $acquired) { throw "Timed out while saving $Path." }

        for ($attempt = 0; $attempt -lt 6; $attempt++) {
            try {
                if (Test-Path -LiteralPath $Path -PathType Leaf) {
                    [IO.File]::Replace($temporaryPath, $Path, $backupPath, $true)
                    Remove-Item -LiteralPath $backupPath -Force -ErrorAction SilentlyContinue
                } else {
                    [IO.File]::Move($temporaryPath, $Path)
                }
                return
            } catch [PlatformNotSupportedException] {
                Move-Item -LiteralPath $temporaryPath -Destination $Path -Force
                return
            } catch [IO.IOException] {
                if ($attempt -ge 5) { throw }
                Start-Sleep -Milliseconds (35 * ($attempt + 1))
            } catch [UnauthorizedAccessException] {
                if ($attempt -ge 5) { throw }
                Start-Sleep -Milliseconds (35 * ($attempt + 1))
            }
        }
    } finally {
        if ($acquired) {
            try { $mutex.ReleaseMutex() } catch {}
        }
        try { $mutex.Dispose() } catch {}
        Remove-Item -LiteralPath $temporaryPath -Force -ErrorAction SilentlyContinue
        Remove-Item -LiteralPath $backupPath -Force -ErrorAction SilentlyContinue
    }
}

function Read-TaC9PremiumJsonFile {
    param([Parameter(Mandatory=$true)][string]$Path, [int]$Attempts = 4)
    for ($attempt = 0; $attempt -lt [Math]::Max(1, $Attempts); $attempt++) {
        try {
            if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return $null }
            $text = [IO.File]::ReadAllText($Path, [Text.Encoding]::UTF8)
            if ([string]::IsNullOrWhiteSpace($text)) { throw "The JSON state file is empty: $Path" }
            return ($text | ConvertFrom-Json -ErrorAction Stop)
        } catch {
            if ($attempt -ge ($Attempts - 1)) { throw }
            Start-Sleep -Milliseconds (30 * ($attempt + 1))
        }
    }
    return $null
}

# These definitions replace the legacy direct writes after the gateway source is
# assembled. Parallel startup scans can now refresh the same license state safely.
function Get-TaC9LicenseRecordPaths {
    $mirrorOverride = Get-Variable -Name TaC9LicenseMirrorRootOverride -Scope Script -ErrorAction SilentlyContinue
    $script:TaC9LicenseMirrorRoot = if ($mirrorOverride -and -not [string]::IsNullOrWhiteSpace([string]$mirrorOverride.Value)) {
        [IO.Path]::GetFullPath([string]$mirrorOverride.Value)
    } else {
        Join-Path (Join-Path ([Environment]::GetFolderPath('Desktop')) 'TaC-_-9s Opti Folder') 'License'
    }
    $script:TaC9LicenseMirrorFile = Join-Path $script:TaC9LicenseMirrorRoot 'license.tac9'
    return @($script:TaC9LicenseFile,$script:TaC9LicenseMirrorFile) |
        Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_) } |
        Select-Object -Unique
}

function Save-TaC9LicensePersistent {
    param([string]$Root, [string]$LicenseKey)
    $clean = ([string]$LicenseKey).Trim()
    if ([string]::IsNullOrWhiteSpace($clean)) { return }
    Initialize-TaC9StableData
    $mutex = Enter-TaC9LicenseDetailsLock
    $plain = [Text.Encoding]::UTF8.GetBytes($clean)
    $cipher = $null
    try {
        Remove-TaC9LicenseReadableDetails
        $cipher = [Security.Cryptography.ProtectedData]::Protect(
            $plain,
            $script:TaC9LicenseEntropy,
            [Security.Cryptography.DataProtectionScope]::CurrentUser)
        $record = [pscustomobject]@{
            version = 1
            protected_key = [Convert]::ToBase64String($cipher)
            saved_at = (Get-Date).ToString('o')
            storage = 'dpapi_current_user_v49'
        }
        $written = New-Object System.Collections.Generic.List[string]
        $failures = New-Object System.Collections.Generic.List[string]
        foreach ($path in @(Get-TaC9LicenseRecordPaths)) {
            try {
                Write-TaC9PremiumAtomicJsonFile -Path $path -Depth 5 -Value $record
                $written.Add($path) | Out-Null
                Set-Content -LiteralPath (Join-Path (Split-Path -Parent $path) 'customer_key_saved.flag') -Value ((Get-Date).ToString('o')) -Encoding UTF8 -Force
            } catch {
                $failures.Add((Split-Path -Leaf (Split-Path -Parent $path)) + ': ' + $_.Exception.Message) | Out-Null
            }
        }
        if ($written.Count -eq 0) {
            throw ('The protected TaC9 license could not be saved to either durable location. ' + ($failures -join ' | '))
        }
        if ($failures.Count -eq 0) {
            try { [void](Update-TaC9LicenseDisplayDetails -LicenseKey $clean -SavedAt $record.saved_at) }
            catch { Write-TaC9PremiumErrorLog 'license-details' 'The protected key was saved, but its readable details could not be updated.' }
        }
    } finally {
        if ($plain) { [Array]::Clear($plain, 0, $plain.Length) }
        if ($cipher) { [Array]::Clear($cipher, 0, $cipher.Length) }
        Exit-TaC9LicenseDetailsLock $mutex
    }
}

function Get-TaC9SavedLicenseKey {
    param([string]$Root)
    Initialize-TaC9StableData
    $mutex = Enter-TaC9LicenseDetailsLock
    try {
    $script:TaC9LastLicenseReadSavedAt = ''
    foreach ($path in @(Get-TaC9LicenseRecordPaths)) {
        $cipher = $null
        $plain = $null
        try {
            $record = Read-TaC9PremiumJsonFile -Path $path
            if ($null -eq $record) { continue }
            $savedKey = ''
            $protectedKey = Get-TaC9LicenseDisplayProperty $record 'protected_key'
            $legacyKey = Get-TaC9LicenseDisplayProperty $record 'license_key'
            if ($protectedKey) {
                $cipher = [Convert]::FromBase64String(([string]$protectedKey).Trim())
                $plain = [Security.Cryptography.ProtectedData]::Unprotect(
                    $cipher,
                    $script:TaC9LicenseEntropy,
                    [Security.Cryptography.DataProtectionScope]::CurrentUser)
                $savedKey = ([Text.Encoding]::UTF8.GetString($plain)).Trim()
            } elseif ($legacyKey) {
                $savedKey = ([string]$legacyKey).Trim()
            }
            if (-not [string]::IsNullOrWhiteSpace($savedKey)) {
                if (@(Get-TaC9LicenseRecordPaths | Where-Object { -not (Test-Path -LiteralPath $_ -PathType Leaf) }).Count -gt 0 -or $legacyKey) {
                    try { Save-TaC9LicensePersistent -Root $Root -LicenseKey $savedKey } catch { Write-TaC9PremiumErrorLog 'license-mirror-repair' $_.Exception.Message }
                }
                $script:TaC9LastLicenseReadSavedAt = [string](Get-TaC9LicenseDisplayProperty $record 'saved_at')
                try { [void](Update-TaC9LicenseDisplayDetails -LicenseKey $savedKey -SavedAt $script:TaC9LastLicenseReadSavedAt) }
                catch { Write-TaC9PremiumErrorLog 'license-details' 'The readable license details could not be refreshed.' }
                return $savedKey
            }
        } catch {
            Write-TaC9PremiumErrorLog 'license-read' ((Split-Path -Leaf (Split-Path -Parent $path)) + ': ' + $_.Exception.Message)
        } finally {
            if ($plain) { [Array]::Clear($plain, 0, $plain.Length) }
            if ($cipher) { [Array]::Clear($cipher, 0, $cipher.Length) }
        }
    }
    return ''
    } finally { Exit-TaC9LicenseDetailsLock $mutex }
}

function Test-TaC9SavedLicenseCopies {
    param([string]$LicenseKey)
    $expected = ([string]$LicenseKey).Trim()
    if ([string]::IsNullOrWhiteSpace($expected)) { return $false }
    foreach ($path in @(Get-TaC9LicenseRecordPaths)) {
        $cipher = $null
        $plain = $null
        try {
            $record = Read-TaC9PremiumJsonFile -Path $path
            if ($null -eq $record -or -not $record.protected_key) { return $false }
            $cipher = [Convert]::FromBase64String(([string]$record.protected_key).Trim())
            $plain = [Security.Cryptography.ProtectedData]::Unprotect(
                $cipher,
                $script:TaC9LicenseEntropy,
                [Security.Cryptography.DataProtectionScope]::CurrentUser)
            $actual = ([Text.Encoding]::UTF8.GetString($plain)).Trim()
            if (-not [string]::Equals($actual,$expected,[StringComparison]::Ordinal)) { return $false }
        } catch {
            return $false
        } finally {
            if ($plain) { [Array]::Clear($plain, 0, $plain.Length) }
            if ($cipher) { [Array]::Clear($cipher, 0, $cipher.Length) }
        }
    }
    return $true
}

function ClearSavedKey {
    Initialize-TaC9StableData
    $mutex = Enter-TaC9LicenseDetailsLock
    try {
    $recordPaths = @(Get-TaC9LicenseRecordPaths)
    Remove-TaC9LicenseReadableDetails
    foreach ($displayPath in @(Get-TaC9LicenseDisplayPaths)) {
        try { if (Test-Path -LiteralPath $displayPath -PathType Leaf) { Remove-Item -LiteralPath $displayPath -Force -ErrorAction Stop } }
        catch { Write-TaC9PremiumErrorLog 'license-details' 'A display metadata copy could not be removed. Protected license clearing will continue.' }
    }
    $paths = @(
        $script:TaC9SessionRoot,
        $script:TaC9TicketRoot,
        $script:TaC9LicenseCache
    ) + $recordPaths + @($recordPaths | ForEach-Object { Join-Path (Split-Path -Parent $_) 'customer_key_saved.flag' })
    foreach ($path in $paths) {
        try { Remove-Item -LiteralPath $path -Recurse -Force -ErrorAction SilentlyContinue } catch {}
    }
    Initialize-TaC9StableData
    foreach ($path in $recordPaths) {
        try { New-Item -ItemType Directory -Path (Split-Path -Parent $path) -Force | Out-Null } catch {}
    }
    $script:Key = ''
    try { if ($keyBox -ne $null) { $keyBox.Text = '' } } catch {}
    } finally { Exit-TaC9LicenseDetailsLock $mutex }
}

function Save-TaC9LicenseOfflineCache {
    param([string]$Root, [string]$AppId, [string]$LicenseKey, [string]$HwidHash)
    try {
        Write-TaC9PremiumAtomicJsonFile -Path (Get-TaC9CachePath -AppId $AppId -HwidHash $HwidHash) -Depth 5 -Value ([pscustomobject]@{
            ok = $true
            app_id = $AppId
            license_key_hash = Get-TaC9LicenseSha256 $LicenseKey
            hwid_hash = $HwidHash
            last_online_ok = (Get-Date).ToString('o')
            offline_grace_days = $script:TaC9OfflineGraceDays
        })
    } catch {
        Write-TaC9PremiumErrorLog 'license-cache-write' $_.Exception.Message
    }
}

function Test-TaC9OfflineLicenseCache {
    param([string]$AppId, [string]$LicenseKey, [string]$HwidHash)
    try {
        $path = Get-TaC9CachePath -AppId $AppId -HwidHash $HwidHash
        $record = Read-TaC9PremiumJsonFile -Path $path
        if ($null -eq $record -or [string]$record.hwid_hash -ne $HwidHash) { return $false }
        if ([string]$record.license_key_hash -ne (Get-TaC9LicenseSha256 $LicenseKey)) { return $false }
        $last = [datetime]::Parse([string]$record.last_online_ok)
        return (((Get-Date) - $last).TotalDays -le [double]$script:TaC9OfflineGraceDays)
    } catch { return $false }
}

function Test-TaC9PremiumFixedTimeText {
    param([string]$Left, [string]$Right)
    if ($null -eq $Left -or $null -eq $Right -or $Left.Length -ne $Right.Length) { return $false }
    $difference = 0
    for ($index = 0; $index -lt $Left.Length; $index++) {
        $difference = $difference -bor ([int]$Left[$index] -bxor [int]$Right[$index])
    }
    return ($difference -eq 0)
}

function Get-TaC9PremiumHmacSha256 {
    param([string]$Text, [byte[]]$Key)
    $hmac = [Security.Cryptography.HMACSHA256]::new($Key)
    try {
        $bytes = [Text.Encoding]::UTF8.GetBytes([string]$Text)
        return (($hmac.ComputeHash($bytes) | ForEach-Object { $_.ToString('x2') }) -join '').ToUpperInvariant()
    } finally {
        try { $hmac.Dispose() } catch {}
    }
}

function Get-TaC9PackageRuntimeContext {
    $packagePathText = [Environment]::GetEnvironmentVariable('TAC9_PACKAGE_EXE', [EnvironmentVariableTarget]::Process)
    $packagePidText = [Environment]::GetEnvironmentVariable('TAC9_PACKAGE_PID', [EnvironmentVariableTarget]::Process)
    $sessionText = [Environment]::GetEnvironmentVariable('TAC9_PACKAGE_SESSION', [EnvironmentVariableTarget]::Process)
    $buildId = [Environment]::GetEnvironmentVariable('TAC9_BUILD_ID', [EnvironmentVariableTarget]::Process)
    $packagePid = 0
    $parsedBuildId = [Guid]::Empty
    if ([string]::IsNullOrWhiteSpace($packagePathText) -or [string]::IsNullOrWhiteSpace($sessionText)) { throw 'The protected package session is unavailable.' }
    if (-not [int]::TryParse($packagePidText, [ref]$packagePid) -or $packagePid -le 0) { throw 'The protected package process is invalid.' }
    if (-not [Guid]::TryParse($buildId, [ref]$parsedBuildId)) { throw 'The protected package build identity is invalid.' }
    $packagePath = [IO.Path]::GetFullPath($packagePathText)
    if (-not (Test-Path -LiteralPath $packagePath -PathType Leaf)) { throw 'The protected package EXE is unavailable.' }
    $packageProcess = Get-Process -Id $packagePid -ErrorAction Stop
    try {
        if ($packageProcess.HasExited) { throw 'The protected package process has ended.' }
        $runningPath = [IO.Path]::GetFullPath([string]$packageProcess.Path)
        if (-not [string]::Equals($runningPath, $packagePath, [StringComparison]::OrdinalIgnoreCase)) { throw 'The protected package process does not match this session.' }
    } finally {
        try { $packageProcess.Dispose() } catch {}
    }
    $sessionBytes = [Convert]::FromBase64String($sessionText)
    if ($sessionBytes.Length -ne 32) { throw 'The protected package session is invalid.' }
    $derivation = "$sessionText|$packagePid|$buildId|TaC9.Runtime.Authorization.v1"
    $sha = [Security.Cryptography.SHA256]::Create()
    try { $runtimeKey = $sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($derivation)) }
    finally { try { $sha.Dispose() } catch {} }
    return [pscustomobject]@{
        PackageExe = $packagePath
        PackageExeHash = SHA $packagePath.ToUpperInvariant()
        PackagePid = $packagePid
        BuildId = $buildId
        SessionText = $sessionText
        SessionBytes = $sessionBytes
        SessionHash = SHA $sessionText
        RuntimeKey = $runtimeKey
    }
}

function New-TaC9LauncherSession {
    param([string]$App, [string]$LicenseKey, [string]$HwidHash)
    $context = Get-TaC9PackageRuntimeContext
    try {
        $directory = Get-TaC9LauncherSessionDir
        $safe = ([string]$App) -replace '[^a-zA-Z0-9_\-]', '_'
        $expires = [DateTimeOffset]::UtcNow.AddMinutes(20).ToString('o')
        $keyHash = SHA $LicenseKey
        $canonical = "$App|$HwidHash|$keyHash|$expires|$($context.SessionHash)|$($context.PackagePid)|$($context.BuildId)|$($context.PackageExeHash)"
        $path = Join-Path $directory ($safe + '.json')
        Write-TaC9PremiumAtomicJsonFile -Path $path -Depth 6 -Value ([pscustomobject]@{
            app_id = $App
            hwid_hash = $HwidHash
            license_key_hash = $keyHash
            issued_at = [DateTimeOffset]::UtcNow.ToString('o')
            expires_at = $expires
            runtime_session_hash = $context.SessionHash
            package_pid = $context.PackagePid
            build_id = $context.BuildId
            package_exe_hash = $context.PackageExeHash
            token = Get-TaC9PremiumHmacSha256 -Text $canonical -Key $context.RuntimeKey
            created_by = 'TaC9 protected package runtime'
        })
        return $path
    } finally {
        if ($context.SessionBytes) { [Array]::Clear($context.SessionBytes, 0, $context.SessionBytes.Length) }
        if ($context.RuntimeKey) { [Array]::Clear($context.RuntimeKey, 0, $context.RuntimeKey.Length) }
    }
}

function New-TaC9LaunchTicket {
    param([string]$App, [string]$LicenseKey, [string]$HwidHash)
    $context = $null
    try {
        Add-Type -AssemblyName System.Security -ErrorAction SilentlyContinue
        $context = Get-TaC9PackageRuntimeContext
        $directory = $script:TaC9TicketRoot
        New-Item -ItemType Directory -Path $directory -Force | Out-Null
        $safe = ([string]$App) -replace '[^a-zA-Z0-9_\-]', '_'
        $expires = [DateTimeOffset]::UtcNow.AddMinutes(3).ToString('o')
        $nonce = [Guid]::NewGuid().ToString('N')
        $keyHash = SHA $LicenseKey
        $protectedSession = [Security.Cryptography.ProtectedData]::Protect(
            $context.SessionBytes,
            [Text.Encoding]::UTF8.GetBytes($context.BuildId + '|TaC9.Runtime.Authorization.v1'),
            [Security.Cryptography.DataProtectionScope]::CurrentUser)
        try {
            $canonical = "$App|$HwidHash|$keyHash|$expires|$nonce|$($context.SessionHash)|$($context.PackagePid)|$($context.BuildId)|$($context.PackageExeHash)"
            $path = Join-Path $directory ($safe + '-' + $nonce + '.json')
            Write-TaC9PremiumAtomicJsonFile -Path $path -Depth 6 -Value ([pscustomobject]@{
                app_id = $App
                hwid_hash = $HwidHash
                license_key_hash = $keyHash
                issued_at = [DateTimeOffset]::UtcNow.ToString('o')
                expires_at = $expires
                nonce = $nonce
                runtime_session_hash = $context.SessionHash
                package_pid = $context.PackagePid
                build_id = $context.BuildId
                package_exe = $context.PackageExe
                package_exe_hash = $context.PackageExeHash
                protected_session = [Convert]::ToBase64String($protectedSession)
                token = Get-TaC9PremiumHmacSha256 -Text $canonical -Key $context.RuntimeKey
                created_by = 'TaC9 protected package runtime'
            })
            return $path
        } finally {
            if ($protectedSession) { [Array]::Clear($protectedSession, 0, $protectedSession.Length) }
        }
    } catch {
        throw "Access was accepted, but the one-time protected app ticket could not be created: $($_.Exception.Message)"
    } finally {
        if ($null -ne $context) {
            if ($context.SessionBytes) { [Array]::Clear($context.SessionBytes, 0, $context.SessionBytes.Length) }
            if ($context.RuntimeKey) { [Array]::Clear($context.RuntimeKey, 0, $context.RuntimeKey.Length) }
        }
    }
}

function Test-TaC9PremiumLauncherSession {
    param([string]$App, [string]$LicenseKey, [string]$HwidHash)
    $context = $null
    try {
        $context = Get-TaC9PackageRuntimeContext
        $safe = ([string]$App) -replace '[^a-zA-Z0-9_\-]', '_'
        $path = Join-Path (Get-TaC9LauncherSessionDir) ($safe + '.json')
        $record = Read-TaC9PremiumJsonFile -Path $path
        if ($null -eq $record) { return $false }
        $keyHash = SHA $LicenseKey
        if ([string]$record.app_id -ne $App -or [string]$record.hwid_hash -ne $HwidHash -or [string]$record.license_key_hash -ne $keyHash) { return $false }
        if ([string]$record.runtime_session_hash -ne $context.SessionHash -or [int]$record.package_pid -ne $context.PackagePid -or [string]$record.build_id -ne $context.BuildId -or [string]$record.package_exe_hash -ne $context.PackageExeHash) { return $false }
        $expires = [DateTimeOffset]::Parse([string]$record.expires_at)
        $now = [DateTimeOffset]::UtcNow
        if ($now -gt $expires -or $expires -gt $now.AddMinutes(21)) { return $false }
        $canonical = "$App|$HwidHash|$keyHash|$($record.expires_at)|$($record.runtime_session_hash)|$($record.package_pid)|$($record.build_id)|$($record.package_exe_hash)"
        $expected = Get-TaC9PremiumHmacSha256 -Text $canonical -Key $context.RuntimeKey
        return (Test-TaC9PremiumFixedTimeText $expected ([string]$record.token))
    } catch {
        return $false
    } finally {
        if ($null -ne $context) {
            if ($context.SessionBytes) { [Array]::Clear($context.SessionBytes, 0, $context.SessionBytes.Length) }
            if ($context.RuntimeKey) { [Array]::Clear($context.RuntimeKey, 0, $context.RuntimeKey.Length) }
        }
    }
}

function Test-TaC9PremiumRecentOfflineCache {
    param([string]$App, [string]$LicenseKey, [string]$HwidHash)
    try {
        if (-not (Test-TaC9OfflineLicenseCache -AppId $App -LicenseKey $LicenseKey -HwidHash $HwidHash)) { return $false }
        $path = Get-TaC9CachePath -AppId $App -HwidHash $HwidHash
        $record = Read-TaC9PremiumJsonFile -Path $path
        if ($null -eq $record) { return $false }
        $lastOnline = [datetime]::Parse([string]$record.last_online_ok)
        return (((Get-Date) - $lastOnline).TotalHours -le 6)
    } catch { return $false }
}

function Test-TaC9PremiumLicense {
    param([string]$App)
    try {
        LoadKey
        if ([string]::IsNullOrWhiteSpace([string]$script:Key)) { return $false }
        $checkingKey = [string]$script:Key
        $hwidNow = HWID
        if (Test-TaC9PremiumLauncherSession -App $App -LicenseKey $script:Key -HwidHash $hwidNow) {
            return $true
        }
        if (Test-TaC9PremiumRecentOfflineCache -App $App -LicenseKey $script:Key -HwidHash $hwidNow) {
            [void](New-TaC9LauncherSession -App $App -LicenseKey $script:Key -HwidHash $hwidNow)
            return $true
        }
        $body = @{ action='check'; license_key=$script:Key; hwid_hash=$hwidNow; app_id=$App; launcher_version=$Version } | ConvertTo-Json -Depth 5
        try {
            $response = Invoke-RestMethod -Method Post -Uri $Endpoint -Body $body -ContentType 'application/json' -TimeoutSec 20
            if ($response.ok -ne $true) { throw [string]$response.message }
            $licenseMutex = Enter-TaC9LicenseDetailsLock
            try {
                # A customer can replace/clear a key while an online request is
                # pending. Its old response must not restore that key or session.
                $currentKey = Get-TaC9SavedLicenseKey -Root $Root
                if (-not [string]::Equals($currentKey,$checkingKey,[StringComparison]::Ordinal)) { return $false }
                if (Get-Command Save-TaC9LicensePersistent -ErrorAction SilentlyContinue) { Save-TaC9LicensePersistent -Root $Root -LicenseKey $checkingKey }
                try { Save-TaC9LicenseVerifiedDisplayDetails -Root $Root -LicenseKey $checkingKey -ValidatedResponse $response }
                catch { Write-TaC9PremiumErrorLog 'license-details' 'Online access was verified, but the readable license details could not be refreshed.' }
                if (Get-Command Save-TaC9LicenseOfflineCache -ErrorAction SilentlyContinue) { Save-TaC9LicenseOfflineCache -Root $Root -AppId $App -LicenseKey $checkingKey -HwidHash $hwidNow }
                [void](New-TaC9LauncherSession -App $App -LicenseKey $checkingKey -HwidHash $hwidNow)
                return $true
            } finally { Exit-TaC9LicenseDetailsLock $licenseMutex }
        } catch {
            if ((Get-Command Test-TaC9OfflineLicenseCache -ErrorAction SilentlyContinue) -and (Test-TaC9OfflineLicenseCache -AppId $App -LicenseKey $script:Key -HwidHash $hwidNow)) {
                [void](New-TaC9LauncherSession -App $App -LicenseKey $script:Key -HwidHash $hwidNow)
                return $true
            }
            Write-TaC9PremiumErrorLog 'license' $_.Exception.Message
            return $false
        }
    } catch {
        Write-TaC9PremiumErrorLog 'license' $_.Exception.Message
        return $false
    }
}

function Test-TaC9PremiumSession {
    param([string]$App)
    try {
        LoadKey
        if ([string]::IsNullOrWhiteSpace([string]$script:Key)) { return $false }
        $hwidNow = HWID
        if (Test-TaC9PremiumLauncherSession -App $App -LicenseKey $script:Key -HwidHash $hwidNow) {
            return $true
        }
        if (Test-TaC9PremiumRecentOfflineCache -App $App -LicenseKey $script:Key -HwidHash $hwidNow) {
            [void](New-TaC9LauncherSession -App $App -LicenseKey $script:Key -HwidHash $hwidNow)
            return $true
        }
        Write-TaC9PremiumErrorLog 'license-session' "The startup license session for '$App' is missing or expired. Restart TaC9 to validate access once at startup."
        return $false
    } catch {
        Write-TaC9PremiumErrorLog 'license-session' $_.Exception.Message
        return $false
    }
}

function Invoke-TaC9PremiumToolUpdates {
    param([string]$ProgressFile)
    if (-not (Get-Command Invoke-TaC9ToolUpdateCheck -ErrorAction SilentlyContinue)) {
        Write-TaC9PremiumErrorLog 'tool-update' 'The supported tool updater is unavailable.'
        Write-TaC9PremiumProgress $ProgressFile 100 'Tool update check unavailable' 'Existing verified tool copies were kept. Tool updates could not be checked.'
        return 8
    }
    Write-TaC9PremiumProgress $ProgressFile 64 'Verified tool catalog' 'Checking DDU, ISLC, NVCleanstall, NVIDIA Profile Inspector, and current profiles...'
    try {
        $result = Invoke-TaC9ToolUpdateCheck -PackageRoot $Root -NonInteractive
        if ($null -eq $result -or $result.Success -ne $true) {
            Write-TaC9PremiumErrorLog 'tool-update' 'One or more optional tool catalog checks were unavailable; verified local copies were retained.'
            Write-TaC9PremiumProgress $ProgressFile 100 'Update check complete' 'One or more optional tool checks were unavailable. Existing verified copies were kept and the suite remains ready.'
            return 8
        }
        Write-TaC9PremiumProgress $ProgressFile 100 'Tool updates verified' 'The supported tool packages and approved profiles were checked and verified.'
        return 0
    } catch {
        Write-TaC9PremiumErrorLog 'tool-update' $_.Exception.Message
        Write-TaC9PremiumProgress $ProgressFile 100 'Update check complete' 'The online tool catalog was unavailable. Current verified tool copies were kept and the suite remains ready.'
        return 8
    }
}

function Test-TaC9PremiumTransientUpdateFailure {
    param([Exception]$Exception)
    # Windows PowerShell can wrap network errors; inspect only the bounded
    # exception chain, never infer retryability from arbitrary message text.
    for ($depth = 0; $null -ne $Exception -and $depth -lt 5; $depth++) {
        if ($Exception -is [Net.WebException] -and [string]$Exception.Status -in @('Timeout', 'ConnectFailure', 'ConnectionClosed', 'NameResolutionFailure', 'ProxyNameResolutionFailure', 'ReceiveFailure', 'SendFailure', 'KeepAliveFailure')) { return $true }
        try {
            if ([int]$Exception.Response.StatusCode -in @(408, 429, 500, 502, 503, 504)) { return $true }
        } catch {}
        $Exception = $Exception.InnerException
    }
    return $false
}

function Get-TaC9PremiumFreshManifest {
    param([Parameter(Mandatory=$true)][uri]$Uri)
    if ($Uri.Scheme -ne 'https') { throw 'The update manifest must use HTTPS.' }
    for ($attempt = 0; $attempt -lt 2; $attempt++) {
        $currentUri = $Uri
        $timer = [Diagnostics.Stopwatch]::StartNew()
        try {
            for ($redirects = 0; $redirects -le 5; $redirects++) {
                if ($currentUri.Scheme -ne 'https') { throw 'The update manifest redirect must use HTTPS.' }
                $requestUri = New-Object UriBuilder($currentUri)
                # GitHub's latest/download redirect drops the original query.
                # Refresh every same-origin hop; keep signed cross-origin asset
                # queries intact rather than changing their authentication URL.
                if ($currentUri.Authority -eq $Uri.Authority) {
                    $query = $requestUri.Query.TrimStart('?')
                    $requestUri.Query = $(if ($query) { $query + '&' } else { '' }) + 'tac9_check=' + [guid]::NewGuid().ToString('N')
                }
                $requestUri.Fragment = ''
                $remainingSeconds = [int][Math]::Ceiling(15 - $timer.Elapsed.TotalSeconds)
                if ($remainingSeconds -le 0) { throw [Net.WebException]::new('The update manifest request timed out.', [Net.WebExceptionStatus]::Timeout) }
                $requestErrors = @()
                # Windows PowerShell emits a nonterminating error together with
                # a usable 3xx response when MaximumRedirection is zero.
                $response = Invoke-WebRequest -UseBasicParsing -Uri $requestUri.Uri.AbsoluteUri -Headers @{
                    'Cache-Control' = 'no-cache, no-store, max-age=0'
                    'Pragma' = 'no-cache'
                } -MaximumRedirection 0 -TimeoutSec $remainingSeconds -ErrorAction SilentlyContinue -ErrorVariable requestErrors
                if ($null -eq $response) {
                    if ($requestErrors.Count) { throw $requestErrors[0] }
                    throw 'The update manifest request returned no response.'
                }
                $statusCode = [int]$response.StatusCode
                if ($statusCode -in @(301, 302, 303, 307, 308)) {
                    if ($redirects -ge 5) { throw 'The update manifest exceeded the redirect limit.' }
                    $location = [string]$response.Headers['Location']
                    if ([string]::IsNullOrWhiteSpace($location)) { throw 'The update manifest redirect has no destination.' }
                    $currentUri = New-Object Uri($requestUri.Uri, $location)
                    continue
                }
                if ($statusCode -ne 200) { throw "The update manifest returned HTTP $statusCode." }
                return $response
            }
        } catch {
            $failure = $_.Exception
            $retryable = $false
            if ($failure -is [Net.WebException]) {
                $retryable = [string]$failure.Status -in @('Timeout', 'ConnectFailure', 'ConnectionClosed', 'NameResolutionFailure', 'ProxyNameResolutionFailure', 'ReceiveFailure', 'SendFailure', 'KeepAliveFailure')
            }
            try {
                $statusCode = [int]$failure.Response.StatusCode
                if ($statusCode -in @(408, 429, 500, 502, 503, 504)) { $retryable = $true }
            } catch {}
            if ($attempt -ge 1 -or -not $retryable) { throw }
            Start-Sleep -Milliseconds 750
        }
    }
}

function Receive-TaC9PremiumUpdatePackage {
    param([uri]$Uri, [string]$Destination, [string]$ProgressFile, [string]$RemoteVersion)
    if ($Uri.Scheme -ne 'https') { throw 'The update package must use HTTPS.' }
    if (Test-Path -LiteralPath $Destination) { throw 'The update staging destination is already in use.' }
    $partial = $Destination + '.partial'
    $downloadTimer = [Diagnostics.Stopwatch]::StartNew()
    try {
        for ($attempt = 0; $attempt -lt 3; $attempt++) {
            try {
                # Keep the original 15-minute allowance for one healthy slow
                # connection; retry failures within that shared time budget.
                $remainingSeconds = [int][Math]::Ceiling(900 - $downloadTimer.Elapsed.TotalSeconds)
                if ($remainingSeconds -le 0) { throw [Net.WebException]::new('The update download timed out.', [Net.WebExceptionStatus]::Timeout) }
                # A fresh file on every attempt prevents an interrupted transfer
                # from being mistaken for a complete, authenticated package.
                Remove-Item -LiteralPath $partial -Force -ErrorAction SilentlyContinue
                Invoke-WebRequest -UseBasicParsing -Uri $Uri.AbsoluteUri -OutFile $partial -TimeoutSec $remainingSeconds -Headers @{
                    'Cache-Control' = 'no-cache, no-store, max-age=0'
                    'Pragma' = 'no-cache'
                } -ErrorAction Stop
                Move-Item -LiteralPath $partial -Destination $Destination -ErrorAction Stop
                return
            } catch {
                if ($attempt -ge 2 -or $downloadTimer.Elapsed.TotalSeconds -ge 900 -or -not (Test-TaC9PremiumTransientUpdateFailure -Exception $_.Exception)) { throw }
                Write-TaC9PremiumProgress $ProgressFile 34 'Retrying update download' ("The connection was interrupted. Retrying TaC9 {0} automatically (attempt {1} of 3)..." -f $RemoteVersion, ($attempt + 2))
                Start-Sleep -Milliseconds (1000 * ($attempt + 1))
            }
        }
    } finally {
        Remove-Item -LiteralPath $partial -Force -ErrorAction SilentlyContinue
    }
}

function Write-TaC9PremiumUpdateCheckStatus {
    param(
        [ValidateSet('startup', 'manual')][string]$Trigger,
        [string]$StartedUtc,
        [string]$RemoteVersion,
        [ValidateSet('checking', 'current', 'current-tool-warning', 'ahead-of-channel', 'ahead-of-channel-tool-warning', 'manifest-unavailable', 'download-unavailable', 'installer-unavailable', 'verification-failed', 'update-available', 'update-handed-off')][string]$Outcome,
        [string]$Sha256 = '',
        [string]$AttemptId = '',
        [string]$FailureCategory = '',
        [string]$Message = '',
        [bool]$Retryable = $false
    )
    try {
        # One replaced record allows support to diagnose the last check without
        # creating a growing history or persisting download links/customer data.
        $path = Join-Path $env:LOCALAPPDATA 'TaC9\Logs\LastUpdateCheck.json'
        Write-TaC9PremiumAtomicJsonFile -Path $path -Depth 3 -Value ([pscustomobject]@{
            schemaVersion = 1
            trigger = $Trigger
            startedUtc = $StartedUtc
            updatedUtc = [datetime]::UtcNow.ToString('o')
            currentVersion = [string]$script:TaC9AppVersion
            remoteVersion = $RemoteVersion
            sha256 = $Sha256
            outcome = $Outcome
            attemptId = $AttemptId
            failureCategory = $FailureCategory
            message = $Message
            retryable = $Retryable
        })
    } catch {
        # An unavailable diagnostic path must not block a verified update.
    }
}

function Enter-TaC9LicenseDetailsLock {
    $mutex = New-Object Threading.Mutex($false, (Get-TaC9PremiumAtomicMutexName -Path ($script:TaC9LicenseFile + '.details-transaction')))
    try {
        try { $acquired = $mutex.WaitOne(15000) } catch [Threading.AbandonedMutexException] { $acquired = $true }
        if (-not $acquired) { throw 'Timed out while updating saved license details.' }
        return $mutex
    } catch { $mutex.Dispose(); throw }
}

function Exit-TaC9LicenseDetailsLock {
    param($Mutex)
    if ($null -ne $Mutex) { try { $Mutex.ReleaseMutex() } finally { $Mutex.Dispose() } }
}

function Get-TaC9LicenseDetailsKeyHash {
    param([string]$LicenseKey)
    $sha = [Security.Cryptography.SHA256]::Create()
    try { return (($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($LicenseKey)) | ForEach-Object { $_.ToString('x2') }) -join '') }
    finally { $sha.Dispose() }
}

function ConvertTo-TaC9LicenseDisplayText {
    param($Value)
    $text = ([string]$Value -replace '[\x00-\x1f\x7f]', ' ').Trim()
    if ($text.Length -gt 160) { $text = $text.Substring(0,160) }
    return $text
}

function ConvertTo-TaC9LicenseDisplayDate {
    param($Value)
    $parsed = [DateTimeOffset]::MinValue
    if ($Value -is [datetime]) { return ([DateTimeOffset]$Value).ToString('o') }
    if ([DateTimeOffset]::TryParse([string]$Value, [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::RoundtripKind, [ref]$parsed)) { return $parsed.ToString('o') }
    return ''
}

function Get-TaC9LicenseDisplayProperty {
    param($Value,[string]$Name)
    if ($null -ne $Value) {
        $property = $Value.PSObject.Properties[$Name]
        if ($null -ne $property) { return $property.Value }
    }
    return $null
}

function Get-TaC9LicenseDisplayPaths {
    $records = @(Get-TaC9LicenseRecordPaths)
    return @($records | ForEach-Object { Join-Path (Split-Path -Parent $_) 'license-details.json' })
}

function Get-TaC9LicenseReadablePath {
    [void](Get-TaC9LicenseRecordPaths)
    return (Join-Path $script:TaC9LicenseMirrorRoot 'License Details.txt')
}

function Remove-TaC9LicenseReadableDetails {
    $path = Get-TaC9LicenseReadablePath
    # Exact files only; never follow a user-supplied path or remove a directory.
    try {
        if (Test-Path -LiteralPath $path -PathType Leaf) { Remove-Item -LiteralPath $path -Force -ErrorAction Stop }
    } catch { Write-TaC9PremiumErrorLog 'license-details' 'The existing readable license file is unavailable or in use. Protected license handling will continue.' }
}

function Get-TaC9LicenseDisplayState {
    param([string]$LicenseKey)
    $hash = Get-TaC9LicenseDetailsKeyHash $LicenseKey
    $state = [pscustomobject][ordered]@{
        version=1; revision=0L; license_key_hash=$hash; customer_name=''; name_source='';
        last_verified_at=''; issued_at=''; expires_at=''
    }
    foreach ($path in @(Get-TaC9LicenseDisplayPaths)) {
        try {
            $candidate = Read-TaC9PremiumJsonFile -Path $path -Attempts 1
            if ($null -eq $candidate -or [string](Get-TaC9LicenseDisplayProperty $candidate 'license_key_hash') -cne $hash) { continue }
            $revisionValue = Get-TaC9LicenseDisplayProperty $candidate 'revision'
            $revision = 0L
            if ($null -ne $revisionValue -and (-not [long]::TryParse([string]$revisionValue,[ref]$revision) -or $revision -lt 0 -or $revision -ge 9000000000000000L)) { continue }
            if ($revision -lt $state.revision) { continue }
            $state.revision = $revision
            $state.customer_name = ConvertTo-TaC9LicenseDisplayText (Get-TaC9LicenseDisplayProperty $candidate 'customer_name')
            $nameSource = Get-TaC9LicenseDisplayProperty $candidate 'name_source'
            $state.name_source = if ($nameSource -in @('local','server')) { [string]$nameSource } else { '' }
            $state.last_verified_at = ConvertTo-TaC9LicenseDisplayDate (Get-TaC9LicenseDisplayProperty $candidate 'last_verified_at')
            $state.issued_at = ConvertTo-TaC9LicenseDisplayDate (Get-TaC9LicenseDisplayProperty $candidate 'issued_at')
            $state.expires_at = ConvertTo-TaC9LicenseDisplayDate (Get-TaC9LicenseDisplayProperty $candidate 'expires_at')
        } catch { }
    }
    return $state
}

function Write-TaC9LicenseDisplayState {
    param($State)
    $State.revision = [long]$State.revision + 1L
    $saved = $false
    foreach ($path in @(Get-TaC9LicenseDisplayPaths)) {
        try { Write-TaC9PremiumAtomicJsonFile -Path $path -Value $State; $saved = $true } catch { }
    }
    if (-not $saved) { throw 'The license display information could not be saved.' }
}

function Write-TaC9LicenseReadableDetails {
    param($Details)
    $path = Get-TaC9LicenseReadablePath
    $directory = Split-Path -Parent $path
    New-Item -ItemType Directory -Path $directory -Force | Out-Null
    $temporary = Join-Path $directory ('License Details.txt.tmp.' + [Guid]::NewGuid().ToString('N'))
    $backup = $temporary + '.bak'
    $name = if ($Details.customerName) { $Details.customerName } else { 'Not provided' }
    $source = switch ($Details.nameSource) { 'local' { 'Entered on this PC' } 'server' { 'License server' } default { 'Not provided' } }
    $saved = if ($Details.savedAt) { $Details.savedAt } else { 'Not provided' }
    $verified = if ($Details.lastVerifiedAt) { $Details.lastVerifiedAt } else { 'Not provided' }
    $issued = if ($Details.issuedAt) { $Details.issuedAt } else { 'Not provided' }
    $expires = if ($Details.expiresAt) { $Details.expiresAt } else { 'Not provided' }
    $text = @(
        'TaC9 Suite - License Details', '',
        ('Customer / display name: ' + $name), ('Name source: ' + $source),
        ('License key: ' + $Details.licenseKey),
        ('Last saved on this PC: ' + $saved), ('Last verified online: ' + $verified),
        ('License issued: ' + $issued), ('License expires: ' + $expires), '',
        'This is a readable reference. It does not activate the Suite or grant access.',
        'The Suite keeps its protected activation record in license.tac9.',
        'This file contains your full license key. Keep it private.'
    ) -join "`r`n"
    try {
        [IO.File]::WriteAllText($temporary, $text + "`r`n", (New-Object Text.UTF8Encoding($false)))
        if (Test-Path -LiteralPath $path -PathType Leaf) { [IO.File]::Replace($temporary,$path,$backup,$true) }
        else { [IO.File]::Move($temporary,$path) }
    } finally {
        Remove-Item -LiteralPath $temporary,$backup -Force -ErrorAction SilentlyContinue
    }
}

function Update-TaC9LicenseDisplayDetails {
    param([string]$LicenseKey,[string]$SavedAt,[string]$CustomerName,[switch]$SetCustomerName,$ValidatedResponse)
    $state = Get-TaC9LicenseDisplayState -LicenseKey $LicenseKey
    if ($SetCustomerName) {
        $state.customer_name = ConvertTo-TaC9LicenseDisplayText $CustomerName
        $state.name_source = if ($state.customer_name) { 'local' } else { '' }
    }
    if ($null -ne $ValidatedResponse -and (Get-TaC9LicenseDisplayProperty $ValidatedResponse 'ok') -eq $true) {
        $state.last_verified_at = [DateTimeOffset]::UtcNow.ToString('o')
        $discordName = Get-TaC9LicenseDisplayProperty $ValidatedResponse 'customer_discord'
        if ($state.name_source -ne 'local' -and $discordName) {
            $state.customer_name = ConvertTo-TaC9LicenseDisplayText $discordName
            $state.name_source = 'server'
        }
        # These are license-server fields, never launcher-ticket expiry values.
        foreach ($field in @('issued_at','expires_at')) {
            if ($ValidatedResponse.PSObject.Properties.Name -contains $field) {
                $state.$field = ConvertTo-TaC9LicenseDisplayDate $ValidatedResponse.$field
            }
        }
    }
    try { Write-TaC9LicenseDisplayState -State $state }
    catch {
        if ($SetCustomerName) { throw 'The display name could not be saved. Your protected license is unchanged.' }
        Write-TaC9PremiumErrorLog 'license-details' 'Display metadata could not be saved. Protected license handling will continue.'
    }
    $details = [pscustomobject][ordered]@{
        hasKey=$true; customerName=$state.customer_name; nameSource=$state.name_source;
        licenseKey=$LicenseKey; savedAt=(ConvertTo-TaC9LicenseDisplayDate $SavedAt);
        lastVerifiedAt=$state.last_verified_at; issuedAt=$state.issued_at; expiresAt=$state.expires_at;
        detailsPath=''
    }
    try { Write-TaC9LicenseReadableDetails -Details $details; $details.detailsPath = Get-TaC9LicenseReadablePath }
    catch { Write-TaC9PremiumErrorLog 'license-details' 'The readable license file is unavailable or in use. Current protected key details remain available inside the Suite.' }
    return $details
}

function Get-TaC9LicenseDetails {
    param([string]$Root,[string]$CustomerName,[switch]$SetCustomerName)
    Initialize-TaC9StableData
    $mutex = Enter-TaC9LicenseDetailsLock
    try {
        $key = Get-TaC9SavedLicenseKey -Root $Root
        if ([string]::IsNullOrWhiteSpace($key)) {
            Remove-TaC9LicenseReadableDetails
            return [pscustomobject][ordered]@{hasKey=$false;customerName='';nameSource='';licenseKey='';savedAt='';lastVerifiedAt='';issuedAt='';expiresAt='';detailsPath=''}
        }
        $savedAt = [string]$script:TaC9LastLicenseReadSavedAt
        return (Update-TaC9LicenseDisplayDetails -LicenseKey $key -SavedAt $savedAt -CustomerName $CustomerName -SetCustomerName:$SetCustomerName)
    } finally { Exit-TaC9LicenseDetailsLock $mutex }
}

function Save-TaC9LicenseVerifiedDisplayDetails {
    param([string]$Root,[string]$LicenseKey,$ValidatedResponse)
    $mutex = Enter-TaC9LicenseDetailsLock
    try {
        # A delayed response for a replaced key must not restore its old details.
        $current = Get-TaC9SavedLicenseKey -Root $Root
        if (-not [string]::Equals($current,$LicenseKey,[StringComparison]::Ordinal)) { return }
        $details = Get-TaC9LicenseDetails -Root $Root
        [void](Update-TaC9LicenseDisplayDetails -LicenseKey $current -SavedAt $details.savedAt -ValidatedResponse $ValidatedResponse)
    } finally { Exit-TaC9LicenseDetailsLock $mutex }
}

function Test-TaC9SuiteRequiresLicense { return $false }

function Test-TaC9SuiteLicenseFreeRuntime {
    $context = $null
    try {
        $context = Get-TaC9PackageRuntimeContext
        return $null -ne $context
    } catch { return $false }
    finally {
        if ($null -ne $context) {
            if ($context.SessionBytes) { [Array]::Clear($context.SessionBytes,0,$context.SessionBytes.Length) }
            if ($context.RuntimeKey) { [Array]::Clear($context.RuntimeKey,0,$context.RuntimeKey.Length) }
        }
    }
}

function Invoke-TaC9PremiumUpdate {
    param(
        [string]$ProgressFile, [ValidateSet('startup', 'manual')][string]$Trigger = 'manual',
        [string]$AttemptId = '', [string]$ApprovedVersion = '', [string]$ApprovedSha256 = '',
        [switch]$ApproveTools
    )
    $expectedHash = ''
    # Tool updates and Suite installation require separate manual choices.
    $toolsRequested = $Trigger -eq 'manual' -and $ApproveTools -and !$ApprovedVersion -and !$ApprovedSha256
    $startedUtc = [datetime]::UtcNow.ToString('o')
    $checkedRemoteVersion = ''
    $outcome = 'verification-failed'
    $failureCategory = 'channel-config'
    $message = 'The Suite update channel is unavailable. Download the current Suite from its official GitHub release if this continues.'
    $retryable = $false
    $staged = ''
    Write-TaC9PremiumUpdateCheckStatus -Trigger $Trigger -StartedUtc $startedUtc -RemoteVersion '' -Outcome 'checking' -AttemptId $AttemptId
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        Write-TaC9PremiumProgress $ProgressFile 8 'Signed release channel' 'Reading the TaC9 update channel...'
        $channel = Get-TaC9UpdateChannel
        if ($null -eq $channel -or [string]::IsNullOrWhiteSpace([string]$channel.manifest_url)) {
            throw 'The signed suite update channel is not configured.'
        }

        $manifestUri = [uri]([string]$channel.manifest_url)
        if ($manifestUri.Scheme -ne 'https') { throw 'The update manifest must use HTTPS.' }
        Write-TaC9PremiumProgress $ProgressFile 18 'Signed release channel' 'Downloading the signed release manifest...'
        try {
            $manifestResponse = Get-TaC9PremiumFreshManifest -Uri $manifestUri
        } catch {
            $outcome = 'manifest-unavailable'
            $failureCategory = 'manifest-network'
            $retryable = Test-TaC9PremiumTransientUpdateFailure -Exception $_.Exception
            $message = 'The update server could not be reached. Check the internet connection; the Suite will retry temporary connection failures automatically.'
            Write-TaC9PremiumErrorLog 'suite-update-channel' $_.Exception.Message
            Write-TaC9PremiumProgress $ProgressFile 50 'Update server unavailable' 'The signed release manifest is not currently reachable. The installed verified suite remains ready.'
            Write-TaC9PremiumProgress $ProgressFile 100 'Suite update check unavailable' 'No updates were installed. Check your connection and try again.'
            return 8
        }
        $failureCategory = 'manifest-validation'
        $message = 'The update information could not be authenticated. The current Suite was kept; no unverified update was installed.'
        $manifestText = if ($manifestResponse.Content -is [byte[]]) { [Text.Encoding]::UTF8.GetString($manifestResponse.Content) } else { [string]$manifestResponse.Content }
        if ((Get-Command ConvertFrom-Json).Parameters.ContainsKey('DateKind')) {
            $manifest = $manifestText | ConvertFrom-Json -DateKind String
        } else {
            $manifest = $manifestText | ConvertFrom-Json
        }
        foreach ($required in @('version', 'package_url', 'sha256', 'published_at', 'signature')) {
            if ([string]::IsNullOrWhiteSpace([string]$manifest.$required)) { throw "Manifest field is missing: $required" }
        }
        if (-not (Test-TaC9ManifestSignature -Manifest $manifest)) { throw 'The update manifest signature is invalid.' }

        $remoteVersion = [version]([string]$manifest.version)
        $checkedRemoteVersion = [string]$remoteVersion
        if ([string]$manifest.sha256 -notmatch '\A[0-9A-Fa-f]{64}\z') { throw 'Invalid package digest.' }
        $expectedHash = ([string]$manifest.sha256).ToUpperInvariant()
        if ($remoteVersion -lt $script:TaC9AppVersion) {
            $failureCategory = ''; $message = ''; $retryable = $false
            $versionDetail = "Installed TaC9: $($script:TaC9AppVersion). Published release: $remoteVersion. The newer installed build was kept."
            Write-TaC9PremiumProgress $ProgressFile 50 'Installed build is newer than the release' $versionDetail
            $toolExit = if ($toolsRequested) { Invoke-TaC9PremiumToolUpdates -ProgressFile $ProgressFile } else { 0 }
            $outcome = if ($toolExit -eq 0) { 'ahead-of-channel' } else { 'ahead-of-channel-tool-warning' }
            if ($toolExit -ne 0) {
                $versionDetail += ' One or more supported tool checks were unavailable.'
                $failureCategory = 'tool-catalog'
                $message = 'The installed Suite is newer than the published release. Optional tool update checks could not finish; existing verified tools remain available.'
            }
            Write-TaC9PremiumProgress $ProgressFile 100 'Installed build is newer than the release' $versionDetail
            return $toolExit
        }
        if ($remoteVersion -eq $script:TaC9AppVersion) {
            $failureCategory = ''; $message = ''; $retryable = $false
            Write-TaC9PremiumProgress $ProgressFile 50 'Suite is current' "TaC9 $($script:TaC9AppVersion) is the current signed suite build."
            $toolExit = if ($toolsRequested) { Invoke-TaC9PremiumToolUpdates -ProgressFile $ProgressFile } else { 0 }
            $outcome = if ($toolExit -eq 0) { 'current' } else { 'current-tool-warning' }
            if ($toolExit -ne 0) {
                $failureCategory = 'tool-catalog'
                $message = 'The Suite is up to date. Optional tool update checks could not finish; existing verified tools remain available.'
            }
            if (!$toolsRequested) { Write-TaC9PremiumProgress $ProgressFile 100 'Suite is current' 'No changes were made.' }
            return $toolExit
        }

        $packageUri = [uri]([string]$manifest.package_url)
        if ($packageUri.Scheme -ne 'https') { throw 'The update package must use HTTPS.' }
        # Recheck the signed identity on every request. Never take a download
        # URL from the caller or install a release that replaced the offer.
        if ($Trigger -ne 'manual' -or $ApproveTools -or $ApprovedVersion -cne $checkedRemoteVersion -or $ApprovedSha256 -ne $expectedHash) {
            $outcome = 'update-available'
            $failureCategory = ''
            $message = "TaC9 $remoteVersion is available. Review the update before installing it."
            Write-TaC9PremiumProgress $ProgressFile 100 'Suite update available' $message
            return 41
        }
        $failureCategory = 'package-storage'
        $message = 'The update could not be saved. Check free disk space and allow the Suite to write its update folder, then try again.'
        $updateRoot = Join-Path $env:ProgramData 'TaC9\V3\Update\Staging'
        New-Item -ItemType Directory -Force -Path $updateRoot -ErrorAction Stop | Out-Null
        # Separate launch instances must never overwrite each other's package.
        $staged = Join-Path $updateRoot ("TaC9-{0}-{1}-{2}.exe" -f $remoteVersion, $PID, [Guid]::NewGuid().ToString('N'))
        Write-TaC9PremiumProgress $ProgressFile 34 'Update found' "Downloading and verifying TaC9 $remoteVersion..."
        try {
            Receive-TaC9PremiumUpdatePackage -Uri $packageUri -Destination $staged -ProgressFile $ProgressFile -RemoteVersion ([string]$remoteVersion)
        } catch {
            $outcome = 'download-unavailable'
            $failureCategory = 'package-network'
            $retryable = Test-TaC9PremiumTransientUpdateFailure -Exception $_.Exception
            $message = 'The update download did not finish. Check the internet connection; the Suite will retry temporary connection failures automatically.'
            if ($_.Exception -is [UnauthorizedAccessException] -or $_.Exception -is [IO.IOException]) {
                $failureCategory = 'package-storage'
                $message = 'The update could not be saved. Check free disk space and allow the Suite to write its update folder, then try again.'
            }
            throw
        }

        $failureCategory = 'package-validation'
        $message = 'The downloaded update could not be authenticated. The current Suite was kept; no unverified update was installed.'
        $retryable = $false
        Write-TaC9PremiumProgress $ProgressFile 72 'Authenticating download' 'Checking the signed manifest hash and protected package footer...'
        $actualHash = Get-TaC9FileSha256 $staged
        if ($actualHash -ne $expectedHash) {
            Remove-Item -LiteralPath $staged -Force -ErrorAction SilentlyContinue
            throw 'The downloaded update hash does not match the signed manifest.'
        }
        $verify = Start-Process -FilePath $staged -ArgumentList '--verify' -WindowStyle Hidden -PassThru -Wait -ErrorAction Stop
        if ($verify.ExitCode -ne 0) {
            Remove-Item -LiteralPath $staged -Force -ErrorAction SilentlyContinue
            throw 'The downloaded TaC9 package failed its internal authentication check.'
        }

        $failureCategory = 'installer'
        $message = 'The verified update could not start installing. Close the Suite and reopen it; if this continues, use the current official GitHub download.'
        $target = Resolve-TaC9InstalledPackagePath
        if ([string]::IsNullOrWhiteSpace($target)) { throw 'The installed TaC9 package path could not be found.' }
        $helper = Join-Path $Root 'Update\TaC9 Update Helper.exe'
        if (-not (Test-Path -LiteralPath $helper -PathType Leaf)) { throw 'The compiled TaC9 update helper is missing.' }
        $outerPid = 0
        try { $outerPid = [int][Environment]::GetEnvironmentVariable('TAC9_PACKAGE_PID', 'Process') } catch {}
        $helperArguments = @(
            '-Target', ('"' + $target + '"'),
            '-Package', ('"' + $staged + '"'),
            '-ExpectedHash', $expectedHash,
            '-TargetVersion', ('"' + [string]$remoteVersion + '"'),
            '-ParentPid', $PID,
            '-OuterPid', $outerPid
        ) -join ' '
        Write-TaC9PremiumProgress $ProgressFile 100 'Update authenticated' 'Handing the verified package to the rollback-safe installer...'
        $helperStart = @{
            FilePath = $helper
            ArgumentList = $helperArguments
            WorkingDirectory = (Split-Path -Parent $helper)
            WindowStyle = 'Hidden'
            ErrorAction = 'Stop'
        }
        if (-not (Test-TaC9PremiumGatewayAdmin)) { $helperStart.Verb = 'RunAs' }
        Start-Process @helperStart | Out-Null
        $outcome = 'update-handed-off'
        $failureCategory = ''; $message = ''; $retryable = $false
        return 42
    } catch {
        if ($failureCategory -eq 'installer') { $outcome = 'installer-unavailable' }
        Write-TaC9PremiumErrorLog 'suite-update' $_.Exception.Message
        Write-TaC9PremiumProgress $ProgressFile 100 'Update check warning' $message
        return 8
    } finally {
        if ($outcome -ne 'update-handed-off' -and -not [string]::IsNullOrWhiteSpace($staged)) {
            Remove-Item -LiteralPath $staged -Force -ErrorAction SilentlyContinue
        }
        Write-TaC9PremiumUpdateCheckStatus -Trigger $Trigger -StartedUtc $startedUtc -RemoteVersion $checkedRemoteVersion -Sha256 $expectedHash -Outcome $outcome -AttemptId $AttemptId -FailureCategory $failureCategory -Message $message -Retryable $retryable
    }
}

function Test-TaC9PremiumGatewayAdmin {
    try {
        $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
        $principal = New-Object Security.Principal.WindowsPrincipal($identity)
        return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    } catch { return $false }
}

function Write-TaC9PremiumGatewayResult {
    param(
        [string]$Path,
        [bool]$Success,
        [string]$Message,
        [object]$Data = $null,
        [int]$ExitCode = 0
    )
    if ([string]::IsNullOrWhiteSpace($Path)) { return }
    try {
        [pscustomobject]@{
            success = $Success
            message = $Message
            exitCode = $ExitCode
            data = $Data
            completedUtc = [datetime]::UtcNow.ToString('o')
        } | ConvertTo-Json -Depth 8 -Compress | Set-Content -LiteralPath $Path -Encoding UTF8 -Force
    } catch {}
}

function Write-TaC9PremiumGatewaySupportEvent {
    param([string]$Label, [bool]$Success, [int]$ExitCode)
    if ($Success -and $ExitCode -eq 0) { return }
    try {
        $root = Join-Path $env:LOCALAPPDATA 'TaC9\Support Logs'
        New-Item -ItemType Directory -Path $root -Force | Out-Null
        $status = if ($Success) { 'SUCCESS' } else { 'STOPPED SAFELY' }
        Add-Content -LiteralPath (Join-Path $root 'GPU Activity.log') -Value ('{0} | {1} | {2} | code {3}' -f (Get-Date).ToString('yyyy-MM-dd HH:mm:ss'), $Label, $status, $ExitCode) -Encoding UTF8 -Force
    } catch {}
}

function Invoke-TaC9PremiumDirectGpuOpen {
    param([string]$Action, [string]$ResultFile, [string]$ProgressFile)
    try {
        if ($Action -eq 'npi-open') {
            $folder = Join-Path $Root 'Apps\GPU\Included Files\NVIDIA Profile Inspector'
            $executable = Join-Path $folder 'nvidiaProfileInspector.exe'
            $profile = Join-Path $folder '617.42.txt'
            if (-not (Test-Path -LiteralPath $executable -PathType Leaf) -or -not (Test-Path -LiteralPath $profile -PathType Leaf)) {
                throw 'The verified NVIDIA Profile Inspector package or TaC9 profile is missing.'
            }
            $running = @(Get-Process -Name 'nvidiaProfileInspector' -ErrorAction SilentlyContinue | Select-Object -First 1)
            if ($running.Count -eq 0) { Start-Process -FilePath $executable -WorkingDirectory $folder | Out-Null }
            else {
                try { (New-Object -ComObject WScript.Shell).AppActivate([int]$running[0].Id) | Out-Null } catch {}
            }
            $version = [string](Get-Item -LiteralPath $executable).VersionInfo.ProductVersion
            Write-TaC9PremiumProgress $ProgressFile 100 'NVIDIA Profile Inspector ready' 'The verified portable NVIDIA Profile Inspector was opened.'
            Write-TaC9PremiumGatewayResult $ResultFile $true 'The verified portable NVIDIA Profile Inspector was opened.' ([pscustomobject]@{ version=$version; profile='617.42.txt' }) 0
            Write-TaC9PremiumGatewaySupportEvent 'Open NVIDIA Profile Inspector' $true 0
            return 0
        }

        if ($Action -eq 'ncp') {
            $app = @(Get-StartApps -ErrorAction SilentlyContinue | Where-Object { [string]$_.Name -eq 'NVIDIA Control Panel' } | Select-Object -First 1)
            if ($app.Count -eq 0 -or [string]::IsNullOrWhiteSpace([string]$app[0].AppID)) { throw 'NVIDIA Control Panel is not installed.' }
            Start-Process -FilePath 'explorer.exe' -ArgumentList ('shell:AppsFolder\' + [string]$app[0].AppID) | Out-Null
            Write-TaC9PremiumProgress $ProgressFile 100 'NVIDIA Control Panel ready' 'NVIDIA Control Panel was opened in the foreground.'
            Write-TaC9PremiumGatewayResult $ResultFile $true 'NVIDIA Control Panel was opened in the foreground.' $null 0
            Write-TaC9PremiumGatewaySupportEvent 'Open NVIDIA Control Panel' $true 0
            return 0
        }
        return 4
    } catch {
        Write-TaC9PremiumProgress $ProgressFile 100 'GPU tool stopped safely' $_.Exception.Message
        Write-TaC9PremiumGatewayResult $ResultFile $false $_.Exception.Message $null 12
        Write-TaC9PremiumGatewaySupportEvent $(if ($Action -eq 'ncp') { 'Open NVIDIA Control Panel' } else { 'Open NVIDIA Profile Inspector' }) $false 12
        return 12
    }
}

function Get-TaC9WindowsFreeActionIdentity {
    param([string]$Action)
    switch -Exact ($Action) {
        { $_ -in @('query-personal-tweaks','apply-personal-tweak','reset-personal-tweak','undo-personal-tweak',
                'query-startup-apps','set-startup-app','query-scheduled-tasks','set-scheduled-task',
                'query-preferences','set-preference','query-cleanup-scan','cleanup-selected','cleanup-open-folder',
                'query-nic-game-session','query-nic-gaming','apply-nic-gaming','restore-nic-gaming','query-nic-connection',
                'query-nic-path-test','enable-nic-teredo','restore-nic-teredo','launch-mw4') } {
            return ('windows_free_' + $Action.ToLowerInvariant())
        }
    }
    return ''
}

function Invoke-TaC9PremiumLaunch {
    param(
        [string]$Target,
        [string]$Action,
        [string]$RequestFile = '',
        [string]$ResultFile = '',
        [string]$ProgressFile = '',
        [bool]$SessionOnly = $false
    )
    $routes = @{
        windows = @{ Path = 'Apps\Windows\TaC9 Windows Engine.exe'; App = 'windows'; Name = 'Windows Engine'; Licensed = $true }
        gpu = @{ Path = 'Apps\GPU\TaC9 GPU Engine.exe'; App = 'gpu_debloat'; Name = 'GPU Engine'; Licensed = $true }
        islc = @{ Path = 'Apps\ISLC\TaC9 ISLC Engine.exe'; App = 'islc'; Name = 'ISLC Engine'; Licensed = $true }
        debloat = @{ Path = 'Apps\Debloat\TaC9 Debloat Engine.exe'; App = 'windows'; Name = 'Debloat Engine'; Licensed = $true }
        appupdater = @{ Path = 'Apps\AppUpdater\TaC9 App Updater Engine.exe'; App = 'windows'; Name = 'App Updater'; Licensed = $true }
        cod = @{ Path = 'Apps\COD Config Installer\TaC-_-9s COD Config Installer.exe'; App = ''; Name = 'COD Config Installer'; Licensed = $false }
    }
    $key = ([string]$Target).Trim().ToLowerInvariant()
    if (-not $routes.ContainsKey($key)) { return 4 }
    $route = $routes[$key]
    $path = Join-Path $Root ([string]$route.Path)
    # Free profile apply and its read-only status use separate child identities.
    # Paid builds validate the license before issuing a general engine ticket.
    $Action = ([string]$Action).Trim().ToLowerInvariant()
    if ($key -eq 'appupdater' -and $Action -notin @('scan','exclude','update','setup','open-logs')) {
        Write-TaC9PremiumProgress $ProgressFile 100 'Action unavailable' 'App Updater did not receive a supported action.'
        return 4
    }
    $freeGpuApp = ''
    if ($key -eq 'gpu') {
        if ($Action -eq 'npi') { $freeGpuApp = 'gpu_npi_free' }
        elseif ($Action -eq 'query-state') { $freeGpuApp = 'gpu_state_free' }
    }
    $freeActionIdentity = $freeGpuApp
    if ($key -eq 'windows' -and (Get-Command Get-TaC9WindowsFreeActionIdentity -CommandType Function -ErrorAction SilentlyContinue)) {
        $freeActionIdentity = Get-TaC9WindowsFreeActionIdentity $Action
    }
    $requiresLicense = [bool]$route.Licensed -and [string]::IsNullOrWhiteSpace($freeActionIdentity) -and (Test-TaC9SuiteRequiresLicense)
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
        Write-TaC9PremiumErrorLog 'launch' "Missing premium engine: $path"
        return 5
    }

    if ($requiresLicense) {
        $licenseReady = if ($SessionOnly) {
            Test-TaC9PremiumSession ([string]$route.App)
        } else {
            Test-TaC9PremiumLicense ([string]$route.App)
        }
        if (-not $licenseReady) {
            $detail = if ($SessionOnly) {
                'The startup license session is unavailable. Restart TaC9 so access can be checked once before the suite opens.'
            } else {
                'Open the premium License panel to save or verify the TaC9 key.'
            }
            Write-TaC9PremiumProgress $ProgressFile 100 'License required' $detail
            return 10
        }
    }

    if ($key -in @('windows','gpu','islc','debloat','cod','appupdater') -and [string]::IsNullOrWhiteSpace($Action)) {
        Write-TaC9PremiumErrorLog 'launch' "A premium action is required for the private $key engine."
        Write-TaC9PremiumProgress $ProgressFile 100 'Action required' 'The premium page did not send an operation name.'
        return 4
    }

    if ($key -eq 'gpu' -and $Action -in @('npi-open','ncp')) {
        if (-not $requiresLicense -and -not (Test-TaC9SuiteLicenseFreeRuntime)) { return 10 }
        return (Invoke-TaC9PremiumDirectGpuOpen -Action $Action -ResultFile $ResultFile -ProgressFile $ProgressFile)
    }

    $launchTicket = ''
    if ([bool]$route.Licensed) {
        try {
            if ($requiresLicense) {
                $launchTicket = New-TaC9LaunchTicket -App ([string]$route.App) -LicenseKey $script:Key -HwidHash (HWID)
            } else {
                $ticketApp = if ($freeActionIdentity) { $freeActionIdentity } else { [string]$route.App }
                $launchTicket = New-TaC9LaunchTicket -App $ticketApp -LicenseKey '' -HwidHash ''
            }
        } catch {
            if ($launchTicket) { Remove-Item -LiteralPath $launchTicket -Force -ErrorAction SilentlyContinue }
            Write-TaC9PremiumErrorLog 'launch-ticket' $_.Exception.Message
            Write-TaC9PremiumProgress $ProgressFile 100 'Protected launch stopped' $_.Exception.Message
            return 10
        }
    }

    $childArguments = New-Object Collections.Generic.List[string]
    if (-not [string]::IsNullOrWhiteSpace($launchTicket)) {
        $childArguments.Add('premium-ticket-file')
        $childArguments.Add($launchTicket)
    }
    if (-not [string]::IsNullOrWhiteSpace($Action)) {
        $childArguments.Add('premium-action')
        $childArguments.Add([string]$Action)
        if (-not [string]::IsNullOrWhiteSpace($RequestFile)) { $childArguments.Add('premium-request-file'); $childArguments.Add($RequestFile) }
        if (-not [string]::IsNullOrWhiteSpace($ResultFile)) { $childArguments.Add('premium-result-file'); $childArguments.Add($ResultFile) }
        if (-not [string]::IsNullOrWhiteSpace($ProgressFile)) { $childArguments.Add('progress-file'); $childArguments.Add($ProgressFile) }
    }
    $process = $null
    try {
        $argumentText = if ($childArguments.Count -gt 0) { Join-TaC9Args $childArguments.ToArray() } else { '' }
        # GPU profile writes still need administrator rights when no key is required.
        $needsElevation = [bool]$route.Licensed -and $key -ne 'appupdater' -and -not (Test-TaC9PremiumGatewayAdmin)
        if ($needsElevation) {
            $start = @{
                FilePath = $path
                WorkingDirectory = (Split-Path -Parent $path)
                PassThru = $true
                Verb = 'RunAs'
            }
            if (-not [string]::IsNullOrWhiteSpace($argumentText)) { $start.ArgumentList = $argumentText }
            if (-not [string]::IsNullOrWhiteSpace($Action)) { $start.WindowStyle = 'Hidden' }
            $process = Start-Process @start
        } else {
            $startInfo = New-Object Diagnostics.ProcessStartInfo
            $startInfo.FileName = $path
            $startInfo.WorkingDirectory = Split-Path -Parent $path
            $startInfo.Arguments = $argumentText
            $startInfo.UseShellExecute = $false
            $startInfo.CreateNoWindow = $true
            $startInfo.WindowStyle = [Diagnostics.ProcessWindowStyle]::Hidden
            $process = [Diagnostics.Process]::Start($startInfo)
        }
        if ($null -eq $process) { return 7 }
        if (-not [string]::IsNullOrWhiteSpace($Action)) {
            $process.WaitForExit()
            if (-not [string]::IsNullOrWhiteSpace($launchTicket)) { Remove-Item -LiteralPath $launchTicket -Force -ErrorAction SilentlyContinue }
            return [int]$process.ExitCode
        }
        return 0
    } catch {
        if (-not [string]::IsNullOrWhiteSpace($launchTicket)) { Remove-Item -LiteralPath $launchTicket -Force -ErrorAction SilentlyContinue }
        Write-TaC9PremiumErrorLog 'launch' ("{0}: {1}" -f [string]$route.Name, $_.Exception.Message)
        return 7
    } finally {
        if ($launchTicket -and ($null -eq $process -or -not [string]::IsNullOrWhiteSpace($Action))) {
            Remove-Item -LiteralPath $launchTicket -Force -ErrorAction SilentlyContinue
        }
    }
}

function Invoke-TaC9PremiumCommand {
    param([object[]]$Values)
    if ($Values.Count -eq 0) { return $null }
    $command = ([string]$Values[0]).TrimStart('-').ToLowerInvariant()
    if (-not $command.StartsWith('premium-', [StringComparison]::OrdinalIgnoreCase)) { return $null }
    try {
        switch ($command) {
            'premium-update-auto' {
                return (Invoke-TaC9PremiumUpdate -ProgressFile (Get-TaC9PremiumArgument $Values 'progress-file') -Trigger 'startup' -AttemptId (Get-TaC9PremiumArgument $Values 'update-attempt-id'))
            }
            'premium-update-manual' {
                $options = @{
                    Trigger = 'manual'
                    ProgressFile = Get-TaC9PremiumArgument $Values 'progress-file'
                    AttemptId = Get-TaC9PremiumArgument $Values 'update-attempt-id'
                    ApprovedVersion = Get-TaC9PremiumArgument $Values 'approved-version'
                    ApprovedSha256 = Get-TaC9PremiumArgument $Values 'approved-sha256'
                    ApproveTools = (Get-TaC9PremiumArgument $Values 'approve-tools') -ceq '1'
                }
                return (Invoke-TaC9PremiumUpdate @options)
            }
            'premium-launch' {
                return (Invoke-TaC9PremiumLaunch `
                    -Target (Get-TaC9PremiumArgument $Values 'premium-launch') `
                    -Action (Get-TaC9PremiumArgument $Values 'premium-action') `
                    -RequestFile (Get-TaC9PremiumArgument $Values 'premium-request-file') `
                    -ResultFile (Get-TaC9PremiumArgument $Values 'premium-result-file') `
                    -ProgressFile (Get-TaC9PremiumArgument $Values 'progress-file') `
                    -SessionOnly ((Get-TaC9PremiumArgument $Values 'premium-session-only') -eq '1'))
            }
            'premium-save-key-file' {
                $keyFile = Get-TaC9PremiumArgument $Values 'premium-save-key-file'
                if (-not (Test-Path -LiteralPath $keyFile -PathType Leaf)) { return 11 }
                $key = ([IO.File]::ReadAllText($keyFile,[Text.Encoding]::UTF8)).Trim()
                if ([string]::IsNullOrWhiteSpace($key)) { return 11 }
                $nameFile = Get-TaC9PremiumArgument $Values 'customer-name-file'
                if ($nameFile -and -not (Test-Path -LiteralPath $nameFile -PathType Leaf)) { return 11 }
                SaveKey $key
                $savedKey = Get-TaC9SavedLicenseKey -Root $Root
                if (-not [string]::Equals($savedKey,$key,[StringComparison]::Ordinal) -or -not (Test-TaC9SavedLicenseCopies -LicenseKey $key)) { return 12 }
                if ($nameFile) { [void](Get-TaC9LicenseDetails -Root $Root -CustomerName ([IO.File]::ReadAllText($nameFile,[Text.Encoding]::UTF8)) -SetCustomerName) }
                return 0
            }
            'premium-license-details' {
                $resultFile = Get-TaC9PremiumArgument $Values 'result-file'
                if ([string]::IsNullOrWhiteSpace($resultFile)) { return 11 }
                Write-TaC9PremiumAtomicJsonFile -Path $resultFile -Value (Get-TaC9LicenseDetails -Root $Root)
                return 0
            }
            'premium-license-name-file' {
                $nameFile = Get-TaC9PremiumArgument $Values 'premium-license-name-file'
                if (-not (Test-Path -LiteralPath $nameFile -PathType Leaf)) { return 11 }
                $details = Get-TaC9LicenseDetails -Root $Root -CustomerName ([IO.File]::ReadAllText($nameFile,[Text.Encoding]::UTF8)) -SetCustomerName
                return $(if ($details.hasKey) { 0 } else { 11 })
            }
            'premium-license-open-details' {
                $details = Get-TaC9LicenseDetails -Root $Root
                if (-not $details.hasKey) { return 11 }
                if ([string]::IsNullOrWhiteSpace($details.detailsPath)) { return 12 }
                Start-Process -FilePath $details.detailsPath | Out-Null
                return 0
            }
            'premium-clear-key' {
                function UI {}
                ClearSavedKey
                return 0
            }
            'premium-hwid-file' {
                $resultFile = Get-TaC9PremiumArgument $Values 'premium-hwid-file'
                Set-Content -LiteralPath $resultFile -Value (HWID) -Encoding UTF8 -Force
                return 0
            }
            'premium-license-status' {
                $resultFile = Get-TaC9PremiumArgument $Values 'premium-license-status'
                LoadKey
                Set-Content -LiteralPath $resultFile -Value $(if ([string]::IsNullOrWhiteSpace($script:Key)) { 'MISSING' } else { 'SAVED' }) -Encoding ASCII -Force
                return 0
            }
            'premium-license-check' {
                $app = ([string](Get-TaC9PremiumArgument $Values 'license-app')).Trim().ToLowerInvariant()
                $resultFile = Get-TaC9PremiumArgument $Values 'result-file'
                if ($app -notin @('windows','gpu_debloat','islc') -or [string]::IsNullOrWhiteSpace($resultFile)) { return 11 }
                if (-not (Test-TaC9SuiteRequiresLicense)) {
                    if (-not (Test-TaC9SuiteLicenseFreeRuntime)) { return 10 }
                    Set-Content -LiteralPath $resultFile -Value 'FREE' -Encoding ASCII -Force
                    return 0
                }
                $valid = Test-TaC9PremiumLicense $app
                Set-Content -LiteralPath $resultFile -Value $(if ($valid) { 'VALID' } else { 'MISSING' }) -Encoding ASCII -Force
                return $(if ($valid) { 0 } else { 10 })
            }
            'premium-license-request' {
                LoadKey
                $requestPath = Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'TaC9_License_Request.txt'
                @(
                    'TaC9 License / HWID Request',
                    ('Created: ' + (Get-Date).ToString('o')),
                    'Request type: HWID reset / Renewal / Activation help',
                    'Requested access: Windows / GPU / ISLC / Debloat / Suite',
                    ('Saved key present: ' + (-not [string]::IsNullOrWhiteSpace($script:Key))),
                    ('License key: ' + $(if ([string]::IsNullOrWhiteSpace($script:Key)) { 'Not saved' } else { $script:Key })),
                    'HWID:',
                    (HWID),
                    '',
                    'Instructions: Attach this file to a private TaC9 Discord support ticket. It may contain your license key; do not post it publicly.'
                ) | Set-Content -LiteralPath $requestPath -Encoding UTF8 -Force
                Start-Process -FilePath $requestPath | Out-Null
                return 0
            }
        }
    } catch {
        Write-TaC9PremiumErrorLog 'command' $_.Exception.Message
        return 12
    }
    return 4
}

$script:TaC9PremiumExitCode = Invoke-TaC9PremiumCommand -Values @($args)
if ($null -ne $script:TaC9PremiumExitCode) { exit ([int]$script:TaC9PremiumExitCode) }
LoadKey
$form=New-Object Windows.Forms.Form; $script:LauncherForm = $form; try { $form.Icon = [Drawing.Icon]::ExtractAssociatedIcon([Environment]::GetCommandLineArgs()[0]) } catch {} $form.Text="TaC-_-9s Opti App"; $form.Size=Sz 1400 900; $form.MinimumSize=Sz 1100 720; $form.StartPosition="CenterScreen"; $form.WindowState="Maximized"; $form.BackColor=$script:TaC9Dark; Set-TaC9LauncherBackground $form
$script:LauncherTitleHeader = $null  # V7: no separate title picture; title is built into fullscreen background
$title=New-Object Windows.Forms.Label; $title.Visible=$false
$sub=New-Object Windows.Forms.Label; $sub.Visible=$false
$lbl=New-Object Windows.Forms.Label; $lbl.Text="License Key"; $lbl.Font=Font 9 ([Drawing.FontStyle]::Bold); $lbl.ForeColor=$script:TaC9Yellow; $lbl.Location=Pt 40 285; $lbl.Size=Sz 110 22; $form.Controls.Add($lbl)
$keyBox=New-Object Windows.Forms.TextBox; $keyBox.Font=Font 10; $keyBox.BackColor=[Drawing.Color]::FromArgb(8,14,28); $keyBox.ForeColor=$script:TaC9Text; $keyBox.BorderStyle="FixedSingle"; $keyBox.Location=Pt 155 283; $keyBox.Size=Sz 430 28; $keyBox.Text=$script:Key; $form.Controls.Add($keyBox)
$save=New-Object Windows.Forms.Button; $save.Text="Save Key"; $save.Location=Pt 600 281; $save.Size=Sz 110 32; BtnStyle $save "green"; $form.Controls.Add($save)
$hw=New-Object Windows.Forms.Button; $hw.Text="Show HWID"; $hw.Location=Pt 725 281; $hw.Size=Sz 120 32; BtnStyle $hw "blue"; $form.Controls.Add($hw)
$clear=New-Object Windows.Forms.Button; $clear.Text="Clear Key"; $clear.Location=Pt 860 281; $clear.Size=Sz 120 32; BtnStyle $clear "blue"; $form.Controls.Add($clear)
$update=New-Object Windows.Forms.Button; $update.Text="Check for Updates"; $update.Location=Pt 995 281; $update.Size=Sz 170 32; BtnStyle $update "blue"; $form.Controls.Add($update)
$statPanel=New-Object Windows.Forms.Panel; $statPanel.Location=Pt 40 335; $statPanel.Size=Sz 1180 124; $statPanel.BackColor=$script:TaC9Panel; $statPanel.BorderStyle="FixedSingle"; $form.Controls.Add($statPanel)
$stat=New-Object Windows.Forms.Label; $stat.Text="Status: Not checked"; $stat.Font=Font 12 ([Drawing.FontStyle]::Bold); $stat.ForeColor=[Drawing.Color]::Gold ; $stat.Location=Pt 16 14; $stat.Size=Sz 770 25; $statPanel.Controls.Add($stat)
$allow=New-Object Windows.Forms.Label; $allow.Text="Allowed apps: save license key, then open an app"; $allow.Font=Font 9 ([Drawing.FontStyle]::Bold); $allow.ForeColor=[Drawing.Color]::FromArgb(255,213,45 ); $allow.Location=Pt 16 45; $allow.Size=Sz 770 22; $statPanel.Controls.Add($allow)
$guide1=New-Object Windows.Forms.Label; $guide1.Text="How to use: paste license key -> Save Key -> open your purchased app."; $guide1.Font=Font 8.5 ([Drawing.FontStyle]::Bold); $guide1.ForeColor=$script:TaC9Yellow; $guide1.Location=Pt 16 70; $guide1.Size=Sz 1100 22; $statPanel.Controls.Add($guide1)
$guide2=New-Object Windows.Forms.Label; $guide2.Text="License/HWID help: click Create License Request, then make a Discord ticket with the file.  "; $guide2.Font=Font 8.5 ([Drawing.FontStyle]::Bold); $guide2.ForeColor=[Drawing.Color]::FromArgb(255,213,45 ); $guide2.Location=Pt 16 94; $guide2.Size=Sz 1100 22; $statPanel.Controls.Add($guide2)
try { Add-TaC9MainDashboard $Root $statPanel $stat $allow $guide1 $guide2 } catch {}
$appPanel=New-Object Windows.Forms.Panel; $appPanel.Location=Pt 40 445; $appPanel.Size=Sz 1180 334; $appPanel.BackColor=$script:TaC9Panel; $appPanel.BorderStyle="FixedSingle"; $form.Controls.Add($appPanel)
$bw=New-Object Windows.Forms.Button; $bw.Text="Open Windows App"; $bw.Location=Pt 28 28; $bw.Size=Sz 1120 40; BtnStyle $bw "green"; $appPanel.Controls.Add($bw)
$bg=New-Object Windows.Forms.Button; $bg.Text="Open GPU App"; $bg.Location=Pt 28 76; $bg.Size=Sz 1120 40; BtnStyle $bg "green"; $appPanel.Controls.Add($bg)
$bi=New-Object Windows.Forms.Button; $bi.Text="Open ISLC App"; $bi.Location=Pt 28 124; $bi.Size=Sz 1120 40; BtnStyle $bi "green"; $appPanel.Controls.Add($bi)
$bd=New-Object Windows.Forms.Button; $bd.Text="Open Debloat App"; $bd.Location=Pt 28 172; $bd.Size=Sz 1120 40; BtnStyle $bd "green"; $appPanel.Controls.Add($bd)
$bc=New-Object Windows.Forms.Button; $bc.Text="Open COD Config Installer"; $bc.Location=Pt 28 220; $bc.Size=Sz 1120 40; BtnStyle $bc "green"; $appPanel.Controls.Add($bc)
$req=New-Object Windows.Forms.Button; $req.Text="Create License Request"; $req.Location=Pt 40 715; $req.Size=Sz 250 36; BtnStyle $req "blue"; $form.Controls.Add($req)
$h=New-Object Windows.Forms.Button;$h.Text="TaC-_-9+FPS Socials  ";$h.Location=Pt 28 268;$h.Size=Sz 1120 40;BtnStyle $h "green";$appPanel.Controls.Add($h)         
$note=New-Object Windows.Forms.Label; $note.Text="Licensed user build: apps require a saved valid key. If an app will not open, click Clear Key, save key again, then open the purchased app. For HWID/license help, make a Discord ticket.    "; $note.Font=Font 8.5 ([Drawing.FontStyle]::Bold); $note.ForeColor=[Drawing.Color]::FromArgb(255,213,45 ); $note.Location=Pt 40 770; $note.Size=Sz 980 24; $form.Controls.Add($note)
$launcherEmblemPath = Join-Path $Root "Assets\TaC9_Emblem.png"
$launcherEmblem = New-Object Windows.Forms.PictureBox
$launcherEmblem.SizeMode = [Windows.Forms.PictureBoxSizeMode]::Zoom
$launcherEmblem.BackColor = [Drawing.Color]::Transparent
$launcherEmblem.Visible = $false
try {
    if (Test-Path -LiteralPath $launcherEmblemPath) {
        $launcherEmblem.Image = [Drawing.Image]::FromFile($launcherEmblemPath)
        $launcherEmblem.Visible = $null
    }
} catch {}
$form.Controls.Add($launcherEmblem)
try { $launcherEmblem.SendToBack()   } catch {}

function Update-LauncherLayout {
    try {
        $cw = [Math]::Max(1100,[int]$form.ClientSize.Width)
        $ch = [Math]::Max(720,[int]$form.ClientSize.Height)
        $headerH = [Math]::Max(340, [int]($ch * 0.37))
        if ($script:LauncherTitleHeader) { $script:LauncherTitleHeader.Visible = $false }
        $contentW = [Math]::Max(900, $cw - 80)
        $lbl.Location = Pt 40 ($headerH + 40)
        $keyBox.Location = Pt 155 ($headerH + 38)
        $save.Location = Pt 600 ($headerH + 36)
        $hw.Location = Pt 725 ($headerH + 36)
        if ($clear -ne $null) { $clear.Location = Pt 860 ($headerH + 36) }
        if ($update -ne $null) { $update.Location = Pt 995 ($headerH + 36) }
        $statPanel.Location = Pt 40 ($headerH + 90)
        $statPanel.Size = Sz $contentW 124
        $stat.Size = Sz ([Math]::Max(500,$contentW - 40)) 25
        $allow.Size = Sz ([Math]::Max(500,$contentW - 40)) 22
        if ($guide1 -ne $null) { $guide1.Size = Sz ([Math]::Max(500,$contentW - 40)) 22 }
        if ($guide2 -ne $null) { $guide2.Size = Sz ([Math]::Max(500,$contentW - 40)) 22 }
        $appPanel.Location = Pt 40 ($headerH + 205)
        $appPanel.Size = Sz $contentW 334
        $bw.Size = Sz ([Math]::Max(500,$contentW - 56)) 40
        $bg.Size = Sz ([Math]::Max(500,$contentW - 56)) 40
        $bi.Size = Sz ([Math]::Max(500,$contentW - 56)) 40
        if ($bd -ne $null) { $bd.Size = Sz ([Math]::Max(500,$contentW - 56)) 40 }
        if ($bc -ne $null) { $bc.Size = Sz ([Math]::Max(500,$contentW - 56)) 40 }
        $req.Location = Pt 40 ($headerH + 503)
        $null=$h                                                         
        $note.Location = Pt 40 ($headerH + 558)
        $note.Size = Sz ([Math]::Max(720,$contentW - 40)) 24
        try {
            if ($launcherEmblem -ne $null) {
                $emblemSize = [Math]::Max(090, [Math]::Min(160, [int]($ch * 0.12)))
                $emblemX = [int]($cw - $emblemSize - 40) 
                $emblemY = [Math]::Max(($headerH + 425), [int]($ch - $emblemSize - 14))
                if (($emblemY + $emblemSize) -gt ($ch - 8)) { $emblemY = [int]($ch - $emblemSize - 8) }
                $launcherEmblem.Location = Pt $emblemX $emblemY
                $launcherEmblem.Size = Sz $emblemSize $emblemSize
                $launcherEmblem.SendToBack()  
            }
        } catch {}
        try{Update-TaC9MainDashboard}catch{}
    } catch {}
}
$script:TaC9LauncherResizeTimer = New-Object Windows.Forms.Timer
$script:TaC9LauncherResizeTimer.Interval = 90
$script:TaC9LauncherResizeTimer.Add_Tick({
    try {
        $script:TaC9LauncherResizeTimer.Stop()
        if ($script:TaC9LauncherStartupComplete) { Apply-TaC9LauncherFinalVisualFix }
    } catch {}
})
$form.Add_Resize({
    try {
        if (-not $script:TaC9LauncherStartupComplete) { return }
        $script:TaC9LauncherResizeTimer.Stop()
        $script:TaC9LauncherResizeTimer.Start()
    } catch { Apply-TaC9LauncherFinalVisualFix }
})
$form.Add_ResizeEnd({ try { if ($script:TaC9LauncherStartupComplete) { $script:TaC9LauncherResizeTimer.Stop(); Apply-TaC9LauncherFinalVisualFix } } catch {} })
Update-LauncherLayout
$save.Add_Click({ SaveKey $keyBox.Text; [Windows.Forms.MessageBox]::Show("License key saved securely for this Windows user. It will remain available after app updates.     ","TaC9 License Saved","OK","Information")|Out-Null })
$hw.Add_Click({ ShowHWID })
if ($clear -ne $null) { $clear.Add_Click({ ClearSavedKey; [Windows.Forms.MessageBox]::Show("Saved TaC9 license data cleared for this Windows user. Paste the user key and click Save Key.","TaC9 Key Cleared","OK","Information")|Out-Null }) }
$req.Add_Click({ RequestFile })
if ($h -ne $null) { $h.Add_Click({ ShowLicenseHelp }) }
$update.Add_Click({ Invoke-TaC9UpdateCheck })      
if ($bc -ne $null) { $bc.Add_Click({ Start-TaC9CodConfigInstaller }) }
$bw.Add_Click({ SaveKey $keyBox.Text; StartApp "windows" "Windows App" "Apps\Windows\TaC9 Windows.exe" })
$bg.Add_Click({ SaveKey $keyBox.Text; StartApp "gpu_debloat" "GPU App" "Apps\GPU\TaC9 GPU.exe" })
$bi.Add_Click({ SaveKey $keyBox.Text; StartApp "islc" "ISLC App" "Apps\ISLC\TaC9 ISLC.exe" })
$bd.Add_Click({ SaveKey $keyBox.Text; StartApp "windows" "Debloat App" "Apps\Debloat\TaC9 Debloat.exe" })
UI
$script:TaC9LauncherStartupComplete = $false
try {
    $form.Opacity = 0
} catch {}
$form.Add_Load({
    try {
        try { $script:TaC9LauncherResizeTimer.Stop() } catch {}
        try { if ($script:TaC9LayoutRefreshTimer -ne $null) { $script:TaC9LayoutRefreshTimer.Stop() } } catch {}
        try { if ($script:TaC9LayoutWatchdogTimer -ne $null) { $script:TaC9LayoutWatchdogTimer.Stop() } } catch {}
        Apply-TaC9LauncherFinalVisualFix
        try { $form.PerformLayout() } catch {}
        try {
            $form.Opacity = 1
        } catch {}
    } catch {
        try {
            $form.Opacity = 1
        } catch {}
    }
})
$form.Add_Shown({
    if ($script:TaC9LauncherStartupComplete) { return }
    $script:TaC9LauncherStartupComplete = $true
    try { Start-TaC9LayoutWatchdogFinal } catch {}
    try { $form.Activate(); $form.BringToFront() } catch {}
})
                                                                                                                              [void]$form.ShowDialog()
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                  
