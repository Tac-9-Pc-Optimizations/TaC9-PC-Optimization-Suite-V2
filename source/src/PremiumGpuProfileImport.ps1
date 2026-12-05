# Shared NVIDIA text importer. Staging installs this function into the GPU engine.
# Loading this source only declares a function; it does not apply settings.

function Invoke-TaC9NvidiaTextProfileImport {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory=$true)][string]$NpiExecutable,
        [Parameter(Mandatory=$true)][string]$ProfilePath,
        [switch]$ProfileOnly
    )

    if (-not [Environment]::Is64BitProcess) {
        throw "The NVIDIA profile importer must run in a 64-bit process."
    }
    if (-not (Test-Path -LiteralPath $NpiExecutable -PathType Leaf)) {
        throw "NVIDIA Profile Inspector is missing: $NpiExecutable"
    }
    if (-not (Test-Path -LiteralPath $ProfilePath -PathType Leaf)) {
        throw "The TaC9 NVIDIA profile is missing: $ProfilePath"
    }
    if ([IO.Path]::GetExtension($ProfilePath) -ine '.txt') {
        throw "The TaC9 full-driver profile must be an NVIDIA .txt profile export."
    }

    $profileHeader = ((Get-Content -LiteralPath $ProfilePath -TotalCount 8 -ErrorAction Stop) -join "`n")
    if ($profileHeader -notmatch '(?m)^BaseProfile\s+"' -or $profileHeader -notmatch '(?m)^SelectedGlobalProfile\s+"') {
        throw "The selected file is not a valid NVIDIA full-driver profile export."
    }

    $resolvedExe = (Resolve-Path -LiteralPath $NpiExecutable -ErrorAction Stop).Path
    $resolvedProfile = (Resolve-Path -LiteralPath $ProfilePath -ErrorAction Stop).Path
    # Standalone Apply must import the exact approved export, with no hardware
    # selector rewrite or additional setting mutation. Driver workflows keep
    # their established portable import unless this explicit switch is set.
    $portableProfiles = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    $portableText = $null
    if (-not $ProfileOnly) {
        # The full export may contain the exporting PC's OpenGL GPU identity.
        # Keep the approved file intact and omit that hardware-specific selector
        # from the import. The shared finalizer selects this PC's physical GPU;
        # if it cannot, the driver default must remain usable.
        $portableText = [Text.StringBuilder]::new()
        $profileName = $null
        foreach ($line in [regex]::Split([IO.File]::ReadAllText($resolvedProfile), '(?<=\n)')) {
            $record = $line.Trim()
            if ($record -match '^Profile "(.*)"(?:\s+UserSpecified=true)?$') { $profileName = $Matches[1] }
            if ($record -match '(?i)^SettingString\s+ID_0x20d0f3e6\s*=') {
                if ($null -eq $profileName) { throw 'The OpenGL GPU selector is outside an NVIDIA profile.' }
                [void]$portableProfiles.Add($profileName)
                continue
            }
            [void]$portableText.Append($line)
            if ($record -eq 'EndProfile') { $profileName = $null }
        }
    }
    $assembly = [Reflection.Assembly]::LoadFrom($resolvedExe)
    $wrapperType = $assembly.GetType('nvidiaProfileInspector.Native.NVAPI2.NvapiDrsWrapper', $true)
    $flags = [Reflection.BindingFlags]::Public -bor [Reflection.BindingFlags]::Instance
    $instance = $wrapperType.GetProperty('Instance', ([Reflection.BindingFlags]::Public -bor [Reflection.BindingFlags]::Static)).GetValue($null, $null)

    $createDelegate = $wrapperType.GetField('DRS_CreateSession', $flags).GetValue($instance)
    $destroyDelegate = $wrapperType.GetField('DRS_DestroySession', $flags).GetValue($instance)
    $saveDelegate = $wrapperType.GetField('DRS_SaveSettings', $flags).GetValue($instance)
    $loadDelegate = $wrapperType.GetField('DRS_LoadSettingsFromFileEx', $flags).GetValue($instance)
    $loadOperation = 'DRS_LoadSettingsFromFileEx'
    if ($null -eq $loadDelegate) {
        $loadDelegate = $wrapperType.GetField('DRS_LoadSettingsFromFile', $flags).GetValue($instance)
        $loadOperation = 'DRS_LoadSettingsFromFile'
    }
    if ($null -eq $createDelegate -or $null -eq $destroyDelegate -or $null -eq $saveDelegate -or $null -eq $loadDelegate) {
        throw "The bundled NVIDIA Profile Inspector does not expose the required NVAPI import functions."
    }
    $findProfileDelegate = $null
    $deleteSettingDelegate = $null
    if ($portableProfiles.Count -gt 0) {
        $findProfileField = $wrapperType.GetField('DRS_FindProfileByName', $flags)
        $deleteSettingField = $wrapperType.GetField('DRS_DeleteProfileSetting', $flags)
        if ($null -ne $findProfileField) { $findProfileDelegate = $findProfileField.GetValue($instance) }
        if ($null -ne $deleteSettingField) { $deleteSettingDelegate = $deleteSettingField.GetValue($instance) }
        if ($null -eq $findProfileDelegate -or $null -eq $deleteSettingDelegate) {
            throw 'NVIDIA Profile Inspector cannot reset the exported OpenGL GPU selector safely.'
        }
    }

    $session = [IntPtr]::Zero
    $destroyStatus = $null
    $temporaryProfile = $null
    try {
        $importProfile = $resolvedProfile
        if ($portableProfiles.Count -gt 0) {
            $temporaryProfile = [IO.Path]::Combine([IO.Path]::GetTempPath(), ('TaC9-Npi-Import-' + [guid]::NewGuid().ToString('N') + '.txt'))
            [IO.File]::WriteAllText($temporaryProfile, $portableText.ToString(), [Text.Encoding]::Unicode)
            $importProfile = $temporaryProfile
        }
        $createArgs = [object[]]@([IntPtr]::Zero)
        $createStatus = $createDelegate.DynamicInvoke($createArgs)
        $session = [IntPtr]$createArgs[0]
        if ([int]$createStatus -ne 0 -or $session -eq [IntPtr]::Zero) {
            throw "DRS_CreateSession failed with NVAPI status $([int]$createStatus) ($createStatus)."
        }

        $profileBuilder = [Text.StringBuilder]::new($importProfile)
        $loadStatus = $loadDelegate.DynamicInvoke([object[]]@($session, $profileBuilder))
        if ([int]$loadStatus -ne 0) {
            throw "$loadOperation failed with NVAPI status $([int]$loadStatus) ($loadStatus)."
        }

        foreach ($portableProfileName in $portableProfiles) {
            $findArgs = [object[]]@($session, [Text.StringBuilder]::new($portableProfileName), [IntPtr]::Zero)
            $findStatus = $findProfileDelegate.DynamicInvoke($findArgs)
            $profileHandle = [IntPtr]$findArgs[2]
            if ([int]$findStatus -ne 0 -or $profileHandle -eq [IntPtr]::Zero) {
                throw "The imported OpenGL profile could not be resolved (NVAPI status $findStatus)."
            }
            # Removing the override returns only this setting to its predefined
            # value. Do not reset the profile or assume the file load replaced
            # an existing device-specific override. -160 means already absent.
            $deleteStatus = $deleteSettingDelegate.DynamicInvoke([object[]]@($session, $profileHandle, [uint32]0x20D0F3E6))
            if ([int]$deleteStatus -notin @(0, -160)) {
                throw "The exported OpenGL GPU selector could not be reset (NVAPI status $deleteStatus)."
            }
        }

        $saveStatus = $saveDelegate.DynamicInvoke([object[]]@($session))
        if ([int]$saveStatus -ne 0) {
            throw "DRS_SaveSettings failed with NVAPI status $([int]$saveStatus) ($saveStatus)."
        }
    } finally {
        if ($session -ne [IntPtr]::Zero) {
            try { $destroyStatus = $destroyDelegate.DynamicInvoke([object[]]@($session)) } catch {}
        }
        if ($temporaryProfile -and [IO.File]::Exists($temporaryProfile)) {
            [IO.File]::Delete($temporaryProfile)
        }
    }

    if ($null -ne $destroyStatus -and [int]$destroyStatus -ne 0) {
        throw "The NVIDIA profile was saved, but DRS_DestroySession returned NVAPI status $([int]$destroyStatus) ($destroyStatus)."
    }

    return [pscustomobject]@{
        Success = $true
        Profile = $resolvedProfile
        ImportOperation = $loadOperation
        PortableOpenGlProfiles = $portableProfiles.Count
        NpiVersion = [Diagnostics.FileVersionInfo]::GetVersionInfo($resolvedExe).ProductVersion
    }
}
