. "$PSScriptRoot\_Common.ps1"
Start-TaC9Log "34_Network_DualPC_VPN_Safe_Repair_SOLO"
Assert-Admin

function Show-TaC9NetworkMessage {
    param([string]$Title, [string]$Message, [System.Windows.Forms.MessageBoxIcon]$Icon)
    $owner = New-Object System.Windows.Forms.Form
    try {
        $owner.ShowInTaskbar = $false
        $owner.StartPosition = [System.Windows.Forms.FormStartPosition]::CenterScreen
        $owner.Size = New-Object System.Drawing.Size(1, 1)
        $owner.Opacity = 0
        $owner.TopMost = $true
        $owner.Show()
        $owner.Activate()
        $owner.BringToFront()
        [System.Windows.Forms.MessageBox]::Show(
            $owner, $Message, $Title,
            [System.Windows.Forms.MessageBoxButtons]::OK,
            $Icon) | Out-Null
    } finally {
        try { $owner.Close(); $owner.Dispose() } catch {}
    }
}

try {
    Add-Type -AssemblyName System.Windows.Forms -ErrorAction SilentlyContinue
    Add-Type -AssemblyName System.Drawing -ErrorAction SilentlyContinue
    Write-Host "=== TaC9 Network Repair - Dual-PC / VPN Safe ===" -ForegroundColor Cyan
    Write-Host "This only clears DNS and ARP cache. It does not reset Winsock, TCP/IP, firewall rules, proxy, VPN adapters, or IP leases." -ForegroundColor Yellow

    try { ipconfig /flushdns | Out-Host } catch { Write-Host "DNS flush warning: $($_.Exception.Message)" -ForegroundColor Yellow }
    try { Clear-DnsClientCache -ErrorAction SilentlyContinue } catch { Write-Host "DNS client cache warning: $($_.Exception.Message)" -ForegroundColor Yellow }
    try { arp -d * | Out-Host } catch { Write-Host "ARP clear warning: $($_.Exception.Message)" -ForegroundColor Yellow }

    Write-Host "Dual-PC / VPN safe network repair finished." -ForegroundColor Green
    Show-TaC9NetworkMessage -Title 'TaC9 Network Repair - Safe' -Message "Dual-PC / VPN safe network repair finished.`r`n`r`nThis only cleared DNS and ARP cache. It did not reset VPN adapters, firewall rules, Winsock, TCP/IP, proxy, or IP settings." -Icon Information
} catch {
    Write-Host "Safe network repair failed: $($_.Exception.Message)" -ForegroundColor Red
    try { Show-TaC9NetworkMessage -Title 'TaC9 Network Repair Error' -Message "Safe network repair failed:`r`n`r`n$($_.Exception.Message)" -Icon Error } catch {}
    exit 1
} finally {
    Stop-TaC9Log
}