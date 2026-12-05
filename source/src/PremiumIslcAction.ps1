# Premium ISLC commands run before the retained guide message loop. Only the
# real ISLC utility (or Explorer for an explicitly requested folder) may show.
function Remove-TaC9PremiumIslcMutableState {
    $removedConfigs = 0
    $removedTasks = 0
    $removedRunValues = 0
    $configRoots = @(
        $ISLCDesktopFolder,
        (Join-Path ([Environment]::GetFolderPath('Desktop')) 'ISLC'),
        (Join-Path $env:LOCALAPPDATA 'Wagnardsoft\ISLC'),
        (Join-Path $env:APPDATA 'Wagnardsoft\ISLC'),
        (Join-Path $env:LOCALAPPDATA 'TaC9\ISLC')
    ) | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_) } | Select-Object -Unique

    foreach ($root in $configRoots) {
        if (-not (Test-Path -LiteralPath $root -PathType Container)) { continue }
        Get-ChildItem -LiteralPath $root -Recurse -File -ErrorAction SilentlyContinue |
            Where-Object { $_.Name -match '(?i)^(config.*\.json|.*\.(ini|cfg|xml))$' } |
            ForEach-Object {
                try {
                    Remove-Item -LiteralPath $_.FullName -Force -ErrorAction Stop
                    $removedConfigs++
                } catch {}
            }
    }

    try {
        Get-ScheduledTask -ErrorAction SilentlyContinue | Where-Object {
            $task = $_
            $actionText = (@($task.Actions) | ForEach-Object { ([string]$_.Execute + ' ' + [string]$_.Arguments) }) -join ' '
            ([string]$task.TaskName -match '(?i)ISLC|Intelligent\s+standby\s+list') -and $actionText -match '(?i)ISLC|Intelligent\s+standby\s+list'
        } | ForEach-Object {
            try {
                Unregister-ScheduledTask -TaskName $_.TaskName -TaskPath $_.TaskPath -Confirm:$false -ErrorAction Stop
                $removedTasks++
            } catch {}
        }
    } catch {}

    foreach ($runPath in @(
        'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run',
        'HKLM:\Software\Microsoft\Windows\CurrentVersion\Run'
    )) {
        try {
            $runKey = Get-ItemProperty -LiteralPath $runPath -ErrorAction Stop
            foreach ($property in $runKey.PSObject.Properties) {
                if ($property.Name -match '^PS' -or [string]$property.Value -notmatch '(?i)ISLC|Intelligent\s+standby\s+list') { continue }
                Remove-ItemProperty -LiteralPath $runPath -Name $property.Name -Force -ErrorAction Stop
                $removedRunValues++
            }
        } catch {}
    }

    return [pscustomobject]@{
        ConfigsRemoved = $removedConfigs
        TasksRemoved = $removedTasks
        RunValuesRemoved = $removedRunValues
    }
}

function Get-TaC9PremiumIslcConfig {
    param([string]$ExePath)
    if ([string]::IsNullOrWhiteSpace($ExePath)) { return $null }
    $path = Join-Path (Split-Path -Parent $ExePath) 'config.json'
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { return $null }
    try { return (Get-Content -LiteralPath $path -Raw -ErrorAction Stop | ConvertFrom-Json) } catch { return $null }
}

function Write-TaC9PremiumIslcConfig {
    param([Parameter(Mandatory)][string]$ExePath, [Parameter(Mandatory)]$Profile)
    $configPath = Join-Path (Split-Path -Parent $ExePath) 'config.json'
    $timer = 0.5
    [void][double]::TryParse(([string]$Profile.Timer).Replace(',', '.'), [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$timer)
    $settings = [ordered]@{
        StandbyListValue = [string]$Profile.ListSize
        FreeMemoryValue = [string]$Profile.FreeMemory
        StartMinimized = $true
        AlwaysOnTop = $false
        CustomTimer = $true
        WantedResolution = [single]$timer
        PollingRateSTR = [string]$Profile.Polling
        ExclusionList = @()
        DarkMode = $false
        HotkeyEnabled = $false
        HotkeyModifiers = 3
        HotkeyVKey = 80
    }
    $temporary = $configPath + '.tac9-' + [guid]::NewGuid().ToString('N')
    try {
        $json = $settings | ConvertTo-Json -Depth 5
        [IO.File]::WriteAllText($temporary, $json, [Text.UTF8Encoding]::new($false))
        Move-Item -LiteralPath $temporary -Destination $configPath -Force
    } finally {
        Remove-Item -LiteralPath $temporary -Force -ErrorAction SilentlyContinue
    }
    return $configPath
}

function Set-TaC9PremiumIslcStartup {
    param([Parameter(Mandatory)][string]$ExePath)
    $taskName = 'Intelligent StandbyList Cleaner'
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent().Name
    $action = New-ScheduledTaskAction -Execute $ExePath -WorkingDirectory (Split-Path -Parent $ExePath)
    $trigger = New-ScheduledTaskTrigger -AtLogOn -User $identity
    $principal = New-ScheduledTaskPrincipal -UserId $identity -LogonType Interactive -RunLevel Highest
    $settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -MultipleInstances IgnoreNew
    Register-ScheduledTask -TaskName $taskName -Action $action -Trigger $trigger -Principal $principal -Settings $settings -Description 'Starts the verified ISLC utility minimized with monitoring enabled.' -Force -ErrorAction Stop | Out-Null
    return $taskName
}

function Get-TaC9PremiumTimerResolutionMs {
    try {
        if (-not ('TaC9PremiumTimerResolution' -as [type])) {
            Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class TaC9PremiumTimerResolution {
    [DllImport("ntdll.dll")]
    public static extern uint NtQueryTimerResolution(out uint minimum, out uint maximum, out uint current);
}
'@ -ErrorAction Stop
        }
        [uint32]$minimum = 0
        [uint32]$maximum = 0
        [uint32]$current = 0
        $status = [TaC9PremiumTimerResolution]::NtQueryTimerResolution([ref]$minimum, [ref]$maximum, [ref]$current)
        if ($status -ne 0) { return $null }
        return ([double]$current / 10000.0)
    } catch { return $null }
}

function Invoke-TaC9PremiumIslcProfile {
    param([Parameter(Mandatory)]$Profile)

    Write-TaC9PremiumChildProgress 16 'Resetting old ISLC state' 'Closing old copies and removing ISLC-owned configuration and duplicate startup entries.'
    $reset = Reset-TaC9ISLCBeforeApply -DeleteConfigs $false
    $clearedBefore = Remove-TaC9PremiumIslcMutableState

    Write-TaC9PremiumChildProgress 34 'Preparing current verified ISLC' 'Replacing stale program files with the newest verified portable tool copy.'
    $prepared = Copy-PreExtractedISLCToDesktop
    if (-not $prepared) { throw 'The current verified ISLC package could not be prepared.' }
    $exe = Find-ISLCExe
    if ([string]::IsNullOrWhiteSpace([string]$exe) -or -not (Test-Path -LiteralPath $exe -PathType Leaf)) {
        throw 'ISLC could not be prepared from the verified current copy.'
    }
    $clearedAfter = Remove-TaC9PremiumIslcMutableState

    Write-TaC9PremiumChildProgress 52 'Applying detected RAM profile' ("Writing {0} MB list, {1} MB free memory, {2} ms timer, and {3} ms polling to a clean ISLC configuration." -f $Profile.ListSize,$Profile.FreeMemory,$Profile.Timer,$Profile.Polling)
    $configPath = Write-TaC9PremiumIslcConfig -ExePath $exe -Profile $Profile
    $taskName = Set-TaC9PremiumIslcStartup -ExePath $exe

    Write-TaC9PremiumChildProgress 74 'Starting ISLC monitoring' 'Launching the verified utility with its built-in minimized auto-start monitoring mode.'
    $launched = Start-Process -FilePath $exe -WorkingDirectory (Split-Path -Parent $exe) -PassThru -ErrorAction Stop
    $running = @()
    $deadline = (Get-Date).AddSeconds(15)
    do {
        Start-Sleep -Milliseconds 250
        $running = @(Get-Process -ErrorAction SilentlyContinue | Where-Object {
            try {
                (Test-TaC9RealISLCProcess $_) -and [string]::Equals([string]$_.Path, [string]$exe, [StringComparison]::OrdinalIgnoreCase)
            } catch { $false }
        })
    } while ($running.Count -eq 0 -and (Get-Date) -lt $deadline)
    if ($running.Count -ne 1) { throw "Fresh ISLC did not leave exactly one verified utility instance running. Count: $($running.Count)" }

    $timerResolution = $null
    $timerDeadline = (Get-Date).AddSeconds(8)
    do {
        Start-Sleep -Milliseconds 250
        $timerResolution = Get-TaC9PremiumTimerResolutionMs
    } while (($null -eq $timerResolution -or $timerResolution -gt 0.51) -and (Get-Date) -lt $timerDeadline)

    Write-TaC9PremiumChildProgress 94 'Verifying and minimizing ISLC' 'Reading back the clean configuration, confirming the active timer, and checking the real utility window state.'
    $saved = Get-TaC9PremiumIslcConfig -ExePath $exe
    if ($null -eq $saved) { throw 'ISLC started, but its clean configuration could not be read back.' }
    $valuesVerified =
        [string]$saved.StandbyListValue -eq [string]$Profile.ListSize -and
        [string]$saved.FreeMemoryValue -eq [string]$Profile.FreeMemory -and
        [string]$saved.PollingRateSTR -eq [string]$Profile.Polling -and
        [math]::Abs(([double]$saved.WantedResolution) - 0.5) -lt 0.00001 -and
        [bool]$saved.CustomTimer -and
        [bool]$saved.StartMinimized
    if (-not $valuesVerified) {
        throw ("ISLC configuration read-back did not match the selected profile: {0} / {1} / {2} / {3}" -f $saved.StandbyListValue,$saved.FreeMemoryValue,$saved.WantedResolution,$saved.PollingRateSTR)
    }

    $minimized = $true
    foreach ($item in $running) {
        try {
            $item.Refresh()
            if ($item.MainWindowHandle -ne [IntPtr]::Zero) {
                [void][TaC9ExternalTopTools]::ShowWindow($item.MainWindowHandle, 6)
                Start-Sleep -Milliseconds 250
            }
        } catch { $minimized = $false }
    }
    $monitoring = $valuesVerified -and $running.Count -eq 1 -and $null -ne $timerResolution -and $timerResolution -le 0.51
    if (-not $monitoring) { throw 'ISLC started with the clean profile, but active 0.5 ms monitoring could not be verified.' }

    return [pscustomobject]@{
        path = [string]$exe
        configPath = [string]$configPath
        ram = [string]$Profile.RamGB
        listSize = [string]$Profile.ListSize
        freeMemory = [string]$Profile.FreeMemory
        timer = [string]$Profile.Timer
        polling = [string]$Profile.Polling
        timerResolutionMs = [double]$timerResolution
        closed = [int]$reset.Closed
        killed = [int]$reset.Killed
        startupRemoved = ([int]$reset.StartupRemoved + [int]$clearedBefore.TasksRemoved + [int]$clearedBefore.RunValuesRemoved + [int]$clearedAfter.TasksRemoved + [int]$clearedAfter.RunValuesRemoved)
        configsRemoved = ([int]$clearedBefore.ConfigsRemoved + [int]$clearedAfter.ConfigsRemoved)
        startupTask = [string]$taskName
        monitoring = [bool]$monitoring
        minimized = [bool]$minimized
        processIds = @($running | ForEach-Object { [int]$_.Id })
    }
}

$script:TaC9PremiumSupportArea = 'ISLC'
$premiumAction = Get-TaC9PremiumAction
if (-not [string]::IsNullOrWhiteSpace($premiumAction)) {
    $exitCode = 0
    $script:TaC9PremiumIslcNotice = ''
    try {
        [void](Read-TaC9PremiumRequest)
        function Show-TopMostYesNo {
            param([string]$Title, [string]$Message)
            Write-TaC9PremiumChildProgress $(if ($premiumAction -eq 'fresh') { 58 } else { 18 }) $Title $Message
            return [System.Windows.Forms.DialogResult]::Yes
        }
        function Show-Info([string]$title, [string]$message) {
            $script:TaC9PremiumIslcNotice = $message
            Write-TaC9PremiumChildProgress 92 $title $message
        }
        function Show-Warn([string]$title, [string]$message) {
            $script:TaC9PremiumIslcNotice = $message
            Write-TaC9PremiumChildProgress 88 $title $message
        }

        Write-TaC9PremiumChildProgress 5 'ISLC engine ready' 'Checking the verified signed utility, saved thresholds, and startup state.'
        switch ($premiumAction) {
            'query-state' {
                $recommended = Get-RecommendedISLCValues
                $exe = Find-ISLCExe
                $saved = Get-TaC9PremiumIslcConfig -ExePath $exe
                $running = $false
                try { $running = @((Get-Process -ErrorAction SilentlyContinue | Where-Object { Test-TaC9RealISLCProcess $_ })).Count -gt 0 } catch {}
                Write-TaC9PremiumResult $true 'ISLC state loaded.' ([pscustomobject]@{
                    ram = [string]$recommended.RamGB
                    listSize = $(if ($null -ne $saved) { [string]$saved.StandbyListValue } else { [string]$recommended.ListSize })
                    freeMemory = $(if ($null -ne $saved) { [string]$saved.FreeMemoryValue } else { [string]$recommended.FreeMemory })
                    timer = $(if ($null -ne $saved) { ([double]$saved.WantedResolution).ToString('0.0000', [Globalization.CultureInfo]::InvariantCulture) } else { [string]$recommended.Timer })
                    polling = $(if ($null -ne $saved) { [string]$saved.PollingRateSTR } else { [string]$recommended.Polling })
                    prepared = (-not [string]::IsNullOrWhiteSpace([string]$exe))
                    running = $running
                    monitoring = ($running -and $null -ne $saved -and [bool]$saved.StartMinimized)
                    path = [string]$exe
                }) 0
            }
            'fresh' {
                $recommended = Get-RecommendedISLCValues
                $data = Invoke-TaC9PremiumIslcProfile -Profile $recommended
                Write-TaC9PremiumResult $true 'Fresh ISLC was reset, configured from detected RAM, started, verified, and minimized.' $data 0
            }
            'auto' {
                $data = Invoke-TaC9PremiumIslcProfile -Profile (Get-RecommendedISLCValues)
                Write-TaC9PremiumResult $true 'The detected RAM profile was applied. ISLC is monitoring and minimized.' $data 0
            }
            '16' {
                $data = Invoke-TaC9PremiumIslcProfile -Profile ([pscustomobject]@{ RamGB='16'; ListSize='14000'; FreeMemory='1024'; Timer='0.5000'; Polling='1000' })
                Write-TaC9PremiumResult $true 'The 16 GB ISLC profile was applied and monitoring was started.' $data 0
            }
            '32' {
                $data = Invoke-TaC9PremiumIslcProfile -Profile ([pscustomobject]@{ RamGB='32'; ListSize='18000'; FreeMemory='15000'; Timer='0.5000'; Polling='1000' })
                Write-TaC9PremiumResult $true 'The 32 GB ISLC profile was applied and monitoring was started.' $data 0
            }
            '64' {
                $data = Invoke-TaC9PremiumIslcProfile -Profile ([pscustomobject]@{ RamGB='64'; ListSize='32768'; FreeMemory='30000'; Timer='0.5000'; Polling='1000' })
                Write-TaC9PremiumResult $true 'The 64 GB ISLC profile was applied and monitoring was started.' $data 0
            }
            'open' {
                Open-ISLC
                Write-TaC9PremiumResult $true 'ISLC was opened in the foreground.' $null 0
            }
            'revert' {
                Write-TaC9PremiumChildProgress 32 'Disabling ISLC startup' 'Stopping current ISLC instances and removing duplicate TaC9 startup entries.'
                $reset = Reset-TaC9ISLCBeforeApply -DeleteConfigs $false
                Write-TaC9PremiumResult $true 'ISLC was stopped and duplicate TaC9 startup entries were removed. Its own startup option can be changed in the real ISLC Settings tab.' ([pscustomobject]@{
                    closed=[int]$reset.Closed
                    killed=[int]$reset.Killed
                    startupRemoved=[int]$reset.StartupRemoved
                }) 0
            }
            'guide' {
                Start-TaC9ExternalTopMost -FilePath 'explorer.exe' -ArgumentList ('"' + $ScriptRoot + '"') -FallbackNames @('explorer') | Out-Null
                Write-TaC9PremiumResult $true 'The current ISLC reference folder was opened.' ([pscustomobject]@{ path=$ScriptRoot }) 0
            }
            default { throw "Unknown ISLC premium action: $premiumAction" }
        }
        Write-TaC9PremiumChildProgress 100 'ISLC operation complete' 'The premium ISLC workspace received the verified engine result.'
    } catch {
        $exitCode = 12
        Write-TaC9PremiumChildProgress 100 'ISLC operation stopped safely' $_.Exception.Message
        Write-TaC9PremiumResult $false $_.Exception.Message $null $exitCode
    }
    exit $exitCode
}
exit 4
