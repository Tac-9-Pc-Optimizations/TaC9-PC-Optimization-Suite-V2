# Read-only. Compile the actual Suite detector and exercise every combination
# of synthetic OS markers without creating any files in Windows setup folders.
param([ValidateSet('any','standard','tac9','unknown')][string]$ExpectedHost = 'any')
$ErrorActionPreference = 'Stop'
$shell = [IO.File]::ReadAllText((Join-Path (Split-Path -Parent $PSScriptRoot) 'src/PremiumShell.cs'))
$begin = $shell.IndexOf('    internal static class RepairCompatibility', [StringComparison]::Ordinal)
if ($begin -lt 0) { throw 'Missing repair compatibility detector.' }
$end = $shell.IndexOf('    internal sealed class ShellMode', $begin, [StringComparison]::Ordinal)
if ($end -lt 0) { throw 'Missing detector boundary.' }
$detector = $shell.Substring($begin, $end - $begin)
$dict = $shell.IndexOf('private static object DictionaryValue(', [StringComparison]::Ordinal)
$dictEnd = $shell.IndexOf('private static string DictionaryString(', $dict, [StringComparison]::Ordinal)
$gate = $shell.IndexOf('private static bool AllowsServicing(', [StringComparison]::Ordinal)
$gateEnd = $shell.IndexOf('private async Task<int> RunMappedOperationAsync(', $gate, [StringComparison]::Ordinal)
if ($dict -lt 0 -or $dictEnd -le $dict -or $gate -lt 0 -or $gateEnd -le $gate) { throw 'Missing servicing gate.' }
$getValue = $shell.Substring($dict, $dictEnd - $dict)
$allow = $shell.Substring($gate, $gateEnd - $gate)
if (!$shell.Contains('repairMode = RepairCompatibility.Detect()') -or
    !$shell.Contains('!AllowsServicing(repairMode, requestedRoute.Action, payload as IDictionary<string, object>)')) {
    throw 'The shell must enforce the host-selected repair mode.'
}
$fixture = @"
using System;
using System.IO;
using System.Collections.Generic;
$detector
public static class TaC9RepairDetectionTests
{
    $getValue
    $allow
    public static string Host() { return RepairCompatibility.Detect(); }

    private const string Win = @"X:\OS";
    private const string Bin = @"Y:\Apps";
    private const string Data = @"Z:\AllUsers";
    private static int checks;
    private static void Expect(string label, string expected, string actual)
    {
        if (actual != expected) throw new Exception(label + " expected " + expected + " but got " + actual);
        ++checks;
    }
    // The engine separately validates its own cleanup selection and confirmations.
    // Exercise the host's extra permission gate without starting any engine.
    private static void Gate(bool expected, string mode, string action, Dictionary<string, object> payload)
    {
        if (AllowsServicing(mode, action, payload) != expected)
            throw new Exception("Incorrect servicing permission for " + (mode ?? "null") + " / " + action);
        ++checks;
    }
    public static int Run()
    {
        checks = 0;
        string[] markers = {
            Win + @"\Setup\TaC9ProBrand\Install.ps1",
            Win + @"\Setup\TaC9ProBrand\Install.vbs",
            Win + @"\Setup\Scripts\Apply-TaC9-BeforeLogin.ps1",
            Win + @"\Setup\Scripts\TaC9_Run_BeforeLogin_Hidden.vbs",
            Bin + @"\TaC9\OS First Entry\TaC9-OS-FirstEntry.exe",
            Bin + @"\TaC9\OS First Entry\Register-LoginSplash.ps1",
            Data + @"\TaC9\PostBoot\Initialize-TaC9-Ltsc.ps1",
            Data + @"\TaC9\PostBoot\TaC9_PostBoot_Runtimes_Brave_SYSTEM.xml"
        };
        for (int bits = 0; bits < 256; bits++)
        {
            var files = new HashSet<string>(StringComparer.OrdinalIgnoreCase) {
                Win + @"\Setup\Scripts\SetupComplete.cmd",
                Bin + @"\TaC9\App\TaC9-PC-Optimization-Suite-V3.exe",
                Data + @"\TaC9\V3", Data + @"\TaC9\ReviewedPersonalSettings",
                Data + @"\TaC9\PowerPlan\Apply-TaC9-PowerPlan.ps1",
                Data + @"\TaC9\Branding\UserEmblem.png"
            };
            for (int i = 0; i < markers.Length; i++)
                if ((bits & (1 << i)) != 0) files.Add(markers[i]);
            bool matched = (bits & 3) == 3 || (bits & 12) == 12 ||
                (bits & 48) == 48 || (bits & 192) == 192;
            Expect("Marker set " + bits, matched ? "tac9" : bits == 0 ? "standard" : "unknown",
                RepairCompatibility.Detect(Win, Bin, Data, files.Contains));
        }
        Expect("Clean installation", "standard", RepairCompatibility.Detect(Win, Bin, Data, p => false));
        Expect("Missing file", "standard", RepairCompatibility.Detect(Win, Bin, Data, p => { throw new FileNotFoundException(); }));
        Expect("Missing folder", "standard", RepairCompatibility.Detect(Win, Bin, Data, p => { throw new DirectoryNotFoundException(); }));
        Expect("Unavailable folder", "unknown", RepairCompatibility.Detect("", Bin, Data, p => false));
        Expect("Relative folder", "unknown", RepairCompatibility.Detect(Win, "Apps", Data, p => false));
        Expect("Denied", "unknown", RepairCompatibility.Detect(Win, Bin, Data, p => { throw new UnauthorizedAccessException(); }));
        Expect("Unreadable", "unknown", RepairCompatibility.Detect(Win, Bin, Data, p => { throw new IOException(); }));
        Expect("Security", "unknown", RepairCompatibility.Detect(Win, Bin, Data, p => { throw new System.Security.SecurityException(); }));
        Expect("A single inaccessible marker", "unknown", RepairCompatibility.Detect(Win, Bin, Data, p => {
            if (p == markers[5]) throw new UnauthorizedAccessException();
            return false;
        }));
        Expect("Positive evidence survives an unavailable probe", "tac9", RepairCompatibility.Detect(Win, Bin, Data, p => {
            if (p == markers[0]) throw new IOException();
            return p == markers[4] || p == markers[5];
        }));
        foreach (string mode in new string[] { "standard", "tac9", "unknown", "", null, "unsupported" })
        {
            bool standard = mode == "standard";
            foreach (var action in new[] { "dism-check", "dism-scan", "sfc-verify", "cleanup-scan", "personal-apply" })
                Gate(true, mode, action, null);
            Gate(true, mode, "cleanup-selected", new Dictionary<string, object> { { "confirmDeepCleanup", false } });
            foreach (var action in new[] { "repair-full", "dism", "sfc", "cleanup-selected" })
            {
                bool deep = action == "cleanup-selected";
                if (!deep) Gate(standard, mode, action, null);
                var request = new Dictionary<string, object> {
                    { "repairMode", "standard" }, { "confirmed", true }, { "confirmDeepCleanup", deep }
                };
                Gate(standard, mode, action, request);
                foreach (var confirmation in new object[] { null, false, 1, "1", "true", new[] { true }, true })
                {
                    request["confirmCustomServicing"] = confirmation;
                    Gate(standard || object.Equals(confirmation, true), mode, action, request);
                }
            }
        }
        return checks;
    }
}
"@
Add-Type -TypeDefinition $fixture -Language CSharp
$count = [TaC9RepairDetectionTests]::Run()
$observed = [TaC9RepairDetectionTests]::Host()
if ($observed -cnotin @('standard','tac9','unknown')) { throw 'Detector returned an invalid mode.' }
if ($ExpectedHost -ne 'any' -and $observed -cne $ExpectedHost) { throw "Expected $ExpectedHost on this host, got $observed." }
Write-Output "PASS $count simulated detection and servicing gate checks. Read-only host result $observed."
