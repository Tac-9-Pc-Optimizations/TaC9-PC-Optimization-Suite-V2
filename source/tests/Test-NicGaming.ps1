[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '..\src\PremiumNicGaming.ps1')

function Assert-True($Condition, [string]$Message) {
    if (!$Condition) { throw $Message }
    $script:checks++
}
function Assert-Rejected([scriptblock]$Action, [string]$Message) {
    $rejected=$false
    try { $response=& $Action; $rejected=$null -ne $response -and $response.success -eq $false }
    catch { $rejected=$true }
    Assert-True $rejected $Message
}
function New-Adapter([int]$Index,[string]$Name,[string]$Provider,[string]$Type) {
    $virtual=$Type -eq 'Virtual'
    $wifi=$Type -eq 'Wi-Fi'
    $medium=if ($wifi) { 'Native 802.11' } else { '802.3' }
    $device=if ($virtual) { 'ROOT\VIRTUAL\'+$Index } else { 'PCI\VEN_1234&DEV_1234\'+$Index }
    [pscustomobject]@{
        InterfaceGuid=[guid]::NewGuid(); Name=$Name; InterfaceAlias=$Name; ifIndex=$Index; InterfaceIndex=$Index
        InterfaceDescription=($Provider+' test adapter'); DriverDescription=($Provider+' test adapter')
        PnPDeviceID=$device; DriverProvider=$Provider; DriverVersionString='11.13.37.1'; DriverVersion='11.13.37.1'
        HardwareInterface=!$virtual; Virtual=$virtual; Hidden=$false; Status='Up'; MediaConnectionState='Connected'
        LinkSpeed='1 Gbps'; TransmitLinkSpeed=1000000000; ReceiveLinkSpeed=1000000000
        MediaType=$medium; PhysicalMediaType=$medium; NdisPhysicalMedium=$(if ($wifi) { 9 } else { 14 }); InterfaceType=$(if ($wifi) { 71 } else { 6 })
    }
}
function New-Property($Adapter,[string]$Keyword,[string]$Value,[string[]]$Allowed) {
    [pscustomobject]@{
        Name=$Adapter.Name; InterfaceDescription=$Adapter.InterfaceDescription
        InstanceID=('{'+$Adapter.InterfaceGuid.ToString()+'}::'+$Keyword)
        RegistryKeyword=$Keyword; RegistryValue=[string[]]@($Value); ValidRegistryValues=$Allowed
        DisplayName='Localized label'; DisplayValue=('localized '+$Value)
        ValidDisplayValues=@($Allowed | ForEach-Object { 'localized '+$_ })
    }
}
function Get-TestProperty($Adapter,[string]$Keyword) {
    @($script:properties[$Adapter.InterfaceGuid.ToString()] | Where-Object RegistryKeyword -ceq $Keyword)[0]
}
function Test-Value($Adapter,[string]$Keyword,[string]$Value) {
    $property=Get-TestProperty $Adapter $Keyword
    return $null -ne $property -and $property.RegistryValue.Count -eq 1 -and $property.RegistryValue[0] -ceq $Value
}
function Get-Row($Adapter) {
    @((Get-TaC9NicGamingCatalog).items | Where-Object { $_.id -eq $Adapter.InterfaceGuid.ToString() })[0]
}
function Set-Fixture($Adapter,[string]$Keyword,[string]$Value) {
    (Get-TestProperty $Adapter $Keyword).RegistryValue=[string[]]@($Value)
}

$script:checks=0
$script:adapters=@((New-Adapter 1 'LAN [1]' 'Intel' 'Ethernet'),(New-Adapter 2 'LAN 1' 'Realtek' 'Ethernet'),
    (New-Adapter 3 'Wireless' 'Wireless vendor' 'Wi-Fi'),(New-Adapter 4 'Virtual switch' 'Virtual vendor' 'Virtual'))
$lan,$second,$wifi,$virtual=$script:adapters
$script:properties=@{}
foreach ($adapter in $script:adapters) {
    $script:properties[$adapter.InterfaceGuid.ToString()]=@(
        (New-Property $adapter '*RSS' '0' @('0','1'))
        (New-Property $adapter '*SpeedDuplex' '6' @('0','3','6'))
        (New-Property $adapter '*InterruptModeration' '1' @('0','1'))
        (New-Property $adapter '*EEE' '1' @('0','1'))
        (New-Property $adapter 'VendorQueueProfile' '2' @('0','1','2')))
}
# A recognized keyword with no supported target, missing metadata, or an
# unrepresentable current value must not be offered for writing.
(Get-TestProperty $second '*RSS').ValidRegistryValues=[string[]]@('0')
(Get-TestProperty $second '*SpeedDuplex').ValidRegistryValues=[string[]]@()
Set-Fixture $second '*InterruptModeration' '7'

$script:writes=New-Object Collections.Generic.List[string]
$script:restarts=New-Object Collections.Generic.List[string]
$script:failKeyword=''
$script:ignoreKeyword=''
$script:restartFailure=$false
$script:revertAfterRestart=$false
$script:inventoryFailure=''
$fixtureLeaf='TaC9-Nic-Fixture-'+[guid]::NewGuid().ToString('N')
$fixtureKey='HKCU:\Software\'+$fixtureLeaf
function Get-TaC9NicGamingStorePath { $fixtureKey }
function Get-NetAdapter { [CmdletBinding()]param(); $script:adapters }
function Get-NetAdapterAdvancedProperty {
    [CmdletBinding()]param([string]$Name,[switch]$AllProperties)
    if (!$AllProperties) { throw 'The driver inventory did not request advertised properties' }
    $selected=@($script:adapters | Where-Object { $_.Name -like $Name })
    if ($selected.Count -ne 1 -or $Name -cne [Management.Automation.WildcardPattern]::Escape($selected[0].Name)) {
        throw 'The driver inventory did not select a literal NIC alias'
    }
    if ($script:inventoryFailure -eq 'none') { throw 'Simulated inventory error' }
    if ($script:inventoryFailure -eq 'partial') {
        $script:properties[$selected[0].InterfaceGuid.ToString()][0]
        throw 'Simulated partial inventory error'
    }
    $script:properties[$selected[0].InterfaceGuid.ToString()]
    # An unexpected record from another adapter must be rejected by the reader.
    $foreign=New-Property $selected[0] '*RSS' '0' @('0','1')
    $foreign.InterfaceDescription='Different simulated driver'
    $foreign
    $wrongGuid=New-Property $selected[0] '*RSS' '0' @('0','1')
    $wrongGuid.InstanceID='{00000000-0000-0000-0000-000000000001}::*RSS'
    $wrongGuid
}
function Set-NetAdapterAdvancedProperty {
    [CmdletBinding(SupportsShouldProcess=$true)]
    param($InputObject,[string[]]$RegistryValue,[switch]$NoRestart)
    if (!$NoRestart -or $RegistryValue.Count -ne 1) { throw 'Refusing a property write without batched restart semantics' }
    $adapter=@($script:adapters | Where-Object { $script:properties[$_.InterfaceGuid.ToString()] -contains $InputObject })[0]
    if (!$adapter -or $InputObject.Name -cne $adapter.Name) { throw 'The driver write did not use the selected adapter property instance' }
    $key=[string]$InputObject.RegistryKeyword
    $script:writes.Add($adapter.InterfaceGuid.ToString()+'/'+$key+'/'+$RegistryValue[0])
    $record=Read-TaC9NicGamingReceipt $adapter.InterfaceGuid.ToString()
    if (!$record) { throw 'A property write preceded its recovery record' }
    if ($key -eq $script:failKeyword) { throw 'Simulated NIC driver refusal' }
    if ($key -ne $script:ignoreKeyword) { Set-Fixture $adapter $key $RegistryValue[0] }
}
function Restart-NetAdapter {
    [CmdletBinding(SupportsShouldProcess=$true)]param($InputObject)
    if ($script:adapters -notcontains $InputObject) { throw 'Restart did not use the selected adapter instance' }
    $script:restarts.Add($InputObject.InterfaceGuid.ToString())
    if ($script:restartFailure) { throw 'Simulated adapter restart failure' }
    if ($script:revertAfterRestart) { Set-Fixture $InputObject '*RSS' '0' }
}
# Guard additional network operations that do not belong to this tool.
function Set-NetAdapter { throw 'Unexpected real adapter write path in fixture' }
function Disable-NetAdapter { throw 'Unexpected real adapter disable path in fixture' }
function Enable-NetAdapter { throw 'Unexpected real adapter enable path in fixture' }

try {
    if (Test-Path -LiteralPath $fixtureKey) { throw 'Fixture path already exists' }
    $null=New-Item -Path $fixtureKey
    $hidden=New-Property $lan 'VendorHidden' '0' @()
    $hidden.DisplayName=''; $hidden.DisplayValue=$null; $hidden.RegistryValue=[string[]]@('one','two')
    $hidden | Add-Member RegistryDataType 7
    $receive=New-Property $lan '*ReceiveBuffers' '128' @()
    $receive | Add-Member DisplayParameterType 1
    $receive | Add-Member RegistryDataType 1
    $receive | Add-Member NumericParameterMinValue '32'
    $receive | Add-Member NumericParameterMaxValue '4096'
    $receive | Add-Member NumericParameterStepValue '8'
    $receive | Add-Member NumericParameterBaseValue '10'
    $script:properties[$lan.InterfaceGuid.ToString()]+=@($hidden,$receive)
    $query=Get-TaC9NicGamingCatalog
    $row=Get-Row $lan
    Assert-True ($query.items.Count -eq 4 -and ($query.items | Where-Object id -eq $query.preferredId).medium -eq 'Ethernet') 'Scan must show all visible interfaces and preselect an active Ethernet adapter'
    Assert-True ((Get-Row $wifi).medium -eq 'Wi-Fi' -and (Get-Row $virtual).medium -eq 'Virtual') 'Wireless and virtual adapters must be identified in read-only inventory'
    Assert-True ($row -and $row.canApply -and !$row.canRestore) 'Physical LAN with advertised settings should be tunable without an original backup'
    Assert-True (($row | ConvertTo-Json -Depth 8).Contains('Intel') -and ($row | ConvertTo-Json -Depth 8).Contains('11.13.37.1')) 'Vendor and driver version must come from the chosen NIC'
    Assert-True (@($row.settings | Where-Object supported).Count -eq 4) 'Valid localized driver settings were not recognized by their stable keywords'
    $inv=$row.driverInventory
    Assert-True ($inv.status -eq 'available' -and $inv.totalCount -eq 7 -and $inv.visibleCount -eq 6) 'Complete driver inventory must include hidden and vendor settings while excluding rows from other devices'
    $hiddenRow=$inv.properties | Where-Object keyword -eq 'VendorHidden'
    Assert-True (!$hiddenRow.visible -and !$hiddenRow.displayName -and !$hiddenRow.displayValue -and $hiddenRow.registryType -eq 'REG_MULTI_SZ' -and ($hiddenRow.registryValues -join '|') -eq 'one|two') 'Hidden multi-string setting lost raw values or acquired a fabricated value'
    $numeric=$inv.properties | Where-Object keyword -eq '*ReceiveBuffers'
    Assert-True ($numeric.parameterType -eq 'int' -and $numeric.range.min -eq '32' -and $numeric.range.max -eq '4096' -and $numeric.range.step -eq 8 -and $numeric.range.base -eq 10) 'Numeric driver limits and increments must match the advertised control'
    $vendor=$inv.properties | Where-Object keyword -eq 'VendorQueueProfile'
    Assert-True (($vendor.validRegistryValues -join ',') -eq '0,1,2' -and $vendor.validDisplayValues[2] -eq 'localized 2' -and $vendor.registryValues[0] -eq '2') 'A vendor option lost its supported enumeration or current value'
    Assert-True ((Get-Row $wifi).driverInventory.totalCount -eq 5 -and (Get-Row $virtual).driverInventory.totalCount -eq 5) 'Wi-Fi and virtual inventories should use the same read-only provider'
    $script:inventoryFailure='partial'; $partial=Get-Row $lan
    Assert-True ($partial.driverInventory.status -eq 'partial' -and $partial.driverInventory.totalCount -eq 1 -and !$partial.canApply) 'Partial inventory lost completed rows or offered an unverified write'
    $script:inventoryFailure='none'; $failed=Get-Row $lan
    Assert-True ($failed.driverInventory.status -eq 'unavailable' -and $failed.driverInventory.totalCount -eq 0 -and !$failed.canApply) 'Unavailable driver inventory must be explicit and retain adapter identity'
    $script:inventoryFailure=''
    Assert-True (@($row.settings | Where-Object optional).Count -eq 2) 'Only optional settings may change with explicit opt-in'
    Assert-True (!((Get-Row $wifi).canApply) -and !((Get-Row $virtual).canApply)) 'Wi-Fi or virtual adapter offered a wired mutation'
    $vendorRows=@((Get-Row $second).settings | Where-Object { $_.keyword -in @('*RSS','*SpeedDuplex','*InterruptModeration') -and $_.supported })
    Assert-True ($vendorRows.Count -eq 0) 'Unsupported current value, missing enumeration, or unavailable target was accepted'
    Assert-True ($script:writes.Count -eq 0 -and $script:restarts.Count -eq 0) 'A read-only inventory changed a simulated adapter'
    $id=$lan.InterfaceGuid.ToString()
    Assert-Rejected { Invoke-TaC9NicGaming -Id $id -Mode Apply -ConfirmRestart $false } 'Missing restart confirmation should be refused'
    Assert-Rejected { Invoke-TaC9NicGaming -Id $id -Mode Apply -ConfirmRestart 'false' } 'A string should never authorize disconnecting the adapter'
    Assert-Rejected { Invoke-TaC9NicGaming -Id $second.InterfaceGuid.ToString() -Mode Apply -IncludeInterruptModeration $true -ConfirmRestart $true } 'An unavailable optional driver value was accepted'
    foreach ($otherId in @($wifi.InterfaceGuid.ToString(),$virtual.InterfaceGuid.ToString(),[guid]::NewGuid().ToString(),'*')) {
        Assert-Rejected { Invoke-TaC9NicGaming -Id $otherId -Mode Apply -ConfirmRestart $true } 'Unsupported/unknown adapter was accepted'
    }
    Assert-True ($script:writes.Count -eq 0 -and $script:restarts.Count -eq 0) 'Refused requests mutated an adapter'

    $result=Invoke-TaC9NicGaming -Id $id -Mode Apply -ConfirmRestart $true
    Assert-True ($result.success -and (Test-Value $lan '*RSS' '1') -and (Test-Value $lan '*SpeedDuplex' '0')) 'Baseline did not apply supported receive scaling and automatic link negotiation'
    Assert-True ((Test-Value $lan '*InterruptModeration' '1') -and (Test-Value $lan '*EEE' '1') -and (Test-Value $lan 'VendorQueueProfile' '2')) 'Baseline changed optional or vendor-only properties'
    Assert-True ($script:writes.Count -eq 2 -and $script:restarts.Count -eq 1 -and (Get-Row $lan).canRestore) 'Baseline must batch writes, restart once and expose restore'
    $null=Invoke-TaC9NicGaming -Id $id -Mode Apply -ConfirmRestart $true
    Assert-True ($script:writes.Count -eq 2 -and $script:restarts.Count -eq 1) 'Repeating a verified baseline unnecessarily wrote or restarted'
    $null=Invoke-TaC9NicGaming -Id $id -Mode Apply -IncludeInterruptModeration $true -ConfirmRestart $true
    Assert-True ((Test-Value $lan '*InterruptModeration' '0') -and (Test-Value $lan '*EEE' '1') -and $script:writes.Count -eq 3) 'Interrupt moderation opt-in must be independent'
    $null=Invoke-TaC9NicGaming -Id $id -Mode Apply -IncludeEnergySavingOff $true -ConfirmRestart $true
    Assert-True ((Test-Value $lan '*EEE' '0') -and $script:writes.Count -eq 4) 'EEE opt-in must be independent'
    Assert-True (@($script:writes | Where-Object { !$_.StartsWith($id+'/') }).Count -eq 0) 'Apply touched a different simulated adapter'
    $lan.Name='Renamed LAN'
    foreach ($property in $script:properties[$id]) { $property.Name=$lan.Name }
    Assert-Rejected { Invoke-TaC9NicGaming -Id $id -Mode Restore -ConfirmRestart $false } 'Restore should require reconnect confirmation'
    $result=Invoke-TaC9NicGaming -Id $id -Mode Restore -ConfirmRestart $true
    Assert-True ($result.success -and !(Get-Row $lan).canRestore) 'Restore by stable GUID did not clear the verified recovery record'
    Assert-True ((Test-Value $lan '*RSS' '0') -and (Test-Value $lan '*SpeedDuplex' '6') -and (Test-Value $lan '*InterruptModeration' '1') -and (Test-Value $lan '*EEE' '1')) 'Restore lost a pre-existing adapter value'

    $before=$script:writes.Count
    Assert-Rejected { Invoke-TaC9NicGaming -Id $id -Mode Apply -SettingId eee -ConfirmRestart $true } 'Optional single-setting review must still require explicit selection'
    Assert-Rejected { Invoke-TaC9NicGaming -Id $id -Mode Apply -SettingId VendorQueueProfile -ConfirmRestart $true } 'An unknown driver keyword was accepted'
    $result=Invoke-TaC9NicGaming -Id $id -Mode Apply -SettingId eee -IncludeEnergySavingOff $true -ConfirmRestart $true
    Assert-True ($result.changedCount -eq 1 -and $script:writes.Count -eq $before+1 -and (Test-Value $lan '*EEE' '0')) 'Single-setting trial changed more than one property'
    Assert-True ((Test-Value $lan '*RSS' '0') -and (Test-Value $lan '*InterruptModeration' '1') -and (Test-Value $lan '*SpeedDuplex' '6')) 'Single-setting trial silently applied baseline settings'
    $null=Invoke-TaC9NicGaming -Id $id -Mode Restore -ConfirmRestart $true
    Assert-True ((Test-Value $lan '*EEE' '1') -and !(Get-Row $lan).hasBackup) 'Single-setting trial could not restore its original value'

    $script:failKeyword='*SpeedDuplex'
    Assert-Rejected { Invoke-TaC9NicGaming -Id $id -Mode Apply -ConfirmRestart $true } 'Failure halfway through writing was reported as success'
    Assert-True ((Get-Row $lan).canRestore) 'Failed apply discarded the recovery record'
    $script:failKeyword=''
    $null=Invoke-TaC9NicGaming -Id $id -Mode Restore -ConfirmRestart $true
    Assert-True ((Test-Value $lan '*RSS' '0') -and (Test-Value $lan '*SpeedDuplex' '6')) 'Restore after interrupted apply lost an original'
    $script:ignoreKeyword='*RSS'
    $before=$script:restarts.Count
    Assert-Rejected { Invoke-TaC9NicGaming -Id $id -Mode Apply -ConfirmRestart $true } 'Silent driver rejection was not detected by readback'
    Assert-True ($script:restarts.Count -eq $before) 'The adapter restarted after a silent driver write rejection'
    $script:ignoreKeyword=''
    $null=Invoke-TaC9NicGaming -Id $id -Mode Restore -ConfirmRestart $true

    $script:restartFailure=$true
    Assert-Rejected { Invoke-TaC9NicGaming -Id $id -Mode Apply -ConfirmRestart $true } 'A failed adapter restart was reported as success'
    Assert-True ((Get-Row $lan).canRestore) 'A failed restart discarded the recovery record'
    $script:restartFailure=$false
    $before=$script:restarts.Count
    $result=Invoke-TaC9NicGaming -Id $id -Mode Apply -ConfirmRestart $true
    Assert-True ($result.success -and $script:restarts.Count -eq $before+1) 'A restart that failed was not retried'
    Set-Fixture $lan '*RSS' '0'
    $null=Invoke-TaC9NicGaming -Id $id -Mode Apply -ConfirmRestart $true
    Assert-True (Test-Value $lan '*RSS' '1') 'A driver setting changed since scan was not reread'
    $null=Invoke-TaC9NicGaming -Id $id -Mode Restore -ConfirmRestart $true
    Assert-True ((Test-Value $lan '*RSS' '0') -and (Test-Value $lan '*SpeedDuplex' '6')) 'Retry overwrote the initial driver state'

    $script:revertAfterRestart=$true
    Assert-Rejected { Invoke-TaC9NicGaming -Id $id -Mode Apply -ConfirmRestart $true } 'Driver reversion on restart escaped verification'
    $script:revertAfterRestart=$false
    $savedPnp=$lan.PnPDeviceID
    $lan.PnPDeviceID='PCI\VEN_9876&DEV_9876\DIFFERENT'
    $before=$script:writes.Count
    Assert-Rejected { Invoke-TaC9NicGaming -Id $id -Mode Restore -ConfirmRestart $true } 'Restore accepted different hardware that reused the adapter GUID'
    Assert-True ($script:writes.Count -eq $before) 'Hardware identity mismatch changed settings'
    $lan.PnPDeviceID=$savedPnp
    $script:failKeyword='*SpeedDuplex'
    Assert-Rejected { Invoke-TaC9NicGaming -Id $id -Mode Restore -ConfirmRestart $true } 'A partial restore was reported as complete'
    Assert-True ((Get-Row $lan).canRestore) 'Partial restore discarded the saved original'
    $script:failKeyword=''
    $result=Invoke-TaC9NicGaming -Id $id -Mode Restore -ConfirmRestart $true
    Assert-True ($result.success -and (Test-Value $lan '*SpeedDuplex' '6') -and !(Get-Row $lan).canRestore) 'Retry after a partial restore failed'
    Set-Fixture $lan '*RSS' '1'
    Set-Fixture $lan '*SpeedDuplex' '0'
    $before=$script:restarts.Count
    $result=Invoke-TaC9NicGaming -Id $id -Mode Apply -ConfirmRestart $false
    Assert-True ($result.success -and !$result.changed -and !$result.restarted -and !$result.canRestore -and $script:restarts.Count -eq $before) 'Matching driver settings created a backup or disconnected the adapter'
    $invalid=[pscustomobject]@{schema=1;id=$id;device=$lan.PnPDeviceID;phase='Applied';entries=@([pscustomobject]@{keyword='VendorQueueProfile';value='0'})}
    Write-TaC9NicGamingReceipt $id $invalid
    $before=$script:writes.Count
    Assert-Rejected { Invoke-TaC9NicGaming -Id $id -Mode Restore -ConfirmRestart $true } 'An unrelated driver property in a damaged backup was accepted'
    Assert-True ($script:writes.Count -eq $before -and (Test-Value $lan 'VendorQueueProfile' '2')) 'A corrupt backup mutated an unrelated driver setting'
    Write-TaC9NicGamingReceipt $id $null
    Assert-True ((Test-Value $second '*RSS' '0') -and (Test-Value $wifi '*RSS' '0') -and (Test-Value $virtual '*RSS' '0')) 'Another NIC was changed'
    [pscustomobject]@{ Passed=$true; Checks=$script:checks; SimulatedAdapters=$script:adapters.Count;
        SimulatedWrites=$script:writes.Count; SimulatedRestarts=$script:restarts.Count; RealAdapterChanges=0 } | ConvertTo-Json
} finally {
    if (Test-Path -LiteralPath $fixtureKey) {
        $key=Get-Item -LiteralPath $fixtureKey
        if ($key.Name -cne ('HKEY_CURRENT_USER\Software\'+$fixtureLeaf) -or $fixtureLeaf -notmatch '^TaC9-Nic-Fixture-[a-f0-9]{32}$') {
            throw 'Unexpected registry fixture location'
        }
        $key.Close()
        Remove-Item -LiteralPath $fixtureKey -Recurse -Force
    }
}
