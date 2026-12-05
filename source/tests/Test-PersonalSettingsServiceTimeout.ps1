[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 2.0

$projectRoot = Split-Path -Parent $PSScriptRoot
$workspaceRoot = [IO.Path]::GetFullPath((Join-Path $projectRoot '..\..'))
$sourcePath = Join-Path $workspaceRoot 'build\tac9-ltsc25h2-8457-fat32-repair-2026-08\app-build\prepared-sources\TaC9 Windows.ps1'
$source = [IO.File]::ReadAllText($sourcePath)

$required = @(
    'function Invoke-ServiceStateBounded',
    'WaitForExit([Math]::Max(250,`$TimeoutMilliseconds))',
    'Invoke-ServiceStateBounded `$actual `$true 1500',
    'The state request was released without blocking Personal Settings'
)
foreach ($needle in $required) {
    if (-not $source.Contains($needle)) { throw "Missing Personal Settings timeout safeguard: $needle" }
}
if ($source.Contains('Start-Service -Name `$actual -ErrorAction SilentlyContinue')) {
    throw 'The generated Personal Settings service loop still contains an unbounded Start-Service call.'
}

$runnerStart = $source.IndexOf('function New-TaC9PersonalSettingsRunner {',[StringComparison]::Ordinal)
$runnerEnd = $source.IndexOf('function Invoke-TaC9PersonalSettingsProfile {',[Math]::Max(0,$runnerStart + 1),[StringComparison]::Ordinal)
if ($runnerStart -lt 0 -or $runnerEnd -le $runnerStart) { throw 'Could not isolate New-TaC9PersonalSettingsRunner.' }
$runnerSource = $source.Substring($runnerStart,$runnerEnd - $runnerStart)
$matches = [regex]::Matches($runnerSource, '(?s)\$content\s*=\s*@"\r?\n(?<body>.*?)\r?\n"@')
$template = @($matches | ForEach-Object { $_.Groups['body'].Value } | Where-Object { $_ -like '*function Invoke-ServiceStateBounded*' } | Select-Object -First 1)
if (-not $template -or $template.Count -ne 1) { throw 'Could not isolate the generated Personal Settings worker template.' }
$expandedWorker = [regex]::Replace([string]$template[0], '`\$', '$')

$tokens = $null
$parseErrors = $null
[void][Management.Automation.Language.Parser]::ParseInput($expandedWorker, [ref]$tokens, [ref]$parseErrors)
if ($parseErrors.Count) {
    $details = $parseErrors | ForEach-Object { "line $($_.Extent.StartLineNumber): $($_.Message)" }
    throw "Generated Personal Settings worker does not parse:`n$($details -join "`n")"
}

$helperMatch = [regex]::Match($expandedWorker, '(?s)(function Find-ServiceMatch\s*\{.*?\}\r?\n)(function Invoke-ServiceStateBounded\s*\{.*?\}\r?\n)function ScConfigQuiet')
if (-not $helperMatch.Success) { throw 'Could not isolate the bounded service helper for execution.' }
. ([scriptblock]::Create($helperMatch.Groups[1].Value + $helperMatch.Groups[2].Value))

# Keep this a deterministic unit test. A machine with a service stuck in
# StartPending can make the Win32_Service provider itself block indefinitely.
function Find-ServiceMatch { param([string]$WantedName) return $null }

$watch = [Diagnostics.Stopwatch]::StartNew()
$result = Invoke-ServiceStateBounded -ServiceName 'TaC9_Service_That_Does_Not_Exist' -ShouldRun $true -TimeoutMilliseconds 300
$watch.Stop()
if ($watch.Elapsed.TotalSeconds -gt 3) { throw "Bounded service helper took $([Math]::Round($watch.Elapsed.TotalSeconds, 2)) seconds." }
if ([string]::IsNullOrWhiteSpace([string]$result)) { throw 'Bounded service helper returned no state.' }

Write-Host ("PASS generated worker parses and missing-service request returned '{0}' in {1:N2}s." -f $result, $watch.Elapsed.TotalSeconds)
