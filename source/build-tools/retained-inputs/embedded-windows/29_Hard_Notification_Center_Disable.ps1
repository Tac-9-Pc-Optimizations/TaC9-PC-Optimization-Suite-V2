. "$PSScriptRoot\_Common.ps1"
Start-TaC9Log "29_Hard_Notification_Center_Disable"
Assert-Admin

Write-Host "=== TaC-_-9s Hard Disable Notification Center ===" -ForegroundColor Cyan
Write-Host "Disables Windows Notification Center and toast notifications by policy/user registry." -ForegroundColor Yellow
Write-Host "Use the existing soft Disable Notifications card first if you want easier reversibility." -ForegroundColor DarkYellow

function Set-TaC9DwordSafe { param([string]$Path,[string]$Name,[int64]$Value) try { Set-Dword $Path $Name $Value } catch { Write-Host "WARN: $Path\$Name - $($_.Exception.Message)" -ForegroundColor DarkYellow } }
Set-TaC9DwordSafe "HKCU:\Software\Policies\Microsoft\Windows\Explorer" "DisableNotificationCenter" 1
Set-TaC9DwordSafe "HKCU:\Software\Microsoft\Windows\CurrentVersion\PushNotifications" "ToastEnabled" 0

Write-Host "Hard notification center disable applied. Sign out/reboot recommended." -ForegroundColor Green
Stop-TaC9Log
