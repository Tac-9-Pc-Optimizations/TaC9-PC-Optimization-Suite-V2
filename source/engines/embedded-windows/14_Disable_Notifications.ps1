. "$PSScriptRoot\_Common.ps1"
Start-TaC9Log "14_Disable_Notifications_SOFT_ONLY"
Assert-Admin

function Set-Dword2 {
    param([string]$Path,[string]$Name,[int]$Value)
    try {
        if (-not (Test-Path -LiteralPath $Path)) { New-Item -Path $Path -Force | Out-Null }
        New-ItemProperty -Path $Path -Name $Name -Value $Value -PropertyType DWord -Force | Out-Null
        Write-Host "REG DWORD: $Path\$Name = $Value" -ForegroundColor DarkGreen
    } catch { Write-Host "REG DWORD skipped: $Path\$Name | $($_.Exception.Message)" -ForegroundColor DarkYellow }
}
function Remove-RegValueSoft {
    param([string]$Path,[string]$Name)
    try { if (Test-Path -LiteralPath $Path) { Remove-ItemProperty -Path $Path -Name $Name -Force -ErrorAction SilentlyContinue } } catch {}
}
function Set-DwordForLoadedUsers {
    param([string]$SubPath,[string]$Name,[int]$Value)
    Set-Dword2 "HKCU:\$SubPath" $Name $Value
    try {
        if (-not (Get-PSDrive -Name HKU -ErrorAction SilentlyContinue)) { New-PSDrive -Name HKU -PSProvider Registry -Root HKEY_USERS | Out-Null }
        Get-ChildItem HKU:\ -ErrorAction SilentlyContinue | Where-Object { $_.PSChildName -match '^S-1-5-21-' -and $_.PSChildName -notmatch '_Classes$' } | ForEach-Object {
            Set-Dword2 "HKU:\$($_.PSChildName)\$SubPath" $Name $Value
        }
    } catch { Write-Host "Loaded-user notification pass skipped: $($_.Exception.Message)" -ForegroundColor DarkYellow }
}
function Disable-CurrentSenderKeys {
    $sub = "Software\Microsoft\Windows\CurrentVersion\Notifications\Settings"
    try {
        $roots = @("HKCU:\$sub")
        if (-not (Get-PSDrive -Name HKU -ErrorAction SilentlyContinue)) { New-PSDrive -Name HKU -PSProvider Registry -Root HKEY_USERS | Out-Null }
        $roots += @(Get-ChildItem HKU:\ -ErrorAction SilentlyContinue | Where-Object { $_.PSChildName -match '^S-1-5-21-' -and $_.PSChildName -notmatch '_Classes$' } | ForEach-Object { "HKU:\$($_.PSChildName)\$sub" })
        foreach ($root in $roots | Select-Object -Unique) {
            if (-not (Test-Path -LiteralPath $root)) { continue }
            Get-ChildItem -LiteralPath $root -ErrorAction SilentlyContinue | ForEach-Object {
                try {
                    New-ItemProperty -LiteralPath $_.PSPath -Name "Enabled" -Value 0 -PropertyType DWord -Force | Out-Null
                    New-ItemProperty -LiteralPath $_.PSPath -Name "ShowInActionCenter" -Value 0 -PropertyType DWord -Force | Out-Null
                    New-ItemProperty -LiteralPath $_.PSPath -Name "AllowNotificationSound" -Value 0 -PropertyType DWord -Force | Out-Null
                } catch {}
            }
        }
    } catch { Write-Host "Per-app sender pass skipped: $($_.Exception.Message)" -ForegroundColor DarkYellow }
}
function Keep-NotificationServicesUsable {
    try { Get-Service -Name "WpnUserService*" -ErrorAction SilentlyContinue | Stop-Service -Force -ErrorAction SilentlyContinue } catch {}
    try { sc.exe config WpnService start= auto | Out-Null } catch {}
    try {
        Get-ChildItem "HKLM:\SYSTEM\CurrentControlSet\Services" -ErrorAction SilentlyContinue |
            Where-Object { $_.PSChildName -like "WpnUserService*" } |
            ForEach-Object { try { New-ItemProperty -Path $_.PSPath -Name "Start" -Value 3 -PropertyType DWord -Force | Out-Null } catch {} }
    } catch {}
}
try {
    Write-Host "=== TaC9 Disable Notifications - Soft Only / No Policy Lock ===" -ForegroundColor Cyan
    Write-Host "Disables notifications without hard-disabling notification services or adding managed-by-organization policy locks." -ForegroundColor Yellow

    # Remove older hard notification policies if a previous build set them.
    foreach ($p in @(
        "HKCU:\Software\Policies\Microsoft\Windows\CurrentVersion\PushNotifications",
        "HKLM:\Software\Policies\Microsoft\Windows\CurrentVersion\PushNotifications",
        "HKCU:\Software\Policies\Microsoft\Windows\Explorer",
        "HKLM:\Software\Policies\Microsoft\Windows\Explorer"
    )) {
        Remove-RegValueSoft $p "NoToastApplicationNotification"
        Remove-RegValueSoft $p "DisableNotificationCenter"
    }

    Set-DwordForLoadedUsers "Software\Microsoft\Windows\CurrentVersion\PushNotifications" "ToastEnabled" 0
    Set-DwordForLoadedUsers "Software\Microsoft\Windows\CurrentVersion\Notifications\Settings" "NOC_GLOBAL_SETTING_TOASTS_ENABLED" 0
    Set-DwordForLoadedUsers "Software\Microsoft\Windows\CurrentVersion\Notifications\Settings" "NOC_GLOBAL_SETTING_BADGE_ENABLED" 0
    Set-DwordForLoadedUsers "Software\Microsoft\Windows\CurrentVersion\Notifications\Settings" "NOC_GLOBAL_SETTING_SOUND_ENABLED" 0
    Set-DwordForLoadedUsers "Software\Microsoft\Windows\CurrentVersion\Notifications\Settings" "NOC_GLOBAL_SETTING_ALLOW_CRITICAL_TOASTS_ABOVE_LOCK" 0
    Set-DwordForLoadedUsers "Software\Microsoft\Windows\CurrentVersion\Notifications\Settings" "NOC_GLOBAL_SETTING_ALLOW_TOASTS_ABOVE_LOCK" 0
    Set-DwordForLoadedUsers "Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced" "ShowSyncProviderNotifications" 0
    Set-DwordForLoadedUsers "Software\Microsoft\Windows\CurrentVersion\UserProfileEngagement" "ScoobeSystemSettingEnabled" 0

    $cdmSub = "Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager"
    foreach ($name in @("SubscribedContent-338389Enabled","SubscribedContent-338393Enabled","SubscribedContent-353694Enabled","SubscribedContent-353696Enabled","SubscribedContent-310093Enabled","SubscribedContent-338387Enabled","SubscribedContent-338388Enabled","SystemPaneSuggestionsEnabled","SoftLandingEnabled","RotatingLockScreenOverlayEnabled")) { Set-DwordForLoadedUsers $cdmSub $name 0 }

    Disable-CurrentSenderKeys
    Keep-NotificationServicesUsable
    try { Stop-Process -Name RuntimeBroker,ShellExperienceHost,StartMenuExperienceHost,SystemSettings -Force -ErrorAction SilentlyContinue } catch {}

    Write-Host "Notifications soft-disabled. Services remain usable and no policy lock was left behind." -ForegroundColor Green
} catch {
    Write-Host "SCRIPT ERROR:" -ForegroundColor Red
    Write-Host ($_ | Out-String) -ForegroundColor Red
    exit 1
} finally { Stop-TaC9Log }
