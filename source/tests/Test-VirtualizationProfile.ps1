[CmdletBinding()]
param([switch]$SecurityFixtureOnly)
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'Test-ReviewedPersonalSettings.ps1') -FixtureDefinitionsOnly
$script:loader='{11111111-2222-3333-4444-555555555555}'
$script:workerMode=$false
$script:securityManaged=$false
$script:securityLocked=$false
$script:securityEncrypted=$false
$script:securityUnreadable=$false
$script:firmwareOn=$true
$script:driverCompatible=$true
$script:boot=@{}
function Reset-Security {
    $script:securityManaged=$false;$script:securityLocked=$false;$script:securityEncrypted=$false;$script:securityUnreadable=$false
    $script:firmwareOn=$true;$script:driverCompatible=$true;$script:failSecurityName=''
    $script:boot=@{hypervisorlaunchtype=[pscustomobject]@{Exists=$false;Value=$null};vsmlaunchtype=[pscustomobject]@{Exists=$true;Value=1}}
    $script:bootInitial=Copy-Object $script:boot
    foreach($d in Get-TaC9VbsDefinitions){
        if($d.Id -in @('vbs','hvci','policyVbs','policyHvci','platform','policyPlatform')){
            $value=if($d.Id -in @('platform','policyPlatform')){3}elseif($d.Id -eq 'policyHvci'){2}else{1}
            $script:registry[$d.Path+'|'+$d.Name]=[pscustomobject]@{Exists=$true;Kind='DWord';Value=$value}
        }
    }
    $script:initialRegistry=Copy-Object $script:registry
}
function Get-TaC9VcRegistry {
    param($Path,$Name)
    $state=Get-TaC9RpsRegistry $Path $Name
    $state|Add-Member NoteProperty Known $true -Force
    $state
}
function Set-TaC9VcRegistry {
    param($Path,$Name,$State)
    if($script:workerMode){Assert-SnapshotBeforeMutation}
    if($script:failSecurityName -eq $Name){throw 'Injected security write failure.'}
    if($State.Exists){$script:registry[$Path+'|'+$Name]=[pscustomobject]@{Exists=$true;Kind=$State.Kind;Value=[int]$State.Value}}
    else{$script:registry.Remove($Path+'|'+$Name)}
    $script:events.Add('SecurityRegistry:'+$Name)
}
function Get-TaC9VbsBoot {
    [pscustomobject]@{Known=$true;Identifier=$script:loader;Elements=(Copy-Object $script:boot)}
}
function Invoke-TaC9VcProcess {
    param($FilePath,$Arguments,$TimeoutSeconds)
    if($script:workerMode){Assert-SnapshotBeforeMutation}
    if([IO.Path]::GetFileName($FilePath) -eq 'bcdedit.exe'){
        if($Arguments -match '^/set (\{[a-f0-9-]+\}) (hypervisorlaunchtype|vsmlaunchtype) (Auto|Off)$'){
            Assert-That ($Matches[1] -eq $script:loader) 'only the current OS loader changes'
            $script:boot[$Matches[2]]=[pscustomobject]@{Exists=$true;Value=$(if($Matches[3] -eq 'Auto'){1}else{0})}
        }elseif($Arguments -match '^/deletevalue (\{[a-f0-9-]+\}) (hypervisorlaunchtype|vsmlaunchtype)$'){
            Assert-That ($Matches[1] -eq $script:loader) 'absent-value restoration uses the current OS loader'
            $script:boot[$Matches[2]]=[pscustomobject]@{Exists=$false;Value=$null}
        }else{throw 'OUT OF SCOPE BOOT WRITE'}
    }elseif([IO.Path]::GetFileName($FilePath) -eq 'sc.exe'){
        if($Arguments -notmatch '^config ([a-zA-Z]+) start= (auto|demand|disabled)$'){throw 'OUT OF SCOPE SERVICE WRITE'}
        Assert-That ($Matches[1] -in @(Get-TaC9VbsServiceNames)) 'only virtualization service startups change'
        $script:registry['HKLM:\SYSTEM\CurrentControlSet\Services\'+$Matches[1]+'|Start'].Value=@{auto=2;demand=3;disabled=4}[$Matches[2]]
    }else{throw 'HOST PROCESS BLOCKED'}
    $script:events.Add('SecurityNative:'+$Arguments)
    [pscustomobject]@{ExitCode=0;Output='';Error=''}
}
function Get-TaC9VbsContext {
    $raw=New-TaC9VcRawState
    $raw.Platform=[pscustomobject]@{Known=$true;Client=$true;Architecture='AMD64';Build=26100}
    $raw.Pending=[pscustomobject]@{Known=$true;Required=$false}
    $raw.Cpu=[pscustomobject]@{Known=$true;VirtualizationFirmware=$script:firmwareOn;Slat=$true}
    $raw.Firmware=[pscustomobject]@{Known=$true;Uefi=$true;SecureBootKnown=$true;SecureBoot=$script:firmwareOn}
    $raw.Tpm=[pscustomobject]@{Known=$true;Present=$true;Ready=$true;Version2=$true}
    $raw.Components=[pscustomobject]@{Known=$true;Present=$true}
    $raw.DeviceGuard=[pscustomobject]@{Known=$true;VbsStatus=0;Configured=@();Running=@()}
    $raw.Compatibility=[pscustomobject]@{Known=$true;ConflictCount=$(if($script:driverCompatible){0}else{1})}
    $raw.BitLocker=[pscustomobject]@{Known=$true;ProtectionOn=$script:securityEncrypted}
    foreach($d in Get-TaC9VcRegistryDefinitions){$raw.Registry[$d.Id]=Get-TaC9VcRegistry $d.Path $d.Name}
    $raw.Registry.bootId=[pscustomobject]@{Known=$true;Exists=$true;Kind='DWord';Value=42}
    if($script:securityLocked){$raw.Registry.hvciLock=[pscustomobject]@{Known=$true;Exists=$true;Kind='DWord';Value=1}}
    if($script:securityUnreadable){$raw.Registry.mandatory.Known=$false}
    [pscustomobject]@{Raw=$raw;Management=[pscustomobject]@{Known=$true;Managed=$script:securityManaged};Boot=(Get-TaC9VbsBoot)}
}
function Get-TaC9VcRawState { throw 'HOST READ BLOCKED: no real Windows security reader in these fixtures.' }
function Invoke-TaC9VcReadScript { throw 'HOST PROCESS BLOCKED: read-only child scripts must be mocked.' }

if ($SecurityFixtureOnly) { return }
Initialize-Fixture 'security-plan'
Reset-Security
foreach($mode in @('Disable','Enable')){
    $plan=New-TaC9VbsPlan $mode -IncludeServices
    Assert-TaC9VbsPlan (Copy-Object $plan)
    $null=Set-TaC9VbsPlan $plan
    foreach($name in @('hypervisorlaunchtype','vsmlaunchtype')){Assert-That ($script:boot[$name].Value -eq $(if($mode -eq 'Enable'){1}else{0})) ('boot setting matches '+$mode)}
    foreach($op in $plan.Registry){Assert-That ((Get-TaC9VcRegistry $op.Path $op.Name).Value -eq $op.After.Value) ('registry readback matches '+$op.Id)}
    $null=Set-TaC9VbsPlan $plan $true
    Assert-RestoredRegistry
    Assert-That ((Get-NormalizedJson $script:boot) -eq (Get-NormalizedJson $script:bootInitial)) 'exact absent and explicit boot settings restored'
}
$plan=New-TaC9VbsPlan Enable
Assert-That (@($plan.Registry|Where-Object {$_.Id -in @('platform','policyPlatform') -and $_.After.Value -eq 3}).Count -eq 2) 'stronger DMA requirements preserved'
foreach($field in @('Mode','BootIdentifier','RegistryPath','RegistryName','Target','BootName','BootValue','Duplicate','Service')){
    $bad=Copy-Object $plan
    switch($field){
        'Mode' {$bad.Mode='Other'}
        'BootIdentifier' {$bad.BootIdentifier='{bootmgr}'}
        'RegistryPath' {$bad.Registry[0].Path='HKLM:\SOFTWARE\Unrelated'}
        'RegistryName' {$bad.Registry[0].Name='Locked'}
        'Target' {$bad.Registry[0].After.Value=0}
        'BootName' {$bad.Boot[0].Name='testsigning'}
        'BootValue' {$bad.Boot[0].After.Value=2}
        'Duplicate' {$bad.Registry[1]=$bad.Registry[0]}
        'Service' {$bad.Services=@([pscustomobject]@{Name='vgk';Target=3;Before=[pscustomobject]@{Known=$true;Exists=$true;Kind='DWord';Value=3}})}
    }
    Assert-Throws {Assert-TaC9VbsPlan $bad} ('tampered scope rejected: '+$field)
}
foreach($flag in @('securityManaged','securityLocked','securityEncrypted','securityUnreadable')){
    Set-Variable -Name $flag -Value $true -Scope Script
    $count=$script:events.Count
    foreach($mode in @('Disable','Enable')){Assert-Throws {New-TaC9VbsPlan $mode} ('blocked safely: '+$flag+' / '+$mode)}
    Assert-That ($script:events.Count -eq $count) 'refusal happens before mutation'
    Set-Variable -Name $flag -Value $false -Scope Script
}
$script:firmwareOn=$false
Assert-Throws {New-TaC9VbsPlan Enable} 'enable blocked with BIOS prerequisites off'
Assert-TaC9VbsPlan (New-TaC9VbsPlan Disable)
$script:firmwareOn=$true;$script:driverCompatible=$false
Assert-Throws {New-TaC9VbsPlan Enable} 'enable blocked with incompatible driver evidence'
$script:driverCompatible=$true
$plan=New-TaC9VbsPlan Disable
$script:loader='{aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee}'
Assert-Throws {Set-TaC9VbsPlan $plan} 'loader identity change rejects mutation'
$script:loader='{11111111-2222-3333-4444-555555555555}'

foreach($valorant in @($false,$true)){
    Initialize-Fixture ('security-worker-'+$valorant) $valorant
    Reset-Security
    $script:workerMode=$true
    $result=Invoke-TaC9RpsWorker $script:configuration
    Assert-That ($result.ExitCode -eq 0) ('personal worker succeeds: '+($result.Failures -join '; '))
    $snapshot=Read-TaC9RpsSnapshot $result.SnapshotPath $script:caseRoot
    $ops=@($snapshot.Operations|Where-Object Type -eq 'Virtualization')
    Assert-That ($ops.Count -eq 0) 'neither answer creates the old policy-writing operation'
    Assert-That ((Get-NormalizedJson $script:boot) -eq (Get-NormalizedJson $script:bootInitial)) 'neither answer can invoke the legacy No boot writer'
    if(!$valorant){
        $bad=Copy-Object $snapshot
        $legacy=[pscustomobject]@{Id='virtualization-off';Type='Virtualization';Plan=(New-TaC9VbsPlan Disable)}
        $bad.Operations+=@($legacy)
        Assert-TaC9RpsSnapshot $bad $result.SnapshotPath $script:caseRoot
        Assert-Throws {Assert-TaC9RpsSnapshot $bad $result.SnapshotPath $script:caseRoot -ForApply} 'legacy operation is restore-only'
        Assert-Throws {Invoke-TaC9RpsOperation $legacy '' $false} 'legacy operation cannot be applied through dispatcher'
        $bad.ValorantCompatible=$true
        Assert-Throws {Assert-TaC9RpsSnapshot $bad $result.SnapshotPath $script:caseRoot} 'restoring a disabling operation cannot be spoofed as a Valorant profile'
    }
    $restore=Copy-Object $script:configuration;$restore.Mode='Restore';$restore|Add-Member NoteProperty SnapshotPath $result.SnapshotPath
    $restored=Invoke-TaC9RpsWorker $restore
    Assert-That ($restored.ExitCode -eq 0) ('worker restore succeeds: '+($restored.Failures -join '; '))
    Assert-RestoredRegistry
    Assert-That ((Get-NormalizedJson $script:boot) -eq (Get-NormalizedJson $script:bootInitial)) 'worker restores original boot values'
    $script:workerMode=$false
}
# Mocked local choices. No legacy payload is consent for a new Windows change.
foreach ($case in 'no','yes','locked','policy','managed','encrypted','missing','partial') {
    $yes=$case -eq 'yes'
    Initialize-Fixture ('local-virtualization-'+$case) $yes
    Reset-Security
    $script:configuration|Add-Member NoteProperty WindowsVirtualizationOff (!$yes) -Force
    if ($case -ne 'policy') {
        foreach ($d in Get-TaC9VbsDefinitions | Where-Object Id -in @('policyVbs','policyHvci')) { $script:registry.Remove($d.Path+'|'+$d.Name) }
    }
    if ($case -eq 'missing') {
        foreach ($d in Get-TaC9VbsDefinitions | Where-Object Id -in @('vbs','hvci')) { $script:registry.Remove($d.Path+'|'+$d.Name) }
    }
    $script:initialRegistry=Copy-Object $script:registry
    $script:securityLocked=$case -eq 'locked'
    $script:securityManaged=$case -eq 'managed'
    $script:securityEncrypted=$case -eq 'encrypted'
    if ($case -eq 'partial') { $script:failSecurityName='Enabled' }
    $script:workerMode=$true
    $result=Invoke-TaC9RpsWorker $script:configuration
    $snapshot=Read-TaC9RpsSnapshot $result.SnapshotPath $script:caseRoot
    $local=@($snapshot.Operations | Where-Object Type -eq 'PersonalVirtualization')
    $applicable=$case -in 'no','missing','partial'
    Assert-That ($local.Count -eq [int]$applicable) ('scope: '+$case+' '+($result.Warnings -join ', '))
    Assert-That (($result.ExitCode -eq 0) -eq ($case -ne 'partial')) ('apply: '+$case+' '+($result.Failures -join ', '))
    if ($applicable) {
        $bad=Copy-Object $snapshot
        $bad.WindowsVirtualizationOff=$false
        Assert-Throws {Assert-TaC9RpsSnapshot $bad $result.SnapshotPath $script:caseRoot -ForApply} 'No must be explicit'
        if ($case -eq 'partial') {
            Assert-That (($result.Failures -join ' ') -match 'original Windows virtualization settings were restored') 'partial write triggers local recovery'
            foreach ($d in Get-TaC9VbsDefinitions | Where-Object Id -in @('vbs','hvci')) {
                Assert-That ((Get-TaC9VcRegistry $d.Path $d.Name).Value -eq 1) 'a failed write rolls the previous local changes back before leaving'
            }
        } else {
            Assert-That ($result.RestartRequired -and $script:boot.hypervisorlaunchtype.Exists -and $script:boot.hypervisorlaunchtype.Value -eq 0) 'only the current hypervisor launch option is set to off'
            foreach ($d in Get-TaC9VbsDefinitions | Where-Object Id -in @('vbs','hvci')) {
                $saved=Get-TaC9VcRegistry $d.Path $d.Name
                Assert-That ($saved.Exists -and $saved.Value -eq 0) ('local off: '+$d.Id)
            }
        }
        foreach ($d in Get-TaC9VbsDefinitions | Where-Object Id -in @('policyVbs','policyHvci')) {
            Assert-That (!(Get-TaC9VcRegistry $d.Path $d.Name).Exists) 'no Windows policy created'
        }
    } else {
        Assert-That (!$script:boot.hypervisorlaunchtype.Exists) ('no boot changes: '+$case)
        if (!$yes) { Assert-That (@($result.Warnings|Where-Object {$_ -like 'Windows virtualization and Memory Integrity unchanged.*'}).Count -eq 1) ('explained skip: '+$case) }
    }
    Assert-That ($script:boot.vsmlaunchtype.Value -eq 1) 'preserve VSM entry'
    $script:failSecurityName=''
    $restore=Copy-Object $script:configuration
    $restore.Mode='Restore'
    $restore|Add-Member NoteProperty SnapshotPath $result.SnapshotPath
    $restored=Invoke-TaC9RpsWorker $restore
    Assert-That ($restored.ExitCode -eq 0) ('restore: '+$case+' '+($restored.Failures -join ', '))
    Assert-RestoredRegistry
    Assert-That (!$script:boot.hypervisorlaunchtype.Exists) 'restore original inherited boot setting'
    $script:workerMode=$false
}
Initialize-Fixture 'security-partial-worker'
Reset-Security
$script:workerMode=$true;$script:failSecurityName='HypervisorEnforcedCodeIntegrity'
$result=Invoke-TaC9RpsWorker $script:configuration
Assert-That ($result.ExitCode -eq 0) 'an older configuration cannot change Memory Integrity'
$script:failSecurityName=''
$restore=Copy-Object $script:configuration;$restore.Mode='Restore';$restore|Add-Member NoteProperty SnapshotPath $result.SnapshotPath
$restored=Invoke-TaC9RpsWorker $restore
Assert-That ($restored.ExitCode -eq 0) 'legacy restore preserves Memory Integrity'
Assert-RestoredRegistry
$script:workerMode=$false
Initialize-Fixture 'security-locked-worker'
Reset-Security
$script:securityLocked=$true
$result=Invoke-TaC9RpsWorker $script:configuration
Assert-That ($result.ExitCode -eq 0 -and @($result.Warnings|Where-Object {$_ -like 'Virtualization off:*'}).Count -eq 0) 'legacy payload leaves locked machines alone'
foreach($name in Get-TaC9VbsServiceNames){Assert-That ((Get-TaC9RpsRegistry "HKLM:\SYSTEM\CurrentControlSet\Services\$name" 'Start').Value -eq $script:initialRegistry.PSObject.Properties["HKLM:\SYSTEM\CurrentControlSet\Services\$name|Start"].Value.Value) 'Hyper-V services remain unchanged when security guard blocks the profile'}

$tokens=$null;$errors=$null
$sourcePath=Join-Path $projectRoot 'src\PremiumVirtualizationControl.ps1'
$ast=[Management.Automation.Language.Parser]::ParseFile($sourcePath,[ref]$tokens,[ref]$errors)
Assert-That (@($errors).Count -eq 0) 'security controller parses in Windows PowerShell 5.1'
Assert-That (@($ast.EndBlock.Statements|Where-Object {$_ -isnot [Management.Automation.Language.FunctionDefinitionAst]}).Count -eq 0) 'loading security controller executes no top-level Windows action'
$bootReader=$ast.Find({param($n)$n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq 'Get-TaC9VbsBoot'},$true)
Assert-That ($bootReader.Extent.Text.Contains("@('vsmlaunchtype',[uint32]0x25000142)")) 'VSM uses its actual BCD element, not the hypervisor debugger type'
$report=Get-TaC9VbsReport
Assert-That (-not $report.GameLaunchVerified -and -not $report.Running) 'configured state never claims protection running or game launch verified'
Initialize-Fixture 'security-toolbox-profile'
Reset-Security
function Assert-TaC9VcAdmin {}
function Get-TaC9VcIdentity {[pscustomobject]@{machineGuid='fixture-windows-guid';windowsDirectory='C:\WINDOWS'}}
function Get-TaC9VbsBackupRoot {param($Owner);$root=Join-Path $script:caseRoot $Owner;[IO.Directory]::CreateDirectory($root)|Out-Null;$root}
$ready=Invoke-TaC9VbsProfile -Mode Enable
Assert-That ($ready.Verified -and $ready.RestartRequired) 'Toolbox enable requests a restart rather than claiming a running result'
$status=Invoke-TaC9VbsProfile -Mode Check
Assert-That ($status.Configured -and -not $status.Running -and -not $status.GameLaunchVerified) 'Toolbox recheck distinguishes configured values from runtime protection'
$restored=Invoke-TaC9VbsProfile -Mode Restore
Assert-That ($restored.Verified -and $restored.RestartRequired) 'Toolbox standalone backup restore succeeds'
Assert-RestoredRegistry
Assert-That ((Get-NormalizedJson $script:boot) -eq (Get-NormalizedJson $script:bootInitial)) 'standalone backup restores exact boot state'
$folder=Get-ChildItem -LiteralPath (Join-Path $script:caseRoot 'Toolbox') -Directory|Select-Object -First 1
$file=Join-Path $folder.FullName 'snapshot.json'
$record=Read-TaC9VcEnvelope $file
$record.Identity.machineGuid='different-windows-guid'
Write-TaC9VcAtomic $file $record
Assert-Throws {Invoke-TaC9VbsProfile -Mode Restore} 'standalone restore rejects a different Windows installation'
[pscustomobject]@{Passed=$true;Checks=$script:checks;HostSettingsChanged=$false;FirmwareChanged=$false;OfflineMocked=$true}|ConvertTo-Json
