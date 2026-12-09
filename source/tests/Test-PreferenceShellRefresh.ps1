$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '..\src\PremiumPreferenceShellRefresh.ps1')

# Exercise the production dispatch while leaving the user's interactive shell alone.
Add-Type @'
namespace TaC9 {
    public static class PreferenceShell {
        public static uint Mask, First, Last;
        public static bool Enabled, Deliver = true, Confirm = true;
        public static int Calls;
        public static string Kind;
        public sealed class Desktop {
            public bool Hidden;
            public readonly System.Collections.Generic.HashSet<string> Icons = new System.Collections.Generic.HashSet<string>();
        }
        public static Desktop Current = new Desktop();
        public static int TransientReads, Reads;
        public static Desktop DesktopView(bool? hidden, bool refresh, bool readItems) {
            // Windows 11 26100 invalidates this enumerator when the same view has just been refreshed.
            if (refresh && readItems) throw new System.Runtime.InteropServices.COMException("Detached view", unchecked((int)0x80070490));
            if (readItems) {
                Reads++;
                if (TransientReads > 0) {
                    TransientReads--;
                    throw new System.Runtime.InteropServices.COMException("Desktop enumeration is not ready", unchecked((int)0x80070490));
                }
            }
            if (hidden.HasValue && Confirm) Current.Hidden = hidden.Value;
            return Current;
        }
        public static bool SetFlag(uint mask, uint first, uint last, bool enabled) {
            Mask = mask; First = first; Last = last; Enabled = enabled; Calls++;
            return Confirm;
        }
        public static bool Refresh(string kind) { Kind = kind; return Deliver; }
        public static bool ReadFlag(uint mask, uint first, uint last) { return Enabled; }
    }
}
'@
function Get-TaC9RpsRegistry($Path,$Name) { return $script:flagRegistry }
function Test-TaC9RpsTweakStateEqual($Current,$Desired) {
    return $Current.Exists -eq $Desired.Exists -and (!$Current.Exists -or ($Current.Kind -eq $Desired.Kind -and $Current.Value -eq $Desired.Value))
}
function Set-TaC9RpsRegistry($Path,$Name,$State) { $script:flagRegistry=$State }
function Start-Sleep { param($Milliseconds) }

foreach ($row in @(
    @('file-extensions',1,0,0x2,0x2,0,'folders'),
    @('hidden-files',2,1,0x1,0x1,0,'folders'),
    @('item-checkboxes',0,1,0x800000,0,0x8,'folders'),
    @('status-bar',0,1,0x04000000,0,0x40,'folders')
)) {
    foreach ($enabled in @($false,$true)) {
        $state = [pscustomobject]@{Exists=$true; Kind='DWord'; Value=$row[1+[int]$enabled]}
        $calls = [TaC9.PreferenceShell]::Calls
        $hint = Invoke-TaC9PreferenceShellRefresh $row[0] $state
        if ($hint -or [TaC9.PreferenceShell]::Calls -ne $calls+1 -or [TaC9.PreferenceShell]::Enabled -ne $enabled -or
            [TaC9.PreferenceShell]::Mask -ne $row[3] -or [TaC9.PreferenceShell]::First -ne $row[4] -or
            [TaC9.PreferenceShell]::Last -ne $row[5] -or [TaC9.PreferenceShell]::Kind -ne $row[6]) {
            throw "Unexpected shell dispatch for $($row[0]) = $($state.Value)."
        }
    }
    foreach ($original in @(@{Exists=$false},@{Exists=$true; Kind='DWord'; Value=42},@{Exists=$true; Kind='String'; Value='1'})) {
        $calls = [TaC9.PreferenceShell]::Calls
        $script:flagRegistry=$original
        $hint = Invoke-TaC9PreferenceShellRefresh $row[0] $original
        if ($hint -or ($original.Exists -and [TaC9.PreferenceShell]::Calls -ne $calls)) { throw 'A custom original without a baseline was normalized.' }
    }
}
$absent=@{Exists=$false}
$script:flagRegistry=@{Exists=$true;Kind='DWord';Value=0}
$hint=Invoke-TaC9PreferenceShellRefresh 'file-extensions' $absent -OriginalFlag $true
if ($hint -or ![TaC9.PreferenceShell]::Enabled -or $script:flagRegistry.Exists) { throw 'Restoring the original session flag recreated a missing registry override.' }
$originalExplicit=@{Exists=$true;Kind='DWord';Value=0}
# The shell has materialized its Off flag as HideFileExt=1 during Undo.
$script:flagRegistry=@{Exists=$true;Kind='DWord';Value=1}
$hint=Invoke-TaC9PreferenceShellRefresh 'file-extensions' $originalExplicit -OriginalFlag $false
if ($hint -or [TaC9.PreferenceShell]::Enabled -or $script:flagRegistry.Value -ne 0) {throw 'An explicit registry original masked the independent native folder flag on Restore.'}
foreach ($row in @(@('taskbar-alignment','taskbar'),@('dark-mode','theme'),@('classic-menu','associations'))) {
    $hint = Invoke-TaC9PreferenceShellRefresh $row[0] $null
    if ($hint -or [TaC9.PreferenceShell]::Kind -ne $row[1]) { throw "Incorrect refresh for $($row[0])." }
}
[TaC9.PreferenceShell]::Deliver = $false
$master=@{id='desktop-icons'; targets=@(@{path='fixture';name='HideIcons'})}
foreach ($hidden in $true,$false) {
    $script:flagRegistry=@{Exists=$true;Kind='DWord';Value=[int]$hidden}
    Invoke-TaC9PreferenceShellRefresh 'desktop-icons' $script:flagRegistry -Definition $master
    if ([TaC9.PreferenceShell]::Current.Hidden -ne $hidden) {throw 'The live folder view did not receive the master visibility choice.'}
}
$guid='{20D04FE0-3AEA-1069-A2D8-08002B30309D}'
$pc=@{id='this-pc';name='This PC';targets=@(@{name=$guid})}
$null=[TaC9.PreferenceShell]::Current.Icons.Add($guid)
[TaC9.PreferenceShell]::TransientReads=2
Invoke-TaC9PreferenceShellRefresh 'this-pc' @{Exists=$true;Kind='DWord';Value=0} -Definition $pc
if ([TaC9.PreferenceShell]::Reads -lt 4) {throw 'A transient desktop observation was accepted without two complete matching reads.'}
[TaC9.PreferenceShell]::TransientReads=10
$failed=$false
try { Invoke-TaC9PreferenceShellRefresh 'this-pc' @{Exists=$true;Kind='DWord';Value=1} -Definition $pc } catch { $failed=$_.Exception.GetBaseException().HResult -eq -2147023728 }
if (!$failed) {throw 'Repeated observation failures masqueraded as an absent desktop icon.'}
[TaC9.PreferenceShell]::TransientReads=0
$failed=$false
try { Invoke-TaC9PreferenceShellRefresh 'this-pc' @{Exists=$true;Kind='DWord';Value=1} -Definition $pc } catch { $failed=$_.Exception.Message -like 'Explorer did not confirm*' }
if (!$failed) { throw 'An icon still visible after refresh was reported as hidden.' }
if (Invoke-TaC9PreferenceShellRefresh 'gpu-scheduling' $null) { throw 'A hardware setting was sent to Explorer.' }
[TaC9.PreferenceShell]::Deliver = $true
[TaC9.PreferenceShell]::Confirm = $false
if (!(Invoke-TaC9PreferenceShellRefresh 'file-extensions' @{Exists=$true;Kind='DWord';Value=0})) { throw 'A failed native readback must be reported.' }
function Get-TaC9PreferenceClipboardHistory { $script:clipboardReads++; return $script:clipboardEnabled }
$script:clipboardEnabled = $true
$script:clipboardReads = 0
if (Invoke-TaC9PreferenceShellRefresh 'clipboard-history' @{Exists=$true;Kind='DWord';Value=1}) { throw 'Effective clipboard state matched.' }
if ($script:clipboardReads -ne 1) { throw 'Clipboard history should be verified in the running session.' }
if (!(Invoke-TaC9PreferenceShellRefresh 'clipboard-history' @{Exists=$true;Kind='DWord';Value=0})) { throw 'An ignored clipboard preference must return a hint.' }
$script:clipboardReads = 0
if (Invoke-TaC9PreferenceShellRefresh 'clipboard-history' @{Exists=$false}) { throw 'An absent clipboard original cannot imply a specific effective state.' }
if ($script:clipboardReads) { throw 'The default clipboard state was guessed.' }
Write-Host 'Windows shell preference dispatch tests passed.'
