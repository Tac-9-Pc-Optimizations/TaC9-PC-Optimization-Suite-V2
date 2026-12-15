# Exercise the real Apply/Restore gate, progress, journal and snapshot integrity logic.
# Import only the worker and file helpers. No live operations or system readers are loaded.
$ErrorActionPreference='Stop'
if ($PSVersionTable.PSEdition -ne 'Desktop') {
    & "$env:WINDIR\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -NonInteractive -File $PSCommandPath
    if ($LASTEXITCODE -ne 0) { throw 'Personal Settings partial maintenance fixture failed.' }
    return
}
$source=Join-Path $PSScriptRoot '../src/PremiumPersonalSettingsV2.ps1'
$tokens=$null; $parseErrors=$null
$ast=[Management.Automation.Language.Parser]::ParseFile($source,[ref]$tokens,[ref]$parseErrors)
if ($parseErrors.Count) { throw $parseErrors[0] }
foreach ($name in 'Invoke-TaC9RpsProfileWorker','Test-TaC9RpsCanceled','Read-TaC9RpsSnapshot','Get-TaC9RpsHash','Write-TaC9RpsJson','Write-TaC9RpsProgress') {
    $fn=@($ast.EndBlock.Statements | Where-Object { $_ -is [Management.Automation.Language.FunctionDefinitionAst] -and $_.Name -eq $name })
    if ($fn.Count -ne 1) { throw "Missing or duplicate function $name" }
    . ([scriptblock]::Create($fn[0].Extent.Text))
}

function New-TaC9RpsSnapshot { return $script:snapshotFixture }
function New-TaC9RpsRestorePoint {
    [pscustomobject]@{Description='TaC9 Personal Settings 0000';SequenceNumber=123;CreationTime='20261215123300.000000-000'}
}
function Assert-TaC9RpsSnapshot($Snapshot,$Path,$Root,[switch]$SkipIdentity) {
    if (!$Snapshot.Fixture -or $Root -ne $script:fixture -or !$Path.StartsWith($Root+'\')) { throw 'Unexpected snapshot.' }
}
function Get-TaC9RpsValorantContext { return [pscustomobject]@{Fixture=$true} }
function Invoke-TaC9RpsOperation($Operation,$Directory,$Restore) {
    $script:calls.Add($Operation.Id)
    if ([IO.Path]::GetDirectoryName($Directory) -ne $script:fixture) { throw 'Unexpected fixture directory.' }
    switch ($Operation.Behavior) {
        'Ok' { return }
        'Warn' { return [pscustomobject]@{State='WARN'; Verified=$false; Touched=$false; Detail='Unavailable fixture'; RestartRequired=$false} }
        'Cancel' { throw [System.OperationCanceledException]::new('Canceled fixture') }
        'WrappedCancel' { [Threading.CancellationToken]::new($true).ThrowIfCancellationRequested() }
        'NativeCancel' { throw [ComponentModel.Win32Exception]::new(1223) }
        'PackageCancel' { throw [Runtime.InteropServices.COMException]::new('Canceled package fixture',0x80073CF8) }
        'Timeout' { throw [TimeoutException]::new('Timed out fixture') }
        'RetainedApps' { return [pscustomobject]@{State='RetainedApps'; Detail='Windows retained Microsoft.Copilot.'} }
        'BadHash' { [IO.File]::AppendAllText((Join-Path $Directory 'snapshot.json'),' ') }
        'BadAttempted' { [IO.File]::WriteAllText((Join-Path $Directory 'journal.json'),'{"Attempted":[],"Completed":["op1"]}') }
        'BadCompleted' { [IO.File]::WriteAllText((Join-Path $Directory 'journal.json'),'{"Attempted":["op1","op2"],"Completed":[]}') }
        'BrokenJournal' { [IO.File]::WriteAllText((Join-Path $Directory 'journal.json'),'{') }
        'JournalBusy' {
            # The write *after* a successful isolated operation is a hard failure.
            $script:held=[IO.File]::Open((Join-Path $Directory 'journal.json'), 'Open','Read','None')
            return
        }
        'Fail' {}
        default { throw 'Unexpected fixture behavior.' }
    }
    throw "Fixture failure $($Operation.Id)"
}

$script:cases=0; $script:checks=0
function Assert-Fixture([bool]$Valid,[string]$Reason) {
    $script:checks++
    if (!$Valid) { throw "$caseName - $Reason. Failures: $($result.Failures -join ', ')" }
}
function Test-Case {
    param([string]$CaseName,[string[]]$Steps,[bool]$Allow,[int]$FailureCount=1,
          [string[]]$Warnings=@(),[string]$Search='Enable',[string]$RestorePath='',[string]$ExpectedCalls)
    $script:cases++
    $stepsForSnapshot=for ($i=0; $i -lt $Steps.Count; $i++) {
        $type,$behavior=$Steps[$i] -split ':'
        [pscustomobject]@{Id='op'+($i+1); Type=$type; Label=$Steps[$i]; Name='Fixture'; Behavior=$behavior; Change=@{Type='Policy'}}
    }
    $script:snapshotFixture=[pscustomobject]@{
        Fixture=$true; Operations=@($stepsForSnapshot); Warnings=$Warnings; WindowsSearchChoice=$Search
    }
    $script:calls=New-Object Collections.Generic.List[string]
    $mode=if ($RestorePath) { 'Restore' } else { 'Apply' }
    $progress=Join-Path $script:fixture ($CaseName+'.progress')
    $configuration=[pscustomobject]@{Mode=$mode; BackupRoot=$script:fixture; ProgressPath=$progress; SnapshotPath=$RestorePath}
    $script:held=$null
    try { $result=Invoke-TaC9RpsProfileWorker $configuration }
    finally { if ($script:held) { $script:held.Dispose() } }
    if (!$ExpectedCalls) { $ExpectedCalls=$script:snapshotFixture.Operations.Id -join ',' }
    Assert-Fixture (($script:calls -join ',') -ceq $ExpectedCalls) 'Wrong operations or order'
    $receipt=[IO.File]::ReadAllText((Join-Path ([IO.Path]::GetDirectoryName($result.SnapshotPath)) 'result.json')) | ConvertFrom-Json
    foreach ($item in $result,$receipt) {
        Assert-Fixture ($Allow.Equals($item.AllowPartialMaintenance)) "Expected partial maintenance $Allow"
        Assert-Fixture ($item.Failures.Count -eq $FailureCount) "Expected $FailureCount failures"
        Assert-Fixture ($item.ExitCode -eq [int]($FailureCount -gt 0)) 'Incorrect exit code'
        Assert-Fixture (($item.Status -eq 'Failed') -eq ($FailureCount -gt 0)) 'Incorrect status'
    }
    $terminal=if ($FailureCount) { 'FAIL' } elseif ($Warnings.Count) { 'DONE_WARN' } else { 'DONE' }
    Assert-Fixture (([IO.File]::ReadAllLines($progress)[-1]).StartsWith($terminal+'|')) 'Incorrect terminal progress'
    $script:lastSnapshot=$result.SnapshotPath
}

$temp=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')
$leaf='personal-gate-test-'+[guid]::NewGuid().ToString('N')
$script:fixture=Join-Path $temp $leaf
[IO.Directory]::CreateDirectory($script:fixture) | Out-Null
try {
    Test-Case 'complete' @('Power:Ok') $false 0
    Test-Case 'note' @('Power:Ok') $false 0 -Warnings @('RSS: no supported physical network adapter was confirmed.')
    Test-Case 'search-keep' @('Power:Ok') $false 0 -Warnings @('Windows Search is missing.') -Search Keep
    Test-Case 'search-disabled' @('Power:Ok') $true -Warnings @('Windows Search is missing.') -Search Disable
    Test-Case 'search-unverified' @('WindowsSearch:Warn','Power:Ok') $true
    Test-Case 'multiple' @('Registry:Fail','Input:Ok','Rss:Fail') $true 2
    Test-Case 'restore' @() $false 2 -RestorePath $script:lastSnapshot -ExpectedCalls 'op3,op2,op1'
    foreach ($type in 'Registry','AdvancedRegistry','GroupRegistry','ReferencePreference','Animation','Input','Environment',
             'FullscreenLayers','MapsService','ServiceStartup','WindowsSearch','Nagle','Rss','Trim','Hibernation') {
        Test-Case $type @(($type+':Fail'),'Power:Ok') $true
    }
    Test-Case 'none-completed' @('Registry:Fail','ServiceStartup:Warn') $false
    Test-Case 'power-failure' @('Input:Ok','Power:Fail') $false
    Test-Case 'ai-inventory-failure' @('Input:Ok','AiPackages:Fail') $false
    Test-Case 'ai-retained' @('Input:Ok','AiPackages:RetainedApps') $true
    Test-Case 'empty' @() $false -Warnings @('Windows Search is missing.')
    foreach ($type in 'ValorantRepair','Virtualization','Recall','Service','TscSyncPolicy','Unknown') {
        Test-Case $type @('Input:Ok',($type+':Fail'),'Rss:Fail') $false 2
    }
    Test-Case 'valorant-unverified' @('Input:Ok','ValorantRepair:Warn','Rss:Fail') $false
    foreach ($cancellation in 'Cancel','WrappedCancel','NativeCancel','PackageCancel','Timeout') {
        Test-Case $cancellation @('Input:Ok',('Rss:'+$cancellation),'Power:Ok') $false -ExpectedCalls 'op1,op2'
    }
    foreach ($action in 'BadHash','BadAttempted','BadCompleted','BrokenJournal') {
        Test-Case $action @('Input:Ok',('Rss:'+$action)) $false 2
    }
    Test-Case 'journal-busy' @('Input:Ok','Registry:Fail','Rss:JournalBusy') $false 2
    [pscustomobject]@{Passed=$true; Cases=$script:cases; Checks=$script:checks; PowerShell=$PSVersionTable.PSVersion.ToString(); LiveSettings=$false} | ConvertTo-Json -Compress
} finally {
    $resolved=(Resolve-Path -LiteralPath $script:fixture).Path
    if ([IO.Path]::GetDirectoryName($resolved) -ne $temp -or [IO.Path]::GetFileName($resolved) -cne $leaf -or
        ((Get-Item -LiteralPath $resolved).Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw 'Unexpected fixture cleanup location.' }
    Remove-Item -LiteralPath $resolved -Recurse -Force
}
