# Compile only the native startup and routing logic. All launches, updates,
# sensor prompts and worker calls below end in counters, never in a PC change.
$ErrorActionPreference='Stop'
$root=Split-Path -Parent $PSScriptRoot
$source=[IO.File]::ReadAllText((Join-Path $root 'src/PremiumShell.cs'))
$sensors=[IO.File]::ReadAllText((Join-Path $root 'src/HealthSensorSupport.cs'))
$smoke=[IO.File]::ReadAllText((Join-Path $root 'src/PremiumV3Startup.cs'))
function Get-ShellFragment([string]$from,[string]$to) {
    $i=$source.IndexOf($from,[StringComparison]::Ordinal)
    if ($i -lt 0) { throw "Missing $from" }
    $j=$source.IndexOf($to,$i,[StringComparison]::Ordinal)
    if ($j -lt 0) { throw "Missing $to" }
    $source.Substring($i,$j-$i)
}
$script:checks=0
function Assert-Gate([bool]$ok,[string]$reason) {
    if (!$ok) { throw $reason }
    $script:checks++
}
$state=Get-ShellFragment 'private bool readyHandled;' 'private int activeMaintenanceOperations;'
$acceptance=Get-ShellFragment 'private void AcceptStartupRisk(' 'private bool mw4NatBusy;'
$dictionary=Get-ShellFragment 'private static object DictionaryValue(' 'private static string DictionaryString('
$route=Get-ShellFragment 'internal sealed class OperationRoute' 'internal sealed class HardwareInfo'
$policy=Get-ShellFragment 'internal sealed class UpdateRecoveryPolicy' 'internal sealed class PersonalProgressEventReader'
$servicing=Get-ShellFragment 'private static bool AllowsServicing(' 'private async Task<int> RunMappedOperationAsync('
$run=Get-ShellFragment 'private async Task<int> RunMappedOperationAsync(' 'private async Task<int> RunMappedOperationCoreAsync('
$inline=Get-ShellFragment 'private static bool IsIndividualTweakAction(' 'private async Task<int> RunEngineRouteAsync('
$read=Get-ShellFragment 'private static bool IsStartupRead(' 'private async void BeginQuery('
$query=Get-ShellFragment 'OperationRoute route = OperationRoute.ResolveQuery(key);' 'if (string.Equals(route.Target, "appupdater", StringComparison.Ordinal)'
$fixture=@"
using System;
using System.Collections.Generic;
using System.Globalization;
using System.Threading.Tasks;

public sealed class StartupRiskFixture
{
    $state
    $acceptance
    $dictionary
    $route
    $policy
    $inline
    $servicing
    $run
    $read
    bool closingForUpdate, sensorSupportBusy = false, mw4NatBusy = false, changingInlineSetting, applyingPersonalPreset;
    int activeMaintenanceOperations, activeAppUpdaterOperations, activeGatewayOperations=0;
    readonly UpdateRecoveryPolicy updateRecovery=new UpdateRecoveryPolicy();
    public int Prompts, Calls, FailedResults, FailedOverlays;
    public string repairMode = "standard";
    public bool Accepted { get { return startupRiskAccepted; } }
    public Dictionary<string,object> Reply;
    void Send(object result) { Reply = (Dictionary<string,object>)result; }
    void PromptForCpuSensorsOnHealthEntry() { Prompts++; }
    void SendOperation(double percent,int position,string text,bool done,bool success,string title,string description)
    {
        if (done && !success && text == StartupRiskMessage) FailedOverlays++;
    }
    void SendEngineResult(string type,string key,bool success,string message,object data,int exit)
    {
        if (!success && exit == 4 && message == StartupRiskMessage) FailedResults++;
    }
    public void Confirm(bool ready,bool complete,bool updating,object value)
    {
        readyHandled=ready; startupPreparationComplete=complete; closingForUpdate=updating;
        var request=new Dictionary<string,object>();
        if (value != null) request.Add("confirmed",value);
        AcceptStartupRisk(request);
    }
    public void Query(string key)
    {
        object payload=new Dictionary<string,object>();
        $query
        Calls++;
    }
    public int Run(string key,bool show)
    {
        object payload=new Dictionary<string,object> { { "confirmRecommendedMaintenance", false }, { "windowsSearch", "Enable" }, { "xboxCompatible", false }, { "valorant", true } };
        return RunMappedOperationAsync(key,payload,show).GetAwaiter().GetResult();
    }
    public int Service(string key, bool deep, object confirmation)
    {
        var request = new Dictionary<string,object> {
            { "repairMode", "standard" }, { "confirmed", true }, { "confirmDeepCleanup", deep }
        };
        if (confirmation != null) request["confirmCustomServicing"] = confirmation;
        return RunMappedOperationAsync(key,request,true).GetAwaiter().GetResult();
    }
    Task<int> RunMappedOperationCoreAsync(string key,object payload,bool show) { Calls++; return Task.FromResult(0); }
    Task<int> RunEngineRouteAsync(string key,OperationRoute route,object payload,bool report,bool query) { Calls++; return Task.FromResult(0); }
}
"@
Add-Type -TypeDefinition $fixture -Language CSharp
$gate=[StartupRiskFixture]::new()
foreach ($value in @($null,$false,1,'true')) {
    $gate.Confirm($true,$true,$false,$value)
    Assert-Gate (!$gate.Accepted -and $gate.Reply.type -ceq 'startupRiskAccepted' -and $gate.Reply.success -eq $false -and $gate.Reply.message) 'Missing, false or untyped confirmation was accepted'
}
foreach ($phase in @(@($false,$true,$false),@($true,$false,$false),@($true,$true,$true))) {
    $gate.Confirm($phase[0],$phase[1],$phase[2],$true)
    Assert-Gate (!$gate.Accepted -and !$gate.Reply.success -and $gate.Reply.message -and !$gate.Prompts) 'Early confirmation or acceptance while closing for an update'
}
$gate.Confirm($true,$true,$false,$false)
$patterns='normalized == "([^"]+)"'
$keys=[regex]::Matches(($route -split 'public static OperationRoute ResolveQuery')[0],$patterns)
Assert-Gate ($keys.Count -gt 20) 'Missing run route inventory'
foreach ($match in $keys) {
    $key=$match.Groups[1].Value
    if ($key -eq 'update') { continue }
    $before=$gate.FailedResults
    Assert-Gate ($gate.Run($key,$true) -eq 4 -and $gate.FailedResults -eq $before+1 -and !$gate.Calls) "Run allowed before confirmation: $key"
}
$overlays=$gate.FailedOverlays
Assert-Gate ($gate.Run('windowsApplyPersonal',$false) -eq 4 -and $gate.Run('windowsSetPreference',$true) -eq 4 -and $gate.FailedOverlays -eq $overlays -and !$gate.Calls) 'Redirect or inline write escaped the gate or opened an overlay'
$gate.Query(' appUpdaterExclusions ')
Assert-Gate (!$gate.Calls) 'Exclusions query changed settings before acceptance'
$reads=[regex]::Matches(($route -split 'public static OperationRoute ResolveQuery')[1],$patterns)
Assert-Gate ($reads.Count -gt 10) 'Missing read route inventory'
foreach ($match in $reads) {
    $key=$match.Groups[1].Value
    if ($key -eq 'appUpdaterExclusions') { continue }
    $before=$gate.Calls
    $gate.Query($key)
    Assert-Gate ($gate.Calls -eq $before+1) "Startup read was blocked: $key"
}
Assert-Gate ($gate.Run('update',$true) -eq 0 -and !$gate.Accepted) 'Suite self-update must stay separate from acceptance'
$gate=[StartupRiskFixture]::new()
$gate.Confirm($true,$true,$false,$true)
Assert-Gate ($gate.Accepted -and $gate.Reply.type -ceq 'startupRiskAccepted' -and $gate.Reply.success -and $gate.Prompts -eq 1) 'Native confirmation was not acknowledged'
$gate.Confirm($true,$true,$false,$true)
Assert-Gate ($gate.Prompts -eq 1) 'Repeated confirmation retriggered setup'
$gate.Query('appUpdaterExclusions')
Assert-Gate ($gate.Calls -eq 1 -and $gate.Run('windowsApplyPersonal',$true) -eq 0 -and $gate.Run('windowsSetPreference',$true) -eq 0 -and $gate.Calls -eq 3) 'Confirmed operations did not reach the stub'
Assert-Gate (![StartupRiskFixture]::new().Accepted) 'The next Suite window inherited acceptance'
foreach ($mode in @('tac9','unknown','standard')) {
    $gate = [StartupRiskFixture]::new()
    $gate.repairMode = $mode
    Assert-Gate ($gate.Service('repairFull',$false,$true) -eq 4 -and !$gate.Calls) "Servicing confirmation bypassed startup acceptance ($mode)"
    $gate.Confirm($true,$true,$false,$true)
    foreach ($key in @('dismCheck','dismScan','sfcVerify','windowsCleanupSelected')) {
        $before = $gate.Calls
        Assert-Gate ($gate.Service($key,$false,$null) -eq 0 -and $gate.Calls -eq $before+1) "Additional repair prompt for diagnostics or normal cleanup ($mode, $key)"
    }
    foreach ($key in @('repairFull','dism','sfc','windowsCleanupSelected')) {
        $deep = $key -eq 'windowsCleanupSelected'
        foreach ($value in @($null,$false,1,'true',$true)) {
            $before = $gate.Calls
            $code = $gate.Service($key,$deep,$value)
            if ($mode -eq 'standard' -or ($value -is [bool] -and $value)) {
                Assert-Gate ($code -eq 0 -and $gate.Calls -eq $before+1) "Confirmed dispatch blocked ($mode, $key)"
            } else {
                Assert-Gate ($code -eq 4 -and $gate.Calls -eq $before) "Missing or invalid servicing confirmation accepted ($mode, $key)"
            }
        }
    }
}
Assert-Gate ($source.Contains('{ "startupRiskRequired", true }') -and $source -match 'action == "acceptStartupRisk"\)\s*\{\s*AcceptStartupRisk\(message\)') 'Browser contract missing'
Assert-Gate ($sensors -match 'PromptForCpuSensorsOnHealthEntry\(\)\s*\{\s*if \(!startupRiskAccepted' -and $sensors -match 'InstallCpuSensorSupportAsync\(\)\s*\{\s*if \(!startupRiskAccepted') 'Sensor install bypass'
Assert-Gate ($smoke.Contains('await VerifyStartupRiskAsync(directory);') -and $smoke.Contains("getElementById('startupRiskContinue').click()")) 'Smoke does not exercise the live acceptance controls'
"PASS: $script:checks isolated native startup gate checks."
