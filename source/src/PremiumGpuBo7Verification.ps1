function Read-TaC9GpuBo7ProfileState {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory=$true)][string]$NpiExecutable,
        [string[]]$ApplicationPaths = @(),
        [ValidateSet(0,1)][uint32]$ExpectedRebarValue = 0,
        [switch]$AllowUnconfiguredRebar
    )

    # A system-level ReBAR capability indicator does not verify this game's
    # driver profile. Read the saved database in a new session after Apply.
    $profileName = 'Call of Duty: Black Ops 7'
    $settingId = [uint32]0x000f00ba
    $requiredMappings = @(
        @{Name='1-game_test.exe';FindFile='cod25.txt'},
        @{Name='38985ca0.corebase_5bkah9njm3e9g';FindFile='cod25.txt'},
        @{Name='cod25-cod.exe';FindFile=''},
        @{Name='mp25-cod.exe';FindFile=''},
        @{Name='cod.exe';FindFile='cod25.txt'},
        @{Name='4-game_profile.exe';FindFile='cod25.txt'}
    )
    if (-not [Environment]::Is64BitProcess) { throw 'The Black Ops 7 profile check requires a 64-bit process.' }
    $resolved = (Resolve-Path -LiteralPath $NpiExecutable -ErrorAction Stop).Path
    $assembly = [Reflection.Assembly]::LoadFrom($resolved)
    $wrapperType = $assembly.GetType('nvidiaProfileInspector.Native.NVAPI2.NvapiDrsWrapper', $true)
    $flags = [Reflection.BindingFlags]'Public,NonPublic,Instance,Static'
    $instance = $wrapperType.GetProperty('Instance', $flags).GetValue($null, $null)
    $delegates = @{}
    # Deliberately load no write, import, restore, or save functions.
    foreach ($name in @('DRS_CreateSession','DRS_DestroySession','DRS_LoadSettings','DRS_FindProfileByName','DRS_GetProfileInfo')) {
        $field = $wrapperType.GetField($name, $flags)
        if (-not $field) { throw ('Black Ops 7 profile readback is unavailable: ' + $name + '.') }
        $delegates[$name] = $field.GetValue($instance)
        if (-not $delegates[$name]) { throw ('Black Ops 7 profile readback is unavailable: ' + $name + '.') }
    }
    $paths = @($ApplicationPaths | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | Select-Object -Unique)
    if ($AllowUnconfiguredRebar -and $paths.Count -gt 0) { throw 'Executable ReBAR verification requires an explicit saved game setting.' }
    if ($paths.Count -gt 0) {
        $field = $wrapperType.GetField('DRS_FindApplicationByName', $flags)
        if (-not $field) { throw 'NVIDIA cannot read back the Black Ops 7 executable profile.' }
        $delegates.DRS_FindApplicationByName = $field.GetValue($instance)
        if (-not $delegates.DRS_FindApplicationByName) { throw 'NVIDIA cannot read back the Black Ops 7 executable profile.' }
    }
    $profileType = $assembly.GetType('nvidiaProfileInspector.Native.NVAPI2.NVDRS_PROFILE', $true)
    $applicationType = $assembly.GetType('nvidiaProfileInspector.Native.NVAPI2.NVDRS_APPLICATION_V4', $true)
    $settingType = $assembly.GetType('nvidiaProfileInspector.Native.NVAPI2.NVDRS_SETTING', $true)
    $enumMethod = $wrapperType.GetMethod('DRS_EnumApplications', $flags)
    if (-not $enumMethod -or -not $enumMethod.IsGenericMethodDefinition) { throw 'NVIDIA cannot enumerate the Black Ops 7 executable mappings.' }
    $enumMethod = $enumMethod.MakeGenericMethod([type[]]@($applicationType))
    $profileVersion = [uint32]$wrapperType.GetField('NVDRS_PROFILE_VER', $flags).GetValue($instance)
    $applicationVersion = [uint32]$wrapperType.GetField('NVDRS_APPLICATION_VER_V4', $flags).GetValue($instance)
    $settingVersion = [uint32]$wrapperType.GetField('NVDRS_SETTING_VER', $flags).GetValue($instance)
    $statuses = [ordered]@{}
    $session = [IntPtr]::Zero
    $result = $null
    try {
        $arguments = [object[]]@([IntPtr]::Zero)
        $statuses.CreateSession = [int]$delegates.DRS_CreateSession.DynamicInvoke($arguments)
        $session = [IntPtr]$arguments[0]
        if ($statuses.CreateSession -ne 0 -or $session -eq [IntPtr]::Zero) { throw ('Black Ops 7 profile session could not be created. NVIDIA status ' + $statuses.CreateSession + '.') }
        $statuses.LoadSettings = [int]$delegates.DRS_LoadSettings.DynamicInvoke([object[]]@($session))
        if ($statuses.LoadSettings -ne 0) { throw ('The saved NVIDIA profiles could not be read. NVIDIA status ' + $statuses.LoadSettings + '.') }
        $arguments = [object[]]@($session, [Text.StringBuilder]::new($profileName), [IntPtr]::Zero)
        $statuses.FindProfile = [int]$delegates.DRS_FindProfileByName.DynamicInvoke($arguments)
        $profile = [IntPtr]$arguments[2]
        if ($statuses.FindProfile -ne 0 -or $profile -eq [IntPtr]::Zero) { throw ('The saved Black Ops 7 NVIDIA profile was not found. NVIDIA status ' + $statuses.FindProfile + '.') }

        $info = [Activator]::CreateInstance($profileType)
        $info.version = $profileVersion
        $arguments = [object[]]@($session, $profile, $info)
        $statuses.GetProfileInfo = [int]$delegates.DRS_GetProfileInfo.DynamicInvoke($arguments)
        $info = $arguments[2]
        if ($statuses.GetProfileInfo -ne 0 -or [string]$info.profileName -cne $profileName) { throw ('NVIDIA did not confirm the Black Ops 7 profile identity. NVIDIA status ' + $statuses.GetProfileInfo + '.') }
        $count = [uint32]$info.numOfApps
        if ($count -lt $requiredMappings.Count -or $count -gt 256) { throw 'The saved Black Ops 7 profile has an incomplete or unexpected executable list.' }
        $applications = [Array]::CreateInstance($applicationType, [int]$count)
        for ($index = 0; $index -lt $applications.Length; $index++) {
            $application = [Activator]::CreateInstance($applicationType)
            $application.version = $applicationVersion
            $applications.SetValue($application, $index)
        }
        $arguments = [object[]]@($session, $profile, [uint32]0, $count, $applications)
        $statuses.EnumApplications = [int]$enumMethod.Invoke($instance, $arguments)
        $count = [uint32]$arguments[3]
        $applications = $arguments[4]
        if ($statuses.EnumApplications -ne 0 -or $count -ne [uint32]$info.numOfApps -or $null -eq $applications -or $applications.Length -lt $count) {
            throw ('The Black Ops 7 executable mappings could not be read completely. NVIDIA status ' + $statuses.EnumApplications + '.')
        }
        $mappings = @(
            for ($index = 0; $index -lt $count; $index++) {
                [pscustomobject]@{ Name=[string]$applications[$index].appName; FindFile=[string]$applications[$index].fileInFolder }
            }
        )
        foreach ($required in $requiredMappings) {
            if (@($mappings | Where-Object { $_.Name -ieq $required.Name -and $_.FindFile -ieq $required.FindFile }).Count -ne 1) {
                throw ('The saved Black Ops 7 profile is missing its expected mapping for ' + $required.Name + '.')
            }
        }
        $setting = [Activator]::CreateInstance($settingType)
        $setting.version = $settingVersion
        $statuses.GetSetting = [int]$instance.DRS_GetSetting($session, $profile, $settingId, [ref]$setting)
        # The imported profile may omit ReBAR. Before the refresh, accept
        # absent/default/inherited values, but still validate the game mappings.
        $settingMissing = $statuses.GetSetting -eq -160 # NVAPI_SETTING_NOT_FOUND
        if ($statuses.GetSetting -ne 0 -and -not ($AllowUnconfiguredRebar -and $settingMissing)) { throw ('Black Ops 7 ReBAR could not be read back. NVIDIA status ' + $statuses.GetSetting + '.') }
        if (-not $settingMissing -and ([uint32]$setting.settingId -ne $settingId -or [int]$setting.settingType -ne 0)) { throw 'NVIDIA returned an unexpected Black Ops 7 ReBAR setting.' }
        $value = if ($settingMissing) { $null } else { [uint32]$setting.currentValue.dwordValue }
        # After each commit, only an explicit game override is sufficient.
        if (-not $AllowUnconfiguredRebar -and
            ([int]$setting.settingLocation -ne 0 -or [uint32]$setting.isCurrentPredefined -ne 0 -or $value -ne $ExpectedRebarValue)) {
            throw ('Black Ops 7 ReBAR was not saved as the requested explicit game setting. Expected=' + $ExpectedRebarValue + ', value=' + $value +
                ', location=' + [int]$setting.settingLocation + ', predefined=' + [uint32]$setting.isCurrentPredefined + '.')
        }

        $checks = @(
            foreach ($path in $paths) {
                if (-not [IO.Path]::IsPathRooted($path)) { throw 'Black Ops 7 executable verification requires the full game executable path.' }
                $application = [Activator]::CreateInstance($applicationType)
                $application.version = $applicationVersion
                $arguments = [object[]]@($session, [Text.StringBuilder]::new($path), [IntPtr]::Zero, $application)
                $status = [int]$delegates.DRS_FindApplicationByName.DynamicInvoke($arguments)
                $resolvedProfile = [IntPtr]$arguments[2]
                $application = $arguments[3]
                if ($status -ne 0 -or $resolvedProfile -ne $profile) { throw ('The Black Ops 7 executable did not resolve to the verified game profile: ' + [IO.Path]::GetFileName($path) + '. NVIDIA status ' + $status + '.') }
                $applicationSetting = [Activator]::CreateInstance($settingType)
                $applicationSetting.version = $settingVersion
                $readStatus = [int]$instance.DRS_GetSetting($session, $resolvedProfile, $settingId, [ref]$applicationSetting)
                if ($readStatus -ne 0 -or [uint32]$applicationSetting.settingId -ne $settingId -or [int]$applicationSetting.settingType -ne 0 -or
                    [int]$applicationSetting.settingLocation -ne 0 -or [uint32]$applicationSetting.isCurrentPredefined -ne 0 -or [uint32]$applicationSetting.currentValue.dwordValue -ne $ExpectedRebarValue) {
                    throw ('The Black Ops 7 executable ReBAR setting could not be verified. NVIDIA status ' + $readStatus + '.')
                }
                [pscustomobject]@{ Executable=[IO.Path]::GetFileName($path); ProfileName=$profileName; MappedName=[string]$application.appName; FindFile=[string]$application.fileInFolder; FindStatus=$status; ReadStatus=$readStatus; RebarValue=$ExpectedRebarValue }
            }
        )
        $result = [pscustomobject]@{
            Verified=$true; RebarVerified=(-not $AllowUnconfiguredRebar); ProfileName=$profileName; SettingId='0x000f00ba'; RebarValue=$value
            SettingLocation=[int]$setting.settingLocation; IsCurrentPredefined=[uint32]$setting.isCurrentPredefined
            MappedApplications=$mappings; ApplicationChecks=$checks; RuntimeExecutableVerified=($checks.Count -gt 0)
            NativeStatuses=$statuses
        }
    } finally {
        if ($session -ne [IntPtr]::Zero) {
            $statuses.DestroySession = [int]$delegates.DRS_DestroySession.DynamicInvoke([object[]]@($session))
        }
    }
    if ($statuses.DestroySession -ne 0) { throw ('The Black Ops 7 readback session did not close cleanly. NVIDIA status ' + $statuses.DestroySession + '.') }
    return $result
}

function Assert-TaC9GpuBo7ProfileApplied {
    [CmdletBinding()]
    param([Parameter(Mandatory=$true)][string]$NpiExecutable,[string[]]$ApplicationPaths=@())
    Read-TaC9GpuBo7ProfileState -NpiExecutable $NpiExecutable -ApplicationPaths $ApplicationPaths -ExpectedRebarValue 0
}

function Set-TaC9GpuBo7RebarProfileValue {
    [CmdletBinding()]
    param([Parameter(Mandatory=$true)][string]$NpiExecutable,[Parameter(Mandatory=$true)][ValidateSet(0,1)][uint32]$Value)

    $profileName = 'Call of Duty: Black Ops 7'
    $settingId = [uint32]0x000f00ba
    if (-not [Environment]::Is64BitProcess) { throw 'The Black Ops 7 profile refresh requires a 64-bit process.' }
    $assembly = [Reflection.Assembly]::LoadFrom((Resolve-Path -LiteralPath $NpiExecutable -ErrorAction Stop).Path)
    $wrapperType = $assembly.GetType('nvidiaProfileInspector.Native.NVAPI2.NvapiDrsWrapper', $true)
    $flags = [Reflection.BindingFlags]'Public,NonPublic,Instance,Static'
    $instance = $wrapperType.GetProperty('Instance', $flags).GetValue($null, $null)
    $delegates = @{}
    foreach ($name in @('DRS_CreateSession','DRS_DestroySession','DRS_LoadSettings','DRS_FindProfileByName','DRS_GetProfileInfo','DRS_SaveSettings')) {
        $field = $wrapperType.GetField($name, $flags)
        if (-not $field) { throw ('Black Ops 7 profile refresh is unavailable: ' + $name + '.') }
        $delegates[$name] = $field.GetValue($instance)
        if (-not $delegates[$name]) { throw ('Black Ops 7 profile refresh is unavailable: ' + $name + '.') }
    }
    $statuses = [ordered]@{}
    $session = [IntPtr]::Zero
    try {
        $arguments = [object[]]@([IntPtr]::Zero)
        $statuses.CreateSession = [int]$delegates.DRS_CreateSession.DynamicInvoke($arguments)
        $session = [IntPtr]$arguments[0]
        if ($statuses.CreateSession -ne 0 -or $session -eq [IntPtr]::Zero) { throw ('Black Ops 7 profile refresh could not create a session. NVIDIA status ' + $statuses.CreateSession + '.') }
        $statuses.LoadSettings = [int]$delegates.DRS_LoadSettings.DynamicInvoke([object[]]@($session))
        if ($statuses.LoadSettings -ne 0) { throw ('Black Ops 7 profile refresh could not load settings. NVIDIA status ' + $statuses.LoadSettings + '.') }
        $arguments = [object[]]@($session, [Text.StringBuilder]::new($profileName), [IntPtr]::Zero)
        $statuses.FindProfile = [int]$delegates.DRS_FindProfileByName.DynamicInvoke($arguments)
        $profile = [IntPtr]$arguments[2]
        if ($statuses.FindProfile -ne 0 -or $profile -eq [IntPtr]::Zero) { throw ('Black Ops 7 profile refresh could not find the game profile. NVIDIA status ' + $statuses.FindProfile + '.') }
        $info = [Activator]::CreateInstance($assembly.GetType('nvidiaProfileInspector.Native.NVAPI2.NVDRS_PROFILE', $true))
        $info.version = [uint32]$wrapperType.GetField('NVDRS_PROFILE_VER', $flags).GetValue($instance)
        $arguments = [object[]]@($session, $profile, $info)
        $statuses.GetProfileInfo = [int]$delegates.DRS_GetProfileInfo.DynamicInvoke($arguments)
        if ($statuses.GetProfileInfo -ne 0 -or [string]$arguments[2].profileName -cne $profileName) { throw 'Black Ops 7 profile refresh could not confirm the game profile identity.' }
        $setting = [Activator]::CreateInstance($assembly.GetType('nvidiaProfileInspector.Native.NVAPI2.NVDRS_SETTING', $true))
        $setting.version = [uint32]$wrapperType.GetField('NVDRS_SETTING_VER', $flags).GetValue($instance)
        $statuses.GetSetting = [int]$instance.DRS_GetSetting($session, $profile, $settingId, [ref]$setting)
        if ($statuses.GetSetting -eq -160) { # NVAPI_SETTING_NOT_FOUND: create only this game's override.
            $setting.settingId = $settingId
            $setting.settingType = 0
        } elseif ($statuses.GetSetting -ne 0 -or [uint32]$setting.settingId -ne $settingId -or [int]$setting.settingType -ne 0) {
            throw ('Black Ops 7 profile refresh could not read the ReBAR feature. NVIDIA status ' + $statuses.GetSetting + '.')
        }
        $currentValue = $setting.currentValue
        $currentValue.dwordValue = $Value
        $setting.currentValue = $currentValue
        $setting.isCurrentPredefined = [uint32]0
        $setting.settingLocation = 0
        $statuses.SetSetting = [int]$instance.DRS_SetSetting($session, $profile, [ref]$setting)
        if ($statuses.SetSetting -ne 0) { throw ('Black Ops 7 ReBAR value ' + $Value + ' could not be applied. NVIDIA status ' + $statuses.SetSetting + '.') }
        $statuses.SaveSettings = [int]$delegates.DRS_SaveSettings.DynamicInvoke([object[]]@($session))
        if ($statuses.SaveSettings -ne 0) { throw ('Black Ops 7 ReBAR value ' + $Value + ' could not be saved. NVIDIA status ' + $statuses.SaveSettings + '.') }
    } finally {
        if ($session -ne [IntPtr]::Zero) { $statuses.DestroySession = [int]$delegates.DRS_DestroySession.DynamicInvoke([object[]]@($session)) }
    }
    if ($statuses.DestroySession -ne 0) { throw ('The Black Ops 7 profile write session did not close cleanly. NVIDIA status ' + $statuses.DestroySession + '.') }
    [pscustomobject]@{ Saved=$true; ProfileName=$profileName; SettingId='0x000f00ba'; RebarValue=$Value; NativeStatuses=$statuses }
}

function Read-TaC9GpuGlobalRebarState {
    [CmdletBinding()]
    param([Parameter(Mandatory=$true)][string]$NpiExecutable)
    $assembly = [Reflection.Assembly]::LoadFrom((Resolve-Path -LiteralPath $NpiExecutable -ErrorAction Stop).Path)
    $wrapperType = $assembly.GetType('nvidiaProfileInspector.Native.NVAPI2.NvapiDrsWrapper', $true)
    $flags = [Reflection.BindingFlags]'Public,NonPublic,Instance,Static'
    $instance = $wrapperType.GetProperty('Instance', $flags).GetValue($null, $null)
    $delegates = @{}
    # This helper observes the global value only. It loads no write functions.
    foreach ($name in @('DRS_CreateSession','DRS_DestroySession','DRS_LoadSettings','DRS_GetBaseProfile')) {
        $field = $wrapperType.GetField($name, $flags)
        if (-not $field) { throw ('The global ReBAR comparison is unavailable: ' + $name + '.') }
        $delegates[$name] = $field.GetValue($instance)
        if (-not $delegates[$name]) { throw ('The global ReBAR comparison is unavailable: ' + $name + '.') }
    }
    $session = [IntPtr]::Zero
    $statuses = [ordered]@{}
    $result = $null
    try {
        $arguments = [object[]]@([IntPtr]::Zero)
        $statuses.CreateSession = [int]$delegates.DRS_CreateSession.DynamicInvoke($arguments)
        $session = [IntPtr]$arguments[0]
        if ($statuses.CreateSession -ne 0 -or $session -eq [IntPtr]::Zero) { throw 'The global ReBAR comparison could not create a read session.' }
        $statuses.LoadSettings = [int]$delegates.DRS_LoadSettings.DynamicInvoke([object[]]@($session))
        if ($statuses.LoadSettings -ne 0) { throw 'The global ReBAR comparison could not load settings.' }
        $arguments = [object[]]@($session, [IntPtr]::Zero)
        $statuses.GetBaseProfile = [int]$delegates.DRS_GetBaseProfile.DynamicInvoke($arguments)
        $profile = [IntPtr]$arguments[1]
        if ($statuses.GetBaseProfile -ne 0 -or $profile -eq [IntPtr]::Zero) { throw 'The global ReBAR comparison could not find the base profile.' }
        $setting = [Activator]::CreateInstance($assembly.GetType('nvidiaProfileInspector.Native.NVAPI2.NVDRS_SETTING', $true))
        $setting.version = [uint32]$wrapperType.GetField('NVDRS_SETTING_VER', $flags).GetValue($instance)
        $statuses.GetSetting = [int]$instance.DRS_GetSetting($session, $profile, [uint32]0x000f00ba, [ref]$setting)
        $settingMissing = $statuses.GetSetting -eq -160 # An absent global setting must stay absent.
        if (-not $settingMissing -and ($statuses.GetSetting -ne 0 -or [uint32]$setting.settingId -ne [uint32]0x000f00ba -or [int]$setting.settingType -ne 0)) { throw 'The global ReBAR value could not be read for comparison.' }
        $result = [pscustomobject]@{
            RebarValue=$(if ($settingMissing) { $null } else { [uint32]$setting.currentValue.dwordValue })
            SettingLocation=$(if ($settingMissing) { -1 } else { [int]$setting.settingLocation })
            IsCurrentPredefined=$(if ($settingMissing) { [uint32]0 } else { [uint32]$setting.isCurrentPredefined }); NativeStatuses=$statuses
        }
    } finally {
        if ($session -ne [IntPtr]::Zero) { $statuses.DestroySession = [int]$delegates.DRS_DestroySession.DynamicInvoke([object[]]@($session)) }
    }
    if ($statuses.DestroySession -ne 0) { throw 'The global ReBAR read session did not close cleanly.' }
    return $result
}

function Invoke-TaC9GpuBo7RebarRefresh {
    [CmdletBinding()]
    param([Parameter(Mandatory=$true)][string]$NpiExecutable)

    # Match the user's Enable > Apply > Disable > Apply workaround for BO7.
    # Each commit and readback has its own session; never change Base Profile.
    $null = Assert-TaC9GpuProfileMutationReady
    $initial = Read-TaC9GpuBo7ProfileState -NpiExecutable $NpiExecutable -AllowUnconfiguredRebar
    $globalBefore = Read-TaC9GpuGlobalRebarState -NpiExecutable $NpiExecutable
    $events = [Collections.Generic.List[object]]::new()
    $enableError = $null
    $disableError = $null
    $final = $null
    try {
        $enabledWrite = Set-TaC9GpuBo7RebarProfileValue -NpiExecutable $NpiExecutable -Value 1
        $events.Add([pscustomobject]@{ Step='EnableSaved'; RebarValue=1; NativeStatuses=$enabledWrite.NativeStatuses })
        $enabledRead = Read-TaC9GpuBo7ProfileState -NpiExecutable $NpiExecutable -ExpectedRebarValue 1
        $events.Add([pscustomobject]@{ Step='EnableVerified'; RebarValue=1; NativeStatuses=$enabledRead.NativeStatuses })
    } catch {
        $enableError = $_.Exception.Message
        $events.Add([pscustomobject]@{ Step='EnableFailed'; Message=$enableError })
    } finally {
        # A failed save can have an uncertain outcome. Always attempt the
        # disabled commit, even when the enable operation returned an error.
        try {
            $disabledWrite = Set-TaC9GpuBo7RebarProfileValue -NpiExecutable $NpiExecutable -Value 0
            $events.Add([pscustomobject]@{ Step='DisableSaved'; RebarValue=0; NativeStatuses=$disabledWrite.NativeStatuses })
            $final = Assert-TaC9GpuBo7ProfileApplied -NpiExecutable $NpiExecutable
            $events.Add([pscustomobject]@{ Step='DisableVerified'; RebarValue=0; NativeStatuses=$final.NativeStatuses })
        } catch {
            $disableError = $_.Exception.Message
            $events.Add([pscustomobject]@{ Step='DisableFailed'; Message=$disableError })
        }
    }
    if ($disableError) {
        $failure = [InvalidOperationException]::new('Black Ops 7 ReBAR refresh could not confirm the final Disabled setting. ' + $disableError)
        $failure.Data['NativeEvents'] = $events.ToArray()
        if ($enableError) { $failure.Data['EnableError'] = $enableError }
        throw $failure
    }
    if ($enableError) {
        $failure = [InvalidOperationException]::new('Black Ops 7 ReBAR is Disabled, but its refresh did not finish. ' + $enableError)
        $failure.Data['NativeEvents'] = $events.ToArray()
        throw $failure
    }
    $globalAfter = Read-TaC9GpuGlobalRebarState -NpiExecutable $NpiExecutable
    if ($globalAfter.RebarValue -ne $globalBefore.RebarValue -or
        $globalAfter.SettingLocation -ne $globalBefore.SettingLocation -or
        $globalAfter.IsCurrentPredefined -ne $globalBefore.IsCurrentPredefined) {
        throw 'The global ReBAR setting changed during the Black Ops 7 refresh. The Suite only wrote to the Black Ops 7 profile.'
    }
    [pscustomobject]@{
        Success=$true; Verified=$true; ProfileName=$final.ProfileName; SettingId=$final.SettingId; RebarValue=$final.RebarValue
        MappedApplications=$final.MappedApplications; RuntimeExecutableVerified=$false
        ChangedValues=@([uint32]1,[uint32]0); NativeEvents=$events.ToArray()
        GlobalUnchanged=$true; GlobalRebarBefore=$globalBefore.RebarValue; GlobalRebarAfter=$globalAfter.RebarValue
    }
}
