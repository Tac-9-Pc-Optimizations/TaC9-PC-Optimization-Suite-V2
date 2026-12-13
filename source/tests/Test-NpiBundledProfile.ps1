[CmdletBinding()]
param([string]$GpuSource='', [string]$GatewaySource='', [string]$PayloadRoot='')
$ErrorActionPreference='Stop'
$project=Split-Path $PSScriptRoot -Parent
if (-not $GpuSource) { $GpuSource=Join-Path $project 'build\v3\prepared\TaC9 V3 GPU.ps1' }
if (-not $GatewaySource) { $GatewaySource=Join-Path $project 'build\v3\prepared\TaC9 V3 Gateway.ps1' }
if (-not $PayloadRoot) { $PayloadRoot=Join-Path $project 'build\v3\payload\TaC9' }
$fixture=Join-Path $project ('build\tests\npi-profile-'+[guid]::NewGuid().ToString('N'))
[void](New-Item -ItemType Directory -Path $fixture -Force)
$script:checks=0
function Check($value,[string]$message) { $script:checks++; if(-not $value){throw $message} }
function Import-Function([string]$path,[string]$name) {
    $tokens=$null;$errors=$null
    $ast=[Management.Automation.Language.Parser]::ParseFile($path,[ref]$tokens,[ref]$errors)
    Check ($errors.Count -eq 0) ('Syntax: '+$path)
    $fn=@($ast.FindAll({param($n)$n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq $name},$false))
    Check ($fn.Count -eq 1) ('One function: '+$name)
    $body=$fn[0].Extent.Text.Replace("[Environment]::GetFolderPath('LocalApplicationData')",'$fixture')
    . ([scriptblock]::Create($body.Replace('function '+$name,'function script:'+$name)))
}
$profileName='617.42.txt'
$realProfile=Join-Path $PayloadRoot ('Apps\GPU\Included Files\NVIDIA Profile Inspector\'+$profileName)
Check ((Get-FileHash -LiteralPath $realProfile).Hash -eq '016FC7DC0BB64D31099B440CFC32A597C284BC948453DCE631C0F35F8A18C5F7') 'Exact December 617.42 user export shipped'
Check ((Get-Item -LiteralPath $realProfile).Length -eq 4931902) 'Exact user export length retained'
$old62124=Join-Path $project 'build\release\payload\TaC9\Apps\GPU\Included Files\NVIDIA Profile Inspector\621.24.txt'
Check ((Get-FileHash -LiteralPath $old62124).Hash -eq '865DA97C8EF232D6424CC69BA166F75D0BF0D047ACB6EC37A2D8B2674365434E') 'Retired 621.24 fixture is the exact former Suite export'
foreach($retiredName in @('best.txt','616.56.txt','617.14_.txt','621.24.txt','617.21.txt','620.21.txt','621.14.txt')) {
    Check (-not (Test-Path -LiteralPath (Join-Path (Split-Path $realProfile -Parent) $retiredName))) ($retiredName+' retired from bundle')
}
$oldBest=Join-Path $project 'backups\before-61714-profile-20260922\best.txt'
Check ((Get-FileHash -LiteralPath $oldBest).Hash -eq '5F719CE4B7CF25718952E4360BD7CA7C89AC662F2B8F566C4BF8B99A292D7EFB') 'Retired best fixture is the exact former Suite export'
$old61714=Join-Path $project 'backups\before-61742-profile-20261006\617.14_.txt'
Check ((Get-FileHash -LiteralPath $old61714).Hash -eq 'A104E72E6D21AE7EC5391AAEDB4868471B1510B29C6E6CBC9D37FC5E369F8F3E') 'Retired 617.14 fixture is the exact former Suite export'
$old61742=Join-Path $project 'backups\before-61721-profile-20261021\617.42.txt'
Check ((Get-FileHash -LiteralPath $old61742).Hash -eq '58B8859112FBA87B5923133B19F9A707D3C0E5C3649CA0387662D76BADF97D97') 'Retired 617.42 fixture is the exact former Suite export'
$old62021=Join-Path $project 'backups\before-62114-profile-20261108\620.21.txt'
Check ((Get-FileHash -LiteralPath $old62021).Hash -eq '0A4D1558A5EDC7736D895AFC902BD666CBBD36617CCB139FB6D7F122C12CE8C8') 'Retired 620.21 fixture is the exact former Suite export'
$old62114=Join-Path $project 'backups\before-62124-profile-20261117\621.14.txt'
Check ((Get-FileHash -LiteralPath $old62114).Hash -eq '6C36D24C7395F6BE12AB37F4DB103CE2540189625F68E9264A939175CB2CBE9D') 'Retired 621.14 fixture is the exact former Suite export'
$old61721=Join-Path $project 'backups\before-62021-profile-20261027\617.21.txt'
Check ((Get-FileHash -LiteralPath $old61721).Hash -eq 'F1AE0B7B1DAF8744AA3E8A37B304B43A6DEB9F80F5533310FB7E6782A3F5E0FC') 'Retired 617.21 fixture is the exact former Suite export'
$profileText=[IO.File]::ReadAllText($realProfile)
Check ([regex]::Matches($profileText,'(?m)^Profile "').Count -eq [regex]::Matches($profileText,'(?m)^EndProfile\s*$').Count) 'Full export profile blocks balanced'
Check ($profileText -match '(?m)^BaseProfile "Base Profile"') 'NVIDIA native full-profile export header'
Import-Function $GpuSource 'Initialize-TaC9GpuNpiProfile'
Import-Function $GatewaySource 'Initialize-TaC9PersistentNpiProfile'
$ScriptRoot=Join-Path $fixture 'GPU'
$bundle=Join-Path $ScriptRoot 'Included Files\NVIDIA Profile Inspector'
[void](New-Item -ItemType Directory -Path $bundle -Force)
$NpiBundledProfile=Join-Path $bundle $profileName
[IO.File]::WriteAllText($NpiBundledProfile,'new supplied profile fixture')
[IO.File]::WriteAllText((Join-Path $bundle 'best.txt'),'stale best export from tool update')
[IO.File]::WriteAllText((Join-Path $bundle '616.56.txt'),'old export from tool update')
[IO.File]::WriteAllText((Join-Path $bundle '617.14_.txt'),'retired 617.14 export from tool update')
[IO.File]::WriteAllText((Join-Path $bundle '621.24.txt'),'retired 621.24 export from tool update')
[IO.File]::WriteAllText((Join-Path $bundle '620.21.txt'),'retired 620.21 export from tool update')
[IO.File]::WriteAllText((Join-Path $bundle '621.14.txt'),'retired 621.14 export from tool update')
[IO.File]::WriteAllText((Join-Path $bundle '617.21.txt'),'retired 617.21 export from tool update')
$newHash=(Get-FileHash -LiteralPath $NpiBundledProfile).Hash
function Get-TaC9BundledToolFolder { param($ToolId,$PackageRoot) return $bundle }
function Get-TaC9ProfilesRoot { return (Join-Path $fixture 'TaC9\Profiles') }
function Get-TaC9ToolFileSha256 { param($Path) return (Get-FileHash -LiteralPath $Path).Hash }
$cache=Join-Path $fixture 'TaC9\Profiles\NVIDIA Profile Inspector'
[void](New-Item -ItemType Directory -Path $cache -Force)
$active=Join-Path $cache 'TaC9-Current-Profile.txt'
$state=Join-Path $cache 'profile-state.json'
foreach($route in @('GPU','Gateway')) {
    foreach($mode in @('Fresh','OldTracked','OldUntracked','DifferentCached','CorruptState','AlreadyCurrent','RetiredBestTracked','RetiredBestUntracked','Retired61714Tracked','Retired61714Untracked','Retired61742Tracked','Retired61742Untracked','Retired61721Tracked','Retired61721Untracked','Retired62021Tracked','Retired62021Untracked','Retired62114Tracked','Retired62114Untracked')) {
        foreach($path in @($active,$state)){if(Test-Path -LiteralPath $path){Remove-Item -LiteralPath $path -Force}}
        if($mode -ne 'Fresh') {[IO.File]::WriteAllText($active, $(if($mode -eq 'AlreadyCurrent'){'new supplied profile fixture'}else{'old cached profile'}))}
        if($mode -eq 'OldTracked') {@{BundledHash=(Get-FileHash -LiteralPath $active).Hash}|ConvertTo-Json|Set-Content -LiteralPath $state}
        if($mode -eq 'DifferentCached') {@{BundledHash=('A'*64)}|ConvertTo-Json|Set-Content -LiteralPath $state}
        if($mode -eq 'CorruptState') {[IO.File]::WriteAllText($state,'invalid JSON')}
        if($mode -in @('RetiredBestTracked','RetiredBestUntracked')) { Copy-Item -LiteralPath $oldBest -Destination $active -Force }
        if($mode -eq 'RetiredBestTracked') {@{BundledFileName='best.txt';BundledHash=(Get-FileHash -LiteralPath $active).Hash}|ConvertTo-Json|Set-Content -LiteralPath $state}
        if($mode -in @('Retired61714Tracked','Retired61714Untracked')) { Copy-Item -LiteralPath $old61714 -Destination $active -Force }
        if($mode -eq 'Retired61714Tracked') {@{BundledFileName='617.14_.txt';BundledHash=(Get-FileHash -LiteralPath $active).Hash}|ConvertTo-Json|Set-Content -LiteralPath $state}
        if($mode -in @('Retired61742Tracked','Retired61742Untracked')) { Copy-Item -LiteralPath $old61742 -Destination $active -Force }
        if($mode -eq 'Retired61742Tracked') {@{BundledFileName='617.42.txt';BundledHash=(Get-FileHash -LiteralPath $active).Hash}|ConvertTo-Json|Set-Content -LiteralPath $state}
        if($mode -in @('Retired62021Tracked','Retired62021Untracked')) { Copy-Item -LiteralPath $old62021 -Destination $active -Force }
        if($mode -in @('Retired62114Tracked','Retired62114Untracked')) { Copy-Item -LiteralPath $old62114 -Destination $active -Force }
        if($mode -eq 'Retired62114Tracked') {@{BundledFileName='621.14.txt';BundledHash=(Get-FileHash -LiteralPath $active).Hash}|ConvertTo-Json|Set-Content -LiteralPath $state}
        if($mode -in @('Retired61721Tracked','Retired61721Untracked')) { Copy-Item -LiteralPath $old61721 -Destination $active -Force }
        if($mode -eq 'Retired62021Tracked') {@{BundledFileName='620.21.txt';BundledHash=(Get-FileHash -LiteralPath $active).Hash}|ConvertTo-Json|Set-Content -LiteralPath $state}
        if($mode -eq 'Retired61721Tracked') {@{BundledFileName='617.21.txt';BundledHash=(Get-FileHash -LiteralPath $active).Hash}|ConvertTo-Json|Set-Content -LiteralPath $state}
        $result=if($route -eq 'GPU'){Initialize-TaC9GpuNpiProfile $NpiBundledProfile}else{Initialize-TaC9PersistentNpiProfile $fixture}
        $selected=if($route -eq 'GPU'){[string]$result}else{[string]$result.Path}
        Check ((Get-FileHash -LiteralPath $selected).Hash -eq $newHash) "$route $mode uses current profile"
        $record=Get-Content -LiteralPath $state -Raw|ConvertFrom-Json
        Check ($record.BundledFileName -eq $profileName -and $record.BundledHash -eq $newHash) "$route $mode updates state"
        if($route -eq 'Gateway') { Check ($result.DisplayName -eq $profileName -and $result.Sha256 -eq $newHash) "$route $mode advertises the current bundled export" }
    }
}
Import-Function $GpuSource 'Copy-TaC9NpiPackageToDesktop'
$NpiDesktopFolder=Join-Path $fixture 'Desktop\NVIDIA Profile Inspector'
[void](New-Item -ItemType Directory -Path $NpiDesktopFolder -Force)
[IO.File]::WriteAllText((Join-Path $NpiDesktopFolder 'personal-export.nip'),'keep user data')
[IO.File]::WriteAllText((Join-Path $bundle 'nvidiaProfileInspector.exe'),'non-executable tool fixture')
[IO.File]::WriteAllText((Join-Path $bundle 'Reference.xml'),'<fixture/>')
[IO.File]::WriteAllText((Join-Path $bundle 'LICENSE.txt'),'license fixture')
function Stop-TaC9NpiInstances { return $true }
function Get-TaC9NpiExecutableVersion { param($Path) return [version]'3.0.0.0' }
function Get-TaC9LatestNpiSourceFolder {
    param($BundledFolder,$UpdatedFolder)
    $selectedFolder=if($UpdatedFolder){$UpdatedFolder}else{$bundle}
    return [pscustomobject]@{Folder=$selectedFolder;Exe=(Join-Path $selectedFolder 'nvidiaProfileInspector.exe');Source='fixture'}
}
function Remove-TaC9NpiOldCopies { throw 'Broad cleanup must not run' }
$NpiProfile=$active
[IO.File]::WriteAllText($active,'stale overridden variable')
$result=Copy-TaC9NpiPackageToDesktop
Check $result.Success ('Copy succeeded: '+$result.Message)
Check ((Split-Path -Leaf $result.Profile) -eq $profileName -and (Get-FileHash -LiteralPath $result.Profile).Hash -eq $newHash) 'Copy uses bundled 617.42 despite stale cached variable'
Check (-not (Test-Path -LiteralPath (Join-Path $NpiDesktopFolder 'best.txt'))) 'Tool never copies its stale best export'
Check (-not (Test-Path -LiteralPath (Join-Path $NpiDesktopFolder '616.56.txt'))) 'Updated tool never copies its old export'
Check (-not (Test-Path -LiteralPath (Join-Path $NpiDesktopFolder '617.14_.txt'))) 'Tool never copies its retired 617.14 export'
Check (-not (Test-Path -LiteralPath (Join-Path $NpiDesktopFolder '621.24.txt'))) 'Tool never copies its retired 621.24 export'
Check (-not (Test-Path -LiteralPath (Join-Path $NpiDesktopFolder '620.21.txt'))) 'Tool never copies its retired 620.21 export'
Check (-not (Test-Path -LiteralPath (Join-Path $NpiDesktopFolder '621.14.txt'))) 'Tool never copies its retired 621.14 export'
Check (-not (Test-Path -LiteralPath (Join-Path $NpiDesktopFolder '617.21.txt'))) 'Tool never copies its retired 617.21 export'
Check ((Get-Content -LiteralPath (Join-Path $NpiDesktopFolder 'personal-export.nip') -Raw) -eq 'keep user data') 'User exports preserved'
Check (Test-Path -LiteralPath (Join-Path $NpiDesktopFolder 'LICENSE.txt')) 'Tool license retained'
Check (Test-Path -LiteralPath (Join-Path $NpiDesktopFolder 'Reference.xml')) 'Tool references retained'
$updated=Join-Path $fixture 'Updated Inspector'
[void](New-Item -ItemType Directory -Path $updated -Force)
[IO.File]::WriteAllText((Join-Path $updated 'nvidiaProfileInspector.exe'),'newer non-executable tool fixture')
[IO.File]::WriteAllText((Join-Path $updated 'best.txt'),'old best carried by refreshed tool')
[IO.File]::WriteAllText((Join-Path $updated '616.56.txt'),'old 616.56 carried by refreshed tool')
[IO.File]::WriteAllText((Join-Path $updated '617.14_.txt'),'old 617.14 carried by refreshed tool')
[IO.File]::WriteAllText((Join-Path $updated '621.24.txt'),'old 621.24 carried by refreshed tool')
[IO.File]::WriteAllText((Join-Path $updated '620.21.txt'),'old 620.21 carried by refreshed tool')
[IO.File]::WriteAllText((Join-Path $updated '621.14.txt'),'old 621.14 carried by refreshed tool')
[IO.File]::WriteAllText((Join-Path $updated '617.21.txt'),'old 617.21 carried by refreshed tool')
[IO.File]::WriteAllText((Join-Path $updated $profileName),'untrusted same-name tool export')
[IO.File]::WriteAllText((Join-Path $updated 'tool-export.nip'),'untrusted tool profile')
$result=Copy-TaC9NpiPackageToDesktop -UpdatedFolderOverride $updated
Check $result.Success 'Refreshed Inspector tool copied successfully'
Check ((Get-FileHash -LiteralPath $result.Exe).Hash -eq (Get-FileHash -LiteralPath (Join-Path $updated 'nvidiaProfileInspector.exe')).Hash) 'Refreshed tool executable selected'
Check ((Get-FileHash -LiteralPath $result.Profile).Hash -eq $newHash) 'Refreshed tool cannot replace the bundled 617.42 profile'
foreach($excluded in @('best.txt','616.56.txt','617.14_.txt','621.24.txt','617.21.txt','620.21.txt','621.14.txt','tool-export.nip')) {
    Check (-not (Test-Path -LiteralPath (Join-Path $NpiDesktopFolder $excluded))) ($excluded+' from refreshed tool not copied')
}
$readme=Get-Content -LiteralPath (Join-Path $NpiDesktopFolder 'READ_ME_IMPORT_PROFILE.txt') -Raw
Check ($readme.Contains($profileName) -and $readme.Contains($newHash)) 'Desktop instructions identify current export and hash'

$retiredProfiles=@{
    'best.txt'=$oldBest
    '616.56.txt'=(Join-Path $project 'backups\before-best-profile-20260919\616.56.txt')
    '617.14_.txt'=$old61714
    '621.24.txt'=$old62124
    '620.21.txt'=$old62021
    '621.14.txt'=$old62114
    '617.21.txt'=$old61721
}
foreach($retiredName in $retiredProfiles.Keys) {
    Copy-Item -LiteralPath $retiredProfiles[$retiredName] -Destination (Join-Path $NpiDesktopFolder $retiredName) -Force
}
# A failed tool verification must leave pre-existing retired exports in place.
$sameName = Join-Path $NpiDesktopFolder $profileName
Copy-Item -LiteralPath $old61742 -Destination $sameName -Force
function Get-TaC9NpiExecutableVersion {
    param($Path)
    if($Path -eq (Join-Path $NpiDesktopFolder 'nvidiaProfileInspector.exe')) { return [version]'2.0.0.0' }
    return [version]'3.0.0.0'
}
$result=Copy-TaC9NpiPackageToDesktop
Check (-not $result.Success) 'Unverified tool copy cannot report success'
Check ((Get-FileHash -LiteralPath $sameName).Hash -eq (Get-FileHash -LiteralPath $old61742).Hash) 'Failed verification preserves older same-name export'
foreach($retiredName in $retiredProfiles.Keys) {
    $desktopRetired=Join-Path $NpiDesktopFolder $retiredName
    Check ((Test-Path -LiteralPath $desktopRetired) -and (Get-FileHash -LiteralPath $desktopRetired).Hash -eq (Get-FileHash -LiteralPath $retiredProfiles[$retiredName]).Hash) ($retiredName+' preserved when replacement verification fails')
}
function Get-TaC9NpiExecutableVersion { param($Path) return [version]'3.0.0.0' }
$result=Copy-TaC9NpiPackageToDesktop
Check $result.Success 'Verified replacement copied before retired exports are removed'
Check ((Get-FileHash -LiteralPath $sameName).Hash -eq $newHash) 'Earlier 617.42 export replaced with current bytes'
Check (@(Get-ChildItem -LiteralPath $NpiDesktopFolder -Filter '617.42 - previous *.txt').Count -eq 0) 'Known original 617.42 export retired'
foreach($retiredName in $retiredProfiles.Keys) {
    Check (-not (Test-Path -LiteralPath (Join-Path $NpiDesktopFolder $retiredName))) ('Exact retired '+$retiredName+' removed after successful copy')
    [IO.File]::WriteAllText((Join-Path $NpiDesktopFolder $retiredName),('user modified '+$retiredName+' export'))
}
[IO.File]::WriteAllText($sameName,'customized 617.42')
$result=Copy-TaC9NpiPackageToDesktop -UpdatedFolderOverride $updated
Check $result.Success 'Refreshed tool copy succeeds alongside modified user exports'
$preserved=@(Get-ChildItem -LiteralPath $NpiDesktopFolder -Filter '617.42 - previous *.txt')
Check ($preserved.Count -eq 1 -and [IO.File]::ReadAllText($preserved[0].FullName) -ceq 'customized 617.42') 'Custom 617.42 export preserved byte-for-byte'
Check ((Get-FileHash -LiteralPath $result.Profile).Hash -eq $newHash) 'Apply still selects current 617.42 export after a filename collision'
$result=Copy-TaC9NpiPackageToDesktop
Check ($result.Success -and @(Get-ChildItem -LiteralPath $NpiDesktopFolder -Filter '617.42 - previous *.txt').Count -eq 1) 'Repeated staging creates no duplicate backup'
foreach($retiredName in $retiredProfiles.Keys) {
    Check ((Get-Content -LiteralPath (Join-Path $NpiDesktopFolder $retiredName) -Raw) -eq ('user modified '+$retiredName+' export')) ('Modified user '+$retiredName+' preserved byte-for-byte')
}
Check ((Get-Content -LiteralPath (Join-Path $NpiDesktopFolder 'personal-export.nip') -Raw) -eq 'keep user data') 'Unrelated user NIP export remains intact after refresh and retirement'
'PASS: '+$script:checks+' bundled profile checks. No NVIDIA APIs or live settings used.'
