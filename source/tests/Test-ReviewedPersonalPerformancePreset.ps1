[CmdletBinding()]
param()
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'Test-ReviewedPersonalSettings.ps1') -FixtureDefinitionsOnly
${function:Get-TaC9RpsNagle}=$originalNagleReader
$targets=@{ SystemResponsiveness=10; QueuedPresentLimit=1; IoLatencyCap=0; Win32PrioritySeparation=42 }
foreach ($valorant in @($false,$true)) {
    Initialize-Fixture ('performance-' + $valorant) $valorant
    $script:registry['HKLM:\SYSTEM\CurrentControlSet\Control\PriorityControl|Win32PrioritySeparation']=[pscustomobject]@{ Exists=$true; Kind='DWord'; Value=38 }
    $path=Get-TaC9RpsNaglePath $script:adapterGuid
    $script:registry[$path+'|TcpAckFrequency']=[pscustomobject]@{ Exists=$true; Kind='String'; Value='2' }
    $script:initialRegistry=Copy-Object $script:registry
    $result=Invoke-TaC9RpsWorker $script:configuration
    Assert-That ($result.ExitCode -eq 0) ('apply succeeds: '+($result.Failures -join '; '))
    $snapshot=Read-TaC9RpsSnapshot $result.SnapshotPath $script:caseRoot
    foreach ($name in $targets.Keys) {
        $op=@($snapshot.Operations | Where-Object { $_.Type -eq 'Registry' -and $_.Name -eq $name })
        Assert-That ($op.Count -eq 1) ('exactly one preset target: '+$name)
        $current=Get-TaC9RpsRegistry $op[0].Path $name
        Assert-That ($current.Kind -eq 'DWord' -and [int]$current.Value -eq $targets[$name]) ('requested value applied: '+$name)
    }
    $nagle=@($snapshot.Operations | Where-Object Type -eq 'Nagle')
    Assert-That ($nagle.Count -eq 2) 'two narrow physical-interface buffering values'
    foreach ($op in $nagle) {
        $current=Get-TaC9RpsRegistry $op.Path $op.Name
        Assert-That ($op.Guid -eq $script:adapterGuid -and $current.Kind -eq 'DWord' -and $current.Value -eq 1) 'physical adapter DWORD verified'
    }
    Assert-That (@($script:events | Where-Object { $_ -match [regex]::Escape($script:virtualGuid) }).Count -eq 0) 'virtual network adapter untouched'
    foreach ($field in @('Guid','Path','Name','Id','After')) {
        $bad=Copy-Object $nagle[0]
        switch ($field) {
            'Guid' { $bad.Guid='not-a-guid' }
            'Path' { $bad.Path='HKLM:\SOFTWARE\Unrelated' }
            'Name' { $bad.Name='OtherValue' }
            'Id' { $bad.Id='different-identity' }
            'After' { $bad.After.Value=0 }
        }
        Assert-Throws { Assert-TaC9RpsNagle $bad } ('tampered adapter operation rejected: '+$field)
    }
    $restore=Copy-Object $script:configuration
    $restore.Mode='Restore'; $restore|Add-Member NoteProperty SnapshotPath $result.SnapshotPath
    $restored=Invoke-TaC9RpsWorker $restore
    Assert-That ($restored.ExitCode -eq 0 -and $restored.Status -eq 'RestorePendingRestart') 'restore accurately requires network restart'
    Assert-RestoredRegistry
}
Initialize-Fixture 'performance-partial-failure'
$script:failRegistryName='TCPNoDelay'
$result=Invoke-TaC9RpsWorker $script:configuration
Assert-That ($result.ExitCode -eq 1) 'partial buffering write failure is not reported as success'
$script:failRegistryName=''
$restore=Copy-Object $script:configuration
$restore.Mode='Restore'; $restore|Add-Member NoteProperty SnapshotPath $result.SnapshotPath
$restored=Invoke-TaC9RpsWorker $restore
Assert-That ($restored.ExitCode -eq 0) 'journal restores attempted partial writes'
Assert-RestoredRegistry
function Get-NetAdapter { param([switch]$Physical,$ErrorAction); return @() }
Assert-That (@(Get-TaC9RpsNagle).Count -eq 0) 'no adapter creates no phantom interface'
Assert-Throws { Get-TaC9RpsNaglePath ([guid]::Empty.ToString()) } 'empty adapter identity rejected'
[pscustomobject]@{ Passed=$true; Checks=$script:checks; HostSettingsChanged=$false } | ConvertTo-Json
