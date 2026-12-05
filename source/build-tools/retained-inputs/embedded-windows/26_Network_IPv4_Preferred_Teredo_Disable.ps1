. "$PSScriptRoot\_Common.ps1"
Start-TaC9Log "26_Network_IPv4_Preferred_Teredo_Disable"
Assert-Admin

Write-Host "=== TaC-_-9s Network Advanced: Prefer IPv4 + Disable Teredo ===" -ForegroundColor Cyan
Write-Host "Sets IPv4 preference for dual-stack networks and disables Teredo tunneling. Does not fully disable IPv6 bindings." -ForegroundColor Yellow

function Set-TaC9DwordSafe { param([string]$Path,[string]$Name,[int64]$Value) try { Set-Dword $Path $Name $Value } catch { Write-Host "WARN: $Path\$Name - $($_.Exception.Message)" -ForegroundColor DarkYellow } }

# Prefer IPv4 over IPv6 without fully disabling IPv6.
Set-TaC9DwordSafe "HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip6\Parameters" "DisabledComponents" 32

try {
    netsh interface teredo set state disabled | Out-Host
    Write-Host "Teredo disabled." -ForegroundColor DarkGreen
} catch { Write-Host "WARN: Teredo disable skipped: $($_.Exception.Message)" -ForegroundColor DarkYellow }

Write-Host "Network advanced IPv4/Teredo tweak finished. Reboot recommended." -ForegroundColor Green
Stop-TaC9Log
