. "$PSScriptRoot\_Common.ps1"
Start-TaC9Log "30_RDP_Unsigned_File_Warnings_Disable_CAUTION"
Assert-Admin

Write-Host "=== TaC-_-9s RDP Unsigned File Warnings Disable - CAUTION ===" -ForegroundColor Red
Write-Host "Disables unsigned RDP file warning prompts. Only use if the user understands the security tradeoff." -ForegroundColor Yellow

function Set-TaC9DwordSafe { param([string]$Path,[string]$Name,[int64]$Value) try { Set-Dword $Path $Name $Value } catch { Write-Host "WARN: $Path\$Name - $($_.Exception.Message)" -ForegroundColor DarkYellow } }
Set-TaC9DwordSafe "HKLM:\SOFTWARE\Policies\Microsoft\Windows NT\Terminal Services\Client" "RedirectionWarningDialogVersion" 1
Set-TaC9DwordSafe "HKCU:\SOFTWARE\Microsoft\Terminal Server Client" "RdpLaunchConsentAccepted" 1

Write-Host "RDP unsigned file warning policy applied." -ForegroundColor Green
Stop-TaC9Log
