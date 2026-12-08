[CmdletBinding()]
param()
$ErrorActionPreference='Stop'
Set-StrictMode -Version 2
$project=Split-Path $PSScriptRoot -Parent
. (Join-Path $project 'src\PremiumCacheCleanup.ps1')
. (Join-Path $project 'src\PremiumCleanupWorkspace.ps1')
$fixture=Join-Path ([IO.Path]::GetTempPath()) ('cleanup-large-temp-'+[guid]::NewGuid().ToString('N'))
$logs=Join-Path $fixture 'Reports'; $script:tempBase=Join-Path $fixture 'Large'
$script:checks=0; $folderCount=13050
function Assert([bool]$Value,[string]$Message) { if (-not $Value) { throw ('ASSERT: '+$Message) }; $script:checks++ }
function Get-TaC9CleanupWorkspaceCatalog {
    @([pscustomobject]@{ Id='user-temp';Label='Temporary files';Group='recommended';Description='Isolated fixture';Default=$true;Targets=@((New-TaC9CleanupWorkspaceTarget $script:tempBase 'Temp'));Age=0;Processes=@();Mode='Files';Confirm='';Unavailable='' })
}
function Get-TaC9CleanupWorkspaceServicingActivity { [pscustomobject]@{ Confirmed=$true;Busy=$false;State='ready';Reason='' } }
try {
    $cache=Join-Path $script:tempBase 'Temp'
    $null=[IO.Directory]::CreateDirectory($cache)
    for ($i=0;$i -lt $folderCount;$i++) { $null=[IO.Directory]::CreateDirectory((Join-Path $cache ('d{0:00000}' -f $i))) }
    # The scanner queues children in enumeration order and visits them in
    # reverse order. Place files in the first two enumerated directories, so
    # they are only reached after traversing more than 13,000 folders.
    $iterator=([IO.DirectoryInfo]::new($cache)).EnumerateDirectories().GetEnumerator()
    try {
        Assert $iterator.MoveNext() 'fixture contains first directory'
        $first=$iterator.Current.FullName
        Assert $iterator.MoveNext() 'fixture contains second directory'
        $second=$iterator.Current.FullName
    } finally { if ($iterator -is [IDisposable]) { $iterator.Dispose() } }
    $firstFile=Join-Path $first 'beyond-old-cutoff.tmp'; [IO.File]::WriteAllText($firstFile,'first')
    $secondFile=Join-Path $second 'also-beyond-old-cutoff.tmp'; [IO.File]::WriteAllText($secondFile,'second')
    $timer=[Diagnostics.Stopwatch]::StartNew()
    $scan=Get-TaC9CleanupWorkspaceScan -LogRoot $logs
    $timer.Stop(); $scanSeconds=$timer.Elapsed.TotalSeconds
    $row=$scan.categories[0]
    Assert (-not $row.limited -and $row.available -and $row.availabilityState -eq 'ready') '13,050-folder scan completes within the production 90-second deadline'
    Assert ($row.fileCount -eq 2 -and $row.directoryCount -eq $folderCount) 'scan reaches eligible files beyond the former 10,000-directory cutoff'
    Assert ($scanSeconds -lt 90) 'large fixture completes within the unchanged production deadline'
    $saved=Read-TaC9CleanupWorkspaceManifest $logs $scan.scanId
    Assert (@($saved.categories[0].files | Where-Object Path -eq $firstFile).Count -eq 1) 'last traversed eligible file has a real captured identity'
    Assert (@($saved.categories[0].files | Where-Object Path -eq $secondFile).Count -eq 1) 'second late file is captured'
    $newFile=Join-Path $first 'arrived-after-scan.tmp'; [IO.File]::WriteAllText($newFile,'late')
    $timer.Restart()
    $result=Invoke-TaC9CleanupWorkspace -ScanId $scan.scanId -SelectedIds @('user-temp') -LogRoot $logs
    $timer.Stop(); $applySeconds=$timer.Elapsed.TotalSeconds
    Assert $result.Success 'large fixture cleanup finishes'
    Assert ($result.DeletedFiles -eq 3 -and $result.DeletedBytes -eq 15) 'all current eligible files are deleted and measured once'
    Assert (-not (Test-Path -LiteralPath $firstFile) -and -not (Test-Path -LiteralPath $secondFile)) 'files beyond the old cutoff are actually deleted'
    Assert ($result.DeletedDirectories -eq $folderCount) 'all newly emptied folders are removed'
    Assert ((Test-Path -LiteralPath $cache) -and -not (Test-Path -LiteralPath $newFile)) 'the selected Temp root survives while the new file is removed'
    $replayRejected=$false
    try { Invoke-TaC9CleanupWorkspace -ScanId $scan.scanId -SelectedIds @('user-temp') -LogRoot $logs | Out-Null } catch { $replayRejected=$true }
    Assert $replayRejected 'large scan manifest remains single use'

    $script:tempBase=Join-Path $fixture 'Bounds'
    $cache=Join-Path $script:tempBase 'Temp'; $null=[IO.Directory]::CreateDirectory($cache)
    foreach ($name in @('a.tmp','b.tmp')) { [IO.File]::WriteAllText((Join-Path $cache $name),'file') }
    $category=@(Get-TaC9CleanupWorkspaceCatalog)[0]
    $exact=Get-TaC9CleanupWorkspaceEntries $category $logs 2 ([datetime]::UtcNow.AddSeconds(90)) 12000000
    Assert ($exact.Files.Count -eq 2 -and -not $exact.Limited) 'exactly filling the file budget is complete when no work remains'
    $exactCharacters=Get-TaC9CleanupWorkspaceEntries $category $logs 20000 ([datetime]::UtcNow.AddSeconds(90)) $exact.Characters
    Assert ($exactCharacters.Files.Count -eq 2 -and -not $exactCharacters.Limited) 'exactly filling the character budget is complete when no work remains'
    $short=Get-TaC9CleanupWorkspaceEntries $category $logs 20000 ([datetime]::UtcNow.AddSeconds(90)) ($exact.Characters-1)
    Assert ($short.Limited -and $short.Files.Count -eq 1 -and $short.Characters -le ($exact.Characters-1)) 'character budget is respected before storing the next entry'
    [IO.File]::WriteAllText((Join-Path $cache 'c.tmp'),'extra')
    $capped=Get-TaC9CleanupWorkspaceEntries $category $logs 2 ([datetime]::UtcNow.AddSeconds(90)) 12000000
    Assert ($capped.Limited -and $capped.Files.Count -eq 2) 'additional eligible file marks the bounded scan partial'
    $expired=Get-TaC9CleanupWorkspaceEntries $category $logs 20000 ([datetime]::UtcNow.AddSeconds(-1)) 12000000
    Assert ($expired.Limited -and $expired.Files.Count -eq 0 -and $expired.Directories.Count -eq 0) 'expired deadline prevents traversal and capture'

    $script:tempBase=Join-Path $fixture 'RecentFolders'
    $cache=Join-Path $script:tempBase 'Temp'
    for ($i=0;$i -lt 100;$i++) { $null=[IO.Directory]::CreateDirectory((Join-Path $cache ('new{0:000}' -f $i))) }
    $category=@(Get-TaC9CleanupWorkspaceCatalog)[0]; $category.Age=24
    $recent=Get-TaC9CleanupWorkspaceEntries $category $logs 20000 ([datetime]::UtcNow.AddSeconds(90)) 1200
    Assert ($recent.Limited -and $recent.Files.Count -eq 0 -and $recent.Directories.Count -eq 0) 'uncaptured recent directories cannot grow an unbounded traversal queue'
    Assert ($recent.Characters -gt 0 -and $recent.Characters -le 1200) 'queued recent directories consume the existing memory budget'
    Assert (@([IO.Directory]::EnumerateDirectories($cache)).Count -eq 100) 'bounded read-only scan preserves every recent directory'
    [pscustomobject]@{ Passed=$true;Checks=$script:checks;PowerShell=$PSVersionTable.PSVersion.ToString();LargeFixtureDirectories=$folderCount;ScanSeconds=[math]::Round($scanSeconds,3);ApplySeconds=[math]::Round($applySeconds,3);HostCleanupExecuted=$false } | ConvertTo-Json
} finally {
    $full=[IO.Path]::GetFullPath($fixture)
    $prefix=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')+'\cleanup-large-temp-'
    if ($full.StartsWith($prefix,[StringComparison]::OrdinalIgnoreCase) -and [IO.Path]::GetFileName($full) -match '^cleanup-large-temp-[a-f0-9]{32}$') { Remove-Item -LiteralPath $full -Recurse -Force -ErrorAction SilentlyContinue }
}
