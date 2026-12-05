# The automatic driver flow owns only the windows it launches here. The caller
# verifies the NPI package and imports its profile before the GUI Apply step.
function Initialize-TaC9GpuBackgroundUi {
    if ('TaC9.Gpu.BackgroundUiSession' -as [type]) { return }
    $source=@'
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;
using System.Windows.Automation;

namespace TaC9.Gpu {
    public sealed class BackgroundUiResult {
        public bool Ready;
        public bool Accepted;
        public bool ApplyInvoked;
        public bool Completed;
        public bool Closed;
        public bool Advanced3DModeVerified;
        public int ProcessId;
        public string Diagnostics;
    }

    public sealed class BackgroundUiSession : IDisposable {
        private readonly string expectedPath;
        private readonly bool useAutomation;
        private readonly HashSet<int> before = new HashSet<int>();
        private readonly HashSet<int> owned = new HashSet<int>();
        private readonly Dictionary<int,long> ownedStarts = new Dictionary<int,long>();
        // Keep launch handles until disposal: a dead parent's PID must not be
        // recycled while it is being used to verify a successor's lineage.
        private readonly Dictionary<int,Process> ownedPanelProcesses = new Dictionary<int,Process>();
        private readonly Dictionary<int,int> ownedPanelSessions = new Dictionary<int,int>();
        private readonly Dictionary<IntPtr,Rectangle> originalBounds = new Dictionary<IntPtr,Rectangle>();
        private readonly object sync = new object();
        private volatile bool stopped;
        private volatile bool closing;
        private volatile bool launchStarted;
        private volatile bool brokerLaunch;
        private volatile int launchedPid;
        private long launchedAt;
        private Thread guard;
        private WinEventDelegate eventCallback;
        private IntPtr hook;
        private IntPtr foregroundHook;
        private BackgroundUiResult result;
        private Exception failure;
        private Exception guardFailure;
        private IntPtr previousForeground;
        private volatile string diagnostics="Background UI launch has not started.";
        private string automationNote="not queried";
        private string npiButtonDiagnostics="not queried";
        private bool nativePanelMode;
        private int panelRetryCount;
        private int panelSuccessorCount;
        private int panelConsentClicks;
        private long panelLastScan=-1000;
        private long panelEmptySince=-1;
        private bool panelScanSucceeded;
        private int panelCandidateCount;
        private string panelCandidates="not scanned";
        private string panelTransition="initial launch";
        private bool advancedPreviewMode;
        private bool verifyPreviewOnly;
        private bool previewLabelsLoaded;
        private long previewLabelsAttempt;
        private bool previewRadioInvoked;
        private bool previewApplyInvoked;
        private bool previewApplyNotified;
        private long previewSelectedAt;
        private long previewAppliedAt;
        private IntPtr previewTreeItem;
        private readonly HashSet<string> previewTitles=new HashSet<string>(StringComparer.OrdinalIgnoreCase) { "Adjust image settings with preview" };
        private readonly HashSet<string> applyTitles=new HashSet<string>(StringComparer.OrdinalIgnoreCase) { "Apply" };
        public string Diagnostics { get { return diagnostics; } }
        private delegate bool EnumWindowDelegate(IntPtr hwnd, IntPtr value);
        private delegate void WinEventDelegate(IntPtr hook, uint evt, IntPtr hwnd, int objectId, int childId, uint thread, uint time);
        [StructLayout(LayoutKind.Sequential)] private struct Message { public IntPtr hwnd; public uint message; public IntPtr wParam; public IntPtr lParam; public uint time; public int x; public int y; }
        [StructLayout(LayoutKind.Sequential)] private struct Rectangle { public int Left,Top,Right,Bottom; }
        [DllImport("user32.dll")] private static extern bool EnumWindows(EnumWindowDelegate callback, IntPtr value);
        [DllImport("user32.dll")] private static extern bool EnumChildWindows(IntPtr parent, EnumWindowDelegate callback, IntPtr value);
        [DllImport("user32.dll")] private static extern bool IsWindowEnabled(IntPtr hwnd);
        [DllImport("user32.dll")] private static extern bool IsWindowVisible(IntPtr hwnd);
        [DllImport("user32.dll")] private static extern bool EnableWindow(IntPtr hwnd,bool enable);
        [DllImport("user32.dll")] private static extern IntPtr GetParent(IntPtr hwnd);
        [DllImport("user32.dll")] private static extern int GetDlgCtrlID(IntPtr hwnd);
        [DllImport("user32.dll",CharSet=CharSet.Unicode)] private static extern int GetWindowText(IntPtr hwnd,StringBuilder text,int capacity);
        [DllImport("user32.dll")] private static extern uint GetWindowThreadProcessId(IntPtr hwnd, out int pid);
        [DllImport("user32.dll")] private static extern bool SetWindowPos(IntPtr hwnd, IntPtr after, int x, int y, int width, int height, uint flags);
        [DllImport("user32.dll")] private static extern bool GetWindowRect(IntPtr hwnd, out Rectangle rectangle);
        [DllImport("user32.dll")] private static extern int GetWindowLong(IntPtr hwnd,int index);
        [DllImport("user32.dll",CharSet=CharSet.Auto)] private static extern int GetClassName(IntPtr hwnd,StringBuilder name,int capacity);
        [DllImport("user32.dll")] private static extern int SetWindowLong(IntPtr hwnd,int index,int value);
        [DllImport("user32.dll")] private static extern bool ShowWindow(IntPtr hwnd,int command);
        [DllImport("user32.dll")] private static extern int GetSystemMetrics(int index);
        [DllImport("user32.dll")] private static extern IntPtr GetForegroundWindow();
        [DllImport("user32.dll")] private static extern bool SetForegroundWindow(IntPtr hwnd);
        [DllImport("user32.dll")] private static extern bool PostMessage(IntPtr hwnd, uint message, IntPtr wParam, IntPtr lParam);
        [DllImport("user32.dll")] private static extern IntPtr SendMessageTimeout(IntPtr hwnd, uint message, IntPtr wParam, IntPtr lParam, uint flags, uint timeout, out IntPtr result);
        [DllImport("user32.dll",EntryPoint="SendMessageTimeoutW",CharSet=CharSet.Unicode)] private static extern IntPtr SendMessageTextTimeout(IntPtr hwnd, uint message, IntPtr wParam, StringBuilder text, uint flags, uint timeout, out IntPtr result);
        [DllImport("user32.dll")] private static extern IntPtr SetWinEventHook(uint min, uint max, IntPtr module, WinEventDelegate callback, uint pid, uint thread, uint flags);
        [DllImport("user32.dll")] private static extern bool UnhookWinEvent(IntPtr hook);
        [DllImport("user32.dll")] private static extern bool PeekMessage(out Message message, IntPtr hwnd, uint min, uint max, uint remove);
        [DllImport("user32.dll")] private static extern bool TranslateMessage(ref Message message);
        [DllImport("user32.dll")] private static extern IntPtr DispatchMessage(ref Message message);
        [DllImport("kernel32.dll")] private static extern IntPtr OpenProcess(uint access,bool inherit,int pid);
        [DllImport("kernel32.dll")] private static extern bool CloseHandle(IntPtr handle);
        [DllImport("kernel32.dll")] private static extern bool IsWow64Process(IntPtr process,out bool wow64);
        [DllImport("kernel32.dll")] private static extern IntPtr VirtualAllocEx(IntPtr process,IntPtr address,UIntPtr size,uint allocation,uint protection);
        [DllImport("kernel32.dll")] private static extern bool VirtualFreeEx(IntPtr process,IntPtr address,UIntPtr size,uint freeType);
        [DllImport("kernel32.dll")] private static extern bool WriteProcessMemory(IntPtr process,IntPtr address,byte[] data,int size,out IntPtr written);
        [DllImport("kernel32.dll")] private static extern bool ReadProcessMemory(IntPtr process,IntPtr address,byte[] data,int size,out IntPtr read);
        [DllImport("kernel32.dll",CharSet=CharSet.Unicode)] private static extern IntPtr LoadLibraryEx(string path,IntPtr file,uint flags);
        [DllImport("kernel32.dll")] private static extern bool FreeLibrary(IntPtr module);
        [StructLayout(LayoutKind.Sequential,CharSet=CharSet.Unicode)] private struct ProcessEntry {
            public uint Size,Usage,Pid;
            public UIntPtr Heap;
            public uint Module,Threads,ParentPid;
            public int Priority;
            public uint Flags;
            [MarshalAs(UnmanagedType.ByValTStr,SizeConst=260)] public string Exe;
        }
        [DllImport("kernel32.dll",SetLastError=true)] private static extern IntPtr CreateToolhelp32Snapshot(uint flags,uint pid);
        [DllImport("kernel32.dll",EntryPoint="Process32FirstW",CharSet=CharSet.Unicode,SetLastError=true)] private static extern bool Process32First(IntPtr snapshot,ref ProcessEntry entry);
        [DllImport("kernel32.dll",EntryPoint="Process32NextW",CharSet=CharSet.Unicode,SetLastError=true)] private static extern bool Process32Next(IntPtr snapshot,ref ProcessEntry entry);
        private delegate bool ResourceLanguageCallback(IntPtr module,IntPtr type,IntPtr name,ushort language,IntPtr parameter);
        [DllImport("kernel32.dll",CharSet=CharSet.Unicode)] private static extern bool EnumResourceLanguages(IntPtr module,IntPtr type,IntPtr name,ResourceLanguageCallback callback,IntPtr parameter);
        [DllImport("kernel32.dll",CharSet=CharSet.Unicode)] private static extern IntPtr FindResourceEx(IntPtr module,IntPtr type,IntPtr name,ushort language);
        [DllImport("kernel32.dll")] private static extern IntPtr LoadResource(IntPtr module,IntPtr resource);
        [DllImport("kernel32.dll")] private static extern IntPtr LockResource(IntPtr resource);
        [DllImport("kernel32.dll")] private static extern uint SizeofResource(IntPtr module,IntPtr resource);

        public BackgroundUiSession(string executable) : this(executable,true) { }
        public BackgroundUiSession(string executable,bool useAutomation) {
            expectedPath=Path.GetFullPath(executable);
            this.useAutomation=useAutomation;
            foreach (Process process in Process.GetProcessesByName(Path.GetFileNameWithoutExtension(expectedPath))) {
                using(process) { before.Add(process.Id); }
            }
        }
        private bool Owns(int pid) {
            if (!launchStarted || pid<=0 || before.Contains(pid)) return false;
            if(!brokerLaunch && pid!=launchedPid) {
                lock(sync) { if(!nativePanelMode || !ownedPanelProcesses.ContainsKey(pid)) return false; }
            }
            lock(sync) { if (owned.Contains(pid)) return IsExpectedProcess(pid); }
            if (!IsExpectedProcess(pid)) return false;
            lock(sync) {
                // A brokered activation has no useful launcher PID. Claim only
                // its first new exact-path process, never later unrelated ones.
                if(brokerLaunch && owned.Count>0) return false;
                owned.Add(pid);
                using(Process process=Process.GetProcessById(pid)) ownedStarts[pid]=process.StartTime.ToUniversalTime().Ticks;
            }
            return true;
        }
        private void RememberPanelProcess(Process process) {
            // Open the handle before reading identity; keep it alive after exit
            // so this PID cannot be mistaken for a subsequently reused parent.
            IntPtr handle=process.Handle;
            int pid=process.Id,session=process.SessionId;
            long started=process.StartTime.ToUniversalTime().Ticks;
            lock(sync) {
                owned.Add(pid);ownedStarts[pid]=started;
                ownedPanelProcesses.Add(pid,process);ownedPanelSessions.Add(pid,session);
            }
        }
        private bool PanelProcessesExited() {
            lock(sync) {
                if(ownedPanelProcesses.Count==0) return false;
                foreach(Process process in ownedPanelProcesses.Values) {
                    try { if(!process.HasExited) return false; } catch { return false; }
                }
            }
            return true;
        }
        private string PanelProcessStatus() {
            List<string> states=new List<string>();
            lock(sync) { foreach(KeyValuePair<int,Process> item in ownedPanelProcesses) {
                try { states.Add(item.Key+":"+(item.Value.HasExited ? "exited(exit="+item.Value.ExitCode+")" : "alive")); }
                catch { states.Add(item.Key+":unavailable"); }
            } }
            return String.Join(",",states.ToArray());
        }
        private void RefreshPanelProcesses(long elapsed,bool force) {
            if(!nativePanelMode || brokerLaunch || stopped || closing || (!force && elapsed-panelLastScan<250)) return;
            panelLastScan=elapsed;panelScanSucceeded=false;panelCandidateCount=0;
            List<string> notes=new List<string>();
            IntPtr snapshot=CreateToolhelp32Snapshot(2,0);
            if(snapshot==new IntPtr(-1)) {panelCandidates="process snapshot unavailable";return;}
            try {
                ProcessEntry entry=new ProcessEntry();entry.Size=(uint)Marshal.SizeOf(typeof(ProcessEntry));
                if(!Process32First(snapshot,ref entry)) {panelCandidates="process snapshot unreadable";return;}
                do {
                    if(!String.Equals(entry.Exe,Path.GetFileName(expectedPath),StringComparison.OrdinalIgnoreCase)) continue;
                    int pid=unchecked((int)entry.Pid),parentPid=unchecked((int)entry.ParentPid);
                    panelCandidateCount++;
                    string reason=null;
                    lock(sync) { if(ownedPanelProcesses.ContainsKey(pid)) reason="owned"; }
                    if(reason!=null) {if(notes.Count<8) notes.Add(pid+":"+reason);continue;}
                    if(before.Contains(pid)) reason="preexisting";
                    else if(panelSuccessorCount>=4) reason="successor limit";
                    Process parent=null;long parentStart=0;int parentSession=0;
                    lock(sync) {
                        if(ownedPanelProcesses.TryGetValue(parentPid,out parent)) {
                            parentStart=ownedStarts[parentPid];parentSession=ownedPanelSessions[parentPid];
                        }
                    }
                    if(reason==null && parent==null) reason="unrelated parent";
                    Process candidate=null;
                    if(reason==null) try {
                        candidate=Process.GetProcessById(pid);
                        IntPtr handle=candidate.Handle;
                        long started=candidate.StartTime.ToUniversalTime().Ticks;
                        if(candidate.HasExited) reason="exited before verification";
                        else if(started<launchedAt || started<parentStart || (parent.HasExited && started>parent.ExitTime.ToUniversalTime().Ticks)) reason="outside parent lifetime";
                        else if(candidate.SessionId!=parentSession) reason="different session";
                        else if(!String.Equals(Path.GetFullPath(candidate.MainModule.FileName),expectedPath,StringComparison.OrdinalIgnoreCase)) reason="different executable path";
                        else {
                            RememberPanelProcess(candidate);candidate=null;panelSuccessorCount++;
                            reason="verified child of "+parentPid;panelTransition="followed successor "+pid+" from "+parentPid;
                        }
                    } catch {reason="identity unavailable";}
                    finally {if(candidate!=null) candidate.Dispose();}
                    if(notes.Count<8) notes.Add(pid+":"+reason);
                } while(Process32Next(snapshot,ref entry));
                panelScanSucceeded=Marshal.GetLastWin32Error()==18;
                panelCandidates=String.Join(",",notes.ToArray());
                if(!panelScanSucceeded) panelCandidates+="; incomplete snapshot";
            } finally {CloseHandle(snapshot);}
        }
        private bool RetryPanelInitialization(string launchFile,string arguments,long elapsed,int timeoutMilliseconds) {
            // Retry only a vanished initialization process. A live, unknown,
            // preexisting, or unrelated Control Panel always blocks relaunch.
            // The original overall deadline stays in force.
            if(!nativePanelMode || advancedPreviewMode || brokerLaunch || panelRetryCount!=0 || !PanelProcessesExited() ||
               !panelScanSucceeded || panelCandidateCount!=0) {panelEmptySince=-1;return false;}
            if(panelEmptySince<0) {panelEmptySince=elapsed;return false;}
            if(elapsed-panelEmptySince<500 || timeoutMilliseconds-elapsed<1000) return false;
            RefreshPanelProcesses(elapsed,true);
            if(!panelScanSucceeded || panelCandidateCount!=0 || !PanelProcessesExited()) return false;
            panelRetryCount++;panelTransition="one initialization relaunch after owned process exit";
            ProcessStartInfo start=new ProcessStartInfo(launchFile,arguments??String.Empty);
            start.UseShellExecute=false;start.WindowStyle=ProcessWindowStyle.Hidden;start.WorkingDirectory=Path.GetDirectoryName(expectedPath);
            Process process=Process.Start(start);
            if(process==null) throw new InvalidOperationException("NVIDIA Control Panel could not be restarted after its initial process exited.");
            try {RememberPanelProcess(process);launchedPid=process.Id;process=null;}
            finally {if(process!=null)process.Dispose();}
            return true;
        }
        private bool IsExpectedProcess(int pid) {
            try { using(Process process=Process.GetProcessById(pid)) {
                long started=process.StartTime.ToUniversalTime().Ticks;
                lock(sync) { long expected; if(ownedStarts.TryGetValue(pid,out expected) && started!=expected) return false; }
                return !process.HasExited && started>=launchedAt && String.Equals(Path.GetFullPath(process.MainModule.FileName),expectedPath,StringComparison.OrdinalIgnoreCase);
            }} catch { return false; }
        }
        private void PutBehind(IntPtr hwnd) {
            if (hwnd==IntPtr.Zero) return;
            int pid; GetWindowThreadProcessId(hwnd,out pid);
            if (!Owns(pid)) return;
            int style=GetWindowLong(hwnd,-20);
            if((style&0x08000000)==0) SetWindowLong(hwnd,-20,(style|0x08000000|0x00000080)&~0x00040000);
            // Keep the window rendered for UI Automation, but off-screen and
            // non-activating. Minimizing/hiding can remove its accessible UI.
            Rectangle rectangle;
            bool foreground=GetForegroundWindow()==hwnd;
            bool hasBounds=GetWindowRect(hwnd,out rectangle);
            if(hasBounds && rectangle.Right-rectangle.Left>100 && rectangle.Bottom-rectangle.Top>80) {
                lock(sync) { if(!originalBounds.ContainsKey(hwnd)) originalBounds[hwnd]=rectangle; }
            }
            if(!closing && (!hasBounds || rectangle.Left!=-32000 || rectangle.Top!=-32000 || foreground))
                SetWindowPos(hwnd,new IntPtr(1),-32000,-32000,0,0,0x0001|0x0010|0x0400);
            if(closing) {EnableWindow(hwnd,false);ShowWindow(hwnd,0);}
            if(foreground && previousForeground!=IntPtr.Zero) SetForegroundWindow(previousForeground);
        }
        private IntPtr[] Windows() {
            List<IntPtr> windows=new List<IntPtr>();
            EnumWindows(delegate(IntPtr hwnd, IntPtr unused) {
                int pid; GetWindowThreadProcessId(hwnd,out pid);
                if (Owns(pid)) windows.Add(hwnd);
                return true;
            },IntPtr.Zero);
            return windows.ToArray();
        }
        private void StartGuard() {
            previousForeground=GetForegroundWindow();
            ManualResetEvent started=new ManualResetEvent(false);
            guard=new Thread(delegate() {
                try {
                    eventCallback=delegate(IntPtr h,uint e,IntPtr hwnd,int obj,int child,uint thread,uint time) {
                        try { if (!stopped && obj==0 && child==0) PutBehind(hwnd); }
                        catch(Exception exception) { guardFailure=exception; }
                    };
                    hook=SetWinEventHook(0x8000,0x8002,IntPtr.Zero,eventCallback,0,0,0);
                    foregroundHook=SetWinEventHook(3,3,IntPtr.Zero,eventCallback,0,0,0);
                    if(hook==IntPtr.Zero || foregroundHook==IntPtr.Zero) throw new InvalidOperationException("The background window event hook could not be installed.");
                    started.Set();
                    while(!stopped) {
                        IntPtr foreground=GetForegroundWindow(); int pid;
                        GetWindowThreadProcessId(foreground,out pid);
                        // Process.Start can return after a new WPF window has
                        // activated. Until its PID is known, do not mistake
                        // that window for the user's prior foreground app.
                        bool assigningLaunchPid=launchStarted && !brokerLaunch && launchedPid==0;
                        if(!assigningLaunchPid && foreground!=IntPtr.Zero && pid>0 && !Owns(pid)) previousForeground=foreground;
                        Message message;
                        while(PeekMessage(out message,IntPtr.Zero,0,0,1)) { TranslateMessage(ref message); DispatchMessage(ref message); }
                        foreach(IntPtr window in Windows()) PutBehind(window);
                        Thread.Sleep(15);
                    }
                } catch(Exception exception) { guardFailure=exception; }
                finally { started.Set(); if(hook!=IntPtr.Zero) UnhookWinEvent(hook); if(foregroundHook!=IntPtr.Zero) UnhookWinEvent(foregroundHook); }
            });
            guard.IsBackground=true;
            guard.SetApartmentState(ApartmentState.STA);
            guard.Start();
            if(!started.WaitOne(3000)) throw new InvalidOperationException("The background window guard did not start.");
            if(guardFailure!=null) throw new InvalidOperationException("The background window guard failed.",guardFailure);
        }
        private static string Normalize(string value) { return (value??String.Empty).Replace("&",String.Empty).Trim(); }
        private static string WindowClass(IntPtr hwnd) {
            StringBuilder value=new StringBuilder(256);GetClassName(hwnd,value,value.Capacity);return value.ToString();
        }
        private static string WindowTitle(IntPtr hwnd) {
            StringBuilder value=new StringBuilder(256);GetWindowText(hwnd,value,value.Capacity);return Normalize(value.ToString());
        }
        private static string ControlText(IntPtr hwnd) {
            StringBuilder value=new StringBuilder(256);IntPtr reply;
            if(SendMessageTextTimeout(hwnd,0x000D,new IntPtr(value.Capacity),value,2,100,out reply)==IntPtr.Zero) return String.Empty;
            return Normalize(value.ToString());
        }
        private static bool IsNativeButtonClass(string name) {
            return String.Equals(name,"Button",StringComparison.OrdinalIgnoreCase) || name.IndexOf(".BUTTON.",StringComparison.OrdinalIgnoreCase)>=0;
        }
        private IntPtr[] ChildWindows(IntPtr parent) {
            List<IntPtr> children=new List<IntPtr>();
            EnumChildWindows(parent,delegate(IntPtr hwnd,IntPtr unused) {
                int pid;GetWindowThreadProcessId(hwnd,out pid);
                if(Owns(pid)) children.Add(hwnd);
                return children.Count<256;
            },IntPtr.Zero);
            return children.ToArray();
        }
        private IntPtr FindNativeConsentButton(IntPtr parent) {return FindNativeConsentButton(parent,true);}
        private IntPtr FindNativeConsentButton(IntPtr parent,bool requireVisible) {
            if(requireVisible && !IsWindowVisible(parent)) return IntPtr.Zero;
            foreach(IntPtr child in ChildWindows(parent)) {
                if((requireVisible && !IsWindowVisible(child)) || !IsNativeButtonClass(WindowClass(child))) continue;
                string text=ControlText(child);
                if(String.Equals(text,"Agree and Continue",StringComparison.OrdinalIgnoreCase) ||
                   String.Equals(text,"I Agree",StringComparison.OrdinalIgnoreCase) ||
                   String.Equals(text,"Accept",StringComparison.OrdinalIgnoreCase)) return child;
            }
            return IntPtr.Zero;
        }
        private void InvokeNativeButton(IntPtr hwnd) {
            int pid;GetWindowThreadProcessId(hwnd,out pid);
            if(stopped || !Owns(pid) || !IsNativeButtonClass(WindowClass(hwnd))) throw new InvalidOperationException("The application button is not owned by this background operation.");
            if(!IsWindowEnabled(hwnd)) throw new InvalidOperationException("The expected application button is disabled.");
            IntPtr reply;
            if(SendMessageTimeout(hwnd,0x00F5,IntPtr.Zero,IntPtr.Zero,2,1500,out reply)==IntPtr.Zero)
                throw new InvalidOperationException("The background application button did not respond.");
        }
        private bool NotifyNativeConsent(IntPtr button) {
            int pid;GetWindowThreadProcessId(button,out pid);
            IntPtr parent=GetParent(button);int parentPid;GetWindowThreadProcessId(parent,out parentPid);
            int id=GetDlgCtrlID(button);
            if(stopped || !Owns(pid) || !Owns(parentPid) || parent==IntPtr.Zero ||
               !IsWindowVisible(parent) || !IsWindowVisible(button) || !IsWindowEnabled(parent) || !IsWindowEnabled(button) ||
               !IsNativeButtonClass(WindowClass(button)) || id<0 || id>65535) return false;
            IntPtr reply;
            // BM_CLICK can be ignored by an inactive native dialog. Send its
            // existing enabled consent button's own BN_CLICKED notification,
            // without activating the dialog or clicking any other control.
            return SendMessageTimeout(parent,0x0111,new IntPtr(id),button,2,1500,out reply)!=IntPtr.Zero;
        }
        private bool HasNativePanelNavigation(IntPtr hwnd) {return HasNativePanelNavigation(hwnd,true);}
        private bool HasNativePanelNavigation(IntPtr hwnd,bool requireVisible) {
            if((!advancedPreviewMode && !String.Equals(WindowTitle(hwnd),"NVIDIA Control Panel",StringComparison.OrdinalIgnoreCase)) || (requireVisible && !IsWindowVisible(hwnd)) || !IsWindowEnabled(hwnd)) return false;
            bool taskLabel=false, populatedTree=false;
            Stopwatch budget=Stopwatch.StartNew();
            foreach(IntPtr child in ChildWindows(hwnd)) {
                if(budget.ElapsedMilliseconds>=800) break;
                string name=WindowClass(child);
                if(name.IndexOf("SysTreeView32",StringComparison.OrdinalIgnoreCase)>=0 && (!requireVisible || IsWindowVisible(child)) && IsWindowEnabled(child)) {
                    IntPtr count;
                    if(SendMessageTimeout(child,0x1105,IntPtr.Zero,IntPtr.Zero,2,250,out count)!=IntPtr.Zero && count.ToInt64()>0) populatedTree=true;
                } else if(!requireVisible || IsWindowVisible(child)) {
                    string text=ControlText(child).TrimEnd(' ','.',':','\u2026');
                    if(String.Equals(text,"Select a Task",StringComparison.OrdinalIgnoreCase)) taskLabel=true;
                }
            }
            IntPtr reply;
            return (taskLabel || advancedPreviewMode) && populatedTree && SendMessageTimeout(hwnd,0,IntPtr.Zero,IntPtr.Zero,2,250,out reply)!=IntPtr.Zero;
        }
        private static void ReadResourceLabels(string path,int id,HashSet<string> labels) {
            if(!File.Exists(path)) return;
            // Data/image resources only: never execute code from a resource DLL.
            IntPtr module=LoadLibraryEx(path,IntPtr.Zero,0x22);
            if(module==IntPtr.Zero) return;
            try {
                IntPtr type=new IntPtr(6),block=new IntPtr((id/16)+1);
                ResourceLanguageCallback callback=delegate(IntPtr m,IntPtr t,IntPtr n,ushort language,IntPtr unused) {
                    IntPtr resource=FindResourceEx(m,t,n,language);
                    uint size=SizeofResource(m,resource);
                    IntPtr data=LockResource(LoadResource(m,resource));
                    if(data==IntPtr.Zero || size>65536) return true;
                    int offset=0;
                    for(int index=0;index<16 && offset+2<=size;index++) {
                        int length=(ushort)Marshal.ReadInt16(data,offset);offset+=2;
                        if(offset+length*2>size) break;
                        if(index==(id%16) && length>0) labels.Add(Normalize(Marshal.PtrToStringUni(IntPtr.Add(data,offset),length)));
                        offset+=length*2;
                    }
                    return true;
                };
                EnumResourceLanguages(module,type,block,callback,IntPtr.Zero);
                GC.KeepAlive(callback);
            } finally {FreeLibrary(module);}
        }
        private void LoadPreviewLabels(int pid) {
            if(previewLabelsLoaded) return;
            long now=DateTime.UtcNow.Ticks;
            if(now-previewLabelsAttempt<TimeSpan.TicksPerSecond)return;
            previewLabelsAttempt=now;
            HashSet<string> roots=new HashSet<string>(StringComparer.OrdinalIgnoreCase) {Path.GetDirectoryName(expectedPath)};
            using(Process process=Process.GetProcessById(pid)) {
                foreach(ProcessModule module in process.Modules) {
                    string name=Path.GetFileName(module.FileName);
                    if(name.StartsWith("nv",StringComparison.OrdinalIgnoreCase)) roots.Add(Path.GetDirectoryName(module.FileName));
                }
            }
            foreach(string root in roots) {
                ReadResourceLabels(Path.Combine(root,"nvgamesr.dll"),306,previewTitles);
                ReadResourceLabels(Path.Combine(root,"nvgames.dll"),306,previewTitles);
                ReadResourceLabels(Path.Combine(root,"nvcpluir.dll"),133,applyTitles);
                ReadResourceLabels(Path.Combine(root,"nvcpluir.dll"),134,applyTitles);
            }
            previewLabelsLoaded=previewTitles.Count>1;
        }
        private IntPtr TreeNext(IntPtr tree,int relation,IntPtr item) {
            IntPtr reply;
            if(SendMessageTimeout(tree,0x110A,new IntPtr(relation),item,2,250,out reply)==IntPtr.Zero)
                throw new TimeoutException("NVIDIA Control Panel's task navigation did not respond.");
            return reply;
        }
        private IntPtr FindPreviewTreeItem(IntPtr tree) {
            int pid;GetWindowThreadProcessId(tree,out pid);
            if(stopped || !Owns(pid)) throw new InvalidOperationException("The preview task tree is not owned by this operation.");
            // TVM_GETITEMW needs a buffer in the tree's process. Allocate data
            // only; its architecture determines the native TVITEM offsets.
            IntPtr process=OpenProcess(0x0438,false,pid),memory=IntPtr.Zero;
            if(process==IntPtr.Zero) throw new InvalidOperationException("The NVIDIA task labels could not be read.");
            try {
                bool wow64;if(!IsWow64Process(process,out wow64)) throw new InvalidOperationException("The NVIDIA Control Panel architecture could not be verified.");
                bool x64=Environment.Is64BitOperatingSystem && !wow64;
                if(x64 && IntPtr.Size!=8) throw new InvalidOperationException("The 64-bit NVIDIA Control Panel requires the 64-bit Suite helper.");
                int structureSize=x64?56:40,textOffset=64,capacity=512;
                memory=VirtualAllocEx(process,IntPtr.Zero,new UIntPtr(1152),0x3000,4);
                if(memory==IntPtr.Zero) throw new InvalidOperationException("The NVIDIA task-label buffer could not be allocated.");
                Stack<IntPtr> pending=new Stack<IntPtr>();HashSet<IntPtr> visited=new HashSet<IntPtr>();
                IntPtr first=TreeNext(tree,0,IntPtr.Zero);if(first!=IntPtr.Zero)pending.Push(first);
                IntPtr found=IntPtr.Zero;
                while(pending.Count>0 && visited.Count<128 && !stopped) {
                    IntPtr item=pending.Pop();if(!visited.Add(item))continue;
                    byte[] request=new byte[structureSize];Buffer.BlockCopy(BitConverter.GetBytes(1),0,request,0,4);
                    Buffer.BlockCopy(x64?BitConverter.GetBytes(item.ToInt64()):BitConverter.GetBytes(item.ToInt32()),0,request,x64?8:4,x64?8:4);
                    IntPtr text=IntPtr.Add(memory,textOffset);
                    Buffer.BlockCopy(x64?BitConverter.GetBytes(text.ToInt64()):BitConverter.GetBytes(text.ToInt32()),0,request,x64?24:16,x64?8:4);
                    Buffer.BlockCopy(BitConverter.GetBytes(capacity),0,request,x64?32:20,4);
                    IntPtr count,reply;
                    if(!WriteProcessMemory(process,memory,request,request.Length,out count) || count.ToInt64()!=request.Length ||
                       SendMessageTimeout(tree,0x113E,IntPtr.Zero,memory,2,250,out reply)==IntPtr.Zero || reply==IntPtr.Zero)
                        throw new InvalidOperationException("A NVIDIA task label could not be read.");
                    byte[] characters=new byte[capacity*2];
                    if(!ReadProcessMemory(process,text,characters,characters.Length,out count) || count.ToInt64()!=characters.Length)
                        throw new InvalidOperationException("The NVIDIA task label was incomplete.");
                    string title=Encoding.Unicode.GetString(characters).Split('\0')[0];
                    if(previewTitles.Contains(Normalize(title))) {
                        if(found!=IntPtr.Zero) throw new InvalidOperationException("More than one NVIDIA preview task matched.");
                        found=item;
                    }
                    IntPtr next=TreeNext(tree,1,item),child=TreeNext(tree,4,item);
                    if(next!=IntPtr.Zero)pending.Push(next);if(child!=IntPtr.Zero)pending.Push(child);
                }
                if(stopped || pending.Count>0) throw new InvalidOperationException("The NVIDIA preview task inventory did not finish within its bounds.");
                return found;
            } finally {if(memory!=IntPtr.Zero)VirtualFreeEx(process,memory,UIntPtr.Zero,0x8000);CloseHandle(process);}
        }
        private bool IsChecked(IntPtr button) {
            IntPtr value;if(SendMessageTimeout(button,0x00F0,IntPtr.Zero,IntPtr.Zero,2,250,out value)==IntPtr.Zero)
                throw new TimeoutException("The NVIDIA preview option did not respond.");
            return value.ToInt64()==1;
        }
        private void RejectPreviewDialogs(IntPtr main) {
            foreach(IntPtr window in Windows()) {
                if(window==main || !IsWindowVisible(window))continue;
                Rectangle bounds;
                if(GetWindowRect(window,out bounds) && bounds.Right-bounds.Left>80 && bounds.Bottom-bounds.Top>40)
                    throw new InvalidOperationException("NVIDIA Control Panel opened an additional dialog while applying advanced 3D settings: "+WindowTitle(window));
            }
        }
        private bool AdvancePreview(IntPtr main,long elapsed) {
            if(stopped)throw new InvalidOperationException("The NVIDIA preview operation has stopped.");
            int pid;GetWindowThreadProcessId(main,out pid);LoadPreviewLabels(pid);
            IntPtr[] children=ChildWindows(main);
            IntPtr advanced=IntPtr.Zero,decide=IntPtr.Zero,preference=IntPtr.Zero,apply=IntPtr.Zero;
            foreach(IntPtr child in children) {
                if(!IsWindowVisible(child) || !IsNativeButtonClass(WindowClass(child))) continue;
                int id=GetDlgCtrlID(child),style=GetWindowLong(child,-16)&15;
                // NVIDIA's preview resource 302 uses these three auto-radio
                // IDs in all localized resources. Never click by position.
                if(style==9) {
                    if(id==320) {if(decide!=IntPtr.Zero)throw new InvalidOperationException("The NVIDIA preview radio group is ambiguous.");decide=child;}
                    else if(id==321) {if(advanced!=IntPtr.Zero)throw new InvalidOperationException("The NVIDIA preview radio group is ambiguous.");advanced=child;}
                    else if(id==322) {if(preference!=IntPtr.Zero)throw new InvalidOperationException("The NVIDIA preview radio group is ambiguous.");preference=child;}
                } else if(applyTitles.Contains(ControlText(child))) {
                    if(apply!=IntPtr.Zero) throw new InvalidOperationException("More than one visible NVIDIA Apply button matched.");
                    apply=child;
                }
            }
            if(advanced==IntPtr.Zero || decide==IntPtr.Zero || preference==IntPtr.Zero ||
               GetParent(advanced)!=GetParent(decide) || GetParent(advanced)!=GetParent(preference)) {
                if(previewTreeItem!=IntPtr.Zero) {automationNote="waiting for the preview radio group";return false;}
                foreach(IntPtr child in children) {
                    if(WindowClass(child).IndexOf("SysTreeView32",StringComparison.OrdinalIgnoreCase)<0 || !IsWindowEnabled(child))continue;
                    IntPtr item=FindPreviewTreeItem(child);if(item==IntPtr.Zero)continue;
                    IntPtr reply;
                    if(SendMessageTimeout(child,0x110B,new IntPtr(9),item,2,1500,out reply)==IntPtr.Zero || reply==IntPtr.Zero)
                        throw new InvalidOperationException("NVIDIA Control Panel could not open its preview task.");
                    // NVIDIA's task tree separates selection from activation.
                    // TVM_SELECTITEM can highlight a task without opening its
                    // page (including an already-selected task after startup).
                    // Enter activates that exact owned, selected tree item.
                    if(TreeNext(child,9,IntPtr.Zero)!=item)throw new InvalidOperationException("NVIDIA Control Panel did not select the preview task.");
                    if(SendMessageTimeout(child,0x0100,new IntPtr(13),new IntPtr(1),2,1500,out reply)==IntPtr.Zero ||
                       SendMessageTimeout(child,0x0101,new IntPtr(13),new IntPtr(unchecked((int)0xC0000001)),2,1500,out reply)==IntPtr.Zero)
                        throw new InvalidOperationException("NVIDIA Control Panel did not activate the preview task.");
                    previewTreeItem=item;automationNote="activated preview task; waiting for radio group";
                    return false;
                }
                automationNote="waiting for the preview task label";return false;
            }
            if(!IsWindowEnabled(advanced)) throw new InvalidOperationException("NVIDIA Control Panel disabled the advanced 3D option.");
            bool selected=IsChecked(advanced) && !IsChecked(decide) && !IsChecked(preference);
            if(verifyPreviewOnly) {
                if(!selected) throw new InvalidOperationException("The advanced 3D selection was not saved by NVIDIA Control Panel.");
                automationNote="advanced 3D verified in a fresh Control Panel window";return true;
            }
            if(!previewRadioInvoked && !previewApplyInvoked && selected && (apply==IntPtr.Zero || !IsWindowEnabled(apply))) {
                automationNote="advanced 3D already selected";return true;
            }
            if(!previewRadioInvoked && !selected) {
                InvokeNativeButton(advanced);previewRadioInvoked=true;previewSelectedAt=elapsed;
                if(!IsChecked(advanced)) {
                    if(stopped)throw new InvalidOperationException("The NVIDIA preview operation has stopped.");
                    // Inactive native dialogs may ignore BM_CLICK. Set the
                    // radio state and notify only its validated parent/ID.
                    IntPtr reply;
                    SendMessageTimeout(decide,0x00F1,IntPtr.Zero,IntPtr.Zero,2,250,out reply);
                    SendMessageTimeout(preference,0x00F1,IntPtr.Zero,IntPtr.Zero,2,250,out reply);
                    SendMessageTimeout(advanced,0x00F1,new IntPtr(1),IntPtr.Zero,2,250,out reply);
                    if(!NotifyNativeConsent(advanced))throw new InvalidOperationException("The advanced 3D option could not be selected in the background.");
                }
                automationNote="advanced 3D selected; waiting for Apply";return false;
            }
            if(!selected) throw new InvalidOperationException("NVIDIA Control Panel did not retain the advanced 3D selection.");
            if(!previewApplyInvoked) {
                if(apply==IntPtr.Zero || !IsWindowEnabled(apply)) {
                    if(elapsed-previewSelectedAt>2500) throw new InvalidOperationException("NVIDIA Control Panel did not enable Apply for the advanced 3D change.");
                    return false;
                }
                InvokeNativeButton(apply);previewApplyInvoked=true;previewAppliedAt=elapsed;
                automationNote="advanced 3D Apply invoked";return false;
            }
            if(elapsed-previewAppliedAt<750)return false;
            if(apply!=IntPtr.Zero && IsWindowEnabled(apply)) {
                if(!previewApplyNotified && elapsed-previewAppliedAt>=1500) {
                    previewApplyNotified=true;
                    if(NotifyNativeConsent(apply))automationNote="advanced 3D Apply notified; waiting for save";
                }
                if(elapsed-previewAppliedAt>4000)throw new InvalidOperationException("NVIDIA Control Panel did not finish saving the advanced 3D choice.");
                return false;
            }
            automationNote="advanced 3D applied and selected";return true;
        }
        private void RenderInitialPanelWindows(IntPtr[] windows,HashSet<IntPtr> observedVisible,HashSet<IntPtr> revealed,bool accepted) {
            foreach(IntPtr hwnd in windows) {
                if(IsWindowVisible(hwnd) && (advancedPreviewMode || String.Equals(WindowTitle(hwnd),"NVIDIA Control Panel",StringComparison.OrdinalIgnoreCase))) observedVisible.Add(hwnd);
            }
            foreach(IntPtr hwnd in windows) {
                if(IsWindowVisible(hwnd) || observedVisible.Contains(hwnd) || revealed.Contains(hwnd) ||
                   (!advancedPreviewMode && !String.Equals(WindowTitle(hwnd),"NVIDIA Control Panel",StringComparison.OrdinalIgnoreCase))) continue;
                bool hasConsent=FindNativeConsentButton(hwnd,false)!=IntPtr.Zero;
                // A desktop application may honor the launch's SW_HIDE. Render
                // only a recognized initial consent/main window, once and off
                // screen. A retained hidden consent window is never reopened.
                bool initialConsent=hasConsent && !accepted && observedVisible.Count==0 && revealed.Count==0;
                bool newMain=!hasConsent && HasNativePanelNavigation(hwnd,false);
                if(!initialConsent && !newMain) continue;
                PutBehind(hwnd);revealed.Add(hwnd);ShowWindow(hwnd,4);PutBehind(hwnd);
                if(IsWindowVisible(hwnd)) observedVisible.Add(hwnd);
            }
        }
        private void CaptureDiagnostics(IntPtr[] windows,bool accepted,bool invoked) {
            StringBuilder detail=new StringBuilder();int ownedCount;lock(sync){ownedCount=owned.Count;}
            detail.Append("launch=").Append(brokerLaunch?"broker":"direct").Append("; executable=").Append(expectedPath)
                .Append("; launchedPid=").Append(launchedPid).Append("; ownedProcesses=").Append(ownedCount)
                .Append("; ownedWindows=").Append(windows.Length).Append("; accepted=").Append(accepted)
                .Append("; applyInvoked=").Append(invoked).Append("; UI=").Append(nativePanelMode?"native CP path: "+automationNote:(useAutomation?automationNote:"disabled for fixture"));
            if(nativePanelMode) detail.Append("; ownedStatus=").Append(PanelProcessStatus())
                .Append("; successors=").Append(panelSuccessorCount).Append("; initializationRetries=").Append(panelRetryCount)
                .Append("; consentClicks=").Append(panelConsentClicks).Append("; transition=").Append(panelTransition)
                .Append("; candidates=").Append(panelCandidates);
            Stopwatch budget=Stopwatch.StartNew();
            for(int index=0;index<windows.Length && index<8 && budget.ElapsedMilliseconds<700;index++) {
                IntPtr hwnd=windows[index];int pid;GetWindowThreadProcessId(hwnd,out pid);
                detail.Append("; window[").Append(pid).Append('/').Append(hwnd.ToInt64()).Append("]=").Append(WindowClass(hwnd)).Append('|').Append(WindowTitle(hwnd));
                int sampled=0;
                foreach(IntPtr child in ChildWindows(hwnd)) {
                    if(sampled>=32 || budget.ElapsedMilliseconds>=700) break;
                    string name=WindowClass(child);
                    if(name.IndexOf("SysTreeView32",StringComparison.OrdinalIgnoreCase)>=0) {
                        IntPtr count;bool responds=SendMessageTimeout(child,0x1105,IntPtr.Zero,IntPtr.Zero,2,100,out count)!=IntPtr.Zero;
                        detail.Append("; tree=").Append(name).Append("|count=").Append(responds?count.ToInt64().ToString():"unresponsive").Append(IsWindowEnabled(child)?"|enabled":"|disabled");sampled++;
                    } else {
                        detail.Append("; control=").Append(name).Append('|').Append(ControlText(child)).Append(IsWindowEnabled(child)?"|enabled":"|disabled").Append(IsWindowVisible(child)?"|visible":"|hidden");sampled++;
                    }
                }
                if(advancedPreviewMode) {
                    foreach(IntPtr child in ChildWindows(hwnd)) {
                        int id=GetDlgCtrlID(child);
                        if(id>=320 && id<=322)
                            detail.Append("; previewRadio[").Append(id).Append("]=").Append(WindowClass(child)).Append('|').Append(ControlText(child))
                                .Append("|style=").Append((GetWindowLong(child,-16)&15).ToString()).Append("|parent=").Append(GetParent(child).ToInt64())
                                .Append(IsWindowVisible(child)?"|visible":"|hidden").Append(IsWindowEnabled(child)?"|enabled":"|disabled");
                    }
                }
            }
            if(!nativePanelMode) detail.Append("; buttons=").Append(npiButtonDiagnostics);
            diagnostics=detail.ToString(0,Math.Min(detail.Length,6000));
        }
        private static bool Named(AutomationElement element, string value) {
            return String.Equals(Normalize(element.Current.Name),value,StringComparison.OrdinalIgnoreCase);
        }
        private AutomationElement FindNpiApplyButton(AutomationElement root) {
            AutomationElementCollection buttons;
            CacheRequest cache=new CacheRequest();cache.TreeScope=TreeScope.Element;
            cache.Add(AutomationElement.NameProperty);cache.Add(AutomationElement.HelpTextProperty);
            cache.Add(AutomationElement.AutomationIdProperty);cache.Add(AutomationElement.ClassNameProperty);
            cache.Add(AutomationElement.IsEnabledProperty);cache.Add(InvokePattern.Pattern);
            using(cache.Activate()) buttons=root.FindAll(TreeScope.Descendants,new PropertyCondition(AutomationElement.ControlTypeProperty,ControlType.Button));
            List<AutomationElement> named=new List<AutomationElement>();
            List<AutomationElement> described=new List<AutomationElement>();
            StringBuilder snapshot=new StringBuilder();int sampled=0;
            foreach(AutomationElement button in buttons) {
                AutomationElement.AutomationElementInformation info=button.Cached;
                string name=Normalize(info.Name),help=Normalize(info.HelpText);
                if(sampled<32 && snapshot.Length<3500) {
                    snapshot.Append('[').Append("Name=").Append(name).Append(";HelpText=").Append(help)
                        .Append(";AutomationId=").Append(info.AutomationId).Append(";Class=").Append(info.ClassName)
                        .Append(";Enabled=").Append(info.IsEnabled).Append(']');sampled++;
                }
                object invoke;
                if(!button.TryGetCachedPattern(InvokePattern.Pattern,out invoke)) continue;
                bool namedApply=String.Equals(name,"Apply changes",StringComparison.OrdinalIgnoreCase) || String.Equals(name,"Apply",StringComparison.OrdinalIgnoreCase);
                // NPI 3.x uses a custom Text property in its control template,
                // leaving Button.Content and its UIA Name/children empty. WPF
                // exposes the actual button's tooltip as its UIA HelpText.
                bool describedApply=String.Equals(help,"Apply all changes and save",StringComparison.OrdinalIgnoreCase);
                if(!namedApply && !describedApply) {
                    AutomationElementCollection children=button.FindAll(TreeScope.Descendants,new PropertyCondition(AutomationElement.ControlTypeProperty,ControlType.Text));
                    foreach(AutomationElement child in children) if(Named(child,"Apply changes") || Named(child,"Apply")) {namedApply=true;break;}
                }
                if(namedApply) named.Add(button);
                if(describedApply) described.Add(button);
            }
            npiButtonDiagnostics="count="+buttons.Count+" "+snapshot.ToString();
            HashSet<AutomationElement> matches=new HashSet<AutomationElement>(named);
            foreach(AutomationElement button in described) matches.Add(button);
            if(matches.Count>1) throw new InvalidOperationException("Profile Inspector exposed more than one matching Apply button.");
            if(named.Count==1) return named[0];
            if(described.Count==1) return described[0];
            return null;
        }
        private void InvokeButton(AutomationElement button) {
            if(stopped || !Owns(button.Current.ProcessId)) throw new InvalidOperationException("The application button is not owned by this background operation.");
            if(!button.Current.IsEnabled) throw new InvalidOperationException("The expected application button is disabled.");
            IntPtr hwnd=new IntPtr(button.Current.NativeWindowHandle);
            if(hwnd!=IntPtr.Zero) {
                int pid;GetWindowThreadProcessId(hwnd,out pid);
                StringBuilder name=new StringBuilder(256);GetClassName(hwnd,name,name.Capacity);
                string windowClass=name.ToString();
                if(Owns(pid) && (String.Equals(windowClass,"Button",StringComparison.OrdinalIgnoreCase) || windowClass.IndexOf(".BUTTON.",StringComparison.OrdinalIgnoreCase)>=0)) {
                    // Native button click avoids the focus change performed by
                    // WinForms' accessibility Invoke implementation.
                    IntPtr reply;
                    if(SendMessageTimeout(hwnd,0x00F5,IntPtr.Zero,IntPtr.Zero,2,1500,out reply)==IntPtr.Zero)
                        throw new InvalidOperationException("The background application button did not respond.");
                    return;
                }
            }
            object pattern;
            if(!button.TryGetCurrentPattern(InvokePattern.Pattern,out pattern)) throw new InvalidOperationException("The expected application button cannot be invoked in the background.");
            ((InvokePattern)pattern).Invoke();
        }
        private static void RejectErrorWindow(AutomationElement root, bool npi) {
            string name=Normalize(root.Current.Name);
            if(name.IndexOf("error",StringComparison.OrdinalIgnoreCase)>=0 || name.IndexOf("exception",StringComparison.OrdinalIgnoreCase)>=0 || name.IndexOf("not available",StringComparison.OrdinalIgnoreCase)>=0)
                throw new InvalidOperationException("The application reported: "+name);
            object pattern;
            if(npi && root.TryGetCurrentPattern(WindowPattern.Pattern,out pattern) && ((WindowPattern)pattern).Current.IsModal)
                throw new InvalidOperationException("Profile Inspector opened a dialog before Apply completed: "+name);
        }
        private void RunCore(string launchFile,string arguments,bool shell,bool npi,int timeoutMilliseconds) {
            nativePanelMode=!npi;
            ProcessStartInfo start=new ProcessStartInfo(launchFile,arguments??String.Empty);
            start.UseShellExecute=shell;
            start.WindowStyle=ProcessWindowStyle.Hidden;
            start.WorkingDirectory=Path.GetDirectoryName(expectedPath);
            brokerLaunch=shell;
            launchedAt=DateTime.UtcNow.AddSeconds(-1).Ticks;
            launchStarted=true;
            Process launched=Process.Start(start);
            try {
                if(launched==null && !shell) throw new InvalidOperationException("The background application process did not start.");
                if(!shell) {
                    if(nativePanelMode) {RememberPanelProcess(launched);launchedPid=launched.Id;launched=null;}
                    else {launchedPid=launched.Id;lock(sync){owned.Add(launchedPid);ownedStarts[launchedPid]=launched.StartTime.ToUniversalTime().Ticks;}}
                }
            } finally {if(launched!=null)launched.Dispose();}
            Stopwatch watch=Stopwatch.StartNew();
            bool accepted=false, invoked=false;
            long invokedAt=0,diagnosedAt=-1000;
            IntPtr nativeConsent=IntPtr.Zero;
            long nativeConsentAt=0;
            bool nativeConsentNotified=false;
            HashSet<IntPtr> observedPanelWindows=new HashSet<IntPtr>();
            HashSet<IntPtr> revealedPanelWindows=new HashSet<IntPtr>();
            while(!stopped && watch.ElapsedMilliseconds<timeoutMilliseconds) {
                if(guardFailure!=null) throw new InvalidOperationException("The background window guard failed.",guardFailure);
                if(!npi) {
                    RefreshPanelProcesses(watch.ElapsedMilliseconds,false);
                    if(RetryPanelInitialization(launchFile,arguments,watch.ElapsedMilliseconds,timeoutMilliseconds)) {
                        accepted=false;nativeConsent=IntPtr.Zero;nativeConsentAt=0;nativeConsentNotified=false;
                        observedPanelWindows.Clear();revealedPanelWindows.Clear();
                        automationNote="initial process exited; waiting for relaunched task navigation";
                    }
                }
                IntPtr[] windows=Windows();
                if(!npi) RenderInitialPanelWindows(windows,observedPanelWindows,revealedPanelWindows,accepted);
                if(watch.ElapsedMilliseconds-diagnosedAt>=1000) {CaptureDiagnostics(windows,accepted,invoked);diagnosedAt=watch.ElapsedMilliseconds;}
                if(!npi) {
                    // The real NVIDIA consent dialog and task tree can expose
                    // no UI Automation children. Inspect its native controls
                    // first, before any potentially unresponsive UIA provider.
                    bool consentPending=false;
                    foreach(IntPtr hwnd in windows) {
                        PutBehind(hwnd);
                        IntPtr agree=FindNativeConsentButton(hwnd);
                        if(agree==IntPtr.Zero) continue;
                        consentPending=true;
                        if(!accepted && IsWindowEnabled(agree)) {
                            InvokeNativeButton(agree);accepted=true;panelConsentClicks++;nativeConsent=agree;nativeConsentAt=watch.ElapsedMilliseconds;automationNote="native consent clicked; waiting for task navigation";
                        } else if(agree==nativeConsent && !nativeConsentNotified && watch.ElapsedMilliseconds-nativeConsentAt>=1500 && IsWindowEnabled(agree)) {
                            nativeConsentNotified=true;
                            if(NotifyNativeConsent(agree)) automationNote="native consent notified; waiting for task navigation";
                        }
                    }
                    if(consentPending) {Thread.Sleep(100);continue;}
                    foreach(IntPtr hwnd in windows) {
                        if(!HasNativePanelNavigation(hwnd)) continue;
                        int pid;GetWindowThreadProcessId(hwnd,out pid);
                        if(advancedPreviewMode) {
                            RejectPreviewDialogs(hwnd);
                            bool complete=AdvancePreview(hwnd,watch.ElapsedMilliseconds);
                            invoked=previewApplyInvoked;
                            if(!complete)continue;
                            RejectPreviewDialogs(hwnd);
                            CaptureDiagnostics(windows,accepted,invoked);
                            result=new BackgroundUiResult {Ready=true,Accepted=accepted,ApplyInvoked=invoked,Completed=true,Advanced3DModeVerified=true,ProcessId=pid,Diagnostics=diagnostics};
                            return;
                        }
                        automationNote="native populated task navigation ready";
                        CaptureDiagnostics(windows,accepted,invoked);
                        result=new BackgroundUiResult { Ready=true, Accepted=accepted, Completed=true, ProcessId=pid, Diagnostics=diagnostics };
                        return;
                    }
                }
                // Control Panel's native polling must not wait on an absent or
                // hung UIA provider. Profile Inspector is WPF and uses UIA.
                if(!npi || !useAutomation) {Thread.Sleep(100);continue;}
                foreach(IntPtr hwnd in windows) {
                    if(stopped) return;
                    PutBehind(hwnd);
                    // Query the actual owned main window, not WPF's invisible
                    // resource, input-method, popup, or notification HWNDs.
                    if(!IsWindowVisible(hwnd) || !IsWindowEnabled(hwnd) || !String.Equals(WindowTitle(hwnd),"NVIDIA PROFILE INSPECTOR",StringComparison.OrdinalIgnoreCase)) continue;
                    AutomationElement root;
                    try { root=AutomationElement.FromHandle(hwnd); }
                    catch(ElementNotAvailableException) {automationNote="window unavailable";continue;}
                    catch(COMException exception) {automationNote="provider error "+exception.ErrorCode;if(npi)throw;continue;}
                    if(root==null) {automationNote="no root";continue;}
                    automationNote="root available; waiting for expected controls";
                    RejectErrorWindow(root,npi);
                    if(npi) {
                        AutomationElement apply=FindNpiApplyButton(root);
                        if(apply==null) continue;
                        if(!invoked) {
                            if(!apply.Current.IsEnabled) continue;
                            invoked=true; invokedAt=watch.ElapsedMilliseconds;
                            InvokeButton(apply);
                        }
                        if(watch.ElapsedMilliseconds-invokedAt<750) continue;
                        IntPtr reply;
                        if(SendMessageTimeout(hwnd,0,IntPtr.Zero,IntPtr.Zero,2,500,out reply)==IntPtr.Zero) continue;
                        if(!root.Current.IsEnabled) continue;
                        foreach(IntPtr candidate in Windows()) {
                            AutomationElement other=AutomationElement.FromHandle(candidate);
                            if(other!=null) RejectErrorWindow(other,true);
                        }
                        // Invoke returned, the UI thread responds, and no owned
                        // modal/error is open. The caller separately verifies NVAPI.
                        int pid; GetWindowThreadProcessId(hwnd,out pid);
                        automationNote="Apply invoked and UI responsive";CaptureDiagnostics(windows,accepted,invoked);
                        result=new BackgroundUiResult { Ready=true, ApplyInvoked=true, Completed=true, ProcessId=pid, Diagnostics=diagnostics };
                        return;
                    }
                }
                Thread.Sleep(100);
            }
            if(!stopped) {
                CaptureDiagnostics(Windows(),accepted,invoked);
                TimeoutException timeout=new TimeoutException(npi ? "Profile Inspector did not finish its background Apply step." : (advancedPreviewMode ? "NVIDIA Control Panel did not finish its advanced 3D preview step." : "The driver is installed, but NVIDIA Control Panel initialization did not finish."));
                timeout.Data["TaC9GpuBackgroundUiDiagnostics"]=diagnostics;throw timeout;
            }
        }
        public BackgroundUiResult Run(string launchFile,string arguments,bool shell,bool npi,int timeoutMilliseconds) {
            StartGuard();
            Thread worker=new Thread(delegate() { try { RunCore(launchFile,arguments,shell,npi,timeoutMilliseconds); } catch(Exception exception) { failure=exception; } });
            worker.IsBackground=true; worker.SetApartmentState(ApartmentState.STA); worker.Start();
            if(!worker.Join(timeoutMilliseconds+3000)) { stopped=true;TimeoutException timeout=new TimeoutException("The application's background UI did not respond before the deadline.");timeout.Data["TaC9GpuBackgroundUiDiagnostics"]=diagnostics;throw timeout; }
            if(failure!=null) {InvalidOperationException wrapped=new InvalidOperationException(failure.Message,failure);wrapped.Data["TaC9GpuBackgroundUiDiagnostics"]=diagnostics;throw wrapped;}
            if(result==null || !result.Completed) throw new InvalidOperationException("The background application step did not finish.");
            return result;
        }
        public BackgroundUiResult RunAdvancedPreview(string launchFile,string arguments,bool shell,bool verifyOnly,int timeoutMilliseconds) {
            advancedPreviewMode=true;verifyPreviewOnly=verifyOnly;
            return Run(launchFile,arguments,shell,false,timeoutMilliseconds);
        }
        public void Dispose() {
            // Close only new processes with the exact verified executable path.
            closing=true;
            IntPtr[] closingWindows=Windows();
            // Closing a modal window can activate its owner. Disable and hide
            // every owned window before closing any one of them.
            foreach(IntPtr hwnd in closingWindows) EnableWindow(hwnd,false);
            foreach(IntPtr hwnd in closingWindows) ShowWindow(hwnd,0);
            foreach(IntPtr hwnd in closingWindows) {
                Rectangle bounds;
                lock(sync) { if(!originalBounds.TryGetValue(hwnd,out bounds)) GetWindowRect(hwnd,out bounds); }
                int left=GetSystemMetrics(76),top=GetSystemMetrics(77),width=GetSystemMetrics(78),height=GetSystemMetrics(79);
                if(bounds.Right<=left || bounds.Bottom<=top || bounds.Left>=left+width || bounds.Top>=top+height) {
                    int w=Math.Max(320,Math.Min(1200,bounds.Right-bounds.Left));
                    int h=Math.Max(200,Math.Min(900,bounds.Bottom-bounds.Top));
                    bounds.Left=left+60;bounds.Top=top+60;bounds.Right=bounds.Left+w;bounds.Bottom=bounds.Top+h;
                }
                // NPI saves its window coordinates on closing. Restore usable
                // bounds while hidden so its next manual launch stays on-screen.
                SetWindowPos(hwnd,new IntPtr(1),bounds.Left,bounds.Top,Math.Max(100,bounds.Right-bounds.Left),Math.Max(80,bounds.Bottom-bounds.Top),0x0010|0x0400);
            }
            // Restore every window before closing any: closing an auxiliary
            // HWND can end the process before its main bounds are restored.
            // On failure, do not dismiss modal/error dialogs that may activate
            // their owner. Terminate only the exact process this session owns.
            if(result!=null && result.Completed) foreach(IntPtr hwnd in closingWindows) PostMessage(hwnd,0x0010,IntPtr.Zero,IntPtr.Zero);
            Stopwatch wait=Stopwatch.StartNew();
            while(result!=null && result.Completed && wait.ElapsedMilliseconds<1500) {
                bool alive=false; lock(sync) { foreach(int pid in owned) if(IsExpectedProcess(pid)) alive=true; }
                if(!alive) break;
                Thread.Sleep(50);
            }
            List<int> stillOpen=new List<int>();
            lock(sync) { foreach(int pid in owned) if(IsExpectedProcess(pid)) {
                try { using(Process process=Process.GetProcessById(pid)) { process.Kill(); process.WaitForExit(1500); } } catch {}
                if(IsExpectedProcess(pid)) stillOpen.Add(pid);
            } }
            stopped=true;
            if(guard!=null && guard.IsAlive) guard.Join(1000);
            lock(sync) {foreach(Process process in ownedPanelProcesses.Values) process.Dispose();ownedPanelProcesses.Clear();}
            if(stillOpen.Count>0) throw new InvalidOperationException("The background application could not be closed after its setup step.");
            if(result!=null) result.Closed=true;
        }
    }
}
'@
    $framework=Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\WPF'
    if(-not (Test-Path -LiteralPath $framework)) {$framework=Join-Path $env:WINDIR 'Microsoft.NET\Framework\v4.0.30319\WPF'}
    Add-Type -TypeDefinition $source -ReferencedAssemblies @((Join-Path $framework 'UIAutomationClient.dll'),(Join-Path $framework 'UIAutomationTypes.dll'),(Join-Path $framework 'WindowsBase.dll')) -ErrorAction Stop
}

function Initialize-TaC9AutoControlPanelBackground {
    [CmdletBinding()]
    param([ValidateRange(10,120)][int]$TimeoutSeconds=45,[switch]$Advanced3DMode,[switch]$VerifyOnly)
    if($VerifyOnly -and -not $Advanced3DMode) {throw 'Preview verification requires the advanced 3D mode operation.'}
    Initialize-TaC9GpuBackgroundUi
    $candidates=New-Object 'Collections.Generic.List[object]'
    foreach($package in @(Get-AppxPackage -Name 'NVIDIACorp.NVIDIAControlPanel' -ErrorAction SilentlyContinue)) {
        foreach($file in @(Get-ChildItem -LiteralPath $package.InstallLocation -Filter 'nvcplui.exe' -File -Recurse -ErrorAction SilentlyContinue)) {
            # Launch the verified desktop executable directly. AppsFolder
            # activation can return only Explorer's PID or hand off to another
            # process, leaving consent outside the operation's ownership.
            $candidates.Add([pscustomobject]@{Exe=$file.FullName;Launch=$file.FullName;Arguments='';Shell=$false})
        }
    }
    foreach($root in @($env:ProgramFiles,${env:ProgramFiles(x86)})) {
        if($root) {$exe=Join-Path $root 'NVIDIA Corporation\Control Panel Client\nvcplui.exe';if(Test-Path -LiteralPath $exe -PathType Leaf){$candidates.Add([pscustomobject]@{Exe=$exe;Launch=$exe;Arguments='';Shell=$false})}}
    }
    $candidate=$null
    foreach($item in $candidates) {
        $signature=Get-AuthenticodeSignature -LiteralPath $item.Exe -ErrorAction SilentlyContinue
        if($signature.Status -eq 'Valid' -and $signature.SignerCertificate.Subject -match 'NVIDIA') {$candidate=$item;break}
    }
    if(-not $candidate) {throw 'The signed NVIDIA Control Panel application could not be located for initialization.'}
    if(@(Get-Process -Name nvcplui -ErrorAction SilentlyContinue).Count) {throw 'NVIDIA Control Panel is already open. Close it before running automatic initialization.'}
    $session=New-Object TaC9.Gpu.BackgroundUiSession -ArgumentList ([string]$candidate.Exe)
    try {
        if($Advanced3DMode) {return $session.RunAdvancedPreview([string]$candidate.Launch,[string]$candidate.Arguments,[bool]$candidate.Shell,[bool]$VerifyOnly,($TimeoutSeconds*1000))}
        return $session.Run([string]$candidate.Launch,[string]$candidate.Arguments,[bool]$candidate.Shell,$false,($TimeoutSeconds*1000))
    }
    catch {
        $failure=[InvalidOperationException]::new($_.Exception.GetBaseException().Message,$_.Exception)
        $failure.Data['TaC9GpuBackgroundUiDiagnostics']=[string]$session.Diagnostics
        if(Get-Command Write-TaC9AutoLog -ErrorAction SilentlyContinue) {Write-TaC9AutoLog ('NVIDIA Control Panel initialization diagnostics: '+$session.Diagnostics)}
        throw $failure
    }
    finally {$session.Dispose()}
}

function Invoke-TaC9AutoNpiApplyBackground {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$NpiExecutable,[ValidateRange(10,120)][int]$TimeoutSeconds=45)
    Initialize-TaC9GpuBackgroundUi
    $exe=(Resolve-Path -LiteralPath $NpiExecutable -ErrorAction Stop).ProviderPath
    if([IO.Path]::GetFileName($exe) -ine 'nvidiaProfileInspector.exe') {throw 'The background Apply step requires the verified NVIDIA Profile Inspector executable.'}
    if(@(Get-Process -Name nvidiaProfileInspector -ErrorAction SilentlyContinue).Count) {throw 'NVIDIA Profile Inspector is already open. Close it before running the automatic Apply step.'}
    $session=New-Object TaC9.Gpu.BackgroundUiSession -ArgumentList $exe
    try {return $session.Run($exe,'',$false,$true,($TimeoutSeconds*1000))}
    catch {
        $failure=[InvalidOperationException]::new($_.Exception.GetBaseException().Message,$_.Exception)
        $failure.Data['TaC9GpuBackgroundUiDiagnostics']=[string]$session.Diagnostics
        if(Get-Command Write-TaC9AutoLog -ErrorAction SilentlyContinue) {Write-TaC9AutoLog ('Profile Inspector background Apply diagnostics: '+$session.Diagnostics)}
        throw $failure
    }
    finally {$session.Dispose()}
}
