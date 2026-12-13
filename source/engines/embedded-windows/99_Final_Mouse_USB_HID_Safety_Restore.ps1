# V81_CHILD_SCRIPT_LICENSE_GUARD_BEGIN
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
function Get-TaC9CardProofText($Record) {
    return ('TaC9.WindowsCard.v1|{0}|{1}|{2}|{3}|{4}|{5}|{6}' -f $Record.app_id,
        $Record.runtime_session_hash,$Record.package_pid,$Record.build_id,$Record.engine_pid,
        $Record.engine_start_ticks,$Record.engine_path)
}
function Test-TaC9CardParentContext {
    $key = $null; $engine = $null
    try {
        $raw = [Environment]::GetEnvironmentVariable('TAC9_WINDOWS_CARD_CONTEXT','Process')
        if ([string]::IsNullOrWhiteSpace($raw) -or $raw.Length -gt 8192) { return $false }
        $record = ConvertFrom-Json -InputObject $raw
        if ($record.app_id -cne 'windows') { return $false }
        $key = Get-TaC9GuardRuntimeKey -Record $record
        $expected = Get-TaC9GuardHmacSha256 -Text (Get-TaC9CardProofText $record) -Key $key
        if (-not (Test-TaC9GuardFixedTimeText $expected ([string]$record.proof))) { return $false }
        $engine = [Diagnostics.Process]::GetProcessById([int]$record.engine_pid)
        if ($engine.HasExited -or $engine.StartTime.ToUniversalTime().Ticks.ToString() -ne $record.engine_start_ticks -or
            $engine.MainModule.FileName -ine $record.engine_path -or
            [IO.Path]::GetFileName($engine.MainModule.FileName) -ine 'TaC9 Windows Engine.exe') { return $false }
        $ancestor = $PID
        for ($depth=0; $depth -lt 24 -and $ancestor -gt 0; $depth++) {
            if ($ancestor -eq $engine.Id) { return $true }
            $row = Get-CimInstance Win32_Process -Filter ("ProcessId = " + [int]$ancestor) -Property ParentProcessId -ErrorAction Stop
            if (-not $row) { return $false }
            $ancestor = [int]$row.ParentProcessId
        }
        return $false
    } catch { return $false }
    finally { if ($key) { [Array]::Clear($key,0,$key.Length) }; if ($engine) { $engine.Dispose() } }
}
if (-not (Test-TaC9CardParentContext)) { throw 'Open this card from the TaC9 Suite.' }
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
