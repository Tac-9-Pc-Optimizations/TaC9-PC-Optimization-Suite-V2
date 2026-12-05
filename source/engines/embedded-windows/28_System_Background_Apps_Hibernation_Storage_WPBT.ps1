. "$PSScriptRoot\_Common.ps1"
Start-TaC9Log "28_System_Background_Apps_Hibernation_Storage_WPBT"
Assert-Admin

Write-Host "=== TaC-_-9s System Power / Storage Tweaks ===" -ForegroundColor Cyan
Write-Host "Disables hibernation, Storage Sense auto-clean, and WPBT execution while preserving Store background access." -ForegroundColor Yellow

function Set-TaC9DwordSafe { param([string]$Path,[string]$Name,[int64]$Value) try { Set-Dword $Path $Name $Value } catch { Write-Host "WARN: $Path\$Name - $($_.Exception.Message)" -ForegroundColor DarkYellow } }

# Hibernation - Disable
Set-TaC9DwordSafe "HKLM:\System\CurrentControlSet\Control\Session Manager\Power" "HibernateEnabled" 0
Set-TaC9DwordSafe "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\FlyoutMenuSettings" "ShowHibernateOption" 0
try { powercfg.exe /hibernate off | Out-Host; Write-Host "Hibernation disabled." -ForegroundColor DarkGreen } catch { Write-Host "WARN: hibernation command skipped: $($_.Exception.Message)" -ForegroundColor DarkYellow }

# Preserve Store downloads, licensing, and account flows in the background.
try {
    Remove-ItemProperty -LiteralPath "HKCU:\Software\Microsoft\Windows\CurrentVersion\BackgroundAccessApplications" -Name "GlobalUserDisabled" -Force -ErrorAction SilentlyContinue
    Write-Host "Store/background app access preserved." -ForegroundColor DarkGreen
} catch { Write-Host "WARN: Store background access repair skipped: $($_.Exception.Message)" -ForegroundColor DarkYellow }

# Storage Sense - Disable
Set-TaC9DwordSafe "HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\StorageSense\Parameters\StoragePolicy" "01" 0

# WPBT - Disable
Set-TaC9DwordSafe "HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager" "DisableWpbtExecution" 1

Write-Host "System power/storage tweaks applied. Store background access was preserved. Reboot recommended." -ForegroundColor Green
Stop-TaC9Log
