[CmdletBinding()]
param([switch]$Fixture, [string]$HandleFile, [switch]$Indeterminate, [switch]$Multiple)
$ErrorActionPreference = 'Stop'
if ($Fixture) {
    Add-Type -AssemblyName PresentationFramework, WindowsBase
    $form = New-Object Windows.Window
    $form.Title = 'TaC9 progress test fixture - no installer'
    $form.ShowInTaskbar = $false
    $form.ShowActivated = $false
    $form.Left = -30000
    $form.Top = -30000
    $form.Width = 360
    $form.Height = 180
    $panel = New-Object Windows.Controls.StackPanel
    $form.Content = $panel
    $label = New-Object Windows.Controls.TextBlock
    $label.Text = 'Downloading NVIDIA package'
    $label.Width = 280
    $bar = New-Object Windows.Controls.ProgressBar
    $bar.Height = 30
    $bar.Maximum = 200
    $bar.Value = 126
    if ($Indeterminate) { $bar.IsIndeterminate = $true }
    [void]$panel.Children.Add($label)
    [void]$panel.Children.Add($bar)
    if ($Multiple) {
        $second = New-Object Windows.Controls.ProgressBar
        $second.Height = 30
        [void]$panel.Children.Add($second)
    }
    $form.Add_ContentRendered({ $helper = New-Object Windows.Interop.WindowInteropHelper($form); [IO.File]::WriteAllText($HandleFile, $helper.Handle.ToInt64().ToString()) })
    $timer = New-Object Windows.Threading.DispatcherTimer
    $timer.Interval = [TimeSpan]::FromSeconds(45)
    $timer.Add_Tick({ $form.Close() })
    $timer.Start()
    [void]$form.ShowDialog()
    $timer.Stop()
    exit
}
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes, System.Windows.Forms
. (Join-Path $PSScriptRoot '../src/PremiumNvProgress.ps1')
$script:assertions = 0
function Assert($condition, [string]$message) {
    $script:assertions++
    if (-not $condition) { throw $message }
}
function Observe($value, $text = 'Downloading driver') { [pscustomobject]@{ Percent=$value; Text=$text } }
function Sample($read, $write, $cpu = 0) { [pscustomobject]@{ ReadBytes=$read; WriteBytes=$write; CpuSeconds=$cpu } }
$phase = Get-TaC9NvWaitPhase 'DisableInstallerTelemetry'
Assert ($phase.Minimum -eq 22 -and $phase.Maximum -eq 31) 'Package stage must remain WHQL, not DDU.'
Assert ($null -eq (Get-TaC9NvWaitPhase 'RadioPickVersion')) 'Unrelated wait should keep original behavior.'
Assert ((Get-TaC9NvWaitPhase 'ButtonMinimum').Minimum -eq 20) 'Component page should leave preflight.'
Assert ((Get-TaC9NvWaitPhase 'ShowInFolder').Maximum -lt 39) 'Finalization cannot claim package validation.'
foreach ($case in @(@(0,200,126,63),@(10,110,60,50),@(0,100,0,0),@(0,100,100,100))) {
    Assert ((ConvertTo-TaC9NvRangePercent $case[0] $case[1] $case[2]) -eq $case[3]) 'Incorrect range normalization.'
}
foreach ($case in @(@(0,0,0),@(100,0,10),@(0,100,-1),@(0,100,101),@(0,100,[double]::NaN),@(0,[double]::PositiveInfinity,10))) {
    Assert ($null -eq (ConvertTo-TaC9NvRangePercent $case[0] $case[1] $case[2])) 'Invalid progress was accepted.'
}
$state = New-TaC9NvProgressState $phase
$update = Get-TaC9NvProgressUpdate $phase $state (Observe $null) (Sample 0 0) 0
Assert ($update.Percent -eq 22 -and $update.Detail -match 'percentage unavailable') 'Unknown total invented progress.'
$update = Get-TaC9NvProgressUpdate $phase $state (Observe $null) (Sample 8MB 4MB) 2
Assert ($update.Percent -eq 22) 'I/O bytes invented percentage.'
Assert ($update.Detail -match 'read 4.00 MiB/s, write 2.00 MiB/s') 'Process I/O rate conversion failed.'
Assert ($update.Detail -match 'Activity observed' -and $update.Detail -notmatch 'download speed') 'I/O was mislabeled.'
$update = Get-TaC9NvProgressUpdate $phase $state (Observe 50) (Sample 8MB 4MB) 3
Assert ($update.Percent -eq 26 -and $update.Detail -match 'Tool step: 50.0%') 'Measured progress did not map to phase.'
$update = Get-TaC9NvProgressUpdate $phase $state (Observe 5 'Extracting driver') (Sample 8MB 4MB 1) 4
Assert ($update.Percent -eq 26) 'Tool reset regressed overall phase progress.'
Assert ($update.Detail -match 'Activity observed') 'CPU/extraction activity was not recognized.'
$update = Get-TaC9NvProgressUpdate $phase $state (Observe 100) (Sample 8MB 4MB 1) 5
Assert ($update.Percent -eq 31 -and $update.Percent -lt 39) 'Tool 100% was mistaken for verified package.'
$update = Get-TaC9NvProgressUpdate $phase $state (Observe 100) (Sample 8MB 4MB 1) 70
Assert ($update.Detail -match 'No new activity observed' -and $update.Detail -notmatch 'failed|stopped|finished') 'Quiet period was presented as failure/completion.'
$update = Get-TaC9NvProgressUpdate $phase $state (Observe 100) $null 75
Assert ($update.Detail -match 'activity unavailable' -and $update.Detail -notmatch 'No new activity') 'Unavailable counters treated as idle.'
$update = Get-TaC9NvProgressUpdate $phase $state (Observe 100) (Sample 9MB 5MB 1) 76
Assert ($update.Detail -notmatch 'NaN|Infinity') 'Missing sample corrupted rates.'
$update = Get-TaC9NvProgressUpdate $phase $state (Observe $null) (Sample 0 0 0) 77
Assert ($update.Detail -notmatch 'read -|write -') 'Counter reset produced negative rate.'
foreach ($bad in @(-1,101,[double]::NaN,[double]::PositiveInfinity)) {
    $state = New-TaC9NvProgressState $phase
    $update = Get-TaC9NvProgressUpdate $phase $state (Observe $bad) $null 0
    Assert ($update.Percent -eq 22 -and $update.Detail -match 'percentage unavailable') 'Invalid reported percent moved progress.'
}

$output = Join-Path $PSScriptRoot '../test-artifacts/nv-package-progress'
New-Item -ItemType Directory -Path $output -Force | Out-Null
foreach ($style in @('Determinate','Indeterminate','Multiple')) {
    $handlePath = Join-Path ([IO.Path]::GetFullPath($output)) ([guid]::NewGuid().ToString('N') + '.handle')
    $args = @('-NoProfile','-NonInteractive','-File',('"'+$PSCommandPath+'"'),'-Fixture','-HandleFile',('"'+$handlePath+'"'))
    if ($style -ne 'Determinate') { $args += '-' + $style }
    $process = Start-Process -FilePath "$env:WINDIR/System32/WindowsPowerShell/v1.0/powershell.exe" -ArgumentList $args -WindowStyle Hidden -PassThru
    try {
        $deadline = [datetime]::UtcNow.AddSeconds(12)
        while (-not (Test-Path -LiteralPath $handlePath) -and [datetime]::UtcNow -lt $deadline) { Start-Sleep -Milliseconds 100 }
        if (-not (Test-Path -LiteralPath $handlePath)) { throw 'Fixture did not start.' }
        $handle = [IntPtr][long]([IO.File]::ReadAllText($handlePath))
        $root = [Windows.Automation.AutomationElement]::FromHandle($handle)
        $reading = Get-TaC9NvObservedProgress $root
        if ($reading.Text -notmatch 'Downloading NVIDIA package') {
            $root.FindAll([Windows.Automation.TreeScope]::Descendants,[Windows.Automation.Condition]::TrueCondition) | ForEach-Object { [pscustomobject]@{ Name=$_.Current.Name; Type=$_.Current.ControlType.ProgrammaticName } } | Format-Table | Out-Host
        }
        Assert ($reading.Text -match 'Downloading NVIDIA package') 'Native status text not observed.'
        Assert ($(if ($style -eq 'Determinate') { $reading.Percent -eq 63 } else { $null -eq $reading.Percent })) ('Invalid native progress interpretation: ' + $style)
        Assert ($null -ne (Get-TaC9NvActivitySample $process)) 'Read-only process counters unavailable for fixture.'
    } finally {
        if (-not $process.HasExited) { Stop-Process -Id $process.Id }
        $process.Dispose()
        if (Test-Path -LiteralPath $handlePath) { Remove-Item -LiteralPath $handlePath }
    }
}

# Exercise the wait-loop contracts with a controlled process and no installer.
$script:logs = New-Object 'System.Collections.Generic.List[string]'
$script:statuses = New-Object 'System.Collections.Generic.List[object]'
function Write-TaC9AutoLog { param($Message) $script:logs.Add([string]$Message) }
function Set-TaC9AutoUiStatus { param($Text,$Percent=-1,$Stage) $script:statuses.Add(@($Text,$Percent,$Stage)) }
function Get-TaC9NvRoot { param($Process) if ($script:simulateExit) { throw 'NVCleanstall closed before the clean driver package was ready.' }; return $null }
$self = Get-Process -Id $PID
$errorText = ''
try { Wait-TaC9NvControl -Process $self -AutomationId 'DisableInstallerTelemetry' -TimeoutSeconds 1 } catch { $errorText = $_.Exception.Message }
Assert ($errorText -match 'Timed out' -and $script:statuses.Count -ge 1) 'Wait timeout/status contract failed.'
Assert ($script:logs.Count -ge 2 -and $script:logs[0] -match '^NVCleanstall PACKAGE:') 'Periodic/terminal logging missing.'
Assert ($script:statuses[0][1] -eq 22) 'Waiting still presented as 11% preflight.'
$script:simulateExit = $true
try { Wait-TaC9NvControl -Process $self -AutomationId 'ShowInFolder' } catch { $errorText = $_.Exception.Message }
Assert ($errorText -match 'closed before') 'Unexpected exit was hidden.'

$tokens = $null; $parseErrors = $null
$common = [Management.Automation.Language.Parser]::ParseFile((Join-Path $PSScriptRoot '../src/PremiumHeadlessCommon.ps1'),[ref]$tokens,[ref]$parseErrors)
$writer = @($common.FindAll({param($node) $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Write-TaC9PremiumChildProgress'},$true))
Invoke-Expression $writer[0].Extent.Text
function Get-TaC9PremiumArg { param($Name) return (Join-Path $output 'transport.progress') }
$adapter = [Management.Automation.Language.Parser]::ParseFile((Join-Path $PSScriptRoot '../src/PremiumGpuAction.ps1'),[ref]$tokens,[ref]$parseErrors)
$status = @($adapter.FindAll({param($node) $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Set-TaC9AutoUiStatus'},$true))
Invoke-Expression $status[0].Extent.Text
Set-TaC9AutoUiStatus -Text 'NVCleanstall PACKAGE: Tool step: 25.0% | Process I/O read 2.50 MiB/s | Elapsed 00:12' -Percent 24 -Stage 'Downloading / extracting NVIDIA package'
$wire = ([IO.File]::ReadAllText((Join-Path $output 'transport.progress')).Trim([char]0xFEFF).Trim()) -split '\|',3
Assert ($wire.Count -eq 3 -and $wire[0] -eq '24' -and $wire[1] -eq 'Downloading / extracting NVIDIA package') 'Gateway progress protocol changed.'
Assert ($wire[2] -match '^NVCleanstall PACKAGE:' -and $wire[2] -match 'Elapsed 00:12') 'Activity detail lost during serialization.'
Assert ($script:TaC9PremiumLastProgress -eq 24) 'Native last-progress state changed.'

$result = [ordered]@{ passed=$true; assertions=$assertions; powershell=$PSVersionTable.PSVersion.ToString(); nativeProgressFixtures=@('determinate','indeterminate','multiple'); installerExecuted=$false; settingsChanged=$false }
$result | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $output ('result-PS'+$PSVersionTable.PSVersion.Major+'.json')) -Encoding UTF8
Write-Output ("PASS: {0} NVCleanstall progress assertions; native read-only fixtures; no driver install or system changes." -f $assertions)
