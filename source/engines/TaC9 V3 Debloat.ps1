# TaC9 GPU unlock: allow GPU app to run while Windows is on Microsoft Basic Display Adapter.
$env:TAC9_ALLOW_BASIC_DISPLAY = "1"
$script:TaC9AllowBasicDisplay = $false # TaC9 unlock: allow Microsoft Basic Display
# TaC-_-9s Debloat Tool - Gaming Debloat + Clean Other Apps Auto Scan - LICENSED - Always-On Deep Cleanup
# Uses the same PNG/JPG assets as the Windows Optimization App.
# Gaming debloat selected by default. Other Apps scan is manual to keep startup fast.

#Requires -Version 5.1
Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Continue'

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

# ============================================================
# TaC9 Licensed Debloat Guard
# Uses the existing Windows app license id (windows), so current Windows/full-bundle licenses can open Debloat.
# This prevents the no-license standalone Debloat tool from being launched without a saved valid TaC9 license.
# ============================================================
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
                "Open TaC9 Debloat Tool from the official protected TaC9 suite.",
                'TaC9 Protected Runtime',
                [System.Windows.Forms.MessageBoxButtons]::OK,
                [System.Windows.Forms.MessageBoxIcon]::Error) | Out-Null
        } catch {}
    }
    exit 66
}
# TAC9_STABLE_COMPILED_LICENSE_GUARD_END

function Pt([int]$x,[int]$y) { return New-Object System.Drawing.Point($x,$y) }
function Sz([int]$w,[int]$h) { return New-Object System.Drawing.Size($w,$h) }
function FontT([double]$s,[System.Drawing.FontStyle]$style = [System.Drawing.FontStyle]::Regular) { return New-Object System.Drawing.Font('Segoe UI', $s, $style) }

function Test-TaC9Admin {
    try {
        $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
        $principal = New-Object Security.Principal.WindowsPrincipal($identity)
        return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    } catch { return $false }
}

if (-not (Test-TaC9Admin)) {
    [System.Windows.Forms.MessageBox]::Show(
        "TaC-_-9s Debloat Tool needs Administrator permission. Click OK, then approve the UAC prompt.",
        "TaC-_-9s Debloat Tool",
        [System.Windows.Forms.MessageBoxButtons]::OK,
        [System.Windows.Forms.MessageBoxIcon]::Information
    ) | Out-Null

    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe"
    $psi.Arguments = "-NoLogo -NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`""
    $psi.Verb = "runas"
    try { [System.Diagnostics.Process]::Start($psi) | Out-Null } catch {}
    exit
}

$ScriptRoot = [AppDomain]::CurrentDomain.BaseDirectory.TrimEnd('\')
if ([string]::IsNullOrWhiteSpace($ScriptRoot)) { $ScriptRoot = (Get-Location).Path }
$AssetsDir = Join-Path $ScriptRoot 'Assets'
$LogDir = Join-Path $ScriptRoot 'Logs'
$AppListPath = Join-Path $ScriptRoot 'AppList.json'
New-Item -ItemType Directory -Path $LogDir -Force | Out-Null
$script:LogFile = Join-Path $LogDir ("TaC9_Debloat_" + (Get-Date -Format 'yyyy-MM-dd_HH-mm-ss') + ".log")

function Write-TaC9Log {
    param([string]$Message)
    $line = "[{0}] {1}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Message
    try { Add-Content -LiteralPath $script:LogFile -Value $line -Encoding UTF8 -Force } catch {}
}

Write-TaC9Log 'TaC-_-9s Debloat Tool started. Licensed build. License check passed before UI load.'
Write-TaC9Log "ScriptRoot: $ScriptRoot"

if (-not (Test-Path -LiteralPath $AppListPath)) {
    [System.Windows.Forms.MessageBox]::Show("Missing AppList.json. The app cannot load the debloat list.", "TaC-_-9s Debloat Tool", "OK", "Error") | Out-Null
    exit
}

try {
    $jsonRaw = Get-Content -LiteralPath $AppListPath -Raw -Encoding UTF8
    $loadedRoot = $jsonRaw | ConvertFrom-Json
    $list = New-Object System.Collections.ArrayList

    # Supports either: { "Apps": [...] } or a raw JSON array.
    if ($null -ne $loadedRoot -and $null -ne $loadedRoot.Apps) {
        foreach ($item in @($loadedRoot.Apps)) {
            if ($null -ne $item -and $null -ne $item.DisplayName) { [void]$list.Add($item) }
        }
    } else {
        foreach ($item in @($loadedRoot)) {
            if ($null -ne $item -and $null -ne $item.DisplayName) { [void]$list.Add($item) }
        }
    }

    $script:AppList = @($list.ToArray())
    $script:GamingAppList = @($script:AppList)
    $script:ScannedApps = @()
    Write-TaC9Log "Loaded gaming debloat list count: $($script:AppList.Count)"

    if ($script:AppList.Count -lt 10) {
        Write-TaC9Log 'WARNING: AppList loaded with less than 10 entries. Check AppList.json formatting.'
    }
} catch {
    [System.Windows.Forms.MessageBox]::Show("Could not read AppList.json.`n$($_.Exception.Message)", "TaC-_-9s Debloat Tool", "OK", "Error") | Out-Null
    exit
}

$script:TaC9Dark      = [System.Drawing.Color]::FromArgb(6, 7, 10)
$script:TaC9Panel     = [System.Drawing.Color]::FromArgb(3, 3, 4)
$script:TaC9Panel2    = [System.Drawing.Color]::FromArgb(5, 5, 6)
$script:TaC9Blue      = [System.Drawing.Color]::FromArgb(0, 96, 255)
$script:TaC9Blue2     = [System.Drawing.Color]::FromArgb(0, 72, 210)
$script:TaC9BlueDark  = [System.Drawing.Color]::FromArgb(1, 1, 3)
$script:TaC9Yellow    = [System.Drawing.Color]::FromArgb(255, 202, 28)
$script:TaC9Text      = [System.Drawing.Color]::FromArgb(238, 241, 247)
$script:TaC9ButtonBack = [System.Drawing.Color]::FromArgb(2, 2, 4)
$script:TaC9GridBack   = [System.Drawing.Color]::FromArgb(1, 1, 3)
$script:TaC9GridAlt    = [System.Drawing.Color]::FromArgb(4, 4, 6)
$script:TaC9GridLine   = [System.Drawing.Color]::FromArgb(34, 36, 42)
$script:TaC9GridSelect = [System.Drawing.Color]::FromArgb(5, 5, 6)
$script:CurrentCategory = 'Gaming Debloat'
$script:LastScanSummary = 'Fast open mode: Gaming Debloat loads instantly. Click Refresh Apps when you want a full installed-app/status scan.'

function Enable-TaC9DoubleBuffer([System.Windows.Forms.Control]$Control) {
    try {
        $prop = $Control.GetType().GetProperty('DoubleBuffered', [Reflection.BindingFlags] 'NonPublic, Instance')
        if ($prop) { $prop.SetValue($Control, $true, $null) }
    } catch {}
}

function Get-TaC9BackgroundPath {
    $candidates = @(
        (Join-Path $AssetsDir 'Correct_TaC9_Background.png'),
        (Join-Path $AssetsDir 'TaC9_Fullscreen_Background.png'),
        (Join-Path $AssetsDir 'TaC9_Background.png'),
        (Join-Path $AssetsDir 'background.png')
    )
    foreach ($p in $candidates) { if (Test-Path -LiteralPath $p) { return $p } }
    return $null
}

function Get-TaC9HeaderPath {
    $candidates = @(
        (Join-Path $AssetsDir 'TaC9_App_Header.png'),
        (Join-Path $AssetsDir 'TaC9_Title_Header.jpg')
    )
    foreach ($c in $candidates) { if (Test-Path -LiteralPath $c) { return $c } }
    return $null
}

function Set-TaC9BackgroundImageSafe([System.Windows.Forms.Form]$Form) {
    $p = Get-TaC9BackgroundPath
    if ($p) {
        try {
            $script:TaC9BackgroundImage = [System.Drawing.Image]::FromFile($p)
            $hp = Get-TaC9HeaderPath
            if ($hp) {
                $script:TaC9HeaderImage = [System.Drawing.Image]::FromFile($hp)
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
            Write-TaC9Log "Loaded background: $p"
        } catch { Write-TaC9Log "Failed loading background: $($_.Exception.Message)" }
    }
}

function Get-TaC9PatternArray($Patterns) {
    $arr = @()
    foreach ($p in $Patterns) {
        if (-not [string]::IsNullOrWhiteSpace([string]$p)) { $arr += [string]$p }
    }
    return $arr
}

function Get-TaC9ObjValue {
    param($Obj, [string]$Name, [string]$Default = '')
    try {
        if ($null -ne $Obj -and $null -ne $Obj.PSObject.Properties[$Name]) {
            $v = $Obj.PSObject.Properties[$Name].Value
            if ($null -ne $v) { return [string]$v }
        }
    } catch {}
    return $Default
}

function Test-TaC9ProtectedScannedPackage {
    param([string]$Name, [string]$PackageFullName)
    $blocked = @(
        '*Microsoft.WindowsStore*', '*Microsoft.DesktopAppInstaller*', '*Microsoft.StorePurchaseApp*',
        '*Microsoft.VCLibs*', '*Microsoft.UI.Xaml*', '*Microsoft.NET.Native*', '*Microsoft.WindowsAppRuntime*',
        '*Microsoft.Services.Store.Engagement*', '*Microsoft.SecHealthUI*', '*Microsoft.Windows.ShellExperienceHost*',
        '*MicrosoftWindows.Client.CBS*', '*Microsoft.AAD.BrokerPlugin*', '*Microsoft.AccountsControl*',
        '*Microsoft.AsyncTextService*', '*Microsoft.LockApp*', '*Microsoft.ECApp*', '*Microsoft.BioEnrollment*',
        '*Microsoft.Win32WebViewHost*', '*Microsoft.Windows.CloudExperienceHost*', '*Microsoft.Windows.StartMenuExperienceHost*',
        '*Microsoft.XboxGameCallableUI*', '*Microsoft.Getstarted*', '*Microsoft.CredDialogHost*',
        '*Windows.PrintDialog*', '*Microsoft.MicrosoftEdge*', '*Microsoft.Edge*'
    )
    foreach ($pat in $blocked) {
        if ($Name -like $pat -or $PackageFullName -like $pat) { return $true }
    }
    return $false
}


function Test-TaC9LikelyUserInstalledAppx {
    param($Pkg)
    try {
        if ($null -eq $Pkg) { return $false }
        $name = [string]$Pkg.Name
        $full = [string]$Pkg.PackageFullName
        if ([string]::IsNullOrWhiteSpace($name)) { return $false }
        if (Test-TaC9ProtectedScannedPackage -Name $name -PackageFullName $full) { return $false }

        # Scan Now now shows removable apps, including safe built-in Microsoft/Windows apps.
        # It still hides frameworks, runtimes, system shells, Store dependencies, drivers, and non-removable packages.
        try { if ([bool]$Pkg.IsFramework) { return $false } } catch {}
        try { if ([bool]$Pkg.NonRemovable) { return $false } } catch {}
        try { if ([bool]$Pkg.IsResourcePackage) { return $false } } catch {}
        if ($name -match '(?i)(Framework|Runtime|VCLibs|UI\.Xaml|NET\.Native|NVIDIAControlPanel|RealtekAudio|ControlPanel|ShellExperienceHost|StartMenuExperienceHost|SecHealthUI)') { return $false }

        return $true
    } catch { return $false }
}

function Test-TaC9LikelyUserInstalledWin32 {
    param($Props, [string]$RegistryPath)
    try {
        if ($null -eq $Props) { return $false }
        $name = [string]$Props.DisplayName
        if ([string]::IsNullOrWhiteSpace($name)) { return $false }
        if ($name.Length -lt 2) { return $false }

        $systemComponent = 0
        try { $systemComponent = [int]$Props.SystemComponent } catch { $systemComponent = 0 }
        if ($systemComponent -eq 1) { return $false }

        $uninstall = ''
        $quiet = ''
        $publisher = ''
        $releaseType = ''
        $parentKeyName = ''
        try { $uninstall = [string]$Props.UninstallString } catch {}
        try { $quiet = [string]$Props.QuietUninstallString } catch {}
        try { $publisher = [string]$Props.Publisher } catch {}
        try { $releaseType = [string]$Props.ReleaseType } catch {}
        try { $parentKeyName = [string]$Props.ParentKeyName } catch {}

        if ([string]::IsNullOrWhiteSpace($uninstall) -and [string]::IsNullOrWhiteSpace($quiet)) { return $false }
        if (-not [string]::IsNullOrWhiteSpace($parentKeyName)) { return $false }
        if ($releaseType -match '(?i)(Update|Hotfix|Security Update|Service Pack)') { return $false }

        # Hide runtimes, update components, driver packages, chipset/audio/GPU/network components, and Microsoft/Windows pieces.
        # This makes Scan Now safer: it focuses on apps the user likely installed, not drivers/frameworks.
        $blockedName = '(?i)^(Update for|Security Update|Hotfix)|Redistributable|Runtime|WebView2|\.NET|Visual C\+\+|Driver|Chipset|Audio Driver|Graphics Driver|Display Driver|Bluetooth|Wireless|Wi-?Fi|LAN Driver|Serial IO|Firmware|SDK|Windows Software Development Kit|NVIDIA (Graphics|HD Audio|USBC|FrameView|PhysX)|AMD (Chipset|Software|Radeon|Ryzen).*Driver|Intel\(R\).*Driver|Intel.*(Chipset|Graphics|Bluetooth|Wireless)|Realtek.*(Driver|Audio)|ASUS.*(Framework|HAL|Driver|Update|Motherboard)|Microsoft Edge Update|Windows.*(Update|SDK|Driver)'
        if ($name -match $blockedName) { return $false }

$blockedPublisher = $false # TaC9 unlock: allow Microsoft Basic Display
        if ($publisher -match $blockedPublisher) { return $false }

        # Apps installed per-user are almost always user-installed. HKLM apps still show if they pass the safe filters above.
        return $true
    } catch { return $false }
}

function Test-TaC9PackageIsGamingList {
    param([string]$Name, [string]$PackageFullName)
    foreach ($app in $script:GamingAppList) {
        $patterns = Get-TaC9PatternArray $app.Patterns
        if (Test-TaC9PackageMatch -Name $Name -PackageFullName $PackageFullName -Patterns $patterns) { return $true }
    }
    return $false
}

function Convert-TaC9PackageNameToFriendly {
    param([string]$Name)
    if ([string]::IsNullOrWhiteSpace($Name)) { return 'Unknown Appx Package' }
    $friendly = $Name
    $friendly = $friendly -replace '^Microsoft\.', ''
    $friendly = $friendly -replace '^MicrosoftCorporationII\.', ''
    $friendly = $friendly -replace '^MicrosoftWindows\.', 'Windows '
    $friendly = $friendly -replace '\.', ' '
    $friendly = $friendly -replace '([a-z])([A-Z])', '$1 $2'
    return $friendly.Trim()
}

function Get-TaC9Win32InstalledApps {
    $apps = New-Object System.Collections.ArrayList
    $roots = @(
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall',
        'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall',
        'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall'
    )

    foreach ($root in $roots) {
        if (-not (Test-Path -LiteralPath $root)) { continue }
        try {
            foreach ($key in @(Get-ChildItem -LiteralPath $root -ErrorAction SilentlyContinue)) {
                try {
                    $props = Get-ItemProperty -LiteralPath $key.PSPath -ErrorAction SilentlyContinue
                    $name = [string]$props.DisplayName
                    if (-not (Test-TaC9LikelyUserInstalledWin32 -Props $props -RegistryPath ([string]$key.PSPath))) { continue }
                    $quiet = ''
                    $uninstall = ''
                    $publisher = ''
                    $version = ''
                    $installLocation = ''
                    try { $quiet = [string]$props.QuietUninstallString } catch {}
                    try { $uninstall = [string]$props.UninstallString } catch {}
                    try { $publisher = [string]$props.Publisher } catch {}
                    try { $version = [string]$props.DisplayVersion } catch {}
                    try { $installLocation = [string]$props.InstallLocation } catch {}
                    $notes = 'Scanned desktop app. Review before removing. Uses the app''s normal uninstaller first, then advanced cleanup can remove leftover traces/backups.'
                    if (-not [string]::IsNullOrWhiteSpace($publisher)) { $notes = "$notes Publisher: $publisher." }
                    if (-not [string]::IsNullOrWhiteSpace($version)) { $notes = "$notes Version: $version." }
                    $obj = [pscustomobject]@{
                        DisplayName = $name
                        Patterns = @("*$name*")
                        Risk = 'Scanned'
                        Category = 'Other Apps'
                        DefaultSelected = $false
                        Notes = $notes
                        Source = 'Win32'
                        UninstallString = $uninstall
                        QuietUninstallString = $quiet
                        RegistryKey = [string]$key.PSPath
                        Publisher = $publisher
                        DisplayVersion = $version
                        InstallLocation = $installLocation
                    }
                    [void]$apps.Add($obj)
                } catch {}
            }
        } catch { Write-TaC9Log "Win32 scan failed at $root | $($_.Exception.Message)" }
    }
    return @($apps.ToArray())
}

function Invoke-TaC9FullAppScan {
    Write-TaC9Log 'Starting clean desktop apps refresh/scan pass for Other Apps...'
    $scanList = New-Object System.Collections.ArrayList
    $seen = New-Object 'System.Collections.Generic.HashSet[string]' -ArgumentList ([System.StringComparer]::OrdinalIgnoreCase)

    # Other Apps intentionally shows user-installed desktop apps only.
    # Built-in Windows/Store apps stay in Gaming Debloat so the Other Apps category stays clean.
    try { $status.Text = 'Scanning installed desktop apps...'; [System.Windows.Forms.Application]::DoEvents() } catch {}

    foreach ($app in @(Get-TaC9Win32InstalledApps | Sort-Object DisplayName -Unique)) {
        try {
            $dn = [string]$app.DisplayName
            if ([string]::IsNullOrWhiteSpace($dn)) { continue }
            $key = "WIN32|$dn"
            if (-not $seen.Add($key)) { continue }
            [void]$scanList.Add($app)
        } catch {}
    }

    $script:ScannedApps = @($scanList.ToArray() | Sort-Object DisplayName)
    $win32Count = @($script:ScannedApps | Where-Object { (Get-TaC9ObjValue $_ 'Source') -eq 'Win32' }).Count
    $script:LastScanSummary = "Scan complete. Other Apps found: $win32Count user-installed desktop app(s). Built-in Windows/Store apps are kept out of Other Apps for a cleaner user view."
    Write-TaC9Log $script:LastScanSummary
}

function Test-TaC9PackageMatch {
    param([string]$Name, [string]$PackageFullName, [string[]]$Patterns)
    foreach ($pattern in $Patterns) {
        if ($Name -like $pattern -or $PackageFullName -like $pattern) { return $true }
    }
    return $false
}

function Refresh-TaC9PackageCache {
    Write-TaC9Log 'Refreshing package cache...'
    try { $script:InstalledPackages = @(Get-AppxPackage -AllUsers -ErrorAction SilentlyContinue) } catch { $script:InstalledPackages = @() }
    try { $script:ProvisionedPackages = @(Get-AppxProvisionedPackage -Online -ErrorAction SilentlyContinue) } catch { $script:ProvisionedPackages = @() }
    $script:TaC9PackageCacheReady = $true
    Write-TaC9Log "Installed Appx count: $($script:InstalledPackages.Count)"
    Write-TaC9Log "Provisioned Appx count: $($script:ProvisionedPackages.Count)"
}

function Get-TaC9AppStatus($App) {
    $source = Get-TaC9ObjValue $App 'Source' 'Appx'
    if ($source -eq 'Win32') { return 'Installed (desktop)' }
    if (-not $script:TaC9PackageCacheReady) { return 'Ready - refresh for status' }
    if (($source -eq 'Appx') -and (-not [string]::IsNullOrWhiteSpace((Get-TaC9ObjValue $App 'PackageFullName')))) { return 'Installed (Appx)' }
    $patterns = Get-TaC9PatternArray $App.Patterns
    $installedCount = 0
    $provisionedCount = 0
    try {
        foreach ($pkg in $script:InstalledPackages) {
            if (Test-TaC9PackageMatch -Name $pkg.Name -PackageFullName $pkg.PackageFullName -Patterns $patterns) { $installedCount++ }
        }
    } catch {}
    try {
        foreach ($prov in $script:ProvisionedPackages) {
            if (Test-TaC9PackageMatch -Name $prov.DisplayName -PackageFullName $prov.PackageName -Patterns $patterns) { $provisionedCount++ }
        }
    } catch {}
    if ($installedCount -gt 0 -and $provisionedCount -gt 0) { return "Installed + Provisioned" }
    if ($installedCount -gt 0) { return "Installed" }
    if ($provisionedCount -gt 0) { return "Provisioned" }
    return "Not found"
}

function New-TaC9RestorePoint {
    Write-TaC9Log 'Trying to create restore point...'
    try {
        $rpDrive = if ($env:SystemDrive) { $env:SystemDrive + '\' } else { 'C:\' }
        try { New-Item -Path 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\SystemRestore' -Force | Out-Null } catch {}
        try { Set-ItemProperty -Path 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\SystemRestore' -Name 'SystemRestorePointCreationFrequency' -Type DWord -Value 0 -Force -ErrorAction SilentlyContinue } catch {}
        try { Enable-ComputerRestore -Drive $rpDrive -ErrorAction SilentlyContinue | Out-Null } catch {}
        try { Set-Service -Name VSS -StartupType Manual -ErrorAction SilentlyContinue; Start-Service -Name VSS -ErrorAction SilentlyContinue } catch {}
        try { Set-Service -Name swprv -StartupType Manual -ErrorAction SilentlyContinue; Start-Service -Name swprv -ErrorAction SilentlyContinue } catch {}
        Checkpoint-Computer -Description 'TaC-_-9s Debloat Tool Before App Removal' -RestorePointType 'MODIFY_SETTINGS' -ErrorAction Stop
        Write-TaC9Log 'Restore point created.'
        return $true
    } catch {
        Write-TaC9Log "Restore point skipped/failed: $($_.Exception.Message)"
        return $false
    }
}

function Get-TaC9AdvancedTerms {
    param($App)

    # USER-SAFE ADVANCED CLEANUP TERMS:
    # Use package/app-specific names only. Do not use generic display-name words like
    # "Installer", "Monitor", "Media", "App", etc. Generic words can match unrelated
    # uninstall entries and make a TaC9 advanced leftover scan too aggressive.
    $terms = New-Object System.Collections.Generic.List[string]
    $patterns = Get-TaC9PatternArray $App.Patterns
    $displayName = [string]$App.DisplayName

    foreach ($pattern in $patterns) {
        $clean = ([string]$pattern).Replace('*','').Trim()
        if (-not [string]::IsNullOrWhiteSpace($clean) -and $clean.Length -ge 7) {
            [void]$terms.Add($clean)
        }

        # Package tail only when it is unique enough, e.g. Microsoft.WindowsCalculator -> WindowsCalculator.
        $parts = @(@($clean -split '[^A-Za-z0-9]+') | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
        if ($parts.Count -gt 0) {
            $tail = [string]$parts[-1]
            if ($tail.Length -ge 10) { [void]$terms.Add($tail) }
        }
        if ($parts.Count -ge 2) {
            $lastTwo = ($parts[($parts.Count - 2)..($parts.Count - 1)] -join '.')
            if ($lastTwo.Length -ge 12) { [void]$terms.Add($lastTwo) }
        }
    }

    # Full display name is okay only when fairly unique. Do not split it into generic words.
    if (-not [string]::IsNullOrWhiteSpace($displayName) -and $displayName.Length -ge 10) {
        [void]$terms.Add($displayName)
    }

    $blocked = @(
        'Microsoft','Windows','App','Apps','Store','Gaming','Game','Video','Media','Extension','Extensions',
        'Runtime','Package','Packages','Control','Panel','Audio','Console','Update','Host','Experience','Service','Services',
        'Installer','Install','Setup','Monitor','Driver','Utility','Assistant','Desktop','DesktopAppInstaller',
        'Office','Hub','Bing','News','Weather','Photos','Paint','Camera','Clock','Calculator','Family','Help'
    )

    $cleanTerms = @()
    foreach ($t in ($terms | Select-Object -Unique)) {
        $v = ([string]$t).Trim()
        if ([string]::IsNullOrWhiteSpace($v)) { continue }
        if ($v.Length -lt 7) { continue }
        if ($blocked -contains $v) { continue }
        # Avoid plain two-word generic names that are not package IDs.
        if ($v -notmatch '[\._]' -and $v -match ' ' -and $v.Length -lt 16) { continue }
        $cleanTerms += $v
    }
    return @($cleanTerms | Select-Object -Unique)
}

function Test-TaC9AdvancedTermMatch {
    param([string]$Value, [string[]]$Terms)
    if ([string]::IsNullOrWhiteSpace($Value)) { return $false }
    foreach ($t in $Terms) {
        if (-not [string]::IsNullOrWhiteSpace($t) -and $Value -like "*$t*") { return $true }
    }
    return $false
}

function Convert-TaC9PsRegPathToNative {
    param([string]$PsPath)
    if ([string]::IsNullOrWhiteSpace($PsPath)) { return $null }
    $p = $PsPath
    $p = $p -replace '^Microsoft\.PowerShell\.Core\\Registry::', ''
    if ($p -like 'HKCU:\*') { return ('HKEY_CURRENT_USER\' + $p.Substring(6)) }
    if ($p -like 'HKLM:\*') { return ('HKEY_LOCAL_MACHINE\' + $p.Substring(6)) }
    if ($p -like 'HKU:\*')  { return ('HKEY_USERS\' + $p.Substring(5)) }
    if ($p -like 'HKCR:\*') { return ('HKEY_CLASSES_ROOT\' + $p.Substring(6)) }
    if ($p -like 'HKEY_*') { return $p }
    return $null
}

function Backup-TaC9RegistryKey {
    param([string]$PsPath, [string]$Reason)
    try {
        if (-not (Test-Path -LiteralPath $PsPath)) { return $null }
        $native = Convert-TaC9PsRegPathToNative -PsPath $PsPath
        if ([string]::IsNullOrWhiteSpace($native)) { return $null }
        $backupDir = Join-Path $LogDir 'Registry_Backups'
        New-Item -ItemType Directory -Path $backupDir -Force | Out-Null
        $safeName = ($native -replace '[\\/:*?"<>| ]', '_')
        if ($safeName.Length -gt 150) { $safeName = $safeName.Substring(0,150) }
        $dest = Join-Path $backupDir ("{0}_{1}.reg" -f (Get-Date -Format 'yyyyMMdd_HHmmss_fff'), $safeName)
        $result = & reg.exe export $native $dest /y 2>&1
        Write-TaC9Log "Registry backup for $Reason : $native -> $dest | $result"
        return $dest
    } catch {
        Write-TaC9Log "Registry backup failed for $PsPath | $($_.Exception.Message)"
        return $null
    }
}

function Get-TaC9RegistryRootsForAdvancedCleanup {
    $roots = New-Object System.Collections.Generic.List[string]

    # Safe, user-facing trace locations. These are similar to what uninstall cleaners usually find:
    # uninstall entries, app usage/MUI cache, shell/AppUserModel traces, and loaded-user equivalents.
    foreach ($r in @(
        'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall',
        'HKCU:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall',
        'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\FeatureUsage',
        'HKCU:\Software\Classes\Local Settings\Software\Microsoft\Windows\Shell\MuiCache',
        'HKCU:\Software\Classes\ActivatableClasses\Package',
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall',
        'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall'
    )) { if (Test-Path -LiteralPath $r) { [void]$roots.Add($r) } }

    # Scan loaded user hives too, but only the same safer trace locations.
    try {
        $hku = Get-ChildItem -LiteralPath 'Registry::HKEY_USERS' -ErrorAction SilentlyContinue | Where-Object {
            $_.PSChildName -match '^S-1-5-21-' -and $_.PSChildName -notmatch '_Classes$'
        }
        foreach ($sid in $hku) {
            foreach ($suffix in @(
                'Software\Microsoft\Windows\CurrentVersion\Uninstall',
                'Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall',
                'Software\Microsoft\Windows\CurrentVersion\Explorer\FeatureUsage',
                'Software\Classes\Local Settings\Software\Microsoft\Windows\Shell\MuiCache',
                'Software\Classes\ActivatableClasses\Package'
            )) {
                $root = "Registry::HKEY_USERS\$($sid.PSChildName)\$suffix"
                if (Test-Path -LiteralPath $root) { [void]$roots.Add($root) }
            }
        }
    } catch { Write-TaC9Log "HKU root scan skipped: $($_.Exception.Message)" }

    return @($roots.ToArray() | Select-Object -Unique)
}

function Remove-TaC9RegistryTraceValuesAndKeys {
    param($App, [string[]]$Terms)

    # User builds never remove registry data as application leftovers.
    Write-TaC9Log "Registry leftover deletion skipped for $($App.DisplayName): user-safe policy protects all registry data."
    return @{ ScannedKeys = 0; DeletedKeys = 0; DeletedValues = 0 }
}


function Get-TaC9ShortcutCleanupTerms {
    param($App)

    $terms = New-Object System.Collections.Generic.List[string]
    try {
        foreach ($t in @(Get-TaC9AdvancedTerms -App $App)) {
            if (-not [string]::IsNullOrWhiteSpace($t)) { [void]$terms.Add([string]$t) }
        }
    } catch {}

    try {
        $display = [string]$App.DisplayName
        if (-not [string]::IsNullOrWhiteSpace($display) -and $display.Length -ge 4) { [void]$terms.Add($display) }
    } catch {}

    try {
        foreach ($pattern in @(Get-TaC9PatternArray $App.Patterns)) {
            $clean = ([string]$pattern).Replace('*','').Trim()
            if ([string]::IsNullOrWhiteSpace($clean)) { continue }
            if ($clean.Length -ge 4) { [void]$terms.Add($clean) }
            $parts = @(@($clean -split '[^A-Za-z0-9]+') | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
            foreach ($part in $parts) {
                if ([string]$part -and ([string]$part).Length -ge 4) { [void]$terms.Add([string]$part) }
            }
        }
    } catch {}

    $blocked = @('App','Apps','The','And','For','With','Setup','Install','Installer','Desktop','Windows','Microsoft','Corporation','Package','Packages','Runtime','Service','Services')
    $out = @()
    foreach ($t in ($terms | Select-Object -Unique)) {
        $v = ([string]$t).Trim()
        if ([string]::IsNullOrWhiteSpace($v)) { continue }
        if ($v.Length -lt 4) { continue }
        if ($blocked -contains $v) { continue }
        $out += $v
    }
    return @($out | Select-Object -Unique)
}

function Remove-TaC9ShortcutAndSearchTraces {
    param($App)

    $displayName = [string]$App.DisplayName
    $terms = @(Get-TaC9ShortcutCleanupTerms -App $App)
    if ($terms.Count -eq 0) {
        Write-TaC9Log "Shortcut/search cleanup skipped for $displayName because no safe terms were generated."
        return @{ DeletedShortcuts = 0; DeletedFolders = 0 }
    }

    Write-TaC9Log "Shortcut/search cleanup started for $displayName. Terms: $($terms -join '; ')"
    $deletedShortcuts = 0
    $deletedFolders = 0

    function Test-TaC9ShortcutTermMatch([string]$Value) {
        if ([string]::IsNullOrWhiteSpace($Value)) { return $false }
        foreach ($t in $terms) {
            if (-not [string]::IsNullOrWhiteSpace($t) -and $Value -like "*$t*") { return $true }
        }
        return $false
    }

    $roots = New-Object System.Collections.Generic.List[object]
    $publicDesktop = Join-Path $env:PUBLIC 'Desktop'
    if (Test-Path -LiteralPath $publicDesktop) { [void]$roots.Add([pscustomobject]@{ Path=$publicDesktop; Recurse=$false; RemoveDirs=$false }) }
    $allStart = 'C:\ProgramData\Microsoft\Windows\Start Menu\Programs'
    if (Test-Path -LiteralPath $allStart) { [void]$roots.Add([pscustomobject]@{ Path=$allStart; Recurse=$true; RemoveDirs=$true }) }

    try {
        $users = @(Get-ChildItem -LiteralPath 'C:\Users' -Directory -ErrorAction SilentlyContinue | Where-Object { $_.Name -notin @('Public','Default','Default User','All Users') })
        foreach ($u in $users) {
            foreach ($desktopRel in @('Desktop','OneDrive\Desktop')) {
                $desktop = Join-Path $u.FullName $desktopRel
                if (Test-Path -LiteralPath $desktop) { [void]$roots.Add([pscustomobject]@{ Path=$desktop; Recurse=$false; RemoveDirs=$false }) }
            }
            foreach ($smRel in @('AppData\Roaming\Microsoft\Windows\Start Menu\Programs','AppData\Local\Microsoft\Windows\Start Menu\Programs')) {
                $sm = Join-Path $u.FullName $smRel
                if (Test-Path -LiteralPath $sm) { [void]$roots.Add([pscustomobject]@{ Path=$sm; Recurse=$true; RemoveDirs=$true }) }
            }
        }
    } catch { Write-TaC9Log "Shortcut cleanup user root scan skipped: $($_.Exception.Message)" }

    foreach ($r in @($roots.ToArray() | Sort-Object Path -Unique)) {
        try {
            $gciArgs = @{ LiteralPath=$r.Path; Force=$true; ErrorAction='SilentlyContinue' }
            if ([bool]$r.Recurse) { $gciArgs.Recurse = $true }
            foreach ($item in @(Get-ChildItem @gciArgs)) {
                try {
                    $nameToCheck = "$($item.Name) $($item.BaseName) $($item.FullName)"
                    if ($item.PSIsContainer) {
                        if ([bool]$r.RemoveDirs -and (Test-TaC9ShortcutTermMatch -Value $item.Name)) {
                            Write-TaC9Log "Deleting Start Menu leftover folder: $($item.FullName)"
                            Remove-Item -LiteralPath $item.FullName -Recurse -Force -ErrorAction Stop
                            $deletedFolders++
                        }
                    } else {
                        $ext = ([string]$item.Extension).ToLowerInvariant()
                        if ($ext -in @('.lnk','.url','.appref-ms') -and (Test-TaC9ShortcutTermMatch -Value $nameToCheck)) {
                            Write-TaC9Log "Deleting leftover shortcut/search entry: $($item.FullName)"
                            Remove-Item -LiteralPath $item.FullName -Force -ErrorAction Stop
                            $deletedShortcuts++
                        }
                    }
                } catch { Write-TaC9Log "Failed shortcut/search cleanup item: $($item.FullName) | $($_.Exception.Message)" }
            }
        } catch { Write-TaC9Log "Shortcut/search cleanup failed at $($r.Path): $($_.Exception.Message)" }
    }

    Write-TaC9Log "Shortcut/search cleanup finished for $displayName. Deleted shortcuts=$deletedShortcuts, folders=$deletedFolders."
    return @{ DeletedShortcuts=$deletedShortcuts; DeletedFolders=$deletedFolders }
}

function Invoke-TaC9StartMenuSearchRefresh {
    param([string]$Reason = '')
    try {
        Write-TaC9Log "Refreshing Start Menu/Search cache. Reason: $Reason"
        foreach ($procName in @('SearchHost','StartMenuExperienceHost')) {
            try { Stop-Process -Name $procName -Force -ErrorAction SilentlyContinue } catch {}
        }
        try { Start-Process -FilePath (Join-Path $env:WINDIR 'System32\ie4uinit.exe') -ArgumentList '-show' -WindowStyle Hidden -ErrorAction SilentlyContinue | Out-Null } catch {}
    } catch { Write-TaC9Log "Start Menu/Search refresh failed: $($_.Exception.Message)" }
}

function Remove-TaC9LeftoverFolders {
    param($App)

    $displayName = [string]$App.DisplayName
    $terms = Get-TaC9AdvancedTerms -App $App
    Write-TaC9Log "Advanced TaC9 advanced leftover cleanup requested for $displayName. Terms: $($terms -join '; ')"

    if ($terms.Count -eq 0) {
        Write-TaC9Log "Advanced cleanup skipped for $displayName because no safe unique search terms were generated."
        return
    }

    $deletedFiles = 0
    $deletedFolders = 0

    function Test-TaC9LocalTermMatch([string]$Value) {
        return (Test-TaC9AdvancedTermMatch -Value $Value -Terms $terms)
    }

    # TaC9 advanced leftover leftover file scan, but kept to user/app shortcut locations that are safe to remove.
    # This intentionally does NOT take ownership of C:\Program Files\WindowsApps, WinSxS, AppRepository, or component store folders.
    $users = @()
    try {
        $users = @(Get-ChildItem -LiteralPath 'C:\Users' -Directory -ErrorAction SilentlyContinue | Where-Object { $_.Name -notin @('Public','Default','Default User','All Users') })
    } catch {}

    foreach ($u in $users) {
        $candidateRoots = @(
            (Join-Path $u.FullName 'AppData\Local\Packages'),
            (Join-Path $u.FullName 'AppData\Local\Microsoft\WindowsApps'),
            (Join-Path $u.FullName 'AppData\Local\Microsoft\Windows\Start Menu\Programs'),
            (Join-Path $u.FullName 'AppData\Roaming\Microsoft\Windows\Start Menu\Programs'),
            (Join-Path $u.FullName 'Desktop'),
            (Join-Path $u.FullName 'OneDrive\Desktop')
        ) | Select-Object -Unique

        foreach ($root in $candidateRoots) {
            if (-not (Test-Path -LiteralPath $root)) { continue }
            try {
                try { $status.Text = "Advanced cleanup file scan: $displayName | $root"; [System.Windows.Forms.Application]::DoEvents() } catch {}
                # Top-level first keeps it fast and avoids crawling the whole profile.
                Get-ChildItem -LiteralPath $root -Force -ErrorAction SilentlyContinue | Where-Object { Test-TaC9LocalTermMatch -Value $_.Name } | ForEach-Object {
                    Write-TaC9Log "Advanced cleanup deleting leftover path: $($_.FullName)"
                    try {
                        if ($_.PSIsContainer) { $deletedFolders++ } else { $deletedFiles++ }
                        Remove-Item -LiteralPath $_.FullName -Recurse -Force -ErrorAction Stop
                    } catch { Write-TaC9Log "Failed leftover delete: $($_.FullName) | $($_.Exception.Message)" }
                }
            } catch { Write-TaC9Log "Advanced leftover scan failed at $root | $($_.Exception.Message)" }
        }
    }

    foreach ($sharedRoot in @('C:\ProgramData\Microsoft\Windows\Start Menu\Programs', (Join-Path $env:PUBLIC 'Desktop'))) {
        if (Test-Path -LiteralPath $sharedRoot) {
            try {
                Get-ChildItem -LiteralPath $sharedRoot -Force -ErrorAction SilentlyContinue | Where-Object { Test-TaC9LocalTermMatch -Value $_.Name } | ForEach-Object {
                    Write-TaC9Log "Advanced cleanup deleting shared leftover path: $($_.FullName)"
                    try {
                        if ($_.PSIsContainer) { $deletedFolders++ } else { $deletedFiles++ }
                        Remove-Item -LiteralPath $_.FullName -Recurse -Force -ErrorAction Stop
                    } catch { Write-TaC9Log "Failed shared leftover delete: $($_.FullName) | $($_.Exception.Message)" }
                }
            } catch { Write-TaC9Log "Shared advanced leftover scan failed: $($_.Exception.Message)" }
        }
    }

    $regSummary = Remove-TaC9RegistryTraceValuesAndKeys -App $App -Terms $terms
    Write-TaC9Log "Advanced cleanup finished for $displayName. Deleted folders=$deletedFolders, deleted files=$deletedFiles, registry keys=$($regSummary.DeletedKeys), registry values=$($regSummary.DeletedValues). Registry backups are saved under Logs\Registry_Backups when possible."
}



# BEGIN TAC9_BATCH_CLEANUP_ENGINE
# This block is injected into the compiled Debloat app by 01-BuildCompiledTaC9App.ps1.

function ConvertTo-TaC9CleanupComparable {
    param([string]$Value)
    if ([string]::IsNullOrWhiteSpace($Value)) { return '' }
    return ([regex]::Replace($Value.ToLowerInvariant(), '[^a-z0-9]', ''))
}

function Resolve-TaC9CleanupPath {
    param([string]$Path)
    if ([string]::IsNullOrWhiteSpace($Path)) { return $null }
    try {
        $value = [Environment]::ExpandEnvironmentVariables($Path.Trim().Trim('"'))
        $value = $value -replace ',\s*-?\d+\s*$', ''
        if ($value -notmatch '^[A-Za-z]:\\') { return $null }
        return [System.IO.Path]::GetFullPath($value).TrimEnd([char]'\')
    } catch { return $null }
}

function Get-TaC9CommandExecutable {
    param([string]$CommandLine)
    if ([string]::IsNullOrWhiteSpace($CommandLine)) { return $null }
    $value = [Environment]::ExpandEnvironmentVariables($CommandLine.Trim())
    $candidate = $null
    if ($value -match '^\s*"(?<path>[^"]+\.(?:exe|com|bat|cmd))"') {
        $candidate = $matches.path
    } elseif ($value -match '^\s*(?<path>[A-Za-z]:\\.+?\.(?:exe|com|bat|cmd))(?:\s|$)') {
        $candidate = $matches.path
    }
    return (Resolve-TaC9CleanupPath -Path $candidate)
}

function Test-TaC9CleanupPathUnder {
    param([string]$Path, [string]$Parent)
    $childPath = Resolve-TaC9CleanupPath -Path $Path
    $parentPath = Resolve-TaC9CleanupPath -Path $Parent
    if ([string]::IsNullOrWhiteSpace($childPath) -or [string]::IsNullOrWhiteSpace($parentPath)) { return $false }
    if ($childPath.Equals($parentPath, [System.StringComparison]::OrdinalIgnoreCase)) { return $true }
    return $childPath.StartsWith(($parentPath + '\'), [System.StringComparison]::OrdinalIgnoreCase)
}

function Test-TaC9ProtectedCleanupPath {
    param([string]$Path)
    $full = Resolve-TaC9CleanupPath -Path $Path
    if ([string]::IsNullOrWhiteSpace($full)) { return $true }

    $protectedExact = New-Object System.Collections.Generic.List[string]
    foreach ($value in @(
        $env:SystemDrive,
        $env:WINDIR,
        $env:ProgramFiles,
        ${env:ProgramFiles(x86)},
        $env:ProgramData,
        $env:PUBLIC,
        $env:USERPROFILE,
        $env:LOCALAPPDATA,
        $env:APPDATA,
        (Join-Path $env:WINDIR 'System32'),
        (Join-Path $env:WINDIR 'SysWOW64')
    )) {
        $resolved = Resolve-TaC9CleanupPath -Path ([string]$value)
        if (-not [string]::IsNullOrWhiteSpace($resolved)) { [void]$protectedExact.Add($resolved) }
    }
    foreach ($root in $protectedExact) {
        if ($full.Equals($root, [System.StringComparison]::OrdinalIgnoreCase)) { return $true }
    }

    $windowsRoot = Resolve-TaC9CleanupPath -Path $env:WINDIR
    if (Test-TaC9CleanupPathUnder -Path $full -Parent $windowsRoot) { return $true }

    foreach ($fragment in @(
        '\Program Files\WindowsApps',
        '\Program Files\ModifiableWindowsApps',
        '\Windows\WinSxS',
        '\Windows\SystemApps',
        '\Windows\servicing',
        '\Windows\System32\DriverStore',
        '\Windows\System32\config',
        '\ProgramData\Microsoft',
        '\ProgramData\Microsoft\Windows\AppRepository',
        '\ProgramData\Package Cache',
        '\AppData\Local\Microsoft',
        '\AppData\LocalLow\Microsoft',
        '\AppData\Roaming\Microsoft',
        '\AppData\Local\Packages',
        '\Common Files\',
        '\ProgramData\TaC9',
        '\Program Files\TaC9'
    )) {
        if ($full.IndexOf($fragment, [System.StringComparison]::OrdinalIgnoreCase) -ge 0) { return $true }
    }
    return $false
}

function Test-TaC9ProtectedRegistryPath {
    param([string]$Path)
    if ([string]::IsNullOrWhiteSpace($Path)) { return $true }
    $native = $Path -replace '^Microsoft\.PowerShell\.Core\\Registry::', ''
    $native = $native.TrimEnd('\')
    $native = $native -replace '^HKLM:', 'HKEY_LOCAL_MACHINE'
    $native = $native -replace '^HKCU:', 'HKEY_CURRENT_USER'
    $native = $native -replace '^HKU:', 'HKEY_USERS'
    $native = $native -replace '^HKCR:', 'HKEY_CLASSES_ROOT'

    # User builds never remove Windows/Microsoft, class-registration, or
    # service registry trees as application leftovers. These areas can contain
    # shell, Settings, sign-in, networking, and installer dependencies.
    if ($native -match '(?i)^HKEY_(?:LOCAL_MACHINE|CURRENT_USER|USERS\\[^\\]+)\\Software\\Microsoft(?:\\|$)') { return $true }
    if ($native -match '(?i)^HKEY_(?:LOCAL_MACHINE|CURRENT_USER|USERS\\[^\\]+)\\Software\\Classes(?:\\|$)') { return $true }
    if ($native -match '(?i)^HKEY_CLASSES_ROOT(?:\\|$)') { return $true }
    if ($native -match '(?i)^HKEY_LOCAL_MACHINE\\SYSTEM(?:\\|$)') { return $true }
    if ($native -match '(?i)\\Software\\Classes\\(?:WOW6432Node\\)?(?:CLSID|TypeLib|Interface|Installer|Component Categories)(?:\\|$)') { return $true }
    if ($native -match '(?i)\\Software\\Microsoft\\Windows\\CurrentVersion\\Installer(?:\\|$)') { return $true }
    if ($native -match '(?i)\\SYSTEM\\CurrentControlSet\\(?:Enum|Control|Hardware Profiles)(?:\\|$)') { return $true }
    if ($native -match '(?i)\\(?:Components|Component Based Servicing|WinSxS)(?:\\|$)') { return $true }

    $leaf = Split-Path -Leaf $native
    if ($leaf -in @('Software','Classes','Microsoft','Windows','Policies','WOW6432Node','CurrentVersion','Uninstall','App Paths','Applications')) { return $true }
    return $false
}

function Get-TaC9BatchAppIdentity {
    param($App)

    $displayName = [string](Get-TaC9ObjValue $App 'DisplayName' 'Unknown app')
    $source = [string](Get-TaC9ObjValue $App 'Source' 'Appx')
    $registryKey = [string](Get-TaC9ObjValue $App 'RegistryKey' '')
    $props = $null
    if (-not [string]::IsNullOrWhiteSpace($registryKey) -and (Test-Path -LiteralPath $registryKey)) {
        try { $props = Get-ItemProperty -LiteralPath $registryKey -ErrorAction SilentlyContinue } catch {}
    }

    $publisher = [string](Get-TaC9ObjValue $App 'Publisher' '')
    $installLocation = [string](Get-TaC9ObjValue $App 'InstallLocation' '')
    $displayIcon = [string](Get-TaC9ObjValue $App 'DisplayIcon' '')
    $uninstall = [string](Get-TaC9ObjValue $App 'UninstallString' '')
    $quiet = [string](Get-TaC9ObjValue $App 'QuietUninstallString' '')
    if ($null -ne $props) {
        try { if ([string]::IsNullOrWhiteSpace($publisher)) { $publisher = [string]$props.Publisher } } catch {}
        try { if ([string]::IsNullOrWhiteSpace($installLocation)) { $installLocation = [string]$props.InstallLocation } } catch {}
        try { if ([string]::IsNullOrWhiteSpace($displayIcon)) { $displayIcon = [string]$props.DisplayIcon } } catch {}
        try { if ([string]::IsNullOrWhiteSpace($uninstall)) { $uninstall = [string]$props.UninstallString } } catch {}
        try { if ([string]::IsNullOrWhiteSpace($quiet)) { $quiet = [string]$props.QuietUninstallString } } catch {}
    }

    $blocked = @(
        'app','apps','application','applications','windows','microsoft','corporation','inc','llc','ltd','company',
        'installer','install','setup','uninstall','update','updater','service','services','runtime','driver','drivers',
        'desktop','client','helper','launcher','program','programs','software','system','component','components','package',
        'packages','tool','tools','utility','utilities','version','x64','x86','64bit','32bit','store','gaming','game'
    )
    $termMap = @{}
    $tokenMap = @{}
    $publisherTokenMap = @{}
    $pathMap = @{}
    $exeMap = @{}

    $rawTerms = New-Object System.Collections.Generic.List[string]
    [void]$rawTerms.Add($displayName)
    foreach ($pattern in @(Get-TaC9PatternArray $App.Patterns)) {
        [void]$rawTerms.Add(([string]$pattern).Replace('*','').Trim())
    }
    if (-not [string]::IsNullOrWhiteSpace($installLocation)) { [void]$rawTerms.Add((Split-Path -Leaf $installLocation)) }
    if (-not [string]::IsNullOrWhiteSpace($registryKey)) { [void]$rawTerms.Add((Split-Path -Leaf $registryKey)) }

    foreach ($raw in $rawTerms) {
        if ([string]::IsNullOrWhiteSpace($raw)) { continue }
        $withoutVersion = $raw -replace '(?i)\b(?:v?\d+(?:\.\d+){1,4}|x64|x86|64-bit|32-bit)\b', ' '
        $comparable = ConvertTo-TaC9CleanupComparable -Value $withoutVersion
        if ($comparable.Length -ge 4 -and $blocked -notcontains $comparable) { $termMap[$comparable] = $withoutVersion.Trim() }
        foreach ($match in [regex]::Matches($withoutVersion, '[A-Za-z0-9][A-Za-z0-9+_-]{3,}')) {
            $token = ConvertTo-TaC9CleanupComparable -Value $match.Value
            if ($token.Length -ge 4 -and $blocked -notcontains $token) { $tokenMap[$token] = $match.Value }
        }
    }

    foreach ($match in [regex]::Matches($publisher, '[A-Za-z0-9][A-Za-z0-9+_-]{3,}')) {
        $token = ConvertTo-TaC9CleanupComparable -Value $match.Value
        if ($token.Length -ge 4 -and $blocked -notcontains $token) { $publisherTokenMap[$token] = $match.Value }
    }

    foreach ($pathValue in @($installLocation)) {
        $resolved = Resolve-TaC9CleanupPath -Path $pathValue
        if (-not [string]::IsNullOrWhiteSpace($resolved) -and -not (Test-TaC9ProtectedCleanupPath -Path $resolved)) { $pathMap[$resolved] = $true }
    }

    foreach ($command in @($displayIcon, $quiet, $uninstall)) {
        $exe = Get-TaC9CommandExecutable -CommandLine $command
        if ([string]::IsNullOrWhiteSpace($exe)) { continue }
        $exeName = [System.IO.Path]::GetFileName($exe)
        if (-not [string]::IsNullOrWhiteSpace($exeName)) { $exeMap[$exeName.ToLowerInvariant()] = $true }
        $parent = Split-Path -Parent $exe
        if (-not [string]::IsNullOrWhiteSpace($parent) -and -not (Test-TaC9ProtectedCleanupPath -Path $parent)) { $pathMap[$parent] = $true }
    }

    $publisherComparable = ConvertTo-TaC9CleanupComparable -Value $publisher
    $scope = if ($registryKey -match '(?i)(HKEY_CURRENT_USER|HKCU:)') { 'CurrentUser' } else { 'AllUsers' }
    return [pscustomobject]@{
        App = $App
        DisplayName = $displayName
        Source = $source
        Scope = $scope
        Publisher = $publisher
        PublisherComparable = $publisherComparable
        PublisherTokens = @($publisherTokenMap.Keys)
        RegistryKey = $registryKey
        Terms = @($termMap.Keys)
        Tokens = @($tokenMap.Keys)
        OwnedPaths = @($pathMap.Keys)
        ExecutableNames = @($exeMap.Keys)
    }
}

function Test-TaC9PublisherContainerMatch {
    param([string]$Value, $Identity)
    $comparable = ConvertTo-TaC9CleanupComparable -Value $Value
    if ([string]::IsNullOrWhiteSpace($comparable)) { return $false }
    if ($comparable -eq 'microsoft' -and ([string]$Identity.PublisherComparable).StartsWith('microsoft',[System.StringComparison]::OrdinalIgnoreCase)) { return $true }
    foreach ($token in @($Identity.PublisherTokens)) {
        if ($token.Length -ge 4 -and ($comparable -eq $token -or $comparable.Contains($token) -or $token.Contains($comparable))) { return $true }
    }
    return $false
}

function Test-TaC9IdentityCanScanRoot {
    param($Identity, $RootInfo)
    if ([string]$Identity.Scope -ne 'CurrentUser') { return $true }
    $profile = [string](Get-TaC9ObjValue $RootInfo 'Profile' '')
    if ([string]::IsNullOrWhiteSpace($profile)) { return $true }
    $currentProfile = Resolve-TaC9CleanupPath -Path $env:USERPROFILE
    $rootProfile = Resolve-TaC9CleanupPath -Path $profile
    return (-not [string]::IsNullOrWhiteSpace($currentProfile) -and $currentProfile.Equals($rootProfile,[System.StringComparison]::OrdinalIgnoreCase))
}

function Update-TaC9CleanupDiscoveryStatus {
    param([string]$Text)
    try {
        if ($null -ne $script:TaC9ActiveProgressStatus) { $script:TaC9ActiveProgressStatus.Text = $Text }
        [System.Windows.Forms.Application]::DoEvents()
    } catch {}
}

function Get-TaC9OwnershipConfidence {
    param([string]$Value, $Identity)
    if ([string]::IsNullOrWhiteSpace($Value) -or $null -eq $Identity) { return $null }

    foreach ($ownedPath in @($Identity.OwnedPaths)) {
        if (Test-TaC9CleanupPathUnder -Path $Value -Parent $ownedPath) { return 'High' }
    }

    $lowerValue = $Value.ToLowerInvariant()
    foreach ($exeName in @($Identity.ExecutableNames)) {
        if (-not [string]::IsNullOrWhiteSpace($exeName) -and $lowerValue.Contains(([string]$exeName).ToLowerInvariant())) { return 'High' }
    }

    $comparable = ConvertTo-TaC9CleanupComparable -Value $Value
    if ([string]::IsNullOrWhiteSpace($comparable)) { return $null }
    foreach ($term in @($Identity.Terms)) {
        if ([string]::IsNullOrWhiteSpace($term)) { continue }
        if ($comparable -eq $term) { return 'High' }
        if ($term.Length -ge 7 -and $comparable.Contains($term)) { return 'High' }
    }

    $tokenHits = 0
    foreach ($token in @($Identity.Tokens)) {
        if ($token.Length -ge 4 -and $comparable.Contains($token)) { $tokenHits++ }
    }
    if ($tokenHits -ge 2) { return 'High' }
    if ($tokenHits -eq 1) {
        if (-not [string]::IsNullOrWhiteSpace($Identity.PublisherComparable) -and $comparable.Contains($Identity.PublisherComparable)) { return 'High' }
        return 'Review'
    }
    return $null
}

function New-TaC9CleanupCandidate {
    param(
        [string]$Kind,
        [string]$Target,
        [string]$AppName,
        [string]$Confidence,
        [string]$Reason,
        [string]$ValueName = '',
        [string]$TaskName = '',
        [string]$TaskPath = '',
        [string]$Details = ''
    )
    return [pscustomobject]@{
        Kind = $Kind
        Target = $Target
        ValueName = $ValueName
        TaskName = $TaskName
        TaskPath = $TaskPath
        Details = $Details
        AppNames = @($AppName)
        Confidence = $Confidence
        Reason = $Reason
        DefaultSelected = ($Confidence -eq 'High')
    }
}

function Test-TaC9UserSafeCleanupCandidate {
    param($Candidate)
    if ($null -eq $Candidate) { return $false }
    if ([string]$Candidate.Confidence -ne 'High') { return $false }
    if ([string]$Candidate.Kind -notin @('Folder','File','Shortcut')) { return $false }
    if (Test-TaC9ProtectedCleanupPath -Path ([string]$Candidate.Target)) { return $false }
    return $true
}

function Test-TaC9ProtectedAppxPackageName {
    param([string]$Name)
    if ([string]::IsNullOrWhiteSpace($Name)) { return $true }
    $baseName = ($Name -split '_')[0]
    foreach ($pattern in @(
        'windows.immersivecontrolpanel',
        'Microsoft.Windows.ShellExperienceHost',
        'Microsoft.Windows.StartMenuExperienceHost',
        'MicrosoftWindows.Client.CBS',
        'MicrosoftWindows.Client.Core',
        'Microsoft.Windows.Search',
        'Microsoft.WindowsStore',
        'Microsoft.StorePurchaseApp',
        'Microsoft.DesktopAppInstaller',
        'Microsoft.AAD.BrokerPlugin',
        'Microsoft.Windows.CloudExperienceHost',
        'Microsoft.AccountsControl',
        'Microsoft.Win32WebViewHost',
        'Microsoft.Windows.SecHealthUI',
        'Microsoft.VCLibs*',
        'Microsoft.NET.Native*',
        'Microsoft.UI.Xaml*',
        'Microsoft.WindowsAppRuntime*',
        'Microsoft.Services.Store.Engagement*'
    )) {
        if ($baseName -like $pattern -or $Name -like $pattern) { return $true }
    }
    return $false
}

function Add-TaC9CleanupCandidate {
    param([hashtable]$Map, $Candidate)
    if ($null -eq $Candidate -or [string]::IsNullOrWhiteSpace([string]$Candidate.Target)) { return }
    $key = ('{0}|{1}|{2}' -f $Candidate.Kind, $Candidate.Target, $Candidate.ValueName).ToLowerInvariant()
    if ($Map.ContainsKey($key)) {
        $existing = $Map[$key]
        $existing.AppNames = @(@($existing.AppNames) + @($Candidate.AppNames) | Select-Object -Unique)
        if ($existing.Confidence -ne 'High' -and $Candidate.Confidence -eq 'High') {
            $existing.Confidence = 'High'
            $existing.DefaultSelected = $true
        }
        if (-not [string]::IsNullOrWhiteSpace($Candidate.Reason) -and $existing.Reason -notlike "*$($Candidate.Reason)*") {
            $existing.Reason = "$($existing.Reason); $($Candidate.Reason)"
        }
        return
    }
    $Map[$key] = $Candidate
}

function Get-TaC9UnselectedInstallLocations {
    param([object[]]$Identities)
    $selectedKeys = @{}
    foreach ($identity in @($Identities)) {
        if (-not [string]::IsNullOrWhiteSpace([string]$identity.RegistryKey)) { $selectedKeys[[string]$identity.RegistryKey] = $true }
    }

    $locations = New-Object System.Collections.Generic.List[string]
    foreach ($root in @(
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall',
        'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall',
        'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall'
    )) {
        if (-not (Test-Path -LiteralPath $root)) { continue }
        foreach ($key in @(Get-ChildItem -LiteralPath $root -ErrorAction SilentlyContinue)) {
            if ($selectedKeys.ContainsKey([string]$key.PSPath)) { continue }
            try {
                $location = Resolve-TaC9CleanupPath -Path ([string](Get-ItemProperty -LiteralPath $key.PSPath -ErrorAction SilentlyContinue).InstallLocation)
                if (-not [string]::IsNullOrWhiteSpace($location) -and -not (Test-TaC9ProtectedCleanupPath -Path $location)) { [void]$locations.Add($location) }
            } catch {}
        }
    }
    return @($locations.ToArray() | Select-Object -Unique)
}

function Get-TaC9BatchFileCandidates {
    param([object[]]$Identities, [hashtable]$CandidateMap, [string[]]$FileRootsOverride)

    foreach ($identity in @($Identities)) {
        foreach ($ownedPath in @($identity.OwnedPaths)) {
            if ((Test-Path -LiteralPath $ownedPath) -and -not (Test-TaC9ProtectedCleanupPath -Path $ownedPath)) {
                $kind = if (Test-Path -LiteralPath $ownedPath -PathType Container) { 'Folder' } else { 'File' }
                Add-TaC9CleanupCandidate -Map $CandidateMap -Candidate (New-TaC9CleanupCandidate -Kind $kind -Target $ownedPath -AppName $identity.DisplayName -Confidence 'High' -Reason 'Recorded application install or executable path')
            }
        }
    }

    $roots = New-Object System.Collections.Generic.List[object]
    if ($null -ne $FileRootsOverride -and $FileRootsOverride.Count -gt 0) {
        foreach ($root in $FileRootsOverride) { [void]$roots.Add([pscustomobject]@{ Path=$root; Mode='Data'; Profile='' }) }
    } else {
        foreach ($root in @($env:ProgramFiles, ${env:ProgramFiles(x86)}, $env:ProgramData)) {
            if (-not [string]::IsNullOrWhiteSpace([string]$root)) { [void]$roots.Add([pscustomobject]@{ Path=$root; Mode='Data'; Profile='' }) }
        }
        try {
            foreach ($user in @(Get-ChildItem -LiteralPath 'C:\Users' -Directory -ErrorAction SilentlyContinue | Where-Object { $_.Name -notin @('Public','Default','Default User','All Users') })) {
                foreach ($relative in @('AppData\Local','AppData\LocalLow','AppData\Roaming')) {
                    [void]$roots.Add([pscustomobject]@{ Path=(Join-Path $user.FullName $relative); Mode='Data'; Profile=$user.FullName })
                }
                foreach ($relative in @('Desktop','OneDrive\Desktop','AppData\Roaming\Microsoft\Windows\Start Menu\Programs','AppData\Local\Microsoft\Windows\Start Menu\Programs')) {
                    [void]$roots.Add([pscustomobject]@{ Path=(Join-Path $user.FullName $relative); Mode='Shortcut'; Profile=$user.FullName })
                }
            }
        } catch {}
        [void]$roots.Add([pscustomobject]@{ Path=(Join-Path $env:PUBLIC 'Desktop'); Mode='Shortcut'; Profile='' })
        [void]$roots.Add([pscustomobject]@{ Path='C:\ProgramData\Microsoft\Windows\Start Menu\Programs'; Mode='Shortcut'; Profile='' })
    }

    $shell = $null
    try { $shell = New-Object -ComObject WScript.Shell } catch {}
    foreach ($rootInfo in @($roots.ToArray() | Sort-Object Path,Mode -Unique)) {
        $root = Resolve-TaC9CleanupPath -Path ([string]$rootInfo.Path)
        if ([string]::IsNullOrWhiteSpace($root) -or -not (Test-Path -LiteralPath $root)) { continue }
        Update-TaC9CleanupDiscoveryStatus -Text "Advanced cleanup file discovery: $root"
        try {
            if ($rootInfo.Mode -eq 'Shortcut') {
                foreach ($item in @(Get-ChildItem -LiteralPath $root -File -Recurse -Force -ErrorAction SilentlyContinue | Where-Object { $_.Extension.ToLowerInvariant() -in @('.lnk','.url','.appref-ms') })) {
                    $targetText = ''
                    if ($null -ne $shell -and $item.Extension -ieq '.lnk') {
                        try { $targetText = [string]$shell.CreateShortcut($item.FullName).TargetPath } catch {}
                    }
                    foreach ($identity in @($Identities)) {
                        if (-not (Test-TaC9IdentityCanScanRoot -Identity $identity -RootInfo $rootInfo)) { continue }
                        $confidence = Get-TaC9OwnershipConfidence -Value ("$($item.Name) $targetText") -Identity $identity
                        if ($null -eq $confidence) { continue }
                        Add-TaC9CleanupCandidate -Map $CandidateMap -Candidate (New-TaC9CleanupCandidate -Kind 'Shortcut' -Target $item.FullName -AppName $identity.DisplayName -Confidence $confidence -Reason 'Start Menu or desktop shortcut matches the selected application' -Details $targetText)
                    }
                }
                continue
            }

            $topItems = @(Get-ChildItem -LiteralPath $root -Force -ErrorAction SilentlyContinue | Select-Object -First 2500)
            foreach ($item in $topItems) {
                $childIdentities = New-Object System.Collections.Generic.List[object]
                foreach ($identity in @($Identities)) {
                    if (-not (Test-TaC9IdentityCanScanRoot -Identity $identity -RootInfo $rootInfo)) { continue }
                    $confidence = Get-TaC9OwnershipConfidence -Value ([string]$item.Name) -Identity $identity
                    $publisherContainer = Test-TaC9PublisherContainerMatch -Value ([string]$item.Name) -Identity $identity
                    if ($null -ne $confidence -and -not (Test-TaC9ProtectedCleanupPath -Path $item.FullName)) {
                        $kind = if ($item.PSIsContainer) { 'Folder' } else { 'File' }
                        Add-TaC9CleanupCandidate -Map $CandidateMap -Candidate (New-TaC9CleanupCandidate -Kind $kind -Target $item.FullName -AppName $identity.DisplayName -Confidence $confidence -Reason 'Application data or program path name match')
                    }
                    if ($item.PSIsContainer -and ($confidence -eq 'Review' -or $publisherContainer)) {
                        [void]$childIdentities.Add($identity)
                    }
                }
                if (-not $item.PSIsContainer -or $childIdentities.Count -eq 0) { continue }
                foreach ($child in @(Get-ChildItem -LiteralPath $item.FullName -Force -ErrorAction SilentlyContinue | Select-Object -First 500)) {
                    foreach ($identity in @($childIdentities.ToArray())) {
                        $confidence = Get-TaC9OwnershipConfidence -Value ([string]$child.Name) -Identity $identity
                        if ($null -eq $confidence -or (Test-TaC9ProtectedCleanupPath -Path $child.FullName)) { continue }
                        if ($confidence -eq 'Review' -and (Test-TaC9PublisherContainerMatch -Value ([string]$item.Name) -Identity $identity)) { $confidence = 'High' }
                        $kind = if ($child.PSIsContainer) { 'Folder' } else { 'File' }
                        Add-TaC9CleanupCandidate -Map $CandidateMap -Candidate (New-TaC9CleanupCandidate -Kind $kind -Target $child.FullName -AppName $identity.DisplayName -Confidence $confidence -Reason 'Nested vendor/application data path match')
                    }
                }
            }
        } catch { Write-TaC9Log "Advanced file discovery skipped $root : $($_.Exception.Message)" }
    }
    try { if ($null -ne $shell) { [void][System.Runtime.InteropServices.Marshal]::ReleaseComObject($shell) } } catch {}
}

function Get-TaC9RegistryValueCandidates {
    param([string[]]$Roots, [object[]]$Identities, [hashtable]$CandidateMap)
    foreach ($root in @($Roots | Select-Object -Unique)) {
        if ([string]::IsNullOrWhiteSpace($root) -or -not (Test-Path -LiteralPath $root)) { continue }
        $keys = @()
        try { $keys += Get-Item -LiteralPath $root -ErrorAction SilentlyContinue } catch {}
        try { $keys += @(Get-ChildItem -LiteralPath $root -ErrorAction SilentlyContinue | Select-Object -First 1000) } catch {}
        foreach ($key in $keys) {
            if ($null -eq $key -or (Test-TaC9ProtectedRegistryPath -Path $key.PSPath)) { continue }
            try {
                $props = Get-ItemProperty -LiteralPath $key.PSPath -ErrorAction SilentlyContinue
                foreach ($prop in $props.PSObject.Properties) {
                    if ($prop.Name -like 'PS*') { continue }
                    $valueText = ''
                    try { $valueText = [string]$prop.Value } catch {}
                    foreach ($identity in @($Identities)) {
                        $confidence = Get-TaC9OwnershipConfidence -Value ("$($prop.Name) $valueText") -Identity $identity
                        if ($null -eq $confidence) { continue }
                        Add-TaC9CleanupCandidate -Map $CandidateMap -Candidate (New-TaC9CleanupCandidate -Kind 'Registry value' -Target ([string]$key.PSPath) -ValueName ([string]$prop.Name) -AppName $identity.DisplayName -Confidence $confidence -Reason 'Registry value name or data matches the selected application' -Details $valueText)
                    }
                }
            } catch {}
        }
    }
}

function Get-TaC9BatchRegistryCandidates {
    param([object[]]$Identities, [hashtable]$CandidateMap, [string[]]$RegistryRootsOverride)

    foreach ($identity in @($Identities)) {
        $registryKey = [string]$identity.RegistryKey
        if (-not [string]::IsNullOrWhiteSpace($registryKey) -and (Test-Path -LiteralPath $registryKey) -and -not (Test-TaC9ProtectedRegistryPath -Path $registryKey)) {
            Add-TaC9CleanupCandidate -Map $CandidateMap -Candidate (New-TaC9CleanupCandidate -Kind 'Registry key' -Target $registryKey -AppName $identity.DisplayName -Confidence 'Review' -Reason 'Original uninstall key still exists; verify the normal uninstaller completed')
        }
    }

    $keyRoots = New-Object System.Collections.Generic.List[string]
    $valueRoots = New-Object System.Collections.Generic.List[string]
    if ($null -ne $RegistryRootsOverride -and $RegistryRootsOverride.Count -gt 0) {
        foreach ($root in $RegistryRootsOverride) { [void]$keyRoots.Add($root) }
    } else {
        foreach ($root in @('HKCU:\Software','HKLM:\SOFTWARE','HKLM:\SOFTWARE\WOW6432Node')) { [void]$keyRoots.Add($root) }

        foreach ($root in @(
            'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run',
            'HKCU:\Software\Microsoft\Windows\CurrentVersion\RunOnce',
            'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run',
            'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\RunOnce',
            'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Run',
            'HKCU:\Software\RegisteredApplications',
            'HKLM:\SOFTWARE\RegisteredApplications',
            'HKCU:\Software\Classes\Local Settings\Software\Microsoft\Windows\Shell\MuiCache',
            'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\FeatureUsage'
        )) { [void]$valueRoots.Add($root) }
    }

    foreach ($root in @($keyRoots.ToArray() | Select-Object -Unique)) {
        if (-not (Test-Path -LiteralPath $root)) { continue }
        Update-TaC9CleanupDiscoveryStatus -Text "Advanced cleanup registry discovery: $root"
        try {
            foreach ($first in @(Get-ChildItem -LiteralPath $root -ErrorAction SilentlyContinue | Select-Object -First 2500)) {
                $secondIdentities = New-Object System.Collections.Generic.List[object]
                if (-not (Test-TaC9ProtectedRegistryPath -Path $first.PSPath)) {
                    foreach ($identity in @($Identities)) {
                        $confidence = Get-TaC9OwnershipConfidence -Value ([string]$first.PSChildName) -Identity $identity
                        if ($null -ne $confidence) {
                            Add-TaC9CleanupCandidate -Map $CandidateMap -Candidate (New-TaC9CleanupCandidate -Kind 'Registry key' -Target ([string]$first.PSPath) -AppName $identity.DisplayName -Confidence $confidence -Reason 'Application-specific registry key name match')
                        }
                        if ($confidence -eq 'Review' -or (Test-TaC9PublisherContainerMatch -Value ([string]$first.PSChildName) -Identity $identity)) { [void]$secondIdentities.Add($identity) }
                    }
                }
                if (($null -ne $RegistryRootsOverride -and $RegistryRootsOverride.Count -gt 0) -or [string]$first.PSChildName -ieq 'Microsoft') {
                    foreach ($identity in @($Identities)) { if (-not $secondIdentities.Contains($identity)) { [void]$secondIdentities.Add($identity) } }
                }
                if ($secondIdentities.Count -eq 0) { continue }
                foreach ($second in @(Get-ChildItem -LiteralPath $first.PSPath -ErrorAction SilentlyContinue | Select-Object -First 1500)) {
                    if (Test-TaC9ProtectedRegistryPath -Path $second.PSPath) { continue }
                    foreach ($identity in @($secondIdentities.ToArray())) {
                        $confidence = Get-TaC9OwnershipConfidence -Value ([string]$second.PSChildName) -Identity $identity
                        if ($null -eq $confidence) { continue }
                        if ($confidence -eq 'Review' -and (Test-TaC9PublisherContainerMatch -Value ([string]$first.PSChildName) -Identity $identity)) { $confidence = 'High' }
                        Add-TaC9CleanupCandidate -Map $CandidateMap -Candidate (New-TaC9CleanupCandidate -Kind 'Registry key' -Target ([string]$second.PSPath) -AppName $identity.DisplayName -Confidence $confidence -Reason 'Nested vendor/application registry key match')
                    }
                }
            }
        } catch { Write-TaC9Log "Advanced registry discovery skipped $root : $($_.Exception.Message)" }
    }

    if ($null -eq $RegistryRootsOverride -or $RegistryRootsOverride.Count -eq 0) {
        foreach ($root in @(
            'HKCU:\Software\Microsoft\Windows\CurrentVersion\App Paths',
            'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths',
            'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\App Paths',
            'HKCU:\Software\Classes\Applications',
            'HKLM:\SOFTWARE\Classes\Applications',
            'HKCU:\Software\Classes\AppID',
            'HKLM:\SOFTWARE\Classes\AppID'
        )) {
            if (-not (Test-Path -LiteralPath $root)) { continue }
            foreach ($key in @(Get-ChildItem -LiteralPath $root -ErrorAction SilentlyContinue | Select-Object -First 2500)) {
                if (Test-TaC9ProtectedRegistryPath -Path $key.PSPath) { continue }
                foreach ($identity in @($Identities)) {
                    $confidence = Get-TaC9OwnershipConfidence -Value ([string]$key.PSChildName) -Identity $identity
                    if ($null -eq $confidence) { continue }
                    Add-TaC9CleanupCandidate -Map $CandidateMap -Candidate (New-TaC9CleanupCandidate -Kind 'Registry key' -Target ([string]$key.PSPath) -AppName $identity.DisplayName -Confidence $confidence -Reason 'Application path or file-association registration match')
                }
            }
        }
        Get-TaC9RegistryValueCandidates -Roots @($valueRoots.ToArray()) -Identities $Identities -CandidateMap $CandidateMap
    }
}

function Get-TaC9BatchServiceCandidates {
    param([object[]]$Identities, [hashtable]$CandidateMap)
    $blockedNames = '^(?:wuauserv|bits|cryptsvc|trustedinstaller|usosvc|dosvc|appxsvc|clipsvc|installservice|staterepository|brokerinfrastructure|profsvc|usermanager|eventlog|rpcss|dcomlaunch|winmgmt|windefend|securityhealthservice|mpssvc|bfe|dhcp|dnscache|nlasvc|nsi|netprofm|wlansvc)$'
    Update-TaC9CleanupDiscoveryStatus -Text 'Advanced cleanup service discovery...'
    try {
        foreach ($service in @(Get-CimInstance Win32_Service -ErrorAction SilentlyContinue)) {
            if ([string]$service.Name -match $blockedNames) { continue }
            $pathText = [string]$service.PathName
            $exe = Get-TaC9CommandExecutable -CommandLine $pathText
            if (-not [string]::IsNullOrWhiteSpace($exe) -and (Test-TaC9ProtectedCleanupPath -Path $exe)) { continue }
            foreach ($identity in @($Identities)) {
                $confidence = Get-TaC9OwnershipConfidence -Value ("$($service.Name) $($service.DisplayName) $pathText") -Identity $identity
                if (-not [string]::IsNullOrWhiteSpace($exe)) {
                    foreach ($ownedPath in @($identity.OwnedPaths)) {
                        if (Test-TaC9CleanupPathUnder -Path $exe -Parent $ownedPath) { $confidence = 'High' }
                    }
                }
                if ($null -eq $confidence) { continue }
                Add-TaC9CleanupCandidate -Map $CandidateMap -Candidate (New-TaC9CleanupCandidate -Kind 'Service' -Target ([string]$service.Name) -AppName $identity.DisplayName -Confidence $confidence -Reason 'Service name or executable belongs to the selected application' -Details $pathText)
            }
        }
    } catch { Write-TaC9Log "Advanced service discovery skipped: $($_.Exception.Message)" }
}

function Get-TaC9BatchTaskCandidates {
    param([object[]]$Identities, [hashtable]$CandidateMap)
    Update-TaC9CleanupDiscoveryStatus -Text 'Advanced cleanup scheduled-task discovery...'
    try {
        foreach ($task in @(Get-ScheduledTask -ErrorAction SilentlyContinue)) {
            if ([string]$task.TaskPath -like '\Microsoft\*') { continue }
            $actions = @($task.Actions | ForEach-Object { "$($_.Execute) $($_.Arguments) $($_.WorkingDirectory)" }) -join ' '
            foreach ($identity in @($Identities)) {
                $confidence = Get-TaC9OwnershipConfidence -Value ("$($task.TaskPath)$($task.TaskName) $actions") -Identity $identity
                foreach ($action in @($task.Actions)) {
                    $actionPath = Resolve-TaC9CleanupPath -Path ([string]$action.Execute)
                    if ([string]::IsNullOrWhiteSpace($actionPath)) { continue }
                    foreach ($ownedPath in @($identity.OwnedPaths)) {
                        if (Test-TaC9CleanupPathUnder -Path $actionPath -Parent $ownedPath) { $confidence = 'High' }
                    }
                }
                if ($null -eq $confidence) { continue }
                Add-TaC9CleanupCandidate -Map $CandidateMap -Candidate (New-TaC9CleanupCandidate -Kind 'Scheduled task' -Target ("$($task.TaskPath)$($task.TaskName)") -TaskName ([string]$task.TaskName) -TaskPath ([string]$task.TaskPath) -AppName $identity.DisplayName -Confidence $confidence -Reason 'Scheduled task name or action matches the selected application' -Details $actions)
            }
        }
    } catch { Write-TaC9Log "Advanced scheduled-task discovery skipped: $($_.Exception.Message)" }
}

function Get-TaC9BatchCleanupCandidates {
    param(
        [object[]]$Identities,
        [string[]]$FileRootsOverride,
        [string[]]$RegistryRootsOverride,
        [switch]$SkipRegistry,
        [switch]$SkipServices,
        [switch]$SkipTasks
    )
    $candidateMap = @{}
    Get-TaC9BatchFileCandidates -Identities $Identities -CandidateMap $candidateMap -FileRootsOverride $FileRootsOverride
    if (-not $SkipRegistry) { Get-TaC9BatchRegistryCandidates -Identities $Identities -CandidateMap $candidateMap -RegistryRootsOverride $RegistryRootsOverride }
    if (-not $SkipServices) { Get-TaC9BatchServiceCandidates -Identities $Identities -CandidateMap $candidateMap }
    if (-not $SkipTasks) { Get-TaC9BatchTaskCandidates -Identities $Identities -CandidateMap $candidateMap }

    $sharedLocations = @(Get-TaC9UnselectedInstallLocations -Identities $Identities)
    foreach ($candidate in @($candidateMap.Values)) {
        if ($candidate.Kind -notin @('Folder','File')) { continue }
        foreach ($location in $sharedLocations) {
            if ((Test-TaC9CleanupPathUnder -Path $location -Parent $candidate.Target) -or (Test-TaC9CleanupPathUnder -Path $candidate.Target -Parent $location)) {
                $candidate.Confidence = 'Review'
                $candidate.DefaultSelected = $false
                $candidate.Reason = "$($candidate.Reason); path is shared with an unselected installed app"
                break
            }
        }
    }
    $ordered = @($candidateMap.Values | Sort-Object @{Expression={([string]$_.Target).Length}},Kind,Target)
    $compressed = New-Object System.Collections.Generic.List[object]
    foreach ($candidate in $ordered) {
        $coveredBy = $null
        foreach ($parent in @($compressed.ToArray())) {
            if ($parent.Confidence -ne 'High') { continue }
            if ($parent.Kind -eq 'Folder' -and $candidate.Kind -in @('Folder','File')) {
                if (Test-TaC9CleanupPathUnder -Path $candidate.Target -Parent $parent.Target) { $coveredBy = $parent; break }
            }
            if ($parent.Kind -eq 'Registry key' -and $candidate.Kind -in @('Registry key','Registry value')) {
                $parentPath = ([string]$parent.Target).TrimEnd('\')
                $candidatePath = ([string]$candidate.Target).TrimEnd('\')
                if ($candidatePath.Equals($parentPath,[System.StringComparison]::OrdinalIgnoreCase) -or $candidatePath.StartsWith(($parentPath + '\'),[System.StringComparison]::OrdinalIgnoreCase)) { $coveredBy = $parent; break }
            }
        }
        if ($null -ne $coveredBy) {
            $coveredBy.AppNames = @(@($coveredBy.AppNames) + @($candidate.AppNames) | Select-Object -Unique)
            continue
        }
        [void]$compressed.Add($candidate)
    }
    return @($compressed.ToArray() | Sort-Object @{Expression={if($_.Confidence -eq 'High'){0}else{1}}},Kind,Target)
}

function Show-TaC9AdvancedCleanupReview {
    param([object[]]$Candidates, [System.Windows.Forms.IWin32Window]$Owner)
    if (@($Candidates).Count -eq 0) { return @() }

    $dialog = New-Object System.Windows.Forms.Form
    $dialog.Text = 'TaC9 Advanced Leftover Review'
    $dialog.Size = Sz 1260 760
    $dialog.MinimumSize = Sz 1040 640
    $dialog.StartPosition = 'CenterParent'
    $dialog.BackColor = $script:TaC9Dark
    $dialog.ForeColor = $script:TaC9Text
    $dialog.FormBorderStyle = [System.Windows.Forms.FormBorderStyle]::Sizable
    $dialog.MaximizeBox = $true
    try { Set-TaC9BackgroundImageSafe $dialog } catch {}

    $title = New-Object System.Windows.Forms.Label
    $title.Text = 'TaC9 Advanced Leftover Review'
    $title.Font = FontT 20 ([System.Drawing.FontStyle]::Bold)
    $title.ForeColor = $script:TaC9Yellow
    $title.BackColor = [System.Drawing.Color]::Transparent
    $title.Location = Pt 24 18
    $title.Size = Sz 900 38
    $dialog.Controls.Add($title)

    $summary = New-Object System.Windows.Forms.Label
    $summary.Text = 'Only high-confidence app-owned files, folders, and shortcuts can be removed. Registry data, services, scheduled tasks, ambiguous matches, Windows, drivers, and shared components are protected.'
    $summary.Font = FontT 9.5
    $summary.ForeColor = [System.Drawing.Color]::FromArgb(210,220,235)
    $summary.BackColor = [System.Drawing.Color]::Transparent
    $summary.Location = Pt 26 60
    $summary.Size = Sz 1180 42
    $summary.Anchor = 'Top,Left,Right'
    $dialog.Controls.Add($summary)

    $gridReview = New-Object System.Windows.Forms.DataGridView
    $gridReview.Location = Pt 24 108
    $gridReview.Size = Sz 1194 520
    $gridReview.Anchor = 'Top,Bottom,Left,Right'
    $gridReview.AllowUserToAddRows = $false
    $gridReview.AllowUserToDeleteRows = $false
    $gridReview.AllowUserToResizeRows = $false
    $gridReview.RowHeadersVisible = $false
    $gridReview.MultiSelect = $false
    $gridReview.SelectionMode = [System.Windows.Forms.DataGridViewSelectionMode]::FullRowSelect
    $gridReview.BackgroundColor = [System.Drawing.Color]::FromArgb(3,8,16)
    $gridReview.GridColor = [System.Drawing.Color]::FromArgb(38,70,100)
    $gridReview.ForeColor = $script:TaC9Text
    $gridReview.DefaultCellStyle.BackColor = [System.Drawing.Color]::FromArgb(5,14,25)
    $gridReview.DefaultCellStyle.ForeColor = $script:TaC9Text
    $gridReview.DefaultCellStyle.SelectionBackColor = [System.Drawing.Color]::FromArgb(15,74,120)
    $gridReview.ColumnHeadersDefaultCellStyle.BackColor = [System.Drawing.Color]::FromArgb(8,20,34)
    $gridReview.ColumnHeadersDefaultCellStyle.ForeColor = $script:TaC9Yellow
    $gridReview.EnableHeadersVisualStyles = $false

    $selectColumn = New-Object System.Windows.Forms.DataGridViewCheckBoxColumn
    $selectColumn.Name = 'Clean'
    $selectColumn.HeaderText = 'Clean'
    $selectColumn.Width = 52
    [void]$gridReview.Columns.Add($selectColumn)
    foreach ($columnInfo in @(
        @{Name='App';Header='Selected app(s)';Width=180},
        @{Name='Kind';Header='Type';Width=105},
        @{Name='Confidence';Header='Confidence';Width=85},
        @{Name='Target';Header='Leftover location';Width=450},
        @{Name='Reason';Header='Why it matched';Width=300}
    )) {
        $column = New-Object System.Windows.Forms.DataGridViewTextBoxColumn
        $column.Name = $columnInfo.Name
        $column.HeaderText = $columnInfo.Header
        $column.Width = $columnInfo.Width
        $column.ReadOnly = $true
        [void]$gridReview.Columns.Add($column)
    }

    foreach ($candidate in @($Candidates)) {
        $target = [string]$candidate.Target
        if (-not [string]::IsNullOrWhiteSpace([string]$candidate.ValueName)) { $target += ' -> ' + [string]$candidate.ValueName }
        $index = $gridReview.Rows.Add([bool]$candidate.DefaultSelected, (@($candidate.AppNames) -join '; '), [string]$candidate.Kind, [string]$candidate.Confidence, $target, [string]$candidate.Reason)
        $gridReview.Rows[$index].Tag = $candidate
        if ($candidate.Confidence -eq 'Review') { $gridReview.Rows[$index].DefaultCellStyle.ForeColor = [System.Drawing.Color]::FromArgb(255,205,110) }
    }
    $dialog.Controls.Add($gridReview)

    $selectRecommended = New-Object System.Windows.Forms.Button
    $selectRecommended.Text = 'RESET SAFE SELECTION'
    $selectRecommended.Location = Pt 24 650
    $selectRecommended.Size = Sz 190 38
    $selectRecommended.Anchor = 'Bottom,Left'
    Style-TaC9FlatButton $selectRecommended 'Blue'
    $selectRecommended.Add_Click({ foreach ($row in $gridReview.Rows) { $row.Cells['Clean'].Value = (Test-TaC9UserSafeCleanupCandidate -Candidate $row.Tag) } })
    $dialog.Controls.Add($selectRecommended)

    $selectAll = New-Object System.Windows.Forms.Button
    $selectAll.Text = 'SELECT SAFE'
    $selectAll.Location = Pt 220 650
    $selectAll.Size = Sz 130 38
    $selectAll.Anchor = 'Bottom,Left'
    Style-TaC9FlatButton $selectAll 'Blue'
    $selectAll.Add_Click({
        try { $gridReview.EndEdit() } catch {}
        foreach ($row in $gridReview.Rows) { $row.Cells['Clean'].Value = (Test-TaC9UserSafeCleanupCandidate -Candidate $row.Tag) }
    })
    $dialog.Controls.Add($selectAll)

    $clear = New-Object System.Windows.Forms.Button
    $clear.Text = 'CLEAR'
    $clear.Location = Pt 356 650
    $clear.Size = Sz 110 38
    $clear.Anchor = 'Bottom,Left'
    Style-TaC9FlatButton $clear 'Dark'
    $clear.Add_Click({ foreach ($row in $gridReview.Rows) { $row.Cells['Clean'].Value = $false } })
    $dialog.Controls.Add($clear)

    $skip = New-Object System.Windows.Forms.Button
    $skip.Text = 'SKIP LEFTOVERS'
    $skip.Location = Pt 856 650
    $skip.Size = Sz 165 38
    $skip.Anchor = 'Bottom,Right'
    Style-TaC9FlatButton $skip 'Dark'
    $skip.Add_Click({ $dialog.Tag = @(); $dialog.DialogResult = [System.Windows.Forms.DialogResult]::Cancel; $dialog.Close() })
    $dialog.Controls.Add($skip)

    $remove = New-Object System.Windows.Forms.Button
    $remove.Text = 'REMOVE SELECTED'
    $remove.Location = Pt 1028 650
    $remove.Size = Sz 190 38
    $remove.Anchor = 'Bottom,Right'
    Style-TaC9FlatButton $remove 'Yellow'
    $remove.Add_Click({
        try { $gridReview.EndEdit() } catch {}
        $selected = New-Object System.Collections.Generic.List[object]
        foreach ($row in $gridReview.Rows) {
            try {
                if ([bool]$row.Cells['Clean'].Value -and (Test-TaC9UserSafeCleanupCandidate -Candidate $row.Tag)) {
                    [void]$selected.Add($row.Tag)
                }
            } catch {}
        }
        if ($selected.Count -eq 0) {
            [System.Windows.Forms.MessageBox]::Show($dialog, 'No leftover items are selected.', 'TaC9 Advanced Cleanup', 'OK', 'Information') | Out-Null
            return
        }
        $answer = [System.Windows.Forms.MessageBox]::Show(
            $dialog,
            "Remove $($selected.Count) high-confidence app-owned leftover item(s)?`n`nOnly displayed files, folders, and shortcuts will be removed. Registry data, services, scheduled tasks, ambiguous matches, and protected Windows locations are excluded.",
            'Confirm leftover cleanup',
            [System.Windows.Forms.MessageBoxButtons]::YesNo,
            [System.Windows.Forms.MessageBoxIcon]::Warning
        )
        if ($answer -ne [System.Windows.Forms.DialogResult]::Yes) { return }
        $dialog.Tag = @($selected.ToArray())
        $dialog.DialogResult = [System.Windows.Forms.DialogResult]::OK
        $dialog.Close()
    })
    $dialog.Controls.Add($remove)

    [void]$dialog.ShowDialog($Owner)
    if ($null -eq $dialog.Tag) { return @() }
    return @($dialog.Tag)
}

function Backup-TaC9CleanupRegistryKeyRequired {
    param([string]$Path, [string]$Reason)
    $backupPath = Backup-TaC9RegistryKey -PsPath $Path -Reason $Reason
    if ([string]::IsNullOrWhiteSpace([string]$backupPath) -or
        -not (Test-Path -LiteralPath $backupPath -PathType Leaf) -or
        (Get-Item -LiteralPath $backupPath -ErrorAction Stop).Length -le 0) {
        throw "Registry backup could not be verified for $Path. Nothing was removed."
    }
    return [string]$backupPath
}

function Invoke-TaC9ApplyCleanupCandidates {
    param([object[]]$Candidates)
    $requestedCandidates = @($Candidates)
    $Candidates = @($requestedCandidates | Where-Object { Test-TaC9UserSafeCleanupCandidate -Candidate $_ })
    $refusedCount = $requestedCandidates.Count - $Candidates.Count
    if ($refusedCount -gt 0) {
        Write-TaC9Log "User-safe policy refused $refusedCount unsupported or ambiguous cleanup candidate(s) before deletion."
    }

    $sessionDir = Join-Path $LogDir ('Advanced_Cleanup_' + (Get-Date -Format 'yyyyMMdd_HHmmss'))
    New-Item -ItemType Directory -Path $sessionDir -Force | Out-Null
    $manifestPath = Join-Path $sessionDir 'Cleanup_Manifest.json'
    @($Candidates | Select-Object Kind,Target,ValueName,TaskName,TaskPath,Details,AppNames,Confidence,Reason) | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $manifestPath -Encoding UTF8

    $results = New-Object System.Collections.Generic.List[object]
    $priority = @{ 'Shortcut' = 0; 'File' = 1; 'Folder' = 2 }
    $orderedCandidates = @($Candidates | Sort-Object @{Expression={ if ($priority.ContainsKey([string]$_.Kind)) { $priority[[string]$_.Kind] } else { 99 } }}, @{Expression={ if ([string]$_.Kind -eq 'Folder') { -([string]$_.Target).Length } else { 0 } }})
    foreach ($candidate in $orderedCandidates) {
        $statusText = 'Removed'
        $errorText = ''
        try {
            if (-not (Test-TaC9UserSafeCleanupCandidate -Candidate $candidate)) {
                throw 'User-safe policy refused this cleanup candidate.'
            }
            switch ([string]$candidate.Kind) {
                { $_ -in @('Folder','File','Shortcut') } {
                    if (Test-TaC9ProtectedCleanupPath -Path $candidate.Target) { throw 'Protected path refused by the final safety check.' }
                    if (Test-Path -LiteralPath $candidate.Target) { Remove-Item -LiteralPath $candidate.Target -Recurse -Force -ErrorAction Stop } else { $statusText = 'Already absent' }
                }
                default { throw "Unsupported cleanup item type: $($candidate.Kind)" }
            }
            Write-TaC9Log "Advanced cleanup $statusText : $($candidate.Kind) | $($candidate.Target) $($candidate.ValueName)"
        } catch {
            $statusText = 'Failed'
            $errorText = $_.Exception.Message
            Write-TaC9Log "Advanced cleanup failed: $($candidate.Kind) | $($candidate.Target) $($candidate.ValueName) | $errorText"
        }
        [void]$results.Add([pscustomobject]@{ Kind=$candidate.Kind; Target=$candidate.Target; ValueName=$candidate.ValueName; Status=$statusText; Error=$errorText })
    }

    $resultsPath = Join-Path $sessionDir 'Cleanup_Results.json'
    @($results.ToArray()) | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $resultsPath -Encoding UTF8
    $removed = @($results | Where-Object { $_.Status -eq 'Removed' }).Count
    $failed = @($results | Where-Object { $_.Status -eq 'Failed' }).Count
    return [pscustomobject]@{ Removed=$removed; Failed=$failed; Refused=$refusedCount; SessionDir=$sessionDir; Results=@($results.ToArray()) }
}

function Invoke-TaC9BatchAdvancedCleanup {
    param(
        [object[]]$Identities,
        [System.Windows.Forms.IWin32Window]$Owner,
        $StatusLabel,
        $TaskLabel,
        $ListBox,
        $ProgressBar,
        $PercentLabel
    )
    $summary = [pscustomobject]@{ Found=0; Selected=0; Removed=0; Failed=0; Refused=0; Skipped=$true; SessionDir='' }
    if (@($Identities).Count -eq 0) { return $summary }

    try { $StatusLabel.Text = 'Scanning for safe app leftovers...'; $TaskLabel.Text = "Safe cleanup scan`r`nApp-owned files and shortcuts"; $ProgressBar.Value = 68; $PercentLabel.Text = '68%'; [System.Windows.Forms.Application]::DoEvents() } catch {}
    Write-TaC9Log "Batch advanced cleanup scan started for $(@($Identities).Count) selected app identity record(s)."
    $discovered = @(Get-TaC9BatchCleanupCandidates -Identities $Identities -SkipRegistry -SkipServices -SkipTasks)
    $candidates = @($discovered | Where-Object { Test-TaC9UserSafeCleanupCandidate -Candidate $_ })
    $excludedCount = $discovered.Count - $candidates.Count
    Write-TaC9Log "User-safe leftover filter: displayed=$($candidates.Count), excluded=$excludedCount. Registry, services, tasks, and ambiguous/shared matches are not user-removable."
    $summary.Found = $candidates.Count
    [void]$ListBox.Items.Add("SCAN    - Found $($candidates.Count) deduplicated leftover candidate(s).")
    try { $ListBox.TopIndex = [Math]::Max(0, $ListBox.Items.Count - 1) } catch {}
    if ($candidates.Count -eq 0) { $summary.Skipped = $false; return $summary }

    try { $StatusLabel.Text = "Review $($candidates.Count) safe leftover candidate(s)..."; $TaskLabel.Text = "Waiting for review`r`nSafe app-owned items only"; $ProgressBar.Value = 76; $PercentLabel.Text = '76%'; [System.Windows.Forms.Application]::DoEvents() } catch {}
    $selected = @(Show-TaC9AdvancedCleanupReview -Candidates $candidates -Owner $Owner)
    $summary.Selected = $selected.Count
    if ($selected.Count -eq 0) {
        [void]$ListBox.Items.Add('REVIEW  - Leftover removal skipped; normal app uninstall pass remains complete.')
        Write-TaC9Log 'Batch advanced cleanup review closed with no leftovers selected.'
        return $summary
    }

    $summary.Skipped = $false
    try { $StatusLabel.Text = "Removing $($selected.Count) safe leftover item(s)..."; $TaskLabel.Text = "Applying safe cleanup`r`nManifest first"; $ProgressBar.Value = 84; $PercentLabel.Text = '84%'; [System.Windows.Forms.Application]::DoEvents() } catch {}
    $result = Invoke-TaC9ApplyCleanupCandidates -Candidates $selected
    $summary.Removed = $result.Removed
    $summary.Failed = $result.Failed
    $summary.SessionDir = $result.SessionDir
    [void]$ListBox.Items.Add("CLEANUP - Removed $($result.Removed); failed $($result.Failed). Manifest: $($result.SessionDir)")
    try { $ListBox.TopIndex = [Math]::Max(0, $ListBox.Items.Count - 1); $ProgressBar.Value = 94; $PercentLabel.Text = '94%'; [System.Windows.Forms.Application]::DoEvents() } catch {}
    return $summary
}

# END TAC9_BATCH_CLEANUP_ENGINE

function Invoke-TaC9JobWithUiHeartbeat {
    param(
        [scriptblock]$ScriptBlock,
        [object[]]$ArgumentList,
        [string]$WorkingText,
        [int]$TimeoutSeconds = 900
    )

    $job = $null
    try {
        $job = Start-Job -ScriptBlock $ScriptBlock -ArgumentList $ArgumentList -ErrorAction Stop
        $sw = [System.Diagnostics.Stopwatch]::StartNew()
        while ($job.State -eq 'Running') {
            try {
                $liveText = "$WorkingText ... still working ($([int]$sw.Elapsed.TotalSeconds)s)"
                $status.Text = $liveText
                if ($null -ne $script:TaC9ActiveProgressStatus) { $script:TaC9ActiveProgressStatus.Text = $liveText }
                [System.Windows.Forms.Application]::DoEvents()
            } catch {}
            Start-Sleep -Milliseconds 250
            if ($sw.Elapsed.TotalSeconds -gt $TimeoutSeconds) {
                try { Stop-Job -Job $job -ErrorAction SilentlyContinue } catch {}
                throw [TimeoutException]::new("Timed out after $TimeoutSeconds seconds.")
            }
        }
        if ($job.State -notin @("Completed","Failed")) { throw [OperationCanceledException]::new("Debloat job ended with state: $($job.State)") }
        $out = $null
        try { $out = Receive-Job -Job $job -ErrorAction Stop } catch { throw $_ }
        if ($job.State -ne 'Completed') { throw "Job ended with state: $($job.State)" }
        return $out
    } finally {
        if ($null -ne $job) { try { Remove-Job -Job $job -Force -ErrorAction SilentlyContinue } catch {} }
        try { [System.Windows.Forms.Application]::DoEvents() } catch {}
    }
}

function Invoke-TaC9UninstallCommand {
    param([string]$CommandLine, [string]$AppName, [ref]$ExitCode)
    if ([string]::IsNullOrWhiteSpace($CommandLine)) { return $false }
    Write-TaC9Log "Starting uninstaller for $AppName : $CommandLine"
    try {
        $cmd = $CommandLine.Trim()
        if ($cmd -match '(?i)msiexec(\.exe)?' -and $cmd -match '(?i)\s/I\s*\{') {
            $cmd = $cmd -replace '(?i)\s/I\s*', ' /X '
            if ($cmd -notmatch '(?i)\s/q|quiet|passive') { $cmd = "$cmd /passive /norestart" }
            Write-TaC9Log "Converted MSI install/modify string to uninstall string: $cmd"
        }
        $p = Start-Process -FilePath $env:ComSpec -ArgumentList @('/c', $cmd) -Wait -PassThru -WindowStyle Normal
        Write-TaC9Log "Uninstaller finished for $AppName with exit code: $($p.ExitCode)"
        if ($null -ne $ExitCode) { $ExitCode.Value = $p.ExitCode }
        return ($p.ExitCode -in @(0,1641,3010))
    } catch {
        Write-TaC9Log "Failed to start uninstaller for $AppName | $($_.Exception.Message)"
        return $false
    }
}

function Remove-TaC9Win32App {
    param($App, [bool]$DeepClean = $false, [ref]$ExitCode)
    $name = Get-TaC9ObjValue $App 'DisplayName' 'Unknown desktop app'
    Write-TaC9Log '------------------------------'
    Write-TaC9Log "Removing scanned desktop app: $name"
    $quiet = Get-TaC9ObjValue $App 'QuietUninstallString'
    $uninstall = Get-TaC9ObjValue $App 'UninstallString'
    $cmd = if (-not [string]::IsNullOrWhiteSpace($quiet)) { $quiet } else { $uninstall }
    $processExit = $null
    $removed = Invoke-TaC9UninstallCommand -CommandLine $cmd -AppName $name -ExitCode ([ref]$processExit)
    if ($null -ne $ExitCode) { $ExitCode.Value = $processExit }

    if ($DeepClean) {
        Write-TaC9Log "Legacy direct deep cleanup was refused for $name. User-safe batch review owns leftover-file cleanup."
    }
    return $removed
}

function Remove-TaC9AppxPackage {
    param($App, [bool]$DeepClean = $false)
    $source = Get-TaC9ObjValue $App 'Source' 'Appx'
    if ($source -eq 'Win32') { return (Remove-TaC9Win32App -App $App -DeepClean $DeepClean) }
    $patterns = Get-TaC9PatternArray $App.Patterns
    Write-TaC9Log '------------------------------'
    Write-TaC9Log "Removing app: $($App.DisplayName)"
    Write-TaC9Log "Risk: $($App.Risk) | Category: $($App.Category)"
    Write-TaC9Log "Patterns: $($patterns -join '; ')"
    $removedAnything = $false

    $pkgs = @()
    try {
        $pkgs = @(Get-TaC9PremiumRemovalPackages -App $App | Where-Object {
            $match = $false
            foreach ($pattern in $patterns) { if ($_.Name -like $pattern -or $_.PackageFullName -like $pattern) { $match = $true } }
            $match
        })
    } catch { if (Test-TaC9PremiumDebloatInterrupted $_.Exception) { throw }; Write-TaC9Log "Failed to query installed packages: $($_.Exception.Message)" }

    foreach ($pkg in $pkgs) {
        Write-TaC9Log "Installed package found: $($pkg.PackageFullName)"
        if (Test-TaC9ProtectedAppxPackageName -Name ([string]$pkg.Name)) {
            Write-TaC9Log "Protected Windows package refused: $($pkg.PackageFullName)"
            continue
        }
        try {
            Invoke-TaC9JobWithUiHeartbeat -ScriptBlock { param($PackageFullName) Remove-AppxPackage -Package $PackageFullName -AllUsers -ErrorAction Stop } -ArgumentList @($pkg.PackageFullName) -WorkingText "Removing Appx package: $($App.DisplayName)" | Out-Null
            Write-TaC9Log "Removed installed package for all users: $($pkg.PackageFullName)"
            $removedAnything = $true
        } catch {
            if (Test-TaC9PremiumDebloatInterrupted $_.Exception) { throw }; Write-TaC9Log "AllUsers removal failed, trying current-user fallback: $($_.Exception.Message)"
            try {
                Invoke-TaC9JobWithUiHeartbeat -ScriptBlock { param($PackageFullName) Remove-AppxPackage -Package $PackageFullName -ErrorAction Stop } -ArgumentList @($pkg.PackageFullName) -WorkingText "Removing Appx package current-user fallback: $($App.DisplayName)" | Out-Null
                Write-TaC9Log "Removed installed package current-user fallback: $($pkg.PackageFullName)"
                $removedAnything = $true
            } catch { if (Test-TaC9PremiumDebloatInterrupted $_.Exception) { throw }; Write-TaC9Log "Failed installed package removal: $($pkg.PackageFullName) | $($_.Exception.Message)" }
        }
    }

    $provPkgs = @()
    try {
        $provPkgs = @(Get-TaC9PremiumRemovalProvisionedPackages -App $App | Where-Object {
            $match = $false
            foreach ($pattern in $patterns) { if ($_.DisplayName -like $pattern -or $_.PackageName -like $pattern) { $match = $true } }
            $match
        })
    } catch { if (Test-TaC9PremiumDebloatInterrupted $_.Exception) { throw }; Write-TaC9Log "Failed to query provisioned packages: $($_.Exception.Message)" }

    foreach ($prov in $provPkgs) {
        Write-TaC9Log "Provisioned package found: $($prov.PackageName)"
        if (Test-TaC9ProtectedAppxPackageName -Name ([string]$prov.DisplayName)) {
            Write-TaC9Log "Protected provisioned Windows package refused: $($prov.PackageName)"
            continue
        }
        try {
            Invoke-TaC9JobWithUiHeartbeat -ScriptBlock { param($PackageName) Remove-AppxProvisionedPackage -Online -PackageName $PackageName -ErrorAction Stop | Out-Null } -ArgumentList @($prov.PackageName) -WorkingText "Removing provisioned package: $($App.DisplayName)" | Out-Null
            Write-TaC9Log "Removed provisioned package: $($prov.PackageName)"
            $removedAnything = $true
        } catch { if (Test-TaC9PremiumDebloatInterrupted $_.Exception) { throw }; Write-TaC9Log "Failed provisioned package removal: $($prov.PackageName) | $($_.Exception.Message)" }
    }

    if ($DeepClean) {
        Write-TaC9Log "Legacy direct deep cleanup was refused for $($App.DisplayName). User-safe batch review owns leftover-file cleanup."
    }
    if (-not $removedAnything) { Write-TaC9Log "Already removed/not present: no matching installed/provisioned package was found for $($App.DisplayName)." }
    return $removedAnything
}

function Style-TaC9FlatButton {
    param([System.Windows.Forms.Button]$Button, [string]$Mode = 'Blue')
    try {
        $Button.FlatStyle = 'Flat'
        $Button.UseVisualStyleBackColor = $false
        $Button.Cursor = [System.Windows.Forms.Cursors]::Hand
        $Button.FlatAppearance.BorderSize = 2
        $Button.Font = FontT 9.2 ([System.Drawing.FontStyle]::Bold)
        $Button.BackColor = $script:TaC9ButtonBack
        $Button.ForeColor = $script:TaC9Yellow
        $Button.FlatAppearance.BorderColor = $script:TaC9Yellow
        $Button.FlatAppearance.MouseOverBackColor = [System.Drawing.Color]::FromArgb(30,24,4)
        $Button.FlatAppearance.MouseDownBackColor = [System.Drawing.Color]::FromArgb(45,34,2)
        $Button.Add_MouseEnter({ try { $this.BackColor = [System.Drawing.Color]::FromArgb(30,24,4) } catch {} })
        $Button.Add_MouseLeave({ try { $this.BackColor = $script:TaC9ButtonBack } catch {} })
    } catch {}
}

function Style-NavButton {
    param([System.Windows.Forms.Button]$b,[bool]$Active=$false)
    $b.FlatStyle = 'Flat'
    $b.UseVisualStyleBackColor = $false
    $b.Font = FontT 9.0 ([System.Drawing.FontStyle]::Bold)
    $b.ForeColor = $script:TaC9Yellow
    $b.Cursor = [System.Windows.Forms.Cursors]::Hand
    $b.FlatAppearance.BorderSize = 2
    $b.FlatAppearance.MouseOverBackColor = [System.Drawing.Color]::FromArgb(30,24,4)
    $b.FlatAppearance.MouseDownBackColor = [System.Drawing.Color]::FromArgb(45,34,2)
    if ($Active) {
        $b.BackColor = $script:TaC9ButtonBack
        $b.FlatAppearance.BorderColor = $script:TaC9Yellow
    } else {
        $b.BackColor = $script:TaC9ButtonBack
        $b.FlatAppearance.BorderColor = $script:TaC9Yellow
    }
}

function Get-TaC9DebloatProgressImage {
    try {
        if ($script:TaC9DebloatProgressImage -ne $null) { return $script:TaC9DebloatProgressImage }
        $p = Get-TaC9BackgroundPath
        if ($p -and (Test-Path -LiteralPath $p)) {
            $script:TaC9DebloatProgressImage = [System.Drawing.Image]::FromFile($p)
            return $script:TaC9DebloatProgressImage
        }
    } catch {}
    return $null
}

function Get-TaC9DebloatLogoImage {
    try {
        if ($script:TaC9DebloatLogoImage -ne $null) { return $script:TaC9DebloatLogoImage }
        $p = Join-Path $AssetsDir 'TaC9_Emblem.png'
        if (Test-Path -LiteralPath $p) {
            $script:TaC9DebloatLogoImage = [System.Drawing.Image]::FromFile($p)
            return $script:TaC9DebloatLogoImage
        }
    } catch {}
    return $null
}

function Add-TaC9DebloatInstallerProgressChrome {
    param([System.Windows.Forms.Form]$Form,[string]$ModeLabel = 'APP DEBLOAT')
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

                $img = Get-TaC9DebloatProgressImage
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

                $logoImg = Get-TaC9DebloatLogoImage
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
                $sf.Dispose(); $chipBrush.Dispose(); $chipFont.Dispose()
                $gold.Dispose(); $blue.Dispose(); $soft.Dispose()
            } catch {}
        })
        $Form.Add_Resize({ try { $this.Invalidate() } catch {} })
    } catch {}
}

function Add-TaC9DebloatProgressLogo {
    param([System.Windows.Forms.Form]$Form)
    try {
        $img = Get-TaC9DebloatLogoImage
        if ($img -eq $null) { return }
        $logo = New-Object System.Windows.Forms.PictureBox
        $logo.Image = $img
        $logo.SizeMode = [System.Windows.Forms.PictureBoxSizeMode]::Zoom
        $logo.BackColor = [System.Drawing.Color]::Transparent
        $logo.Location = Pt 72 70
        $logo.Size = Sz 92 92
        $Form.Controls.Add($logo)
    } catch {}
}

function New-TaC9DebloatProgressCard {
    param([int]$X,[int]$Y,[int]$W,[int]$H)
    $card = New-Object System.Windows.Forms.Panel
    $card.Location = Pt $X $Y
    $card.Size = Sz $W $H
    $card.BackColor = [System.Drawing.Color]::FromArgb(210, 5, 7, 12)
    try { $card.BorderStyle = [System.Windows.Forms.BorderStyle]::FixedSingle } catch {}
    return $card
}

# Fast-open mode: do not run Get-AppxPackage/Get-AppxProvisionedPackage before the UI appears.
# Those commands can make the Debloat app look frozen/glitchy on open.
$script:InstalledPackages = @()
$script:ProvisionedPackages = @()
$script:TaC9PackageCacheReady = $false
Write-TaC9Log 'Fast-open mode: startup package cache scan skipped. Refresh Apps or Uninstall will refresh before action.'

$form = New-Object System.Windows.Forms.Form
try { $form.Icon = [System.Drawing.Icon]::ExtractAssociatedIcon([Environment]::GetCommandLineArgs()[0]) } catch {}
try { $form.TopMost = $false } catch {}
$form.Text = 'TaC-_-9s Debloat'
$form.MinimumSize = Sz 1180 760
$form.Size = Sz 1600 1000
$form.WindowState = 'Maximized'
$form.StartPosition = 'CenterScreen'
$form.BackColor = $script:TaC9Dark
$form.AutoScaleMode = [System.Windows.Forms.AutoScaleMode]::Dpi
[void](Set-TaC9BackgroundImageSafe $form)
[void](Enable-TaC9DoubleBuffer $form)
$main = New-Object System.Windows.Forms.TableLayoutPanel
$main.Dock = [System.Windows.Forms.DockStyle]::Fill
$main.BackColor = [System.Drawing.Color]::Transparent
$main.ColumnCount = 2
$main.RowCount = 3
$main.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle([System.Windows.Forms.SizeType]::Absolute, 245))) | Out-Null
$main.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle([System.Windows.Forms.SizeType]::Percent, 100))) | Out-Null
$main.RowStyles.Add((New-Object System.Windows.Forms.RowStyle([System.Windows.Forms.SizeType]::Absolute, 285))) | Out-Null
$main.RowStyles.Add((New-Object System.Windows.Forms.RowStyle([System.Windows.Forms.SizeType]::Percent, 100))) | Out-Null
$main.RowStyles.Add((New-Object System.Windows.Forms.RowStyle([System.Windows.Forms.SizeType]::Absolute, 54))) | Out-Null
$form.Controls.Add($main)

# Header is intentionally transparent. No extra red title text; the title is built into the PNG background.
$header = New-Object System.Windows.Forms.Panel
$header.Dock = [System.Windows.Forms.DockStyle]::Fill
$header.BackColor = [System.Drawing.Color]::Transparent
$main.Controls.Add($header, 0, 0)
$main.SetColumnSpan($header, 2)

function New-TaC9HeaderButton([string]$Text, [string]$Mode) {
    $b = New-Object System.Windows.Forms.Button
    $b.Text = $Text
    $b.Size = Sz 225 38
    $b.Tag = $Mode
    Style-TaC9FlatButton $b 'Yellow'
    $b.Add_Click({ Invoke-TaC9HeaderAction -Mode ([string]$this.Tag) })
    return $b
}

$btnClearHeader = New-TaC9HeaderButton 'CLEAR SELECTED' 'Clear'
$btnRefreshHeader = New-TaC9HeaderButton 'REFRESH APPS' 'Refresh'
$btnUninstallHeader = New-TaC9HeaderButton 'UNINSTALL SELECTED' 'Uninstall'
Style-TaC9FlatButton $btnRefreshHeader 'Blue'
Style-TaC9FlatButton $btnUninstallHeader 'Danger'
$header.Controls.AddRange(@($btnRefreshHeader,$btnClearHeader,$btnUninstallHeader))

function Update-TaC9HeaderButtons {
    try {
        $gap = 8
        $w = 205
        foreach ($b in @($btnRefreshHeader,$btnClearHeader,$btnUninstallHeader)) { if ($b -ne $null) { $b.Width = $w } }
        $x = $header.ClientSize.Width - ($w * 3) - ($gap * 2) - 28
        if ($x -lt 430) { $x = 430 }
        $y = $header.ClientSize.Height - 50
        if ($y -lt 74) { $y = 74 }
        $btnRefreshHeader.Left = $x; $btnRefreshHeader.Top = $y
        $btnClearHeader.Left = $x + $w + $gap; $btnClearHeader.Top = $y
        $btnUninstallHeader.Left = $x + (($w + $gap) * 2); $btnUninstallHeader.Top = $y
    } catch {}
}
$header.Add_Resize({ Update-TaC9HeaderButtons })
$script:TaC9StartupScanHasRun = $false
$startupScanTimer = New-Object System.Windows.Forms.Timer
$startupScanTimer.Interval = 900
$startupScanTimer.Add_Tick({
    try { $startupScanTimer.Stop() } catch {}
    if ($script:TaC9StartupScanHasRun) { return }
    $script:TaC9StartupScanHasRun = $true
    foreach ($b in @($btnRefreshHeader,$btnClearHeader,$btnUninstallHeader,$openLogsSmall)) { try { if ($b -ne $null) { $b.Enabled = $false } } catch {} }
    try {
        $form.UseWaitCursor = $true
        $status.Text = 'Review selected AI/bloat apps, uncheck anything to keep, then click Uninstall Selected. Refresh Apps scans extra desktop apps only when needed.'
        [System.Windows.Forms.Application]::DoEvents()
        # Startup auto-scan disabled for faster opening. Use Refresh Apps to scan desktop apps.
        Select-TaC9ByMode -Mode 'Gaming Debloat'
        $status.Text = "Ready. Recommended Windows AI/bloat selections are loaded. Review, then click Uninstall Selected. Log: $script:LogFile"
    } catch {
        Write-TaC9Log "Delayed auto scan on open failed: $($_.Exception.Message)"
        $status.Text = "Ready. Recommended Windows AI/bloat selections are loaded. Review, then click Uninstall Selected. Log: $script:LogFile"
    } finally {
        $form.UseWaitCursor = $false
        foreach ($b in @($btnRefreshHeader,$btnClearHeader,$btnUninstallHeader,$openLogsSmall)) { try { if ($b -ne $null) { $b.Enabled = $true } } catch {} }
        try { [void]$grid.Focus() } catch {}
    }
})

$form.Add_Shown({
    Update-TaC9HeaderButtons
    try { $form.TopMost = $false } catch {}
    try {
        $status.Text = "Ready. Recommended Windows AI/bloat selections are loaded. Review, then click Uninstall Selected. Log: $script:LogFile"
        [System.Windows.Forms.Application]::DoEvents()
    } catch {}
$status.Text = "Ready. Review selected Windows AI/bloat apps, then click Uninstall Selected. Click Refresh Apps only when you want a full app/status scan. Log: $script:LogFile"
    Write-TaC9Log 'Debloat UI opened directly. Recommended selections are ready for review.'
})

function Update-TaC9TopSafeLayout {
    try {
        $clientH = [Math]::Max(760, [int]$form.ClientSize.Height)
        $topSafe = [Math]::Min(260, [Math]::Max(185, [int]($clientH * 0.22)))
        $main.RowStyles[0].Height = [single]$topSafe
        Update-TaC9HeaderButtons
    } catch {}
}
$form.Add_Resize({ Update-TaC9TopSafeLayout })
[void](Update-TaC9TopSafeLayout)
# Left side category selector like the opti app.
$sideShell = New-Object System.Windows.Forms.TableLayoutPanel
$sideShell.Dock = [System.Windows.Forms.DockStyle]::Fill
$sideShell.BackColor = $script:TaC9Panel
$sideShell.ColumnCount = 1
$sideShell.RowCount = 2
$sideShell.RowStyles.Add((New-Object System.Windows.Forms.RowStyle([System.Windows.Forms.SizeType]::Percent, 72))) | Out-Null
$sideShell.RowStyles.Add((New-Object System.Windows.Forms.RowStyle([System.Windows.Forms.SizeType]::Percent, 28))) | Out-Null
$main.Controls.Add($sideShell, 0, 1)

$categoryFrame = New-Object System.Windows.Forms.Panel
$categoryFrame.Dock = [System.Windows.Forms.DockStyle]::Fill
$categoryFrame.Padding = New-Object System.Windows.Forms.Padding(6,6,6,6)
$categoryFrame.BackColor = $script:TaC9Panel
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

$sidebar = New-Object System.Windows.Forms.FlowLayoutPanel
$sidebar.Dock = [System.Windows.Forms.DockStyle]::Fill
$sidebar.BackColor = $script:TaC9Panel
$sidebar.FlowDirection = [System.Windows.Forms.FlowDirection]::TopDown
$sidebar.WrapContents = $false
$sidebar.AutoScroll = $false
$sidebar.Padding = New-Object System.Windows.Forms.Padding(0,0,0,0)
$categoryFrame.Controls.Add($sidebar)

$emblem = New-Object System.Windows.Forms.PictureBox
$emblem.Dock = [System.Windows.Forms.DockStyle]::Fill
$emblem.BackColor = [System.Drawing.Color]::Transparent
$emblem.SizeMode = [System.Windows.Forms.PictureBoxSizeMode]::Zoom
$emblem.Padding = New-Object System.Windows.Forms.Padding(2,2,2,2)
$emblemPath = Join-Path $AssetsDir 'TaC9_Emblem.png'
if (Test-Path -LiteralPath $emblemPath) { try { $emblem.Image = [System.Drawing.Image]::FromFile($emblemPath) } catch {} }
$sideShell.Controls.Add($emblem, 0, 1)

# Main content: one list/grid, not separate per-app cards.
$contentOuter = New-Object System.Windows.Forms.Panel
$contentOuter.Dock = [System.Windows.Forms.DockStyle]::Fill
$contentOuter.BackColor = [System.Drawing.Color]::FromArgb(244, 1, 1, 3)
$contentOuter.Margin = New-Object System.Windows.Forms.Padding(8,3,12,8)
$contentOuter.Padding = New-Object System.Windows.Forms.Padding(10,8,10,10)
$contentOuter.Add_Paint({
    try {
        $r = New-Object System.Drawing.Rectangle(0, 0, ([Math]::Max(1, $this.Width - 1)), ([Math]::Max(1, $this.Height - 1)))
        $bluePen = New-Object System.Drawing.Pen([System.Drawing.Color]::FromArgb(210, 0, 96, 255), 1)
        $_.Graphics.DrawRectangle($bluePen, $r)
        $bluePen.Dispose()
        $goldPen = New-Object System.Drawing.Pen([System.Drawing.Color]::FromArgb(185, 255, 213, 45), 2)
        $_.Graphics.DrawLine($goldPen, 0, 0, $this.Width, 0)
        $goldPen.Dispose()
    } catch {}
})
$main.Controls.Add($contentOuter, 1, 1)

$contentLayout = New-Object System.Windows.Forms.TableLayoutPanel
$contentLayout.Dock = [System.Windows.Forms.DockStyle]::Fill
$contentLayout.BackColor = [System.Drawing.Color]::Transparent
$contentLayout.RowCount = 3
$contentLayout.ColumnCount = 1
$contentLayout.RowStyles.Add((New-Object System.Windows.Forms.RowStyle([System.Windows.Forms.SizeType]::Absolute, 34))) | Out-Null
$contentLayout.RowStyles.Add((New-Object System.Windows.Forms.RowStyle([System.Windows.Forms.SizeType]::Percent, 100))) | Out-Null
$contentLayout.RowStyles.Add((New-Object System.Windows.Forms.RowStyle([System.Windows.Forms.SizeType]::Absolute, 34))) | Out-Null
$contentOuter.Controls.Add($contentLayout)

$infoLabel = New-Object System.Windows.Forms.Label
$infoLabel.Dock = [System.Windows.Forms.DockStyle]::Fill
$infoLabel.Text = 'Recommended: review selected Windows AI/bloat apps, uncheck anything to keep, then click Uninstall Selected. Refresh Apps scans extra desktop apps.'
$infoLabel.Font = FontT 10.2 ([System.Drawing.FontStyle]::Bold)
$infoLabel.ForeColor = $script:TaC9Yellow
$infoLabel.BackColor = [System.Drawing.Color]::Transparent
$infoLabel.TextAlign = [System.Drawing.ContentAlignment]::MiddleLeft
$contentLayout.Controls.Add($infoLabel, 0, 0)

$grid = New-Object System.Windows.Forms.DataGridView
$grid.Dock = [System.Windows.Forms.DockStyle]::Fill
$grid.AllowUserToAddRows = $false
$grid.AllowUserToDeleteRows = $false
$grid.AllowUserToResizeRows = $false
$grid.MultiSelect = $false
$grid.SelectionMode = 'FullRowSelect'
$grid.RowHeadersVisible = $false
$grid.AutoSizeRowsMode = 'AllCells'
$grid.AutoSizeColumnsMode = [System.Windows.Forms.DataGridViewAutoSizeColumnsMode]::None
$grid.EditMode = [System.Windows.Forms.DataGridViewEditMode]::EditOnEnter
$grid.BackgroundColor = $script:TaC9GridBack
$grid.BorderStyle = 'None'
$grid.GridColor = $script:TaC9GridLine
$grid.CellBorderStyle = [System.Windows.Forms.DataGridViewCellBorderStyle]::SingleHorizontal
$grid.EnableHeadersVisualStyles = $false
$grid.ColumnHeadersHeight = 35
$grid.ColumnHeadersDefaultCellStyle.BackColor = $script:TaC9Panel2
$grid.ColumnHeadersDefaultCellStyle.ForeColor = $script:TaC9Yellow
$grid.ColumnHeadersDefaultCellStyle.Font = FontT 9.5 ([System.Drawing.FontStyle]::Bold)
$grid.DefaultCellStyle.BackColor = $script:TaC9GridBack
$grid.DefaultCellStyle.ForeColor = $script:TaC9Text
$grid.DefaultCellStyle.SelectionBackColor = $script:TaC9GridSelect
$grid.DefaultCellStyle.SelectionForeColor = $script:TaC9Yellow
$grid.RowsDefaultCellStyle.BackColor = $script:TaC9GridBack
$grid.RowsDefaultCellStyle.ForeColor = $script:TaC9Text
$grid.RowsDefaultCellStyle.SelectionBackColor = $script:TaC9GridSelect
$grid.RowsDefaultCellStyle.SelectionForeColor = $script:TaC9Yellow
$grid.AlternatingRowsDefaultCellStyle.BackColor = $script:TaC9GridAlt
$grid.AlternatingRowsDefaultCellStyle.SelectionBackColor = $script:TaC9GridSelect
$grid.AlternatingRowsDefaultCellStyle.SelectionForeColor = $script:TaC9Yellow
$grid.RowTemplate.Height = 44
$grid.ScrollBars = [System.Windows.Forms.ScrollBars]::Both
[void](Enable-TaC9DoubleBuffer $grid)
$colCheck = New-Object System.Windows.Forms.DataGridViewCheckBoxColumn
$colCheck.HeaderText = 'Remove'
$colCheck.Name = 'Remove'
$colCheck.Width = 76
$grid.Columns.Add($colCheck) | Out-Null

$colApp = New-Object System.Windows.Forms.DataGridViewTextBoxColumn
$colApp.HeaderText = 'Windows App'
$colApp.Name = 'App'
$colApp.Width = 300
$colApp.ReadOnly = $true
$grid.Columns.Add($colApp) | Out-Null

$colStatus = New-Object System.Windows.Forms.DataGridViewTextBoxColumn
$colStatus.HeaderText = 'Status'
$colStatus.Name = 'Status'
$colStatus.Width = 145
$colStatus.ReadOnly = $true
$grid.Columns.Add($colStatus) | Out-Null

$colCategory = New-Object System.Windows.Forms.DataGridViewTextBoxColumn
$colCategory.HeaderText = 'Type'
$colCategory.Name = 'Category'
$colCategory.Width = 165
$colCategory.ReadOnly = $true
$grid.Columns.Add($colCategory) | Out-Null

$colRisk = New-Object System.Windows.Forms.DataGridViewTextBoxColumn
$colRisk.HeaderText = 'Safety'
$colRisk.Name = 'Risk'
$colRisk.Width = 95
$colRisk.ReadOnly = $true
$grid.Columns.Add($colRisk) | Out-Null

$colPatterns = New-Object System.Windows.Forms.DataGridViewTextBoxColumn
$colPatterns.HeaderText = 'Package Pattern'
$colPatterns.Name = 'Patterns'
$colPatterns.Width = 10
$colPatterns.Visible = $false
$colPatterns.ReadOnly = $true
$grid.Columns.Add($colPatterns) | Out-Null

$colNotes = New-Object System.Windows.Forms.DataGridViewTextBoxColumn
$colNotes.HeaderText = 'Clean Description'
$colNotes.Name = 'Notes'
$colNotes.AutoSizeMode = 'Fill'
$colNotes.ReadOnly = $true
$colNotes.DefaultCellStyle.WrapMode = [System.Windows.Forms.DataGridViewTriState]::True
$grid.Columns.Add($colNotes) | Out-Null
$contentLayout.Controls.Add($grid, 0, 1)

function Invoke-TaC9GridWheelScroll($e) {
    try {
        if ($grid.RowCount -le 0) { return }
        $step = [Math]::Max(1, [Math]::Abs([int]($e.Delta / 120)))
        $current = 0
        try { $current = [int]$grid.FirstDisplayedScrollingRowIndex } catch { $current = 0 }
        if ($e.Delta -lt 0) { $newIndex = [Math]::Min(($grid.RowCount - 1), ($current + $step)) }
        else { $newIndex = [Math]::Max(0, ($current - $step)) }
        if ($newIndex -ge 0 -and $newIndex -lt $grid.RowCount) { $grid.FirstDisplayedScrollingRowIndex = $newIndex }
    } catch {}
}
$grid.Add_MouseEnter({ try { [void]$grid.Focus() } catch {} })
$grid.Add_MouseWheel({ param($sender,$e) Invoke-TaC9GridWheelScroll $e })
$contentOuter.Add_MouseWheel({ param($sender,$e) Invoke-TaC9GridWheelScroll $e })
$contentLayout.Add_MouseWheel({ param($sender,$e) Invoke-TaC9GridWheelScroll $e })


$optionsPanel = New-Object System.Windows.Forms.FlowLayoutPanel
$optionsPanel.Dock = [System.Windows.Forms.DockStyle]::Fill
$optionsPanel.BackColor = [System.Drawing.Color]::Transparent
$optionsPanel.FlowDirection = [System.Windows.Forms.FlowDirection]::LeftToRight
$optionsPanel.WrapContents = $false
$contentLayout.Controls.Add($optionsPanel, 0, 2)

$deepCleanCheck = New-Object System.Windows.Forms.CheckBox
$deepCleanCheck.Text = 'Safe leftover review: ALWAYS ON (app-owned files + folders + shortcuts only)'
$deepCleanCheck.Checked = $true
$deepCleanCheck.AutoCheck = $false
$deepCleanCheck.AutoSize = $true
$deepCleanCheck.Margin = New-Object System.Windows.Forms.Padding(4,7,20,0)
$deepCleanCheck.ForeColor = $script:TaC9Yellow
$deepCleanCheck.BackColor = [System.Drawing.Color]::Transparent
$deepCleanCheck.Font = FontT 9.0 ([System.Drawing.FontStyle]::Bold)
$optionsPanel.Controls.Add($deepCleanCheck)

$openLogsSmall = New-Object System.Windows.Forms.Button
$openLogsSmall.Text = 'OPEN LOGS'
$openLogsSmall.Size = Sz 116 26
Style-TaC9FlatButton $openLogsSmall 'Dark'
$openLogsSmall.Margin = New-Object System.Windows.Forms.Padding(4,3,4,0)
$openLogsSmall.Add_Click({ try { Start-Process explorer.exe $LogDir } catch {} })
$optionsPanel.Controls.Add($openLogsSmall)

function Set-TaC9RiskStyle($Row) {
    $risk = [string]$Row.Cells['Risk'].Value
    switch ($risk) {
        'Safe' { $Row.DefaultCellStyle.ForeColor = $script:TaC9Text }
        'Optional' { $Row.DefaultCellStyle.ForeColor = [System.Drawing.Color]::FromArgb(225, 235, 255) }
        'Gaming' { $Row.DefaultCellStyle.ForeColor = [System.Drawing.Color]::FromArgb(225, 235, 255) }
        'Widgets' { $Row.DefaultCellStyle.ForeColor = [System.Drawing.Color]::FromArgb(220, 232, 255) }
        'Xbox' { $Row.DefaultCellStyle.ForeColor = [System.Drawing.Color]::FromArgb(255, 220, 120) }
        'Codec' { $Row.DefaultCellStyle.ForeColor = [System.Drawing.Color]::FromArgb(225, 235, 255) }
        'Driver' { $Row.DefaultCellStyle.ForeColor = [System.Drawing.Color]::FromArgb(255, 220, 120) }
        'Protected' { $Row.DefaultCellStyle.ForeColor = [System.Drawing.Color]::FromArgb(255, 190, 120) }
        'Scanned' { $Row.DefaultCellStyle.ForeColor = [System.Drawing.Color]::FromArgb(225, 235, 255) }
        'Built-in' { $Row.DefaultCellStyle.ForeColor = $script:TaC9Yellow }
        'Framework' { $Row.DefaultCellStyle.ForeColor = [System.Drawing.Color]::FromArgb(165, 165, 165) }
        default { $Row.DefaultCellStyle.ForeColor = $script:TaC9Text }
    }
    if ($risk -in @('Protected','Driver','Framework')) {
        try {
            $Row.Cells['Remove'].Value = $false
            $Row.Cells['Remove'].ReadOnly = $true
            $Row.DefaultCellStyle.BackColor = $script:TaC9Panel2
            $Row.DefaultCellStyle.SelectionBackColor = $script:TaC9GridSelect
        } catch {}
    }
}

function Get-TaC9VisibleApps {
    if ($script:CurrentCategory -eq 'Other Apps') { return @($script:ScannedApps) }
    return @($script:GamingAppList)
}

function Fill-TaC9Grid {
    try { $grid.SuspendLayout() } catch {}
    try {
        $grid.Rows.Clear()
        foreach ($app in (Get-TaC9VisibleApps)) {
            $patterns = Get-TaC9PatternArray $app.Patterns
            $appStatus = Get-TaC9AppStatus -App $app
            $idx = $grid.Rows.Add([bool]$app.DefaultSelected, [string]$app.DisplayName, $appStatus, [string]$app.Category, [string]$app.Risk, ($patterns -join '; '), [string]$app.Notes)
            $grid.Rows[$idx].Tag = $app
            Set-TaC9RiskStyle -Row $grid.Rows[$idx]
        }
        try { $grid.ClearSelection(); $grid.CurrentCell = $null } catch {}
    } finally {
        try { $grid.ResumeLayout() } catch {}
    }
}

[void](Fill-TaC9Grid)
$status = New-Object System.Windows.Forms.TextBox
$status.Dock = [System.Windows.Forms.DockStyle]::Fill
$status.ReadOnly = $true
$status.BackColor = $script:TaC9Panel
$status.ForeColor = $script:TaC9Text
$status.Font = FontT 9.4 ([System.Drawing.FontStyle]::Bold)
$status.Text = "Ready. Recommended Windows AI/bloat selections are loaded. Review, then click Uninstall Selected. Log: $script:LogFile"
$main.Controls.Add($status, 0, 2)
$main.SetColumnSpan($status, 2)

function Get-TaC9SelectedCount {
    $count = 0
    foreach ($row in $grid.Rows) { try { if ([bool]$row.Cells['Remove'].Value -eq $true) { $count++ } } catch {} }
    return $count
}

function Set-TaC9ActiveCategory([string]$Category) {
    $script:CurrentCategory = $Category
    foreach ($ctrl in $sidebar.Controls) {
        if ($ctrl -is [System.Windows.Forms.Button]) { Style-NavButton $ctrl ([string]$ctrl.Tag -eq $script:CurrentCategory) }
    }
}

function Select-TaC9ByMode([string]$Mode) {
    try { $grid.EndEdit() } catch {}
    if ($Mode -eq 'Clear Selected') {
        foreach ($row in $grid.Rows) { try { if (-not $row.Cells['Remove'].ReadOnly) { $row.Cells['Remove'].Value = $false } } catch {} }
        try { $grid.RefreshEdit() } catch {}
        $status.Text = 'Selection cleared. Check apps manually or use the left Gaming Debloat category to reload recommended selections.'
        return
    }

    Set-TaC9ActiveCategory $Mode
    Fill-TaC9Grid

    if ($Mode -eq 'Gaming Debloat') {
        foreach ($row in $grid.Rows) {
            try {
                $app = $row.Tag
                $risk = [string]$row.Cells['Risk'].Value
                $select = ([bool]$app.DefaultSelected) -and ($risk -notin @('Xbox','Driver','Protected','Framework'))
                if (-not $row.Cells['Remove'].ReadOnly) { $row.Cells['Remove'].Value = $select }
            } catch {}
        }
        $status.Text = "Recommended Windows AI/bloat selections loaded. Selected count: $(Get-TaC9SelectedCount). Review the list, then click Uninstall Selected. Xbox/Game Bar/Gaming Services are only added if the user answers NO at uninstall."
    } elseif ($Mode -eq 'Other Apps') {
        foreach ($row in $grid.Rows) { try { if (-not $row.Cells['Remove'].ReadOnly) { $row.Cells['Remove'].Value = $false } } catch {} }
        $status.Text = $script:LastScanSummary
    }
    try { $grid.RefreshEdit(); $grid.Refresh() } catch {}
}

function Refresh-Categories {
    $sidebar.Controls.Clear()
    $cats = @('Gaming Debloat','Other Apps')
    foreach ($cat in $cats) {
        $b = New-Object System.Windows.Forms.Button
        $b.Text = $cat
        $b.Size = Sz 165 40
        $b.Margin = New-Object System.Windows.Forms.Padding(2,3,2,2)
        $b.Tag = $cat
        Style-NavButton $b ($cat -eq $script:CurrentCategory)
        $b.Add_Click({ Select-TaC9ByMode -Mode ([string]$this.Tag) })
        $sidebar.Controls.Add($b)
    }
    Update-TaC9CategoryButtonLayout
}

function Update-TaC9CategoryButtonLayout {
    try {
        $buttons = @($sidebar.Controls | Where-Object { $_ -is [System.Windows.Forms.Button] })
        if ($buttons.Count -le 0) { return }
        $usableH = [Math]::Max(330, $categoryFrame.ClientSize.Height - 14)
        $h = [int][Math]::Floor(($usableH - ($buttons.Count * 3)) / $buttons.Count)
        if ($h -gt 38) { $h = 38 }
        if ($h -lt 25) { $h = 25 }
        $w = [Math]::Max(146, $sidebar.ClientSize.Width - 4)
        foreach ($btn in $buttons) {
            $btn.Width = $w
            $btn.Height = $h
            $btn.Margin = New-Object System.Windows.Forms.Padding(2,2,2,1)
            if ($h -le 27) { $btn.Font = FontT 8.0 ([System.Drawing.FontStyle]::Bold) }
            elseif ($h -le 32) { $btn.Font = FontT 8.6 ([System.Drawing.FontStyle]::Bold) }
            else { $btn.Font = FontT 9.2 ([System.Drawing.FontStyle]::Bold) }
        }
        try { $categoryFrame.Invalidate() } catch {}
    } catch {}
}
$sidebar.Add_Resize({ Update-TaC9CategoryButtonLayout })
$categoryFrame.Add_Resize({ Update-TaC9CategoryButtonLayout })
[void](Refresh-Categories)
[void](Select-TaC9ByMode -Mode 'Gaming Debloat')
function Set-TaC9XboxRowsForAnswer([System.Windows.Forms.DialogResult]$Answer) {
    try { $grid.EndEdit() } catch {}
    $changed = 0
    foreach ($row in $grid.Rows) {
        try {
            $risk = [string]$row.Cells['Risk'].Value
            $name = [string]$row.Cells['App'].Value
            if ($risk -eq 'Xbox' -or $name -match 'Xbox|Game Bar|Gaming Services') {
                if ($Answer -eq [System.Windows.Forms.DialogResult]::No) {
                    $row.Cells['Remove'].Value = $true
                    $changed++
                } elseif ($Answer -eq [System.Windows.Forms.DialogResult]::Yes) {
                    $row.Cells['Remove'].Value = $false
                    $changed++
                }
            }
        } catch {}
    }
    try { $grid.RefreshEdit(); $grid.Refresh() } catch {}
    if ($Answer -eq [System.Windows.Forms.DialogResult]::No) {
        Write-TaC9Log "Xbox/GameSir prompt answer: NO. Xbox app, Game Bar, Gaming Services, and related Xbox packages were added to uninstall selection. Rows changed: $changed"
        $status.Text = "Xbox/Game Bar/Gaming Services added. Selected count: $(Get-TaC9SelectedCount)."
    } elseif ($Answer -eq [System.Windows.Forms.DialogResult]::Yes) {
        Write-TaC9Log "Xbox/GameSir prompt answer: YES. Xbox app, Game Bar, Gaming Services, and related Xbox packages were protected/unchecked. Rows changed: $changed"
        $status.Text = "Xbox/Game Bar/Gaming Services protected. Selected count: $(Get-TaC9SelectedCount)."
    }
}


function Show-TaC9DebloatProgressWindow {
    param(
        [object[]]$SelectedRows,
        [bool]$DeepClean
    )

    $pf = New-Object System.Windows.Forms.Form
    $pf.Text = 'TaC9 Applying - Debloat Cleanup'
    $pf.Size = Sz 1180 700
    $pf.MinimumSize = Sz 980 620
    $pf.StartPosition = 'Manual'
    try {
        $pf.Location = Pt ([Math]::Max(0, $form.Left + [int](($form.Width - $pf.Width) / 2))) ([Math]::Max(0, $form.Top + 90))
    } catch { $pf.StartPosition = 'CenterScreen' }
    $pf.BackColor = $script:TaC9Dark
    try { Add-TaC9DebloatInstallerProgressChrome -Form $pf -ModeLabel 'APP DEBLOAT' } catch { try { Set-TaC9BackgroundImageSafe $pf } catch {} }
    $pf.FormBorderStyle = [System.Windows.Forms.FormBorderStyle]::Sizable
    $pf.MaximizeBox = $true
    $pf.MinimizeBox = $true
    try { $pf.TopMost = $false } catch {}
    try { Add-TaC9DebloatProgressLogo $pf } catch {}

    $title = New-Object System.Windows.Forms.Label
    $title.Text = 'TaC-_-9s App Debloat'
    $title.Font = FontT 25 ([System.Drawing.FontStyle]::Bold)
    $title.ForeColor = $script:TaC9Text
    $title.BackColor = [System.Drawing.Color]::Transparent
    $title.Location = Pt 184 74
    $title.Size = Sz 620 44
    $title.Anchor = 'Top,Left,Right'
    $pf.Controls.Add($title)

    $subTitle = New-Object System.Windows.Forms.Label
    $subTitle.Text = 'Uninstalling selected apps, then reviewing deduplicated leftovers'
    $subTitle.Font = FontT 13 ([System.Drawing.FontStyle]::Regular)
    $subTitle.ForeColor = [System.Drawing.Color]::FromArgb(194,204,220)
    $subTitle.BackColor = [System.Drawing.Color]::Transparent
    $subTitle.Location = Pt 186 118
    $subTitle.Size = Sz 620 30
    $subTitle.Anchor = 'Top,Left,Right'
    $pf.Controls.Add($subTitle)

    $status = New-Object System.Windows.Forms.Label
    $status.Text = 'Starting...'
    $status.Font = FontT 15 ([System.Drawing.FontStyle]::Bold)
    $status.ForeColor = $script:TaC9Text
    $status.BackColor = [System.Drawing.Color]::Transparent
    $status.Location = Pt 80 205
    $status.Size = Sz 650 64
    $status.Anchor = 'Top,Left,Right'
    $pf.Controls.Add($status)

    $pctLbl = New-Object System.Windows.Forms.Label
    $pctLbl.Text = '0%'
    $pctLbl.Font = FontT 24 ([System.Drawing.FontStyle]::Bold)
    $pctLbl.ForeColor = $script:TaC9Yellow
    $pctLbl.BackColor = [System.Drawing.Color]::Transparent
    $pctLbl.TextAlign = [System.Drawing.ContentAlignment]::MiddleRight
    $pctLbl.Location = Pt 640 232
    $pctLbl.Size = Sz 90 40
    $pf.Controls.Add($pctLbl)

    $bar = New-Object System.Windows.Forms.ProgressBar
    $bar.Location = Pt 80 285
    $bar.Size = Sz 650 26
    $bar.Minimum = 0
    $bar.Maximum = 100
    $bar.Value = 0
    $bar.Anchor = 'Top,Left,Right'
    $pf.Controls.Add($bar)

    $taskCard = New-TaC9DebloatProgressCard 745 205 350 130
    $taskTitle = New-Object System.Windows.Forms.Label
    $taskTitle.Text = 'Current task'
    $taskTitle.Font = FontT 14 ([System.Drawing.FontStyle]::Bold)
    $taskTitle.ForeColor = $script:TaC9Text
    $taskTitle.BackColor = [System.Drawing.Color]::Transparent
    $taskTitle.Location = Pt 16 14
    $taskTitle.Size = Sz 310 26
    $taskCard.Controls.Add($taskTitle)
    $taskDetail = New-Object System.Windows.Forms.Label
    $taskDetail.Text = 'Waiting for selected apps'
    $taskDetail.Font = FontT 11 ([System.Drawing.FontStyle]::Regular)
    $taskDetail.ForeColor = [System.Drawing.Color]::FromArgb(194,204,220)
    $taskDetail.BackColor = [System.Drawing.Color]::Transparent
    $taskDetail.Location = Pt 16 48
    $taskDetail.Size = Sz 310 72
    $taskCard.Controls.Add($taskDetail)
    $pf.Controls.Add($taskCard)

    $policyCard = New-TaC9DebloatProgressCard 745 352 350 126
    $policyTitle = New-Object System.Windows.Forms.Label
    $policyTitle.Text = 'Cleanup policy'
    $policyTitle.Font = FontT 14 ([System.Drawing.FontStyle]::Bold)
    $policyTitle.ForeColor = $script:TaC9Text
    $policyTitle.BackColor = [System.Drawing.Color]::Transparent
    $policyTitle.Location = Pt 16 14
    $policyTitle.Size = Sz 310 26
    $policyCard.Controls.Add($policyTitle)
    $policy = New-Object System.Windows.Forms.Label
    $policy.Text = "Leftover review: required`r`nUser-safe files only`r`nLogs + manifest: saved automatically"
    $policy.Font = FontT 9.5 ([System.Drawing.FontStyle]::Regular)
    $policy.ForeColor = [System.Drawing.Color]::FromArgb(194,204,220)
    $policy.BackColor = [System.Drawing.Color]::Transparent
    $policy.Location = Pt 16 48
    $policy.Size = Sz 310 68
    $policyCard.Controls.Add($policy)
    $pf.Controls.Add($policyCard)

    $list = New-Object System.Windows.Forms.ListBox
    $list.Location = Pt 80 335
    $list.Size = Sz 650 180
    $list.Font = FontT 10
    $list.BackColor = [System.Drawing.Color]::FromArgb(2, 2, 4)
    $list.ForeColor = $script:TaC9Text
    try { $list.BorderStyle = [System.Windows.Forms.BorderStyle]::FixedSingle } catch {}
    $list.Anchor = 'Top,Bottom,Left,Right'
    foreach ($row in @($SelectedRows)) {
        try { [void]$list.Items.Add('QUEUED  - ' + [string]$row.Tag.DisplayName) } catch {}
    }
    $pf.Controls.Add($list)

    $note = New-Object System.Windows.Forms.Label
    $note.Text = 'TaC9 runs every selected uninstaller first, then opens one review table containing only high-confidence app-owned files, folders, and shortcuts. Registry data, services, tasks, Windows, drivers, and shared components are excluded.'
    $note.Font = FontT 9.5 ([System.Drawing.FontStyle]::Bold)
    $note.ForeColor = $script:TaC9Yellow
    $note.BackColor = [System.Drawing.Color]::Transparent
    $note.Location = Pt 80 548
    $note.Size = Sz 760 42
    $note.Anchor = 'Bottom,Left,Right'
    $pf.Controls.Add($note)

    $close = New-Object System.Windows.Forms.Button
    $close.Text = 'RUNNING...'
    $close.Enabled = $false
    $close.Location = Pt 955 600
    $close.Size = Sz 150 38
    $close.Anchor = 'Bottom,Right'
    Style-TaC9FlatButton $close 'Dark'
    $close.Add_Click({ $pf.Close() })
    $pf.Controls.Add($close)

    $openLog = New-Object System.Windows.Forms.Button
    $openLog.Text = 'OPEN LOGS'
    $openLog.Enabled = $false
    $openLog.Location = Pt 800 600
    $openLog.Size = Sz 150 38
    $openLog.Anchor = 'Bottom,Right'
    Style-TaC9FlatButton $openLog 'Blue'
    $openLog.Add_Click({ try { Start-Process explorer.exe $LogDir } catch {} })
    $pf.Controls.Add($openLog)

    $script:TaC9DebloatProgressRunning = $false
    $script:TaC9DebloatProgressFinished = $false
    $script:TaC9DebloatProgressRows = @($SelectedRows)

    $pf.Add_Shown({
        if ($script:TaC9DebloatProgressRunning) { return }
        $script:TaC9DebloatProgressRunning = $true
        $script:TaC9ActiveProgressStatus = $status
        try {
            $total = @($script:TaC9DebloatProgressRows).Count
            $DeepClean = $true
            $deepText = 'ALWAYS ON'
            # TaC9 change: app uninstall/debloat no longer creates a Windows restore point.
            # This keeps Debloat fast and avoids stacking restore points. Advanced cleanup still exports registry backups where used.
            $status.Text = "Starting uninstall. Restore point skipped for Debloat app removals. Deep cleanup: $deepText."
            try { $taskDetail.Text = "Preparing debloat`r`nDeep cleanup: $deepText" } catch {}
            [void]$list.Items.Add('RESTORE - Skipped by TaC9 setting: Debloat uninstall does not create restore points.')
            try { $list.TopIndex = [Math]::Max(0, $list.Items.Count - 1) } catch {}
            try { $bar.Value = 5; $pctLbl.Text = '5%' } catch {}
            [System.Windows.Forms.Application]::DoEvents()

            Write-TaC9Log 'Debloat uninstall started without creating a Windows restore point by TaC9 setting.'
            $status.Text = "Deep cleanup: $deepText. Uninstalling selected apps..."
            try { $taskDetail.Text = "Uninstalling apps`r`n$total selected" } catch {}
            [System.Windows.Forms.Application]::DoEvents()

            $count = 0
            $removedCount = 0
            $cleanupSummary = [pscustomobject]@{ Found=0; Selected=0; Removed=0; Failed=0; Refused=0; Skipped=$true; SessionDir='' }
            $batchIdentities = @()
            foreach ($identityRow in @($script:TaC9DebloatProgressRows)) {
                try { $batchIdentities += Get-TaC9BatchAppIdentity -App $identityRow.Tag }
                catch { Write-TaC9Log "Could not capture advanced cleanup identity before uninstall: $($_.Exception.Message)" }
            }
            Write-TaC9Log "Captured $($batchIdentities.Count) application identity record(s) before the uninstall pass."
            foreach ($row in @($script:TaC9DebloatProgressRows)) {
                $count++
                $app = $row.Tag
                $display = 'Unknown app'
                try { $display = [string]$app.DisplayName } catch {}
                $startPct = 5 + [int][Math]::Round((([double]($count - 1) / [double][Math]::Max(1,$total)) * 55), 0)
                if ($startPct -lt 5) { $startPct = 5 }
                if ($startPct -gt 95) { $startPct = 95 }
                try { $bar.Value = $startPct; $pctLbl.Text = "$startPct%" } catch {}
                $status.Text = "Removing $count of ${total}: $display"
                try { $taskDetail.Text = "Removing $count of ${total}`r`n$display" } catch {}
                [void]$list.Items.Add(("RUNNING - Removing {0} of {1}: {2}" -f $count, $total, $display))
                try { $list.TopIndex = [Math]::Max(0, $list.Items.Count - 1) } catch {}
                [System.Windows.Forms.Application]::DoEvents()

                $removed = $false
                try { $removed = [bool](Remove-TaC9AppxPackage -App $app -DeepClean $false) }
                catch {
                    $removed = $false
                    Write-TaC9Log "Progress window removal error for $display | $($_.Exception.Message)"
                    [void]$list.Items.Add(('WARN    - Error removing ' + $display + ': ' + $_.Exception.Message))
                }
                if ($removed) {
                    $removedCount++
                    [void]$list.Items.Add(('DONE    - Removed or processed: ' + $display))
                } else {
                    [void]$list.Items.Add(('SKIPPED - Already removed / not present: ' + $display))
                }
                try { $list.TopIndex = [Math]::Max(0, $list.Items.Count - 1) } catch {}

                $donePct = 5 + [int][Math]::Round((([double]$count / [double][Math]::Max(1,$total)) * 55), 0)
                if ($donePct -gt 95) { $donePct = 95 }
                try { $bar.Value = $donePct; $pctLbl.Text = "$donePct%" } catch {}
                [System.Windows.Forms.Application]::DoEvents()
            }

            if ($DeepClean) {
                try {
                    $cleanupSummary = Invoke-TaC9BatchAdvancedCleanup -Identities @($batchIdentities) -Owner $pf -StatusLabel $status -TaskLabel $taskDetail -ListBox $list -ProgressBar $bar -PercentLabel $pctLbl
                } catch {
                    Write-TaC9Log "Batch advanced cleanup failed: $($_.Exception.Message)"
                    [void]$list.Items.Add(('WARN    - Advanced leftover scan failed: ' + $_.Exception.Message))
                    $cleanupSummary.Failed++
                }
            }

            try { $bar.Value = 96; $pctLbl.Text = '96%' } catch {}
            $status.Text = 'Refreshing installed app status...'
            try { $taskDetail.Text = "Refreshing app status`r`nUpdating grid" } catch {}
            [void]$list.Items.Add('REFRESH - Refreshing installed app status...')
            try { $list.TopIndex = [Math]::Max(0, $list.Items.Count - 1) } catch {}
            [System.Windows.Forms.Application]::DoEvents()
            Refresh-TaC9PackageCache
            Fill-TaC9Grid
            Refresh-Categories

            try { $bar.Value = 100; $pctLbl.Text = '100%' } catch {}
            $status.Text = "Done. Processed $total app(s). App removals/processes: $removedCount. Leftovers removed: $($cleanupSummary.Removed). Refused: $($cleanupSummary.Refused). Failed: $($cleanupSummary.Failed). Log: $script:LogFile"
            try { $taskDetail.Text = "Complete`r`nRestart recommended" } catch {}
            Invoke-TaC9StartMenuSearchRefresh -Reason 'Debloat pass finished'
            [void]$list.Items.Add('DONE    - Debloat pass finished. Start Menu/Search cache refreshed. Restart PC after removing major apps/components.')
            try { $list.TopIndex = [Math]::Max(0, $list.Items.Count - 1) } catch {}
            $script:TaC9DebloatProgressFinished = $true
            $close.Text = 'CLOSE'
            $close.Enabled = $true
            $openLog.Enabled = $true
            [System.Windows.Forms.MessageBox]::Show(
                $pf,
                "Uninstall and safe-review pass finished.`n`nApps processed: $total`nApp removals/processes: $removedCount`nSafe leftover candidates found: $($cleanupSummary.Found)`nLeftovers selected: $($cleanupSummary.Selected)`nLeftovers removed: $($cleanupSummary.Removed)`nPolicy refusals: $($cleanupSummary.Refused)`nCleanup failures: $($cleanupSummary.Failed)`n`nLog saved to:`n$script:LogFile`n`nOnly high-confidence app-owned files, folders, and shortcuts were eligible. Registry data, services, scheduled tasks, ambiguous/shared findings, Windows components, drivers, and installer data were excluded.`n`nRestart PC after removing major apps/components.",
                'TaC-_-9s Debloat Tool',
                [System.Windows.Forms.MessageBoxButtons]::OK,
                [System.Windows.Forms.MessageBoxIcon]::Information
            ) | Out-Null
        } catch {
            $status.Text = 'Stopped or failed. Check Logs folder: ' + $_.Exception.Message
            Write-TaC9Log ('Progress window fatal error: ' + $_.Exception.Message)
            [void]$list.Items.Add(('ERROR   - ' + $_.Exception.Message))
            try { $list.TopIndex = [Math]::Max(0, $list.Items.Count - 1) } catch {}
            $close.Text = 'CLOSE'
            $close.Enabled = $true
            $openLog.Enabled = $true
        } finally {
            $script:TaC9ActiveProgressStatus = $null
            $script:TaC9DebloatProgressRunning = $false
        }
    })

    $pf.Add_FormClosing({
        if ($script:TaC9DebloatProgressRunning -and -not $script:TaC9DebloatProgressFinished) {
            [System.Windows.Forms.MessageBox]::Show(
                $pf,
                "TaC9 is still uninstalling apps or scanning leftovers.`n`nLeave this window open until the pass finishes. Closing the window would not safely cancel an app uninstaller that is already running.",
                'TaC9 Cleanup Still Running',
                [System.Windows.Forms.MessageBoxButtons]::OK,
                [System.Windows.Forms.MessageBoxIcon]::Information
            ) | Out-Null
            $_.Cancel = $true
        }
    })

    [void]$pf.ShowDialog($form)
}

function Invoke-TaC9UninstallSelected {
    try { $grid.EndEdit() } catch {}

    if ($script:CurrentCategory -eq 'Gaming Debloat') {
        $xboxAnswer = [System.Windows.Forms.MessageBox]::Show(
            "Before uninstalling:`n`nDo you play games through the Xbox app/Game Pass, use Xbox Game Bar/captures, or use a GameSir controller?`n`nYES = keep Xbox, Game Bar, Gaming Services, and related Xbox packages protected.`nNO = add Xbox app, Game Bar, Gaming Services, and related Xbox packages to the uninstall list.`nCANCEL = stop and go back.",
            'Xbox / GameSir compatibility check',
            [System.Windows.Forms.MessageBoxButtons]::YesNoCancel,
            [System.Windows.Forms.MessageBoxIcon]::Question
        )
        if ($xboxAnswer -eq [System.Windows.Forms.DialogResult]::Cancel) {
            $status.Text = 'Uninstall canceled at Xbox/GameSir compatibility check.'
            Write-TaC9Log 'Uninstall canceled at Xbox/GameSir compatibility check.'
            return
        }
        Set-TaC9XboxRowsForAnswer -Answer $xboxAnswer
    }

    $selected = @()
    foreach ($row in $grid.Rows) {
        try { if ([bool]$row.Cells['Remove'].Value -eq $true) { $selected += $row } } catch {}
    }
    if ($selected.Count -eq 0) {
        [System.Windows.Forms.MessageBox]::Show('No apps selected.', 'TaC-_-9s Debloat Tool', 'OK', 'Information') | Out-Null
        return
    }

    $highRiskRows = @($selected | Where-Object { [string]$_.Cells['Risk'].Value -in @('Protected','Driver') })
    if ($highRiskRows.Count -gt 0) {
        $names = ($highRiskRows | ForEach-Object { [string]$_.Cells['App'].Value }) -join "`n- "
        $msg = "You selected protected/driver items:`n`n- $names`n`nThese can affect Store app compatibility or NVIDIA/Realtek control panels.`n`nContinue?"
        $ans = [System.Windows.Forms.MessageBox]::Show($msg, 'Extra compatibility warning', [System.Windows.Forms.MessageBoxButtons]::YesNo, [System.Windows.Forms.MessageBoxIcon]::Warning)
        if ($ans -ne [System.Windows.Forms.DialogResult]::Yes) { return }
    }

    $deepCleanCheck.Checked = $true
    $deepText = 'ALWAYS ON'
    $confirm = [System.Windows.Forms.MessageBox]::Show(
        "TaC9 will run the normal uninstaller for every selected app, then perform one deduplicated user-safe leftover scan.`n`nCategory: $script:CurrentCategory`nSelected count: $($selected.Count)`nSafe leftover review: $deepText`n`nThe review table can contain only high-confidence app-owned files, folders, and shortcuts. Registry data, services, scheduled tasks, ambiguous/shared matches, WindowsApps, WinSxS, AppRepository, drivers, shared runtimes, and installer/component areas are excluded from cleanup.`n`nContinue?",
        'Confirm uninstall',
        [System.Windows.Forms.MessageBoxButtons]::YesNo,
        [System.Windows.Forms.MessageBoxIcon]::Question
    )
    if ($confirm -ne [System.Windows.Forms.DialogResult]::Yes) { return }

    foreach ($b in @($btnRefreshHeader,$btnClearHeader,$btnUninstallHeader,$openLogsSmall)) { try { if ($b -ne $null) { $b.Enabled = $false } } catch {} }
    try {
        $status.Text = 'Opening TaC9 progress window...'
        $form.Refresh()
        Show-TaC9DebloatProgressWindow -SelectedRows @($selected) -DeepClean $true
    } finally {
        foreach ($b in @($btnRefreshHeader,$btnClearHeader,$btnUninstallHeader,$openLogsSmall)) { try { if ($b -ne $null) { $b.Enabled = $true } } catch {} }
        $status.Text = "Done or stopped. Log saved to: $script:LogFile"
    }
}

function Invoke-TaC9HeaderAction([string]$Mode) {
    switch ($Mode) {
        'Gaming' { Select-TaC9ByMode -Mode 'Gaming Debloat' }
        'Scan' {
            foreach ($b in @($btnRefreshHeader,$btnClearHeader,$btnUninstallHeader,$openLogsSmall)) { try { if ($b -ne $null) { $b.Enabled = $false } } catch {} }
            $status.Text = 'Scanning user-installed desktop apps for Other Apps category...'
            $form.Refresh()
            Refresh-TaC9PackageCache
            Invoke-TaC9FullAppScan
            Refresh-Categories
            Select-TaC9ByMode -Mode 'Other Apps'
            foreach ($b in @($btnRefreshHeader,$btnClearHeader,$btnUninstallHeader,$openLogsSmall)) { try { if ($b -ne $null) { $b.Enabled = $true } } catch {} }
        }
        'Clear' { Select-TaC9ByMode -Mode 'Clear Selected' }
        'Refresh' {
            foreach ($b in @($btnRefreshHeader,$btnClearHeader,$btnUninstallHeader,$openLogsSmall)) { try { if ($b -ne $null) { $b.Enabled = $false } } catch {} }
            try {
                $status.Text = 'Refreshing package status and rescanning desktop apps...'
                $form.Refresh()
                Refresh-TaC9PackageCache
                Invoke-TaC9FullAppScan
                Refresh-Categories
                Select-TaC9ByMode -Mode $script:CurrentCategory
                $status.Text = "Refresh Apps complete. Current category: $script:CurrentCategory. Log: $script:LogFile"
            } finally {
                foreach ($b in @($btnRefreshHeader,$btnClearHeader,$btnUninstallHeader,$openLogsSmall)) { try { if ($b -ne $null) { $b.Enabled = $true } } catch {} }
            }
        }
        'Uninstall' { Invoke-TaC9UninstallSelected }
    }
}

$form.Add_FormClosed({
    Write-TaC9Log 'TaC-_-9s Debloat Tool closed.'
    try { if ($form.BackgroundImage) { $form.BackgroundImage.Dispose() } } catch {}
    try { if ($emblem.Image) { $emblem.Image.Dispose() } } catch {}
})

[void][System.Windows.Forms.Application]::EnableVisualStyles()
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

function Get-TaC9PremiumDebloatId {
    param($App)
    $source = Get-TaC9ObjValue $App 'Source' 'Appx'
    $identity = @(
        $source,
        (Get-TaC9ObjValue $App 'DisplayName'),
        (Get-TaC9ObjValue $App 'PackageFullName'),
        (Get-TaC9ObjValue $App 'RegistryKey'),
        ((Get-TaC9PatternArray $App.Patterns) -join ';')
    ) -join '|'
    if ($App.PSObject.Properties['CopilotUninstaller']) { $identity += '|verified-unified-copilot' }
    $bytes = [Text.Encoding]::UTF8.GetBytes($identity)
    $sha = [Security.Cryptography.SHA256]::Create()
    try { return ([BitConverter]::ToString($sha.ComputeHash($bytes))).Replace('-','').ToLowerInvariant() } finally { $sha.Dispose() }
}

function Get-TaC9PremiumDebloatCachePath {
    param([bool]$IncludeOther, [bool]$IncludeProtected)
    $cacheRoot = Join-Path $env:ProgramData 'TaC9\Cache'
    New-Item -ItemType Directory -Path $cacheRoot -Force | Out-Null
    $name = if ($IncludeOther -and $IncludeProtected) {
        'debloat-protected-v3.json'
    } elseif ($IncludeOther) {
        'debloat-other-v3.json'
    } else {
        'debloat-recommended-v3.json'
    }
    return (Join-Path $cacheRoot $name)
}

function Save-TaC9PremiumDebloatCache {
    param([bool]$IncludeOther, [bool]$IncludeProtected, [object[]]$Rows)
    try {
        $path = Get-TaC9PremiumDebloatCachePath -IncludeOther $IncludeOther -IncludeProtected $IncludeProtected
        $temporary = $path + '.' + [guid]::NewGuid().ToString('N') + '.tmp'
        @($Rows) | ConvertTo-Json -Depth 8 -Compress | Set-Content -LiteralPath $temporary -Encoding UTF8 -Force
        Move-Item -LiteralPath $temporary -Destination $path -Force
    } catch {
        Write-TaC9Log ('Premium Debloat cache warning: ' + $_.Exception.Message)
    }
}

function Clear-TaC9PremiumDebloatCache {
    try {
        $cacheRoot = Join-Path $env:ProgramData 'TaC9\Cache'
        Get-ChildItem -LiteralPath $cacheRoot -File -Filter 'debloat-*-v*.json' -ErrorAction SilentlyContinue |
            Remove-Item -Force -ErrorAction SilentlyContinue
    } catch {}
}

function Test-TaC9PremiumXboxApp {
    param($App)
    if ((Get-TaC9ObjValue $App 'Source' 'Appx') -ne 'Appx') { return $false }
    if ((Get-TaC9ObjValue $App 'Risk') -eq 'Xbox') { return $true }
    $name = Get-TaC9ObjValue $App 'DisplayName'
    foreach ($entry in $script:GamingAppList) {
        if ($entry.Risk -eq 'Xbox' -and $name -in $entry.Patterns) { return $true }
    }
    return $false
}

function Get-TaC9PremiumProtectedPackageRisk {
    param($Package)
    $name = [string]$Package.Name
    try { if ([bool]$Package.IsFramework) { return 'Framework' } } catch {}
    if ($name -match '(?i)(VCLibs|UI\.Xaml|NET\.Native|WindowsAppRuntime|Store\.Engagement)') { return 'Framework' }
    try { if ([bool]$Package.NonRemovable) { return 'System' } } catch {}
    if ($name -match '(?i)(immersivecontrolpanel|ShellExperienceHost|StartMenuExperienceHost|MicrosoftWindows\.Client\.(CBS|Core)|Windows\.Search|SecHealthUI)') { return 'System' }
    return 'Protected'
}

function Get-TaC9PremiumProtectedPackageCatalog {
    $rows = New-Object System.Collections.Generic.List[object]
    foreach ($group in @($script:InstalledPackages | Where-Object { Test-TaC9ProtectedAppxPackageName -Name ([string]$_.Name) } | Group-Object Name)) {
        $package = @($group.Group | Sort-Object @{Expression = { [version](($_.PackageFullName -split '_')[1]) }; Descending = $true}, PackageFullName | Select-Object -First 1)[0]
        if ($null -eq $package) { continue }
        $risk = Get-TaC9PremiumProtectedPackageRisk $package
        $locked = $risk -in @('Framework','System')
        $note = if ($locked) {
            'Windows marks this package as a system or shared-framework component, so Debloat cannot select it.'
        } else {
            'Removing this protected Windows app may break Store installs, account sign-in, Settings links, repair flows, or dependent apps.'
        }
        $rows.Add([pscustomobject]@{
            Source = 'Appx'
            DisplayName = [string]$package.Name
            Publisher = 'Microsoft Windows'
            Category = 'Protected Windows Apps'
            Risk = $risk
            Patterns = @([string]$package.Name)
            PackageFullName = [string]$package.PackageFullName
            RegistryKey = ''
            DefaultSelected = $false
            Notes = $note
            PremiumProtected = $true
        }) | Out-Null
    }
    return @($rows.ToArray())
}

function Remove-TaC9PremiumProtectedAppxPackage {
    param($App)
    $patterns = Get-TaC9PatternArray $App.Patterns
    $removedAnything = $false
    $packages = @(Get-TaC9PremiumRemovalPackages -App $App | Where-Object {
        Test-TaC9PackageMatch -Name ([string]$_.Name) -PackageFullName ([string]$_.PackageFullName) -Patterns $patterns
    })
    foreach ($package in $packages) {
        try {
            Remove-AppxPackage -Package $package.PackageFullName -AllUsers -ErrorAction Stop
            Write-TaC9Log "Premium warning-authorized package removed for all users: $($package.PackageFullName)"
            $removedAnything = $true
        } catch {
            try {
                Remove-AppxPackage -Package $package.PackageFullName -ErrorAction Stop
                Write-TaC9Log "Premium warning-authorized package removed for the current user: $($package.PackageFullName)"
                $removedAnything = $true
            } catch {
                Write-TaC9Log "Premium protected package removal failed: $($package.PackageFullName) | $($_.Exception.Message)"
            }
        }
    }
    $provisioned = @(Get-TaC9PremiumRemovalProvisionedPackages -App $App | Where-Object {
        Test-TaC9PackageMatch -Name ([string]$_.DisplayName) -PackageFullName ([string]$_.PackageName) -Patterns $patterns
    })
    foreach ($package in $provisioned) {
        try {
            Remove-AppxProvisionedPackage -Online -PackageName $package.PackageName -ErrorAction Stop | Out-Null
            Write-TaC9Log "Premium warning-authorized provisioned package removed: $($package.PackageName)"
            $removedAnything = $true
        } catch {
            Write-TaC9Log "Premium protected provisioned package removal failed: $($package.PackageName) | $($_.Exception.Message)"
        }
    }
    return $removedAnything
}

function Get-TaC9PremiumUnifiedCopilotState {
    # The RegLocator table in Microsoft's x64 and ARM64 Copilot Enterprise MSIs
    # reads this product-specific key. The updater ID is distinct from MSI product codes.
    foreach ($software in 'HKLM:\SOFTWARE\WOW6432Node','HKLM:\SOFTWARE') {
        $key = $software+'\Microsoft\EdgeUpdate\ClientState\{C50565E9-CCCF-44B4-BA15-5AC5C6569197}'
        $state = Get-TaC9PremiumDesktopRegistration $key
        if ($null -eq $state) { continue }
        $exe = (Get-TaC9ObjValue $state 'UninstallString').Trim('"')
        if ($exe -notmatch '^[A-Z]:\\[^"%!&|<>\r\n]+\.exe$') { continue }
        $exe = [IO.Path]::GetFullPath($exe)
        $machineLocation = @(@($env:ProgramFiles,${env:ProgramFiles(x86)}) | Where-Object {
            $_ -and $exe.StartsWith(($_.TrimEnd('\')+'\Microsoft\'),[StringComparison]::OrdinalIgnoreCase)
        })
        if (!$machineLocation.Count -or !(Test-Path -LiteralPath $exe -PathType Leaf -ErrorAction Stop)) { continue }
        $signature = Get-AuthenticodeSignature -LiteralPath $exe -ErrorAction Stop
        if ($signature.Status -ne 'Valid' -or $signature.SignerCertificate.Subject -notmatch '(?:^|,\s*)O=Microsoft Corporation(?:,|$)') { continue }
        [pscustomobject]@{ Registration=$state; Executable=$exe; Arguments=(Get-TaC9ObjValue $state 'UninstallArguments').Trim() }
    }
}

function Get-TaC9PremiumUnifiedCopilotApp {
    param([object[]]$DesktopApps)
    $states = @(Get-TaC9PremiumUnifiedCopilotState)
    if (!$states.Count) { return }
    if (!$PSBoundParameters.ContainsKey('DesktopApps')) { $DesktopApps = @(Get-TaC9Win32InstalledApps) }
    $matched = @{}
    foreach ($app in $DesktopApps) {
        if ($app.DisplayName -notin @('Copilot','Microsoft Copilot')) { continue }
        $key = Get-TaC9ObjValue $app 'RegistryKey'
        if ($key -notmatch '^(?:Microsoft\.PowerShell\.Core\\Registry::HKEY_LOCAL_MACHINE\\|HKLM:\\)SOFTWARE\\(?:WOW6432Node\\)?Microsoft\\Windows\\CurrentVersion\\Uninstall\\([^\\]+)$') { continue }
        $subkey = $Matches[1]
        $arp = Get-TaC9PremiumDesktopRegistration $key
        if (!$arp -or (Get-TaC9ObjValue $arp 'Publisher') -ne 'Microsoft Corporation' -or $arp.DisplayName -cne $app.DisplayName) { continue }
        $command = Get-TaC9ObjValue $arp 'UninstallString'
        $quiet = Get-TaC9ObjValue $arp 'QuietUninstallString'
        if ($command -cne (Get-TaC9ObjValue $app 'UninstallString') -or $quiet -cne (Get-TaC9ObjValue $app 'QuietUninstallString')) { continue }
        foreach ($state in $states) {
            $msi = $false
            if ((Get-TaC9ObjValue $arp 'WindowsInstaller') -eq '1' -and $subkey -match '^\{[0-9A-F]{8}(?:-[0-9A-F]{4}){3}-[0-9A-F]{12}\}$') {
                $marker = Get-TaC9ObjValue $state.Registration ('EnterpriseProduct'+$subkey.Trim('{}'))
                # The vendor writes the current MSI version against its actual product code.
                $msiCommand = '^\s*msiexec(?:\.exe)?\s+/[ix]\s*'+[regex]::Escape($subkey)+'(?:\s+/(?:qn|quiet|passive|norestart))*\s*$'
                $msi = ($marker -match '^\d+(?:\.\d+){1,3}$' -and $marker -eq (Get-TaC9ObjValue $arp 'DisplayVersion') -and
                    $command -match $msiCommand -and (!$quiet -or $quiet -match $msiCommand))
            }
            if (!$msi) {
                # An EXE registration must point to exactly the signed program AND
                # uninstall arguments declared by Copilot's own updater registration.
                $argsText = $state.Arguments
                if ($argsText -notmatch '^--[a-z0-9-]+(?:=[a-z0-9._-]+)?(?:\s+--[a-z0-9-]+(?:=[a-z0-9._-]+)?)*$' -or
                    ($argsText -split '\s+') -notcontains '--uninstall' -or $command -ne ('"'+$state.Executable+'" '+$argsText) -or
                    ($quiet -and $quiet -ne $command)) { continue }
            }
            $row = $app.PSObject.Copy()
            $row.Risk = 'Gaming'
            $row.DefaultSelected = $true
            $row.Category = 'Gaming Debloat'
            $row.Notes = 'Microsoft unified Copilot desktop app. TaC9 matched its Windows uninstall entry to the signed Copilot uninstaller.'
            $row | Add-Member -NotePropertyName CopilotUninstaller -NotePropertyValue $state.Executable -Force
            $matched[$key] = [pscustomobject]@{ Msi=$msi; Row=$row }
        }
    }
    # Enterprise MSI runs the vendor uninstaller as part of its own removal.
    $choices = @($matched.Values | Where-Object Msi)
    if (!$choices.Count) { $choices = @($matched.Values) }
    if ($choices.Count -eq 1) { $choices[0].Row }
}

function Get-TaC9PremiumDebloatCatalog {
    param(
        [bool]$IncludeOther,
        [bool]$IncludeProtectedCatalog = $true,
        [bool]$IncludeRecommended = $false,
        [switch]$ReadVerifiedPackages
    )
    if (-not $IncludeOther -or $IncludeRecommended -or $IncludeProtectedCatalog) {
        if ($ReadVerifiedPackages) {
            $packages = @(Get-TaC9PremiumInteractiveAppxRows)
            $script:InstalledPackages = @($packages | Where-Object Store -eq Installed | ForEach-Object { $_.Package })
            $script:ProvisionedPackages = @($packages | Where-Object Store -eq Provisioned | ForEach-Object { $_.Package })
            $script:TaC9PackageCacheReady = $true
        } else {
            Refresh-TaC9PackageCache
            $script:InstalledPackages = @($script:InstalledPackages | Where-Object { Test-TaC9PremiumPackagePublisher $_.Name $_.PackageFullName })
            $script:ProvisionedPackages = @($script:ProvisionedPackages | Where-Object { Test-TaC9PremiumPackagePublisher $_.DisplayName $_.PackageName })
        }
    }
    $apps = @()
    if (-not $IncludeOther -or $IncludeRecommended) { $apps = @($script:GamingAppList) }
    if ($IncludeProtectedCatalog) { $apps += @(Get-TaC9PremiumProtectedPackageCatalog) }
    $apps = @($apps | Sort-Object DisplayName -Unique)
    if (!$IncludeOther) { $apps += @(Get-TaC9PremiumUnifiedCopilotApp) }
    if ($IncludeOther) {
        # Display names are shared by different desktop editions and Store packages.
        # Each desktop action uses the uninstall command from its own registration.
        $registrations = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
        $desktopApps = @(Get-TaC9Win32InstalledApps)
        $copilot = Get-TaC9PremiumUnifiedCopilotApp -DesktopApps $desktopApps
        if ($null -ne $copilot) {
            [void]$registrations.Add($copilot.RegistryKey)
            if ($IncludeRecommended) { $apps += @($copilot) }
        }
        $apps += @(foreach ($desktop in $desktopApps) {
            $key = Get-TaC9ObjValue $desktop 'RegistryKey'
            if (-not [string]::IsNullOrWhiteSpace($key) -and $registrations.Add($key)) { $desktop }
        })
    }
    return @($apps | Sort-Object DisplayName, Source, RegistryKey)
}

function Write-TaC9RecommendedDebloatError {
    param([Management.Automation.ErrorRecord]$Failure)
    # The support log may be shared. Keep source coordinates and stable error identifiers,
    # without copying request content, package identities, user paths or the raw error text.
    try {
        $invocation=$Failure.InvocationInfo
        $command=if ($null -ne $invocation -and $null -ne $invocation.MyCommand) { [string]$invocation.MyCommand.Name } else { '' }
        $approved=@('Get-AppxProvisionedPackage','Get-AppxPackage','ConvertFrom-Json','Get-Content','Where-Object','Read-TaC9PremiumRequest',
            'Get-TaC9PremiumPersonalAppInventory','Invoke-TaC9PremiumPersonalDebloat','Get-TaC9PatternArray','Test-TaC9PackageMatch')
        if ($command -notin $approved) { $command='engine' }
        $kind=[string]$Failure.Exception.GetType().Name
        if ($kind -notmatch '^[A-Za-z][A-Za-z0-9]{0,63}Exception$') { $kind='Exception' }
        $id=([string]$Failure.FullyQualifiedErrorId -split ',',2)[0]
        if ($id -notin @('PropertyNotFoundStrict','VariableIsUndefined','CommandNotFoundException','ParameterBindingException','PathNotFound','UnauthorizedAccess','AccessDenied')) { $id='Other' }
        $reason=switch -Wildcard ([string]$Failure.Exception.Message) {
            'Confirm Recommended Debloat in Personal Settings before removing apps.' {'Consent missing';break}
            'The Recommended Debloat catalog did not load.' {'Default catalog unavailable';break}
            'Windows returned an invalid bundle parent identity.' {'Invalid bundle identity';break}
            'Recommended Debloat attempted * package removals. Windows could not verify the result.*' {'Post-removal inventory failed';break}
            'The premium request payload is invalid:*' {'Unreadable request';break}
            'Windows PowerShell *AppX*' {'Standard Windows PowerShell AppX inventory failed';break}
            default {
                if ($command -in @('Get-AppxPackage','Get-AppxProvisionedPackage')) { 'AppX inventory failed' }
                elseif ([string]$Failure.ScriptStackTrace -match '\bat Get-TaC9PremiumPersonalAppInventory,') { 'AppX inventory failed' }
                else { 'Engine exception' }
            }
        }
        $line=if ($null -ne $invocation) {[int]$invocation.ScriptLineNumber} else {0}
        $detail='Recommended Debloat | {0} | {1} | HRESULT 0x{2:X8} | {3} | {4} | command {5} | source line {6}' -f $reason,$kind,$Failure.Exception.HResult,$Failure.CategoryInfo.Category,$id,$command,$line
        Write-TaC9Log $detail
        $path=Join-Path (Get-TaC9PremiumSupportLogRoot) 'Debloat Activity.log'
        Add-Content -LiteralPath $path -Value ('{0} | {1}' -f (Get-Date).ToString('yyyy-MM-dd HH:mm:ss'),$detail) -Encoding UTF8 -Force -ErrorAction Stop
    } catch {}
}

function Get-TaC9PremiumNativeAppxPackages {
    # The AppX module can load successfully but fail to initialize its package manager in a compiled host.
    # Run only the read in stock x64 Windows PowerShell, under this process's existing Windows identity.
    $read={
        $ErrorActionPreference='Stop'
        Set-StrictMode -Version 2
        try {
            $rows=@(Get-AppxPackage -AllUsers -PackageTypeFilter Main,Bundle,Framework -ErrorAction Stop | ForEach-Object {
                if ($_.IsBundle -isnot [bool] -or $_.IsFramework -isnot [bool] -or $_.NonRemovable -isnot [bool]) { throw 'Incomplete AppX protection flags.' }
                [pscustomobject]@{Name=[string]$_.Name;PackageFullName=[string]$_.PackageFullName;IsBundle=$_.IsBundle;IsFramework=$_.IsFramework;NonRemovable=$_.NonRemovable}
            })
            [Console]::OutputEncoding=[Text.UTF8Encoding]::new($false)
            [Console]::Out.Write((ConvertTo-Json -InputObject ([pscustomobject]@{version=1;count=$rows.Count;packages=$rows}) -Depth 4 -Compress))
        } catch {
            [Console]::Error.Write(('HRESULT 0x{0:X8}' -f $_.Exception.HResult))
            exit 12
        }
    }
    $system=if ([Environment]::Is64BitOperatingSystem -and ![Environment]::Is64BitProcess) {'Sysnative'} else {'System32'}
    $start=[Diagnostics.ProcessStartInfo]::new()
    $start.FileName=Join-Path ([Environment]::GetFolderPath('Windows')) ($system+'\WindowsPowerShell\v1.0\powershell.exe')
    $start.Arguments='-NoLogo -NoProfile -NonInteractive -STA -EncodedCommand '+[Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($read.ToString()))
    $start.UseShellExecute=$false
    $start.CreateNoWindow=$true
    $start.RedirectStandardOutput=$true
    $start.RedirectStandardError=$true
    $start.StandardOutputEncoding=[Text.UTF8Encoding]::new($false)
    $process=[Diagnostics.Process]::Start($start)
    try {
        $stdout=$process.StandardOutput.ReadToEndAsync()
        $stderr=$process.StandardError.ReadToEndAsync()
        if (!$process.WaitForExit(120000)) { throw 'Windows PowerShell timed out reading installed AppX registrations.' }
        if (![Threading.Tasks.Task]::WaitAll([Threading.Tasks.Task[]]@($stdout,$stderr),5000)) {throw 'Windows PowerShell did not finish reporting installed AppX registrations.'}
        if ($process.ExitCode -ne 0) {
            $detail=if ($stderr.Result.Trim() -match '^HRESULT 0x[0-9A-Fa-f]{8}$') {' '+$stderr.Result.Trim()} else {''}
            throw ('Windows PowerShell could not read installed AppX registrations (exit '+$process.ExitCode+').'+$detail)
        }
        ConvertFrom-TaC9PremiumAppxInventory $stdout.Result
    } finally {
        try {
            if (!$process.HasExited) { $process.Kill(); [void]$process.WaitForExit(5000) }
        } finally { $process.Dispose() }
    }
}

function ConvertFrom-TaC9PremiumAppxInventory {
    param([string]$Json)
    if ([string]::IsNullOrWhiteSpace($Json)) { throw 'Windows PowerShell returned no AppX inventory.' }
    $receipt=ConvertFrom-Json -InputObject $Json -ErrorAction Stop
    if ($null -eq $receipt -or ($receipt.version -isnot [int] -and $receipt.version -isnot [long]) -or $receipt.version -ne 1 -or
        $receipt.packages -isnot [array] -or ($receipt.count -isnot [int] -and $receipt.count -isnot [long]) -or
        $receipt.count -ne $receipt.packages.Length) { throw 'Windows PowerShell returned an incomplete AppX inventory.' }
    foreach ($row in $receipt.packages) {
        if ([string]::IsNullOrWhiteSpace($row.Name) -or [string]::IsNullOrWhiteSpace($row.PackageFullName) -or
            !$row.PackageFullName.StartsWith($row.Name+'_',[StringComparison]::OrdinalIgnoreCase) -or
            $row.IsBundle -isnot [bool] -or $row.IsFramework -isnot [bool] -or $row.NonRemovable -isnot [bool]) {
            throw 'Windows PowerShell returned an incomplete AppX registration.'
        }
    }
    $receipt.packages
}

function Test-TaC9PremiumPackagePublisher {
    param([string]$Name, [string]$FullName)
    # The AI card authorizes these Microsoft families. A sideloaded package
    # can reuse a Store app's name under a different signing publisher.
    if ($Name -notin @('Microsoft.WidgetsPlatformRuntime','MicrosoftWindows.Client.WebExperience',
        'Microsoft.MicrosoftOfficeHub','Microsoft.365Copilot','Microsoft.Windows.Ai.Copilot.Provider',
        'Microsoft.Copilot','Microsoft.Windows.Copilot','Microsoft.Windows.Ai.Copilot')) { return $true }
    return ($FullName.StartsWith($Name+'_',[StringComparison]::OrdinalIgnoreCase) -and
        ($FullName -split '_')[-1] -in @('cw5n1h2txyewy','8wekyb3d8bbwe'))
}

function Get-TaC9PremiumRemovalPackages {
    param($App)
    $packages = if ($null -ne $App.PSObject.Properties['VerifiedInstalledPackages']) { $App.VerifiedInstalledPackages }
        else { Get-AppxPackage -AllUsers -ErrorAction SilentlyContinue }
    $packages | Where-Object { $_ -and (Test-TaC9PremiumPackagePublisher $_.Name $_.PackageFullName) }
}

function Get-TaC9PremiumRemovalProvisionedPackages {
    param($App)
    $packages = if ($null -ne $App.PSObject.Properties['VerifiedProvisionedPackages']) { $App.VerifiedProvisionedPackages }
        else { Get-AppxProvisionedPackage -Online -ErrorAction SilentlyContinue }
    $packages | Where-Object { $_ -and (Test-TaC9PremiumPackagePublisher $_.DisplayName $_.PackageName) }
}

function Get-TaC9PremiumDesktopRegistration {
    param([string]$Key)
    if ([string]::IsNullOrWhiteSpace($Key)) { throw 'The desktop uninstall registration is missing its registry key.' }
    try { Get-ItemProperty -LiteralPath $Key -ErrorAction Stop }
    catch [Management.Automation.ItemNotFoundException] { return $null }
}

function Get-TaC9PremiumPackageFamily {
    param([string]$FullName)
    if ($FullName -notmatch '^([A-Za-z0-9.-]+)_[^_]+_[^_]+_[^_]*_([A-Za-z0-9]+)$') {
        throw 'Windows returned an incomplete package identity.'
    }
    return ($Matches[1]+'_'+$Matches[2])
}

function Get-TaC9PremiumInteractiveAppxRows {
    # Read both stores before returning any rows. Verify families across version and architecture changes.
    $installed=@(Get-TaC9PremiumNativeAppxPackages)
    $provisioned=@(Get-AppxProvisionedPackage -Online -ErrorAction Stop)
    foreach ($package in $installed) {
        $full=[string]$package.PackageFullName
        if (!(Test-TaC9PremiumPackagePublisher $package.Name $full)) { continue }
        [pscustomobject]@{Name=$package.Name; FullName=$full; Family=(Get-TaC9PremiumPackageFamily $full); Store='Installed'; Package=$package}
    }
    foreach ($package in $provisioned) {
        $full=[string]$package.PackageName
        $name=[string]$package.DisplayName
        if ([string]::IsNullOrWhiteSpace($name) -or !$full.StartsWith($name+'_',[StringComparison]::OrdinalIgnoreCase)) {
            throw 'Windows returned an incomplete provisioned package registration.'
        }
        if (!(Test-TaC9PremiumPackagePublisher $name $full)) { continue }
        [pscustomobject]@{Name=$name; FullName=$full; Family=(Get-TaC9PremiumPackageFamily $full); Store='Provisioned'; Package=$package}
    }
}

function Invoke-TaC9PremiumInteractiveRemoval {
    param($App,[bool]$AllowXbox,[hashtable]$InventoryCache)
    $result=[pscustomobject]@{Status='Unverified'; Detail=''; Identity=$null}
    try {
        if ((Get-TaC9ObjValue $App 'Source' 'Appx') -eq 'Win32') {
            $key=Get-TaC9ObjValue $App 'RegistryKey'
            $copilotExe = Get-TaC9ObjValue $App 'CopilotUninstaller'
            $registration=Get-TaC9PremiumDesktopRegistration $key
            if ($null -eq $registration) {
                if ($copilotExe -and (Test-Path -LiteralPath $copilotExe -PathType Leaf -ErrorAction Stop)) {
                    $result.Detail='The uninstall entry disappeared while the registered Microsoft Copilot program is still on disk.'
                    return $result
                }
                $result.Status='Already absent'
                $result.Detail='The selected uninstall registration was already absent.'
                return $result
            }
            foreach ($field in @('DisplayName','UninstallString','QuietUninstallString')) {
                if ((Get-TaC9ObjValue $App $field) -cne (Get-TaC9ObjValue $registration $field)) {
                    $result.Detail='The selected uninstall registration changed. Refresh the app list.'
                    return $result
                }
            }
            if ($copilotExe) {
                $checked = Get-TaC9PremiumUnifiedCopilotApp -DesktopApps @($App)
                if (!$checked -or $checked.CopilotUninstaller -ne $copilotExe) {
                    $result.Detail='The Microsoft Copilot uninstall identity changed. Refresh the app list.'
                    return $result
                }
            }
            $identity=Get-TaC9BatchAppIdentity -App $App
            $exitCode=$null
            $InventoryCache.Clear()
            $started=Remove-TaC9Win32App -App $App -DeepClean $false -ExitCode ([ref]$exitCode)
            if ($exitCode -eq 1602) {
                $result.Status='Canceled'; $result.Detail='The uninstaller reported cancellation (1602).'
            } elseif ($exitCode -in @(1641,3010)) {
                $result.Status='Restart required'; $result.Detail="The uninstaller returned $exitCode. Restart Windows and refresh the app list."
            } elseif ($null -eq $exitCode -or !$started -or $exitCode -ne 0) {
                $result.Status='Failed'
                $result.Detail=if ($null -eq $exitCode) {'The uninstaller did not return an exit code.'} else {"The uninstaller returned exit code $exitCode."}
            } elseif ($null -ne (Get-TaC9PremiumDesktopRegistration $key)) {
                $result.Status='Still installed'; $result.Detail='The exact desktop uninstall registration is still present.'
            } elseif ($copilotExe -and (Test-Path -LiteralPath $copilotExe -PathType Leaf -ErrorAction Stop)) {
                $result.Detail='The Windows uninstall registration disappeared, but the registered Copilot uninstaller is still on disk. Refresh after Windows finishes.'
            } else {
                $result.Status='Removed'; $result.Detail='Verified that the selected uninstall registration disappeared.'; $result.Identity=$identity
            }
            return $result
        }

        if (!$InventoryCache.ContainsKey('Rows')) { $InventoryCache.Rows=@(Get-TaC9PremiumInteractiveAppxRows) }
        $patterns=Get-TaC9PatternArray $App.Patterns
        $full=Get-TaC9ObjValue $App 'PackageFullName'
        $selectedFamily=if ($full) { Get-TaC9PremiumPackageFamily $full }
        $before=@($InventoryCache.Rows | Where-Object {
            (!$selectedFamily -or $_.Family -eq $selectedFamily) -and
                (Test-TaC9PackageMatch -Name $_.Name -PackageFullName $_.FullName -Patterns $patterns)
        })
        if (!$before.Count) {
            $result.Status='Already absent'; $result.Detail='Both Windows package inventories were checked before removal.'
            return $result
        }
        $protected=(Get-TaC9ObjValue $App 'Risk') -eq 'Protected'
        foreach ($row in $before) {
            $packageApp=[pscustomobject]@{DisplayName=$row.Name; Patterns=@($row.Name); Risk=''; Category=''; Source='Appx'}
            if (($row.Store -eq 'Installed' -and ($row.Package.NonRemovable -or $row.Package.IsFramework)) -or
                (!$protected -and (Test-TaC9ProtectedAppxPackageName -Name $row.Name)) -or
                (!$AllowXbox -and (Test-TaC9PremiumXboxApp $packageApp))) {
                $result.Status='Skipped'; $result.Detail='The selected package matches a protected or unapproved component.'
                return $result
            }
        }
        $target=$App.PSObject.Copy()
        $target | Add-Member -NotePropertyName Patterns -NotePropertyValue @($before.Name | Sort-Object -Unique) -Force
        $installed=@($before | Where-Object Store -eq Installed | ForEach-Object { $_.Package } | Sort-Object IsBundle -Descending)
        $provisioned=@($before | Where-Object Store -eq Provisioned | ForEach-Object { $_.Package })
        $target | Add-Member -NotePropertyName VerifiedInstalledPackages -NotePropertyValue $installed -Force
        $target | Add-Member -NotePropertyName VerifiedProvisionedPackages -NotePropertyValue $provisioned -Force
        $identity=Get-TaC9BatchAppIdentity -App $target
        $InventoryCache.Clear()
        $didRemove=if ($protected) { Remove-TaC9PremiumProtectedAppxPackage -App $target } else { Remove-TaC9AppxPackage -App $target -DeepClean $false }
        $InventoryCache.Rows=@(Get-TaC9PremiumInteractiveAppxRows)
        $families=@($before.Family | Sort-Object -Unique)
        $remaining=@($InventoryCache.Rows | Where-Object { $_.Family -in $families })
        if ($remaining.Count) {
            $stores=@($remaining | ForEach-Object { $_.Store.ToLowerInvariant() } | Sort-Object -Unique) -join ' and '
            $result.Status=if ($didRemove) { 'Incomplete' } else { 'Still installed' }
            $result.Detail="Windows still lists matching registrations in the $stores inventory."
            Write-TaC9Log ('Premium uninstall failed to remove an app that was present at live recheck: '+$App.DisplayName)
        } elseif ($didRemove) {
            $result.Status='Removed'; $result.Detail='Verified removal from installed and provisioned inventories.'; $result.Identity=$identity
        } else {
            $result.Detail='The registrations disappeared, but the remover did not report a successful operation.'
        }
    } catch {
        $result.Detail='Windows could not verify the uninstall. '+$_.Exception.Message
        Write-TaC9Log ('Premium uninstall verification failed: '+$_.Exception.Message)
    }
    return $result
}

function Get-TaC9PremiumPersonalAppInventory {
    param([hashtable]$BundleParents,[hashtable]$InstalledRows)
    # Require both sources to succeed. An inaccessible package store is not an empty store.
    $packages=@{}
    foreach ($package in @(Get-AppxProvisionedPackage -Online -ErrorAction Stop)) {
        if (!(Test-TaC9PremiumPackagePublisher $package.DisplayName $package.PackageName)) { continue }
        $packages[[string]$package.DisplayName]=$true
    }
    foreach ($package in @(Get-TaC9PremiumNativeAppxPackages)) {
        $name=[string]$package.Name
        if (!(Test-TaC9PremiumPackagePublisher $name $package.PackageFullName)) { continue }
        if ($null -ne $InstalledRows) {
            if (!$InstalledRows.ContainsKey($name)) { $InstalledRows[$name]=[Collections.Generic.List[object]]::new() }
            $InstalledRows[$name].Add($package)
        }
        if ($package.NonRemovable -or $package.IsFramework) { $packages[$name]=$false }
        elseif (-not $packages.ContainsKey($name)) { $packages[$name]=$true }
        if ($null -ne $BundleParents -and $package.IsBundle -and -not $package.NonRemovable -and -not $package.IsFramework) {
            $identity=[string]$package.PackageFullName
            if ([string]::IsNullOrWhiteSpace($identity) -or !$identity.StartsWith($name+'_',[StringComparison]::OrdinalIgnoreCase)) { throw 'Windows returned an invalid bundle parent identity.' }
            if (!$BundleParents.ContainsKey($name)) { $BundleParents[$name]=[Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase) }
            $null=$BundleParents[$name].Add($identity)
        }
    }
    return $packages
}

function Test-TaC9PremiumDebloatInterrupted {
    param([System.Exception]$Exception)
    # A stopped job must never become a retry under another user or a completed
    # inventory. Start-Job serializes provider exceptions across runspaces.
    $provider=$Exception
    while ($provider) {
        if ($provider -is [OperationCanceledException] -or $provider -is [TimeoutException] -or
            $provider -is [Management.Automation.PipelineStoppedException] -or
            $provider.PSObject.TypeNames -match '\.(OperationCanceledException|TaskCanceledException|TimeoutException|PipelineStoppedException)$') { return $true }
        # Windows operation aborted, canceled, timed out, installer user exit, and
        # AppX deployment canceled. Some providers expose only the HRESULT in text.
        if (($provider.PSObject.Properties['NativeErrorCode'] -and $provider.NativeErrorCode -in @(995,1223,1460,1602,15608)) -or
            ($provider.PSObject.Properties['HResult'] -and $provider.HResult -in @(0x800703E3,0x800704C7,0x800705B4,0x80070642,0x80073CF8)) -or
            ($provider.PSObject.Properties['Message'] -and $provider.Message -match '\b0x8007(?:03E3|04C7|05B4|0642|3CF8)\b')) { return $true }
        if ($provider -is [Management.Automation.RemoteException] -and $provider.SerializedRemoteException) {
            $provider=$provider.SerializedRemoteException
        } elseif ($provider.PSObject.Properties['InnerException']) {
            $provider=$provider.InnerException
        } else { break }
    }
    return $false
}

function Invoke-TaC9PremiumPersonalDebloat {
    param([bool]$XboxCompatible=$false)
    $defaults=@($script:GamingAppList | Where-Object {
        $_.DefaultSelected -is [bool] -and $_.DefaultSelected -and (Get-TaC9ObjValue $_ 'Source' 'Appx') -eq 'Appx' -and
        (Get-TaC9ObjValue $_ 'Risk') -notin @('Driver','Protected','Framework','System','Xbox') -and -not (Test-TaC9PremiumXboxApp $_)
    })
    if ($defaults.Count -eq 0) { throw 'The Recommended Debloat catalog did not load.' }
    $parents=@{}; $rows=@{}
    $installed=Get-TaC9PremiumPersonalAppInventory -BundleParents $parents -InstalledRows $rows
    $selected=@{}
    foreach ($app in $defaults) {
        $patterns=Get-TaC9PatternArray $app.Patterns
        foreach ($name in $installed.Keys) {
            if (-not $installed[$name] -or $name -notmatch '^[A-Za-z0-9][A-Za-z0-9.-]{2,49}$' -or $selected.ContainsKey($name)) { continue }
            # Match the resolved package, even if a broader Recommended catalog rule picked it up.
            if ($XboxCompatible -and ($name -match '^Microsoft\.(Xbox|GamingServices|GameInput|GameBar)' -or $name -in @(
                'Microsoft.GamingApp','Microsoft.SmartGlass','Microsoft.MicrosoftSolitaireCollection',
                'MicrosoftCorporationII.MicrosoftFamily','Microsoft.WindowsStore','Microsoft.StorePurchaseApp',
                'Microsoft.AAD.BrokerPlugin','Microsoft.AccountsControl','Microsoft.Services.Store.Engagement'
            ))) { continue }
            if (-not (Test-TaC9PackageMatch -Name $name -PackageFullName $name -Patterns $patterns) -or (Test-TaC9ProtectedAppxPackageName $name)) { continue }
            # Carry this exact installed identity into both removal and verification.
            $target=[pscustomobject]@{ Source='Appx'; DisplayName=$app.DisplayName; Risk=$app.Risk; Category=$app.Category; Patterns=@($name); VerifiedInstalledPackages=@() }
            if ($rows.ContainsKey($name)) { $target.VerifiedInstalledPackages=$rows[$name].ToArray() }
            if (-not (Test-TaC9PremiumXboxApp $target)) { $selected[$name]=$target }
        }
    }
    $removed=@(); $absent=@(); $failed=@()
    $names=@($selected.Keys | Sort-Object)
    $reported=@{}
    foreach ($name in $names) {
        $app=$selected[$name]
        Write-TaC9PremiumChildProgress ([int](10+70*$reported.Count/$names.Count)) 'Recommended Debloat' ('Removing ' + $app.DisplayName)
        $reported[$name]=$false
        # The all-users API needs the parent bundle, not an architecture-specific
        # main package. The existing remover handles residual and provisioned
        # registrations. The fresh inventory below verifies both inventories.
        foreach ($parent in $parents[$name]) {
            try {
                Invoke-TaC9JobWithUiHeartbeat -ScriptBlock { param($FullName) Remove-AppxPackage -Package $FullName -AllUsers -ErrorAction Stop } -ArgumentList @($parent) -WorkingText ('Removing app bundle: '+$app.DisplayName) | Out-Null
                $reported[$name]=$true
            } catch {
                if (Test-TaC9PremiumDebloatInterrupted $_.Exception) { throw }
                Write-TaC9Log ('Recommended Debloat could not remove bundle ' + $parent + ': ' + $_.Exception.Message)
            }
        }
        if ($parents.ContainsKey($name)) {
            # Removing a bundle also removes its child registrations. Only pass actual remaining main packages to the remover.
            $remaining=@(Get-TaC9PremiumNativeAppxPackages | Where-Object { $_.Name -eq $name -and (Test-TaC9PremiumPackagePublisher $_.Name $_.PackageFullName) })
            if (@($remaining | Where-Object { $_.NonRemovable -or $_.IsFramework }).Count) { continue }
            $app.VerifiedInstalledPackages=@($remaining | Where-Object { !$_.IsBundle })
        }
        try { $reported[$name]=[bool](Remove-TaC9AppxPackage -App $app -DeepClean $false) -or $reported[$name] }
        catch {
            if (Test-TaC9PremiumDebloatInterrupted $_.Exception) { throw }
            Write-TaC9Log ('Recommended Debloat could not remove ' + $name + ': ' + $_.Exception.Message)
        }
    }
    if ($names.Count -gt 0) {
        Clear-TaC9PremiumDebloatCache
        try { $after=Get-TaC9PremiumPersonalAppInventory }
        catch { throw ('Recommended Debloat attempted ' + $names.Count + ' package removals. Windows could not verify the result. ' + $_.Exception.Message) }
        foreach ($name in $names) {
            if ($after.ContainsKey($name)) { $failed+=$name }
            elseif ($reported[$name]) { $removed+=$name }
            else { $absent+=$name }
        }
    }
    $copilot = Get-TaC9PremiumUnifiedCopilotApp
    $desktopNote = ''
    $completed = $true
    if ($null -ne $copilot) {
        $label = 'Microsoft unified Copilot (desktop)'
        Write-TaC9PremiumChildProgress 84 'Recommended Debloat' ('Removing '+$label)
        $desktopResult = Invoke-TaC9PremiumInteractiveRemoval -App $copilot -AllowXbox $false -InventoryCache @{}
        switch ($desktopResult.Status) {
            'Removed' { $removed += $label }
            'Already absent' { $absent += $label }
            default {
                # Only a verified, finished removal attempt can be followed by Cleanup.
                # Cancellation, pending restarts and unknown installer state remain stops.
                $completed = $desktopResult.Status -eq 'Still installed'
                $failed += $label
                $desktopNote = ' '+$desktopResult.Status+': '+$desktopResult.Detail
            }
        }
        Clear-TaC9PremiumDebloatCache
    }
    $message=if (-not $names.Count -and $null -eq $copilot) { 'Recommended Debloat: no eligible apps were installed.' }
        else { ('Recommended Debloat: {0} removed, {1} already absent, {2} still present or unverified.' -f $removed.Count,$absent.Count,$failed.Count)+$desktopNote }
    if ($failed.Count) { $message+=' Check: '+(($failed | Select-Object -First 4) -join ', ')+'.' }
    return [pscustomobject]@{ success=($failed.Count -eq 0); completed=$completed; xboxCompatible=$XboxCompatible; message=$message; removed=$removed.Count; removedNames=@($removed); alreadyAbsentNames=@($absent); failedNames=@($failed) }
}

function Initialize-TaC9CleanupFileAccess {
    if ('TaC9CleanupV1.FileAccess' -as [type]) { return }
    Add-Type -TypeDefinition @'
using System;
using System.IO;
using System.Text;
using System.ComponentModel;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using Microsoft.Win32.SafeHandles;
namespace TaC9CleanupV1 {
 public sealed class Entry { public string Identity; public string Path; public long Length; public long Created; public long Modified; public bool Directory; }
 public sealed class TempResult {
  public long DeletedFiles, DeletedDirectories, DeletedBytes, LockedFiles, AccessDeniedItems, ProtectedItems, LinkedItems, NonemptyDirectories, ChangedItems, FailedFiles;
  public List<string> Details = new List<string>();
  public void Note(string path,string reason) { if(Details.Count<10) Details.Add(path+" - "+reason); }
 }
 public static class FileAccess {
  // A validation refusal is a safe skip, distinct from a failed delete.
  sealed class ChangedItem : IOException { public ChangedItem(string message) : base(message) {} }
  [StructLayout(LayoutKind.Sequential)] struct Info { public uint Attributes; public System.Runtime.InteropServices.ComTypes.FILETIME Creation; public System.Runtime.InteropServices.ComTypes.FILETIME Access; public System.Runtime.InteropServices.ComTypes.FILETIME Write; public uint Volume; public uint SizeHigh; public uint SizeLow; public uint Links; public uint IndexHigh; public uint IndexLow; }
  [StructLayout(LayoutKind.Sequential)] struct Disposition { public int Delete; }
  [StructLayout(LayoutKind.Sequential)] struct DispositionEx { public uint Flags; }
  [DllImport("kernel32.dll", CharSet=CharSet.Unicode, SetLastError=true)] static extern SafeFileHandle CreateFile(string name,uint access,uint share,IntPtr security,uint creation,uint flags,IntPtr template);
  [DllImport("kernel32.dll", SetLastError=true)] static extern bool GetFileInformationByHandle(SafeFileHandle handle,out Info info);
  [DllImport("kernel32.dll", CharSet=CharSet.Unicode, SetLastError=true)] static extern uint GetFinalPathNameByHandle(SafeFileHandle handle,StringBuilder path,uint length,uint flags);
  [DllImport("kernel32.dll", CharSet=CharSet.Unicode, SetLastError=true)] static extern uint GetLongPathName(string path,StringBuilder expanded,uint length);
  [DllImport("kernel32.dll", SetLastError=true)] static extern bool SetFileInformationByHandle(SafeFileHandle handle,int kind,ref Disposition data,uint length);
  [DllImport("kernel32.dll", SetLastError=true)] static extern bool SetFileInformationByHandle(SafeFileHandle handle,int kind,ref DispositionEx data,uint length);
  static long Time(System.Runtime.InteropServices.ComTypes.FILETIME t) { return ((long)(uint)t.dwHighDateTime << 32) | (uint)t.dwLowDateTime; }
  static Entry Read(SafeFileHandle handle,string path,bool canonical=false) {
   Info info; if (!GetFileInformationByHandle(handle,out info)) throw new Win32Exception(Marshal.GetLastWin32Error());
   if ((info.Attributes & 0x400)!=0) throw new ChangedItem("Reparse points are excluded.");
   var final=new StringBuilder(512); uint n=GetFinalPathNameByHandle(handle,final,(uint)final.Capacity,0);
   if(n>=final.Capacity && n<=32768) { final.EnsureCapacity((int)n+1); n=GetFinalPathNameByHandle(handle,final,(uint)final.Capacity,0); }
   if(n==0 || n>=final.Capacity) throw new ChangedItem("The opened file path could not be verified.");
   string actual=final.ToString(); if(actual.StartsWith(@"\\?\")) actual=actual.Substring(4);
   string expected=(canonical?path:Path.GetFullPath(path)).TrimEnd('\\');
   if(!String.Equals(expected,actual,StringComparison.OrdinalIgnoreCase) && expected.IndexOf('~')>=0) {
    // Expand an 8.3 spelling such as ADMINI~1. This changes short names only;
    // a redirected parent still fails the exact final-name check below.
    var longName=new StringBuilder(32768);
    uint chars=GetLongPathName(@"\\?\"+expected,longName,(uint)longName.Capacity);
    if(chars!=0 && chars<longName.Capacity && longName.ToString().StartsWith(@"\\?\")) expected=longName.ToString(4,(int)chars-4);
   }
   if(!String.Equals(expected,actual,StringComparison.OrdinalIgnoreCase)) throw new ChangedItem("The file moved or its parent redirected.");
   return new Entry { Path=actual,Identity=info.Volume.ToString("X8")+":"+info.IndexHigh.ToString("X8")+info.IndexLow.ToString("X8"),Length=((long)info.SizeHigh<<32)|info.SizeLow,Created=Time(info.Creation),Modified=Time(info.Write),Directory=(info.Attributes&0x10)!=0 };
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
    if(now.Directory || now.Identity!=identity || now.Created!=created || now.Modified!=modified || now.Length!=length) throw new ChangedItem("The completed setup file changed since scanning.");
    using(var stream=new FileStream(h,System.IO.FileAccess.Read))
    using(var sha=System.Security.Cryptography.SHA256.Create()) {
     string hash=BitConverter.ToString(sha.ComputeHash(stream)).Replace("-","");
     if(!String.Equals(hash,expectedHash,StringComparison.OrdinalIgnoreCase)) throw new ChangedItem("The completed setup checksum changed.");
     MarkForDeletion(h);
    }
   }
  }
  public static void Delete(string path,string identity,long created,long modified,long length,bool directory) {
   using(var h=Open(path,true)) {
    var now=Read(h,path);
    if(now.Identity!=identity || now.Created!=created || now.Directory!=directory || (!directory && (now.Modified!=modified || now.Length!=length))) throw new ChangedItem("The item changed since the scan; scan again.");
    // Both disposition forms refuse nonempty directories; never recursive.
    MarkForDeletion(h);
   }
  }

  [StructLayout(LayoutKind.Sequential,CharSet=CharSet.Unicode)]
  struct FindData {
   public uint Attributes;
   public System.Runtime.InteropServices.ComTypes.FILETIME Creation,Access,Write;
   public uint SizeHigh,SizeLow,Reserved0,Reserved1;
   [MarshalAs(UnmanagedType.ByValTStr,SizeConst=260)] public string Name;
   [MarshalAs(UnmanagedType.ByValTStr,SizeConst=14)] public string Alternate;
  }
  [DllImport("kernel32.dll",CharSet=CharSet.Unicode,SetLastError=true)] static extern IntPtr FindFirstFile(string path,out FindData data);
  [DllImport("kernel32.dll",CharSet=CharSet.Unicode,SetLastError=true)] static extern bool FindNextFile(IntPtr find,out FindData data);
  [DllImport("kernel32.dll")] static extern bool FindClose(IntPtr find);
  static IEnumerable<FindData> TempChildren(string folder) {
   FindData data;
   var find=FindFirstFile(@"\\?\"+folder+@"\*",out data);
   if(find==new IntPtr(-1)) {
    int error=Marshal.GetLastWin32Error();
    if(error==2) yield break;
    throw new Win32Exception(error);
   }
   try {
    do { if(data.Name!="." && data.Name!="..") yield return data; } while(FindNextFile(find,out data));
    int error=Marshal.GetLastWin32Error();
    if(error!=18) throw new Win32Exception(error);
   } finally { FindClose(find); }
  }
  static SafeFileHandle TempOpen(string path,uint access,uint share) {
   var h=CreateFile(@"\\?\"+path,access,share,IntPtr.Zero,3,0x02200000,IntPtr.Zero);
   if(h.IsInvalid) { int error=Marshal.GetLastWin32Error(); h.Dispose(); throw new Win32Exception(error); }
   return h;
  }
  static Entry TempRead(SafeFileHandle h,string path) {
   // path is already a verified absolute root plus leaf names from FindNextFile.
   // Avoid .NET Framework's MAX_PATH normalization for these native paths.
   return Read(h,path,true);
  }
  public static string IssueKind(Exception exception) {
   var cause=exception.GetBaseException();
   if(cause is ChangedItem) return "ChangedItems";
   if(cause is UnauthorizedAccessException || cause is System.Security.SecurityException) return "AccessDeniedItems";
   var native=cause as Win32Exception;
   int code=native!=null ? native.NativeErrorCode : ((cause.HResult >> 16) & 0xffff)==0x8007 ? cause.HResult & 0xffff : 0;
   switch(code) {
    case 2: case 3: case 303: return "Gone";
    case 32: case 33: case 1224: return "LockedFiles";
    case 5: case 19: case 65: case 1314: return "AccessDeniedItems";
    case 145: return "NonemptyDirectories";
    default: return "FailedFiles";
   }
  }
  static void TempFailure(TempResult result,string path,Exception exception) {
   switch(IssueKind(exception)) {
    case "Gone": return; // Already gone or pending deletion.
    case "LockedFiles": result.LockedFiles++; break;
    case "AccessDeniedItems": result.AccessDeniedItems++; break;
    case "NonemptyDirectories": result.NonemptyDirectories++; break;
    case "ChangedItems": result.ChangedItems++; break;
    default:
     // Preserve the first actionable error even with ten earlier skips.
     if(result.FailedFiles++==0 && result.Details.Count==10) result.Details.RemoveAt(9);
     result.Note(path,"Cleanup failed: "+exception.Message);
     return;
   }
   result.Note(path,exception.Message);
  }
  sealed class TempFolder : IDisposable {
   public string Path; public Entry Entry; public SafeFileHandle Pin; public IEnumerator<FindData> Children;
   public TempFolder(string path) {
    Path=path;
    // Hold each ancestor against rename during traversal. No DELETE right is
    // required to traverse a folder whose children can be removed.
    Pin=TempOpen(path,0x80,3);
    try {
     Entry=TempRead(Pin,path);
     if(!Entry.Directory) throw new ChangedItem("The expected temporary folder is no longer a directory.");
     Children=TempChildren(path).GetEnumerator();
    } catch { Pin.Dispose(); throw; }
   }
   public void Dispose() { try { Children.Dispose(); } finally { Pin.Dispose(); } }
  }
  // Operating-system sharing and ACLs decide whether an open file is deletable.
  // Verify and delete the same handle, without modifying ACLs, attributes or links.
  static void TempDelete(string path,Entry expectedFolder,TempResult result) {
   // Keep the name from being moved out of the verified tree between checks.
   using(var h=TempOpen(path,0x10080,3)) {
    Entry live=TempRead(h,path);
    if(expectedFolder==null ? live.Directory : !live.Directory || live.Identity!=expectedFolder.Identity || live.Created!=expectedFolder.Created)
     throw new ChangedItem("The temporary item was replaced during cleanup.");
    MarkForDeletion(h);
    if(live.Directory) result.DeletedDirectories++;
    else { result.DeletedFiles++; result.DeletedBytes+=live.Length; }
   }
  }
  static readonly System.Text.RegularExpressions.Regex tempWorkName=new System.Text.RegularExpressions.Regex(@"tac[-_ ]*9|protectedruntime|ps2exe",System.Text.RegularExpressions.RegexOptions.IgnoreCase);
  public static bool IsTempWorkName(string name) { return tempWorkName.IsMatch(name); }
  public static TempResult CleanTemp(string root,string identity,long created,string[] protectedPaths) {
   var result=new TempResult();
   var folders=new Stack<TempFolder>();
   try {
    var top=new TempFolder(root); folders.Push(top);
    if(top.Entry.Identity!=identity || top.Entry.Created!=created) throw new IOException("The Temp root changed since the preview. Scan again.");
    while(folders.Count!=0) {
     var folder=folders.Peek();
     bool next=false;
     try { next=folder.Children.MoveNext(); } catch(Exception error) { TempFailure(result,folder.Path,error); }
     if(!next) {
      folders.Pop().Dispose();
      if(folders.Count!=0) {
       try { TempDelete(folder.Path,folder.Entry,result); } catch(Exception error) { TempFailure(result,folder.Path,error); }
      }
      continue;
     }
     FindData child=folder.Children.Current;
     string path=folder.Path+@"\"+child.Name;
     bool protect=IsTempWorkName(child.Name);
     foreach(string reserved in protectedPaths) {
      if(path.Equals(reserved,StringComparison.OrdinalIgnoreCase) || path.StartsWith(reserved+@"\",StringComparison.OrdinalIgnoreCase)) { protect=true; break; }
     }
     if(protect) { result.ProtectedItems++; result.Note(path,"Protected Suite or running-process files."); continue; }
     if((child.Attributes&0x400)!=0) { result.LinkedItems++; result.Note(path,"Reparse point retained."); continue; }
     try {
      if((child.Attributes&0x10)!=0) folders.Push(new TempFolder(path));
      else TempDelete(path,null,result);
     } catch(Exception error) { TempFailure(result,path,error); }
    }
   } finally { while(folders.Count!=0) folders.Pop().Dispose(); }
   return result;
  }
 }
}
'@ -ErrorAction Stop | Out-Null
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
function Get-TaC9RpsAiVisibility {
    param($Before)
    if (!$Before.Exists -or [string]::IsNullOrWhiteSpace($Before.Value)) { return 'hide:aicomponents' }
    if ($Before.Kind -ne 'String' -or $Before.Value -notmatch '^(hide|showonly):(.*)$') { throw 'Windows has an unrecognized Settings visibility policy.' }
    $mode=$Matches[1]; $pages=@($Matches[2] -split ';' | Where-Object { $_ -and $_ -ne 'aicomponents' })
    if ($mode -eq 'hide') { return ('hide:'+(($pages+@('aicomponents')) -join ';')) }
    if (!$pages.Count) { throw 'The existing policy only allows the AI page. Its restrictions were preserved.' }
    return ('showonly:'+($pages -join ';'))
}
# Premium post-uninstall review. The retained engine supplies discovery hints only.
function Get-TaC9PremiumLeftoverInventory {
    $roots = @('HKLM:\SOFTWARE', 'HKLM:\SOFTWARE\WOW6432Node', 'HKCU:\Software', 'HKCU:\Software\WOW6432Node')
    foreach ($hive in Get-ChildItem -LiteralPath 'Registry::HKEY_USERS' -ErrorAction Stop) {
        if ($hive.PSChildName -match '^S-1-(5-21|12-1)-[\d-]+$') {
            $roots += ($hive.PSPath + '\Software'), ($hive.PSPath + '\Software\WOW6432Node')
        }
    }
    foreach ($root in $roots) {
        $uninstall = $root + '\Microsoft\Windows\CurrentVersion\Uninstall'
        if (-not (Test-Path -LiteralPath $uninstall -ErrorAction Stop)) { continue }
        foreach ($key in Get-ChildItem -LiteralPath $uninstall -ErrorAction Stop) {
            $entry = Get-ItemProperty -LiteralPath $key.PSPath -ErrorAction Stop
            $install = Resolve-TaC9CleanupPath -Path (Get-TaC9ObjValue $entry 'InstallLocation')
            $locations = @(
                $install
                $icon = ((Get-TaC9ObjValue $entry 'DisplayIcon') -replace ',\s*-?\d+\s*$', '').Trim('"')
                Resolve-TaC9CleanupPath -Path $icon
                foreach ($property in 'QuietUninstallString','UninstallString') {
                    Get-TaC9CommandExecutable -CommandLine (Get-TaC9ObjValue $entry $property)
                }
            ) | Where-Object { $_ }
            [pscustomobject]@{ Name=(Get-TaC9ObjValue $entry 'DisplayName'); Key=$key.PSPath; Install=$install; Paths=@($locations) }
        }
    }
}

function Get-TaC9PremiumLeftoverRoots {
    $install = @($env:ProgramFiles, ${env:ProgramFiles(x86)}, (Join-Path $env:LOCALAPPDATA 'Programs'))
    $data = @($env:LOCALAPPDATA, $env:APPDATA, (Join-Path $env:USERPROFILE 'AppData\LocalLow'), $env:ProgramData)
    $shortcuts = @(
        foreach ($special in 'DesktopDirectory','CommonDesktopDirectory','Programs','CommonPrograms') {
            [Environment]::GetFolderPath([Environment+SpecialFolder]$special)
        }
        Join-Path $env:USERPROFILE 'OneDrive\Desktop'
    )
    [pscustomobject]@{ Install=$install; Data=$data; Shortcuts=$shortcuts }
}

function Test-TaC9PremiumProductPath {
    param([string]$Path, [string[]]$Roots, $Owner)
    $leaf = [IO.Path]::GetFileName($Path)
    if ($leaf -ine $Owner.Name) { return $false }
    $parent = [IO.Path]::GetDirectoryName($Path)
    foreach ($root in $Roots) {
        if ([string]::IsNullOrWhiteSpace($root)) { continue }
        if ($parent -ieq $root) { return $true }
        if ($parent -and [IO.Path]::GetDirectoryName($parent) -ieq $root -and
            [IO.Path]::GetFileName($parent) -in @($Owner.Publisher, $Owner.Vendor)) { return $true }
    }
    return $false
}

function Get-TaC9PremiumLeftoverOwner {
    param($Identity, $Roots)
    # Loose AppX name matches cannot establish ownership outside OS-managed package storage.
    if ($Identity.Source -ne 'Win32' -or -not $Identity.RegistryKey) { return }
    $name = ([string]$Identity.DisplayName).Trim()
    $publisher = ([string]$Identity.Publisher).Trim()
    $vendor = ($publisher -replace '(?i)(?:[,\s]+(?:incorporated|inc|llc|ltd|corporation|corp|company|co)\.?)+$', '').Trim()
    $install = Resolve-TaC9CleanupPath -Path (Get-TaC9ObjValue $Identity.App 'InstallLocation')
    if (-not $install -or -not $publisher -or -not $name -or $name.IndexOfAny([IO.Path]::GetInvalidFileNameChars()) -ge 0) { return }
    $common = 'app apps application applications bin cache client common components core data desktop documents editor files framework game games helper install installer launcher logs manager media microsoft package packages player plugins program programs runtime sdk service services settings shared software suite support system temp tool tools uninstall update updater utilities utility windows x64 x86 pro lite beta'
    $vendorWords = @($publisher -split '[^\p{L}\p{N}]+')
    $distinct = @($name -split '[^\p{L}\p{N}]+' | Where-Object {
        $_.Length -ge 2 -and $_ -match '\p{L}' -and $_ -notin ($common -split ' ') -and $_ -notin $vendorWords
    })
    if ($distinct.Count -eq 0 -or $name -in @($vendor,$publisher) -or (Test-TaC9ProtectedCleanupPath $install)) { return }
    $owner = [pscustomobject]@{ Name=$name; Publisher=$publisher; Vendor=$vendor; Install=$install; Key=[string]$Identity.RegistryKey }
    if (Test-TaC9PremiumProductPath -Path $install -Roots $Roots.Install -Owner $owner) { return $owner }
}

function Get-TaC9PremiumShortcutTarget {
    param([string]$Path)
    $shell = New-Object -ComObject WScript.Shell -ErrorAction Stop
    $shortcut = $null
    try {
        $shortcut = $shell.CreateShortcut($Path)
        return (Resolve-TaC9CleanupPath -Path $shortcut.TargetPath)
    } finally {
        if ($null -ne $shortcut) { [void][Runtime.InteropServices.Marshal]::FinalReleaseComObject($shortcut) }
        [void][Runtime.InteropServices.Marshal]::FinalReleaseComObject($shell)
    }
}

function Test-TaC9PremiumLeftoverOwnership {
    param($Candidate, $Owner, $Roots, [object[]]$Inventory)
    if (-not (Test-TaC9UserSafeCleanupCandidate $Candidate) -or $Owner.Name -notin @($Candidate.AppNames)) { return $false }
    $target = Resolve-TaC9CleanupPath -Path $Candidate.Target
    if (-not $target -or $target -ine $Candidate.Target) { return $false }
    $dataFolder = $false
    switch ($Candidate.Kind) {
        'Folder' {
            $dataFolder = Test-TaC9PremiumProductPath -Path $target -Roots $Roots.Data -Owner $Owner
            if ($target -ine $Owner.Install -and -not $dataFolder) { return $false }
        }
        'File' {
            if ([IO.Path]::GetDirectoryName($target) -ine $Owner.Install) { return $false }
        }
        'Shortcut' {
            if ([IO.Path]::GetExtension($target) -ine '.lnk') { return $false }
            if (-not @($Roots.Shortcuts | Where-Object { $_ -and (Test-TaC9CleanupPathUnder $target $_) }).Count) { return $false }
            $exe = Get-TaC9PremiumShortcutTarget $target
            if (-not $exe -or [IO.Path]::GetExtension($exe) -ine '.exe' -or -not (Test-TaC9CleanupPathUnder $exe $Owner.Install)) { return $false }
            if ((Resolve-TaC9CleanupPath $Candidate.Details) -ine $exe) { return $false }
        }
        default { return $false }
    }
    foreach ($peer in $Inventory) {
        if ($peer.Key -eq $Owner.Key -or $peer.Name -eq $Owner.Name) { return $false }
        # A surviving edition may share the family's data or use an unrecorded install directory.
        $edition = $peer.Name -and (
            $peer.Name -match ('^' + [regex]::Escape($Owner.Name) + '[\s._(-]') -or
            $Owner.Name -match ('^' + [regex]::Escape($peer.Name) + '[\s._(-]')
        )
        if ($edition -and ($dataFolder -or -not $peer.Install)) { return $false }
        foreach ($path in $peer.Paths) {
            if ((Test-TaC9CleanupPathUnder $path $Owner.Install) -or (Test-TaC9CleanupPathUnder $Owner.Install $path) -or
                (Test-TaC9CleanupPathUnder $path $target) -or (Test-TaC9CleanupPathUnder $target $path)) { return $false }
        }
    }
    return $true
}

function Get-TaC9PremiumLeftoverSnapshot {
    param([string]$Target, [string]$Kind)
    Initialize-TaC9CleanupFileAccess
    $ancestor = [IO.Directory]::GetParent($Target)
    while ($null -ne $ancestor -and $null -ne $ancestor.Parent) {
        if (([IO.File]::GetAttributes($ancestor.FullName) -band [IO.FileAttributes]::ReparsePoint) -ne 0) { throw 'A parent directory is linked.' }
        $ancestor = $ancestor.Parent
    }
    $pending = New-Object 'Collections.Generic.Stack[string]'
    $entries = New-Object 'Collections.Generic.SortedDictionary[string,object]' ([StringComparer]::Ordinal)
    $pending.Push($Target)
    while ($pending.Count) {
        $path = $pending.Pop()
        # Snapshot opens with OPEN_REPARSE_POINT, verifies the final OS path and records the file ID.
        $item = [TaC9CleanupV1.FileAccess]::Snapshot($path)
        if ($path -eq $Target -and $item.Directory -ne ($Kind -eq 'Folder')) { throw 'The item type changed after review.' }
        $entries.Add($item.Path, $item)
        if ($item.Directory) {
            foreach ($child in [IO.Directory]::EnumerateFileSystemEntries($item.Path)) { $pending.Push($child) }
        }
    }
    $sha = [Security.Cryptography.SHA256]::Create()
    $stream = New-Object Security.Cryptography.CryptoStream ([IO.Stream]::Null, $sha, [Security.Cryptography.CryptoStreamMode]::Write)
    $writer = New-Object IO.BinaryWriter $stream
    try {
        foreach ($item in $entries.Values) {
            $writer.Write([string]$item.Path)
            $writer.Write([string]$item.Identity)
            $writer.Write([int64]$item.Created)
            $writer.Write([int64]$item.Modified)
            $writer.Write([int64]$item.Length)
            $writer.Write([bool]$item.Directory)
        }
        $writer.Flush()
        $stream.FlushFinalBlock()
        $signature = [BitConverter]::ToString($sha.Hash).Replace('-','')
    } finally { $writer.Dispose(); $sha.Dispose() }
    [pscustomobject]@{ Signature=$signature; Entries=$entries.Values }
}

function Get-TaC9PremiumLeftoverHints {
    param([object[]]$Identities)
    $roots = Get-TaC9PremiumLeftoverRoots
    $eligible = @($Identities | Where-Object { Get-TaC9PremiumLeftoverOwner $_ $roots })
    if (-not $eligible) { return }
    # Retain each file hint until ownership is checked. A fuzzy publisher match can otherwise hide an exact child.
    $hints = @{}
    Get-TaC9BatchFileCandidates -Identities $eligible -CandidateMap $hints
    $hints.Values
}

function Get-TaC9PremiumVerifiedLeftovers {
    param([object[]]$Candidates, [object[]]$RemovedIdentities)
    if (-not $Candidates -or -not $RemovedIdentities) { return }
    try {
        $roots = Get-TaC9PremiumLeftoverRoots
        $owners = @(foreach ($identity in $RemovedIdentities) { Get-TaC9PremiumLeftoverOwner $identity $roots })
        if (-not $owners) { return }
        $live = @(Get-TaC9PremiumLeftoverInventory)
    } catch { Write-TaC9Log 'Leftover review skipped because installed ownership could not be verified.'; return }
    $acceptedFolders = New-Object 'Collections.Generic.List[string]'
    foreach ($candidate in ($Candidates | Sort-Object { ([string]$_.Target).Length },Target)) {
        try {
            # A verified folder is reviewed and removed as one snapshot, including its descendants.
            if (@($acceptedFolders | Where-Object { Test-TaC9CleanupPathUnder $candidate.Target $_ }).Count) { continue }
            $matchesOwner = @($owners | Where-Object { Test-TaC9PremiumLeftoverOwnership $candidate $_ $roots $live })
            if ($matchesOwner.Count -ne 1) { continue }
            $snapshot = Get-TaC9PremiumLeftoverSnapshot $candidate.Target $candidate.Kind
            $candidate | Add-Member -NotePropertyName PremiumOwner -NotePropertyValue $matchesOwner[0] -Force
            $candidate | Add-Member -NotePropertyName PremiumSignature -NotePropertyValue $snapshot.Signature -Force
            $candidate.AppNames = @($matchesOwner[0].Name)
            $candidate.Reason = 'Verified against the removed application registration and current filesystem identity.'
            if ($candidate.Kind -eq 'Folder') { $acceptedFolders.Add([string]$candidate.Target) }
            $candidate
        } catch { Write-TaC9Log 'An unverified leftover was excluded from review.' }
    }
}

function Invoke-TaC9PremiumReviewedCleanup {
    param([object[]]$Candidates)
    $refused = 0; $removed = 0; $failed = 0
    $results = New-Object 'Collections.Generic.List[object]'
    $sessionDir = Join-Path $LogDir ('Advanced_Cleanup_' + [guid]::NewGuid().ToString('N'))
    [void][IO.Directory]::CreateDirectory($sessionDir)
    ConvertTo-Json -InputObject @($Candidates | Select-Object Kind,Target,AppNames,Confidence,Reason) -Depth 5 |
        Set-Content -LiteralPath (Join-Path $sessionDir 'Cleanup_Manifest.json') -Encoding UTF8 -ErrorAction Stop
    $roots = $null
    foreach ($candidate in $Candidates) {
        $status = 'Refused'; $errorText = ''
        try {
            if (-not (Test-TaC9UserSafeCleanupCandidate $candidate)) { throw 'Unsupported or protected candidate.' }
            try { $null = Get-Item -LiteralPath $candidate.Target -Force -ErrorAction Stop }
            catch [Management.Automation.ItemNotFoundException] { $status = 'Already absent' }
            if ($status -ne 'Already absent') {
                if (-not $candidate.PSObject.Properties['PremiumOwner'] -or -not $candidate.PSObject.Properties['PremiumSignature']) { throw 'The saved review lacks ownership evidence. Scan again.' }
                if ($null -eq $roots) { $roots = Get-TaC9PremiumLeftoverRoots }
                $proof = $candidate.PremiumOwner
                $identity = [pscustomobject]@{ Source='Win32'; RegistryKey=$proof.Key; DisplayName=$proof.Name; Publisher=$proof.Publisher; App=[pscustomobject]@{ InstallLocation=$proof.Install } }
                $owner = Get-TaC9PremiumLeftoverOwner $identity $roots
                if (-not $owner -or -not (Test-TaC9PremiumLeftoverOwnership $candidate $owner $roots @())) { throw 'The saved ownership evidence could not be verified.' }
                $snapshot = Get-TaC9PremiumLeftoverSnapshot $candidate.Target $candidate.Kind
                if ($snapshot.Signature -cne $candidate.PremiumSignature) { throw 'The reviewed item or its contents changed.' }
                $live = @(Get-TaC9PremiumLeftoverInventory)
                if (-not (Test-TaC9PremiumLeftoverOwnership $candidate $owner $roots $live)) { throw 'A current registration or shortcut conflicts with the review.' }
                # Each delete reopens the same file ID, verifies its type and final path, and refuses nonempty directories.
                $status = 'Failed'
                foreach ($item in ($snapshot.Entries | Sort-Object { $_.Path.Length } -Descending)) {
                    [TaC9CleanupV1.FileAccess]::Delete($item.Path, $item.Identity, $item.Created, $item.Modified, $item.Length, $item.Directory)
                }
                $removed++; $status = 'Removed'
            }
        } catch {
            $errorText = $_.Exception.Message
            if ($status -eq 'Failed') { $failed++ } else { $refused++ }
        }
        $results.Add([pscustomobject]@{ Kind=$candidate.Kind; Target=$candidate.Target; ValueName=''; Status=$status; Error=$errorText })
        Write-TaC9Log ("Reviewed leftover {0}: {1}" -f $status, $candidate.Target)
    }
    ConvertTo-Json -InputObject $results.ToArray() -Depth 5 | Set-Content -LiteralPath (Join-Path $sessionDir 'Cleanup_Results.json') -Encoding UTF8 -ErrorAction Stop
    [pscustomobject]@{ Removed=$removed; Refused=$refused; Failed=$failed; Results=$results.ToArray(); SessionDir=$sessionDir }
}

function Test-TaC9PremiumClickToDoPolicy {
    # Confirm the local machine policy mapping; some Windows releases do not ship it.
    $path=Join-Path ([Environment]::GetFolderPath('Windows')) 'PolicyDefinitions\WindowsCopilot.admx'
    try { $file=Get-Item -LiteralPath $path -ErrorAction Stop }
    catch [Management.Automation.ItemNotFoundException] { return $false }
    $document=[Xml.XmlDocument]::new()
    $document.XmlResolver=$null
    $document.Load($file.FullName)
    foreach ($policy in $document.SelectNodes("//*[local-name()='policy' and @valueName='DisableClickToDo']")) {
        if ($policy.GetAttribute('class') -in @('Machine','Both') -and
            $policy.GetAttribute('key') -eq 'Software\Policies\Microsoft\Windows\WindowsAI') {
            return $true
        }
    }
    return $false
}

function Get-TaC9PremiumAiService {
    try { Get-Service -Name WSAIFabricSvc -ErrorAction Stop }
    catch {
        if ($_.FullyQualifiedErrorId -like 'NoServiceFoundForGivenName,*') { return $null }
        throw
    }
}

function Get-TaC9PremiumAiSettings {
    $ai='HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsAI'
    $paint='HKLM:\Software\Microsoft\Windows\CurrentVersion\Policies\Paint'
    $copilot='Software\Policies\Microsoft\Windows\WindowsCopilot'
    @(
        [pscustomobject]@{DisplayName='Recall snapshot saving'; Rule='Recall'; Path=$ai; Name='DisableAIDataAnalysis'}
        [pscustomobject]@{DisplayName='Notepad AI features'; Rule='Notepad'; Path='HKLM:\SOFTWARE\Policies\WindowsNotepad'; Name='DisableAIFeatures'}
        [pscustomobject]@{DisplayName='Legacy Windows Copilot user policy'; Rule='CopilotUser'; Path=('HKCU:\'+$copilot); Name='TurnOffWindowsCopilot'}
        [pscustomobject]@{DisplayName='Legacy Windows Copilot machine policy'; Rule='CopilotMachine'; Path=('HKLM:\'+$copilot); Name='TurnOffWindowsCopilot'}
        [pscustomobject]@{DisplayName='Windows AI Fabric service'; Rule='Service'}
        [pscustomobject]@{DisplayName='Windows AI components Settings page'; Rule='Visibility'; Path='HKLM:\Software\Microsoft\Windows\CurrentVersion\Policies\Explorer'; Name='SettingsPageVisibility'}
        [pscustomobject]@{DisplayName='Paint Cocreator'; Rule='Paint'; Path=$paint; Name='DisableCocreator'}
        [pscustomobject]@{DisplayName='Paint Image Creator'; Rule='Paint'; Path=$paint; Name='DisableImageCreator'}
        [pscustomobject]@{DisplayName='Paint Generative Fill'; Rule='Paint'; Path=$paint; Name='DisableGenerativeFill'}
        [pscustomobject]@{DisplayName='Click to Do'; Rule='ClickToDo'; Path=$ai; Name='DisableClickToDo'}
    )
}

function Get-TaC9PremiumAiSkipReason {
    param($Setting,$Platform)
    if (!$Platform.KnownWindows) { return 'This setting requires a supported Windows client.' }
    $build=[int]$Platform.Build
    $revision=[int]$Platform.Revision
    $policyEdition=$Platform.Edition -match '^(Enterprise|EnterpriseS|EnterpriseG|EnterpriseGN|EnterpriseSN|EnterpriseN|Education|EducationN|IoTEnterprise|IoTEnterpriseS|IoTEnterpriseK|Professional|ProfessionalN|ProfessionalEducation|ProfessionalEducationN|ProfessionalWorkstation|ProfessionalWorkstationN)$'
    switch ($Setting.Rule) {
        'CopilotMachine' { return 'Microsoft defines this legacy policy for the current user only.' }
        'CopilotUser' {
            $supported=($build -in @(19044,19045) -and $revision -ge 3758) -or ($build -eq 22621 -and $revision -ge 2361) -or $build -ge 22631
            if (!$policyEdition -or !$supported) { return 'The legacy Copilot user policy is unsupported on this Windows build or edition.' }
        }
        'Recall' {
            if (!$policyEdition -or $build -lt 26100 -or ($build -eq 26100 -and $revision -lt 3915)) {
                return 'The Recall snapshot policy requires a supported edition and Windows 11 build 26100.3915 or later.'
            }
        }
        'Paint' {
            $supported=(($build -in @(22621,22631)) -and $revision -ge 4870) -or ($build -eq 26100 -and $revision -ge 3360) -or $build -gt 26100
            if (!$policyEdition -or !$supported) { return 'This Paint policy is unsupported on this Windows build or edition.' }
        }
        'Notepad' {
            if ($build -lt 22621) { return 'Notepad AI policy requires Windows 11 version 22H2 or later.' }
            $packages=@(Get-TaC9PremiumNativeAppxPackages | Where-Object { $_.Name -eq 'Microsoft.WindowsNotepad' -and $_.PackageFullName -like '*_8wekyb3d8bbwe' -and !$_.IsFramework })
            if (!$packages.Count) { return 'A Microsoft Notepad package is not registered.' }
            $versions=@($packages | ForEach-Object { [version]($_.PackageFullName.Split('_')[1]) })
            if (!@($versions | Where-Object { $_ -ge [version]'11.2503.16.0' }).Count) { return 'The installed Notepad version predates AI policy support.' }
        }
        'Visibility' {
            if ($build -lt 22000) { return 'The AI components Settings page is a Windows 11 target.' }
        }
        'ClickToDo' {
            if (!$policyEdition -or $build -lt 22000 -or !(Test-TaC9PremiumClickToDoPolicy)) { return 'A supported local Click to Do machine policy was not found.' }
        }
    }
    return ''
}

function Invoke-TaC9PremiumDebloatAiSettings {
    $platformError=''
    try { $platform=Get-TaC9RpsPlatform } catch { $platformError=$_.Exception.Message }
    foreach ($setting in @(Get-TaC9PremiumAiSettings)) {
        $result=[pscustomobject]@{displayName=$setting.DisplayName;status='Unverified';detail=''}
        $phase='Unverified'
        try {
            if ($platformError) { throw ('Windows edition and build could not be read. '+$platformError) }
            $reason=Get-TaC9PremiumAiSkipReason $setting $platform
            if ($reason) {
                $result.status='Skipped'
                $result.detail=$reason
            } elseif ($setting.Rule -eq 'Service') {
                $service=Get-TaC9PremiumAiService
                if ($null -eq $service) {
                    $result.status='Skipped'; $result.detail='The Windows AI Fabric service is absent.'
                } elseif ([string]$service.StartType -eq 'Disabled' -and [string]$service.Status -eq 'Stopped') {
                    $result.status='Already set'; $result.detail='Verified that WSAIFabricSvc is disabled and stopped.'
                } else {
                    $phase='Failed'
                    if ([string]$service.StartType -ne 'Disabled') { Set-Service -Name WSAIFabricSvc -StartupType Disabled -ErrorAction Stop }
                    if ([string]$service.Status -ne 'Stopped') {
                        Stop-Service -Name WSAIFabricSvc -NoWait -ErrorAction Stop
                        $service.WaitForStatus([ServiceProcess.ServiceControllerStatus]::Stopped,[TimeSpan]::FromSeconds(20))
                    }
                    $phase='Unverified'
                    $after=Get-TaC9PremiumAiService
                    if ($null -eq $after -or [string]$after.StartType -ne 'Disabled' -or [string]$after.Status -ne 'Stopped') { throw 'The service did not verify as disabled and stopped.' }
                    $result.status='Applied'; $result.detail='Verified that WSAIFabricSvc is disabled and stopped.'
                }
            } else {
                $before=Get-TaC9RpsRegistry $setting.Path $setting.Name
                $desired=[pscustomobject]@{Exists=$true;Kind='DWord';Value=1}
                if ($setting.Rule -eq 'Visibility') {
                    if ($before.Exists -and $before.Kind -ne 'String') { throw 'The existing Settings visibility value has an unexpected type and was preserved.' }
                    $desired.Kind='String'
                    $desired.Value=Get-TaC9RpsAiVisibility $before
                }
                if ($before.Exists -and $before.Kind -eq $desired.Kind -and $before.Value -ceq $desired.Value) {
                    $result.status='Already set'
                } else {
                    $phase='Failed'
                    Set-TaC9RpsRegistry $setting.Path $setting.Name $desired
                    $phase='Unverified'
                    $after=Get-TaC9RpsRegistry $setting.Path $setting.Name
                    if (!$after.Exists -or $after.Kind -ne $desired.Kind -or $after.Value -cne $desired.Value) { throw 'The requested policy value did not verify.' }
                    $result.status='Applied'
                }
                $result.detail=if ($setting.Rule -eq 'Visibility') { 'Verified the AI page restriction and preserved the other page settings.' } else { 'Verified the policy value '+$setting.Name+' = 1.' }
            }
        } catch {
            $result.status=if ($_.Exception.Message -like 'Registry verification failed:*') { 'Unverified' } else { $phase }
            $result.detail=$_.Exception.Message
        }
        $result
    }
}

$script:TaC9PremiumSupportArea = 'Debloat'
$premiumAction = Get-TaC9PremiumAction
if (-not [string]::IsNullOrWhiteSpace($premiumAction)) {
    $exitCode = 0
    try {
        $request = Read-TaC9PremiumRequest
        Write-TaC9PremiumChildProgress 4 'Debloat engine ready' 'Loading protected package rules and installed application sources.'
        switch ($premiumAction) {
            'query-apps' {
                $includeOther = $null -ne $request -and $null -ne $request.PSObject.Properties['includeOther'] -and $true.Equals($request.includeOther)
                $includeProtected = -not $includeOther
                if ($includeOther -and $null -ne $request -and $null -ne $request.PSObject.Properties['includeProtected']) {
                    $includeProtected = [bool]$request.PSObject.Properties['includeProtected'].Value
                }
                $catalog = Get-TaC9PremiumDebloatCatalog -IncludeOther $includeOther -IncludeProtectedCatalog $includeProtected -ReadVerifiedPackages
                $rows = @(foreach ($app in $catalog) {
                    $risk = Get-TaC9ObjValue $app 'Risk' 'Optional'
                    $source = Get-TaC9ObjValue $app 'Source' 'Appx'
                    $locked = $risk -in @('Driver','Framework','System')
                    $overrideable = $risk -eq 'Protected'
                    $liveStatus = Get-TaC9AppStatus -App $app
                    $installed = $liveStatus -ne 'Not found'
                    $recommended = [bool]$app.DefaultSelected
                    $xbox = [bool](Test-TaC9PremiumXboxApp $app)
                    [pscustomobject]@{
                        id = Get-TaC9PremiumDebloatId $app
                        displayName = Get-TaC9ObjValue $app 'DisplayName' 'Unknown application'
                        publisher = Get-TaC9ObjValue $app 'Publisher' $(if ($source -eq 'Appx') { 'Microsoft Store package' } else { 'Desktop application' })
                        version = Get-TaC9ObjValue $app 'DisplayVersion'
                        registration = Get-TaC9ObjValue $app 'RegistryKey'
                        category = Get-TaC9ObjValue $app 'Category' 'Other Apps'
                        risk = $risk
                        source = $source
                        status = $liveStatus
                        installed = $installed
                        selected = ($recommended -and $installed -and -not $locked -and -not $overrideable -and -not $xbox)
                        recommended = $recommended
                        protected = ($risk -in @('Protected','Driver','Framework','System'))
                        locked = $locked
                        overrideable = $overrideable
                        xbox = $xbox
                        notes = Get-TaC9ObjValue $app 'Notes'
                    }
                })
                $message = if ($includeOther) {
                    "Detected $($rows.Count) installed app entries outside the Recommended Debloat catalog."
                } else {
                    "Loaded $($rows.Count) Recommended Debloat and protected catalog entries with live installation status."
                }
                Save-TaC9PremiumDebloatCache -IncludeOther $includeOther -IncludeProtected $includeProtected -Rows @($rows)
                Write-TaC9PremiumResult $true $message @($rows) 0
            }
            'uninstall-recommended' {
                if ($request.confirmRecommendedMaintenance -isnot [bool] -or -not $request.confirmRecommendedMaintenance) { throw 'Confirm Recommended Debloat in Personal Settings before removing apps.' }
                $xbox=$request.PSObject.Properties['xboxCompatible']
                if ($null -ne $xbox -and $xbox.Value -isnot [bool]) { throw 'Invalid Xbox user choice.' }
                $outcome=Invoke-TaC9PremiumPersonalDebloat -XboxCompatible ($null -ne $xbox -and $xbox.Value)
                $exitCode=if ($outcome.success) { 0 } else { 13 }
                Write-TaC9PremiumResult $outcome.success $outcome.message $outcome $exitCode
            }
            'uninstall' {
                $ids = @()
                if ($request.PSObject.Properties['ids']) { $ids = @($request.ids | Where-Object { $_ } | ForEach-Object { [string]$_ } | Select-Object -Unique) }
                $removeXbox = $request.PSObject.Properties['removeXbox'] -and $request.removeXbox -is [bool] -and $request.removeXbox
                $allowProtected = $request.PSObject.Properties['allowProtected'] -and $request.allowProtected -is [bool] -and $request.allowProtected
                $disableWindowsAi = $request.PSObject.Properties['disableWindowsAi'] -and $request.disableWindowsAi -is [bool] -and $request.disableWindowsAi
                $catalog = @()
                $catalogFailure = ''
                if ($ids.Count -or $removeXbox) {
                    try { $catalog = @(Get-TaC9PremiumDebloatCatalog -IncludeOther $true -IncludeProtectedCatalog $true -IncludeRecommended $true) }
                    catch { $catalogFailure = 'Windows could not verify the application catalog. ' + $_.Exception.Message }
                }
                $selection = @{}
                $knownIds = @{}
                $inventoryCache = @{}
                $xboxFailure = ''
                if ($removeXbox) {
                    if ($catalogFailure) { $xboxFailure = $catalogFailure }
                    else {
                        try { $inventoryCache.Rows = @(Get-TaC9PremiumInteractiveAppxRows) }
                        catch { $xboxFailure = 'Windows could not verify the Xbox package inventory. ' + $_.Exception.Message }
                    }
                }
                foreach ($app in $catalog) {
                    $id = Get-TaC9PremiumDebloatId $app
                    $knownIds[$id] = $true
                    $xbox = Test-TaC9PremiumXboxApp $app
                    if (($ids -contains $id) -and (!$xbox -or $removeXbox)) { $selection[$id] = $app }
                    if ($removeXbox -and $xbox -and !$xboxFailure -and ($null -eq $request.PSObject.Properties['xboxIds'] -or @($request.xboxIds) -contains $id)) {
                        $patterns = Get-TaC9PatternArray $app.Patterns
                        if ((Get-TaC9ObjValue $app 'Source' 'Appx') -eq 'Win32' -or
                            @($inventoryCache.Rows | Where-Object { Test-TaC9PackageMatch -Name $_.Name -PackageFullName $_.FullName -Patterns $patterns }).Count) {
                            $selection[$id] = $app
                        }
                    }
                }
                $selected = @($selection.Values | Sort-Object DisplayName)
                $unresolved = @($ids | Where-Object { !$knownIds.ContainsKey($_) })
                if (!$selected.Count -and !$unresolved.Count -and !$disableWindowsAi -and !$xboxFailure) { throw 'Select an application or the Windows AI settings option.' }
                $blocked = @($selected | Where-Object { (Get-TaC9ObjValue $_ 'Risk') -in @('Driver','Framework','System') })
                if ($blocked.Count -gt 0) { throw 'One or more selected entries are a locked driver, framework, or Windows system package and cannot be removed.' }
                $warningApps = @($selected | Where-Object { (Get-TaC9ObjValue $_ 'Risk') -eq 'Protected' })
                if ($warningApps.Count -gt 0 -and -not $allowProtected) { throw 'Protected apps require the explicit compatibility-warning confirmation.' }

                $xboxCount = @($selected | Where-Object { Test-TaC9PremiumXboxApp $_ }).Count
                Write-TaC9PremiumChildProgress 6 'Removal choices verified' $(if ($removeXbox) { "Xbox removal approved: $xboxCount detected Xbox component(s) were added." } else { 'Xbox removal declined: all detected Xbox components remain installed.' })
                if ($warningApps.Count -gt 0) { Write-TaC9Log ("Premium protected-app warning accepted for: " + (($warningApps | ForEach-Object { Get-TaC9ObjValue $_ 'DisplayName' }) -join ', ')) }

                $removedIdentities = [Collections.Generic.List[object]]::new()
                $results = [Collections.Generic.List[object]]::new()
                if ($xboxFailure) { $results.Add([pscustomobject]@{id='';displayName='Xbox components';status='Unverified';detail=$xboxFailure}) }
                foreach ($id in $unresolved) {
                    $detail = if ($catalogFailure) { $catalogFailure } else { 'This selection no longer resolves to a catalog entry. Refresh the app list.' }
                    $results.Add([pscustomobject]@{id=$id; displayName='Unavailable selection'; status='Unverified'; detail=$detail})
                }
                $index = 0
                foreach ($app in $selected) {
                    $index++
                    $name = Get-TaC9ObjValue $app 'DisplayName' 'Application'
                    Write-TaC9PremiumChildProgress ([int](8 + (($index - 1) / [double]$selected.Count * 58))) 'Uninstalling selected applications' ("{0} of {1}: {2}" -f $index, $selected.Count, $name)
                    $outcome = Invoke-TaC9PremiumInteractiveRemoval -App $app -AllowXbox $removeXbox -InventoryCache $inventoryCache
                    $results.Add([pscustomobject]@{id=(Get-TaC9PremiumDebloatId $app); displayName=$name; status=$outcome.Status; detail=$outcome.Detail})
                    if ($outcome.Status -eq 'Removed') { $removedIdentities.Add($outcome.Identity) }
                }

                $candidates = @()
                $cleanupWarning = ''
                if ($removedIdentities.Count) {
                    Write-TaC9PremiumChildProgress 70 'Scanning safe leftovers' 'Checking app-owned files, folders, and shortcuts for verified removals.'
                    try {
                        $identities = $removedIdentities.ToArray()
                        $discovered = @(Get-TaC9PremiumLeftoverHints -Identities $identities)
                        $allowed = @($discovered | Where-Object { Test-TaC9UserSafeCleanupCandidate -Candidate $_ })
                        $candidates = @(Get-TaC9PremiumVerifiedLeftovers -Candidates $allowed -RemovedIdentities $identities)
                    } catch {
                        $cleanupWarning = 'Leftover review was unavailable.'
                        Write-TaC9Log ('Premium leftover discovery failed: ' + $_.Exception.Message)
                    }
                }
                $sessionId = ''
                $sessionRows = New-Object System.Collections.Generic.List[object]
                $candidateRows = New-Object System.Collections.Generic.List[object]
                $candidateIndex = 0
                foreach ($candidate in $candidates) {
                    $candidateIndex++
                    $candidateId = ('candidate-{0:D4}' -f $candidateIndex)
                    $sessionRows.Add([pscustomobject]@{ Id=$candidateId; Candidate=$candidate }) | Out-Null
                    $candidateRows.Add([pscustomobject]@{
                        id=$candidateId
                        appNames=@($candidate.AppNames | ForEach-Object { [string]$_ })
                        kind=[string]$candidate.Kind
                        confidence=[string]$candidate.Confidence
                        target=[string]$candidate.Target
                        reason=[string]$candidate.Reason
                        selected=[bool]$candidate.DefaultSelected
                    }) | Out-Null
                }
                if ($sessionRows.Count) {
                    try {
                        $sessionId = [guid]::NewGuid().ToString('N')
                        $sessionPath = Join-Path $LogDir ('PremiumCleanupSession_' + $sessionId + '.clixml')
                        $sessionRows.ToArray() | Export-Clixml -LiteralPath $sessionPath -Depth 10 -Force -ErrorAction Stop
                    } catch {
                        $sessionId = ''
                        $candidateRows.Clear()
                        $cleanupWarning = 'Leftover review could not be saved.'
                        Write-TaC9Log ('Premium leftover session failed: ' + $_.Exception.Message)
                    }
                }
                $aiResults = @()
                if ($disableWindowsAi) {
                    Write-TaC9PremiumChildProgress 88 'Applying Windows AI settings' 'Checking support and verifying each selected Windows policy and service setting.'
                    try { $aiResults = @(Invoke-TaC9PremiumDebloatAiSettings) }
                    catch { $aiResults = @([pscustomobject]@{displayName='Windows AI settings';status='Unverified';detail=$_.Exception.Message}) }
                    if (!$aiResults.Count) { $aiResults = @([pscustomobject]@{displayName='Windows AI settings';status='Unverified';detail='The settings engine returned no verification results.'}) }
                }
                $aiChanged = @($aiResults | Where-Object status -eq 'Applied').Count
                $aiAlreadySet = @($aiResults | Where-Object status -eq 'Already set').Count
                $aiSkipped = @($aiResults | Where-Object status -eq 'Skipped').Count
                $aiFailed = $aiResults.Count - $aiChanged - $aiAlreadySet - $aiSkipped
                Clear-TaC9PremiumDebloatCache
                $removedNames = @($results | Where-Object status -eq 'Removed' | ForEach-Object displayName)
                $absentNames = @($results | Where-Object status -eq 'Already absent' | ForEach-Object displayName)
                $restartNames = @($results | Where-Object status -eq 'Restart required' | ForEach-Object displayName)
                $failedNames = @($results | Where-Object { $_.status -notin @('Removed','Already absent','Restart required') } | ForEach-Object displayName)
                $exitCode = if ($failedNames.Count -or $restartNames.Count -or $aiFailed) { 13 } else { 0 }
                $message = if ($results.Count) { "Processed {0} app(s): {1} removed, {2} already absent, {3} require restart, {4} unsuccessful." -f $results.Count,$removedNames.Count,$absentNames.Count,$restartNames.Count,$failedNames.Count } else { '' }
                if ($disableWindowsAi) { $message = ($message + " Windows AI settings: $aiChanged applied, $aiAlreadySet already set, $aiSkipped skipped, $aiFailed unsuccessful.").Trim() }
                if ($cleanupWarning) { $message += ' ' + $cleanupWarning }
                Write-TaC9PremiumResult ($exitCode -eq 0) $message ([pscustomobject]@{
                    processed=$results.Count
                    removed=$removedNames.Count
                    skipped=$absentNames.Count
                    failed=$failedNames.Count
                    pendingRestart=$restartNames.Count
                    appResults=$results.ToArray()
                    aiResults=$aiResults
                    aiChanged=$aiChanged
                    aiAlreadySet=$aiAlreadySet
                    aiSkipped=$aiSkipped
                    aiFailed=$aiFailed
                    removedNames=$removedNames
                    alreadyAbsentNames=$absentNames
                    restartRequiredNames=$restartNames
                    failedNames=$failedNames
                    removeXbox=$removeXbox
                    xboxProcessed=$xboxCount
                    protectedWarningAccepted=($warningApps.Count -gt 0)
                    cleanupSession=$sessionId
                    cleanupCandidates=@($candidateRows.ToArray())
                }) $exitCode
            }
            'cleanup' {
                $sessionId = [string]$request.session
                if ($sessionId -notmatch '^[a-f0-9]{32}$') { throw 'The cleanup review session is invalid.' }
                $sessionPath = Join-Path $LogDir ('PremiumCleanupSession_' + $sessionId + '.clixml')
                if (-not (Test-Path -LiteralPath $sessionPath -PathType Leaf)) { throw 'The cleanup review session has expired.' }
                $ids = @($request.ids | ForEach-Object { [string]$_ } | Select-Object -Unique)
                $sessionRows = @(Import-Clixml -LiteralPath $sessionPath)
                $selected = @($sessionRows | Where-Object { $ids -contains [string]$_.Id } | ForEach-Object { $_.Candidate })
                if ($selected.Count -lt 1) { throw 'No safe leftover candidates were selected.' }
                Write-TaC9PremiumChildProgress 28 'Removing approved leftovers' ("Applying the final safety check to {0} selected item(s)." -f $selected.Count)
                $summary = Invoke-TaC9PremiumReviewedCleanup -Candidates $selected
                foreach ($propertyName in @('Removed','Failed','Refused','SessionDir','Results')) {
                    if ($null -eq $summary -or $null -eq $summary.PSObject.Properties[$propertyName]) {
                        throw "The leftover cleanup engine returned an incomplete result: missing $propertyName."
                    }
                }
                $removed = [int]$summary.Removed
                $failed = [int]$summary.Failed
                $refused = [int]$summary.Refused
                $resultRows = @($summary.Results)
                $alreadyAbsent = @($resultRows | Where-Object {
                    $null -ne $_ -and
                    $null -ne $_.PSObject.Properties['Status'] -and
                    [string]$_.PSObject.Properties['Status'].Value -eq 'Already absent'
                }).Count
                Remove-Item -LiteralPath $sessionPath -Force -ErrorAction SilentlyContinue
                Clear-TaC9PremiumDebloatCache
                if ($failed -gt 0 -or $refused -gt 0) {
                    throw ("Leftover cleanup completed partially: {0} removed, {1} already absent, {2} failed, and {3} refused by the final safety policy." -f $removed, $alreadyAbsent, $failed, $refused)
                }
                Write-TaC9PremiumResult $true ("Leftover cleanup verified: {0} removed and {1} already absent." -f $removed, $alreadyAbsent) ([pscustomobject]@{
                    processed=$selected.Count
                    removed=$removed
                    alreadyAbsent=$alreadyAbsent
                    failed=$failed
                    refused=$refused
                    sessionDir=[string]$summary.SessionDir
                    results=$resultRows
                }) 0
            }
            'open-logs' {
                $supportRoot = Open-TaC9PremiumSupportLogs -Area 'Debloat'
                Write-TaC9PremiumResult $true 'Support-safe Debloat activity logs opened.' ([pscustomobject]@{ path=$supportRoot; redacted=$true }) 0
            }
            default { throw "Unknown Debloat premium action: $premiumAction" }
        }
        Write-TaC9PremiumChildProgress 100 'Debloat operation complete' 'The premium Debloat workspace received the protected result.'
    } catch {
        $exitCode = if ($exitCode -ne 0) { $exitCode } else { 12 }
        $failure=$_
        if ($premiumAction -eq 'uninstall-recommended') { Write-TaC9RecommendedDebloatError -Failure $failure }
        Write-TaC9PremiumChildProgress 100 'Debloat operation stopped safely' $failure.Exception.Message
        Write-TaC9PremiumResult $false $failure.Exception.Message $null $exitCode
    }
    exit $exitCode
}
exit 4

[void][System.Windows.Forms.Application]::Run($form)

# V1_TAC9_DEBLOAT_LICENSE_INTEGRATED



