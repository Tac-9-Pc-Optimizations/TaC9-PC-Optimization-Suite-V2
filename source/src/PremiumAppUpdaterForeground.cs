using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Management;
using System.Runtime.InteropServices;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;
using System.Threading.Tasks;
using System.Web.Script.Serialization;

namespace TaC9.PremiumSuite
{
    internal sealed class AppUpdaterProcessInfo
    {
        internal int Id, ParentId, SessionId;
        internal DateTime StartedUtc;
        internal string ImagePath, CommandLine;
        internal string Identity { get { return Id + "|" + StartedUtc.Ticks; } }
    }

    internal sealed class AppUpdaterWindowInfo
    {
        internal IntPtr Handle;
        internal int ProcessId;
        internal DateTime ProcessStartedUtc;
        internal bool Visible, Enabled, Minimized, Owned;
        internal bool NoActivate, ToolTip;
    }

    // Pure policy: only an installer from this reviewed package, or its observed
    // descendants, can receive focus. PID + creation time prevents PID reuse.
    internal sealed class AppUpdaterForegroundPolicy
    {
        private readonly HashSet<string> trusted = new HashSet<string>(StringComparer.Ordinal);
        private readonly HashSet<string> seenWindows = new HashSet<string>(StringComparer.Ordinal);
        private string operationIdentity;
        private bool stopped;

        internal void Stop() { stopped = true; trusted.Clear(); seenWindows.Clear(); }

        internal static bool IsInstallerRoot(AppUpdaterProcessInfo process, string downloadDirectory, DateTime workerStartedUtc)
        {
            if (process == null || process.StartedUtc < workerStartedUtc.AddSeconds(-1)) return false;
            string prefix = downloadDirectory.TrimEnd(Path.DirectorySeparatorChar) + Path.DirectorySeparatorChar;
            if (!string.IsNullOrEmpty(process.ImagePath) &&
                process.ImagePath.StartsWith(prefix, StringComparison.OrdinalIgnoreCase))
            {
                try { if (Path.GetFullPath(process.ImagePath).StartsWith(prefix, StringComparison.OrdinalIgnoreCase)) return true; }
                catch { }
            }
            if (!string.Equals(Path.GetFileName(process.ImagePath ?? ""), "msiexec.exe", StringComparison.OrdinalIgnoreCase)) return false;
            // MSI clients are started by WinGet's COM server, not necessarily by
            // the PowerShell worker. Match a complete MSI argument, not a title
            // or a substring elsewhere in the command line.
            foreach (string argument in AppUpdaterForegroundNative.SplitArguments(process.CommandLine))
            {
                string candidate = argument;
                if (candidate.StartsWith("/i", StringComparison.OrdinalIgnoreCase) ||
                    candidate.StartsWith("/package", StringComparison.OrdinalIgnoreCase))
                    candidate = candidate.Substring(candidate.StartsWith("/package", StringComparison.OrdinalIgnoreCase) ? 8 : 2);
                if (candidate.StartsWith(prefix, StringComparison.OrdinalIgnoreCase) &&
                    candidate.EndsWith(".msi", StringComparison.OrdinalIgnoreCase))
                {
                    try
                    {
                        if (Path.GetFullPath(candidate).StartsWith(prefix, StringComparison.OrdinalIgnoreCase)) return true;
                    }
                    catch { }
                }
            }
            return false;
        }

        internal AppUpdaterWindowInfo NextWindow(string identity, string downloadDirectory, DateTime workerStartedUtc,
            int sessionId, IList<AppUpdaterProcessInfo> processes, IList<AppUpdaterWindowInfo> windows)
        {
            if (stopped) return null;
            if (!string.Equals(operationIdentity, identity, StringComparison.Ordinal))
            {
                operationIdentity = identity;
                trusted.Clear();
                seenWindows.Clear();
            }
            var current = processes.Where(p => p.SessionId == sessionId).GroupBy(p => p.Id).ToDictionary(g => g.Key, g => g.First());
            foreach (AppUpdaterProcessInfo process in current.Values)
                if (IsInstallerRoot(process, downloadDirectory, workerStartedUtc)) trusted.Add(process.Identity);
            // A child must be newer than the exact currently observed parent;
            // a reused PID cannot inherit an earlier installer's ownership.
            for (int depth = 0; depth < 12; depth++)
            {
                bool added = false;
                foreach (AppUpdaterProcessInfo process in current.Values)
                {
                    AppUpdaterProcessInfo parent;
                    if (!trusted.Contains(process.Identity) && current.TryGetValue(process.ParentId, out parent) &&
                        trusted.Contains(parent.Identity) && process.StartedUtc >= parent.StartedUtc)
                        added |= trusted.Add(process.Identity);
                }
                if (!added) break;
            }
            AppUpdaterWindowInfo selected = null;
            var discovered = new List<string>();
            foreach (AppUpdaterWindowInfo window in windows)
            {
                AppUpdaterProcessInfo process;
                if (!window.Visible || !window.Enabled || window.NoActivate || window.ToolTip || window.Handle == IntPtr.Zero ||
                    !current.TryGetValue(window.ProcessId, out process) || !trusted.Contains(process.Identity)) continue;
                string key = process.Identity + "|" + window.Handle.ToInt64();
                if (seenWindows.Contains(key)) continue;
                discovered.Add(key);
                window.ProcessStartedUtc = process.StartedUtc;
                // Prefer an owned modal dialog over the installer's main window.
                if (selected == null || (window.Owned && !selected.Owned)) selected = window;
            }
            if (selected != null)
            {
                // Do not focus a dialog and then switch back to its main window
                // on the next poll. Later newly visible dialogs remain eligible.
                foreach (string key in discovered) seenWindows.Add(key);
            }
            return selected;
        }
    }

    internal interface IAppUpdaterWindowActions
    {
        void Present(AppUpdaterWindowInfo window);
    }

    internal sealed class AppUpdaterForegroundNative : IAppUpdaterWindowActions
    {
        private delegate bool WindowCallback(IntPtr handle, IntPtr parameter);
        [DllImport("user32.dll")] private static extern bool EnumWindows(WindowCallback callback, IntPtr parameter);
        [DllImport("user32.dll")] private static extern uint GetWindowThreadProcessId(IntPtr handle, out uint processId);
        [DllImport("user32.dll")] private static extern bool IsWindowVisible(IntPtr handle);
        [DllImport("user32.dll")] private static extern bool IsWindowEnabled(IntPtr handle);
        [DllImport("user32.dll")] private static extern bool IsIconic(IntPtr handle);
        [DllImport("user32.dll")] private static extern bool IsWindow(IntPtr handle);
        [DllImport("user32.dll")] private static extern IntPtr GetWindow(IntPtr handle, uint command);
        [DllImport("user32.dll")] private static extern bool ShowWindowAsync(IntPtr handle, int command);
        [DllImport("user32.dll")] private static extern bool SetForegroundWindow(IntPtr handle);
        [DllImport("user32.dll")] private static extern IntPtr GetForegroundWindow();
        [DllImport("user32.dll")] private static extern bool BringWindowToTop(IntPtr handle);
        [DllImport("user32.dll")] private static extern bool AttachThreadInput(uint source, uint target, bool attach);
        [DllImport("user32.dll", EntryPoint = "GetWindowLongPtrW")] private static extern IntPtr GetWindowLongPtr(IntPtr handle, int index);
        [DllImport("user32.dll", CharSet = CharSet.Unicode)] private static extern int GetClassName(IntPtr handle, StringBuilder name, int maximum);
        [StructLayout(LayoutKind.Sequential)] private struct NativeMessage
        {
            internal IntPtr Handle;
            internal uint Message;
            internal UIntPtr Word;
            internal IntPtr Long;
            internal uint Time;
            internal int X, Y;
            internal uint Private;
        }
        [DllImport("user32.dll")] private static extern bool PeekMessage(out NativeMessage message, IntPtr handle, uint minimum, uint maximum, uint remove);
        [DllImport("kernel32.dll")] private static extern uint GetCurrentThreadId();
        [DllImport("shell32.dll", CharSet = CharSet.Unicode)] private static extern IntPtr CommandLineToArgvW(string commandLine, out int count);
        [DllImport("kernel32.dll")] private static extern IntPtr LocalFree(IntPtr value);

        internal static string[] SplitArguments(string commandLine)
        {
            if (string.IsNullOrWhiteSpace(commandLine)) return new string[0];
            int count;
            IntPtr pointer = CommandLineToArgvW(commandLine, out count);
            if (pointer == IntPtr.Zero) return new string[0];
            try
            {
                string[] result = new string[count];
                for (int i = 0; i < count; i++) result[i] = Marshal.PtrToStringUni(Marshal.ReadIntPtr(pointer, i * IntPtr.Size));
                return result;
            }
            finally { LocalFree(pointer); }
        }

        internal static IList<AppUpdaterWindowInfo> ReadWindows()
        {
            var result = new List<AppUpdaterWindowInfo>();
            EnumWindows(delegate(IntPtr handle, IntPtr unused)
            {
                uint pid;
                GetWindowThreadProcessId(handle, out pid);
                var className = new StringBuilder(128);
                GetClassName(handle, className, className.Capacity);
                result.Add(new AppUpdaterWindowInfo { Handle = handle, ProcessId = (int)pid,
                    Visible = IsWindowVisible(handle), Enabled = IsWindowEnabled(handle),
                    Minimized = IsIconic(handle), Owned = GetWindow(handle, 4) != IntPtr.Zero,
                    NoActivate = (GetWindowLongPtr(handle, -20).ToInt64() & 0x08000000L) != 0,
                    ToolTip = string.Equals(className.ToString(), "tooltips_class32", StringComparison.OrdinalIgnoreCase) });
                return true;
            }, IntPtr.Zero);
            return result;
        }

        public void Present(AppUpdaterWindowInfo window)
        {
            if (!IsWindow(window.Handle)) return;
            try
            {
                using (Process process = Process.GetProcessById(window.ProcessId))
                    if (Math.Abs((process.StartTime.ToUniversalTime() - window.ProcessStartedUtc).TotalSeconds) >= 1) return;
            }
            catch { return; }
            uint processId;
            uint targetThread = GetWindowThreadProcessId(window.Handle, out processId);
            if (processId != (uint)window.ProcessId) return;
            if (IsIconic(window.Handle)) ShowWindowAsync(window.Handle, 9); // Restore only the matched installer.
            if (SetForegroundWindow(window.Handle)) return;
            // The user requested installer visibility. Temporarily join input
            // queues for this one focus attempt, always detach, never topmost.
            uint currentThread = GetCurrentThreadId();
            uint foregroundThread = GetWindowThreadProcessId(GetForegroundWindow(), out processId);
            bool foregroundAttached = false, targetAttached = false;
            try
            {
                // Task.Run threads have no message queue until they call a USER
                // message API. Peek without removing or dispatching a message.
                NativeMessage unused;
                PeekMessage(out unused, IntPtr.Zero, 0, 0, 0);
                if (foregroundThread != 0 && foregroundThread != currentThread)
                    foregroundAttached = AttachThreadInput(currentThread, foregroundThread, true);
                if (targetThread != 0 && targetThread != currentThread && targetThread != foregroundThread)
                    targetAttached = AttachThreadInput(currentThread, targetThread, true);
                BringWindowToTop(window.Handle);
                SetForegroundWindow(window.Handle);
            }
            finally
            {
                if (targetAttached) AttachThreadInput(currentThread, targetThread, false);
                if (foregroundAttached) AttachThreadInput(currentThread, foregroundThread, false);
            }
        }
    }

    internal sealed class AppUpdaterForegroundMonitor : IDisposable
    {
        private readonly CancellationTokenSource cancellation = new CancellationTokenSource();
        private readonly AppUpdaterForegroundPolicy policy = new AppUpdaterForegroundPolicy();
        private readonly IAppUpdaterWindowActions actions;
        private readonly string requestId, statePath, expectedWorkerPath, expectedEnginePath, downloadRoot;
        private readonly int sessionId;
        private readonly object sync = new object();

        internal AppUpdaterForegroundMonitor(string runtimeRoot, string requestId)
            : this(runtimeRoot, requestId, new AppUpdaterForegroundNative()) { }

        internal AppUpdaterForegroundMonitor(string runtimeRoot, string requestId, IAppUpdaterWindowActions actions)
        {
            this.requestId = requestId;
            this.actions = actions;
            statePath = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "TaC9", "AppUpdater", "active-worker.json");
            expectedWorkerPath = Path.Combine(runtimeRoot, "Apps", "AppUpdater", "PremiumAppUpdaterWorker.ps1");
            expectedEnginePath = Path.Combine(runtimeRoot, "Apps", "AppUpdater", "TaC9 App Updater Engine.exe");
            downloadRoot = Path.GetFullPath(Path.Combine(Path.GetTempPath(), "WinGet"));
            sessionId = Process.GetCurrentProcess().SessionId;
        }

        internal void Start()
        {
            if (string.IsNullOrWhiteSpace(requestId)) return;
            Task.Run(async delegate
            {
                while (!cancellation.IsCancellationRequested)
                {
                    try { Poll(); } catch { /* Visibility is best effort; never change an install result. */ }
                    try { await Task.Delay(650, cancellation.Token).ConfigureAwait(false); }
                    catch (OperationCanceledException) { break; }
                }
            });
        }

        private void Poll()
        {
            if (!File.Exists(statePath) || new FileInfo(statePath).Length > 32768) return;
            Dictionary<string, object> state = new JavaScriptSerializer().DeserializeObject(File.ReadAllText(statePath)) as Dictionary<string, object>;
            if (state == null || Text(state, "schemaVersion") != "1" || Text(state, "requestId") != requestId ||
                Text(state, "action") != "update-one") return;
            int workerId;
            DateTime started;
            if (!int.TryParse(Text(state, "pid"), out workerId) ||
                !DateTime.TryParse(Text(state, "startedUtc"), CultureInfo.InvariantCulture, DateTimeStyles.RoundtripKind, out started)) return;
            started = started.ToUniversalTime();
            string id = Text(state, "packageId"), version = Text(state, "targetVersion");
            if (!Regex.IsMatch(id, @"\A[A-Za-z0-9][A-Za-z0-9._+\-]{0,199}\z") ||
                !Regex.IsMatch(version, @"\A[A-Za-z0-9][A-Za-z0-9._+~\-]{0,99}\z")) return;
            string directory = Path.GetFullPath(Path.Combine(downloadRoot, id + "." + version));
            if (!string.Equals(Path.GetDirectoryName(directory), downloadRoot, StringComparison.OrdinalIgnoreCase)) return;
            IList<AppUpdaterProcessInfo> processes = ReadProcesses();
            AppUpdaterProcessInfo worker = processes.FirstOrDefault(p => p.Id == workerId && p.SessionId == sessionId);
            if (worker == null || Math.Abs((worker.StartedUtc - started).TotalSeconds) >= 1 ||
                !string.Equals(Path.GetFileName(worker.ImagePath), "powershell.exe", StringComparison.OrdinalIgnoreCase) ||
                !AppUpdaterForegroundNative.SplitArguments(worker.CommandLine).Any(a => string.Equals(a, expectedWorkerPath, StringComparison.OrdinalIgnoreCase))) return;
            AppUpdaterProcessInfo parent = processes.FirstOrDefault(p => p.Id == worker.ParentId && p.SessionId == sessionId);
            if (parent == null || !string.Equals(parent.ImagePath, expectedEnginePath, StringComparison.OrdinalIgnoreCase) ||
                parent.StartedUtc > worker.StartedUtc) return;
            var windows = AppUpdaterForegroundNative.ReadWindows();
            lock (sync)
            {
                if (cancellation.IsCancellationRequested) return;
                AppUpdaterWindowInfo window = policy.NextWindow(worker.Identity + "|" + id + "|" + version,
                    directory, started, sessionId, processes, windows);
                if (window != null) actions.Present(window);
            }
        }

        private static string Text(IDictionary<string, object> data, string key)
        {
            object value;
            return data.TryGetValue(key, out value) ? Convert.ToString(value, CultureInfo.InvariantCulture) : "";
        }

        private IList<AppUpdaterProcessInfo> ReadProcesses()
        {
            var rows = new List<AppUpdaterProcessInfo>();
            using (var search = new ManagementObjectSearcher("SELECT ProcessId,ParentProcessId,SessionId,CreationDate,ExecutablePath,CommandLine FROM Win32_Process WHERE SessionId=" + sessionId))
            {
                search.Options.Timeout = TimeSpan.FromSeconds(2);
                using (ManagementObjectCollection results = search.Get())
                    foreach (ManagementObject item in results)
                        using (item)
                        {
                            try
                            {
                                rows.Add(new AppUpdaterProcessInfo { Id = Convert.ToInt32(item["ProcessId"]),
                                    ParentId = Convert.ToInt32(item["ParentProcessId"]), SessionId = Convert.ToInt32(item["SessionId"]),
                                    StartedUtc = ManagementDateTimeConverter.ToDateTime(Convert.ToString(item["CreationDate"])).ToUniversalTime(),
                                    ImagePath = Convert.ToString(item["ExecutablePath"]), CommandLine = Convert.ToString(item["CommandLine"]) });
                            }
                            catch { }
                        }
            }
            return rows;
        }

        public void Dispose()
        {
            lock (sync) { cancellation.Cancel(); policy.Stop(); }
            // Do not wait on WMI from the UI thread or touch any installer.
        }
    }
}
