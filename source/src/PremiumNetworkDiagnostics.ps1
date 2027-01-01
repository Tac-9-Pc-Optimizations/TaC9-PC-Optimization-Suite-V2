# Embedded with PremiumNicSession and the standalone MW4 helper. No probes at load time.
function Get-TaC9NetworkJournal {
    $root = Join-Path $env:ProgramData 'TaC9\Logs\Windows\ReviewedPersonalSettingsV2'
    $sid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
    $folders = Get-ChildItem -LiteralPath $root -Directory -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -match '^\d{8}T\d{9}Z-[a-f0-9]{32}$' -and !($_.Attributes -band [IO.FileAttributes]::ReparsePoint) } |
        Sort-Object Name -Descending | Select-Object -First 20
    foreach ($dir in $folders) {
        try {
            $path = Join-Path $dir.FullName 'snapshot.json'
            if ((Get-FileHash -LiteralPath $path -Algorithm SHA256 -ErrorAction Stop).Hash -ne
                [IO.File]::ReadAllText($path+'.sha256').Trim()) { return }
            $snapshot = [IO.File]::ReadAllText($path) | ConvertFrom-Json -ErrorAction Stop
            if ($snapshot.Identity.UserSid -ne $sid -or $snapshot.Identity.Computer -ne [Environment]::MachineName) { continue }
            if ($snapshot.Profile -ne 'ReviewedPersonalSettingsV2' -or $snapshot.Schema -ne 2) { return }
            $result = [IO.File]::ReadAllText((Join-Path $dir.FullName 'result.json')) | ConvertFrom-Json -ErrorAction Stop
            # Never attribute an older run after a restore, interruption or unsuccessful apply.
            if ($result.Mode -ne 'Apply' -or $result.Status -notin 'Complete','ApplyPendingRestart' -or $result.ExitCode -ne 0) { return }
            $journal = [IO.File]::ReadAllText((Join-Path $dir.FullName 'journal.json')) | ConvertFrom-Json -ErrorAction Stop
            return [pscustomobject]@{
                xbox=($snapshot.XboxCompatible -eq $true)
                operations=@($snapshot.Operations | Where-Object {
                    $_.Type -in 'Nagle','Rss','Ipv6Binding','Ipv6Policy' -and $_.Id -in $journal.Completed
                })
            }
        } catch { return }
    }
}

function Get-TaC9NetworkSetting($Path,$Name) {
    try {
        $key = Get-Item -LiteralPath $Path -ErrorAction Stop
        if ($key.GetValueNames() -notcontains $Name) { return 'Not set' }
        if ($key.GetValueKind($Name) -eq 'DWord') { return [string]$key.GetValue($Name) }
    } catch {}
    return 'Unavailable'
}

function Get-TaC9NetworkProfile($Link,$Nic) {
    $guid = [guid]$Nic.Id
    $path = 'HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip\Parameters\Interfaces\' + $guid.ToString('B')
    $history = Get-TaC9NetworkJournal
    $alias = [WildcardPattern]::Escape($Link.Name)
    $rss = $binding = 'Unavailable'
    try {
        $value = (Get-NetAdapterRss -Name $alias -ErrorAction Stop).Enabled
        if ($value -is [bool]) { $rss = if ($value) { 'On' } else { 'Off' } }
    } catch {}
    try {
        $value = (Get-NetAdapterBinding -Name $alias -ComponentID ms_tcpip6 -ErrorAction Stop).Enabled
        if ($value -is [bool]) { $binding = if ($value) { 'On' } else { 'Off' } }
    } catch {}
    $definitions = @(
        @{name='Receive side scaling'; type='Rss'; current=$rss; target='On'}
        @{name='IPv6 binding'; type='Ipv6Binding'; current=$binding; target='Off'}
        @{name='IPv6 policy (system)'; type='Ipv6Policy'; current=(Get-TaC9NetworkSetting 'HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip6\Parameters' 'DisabledComponents'); target='255'}
        @{name='TcpAckFrequency'; type='Nagle'; current=(Get-TaC9NetworkSetting $path 'TcpAckFrequency'); target='1'}
        @{name='TCPNoDelay'; type='Nagle'; current=(Get-TaC9NetworkSetting $path 'TCPNoDelay'); target='1'}
    )
    $rows = foreach ($def in $definitions) {
        $recorded = @($history.operations | Where-Object {
            $_.Type -eq $def.type -and ($_.Type -eq 'Ipv6Policy' -or ([string]$_.Guid).Trim('{}') -eq $guid.ToString('D')) -and
            ($_.Type -ne 'Nagle' -or $_.Name -eq $def.name)
        }).Count -eq 1
        [pscustomobject]@{name=$def.name; current=$def.current; applied=$(if ($recorded) { $def.target })}
    }
    $note = if (!$history) { 'No verified completed apply for this account.' }
            elseif ($history.xbox) { 'Xbox compatibility was selected. These adapter tweaks were skipped.' }
            else { 'Last completed apply for this account. A dash means no recorded change.' }
    [pscustomobject]@{name=$Link.Name; note=$note; rows=@($rows)}
}

function Measure-TaC9NetworkWindow($Link,$Nic,[int]$Seconds,$Transfer=$null,[scriptblock]$Phase={},[switch]$Compare) {
    $targets = @(
        @{id='gateway'; label='Router'; address=$Link.Gateway.ToString()}
        @{id='internet'; label='Internet'; address='1.1.1.1'}
    )
    if ($Compare) {
        $targets[1].label='Cloudflare'
        $targets+=@{id='second'; label='Google'; address='8.8.8.8'}
    }
    $timer = [Diagnostics.Stopwatch]::StartNew()
    $start = $previous = Get-TaC9SessionCounters $Nic
    $before = $timer.ElapsedMilliseconds
    $valid = $null -ne $start
    $timeline = [Collections.Generic.List[object]]::new()
    $next = 0
    # Probe both paths together. Measure traffic across each sample, not just at its start.
    while ($timer.ElapsedMilliseconds -lt $Seconds*1000) {
        if ($Transfer) {
            Update-TaC9Transfer $Transfer $Phase
            if ($Transfer.eof -and $Transfer.process.HasExited) { break }
        }
        $slot = [Math]::Max($next,[int][Math]::Floor($timer.ElapsedMilliseconds/300.0))
        $next = $slot+1
        $ping = Get-TaC9SessionPings $targets
        Wait-TaC9SessionUntil $timer (($slot+1)*300)
        $current = Get-TaC9SessionCounters $Nic
        $now = $timer.ElapsedMilliseconds
        $change = Get-TaC9SessionCounterDelta $previous $current (($now-$before)/1000.0)
        if (!$change -or $change.reset) { $valid=$false }
        $timeline.Add([pscustomobject]@{slot=$slot;stage=$Transfer.stage;gatewayMs=$ping.gateway;internetMs=$ping.internet
            secondMs=$ping.second;rxMbps=$change.rxMbps;txMbps=$change.txMbps})
        $previous=$current
        $before=$now
    }
    if ($Transfer -and (!$Transfer.eof -or !$Transfer.process.HasExited)) { throw 'LibreSpeed timed out. Test stopped.' }
    if ($Transfer -and ($Transfer.process.ExitCode -ne 0 -or !$Transfer.result -or !$timeline.Count)) {
        throw 'LibreSpeed could not complete a test with an HTTPS server. Check your connection and retry.'
    }
    Assert-Mw4Link $Link
    if ((Get-TaC9SessionInterface $Link).Id -ne $Nic.Id) { throw 'Adapter changed. Discarded this sample.' }
    $overall = if ($valid) { Get-TaC9SessionCounterDelta $start $current ($now/1000.0) }
    [pscustomobject]@{
        timeline=$timeline.ToArray(); counters=$overall
        paths=@(foreach($target in $targets) { Get-TaC9SessionPathSummary $target $timeline })
    }
}

function Get-TaC9LoadedLatency($Idle,$Busy,[ValidateSet('rxMbps','txMbps')]$Direction,[int]$TargetIndex=1) {
    $other = if ($Direction -eq 'rxMbps') { 'txMbps' } else { 'rxMbps' }
    $base = $Idle.paths[$TargetIndex]
    $result = [ordered]@{ label=$base.label; samples=0; peakMbps=$null; medianMs=$null; addedMs=$null; reason='Adapter counters unavailable or reset.' }
    if (!$Idle.counters -or !$Busy.counters) { return $result }
    # Ignore ACK traffic in the opposite direction and require sustained, materially
    # higher rates than baseline. A measured increase does not prove link saturation.
    $stage = if ($Direction -eq 'rxMbps') { 'download' } else { 'upload' }
    $samples = @($Busy.timeline | Where-Object { $_.stage -eq $stage })
    if (!$samples.Count) { $result.reason='No transfer samples.'; return $result }
    $peak = ($samples | Measure-Object -Property $Direction -Maximum).Maximum
    $result.peakMbps = $peak
    $floor = [Math]::Max(0.5, [Math]::Max(5.0*$Idle.counters[$Direction],0.35*$peak))
    $selected = @($samples | Where-Object { $_.$Direction -ge $floor -and $_.$Direction -gt 2*$_.$other })
    $result.samples = $selected.Count
    if ($selected.Count -lt 6) { $result.reason='Not enough sustained traffic.'; return $result }
    $loaded = Get-TaC9SessionPathSummary $base $selected
    $result.lossPercent = $loaded.lossPercent
    $result.jitterMs = $loaded.jitterMs
    $result.p95Ms = $loaded.p95Ms
    if ($base.received -lt 6 -or $loaded.received -lt 6 -or $loaded.lossPercent -gt 25 -or $base.lossPercent -gt 25) {
        $result.reason='Too few reliable ping replies.'; return $result
    }
    $result.medianMs = $loaded.medianMs
    $result.addedMs = [Math]::Round($loaded.medianMs-$base.medianMs,1)
    $result.reason = ''
    return $result
}

function Start-TaC9Transfer($Link) {
    $exe = $env:TAC9_SPEED_EXE
    if (!$exe -or ![IO.File]::Exists($exe)) { throw 'Bundled LibreSpeed is missing. Reopen the original Suite package.' }
    $lock = [IO.File]::OpenRead($exe)
    try {
        if ((Get-FileHash -InputStream $lock -Algorithm SHA256).Hash -ne 'ADFF386571CCC059AEF15639CE76285E406691766AEBAD1899C3591CC6B03180') {
            throw 'Bundled LibreSpeed did not pass verification. No test started.'
        }
        $info = [Diagnostics.ProcessStartInfo]::new()
        $info.FileName = $exe
        $info.Arguments = '--ipv4 --secure --no-icmp --json-stream --duration 7 --timeout 9 --source ' + ([ipaddress]$Link.IP).ToString()
        $info.UseShellExecute = $false
        $info.CreateNoWindow = $true
        $info.RedirectStandardOutput = $true
        $info.RedirectStandardError = $true
        $info.StandardOutputEncoding = [Text.Encoding]::UTF8
        $p = [Diagnostics.Process]::Start($info)
        try {
            return @{process=$p;stage='selecting';result=$null;eof=$false
                pending=$p.StandardOutput.ReadLineAsync();errors=$p.StandardError.ReadToEndAsync()}
        } catch {
            Stop-TaC9Transfer @{process=$p}
            throw
        }
    } finally { $lock.Dispose() }
}

function Stop-TaC9Transfer($Transfer) {
    $p = $Transfer.process
    try {
        if (!$p.HasExited) {
            try { $p.Kill() } catch [InvalidOperationException] {}
            $null = $p.WaitForExit(2000)
        }
    } finally { $p.Dispose() }
}

function Read-TaC9SpeedEvent($Transfer,$Line,[scriptblock]$Phase) {
    $item = $Line | ConvertFrom-Json -ErrorAction Stop
    if ($item.event -eq 'phase' -and $item.phase -in 'ping','download','upload') {
        $Transfer.stage = [string]$item.phase
        & $Phase $Transfer.stage
    } elseif ($item.event -eq 'result') {
        if (@($item.reports).Count -ne 1) { return }
        $r = $item.reports[0]
        foreach ($k in 'download','upload','bytes_sent','bytes_received') {
            if ($r.$k -isnot [ValueType] -or !([double]$r.$k -gt 0) -or [double]::IsInfinity($r.$k)) { return }
        }
        # Never relay raw output, the client IP, ISP data, or the server URL.
        $Transfer.result = @{server=([string]$r.server.name -replace '[\x00-\x1f]','').Trim()
            downloadMbps=[double]$r.download;uploadMbps=[double]$r.upload
            pingMs=[double]$r.ping;jitterMs=[double]$r.jitter}
    }
}

function Update-TaC9Transfer($Transfer,[scriptblock]$Phase) {
    # Poll without blocking the 300 ms ICMP/counter sampler between speed events.
    while (!$Transfer.eof -and $Transfer.pending.IsCompleted) {
        $line = $Transfer.pending.GetAwaiter().GetResult()
        if ($null -eq $line) { $Transfer.eof=$true; break }
        $Transfer.pending = $Transfer.process.StandardOutput.ReadLineAsync()
        try { Read-TaC9SpeedEvent $Transfer $line $Phase }
        catch { throw 'LibreSpeed returned an invalid status. Test stopped.' }
    }
}

function Wait-TaC9CodLaunch {
    $clock=[Diagnostics.Stopwatch]::StartNew()
    while ($clock.Elapsed.TotalSeconds -lt 180) {
        $ids=@(Get-Process -Name cod -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Id)
        if ($ids.Count) {
            $bound=@(Get-NetUDPEndpoint -LocalPort 3074 -ErrorAction SilentlyContinue |
                Where-Object { $_.OwningProcess -in $ids })
            if ($bound.Count) {
                Start-Sleep -Seconds 8
                return $true
            }
        }
        Start-Sleep -Seconds 2
    }
    return $false
}

function Invoke-TaC9NetworkAction {
    param(
        [Parameter(Mandatory)][ValidateSet('Check','Load','Repair','Probe','Discovery','Undo','Watch')][string]$Mode,
        [switch]$Confirmed,
        [scriptblock]$Phase = {}
    )
    if ($Mode -notin 'Check','Load','Watch') { return Invoke-Mw4SuiteAction $Mode -Confirmed:$Confirmed }
    $report = [ordered]@{success=$false; message=''; diagnostics=[ordered]@{}}
    $data = $report.diagnostics
    try {
        if ($Mode -eq 'Load' -and !$Confirmed) { throw 'The load test requires a user request.' }
        $link = Get-Mw4Link
        if ($Mode -eq 'Watch') {
            & $Phase 'discovery'
            $data.before=@{}
            $initial=Invoke-Mw4SuiteAction Check -Observation $data.before
            $report.message="Before waiting for COD:" + [Environment]::NewLine + $initial.message
            Assert-Mw4Link $link
            & $Phase 'waiting'
            $ready=Wait-TaC9CodLaunch
            Assert-Mw4Link $link
            & $Phase 'recheck'
            $data.nat=@{}
            $final=Invoke-Mw4SuiteAction Check -Observation $data.nat
            $report.message+=[Environment]::NewLine + 'Second sample:' + [Environment]::NewLine + $final.message
            Assert-Mw4Link $link
            if (!$ready -or $data.nat.game -ne 'COD owns UDP 3074') {
                throw 'COD on UDP 3074 was not confirmed at the second sample. Check again in the lobby.'
            }
            $report.success=$final.success -and $initial.success
            return [pscustomobject]$report
        }
        if ($Mode -eq 'Check') {
            & $Phase 'discovery'
            $observed = @{source='Unknown';discovery='Not tested';direct='Unknown';mappings=@()}
            $nat = Invoke-Mw4SuiteAction Check -Observation $observed
            $observed.complete = $nat.success
            $data.nat = $observed
            $report.message = $nat.message
            Assert-Mw4Link $link
        }
        $nic = Get-TaC9SessionInterface $link
        if ($Mode -eq 'Check') {
            $data.profile = Get-TaC9NetworkProfile $link $nic
        }
        & $Phase 'baseline'
        $base = Measure-TaC9NetworkWindow $link $nic 8 -Compare:($Mode -eq 'Load')
        $data.paths = $base.paths
        $data.counters = $base.counters
        if ($Mode -eq 'Load') {
            if (!$base.counters) { throw 'Adapter counters unavailable. No traffic test started.' }
            if (!($base.paths | Where-Object { $_.id -in 'internet','second' -and $_.received -ge 6 -and $_.lossPercent -le 25 })) {
                throw 'No reliable Internet ping baseline. No traffic test started.'
            }
            if ($base.counters.rxMbps -gt 1 -or $base.counters.txMbps -gt 1) {
                throw 'Baseline was busy. Pause downloads and streams before retesting.'
            }
            & $Phase 'selecting'
            $transfer = Start-TaC9Transfer $link
            try { $busy = Measure-TaC9NetworkWindow $link $nic 60 $transfer $Phase -Compare }
            finally { Stop-TaC9Transfer $transfer }
            $data.load = @{speed=$transfer.result;counters=$busy.counters;paths=@(
                for ($index=0; $index -lt $base.paths.Count; $index++) {
                    @{label=$base.paths[$index].label;download=(Get-TaC9LoadedLatency $base $busy rxMbps $index)
                        upload=(Get-TaC9LoadedLatency $base $busy txMbps $index)}
                }
            )}
        }
        $report.success = $true
    } catch {
        $report.message = ($report.message + [Environment]::NewLine + $_.Exception.GetBaseException().Message).Trim()
    }
    [pscustomobject]$report
}
