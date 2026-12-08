[CmdletBinding()]
param()
$ErrorActionPreference='Stop'
Set-StrictMode -Version 2
$project=Split-Path $PSScriptRoot -Parent
. (Join-Path $project 'src\PremiumCacheCleanup.ps1')
. (Join-Path $project 'src\PremiumCleanupWorkspace.ps1')
$fixture=Join-Path ([IO.Path]::GetTempPath()) ('cleanup-temp-folders-'+[guid]::NewGuid().ToString('N'))
$script:tempBase=Join-Path $fixture 'First'
$script:categoryId='user-temp'
$script:activeImage=$null
$logs=Join-Path $fixture 'Reports'
$script:checks=0; $script:scanChars=[long]12000000
function Assert([bool]$Value,[string]$Message) { if (-not $Value) { throw ('ASSERT: '+$Message) }; $script:checks++ }
function Put([string]$Relative,[string]$Text='data') {
    $path=Join-Path $script:tempBase ('Temp\'+$Relative)
    $null=[IO.Directory]::CreateDirectory((Split-Path $path -Parent))
    [IO.File]::WriteAllText($path,$Text)
    return $path
}
function Folder([string]$Relative) {
    $path=Join-Path $script:tempBase ('Temp\'+$Relative)
    $null=[IO.Directory]::CreateDirectory($path)
    return $path
}
function Move-FixtureDirectory([string]$Source,[string]$Destination) {
    foreach ($path in @($Source,$Destination)) {
        if (-not [IO.Path]::GetFullPath($path).StartsWith($fixture+'\',[StringComparison]::OrdinalIgnoreCase)) { throw 'Fixture move escaped its root' }
    }
    [IO.Directory]::Move($Source,$Destination)
}
function Get-TaC9CleanupWorkspaceCatalog {
    if (-not $script:tempBase.StartsWith($fixture+'\',[StringComparison]::OrdinalIgnoreCase)) { throw 'Unexpected fixture root' }
    @([pscustomobject]@{Id=$script:categoryId;Label='Temporary files';Group='recommended';Description='Fixture';Default=$true;Targets=@((New-TaC9CleanupWorkspaceTarget $script:tempBase 'Temp'));Age=0;Processes=@();Mode='Files';Confirm='';Unavailable=''})
}
function Get-TaC9CleanupWorkspaceServicingActivity { [pscustomobject]@{Confirmed=$true;Busy=$false;State='ready';Reason=''} }
function Get-Process { if ($script:activeImage) { [pscustomobject]@{Path=$script:activeImage} } }
$script:realEntries=${function:Get-TaC9CleanupWorkspaceEntries}
function Get-TaC9CleanupWorkspaceEntries {
    param($Category,[string]$LogRoot,[int]$Limit=20000,[datetime]$Deadline=[datetime]::MaxValue,[long]$MaxCharacters=12000000)
    & $script:realEntries $Category $LogRoot $Limit $Deadline $script:scanChars
}
$held=$null; $sharedHandle=$null; $link=$null
try {
    $empty=Folder 'empty-now'; $nested=Folder 'nested\leaf'
    $recent=Put 'nested\leaf\recent.tmp' 'recent'
    $changed=Put 'changed\before.tmp' 'before'
    $newContents=Folder 'new-contents'
    $replacement=Folder 'replaced-directory'
    $protected=Put 'TaC9\rollback\keep.tmp' 'keep recovery'
    $locked=Put 'locked\in-use.tmp' 'locked'
    $held=[IO.File]::Open($locked,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::None)
    $ordinary=Put 'installer-backup\readonly.tmp' 'read only'
    $script:activeImage=Put 'installing\current.exe' 'mock running installer image'
    $companion=Put 'installing\input.dat' 'needed by running process'
    [IO.File]::SetAttributes($ordinary,[IO.FileAttributes]::ReadOnly -bor [IO.FileAttributes]::Hidden)
    $shared=Put 'shared.tmp' 'delete shared'
    $sharedHandle=[IO.File]::Open($shared,[IO.FileMode]::Open,[IO.FileAccess]::ReadWrite,([IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete))
    $outside=Join-Path $fixture 'Outside'
    $null=[IO.Directory]::CreateDirectory($outside)
    $outsideFile=Join-Path $outside 'sentinel.tmp'; [IO.File]::WriteAllText($outsideFile,'outside')
    $link=Join-Path $script:tempBase 'Temp\linked'; $null=New-Item -ItemType Junction -Path $link -Target $outside
    $scan=Get-TaC9CleanupWorkspaceScan -LogRoot $logs
    Assert ($scan.categories[0].available -and $scan.categories[0].directoryCount -ge 6) 'newly created temp folders are actionable without a 24-hour rule'
    Assert (Test-Path -LiteralPath $empty) 'scan leaves empty folders untouched'
    $saved=Read-TaC9CleanupWorkspaceManifest $logs $scan.scanId
    Assert (@($saved.categories[0].files | Where-Object Path -eq $recent).Count -eq 1) 'recent temp files are captured'
    Assert (@($saved.categories[0].directories | Where-Object Path -like '*TaC9\rollback*').Count -eq 0) 'TaC9 recovery folders are not captured'
    [IO.File]::WriteAllText($changed,'changed since scan')
    $newFile=Put 'new-contents\arrived.tmp' 'new after scan'
    $newFolder=Folder 'arrived-after-scan'
    # Keep the original object alive at another name to prevent file-ID reuse.
    Move-FixtureDirectory $replacement ($replacement+'-original')
    $null=[IO.Directory]::CreateDirectory($replacement)
    $removable=@($recent,$changed,$newFile,$ordinary,$shared)
    $expectedBytes=[long](($removable | ForEach-Object { [IO.FileInfo]::new($_).Length } | Measure-Object -Sum).Sum)
    $result=Invoke-TaC9CleanupWorkspace -ScanId $scan.scanId -SelectedIds @('user-temp') -LogRoot $logs
    $sharedHandle.Dispose(); $sharedHandle=$null
    Assert $result.Success 'temp cleanup completes with retained-item notes'
    Assert (-not (Test-Path -LiteralPath $empty)) 'newly created empty temp folder is removed'
    Assert (-not (Test-Path -LiteralPath $recent)) 'recent captured temp file is removed'
    Assert (-not (Test-Path -LiteralPath (Split-Path $nested -Parent))) 'captured nested folders are removed bottom-up after their file'
    foreach ($path in @($protected,$locked,$outsideFile,$script:activeImage,$companion,(Join-Path $script:tempBase 'Temp'))) {
        Assert (Test-Path -LiteralPath $path) ('protected, locked, linked target and Temp root remain: '+$path)
    }
    foreach ($path in $removable+@($newFolder,$replacement,($replacement+'-original'))) {
        Assert (-not (Test-Path -LiteralPath $path)) ('current removable file or folder deleted: '+$path)
    }
    Assert ([IO.File]::ReadAllText($outsideFile) -ceq 'outside') 'a directory junction cannot redirect cleanup'
    Assert ($result.DeletedDirectories -ge 9 -and $result.Results[0].DeletedDirectories -eq $result.DeletedDirectories) 'folder deletion is reported separately'
    Assert ($result.DeletedFiles -eq $removable.Count -and $result.DeletedBytes -eq $expectedBytes) 'counts and bytes reflect exactly the files removed during cleanup'
    Assert ($result.SkippedFiles -gt 0 -and $result.Warning) 'locked and protected files are reported as retained'
    $row=$result.Results[0]
    Assert ($row.LockedFiles -eq 1 -and $row.ProtectedItems -ge 1 -and $row.LinkedItems -eq 1 -and $row.FailedFiles -eq 0) 'the report separates the real sharing violation, protected subtree and junction'
    Assert (($row.Details -join ' ') -match 'in-use\.tmp') 'the report identifies the retained file by path'
    $held.Dispose(); $held=$null
    $script:activeImage=$null
    $again=Get-TaC9CleanupWorkspaceScan -LogRoot $logs
    $retry=Invoke-TaC9CleanupWorkspace -ScanId $again.scanId -SelectedIds @('user-temp') -LogRoot $logs
    Assert ($retry.DeletedFiles -eq 3 -and -not (Test-Path -LiteralPath $locked) -and -not (Test-Path -LiteralPath $companion)) 'an unlocked file and completed installer work are removable on the next run'
    if ([IO.Directory]::Exists($link)) { [IO.Directory]::Delete($link) }; $link=$null

    # Force a small character budget on actual empty folders. This reproduces
    # the partial scan without creating ten thousand fixture directories.
    $script:tempBase=Join-Path $fixture 'Second'
    $script:categoryId='windows-temp'
    $all=@(1..12 | ForEach-Object { Folder ('empty-'+$_) })
    $script:scanChars=900
    $scan=Get-TaC9CleanupWorkspaceScan -LogRoot $logs
    $row=$scan.categories[0]
    Assert ($row.limited -and $row.available -and $row.selectedByDefault) 'folder-only partial batch remains selectable'
    Assert ($row.fileCount -eq 0 -and $row.directoryCount -gt 0 -and $row.directoryCount -lt 12 -and $row.bytes -eq 0) 'partial preview distinguishes zero-byte folders from files'
    $saved=Read-TaC9CleanupWorkspaceManifest $logs $scan.scanId
    $result=Invoke-TaC9CleanupWorkspace -ScanId $scan.scanId -SelectedIds @('windows-temp') -LogRoot $logs
    Assert ($result.Success -and $result.DeletedDirectories -eq $all.Count -and $result.DeletedFiles -eq 0 -and $result.DeletedBytes -eq 0) 'one run removes every eligible empty folder despite a limited preview'
    foreach ($path in $all) { Assert (-not (Test-Path -LiteralPath $path)) 'each folder was removed, including those outside the preview budget' }
    $next=Get-TaC9CleanupWorkspaceScan -LogRoot $logs
    Assert (-not $next.categories[0].available -and $next.categories[0].directoryCount -eq 0) 'rescan confirms the temp root is empty'
    $late=Put 'uncaptured.tmp' 'unseen'
    $script:scanChars=1
    $zero=Get-TaC9CleanupWorkspaceScan -LogRoot $logs
    Assert ($zero.categories[0].limited -and $zero.categories[0].available -and $zero.categories[0].fileCount -eq 0) 'a bounded preview with zero captured files can still clean the verified Temp location'
    $zeroRun=Invoke-TaC9CleanupWorkspace -ScanId $zero.scanId -SelectedIds @('windows-temp') -LogRoot $logs
    Assert ($zeroRun.Success -and $zeroRun.DeletedFiles -eq 1 -and -not (Test-Path -LiteralPath $late)) 'zero-capture preview does not require a second scan'

    $script:scanChars=12000000
    $script:tempBase=Join-Path $fixture 'ReplacedRoot'
    $original=Put 'before.tmp'
    $before=Get-TaC9CleanupWorkspaceScan -LogRoot $logs
    $root=Split-Path $original -Parent
    Move-FixtureDirectory $root ($root+'-previous')
    $foreign=Put 'different.tmp' 'replacement'
    $refused=$false
    try { $run=Invoke-TaC9CleanupWorkspace -ScanId $before.scanId -SelectedIds @('windows-temp') -LogRoot $logs; $refused=(-not $run.Success -or $run.Warning) } catch { $refused=$true }
    Assert ($refused -and [IO.File]::ReadAllText($foreign) -ceq 'replacement') 'a scan cannot authorize deletion in a replaced root'

    $script:tempBase=Join-Path $fixture 'LegacyPreview'
    $capturedFile=Put 'captured.tmp'
    $legacyScan=Get-TaC9CleanupWorkspaceScan -LogRoot $logs
    $legacy=Read-TaC9CleanupWorkspaceManifest $logs $legacyScan.scanId -Consume
    $legacy.categories[0].PSObject.Properties.Remove('tempScope')
    $legacy.scanId=[guid]::NewGuid().ToString('N')
    Write-TaC9CleanupWorkspaceManifest (Join-Path (Get-TaC9CleanupWorkspaceStore $logs) ($legacy.scanId+'.scan')) $legacy
    $afterLegacy=Put 'after-legacy.tmp'
    try { $null=Invoke-TaC9CleanupWorkspace -ScanId $legacy.scanId -SelectedIds @('windows-temp') -LogRoot $logs } catch { }
    Assert (Test-Path -LiteralPath $afterLegacy) 'a legacy preview without current-contents scope cannot remove newly arrived files'

    $script:tempBase=Join-Path $fixture 'LongNames'
    $shortFile=Put 'ordinary.tmp'
    $longScan=Get-TaC9CleanupWorkspaceScan -LogRoot $logs
    $longDir=(Split-Path $shortFile -Parent)+'\'+('a'*100)+'\'+('b'*100)
    Assert ($longDir.Length -gt 260 -and $longDir.StartsWith($fixture+'\',[StringComparison]::OrdinalIgnoreCase)) 'fixture exceeds MAX_PATH within the approved test location'
    $extended='\\?\'+$longDir
    $null=[IO.Directory]::CreateDirectory($extended)
    [IO.File]::WriteAllText($extended+'\late.tmp','long')
    $longRun=Invoke-TaC9CleanupWorkspace -ScanId $longScan.scanId -SelectedIds @('windows-temp') -LogRoot $logs
    Assert ($longRun.Success -and $longRun.DeletedFiles -eq 2 -and -not [IO.Directory]::Exists($extended)) 'long paths created after preview are cleaned in the same run'

    $script:tempBase=Join-Path $fixture 'Directory With A Short Alias'
    $shortProbe=Put 'alias.tmp'
    $fso=New-Object -ComObject Scripting.FileSystemObject
    $alias=$fso.GetFolder($script:tempBase).ShortName
    $testedAlias=($alias -match '^[^.\\/]+~[0-9]+$')
    if ($testedAlias) {
        $script:tempBase=Join-Path $fixture $alias
        $aliasScan=Get-TaC9CleanupWorkspaceScan -LogRoot $logs
        Assert ($aliasScan.categories[0].available -and $aliasScan.categories[0].fileCount -eq 1) '8.3 Temp path expands to the same verified directory'
        $aliasRun=Invoke-TaC9CleanupWorkspace -ScanId $aliasScan.scanId -SelectedIds @('windows-temp') -LogRoot $logs
        Assert ($aliasRun.Success -and $aliasRun.DeletedFiles -eq 1 -and -not (Test-Path -LiteralPath $shortProbe)) 'cleanup handles a verified short path without manual deletion'
    }
    [pscustomobject]@{Passed=$true;Checks=$script:checks;ShortAliasTested=$testedAlias;PowerShell=$PSVersionTable.PSVersion.ToString();HostCleanupExecuted=$false} | ConvertTo-Json
} finally {
    if ($held) { $held.Dispose() }
    if ($sharedHandle) { $sharedHandle.Dispose() }
    if ($link -and [IO.Directory]::Exists($link)) { [IO.Directory]::Delete($link) }
    $full=[IO.Path]::GetFullPath($fixture)
    $prefix=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')+'\cleanup-temp-folders-'
    if ($full.StartsWith($prefix,[StringComparison]::OrdinalIgnoreCase) -and [IO.Path]::GetFileName($full) -match '^cleanup-temp-folders-[a-f0-9]{32}$') { Remove-Item -LiteralPath $full -Recurse -Force -ErrorAction SilentlyContinue }
}
