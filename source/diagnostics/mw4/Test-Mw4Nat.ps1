# Offline integration tests. All adapter, gateway, process, elevation and disk operations are mocked.
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\TaC9-MW4-NAT.ps1"
Add-Type -AssemblyName System.Net.Http

function Assert-That($ok,$message) { if (-not $ok) { throw "$case : $message" } }
function Find-NetRoute {
    $script:lookups++
    $gw = if ($case -eq 'moved' -and $script:lookups -ge 3) { '10.0.0.7' } else { '10.0.0.1' }
    $prefix = if ($case -eq 'vpn') { '0.0.0.0/1' } else { '0.0.0.0/0' }
    [pscustomobject]@{ InterfaceIndex=9; IPAddress='10.0.0.12' }
    [pscustomobject]@{ InterfaceIndex=9; NextHop=$gw; DestinationPrefix=$prefix }
}
function Get-NetAdapter { [pscustomobject]@{ Name='Test NIC'; Status='Up' } }
function Get-Mw4LocalFacts { @{ipv6='Off';policy='255';bootMinutes=3;build=26300} }
function Get-NetConnectionProfile {
    $category = if ($case -eq 'public') { 'Public' } else { 'Private' }
    [pscustomobject]@{ NetworkCategory=$category }
}
function Get-NetIPAddress { [pscustomobject]@{InterfaceIndex=2} }
function Get-NetNeighbor {
    $script:peerChecks++
    $address = if (($case -in 'roamed','undo-roamed' -and $script:peerChecks -gt 1) -or
        ($case -eq 'v2-501-roam' -and $script:peerChecks -gt 3)) { '02-00-00-00-00-02' }
               else { '02-00-00-00-00-01' }
    [pscustomobject]@{ LinkLayerAddress=$address; State='Reachable' }
}
function Get-Process {
    if ($case -in 'running','check-open','check-multi','check-alt' -or ($case -eq 'v2-501-launch' -and $script:adds)) {
        [pscustomobject]@{Id=42;ProcessName='cod'}
    }
}
function Get-NetUDPEndpoint {
    if ($case -eq 'occupied' -or ($case -eq 'v2-501-busy' -and $script:adds)) { [pscustomobject]@{LocalPort=3074} }
    if ($case -in 'check-open','check-multi') { [pscustomobject]@{LocalPort=3074;OwningProcess=42;LocalAddress='0.0.0.0'} }
    if ($case -eq 'check-alt') {
        [pscustomobject]@{LocalPort=3075;OwningProcess=42;LocalAddress='10.0.0.12'}
        [pscustomobject]@{LocalPort=3074;OwningProcess=66;LocalAddress='10.0.0.12'}
    }
}
function Test-Mw4LoopCache { return $case -in 'both','stale-cache','discovery','check-loop' }
function Get-Mw4DiscoverySource {
    if (($case -in 'both','discovery','check-loop' -and $script:clears -eq 0) -or
        $case -in 'pinned','discovery-failed') { return '127.0.0.1' }
    return '10.0.0.12'
}
function Start-Process {
    param($FilePath,$ArgumentList,$Verb,$WindowStyle,[switch]$Wait,[switch]$PassThru)
    $script:clears++
    Assert-That ($FilePath -eq (Join-Path ([Environment]::SystemDirectory) 'netsh.exe') -and
        $ArgumentList -ceq 'interface ipv4 delete destinationcache interface=2 address=239.255.255.250' -and
        $Verb -eq 'RunAs') 'Unexpected elevated action'
    [pscustomobject]@{ExitCode=0}
}
function Read-Host($prompt) {
    if ($case -eq 'undo-cancel') { return '' }
    if ($prompt -match 'REMOVE') { return 'REMOVE' }
    throw 'Unexpected prompt during automatic repair'
}
function Get-Mw4Label([switch]$Create) {
    if ($case -eq 'no-label') { return $null }
    if ($Create) { $script:created++ }
    return 'T9M0123456789ab'
}
function New-Mw4Socket {
    $socket = [pscustomobject]@{ Bound=$false }
    $socket | Add-Member ScriptMethod Bind {
        param($ep)
        Assert-That ($ep.Address.ToString() -eq '10.0.0.12') 'Unexpected bind'
        $this.Bound=$true
    }
    $socket | Add-Member ScriptMethod SetSocketOption {
        param($level,$opt,$value)
        if ($opt -eq 'MulticastInterface') {
            Assert-That ($this.Bound -and ($value -join '.') -eq '10.0.0.12') 'Bad interface'
            $script:pinned++
        } else { Assert-That ($opt -eq 'MulticastTimeToLive' -and $value -eq 1) 'Bad multicast options' }
    }
    $socket | Add-Member ScriptMethod Poll { return $true }
    $udp = [pscustomobject]@{Client=$socket}
    $udp | Add-Member ScriptMethod Dispose {}
    $udp | Add-Member ScriptMethod Send {
        param($data,$len,$dest,$port)
        Assert-That ($dest -eq '239.255.255.250' -and $port -eq 1900) 'Wrong discovery address'
    }
    $udp | Add-Member ScriptMethod Receive {
        param($peer)
        $script:recv++
        $from = if ($script:recv -eq 1) { '10.0.0.99' } else { '10.0.0.1' }
        $peer.Value=[Net.IPEndPoint]::new([ipaddress]$from,1900)
        $server = if ($case -eq 'bad-host' -or $script:recv -eq 1) { '10.0.0.5' } else { '10.0.0.1' }
        $loc = 'http://' + $server + ':5000/gateway.xml'
        $reply = @('HTTP/1.1 200 OK','ST: urn:schemas-upnp-org:device:InternetGatewayDevice:1',"LOCATION: $loc",'','') -join [Environment]::NewLine
        return ,([Text.Encoding]::ASCII.GetBytes($reply))
    }
    return $udp
}

function New-Reply($status,$xml) {
    $reply=[Net.Http.HttpResponseMessage]::new([Net.HttpStatusCode]$status)
    $reply.Content=[Net.Http.StringContent]::new($xml)
    $task=[pscustomobject]@{Response=$reply}
    $task | Add-Member ScriptMethod GetAwaiter { return $this }
    $task | Add-Member ScriptMethod GetResult { return $this.Response }
    return $task
}
function New-Fault($number,$description='') {
    New-Reply 500 "<Envelope><Body><Fault><detail><UPnPError><errorCode>$number</errorCode><errorDescription>$description</errorDescription></UPnPError></detail></Fault></Body></Envelope>"
}
function Send-FakeRequest($request) {
    $script:httpCalls++
    $uri=$request.RequestUri
    Assert-That ($uri.Authority -eq '10.0.0.1:5000') 'External URL'
    $kind = switch -Wildcard ($case) { 'ppp' {'WANPPPConnection:1'} 'v2*' {'WANIPConnection:2'} default {'WANIPConnection:1'} }
    if ($uri.AbsolutePath -eq '/ppp') { $kind='WANPPPConnection:1' }
    $urn = "urn:schemas-upnp-org:service:$kind"
    if ($request.Method.Method -eq 'GET') {
        if ($case -eq 'redirect') { return New-Reply 302 '' }
        if ($case -eq 'doctype') { return New-Reply 200 '<!DOCTYPE test><test/>' }
        if ($case -eq 'huge') { return New-Reply 200 ('x'*524289) }
        $path = if ($case -eq 'external') { 'http://10.0.0.3:5000/control' } else { '/control' }
        $svc = "<service><serviceType>$urn</serviceType><controlURL>$path</controlURL></service>"
        if ($case -eq 'ambiguous') { $svc+=$svc }
        if ($case -eq 'check-multi' -or $case -like 'multi-*') {
            $svc+='<service><serviceType>urn:schemas-upnp-org:service:WANPPPConnection:1</serviceType><controlURL>/ppp</controlURL></service>'
        }
        return New-Reply 200 ('<root xmlns="urn:schemas-upnp-org:device-1-0"><device><manufacturer>Calix</manufacturer><serviceList>'+$svc+'</serviceList></device></root>')
    }
    Assert-That ($uri.AbsolutePath -in '/control','/ppp' -and $request.Method.Method -eq 'POST') 'Wrong endpoint'
    $xml=[xml]$request.Content.ReadAsStringAsync().GetAwaiter().GetResult()
    $node=$xml.DocumentElement.FirstChild.FirstChild
    $op=$node.LocalName
    $soap=@($request.Headers.GetValues('SOAPAction'))[0]
    Assert-That ($soap -ceq ('"'+$urn+'#'+$op+'"') -and $node.NamespaceURI -ceq $urn) 'Invalid SOAP action'
    if ($op -notin 'GetExternalIPAddress','GetStatusInfo') {
        Assert-That ($node.NewExternalPort -eq '3074' -and $node.NewProtocol -eq 'UDP') 'Unrelated port'
    }
    $fields=''
    switch ($op) {
        'GetStatusInfo' {
            Assert-That (!$node.HasChildNodes) 'Unexpected status parameters'
            if ($case -eq 'status-unknown') { return New-Fault 401 }
            $status=if ($case -eq 'offline' -or ($case -like 'multi-*' -and $case -ne 'multi-ambiguous' -and $kind -eq 'WANIPConnection:1')) { 'Disconnected' } else { 'Connected' }
            $fields="<NewConnectionStatus>$status</NewConnectionStatus>"
        }
        'GetExternalIPAddress' {
            $script:wan++
            Assert-That (!$node.HasChildNodes) 'Unexpected WAN parameters'
            if ($case -eq 'check-alt') { return New-Fault 501 }
            $wanIP = switch ($case) {
                'check-multi' { '100.127.222.5' }
                'calix-501' { '100.64.80.64' }
                'check' { '172.16.55.77' }
                default { '100.128.22.99' }
            }
            $fields="<NewExternalIPAddress>$wanIP</NewExternalIPAddress>"
        }
        'GetSpecificPortMappingEntry' {
            $script:gets++
            if ($case -eq 'unknown') { return New-Fault 501 }
            if ($case -eq 'multi-failed' -and $kind -eq 'WANIPConnection:1') { return New-Fault 501 }
            if ($case -eq 'check-multi' -and $kind -eq 'WANIPConnection:1') { return New-Fault 501 }
            if ($case -eq 'check-multi' -and $kind -eq 'WANPPPConnection:1') { $script:state='game' }
            if ($case -eq 'v2-501-read-error' -and $script:gets -eq 3) { return New-Fault 501 }
            if ($case -eq 'v2-501-race' -and $script:gets -eq 4) { $script:state='foreign' }
            if ($case -eq 'bad-xml') { return New-Reply 500 '<error>714</error>' }
            if ($script:gets -eq 2 -and $case -in 'race','undo-race') { $script:state='game' }
            if ($case -eq 'multi-other' -and $kind -eq 'WANIPConnection:1') { $script:state='elsewhere' }
            if ($script:state -eq 'none') { return New-Fault 714 }
            $tag = switch ($script:state) { 'game' {'DemonwarePortMapping'} 'foreign' {'Other'} default {'T9M0123456789ab'} }
            $dest = if ($script:state -eq 'elsewhere') { '10.0.0.44' } else { '10.0.0.12' }
            $enabled=[int]($script:state -ne 'disabled')
            $fields="<NewInternalClient>$dest</NewInternalClient><NewInternalPort>3074</NewInternalPort><NewEnabled>$enabled</NewEnabled><NewPortMappingDescription>$tag</NewPortMappingDescription><NewLeaseDuration>$script:seconds</NewLeaseDuration>"
        }
        'AddPortMapping' {
            $script:adds++
            Assert-That ($script:wan -ge 1) 'Add before WAN classification'
            if ($case -eq 'multi-active') { Assert-That ($kind -eq 'WANPPPConnection:1' -and $script:wan -eq 2) 'Wrong active WAN' }
            Assert-That ($node.NewInternalClient -eq '10.0.0.12' -and $node.NewInternalPort -eq '3074' -and
                $node.NewEnabled -eq '1' -and $node.NewPortMappingDescription -ceq 'T9M0123456789ab') 'Invalid target or label'
            if ($case -like 'probe-*') {
                Assert-That ($node.NewLeaseDuration -ceq '300') 'Wrong probe duration'
                $script:seconds=300
                if ($case -eq 'probe-denied') { return New-Fault 725 }
                if ($case -eq 'probe-permanent') { $script:seconds=0 }
                if ($case -eq 'probe-fault') { $script:state='ours'; return New-Fault 501 }
                if ($case -eq 'probe-timeout') { $script:state='ours'; throw 'Timeout' }
                if ($case -eq 'probe-other') { $script:state='foreign'; return New-Fault 501 }
            } elseif ($script:adds -eq 1) {
                Assert-That ($node.NewLeaseDuration -ceq '0') 'Expected original zero lease'
            } else {
                Assert-That ($script:adds -eq 2 -and $kind -eq 'WANIPConnection:2' -and $script:gets -eq 4 -and
                    $script:state -eq 'none' -and $node.NewLeaseDuration -ceq '604800') 'Unsafe or incorrect retry'
                $script:seconds=604800
            }
            if ($case -eq 'v2-http-501') { return New-Reply 501 '' }
            if ($case -eq 'calix-501') { return New-Fault 501 'Port reserved by policy 203.0.113.20' }
            if ($case -eq 'v2-timeout') { throw 'Timeout during request' }
            if ($case -eq 'v2-606') { return New-Fault 606 }
            if ($case -match '^v[12]-501' -and ($script:adds -eq 1 -or $case -eq 'v2-501-twice')) {
                if ($case -eq 'v2-501-created') { $script:state='ours' }
                if ($case -eq 'v2-501-other') { $script:state='foreign' }
                return New-Fault 501
            }
            if ($case -eq '725') { return New-Fault 725 }
            if ($case -eq '718') { return New-Fault 718 }
            if ($case -eq 'router-limit') { $script:seconds=604800 }
            $script:state = switch ($case) {
                'lost-tag' { 'foreign' }
                'missing-after' { 'none' }
                default { 'ours' }
            }
        }
        'DeletePortMapping' {
            $script:deletes++
            Assert-That ($script:state -eq 'ours') 'Deletion of unrelated entry'
            if ($case -ne 'undo-failed') { $script:state='none' }
        }
        default { throw 'Unexpected router action' }
    }
    New-Reply 200 ('<Envelope><Body><u:'+$op+'Response xmlns:u="'+$urn+'">'+$fields+'</u:'+$op+'Response></Body></Envelope>')
}

# Use real HTTP construction, XML parsing and SOAP validation with a fake transport.
$transport=${function:Invoke-Mw4Http}
$fake=[pscustomobject]@{Name='offline'}
$fake | Add-Member ScriptMethod SendAsync { param($request) Send-FakeRequest $request }
function Invoke-Mw4Http($Client,$Url,$SoapAction,$Body) {
    & $script:transport $script:fake $Url $SoapAction $Body
}

$errors=@{
    public='trusted Private'; vpn='default route'; moved='network changed'; running='Quit Call'; occupied='already in use'
    unknown='501'; 'bad-xml'='SOAP envelope'; 'bad-host'='gateway endpoint'; external='gateway endpoint'
    roamed='Router changed'; 'undo-roamed'='Router changed'; 'missing-after'='Could not verify'
    redirect='302'; doctype='DTD|DOCTYPE'; huge='Oversized'; ambiguous='unique WAN'; 'lost-tag'='Could not verify'
    '725'='UPnP 725'; '718'='conflicts'; race='mapping appeared'; disabled='entry left alone'; 'other-pc'='entry left alone'
    'discovery-failed'='did not pass'
    'v1-501'='501: no rule confirmed'; 'v2-501-twice'='501: no rule confirmed'; 'v2-501-other'='Could not verify'
    'v2-501-roam'='Router changed'; 'v2-501-race'='mapping appeared'; 'v2-501-busy'='already in use'
    'v2-501-read-error'='501 during GetSpecific'; 'v2-501-launch'='Quit Call'
    'v2-http-501'='HTTP 501'; 'v2-timeout'='Timeout'; 'v2-606'='606'
    'undo-race'='mapping changed'; 'undo-foreign'='Undo refused'; 'undo-game'='Undo refused'
    'undo-other-pc'='Undo refused'; 'no-label'='Undo refused'; 'undo-failed'='No second deletion'
}
$cases='check','check-open','normal','both','router-limit','pinned','ppp','v2','stale-cache','game',
    'undo','undo-cancel','undo-absent','check-multi','check-alt','check-loop','discovery','v2-501-fixed','v2-501-created'
foreach ($case in $cases+@($errors.Keys | Sort-Object)) {
    $script:lookups=$script:created=$script:adds=$script:deletes=$script:gets=$script:clears=0
    $script:seconds=$script:pinned=$script:recv=$script:peerChecks=$script:wan=$script:httpCalls=0
    $mode = if ($case -match '^undo|no-label') {'Undo'} elseif ($case -like 'check*') {'Check'}
            elseif ($case -like 'discovery*') {'Discovery'} else {'Repair'}
    $script:state = switch -Regex ($case) {
        'game|check-open' {'game';break}
        'other-pc' {'elsewhere';break}
        'disabled' {'disabled';break}
        'foreign' {'foreign';break}
        'undo-absent' {'none';break}
        'undo|no-label' {'ours';break}
        default {'none'}
    }
    $failure = ''
    try { $messages = Invoke-Mw4Nat $mode 6>&1 | Out-String } catch { $failure=$_.Exception.Message }
    if ($errors[$case]) { Assert-That ($failure -match $errors[$case]) "Expected $($errors[$case]), got: $failure" }
    else { Assert-That (-not $failure) "Unexpected: $failure" }
    $shouldAdd = $case -in 'normal','both','router-limit','missing-after','pinned','ppp','v2','725','718','lost-tag','stale-cache' -or $case -match '^v[12]-'
    $expectedAdds = if ($case -in 'v2-501-fixed','v2-501-twice') { 2 } else { [int]$shouldAdd }
    Assert-That ($script:adds -eq $expectedAdds) 'Wrong Add count'
    Assert-That ($script:deletes -eq [int]($case -in 'undo','undo-failed')) 'Wrong Delete count'
    Assert-That ($script:clears -eq [int]($case -in 'both','discovery')) 'Wrong cache change'
    if ($mode -eq 'Discovery') {
        Assert-That (-not $script:httpCalls -and -not $script:created -and -not $script:pinned) 'Discovery contacted WAN control'
        if ($case -eq 'discovery') { Assert-That ($script:recv -ge 2 -and $messages -match 'Automatic discovery passed') 'Did not confirm discovery' }
    }
    if ($mode -eq 'Check') {
        $num = if ($case -eq 'check-multi') { 2 } else { 1 }
        Assert-That ($script:gets -eq $num -and $script:wan -eq $num -and $script:created -eq 0) 'Missing Check or unexpected write'
        Assert-That ($messages -notmatch '100\.127\.222|172\.16\.55|100\.128\.22') 'WAN IP exposed'
    } elseif ($mode -eq 'Discovery') { Assert-That ($script:wan -eq 0) 'WAN query in discovery-only mode' }
    if ($case -eq 'check') { Assert-That ($messages -match 'private IPv4' -and $messages -match 'unused') 'Private WAN missing' }
    if ($case -eq 'check-loop') { Assert-That ($messages -match 'now: loopback') 'Loopback missing' }
    if ($case -eq 'check-open') { Assert-That ($messages -match 'outside private' -and $messages -match 'Local UDP 3074: cod.exe') 'Game bind check missing' }
    if ($case -eq 'check-multi') { Assert-That ($messages -match 'CGNAT' -and $messages -match 'Demonware' -and $messages -match 'Mapping unknown') 'Second service not checked' }
    if ($case -eq 'check-alt') { Assert-That ($messages -match 'ports: 3075' -and $messages -match 'another process' -and $messages -match 'WAN: unavailable') 'Wrong socket diagnostic' }
    if ($case -in 'router-limit','v2-501-fixed') { Assert-That ($messages -match '604800 seconds') 'Did not show actual lease' }
    if ($case -in 'v2-501-fixed','v2-501-created') { Assert-That ($messages -match 'Verified: the router') 'Rule not verified' }
    if ($shouldAdd) { Assert-That ($script:pinned -eq 1) 'No pinned lookup' }
    if ($case -in 'undo','both','normal') { Assert-That ($script:gets -eq 3) 'Missing verification' }
    "PASS $case"
}

function Read-Host { throw 'The Suite must never request console input.' }
foreach ($mode in 'Check','Repair','Discovery','Undo') {
    $case = 'suite-' + $mode
    $script:lookups=$script:created=$script:adds=$script:deletes=$script:gets=$script:clears=0
    $script:seconds=$script:pinned=$script:recv=$script:peerChecks=$script:wan=$script:httpCalls=0
    $script:state = if ($mode -eq 'Undo') {'ours'} else {'none'}
    $report = Invoke-Mw4SuiteAction -Mode $mode
    if ($mode -ne 'Check') {
        Assert-That (-not $report.success -and $report.message -match 'Confirmation required' -and -not $script:lookups) 'Acted without confirmation'
        $report = Invoke-Mw4SuiteAction -Mode $mode -Confirmed
    }
    Assert-That ($report.success -and $report.message -match 'Private connection') "Missing Suite result: $($report.message)"
    Assert-That ($script:deletes -eq [int]($mode -eq 'Undo') -and $script:adds -eq [int]($mode -eq 'Repair')) 'Wrong embedded action'
    "PASS $case"
}
$case = 'v2-501-twice'
$mode = 'Repair'
$script:gets=$script:adds=0
$script:state='none'
$report = Invoke-Mw4SuiteAction -Mode Repair -Confirmed
Assert-That (-not $report.success -and $report.message -match '501: no rule confirmed' -and
    $report.message -match 'manual UDP 3074' -and $report.message -match 'seven-day') 'Missing troubleshooting context'
'PASS suite-501'
foreach ($case in 'calix-501','multi-active','multi-other','multi-failed','multi-ambiguous','status-unknown','offline',
    'probe-normal','probe-fault','probe-timeout','probe-other','probe-denied','probe-permanent','probe-existing') {
    $mode=if ($case -like 'probe-*') { 'Probe' } else { 'Repair' }
    $script:gets=$script:adds=$script:deletes=$script:wan=$script:seconds=$script:created=0
    $script:state=if ($case -eq 'probe-existing') { 'game' } else { 'none' }
    $unconfirmed=Invoke-Mw4SuiteAction -Mode $mode
    Assert-That (!$unconfirmed.success -and !$script:wan) 'Missing confirmation guard'
    $report=Invoke-Mw4SuiteAction -Mode $mode -Confirmed
    $obs=$report.diagnostics.nat
    $success=$case -in 'multi-active','probe-normal','status-unknown'
    $add=$case -notin 'multi-other','multi-failed','multi-ambiguous','offline','probe-existing'
    $del=$case -in 'probe-normal','probe-fault','probe-timeout','probe-permanent'
    Assert-That ($report.success -eq $success -and $script:adds -eq [int]$add -and $script:deletes -eq [int]$del) "Unexpected writes or result: $($report.message)"
    if ($del) { Assert-That ($script:state -eq 'none' -and $obs.services[0].test -match 'Removal verified') 'Cleanup not verified' }
    if ($case -eq 'calix-501') {
        $json=$report|ConvertTo-Json -Depth 8
        Assert-That ($obs.brand -eq 'Calix' -and $obs.services[0].wan -match 'CGNAT' -and $obs.services[0].conflictPossible -and
            $json -match 'Port reserved by policy' -and $json -notmatch '203\.0|100\.64\.80') 'Lost description or leaked address'
    }
    "PASS $case"
}
foreach ($case in 'check','check-loop','check-open') {
    $mode='Check'
    $script:lookups=$script:created=$script:adds=$script:deletes=$script:gets=$script:clears=0
    $script:seconds=$script:pinned=$script:recv=$script:peerChecks=$script:wan=$script:httpCalls=0
    $script:state=if ($case -eq 'check-open') { 'game' } else { 'none' }
    $observed=@{source='Unknown';discovery='Not tested';mappings=@()}
    $report=Invoke-Mw4SuiteAction Check -Observation $observed
    Assert-That ($report.success -and $observed.direct -eq 'Reply') "Direct probe failed: $($report.message)"
    Assert-That (-not ($script:clears+$script:created+$script:adds+$script:deletes)) 'Diagnostics requested a change'
    if ($case -eq 'check-loop') {
        Assert-That ($observed.source -eq 'loopback' -and $observed.discovery -eq 'Not tested') 'Loopback misreported'
    } else {
        Assert-That ($observed.source -eq 'home adapter' -and $observed.discovery -eq 'Reply') 'No automatic probe'
    }
    $expected=if ($case -eq 'check-open') { 'Mapped here' } else { 'Missing' }
    Assert-That ($observed.mappings[0] -eq $expected) "Incorrect mapping: $($observed.mappings)"
    "PASS observed-$case"
}
