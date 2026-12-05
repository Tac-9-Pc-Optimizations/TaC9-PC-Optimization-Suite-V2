. "$PSScriptRoot\_Common.ps1"
Start-TaC9Log "22_Privacy_Activity_Location_ConsumerFeatures"
Assert-Admin

Write-Host "=== TaC-_-9s Privacy / Activity / Location / Consumer Features ===" -ForegroundColor Cyan
Write-Host "Disables activity history, ad/tracking personalization, consumer app suggestions, location tracking, and PowerShell telemetry." -ForegroundColor Yellow

function Set-TaC9DwordSafe {
    param([string]$Path,[string]$Name,[int64]$Value)
    try { Set-Dword $Path $Name $Value } catch { Write-Host "WARN: $Path\$Name - $($_.Exception.Message)" -ForegroundColor DarkYellow }
}
function Set-TaC9StringSafe {
    param([string]$Path,[string]$Name,[string]$Value)
    try { Set-StringValue $Path $Name $Value } catch { Write-Host "WARN: $Path\$Name - $($_.Exception.Message)" -ForegroundColor DarkYellow }
}
function Disable-TaC9ServiceHard {
    param([string]$Name)
    try {
        $svc = Get-Service -Name $Name -ErrorAction SilentlyContinue
        if ($svc) {
            Stop-Service -Name $Name -Force -ErrorAction SilentlyContinue
            Set-Service -Name $Name -StartupType Disabled -ErrorAction SilentlyContinue
            Write-Host "SERVICE DISABLED: $Name" -ForegroundColor DarkGreen
        } else { Write-Host "SERVICE NOT FOUND: $Name" -ForegroundColor DarkGray }
    } catch { Write-Host "WARN: service $Name - $($_.Exception.Message)" -ForegroundColor DarkYellow }
}

# Activity History - Disable
Set-TaC9DwordSafe "HKLM:\SOFTWARE\Policies\Microsoft\Windows\System" "EnableActivityFeed" 0
Set-TaC9DwordSafe "HKLM:\SOFTWARE\Policies\Microsoft\Windows\System" "PublishUserActivities" 0
Set-TaC9DwordSafe "HKLM:\SOFTWARE\Policies\Microsoft\Windows\System" "UploadUserActivities" 0

# Consumer Features - Disable
Set-TaC9DwordSafe "HKLM:\SOFTWARE\Policies\Microsoft\Windows\CloudContent" "DisableWindowsConsumerFeatures" 1

# Keep Windows Search local and suppress Microsoft Store/web recommendations.
# These policies do not disable the Microsoft Store, Store licensing, or app updates.
Set-TaC9DwordSafe "HKCU:\SOFTWARE\Policies\Microsoft\Windows\Explorer" "DisableSearchBoxSuggestions" 1
Set-TaC9DwordSafe "HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Search" "ConnectedSearchUseWeb" 0
Set-TaC9DwordSafe "HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Search" "DisableWebSearch" 1
Set-TaC9DwordSafe "HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Search" "EnableDynamicContentInWSB" 0
Write-Host "Windows Search Store/web suggestions disabled; Microsoft Store access is preserved." -ForegroundColor DarkGreen

# Location Tracking - Disable
Disable-TaC9ServiceHard "lfsvc"
Set-TaC9StringSafe "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore\location" "Value" "Deny"
Set-TaC9DwordSafe "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Sensor\Overrides\{BFA794E4-F964-4FDB-90F6-51056BFE4B44}" "SensorPermissionState" 0
Set-TaC9DwordSafe "HKLM:\SYSTEM\Maps" "AutoUpdateEnabled" 0

# PowerShell 7 Telemetry - Disable
try {
    [Environment]::SetEnvironmentVariable('POWERSHELL_TELEMETRY_OPTOUT', '1', 'Machine')
    Write-Host "PowerShell telemetry opt-out set." -ForegroundColor DarkGreen
} catch { Write-Host "WARN: PowerShell telemetry opt-out failed: $($_.Exception.Message)" -ForegroundColor DarkYellow }

# Telemetry / Advertising / personalization cleanup
Set-TaC9DwordSafe "HKCU:\Software\Microsoft\Windows\CurrentVersion\AdvertisingInfo" "Enabled" 0
Set-TaC9DwordSafe "HKCU:\Software\Microsoft\Windows\CurrentVersion\Privacy" "TailoredExperiencesWithDiagnosticDataEnabled" 0
Set-TaC9DwordSafe "HKCU:\Software\Microsoft\Speech_OneCore\Settings\OnlineSpeechPrivacy" "HasAccepted" 0
Set-TaC9DwordSafe "HKCU:\Software\Microsoft\Input\TIPC" "Enabled" 0
Set-TaC9DwordSafe "HKCU:\Software\Microsoft\InputPersonalization" "RestrictImplicitInkCollection" 1
Set-TaC9DwordSafe "HKCU:\Software\Microsoft\InputPersonalization" "RestrictImplicitTextCollection" 1
Set-TaC9DwordSafe "HKCU:\Software\Microsoft\InputPersonalization\TrainedDataStore" "HarvestContacts" 0
Set-TaC9DwordSafe "HKCU:\Software\Microsoft\Personalization\Settings" "AcceptedPrivacyPolicy" 0
Set-TaC9DwordSafe "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\DataCollection" "AllowTelemetry" 0
Set-TaC9DwordSafe "HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced" "Start_TrackProgs" 0
Set-TaC9DwordSafe "HKLM:\SOFTWARE\Policies\Microsoft\Windows\System" "PublishUserActivities" 0
Set-TaC9DwordSafe "HKCU:\Software\Microsoft\Siuf\Rules" "NumberOfSIUFInPeriod" 0
try { Remove-ItemProperty -Path "HKCU:\Software\Microsoft\Siuf\Rules" -Name "PeriodInNanoSeconds" -ErrorAction SilentlyContinue } catch {}

try { Set-MpPreference -SubmitSamplesConsent 2 -ErrorAction SilentlyContinue; Write-Host "Defender sample submission set to prompt/never auto-submit where supported." -ForegroundColor DarkGreen } catch { Write-Host "WARN: Defender sample submission setting skipped: $($_.Exception.Message)" -ForegroundColor DarkYellow }
Disable-TaC9ServiceHard "DiagTrack"
Disable-TaC9ServiceHard "WerSvc"
try { Disable-TaC9ServiceHard "wermgr" } catch {}

Write-Host "Privacy / activity / location tweak finished. Reboot or sign out for all policy changes." -ForegroundColor Green
Stop-TaC9Log
