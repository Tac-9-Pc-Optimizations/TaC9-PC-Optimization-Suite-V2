# Local connection inventory, bounded latency samples and an optional Teredo client setting.
# Loading this module does not send traffic or change Windows.
function Get-TaC9GamingRoute {
    $route=@(Find-NetRoute -RemoteIPAddress '1.1.1.1' -ErrorAction Stop | Where-Object { $_.CimClass.CimClassName -eq 'MSFT_NetRoute' }) | Select-Object -First 1
    if (!$route) { throw 'Windows has no IPv4 route to the Internet test endpoint.' }
    $networkName=''
    try { $networkName=[string](Get-NetConnectionProfile -InterfaceIndex $route.InterfaceIndex -ErrorAction Stop | Select-Object -First 1).Name } catch {}
    [pscustomobject]@{ alias=[string]$route.InterfaceAlias; index=[int]$route.InterfaceIndex; gateway=[string]$route.NextHop; network=$networkName }
}

function Get-TaC9GamingTeredoStatus {
    $backupPath='HKLM:\SOFTWARE\TaC9\GamingNetwork'
    $type='Unknown'; $persistent='Unknown'; $state='Unknown'; $helper='Unknown'; $mask=$null; $policy=$false; $saved=$false
    $canEnable=$false; $canRestore=$false
    try {
        $managed=Get-TaC9RpsRegistry 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\TCPIP\v6Transition' 'Teredo_State'
        $policy=[bool]$managed.Exists
        $disabled=Get-TaC9RpsRegistry 'HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip6\Parameters' 'DisabledComponents'
        $mask=if ($disabled.Exists) { [int64]$disabled.Value } else { 0 }
        $backup=Get-TaC9RpsRegistry $backupPath 'TeredoOriginalType'
        if ($backup.Exists -and ($backup.Kind -ne 'String' -or $backup.Value -cne 'Disabled')) { throw 'The saved Teredo mode could not be verified.' }
        $saved=$backup.Exists
        $helper=[string](Get-Service -Name iphlpsvc -ErrorAction Stop).Status
        $persistent=[string](Get-NetTeredoConfiguration -PolicyStore PersistentStore -ErrorAction Stop).Type
        $type=[string](Get-NetTeredoConfiguration -PolicyStore ActiveStore -ErrorAction Stop).Type
        $live=Get-NetTeredoState -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($live -and $null -ne $live.State) { $state=[string]$live.State } else { $state='No active tunnel reported' }
        $canRestore=$saved -and !$policy -and $persistent -in @('Client','Disabled')
        if ($policy) { $reason='An organization policy controls Teredo on this PC.' }
        elseif (($mask -band 9) -ne 0) { $reason='Windows is configured to disable IPv6 tunnels or Teredo. If you applied full IPv6 disablement in Personal Settings, restore that setting and restart before enabling Teredo.' }
        elseif ($helper -ne 'Running') { $reason='The Windows IP Helper service must be running for Teredo.' }
        elseif ($type -eq 'Disabled' -and $persistent -eq 'Disabled') { $reason='Teredo is disabled. Enable client mode only for a game or Xbox feature that requires it.'; $canEnable=$true }
        elseif ($saved -and !$canRestore) { $reason='Teredo configuration changed outside the Suite. Review the current mode before restoring it.' }
        else { $reason='Teredo provides IPv6 tunneling for applications that request it. An idle tunnel can be normal.' }
    } catch { $canEnable=$false; $canRestore=$false; $reason='Windows could not verify Teredo configuration. '+$_.Exception.Message }
    [pscustomobject]@{ type=$type; persistentType=$persistent; state=$state; ipHelper=$helper; disabledComponents=$mask; managed=$policy; canEnable=$canEnable; canRestore=$canRestore; reason=$reason }
}

function Set-TaC9GamingTeredo {
    param([ValidateSet('Enable','Restore')][string]$Mode)
    $lock=Enter-TaC9RpsWriteLock
    try {
        $status=Get-TaC9GamingTeredoStatus
        $backupPath='HKLM:\SOFTWARE\TaC9\GamingNetwork'
        if ($Mode -eq 'Enable') {
            if (!$status.canEnable) { throw $status.reason }
            Set-TaC9RpsRegistry $backupPath 'TeredoOriginalType' ([pscustomobject]@{Exists=$true; Kind='String'; Value='Disabled'})
            $target='Client'
        } else {
            if (!$status.canRestore) { throw 'Windows cannot restore the saved Teredo mode in the current configuration.' }
            $target='Disabled'
        }
        if ($status.persistentType -ne $target) { Set-NetTeredoConfiguration -PolicyStore PersistentStore -Type $target -Confirm:$false -ErrorAction Stop }
        $stored=[string](Get-NetTeredoConfiguration -PolicyStore PersistentStore -ErrorAction Stop).Type
        if ($stored -ne $target) { throw 'Windows did not confirm the saved Teredo mode. The original remains available for recovery.' }
        if ($Mode -eq 'Restore') { Set-TaC9RpsRegistry $backupPath 'TeredoOriginalType' ([pscustomobject]@{Exists=$false; Kind=''; Value=$null}) }
        $active=[string](Get-NetTeredoConfiguration -PolicyStore ActiveStore -ErrorAction Stop).Type
        [pscustomobject]@{success=$true; message="Saved Teredo mode: $stored. Current Windows mode: $active."}
    } finally { $lock.ReleaseMutex(); $lock.Dispose() }
}

function Get-TaC9NicConnection {
    $route=$null; $mtu=$null; $binding='Unknown'; $dns=@(); $rss='Unknown'; $routeNote=''
    try { $route=Get-TaC9GamingRoute } catch { $routeNote=$_.Exception.Message }
    if ($route) {
        try { $mtu=(Get-NetIPInterface -InterfaceIndex $route.index -AddressFamily IPv4 -ErrorAction Stop).NlMtu } catch {}
        try { $binding=if ((Get-NetAdapterBinding -Name ([WildcardPattern]::Escape($route.alias)) -ComponentID ms_tcpip6 -ErrorAction Stop).Enabled) { 'Enabled' } else { 'Disabled' } } catch {}
        try { $dns=@((Get-DnsClientServerAddress -InterfaceIndex $route.index -AddressFamily IPv4 -ErrorAction Stop).ServerAddresses) } catch {}
    }
    try { $rss=[string](Get-NetOffloadGlobalSetting -ErrorAction Stop).ReceiveSideScaling } catch {}
    [pscustomobject]@{route=$route; routeNote=$routeNote; mtu=$mtu; dns=$dns; ipv6Binding=$binding; globalRss=$rss; teredo=(Get-TaC9GamingTeredoStatus)}
}

function Measure-TaC9GamingPath {
    param([Net.IPAddress]$Address,[string]$Label)
    $count=12; $received=0; $sum=[long]0; $variation=[long]0; $pairs=0; $prior=$null; $maximum=$null
    $ping=New-Object Net.NetworkInformation.Ping
    try {
        for ($i=0;$i -lt $count;$i++) {
            $reply=$null
            try { $reply=$ping.Send($Address,700) } catch [Net.NetworkInformation.PingException] {}
            if ($reply -and $reply.Status -eq [Net.NetworkInformation.IPStatus]::Success) {
                $ms=[long]$reply.RoundtripTime; $received++; $sum+=$ms
                if ($null -eq $maximum -or $ms -gt $maximum) { $maximum=$ms }
                if ($null -ne $prior) { $variation+=[Math]::Abs($ms-$prior); $pairs++ }
                $prior=$ms
            } else { $prior=$null }
            if ($i -lt $count-1) { Start-Sleep -Milliseconds 150 }
        }
    } finally { $ping.Dispose() }
    [pscustomobject]@{label=$Label; address=$Address.ToString(); sent=$count; received=$received
        averageMs=$(if ($received) { [Math]::Round($sum/[double]$received,1) })
        maxMs=$maximum; jitterMs=$(if ($pairs) { [Math]::Round($variation/[double]$pairs,1) })
        lossPercent=[Math]::Round(100*($count-$received)/[double]$count,1)}
}

function Test-TaC9NicConnection {
    $route=Get-TaC9GamingRoute
    $rows=@()
    $gateway=$null
    if ([Net.IPAddress]::TryParse($route.gateway,[ref]$gateway) -and $gateway.AddressFamily -eq [Net.Sockets.AddressFamily]::InterNetwork -and $gateway.ToString() -ne '0.0.0.0') {
        $rows+=Measure-TaC9GamingPath $gateway 'Gateway'
    }
    $rows+=Measure-TaC9GamingPath ([Net.IPAddress]'1.1.1.1') 'Internet reference'
    $after=Get-TaC9GamingRoute
    if ($after.index -ne $route.index -or $after.gateway -ne $route.gateway -or $after.network -ne $route.network) { throw 'Windows changed routes during the test. Run it again on the current connection.' }
    [pscustomobject]@{route=$route; samples=$rows; measuredAt=[DateTimeOffset]::Now.ToString('o')}
}
