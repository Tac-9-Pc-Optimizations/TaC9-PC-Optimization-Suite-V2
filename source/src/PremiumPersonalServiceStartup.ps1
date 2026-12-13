# Startup-only preferences for positively identified inbox Windows services.
# Loading these definitions does not open or modify any service.
function Initialize-TaC9RpsServiceStartupApi {
    if ('TaC9.ServiceStartupConfig' -as [type]) { return }
    Add-Type -ErrorAction Stop -TypeDefinition @'
using System;
using System.ComponentModel;
using System.Runtime.InteropServices;
namespace TaC9 {
    public sealed class ServiceStartupConfig : IDisposable {
        const uint QueryConfig=1, ChangeConfig=2, NoChange=0xffffffff;
        IntPtr manager, service;
        [DllImport("advapi32.dll", CharSet=CharSet.Unicode, SetLastError=true)]
        static extern IntPtr OpenSCManager(string machine, string database, uint access);
        [DllImport("advapi32.dll", CharSet=CharSet.Unicode, SetLastError=true)]
        static extern IntPtr OpenService(IntPtr manager,string name,uint access);
        [DllImport("advapi32.dll", SetLastError=true)]
        static extern bool CloseServiceHandle(IntPtr handle);
        [DllImport("advapi32.dll", CharSet=CharSet.Unicode, SetLastError=true)]
        static extern bool QueryServiceConfig(IntPtr service,IntPtr buffer,uint size,out uint needed);
        [DllImport("advapi32.dll", CharSet=CharSet.Unicode, SetLastError=true)]
        static extern bool ChangeServiceConfig(IntPtr service,uint type,uint start,uint error,string binary,
            string group,IntPtr tag,string dependencies,string account,string password,string displayName);
        [DllImport("advapi32.dll", CharSet=CharSet.Unicode, SetLastError=true)]
        static extern bool QueryServiceConfig2(IntPtr service,uint level,out int value,uint size,out uint needed);
        [DllImport("advapi32.dll", CharSet=CharSet.Unicode, SetLastError=true)]
        static extern bool ChangeServiceConfig2(IntPtr service,uint level,ref int value);
        public ServiceStartupConfig(string name,bool writable) {
            manager=OpenSCManager(null,null,1);
            if(manager==IntPtr.Zero) throw new Win32Exception(Marshal.GetLastWin32Error());
            service=OpenService(manager,name,writable ? QueryConfig | ChangeConfig : QueryConfig);
            if(service==IntPtr.Zero) {
                int error=Marshal.GetLastWin32Error();
                Dispose();
                throw new Win32Exception(error);
            }
        }
        public int ReadStart() {
            uint bytes;
            QueryServiceConfig(service,IntPtr.Zero,0,out bytes);
            int error=Marshal.GetLastWin32Error();
            if(error!=122 || bytes<12 || bytes>8192) throw new Win32Exception(error);
            IntPtr buffer=Marshal.AllocHGlobal((int)bytes);
            try {
                if(!QueryServiceConfig(service,buffer,bytes,out bytes)) throw new Win32Exception(Marshal.GetLastWin32Error());
                return Marshal.ReadInt32(buffer,4);
            } finally { Marshal.FreeHGlobal(buffer); }
        }
        public bool ReadDelayed() {
            int value;
            uint needed;
            if(!QueryServiceConfig2(service,3,out value,4,out needed)) throw new Win32Exception(Marshal.GetLastWin32Error());
            return value!=0;
        }
        public void SetStart(int start) {
            if(start<2 || start>4) throw new ArgumentOutOfRangeException("start");
            if(!ChangeServiceConfig(service,NoChange,(uint)start,NoChange,null,null,IntPtr.Zero,null,null,null,null))
                throw new Win32Exception(Marshal.GetLastWin32Error());
        }
        public void SetDelayed(bool enabled) {
            int flag=enabled ? 1 : 0;
            if(!ChangeServiceConfig2(service,3,ref flag)) throw new Win32Exception(Marshal.GetLastWin32Error());
        }
        public void Dispose() {
            if(service!=IntPtr.Zero) { CloseServiceHandle(service); service=IntPtr.Zero; }
            if(manager!=IntPtr.Zero) { CloseServiceHandle(manager); manager=IntPtr.Zero; }
        }
    }
}
'@
}

function Get-TaC9RpsServiceStartupState {
    param([string]$Name)
    Initialize-TaC9RpsServiceStartupApi
    $service=[TaC9.ServiceStartupConfig]::new($Name,$false)
    try {
        $path='HKLM:\SYSTEM\CurrentControlSet\Services\'+$Name
        $start=Get-TaC9RpsRegistry $path 'Start'
        $delay=Get-TaC9RpsRegistry $path 'DelayedAutoStart'
        if (-not $start.Exists -or $start.Kind -ne 'DWord' -or $start.Value -notin @(2,3,4) -or $service.ReadStart() -ne $start.Value) { return }
        if ($delay.Exists -and ($delay.Kind -ne 'DWord' -or $delay.Value -notin @(0,1))) { return }
        if ($start.Value -eq 2 -and $service.ReadDelayed() -ne [bool]$delay.Value) { return }
        [pscustomobject]@{Start=[int]$start.Value; Delayed=[bool]$delay.Value; DelayedExists=[bool]$delay.Exists}
    } finally { $service.Dispose() }
}

function Test-TaC9RpsServiceStartupWritable {
    param([string]$Name)
    Initialize-TaC9RpsServiceStartupApi
    try { $service=[TaC9.ServiceStartupConfig]::new($Name,$true) }
    catch [ComponentModel.Win32Exception] {
        if ($_.Exception.GetBaseException().NativeErrorCode -in @(5,50,87,1060,1072)) { return $false }
        throw
    }
    $service.Dispose()
    return $true
}

function Open-TaC9RpsServiceDelayKey {
    param([string]$Name)
    try {
        # REG_SET_VALUE permits both setting and deleting a named value. The
        # generic writable overload also asks to create subkeys unnecessarily.
        return [Microsoft.Win32.Registry]::LocalMachine.OpenSubKey(
            ('SYSTEM\CurrentControlSet\Services\'+$Name),
            [Microsoft.Win32.RegistryKeyPermissionCheck]::ReadWriteSubTree,
            [Security.AccessControl.RegistryRights]::SetValue)
    } catch [UnauthorizedAccessException] { return $null }
      catch [Security.SecurityException] { return $null }
}

function Write-TaC9RpsServiceStartupState {
    param([string]$Name,$Before,$After)
    # SCM configuration changes leave the running instance, triggers, recovery,
    # dependencies and service ACL alone. The same handle remains open across writes.
    Initialize-TaC9RpsServiceStartupApi
    $skip=[pscustomobject]@{State='WARN';Verified=$false;Touched=$false;Detail=("Skipped Windows service "+$Name+" because its identity or startup settings changed before the write.")}
    try { $service=[TaC9.ServiceStartupConfig]::new($Name,$true) }
    catch [ComponentModel.Win32Exception] {
        if ($_.Exception.GetBaseException().NativeErrorCode -in @(5,50,87,1060,1072)) { return $skip }
        throw
    }
    $metadataKey=$null
    try {
        # Holding the target handle prevents SCM from reusing the service name
        # between the last ownership check and the actual configuration calls.
        $row=@(Get-TaC9RpsServiceReference | Where-Object Name -eq $Name)
        if ($row.Count -ne 1 -or -not (Test-TaC9RpsServiceStartupIdentity $row[0])) { return $skip }
        $prior=Get-TaC9RpsServiceStartupState $Name
        if ($null -eq $prior -or $prior.Start -ne $Before.Start -or $prior.Delayed -ne $Before.Delayed -or $prior.DelayedExists -ne $Before.DelayedExists) {
            return $skip
        }
        if ($Before.Delayed -ne $After.Delayed -or $Before.DelayedExists -ne $After.DelayedExists) {
            $metadataKey=Open-TaC9RpsServiceDelayKey $Name
            if ($null -eq $metadataKey) {
                return [pscustomobject]@{State='WARN';Verified=$false;Touched=$false;Detail=("Skipped "+$Name+" because Windows restricts writing its delayed-start value and the exact original value could not be guaranteed on Restore.")}
            }
        }
        if ($Before.Start -ne $After.Start) { $service.SetStart([int]$After.Start) }
        if ($Before.Delayed -ne $After.Delayed -or ($After.Start -eq 2 -and $service.ReadDelayed() -ne $After.Delayed)) {
            $service.SetDelayed([bool]$After.Delayed)
        }
        # SCM represents false as either an absent DWORD or an explicit zero.
        # Restore the original representation without creating a missing service key.
        $path='SYSTEM\CurrentControlSet\Services\'+$Name
        $raw=Get-TaC9RpsRegistry ('HKLM:\'+$path) 'DelayedAutoStart'
        if ([bool]$raw.Exists -ne $After.DelayedExists -and -not $After.Delayed -and -not [bool]$raw.Value) {
            if ($null -eq $metadataKey) { $metadataKey=Open-TaC9RpsServiceDelayKey $Name }
            if ($null -eq $metadataKey) {
                return [pscustomobject]@{State='WARN';Verified=$false;Touched=$true;DelayMetadataPending=$true;Detail=("Windows accepted the startup mode for "+$Name+" but restricts restoring the exact delayed-start registry value. The backup remains available.")}
            }
            if ($After.DelayedExists) { $metadataKey.SetValue('DelayedAutoStart',0,[Microsoft.Win32.RegistryValueKind]::DWord) }
            else { $metadataKey.DeleteValue('DelayedAutoStart',$false) }
        }
        $readback=Get-TaC9RpsServiceStartupState $Name
        if ($null -eq $readback -or $readback.Start -ne $After.Start -or $readback.Delayed -ne $After.Delayed -or $readback.DelayedExists -ne $After.DelayedExists) {
            throw "Windows did not verify the startup configuration for $Name."
        }
    } finally {
        if ($null -ne $metadataKey) { $metadataKey.Dispose() }
        $service.Dispose()
    }
}

function Test-TaC9RpsXboxServiceProtected {
    param([string]$Name)
    # Windows appends the logon session's hex identifier to per-user instances.
    $baseName=$Name -replace '_[0-9a-f]+$',''
    if ($baseName -match '^(Xbox|Xbl|GamingServices|GameInput)') { return $true }
    return $baseName -in @(
        'BcastDVRUserService','CaptureService',
        'BTAGService','BthAvctpSvc','bthserv','BluetoothUserService','hidserv','RmSvc',
        'DeviceAssociationBrokerSvc','DeviceAssociationService','DevicePickerUserSvc','DevicesFlowUserSvc',
        'DevQueryBroker','DeviceInstall','DeviceSetupManager','DsmSvc','PlugPlay','WudfSvc',
        'wlidsvc','TokenBroker','VaultSvc','cloudidsvc','CredentialEnrollmentManagerUserSvc',
        'AppReadiness','AppXSvc','BITS','ClipSVC','DoSvc','InstallService','LicenseManager',
        'PushToInstall','StateRepository','StorSvc','UsoSvc','WaaSMedicSvc','wuauserv',
        'DusmSvc','iphlpsvc','IpxlatCfgSvc','lltdsvc','QWAVE','WpnService','WpnUserService'
    )
}

function Get-TaC9RpsServiceStartupReferenceMap {
    param([bool]$ValorantCompatible=$false,[bool]$XboxCompatible=$false)
    $plan=Get-TaC9ReviewedPersonalSettingsPlan
    $reserved=@($plan.DisabledServices)+@($plan.HyperVServices)+@('MapsBroker','WSearch')
    $recovery=@{}
    if ($ValorantCompatible) {
        foreach ($dependency in @(Get-TaC9ValorantServicePolicy)) {
            $mode=switch ($dependency.RecoveryStart) {
                'Automatic' { 2 }
                'Manual' { 3 }
                default { throw 'Unrecognized VALORANT service recovery mode.' }
            }
            $recovery[$dependency.Name]=$mode
        }
    }
    $map=@{}
    foreach ($row in @(Get-TaC9RpsServiceReference)) {
        if ($XboxCompatible -and (Test-TaC9RpsXboxServiceProtected $row.Name)) { continue }
        if ($row.Name -in $reserved -or (Test-TaC9RpsServiceProtected $row.Name)) { continue }
        if ($row.Name -notmatch '^[A-Za-z][A-Za-z0-9_.-]{0,127}$' -or $row.Name -match '_[a-f0-9]+$' -or $row.Start -notin @(2,3,4) -or $row.ServiceType -notin @(0x10,0x20,0x50,0x60) -or $map.ContainsKey($row.Name)) {
            throw 'Invalid or duplicate Windows service reference.'
        }
        if ($recovery.ContainsKey($row.Name)) {
            $row=$row.PSObject.Copy()
            $row|Add-Member -NotePropertyName ValorantRecoveryStart -NotePropertyValue $recovery[$row.Name]
        }
        $map[$row.Name]=$row
    }
    return $map
}

function Test-TaC9RpsServiceStartupIdentity {
    param($Reference)
    $identity=Get-TaC9RpsServiceIdentity -Name $Reference.Name
    if ($null -eq $identity) { return $false }
    foreach ($field in @('Name','ServiceType','Image','Dll','ImageComponent','DllComponent')) {
        if ([string]$identity.$field -ine [string]$Reference.$field) { return $false }
    }
    return $true
}

function Test-TaC9RpsExplicitServiceIdentity {
    param([string]$Name,[bool]$AllowRetiredInstance=$false)
    $template='PrintWorkflowUserSvc'
    $instance=$Name -match '^PrintWorkflowUserSvc_[a-f0-9]+$'
    $sourceName=if ($instance) { $template } else { $Name }
    $reference=@(Get-TaC9RpsServiceReference | Where-Object Name -eq $sourceName)
    if ($reference.Count -eq 1) {
        if (-not (Test-TaC9RpsServiceStartupIdentity $reference[0])) { return $false }
        if (-not $instance) { return $true }
    } elseif ($Name -ne 'PrintNotify') {
        # Wermgr.exe is not registered as an inbox service on the reference PC.
        return $false
    }

    $services='HKLM:\SYSTEM\CurrentControlSet\Services\'
    if (-not (Test-Path -LiteralPath ($services+$Name))) { return ($instance -and $AllowRetiredInstance) }
    try {
        $registration=Get-ItemProperty -LiteralPath ($services+$Name) -ErrorAction Stop
        if ($registration.Start -notin @(2,3,4) -or $registration.ErrorControl -eq 3 -or [int]$registration.LaunchProtected -ne 0) { return $false }
        $paramsPath=$services+$Name+'\Parameters'
        $dll=[string]$registration.ServiceDll
        if (Test-Path -LiteralPath $paramsPath) {
            $paramDll=[string](Get-ItemProperty -LiteralPath $paramsPath -ErrorAction Stop).ServiceDll
            if ($dll -and $paramDll -and $paramDll -ine $dll) { return $false }
            if ($paramDll) { $dll=$paramDll }
        }
        if ($instance) {
            $registeredTemplate=Get-ItemProperty -LiteralPath ($services+$template) -ErrorAction Stop
            if (($registration.Type -band (-bnot 0x100)) -ne ($reference[0].ServiceType -bor 128) -or
                $registration.ImagePath -ine $registeredTemplate.ImagePath) { return $false }
            if ($dll -and $dll -ine (Join-Path $env:SystemRoot $reference[0].Dll)) { return $false }
            return $true
        }

        # PrintNotify's inbox driver copy is catalog-signed, but it need not
        # share a hard link with WinSxS. Restrict this exception to the exact
        # PrintConfig module, normal spooler path, host process and print group.
        $hostPath=Join-Path $env:SystemRoot 'System32\svchost.exe'
        if (($registration.Type -band (-bnot 0x100)) -ne 32 -or $registration.ImagePath -notmatch
            ('^\s*"?'+[regex]::Escape($hostPath)+'"?\s+-k\s+print(?:\s+-p)?\s*$')) { return $false }
        $hostComponent=Get-TaC9RpsServiceComponent $hostPath
        if ($null -eq $hostComponent -or $hostComponent.Assembly -ine 'microsoft-windows-services-svchost') { return $false }
        $spoolRoot=Join-Path $env:SystemRoot 'System32\spool\drivers'
        if ($dll -notmatch ('^'+[regex]::Escape($spoolRoot)+'\\(?:x64|W32X86|ARM64)\\3\\PrintConfig\.dll$')) { return $false }
        $file=Get-Item -LiteralPath $dll -ErrorAction Stop
        $signature=Get-AuthenticodeSignature -LiteralPath $file.FullName -ErrorAction Stop
        if ($signature.Status -ne 'Valid' -or $null -eq $signature.SignerCertificate) { return $false }
        $publisher=$signature.SignerCertificate.GetNameInfo([Security.Cryptography.X509Certificates.X509NameType]::SimpleName,$false)
        return ($publisher -in @('Microsoft Windows','Microsoft Windows Publisher') -and
            $file.VersionInfo.OriginalFilename -ieq 'PRINTCONFIG.DLL' -and $file.VersionInfo.CompanyName -eq 'Microsoft Corporation')
    } catch { return $false }
}

function Get-TaC9RpsServiceStartupTarget {
    param($Original,$Reference)
    # DelayedAutoStart only controls Automatic services. Preserve a receiver's
    # dormant flag when setting Manual/Disabled and avoid creating default zeroes.
    $delayed=[bool]$Original.Delayed
    $exists=[bool]$Original.DelayedExists
    if ($Reference.PSObject.Properties['ValorantRecoveryStart']) {
        # A dependency already permitted to start keeps the customer's mode
        # and delay. A disabled service uses the existing policy's fallback.
        $start=[int]$Original.Start
        if ($start -eq 4) {
            $start=[int]$Reference.ValorantRecoveryStart
            if ($start -eq 2) { $delayed=$false }
        }
        return [pscustomobject]@{Start=$start; Delayed=$delayed; DelayedExists=$exists}
    }
    if ($Reference.Start -eq 2 -and [bool]$Reference.Delayed -ne $delayed) {
        $delayed=[bool]$Reference.Delayed
        $exists=($delayed -or [bool]$Reference.DelayedExists)
    }
    [pscustomobject]@{Start=[int]$Reference.Start; Delayed=$delayed; DelayedExists=$exists}
}

function Add-TaC9RpsServiceStartupOperations {
    param($Operations,$Warnings,[bool]$ValorantCompatible=$false,[bool]$XboxCompatible=$false)
    $reference=Get-TaC9RpsServiceStartupReferenceMap $ValorantCompatible $XboxCompatible
    $matched=0
    $skipped=[Collections.Generic.List[string]]::new()
    $planned=0
    foreach ($name in @($reference.Keys | Sort-Object)) {
        $row=$reference[$name]
        try {
            if (-not (Test-TaC9RpsServiceStartupIdentity $row)) { $skipped.Add($name); continue }
            $before=Get-TaC9RpsServiceStartupState $name
            if ($null -eq $before) { $skipped.Add($name); continue }
            $after=Get-TaC9RpsServiceStartupTarget $before $row
            if ($before.Start -eq $after.Start -and $before.Delayed -eq $after.Delayed) { $matched++; continue }
            if (-not (Test-TaC9RpsServiceStartupWritable $name)) { $skipped.Add($name); continue }
            $Operations.Add([pscustomobject]@{Id='service-startup-'+$name; Type='ServiceStartup'; Name=$name; Label="Windows service startup: $name"; Before=$before; After=$after; ValorantCompatible=$ValorantCompatible; XboxCompatible=$XboxCompatible})
            $planned++
        } catch [ComponentModel.Win32Exception] {
            if ($_.Exception.GetBaseException().NativeErrorCode -notin @(5,50,87,1060,1072,124)) { throw }
            $skipped.Add($name)
        } catch [System.UnauthorizedAccessException] { $skipped.Add($name) }
    }
    if ($skipped.Count) { $Warnings.Add(('Windows service startup: {0} missing, protected, or incompatible: {1}.' -f $skipped.Count,($skipped -join ', '))) }
    [pscustomobject]@{Eligible=$reference.Count; Matched=$matched; Planned=$planned; Skipped=$skipped.Count}
}

function Assert-TaC9RpsServiceStartup {
    param($Operation,$Reference,[bool]$ValorantCompatible=$false,[bool]$XboxCompatible=$false)
    if ($null -eq $Reference -or $Operation.Name -cne $Reference.Name -or $Operation.Id -cne ('service-startup-'+$Reference.Name)) { throw 'Out-of-scope Windows service startup target.' }
    if ($Operation.ValorantCompatible -isnot [bool] -or $Operation.ValorantCompatible -ne $ValorantCompatible) { throw 'Windows service startup record does not match the selected VALORANT compatibility mode.' }
    if ((Get-TaC9RpsXboxChoice $Operation) -ne $XboxCompatible -or ($XboxCompatible -and (Test-TaC9RpsXboxServiceProtected $Operation.Name))) { throw 'Windows service startup record does not match the selected Xbox compatibility mode.' }
    foreach ($state in @($Operation.Before,$Operation.After)) {
        if ($null -eq $state -or $state.Start -isnot [ValueType] -or $state.Start -notin @(2,3,4) -or
            $state.Delayed -isnot [bool] -or $state.DelayedExists -isnot [bool] -or ($state.Delayed -and -not $state.DelayedExists)) {
            throw 'Invalid Windows service startup backup.'
        }
    }
    $target=Get-TaC9RpsServiceStartupTarget $Operation.Before $Reference
    if ($Operation.After.Start -ne $target.Start -or $Operation.After.Delayed -ne $target.Delayed -or $Operation.After.DelayedExists -ne $target.DelayedExists -or
        ($Operation.Before.Start -eq $target.Start -and $Operation.Before.Delayed -eq $target.Delayed)) { throw 'Invalid Windows service startup preference.' }
}

function Set-TaC9RpsServiceStartup {
    param($Operation,[bool]$Restore)
    $name=[string]$Operation.Name
    if ($Operation.ValorantCompatible -isnot [bool]) { throw 'Missing Windows service startup compatibility mode.' }
    $xboxCompatible=Get-TaC9RpsXboxChoice $Operation
    $reference=(Get-TaC9RpsServiceStartupReferenceMap $Operation.ValorantCompatible $xboxCompatible)[$name]
    Assert-TaC9RpsServiceStartup $Operation $reference $Operation.ValorantCompatible $xboxCompatible
    $skip=[pscustomobject]@{State='WARN'; Verified=$false; Touched=$false; Detail="Skipped Windows service $name because it disappeared, changed, or Windows protects its startup configuration."}
    try {
        if (-not (Test-TaC9RpsServiceStartupIdentity $reference) -or -not (Test-TaC9RpsServiceStartupWritable $name)) { return $skip }
        $current=Get-TaC9RpsServiceStartupState $name
        if ($null -eq $current) { return $skip }
    } catch [ComponentModel.Win32Exception] {
        if ($_.Exception.GetBaseException().NativeErrorCode -in @(5,50,87,1060,1072,124)) { return $skip }
        throw
    } catch [System.UnauthorizedAccessException] { return $skip }

    $before=$Operation.Before
    $after=$Operation.After
    $target=if ($Restore) { $before } else { $after }
    $desired=[pscustomobject]@{Start=$current.Start; Delayed=$current.Delayed; DelayedExists=$current.DelayedExists}
    if ($before.Start -ne $after.Start) {
        if ($current.Start -notin @($before.Start,$after.Start)) { return $skip }
        $desired.Start=$target.Start
    }
    if ($before.Delayed -ne $after.Delayed) {
        if (($before.Start -eq $after.Start) -and $current.Start -ne $before.Start) { return $skip }
        $desired.Delayed=$target.Delayed
        $desired.DelayedExists=$target.DelayedExists
    }
    if ($Restore -and $Operation.PSObject.Properties['RestoreDelayMetadata'] -and $Operation.RestoreDelayMetadata -and $current.Delayed -eq $before.Delayed) {
        $desired.DelayedExists=$before.DelayedExists
    }
    if ($desired.Start -eq $current.Start -and $desired.Delayed -eq $current.Delayed -and $desired.DelayedExists -eq $current.DelayedExists) {
        return [pscustomobject]@{State='OK'; Verified=$true; Touched=$false}
    }
    $preWriteSkip=Write-TaC9RpsServiceStartupState -Name $name -Before $current -After $desired
    if ($preWriteSkip) { return $preWriteSkip }
    [pscustomobject]@{State='OK'; Verified=$true; Touched=$true}
}
