. "$PSScriptRoot\_Common.ps1"
Start-TaC9Log "44_TaC9_Start_Search_Suggestion_Protection"
Assert-Admin

Write-Host "=== TaC-_-9s Start / Search Suggestion Protection ===" -ForegroundColor Cyan
Write-Host "Reapplying local-only Search and Start recommendation policies after all runtime servicing." -ForegroundColor Yellow

$targets = @(
    [pscustomobject]@{ Path='HKLM:\SOFTWARE\Policies\Microsoft\Windows\CloudContent'; Name='DisableWindowsConsumerFeatures'; Value=1 },
    [pscustomobject]@{ Path='HKLM:\SOFTWARE\Policies\Microsoft\Windows\CloudContent'; Name='DisableConsumerAccountStateContent'; Value=1 },
    [pscustomobject]@{ Path='HKLM:\SOFTWARE\Policies\Microsoft\Windows\CloudContent'; Name='DisableCloudOptimizedContent'; Value=1 },
    [pscustomobject]@{ Path='HKLM:\SOFTWARE\Policies\Microsoft\Windows\CloudContent'; Name='DisableSoftLanding'; Value=1 },
    [pscustomobject]@{ Path='HKCU:\SOFTWARE\Policies\Microsoft\Windows\Explorer'; Name='DisableSearchBoxSuggestions'; Value=1 },
    [pscustomobject]@{ Path='HKLM:\SOFTWARE\Policies\Microsoft\Windows\Explorer'; Name='HideRecommendedSection'; Value=1 },
    [pscustomobject]@{ Path='HKLM:\SOFTWARE\Policies\Microsoft\Windows\Explorer'; Name='HideRecommendedPersonalizedSites'; Value=1 },
    [pscustomobject]@{ Path='HKLM:\SOFTWARE\Policies\Microsoft\Windows\Explorer'; Name='HideRecentlyAddedApps'; Value=1 },
    [pscustomobject]@{ Path='HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Search'; Name='ConnectedSearchUseWeb'; Value=0 },
    [pscustomobject]@{ Path='HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Search'; Name='DisableWebSearch'; Value=1 },
    [pscustomobject]@{ Path='HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Search'; Name='EnableDynamicContentInWSB'; Value=0 },
    [pscustomobject]@{ Path='HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Search'; Name='AllowCloudSearch'; Value=0 },
    [pscustomobject]@{ Path='HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Search'; Name='AllowSearchToUseLocation'; Value=0 },
    [pscustomobject]@{ Path='HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'; Name='Start_IrisRecommendations'; Value=0 },
    [pscustomobject]@{ Path='HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'; Name='Start_AccountNotifications'; Value=0 },
    [pscustomobject]@{ Path='HKCU:\Software\Microsoft\Windows\CurrentVersion\Search'; Name='BingSearchEnabled'; Value=0 },
    [pscustomobject]@{ Path='HKCU:\Software\Microsoft\Windows\CurrentVersion\Search'; Name='CortanaConsent'; Value=0 },
    [pscustomobject]@{ Path='HKCU:\Software\Microsoft\Windows\CurrentVersion\SearchSettings'; Name='IsDynamicSearchBoxEnabled'; Value=0 },
    [pscustomobject]@{ Path='HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager'; Name='ContentDeliveryAllowed'; Value=0 },
    [pscustomobject]@{ Path='HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager'; Name='OemPreInstalledAppsEnabled'; Value=0 },
    [pscustomobject]@{ Path='HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager'; Name='PreInstalledAppsEnabled'; Value=0 },
    [pscustomobject]@{ Path='HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager'; Name='PreInstalledAppsEverEnabled'; Value=0 },
    [pscustomobject]@{ Path='HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager'; Name='SilentInstalledAppsEnabled'; Value=0 },
    [pscustomobject]@{ Path='HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager'; Name='SoftLandingEnabled'; Value=0 },
    [pscustomobject]@{ Path='HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager'; Name='SystemPaneSuggestionsEnabled'; Value=0 },
    [pscustomobject]@{ Path='HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager'; Name='SubscribedContent-310093Enabled'; Value=0 },
    [pscustomobject]@{ Path='HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager'; Name='SubscribedContent-338388Enabled'; Value=0 },
    [pscustomobject]@{ Path='HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager'; Name='SubscribedContent-338389Enabled'; Value=0 },
    [pscustomobject]@{ Path='HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager'; Name='SubscribedContent-338393Enabled'; Value=0 },
    [pscustomobject]@{ Path='HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager'; Name='SubscribedContent-353694Enabled'; Value=0 },
    [pscustomobject]@{ Path='HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager'; Name='SubscribedContent-353696Enabled'; Value=0 }
)

foreach ($target in $targets) {
    Set-Dword $target.Path $target.Name $target.Value
}

$failed = New-Object System.Collections.Generic.List[string]
foreach ($target in $targets) {
    try {
        $actual = [int64](Get-ItemPropertyValue -LiteralPath $target.Path -Name $target.Name -ErrorAction Stop)
        if ($actual -ne [int64]$target.Value) {
            $failed.Add(("{0}\{1}: expected {2}, read {3}" -f $target.Path, $target.Name, $target.Value, $actual)) | Out-Null
        }
    } catch {
        $failed.Add(("{0}\{1}: {2}" -f $target.Path, $target.Name, $_.Exception.Message)) | Out-Null
    }
}

if ($failed.Count -gt 0) {
    throw ("Start/Search suggestion protection failed read-back: " + ($failed -join '; '))
}

foreach ($name in @('SearchHost','SearchApp','StartMenuExperienceHost')) {
    Get-Process -Name $name -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
}

Write-Host "Start and Search Store/web suggestions are disabled and verified. Microsoft Store access, licensing, and updates remain available." -ForegroundColor Green
Stop-TaC9Log
