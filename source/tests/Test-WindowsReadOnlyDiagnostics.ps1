[CmdletBinding()]
param([string]$StagedWindowsEngine)
$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
$script:checks=0
function Check([bool]$Condition,[string]$Message) {
    if(!$Condition){throw $Message}
    $script:checks++
}
function Reject([scriptblock]$Action,[string]$Message) {
    $caught=$false
    try { & $Action | Out-Null } catch { $caught=$true }
    Check $caught $Message
}

$files=@((Join-Path $root 'src/PremiumWindowsAction.ps1'),(Join-Path $root 'src/PremiumHeadlessCommon.ps1'))
if ($StagedWindowsEngine) { $files=@($StagedWindowsEngine) }
$functions=@('Get-TaC9WindowsDiagnosticCommand','Get-TaC9WindowsDiagnosticReport','Invoke-TaC9WindowsDiagnostic',
             'Resolve-TaC9PremiumWindowsCardSelection','Resolve-TaC9PremiumWindowsCard',
             'Get-TaC9PremiumSupportOperationLabel','Write-TaC9PremiumSupportEvent','Write-TaC9PremiumResult')
$loaded=@{}
foreach ($file in $files) {
    $tokens=$null; $errors=$null
    $ast=[Management.Automation.Language.Parser]::ParseFile((Resolve-Path $file).Path,[ref]$tokens,[ref]$errors)
    Check (!$errors.Count) "Cannot parse $file"
    foreach ($f in $ast.FindAll({param($node) $node -is [Management.Automation.Language.FunctionDefinitionAst]},$true)) {
        if ($f.Name -notin $functions) { continue }
        $source=$f.Extent.Text
        if ($f.Name -eq 'Invoke-TaC9WindowsDiagnostic') {
            Check ($source.Contains('New-Object Diagnostics.Process')) 'Missing mock boundary'
            $source=$source.Replace('New-Object Diagnostics.Process','New-FixtureProcess')
            Check ($source -notmatch 'Start-Process|Process\]::|Diagnostics\.Process|&\s*\$exe') 'Unexpected native launch path'
        }
        . ([scriptblock]::Create($source))
        $loaded[$f.Name]=$true
    }
    $raw=[IO.File]::ReadAllText((Resolve-Path $file).Path)
    $start=$raw.IndexOf('if ($premiumAction -in @(''dism-check'',''dism-scan'',''sfc-verify''))')
    if ($start -ge 0) {
        $end=$raw.IndexOf('if ($premiumAction -notlike ''query-*''',$start)
        Check ($end -gt $start) 'Missing read-only dispatch boundary'
        $body=$raw.Substring($start,$end-$start)
        Check ($body -notmatch 'RestoreHealth|/scannow|New-TaC9ApplySelectedScript|Start-Process|Clear-TaC9') 'Diagnostics crossed a maintenance boundary'
        Check ($body.Contains('exit $exitCode')) 'A diagnostic might fall into a repair branch'
        $dispatch=[scriptblock]::Create($body.Replace('exit $exitCode','return $exitCode'))
    }
}
Check ($loaded.Count -eq $functions.Count -and $null -ne $dispatch) 'Diagnostics or support log helpers were not staged'
$defs=@{
    'dism-check'=@('dism.exe','/Online /Cleanup-Image /CheckHealth /English')
    'dism-scan'=@('dism.exe','/Online /Cleanup-Image /ScanHealth /English')
    'sfc-verify'=@('sfc.exe','/verifyonly')
}
foreach ($name in $defs.Keys) {
    $cmd=Get-TaC9WindowsDiagnosticCommand $name
    Check ($cmd.exe -ceq $defs[$name][0] -and $cmd.arguments -ceq $defs[$name][1]) "Unexpected native diagnostic for $name"
}
foreach ($bad in @('dism','sfc','repair-full','/RestoreHealth','sfc-verify /scannow','dism-check /Source:C:\Temp','*')) {
    Reject {Get-TaC9WindowsDiagnosticCommand $bad} "Invalid action accepted $bad"
}
$script:Items=@(4,7,17,18,19,31 | ForEach-Object {[pscustomobject]@{Order=$_}})
foreach ($n in @(17,18,19)){
    Reject {Resolve-TaC9PremiumWindowsCardSelection @($n)} "Card $n bypassed the named repair route"
    Reject {Resolve-TaC9PremiumWindowsCardSelection @(4,$n)} "Mixed repair selection accepted for card $n"
}
Check ((Resolve-TaC9PremiumWindowsCardSelection @(4,7)).orders.Count -eq 2) 'Unrelated card selection broken'
Check ((Resolve-TaC9PremiumWindowsCardSelection @(31)).orders[0] -eq 31) 'Windows Update card selection broken'

# Native process streams, all file I/O and UI events below are isolated in memory.
function New-FixtureProcess {
    $script:proc=[pscustomobject]@{
        StartInfo=[pscustomobject]@{FileName='';Arguments='';CreateNoWindow=$false;UseShellExecute=$true;RedirectStandardOutput=$false;RedirectStandardError=$false}
        StandardOutput=[IO.StringReader]::new($script:stdout)
        StandardError=[IO.StringReader]::new($script:stderr)
        ExitCode=$script:nativeExit;started=0;waited=$false;disposed=$false
    }
    $script:proc|Add-Member ScriptMethod Start { $this.started++;return $true }
    $script:proc|Add-Member ScriptMethod WaitForExit { $this.waited=$true }
    $script:proc|Add-Member ScriptMethod Dispose { $this.disposed=$true;$this.StandardOutput.Dispose();$this.StandardError.Dispose() }
    return $script:proc
}
function Test-Path {param($LiteralPath,$PathType) return !$script:missing}
function Get-TaC9PremiumArg {param($Name) return ''}
function Get-TaC9PremiumSupportLogRoot {return $root}
function Get-TaC9PremiumAction {return $script:premiumAction}
function Add-Content {param($LiteralPath,$Value,$Encoding,[switch]$Force) $script:entry=$Value}
function Write-TaC9PremiumChildProgress {param($Percent,$Stage,$Detail) $script:event=@($Percent,$Stage,$Detail)}
$script:TaC9PremiumSupportArea='Windows'
$script:missing=$true
Reject {Invoke-TaC9WindowsDiagnostic 'sfc-verify'} 'Missing utility accepted'
$script:missing=$false
$clean='No component store corruption detected. The operation completed successfully.'
$sfc='Windows Resource Protection did not find any integrity violations.'
$cases=@(
    @('dism-check',0,$clean,'clean',$null,'flag recorded'),
    @('dism-scan',0,$clean,'clean',$false,'No component store corruption'),
    @('dism-check',0,'The component store is repairable.','remaining',$true,'detected'),
    @('dism-scan',0,'The component store cannot be repaired.','remaining',$true,'cannot be repaired'),
    @('dism-scan',0,'The component store is not repairable.','remaining',$true,'cannot be repaired'),
    @('dism-scan',0,'The operation completed successfully.','unverified',$null,'unconfirmed'),
    @('dism-scan',0,'','unverified',$null,'unconfirmed'),
    @('dism-scan',5,$clean,'unverified',$null,'successfully'),
    @('dism-scan',0,$clean,'unverified',$null,'could not complete','Error: 0x800f081f'),
    @('dism-scan',3010,$clean,'unverified',$null,'Restart'),
    @('dism-scan',0,('The component store is repairable. '+$clean),'remaining',$true,'detected'),
    @('sfc-verify',0,($sfc.ToCharArray() -join [char]0),'clean',$false,'verified'),
    @('sfc-verify',0,'Windows Resource Protection found integrity violations.','remaining',$true,'changes'),
    @('sfc-verify',1,'Windows Resource Protection found integrity violations.','remaining',$true,'changes'),
    @('sfc-verify',1,'Windows Resource Protection could not perform the requested operation.','unverified',$null,'could not complete'),
    @('sfc-verify',0,'There is a system repair pending which requires reboot to complete.','unverified',$null,'Restart'),
    @('sfc-verify',0,'Verification 100% complete.','unverified',$null,'unconfirmed'),
    @('sfc-verify',0,$clean,'unverified',$null,'unconfirmed'),
    @('dism-check',0,$sfc,'unverified',$null,'unconfirmed')
)
foreach ($case in $cases) {
    $script:premiumAction=$case[0]
    $script:nativeExit=$case[1]
    $script:stdout=('10.0% ' * 1100)+$case[2]
    $script:stderr=[string]$case[6]
    $script:entry=$null
    $script:event=$null
    $request=[pscustomobject]@{exe='bad.exe';arguments='/RestoreHealth';order=17}
    $result= & $dispatch
    $context=$premiumAction+' '+$case[5]
    $actual=Get-TaC9WindowsDiagnosticReport $premiumAction $nativeExit ($stdout+' '+$stderr)
    Check ($actual.verdict -ceq $case[3] -and $actual.verdictLabel.Contains($case[5])) "Bad verdict $context"
    Check ($case[4] -eq $actual.corruptionFound -and !$actual.repairPerformed -and $actual.diagnosticOnly) "Bad repair state $context"
    Check ($actual.completed -eq ($case[3] -ne 'unverified') -and $actual.healthy -eq ($case[3] -eq 'clean')) "Bad health classification $context"
    Check ($actual.summary -match 'No repair was run' -and $actual.nativeExitCode -eq $nativeExit) "Diagnostic summary incomplete $context"
    Check ($proc.started -eq 1 -and $proc.disposed -and $proc.waited) "Unexpected process lifecycle $context"
    Check ($proc.StartInfo.CreateNoWindow -and !$proc.StartInfo.UseShellExecute -and $proc.StartInfo.RedirectStandardOutput -and $proc.StartInfo.RedirectStandardError) "Unexpected shell or streams $context"
    Check ([IO.Path]::GetFileName($proc.StartInfo.FileName) -ceq $defs[$premiumAction][0] -and $proc.StartInfo.Arguments -ceq $defs[$premiumAction][1]) "Command changed $context"
    Check ($event[0] -eq 100 -and $event[1] -eq $actual.verdictLabel -and $event[2] -eq $actual.summary) "Wrong final status $context"
    Check ($entry -match 'no repair' -and $entry -match 'native exit' -and $entry -notmatch 'bad.exe|RestoreHealth|Logs\\|10\.0%') "Invalid support log $context"
    Check (($result -eq 0 -and $actual.healthy) -or ($result -eq 13 -and !$actual.healthy)) "Wrong command status $context"
}
Write-Output "PASS $script:checks read-only Windows diagnostic checks, $($cases.Count) fixture outcomes, no native commands started."
