. "$PSScriptRoot\_Common.ps1"
Start-TaC9Log "96_Restore_Defender_Remove_Organization_Lock"
Assert-Admin

try {
    Write-Host "=== TaC9 Restore Defender / Remove Organization Lock ===" -ForegroundColor Cyan
    Write-Host "This is a repair-only script for PCs already affected by older builds or other tools." -ForegroundColor Yellow
    Write-Host "Normal Apply All does not run this and the new app does not change Defender settings." -ForegroundColor Yellow

    function Remove-RegValueSafe { param([string]$Path,[string]$Name) try { if (Test-Path -LiteralPath $Path) { Remove-ItemProperty -Path $Path -Name $Name -Force -ErrorAction SilentlyContinue; Write-Host "REMOVED: $Path\$Name" -ForegroundColor DarkYellow } } catch {} }
    function Remove-RegKeySafe { param([string]$Path) try { if (Test-Path -LiteralPath $Path) { Remove-Item -Path $Path -Recurse -Force -ErrorAction SilentlyContinue; Write-Host "REMOVED POLICY KEY: $Path" -ForegroundColor DarkYellow } } catch {} }
    function Set-ServiceStartupSafe { param([string]$Name,[string]$Start)
        try {
            $svc = Get-Service -Name $Name -ErrorAction SilentlyContinue
            if (-not $svc) { return }
            $arg = switch -Regex ($Start) { 'auto' {'auto'} 'delayed' {'delayed-auto'} default {'demand'} }
            & sc.exe config $svc.Name start= $arg 2>&1 | Out-Null
            Write-Host "SERVICE DEFAULT/USABLE: $($svc.Name) -> $arg" -ForegroundColor DarkGreen
            try { if ($arg -eq 'auto' -or $arg -eq 'delayed-auto') { Start-Service -Name $svc.Name -ErrorAction SilentlyContinue } } catch {}
        } catch { Write-Host "SERVICE SKIP: $Name | $($_.Exception.Message)" -ForegroundColor DarkYellow }
    }

    # Remove common policy values/keys that cause Windows Security/Microsoft Defender to show managed by organization or disappear.
    $defenderPolicyPaths = @(
        'HKLM:\SOFTWARE\Policies\Microsoft\Windows Defender',
        'HKLM:\SOFTWARE\Policies\Microsoft\Windows Defender\Real-Time Protection',
        'HKLM:\SOFTWARE\Policies\Microsoft\Windows Defender\Spynet',
        'HKLM:\SOFTWARE\Policies\Microsoft\Windows Defender\Reporting',
        'HKLM:\SOFTWARE\Policies\Microsoft\Windows Defender Security Center',
        'HKLM:\SOFTWARE\Policies\Microsoft\Windows Defender Security Center\Notifications',
        'HKLM:\SOFTWARE\Microsoft\PolicyManager\current\device\Defender'
    )
    $defenderValueNames = @(
        'DisableAntiSpyware','DisableAntiVirus','DisableRealtimeMonitoring','DisableBehaviorMonitoring','DisableOnAccessProtection',
        'DisableScanOnRealtimeEnable','DisableIOAVProtection','DisableScriptScanning','DisableArchiveScanning','DisableBlockAtFirstSeen',
        'DisableRoutinelyTakingAction','DisableSpecialRunningModes','ServiceKeepAlive','UILockdown','HideSystray','DisableNotifications',
        'PUAProtection','SubmitSamplesConsent','SpynetReporting','AllowCloudProtection','DisableLocalAdminMerge','DisableTamperProtection'
    )
    foreach ($p in $defenderPolicyPaths) { foreach ($n in $defenderValueNames) { Remove-RegValueSafe $p $n } }

    # If the policy-only keys are now empty, remove them so Windows Security stops showing managed-by-organization from stale keys.
    foreach ($p in @(
        'HKLM:\SOFTWARE\Policies\Microsoft\Windows Defender\Real-Time Protection',
        'HKLM:\SOFTWARE\Policies\Microsoft\Windows Defender\Spynet',
        'HKLM:\SOFTWARE\Policies\Microsoft\Windows Defender\Reporting',
        'HKLM:\SOFTWARE\Policies\Microsoft\Windows Defender Security Center\Notifications',
        'HKLM:\SOFTWARE\Microsoft\PolicyManager\current\device\Defender'
    )) { Remove-RegKeySafe $p }

    # Restore Defender/Security services to usable defaults. Windows/Tamper Protection may ignore protected changes; that is normal.
    Set-ServiceStartupSafe 'WinDefend' 'auto'
    Set-ServiceStartupSafe 'WdNisSvc' 'demand'
    Set-ServiceStartupSafe 'SecurityHealthService' 'demand'
    Set-ServiceStartupSafe 'wscsvc' 'delayed'
    Set-ServiceStartupSafe 'Sense' 'demand'
    Set-ServiceStartupSafe 'webthreatdefsvc' 'demand'
    try {
        Get-ChildItem 'HKLM:\SYSTEM\CurrentControlSet\Services' -ErrorAction SilentlyContinue |
            Where-Object { $_.PSChildName -like 'webthreatdefusersvc*' } |
            ForEach-Object { try { New-ItemProperty -Path $_.PSPath -Name 'Start' -Value 3 -PropertyType DWord -Force | Out-Null; Write-Host "SERVICE DEFAULT/USABLE: $($_.PSChildName) -> demand" -ForegroundColor DarkGreen } catch {} }
    } catch {}

    # Re-enable Defender scheduled tasks if present.
    try {
        Get-ScheduledTask -TaskPath '\Microsoft\Windows\Windows Defender\' -ErrorAction SilentlyContinue | ForEach-Object {
            try { Enable-ScheduledTask -TaskName $_.TaskName -TaskPath $_.TaskPath -ErrorAction SilentlyContinue | Out-Null; Write-Host "TASK ENABLED: $($_.TaskPath)$($_.TaskName)" -ForegroundColor DarkGreen } catch {}
        }
    } catch {}

    # Re-register Windows Security UI if present.
    try {
        Get-AppxPackage Microsoft.SecHealthUI -AllUsers -ErrorAction SilentlyContinue | ForEach-Object {
            $manifest = Join-Path $_.InstallLocation 'AppxManifest.xml'
            if (Test-Path -LiteralPath $manifest) {
                Add-AppxPackage -DisableDevelopmentMode -Register $manifest -ErrorAction SilentlyContinue
                Write-Host "Windows Security UI re-registered." -ForegroundColor DarkGreen
            }
        }
    } catch {}

    # Ask Defender to restore normal real-time settings where PowerShell is allowed. Tamper Protection may block these; policies removed above are the main fix.
    try {
        Set-MpPreference -DisableRealtimeMonitoring $false -ErrorAction SilentlyContinue
        Set-MpPreference -DisableBehaviorMonitoring $false -ErrorAction SilentlyContinue
        Set-MpPreference -DisableIOAVProtection $false -ErrorAction SilentlyContinue
        Set-MpPreference -DisableScriptScanning $false -ErrorAction SilentlyContinue
        Write-Host "Defender preferences requested back ON where Windows allows it." -ForegroundColor DarkGreen
    } catch { Write-Host "Set-MpPreference was blocked or Defender module is unavailable. Policies/services were still repaired." -ForegroundColor Yellow }

    try { gpupdate /target:computer /force | Out-Null } catch {}

    Write-Host "" 
    Write-Host "Defender repair applied. RESTART the PC, then open Windows Security again." -ForegroundColor Green
    Write-Host "If a third-party antivirus or real work/school management is installed, Windows may still show managed/off by design." -ForegroundColor Yellow
} catch {
    Write-Host "SCRIPT ERROR:" -ForegroundColor Red
    Write-Host ($_ | Out-String) -ForegroundColor Red
    exit 1
} finally {
    Stop-TaC9Log
}
