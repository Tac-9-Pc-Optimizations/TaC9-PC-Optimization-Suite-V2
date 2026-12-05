function Test-TaC9GpuProfileRestorePreview {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$BackupPath,[Parameter(Mandatory)][string]$NpiExecutable,[Parameter(Mandatory)][string]$WorkingDirectory,[ValidateSet('Binary','Text')][string]$Format='Text')
    $integrity=Test-TaC9GpuBackupIntegrity -BackupPath $BackupPath
    if (-not $integrity.valid) { throw $integrity.reason }
    $profile=Join-Path $BackupPath 'payload\profiles.nvapi'
    $temporary=Join-Path ([IO.Path]::GetFullPath($WorkingDirectory)) ([guid]::NewGuid().ToString('N'))
    [void](New-Item -ItemType Directory -Path $temporary -Force -ErrorAction Stop)
    $before=Join-Path $temporary 'live-before.nvapi'
    $after=Join-Path $temporary 'live-after.nvapi'
    $preview=Join-Path $temporary 'preview.nvapi'
    $previewText=Join-Path $temporary 'preview.txt'
    $session=[IntPtr]::Zero
    $delegates=@{}
    try {
        Export-TaC9GpuBackupProfiles -NpiExecutable $NpiExecutable -Destination $before -TextDestination ($before+'.txt')
        $assembly=[Reflection.Assembly]::LoadFrom((Resolve-Path -LiteralPath $NpiExecutable -ErrorAction Stop).Path)
        $type=$assembly.GetType('nvidiaProfileInspector.Native.NVAPI2.NvapiDrsWrapper',$true)
        $flags=[Reflection.BindingFlags]::Public -bor [Reflection.BindingFlags]::Instance
        $instance=$type.GetProperty('Instance',([Reflection.BindingFlags]::Public -bor [Reflection.BindingFlags]::Static)).GetValue($null,$null)
        # SaveSettings (the live commit operation) is deliberately not loaded.
        foreach ($name in @('DRS_CreateSession','DRS_DestroySession','DRS_LoadSettings','DRS_RestoreAllDefaults','DRS_LoadSettingsFromFile','DRS_LoadSettingsFromFileEx','DRS_SaveSettingsToFile','DRS_SaveSettingsToFileEx')) {
            $field=$type.GetField($name,$flags)
            if (-not $field) { throw "NVAPI recovery function is missing: $name" }
            $delegates[$name]=$field.GetValue($instance)
            if (-not $delegates[$name]) { throw "NVAPI recovery function is unavailable: $name" }
        }
        $arguments=[object[]]@([IntPtr]::Zero)
        $status=$delegates.DRS_CreateSession.DynamicInvoke($arguments)
        $session=[IntPtr]$arguments[0]
        if ([int]$status -ne 0 -or $session -eq [IntPtr]::Zero) { throw 'NVAPI recovery session could not be created.' }
        foreach ($name in @('DRS_LoadSettings','DRS_RestoreAllDefaults')) {
            $status=$delegates[$name].DynamicInvoke([object[]]@($session))
            if ([int]$status -ne 0) { throw "$name failed with status $status." }
        }
        $importPath=if ($Format -eq 'Text') { Join-Path $BackupPath 'payload\profiles.txt' } else { $profile }
        $importMethod=if ($Format -eq 'Text') { 'DRS_LoadSettingsFromFileEx' } else { 'DRS_LoadSettingsFromFile' }
        $status=$delegates[$importMethod].DynamicInvoke([object[]]@($session,[Text.StringBuilder]::new($importPath)))
        if ([int]$status -ne 0) { throw "The saved NVIDIA profiles could not be loaded: $status" }
        $status=$delegates.DRS_SaveSettingsToFile.DynamicInvoke([object[]]@($session,[Text.StringBuilder]::new($preview)))
        if ([int]$status -ne 0) { throw "The recovery preview could not be exported: $status" }
        $status=$delegates.DRS_SaveSettingsToFileEx.DynamicInvoke([object[]]@($session,[Text.StringBuilder]::new($previewText)))
        if ([int]$status -ne 0) { throw "The recovery text preview could not be exported: $status" }
        $status=$delegates.DRS_DestroySession.DynamicInvoke([object[]]@($session))
        $session=[IntPtr]::Zero
        if ([int]$status -ne 0) { throw 'NVAPI recovery preview session did not close successfully.' }
        Export-TaC9GpuBackupProfiles -NpiExecutable $NpiExecutable -Destination $after -TextDestination ($after+'.txt')
        $originalHash=(Get-FileHash -LiteralPath $profile -Algorithm SHA256).Hash
        $previewHash=(Get-FileHash -LiteralPath $preview -Algorithm SHA256).Hash
        $savedText=Join-Path $BackupPath 'payload\profiles.txt'
        # NVAPI can reorder records without changing a profile. Compare every
        # exported setting within its owning profile; retain binary hashes only
        # as diagnostics. This preview never commits changes to the live DRS.
        $savedFingerprint=Get-TaC9GpuProfileContentFingerprint $savedText
        $beforeFingerprint=Get-TaC9GpuProfileContentFingerprint ($before+'.txt')
        $afterFingerprint=Get-TaC9GpuProfileContentFingerprint ($after+'.txt')
        $previewFingerprint=Get-TaC9GpuProfileContentFingerprint $previewText
        $unchanged=$beforeFingerprint -ceq $afterFingerprint
        $liveMatchesBackup=$beforeFingerprint -ceq $savedFingerprint
        $textMatches=$savedFingerprint -ceq $previewFingerprint
        $differenceCount=if (Test-Path -LiteralPath $savedText) { @(Compare-Object ([IO.File]::ReadAllLines($savedText)) ([IO.File]::ReadAllLines($previewText))).Count } else { -1 }
        [pscustomobject]@{format=$Format;previewMatchesBackup=$textMatches;textMatchesBackup=$textMatches;textLineDifferences=$differenceCount;liveProfilesUnchanged=$unchanged;liveMatchesBackup=$liveMatchesBackup;binaryPreviewMatchesBackup=($originalHash -ceq $previewHash);originalHash=$originalHash;previewHash=$previewHash;committed=$false;canRestore=$false}
    } finally {
        if ($session -ne [IntPtr]::Zero -and $delegates.DRS_DestroySession) { [void]$delegates.DRS_DestroySession.DynamicInvoke([object[]]@($session)) }
        # Fixed generated files only; do not recursively delete a supplied path.
        foreach ($file in @($before,($before+'.txt'),$after,($after+'.txt'),$preview,$previewText)) { if (Test-Path -LiteralPath $file -PathType Leaf) { Remove-Item -LiteralPath $file -Force -ErrorAction Stop } }
        if (Test-Path -LiteralPath $temporary) { Remove-Item -LiteralPath $temporary -ErrorAction Stop }
    }
}
