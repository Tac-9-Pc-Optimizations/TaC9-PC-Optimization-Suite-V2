. "$PSScriptRoot\_Common.ps1"
Start-TaC9Log "37_Network_Full_Reset_SOLO"
Assert-Admin

try {
    Add-Type -AssemblyName System.Windows.Forms -ErrorAction SilentlyContinue
    $msg = "Run FULL Network Reset?`r`n`r`nThis is stronger than the Dual-PC / VPN Safe repair.`r`n`r`nIt can temporarily disconnect the internet and may affect VPN adapters, static IP/custom DNS, work/school network settings, remote sessions, and dual-PC streaming network setups until Windows is restarted/reconfigured.`r`n`r`nIt does NOT reset Windows Firewall rules in TaC9 user-safe mode, so OBS/Discord/COD/Steam/NDI allow rules are preserved.`r`n`r`nOnly run this if internet, launchers, party chat, downloads, or network stack behavior is actually broken.`r`n`r`nContinue?"
    $answer = [System.Windows.Forms.MessageBox]::Show($msg, "TaC9 Full Network Reset Warning", [System.Windows.Forms.MessageBoxButtons]::YesNo, [System.Windows.Forms.MessageBoxIcon]::Warning)
    if ($answer -ne [System.Windows.Forms.DialogResult]::Yes) {
        Write-Host "Full network reset cancelled by user." -ForegroundColor Yellow
        Stop-TaC9Log
        exit 0
    }

    Write-Host "=== TaC9 Network Reset - Full Repair ===" -ForegroundColor Cyan
    Write-Host "User-safe full repair: DNS/ARP, IP lease, Winsock, TCP/IP, IPv4/IPv6, and WinHTTP proxy reset. Firewall reset is intentionally skipped." -ForegroundColor Yellow

    try { ipconfig /flushdns | Out-Host } catch {}
    try { Clear-DnsClientCache -ErrorAction SilentlyContinue } catch {}
    try { arp -d * | Out-Host } catch {}

    try { ipconfig /release | Out-Host } catch { Write-Host "IP release warning: $($_.Exception.Message)" -ForegroundColor Yellow }
    try { ipconfig /renew | Out-Host } catch { Write-Host "IP renew warning: $($_.Exception.Message)" -ForegroundColor Yellow }

    try { netsh winsock reset | Out-Host } catch {}
    try { netsh int tcp reset | Out-Host } catch {}
    try { netsh int ip reset | Out-Host } catch {}
    try { netsh interface ipv4 reset | Out-Host } catch {}
    try { netsh interface ipv6 reset | Out-Host } catch {}
    try { netsh winhttp reset proxy | Out-Host } catch {}

    Write-Host "SKIP: netsh advfirewall reset - TaC9 user-safe mode preserves OBS/Discord/COD/Steam/NDI firewall allow rules." -ForegroundColor Yellow

    Write-Host "Full network reset finished. Restart is required." -ForegroundColor Green
    try {
        [System.Windows.Forms.MessageBox]::Show("Full network reset finished.`r`n`r`nRestart the PC for all changes to apply.`r`n`r`nIf this PC uses VPN, static IP, custom DNS, or dual-PC streaming, verify those settings after reboot.", "TaC9 Network Reset - Full Repair", "OK", "Information") | Out-Null
    } catch {}
} catch {
    Write-Host "Full network reset failed: $($_.Exception.Message)" -ForegroundColor Red
    try { [System.Windows.Forms.MessageBox]::Show("Full network reset failed:`r`n`r`n$($_.Exception.Message)", "TaC9 Network Reset Error", "OK", "Error") | Out-Null } catch {}
    exit 1
} finally {
    Stop-TaC9Log
}
