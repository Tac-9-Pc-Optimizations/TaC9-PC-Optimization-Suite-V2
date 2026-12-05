. "$PSScriptRoot\_Common.ps1"
Start-TaC9Log "24_Microsoft_Edge_Debloat"
Assert-Admin

Write-Host "=== TaC-_-9s Microsoft Edge Debloat ===" -ForegroundColor Cyan
Write-Host "Applies Edge policies to reduce popups, recommendations, shopping, rewards, diagnostics, and first-run noise." -ForegroundColor Yellow

function Set-TaC9DwordSafe { param([string]$Path,[string]$Name,[int64]$Value) try { Set-Dword $Path $Name $Value } catch { Write-Host "WARN: $Path\$Name - $($_.Exception.Message)" -ForegroundColor DarkYellow } }
function Set-TaC9StringSafe { param([string]$Path,[string]$Name,[string]$Value) try { Set-StringValue $Path $Name $Value } catch { Write-Host "WARN: $Path\$Name - $($_.Exception.Message)" -ForegroundColor DarkYellow } }

Set-TaC9DwordSafe "HKLM:\SOFTWARE\Policies\Microsoft\EdgeUpdate" "CreateDesktopShortcutDefault" 0
Set-TaC9DwordSafe "HKLM:\SOFTWARE\Policies\Microsoft\Edge" "PersonalizationReportingEnabled" 0
Set-TaC9StringSafe "HKLM:\SOFTWARE\Policies\Microsoft\Edge\ExtensionInstallBlocklist" "1" "ofefcgjbeghpigppfmkologfjadafddi"
Set-TaC9DwordSafe "HKLM:\SOFTWARE\Policies\Microsoft\Edge" "ShowRecommendationsEnabled" 0
Set-TaC9DwordSafe "HKLM:\SOFTWARE\Policies\Microsoft\Edge" "HideFirstRunExperience" 1
Set-TaC9DwordSafe "HKLM:\SOFTWARE\Policies\Microsoft\Edge" "UserFeedbackAllowed" 0
Set-TaC9DwordSafe "HKLM:\SOFTWARE\Policies\Microsoft\Edge" "ConfigureDoNotTrack" 1
Set-TaC9DwordSafe "HKLM:\SOFTWARE\Policies\Microsoft\Edge" "AlternateErrorPagesEnabled" 0
Set-TaC9DwordSafe "HKLM:\SOFTWARE\Policies\Microsoft\Edge" "EdgeCollectionsEnabled" 0
Set-TaC9DwordSafe "HKLM:\SOFTWARE\Policies\Microsoft\Edge" "EdgeShoppingAssistantEnabled" 0
Set-TaC9DwordSafe "HKLM:\SOFTWARE\Policies\Microsoft\Edge" "MicrosoftEdgeInsiderPromotionEnabled" 0
Set-TaC9DwordSafe "HKLM:\SOFTWARE\Policies\Microsoft\Edge" "ShowMicrosoftRewards" 0
Set-TaC9DwordSafe "HKLM:\SOFTWARE\Policies\Microsoft\Edge" "WebWidgetAllowed" 0
Set-TaC9DwordSafe "HKLM:\SOFTWARE\Policies\Microsoft\Edge" "DiagnosticData" 0
Set-TaC9DwordSafe "HKLM:\SOFTWARE\Policies\Microsoft\Edge" "EdgeAssetDeliveryServiceEnabled" 0
Set-TaC9DwordSafe "HKLM:\SOFTWARE\Policies\Microsoft\Edge" "WalletDonationEnabled" 0
Set-TaC9DwordSafe "HKLM:\SOFTWARE\Policies\Microsoft\Edge" "DefaultBrowserSettingsCampaignEnabled" 0

Write-Host "Microsoft Edge debloat policies applied. Close and reopen Edge." -ForegroundColor Green
Stop-TaC9Log
