. "$PSScriptRoot\_Common.ps1"
Start-TaC9Log "27_Network_FULL_Disable_IPv6_CAUTION"
Assert-Admin

Write-Host "=== TaC-_-9s Network Advanced: FULL IPv6 Disable - CAUTION ===" -ForegroundColor Red
Write-Host "This fully disables IPv6 bindings and sets DisabledComponents=255. Use only if the user specifically wants IPv6 off." -ForegroundColor Yellow

function Set-TaC9DwordSafe { param([string]$Path,[string]$Name,[int64]$Value) try { Set-Dword $Path $Name $Value } catch { Write-Host "WARN: $Path\$Name - $($_.Exception.Message)" -ForegroundColor DarkYellow } }
Set-TaC9DwordSafe "HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip6\Parameters" "DisabledComponents" 255

try {
    Disable-NetAdapterBinding -Name * -ComponentID ms_tcpip6 -ErrorAction SilentlyContinue
    Write-Host "IPv6 adapter binding disable attempted." -ForegroundColor DarkGreen
} catch { Write-Host "WARN: IPv6 binding disable skipped: $($_.Exception.Message)" -ForegroundColor DarkYellow }

Write-Host "Full IPv6 disable applied. Reboot required. If anything breaks, re-enable IPv6 from adapter properties or run a restore point." -ForegroundColor Green
Stop-TaC9Log
