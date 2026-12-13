# Windows component identities and startup settings for the reviewed service preset.
# Read-only. Resolve a service by its registration and the Windows servicing store.
function Test-TaC9RpsServiceProtected {
    param([string]$Name)
    # The Suite's existing protected services and dual-PC network safeguards.
    $protected = @(
        'Appinfo','AppReadiness','AppXSvc','AudioEndpointBuilder','Audiosrv','BFE','BITS','BrokerInfrastructure','camsvc','cbdhsvc',
        'CDPSvc','CDPUserSvc','CertPropSvc','ClipSVC','cloudidsvc','CoreMessagingRegistrar','CredentialEnrollmentManagerUserSvc',
        'CryptSvc','DcomLaunch','Dhcp','Dnscache','DoSvc','DPS','EapHost','EventLog','EventSystem','FontCache','FontCache3.0.0.0',
        'gpsvc','InstallService','iphlpsvc','KeyIso','KtmRm','LanmanServer','LanmanWorkstation','LicenseManager','LSM',
        'MessagingService','MSDTC','msiserver','NaturalAuthentication','NcbService','NcdAutoSetup','netprofm','Netman',
        'NgcCtnrSvc','NgcSvc','NlaSvc','nsi','OneSyncSvc','PimIndexMaintenanceSvc','PcaSvc','PhoneSvc','PlugPlay',
        'Power','ProfSvc','RpcEptMapper','RpcSs','SamSs','SCardSvr','ScDeviceEnum','Schedule','SCPolicySvc','seclogon',
        'SENS','SessionEnv','ShellHWDetection','StateRepository','StiSvc','SystemEventsBroker','TermService','TimeBrokerSvc',
        'TokenBroker','TrustedInstaller','UmRdpService','UnistoreSvc','UserDataSvc','UserManager','UsoSvc','VaultSvc','W32Time',
        'WaaSMedicSvc','WbioSrvc','Wcmsvc','WdiServiceHost','WdiSystemHost','WebClient','Wecsvc','WFDSConMgrSvc','WiaRpc',
        'WinHttpAutoProxySvc','Winmgmt','WinRM','WlanSvc','wlidsvc','WMPNetworkSvc','WPDBusEnum','WpnService','WpnUserService','wuauserv',
        'fdPHost','FDResPub','SSDPSRV','upnphost'
    )
    # Preserve endpoint protection, security policy, authentication, remote access,
    # recovery, servicing and management settings across machines and editions.
    $security = @(
        'AppIDSvc','AppLockerFltr','BDESVC','ConsentUxUserSvc','dcsvc','DeviceInstall','DeviceGuard','DmEnrollmentSvc','dot3svc',
        'EFS','HealthAttestation','hpatchmon','IKEEXT','LocalKdc','MDCoreSvc',
        'mpssvc','Netlogon','NetSetupSvc','PolicyAgent','RasMan','RemoteAccess','RemoteRegistry','SecurityHealthService',
        'SEMgrSvc','Sense','SharedAccess','ssh-agent','SstpSvc','swprv','VSS','WdNisSvc','WebThreatDefSvc',
        'WebThreatDefUserSvc','WinDefend','WpcMonSvc','wscsvc',
        'AssignedAccessManagerSvc','AxInstSV','dmwappushservice','MSiSCSI','MsKeyboardFilter','shpamsvc',
        'WEPHOSTSVC','WManSvc','ZTHELPER'
    )
    return ($Name -in $protected -or $Name -in $security)
}

function Get-TaC9RpsServiceComponent {
    param([string]$Path)
    if (-not ('TaC9.ServiceComponentLinks' -as [type])) {
        Add-Type -ErrorAction Stop -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Text;
namespace TaC9 {
    public static class ServiceComponentLinks {
        [DllImport("kernel32.dll", CharSet=CharSet.Unicode, SetLastError=true)]
        static extern IntPtr FindFirstFileNameW(string file, uint flags, ref uint length, StringBuilder name);
        [DllImport("kernel32.dll", CharSet=CharSet.Unicode, SetLastError=true)]
        static extern bool FindNextFileNameW(IntPtr handle, ref uint length, StringBuilder name);
        [DllImport("kernel32.dll")]
        static extern bool FindClose(IntPtr handle);
        public static string[] Read(string path) {
            var names=new List<string>();
            var buffer=new StringBuilder(32768);
            uint size=(uint)buffer.Capacity;
            IntPtr handle=FindFirstFileNameW(path,0,ref size,buffer);
            if (handle==new IntPtr(-1)) return names.ToArray();
            try {
                do {
                    names.Add(buffer.ToString());
                    buffer.Length=0;
                    size=(uint)buffer.Capacity;
                    if (names.Count>128) return new string[0];
                } while (FindNextFileNameW(handle,ref size,buffer));
                if (Marshal.GetLastWin32Error()!=38) return new string[0];
                return names.ToArray();
            } finally { FindClose(handle); }
        }
    }
}
'@
    }
    $windowsRoot = [IO.Path]::GetFullPath($env:windir).TrimEnd('\')
    if (-not $Path.StartsWith($windowsRoot+'\', [StringComparison]::OrdinalIgnoreCase)) { return }
    if (-not [IO.File]::Exists($Path)) { return }
    $relative = $Path.Substring($windowsRoot.Length+1).ToLowerInvariant()
    if ($relative -notmatch '^(system32|syswow64|microsoft\.net|servicing)\\' -or $relative -match '(^|\\)(driverstore|drivers|\.\.)(\\|$)') { return }
    # An actual hard link ties this installed file to a specific OS assembly.
    # PE signatures alone also cover legitimate add-on apps and vendor drivers.
    $volumeRoot = [IO.Path]::GetPathRoot($windowsRoot)
    $store = '\' + $windowsRoot.Substring($volumeRoot.Length) + '\WinSxS\'
    $pattern = '^' + [regex]::Escape($store) + '(?:amd64|x86|wow64|arm64|msil|arm64x)_(?<component>[a-z0-9_.-]+)_(?:31bf3856ad364e35|b03f5f7f11d50a3a)_\d+\.\d+\.\d+\.\d+_[^\\]+\\'
    $components = @(foreach ($link in [TaC9.ServiceComponentLinks]::Read($Path)) {
        if ($link -match $pattern -and [IO.Path]::GetFileName($link) -ieq [IO.Path]::GetFileName($Path)) {
            $Matches['component'].ToLowerInvariant()
        }
    })
    $components = @($components | Sort-Object -Unique)
    if ($components.Count -ne 1) { return }
    $signature = Get-AuthenticodeSignature -LiteralPath $Path -ErrorAction Stop
    if ($signature.Status -ne 'Valid' -or $null -eq $signature.SignerCertificate) { return }
    $publisher = $signature.SignerCertificate.GetNameInfo([Security.Cryptography.X509Certificates.X509NameType]::SimpleName,$false)
    if ($publisher -notin @('Microsoft Windows','Microsoft Windows Publisher','Microsoft Corporation','.NET Framework')) { return }
    [pscustomobject]@{ Relative=$relative; Assembly=$components[0] }
}

function Get-TaC9RpsServiceIdentity {
    param([string]$Name)
    if ($Name -notmatch '^[A-Za-z0-9][A-Za-z0-9_.-]{0,100}$' -or $Name -match '_[a-f0-9]+$' -or (Test-TaC9RpsServiceProtected $Name)) { return }
    $key = $null
    try {
        $key = [Microsoft.Win32.Registry]::LocalMachine.OpenSubKey('SYSTEM\CurrentControlSet\Services\'+$Name)
        if ($null -eq $key) { return }
        $type = [int]$key.GetValue('Type',0)
        # Own/shared Windows process services and per-user templates only. Ignore
        # interactive flag 0x100. Exclude drivers, packaged apps and instances.
        if (($type -band (-bnot 0x100)) -notin @(16,32,80,96)) { return }
        if ($key.GetValue('Start',-1) -notin @(2,3,4) -or [int]$key.GetValue('LaunchProtected',0) -ne 0 -or $key.GetValue('ErrorControl',0) -eq 3) { return }
        $raw = [string]$key.GetValue('ImagePath','')
        if ($raw -notmatch '^\s*(?:"(?<image>[^"]+\.exe)"|(?<image>[^"]+?\.exe))(?=\s|$)') { return }
        if (-not [IO.Path]::IsPathRooted($Matches['image'])) { return }
        $binary = [IO.Path]::GetFullPath($Matches['image'])
        $image = Get-TaC9RpsServiceComponent $binary
        if ($null -eq $image) { return }
        $dllPath = [string]$key.GetValue('ServiceDll','')
        $parameters = $key.OpenSubKey('Parameters')
        if ($null -ne $parameters) {
            try {
                $configured = [string]$parameters.GetValue('ServiceDll','')
                if ($dllPath -and $configured -and $configured -ine $dllPath) { return }
                if ($configured) { $dllPath=$configured }
            } finally { $parameters.Dispose() }
        }
        $dll = $null
        if ($dllPath) {
            if (-not [IO.Path]::IsPathRooted($dllPath) -or [IO.Path]::GetExtension($dllPath) -ine '.dll') { return }
            $dll = Get-TaC9RpsServiceComponent ([IO.Path]::GetFullPath($dllPath))
            if ($null -eq $dll) { return }
        } elseif ([IO.Path]::GetFileName($binary) -in @('svchost.exe','dllhost.exe','rundll32.exe','lsass.exe','cmd.exe','powershell.exe','msiexec.exe','mshta.exe','wscript.exe','cscript.exe')) { return }
        $relativeDll = if ($null -ne $dll) { $dll.Relative } else { '' }
        $dllAssembly = if ($null -ne $dll) { $dll.Assembly } else { '' }
        [pscustomobject]@{Name=$Name; ServiceType=($type -band 0x70); Image=$image.Relative; Dll=$relativeDll; ImageComponent=$image.Assembly; DllComponent=$dllAssembly}
    } catch { return } finally { if ($null -ne $key) { $key.Dispose() } }
}

# Captured from the reference Windows 11 installation. Windows-relative paths
# and architecture/version-independent component IDs can be checked on each PC.
# Columns: Name, Start, DelayedAutoStart (- = absent), type, image, DLL, image
# assembly, DLL assembly. A delay flag only affects Automatic startup.
function Get-TaC9RpsServiceReference {
    $rows = @'
AarSvc|3|-|96|system32\svchost.exe|system32\aarsvc.dll|microsoft-windows-services-svchost|microsoft-windows-aarsvc
ADPSvc|3|-|32|system32\svchost.exe|system32\adpsvc.dll|microsoft-windows-services-svchost|microsoft-windows-adpsvc
ALG|3|-|16|system32\alg.exe||microsoft-windows-alg|
AppMgmt|3|-|32|system32\svchost.exe|system32\appmgmts.dll|microsoft-windows-services-svchost|microsoft-windows-g..oftwareinstallation
AppVClient|4|-|16|system32\appvclient.exe||microsoft-windows-a..nagement-appvsystem|
ApxSvc|3|-|16|system32\svchost.exe|system32\apxsvc.dll|microsoft-windows-services-svchost|microsoft-windows-a..xyextension-service
autotimesvc|3|-|16|system32\svchost.exe|system32\autotimesvc.dll|microsoft-windows-services-svchost|microsoft-windows-c..time-service-modern
BcastDVRUserService|3|-|96|system32\svchost.exe|system32\bcastdvruserservice.dll|microsoft-windows-services-svchost|microsoft-media-cap..ternal-broadcastdvr
BluetoothUserService|3|-|96|system32\svchost.exe|system32\microsoft.bluetooth.userservice.dll|microsoft-windows-services-svchost|microsoft-onecoreua..uetooth-userservice
BTAGService|3|-|32|system32\svchost.exe|system32\btagservice.dll|microsoft-windows-services-svchost|microsoft-windows-onecore-bluetooth-hfp
BthAvctpSvc|3|-|32|system32\svchost.exe|system32\bthavctpsvc.dll|microsoft-windows-services-svchost|microsoft-windows-o..ore-bluetooth-avctp
bthserv|3|-|32|system32\svchost.exe|system32\bthserv.dll|microsoft-windows-services-svchost|microsoft-onecore-bluetooth-bthserv
CaptureService|3|-|96|system32\svchost.exe|system32\captureservice.dll|microsoft-windows-services-svchost|microsoft-windows-captureservice
CloudBackupRestoreSvc|3|-|96|system32\svchost.exe|system32\cloudrestorelauncher.dll|microsoft-windows-services-svchost|microsoft-windows-cloudrestorelauncher
CscService|4|-|32|system32\svchost.exe|system32\cscsvc.dll|microsoft-windows-services-svchost|microsoft-windows-offlinefiles-service
defragsvc|3|-|16|system32\svchost.exe|system32\defragsvc.dll|microsoft-windows-services-svchost|microsoft-windows-defrag-core
DeviceAssociationBrokerSvc|3|-|96|system32\svchost.exe|system32\deviceaccess.dll|microsoft-windows-services-svchost|microsoft-onecoreuap-deviceaccess
DeviceAssociationService|3|-|32|system32\svchost.exe|system32\das.dll|microsoft-windows-services-svchost|microsoft-windows-o..ssociationframework
DevicePickerUserSvc|3|-|96|system32\svchost.exe|system32\windows.devices.picker.dll|microsoft-windows-services-svchost|microsoft-windows-d..es-picker-component
DevicesFlowUserSvc|3|-|96|system32\svchost.exe|system32\devicesflowbroker.dll|microsoft-windows-services-svchost|microsoft-windows-devicesflowbroker
DevQueryBroker|3|-|32|system32\svchost.exe|system32\devquerybroker.dll|microsoft-windows-services-svchost|microsoft-windows-devquerybroker
diagsvc|3|-|32|system32\svchost.exe|system32\diagsvc.dll|microsoft-windows-services-svchost|microsoft-windows-d..ticexecution-server
DiagTrack|4|-|16|system32\svchost.exe|system32\diagtrack.dll|microsoft-windows-services-svchost|microsoft-windows-u..ed-telemetry-client
DialogBlockingService|4|-|32|system32\svchost.exe|system32\dialogblockingservice.dll|microsoft-windows-services-svchost|microsoft-windows-e..alogblockingservice
DispBrokerDesktopSvc|2|-|32|system32\svchost.exe|system32\dispbroker.desktop.dll|microsoft-windows-services-svchost|microsoft-windows-desktopdispbroker
DisplayEnhancementService|3|-|32|system32\svchost.exe|system32\microsoft.graphics.display.displayenhancementservice.dll|microsoft-windows-services-svchost|microsoft-windows-g..yenhancementservice
DsmSvc|3|-|32|system32\svchost.exe|system32\devicesetupmanager.dll|microsoft-windows-services-svchost|microsoft-windows-d..setupmanagerservice
DsSvc|3|-|32|system32\svchost.exe|system32\dssvc.dll|microsoft-windows-services-svchost|windows-application..haringsvc-ntservice
DusmSvc|4|-|16|system32\svchost.exe|system32\dusmsvc.dll|microsoft-windows-services-svchost|microsoft-windows-dusm
embeddedmode|3|-|32|system32\svchost.exe|system32\embeddedmodesvc.dll|microsoft-windows-services-svchost|microsoft-onecore-embeddedmodesvc
EntAppSvc|3|-|32|system32\svchost.exe|system32\enterpriseappmgmtsvc.dll|microsoft-windows-services-svchost|microsoft-windows-e..-management-onecore
fhsvc|3|-|32|system32\svchost.exe|system32\fhsvc.dll|microsoft-windows-services-svchost|microsoft-windows-filehistory-core
FrameServer|3|-|32|system32\svchost.exe|system32\frameserver.dll|microsoft-windows-services-svchost|microsoft-windows-m..ndation-frameserver
FrameServerMonitor|3|-|16|system32\svchost.exe|system32\frameservermonitor.dll|microsoft-windows-services-svchost|microsoft-windows-m..ndation-frameserver
GameInputSvc|3|-|16|system32\gameinputsvc.exe||microsoft-onecore-gameinputsvc|
GraphicsPerfSvc|4|-|32|system32\svchost.exe|system32\graphicsperfsvc.dll|microsoft-windows-services-svchost|microsoft-windows-directx-gpm
hidserv|3|-|32|system32\svchost.exe|system32\hidserv.dll|microsoft-windows-services-svchost|microsoft-windows-hid-user
HvHost|4|-|32|system32\svchost.exe|system32\hvhostsvc.dll|microsoft-windows-services-svchost|microsoft-hyper-v-h..rvisor-host-service
icssvc|3|-|32|system32\svchost.exe|system32\tetheringservice.dll|microsoft-windows-services-svchost|microsoft-onecore-tetheringservice
InventorySvc|3|0|32|system32\svchost.exe|system32\inventorysvc.dll|microsoft-windows-services-svchost|microsoft-windows-a..e-inventory-service
IpxlatCfgSvc|3|-|32|system32\svchost.exe|system32\ipxlatcfg.dll|microsoft-windows-services-svchost|microsoft-windows-ipxlatcfg
lfsvc|4|-|32|system32\svchost.exe|system32\lfsvc.dll|microsoft-windows-services-svchost|microsoft-windows-g..tion-service-modern
lltdsvc|4|-|32|system32\svchost.exe|system32\lltdsvc.dll|microsoft-windows-services-svchost|microsoft-windows-networktopology
lmhosts|4|-|32|system32\svchost.exe|system32\lmhsvc.dll|microsoft-windows-services-svchost|microsoft-windows-lmhsvc
LxpSvc|3|-|32|system32\svchost.exe|system32\languageoverlayserver.dll|microsoft-windows-services-svchost|microsoft-onecore-l..nguageoverlayserver
MapsBroker|3|1|16|system32\svchost.exe|system32\moshost.dll|microsoft-windows-services-svchost|microsoft-windows-mapcontrol
McmSvc|3|-|16|system32\svchost.exe|system32\mcmsvc.dll|microsoft-windows-services-svchost|microsoft-onecore-mcmsvc-servercfg
McpManagementService|3|-|16|system32\svchost.exe|system32\mcpmanagementservice.dll|microsoft-windows-services-svchost|microsoft-windows-mcpmanagement
midisrv|3|-|16|system32\midisrv.exe||microsoft-windows-devices-midi2|
NcaSvc|3|-|32|system32\svchost.exe|system32\ncasvc.dll|microsoft-windows-services-svchost|microsoft-windows-n..y-assistant-service
NetTcpPortSharing|4|-|32|microsoft.net\framework64\v3.0\windows communication foundation\smsvchost.exe||wcf-smsvchost|
NPSMSvc|3|-|96|system32\svchost.exe|system32\npsm.dll|microsoft-windows-services-svchost|microsoft-windows-n..ayingsessionmanager
P9RdrService|3|-|96|system32\svchost.exe|system32\p9rdrservice.dll|microsoft-windows-services-svchost|microsoft-windows-p9rdrservice
PeerDistSvc|3|-|32|system32\svchost.exe|system32\peerdistsvc.dll|microsoft-windows-services-svchost|microsoft-windows-peerdist
PenService|3|-|96|system32\svchost.exe|system32\penservice.dll|microsoft-windows-services-svchost|microsoft-windows-penservice
perceptionsimulation|3|-|16|system32\perceptionsimulation\perceptionsimulationservice.exe||microsoft-windows-p..nsimulation-service|
PerfHost|3|-|16|syswow64\perfhost.exe||microsoft-windows-p..structure-minkernel|
pla|3|-|32|system32\svchost.exe|system32\pla.dll|microsoft-windows-services-svchost|microsoft-windows-p..rastructureconsumer
PrintDeviceConfigurationService|4|-|32|system32\svchost.exe|system32\printdeviceconfigurationservice.dll|microsoft-windows-services-svchost|microsoft-windows-p..onfigurationservice
PrintScanBrokerService|4|-|32|system32\svchost.exe|system32\printscanbrokerservice.dll|microsoft-windows-services-svchost|microsoft-windows-p..ing-printscanbroker
PrintWorkflowUserSvc|4|-|96|system32\svchost.exe|system32\printworkflowservice.dll|microsoft-windows-services-svchost|microsoft-windows-printing-workflow
PushToInstall|3|-|32|system32\svchost.exe|system32\pushtoinstall.dll|microsoft-windows-services-svchost|microsoft-windows-s..shtoinstall-service
QWAVE|3|-|32|system32\svchost.exe|system32\qwave.dll|microsoft-windows-services-svchost|microsoft-windows-qwave
RasAuto|3|-|32|system32\svchost.exe|system32\rasauto.dll|microsoft-windows-services-svchost|microsoft-windows-rasautodial
refsdedupsvc|3|-|16|system32\refsdedupsvc.exe||microsoft-windows-storage-refsdedupsvc|
RetailDemo|3|-|32|system32\svchost.exe|system32\rdxservice.dll|microsoft-windows-services-svchost|microsoft-windows-r..-service.deployment
RmSvc|3|-|32|system32\svchost.exe|system32\rmapi.dll|microsoft-windows-services-svchost|microsoft-windows-rmapi
RpcLocator|3|-|16|system32\locator.exe||microsoft-windows-rpc-locator|
SDRSVC|3|-|16|system32\svchost.exe|system32\sdrsvc.dll|microsoft-windows-services-svchost|microsoft-windows-safedocs-main
SensorDataService|3|-|16|system32\sensordataservice.exe||microsoft-windows-sensordataservice|
SensorService|3|-|32|system32\svchost.exe|system32\sensorservice.dll|microsoft-windows-services-svchost|microsoft-windows-sensors-core
SensrSvc|4|-|32|system32\svchost.exe|system32\sensrsvc.dll|microsoft-windows-services-svchost|microsoft-windows-m..epc-sensors-service
smphost|3|-|16|system32\svchost.exe|system32\smphost.dll|microsoft-windows-services-svchost|microsoft-windows-wsp-spaces
SmsRouter|3|-|32|system32\svchost.exe|system32\smsroutersvc.dll|microsoft-windows-services-svchost|microsoft-windows-coresystem-smsrouter
SNMPTrap|3|-|16|system32\snmptrap.exe||microsoft-windows-snmp-trap-service|
Spooler|4|-|16|system32\spoolsv.exe||microsoft-windows-printing-spooler-core|
StorSvc|3|1|16|system32\svchost.exe|system32\storsvc.dll|microsoft-windows-services-svchost|microsoft-windows-storageservice
svsvc|3|-|32|system32\svchost.exe|system32\svsvc.dll|microsoft-windows-services-svchost|microsoft-windows-svsvc
SysMain|4|-|32|system32\svchost.exe|system32\sysmain.dll|microsoft-windows-services-svchost|microsoft-windows-s..tenanceservice-core
TapiSrv|3|-|32|system32\svchost.exe|system32\tapisrv.dll|microsoft-windows-services-svchost|microsoft-windows-tapiservice
TextInputManagementService|2|-|32|system32\svchost.exe|system32\tabsvc.dll|microsoft-windows-services-svchost|microsoft-windows-t..platform-input-core
Themes|2|-|32|system32\svchost.exe|system32\themeservice.dll|microsoft-windows-services-svchost|microsoft-windows-themeservice
TieringEngineService|3|-|16|system32\tieringengineservice.exe||microsoft-windows-tieringengine|
TrkWks|4|-|32|system32\svchost.exe|system32\trkwks.dll|microsoft-windows-services-svchost|microsoft-windows-trkwks
TroubleshootingSvc|3|-|32|system32\svchost.exe|system32\mitigationclient.dll|microsoft-windows-services-svchost|microsoft-windows-mitigation-client
tzautoupdate|4|-|32|system32\svchost.exe|system32\tzautoupdate.dll|microsoft-windows-services-svchost|microsoft-windows-a..one-updater-service
UdkUserSvc|3|-|96|system32\svchost.exe|system32\windowsudkservices.shellcommon.dll|microsoft-windows-services-svchost|microsoft-windows-undockeddevkit
UevAgentService|4|-|16|system32\agentservice.exe||microsoft-windows-a..nagement-uevservice|
vds|3|-|16|system32\vds.exe||microsoft-windows-virtualdiskservice|
vmicguestinterface|4|-|32|system32\svchost.exe|system32\icsvc.dll|microsoft-windows-services-svchost|hyperv-integrationservices
vmicheartbeat|4|-|32|system32\svchost.exe|system32\icsvc.dll|microsoft-windows-services-svchost|hyperv-integrationservices
vmickvpexchange|4|-|32|system32\svchost.exe|system32\icsvc.dll|microsoft-windows-services-svchost|hyperv-integrationservices
vmicrdv|4|-|32|system32\svchost.exe|system32\icsvcext.dll|microsoft-windows-services-svchost|hyperv-integrationservicesext
vmicshutdown|4|-|32|system32\svchost.exe|system32\icsvc.dll|microsoft-windows-services-svchost|hyperv-integrationservices
vmictimesync|4|-|32|system32\svchost.exe|system32\icsvc.dll|microsoft-windows-services-svchost|hyperv-integrationservices
vmicvmsession|4|-|32|system32\svchost.exe|system32\icsvc.dll|microsoft-windows-services-svchost|hyperv-integrationservices
vmicvss|4|-|32|system32\svchost.exe|system32\icsvcvss.dll|microsoft-windows-services-svchost|hyperv-icsvcvss
WalletService|3|-|32|system32\svchost.exe|system32\walletservice.dll|microsoft-windows-services-svchost|microsoft-windows-w..-service.deployment
WarpJITSvc|3|-|16|system32\svchost.exe|system32\windows.warp.jitservice.dll|microsoft-windows-services-svchost|microsoft-windows-d..ctx-warp-jitservice
wbengine|3|-|16|system32\wbengine.exe||microsoft-windows-blb-engine-main|
wcncsvc|3|-|32|system32\svchost.exe|system32\wcncsvc.dll|microsoft-windows-services-svchost|microsoft-windows-c..cn-config-registrar
wercplsupport|4|-|32|system32\svchost.exe|system32\wercplsupport.dll|microsoft-windows-services-svchost|microsoft-windows-errorreportingconsole
WerSvc|4|-|16|system32\svchost.exe|system32\wersvc.dll|microsoft-windows-services-svchost|microsoft-windows-feedback-service
wisvc|3|-|32|system32\svchost.exe|system32\flightsettings.dll|microsoft-windows-services-svchost|microsoft-windows-flighting-settings
wlpasvc|3|-|32|system32\svchost.exe|system32\lpasvc.dll|microsoft-windows-services-svchost|microsoft-windows-wwan-lpasvc
wmiApSrv|3|-|16|system32\wbem\wmiapsrv.exe||microsoft-windows-wmi-core|
WSAIFabricSvc|4|-|32|system32\svchost.exe|system32\wsaifabrichost.dll|microsoft-windows-services-svchost|windowssearchengine
WSearch|4|0|16|system32\searchindexer.exe||windowssearchengine|
wuqisvc|3|-|32|system32\svchost.exe|system32\microsoft.data.usageandqualityinsights.dll|microsoft-windows-services-svchost|microsoft-onecore-d..eandqualityinsights
WwanSvc|3|-|32|system32\svchost.exe|system32\wwansvc.dll|microsoft-windows-services-svchost|microsoft-windows-wwansvc
XblAuthManager|3|-|32|system32\svchost.exe|system32\xblauthmanager.dll|microsoft-windows-services-svchost|microsoft-xbox-authmanager-component
XblGameSave|3|-|32|system32\svchost.exe|system32\xblgamesave.dll|microsoft-windows-services-svchost|windows-gaming-xbox..e-service-component
XboxGipSvc|3|-|32|system32\svchost.exe|system32\xboxgipsvc.dll|microsoft-windows-services-svchost|microsoft-xbox-gipmanagement-component
XboxNetApiSvc|3|-|32|system32\svchost.exe|system32\xboxnetapisvc.dll|microsoft-windows-services-svchost|windows-networking-..e-windows-component
'@
    foreach ($line in ($rows -split '\r?\n')) {
        $fields = $line.Split('|')
        [pscustomobject]@{
            Name=$fields[0]; Start=[int]$fields[1]; Delayed=($fields[2] -eq '1'); DelayedExists=($fields[2] -ne '-')
            ServiceType=[int]$fields[3]; Image=$fields[4]; Dll=$fields[5]; ImageComponent=$fields[6]; DllComponent=$fields[7]
        }
    }
}
