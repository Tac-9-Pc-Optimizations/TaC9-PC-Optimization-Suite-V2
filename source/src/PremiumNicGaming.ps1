# Individual network-adapter settings. Importing this file performs no scan or changes.
function Get-TaC9NicGamingDefinitions {
    @(
        [pscustomobject]@{id='rss';keyword='*RSS';label='Receive Side Scaling';target='1';display='Enabled';optional=$false}
        [pscustomobject]@{id='speed-duplex';keyword='*SpeedDuplex';label='Speed and duplex';target='0';display='Auto negotiation';optional=$false}
        [pscustomobject]@{id='interrupt-moderation';keyword='*InterruptModeration';label='Interrupt moderation';target='0';display='Disabled';optional=$true}
        [pscustomobject]@{id='eee';keyword='*EEE';label='Energy-efficient Ethernet';target='0';display='Disabled';optional=$true}
    )
}

function Get-TaC9NicGamingAdapters {
    Get-NetAdapter -ErrorAction Stop
}

function Get-TaC9NicGamingProperties {
    param($Adapter)
    # Escape wildcard metacharacters in aliases. Writes later use the specific
    # CIM instance returned for this adapter, not a wildcard/registry path.
    $alias=[Management.Automation.WildcardPattern]::Escape([string]$Adapter.Name)
    $id=Get-TaC9NicGamingAdapterId $Adapter
    Get-NetAdapterAdvancedProperty -Name $alias -AllProperties -ErrorAction Stop | ForEach-Object {
        if ($_.Name -ieq $Adapter.Name -and $_.InterfaceDescription -ieq $Adapter.InterfaceDescription) {
            $instance=[string](Get-TaC9NicGamingField $_ 'InstanceID')
            if ($instance -notmatch '^\{?([0-9a-f-]{36})\}?::' -or $Matches[1] -ieq $id) { $_ }
        }
    }
}

function Set-TaC9NicGamingProperty {
    param($Adapter,$Property,[string]$Value)
    if ($Property.Name -ine $Adapter.Name -or $Property.InterfaceDescription -ine $Adapter.InterfaceDescription) { throw 'The driver property belongs to a different adapter. Scan again.' }
    Set-NetAdapterAdvancedProperty -InputObject $Property -RegistryValue @($Value) -NoRestart -Confirm:$false -ErrorAction Stop
}

function Restart-TaC9NicGamingAdapter {
    param($Adapter)
    Restart-NetAdapter -InputObject $Adapter -Confirm:$false -ErrorAction Stop
}

function Get-TaC9NicGamingStorePath { 'HKLM:\SOFTWARE\TaC9\NicGaming' }

function Read-TaC9NicGamingReceipt {
    param([string]$Id)
    $path=Get-TaC9NicGamingStorePath
    if (-not (Test-Path -LiteralPath $path -ErrorAction Stop)) {return $null}
    $key=Get-Item -LiteralPath $path -ErrorAction Stop
    try {
        $value=$key.GetValue($Id,$null)
        if ($null -eq $value) {return $null}
        if ($value -isnot [string] -or !$value -or $value.Length -gt 16384) {throw 'The saved adapter settings could not be read.'}
        return ($value | ConvertFrom-Json -ErrorAction Stop)
    } finally {$key.Dispose()}
}

function Write-TaC9NicGamingReceipt {
    param([string]$Id,$Receipt)
    $path=Get-TaC9NicGamingStorePath
    if ($null -eq $Receipt) {
        Remove-ItemProperty -LiteralPath $path -Name $Id -ErrorAction Stop
        return
    }
    if (-not (Test-Path -LiteralPath $path -ErrorAction Stop)) {New-Item -Path $path -Force -ErrorAction Stop | Out-Null}
    $value=ConvertTo-Json -InputObject $Receipt -Depth 6 -Compress
    New-ItemProperty -LiteralPath $path -Name $Id -PropertyType String -Value $value -Force -ErrorAction Stop | Out-Null
}

function Get-TaC9NicGamingField {
    param($Item,[string]$Name)
    $field=$Item.PSObject.Properties[$Name]
    if ($null -ne $field) {return $field.Value}
}

function Get-TaC9NicGamingMedium {
    param($Adapter)
    if ((Get-TaC9NicGamingField $Adapter 'Virtual') -eq $true -or (Get-TaC9NicGamingField $Adapter 'HardwareInterface') -ne $true) {return 'Virtual'}
    $type=[string](Get-TaC9NicGamingField $Adapter 'InterfaceType')
    $media=[string](Get-TaC9NicGamingField $Adapter 'MediaType')
    $physical=[string](Get-TaC9NicGamingField $Adapter 'NdisPhysicalMedium')
    if ($type -eq '71' -or $physical -in @('1','9','Native 802.11','Wireless LAN') -or $media -match '802\.11') {return 'Wi-Fi'}
    if (($type -eq '6' -or $media -eq '802.3' -or $physical -eq '14') -and $physical -in @('','0','14','Unspecified','802.3','802_3','Ethernet')) {return 'Ethernet'}
    return 'Other'
}

function Get-TaC9NicGamingAdapterId {
    param($Adapter)
    $guid=[guid]::Empty
    if ([guid]::TryParse([string](Get-TaC9NicGamingField $Adapter 'InterfaceGuid'),[ref]$guid) -and $guid -ne [guid]::Empty) {return $guid.ToString('D')}
}

function Get-TaC9NicGamingRows {
    param([object[]]$Properties,[string]$Unavailable)
    foreach ($def in Get-TaC9NicGamingDefinitions) {
        $hits=@($Properties | Where-Object { $_ -and $_.RegistryKeyword -ieq $def.keyword })
        $reason=$Unavailable; $raw=''; $current='Unavailable'; $property=$null; $valid=@()
        if (!$reason -and $hits.Count -ne 1) {$reason='This driver does not expose an unambiguous setting for this control.'}
        if (!$reason) {
            $property=$hits[0]
            $values=@(Get-TaC9NicGamingField $property 'RegistryValue')
            $valid=@(Get-TaC9NicGamingField $property 'ValidRegistryValues' | ForEach-Object {[string]$_})
            if ($values.Count -eq 1) {$raw=[string]$values[0]}
            if ($raw -notmatch '^[0-9]{1,9}$' -or $raw -notin $valid -or $def.target -notin $valid -or
                ($def.id -ne 'speed-duplex' -and ($raw -notin @('0','1') -or '0' -notin $valid -or '1' -notin $valid))) {
                $reason='The driver must advertise both the requested value and a restorable current value.'
            }
            $current=[string](Get-TaC9NicGamingField $property 'DisplayValue')
            if (!$current) {
                $current=if (!$raw) {'Unknown'} elseif ($raw -ceq $def.target) {$def.display} elseif ($def.id -eq 'speed-duplex') {$raw} elseif ($raw -ceq '1') {'Enabled'} else {'Disabled'}
            }
        }
        $public=[pscustomobject]@{id=$def.id;label=$def.label;keyword=$def.keyword;current=$current;target=$def.display;
            optional=$def.optional;supported=(!$reason);needsChange=(!$reason -and $raw -cne $def.target);reason=$reason}
        [pscustomobject]@{row=$public;property=$property;value=$raw;target=$def.target;valid=$valid}
    }
}

function Get-TaC9NicDriverInventory {
    param([object[]]$Properties,[string]$ReadError)
    # DisplayParameterType is the Windows Advanced-tab control; RegistryDataType is its storage type.
    $parameterNames=@{'1'='int';'2'='long';'3'='word';'4'='dword';'5'='enum';'6'='edit'}
    $registryNames=@{'0'='REG_NONE';'1'='REG_SZ';'2'='REG_EXPAND_SZ';'3'='REG_BINARY';'4'='REG_DWORD';'5'='REG_DWORD_BIG_ENDIAN';'6'='REG_LINK';'7'='REG_MULTI_SZ';'8'='REG_RESOURCE_LIST';'9'='REG_FULL_RESOURCE_DESCRIPTOR';'10'='REG_RESOURCE_REQUIREMENTS_LIST';'11'='REG_QWORD'}
    $visibleCount=0
    $inventory=@(foreach ($prop in $Properties) {
        $displayName=[string]$prop.DisplayName
        $visible=![string]::IsNullOrWhiteSpace($displayName)
        if ($visible) { $visibleCount++ }
        $registryType=[string]$prop.RegistryDataType
        $parameterType=[string]$prop.DisplayParameterType
        if ($registryNames.ContainsKey($registryType)) { $registryType=$registryNames[$registryType] }
        if ($parameterNames.ContainsKey($parameterType)) { $parameterType=$parameterNames[$parameterType] }
        [pscustomobject]@{
            keyword=[string]$prop.RegistryKeyword; displayName=$displayName; visible=$visible
            displayValue=$prop.DisplayValue; registryValues=@($prop.RegistryValue | Where-Object { $null -ne $_ })
            validRegistryValues=@($prop.ValidRegistryValues | Where-Object { $null -ne $_ })
            validDisplayValues=@($prop.ValidDisplayValues | Where-Object { $null -ne $_ })
            registryType=$registryType; parameterType=$parameterType
            defaultDisplayValue=$prop.DefaultDisplayValue; defaultRegistryValue=$prop.DefaultRegistryValue
            range=[pscustomobject]@{min=$prop.NumericParameterMinValue;max=$prop.NumericParameterMaxValue
                step=$prop.NumericParameterStepValue;base=$prop.NumericParameterBaseValue}
        }
    })
    $status=if (!$ReadError) { 'available' } elseif ($inventory.Count) { 'partial' } else { 'unavailable' }
    [pscustomobject]@{status=$status;reason=$ReadError;visibleCount=$visibleCount;totalCount=$inventory.Count;properties=$inventory}
}

function Assert-TaC9NicGamingReceipt {
    param($Receipt,[string]$Id,$Adapter)
    if ($null -eq $Receipt) {return}
    if ($Receipt.schema -ne 1 -or $Receipt.id -cne $Id -or !$Receipt.device -or $Receipt.device -ine $Adapter.PnPDeviceID -or
        $Receipt.phase -notin @('Applying','Applied','Restoring') -or @($Receipt.entries).Count -lt 1 -or @($Receipt.entries).Count -gt 4) {
        throw 'The saved originals could not be matched to this network device.'
    }
    $known=@(Get-TaC9NicGamingDefinitions | ForEach-Object {$_.keyword})
    $seen=@{}
    foreach ($entry in $Receipt.entries) {
        if ($entry.keyword -cnotin $known -or $seen.ContainsKey($entry.keyword) -or $entry.value -isnot [string] -or $entry.value -notmatch '^[0-9]{1,9}$') {throw 'The adapter backup contains an invalid driver setting.'}
        $seen[$entry.keyword]=$true
    }
}

function Get-TaC9NicGamingState {
    param($Adapter,[string]$Id)
    $medium=Get-TaC9NicGamingMedium $Adapter
    $reason=''
    if ($medium -ne 'Ethernet') {$reason='Driver tuning is available for physical Ethernet adapters.'}
    elseif ([string]::IsNullOrWhiteSpace([string](Get-TaC9NicGamingField $Adapter 'PnPDeviceID'))) {$reason='Windows did not report the device identity needed to save and restore driver settings.'}
    elseif ([string]$Adapter.Status -notin @('Up','Disconnected')) {$reason='Enable this adapter in Windows, then scan again.'}
    $found=[Collections.Generic.List[object]]::new()
    $readError=''
    try {
        Get-TaC9NicGamingProperties $Adapter | ForEach-Object { $found.Add($_) }
    } catch {
        $readError=if ($found.Count) {'Windows returned only part of the advanced driver inventory.'} else {'Windows could not read advanced properties for this adapter.'}
        if (!$reason) { $reason=$readError }
    }
    $properties=$found.ToArray()
    $inventory=Get-TaC9NicDriverInventory $properties $readError
    $rows=@(Get-TaC9NicGamingRows $properties $reason)
    $receipt=$null; $canRestore=$false; $backupProblem=''
    try {
        $receipt=Read-TaC9NicGamingReceipt $Id
        Assert-TaC9NicGamingReceipt $receipt $Id $Adapter
        if ($null -ne $receipt) {
            foreach ($entry in @($receipt.entries)) {
                $saved=@($rows | Where-Object {$_.row.keyword -ceq $entry.keyword})
                if ($saved.Count -ne 1 -or !$saved[0].row.supported -or $entry.value -cnotin $saved[0].valid) {throw 'The installed driver cannot restore one of the saved adapter values.'}
            }
            $canRestore=$true
        }
    } catch {$backupProblem=$_.Exception.Message}
    $canApply=!$reason -and !$backupProblem -and @($rows | Where-Object {$_.row.supported}).Count -gt 0
    if ($backupProblem -and !$reason) {$reason=$backupProblem}
    if (!$reason -and !$canApply) {$reason='This driver has no supported profile settings.'}
    if ($canRestore -and $receipt.phase -ne 'Applied') {$reason='A driver change is pending. Retry or restore the saved originals to finish.'}
    $public=[pscustomobject]@{id=$Id;name=[string]$Adapter.Name;description=[string]$Adapter.InterfaceDescription;medium=$medium;status=[string]$Adapter.Status;
        active=([string]$Adapter.Status -eq 'Up');linkSpeed=[string](Get-TaC9NicGamingField $Adapter 'LinkSpeed');
        driverProvider=[string](Get-TaC9NicGamingField $Adapter 'DriverProvider');driverVersion=[string](Get-TaC9NicGamingField $Adapter 'DriverVersionString');driverDate=[string](Get-TaC9NicGamingField $Adapter 'DriverDate');
        settings=@($rows | ForEach-Object {$_.row});driverInventory=$inventory;canApply=$canApply;canRestore=$canRestore;hasBackup=($null -ne $receipt);
        restartPending=($canRestore -and $receipt.phase -ne 'Applied');reason=$reason}
    return [pscustomobject]@{row=$public;rows=$rows;receipt=$receipt}
}

function Get-TaC9NicGamingCatalog {
    [CmdletBinding()]param()
    $seen=@{}
    $items=@(foreach ($adapter in @(Get-TaC9NicGamingAdapters | Sort-Object Name)) {
        $id=Get-TaC9NicGamingAdapterId $adapter
        if (!$id -or $seen.ContainsKey($id)) {continue}
        $seen[$id]=$true
        (Get-TaC9NicGamingState $adapter $id).row
    })
    $preferred=$items | Sort-Object @{Expression={if ($_.active -and $_.medium -eq 'Ethernet') {0} elseif ($_.active -and $_.medium -eq 'Wi-Fi') {1} elseif ($_.medium -eq 'Ethernet') {2} else {3}}},name | Select-Object -First 1
    return [pscustomobject]@{items=$items;preferredId=$(if ($preferred) {$preferred.id} else {''});message=$(if ($items.Count) {'Network adapter scan complete.'} else {'Windows reported no visible network adapters.'})}
}

function Get-TaC9NicGamingSelectedAdapter {
    param([string]$Id)
    $found=@(Get-TaC9NicGamingAdapters | Where-Object {(Get-TaC9NicGamingAdapterId $_) -ceq $Id})
    if ($found.Count -ne 1) {throw 'The selected adapter is no longer available. Scan again.'}
    return $found[0]
}

function Confirm-TaC9NicGamingPlan {
    param($Adapter,[string]$Device,[array]$Plan)
    if ($Adapter.PnPDeviceID -ine $Device) {throw 'Windows reported a different device for the selected adapter.'}
    $actual=@(Get-TaC9NicGamingRows @(Get-TaC9NicGamingProperties $Adapter) '')
    foreach ($entry in $Plan) {
        $check=$actual | Where-Object {$_.row.keyword -ceq $entry.setting.row.keyword}
        if (!$check.row.supported -or $check.value -cne $entry.desired) {throw ('Windows did not verify the selected value for '+$entry.setting.row.label+'.')}
    }
}

function Invoke-TaC9NicGaming {
    [CmdletBinding()]param(
        [Parameter(Mandatory=$true)][string]$Id,[Parameter(Mandatory=$true)][ValidateSet('Apply','Restore')][string]$Mode,
        $IncludeInterruptModeration=$false,$IncludeEnergySavingOff=$false,$ConfirmRestart=$false,
        [ValidateSet('rss','speed-duplex','interrupt-moderation','eee')][string]$SettingId)
    $ErrorActionPreference='Stop'
    foreach ($flag in @($IncludeInterruptModeration,$IncludeEnergySavingOff,$ConfirmRestart)) {
        if ($flag -isnot [bool]) {throw 'Choose the adapter options and confirm the restart in the Suite.'}
    }
    $guid=[guid]::Empty
    if (![guid]::TryParse($Id,[ref]$guid) -or $guid -eq [guid]::Empty) {throw 'Select a valid network adapter.'}
    $id=$guid.ToString('D')
    $mutex=[Threading.Mutex]::new($false,'Global\TaC9.NicGaming.'+$id); $locked=$false
    try {
        try {$locked=$mutex.WaitOne(0)} catch [Threading.AbandonedMutexException] {$locked=$true}
        if (!$locked) {throw 'Another adapter change is in progress. Wait for it to finish.'}
        $adapter=Get-TaC9NicGamingSelectedAdapter $id
        $state=Get-TaC9NicGamingState $adapter $id
        $receipt=$state.receipt
        $restore=$Mode -eq 'Restore'
        if ($SettingId -and ($restore -or $state.row.restartPending)) { throw 'Finish the pending profile or restore the saved originals before testing one setting.' }
        if (!$restore -and !$state.row.canApply) {throw $state.row.reason}
        if ($restore -and !$state.row.canRestore) {throw 'There are no verified original settings to restore for this driver.'}
        if ($restore) {
            $plan=@(foreach ($entry in $receipt.entries) {
                $row=$state.rows | Where-Object {$_.row.keyword -ceq $entry.keyword}
                [pscustomobject]@{setting=$row;desired=$entry.value}
            })
        } else {
            $plan=@(foreach ($row in $state.rows) {
                if ($SettingId -and $row.row.id -ne $SettingId) {continue}
                if ($row.row.optional) {
                    if ($row.row.id -eq 'eee' -and !$IncludeEnergySavingOff) {continue}
                    if ($row.row.id -eq 'interrupt-moderation' -and !$IncludeInterruptModeration) {continue}
                    if (!$row.row.supported) {throw ('The driver cannot apply the selected option: '+$row.row.label)}
                }
                if ($row.row.supported) {[pscustomobject]@{setting=$row;desired=$row.target}}
            })
            if (!$plan.Count -and !$state.row.restartPending) {throw 'The driver has no supported setting in this selection.'}
        }
        $changes=@($plan | Where-Object {$_.setting.value -cne $_.desired})
        $restart=($changes.Count -gt 0 -or $state.row.restartPending)
        if ($restart -and !$ConfirmRestart) {throw 'Confirm the adapter restart before applying or restoring driver settings.'}
        if ($restart) {
            if ($null -eq $receipt) {$receipt=[pscustomobject]@{schema=1;id=$id;device=[string]$adapter.PnPDeviceID;phase='Applying';entries=@()}}
            if (!$restore) {
                foreach ($change in $changes) {
                    $keyword=$change.setting.row.keyword
                    if (!@($receipt.entries | Where-Object {$_.keyword -ceq $keyword}).Count) {
                        $receipt.entries+=@([pscustomobject]@{keyword=$keyword;value=[string]$change.setting.value})
                    }
                }
            }
            $receipt.phase=if ($restore) {'Restoring'} else {'Applying'}
            Write-TaC9NicGamingReceipt $id $receipt
            foreach ($change in $changes) {Set-TaC9NicGamingProperty $adapter $change.setting.property $change.desired}
            $adapter=Get-TaC9NicGamingSelectedAdapter $id
            Confirm-TaC9NicGamingPlan $adapter $receipt.device $plan
            Restart-TaC9NicGamingAdapter $adapter
            # Some miniports briefly disappear from CIM while they reinitialize.
            for ($attempt=0; $attempt -lt 8; $attempt++) {
                try {
                    $live=Get-TaC9NicGamingSelectedAdapter $id
                    Confirm-TaC9NicGamingPlan $live $receipt.device $plan
                    break
                } catch {
                    if ($attempt -eq 7) {throw}
                    Start-Sleep -Milliseconds 400
                }
            }
        }
        if ($restore) {Write-TaC9NicGamingReceipt $id $null; $receipt=$null}
        elseif ($restart) {$receipt.phase='Applied'; Write-TaC9NicGamingReceipt $id $receipt}
        $message=if ($restore) {'Verified the original driver settings.'} elseif ($restart) {'Adapter restarted and selected driver settings verified.'} else {'The selected driver settings already match.'}
        return [pscustomobject]@{success=$true;id=$id;message=$message;changed=($changes.Count -gt 0);changedCount=$changes.Count;restarted=$restart;canRestore=($null -ne $receipt)}
    } finally {if ($locked) {$mutex.ReleaseMutex()}; $mutex.Dispose()}
}
