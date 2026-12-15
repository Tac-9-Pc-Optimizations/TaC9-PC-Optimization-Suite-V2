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
Assert-That (@($catalog.items).Count -eq 34) '34 individually reversible entries'
Assert-That (@($catalog.items.id | Sort-Object -Unique).Count -eq $catalog.items.Count) 'unique IDs'
foreach ($definition in Get-TaC9RpsTweakDefinitions (Get-TaC9RpsPlatform)) {
    $row=$catalog.items | Where-Object id -ceq $definition.id
    foreach ($target in $definition.targets) {
        $display=$target.path + '\' + $target.name
        if ($target.after.Exists) {
            $display+='  [' + $target.after.Kind + ']' + [Environment]::NewLine + '  Apply -> ' + $target.after.Value
        } else {
            $display+=[Environment]::NewLine + '  Apply -> Remove this value'
        }
        $defaultDisplay=if ($target.reset.Exists) { [string]$target.reset.Value + ' (' + $target.reset.Kind + ')' } else { 'Remove this value' }
        $display+=[Environment]::NewLine + '  Reset to default -> ' + $defaultDisplay
        Assert-That ($row.registryValues.Contains($display)) ('registry disclosure matches ' + $definition.id + '/' + $target.name)
    }
}
Assert-That ($script:mutationCount -eq 0) 'catalog does not mutate settings'
Assert-That ($catalog.items.id -notcontains 'disableaidataanalysis') 'Recall history is not independently reversible'
Assert-That (-not (Find-Row 'disableaifeatures').available) 'unsupported Notepad remains unavailable'
Assert-Throws { Invoke-TaC9RpsTweak 'disableaifeatures' Apply } 'unsupported changes declined natively'
Assert-Throws { Invoke-TaC9RpsTweak 'HKLM:\arbitrary' Apply } 'unknown ID rejected'
$beforeReset=$script:mutationCount
Assert-That (-not (Find-Row 'disableaifeatures').canReset) 'unsupported app has no reset'
Assert-Throws { Invoke-TaC9RpsTweak 'disableaifeatures' Reset } 'unsupported reset rejected'
Assert-Throws { Invoke-TaC9RpsTweak 'HKLM:\arbitrary' Reset } 'reset rejects caller-supplied target'
Assert-That ($script:mutationCount -eq $beforeReset) 'invalid resets have no side effects'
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
$beforeReset=$script:mutationCount
Assert-Throws { Invoke-TaC9RpsTweak 'game-mode' Reset } 'tampered receipt rejected before reset'
Assert-That ($script:mutationCount -eq $beforeReset) 'tampered receipt caused zero writes'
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
# Home and Enterprise use different Widgets settings. Exercise both supported paths.
$script:platform.Build=26100
$script:braveVersion=[version]'1.83'
$script:notepadVersion=[version]'11.2503.16.0'
$covered=@{}
foreach ($edition in @('Enterprise','Core')) {
    $script:platform.Edition=$edition
    $catalog=Get-TaC9RpsTweakCatalog
    foreach ($definition in Get-TaC9RpsTweakDefinitions (Get-TaC9RpsPlatform)) {
        $row=$catalog.items | Where-Object id -ceq $definition.id
        if (-not $row.available -or $covered.ContainsKey($definition.id)) { continue }
        foreach ($target in $definition.targets) {
            $key=$target.path + '|' + $target.name
            if ($target.after.Exists) { $script:registry[$key]=Copy-Object $target.after }
            else { $script:registry.Remove($key) }
        }
        $beforeRepeat=$script:mutationCount
        $result=Invoke-TaC9RpsTweak $definition.id Apply
        $validStates=if ($definition.category -eq 'Display defaults') { @('Applied','Windows default') } else { @('Applied') }
        Assert-That ($result.success -and $result.state -in $validStates -and -not $result.canUndo -and -not $result.restartRequired) ('already matching without a backup: ' + $definition.id)
        Assert-That ($script:mutationCount -eq $beforeRepeat -and -not $script:registry.ContainsKey($backupPath + '|' + $definition.id)) ('reapply preserves a pre-existing match: ' + $definition.id)
        $covered[$definition.id]=$true
    }
}
Assert-That ($covered.Count -eq $catalog.items.Count) 'matching reapply verified for every Individual Tweak'

# The menu can still display Applied when another program changes a registry value.
$row=Find-Row 'game-mode'
Assert-That ($row.state -eq 'Applied' -and -not $row.canUndo) 'rendered Applied before external change'
$script:registry["$path|AllowAutoGameMode"]=[pscustomobject]@{ Exists=$true; Kind='String'; Value='external' }
$result=Invoke-TaC9RpsTweak 'game-mode' Apply
Assert-That ($result.success -and $result.canUndo -and (Get-TaC9RpsRegistry $path AllowAutoGameMode).Value -eq 1) 'reapply reads and repairs drift since the menu was rendered'
$originalBackup=$script:registry["$backupPath|game-mode"].Value
$beforeRepeat=$script:mutationCount
$result=Invoke-TaC9RpsTweak 'game-mode' Apply
Assert-That ($result.canUndo -and $script:mutationCount -eq $beforeRepeat -and $script:registry["$backupPath|game-mode"].Value -ceq $originalBackup) 'matching reapply retains the exact original backup without a write'
$script:registry["$path|AllowAutoGameMode"]=[pscustomobject]@{ Exists=$true; Kind='DWord'; Value=0 }
$null=Invoke-TaC9RpsTweak 'game-mode' Apply
$null=Invoke-TaC9RpsTweak 'game-mode' Undo
$original=Get-TaC9RpsRegistry $path AllowAutoGameMode
Assert-That ($original.Kind -ceq 'String' -and $original.Value -ceq 'external') 'restore uses the first live original across repeated applications and external changes'

# Exercise changing and already-default resets, using distinct custom originals so
# that restoring a saved preference cannot accidentally pass as resetting to default.
$resetCoverage=@{}
$fixtureOriginal=[pscustomobject]@{Exists=$true; Kind='String'; Value='pre-TaC9 custom value'}
foreach ($edition in @('Enterprise','Core')) {
    $script:platform.Edition=$edition
    $catalog=Get-TaC9RpsTweakCatalog
    foreach ($definition in Get-TaC9RpsTweakDefinitions (Get-TaC9RpsPlatform)) {
        $id=$definition.id
        $row=$catalog.items | Where-Object id -ceq $id
        Assert-That ($row.available -eq $row.canReset) ('reset follows native support for ' + $id)
        if (-not $row.available -or $resetCoverage.ContainsKey($id)) { continue }
        foreach ($target in $definition.targets) {
            Assert-That ($null -ne $target.reset -and $null -ne $target.reset.PSObject.Properties['Exists']) ('explicit reset state for ' + $target.name)
            if ($target.name -in @('HiberbootEnabled','SystemResponsiveness')) {
                $expectedDefault=if ($target.name -eq 'HiberbootEnabled') {1} else {20}
                Assert-That ($target.reset.Exists -and $target.reset.Kind -eq 'DWord' -and $target.reset.Value -eq $expectedDefault) ('restore built-in numeric value for ' + $target.name)
                $sourceLine="New-ItemProperty -LiteralPath '" + $target.path + "' -Name '" + $target.name + "' -Value " + $expectedDefault + ' -PropertyType DWord -Force'
            } else {
                Assert-That (-not $target.reset.Exists) ('release the named override for ' + $target.name)
                $sourceLine="Remove-ItemProperty -LiteralPath '" + $target.path + "' -Name '" + $target.name + "'"
            }
            Assert-That ($row.resetSource.Contains($sourceLine) -and $row.resetSource -notmatch 'Set-TaC9RpsRegistry') ('reset source shows only the Windows command for ' + $target.name)
            $script:registry[$target.path+'|'+$target.name]=Copy-Object $fixtureOriginal
            $script:registry[$target.path+'|FixtureUnrelatedSibling']=Copy-Object $fixtureOriginal
        }
        $script:registry.Remove($backupPath+'|'+$id)
        $result=Invoke-TaC9RpsTweak $id Reset
        Assert-That ($result.success -and $result.state -eq 'Windows default' -and $result.canUndo) ('reset with no earlier backup: ' + $id)
        foreach ($target in $definition.targets) {
            Assert-That (Test-TaC9RpsTweakStateEqual (Get-TaC9RpsRegistry $target.path $target.name) $target.reset) ('verified reset value: ' + $target.name)
            Assert-That (Test-TaC9RpsTweakStateEqual (Get-TaC9RpsRegistry $target.path FixtureUnrelatedSibling) $fixtureOriginal) ('preserve same-key sibling: ' + $id)
        }
        $beforeReset=$script:mutationCount
        $result=Invoke-TaC9RpsTweak $id Reset
        Assert-That ($result.success -and -not $result.restartRequired -and $script:mutationCount -eq $beforeReset) ('repeat reset performs zero writes: ' + $id)
        $null=Invoke-TaC9RpsTweak $id Undo
        foreach ($target in $definition.targets) {
            Assert-That (Test-TaC9RpsTweakStateEqual (Get-TaC9RpsRegistry $target.path $target.name) $fixtureOriginal) ('reset captured original type and data: ' + $target.name)
            if ($target.reset.Exists) { $script:registry[$target.path+'|'+$target.name]=Copy-Object $target.reset }
            else { $script:registry.Remove($target.path+'|'+$target.name) }
        }
        $beforeReset=$script:mutationCount
        $result=Invoke-TaC9RpsTweak $id Reset
        Assert-That ($result.success -and -not $result.canUndo -and -not $result.restartRequired -and $script:mutationCount -eq $beforeReset) ('already default without a backup is read-only: ' + $id)
        $resetCoverage[$id]=$true
    }
}
Assert-That ($resetCoverage.Count -eq $catalog.items.Count) 'reset verified independently on all supported tweaks'

# Preserve a pre-existing Apply receipt through a partially interrupted, multi-value
# reset, retry, another Apply and an external change between catalog read and write.
$script:registry["$path|AllowAutoGameMode"]=Copy-Object $fixtureOriginal
$script:registry.Remove("$path|AutoGameModeEnabled")
$null=Invoke-TaC9RpsTweak 'game-mode' Apply
$script:failRegistryName='AutoGameModeEnabled'
Assert-Throws { Invoke-TaC9RpsTweak 'game-mode' Reset } 'injected failure during reset'
$script:failRegistryName=''
$row=Find-Row 'game-mode'
Assert-That ($row.state -eq 'Pending' -and $row.canUndo) 'partial reset retains recoverable original'
$null=Invoke-TaC9RpsTweak 'game-mode' Reset
$row=Find-Row 'game-mode'
Assert-That ($row.state -eq 'Windows default' -and $row.canUndo) 'default state after successful reset retry'
$script:registry["$path|AllowAutoGameMode"]=[pscustomobject]@{Exists=$true; Kind='DWord'; Value=0}
$null=Invoke-TaC9RpsTweak 'game-mode' Reset
Assert-That (-not (Get-TaC9RpsRegistry $path AllowAutoGameMode).Exists) 'reset reads current values after the catalog was rendered'
$null=Invoke-TaC9RpsTweak 'game-mode' Apply
$null=Invoke-TaC9RpsTweak 'game-mode' Undo
Assert-That (Test-TaC9RpsTweakStateEqual (Get-TaC9RpsRegistry $path AllowAutoGameMode) $fixtureOriginal) 'restore preserves the original before the first apply, reset, and drift'
Assert-That (-not (Get-TaC9RpsRegistry $path AutoGameModeEnabled).Exists) 'originally absent sibling remains absent after undo'
Write-Output ("PASS - $script:checks individual/bulk assertions")
