# VALORANT Checker & Repair. Definitions only; dot-sourcing never changes Windows.
# Windows state is not proof that Riot has accepted a PC or that a game has launched.

function Get-TaC9VcRegistryDefinitions {
    $dg='HKLM:\SYSTEM\CurrentControlSet\Control\DeviceGuard'
    $hv="$dg\Scenarios\HypervisorEnforcedCodeIntegrity"
    @(
        @{Id='vbs';Path=$dg;Name='EnableVirtualizationBasedSecurity';Desired=1}
        @{Id='platformSecurity';Path=$dg;Name='RequirePlatformSecurityFeatures';Desired=1}
        @{Id='hvci';Path=$hv;Name='Enabled';Desired=1}
        @{Id='bootSafeguard';Path=$hv;Name='WasEnabledBy';Desired=1}
        @{Id='enabledBootId';Path=$hv;Name='EnabledBootId';Desired=$null}
        @{Id='vbsLock';Path=$dg;Name='Locked';Desired=$null}
        @{Id='hvciLock';Path=$hv;Name='Locked';Desired=$null}
        @{Id='mandatory';Path=$dg;Name='Mandatory';Desired=$null}
        @{Id='bootId';Path='HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Memory Management\PrefetchParameters';Name='BootId';Desired=$null}
        @{Id='policyVbs';Path='HKLM:\SOFTWARE\Policies\Microsoft\Windows\DeviceGuard';Name='EnableVirtualizationBasedSecurity';Desired=$null}
        @{Id='policyHvci';Path='HKLM:\SOFTWARE\Policies\Microsoft\Windows\DeviceGuard';Name='HypervisorEnforcedCodeIntegrity';Desired=$null}
        @{Id='policyPlatform';Path='HKLM:\SOFTWARE\Policies\Microsoft\Windows\DeviceGuard';Name='RequirePlatformSecurityFeatures';Desired=$null}
        @{Id='mdmVbs';Path='HKLM:\SOFTWARE\Microsoft\PolicyManager\current\device\VirtualizationBasedTechnology';Name='EnableVirtualizationBasedSecurity';Desired=$null}
        @{Id='mdmHvci';Path='HKLM:\SOFTWARE\Microsoft\PolicyManager\current\device\VirtualizationBasedTechnology';Name='HypervisorEnforcedCodeIntegrity';Desired=$null}
    ) | ForEach-Object { [pscustomobject]$_ }
}

function New-TaC9VcRawState {
    $registry=@{}; foreach($definition in Get-TaC9VcRegistryDefinitions){$registry[$definition.Id]=[pscustomobject]@{Known=$false;Exists=$false;Kind='';Value=$null}}
    $services=@{};foreach($name in @('HvHost','vgc','vgk')){$services[$name]=[pscustomobject]@{Known=$false;Exists=$false;Start=-1;Running=$false}}
    $elements=@{};foreach($name in @('hypervisorlaunchtype','testsigning','nointegritychecks')){$elements[$name]=[pscustomobject]@{Exists=$false;Value=$null}}
    [pscustomobject]@{
        Platform=[pscustomobject]@{Known=$false;Client=$false;Build=0;Version='Unknown';Architecture='';BootTime=$null}
        Firmware=[pscustomobject]@{Known=$false;Uefi=$false;SecureBootKnown=$false;SecureBoot=$false}
        Tpm=[pscustomobject]@{Known=$false;Present=$false;Enabled=$false;Ready=$false;Version2=$false}
        Cpu=[pscustomobject]@{Known=$false;VirtualizationFirmware=$false;Slat=$false}
        DeviceGuard=[pscustomobject]@{Known=$false;VbsStatus=-1;Available=@();Configured=@();Running=@()}
        Compatibility=[pscustomobject]@{Known=$false;ConflictCount=0;Detail='Driver compatibility evidence could not be read.'}
        Components=[pscustomobject]@{Known=$false;Present=$false;Missing=@()}
        Boot=[pscustomobject]@{Known=$false;Identifier='';Elements=$elements}
        BitLocker=[pscustomobject]@{Known=$false;ProtectionOn=$true}
        Pending=[pscustomobject]@{Known=$false;Required=$false}
        Services=$services; Registry=$registry;Errors=@()
    }
}

function Get-TaC9VcRegistry {
    param([Parameter(Mandatory=$true)][string]$Path,[Parameter(Mandatory=$true)][string]$Name)
    $key=$null
    try {
        if(-not (Test-Path -LiteralPath $Path -ErrorAction Stop)){return [pscustomobject]@{Known=$true;Exists=$false;Kind='';Value=$null}}
        $key=Get-Item -LiteralPath $Path -ErrorAction Stop
        if($key.GetValueNames() -notcontains $Name){return [pscustomobject]@{Known=$true;Exists=$false;Kind='';Value=$null}}
        [pscustomobject]@{Known=$true;Exists=$true;Kind=[string]$key.GetValueKind($Name);Value=$key.GetValue($Name,$null,[Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)}
    } finally {if($key -is [System.IDisposable]){$key.Dispose()}}
}

function Set-TaC9VcRegistry {
    param([string]$Path,[string]$Name,$State)
    if(-not $State.Known){throw 'Cannot write an unknown registry state.'}
    if($State.Exists){
        if(-not(Test-Path -LiteralPath $Path)){New-Item -Path $Path -Force -ErrorAction Stop|Out-Null}
        $value=$State.Value
        switch([string]$State.Kind){
            'DWord' {$value=[int]$value}
            'QWord' {$value=[long]$value}
            'Binary' {$value=[byte[]]$value}
            'MultiString' {$value=[string[]]$value}
            'String' {$value=[string]$value}
            'ExpandString' {$value=[string]$value}
            default {throw 'Unsupported registry value kind.'}
        }
        New-ItemProperty -LiteralPath $Path -Name $Name -PropertyType $State.Kind -Value $value -Force -ErrorAction Stop|Out-Null
    } elseif(Test-Path -LiteralPath $Path){Remove-ItemProperty -LiteralPath $Path -Name $Name -ErrorAction SilentlyContinue}
    if(-not(Test-TaC9VcStateEqual (Get-TaC9VcRegistry $Path $Name) $State)){throw "Registry verification failed for $Name."}
}

function Test-TaC9VcStateEqual {
    param($Left,$Right)
    if([bool]$Left.Exists -ne [bool]$Right.Exists){return $false}
    if(-not $Left.Exists){return $true}
    ([string]$Left.Kind -eq [string]$Right.Kind) -and (($Left.Value|ConvertTo-Json -Compress -Depth 6) -ceq ($Right.Value|ConvertTo-Json -Compress -Depth 6))
}

function Invoke-TaC9VcProcess {
    param([string]$FilePath,[string]$Arguments,[ValidateRange(1,120)][int]$TimeoutSeconds=25)
    $start=New-Object System.Diagnostics.ProcessStartInfo
    $start.FileName=$FilePath;$start.Arguments=$Arguments;$start.UseShellExecute=$false;$start.CreateNoWindow=$true
    $start.RedirectStandardOutput=$true;$start.RedirectStandardError=$true
    $process=New-Object System.Diagnostics.Process;$process.StartInfo=$start
    try {
        if(-not $process.Start()){throw 'The Windows check could not start.'}
        $out=$process.StandardOutput.ReadToEndAsync();$err=$process.StandardError.ReadToEndAsync()
        if(-not $process.WaitForExit($TimeoutSeconds*1000)){try{$process.Kill()}catch{};throw "Windows check exceeded $TimeoutSeconds seconds."}
        if(-not $out.Wait(2000) -or -not $err.Wait(2000)){throw 'Windows check output did not finish.'}
        [pscustomobject]@{ExitCode=$process.ExitCode;Output=[string]$out.Result;Error=[string]$err.Result}
    }finally{$process.Dispose()}
}

function Invoke-TaC9VcReadScript {
    param([string]$Script,[int]$TimeoutSeconds=25)
    $encoded=[Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes("`$ErrorActionPreference='Stop'; "+$Script))
    $result=Invoke-TaC9VcProcess (Join-Path $env:WINDIR 'System32\WindowsPowerShell\v1.0\powershell.exe') "-NoProfile -NonInteractive -EncodedCommand $encoded" $TimeoutSeconds
    if($result.ExitCode -ne 0){throw 'Windows could not complete this read-only check.'}
    $result.Output|ConvertFrom-Json -ErrorAction Stop
}

function Get-TaC9VcBoot {
    # Structured WMI data avoids localized BCDEdit labels and distinguishes absent values.
    Invoke-TaC9VcReadScript @'
$storeResult=([wmiclass]'root\WMI:BcdStore').OpenStore('')
if(-not $storeResult.ReturnValue){throw 'Cannot open BCD store.'}
$store=[wmi]'root\WMI:BcdStore.FilePath=""'
$objectResult=$store.OpenObject('{fa926493-6f1c-4193-a414-58f0b2456d1e}')
if(-not $objectResult.ReturnValue){throw 'Cannot open current boot entry.'}
$object=[wmi]('root\WMI:BcdObject.Id="'+$objectResult.Object.Id+'",StoreFilePath=""')
$all=$object.EnumerateElements()
if(-not $all.ReturnValue){throw 'Cannot enumerate current boot entry.'}
$values=@{}
foreach($pair in @(@('hypervisorlaunchtype',[uint32]0x250000F0),@('testsigning',[uint32]0x16000049),@('nointegritychecks',[uint32]0x16000048))){
  $element=@($all.Elements|Where-Object {[uint32]$_.Type -eq $pair[1]})
  if($element.Count -gt 1){throw 'Ambiguous boot element.'}
  $value=$null
  if($element.Count -eq 1){if($pair[0] -eq 'hypervisorlaunchtype'){$value=[int]$element[0].Integer}else{$value=[bool]$element[0].Boolean}}
  $values[$pair[0]]=@{Exists=($element.Count -eq 1);Value=$value}
}
@{Known=$true;Identifier=[string]$object.Id;Elements=$values}|ConvertTo-Json -Depth 8 -Compress
'@
}

function Set-TaC9VcBoot {
    param([string]$Name,$State,[string]$Identifier)
    if($Name -notin @('hypervisorlaunchtype','testsigning','nointegritychecks')){throw 'Boot setting is outside the checker scope.'}
    if($Identifier -notmatch '^\{[0-9a-fA-F-]{36}\}$'){throw 'Invalid boot identifier.'}
    $current=Get-TaC9VcBoot
    if(-not $current.Known -or $current.Identifier -ne $Identifier){throw 'The current Windows boot entry changed. No boot setting was written.'}
    if(-not $State.Exists){$arguments="/deletevalue $Identifier $Name"}else{
        $value=if($Name -eq 'hypervisorlaunchtype'){if([int]$State.Value -eq 1){'Auto'}elseif([int]$State.Value -eq 0){'Off'}else{throw 'Invalid hypervisor setting.'}}else{if([bool]$State.Value){'On'}else{'Off'}}
        $arguments="/set $Identifier $Name $value"
    }
    $before=$current.Elements.$Name
    if(-not $State.Exists -and -not $before.Exists){return}
    $result=Invoke-TaC9VcProcess (Join-Path $env:WINDIR 'System32\bcdedit.exe') $arguments 25
    if($result.ExitCode -ne 0){throw "Windows did not accept the $Name boot setting."}
    $after=(Get-TaC9VcBoot).Elements.$Name
    if([bool]$after.Exists -ne [bool]$State.Exists -or ($State.Exists -and $after.Value -ne $State.Value)){throw "Boot verification failed for $Name."}
}

function Get-TaC9VcService {
    param([string]$Name)
    if($Name -notin @('HvHost','vgc','vgk')){throw 'Unknown service.'}
    $start=Get-TaC9VcRegistry "HKLM:\SYSTEM\CurrentControlSet\Services\$Name" 'Start'
    if(-not $start.Exists){return [pscustomobject]@{Known=$true;Exists=$false;Start=-1;Running=$false}}
    if($start.Kind -ne 'DWord'){throw 'Service startup value is not a DWORD.'}
    if($Name -eq 'vgk'){
        $service=Get-CimInstance Win32_SystemDriver -Filter "Name='vgk'" -OperationTimeoutSec 10 -ErrorAction Stop
        if(-not $service){throw 'Vanguard driver registration could not be verified.'}
        $running=($service.State -eq 'Running')
    }else{$service=Get-Service -Name $Name -ErrorAction Stop;$running=($service.Status -eq 'Running')}
    [pscustomobject]@{Known=$true;Exists=$true;Start=[int]$start.Value;Running=$running}
}

function Set-TaC9VcService {
    param([string]$Name,[int]$Start)
    if($Name -notin @('HvHost','vgc') -or $Start -notin @(2,3,4)){throw 'Service change is outside the checker scope.'}
    $current=Get-TaC9VcService $Name
    if(-not $current.Known -or -not $current.Exists){throw "Installed service $Name could not be verified."}
    $mode=@{2='auto';3='demand';4='disabled'}[$Start]
    $result=Invoke-TaC9VcProcess (Join-Path $env:WINDIR 'System32\sc.exe') "config $Name start= $mode" 20
    if($result.ExitCode -ne 0 -or (Get-TaC9VcService $Name).Start -ne $Start){throw "Startup verification failed for $Name."}
    # Do not force-start or stop Vanguard: the optional on-demand mode owns its lifecycle.
}

function Get-TaC9VcRawState {
    $raw=New-TaC9VcRawState;$errors=New-Object System.Collections.Generic.List[string]
    try{
        $os=Get-CimInstance Win32_OperatingSystem -OperationTimeoutSec 10 -ErrorAction Stop
        $architecture=if($env:PROCESSOR_ARCHITEW6432){$env:PROCESSOR_ARCHITEW6432}else{$env:PROCESSOR_ARCHITECTURE}
        $raw.Platform=[pscustomobject]@{Known=$true;Client=([int]$os.ProductType -eq 1);Build=[int]$os.BuildNumber;Version=[string]$os.Caption;Architecture=[string]$architecture;BootTime=$os.LastBootUpTime}
    }catch{$errors.Add('Windows version could not be read.')}
    try{
        $firmware=Invoke-TaC9VcReadScript @'
Add-Type -TypeDefinition 'using System.Runtime.InteropServices; public static class TaC9VcFirmware { [DllImport("kernel32.dll", SetLastError=true)] public static extern bool GetFirmwareType(out uint type); }'
[uint32]$type=0
if(-not [TaC9VcFirmware]::GetFirmwareType([ref]$type)){throw 'Firmware query failed.'}
$secure=$false;$secureKnown=$false
if($type -eq 2){try{$secure=[bool](Confirm-SecureBootUEFI -ErrorAction Stop);$secureKnown=$true}catch{}}
@{Known=$true;Uefi=($type -eq 2);SecureBootKnown=($secureKnown -or $type -eq 1);SecureBoot=$secure}|ConvertTo-Json -Compress
'@
        $raw.Firmware=$firmware
    }catch{$errors.Add('Firmware state could not be read.')}
    try{
        $raw.Tpm=Invoke-TaC9VcReadScript @'
$t=Get-Tpm -ErrorAction Stop
if(-not $t.TpmPresent){@{Known=$true;Present=$false;Enabled=$false;Ready=$false;Version2=$false}|ConvertTo-Json -Compress;exit 0}
$w=Get-CimInstance -Namespace root\CIMV2\Security\MicrosoftTpm -ClassName Win32_Tpm -OperationTimeoutSec 10 -ErrorAction Stop
@{Known=$true;Present=[bool]$t.TpmPresent;Enabled=[bool]$t.TpmEnabled;Ready=[bool]$t.TpmReady;Version2=([string]$w.SpecVersion -match '(^|[,\s])2\.0([,\s]|$)')}|ConvertTo-Json -Compress
'@
    }catch{$errors.Add('TPM state could not be read.')}
    try{
        $cpus=@(Get-CimInstance Win32_Processor -OperationTimeoutSec 10 -ErrorAction Stop)
        if($cpus.Count -eq 0 -or @($cpus|Where-Object {$null -eq $_.VirtualizationFirmwareEnabled -or $null -eq $_.SecondLevelAddressTranslationExtensions}).Count){throw 'Incomplete CPU information.'}
        $raw.Cpu=[pscustomobject]@{Known=$true;VirtualizationFirmware=(@($cpus|Where-Object {-not $_.VirtualizationFirmwareEnabled}).Count -eq 0);Slat=(@($cpus|Where-Object {-not $_.SecondLevelAddressTranslationExtensions}).Count -eq 0)}
    }catch{$errors.Add('CPU virtualization state could not be read.')}
    try{
        $dg=Get-CimInstance -Namespace root\Microsoft\Windows\DeviceGuard -ClassName Win32_DeviceGuard -OperationTimeoutSec 10 -ErrorAction Stop|Select-Object -First 1
        if($null -eq $dg.VirtualizationBasedSecurityStatus){throw 'Device Guard returned incomplete information.'}
        $raw.DeviceGuard=[pscustomobject]@{Known=$true;VbsStatus=[int]$dg.VirtualizationBasedSecurityStatus;Available=@($dg.AvailableSecurityProperties);Configured=@($dg.SecurityServicesConfigured);Running=@($dg.SecurityServicesRunning)}
    }catch{$errors.Add('Windows security components could not report their running state.')}
    try{
        $raw.Compatibility=Invoke-TaC9VcReadScript @'
$boot=(Get-CimInstance Win32_OperatingSystem -OperationTimeoutSec 10 -ErrorAction Stop).LastBootUpTime
$log=Get-WinEvent -ListLog 'Microsoft-Windows-CodeIntegrity/Operational' -ErrorAction Stop
if(-not $log.IsEnabled){@{Known=$false;ConflictCount=0;Detail='The Windows Code Integrity Operational log is disabled, so driver evidence cannot be verified. Review Memory Integrity in Windows Security.'}|ConvertTo-Json -Compress;exit 0}
$events=@()
try{$events=@(Get-WinEvent -FilterHashtable @{LogName='Microsoft-Windows-CodeIntegrity/Operational';Id=3087;StartTime=$boot} -MaxEvents 30 -ErrorAction Stop)}catch{if($_.FullyQualifiedErrorId -notmatch 'NoMatchingEventsFound'){throw}}
@{Known=$true;ConflictCount=$events.Count;Detail='Current-boot Code Integrity events checked. This is not a complete compatibility certification for every driver.'}|ConvertTo-Json -Compress
'@
    }catch{$errors.Add('Driver compatibility evidence could not be checked.')}
    try{
        $missing=@();foreach($file in @('System32\securekernel.exe','System32\skci.dll')){if(-not(Test-Path -LiteralPath (Join-Path $env:WINDIR $file) -PathType Leaf -ErrorAction Stop)){$missing+=$file}}
        $raw.Components=[pscustomobject]@{Known=$true;Present=($missing.Count -eq 0);Missing=$missing}
    }catch{$errors.Add('Windows security component files could not be checked.')}
    try{$raw.Boot=Get-TaC9VcBoot}catch{$errors.Add('Current boot settings could not be read.')}
    try{
        $raw.BitLocker=Invoke-TaC9VcReadScript @'
$v=Get-CimInstance -Namespace root\CIMV2\Security\MicrosoftVolumeEncryption -ClassName Win32_EncryptableVolume -Filter ("DriveLetter='"+$env:SystemDrive+"'") -OperationTimeoutSec 10 -ErrorAction Stop
if(-not $v){throw 'Encryption protection status is unknown.'}
$s=Invoke-CimMethod -InputObject $v -MethodName GetProtectionStatus -OperationTimeoutSec 10 -ErrorAction Stop
if($s.ReturnValue -ne 0 -or $s.ProtectionStatus -notin @(0,1)){throw 'Encryption protection status is unknown.'}
@{Known=$true;ProtectionOn=($s.ProtectionStatus -eq 1)}|ConvertTo-Json -Compress
'@
    }catch{$errors.Add('Drive encryption protection could not be confirmed; boot changes will be skipped.')}
    try{
        $pending=(Test-Path -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending' -ErrorAction Stop) -or (Test-Path -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired' -ErrorAction Stop)
        $rename=Get-TaC9VcRegistry 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager' 'PendingFileRenameOperations'
        $raw.Pending=[pscustomobject]@{Known=$true;Required=($pending -or ($rename.Exists -and @($rename.Value).Count -gt 0))}
    }catch{$errors.Add('Pending restart state could not be read.')}
    foreach($name in @('HvHost','vgc','vgk')){try{$raw.Services[$name]=Get-TaC9VcService $name}catch{$errors.Add("Service $name could not be checked.")}}
    foreach($definition in Get-TaC9VcRegistryDefinitions){try{$raw.Registry[$definition.Id]=Get-TaC9VcRegistry $definition.Path $definition.Name}catch{$errors.Add("Security setting $($definition.Id) could not be read.")}}
    $raw.Errors=@($errors.ToArray());$raw
}

function Get-TaC9VcRepairPlan {
    param([Parameter(Mandatory=$true)]$RawState)
    $r=$RawState;$ops=New-Object System.Collections.Generic.List[object];$blocked=New-Object System.Collections.Generic.List[string]
    $supported=$r.Platform.Known -and $r.Platform.Client -and [int]$r.Platform.Build -ge 19045 -and $r.Platform.Architecture -match '^(AMD64|x64|64-bit)$'
    if(-not $supported){$blocked.Add('Windows 10 22H2 or newer on an x64 client installation must be confirmed. Follow the exact Windows version required by your Vanguard restriction.')}
    if(-not $r.Pending.Known){$blocked.Add('Pending restart state is unknown. Repair is paused until Windows can report it.')}
    if($r.Pending.Required){$blocked.Add('Restart Windows before applying another security repair.')}
    $base=$supported -and $r.Pending.Known -and -not $r.Pending.Required
    $vbsRunning=$r.DeviceGuard.Known -and [int]$r.DeviceGuard.VbsStatus -eq 2
    $hvciRunning=$r.DeviceGuard.Known -and @($r.DeviceGuard.Running) -contains 2
    $virtualization=$vbsRunning -or ($r.Cpu.Known -and $r.Cpu.VirtualizationFirmware -and $r.Cpu.Slat)
    $firmware=$r.Firmware.Known -and $r.Firmware.Uefi -and $r.Firmware.SecureBootKnown -and $r.Firmware.SecureBoot
    $policyOkay=$true
    foreach($id in @('policyVbs','policyHvci','policyPlatform','mdmVbs','mdmHvci','vbsLock','hvciLock','mandatory')){
        $state=$r.Registry.$id
        if(-not $state.Known){$policyOkay=$false;continue}
        if($state.Exists -and $state.Kind -ne 'DWord'){$policyOkay=$false;continue}
        if($id -in @('policyVbs','mdmVbs') -and $state.Exists -and [int]$state.Value -ne 1){$policyOkay=$false}
        if($id -in @('policyHvci','mdmHvci') -and $state.Exists -and [int]$state.Value -ne 2){$policyOkay=$false}
        if($id -eq 'policyPlatform' -and $state.Exists -and [int]$state.Value -notin @(1,3)){$policyOkay=$false}
        if($id -in @('vbsLock','hvciLock','mandatory') -and $state.Exists -and [int]$state.Value -ne 0){$policyOkay=$false}
    }
    if(-not $policyOkay){$blocked.Add('A security policy, UEFI lock, mandatory setting, or unreadable policy needs administrator review. Existing policy and lock settings will not be replaced.')}
    $security=$base -and $virtualization -and $firmware -and $r.DeviceGuard.Known -and $r.Components.Known -and $r.Components.Present -and $policyOkay
    if(-not $virtualization){$blocked.Add('Enable CPU virtualization in firmware, or resolve the unknown virtualization check first.')}
    if(-not $firmware){$blocked.Add('UEFI and enabled Secure Boot must be confirmed before enabling VBS or Memory Integrity.')}
    if(-not $r.Components.Known -or -not $r.Components.Present -or -not $r.DeviceGuard.Known){$blocked.Add('Windows security components could not be confirmed. Use the Suite DISM/SFC repair tools, then check again. A stripped Windows image may require a supported Windows repair installation.')}
    $compat=$hvciRunning -or ($r.Compatibility.Known -and [int]$r.Compatibility.ConflictCount -eq 0)
    if(-not $compat){$blocked.Add('Memory Integrity needs driver review in Windows Security. Update incompatible drivers; the checker will not remove or bypass them.')}
    $firstHvci=(-not $hvciRunning) -and (-not $r.Registry.hvci.Exists -or $r.Registry.hvci.Value -ne 1)
    $bootId=$r.Registry.bootId
    $safeguard=($bootId.Known -and $bootId.Exists -and $bootId.Kind -eq 'DWord' -and [long]$bootId.Value -ge 0)
    if($firstHvci -and -not $safeguard){$blocked.Add('Windows boot recovery safeguard could not be prepared. Enable Memory Integrity through Windows Security instead.')}
    # Enable the related settings as a single supported group; do not arm VBS around a known driver conflict.
    $enable=$security -and $compat -and (-not $firstHvci -or $safeguard)
    $targets=@('vbs','platformSecurity','hvci')
    if($firstHvci){$targets=@('bootSafeguard','enabledBootId')+$targets}
    foreach($id in $targets){
        $state=$r.Registry.$id
        if(-not $state.Known -or ($state.Exists -and $state.Kind -ne 'DWord')){$enable=$false;$blocked.Add("The security group needs a readable DWORD or absent value for $id.");continue}
        if($id -eq 'platformSecurity' -and $state.Exists -and [int]$state.Value -notin @(0,1,3)){$enable=$false;$blocked.Add('An unrecognized platform security requirement must be reviewed instead of replaced.')}
        if($id -in @('vbs','hvci') -and $state.Exists -and [int]$state.Value -notin @(0,1)){$enable=$false;$blocked.Add("The existing $id setting requires manual review.")}
    }
    if(($r.Registry.platformSecurity.Exists -and $r.Registry.platformSecurity.Value -eq 3) -or ($r.Registry.policyPlatform.Exists -and $r.Registry.policyPlatform.Value -eq 3)){
        if(-not $vbsRunning -and @($r.DeviceGuard.Available) -notcontains 3){$enable=$false;$blocked.Add('The existing stronger security requirement needs DMA protection, which Windows did not confirm. It will not be weakened.')}
    }
    if($enable){
        foreach($id in $targets){
            $definition=Get-TaC9VcRegistryDefinitions|Where-Object {$_.Id -eq $id}|Select-Object -First 1
            $before=$r.Registry.$id
            if(-not $before.Known -or ($before.Exists -and $before.Kind -ne 'DWord')){$blocked.Add("Security setting $id has an unknown or unexpected type.");continue}
            $desired=if($id -eq 'enabledBootId'){[int]$bootId.Value}else{[int]$definition.Desired}
            if($id -eq 'platformSecurity' -and $before.Exists -and [int]$before.Value -eq 3){continue}
            if($before.Exists -and [int]$before.Value -eq $desired){continue}
            $ops.Add([pscustomobject]@{Id=$id;Type='Registry';Target=$id;Desired=[pscustomobject]@{Known=$true;Exists=$true;Kind='DWord';Value=$desired};Before=$before;Label="Windows security: $id"})
        }
    }
    $bootOkay=$base -and $r.Boot.Known -and $r.BitLocker.Known -and -not $r.BitLocker.ProtectionOn
    foreach($name in @('hypervisorlaunchtype','testsigning','nointegritychecks')){
        $before=$r.Boot.Elements.$name
        $needs=if($name -eq 'hypervisorlaunchtype'){($before.Exists -and [int]$before.Value -eq 0) -or (-not $before.Exists -and -not $vbsRunning)}else{$before.Exists -and [bool]$before.Value}
        if(-not $needs){continue}
        if(-not $bootOkay){$blocked.Add("Boot setting $name needs review. Encryption protection and the current boot entry must be verified; this tool never suspends BitLocker.");continue}
        if($name -eq 'hypervisorlaunchtype' -and -not $enable){continue}
        $desired=if($name -eq 'hypervisorlaunchtype'){1}else{$false}
        $ops.Add([pscustomobject]@{Id="boot-$name";Type='Boot';Target=$name;Desired=[pscustomobject]@{Exists=$true;Value=$desired};Before=$before;Label="Boot security: $name"})
    }
    if($base){foreach($name in @('HvHost','vgc')){
        $service=$r.Services.$name
        if($service.Known -and $service.Exists -and [int]$service.Start -eq 4){
            if($name -eq 'HvHost' -and -not $enable){continue}
            $ops.Add([pscustomobject]@{Id="service-$name";Type='Service';Target=$name;Desired=3;Before=$service;Label="Allow installed service $name to start when needed"})
        }
    }}
    [pscustomobject]@{ops=@($ops.ToArray());blocked=@($blocked.ToArray()|Select-Object -Unique);securityEligible=$enable;policyOkay=$policyOkay;virtualizationConfirmed=$virtualization}
}

function New-TaC9VcRow {
    param([string]$Id,[string]$Label,[string]$Status,[string]$Value,[string]$Detail,[bool]$Fixable=$false,[string]$Category='Windows security')
    [pscustomobject]@{id=$Id;label=$Label;status=$Status;value=$Value;detail=$Detail;fixable=$Fixable;category=$Category;stateLabel='Could not verify';nextStep='Run Check PC again as administrator and review the check details.'}
}

function Set-TaC9VcChecklistGuidance {
    # Presentation only. Existing statuses, fixability, repair eligibility and reported evidence are unchanged.
    param($Report,$RawState,[ValidateSet('','SavedRestart','Backup')][string]$RepairBlockedBy='')
    $r=$RawState
    foreach($row in $Report.rows){
        $state='Could not verify';$step='Run Recheck PC again as administrator and review this check in Windows Security.'
        switch([string]$row.id){
            'windows' {
                if($row.status -eq 'Pass'){$state='Version baseline met';$step='No Windows version change is indicated by this check. If Vanguard names a newer required build, install that version through Windows Update.'}
                elseif($row.status -eq 'Unknown'){$step='Open Settings > System > About to confirm the Windows version, then run Recheck PC again as administrator.'}
                elseif($row.status -eq 'Unsupported'){$state='Unsupported Windows installation';$step='Use a supported x64 Windows client installation. Match the Windows version required by Riot; server and ARM installations do not pass this check.'}
                else{$state='Windows update needed';$step='Open Settings > Windows Update and install a supported Windows version. Follow the exact build requested by the Vanguard error, then run Recheck PC again.'}
            }
            'firmware' {
                if(-not $r.Firmware.Known){$step='Open System Information (msinfo32) and check BIOS Mode and Secure Boot State. Run Recheck PC again as administrator if these values are available.'}
                elseif(-not $r.Firmware.Uefi){$state='UEFI boot not enabled';$step='Follow the PC manufacturer instructions to prepare Windows for UEFI boot and Secure Boot. Do not simply change Legacy/CSM boot mode without checking the disk setup.'}
                elseif(-not $r.Firmware.SecureBootKnown){$step='Open System Information (msinfo32) and check Secure Boot State. If it is unavailable, review the manufacturer UEFI instructions before changing firmware settings.'}
                elseif(-not $r.Firmware.SecureBoot){$state='Secure Boot not enabled';$step='Open the manufacturer UEFI/BIOS setup, enable Secure Boot using its documented procedure, save and restart, then run Recheck PC again.'}
                else{$state='Secure Boot enabled';$step='No action needed for this check. Windows reports UEFI boot and Secure Boot enabled.'}
            }
            'tpm' {
                if(-not $r.Tpm.Known){$step='Open Windows Security > Device security > Security processor details, or run tpm.msc, to check TPM status. Then run Recheck PC again as administrator.'}
                elseif(-not $r.Tpm.Present){$state='TPM not detected';$step='Check the manufacturer BIOS instructions for Intel PTT, AMD fTPM or TPM support. Enable the supported TPM 2.0 option, restart, then run Recheck PC again.'}
                elseif(-not $r.Tpm.Version2){$state='TPM 2.0 not confirmed';$step='Run tpm.msc and check Specification Version. Ask the PC manufacturer about TPM 2.0 support or a supported firmware update; do not clear the TPM.'}
                elseif(-not $r.Tpm.Enabled){$state='TPM 2.0 not enabled';$step='Enable TPM, Intel PTT or AMD fTPM in the manufacturer BIOS setup, restart, then run Recheck PC again. Do not clear TPM security keys.'}
                elseif(-not $r.Tpm.Ready){$state='TPM enabled; not ready';$step='Open Windows Security > Device security > Security processor details and follow its status guidance. Use manufacturer or Microsoft support if provisioning remains incomplete; do not clear the TPM.'}
                else{$state='TPM 2.0 ready';$step='No action needed for this check. TPM 2.0 is present, enabled and ready.'}
            }
            'virtualization' {
                if($row.status -eq 'Pass'){$state='Virtualization enabled';$step='No action needed for this check. Firmware virtualization or running VBS provides the required evidence.'}
                elseif(-not $r.Cpu.Known){$step='Open Task Manager > Performance > CPU and check Virtualization. If the state is unavailable, review the manufacturer BIOS instructions and run Recheck PC again.'}
                elseif(-not $r.Cpu.VirtualizationFirmware){$state='Virtualization not enabled';$step='Enable Intel Virtualization Technology (VT-x) or AMD SVM in the manufacturer BIOS setup, save and restart, then run Recheck PC again.'}
                else{$state='Required CPU support not confirmed';$step='Confirm that the CPU supports second-level address translation (SLAT) with the PC manufacturer. Use a supported physical Windows PC for VALORANT; do not use a virtual machine as a workaround.'}
            }
            {$_ -in @('vbs','hvci')} {
                if($row.status -eq 'Pass'){
                    $state='Enabled and running'
                    $step=if($row.fixable){'This protection is running, but its saved Windows setting needs correction. Click Fix Windows Settings, restart, then click Recheck PC.'}else{'No action needed for this protection. Windows reports it running now.'}
                }
                elseif($row.status -eq 'RestartRequired'){$state='Configured; not running';$step='Restart Windows, then click Recheck PC. If it is still not running, review the firmware, driver, policy and Windows component checks below.'}
                elseif($row.status -eq 'Unknown'){$step='Open Windows Security > Device security > Core isolation details and System Information (msinfo32) to review the running security state. Run Recheck PC again as administrator.'}
                else{
                    $state='Not running'
                    if($row.fixable){$step='Click Fix Windows Settings, restart Windows when it finishes, then click Recheck PC to verify this protection is running.'}
                    elseif($r.Pending.Required){$step='Restart Windows to finish the pending changes, then click Recheck PC before trying Fix Windows Settings.'}
                    else{$step='Complete the firmware, driver, policy and Windows component checks that need attention, then click Recheck PC. Fix Windows Settings becomes available when its prerequisites can be verified.'}
                }
            }
            'dma' {
                if(-not $r.DeviceGuard.Known){$step='Open System Information (msinfo32) and check Kernel DMA Protection. Use Vanguard in the system tray to see whether Riot requires IOMMU on this PC.'}
                elseif(@($r.DeviceGuard.Available) -contains 3){$state='Capability detected; activation unverified';$step='Open System Information (msinfo32) and check Kernel DMA Protection, then review Vanguard Pre-Check. A detected DMA capability alone does not show that IOMMU protection is enabled.'}
                else{$state='DMA capability not confirmed';$step='If Vanguard requires IOMMU, follow the manufacturer BIOS instructions to check Intel VT-d or AMD IOMMU. Restart and review Kernel DMA Protection in System Information, then run Recheck PC.'}
            }
            'drivers' {
                if($r.Compatibility.Known -and [int]$r.Compatibility.ConflictCount -gt 0){$state='Driver conflicts recorded';$step='Open Windows Security > Device security > Core isolation details > Review incompatible drivers. Obtain compatible updates from the device manufacturer, restart and run Recheck PC again.'}
                elseif($r.Compatibility.Known){$state='No current-boot conflicts recorded';$step='No driver change is indicated by the current-boot log. If Memory Integrity still will not turn on, review incompatible drivers in Windows Security; this log is not a full compatibility guarantee.'}
                else{$step='Open Windows Security > Device security > Core isolation details and review incompatible drivers. If the Code Integrity log is disabled, ask your administrator to restore its logging before rechecking.'}
            }
            'components' {
                if($row.status -eq 'Pass'){$state='Required components found';$step='No component repair is indicated by this check. Core isolation is built into Windows.'}
                elseif($r.Components.Known -and -not $r.Components.Present){$state='Required components missing';$step='Use the Suite Repair, Reset & Runtime Tools to run DISM and SFC, restart, then run Recheck PC. If a custom Windows image removed these components, use a supported Windows repair installation.'}
                else{$step='Run Recheck PC as administrator. If Windows still cannot report its security components, run DISM and SFC from the Suite repair tools, restart and recheck.'}
            }
            'policy' {
                $policyUnknown=$false
                foreach($id in @('policyVbs','policyHvci','policyPlatform','mdmVbs','mdmHvci','vbsLock','hvciLock','mandatory')){if(-not $r.Registry.$id.Known){$policyUnknown=$true}}
                if($row.status -eq 'Pass'){$state='No blocking policy found';$step='No action needed for this check. Existing supported policies and stronger security requirements are preserved.'}
                elseif($policyUnknown){$step='Run Recheck PC as administrator. If security policies still cannot be read, ask the PC administrator to review the Windows Device Guard and Memory Integrity policies.'}
                else{$state='Policy or security lock needs review';$step='Ask the PC administrator to review the Device Guard and Memory Integrity policies or firmware security lock. The checker will not bypass or remove those protections.'}
            }
            {$_ -like 'boot-*'} {
                $name=$row.id.Substring(5);$element=$r.Boot.Elements.$name
                if(-not $r.Boot.Known){$step='Run Recheck PC again as administrator. If the current boot entry cannot be read, have the administrator review Windows boot configuration before attempting a repair.'}
                elseif($row.fixable){
                    $state=if($name -eq 'hypervisorlaunchtype'){'Hypervisor launch needs enabling'}elseif($name -eq 'testsigning'){'Test-signing override on'}else{'Integrity-check bypass on'}
                    $step='Click Fix Windows Settings to correct this current-entry boot setting, restart Windows, then click Recheck PC.'
                }
                elseif($row.status -eq 'NeedsFix'){
                    $state=if($name -eq 'hypervisorlaunchtype'){'Hypervisor launch disabled'}elseif($name -eq 'testsigning'){'Test-signing override on'}else{'Integrity-check bypass on'}
                    if($r.Pending.Required){$step='Restart Windows first, then click Recheck PC before changing boot settings.'}
                    elseif(-not $r.BitLocker.Known -or $r.BitLocker.ProtectionOn){$step='Review the Drive encryption and boot changes check with the PC administrator and have the BitLocker recovery key available. Then recheck; this tool will not suspend encryption protection.'}
                    else{$step='Resolve the security prerequisite checks that need attention, then click Recheck PC. Have the administrator review this boot setting if repair remains unavailable.'}
                }
                elseif(-not $element.Exists){$state='No explicit override';$step='No explicit override needs changing on this boot entry. Inherited flags are not audited; follow Riot troubleshooting if Vanguard still reports a boot security restriction.'}
                elseif($name -eq 'hypervisorlaunchtype'){$state='Hypervisor launch enabled';$step='No boot setting change needed. Restart after any recent repair and use the VBS check to confirm the protection is actually running.'}
                elseif($name -eq 'testsigning'){$state='Test-signing override off';$step='No action needed for this explicit boot setting. Restart after any recent change, then recheck Vanguard.'}
                else{$state='Integrity-check bypass off';$step='No action needed for this explicit boot setting. Restart after any recent change, then recheck Vanguard.'}
            }
            'encryption' {
                if(-not $r.BitLocker.Known){$step='Open Manage BitLocker or Settings > Privacy & security > Device encryption to review protection status. Have the recovery key available and ask the administrator to review boot changes.'}
                elseif($r.BitLocker.ProtectionOn){$state='BitLocker protection on';$step='Keep drive protection enabled and the recovery key available. If a boot setting needs repair, review it with the PC administrator; the checker does not suspend BitLocker.'}
                else{$state='Protection does not block boot repair';$step='No encryption change is needed for this checker. This result does not mean the drive is unencrypted; it only confirms protection is not blocking the supported boot repair.'}
            }
            {$_ -like 'service-*'} {
                $name=$row.id.Substring(8);$service=$r.Services.$name
                if(-not $service.Known){$step=if($name -eq 'HvHost'){'Open Services (services.msc) and check HV Host Service, then run Recheck PC as administrator.'}else{'Check Riot Vanguard in Installed apps and launch the Riot client. If service status still cannot be read, use Riot official Vanguard troubleshooting and run Recheck PC again.'}}
                elseif(-not $service.Exists){
                    $state='Not installed or missing'
                    $step=if($name -eq 'HvHost'){'Use the Suite repair tools to run DISM and SFC, restart, then run Recheck PC. A custom Windows image may need a supported repair installation.'}else{'Install or repair VALORANT through the official Riot client so it installs Riot Vanguard, then restart and click Recheck PC. Follow Riot official reinstall guidance if Vanguard is already listed but incomplete.'}
                }
                elseif([int]$service.Start -eq 4){
                    $state='Disabled'
                    if($row.fixable){$step='Click Fix Windows Settings to allow this installed service to start when needed, restart, then click Recheck PC.'}
                    elseif($name -eq 'vgk'){$step='Use the official Riot client and Riot Vanguard reinstall guidance, then restart and click Recheck PC. The checker does not change the Vanguard driver boot mode.'}
                    elseif($r.Pending.Required){$step='Restart Windows first, then click Recheck PC before repairing this service.'}
                    else{$step='Resolve the security prerequisite checks that need attention, then click Recheck PC to see whether this service can be repaired.'}
                }
                elseif($service.Running){$state='Running';$step='No action needed for this service check.'}
                else{
                    $state='Not running; allowed to start'
                    $step=if($name -eq 'HvHost'){'No forced start is needed. Windows can start this service when required; use the VBS check to verify the protection after restarting.'}else{'Launch VALORANT through the Riot client. A stopped component can be normal with optional Vanguard on-demand mode; check Vanguard in the system tray if the game reports an error.'}
                }
            }
            'restart' {
                if($row.status -eq 'RestartRequired'){$state='Restart required';$step='Save your work and restart Windows manually, then reopen the Suite and click Recheck PC. A configured setting is not verified as running until the new check confirms it.'}
                elseif(-not $r.Pending.Known){$step='Finish any Windows Update or installer work, restart Windows, then click Recheck PC to confirm the restart state.'}
                else{$state='No pending restart detected';$step='No restart is indicated by this check. Restart after any new security repair and check again before testing the game.'}
            }
            'precheck' {
                if(-not $r.Platform.Known){$state='Optional mode; eligibility unverified';$step='Use Vanguard in the system tray to check optional on-demand eligibility. It needs Windows 11 25H2 or newer plus its security requirements; it is not required for every VALORANT installation.'}
                elseif([int]$r.Platform.Build -ge 26200){$state='Optional mode; version baseline met';$step='Open Vanguard in the system tray and run Pre-Check for its final eligibility decision. This Windows version check alone does not confirm on-demand mode is enabled.'}
                else{$state='Optional mode needs newer Windows';$step='For optional on-demand mode, update to Windows 11 25H2 or newer and check Vanguard Pre-Check. Do not treat this optional version requirement as a universal requirement to play VALORANT.'}
            }
            'backup' {$state='Repair backup could not be verified';$step='Have the saved repair backup reviewed before another repair or restore. Do not delete it to bypass the validation; other Windows checks remain available.'}
        }
        if($RepairBlockedBy -ne '' -and $row.status -eq 'NeedsFix' -and ($row.id -in @('vbs','hvci') -or $row.id -like 'boot-*' -or $row.id -like 'service-*')){
            if($RepairBlockedBy -eq 'SavedRestart'){$step='Restart Windows to finish the previous repair or restore, then click Recheck PC before attempting another repair.'}
            else{$step='Have the Previous repair backup check resolved, then click Recheck PC. Repair remains unavailable while its saved backup cannot be verified.'}
        }
        $row.stateLabel=$state;$row.nextStep=$step
    }
}

function ConvertTo-TaC9VcReport {
    param([Parameter(Mandatory=$true)]$RawState)
    $r=$RawState;$plan=Get-TaC9VcRepairPlan $r;$rows=New-Object System.Collections.Generic.List[object]
    $ids=@($plan.ops|ForEach-Object {$_.Id})
    $vbs=$r.DeviceGuard.Known -and $r.DeviceGuard.VbsStatus -eq 2
    $hvci=$r.DeviceGuard.Known -and @($r.DeviceGuard.Running) -contains 2
    $windowsStatus=if(-not $r.Platform.Known){'Unknown'}elseif(-not $r.Platform.Client -or $r.Platform.Architecture -notmatch '^(AMD64|x64|64-bit)$'){'Unsupported'}elseif($r.Platform.Build -lt 19045){'NeedsFix'}else{'Pass'}
    $rows.Add((New-TaC9VcRow 'windows' 'Windows version' $windowsStatus "$($r.Platform.Version) - build $($r.Platform.Build)" 'This checks the general Windows baseline. Follow the exact Windows build specified by any Vanguard restriction; some restrictions require Windows 11 24H2 or newer.' $false 'System'))
    $firmwareStatus=if(-not $r.Firmware.Known -or -not $r.Firmware.SecureBootKnown){'Unknown'}elseif(-not $r.Firmware.Uefi -or -not $r.Firmware.SecureBoot){'BiosRequired'}else{'Pass'}
    $rows.Add((New-TaC9VcRow 'firmware' 'UEFI and Secure Boot' $firmwareStatus $(if($firmwareStatus -eq 'Pass'){'UEFI; Secure Boot enabled'}else{'Needs verification or firmware setup'}) 'Enable Secure Boot in the PC manufacturer firmware settings. The checker does not convert disks, change firmware, or clear security keys.'))
    $tpmStatus=if(-not $r.Tpm.Known){'Unknown'}elseif(-not $r.Tpm.Present -or -not $r.Tpm.Version2 -or -not $r.Tpm.Enabled){'BiosRequired'}elseif(-not $r.Tpm.Ready){'NeedsFix'}else{'Pass'}
    $rows.Add((New-TaC9VcRow 'tpm' 'TPM 2.0' $tpmStatus $(if($tpmStatus -eq 'Pass'){'Present, enabled and ready'}else{'TPM 2.0 readiness not confirmed'}) 'Use Windows Security and manufacturer guidance to enable or prepare TPM 2.0. This repair never clears the TPM.'))
    $virtualStatus=if($plan.virtualizationConfirmed){'Pass'}elseif(-not $r.Cpu.Known){'Unknown'}else{'BiosRequired'}
    $rows.Add((New-TaC9VcRow 'virtualization' 'CPU virtualization' $virtualStatus $(if($vbs){'Confirmed by running VBS'}elseif($plan.virtualizationConfirmed){'Firmware virtualization and SLAT available'}else{'Not confirmed'}) 'A running VBS environment takes priority over CPU flags hidden by the active hypervisor. Otherwise, enable Intel VT-x or AMD SVM in firmware.'))
    foreach($pair in @(@('vbs','Virtualization-based Security',$vbs),@('hvci','Memory Integrity / HVCI',$hvci))){
        $id=$pair[0];$running=[bool]$pair[2];$setting=$r.Registry.$id
        $configured=($setting.Known -and $setting.Exists -and $setting.Kind -eq 'DWord' -and [int]$setting.Value -eq 1) -or ($id -eq 'hvci' -and @($r.DeviceGuard.Configured) -contains 2) -or ($id -eq 'vbs' -and $r.DeviceGuard.VbsStatus -eq 1)
        $status=if($running){'Pass'}elseif(-not $r.DeviceGuard.Known){'Unknown'}elseif($configured){'RestartRequired'}else{'NeedsFix'}
        $detail=if($running){'Windows reports this protection running now.'}elseif($configured){'Requested but not running. Restart and check again. If it remains off, review firmware, drivers and Windows components; a configured registry value is not proof of protection.'}else{'Repair can enable supported Windows settings after its hardware, policy and driver checks. A restart and a new check are required.'}
        $rows.Add((New-TaC9VcRow $id $pair[1] $status $(if($running){'Running'}elseif($configured){'Configured; not running'}else{'Not running'}) $detail ($ids -contains $id)))
    }
    $dmaStatus=if(-not $r.DeviceGuard.Known){'Unknown'}else{'Info'}
    $rows.Add((New-TaC9VcRow 'dma' 'IOMMU / DMA protection' $dmaStatus $(if($r.DeviceGuard.Known -and @($r.DeviceGuard.Available) -contains 3){'DMA protection capability reported'}else{'DMA capability not confirmed'}) 'AvailableSecurityProperties reports capability, not proof that firmware IOMMU or Kernel DMA Protection is enabled. Check System Information and Vanguard Pre-Check; enable Intel VT-d or AMD IOMMU in firmware when Riot requires it.'))
    $driverStatus=if($hvci){'Info'}elseif(-not $r.Compatibility.Known){'Unknown'}elseif($r.Compatibility.ConflictCount -gt 0){'NeedsFix'}else{'Info'}
    $rows.Add((New-TaC9VcRow 'drivers' 'Memory Integrity driver review' $driverStatus $(if($r.Compatibility.Known){"$($r.Compatibility.ConflictCount) current-boot conflict event(s)"}else{'Compatibility check incomplete'}) ($r.Compatibility.Detail+' Review incompatible drivers in Windows Security. No recorded event does not certify every driver. The repair does not remove drivers.')))
    $componentStatus=if(-not $r.Components.Known){'Unknown'}elseif(-not $r.Components.Present){'Missing'}elseif(-not $r.DeviceGuard.Known){'Unknown'}else{'Pass'}
    $rows.Add((New-TaC9VcRow 'components' 'Windows security components' $componentStatus $(if($r.Components.Present){'Security files found'}else{'Required security files are missing or unknown'}) 'Core isolation is part of Windows, not a separate app to install. If components were removed from a custom ISO, use the Suite DISM/SFC tools and check again; a supported Windows repair installation may be needed. Missing Windows Security UI alone does not prove the security engine is absent.'))
    $rows.Add((New-TaC9VcRow 'policy' 'Security policies and firmware locks' $(if($plan.policyOkay){'Pass'}else{'NeedsFix'}) $(if($plan.policyOkay){'No blocking policy or lock found'}else{'Administrator review required'}) 'Existing policy, UEFI lock, mandatory security and stronger DMA requirements are preserved. Repair does not bypass managed restrictions.'))
    foreach($name in @('hypervisorlaunchtype','testsigning','nointegritychecks')){
        $element=$r.Boot.Elements.$name
        $bad=if($name -eq 'hypervisorlaunchtype'){$element.Exists -and [int]$element.Value -eq 0}else{$element.Exists -and [bool]$element.Value}
        $status=if(-not $r.Boot.Known){'Unknown'}elseif($bad){'NeedsFix'}elseif(-not $element.Exists -and ($name -ne 'hypervisorlaunchtype' -or -not $vbs)){'Info'}else{'Pass'}
        $value=if(-not $r.Boot.Known){'Could not read current boot entry'}elseif(-not $element.Exists){'No explicit override'}else{[string]$element.Value}
        $rows.Add((New-TaC9VcRow "boot-$name" "Boot setting: $name" $status $value 'Only explicit values on the current Windows boot entry are checked; inherited flags are not audited. Supported repairs enable hypervisor launch and turn off explicit test-signing or integrity-check bypass. Restart afterward.' ($ids -contains "boot-$name") 'Boot'))
    }
    $rows.Add((New-TaC9VcRow 'encryption' 'Drive encryption and boot changes' 'Info' $(if(-not $r.BitLocker.Known){'Protection state could not be confirmed'}elseif($r.BitLocker.ProtectionOn){'BitLocker protection is active'}else{'Encryption protection does not block boot repair'}) 'Boot changes are skipped while encryption protection is active or unknown. Keep your recovery key available and review boot changes with your administrator. The checker never suspends or decrypts a drive.' $false 'Boot'))
    foreach($name in @('HvHost','vgc','vgk')){
        $service=$r.Services.$name
        $status=if(-not $service.Known){'Unknown'}elseif(-not $service.Exists){'Missing'}elseif([int]$service.Start -eq 4){'NeedsFix'}elseif($service.Running){'Pass'}else{'Info'}
        $detail=if($name -eq 'vgk'){'Vanguard driver startup is managed by Riot. A stopped driver can be normal with optional on-demand Pre-Check. Launch Riot or use its official Vanguard repair; this tool never changes the driver boot mode.'}elseif($name -eq 'vgc'){'The repair only allows an already installed disabled Vanguard service to start on demand. A stopped on-demand service is not automatically a fault. Missing Vanguard must be installed or repaired through Riot.'}else{'The repair can return an installed disabled HV Host service to Manual. It does not force services to run or enable every Hyper-V guest service.'}
        $rows.Add((New-TaC9VcRow "service-$name" $(if($name -eq 'HvHost'){'HV Host service'}else{"Vanguard $name"}) $status $(if(-not $service.Exists){'Not found or unknown'}elseif($service.Start -eq 4){'Disabled'}elseif($service.Running){'Running'}else{'Stopped; allowed to start'}) $detail ($ids -contains "service-$name") 'Services'))
    }
    $restart=$r.Pending.Required -or @($rows|Where-Object {$_.status -eq 'RestartRequired'}).Count -gt 0
    $rows.Add((New-TaC9VcRow 'restart' 'Restart status' $(if(-not $r.Pending.Known){'Unknown'}elseif($restart){'RestartRequired'}else{'Pass'}) $(if($restart){'Restart and check again'}else{'No pending Windows restart found'}) 'Restart manually after security changes. The checker never restarts the PC automatically.' $false 'System'))
    $rows.Add((New-TaC9VcRow 'precheck' 'Optional Vanguard on-demand mode' 'Info' $(if($r.Platform.Known -and $r.Platform.Build -ge 26200){'Windows version baseline for Pre-Check is met'}else{'Pre-Check needs Windows 11 25H2 or newer'}) 'On-demand Pre-Check is optional. Its additional Windows version and security requirements are not a universal requirement for launching VALORANT. Use Vanguard in the system tray for the final eligibility decision.' $false 'Riot verification'))
    $attention=@($rows|Where-Object {$_.status -in @('NeedsFix','BiosRequired','Missing','Unknown','Unsupported')}).Count
    $summary=if($attention -gt 0){"$attention check(s) need attention. $(@($plan.ops).Count) supported Windows change(s) can be attempted."}elseif($restart){'Restart Windows and check again to verify protections are running.'}else{'Windows checks completed. Launch VALORANT or Vanguard Pre-Check to verify Riot accepts this PC.'}
    $report=[pscustomobject]@{schema=1;checkedAt=[DateTime]::UtcNow.ToString('o');summary=$summary;rows=@($rows.ToArray());backupAvailable=$false;backupId=$null;restartRequired=[bool]$restart;gameLaunchVerified=$false}
    Set-TaC9VcChecklistGuidance -Report $report -RawState $r
    $report
}

function Assert-TaC9VcAdmin {
    $identity=[Security.Principal.WindowsIdentity]::GetCurrent()
    try{if(-not (New-Object Security.Principal.WindowsPrincipal($identity)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){throw 'Run the Suite as administrator to repair or restore Windows settings.'}}finally{$identity.Dispose()}
}

function Get-TaC9VcIdentity {
    $machine=Get-TaC9VcRegistry 'HKLM:\SOFTWARE\Microsoft\Cryptography' 'MachineGuid'
    if(-not $machine.Exists -or [string]::IsNullOrWhiteSpace([string]$machine.Value)){throw 'Windows installation identity is unavailable.'}
    [pscustomobject]@{machineGuid=[string]$machine.Value;windowsDirectory=[IO.Path]::GetFullPath($env:WINDIR).TrimEnd('\').ToUpperInvariant()}
}

function Get-TaC9VcBackupRoot {
    if([string]::IsNullOrWhiteSpace($env:ProgramData)){throw 'Windows program data directory is unavailable.'}
    Join-Path $env:ProgramData 'TaC9\ValorantChecker\Backups'
}

function Initialize-TaC9VcBackupRoot {
    $root=Get-TaC9VcBackupRoot
    if(-not(Test-Path -LiteralPath $root)){New-Item -ItemType Directory -Path $root -Force -ErrorAction Stop|Out-Null}
    $item=Get-Item -LiteralPath $root -ErrorAction Stop
    if(($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0){throw 'The checker backup directory cannot be a link.'}
    $acl=New-Object Security.AccessControl.DirectorySecurity
    $acl.SetAccessRuleProtection($true,$false)
    foreach($sid in @('S-1-5-18','S-1-5-32-544')){
        $rule=New-Object Security.AccessControl.FileSystemAccessRule((New-Object Security.Principal.SecurityIdentifier($sid)),'FullControl','ContainerInherit,ObjectInherit','None','Allow')
        $acl.AddAccessRule($rule)
    }
    Set-Acl -LiteralPath $root -AclObject $acl -ErrorAction Stop
    $root
}

function Get-TaC9VcHash {
    param([string]$Text)
    $sha=[Security.Cryptography.SHA256]::Create()
    try{([BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($Text)))).Replace('-','').ToLowerInvariant()}finally{$sha.Dispose()}
}

function Write-TaC9VcAtomic {
    param([string]$Path,$Value)
    # Payload and its digest are one atomic file, avoiding detached-journal hash crash windows.
    $payload=ConvertTo-Json -InputObject $Value -Depth 18 -Compress
    $envelope=[ordered]@{schema=1;payload=$payload;sha256=(Get-TaC9VcHash $payload)}|ConvertTo-Json -Depth 3 -Compress
    $temporary=$Path+'.'+[guid]::NewGuid().ToString('N')+'.tmp'
    $previous=$temporary+'.previous'
    $stream=$null
    try{
        $bytes=[Text.Encoding]::UTF8.GetBytes($envelope)
        $stream=New-Object IO.FileStream($temporary,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None,4096,[IO.FileOptions]::WriteThrough)
        $stream.Write($bytes,0,$bytes.Length);$stream.Flush($true);$stream.Dispose();$stream=$null
        if(Test-Path -LiteralPath $Path){[IO.File]::Replace($temporary,$Path,$previous)}else{[IO.File]::Move($temporary,$Path)}
    }finally{if($stream){$stream.Dispose()};foreach($artifact in @($temporary,$previous)){if(Test-Path -LiteralPath $artifact){Remove-Item -LiteralPath $artifact -Force -ErrorAction SilentlyContinue}}}
}

function Read-TaC9VcEnvelope {
    param([string]$Path)
    $item=Get-Item -LiteralPath $Path -ErrorAction Stop
    if($item.Length -gt 1048576 -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0){throw 'Backup file is outside the allowed size or file type.'}
    $envelope=[IO.File]::ReadAllText($item.FullName)|ConvertFrom-Json -ErrorAction Stop
    if($envelope.schema -ne 1 -or [string]$envelope.sha256 -cne (Get-TaC9VcHash ([string]$envelope.payload))){throw 'Backup integrity verification failed.'}
    $envelope.payload|ConvertFrom-Json -ErrorAction Stop
}

function Assert-TaC9VcSnapshot {
    param($Snapshot,$Journal)
    if($Snapshot.schema -ne 1 -or $Snapshot.profile -ne 'TaC9ValorantWindowsRepair' -or $Snapshot.id -notmatch '^[0-9a-f]{32}$'){throw 'Unrecognized checker backup.'}
    $identity=Get-TaC9VcIdentity
    if($Snapshot.identity.machineGuid -ne $identity.machineGuid -or $Snapshot.identity.windowsDirectory -ne $identity.windowsDirectory){throw 'The backup belongs to another Windows installation.'}
    if(@($Snapshot.ops).Count -gt 10){throw 'The backup contains too many operations.'}
    $seen=@{}
    foreach($op in @($Snapshot.ops)){
        if($seen.ContainsKey([string]$op.Id)){throw 'Duplicate backup operation.'};$seen[[string]$op.Id]=$true
        switch($op.Type){
            'Registry' {
                if($op.Target -notin @('vbs','platformSecurity','hvci','bootSafeguard','enabledBootId') -or $op.Id -ne $op.Target){throw 'Registry operation is outside the checker scope.'}
                if(-not $op.Before.Known -or ($op.Before.Exists -and $op.Before.Kind -notin @('DWord','QWord','String','ExpandString','MultiString','Binary'))){throw 'Backup registry state is invalid.'}
                if(-not $op.Desired.Known -or -not $op.Desired.Exists -or $op.Desired.Kind -ne 'DWord'){throw 'Invalid desired security setting.'}
                if($op.Target -ne 'enabledBootId' -and [int]$op.Desired.Value -ne 1){throw 'Invalid desired security value.'}
                if($op.Target -eq 'enabledBootId' -and [long]$op.Desired.Value -lt 0){throw 'Invalid boot safeguard value.'}
            }
            'Boot' {
                if($op.Target -notin @('hypervisorlaunchtype','testsigning','nointegritychecks') -or $op.Id -ne ('boot-'+$op.Target) -or $Snapshot.bootIdentifier -notmatch '^\{[0-9a-fA-F-]{36}\}$'){throw 'Boot operation is outside the checker scope.'}
                if(-not $op.Desired.Exists){throw 'Invalid desired boot state.'}
                if($op.Target -eq 'hypervisorlaunchtype'){
                    if([int]$op.Desired.Value -ne 1 -or ($op.Before.Exists -and [int]$op.Before.Value -notin @(0,1))){throw 'Invalid hypervisor boot state.'}
                }elseif($op.Desired.Value -isnot [bool] -or $op.Desired.Value -or ($op.Before.Exists -and $op.Before.Value -isnot [bool])){throw 'Invalid boot integrity state.'}
            }
            'Service' {
                if($op.Target -notin @('HvHost','vgc') -or $op.Id -ne ('service-'+$op.Target) -or -not $op.Before.Known -or -not $op.Before.Exists -or [int]$op.Before.Start -ne 4 -or [int]$op.Desired -ne 3){throw 'Service operation is outside the checker scope.'}
            }
            default{throw 'Unknown backup operation type.'}
        }
    }
    if($Journal.backupId -ne $Snapshot.id -or $Journal.status -notin @('Prepared','Applying','PendingRestart','Failed','Restoring','RestoreFailed','Restored')){throw 'Invalid checker journal.'}
    foreach($list in @('attempted','completed','restored')){
        $unique=@{};foreach($id in @($Journal.$list)){if(-not $seen.ContainsKey([string]$id) -or $unique.ContainsKey([string]$id)){throw 'Journal contains an unknown or duplicate operation.'};$unique[[string]$id]=$true}
    }
    foreach($id in @($Journal.completed)+@($Journal.restored)){if(@($Journal.attempted) -notcontains $id){throw 'Journal completion has no prior attempt.'}}
}

function Get-TaC9VcLatestBackup {
    $root=Get-TaC9VcBackupRoot
    if(-not(Test-Path -LiteralPath $root)){return $null}
    $files=@(Get-ChildItem -LiteralPath $root -Filter '*.snapshot.json' -File -ErrorAction Stop|Sort-Object LastWriteTimeUtc -Descending)
    foreach($file in $files){
        if($file.BaseName -notmatch '^[0-9a-f]{32}\.snapshot$'){continue}
        $id=$file.Name.Substring(0,32);$journalPath=Join-Path $root ($id+'.journal.json')
        # The newest active backup must be valid; never silently restore an older baseline around corruption.
        $snapshot=Read-TaC9VcEnvelope $file.FullName
        $journal=Read-TaC9VcEnvelope $journalPath
        Assert-TaC9VcSnapshot $snapshot $journal
        if($journal.status -eq 'Restored' -or @($journal.attempted).Count -eq 0){continue}
        return [pscustomobject]@{snapshot=$snapshot;journal=$journal;snapshotPath=$file.FullName;journalPath=$journalPath}
    }
    $null
}

function Add-TaC9VcBackupReport {
    param($Report,$RawState)
    $repairBlockedBy=''
    try{
        $backup=Get-TaC9VcLatestBackup
        if($backup){
            $Report.backupAvailable=$true;$Report.backupId=$backup.snapshot.id
        }
        if(Test-TaC9VcSavedRestart ([string]$RawState.Platform.BootTime)){
            $repairBlockedBy='SavedRestart'
            $Report.restartRequired=$true
            foreach($check in $Report.rows){$check.fixable=$false}
            $row=$Report.rows|Where-Object {$_.id -eq 'restart'}|Select-Object -First 1
            $row.status='RestartRequired';$row.value='Restart after the saved repair or restore'
            $Report.summary+=' A repair or restore from this Windows session still needs a restart and recheck.'
        }
    }catch{
        $repairBlockedBy='Backup'
        foreach($row in $Report.rows){$row.fixable=$false}
        $Report.rows+=New-TaC9VcRow 'backup' 'Previous repair backup' 'Unknown' 'Backup could not be validated' 'The existing repair backup could not be verified. Restore and further repair are blocked until it is reviewed.'
        $Report.summary+=' The previous repair backup needs attention.'
    }
    Set-TaC9VcChecklistGuidance -Report $Report -RawState $RawState -RepairBlockedBy $repairBlockedBy
    $Report
}

function Test-TaC9VcSavedRestart {
    param([string]$BootTime)
    if([string]::IsNullOrWhiteSpace($BootTime)){return $false}
    $root=Get-TaC9VcBackupRoot
    if(-not(Test-Path -LiteralPath $root)){return $false}
    foreach($file in @(Get-ChildItem -LiteralPath $root -Filter '*.journal.json' -File -ErrorAction Stop|Sort-Object LastWriteTimeUtc -Descending)){
        if($file.Name -notmatch '^[0-9a-f]{32}\.journal\.json$'){continue}
        $journal=Read-TaC9VcEnvelope $file.FullName
        $snapshot=Read-TaC9VcEnvelope (Join-Path $root ($file.Name.Substring(0,32)+'.snapshot.json'))
        Assert-TaC9VcSnapshot $snapshot $journal
        if(@($journal.attempted).Count -gt 0 -and [string]$journal.mutationBootTime -eq $BootTime){return $true}
    }
    $false
}

function Test-TaC9VcRestoreSecurityAllowed {
    param($RawState)
    foreach($id in @('policyVbs','policyHvci','policyPlatform','mdmVbs','mdmHvci')){
        $state=$RawState.Registry.$id
        if(-not $state.Known -or $state.Exists){return $false}
    }
    foreach($id in @('vbsLock','hvciLock','mandatory')){
        $state=$RawState.Registry.$id
        if(-not $state.Known -or ($state.Exists -and ($state.Kind -ne 'DWord' -or [int]$state.Value -ne 0))){return $false}
    }
    $true
}

function Get-TaC9ValorantCheckReport {
    [CmdletBinding()]param()
    $raw=Get-TaC9VcRawState
    Add-TaC9VcBackupReport (ConvertTo-TaC9VcReport $raw) $raw
}

function Send-TaC9VcProgress {
    param([scriptblock]$Callback,[int]$Percent,[string]$Stage,[string]$Detail,[string]$State='RUN')
    if($Callback){& $Callback $Percent $Stage $Detail $State|Out-Null}
}

function Get-TaC9VcOperationState {
    param($Operation)
    switch($Operation.Type){
        'Registry'{$d=Get-TaC9VcRegistryDefinitions|Where-Object {$_.Id -eq $Operation.Target}|Select-Object -First 1;Get-TaC9VcRegistry $d.Path $d.Name}
        'Boot'{(Get-TaC9VcBoot).Elements.($Operation.Target)}
        'Service'{Get-TaC9VcService $Operation.Target}
        default{throw 'Unknown operation.'}
    }
}

function Test-TaC9VcOperationState {
    param($Operation,$Actual,$Expected)
    switch($Operation.Type){
        'Registry'{Test-TaC9VcStateEqual $Actual $Expected}
        'Boot'{([bool]$Actual.Exists -eq [bool]$Expected.Exists) -and (-not $Expected.Exists -or $Actual.Value -eq $Expected.Value)}
        'Service'{[bool]$Actual.Known -and [bool]$Actual.Exists -and ([int]$Actual.Start -eq [int]$(if($Expected -is [int] -or $Expected -is [long]){$Expected}else{$Expected.Start}))}
        default{$false}
    }
}

function Set-TaC9VcOperation {
    param($Operation,$State,[string]$BootIdentifier)
    switch($Operation.Type){
        'Registry'{$d=Get-TaC9VcRegistryDefinitions|Where-Object {$_.Id -eq $Operation.Target}|Select-Object -First 1;Set-TaC9VcRegistry $d.Path $d.Name $State}
        'Boot'{Set-TaC9VcBoot $Operation.Target $State $BootIdentifier}
        'Service'{$start=if($State -is [int] -or $State -is [long]){[int]$State}else{[int]$State.Start};Set-TaC9VcService $Operation.Target $start}
        default{throw 'Unknown operation.'}
    }
    if(-not(Test-TaC9VcOperationState $Operation (Get-TaC9VcOperationState $Operation) $State)){throw 'The Windows setting did not match the requested state after writing.'}
}

function Invoke-TaC9ValorantWindowsRepair {
    [CmdletBinding()]param([scriptblock]$ProgressCallback)
    Assert-TaC9VcAdmin
    Send-TaC9VcProgress $ProgressCallback 5 'Check PC' 'Reading hardware, running protections, driver evidence and Windows policies.'
    $raw=Get-TaC9VcRawState;$beforeReport=ConvertTo-TaC9VcReport $raw
    $previous=Get-TaC9VcLatestBackup
    if(Test-TaC9VcSavedRestart ([string]$raw.Platform.BootTime)){
        return [pscustomobject]@{success=$false;message='Restart and recheck the previous repair or restore before applying another one.';report=(Add-TaC9VcBackupReport $beforeReport $raw);backupId=$(if($previous){$previous.snapshot.id}else{$null});restartRequired=$true;changes=@();failures=@('Previous repair or restore is awaiting a restart.')}
    }
    $plan=Get-TaC9VcRepairPlan $raw
    foreach($note in $plan.blocked){Send-TaC9VcProgress $ProgressCallback 15 'Review' $note 'WARN'}
    if(@($plan.ops).Count -eq 0){
        $attention=@($beforeReport.rows|Where-Object {$_.status -in @('NeedsFix','Missing','Unknown','BiosRequired','Unsupported')}).Count -gt 0
        return [pscustomobject]@{success=(-not $attention);message='No supported Windows changes are available. Review the checks and required next steps.';report=(Add-TaC9VcBackupReport $beforeReport $raw);backupId=$null;restartRequired=$beforeReport.restartRequired;changes=@();failures=@($plan.blocked)}
    }
    $root=Initialize-TaC9VcBackupRoot;$id=[guid]::NewGuid().ToString('N')
    $snapshot=[pscustomobject]@{schema=1;profile='TaC9ValorantWindowsRepair';id=$id;createdAt=[DateTime]::UtcNow.ToString('o');identity=(Get-TaC9VcIdentity);bootIdentifier=$raw.Boot.Identifier;bootTime=[string]$raw.Platform.BootTime;ops=@($plan.ops)}
    $journal=[pscustomobject]@{backupId=$id;attempted=@();completed=@();restored=@();status='Prepared';mutationBootTime=[string]$raw.Platform.BootTime}
    Assert-TaC9VcSnapshot $snapshot $journal
    $snapshotPath=Join-Path $root ($id+'.snapshot.json');$journalPath=Join-Path $root ($id+'.journal.json')
    Write-TaC9VcAtomic $snapshotPath $snapshot;Write-TaC9VcAtomic $journalPath $journal
    # Verify both files before the first mutation, not just an in-memory backup.
    Assert-TaC9VcSnapshot (Read-TaC9VcEnvelope $snapshotPath) (Read-TaC9VcEnvelope $journalPath)
    $changes=New-Object System.Collections.Generic.List[string];$failures=New-Object System.Collections.Generic.List[string];$index=0;$securityFailed=$false
    foreach($op in $snapshot.ops){
        $index++;$percent=20+[int](65*$index/@($snapshot.ops).Count)
        Send-TaC9VcProgress $ProgressCallback $percent 'Fix Windows Settings' $op.Label
        try{
            if($securityFailed -and ($op.Type -eq 'Registry' -or $op.Id -in @('boot-hypervisorlaunchtype','service-HvHost'))){throw 'Skipped because an earlier security prerequisite could not be saved and verified.'}
            if(-not(Test-TaC9VcOperationState $op (Get-TaC9VcOperationState $op) $op.Before)){throw 'The setting changed after checking. It was not overwritten.'}
            $journal.attempted+=@($op.Id);$journal.status='Applying';Write-TaC9VcAtomic $journalPath $journal
            Set-TaC9VcOperation $op $op.Desired $snapshot.bootIdentifier
            $journal.completed+=@($op.Id);Write-TaC9VcAtomic $journalPath $journal
            $changes.Add($op.Label);Send-TaC9VcProgress $ProgressCallback $percent 'Fix Windows Settings' ($op.Label+' saved and verified; restart required.') 'OK'
        }catch{if($op.Type -eq 'Registry'){$securityFailed=$true};$failures.Add($op.Label+': '+$_.Exception.Message);Send-TaC9VcProgress $ProgressCallback $percent 'Fix Windows Settings' $failures[$failures.Count-1] 'ERROR'}
    }
    $journal.status=if($failures.Count){'Failed'}else{'PendingRestart'};Write-TaC9VcAtomic $journalPath $journal
    Send-TaC9VcProgress $ProgressCallback 95 'Verify' 'Rechecking requested settings and actual running protections separately.'
    $report=Get-TaC9ValorantCheckReport
    $restart=@($journal.attempted).Count -gt 0 -or $report.restartRequired
    $message=if($failures.Count){'Some Windows changes need attention. Review the activity log, restart if changes were made, and run Check PC again.'}else{'Supported Windows changes were saved and verified. Restart, run Check PC again, and launch VALORANT to verify Riot accepts the PC.'}
    Send-TaC9VcProgress $ProgressCallback 100 'Report' $message $(if($failures.Count){'WARN'}else{'OK'})
    [pscustomobject]@{success=($failures.Count -eq 0);message=$message;report=$report;backupId=$id;restartRequired=[bool]$restart;changes=@($changes.ToArray());failures=@($failures.ToArray())}
}

function Invoke-TaC9ValorantWindowsRestore {
    [CmdletBinding()]param([scriptblock]$ProgressCallback)
    Assert-TaC9VcAdmin
    Send-TaC9VcProgress $ProgressCallback 5 'Restore' 'Validating the latest repair backup and its Windows installation identity.'
    $backup=Get-TaC9VcLatestBackup
    if(-not $backup){return [pscustomobject]@{success=$false;message='No verified Windows repair backup is available.';report=(Get-TaC9ValorantCheckReport);backupId=$null;restartRequired=$false;changes=@();failures=@('No verified backup.') }}
    $snapshot=$backup.snapshot;$journal=$backup.journal
    $restoreRaw=Get-TaC9VcRawState
    $restoreSecurity=Test-TaC9VcRestoreSecurityAllowed $restoreRaw
    $ops=@($snapshot.ops|Where-Object {@($journal.attempted) -contains $_.Id -and @($journal.restored) -notcontains $_.Id});[array]::Reverse($ops)
    $changes=New-Object System.Collections.Generic.List[string];$failures=New-Object System.Collections.Generic.List[string];$index=0
    $journal.status='Restoring';$journal.mutationBootTime=[string]$restoreRaw.Platform.BootTime;Write-TaC9VcAtomic $backup.journalPath $journal
    foreach($op in $ops){
        $index++;$percent=10+[int](75*$index/[Math]::Max(1,$ops.Count))
        Send-TaC9VcProgress $ProgressCallback $percent 'Restore' $op.Label
        try{
            $current=Get-TaC9VcOperationState $op
            if(-not(Test-TaC9VcOperationState $op $current $op.Before)){
                if(-not(Test-TaC9VcOperationState $op $current $op.Desired)){throw 'The setting changed outside this repair. It was preserved instead of overwritten.'}
                if(($op.Type -eq 'Registry' -or $op.Id -eq 'boot-hypervisorlaunchtype') -and -not $restoreSecurity){throw 'A managed policy, security lock or unreadable security policy now protects these settings. Restore will not weaken it.'}
                if($op.Type -eq 'Boot'){
                    if(-not $restoreRaw.BitLocker.Known -or $restoreRaw.BitLocker.ProtectionOn){throw 'Boot restore needs encryption protection review. No BitLocker protection was suspended.'}
                }
                Set-TaC9VcOperation $op $op.Before $snapshot.bootIdentifier
            }
            $journal.restored+=@($op.Id);Write-TaC9VcAtomic $backup.journalPath $journal
            $changes.Add($op.Label);Send-TaC9VcProgress $ProgressCallback $percent 'Restore' ($op.Label+' restored and verified.') 'OK'
        }catch{$failures.Add($op.Label+': '+$_.Exception.Message);Send-TaC9VcProgress $ProgressCallback $percent 'Restore' $failures[$failures.Count-1] 'ERROR'}
    }
    $journal.status=if($failures.Count){'RestoreFailed'}else{'Restored'};Write-TaC9VcAtomic $backup.journalPath $journal
    $report=Get-TaC9ValorantCheckReport
    $restart=$changes.Count -gt 0 -or $report.restartRequired
    if($restart){$report.restartRequired=$true;$row=$report.rows|Where-Object {$_.id -eq 'restart'}|Select-Object -First 1;$row.status='RestartRequired';$row.value='Restart after restoring Windows settings'}
    Set-TaC9VcChecklistGuidance -Report $report -RawState $restoreRaw -RepairBlockedBy $(if($restart){'SavedRestart'}else{''})
    $message=if($failures.Count){'Restore needs attention. Changes made outside the repair were preserved; review the activity log.'}else{'The attempted Windows changes were restored to their saved values. Restart and check again.'}
    Send-TaC9VcProgress $ProgressCallback 100 'Report' $message $(if($failures.Count){'WARN'}else{'OK'})
    [pscustomobject]@{success=($failures.Count -eq 0);message=$message;report=$report;backupId=$snapshot.id;restartRequired=[bool]$restart;changes=@($changes.ToArray());failures=@($failures.ToArray())}
}
