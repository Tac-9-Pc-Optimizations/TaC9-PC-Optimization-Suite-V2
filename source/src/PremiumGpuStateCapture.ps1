function Get-TaC9GpuStateDirectories {
    param([Parameter(Mandatory)][string]$Root)
    $pending=[Collections.Generic.Queue[IO.DirectoryInfo]]::new()
    $pending.Enqueue([IO.DirectoryInfo]::new($Root))
    $prefix=$Root.TrimEnd('\')+'\'
    ''
    while ($pending.Count) {
        foreach ($directory in $pending.Dequeue().EnumerateDirectories()) {
            if ($directory.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'Linked NVIDIA data folders are unsupported.' }
            $directory.FullName.Substring($prefix.Length)
            $pending.Enqueue($directory)
        }
    }
}

function Get-TaC9GpuStatePermissions {
    param([Parameter(Mandatory)][string]$Root,[Parameter(Mandatory)]$Files,[Parameter(Mandatory)]$Directories)
    $section=[Security.AccessControl.AccessControlSections]::Access -bor [Security.AccessControl.AccessControlSections]::Owner -bor [Security.AccessControl.AccessControlSections]::Group
    foreach ($entry in @(@($Directories | ForEach-Object {[pscustomobject]@{path=$_;directory=$true}})+@($Files | ForEach-Object {[pscustomobject]@{path=$_.path;directory=$false}}))) {
        $path=if ($entry.path) { $Root.TrimEnd('\')+'\'+$entry.path } else { $Root }
        $item=if ($entry.directory) { [IO.DirectoryInfo]::new($path) } else { [IO.FileInfo]::new($path) }
        if ($item.Attributes -band [IO.FileAttributes]::Encrypted) { throw 'Encrypted NVIDIA data requires additional recovery support.' }
        $security=if ($PSVersionTable.PSEdition -eq 'Desktop') { $item.GetAccessControl($section) } else { [IO.FileSystemAclExtensions]::GetAccessControl($item,$section) }
        [pscustomobject]@{path=$entry.path;directory=$entry.directory;sddl=$security.GetSecurityDescriptorSddlForm($section)}
    }
}

function Copy-TaC9GpuStateFolder {
    param([Parameter(Mandatory)][string]$Source,[Parameter(Mandatory)][string]$Destination)
    if (-not [IO.Directory]::Exists($Source)) { return [pscustomobject]@{exists=$false;files=0} }
    $before=@(Get-TaC9GpuBackupFiles -Root $Source | Sort-Object path)
    $directories=@(Get-TaC9GpuStateDirectories $Source | Sort-Object)
    $permissions=@(Get-TaC9GpuStatePermissions -Root $Source -Files $before -Directories $directories)
    [void](New-Item -ItemType Directory -Path $Destination -Force -ErrorAction Stop)
    foreach ($directory in $directories) { if ($directory) { [void][IO.Directory]::CreateDirectory((Join-Path $Destination $directory)) } }
    foreach ($file in $before) {
        $target = Join-Path $Destination $file.path
        [void](New-Item -ItemType Directory -Path (Split-Path $target -Parent) -Force -ErrorAction Stop)
        $inputStream=[IO.File]::Open(($Source.TrimEnd('\')+'\'+$file.path),[IO.FileMode]::Open,[IO.FileAccess]::Read,([IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete))
        try {
            $outputStream=[IO.File]::Open($target,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
            try { $inputStream.CopyTo($outputStream);$outputStream.Flush($true) } finally { $outputStream.Dispose() }
        } finally { $inputStream.Dispose() }
    }
    $after=@(Get-TaC9GpuBackupFiles -Root $Source | Sort-Object path)
    $copied=@(Get-TaC9GpuBackupFiles -Root $Destination | Sort-Object path)
    $expected=ConvertTo-Json -InputObject $before -Compress
    if ($expected -cne (ConvertTo-Json -InputObject $after -Compress) -or $expected -cne (ConvertTo-Json -InputObject $copied -Compress)) {
        $differences=@(Compare-Object $before $copied -Property path,bytes,sha256 | Select-Object -First 3)
        throw ("NVIDIA data capture mismatch: $Source; source=$($before.Count), copy=$($copied.Count); " + ($differences | ConvertTo-Json -Compress))
    }
    $afterDirectories=@(Get-TaC9GpuStateDirectories $Source | Sort-Object)
    if ((ConvertTo-Json -InputObject $directories -Compress) -cne (ConvertTo-Json -InputObject $afterDirectories -Compress)) { throw 'NVIDIA folder structure changed during capture.' }
    [pscustomobject]@{exists=$true;files=$copied.Count;directories=$directories;permissions=$permissions}
}

function Get-TaC9GpuRegistryTree {
    param([Parameter(Mandatory)][Microsoft.Win32.RegistryHive]$Hive,[Parameter(Mandatory)][string]$SubKey)
    $base=[Microsoft.Win32.RegistryKey]::OpenBaseKey($Hive,[Microsoft.Win32.RegistryView]::Registry64)
    try {
        $root=$base.OpenSubKey($SubKey,$false)
        if (-not $root) { return [pscustomobject]@{hive=[string]$Hive;path=$SubKey;exists=$false;keys=@()} }
        $root.Dispose()
        $pending=[Collections.Generic.Queue[string]]::new()
        $pending.Enqueue('')
        $records=[Collections.Generic.List[object]]::new()
        while ($pending.Count) {
            $relative=$pending.Dequeue()
            $path=if ($relative) { $SubKey+'\'+$relative } else { $SubKey }
            $key=$base.OpenSubKey($path,$false)
            if (-not $key) { throw 'Registry state changed during capture.' }
            try {
                $values=@(foreach ($name in @($key.GetValueNames() | Sort-Object)) {
                    $kind=$key.GetValueKind($name)
                    $value=$key.GetValue($name,$null,[Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
                    [pscustomobject]@{name=$name;kind=[string]$kind;value=$value}
                })
                $records.Add([pscustomobject]@{path=$relative;values=$values})
                foreach ($child in @($key.GetSubKeyNames() | Sort-Object)) { $pending.Enqueue($(if ($relative) { $relative+'\'+$child } else { $child })) }
            } finally { $key.Dispose() }
        }
        [pscustomobject]@{hive=[string]$Hive;path=$SubKey;exists=$true;keys=@($records)}
    } finally { $base.Dispose() }
}

function Export-TaC9GpuApplicationState {
    param([Parameter(Mandatory)][string]$Destination)
    # Do not create or delete Windows shadow copies. Stable shared reads avoid
    # a Volsnap retention side effect observed with temporary snapshots.
    $scopes=@(
        @{id='common-nvidia';path=(Join-Path $env:ProgramData 'NVIDIA Corporation')},
        @{id='local-nvidia';path=(Join-Path $env:LOCALAPPDATA 'NVIDIA Corporation')},
        @{id='roaming-nvidia';path=(Join-Path $env:APPDATA 'NVIDIA Corporation')}
    )
    $packagesRoot=Join-Path $env:LOCALAPPDATA 'Packages'
    foreach ($package in @(Get-ChildItem -LiteralPath $packagesRoot -Directory -Force -ErrorAction Stop | Where-Object Name -Like 'NVIDIACorp.*')) {
        $scopes+=@{id=('store-'+$package.Name);path=$package.FullName}
    }
    $rows=@()
    foreach ($scope in $scopes) {
        $absolute=[IO.Path]::GetFullPath($scope.path)
        if ($absolute -notmatch '^[A-Za-z]:\\') { throw 'GPU app data on network paths is not supported.' }
        $copy=Copy-TaC9GpuStateFolder -Source $absolute -Destination (Join-Path $Destination $scope.id)
        if ((Test-Path -LiteralPath $absolute -PathType Container) -and -not $copy.exists) { throw 'An existing NVIDIA data folder was not readable.' }
        $rows+=[pscustomobject]@{id=$scope.id;source=$absolute;exists=$copy.exists;files=$copy.files;directories=@($copy.directories);permissions=@($copy.permissions)}
    }
    $registry=@(
        @{hive='LocalMachine';path='SOFTWARE\NVIDIA Corporation'},
        @{hive='LocalMachine';path='SOFTWARE\WOW6432Node\NVIDIA Corporation'},
        @{hive='CurrentUser';path='SOFTWARE\NVIDIA Corporation'},
        @{hive='LocalMachine';path='SYSTEM\CurrentControlSet\Services\nvlddmkm'}
    )
    $trees=@(foreach ($scope in $registry) { Get-TaC9GpuRegistryTree -Hive $scope.hive -SubKey $scope.path })
    $recheck=@(foreach ($scope in $registry) { Get-TaC9GpuRegistryTree -Hive $scope.hive -SubKey $scope.path })
    if (($trees | ConvertTo-Json -Depth 16 -Compress) -cne ($recheck | ConvertTo-Json -Depth 16 -Compress)) { throw 'NVIDIA registry settings changed during capture.' }
    [void](New-Item -ItemType Directory -Path $Destination -Force)
    Write-TaC9GpuBackupJson (Join-Path $Destination 'state.json') ([pscustomobject]@{schemaVersion=1;folders=$rows;registry=$trees;consistency='Shared reads with identical source hashes before and after copying; changes or locked files fail the capture. No Windows snapshots are used. Application recovery has not been verified.';coverage='Current user NVIDIA data and selected machine settings; installers and other user profiles are not included in this state section.';canRestore=$false})
}

function Export-TaC9GpuDisplayState {
    param([Parameter(Mandatory)][string]$Destination)
    Initialize-TaC9NvidiaDisplayTuner
    $result=[TaC9.Gpu.NvidiaDisplayTuner]::Capture($Destination)
    $nativeState=[TaC9.Gpu.NvidiaDisplayTuner]::CaptureRecoveryState()
    [TaC9.Gpu.NvidiaDisplayTuner]::ValidateRecoveryState($nativeState)
    Write-TaC9GpuBackupJson (Join-Path $Destination 'native-display-state.json') ([pscustomobject]@{schemaVersion=1;displays=@($nativeState);canRestore=$false})
    $monitors=@(Get-CimInstance -Namespace root\wmi -ClassName WmiMonitorID -ErrorAction Stop | Select-Object InstanceName,Active,ManufacturerName,ProductCodeID,SerialNumberID,UserFriendlyName)
    Write-TaC9GpuBackupJson (Join-Path $Destination 'capture.json') ([pscustomobject]@{schemaVersion=1;monitors=$monitors;warnings=@($result.Warnings);displayCount=$result.Displays.Count;canRestore=$false})
}
