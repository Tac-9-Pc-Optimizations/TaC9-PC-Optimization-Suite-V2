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
# TaC9 Apply All - Runs your provided files in order
# ============================================================
$ErrorActionPreference = "Continue"
$ScriptDir = if ($PSScriptRoot) { $PSScriptRoot } else { Split-Path -Parent $MyInvocation.MyCommand.Path }
$AppRoot = Split-Path -Parent $ScriptDir
$LogsDir = Join-Path $AppRoot "Logs"
if (-not (Test-Path -LiteralPath $LogsDir)) { New-Item -ItemType Directory -Path $LogsDir -Force | Out-Null }
$MasterLog = Join-Path $LogsDir ("00_APPLY_ALL_MASTER_" + (Get-Date -Format "yyyyMMdd_HHmmss") + ".log")
try { Start-Transcript -Path $MasterLog -Force | Out-Null } catch {}
$env:TAC9_APPLY_ALL_MODE = '1'
$env:TAC9_PERSONAL_SETTINGS_MODE = $null

$steps = @(
    @{Name="01 Gaming Optimizations"; Script="01_Gaming_Optimizations.ps1"},
    @{Name="02 Disable Telemetry"; Script="02_Disable_Telemetry.ps1"},
    @{Name="03 Defender Safe Scan CPU / Idle Only"; Script="03_Defender_Scan_CPU.ps1"},
    @{Name="04 Disable FSO + Latency Registry Edits"; Script="04_Latency_FSO_MPO_BCD.ps1"},
    @{Name="05 Network Tweaks"; Script="05_Network_Tweaks.ps1"},
    @{Name="06 Full System Cleanup"; Script="06_Full_System_Cleanup.ps1"},
    @{Name="07 Power Plan + CPU Responsiveness"; Script="07_Power_Plan_CPU_Responsiveness.ps1"},
    @{Name="08 Graphics / GPU Scheduling"; Script="08_Graphics_GPU_Scheduling.ps1"},
    @{Name="09 Input / USB / Controller Latency"; Script="09_Input_USB_Controller_Latency.ps1"},
    @{Name="10 Storage / NVMe Game Loads"; Script="10_Storage_NVMe_Game_Loads.ps1"},
    @{Name="12 Background Noise Reduction"; Script="12_Visual_Background_Noise_Reduction.ps1"},
    @{Name="14 Disable Notifications V40 Enforced"; Script="14_Disable_Notifications.ps1"},
    @{Name="20 Advanced Registry Settings - Reversible"; Script="20_Advanced_Registry_Settings.ps1"},
    @{Name="Lean Compatibility Services"; Script="39_TaC9_Lean_Compatibility_Services.ps1"},
    @{Name="MSIX x64 Framework Compatibility"; Script="41_TaC9_MSIX_Framework_Repair.ps1"},
    @{Name="Start / Search Suggestion Protection"; Script="44_TaC9_Start_Search_Suggestion_Protection.ps1"},
    @{Name="Network Repair - Dual-PC / VPN Safe"; Script="34_Network_DualPC_VPN_Safe_Repair_SOLO.ps1"},
    @{Name="Disk Cleanup - cleanmgr LAST"; Script="38_Cleanmgr_VeryLowDisk_LAST.ps1"}
)

Write-Host "============================================================" -ForegroundColor Cyan
Write-Host "TaC9 APPLY ALL - ADMIN POWERSHELL - YOUR ORDER" -ForegroundColor Cyan
Write-Host "============================================================" -ForegroundColor Cyan
Write-Host "This runs all TaC9 Windows optimization packs in order." -ForegroundColor Yellow
Write-Host "Reboot after everything finishes." -ForegroundColor Yellow
Write-Host ""

foreach ($step in $steps) {
    $path = Join-Path $ScriptDir $step.Script
    Write-Host ""
    Write-Host "============================================================" -ForegroundColor Cyan
    Write-Host "RUNNING: $($step.Name)" -ForegroundColor Cyan
    Write-Host "FILE: $path" -ForegroundColor DarkCyan
    Write-Host "============================================================" -ForegroundColor Cyan

    if (-not (Test-Path -LiteralPath $path)) {
        Write-Host "MISSING SCRIPT: $path" -ForegroundColor Red
        continue
    }

    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $path
    $exit = $LASTEXITCODE
    Write-Host "FINISHED: $($step.Name) | ExitCode=$exit" -ForegroundColor Green
    Start-Sleep -Seconds 2
}

Write-Host ""
Write-Host "============================================================" -ForegroundColor Green
Write-Host "ALL DONE. REBOOT NOW." -ForegroundColor Green
Write-Host "Master log: $MasterLog" -ForegroundColor Cyan
Write-Host "============================================================" -ForegroundColor Green

try { Stop-Transcript | Out-Null } catch {}


# V29 final Mouse/USB/HID safety pass.
try {
    $safety = Join-Path $PSScriptRoot "99_Final_Mouse_USB_HID_Safety_Restore.ps1"
    if (Test-Path -LiteralPath $safety) {
        Write-Host "Running final Mouse/USB/HID safety restore..." -ForegroundColor Cyan
        & $safety
    }
} catch {
    Write-Host "Final Mouse/USB/HID safety restore warning: $($_.Exception.Message)" -ForegroundColor Yellow
}


# V45 final Windows Security/Core Isolation usability safety pass.
try {
    $securitySafety = Join-Path $PSScriptRoot "98_Windows_Security_Feature_Safety.ps1"
    if (Test-Path -LiteralPath $securitySafety) {
        Write-Host "Running final Safe Disable Guard / Core Isolation usability restore..." -ForegroundColor Cyan
        & $securitySafety
    }
} catch {
    Write-Host "Final Safe Disable Guard warning: $($_.Exception.Message)" -ForegroundColor Yellow
}
