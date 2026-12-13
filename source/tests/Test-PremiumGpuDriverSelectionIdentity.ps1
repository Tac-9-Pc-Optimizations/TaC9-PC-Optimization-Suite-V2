[CmdletBinding()]
param()
$ErrorActionPreference='Stop'
$project=Split-Path $PSScriptRoot -Parent
$script:checks=0
function Check($Value,[string]$Message){if(-not $Value){throw $Message};$script:checks++}
function Load-FixtureFunction([string]$Path,[string]$Name){
    $tokens=$null;$errors=$null
    $ast=[Management.Automation.Language.Parser]::ParseFile($Path,[ref]$tokens,[ref]$errors)
    if($errors.Count){throw ('Fixture source does not parse: '+$Path)}
    $definition=@($ast.FindAll({param($n)$n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq $Name},$false))
    if($definition.Count -ne 1){throw ('Expected exactly one function: '+$Name)}
    $definition[0].Extent.Text
}
. ([scriptblock]::Create((Load-FixtureFunction (Join-Path $project 'build\release\prepared-sources\TaC9 GPU Premium.ps1') 'Get-TaC9NvLatestWhqlGameReadyDriver')))
. ([scriptblock]::Create((Load-FixtureFunction (Join-Path $project 'src\PremiumGpuRollback.ps1') 'Get-TaC9PresentNvidiaDisplayDevices')))
. (Join-Path $project 'src\PremiumGpuDriverChoice.ps1')
# Fake UI Automation identifiers only. No real windows, processes or controls
# are inspected or operated; the selector is the actual production function.
Add-Type -TypeDefinition @'
namespace System.Windows.Automation {
 public enum ToggleState { Off=0, On=1, Indeterminate=2 }
 public static class TogglePattern { public static readonly object Pattern=new object(); }
 public static class SelectionPattern { public static readonly object Pattern=new object(); }
}
'@
$script:rootControl=[pscustomobject]@{Fixture=$true}
$script:events=New-Object 'Collections.Generic.List[string]'
$script:gpuA='PCI\VEN_10DE&DEV_1234&SUBSYS_000110DE\4&FIRST&0&0010'
$script:gpuB='PCI\VEN_10DE&DEV_5678&SUBSYS_000210DE\4&SECOND&0&0010'
$script:gpuASameCode='PCI\VEN_10DE&DEV_1234&SUBSYS_000310DE\4&SECOND&0&0010'
$script:packages=@(
 '616.64-desktop-win10-win11-64bit-international-dch-whql',
 '591.22-desktop-win10-win11-64bit-international-dch-whql',
 '616.64-notebook-win10-win11-64bit-international-dch-whql',
 '615.22-desktop-win10-win11-64bit-beta-dch-whql',
 '617.11-desktop-win10-win11-64bit-international-nsd-dch-whql',
 'invalid')
function Reset-Fixture([string]$Mode){
    $script:mode=$Mode;$script:events.Clear()
    $script:pnpReads=0;$script:nameReads=0;$script:mobileReads=0;$script:listReads=0
    $script:setCalls=0;$script:toggleCalls=0;$script:pickerCalls=0;$script:clockReads=0
    $script:postLoadingReads=0;$script:postComboReads=0
    $script:selected=$null;$script:showAll=$Mode -in @('filter-initial-on','filter-stuck')
    $script:TaC9ChooseDriverVersion=$false;$script:TaC9RollbackDriverVersion=$null
    $script:TaC9DriverOnly61742=$false;$script:TaC9DriverOnlySelection=$null
}
function Get-Date {$script:clockReads++;[datetime]::new(2026,9,13,0,0,0,[DateTimeKind]::Utc).AddSeconds($script:clockReads)}
function Start-Sleep {param($Milliseconds,$Seconds)}
function Start-Process {throw 'A selector fixture attempted to launch a real process.'}
function Get-CimInstance {
    param($ClassName,$ErrorAction)
    Check ($ClassName -eq 'Win32_PnPEntity' -and $ErrorAction -eq 'Stop') 'Identity did not use the strict physical PnP query.'
    $script:pnpReads++
    if($script:mode -eq 'inventory-failure'){throw 'Fixture physical inventory failed.'}
    $ids=@($script:gpuA)
    if($script:mode -in @('multi-explicit','multi-ambiguous','multi-resolves','multi-code-swap','case-order')){$ids=@($script:gpuA,$script:gpuB)}
    if($script:mode -eq 'same-code-multi'){$ids=@($script:gpuA,$script:gpuASameCode)}
    if($script:mode -eq 'unplug' -and $script:pnpReads -ge 3){$ids=@()}
    if($script:mode -eq 'hardware-add' -and $script:pnpReads -ge 3){$ids=@($script:gpuA,$script:gpuB)}
    if($script:mode -eq 'same-code-swap' -and $script:pnpReads -ge 3){$ids=@($script:gpuASameCode)}
    if($script:mode -eq 'late-hardware-change' -and $script:setCalls -gt 0){$ids=@($script:gpuB)}
    if($script:mode -eq 'non-nvidia'){$ids=@('PCI\VEN_1002&DEV_1234\FIXTURE')}
    if($script:mode -eq 'case-order' -and $script:pnpReads%2 -eq 0){$ids=@($ids[1].ToLowerInvariant(),$ids[0].ToLowerInvariant())}
    foreach($id in $ids){[pscustomobject]@{Present=$true;PNPDeviceID=$id;PNPClass='Display';CompatibleID=@('PCI\CC_030000')}}
    # These must never become fallback GPU identity, regardless of ordering.
    [pscustomobject]@{Present=$true;PNPDeviceID='PCI\VEN_10DE&DEV_ABCD\AUDIO';PNPClass='Media';CompatibleID=@('PCI\CC_040300')}
    [pscustomobject]@{Present=$false;PNPDeviceID='PCI\VEN_10DE&DEV_DEAD\REMOVED';PNPClass='Display';CompatibleID=@('PCI\CC_030000')}
    [pscustomobject]@{Present=$true;PNPDeviceID='PCI\VEN_8086&DEV_5555\INTEL';PNPClass='Display';CompatibleID=@('PCI\CC_030000')}
}
function Wait-TaC9NvControl {param($Process,$AutomationId,$TimeoutSeconds,$WaitingText)$script:rootControl}
function Get-TaC9NvRoot {param($Process)$script:rootControl}
function Select-TaC9NvRadio {param($Root,$AutomationId)Check ($AutomationId -eq 'RadioPickVersion') 'Wrong driver-selection mode.'}
function Assert-TaC9NvNoError {param($Root)if($script:mode -eq 'late-ui-error' -and $script:setCalls -gt 0){throw 'Fixture NVCleanstall error after selection.'}}
function Get-TaC9NvDeviceCode {param($DeviceName)throw 'The unsafe first-PnP-entry device-code fallback was used.'}
function Get-TaC9NvControlText {
    param($Root,$AutomationId)
    switch($AutomationId){
        'CurrentHardwareMobile' {
            $script:mobileReads++
            if($script:mode -eq 'platform-unresolved'){return ''}
            if($script:mode -eq 'platform-resolves' -and $script:mobileReads -eq 1){return ''}
            if($script:mode -eq 'notebook'){return 'Yes'}
            if($script:mode -eq 'platform-change' -and $script:mobileReads -gt 1){return 'Yes'}
            if($script:mode -eq 'late-platform-change' -and $script:setCalls -gt 0){return 'Yes'}
            return 'No'
        }
        'DeviceName' {
            $script:nameReads++
            if($script:mode -eq 'blank-resolves' -and $script:nameReads -eq 1){return ''}
            if($script:mode -eq 'generic-resolves' -and $script:nameReads -eq 1){return 'Microsoft Basic Display Adapter'}
            if($script:mode -eq 'cosmetic'){if($script:nameReads%2 -eq 1){return 'NVIDIA GeForce RTX Fixture (1234)'}else{return '  NVIDIA Graphics Fixture (1234)  '}}
            if($script:mode -eq 'blank-single'){return ''}
            if($script:mode -eq 'multi-ambiguous'){return 'Microsoft Basic Display Adapter'}
            if($script:mode -eq 'multi-resolves' -and $script:nameReads -le 2){return ''}
            if($script:mode -eq 'wrong-code'){return 'NVIDIA Fixture (FFFF)'}
            if($script:mode -eq 'audio-code'){return 'NVIDIA Fixture (ABCD)'}
            if($script:mode -eq 'stale-code'){return 'NVIDIA Fixture (DEAD)'}
            if($script:mode -eq 'multi-code-swap' -and $script:nameReads -ge 3){return 'NVIDIA Fixture Two (5678)'}
            if($script:mode -eq 'late-code-change' -and $script:setCalls -gt 0){return 'NVIDIA Fixture (FFFF)'}
            return 'NVIDIA GeForce Fixture (1234)'
        }
        'ComboVersionLoading' {
            if($script:mode -in @('post-refresh-settles','post-refresh-empty-selection') -and $script:setCalls -gt 0){$script:postLoadingReads++;if($script:postLoadingReads -le 2){return 'Loading compatible drivers...'}}
            if(($script:mode -eq 'list-loading' -and $script:listReads -gt 0) -or ($script:mode -eq 'late-list-loading' -and $script:setCalls -gt 0)){return 'Loading compatible drivers...'}
            return ''
        }
        default {throw ('Unexpected control text: '+$AutomationId)}
    }
}
function Get-FixtureToggleState {
    if($script:showAll -or ($script:mode -eq 'filter-changed' -and $script:listReads -gt 0) -or ($script:mode -eq 'late-filter-changed' -and $script:setCalls -gt 0)){return [Windows.Automation.ToggleState]::On}
    [Windows.Automation.ToggleState]::Off
}
function Find-TaC9NvControl {
    param($Root,$AutomationId)
    if($AutomationId -eq 'CheckShowAllVersions'){
        if($script:mode -eq 'missing-filter'){return $null}
        $control=[pscustomobject]@{}
        $control|Add-Member ScriptMethod GetCurrentPattern {
            param($Pattern)
            Check ([object]::ReferenceEquals($Pattern,[Windows.Automation.TogglePattern]::Pattern)) 'Wrong compatibility control pattern.'
            $toggle=[pscustomobject]@{}
            $toggle|Add-Member ScriptProperty Current {[pscustomobject]@{ToggleState=(Get-FixtureToggleState)}}
            $toggle|Add-Member ScriptMethod Toggle {$script:toggleCalls++;if($script:mode -ne 'filter-stuck'){$script:showAll=$false}}
            $toggle
        }
        return $control
    }
    if($AutomationId -eq 'ComboVersion'){
        $enabled=-not (($script:mode -eq 'combo-disabled' -and $script:listReads -gt 0) -or ($script:mode -eq 'late-combo-disabled' -and $script:setCalls -gt 0))
        if($script:mode -eq 'post-combo-settles' -and $script:setCalls -gt 0){$script:postComboReads++;if($script:postComboReads -le 2){$enabled=$false}}
        $control=[pscustomobject]@{Current=[pscustomobject]@{IsEnabled=$enabled}}
        $control|Add-Member ScriptMethod GetCurrentPattern {
            param($Pattern)
            Check ([object]::ReferenceEquals($Pattern,[Windows.Automation.SelectionPattern]::Pattern)) 'Wrong driver selection pattern.'
            $current=[pscustomobject]@{}
            $current|Add-Member ScriptMethod GetSelection {
                if($script:mode -eq 'post-refresh-empty-selection' -and $script:postLoadingReads -lt 3){return @()}
                $name=if($script:mode -eq 'selection-not-retained' -or ($script:mode -eq 'late-selection-changed' -and $script:listReads -ge 3)){'wrong package'}else{$script:selected}
                @([pscustomobject]@{Current=[pscustomobject]@{Name=$name}})
            }
            [pscustomobject]@{Current=$current}
        }
        return $control
    }
    throw ('Unexpected control lookup: '+$AutomationId)
}
function Get-TaC9NvComboItemNames {
    param($Root,$AutomationId)
    Check ($AutomationId -eq 'ComboVersion') 'Wrong driver combo.'
    $script:listReads++
    if($script:mode -eq 'list-removed' -and $script:listReads -gt 1){return @('591.22-desktop-win10-win11-64bit-international-dch-whql')}
    if($script:mode -eq 'late-list-removed' -and $script:setCalls -gt 0){return @('591.22-desktop-win10-win11-64bit-international-dch-whql')}
    $script:packages
}
function Set-TaC9NvComboValue {param($Root,$AutomationId,$Value)Check ($AutomationId -eq 'ComboVersion') 'Wrong selection target.';$script:setCalls++;$script:selected=$Value}
function Show-TaC9DriverVersionPicker {param($Choices,$GpuName)$script:pickerCalls++;@($Choices|Where-Object Version -eq '591.22')[0]}
function Write-TaC9AutoLog {param($Message)$script:events.Add([string]$Message)}
$process=[Diagnostics.Process]::GetCurrentProcess()
function Run-Selection([string]$Mode,[string]$Route='latest'){
    Reset-Fixture $Mode
    if($Route -eq 'picker'){$script:TaC9ChooseDriverVersion=$true}
    if($Route -eq 'driver-only'){$script:TaC9ChooseDriverVersion=$true;$script:TaC9DriverOnly61742=$true}
    if($Route -eq 'rollback'){$script:TaC9RollbackDriverVersion='591.22'}
    Select-TaC9NvLatestWhqlGameReadyDriver -Process $process -TimeoutSeconds 4
}
function Expect-SelectionBlocked([string]$Mode,[bool]$AfterSet=$false){
    $failed=$null
    try{$null=Run-Selection $Mode}catch{$failed=$_.Exception.Message}
    Check ([bool]$failed) ('Unsafe selection was accepted: '+$Mode)
    Check (($script:events -join '|') -notmatch 'Selected compatible Game Ready driver:') ('Failed selection reported success: '+$Mode)
    if($AfterSet){Check ($script:setCalls -eq 1) ('The late-change scenario did not reach the combo boundary: '+$Mode)}
    else {Check ($script:setCalls -eq 0) ('Unsafe pre-selection identity/filter reached combo mutation: '+$Mode)}
}
foreach($mode in @('generic-resolves','blank-resolves','cosmetic','blank-single','multi-explicit','multi-resolves','same-code-multi','case-order','platform-resolves','filter-initial-on','post-refresh-settles','post-combo-settles','post-refresh-empty-selection')){
    $choice=Run-Selection $mode
    Check ($choice.DeviceCode -ceq '1234') ('Wrong NVIDIA display device code selected: '+$mode)
    Check ($choice.Version -eq '616.64' -and $choice.Platform -eq 'desktop' -and $choice.Certification -eq 'WHQL' -and $choice.Branch -eq 'Game Ready') ('Compatible package classification changed: '+$mode)
    Check ($script:setCalls -eq 1) ('Selection was not committed exactly once: '+$mode)
    Check ($script:pnpReads -ge 3) ('Physical GPU was not rechecked through final selection: '+$mode)
    if($mode -eq 'filter-initial-on'){Check ($script:toggleCalls -eq 1 -and -not $script:showAll) 'Saved show-all preference was not corrected.'}
}
$choice=Run-Selection 'notebook'
Check ($choice.Platform -eq 'notebook' -and $choice.PackageName -like '*-notebook-*') 'A notebook GPU selected a desktop package.'
foreach($route in @('picker','rollback')){
    $choice=Run-Selection 'generic-resolves' $route
    Check ($choice.Version -eq '591.22' -and $choice.DeviceCode -eq '1234') ('Stable physical identity was not retained for '+$route)
    Check ($script:pickerCalls -eq $(if($route -eq 'picker'){1}else{0})) 'Saved previous-driver selection unexpectedly opened a picker.'
}
foreach($mode in @('wrong-code','audio-code','stale-code','multi-code-swap','unplug','hardware-add','same-code-swap','multi-ambiguous','non-nvidia','inventory-failure','platform-change','platform-unresolved','filter-changed','filter-stuck','missing-filter','list-removed','list-loading','combo-disabled')){Expect-SelectionBlocked $mode}
foreach($mode in @('selection-not-retained','late-hardware-change','late-code-change','late-platform-change','late-filter-changed','late-list-removed','late-list-loading','late-combo-disabled','late-ui-error','late-selection-changed')){Expect-SelectionBlocked $mode $true}
$script:packages+=@('621.24-desktop-win10-win11-64bit-international-dch-whql','617.42-notebook-win10-win11-64bit-international-dch-whql','617.42-desktop-win10-win11-64bit-international-nsd-dch-whql','617.42-desktop-win10-win11-64bit-international-beta-dch-whql')
$failed=$false
try { $null=Run-Selection 'generic-resolves' 'driver-only' } catch { $failed=$_.Exception.Message -like '*617.42*' }
Check ($failed -and $script:setCalls -eq 0 -and $script:pickerCalls -eq 0) 'Unavailable desktop 617.42 fell back to another package or picker.'
$script:packages+='617.42-desktop-win10-win11-64bit-international-dch-whql'
foreach($mode in @('generic-resolves','notebook')){
    $choice=Run-Selection $mode 'driver-only'
    Check ($choice.Version -ceq '617.42' -and $choice.DeviceCode -eq '1234' -and $script:pickerCalls -eq 0 -and $script:setCalls -eq 1) 'The exact 617.42 shortcut used the wrong version, GPU or picker.'
    Check ($choice.Platform -eq $(if($mode -eq 'notebook'){'notebook'}else{'desktop'}) -and $script:TaC9DriverOnlySelection.PackageName -ceq $choice.PackageName) 'The final compatible package identity was not retained.'
}
$script:packages+='617.42-desktop-win10-win11-64bit-another-dch-whql'
$failed=$false
try { $null=Run-Selection 'generic-resolves' 'driver-only' } catch { $failed=$_.Exception.Message -like '*617.42*' }
Check ($failed -and $script:setCalls -eq 0 -and $script:pickerCalls -eq 0) 'An ambiguous 617.42 package was accepted.'
Write-Output ('NVIDIA selection identity passed: {0} assertions; actual selector/package parser/present-display detection; all UI and native inventory mocked.' -f $script:checks)
