[CmdletBinding()]
param()
$ErrorActionPreference='Stop'
Set-StrictMode -Version 2
$project=Split-Path $PSScriptRoot -Parent
. (Join-Path $project 'src\PremiumCacheCleanup.ps1')
. (Join-Path $project 'src\PremiumCleanupWorkspace.ps1')
$fixture=Join-Path ([IO.Path]::GetTempPath()) ('cleanup-category-matrix-'+[guid]::NewGuid().ToString('N'))
$known=[pscustomobject]@{ Windows=(Join-Path $fixture 'Windows'); System=(Join-Path $fixture 'Windows\System32'); LocalAppData=(Join-Path $fixture 'Local'); RoamingAppData=(Join-Path $fixture 'Roaming'); ProgramData=(Join-Path $fixture 'ProgramData') }
$logs=Join-Path $fixture 'Reports'
$script:checks=0; $script:codTargets=@{}; $expected=@{}; $preserved=[Collections.Generic.List[string]]::new()
function Assert([bool]$Condition,[string]$Message) { if (-not $Condition) { throw ('ASSERT: '+$Message) }; $script:checks++ }
function Put([string]$Relative,[int]$Hours=48) {
    $path=Join-Path $fixture $Relative
    $null=[IO.Directory]::CreateDirectory((Split-Path $path -Parent))
    [IO.File]::WriteAllText($path,('fixture data: '+$Relative))
    [IO.File]::SetCreationTimeUtc($path,[datetime]::UtcNow.AddHours(-$Hours))
    [IO.File]::SetLastWriteTimeUtc($path,[datetime]::UtcNow.AddHours(-$Hours))
    return $path
}
function Expected([string]$Id,[string]$Relative,[int]$Hours=48) {
    $path=Put $Relative $Hours
    if (-not $expected.ContainsKey($Id)) { $expected[$Id]=[Collections.Generic.List[object]]::new() }
    $expected[$Id].Add([pscustomobject]@{ Path=$path; Length=([IO.FileInfo]::new($path)).Length })
}
function Preserve([string]$Relative,[int]$Hours=48) { $preserved.Add((Put $Relative $Hours)) }
function Get-TaC9CleanupKnownFolders { return $known }
function Get-TaC9CleanupWorkspaceCodTargets { return $script:codTargets }
function Get-TaC9CleanupWorkspaceRecycleTargets { return @() }
function Get-TaC9CleanupWorkspaceRecycleBinState { return [pscustomobject]@{HResult=0;ItemCount=[long]0;Bytes=[long]0} }
function Invoke-TaC9CleanupWorkspaceEmptyRecycleBin { throw 'Host Empty Recycle Bin is excluded from the category fixture.' }
function Get-TaC9CleanupWorkspaceServicingActivity { [pscustomobject]@{ Confirmed=$true; Busy=$false; State='ready'; Reason='' } }
function Get-DeliveryOptimizationStatus { param([string]$ErrorAction) return @() }
function Delete-DeliveryOptimizationCache { throw 'Native DO must not run in the file-category matrix.' }
function Start-Process { throw 'No process may run in the file-category matrix.' }
try {
    foreach ($property in $known.PSObject.Properties) { $null=[IO.Directory]::CreateDirectory($property.Value) }
    Expected 'user-temp' 'Local\Temp\current.tmp' 0
    Expected 'windows-temp' 'Windows\Temp\current.tmp' 0
    Expected 'user-temp' 'Local\Temp\rollback\old.tmp' 800
    Preserve 'Windows\Temp\TaC9_Request_0123456789abcdef0123456789abcdef.json' 800
    foreach ($browser in @(@('brave-cache','BraveSoftware\Brave-Browser\User Data'),@('chrome-cache','Google\Chrome\User Data'),@('edge-cache','Microsoft\Edge\User Data'))) {
        foreach ($profile in @('Default','Profile 2','Guest Profile')) {
            foreach ($leaf in @('Cache','Code Cache','GPUCache')) {
                Expected $browser[0] ('Local\'+$browser[1]+'\'+$profile+'\'+$leaf+'\old.bin') 48
                Expected $browser[0] ('Local\'+$browser[1]+'\'+$profile+'\'+$leaf+'\recent.bin') 0
            }
            foreach ($file in @('Cookies','History','Login Data','Preferences','Downloads\keep.zip','Local Storage\keep.bin')) {
                Preserve ('Local\'+$browser[1]+'\'+$profile+'\'+$file) 800
            }
        }
        Preserve ('Local\'+$browser[1]+'\Other application\Cache\keep.bin') 800
    }
    foreach ($profile in @('one.default-release','two.default')) {
        Expected 'firefox-cache' ('Local\Mozilla\Firefox\Profiles\'+$profile+'\cache2\entries\old.bin') 48
        Expected 'firefox-cache' ('Local\Mozilla\Firefox\Profiles\'+$profile+'\cache2\entries\recent.bin') 0
        foreach ($file in @('cookies.sqlite','places.sqlite','logins.json','prefs.js','storage\keep.bin')) { Preserve ('Local\Mozilla\Firefox\Profiles\'+$profile+'\'+$file) 800 }
        Preserve ('Roaming\Mozilla\Firefox\Profiles\'+$profile+'\cookies.sqlite') 800
    }
    foreach ($leaf in @('Local\NVIDIA\DXCache','Local\NVIDIA\GLCache','Local\NVIDIA Corporation\NV_Cache','ProgramData\NVIDIA Corporation\NV_Cache')) { Expected 'nvidia-shaders' ($leaf+'\current.bin') 0 }
    Expected 'directx-shaders' 'Local\D3DSCache\current.bin' 0
    foreach ($leaf in @('DxCache','DxcCache','GLCache')) { Expected 'amd-shaders' ('Local\AMD\'+$leaf+'\current.bin') 0 }
    Preserve 'Local\NVIDIA\keep-settings.json' 800
    Preserve 'Local\AMD\keep-settings.json' 800
    # Launcher discovery is independently reviewed. These exact fixture targets
    # exercise the real catalog and applicator for every game/launcher category.
    foreach ($game in @('cod25','cod26')) {
        foreach ($launcher in @('battlenet','steam','xbox')) {
            $id=$game+'-'+$launcher
            $relativeRoot='Games\'+$id+'\Call of Duty'
            $relativeCache=if ($launcher -eq 'battlenet') { '_retail_\'+$game+'\shadercache' } elseif ($launcher -eq 'xbox') { 'Content\'+$game+'\shadercache' } else { $game+'\shadercache' }
            $script:codTargets[$id]=@((New-TaC9CleanupWorkspaceTarget (Join-Path $fixture $relativeRoot) $relativeCache))
            Expected $id ($relativeRoot+'\'+$relativeCache+'\current.bin') 0
            Preserve ($relativeRoot+'\players\s.1.0.'+$game+'.txt') 800
            Preserve ($relativeRoot+'\'+$relativeCache+'-other\keep.bin') 800
            Preserve ($relativeRoot+'\'+(Split-Path $relativeCache -Parent)+'\game.dat') 800
        }
    }
    Expected 'thumbnails' 'Local\Microsoft\Windows\Explorer\thumbcache_fixture.db' 0
    Preserve 'Local\Microsoft\Windows\Explorer\iconcache_fixture.db' 800
    Preserve 'Local\Microsoft\Windows\Explorer\nested\thumbcache_fixture.db' 800
    foreach ($base in @('Local','ProgramData')) {
        Expected 'archived-error-reports' ($base+'\Microsoft\Windows\WER\ReportArchive\old\report.wer') 800
        Expected 'archived-error-reports' ($base+'\Microsoft\Windows\WER\ReportArchive\current\report.wer') 0
        Preserve ($base+'\Microsoft\Windows\WER\ReportQueue\current\report.wer') 800
    }
    foreach ($base in @('Local\CrashDumps','Windows\Minidump')) {
        Expected 'crash-dumps' ($base+'\old.dmp') 800
        Expected 'crash-dumps' ($base+'\current.dmp') 0
        Preserve ($base+'\keep.txt') 800
        Preserve ($base+'\nested\keep.dmp') 800
    }
    $catalog=@(Get-TaC9CleanupWorkspaceCatalog)
    foreach ($id in @('brave-cache','chrome-cache','edge-cache','firefox-cache')) {
        $browserCategory=@($catalog | Where-Object Id -CEQ $id)[0]
        Assert ($browserCategory.Age -eq 0) ($id+' has no cache-file age cutoff')
    }
    $scan=Get-TaC9CleanupWorkspaceScan -LogRoot $logs
    $manifest=Read-TaC9CleanupWorkspaceManifest $logs $scan.scanId
    $ids=@($expected.Keys | Sort-Object)
    Assert ($ids.Count -eq 18) 'all eighteen file categories have populated fixture targets'
    $allPaths=[Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $expectedFiles=0; $expectedBytes=[long]0
    foreach ($id in $ids) {
        $row=@($scan.categories | Where-Object id -CEQ $id)[0]
        $saved=@($manifest.categories | Where-Object id -CEQ $id)[0]
        $shouldDefault=($id -notin @('archived-error-reports','nvidia-shaders','directx-shaders','amd-shaders') -and $id -notmatch '^cod')
        Assert ($row.available -and -not $row.limited) ($id+' is fully scanned and available')
        Assert ($row.selectedByDefault -eq $shouldDefault) ($id+' has the intended Recommended default')
        Assert ($row.fileCount -eq $expected[$id].Count) ($id+' captures only its intended cache/data files')
        Assert ($row.bytes -eq ($expected[$id] | Measure-Object Length -Sum).Sum) ($id+' preview bytes match the real fixture files')
        foreach ($file in $expected[$id]) {
            Assert (@($saved.files | Where-Object Path -EQ $file.Path).Count -eq 1) ($id+' captures expected path exactly once')
            Assert $allPaths.Add($file.Path) 'no file is counted in two categories'
            Assert (Test-Path -LiteralPath $file.Path) 'scan is read-only'
            $expectedFiles++; $expectedBytes+=$file.Length
        }
    }
    foreach ($path in $preserved) { Assert (-not $allPaths.Contains($path) -and (Test-Path -LiteralPath $path)) 'preserved data is outside the expected capture set' }
    $result=Invoke-TaC9CleanupWorkspace -ScanId $scan.scanId -SelectedIds $ids -ConfirmShaderReset $true -LogRoot $logs
    Assert ($result.Success -and $result.Results.Count -eq $ids.Count) 'all selected file categories complete'
    foreach ($id in $ids) {
        $row=@($result.Results | Where-Object Id -CEQ $id)[0]
        Assert ($row.Status -in @('OK','WARN') -and $row.BytesMeasured) ($id+' reports a measured file cleanup result')
        Assert ($row.DeletedFiles -eq $expected[$id].Count -and $row.DeletedBytes -eq ($expected[$id] | Measure-Object Length -Sum).Sum) ($id+' actual file count and bytes match its scan')
        foreach ($file in $expected[$id]) { Assert (-not (Test-Path -LiteralPath $file.Path)) ($id+' actually deletes its captured files') }
    }
    Assert ($result.DeletedFiles -eq $expectedFiles -and $result.DeletedBytes -eq $expectedBytes) 'aggregate counts equal category totals without double counting'
    foreach ($path in $preserved) { Assert (Test-Path -LiteralPath $path) 'unselected, profile, config, queue and nonmatching files remain intact' }
    Assert (Test-Path -LiteralPath $result.ReportPath) 'category matrix report is saved'
    [pscustomobject]@{ Passed=$true;Checks=$script:checks;Categories=$ids.Count;DeletedFixtureFiles=$result.DeletedFiles;DeletedFixtureBytes=$result.DeletedBytes;PowerShell=$PSVersionTable.PSVersion.ToString();HostCleanupExecuted=$false;CoDDiscovery='Fixture targets; production launcher discovery is not exercised.' } | ConvertTo-Json
} finally {
    $full=[IO.Path]::GetFullPath($fixture)
    $prefix=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')+'\cleanup-category-matrix-'
    if ($full.StartsWith($prefix,[StringComparison]::OrdinalIgnoreCase) -and [IO.Path]::GetFileName($full) -match '^cleanup-category-matrix-[a-f0-9]{32}$') { Remove-Item -LiteralPath $full -Recurse -Force -ErrorAction SilentlyContinue }
}
