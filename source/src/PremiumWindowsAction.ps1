# This adapter is injected before the private engine's unused WinForms loop.
# Premium commands complete here and exit, so no former TaC9 interface exists
# in the user-facing execution path.
function Get-TaC9PremiumPersonalPreferences {
    $root = if ([string]::IsNullOrWhiteSpace($env:ProgramData)) { Join-Path $env:LOCALAPPDATA 'TaC9\PersonalSettings' } else { Join-Path $env:ProgramData 'TaC9\PersonalSettings' }
    $path = Join-Path $root 'premium-preferences.json'
    $preferences = [ordered]@{ windowsSearch='Disable'; priority='42'; adobe=$false; valorant=$null; securityEdition=(Test-TaC9SecurityEdition) }
    try { $preferences.priority = [string](Get-TaC9PersonalWin32PriorityTarget) } catch {}
    try {
        $service = Get-CimInstance -ClassName Win32_Service -Filter "Name='WSearch'" -ErrorAction Stop
        if ($service -and [string]$service.StartMode -ne 'Disabled') { $preferences.windowsSearch = 'Enable' }
    } catch {}
    try {
        $runnerRoots = @($LogsDir, (Join-Path $env:LOCALAPPDATA 'TaC9\ProtectedRuntime'), (Join-Path $env:ProgramData 'TaC9\WindowsRuntime')) |
            Where-Object { $_ -and (Test-Path -LiteralPath $_ -PathType Container) } | Select-Object -Unique
        $latestRunner = $runnerRoots | ForEach-Object {
            Get-ChildItem -LiteralPath $_ -Filter 'TaC9_PERSONAL_SETTINGS_PROFILE_*.ps1' -File -Recurse -ErrorAction SilentlyContinue
        } | Sort-Object LastWriteTimeUtc -Descending | Select-Object -First 1
        if ($latestRunner) {
            $runnerText = [IO.File]::ReadAllText($latestRunner.FullName)
            if ($runnerText -match "TAC9_ADOBE_COMPATIBILITY_MODE\s*=\s*'([01])'") { $preferences.adobe = ($Matches[1] -eq '1') }
        }
    } catch {}
    try {
        if (Test-Path -LiteralPath $path -PathType Leaf) {
            $saved = [IO.File]::ReadAllText($path) | ConvertFrom-Json -ErrorAction Stop
            if ([string]$saved.windowsSearch -in @('Enable','Disable')) { $preferences.windowsSearch = [string]$saved.windowsSearch }
            if ([string]$saved.priority -in @('38','42')) { $preferences.priority = [string]$saved.priority }
            $preferences.adobe = [bool]$saved.adobe
            if ($saved.PSObject.Properties.Name -contains 'valorant' -and $saved.valorant -is [bool]) { $preferences.valorant = $saved.valorant }
        }
    } catch {}
    if ($preferences.securityEdition -and $null -eq $preferences.valorant) { $preferences.valorant = $true }
    return [pscustomobject]$preferences
}

function Save-TaC9PremiumPersonalPreferences {
    param([string]$WindowsSearch, [string]$Priority, [bool]$Adobe, [bool]$Valorant)
    $root = if ([string]::IsNullOrWhiteSpace($env:ProgramData)) { Join-Path $env:LOCALAPPDATA 'TaC9\PersonalSettings' } else { Join-Path $env:ProgramData 'TaC9\PersonalSettings' }
    New-Item -ItemType Directory -Path $root -Force | Out-Null
    $path = Join-Path $root 'premium-preferences.json'
    $temporary = $path + '.tmp'
    [pscustomobject]@{ schema=3; windowsSearch=$WindowsSearch; priority=$Priority; adobe=$Adobe; valorant=$Valorant; savedAt=(Get-Date).ToString('o') } |
        ConvertTo-Json -Depth 4 | Set-Content -LiteralPath $temporary -Encoding UTF8 -Force
    Move-Item -LiteralPath $temporary -Destination $path -Force
}

function Get-TaC9PremiumReviewedPersonalPreferences {
    $root = if ([string]::IsNullOrWhiteSpace($env:ProgramData)) { Join-Path $env:LOCALAPPDATA 'TaC9\ReviewedPersonalSettings' } else { Join-Path $env:ProgramData 'TaC9\ReviewedPersonalSettings' }
    $preferences = [ordered]@{ windowsSearch=$null; windowsSearchState='Unavailable'; valorant=$null; xboxCompatible=$false; securityEdition=(Test-TaC9SecurityEdition) }
    try {
        $start = Get-ItemPropertyValue -LiteralPath 'HKLM:\SYSTEM\CurrentControlSet\Services\WSearch' -Name Start -ErrorAction Stop
        if ($start -eq 4) { $preferences.windowsSearch='Disable' }
        elseif ($start -in @(2,3)) { $preferences.windowsSearch='Enable' }
        $service=Get-Service -Name WSearch -ErrorAction Stop
        $startup=switch ($start) {
            2 {
                try { if (Get-TaC9RpsSearchDelayedStart) { 'Automatic (Delayed Start)' } else { 'Automatic' } }
                catch {
                    $cause=$_.Exception.GetBaseException()
                    if ($cause -is [ComponentModel.Win32Exception] -and $cause.NativeErrorCode -in @(50,124)) { 'Automatic' }
                    else { 'Automatic (delay unknown)' }
                }
            }
            3 { 'Manual' }
            4 { 'Disabled' }
        }
        if ($startup) { $preferences.windowsSearchState=('{0} · {1}' -f $service.Status,$startup) }
    } catch {}
    try {
        $path = Join-Path $root 'premium-preferences.json'
        if (Test-Path -LiteralPath $path -PathType Leaf) {
            $saved = [IO.File]::ReadAllText($path) | ConvertFrom-Json -ErrorAction Stop
            if ($saved.PSObject.Properties.Name -contains 'windowsSearch' -and [string]$saved.windowsSearch -in @('Enable','Disable')) { $preferences.windowsSearch=[string]$saved.windowsSearch }
            if ($saved.PSObject.Properties.Name -contains 'valorant' -and $saved.valorant -is [bool]) { $preferences.valorant = $saved.valorant }
            if ($saved.PSObject.Properties.Name -contains 'xboxCompatible' -and $saved.xboxCompatible -is [bool]) { $preferences.xboxCompatible = $saved.xboxCompatible }
        }
    } catch {}
    if ($preferences.securityEdition -and $null -eq $preferences.valorant) { $preferences.valorant = $true }
    return [pscustomobject]$preferences
}

function Save-TaC9PremiumReviewedPersonalPreferences {
    param([bool]$Valorant,[ValidateSet('Enable','Disable')][string]$WindowsSearch='Enable',[bool]$XboxCompatible=$false)
    $root = if ([string]::IsNullOrWhiteSpace($env:ProgramData)) { Join-Path $env:LOCALAPPDATA 'TaC9\ReviewedPersonalSettings' } else { Join-Path $env:ProgramData 'TaC9\ReviewedPersonalSettings' }
    New-Item -ItemType Directory -Path $root -Force | Out-Null
    $path = Join-Path $root 'premium-preferences.json'
    $temporary = $path + '.tmp'
    [pscustomobject]@{ schema=2; profile='ReviewedPersonalSettingsV2'; windowsSearch=$WindowsSearch; valorant=$Valorant; xboxCompatible=$XboxCompatible; savedAt=(Get-Date).ToString('o') } |
        ConvertTo-Json -Depth 4 | Set-Content -LiteralPath $temporary -Encoding UTF8 -Force
    Move-Item -LiteralPath $temporary -Destination $path -Force
}

function Get-TaC9PremiumWindowsCatalogCachePath {
    $root = Join-Path $env:ProgramData 'TaC9\Cache'
    New-Item -ItemType Directory -Path $root -Force | Out-Null
    return (Join-Path $root 'windows-catalog-standalone-cleanup-v2.json')
}

function Read-TaC9PremiumWindowsCatalogCache {
    try {
        $path = Get-TaC9PremiumWindowsCatalogCachePath
        if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { return $null }
        if (((Get-Date) - (Get-Item -LiteralPath $path).LastWriteTime).TotalMinutes -gt 5) { return $null }
        return @((Get-Content -LiteralPath $path -Raw -Encoding UTF8 | ConvertFrom-Json -ErrorAction Stop))
    } catch { return $null }
}

function Save-TaC9PremiumWindowsCatalogCache {
    param([object[]]$Rows)
    try {
        $path = Get-TaC9PremiumWindowsCatalogCachePath
        $temporary = $path + '.tmp'
        @($Rows) | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $temporary -Encoding UTF8 -Force
        Move-Item -LiteralPath $temporary -Destination $path -Force
    } catch {}
}

function Clear-TaC9PremiumWindowsCatalogCache {
    try { Remove-Item -LiteralPath (Get-TaC9PremiumWindowsCatalogCachePath) -Force -ErrorAction SilentlyContinue } catch {}
}

function Resolve-TaC9PremiumWindowsCard {
    param([object]$Order)
    $text=[string]$Order
    if ($text -notmatch '^[1-9][0-9]*$') { throw 'The requested Windows control is invalid.' }
    $number=0
    if (-not [int]::TryParse($text,[ref]$number)) { throw 'The requested Windows control is invalid.' }
    if ($number -eq 6) { throw 'The old Full System Cleanup card was replaced. Open Full System Cleanup in the Windows command center.' }
    $cards=@($script:Items | Where-Object { [int]$_.Order -eq $number })
    if ($cards.Count -ne 1) { throw 'The requested Windows control is not in the Suite.' }
    return $cards[0]
}

function Resolve-TaC9PremiumWindowsProbe {
    param([object]$Order,[object]$ProbeId)
    $card=Resolve-TaC9PremiumWindowsCard $Order
    if (Test-TaC9LiveActionCard ([int]$card.Order)) { throw 'This action does not expose individual settings.' }
    $id=[string]$ProbeId
    if ([string]::IsNullOrWhiteSpace($id) -or $id.Length -gt 256) { throw 'The requested setting is invalid.' }
    Initialize-TaC9LiveManifest
    $probes=@($script:TaC9LiveManifest | Where-Object { [int]$_.Card -eq [int]$card.Order -and [string]$_.Id -ceq $id })
    if ($probes.Count -ne 1 -or @($script:TaC9LiveManifest | Where-Object { [string]$_.Id -ieq $id }).Count -ne 1) { throw 'The requested setting does not belong uniquely to this Windows control.' }
    return $probes[0]
}

function Resolve-TaC9PremiumWindowsCardSelection {
    param([object[]]$Orders)
    $selected=@($Orders | ForEach-Object { Resolve-TaC9PremiumWindowsCard -Order $_ } | Sort-Object Order -Unique)
    if (-not $selected.Count) { throw 'No Windows controls were selected.' }
    if (@($selected | Where-Object { [int]$_.Order -in @(17,18,19) }).Count) {
        throw 'Open Windows Repair and review the selected repair separately.'
    }
    if ($selected.Count -gt 1 -and @($selected | Where-Object { [int]$_.Order -eq 38 }).Count) {
        throw 'Apply TaC-_-9 Power Plan (Original) on its own. It cannot run together with other Windows controls.'
    }
    [pscustomobject]@{orders=@($selected | ForEach-Object { [int]$_.Order });items=$selected}
}

function Assert-TaC9PremiumWindowsV2PowerPlan {
    $output=@(& powercfg.exe /getactivescheme 2>&1)
    if ($LASTEXITCODE -ne 0) { throw 'The active power plan could not be checked. This individual V2 operation cannot continue.' }
    $ids=@([regex]::Matches(($output -join "`n"),'[0-9a-fA-F]{8}(?:-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}'))
    if ($ids.Count -ne 1 -or $ids[0].Value -ine 'ff7a1d3e-da0a-4d65-8c24-e3cd43a9ab68') {
        throw 'Activate TaC-_-9 Power Plan V2 before applying or restoring its individual settings. Use Apply whole card to activate V2.'
    }
}

function Set-TaC9PremiumWindowsV2PowerSetting {
    param([ValidateSet('Apply','Restore')][string]$Mode,[object]$Probe,[object]$Entry)
    if ([int]$Probe.Card -ne 7 -or [string]$Probe.Type -ne 'PowerSetting') { throw 'This writer only accepts trusted V2 power settings.' }
    Assert-TaC9PremiumWindowsV2PowerPlan
    $guid='ff7a1d3e-da0a-4d65-8c24-e3cd43a9ab68'
    $ac=if ($Mode -eq 'Apply') { $Probe.AcTarget } else { $Entry.Ac }
    $dc=if ($Mode -eq 'Apply') { $Probe.DcTarget } else { $Entry.Dc }
    foreach ($value in @([pscustomobject]@{argument='/setacvalueindex';value=$ac},[pscustomobject]@{argument='/setdcvalueindex';value=$dc})) {
        if ($null -eq $value.value) { continue }
        # Pin writes to V2 even if another process changes the active plan after the guard.
        $output=@(& powercfg.exe $value.argument $guid ([string]$Probe.SubGroup) ([string]$Probe.Setting) ([int64]$value.value) 2>&1)
        if ($LASTEXITCODE -ne 0) { throw ('Windows did not accept this V2 power value. '+($output -join ' ')) }
    }
    Assert-TaC9PremiumWindowsV2PowerPlan
    $output=@(& powercfg.exe /setactive $guid 2>&1)
    if ($LASTEXITCODE -ne 0) { throw ('Windows could not refresh the active V2 power plan. '+($output -join ' ')) }
}

function Get-TaC9PremiumWindowsBaselineEntry {
    param([object]$Probe,[object]$Baseline)
    if (-not $Baseline -or [string]$Baseline.BaselineKind -eq 'Unavailable' -or -not $Baseline.CapturedAt) { return $null }
    if ($Baseline.ComputerName -and [string]$Baseline.ComputerName -ine $env:COMPUTERNAME) { return $null }
    $entries=@($Baseline.Entries | Where-Object { [string]$_.Id -ieq [string]$Probe.Id })
    if ($entries.Count -ne 1 -or [string]$entries[0].Id -cne [string]$Probe.Id -or [string]$entries[0].Type -cne [string]$Probe.Type -or $entries[0].Exists -isnot [bool]) { return $null }
    $entry=$entries[0]
    switch ([string]$Probe.Type) {
        {$_ -in @('Registry','RegistryAbsent','RegistryToken')} {
            if ($entry.Exists -and [string]$entry.Kind -notin @('DWord','QWord','String','ExpandString','Binary','MultiString')) { return $null }
        }
        'Service' {
            if (-not $entry.Exists -or [string]$entry.StartMode -notin @('Auto','Automatic','Manual','Disabled') -or [string]$entry.State -notin @('Running','Stopped')) { return $null }
            if ((Get-TaC9BaseServiceName ([string]$entry.ActualName)) -ine (Get-TaC9BaseServiceName ([string]$Probe.ServiceName))) { return $null }
        }
        'Bcd' { if ($entry.Exists -and [string]$entry.Value -notmatch '^[A-Za-z0-9_.+-]+$') { return $null } }
        'MpPreference' { if (-not $entry.Exists) { return $null } }
        'PowerSetting' {
            if (-not $entry.Exists -or ($null -eq $entry.Ac -and $null -eq $entry.Dc)) { return $null }
            foreach ($value in @($entry.Ac,$entry.Dc)) { if ($null -ne $value -and ([double]$value -lt 0 -or [double]$value -gt [uint32]::MaxValue -or [double]$value -ne [Math]::Truncate([double]$value))) { return $null } }
        }
        'ActivePowerPlan' { $guid=[guid]::Empty; if (-not $entry.Exists -or -not [guid]::TryParse([string]$entry.Value,[ref]$guid)) { return $null } }
        'MachineEnvironment' { }
        'OptionalFeature' { if (-not $entry.Exists -or [string]$entry.Value -notin @('Enabled','Disabled','DisabledWithPayloadRemoved')) { return $null } }
        'InputDevicePower' {
            if (-not $entry.Exists -or -not @($entry.Value).Count) { return $null }
            foreach ($value in @($entry.Value)) {
                if ([string]$value.Path -notmatch '^HKLM:\\SYSTEM\\CurrentControlSet\\Enum\\(?:USB|HID)\\[^\\.]+\\[^\\.]+\\Device Parameters$' -or [string]$value.ValueName -notin @('SelectiveSuspendEnabled','EnhancedPowerManagementEnabled') -or $value.Exists -isnot [bool]) { return $null }
                if ($value.Exists -and [string]$value.Kind -notin @('DWord','QWord','String','ExpandString','Binary','MultiString')) { return $null }
            }
        }
        'TelemetryTasks' {
            $allowed=@(Get-TaC9TelemetryTaskPaths)
            if (-not $entry.Exists -or -not @($entry.Value).Count) { return $null }
            foreach ($value in @($entry.Value)) { if (($allowed -notcontains ([string]$value.Path+[string]$value.Name)) -or [string]$value.State -notin @('Disabled','Ready','Running','Queued')) { return $null } }
        }
        'IPv6Bindings' {
            if (-not $entry.Exists -or -not @($entry.Value).Count) { return $null }
            foreach ($value in @($entry.Value)) { if ([string]::IsNullOrWhiteSpace([string]$value.Name) -or [string]$value.ComponentID -ine 'ms_tcpip6' -or $value.Enabled -isnot [bool]) { return $null } }
        }
        default { return $null }
    }
    return $entry
}

function Test-TaC9PremiumWindowsTypedValue {
    param([object]$Actual,[object]$Expected,[string]$Kind='')
    if ($Kind -in @('Binary','MultiString')) {
        $left=@($Actual);$right=@($Expected)
        if ($left.Count -ne $right.Count) { return $false }
        for ($index=0;$index -lt $left.Count;$index++) {
            if ($Kind -eq 'Binary') { if ([byte]$left[$index] -ne [byte]$right[$index]) { return $false } }
            elseif ([string]$left[$index] -cne [string]$right[$index]) { return $false }
        }
        return $true
    }
    return (Test-TaC9LiveValueEqual $Actual $Expected $Kind)
}

function Test-TaC9PremiumWindowsBaselineMatches {
    param([object]$Probe,[object]$Expected,[object]$Actual)
    if (-not $Expected -or -not $Actual -or $Actual.Exists -isnot [bool] -or [bool]$Expected.Exists -ne [bool]$Actual.Exists) { return $false }
    if (-not $Expected.Exists) { return $true }
    switch ([string]$Probe.Type) {
        {$_ -in @('Registry','RegistryAbsent','RegistryToken')} {
            return ([string]$Expected.Kind -ieq [string]$Actual.Kind -and (Test-TaC9PremiumWindowsTypedValue $Actual.Value $Expected.Value ([string]$Expected.Kind)))
        }
        'Service' { return ([string]$Actual.ActualName -ieq [string]$Expected.ActualName -and [string]$Actual.StartMode -ieq [string]$Expected.StartMode -and [string]$Actual.State -ieq [string]$Expected.State) }
        'PowerSetting' {
            return (($null -eq $Expected.Ac -or ($null -ne $Actual.Ac -and [int64]$Actual.Ac -eq [int64]$Expected.Ac)) -and ($null -eq $Expected.Dc -or ($null -ne $Actual.Dc -and [int64]$Actual.Dc -eq [int64]$Expected.Dc)))
        }
        'InputDevicePower' {
            foreach ($value in @($Expected.Value)) {
                $found=@($Actual.Value | Where-Object { [string]$_.Path -ieq [string]$value.Path -and [string]$_.ValueName -ieq [string]$value.ValueName })
                if ($found.Count -ne 1 -or [bool]$found[0].Exists -ne [bool]$value.Exists) { return $false }
                if ($value.Exists -and ([string]$found[0].Kind -ine [string]$value.Kind -or -not (Test-TaC9PremiumWindowsTypedValue $found[0].Value $value.Value ([string]$value.Kind)))) { return $false }
            }
            return $true
        }
        'TelemetryTasks' {
            foreach ($value in @($Expected.Value)) {
                $found=@($Actual.Value | Where-Object { [string]$_.Path -ieq [string]$value.Path -and [string]$_.Name -ieq [string]$value.Name })
                if ($found.Count -ne 1 -or ([string]$found[0].State -eq 'Disabled') -ne ([string]$value.State -eq 'Disabled')) { return $false }
            }
            return $true
        }
        'IPv6Bindings' {
            foreach ($value in @($Expected.Value)) {
                $found=@($Actual.Value | Where-Object { [string]$_.Name -ieq [string]$value.Name -and [string]$_.ComponentID -ieq 'ms_tcpip6' })
                if ($found.Count -ne 1 -or [bool]$found[0].Enabled -ne [bool]$value.Enabled) { return $false }
            }
            return $true
        }
        default { return (Test-TaC9LiveValueEqual $Actual.Value $Expected.Value) }
    }
}

function Get-TaC9PremiumWindowsProbeCapabilities {
    param([object]$Probe,[object]$Snapshot,[object]$Baseline)
    $entry=$null
    try { $entry=Get-TaC9PremiumWindowsBaselineEntry $Probe $Baseline } catch { }
    $available=($Snapshot -and [string]$Snapshot.State -in @('Applied','NotApplied','Mixed'))
    [pscustomobject]@{
        canApply=[bool]($available -and [bool]$Probe.CanApply -and [bool]$Snapshot.CanApply -and (-not [bool]$Probe.Reversible -or $null -ne $entry))
        canRestore=[bool]($available -and [bool]$Probe.Reversible -and [bool]$Snapshot.Reversible -and $null -ne $entry)
        entry=$entry
        reason=if (-not $available) { 'The current Windows value is unavailable.' } elseif ([bool]$Probe.Reversible -and $null -eq $entry) { 'No usable first-seen backup is available for this setting.' } else { '' }
    }
}

function Get-TaC9PremiumWindowsCardSettings {
    param([object]$Order)
    $card=Resolve-TaC9PremiumWindowsCard $Order
    Clear-TaC9LiveStateCache
    Initialize-TaC9LiveManifest
    $baseline=Initialize-TaC9LiveBaseline
    $live=Get-TaC9LiveCardState -CardOrder ([int]$card.Order) -NoCache
    $rows=@(foreach ($row in @($live.Probes)) {
        $probe=$row.Probe;$snapshot=$row.Snapshot
        $capabilities=Get-TaC9PremiumWindowsProbeCapabilities $probe $snapshot $baseline
        $registryValues = switch ([string]$probe.Type) {
            'Registry' { "{0}\{1} ({2})`nTaC9 target: {3}" -f $probe.Path,$probe.ValueName,$probe.ValueKind,($probe.Target -join ', ') }
            'RegistryAbsent' { "{0}\{1}`nTaC9 target: Remove this value" -f $probe.Path,$probe.ValueName }
            'RegistryToken' { "{0}\{1} ({2})`nTaC9 target: Include {3} in the existing token list" -f $probe.Path,$probe.ValueName,$probe.ValueKind,$probe.Target }
        }
        [pscustomobject]@{
            id=[string]$probe.Id;name=[string]$probe.Name;current=[string]$snapshot.Current;target=[string]$snapshot.Target
            state=[string]$snapshot.State;detail=[string]$snapshot.Detail;note=(@([string]$probe.Note,[string]$capabilities.reason) | Where-Object { $_ }) -join ' '
            registryValues=[string]$registryValues
            canApply=[bool]$capabilities.canApply;canRestore=[bool]$capabilities.canRestore;reversible=[bool]$probe.Reversible
        }
    })
    [pscustomobject]@{
        order=[int]$card.Order;name=[string]$card.Name;state=[string]$live.State;summary=[string]$live.Summary
        baseline=[pscustomobject]@{kind=[string]$baseline.BaselineKind;capturedAt=[string]$baseline.CapturedAt;warning=[string]$baseline.Warning}
        rows=$rows;canApplyCard=$true;canRestoreCard=[bool]@($rows | Where-Object canRestore).Count
    }
}

function Get-TaC9PremiumWindowsRestoreSnapshot {
    param([object]$Probe)
    if ([string]$Probe.Type -notin @('Registry','RegistryAbsent','RegistryToken')) { return (Get-TaC9LiveProbeBaselineRaw -Probe $Probe) }
    # The legacy reader collapses access failures into an absent value. A
    # restore must distinguish an unreadable key from a confirmed absence.
    $key=$null
    try {
        if (-not (Test-Path -LiteralPath ([string]$Probe.Path) -ErrorAction Stop)) {
            return [pscustomobject]@{Id=$Probe.Id;Type=$Probe.Type;Exists=$false;Value=$null;Kind=''}
        }
        $key=Get-Item -LiteralPath ([string]$Probe.Path) -ErrorAction Stop
        $exists=@($key.GetValueNames()) -contains [string]$Probe.ValueName
        [pscustomobject]@{
            Id=$Probe.Id;Type=$Probe.Type;Exists=[bool]$exists
            Value=if ($exists) { $key.GetValue([string]$Probe.ValueName,$null,[Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames) } else { $null }
            Kind=if ($exists) { $key.GetValueKind([string]$Probe.ValueName).ToString() } else { '' }
        }
    } finally { if ($key -is [IDisposable]) { $key.Dispose() } }
}

function Invoke-TaC9PremiumWindowsProbeChange {
    param([ValidateSet('Apply','Restore')][string]$Mode,[object]$Probe)
    Clear-TaC9LiveStateCache
    $baseline=Initialize-TaC9LiveBaseline
    $snapshot=Get-TaC9LiveProbeSnapshot -Probe $probe -NoCache
    $capabilities=Get-TaC9PremiumWindowsProbeCapabilities $probe $snapshot $baseline
    $success=$false;$message=''
    try {
        if ([int]$probe.Card -eq 7) { Assert-TaC9PremiumWindowsV2PowerPlan }
        if ($Mode -eq 'Apply') {
            if (-not $capabilities.canApply) { throw 'This setting cannot be applied individually right now. Check its live state and first-seen backup.' }
            if ([int]$probe.Card -eq 7 -and [string]$probe.Type -eq 'PowerSetting') {
                Set-TaC9PremiumWindowsV2PowerSetting -Mode Apply -Probe $probe
                Clear-TaC9LiveStateCache
                $verified=Get-TaC9LiveProbeSnapshot -Probe $probe -NoCache
                Assert-TaC9PremiumWindowsV2PowerPlan
                if ([string]$verified.State -ne 'Applied') { throw 'Windows did not confirm that this V2 power setting applied.' }
                Write-TaC9LiveAudit ('Applied individual V2 setting: '+[string]$probe.Id)
                $result=[pscustomobject]@{Success=$true}
            } else { $result=Invoke-TaC9LiveProbeApply -Probe $probe }
            if (-not $result -or -not [bool]$result.Success) { throw $(if ($result.Message) { [string]$result.Message } else { 'Windows did not confirm that this setting applied.' }) }
            $success=$true;$message='Setting applied and checked against the current Windows value.'
        } else {
            if (-not $capabilities.canRestore) { throw 'This setting has no usable first-seen value to restore, or its live state is unavailable.' }
            if ([int]$probe.Card -eq 7 -and [string]$probe.Type -eq 'PowerSetting') {
                Set-TaC9PremiumWindowsV2PowerSetting -Mode Restore -Probe $probe -Entry $capabilities.entry
                $result=[pscustomobject]@{Success=$true}
            } else { $result=Invoke-TaC9LiveProbeRestore -Probe $probe }
            if (-not $result -or -not [bool]$result.Success) { throw $(if ($result.Message) { [string]$result.Message } else { 'Windows did not complete this setting restore.' }) }
            Clear-TaC9LiveStateCache
            $actual=Get-TaC9PremiumWindowsRestoreSnapshot -Probe $probe
            if ([int]$probe.Card -eq 7 -and [string]$probe.Type -eq 'PowerSetting') { Assert-TaC9PremiumWindowsV2PowerPlan }
            if (-not (Test-TaC9PremiumWindowsBaselineMatches $probe $capabilities.entry $actual)) { throw 'The restore ran, but the current Windows value does not match its first-seen backup. Review this setting before continuing.' }
            if ([int]$probe.Card -eq 7 -and [string]$probe.Type -eq 'PowerSetting') { Write-TaC9LiveAudit ('Restored individual V2 setting: '+[string]$probe.Id) }
            $success=$true;$message='First-seen value restored and checked against the current Windows value.'
        }
    } catch { $message=$_.Exception.Message }
    [pscustomobject]@{success=$success;message=$message}
}

function Invoke-TaC9PremiumWindowsSetting {
    param([ValidateSet('Apply','Restore')][string]$Mode,[object]$Order,[object]$ProbeId)
    $probe=Resolve-TaC9PremiumWindowsProbe -Order $Order -ProbeId $ProbeId
    $outcome=Invoke-TaC9PremiumWindowsProbeChange -Mode $Mode -Probe $probe
    Clear-TaC9LiveStateCache
    Clear-TaC9PremiumWindowsCatalogCache
    $card=Get-TaC9PremiumWindowsCardSettings -Order $Order
    [pscustomobject]@{success=[bool]$outcome.success;message=[string]$outcome.message;card=$card}
}

function Invoke-TaC9PremiumWindowsCardRestore {
    param([object]$Order)
    $trustedCard=Resolve-TaC9PremiumWindowsCard -Order $Order
    if ([int]$trustedCard.Order -eq 7) { Assert-TaC9PremiumWindowsV2PowerPlan }
    $card=Get-TaC9PremiumWindowsCardSettings -Order $Order
    $eligible=@($card.rows | Where-Object canRestore)
    if ([int]$trustedCard.Order -eq 7) {
        # Restore V2 values before restoring the original active-plan selection.
        $eligible=@($eligible | Sort-Object @{Expression={if ([string](Resolve-TaC9PremiumWindowsProbe -Order $Order -ProbeId $_.id).Type -eq 'ActivePowerPlan') { 1 } else { 0 }}})
    }
    if (-not $eligible.Count) { throw 'This control has no available settings with a usable first-seen backup.' }
    $results=New-Object 'Collections.Generic.List[object]'
    $index=0
    foreach ($row in $eligible) {
        $probe=Resolve-TaC9PremiumWindowsProbe -Order $Order -ProbeId $row.id
        $index++
        Write-TaC9PremiumChildProgress ([int](5+85*$index/[double]$eligible.Count)) 'Restoring first-seen settings' ([string]$probe.Name)
        $outcome=Invoke-TaC9PremiumWindowsProbeChange -Mode Restore -Probe $probe
        $results.Add([pscustomobject]@{id=[string]$probe.Id;name=[string]$probe.Name;success=[bool]$outcome.success;message=[string]$outcome.message})
    }
    Clear-TaC9LiveStateCache
    Clear-TaC9PremiumWindowsCatalogCache
    $updated=Get-TaC9PremiumWindowsCardSettings -Order $Order
    $updated | Add-Member -NotePropertyName restoreResults -NotePropertyValue @($results.ToArray())
    $failed=@($results | Where-Object { -not $_.success }).Count
    $ok=$results.Count-$failed
    $skipped=$card.rows.Count-$eligible.Count
    $message=if ($failed) { "$ok setting(s) restored and checked; $failed could not be confirmed. Review their current values." } else { "$ok first-seen setting(s) restored and checked against Windows." }
    if ($skipped) { $message+=" $skipped unavailable or non-reversible setting(s) were left unchanged." }
    [pscustomobject]@{success=($failed -eq 0);message=$message;card=$updated}
}

function Get-TaC9WindowsDiagnosticCommand {
    param([Parameter(Mandatory)][string]$Action)
    # The request picks a diagnostic only. No request text becomes an executable or an argument.
    switch ($Action) {
        'dism-check' { return [pscustomobject]@{title='Check component store flags';exe='dism.exe';arguments='/Online /Cleanup-Image /CheckHealth /English'} }
        'dism-scan'  { return [pscustomobject]@{title='Scan component store';exe='dism.exe';arguments='/Online /Cleanup-Image /ScanHealth /English'} }
        'sfc-verify' { return [pscustomobject]@{title='Verify protected system files';exe='sfc.exe';arguments='/verifyonly'} }
        default { throw 'Select a supported Windows diagnostic.' }
    }
}

function Get-TaC9WindowsDiagnosticReport {
    param([ValidateSet('dism-check','dism-scan','sfc-verify')][string]$Action,[int]$ExitCode,[string]$Text)
    # Classify only this invocation's output. A zero exit or a generic completion
    # message (including on non-English systems) is not a clean verdict.
    $output = ($Text.Replace([string][char]0,'') -replace '\s+',' ').Trim()
    $isSfc = $Action -eq 'sfc-verify'
    $tool = if ($isSfc) { 'SFC' } else { 'DISM' }
    $log = if ($isSfc) { '%WINDIR%\Logs\CBS\CBS.log' } else { '%WINDIR%\Logs\DISM\dism.log' }
    $errorMatch = [regex]::Match($output,'(?i)\berror\s*:\s*(0x[0-9a-f]+|\d+)\b')
    $restart = $ExitCode -eq 3010 -or $output -match 'system repair pending|restart (?:is )?required|requires (?:a )?reboot'
    $failed = $errorMatch.Success -or $output -match 'could not perform the requested operation|could not start the repair service|DISM failed|failed processing command'
    $verdict='unverified'
    $label='Diagnostic result unconfirmed'
    $message="Windows did not provide a recognized $tool result. Review $log."
    $found=$null
    if ($restart) {
        $label='Restart and check again'
        $message="Restart Windows to finish pending changes, then run this diagnostic again."
    } elseif ($failed) {
        $label="$tool could not complete the check"
        $code=if ($errorMatch.Success) { $errorMatch.Groups[1].Value } else { $ExitCode }
        $message="Windows reported error $code. Review $log."
    } elseif ($isSfc -and $output -match 'Windows Resource Protection found (?:integrity violations|corrupt files)') {
        $found=$true
        $verdict='remaining'
        $label='Protected file changes detected'
        $message="SFC found integrity violations. Review $log before deciding whether to repair these files."
    } elseif (!$isSfc -and $output -match 'component store (?:is (?:not repairable|non-repairable)|cannot be repaired|can not be repaired)') {
        $found=$true
        $verdict='remaining'
        $label='Component store cannot be repaired'
        $message='Windows marked this component store as non-repairable. Review recovery options before proceeding.'
    } elseif (!$isSfc -and $output -match 'component store is (?:repairable|corrupted)|(?<!No )component store corruption (?:was )?detected') {
        $found=$true
        $verdict='remaining'
        $label='Component store corruption detected'
        $message='Windows flagged the component store. Review your Windows image and recovery options before attempting repair.'
    } elseif ($ExitCode -ne 0) {
        $label="$tool did not finish successfully"
        $message="$tool returned exit code $ExitCode. Review $log."
    } elseif ($isSfc -and $output -match 'Windows Resource Protection did not find any integrity violations') {
        $found=$false
        $verdict='clean'
        $label='Protected files verified'
        $message='SFC found no integrity violations in protected Windows files.'
    } elseif (!$isSfc -and $output -match 'No component store corruption (?:was )?detected') {
        $verdict='clean'
        if ($Action -eq 'dism-check') {
            $label='No corruption flag recorded'
            $message='Windows has no existing corruption flag. Run Component scan for a full check.'
        } else {
            $found=$false
            $label='No component store corruption found'
            $message='DISM completed the scan and found no component store corruption.'
        }
    }
    $message+=' No repair was run.'
    $phase=[pscustomobject]@{
        phase=$tool;state=if ($verdict -eq 'unverified') { 'unknown' } else { $verdict }
        healthy=($verdict -eq 'clean');corruptionFound=$found;repaired=$false
        restartRequired=$restart;message=$message;exitCode=$ExitCode
    }
    [pscustomobject]@{
        diagnosticOnly=$true;action=$Action;completed=($verdict -ne 'unverified');healthy=$phase.healthy
        corruptionFound=$found;repairPerformed=$false;verdict=$verdict;verdictLabel=$label
        restartRequired=$restart;summary=$message;nativeExitCode=$ExitCode
        dism=if (!$isSfc) { $phase } else { $null }
        sfc=if ($isSfc) { $phase } else { $null }
    }
}

function Invoke-TaC9WindowsDiagnostic {
    param([Parameter(Mandatory)][string]$Action)
    $cmd=Get-TaC9WindowsDiagnosticCommand -Action $Action
    $system=[Environment]::SystemDirectory
    if ([Environment]::Is64BitOperatingSystem -and ![Environment]::Is64BitProcess) {
        $system=Join-Path ([Environment]::GetFolderPath('Windows')) 'Sysnative'
    }
    $exe=Join-Path $system $cmd.exe
    if (!(Test-Path -LiteralPath $exe -PathType Leaf)) { throw ($cmd.exe+' is unavailable on this version of Windows. No repair was run.') }
    $process=New-Object Diagnostics.Process
    $process.StartInfo.FileName=$exe
    $process.StartInfo.Arguments=$cmd.arguments
    $process.StartInfo.UseShellExecute=$false
    $process.StartInfo.CreateNoWindow=$true
    $process.StartInfo.RedirectStandardOutput=$true
    $process.StartInfo.RedirectStandardError=$true
    try {
        Write-TaC9PremiumChildProgress 4 $cmd.title 'Checking Windows without making repairs.'
        if (!$process.Start()) { throw 'The Windows diagnostic did not start.' }
        # Drain both pipes concurrently. Some SFC builds emit NUL-padded output.
        $errors=$process.StandardError.ReadToEndAsync()
        $buffer=New-Object char[] 4096
        $output=New-Object Text.StringBuilder
        $timer=[Diagnostics.Stopwatch]::StartNew()
        $lastUpdate=-1
        $progress=4
        do {
            $read=$process.StandardOutput.ReadAsync($buffer,0,$buffer.Length)
            while (!$read.Wait(3000)) {
                Write-TaC9PremiumChildProgress $progress $cmd.title ('Waiting for Windows. Elapsed '+$timer.Elapsed.ToString('hh\:mm\:ss'))
            }
            $count=$read.Result
            if (!$count) { break }
            $chunk=([string]::new($buffer,0,$count)).Replace([string][char]0,'')
            [void]$output.Append($chunk)
            $matchesFound=[regex]::Matches($chunk,'(?<!\d)(100|[0-9]{1,2})(?:[.,]\d+)?\s*%')
            if ($matchesFound.Count -and [int]$timer.Elapsed.TotalSeconds -gt $lastUpdate) {
                $lastUpdate=[int]$timer.Elapsed.TotalSeconds
                $nativePercent=[int]$matchesFound[$matchesFound.Count-1].Groups[1].Value
                $progress=[Math]::Max($progress,[Math]::Min(98,$nativePercent))
                Write-TaC9PremiumChildProgress $progress $cmd.title ('Windows reported '+$nativePercent+'%. Waiting for the final verdict.')
            }
        } while ($true)
        $process.WaitForExit()
        $report=Get-TaC9WindowsDiagnosticReport -Action $Action -ExitCode $process.ExitCode -Text ($output.ToString()+' '+$errors.Result)
        Write-TaC9PremiumChildProgress 100 $report.verdictLabel $report.summary
        return $report
    } finally { $process.Dispose() }
}

$script:TaC9PremiumSupportArea = 'Windows'
$premiumAction = Get-TaC9PremiumAction
if (-not [string]::IsNullOrWhiteSpace($premiumAction)) {
    $exitCode = 0
    try {
        $request = Read-TaC9PremiumRequest
        if ($premiumAction -in @('dism-check','dism-scan','sfc-verify')) {
            $diagnostic = Invoke-TaC9WindowsDiagnostic -Action $premiumAction
            $exitCode = if ($diagnostic.completed -and $diagnostic.healthy) { 0 } else { 13 }
            Write-TaC9PremiumResult ($exitCode -eq 0) $diagnostic.summary $diagnostic $exitCode
            exit $exitCode
        }
        if ($premiumAction -notlike 'query-*' -and $premiumAction -notin @('open-logs','launch-mw4')) { Clear-TaC9PremiumWindowsCatalogCache }
        Write-TaC9PremiumChildProgress 2 'Windows engine ready' 'Loading saved choices, live settings, and protected operation definitions.'

        switch ($premiumAction) {
            'query-nic-gaming' {
                Write-TaC9PremiumResult $true 'Network adapters loaded.' (Get-TaC9NicGamingCatalog) 0
            }
            'launch-mw4' {
                if ($request.platform -isnot [string] -or $request.platform -notin @('auto','steam','battlenet','xbox')) { throw 'Choose a supported game launcher.' }
                $outcome = Start-TaC9Mw4Launcher -Platform $request.platform
                Write-TaC9PremiumResult $true ([string]$outcome.message) $outcome 0
            }
            'query-nic-game-session' {
                if ($request.confirmProbe -isnot [bool] -or !$request.confirmProbe) { throw 'Start the connection test to record a session.' }
                $durationSeconds = 60
                if ($request.PSObject.Properties['durationSeconds']) {
                    if (($request.durationSeconds -isnot [int] -and $request.durationSeconds -isnot [long]) -or $request.durationSeconds -notin @(60,300)) {
                        throw 'Choose a one-minute or five-minute session.'
                    }
                    $durationSeconds = [int]$request.durationSeconds
                }
                Write-TaC9PremiumResult $true 'Gaming connection session recorded.' (Test-TaC9NicGameSession -DurationSeconds $durationSeconds) 0
            }
            'query-nic-connection' {
                Write-TaC9PremiumResult $true 'Connection settings loaded.' (Get-TaC9NicConnection) 0
            }
            'query-nic-path-test' {
                if ($request.confirmProbe -isnot [bool] -or !$request.confirmProbe) { throw 'Select Test connection to send the test packets.' }
                Write-TaC9PremiumResult $true 'Connection test finished.' (Test-TaC9NicConnection) 0
            }
            { $_ -in @('apply-nic-gaming','restore-nic-gaming') } {
                if ($request.id -isnot [string] -or $request.confirmRestart -isnot [bool] -or !$request.confirmRestart) {
                    throw 'Select an adapter and confirm that it can restart.'
                }
                if ($premiumAction -eq 'apply-nic-gaming') {
                    $scope=@{}
                    if ($request.PSObject.Properties['settingId']) {
                        if ($request.settingId -isnot [string] -or [string]::IsNullOrWhiteSpace($request.settingId)) { throw 'Choose a driver setting to test.' }
                        $scope.SettingId=$request.settingId
                    }
                    $outcome=Invoke-TaC9NicGaming -Id $request.id -Mode Apply -ConfirmRestart $true -IncludeInterruptModeration $request.includeInterruptModeration -IncludeEnergySavingOff $request.includeEnergySavingOff @scope
                } else {
                    $outcome=Invoke-TaC9NicGaming -Id $request.id -Mode Restore -ConfirmRestart $true
                }
                $exitCode=if ($outcome.success) { 0 } else { 12 }
                Write-TaC9PremiumResult ([bool]$outcome.success) ([string]$outcome.message) $outcome $exitCode
            }
            { $_ -in @('enable-nic-teredo','restore-nic-teredo') } {
                if ($request.confirmTeredo -isnot [bool] -or !$request.confirmTeredo) { throw 'Confirm the Teredo change first.' }
                $mode=if ($premiumAction -eq 'enable-nic-teredo') { 'Enable' } else { 'Restore' }
                $outcome=Set-TaC9GamingTeredo -Mode $mode
                Write-TaC9PremiumResult $true ([string]$outcome.message) $outcome 0
            }
            'query-preferences' {
                Write-TaC9PremiumResult $true 'Windows preferences loaded.' (Get-TaC9WindowsPreferences) 0
            }
            'set-preference' {
                if ($request.id -isnot [string] -or [string]::IsNullOrWhiteSpace($request.id) -or $request.choice -isnot [string] -or [string]::IsNullOrWhiteSpace($request.choice)) {
                    throw 'Choose a Windows preference and one of its available options.'
                }
                $outcome = Set-TaC9WindowsPreference -Id $request.id -Choice $request.choice
                $exitCode = if ($outcome.success -eq $true) { 0 } else { 12 }
                Write-TaC9PremiumResult ($exitCode -eq 0) ([string]$outcome.message) $outcome $exitCode
            }
            'query-startup-apps' {
                Write-TaC9PremiumResult $true 'Startup apps loaded.' (Get-TaC9StartupApps) 0
            }
            'query-scheduled-tasks' {
                Write-TaC9PremiumResult $true 'Scheduled tasks loaded.' (Get-TaC9ScheduledTasks) 0
            }
            { $_ -in @('set-startup-app','set-scheduled-task') } {
                if ($request.id -isnot [string] -or [string]::IsNullOrWhiteSpace($request.id) -or $request.enabled -isnot [bool]) {
                    throw 'Select an entry and choose Enable or Disable.'
                }
                if ($premiumAction -eq 'set-startup-app') {
                    $outcome = Set-TaC9StartupApp -Id $request.id -Enabled $request.enabled
                } else {
                    $outcome = Set-TaC9ScheduledTask -Id $request.id -Enabled $request.enabled
                }
                $exitCode = if ($outcome.success -eq $true) { 0 } else { 12 }
                Write-TaC9PremiumResult ($exitCode -eq 0) ([string]$outcome.message) $outcome $exitCode
            }
            'query-personal-tweaks' {
                $catalog = Get-TaC9RpsTweakCatalog
                Write-TaC9PremiumResult $true 'Personal Settings tweaks loaded.' $catalog 0
            }
            { $_ -in @('apply-personal-tweak','reset-personal-tweak','undo-personal-tweak') } {
                if ($request.id -isnot [string] -or [string]::IsNullOrWhiteSpace($request.id)) {
                    throw 'Choose a Personal Settings tweak first.'
                }
                $mode = switch ($premiumAction) {
                    'apply-personal-tweak' { 'Apply' }
                    'reset-personal-tweak' { 'Reset' }
                    'undo-personal-tweak' { 'Undo' }
                }
                Write-TaC9PremiumChildProgress 25 'Personal Settings tweak' 'Checking the selected setting and its recorded state.'
                $outcome = Invoke-TaC9RpsTweak -Id $request.id -Mode $mode
                $exitCode = if ($outcome.success -eq $true) { 0 } else { 12 }
                Write-TaC9PremiumResult ($exitCode -eq 0) ([string]$outcome.message) $outcome $exitCode
            }
            'query-valorant-check' {
                $report = Get-TaC9ValorantCheckReport
                Write-TaC9PremiumResult $true ([string]$report.summary) $report 0
            }
            { $_ -in @('valorant-repair','valorant-restore') } {
                $progress = {
                    param($percent,$stage,$detail,$state)
                    Write-TaC9PremiumChildProgress $percent $stage $detail $state
                }
                $outcome = if ($premiumAction -eq 'valorant-repair') {
                    Invoke-TaC9ValorantWindowsRepair -ProgressCallback $progress
                } else {
                    Invoke-TaC9ValorantWindowsRestore -ProgressCallback $progress
                }
                $exitCode = if ($outcome.success) { 0 } else { 12 }
                Write-TaC9PremiumResult ([bool]$outcome.success) ([string]$outcome.message) $outcome $exitCode
            }
            'query-cleanup-scan' {
                $report=Get-TaC9CleanupWorkspaceScan -LogRoot (Join-Path $LogsDir 'Cleanup')
                Write-TaC9PremiumResult $true 'Cleanup scan finished. Select the items you want to remove.' $report 0
            }
            'cleanup-open-folder' {
                $outcome=Open-TaC9CleanupWorkspaceFolder -ScanId ([string]$request.scanId) -CategoryId ([string]$request.categoryId) -LogRoot (Join-Path $LogsDir 'Cleanup')
                Write-TaC9PremiumResult $true 'The selected cleanup location opened.' $outcome 0
            }
            'cache-cleanup' {
                throw 'Open the Cleanup category, scan your PC, and select the items to clean.'
            }
            'cleanup-recommended-personal' {
                if ($request.confirmRecommendedMaintenance -isnot [bool] -or -not $request.confirmRecommendedMaintenance) { throw 'Open Personal Settings and confirm Recommended Cleanup before removing files.' }
                Write-TaC9PremiumChildProgress 3 'Recommended Cleanup' 'Scanning current cleanup categories.'
                $xbox=$request.PSObject.Properties['xboxCompatible']
                if ($null -ne $xbox -and $xbox.Value -isnot [bool]) { throw 'Invalid Xbox user choice.' }
                $outcome=Invoke-TaC9PersonalRecommendedCleanup -XboxCompatible ($null -ne $xbox -and $xbox.Value) -LogRoot (Join-Path $LogsDir 'Cleanup') -OnProgress {
                    param($percent,$detail,$state,$step,$total)
                    Write-TaC9PremiumChildProgress $percent 'Recommended Cleanup' $detail $state $step $total
                }
                $exitCode=[int]$outcome.ExitCode
                Write-TaC9PremiumResult $outcome.Success $outcome.Message $outcome $exitCode
            }
            'cleanup-selected' {
                if ($request.confirmCleanup -isnot [bool] -or -not $request.confirmCleanup) { throw 'Review and confirm the selected cleanup before running it.' }
                if (-not ($request.PSObject.Properties.Name -contains 'scanId') -or -not ($request.PSObject.Properties.Name -contains 'selectedIds')) { throw 'Scan your PC and select cleanup categories first.' }
                $confirmRecycle=$request.PSObject.Properties.Name -contains 'confirmRecycleBin' -and $request.confirmRecycleBin -is [bool] -and $request.confirmRecycleBin
                $confirmShaders=$request.PSObject.Properties.Name -contains 'confirmShaderReset' -and $request.confirmShaderReset -is [bool] -and $request.confirmShaderReset
                $confirmDeep=$request.PSObject.Properties.Name -ccontains 'confirmDeepCleanup' -and $request.confirmDeepCleanup -is [bool] -and $request.confirmDeepCleanup
                $outcome=Invoke-TaC9CleanupWorkspace -ScanId ([string]$request.scanId) -SelectedIds @($request.selectedIds) -ConfirmRecycleBin $confirmRecycle -ConfirmShaderReset $confirmShaders -ConfirmDeepCleanup $confirmDeep -LogRoot (Join-Path $LogsDir 'Cleanup') -OnProgress {
                    param($percent,$detail,$state,$step,$total)
                    Write-TaC9PremiumChildProgress $percent 'Cleanup' $detail $state $step $total
                }
                $exitCode=[int]$outcome.ExitCode
                Write-TaC9PremiumResult ([bool]$outcome.Success) ([string]$outcome.Message) $outcome $exitCode
            }
            'query-card-settings' {
                $card=Get-TaC9PremiumWindowsCardSettings -Order $request.order
                Write-TaC9PremiumResult $true 'Individual Windows settings loaded from the current system state.' $card 0
            }
            { $_ -in @('apply-setting','restore-setting') } {
                $mode=if ($premiumAction -eq 'apply-setting') { 'Apply' } else { 'Restore' }
                $outcome=Invoke-TaC9PremiumWindowsSetting -Mode $mode -Order $request.order -ProbeId $request.probeId
                $exitCode=if ($outcome.success) { 0 } else { 12 }
                Write-TaC9PremiumResult ([bool]$outcome.success) ([string]$outcome.message) $outcome.card $exitCode
            }
            'query-catalog' {
                $cached = Read-TaC9PremiumWindowsCatalogCache
                if ($cached -and $cached.Count -gt 0) {
                    Write-TaC9PremiumResult $true 'Windows controls loaded from the recent verified system scan.' @($cached | Where-Object { [int]$_.order -ne 6 }) 0
                } else {
                    $rows = foreach ($item in @($script:Items | Where-Object { [int]$_.Order -ne 6 } | Sort-Object Order)) {
                        $live = $null
                        try { $live = Get-TaC9LiveCardState -CardOrder ([int]$item.Order) } catch {}
                        [pscustomobject]@{
                            order = [int]$item.Order
                            category = [string]$item.Category
                            name = [string]$item.Name
                            description = [string]$item.Desc
                            selected = [bool](Get-TaC9ToggleState ([int]$item.Order))
                            soloOnly = [bool]$item.SoloOnly
                            state = if ($live) { [string]$live.State } else { 'Unavailable' }
                            summary = if ($live) { [string]$live.Summary } else { 'Live state unavailable.' }
                            reversible = ([int]$item.Order -ne 38 -and -not (Test-TaC9LiveActionCard ([int]$item.Order)))
                        }
                    }
                    Save-TaC9PremiumWindowsCatalogCache -Rows @($rows)
                    Write-TaC9PremiumResult $true 'Windows controls loaded from a new verified system scan.' @($rows) 0
                }
            }
            'query-services' {
                Clear-TaC9LiveStateCache
                $rows = foreach ($service in @($script:TaC9ServiceProfile | Sort-Object DisplayName, Name)) {
                    $snapshot = Get-TaC9LiveServiceSnapshot -ServiceItem $service
                    [pscustomobject]@{
                        name = [string]$service.Name
                        displayName = [string]$service.DisplayName
                        targetStartMode = [string]$service.StartMode
                        targetState = [string]$service.State
                        selected = [bool](Get-TaC9ServiceToggleState ([string]$service.Name))
                        liveState = [string]$snapshot.State
                        current = [string]$snapshot.Current
                        actualName = [string]$snapshot.ActualName
                    }
                }
                Write-TaC9PremiumResult $true 'Service targets loaded.' @($rows) 0
            }
            'query-registry' {
                $rows = foreach ($tweak in @($script:TaC9AdvancedRegistryTweaks)) {
                    $saved = Get-TaC9AdvancedRegistryState -TweakId ([string]$tweak.Id)
                    $live = $null
                    try { $live = Get-TaC9AdvancedRegistryLiveChoice -Tweak $tweak } catch {}
                    [pscustomobject]@{
                        id = [string]$tweak.Id
                        name = [string]$tweak.Name
                        description = [string]$tweak.Desc
                        recommended = [string]$tweak.Recommended
                        reboot = [bool]$tweak.Reboot
                        options = @($tweak.Options | ForEach-Object { [pscustomobject]@{ label=[string]$_.Label; value=[string]$_.Value } })
                        savedLabel = if ($saved) { [string]$saved.Label } else { '' }
                        savedValue = if ($saved) { [string]$saved.Value } else { '' }
                        liveValue = if ($live) { [string]$live.Value } else { '' }
                        liveLabel = if ($live) { [string]$live.Label } else { '' }
                    }
                }
                Write-TaC9PremiumResult $true 'Advanced registry controls loaded.' @($rows) 0
            }
            'query-personal' {
                $latest = $null
                try { $latest = Get-TaC9ReviewedPersonalBackup } catch {}
                $preferences = Get-TaC9PremiumReviewedPersonalPreferences
                Write-TaC9PremiumResult $true 'Personal Settings loaded.' ([pscustomobject]@{
                    profile = 'ReviewedPersonalSettingsV2'
                    windowsSearch = [string]$preferences.windowsSearch
                    windowsSearchState = [string]$preferences.windowsSearchState
                    xboxCompatible = [bool]$preferences.xboxCompatible
                    valorant = $preferences.valorant
                    securityEdition = [bool]$preferences.securityEdition
                    backupAvailable = ($null -ne $latest)
                    backupPath = if ($latest) { [string]$latest.Path } else { '' }
                }) 0
            }
            'apply-cards' {
                $selection=Resolve-TaC9PremiumWindowsCardSelection -Orders @($request.orders)
                $orders=@($selection.orders)
                $selected=@($selection.items)
                foreach ($item in @($script:Items)) { Set-TaC9ToggleState ([int]$item.Order) ($orders -contains [int]$item.Order) }
                $retained = Join-Path $LogsDir ('TaC9_PREMIUM_WINDOWS_' + (Get-Date -Format 'yyyyMMdd_HHmmss') + '.progress')
                $runner = New-TaC9ApplySelectedScript -ProgressPath $retained -SelectedItems $selected -RunLabel 'Premium Windows Controls'
                if (-not $runner) { throw 'The Windows apply runner could not be created.' }
                $process = Start-TaC9ApplyProcessHidden -RunnerPath $runner
                $exitCode = Wait-TaC9PremiumProcess -Process $process -RetainedProgressPath $retained -StartStage 'Applying Windows controls' -StartDetail ("Applying {0} selected control(s) with validated backups and verification." -f $selected.Count)
                if ($exitCode -ne 0) { throw "The Windows runner exited with code $exitCode." }
                Write-TaC9PremiumResult $true ("Applied {0} Windows control(s)." -f $selected.Count) ([pscustomobject]@{ applied=$selected.Count; orders=$orders }) 0
            }
            'restore-card' {
                $outcome=Invoke-TaC9PremiumWindowsCardRestore -Order $request.order
                $exitCode=if ($outcome.success) { 0 } else { 12 }
                Write-TaC9PremiumResult ([bool]$outcome.success) ([string]$outcome.message) $outcome.card $exitCode
            }
            'apply-services' {
                $names = @($request.names | ForEach-Object { [string]$_ })
                $selected = @($script:TaC9ServiceProfile | Where-Object { $names -contains [string]$_.Name })
                if ($selected.Count -lt 1) { throw 'No services were selected.' }
                foreach ($service in @($script:TaC9ServiceProfile)) { Set-TaC9ServiceToggleState ([string]$service.Name) ($names -contains [string]$service.Name) }
                $searchChoice = [string]$request.windowsSearch
                $search = @($selected | Where-Object { [string]$_.Name -eq 'WSearch' } | Select-Object -First 1)
                if ($search.Count -gt 0 -and $searchChoice -eq 'Enable') { $search[0].StartMode='Auto'; $search[0].State='Running' }
                if ($search.Count -gt 0 -and $searchChoice -eq 'Disable') { $search[0].StartMode='Disabled'; $search[0].State='Stopped' }
                $retained = Join-Path $LogsDir ('TaC9_PREMIUM_SERVICES_' + (Get-Date -Format 'yyyyMMdd_HHmmss') + '.progress')
                $runner = New-TaC9ServicesRunner -SelectedServices $selected -CreateRestorePoint $true -RunLabel 'Premium_Services' -ProgressPath $retained
                if (-not $runner) { throw 'The services runner could not be created.' }
                $exitCode = Start-TaC9PremiumPowerShellRunner -RunnerPath $runner -RetainedProgressPath $retained
                if ($exitCode -ne 0) { throw "The services runner exited with code $exitCode." }
                Write-TaC9PremiumResult $true ("Applied {0} protected service target(s)." -f $selected.Count) ([pscustomobject]@{ applied=$selected.Count }) 0
            }
            'service-control' {
                $name = [string]$request.name
                $mode = ([string]$request.mode).Trim()
                $service = @($script:TaC9ServiceProfile | Where-Object { [string]$_.Name -ieq $name } | Select-Object -First 1)
                if ($service.Count -lt 1) { throw 'The requested service is not part of the protected TaC9 profile.' }
                if ((Test-TaC9BlockedAsusService $service[0]) -or (Test-TaC9ProtectedDualPcStreamingService $service[0])) { throw 'This service is protected from direct changes.' }
                if ($mode -notin @('Enable','Manual','Disable','Profile')) { throw 'The requested service mode is invalid.' }
                $copy = [pscustomobject]@{ Name=[string]$service[0].Name; DisplayName=[string]$service[0].DisplayName; StartMode=[string]$service[0].StartMode; State=[string]$service[0].State }
                if ($mode -eq 'Enable') { $copy.StartMode='Auto'; $copy.State='Running' }
                elseif ($mode -eq 'Manual') { $copy.StartMode='Manual'; $copy.State='Any' }
                elseif ($mode -eq 'Disable') {
                    if (($script:TaC9UpdateProtectedServices -contains (Get-TaC9BaseServiceName $copy.Name)) -or $copy.Name -match '^(WlanSvc|WFDSConMgrSvc|mpssvc|WinDefend|WdNisSvc|SecurityHealthService|wscsvc|Sense)$') { throw 'TaC9 protects this Windows dependency from being disabled.' }
                    $copy.StartMode='Disabled'; $copy.State='Stopped'
                }
                $retained = Join-Path $LogsDir ('TaC9_PREMIUM_SERVICE_' + ($copy.Name -replace '[^A-Za-z0-9_-]','_') + '.progress')
                $runner = New-TaC9ServicesRunner -SelectedServices @($copy) -CreateRestorePoint $false -RunLabel ('Premium_' + $copy.Name) -ProgressPath $retained
                if (-not $runner) { throw 'The single-service runner could not be created.' }
                $exitCode = Start-TaC9PremiumPowerShellRunner -RunnerPath $runner -RetainedProgressPath $retained
                if ($exitCode -ne 0) { throw "The service runner exited with code $exitCode." }
                Write-TaC9PremiumResult $true ("{0} updated to {1}." -f $copy.DisplayName, $mode) $copy 0
            }
            'apply-registry' {
                $id = [string]$request.id
                $value = [string]$request.value
                $tweak = @($script:TaC9AdvancedRegistryTweaks | Where-Object { [string]$_.Id -ieq $id } | Select-Object -First 1)
                if ($tweak.Count -lt 1) { throw 'The requested advanced registry control was not found.' }
                $option = @($tweak[0].Options | Where-Object { [string]$_.Value -eq $value } | Select-Object -First 1)
                if ($option.Count -lt 1) { throw 'The requested advanced registry value is not allowed.' }
                $runner = New-TaC9AdvancedRegistryRunner -TweakId $id -ChoiceLabel ([string]$option[0].Label) -ChoiceValue $value
                if (-not $runner) { throw 'The advanced registry runner could not be created.' }
                $exitCode = Start-TaC9PremiumPowerShellRunner -RunnerPath $runner
                if ($exitCode -ne 0) { throw "The registry runner exited with code $exitCode." }
                Set-TaC9AdvancedRegistryState -TweakId $id -Label ([string]$option[0].Label) -Value $value
                Write-TaC9PremiumResult $true ("{0} applied. Restart is recommended." -f [string]$tweak[0].Name) ([pscustomobject]@{ id=$id; value=$value; label=[string]$option[0].Label }) 0
            }
            'apply-personal' {
                if ($request.confirmRecommendedMaintenance -isnot [bool] -or $request.confirmRecommendedMaintenance) { throw 'Reopen Personal Settings to choose Debloat and Cleanup separately after Windows finishes.' }
                if ($request.xboxCompatible -isnot [bool]) { throw 'Choose Yes or No for Xbox before applying Personal Settings.' }
                $valorant = Resolve-TaC9ValorantChoice -Request $request -SecurityEdition (Test-TaC9SecurityEdition) -AllowProfileSelection
                if ($request.windowsVirtualizationOff -isnot [bool] -or $request.windowsVirtualizationOff -ne (!$valorant)) {
                    throw 'Review the Windows virtualization and Memory Integrity choice in Personal Settings before applying.'
                }
                $xbox=Get-TaC9RpsXboxChoice $request
                $search=[string]$request.windowsSearch
                if ($search -notin @('Enable','Disable')) { throw 'Choose Enable or Disable for Windows Search before applying Personal Settings.' }
                $retained = Join-Path $LogsDir ('TaC9_PREMIUM_REVIEWED_PERSONAL_' + (Get-Date -Format 'yyyyMMdd_HHmmss') + '_' + [guid]::NewGuid().ToString('N') + '.progress')
                $runner = New-TaC9ReviewedPersonalSettingsRunner -ProgressPath $retained -ValorantCompatible $valorant -WindowsSearchChoice $search -XboxCompatible $xbox
                if (-not $runner) { throw 'The Personal Settings runner could not be created.' }
                $process = Start-TaC9ApplyProcessHidden -RunnerPath $runner
                $exitCode = Wait-TaC9PremiumProcess -Process $process -RetainedProgressPath $retained -StartStage 'Preparing Personal Settings' -StartDetail 'Saving your settings and requesting a Windows restore point.'
                $events=@(Get-Content -LiteralPath $retained -Encoding UTF8 -ErrorAction SilentlyContinue)
                $lastEvent=[string]($events | Select-Object -Last 1)
                $issues=@($events | Where-Object { $_ -match '^(ERROR|FAIL)\|\d+\|\d+\|' })
                # The final FAIL repeats all earlier errors. Keep the raw events for
                # completion checks, but report each failed step only once.
                $failedSteps=$issues
                if ($issues.Count -gt 1 -and $lastEvent -match '^FAIL\|\d+\|\d+\|Personal Settings needs attention\.') {
                    $failedSteps=@($issues[0..($issues.Count-2)] | Select-Object -Unique)
                }
                $issueSummary=''
                if ($failedSteps.Count -eq 1) {
                    $issueSummary=($failedSteps[0] -split '\|',4)[3]
                } elseif ($failedSteps.Count -gt 1) {
                    $issueSummary="$($failedSteps.Count) Windows settings need attention."
                    $show=[Math]::Min(3,$failedSteps.Count)
                    $shortened=$failedSteps.Count -gt $show
                    for ($i=0;$i -lt $show;$i++) {
                        $parts=$failedSteps[$i] -split '\|',4
                        $detail=$parts[3].Trim()
                        if (!$detail) { $detail="Step $($parts[1]) failed." }
                        if ($detail.Length -gt 160) {
                            $detail=$detail.Substring(0,157).TrimEnd()+'...'
                            $shortened=$true
                        }
                        $issueSummary+=" ($($i+1)) $detail"
                    }
                    if ($shortened) { $issueSummary+=" See all errors in $retained" }
                }
                $windowsNotes=$lastEvent -match '^DONE_WARN\|'
                $failureCount=0
                if ($exitCode -eq 0) {
                    if ($issues.Count -or $lastEvent -notmatch '^DONE(?:_WARN)?\|([1-9]\d*)\|\1\|') {
                        throw ('Windows did not confirm completion of Personal Settings. '+$issueSummary).Trim()
                    }
                    Save-TaC9PremiumReviewedPersonalPreferences -Valorant $valorant -WindowsSearch $search -XboxCompatible $xbox
                    $message = 'Windows settings finished. Restart Windows after the entire run to finish applying pending changes.'
                } elseif ($exitCode -eq 13 -and $issues.Count -gt 1 -and
                    $lastEvent -match '^FAIL\|([1-9]\d*)\|\1\|Personal Settings needs attention\. ' -and
                    @($events | Where-Object { $_ -match '^OK\|[1-9]\d*\|\d+\|' }).Count) {
                    # An isolated setting failed but the worker finished every step and verified
                    # its backup and journal. Report failure even if both follow-ups succeed.
                    $exitCode=1
                    $failureCount=$failedSteps.Count
                    $windowsNotes=$true
                    $message=if ($failureCount -eq 1) { "One Windows setting needs attention. $issueSummary" } else { $issueSummary }
                } else {
                    if ($issueSummary) { throw $issueSummary }
                    throw "Personal Settings exited with code $exitCode before Windows confirmed completion."
                }
                if ($windowsNotes) {
                    foreach ($line in $events) {
                        if ($line -match '^WARN\|0\|\d+\|(No new Windows restore point confirmed\..*)$') {
                            $restoreWarning=$Matches[1]
                            $message=if ($exitCode -eq 0) { "$restoreWarning $message" } else { "$message $restoreWarning" }
                            break
                        }
                    }
                }
                if ($valorant) {
                    if ($windowsNotes) {
                        foreach ($line in $events) {
                            if ($line -match '^(?:WARN|SKIP)\|\d+\|\d+\|(VALORANT: .+)$') {
                                $message += ' ' + $Matches[1]
                                break
                            }
                        }
                    }
                    $message += ' After restarting, open VALORANT Checker and run a fresh check to verify the active protections and see any remaining firmware or Vanguard requirements.'
                }
                Write-TaC9PremiumResult ($exitCode -eq 0) $message ([pscustomobject]@{
                    profile='ReviewedPersonalSettingsV2'; valorant=$valorant; xboxCompatible=$xbox; windowsSearch=$search
                    windowsNotes=[bool]$windowsNotes; completed=$true; failureCount=$failureCount
                    confirmRecommendedMaintenance=$false; maintenanceAllowed=$true
                }) $exitCode
            }
            'restore-personal' {
                $latest = Get-TaC9ReviewedPersonalBackup
                if (-not $latest -or -not (Test-Path -LiteralPath ([string]$latest.Path) -PathType Leaf)) { throw 'No validated Personal Settings backup is available.' }
                $retained = Join-Path $LogsDir ('TaC9_PREMIUM_REVIEWED_PERSONAL_RESTORE_' + (Get-Date -Format 'yyyyMMdd_HHmmss') + '.progress')
                $runner = New-TaC9ReviewedPersonalRestoreRunner -SnapshotPath ([string]$latest.Path) -ProgressPath $retained
                if (-not $runner) { throw 'The Personal Settings restore runner could not be created.' }
                $process = Start-TaC9ApplyProcessHidden -RunnerPath $runner
                $exitCode = Wait-TaC9PremiumProcess -Process $process -RetainedProgressPath $retained -StartStage 'Restoring Personal Settings' -StartDetail 'Restoring and verifying the reviewed profile backup.'
                if ($exitCode -ne 0) { throw "Personal Settings restore exited with code $exitCode. Check the activity log." }
                Write-TaC9PremiumResult $true 'Personal Settings restore run finished. Review the activity log and restart Windows to finish pending changes. Deleted Recall snapshots cannot be recovered by restoring settings.' ([pscustomobject]@{ profile='ReviewedPersonalSettingsV2'; backup=[string]$latest.Path }) 0
            }
            'open-logs' {
                $supportRoot = Open-TaC9PremiumSupportLogs -Area 'Windows'
                Write-TaC9PremiumResult $true 'Support-safe Windows activity logs opened.' ([pscustomobject]@{ path=$supportRoot; redacted=$true }) 0
            }
            default {
                $repairOrders = @{ 'repair-full'=17; 'dism'=18; 'sfc'=19 }
                if (-not $repairOrders.ContainsKey($premiumAction)) { throw "Unknown Windows premium action: $premiumAction" }
                $order = [int]$repairOrders[$premiumAction]
                $item = @($script:Items | Where-Object { [int]$_.Order -eq $order } | Select-Object -First 1)
                if ($item.Count -lt 1) { throw 'The Windows repair definition is missing.' }
                $retained = Join-Path $LogsDir ('TaC9_PREMIUM_REPAIR_' + $order + '_' + (Get-Date -Format 'yyyyMMdd_HHmmss') + '.progress')
                $runner = New-TaC9ApplySelectedScript -ProgressPath $retained -SelectedItems @($item[0]) -RunLabel ([string]$item[0].Name)
                if (-not $runner) { throw 'The Windows repair runner could not be created.' }
                $repairStartedUtc = [datetime]::UtcNow
                $process = Start-TaC9ApplyProcessHidden -RunnerPath $runner
                $exitCode = Wait-TaC9PremiumProcess -Process $process -RetainedProgressPath $retained -StartStage ([string]$item[0].Name) -StartDetail 'Waiting for the real Windows servicing process and live percentage.'
                $repairReport = Get-TaC9PremiumWindowsRepairReport -Order $order -ProgressPath $retained -LogsDirectory $LogsDir -NotBeforeUtc $repairStartedUtc -WaitForResultMilliseconds 8000
                $repairReport = Complete-TaC9PremiumWindowsRepairReport -Report $repairReport -RunnerExitCode $exitCode
                if (-not $repairReport.completed -or -not $repairReport.healthy) {
                    Write-TaC9PremiumResult $false $repairReport.summary $repairReport 13
                    $exitCode = 13
                } else {
                    Write-TaC9PremiumResult $true $repairReport.summary $repairReport 0
                    $exitCode = 0
                }
            }
        }
        if ($exitCode -eq 0) {
            if ($premiumAction -in @('query-valorant-check','valorant-repair','valorant-restore')) {
                $detail = if ($premiumAction -eq 'query-valorant-check') { [string]$report.summary } else { [string]$outcome.message }
                Write-TaC9PremiumChildProgress 100 'VALORANT check finished' $detail
            } else {
                Write-TaC9PremiumChildProgress 100 'Verified complete' 'The Windows engine finished and returned control to the premium workspace.'
            }
        }
    } catch {
        $exitCode = if ($exitCode -ne 0) { $exitCode } else { 12 }
        $failureMessage = $_.Exception.Message
        $failureData = $null
        if ($premiumAction -eq 'apply-personal' -and $failureMessage -like 'Stopped before applying settings. Windows could not confirm a new restore point.*') {
            $failureData = [pscustomobject]@{restorePointFailed=$true;completed=$false;maintenanceAllowed=$false}
        }
        if ($premiumAction -in @('valorant-repair','valorant-restore')) {
            $currentReport = $null
            try { $currentReport = Get-TaC9ValorantCheckReport } catch {}
            $failureData = [pscustomobject]@{success=$false;message=$failureMessage;report=$currentReport;restartRequired=($null -ne $currentReport -and $currentReport.restartRequired);failures=@($failureMessage)}
        }
        Write-TaC9PremiumChildProgress 100 'Operation needs attention' $failureMessage
        Write-TaC9PremiumResult $false $failureMessage $failureData $exitCode
    }
    exit $exitCode
}
exit 4
