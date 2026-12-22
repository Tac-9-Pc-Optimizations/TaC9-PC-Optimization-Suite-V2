#requires -Version 5.1
<#
.SYNOPSIS
    TaC9 MW4: check, repair or undo the UDP 3074 mapping on your home router.
.DESCRIPTION
    Use only on a trusted Private network where you may administer the router.
    Check reads the local game sockets and the gateway. Discovery only refreshes
    a confirmed loopback cache entry and tests discovery. Repair also requests
    UDP 3074 if missing. On WANIPConnection:2 error 501 it can retry once with
    an explicit seven-day lease after verifying absence. A rule can stay open
    after the game closes. Close COD except for Check. Undo requires confirmation.
    Only a single cache refresh can prompt for administrator rights. No firewall,
    service, network priority, startup or IPv6 changes. No scheduled renewal.
    Keep the same Windows account for Undo. A random, non-secret ownership label
    is stored under LocalAppData\TaC9\MW4-NAT only when requesting a mapping.
    Undo removes that mapping, not the game's rules or temporary cache history.
.EXAMPLE
    .\TaC9-MW4-NAT.ps1 -Action Check -NoPause
.EXAMPLE
    .\TaC9-MW4-NAT.ps1 -Action Repair
#>
[CmdletBinding()]
param(
    [ValidateSet('Menu','Check','Repair','Undo','Discovery')][string]$Action = 'Menu',
    [switch]$NoPause
)

function Get-Mw4Link {
    # Local route lookup only. Require one physical home connection, not a VPN route.
    $path = @(Find-NetRoute -RemoteIPAddress '1.1.1.1' -ErrorAction Stop)
    $source = @($path | Where-Object { $_.IPAddress })
    $route = @($path | Where-Object { $_.DestinationPrefix -eq '0.0.0.0/0' })
    if ($source.Count -ne 1 -or $route.Count -ne 1 -or
        $route[0].InterfaceIndex -ne $source[0].InterfaceIndex) {
        throw 'No clear IPv4 default route. Check the connection and any VPN.'
    }
    $index = $source[0].InterfaceIndex
    $adapter = @(Get-NetAdapter -Physical -InterfaceIndex $index -ErrorAction Stop)
    $profiles = @(Get-NetConnectionProfile -InterfaceIndex $index -ErrorAction Stop)
    if ($adapter.Count -ne 1 -or $adapter[0].Status -ne 'Up' -or
        $profiles.Count -ne 1 -or $profiles[0].NetworkCategory -ne 'Private') {
        throw 'Use a connected physical adapter on a trusted Private home network. Do not use this on public Wi-Fi.'
    }
    $ip = [ipaddress]$source[0].IPAddress
    $gateway = [ipaddress]$route[0].NextHop
    foreach ($address in $ip,$gateway) {
        if ($address.ToString() -notmatch '^(10\.|192\.168\.|172\.(1[6-9]|2[0-9]|3[01])\.)') {
            throw 'The PC and gateway must use private home IPv4 addresses.'
        }
    }
    [pscustomobject]@{ Index=$index; Name=$adapter[0].Name; IP=$ip; Gateway=$gateway }
}

function Get-Mw4LoopIndex {
    $loop = @(Get-NetIPAddress -AddressFamily IPv4 -IPAddress '127.0.0.1' -ErrorAction Stop)
    if ($loop.Count -ne 1 -or $loop[0].InterfaceIndex -lt 1) {
        throw 'Could not identify the Windows loopback interface.'
    }
    [uint32]$loop[0].InterfaceIndex
}

function Test-Mw4CacheText([string]$Text) {
    # Require both exact values in the interface- and address-filtered output.
    # Do not depend on the language of the netsh labels.
    return ($Text -match '(?m)^[^:\r\n]+:[ \t]*127\.0\.0\.1[ \t]*\r?$' -and
            $Text -match '(?m)^[^:\r\n]+:[ \t]*239\.255\.255\.250[ \t]*\r?$')
}

function Test-Mw4LoopCache([uint32]$Index) {
    $netsh = Join-Path ([Environment]::SystemDirectory) 'netsh.exe'
    $lines = & $netsh interface ipv4 show destinationcache "interface=$Index" address=239.255.255.250
    if ($LASTEXITCODE -ne 0) { return $false }
    Test-Mw4CacheText ($lines -join [Environment]::NewLine)
}

function New-Mw4Socket {
    [Net.Sockets.UdpClient]::new([Net.Sockets.AddressFamily]::InterNetwork)
}

function Get-Mw4DiscoverySource {
    # Connect selects the source locally. Never use this connected socket for replies.
    $udp = New-Mw4Socket
    try {
        $udp.Connect([ipaddress]'239.255.255.250',1900)
        $udp.Client.LocalEndPoint.Address.ToString()
    } finally { $udp.Dispose() }
}

function Assert-Mw4Closed {
    if (Get-Process -Name cod -ErrorAction SilentlyContinue) {
        throw 'Quit Call of Duty completely, then run this file again.'
    }
}

function Clear-Mw4LoopCache([uint32]$Index) {
    if ($Index -lt 1) { throw 'Invalid interface. Stopping.' }
    # Elevate only this one fixed command, never the script or a downloaded file.
    $netsh = Join-Path ([Environment]::SystemDirectory) 'netsh.exe'
    $arguments = "interface ipv4 delete destinationcache interface=$Index address=239.255.255.250"
    $job = Start-Process -FilePath $netsh -ArgumentList $arguments -Verb RunAs -WindowStyle Hidden -PassThru -Wait -ErrorAction Stop
    if ($job.ExitCode -ne 0) { throw 'Windows could not clear the single cache entry. No broader reset was attempted.' }
}

function Assert-Mw4Link($Link) {
    $now = Get-Mw4Link
    if ($now.Index -ne $Link.Index -or -not $now.IP.Equals($Link.IP) -or
        -not $now.Gateway.Equals($Link.Gateway)) {
        throw 'The network changed. Stop and start again on the original home connection.'
    }
}

function Get-Mw4Peer($Link) {
    # A different router can have the same private IP if the PC roams.
    $peer = @(Get-NetNeighbor -InterfaceIndex $Link.Index -AddressFamily IPv4 -IPAddress $Link.Gateway.ToString() -ErrorAction Stop)
    if ($peer.Count -ne 1 -or $peer[0].State -in 'Incomplete','Unreachable') {
        throw 'Cannot confirm the home router. Reconnect and retry.'
    }
    $address = $peer[0].LinkLayerAddress -replace '[-:]',''
    if ($address -notmatch '^[0-9a-f]{12}$' -or $address -in '000000000000','FFFFFFFFFFFF') {
        throw 'Cannot confirm the home router on this adapter.'
    }
    return $address
}

function Repair-Mw4Discovery($Link) {
    $index = Get-Mw4LoopIndex
    $cached = Test-Mw4LoopCache $index
    $source = Get-Mw4DiscoverySource
    if ($source -eq '127.0.0.1' -and $cached) {
        Write-Host 'Windows selected loopback instead of your home adapter.' -ForegroundColor Yellow
        Assert-Mw4Link $Link
        Assert-Mw4Closed
        if ((Get-Mw4LoopIndex) -ne $index -or -not (Test-Mw4LoopCache $index) -or
            (Get-Mw4DiscoverySource) -ne '127.0.0.1') {
            throw 'Discovery changed while checking. Nothing cleared. Run again.'
        }
        Clear-Mw4LoopCache $index
        Write-Host 'Windows accepted the cache refresh. Rechecking...'
        $source = Get-Mw4DiscoverySource
    } else {
        Write-Host 'No confirmed loopback problem. Nothing cleared.'
    }
    if ($source -eq '127.0.0.1') {
        Write-Host 'Automatic discovery still selects loopback. Trying the home adapter directly.' -ForegroundColor Yellow
        return $false
    } elseif ($source -ne $Link.IP.ToString()) {
        throw 'Discovery selected a different adapter. Check for a VPN or competing connection.'
    } else {
        Write-Host 'Windows selects the home adapter for discovery.'
        return $true
    }
}

function Assert-Mw4Url([uri]$Url, [ipaddress]$Gateway, [uri]$Origin) {
    if (-not $Url -or -not $Url.IsAbsoluteUri -or $Url.Scheme -ne 'http' -or
        $Url.Host -ne $Gateway.ToString() -or $Url.UserInfo -or $Url.Fragment -or
        ($Url.Port -ne 80 -and $Url.Port -lt 1024) -or
        ($Origin -and $Url.Authority -ne $Origin.Authority)) {
        throw 'The advertised UPnP address is not a permitted local gateway endpoint.'
    }
}

function Find-Mw4Descriptor($Link, [switch]$Automatic) {
    $udp = New-Mw4Socket
    try {
        if (-not $Automatic) {
            $udp.Client.Bind([Net.IPEndPoint]::new($Link.IP,0))
            $udp.Client.SetSocketOption([Net.Sockets.SocketOptionLevel]::IP,
                [Net.Sockets.SocketOptionName]::MulticastInterface,$Link.IP.GetAddressBytes())
        }
        $udp.Client.SetSocketOption([Net.Sockets.SocketOptionLevel]::IP,
            [Net.Sockets.SocketOptionName]::MulticastTimeToLive, [int]1)
        $targets = @('service:WANIPConnection:1','service:WANPPPConnection:1','device:InternetGatewayDevice:1')
        foreach ($target in $targets) {
            $message = @('M-SEARCH * HTTP/1.1','HOST: 239.255.255.250:1900','MAN: "ssdp:discover"',
                'MX: 1',"ST: urn:schemas-upnp-org:$target",'','') -join [Environment]::NewLine
            $bytes = [Text.Encoding]::ASCII.GetBytes($message)
            $null = $udp.Send($bytes,$bytes.Length,'239.255.255.250',1900)
            $timer = [Diagnostics.Stopwatch]::StartNew()
            while ($timer.ElapsedMilliseconds -lt 1600) {
                if (-not $udp.Client.Poll(100000,[Net.Sockets.SelectMode]::SelectRead)) { continue }
                $peer = [Net.IPEndPoint]::new([IPAddress]::Any,0)
                $raw = $udp.Receive([ref]$peer)
                if (-not $peer.Address.Equals($Link.Gateway)) { continue }
                $reply = [Text.Encoding]::ASCII.GetString($raw)
                if ($reply -match '^HTTP/1\.[01] 200\b' -and
                    $reply -match '(?im)^ST:\s*urn:schemas-upnp-org:(service:WAN(IP|PPP)Connection|device:InternetGatewayDevice):\d+\s*$' -and
                    $reply -match '(?im)^LOCATION:[ \t]*(http://[^\s]+)[ \t]*\r?$') {
                    $url = [uri]$Matches[1]
                    Assert-Mw4Url $url $Link.Gateway
                    return $url
                }
            }
        }
    } finally { $udp.Dispose() }
}

function Read-Mw4Xml([byte[]]$Data) {
    if ($Data.Length -gt 524288) { throw 'Oversized gateway response.' }
    $options = [Xml.XmlReaderSettings]::new()
    $options.DtdProcessing = [Xml.DtdProcessing]::Prohibit
    $options.XmlResolver = $null
    $stream = [IO.MemoryStream]::new($Data,$false)
    $reader = [Xml.XmlReader]::Create($stream,$options)
    try {
        $doc = [Xml.XmlDocument]::new()
        $doc.XmlResolver = $null
        $doc.Load($reader)
        return $doc
    } finally { $reader.Dispose(); $stream.Dispose() }
}

function Invoke-Mw4Http($Client, [uri]$Url, [string]$SoapAction, [string]$Body) {
    $method = if ($SoapAction) { [Net.Http.HttpMethod]::Post } else { [Net.Http.HttpMethod]::Get }
    $request = [Net.Http.HttpRequestMessage]::new($method,$Url)
    $response = $null
    try {
        if ($SoapAction) {
            $request.Headers.Add('SOAPAction',('"' + $SoapAction + '"'))
            $request.Content = [Net.Http.StringContent]::new($Body,[Text.Encoding]::UTF8,'text/xml')
        }
        $response = $Client.SendAsync($request).GetAwaiter().GetResult()
        $status = [int]$response.StatusCode
        if ($status -notin 200,500) { throw "The gateway returned HTTP $status. Redirects are not followed." }
        $data = $response.Content.ReadAsByteArrayAsync().GetAwaiter().GetResult()
        [pscustomobject]@{ Status=$status; Xml=(Read-Mw4Xml $data) }
    } finally {
        if ($response) { $response.Dispose() }
        $request.Dispose()
    }
}

function Get-Mw4Service($Client, $Link, [uri]$Descriptor, [switch]$All) {
    Assert-Mw4Url $Descriptor $Link.Gateway
    $answer = Invoke-Mw4Http $Client $Descriptor
    if ($answer.Status -ne 200) { throw 'Cannot load the gateway description.' }
    $base = $Descriptor
    $urlBase = $answer.Xml.SelectSingleNode("/*[local-name()='root']/*[local-name()='URLBase']")
    if ($urlBase -and $urlBase.InnerText.Trim()) {
        $base = [uri]$urlBase.InnerText.Trim()
        Assert-Mw4Url $base $Link.Gateway $Descriptor
    }
    $services = $answer.Xml.SelectNodes("//*[local-name()='serviceList']/*[local-name()='service']")
    $found = $false
    foreach ($kind in 'WANIPConnection:2','WANIPConnection:1','WANPPPConnection:1') {
        $urn = "urn:schemas-upnp-org:service:$kind"
        $candidates = @($services | Where-Object { ([string]$_.serviceType).Trim() -ceq $urn })
        if (-not $candidates.Count) { continue }
        if ($candidates.Count -ne 1 -or -not ([string]$candidates[0].controlURL).Trim()) {
            throw 'The gateway did not advertise a unique WAN control endpoint.'
        }
        $url = [uri]::new($base,([string]$candidates[0].controlURL).Trim())
        Assert-Mw4Url $url $Link.Gateway $Descriptor
        $found = $true
        [pscustomobject]@{ Client=$Client; Link=$Link; Url=$url; Urn=$urn; Kind=$kind }
        if (-not $All) { return }
    }
    if (-not $found) { throw 'The gateway does not advertise a supported WAN IP or PPP service.' }
}

function Invoke-Mw4Port($Service,
    [ValidateSet('GetSpecificPortMappingEntry','GetExternalIPAddress','AddPortMapping','DeletePortMapping')][string]$Operation,
    [string]$Label, [ValidateSet('0','604800')][string]$Lease='0') {
    $urn = $Service.Urn
    $inputs = '<NewRemoteHost></NewRemoteHost><NewExternalPort>3074</NewExternalPort><NewProtocol>UDP</NewProtocol>'
    if ($Operation -eq 'GetExternalIPAddress') { $inputs = '' }
    if ($Operation -eq 'AddPortMapping') {
        if ($Label -cnotmatch '^T9M[0-9a-f]{12}$') { throw 'Invalid mapping label.' }
        $inputs += '<NewInternalPort>3074</NewInternalPort><NewInternalClient>' + $Service.Link.IP.ToString() +
            '</NewInternalClient><NewEnabled>1</NewEnabled><NewPortMappingDescription>' + $Label +
            '</NewPortMappingDescription><NewLeaseDuration>' + $Lease + '</NewLeaseDuration>'
    }
    $body = '<?xml version="1.0" encoding="utf-8"?>' +
        '<s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/" s:encodingStyle="http://schemas.xmlsoap.org/soap/encoding/">' +
        '<s:Body><u:' + $Operation + ' xmlns:u="' + $urn + '">' + $inputs + '</u:' + $Operation + '></s:Body></s:Envelope>'
    $reply = Invoke-Mw4Http $Service.Client $Service.Url "$urn#$Operation" $body
    $elements = $reply.Xml.SelectNodes("/*[local-name()='Envelope']/*[local-name()='Body']/*")
    if ($elements.Count -ne 1) { throw 'Invalid gateway SOAP envelope.' }
    $node = $elements[0]
    if ($node.LocalName -eq 'Fault') {
        $codes = $node.SelectNodes(".//*[local-name()='UPnPError']/*[local-name()='errorCode']")
        if ($codes.Count -ne 1 -or $codes[0].InnerText.Trim() -notmatch '^\d{3}$') { throw 'Unrecognized gateway fault.' }
        $number = [int]$codes[0].InnerText
        # A timeout, generic 500 or unsuccessful query is NOT proof a port is free.
        if ($Operation -eq 'GetSpecificPortMappingEntry' -and $reply.Status -eq 500 -and $number -eq 714) {
            return $null
        }
        if ($number -eq 718) { throw 'UDP 3074 conflicts with another rule. No replacement attempted.' }
        if ($number -eq 725) { throw 'UPnP 725: gateway requires a permanent lease. No further request made.' }
        if ($Operation -eq 'AddPortMapping' -and $reply.Status -eq 500 -and $number -eq 501) {
            $failure = [InvalidOperationException]::new('UPnP 501: AddPortMapping failed.')
            $failure.Data['AddFault'] = 501
            throw $failure
        }
        throw "UPnP error $number during $Operation."
    }
    if ($reply.Status -ne 200 -or $node.LocalName -cne ($Operation+'Response') -or $node.NamespaceURI -cne $urn) {
        throw "Unexpected response to $Operation."
    }
    if ($Operation -eq 'GetExternalIPAddress') {
        $values = $node.SelectNodes("./*[local-name()='NewExternalIPAddress']")
        if ($values.Count -ne 1) { throw 'No unique WAN IPv4 address.' }
        $address = [ipaddress]$values[0].InnerText.Trim()
        if ($address.AddressFamily -ne 'InterNetwork') { throw 'No WAN IPv4 address.' }
        return $address
    }
    if ($Operation -ne 'GetSpecificPortMappingEntry') { return }
    $fields = @{}
    foreach ($field in 'NewInternalClient','NewInternalPort','NewEnabled','NewPortMappingDescription','NewLeaseDuration') {
        $items = $node.SelectNodes("./*[local-name()='$field']")
        if ($items.Count -ne 1) { throw 'The gateway returned incomplete or ambiguous mapping details.' }
        $fields[$field] = $items[0].InnerText.Trim()
    }
    if ($fields.NewInternalPort -notmatch '^\d{1,5}$' -or $fields.NewEnabled -notmatch '^(1|0|true|false|yes|no)$' -or
        $fields.NewLeaseDuration -notmatch '^\d{1,10}$') { throw 'Invalid UPnP mapping details.' }
    [pscustomobject]@{
        IP=[ipaddress]$fields.NewInternalClient; Port=[int]$fields.NewInternalPort
        Enabled=($fields.NewEnabled -in '1','true','yes')
        Label=$fields.NewPortMappingDescription; Seconds=[long]$fields.NewLeaseDuration
    }
}

function Get-Mw4Label([switch]$Create) {
    # Keep a short random label so a later invocation can distinguish our own rule
    # from a game, another customer or another Windows install on the same hardware.
    $dir = Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'TaC9\MW4-NAT'
    $path = Join-Path $dir 'owner.txt'
    if (-not [IO.File]::Exists($path)) {
        if (-not $Create) { return $null }
        $null = [IO.Directory]::CreateDirectory($dir)
        $id = 'T9M' + [guid]::NewGuid().ToString('N').Substring(0,12)
        $file = [IO.File]::Open($path,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
        try {
            $bytes = [Text.Encoding]::ASCII.GetBytes($id)
            $file.Write($bytes,0,$bytes.Length)
        } finally { $file.Dispose() }
    }
    $value = [IO.File]::ReadAllText($path).Trim()
    if ($value -cnotmatch '^T9M[0-9a-f]{12}$') { throw 'The local ownership label is invalid. No router edit attempted.' }
    return $value
}

function Test-Mw4Target($Entry,$Link) {
    return ($null -ne $Entry -and $Entry.IP.Equals($Link.IP) -and $Entry.Port -eq 3074)
}

function Show-Mw4LocalCheck($Link, [hashtable]$Observation) {
    try {
        $source = Get-Mw4DiscoverySource
        $selection = if ($source -eq '127.0.0.1') { 'loopback' }
                     elseif ($source -eq $Link.IP.ToString()) { 'home adapter' }
                     else { 'another adapter' }
        Write-Host "Windows SSDP source now: $selection (not a trace of COD)."
        if ($null -ne $Observation) { $Observation.source = $selection }
    } catch { Write-Host 'Windows SSDP source unavailable.' }
    try {
        $gameIds = @(Get-Process -Name cod -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Id)
        $sockets = @(Get-NetUDPEndpoint -ErrorAction Stop)
        $gamePorts = @($sockets | Where-Object { $_.OwningProcess -in $gameIds } |
            Select-Object -ExpandProperty LocalPort | Sort-Object -Unique)
        if (-not $gameIds.Count) { Write-Host 'cod.exe not found. Check again in the multiplayer lobby.' }
        elseif ($gamePorts.Count) { Write-Host ('cod.exe UDP ports: ' + ($gamePorts -join ', ')) }
        else { Write-Host 'cod.exe is running but no UDP sockets were found for it.' }
        $bound = @($sockets | Where-Object { $_.LocalPort -eq 3074 })
        if (-not $bound.Count) { Write-Host 'Local UDP 3074: unused.' }
        foreach ($socket in $bound) {
            $owner = if ($socket.OwningProcess -in $gameIds) { 'cod.exe' } else { 'another process' }
            $binding = if ($socket.LocalAddress -in '0.0.0.0',$Link.IP.ToString()) { 'home IPv4' }
                       else { 'other interface or IPv6' }
            Write-Host "Local UDP 3074: $owner ($binding)."
        }
    } catch { Write-Host 'Local COD socket check unavailable. Continuing with gateway checks.' }
}

function Show-Mw4WanCheck($Service) {
    # Classify only. Do not contact an external IP service or print a WAN address.
    try {
        $ip = Invoke-Mw4Port $Service GetExternalIPAddress
        $bytes = $ip.GetAddressBytes()
        if ($bytes[0] -eq 100 -and $bytes[1] -ge 64 -and $bytes[1] -le 127) {
            Write-Host 'Router WAN: shared address space. Ask the ISP about CGNAT.' -ForegroundColor Yellow
        } elseif ($ip.ToString() -match '^(10\.|192\.168\.|172\.(1[6-9]|2[0-9]|3[01])\.)') {
            Write-Host 'Router WAN: private IPv4. Another NAT upstream is possible.' -ForegroundColor Yellow
        } elseif ($bytes[0] -in 0,127 -or $bytes[0] -ge 224 -or $ip.ToString() -match '^169\.254\.') {
            Write-Host 'Router WAN: no usable IPv4 reported on this service.'
        } else {
            Write-Host 'Router WAN: outside private and shared ranges. Internet reachability not tested.'
        }
    } catch { Write-Host 'Router WAN: unavailable. Upstream NAT unknown.' }
}

function Show-Mw4Mapping($Entry,$Link,$Label) {
    if (-not $Entry) {
        Write-Host 'No UPnP mapping reported for UDP 3074. This can be normal with MW4 closed.' -ForegroundColor Yellow
        return
    }
    if (-not (Test-Mw4Target $Entry $Link)) {
        Write-Host 'UDP 3074 points to a different address or port. It will not be changed.' -ForegroundColor Yellow
        return
    }
    $owner = if ($Label -and $Label -ceq $Entry.Label) { 'This TaC9 tool' }
             elseif ($Entry.Label -ceq 'DemonwarePortMapping') { 'Demonware (game)' }
             else { 'Existing rule, not owned by this tool' }
    $state = if ($Entry.Enabled) { 'enabled' } else { 'disabled' }
    $lease = if ($Entry.Seconds -eq 0) { 'no expiry reported' } else { "$($Entry.Seconds) seconds remaining" }
    Write-Host "UDP 3074 -> this PC  |  $owner  |  $state  |  $lease"
}

function Remove-Mw4OwnedPort($Service,$Label,$Peer) {
    Assert-Mw4Link $Service.Link
    if ((Get-Mw4Peer $Service.Link) -ne $Peer) { throw 'Router changed. No deletion attempted.' }
    $latest = Invoke-Mw4Port $Service GetSpecificPortMappingEntry
    if (-not $Label -or -not (Test-Mw4Target $latest $Service.Link) -or $latest.Label -cne $Label) {
        throw 'The mapping changed. No deletion attempted.'
    }
    Invoke-Mw4Port $Service DeletePortMapping
    if (Invoke-Mw4Port $Service GetSpecificPortMappingEntry) {
        throw 'The port still has an entry. No second deletion attempted.'
    }
    Write-Host 'Verified: the TaC9 UDP 3074 mapping is gone.' -ForegroundColor Green
}

function Update-Mw4Port($Service, [ValidateSet('Check','Repair','Undo')][string]$Mode, [switch]$RemovalConfirmed, [hashtable]$Observation) {
    $link = $Service.Link
    $entry = Invoke-Mw4Port $Service GetSpecificPortMappingEntry
    $label = Get-Mw4Label
    Show-Mw4Mapping $entry $link $label
    if ($Mode -eq 'Check') {
        if ($null -ne $Observation) {
            $status = if (!$entry) { 'Missing' }
                      elseif (!(Test-Mw4Target $entry $link)) { 'Other target' }
                      elseif (!$entry.Enabled) { 'Disabled' }
                      else { 'Mapped here' }
            $Observation.mappings += $status
        }
        return
    }

    if ($Mode -eq 'Undo') {
        if (-not $entry) { Write-Host 'Nothing to undo.'; return }
        if (-not $label -or $entry.Label -cne $label -or -not (Test-Mw4Target $entry $link)) {
            throw 'Undo refused. The rule must match this Windows account, this PC address and this tool. Check the router manually if the address changed.'
        }
        $peer = Get-Mw4Peer $link
        if (-not $RemovalConfirmed -and (Read-Host 'Type REMOVE to delete only this TaC9 UDP 3074 mapping') -ne 'REMOVE') {
            Write-Host 'Undo cancelled.'; return
        }
        Assert-Mw4Closed
        Remove-Mw4OwnedPort $Service $label $peer
        return
    }
    if ($entry) { Write-Host 'Existing router entry left alone.'; return }
    $peer = Get-Mw4Peer $link
    # WANIPConnection:2 specifies 604800 seconds for zero. Try the explicit
    # equivalent only on a confirmed SOAP 501 plus a new missing-entry response.
    foreach ($lease in '0','604800') {
        Assert-Mw4Link $link
        Assert-Mw4Closed
        if ((Get-Mw4Peer $link) -ne $peer) { throw 'Router changed. No mapping requested.' }
        $occupied = @(Get-NetUDPEndpoint -ErrorAction Stop | Where-Object { $_.LocalPort -eq 3074 })
        if ($occupied.Count) { throw 'UDP 3074 is already in use on this PC. Close the game or other app and retry.' }
        if ($lease -eq '0') { $label = Get-Mw4Label -Create }
        $latest = Invoke-Mw4Port $Service GetSpecificPortMappingEntry
        if ($latest) { throw 'A mapping appeared while waiting. No new rule requested.' }
        Write-Host "Forwarding UDP 3074 to $($link.IP):3074 with lease $lease..."
        $failed = $false
        try { Invoke-Mw4Port $Service AddPortMapping $label $lease }
        catch {
            if ($_.Exception.Data['AddFault'] -ne 501) { throw }
            $failed = $true
            Write-Host 'UPnP 501: router reported AddPortMapping failed. Checking for a rule...' -ForegroundColor Yellow
        }
        Assert-Mw4Link $link
        if ((Get-Mw4Peer $link) -ne $peer) { throw 'Router changed. Cannot confirm the result.' }
        $after = Invoke-Mw4Port $Service GetSpecificPortMappingEntry
        if ($after -or -not $failed) { break }
        if ($Service.Kind -ne 'WANIPConnection:2' -or $lease -ne '0') {
            throw "UPnP 501: no rule confirmed. Check for manual UDP 3074 forwards to an old address instead of $($link.IP). Do not change another device's rule."
        }
        Write-Host 'No rule found. Trying the equivalent explicit seven-day v2 lease once.'
    }
    if (-not (Test-Mw4Target $after $link) -or -not $after.Enabled -or $after.Label -cne $label) {
        throw 'Could not verify the new rule or its label. Inspect UDP 3074 on the router; a rule may exist that Undo cannot identify.'
    }
    Show-Mw4Mapping $after $link $label
    Write-Host 'Verified: the router maps UDP 3074 to this PC.' -ForegroundColor Green
    Write-Host 'Use Undo on this account before changing IP addresses or Windows installs.'
}

function Invoke-Mw4Nat([ValidateSet('Check','Repair','Undo','Discovery')][string]$Mode, [switch]$RemovalConfirmed, [hashtable]$Observation) {
    $ErrorActionPreference = 'Stop'
    if ($Mode -ne 'Check') { Assert-Mw4Closed }
    $link = Get-Mw4Link
    Write-Host "Private connection: $($link.Name)   PC: $($link.IP)   Router: $($link.Gateway)"
    if ($Mode -eq 'Check') {
        Show-Mw4LocalCheck $link $Observation
        if ($null -ne $Observation -and $Observation.source -eq 'home adapter') {
            try {
                $Observation.discovery = if (Find-Mw4Descriptor $link -Automatic) { 'Reply' } else { 'No reply' }
            } catch { $Observation.discovery = 'Unavailable' }
        }
    }
    if ($Mode -in 'Repair','Discovery') {
        if ((Repair-Mw4Discovery $link) -and (Find-Mw4Descriptor $link -Automatic)) {
            Write-Host 'Automatic discovery passed.' -ForegroundColor Green
            if ($Mode -eq 'Discovery') {
                Write-Host 'No port change requested. Start COD now. Run Check in the lobby.'
                return
            }
        } elseif ($Mode -eq 'Discovery') {
            throw 'Automatic discovery did not pass. No port change requested.'
        } else {
            Write-Host 'Automatic discovery did not pass. Switching to the home adapter.' -ForegroundColor Yellow
        }
    }
    # As in the original Restore tool, always discover the control endpoint on the home NIC.
    Write-Host 'Checking UPnP directly through the home adapter...'
    $descriptor = Find-Mw4Descriptor $link
    if ($null -ne $Observation) { $Observation.direct = if ($descriptor) { 'Reply' } else { 'No reply' } }
    if (-not $descriptor) { throw 'The home gateway did not answer UPnP discovery. No router rule was requested.' }
    Assert-Mw4Link $link
    Add-Type -AssemblyName System.Net.Http
    $handler = [Net.Http.HttpClientHandler]::new()
    $handler.UseProxy = $false
    $handler.AllowAutoRedirect = $false
    $handler.UseCookies = $false
    $handler.UseDefaultCredentials = $false
    $client = [Net.Http.HttpClient]::new($handler)
    try {
        $client.Timeout = [TimeSpan]::FromSeconds(5)
        $client.MaxResponseContentBufferSize = 524288
        $services = @(Get-Mw4Service $client $link $descriptor -All:($Mode -eq 'Check'))
        $checksFailed = 0
        foreach ($service in $services) {
            Write-Host "Gateway service: $($service.Kind)"
            if ($Mode -ne 'Check') {
                Update-Mw4Port $service $Mode -RemovalConfirmed:$RemovalConfirmed
                continue
            }
            try { Update-Mw4Port $service Check -Observation $Observation }
            catch {
                $checksFailed++
                if ($null -ne $Observation) { $Observation.mappings += 'Unknown' }
                Write-Host ('Mapping unknown: ' + $_.Exception.Message) -ForegroundColor Yellow
            }
            Show-Mw4WanCheck $service
        }
        if ($checksFailed -eq $services.Count) { throw 'No service could confirm the mapping state.' }
    } finally { $client.Dispose() }
    if ($Mode -ne 'Undo') { Write-Host 'Check NAT in the MW4 lobby. A router entry alone cannot prove Open NAT.' }
}

function Invoke-Mw4SuiteAction {
    param(
        [Parameter(Mandatory)][ValidateSet('Check','Repair','Undo','Discovery')][string]$Mode,
        [switch]$Confirmed,
        [hashtable]$Observation
    )
    # The embedded host runs non-interactively. Keep partial diagnostics on a failed check.
    $lines = [Collections.Generic.List[string]]::new()
    $ok = $false
    try {
        if ($Mode -ne 'Check' -and -not $Confirmed) { throw 'Confirmation required.' }
        Invoke-Mw4Nat $Mode -RemovalConfirmed:($Mode -eq 'Undo' -and $Confirmed) -Observation $Observation 6>&1 |
            ForEach-Object { $lines.Add([string]$_) }
        $ok = $true
    } catch {
        $lines.Add('Stopped: ' + $_.Exception.GetBaseException().Message)
        if ($Mode -in 'Repair','Undo') { $lines.Add('Run Check to verify the current mapping before retrying.') }
    }
    [pscustomobject]@{success=$ok; message=($lines -join [Environment]::NewLine)}
}

if ($MyInvocation.InvocationName -ne '.') {
    $status = 0
    Write-Host 'TaC9  |  MW4 NAT v2  |  UDP 3074' -ForegroundColor Cyan
    Write-Host 'Only use on a trusted home router you administer. Close COD except for Check.'
    Write-Host 'Repair forwards inbound UDP 3074 to this PC if missing. It can stay open after COD exits.' -ForegroundColor Yellow
    try {
        if ($Action -eq 'Menu') {
            Write-Host ''
            Write-Host '  1   Check    Read COD ports, router mappings and WAN type in the lobby'
            Write-Host '  2   Repair   Fix discovery and forward UDP 3074 automatically'
            Write-Host '  3   Undo     Remove only the mapping made by this tool'
            Write-Host '  4   Discovery only    Fix loopback if needed; let COD request its own port'
            Write-Host ''
            $Action = switch (Read-Host 'Choose 1, 2, 3 or 4, or press Enter to exit') {
                '1' { 'Check' }
                '2' { 'Repair' }
                '3' { 'Undo' }
                '4' { 'Discovery' }
                default { return }
            }
        }
        Invoke-Mw4Nat $Action
    } catch {
        Write-Host ('Stopped: ' + $_.Exception.GetBaseException().Message) -ForegroundColor Yellow
        if ($Action -in 'Undo','Repair') { Write-Host 'If a router change was attempted, run Check to verify the result.' }
        $status = 1
    }
    if (-not $NoPause -and -not [Console]::IsInputRedirected) { $null = Read-Host 'Press Enter to close' }
    exit $status
}
