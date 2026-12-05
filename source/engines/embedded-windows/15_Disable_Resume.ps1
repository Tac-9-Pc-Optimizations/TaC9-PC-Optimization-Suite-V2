. "$PSScriptRoot\_Common.ps1"
Start-TaC9Log "15_Disable_Resume"
Assert-Admin

try {
    Write-Host "=== TaC9 Simple Windows: Disable Resume V34 ===" -ForegroundColor Cyan
    Write-Host "Turns off Windows 11 Apps > Resume while removing policy values that can cause the managed-by-organization banner." -ForegroundColor Yellow

    try { Stop-Process -Name SystemSettings -Force -ErrorAction SilentlyContinue } catch {}

    # V34: remove policy/MDM-style entries so the user keeps control of the Settings toggle.
    $policyCleanup = @(
        @{ Path="HKLM:\SOFTWARE\Microsoft\PolicyManager\current\device\Connectivity"; Names=@("DisableCrossDeviceResume") },
        @{ Path="HKLM:\SOFTWARE\Microsoft\PolicyManager\current\user\Connectivity"; Names=@("DisableCrossDeviceResume") },
        @{ Path="HKLM:\SOFTWARE\Policies\Microsoft\Windows\System"; Names=@("DisableCrossDeviceResume") },
        @{ Path="HKCU:\Software\Policies\Microsoft\Windows\System"; Names=@("DisableCrossDeviceResume") }
    )

    foreach ($entry in $policyCleanup) {
        foreach ($name in $entry.Names) {
            try {
                if (Test-Path $entry.Path) {
                    Remove-ItemProperty -Path $entry.Path -Name $name -Force -ErrorAction SilentlyContinue
                    Write-Host "REMOVED POLICY VALUE: $($entry.Path)\$name" -ForegroundColor DarkYellow
                }
            } catch {}
        }
    }

    # Also clean policy manager provider cache where it exists. This is still a cleanup, not a new lock.
    foreach ($p in @(
        "HKLM:\SOFTWARE\Microsoft\PolicyManager\providers",
        "HKLM:\SOFTWARE\Microsoft\PolicyManager\AdmxInstalled"
    )) {
        try {
            if (Test-Path $p) {
                Get-ChildItem -Path $p -Recurse -ErrorAction SilentlyContinue | Where-Object { $_.Name -match "DisableCrossDeviceResume|CrossDeviceResume" } | ForEach-Object {
                    try { Remove-Item -LiteralPath $_.PSPath -Recurse -Force -ErrorAction SilentlyContinue } catch {}
                }
            }
        } catch {}
    }

    # Current-user Resume toggle and supported per-app Resume toggles.
    $resumeCfg = "HKCU:\Software\Microsoft\Windows\CurrentVersion\CrossDeviceResume\Configuration"
    Set-Dword $resumeCfg "IsResumeAllowed" 0
    Set-Dword $resumeCfg "IsOneDriveResumeAllowed" 0
    Set-Dword $resumeCfg "IsSpotifyResumeAllowed" 0
    Set-Dword $resumeCfg "IsWhatsAppResumeAllowed" 0

    # Shared experiences / cross-device app suggestions quieting, without applying a device policy lock.
    Set-Dword "HKCU:\Software\Microsoft\Windows\CurrentVersion\CDP" "CdpSessionUserAuthzPolicy" 0
    Set-Dword "HKCU:\Software\Microsoft\Windows\CurrentVersion\CDP" "NearShareChannelUserAuthzPolicy" 0
    Set-Dword "HKCU:\Software\Microsoft\Windows\CurrentVersion\CDP" "RomeSdkChannelUserAuthzPolicy" 0

    # Try to refresh visible Settings state.
    try { Stop-Process -Name CrossDeviceResume -Force -ErrorAction SilentlyContinue } catch {}
    try { Stop-Process -Name CrossDeviceService -Force -ErrorAction SilentlyContinue } catch {}
    try { Stop-Process -Name RuntimeBroker -Force -ErrorAction SilentlyContinue } catch {}
    try { Stop-Process -Name SystemSettings -Force -ErrorAction SilentlyContinue } catch {}

    Write-Host "Resume disabled for current user without adding a policy lock." -ForegroundColor Green
    Write-Host "If Settings was cached, reboot once to clear the managed-by-organization banner." -ForegroundColor Yellow
} catch {
    Write-Host "SCRIPT ERROR:" -ForegroundColor Red
    Write-Host ($_ | Out-String) -ForegroundColor Red
    exit 1
} finally {
    Stop-TaC9Log
}
