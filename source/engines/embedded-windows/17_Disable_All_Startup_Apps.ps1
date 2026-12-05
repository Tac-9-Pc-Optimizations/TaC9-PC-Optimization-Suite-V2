# Relaunch in native 64-bit PowerShell so Windows Settings sees the same registry view.
if ([Environment]::Is64BitOperatingSystem -and -not [Environment]::Is64BitProcess) {
    $nativePowerShell = Join-Path $env:WINDIR 'SysNative\WindowsPowerShell\v1.0\powershell.exe'
    if (Test-Path -LiteralPath $nativePowerShell) {
        & $nativePowerShell -NoLogo -NoProfile -ExecutionPolicy Bypass -File $PSCommandPath
        exit $LASTEXITCODE
    }
}

. "$PSScriptRoot\_Common.ps1"
Start-TaC9Log "17_Disable_All_Startup_Apps"
Assert-Admin

$ErrorActionPreference = 'Continue'
$disabledBinary = [byte[]](0x03,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00)
$adobeMode = ($env:TAC9_ADOBE_COMPATIBILITY_MODE -eq '1')
$xboxMode = ($env:TAC9_XBOX_COMPATIBILITY_MODE -eq '1')
$protectedPatterns = New-Object System.Collections.Generic.List[string]
$protectedPatterns.Add('rustdesk|tac[-_ ]*9|tac-_-9s|intelligent standby list cleaner|\bislc\b') | Out-Null
if ($adobeMode) {
    $protectedPatterns.Add('adobe|creative\s*cloud|ccxprocess|core\s*sync|coresync|adobegcinvoker|acrotray|adobe\s*desktop\s*service') | Out-Null
}
if ($xboxMode) {
    $protectedPatterns.Add('xbox|xboxpcapp|gamingapp|microsoft\.gamingapp|gamingservices|game\s*bar|gamebar') | Out-Null
}
$protectedPattern = '(?i)(' + (($protectedPatterns.ToArray()) -join '|') + ')'
$backupItems = New-Object System.Collections.Generic.List[object]
$script:ChangedCount = 0
$script:ProtectedCount = 0
$script:FailedCount = 0
$script:SeenEntries = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)

function Get-TaC9RegistryViews {
    if ([Environment]::Is64BitOperatingSystem) {
        return @(
            [Microsoft.Win32.RegistryView]::Registry64,
            [Microsoft.Win32.RegistryView]::Registry32
        )
    }
    return @([Microsoft.Win32.RegistryView]::Default)
}

function Get-TaC9RegistryHive {
    param([Parameter(Mandatory)][ValidateSet('HKCU','HKLM')][string]$Hive)
    if ($Hive -eq 'HKCU') { return [Microsoft.Win32.RegistryHive]::CurrentUser }
    return [Microsoft.Win32.RegistryHive]::LocalMachine
}

function Test-TaC9ProtectedStartupEntry {
    param(
        [string]$Name,
        [string]$Command
    )
    $combined = ([string]$Name) + ' ' + ([string]$Command)
    return ($combined -match $protectedPattern)
}

function Get-TaC9RunCommandSnapshot {
    $items = New-Object System.Collections.Generic.List[object]
    foreach ($definition in @(
        [pscustomobject]@{ Hive='HKCU'; Area='Current User Run' },
        [pscustomobject]@{ Hive='HKLM'; Area='All Users Run' }
    )) {
        foreach ($view in (Get-TaC9RegistryViews)) {
            $baseKey = $null
            $runKey = $null
            try {
                $baseKey = [Microsoft.Win32.RegistryKey]::OpenBaseKey((Get-TaC9RegistryHive -Hive $definition.Hive), $view)
                $runKey = $baseKey.OpenSubKey('Software\Microsoft\Windows\CurrentVersion\Run', $false)
                if ($null -eq $runKey) { continue }
                foreach ($name in $runKey.GetValueNames()) {
                    $items.Add([pscustomobject]@{
                        Hive=$definition.Hive
                        View=[string]$view
                        Name=$name
                        Command=[string]$runKey.GetValue($name,'',[Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
                    }) | Out-Null
                }
            } finally {
                if ($runKey) { $runKey.Dispose() }
                if ($baseKey) { $baseKey.Dispose() }
            }
        }
    }
    return @($items.ToArray() | Sort-Object Hive,View,Name,Command)
}

function Ensure-TaC9StartupInfrastructure {
    $folderDefinitions = @(
        @('HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders','Startup'),
        @('HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders','Common Startup')
    )
    foreach ($definition in $folderDefinitions) {
        try {
            $path = [string](Get-ItemPropertyValue -LiteralPath $definition[0] -Name $definition[1] -ErrorAction Stop)
            $expanded = [Environment]::ExpandEnvironmentVariables($path)
            if ($expanded -and -not (Test-Path -LiteralPath $expanded -PathType Container)) {
                New-Item -ItemType Directory -Path $expanded -Force | Out-Null
                Write-Host "STARTUP FOLDER RESTORED: $expanded" -ForegroundColor DarkGreen
            }
        } catch {
            Write-Host "WARN: Startup folder health check failed for $($definition[1]): $($_.Exception.Message)" -ForegroundColor DarkYellow
        }
    }

    try {
        $task = Get-ScheduledTask -TaskPath '\Microsoft\Windows\Application Experience\' -TaskName 'StartupAppTask' -ErrorAction Stop
        Enable-ScheduledTask -InputObject $task -ErrorAction Stop | Out-Null
        $verified = Get-ScheduledTask -TaskPath '\Microsoft\Windows\Application Experience\' -TaskName 'StartupAppTask' -ErrorAction Stop
        if (-not [bool]$verified.Settings.Enabled) { throw 'StartupAppTask remained disabled after read-back.' }
        Write-Host 'STARTUP SCANNER: StartupAppTask enabled and verified.' -ForegroundColor DarkGreen
    } catch {
        Write-Host "WARN: Windows StartupAppTask could not be enabled: $($_.Exception.Message)" -ForegroundColor DarkYellow
    }
}

function Set-TaC9StartupEntryDisabled {
    param(
        [Parameter(Mandatory)][ValidateSet('HKCU','HKLM')][string]$Hive,
        [Parameter(Mandatory)][Microsoft.Win32.RegistryView]$View,
        [Parameter(Mandatory)][string]$ApprovedSubKey,
        [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory)][string]$Area,
        [string]$Command
    )

    if ([string]::IsNullOrWhiteSpace($Name) -or $Name -ieq 'desktop.ini') { return }
    $sourceKind = if ($ApprovedSubKey -match '(?i)\\StartupFolder$') { 'StartupFolder' } else { 'Run' }
    $entryIdentity = ($Hive,$sourceKind,$Name,[string]$Command) -join [char]31
    if (-not $script:SeenEntries.Add($entryIdentity)) {
        Write-Host "DUPLICATE VIEW SKIPPED: $Area -> $Name" -ForegroundColor DarkGray
        return
    }
    if (Test-TaC9ProtectedStartupEntry -Name $Name -Command $Command) {
        $script:ProtectedCount++
        Write-Host "PRESERVED: $Area -> $Name" -ForegroundColor Cyan
        return
    }

    $baseKey = $null
    $approvedKey = $null
    try {
        $baseKey = [Microsoft.Win32.RegistryKey]::OpenBaseKey((Get-TaC9RegistryHive -Hive $Hive), $View)
        $approvedKey = $baseKey.CreateSubKey($ApprovedSubKey)
        if ($null -eq $approvedKey) { throw "Could not open $Hive\$ApprovedSubKey" }

        $oldValue = $approvedKey.GetValue($Name, $null, [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
        $oldKind = $null
        if ($null -ne $oldValue) {
            try { $oldKind = [string]$approvedKey.GetValueKind($Name) } catch {}
        }
        $oldBase64 = $null
        if ($oldValue -is [byte[]]) { $oldBase64 = [Convert]::ToBase64String([byte[]]$oldValue) }

        $backupItems.Add([pscustomobject]@{
            Hive = $Hive
            View = [string]$View
            ApprovedSubKey = $ApprovedSubKey
            Name = $Name
            Area = $Area
            Command = $Command
            HadValue = ($null -ne $oldValue)
            OldKind = $oldKind
            OldValueBase64 = $oldBase64
        }) | Out-Null

        $approvedKey.SetValue($Name, $disabledBinary, [Microsoft.Win32.RegistryValueKind]::Binary)
        $script:ChangedCount++
        Write-Host "OFF: $Area -> $Name" -ForegroundColor Green
    } catch {
        $script:FailedCount++
        Write-Host "SKIPPED: $Area -> $Name | $($_.Exception.Message)" -ForegroundColor Yellow
    } finally {
        if ($null -ne $approvedKey) { try { $approvedKey.Close() } catch {} }
        if ($null -ne $baseKey) { try { $baseKey.Close() } catch {} }
    }
}

function Disable-TaC9RunEntries {
    foreach ($definition in @(
        [pscustomobject]@{ Hive='HKCU'; Area='Current User Run' },
        [pscustomobject]@{ Hive='HKLM'; Area='All Users Run' }
    )) {
        foreach ($view in (Get-TaC9RegistryViews)) {
            $baseKey = $null
            $runKey = $null
            try {
                $baseKey = [Microsoft.Win32.RegistryKey]::OpenBaseKey((Get-TaC9RegistryHive -Hive $definition.Hive), $view)
                $runKey = $baseKey.OpenSubKey('Software\Microsoft\Windows\CurrentVersion\Run', $false)
                if ($null -eq $runKey) { continue }
                $approvedLeaf = if ($view -eq [Microsoft.Win32.RegistryView]::Registry32) { 'Run32' } else { 'Run' }
                $approvedSubKey = 'Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\' + $approvedLeaf
                foreach ($name in $runKey.GetValueNames()) {
                    $command = [string]$runKey.GetValue($name, '', [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
                    Set-TaC9StartupEntryDisabled -Hive $definition.Hive -View $view -ApprovedSubKey $approvedSubKey -Name $name -Area ($definition.Area + ' ' + [string]$view) -Command $command
                }
            } catch {
                Write-Host "Run-key scan warning: $($definition.Hive) $view | $($_.Exception.Message)" -ForegroundColor Yellow
            } finally {
                if ($null -ne $runKey) { try { $runKey.Close() } catch {} }
                if ($null -ne $baseKey) { try { $baseKey.Close() } catch {} }
            }
        }
    }
}

function Get-TaC9ShortcutTarget {
    param([Parameter(Mandatory)][string]$Path)
    if ([IO.Path]::GetExtension($Path) -ine '.lnk') { return $Path }
    try {
        $shell = New-Object -ComObject WScript.Shell
        $shortcut = $shell.CreateShortcut($Path)
        return (([string]$shortcut.TargetPath) + ' ' + ([string]$shortcut.Arguments))
    } catch {
        return $Path
    }
}

function Disable-TaC9StartupFolderEntries {
    $folders = @()
    try { $folders += [pscustomobject]@{ Hive='HKCU'; Area='Current User Startup Folder'; Path=[Environment]::GetFolderPath('Startup') } } catch {}
    try { $folders += [pscustomobject]@{ Hive='HKLM'; Area='All Users Startup Folder'; Path=[Environment]::GetFolderPath('CommonStartup') } } catch {}

    foreach ($folder in $folders) {
        if ([string]::IsNullOrWhiteSpace($folder.Path) -or -not (Test-Path -LiteralPath $folder.Path -PathType Container)) { continue }
        foreach ($item in (Get-ChildItem -LiteralPath $folder.Path -Force -File -ErrorAction SilentlyContinue)) {
            $command = Get-TaC9ShortcutTarget -Path $item.FullName
            foreach ($view in (Get-TaC9RegistryViews)) {
                Set-TaC9StartupEntryDisabled -Hive $folder.Hive -View $view -ApprovedSubKey 'Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\StartupFolder' -Name $item.Name -Area ($folder.Area + ' ' + [string]$view) -Command $command
            }
        }
    }
}

try {
    Write-Host '=== TaC9 Startup Apps Performance Profile ===' -ForegroundColor Cyan
    Write-Host 'Turns existing nonessential Run and Startup-folder entries OFF without deleting them.' -ForegroundColor Yellow
    $preservedGroups = New-Object System.Collections.Generic.List[string]
    $preservedGroups.Add('RustDesk, TaC9, and ISLC') | Out-Null
    if ($adobeMode) { $preservedGroups.Add('Adobe and Creative Cloud') | Out-Null }
    if ($xboxMode) { $preservedGroups.Add('Xbox App, Gaming Services, and Game Bar') | Out-Null }
    Write-Host (($preservedGroups.ToArray() -join '; ') + ' startup entries are preserved. Store/MSIX startup tasks and RunOnce setup entries are not changed.') -ForegroundColor Yellow

    Ensure-TaC9StartupInfrastructure
    $runCommandsBefore = @(Get-TaC9RunCommandSnapshot)

    Disable-TaC9RunEntries
    Disable-TaC9StartupFolderEntries

    $runCommandsAfter = @(Get-TaC9RunCommandSnapshot)
    $beforeJson = ConvertTo-Json -InputObject $runCommandsBefore -Depth 6 -Compress
    $afterJson = ConvertTo-Json -InputObject $runCommandsAfter -Depth 6 -Compress
    if ($beforeJson -cne $afterJson) {
        $script:FailedCount++
        Write-Host 'ERROR: Startup Run command read-back changed unexpectedly. Review the backup before restarting.' -ForegroundColor Red
    } else {
        Write-Host "RUN COMMANDS VERIFIED: $($runCommandsAfter.Count) registration(s) preserved without deletion." -ForegroundColor DarkGreen
    }

    Ensure-TaC9StartupInfrastructure
    try {
        $scanner = Join-Path $env:WINDIR 'System32\rundll32.exe'
        $scan = Start-Process -FilePath $scanner -ArgumentList 'Startupscan.dll,SusRunTask' -WindowStyle Hidden -Wait -PassThru
        if ($scan.ExitCode -ne 0) { throw "Startup scanner exited with code $($scan.ExitCode)." }
        Write-Host 'STARTUP SCANNER: Windows startup inventory refreshed.' -ForegroundColor DarkGreen
    } catch {
        $script:FailedCount++
        Write-Host "WARN: Windows startup inventory refresh failed: $($_.Exception.Message)" -ForegroundColor DarkYellow
    }

    $stamp = Get-Date -Format 'yyyyMMdd_HHmmss'
    $backupRoot = Join-Path $LogsDir ('Startup_Apps_Performance_Backup_' + $stamp)
    New-Item -ItemType Directory -Path $backupRoot -Force | Out-Null
    $backupPath = Join-Path $backupRoot 'startup-approved-backup.json'
    $backup = [pscustomobject]@{
        SchemaVersion=2
        CapturedAtUtc=[DateTime]::UtcNow.ToString('o')
        RunCommands=$runCommandsBefore
        ApprovalChanges=$backupItems.ToArray()
    }
    [IO.File]::WriteAllText($backupPath,(ConvertTo-Json -InputObject $backup -Depth 10),[Text.UTF8Encoding]::new($false))

    Write-Host "DONE: disabled=$script:ChangedCount preserved=$script:ProtectedCount failed=$script:FailedCount" -ForegroundColor Green
    Write-Host "Backup: $backupPath" -ForegroundColor Green
    Write-Host 'Restart Windows, then use Settings > Apps > Startup to re-enable any optional app you want.' -ForegroundColor Yellow
} catch {
    Write-Host "Startup Apps performance profile failed: $($_.Exception.Message)" -ForegroundColor Red
    exit 1
} finally {
    Stop-TaC9Log
}
