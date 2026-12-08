# Measure the Windows route and interface while Call of Duty is open. The client process
# may also be at a menu. Neither ICMP endpoint is a game server.
function Get-TaC9SessionGameNames {
    # Verified executable names in the local retail and MW4 beta installations.
    'cod'
    'cod26-cod'
}

function Get-TaC9SessionGameRunning {
    $clients = @()
    $worker = [Diagnostics.Process]::GetCurrentProcess()
    try {
        $session = $worker.SessionId
        foreach ($name in Get-TaC9SessionGameNames) { $clients += [Diagnostics.Process]::GetProcessesByName($name) }
        foreach ($client in $clients) {
            if ($client.SessionId -eq $session) { return $true }
        }
        return $false
    } catch { return $null }
    finally { $worker.Dispose(); foreach ($client in $clients) { $client.Dispose() } }
}

function Get-TaC9SessionInterface($Route) {
    $adapter = Get-NetAdapter -InterfaceIndex $Route.index -ErrorAction Stop
    $id = [guid]$adapter.InterfaceGuid
    $found = @([Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces() | Where-Object {
        $candidate = [guid]::Empty
        [guid]::TryParse($_.Id,[ref]$candidate) -and $candidate -eq $id
    })
    if ($found.Count -ne 1) { throw 'Windows could not identify the interface for the current route.' }
    return $found[0]
}

function Get-TaC9SessionCounters($Interface) {
    try {
        $s = $Interface.GetIPStatistics()
        return [ordered]@{rxBytes=$s.BytesReceived; txBytes=$s.BytesSent
            rxErrors=$s.IncomingPacketsWithErrors; txErrors=$s.OutgoingPacketsWithErrors
            rxDiscards=$s.IncomingPacketsDiscarded; txDiscards=$s.OutgoingPacketsDiscarded}
    } catch { return $null }
}

function Get-TaC9SessionCounterDelta($Previous,$Current,[double]$Seconds) {
    if (!$Previous -or !$Current -or $Seconds -le 0) { return $null }
    foreach ($key in $Previous.Keys) {
        if ($null -eq $Previous[$key] -or $null -eq $Current[$key]) { return $null }
        if ($Current[$key] -lt $Previous[$key]) { return @{reset=$true} }
    }
    return @{reset=$false; rxMbps=[Math]::Round(8.0*($Current.rxBytes-$Previous.rxBytes)/($Seconds*1000000),3);
        txMbps=[Math]::Round(8.0*($Current.txBytes-$Previous.txBytes)/($Seconds*1000000),3);
        rxErrors=($Current.rxErrors-$Previous.rxErrors); txErrors=($Current.txErrors-$Previous.txErrors);
        rxDiscards=($Current.rxDiscards-$Previous.rxDiscards); txDiscards=($Current.txDiscards-$Previous.txDiscards)}
}

function Get-TaC9SessionPings($Targets) {
    $pending = @()
    $result = @{}
    $clock = [Diagnostics.Stopwatch]::StartNew()
    try {
        foreach ($target in $Targets) {
            $ping = [Net.NetworkInformation.Ping]::new()
            $task = $null
            try { $task = $ping.SendPingAsync([Net.IPAddress]$target.address,650) } catch {}
            $pending += @{id=$target.id; ping=$ping; task=$task}
        }
        foreach ($probe in $pending) {
            $result[$probe.id] = $null
            if (!$probe.task) { continue }
            try {
                $remaining = [Math]::Max(0, [int](800 - $clock.ElapsedMilliseconds))
                if ($probe.task.Wait($remaining) -and $probe.task.Result.Status -eq [Net.NetworkInformation.IPStatus]::Success) {
                    $result[$probe.id] = [long]$probe.task.Result.RoundtripTime
                }
            } catch {}
        }
    } finally { foreach ($probe in $pending) { $probe.ping.Dispose() } }
    return $result
}

function Get-TaC9SessionPathSummary($Target,$Timeline) {
    $field = $Target.id + 'Ms'
    $values = @($Timeline | Where-Object { $null -ne $_.$field } | ForEach-Object { [double]$_.$field } | Sort-Object)
    $count = $values.Count
    $avg=$null; $median=$null; $p95=$null; $maximum=$null; $threshold=$null
    if ($count) {
        $mean = ($values | Measure-Object -Average).Average
        $avg = [Math]::Round($mean,2)
        $middle = [int][Math]::Floor($count/2.0)
        $median = if ($count % 2) { $values[$middle] } else { ($values[$middle-1] + $values[$middle])/2 }
        $p95 = $values[[int][Math]::Ceiling(0.95*$count)-1]
        $maximum = $values[-1]
        # A descriptive spike threshold for this run, in milliseconds.
        $threshold = $median + [Math]::Max(10.0, 0.5*$median)
    }
    $prior=$null; $lastSlot=-2; $pairs=0; $variation=0.0; $loss=0; $spikes=0
    $longestLoss=0; $streak=0; $longestSpike=0
    foreach ($sample in $Timeline) {
        if ($sample.slot -ne ($lastSlot+1)) { $prior=$null; $loss=0; $streak=0 }
        $lastSlot=$sample.slot
        $value=$sample.$field
        if ($null -eq $value) {
            $loss++; $longestLoss=[Math]::Max($loss,$longestLoss); $streak=0; $prior=$null
            continue
        }
        $loss=0
        if ($null -ne $prior) { $variation+=[Math]::Abs($value-$prior); $pairs++ }
        $prior=$value
        if ($value -ge $threshold) { $spikes++; $streak++; $longestSpike=[Math]::Max($streak,$longestSpike) } else { $streak=0 }
    }
    return [pscustomobject]@{id=$Target.id; label=$Target.label; address=$Target.address; sent=$Timeline.Count; received=$count
        averageMs=$avg; medianMs=$median; p95Ms=$p95; maxMs=$maximum
        jitterMs=$(if($pairs){[Math]::Round($variation/$pairs,2)}); lossPercent=$(if($Timeline.Count){[Math]::Round(100.0*($Timeline.Count-$count)/$Timeline.Count,2)})
        longestLoss=$longestLoss; spikeThresholdMs=$threshold; spikeCount=$spikes; longestSpike=$longestSpike}
}

function Wait-TaC9SessionUntil($Timer,[int]$Milliseconds) {
    $remaining = $Milliseconds - $Timer.ElapsedMilliseconds
    if ($remaining -gt 0) { Start-Sleep -Milliseconds ([int]$remaining) }
}

function Test-TaC9SessionRoute($Expected,$Interface) {
    try {
        $current=Get-TaC9GamingRoute
        if ($current.index -ne $Expected.index -or $current.gateway -ne $Expected.gateway -or $current.network -ne $Expected.network) { return 'changed' }
        if ((Get-TaC9SessionInterface $current).Id -ne $Interface.Id) { return 'changed' }
        return 'same'
    } catch { return 'unverified' }
}

function Invoke-TaC9NicGameWindow($Route,$Interface,$Targets,$Timer,[DateTimeOffset]$StartedAt,[ValidateSet(60,300)][int]$DurationSeconds=60) {
    $timeline=[Collections.Generic.List[object]]::new()
    $notes=[Collections.Generic.List[string]]::new()
    $first=Get-TaC9SessionCounters $Interface
    $firstAt=$Timer.ElapsedMilliseconds
    $last=$first; $lastAt=$firstAt; $reset=$false; $missingCounters=($null -eq $first); $routeState='same'
    $nextRouteCheck=10000
    $durationMs=$DurationSeconds*1000
    for ($slot=0; $slot -lt $DurationSeconds; $slot++) {
        Wait-TaC9SessionUntil $Timer ($slot*1000)
        $elapsed=$Timer.ElapsedMilliseconds
        if ($elapsed -ge $durationMs) { break }
        if ($elapsed -ge $nextRouteCheck) {
            $routeState=Test-TaC9SessionRoute $Route $Interface
            if ($routeState -ne 'same') { break }
            $nextRouteCheck=$elapsed+10000
        }
        $elapsed=$Timer.ElapsedMilliseconds
        if ($elapsed -ge $durationMs) { break }
        # Never send a burst of catch-up pings after a scheduling delay or a slow route check.
        $slot=[Math]::Max($slot,[int][Math]::Floor($elapsed/1000.0))
        $game=Get-TaC9SessionGameRunning
        $current=Get-TaC9SessionCounters $Interface
        $delta=if ($timeline.Count) { Get-TaC9SessionCounterDelta $last $current (($elapsed-$lastAt)/1000.0) }
        if (!$current) { $missingCounters=$true }
        if ($delta -and $delta.reset) { $reset=$true }
        $last=$current; $lastAt=$elapsed
        $ping=Get-TaC9SessionPings $Targets
        $timeline.Add([pscustomobject]@{slot=$slot; seconds=[Math]::Round($elapsed/1000.0,3); gameRunning=$game
            gatewayMs=$ping['gateway']; internetMs=$ping['internet']; rxMbps=$(if($delta -and !$delta.reset){$delta.rxMbps})
            txMbps=$(if($delta -and !$delta.reset){$delta.txMbps})})
    }
    if ($routeState -eq 'same') { Wait-TaC9SessionUntil $Timer $durationMs }
    $elapsed=$Timer.ElapsedMilliseconds
    $finish=Get-TaC9SessionCounters $Interface
    $tail=Get-TaC9SessionCounterDelta $last $finish (($elapsed-$lastAt)/1000.0)
    $overall=Get-TaC9SessionCounterDelta $first $finish (($elapsed-$firstAt)/1000.0)
    if (!$finish) { $missingCounters=$true }
    if (($overall -and $overall.reset) -or ($tail -and $tail.reset)) { $reset=$true }
    if ($routeState -eq 'same') { $routeState=Test-TaC9SessionRoute $Route $Interface }
    if ($routeState -eq 'changed') { $notes.Add('Windows changed the route or adapter during the test.') }
    elseif ($routeState -eq 'unverified') { $notes.Add('Windows could not verify the route throughout the test.') }
    if ($reset) { $notes.Add('The adapter counters reset during this test.') }
    if ($missingCounters) { $notes.Add('Windows could not read all adapter counters.') }
    $observed=@($timeline | Where-Object { $_.gameRunning -eq $true })
    $complete=$timeline.Count -eq $DurationSeconds -and $observed.Count -eq $timeline.Count
    if ($observed.Count -lt $timeline.Count) { $notes.Add('Call of Duty was not observed for every captured reading. Repeat with the game open for a comparable run.') }
    if ($timeline.Count -lt $DurationSeconds) { $notes.Add("Captured $($timeline.Count) of $DurationSeconds scheduled readings.") }
    $available=$routeState -eq 'same' -and !$reset -and !$missingCounters -and $null -ne $overall
    $stats=[ordered]@{alias=$Route.alias; index=$Route.index; id=[string]$Interface.Id; countersAvailable=$available}
    foreach($metric in 'rxMbps','txMbps','rxErrors','txErrors','rxDiscards','txDiscards') { $stats[$metric]=if($available){$overall[$metric]} }
    return [pscustomobject]@{startedAt=$StartedAt.ToString('o'); finishedAt=$StartedAt.AddMilliseconds($elapsed).ToString('o');
        durationSeconds=[Math]::Round($elapsed/1000.0,2); requestedSeconds=$DurationSeconds; route=$Route; routeChanged=($routeState -eq 'changed');
        routeVerified=($routeState -eq 'same'); counterReset=$reset; interface=$stats; comparable=($complete -and $available)
        game=@{processNames=@(Get-TaC9SessionGameNames); observedSamples=$observed.Count; totalSamples=$timeline.Count; complete=$complete;
            firstSeenSeconds=$(if($observed.Count){$observed[0].seconds}); lastSeenSeconds=$(if($observed.Count){$observed[-1].seconds})};
        paths=@(foreach($target in $Targets){Get-TaC9SessionPathSummary $target $timeline}); timeline=$timeline.ToArray(); notes=$notes.ToArray()}
}

function Test-TaC9NicGameSession {
    param([ValidateSet(60,300)][int]$DurationSeconds=60)
    $route=Get-TaC9GamingRoute
    $adapter=Get-TaC9SessionInterface $route
    $gateway=$null
    $targets=@()
    if ([Net.IPAddress]::TryParse($route.gateway,[ref]$gateway) -and $gateway.AddressFamily -eq [Net.Sockets.AddressFamily]::InterNetwork -and $gateway.ToString() -ne '0.0.0.0') {
        $targets+=@{id='gateway';label='Gateway';address=$gateway.ToString()}
    }
    $targets+=@{id='internet';label='Internet reference';address='1.1.1.1'}
    $frameCapture=$null
    $frameReport=$null
    if ($DurationSeconds -eq 300) {
        $frameReport=[pscustomobject]@{status='unknown';reason='Windows could not collect frame timings for this session.';frameCount=0;p95Ms=$null;maxMs=$null;slowFrames=$null;timeline=@()}
        try { Initialize-TaC9Mw4FrameReader -ErrorAction Stop } catch {}
    }
    $started=[DateTimeOffset]::Now
    $startQpc=[Diagnostics.Stopwatch]::GetTimestamp()
    $timer=[Diagnostics.Stopwatch]::StartNew()
    try {
        if ($DurationSeconds -eq 300) {
            try { $frameCapture=Start-TaC9Mw4FrameTiming -DurationSeconds $DurationSeconds -StartQpc $startQpc -RuntimeRoot (TaC9-FindRoot $AppRoot) -ErrorAction Stop } catch {}
        }
        $session=Invoke-TaC9NicGameWindow $route $adapter $targets $timer $started $DurationSeconds
        if ($DurationSeconds -eq 300) {
            if ($null -ne $frameCapture) {
                $endQpc=$startQpc + [long]($session.durationSeconds * [Diagnostics.Stopwatch]::Frequency)
                try {
                    $measured=Complete-TaC9Mw4FrameTiming $frameCapture -EndQpc $endQpc -ErrorAction Stop
                    if ($null -ne $measured) { $frameReport=$measured }
                } catch {}
            }
            $session | Add-Member -NotePropertyName frameTiming -NotePropertyValue $frameReport
        }
        return $session
    } finally {
        $timer.Stop()
        if ($null -ne $frameCapture) { try { Stop-TaC9Mw4FrameTiming $frameCapture -ErrorAction Stop } catch {} }
    }
}
