[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [ValidateSet('Backup','Finalize','Restore','Inspect')]
    [string]$Mode,

    [Parameter(Mandatory = $true)]
    [string]$SnapshotPath,

    [string]$AdvancedStatePath = '',
    [string]$ProgressPath = '',

    [ValidateRange(0,10000)]
    [int]$ApplyWarningCount = 0,

    # Used only by the build test. Production calls leave this empty.
    [string]$FixtureRegistrySubKey = ''
)

$ErrorActionPreference = 'Stop'
$script:TaC9SnapshotSchema = 2
$script:TaC9TargetPowerGuid = 'ff7a1d3e-da0a-4d65-8c24-e3cd43a9ab68'
$script:TaC9OriginalPowerGuid = '4c3cb9dc-17c2-4504-b684-96782ee696a7'
$script:TaC9LegacyTargetPowerGuid = 'ff7a1d3e-da0a-4d65-8c24-e3cd43a9ab68'
$script:TaC9RestoreWarnings = New-Object System.Collections.Generic.List[string]

function Write-TaC9SnapshotProgress {
    param([string]$State,[int]$Index,[int]$Total,[string]$Message)
    if ([string]::IsNullOrWhiteSpace($ProgressPath)) { return }
    try {
        $safe = ([string]$Message).Replace([string][char]13, ' ').Replace([string][char]10, ' ').Replace('|', ' ')
        $line = ("{0}|{1}|{2}|{3}" -f $State,$Index,$Total,$safe) + [Environment]::NewLine
        $bytes = [Text.UTF8Encoding]::new($false).GetBytes($line)
        for ($attempt = 0; $attempt -lt 8; $attempt++) {
            try {
                $stream = [IO.FileStream]::new($ProgressPath,[IO.FileMode]::Append,[IO.FileAccess]::Write,[IO.FileShare]::ReadWrite)
                try { $stream.Write($bytes,0,$bytes.Length); $stream.Flush() } finally { $stream.Dispose() }
                break
            } catch {
                if ($attempt -ge 7) { throw }
                Start-Sleep -Milliseconds (20 * ($attempt + 1))
            }
        }
    } catch {}
}

function Write-TaC9SnapshotJson {
    param([string]$Path,[object]$Value)
    $parent = Split-Path -Parent $Path
    if ($parent -and -not (Test-Path -LiteralPath $parent)) {
        New-Item -ItemType Directory -Path $parent -Force | Out-Null
    }
    $json = ConvertTo-Json -InputObject $Value -Depth 24
    [IO.File]::WriteAllText($Path, $json, [Text.UTF8Encoding]::new($false))
}

function Read-TaC9SnapshotJson {
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { throw "Snapshot file is missing: $Path" }
    $raw = [IO.File]::ReadAllText($Path)
    if ([string]::IsNullOrWhiteSpace($raw)) { throw "Snapshot file is empty: $Path" }
    return ($raw | ConvertFrom-Json -ErrorAction Stop)
}

function Get-TaC9SnapshotFileHash {
    param([Parameter(Mandatory=$true)][string]$Path)
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { throw "Snapshot file is missing: $Path" }
    return (Get-FileHash -LiteralPath $Path -Algorithm SHA256 -ErrorAction Stop).Hash.ToUpperInvariant()
}

function Assert-TaC9BeforeSnapshotIntegrity {
    $beforePath = Join-Path $SnapshotPath 'before.json'
    $manifest = Read-TaC9SnapshotJson (Join-Path $SnapshotPath 'manifest.json')
    $expected = ([string]$manifest.BeforeSha256).Trim().ToUpperInvariant()
    if ($expected -notmatch '^[A-F0-9]{64}$') { throw 'The rollback manifest does not contain a valid before-snapshot hash.' }
    $actual = Get-TaC9SnapshotFileHash $beforePath
    if ($actual -cne $expected) { throw 'The rollback snapshot failed its SHA256 integrity check. Restore was stopped.' }
    return (Read-TaC9SnapshotJson $beforePath)
}

function Add-TaC9RestoreWarning {
    param([string]$Message)
    $clean = ([string]$Message).Trim()
    if ([string]::IsNullOrWhiteSpace($clean)) { return }
    $script:TaC9RestoreWarnings.Add($clean) | Out-Null
    Write-TaC9SnapshotProgress 'WARN' 0 8 $clean
}

function Assert-TaC9SnapshotPath {
    $full = [IO.Path]::GetFullPath($SnapshotPath).TrimEnd('\')
    if (-not [string]::IsNullOrWhiteSpace($FixtureRegistrySubKey)) {
        if ($FixtureRegistrySubKey -notlike 'Software\TaC9\SnapshotEngineTests\*') {
            throw 'Fixture registry paths must stay under HKCU\Software\TaC9\SnapshotEngineTests.'
        }
        return $full
    }

    $requiredRoot = [IO.Path]::GetFullPath((Join-Path $env:ProgramData 'TaC9\PersonalSettingsBackups')).TrimEnd('\')
    if (-not $full.StartsWith($requiredRoot + '\', [StringComparison]::OrdinalIgnoreCase)) {
        throw "Refusing to use a Personal Settings snapshot outside $requiredRoot"
    }
    return $full
}

function Assert-TaC9SnapshotAdministrator {
    if (-not [string]::IsNullOrWhiteSpace($FixtureRegistrySubKey)) { return }
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = New-Object Security.Principal.WindowsPrincipal($identity)
    if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
        throw 'Personal Settings backup and restore must run as administrator.'
    }
}

function Get-TaC9RegistryId {
    param([string]$Hive,[string]$View,[string]$SubKey,[string]$Name)
    return (($Hive,$View,$SubKey,$Name) -join [char]31)
}

function Get-TaC9RegistryKeyId {
    param([string]$Hive,[string]$View,[string]$SubKey)
    return (($Hive,$View,$SubKey) -join [char]31)
}

function Get-TaC9RegistryHiveEnum {
    param([string]$Hive)
    return [Microsoft.Win32.RegistryHive]([Enum]::Parse([Microsoft.Win32.RegistryHive], $Hive, $true))
}

function Get-TaC9RegistryViewEnum {
    param([string]$View)
    return [Microsoft.Win32.RegistryView]([Enum]::Parse([Microsoft.Win32.RegistryView], $View, $true))
}

function ConvertTo-TaC9RegistryData {
    param([object]$Value,[Microsoft.Win32.RegistryValueKind]$Kind)
    switch ($Kind) {
        'Binary' { return [Convert]::ToBase64String([byte[]]$Value) }
        'None' { return [Convert]::ToBase64String([byte[]]$Value) }
        'MultiString' { return ,([string[]]$Value) }
        'DWord' { return ([string][int32]$Value) }
        'QWord' { return ([string][int64]$Value) }
        default { return [string]$Value }
    }
}

function ConvertFrom-TaC9RegistryData {
    param([object]$Data,[string]$Kind)
    switch ($Kind) {
        'Binary' { return ,([byte[]][Convert]::FromBase64String([string]$Data)) }
        'None' { return ,([byte[]][Convert]::FromBase64String([string]$Data)) }
        'MultiString' { return ,([string[]]@($Data)) }
        'DWord' { return [int32]::Parse([string]$Data, [Globalization.CultureInfo]::InvariantCulture) }
        'QWord' { return [int64]::Parse([string]$Data, [Globalization.CultureInfo]::InvariantCulture) }
        default { return [string]$Data }
    }
}

function New-TaC9RegistryDefinition {
    param([string]$Hive,[string]$View,[string]$SubKey,[bool]$Recursive = $false)
    return [pscustomobject]@{ Hive=$Hive; View=$View; SubKey=$SubKey.Trim('\'); Recursive=$Recursive }
}

function Get-TaC9LoadedUserSids {
    $result = New-Object System.Collections.Generic.List[string]
    try {
        $base = [Microsoft.Win32.RegistryKey]::OpenBaseKey([Microsoft.Win32.RegistryHive]::Users, [Microsoft.Win32.RegistryView]::Registry64)
        try {
            foreach ($name in $base.GetSubKeyNames()) {
                if ($name -match '^S-1-5-21-' -and $name -notmatch '_Classes$') { $result.Add($name) | Out-Null }
            }
        } finally { $base.Dispose() }
    } catch {}
    return @($result.ToArray() | Select-Object -Unique)
}

function Find-TaC9RegistrySubKeys {
    param([string]$Hive,[string]$View,[string]$RootSubKey,[string]$Pattern)
    $found = New-Object System.Collections.Generic.List[string]
    $base = $null
    try {
        $base = [Microsoft.Win32.RegistryKey]::OpenBaseKey((Get-TaC9RegistryHiveEnum $Hive), (Get-TaC9RegistryViewEnum $View))
        $pending = New-Object System.Collections.Generic.Stack[string]
        $pending.Push($RootSubKey.Trim('\'))
        while ($pending.Count -gt 0) {
            $path = $pending.Pop()
            $key = $null
            try {
                $key = $base.OpenSubKey($path, $false)
                if ($null -eq $key) { continue }
                if ($path -match $Pattern) { $found.Add($path) | Out-Null }
                foreach ($child in $key.GetSubKeyNames()) { $pending.Push(($path + '\' + $child)) }
            } catch {} finally { if ($key) { $key.Dispose() } }
        }
    } catch {} finally { if ($base) { $base.Dispose() } }
    return @($found.ToArray() | Select-Object -Unique)
}

function Get-TaC9RegistryDefinitions {
    if (-not [string]::IsNullOrWhiteSpace($FixtureRegistrySubKey)) {
        return @(New-TaC9RegistryDefinition 'CurrentUser' 'Registry64' $FixtureRegistrySubKey $true)
    }

    $definitions = New-Object System.Collections.Generic.List[object]
    $lm = @(
        @('SOFTWARE\Microsoft\Windows\CurrentVersion\Device Metadata',$false),
        @('SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\DataCollection',$false),
        @('SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System',$false),
        @('SOFTWARE\Policies\Microsoft\MicrosoftAccount',$false),
        @('SOFTWARE\Microsoft\Windows NT\CurrentVersion\Sensor\Overrides\{BFA794E4-F964-4FDB-90F6-51056BFE4B44}',$false),
        @('SOFTWARE\Policies\Microsoft\Windows\DataCollection',$false),
        @('SOFTWARE\Microsoft\PolicyManager\current\device\Connectivity',$false),
        @('SOFTWARE\Microsoft\PolicyManager\current\user\Connectivity',$false),
        @('SOFTWARE\Policies\Microsoft\Windows\System',$false),
        @('SOFTWARE\Policies\Microsoft\Windows\GameDVR',$false),
        @('SOFTWARE\Policies\Microsoft\Games',$false),
        @('SOFTWARE\Policies\Microsoft\Windows\CloudContent',$false),
        @('SOFTWARE\Policies\Microsoft\Windows\Windows Search',$false),
        @('SOFTWARE\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore\location',$false),
        @('SYSTEM\Maps',$false),
        @('SYSTEM\CurrentControlSet\Control\Session Manager\Environment',$false),
        @('SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer',$false),
        @('SOFTWARE\Policies\WindowsNotepad',$false),
        @('SOFTWARE\Policies\Microsoft\Windows\WindowsCopilot',$false),
        @('SOFTWARE\Policies\Microsoft\EdgeUpdate',$false),
        @('SOFTWARE\Policies\Microsoft\Edge',$true),
        @('SOFTWARE\Policies\Microsoft\Windows\CurrentVersion\PushNotifications',$false),
        @('SOFTWARE\Policies\Microsoft\Windows\Explorer',$false),
        @('SYSTEM\CurrentControlSet\Control\Session Manager\Power',$false),
        @('SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\FlyoutMenuSettings',$false),
        @('SYSTEM\CurrentControlSet\Control\Session Manager',$false),
        @('SYSTEM\CurrentControlSet\Services\Tcpip6\Parameters',$true),
        @('SYSTEM\CurrentControlSet\Services\iphlpsvc\Teredo',$true),
        @('SOFTWARE\Policies\Microsoft\Windows NT\Terminal Services\Client',$false),
        @('SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate',$true),
        @('SOFTWARE\Microsoft\Windows NT\CurrentVersion\Image File Execution Options\csrss.exe\PerfOptions',$false),
        @('SYSTEM\CurrentControlSet\Control\PriorityControl',$false),
        @('SYSTEM\CurrentControlSet\Control\Session Manager\kernel',$false),
        @('SYSTEM\CurrentControlSet\Services\storport\Parameters',$false),
        @('SYSTEM\CurrentControlSet\Control\Session Manager\Memory Management',$false),
        @('SYSTEM\CurrentControlSet\Control\GraphicsDrivers',$false)
    )
    foreach ($item in $lm) { $definitions.Add((New-TaC9RegistryDefinition 'LocalMachine' 'Registry64' $item[0] ([bool]$item[1]))) | Out-Null }

    $cu = @(
        @('SOFTWARE\Microsoft\InputPersonalization',$true),
        @('SOFTWARE\Microsoft\Windows NT\CurrentVersion\Sensor\Permissions\{BFA794E4-F964-4FDB-90F6-51056BFE4B44}',$false),
        @('SOFTWARE\Microsoft\Siuf\Rules',$false),
        @('SOFTWARE\Microsoft\Windows\CurrentVersion\AdvertisingInfo',$false),
        @('SOFTWARE\Microsoft\Windows\CurrentVersion\Privacy',$false),
        @('SOFTWARE\Microsoft\Windows\CurrentVersion\ContentDeliveryManager',$false),
        @('SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\VisualEffects',$true),
        @('Control Panel\Desktop',$true),
        @('SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\Advanced',$false),
        @('SOFTWARE\Microsoft\Windows\DWM',$false),
        @('Control Panel\Accessibility\UserPreferences',$false),
        @('Control Panel\Accessibility\AnimationEffects',$false),
        @('SOFTWARE\Microsoft\Windows\CurrentVersion\Themes\Personalize',$false),
        @('Control Panel\Cursors',$false),
        @('SOFTWARE\Policies\Microsoft\Windows\CurrentVersion\PushNotifications',$false),
        @('SOFTWARE\Policies\Microsoft\Windows\Explorer',$false),
        @('SOFTWARE\Microsoft\Windows\CurrentVersion\PushNotifications',$false),
        @('SOFTWARE\Microsoft\Windows\CurrentVersion\Notifications\Settings',$true),
        @('SOFTWARE\Microsoft\Windows\CurrentVersion\UserProfileEngagement',$false),
        @('SOFTWARE\Policies\Microsoft\Windows\System',$false),
        @('SOFTWARE\Microsoft\Windows\CurrentVersion\CrossDeviceResume\Configuration',$false),
        @('SOFTWARE\Microsoft\Windows\CurrentVersion\CDP',$false),
        @('SYSTEM\GameConfigStore',$false),
        @('SOFTWARE\Microsoft\GameBar',$false),
        @('SOFTWARE\Microsoft\Windows\CurrentVersion\GameDVR',$false),
        @('SOFTWARE\Policies\Microsoft\Windows\GameDVR',$false),
        @('SOFTWARE\Classes\ms-gamebar',$true),
        @('SOFTWARE\Classes\ms-gamebarservices',$true),
        @('SOFTWARE\Microsoft\Speech_OneCore\Settings\OnlineSpeechPrivacy',$false),
        @('SOFTWARE\Microsoft\Input\TIPC',$false),
        @('SOFTWARE\Microsoft\Personalization\Settings',$false),
        @('SOFTWARE\Policies\Microsoft\Windows\WindowsCopilot',$false),
        @('SOFTWARE\Classes\Local Settings\Software\Microsoft\Windows\Shell\Bags',$true),
        @('SOFTWARE\Classes\Local Settings\Software\Microsoft\Windows\Shell\BagMRU',$true),
        @('SOFTWARE\Classes\CLSID\{f874310e-b6b7-47dc-bc84-b9e6b38f5903}',$false),
        @('SOFTWARE\Microsoft\Windows\CurrentVersion\BackgroundAccessApplications',$false),
        @('SOFTWARE\Microsoft\Windows\CurrentVersion\StorageSense\Parameters\StoragePolicy',$false),
        @('SOFTWARE\Microsoft\Terminal Server Client',$false),
        @('Control Panel\Mouse',$false)
    )
    foreach ($item in $cu) { $definitions.Add((New-TaC9RegistryDefinition 'CurrentUser' 'Registry64' $item[0] ([bool]$item[1]))) | Out-Null }

    foreach ($view in @('Registry64','Registry32')) {
        foreach ($hive in @('CurrentUser','LocalMachine')) {
            foreach ($sub in @(
                'SOFTWARE\Microsoft\Windows\CurrentVersion\Run',
                'SOFTWARE\Microsoft\Windows\CurrentVersion\RunOnce',
                'SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run',
                'SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run32',
                'SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\StartupFolder'
            )) {
                $definitions.Add((New-TaC9RegistryDefinition $hive $view $sub $false)) | Out-Null
            }
        }
    }

    foreach ($sid in (Get-TaC9LoadedUserSids)) {
        foreach ($item in @(
            @("$sid\SOFTWARE\Microsoft\Windows\CurrentVersion\PushNotifications",$false),
            @("$sid\SOFTWARE\Microsoft\Windows\CurrentVersion\Notifications\Settings",$true),
            @("$sid\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\Advanced",$false),
            @("$sid\SOFTWARE\Microsoft\Windows\CurrentVersion\UserProfileEngagement",$false),
            @("$sid\SOFTWARE\Microsoft\Windows\CurrentVersion\ContentDeliveryManager",$false)
        )) {
            $definitions.Add((New-TaC9RegistryDefinition 'Users' 'Registry64' $item[0] ([bool]$item[1]))) | Out-Null
        }
    }

    foreach ($root in @('SOFTWARE\Microsoft\PolicyManager\providers','SOFTWARE\Microsoft\PolicyManager\AdmxInstalled')) {
        foreach ($match in (Find-TaC9RegistrySubKeys 'LocalMachine' 'Registry64' $root '(?i)CrossDeviceResume|DisableCrossDeviceResume')) {
            $definitions.Add((New-TaC9RegistryDefinition 'LocalMachine' 'Registry64' $match $true)) | Out-Null
        }
    }

    return $definitions.ToArray()
}

function Add-TaC9RegistryValueSnapshot {
    param(
        [System.Collections.Generic.List[object]]$Values,
        [System.Collections.Generic.HashSet[string]]$SeenValues,
        [string]$Hive,[string]$View,[string]$SubKey,[string]$Name,
        [Microsoft.Win32.RegistryKey]$Key
    )
    $id = Get-TaC9RegistryId $Hive $View $SubKey $Name
    if (-not $SeenValues.Add($id)) { return }
    try {
        $kind = $Key.GetValueKind($Name)
        $raw = $Key.GetValue($Name, $null, [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
        $Values.Add([pscustomobject]@{
            Id=$id; Hive=$Hive; View=$View; SubKey=$SubKey; Name=$Name
            Kind=[string]$kind; Data=(ConvertTo-TaC9RegistryData $raw $kind)
        }) | Out-Null
    } catch {}
}

function Add-TaC9RegistryTreeSnapshot {
    param(
        [object]$Definition,
        [System.Collections.Generic.List[object]]$Keys,
        [System.Collections.Generic.List[object]]$Values,
        [System.Collections.Generic.HashSet[string]]$SeenKeys,
        [System.Collections.Generic.HashSet[string]]$SeenValues
    )
    $base = $null
    try {
        $base = [Microsoft.Win32.RegistryKey]::OpenBaseKey((Get-TaC9RegistryHiveEnum $Definition.Hive), (Get-TaC9RegistryViewEnum $Definition.View))
        $pending = New-Object System.Collections.Generic.Stack[string]
        $pending.Push([string]$Definition.SubKey)
        while ($pending.Count -gt 0) {
            $subKey = $pending.Pop()
            $key = $null
            try {
                $key = $base.OpenSubKey($subKey, $false)
                if ($null -eq $key) { continue }
                $keyId = Get-TaC9RegistryKeyId $Definition.Hive $Definition.View $subKey
                if ($SeenKeys.Add($keyId)) {
                    $Keys.Add([pscustomobject]@{ Id=$keyId; Hive=$Definition.Hive; View=$Definition.View; SubKey=$subKey }) | Out-Null
                }
                foreach ($name in $key.GetValueNames()) {
                    Add-TaC9RegistryValueSnapshot $Values $SeenValues $Definition.Hive $Definition.View $subKey $name $key
                }
                if ([bool]$Definition.Recursive) {
                    foreach ($child in $key.GetSubKeyNames()) { $pending.Push(($subKey + '\' + $child)) }
                }
            } catch {} finally { if ($key) { $key.Dispose() } }
        }
    } finally { if ($base) { $base.Dispose() } }
}

function Add-TaC9ServiceStartSnapshots {
    param(
        [System.Collections.Generic.List[object]]$Values,
        [System.Collections.Generic.HashSet[string]]$SeenValues
    )
    $base = $null
    $services = $null
    try {
        $base = [Microsoft.Win32.RegistryKey]::OpenBaseKey([Microsoft.Win32.RegistryHive]::LocalMachine, [Microsoft.Win32.RegistryView]::Registry64)
        $services = $base.OpenSubKey('SYSTEM\CurrentControlSet\Services', $false)
        if ($null -eq $services) { return }
        foreach ($serviceName in $services.GetSubKeyNames()) {
            $path = 'SYSTEM\CurrentControlSet\Services\' + $serviceName
            $key = $null
            try {
                $key = $base.OpenSubKey($path, $false)
                if ($null -eq $key) { continue }
                foreach ($name in @('Start','DelayedAutoStart')) {
                    if ($key.GetValueNames() -contains $name) {
                        Add-TaC9RegistryValueSnapshot $Values $SeenValues 'LocalMachine' 'Registry64' $path $name $key
                    }
                }
            } catch {} finally { if ($key) { $key.Dispose() } }
        }
    } finally {
        if ($services) { $services.Dispose() }
        if ($base) { $base.Dispose() }
    }
}

function Get-TaC9RegistrySnapshot {
    $keys = New-Object System.Collections.Generic.List[object]
    $values = New-Object System.Collections.Generic.List[object]
    $seenKeys = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    $seenValues = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    foreach ($definition in (Get-TaC9RegistryDefinitions)) {
        Add-TaC9RegistryTreeSnapshot $definition $keys $values $seenKeys $seenValues
    }
    if ([string]::IsNullOrWhiteSpace($FixtureRegistrySubKey)) {
        Add-TaC9ServiceStartSnapshots $values $seenValues
    }
    return [pscustomobject]@{ Keys=$keys.ToArray(); Values=$values.ToArray() }
}

function Get-TaC9ServiceSnapshot {
    if (-not [string]::IsNullOrWhiteSpace($FixtureRegistrySubKey)) { return @() }
    $result = New-Object System.Collections.Generic.List[object]
    try {
        foreach ($svc in (Get-CimInstance Win32_Service -ErrorAction Stop)) {
            $result.Add([pscustomobject]@{
                Name=[string]$svc.Name
                CanonicalName=([string]$svc.Name -replace '_[0-9a-fA-F]+$','')
                State=[string]$svc.State
                StartMode=[string]$svc.StartMode
            }) | Out-Null
        }
    } catch {}
    return $result.ToArray()
}

function Get-TaC9ScheduledTaskSnapshot {
    if (-not [string]::IsNullOrWhiteSpace($FixtureRegistrySubKey)) { return @() }
    $result = New-Object System.Collections.Generic.List[object]
    try {
        foreach ($task in (Get-ScheduledTask -ErrorAction Stop)) {
            $enabled = $true
            try { $enabled = [bool]$task.Settings.Enabled } catch { $enabled = ([string]$task.State -ne 'Disabled') }
            $result.Add([pscustomobject]@{
                Id=([string]$task.TaskPath + [string]$task.TaskName)
                TaskPath=[string]$task.TaskPath
                TaskName=[string]$task.TaskName
                Enabled=$enabled
            }) | Out-Null
        }
    } catch {}
    return $result.ToArray()
}

function Get-TaC9PowerSchemeList {
    $result = New-Object System.Collections.Generic.List[object]
    try {
        foreach ($line in @(& powercfg.exe /list 2>$null)) {
            $guidMatch = [regex]::Match([string]$line, '[A-Fa-f0-9]{8}(?:-[A-Fa-f0-9]{4}){3}-[A-Fa-f0-9]{12}')
            if (-not $guidMatch.Success) { continue }
            $nameMatch = [regex]::Match([string]$line, '\((?<Name>.*)\)')
            $result.Add([pscustomobject]@{
                Guid=$guidMatch.Value.ToLowerInvariant()
                Name=if ($nameMatch.Success) { $nameMatch.Groups['Name'].Value.Trim() } else { '' }
                IsActive=([string]$line -match '\*\s*$')
            }) | Out-Null
        }
    } catch {}
    return $result.ToArray()
}

function Get-TaC9SnapshotPowerTargetGuid {
    param([object]$Power)
    if ($null -eq $Power) { return $script:TaC9TargetPowerGuid }
    $recorded = if ($Power.PSObject.Properties['TargetGuid']) { [string]$Power.TargetGuid } else { '' }
    if ([string]::IsNullOrWhiteSpace($recorded)) {
        if ($Power.PSObject.Properties['TargetScope'] -and [string]$Power.TargetScope -eq 'AssignedGuid') {
            throw 'The scoped power snapshot is missing its target plan GUID.'
        }
        # Snapshots written before separate plans existed targeted the original fixed GUID.
        return $script:TaC9LegacyTargetPowerGuid
    }
    if ($recorded -notmatch '^[A-Fa-f0-9]{8}(?:-[A-Fa-f0-9]{4}){3}-[A-Fa-f0-9]{12}$') { throw 'The power snapshot target GUID is invalid.' }
    return $recorded.ToLowerInvariant()
}

function Get-TaC9PowerSnapshot {
    param([string]$Phase,[object]$BaselinePower = $null)
    if (-not [string]::IsNullOrWhiteSpace($FixtureRegistrySubKey)) { return $null }
    $schemes = @(Get-TaC9PowerSchemeList)
    $active = [string](@($schemes | Where-Object IsActive | Select-Object -First 1).Guid)
    if ([string]::IsNullOrWhiteSpace($active)) {
        try {
            $text = (& powercfg.exe /getactivescheme 2>$null | Out-String)
            $m = [regex]::Match($text, '[A-Fa-f0-9]{8}(?:-[A-Fa-f0-9]{4}){3}-[A-Fa-f0-9]{12}')
            if ($m.Success) { $active = $m.Value.ToLowerInvariant() }
        } catch {}
    }

    $targetGuid = Get-TaC9SnapshotPowerTargetGuid $BaselinePower
    $assignedScope = ($null -eq $BaselinePower -or ($BaselinePower.PSObject.Properties['TargetScope'] -and [string]$BaselinePower.TargetScope -eq 'AssignedGuid'))
    $legacyIncludedOriginal = $false
    $legacyRecordedGuids = @()
    if ($null -ne $BaselinePower -and $BaselinePower.PSObject.Properties['TargetSchemes']) {
        $legacyRecordedGuids = @($BaselinePower.TargetSchemes | ForEach-Object { [string]$_.Guid })
        $legacyIncludedOriginal = @($BaselinePower.TargetSchemes | Where-Object { [string]$_.Guid -ieq $script:TaC9OriginalPowerGuid }).Count -gt 0
    }
    $targets = @($schemes | Where-Object {
        if ($assignedScope) { [string]$_.Guid -ieq $targetGuid }
        else {
            # An old V2 run could not have created the separate Original plan.
            ([string]$_.Guid -ine $script:TaC9OriginalPowerGuid -or $legacyIncludedOriginal) -and
            (([string]$_.Guid -ieq $targetGuid) -or ([string]$_.Guid -in $legacyRecordedGuids) -or ([string]$_.Name -match '(?i)TaC.*9.*Power'))
        }
    })
    $targetRecords = New-Object System.Collections.Generic.List[object]
    foreach ($target in $targets) {
        $backupFile = ''
        if ($Phase -eq 'Before') {
            try {
                $backupFile = Join-Path $SnapshotPath ('power\before-' + [string]$target.Guid + '.pow')
                New-Item -ItemType Directory -Path (Split-Path -Parent $backupFile) -Force | Out-Null
                & powercfg.exe /export $backupFile ([string]$target.Guid) 2>&1 | Out-Null
                if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $backupFile -PathType Leaf)) { $backupFile = '' }
            } catch { $backupFile = '' }
        }
        $targetRecords.Add([pscustomobject]@{
            Guid=[string]$target.Guid
            Name=[string]$target.Name
            BackupFile=$backupFile
        }) | Out-Null
    }

    $hibernateEnabled = $null
    try {
        $hibernateEnabled = [int](Get-ItemPropertyValue -LiteralPath 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Power' -Name HibernateEnabled -ErrorAction Stop)
    } catch {}
    $firstTarget = @($targetRecords.ToArray() | Select-Object -First 1)
    return [pscustomobject]@{
        CaptureSucceeded=($schemes.Count -gt 0 -and -not [string]::IsNullOrWhiteSpace($active))
        ActiveGuid=$active
        TargetGuid=$targetGuid
        TargetScope=if ($assignedScope) { 'AssignedGuid' } else { 'LegacyNamedPlans' }
        TargetExisted=($targetRecords.Count -gt 0)
        TargetBackupFile=if ($firstTarget.Count -gt 0) { [string]$firstTarget[0].BackupFile } else { '' }
        TargetSchemes=$targetRecords.ToArray()
        HibernateEnabled=$hibernateEnabled
    }
}

function Get-TaC9BcdSnapshot {
    if (-not [string]::IsNullOrWhiteSpace($FixtureRegistrySubKey)) { return $null }
    $captured = $false
    $elements = [ordered]@{}
    $tracked = @(
        'tscsyncpolicy','disabledynamictick','useplatformclock','useplatformtick',
        'hypervisorlaunchtype','vsmlaunchtype','testsigning','nointegritychecks',
        'nx','bootmenupolicy'
    )
    try {
        $text = (& bcdedit.exe /enum '{current}' 2>$null | Out-String)
        # BCDEdit can return exit code 1 for an unrelated stale recovery-device entry
        # while still returning a complete {current} loader record.
        $captured = ($text -match '(?im)^\s*identifier\s+\{current\}\s*$')
        foreach ($element in $tracked) {
            $m = [regex]::Match($text, ('(?im)^\s*' + [regex]::Escape($element) + '\s+(.+?)\s*$'))
            $elements[$element] = [pscustomobject]@{
                Exists=$m.Success
                Value=if ($m.Success) { $m.Groups[1].Value.Trim() } else { '' }
            }
        }
    } catch {}
    $tsc = $elements['tscsyncpolicy']
    return [pscustomobject]@{
        CaptureSucceeded=$captured
        Elements=[pscustomobject]$elements
        # Kept for compatibility with snapshots created by v11.2.0.20 and earlier.
        TscSyncPolicyExists=if ($tsc) { [bool]$tsc.Exists } else { $false }
        TscSyncPolicy=if ($tsc) { [string]$tsc.Value } else { '' }
    }
}

function Get-TaC9PnpSafetySnapshot {
    if (-not [string]::IsNullOrWhiteSpace($FixtureRegistrySubKey)) { return @() }
    $result = New-Object System.Collections.Generic.List[object]
    try {
        foreach ($device in (Get-CimInstance Win32_PnPEntity -ErrorAction Stop | Where-Object { $_.PNPClass -in @('Mouse','HIDClass','USB','Bluetooth','Keyboard') })) {
            if ([string]::IsNullOrWhiteSpace([string]$device.PNPDeviceID)) { continue }
            $result.Add([pscustomobject]@{
                Id=[string]$device.PNPDeviceID
                Class=[string]$device.PNPClass
                Name=[string]$device.Name
                ConfigManagerErrorCode=[int]$device.ConfigManagerErrorCode
            }) | Out-Null
        }
    } catch {}
    return $result.ToArray()
}

function Get-TaC9NetworkBindingSnapshot {
    if (-not [string]::IsNullOrWhiteSpace($FixtureRegistrySubKey)) { return @() }
    $result = New-Object System.Collections.Generic.List[object]
    try {
        foreach ($binding in (Get-NetAdapterBinding -ComponentID ms_tcpip6 -ErrorAction Stop)) {
            $guid = ''
            try { $guid = [string](Get-NetAdapter -Name $binding.Name -ErrorAction Stop | Select-Object -First 1).InterfaceGuid } catch {}
            $result.Add([pscustomobject]@{
                Id=if ($guid) { $guid } else { [string]$binding.InterfaceDescription }
                Name=[string]$binding.Name
                InterfaceDescription=[string]$binding.InterfaceDescription
                InterfaceGuid=$guid
                Enabled=[bool]$binding.Enabled
            }) | Out-Null
        }
    } catch {}
    return $result.ToArray()
}

function Get-TaC9OptionalFeatureSnapshot {
    if (-not [string]::IsNullOrWhiteSpace($FixtureRegistrySubKey)) { return @() }
    $result = New-Object System.Collections.Generic.List[object]
    foreach ($name in @('Recall')) {
        try {
            $feature = Get-WindowsOptionalFeature -Online -FeatureName $name -ErrorAction Stop
            $result.Add([pscustomobject]@{ Name=$name; State=[string]$feature.State }) | Out-Null
        } catch {}
    }
    return $result.ToArray()
}

function Get-TaC9DefenderSnapshot {
    if (-not [string]::IsNullOrWhiteSpace($FixtureRegistrySubKey)) { return $null }
    try {
        $preference = Get-MpPreference -ErrorAction Stop
        return [pscustomobject]@{ Present=$true; SubmitSamplesConsent=[int]$preference.SubmitSamplesConsent }
    } catch { return [pscustomobject]@{ Present=$false; SubmitSamplesConsent=$null } }
}

function Get-TaC9AppxSnapshot {
    if (-not [string]::IsNullOrWhiteSpace($FixtureRegistrySubKey)) { return $null }
    $pattern = '(?i)(WidgetsPlatformRuntime|Client\.WebExperience|Copilot|MicrosoftOfficeHub|Client\.CoreAI|Windows\.Ai\.Copilot\.Provider)'
    $installed = New-Object System.Collections.Generic.List[object]
    $provisioned = New-Object System.Collections.Generic.List[object]
    try {
        foreach ($pkg in (Get-AppxPackage -AllUsers -ErrorAction SilentlyContinue | Where-Object { $_.Name -match $pattern })) {
            $installed.Add([pscustomobject]@{
                Name=[string]$pkg.Name
                PackageFullName=[string]$pkg.PackageFullName
                PackageFamilyName=[string]$pkg.PackageFamilyName
                InstallLocation=[string]$pkg.InstallLocation
            }) | Out-Null
        }
    } catch {}
    try {
        foreach ($pkg in (Get-AppxProvisionedPackage -Online -ErrorAction SilentlyContinue | Where-Object { $_.DisplayName -match $pattern -or $_.PackageName -match $pattern })) {
            $provisioned.Add([pscustomobject]@{
                DisplayName=[string]$pkg.DisplayName
                PackageName=[string]$pkg.PackageName
                InstallLocation=[string]$pkg.InstallLocation
            }) | Out-Null
        }
    } catch {}
    return [pscustomobject]@{ Installed=$installed.ToArray(); Provisioned=$provisioned.ToArray() }
}

function Get-TaC9FileSnapshot {
    param([string]$Path)
    if ([string]::IsNullOrWhiteSpace($Path)) { return [pscustomobject]@{ Path=''; Exists=$false; Base64='' } }
    try {
        if (Test-Path -LiteralPath $Path -PathType Leaf) {
            return [pscustomobject]@{ Path=$Path; Exists=$true; Base64=[Convert]::ToBase64String([IO.File]::ReadAllBytes($Path)) }
        }
    } catch {}
    return [pscustomobject]@{ Path=$Path; Exists=$false; Base64='' }
}

function Get-TaC9SystemSnapshot {
    param([string]$Phase,[object]$BaselinePower = $null)
    Write-TaC9SnapshotProgress 'SNAPSHOT' 1 8 'Capturing registry values and startup approvals...'
    $registry = Get-TaC9RegistrySnapshot
    Write-TaC9SnapshotProgress 'SNAPSHOT' 2 8 'Capturing service startup and running states...'
    $services = @(Get-TaC9ServiceSnapshot)
    Write-TaC9SnapshotProgress 'SNAPSHOT' 3 8 'Capturing scheduled-task enabled states...'
    $tasks = @(Get-TaC9ScheduledTaskSnapshot)
    Write-TaC9SnapshotProgress 'SNAPSHOT' 4 8 'Capturing power, boot, and network state...'
    $power = Get-TaC9PowerSnapshot $Phase $BaselinePower
    $bcd = Get-TaC9BcdSnapshot
    $network = @(Get-TaC9NetworkBindingSnapshot)
    Write-TaC9SnapshotProgress 'SNAPSHOT' 5 8 'Capturing optional-feature and app state...'
    return [pscustomobject]@{
        SchemaVersion=$script:TaC9SnapshotSchema
        Phase=$Phase
        CapturedAtUtc=[DateTime]::UtcNow.ToString('o')
        ComputerName=$env:COMPUTERNAME
        UserName=[Security.Principal.WindowsIdentity]::GetCurrent().Name
        UserSid=[string][Security.Principal.WindowsIdentity]::GetCurrent().User.Value
        Registry=$registry
        Services=$services
        ScheduledTasks=$tasks
        Power=$power
        Bcd=$bcd
        NetworkBindings=$network
        PnpSafety=@(Get-TaC9PnpSafetySnapshot)
        OptionalFeatures=@(Get-TaC9OptionalFeatureSnapshot)
        Defender=(Get-TaC9DefenderSnapshot)
        Appx=(Get-TaC9AppxSnapshot)
        AdvancedState=(Get-TaC9FileSnapshot $AdvancedStatePath)
    }
}

function Test-TaC9SnapshotValid {
    param([object]$Snapshot)
    if ($null -eq $Snapshot) { return $false }
    if ([int]$Snapshot.SchemaVersion -ne $script:TaC9SnapshotSchema) { return $false }
    if (@($Snapshot.Registry.Values).Count -lt 1) { return $false }
    if ([string]::IsNullOrWhiteSpace($FixtureRegistrySubKey)) {
        if (@($Snapshot.Services).Count -lt 1) { return $false }
        if (@($Snapshot.ScheduledTasks).Count -lt 1) { return $false }
        if ($null -eq $Snapshot.Power -or -not [bool]$Snapshot.Power.CaptureSucceeded) { return $false }
        if ($null -eq $Snapshot.Bcd -or -not [bool]$Snapshot.Bcd.CaptureSucceeded) { return $false }
        $powerTargets = @()
        if ($Snapshot.Power.PSObject.Properties['TargetSchemes']) { $powerTargets = @($Snapshot.Power.TargetSchemes | Where-Object { $null -ne $_ }) }
        if ($powerTargets.Count -eq 0 -and [bool]$Snapshot.Power.TargetExisted) {
            $powerTargets = @([pscustomobject]@{ BackupFile=[string]$Snapshot.Power.TargetBackupFile })
        }
        foreach ($scheme in $powerTargets) {
            if ([string]::IsNullOrWhiteSpace([string]$scheme.BackupFile) -or -not (Test-Path -LiteralPath ([string]$scheme.BackupFile) -PathType Leaf)) { return $false }
        }
    }
    return $true
}

function Get-TaC9ObjectMap {
    param([object[]]$Items,[string]$Property = 'Id')
    $map = @{}
    foreach ($item in @($Items)) {
        if ($null -eq $item) { continue }
        $key = [string]$item.$Property
        if (-not [string]::IsNullOrWhiteSpace($key)) { $map[$key] = $item }
    }
    return $map
}

function Get-TaC9CurrentServiceBySnapshotEntry {
    param([object]$Entry)
    $wanted = [string]$Entry.Name
    $canonical = if ($Entry.PSObject.Properties.Name -contains 'CanonicalName') { [string]$Entry.CanonicalName } else { $wanted -replace '_[0-9a-fA-F]+$','' }
    try {
        $exact = Get-CimInstance Win32_Service -Filter ("Name='" + $wanted.Replace("'","''") + "'") -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($exact) { return $exact }
        return Get-CimInstance Win32_Service -ErrorAction SilentlyContinue |
            Where-Object { ([string]$_.Name -replace '_[0-9a-fA-F]+$','') -ieq $canonical } |
            Select-Object -First 1
    } catch { return $null }
}

function Test-TaC9SnapshotEntryEqual {
    param([object]$A,[object]$B)
    if ($null -eq $A -or $null -eq $B) { return $false }
    if ([string]$A.Kind -ne [string]$B.Kind) { return $false }
    return ((ConvertTo-Json $A.Data -Depth 8 -Compress) -ceq (ConvertTo-Json $B.Data -Depth 8 -Compress))
}

function Restore-TaC9RegistryValue {
    param([object]$Entry)
    $base = $null
    $key = $null
    try {
        $base = [Microsoft.Win32.RegistryKey]::OpenBaseKey((Get-TaC9RegistryHiveEnum $Entry.Hive), (Get-TaC9RegistryViewEnum $Entry.View))
        $key = $base.CreateSubKey([string]$Entry.SubKey)
        if ($null -eq $key) { throw "Could not create/open $($Entry.Hive)\$($Entry.SubKey)" }
        $kind = [Microsoft.Win32.RegistryValueKind]([Enum]::Parse([Microsoft.Win32.RegistryValueKind], [string]$Entry.Kind, $true))
        $value = ConvertFrom-TaC9RegistryData $Entry.Data ([string]$Entry.Kind)
        $key.SetValue([string]$Entry.Name, $value, $kind)
    } finally {
        if ($key) { $key.Dispose() }
        if ($base) { $base.Dispose() }
    }
}

function Remove-TaC9RegistryValue {
    param([object]$Entry)
    $base = $null
    $key = $null
    try {
        $base = [Microsoft.Win32.RegistryKey]::OpenBaseKey((Get-TaC9RegistryHiveEnum $Entry.Hive), (Get-TaC9RegistryViewEnum $Entry.View))
        $key = $base.OpenSubKey([string]$Entry.SubKey, $true)
        if ($key) { $key.DeleteValue([string]$Entry.Name, $false) }
    } finally {
        if ($key) { $key.Dispose() }
        if ($base) { $base.Dispose() }
    }
}

function Restore-TaC9RegistrySnapshot {
    param([object]$Before,[object]$After)
    $beforeValues = Get-TaC9ObjectMap @($Before.Registry.Values)
    $afterValues = Get-TaC9ObjectMap @($After.Registry.Values)
    $beforeKeys = Get-TaC9ObjectMap @($Before.Registry.Keys)
    $afterKeys = Get-TaC9ObjectMap @($After.Registry.Keys)

    foreach ($keyEntry in @($beforeKeys.Values | Sort-Object { ([string]$_.SubKey).Length })) {
        if ($afterKeys.ContainsKey([string]$keyEntry.Id)) { continue }
        $base = $null
        $key = $null
        try {
            $base = [Microsoft.Win32.RegistryKey]::OpenBaseKey((Get-TaC9RegistryHiveEnum $keyEntry.Hive), (Get-TaC9RegistryViewEnum $keyEntry.View))
            $key = $base.CreateSubKey([string]$keyEntry.SubKey)
        } catch { Add-TaC9RestoreWarning "Registry key restore warning: $($keyEntry.SubKey) - $($_.Exception.Message)" }
        finally { if ($key) { $key.Dispose() }; if ($base) { $base.Dispose() } }
    }

    $ids = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    foreach ($id in $beforeValues.Keys) { $ids.Add([string]$id) | Out-Null }
    foreach ($id in $afterValues.Keys) { $ids.Add([string]$id) | Out-Null }
    $changed = 0
    foreach ($id in $ids) {
        $hasBefore = $beforeValues.ContainsKey($id)
        $hasAfter = $afterValues.ContainsKey($id)
        if ($hasBefore -and $hasAfter -and (Test-TaC9SnapshotEntryEqual $beforeValues[$id] $afterValues[$id])) { continue }
        try {
            if ($hasBefore) { Restore-TaC9RegistryValue $beforeValues[$id] }
            elseif ($hasAfter) { Remove-TaC9RegistryValue $afterValues[$id] }
            $changed++
        } catch { Add-TaC9RestoreWarning "Registry value restore warning: $id - $($_.Exception.Message)" }
    }

    foreach ($keyEntry in @($afterKeys.Values | Sort-Object { -([string]$_.SubKey).Length })) {
        if ($beforeKeys.ContainsKey([string]$keyEntry.Id)) { continue }
        $base = $null
        $parent = $null
        try {
            $subKeyPath = [string]$keyEntry.SubKey
            $separator = $subKeyPath.LastIndexOf('\')
            if ($separator -lt 1 -or $separator -ge ($subKeyPath.Length - 1)) { continue }
            $parentPath = $subKeyPath.Substring(0, $separator)
            $leaf = $subKeyPath.Substring($separator + 1)
            if ([string]::IsNullOrWhiteSpace($parentPath) -or [string]::IsNullOrWhiteSpace($leaf)) { continue }
            $base = [Microsoft.Win32.RegistryKey]::OpenBaseKey((Get-TaC9RegistryHiveEnum $keyEntry.Hive), (Get-TaC9RegistryViewEnum $keyEntry.View))
            $parent = $base.OpenSubKey($parentPath, $true)
            if ($parent) { $parent.DeleteSubKey($leaf, $false) }
        } catch {
            # A non-empty key may contain a post-apply user value. Leave it instead of deleting unrelated data.
        } finally { if ($parent) { $parent.Dispose() }; if ($base) { $base.Dispose() } }
    }
    return $changed
}

function Restore-TaC9ServiceConfiguration {
    param([object]$Before,[object]$After)
    $changed = 0
    foreach ($old in @($Before.Services)) {
        if ($null -eq $old) { continue }
        $current = Get-TaC9CurrentServiceBySnapshotEntry $old
        if (-not $current) { continue }
        $name = [string]$current.Name
        $new = [pscustomobject]@{StartMode=[string]$current.StartMode}
        if ([string]$old.StartMode -ne [string]$new.StartMode) {
            try {
                $mode = switch ([string]$old.StartMode) { 'Auto' {'auto'} 'Manual' {'demand'} 'Disabled' {'disabled'} 'Boot' {'boot'} 'System' {'system'} default {$null} }
                if ($mode) {
                    & sc.exe config $name start= $mode 2>&1 | Out-Null
                    if ($LASTEXITCODE -ne 0) { throw "sc.exe returned $LASTEXITCODE" }
                    $verify = Get-CimInstance Win32_Service -Filter ("Name='" + $name.Replace("'","''") + "'") -ErrorAction SilentlyContinue | Select-Object -First 1
                    if (-not $verify -or [string]$verify.StartMode -ne [string]$old.StartMode) { throw 'Startup type did not match after restore.' }
                    $changed++
                }
            } catch { Add-TaC9RestoreWarning "Service startup restore warning: $name - $($_.Exception.Message)" }
        }
    }
    return $changed
}

function Restore-TaC9ServiceRunningStates {
    param([object]$Before,[object]$After)
    $changed = 0
    foreach ($old in @($Before.Services)) {
        if ($null -eq $old) { continue }
        $current = Get-TaC9CurrentServiceBySnapshotEntry $old
        if (-not $current) { continue }
        $name = [string]$current.Name
        $oldRunning = ([string]$old.State -eq 'Running')
        $newRunning = ([string]$current.State -eq 'Running')
        if ($oldRunning -eq $newRunning) { continue }
        try {
            if ($oldRunning) { Start-Service -Name $name -ErrorAction Stop }
            else { Stop-Service -Name $name -Force -ErrorAction Stop }
            $changed++
        } catch { Add-TaC9RestoreWarning "Service running-state restore warning: $name - $($_.Exception.Message)" }
    }
    return $changed
}

function Restore-TaC9ScheduledTasks {
    param([object]$Before,[object]$After)
    $beforeMap = Get-TaC9ObjectMap @($Before.ScheduledTasks)
    $afterMap = Get-TaC9ObjectMap @($After.ScheduledTasks)
    $changed = 0
    foreach ($id in $beforeMap.Keys) {
        if (-not $afterMap.ContainsKey($id)) { continue }
        $old = $beforeMap[$id]; $new = $afterMap[$id]
        if ([bool]$old.Enabled -eq [bool]$new.Enabled) { continue }
        try {
            if ([bool]$old.Enabled) { Enable-ScheduledTask -TaskPath $old.TaskPath -TaskName $old.TaskName -ErrorAction Stop | Out-Null }
            else { Disable-ScheduledTask -TaskPath $old.TaskPath -TaskName $old.TaskName -ErrorAction Stop | Out-Null }
            $changed++
        } catch { Add-TaC9RestoreWarning "Scheduled-task restore warning: $id - $($_.Exception.Message)" }
    }
    return $changed
}

function Get-TaC9RestoreActivePowerGuid {
    $activeText = (& powercfg.exe /getactivescheme 2>$null | Out-String)
    if ($LASTEXITCODE -ne 0) { return '' }
    $match = [regex]::Match($activeText, '[A-Fa-f0-9]{8}(?:-[A-Fa-f0-9]{4}){3}-[A-Fa-f0-9]{12}')
    if ($match.Success) { return $match.Value.ToLowerInvariant() }
    return ''
}

function Restore-TaC9PowerState {
    param([object]$Before,[object]$After)
    if ($null -eq $Before.Power) { return 0 }
    $old = $Before.Power
    $originalActive = [string]$old.ActiveGuid
    $targetGuid = Get-TaC9SnapshotPowerTargetGuid $old
    $assignedScope = ($old.PSObject.Properties['TargetScope'] -and [string]$old.TargetScope -eq 'AssignedGuid')
    $beforeTargets = @()
    if ($old.PSObject.Properties['TargetSchemes']) { $beforeTargets = @($old.TargetSchemes | Where-Object { $null -ne $_ }) }
    if ($beforeTargets.Count -eq 0 -and [bool]$old.TargetExisted) {
        $beforeTargets = @([pscustomobject]@{ Guid=$targetGuid; Name='TaC-_-9s Power Plan'; BackupFile=[string]$old.TargetBackupFile })
    }
    $afterTargets = @()
    if ($null -ne $After -and $null -ne $After.Power) { $afterTargets = @($After.Power.TargetSchemes) }
    if ($assignedScope) {
        if (@($beforeTargets | Where-Object { [string]$_.Guid -ine $targetGuid }).Count -gt 0) { throw 'The power backup contains a plan outside its saved target scope.' }
        $afterTargets = @($afterTargets | Where-Object { [string]$_.Guid -ieq $targetGuid })
    } elseif (@($beforeTargets | Where-Object { [string]$_.Guid -ieq $script:TaC9OriginalPowerGuid }).Count -eq 0) {
        $afterTargets = @($afterTargets | Where-Object { [string]$_.Guid -ine $script:TaC9OriginalPowerGuid })
    }
    $beforeMap = Get-TaC9ObjectMap $beforeTargets 'Guid'
    $afterMap = Get-TaC9ObjectMap $afterTargets 'Guid'
    $tempGuid = [guid]::NewGuid().ToString()
    $tempCreated = $false
    $safeActiveGuid = ''
    try {
        try {
            & powercfg.exe /duplicatescheme SCHEME_BALANCED $tempGuid 2>&1 | Out-Null
            if ($LASTEXITCODE -eq 0) {
                $tempCreated = $true
                & powercfg.exe /setactive $tempGuid 2>&1 | Out-Null
                if ($LASTEXITCODE -eq 0 -and (Get-TaC9RestoreActivePowerGuid) -ieq $tempGuid) { $safeActiveGuid = $tempGuid }
            }
        } catch {}
        if ([string]::IsNullOrWhiteSpace($safeActiveGuid)) {
            try {
                & powercfg.exe /setactive SCHEME_BALANCED 2>&1 | Out-Null
                if ($LASTEXITCODE -eq 0 -and (Get-TaC9RestoreActivePowerGuid) -ieq '381b4222-f694-41f0-9685-ff5bb260df2e') { $safeActiveGuid = '381b4222-f694-41f0-9685-ff5bb260df2e' }
            } catch {}
        }
        if ([string]::IsNullOrWhiteSpace($safeActiveGuid) -or $beforeMap.ContainsKey($safeActiveGuid) -or $afterMap.ContainsKey($safeActiveGuid)) {
            throw 'Could not verify a temporary power-plan switch. Saved power plans were not deleted or replaced.'
        }

        foreach ($guid in $afterMap.Keys) {
            if ($beforeMap.ContainsKey($guid)) { continue }
            try {
                & powercfg.exe /delete ([string]$guid) 2>&1 | Out-Null
                if ($LASTEXITCODE -ne 0) { throw "powercfg delete exit code $LASTEXITCODE" }
            }
            catch { Add-TaC9RestoreWarning "New TaC9 power scheme removal warning for $guid`: $($_.Exception.Message)" }
        }
        foreach ($guid in $beforeMap.Keys) {
            $scheme = $beforeMap[$guid]
            $backupFile = [string]$scheme.BackupFile
            if ([string]::IsNullOrWhiteSpace($backupFile) -or -not (Test-Path -LiteralPath $backupFile -PathType Leaf)) {
                Add-TaC9RestoreWarning "The original TaC9 power scheme backup is unavailable for $guid."
                continue
            }
            try { & powercfg.exe /delete ([string]$guid) 2>&1 | Out-Null } catch {}
            try {
                & powercfg.exe /import $backupFile ([string]$guid) 2>&1 | Out-Null
                if ($LASTEXITCODE -ne 0) { throw "powercfg import exit code $LASTEXITCODE" }
            } catch { Add-TaC9RestoreWarning "TaC9 power scheme restore warning for $guid`: $($_.Exception.Message)" }
        }
        if ($originalActive) {
            & powercfg.exe /setactive $originalActive 2>&1 | Out-Null
            if ($LASTEXITCODE -ne 0) { Add-TaC9RestoreWarning "The original active power scheme could not be reactivated: $originalActive" }
        }
        if ($null -ne $old.HibernateEnabled) {
            if ([int]$old.HibernateEnabled -ne 0) { & powercfg.exe /hibernate on 2>&1 | Out-Null }
            else { & powercfg.exe /hibernate off 2>&1 | Out-Null }
        }
    } catch { Add-TaC9RestoreWarning "Power-state restore warning: $($_.Exception.Message)" }
    finally {
        if ($tempCreated) {
            try {
                $currentActive = Get-TaC9RestoreActivePowerGuid
                if (-not [string]::IsNullOrWhiteSpace($currentActive) -and $currentActive -ine $tempGuid) {
                    & powercfg.exe /delete $tempGuid 2>&1 | Out-Null
                    if ($LASTEXITCODE -ne 0) { Add-TaC9RestoreWarning 'The temporary restore power plan could not be removed.' }
                } else { Add-TaC9RestoreWarning 'The temporary restore power plan was kept because its inactive state could not be verified.' }
            } catch { Add-TaC9RestoreWarning "Temporary power-plan cleanup warning: $($_.Exception.Message)" }
        }
    }
    return 1
}

function Restore-TaC9BcdState {
    param([object]$Before,[object]$After)
    if ($null -eq $Before.Bcd) { return 0 }
    try {
        $entries = New-Object System.Collections.Generic.List[object]
        if ($Before.Bcd.PSObject.Properties.Name -contains 'Elements' -and $Before.Bcd.Elements) {
            foreach ($property in $Before.Bcd.Elements.PSObject.Properties) {
                $entries.Add([pscustomobject]@{Name=[string]$property.Name; Exists=[bool]$property.Value.Exists; Value=[string]$property.Value.Value}) | Out-Null
            }
        } else {
            $entries.Add([pscustomobject]@{Name='tscsyncpolicy';Exists=[bool]$Before.Bcd.TscSyncPolicyExists;Value=[string]$Before.Bcd.TscSyncPolicy}) | Out-Null
        }
        $changed = 0
        foreach ($entry in $entries) {
            if ($entry.Exists) { & bcdedit.exe /set '{current}' $entry.Name $entry.Value 2>&1 | Out-Null }
            else { & bcdedit.exe /deletevalue '{current}' $entry.Name 2>&1 | Out-Null }
            # deletevalue returns 1 when the element is already absent; the final read-back is authoritative.
            $changed++
        }
        $verify = Get-TaC9BcdSnapshot
        foreach ($entry in $entries) {
            if (-not ($verify.Elements.PSObject.Properties.Name -contains $entry.Name)) { continue }
            $actual = $verify.Elements.($entry.Name)
            if ([bool]$actual.Exists -ne [bool]$entry.Exists -or ($entry.Exists -and [string]$actual.Value -ine [string]$entry.Value)) {
                throw "BCD read-back mismatch for $($entry.Name)."
            }
        }
        return $changed
    } catch { Add-TaC9RestoreWarning "BCD restore warning: $($_.Exception.Message)"; return 0 }
}

function Restore-TaC9NetworkBindings {
    param([object]$Before,[object]$After)
    $beforeMap = Get-TaC9ObjectMap @($Before.NetworkBindings)
    $afterMap = Get-TaC9ObjectMap @($After.NetworkBindings)
    $changed = 0
    foreach ($id in $beforeMap.Keys) {
        if (-not $afterMap.ContainsKey($id)) { continue }
        $old = $beforeMap[$id]; $new = $afterMap[$id]
        if ([bool]$old.Enabled -eq [bool]$new.Enabled) { continue }
        try {
            if ([bool]$old.Enabled) { Enable-NetAdapterBinding -Name $old.Name -ComponentID ms_tcpip6 -ErrorAction Stop | Out-Null }
            else { Disable-NetAdapterBinding -Name $old.Name -ComponentID ms_tcpip6 -ErrorAction Stop | Out-Null }
            $changed++
        } catch { Add-TaC9RestoreWarning "IPv6 binding restore warning: $($old.Name) - $($_.Exception.Message)" }
    }
    return $changed
}

function Restore-TaC9PnpSafetyState {
    param([object]$Before,[object]$After)
    $beforeMap = Get-TaC9ObjectMap @($Before.PnpSafety)
    $afterMap = Get-TaC9ObjectMap @($After.PnpSafety)
    $changed = 0
    foreach ($id in $beforeMap.Keys) {
        if (-not $afterMap.ContainsKey($id)) { continue }
        $wasDisabled = ([int]$beforeMap[$id].ConfigManagerErrorCode -eq 22)
        $isDisabled = ([int]$afterMap[$id].ConfigManagerErrorCode -eq 22)
        if (-not $wasDisabled -or $isDisabled) { continue }
        try {
            Disable-PnpDevice -InstanceId ([string]$id) -Confirm:$false -ErrorAction Stop | Out-Null
            $changed++
        } catch { Add-TaC9RestoreWarning "Input-device disabled-state restore warning for $($beforeMap[$id].Name): $($_.Exception.Message)" }
    }
    return $changed
}

function Restore-TaC9OptionalFeatures {
    param([object]$Before,[object]$After)
    $beforeMap = Get-TaC9ObjectMap @($Before.OptionalFeatures) 'Name'
    $afterMap = Get-TaC9ObjectMap @($After.OptionalFeatures) 'Name'
    $changed = 0
    foreach ($name in $beforeMap.Keys) {
        if (-not $afterMap.ContainsKey($name)) { continue }
        $old = [string]$beforeMap[$name].State
        $new = [string]$afterMap[$name].State
        if ($old -eq $new) { continue }
        try {
            if ($old -match '^Enabled') { Enable-WindowsOptionalFeature -Online -FeatureName $name -All -NoRestart -ErrorAction Stop | Out-Null }
            elseif ($old -match '^Disabled') { Disable-WindowsOptionalFeature -Online -FeatureName $name -NoRestart -ErrorAction Stop | Out-Null }
            $changed++
        } catch { Add-TaC9RestoreWarning "Optional-feature restore warning: $name - $($_.Exception.Message)" }
    }
    return $changed
}

function Restore-TaC9DefenderPreference {
    param([object]$Before,[object]$After)
    if ($null -eq $Before.Defender -or -not [bool]$Before.Defender.Present) { return 0 }
    try {
        if ($null -eq $After.Defender -or -not [bool]$After.Defender.Present -or [int]$Before.Defender.SubmitSamplesConsent -ne [int]$After.Defender.SubmitSamplesConsent) {
            Set-MpPreference -SubmitSamplesConsent ([int]$Before.Defender.SubmitSamplesConsent) -ErrorAction Stop
            return 1
        }
    } catch { Add-TaC9RestoreWarning "Defender preference restore warning: $($_.Exception.Message)" }
    return 0
}

function Restore-TaC9RemovedAppxPackages {
    param([object]$Before,[object]$After)
    if ($null -eq $Before.Appx) { return 0 }
    $afterInstalled = Get-TaC9ObjectMap @($After.Appx.Installed) 'PackageFullName'
    $afterProvisioned = Get-TaC9ObjectMap @($After.Appx.Provisioned) 'PackageName'
    $restored = 0
    foreach ($pkg in @($Before.Appx.Installed)) {
        if ($afterInstalled.ContainsKey([string]$pkg.PackageFullName)) { continue }
        $manifest = Join-Path ([string]$pkg.InstallLocation) 'AppxManifest.xml'
        if (-not (Test-Path -LiteralPath $manifest -PathType Leaf)) {
            Add-TaC9RestoreWarning "Windows app payload is no longer present for $($pkg.Name); reinstall it from Microsoft Store if needed."
            continue
        }
        try { Add-AppxPackage -DisableDevelopmentMode -Register $manifest -ForceApplicationShutdown -ErrorAction Stop; $restored++ }
        catch { Add-TaC9RestoreWarning "Windows app re-registration warning for $($pkg.Name): $($_.Exception.Message)" }
    }
    foreach ($pkg in @($Before.Appx.Provisioned)) {
        if ($afterProvisioned.ContainsKey([string]$pkg.PackageName)) { continue }
        $folder = [string]$pkg.InstallLocation
        if ([string]::IsNullOrWhiteSpace($folder) -or -not (Test-Path -LiteralPath $folder -PathType Container)) { continue }
        try { Add-AppxProvisionedPackage -Online -FolderPath $folder -SkipLicense -ErrorAction Stop | Out-Null; $restored++ }
        catch { Add-TaC9RestoreWarning "Provisioned Windows app restore warning for $($pkg.DisplayName): $($_.Exception.Message)" }
    }
    return $restored
}

function Restore-TaC9FileSnapshot {
    param([object]$File)
    if ($null -eq $File -or [string]::IsNullOrWhiteSpace([string]$File.Path)) { return }
    try {
        if ([bool]$File.Exists) {
            $parent = Split-Path -Parent ([string]$File.Path)
            if ($parent) { New-Item -ItemType Directory -Path $parent -Force | Out-Null }
            [IO.File]::WriteAllBytes([string]$File.Path, [Convert]::FromBase64String([string]$File.Base64))
        } elseif (Test-Path -LiteralPath ([string]$File.Path) -PathType Leaf) {
            Remove-Item -LiteralPath ([string]$File.Path) -Force
        }
    } catch { Add-TaC9RestoreWarning "TaC9 app-state restore warning: $($_.Exception.Message)" }
}

function Set-TaC9ManifestStatus {
    param([string]$Status,[hashtable]$Extra)
    $manifestPath = Join-Path $SnapshotPath 'manifest.json'
    $manifest = if (Test-Path -LiteralPath $manifestPath) { Read-TaC9SnapshotJson $manifestPath } else { [pscustomobject]@{} }
    $properties = [ordered]@{}
    foreach ($property in $manifest.PSObject.Properties) { $properties[$property.Name] = $property.Value }
    $properties['SchemaVersion'] = $script:TaC9SnapshotSchema
    $properties['Status'] = $Status
    foreach ($key in $Extra.Keys) { $properties[$key] = $Extra[$key] }
    Write-TaC9SnapshotJson $manifestPath ([pscustomobject]$properties)
}

function Remove-TaC9OldSnapshots {
    try {
        $root = Split-Path -Parent $SnapshotPath
        $current = [IO.Path]::GetFullPath($SnapshotPath).TrimEnd('\')
        $folders = @(Get-ChildItem -LiteralPath $root -Directory -ErrorAction SilentlyContinue | Where-Object { $_.Name -like 'PersonalSettings_*' } | Sort-Object LastWriteTimeUtc -Descending)
        foreach ($folder in @($folders | Select-Object -Skip 5)) {
            if ([IO.Path]::GetFullPath($folder.FullName).TrimEnd('\') -ieq $current) { continue }
            Remove-Item -LiteralPath $folder.FullName -Recurse -Force -ErrorAction SilentlyContinue
        }
    } catch {}
}

function Invoke-TaC9Backup {
    New-Item -ItemType Directory -Path $SnapshotPath -Force | Out-Null
    Set-TaC9ManifestStatus 'Capturing' @{
        CreatedAtUtc=[DateTime]::UtcNow.ToString('o')
        ComputerName=$env:COMPUTERNAME
        UserName=[Security.Principal.WindowsIdentity]::GetCurrent().Name
        BackupKind='TaC9 Personal Settings'
    }
    $before = Get-TaC9SystemSnapshot 'Before'
    if (-not (Test-TaC9SnapshotValid $before)) { throw 'The Personal Settings snapshot did not pass validation. No settings were changed.' }
    $beforePath = Join-Path $SnapshotPath 'before.json'
    Write-TaC9SnapshotJson $beforePath $before
    $beforeReadBack = Read-TaC9SnapshotJson $beforePath
    if (-not (Test-TaC9SnapshotValid $beforeReadBack)) { throw 'The saved Personal Settings snapshot failed read-back validation. No settings were changed.' }
    $beforeHash = Get-TaC9SnapshotFileHash $beforePath
    Set-TaC9ManifestStatus 'Ready' @{
        BeforeCapturedAtUtc=$before.CapturedAtUtc
        BeforeSha256=$beforeHash
        RegistryValueCount=@($before.Registry.Values).Count
        ServiceCount=@($before.Services).Count
        ScheduledTaskCount=@($before.ScheduledTasks).Count
        ReversibleScope='Registry, services, tasks, startup approvals, power, boot, network bindings, hibernation, explicitly disabled input devices, optional features, Defender preference, and TaC9 state'
        NonReversibleScope='Deleted cache/temp files and DISM/SFC repairs are not recreated; Recycle Bin and prefetch cleanup are not reversible; removed Windows apps are re-registered only when their payload remains available'
    }
    Remove-TaC9OldSnapshots
    Write-TaC9SnapshotProgress 'BACKUP_OK' 6 8 'Validated Personal Settings backup saved. No optimization has been applied yet.'
    return [pscustomobject]@{ Success=$true; SnapshotPath=$SnapshotPath; Status='Ready' }
}

function Invoke-TaC9Finalize {
    $before = Assert-TaC9BeforeSnapshotIntegrity
    if (-not (Test-TaC9SnapshotValid $before)) { throw 'The original Personal Settings snapshot is invalid.' }
    $after = Get-TaC9SystemSnapshot 'After' $before.Power
    $afterPath = Join-Path $SnapshotPath 'after.json'
    Write-TaC9SnapshotJson $afterPath $after
    $status = if ($ApplyWarningCount -gt 0) { 'AppliedWithWarnings' } else { 'Applied' }
    Set-TaC9ManifestStatus $status @{ ApplyCompletedAtUtc=[DateTime]::UtcNow.ToString('o'); AfterCapturedAtUtc=$after.CapturedAtUtc; AfterSha256=(Get-TaC9SnapshotFileHash $afterPath); ApplyWarningCount=$ApplyWarningCount }
    Write-TaC9SnapshotProgress 'BACKUP_FINAL' 7 8 'Rollback snapshot finalized and ready for the Restore Previous Settings button.'
    return [pscustomobject]@{ Success=$true; SnapshotPath=$SnapshotPath; Status=$status; ApplyWarningCount=$ApplyWarningCount }
}

function Invoke-TaC9Restore {
    $before = Assert-TaC9BeforeSnapshotIntegrity
    if (-not (Test-TaC9SnapshotValid $before)) { throw 'The saved Personal Settings snapshot is invalid. Restore was stopped.' }
    $afterPath = Join-Path $SnapshotPath 'after.json'
    $after = $null
    if (Test-Path -LiteralPath $afterPath -PathType Leaf) {
        try {
            $manifest = Read-TaC9SnapshotJson (Join-Path $SnapshotPath 'manifest.json')
            $expectedAfter = ([string]$manifest.AfterSha256).Trim().ToUpperInvariant()
            if ($expectedAfter -match '^[A-F0-9]{64}$' -and (Get-TaC9SnapshotFileHash $afterPath) -cne $expectedAfter) {
                throw 'The after-snapshot hash does not match.'
            }
            $after = Read-TaC9SnapshotJson $afterPath
        } catch { Add-TaC9RestoreWarning "The saved after-snapshot was unavailable, so TaC9 captured current state for comparison: $($_.Exception.Message)" }
    }
    if ($null -eq $after) { $after = Get-TaC9SystemSnapshot 'RestoreCurrent' $before.Power }

    Write-TaC9SnapshotProgress 'RESTORE' 1 8 'Restoring service startup configuration...'
    $serviceConfig = Restore-TaC9ServiceConfiguration $before $after
    Write-TaC9SnapshotProgress 'RESTORE' 2 8 'Restoring registry values, startup approvals, and Explorer settings...'
    $registry = Restore-TaC9RegistrySnapshot $before $after
    Write-TaC9SnapshotProgress 'RESTORE' 3 8 'Restoring scheduled-task enabled states...'
    $tasks = Restore-TaC9ScheduledTasks $before $after
    Write-TaC9SnapshotProgress 'RESTORE' 4 8 'Restoring the original power plan and hibernation state...'
    $power = Restore-TaC9PowerState $before $after
    Write-TaC9SnapshotProgress 'RESTORE' 5 8 'Restoring BCD and IPv6 adapter-binding state...'
    $bcd = Restore-TaC9BcdState $before $after
    $network = Restore-TaC9NetworkBindings $before $after
    Write-TaC9SnapshotProgress 'RESTORE' 6 8 'Restoring optional features and available Windows app registrations...'
    $features = Restore-TaC9OptionalFeatures $before $after
    $defender = Restore-TaC9DefenderPreference $before $after
    $appx = Restore-TaC9RemovedAppxPackages $before $after
    Write-TaC9SnapshotProgress 'RESTORE' 7 8 'Restoring TaC9 state, input-device disabled state, and original service running states...'
    Restore-TaC9FileSnapshot $before.AdvancedState
    $pnp = Restore-TaC9PnpSafetyState $before $after
    $serviceState = Restore-TaC9ServiceRunningStates $before $after

    $warningCount = $script:TaC9RestoreWarnings.Count
    $status = if ($warningCount -gt 0) { 'RestoredWithWarnings' } else { 'Restored' }
    $result = [pscustomobject]@{
        Success=$true
        Status=$status
        RestoredAtUtc=[DateTime]::UtcNow.ToString('o')
        WarningCount=$warningCount
        Warnings=$script:TaC9RestoreWarnings.ToArray()
        Counts=[pscustomobject]@{
            Registry=$registry; ServiceConfiguration=$serviceConfig; ServiceRunningState=$serviceState
            ScheduledTasks=$tasks; Power=$power; Bcd=$bcd; NetworkBindings=$network; PnpSafety=$pnp
            OptionalFeatures=$features; Defender=$defender; Appx=$appx
        }
        RestartRequired=$true
        Note='Settings were restored. Deleted cache/temp files, Recycle Bin contents, prefetch cleanup, and DISM/SFC repairs are not recreated.'
    }
    Write-TaC9SnapshotJson (Join-Path $SnapshotPath 'restore-result.json') $result
    Set-TaC9ManifestStatus $status @{ RestoredAtUtc=$result.RestoredAtUtc; RestoreWarningCount=$warningCount }
    $doneMessage = if ($warningCount -gt 0) { "Previous settings restored with $warningCount warning(s). Open Logs and restart the PC." } else { 'Previous settings restored successfully. Restart the PC to finish applying the rollback.' }
    Write-TaC9SnapshotProgress 'DONE' 8 8 $doneMessage
    return $result
}

$SnapshotPath = Assert-TaC9SnapshotPath
Assert-TaC9SnapshotAdministrator

switch ($Mode) {
    'Backup' { Invoke-TaC9Backup }
    'Finalize' { Invoke-TaC9Finalize }
    'Restore' { Invoke-TaC9Restore }
    'Inspect' {
        $manifest = Read-TaC9SnapshotJson (Join-Path $SnapshotPath 'manifest.json')
        [pscustomobject]@{ Success=$true; SnapshotPath=$SnapshotPath; Manifest=$manifest }
    }
}
