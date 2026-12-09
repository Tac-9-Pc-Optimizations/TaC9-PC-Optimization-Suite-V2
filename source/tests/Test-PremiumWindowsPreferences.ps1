$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot '..\src\PremiumPersonalSettingsV2.ps1')
. (Join-Path $PSScriptRoot '..\src\PremiumPreferenceShellRefresh.ps1')
. (Join-Path $PSScriptRoot '..\src\PremiumWindowsPreferences.ps1')

function Assert-That($Condition,$Message) { if (!$Condition) { throw $Message } }
function Assert-Throws([scriptblock]$Call,[string]$Expected) {
    try { & $Call | Out-Null } catch {
        Assert-That ($_.Exception.Message -match $Expected) ('Unexpected error: '+$_.Exception.Message)
        return
    }
    throw ('Expected rejection: '+$Expected)
}
function Absent { [pscustomobject]@{Exists=$false;Kind='';Value=$null} }
function Present($Kind,$Value) { [pscustomobject]@{Exists=$true;Kind=$Kind;Value=$Value} }
$script:registry=@{}
$script:writes=0
$script:fixtureNumLock=$false
$script:fixtureMouse=@(6,10,0)
$script:fixtureClipboard=$false
$script:fixtureToasts=$false
function Get-TaC9PreferenceAppNotificationSetting($Package,$AppId) {
    if ($script:toastStatus -and $script:toastStatus.ContainsKey($Package)) {return $script:toastStatus[$Package]}
    if ($script:fixtureToasts) {return 'Enabled'} else {return 'DisabledForUser'}
}
function Set-TaC9PreferenceNotifications([bool]$Enabled) {
    if ($script:denyNativeToast) {throw 'Windows Settings did not allow the Notifications switch to be changed.'}
    $script:fixtureToasts=$Enabled
    $script:registry['HKCU:\Software\Microsoft\Windows\CurrentVersion\PushNotifications|ToastEnabled']=Present DWord ([int]$Enabled)
}
$script:shellRefresh=@()
$script:fixtureShellFlag=$false
$script:folderFlags=@{'hidden-files'=$true;'item-checkboxes'=$false;'status-bar'=$true}
$script:widgetsPackage=$true
$script:nvidiaState='Working'
$script:fixtureDesktop=[pscustomobject]@{Hidden=$false; Icons=[Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)}
function Get-TaC9DesktopViewState { param([switch]$ReadItems); return $script:fixtureDesktop }
function Sync-TaC9DesktopPreference($Definition,$State,$OriginalFlag,$OriginalIcon) {
    if ($script:refuseDesktop) { throw 'Explorer did not confirm the requested desktop change.' }
    if ($Definition.id -eq 'desktop-icons') {
        $script:fixtureDesktop.Hidden=if ($OriginalFlag -is [bool]) { $OriginalFlag } else { $State.Exists -and $State.Value -eq 1 }
    } else {
        $icon=$Definition.targets[0].name
        $shown=if ($State.Exists) { $State.Value -eq 0 } else { $OriginalIcon }
        if ($shown) { [void]$script:fixtureDesktop.Icons.Add($icon) } else { [void]$script:fixtureDesktop.Icons.Remove($icon) }
    }
}
function Get-TaC9PreferenceShellFlag($Id) { if ($script:folderFlags.ContainsKey($Id)) {return $script:folderFlags[$Id]}; return $script:fixtureShellFlag }
function Get-TaC9PreferenceClipboardHistory {return $script:fixtureClipboard}
function Invoke-TaC9PreferenceShellRefresh($Id,$State,$OriginalFlag,$Definition,$OriginalIcon) {
    $script:shellRefresh+= $Id
    if ($Definition.category -eq 'Desktop' -and $Id -ne 'shortcut-arrow') {
        Sync-TaC9DesktopPreference $Definition $State $OriginalFlag $OriginalIcon
        return
    }
    if ($script:deferShellRefresh) { 'Open File Explorer to refresh this window.' }
    elseif ($flag=Get-TaC9PreferenceShellFlagInfo $Id) {
        $next=if ($OriginalFlag -is [bool]) {$OriginalFlag} elseif ($State.Exists) {$State.Value -eq $flag.enabled} else {$flag.default}
        if ($Id -eq 'file-extensions') {$script:fixtureShellFlag=$next} else {$script:folderFlags[$Id]=$next}
    }
    elseif ($Id -eq 'clipboard-history' -and $State.Exists -and $State.Kind -eq 'DWord' -and $State.Value -in @(0,1)) {
        if ($script:refuseClipboard) { 'Check clipboard history in Windows.' }
        else { $script:fixtureClipboard=$State.Value -eq 1 }
    }
}
function Get-TaC9PreferenceMouseParameters { $script:fixtureMouse }
function Set-TaC9PreferenceMouseParameters([int[]]$Values) {
    if ($script:refuseMouseChange) { throw 'fixture session refused pointer update' }
    $script:fixtureMouse=$Values
}
function Get-TaC9PreferenceNumLock {return $script:fixtureNumLock}
function Set-TaC9PreferenceNumLock {param([bool]$Enabled);if ($script:refuseKeyInput) {throw 'fixture session refused input'};$script:fixtureNumLock=$Enabled}
$script:platform=[pscustomobject]@{Build=26200;Revision=7462;KnownWindows=$true}
function Get-TaC9RpsIdentity { [pscustomobject]@{UserSid='S-1-5-21-12345'} }
function Get-TaC9RpsPlatform { $script:platform }
function Get-TaC9RpsRegistry($Path,$Name) {
    if ($script:registry.ContainsKey("$Path|$Name")) { return $script:registry["$Path|$Name"] }
    Absent
}
function Set-TaC9RpsRegistry($Path,$Name,$State) {
    if ($script:failingName -and $Name -ceq $script:failingName) { throw 'simulated access failure' }
    $script:writes++
    if ($State.Exists) { $script:registry["$Path|$Name"]=$State } else { $script:registry.Remove("$Path|$Name") }
}
function Test-TaC9PreferenceHags { $script:hags }
function Get-AppxPackage { [CmdletBinding()]param($Name); if($Name -ne 'MicrosoftWindows.Client.WebExperience'){throw 'unexpected package lookup'}; if($script:widgetsPackage){[pscustomobject]@{Status='Ok'}} }
function Get-TaC9PreferenceDeviceStatus($Device) {
    if ($Device -eq 'NVIDIA') {return $script:nvidiaState}
    if ($Device -eq 'Battery') {if ($script:battery) {return 'Working'} else {return 'Absent'}}
    throw 'Unexpected hardware probe.'
}
$script:hags=$true
$script:battery=$false

# Capture fixture from the owner's supported registry targets. '-' denotes a missing value.
# The three mixed groups intentionally contain a combination of missing and explicit values.
$reference = @{
    'this-pc'='1'; 'recycle-bin'='-'; 'user-files'='-'; 'network'='1'; 'control-panel'='1'
    'desktop-icons'='0'; 'shortcut-arrow'='-'; 'game-mode'='1,1'; 'game-bar'='-,0,0'
    'background-recording'='0,-,0,-'; 'pointer-precision'='0,0,0'; 'fullscreen-optimizations'='-,-,-,-'
    'gpu-scheduling'='2'; 'dlss-indicator'='0'; 'taskbar-alignment'='1'; 'combine-buttons'='-,-'
    'widgets-button'='-'; 'task-view'='0'; 'end-task'='1'; 'dark-mode'='0,0'; 'explorer-notices'='0'
    'system-suggestions'='0'; 'notifications'='0,-'; 'compact-explorer'='1'; 'snap-layouts'='-'
    'item-checkboxes'='0'; 'file-extensions'='0'; 'hidden-files'='1'; 'clipboard-history'='-'
    'window-shake'='-'; 'clock-seconds'='-'; 'explorer-start'='1'; 'web-search'='0,1'
    'classic-menu'='empty'; 'taskbar-search'='2'; 'last-active'='-'; 'num-lock'='2,2'
    'verbose-status'='0'; 'utc-clock'='-'; 'dns-resolution'='-'; 'developer-mode'='1'
    'trusted-packages'='-'; 'long-paths'='1'; 'full-explorer-path'='0'; 'restore-folders'='-'; 'status-bar'='1'
}
function Assert-ReferenceState($Definition) {
    $expected = $reference[$Definition.id].Split(',')
    Assert-That ($expected.Count -eq $Definition.targets.Count) ('Reference size mismatch for '+$Definition.id)
    for ($i=0; $i -lt $expected.Count; $i++) {
        $target = $Definition.targets[$i]
        $actual = Get-TaC9RpsRegistry $target.path $target.name
        $detail = $Definition.id+' '+$target.name
        if ($expected[$i] -eq '-') {
            Assert-That (!$actual.Exists) ('Reference requires a missing value for '+$detail)
        } else {
            $raw = if ($expected[$i] -eq 'empty') { '' } else { $expected[$i] }
            Assert-That ($actual.Exists -and $actual.Kind -ceq $target.kind -and ([string]$actual.Value) -ceq $raw) ('Reference type/value mismatch for '+$detail)
        }
    }
}
function Test-OwnerPreferenceReference {
    $definitions=@(Get-TaC9PreferenceDefinitions $script:platform)
    $byId=@{}
    foreach ($def in $definitions) {
        $byId[$def.id]=$def
        if (!$reference.ContainsKey($def.id)) { continue }
        $slots=$reference[$def.id].Split(',')
        Assert-That ($slots.Count -eq $def.targets.Count) ('Captured target count changed for '+$def.id)
        for ($i=0; $i -lt $slots.Count; $i++) {
            if ($slots[$i] -eq '-') { continue }
            $target=$def.targets[$i]
            $raw=if ($slots[$i] -eq 'empty') { '' } elseif ($target.kind -eq 'DWord') { [int]$slots[$i] } else { $slots[$i] }
            $script:registry[$target.path+'|'+$target.name]=(Present $target.kind $raw)
        }
    }
    $script:battery=$true  # Optional setting works on this fixture client, but the owner has no battery.
    $script:fixtureShellFlag=$true
    $catalog=@((Get-TaC9WindowsPreferences).items)
    Assert-That ($catalog.Count -eq 47 -and $reference.Count -eq 46) 'Reference fixture must cover 46 of 47 settings.'
    Assert-That (@($catalog | Where-Object { $_.recommendedChoice }).Count -eq 46) 'Expected one recommendation per captured setting.'
    Assert-That (@($catalog | Where-Object recommendedChoice -ceq 'windows-default').Count -eq 13) 'Expected 13 captured Windows defaults.'
    Assert-That (@($catalog | Where-Object recommendedChoice -ceq 'tac9-custom').Count -eq 3) 'Expected three captured mixed choices.'
    foreach ($row in $catalog) {
        if ($row.id -eq 'battery-percent') {
            Assert-That ($row.available -and !$row.recommendedChoice) 'A customer battery should not invent an owner recommendation.'
            continue
        }
        Assert-That ($row.available -and $row.matchesRecommendation -is [bool] -and $row.matchesRecommendation) ('Exact owner values failed to match '+$row.id)
        $choices=@($row.options | Where-Object id -ceq $row.recommendedChoice)
        Assert-That ($choices.Count -eq 1) ('Missing or duplicate recommendation in choices for '+$row.id)
        if ($row.recommendedChoice -in @('windows-default','tac9-custom')) {
            Assert-That ($choices[0].referenceOnly -eq $true) ('Special option is not marked referenceOnly for '+$row.id)
        }
    }
    Assert-That ($script:writes -eq 0) 'Comparing the owner reference wrote to the registry.'
    $expect=@{'game-mode'='on';'this-pc'='off';'dlss-indicator'='off';'taskbar-search'='box';'explorer-start'='pc';'widgets-button'='windows-default';'game-bar'='tac9-custom';'background-recording'='tac9-custom';'notifications'='tac9-custom'}
    foreach ($id in $expect.Keys) {
        $row=$catalog | Where-Object id -ceq $id
        Assert-That ($row.recommendedChoice -ceq $expect[$id]) ('Incorrect owner choice for '+$id)
    }

    foreach ($id in @('game-bar','background-recording','notifications')) {
        $def=$byId[$id]
        foreach ($target in $def.targets) { $script:registry[$target.path+'|'+$target.name]=(Present DWord 1) }
        $before=(Get-TaC9WindowsPreferences).items | Where-Object id -ceq $id
        Assert-That ($before.available -and $before.matchesRecommendation -eq $false -and !$before.canUndo) ('A different group matched '+$id)
        Set-TaC9WindowsPreference $id tac9-custom | Out-Null
        Assert-ReferenceState $def
        $confirmed=(Get-TaC9WindowsPreferences).items | Where-Object id -ceq $id
        Assert-That ($confirmed.matchesRecommendation -and $confirmed.canUndo) ('Applied reference not confirmed for '+$id)
        $writeCount=$script:writes
        Set-TaC9WindowsPreference $id tac9-custom | Out-Null
        Assert-That ($script:writes -eq $writeCount) ('Repeat reference wrote values for '+$id)
        Set-TaC9WindowsPreference $id restore | Out-Null
        foreach ($target in $def.targets) {
            $current=Get-TaC9RpsRegistry $target.path $target.name
            Assert-That ($current.Exists -and $current.Kind -ceq 'DWord' -and $current.Value -eq 1) ('Restore lost a customer group member for '+$id)
        }
    }
    $widget=$byId['widgets-button'].targets[0]
    $script:registry[$widget.path+'|'+$widget.name]=(Present DWord 0)
    Set-TaC9WindowsPreference widgets-button windows-default | Out-Null
    Assert-ReferenceState $byId['widgets-button']
    Assert-That (((Get-TaC9WindowsPreferences).items | Where-Object id -ceq widgets-button).canUndo) 'Choosing Windows default discarded the customer baseline.'
    Set-TaC9WindowsPreference widgets-button restore | Out-Null
    $original=Get-TaC9RpsRegistry $widget.path $widget.name
    Assert-That ($original.Exists -and $original.Kind -ceq 'DWord' -and $original.Value -eq 0) 'Restore after choosing Windows default did not reinstate customer data.'

    $num=$byId['num-lock'].targets
    $script:registry[$num[0].path+'|'+$num[0].name]=(Present String '2147483648')
    $script:registry[$num[1].path+'|'+$num[1].name]=(Present String '5')
    $numRow=(Get-TaC9WindowsPreferences).items | Where-Object id -ceq 'num-lock'
    Assert-That ($numRow.recommendedChoice -ceq 'on' -and $numRow.matchesRecommendation -eq $false) 'Wrong captured Num Lock state.'
    Set-TaC9WindowsPreference num-lock $numRow.recommendedChoice | Out-Null
    Assert-That ((Get-TaC9RpsRegistry $num[0].path $num[0].name).Value -ceq '2147483650' -and (Get-TaC9RpsRegistry $num[1].path $num[1].name).Value -ceq '7') 'Applying the owner Num Lock choice overwrote unrelated bits.'
    Assert-That (((Get-TaC9WindowsPreferences).items | Where-Object id -ceq 'num-lock').matchesRecommendation) 'Unrelated keyboard bits prevented matching a valid Num Lock choice.'
    Set-TaC9WindowsPreference num-lock restore | Out-Null
    Assert-That ((Get-TaC9RpsRegistry $num[0].path $num[0].name).Value -ceq '2147483648' -and (Get-TaC9RpsRegistry $num[1].path $num[1].name).Value -ceq '5') 'Restoring Num Lock lost original bits.'
    $script:hags=$false
    $unsupported=(Get-TaC9WindowsPreferences).items | Where-Object id -ceq 'gpu-scheduling'
    Assert-That (!$unsupported.available -and !$unsupported.recommendedChoice -and !$unsupported.matchesRecommendation) 'GPU recommendation was offered on incompatible hardware.'
    $script:hags=$true
    $writeCount=$script:writes
    Assert-Throws { Set-TaC9WindowsPreference dark-mode tac9-custom } 'Unknown preference option'
    Assert-Throws { Set-TaC9WindowsPreference battery-percent windows-default } 'Unknown preference option'
    Assert-That ($script:writes -eq $writeCount) 'Uncaptured reference option wrote to the registry.'
    $script:battery=$false
    $script:registry.Clear()
    $script:writes=0
}
Test-OwnerPreferenceReference
$defs=@(Get-TaC9PreferenceDefinitions $script:platform)
$rows=@((Get-TaC9WindowsPreferences).items)
Assert-That ($rows.Count -eq 47 -and @($rows.id | Select-Object -Unique).Count -eq 47) 'Catalog identity/count mismatch.'
foreach ($item in $rows) {
    Assert-That ($item.source -match 'HK(CU|LM):\\|Registry::' -and $item.description) ('Missing source or description for '+$item.id)
    Assert-That ($item.options.Count -ge 2 -and !$item.canUndo) ('Missing choices or unexpected restore point: '+$item.id)
}
Assert-That ($script:writes -eq 0) 'Inventory unexpectedly performed a write.'
$toastDef=$defs|Where-Object id -eq 'notifications'
$toastTarget=$toastDef.targets[0]
$toastKey=$toastTarget.path+'|'+$toastTarget.name
$lockTarget=$toastDef.targets[1]
$lockKey=$lockTarget.path+'|'+$lockTarget.name
$toastPath=Get-TaC9PreferenceBackupRoot
$script:fixtureToasts=$true
$script:toastStatus=@{'windows.immersivecontrolpanel'='DisabledForApplication'}
Assert-That (Get-TaC9PreferenceNotifications) 'An app-specific notification restriction was treated as global.'
$script:toastStatus=@{'windows.immersivecontrolpanel'='DisabledByManifest';'Microsoft.WindowsStore'='DisabledForApplication';'Microsoft.Windows.Photos'='DisabledByManifest'}
Assert-Throws {Get-TaC9PreferenceNotifications} 'could not verify the global'
$script:toastStatus=@{'windows.immersivecontrolpanel'='DisabledByGroupPolicy'}
Assert-Throws {Set-TaC9WindowsPreference notifications off} 'policy controls'
Assert-That (!(Read-TaC9RpsTweakBackup $toastDef $toastPath)) 'A rejected capability probe unexpectedly created a receipt.'
$script:toastStatus=$null
$script:registry[$toastKey]=Present DWord 0
$script:registry[$lockKey]=Present DWord 0
$row=(Get-TaC9WindowsPreferences).items|Where-Object id -eq 'notifications'
Assert-That (!$row.value -and $row.currentLabel -match '^On in Windows') 'Notification inventory treated stale Off registry values as live Off.'
$applied=Set-TaC9WindowsPreference notifications off
Assert-That (!$script:fixtureToasts -and $applied.status -eq 'Choice applied and verified.') 'Preset raw Off masked the global On switch.'
Set-TaC9WindowsPreference notifications on|Out-Null
Set-TaC9WindowsPreference notifications restore|Out-Null
Assert-That ($script:fixtureToasts -and $script:registry[$toastKey].Value -eq 0 -and $script:registry[$lockKey].Value -eq 0) 'Undo lost the live On/raw Off mismatch.'
$script:registry.Remove($toastKey);$script:registry.Remove($lockKey)
Set-TaC9WindowsPreference notifications off|Out-Null
$record=Read-TaC9RpsTweakBackup $toastDef $toastPath
Assert-That ($record.originalNotificationPermission -eq $true -and !$record.targets[0].original.Exists) 'Original global permission was not journaled separately from absent registry state.'
$script:toastStatus=@{'windows.immersivecontrolpanel'='DisabledByGroupPolicy'}
$blocked=(Get-TaC9WindowsPreferences).items|Where-Object id -eq 'notifications'
Assert-That (!$blocked.available -and $blocked.canUndo) 'A changed capability hid the saved notification receipt.'
Assert-Throws {Set-TaC9WindowsPreference notifications restore} 'policy controls'
Assert-That ([bool](Read-TaC9RpsTweakBackup $toastDef $toastPath)) 'Failed Undo discarded the saved notification originals.'
$script:toastStatus=$null
Set-TaC9WindowsPreference notifications restore|Out-Null
Assert-That ($script:fixtureToasts -and !$script:registry.ContainsKey($toastKey) -and !$script:registry.ContainsKey($lockKey)) 'Native Settings recreated a value that was originally absent.'
$script:denyNativeToast=$true
Assert-Throws {Set-TaC9WindowsPreference notifications off} 'did not allow'
Assert-That ((Read-TaC9RpsTweakBackup $toastDef $toastPath).phase -eq 'Applying') 'Failed live notification action lost its recovery receipt.'
$script:denyNativeToast=$false
Set-TaC9WindowsPreference notifications restore|Out-Null
$legacy=[pscustomobject]@{schema=1;id='notifications';phase='Applied';targets=@(Get-TaC9RpsTweakLiveTargets $toastDef)}
Write-TaC9RpsTweakBackup $toastDef $toastPath $legacy
$script:registry[$toastKey]=Present DWord 0
Set-TaC9WindowsPreference notifications restore|Out-Null
Assert-That ($script:fixtureToasts -and !$script:registry.ContainsKey($toastKey)) 'Direct legacy Undo changed the live permission.'
Write-TaC9RpsTweakBackup $toastDef $toastPath $legacy
Set-TaC9WindowsPreference notifications off|Out-Null
Assert-That ((Read-TaC9RpsTweakBackup $toastDef $toastPath).originalNotificationPermission -eq $true) 'Updating a legacy preset lost its independent live permission.'
Set-TaC9WindowsPreference notifications restore|Out-Null
Assert-That (!(($rows | Where-Object effect -match 'sign out and back in'))) 'A passive catalog item demands an unconditional sign-out.'
Assert-That (!(($rows | Where-Object id -eq 'file-extensions').effect)) 'File extensions inherited generic restart guidance.'
$master=($defs | Where-Object id -eq 'desktop-icons').targets[0]
$script:registry[$master.path+'|'+$master.name]=Present DWord 1
$before=Get-TaC9WindowsPreferences
Assert-That (($before.items | Where-Object id -eq 'desktop-icons').currentLabel -eq 'On in Windows (Off saved)') 'A stale saved master switch was shown as applied.'
$null=Set-TaC9WindowsPreference desktop-icons off
Assert-That $script:fixtureDesktop.Hidden 'Reapplying a saved choice did not hide the actual desktop.'
$null=Set-TaC9WindowsPreference desktop-icons restore
Assert-That (!$script:fixtureDesktop.Hidden -and (Get-TaC9RpsRegistry $master.path $master.name).Value -eq 1) 'Undo lost the original live desktop or registry state.'
$script:registry.Remove($master.path+'|'+$master.name)
$script:fixtureDesktop.Hidden=$true
$null=Set-TaC9WindowsPreference desktop-icons on
Assert-That (!$script:fixtureDesktop.Hidden) 'An absent HideIcons override prevented showing the desktop.'
$script:refuseDesktop=$true
Assert-Throws {Set-TaC9WindowsPreference desktop-icons restore} 'Explorer did not confirm'
$script:refuseDesktop=$false
$null=Set-TaC9WindowsPreference desktop-icons restore
Assert-That ($script:fixtureDesktop.Hidden -and !(Get-TaC9RpsRegistry $master.path $master.name).Exists) 'A failed Undo lost the original hidden desktop or its absent registry override.'
$script:fixtureDesktop.Hidden=$false
$pc=($defs | Where-Object id -eq 'this-pc').targets[0]
$script:registry[$pc.path+'|'+$pc.name]=Present DWord 1
$null=$script:fixtureDesktop.Icons.Add($pc.name)
$script:refuseDesktop=$true
Assert-Throws {Set-TaC9WindowsPreference this-pc off} 'Explorer did not confirm'
$script:refuseDesktop=$false
$null=Set-TaC9WindowsPreference this-pc off
Assert-That (!$script:fixtureDesktop.Icons.Contains($pc.name)) 'A failed live desktop change could not be retried.'
$null=Set-TaC9WindowsPreference this-pc restore
$script:registry.Remove($pc.path+'|'+$pc.name)
$null=$script:fixtureDesktop.Icons.Add($pc.name)
$null=Set-TaC9WindowsPreference this-pc off
$null=Set-TaC9WindowsPreference this-pc restore
Assert-That ($script:fixtureDesktop.Icons.Contains($pc.name) -and !(Get-TaC9RpsRegistry $pc.path $pc.name).Exists) 'Undo lost a previously shown named icon with an absent override.'
$script:fixtureShellFlag=$true
$null=Set-TaC9WindowsPreference 'file-extensions' 'off'
Assert-That (!$script:fixtureShellFlag) 'Applying a folder option did not change its effective flag.'
$null=Set-TaC9WindowsPreference 'file-extensions' 'restore'
Assert-That ($script:fixtureShellFlag -and !(Get-TaC9RpsRegistry 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' 'HideFileExt').Exists) 'Missing original did not retain its captured effective state and registry representation.'
$row=(Get-TaC9WindowsPreferences).items | Where-Object id -eq 'file-extensions'
Assert-That (!$row.value -and $row.currentLabel -eq 'On (Windows default)') 'The live flag for an absent registry value was misreported as an explicit selection.'
foreach ($id in 'file-extensions','hidden-files','item-checkboxes','status-bar') {
    $definition=$defs | Where-Object id -eq $id
    $target=$definition.targets[0]
    $rawKey=$target.path+'|'+$target.name
    $script:registry[$rawKey]=Present DWord $target.values.on
    if ($id -eq 'file-extensions') {$script:fixtureShellFlag=$false} else {$script:folderFlags[$id]=$false}
    $row=(Get-TaC9WindowsPreferences).items | Where-Object id -eq $id
    Assert-That (!$row.value -and $row.currentLabel -eq 'Off in Windows (On saved)') ("Stale registry masked the native Explorer state for "+$id)
    Set-TaC9WindowsPreference $id on | Out-Null
    Assert-That (Get-TaC9PreferenceShellFlag $id) ("Selecting the saved value did not update Explorer for "+$id)
    Set-TaC9WindowsPreference $id restore | Out-Null
    Assert-That (!(Get-TaC9PreferenceShellFlag $id) -and (Get-TaC9RpsRegistry $target.path $target.name).Value -eq $target.values.on) ("Undo failed to restore independent shell and registry originals for "+$id)
    $script:registry.Remove($rawKey)
}
$widgetPolicy='HKLM:\SOFTWARE\Policies\Microsoft\Dsh|AllowNewsAndInterests'
Set-TaC9WindowsPreference widgets-button on | Out-Null
$script:widgetsPackage=$false
$widget=(Get-TaC9WindowsPreferences).items | Where-Object id -eq 'widgets-button'
Assert-That (!$widget.available -and $widget.canUndo -and $widget.reason -match 'Web Experience Pack') 'A missing Widgets package still offered Apply or hid Restore.'
Assert-Throws {Set-TaC9WindowsPreference widgets-button off} 'Web Experience Pack'
Set-TaC9WindowsPreference widgets-button restore | Out-Null
$script:widgetsPackage=$true
$script:registry[$widgetPolicy]=Present DWord 0
Assert-Throws {Set-TaC9WindowsPreference widgets-button on} 'policy'
$script:registry.Remove($widgetPolicy)
$script:nvidiaState='DeviceError'
Assert-Throws {Set-TaC9WindowsPreference dlss-indicator all} 'device error'
$script:nvidiaState='Unknown'
Assert-Throws {Set-TaC9WindowsPreference dlss-indicator all} 'could not verify'
$script:nvidiaState='Absent'
Assert-Throws {Set-TaC9WindowsPreference dlss-indicator all} 'Requires an active'
$script:nvidiaState='Working'
Assert-That (!(Get-TaC9PreferenceCapabilities $script:platform @('NVIDIA')).NVIDIA) 'A working NVIDIA adapter should allow DLSS controls.'
$clipboardPath='HKCU:\Software\Microsoft\Clipboard|EnableClipboardHistory'
$script:registry[$clipboardPath]=Present DWord 1
$script:refuseClipboard=$true
$clip=(Get-TaC9WindowsPreferences).items | Where-Object id -eq 'clipboard-history'
Assert-That ($clip.available -and !$clip.value -and $clip.currentLabel -eq 'Off in Windows (On saved)' -and !$clip.canUndo) 'A blocked clipboard setting was displayed as On.'
$writesBefore=$script:writes
$attempt=Set-TaC9WindowsPreference 'clipboard-history' 'on'
Assert-That ($attempt.status -eq 'Choice saved.' -and $attempt.effect -and $script:writes -eq $writesBefore) 'A blocked, previously saved setting was reported as an applied no-op or rewritten.'
Assert-That (!((Get-TaC9WindowsPreferences).items | Where-Object id -eq 'clipboard-history').canUndo) 'A retry without a write invented an original clipboard state.'
$script:refuseClipboard=$false
$attempt=Set-TaC9WindowsPreference 'clipboard-history' 'on'
Assert-That ($attempt.status -eq 'Choice applied and verified.' -and ((Get-TaC9WindowsPreferences).items | Where-Object id -eq 'clipboard-history').value -eq 'on') 'Effective clipboard state did not update on retry.'
$attempt=Set-TaC9WindowsPreference 'clipboard-history' 'on'
Assert-That ($attempt.status -eq 'Windows already has this choice.' -and !$attempt.effect) 'A genuine clipboard no-op showed a pending change.'
$script:registry[$clipboardPath]=Present DWord 0
$clip=(Get-TaC9WindowsPreferences).items | Where-Object id -eq 'clipboard-history'
Assert-That (!$clip.value -and $clip.currentLabel -eq 'On in Windows (Off saved)') 'A stale saved Off value hid the active On setting.'
$null=$script:registry.Remove($clipboardPath)
$clip=(Get-TaC9WindowsPreferences).items | Where-Object id -eq 'clipboard-history'
Assert-That ($clip.value -eq 'windows-default' -and $clip.matchesRecommendation -and !$clip.canUndo) 'A missing clipboard override no longer shows the Windows default.'
$gameKey='HKCU:\Software\Microsoft\GameBar'
$script:registry["$gameKey|AutoGameModeEnabled"]=Present DWord 1
$nativeGame=(Get-TaC9WindowsPreferences).items | Where-Object id -eq 'game-mode'
Assert-That ($nativeGame.value -eq 'on' -and $nativeGame.matchesRecommendation -and !$nativeGame.canUndo) 'Game Mode changed in Windows Settings was reported as mixed.'
$script:registry["$gameKey|AllowAutoGameMode"]=Present DWord 1
$script:registry["$gameKey|AutoGameModeEnabled"]=Present DWord 0
$nativeGame=(Get-TaC9WindowsPreferences).items | Where-Object id -eq 'game-mode'
Assert-That ($nativeGame.value -eq 'off' -and !$nativeGame.matchesRecommendation) 'An older secondary Game Mode entry overrode the native switch.'
$hagsDef=$defs | Where-Object id -eq 'gpu-scheduling'
$hagsTarget=$hagsDef.targets[0]
$script:registry[$hagsTarget.path+'|'+$hagsTarget.name]=(Present DWord 1)
$script:hags=$true
$external=(Get-TaC9WindowsPreferences).items | Where-Object id -eq 'gpu-scheduling'
Assert-That ($external.value -ceq 'off' -and !$external.canUndo) 'A preference changed outside the Suite was not read back.'
$unchanged=Set-TaC9WindowsPreference gpu-scheduling off
Assert-That ($unchanged.status -eq 'This choice is already saved.' -and !$unchanged.effect -and $unchanged.message -notmatch 'restart') 'A saved GPU value claimed a verified driver state or requested an unnecessary restart.'
$changedGpu=Set-TaC9WindowsPreference gpu-scheduling on
Assert-That ($changedGpu.effect -eq 'Restart Windows to apply this setting.') 'A changed hardware scheduling choice lost its restart guidance.'
Assert-That ($changedGpu.status -eq 'Choice saved.') 'Hardware scheduling must only report the saved choice before restart.'
Set-TaC9WindowsPreference gpu-scheduling restore | Out-Null
$script:registry.Clear()
$script:writes=0
$counts=@{}
foreach ($g in ($rows | Group-Object category)) { $counts[$g.Name]=$g.Count }
Assert-That ($counts.Desktop -eq 7 -and $counts.Gaming -eq 7 -and $counts.Preferences -eq 25 -and $counts.'System features' -eq 8) 'A feature category is incomplete.'
Assert-That (($rows | Where-Object id -eq 'battery-percent').available -eq $false) 'Battery setting was offered without a battery.'
Assert-That (($rows | Where-Object id -eq 'classic-menu').value -eq 'off') 'Default modern menu should show a concrete switch state.'
Assert-Throws { Set-TaC9WindowsPreference unknown on } 'Unknown Windows preference'
Assert-Throws { Set-TaC9WindowsPreference game-mode restore } 'No original value'
Assert-Throws { Set-TaC9WindowsPreference game-mode 'on;anything' } 'Unknown preference option'
$script:hags=$false
Assert-Throws { Set-TaC9WindowsPreference gpu-scheduling on } 'report support'
Assert-That ($script:writes -eq 0) 'Rejected operation unexpectedly changed a value.'

$theme=($defs | Where-Object id -eq 'dark-mode').targets[0].path
$script:shellRefresh=@()
$script:registry["$theme|AppsUseLightTheme"]=(Present ExpandString '%UNCHANGED%')
Set-TaC9WindowsPreference dark-mode on | Out-Null
Assert-That ((Get-TaC9RpsRegistry $theme AppsUseLightTheme).Kind -eq 'DWord') 'Preference was not written with the expected type.'
$numWrites=$script:writes
Set-TaC9WindowsPreference dark-mode on | Out-Null
Assert-That ($script:writes -eq $numWrites) 'Reapplying a choice was not idempotent.'
Assert-That ($script:shellRefresh.Count -eq 1 -and $script:shellRefresh[0] -eq 'dark-mode') 'An unchanged theme unnecessarily notified the Windows shell.'
Set-TaC9WindowsPreference dark-mode off | Out-Null
$updated=(Get-TaC9WindowsPreferences).items | Where-Object id -eq 'dark-mode'
Assert-That ($updated.canUndo -and $updated.value -eq 'off') 'Inventory did not reflect the verified change.'
Set-TaC9WindowsPreference dark-mode restore | Out-Null
$restored=Get-TaC9RpsRegistry $theme AppsUseLightTheme
Assert-That ($restored.Kind -ceq 'ExpandString' -and $restored.Value -ceq '%UNCHANGED%' -and !(Get-TaC9RpsRegistry $theme SystemUsesLightTheme).Exists) 'Original type and missing member did not round trip.'
Assert-Throws { Set-TaC9WindowsPreference dark-mode restore } 'No original value'
$script:deferShellRefresh=$true
$firstTheme=Set-TaC9WindowsPreference dark-mode on
Assert-That ($firstTheme.effect -match 'refresh' -and $firstTheme.message -notmatch 'sign out') 'A delayed shell refresh lost its fallback guidance.'
$script:deferShellRefresh=$false
$retryTheme=Set-TaC9WindowsPreference dark-mode on
Assert-That (!$retryTheme.effect -and $retryTheme.status -eq 'Choice saved.') 'Refresh delivery claimed an observed theme change.'
$script:deferShellRefresh=$true
$delayedUndo=Set-TaC9WindowsPreference dark-mode restore
Assert-That ($delayedUndo.status -eq 'Original values restored.' -and $delayedUndo.effect -match 'refresh') 'A pending refresh claimed complete visual restoration.'
$script:deferShellRefresh=$false
Set-TaC9WindowsPreference dark-mode restore | Out-Null
Assert-Throws { Set-TaC9WindowsPreference dark-mode restore } 'No original value'

$script:failingName='MouseThreshold1'
$pointerOff=(Get-TaC9WindowsPreferences).items | Where-Object id -eq 'pointer-precision'
Assert-That ($pointerOff.value -eq 'off' -and $pointerOff.matchesRecommendation) 'Nonzero thresholds hid the acceleration-off state from Windows.'
$script:fixtureMouse=@(7,11,1)
$pointerOn=(Get-TaC9WindowsPreferences).items | Where-Object id -eq 'pointer-precision'
Assert-That ($pointerOn.value -eq 'on' -and !$pointerOn.matchesRecommendation) 'Inventory ignored pointer acceleration changed by Windows.'
Assert-Throws { Set-TaC9WindowsPreference pointer-precision off } 'simulated access'
$script:failingName=''
$mouse=($defs | Where-Object id -eq 'pointer-precision').targets[0].path
Assert-That ((Get-TaC9RpsRegistry $mouse MouseSpeed).Exists) 'Fixture did not interrupt a partially written group.'
Set-TaC9WindowsPreference pointer-precision restore | Out-Null
Assert-That (!(Get-TaC9RpsRegistry $mouse MouseSpeed).Exists) 'Failed group could not be restored.'
Assert-That (($script:fixtureMouse -join ',') -eq '7,11,1') 'Interrupted write lost the original session pointer state.'
$script:refuseMouseChange=$true
Assert-Throws { Set-TaC9WindowsPreference pointer-precision off } 'fixture session refused pointer update'
$script:refuseMouseChange=$false
Set-TaC9WindowsPreference pointer-precision off | Out-Null
Assert-That (($script:fixtureMouse -join ',') -eq '0,0,0') 'The pointer runtime change was skipped on retry.'
$script:fixtureMouse=@(2,4,1)
Set-TaC9WindowsPreference pointer-precision off | Out-Null
Assert-That (($script:fixtureMouse -join ',') -eq '0,0,0') 'A matching registry masked stale live pointer acceleration.'
Set-TaC9WindowsPreference pointer-precision restore | Out-Null
Assert-That (($script:fixtureMouse -join ',') -eq '7,11,1' -and !(Get-TaC9RpsRegistry $mouse MouseSpeed).Exists) 'Undo lost independent session or registry pointer state.'
# A pre-update receipt may predate capture of the active session. Explicit
# registry values are usable, but missing originals cannot establish a triple.
$pointerDef=$defs | Where-Object id -eq 'pointer-precision'
$pointerBackup=Get-TaC9PreferenceBackupRoot
foreach ($hasLegacyValues in @($true,$false)) {
    if ($hasLegacyValues) {
        $script:registry["$mouse|MouseSpeed"]=Present String '2'
        $script:registry["$mouse|MouseThreshold1"]=Present String '3'
        $script:registry["$mouse|MouseThreshold2"]=Present String '12'
    } else {
        foreach ($key in @('MouseSpeed','MouseThreshold1','MouseThreshold2')) { $script:registry.Remove("$mouse|$key") }
    }
    Set-TaC9WindowsPreference pointer-precision off | Out-Null
    $legacy=Read-TaC9RpsTweakBackup $pointerDef $pointerBackup
    $legacy.PSObject.Properties.Remove('originalMouseParameters')
    Write-TaC9RpsTweakBackup $pointerDef $pointerBackup $legacy
    $oldUndo=Set-TaC9WindowsPreference pointer-precision restore
    if ($hasLegacyValues) {
        Assert-That (($script:fixtureMouse -join ',') -eq '3,12,2' -and !$oldUndo.effect) 'Legacy pointer backup lost the explicit thresholds on restore.'
    } else {
        Assert-That (($script:fixtureMouse -join ',') -eq '0,0,0' -and $oldUndo.effect -match 'older backup') 'Legacy restore invented missing runtime values.'
    }
}

$keys=($defs | Where-Object id -eq 'num-lock').targets
$script:registry[($keys[0].path+'|InitialKeyboardIndicators')]=(Present String '2147483648')
$script:registry[($keys[1].path+'|InitialKeyboardIndicators')]=(Present String '7')
Set-TaC9WindowsPreference num-lock on | Out-Null
Assert-That $script:fixtureNumLock 'The requested Num Lock session state was not applied.'
Assert-That ((Get-TaC9RpsRegistry $keys[0].path InitialKeyboardIndicators).Value -ceq '2147483650') 'Upper indicator bits were overwritten.'
Set-TaC9WindowsPreference num-lock off | Out-Null
Assert-That (!$script:fixtureNumLock) 'Turning off Num Lock did not clear the session toggle.'
Assert-That ((Get-TaC9RpsRegistry $keys[1].path InitialKeyboardIndicators).Value -ceq '5') 'Non-Num Lock switches were overwritten.'
Set-TaC9WindowsPreference num-lock restore | Out-Null
Assert-That ((Get-TaC9RpsRegistry $keys[1].path InitialKeyboardIndicators).Value -ceq '7') 'Original Num Lock state was lost.'
Assert-That (!$script:fixtureNumLock) 'Undo must restore the independent original toggle even if the original registry bit was on.'
$script:refuseKeyInput=$true
Assert-Throws { Set-TaC9WindowsPreference num-lock on } 'fixture session refused input'
$registryOnly=Read-TaC9RpsTweakBackup ($defs|Where-Object id -eq 'num-lock') (Get-TaC9PreferenceBackupRoot)
Assert-That ($registryOnly.phase -eq 'Applying' -and $registryOnly.originalNumLock -is [bool] -and !$registryOnly.originalNumLock) 'Interrupted keyboard change was not recoverable.'
$script:refuseKeyInput=$false
Set-TaC9WindowsPreference num-lock on | Out-Null
Assert-That $script:fixtureNumLock 'Retry did not finish the session toggle when registry writes already matched.'
Set-TaC9WindowsPreference num-lock restore | Out-Null
Assert-That (!$script:fixtureNumLock) 'Undo after retry did not return to original session state.'

$script:platform.Build=22621; $script:platform.Revision=1000
$script:battery=$true
$caps=Get-TaC9PreferenceCapabilities $script:platform @('Battery')
Assert-That ($caps.Battery -and $caps.Clock -and $caps.EndTask) 'Earlier Windows revisions offered unsupported features.'
$search=Get-TaC9PreferenceDefinitions $script:platform | Where-Object id -eq 'taskbar-search'
Assert-That ($search.options.Count -eq 2) 'Old Windows search UI offered newer appearances.'

$iconFile=Join-Path ([IO.Path]::GetTempPath()) ([Guid]::NewGuid().ToString('N')+'.ico')
function Get-TaC9PreferenceIconPath { $iconFile }
try {
    Initialize-TaC9PreferenceIcon
    Initialize-TaC9PreferenceIcon
    Add-Type -AssemblyName System.Drawing
    $icon=New-Object Drawing.Icon $iconFile
    try { Assert-That ($icon.Width -eq 1 -and $icon.Height -eq 1) 'Transparent icon could not be read by Windows.' } finally { $icon.Dispose() }
    [IO.File]::WriteAllText($iconFile,'unrelated')
    Assert-Throws { Initialize-TaC9PreferenceIcon } 'could not be verified'
    Assert-That ([IO.File]::ReadAllText($iconFile) -ceq 'unrelated') 'Existing file was overwritten.'
} finally { [IO.File]::Delete($iconFile) }
'PASS: 47 settings, 46 owner recommendations, exact grouped and default values, compatibility gates, backup/restore, retries, and persistent icon.'
