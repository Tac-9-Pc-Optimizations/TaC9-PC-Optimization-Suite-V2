function ConvertTo-TaC9GpuRegistryValue {
    param([Parameter(Mandatory)]$Record)
    switch ([string]$Record.kind) {
        'String' { [string]$Record.value }
        'ExpandString' { [string]$Record.value }
        'DWord' { [int]$Record.value }
        'QWord' { [long]$Record.value }
        'Binary' { ,([byte[]]$Record.value) }
        'None' { ,([byte[]]$Record.value) }
        'MultiString' { ,([string[]]$Record.value) }
        default { throw 'Unsupported NVIDIA registry value type.' }
    }
}

function Get-TaC9GpuRegistrySubtree {
    param([Parameter(Mandatory)]$Tree,[Parameter(Mandatory)][string]$RelativeRoot)
    $keys=@(foreach ($key in $Tree.keys) {
        if ($key.path -ieq $RelativeRoot) { [pscustomobject]@{path='';values=@($key.values)} }
        elseif ($key.path.StartsWith($RelativeRoot+'\',[StringComparison]::OrdinalIgnoreCase)) {
            [pscustomobject]@{path=$key.path.Substring($RelativeRoot.Length+1);values=@($key.values)}
        }
    })
    [pscustomobject]@{hive=$Tree.hive;path=($Tree.path+'\'+$RelativeRoot);exists=($Tree.exists -and $keys.Count -gt 0);keys=$keys}
}

function Get-TaC9GpuRestorableRegistrySnapshot {
    param([Parameter(Mandatory)]$Tree)
    $copy=$Tree | ConvertTo-Json -Depth 32 | ConvertFrom-Json
    if ($copy.hive -eq 'LocalMachine' -and $copy.path -eq 'SYSTEM\CurrentControlSet\Services\nvlddmkm') {
        if (-not $copy.exists) { throw 'The installed NVIDIA driver service cannot be removed by settings recovery.' }
        # State/Enum/Video are generated driver and device state. Display modes
        # are restored through NVAPI, not by rewriting those runtime bindings.
        $copy.keys=@($copy.keys | Where-Object {$_.path -notmatch '^(State|Enum|Video)(\\|$)'})
    }
    $copy
}

function Assert-TaC9GpuRegistrySnapshot {
    param([Parameter(Mandatory)]$Tree)
    $allowed=@{
        'CurrentUser'=@('SOFTWARE\NVIDIA Corporation')
        'LocalMachine'=@('SOFTWARE\NVIDIA Corporation\Global','SOFTWARE\WOW6432Node\NVIDIA Corporation\Global','SYSTEM\CurrentControlSet\Services\nvlddmkm')
    }
    if (-not $allowed.ContainsKey([string]$Tree.hive) -or [string]$Tree.path -notin $allowed[[string]$Tree.hive]) { throw 'Registry restore is outside the supported NVIDIA settings scope.' }
    $seen=@{}
    foreach ($key in $Tree.keys) {
        if ($key.path -match '^\\|/|(^|\\)\.\.(\\|$)' -or $seen.ContainsKey([string]$key.path)) { throw 'Invalid or duplicated NVIDIA registry key.' }
        $seen[[string]$key.path]=$true
        $values=@{}
        foreach ($value in $key.values) {
            if ($values.ContainsKey([string]$value.name)) { throw 'Duplicate NVIDIA registry value.' }
            $values[[string]$value.name]=$true
            $null=ConvertTo-TaC9GpuRegistryValue $value
        }
    }
    if ($Tree.exists -and -not $seen.ContainsKey('')) { throw 'The saved NVIDIA registry root is missing.' }
    if (-not $Tree.exists -and @($Tree.keys).Count) { throw 'An absent registry root contains inconsistent records.' }
}

function Set-TaC9GpuRegistrySnapshot {
    param([Parameter(Mandatory)]$Tree)
    Assert-TaC9GpuRollbackReady
    $Tree=Get-TaC9GpuRestorableRegistrySnapshot $Tree
    Assert-TaC9GpuRegistrySnapshot $Tree
    $base=[Microsoft.Win32.RegistryKey]::OpenBaseKey([Microsoft.Win32.RegistryHive]([string]$Tree.hive),[Microsoft.Win32.RegistryView]::Registry64)
    try {
        if (-not $Tree.exists) { $base.DeleteSubKeyTree([string]$Tree.path,$false);return }
        $wanted=@{}
        foreach ($savedKey in @($Tree.keys | Sort-Object {$_.path.Length})) {
            $wanted[[string]$savedKey.path]=$true
            $path=if ($savedKey.path) { $Tree.path+'\'+$savedKey.path } else { $Tree.path }
            $key=$base.CreateSubKey($path,$true)
            if (-not $key) { throw 'A saved NVIDIA registry key could not be opened for restoration.' }
            try {
                $names=@{}
                foreach ($value in $savedKey.values) {
                    $names[[string]$value.name]=$true
                    $kind=[Microsoft.Win32.RegistryValueKind]([string]$value.kind)
                    $data=ConvertTo-TaC9GpuRegistryValue $value
                    $key.SetValue([string]$value.name,$data,$kind)
                }
                foreach ($name in $key.GetValueNames()) { if (-not $names.ContainsKey($name)) { $key.DeleteValue($name,$false) } }
            } finally { $key.Dispose() }
        }
        $current=Get-TaC9GpuRestorableRegistrySnapshot (Get-TaC9GpuRegistryTree -Hive $Tree.hive -SubKey $Tree.path)
        foreach ($key in @($current.keys | Sort-Object {$_.path.Length} -Descending)) {
            if ($key.path -and -not $wanted.ContainsKey([string]$key.path)) { $base.DeleteSubKeyTree(($Tree.path+'\'+$key.path),$false) }
        }
    } finally { $base.Dispose() }
}

function Get-TaC9GpuRegistryFingerprint {
    param([Parameter(Mandatory)]$Tree)
    $Tree=Get-TaC9GpuRestorableRegistrySnapshot $Tree
    $keys=@(foreach ($key in @($Tree.keys | Sort-Object path)) {
        [pscustomobject]@{path=([string]$key.path).ToLowerInvariant();values=@($key.values | Sort-Object name | Select-Object name,kind,value)}
    })
    [pscustomobject]@{exists=[bool]$Tree.exists;keys=$keys} | ConvertTo-Json -Depth 12 -Compress
}

function Convert-TaC9GpuMonitorRegistry {
    param([Parameter(Mandatory)]$Tree,[Parameter(Mandatory)]$SavedDisplays,[Parameter(Mandatory)]$CurrentDisplays)
    # Driver reinstalls can assign different NVIDIA IDs to the same monitors.
    # Match physical monitor interfaces, then rewrite only the device segment.
    $map=@{};$identities=@{};$currentIds=@{}
    if (@($SavedDisplays).Count -ne @($CurrentDisplays).Count) { throw 'The connected monitors differ from the backup.' }
    foreach ($display in $SavedDisplays) {
        $identity=[string]$display.MonitorInterface
        if (-not $identity -or $identities.ContainsKey($identity) -or -not $display.NvidiaLuid) { throw 'Saved monitor identity is missing or duplicated.' }
        $identities[$identity]=$true
        $current=@($CurrentDisplays | Where-Object MonitorInterface -IEQ $identity)
        if ($current.Count -ne 1 -or -not $current[0].NvidiaLuid) { throw 'A saved monitor could not be matched to its current NVIDIA ID.' }
        $oldId=[string]$display.NvidiaLuid;$newId=[string]$current[0].NvidiaLuid
        if ($map.ContainsKey($oldId) -or $currentIds.ContainsKey($newId)) { throw 'NVIDIA monitor IDs are ambiguous.' }
        $map[$oldId]=$newId;$currentIds[$newId]=$true
    }
    $copy=$Tree | ConvertTo-Json -Depth 32 | ConvertFrom-Json
    if ($copy.hive -eq 'CurrentUser') {
        foreach ($key in $copy.keys) {
            if ($key.path -match '^Global\\NVTweak\\Devices\\([^\\]+)(.*)$') {
                $device=$Matches[1];$suffix=$Matches[2]
                if ($device -notmatch '^(\d+)-0$' -or -not $map.ContainsKey($Matches[1])) { throw 'The backup contains NVIDIA settings for an unmatched display.' }
                $key.path='Global\NVTweak\Devices\'+$map[$Matches[1]]+'-0'+$suffix
            }
        }
    }
    Assert-TaC9GpuRegistrySnapshot $copy
    $copy
}

function Restore-TaC9GpuRegistrySettings {
    param([Parameter(Mandatory)][string]$BackupPath)
    Assert-TaC9GpuRollbackReady
    $root=Split-Path ([IO.Path]::GetFullPath($BackupPath)) -Parent
    $lock=[IO.File]::Open((Join-Path $root 'capture.lock'),[IO.FileMode]::OpenOrCreate,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)
    try { Invoke-TaC9GpuRegistryRestoreCore -BackupPath $BackupPath } finally { $lock.Dispose() }
}

function Undo-TaC9GpuRegistrySettings {
    param([Parameter(Mandatory)][string]$BackupPath)
    Assert-TaC9GpuRollbackReady
    $ErrorActionPreference='Stop'
    $root=Split-Path ([IO.Path]::GetFullPath($BackupPath)) -Parent
    $lock=[IO.File]::Open((Join-Path $root 'capture.lock'),[IO.FileMode]::OpenOrCreate,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)
    try {
        $null=Assert-TaC9GpuRecoveryOwner $BackupPath
        $path=Join-Path $BackupPath 'registry-before-restore.json'
        $saved=Get-Content -LiteralPath $path -Raw -ErrorAction Stop | ConvertFrom-Json
        if ($saved.schemaVersion -ne 1 -or @($saved.trees).Count -ne 4 -or @($saved.trees | ForEach-Object {$_.hive+'\'+$_.path} | Sort-Object -Unique).Count -ne 4) { throw 'The immediate previous registry snapshot is incomplete.' }
        foreach ($tree in $saved.trees) { Assert-TaC9GpuRegistrySnapshot $tree }
        foreach ($tree in $saved.trees) {
            Set-TaC9GpuRegistrySnapshot $tree
            $actual=Get-TaC9GpuRegistryTree -Hive $tree.hive -SubKey $tree.path
            if ((Get-TaC9GpuRegistryFingerprint $actual) -cne (Get-TaC9GpuRegistryFingerprint $tree)) { throw 'Previous registry settings did not verify; the recovery snapshot was preserved.' }
        }
        Remove-Item -LiteralPath $path -Force -ErrorAction Stop
        [pscustomobject]@{previousRegistryRestored=$true;verified=$true}
    } finally { $lock.Dispose() }
}

function Invoke-TaC9GpuRegistryRestoreCore {
    param([Parameter(Mandatory)][string]$BackupPath)
    Assert-TaC9GpuRollbackReady
    $ErrorActionPreference='Stop'
    $emergency=Join-Path $BackupPath 'registry-before-restore.json'
    if (Test-Path -LiteralPath $emergency) { throw 'An unfinished registry restore must be recovered before trying again.' }
    $integrity=Test-TaC9GpuBackupIntegrity $BackupPath
    if (-not $integrity.valid) { throw $integrity.reason }
    $state=Get-Content -LiteralPath (Join-Path $BackupPath 'payload\application-state\state.json') -Raw | ConvertFrom-Json
    $trees=@(foreach ($tree in $state.registry) {
        if ($tree.hive -eq 'CurrentUser') { $tree }
        elseif ($tree.path -in @('SOFTWARE\NVIDIA Corporation','SOFTWARE\WOW6432Node\NVIDIA Corporation')) { Get-TaC9GpuRegistrySubtree $tree 'Global' }
        elseif ($tree.path -eq 'SYSTEM\CurrentControlSet\Services\nvlddmkm') { $tree }
        else { throw 'Unsupported registry capture scope.' }
    })
    if ($trees.Count -ne 4 -or @($trees | ForEach-Object {$_.hive+'\'+$_.path} | Sort-Object -Unique).Count -ne 4) { throw 'The complete supported NVIDIA registry capture is missing.' }
    foreach ($tree in $trees) { Assert-TaC9GpuRegistrySnapshot $tree }
    $displayState=Get-Content -LiteralPath (Join-Path $BackupPath 'payload\display-state\native-display-state.json') -Raw | ConvertFrom-Json
    Initialize-TaC9NvidiaDisplayTuner
    $currentDisplays=@([TaC9.Gpu.NvidiaDisplayTuner]::CaptureRecoveryState())
    $trees=@(foreach ($tree in $trees) { Convert-TaC9GpuMonitorRegistry -Tree $tree -SavedDisplays $displayState.displays -CurrentDisplays $currentDisplays })
    # Do not restore a stale service path over a newly installed driver binding.
    $service=@($trees | Where-Object path -EQ 'SYSTEM\CurrentControlSet\Services\nvlddmkm')[0]
    $imagePath=@(@($service.keys | Where-Object path -EQ '')[0].values | Where-Object name -EQ 'ImagePath')[0].value
    $currentService=Get-TaC9GpuRegistryTree -Hive LocalMachine -SubKey $service.path
    $currentImagePath=@(@($currentService.keys | Where-Object path -EQ '')[0].values | Where-Object name -EQ 'ImagePath')[0].value
    if (-not $imagePath -or $imagePath -ine $currentImagePath) { throw 'The original driver service path must be restored before its registry settings.' }
    $before=@(foreach ($tree in $trees) { Get-TaC9GpuRegistryTree -Hive $tree.hive -SubKey $tree.path })
    Write-TaC9GpuBackupJson $emergency ([pscustomobject]@{schemaVersion=1;trees=$before})
    try {
        foreach ($tree in $trees) {
            Set-TaC9GpuRegistrySnapshot $tree
            $actual=Get-TaC9GpuRegistryTree -Hive $tree.hive -SubKey $tree.path
            if ((Get-TaC9GpuRegistryFingerprint $actual) -cne (Get-TaC9GpuRegistryFingerprint $tree)) { throw 'NVIDIA registry restoration did not verify.' }
        }
    } catch {
        $failure=$_.Exception.Message
        try {
            foreach ($tree in $before) {
                Set-TaC9GpuRegistrySnapshot $tree
                $actual=Get-TaC9GpuRegistryTree -Hive $tree.hive -SubKey $tree.path
                if ((Get-TaC9GpuRegistryFingerprint $actual) -cne (Get-TaC9GpuRegistryFingerprint $tree)) { throw 'Previous registry settings did not verify.' }
            }
        } catch { throw "Registry recovery needs attention. $failure The immediate previous values remain saved at $emergency. $($_.Exception.Message)" }
        Remove-Item -LiteralPath $emergency -Force
        throw "Registry restore failed; the immediate previous values were recovered. $failure"
    }
    Remove-Item -LiteralPath $emergency -Force
    [pscustomobject]@{registrySettingsRestored=$true;verified=$true;fullGpuRestore=$false}
}
