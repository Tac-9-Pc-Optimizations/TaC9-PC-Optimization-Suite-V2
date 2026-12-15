# Exercise both follow-up stages exclusively against in-memory package and scan data.
param([string]$StagedDirectory)
$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
$script:checks=0
function Assert-That { param([bool]$Pass,[string]$Detail); if (-not $Pass) { throw $Detail }; $script:checks++ }
function Assert-Throws { param([scriptblock]$Action,[string]$Detail); $caught=$false;try { & $Action | Out-Null } catch { $caught=$true };Assert-That $caught $Detail }
$retained=Join-Path $root 'build\release\prepared-sources\TaC9 Debloat Premium.ps1'
$native=Join-Path $root 'src\PremiumDebloatAction.ps1'
$cleanup=Join-Path $root 'src\PremiumCleanupWorkspace.ps1'
if ($StagedDirectory) {
    $native=Join-Path $StagedDirectory 'TaC9 V3 Debloat.ps1'
    $retained=$native
    $cleanup=Join-Path $StagedDirectory 'TaC9 V3 Windows.ps1'
}
$imports=@(
    @{Path=$retained; Names=@('Get-TaC9ObjValue','Get-TaC9PatternArray','Test-TaC9PackageMatch','Test-TaC9ProtectedAppxPackageName')}
    @{Path=$native; Names=@('Get-TaC9PremiumPersonalAppInventory','Invoke-TaC9PremiumPersonalDebloat','Test-TaC9PremiumDebloatInterrupted','Test-TaC9PremiumXboxApp','Test-TaC9PremiumPackagePublisher','Get-TaC9PremiumRemovalPackages','Get-TaC9PremiumRemovalProvisionedPackages')}
    @{Path=$cleanup; Names=@('Invoke-TaC9PersonalRecommendedCleanup')}
)
foreach ($source in $imports) {
    $path=(Resolve-Path -LiteralPath $source.Path).Path
    $tokens=$null; $errors=$null
    $ast=[Management.Automation.Language.Parser]::ParseFile($path,[ref]$tokens,[ref]$errors)
    if ($errors) { throw $errors[0] }
    $definitions=@($ast.EndBlock.Statements | Where-Object { $_ -is [Management.Automation.Language.FunctionDefinitionAst] -and $_.Name -in $source.Names })
    if ($definitions.Count -ne $source.Names.Count) { throw ('Missing fixture dependency in '+$path) }
    foreach ($definition in $definitions) { . ([scriptblock]::Create($definition.Extent.Text)) }
}
function Get-TaC9PremiumNativeAppxPackages { Get-AppxPackage -AllUsers -ErrorAction Stop -PackageTypeFilter Main,Bundle,Framework }
function Get-AppxPackage {
    param([switch]$AllUsers,$ErrorAction,[string[]]$PackageTypeFilter)
    Assert-That ($AllUsers -and $ErrorAction -eq 'Stop') 'installed query must distinguish error from absence'
    Assert-That (@('Bundle','Main','Framework' | Where-Object { $_ -notin $PackageTypeFilter }).Count -eq 0) 'installed and post-removal queries cover parents, standalone packages and frameworks'
    if ($script:failInventory) { throw 'fixture AppX access denied' }
    foreach ($name in $script:installed.Keys) { [pscustomobject]@{Name=$name; IsBundle=$false; IsFramework=($name -eq 'Test.Framework'); NonRemovable=($name -eq 'Test.Locked')} }
    if ($PackageTypeFilter -contains 'Bundle') {
        foreach ($name in $script:bundles.Keys) { [pscustomobject]@{Name=$name; PackageFullName=$script:bundles[$name]; IsBundle=$true; IsFramework=$false; NonRemovable=($name -eq 'Test.Locked')} }
    }
}
function Invoke-TaC9JobWithUiHeartbeat { param([scriptblock]$ScriptBlock,[object[]]$ArgumentList,[string]$WorkingText); & $ScriptBlock @ArgumentList }
function Remove-AppxPackage {
    param([string]$Package,[switch]$AllUsers,$ErrorAction)
    Assert-That ($AllUsers -and $ErrorAction -eq 'Stop' -and $Package -ceq $script:bundles['Test.Bundled']) 'uninstaller receives the exact removable package bundle parent'
    $script:bundleCalls++
    if ($script:rejectParent) { throw 'fixture deployment failure' }
    $script:bundles.Remove('Test.Bundled')
}
function Get-AppxProvisionedPackage { param([switch]$Online,$ErrorAction); Assert-That ($Online -and $ErrorAction -eq 'Stop') 'provisioned query strict'; foreach ($name in $script:provisioned.Keys) { [pscustomobject]@{ DisplayName=$name } } }
function Clear-TaC9PremiumDebloatCache {}
function Get-TaC9PremiumUnifiedCopilotApp {}
function Write-TaC9PremiumChildProgress {}
function Write-TaC9Log {}
function Remove-TaC9AppxPackage {
    param($App,[bool]$DeepClean)
    Assert-That (-not $DeepClean -and $App.Patterns.Count -eq 1 -and $App.Patterns[0] -notmatch '[*?]') 'removal targets exact concrete identity without leftovers'
    $name=$App.Patterns[0]; $script:writes.Add($name)
    if ($name -eq $script:partialName) { return $true } # provider claims success while package is still present
    $script:installed.Remove($name); $script:provisioned.Remove($name); return $true
}
function New-App($name,$pattern,$risk='Safe',$selected=$true,$source='Appx') {
    [pscustomobject]@{DisplayName=$name;Patterns=@($pattern);Risk=$risk;Category='Windows apps';DefaultSelected=$selected;Source=$source}
}
$script:GamingAppList=@(
    New-App 'Test suite' @('Test.Good','Test.Provisioned','Test.Framework','Test.Locked','Test.Bundled','Test.RealRemover')
    New-App 'Store policy check' 'Microsoft.WindowsStore'
    New-App 'Xbox' 'Test.XboxGamingOverlay' Xbox $false
    New-App 'Unselected' 'Optional.Tool' Safe $false
    New-App 'Protected' 'Protected.Tool' Protected
    New-App 'Desktop' 'Win32.Tool' Safe $true Win32
)
$script:installed=@{'Test.Good'=1;'Test.Framework'=1;'Test.Locked'=1;'Test.XboxGamingOverlay'=1;'Microsoft.WindowsStore'=1;'Optional.Tool'=1;'Protected.Tool'=1;'Win32.Tool'=1}
$script:provisioned=@{'Test.Good'=1;'Test.Provisioned'=1;'Test.Framework'=1}
$script:writes=New-Object Collections.Generic.List[string]
$script:bundles=@{}
$script:partialName='Test.Provisioned'; $script:failInventory=$false
$outcome=Invoke-TaC9PremiumPersonalDebloat
Assert-That (-not $outcome.success -and $outcome.removed -eq 1 -and $outcome.failedNames -eq 'Test.Provisioned') 'post-scan rejects apparent uninstaller success for retained package'
Assert-That ($outcome.completed -and !$outcome.xboxCompatible) 'verified partial inventory is distinct from an interrupted run'
Assert-That (($script:writes -join ',') -eq 'Test.Good,Test.Provisioned') 'Xbox, protected, optional, framework, nonremovable and desktop apps excluded'
$script:partialName=''
$outcome=Invoke-TaC9PremiumPersonalDebloat
Assert-That ($outcome.success -and $outcome.removed -eq 1 -and $outcome.removedNames -eq 'Test.Provisioned') 'retry removes remaining eligible package'
$count=$script:writes.Count; $outcome=Invoke-TaC9PremiumPersonalDebloat
Assert-That ($outcome.success -and $outcome.removed -eq 0 -and $count -eq $script:writes.Count) 'empty recommended selection succeeds without removals'
& {
    function Get-TaC9PremiumUnifiedCopilotApp { [pscustomobject]@{DisplayName='Fixture'} }
    function Invoke-TaC9PremiumInteractiveRemoval { [pscustomobject]@{Status=$fixtureStatus;Detail='fixture'} }
    foreach ($fixtureStatus in @('Canceled','Restart required','Unverified','Failed','Unknown','Still installed')) {
        $outcome=Invoke-TaC9PremiumPersonalDebloat -XboxCompatible $true
        Assert-That (!$outcome.success -and $outcome.xboxCompatible -and $outcome.completed -eq ($fixtureStatus -eq 'Still installed')) ('Protect cleanup on desktop installer status '+$fixtureStatus)
    }
}
$script:failInventory=$true
Assert-Throws { Invoke-TaC9PremiumPersonalDebloat } 'unreadable package store cannot report empty successful debloat'
$script:failInventory=$false
$script:bundleCalls=0; $script:rejectParent=$true
$script:bundles=@{'Test.Bundled'='Test.Bundled_1.0.0.0_neutral_~_fixture';'Test.Locked'='Test.Locked_2.0.0.0_neutral_~_fixture'}
$script:installed['Test.Bundled']=1; $script:provisioned['Test.Bundled']=1
$outcome=Invoke-TaC9PremiumPersonalDebloat
Assert-That (!$outcome.success -and $outcome.failedNames -eq 'Test.Bundled' -and $outcome.removed -eq 0 -and $script:bundleCalls -eq 1 -and !$script:installed.ContainsKey('Test.Bundled') -and !$script:provisioned.ContainsKey('Test.Bundled')) 'bundle-only registration retained after a failed parent removal prevents a false success'
$script:rejectParent=$false
$outcome=Invoke-TaC9PremiumPersonalDebloat
Assert-That ($outcome.success -and $outcome.removedNames -eq 'Test.Bundled' -and $script:bundleCalls -eq 2 -and $script:bundles.Count -eq 1 -and $script:bundles.ContainsKey('Test.Locked')) 'retry removes the remaining parent and leaves the protected bundle'

# Exercise the retained remover as well as the adapter. Only the OS package
# cmdlets and job dispatch are redirected; an unexpected identity is refused.
& {
    $tokens=$null; $parseErrors=$null
    $nativeRemoverSource=Get-Content -LiteralPath $retained -Raw
    $nativeRemoverSource=& (Join-Path $root 'tools\Use-PremiumDebloatRemovalInventory.ps1') -Source $nativeRemoverSource
    $ast=[Management.Automation.Language.Parser]::ParseInput($nativeRemoverSource,[ref]$tokens,[ref]$parseErrors)
    $remover=@($ast.EndBlock.Statements | Where-Object { $_ -is [Management.Automation.Language.FunctionDefinitionAst] -and $_.Name -eq 'Remove-TaC9AppxPackage' })
    Assert-That ($remover.Count -eq 1 -and !$parseErrors) 'normal packaged AppX remover loaded for provider fixture'
    . ([scriptblock]::Create($remover[0].Extent.Text))
    $displayName='Test.RealRemover'; $mainId=$displayName+'_1.0.0.0_x64__fixture'; $parentId=$displayName+'_1.0.0.0_neutral_~_fixture'
    $provider=@{ main=$true; bundle=$true; provisioned=$true; denyProvisioning=$true; reads=0 }
    $calls=[Collections.Generic.List[string]]::new()
    function Get-AppxPackage { throw 'The compiled host cannot initialize the AppX provider' }
    function Get-TaC9PremiumNativeAppxPackages {
        $provider.reads++
        if ($provider.main) { [pscustomobject]@{Name=$displayName; PackageFullName=$mainId; IsBundle=$false; IsFramework=$false; NonRemovable=$false} }
        if ($provider.bundle) { [pscustomobject]@{Name=$displayName; PackageFullName=$parentId; IsBundle=$true; IsFramework=$false; NonRemovable=$false} }
    }
    function Get-AppxProvisionedPackage {
        param([switch]$Online,$ErrorAction)
        if (!$Online) { throw 'fixture expects online provisioning' }
        if ($provider.provisioned) { [pscustomobject]@{ DisplayName=$displayName; PackageName=$parentId } }
    }
    function Remove-AppxPackage {
        param([string]$Package,[switch]$AllUsers,$ErrorAction)
        if ($AllUsers -and $Package -ceq $mainId -and !$provider.bundle) { $calls.Add('remove-main'); $provider.main=$false; return }
        if (!$AllUsers -or $Package -cne $parentId) { throw 'fixture refused unexpected installed package identity' }
        $calls.Add('remove-parent'); $provider.bundle=$false; $provider.main=$false
    }
    function Remove-AppxProvisionedPackage {
        param([string]$PackageName,[switch]$Online,$ErrorAction)
        if (!$Online -or $PackageName -cne $parentId) { throw 'fixture refused unexpected provisioned package identity' }
        $calls.Add('deprovision')
        if ($provider.denyProvisioning) { throw 'fixture provisioning access denied' }
        $provider.provisioned=$false
    }
    $result=Invoke-TaC9PremiumPersonalDebloat
    Assert-That (!$result.success -and $result.failedNames -eq $displayName -and $result.removed -eq 0 -and $provider.provisioned -and !$provider.bundle -and !$provider.main) 'normal remover and adapter detect provisioning-only remnant'
    $provider.denyProvisioning=$false
    $result=Invoke-TaC9PremiumPersonalDebloat
    Assert-That ($result.success -and $result.removedNames -eq $displayName -and !$provider.provisioned -and ($calls -join ',') -ceq 'remove-parent,deprovision,deprovision') 'normal remover retries just the provisioned registration'
    $beforeReads=$provider.reads
    $provider.main=$true
    $result=Invoke-TaC9PremiumPersonalDebloat
    Assert-That ($result.success -and $result.removedNames -eq $displayName -and $calls[-1] -eq 'remove-main' -and !$provider.main -and ($provider.reads - $beforeReads) -eq 2) 'standalone main package uses the verified external inventory and is checked again after removal while the compiled provider is broken'

    # Extract the staged heartbeat, but never launch jobs or execute their payloads.
    $heartbeat=@($ast.EndBlock.Statements | Where-Object { $_ -is [Management.Automation.Language.FunctionDefinitionAst] -and $_.Name -eq 'Invoke-TaC9JobWithUiHeartbeat' })
    Assert-That ($heartbeat.Count -eq 1) 'staged heartbeat exists'
    . ([scriptblock]::Create($heartbeat[0].Extent.Text))
    $mock=@{state='Completed';stops=0;disposals=0}
    function Start-Job { param($ScriptBlock,$ArgumentList,$ErrorAction); $calls.Add([string]$ArgumentList[0]); [pscustomobject]@{State=$mock.state} }
    function Start-Sleep { param($Milliseconds) }
    function Stop-Job { param($Job,$ErrorAction); $mock.stops++ }
    function Remove-Job { param($Job,[switch]$Force,$ErrorAction); $mock.disposals++ }
    function Receive-Job {
        param($Job,$ErrorAction)
        switch ($case) {
            'bundle' { throw [ComponentModel.Win32Exception]::new(1223) }
            'main' { [Threading.CancellationToken]::new($true).ThrowIfCancellationRequested() }
            'remote' {
                $wrapper=[InvalidOperationException]::new('wrapper',[OperationCanceledException]::new('interrupted'))
                $serialized=[Management.Automation.PSSerializer]::Deserialize([Management.Automation.PSSerializer]::Serialize($wrapper,3))
                $remote=[Management.Automation.RemoteException]::new('provider')
                $remote | Add-Member -NotePropertyName SerializedRemoteException -NotePropertyValue $serialized -Force
                throw $remote
            }
            'provisioned' { throw [Runtime.InteropServices.COMException]::new('provider',0x80073CF8) }
            'fallback' {
                if ($calls.Count -eq 1) { throw 'Nonfatal all-users access denial' }
                throw [Management.Automation.RemoteException]::new('Deployment stopped (0x800704C7).')
            }
            'timeout' { throw [TimeoutException]::new('provider timed out') }
            default { throw 'unexpected job read' }
        }
    }
    foreach ($case in 'bundle','main','remote','provisioned','fallback','timeout','stopped') {
        $calls.Clear()
        $provider.bundle=$case -eq 'bundle'
        $provider.main=$case -ne 'provisioned'
        $provider.provisioned=$true
        $mock.state=if ($case -eq 'stopped') { 'Stopped' } else { 'Completed' }
        $aborted=$false
        try { Invoke-TaC9PremiumPersonalDebloat | Out-Null }
        catch { $aborted=Test-TaC9PremiumDebloatInterrupted $_.Exception }
        Assert-That $aborted ("$case interruption cannot yield a completed Debloat receipt")
        $expected=if ($case -eq 'fallback') { 2 } else { 1 }
        Assert-That ($calls.Count -eq $expected) ("$case interruption prevents fallback and remaining jobs")
    }
    $mock.state='Running'
    $aborted=$false
    try { Invoke-TaC9JobWithUiHeartbeat -ScriptBlock { throw 'not executed' } -ArgumentList @('inert') -TimeoutSeconds -1 }
    catch { $aborted=Test-TaC9PremiumDebloatInterrupted $_.Exception }
    Assert-That ($aborted -and $mock.stops -eq 1 -and $mock.disposals -eq 9) 'a timed-out job is stopped and all jobs are disposed'
}

function Get-TaC9CleanupWorkspaceScan { param($LogRoot); $script:scans++; return $script:scan }
function Invoke-TaC9CleanupWorkspace {
    param($ScanId,$SelectedIds,$ConfirmRecycleBin,$ConfirmShaderReset,$ConfirmDeepCleanup,$LogRoot,$OnProgress)
    Assert-That ($ScanId -ceq $script:scan.scanId -and $script:scans -eq 1 -and -not $ConfirmShaderReset -and -not $ConfirmDeepCleanup) 'uses freshly scanned manifest without authorizing shaders or deep cleanup'
    $script:cleanupIds=$SelectedIds; $script:recycle=$ConfirmRecycleBin
    return [pscustomobject]@{ Success=$false; ExitCode=1; Warning=$true; DeletedBytes=[long]67000; Message='Locked items retained.'; Results=@([pscustomobject]@{Status='FAIL'}) }
}
function New-Category($id,$available,$default,$confirm) { [pscustomobject]@{id=$id;available=$available;selectedByDefault=$default;confirmKind=$confirm} }
$script:scans=0; $script:recycle=$false; $script:cleanupIds=@()
$script:scan=[pscustomobject]@{ scanId=[guid]::NewGuid().ToString('N'); categories=@(
    New-Category 'user-temp' $true $true ''
    New-Category 'shader' $true $true 'shader'
    New-Category 'old' $false $true ''
    New-Category 'deep' $true $true 'deep'
    New-Category 'browser' $true $false ''
    New-Category 'recycle-bin' $true $true 'recycle'
) }
$result=Invoke-TaC9PersonalRecommendedCleanup -LogRoot fixture
Assert-That (($script:cleanupIds -join ',') -ceq 'user-temp,recycle-bin' -and $script:recycle) 'only eligible recommended categories and the approved whole Recycle Bin selected'
Assert-That ($result.DeletedBytes -eq 67000 -and -not $result.Success -and $result.ExitCode -eq 1 -and $result.Results[0].Status -eq 'FAIL') 'reports native partial results with measured bytes'
$script:scan.categories=@(New-Category 'nothing' $false $false '')
$script:cleanupIds=@()
$result=Invoke-TaC9PersonalRecommendedCleanup -LogRoot fixture
Assert-That ($result.Success -and $result.DeletedBytes -eq 0 -and -not $script:cleanupIds.Count -and $script:scans -eq 2) 'fresh empty scan succeeds without a cleanup call'
$script:scan.scanId='old/manifest'
Assert-Throws { Invoke-TaC9PersonalRecommendedCleanup -LogRoot fixture } 'invalid inventory cannot launch cleanup'
$script:scan.scanId=[guid]::NewGuid().ToString('N')
$script:scans=0
$script:scan.categories=@(foreach ($id in 'user-temp','windows-temp','delivery-optimization','crash-dumps','recycle-bin','cod26-xbox','some-future-cache','edge-cache','tac9-setup') { New-Category $id $true $true '' })
$result=Invoke-TaC9PersonalRecommendedCleanup -LogRoot fixture -XboxCompatible $true
Assert-That (($script:cleanupIds -join ',') -ceq 'edge-cache,tac9-setup' -and !$script:recycle) 'Xbox mode excludes mixed-owner or unknown deletion targets even when marked recommended'
$script:cleanupIds=@()
$script:scan.categories=@(New-Category 'recycle-bin' $true $true 'recycle')
$result=Invoke-TaC9PersonalRecommendedCleanup -LogRoot fixture -XboxCompatible $true
Assert-That ($result.Success -and !$script:cleanupIds.Count) 'Xbox mode leaves a mixed-only scan untouched'

# A mislabeled catalog entry must not remove an Xbox package, including its provisioned copy.
$protectedNames=@('Microsoft.XboxGamingOverlay','Microsoft.GamingApp','Microsoft.GamingServices','Microsoft.GameInput',
    'Microsoft.MicrosoftSolitaireCollection','MicrosoftCorporationII.MicrosoftFamily','Microsoft.SmartGlass')
$script:GamingAppList=@(New-App 'Broad recommendation' (@($protectedNames)+'Test.Good'))
$script:installed=@{}; $script:provisioned=@{}; $script:bundles=@{}
foreach($name in @($protectedNames)+'Test.Good'){ $script:installed[$name]=1; $script:provisioned[$name]=1 }
$script:writes.Clear()
$outcome=Invoke-TaC9PremiumPersonalDebloat -XboxCompatible $true
Assert-That ($outcome.success -and $script:writes.Count -eq 1 -and $script:writes[0] -ceq 'Test.Good') 'Xbox mode resolves each package identity while unrelated removals still run'
foreach ($name in $protectedNames) {
    Assert-That ($script:installed.ContainsKey($name) -and $script:provisioned.ContainsKey($name)) ('Xbox mode preserves installed and provisioned '+$name)
}
$outcome=Invoke-TaC9PremiumPersonalDebloat -XboxCompatible $false
Assert-That ($outcome.success -and 'Microsoft.MicrosoftSolitaireCollection' -in $outcome.removedNames) 'regular preset still removes selected Solitaire'
Write-Output ("Personal Settings Recommended Debloat and Cleanup passed ({0} assertions)." -f $script:checks)
