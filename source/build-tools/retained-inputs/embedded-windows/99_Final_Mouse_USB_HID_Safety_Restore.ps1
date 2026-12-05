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
# TaC9 Final Mouse / USB / HID Safety Restore
# Runs automatically at the end of APPLY SELECTED TWEAKS.
# Purpose: prevent the old broken-mouse/input issue after optimization.
# This is intentionally non-pausing so the progress popup can finish.
# ============================================================

$ErrorActionPreference = "Continue"
. "$PSScriptRoot\_Common.ps1"
Start-TaC9Log "99_Final_Mouse_USB_HID_Safety_Restore"
Assert-Admin

function Set-TaC9InputServiceMode {
    param([string]$Name,[ValidateSet('auto','demand')][string]$Start)
    try {
        $service = Get-Service -Name $Name -ErrorAction SilentlyContinue
        if (-not $service) { return }
        if ($env:TAC9_VALORANT_COMPATIBLE -eq '1' -and [string]$service.StartType -ne 'Disabled') {
            Write-Host "SERVICE PRESERVED FOR VALORANT: $Name -> $($service.StartType)" -ForegroundColor DarkGreen
            return
        }
        $output = (& sc.exe config $Name start= $Start) 2>&1 | Out-String
        if ($LASTEXITCODE -ne 0) { throw $output.Trim() }
        $expected = if ($Start -eq 'auto') { 'Automatic' } else { 'Manual' }
        $verified = Get-Service -Name $Name -ErrorAction Stop
        if ([string]$verified.StartType -ne $expected) { throw "Startup read-back is $($verified.StartType), expected $expected." }
        Write-Host "SERVICE SAFE + VERIFIED: $Name -> $Start" -ForegroundColor Green
    } catch {
        Write-Host "WARN: Input service startup did not verify: $Name | $($_.Exception.Message)" -ForegroundColor Yellow
    }
}

function Set-TaC9MouseAccelerationValues {
    foreach ($name in @('MouseSpeed','MouseThreshold1','MouseThreshold2')) {
        Set-StringValue 'HKCU:\Control Panel\Mouse' $name '0'
    }
}

try {
    Write-Host "=== TaC9 Final Mouse / USB / HID Safety Restore ===" -ForegroundColor Cyan
    Write-Host "Restoring safe service startup values and rescanning input devices." -ForegroundColor Yellow

    $items = @(
        @{Name="PlugPlay"; Start="demand"},
        @{Name="DeviceInstall"; Start="demand"},
        @{Name="DeviceAssociationService"; Start="demand"},
        @{Name="DeviceSetupManager"; Start="demand"},
        @{Name="hidserv"; Start="demand"},
        @{Name="DsmSvc"; Start="demand"},
        @{Name="ShellHWDetection"; Start="auto"},
        @{Name="StateRepository"; Start="demand"},
        @{Name="TabletInputService"; Start="demand"},
        @{Name="BthServ"; Start="demand"},
        @{Name="BTAGService"; Start="demand"}
    )

    foreach ($item in $items) {
        Set-TaC9InputServiceMode -Name $item.Name -Start $item.Start
    }

    foreach ($pattern in @("BluetoothUserService*","DevicePickerUserSvc*","DevicesFlowUserSvc*","CDPUserSvc*","UserDataSvc*","UnistoreSvc*")) {
        try {
            Get-Service -Name $pattern -ErrorAction SilentlyContinue | ForEach-Object {
                Set-TaC9InputServiceMode -Name $_.Name -Start demand
            }
        } catch {}
    }

    # Keep the intended gaming mouse acceleration values, but make sure both threshold values exist.
    Set-TaC9MouseAccelerationValues

    # Try to re-enable only failed present input-related devices. This does not disable anything.
    try {
        Get-PnpDevice -PresentOnly -ErrorAction SilentlyContinue | Where-Object {
            $_.Class -in @("Mouse","HIDClass","USB","Bluetooth","Keyboard") -and $_.Status -ne "OK"
        } | ForEach-Object {
            try {
                Enable-PnpDevice -InstanceId $_.InstanceId -Confirm:$false -ErrorAction SilentlyContinue
                Write-Host "INPUT DEVICE ENABLED: $($_.FriendlyName)" -ForegroundColor Green
            } catch {}
        }
    } catch {
        Write-Host "PnP enable pass skipped: $($_.Exception.Message)" -ForegroundColor Yellow
    }

    try {
        pnputil /scan-devices | Out-Null
        Write-Host "PnP device scan requested." -ForegroundColor Green
    } catch {
        Write-Host "PnP scan skipped: $($_.Exception.Message)" -ForegroundColor Yellow
    }

    Write-Host "Final Mouse/USB/HID safety restore complete. Reboot still recommended." -ForegroundColor Green
    exit 0
} catch {
    Write-Host "SCRIPT WARNING:" -ForegroundColor Yellow
    Write-Host ($_ | Out-String) -ForegroundColor Yellow
    exit 1
} finally {
    Stop-TaC9Log
}
