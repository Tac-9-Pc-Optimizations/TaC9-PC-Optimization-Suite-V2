. "$PSScriptRoot\_Common.ps1"
Start-TaC9Log "12_Background_Noise_Reduction"
Assert-Admin

try {
    Write-Host "=== TaC9 Background Noise Reduction ===" -ForegroundColor Cyan
    Write-Host "Reduces Windows suggestions and background UI noise without changing Performance Options or Startup Apps." -ForegroundColor Yellow

    # Content/ads/suggestions noise reduction.
    Set-Dword "HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager" "SubscribedContent-338388Enabled" 0
    Set-Dword "HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager" "SubscribedContent-338389Enabled" 0
    Set-Dword "HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager" "SubscribedContent-338391Enabled" 0
    Set-Dword "HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager" "SubscribedContent-353694Enabled" 0
    Set-Dword "HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager" "SystemPaneSuggestionsEnabled" 0
    Set-Dword "HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced" "ShowSyncProviderNotifications" 0

    # Keep Widgets/news background lower, but do not remove Web Experience here.
    Set-Dword "HKLM:\SOFTWARE\Policies\Microsoft\Dsh" "AllowNewsAndInterests" 0

    Write-Host "Background noise reduction complete. Performance Options and Startup Apps were not changed by this card." -ForegroundColor Green
} catch {
    Write-Host "SCRIPT ERROR:" -ForegroundColor Red
    Write-Host ($_ | Out-String) -ForegroundColor Red
} finally {
    Stop-TaC9Log
}
