. "$PSScriptRoot\_Common.ps1"
Start-TaC9Log "31_Xanatos_WuMgr_Repair_SOLO"
Assert-Admin

$ErrorActionPreference = 'Stop'

function Merge-TaC9HiddenWindowsUpdatePage {
    $path = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer'
    if (-not (Test-Path -LiteralPath $path)) { New-Item -Path $path -Force | Out-Null }
    $registryKey = Get-Item -LiteralPath $path -ErrorAction Stop
    try {
        $current = [string]$registryKey.GetValue('SettingsPageVisibility', $null, [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
    } finally {
        $registryKey.Close()
    }

    if ([string]::IsNullOrWhiteSpace($current)) {
        $updated = 'hide:windowsupdate'
    } elseif ($current.StartsWith('hide:', [StringComparison]::OrdinalIgnoreCase)) {
        $pages = New-Object System.Collections.Generic.List[string]
        foreach ($page in @($current.Substring(5) -split ';')) {
            $clean = ([string]$page).Trim()
            if ($clean -and -not $pages.Contains($clean)) { [void]$pages.Add($clean) }
        }
        if (-not $pages.Contains('windowsupdate')) { [void]$pages.Add('windowsupdate') }
        $updated = 'hide:' + ($pages.ToArray() -join ';')
    } elseif ($current.StartsWith('showonly:', [StringComparison]::OrdinalIgnoreCase)) {
        $pages = @($current.Substring(9) -split ';' | Where-Object { $_ -and $_ -ne 'windowsupdate' })
        $updated = if ($pages.Count -gt 0) { 'showonly:' + ($pages -join ';') } else { 'hide:windowsupdate' }
    } else {
        $updated = 'hide:windowsupdate'
    }

    New-ItemProperty -LiteralPath $path -Name 'SettingsPageVisibility' -PropertyType String -Value $updated -Force | Out-Null
}

function Remove-TaC9WuMgrSystemDeny {
    param([string]$Name)

    $key = $null
    try {
        $rights = [Security.AccessControl.RegistryRights]::ReadPermissions -bor [Security.AccessControl.RegistryRights]::ChangePermissions
        $key = [Microsoft.Win32.Registry]::LocalMachine.OpenSubKey(
            "SYSTEM\CurrentControlSet\Services\$Name",
            [Microsoft.Win32.RegistryKeyPermissionCheck]::ReadWriteSubTree,
            $rights
        )
        if ($null -eq $key) {
            Write-Host "WARN: Optional service key is not present: $Name" -ForegroundColor Yellow
            return
        }

        $acl = $key.GetAccessControl([Security.AccessControl.AccessControlSections]::Access)
        $rules = $acl.GetAccessRules($true, $false, [Security.Principal.SecurityIdentifier])
        $removed = 0
        foreach ($rule in @($rules)) {
            if ($rule.IdentityReference.Value -eq 'S-1-5-18' -and $rule.AccessControlType -eq [Security.AccessControl.AccessControlType]::Deny) {
                [void]$acl.RemoveAccessRuleSpecific($rule)
                $removed++
            }
        }
        if ($removed -gt 0) { $key.SetAccessControl($acl) }
        Write-Host "ACL verified: $Name; SYSTEM deny rules removed: $removed" -ForegroundColor Green
    } finally {
        if ($null -ne $key) { $key.Dispose() }
    }
}

function Set-TaC9UpdateServiceStartup {
    param([string]$Name, [ValidateSet('auto','demand')][string]$Mode, [switch]$Required)

    if (-not (Get-Service -Name $Name -ErrorAction SilentlyContinue)) {
        if ($Required) { throw "Required Windows servicing service is missing: $Name" }
        Write-Host "WARN: Optional service is not installed: $Name" -ForegroundColor Yellow
        return
    }
    $result = @(& sc.exe config $Name start= $Mode 2>&1)
    $expected = if ($Mode -eq 'auto') { 2 } else { 3 }
    if ($LASTEXITCODE -ne 0) {
        New-ItemProperty -LiteralPath "HKLM:\SYSTEM\CurrentControlSet\Services\$Name" -Name Start -PropertyType DWord -Value $expected -Force | Out-Null
    }
    $actual = Get-ItemPropertyValue -LiteralPath "HKLM:\SYSTEM\CurrentControlSet\Services\$Name" -Name Start -ErrorAction Stop
    if ([int]$actual -ne $expected) { throw "Service startup read-back mismatch for $Name. Current=$actual Expected=$expected" }
    Write-Host "Verified startup: $Name=$Mode" -ForegroundColor Green
}

try {
    Write-Host '=== TaC9 Xanatos WuMgr + Windows Update Repair ===' -ForegroundColor Cyan
    Write-Host 'Automatic Windows Update will remain disabled. The Windows Update Settings page will remain hidden.' -ForegroundColor Yellow

    $wuPath = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate'
    $auPath = Join-Path $wuPath 'AU'
    if (-not (Test-Path -LiteralPath $auPath)) { New-Item -Path $auPath -Force | Out-Null }
    foreach ($entry in @(
        @{ Path=$auPath; Name='AUOptions' },
        @{ Path=$auPath; Name='UseWUServer' },
        @{ Path=$auPath; Name='AllowMUUpdateService' },
        @{ Path=$wuPath; Name='SetDisableUXWUAccess' },
        @{ Path=$wuPath; Name='DisableWindowsUpdateAccess' },
        @{ Path=$wuPath; Name='DoNotConnectToWindowsUpdateInternetLocations' },
        @{ Path=$wuPath; Name='WUServer' },
        @{ Path=$wuPath; Name='WUStatusServer' },
        @{ Path=$wuPath; Name='UpdateServiceUrlAlternate' },
        @{ Path=$wuPath; Name='TargetReleaseVersionInfo' },
        @{ Path=$wuPath; Name='TargetReleaseVersion' },
        @{ Path=$wuPath; Name='ProductVersion' }
    )) {
        Remove-ItemProperty -LiteralPath $entry.Path -Name $entry.Name -Force -ErrorAction SilentlyContinue
    }
    New-ItemProperty -LiteralPath $auPath -Name 'NoAutoUpdate' -PropertyType DWord -Value 1 -Force | Out-Null
    Merge-TaC9HiddenWindowsUpdatePage

    Remove-TaC9WuMgrSystemDeny -Name 'UsoSvc'
    Remove-TaC9WuMgrSystemDeny -Name 'WaaSMedicSvc'

    $servicePolicy = @(
        @{ Name='CryptSvc'; Mode='auto'; Required=$true },
        @{ Name='BITS'; Mode='demand'; Required=$true },
        @{ Name='wuauserv'; Mode='demand'; Required=$true },
        @{ Name='UsoSvc'; Mode='auto'; Required=$true },
        @{ Name='WaaSMedicSvc'; Mode='demand'; Required=$false },
        @{ Name='DoSvc'; Mode='demand'; Required=$false },
        @{ Name='InstallService'; Mode='demand'; Required=$false },
        @{ Name='TrustedInstaller'; Mode='demand'; Required=$true },
        @{ Name='msiserver'; Mode='demand'; Required=$true }
    )
    foreach ($item in $servicePolicy) {
        Set-TaC9UpdateServiceStartup -Name $item.Name -Mode $item.Mode -Required:([bool]$item.Required)
    }

    foreach ($name in @('CryptSvc','BITS','wuauserv','UsoSvc','DoSvc')) {
        if (Get-Service -Name $name -ErrorAction SilentlyContinue) {
            Start-Service -Name $name -ErrorAction SilentlyContinue
            Write-Host "Service start requested: $name" -ForegroundColor DarkCyan
        }
    }

    $session = $null
    $searcher = $null
    try {
        $session = New-Object -ComObject Microsoft.Update.Session
        $session.ClientApplicationID = 'TaC9 Xanatos WuMgr Repair'
        $searcher = $session.CreateUpdateSearcher()
        [void]$searcher.GetTotalHistoryCount()
        Write-Host 'Windows Update Agent COM check passed.' -ForegroundColor Green
    } finally {
        if ($null -ne $searcher) { [void][Runtime.InteropServices.Marshal]::FinalReleaseComObject($searcher) }
        if ($null -ne $session) { [void][Runtime.InteropServices.Marshal]::FinalReleaseComObject($session) }
    }

    $actualNoAutoUpdate = Get-ItemPropertyValue -LiteralPath $auPath -Name 'NoAutoUpdate' -ErrorAction Stop
    if ([int]$actualNoAutoUpdate -ne 1) { throw 'NoAutoUpdate read-back failed.' }
    Write-Host 'VERIFIED: Xanatos WuMgr servicing access is available; automatic updates remain disabled; Windows Update Settings remains hidden.' -ForegroundColor Green
} catch {
    Write-Host "ERROR: Xanatos WuMgr repair failed: $($_.Exception.Message)" -ForegroundColor Red
    exit 1
} finally {
    Stop-TaC9Log
}
