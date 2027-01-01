# Run the actual group planner and dispatcher against in-memory Windows state.
$ErrorActionPreference='Stop'
$src=Join-Path (Split-Path $PSScriptRoot -Parent) 'src'
. (Join-Path $src 'PremiumPersonalSettingsV2.ps1')
. (Join-Path $src 'PremiumPersonalGroups.ps1')
$checks=0
function Check($Value,$Message) { if (!$Value) { throw $Message }; $script:checks++ }
function Refuses($Body,$Message) { $threw=$false; try { & $Body } catch { $threw=$true }; Check $threw $Message }
function Get-TaC9RpsPlatform { [pscustomobject]@{KnownWindows=$true;Build=26200} }
$absent=[pscustomobject]@{Exists=$false;Kind='';Value=$null}
$registry=@{}
function Get-TaC9RpsRegistry($Path,$Name) {
    $key="$Path|$Name"
    if ($key -eq $script:unreadableTarget) { throw [UnauthorizedAccessException]::new('Fixture policy read denied') }
    if ($registry.ContainsKey($key)) { return $registry[$key] }
    return $absent
}
function Set-TaC9RpsRegistry($Path,$Name,$State) {
    if ($State.Exists) { $registry["$Path|$Name"]=$State } else { $registry.Remove("$Path|$Name") }
}
$script:packageReads=0
function Get-TaC9RpsAiPackages { $script:packageReads++; $script:packages }
$pkgId='Microsoft.Copilot_1.0.0.0_x64__8wekyb3d8bbwe'
$script:packages=@([pscustomobject]@{Name='Microsoft.Copilot';Id=$pkgId;Kind='Installed';Removable=$true})
$script:hibernateType=2
$script:sampleConsent=1
function Get-TaC9RpsSampleConsent { $script:sampleConsent }
function Set-MpPreference($SubmitSamplesConsent) { $script:sampleConsent=$SubmitSamplesConsent }
$sizePath='HKLM:\SYSTEM\CurrentControlSet\Control\Power'
$registry["$sizePath|HiberFileSizePercent"]=[pscustomobject]@{Exists=$true;Kind='DWord';Value=75}
function Get-TaC9RpsHibernation { [pscustomobject]@{FileType=$script:hibernateType;Size=(Get-TaC9RpsRegistry $sizePath HiberFileSizePercent)} }
function Invoke-TaC9RpsNative($File,$Arguments) {
    Check ($File -eq 'powercfg.exe' -and $Arguments[0] -eq '/hibernate') 'Unexpected native command'
    switch ($Arguments[1]) {
        'on' { $script:hibernateType=2 }
        'off' { $script:hibernateType=0 }
        '/type' { $script:hibernateType=if ($Arguments[2] -eq 'reduced') {1} else {2} }
        '/size' { Set-TaC9RpsRegistry $sizePath HiberFileSizePercent ([pscustomobject]@{Exists=$true;Kind='DWord';Value=[int]$Arguments[2]}) }
        default { throw 'Unexpected power command' }
    }
}
$views=@{'Registry::HKEY_CURRENT_USER\Software\Classes\Local Settings\Software\Microsoft\Windows\Shell\Bags'=1;'Registry::HKEY_CURRENT_USER\Software\Classes\Local Settings\Software\Microsoft\Windows\Shell\BagMRU'=1}
function Test-Path($LiteralPath) { $views.ContainsKey($LiteralPath) }
function Get-Item($LiteralPath) { [pscustomobject]@{Name=$LiteralPath.Substring(10)} }
function Remove-Item($LiteralPath,[switch]$Recurse,[switch]$Force) {
    Check ($Recurse -and $Force -and $views.ContainsKey($LiteralPath)) 'Unexpected deletion'
    $views.Remove($LiteralPath)
}
function Remove-AppxPackage($Package,[switch]$AllUsers) { Check ($Package -ceq $pkgId -and $AllUsers) 'Unexpected package removal'; $script:packages=@() }
function Remove-AppxProvisionedPackage { throw 'Unexpected provisioned removal' }
$ops=[Collections.Generic.List[object]]::new()
$warnings=[Collections.Generic.List[string]]::new()
Add-TaC9RpsGroupOperations $ops $warnings
Check ($warnings.Count -eq 0) 'Unexpected planning warning'
Check (@($ops | Where-Object Type -eq 'GroupRegistry').Count -eq 39) 'Expected 39 additional policy targets'
Check (@($ops | Where-Object Label -like '*Edge*').Count -eq 17) 'Expected 17 Edge targets'
Check ($ops[0].Type -eq 'ExplorerViews') 'Explorer views must reset before FolderType is set'
Check (@($ops | Where-Object { $_.Type -eq 'AiPackages' -or $_.Id -eq 'personal-ai-apps' }).Count -eq 0) 'The Windows step may not schedule any app removal'
Check (@($ops | Where-Object Type -eq 'AiVisibility').Count -eq 1) 'Keep AI preferences independent of app removal'
foreach ($op in $ops) {
    Assert-TaC9RpsGroupOperation $op
    $null=Invoke-TaC9RpsOperation $op '' $false
}
Check ($script:hibernateType -eq 0 -and $views.Count -eq 0) 'Missing system group'
Check ($script:packageReads -eq 0 -and $script:packages.Count -eq 1) 'Windows changes must leave removable apps untouched before Debloat consent'
Check ($script:sampleConsent -eq 1 -and @($ops | Where-Object Type -eq 'SampleConsent').Count -eq 0) 'Personal Settings leaves sample submission alone'
foreach ($def in Get-TaC9RpsGroupRegistry) { Check (Test-TaC9RpsTweakStateEqual (Get-TaC9RpsRegistry $def.Path $def.Name) $def.Desired) $def.Name }
$reversed=$ops.ToArray(); [array]::Reverse($reversed)
foreach ($op in $reversed) {
    $out=Invoke-TaC9RpsOperation $op '' $true
    if ($op.Type -eq 'ExplorerViews') { Check ($out.State -eq 'WARN') 'Irrecoverable data must have an explicit restore note' }
}
Check ($registry.Count -eq 1 -and $script:hibernateType -eq 2 -and (Get-TaC9RpsRegistry $sizePath HiberFileSizePercent).Value -eq 75) 'Typed restore or hibernation failed'
Check ($script:sampleConsent -eq 1) 'Restoring new backups leaves sample submission alone'
foreach ($original in 1,3) {
    $script:sampleConsent=0
    $old=[pscustomobject]@{Id='personal-sample-consent';Type='SampleConsent';Before=$original}
    Refuses { Invoke-TaC9RpsOperation $old '' $false } 'Old sample consent operation cannot run in Apply'
    Check ($script:sampleConsent -eq 0) 'Rejected operation must not change consent'
    $null=Invoke-TaC9RpsOperation $old '' $true
    Check ($script:sampleConsent -eq $original) 'Restore the actual saved sample consent'
}
$managedKey='HKLM:\SOFTWARE\Policies\Microsoft\Windows Defender\Spynet|SubmitSamplesConsent'
$registry[$managedKey]=[pscustomobject]@{Exists=$true;Kind='DWord';Value=1}
$script:sampleConsent=1
$managed=Invoke-TaC9RpsOperation $old '' $true
Check ($managed.State -eq 'WARN' -and $script:sampleConsent -eq 1) 'Legacy restore respects managed Defender policy'
$registry.Remove($managedKey)
# Compatibility with a saved operation from before the separate Debloat prompt.
$apps=[pscustomobject]@{Id='personal-ai-apps';Type='AiPackages';Packages=@('Installed|'+$pkgId)}
$legacy=Invoke-TaC9RpsOperation $apps '' $true
Check ($legacy.State -eq 'WARN' -and $legacy.Detail -like '*reinstalled*') 'Old app-removal backups must retain their restore warning'
Check ($script:packageReads -eq 0 -and $script:packages.Count -eq 1) 'Restoring an older backup cannot remove apps'
function Remove-AppxPackage($Package,[switch]$AllUsers) { throw 'Fixture app in use' }
$retained=Invoke-TaC9RpsOperation $apps '' $false
Check ($retained.State -eq 'RetainedApps' -and $retained.Detail -match 'Microsoft.Copilot' -and $retained.Detail -match 'Fixture app in use') 'Retained app must be reported after a complete inventory'
$script:packages[0].Removable=$false
Refuses { Invoke-TaC9RpsOperation $apps '' $false } 'A change to package eligibility must stop maintenance'
$script:packages[0].Removable=$true
function Remove-AppxPackage($Package,[switch]$AllUsers) { [Threading.CancellationToken]::new($true).ThrowIfCancellationRequested() }
Refuses { Invoke-TaC9RpsOperation $apps '' $false } 'A canceled uninstall must not look like a retained app'
$script:packages=@()
$bad=[pscustomobject]@{Type='GroupRegistry';Path='HKLM:\Unrelated';Name='Other';Before=$absent}
Refuses { Set-TaC9RpsGroupOperation $bad $false } 'Unrelated registry path was accepted'
Refuses { Get-TaC9RpsAiVisibility ([pscustomobject]@{Exists=$true;Kind='String';Value='showonly:aicomponents'}) } 'Must not lift an existing showonly restriction'
Check ((Get-TaC9RpsAiVisibility ([pscustomobject]@{Exists=$true;Kind='String';Value='hide:about;aicomponents'})) -eq 'hide:about;aicomponents') 'Visibility merge must be idempotent'
$script:unreadableTarget='HKLM:\SOFTWARE\Policies\Microsoft\Edge|ShowMicrosoftRewards'
$ops.Clear()
$warnings.Clear()
Add-TaC9RpsGroupOperations $ops $warnings
Check (@($ops | Where-Object Name -eq 'ShowMicrosoftRewards').Count -eq 0) 'An unreadable original must never be overwritten'
Check (@($ops | Where-Object Name -eq 'ConfigureDoNotTrack').Count -eq 1) 'Later independent settings must still be planned'
Check (@($warnings | Where-Object { $_ -like '*ShowMicrosoftRewards*Fixture policy read denied*' }).Count -eq 1) 'Report the skipped setting and cause'
Write-Output "Passed $checks Personal Settings group checks. All mutations used fixtures."
