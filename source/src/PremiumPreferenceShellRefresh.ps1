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

        // The desktop's "Show desktop icons" menu changes FWF_NOICONS on its
        // active folder view. Updating the Explorer\Advanced preference alone
        // does not change this view. SID_SFolderView returns that exact view.
        [ComImport, Guid("6D5140C1-7436-11CE-8034-00AA006009FA"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
        private interface IShellServices {
            void QueryService(ref Guid service, ref Guid iid, [MarshalAs(UnmanagedType.Interface)] out IFolderView2 view);
        }
        [ComImport, Guid("1AF3A467-214F-4298-908E-06B03E0B39F9"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
        private interface IFolderView2 {
            // Methods before SetCurrentFolderFlags must retain their SDK vtable order.
            void GetCurrentViewMode(); void SetCurrentViewMode(); void GetFolder(); void Item(); void ItemCount(uint flags, out int count);
            void Items(uint flags, ref Guid iid, [MarshalAs(UnmanagedType.Interface)] out IEnumIDList items);
            void GetSelectionMarkedItem(); void GetFocusedItem(); void GetItemPosition(); void GetSpacing();
            void GetDefaultSpacing(); void GetAutoArrange(); void SelectItem(); void SelectAndPositionItems();
            void SetGroupBy(); void GetGroupBy(); void SetViewProperty(); void GetViewProperty();
            void SetTileViewProperties(); void SetExtendedTileViewProperties(); void SetText();
            void SetCurrentFolderFlags(uint mask, uint flags);
            void GetCurrentFolderFlags(out uint flags);
        }
        [ComImport, Guid("000214F2-0000-0000-C000-000000000046"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
        private interface IEnumIDList {
            [PreserveSig] int Next(uint count, [Out, MarshalAs(UnmanagedType.LPArray, SizeParamIndex=0)] IntPtr[] items, out uint fetched);
        }
        [StructLayout(LayoutKind.Sequential)]
        private struct ShellDescriptionId { public uint kind; public Guid clsid; }
        [DllImport("shell32.dll", ExactSpelling=true)]
        private static extern int SHGetDesktopFolder(out IntPtr folder);
        [DllImport("shell32.dll", ExactSpelling=true)]
        private static extern int SHGetDataFromIDListW(IntPtr folder, IntPtr item, int format, out ShellDescriptionId data, int size);

        public sealed class DesktopState {
            public bool Hidden;
            public readonly System.Collections.Generic.HashSet<string> Icons =
                new System.Collections.Generic.HashSet<string>(StringComparer.OrdinalIgnoreCase);
        }
        public static DesktopState DesktopView(bool? setHidden, bool refresh, bool readItems) {
            if (!Environment.UserInteractive || Process.GetCurrentProcess().SessionId == 0)
                throw new InvalidOperationException("The interactive Windows desktop is unavailable.");
            var type = Type.GetTypeFromCLSID(new Guid("9BA05972-F6A8-11CF-A442-00A0C90A8F39"));
            object windows = null, desktop = null;
            IFolderView2 view = null; IEnumIDList items = null;
            IntPtr folder = IntPtr.Zero;
            try {
                windows = Activator.CreateInstance(type);
                desktop = type.InvokeMember("Item", BindingFlags.InvokeMethod, null, windows, new object[]{(uint)8});
                if (desktop == null) throw new InvalidOperationException("Explorer's desktop is unavailable.");
                var service = new Guid("CDE725B0-CCC9-4519-917E-325D72FAB4CE");
                var iid = typeof(IFolderView2).GUID;
                ((IShellServices)desktop).QueryService(ref service, ref iid, out view);
                const uint noIcons = 0x1000;
                uint flags;
                view.GetCurrentFolderFlags(out flags);
                if (setHidden.HasValue && ((flags & noIcons) != 0) != setHidden.Value) {
                    view.SetCurrentFolderFlags(noIcons, setHidden.Value ? noIcons : 0);
                    view.GetCurrentFolderFlags(out flags);
                }
                if (refresh) {
                    NotifyDesktop();
                    desktop.GetType().InvokeMember("Refresh", BindingFlags.InvokeMethod, null, desktop, null);
                }
                var result = new DesktopState { Hidden = (flags & noIcons) != 0 };
                if (!readItems || result.Hidden) return result;
                // SVGIO_ALLVIEW enumerates Explorer's actual desktop view. A folder
                // namespace query also contains items the user hid on the desktop.
                int count;
                view.ItemCount(2, out count);
                if (count == 0) return result;
                iid = typeof(IEnumIDList).GUID;
                view.Items(2, ref iid, out items);
                if (items == null) throw new COMException("Explorer's desktop items are being reloaded.", unchecked((int)0x80070490));
                Marshal.ThrowExceptionForHR(SHGetDesktopFolder(out folder));
                int size = Marshal.SizeOf(typeof(ShellDescriptionId));
                IntPtr[] batch = new IntPtr[32];
                uint fetched;
                int hr, seen = 0;
                do {
                    hr = items.Next((uint)batch.Length, batch, out fetched);
                    try {
                        Marshal.ThrowExceptionForHR(hr);
                        seen += (int)fetched;
                        for (int n = 0; n < fetched; n++) {
                            // A registered desktop item is identified by its CLSID even when
                            // its parsing name resolves to a physical path (User Files).
                            ShellDescriptionId item;
                            if (SHGetDataFromIDListW(folder, batch[n], 3 /* SHGDFIL_DESCRIPTIONID */, out item, size) == 0 &&
                                item.kind == 1 /* SHDID_ROOT_REGITEM */) result.Icons.Add(item.clsid.ToString("B"));
                        }
                    } finally {
                        for (int n = 0; n < fetched; n++) Marshal.FreeCoTaskMem(batch[n]);
                    }
                } while (hr == 0 && fetched != 0);
                if (seen != count) throw new COMException("Explorer's desktop contents changed during the read.", unchecked((int)0x80070490));
                return result;
            } finally {
                if (folder != IntPtr.Zero) Marshal.Release(folder);
                Release(items); Release(view); Release(desktop); Release(windows);
            }
        }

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
        private static bool RefreshExplorerViews() {
            Type type = Type.GetTypeFromCLSID(new Guid("9BA05972-F6A8-11CF-A442-00A0C90A8F39"));
            object windows = Activator.CreateInstance(type);
            bool ok = true;
            try {
                int count = (int)type.InvokeMember("Count", BindingFlags.GetProperty, null, windows, null);
                for (int i = 0; i < count; i++) {
                    object window = null;
                    try {
                        window = type.InvokeMember("Item", BindingFlags.InvokeMethod, null, windows, new object[]{i});
                        if (window == null) continue;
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
                        case "folders":
                            NotifyWindow(broadcast, "ShellState");
                            ok = NotifyDesktop();
                            ok = RefreshExplorerViews() && ok;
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
    if ($Id -eq 'desktop-icons') { return (Get-TaC9DesktopViewState).Hidden }
    return [TaC9.PreferenceShell]::ReadFlag($flag.mask,$flag.first,$flag.last)
}

function Get-TaC9DesktopViewState {
    param([switch]$ReadItems)
    Initialize-TaC9PreferenceShellRefresh
    for ($attempt=0; $attempt -lt 6; $attempt++) {
        try { return [TaC9.PreferenceShell]::DesktopView($null,$false,$ReadItems.IsPresent) }
        catch {
            # Explorer can replace the folder view or its item collection during refresh.
            if ($_.Exception.GetBaseException().HResult -ne -2147023728 -or $attempt -eq 5) { throw }
            Start-Sleep -Milliseconds 100
        }
    }
}

function Sync-TaC9DesktopPreference {
    param($Definition,$State,$OriginalFlag,$OriginalIcon)
    Initialize-TaC9PreferenceShellRefresh
    $target=$Definition.targets[0]
    if ($Definition.id -eq 'desktop-icons') {
        $explicit=$State.Exists -and $State.Kind -eq 'DWord' -and $State.Value -in 0,1
        $hidden=if ($OriginalFlag -is [bool]) { $OriginalFlag } elseif ($explicit) { $State.Value -eq 1 } else { $false }
        # Persist the shell setting and apply the same choice to Explorer's active view.
        [void][TaC9.PreferenceShell]::SetFlag(0x4000,0x1000,0,$hidden)
        $view=[TaC9.PreferenceShell]::DesktopView($hidden,$false,$false)
        $raw=Get-TaC9RpsRegistry $target.path $target.name
        if (!(Test-TaC9RpsTweakStateEqual $raw $State)) {
            # Explorer may materialize HideIcons when an Undo restores an absent value.
            if (!$raw.Exists -or $raw.Kind -ne 'DWord' -or $raw.Value -ne [int]$hidden) { throw 'Desktop icon settings changed during the update.' }
            Set-TaC9RpsRegistry $target.path $target.name $State
        }
        if ((Get-TaC9DesktopViewState).Hidden -ne $hidden) { throw 'Explorer did not apply the requested desktop icon visibility.' }
        return
    }

    $wanted=if ($State.Exists -and $State.Kind -eq 'DWord' -and $State.Value -in 0,1) { $State.Value -eq 0 } else { $OriginalIcon }
    # A fresh instance of the live view is checked after its asynchronous refresh.
    [void][TaC9.PreferenceShell]::DesktopView($null,$true,$false)
    $previousMatch=$false
    for ($attempt=0; $attempt -lt 20; $attempt++) {
        Start-Sleep -Milliseconds 100
        $view=Get-TaC9DesktopViewState -ReadItems
        if ($view.Hidden) { return }
        $choiceMatches=$null -eq $wanted -or $view.Icons.Contains($target.name) -eq $wanted
        if ($choiceMatches -and $previousMatch) { return }
        $previousMatch=$choiceMatches
    }
    throw ('Explorer did not confirm the requested change to '+$Definition.name+'.')
}

function Invoke-TaC9PreferenceShellRefresh {
    param([string]$Id,$State,$OriginalFlag,$Definition,$OriginalIcon)
    $kind = Get-TaC9PreferenceShellRefreshKind $Id
    if (!$kind) { return }
    if ($kind -eq 'desktop') {
        if (!$Definition -or $Definition.id -cne $Id) { throw 'The selected desktop preference is unavailable.' }
        Sync-TaC9DesktopPreference $Definition $State $OriginalFlag $OriginalIcon
        return
    }
    try {
        Initialize-TaC9PreferenceShellRefresh
        $confirmed = $true
        $flag = Get-TaC9PreferenceShellFlagInfo $Id
        $wantedFlag = $null
        if ($flag) {
            $explicit = $State.Exists -and $State.Kind -eq 'DWord' -and $State.Value -in $flag.enabled,$flag.disabled
            if ($OriginalFlag -is [bool]) { $wantedFlag = $OriginalFlag }
            elseif ($explicit) { $wantedFlag = $State.Value -eq $flag.enabled }
            elseif (!$State.Exists) { $wantedFlag = $flag.default } # Legacy receipt without a session snapshot.
            if ($null -ne $wantedFlag) {
                try {
                    $confirmed = [TaC9.PreferenceShell]::SetFlag($flag.mask,$flag.first,$flag.last,$wantedFlag)
                } finally {
                    if (!$explicit -or $wantedFlag -ne ($State.Value -eq $flag.enabled)) {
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
        'folders' { return 'If an open folder still shows the previous setting, refresh or reopen that folder.' }
        'clipboard' { return 'Windows saved this choice. Check System > Clipboard to confirm whether clipboard history is available for this account.' }
        default   { return 'Windows saved this choice, but the shell did not confirm the refresh. Check the setting in Windows.' }
    }
}
