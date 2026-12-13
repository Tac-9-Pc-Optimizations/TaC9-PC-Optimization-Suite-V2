# Additional groups applied by the main Personal Settings button. Registry targets
# and operations are fixed in the worker, never supplied by the WebView or backup.
function Get-TaC9RpsGroupRegistry {
    $machine='HKLM:\SOFTWARE'
    $user='HKCU:\Software\Microsoft'
    $explorer=$user+'\Windows\CurrentVersion\Explorer'
    $edge=$machine+'\Policies\Microsoft\Edge'
    $control='HKLM:\SYSTEM\CurrentControlSet\Control'
    $views='HKCU:\Software\Classes\Local Settings\Software\Microsoft\Windows\Shell'
    $definitions=@(
        ,@('Search suggestions','HKCU:\Software\Policies\Microsoft\Windows\Explorer','DisableSearchBoxSuggestions',1)
        ,@('Local Windows Search',($machine+'\Policies\Microsoft\Windows\Windows Search'),'ConnectedSearchUseWeb',0)
        ,@('Local Windows Search',($machine+'\Policies\Microsoft\Windows\Windows Search'),'DisableWebSearch',1)
        ,@('Local Windows Search',($machine+'\Policies\Microsoft\Windows\Windows Search'),'EnableDynamicContentInWSB',0)
        ,@('Location consent',($machine+'\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore\location'),'Value','Deny')
        ,@('Location sensor',($machine+'\Microsoft\Windows NT\CurrentVersion\Sensor\Overrides\{BFA794E4-F964-4FDB-90F6-51056BFE4B44}'),'SensorPermissionState',0)
        ,@('Offline maps','HKLM:\SYSTEM\Maps','AutoUpdateEnabled',0)
        ,@('Online speech',($user+'\Speech_OneCore\Settings\OnlineSpeechPrivacy'),'HasAccepted',0)
        ,@('Personalization',($user+'\Personalization\Settings'),'AcceptedPrivacyPolicy',0)
        ,@('Diagnostic data',($machine+'\Microsoft\Windows\CurrentVersion\Policies\DataCollection'),'AllowTelemetry',0)
        ,@('Feedback requests',($user+'\Siuf\Rules'),'NumberOfSIUFInPeriod',0)
        ,@('Feedback requests',($user+'\Siuf\Rules'),'PeriodInNanoSeconds',$null)
        ,@('Copilot user policy','HKCU:\Software\Policies\Microsoft\Windows\WindowsCopilot','TurnOffWindowsCopilot',1)
        ,@('Copilot machine policy',($machine+'\Policies\Microsoft\Windows\WindowsCopilot'),'TurnOffWindowsCopilot',1)
        ,@('Edge shortcut',($machine+'\Policies\Microsoft\EdgeUpdate'),'CreateDesktopShortcutDefault',0)
        ,@('Edge extension policy',($edge+'\ExtensionInstallBlocklist'),'1','ofefcgjbeghpigppfmkologfjadafddi')
        ,@('Explorer folder type',($views+'\Bags\AllFolders\Shell'),'FolderType','NotSpecified')
        ,@('Explorer Gallery pin','HKCU:\Software\Classes\CLSID\{f874310e-b6b7-47dc-bc84-b9e6b38f5903}','System.IsPinnedToNameSpaceTree',0)
        ,@('Explorer starts in This PC',($explorer+'\Advanced'),'LaunchTo',1)
        ,@('Hibernation menu',($machine+'\Microsoft\Windows\CurrentVersion\Explorer\FlyoutMenuSettings'),'ShowHibernateOption',0)
        ,@('Hibernation',($control+'\Session Manager\Power'),'HibernateEnabled',0)
        ,@('Background app access',($user+'\Windows\CurrentVersion\BackgroundAccessApplications'),'GlobalUserDisabled',$null)
        ,@('Automatic Storage Sense',($user+'\Windows\CurrentVersion\StorageSense\Parameters\StoragePolicy'),'01',0)
        ,@('Firmware app execution',($control+'\Session Manager'),'DisableWpbtExecution',1)
    )
    foreach ($name in 'PersonalizationReportingEnabled','ShowRecommendationsEnabled','UserFeedbackAllowed','AlternateErrorPagesEnabled','EdgeCollectionsEnabled','EdgeShoppingAssistantEnabled','MicrosoftEdgeInsiderPromotionEnabled','ShowMicrosoftRewards','WebWidgetAllowed','DiagnosticData','EdgeAssetDeliveryServiceEnabled','WalletDonationEnabled','DefaultBrowserSettingsCampaignEnabled') {
        $definitions+=,@('Microsoft Edge',$edge,$name,0)
    }
    foreach ($name in 'HideFirstRunExperience','ConfigureDoNotTrack') { $definitions+=,@('Microsoft Edge',$edge,$name,1) }
    foreach ($row in $definitions) {
        $kind=if ($null -eq $row[3]) { '' } elseif ($row[3] -is [string]) { 'String' } else { 'DWord' }
        [pscustomobject]@{ Label=$row[0]; Path=$row[1]; Name=$row[2]; Desired=[pscustomobject]@{ Exists=($null -ne $row[3]); Kind=$kind; Value=$row[3] } }
    }
}

function Get-TaC9RpsAiVisibility {
    param($Before)
    if (!$Before.Exists -or [string]::IsNullOrWhiteSpace($Before.Value)) { return 'hide:aicomponents' }
    if ($Before.Kind -ne 'String' -or $Before.Value -notmatch '^(hide|showonly):(.*)$') { throw 'Windows has an unrecognized Settings visibility policy.' }
    $mode=$Matches[1]; $pages=@($Matches[2] -split ';' | Where-Object { $_ -and $_ -ne 'aicomponents' })
    if ($mode -eq 'hide') { return ('hide:'+(($pages+@('aicomponents')) -join ';')) }
    if (!$pages.Count) { throw 'The existing policy only allows the AI page. Its restrictions were preserved.' }
    return ('showonly:'+($pages -join ';'))
}

function Get-TaC9RpsAiPackages {
    # Microsoft package family publisher IDs. A similarly named third-party app
    # or a shared dependency must never become eligible for this preset.
    $allowed=@('Microsoft.WidgetsPlatformRuntime','MicrosoftWindows.Client.WebExperience','Microsoft.MicrosoftOfficeHub','Microsoft.Windows.Ai.Copilot.Provider','Microsoft.Copilot','Microsoft.Windows.Copilot','Microsoft.Windows.Ai.Copilot','Microsoft.365Copilot')
    $installed=@(Get-AppxPackage -AllUsers -PackageTypeFilter Bundle,Main -ErrorAction Stop | Where-Object {
        $allowed -contains $_.Name -and $_.PublisherId -in 'cw5n1h2txyewy','8wekyb3d8bbwe' -and !$_.IsFramework -and !$_.IsResourcePackage
    })
    $bundles=@($installed | Where-Object IsBundle | ForEach-Object PackageFamilyName)
    foreach ($pkg in $installed) {
        if (!$pkg.IsBundle -and $bundles -contains $pkg.PackageFamilyName) { continue }
        [pscustomobject]@{Id=$pkg.PackageFullName;Name=$pkg.Name;Kind='Installed'; Removable=(-not $pkg.NonRemovable)}
    }
    foreach ($pkg in @(Get-AppxProvisionedPackage -Online -ErrorAction Stop)) {
        if ($allowed -contains $pkg.DisplayName -and $pkg.PackageName -match '_(cw5n1h2txyewy|8wekyb3d8bbwe)$') {
            [pscustomobject]@{Id=$pkg.PackageName;Name=$pkg.DisplayName;Kind='Provisioned';Removable=$true}
        }
    }
}

function Get-TaC9RpsHibernation {
    if (-not ('TaC9.PersonalHibernation' -as [type])) {
        Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
namespace TaC9 {
    public static class PersonalHibernation {
        // SYSTEM_POWER_CAPABILITIES, Windows 10/11 SDK.
        [StructLayout(LayoutKind.Explicit, Size=76)]
        private struct Capabilities {
            [FieldOffset(8)] public byte FilePresent;
            [FieldOffset(22)] public byte FileType;
        }
        [DllImport("powrprof.dll", SetLastError=true)]
        [return: MarshalAs(UnmanagedType.U1)]
        private static extern bool GetPwrCapabilities(out Capabilities caps);
        public static int ReadType() {
            Capabilities caps;
            if (!GetPwrCapabilities(out caps)) throw new System.ComponentModel.Win32Exception();
            if (caps.FilePresent == 0) return 0;
            if (caps.FileType != 1 && caps.FileType != 2) throw new InvalidOperationException("Unknown hibernation file type.");
            return caps.FileType;
        }
    }
}
'@
    }
    $size=Get-TaC9RpsRegistry 'HKLM:\SYSTEM\CurrentControlSet\Control\Power' 'HiberFileSizePercent'
    [pscustomobject]@{ FileType=[TaC9.PersonalHibernation]::ReadType(); Size=$size }
}

function Get-TaC9RpsSampleConsent {
    $value=(Get-MpPreference -ErrorAction Stop).SubmitSamplesConsent
    if ($null -eq $value -or [int]$value -notin 0,1,2,3) { throw 'Windows did not report its sample consent setting.' }
    return [int]$value
}

function Add-TaC9RpsGroupOperations {
    param($Operations,$Warnings,[bool]$XboxCompatible=$false)
    $platform=Get-TaC9RpsPlatform
    if (!$platform.KnownWindows) { $Warnings.Add('Privacy, app, Explorer and power groups require a supported Windows client.'); return }
    # Reset the view database before setting AllFolders\Shell\FolderType.
    $Operations.Add([pscustomobject]@{Id='personal-explorer-views';Type='ExplorerViews';Label='Reset saved Explorer folder views'})
    try {
        $managed=Get-TaC9RpsRegistry 'HKLM:\SOFTWARE\Policies\Microsoft\Windows Defender\Spynet' 'SubmitSamplesConsent'
        if ($managed.Exists) { $Warnings.Add('Defender sample consent is managed by policy.') }
        else {
            $consent=Get-TaC9RpsSampleConsent
            if ($consent -in 1,3) { $Operations.Add([pscustomobject]@{Id='personal-sample-consent';Type='SampleConsent';Label='Ask before sending Defender samples';Before=$consent}) }
        }
    } catch { $Warnings.Add('Defender sample consent unavailable: '+$_.Exception.Message) }
    foreach ($definition in @(Get-TaC9RpsGroupRegistry)) {
        if ($XboxCompatible -and (Test-TaC9RpsXboxProtectedTarget $definition)) { continue }
        $label=$definition.Label+' / '+$definition.Name
        try {
            $before=Get-TaC9RpsRegistry $definition.Path $definition.Name
            Assert-TaC9RpsRegistryState $before
        } catch {
            $Warnings.Add($label+' skipped because its original value could not be saved: '+$_.Exception.Message)
            continue
        }
        $Operations.Add([pscustomobject]@{Id=('group-'+$Operations.Count);Type='GroupRegistry';Label=$label;Path=$definition.Path;Name=$definition.Name;Before=$before})
    }
    if ($platform.Build -ge 22000) {
        $path='HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer'
        try {
            $before=Get-TaC9RpsRegistry $path 'SettingsPageVisibility'
            $null=Get-TaC9RpsAiVisibility $before
            $Operations.Add([pscustomobject]@{Id='personal-ai-page';Type='AiVisibility';Label='Windows AI settings page';Before=$before})
        } catch { $Warnings.Add('Windows AI page skipped: '+$_.Exception.Message) }
    }
    try {
        $packages=@(Get-TaC9RpsAiPackages)
        foreach ($locked in @($packages | Where-Object { !$_.Removable })) { $Warnings.Add('Windows protects this app: '+$locked.Name) }
        $selected=@($packages | Where-Object Removable | ForEach-Object { $_.Kind+'|'+$_.Id } | Sort-Object -Unique)
        if ($selected.Count) { $Operations.Add([pscustomobject]@{Id='personal-ai-apps';Type='AiPackages'; Label='Remove installed Widgets, Copilot and Office Hub packages';Packages=$selected}) }
    } catch { $Warnings.Add('App package inventory unavailable: '+$_.Exception.Message) }
    try {
        $state=Get-TaC9RpsHibernation
        if ($state.FileType -gt 0) {
            $op=[pscustomobject]@{Id='personal-hibernation';Type='Hibernation';Label='Turn off hibernation';Before=$state}
            Assert-TaC9RpsGroupOperation $op
            $Operations.Add($op)
        }
    } catch { $Warnings.Add('Hibernation skipped: '+$_.Exception.Message) }
}

function Assert-TaC9RpsGroupOperation {
    param($Operation)
    switch ($Operation.Type) {
        'GroupRegistry' {
            $definition=@(Get-TaC9RpsGroupRegistry | Where-Object { $_.Path -eq $Operation.Path -and $_.Name -eq $Operation.Name })
            if ($definition.Count -ne 1) { throw 'Unknown Personal Settings registry target.' }
            Assert-TaC9RpsRegistryState $Operation.Before
        }
        'AiVisibility' {
            if ($Operation.Id -ne 'personal-ai-page') { throw 'Invalid AI visibility operation.' }
            Assert-TaC9RpsRegistryState $Operation.Before
            $null=Get-TaC9RpsAiVisibility $Operation.Before
        }
        'ExplorerViews' { if ($Operation.Id -ne 'personal-explorer-views') { throw 'Invalid folder view operation.' } }
        'SampleConsent' { if ($Operation.Id -ne 'personal-sample-consent' -or $Operation.Before -notin 1,3) { throw 'Invalid sample consent backup.' } }
        'AiPackages' {
            if ($Operation.Id -ne 'personal-ai-apps' -or !@($Operation.Packages).Count -or @($Operation.Packages).Count -gt 256) { throw 'Invalid app removal inventory.' }
            foreach ($id in $Operation.Packages) { if ($id -notmatch '^(Installed|Provisioned)\|[a-z0-9._~-]+_(cw5n1h2txyewy|8wekyb3d8bbwe)$') { throw 'Invalid saved package identity.' } }
        }
        'Hibernation' {
            if ($Operation.Id -ne 'personal-hibernation' -or $Operation.Before.FileType -notin 1,2) { throw 'Invalid hibernation backup.' }
            $size=$Operation.Before.Size
            Assert-TaC9RpsRegistryState $size
            if ($size.Exists -and ($size.Kind -ne 'DWord' -or [int]$size.Value -lt 0 -or [int]$size.Value -gt 100)) { throw 'Invalid hibernation size.' }
        }
        default { throw 'Unknown Personal Settings group operation.' }
    }
}

function Set-TaC9RpsGroupOperation {
    param($Operation,[bool]$Restore)
    Assert-TaC9RpsGroupOperation $Operation
    switch ($Operation.Type) {
        'SampleConsent' {
            $managed=Get-TaC9RpsRegistry 'HKLM:\SOFTWARE\Policies\Microsoft\Windows Defender\Spynet' 'SubmitSamplesConsent'
            if ($managed.Exists) { return [pscustomobject]@{State='WARN';Verified=$false;Detail='Windows policy manages Defender sample consent.'} }
            $desired=if ($Restore) { [int]$Operation.Before } else { 0 }
            try {
                if ((Get-TaC9RpsSampleConsent) -ne $desired) {
                    Set-MpPreference -SubmitSamplesConsent $desired -ErrorAction Stop
                    if ((Get-TaC9RpsSampleConsent) -ne $desired) { throw 'Windows did not confirm a change.' }
                }
            } catch { return [pscustomobject]@{State='WARN';Verified=$false;Detail=('Defender sample consent: '+$_.Exception.Message)} }
        }
        'GroupRegistry' {
            $definition=Get-TaC9RpsGroupRegistry | Where-Object { $_.Path -eq $Operation.Path -and $_.Name -eq $Operation.Name }
            $target=if ($Restore) { $Operation.Before } else { $definition.Desired }
            if (!(Test-TaC9RpsTweakStateEqual (Get-TaC9RpsRegistry $definition.Path $definition.Name) $target)) { Set-TaC9RpsRegistry $definition.Path $definition.Name $target }
        }
        'AiVisibility' {
            $path='HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer'
            $live=Get-TaC9RpsRegistry $path 'SettingsPageVisibility'
            $target=if ($Restore) { $Operation.Before } else { [pscustomobject]@{ Exists=$true;Kind='String';Value=(Get-TaC9RpsAiVisibility $live) } }
            if (!(Test-TaC9RpsTweakStateEqual $live $target)) { Set-TaC9RpsRegistry $path 'SettingsPageVisibility' $target }
        }
        'ExplorerViews' {
            if ($Restore) { return [pscustomobject]@{State='WARN';Detail='Explorer layout preferences were restored where captured. Reset folder-view history cannot be recovered.'} }
            foreach ($name in 'Bags','BagMRU') {
                $root='Registry::HKEY_CURRENT_USER\Software\Classes\Local Settings\Software\Microsoft\Windows\Shell'
                $path=$root+'\'+$name
                if (Test-Path -LiteralPath $path -ErrorAction Stop) {
                    $resolved=(Get-Item -LiteralPath $path -ErrorAction Stop).Name
                    if (('Registry::'+$resolved) -ine $path) { throw 'Explorer view database path did not match its fixed location.' }
                    Remove-Item -LiteralPath $path -Recurse -Force -ErrorAction Stop
                    if (Test-Path -LiteralPath $path -ErrorAction Stop) { throw "Explorer still reports the $name database." }
                }
            }
        }
        'AiPackages' {
            if ($Restore) { return [pscustomobject]@{State='WARN';Detail='Removed Windows apps may need to be reinstalled from their original source.'} }
            $failures=@()
            foreach ($pkg in @(Get-TaC9RpsAiPackages)) {
                if (!$pkg.Removable -or $Operation.Packages -notcontains ($pkg.Kind+'|'+$pkg.Id)) { continue }
                try {
                    if ($pkg.Kind -eq 'Installed') { Remove-AppxPackage -AllUsers -Package $pkg.Id -ErrorAction Stop }
                    else { Remove-AppxProvisionedPackage -Online -PackageName $pkg.Id -ErrorAction Stop | Out-Null }
                } catch { $failures+=($pkg.Name+': '+$_.Exception.Message) }
            }
            $remaining=@(Get-TaC9RpsAiPackages | Where-Object { $Operation.Packages -contains ($_.Kind+'|'+$_.Id) })
            if ($remaining.Count) { throw ('Windows retained '+(($remaining.Name | Sort-Object -Unique) -join ', ')+'. '+($failures -join ' ')) }
        }
        'Hibernation' {
            $type=[int]$Operation.Before.FileType
            $live=Get-TaC9RpsHibernation
            if (!$Restore) {
                if ($live.FileType -ne 0) { $null=Invoke-TaC9RpsNative 'powercfg.exe' @('/hibernate','off') }
                if ((Get-TaC9RpsHibernation).FileType -ne 0) { throw 'Windows still reports a hibernation file.' }
            } else {
                $size=$Operation.Before.Size
                if ($live.FileType -ne $type -or !(Test-TaC9RpsTweakStateEqual $live.Size $size)) {
                    $null=Invoke-TaC9RpsNative 'powercfg.exe' @('/hibernate','on')
                    $null=Invoke-TaC9RpsNative 'powercfg.exe' @('/hibernate','/size','0')
                    $mode=if ($type -eq 1) { 'reduced' } else { 'full' }
                    $null=Invoke-TaC9RpsNative 'powercfg.exe' @('/hibernate','/type',$mode)
                    if ($type -eq 2 -and $size.Exists -and [int]$size.Value -gt 0) { $null=Invoke-TaC9RpsNative 'powercfg.exe' @('/hibernate','/size',([string]$size.Value)) }
                    Set-TaC9RpsRegistry 'HKLM:\SYSTEM\CurrentControlSet\Control\Power' 'HiberFileSizePercent' $size
                }
                if ((Get-TaC9RpsHibernation).FileType -ne $type) { throw 'Windows did not restore the previous hibernation mode.' }
            }
        }
    }
}
