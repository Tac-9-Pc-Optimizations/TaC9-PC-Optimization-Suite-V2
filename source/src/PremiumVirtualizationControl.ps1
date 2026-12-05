# Definitions only. The caller must explicitly choose Disable, Enable, or Restore.
# Uses the existing bounded, structured Windows readers from PremiumValorantChecker.

function Get-TaC9VbsDefinitions {
    $dg='HKLM:\SYSTEM\CurrentControlSet\Control\DeviceGuard'
    $hv="$dg\Scenarios\HypervisorEnforcedCodeIntegrity"
    $policy='HKLM:\SOFTWARE\Policies\Microsoft\Windows\DeviceGuard'
    @(
        @{ Id='vbs'; Path=$dg; Name='EnableVirtualizationBasedSecurity'; On=1; Off=0 }
        @{ Id='hvci'; Path=$hv; Name='Enabled'; On=1; Off=0 }
        @{ Id='policyVbs'; Path=$policy; Name='EnableVirtualizationBasedSecurity'; On=1; Off=0 }
        @{ Id='policyHvci'; Path=$policy; Name='HypervisorEnforcedCodeIntegrity'; On=2; Off=0 }
        @{ Id='platform'; Path=$dg; Name='RequirePlatformSecurityFeatures'; On=1; Off=$null }
        @{ Id='policyPlatform'; Path=$policy; Name='RequirePlatformSecurityFeatures'; On=1; Off=$null }
        @{ Id='safeguard'; Path=$hv; Name='WasEnabledBy'; On=1; Off=$null }
        @{ Id='enabledBootId'; Path=$hv; Name='EnabledBootId'; On=$null; Off=$null }
    ) | ForEach-Object { [pscustomobject]$_ }
}

function Get-TaC9VbsServiceNames {
    @('HvHost','vmickvpexchange','vmicguestinterface','vmicshutdown','vmicheartbeat','vmicvmsession','vmicrdv','vmictimesync','vmicvss')
}

function Get-TaC9VbsManagement {
    # The outer deadline includes starting Windows PowerShell and loading CIM.
    # Keep the management query itself bounded and request only the required field.
    try {
        Invoke-TaC9VcReadScript -TimeoutSeconds 60 -Script @'
$pc=Get-CimInstance Win32_ComputerSystem -Property PartOfDomain -OperationTimeoutSec 10 -ErrorAction Stop
if($null -eq $pc -or $pc.PartOfDomain -isnot [bool]){throw 'Cannot verify management status.'}
$aad='HKLM:\SYSTEM\CurrentControlSet\Control\CloudDomainJoin\JoinInfo'
$joined=(Test-Path -LiteralPath $aad -ErrorAction Stop) -and @(Get-ChildItem -LiteralPath $aad -ErrorAction Stop).Count -gt 0
$enrolled=$false
$root='HKLM:\SOFTWARE\Microsoft\Enrollments'
if(Test-Path -LiteralPath $root -ErrorAction Stop){
 foreach($key in Get-ChildItem -LiteralPath $root -ErrorAction Stop){
  try{if($key.GetValue('DiscoveryServiceFullURL') -or $key.GetValue('EnrollmentServiceFullURL')){$enrolled=$true}}
  finally{$key.Close()}
 }
}
@{Known=$true;Managed=([bool]$pc.PartOfDomain -or $joined -or $enrolled)}|ConvertTo-Json -Compress
'@
    } catch {
        throw ('Windows domain and MDM enrollment status could not be confirmed: '+$_.Exception.Message)
    }
}

function Get-TaC9VbsEncryption {
    # Same read-only native status layout used by the verified NVMe preparation tool.
    # Compiling the native status reader in a new PowerShell process can take over 25 seconds.
    Invoke-TaC9VcReadScript -TimeoutSeconds 60 -Script @'
if(-not [Environment]::Is64BitProcess -or -not(Test-Path -LiteralPath (Join-Path ([Environment]::SystemDirectory) 'fveapi.dll'))){throw 'Native encryption status is unavailable.'}
Add-Type @"
using System;
using System.Runtime.InteropServices;
namespace TaC9VbsEncryption {
 [StructLayout(LayoutKind.Sequential)] public struct Status {
  public uint Size; public uint Version; public uint Flags;
  public double ConversionPercent; public long ConversionStatus;
 }
 public static class Native {
  [DefaultDllImportSearchPaths(DllImportSearchPath.System32)]
  [DllImport("fveapi.dll",CharSet=CharSet.Unicode,ExactSpelling=true)]
  public static extern int FveGetStatusW(string volume,ref Status status);
 }
}
"@
$s=New-Object TaC9VbsEncryption.Status
$s.Size=[Runtime.InteropServices.Marshal]::SizeOf($s);$s.Version=1
$result=[TaC9VbsEncryption.Native]::FveGetStatusW(('\\.\'+$env:SystemDrive),[ref]$s)
$decrypted=$result -eq 0 -and $s.Size -eq 32 -and $s.Version -eq 1 -and $s.Flags -in @(4,0x4004) -and $s.ConversionPercent -eq 0 -and $s.ConversionStatus -eq 0
@{Known=$decrypted;ProtectionOn=(-not $decrypted)}|ConvertTo-Json -Compress
'@
}

function Get-TaC9VbsBoot {
    # The current OS loader only. Do not edit another Windows entry or the boot manager.
    # Cold Windows logon can spend most of the deadline starting PowerShell and WMI.
    try {
        Invoke-TaC9VcReadScript -TimeoutSeconds 60 -Script @'
$store=[wmi]'root\WMI:BcdStore.FilePath=""'
$store.Scope.Options.EnablePrivileges=$true
$opened=$store.OpenObject('{fa926493-6f1c-4193-a414-58f0b2456d1e}')
if(-not $opened.ReturnValue){throw 'Cannot open the current Windows loader.'}
$object=[wmi]('root\WMI:BcdObject.Id="'+$opened.Object.Id+'",StoreFilePath=""')
$object.Scope.Options.EnablePrivileges=$true
$all=$object.EnumerateElements()
if(-not $all.ReturnValue){throw 'Cannot enumerate the current Windows loader.'}
$values=@{}
foreach($pair in @(@('hypervisorlaunchtype',[uint32]0x250000F0),@('vsmlaunchtype',[uint32]0x25000142))){
 $found=@($all.Elements|Where-Object {[uint32]$_.Type -eq $pair[1]})
 if($found.Count -gt 1){throw 'Ambiguous boot setting.'}
 $value=$null;if($found.Count -eq 1){$value=[int]$found[0].Integer}
 $values[$pair[0]]=@{Exists=($found.Count -eq 1);Value=$value}
}
@{Known=$true;Identifier=[string]$object.Id;Elements=$values}|ConvertTo-Json -Depth 6 -Compress
'@
    } catch {
        throw ('The current Windows boot loader and virtualization launch settings could not be read: '+$_.Exception.Message)
    }
}

function Get-TaC9VbsContext {
    $raw=Get-TaC9VcRawState
    if(-not $raw.BitLocker.Known){
        try{$raw.BitLocker=Get-TaC9VbsEncryption}catch{}
    }
    [pscustomobject]@{ Raw=$raw; Management=(Get-TaC9VbsManagement); Boot=(Get-TaC9VbsBoot) }
}

function Assert-TaC9VbsContext {
    param($Context,[bool]$Enable=$false)
    $r=$Context.Raw
    if(-not $r.Platform.Known -or -not $r.Platform.Client -or $r.Platform.Architecture -ne 'AMD64' -or $r.Platform.Build -lt 19041){throw 'A supported x64 Windows client installation could not be confirmed.'}
    if(-not $Context.Management.Known -or $Context.Management.Managed){throw 'Managed or unreadable security policy: the virtualization settings were not changed.'}
    foreach($id in @('vbsLock','hvciLock','mandatory','mdmVbs','mdmHvci','policyVbs','policyHvci','policyPlatform')){
        $s=$r.Registry.$id
        if(-not $s.Known -or ($s.Exists -and $s.Kind -ne 'DWord')){throw 'A security policy or firmware lock could not be read safely.'}
        if($id -in @('vbsLock','hvciLock','mandatory') -and $s.Exists -and [int]$s.Value -ne 0){throw 'A firmware lock or mandatory security setting prevents this change.'}
        if($id -in @('mdmVbs','mdmHvci') -and $s.Exists){throw 'MDM virtualization policy is present; it will not be overwritten.'}
        if($id -eq 'policyVbs' -and $s.Exists -and [int]$s.Value -notin @(0,1)){throw 'Unrecognized VBS policy.'}
        if($id -eq 'policyHvci' -and $s.Exists -and [int]$s.Value -notin @(0,2)){throw 'Locked or unrecognized HVCI policy.'}
        if($id -eq 'policyPlatform' -and $s.Exists -and [int]$s.Value -notin @(0,1,3)){throw 'Unrecognized platform security policy.'}
    }
    $lsa=Get-TaC9VcRegistry 'HKLM:\SYSTEM\CurrentControlSet\Control\Lsa' 'LsaCfgFlags'
    if(-not $lsa.Known -or ($lsa.Exists -and ($lsa.Kind -ne 'DWord' -or [int]$lsa.Value -notin @(0,2)))){throw 'Credential Guard lock or unreadable security state requires administrator review.'}
    $lsaPolicy=Get-TaC9VcRegistry 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DeviceGuard' 'LsaCfgFlags'
    if(-not $lsaPolicy.Known -or ($lsaPolicy.Exists -and ($lsaPolicy.Kind -ne 'DWord' -or [int]$lsaPolicy.Value -notin @(0,2)))){throw 'Credential Guard policy lock requires administrator review.'}
    if(-not $Context.Boot.Known -or $Context.Boot.Identifier -notmatch '^\{[0-9a-fA-F]{8}(-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}\}$'){throw 'The current Windows boot entry could not be verified.'}
    if(-not $r.BitLocker.Known -or $r.BitLocker.ProtectionOn){throw 'Encryption protection is active or unknown. Boot changes are blocked; no encryption protection was suspended.'}
    if($Enable){
        if(-not $r.Pending.Known -or $r.Pending.Required){throw 'Restart Windows to finish pending system changes before enabling Memory Integrity.'}
        $vbsRunning=$r.DeviceGuard.Known -and $r.DeviceGuard.VbsStatus -eq 2
        $hvciRunning=$vbsRunning -and @($r.DeviceGuard.Running) -contains 2
        if(-not $vbsRunning -and (-not $r.Cpu.Known -or -not $r.Cpu.VirtualizationFirmware -or -not $r.Cpu.Slat)){throw 'Enable CPU virtualization in BIOS and recheck; no Windows settings were changed.'}
        if(-not $r.Firmware.Known -or -not $r.Firmware.Uefi -or -not $r.Firmware.SecureBootKnown -or -not $r.Firmware.SecureBoot){throw 'UEFI and Secure Boot need to be enabled before the Valorant Ready action.'}
        if(-not $r.Components.Known -or -not $r.Components.Present -or -not $r.DeviceGuard.Known){throw 'The required virtualization security components could not be confirmed.'}
        if(-not $hvciRunning -and (-not $r.Compatibility.Known -or $r.Compatibility.ConflictCount -ne 0)){throw 'Memory Integrity driver compatibility needs review before enabling it.'}
        if(-not $r.Registry.bootId.Known -or -not $r.Registry.bootId.Exists -or $r.Registry.bootId.Kind -ne 'DWord'){throw 'The Memory Integrity boot recovery safeguard could not be prepared.'}
    }
}

function New-TaC9VbsPlan {
    param([ValidateSet('Disable','Enable')][string]$Mode,[switch]$IncludeServices)
    $context=Get-TaC9VbsContext
    $enable=$Mode -eq 'Enable'
    Assert-TaC9VbsContext $context $enable
    $registry=New-Object Collections.Generic.List[object]
    $definitions=@(Get-TaC9VbsDefinitions)
    $platform=@(foreach($d in $definitions|Where-Object Id -in @('platform','policyPlatform')){(Get-TaC9VcRegistry $d.Path $d.Name).Value})
    foreach($d in $definitions){
        if(-not $enable -and $null -eq $d.Off){continue}
        $before=Get-TaC9VcRegistry $d.Path $d.Name
        if(-not $before.Known -or ($before.Exists -and $before.Kind -ne 'DWord')){throw "Unexpected security value type: $($d.Name)"}
        if($d.Id -in @('vbs','hvci') -and $before.Exists -and [int]$before.Value -notin @(0,1)){throw 'Unrecognized virtualization setting.'}
        $value=if($enable){$d.On}else{$d.Off}
        if($d.Id -in @('platform','policyPlatform')){$value=if($platform -contains 3){3}else{1}}
        if($d.Id -eq 'enabledBootId'){$value=[int]$context.Raw.Registry.bootId.Value}
        $registry.Add([pscustomobject]@{Id=$d.Id;Path=$d.Path;Name=$d.Name;Before=$before;After=[pscustomobject]@{Known=$true;Exists=$true;Kind='DWord';Value=[int]$value}})
    }
    $boot=@(foreach($name in @('hypervisorlaunchtype','vsmlaunchtype')){
        $before=$context.Boot.Elements.$name
        if($before.Exists -isnot [bool] -or ($before.Exists -and $before.Value -notin @(0,1))){throw 'Unexpected hypervisor boot state.'}
        [pscustomobject]@{Name=$name;Before=$before;After=[pscustomobject]@{Exists=$true;Value=$(if($enable){1}else{0})}}
    })
    $services=@(if($IncludeServices){foreach($name in Get-TaC9VbsServiceNames){
        $before=Get-TaC9VcRegistry "HKLM:\SYSTEM\CurrentControlSet\Services\$name" 'Start'
        if(-not $before.Exists){continue}
        if(-not $before.Known -or $before.Kind -ne 'DWord' -or $before.Value -notin @(2,3,4)){throw 'Unexpected virtualization service state.'}
        if($enable -and $before.Value -ne 4){continue}
        [pscustomobject]@{Name=$name;Before=$before;Target=$(if($enable){3}else{4})}
    }})
    [pscustomobject]@{Schema=1;Mode=$Mode;BootIdentifier=$context.Boot.Identifier;Registry=@($registry.ToArray());Boot=$boot;Services=$services}
}

function Assert-TaC9VbsPlan {
    param($Plan)
    if($Plan.Schema -ne 1 -or $Plan.Mode -notin @('Disable','Enable') -or $Plan.BootIdentifier -notmatch '^\{[0-9a-fA-F]{8}(-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}\}$'){throw 'Invalid virtualization snapshot.'}
    $definitions=@(Get-TaC9VbsDefinitions)
    $expected=if($Plan.Mode -eq 'Disable'){@($definitions|Where-Object {$null -ne $_.Off})}else{$definitions}
    if(@($Plan.Registry).Count -ne $expected.Count -or @($Plan.Boot).Count -ne 2){throw 'Incomplete virtualization snapshot.'}
    $seen=@{}
    foreach($op in $Plan.Registry){
        $d=@($expected|Where-Object Id -eq $op.Id)
        if($d.Count -ne 1 -or $seen.ContainsKey($op.Id) -or $op.Path -ne $d[0].Path -or $op.Name -ne $d[0].Name){throw 'Out-of-scope security registry target.'}
        $seen[$op.Id]=$true
        foreach($state in @($op.Before,$op.After)){
            if($state.Known -isnot [bool] -or -not $state.Known -or $state.Exists -isnot [bool] -or ($state.Exists -and ($state.Kind -ne 'DWord' -or $state.Value -isnot [int] -or $state.Value -lt 0))){throw 'Invalid security registry snapshot state.'}
        }
        if($op.Before.Exists){
            $allowedBefore=switch($op.Id){
                'policyHvci' {@(0,2)}
                {$_ -in @('platform','policyPlatform')} {@(0,1,3)}
                'safeguard' {@(0,1,2)}
                'enabledBootId' {@([int]$op.Before.Value)}
                default {@(0,1)}
            }
            if($op.Before.Value -notin $allowedBefore){throw 'Unrecognized saved security value.'}
        }
        $desired=if($Plan.Mode -eq 'Disable'){$d[0].Off}else{$d[0].On}
        if($op.Id -in @('platform','policyPlatform')){if($op.After.Value -notin @(1,3) -or ($op.Before.Exists -and $op.Before.Value -eq 3 -and $op.After.Value -ne 3)){throw 'A stronger platform security requirement cannot be weakened.'}}
        elseif($op.Id -ne 'enabledBootId' -and $op.After.Value -ne $desired){throw 'Invalid security target value.'}
        if(-not $op.After.Exists){throw 'Security target value must be explicit.'}
    }
    $seen=@{}
    foreach($op in $Plan.Boot){
        if($op.Name -notin @('hypervisorlaunchtype','vsmlaunchtype') -or $seen.ContainsKey($op.Name)){throw 'Out-of-scope boot target.'}
        $seen[$op.Name]=$true
        foreach($state in @($op.Before,$op.After)){if($state.Exists -isnot [bool] -or ($state.Exists -and ($state.Value -isnot [int] -or $state.Value -notin @(0,1)))){throw 'Invalid boot snapshot.'}}
        if(-not $op.After.Exists -or $op.After.Value -ne $(if($Plan.Mode -eq 'Enable'){1}else{0})){throw 'Invalid boot target value.'}
    }
    $seen=@{}
    foreach($op in @($Plan.Services)){
        if($op.Name -notin @(Get-TaC9VbsServiceNames) -or $seen.ContainsKey($op.Name) -or $op.Target -ne $(if($Plan.Mode -eq 'Enable'){3}else{4})){throw 'Out-of-scope virtualization service.'}
        $seen[$op.Name]=$true
        if(-not $op.Before.Known -or -not $op.Before.Exists -or $op.Before.Kind -ne 'DWord' -or $op.Before.Value -notin @(2,3,4)){throw 'Invalid virtualization service backup.'}
    }
}

function Set-TaC9VbsBoot {
    param([string]$Identifier,[string]$Name,$State)
    if($Name -notin @('hypervisorlaunchtype','vsmlaunchtype') -or $Identifier -notmatch '^\{[0-9a-fA-F]{8}(-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}\}$'){throw 'Unauthorized boot change.'}
    $current=Get-TaC9VbsBoot
    if(-not $current.Known -or $current.Identifier -ne $Identifier){throw 'The current Windows loader changed; boot settings were not written.'}
    if(-not $State.Exists -and -not $current.Elements.$Name.Exists){return}
    $arguments=if(-not $State.Exists){"/deletevalue $Identifier $Name"}else{
        if($State.Value -notin @(0,1)){throw 'Invalid boot value.'}
        "/set $Identifier $Name " + $(if($State.Value -eq 1){'Auto'}else{'Off'})
    }
    $result=Invoke-TaC9VcProcess (Join-Path $env:WINDIR 'System32\bcdedit.exe') $arguments 25
    if($result.ExitCode -ne 0){throw 'Windows rejected the virtualization boot setting.'}
    $after=Get-TaC9VbsBoot
    if($after.Identifier -ne $Identifier -or [bool]$after.Elements.$Name.Exists -ne [bool]$State.Exists -or ($State.Exists -and $after.Elements.$Name.Value -ne $State.Value)){throw 'Virtualization boot readback failed.'}
}

function Set-TaC9VbsPlan {
    param($Plan,[bool]$Restore=$false)
    Assert-TaC9VbsPlan $Plan
    $context=Get-TaC9VbsContext
    $enable=if($Restore){@($Plan.Registry|Where-Object {$_.Id -in @('vbs','hvci') -and $_.Before.Exists -and $_.Before.Value -eq 1}).Count -gt 0}else{$Plan.Mode -eq 'Enable'}
    Assert-TaC9VbsContext $context $enable
    if($context.Boot.Identifier -ne $Plan.BootIdentifier){throw 'The Windows loader no longer matches this backup.'}
    if(-not $Restore -and $Plan.Mode -eq 'Enable'){
        $bootId=@($Plan.Registry|Where-Object Id -eq 'enabledBootId')
        if($bootId.Count -ne 1 -or $bootId[0].After.Value -ne $context.Raw.Registry.bootId.Value){throw 'Windows restarted after the plan was saved; rerun the prerequisite checks.'}
    }
    foreach($op in $Plan.Registry){Set-TaC9VcRegistry $op.Path $op.Name $(if($Restore){$op.Before}else{$op.After})}
    foreach($op in $Plan.Boot){Set-TaC9VbsBoot $Plan.BootIdentifier $op.Name $(if($Restore){$op.Before}else{$op.After})}
    foreach($op in @($Plan.Services)){
        $start=if($Restore){$op.Before.Value}else{$op.Target}
        $mode=@{2='auto';3='demand';4='disabled'}[[int]$start]
        $result=Invoke-TaC9VcProcess (Join-Path $env:WINDIR 'System32\sc.exe') ("config $($op.Name) start= $mode") 20
        if($result.ExitCode -ne 0 -or (Get-TaC9VcRegistry "HKLM:\SYSTEM\CurrentControlSet\Services\$($op.Name)" 'Start').Value -ne $start){throw 'Virtualization service readback failed.'}
    }
    [pscustomobject]@{Verified=$true;RestartRequired=$true}
}

function Get-TaC9VbsReport {
    $c=Get-TaC9VbsContext
    $r=$c.Raw
    $vbs=Get-TaC9VcRegistry 'HKLM:\SYSTEM\CurrentControlSet\Control\DeviceGuard' 'EnableVirtualizationBasedSecurity'
    $hvci=Get-TaC9VcRegistry 'HKLM:\SYSTEM\CurrentControlSet\Control\DeviceGuard\Scenarios\HypervisorEnforcedCodeIntegrity' 'Enabled'
    $configured=$vbs.Known -and $vbs.Value -eq 1 -and $hvci.Known -and $hvci.Value -eq 1
    foreach($pair in @(@('policyVbs',1),@('policyHvci',2))){$policy=$r.Registry[$pair[0]];$configured=$configured -and $policy.Known -and (-not $policy.Exists -or $policy.Value -eq $pair[1])}
    foreach($name in @('hypervisorlaunchtype','vsmlaunchtype')){$configured=$configured -and $c.Boot.Known -and $c.Boot.Elements.$name.Exists -and $c.Boot.Elements.$name.Value -eq 1}
    $running=$r.DeviceGuard.Known -and $r.DeviceGuard.VbsStatus -eq 2 -and @($r.DeviceGuard.Running) -contains 2
    $notes=New-Object Collections.Generic.List[string]
    if(-not $running -and (-not $r.Cpu.Known -or -not $r.Cpu.VirtualizationFirmware)){$notes.Add('CPU virtualization needs checking in BIOS.')}
    if(-not $r.Firmware.SecureBootKnown -or -not $r.Firmware.SecureBoot){$notes.Add('Secure Boot needs checking in BIOS.')}
    if(-not $r.Tpm.Known -or -not $r.Tpm.Present -or -not $r.Tpm.Ready -or -not $r.Tpm.Version2){$notes.Add('TPM 2.0 readiness needs checking.')}
    if(-not $r.Compatibility.Known -or $r.Compatibility.ConflictCount -gt 0){$notes.Add('Memory Integrity driver compatibility needs review.')}
    if($configured -and -not $running){$notes.Add('Restart and recheck. Configured values do not prove these protections are running.')}
    if(-not $configured){$notes.Add('Windows virtualization settings are not all configured on.')}
    $message=if($configured -and $running){'Windows reports VBS and Memory Integrity running.'}elseif($configured){'Windows settings are configured on; running state is not confirmed.'}else{'Windows virtualization requirements are not all configured on.'}
    [pscustomobject]@{Configured=[bool]$configured;Running=[bool]$running;RunningStateKnown=[bool]$r.DeviceGuard.Known;Notes=@($notes.ToArray());Message=$message;GameLaunchVerified=$false}
}

function Get-TaC9VbsBackupRoot {
    param([ValidateSet('Toolbox','Install')][string]$Owner='Toolbox')
    $root=Join-Path $env:ProgramData ("TaC9\VirtualizationProfiles\$Owner")
    if(Test-Path -LiteralPath $root){
        if((Get-Item -LiteralPath $root -Force).Attributes -band [IO.FileAttributes]::ReparsePoint){throw 'Linked backup directories are not allowed.'}
    }else{[IO.Directory]::CreateDirectory($root)|Out-Null}
    $acl=New-Object Security.AccessControl.DirectorySecurity
    $acl.SetAccessRuleProtection($true,$false)
    foreach($sid in @('S-1-5-18','S-1-5-32-544')){
        $rule=New-Object Security.AccessControl.FileSystemAccessRule((New-Object Security.Principal.SecurityIdentifier($sid)),'FullControl','ContainerInherit,ObjectInherit','None','Allow')
        $acl.AddAccessRule($rule)
    }
    Set-Acl -LiteralPath $root -AclObject $acl -ErrorAction Stop
    $root
}

function Invoke-TaC9VbsProfile {
    param([ValidateSet('Enable','Disable','Check','Restore')][string]$Mode,[ValidateSet('Toolbox','Install')][string]$Owner='Toolbox')
    if($Mode -eq 'Check'){return (Get-TaC9VbsReport)}
    Assert-TaC9VcAdmin
    $root=Get-TaC9VbsBackupRoot $Owner
    $identity=Get-TaC9VcIdentity
    if($Mode -eq 'Restore'){
        $folders=@(Get-ChildItem -LiteralPath $root -Directory -ErrorAction Stop|Where-Object {$_.Name -match '^\d{8}T\d{9}Z-[0-9a-f]{32}$'}|Sort-Object Name -Descending)
        if($folders.Count -eq 0){throw 'No virtualization settings backup is available.'}
        $folder=$folders[0].FullName
        if($folders[0].Attributes -band [IO.FileAttributes]::ReparsePoint){throw 'Linked restore records are not allowed.'}
        $file=Join-Path $folder 'snapshot.json'
        $record=Read-TaC9VcEnvelope $file
        if($record.Schema -ne 1 -or [string]::IsNullOrWhiteSpace([string]$record.Identity.machineGuid) -or $record.Identity.machineGuid -ne $identity.machineGuid -or $record.Identity.windowsDirectory -ne $identity.windowsDirectory){throw 'The virtualization backup belongs to another Windows installation.'}
        if(-not(Test-Path -LiteralPath (Join-Path $folder 'attempted'))){throw 'This backup does not record an attempted change.'}
        $null=Set-TaC9VbsPlan $record.Plan $true
        $result=[pscustomobject]@{Verified=$true;RestartRequired=$true;Message='Previous Windows virtualization settings restored. Restart and recheck.'}
    }else{
        $plan=New-TaC9VbsPlan -Mode $Mode -IncludeServices
        Assert-TaC9VbsPlan $plan
        $folder=Join-Path $root ([DateTime]::UtcNow.ToString('yyyyMMddTHHmmssfffZ')+'-'+[guid]::NewGuid().ToString('N'))
        [IO.Directory]::CreateDirectory($folder)|Out-Null
        $file=Join-Path $folder 'snapshot.json'
        Write-TaC9VcAtomic $file ([pscustomobject]@{Schema=1;Identity=$identity;Plan=$plan})
        $saved=Read-TaC9VcEnvelope $file
        Assert-TaC9VbsPlan $saved.Plan
        [IO.File]::WriteAllText((Join-Path $folder 'attempted'),'1')
        $null=Set-TaC9VbsPlan $saved.Plan
        $result=[pscustomobject]@{Verified=$true;RestartRequired=$true;Message=$(if($Mode -eq 'Enable'){'Windows hypervisor, VBS and Memory Integrity configured on. Restart, then use Check status; Valorant launch is not verified.'}else{'Windows hypervisor, VBS and Memory Integrity configured off. Restart required; BIOS, TPM and Secure Boot were not changed.'})}
    }
    Write-TaC9VcAtomic (Join-Path $folder 'result.json') $result
    return $result
}
