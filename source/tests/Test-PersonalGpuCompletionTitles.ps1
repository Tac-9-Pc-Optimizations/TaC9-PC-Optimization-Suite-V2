$ErrorActionPreference = 'Stop'
$source = Get-Content -Raw -LiteralPath (Join-Path $PSScriptRoot '../src/PremiumShell.cs')

function Get-ShellSection([string]$First, [string]$After) {
    $start = $source.IndexOf($First, [StringComparison]::Ordinal)
    if ($start -lt 0) { throw "Missing source boundary: $First" }
    $end = $source.IndexOf($After, $start, [StringComparison]::Ordinal)
    if ($end -lt 0) { throw "Missing source boundary: $After" }
    $source.Substring($start, $end - $start)
}

# Exercise the shipped title and SendOperation branches without starting a driver, engine or WebView.
$completion = Get-ShellSection 'bool repairAction = string.Equals(key' 'completionDescription, completionWarning);'
$completion += 'completionDescription, completionWarning);'
$readers = Get-ShellSection 'private static object ResultValue(' 'private static int ResultInteger('
$fixture = @"
using System;
using System.Collections.Generic;
using System.Globalization;
public static class TaC9CompletionFixture {
    $readers
    static object[] emitted;
    static void SendOperation(int percent, int stage, string message, bool done, bool success, string title, string description, bool warning) {
        emitted = new object[] {title, success, warning, description};
    }
    public static object[] Run(string key, bool success, bool maintenance, bool driver, bool windowsNotes) {
        bool personalPreset = key == "windowsApplyPersonal", individualTweak = false, entryChange = false, nvidiaDriverOnly = false;
        var route = new { DisplayName = key, Target = personalPreset ? "windows" : "gpu" };
        string resultMessage = "fixture detail";
        object data = new Dictionary<string, object> {{"maintenanceWarning", maintenance}, {"warning", driver}, {"windowsNotes", windowsNotes}};
        emitted = null;
        $completion
        return emitted;
    }
}
"@
Add-Type -TypeDefinition $fixture
$checks = 0
function Test-Completion($Key, $Success, $Maintenance, $Driver, $Title, $Warning, $WindowsNotes=$false) {
    $actual = [TaC9CompletionFixture]::Run($Key, $Success, $Maintenance, $Driver, $WindowsNotes)
    if ($actual[0] -cne $Title -or $actual[1] -ne $Success -or $actual[2] -ne $Warning) {
        throw "Unexpected completion for $Key (success=$Success, maintenance=$Maintenance, driver=$Driver): $actual"
    }
    if (($Warning -or !$Success) -and $actual[3] -cne 'fixture detail') { throw "Diagnostic detail lost for $Key" }
    $script:checks++
}

Test-Completion windowsApplyPersonal $true $true $false 'Personal Settings finished with notes' $true
Test-Completion windowsApplyPersonal $true $false $false 'Personal Settings finished with notes' $true $true
Test-Completion windowsApplyPersonal $true $false $true 'Personal Settings applied' $false
Test-Completion windowsApplyPersonal $false $true $true 'Personal Settings needs attention' $false
Test-Completion windowsApplyPersonal $false $false $false 'Personal Settings needs attention' $false $true
foreach ($key in 'gpu','gpuChoose','gpuRestore') {
    Test-Completion $key $true $false $true 'Driver installed with notes' $true
    Test-Completion $key $true $true $false "$key applied" $false
    Test-Completion $key $false $true $true "$key stopped" $false
}
Write-Output "PASS: $checks compiled native completion cases."
