# Read-only observations for the retained NVCleanstall package builder.
function Initialize-TaC9NvActivityReader {
    if ('TaC9.NvProcessActivity' -as [type]) { return }
    Add-Type -TypeDefinition @'
using System;
using System.Diagnostics;
using System.Runtime.InteropServices;
namespace TaC9 {
    public sealed class NvActivitySample {
        public ulong ReadBytes, WriteBytes;
        public double CpuSeconds;
    }
    public static class NvProcessActivity {
        [StructLayout(LayoutKind.Sequential)]
        private struct Counters {
            public ulong ReadOperations, WriteOperations, OtherOperations;
            public ulong ReadBytes, WriteBytes, OtherBytes;
        }
        [DllImport("kernel32.dll", SetLastError=true)]
        [return: MarshalAs(UnmanagedType.Bool)]
        private static extern bool GetProcessIoCounters(IntPtr process, out Counters counters);
        public static NvActivitySample Read(Process process) {
            try {
                Counters counters;
                if (!GetProcessIoCounters(process.Handle, out counters)) return null;
                process.Refresh();
                return new NvActivitySample { ReadBytes=counters.ReadBytes, WriteBytes=counters.WriteBytes,
                    CpuSeconds=process.TotalProcessorTime.TotalSeconds };
            } catch { return null; }
        }
    }
}
'@ -ErrorAction Stop
}

function Get-TaC9NvActivitySample {
    param([Diagnostics.Process]$Process)
    try {
        Initialize-TaC9NvActivityReader
        return [TaC9.NvProcessActivity]::Read($Process)
    } catch { return $null }
}

function Get-TaC9NvWaitPhase {
    param([string]$AutomationId)
    switch ($AutomationId) {
        'ButtonMinimum' { return [pscustomobject]@{ Key='COMPONENTS'; Title='Loading NVIDIA driver components'; Minimum=20; Maximum=21 } }
        'DisableInstallerTelemetry' { return [pscustomobject]@{ Key='PACKAGE'; Title='Downloading / extracting NVIDIA package'; Minimum=22; Maximum=31 } }
        'ShowInFolder' { return [pscustomobject]@{ Key='FINALIZE'; Title='Finalizing clean NVIDIA package'; Minimum=32; Maximum=38 } }
    }
    return $null
}

function ConvertTo-TaC9NvRangePercent {
    param([double]$Minimum, [double]$Maximum, [double]$Value)
    foreach ($number in @($Minimum,$Maximum,$Value)) {
        if ([double]::IsNaN($number) -or [double]::IsInfinity($number)) { return $null }
    }
    if ($Maximum -le $Minimum -or $Value -lt $Minimum -or $Value -gt $Maximum) { return $null }
    return [Math]::Round(100 * (($Value - $Minimum) / ($Maximum - $Minimum)), 1)
}

function Get-TaC9NvObservedProgress {
    param([System.Windows.Automation.AutomationElement]$Root)
    $percent = $null
    $messages = New-Object 'System.Collections.Generic.List[string]'
    if ($Root) {
        try {
            $condition = New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::ControlTypeProperty,[System.Windows.Automation.ControlType]::ProgressBar)
            $bars = $Root.FindAll([System.Windows.Automation.TreeScope]::Descendants,$condition)
            # Multiple bars may represent different tasks; do not guess an aggregate.
            if ($bars.Count -eq 1) {
                $pattern = $null
                if ($bars[0].TryGetCurrentPattern([System.Windows.Automation.RangeValuePattern]::Pattern,[ref]$pattern)) {
                    $range = $pattern.Current
                    $percent = ConvertTo-TaC9NvRangePercent $range.Minimum $range.Maximum $range.Value
                }
            }
            $condition = New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::ControlTypeProperty,[System.Windows.Automation.ControlType]::Text)
            $labels = $Root.FindAll([System.Windows.Automation.TreeScope]::Descendants,$condition)
            foreach ($label in $labels) {
                $text = ([string]$label.Current.Name -replace '[\r\n|]+',' ').Trim()
                if ($text.Length -gt 0 -and $text.Length -le 220 -and
                    $text -match '(?i)download(?:ing)?|extract(?:ing|ion)?|preparing|building|copying|\b[KMGT]i?B\s*/\s*s\b' -and
                    -not $messages.Contains($text)) {
                    $messages.Add($text)
                    if ($messages.Count -ge 2) { break }
                }
            }
        } catch { }
    }
    return [pscustomobject]@{ Percent=$percent; Text=($messages -join ' - ') }
}

function New-TaC9NvProgressState {
    param([object]$Phase)
    return [pscustomobject]@{ Percent=[int]$Phase.Minimum; LastActivity=0.0; LastObservation=''; PreviousSample=$null; PreviousElapsed=0.0 }
}

function Get-TaC9NvProgressUpdate {
    param([object]$Phase, [object]$State, [object]$Observation, [object]$Sample, [double]$ElapsedSeconds)
    $parts = New-Object 'System.Collections.Generic.List[string]'
    $parts.Add($Phase.Title)
    $activity = $false
    $observedPercent = $Observation.Percent
    if ($null -ne $observedPercent) {
        $valid = ConvertTo-TaC9NvRangePercent 0 100 ([double]$observedPercent)
        if ($null -ne $valid) {
            $State.Percent = [Math]::Max($State.Percent, [int][Math]::Floor($Phase.Minimum + ($valid / 100) * ($Phase.Maximum - $Phase.Minimum)))
            $parts.Add(('Tool step: {0:0.0}%' -f $valid))
        } else { $observedPercent = $null }
    }
    if ($null -eq $observedPercent) { $parts.Add('Tool percentage unavailable') }
    if (-not [string]::IsNullOrWhiteSpace($Observation.Text)) { $parts.Add([string]$Observation.Text) }
    $signature = [string]$observedPercent + ':' + [string]$Observation.Text
    if ($signature -ne $State.LastObservation) { $activity = $true }
    $State.LastObservation = $signature
    $interval = $ElapsedSeconds - $State.PreviousElapsed
    if ($Sample -and $State.PreviousSample -and $interval -gt 0) {
        $read = [Math]::Max(0, [double]$Sample.ReadBytes - [double]$State.PreviousSample.ReadBytes)
        $write = [Math]::Max(0, [double]$Sample.WriteBytes - [double]$State.PreviousSample.WriteBytes)
        $cpu = [Math]::Max(0, [double]$Sample.CpuSeconds - [double]$State.PreviousSample.CpuSeconds)
        # Process I/O includes disk/device/network traffic; it is not download speed.
        $parts.Add(('Process I/O read {0:0.00} MiB/s, write {1:0.00} MiB/s' -f ($read / $interval / 1MB),($write / $interval / 1MB)))
        if ($read -gt 0 -or $write -gt 0 -or $cpu -gt 0.02) { $activity = $true }
        if ($activity) { $parts.Add('Activity observed') }
        elseif ($ElapsedSeconds - $State.LastActivity -ge 60) {
            $parts.Add(('No new activity observed for {0:0}s; waiting on NVCleanstall. Check the connection if this continues' -f ($ElapsedSeconds - $State.LastActivity)))
        } else { $parts.Add('Waiting on NVCleanstall') }
    } elseif (-not $Sample) { $parts.Add('Process activity unavailable; waiting on NVCleanstall') }
    else { $parts.Add('Sampling process activity') }
    if ($activity) { $State.LastActivity = $ElapsedSeconds }
    $State.PreviousSample = $Sample
    $State.PreviousElapsed = $ElapsedSeconds
    $parts.Add(('Elapsed {0:mm\:ss}' -f [TimeSpan]::FromSeconds($ElapsedSeconds)))
    return [pscustomobject]@{ Percent=[Math]::Min($Phase.Maximum,$State.Percent); Stage=$Phase.Title;
        Detail=('NVCleanstall ' + $Phase.Key + ': ' + ($parts -join ' | ')) }
}

function Wait-TaC9NvControl {
    param(
        [Parameter(Mandatory=$true)][Diagnostics.Process]$Process,
        [string]$AutomationId,
        [string]$Name,
        [int]$TimeoutSeconds = 900,
        [string]$WaitingText = 'Waiting for NVCleanstall...'
    )
    $timer = [Diagnostics.Stopwatch]::StartNew()
    $lastUiUpdate = -10.0
    $lastLogUpdate = -30.0
    $phase = Get-TaC9NvWaitPhase $AutomationId
    $state = if ($phase) { New-TaC9NvProgressState $phase } else { $null }
    $lastDetail = $WaitingText
    try {
        while ($timer.Elapsed.TotalSeconds -lt $TimeoutSeconds) {
            $root = Get-TaC9NvRoot $Process
            if ($root) {
                Assert-TaC9NvNoError -Root $root
                $found = Find-TaC9NvControl -Root $root -AutomationId $AutomationId -Name $Name
                if ($found -and $found.Current.IsEnabled) { return $found }
            }
            $elapsed = $timer.Elapsed.TotalSeconds
            if ($elapsed - $lastUiUpdate -ge 1) {
                if ($phase) {
                    $observation = Get-TaC9NvObservedProgress -Root $root
                    $sample = Get-TaC9NvActivitySample -Process $Process
                    $update = Get-TaC9NvProgressUpdate $phase $state $observation $sample $elapsed
                    $lastDetail = $update.Detail
                    Set-TaC9AutoUiStatus -Text $update.Detail -Percent $update.Percent -Stage $update.Stage
                    if ($elapsed - $lastLogUpdate -ge 15) {
                        Write-TaC9AutoLog $update.Detail
                        $lastLogUpdate = $elapsed
                    }
                } else { Set-TaC9AutoUiStatus $WaitingText }
                $lastUiUpdate = $elapsed
            }
            [System.Windows.Forms.Application]::DoEvents()
            Start-Sleep -Milliseconds 250
        }
        throw "Timed out waiting for NVCleanstall control '$AutomationId$Name'. Last activity: $lastDetail. DDU and driver installation have not started in this package-build stage."
    } catch {
        if ($phase) { Write-TaC9AutoLog ('NVCleanstall wait stopped: ' + $_.Exception.Message + ' Last observation: ' + $lastDetail) }
        throw
    } finally { $timer.Stop() }
}
