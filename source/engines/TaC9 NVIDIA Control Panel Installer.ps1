[CmdletBinding()]
param(
    [switch]$Quiet,
    [ValidateRange(60,1800)]
    [int]$TimeoutSeconds = 600
)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Windows.Forms

function Get-TaC9NvidiaControlPanelDataRoot {
    $root = Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'TaC9\GPU Auto Install'
    if (-not (Test-Path -LiteralPath $root -PathType Container)) {
        New-Item -ItemType Directory -Path $root -Force | Out-Null
    }
    return $root
}

function Write-TaC9NvidiaControlPanelLog {
    param([string]$Message)
    try {
        $path = Join-Path (Get-TaC9NvidiaControlPanelDataRoot) 'nvidia-control-panel-installer.log'
        Add-Content -LiteralPath $path -Value ('{0}  {1}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'),$Message) -Encoding UTF8
    } catch {}
}

function Show-TaC9ForegroundMessage {
    param(
        [string]$Title,
        [string]$Message,
        [System.Windows.Forms.MessageBoxIcon]$Icon = [System.Windows.Forms.MessageBoxIcon]::Information
    )
    $owner = New-Object System.Windows.Forms.Form
    try {
        $owner.ShowInTaskbar = $false
        $owner.StartPosition = [System.Windows.Forms.FormStartPosition]::CenterScreen
        $owner.Size = New-Object Drawing.Size(1, 1)
        $owner.Opacity = 0
        $owner.TopMost = $true
        $owner.Show()
        $owner.Activate()
        [System.Windows.Forms.MessageBox]::Show(
            $owner, $Message, $Title,
            [System.Windows.Forms.MessageBoxButtons]::OK,
            $Icon) | Out-Null
    } finally {
        try { $owner.Close(); $owner.Dispose() } catch {}
    }
}

function Test-TaC9NvidiaControlPanel {
    try { if (Get-AppxPackage -Name 'NVIDIACorp.NVIDIAControlPanel' -ErrorAction SilentlyContinue) { return $true } } catch {}
    try { if (Get-AppxPackage -AllUsers -Name 'NVIDIACorp.NVIDIAControlPanel' -ErrorAction SilentlyContinue | Select-Object -First 1) { return $true } } catch {}
    try { if (Get-StartApps | Where-Object Name -Like '*NVIDIA Control Panel*' | Select-Object -First 1) { return $true } } catch {}
    foreach ($path in @(
        (Join-Path $env:ProgramFiles 'NVIDIA Corporation\Control Panel Client\nvcplui.exe'),
        (Join-Path ${env:ProgramFiles(x86)} 'NVIDIA Corporation\Control Panel Client\nvcplui.exe')
    )) {
        if ($path -and (Test-Path -LiteralPath $path -PathType Leaf)) { return $true }
    }
    return $false
}

function Open-TaC9NvidiaControlPanel {
    try {
        $app = Get-StartApps | Where-Object Name -Like '*NVIDIA Control Panel*' | Select-Object -First 1
        if ($app -and $app.AppID) {
            Start-Process explorer.exe -ArgumentList ('shell:AppsFolder\' + $app.AppID) | Out-Null
            return
        }
    } catch {}
    foreach ($path in @(
        (Join-Path $env:ProgramFiles 'NVIDIA Corporation\Control Panel Client\nvcplui.exe'),
        (Join-Path ${env:ProgramFiles(x86)} 'NVIDIA Corporation\Control Panel Client\nvcplui.exe')
    )) {
        if ($path -and (Test-Path -LiteralPath $path -PathType Leaf)) {
            Start-Process -FilePath $path | Out-Null
            return
        }
    }
}

function Invoke-TaC9NvidiaControlPanelWingetInstall {
    param([int]$MaximumSeconds)

    $winget = Get-Command winget.exe -ErrorAction SilentlyContinue
    if (-not $winget) {
        Write-TaC9NvidiaControlPanelLog 'WinGet is unavailable.'
        return [pscustomobject]@{ Started=$false; TimedOut=$false; ExitCode=$null }
    }

    $dataRoot = Get-TaC9NvidiaControlPanelDataRoot
    $stdout = Join-Path $dataRoot 'nvidia-control-panel-winget.stdout.log'
    $stderr = Join-Path $dataRoot 'nvidia-control-panel-winget.stderr.log'
    Remove-Item -LiteralPath $stdout,$stderr -Force -ErrorAction SilentlyContinue
    $arguments = @(
        'install','--id','9NF8H0H7WMLT','--exact','--source','msstore','--silent',
        '--accept-source-agreements','--accept-package-agreements','--disable-interactivity'
    )

    Write-TaC9NvidiaControlPanelLog ("Starting one bounded WinGet Microsoft Store install; timeout={0}s." -f $MaximumSeconds)
    try {
        $process = Start-Process -FilePath $winget.Source -ArgumentList $arguments -WindowStyle Hidden -PassThru -RedirectStandardOutput $stdout -RedirectStandardError $stderr
    } catch {
        Write-TaC9NvidiaControlPanelLog ('Could not start WinGet: ' + $_.Exception.Message)
        return [pscustomobject]@{ Started=$false; TimedOut=$false; ExitCode=$null }
    }

    $watch = [Diagnostics.Stopwatch]::StartNew()
    $nextLogSecond = 30
    while (-not $process.HasExited -and $watch.Elapsed.TotalSeconds -lt $MaximumSeconds) {
        Start-Sleep -Milliseconds 500
        try { $process.Refresh() } catch {}
        if ($watch.Elapsed.TotalSeconds -ge $nextLogSecond) {
            Write-TaC9NvidiaControlPanelLog ('WinGet is still running; elapsed=' + $watch.Elapsed.ToString('mm\:ss') + '.')
            $nextLogSecond += 30
        }
    }

    $timedOut = -not $process.HasExited
    if ($timedOut) {
        Write-TaC9NvidiaControlPanelLog ('WinGet reached the bounded timeout after ' + $watch.Elapsed.ToString('mm\:ss') + '; stopping that install attempt.')
        try { $process.Kill() } catch {}
        try { [void]$process.WaitForExit(10000) } catch {}
    }

    $exitCode = $null
    if ($process.HasExited) {
        try { $exitCode = $process.ExitCode } catch {}
    }
    Write-TaC9NvidiaControlPanelLog ('WinGet finished; exit code=' + [string]$exitCode + '; timed out=' + [string]$timedOut + '.')
    return [pscustomobject]@{ Started=$true; TimedOut=$timedOut; ExitCode=$exitCode }
}

Write-TaC9NvidiaControlPanelLog ('Helper started; quiet=' + [string][bool]$Quiet + '; timeout=' + $TimeoutSeconds + 's.')
if (-not (Test-TaC9NvidiaControlPanel)) {
    $installResult = Invoke-TaC9NvidiaControlPanelWingetInstall -MaximumSeconds $TimeoutSeconds
    Start-Sleep -Seconds 3
}

if (Test-TaC9NvidiaControlPanel) {
    Write-TaC9NvidiaControlPanelLog 'NVIDIA Control Panel installation was detected successfully.'
    if (-not $Quiet) {
        Show-TaC9ForegroundMessage -Title 'NVIDIA Control Panel Installed' -Message 'NVIDIA Control Panel is installed. It will open once so you can accept its terms and initialize it.'
        Open-TaC9NvidiaControlPanel
    }
    exit 0
}

$exitCode = if ($installResult -and $installResult.TimedOut) { 3 } else { 2 }
Write-TaC9NvidiaControlPanelLog ('NVIDIA Control Panel is still missing; helper exit code=' + $exitCode + '.')
if (-not $Quiet) {
    Show-TaC9ForegroundMessage -Title 'NVIDIA Control Panel Still Missing' -Message 'The automatic Microsoft Store install did not finish. The official NVIDIA Control Panel page will open so you can install it manually.' -Icon Warning
    Start-Process 'https://apps.microsoft.com/detail/9nf8h0h7wmlt' | Out-Null
}
exit $exitCode
