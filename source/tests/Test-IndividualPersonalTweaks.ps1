[CmdletBinding()]
param()
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'Test-ReviewedPersonalSettings.ps1') -FixtureDefinitionsOnly
Initialize-Fixture 'individual'
# Every Windows interface used here is mocked by the profile harness.
# Keep this test's independent process lock away from real Suite operations.
function Enter-TaC9RpsWriteLock {
    $m=[Threading.Mutex]::new($true,('Local\TaC9.Mock.PersonalTweak.' + $PID))
    return $m
}
$profileWriter=(Get-Command Set-TaC9RpsRegistry).ScriptBlock
$script:testingProfile=$false
function Set-TaC9RpsRegistry {
    param([string]$Path,[string]$Name,$State)
    if ($script:testingProfile) { & $profileWriter $Path $Name $State; return }
    $script:mutationCount++
    if ($Name -eq $script:failRegistryName) { throw 'Simulated interrupted write' }
    if ($State.Exists) { $script:registry["$Path|$Name"]=Copy-Object $State }
    else { $script:registry.Remove("$Path|$Name") }
}

function Find-Row { param([string]$Id); return (Get-TaC9RpsTweakCatalog).items | Where-Object id -ceq $Id }
$catalog=Get-TaC9RpsTweakCatalog
Assert-That (@($catalog.items).Count -eq 33) '33 individually reversible entries'
Assert-That (@($catalog.items.id | Sort-Object -Unique).Count -eq $catalog.items.Count) 'unique IDs'
Assert-That ($script:mutationCount -eq 0) 'catalog does not mutate settings'
Assert-That ($catalog.items.id -notcontains 'disableaidataanalysis') 'Recall history is not independently reversible'
Assert-That (-not (Find-Row 'disableaifeatures').available) 'unsupported Notepad remains unavailable'
Assert-Throws { Invoke-TaC9RpsTweak 'disableaifeatures' Apply } 'unsupported changes declined natively'
Assert-Throws { Invoke-TaC9RpsTweak 'HKLM:\arbitrary' Apply } 'unknown ID rejected'
$path='HKCU:\Software\Microsoft\GameBar'
$backupPath=Get-TaC9RpsTweakBackupPath
$script:registry["$path|AllowAutoGameMode"]=[pscustomobject]@{ Exists=$true; Kind='String'; Value='legacy' }
$script:failRegistryName='AutoGameModeEnabled'
Assert-Throws { Invoke-TaC9RpsTweak 'game-mode' Apply } 'injected failure'
Assert-That ((Find-Row 'game-mode').state -eq 'Pending') 'pending phase retained after a partial write'
Assert-That ((Find-Row 'game-mode').canUndo) 'partial write can be restored'
$script:failRegistryName=''
$result=Invoke-TaC9RpsTweak 'game-mode' Apply
Assert-That ($result.success -and $result.canUndo -and $result.state -eq 'Applied') 'retry succeeds'
$beforeRepeat=$script:mutationCount
$null=Invoke-TaC9RpsTweak 'game-mode' Apply
Assert-That ($beforeRepeat -eq $script:mutationCount) 'repeated apply does not replace baseline'
$script:testingProfile=$true
$bulk=Invoke-TaC9RpsWorker $script:configuration
Assert-That ($bulk.ExitCode -eq 0) 'full profile after an individual tweak'
$undoConfig=[pscustomobject]@{ Mode='Restore'; ProgressPath=''; SnapshotPath=$bulk.SnapshotPath; BackupRoot=$script:caseRoot }
$restored=Invoke-TaC9RpsWorker $undoConfig
Assert-That ($restored.ExitCode -eq 0) 'bulk restore succeeds'
$script:testingProfile=$false
Assert-That ((Find-Row 'game-mode').canUndo) 'bulk restore retains independent backup'
$tampered=($script:registry["$backupPath|game-mode"].Value | ConvertFrom-Json)
$legit=Copy-Object $script:registry["$backupPath|game-mode"]
$tampered.targets[0].path='HKLM:\random'
$script:registry["$backupPath|game-mode"].Value=($tampered | ConvertTo-Json -Depth 10 -Compress)
Assert-Throws { Invoke-TaC9RpsTweak 'game-mode' Undo } 'tampered target refused'
$script:registry["$backupPath|game-mode"]=$legit
$result=Invoke-TaC9RpsTweak 'game-mode' Restore
Assert-That (-not $result.canUndo) 'cleared verified backup'
Assert-That ((Get-TaC9RpsRegistry $path AllowAutoGameMode).Value -ceq 'legacy') 'original type and data restored'
Assert-That (-not (Get-TaC9RpsRegistry $path AutoGameModeEnabled).Exists) 'absent value removed'
$beforeRepeat=$script:mutationCount
$null=Invoke-TaC9RpsTweak 'game-mode' Undo
Assert-That ($beforeRepeat -eq $script:mutationCount) 'repeat undo is read-only'
$displayPath='HKLM:\SOFTWARE\Microsoft\Windows\Dwm'
$script:registry["$displayPath|OverlayTestMode"]=[pscustomobject]@{ Exists=$true; Kind='DWord'; Value=5 }
$result=Invoke-TaC9RpsTweak 'overlaytestmode' Apply
Assert-That ($result.restartRequired -and -not (Get-TaC9RpsRegistry $displayPath OverlayTestMode).Exists) 'display override removed'
$null=Invoke-TaC9RpsTweak 'overlaytestmode' Undo
Assert-That ((Get-TaC9RpsRegistry $displayPath OverlayTestMode).Value -eq 5) 'display override restored'
$script:registry["$path|AllowAutoGameMode"]=[pscustomobject]@{ Exists=$true; Kind='DWord'; Value=1 }
$script:registry["$path|AutoGameModeEnabled"]=[pscustomobject]@{ Exists=$true; Kind='DWord'; Value=1 }
$result=Invoke-TaC9RpsTweak 'game-mode' Apply
Assert-That (-not $result.canUndo) 'existing live match has no invented backup'
Write-Output ("PASS - $script:checks individual/bulk assertions")
