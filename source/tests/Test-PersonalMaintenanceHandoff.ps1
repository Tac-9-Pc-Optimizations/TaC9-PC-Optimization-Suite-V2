# Compile the shipped orchestration and read/write real JSON in a temporary fixture.
# The fake gateway only emits progress and fixture receipts. No Suite processes run.
$ErrorActionPreference='Stop'
if ($PSVersionTable.PSEdition -ne 'Desktop') {
    & "$env:WINDIR\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -NonInteractive -File $PSCommandPath
    if ($LASTEXITCODE -ne 0) { throw 'The native Personal Settings fixture failed.' }
    return
}
$source=[IO.File]::ReadAllText((Join-Path $PSScriptRoot '../src/PremiumShell.cs'))
function Get-ShellBlock([string]$Start,[string]$After) {
    $left=$source.IndexOf($Start,[StringComparison]::Ordinal)
    if ($left -lt 0) { throw "Missing source anchor $Start" }
    $right=$source.IndexOf($After,$left,[StringComparison]::Ordinal)
    if ($right -lt 0) { throw "Missing source anchor $After" }
    $source.Substring($left,$right-$left)
}
$sequence=Get-ShellBlock 'success = success && exitCode == 0 && resultExit == 0;' 'if (string.Equals(key, "codOpenFolder"'
$initialGate=Get-ShellBlock 'object confirmed = DictionaryValue(payload as IDictionary<string, object>, "confirmRecommendedMaintenance");' 'bool update = requestedRoute'
$maintenance=Get-ShellBlock 'private async Task<Dictionary<string, object>> RunPersonalMaintenanceStageAsync(' 'private bool licenseCommandBusy'
$choices=Get-ShellBlock 'private static object DictionaryValue(' 'private static string DictionaryString('
$readers=Get-ShellBlock 'private Dictionary<string, object> ReadEngineResult(' 'private static string QuoteArgument('
$fixture=@"
using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Text;
using System.Threading.Tasks;
using System.Web.Script.Serialization;
public sealed class PersonalHandoffFixture {
    readonly JavaScriptSerializer json = new JavaScriptSerializer();
    readonly List<string> routes = new List<string>();
    readonly List<object> events = new List<object>();
    Dictionary<string,object> replies;
    bool expectedXbox;
    int prompts;
    string windowsText;
    bool windowsOk;
    $choices
    $readers
    $maintenance
    static void TryDelete(string file) { if (File.Exists(file)) File.Delete(file); }
    public int CheckInitialGate(string input) {
        string key = "windowsApplyPersonal";
        bool personalPreset = true, reportToUi = false;
        object payload = json.DeserializeObject(input);
        $initialGate
        return 0;
    }
    void SendEngineResult(string type, string key, bool success, string message, object data, int code) {
        if (type != "operationResult" || key != "windowsApplyPersonal" || success || code != 4 || string.IsNullOrEmpty(message))
            throw new Exception("Unexpected initial gate rejection");
    }
    void SendOperation(int value,int index,string message,bool done,bool success,string label,string description) {
        throw new Exception("Unexpected gate progress without UI");
    }
    // Answer the production prompt in process. Never send a message to a real Suite window.
    void Send(object message) {
        var prompt = (IDictionary<string,object>)message;
        Guid id;
        if (++prompts != 1 || routes.Count != 0 || events.Count != 0 ||
            !object.Equals(prompt["type"], "personalMaintenancePrompt") ||
            !Guid.TryParseExact(prompt["requestId"] as string, "N", out id) ||
            !object.Equals(prompt["requestId"], pendingMaintenanceId) ||
            !object.Equals(prompt["xboxCompatible"], expectedXbox) ||
            !object.Equals(prompt["windowsOk"], windowsOk) || !object.Equals(prompt["windowsMessage"], windowsText))
            throw new Exception("Unexpected prompt, timing or Windows result");
        var pending = pendingMaintenanceDecision;
        if (pending == null || pending.Task.IsCompleted) throw new Exception("Missing decision wait");
        var answer = new Dictionary<string,object>((Dictionary<string,object>)replies["answer"]);
        answer["action"] = "personalMaintenanceDecision";
        var other = new Dictionary<string,object> {{"action","personalMaintenanceDecision"}, {"debloat",true}, {"cleanup",true}};
        ReceivePersonalMaintenanceDecision(other);
        other["requestId"] = Guid.NewGuid().ToString("N");
        ReceivePersonalMaintenanceDecision(other);
        if (pending.Task.IsCompleted) throw new Exception("Missing or stale prompt ID authorized maintenance");
        answer["requestId"] = prompt["requestId"];
        ReceivePersonalMaintenanceDecision(answer);
        if (!pending.Task.IsCompleted) throw new Exception("A matching response did not settle the decision");
        var first = pending.Task.Result;
        other["requestId"] = prompt["requestId"];
        other["debloat"] = first == null || !first.Debloat;
        other["cleanup"] = first == null || !first.Cleanup;
        ReceivePersonalMaintenanceDecision(other);
        if (!object.ReferenceEquals(first,pending.Task.Result)) throw new Exception("Duplicate answer changed the decision");
    }
    void SendOperation(int value,int index,string message,bool done,bool success,string label,string description,bool warning,IDictionary<string,object> e) {
        if(done || !object.Equals(e["stage"],label) || !object.Equals(e["detail"],message)
            || !object.Equals(e["percent"],value) || !object.Equals(e["stepIndex"],0) || !object.Equals(e["stepTotal"],0))
            throw new Exception("Invalid progress event");
        events.Add(e);
    }
    Task<int> RunGatewayAsync(string[] args,Action<int,string,string> progress) {
        if (prompts != 1 || pendingMaintenanceId != null || pendingMaintenanceDecision != null)
            throw new Exception("Worker started before the decision was final");
        string action = args[Array.IndexOf(args,"premium-action") + 1];
        var request = (Dictionary<string,object>)json.DeserializeObject(File.ReadAllText(args[Array.IndexOf(args,"premium-request-file") + 1]));
        if(!object.Equals(request["xboxCompatible"],expectedXbox) || !object.Equals(request["confirmRecommendedMaintenance"],true))
            throw new Exception("User choices lost");
        routes.Add(args[1]+"/"+action);
        var response = (Dictionary<string,object>)replies[action];
        progress(50,"Worker","Half way");
        string path=args[Array.IndexOf(args,"premium-result-file") + 1];
        if(response.ContainsKey("raw")) File.WriteAllText(path,(string)response["raw"],Encoding.UTF8);
        else if(response.ContainsKey("receipt")) File.WriteAllText(path,json.Serialize(response["receipt"]));
        return Task.FromResult((int)response["process"]);
    }
    public async Task<string> Run(string input) {
        replies=(Dictionary<string,object>)json.DeserializeObject(input);
        object payload=replies["choices"];
        expectedXbox=object.Equals(DictionaryValue(payload as IDictionary<string,object>, "xboxCompatible"),true);
        bool reportToUi = (bool)replies["reportToUi"], personalPreset = true;
        var windows=(Dictionary<string,object>)replies["windows"];
        var result=(windows.ContainsKey("raw") ? json.DeserializeObject((string)windows["raw"]) : ResultValue(windows,"receipt")) as Dictionary<string,object>;
        int exitCode=(int)windows["process"], resultExit=ResultInteger(result,"exitCode",exitCode);
        if (exitCode != 0 && resultExit == 0) resultExit = exitCode;
        bool success=ResultBoolean(result,"success",exitCode==0);
        object data=ResultValue(result,"data");
        string resultMessage=ResultString(result,"message","No worker result.");
        windowsText = resultMessage;
        windowsOk = success && exitCode == 0 && resultExit == 0;
        $sequence
        if (pendingMaintenanceId != null || pendingMaintenanceDecision != null)
            throw new Exception("Prompt left a pending decision");
        return json.Serialize(new {success,resultExit,resultMessage,data,routes,events,prompts});
    }
}
"@
Add-Type -TypeDefinition $fixture -ReferencedAssemblies 'System.Web.Extensions','System.Core'
$checks=0
function New-FixtureReply([int]$Code,[hashtable]$Data,[string]$Text) {
    @{process=$Code;receipt=@{success=($Code -eq 0);exitCode=$Code;data=$Data;message=$Text}}
}
function Test-Handoff([string]$Case,[scriptblock]$Change,[string]$Expected,[int]$Exit,[string]$Detail,
    [hashtable]$Answer=@{debloat=$true;cleanup=$true},[switch]$NoUI) {
    $choices=@{confirmRecommendedMaintenance=$false; xboxCompatible=$true; windowsSearch='Enable'; valorant=$false; windowsVirtualizationOff=$true}
    $w=New-FixtureReply 0 ($choices+@{profile='ReviewedPersonalSettingsV2';completed=$true;maintenanceAllowed=$true;failureCount=0;windowsNotes=$false}) 'Windows verified.'
    $d=New-FixtureReply 0 @{success=$true;completed=$true;xboxCompatible=$true;removed=0;removedNames=@();alreadyAbsentNames=@();failedNames=@()} 'No apps.'
    $c=New-FixtureReply 0 @{Success=$true;Warning=$false;ExitCode=0} 'No eligible files.'
    & $Change
    $inputJson=@{choices=$choices;windows=$w;'uninstall-recommended'=$d;'cleanup-recommended-personal'=$c;answer=$Answer;reportToUi=(!$NoUI)}|ConvertTo-Json -Depth 10 -Compress
    $run=[PersonalHandoffFixture]::new().Run($inputJson).GetAwaiter().GetResult()|ConvertFrom-Json
    if ($Case -eq 'Restore point failed' -and (!$run.data.restorePointFailed -or $run.resultMessage -match 'did not confirm Xbox')) {
        throw 'Restore point failure must expose recovery steps without blaming Xbox'
    }
    $safe=($Expected -ne 'SKIP/SKIP')
    $prompted=$safe -and !$NoUI
    $answered=$prompted -and ($Answer.debloat -is [bool]) -and ($Answer.cleanup -is [bool])
    if ($run.prompts -ne [int]$prompted -or $run.data.windowsCompleted -ne $safe -or
        ($safe -and ($run.data.maintenanceAnswered -ne $answered -or
            $run.data.debloatSelected -ne ($answered -and $Answer.debloat) -or
            $run.data.cleanupSelected -ne ($answered -and $Answer.cleanup) -or
            (!$answered -and !$run.data.maintenanceWarning)))) {
        throw "$Case returned an unexpected maintenance decision. $($run|ConvertTo-Json -Depth 8 -Compress)"
    }
    $actions=@(); $wanted=@()
    $debloat,$cleanup=$Expected.Split('/')
    if ($debloat -notin 'SKIP','DECLINED') {
        $actions+='debloat/uninstall-recommended'
        $wanted+='Recommended Debloat:RUN:80','Recommended Debloat:RUN:85',"Recommended Debloat:${debloat}:90"
    } else { $wanted+="Recommended Debloat:${debloat}:80" }
    if ($cleanup -notin 'SKIP','DECLINED') {
        $actions+='windows/cleanup-recommended-personal'
        $wanted+='Recommended Cleanup:RUN:90','Recommended Cleanup:RUN:94',"Recommended Cleanup:${cleanup}:99"
    } else { $wanted+="Recommended Cleanup:${cleanup}:" + $(if ($safe) {90} else {80}) }
    if ($NoUI) { $wanted=@() }
    $progress=@($run.events|ForEach-Object { "$($_.stage):$($_.state):$($_.percent)" })
    if ($run.resultExit -ne $Exit -or $run.success -ne ($Exit -eq 0) -or
        ($run.routes -join ',') -cne ($actions -join ',') -or ($progress -join ',') -cne ($wanted -join ',') -or
        ($null -ne $run.data.recommendedDebloat) -ne ($actions -contains 'debloat/uninstall-recommended') -or
        ($null -ne $run.data.recommendedCleanup) -ne ($actions -contains 'windows/cleanup-recommended-personal') -or
        !$run.resultMessage.Contains($Detail)) {
        throw "$Case failed. $($run|ConvertTo-Json -Depth 8 -Compress)"
    }
    $script:checks++
}
function Set-PartialWindows {
    $w.process=$w.receipt.exitCode=1
    $w.receipt.success=$false
    $w.receipt.message='Windows setting failed.'
    $w.receipt.data.failureCount=1
}
function Set-PartialDebloat {
    $d.process=$d.receipt.exitCode=13
    $d.receipt.success=$d.receipt.data.success=$false
    $d.receipt.message='One app remains. Check: Microsoft.Example.'
    $d.receipt.data.failedNames=@('Microsoft.Example')
    $d.receipt.data.removed=1
    $d.receipt.data.removedNames=@('Microsoft.Another')
}
function Test-InitialGate([hashtable]$Answers, [int]$ExpectedCode) {
    $result = [PersonalHandoffFixture]::new().CheckInitialGate(($Answers | ConvertTo-Json -Compress))
    if ($result -ne $ExpectedCode) { throw "Wrong initial gate decision for $($Answers|ConvertTo-Json -Compress)" }
    $script:checks++
}
$valid=@{confirmRecommendedMaintenance=$false; xboxCompatible=$true; windowsSearch='Enable'; valorant=$false; windowsVirtualizationOff=$true}
Test-InitialGate $valid 0
Test-InitialGate @{confirmRecommendedMaintenance=$false; xboxCompatible=$false; windowsSearch='Disable'; valorant=$true; windowsVirtualizationOff=$false} 0
$conflict=$valid.Clone()
$conflict.windowsVirtualizationOff=$false
Test-InitialGate $conflict 4
foreach ($name in $valid.Keys) {
    $invalid=$valid.Clone()
    $invalid.Remove($name)
    Test-InitialGate $invalid 4
    $invalid[$name]='false'
    Test-InitialGate $invalid 4
}
$legacy=$valid.Clone()
$legacy.confirmRecommendedMaintenance=$true
Test-InitialGate $legacy 4

Test-Handoff 'Both selected, nothing eligible' {} 'OK/OK' 0 'No eligible files.'
Test-Handoff 'Only Debloat' {} 'OK/DECLINED' 0 'No apps.' @{debloat=$true;cleanup=$false}
Test-Handoff 'Only Cleanup' {} 'DECLINED/OK' 0 'No eligible files.' @{debloat=$false;cleanup=$true}
Test-Handoff 'Both declined' {} 'DECLINED/DECLINED' 0 'You chose to skip' @{debloat=$false;cleanup=$false}
Test-Handoff 'Declining keeps prior errors' {Set-PartialWindows} 'DECLINED/DECLINED' 1 'Windows setting failed.' @{debloat=$false;cleanup=$false}
Test-Handoff 'Declined after failed Debloat' {Set-PartialDebloat} 'ERROR/DECLINED' 13 'One app remains.' @{debloat=$true;cleanup=$false}
Test-Handoff 'Cleanup only with Xbox off' {
    $choices.xboxCompatible=$w.receipt.data.xboxCompatible=$false
    $c.receipt.data.Warning=$true
} 'DECLINED/WARN' 0 'No eligible files.' @{debloat=$false;cleanup=$true}
Test-Handoff 'No UI available' {} 'DECLINED/DECLINED' 0 'No follow-up confirmed' -NoUI
foreach ($badAnswer in @(
    @{}, @{debloat=$true}, @{cleanup=$true}, @{debloat='true';cleanup=$true},
    @{debloat=$true;cleanup='false'}, @{debloat=1;cleanup=$true}, @{debloat=$true;cleanup=$null}
)) {
    Test-Handoff "Malformed answer $($badAnswer|ConvertTo-Json -Compress)" {} 'DECLINED/DECLINED' 0 'No follow-up confirmed' $badAnswer
}
Test-Handoff 'Optional restore point warning with both follow-ups selected' {
    $w.receipt.message='No new Windows restore point confirmed. Continuing with the verified TaC9 settings backup.'
    $w.receipt.data.windowsNotes=$true
} 'OK/OK' 0 'No new Windows restore point confirmed.'
Test-Handoff 'Optional restore point warning with both follow-ups declined' {
    $w.receipt.message='No new Windows restore point confirmed. Continuing with the verified TaC9 settings backup.'
    $w.receipt.data.windowsNotes=$true
} 'DECLINED/DECLINED' 0 'No new Windows restore point confirmed.' @{debloat=$false;cleanup=$false}
# A failed legacy worker receipt is not the new nonfatal warning. Never
# unlock maintenance for any worker that did not finish its Windows steps.
Test-Handoff 'Restore point failed' {
    $w.process=$w.receipt.exitCode=1
    $w.receipt.success=$false
    $w.receipt.message='Windows could not confirm a new restore point. Configure > Turn on system protection > Apply.'
    $w.receipt.data=@{restorePointFailed=$true; completed=$false; maintenanceAllowed=$false}
} 'SKIP/SKIP' 1 'Turn on system protection'
Test-Handoff 'Compatibility choices' {
    $choices.xboxCompatible=$w.receipt.data.xboxCompatible=$d.receipt.data.xboxCompatible=$false
    $choices.valorant=$w.receipt.data.valorant=$true
    $choices.windowsSearch=$w.receipt.data.windowsSearch='Disable'
    $c.receipt.data.Warning=$true
} 'OK/WARN' 0 'No eligible files.'
Test-Handoff 'Partial Windows' {Set-PartialWindows} 'OK/OK' 1 'Windows setting failed.'
Test-Handoff 'Partial Debloat' {Set-PartialDebloat} 'ERROR/OK' 13 'Microsoft.Example'
Test-Handoff 'Two partials' {Set-PartialWindows;Set-PartialDebloat} 'ERROR/OK' 1 'Windows setting failed.'
Test-Handoff 'Windows missing' { $w.Remove('receipt') } 'SKIP/SKIP' 12 'verified Personal'
Test-Handoff 'Original Windows error' { $w.process=1; $w.receipt=@{success=$false;exitCode=1;message='Could not save backup.'} } 'SKIP/SKIP' 1 'Could not save backup.'
Test-Handoff 'Automatic maintenance request rejected' { $choices.confirmRecommendedMaintenance=$true } 'SKIP/SKIP' 12 'verified Personal'
Test-Handoff 'Automatic maintenance receipt rejected' { $w.receipt.data.confirmRecommendedMaintenance=$true } 'SKIP/SKIP' 12 'verified Personal'
Test-Handoff 'Missing Windows consent field' { $w.receipt.data.Remove('confirmRecommendedMaintenance') } 'SKIP/SKIP' 12 'verified Personal'
Test-Handoff 'Missing Xbox choice' { $choices.Remove('xboxCompatible') } 'SKIP/SKIP' 12 'verified Personal'
Test-Handoff 'Xbox mismatch' { $w.receipt.data.xboxCompatible=$false } 'SKIP/SKIP' 12 'Xbox protection'
Test-Handoff 'VALORANT mismatch' { $w.receipt.data.valorant=$true } 'SKIP/SKIP' 12 'verified Personal'
Test-Handoff 'Search mismatch' { $w.receipt.data.windowsSearch='Disable' } 'SKIP/SKIP' 12 'verified Personal'
Test-Handoff 'Windows safety stop' {Set-PartialWindows; $w.receipt.data.maintenanceAllowed=$false} 'SKIP/SKIP' 1 'Windows setting failed.'
Test-Handoff 'Windows incomplete' {Set-PartialWindows; $w.receipt.data.completed=$false} 'SKIP/SKIP' 1 'Windows setting failed.'
Test-Handoff 'Windows false partial' {Set-PartialWindows; $w.receipt.data.failureCount=0} 'SKIP/SKIP' 1 'Windows setting failed.'
Test-Handoff 'Windows exit mismatch' { $w.process=1 } 'SKIP/SKIP' 1 'skipped'
Test-Handoff 'Debloat missing' { $d.Remove('receipt') } 'ERROR/SKIP' 12 'did not return'
Test-Handoff 'Debloat invalid success' { $d.receipt.data.failedNames=@('Microsoft.Example') } 'ERROR/SKIP' 12 'did not return'
Test-Handoff 'Debloat consent cancelled' {Set-PartialDebloat; $d.receipt.data.completed=$false} 'ERROR/SKIP' 13 'One app remains.'
Test-Handoff 'Debloat incomplete' {Set-PartialDebloat; $d.receipt.data.Remove('failedNames'); $d.receipt.verifiedPartial=$true} 'ERROR/SKIP' 13 'skipped'
Test-Handoff 'Debloat empty failed list' {Set-PartialDebloat; $d.receipt.data.failedNames=@()} 'ERROR/SKIP' 13 'skipped'
Test-Handoff 'Debloat invalid failed list' {Set-PartialDebloat; $d.receipt.data.failedNames='not an array'} 'ERROR/SKIP' 13 'skipped'
Test-Handoff 'Debloat inconsistent removal' {Set-PartialDebloat; $d.receipt.data.removed=2} 'ERROR/SKIP' 13 'skipped'
Test-Handoff 'Debloat conflicting names' {Set-PartialDebloat; $d.receipt.data.removedNames=@('Microsoft.Example')} 'ERROR/SKIP' 13 'skipped'
Test-Handoff 'Debloat Xbox mismatch' {Set-PartialDebloat; $d.receipt.data.xboxCompatible=$false} 'ERROR/SKIP' 13 'skipped'
Test-Handoff 'Debloat exit mismatch' {Set-PartialDebloat; $d.process=8} 'ERROR/SKIP' 8 'skipped'
Test-Handoff 'Cleanup missing' { $c.Remove('receipt') } 'OK/ERROR' 12 'did not return'
Test-Handoff 'Cleanup verification failed' { $c.receipt.data.Success=$false } 'OK/ERROR' 12 'did not return'
Test-Handoff 'Cleanup error after partial' {Set-PartialDebloat; $c.process=$c.receipt.exitCode=1; $c.receipt.success=$false; $c.receipt.message='Cleanup failed.'} 'ERROR/ERROR' 13 'Cleanup failed.'

# Cross the real Windows PowerShell 5.1 JSON boundary. Extract only the three
# dispatch clauses, the result writer and the inert ends of both inventory
# functions. No engine entry points, registry edits, scans or uninstallers run.
function Read-WorkerTree([string]$File) {
    $path=Join-Path $PSScriptRoot "../src/$File"
    $errors=$null
    $tree=[Management.Automation.Language.Parser]::ParseFile($path,[ref]$null,[ref]$errors)
    if ($errors.Count) { throw "Invalid source in $File" }
    $tree
}
function Get-WorkerBody($Tree,[string]$Name) {
    $fn=$Tree.Find({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq $Name},$true)
    if (!$fn) { throw "Missing worker function $Name" }
    $fn
}
function Get-DispatchClause($Tree,[string]$Action) {
    foreach ($switchAst in $Tree.FindAll({param($n) $n -is [Management.Automation.Language.SwitchStatementAst]},$true)) {
        foreach($pair in $switchAst.Clauses) {
            if ($pair.Item1.Extent.Text -ceq "'$Action'") {
                $text=$pair.Item2.Extent.Text
                return [scriptblock]::Create($text.Substring(1,$text.Length-2))
            }
        }
    }
    throw "Missing action $Action"
}
$windows=Read-WorkerTree 'PremiumWindowsAction.ps1'
$debloat=Read-WorkerTree 'PremiumDebloatAction.ps1'
$actions=@{
    'apply-personal'=(Get-DispatchClause $windows 'apply-personal')
    'uninstall-recommended'=(Get-DispatchClause $debloat 'uninstall-recommended')
    'cleanup-recommended-personal'=(Get-DispatchClause $windows 'cleanup-recommended-personal')
}
$writer=Get-WorkerBody (Read-WorkerTree 'PremiumHeadlessCommon.ps1') 'Write-TaC9PremiumResult'
. ([scriptblock]::Create($writer.Extent.Text))
$debloatBody=(Get-WorkerBody $debloat 'Invoke-TaC9PremiumPersonalDebloat').Body.EndBlock.Statements
$debloatTail=[scriptblock]::Create((($debloatBody | Select-Object -Last 6 | ForEach-Object { $_.Extent.Text }) -join [Environment]::NewLine))
if (!$debloatTail.ToString().StartsWith('$desktopNote =') -or $debloatTail.ToString() -match 'Remove-|Start-Process') { throw 'Recheck the isolated Debloat result block' }
$cleanupBody=(Get-WorkerBody (Read-WorkerTree 'PremiumCleanupWorkspace.ps1') 'Invoke-TaC9PersonalRecommendedCleanup').Body.EndBlock.Statements
$empty=($cleanupBody | Where-Object { $_.Extent.Text.StartsWith('if (-not $selected.Count)') }).Extent.Text
if (!$empty -or $empty -match 'Invoke-TaC9CleanupWorkspace|Remove-|Start-Process') { throw 'Missing isolated Cleanup result block' }
$emptyCleanup=[scriptblock]::Create($empty)
function Get-TaC9PremiumArg { $receiptPath }
function Get-TaC9PremiumAction { $action }
function Write-TaC9PremiumSupportEvent {}
function Write-TaC9PremiumChildProgress {}
function Test-TaC9SecurityEdition { $false }
function Resolve-TaC9ValorantChoice { $request.valorant }
function Get-TaC9RpsXboxChoice { $request.xboxCompatible }
function New-TaC9ReviewedPersonalSettingsRunner { 'fixture' }
function Start-TaC9ApplyProcessHidden { 'mock' }
function Save-TaC9PremiumReviewedPersonalPreferences {}
function Wait-TaC9PremiumProcess {
    param($Process,$RetainedProgressPath)
    if ($Process -ne 'mock') { throw 'Only the stub process is allowed' }
    Set-Content -LiteralPath $RetainedProgressPath -Value $lines -Encoding UTF8
    return $workerExit
}
function Invoke-TaC9PremiumInteractiveRemoval { [pscustomobject]@{Status=$desktopStatus;Detail='Simulated uninstaller'} }
function Clear-TaC9PremiumDebloatCache {}
function Invoke-TaC9PremiumPersonalDebloat {
    param([bool]$XboxCompatible)
    $removed=@();$absent=@();$failed=@();$copilot=$null
    if ($app -eq 'removed') { $removed=@('Example.Removed') }
    if ($app -eq 'failed') { $failed=@('Example.Blocked') }
    if ($app -eq 'absent') { $absent=@('Example.Absent') }
    if ($desktopStatus) { $copilot=[pscustomobject]@{Name='Test'} }
    $names=$removed+$absent+$failed
    & $debloatTail
}
function Invoke-TaC9PersonalRecommendedCleanup {
    param([bool]$XboxCompatible)
    $selected=@();$deferred=@()
    & $emptyCleanup
}
function Invoke-DispatchFixture([string]$Action,[hashtable]$Target) {
    $receiptPath=Join-Path $LogsDir ([guid]::NewGuid().ToString('N')+'.json')
    $retained=$null
    $exitCode=0
    try {
        . $actions[$Action]
        $Target.raw=[IO.File]::ReadAllText($receiptPath)
        $Target.process=$exitCode
    } finally {
        if ($retained -and [IO.Path]::GetDirectoryName($retained) -eq $LogsDir) { [IO.File]::Delete($retained) }
        [IO.File]::Delete($receiptPath)
    }
}
function Test-ScriptContract([string]$App,[int]$WorkerExit,[string]$DesktopStatus,[string]$Expected,[int]$Exit,[string]$Detail) {
    $lines=@('OK|1|2|Example verified')
    if ($workerExit -eq 13) { $lines+=@('ERROR|2|2|Example setting failed','FAIL|2|2|Personal Settings needs attention. Example setting failed') }
    else { $lines+=@('OK|2|2|Example verified','DONE|2|2|Finished.') }
    Test-Handoff "PS5.1 $App $WorkerExit $DesktopStatus" {
        $request=[pscustomobject]$choices
        Invoke-DispatchFixture 'apply-personal' $w
        $request=[pscustomobject]@{confirmRecommendedMaintenance=$true;xboxCompatible=$choices.xboxCompatible}
        Invoke-DispatchFixture 'uninstall-recommended' $d
        Invoke-DispatchFixture 'cleanup-recommended-personal' $c
    } $Expected $Exit $Detail
}
$LogsDir=Join-Path ([IO.Path]::GetTempPath()) ('TaC9HandoffFixture-'+[guid]::NewGuid().ToString('N'))
$null=[IO.Directory]::CreateDirectory($LogsDir)
try {
    Test-ScriptContract 'empty' 0 '' 'OK/OK' 0 'no eligible apps'
    Test-ScriptContract 'removed' 0 '' 'OK/OK' 0 '1 removed'
    Test-ScriptContract 'absent' 0 '' 'OK/OK' 0 '1 already absent'
    Test-ScriptContract 'failed' 0 '' 'ERROR/OK' 13 'Example.Blocked'
    Test-ScriptContract 'empty' 13 '' 'OK/OK' 1 'Example setting failed'
    Test-ScriptContract 'failed' 13 '' 'ERROR/OK' 1 'Example.Blocked'
    Test-ScriptContract 'empty' 0 'Canceled' 'ERROR/SKIP' 13 'Canceled'
    Test-ScriptContract 'empty' 0 'Restart required' 'ERROR/SKIP' 13 'Restart required'
    Test-ScriptContract 'empty' 0 'Unverified' 'ERROR/SKIP' 13 'Unverified'
    Test-ScriptContract 'empty' 0 'Still installed' 'ERROR/OK' 13 'Still installed'
} finally { [IO.Directory]::Delete($LogsDir) }
Write-Output "PASS: $checks native Personal Settings receipt, safety and progress cases including real PowerShell 5.1 JSON. No worker process started."
