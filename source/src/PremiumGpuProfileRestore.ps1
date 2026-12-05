function Get-TaC9GpuProfileContentFingerprint {
    param([Parameter(Mandatory)][string]$Path)
    # NVIDIA may reorder database entries when loading the saved raw files.
    # Preserve every exported value and its owning profile, including internal
    # flags, while ignoring only record order and blank formatting lines.
    $profiles=[Collections.Generic.Dictionary[string,object]]::new([StringComparer]::Ordinal)
    $globals=[Collections.Generic.List[string]]::new()
    $name=$null;$body=$null
    foreach ($line in [IO.File]::ReadAllLines($Path)) {
        $record=$line.TrimStart()
        if (-not $record.Trim().Length) { continue }
        if ($record -match '^Profile "') {
            if ($null -ne $name -or $profiles.ContainsKey($record)) { throw 'Invalid or duplicate NVIDIA profile record.' }
            $name=$record;$body=[Collections.Generic.List[string]]::new()
        } elseif ($record -eq 'EndProfile') {
            if ($null -eq $name) { throw 'Unexpected NVIDIA profile terminator.' }
            $profiles.Add($name,$body);$name=$null;$body=$null
        } elseif ($null -ne $name) { $body.Add($record) }
        else { $globals.Add($record) }
    }
    if ($null -ne $name -or $profiles.Count -eq 0 -or $globals.Count -ne 2 -or -not @($globals | Where-Object {$_ -match '^BaseProfile "'}).Count -or -not @($globals | Where-Object {$_ -match '^SelectedGlobalProfile "'}).Count) { throw 'The NVIDIA profile export is incomplete.' }
    $text=[Text.StringBuilder]::new()
    $globals.Sort([StringComparer]::Ordinal)
    foreach ($record in $globals) { [void]$text.Append($record.Length).Append(':').Append($record) }
    $names=[string[]]@($profiles.Keys);[array]::Sort($names,[StringComparer]::Ordinal)
    foreach ($key in $names) {
        [void]$text.Append($key.Length).Append(':').Append($key)
        $items=$profiles[$key];$items.Sort([StringComparer]::Ordinal)
        [void]$text.Append('[').Append($items.Count).Append(']')
        foreach ($record in $items) { [void]$text.Append($record.Length).Append(':').Append($record) }
    }
    $algorithm=[Security.Cryptography.SHA256]::Create()
    try { [BitConverter]::ToString($algorithm.ComputeHash([Text.Encoding]::UTF8.GetBytes($text.ToString()))).Replace('-','') }
    finally { $algorithm.Dispose() }
}

function Invoke-TaC9GpuProfileSessionRestore {
    param([Parameter(Mandatory)][string]$NpiExecutable,[Parameter(Mandatory)][string]$TextPath,[Parameter(Mandatory)][string]$ExpectedBinaryPath,[Parameter(Mandatory)][string]$PreviewPath)
    Assert-TaC9GpuRollbackReady
    # Live testing showed that text import can differ after DRS_SaveSettings
    # despite matching in an isolated session. It cannot provide exact rollback.
    throw 'Text-based profile rollback is disabled. Restore the saved NVIDIA database files instead.'
}

function Restore-TaC9GpuProfiles {
    param([Parameter(Mandatory)][string]$BackupPath,[Parameter(Mandatory)][string]$NpiExecutable)
    Assert-TaC9GpuRollbackReady
    $ErrorActionPreference='Stop'
    $root=Split-Path ([IO.Path]::GetFullPath($BackupPath)) -Parent
    $lock=[IO.File]::Open((Join-Path $root 'capture.lock'),[IO.FileMode]::OpenOrCreate,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)
    $temporary=$null
    try {
        if (@(Get-ChildItem -LiteralPath $BackupPath -Directory -Force -Filter 'profile-restore-*' -ErrorAction Stop).Count) { throw 'An unfinished profile restore must be recovered before trying again.' }
        $integrity=Test-TaC9GpuBackupIntegrity $BackupPath
        if (-not $integrity.valid) { throw $integrity.reason }
        $saved=Get-Content -LiteralPath (Join-Path $BackupPath 'payload\inventory.json') -Raw | ConvertFrom-Json
        $current=Get-TaC9GpuBackupInventory
        $expected=@($saved.gpu | Sort-Object PNPDeviceID | Select-Object PNPDeviceID,DriverVersion)
        $actual=@($current.gpu | Sort-Object PNPDeviceID | Select-Object PNPDeviceID,DriverVersion)
        if ((ConvertTo-Json -InputObject $expected -Compress) -cne (ConvertTo-Json -InputObject $actual -Compress)) { throw 'Restore the original GPU driver and hardware before restoring its profiles.' }
        # The application-data phase restores Drs before this process loads NPI.
        # Export for verification only; never import text or commit a DRS session.
        $temporary=Join-Path $BackupPath ('profile-verify-'+[guid]::NewGuid().ToString('N')+'.nvapi')
        Export-TaC9GpuBackupProfiles -NpiExecutable $NpiExecutable -Destination $temporary -TextDestination ($temporary+'.txt')
        if ((Get-TaC9GpuProfileContentFingerprint ($temporary+'.txt')) -cne (Get-TaC9GpuProfileContentFingerprint (Join-Path $BackupPath 'payload\profiles.txt'))) {
            throw 'Restore the saved NVIDIA database files before continuing. The live profiles were not changed by this verification.'
        }
        [pscustomobject]@{profilesRestored=$true;verified=$true;method='SavedDatabaseFiles';fullGpuRestore=$false}
    } finally {
        try { if ($temporary) { foreach ($file in @($temporary,($temporary+'.txt'))) { if (Test-Path -LiteralPath $file) { Remove-Item -LiteralPath $file -Force -ErrorAction Stop } } } }
        finally { $lock.Dispose() }
    }
}
