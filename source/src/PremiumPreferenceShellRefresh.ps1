# Refresh the interactive shell after a Windows preference has been saved.
function Get-TaC9PreferenceShellRefreshKind {
    param([string]$Id)
    switch ($Id) {
        { $_ -in @('this-pc','recycle-bin','user-files','network','control-panel','desktop-icons') } { return 'desktop' }
        { $_ -in @('explorer-notices','compact-explorer','item-checkboxes','file-extensions','hidden-files','full-explorer-path','status-bar') } { return 'folders' }
        { $_ -in @('taskbar-alignment','combine-buttons','widgets-button','task-view','end-task','clock-seconds','taskbar-search','last-active','battery-percent') } { return 'taskbar' }
        { $_ -in @('snap-layouts','window-shake') } { return 'shellstate' }
        { $_ -in @('shortcut-arrow','classic-menu') } { return 'associations' }
        'dark-mode' { return 'theme' }
        'clipboard-history' { return 'clipboard' }
    }
}

function Initialize-TaC9PreferenceShellRefresh {
    if ('TaC9.PreferenceShell' -as [type]) { return }
    Add-Type -ErrorAction Stop -TypeDefinition @'
using System;
using System.Diagnostics;
using System.IO;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Threading;

namespace TaC9 {
    public static class PreferenceShell {
        // SHELLSTATE uses fixed 32-bit fields even in a 64-bit process.
        [StructLayout(LayoutKind.Explicit, Size=32)]
        private struct ShellState {
            [FieldOffset(0)] public uint flags;
            [FieldOffset(28)] public uint extraFlags;
        }
        [DllImport("shell32.dll", ExactSpelling=true)]
        private static extern void SHGetSetSettings(ref ShellState state, uint mask, bool set);
        [DllImport("shell32.dll", ExactSpelling=true)]
        private static extern void SHChangeNotify(int change, uint flags, IntPtr item, IntPtr unused);
        [DllImport("shell32.dll", ExactSpelling=true)]
        private static extern int SHGetSpecialFolderLocation(IntPtr owner, int folder, out IntPtr pidl);
        [DllImport("user32.dll", CharSet=CharSet.Unicode)]
        private static extern IntPtr SendMessageTimeout(IntPtr window, uint message, UIntPtr wParam,
            string area, uint flags, uint timeout, out UIntPtr result);
        [DllImport("user32.dll", CharSet=CharSet.Unicode)]
        private static extern IntPtr FindWindowEx(IntPtr parent, IntPtr after, string name, string title);

        public static bool ReadFlag(uint mask, uint first, uint last) {
            var observed = new ShellState();
            SHGetSetSettings(ref observed, mask, false);
            return (observed.flags & first) != 0 || (observed.extraFlags & last) != 0;
        }
        public static bool SetFlag(uint mask, uint first, uint last, bool enabled) {
            if (ReadFlag(mask, first, last) != enabled) {
                var state = new ShellState();
                if (enabled) { state.flags = first; state.extraFlags = last; }
                SHGetSetSettings(ref state, mask, true);
            }
            return ReadFlag(mask, first, last) == enabled;
        }

        private static bool NotifyWindow(IntPtr window, string area) {
            UIntPtr result;
            const uint WM_SETTINGCHANGE = 0x1a;
            const uint SMTO_ABORTIFHUNG = 2;
            return SendMessageTimeout(window, WM_SETTINGCHANGE, UIntPtr.Zero, area,
                SMTO_ABORTIFHUNG, 150, out result) != IntPtr.Zero;
        }
        private static bool NotifyTaskbars() {
            IntPtr main = FindWindowEx(IntPtr.Zero, IntPtr.Zero, "Shell_TrayWnd", null);
            if (main == IntPtr.Zero) return false;
            bool ok = NotifyWindow(main, "TraySettings");
            IntPtr other = IntPtr.Zero;
            while ((other = FindWindowEx(IntPtr.Zero, other, "Shell_SecondaryTrayWnd", null)) != IntPtr.Zero)
                ok = NotifyWindow(other, "TraySettings") && ok;
            return ok;
        }
        private static bool NotifyDesktop() {
            IntPtr desktop;
            // CSIDL_DESKTOP identifies the virtual desktop including its namespace icons.
            if (SHGetSpecialFolderLocation(IntPtr.Zero, 0, out desktop) != 0 || desktop == IntPtr.Zero) return false;
            try { SHChangeNotify(0x1000 /* SHCNE_UPDATEDIR */, 0 /* SHCNF_IDLIST */, desktop, IntPtr.Zero); }
            finally { Marshal.FreeCoTaskMem(desktop); }
            return true;
        }
        private static void Release(object obj) {
            if (obj != null && Marshal.IsComObject(obj)) Marshal.ReleaseComObject(obj);
        }
        private static bool RefreshExplorerViews(bool desktopOnly) {
            Type type = Type.GetTypeFromCLSID(new Guid("9BA05972-F6A8-11CF-A442-00A0C90A8F39"));
            object windows = Activator.CreateInstance(type);
            bool ok = true;
            try {
                int count = desktopOnly ? 1 : (int)type.InvokeMember("Count", BindingFlags.GetProperty, null, windows, null);
                for (int i = 0; i < count; i++) {
                    object window = null;
                    try {
                        // A VT_UI4 asks IShellWindows for a window of the given type
                        // (SWC_DESKTOP = 8); a VT_I4 indexes its list of open windows.
                        object index = desktopOnly ? (object)(uint)8 : i;
                        window = type.InvokeMember("Item", BindingFlags.InvokeMethod, null, windows, new object[]{index});
                        if (window == null) {
                            if (desktopOnly) return false;
                            continue;
                        }
                        Type current = window.GetType();
                        // IShellWindows can also list web browsers. Refresh Explorer only.
                        string program = (string)current.InvokeMember("FullName", BindingFlags.GetProperty, null, window, null);
                        if (String.Equals(Path.GetFileName(program), "explorer.exe", StringComparison.OrdinalIgnoreCase))
                            current.InvokeMember("Refresh", BindingFlags.InvokeMethod, null, window, null);
                    } catch (Exception) { ok = false; } // A window can close during the enumeration.
                    finally { Release(window); }
                }
            } finally { Release(windows); }
            return ok;
        }
        public static bool Refresh(string kind) {
            if (!Environment.UserInteractive || Process.GetCurrentProcess().SessionId == 0) return false;
            bool ok = false;
            // Broadcast timeouts are per recipient. Bound the whole wait, including COM
            // calls into busy Explorer windows. This thread only asks views to refresh.
            var worker = new Thread(delegate() {
                try {
                    IntPtr broadcast = new IntPtr(0xffff);
                    switch (kind) {
                        case "taskbar": ok = NotifyTaskbars(); break;
                        case "theme": ok = NotifyWindow(broadcast, "ImmersiveColorSet"); break;
                        case "clipboard":
                            ok = NotifyWindow(broadcast, @"Software\Microsoft\Clipboard");
                            break;
                        case "desktop":
                            NotifyWindow(broadcast, "ShellState");
                            ok = NotifyDesktop();
                            // Desktop automation varies by shell version. A namespace
                            // notification still reaches Explorer if automation is unavailable.
                            ok = RefreshExplorerViews(true) || ok;
                            break;
                        case "folders":
                            NotifyWindow(broadcast, "ShellState");
                            ok = NotifyDesktop();
                            ok = RefreshExplorerViews(false) && ok;
                            break;
                        case "associations":
                            SHChangeNotify(0x08000000 /* SHCNE_ASSOCCHANGED */, 0, IntPtr.Zero, IntPtr.Zero);
                            ok = NotifyDesktop(); break;
                        case "shellstate":
                            ok = NotifyWindow(broadcast, @"Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced");
                            break;
                    }
                } catch (Exception) { ok = false; }
            });
            worker.IsBackground = true;
            worker.SetApartmentState(ApartmentState.STA);
            worker.Start();
            return worker.Join(2500) && ok;
        }
    }
}
'@
}

function Get-TaC9PreferenceClipboardHistory {
    try { return [Windows.ApplicationModel.DataTransfer.Clipboard,Windows.ApplicationModel.DataTransfer,ContentType=WindowsRuntime]::IsHistoryEnabled() }
    catch { throw 'Windows could not read the active clipboard history setting.' }
}

function Get-TaC9PreferenceShellFlagInfo {
    param([string]$Id)
    # mask selects one setting; first/last identify its bit in the native SHELLSTATE.
    switch ($Id) {
        'desktop-icons'   { return @{name='HideIcons'; mask=0x4000; first=0x1000; last=0; enabled=1; disabled=0; default=$false} }
        'file-extensions' { return @{name='HideFileExt'; mask=0x2; first=0x2; last=0; enabled=0; disabled=1; default=$false} }
        'hidden-files'    { return @{name='Hidden'; mask=0x1; first=0x1; last=0; enabled=1; disabled=2; default=$false} }
        'item-checkboxes' { return @{name='AutoCheckSelect'; mask=0x800000; first=0; last=0x8; enabled=1; disabled=0; default=$false} }
        'status-bar'      { return @{name='ShowStatusBar'; mask=0x4000000; first=0; last=0x40; enabled=1; disabled=0; default=$true} }
    }
}

function Get-TaC9PreferenceShellFlag {
    param([string]$Id)
    $flag=Get-TaC9PreferenceShellFlagInfo $Id
    if (!$flag) { return }
    Initialize-TaC9PreferenceShellRefresh
    return [TaC9.PreferenceShell]::ReadFlag($flag.mask,$flag.first,$flag.last)
}

function Invoke-TaC9PreferenceShellRefresh {
    param([string]$Id,$State,$OriginalFlag)
    $kind = Get-TaC9PreferenceShellRefreshKind $Id
    if (!$kind) { return }
    try {
        Initialize-TaC9PreferenceShellRefresh
        $confirmed = $true
        $flag = Get-TaC9PreferenceShellFlagInfo $Id
        $wantedFlag = $null
        if ($flag) {
            $explicit = $State.Exists -and $State.Kind -eq 'DWord' -and $State.Value -in $flag.enabled,$flag.disabled
            if ($explicit) { $wantedFlag = $State.Value -eq $flag.enabled }
            elseif ($OriginalFlag -is [bool]) { $wantedFlag = $OriginalFlag }
            elseif (!$State.Exists) { $wantedFlag = $flag.default } # Legacy receipt without a session snapshot.
            if ($null -ne $wantedFlag) {
                try {
                    $confirmed = [TaC9.PreferenceShell]::SetFlag($flag.mask,$flag.first,$flag.last,$wantedFlag)
                } finally {
                    if (!$explicit) {
                        # The native setter can recreate a concrete DWORD. Restore the precise
                        # previous registry representation while retaining its live shell bit.
                        $path = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'
                        $raw = Get-TaC9RpsRegistry $path $flag.name
                        if (!(Test-TaC9RpsTweakStateEqual $raw $State)) {
                            $written = if ($wantedFlag) { $flag.enabled } else { $flag.disabled }
                            if (!$raw.Exists -or $raw.Kind -ne 'DWord' -or $raw.Value -ne $written) { throw 'The Explorer setting changed during refresh.' }
                            Set-TaC9RpsRegistry $path $flag.name $State
                        }
                    }
                }
            }
        }
        $delivered = [TaC9.PreferenceShell]::Refresh($kind)
        if ($null -ne $wantedFlag) { $confirmed = $confirmed -and ([TaC9.PreferenceShell]::ReadFlag($flag.mask,$flag.first,$flag.last) -eq $wantedFlag) }
        if ($kind -eq 'clipboard' -and $State.Exists -and $State.Kind -eq 'DWord' -and $State.Value -in 0,1) {
            # The WinRT API reports the effective setting, including organization policy.
            # It exposes no setter. Give the clipboard service time to observe the choice.
            $wanted = $State.Value -eq 1
            for ($attempt=0; $attempt -lt 5; $attempt++) {
                if ((Get-TaC9PreferenceClipboardHistory) -eq $wanted) { return }
                if ($attempt -lt 4) { Start-Sleep -Milliseconds 120 }
            }
        } elseif ($delivered -and $confirmed) { return }
    } catch { }
    switch ($kind) {
        'theme'   { return 'If an open app still shows the previous theme, reopen that app.' }
        'desktop' { return 'If the desktop still shows the previous icons, refresh the desktop.' }
        'folders' { return 'If an open folder still shows the previous setting, refresh or reopen that folder.' }
        'clipboard' { return 'Windows saved this choice. Check System > Clipboard to confirm whether clipboard history is available for this account.' }
        default   { return 'Windows saved this choice, but the shell did not confirm the refresh. Check the setting in Windows.' }
    }
}
