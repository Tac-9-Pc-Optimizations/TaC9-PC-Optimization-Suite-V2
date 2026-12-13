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
