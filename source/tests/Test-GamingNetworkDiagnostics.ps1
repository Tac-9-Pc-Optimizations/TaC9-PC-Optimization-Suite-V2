$ErrorActionPreference='Stop'
. "$PSScriptRoot\..\..\..\diagnostics\mw4\TaC9-MW4-NAT.ps1"
. "$PSScriptRoot\..\src\PremiumNicSession.ps1"
. "$PSScriptRoot\..\src\PremiumNetworkDiagnostics.ps1"

$script:checks = 0
function Expect($Condition,$Name) {
    if (!$Condition) { throw "Failed: $Name" }
    $script:checks++
}

# Stub every external boundary before dispatching actions.
$script:launches=0
$script:phases=@()
$script:reads=0
$testGuid='6e1a3864-f55c-4daf-9a21-57aeccc098d5'
$script:stops=0
function Start-TaC9Transfer {
    $script:launches++
    return @{result=@{downloadMbps=120;uploadMbps=45}}
}
function Stop-TaC9Transfer { $script:stops++ }
function Get-Mw4Link { @{Index=2; Name='Ethernet'; IP=[ipaddress]'192.168.1.2'; Gateway=[ipaddress]'192.168.1.1'} }
function Get-TaC9SessionInterface($Route) { @{Id=$testGuid} }
function Get-TaC9SessionPings($Targets) { @{gateway=1; internet=12} }
function Get-TaC9SessionCounters($Interface) {
    $script:reads++
    $n=if ($script:reset -and $script:reads -eq 2) { 0 } else { $script:reads }
    @{rxBytes=$n*125000;txBytes=$n*1000;rxErrors=$n;txErrors=0;rxDiscards=0;txDiscards=$n*2}
}
function Invoke-Mw4Nat($Mode,[switch]$RemovalConfirmed,[hashtable]$Observation) {
    if ($Mode -ne 'Check') { throw 'Unexpected write' }
    $Observation.source='loopback'
    $Observation.mappings+= 'Other target'
    Write-Host 'Simulated check'
}
function Get-NetAdapterRss { @{Enabled=$true} }
function Get-NetAdapterBinding { @{Enabled=$false} }
function Get-TaC9NetworkSetting($Path,$Name) { if ($Name -eq 'DisabledComponents') { return '255' }; '1' }
function Get-TaC9NetworkJournal {
    @{xbox=$false;operations=@(
        @{type='Rss';Guid=[guid]::Empty}
        @{type='Ipv6Policy'}
        @{type='Ipv6Binding';Guid=$testGuid}
        @{type='Nagle';Guid=$testGuid;Name='TcpAckFrequency'}
    )}
}
$link=Get-Mw4Link
$nic=Get-TaC9SessionInterface $link
$profile=Get-TaC9NetworkProfile $link $nic
Expect ($profile.rows.Count -eq 5 -and $profile.rows[0].current -eq 'On' -and !$profile.rows[0].applied) 'ignore another NIC'
Expect ($profile.rows[1].applied -eq 'Off' -and $profile.rows[2].applied -eq '255') 'binding and system setting'
Expect ($profile.rows[3].applied -eq '1' -and !$profile.rows[4].applied) 'distinct registry settings'
$sample=Measure-TaC9NetworkWindow $link $nic 1
Expect ($sample.paths.Count -eq 2 -and $sample.paths[1].medianMs -eq 12) 'real sampler with mock ICMP'
Expect ($sample.counters.rxErrors -eq $sample.timeline.Count -and $sample.counters.txDiscards -eq 2*$sample.timeline.Count) 'counter deltas'
$script:reads=0
$script:reset=$true
$sample=Measure-TaC9NetworkWindow $link $nic 1
Expect ($null -eq $sample.counters) 'reset midway invalidates the sample'
$target=@{id='internet';address='1.1.1.1';label='Internet'}
$timeline=@(0..9 | ForEach-Object { [pscustomobject]@{slot=$_;internetMs=10} })
$timeline[1].internetMs=18
$timeline[2].internetMs=$null
$path=Get-TaC9SessionPathSummary $target $timeline
Expect ($path.medianMs -eq 10 -and $path.lossPercent -eq 10 -and $path.jitterMs -eq 1.14) 'loss and jitter do not bridge missing replies'
$idle=@{paths=@($sample.paths[0],$path);counters=@{rxMbps=0.1;txMbps=0.1}}
$busy=@{timeline=@(0..19 | ForEach-Object {
    if ($_ -lt 10) { [pscustomobject]@{slot=$_;internetMs=37;rxMbps=150;txMbps=1;stage='download'} }
    else { [pscustomobject]@{slot=$_;internetMs=55;rxMbps=1;txMbps=55;stage='upload'} }
});counters=@{rxMbps=70;txMbps=25}}
$load=Get-TaC9LoadedLatency $idle $busy rxMbps
Expect ($load.addedMs -eq 27 -and $load.samples -eq 10 -and $load.peakMbps -eq 150) 'download only'
Expect ((Get-TaC9LoadedLatency $idle $busy txMbps).addedMs -eq 45) 'upload only'
Expect ($null -eq (Get-TaC9LoadedLatency $idle @{timeline=$busy.timeline[0..4];counters=$busy.counters} rxMbps).addedMs) 'short burst inconclusive'
Expect ($null -eq (Get-TaC9LoadedLatency $idle @{counters=$null} txMbps).addedMs) 'missing counters inconclusive'
function Measure-TaC9NetworkWindow($Link,$Nic,$Seconds,$Transfer,$Phase,[switch]$Compare) {
    if ($Seconds -eq 8) { return $idle }
    if ($Seconds -eq 60 -and $Transfer) {
        if ($script:fakeFailure) { throw 'Transfer failed' }
        foreach ($stage in 'ping','download','upload') {
            Read-TaC9SpeedEvent $Transfer (@{event='phase';phase=$stage} | ConvertTo-Json -Compress) $Phase
        }
        return $busy
    }
    throw 'Unexpected duration'
}
$phase = { param($p) $script:phases+=$p }
$result=Invoke-TaC9NetworkAction Check -Phase $phase | ConvertTo-Json -Depth 7 -Compress | ConvertFrom-Json
Expect ($result.success -and $result.diagnostics.nat.source -eq 'loopback' -and $result.diagnostics.nat.mappings[0] -eq 'Other target') 'NAT data and JSON'
Expect ($result.message -match 'Simulated check' -and ($script:phases -join ',') -eq 'discovery,baseline') 'transcript and phases'
Expect (!(Invoke-TaC9NetworkAction Load).success -and !(Invoke-TaC9NetworkAction Repair).success) 'confirmation gate'
$idle.counters.rxMbps=2
Expect (!(Invoke-TaC9NetworkAction Load -Confirmed).success) 'busy baseline'
$idle.counters.rxMbps=0.1
$path.received=0
Expect (!(Invoke-TaC9NetworkAction Load -Confirmed).success -and $script:launches -eq 0) 'no traffic when baseline has no replies'
$path.received=9
$script:phases=@()
$result=Invoke-TaC9NetworkAction Load -Confirmed -Phase $phase
Expect ($result.success -and $result.diagnostics.load.paths[1].upload.addedMs -eq 45 -and $script:launches -eq 1) 'confirmed load dispatch'
Expect (($script:phases -join ',') -eq 'baseline,selecting,ping,download,upload') 'load phases'
Expect ($script:stops -eq 1 -and $result.diagnostics.load.speed.downloadMbps -eq 120) 'speed and cleanup'
$script:fakeFailure=$true
Expect (!(Invoke-TaC9NetworkAction Load -Confirmed).success -and $script:stops -eq 2) 'speed cleanup even on failure'
$stream=@{}
Read-TaC9SpeedEvent $stream '{"event":"result","reports":[{"client":{"ip":"sensitive"},"server":{"name":"Test"},"download":700.2,"upload":31,"bytes_sent":50,"bytes_received":30,"ping":12.5,"jitter":2}]}' {}
Expect ($stream.result.downloadMbps -eq 700.2 -and $stream.result.uploadMbps -eq 31 -and ($stream.result | ConvertTo-Json) -notmatch 'sensitive') 'only speed and latency fields forwarded'
$bad=@{}
Read-TaC9SpeedEvent $bad '{"event":"result","reports":[{"download":33,"upload":0,"bytes_sent":0,"bytes_received":30}]}' {}
Expect (!$bad.result) 'empty upload not treated as a success'
foreach ($point in $busy.timeline) { $point.internetMs=$null }
Expect ((Get-TaC9LoadedLatency $idle $busy rxMbps).reason -like 'Too few*') 'filtered probes'
function Wait-TaC9CodLaunch { $script:ready }
function Invoke-Mw4Nat($Mode,[switch]$RemovalConfirmed,[hashtable]$Observation) {
    if ($Mode -ne 'Check') { throw 'Watch must not write' }
    $script:reads++
    $Observation.source=if ($script:reads -eq 1) { 'home adapter' } else { 'loopback' }
    $Observation.game=if ($script:reads -eq 1) { 'Closed' } else { 'COD owns UDP 3074' }
    Write-Host "Sample $script:reads"
}
$script:reads=0
$script:phases=@()
$script:ready=$true
$result=Invoke-TaC9NetworkAction Watch -Phase $phase
Expect ($result.success -and $script:reads -eq 2 -and $result.diagnostics.before.source -eq 'home adapter' -and $result.diagnostics.nat.source -eq 'loopback') 'read-only launch comparison'
Expect (($script:phases -join ',') -eq 'discovery,waiting,recheck' -and $result.message -match 'Sample 2') 'launch events'
$script:ready=$false
Expect (!(Invoke-TaC9NetworkAction Watch).success -and !(Invoke-TaC9NetworkAction Probe).success) 'watch timeout and probe confirmation'
Write-Output "PASS $script:checks network diagnostic checks (no live network, browser or adapter writes)"
