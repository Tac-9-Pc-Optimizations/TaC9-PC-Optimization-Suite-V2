# Standalone cache cleanup. Loading this file defines functions only; it never
# starts cleanup, changes service state, or executes a native utility.
function Get-TaC9CleanupKnownFolders {
    $folders = [ordered]@{
        Windows = [Environment]::GetFolderPath([Environment+SpecialFolder]::Windows)
        System = [Environment]::GetFolderPath([Environment+SpecialFolder]::System)
        LocalAppData = [Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
        RoamingAppData = [Environment]::GetFolderPath([Environment+SpecialFolder]::ApplicationData)
        ProgramData = [Environment]::GetFolderPath([Environment+SpecialFolder]::CommonApplicationData)
    }
    foreach ($name in @($folders.Keys)) {
        if ([string]::IsNullOrWhiteSpace([string]$folders[$name])) { throw ('Windows did not provide the ' + $name + ' known folder.') }
        $folders[$name] = [IO.Path]::GetFullPath([string]$folders[$name]).TrimEnd('\')
    }
    return [pscustomobject]$folders
}

function Assert-TaC9CleanupPath {
    param([Parameter(Mandatory=$true)][string]$Path, [Parameter(Mandatory=$true)][string]$BasePath)
    foreach ($candidate in @($Path, $BasePath)) {
        if ($candidate -notmatch '^[A-Za-z]:\\' -or $candidate -match '[\x00-\x1f]' -or $candidate.Substring(2).Contains(':')) { throw 'Cleanup requires an absolute local path.' }
        if (@($candidate -split '[\\/]' | Where-Object { $_ -eq '..' -or $_ -eq '.' }).Count) { throw 'Relative path segments are not allowed in cleanup targets.' }
    }
    $base = [IO.Path]::GetFullPath($BasePath).TrimEnd('\')
    $full = [IO.Path]::GetFullPath($Path).TrimEnd('\')
    if ($base.Length -le 3 -or $full.Length -le 3 -or -not $full.StartsWith($base + '\', [StringComparison]::OrdinalIgnoreCase)) { throw 'Cleanup target is outside its fixed allowed folder, or is the folder itself.' }
    # GetFullPath is lexical. Inspect every existing ancestor as well as the
    # target, because a junction above an ordinary-looking file is also unsafe.
    $current = $full
    while (-not [string]::IsNullOrWhiteSpace($current)) {
        $item = $null
        try { $item = Get-Item -LiteralPath $current -Force -ErrorAction Stop }
        catch { if ($_.CategoryInfo.Category -ne [Management.Automation.ErrorCategory]::ObjectNotFound) { throw } }
        if ($null -ne $item -and ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) { throw ('Reparse-point path is excluded: ' + $current) }
        $parent = [IO.Directory]::GetParent($current)
        if ($null -eq $parent) { break }
        $current = $parent.FullName
    }
    return $full
}

function New-TaC9CleanupResult {
    param([string]$Status='SKIP', [string]$Message='No eligible files were found.')
    return [pscustomobject]@{
        Status=$Status; Message=$Message
        DeletedFiles=[long]0; DeletedDirectories=[long]0; DeletedBytes=[long]0
        SkippedFiles=[long]0; LockedFiles=[long]0; FailedFiles=[long]0
        Details=@()
    }
}

function Test-TaC9CleanupProtectedPath {
    param([string]$Path, [string[]]$ProtectedPaths, [switch]$PreserveTaC9)
    $full = [IO.Path]::GetFullPath($Path).TrimEnd('\')
    foreach ($protected in @($ProtectedPaths)) {
        if ([string]::IsNullOrWhiteSpace($protected)) { continue }
        $reserved = [IO.Path]::GetFullPath($protected).TrimEnd('\')
        if ($full.Equals($reserved, [StringComparison]::OrdinalIgnoreCase) -or
            $full.StartsWith($reserved + '\', [StringComparison]::OrdinalIgnoreCase)) { return $true }
    }
    if ($PreserveTaC9 -and [IO.Path]::GetFileName($full) -match '(?i)tac[-_ ]*9|protectedruntime|ps2exe') { return $true }
    return $false
}

function Remove-TaC9CleanupContents {
    param(
        [Parameter(Mandatory=$true)][string]$Path,
        [Parameter(Mandatory=$true)][string]$BasePath,
        [int]$MinimumAgeHours=0,
        [string[]]$ProtectedPaths=@(),
        [switch]$PreserveTaC9,
        [switch]$FlatOnly
    )
    $result = New-TaC9CleanupResult
    $notes = [Collections.Generic.List[string]]::new()
    try { $root = Assert-TaC9CleanupPath -Path $Path -BasePath $BasePath }
    catch { $result.Status='WARN'; $result.SkippedFiles=1; $result.Message=$_.Exception.Message; return $result }
    if (-not (Test-Path -LiteralPath $root -PathType Container)) { $result.Message='Cache folder is not present.'; return $result }
    if (Test-TaC9CleanupProtectedPath -Path $root -ProtectedPaths $ProtectedPaths -PreserveTaC9:$PreserveTaC9) {
        $result.Message='The cache location overlaps a running TaC9 or report folder and was preserved.'; $result.SkippedFiles=1; return $result
    }
    $cutoff = [datetime]::UtcNow.AddHours(-[Math]::Max(0, $MinimumAgeHours))
    $pending = [Collections.Generic.Stack[string]]::new()
    $directories = [Collections.Generic.List[string]]::new()
    $pending.Push($root)
    while ($pending.Count) {
        $directory = $pending.Pop()
        try {
            $null = Assert-TaC9CleanupPath -Path $directory -BasePath $BasePath
            $children = @(Get-ChildItem -LiteralPath $directory -Force -ErrorAction Stop)
        } catch {
            $result.FailedFiles++; if ($notes.Count -lt 30) { $notes.Add('Could not inspect ' + $directory + ': ' + $_.Exception.Message) }; continue
        }
        foreach ($item in $children) {
            try {
                $candidate = Assert-TaC9CleanupPath -Path $item.FullName -BasePath $root
                if (Test-TaC9CleanupProtectedPath -Path $candidate -ProtectedPaths $ProtectedPaths -PreserveTaC9:$PreserveTaC9) { $result.SkippedFiles++; continue }
            } catch {
                $result.SkippedFiles++; if ($notes.Count -lt 30) { $notes.Add('Excluded path: ' + $item.FullName + '. ' + $_.Exception.Message) }; continue
            }
            if ($item.PSIsContainer) {
                if ($FlatOnly) { $result.SkippedFiles++; continue }
                $directories.Add($candidate); $pending.Push($candidate); continue
            }
            if ($MinimumAgeHours -gt 0 -and ($item.LastWriteTimeUtc -gt $cutoff -or $item.CreationTimeUtc -gt $cutoff)) { $result.SkippedFiles++; continue }
            try {
                # Revalidate the entire ancestry immediately before each literal
                # file deletion; links themselves are never cleaned or followed.
                $null = Assert-TaC9CleanupPath -Path $candidate -BasePath $root
                $length = [long]$item.Length
                Remove-Item -LiteralPath $candidate -Force -ErrorAction Stop
                $result.DeletedFiles++; $result.DeletedBytes += $length
            } catch {
                $exception = $_.Exception
                $locked = $false
                while ($null -ne $exception) {
                    if (($exception.HResult -band 0xffff) -in @(32,33)) { $locked=$true; break }
                    $exception=$exception.InnerException
                }
                if ($locked -or $_.Exception.Message -match '(?i)used by another process|sharing violation|being used') { $result.LockedFiles++; $result.SkippedFiles++ }
                else { $result.FailedFiles++ }
                if ($notes.Count -lt 30) { $notes.Add('File retained: ' + $candidate + '. ' + $_.Exception.Message) }
            }
        }
    }
    for ($index=$directories.Count-1; $index -ge 0; $index--) {
        $directory = $directories[$index]
        try {
            $null = Assert-TaC9CleanupPath -Path $directory -BasePath $root
            if (Test-TaC9CleanupProtectedPath -Path $directory -ProtectedPaths $ProtectedPaths -PreserveTaC9:$PreserveTaC9) { continue }
            $item = Get-Item -LiteralPath $directory -Force -ErrorAction Stop
            if ($MinimumAgeHours -gt 0 -and ($item.LastWriteTimeUtc -gt $cutoff -or $item.CreationTimeUtc -gt $cutoff)) { continue }
            if (@(Get-ChildItem -LiteralPath $directory -Force -ErrorAction Stop).Count -eq 0) {
                # Delete(path,false) is a literal, nonrecursive empty-directory
                # removal. It fails safely if another process creates a child.
                [IO.Directory]::Delete($directory, $false)
                $result.DeletedDirectories++
            }
        } catch {
            $result.SkippedFiles++; if ($notes.Count -lt 30) { $notes.Add('Directory retained: ' + $directory + '. ' + $_.Exception.Message) }
        }
    }
    $result.Details = @($notes.ToArray())
    $result.Status = if ($result.FailedFiles -gt 0 -or $result.LockedFiles -gt 0 -or $result.SkippedFiles -gt 0) { 'WARN' } elseif ($result.DeletedFiles -gt 0 -or $result.DeletedDirectories -gt 0) { 'OK' } else { 'SKIP' }
    $result.Message = 'Deleted {0} files and {1} empty folders; retained {2} excluded/recent/locked entries ({3} locked); {4} file or inspection failures.' -f $result.DeletedFiles,$result.DeletedDirectories,$result.SkippedFiles,$result.LockedFiles,$result.FailedFiles
    return $result
}

function Test-TaC9CleanupProcessRunning {
    param([string[]]$Names)
    return (@(Get-Process -Name $Names -ErrorAction SilentlyContinue).Count -gt 0)
}

function Get-TaC9CleanupPlan {
    $known = Get-TaC9CleanupKnownFolders
    function Target([string]$Base, [string]$Relative) { [pscustomobject]@{ BasePath=$Base; Path=(Join-Path $Base $Relative) } }
    $firefox = [Collections.Generic.List[object]]::new()
    $firefoxIssue = ''
    $firefoxRoot = Join-Path $known.LocalAppData 'Mozilla\Firefox\Profiles'
    try {
        $null = Assert-TaC9CleanupPath $firefoxRoot $known.LocalAppData
        if (Test-Path -LiteralPath $firefoxRoot -PathType Container) {
            foreach ($profile in @(Get-ChildItem -LiteralPath $firefoxRoot -Directory -Force -ErrorAction Stop)) {
                # Targets retain links so the common validator reports a skip.
                $firefox.Add((Target $known.LocalAppData ('Mozilla\Firefox\Profiles\' + $profile.Name + '\cache2')))
            }
        }
    } catch { $firefoxIssue = 'Firefox cache discovery could not be completed: ' + $_.Exception.Message }
    return @(
        [pscustomobject]@{ Id='user-temp'; Label='User temporary files'; Mode='Files'; Targets=@((Target $known.LocalAppData 'Temp')); MinimumAgeHours=24; PreserveTaC9=$true; FlatOnly=$false; Processes=@() },
        [pscustomobject]@{ Id='windows-temp'; Label='Windows temporary files'; Mode='Files'; Targets=@((Target $known.Windows 'Temp')); MinimumAgeHours=24; PreserveTaC9=$true; FlatOnly=$false; Processes=@() },
        [pscustomobject]@{ Id='prefetch'; Label='Prefetch cache'; Mode='Files'; Targets=@((Target $known.Windows 'Prefetch')); MinimumAgeHours=0; PreserveTaC9=$false; FlatOnly=$true; Processes=@() },
        [pscustomobject]@{ Id='update-download'; Label='Windows Update download cache'; Mode='Update'; Targets=@((Target $known.Windows 'SoftwareDistribution\Download')) },
        [pscustomobject]@{ Id='delivery-optimization'; Label='Delivery Optimization cache'; Mode='DeliveryOptimization'; Targets=@() },
        [pscustomobject]@{ Id='error-reports'; Label='Windows error reports'; Mode='Files'; Targets=@((Target $known.ProgramData 'Microsoft\Windows\WER')); MinimumAgeHours=0; PreserveTaC9=$false; FlatOnly=$false; Processes=@('WerFault','WerFaultSecure','wermgr') },
        [pscustomobject]@{ Id='directx-shaders'; Label='DirectX shader cache'; Mode='Files'; Targets=@((Target $known.LocalAppData 'D3DSCache')); MinimumAgeHours=0; PreserveTaC9=$false; FlatOnly=$false; Processes=@() },
        [pscustomobject]@{ Id='nvidia-shaders'; Label='NVIDIA shader caches'; Mode='Files'; Targets=@((Target $known.LocalAppData 'NVIDIA\DXCache'), (Target $known.LocalAppData 'NVIDIA\GLCache'), (Target $known.ProgramData 'NVIDIA Corporation\NV_Cache')); MinimumAgeHours=0; PreserveTaC9=$false; FlatOnly=$false; Processes=@() },
        [pscustomobject]@{ Id='amd-shaders'; Label='AMD shader caches'; Mode='Files'; Targets=@((Target $known.LocalAppData 'AMD\DxCache'), (Target $known.LocalAppData 'AMD\GLCache')); MinimumAgeHours=0; PreserveTaC9=$false; FlatOnly=$false; Processes=@() },
        [pscustomobject]@{ Id='chrome-cache'; Label='Chrome browser cache'; Mode='Files'; Targets=@((Target $known.LocalAppData 'Google\Chrome\User Data\Default\Cache')); MinimumAgeHours=0; PreserveTaC9=$false; FlatOnly=$false; Processes=@('chrome') },
        [pscustomobject]@{ Id='edge-cache'; Label='Edge browser cache'; Mode='Files'; Targets=@((Target $known.LocalAppData 'Microsoft\Edge\User Data\Default\Cache')); MinimumAgeHours=0; PreserveTaC9=$false; FlatOnly=$false; Processes=@('msedge') },
        [pscustomobject]@{ Id='firefox-cache'; Label='Firefox browser cache'; Mode='Files'; Targets=@($firefox.ToArray()); MinimumAgeHours=0; PreserveTaC9=$false; FlatOnly=$false; Processes=@('firefox'); DiscoveryError=$firefoxIssue },
        [pscustomobject]@{ Id='store-cache'; Label='Microsoft Store cache'; Mode='Native'; Targets=@(); FilePath=(Join-Path $known.System 'wsreset.exe'); ArgumentList=@(); TimeoutSeconds=120 },
        [pscustomobject]@{ Id='recycle-bin'; Label='Current-user Recycle Bin'; Mode='RecycleBin'; Targets=@() },
        [pscustomobject]@{ Id='disk-cleanup'; Label='Windows Disk Cleanup'; Mode='Native'; Targets=@(); FilePath=(Join-Path $known.System 'cleanmgr.exe'); ArgumentList=@('/verylowdisk'); TimeoutSeconds=300 }
    )
}

function Get-TaC9CleanupUpdateActivity {
    if (Test-TaC9CleanupProcessRunning @('TiWorker','TrustedInstaller','MoUsoCoreWorker','UsoClient','wuauclt','WindowsUpdateBox','SetupHost','SetupPrep','msiexec','DISM','DismHost')) { return [pscustomobject]@{ Busy=$true; Reason='An installer, servicing or Windows Update process is active.' } }
    $installer = $null
    try {
        $installer = New-Object -ComObject Microsoft.Update.Installer -ErrorAction Stop
        if ($installer.IsBusy) { return [pscustomobject]@{ Busy=$true; Reason='Windows Update reports an installation in progress.' } }
        if (-not (Get-Command Get-BitsTransfer -ErrorAction SilentlyContinue)) { return [pscustomobject]@{ Busy=$true; Reason='BITS activity could not be checked.' } }
        if (@(Get-BitsTransfer -AllUsers -ErrorAction Stop).Count) { return [pscustomobject]@{ Busy=$true; Reason='BITS has transfer jobs; their downloaded files were preserved.' } }
        if (Get-Command Get-DeliveryOptimizationStatus -ErrorAction SilentlyContinue) {
            $jobs = @(Get-DeliveryOptimizationStatus -ErrorAction Stop)
            if (@($jobs | Where-Object { $null -eq $_.Status -or [string]$_.Status -in @('Downloading','Connecting','Paused') }).Count) { return [pscustomobject]@{ Busy=$true; Reason='Delivery Optimization has active or unconfirmed downloads.' } }
        }
        return [pscustomobject]@{ Busy=$false; Reason='No active update, installer or BITS work was reported.' }
    } catch { return [pscustomobject]@{ Busy=$true; Reason=('Update activity could not be confirmed idle: ' + $_.Exception.Message) } }
    finally { if ($null -ne $installer -and [Runtime.InteropServices.Marshal]::IsComObject($installer)) { $null=[Runtime.InteropServices.Marshal]::FinalReleaseComObject($installer) } }
}

function Get-TaC9CleanupServiceState {
    param([ValidateSet('wuauserv','BITS')][string]$Name)
    $service = Get-Service -Name $Name -ErrorAction Stop
    return [pscustomobject]@{ Name=$Name; Status=[string]$service.Status; StartType=[string]$service.StartType }
}

function Stop-TaC9CleanupService {
    param([ValidateSet('wuauserv','BITS')][string]$Name)
    Stop-Service -Name $Name -ErrorAction Stop
    (Get-Service -Name $Name -ErrorAction Stop).WaitForStatus([ServiceProcess.ServiceControllerStatus]::Stopped, [timespan]::FromSeconds(30))
}

function Start-TaC9CleanupService {
    param([ValidateSet('wuauserv','BITS')][string]$Name)
    Start-Service -Name $Name -ErrorAction Stop
    (Get-Service -Name $Name -ErrorAction Stop).WaitForStatus([ServiceProcess.ServiceControllerStatus]::Running, [timespan]::FromSeconds(30))
}

function Invoke-TaC9CleanupUpdateDownload {
    param([Parameter(Mandatory=$true)]$Target, [string[]]$ProtectedPaths=@())
    $result = New-TaC9CleanupResult
    try { $null = Assert-TaC9CleanupPath -Path $Target.Path -BasePath $Target.BasePath }
    catch { $result.Status='WARN'; $result.SkippedFiles=1; $result.Message=$_.Exception.Message; return $result }
    if (-not (Test-Path -LiteralPath $Target.Path -PathType Container)) { $result.Message='Windows Update download folder is not present.'; return $result }
    $activity = Get-TaC9CleanupUpdateActivity
    if ($activity.Busy) { $result.Message=$activity.Reason; return $result }
    $before = @{}
    $stopped = [Collections.Generic.List[string]]::new()
    $notes = [Collections.Generic.List[string]]::new()
    try {
        foreach ($name in @('wuauserv','BITS')) {
            $before[$name] = Get-TaC9CleanupServiceState -Name $name
            if ($before[$name].Status -notin @('Running','Stopped')) { throw ($name + ' is transitioning or paused; the download cache was preserved.') }
            if ($before[$name].Status -eq 'Running' -and $before[$name].StartType -eq 'Disabled') { throw ($name + ' is running with a disabled startup mode; its current state was preserved.') }
        }
        foreach ($name in @('wuauserv','BITS')) {
            if ($before[$name].Status -eq 'Running') {
                try { Stop-TaC9CleanupService -Name $name }
                finally {
                    $afterStop = Get-TaC9CleanupServiceState -Name $name
                    if ($afterStop.Status -eq 'Stopped') { $stopped.Add($name) }
                }
            }
            if ((Get-TaC9CleanupServiceState -Name $name).Status -ne 'Stopped') { throw ($name + ' did not stop; the download cache was preserved.') }
        }
        foreach ($name in @('wuauserv','BITS')) {
            if ((Get-TaC9CleanupServiceState -Name $name).Status -ne 'Stopped') { throw ($name + ' restarted before cleanup; the download cache was preserved.') }
        }
        $result = Remove-TaC9CleanupContents -Path $Target.Path -BasePath $Target.BasePath -ProtectedPaths $ProtectedPaths
    } catch {
        $result.Status='FAIL'; $result.Message='Windows Update cache cleanup stopped: ' + $_.Exception.Message
    } finally {
        for ($index=$stopped.Count-1; $index -ge 0; $index--) {
            $name = $stopped[$index]
            try {
                if ((Get-TaC9CleanupServiceState -Name $name).Status -eq 'Stopped') { Start-TaC9CleanupService -Name $name }
                if ((Get-TaC9CleanupServiceState -Name $name).Status -ne 'Running') { throw 'The service did not return to its prior running state.' }
                $notes.Add($name + ': prior Running state restored; startup mode unchanged.')
            } catch {
                $result.Status='FAIL'; $result.Message='Cleanup could not restore a previously running update service.'
                $notes.Add($name + ': restore failed: ' + $_.Exception.Message)
            }
        }
    }
    $result.Details = @($result.Details) + @($notes.ToArray())
    return $result
}

function Invoke-TaC9CleanupDeliveryOptimization {
    if (-not (Get-Command Delete-DeliveryOptimizationCache -ErrorAction SilentlyContinue)) { return (New-TaC9CleanupResult 'SKIP' 'The supported Delivery Optimization cache API is unavailable.') }
    if (-not (Get-Command Get-DeliveryOptimizationStatus -ErrorAction SilentlyContinue)) { return (New-TaC9CleanupResult 'SKIP' 'Delivery Optimization activity could not be checked; cache preserved.') }
    try {
        $jobs = @(Get-DeliveryOptimizationStatus -ErrorAction Stop)
        if (@($jobs | Where-Object { $null -eq $_.Status -or [string]$_.Status -in @('Downloading','Connecting','Paused') }).Count) { return (New-TaC9CleanupResult 'SKIP' 'Delivery Optimization has active or unconfirmed downloads; cache preserved.') }
        # Official API preserves pinned files unless IncludePinnedFiles is supplied.
        # No DoSvc stop, raw cache-directory deletion, or BITS-job removal occurs.
        Delete-DeliveryOptimizationCache -Force -ErrorAction Stop | Out-Null
        return (New-TaC9CleanupResult 'OK' 'Delivery Optimization cache API completed; pinned files were retained. The API does not report deleted bytes.')
    } catch { return (New-TaC9CleanupResult 'FAIL' ('Delivery Optimization cleanup failed: ' + $_.Exception.Message)) }
}

function Test-TaC9CleanupSystemAccount {
    return [Security.Principal.WindowsIdentity]::GetCurrent().IsSystem
}

function Invoke-TaC9CleanupRecycleBin {
    if (Test-TaC9CleanupSystemAccount) { return (New-TaC9CleanupResult 'SKIP' 'Recycle Bin cleanup requires the signed-in user context; SYSTEM was skipped.') }
    if (-not (Get-Command Clear-RecycleBin -ErrorAction SilentlyContinue)) { return (New-TaC9CleanupResult 'SKIP' 'The current-user Recycle Bin API is unavailable.') }
    try {
        # Clear-RecycleBin applies to the current token user, not other users.
        # Tests must mock this API: Force can override WhatIf/Confirm behavior.
        Clear-RecycleBin -Force -ErrorAction Stop | Out-Null
        return (New-TaC9CleanupResult 'OK' 'The current user Recycle Bin API completed. The API does not report deleted bytes.')
    } catch { return (New-TaC9CleanupResult 'FAIL' ('Recycle Bin cleanup failed: ' + $_.Exception.Message)) }
}

function Invoke-TaC9CleanupNative {
    param([string]$FilePath, [string[]]$ArgumentList=@(), [int]$TimeoutSeconds=120, [scriptblock]$OnHeartbeat)
    $process = $null
    try {
        $known = Get-TaC9CleanupKnownFolders
        $full = Assert-TaC9CleanupPath -Path $FilePath -BasePath $known.System
        $name = [IO.Path]::GetFileName($full).ToLowerInvariant()
        if ($name -notin @('wsreset.exe','cleanmgr.exe') -or (Split-Path $full -Parent) -ine $known.System) { throw 'Only the fixed Windows cache-cleanup utilities may be launched.' }
        if (($name -eq 'wsreset.exe' -and $ArgumentList.Count -ne 0) -or ($name -eq 'cleanmgr.exe' -and ($ArgumentList.Count -ne 1 -or $ArgumentList[0] -cne '/verylowdisk'))) { throw 'The cleanup utility arguments do not match the fixed allowlist.' }
        if (-not (Test-Path -LiteralPath $full -PathType Leaf)) { return (New-TaC9CleanupResult 'SKIP' ($name + ' is not installed.')) }
        $startArguments = @{ FilePath=$full; PassThru=$true; WindowStyle='Hidden'; ErrorAction='Stop' }
        if ($ArgumentList.Count) { $startArguments.ArgumentList=$ArgumentList }
        $process = Start-Process @startArguments
        $deadline = [datetime]::UtcNow.AddSeconds([Math]::Max(1, [Math]::Min(600, $TimeoutSeconds)))
        $heartbeat = [datetime]::UtcNow.AddSeconds(5)
        while (-not $process.WaitForExit(500)) {
            if ([datetime]::UtcNow -ge $deadline) {
                try { $process.Kill(); $null=$process.WaitForExit(5000) } catch {}
                return (New-TaC9CleanupResult 'FAIL' ($name + ' timed out. Its cleanup outcome is unconfirmed; any separate Store window was left alone.'))
            }
            if ($OnHeartbeat -and [datetime]::UtcNow -ge $heartbeat) { & $OnHeartbeat ($name + ' is still running.') | Out-Null; $heartbeat=[datetime]::UtcNow.AddSeconds(5) }
        }
        if ($process.ExitCode -ne 0) { return (New-TaC9CleanupResult 'FAIL' ($name + ' exited with code ' + $process.ExitCode + '.')) }
        return (New-TaC9CleanupResult 'OK' ($name + ' exited successfully. Windows does not report per-file cleanup or deleted-byte totals through this command.'))
    } catch { return (New-TaC9CleanupResult 'FAIL' ('Windows cleanup utility failed: ' + $_.Exception.Message)) }
    finally { if ($null -ne $process) { $process.Dispose() } }
}

function Merge-TaC9CleanupResults {
    param([object[]]$Items)
    if (@($Items).Count -eq 0) { return (New-TaC9CleanupResult 'SKIP' 'No installed cache folders were found.') }
    $result = New-TaC9CleanupResult
    foreach ($item in $Items) {
        foreach ($name in @('DeletedFiles','DeletedDirectories','DeletedBytes','SkippedFiles','LockedFiles','FailedFiles')) { $result.$name += [long]$item.$name }
        $result.Details += @($item.Message) + @($item.Details)
    }
    $result.Status = if (@($Items | Where-Object Status -eq 'FAIL').Count) { 'FAIL' } elseif (@($Items | Where-Object Status -eq 'WARN').Count) { 'WARN' } elseif (@($Items | Where-Object Status -eq 'OK').Count) { 'OK' } else { 'SKIP' }
    $result.Message = '{0} files deleted; {1} entries retained ({2} locked); {3} failures. {4} bytes measured.' -f $result.DeletedFiles,$result.SkippedFiles,$result.LockedFiles,$result.FailedFiles,$result.DeletedBytes
    if ($Items.Count -eq 1) { $result.Message=$Items[0].Message }
    return $result
}

function Invoke-TaC9PremiumCacheCleanup {
    [CmdletBinding()]
    param([Parameter(Mandatory=$true)][string]$LogRoot, [scriptblock]$OnProgress)
    $results = [Collections.Generic.List[object]]::new()
    $reportPath = ''
    $deletedBytes = [long]0
    try {
        # LogRoot controls reports only. It is never used as a deletion target.
        if ($LogRoot -notmatch '^[A-Za-z]:\\') { throw 'The cleanup report folder must be an absolute local path.' }
        $reportRoot = [IO.Path]::GetFullPath($LogRoot).TrimEnd('\')
        $null = Assert-TaC9CleanupPath -Path (Join-Path $reportRoot 'CacheCleanup') -BasePath $reportRoot
        $reportDirectory = Join-Path $reportRoot 'CacheCleanup'
        New-Item -ItemType Directory -Path $reportDirectory -Force -ErrorAction Stop | Out-Null
        $reportPath = Join-Path $reportDirectory ('cleanup-' + (Get-Date -Format 'yyyyMMdd-HHmmss') + '-' + [guid]::NewGuid().ToString('N') + '.json')
        $protected = [Collections.Generic.List[string]]::new()
        $protected.Add($reportRoot)
        if ($PSScriptRoot) { $protected.Add($PSScriptRoot) }
        try { $protected.Add([Diagnostics.Process]::GetCurrentProcess().MainModule.FileName) } catch {}
        foreach ($process in @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -match '(?i)tac[-_ ]*9' })) {
            try { if ($process.Path) { $protected.Add((Split-Path $process.Path -Parent)) } } catch {}
        }
        $plan = @(Get-TaC9CleanupPlan)
        $total = $plan.Count
        $step = 0
        foreach ($item in $plan) {
            $step++
            $percent = [int][Math]::Floor(100 * ($step-1) / [double]$total)
            if ($OnProgress) { & $OnProgress $percent ('Starting ' + $item.Label) 'RUN' $step $total | Out-Null }
            try {
                switch ($item.Mode) {
                    'Files' {
                        $discoveryIssue = $item.PSObject.Properties['DiscoveryError']
                        if ($discoveryIssue -and $discoveryIssue.Value) {
                            $result = New-TaC9CleanupResult 'FAIL' ([string]$discoveryIssue.Value)
                        } elseif (@($item.Processes).Count -gt 0 -and (Test-TaC9CleanupProcessRunning -Names $item.Processes)) {
                            $result = New-TaC9CleanupResult 'SKIP' 'The application is running; its cache was preserved. Close it before a later cleanup.'
                        } else {
                            $parts = foreach ($target in @($item.Targets)) {
                                Remove-TaC9CleanupContents -Path $target.Path -BasePath $target.BasePath -MinimumAgeHours $item.MinimumAgeHours -ProtectedPaths $protected.ToArray() -PreserveTaC9:([bool]$item.PreserveTaC9) -FlatOnly:([bool]$item.FlatOnly)
                            }
                            $result = Merge-TaC9CleanupResults -Items @($parts)
                        }
                    }
                    'Update' { $result = Invoke-TaC9CleanupUpdateDownload -Target $item.Targets[0] -ProtectedPaths $protected.ToArray() }
                    'DeliveryOptimization' { $result = Invoke-TaC9CleanupDeliveryOptimization }
                    'RecycleBin' { $result = Invoke-TaC9CleanupRecycleBin }
                    'Native' {
                        $heartbeat = { param($detail) if ($OnProgress) { & $OnProgress $percent $detail 'RUN' $step $total | Out-Null } }.GetNewClosure()
                        $result = Invoke-TaC9CleanupNative -FilePath $item.FilePath -ArgumentList $item.ArgumentList -TimeoutSeconds $item.TimeoutSeconds -OnHeartbeat $heartbeat
                    }
                    default { throw 'Unknown fixed cleanup category.' }
                }
            } catch { $result = New-TaC9CleanupResult 'FAIL' ($item.Label + ': ' + $_.Exception.Message) }
            $result | Add-Member -NotePropertyName Id -NotePropertyValue $item.Id
            $result | Add-Member -NotePropertyName Label -NotePropertyValue $item.Label
            $results.Add($result)
            $deletedBytes += [long]$result.DeletedBytes
            if ($OnProgress) { & $OnProgress ([int][Math]::Floor(100*$step/[double]$total)) ($item.Label + ': ' + $result.Message) $result.Status $step $total | Out-Null }
        }
        $failed = @($results | Where-Object { $_.Status -eq 'FAIL' -or $_.FailedFiles -gt 0 }).Count
        $notes = @($results | Where-Object { $_.Status -in @('WARN','SKIP') }).Count
        $success = $failed -eq 0
        $message = if ($success) { 'Cleanup finished' + $(if ($notes) { ' with skipped or retained items' } else { '' }) + '. ' } else { 'Cleanup finished with ' + $failed + ' category failure(s). ' }
        $message += ([string]$deletedBytes + ' bytes were measured from deleted files; Windows API and utility totals are not included. Review the per-category report.')
        $report = [pscustomobject]@{ Schema=1; StartedForUser=[Environment]::UserName; CompletedAt=[datetime]::UtcNow.ToString('o'); Success=$success; Message=$message; ExitCode=$(if ($success) { 0 } else { 12 }); Results=@($results.ToArray()); DeletedBytes=$deletedBytes; ReportPath=$reportPath }
        $null = Assert-TaC9CleanupPath -Path $reportPath -BasePath $reportRoot
        $report | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $reportPath -Encoding UTF8 -ErrorAction Stop
        return $report
    } catch {
        $failure = [pscustomobject]@{ Success=$false; Message=('Cleanup stopped: ' + $_.Exception.Message); ExitCode=12; Results=@($results.ToArray()); DeletedBytes=$deletedBytes; ReportPath=$reportPath }
        try {
            if ([string]::IsNullOrWhiteSpace($reportPath)) { throw 'No report destination was prepared.' }
            $null = Assert-TaC9CleanupPath -Path $reportPath -BasePath $reportRoot
            $failure | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $reportPath -Encoding UTF8 -ErrorAction Stop
        } catch { $failure.ReportPath='' }
        return $failure
    }
}
