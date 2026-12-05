function Get-TaC9GpuDriverRestorePlan {
    param([Parameter(Mandatory)][string]$BackupPath)
    $integrity=Test-TaC9GpuBackupIntegrity $BackupPath
    if (-not $integrity.valid) { throw $integrity.reason }
    $saved=Get-Content -LiteralPath (Join-Path $BackupPath 'payload\inventory.json') -Raw | ConvertFrom-Json
    $rows=@()
    foreach ($device in $saved.devices) {
        $package=@($saved.driverPackages | Where-Object Driver -EQ $device.InfName)
        if ($package.Count -ne 1 -or $package[0].Driver -notmatch '^oem[0-9]+\.inf$') { throw 'The original device package is missing or ambiguous.' }
        $infName=[IO.Path]::GetFileName($package[0].OriginalFileName)
        if ($infName -notmatch '^[a-zA-Z0-9_.-]+\.inf$') { throw 'Invalid original INF name.' }
        $folder=Join-Path $BackupPath ('payload\drivers\'+$package[0].Driver)
        $inf=Join-Path $folder $infName
        $text=[IO.File]::ReadAllText($inf)
        $version=[regex]::Match($text,'(?im)^\s*DriverVer\s*=\s*[^,]+,\s*([0-9.]+)\s*$')
        if (-not $version.Success -or $version.Groups[1].Value -ne $device.DriverVersion) { throw 'The exported driver has a different version from the saved device.' }
        $catalogs=@([regex]::Matches($text,'(?im)^\s*CatalogFile(?:\.[a-zA-Z0-9_.]+)?\s*=\s*([a-zA-Z0-9_.-]+\.cat)\s*$') | ForEach-Object {$_.Groups[1].Value} | Sort-Object -Unique)
        if (-not $catalogs.Count) { throw 'The exported driver has no catalog.' }
        foreach ($catalog in $catalogs) {
            $signature=Get-AuthenticodeSignature -LiteralPath (Join-Path $folder $catalog)
            if ($signature.Status -ne 'Valid') { throw 'The exported driver catalog is no longer trusted by Windows.' }
        }
        $hardwareIds=@((Get-PnpDeviceProperty -InstanceId $device.DeviceID -KeyName 'DEVPKEY_Device_HardwareIds' -ErrorAction Stop).Data)
        $hardwareId=@($hardwareIds | Where-Object { $_ -match '^(PCI\\VEN_10DE&DEV_[0-9A-F]{4}|HDAUDIO\\FUNC_01&VEN_10DE&DEV_[0-9A-F]{4})' } | Select-Object -First 1)
        $compatibleIds=@((Get-PnpDeviceProperty -InstanceId $device.DeviceID -KeyName 'DEVPKEY_Device_CompatibleIds' -ErrorAction Stop).Data)
        $infMatches=@(@($hardwareIds+$compatibleIds) | Where-Object { $_ -match '^(PCI\\VEN_10DE&DEV_[0-9A-F]{4}|HDAUDIO\\FUNC_01&VEN_10DE&DEV_[0-9A-F]{4})' -and [regex]::IsMatch($text,([regex]::Escape($_)+'(?=\s|$)'),'IgnoreCase') })
        # An INF can bind a generic compatible ID. The install call still uses
        # the most specific hardware ID so it cannot target unrelated models.
        if ($hardwareId.Count -ne 1 -or -not $infMatches.Count) { throw 'The connected device could not be matched to the original driver INF.' }
        $rows+=[pscustomobject]@{deviceId=$device.DeviceID;hardwareId=$hardwareId[0];version=$device.DriverVersion;infPath=$inf;infSha256=(Get-FileHash -LiteralPath $inf -Algorithm SHA256).Hash}
    }
    if (-not $rows.Count) { throw 'No original driver devices were found.' }
    [pscustomobject]@{devices=$rows;canRestore=$false;hardwareMatched=$true}
}

function Initialize-TaC9GpuDriverRestoreApi {
    if ('TaC9.Gpu.OriginalDriverInstaller' -as [type]) { return }
    Add-Type -TypeDefinition @'
using System;
using System.ComponentModel;
using System.Runtime.InteropServices;
namespace TaC9.Gpu {
    public static class OriginalDriverInstaller {
        [DllImport("newdev.dll", CharSet=CharSet.Unicode, SetLastError=true, ExactSpelling=true)]
        [return: MarshalAs(UnmanagedType.Bool)]
        private static extern bool UpdateDriverForPlugAndPlayDevicesW(IntPtr parent, string hardwareId, string infPath, uint flags, [MarshalAs(UnmanagedType.Bool)] out bool reboot);
        public static bool Install(string hardwareId, string infPath) {
            bool reboot;
            // FORCE permits restoration of an older version. NONINTERACTIVE
            // prevents an unattended restore from hiding an installer prompt.
            if (!UpdateDriverForPlugAndPlayDevicesW(IntPtr.Zero, hardwareId, infPath, 5, out reboot))
                throw new Win32Exception(Marshal.GetLastWin32Error());
            return reboot;
        }
    }
}
'@
}

function Restore-TaC9OriginalGpuDrivers {
    param([Parameter(Mandatory)][string]$BackupPath)
    Assert-TaC9GpuRollbackReady
    $ErrorActionPreference='Stop'
    $root=Split-Path ([IO.Path]::GetFullPath($BackupPath)) -Parent
    $lock=[IO.File]::Open((Join-Path $root 'capture.lock'),[IO.FileMode]::OpenOrCreate,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)
    try {
        $plan=Get-TaC9GpuDriverRestorePlan $BackupPath
        Initialize-TaC9GpuDriverRestoreApi
        $journal=[ordered]@{schemaVersion=1;backupId=[IO.Path]::GetFileName($BackupPath);stage='RestoringOriginalDrivers';startedUtc=[datetime]::UtcNow.ToString('o');devices=@();rebootRequired=$false;verified=$false}
        $journalPath=Join-Path $BackupPath 'driver-restore.json'
        Write-TaC9GpuBackupJson $journalPath $journal
        foreach ($device in $plan.devices) {
            $reboot=[TaC9.Gpu.OriginalDriverInstaller]::Install($device.hardwareId,$device.infPath)
            $journal.rebootRequired=$journal.rebootRequired -or $reboot
            $journal.devices+=@([pscustomobject]@{deviceId=$device.deviceId;requestedVersion=$device.version;rebootRequired=$reboot})
            Write-TaC9GpuBackupJson $journalPath $journal
        }
        if ($journal.rebootRequired) {
            $journal.stage='AwaitingRestart'
            Write-TaC9GpuBackupJson $journalPath $journal
            return [pscustomobject]@{driverRestored=$false;rebootRequired=$true;verified=$false}
        }
        $current=Get-TaC9GpuBackupInventory
        foreach ($device in $plan.devices) {
            $bound=@($current.devices | Where-Object DeviceID -EQ $device.deviceId)
            if ($bound.Count -ne 1 -or $bound[0].DriverVersion -ne $device.version) { throw 'The original driver version did not become active.' }
            $package=@($current.driverPackages | Where-Object Driver -EQ $bound[0].InfName)
            if ($package.Count -ne 1 -or (Get-FileHash -LiteralPath $package[0].OriginalFileName -Algorithm SHA256).Hash -cne $device.infSha256) { throw 'Windows did not activate the exact original driver package.' }
        }
        $journal.stage='OriginalDriversVerified';$journal.verified=$true
        Write-TaC9GpuBackupJson $journalPath $journal
        [pscustomobject]@{driverRestored=$true;rebootRequired=$false;verified=$true}
    } finally { $lock.Dispose() }
}
