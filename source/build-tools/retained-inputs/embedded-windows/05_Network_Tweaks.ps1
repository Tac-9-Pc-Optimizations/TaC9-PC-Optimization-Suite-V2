. "$PSScriptRoot\_Common.ps1"
Start-TaC9Log "05_Network_Tweaks"
Assert-Admin

try {
    Write-Host "Applying connection-preserving TCP defaults..." -ForegroundColor Cyan

    $tcpCommands = @(
        @('int', 'tcp', 'set', 'global', 'autotuninglevel=normal'),
        @('int', 'tcp', 'set', 'global', 'rss=enabled')
    )
    foreach ($arguments in $tcpCommands) {
        & netsh.exe @arguments | Out-Host
        if ($LASTEXITCODE -ne 0) {
            throw "netsh.exe $($arguments -join ' ') returned exit code $LASTEXITCODE."
        }
    }

    Write-Host "Preserved DHCP leases, DNS, IP/Winsock, adapters, routes, VPNs, firewall, SMB, and weak-host settings." -ForegroundColor DarkGray
    Write-Host "Connection-preserving network defaults applied. No restart is required." -ForegroundColor Green
} catch {
    Write-Host "SCRIPT ERROR:" -ForegroundColor Red
    Write-Host ($_ | Out-String) -ForegroundColor Red
} finally {
    Stop-TaC9Log
}
