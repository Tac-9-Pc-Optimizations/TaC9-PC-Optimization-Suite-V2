# Only import the functions under test. All restore providers and settings operations
# are test doubles. Real file writes are confined to a new per-run fixture folder.
[CmdletBinding()]
param([string]$Source)
$ErrorActionPreference='Stop'
if (!$Source) { $Source=Join-Path $PSScriptRoot '../src/PremiumPersonalSettingsV2.ps1' }
$tokens=$null; $parseErrors=$null
$ast=[Management.Automation.Language.Parser]::ParseFile((Resolve-Path -LiteralPath $Source).Path,[ref]$tokens,[ref]$parseErrors)
if ($parseErrors.Count) { throw $parseErrors[0] }
foreach ($name in 'Invoke-TaC9RpsProfileWorker','Test-TaC9RpsCanceled','Read-TaC9RpsSnapshot','Get-TaC9RpsHash','Write-TaC9RpsJson','Write-TaC9RpsProgress','New-TaC9RpsRestorePoint','Get-TaC9RpsRestorePoints') {
    $fn=@($ast.EndBlock.Statements | Where-Object { $_ -is [Management.Automation.Language.FunctionDefinitionAst] -and $_.Name -eq $name })
    if ($fn.Count -ne 1) {throw "Unexpected function count for $name"}
    . ([scriptblock]::Create($fn[0].Extent.Text))
}
$script:checks=0
function Assert-RestoreFixture([bool]$Ok,[string]$Why) {
    if (!$Ok) {throw "$script:scenario - $Why"}
    $script:checks++
}
function New-TaC9RpsSnapshot {
    [pscustomobject]@{Fixture=$true; Operations=@([pscustomobject]@{Type='Input';Id='input';Label='Fixture change'}); Warnings=@()}
}
function Assert-TaC9RpsSnapshot($Snapshot,$Path,$Root,[switch]$SkipIdentity) {
    if (!$Snapshot.Fixture -or $Root -ne $script:folder) { throw 'Unexpected snapshot' }
}
function Get-TaC9RpsValorantContext { [pscustomobject]@{Fixture=$true} }
function Invoke-TaC9RpsOperation($Operation,$Directory,$Restore) {
    $script:actions++
    Assert-RestoreFixture ($Operation.Id -eq 'input') 'Unknown change'
    $point=Get-Content -Raw -LiteralPath (Join-Path $Directory 'restore-point.json') | ConvertFrom-Json
    Assert-RestoreFixture ($point.SequenceNumber -eq 82 -and $point.Description -ceq $script:requested) 'No verified receipt before first operation'
}
function Start-Sleep {param($Milliseconds)}
function Get-CimInstance {
    [CmdletBinding()]param($Namespace,$ClassName,$Property,$OperationTimeoutSec)
    if ($ClassName -ne 'SystemRestore' -or $Namespace -ne 'root/default') {throw 'Unexpected Windows inventory'}
    $script:reads++
    if ($script:scenario -eq 'failed-before' -or ($script:reads -gt 1 -and $script:scenario -eq 'failed-after')) {throw 'Fixture provider unavailable'}
    if ($script:scenario -ne 'first') {
        [pscustomobject]@{SequenceNumber=81;Description='Pre-existing point';CreationTime='previous'}
    }
    if (!$script:requested) {return}
    if ($script:scenario -in 'silent-throttle','warn-throttle') {return}
    if ($script:scenario -eq 'late' -and $script:reads -lt 4) {return}
    $description=if ($script:scenario -eq 'unrelated') {'Windows Update'} else {$script:requested}
    $seq=if ($script:scenario -eq 'reused') {81} else {82}
    $time=if ($script:scenario -eq 'missing-time') {''} else {'fixture-time'}
    [pscustomobject]@{SequenceNumber=$seq;Description=$description;CreationTime=$time}
    if ($script:scenario -eq 'ambiguous') {[pscustomobject]@{SequenceNumber=83;Description=$description;CreationTime=$time}}
}
function Checkpoint-Computer {
    [CmdletBinding()]param($Description,$RestorePointType)
    $script:creates++
    Assert-RestoreFixture ($script:reads -eq 1 -and $script:actions -eq 0) 'Wrong creation order'
    Assert-RestoreFixture ($RestorePointType -eq 'MODIFY_SETTINGS' -and $Description -match '^TaC9 Personal Settings .+ [a-f0-9]{8}$') 'Invalid checkpoint'
    $script:requested=$Description
    if ($script:scenario -eq 'disabled') {throw 'System Protection is off'}
    if ($script:scenario -eq 'warn-throttle') {Write-Warning 'Fixture frequency restriction'}
}
foreach ($cmd in 'Checkpoint-Computer','Get-CimInstance','Invoke-TaC9RpsOperation') {
    if ((Get-Command $cmd).CommandType -ne 'Function') {throw 'Missing test double'}
}
$parent=Join-Path $PSScriptRoot '../test-artifacts/personal-restore-fixtures'
$script:folder=[IO.Path]::GetFullPath((Join-Path $parent ([guid]::NewGuid().ToString('N'))))
[IO.Directory]::CreateDirectory($script:folder) | Out-Null
$scenarios='first','next','late','silent-throttle','warn-throttle','disabled','failed-before','failed-after','unrelated','reused','missing-time','ambiguous'
foreach ($script:scenario in $scenarios) {
    $script:reads=0; $script:actions=0; $script:creates=0; $script:requested=''
    $progress=Join-Path $script:folder ($script:scenario+'.progress')
    $r=Invoke-TaC9RpsProfileWorker ([pscustomobject]@{Mode='Apply';BackupRoot=$script:folder;ProgressPath=$progress})
    $directory=[IO.Path]::GetDirectoryName($r.SnapshotPath)
    $journal=(Get-Content -Raw -LiteralPath (Join-Path $directory 'journal.json')|ConvertFrom-Json)
    $saved=(Get-Content -Raw -LiteralPath (Join-Path $directory 'result.json')|ConvertFrom-Json)
    $log=Get-Content -Raw -LiteralPath $progress
    Assert-RestoreFixture ($script:creates -eq [int]($script:scenario -ne 'failed-before')) 'Unexpected checkpoint count'
    if ($script:scenario -in 'first','next','late') {
        Assert-RestoreFixture ($r.ExitCode -eq 0 -and $script:actions -eq 1 -and $journal.Completed.Count -eq 1) 'Expected verified Apply'
        Assert-RestoreFixture ($saved.WindowsRestorePoint.SequenceNumber -eq 82 -and $log -match 'Windows restore point verified') 'Missing proof'
        $undo=Invoke-TaC9RpsProfileWorker ([pscustomobject]@{Mode='Restore';SnapshotPath=$r.SnapshotPath;BackupRoot=$script:folder;ProgressPath=$progress})
        Assert-RestoreFixture ($undo.ExitCode -eq 0 -and $script:actions -eq 2 -and $script:creates -eq 1) 'Restore unexpectedly requires a new point'
    } else {
        Assert-RestoreFixture ($script:actions -eq 0 -and $journal.Attempted.Count -eq 0) 'Unsafe pre-checkpoint change'
        Assert-RestoreFixture ($r.ExitCode -ne 0 -and !$saved.AllowPartialMaintenance -and !$saved.WindowsRestorePoint) 'Unsafe follow-up or false proof'
        Assert-RestoreFixture ($log -match 'Stopped before applying settings' -and $log -notmatch 'restore point verified') 'Unclear startup failure'
        Assert-RestoreFixture ($log -match 'SystemPropertiesProtection.exe' -and $log -match 'Configure > Turn on system protection > Apply') 'Missing instructions to enable protection'
        if ($script:scenario -eq 'warn-throttle') {Assert-RestoreFixture ($log -match 'Fixture frequency restriction') 'Lost the Windows warning'}
    }
}
Write-Output "PASS $script:checks restore point checks in $($scenarios.Count) simulated Windows scenarios"
