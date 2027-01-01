# Windows PowerShell 5.1. Exercise the production trust and offer parsers in
# memory. This harness never launches installers or contacts the update channel.
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 2
$root = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..'))
$source = [IO.File]::ReadAllText((Join-Path $root 'src\PremiumShell.cs'))
$start = $source.IndexOf('    internal static class WebViewBootstrapper')
$end = $source.IndexOf('    // Personal Settings uses', $start)
if ($start -lt 0 -or $end -le $start) { throw 'Missing installer trust classes' }
$manualStart = $source.IndexOf('    // Only a user-initiated second request')
$manualEnd = $source.IndexOf('return updateExit;', $source.IndexOf('bool checkedOk =', $manualStart))
if ($manualStart -lt 0 -or $manualEnd -le $manualStart) { throw 'Missing manual update flow' }
$manual = $source.Substring($manualStart, $manualEnd - $manualStart) + 'return updateExit;'
$code = @'
using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Security.Cryptography.X509Certificates;
using System.Text.RegularExpressions;
using System.Threading.Tasks;
namespace TaC9.PrerequisiteTests {
CLASSES
public sealed class ManualFlow {
    enum MessageBoxButton { YesNo }
    enum MessageBoxImage { Question }
    enum MessageBoxResult { Yes, No }
    static class MessageBox {
        public static MessageBoxResult Show(ManualFlow flow, string text, string title, MessageBoxButton buttons, MessageBoxImage image, MessageBoxResult defaultAnswer) {
            if (defaultAnswer != MessageBoxResult.No) throw new Exception("Unsafe default");
            flow.prompts++;
            return flow.accept ? MessageBoxResult.Yes : MessageBoxResult.No;
        }
    }
    bool startupRiskAccepted = true, IsLoaded = true, closingForUpdate = false, reportToUi = true, IsV3Smoke = false;
    const string RuntimeVersion = "1.1";
    int prompts, requests;
    bool accept, tools, invalid, changed;
    string previous;
    Dictionary<string,object> receipt;
    Dictionary<string,object> ReadUpdateReceipt() { return receipt; }
    string DictionaryString(Dictionary<string,object> data, string key) { return (string)data[key]; }
    void SendUpdateStatus(params object[] ignored) {}
    void SendOperation(params object[] ignored) {}
    void CompleteUpdateAttempt(params object[] ignored) {}
    void TryDelete(string file) {}
    void Close() {}
    Task<int> RunGatewayAsync(List<string> args, Action<int,string,string> progress) {
        requests++;
        string id = args[2], now = DateTime.UtcNow.ToString("o");
        if (id == previous) throw new Exception("Attempt reused");
        previous = id;
        receipt = new Dictionary<string,object> {
            {"trigger","manual"},{"attemptId", invalid ? "stale" : id},{"currentVersion",RuntimeVersion},
            {"outcome",tools ? "current" : "update-available"},{"remoteVersion",tools ? RuntimeVersion : "1.2"},
            {"startedUtc",now},{"updatedUtc",now},{"sha256",new string('A',64)}
        };
        if (requests == 1) {
            if (args.Count != 5) throw new Exception("Initial request grants permission");
            return Task.FromResult(tools ? 0 : 41);
        }
        if (requests > 2 || !accept || prompts != 1 || !startupRiskAccepted || IsV3Smoke) throw new Exception("Unapproved install");
        if (tools) {
            if (args.Count != 7 || args[5] != "approve-tools" || args[6] != "1") throw new Exception("Bad tool consent");
            return Task.FromResult(0);
        }
        if (args.Count != 9 || args[5] != "approved-version" || args[6] != "1.2" ||
            args[7] != "approved-sha256" || args[8] != new string('A',64)) throw new Exception("Bad Suite consent");
        return Task.FromResult(changed ? 41 : 42);
    }
    async Task<int> Run() {
MANUAL
    }
    void AssertFlow(int expectedPrompts, int expectedRequests, int expectedExit) {
        int result = Run().GetAwaiter().GetResult();
        if (prompts != expectedPrompts || requests != expectedRequests || result != expectedExit ||
            closingForUpdate != (expectedExit == 42)) throw new Exception("Unexpected consent result");
    }
    public static void Test() {
        new ManualFlow().AssertFlow(1,1,41);
        new ManualFlow { accept=true }.AssertFlow(1,2,42);
        new ManualFlow { accept=true, changed=true }.AssertFlow(1,2,41);
        new ManualFlow { accept=true, invalid=true }.AssertFlow(0,1,8);
        new ManualFlow { accept=true, IsV3Smoke=true }.AssertFlow(0,1,41);
        new ManualFlow { accept=true, startupRiskAccepted=false }.AssertFlow(0,1,41);
        new ManualFlow { tools=true }.AssertFlow(1,1,0);
        new ManualFlow { tools=true, accept=true }.AssertFlow(1,2,0);
        new ManualFlow { tools=true, accept=true, invalid=true }.AssertFlow(0,1,0);
        new ManualFlow { tools=true, accept=true, startupRiskAccepted=false }.AssertFlow(0,1,0);
    }
}
public static class Checks {
    public static bool Trusted(string path) {
        using (var file = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.Read))
            return WebViewBootstrapper.IsTrusted(file);
    }
    public static void Offers() {
        var now = DateTime.UtcNow;
        var receipt = new Dictionary<string,object> {
            { "trigger","manual" }, { "outcome","update-available" }, { "attemptId","my-attempt" },
            { "startedUtc",now.ToString("o") }, { "updatedUtc",now.ToString("o") },
            { "currentVersion","1.1" }, { "remoteVersion","1.2" }, { "sha256",new string('a',64) }
        };
        Func<SuiteUpdateOffer> read = () => SuiteUpdateOffer.Read(receipt,"manual","my-attempt","1.1",now,now);
        if (read() == null || read().Sha256 != new string('A',64)) throw new Exception("Valid offer rejected");
        foreach (var key in new [] { "trigger", "outcome", "attemptId", "startedUtc", "updatedUtc",
                "currentVersion", "remoteVersion", "sha256" }) {
            object old = receipt[key];
            receipt.Remove(key);
            if (read() != null) throw new Exception("Accepted missing " + key);
            receipt[key] = "incorrect";
            if (read() != null) throw new Exception("Accepted invalid " + key);
            receipt[key] = old;
        }
        if (SuiteUpdateOffer.Read(receipt,"startup","my-attempt","1.1",now,now) != null) throw new Exception("Trigger mismatch");
        receipt["remoteVersion"] = "1.0";
        if (read() != null) throw new Exception("Downgrade accepted");
        receipt["remoteVersion"] = "1.1";
        if (read() != null) throw new Exception("Same version accepted");
    }
}
}
'@
Add-Type -TypeDefinition ($code.Replace('CLASSES', $source.Substring($start, $end - $start)).Replace('MANUAL', $manual))
[TaC9.PrerequisiteTests.Checks]::Offers()
[TaC9.PrerequisiteTests.ManualFlow]::Test()
$vendorFile = Join-Path $root 'vendor\MicrosoftEdgeWebview2Setup.exe'
if (![TaC9.PrerequisiteTests.Checks]::Trusted($vendorFile)) { throw 'Pinned and signed Microsoft setup rejected' }
$wrongFile = Join-Path $root 'vendor\Microsoft.Web.WebView2.1.0.4191.47\lib\net462\Microsoft.Web.WebView2.Core.dll'
if ([TaC9.PrerequisiteTests.Checks]::Trusted($wrongFile)) { throw 'Wrong signed Microsoft file accepted' }
$checks = Join-Path $root 'tools\Test-SuiteVendorInputs.ps1'
& $checks -ProjectRoot $root -PackageRoot (Join-Path $root 'build\release\payload\TaC9') -WebViewOnly
$temp = Join-Path $root ('test-artifacts\prerequisite-' + [guid]::NewGuid().ToString('N'))
$null = New-Item -ItemType Directory -Path $temp
$fixture = Join-Path $temp 'MicrosoftEdgeWebview2Setup.exe'
try {
    foreach ($file in 'Microsoft.Web.WebView2.Core.dll','Microsoft.Web.WebView2.Wpf.dll','WebView2Loader.dll') {
        Copy-Item -LiteralPath (Join-Path $root "build\release\payload\TaC9\$file") -Destination $temp
    }
    $bytes = [IO.File]::ReadAllBytes($vendorFile)
    $bytes[100] = $bytes[100] -bxor 1
    [IO.File]::WriteAllBytes($fixture, $bytes)
    if ([TaC9.PrerequisiteTests.Checks]::Trusted($fixture)) { throw 'Runtime accepted changed installer' }
    $rejected = $false
    try { & $checks -ProjectRoot $root -PackageRoot $temp -WebViewOnly }
    catch { if ($_.Exception.Message -notlike 'Unexpected dependency content*') { throw }; $rejected=$true }
    if (!$rejected) { throw 'Build accepted changed installer' }
} finally {
    foreach ($file in 'Microsoft.Web.WebView2.Core.dll','Microsoft.Web.WebView2.Wpf.dll','WebView2Loader.dll','MicrosoftEdgeWebview2Setup.exe') {
        $target = Join-Path $temp $file
        if (Test-Path -LiteralPath $target) { Remove-Item -LiteralPath $target }
    }
    [IO.Directory]::Delete($temp, $false)
}
$automatic = [regex]::Matches($source, 'new\[\] \{ "premium-update-auto"[^}]*\}')
if ($automatic.Count -ne 2 -or ($automatic.Value -match 'approve')) { throw 'Unattended approval found' }
if ($source -notmatch 'MessageBoxResult.No\) != MessageBoxResult.Yes' -or
    $source -notmatch 'approved-version", approved.VersionText, "approved-sha256", approved.Sha256' -or
    $source -notmatch 'startupRiskAccepted && IsLoaded && !closingForUpdate && reportToUi && !IsV3Smoke') {
    throw 'Manual consent gate missing'
}
'PASS WebView vendor and staged trust checks, changed installer rejection, update offer validation and consent gates'
