# Bulk Personal Settings owns its journal. The separate Windows Settings workspace
# keeps its own one-setting Undo receipts, even when a preset touches the same values.
function Get-TaC9RpsReferenceCatalog {
    param($Platform)
    $key=([string]$Platform.Build + '.' + [string]$Platform.Revision)
    if (!(Get-Variable -Name TaC9RpsPreferenceCatalog -Scope Script -ErrorAction SilentlyContinue) -or $script:TaC9RpsPreferenceCatalog.Build -ne $key) {
        $definitions=@(Get-TaC9PreferenceDefinitions $Platform)
        $byId=@{}
        foreach ($definition in $definitions) { $byId['preference-'+$definition.id]=$definition }
        $script:TaC9RpsPreferenceCatalog=[pscustomobject]@{Build=$key;Definitions=$definitions;ById=$byId}
    }
    return $script:TaC9RpsPreferenceCatalog
}

function Add-TaC9RpsReferencePreferences {
    param($Operations,$Warnings,[bool]$XboxCompatible=$false)
    $platform=Get-TaC9RpsPlatform
    if (!$platform.KnownWindows) { $Warnings.Add('Windows Settings reference skipped because the Windows client version could not be confirmed.'); return }
    $catalog=Get-TaC9RpsReferenceCatalog $platform
    $references=@($catalog.Definitions | Where-Object ownerChoice)
    $caps=Get-TaC9PreferenceCapabilities $platform @($references.gate)
    $replaced=@{}
    foreach ($def in $references) {
        # Respect this preference's capability/read checks even if an older
        # group included the same registry target using a different probe.
        foreach ($target in $def.targets) { $replaced[$target.path+'|'+$target.name]=$true }
        if ($XboxCompatible -and @($def.targets | Where-Object { Test-TaC9RpsXboxProtectedTarget $_ }).Count) { continue }
        $reason=$caps[$def.gate]
        if (!$reason -and !$def.recommendedChoice) { $reason='This Windows build does not offer the saved TaC9 choice.' }
        if ($reason) { $Warnings.Add(('Windows Settings - '+$def.name+': '+$reason)); continue }
        try {
            $original=@(Get-TaC9RpsTweakLiveTargets $def)
            for ($i=0;$i -lt $original.Count;$i++) {
                # Check that Windows supplied a usable original, including bit-field preferences.
                $null=Get-TaC9PreferenceDesired $def $def.targets[$i] $def.recommendedChoice $original[$i].original
            }
            $keyState=if ($def.id -eq 'classic-menu') { Get-TaC9ClassicMenuOriginalKeys }
            $operation=[pscustomobject]@{
                Id=('preference-'+$def.id); Type='ReferencePreference'; Label=('Windows Settings - '+$def.name)
                Choice=$def.recommendedChoice; Targets=$original; OriginalKeys=$keyState
            }
            if ($def.id -eq 'num-lock') { $operation | Add-Member -NotePropertyName originalNumLock -NotePropertyValue (Get-TaC9PreferenceNumLock) }
            if ($def.id -eq 'notifications') { $operation | Add-Member -NotePropertyName originalNotificationPermission -NotePropertyValue (Get-TaC9PreferenceNotifications) }
            $Operations.Add($operation)
        } catch { $Warnings.Add(('Windows Settings - '+$def.name+': '+$_.Exception.Message)) }
    }
    # Standalone registry entries for the same target would apply an older value.
    # Grouped operations (for example live mouse acceleration) still run first.
    for ($i=$Operations.Count-1;$i -ge 0;$i--) {
        $op=$Operations[$i]
        if ($op.Type -in @('Registry','GroupRegistry') -and $replaced.ContainsKey($op.Path+'|'+$op.Name)) { $Operations.RemoveAt($i) }
    }
}

function Assert-TaC9RpsReferencePreference {
    param($Operation,$Definition)
    if (!$Definition -or $Operation.Id -cne ('preference-'+$Definition.id) -or @($Operation.Targets).Count -ne $Definition.targets.Count) { throw 'Invalid Windows Settings reference record.' }
    if ($Operation.Choice -cne 'windows-default' -and ($Operation.Choice -isnot [string] -or !$Definition.targets[0].values.ContainsKey($Operation.Choice))) { throw 'Invalid Windows Settings reference choice.' }
    for ($i=0;$i -lt $Definition.targets.Count;$i++) {
        $expected=$Definition.targets[$i]
        $saved=$Operation.Targets[$i]
        if ($saved.path -ine $expected.path -or $saved.name -isnot [string] -or $saved.name -ine $expected.name) { throw 'Unexpected Windows Settings registry target.' }
        Assert-TaC9RpsRegistryState $saved.original
    }
    if ($Definition.id -eq 'classic-menu' -and ($Operation.OriginalKeys.clsid -isnot [bool] -or $Operation.OriginalKeys.inproc -isnot [bool])) { throw 'Missing original context-menu keys.' }
    if ($Operation.PSObject.Properties['originalNumLock'] -and ($Definition.id -ne 'num-lock' -or $Operation.originalNumLock -isnot [bool])) {throw 'Invalid original Num Lock state.'}
    if ($Operation.PSObject.Properties['originalNotificationPermission'] -and ($Definition.id -ne 'notifications' -or $Operation.originalNotificationPermission -isnot [bool])) {throw 'Invalid original notification permission.'}
}

function Set-TaC9RpsReferencePreference {
    param($Operation,[bool]$Restore)
    $catalog=Get-TaC9RpsReferenceCatalog (Get-TaC9RpsPlatform)
    $def=$catalog.ById[[string]$Operation.Id]
    Assert-TaC9RpsReferencePreference $Operation $def
    if (!$Restore -and (!$def.recommendedChoice -or $Operation.Choice -cne $def.recommendedChoice)) { throw 'The saved choice does not match the installed TaC9 reference.' }
    $live=@(Get-TaC9RpsTweakLiveTargets $def)
    $desired=@(for ($i=0;$i -lt $def.targets.Count;$i++) {
        if ($Restore) { $Operation.Targets[$i].original }
        else { Get-TaC9PreferenceDesired $def $def.targets[$i] $Operation.Choice $live[$i].original }
    })
    $changed=$false
    $verifyNotifications=$def.id -eq 'notifications' -and $null -ne $Operation.PSObject.Properties['originalNotificationPermission']
    if ($verifyNotifications) {
        $wanted=if ($Restore) {$Operation.originalNotificationPermission} else {$Operation.Choice -ceq 'on'}
        if ((Get-TaC9PreferenceNotifications) -ne $wanted) {
            Set-TaC9PreferenceNotifications -Enabled $wanted
            $live=@(Get-TaC9RpsTweakLiveTargets $def)
            $changed=$true
        }
    } elseif ($def.id -eq 'notifications' -and !$Restore) {
        throw 'Refresh the Personal Settings plan to capture the original notification permission.'
    }
    for ($i=0;$i -lt $def.targets.Count;$i++) {
        if (Test-TaC9RpsTweakStateEqual $live[$i].original $desired[$i]) { continue }
        $target=$def.targets[$i]
        Set-TaC9PreferenceRegistryValue $target $desired[$i]
        if (!(Test-TaC9RpsTweakStateEqual (Get-TaC9RpsRegistry $target.path $target.name) $desired[$i])) { throw ('Windows did not confirm '+$def.name+'.') }
        $changed=$true
    }
    if ($Restore -and $def.id -eq 'classic-menu' -and !$desired[0].Exists) { Remove-TaC9ClassicMenuCreatedKeys $Operation.OriginalKeys }
    if ($def.id -eq 'num-lock' -and $Operation.PSObject.Properties['originalNumLock']) {
        $sessionTarget=if ($Restore) {$Operation.originalNumLock} else {$Operation.Choice -ceq 'on'}
        Set-TaC9PreferenceNumLock $sessionTarget
    }
    if ($verifyNotifications -and (Get-TaC9PreferenceNotifications) -ne $wanted) {throw 'Windows did not confirm the requested notification permission. Check Settings > System > Notifications.'}
    [pscustomobject]@{Verified=$true;State='OK';RestartRequired=($changed -and $def.effect -eq 'Restart Windows to apply this setting.')}
}
