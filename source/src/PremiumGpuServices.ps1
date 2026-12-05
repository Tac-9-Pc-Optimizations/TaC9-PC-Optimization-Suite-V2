function Get-TaC9GpuServiceInventory {
    $rows=@()
    foreach ($service in @(Get-CimInstance Win32_Service -ErrorAction Stop | Where-Object {$_.Name -like 'NV*' -or $_.DisplayName -like 'NVIDIA*'})) {
        if ($service.Name -ne 'NVDisplay.ContainerLocalSystem') { throw ('Recovery does not yet support the NVIDIA service '+$service.Name+'.') }
        if ($service.StartName -notin @('LocalSystem','NT AUTHORITY\LocalSystem') -or $service.State -notin @('Running','Stopped') -or $service.StartMode -notin @('Auto','Manual','Disabled')) { throw 'The NVIDIA service uses an unsupported account or state.' }
        $match=[regex]::Match($service.PathName,'^(?:"([^"]+\.exe)"|(.+?\.exe))(?:\s|$)','IgnoreCase')
        if (-not $match.Success) { throw 'The NVIDIA service executable could not be identified.' }
        $binary=if ($match.Groups[1].Success) { $match.Groups[1].Value } else { $match.Groups[2].Value }
        Assert-TaC9NvidiaInstallerSignature $binary
        $key=Get-ItemProperty -LiteralPath ('HKLM:\SYSTEM\CurrentControlSet\Services\'+$service.Name) -ErrorAction Stop
        $rows+=[pscustomobject]@{name=$service.Name;state=$service.State;startMode=$service.StartMode;startName=$service.StartName;pathName=$service.PathName;binary=$binary;binarySha256=(Get-FileHash -LiteralPath $binary -Algorithm SHA256).Hash;delayedAutoStart=$(if ($key.PSObject.Properties['DelayedAutoStart']) { [int]$key.DelayedAutoStart } else { $null })}
    }
    $rows
}

function Stop-TaC9GpuRecoveryServices {
    param([Parameter(Mandatory)][string]$BackupPath)
    Assert-TaC9GpuRollbackReady
    $integrity=Test-TaC9GpuBackupIntegrity $BackupPath
    if (-not $integrity.valid) { throw $integrity.reason }
    $checkpoint=Join-Path $BackupPath 'services-before-stop.json'
    if (Test-Path -LiteralPath $checkpoint) { throw 'An unfinished NVIDIA service stop must be recovered before trying again.' }
    $current=@(Get-TaC9GpuServiceInventory)
    Write-TaC9GpuBackupJson $checkpoint ([pscustomobject]@{schemaVersion=1;services=$current})
    try {
    foreach ($service in $current) {
        if ($service.state -eq 'Running') {
            Stop-Service -Name $service.name -ErrorAction Stop
            (Get-Service -Name $service.name).WaitForStatus([ServiceProcess.ServiceControllerStatus]::Stopped,[timespan]::FromSeconds(30))
        }
    }
    # Only the NVIDIA Control Panel application is closed. Its applied settings
    # were captured already; games, browsers and unrelated apps are untouched.
    foreach ($process in @(Get-Process -Name nvcplui -ErrorAction SilentlyContinue)) {
        if (-not $process.Path) { throw 'The Control Panel process identity could not be verified.' }
        Assert-TaC9NvidiaInstallerSignature $process.Path
        [void]$process.CloseMainWindow()
        if (-not $process.WaitForExit(10000)) { throw 'Close NVIDIA Control Panel before restoring its saved data.' }
    }
    } catch {
        $failure=$_.Exception.Message
        try { $null=Set-TaC9GpuServiceState -Services $current }
        catch { throw "NVIDIA service recovery needs attention. $failure Previous service state remains saved. $($_.Exception.Message)" }
        Remove-Item -LiteralPath $checkpoint -Force -ErrorAction Stop
        throw "GPU recovery stopped; the previous NVIDIA service state was restored. $failure"
    }
    [pscustomobject]@{servicesStopped=$true}
}

function Restore-TaC9GpuServiceState {
    param([Parameter(Mandatory)][string]$BackupPath)
    Assert-TaC9GpuRollbackReady
    $integrity=Test-TaC9GpuBackupIntegrity $BackupPath
    if (-not $integrity.valid) { throw $integrity.reason }
    $saved=Get-Content -LiteralPath (Join-Path $BackupPath 'payload\inventory.json') -Raw | ConvertFrom-Json
    if (-not $saved.PSObject.Properties['services']) { throw 'The original NVIDIA service state was not captured.' }
    Set-TaC9GpuServiceState -Services @($saved.services)
}

function Undo-TaC9GpuServiceStop {
    param([Parameter(Mandatory)][string]$BackupPath)
    Assert-TaC9GpuRollbackReady
    $ErrorActionPreference='Stop'
    $root=Split-Path ([IO.Path]::GetFullPath($BackupPath)) -Parent
    $lock=[IO.File]::Open((Join-Path $root 'capture.lock'),[IO.FileMode]::OpenOrCreate,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)
    try {
        $null=Assert-TaC9GpuRecoveryOwner $BackupPath
        $path=Join-Path $BackupPath 'services-before-stop.json'
        $saved=Get-Content -LiteralPath $path -Raw -ErrorAction Stop | ConvertFrom-Json
        if ($saved.schemaVersion -ne 1 -or -not $saved.PSObject.Properties['services']) { throw 'The previous NVIDIA service snapshot is invalid.' }
        $null=Set-TaC9GpuServiceState -Services @($saved.services)
        Remove-Item -LiteralPath $path -Force -ErrorAction Stop
        [pscustomobject]@{previousServicesRestored=$true;verified=$true}
    } finally { $lock.Dispose() }
}

function Set-TaC9GpuServiceState {
    param([AllowEmptyCollection()][Parameter(Mandatory)][object[]]$Services)
    Assert-TaC9GpuRollbackReady
    $ErrorActionPreference='Stop'
    $saved=[pscustomobject]@{services=$Services}
    $current=@(Get-TaC9GpuServiceInventory)
    if (@($saved.services).Count -ne $current.Count) { throw 'The NVIDIA service inventory does not match the original setup.' }
    if (@($Services | Select-Object -ExpandProperty name -Unique).Count -ne $Services.Count) { throw 'Duplicate NVIDIA service recovery records.' }
    foreach ($service in $saved.services) {
        if ($service.name -ne 'NVDisplay.ContainerLocalSystem') { throw 'Unsupported NVIDIA recovery service.' }
        if ($service.state -notin @('Running','Stopped') -or $service.startMode -notin @('Auto','Manual','Disabled') -or ($null -ne $service.delayedAutoStart -and $service.delayedAutoStart -notin @(0,1))) { throw 'Invalid saved NVIDIA service state.' }
        $match=@($current | Where-Object name -EQ $service.name)
        if ($match.Count -ne 1 -or $match[0].binarySha256 -cne $service.binarySha256 -or $match[0].pathName -ine $service.pathName -or $match[0].startName -ine $service.startName) { throw 'The exact original NVIDIA service executable and account must be restored first.' }
        $startType=switch ($service.startMode) { 'Auto' {'Automatic'} 'Manual' {'Manual'} 'Disabled' {'Disabled'} default {throw 'Invalid NVIDIA service startup mode.'} }
        if ($service.state -eq 'Running') {
            # A service may have been disabled after it was started. Recreate
            # that state by starting it first and then restoring Disabled.
            Set-Service -Name $service.name -StartupType Manual -ErrorAction Stop
            Start-Service -Name $service.name -ErrorAction Stop
            (Get-Service -Name $service.name).WaitForStatus([ServiceProcess.ServiceControllerStatus]::Running,[timespan]::FromSeconds(30))
        } else {
            Stop-Service -Name $service.name -ErrorAction Stop
            (Get-Service -Name $service.name).WaitForStatus([ServiceProcess.ServiceControllerStatus]::Stopped,[timespan]::FromSeconds(30))
        }
        Set-Service -Name $service.name -StartupType $startType -ErrorAction Stop
        $key='HKLM:\SYSTEM\CurrentControlSet\Services\'+$service.name
        if ($null -eq $service.delayedAutoStart) { Remove-ItemProperty -LiteralPath $key -Name DelayedAutoStart -ErrorAction SilentlyContinue }
        else { New-ItemProperty -LiteralPath $key -Name DelayedAutoStart -Value ([int]$service.delayedAutoStart) -PropertyType DWord -Force -ErrorAction Stop | Out-Null }
    }
    $after=@(Get-TaC9GpuServiceInventory | Sort-Object name)
    $expected=@($saved.services | Sort-Object name)
    if ((ConvertTo-Json -InputObject $after -Compress) -cne (ConvertTo-Json -InputObject $expected -Compress)) { throw 'The original NVIDIA service state did not verify.' }
    [pscustomobject]@{servicesRestored=$true;verified=$true}
}
