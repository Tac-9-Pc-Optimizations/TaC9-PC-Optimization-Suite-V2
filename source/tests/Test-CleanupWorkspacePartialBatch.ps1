[CmdletBinding()]
param()
$ErrorActionPreference='Stop'
Set-StrictMode -Version 2
$project=Split-Path $PSScriptRoot -Parent
. (Join-Path $project 'src\PremiumCacheCleanup.ps1')
. (Join-Path $project 'src\PremiumCleanupWorkspace.ps1')
$script:checks=0
function Assert([bool]$Condition,[string]$Message) { if (-not $Condition) { throw ('ASSERT: '+$Message) }; $script:checks++ }
$fixture=Join-Path ([IO.Path]::GetTempPath()) ('cleanup-partial-test-'+[guid]::NewGuid().ToString('N'))
$cache=Join-Path $fixture 'Cache'; $logs=Join-Path $fixture 'Reports'
$null=New-Item -ItemType Directory -Path $cache -Force
function Put([string]$Name,[string]$Content) {
    $path=Join-Path $cache $Name
    [IO.File]::WriteAllText($path,$Content)
    [IO.File]::SetCreationTimeUtc($path,[datetime]::UtcNow.AddHours(-48))
    [IO.File]::SetLastWriteTimeUtc($path,[datetime]::UtcNow.AddHours(-48))
    return $path
}
function Get-TaC9CleanupWorkspaceServicingActivity { return [pscustomobject]@{ Confirmed=$true; Busy=$false; State='ready'; Reason='' } }
function Get-TaC9CleanupWorkspaceCatalog {
    return @([pscustomobject]@{ Id='fixture-cache'; Label='Fixture cache'; Group='recommended'; Description='Fixture files only'; Default=$true; Targets=@((New-TaC9CleanupWorkspaceTarget $fixture 'Cache')); Age=24; Processes=@(); Mode='Files'; Confirm=''; Unavailable='' })
}
$script:realEntries=${function:Get-TaC9CleanupWorkspaceEntries}
$script:forcedLimit=2
function Get-TaC9CleanupWorkspaceEntries {
    param($Category,[string]$LogRoot,[int]$Limit=20000,[datetime]$Deadline=[datetime]::MaxValue,[long]$MaxCharacters=12000000)
    # Exercise real enumeration, path checks and identity capture with a small
    # fixture-only bound. No fake entry paths or synthetic file identities.
    return (& $script:realEntries $Category $LogRoot $script:forcedLimit $Deadline $MaxCharacters)
}
try {
    $initial=@((Put 'one.cache' '111'),(Put 'two.cache' '2222'),(Put 'three.cache' '33333'))
    $scan=Get-TaC9CleanupWorkspaceScan -LogRoot $logs
    $category=$scan.categories[0]
    Assert ($category.limited -and $category.available -and $category.availabilityState -eq 'limited') 'a verified partial batch stays selectable'
    Assert ($category.selectedByDefault -and $category.estimateKnown) 'default selection and exact captured-byte estimate remain available'
    Assert ($category.fileCount -eq 2) 'scan respects its existing bounded file cap'
    Assert ($category.reason -match 'only these 2 scanned files' -and $category.reason -match 'Scan again afterward') 'partial scope and rescan instruction are explicit'
    Assert (($category.notes -join ' ') -match 'only these 2 scanned files') 'scanner notes describe safe partial batch'
    $saved=Read-TaC9CleanupWorkspaceManifest $logs $scan.scanId
    $captured=@($saved.categories[0].files)
    Assert ($saved.categories[0].limited -and $captured.Count -eq 2) 'manifest records captured subset and partial status'
    $expectedBytes=[long]0
    foreach ($entry in $captured) { $expectedBytes+=[long]$entry.Length }
    Assert ($category.bytes -eq $expectedBytes) 'preview bytes describe only verified captured files'
    $remaining=@($initial | Where-Object { $_ -notin @($captured.Path) })
    Assert ($remaining.Count -eq 1) 'fixture has one uncaptured original file'
    $newFile=Put 'arrived-after-scan.cache' 'created after scan'
    $result=Invoke-TaC9CleanupWorkspace -ScanId $scan.scanId -SelectedIds @('fixture-cache') -LogRoot $logs
    Assert ($result.Success -and $result.Warning) 'partial batch completes with an explicit note'
    Assert ($result.DeletedFiles -eq 2 -and $result.DeletedBytes -eq $expectedBytes) 'full apply deletes exactly the captured batch'
    foreach ($entry in $captured) { Assert (-not (Test-Path -LiteralPath $entry.Path)) 'captured eligible file is deleted' }
    Assert (Test-Path -LiteralPath $remaining[0]) 'uncaptured original file is preserved'
    Assert (Test-Path -LiteralPath $newFile) 'new file created after scanning is preserved'
    Assert ($result.Results[0].Message -match 'partial scan' -and $result.Results[0].Message -match 'Scan again') 'completion reminds user remaining files require a new scan'
    # A limit reached before any verified file is captured cannot authorize
    # deletion, even though the category contains files on disk.
    $script:forcedLimit=0
    $empty=Get-TaC9CleanupWorkspaceScan -LogRoot $logs
    Assert ($empty.categories[0].limited -and -not $empty.categories[0].available -and $empty.categories[0].availabilityState -eq 'limited') 'zero-file limited scan remains unavailable'
    Assert (-not $empty.categories[0].estimateKnown -and $empty.categories[0].fileCount -eq 0) 'zero-file limited scan does not claim a full estimate'
    $refused=$false
    try { Invoke-TaC9CleanupWorkspace -ScanId $empty.scanId -SelectedIds @('fixture-cache') -LogRoot $logs | Out-Null } catch { $refused=$true }
    Assert $refused 'empty partial scan cannot be executed'
    Assert ((Test-Path -LiteralPath $remaining[0]) -and (Test-Path -LiteralPath $newFile)) 'refused scan preserves remaining files'
    # Use the same file path as the thumbnail cache workflow. Only files under
    # the synthetic category are reachable, and no ACL changes are needed.
    $script:forcedLimit=32
    $openFile=Put 'thumbcache_32.db' 'locked'
    $changedFile=Put 'thumbcache_64.db' 'before'
    $scan=Get-TaC9CleanupWorkspaceScan -LogRoot $logs
    [IO.File]::AppendAllText($changedFile,'after')
    $handle=[IO.File]::Open($openFile,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read)
    try { $result=Invoke-TaC9CleanupWorkspace -ScanId $scan.scanId -SelectedIds @('fixture-cache') -LogRoot $logs }
    finally { $handle.Dispose() }
    Assert ($result.Success -and $result.Warning -and $result.FailedFiles -eq 0 -and $result.DeletedFiles -eq 2) 'a real lock and mutation do not mask valid work or cause a failure'
    Assert ($result.LockedFiles -eq 1 -and $result.ChangedItems -eq 1 -and $result.SkippedFiles -eq 2) 'one locked file and one changed file are distinct skips'
    Assert ($result.Results[0].Message -match '1 locked' -and $result.Results[0].Message -match '1 changed') 'the file summary distinguishes sharing from a changed item'
    Assert ((Test-Path -LiteralPath $openFile) -and (Test-Path -LiteralPath $changedFile)) 'both retained files are intact'
    $savedReport=Get-Content -Raw -LiteralPath $result.ReportPath | ConvertFrom-Json
    Assert ($savedReport.LockedFiles -eq 1 -and $savedReport.Results[0].LockedFiles -eq 1) 'the persisted report retains lock counts'

    # Synthetic failures never call Windows file removal or change permissions.
    $row=New-TaC9CleanupResult
    $row.Message='Fixture.'
    foreach ($code in @(32,33,1224,5,19,65,1314,145,2,3)) {
        $inner=[ComponentModel.Win32Exception]::new($code)
        Add-TaC9CleanupFileIssue $row ([Exception]::new('nested',$inner)) 'File' $true
    }
    Add-TaC9CleanupFileIssue $row ([Exception]::new('protected by validation')) 'File' $false
    Complete-TaC9CleanupFileReport $row
    Assert ($row.Status -eq 'WARN' -and $row.FailedFiles -eq 0 -and $row.SkippedFiles -eq 11) 'lock, access, missing, changed and guard cases are warnings'
    Assert ($row.LockedFiles -eq 3 -and $row.AccessDeniedItems -eq 4 -and $row.NonemptyDirectories -eq 1 -and $row.ChangedItems -eq 2 -and $row.ProtectedItems -eq 1) 'retention counts distinguish causes without matching localized text'
    Add-TaC9CleanupFileIssue $row ([ComponentModel.Win32Exception]::new(1117)) 'File' $true
    Complete-TaC9CleanupFileReport $row
    Assert ($row.Status -eq 'FAIL' -and $row.SkippedFiles -eq 11 -and $row.FailedFiles -eq 1) 'unexpected file I/O errors are failures only'
    Assert ($row.Details.Count -eq 10 -and ($row.Details -join ' ') -match 'Windows error 1117') 'first hard error survives a full retention list'

    $temp=[TaC9CleanupV1.TempResult]::new()
    $temp.DeletedFiles=7; $temp.DeletedBytes=90; $temp.ProtectedItems=12
    for ($i=0; $i -lt 12; $i++) { $temp.Note('fixture','protected') }
    $record=[TaC9CleanupV1.FileAccess].GetMethod('TempFailure',[Reflection.BindingFlags]'Static,NonPublic')
    foreach ($code in @(32,5,1117)) { $record.Invoke($null,[object[]]@($temp,'fixture',[ComponentModel.Win32Exception]::new($code))) }
    $tempRow=ConvertTo-TaC9CleanupTempReport $temp
    Assert ($tempRow.Status -eq 'FAIL' -and $tempRow.FailedFiles -eq 1 -and $tempRow.SkippedFiles -eq 14) 'temp failures are independent of locked, protected and denied files'
    Assert ($tempRow.DeletedFiles -eq 7 -and $tempRow.DeletedBytes -eq 90 -and $tempRow.Details.Count -eq 10 -and ($tempRow.Details -join ' ') -match 'Cleanup failed') 'temp report retains partial counts and a bounded failure reason'
    $scan=Get-TaC9CleanupWorkspaceScan -LogRoot $logs
    $result=& {
        function Invoke-TaC9CleanupWorkspaceFiles { return $tempRow }
        Invoke-TaC9CleanupWorkspace -ScanId $scan.scanId -SelectedIds @('fixture-cache') -LogRoot $logs
    }
    Assert (!$result.Success -and $result.ExitCode -ne 0 -and $result.FailedFiles -eq 1 -and $result.SkippedFiles -eq 14) 'counts and hard failure reach the workspace result'
    Assert ($result.Message -match 'Fixture cache' -and $result.DeletedFiles -eq 7 -and $result.DeletedBytes -eq 90) 'workspace names the affected category and preserves completed work'
    [pscustomobject]@{ Passed=$true; Checks=$script:checks; PowerShell=$PSVersionTable.PSVersion.ToString(); HostCleanupExecuted=$false } | ConvertTo-Json
} finally {
    $resolved=[IO.Path]::GetFullPath($fixture)
    $prefix=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')+'\cleanup-partial-test-'
    if ($resolved.StartsWith($prefix,[StringComparison]::OrdinalIgnoreCase) -and [IO.Path]::GetFileName($resolved) -match '^cleanup-partial-test-[a-f0-9]{32}$') { Remove-Item -LiteralPath $resolved -Recurse -Force -ErrorAction SilentlyContinue }
}
