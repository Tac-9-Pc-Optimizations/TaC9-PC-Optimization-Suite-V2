# Windows preference definitions. Only these registry paths, values and choices are writable.
function New-TaC9PreferenceTarget {
    # Describe a registry value and the result of each choice. The write happens when a choice is applied.
    param([string]$Path,[AllowEmptyString()][string]$Name,[hashtable]$Values,[string]$Kind='DWord')
    [pscustomobject]@{ path=$Path; name=$Name; kind=$Kind; values=$Values }
}
function New-TaC9Preference {
    param([string]$Id,[string]$Name,[string]$Category,[string]$Description,[object[]]$Targets,[string]$Gate='Windows',[string]$Effect='',[string[]]$Choices=@('on','off'),[string[]]$Labels=@('On','Off'),[string]$RecommendedChoice)
    $options=for ($i=0;$i -lt $Choices.Count;$i++) { [pscustomobject]@{id=$Choices[$i];label=$Labels[$i]} }
    # The reference is the owner's PC. Never derive a customer's recommendation from that customer's registry.
    if ($RecommendedChoice -eq 'windows-default') {
        $options += [pscustomobject]@{id='windows-default'; label='Windows default'; referenceOnly=$true}
    } elseif ($RecommendedChoice -eq 'tac9-custom') {
        foreach ($target in $Targets) {
            if (!$target.values.ContainsKey('tac9-custom')) { throw "Incomplete TaC9 reference for $Id." }
        }
        $options += [pscustomobject]@{id='tac9-custom'; label='TaC9 custom'; referenceOnly=$true}
    }
    # Available choices can differ by Windows build, as with taskbar Search.
    $recommended=if ($options.id -ccontains $RecommendedChoice) { $RecommendedChoice }
    [pscustomobject]@{id=$Id;name=$Name;category=$Category;description=$Description;targets=$Targets;gate=$Gate;effect=$Effect;options=@($options);ownerChoice=$RecommendedChoice;recommendedChoice=$recommended}
}
function Get-TaC9PreferenceIconPath {
    Join-Path ([Environment]::GetFolderPath('CommonProgramFiles')) 'TaC9\WindowsPreferences\transparent.ico'
}
function Get-TaC9PreferenceDefinitions {
    param($Platform)
    $explorer='HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer'
    $advanced=$explorer+'\Advanced'
    $ui='HKCU:\Software\Microsoft\Windows\CurrentVersion'
    $machine='HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion'
    $control='HKLM:\SYSTEM\CurrentControlSet\Control'
    $enabled=@{on=1;off=0}; $inverse=@{on=0;off=1}
    $restart='Restart Windows to apply this setting.'
    foreach ($icon in @(
        @('this-pc','This PC desktop icon','Open drives and attached devices from the desktop.','{20D04FE0-3AEA-1069-A2D8-08002B30309D}','off'),
        @('recycle-bin','Recycle Bin desktop icon','Show or hide the desktop link to deleted items.','{645FF040-5081-101B-9F08-00AA002F954E}','windows-default'),
        @('user-files','User folder desktop icon','Show your Windows profile folder on the desktop.','{59031a47-3f72-44a7-89c5-5595fe6b30ee}','windows-default'),
        @('network','Network desktop icon','Show the desktop shortcut for browsing network devices.','{F02C1A0D-BE21-4350-88B0-7367FC96EF3C}','off'),
        @('control-panel','Control Panel desktop icon','Open the classic Control Panel from your desktop.','{5399E694-6CE5-4D6C-8FCE-1D8870FDCBA0}','off')
    )) {
        New-TaC9Preference $icon[0] $icon[1] 'Desktop' $icon[2] (New-TaC9PreferenceTarget ($explorer+'\HideDesktopIcons\NewStartPanel') $icon[3] $inverse) -RecommendedChoice $icon[4]
    }
    New-TaC9Preference 'desktop-icons' 'Desktop icons' 'Desktop' 'Show or hide the icons already on your desktop.' (New-TaC9PreferenceTarget $advanced 'HideIcons' $inverse) -RecommendedChoice 'on'
    New-TaC9Preference 'shortcut-arrow' 'Shortcut arrows' 'Desktop' 'Show the standard arrow on shortcut icons, or use a transparent overlay.' (New-TaC9PreferenceTarget ($machine+'\Explorer\Shell Icons') '29' @{on=$null;off=(Get-TaC9PreferenceIconPath)} 'String') -Effect 'If shortcuts still show the previous overlay, restart Windows Explorer.' -RecommendedChoice 'on'

    $bar='HKCU:\Software\Microsoft\GameBar'
    $games='HKCU:\System\GameConfigStore'
    New-TaC9Preference 'game-mode' 'Game Mode' 'Gaming' 'Use Windows Game Mode while a game is running.' @(
        New-TaC9PreferenceTarget $bar 'AutoGameModeEnabled' $enabled
        New-TaC9PreferenceTarget $bar 'AllowAutoGameMode' $enabled
    ) -Effect 'If a running game still uses the previous setting, reopen that game.' -RecommendedChoice 'on'
    New-TaC9Preference 'game-bar' 'Game Bar controls' 'Gaming' 'Control Game Bar startup prompts and its controller shortcut.' @(
        New-TaC9PreferenceTarget $games 'GameBarEnabled' @{on=1;off=0;'tac9-custom'=$null}
        New-TaC9PreferenceTarget $bar 'ShowStartupPanel' @{on=1;off=0;'tac9-custom'=0}
        New-TaC9PreferenceTarget $bar 'UseNexusForGameBarEnabled' @{on=1;off=0;'tac9-custom'=0}
    ) -Effect 'Reopen Game Bar if its controls still show the previous choice.' -RecommendedChoice 'tac9-custom'
    New-TaC9Preference 'background-recording' 'Background game recording' 'Gaming' 'Allow Windows to keep recent gameplay available for clips. An administrator policy can override this choice.' @(
        New-TaC9PreferenceTarget ($ui+'\GameDVR') 'AppCaptureEnabled' @{on=1;off=0;'tac9-custom'=0}
        New-TaC9PreferenceTarget ($ui+'\GameDVR') 'HistoricalCaptureEnabled' @{on=1;off=0;'tac9-custom'=$null}
        New-TaC9PreferenceTarget $games 'GameDVR_Enabled' @{on=1;off=0;'tac9-custom'=0}
        New-TaC9PreferenceTarget $games 'GameDVR_HistoricalCaptureEnabled' @{on=1;off=0;'tac9-custom'=$null}
    ) -Effect 'Start a new game session to use the changed capture settings.' -RecommendedChoice 'tac9-custom'
    $mouse='HKCU:\Control Panel\Mouse'
    New-TaC9Preference 'pointer-precision' 'Enhance pointer precision' 'Gaming' 'Adjust Windows pointer acceleration. Games using raw input can ignore this preference.' @(
        New-TaC9PreferenceTarget $mouse 'MouseSpeed' @{on='1';off='0'} 'String'
        New-TaC9PreferenceTarget $mouse 'MouseThreshold1' @{on='6';off='0'} 'String'
        New-TaC9PreferenceTarget $mouse 'MouseThreshold2' @{on='10';off='0'} 'String'
    ) -RecommendedChoice 'off'
    New-TaC9Preference 'fullscreen-optimizations' 'Fullscreen optimizations' 'Gaming' 'Use Windows fullscreen defaults or request the legacy fullscreen behavior for this user.' @(
        New-TaC9PreferenceTarget $games 'GameDVR_FSEBehaviorMode' @{on=$null;off=2}
        New-TaC9PreferenceTarget $games 'GameDVR_FSEBehavior' @{on=$null;off=2}
        New-TaC9PreferenceTarget $games 'GameDVR_HonorUserFSEBehaviorMode' @{on=$null;off=1}
        New-TaC9PreferenceTarget $games 'GameDVR_DXGIHonorFSEWindowsCompatible' @{on=$null;off=1}
    ) -Effect 'Restart the game. The display mode and Windows build affect whether the game honors these values.' -RecommendedChoice 'on'
    New-TaC9Preference 'gpu-scheduling' 'Hardware GPU scheduling' 'Gaming' 'Hand more GPU scheduling work to a display adapter whose driver reports support.' (New-TaC9PreferenceTarget ($control+'\GraphicsDrivers') 'HwSchMode' @{on=2;off=1}) 'HAGS' $restart -RecommendedChoice 'on'
    New-TaC9Preference 'dlss-indicator' 'NVIDIA DLSS indicator' 'Gaming' 'Select when the NVIDIA driver may display its DLSS diagnostic overlay.' (New-TaC9PreferenceTarget 'HKLM:\SOFTWARE\NVIDIA Corporation\Global\NGXCore' 'ShowDlssIndicator' @{off=0;debug=1;all=1024}) 'NVIDIA' 'Restart the DLSS game to view the change.' @('off','debug','all') @('Off','Debug builds','All supported builds') -RecommendedChoice 'off'

    $prefs='Preferences'
    New-TaC9Preference 'taskbar-alignment' 'Taskbar alignment' $prefs 'Place the taskbar buttons at the left or center of the taskbar.' (New-TaC9PreferenceTarget $advanced 'TaskbarAl' @{left=0;center=1}) -Gate Win11 -Choices @('left','center') -Labels @('Left','Center') -RecommendedChoice 'center'
    $combine=@{always=0;full=1;never=2}
    New-TaC9Preference 'combine-buttons' 'Combine taskbar buttons' $prefs 'Choose how windows from the same app are grouped on the main taskbar and additional displays.' @(
        New-TaC9PreferenceTarget $advanced 'TaskbarGlomLevel' $combine
        New-TaC9PreferenceTarget $advanced 'MMTaskbarGlomLevel' $combine
    ) -Gate Combine -Choices @('always','full','never') -Labels @('Always','When full','Never') -RecommendedChoice 'windows-default'
    New-TaC9Preference 'widgets-button' 'Widgets button' $prefs 'Show or hide the Widgets entry on the Windows 11 taskbar.' (New-TaC9PreferenceTarget $advanced 'TaskbarDa' $enabled) -Gate Widgets -RecommendedChoice 'windows-default'
    New-TaC9Preference 'task-view' 'Task View button' $prefs 'Keep Task View accessible from the taskbar.' (New-TaC9PreferenceTarget $advanced 'ShowTaskViewButton' $enabled) -RecommendedChoice 'off'
    New-TaC9Preference 'end-task' 'End task in the taskbar menu' $prefs 'Add End task to the right-click menu for a running app.' (New-TaC9PreferenceTarget ($advanced+'\TaskbarDeveloperSettings') 'TaskbarEndTask' $enabled) -Gate EndTask -RecommendedChoice 'on'
    $theme=$ui+'\Themes\Personalize'
    New-TaC9Preference 'dark-mode' 'Dark mode' $prefs 'Switch the Windows shell and supported apps between dark and light colors.' @(
        New-TaC9PreferenceTarget $theme 'AppsUseLightTheme' $inverse
        New-TaC9PreferenceTarget $theme 'SystemUsesLightTheme' $inverse
    ) -RecommendedChoice 'on'
    New-TaC9Preference 'explorer-notices' 'File Explorer sync notices' $prefs 'Allow sync providers to show notices inside File Explorer.' (New-TaC9PreferenceTarget $advanced 'ShowSyncProviderNotifications' $enabled) -RecommendedChoice 'off'
    New-TaC9Preference 'system-suggestions' 'Windows suggestions' $prefs 'Allow promotional suggestions from the Windows content delivery service where supported.' (New-TaC9PreferenceTarget ($ui+'\ContentDeliveryManager') 'SystemPaneSuggestionsEnabled' $enabled) -RecommendedChoice 'off'
    New-TaC9Preference 'notifications' 'Notification banners' $prefs 'Choose whether Windows may display notification banners, including on the lock screen.' @(
        New-TaC9PreferenceTarget ($ui+'\PushNotifications') 'ToastEnabled' @{on=1;off=0;'tac9-custom'=0}
        New-TaC9PreferenceTarget ($ui+'\PushNotifications') 'LockScreenToastEnabled' @{on=1;off=0;'tac9-custom'=$null}
    ) -RecommendedChoice 'tac9-custom'
    New-TaC9Preference 'compact-explorer' 'Compact Explorer spacing' $prefs 'Reduce the gap between rows in the Windows 11 file list.' (New-TaC9PreferenceTarget $advanced 'UseCompactMode' $enabled) -Gate Win11 -RecommendedChoice 'on'
    New-TaC9Preference 'snap-layouts' 'Snap layout flyout' $prefs 'Show layout choices when hovering over a window maximize button.' (New-TaC9PreferenceTarget $advanced 'EnableSnapAssistFlyout' $enabled) -Gate Win11 -RecommendedChoice 'windows-default'
    New-TaC9Preference 'item-checkboxes' 'File selection checkboxes' $prefs 'Select files using checkboxes in Explorer.' (New-TaC9PreferenceTarget $advanced 'AutoCheckSelect' $enabled) -RecommendedChoice 'off'
    New-TaC9Preference 'file-extensions' 'File name extensions' $prefs 'Show extensions for known file types in Explorer.' (New-TaC9PreferenceTarget $advanced 'HideFileExt' $inverse) -RecommendedChoice 'on'
    New-TaC9Preference 'hidden-files' 'Hidden files' $prefs 'Include files and folders with the Hidden attribute in Explorer views.' (New-TaC9PreferenceTarget $advanced 'Hidden' @{on=1;off=2}) -RecommendedChoice 'on'
    New-TaC9Preference 'clipboard-history' 'Clipboard history' $prefs 'Keep recently copied items available in the Windows + V menu.' (New-TaC9PreferenceTarget 'HKCU:\Software\Microsoft\Clipboard' 'EnableClipboardHistory' $enabled) -Gate Clipboard -RecommendedChoice 'windows-default'
    New-TaC9Preference 'window-shake' 'Title bar window shake' $prefs 'Allow shaking a window title bar to minimize other windows.' (New-TaC9PreferenceTarget $advanced 'DisallowShaking' $inverse) -RecommendedChoice 'windows-default'
    New-TaC9Preference 'clock-seconds' 'Taskbar clock seconds' $prefs 'Include seconds in the Windows taskbar clock.' (New-TaC9PreferenceTarget $advanced 'ShowSecondsInSystemClock' $enabled) -Gate Clock -RecommendedChoice 'windows-default'
    New-TaC9Preference 'explorer-start' 'Open File Explorer to' $prefs 'Choose the initial view for a new File Explorer window.' (New-TaC9PreferenceTarget $advanced 'LaunchTo' @{pc=1;home=2}) -Choices @('pc','home') -Labels @('This PC','Home / Quick access') -RecommendedChoice 'pc'
    New-TaC9Preference 'web-search' 'Web results in Start search' $prefs 'Allow online suggestions in supported versions of Windows Search.' @(
        New-TaC9PreferenceTarget ($ui+'\Search') 'BingSearchEnabled' $enabled
        New-TaC9PreferenceTarget 'HKCU:\Software\Policies\Microsoft\Windows\Explorer' 'DisableSearchBoxSuggestions' $inverse
    ) -RecommendedChoice 'off'
    New-TaC9Preference 'classic-menu' 'Classic context menu' $prefs 'Request the expanded File Explorer context menu using the current user shell override.' (New-TaC9PreferenceTarget 'HKCU:\Software\Classes\CLSID\{86ca1aa0-34aa-4e8b-a509-50c905bae2a2}\InprocServer32' '' @{on='';off=$null} 'String') -Gate Win11 -Effect 'If the context menu still has its previous layout, restart Windows Explorer.' -RecommendedChoice 'on'
    $searchChoices=@('hidden','icon','box');$searchLabels=@('Hidden','Icon','Search box')
    $modernSearch=$Platform.Build -gt 22621 -or ($Platform.Build -eq 22621 -and $Platform.Revision -ge 1344)
    if ($Platform.Build -ge 22000 -and !$modernSearch) { $searchChoices=@('hidden','icon'); $searchLabels=@('Hidden','Icon') }
    if ($modernSearch) { $searchChoices+= 'label'; $searchLabels+= 'Icon and label' }
    New-TaC9Preference 'taskbar-search' 'Taskbar search appearance' $prefs 'Choose how much space Search occupies on the taskbar.' (New-TaC9PreferenceTarget ($ui+'\Search') 'SearchboxTaskbarMode' @{hidden=0;icon=1;box=2;label=3}) -Choices $searchChoices -Labels $searchLabels -RecommendedChoice 'box'
    New-TaC9Preference 'last-active' 'Taskbar last active window' $prefs 'Click a grouped taskbar icon to switch directly to its most recently used window.' (New-TaC9PreferenceTarget $advanced 'LastActiveClick' $enabled) -RecommendedChoice 'windows-default'

    $system='System features'
    New-TaC9Preference 'num-lock' 'Num Lock at sign-in' $system 'Set Num Lock in the current session and at sign-in. Preserve the other keyboard indicator bits.' @(
        New-TaC9PreferenceTarget 'Registry::HKEY_USERS\.DEFAULT\Control Panel\Keyboard' 'InitialKeyboardIndicators' $enabled 'String'
        New-TaC9PreferenceTarget 'HKCU:\Control Panel\Keyboard' 'InitialKeyboardIndicators' $enabled 'String'
    ) -Effect 'The current keyboard changes immediately. Windows uses the sign-in setting at the next login.' -RecommendedChoice 'on'
    New-TaC9Preference 'verbose-status' 'Detailed Windows status messages' $system 'Display more detail during sign-in, startup and shutdown.' (New-TaC9PreferenceTarget ($machine+'\Policies\System') 'VerboseStatus' $enabled) -Effect 'Watch for the change during the next sign-in, startup or shutdown.' -RecommendedChoice 'off'
    New-TaC9Preference 'utc-clock' 'Use UTC for the hardware clock' $system 'Interpret the firmware clock as UTC. This affects timekeeping when dual-booting operating systems.' (New-TaC9PreferenceTarget ($control+'\TimeZoneInformation') 'RealTimeIsUniversal' $enabled) -Effect $restart -RecommendedChoice 'windows-default'
    New-TaC9Preference 'dns-resolution' 'Turn off smart multi-homed DNS' $system 'Use Windows DNS client policy to control name resolution across network interfaces.' (New-TaC9PreferenceTarget 'HKLM:\SOFTWARE\Policies\Microsoft\Windows NT\DNSClient' 'DisableSmartNameResolution' $enabled) -Effect 'The DNS client uses this choice when it reloads its policy.' -RecommendedChoice 'windows-default'
    New-TaC9Preference 'developer-mode' 'Developer Mode' $system 'Allow Windows development features for building and testing apps.' (New-TaC9PreferenceTarget ($machine+'\AppModelUnlock') 'AllowDevelopmentWithoutDevLicense' $enabled) -Effect 'Reopen the developer settings page to see the updated preference.' -RecommendedChoice 'on'
    New-TaC9Preference 'trusted-packages' 'Sideload trusted app packages' $system 'Allow installation of app packages signed by a trusted certificate.' (New-TaC9PreferenceTarget ($machine+'\AppModelUnlock') 'AllowAllTrustedApps' $enabled) -Effect 'Applies to subsequent app package installations.' -RecommendedChoice 'windows-default'
    New-TaC9Preference 'long-paths' 'Long Win32 file paths' $system 'Allow applications that opt in to open paths longer than 260 characters.' (New-TaC9PreferenceTarget ($control+'\FileSystem') 'LongPathsEnabled' $enabled) -Gate Anniversary -Effect 'Reopen an affected application if it has cached the previous path limit.' -RecommendedChoice 'on'
    New-TaC9Preference 'battery-percent' 'Taskbar battery percentage' $system 'Show the charge percentage beside the battery icon on supported Windows builds.' (New-TaC9PreferenceTarget $advanced 'IsBatteryPercentageEnabled' $enabled) -Gate Battery

    New-TaC9Preference 'full-explorer-path' 'Full folder path in the title bar' $prefs 'Show the full folder path in the File Explorer title bar where supported.' (New-TaC9PreferenceTarget ($explorer+'\CabinetState') 'FullPath' $enabled) -RecommendedChoice 'off'
    New-TaC9Preference 'restore-folders' 'Reopen folders after sign-in' $prefs 'Restore previously open Explorer folder windows at the next sign-in.' (New-TaC9PreferenceTarget $advanced 'PersistBrowsers' $enabled) -RecommendedChoice 'windows-default'
    New-TaC9Preference 'status-bar' 'Explorer status bar' $prefs 'Display the status bar along the bottom of File Explorer.' (New-TaC9PreferenceTarget $advanced 'ShowStatusBar' $enabled) -RecommendedChoice 'on'
}

function Test-TaC9PreferenceHags {
    # Ask the display kernel for WDDM 2.7 hardware scheduling capabilities.
    # A driver version or existing registry preference does not establish support.
    if (!('TaC9.PreferencesGraphics' -as [type])) {
        Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
namespace TaC9 {
    public static class PreferencesGraphics {
        [StructLayout(LayoutKind.Sequential)] private struct AdapterList { public uint Count; public IntPtr Items; }
        [StructLayout(LayoutKind.Sequential)] private struct Adapter { public uint Handle, LuidLow, LuidHigh, Sources, Regions; }
        [StructLayout(LayoutKind.Sequential)] private struct Query { public uint Handle, Type; public IntPtr Result; public uint Size; }
        [DllImport("gdi32.dll")] private static extern int D3DKMTEnumAdapters2(ref AdapterList list);
        [DllImport("gdi32.dll")] private static extern int D3DKMTQueryAdapterInfo(ref Query query);
        [DllImport("gdi32.dll")] private static extern int D3DKMTCloseAdapter(ref uint handle);
        public static bool SupportsScheduling() {
            AdapterList list = new AdapterList();
            if (D3DKMTEnumAdapters2(ref list) != 0 || list.Count == 0 || list.Count > 128) return false;
            int size = Marshal.SizeOf(typeof(Adapter));
            uint capacity = list.Count;
            list.Items = Marshal.AllocHGlobal(checked((int)capacity * size));
            IntPtr result = Marshal.AllocHGlobal(4);
            try {
                if (D3DKMTEnumAdapters2(ref list) != 0 || list.Count > capacity) return false;
                bool supported = false;
                for (int i = 0; i < list.Count; i++) {
                    var item = (Adapter)Marshal.PtrToStructure(IntPtr.Add(list.Items, i * size), typeof(Adapter));
                    try {
                        var query = new Query { Handle=item.Handle, Type=70, Result=result, Size=4 };
                        if (D3DKMTQueryAdapterInfo(ref query) == 0 && (Marshal.ReadInt32(result) & 1) != 0) supported=true;
                    } finally { D3DKMTCloseAdapter(ref item.Handle); }
                }
                return supported;
            } finally { Marshal.FreeHGlobal(result); Marshal.FreeHGlobal(list.Items); }
        }
    }
}
'@ -ErrorAction Stop
    }
    [TaC9.PreferencesGraphics]::SupportsScheduling()
}
function Get-TaC9PreferenceDeviceStatus {
    param([ValidateSet('NVIDIA','Battery')][string]$Device)
    if (!('TaC9.PreferenceDevices' -as [type])) {
        Add-Type -ErrorAction Stop -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;
namespace TaC9 {
    public static class PreferenceDevices {
        [StructLayout(LayoutKind.Sequential)] struct Device {
            public uint Size; public Guid Class; public uint Instance; public IntPtr Reserved;
        }
        [StructLayout(LayoutKind.Sequential)] struct PropertyKey { public Guid Format; public uint Id; }
        [StructLayout(LayoutKind.Sequential)] struct PowerStatus {
            public byte Supply, BatteryFlag, Percent, Saver; public uint Remaining, Full;
        }
        [DllImport("setupapi.dll", CharSet=CharSet.Unicode, SetLastError=true)] static extern IntPtr SetupDiGetClassDevs(ref Guid cls, string enumerator, IntPtr parent, uint flags);
        [DllImport("setupapi.dll", SetLastError=true)] static extern bool SetupDiEnumDeviceInfo(IntPtr set, uint index, ref Device device);
        [DllImport("setupapi.dll", CharSet=CharSet.Unicode)] static extern bool SetupDiGetDeviceInstanceId(IntPtr set, ref Device device, StringBuilder id, int size, out int needed);
        [DllImport("setupapi.dll", CharSet=CharSet.Unicode)] static extern bool SetupDiGetDeviceProperty(IntPtr set, ref Device device, ref PropertyKey key, out uint type, byte[] data, uint size, out uint needed, uint flags);
        [DllImport("setupapi.dll")] static extern bool SetupDiDestroyDeviceInfoList(IntPtr set);
        [DllImport("cfgmgr32.dll")] static extern uint CM_Get_DevNode_Status(out uint status, out uint problem, uint instance, uint flags);
        [DllImport("kernel32.dll")] static extern bool GetSystemPowerStatus(out PowerStatus power);

        static string Battery() {
            PowerStatus power;
            if (!GetSystemPowerStatus(out power) || power.BatteryFlag==255) return "Unknown";
            return (power.BatteryFlag & 128)==0 ? "Working" : "Absent";
        }
        static string Nvidia() {
            var display=new Guid("4d36e968-e325-11ce-bfc1-08002be10318");
            var set=SetupDiGetClassDevs(ref display,"PCI",IntPtr.Zero,2 /* DIGCF_PRESENT */);
            if (set==new IntPtr(-1)) return "Unknown";
            bool unknown=false, problem=false;
            try {
                var provider=new PropertyKey {Format=new Guid("a8b865dd-2e3d-4094-ad97-e593a70c75d6"),Id=9};
                for (uint index=0; ; index++) {
                    var device=new Device {Size=(uint)Marshal.SizeOf(typeof(Device))};
                    if (!SetupDiEnumDeviceInfo(set,index,ref device)) {
                        if (Marshal.GetLastWin32Error()!=259 /* ERROR_NO_MORE_ITEMS */) unknown=true;
                        break;
                    }
                    var id=new StringBuilder(512); int chars;
                    if (!SetupDiGetDeviceInstanceId(set,ref device,id,id.Capacity,out chars)) { unknown=true; continue; }
                    if (!id.ToString().StartsWith(@"PCI\VEN_10DE&",StringComparison.OrdinalIgnoreCase)) continue;
                    byte[] text=new byte[1024]; uint type,size;
                    if (!SetupDiGetDeviceProperty(set,ref device,ref provider,out type,text,(uint)text.Length,out size,0) ||
                        type!=18 /* DEVPROP_TYPE_STRING */ || size<2 || size>text.Length) { unknown=true; continue; }
                    if (Encoding.Unicode.GetString(text,0,(int)size-2).IndexOf("NVIDIA",StringComparison.OrdinalIgnoreCase)<0) continue;
                    uint status,code;
                    if (CM_Get_DevNode_Status(out status,out code,device.Instance,0)!=0) { unknown=true; continue; }
                    if ((status & 8)!=0 && (status & 0x400)==0) return "Working"; // DN_STARTED, no DN_HAS_PROBLEM
                    problem=true;
                }
            } finally { SetupDiDestroyDeviceInfoList(set); }
            return unknown ? "Unknown" : problem ? "DeviceError" : "Absent";
        }
        public static string Read(string kind) {
            string answer="Unknown";
            var worker=new Thread(delegate() {
                try { answer=kind=="Battery" ? Battery() : Nvidia(); } catch (Exception) {}
            });
            worker.IsBackground=true; worker.Start();
            return worker.Join(1500) ? answer : "Unknown";
        }
    }
}
'@
    }
    return [TaC9.PreferenceDevices]::Read($Device)
}
function Get-TaC9PreferenceAppNotificationSetting {
    param([string]$Package,[string]$AppId)
    $app=Get-AppxPackage -Name $Package -ErrorAction Stop | Where-Object Status -eq 'Ok' | Select-Object -First 1
    if (!$app) {return}
    $manager=[Windows.UI.Notifications.ToastNotificationManager,Windows.UI.Notifications,ContentType=WindowsRuntime]
    return [string]$manager::CreateToastNotifier(($app.PackageFamilyName+'!'+$AppId)).Setting
}
function Get-TaC9PreferenceNotifications {
    # App-level suppression does not establish the state of the user's global switch.
    foreach ($probe in @(@('windows.immersivecontrolpanel','microsoft.windows.immersivecontrolpanel'),@('Microsoft.WindowsStore','App'),@('Microsoft.Windows.Photos','App'))) {
        $state=try {Get-TaC9PreferenceAppNotificationSetting -Package $probe[0] -AppId $probe[1]} catch {$null}
        switch ($state) {
            'Enabled' {return $true}
            'DisabledForUser' {return $false}
            'DisabledByGroupPolicy' {throw 'Windows policy controls notifications for this user.'}
        }
    }
    throw 'Windows could not verify the global notification permission for this user.'
}
function Set-TaC9PreferenceNotifications {
    param([bool]$Enabled)
    if ((Get-TaC9PreferenceNotifications) -eq $Enabled) {return}
    if ((Get-Process -Id $PID).SessionId -eq 0) {throw 'Open Windows notification settings in the signed-in desktop to change this preference.'}
    Add-Type -AssemblyName UIAutomationClient,UIAutomationTypes -ErrorAction Stop
    $root=[Windows.Automation.AutomationElement]::RootElement
    $condition=[Windows.Automation.PropertyCondition]::new([Windows.Automation.AutomationElement]::AutomationIdProperty,'SystemSettings_Notifications_ShowAppNotifications_ToggleSwitch')
    $session=(Get-Process -Id $PID).SessionId
    $images=@((Join-Path $env:windir 'ImmersiveControlPanel\SystemSettings.exe'),(Join-Path $env:windir 'System32\ApplicationFrameHost.exe'))
    $preexisting=@(Get-Process -Name SystemSettings -ErrorAction SilentlyContinue | Where-Object {$_.SessionId -eq $session -and $_.Path -ieq $images[0]})
    $opened=$false
    $lastOpen=[datetime]::MinValue
    $settingsWindow=$null
    $deadline=[datetime]::UtcNow.AddSeconds(45)
    try {
        do {
            $control=$null
            foreach ($window in $root.FindAll([Windows.Automation.TreeScope]::Children,[Windows.Automation.Condition]::TrueCondition)) {
                $owner=Get-Process -Id $window.Current.ProcessId -ErrorAction SilentlyContinue
                if (!$owner -or $owner.SessionId -ne $session -or $owner.Path -notin $images) {continue}
                try {$control=$window.FindFirst([Windows.Automation.TreeScope]::Descendants,$condition)} catch [System.Windows.Automation.ElementNotAvailableException] {continue}
                if ($control) {$settingsWindow=$window;break}
            }
            if ($control) {break}
            if (([datetime]::UtcNow-$lastOpen).TotalSeconds -ge 12) {
                Start-Process 'ms-settings:notifications' -ErrorAction Stop
                $lastOpen=[datetime]::UtcNow
                $opened=$true
            }
            Start-Sleep -Milliseconds 300
        } while ([datetime]::UtcNow -lt $deadline)
        if (!$control) {throw 'Windows Settings did not expose its Notifications switch. Open Settings > System > Notifications and check the setting.'}
        $toggle=$null
        if (!$control.Current.IsEnabled -or !$control.TryGetCurrentPattern([Windows.Automation.TogglePattern]::Pattern,[ref]$toggle)) {
            throw 'Windows Settings did not allow the Notifications switch to be changed.'
        }
        $wanted=if ($Enabled) {'On'} else {'Off'}
        $state=[string]$toggle.Current.ToggleState
        if ($state -notin 'On','Off') {throw 'Windows Settings could not read its Notifications switch.'}
        if ($state -ne $wanted) {$toggle.Toggle()}
        $deadline=[datetime]::UtcNow.AddSeconds(8)
        do {
            if ((Get-TaC9PreferenceNotifications) -eq $Enabled) {return}
            Start-Sleep -Milliseconds 300
        } while ([datetime]::UtcNow -lt $deadline)
        throw 'Windows did not confirm the requested notification permission. Check Settings > System > Notifications.'
    } finally {
        if ($opened -and !$preexisting.Count -and $settingsWindow) {
            # Close only the newly opened Settings page, provided the user has not navigated away.
            try {
                $wp=$null
                if ($settingsWindow.FindFirst([Windows.Automation.TreeScope]::Descendants,$condition) -and $settingsWindow.TryGetCurrentPattern([Windows.Automation.WindowPattern]::Pattern,[ref]$wp)) {$wp.Close()}
            } catch {}
        }
    }
}
function Get-TaC9PreferenceCapabilities {
    param($Platform,[string[]]$Gates)
    $caps=@{}
    $win11=$Platform.Build -ge 22000
    $grouping=$Platform.Build -gt 22621 -or ($Platform.Build -eq 22621 -and $Platform.Revision -ge 2361)
    if ($Platform.Build -lt 14393) { $caps.Anniversary='Requires Windows 10 version 1607 or newer.' }
    if ($Platform.Build -lt 17763) { $caps.Clipboard='Requires Windows 10 version 1809 or newer.' }
    if (!$win11) { $caps.Win11='Requires the Windows 11 shell.' }
    if ($Gates -contains 'Widgets') {
        if (!$win11) { $caps.Widgets=$caps.Win11 }
        else {
            try {
                $policy=Get-TaC9RpsRegistry 'HKLM:\SOFTWARE\Policies\Microsoft\Dsh' 'AllowNewsAndInterests'
                if ($policy.Exists -and $policy.Kind -eq 'DWord' -and $policy.Value -eq 0) {
                    $caps.Widgets='Windows policy has turned off Widgets for this PC.'
                } else {
                    $package=Get-AppxPackage -Name 'MicrosoftWindows.Client.WebExperience' -ErrorAction Stop | Select-Object -First 1
                    if (!$package -or $package.Status -ne 'Ok') { $caps.Widgets='The Windows Web Experience Pack must be installed and available for this user.' }
                }
            } catch { $caps.Widgets='Windows could not check the Widgets policy or Web Experience Pack. Refresh to try again.' }
        }
    }
    if (!$grouping) { $caps.EndTask='Requires Windows 11 build 22621.2361 or newer.' }
    if ($win11 -and !$grouping) { $caps.Combine=$caps.EndTask }
    if ($win11 -and ($Platform.Build -lt 22621 -or ($Platform.Build -eq 22621 -and $Platform.Revision -lt 1778))) {
        $caps.Clock='This Windows 11 build does not expose taskbar clock seconds.'
    }
    if ($Gates -contains 'HAGS') {
        $supported=$false
        if ($Platform.Build -ge 19041) { try { $supported=Test-TaC9PreferenceHags } catch {} }
        if (!$supported) { $caps.HAGS='An active display driver must report support for hardware GPU scheduling.' }
    }
    if ($Gates -contains 'NVIDIA') {
        try {
            switch (Get-TaC9PreferenceDeviceStatus NVIDIA) {
                Working {}
                Absent { $caps.NVIDIA='Requires an active NVIDIA display driver.' }
                DeviceError { $caps.NVIDIA='Windows reports an NVIDIA display device error. Check Display adapters in Device Manager.' }
                default { $caps.NVIDIA='Windows could not verify the NVIDIA display device status. Check Display adapters in Device Manager.' }
            }
        } catch { $caps.NVIDIA='Windows could not check the display driver. Refresh to try again.' }
    }
    if ($Gates -contains 'Battery') {
        if ($Platform.Build -lt 26100 -or ($Platform.Build -in @(26100,26200) -and $Platform.Revision -lt 7019)) {
            $caps.Battery='Requires the Windows 11 taskbar battery percentage update.'
        } else {
            try {
                switch (Get-TaC9PreferenceDeviceStatus Battery) {
                    Working {}
                    Absent { $caps.Battery='Windows did not report a battery for this PC.' }
                    default { $caps.Battery='Windows could not check the battery. Refresh to try again.' }
                }
            } catch { $caps.Battery='Windows could not check the battery. Refresh to try again.' }
        }
    }
    return $caps
}
function Get-TaC9PreferenceBackupRoot {
    $sid=(Get-TaC9RpsIdentity).UserSid
    if ($sid -notmatch '^S-1-(\d+-)*\d+$') { throw 'Windows user identity unavailable.' }
    return 'HKLM:\SOFTWARE\TaC9\WindowsPreferenceBackups\'+$sid
}
function Initialize-TaC9PreferenceNumLock {
    if ('TaC9.PreferenceNumLock' -as [type]) {return}
    Add-Type -TypeDefinition @'
using System;
using System.ComponentModel;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Security.Principal;
using System.Text;
using System.Threading;
namespace TaC9 {
    public static class PreferenceNumLock {
        [StructLayout(LayoutKind.Sequential)] struct KeyData {
            public ushort key, scan;
            public uint flags, time;
            public UIntPtr extra;
        }
        [StructLayout(LayoutKind.Sequential)] struct MouseData {
            public int x, y; public uint data, flags, time; public UIntPtr extra;
        }
        [StructLayout(LayoutKind.Explicit)] struct Data {
            [FieldOffset(0)] public MouseData mouse;
            [FieldOffset(0)] public KeyData keyboard;
        }
        [StructLayout(LayoutKind.Sequential)] struct Input {
            public uint type; public Data data;
        }
        [DllImport("user32.dll")] static extern short GetKeyState(int key);
        [DllImport("user32.dll")] static extern short GetAsyncKeyState(int key);
        [DllImport("user32.dll")] static extern IntPtr GetForegroundWindow();
        [DllImport("user32.dll")] static extern IntPtr GetShellWindow();
        [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr window,out uint process);
        [DllImport("user32.dll")] static extern IntPtr GetThreadDesktop(uint thread);
        [DllImport("kernel32.dll")] static extern uint GetCurrentThreadId();
        [DllImport("user32.dll")] static extern IntPtr OpenInputDesktop(uint flags,bool inherit,uint access);
        [DllImport("user32.dll")] static extern bool CloseDesktop(IntPtr desktop);
        [DllImport("user32.dll",CharSet=CharSet.Unicode)] static extern bool GetUserObjectInformation(IntPtr handle,int index,StringBuilder value,int bytes,out int needed);
        [DllImport("kernel32.dll")] static extern IntPtr OpenProcess(uint access,bool inherit,uint process);
        [DllImport("advapi32.dll")] static extern bool OpenProcessToken(IntPtr process,uint access,out IntPtr token);
        [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr handle);
        [DllImport("user32.dll", SetLastError=true)] static extern uint SendInput(uint count, Input[] inputs, int size);
        const int NumLock=0x90;
        static string DesktopName(IntPtr desktop) {
            StringBuilder name=new StringBuilder(256); int needed;
            if(desktop==IntPtr.Zero || !GetUserObjectInformation(desktop,2,name,name.Capacity*2,out needed)) return null;
            return name.ToString();
        }
        static bool OwnsInputDesktop() {
            IntPtr input=OpenInputDesktop(0,false,1);
            if(input==IntPtr.Zero) return false;
            try {
                string current=DesktopName(GetThreadDesktop(GetCurrentThreadId()));
                if(current==null || !String.Equals(current,DesktopName(input),StringComparison.OrdinalIgnoreCase)) return false;
            } finally {CloseDesktop(input);}
            uint pid; GetWindowThreadProcessId(GetShellWindow(),out pid);
            IntPtr process=OpenProcess(0x1000,false,pid),token=IntPtr.Zero;
            if(process==IntPtr.Zero) return false;
            try {
                if(!OpenProcessToken(process,8,out token)) return false;
                using(WindowsIdentity shell=new WindowsIdentity(token))
                using(WindowsIdentity self=WindowsIdentity.GetCurrent()) return shell.User.Equals(self.User);
            } finally {if(token!=IntPtr.Zero) CloseHandle(token); CloseHandle(process);}
        }
        public static bool Read() {
            if (!Environment.UserInteractive || Process.GetCurrentProcess().SessionId==0 || GetForegroundWindow()==IntPtr.Zero || !OwnsInputDesktop())
                throw new InvalidOperationException("An unlocked Windows desktop is required to read the current Num Lock state.");
            return (GetKeyState(NumLock) & 1)!=0;
        }
        public static void Set(bool enabled) {
            if (Read()==enabled) return;
            foreach(int key in new int[]{0x10,0x11,0x12,0x5b,0x5c,NumLock})
                if ((GetAsyncKeyState(key)&0x8000)!=0) throw new InvalidOperationException("Release Num Lock and modifier keys, then retry.");
            Input down=new Input(); down.type=1; down.data.keyboard=new KeyData{key=NumLock,scan=0x45,flags=1};
            Input up=down; up.data.keyboard.flags=3;
            uint submitted=SendInput(2,new Input[]{down,up},Marshal.SizeOf(typeof(Input)));
            if(submitted!=2) {
                int error=Marshal.GetLastWin32Error();
                if(submitted==1) SendInput(1,new Input[]{up},Marshal.SizeOf(typeof(Input)));
                throw new Win32Exception(error,"Windows did not accept the Num Lock input.");
            }
            // A newly created thread observes the current input state instead of
            // reusing the caller's keyboard state from a previous message.
            for(int attempt=0;attempt<20;attempt++) {
                Thread.Sleep(50);
                bool actual=false;
                Thread sample=new Thread(delegate(){actual=(GetKeyState(NumLock)&1)!=0;});
                sample.Start(); sample.Join();
                if(actual==enabled) return;
            }
            throw new InvalidOperationException("Windows did not confirm the requested Num Lock state in this session.");
        }
    }
}
'@
}
function Get-TaC9PreferenceNumLock {
    Initialize-TaC9PreferenceNumLock
    return [TaC9.PreferenceNumLock]::Read()
}
function Set-TaC9PreferenceNumLock {
    param([bool]$Enabled)
    Initialize-TaC9PreferenceNumLock
    [TaC9.PreferenceNumLock]::Set($Enabled)
}
function Get-TaC9PreferenceMouseParameters {
    Initialize-TaC9RpsInput
    [TaC9.ReviewedInput]::Get(3,3,$false) # SPI_GETMOUSE: first threshold, second threshold, acceleration
}
function Set-TaC9PreferenceMouseParameters {
    param([int[]]$Values)
    if ($Values.Count -ne 3) { throw 'Invalid pointer acceleration parameters.' }
    Initialize-TaC9RpsInput
    # SPI_SETMOUSE changes the session. The journaled writer separately preserves
    # registry type, absent values and values that differ from the live desktop.
    [TaC9.ReviewedInput]::Set(4,$Values,$false,$false,0)
    if (((Get-TaC9PreferenceMouseParameters) -join ',') -cne ($Values -join ',')) { throw 'Windows did not confirm the pointer acceleration change in this session.' }
}
function Get-TaC9PreferenceDesired {
    param($Definition,$Target,[string]$Choice,$Current)
    if ($Choice -ceq 'windows-default') { return [pscustomobject]@{Exists=$false;Kind='';Value=$null} }
    $value=$Target.values[$Choice]
    if ($Definition.id -eq 'num-lock') {
        [uint64]$bits=0
        if ($Current.Exists -and ![uint64]::TryParse([string]$Current.Value,[ref]$bits)) { throw 'Windows returned an unrecognized keyboard indicator bitmask.' }
        if ($Choice -eq 'on') { $bits=$bits -bor [uint64]2 } else { $bits=$bits -band (-bnot [uint64]2) }
        $value=$bits.ToString([Globalization.CultureInfo]::InvariantCulture)
    }
    if ($null -eq $value) { return [pscustomobject]@{Exists=$false;Kind='';Value=$null} }
    return [pscustomobject]@{Exists=$true;Kind=$Target.kind;Value=$value}
}
function Get-TaC9PreferenceSource {
    param($Definition)
    $lines=foreach ($target in $Definition.targets) {
        $name=if ($target.name) { $target.name } else { '(Default)' }
        $target.path+'\'+$name+'  ['+$target.kind+']'
        foreach ($option in $Definition.options) {
            $value=$target.values[$option.id]
            if ($option.id -eq 'windows-default') { $detail='Remove this value' }
            elseif ($Definition.id -eq 'num-lock') { $detail=if ($option.id -eq 'on') { 'Set bit 0x2; preserve other bits' } else { 'Clear bit 0x2; preserve other bits' } }
            elseif ($null -eq $value) { $detail='Remove this value' }
            elseif ($target.kind -eq 'String') { $detail="'"+$value+"'" }
            else { $detail=[string]$value }
            '  '+$option.label+' -> '+$detail
        }
    }
    if ($Definition.id -eq 'num-lock') { $lines+= 'Current desktop: read VK_NUMLOCK and send one Num Lock key press and release only if the state differs.' }
    if ($Definition.id -eq 'pointer-precision') { $lines+= 'Current desktop: use SystemParametersInfo(SPI_SETMOUSE) to update pointer acceleration and SPI_GETMOUSE to verify the live thresholds and acceleration.' }
    return ($lines -join [Environment]::NewLine)
}
function Initialize-TaC9PreferenceIcon {
    $path=Get-TaC9PreferenceIconPath
    $bytes=[Convert]::FromBase64String('AAABAAEAAQEAAAEAIAAwAAAAFgAAACgAAAABAAAAAgAAAAEAIAAAAAAABAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAgAAAAA==')
    $directory=[IO.Path]::GetDirectoryName($path)
    [IO.Directory]::CreateDirectory($directory) | Out-Null
    if (![IO.File]::Exists($path)) {
        $stream=[IO.File]::Open($path,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
        try { $stream.Write($bytes,0,$bytes.Length) } finally { $stream.Dispose() }
    }
    if ((Get-Item -LiteralPath $path).Length -ne $bytes.Length -or [Convert]::ToBase64String([IO.File]::ReadAllBytes($path)) -cne [Convert]::ToBase64String($bytes)) {
        throw 'The installed transparent shortcut icon could not be verified.'
    }
}
function Set-TaC9PreferenceRegistryValue {
    param($Target,$State)
    if ($Target.name -ne '') { Set-TaC9RpsRegistry $Target.path $Target.name $State; return }
    # The Registry provider's New-ItemProperty does not bind an empty -Name.
    # Touch only the unnamed value in this fixed per-user CLSID.
    $relative='Software\Classes\CLSID\{86ca1aa0-34aa-4e8b-a509-50c905bae2a2}\InprocServer32'
    if ($Target.path -ine ('HKCU:\'+$relative)) { throw 'Unknown unnamed preference target.' }
    if ($State.Exists) {
        $key=[Microsoft.Win32.Registry]::CurrentUser.CreateSubKey($relative)
        try {
            $value=$State.Value
            if ($State.Kind -eq 'Binary') { $value=[byte[]]@($value) }
            elseif ($State.Kind -eq 'MultiString') { $value=[string[]]@($value) }
            elseif ($State.Kind -eq 'DWord') { $value=[int]$value }
            elseif ($State.Kind -eq 'QWord') { $value=[long]$value }
            $key.SetValue('',$value,[Microsoft.Win32.RegistryValueKind]$State.Kind)
        } finally { $key.Dispose() }
    } else {
        $key=[Microsoft.Win32.Registry]::CurrentUser.OpenSubKey($relative,$true)
        if ($key) { try { $key.DeleteValue('',$false) } finally { $key.Dispose() } }
    }
    if (!(Test-TaC9RpsTweakStateEqual (Get-TaC9RpsRegistry $Target.path '') $State)) { throw 'Windows did not confirm the shell preference.' }
}
function Get-TaC9ClassicMenuOriginalKeys {
    $clsid='HKCU:\Software\Classes\CLSID\{86ca1aa0-34aa-4e8b-a509-50c905bae2a2}'
    [pscustomobject]@{ clsid=[bool](Test-Path -LiteralPath $clsid); inproc=[bool](Test-Path -LiteralPath ($clsid+'\InprocServer32')) }
}
function Remove-TaC9ClassicMenuCreatedKeys {
    param($Original)
    if ($null -eq $Original -or $Original.clsid -isnot [bool] -or $Original.inproc -isnot [bool]) { return }
    $base='Software\Classes\CLSID'
    $clsid='{86ca1aa0-34aa-4e8b-a509-50c905bae2a2}'
    # Only remove empty keys originally created for this one shell override.
    foreach ($entry in @(@(($base+'\'+$clsid),'InprocServer32',$Original.inproc),@($base,$clsid,$Original.clsid))) {
        if ($entry[2]) { continue }
        $parent=[Microsoft.Win32.Registry]::CurrentUser.OpenSubKey($entry[0],$true)
        if (!$parent) { continue }
        try {
            $key=$parent.OpenSubKey($entry[1])
            if (!$key) { continue }
            try { $empty=$key.ValueCount -eq 0 -and $key.SubKeyCount -eq 0 } finally { $key.Dispose() }
            if ($empty) { $parent.DeleteSubKey($entry[1],$false) }
        } finally { $parent.Dispose() }
    }
}
function Get-TaC9WindowsPreferences {
    $platform=Get-TaC9RpsPlatform
    $defs=@(Get-TaC9PreferenceDefinitions $platform)
    $caps=Get-TaC9PreferenceCapabilities $platform @($defs.gate)
    $backup=Get-TaC9PreferenceBackupRoot
    $desktop=$null
    try { $desktop=Get-TaC9DesktopViewState -ReadItems } catch { }
    $items=foreach ($def in $defs) {
        $reason=if (!$platform.KnownWindows) { 'Requires Windows 10 or Windows 11.' } else { $caps[$def.gate] }
        $value=$null; $current='Windows default'; $canUndo=$false
        try {
            $record=Read-TaC9RpsTweakBackup $def $backup
            $canUndo=$null -ne $record
            $live=@(Get-TaC9RpsTweakLiveTargets $def)
            $anyPresent=@($live | Where-Object { $_.original.Exists }).Count -gt 0
            if ($def.category -eq 'Desktop' -and $def.id -ne 'shortcut-arrow') {
                if (!$desktop) { throw 'Windows Explorer could not report the active desktop.' }
                $isMaster=$def.id -eq 'desktop-icons'
                $raw=$live[0].original
                $hasChoice=$raw.Exists -and $raw.Kind -eq 'DWord' -and $raw.Value -in 0,1
                $visible=if ($isMaster) { !$desktop.Hidden } elseif (!$desktop.Hidden) { $desktop.Icons.Contains($def.targets[0].name) }
                if ($hasChoice) {
                    $saved=$raw.Value -eq 0
                    if ($null -ne $visible -and $visible -ne $saved) {
                        $current=if ($visible) { 'On in Windows (Off saved)' } else { 'Off in Windows (On saved)' }
                    } else {
                        $value=if ($saved) { 'on' } else { 'off' }
                        $current=if ($saved) { 'On' } else { 'Off' }
                    }
                } elseif (!$raw.Exists -and $def.options.id -contains 'windows-default') {
                    $value='windows-default'
                    $current=if ($null -eq $visible) { 'Windows default' } elseif ($visible) { 'On (Windows default)' } else { 'Off (Windows default)' }
                } elseif ($null -ne $visible) {
                    $value=if ($visible) { 'on' } else { 'off' }
                    $current=if ($visible) { 'On' } else { 'Off' }
                }
            } elseif ($flag=Get-TaC9PreferenceShellFlagInfo $def.id) {
                $active=Get-TaC9PreferenceShellFlag $def.id
                $raw=$live[0].original
                $current=if ($active) { 'On' } else { 'Off' }
                if (!$raw.Exists) { $current+=' (Windows default)' }
                elseif ($raw.Kind -ne 'DWord' -or $raw.Value -notin $flag.enabled,$flag.disabled) { $current+=' in Windows (custom saved)' }
                elseif ($active -eq ($raw.Value -eq $flag.enabled)) { $value=if ($active) { 'on' } else { 'off' } }
                else { $current=if ($active) { 'On in Windows (Off saved)' } else { 'Off in Windows (On saved)' } }
            } elseif ($def.id -eq 'pointer-precision') {
                $mouse=@(Get-TaC9PreferenceMouseParameters)
                if ($mouse.Count -ne 3 -or $mouse[2] -notin @(0,1,2)) { throw 'Windows could not read the active pointer acceleration setting.' }
                # Windows can preserve custom thresholds while acceleration is off.
                # Its checkbox is the active acceleration flag, not a preset triple.
                $value=if ($mouse[2] -eq 0) { 'off' } else { 'on' }
                $current=if ($value -eq 'off') { 'Off' } else { 'On' }
            } elseif ($def.id -eq 'clipboard-history' -and !$reason -and $live[0].original.Kind -eq 'DWord' -and $live[0].original.Value -in @(0,1)) {
                $enabled=Get-TaC9PreferenceClipboardHistory
                if ($enabled -eq ($live[0].original.Value -eq 1)) {
                    $value=if ($enabled) { 'on' } else { 'off' }
                    $current=if ($enabled) { 'On' } else { 'Off' }
                } else {
                    # A Windows policy or the clipboard service can override the stored value.
                    # Show both states and keep both menu choices selectable.
                    $current=if ($enabled) { 'On in Windows (Off saved)' } else { 'Off in Windows (On saved)' }
                }
            } elseif ($def.id -eq 'game-mode' -and $live[0].original.Kind -eq 'DWord' -and $live[0].original.Value -in @(0,1)) {
                # Windows Settings uses AutoGameModeEnabled for its Game Mode switch.
                # AllowAutoGameMode is still part of a Suite Apply or Restore.
                $value=if ($live[0].original.Value -eq 1) { 'on' } else { 'off' }
                $current=if ($value -eq 'on') { 'On' } else { 'Off' }
            } elseif ($anyPresent -or $def.recommendedChoice -eq 'windows-default' -or $def.id -in @('classic-menu','shortcut-arrow','fullscreen-optimizations')) {
                $current='Mixed or custom'
                foreach ($opt in $def.options) {
                    $match=$true
                    for ($i=0;$i -lt $def.targets.Count;$i++) {
                        $want=Get-TaC9PreferenceDesired $def $def.targets[$i] $opt.id $live[$i].original
                        if (!(Test-TaC9RpsTweakStateEqual $live[$i].original $want)) { $match=$false; break }
                    }
                    if ($match) {
                        $value=$opt.id
                        $current=if ($anyPresent -or $opt.id -eq 'windows-default') { $opt.label } else { $opt.label+' (Windows default)' }
                        break
                    }
                }
            }
            if ($def.id -eq 'notifications' -and !$reason) {
                $enabled=Get-TaC9PreferenceNotifications
                if (!$anyPresent) {$current=if ($enabled) {'On (Windows default)'} else {'Off (Windows default)'}}
                elseif (!$value -or ($value -eq 'on') -ne $enabled) {
                    $current=if ($enabled) {'On in Windows (custom saved)'} else {'Off in Windows (custom saved)'}
                    $value=$null
                }
            }
        } catch { $reason=$_.Exception.Message; $current='Unavailable'; $value=$null }
        $recommended=if (!$reason) { $def.recommendedChoice }
        [pscustomobject]@{
            id=$def.id;name=$def.name;category=$def.category;description=$def.description;effect=$def.effect
            value=$value;currentLabel=$current;options=$def.options;available= !$reason;reason=[string]$reason
            recommendedChoice=$recommended;matchesRecommendation=([bool]$recommended -and $value -ceq $recommended)
            canUndo=$canUndo;source=(Get-TaC9PreferenceSource $def)
        }
    }
    return [pscustomobject]@{items=@($items)}
}
function Set-TaC9WindowsPreference {
    [CmdletBinding()]
    param([Parameter(Mandatory=$true)][string]$Id,[Parameter(Mandatory=$true)][string]$Choice)
    $ErrorActionPreference='Stop'
    $lock=Enter-TaC9RpsWriteLock
    try {
        $platform=Get-TaC9RpsPlatform
        $defs=@(Get-TaC9PreferenceDefinitions $platform | Where-Object id -ceq $Id)
        if ($defs.Count -ne 1) { throw 'Unknown Windows preference.' }
        $def=$defs[0]
        $restore=$Choice -ceq 'restore'
        if (!$restore -and @($def.options.id) -cnotcontains $Choice) { throw 'Unknown preference option.' }
        $backup=Get-TaC9PreferenceBackupRoot
        $record=Read-TaC9RpsTweakBackup $def $backup
        $live=@(Get-TaC9RpsTweakLiveTargets $def)
        $isDesktop=$def.category -eq 'Desktop' -and $Id -ne 'shortcut-arrow'
        $desktop=$null
        if ($isDesktop) { $desktop=Get-TaC9DesktopViewState -ReadItems:($Id -ne 'desktop-icons') }
        $flag=Get-TaC9PreferenceShellFlagInfo $Id
        $originalFlag=$null
        $originalIcon=$null
        if ($record -and $record.PSObject.Properties['originalDesktopIcon']) {
            if (!$isDesktop -or $Id -eq 'desktop-icons' -or $record.originalDesktopIcon -isnot [bool]) { throw 'Invalid saved desktop icon state.' }
            $originalIcon=$record.originalDesktopIcon
        }
        if ($record -and $record.PSObject.Properties['originalShellFlag']) {
            if (!$flag -or $record.originalShellFlag -isnot [bool]) { throw 'Invalid saved Explorer option state.' }
            $originalFlag=$record.originalShellFlag
        }
        if ($restore) {
            if (!$record) { throw 'No original value is saved for this preference.' }
            $desired=@($record.targets | ForEach-Object { $_.original })
        } else {
            if (!$platform.KnownWindows) { throw 'This preference requires a Windows client installation.' }
            $caps=Get-TaC9PreferenceCapabilities $platform @($def.gate)
            if ($caps[$def.gate]) { throw $caps[$def.gate] }
            $desired=@(for ($i=0;$i -lt $def.targets.Count;$i++) { Get-TaC9PreferenceDesired $def $def.targets[$i] $Choice $live[$i].original })
            if ($Id -eq 'shortcut-arrow' -and $Choice -eq 'off') { Initialize-TaC9PreferenceIcon }
        }
        $changes=@(for ($i=0;$i -lt $def.targets.Count;$i++) { if (!(Test-TaC9RpsTweakStateEqual $live[$i].original $desired[$i])) { $i } })
        $interrupted=$record -and $record.phase -in @('Applying','Undoing')
        $shellRetry=$false
        $liveFolderFlag=$null
        if ($flag -and !$isDesktop) {
            $liveFolderFlag=Get-TaC9PreferenceShellFlag $Id
            $raw=$desired[0]
            $wantedFlag=if ($restore -and $null -ne $originalFlag) { $originalFlag }
                elseif ($raw.Exists -and $raw.Kind -eq 'DWord' -and $raw.Value -in $flag.enabled,$flag.disabled) { $raw.Value -eq $flag.enabled }
            $shellRetry=$null -ne $wantedFlag -and $liveFolderFlag -ne $wantedFlag
        }
        if ($isDesktop) {
            $raw=$desired[0]
            $explicit=$raw.Exists -and $raw.Kind -eq 'DWord' -and $raw.Value -in 0,1
            if ($Id -eq 'desktop-icons') {
                $wantedHidden=if ($restore -and $null -ne $originalFlag) { $originalFlag } elseif ($explicit) { $raw.Value -eq 1 }
                $shellRetry=$null -ne $wantedHidden -and $desktop.Hidden -ne $wantedHidden
            } elseif (!$desktop.Hidden) {
                $wantedVisible=if ($explicit) { $raw.Value -eq 0 } elseif ($restore) { $originalIcon }
                $shellRetry=$null -ne $wantedVisible -and $desktop.Icons.Contains($def.targets[0].name) -ne $wantedVisible
            }
        }
        $clipboardRetry=$false
        if ($Id -eq 'clipboard-history' -and !$changes.Count -and $desired[0].Exists -and $desired[0].Kind -eq 'DWord' -and $desired[0].Value -in @(0,1)) {
            $clipboardRetry=(Get-TaC9PreferenceClipboardHistory) -ne ($desired[0].Value -eq 1)
        }
        $mouseChange=$false
        $mouseHint=''
        if ($Id -eq 'pointer-precision') {
            $liveMouse=@(Get-TaC9PreferenceMouseParameters)
            if ($liveMouse.Count -ne 3) { throw 'Windows could not read the current pointer acceleration.' }
            if ($restore -and $record.PSObject.Properties['originalMouseParameters']) {
                $wantedMouse=@($record.originalMouseParameters)
                $invalid=@($wantedMouse | Where-Object { ($_ -isnot [int] -and $_ -isnot [long]) -or $_ -lt 0 -or $_ -gt [int]::MaxValue })
                if ($wantedMouse.Count -ne 3 -or $invalid.Count -or $wantedMouse[2] -notin @(0,1,2)) { throw 'Invalid saved pointer acceleration parameters.' }
            } else {
                # SPI_GETMOUSE orders the two thresholds before MouseSpeed.
                # Older receipts have only registry values, which may be absent.
                $wantedMouse=@(foreach ($index in @(1,2,0)) {
                    $n=0
                    if ($desired[$index].Exists -and [int]::TryParse([string]$desired[$index].Value,[ref]$n)) { $n }
                })
                if ($restore -and $wantedMouse.Count -ne 3) { $mouseHint='This older backup has no live pointer state. Check Enhance pointer precision in Windows Mouse settings.' }
            }
            $mouseChange=$wantedMouse.Count -eq 3 -and ($wantedMouse -join ',') -cne ($liveMouse -join ',')
        }
        $toggle=$false
        if ($Id -eq 'num-lock') {
            $savedToggle=$record -and $record.PSObject.Properties['originalNumLock']
            if ($savedToggle -and $record.originalNumLock -isnot [bool]) {throw 'Invalid saved Num Lock toggle.'}
            # Older receipts contain registry originals only. Undo cannot
            # reconstruct the previous session toggle from the registry.
            if (!$restore -or $savedToggle) {
                $liveToggle=Get-TaC9PreferenceNumLock
                $wantedToggle=if ($restore) {$record.originalNumLock} else {$Choice -ceq 'on'}
                $toggle=$liveToggle -ne $wantedToggle
            }
        }
        $notificationChange=$false
        $verifyNotifications=$false
        if ($Id -eq 'notifications') {
            $hasOriginal=$record -and $record.PSObject.Properties['originalNotificationPermission']
            if ($hasOriginal -and $record.originalNotificationPermission -isnot [bool]) {throw 'Invalid saved notification permission.'}
            # A legacy receipt saved only registry values. That Suite never changed the
            # active permission, so a direct Undo must leave it alone.
            if (!$restore -or $hasOriginal) {
                $notificationState=Get-TaC9PreferenceNotifications
                $wantedNotification=if ($restore) {$record.originalNotificationPermission} else {$Choice -ceq 'on'}
                $verifyNotifications=$true
                $notificationChange=$notificationState -ne $wantedNotification
            }
        }
        $changed=$changes.Count -gt 0 -or $toggle -or $mouseChange -or $shellRetry -or $notificationChange
        if ($changed) {
            if (!$record) {
                $record=[pscustomobject]@{schema=1;id=$Id;phase='Applying';targets=$live}
                if ($Id -eq 'desktop-icons') {
                    $record | Add-Member -NotePropertyName originalShellFlag -NotePropertyValue $desktop.Hidden
                } elseif ($isDesktop -and !$desktop.Hidden) {
                    $record | Add-Member -NotePropertyName originalDesktopIcon -NotePropertyValue $desktop.Icons.Contains($def.targets[0].name)
                } elseif ($null -ne $liveFolderFlag) {
                    $record | Add-Member -NotePropertyName originalShellFlag -NotePropertyValue $liveFolderFlag
                }
                if ($Id -eq 'classic-menu') { $record | Add-Member -NotePropertyName originalKeys -NotePropertyValue (Get-TaC9ClassicMenuOriginalKeys) }
                if ($Id -eq 'pointer-precision') { $record | Add-Member -NotePropertyName originalMouseParameters -NotePropertyValue $liveMouse }
            }
            if ($Id -eq 'num-lock' -and !$restore -and !$record.PSObject.Properties['originalNumLock']) { $record | Add-Member -NotePropertyName originalNumLock -NotePropertyValue $liveToggle }
            if ($Id -eq 'notifications' -and !$restore -and !$record.PSObject.Properties['originalNotificationPermission']) {
                $record | Add-Member -NotePropertyName originalNotificationPermission -NotePropertyValue $notificationState
            }
            $record.phase=if ($restore) { 'Undoing' } else { 'Applying' }
            Write-TaC9RpsTweakBackup $def $backup $record
            if ($notificationChange) {
                Set-TaC9PreferenceNotifications -Enabled $wantedNotification
                # The native switch also writes ToastEnabled. Re-read every target so
                # Restore faithfully recreates a previously absent or different value.
                $live=@(Get-TaC9RpsTweakLiveTargets $def)
                $changes=@(for ($i=0;$i -lt $def.targets.Count;$i++) {if (!(Test-TaC9RpsTweakStateEqual $live[$i].original $desired[$i])) {$i}})
            }
            # This receipt precedes every write. It remains available for Restore if a
            # process exits or Windows refuses one member of a multi-value preference.
            foreach ($index in $changes) { Set-TaC9PreferenceRegistryValue $def.targets[$index] $desired[$index] }
            if ($toggle) { Set-TaC9PreferenceNumLock $wantedToggle }
            if ($mouseChange) { Set-TaC9PreferenceMouseParameters $wantedMouse }
        }
        if ($Id -eq 'classic-menu' -and $record -and !$desired[0].Exists) { Remove-TaC9ClassicMenuCreatedKeys $record.originalKeys }
        $effect=''
        $shellHint=$null
        if ($changed -or $interrupted -or $clipboardRetry -or $shellRetry) {
            $flagForRestore=if ($restore) { $originalFlag }
            $iconForRestore=if ($restore) { $originalIcon }
            $shellHint=Invoke-TaC9PreferenceShellRefresh -Id $Id -State $desired[0] -OriginalFlag $flagForRestore -Definition $def -OriginalIcon $iconForRestore
            $effect=(@($def.effect,$mouseHint,$shellHint) | Where-Object { $_ }) -join ' '
        }
        if ($isDesktop -and $Id -ne 'desktop-icons' -and $desktop.Hidden) {
            $effect='All desktop icons are hidden. This individual choice takes effect when desktop icons are shown.'
        }
        if ($verifyNotifications -and (Get-TaC9PreferenceNotifications) -ne $wantedNotification) {throw 'Windows did not confirm the requested notification permission. Check Settings > System > Notifications.'}
        if (!$shellHint) {
            if ($restore) { Write-TaC9RpsTweakBackup $def $backup $null }
            elseif ($record -and $record.phase -ne 'Applied') { $record.phase='Applied'; Write-TaC9RpsTweakBackup $def $backup $record }
        }
        # A successful registry readback or broadcast does not observe the
        # taskbar, a running game or a driver after restart.
        $observed=if ($isDesktop) {
            $Id -eq 'desktop-icons' -or (!$desktop.Hidden -and ($explicit -or ($restore -and $null -ne $originalIcon)))
        } elseif ($verifyNotifications) {$true}
        elseif ($flag) { $null -ne $wantedFlag }
        elseif ($Id -eq 'pointer-precision') { $wantedMouse.Count -eq 3 }
        else { $Id -eq 'clipboard-history' -and $desired[0].Exists -and $desired[0].Kind -eq 'DWord' -and $desired[0].Value -in 0,1 }
        $status=if ($restore) {
            if ($observed -and !$effect) { 'Original settings restored.' } else { 'Original values restored.' }
        } elseif (!$changed -and !$interrupted -and !$clipboardRetry) {
            if ($observed) { 'Windows already has this choice.' } else { 'This choice is already saved.' }
        } elseif ($observed -and !$effect) { 'Choice applied and verified.' }
        else { 'Choice saved.' }
        return [pscustomobject]@{success=$true;id=$Id;choice=$Choice;status=$status;effect=$effect;message=($def.name+' - '+$status+' '+$effect).TrimEnd()}
    } finally { $lock.ReleaseMutex(); $lock.Dispose() }
}
