# Collect application Present() intervals from the pinned, standalone Intel PresentMon CLI.
# Process identifiers, swap-chain addresses, raw event rows and input events stay out of reports.
function Initialize-TaC9Mw4FrameReader {
    if ('TaC9.Mw4FrameReader' -as [type]) { return }
    Add-Type -ErrorAction Stop -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Threading.Tasks;

namespace TaC9 {
    public class FrameBucket {
        public int seconds { get; set; }
        public int frameCount { get; set; }
        public int slowFrames { get; set; }
        public double p95Ms { get; set; }
        public double maxMs { get; set; }
    }

    public class FrameReport {
        public string status { get; set; }
        public string reason { get; set; }
        public int frameCount { get; set; }
        public int? slowFrames { get; set; }
        public double? p95Ms { get; set; }
        public double? maxMs { get; set; }
        public FrameBucket[] timeline { get; set; }
    }

    public class Mw4FrameReader {
        struct Sample {
            public long qpc;
            public double ms;
        }
        readonly int targetPid;
        readonly string processName;
        readonly long origin, frequency, maxQpc;
        readonly Dictionary<string,List<Sample>> chains = new Dictionary<string,List<Sample>>(StringComparer.OrdinalIgnoreCase);
        int pidIndex, nameIndex, chainIndex, intervalIndex, timeIndex, lastIndex, retained;
        bool header, limit;
        public bool accessDenied { get; private set; }

        public Mw4FrameReader(int targetPid, string processName, long origin, long frequency, int seconds) {
            this.targetPid = targetPid;
            this.processName = processName + ".exe";
            this.origin = origin;
            this.frequency = frequency;
            this.maxQpc = checked(origin + frequency * seconds);
        }

        static int Find(string[] fields, string name) {
            return Array.FindIndex(fields, f => string.Equals(name, f, StringComparison.OrdinalIgnoreCase));
        }
        public void ReadRow(string line) {
            if (limit || String.IsNullOrEmpty(line) || line.Length > 2048) return;
            string[] fields = line.Split(',');
            if (!header) {
                pidIndex = Find(fields, "ProcessID"); nameIndex = Find(fields, "Application");
                chainIndex = Find(fields, "SwapChainAddress"); intervalIndex = Find(fields, "msBetweenPresents");
                timeIndex = Find(fields, "QPCTime");
                int[] indices = {pidIndex, nameIndex, chainIndex, intervalIndex, timeIndex};
                header = Array.TrueForAll(indices, i => i >= 0);
                if (header) lastIndex = Math.Max(Math.Max(pidIndex,nameIndex),Math.Max(chainIndex,Math.Max(intervalIndex,timeIndex)));
                return;
            }
            if (fields.Length <= lastIndex || !String.Equals(fields[nameIndex], processName, StringComparison.OrdinalIgnoreCase)) return;
            int pid;
            long qpc;
            double ms;
            var culture = CultureInfo.InvariantCulture;
            if (!Int32.TryParse(fields[pidIndex], NumberStyles.None, culture, out pid) || pid != targetPid ||
                !Int64.TryParse(fields[timeIndex], NumberStyles.None, culture, out qpc) || qpc <= origin || qpc >= maxQpc ||
                !Double.TryParse(fields[intervalIndex], NumberStyles.Float, culture, out ms) || !(ms > 0) ||
                ms > (qpc - origin) * 1000.0 / frequency) return;
            string chain = fields[chainIndex];
            ulong address;
            if (!chain.StartsWith("0x", StringComparison.OrdinalIgnoreCase) || chain.Length > 18 ||
                !UInt64.TryParse(chain.Substring(2), NumberStyles.HexNumber, culture, out address) || address == 0) return;
            List<Sample> samples;
            if (!chains.TryGetValue(chain, out samples)) {
                if (chains.Count >= 16) { limit = true; return; }
                chains.Add(chain, samples = new List<Sample>());
            }
            if (samples.Count > 0 && samples[samples.Count-1].qpc >= qpc) return;
            if (++retained > 1000000) { limit = true; return; }
            samples.Add(new Sample { qpc = qpc, ms = ms });
        }

        // Drain both pipes on CLR threads, without blocking the network sampling loop or writing CSV files.
        public Task Drain(Process source) {
            return Task.WhenAll(Task.Run(() => {
                string line;
                while ((line = source.StandardOutput.ReadLine()) != null) ReadRow(line);
            }), Task.Run(() => {
                string line;
                while ((line = source.StandardError.ReadLine()) != null) {
                    string lower = line.ToLowerInvariant();
                    if (lower.Contains("access denied") || lower.Contains("access is denied") ||
                        lower.Contains("privilege") || lower.Contains("permission denied")) accessDenied = true;
                }
            }));
        }

        static FrameBucket Summarize(int second, List<double> values) {
            values.Sort();
            return new FrameBucket {
                seconds = second, frameCount = values.Count, slowFrames = values.FindAll(v => v > 33.0).Count,
                p95Ms = Math.Round(values[(int)Math.Ceiling(values.Count * 0.95) - 1], 3),
                maxMs = Math.Round(values[values.Count-1], 3)
            };
        }
        public static FrameReport Unknown(string reason) {
            return new FrameReport { status = "unknown", reason = reason, timeline = new FrameBucket[0] };
        }
        public FrameReport Finish(long end) {
            if (limit) return Unknown("The frame capture exceeded its analysis limit.");
            if (accessDenied) return Unknown("Windows denied access to the frame timing trace.");
            if (!header) return Unknown("PresentMon returned no recognizable frame timing data.");
            List<Sample> primary = null;
            int first = 0, second = 0;
            foreach (List<Sample> rows in chains.Values) {
                int valid = rows.FindIndex(s => s.qpc >= end);
                if (valid < 0) valid = rows.Count;
                if (valid > first) { second = first; first = valid; primary = rows; }
                else if (valid > second) second = valid;
            }
            if (first < 20) return Unknown("Fewer than 20 game frame intervals were available in the measurement window.");
            if (second >= first * 0.8) return Unknown("Multiple game presentation streams were active and the main stream was ambiguous.");
            var groups = new SortedDictionary<int,List<double>>();
            var all = new List<double>(first);
            for (int i = 0; i < first; i++) {
                Sample sample = primary[i];
                int slot = (int)((sample.qpc - origin) / frequency);
                List<double> group;
                if (!groups.TryGetValue(slot, out group)) groups[slot] = group = new List<double>();
                group.Add(sample.ms);
                all.Add(sample.ms);
            }
            var timeline = new List<FrameBucket>();
            foreach (var group in groups) timeline.Add(Summarize(group.Key,group.Value));
            var total = Summarize(0,all);
            return new FrameReport {
                status = "measured", reason = "", frameCount = total.frameCount, p95Ms = total.p95Ms,
                maxMs = total.maxMs, slowFrames = total.slowFrames, timeline = timeline.ToArray()
            };
        }
    }
}
'@
}

function New-TaC9UnknownFrameTiming([string]$Reason) {
    [pscustomobject]@{status='unknown'; reason=$Reason; frameCount=0; p95Ms=$null; maxMs=$null; slowFrames=$null; timeline=@()}
}

function Start-TaC9Mw4FrameTiming([int]$DurationSeconds,[long]$StartQpc,[string]$RuntimeRoot) {
    $capture = @{process=$null; reader=$null; drain=$null; sessionName=$null; exe=$null; stopped=$false; reason=$null}
    $clients = @()
    try {
        if ($DurationSeconds -lt 1 -or $DurationSeconds -gt 900 -or $StartQpc -le 0) {
            $capture.reason = 'The frame timing window was unavailable.'
            return $capture
        }
        if (!$RuntimeRoot) {
            $rootSetting = Get-Variable -Name TaC9SourceRoot -Scope Script -ErrorAction SilentlyContinue
            if ($rootSetting) { $RuntimeRoot = $rootSetting.Value }
        }
        if (!$RuntimeRoot) { $capture.reason='The bundled frame timing tool was unavailable.'; return $capture }
        $exe = Join-Path $RuntimeRoot 'FrameTiming\PresentMon-2.6.1-x64.exe'
        if (!(Test-Path -LiteralPath $exe -PathType Leaf) -or
            (Get-FileHash -LiteralPath $exe -Algorithm SHA256 -ErrorAction Stop).Hash -ne '809c339627136cb618b1c702a330045614d90bed42a9a4c74f0d817d8142845a') {
            $capture.reason='The bundled frame timing tool was missing or could not be verified.'
            return $capture
        }
        $self = [Diagnostics.Process]::GetCurrentProcess()
        try { $sessionId = $self.SessionId } finally { $self.Dispose() }
        foreach ($name in Get-TaC9SessionGameNames) { $clients += [Diagnostics.Process]::GetProcessesByName($name) }
        $matches = @($clients | Where-Object { !$_.HasExited -and $_.SessionId -eq $sessionId })
        if ($matches.Count -gt 1) { $matches = @($matches | Where-Object { $_.MainWindowHandle -ne [IntPtr]::Zero }) }
        if ($matches.Count -ne 1) {
            $capture.reason='A single running Call of Duty game could not be identified in this Windows session.'
            return $capture
        }
        $target = $matches[0]
        $targetName = $target.ProcessName
        $targetId = $target.Id
        Initialize-TaC9Mw4FrameReader
        $capture.reader = [TaC9.Mw4FrameReader]::new($targetId,$targetName,$StartQpc,[Diagnostics.Stopwatch]::Frequency,$DurationSeconds)
        $capture.sessionName = 'TaC9-MW4-' + [guid]::NewGuid().ToString('N')
        $capture.exe = $exe
        $cli = [Diagnostics.Process]::new()
        $cli.StartInfo.FileName = $exe
        $cli.StartInfo.Arguments = "--process_id $targetId --session_name $($capture.sessionName) --timed $DurationSeconds --terminate_after_timed --terminate_on_proc_exit --v1_metrics --qpc_time --no_track_display --no_track_gpu --no_track_input --no_console_stats --output_stdout"
        $cli.StartInfo.UseShellExecute = $false
        $cli.StartInfo.CreateNoWindow = $true
        $cli.StartInfo.RedirectStandardOutput = $true
        $cli.StartInfo.RedirectStandardError = $true
        $capture.process = $cli
        if ($target.HasExited -or !$cli.Start()) { throw 'Frame timing target or tool unavailable.' }
        $capture.drain = $capture.reader.Drain($cli)
    } catch {
        $capture.reason='Windows could not start the game frame timing trace.'
        Stop-TaC9Mw4FrameTiming $capture
    } finally {
        foreach ($client in $clients) { $client.Dispose() }
    }
    return $capture
}

function Stop-TaC9Mw4FrameTiming($Capture) {
    if (!$Capture -or $Capture.stopped) { return }
    $Capture.stopped=$true
    $cli=$Capture.process
    if (!$cli) { return }
    try {
        if (!$cli.HasExited) {
            # PresentMon's stop command only addresses this capture's unique ETW session.
            $stop = [Diagnostics.Process]::new()
            try {
                $stop.StartInfo.FileName = $Capture.exe
                $stop.StartInfo.Arguments = "--session_name $($Capture.sessionName) --terminate_existing_session"
                $stop.StartInfo.UseShellExecute = $false
                $stop.StartInfo.CreateNoWindow = $true
                if ($stop.Start() -and !$stop.WaitForExit(2000)) { $stop.Kill() }
            } finally { $stop.Dispose() }
            if (!$cli.WaitForExit(3000)) { $cli.Kill(); $null=$cli.WaitForExit(1000) }
        }
        if ($Capture.drain) { $null=$Capture.drain.Wait(1500) }
    } catch { try { if (!$cli.HasExited) { $cli.Kill() } } catch {} }
    finally { $cli.Dispose() }
}

function Complete-TaC9Mw4FrameTiming($Capture,[long]$EndQpc=([Diagnostics.Stopwatch]::GetTimestamp())) {
    try {
        if (!$Capture) { return New-TaC9UnknownFrameTiming 'The frame timing trace was unavailable.' }
        if ($Capture.reason) { return New-TaC9UnknownFrameTiming $Capture.reason }
        $cli=$Capture.process
        if (!$cli -or $Capture.stopped) { return New-TaC9UnknownFrameTiming 'The frame timing trace was interrupted.' }
        # Allow a normally timed capture to flush before requesting an early stop.
        if (!$cli.WaitForExit(1300)) { Stop-TaC9Mw4FrameTiming $Capture }
        if (!$Capture.drain.Wait(2000)) { return New-TaC9UnknownFrameTiming 'The frame timing trace did not finish.' }
        if ($Capture.reader.accessDenied) { return New-TaC9UnknownFrameTiming 'Windows denied access to the frame timing trace.' }
        if (!$Capture.stopped -and $cli.ExitCode -ne 0) { return New-TaC9UnknownFrameTiming 'PresentMon could not complete the game frame timing trace.' }
        return $Capture.reader.Finish($EndQpc)
    } catch { return New-TaC9UnknownFrameTiming 'Windows could not read the game frame timing trace.' }
    finally { Stop-TaC9Mw4FrameTiming $Capture }
}
