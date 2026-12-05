function Read-TaC9GpuProfileRecords {
    param([Parameter(Mandatory)][string]$Path,[switch]$Defaults)
    $profiles=[Collections.Generic.Dictionary[string,object]]::new([StringComparer]::Ordinal)
    $globals=[Collections.Generic.Dictionary[string,int]]::new([StringComparer]::Ordinal)
    $name=$null;$body=$null;$settingIds=$null
    foreach($line in [IO.File]::ReadAllLines($Path)) {
        $record=$line.TrimStart()
        if(-not $record.Trim().Length) {continue}
        if($record -match '^Profile "') {
            if($null -ne $name -or $profiles.ContainsKey($record)) {throw 'Invalid or duplicate NVIDIA profile.'}
            $name=$record;$body=[Collections.Generic.Dictionary[string,int]]::new([StringComparer]::Ordinal)
            $settingIds=[Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
        } elseif($record -eq 'EndProfile') {
            if($null -eq $name) {throw 'Unexpected NVIDIA profile terminator.'}
            $profiles.Add($name,$body);$name=$null
        } else {
            if($null -ne $name -and $record -match '^Setting(?:String|Binary)? (ID_0x[0-9a-fA-F]+) =') {
                $settingKey=$Matches[1]+':'+[string]($record -match 'UserSpecified=true')
                # NVAPI exports the predefined value and its user override as
                # separate records with the same setting ID.
                if(-not $settingIds.Add($settingKey)) {throw 'Duplicate NVIDIA setting in the same default/override scope.'}
            }
            $target=if($null -ne $name) {$body} else {$globals}
            if($target.ContainsKey($record)) {$target[$record]++} else {$target.Add($record,1)}
        }
    }
    $base=@($globals.Keys | Where-Object {$_ -match '^BaseProfile "'})
    $selected=@($globals.Keys | Where-Object {$_ -match '^SelectedGlobalProfile "'})
    if($null -ne $name -or -not $profiles.Count -or $base.Count -ne 1 -or
       (-not $Defaults -and ($selected.Count -ne 1 -or $globals.Count -ne 2)) -or
       ($Defaults -and ($selected.Count -gt 1 -or $globals.Count -ne (1+$selected.Count)))) {throw 'The NVIDIA profile export is incomplete.'}
    [pscustomobject]@{globals=$globals;profiles=$profiles}
}

function Test-TaC9InstalledProfileRecords {
    param([Parameter(Mandatory)][string]$ExpectedPath,[Parameter(Mandatory)][string]$ActualPath,[Parameter(Mandatory)][string]$DefaultsPath)
    $expected=Read-TaC9GpuProfileRecords $ExpectedPath
    $actual=Read-TaC9GpuProfileRecords $ActualPath
    $defaults=Read-TaC9GpuProfileRecords $DefaultsPath -Defaults
    foreach($key in $expected.globals.Keys) {
        if(-not $actual.globals.ContainsKey($key) -or $actual.globals[$key] -ne $expected.globals[$key]) {throw 'The selected NVIDIA global profile changed after restart.'}
    }
    if($actual.globals.Count -ne $expected.globals.Count) {throw 'Unexpected NVIDIA global profile metadata.'}
    foreach($name in $expected.profiles.Keys) {
        if(-not $actual.profiles.ContainsKey($name)) {throw 'An installed NVIDIA profile is missing after restart.'}
        foreach($record in $expected.profiles[$name].Keys) {
            if(-not $actual.profiles[$name].ContainsKey($record) -or $actual.profiles[$name][$record] -lt $expected.profiles[$name][$record]) {throw ('An installed NVIDIA profile setting changed after restart: '+$name)}
        }
    }
    $added=0
    foreach($name in $actual.profiles.Keys) {
        if(-not $expected.profiles.ContainsKey($name) -and -not $defaults.profiles.ContainsKey($name)) {throw 'An unexpected NVIDIA profile appeared after restart.'}
        foreach($record in $actual.profiles[$name].Keys) {
            $count=$actual.profiles[$name][$record]
            if($expected.profiles.ContainsKey($name) -and $expected.profiles[$name].ContainsKey($record)) {$count-=$expected.profiles[$name][$record]}
            if($count -le 0) {continue}
            if($record -match 'UserSpecified=true' -or -not $defaults.profiles.ContainsKey($name) -or
               -not $defaults.profiles[$name].ContainsKey($record) -or $defaults.profiles[$name][$record] -lt $count) {throw ('Unexpected NVIDIA profile data appeared after restart: '+$name)}
            $added+=$count
        }
    }
    [pscustomobject]@{verified=$true;predefinedRecordsAdded=$added}
}

function Export-TaC9GpuPredefinedProfiles {
    param([Parameter(Mandatory)][string]$NpiExecutable,[Parameter(Mandatory)][string]$Destination)
    if(Test-Path -LiteralPath $Destination) {throw 'The default-profile export already exists.'}
    $assembly=[Reflection.Assembly]::LoadFrom((Resolve-Path -LiteralPath $NpiExecutable).Path)
    $type=$assembly.GetType('nvidiaProfileInspector.Native.NVAPI2.NvapiDrsWrapper',$true)
    $flags=[Reflection.BindingFlags]'Public,Instance,Static'
    $instance=$type.GetProperty('Instance',$flags).GetValue($null,$null)
    $delegates=@{}
    # Never load DRS_SaveSettings. Defaults exist only in an isolated session;
    # SaveSettingsToFileEx writes the diagnostic file, not the live database.
    foreach($name in @('DRS_CreateSession','DRS_DestroySession','DRS_LoadSettings','DRS_RestoreAllDefaults','DRS_SaveSettingsToFileEx')) {
        $field=$type.GetField($name,$flags)
        if(-not $field) {throw ('Missing NVAPI function: '+$name)}
        $delegates[$name]=$field.GetValue($instance)
        if(-not $delegates[$name]) {throw ('Unavailable NVAPI function: '+$name)}
    }
    $session=[IntPtr]::Zero
    try {
        $arguments=[object[]]@([IntPtr]::Zero)
        $status=$delegates.DRS_CreateSession.DynamicInvoke($arguments);$session=$arguments[0]
        if([int]$status -ne 0 -or $session -eq [IntPtr]::Zero) {throw 'Cannot create the default-profile inspection session.'}
        foreach($name in @('DRS_LoadSettings','DRS_RestoreAllDefaults')) {
            $status=$delegates[$name].DynamicInvoke([object[]]@($session))
            if([int]$status -ne 0) {throw ('Default-profile inspection failed at '+$name)}
        }
        $status=$delegates.DRS_SaveSettingsToFileEx.DynamicInvoke([object[]]@($session,[Text.StringBuilder]::new($Destination)))
        if([int]$status -ne 0) {throw 'Cannot export the NVIDIA predefined profiles.'}
    } finally {if($session -ne [IntPtr]::Zero) {$null=$delegates.DRS_DestroySession.DynamicInvoke([object[]]@($session))}}
    $null=Read-TaC9GpuProfileRecords $Destination -Defaults
}
