[CmdletBinding()]
param(
    [string]$PackageRoot = '',
    [ValidateSet('fresh','auto','16','32','64')]
    [string]$Action = 'fresh'
)

$ErrorActionPreference = 'Stop'
if ([string]::IsNullOrWhiteSpace($PackageRoot)) {
    $PackageRoot = Join-Path $PSScriptRoot '..\build\release\payload\TaC9'
}
$root = [IO.Path]::GetFullPath($PackageRoot)
$gateway = Join-Path $root 'TaC9 Premium Gateway.exe'
if (-not (Test-Path -LiteralPath $gateway -PathType Leaf)) { throw "Premium gateway not found: $gateway" }

try {
    Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class TaC9IslcNativeTestWindow {
    [DllImport("user32.dll")]
    [return: MarshalAs(UnmanagedType.Bool)]
    public static extern bool IsIconic(IntPtr hWnd);
}
'@ -ErrorAction SilentlyContinue
} catch {}

function Get-RealIslcProcesses {
    $processList = New-Object System.Collections.Generic.List[object]
    foreach ($process in Get-Process -ErrorAction SilentlyContinue) {
        try {
            $path = [string]$process.Path
            if ([string]::IsNullOrWhiteSpace($path)) { continue }
            $name = [IO.Path]::GetFileName($path)
            if ($name -match '(?i)^Intelligent standby list cleaner ISLC\.exe$|^ISLC\.exe$') {
                $processList.Add($process)
            }
        } catch {}
    }
    return @($processList.ToArray())
}

$desktop = [Environment]::GetFolderPath('Desktop')
$desktopIslc = [IO.Path]::GetFullPath((Join-Path $desktop 'TaC-_-9s Opti Folder\ISLC'))
if (-not $desktopIslc.StartsWith(([IO.Path]::GetFullPath($desktop).TrimEnd('\') + '\'), [StringComparison]::OrdinalIgnoreCase)) {
    throw 'The ISLC test folder resolved outside the current user desktop.'
}
New-Item -ItemType Directory -Path $desktopIslc -Force | Out-Null
$probe = Join-Path $desktopIslc ('TaC9-old-config-probe-' + [guid]::NewGuid().ToString('N') + '.ini')
Set-Content -LiteralPath $probe -Value 'old-config-probe=true' -Encoding ASCII -Force

$testRoot = Join-Path $env:TEMP ('tac9-islc-fresh-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $testRoot -Force | Out-Null
$request = Join-Path $testRoot 'request.json'
$resultPath = Join-Path $testRoot 'result.json'
$progressPath = Join-Path $testRoot 'progress.txt'
[IO.File]::WriteAllText($request, '{}', [Text.UTF8Encoding]::new($false))

function Quote-Argument([string]$Value) {
    return '"' + ([string]$Value).Replace('"', '\"') + '"'
}
$argumentValues = @(
    'premium-launch', 'islc',
    'premium-action', $Action,
    'premium-request-file', $request,
    'premium-result-file', $resultPath,
    'progress-file', $progressPath
)
$arguments = ($argumentValues | ForEach-Object { Quote-Argument ([string]$_) }) -join ' '

$started = Get-Date
$startInfo = [Diagnostics.ProcessStartInfo]::new()
$startInfo.FileName = $gateway
$startInfo.WorkingDirectory = $root
$startInfo.Arguments = $arguments
$startInfo.UseShellExecute = $false
$startInfo.CreateNoWindow = $true
$startInfo.WindowStyle = [Diagnostics.ProcessWindowStyle]::Hidden
$process = [Diagnostics.Process]::Start($startInfo)
if ($null -eq $process) { throw 'The premium ISLC gateway did not start.' }
$timedOut = -not $process.WaitForExit(120000)
if ($timedOut) {
    try { $process.Kill() } catch {}
    throw "ISLC action '$Action' exceeded its two-minute native gateway test timeout."
}
$process.WaitForExit()

$result = $null
if (Test-Path -LiteralPath $resultPath -PathType Leaf) {
    $result = Get-Content -LiteralPath $resultPath -Raw | ConvertFrom-Json
}
$progress = if (Test-Path -LiteralPath $progressPath -PathType Leaf) { (Get-Content -LiteralPath $progressPath -Raw).Trim() } else { '' }
$islcProcesses = @(Get-RealIslcProcesses)
$processStates = @(foreach ($islc in $islcProcesses) {
    $islc.Refresh()
    $handle = [IntPtr]$islc.MainWindowHandle
    $iconic = $false
    if ($handle -ne [IntPtr]::Zero) {
        try { $iconic = [TaC9IslcNativeTestWindow]::IsIconic($handle) } catch {}
    }
    [pscustomobject]@{
        Id = [int]$islc.Id
        Path = [string]$islc.Path
        MainWindowHandle = [long]$handle
        MinimizedOrHidden = ($handle -eq [IntPtr]::Zero -or $iconic)
    }
})

$tasks = @()
try {
    $tasks = @(Get-ScheduledTask -ErrorAction SilentlyContinue | Where-Object {
        $task = $_
        $actionText = (@($task.Actions) | ForEach-Object { ([string]$_.Execute + ' ' + [string]$_.Arguments) }) -join ' '
        $actionText -match '(?i)ISLC|Intelligent\s+standby\s+list'
    } | ForEach-Object { [string]$_.TaskPath + [string]$_.TaskName })
} catch {}

$expectedProfile = switch ($Action) {
    '16' { [pscustomobject]@{ ListSize='14000'; FreeMemory='1024' } }
    '64' { [pscustomobject]@{ ListSize='32768'; FreeMemory='30000' } }
    default { [pscustomobject]@{ ListSize='18000'; FreeMemory='15000' } }
}

$passed = $process.ExitCode -eq 0 -and
    $null -ne $result -and
    $result.success -eq $true -and
    $result.data.monitoring -eq $true -and
    $result.data.minimized -eq $true -and
    [string]$result.data.listSize -eq $expectedProfile.ListSize -and
    [string]$result.data.freeMemory -eq $expectedProfile.FreeMemory -and
    [string]$result.data.timer -eq '0.5000' -and
    [string]$result.data.polling -eq '1000' -and
    -not (Test-Path -LiteralPath $probe) -and
    $progress -match '^100\|' -and
    $processStates.Count -eq 1 -and
    @($processStates | Where-Object { -not $_.MinimizedOrHidden }).Count -eq 0 -and
    $tasks.Count -le 1

$report = [pscustomobject]@{
    Passed = $passed
    Action = $Action
    GatewayExitCode = [int]$process.ExitCode
    ElapsedMs = [int]((Get-Date) - $started).TotalMilliseconds
    Result = $result
    Progress = $progress
    OldConfigProbeRemoved = (-not (Test-Path -LiteralPath $probe))
    IslcProcessCount = [int]$processStates.Count
    IslcProcesses = @($processStates)
    IslcStartupTaskCount = [int]$tasks.Count
    IslcStartupTasks = @($tasks)
}
$report | ConvertTo-Json -Depth 8

Remove-Item -LiteralPath $testRoot -Recurse -Force -ErrorAction SilentlyContinue
if (-not $passed) { exit 1 }
