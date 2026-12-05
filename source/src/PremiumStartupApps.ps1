# Sign-in applications registered through Run and the two Startup folders.
# Only the approval flag is writable. Launch targets are display data.
function Get-TaC9StartupLocations {
    $runKey = 'SOFTWARE\Microsoft\Windows\CurrentVersion\Run'
    $locations = @(
        @{ hive='HKCU'; source='Run'; path="HKCU:\$runKey"; folder=$false }
        @{ hive='HKLM'; source='Run'; path="HKLM:\$runKey"; folder=$false }
        @{ hive='HKCU'; source='StartupFolder'; path=[Environment]::GetFolderPath('Startup'); folder=$true }
        @{ hive='HKLM'; source='StartupFolder'; path=[Environment]::GetFolderPath('CommonStartup'); folder=$true }
    )
    if ([Environment]::Is64BitOperatingSystem) {
        $locations += @{ hive='HKLM'; source='Run32'; path='HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Run'; folder=$false }
    }
    $locations
}

function Get-TaC9StartupEntryId {
    param($Location, [string]$Name, [string]$Identity)
    $value = $Location.hive + [char]0 + $Location.source + [char]0 + $Name + [char]0 + $Identity
    $sha = [Security.Cryptography.SHA256]::Create()
    try { [BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($value))).Replace('-','').ToLowerInvariant() }
    finally { $sha.Dispose() }
}

function Get-TaC9StartupApproval {
    param($Key, [string]$Name)
    if ($null -eq $Key -or $Key.GetValueNames() -notcontains $Name) { return $true }
    $data = $Key.GetValue($Name)
    if ($data -isnot [byte[]] -or $data.Length -ne 12) { return $null }
    switch ([BitConverter]::ToUInt32($data,0)) {
        2 { return $true }
        3 { return $false }
    }
    return $null
}

function Get-TaC9StartupApps {
    $items = New-Object 'System.Collections.Generic.List[object]'
    $warnings = New-Object 'System.Collections.Generic.List[string]'
    foreach ($location in Get-TaC9StartupLocations) {
        $approval = $null
        $source = $null
        try {
            if (-not $location.path -or -not (Test-Path -LiteralPath $location.path -ErrorAction Stop)) { continue }
            $entries = @()
            if ($location.folder) {
                $entries = @(Get-ChildItem -LiteralPath $location.path -File -Force -ErrorAction Stop |
                    Where-Object { $_.Name -notin @('desktop.ini','Thumbs.db') -and -not ($_.Attributes -band [IO.FileAttributes]::System) } |
                    ForEach-Object { [pscustomobject]@{ name=$_.Name; action=$_.FullName; identity=($_.FullName + '|' + $_.Length + '|' + $_.LastWriteTimeUtc.Ticks) } })
            } else {
                $source = Get-Item -LiteralPath $location.path -ErrorAction Stop
                $entries = @(foreach ($name in $source.GetValueNames()) {
                    if (-not $name -or $source.GetValueKind($name) -notin @('String','ExpandString')) { continue }
                    $action = [string]$source.GetValue($name,$null,[Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
                    if (-not [string]::IsNullOrWhiteSpace($action)) { [pscustomobject]@{ name=$name; action=$action; identity=$action } }
                })
            }
            $approvalPath = $location.hive + ':\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\' + $location.source
            if (Test-Path -LiteralPath $approvalPath -ErrorAction Stop) { $approval = Get-Item -LiteralPath $approvalPath -ErrorAction Stop }
            foreach ($entry in $entries) {
                $enabled = Get-TaC9StartupApproval $approval $entry.name
                $scope = if ($location.hive -eq 'HKCU') { 'Current user' } else { 'All users' }
                $state = if ($null -eq $enabled) { 'Windows managed' } elseif ($enabled) { 'Enabled' } else { 'Disabled' }
                $items.Add([pscustomobject]@{
                    id=(Get-TaC9StartupEntryId $location $entry.name $entry.identity); name=$entry.name
                    path=$location.path; action=$entry.action; scope=$scope; state=$state; enabled=$enabled
                    type=$(if ($location.folder) { 'Startup folder' } else { 'Registry' })
                    canChange=($null -ne $enabled); reason=$(if ($null -eq $enabled) { 'Windows uses a different approval format for this entry.' } else { '' })
                    source=$location.source; hive=$location.hive
                })
            }
        } catch { $warnings.Add(('Could not read {0}: {1}' -f $location.path,$_.Exception.Message)) }
        finally { if ($null -ne $approval) { $approval.Close() }; if ($null -ne $source) { $source.Close() } }
    }
    [pscustomobject]@{ items=@($items.ToArray() | Sort-Object name,scope,source); warnings=$warnings.ToArray() }
}

function Set-TaC9StartupApp {
    param([Parameter(Mandatory)][ValidatePattern('^[0-9a-f]{64}$')][string]$Id, [Parameter(Mandatory)][bool]$Enabled)
    $matchesById = @((Get-TaC9StartupApps).items | Where-Object { $_.id -ceq $Id })
    if ($matchesById.Count -ne 1) { throw 'The startup entry changed or is no longer available. Refresh the list.' }
    $item = $matchesById[0]
    if (-not $item.canChange) { throw $item.reason }
    $root = $null
    $key = $null
    try {
        $root = Get-Item -LiteralPath ($item.hive + ':\') -ErrorAction Stop
        $path = 'SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\' + $item.source
        $key = $root.OpenSubKey($path,$true)
        $current = Get-TaC9StartupApproval $key $item.name
        if ($null -eq $current) { throw 'The Windows approval state changed. Refresh the list.' }
        if ($current -ne $Enabled) {
            if ($null -eq $key) {
                $software = $root.OpenSubKey('SOFTWARE',$true)
                if ($null -eq $software) { throw 'Windows could not open the startup approval location.' }
                try { $key = $software.CreateSubKey($path.Substring('SOFTWARE\'.Length)) }
                finally { $software.Close() }
            }
            $bytes = New-Object 'byte[]' 12
            if ($Enabled) { $bytes[0] = 2 }
            else {
                $bytes[0] = 3
                [BitConverter]::GetBytes([DateTime]::UtcNow.ToFileTimeUtc()).CopyTo($bytes,4)
            }
            $key.SetValue($item.name,$bytes,[Microsoft.Win32.RegistryValueKind]::Binary)
        }
        if ((Get-TaC9StartupApproval $key $item.name) -ne $Enabled) { throw 'Windows did not confirm the startup setting.' }
    } finally { if ($null -ne $key) { $key.Close() }; if ($null -ne $root) { $root.Close() } }
    $verb = if ($Enabled) { 'enabled' } else { 'disabled' }
    [pscustomobject]@{ success=$true; id=$Id; enabled=$Enabled; message=($item.name + ' ' + $verb + ' at sign-in.') }
}
