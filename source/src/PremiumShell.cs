using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Management;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Security.Cryptography.X509Certificates;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;
using System.Threading.Tasks;
using System.Web.Script.Serialization;
using System.Windows;
using System.Windows.Input;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Shell;
using System.Windows.Threading;
using Microsoft.Win32;
using Microsoft.Web.WebView2.Core;
using Microsoft.Web.WebView2.Wpf;

namespace TaC9.PremiumSuite
{
    // This digest is for the reviewed bootstrapper in vendor. A replacement
    // requires reviewing the new binary and its Microsoft signature together.
    internal static class WebViewBootstrapper
    {
        internal const string Sha256 = "94314D8B20C8A370DF81C5CC3D8D7A3E23FE5DE14EF5E988229FF3208E449146";

        [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
        private struct TrustFile
        {
            public uint Size;
            [MarshalAs(UnmanagedType.LPWStr)] public string FileName;
            public IntPtr Handle, KnownSubject;
        }

        [StructLayout(LayoutKind.Sequential)]
        private struct TrustData
        {
            public uint Size;
            public IntPtr Policy, Client;
            public uint UiChoice, Revocation, UnionChoice;
            public IntPtr File;
            public uint StateAction;
            public IntPtr StateData, Url;
            public uint Flags, Context;
            public IntPtr SignatureSettings;
        }

        [DefaultDllImportSearchPaths(DllImportSearchPath.System32)]
        [DllImport("wintrust.dll", ExactSpelling = true)]
        private static extern int WinVerifyTrust(IntPtr owner, ref Guid action, ref TrustData data);

        internal static bool IsTrusted(FileStream stream)
        {
            using (var sha = SHA256.Create())
            {
                if (BitConverter.ToString(sha.ComputeHash(stream)).Replace("-", "") != Sha256) return false;
            }
            stream.Position = 0;
            var file = new TrustFile {
                Size = (uint)Marshal.SizeOf(typeof(TrustFile)), FileName = stream.Name,
                Handle = stream.SafeFileHandle.DangerousGetHandle()
            };
            var pointer = Marshal.AllocHGlobal((int)file.Size);
            try
            {
                Marshal.StructureToPtr(file, pointer, false);
                try
                {
                    var action = new Guid("00AAC56B-CD44-11D0-8CC2-00C04FC295EE");
                    // Authenticode file policy, no trust UI or network retrieval.
                    var data = new TrustData {
                        Size = (uint)Marshal.SizeOf(typeof(TrustData)), UiChoice = 2,
                        UnionChoice = 1, File = pointer, Flags = 0x1000
                    };
                    if (WinVerifyTrust(new IntPtr(-1), ref action, ref data) != 0) return false;
                    using (var certificate = X509Certificate.CreateFromSignedFile(stream.Name))
                    using (var signer = new X509Certificate2(certificate))
                        return signer.GetNameInfo(X509NameType.SimpleName, false) == "Microsoft Corporation";
                }
                finally { Marshal.DestroyStructure(pointer, typeof(TrustFile)); }
            }
            finally { Marshal.FreeHGlobal(pointer); }
        }
    }

    // A receipt describes an offer. It cannot authorize an installation.
    // The gateway must re-check the signed manifest against BOTH approved fields.
    internal sealed class SuiteUpdateOffer
    {
        internal const int Available = 41;
        internal const int HandedOff = 42;
        internal readonly string VersionText;
        internal readonly string Sha256;

        private SuiteUpdateOffer(string version, string hash)
        {
            VersionText = version;
            Sha256 = hash;
        }

        internal static SuiteUpdateOffer Read(IDictionary<string, object> receipt, string trigger, string attemptId,
            string currentVersion, DateTime startedUtc, DateTime now)
        {
            if (!UpdateRecoveryPolicy.IsFreshReceipt(receipt, attemptId, currentVersion, startedUtc, now)) return null;
            object source, outcome, remote, hash;
            Version current, version;
            if (!receipt.TryGetValue("trigger", out source) || !object.Equals(source, trigger) ||
                !receipt.TryGetValue("outcome", out outcome) || !object.Equals(outcome, "update-available") ||
                !receipt.TryGetValue("remoteVersion", out remote) || !(remote is string) ||
                !Version.TryParse((string)remote, out version) || version.ToString() != (string)remote ||
                !Version.TryParse(currentVersion, out current) || version <= current ||
                !receipt.TryGetValue("sha256", out hash) || !(hash is string) ||
                !Regex.IsMatch((string)hash, @"\A[0-9A-Fa-f]{64}\z")) return null;
            return new SuiteUpdateOffer((string)remote, ((string)hash).ToUpperInvariant());
        }
    }

    // UI-thread policy shared by startup, deferred, and manual update attempts.
    // An idle check reserves the updater before the first await, so a later
    // maintenance request cannot race an installer handoff.
    internal sealed class UpdateRecoveryPolicy
    {
        internal bool InProgress { get; private set; }
        internal int RetryCount { get; private set; }
        internal DateTime? RetryAtUtc { get; private set; }
        internal bool TryBegin(bool deferred, DateTime now, bool busy)
        {
            if (InProgress || busy) return false;
            if (deferred && (!RetryAtUtc.HasValue || now < RetryAtUtc.Value || RetryCount >= 2)) return false;
            if (deferred) RetryCount++;
            RetryAtUtc = null;
            InProgress = true;
            return true;
        }
        internal void Complete(bool success, bool retryable, DateTime now)
        {
            InProgress = false;
            RetryAtUtc = !success && retryable && RetryCount < 2
                ? (DateTime?)now.AddSeconds(RetryCount == 0 ? 30 : 90) : null;
        }
        internal async Task<bool> WaitForPreferenceReadAsync(Func<bool> canContinue, TimeSpan limit)
        {
            var elapsed = System.Diagnostics.Stopwatch.StartNew();
            while (InProgress && canContinue() && elapsed.Elapsed < limit)
                await Task.Delay(200);
            return !InProgress && canContinue();
        }
        internal static bool IsFreshReceipt(IDictionary<string, object> receipt, string attemptId, string version, DateTime startedUtc, DateTime now)
        {
            if (receipt == null) return false;
            object id, current, started, updated;
            DateTime receiptStart, receiptUpdate;
            return receipt.TryGetValue("attemptId", out id) && Convert.ToString(id) == attemptId
                && receipt.TryGetValue("currentVersion", out current) && Convert.ToString(current) == version
                && receipt.TryGetValue("startedUtc", out started) && DateTime.TryParse(Convert.ToString(started), CultureInfo.InvariantCulture, DateTimeStyles.RoundtripKind, out receiptStart)
                && receipt.TryGetValue("updatedUtc", out updated) && DateTime.TryParse(Convert.ToString(updated), CultureInfo.InvariantCulture, DateTimeStyles.RoundtripKind, out receiptUpdate)
                && receiptStart.ToUniversalTime() >= startedUtc.AddSeconds(-1)
                && receiptStart.ToUniversalTime() <= now.AddSeconds(5)
                && receiptUpdate.ToUniversalTime() >= receiptStart.ToUniversalTime()
                && receiptUpdate.ToUniversalTime() <= now.AddSeconds(5);
        }
    }

    // Personal Settings uses an append-only event stream beside the legacy
    // latest-value file. Keep unfinished UTF-8 lines for the next poll.
    internal sealed class PersonalProgressEventReader
    {
        private long offset;
        private readonly JavaScriptSerializer serializer = new JavaScriptSerializer();
        internal bool HasEvents { get; private set; }

        internal IList<Dictionary<string, object>> ReadAvailable(string path)
        {
            List<Dictionary<string, object>> events = new List<Dictionary<string, object>>();
            if (string.IsNullOrWhiteSpace(path) || !File.Exists(path)) return events;
            try
            {
                using (FileStream stream = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite))
                {
                    if (stream.Length < offset) offset = 0;
                    stream.Position = offset;
                    byte[] bytes = new byte[checked((int)(stream.Length - offset))];
                    int count = 0;
                    while (count < bytes.Length)
                    {
                        int read = stream.Read(bytes, count, bytes.Length - count);
                        if (read <= 0) break;
                        count += read;
                    }
                    int complete = count - 1;
                    while (complete >= 0 && bytes[complete] != 10) complete--;
                    if (complete < 0) return events;
                    string text = Encoding.UTF8.GetString(bytes, 0, complete + 1).TrimStart('\uFEFF');
                    offset += complete + 1;
                    foreach (string line in text.Split('\n'))
                    {
                        if (string.IsNullOrWhiteSpace(line)) continue;
                        try
                        {
                            Dictionary<string, object> item = serializer.DeserializeObject(line) as Dictionary<string, object>;
                            if (item == null || !item.ContainsKey("percent") || !item.ContainsKey("state") || !item.ContainsKey("detail")) continue;
                            events.Add(item);
                            HasEvents = true;
                        }
                        catch { }
                    }
                }
            }
            catch (IOException) { }
            catch (UnauthorizedAccessException) { }
            return events;
        }
    }

    internal static class PremiumProgram
    {
        [STAThread]
        private static int Main(string[] arguments)
        {
            Environment.SetEnvironmentVariable("WEBVIEW2_DEFAULT_BACKGROUND_COLOR", "FF020406", EnvironmentVariableTarget.Process);
            PremiumEmbeddedDependencies.Install();
            if (HasArgument(arguments, "--verify-runtime")) return PremiumShellWindow.VerifyRuntimeFiles();
            if (HasArgument(arguments, "--verify-integrity"))
            {
                string verificationBuildId;
                string verificationError;
                return TaC9PackageIntegrity.TryVerifyRuntimeOnly(
                    AppDomain.CurrentDomain.BaseDirectory,
                    out verificationBuildId,
                    out verificationError) ? 0 : 9;
            }

            string buildId;
            string integrityError;
            if (!TaC9PackageIntegrity.TryValidateOfficialParent(
                AppDomain.CurrentDomain.BaseDirectory,
                out buildId,
                out integrityError))
            {
                MessageBox.Show(
                    "TaC9 blocked an unofficial or changed copy.\r\n\r\n" + integrityError +
                    "\r\n\r\nOpen the original protected TaC9 suite EXE. Reinstall from the official TaC9 package if this file was changed.",
                    "TaC9 Ownership Protection",
                    MessageBoxButton.OK,
                    MessageBoxImage.Error);
                return 9;
            }
            Environment.SetEnvironmentVariable("TAC9_BUILD_ID", buildId, EnvironmentVariableTarget.Process);

            bool created;
            string mutexName = GetMutexName();
#if TAC9_LOCAL_TEST
            if (HasArgument(arguments, "--ui-smoke")) mutexName += "-smoke";
#endif
            using (Mutex mutex = new Mutex(true, mutexName, out created))
            {
                if (!created) return 2;
                try
                {
                    Application application = new Application { ShutdownMode = ShutdownMode.OnMainWindowClose };
                    PremiumShellWindow window = new PremiumShellWindow(arguments ?? new string[0]);
                    application.MainWindow = window;
                    return application.Run(window);
                }
                catch (Exception exception)
                {
                    MessageBox.Show(
                        "The TaC9 premium runtime could not start.\r\n\r\n" + exception.Message,
                        "TaC9 Premium Suite V3",
                        MessageBoxButton.OK,
                        MessageBoxImage.Error);
                    return 1;
                }
            }
        }

        private static bool HasArgument(IEnumerable<string> arguments, string expected)
        {
            return arguments.Any(value => string.Equals(value, expected, StringComparison.OrdinalIgnoreCase));
        }

        private static string GetMutexName()
        {
            string package = Environment.GetEnvironmentVariable("TAC9_PACKAGE_EXE", EnvironmentVariableTarget.Process);
            string executable = string.IsNullOrWhiteSpace(package)
                ? Process.GetCurrentProcess().MainModule.FileName
                : package;
            string stem = Path.GetFileNameWithoutExtension(executable) ?? "TaC9";
            StringBuilder safe = new StringBuilder(stem.Length);
            foreach (char character in stem)
            {
                safe.Append(char.IsLetterOrDigit(character) ? char.ToLowerInvariant(character) : '_');
            }
            return "Local\\TaC9-Premium-V3-" + safe;
        }
    }

    internal static class PremiumEmbeddedDependencies
    {
        private const string Prefix = "TaC9.Dependencies.";

        public static void Install()
        {
            AppDomain.CurrentDomain.AssemblyResolve += Resolve;
        }

        private static Assembly Resolve(object sender, ResolveEventArgs eventArgs)
        {
            string resourceName = Prefix + new AssemblyName(eventArgs.Name).Name + ".dll";
            Assembly assembly = Assembly.GetExecutingAssembly();
            using (Stream stream = assembly.GetManifestResourceStream(resourceName))
            {
                if (stream == null) return null;
                using (MemoryStream memory = new MemoryStream())
                {
                    stream.CopyTo(memory);
                    return Assembly.Load(memory.ToArray());
                }
            }
        }
    }

    internal sealed partial class PremiumShellWindow : Window
    {
        private const string RuntimeVersion = "13.0.31.10";
#if TAC9_FREE_EDITION
        private static readonly bool RequiresSuiteLicense = false;
#else
        private static readonly bool RequiresSuiteLicense = true;
#endif
        private const string DisplayVersion = "13.0.31.10";
        private const int WmGetMinMaxInfo = 0x0024;
        private const uint MonitorDefaultToNearest = 0x00000002;
        private readonly string[] arguments;
        private readonly string runtimeRoot;
        private readonly string uiRoot;
        private readonly string gatewayPath;
        private readonly ShellMode mode;
        private readonly string repairMode = RepairCompatibility.Detect();
        private readonly JavaScriptSerializer json = new JavaScriptSerializer();
        private readonly WebView2 browser;
        private readonly Dictionary<string, BitmapFrame> windowIcons = new Dictionary<string, BitmapFrame>();
        private string windowTheme = "classic";
        private readonly TaC9.X3DCoreTester.HardwareMonitorService cpuTelemetry = new TaC9.X3DCoreTester.HardwareMonitorService(true);
        private readonly SemaphoreSlim telemetryLifecycle = new SemaphoreSlim(1, 1);
        private readonly DispatcherTimer cpuTelemetryTimer;
        private bool readyHandled;
        private bool startupPreparationComplete;
        // Acknowledgment lasts only for this window, never the WebView profile.
        private bool startupRiskAccepted;
        private const string StartupRiskMessage = "Review and accept the startup notice before using this tool.";
        private int activeMaintenanceOperations;
        private bool applyingPersonalPreset;
        private int activeAppUpdaterOperations;
        private bool changingInlineSetting;
        private int activeGatewayOperations;
        private bool browserInstallRetried;
        private bool desktopConsentPending;
        private bool closingForUpdate;
        private bool cpuTelemetryStarting;
        private bool cpuTelemetryStarted;
        private bool cpuTelemetryRequested;
        private bool healthMonitoringEnabled = true;
        private int cpuTelemetryReadPending;
        private int cpuTelemetryIntervalMilliseconds;
        private string activeView;
        private HardwareInfo detectedHardware;
        private Task<int> windowsCatalogWarmup;
        private Task<int> debloatRecommendedWarmup;
        private Task<int> startupUpdateCheck;
        private readonly UpdateRecoveryPolicy updateRecovery = new UpdateRecoveryPolicy();
        private bool updateRecoveryLoopRunning;
        private Task startupSystemRescan;
        private HwndSource windowSource;

        [StructLayout(LayoutKind.Sequential)]
        private struct NativePoint
        {
            public int X;
            public int Y;
        }

        [StructLayout(LayoutKind.Sequential)]
        private struct MinMaxInfo
        {
            public NativePoint Reserved;
            public NativePoint MaxSize;
            public NativePoint MaxPosition;
            public NativePoint MinTrackSize;
            public NativePoint MaxTrackSize;
        }

        [StructLayout(LayoutKind.Sequential)]
        private struct NativeRect
        {
            public int Left;
            public int Top;
            public int Right;
            public int Bottom;
        }

        [StructLayout(LayoutKind.Sequential)]
        private struct MonitorInfo
        {
            public int Size;
            public NativeRect Monitor;
            public NativeRect Work;
            public uint Flags;
        }

        [DllImport("user32.dll")]
        private static extern IntPtr MonitorFromWindow(IntPtr windowHandle, uint flags);

        [DllImport("user32.dll", CharSet = CharSet.Auto)]
        [return: MarshalAs(UnmanagedType.Bool)]
        private static extern bool GetMonitorInfo(IntPtr monitorHandle, ref MonitorInfo monitorInfo);

        public PremiumShellWindow(string[] startupArguments)
        {
            arguments = startupArguments;
            runtimeRoot = AppDomain.CurrentDomain.BaseDirectory.TrimEnd(Path.DirectorySeparatorChar);
            uiRoot = Path.Combine(runtimeRoot, "PremiumUI");
            gatewayPath = Path.Combine(runtimeRoot, "TaC9 Premium Gateway.exe");
            mode = ShellMode.Detect(arguments);
            activeView = mode.View;

            Title = mode.Title + " V3";
            Opacity = 0;
            Width = 1480;
            Height = 900;
            MinWidth = 760;
            MinHeight = 520;
            WindowStartupLocation = WindowStartupLocation.CenterScreen;
            WindowState = WindowState.Maximized;
            WindowStyle = WindowStyle.None;
            ResizeMode = ResizeMode.CanResize;
            Background = new SolidColorBrush(Color.FromRgb(1, 2, 3));
            UseLayoutRounding = true;
            SnapsToDevicePixels = true;

            WindowChrome chrome = new WindowChrome();
            chrome.CaptionHeight = 0;
            chrome.ResizeBorderThickness = new Thickness(7);
            chrome.CornerRadius = new CornerRadius(0);
            chrome.GlassFrameThickness = new Thickness(0);
            chrome.UseAeroCaptionButtons = false;
            WindowChrome.SetWindowChrome(this, chrome);

            browser = new WebView2();
            browser.DefaultBackgroundColor = System.Drawing.Color.FromArgb(255, 2, 4, 6);
            browser.HorizontalAlignment = HorizontalAlignment.Stretch;
            browser.VerticalAlignment = VerticalAlignment.Stretch;
            Content = browser;

            cpuTelemetryIntervalMilliseconds = TaC9.X3DCoreTester.CpuSensorRefreshPolicy.Load();
            cpuTelemetry.SetRefreshInterval(cpuTelemetryIntervalMilliseconds, false);
            cpuTelemetryTimer = new DispatcherTimer(DispatcherPriority.Background);
            cpuTelemetryTimer.Interval = TimeSpan.FromMilliseconds(cpuTelemetryIntervalMilliseconds);
            cpuTelemetryTimer.Tick += CpuTelemetryTick;

            SourceInitialized += WindowSourceInitialized;
            ContentRendered += EnsureMaximizedAtStartup;
            Loaded += WindowLoaded;
            StateChanged += WindowStateChanged;
            Closing += WindowClosing;
        }

        private void EnsureMaximizedAtStartup(object sender, EventArgs eventArgs)
        {
            ContentRendered -= EnsureMaximizedAtStartup;
            if (WindowState != WindowState.Maximized) WindowState = WindowState.Maximized;
        }

        private void WindowSourceInitialized(object sender, EventArgs eventArgs)
        {
            IntPtr handle = new WindowInteropHelper(this).Handle;
            PrepareV3NativePresentation(handle);
            windowSource = HwndSource.FromHwnd(handle);
            if (windowSource != null) windowSource.AddHook(WindowProcedure);
        }

        private IntPtr WindowProcedure(IntPtr windowHandle, int message, IntPtr wordParameter, IntPtr longParameter, ref bool handled)
        {
            if (message != WmGetMinMaxInfo || longParameter == IntPtr.Zero) return IntPtr.Zero;

            IntPtr monitorHandle = MonitorFromWindow(windowHandle, MonitorDefaultToNearest);
            if (monitorHandle == IntPtr.Zero) return IntPtr.Zero;

            MonitorInfo monitorInfo = new MonitorInfo { Size = Marshal.SizeOf(typeof(MonitorInfo)) };
            if (!GetMonitorInfo(monitorHandle, ref monitorInfo)) return IntPtr.Zero;

            MinMaxInfo sizing = (MinMaxInfo)Marshal.PtrToStructure(longParameter, typeof(MinMaxInfo));
            sizing.MaxPosition.X = 0;
            sizing.MaxPosition.Y = 0;
            sizing.MaxSize.X = monitorInfo.Monitor.Right - monitorInfo.Monitor.Left;
            sizing.MaxSize.Y = monitorInfo.Monitor.Bottom - monitorInfo.Monitor.Top;
            sizing.MaxTrackSize = sizing.MaxSize;
            Marshal.StructureToPtr(sizing, longParameter, false);
            handled = true;
            return IntPtr.Zero;
        }

        public static int VerifyRuntimeFiles()
        {
            string root = AppDomain.CurrentDomain.BaseDirectory;
            string[] required =
            {
                Path.Combine(root, "PremiumUI", "index.html"),
                Path.Combine(root, "PremiumUI", "splash-startup.js"),
                Path.Combine(root, "PremiumUI", "honey-splash", "player.js"),
                Path.Combine(root, "PremiumUI", "honey-splash", "honey.mp4"),
                Path.Combine(root, "PremiumUI", "honey-splash", "idle.mp4"),
                Path.Combine(root, "PremiumUI", "assets", "honey-caption.png"),
                Path.Combine(root, "PremiumUI", "assets", "tac9-globe.glb"),
                Path.Combine(root, "PremiumUI", "assets", "vendor", "three", "build", "three.module.js"),
                Path.Combine(root, "PremiumUI", "assets", "vendor", "three", "jsm", "loaders", "GLTFLoader.js"),
                Path.Combine(root, "PremiumUI", "assets", "tac9-sphere.bundle.js"),
                Path.Combine(root, "PremiumUI", "assets", "TaC9_Emblem.png"),
                Path.Combine(root, "PremiumUI", "assets", "wordmark-traces.json"),
                Path.Combine(root, "PremiumUI", "assets", "wordmarks-yellow-outline", "TaC9_Optimization_Suite_Wordmark@3x.png"),
                Path.Combine(root, "TaC9 Premium Gateway.exe"),
                Path.Combine(root, "Microsoft.Web.WebView2.Core.dll"),
                Path.Combine(root, "Microsoft.Web.WebView2.Wpf.dll"),
                Path.Combine(root, "WebView2Loader.dll")
            };
            return required.All(File.Exists) ? 0 : 3;
        }

        private async void WindowLoaded(object sender, RoutedEventArgs eventArgs)
        {
            await InitializeBrowserAsync();
        }

        private async Task InitializeBrowserAsync()
        {
            while (true)
            {
                try
                {
                    if (!Directory.Exists(uiRoot)) throw new DirectoryNotFoundException("PremiumUI is missing from the protected runtime.");
                    if (!File.Exists(gatewayPath)) throw new FileNotFoundException("The TaC9 premium gateway is missing.", gatewayPath);

                    string userData = Path.Combine(
                        Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
                        "TaC9", "V3", "WebView2");
                    if (IsV3Smoke)
                    {
                        userData += "-Smoke";
                        int index = Array.IndexOf(arguments, "--smoke-profile-id");
                        Guid profileId;
                        if (index >= 0 && index + 1 < arguments.Length &&
                            Guid.TryParseExact(arguments[index + 1], "N", out profileId))
                            userData += "-" + profileId.ToString("N");
                    }
                    Directory.CreateDirectory(userData);
                    CoreWebView2Environment environment = await CoreWebView2Environment.CreateAsync(null, userData);
                    await browser.EnsureCoreWebView2Async(environment);
                    browser.CoreWebView2.Settings.AreDefaultContextMenusEnabled = false;
                    browser.CoreWebView2.Settings.AreDevToolsEnabled = false;
                    browser.CoreWebView2.Settings.IsStatusBarEnabled = false;
                    browser.CoreWebView2.Settings.IsZoomControlEnabled = false;
                    browser.CoreWebView2.Settings.AreBrowserAcceleratorKeysEnabled = false;
                    browser.CoreWebView2.SetVirtualHostNameToFolderMapping(
                        "app-v3.tac9.local",
                        uiRoot,
                        CoreWebView2HostResourceAccessKind.DenyCors);
                    // Only the packaged Suite origin may autoplay its local seasonal invitation.
                    try
                    {
                        await browser.CoreWebView2.Profile.SetPermissionStateAsync(CoreWebView2PermissionKind.Autoplay,
                            "https://app-v3.tac9.local", CoreWebView2PermissionState.Allow);
                    }
                    catch (NotImplementedException) { /* Older runtimes still show the timed captions. */ }
                    catch (COMException) { /* Respect runtime or system policy. */ }
                    browser.CoreWebView2.WebMessageReceived += BrowserMessageReceived;
                    browser.CoreWebView2.ProcessFailed += async delegate(object source, CoreWebView2ProcessFailedEventArgs args)
                    {
                        string kind = args.ProcessFailedKind.ToString();
                        if ((kind == "RenderProcessExited" || kind == "BrowserProcessExited") && pendingMaintenanceDecision != null)
                            pendingMaintenanceDecision.TrySetResult(null);
                        if (kind == "FrameRenderProcessExited" || kind == "RenderProcessUnresponsive")
                            await UseV3StartupFallbackAsync();
                    };
                    browser.CoreWebView2.NewWindowRequested += delegate(object source, CoreWebView2NewWindowRequestedEventArgs args)
                    {
                        args.Handled = true;
                        OpenAllowedUrl(args.Uri);
                    };
                    browser.NavigationCompleted += BrowserNavigationCompleted;
                    browser.CoreWebView2.DOMContentLoaded += delegate { WatchV3Presentation(); };
                    await InstallV3SmokeAuditAsync();
                    string address = "https://app-v3.tac9.local/index.html?native=1&view=" + Uri.EscapeDataString(mode.View) + "&build=" + Uri.EscapeDataString(RuntimeVersion);
                    if (arguments.Contains("--simple-splash")) address += "&safeSplash=1";
                    browser.Source = new Uri(address);
                    return;
                }
                catch (WebView2RuntimeNotFoundException)
                {
                    if (browserInstallRetried || IsV3Smoke || !File.Exists(Path.Combine(runtimeRoot, "MicrosoftEdgeWebview2Setup.exe")))
                    {
                        MessageBox.Show(this, "Microsoft Edge WebView2 Runtime is required to open TaC9. Install it from Microsoft, then reopen TaC9.",
                            "WebView2 required", MessageBoxButton.OK, MessageBoxImage.Error);
                        Close();
                        return;
                    }
                    if (MessageBox.Show(this, "TaC9 needs Microsoft Edge WebView2 Runtime to display its interface.\r\n\r\n" +
                        "Allow the bundled Microsoft setup program to download and install WebView2 on this PC? Windows may request administrator permission.\r\n\r\n" +
                        "Choose No to close TaC9 without installing anything.",
                        "Install Microsoft WebView2?", MessageBoxButton.YesNo, MessageBoxImage.Question, MessageBoxResult.No) != MessageBoxResult.Yes)
                    {
                        Close();
                        return;
                    }
                    browserInstallRetried = true;
                }
                catch (Exception exception)
                {
                    MessageBox.Show(
                        "TaC9 could not initialize the Microsoft WebView2 runtime.\r\n\r\n" + exception.Message,
                        "TaC9 Premium Runtime V3",
                        MessageBoxButton.OK,
                        MessageBoxImage.Error);
                    Close();
                    return;
                }
                string error = await Task.Run(() => InstallApprovedWebView2());
                if (!IsLoaded) return;
                if (error != null)
                {
                    MessageBox.Show(this, error, "WebView2 setup", MessageBoxButton.OK, MessageBoxImage.Error);
                    Close();
                    return;
                }
            }
        }

        private string InstallApprovedWebView2()
        {
            string setup = Path.Combine(runtimeRoot, "MicrosoftEdgeWebview2Setup.exe");
            const string unverified = "The WebView2 installer could not be verified. Nothing was run. Install WebView2 from Microsoft, then reopen TaC9.";
            try
            {
                if ((File.GetAttributes(setup) & FileAttributes.ReparsePoint) != 0) return unverified;
                // Deny writes, replacement or deletion from verification through launch.
                using (var locked = new FileStream(setup, FileMode.Open, FileAccess.Read, FileShare.Read))
                {
                    if (!WebViewBootstrapper.IsTrusted(locked)) return unverified;
                    using (Process process = Process.Start(new ProcessStartInfo
                    {
                        FileName = setup,
                        Arguments = "/install",
                        UseShellExecute = true,
                        WorkingDirectory = runtimeRoot
                    }))
                    {
                        if (process == null) return "Windows could not start WebView2 setup.";
                        if (!process.WaitForExit(180000)) return "WebView2 setup is still running. Let it finish, then reopen TaC9.";
                        return process.ExitCode == 0 ? null : "WebView2 setup did not complete. Install WebView2 from Microsoft, then reopen TaC9.";
                    }
                }
            }
            catch (Exception) { return "TaC9 could not verify or complete WebView2 setup. Install WebView2 from Microsoft, then reopen TaC9."; }
        }

        private void BrowserNavigationCompleted(object sender, CoreWebView2NavigationCompletedEventArgs eventArgs)
        {
            if (!eventArgs.IsSuccess)
            {
                MessageBox.Show("The TaC9 V3 interface did not load correctly.", "TaC9 Premium Runtime V3", MessageBoxButton.OK, MessageBoxImage.Error);
                Close();
            }
        }

        private void ApplyWindowAppearance(string theme)
        {
            if (theme != "classic" && theme != "christmas") return;
            if (!IsV3Smoke) PremiumDesktopIcons.Queue(runtimeRoot, theme);
            windowTheme = theme;
            BitmapFrame frame;
            if (!windowIcons.TryGetValue(theme, out frame))
            {
                string iconPath = theme == "christmas" ? Path.Combine(uiRoot, "assets", "christmas-emblem.ico")
                    : Path.Combine(runtimeRoot, "Assets", "TaC9_Launcher_Icon.ico");
                try
                {
                    using (var stream = File.OpenRead(iconPath))
                    {
                        var decoder = new IconBitmapDecoder(stream, BitmapCreateOptions.PreservePixelFormat, BitmapCacheOption.OnLoad);
                        frame = decoder.Frames.OrderByDescending(candidate => candidate.PixelWidth).FirstOrDefault();
                        if (frame == null) return;
                        frame.Freeze();
                        windowIcons[theme] = frame;
                    }
                }
                catch (IOException) { return; }
                catch (NotSupportedException) { return; }
                catch (FormatException) { return; }
            }
            Icon = frame;
        }

        private void BrowserMessageReceived(object sender, CoreWebView2WebMessageReceivedEventArgs eventArgs)
        {
            Uri source;
            if (!Uri.TryCreate(eventArgs.Source, UriKind.Absolute, out source) || source.Scheme != "https" || source.Host != "app-v3.tac9.local") return;
            string raw;
            try { raw = eventArgs.TryGetWebMessageAsString(); }
            catch { return; }

            Dictionary<string, object> message;
            try { message = json.Deserialize<Dictionary<string, object>>(raw); }
            catch { return; }
            if (RecordV3SmokeMessage(message)) return;

            string action = Value(message, "action");
            if (string.Equals(action, "splashReady", StringComparison.OrdinalIgnoreCase))
            {
                PresentV3Startup();
            }
            else if (string.Equals(action, "ready", StringComparison.OrdinalIgnoreCase))
            {
                if (readyHandled) return;
                readyHandled = true;
                BeginStartupPreparation();
            }
            else if (action == "personalMaintenanceDecision")
            {
                ReceivePersonalMaintenanceDecision(message);
            }
            else if (action == "acceptStartupRisk")
            {
                AcceptStartupRisk(message);
            }
            else if (string.Equals(action, "window", StringComparison.OrdinalIgnoreCase))
            {
                HandleWindowCommand(Value(message, "command"));
            }
            else if (action == "windowAppearance")
            {
                ApplyWindowAppearance(Value(message, "theme"));
            }
            else if (action == "christmasGiftLookup" && source.IsDefaultPort)
            {
                LookupChristmasGift();
            }
            else if (action == "christmasGiftPrepare" && ChristmasDraw.Enabled(IsV3Smoke))
            {
                PrepareChristmasGift();
            }
            else if (action == "christmasGiftDraw" && (IsV3Smoke || ChristmasDraw.Enabled(IsV3Smoke)))
            {
                DrawChristmasGift(Value(message, "gift"));
            }
            else if (string.Equals(action, "updateDownload", StringComparison.OrdinalIgnoreCase))
            {
                OpenAllowedUrl("https://github.com/Tac-9-Pc-Optimizations/TaC9-PC-Optimization-Suite-V2/releases/latest/download/TaC9-PC-Optimization-Suite-V3.exe");
            }
            else if (action == "cancelNetworkSample")
            {
                if (networkSample != null && Value(message, "id") == networkSampleId) networkSample.Cancel();
            }
            else if (action == "mw4Nat")
            {
                HandleMw4Nat(message);
            }
            else if (action == "readMw4Screenshot" || action == "monitorMw4Hud")
            {
                ReadMw4Screenshot(message, action == "monitorMw4Hud");
            }
            else if (string.Equals(action, "run", StringComparison.OrdinalIgnoreCase))
            {
                BeginOperation(Value(message, "key"), Payload(message));
            }
            else if (string.Equals(action, "query", StringComparison.OrdinalIgnoreCase))
            {
                BeginQuery(Value(message, "key"), Payload(message));
            }
            else if (string.Equals(action, "license", StringComparison.OrdinalIgnoreCase))
            {
                BeginLicenseCommand(Value(message, "command"), Value(message, "key"), Value(message, "customerName"));
            }
            else if (string.Equals(action, "sensorInterval", StringComparison.OrdinalIgnoreCase))
            {
                ApplyCpuTelemetryInterval(message);
            }
            else if (string.Equals(action, "viewState", StringComparison.OrdinalIgnoreCase))
            {
                ApplyViewState(Value(message, "view"));
            }
            else if (string.Equals(action, "healthMonitoring", StringComparison.OrdinalIgnoreCase))
            {
                ApplyHealthMonitoring(message);
            }
            else if (string.Equals(action, "installCpuSensorSupport", StringComparison.OrdinalIgnoreCase))
            {
                InstallCpuSensorSupport();
            }
        }

        private void AcceptStartupRisk(IDictionary<string, object> message)
        {
            bool confirmed = object.Equals(DictionaryValue(message, "confirmed"), true);
            bool accepted = confirmed && readyHandled && startupPreparationComplete && !closingForUpdate;
            bool firstAcceptance = accepted && !startupRiskAccepted;
            if (accepted) startupRiskAccepted = true;
            var reply = new Dictionary<string, object> { { "type", "startupRiskAccepted" }, { "success", accepted } };
            if (!accepted) reply["message"] = confirmed
                ? "Wait for the Suite to finish opening, then try again." : StartupRiskMessage;
            Send(reply);
            if (firstAcceptance) PromptForCpuSensorsOnHealthEntry();
        }

        private bool mw4NatBusy;
        private CancellationTokenSource networkSample;
        private string networkSampleId;

        private async void HandleMw4Nat(Dictionary<string, object> message)
        {
            string id = Value(message, "id");
            Guid request;
            if (!Guid.TryParseExact(id, "N", out request)) return;
            string mode = Value(message, "mode");
            bool confirmed = object.Equals(DictionaryValue(message, "confirmed"), true);
            var reply = new Dictionary<string, object> { { "type", "mw4NatResult" }, { "id", id }, { "success", false } };
            if (!startupRiskAccepted || !startupPreparationComplete || IsV3Smoke)
                reply["message"] = "Finish opening the Suite and reviewing the startup notice first.";
            else if (mw4NatBusy || activeMaintenanceOperations > 0 || sensorSupportBusy || closingForUpdate || updateRecovery.InProgress)
                reply["message"] = "Wait for the current operation to finish, then try again.";
            else
            {
                mw4NatBusy = true;
                activeMaintenanceOperations++;
                try
                {
                    if (mode == "Check" || mode == "Load" || mode == "Watch")
                    {
                        networkSampleId = id;
                        networkSample = new CancellationTokenSource();
                    }
                    var cancel = networkSample == null ? CancellationToken.None : networkSample.Token;
                    var result = await Task.Run(() => RunMw4Nat(mode, confirmed, cancel, phase =>
                        Send(new { type = "networkSamplePhase", id = id, phase = phase })));
                    reply["success"] = object.Equals(DictionaryValue(result, "success"), true);
                    reply["message"] = Value(result, "message");
                    reply["diagnostics"] = DictionaryValue(result, "diagnostics");
                }
                catch (OperationCanceledException)
                {
                    reply["cancelled"] = true;
                    reply["message"] = mode == "Load" ? "LibreSpeed and latency sampling stopped." : "Sampling stopped.";
                }
                catch (Exception)
                {
                    reply["message"] = mode == "Load" ? "The automatic test could not start or timed out. Check your connection and try again." :
                        "Network diagnostics did not return a verified result. Run diagnostics before retrying a change.";
                }
                finally
                {
                    if (networkSample != null) networkSample.Dispose();
                    networkSample = null;
                    networkSampleId = null;
                    activeMaintenanceOperations--;
                    mw4NatBusy = false;
                }
            }
            if (IsLoaded) Send(reply);
        }

        private static Dictionary<string, object> RunMw4Nat(string mode, bool confirmed, CancellationToken cancel, Action<string> progress)
        {
            bool readOnly = mode == "Check" || mode == "Watch";
            if (!readOnly && (!confirmed || (mode != "Load" && mode != "Discovery" && mode != "Repair" && mode != "Probe" && mode != "Undo")))
                throw new ArgumentException("Invalid NAT action or missing confirmation.");
            // Dot-source only our compiled resource. No paths, ports or script text from the WebView.
            var start = new ProcessStartInfo {
                FileName = Path.Combine(Environment.SystemDirectory, @"WindowsPowerShell\v1.0\powershell.exe"),
                Arguments = "-NoLogo -NoProfile -NonInteractive -Command \"[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false); " +
                    "$ErrorActionPreference='Stop'; . ([ScriptBlock]::Create([Console]::In.ReadToEnd())); " +
                    "Invoke-TaC9NetworkAction -Mode $env:TAC9_NAT_MODE -Confirmed:($env:TAC9_NAT_CONFIRM -eq '1') " +
                    "-Phase { param($p) [Console]::Error.WriteLine($p) } | ConvertTo-Json -Depth 7 -Compress\"",
                UseShellExecute = false, CreateNoWindow = true, RedirectStandardInput = true,
                RedirectStandardOutput = true, RedirectStandardError = true, StandardOutputEncoding = Encoding.UTF8
            };
            // Let Windows PowerShell rebuild its own module path when started from PowerShell 7.
            start.EnvironmentVariables.Remove("PSModulePath");
            start.EnvironmentVariables["TAC9_NAT_MODE"] = mode;
            start.EnvironmentVariables["TAC9_NAT_CONFIRM"] = confirmed ? "1" : "0";
            if (mode == "Load")
                start.EnvironmentVariables["TAC9_SPEED_EXE"] = Path.Combine(AppDomain.CurrentDomain.BaseDirectory, "LibreSpeed", "librespeed-cli.exe");
            using (var job = mode == "Load" ? NetworkSampleJob.Create() : null)
            using (var child = Process.Start(start))
            {
                var output = child.StandardOutput.ReadToEndAsync();
                child.ErrorDataReceived += (sender, e) => {
                    if (e.Data == "discovery" || e.Data == "baseline" || e.Data == "selecting" ||
                        e.Data == "waiting" || e.Data == "recheck" || e.Data == "ping" || e.Data == "download" || e.Data == "upload") progress(e.Data);
                };
                child.BeginErrorReadLine();
                using (cancel.Register(() => { try { child.Kill(); } catch (InvalidOperationException) { } }))
                {
                    try
                    {
                        if (job != null) NetworkSampleJob.Attach(job, child);
                        cancel.ThrowIfCancellationRequested();
                        foreach (string resource in new[] { "TaC9.Mw4Nat.ps1", "TaC9.NicSession.ps1", "TaC9.NetworkDiagnostics.ps1" })
                        {
                            using (var stream = Assembly.GetExecutingAssembly().GetManifestResourceStream(resource))
                            using (var reader = new StreamReader(stream, Encoding.UTF8))
                                child.StandardInput.WriteLine(reader.ReadToEnd());
                        }
                        child.StandardInput.Close();
                        if (!child.WaitForExit(mode == "Watch" ? 320000 : 90000)) throw new TimeoutException();
                        child.WaitForExit();
                    }
                    catch
                    {
                        try { if (!child.HasExited) child.Kill(); } catch { }
                        cancel.ThrowIfCancellationRequested();
                        throw;
                    }
                    cancel.ThrowIfCancellationRequested();
                }
                output.Wait();
                if (child.ExitCode != 0 || output.Result.Length > 32768) throw new InvalidDataException();
                return new JavaScriptSerializer().Deserialize<Dictionary<string, object>>(output.Result);
            }
        }

        private bool mw4ScreenshotBusy;

        private async void ReadMw4Screenshot(Dictionary<string, object> message, bool monitor)
        {
            string requestId = Value(message, "id");
            Guid id;
            if (!Guid.TryParseExact(requestId, "D", out id)) return;
            bool acquired = !mw4ScreenshotBusy;
            var reply = new Dictionary<string, object> { { "type", "mw4ScreenshotResult" }, { "id", requestId }, { "data", null } };
            try
            {
                if (!acquired) throw new InvalidOperationException();
                mw4ScreenshotBusy = true;
                int monitorSeconds = monitor ? 40 : 0;
                object requested;
                if (monitor && message.TryGetValue("durationSeconds", out requested))
                {
                    if (!(requested is int) || ((int)requested != 60 && (int)requested != 300))
                    {
                        reply["error"] = "Choose a one-minute or five-minute session.";
                        return;
                    }
                    monitorSeconds = (int)requested;
                }
                string path = null;
                if (!monitor)
                {
                    var picker = new OpenFileDialog {
                        Title = "Read MW4 telemetry screenshot", CheckFileExists = true, Multiselect = false,
                        Filter = "Screenshots (*.png;*.jpg;*.jpeg;*.bmp)|*.png;*.jpg;*.jpeg;*.bmp"
                    };
                    if (picker.ShowDialog(this) != true) return;
                    path = Path.GetFullPath(picker.FileName);
                    if (!Regex.IsMatch(path, @"^[A-Za-z]:\\") || path.IndexOf(':', 2) >= 0 ||
                        new DriveInfo(Path.GetPathRoot(path)).DriveType == DriveType.Network) throw new IOException();
                }
                reply["data"] = await Task.Run(() => RecognizeMw4Screenshot(path, monitorSeconds));
            }
            catch
            {
                reply["error"] = monitor ? "Windows could not read the game window. Import a telemetry screenshot or enter the values." :
                    "Windows could not read that image. Choose a local PNG, JPEG or BMP up to 32 MB, or enter the telemetry values.";
            }
            finally
            {
                if (acquired) mw4ScreenshotBusy = false;
                if (browser.CoreWebView2 != null && browser.Source != null && browser.Source.Scheme == "https" && browser.Source.Host == "app-v3.tac9.local")
                    browser.CoreWebView2.PostWebMessageAsJson(json.Serialize(reply));
            }
        }

        private bool christmasDrawPending;
        private bool christmasPreparePending;
        private bool christmasLookupPending;
        private async void PrepareChristmasGift()
        {
            if (christmasPreparePending) return;
            christmasPreparePending = true;
            try { await Task.Run(() => ChristmasDraw.Prepare(IsV3Smoke)); }
            finally { christmasPreparePending = false; }
        }

        private async void DrawChristmasGift(string gift)
        {
            if (christmasDrawPending) return;
            christmasDrawPending = true;
            try { await SendChristmasReplyAsync(() => ChristmasDraw.Request(IsV3Smoke, gift)); }
            finally { christmasDrawPending = false; }
        }

        private async void LookupChristmasGift()
        {
            if (christmasLookupPending) return;
            christmasLookupPending = true;
            try { await SendChristmasReplyAsync(() => ChristmasDraw.Lookup(IsV3Smoke)); }
            finally { christmasLookupPending = false; }
        }

        private async Task SendChristmasReplyAsync(Func<Dictionary<string, object>> request)
        {
            try
            {
                var reply = await Task.Run(request);
                if (browser.CoreWebView2 != null && browser.Source != null && browser.Source.Scheme == "https" &&
                    browser.Source.Host == "app-v3.tac9.local" && browser.Source.IsDefaultPort)
                    browser.CoreWebView2.PostWebMessageAsJson(json.Serialize(reply));
            }
            catch (InvalidOperationException) { /* The window may have closed while the request was pending. */ }
        }

        private static object RecognizeMw4Screenshot(string path, int monitorSeconds)
        {
            bool monitor = monitorSeconds != 0;
            if (monitor && monitorSeconds != 40 && monitorSeconds != 60 && monitorSeconds != 300)
                throw new ArgumentOutOfRangeException("monitorSeconds");
            var start = new ProcessStartInfo {
                FileName = Path.Combine(Environment.SystemDirectory, @"WindowsPowerShell\v1.0\powershell.exe"),
                Arguments = "-NoLogo -NoProfile -NonInteractive -Command \"& ([ScriptBlock]::Create([Console]::In.ReadToEnd()))\"",
                UseShellExecute = false, CreateNoWindow = true, RedirectStandardInput = true,
                RedirectStandardOutput = true, RedirectStandardError = true
            };
            // The child receives only these compiled-in commands. No user text is interpolated.
            start.EnvironmentVariables["TAC9_MW4_SELECTED_FILE"] = path ?? "";
            start.EnvironmentVariables["TAC9_MW4_HUD_SECONDS"] = monitorSeconds.ToString(CultureInfo.InvariantCulture);
            using (var suite = Process.GetCurrentProcess())
                start.EnvironmentVariables["TAC9_MW4_SUITE_PID"] = suite.Id.ToString(CultureInfo.InvariantCulture);
            using (var script = Assembly.GetExecutingAssembly().GetManifestResourceStream("TaC9.Mw4Screenshot.ps1"))
            using (var reader = new StreamReader(script, Encoding.UTF8))
            using (var child = Process.Start(start))
            {
                var output = child.StandardOutput.ReadToEndAsync();
                var error = child.StandardError.ReadToEndAsync();
                child.StandardInput.WriteLine("$ErrorActionPreference='Stop'");
                child.StandardInput.WriteLine(reader.ReadToEnd());
                string operation = monitor ? "Watch-TaC9Mw4Hud -DurationSeconds $env:TAC9_MW4_HUD_SECONDS" : "Read-TaC9Mw4Screenshot -Path $env:TAC9_MW4_SELECTED_FILE";
                child.StandardInput.WriteLine("try { " + operation + " | ConvertTo-Json -Depth 4 -Compress } catch { exit 1 }");
                child.StandardInput.Close();
                if (!child.WaitForExit(monitor ? (monitorSeconds + 25) * 1000 : 30000))
                {
                    try { child.Kill(); } catch { }
                    throw new TimeoutException();
                }
                Task.WaitAll(output, error);
                int maximumLength = monitor ? 1024 + (monitorSeconds / 4) * 160 : 4096;
                if (child.ExitCode != 0 || output.Result.Length > maximumLength) throw new InvalidDataException();
                return new JavaScriptSerializer().Deserialize<Dictionary<string, object>>(output.Result);
            }
        }

        private async void BeginStartupPreparation()
        {
            Send(new Dictionary<string, object>
            {
                { "type", "mode" },
                { "startupRiskRequired", true },
                { "repairMode", repairMode },
                { "standalone", mode.Standalone },
                { "version", DisplayVersion },
                { "runtimeVersion", RuntimeVersion },
                { "view", mode.View },
                { "buildId", Environment.GetEnvironmentVariable("TAC9_BUILD_ID", EnvironmentVariableTarget.Process) ?? string.Empty },
                { "ownership", "verified" },
                { "sensorIntervalMs", cpuTelemetryIntervalMilliseconds }
            });
            SendBoot(9, "Protected runtime", "Validating premium resources and TaC9 engines...", false);

            await DetectStartupHardwareAsync();

            bool smoke = arguments.Any(value => string.Equals(value, "--ui-smoke", StringComparison.OrdinalIgnoreCase));
            bool startupLicenseValid = true;
            if (!smoke)
            {
#if !TAC9_LOCAL_TEST
                startupUpdateCheck = RunSplashUpdateCheckAsync();
                await startupUpdateCheck;
                if (closingForUpdate) return;
#endif
                if (RequiresSuiteLicense) startupLicenseValid = await CheckStartupLicenseAsync(false);
            }
            SendBoot(70, "Local tool verification", "Bundled DDU, NVCleanstall, ISLC, Profile Inspector, and private engines are ready.", false);

            SendBoot(97, "Workspace cache", "All premium workspaces, wordmarks, reports, and action routes are ready.", false);
            if (smoke && arguments.Contains("--honey-delay-smoke")) await Task.Delay(14000);
            SendBoot(100, "System ready", "System scan complete. Opening TaC9...", true);
            startupPreparationComplete = true;
#if !TAC9_LOCAL_TEST
            if (!smoke) StartUpdateRecoveryLoop();
#endif
            PromptForCpuSensorsOnHealthEntry();
            if (!smoke && !startupLicenseValid)
            {
                SendLicense(
                    "missing",
                    "Dashboard, individual tweaks, Windows Settings, Startup Manager and Cleanup are available. A license unlocks the premium tools.",
                    null,
                    false);
            }

            if (!smoke && string.IsNullOrWhiteSpace(mode.RedirectAction))
            {
                StartStartupSystemRescan();
            }

            if (!string.IsNullOrWhiteSpace(mode.RedirectAction) && !smoke && startupLicenseValid)
            {
                await Task.Delay(900);
                int exit = await RunMappedOperationAsync(mode.RedirectAction, null, false);
                if (exit == 0) Close();
            }

            if (smoke)
            {
                if (arguments.Contains("--update-recovery-smoke"))
                    SendUpdateStatus("warning", "The update server could not be reached. TaC9 will retry automatically when no operation is running.", false);
                await RunV3SmokeAsync();
            }
        }

        private async Task DetectStartupHardwareAsync()
        {
            bool simulateStall = arguments.Any(value => string.Equals(value, "--startup-hardware-stall-smoke", StringComparison.OrdinalIgnoreCase));
            Task<HardwareInfo> scan = Task.Run(() =>
            {
                if (simulateStall) Thread.Sleep(30000);
                return HardwareInfo.Detect();
            });
            DateTime deadline = DateTime.UtcNow.AddMilliseconds(3200);
            double progress = 12;
            while (!scan.IsCompleted && DateTime.UtcNow < deadline)
            {
                SendBoot(progress, "Hardware discovery", "Reading processor, graphics, memory, firmware, and Windows details...", false);
                TimeSpan remaining = deadline - DateTime.UtcNow;
                int waitMilliseconds = (int)Math.Max(1, Math.Min(550, remaining.TotalMilliseconds));
                await Task.WhenAny(scan, Task.Delay(waitMilliseconds));
                progress = Math.Min(24, progress + 2);
            }

            HardwareInfo hardware = null;
            if (scan.IsCompleted)
            {
                try { hardware = await scan; } catch { hardware = null; }
            }

            if (hardware == null)
            {
                hardware = LoadCachedHardwareSnapshot() ?? HardwareInfo.DetectBasic();
                SendBoot(26, "Hardware discovery", "The workspace is opening from the recent hardware snapshot while Windows finishes the live scan.", false);
                ObserveLateHardwareScan(scan);
            }
            else
            {
                SaveHardwareSnapshot(hardware);
                SendBoot(26, "Hardware discovery", "Processor, graphics, motherboard, memory, BIOS, and Windows build detected.", false);
            }

            detectedHardware = hardware;
            Send(new Dictionary<string, object> { { "type", "hardware" }, { "data", hardware.ToDictionary() } });
        }

        private async void ObserveLateHardwareScan(Task<HardwareInfo> scan)
        {
            try
            {
                HardwareInfo refreshed = await scan;
                if (refreshed == null || closingForUpdate || !IsLoaded) return;
                detectedHardware = refreshed;
                SaveHardwareSnapshot(refreshed);
                Send(new Dictionary<string, object> { { "type", "hardware" }, { "data", refreshed.ToDictionary() } });
            }
            catch { }
        }

        private string HardwareSnapshotPath()
        {
            return Path.Combine(
                Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
                "TaC9", "V2", "Cache", "hardware-v2.json");
        }

        private HardwareInfo LoadCachedHardwareSnapshot()
        {
            try
            {
                string path = HardwareSnapshotPath();
                if (!File.Exists(path)) return null;
                Dictionary<string, string> data = json.Deserialize<Dictionary<string, string>>(File.ReadAllText(path, Encoding.UTF8));
                string cachedMachine;
                string currentMachine = CurrentMachineCacheId();
                if (data == null || !data.TryGetValue("cacheMachineId", out cachedMachine) ||
                    string.IsNullOrWhiteSpace(currentMachine) ||
                    !string.Equals(cachedMachine, currentMachine, StringComparison.OrdinalIgnoreCase)) return null;
                data.Remove("cacheMachineId");
                return HardwareInfo.FromDictionary(data);
            }
            catch { return null; }
        }

        private void SaveHardwareSnapshot(HardwareInfo hardware)
        {
            if (hardware == null) return;
            try
            {
                string path = HardwareSnapshotPath();
                Directory.CreateDirectory(Path.GetDirectoryName(path));
                Dictionary<string, string> data = hardware.ToDictionary();
                data["cacheMachineId"] = CurrentMachineCacheId();
                File.WriteAllText(path, json.Serialize(data), new UTF8Encoding(false));
            }
            catch { }
        }

        private static string CurrentMachineCacheId()
        {
            try
            {
                using (RegistryKey key = Registry.LocalMachine.OpenSubKey(@"SOFTWARE\Microsoft\Cryptography"))
                {
                    return Convert.ToString(key == null ? null : key.GetValue("MachineGuid"), CultureInfo.InvariantCulture).Trim();
                }
            }
            catch { return string.Empty; }
        }

        private async Task<int> RunSplashUpdateCheckAsync()
        {
            if (!updateRecovery.TryBegin(false, DateTime.UtcNow, false)) return 8;
            string attemptId = Guid.NewGuid().ToString("N");
            DateTime startedUtc = DateTime.UtcNow;
            SendBoot(38, "Checking for updates", "Checking the signed Suite release. Nothing will install automatically.", false);
            string progressFile = Path.Combine(Path.GetTempPath(), "TaC9_Update_" + Guid.NewGuid().ToString("N") + ".progress");
            int exitCode = await RunGatewayAsync(new[] { "premium-update-auto", "update-attempt-id", attemptId, "progress-file", progressFile }, delegate(int percent, string stage, string detail)
            {
                double mapped = 38 + (Math.Max(0, Math.Min(100, percent)) * 0.24);
                SendBoot(mapped, "Checking for updates", string.IsNullOrWhiteSpace(detail) ? stage : detail, false);
            });
            TryDelete(progressFile);
            CompleteUpdateAttempt(exitCode, attemptId, startedUtc);
            if (exitCode == SuiteUpdateOffer.Available)
            {
                SendBoot(62, "Update available", "Select Check for updates to review the new version.", false);
            }
            else if (exitCode == 0)
            {
                SendBoot(62, "Update check complete", "The Suite is up to date.", false);
            }
            else
            {
                SendBoot(62, "Update check incomplete", "Opening the local suite. Update recovery remains visible in the workspace.", false);
            }
            return exitCode;
        }

        private void SendUpdateStatus(string state, string message, bool busy)
        {
            Send(new Dictionary<string, object> { { "type", "updateStatus" }, { "state", state }, { "message", message }, { "busy", busy } });
        }

        private Dictionary<string, object> ReadUpdateReceipt()
        {
            try
            {
                string path = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "TaC9", "Logs", "LastUpdateCheck.json");
                var file = new FileInfo(path);
                if (file.Exists && file.Length <= 65536 && (file.Attributes & FileAttributes.ReparsePoint) == 0)
                    return json.DeserializeObject(File.ReadAllText(path, Encoding.UTF8)) as Dictionary<string, object>;
            }
            catch { }
            return null;
        }

        private void CompleteUpdateAttempt(int exitCode, string attemptId, DateTime startedUtc, string trigger = "startup")
        {
            bool installing = trigger == "manual" && exitCode == SuiteUpdateOffer.HandedOff;
            if (exitCode == 0 || installing)
            {
                updateRecovery.Complete(true, false, DateTime.UtcNow);
                SendUpdateStatus(installing ? "installing" : "current", installing ? "The verified update is ready. TaC9 is restarting." : string.Empty, installing);
                return;
            }
            var receipt = ReadUpdateReceipt();
            if (exitCode == SuiteUpdateOffer.Available)
            {
                var offer = SuiteUpdateOffer.Read(receipt, trigger, attemptId, RuntimeVersion, startedUtc, DateTime.UtcNow);
                updateRecovery.Complete(offer != null, false, DateTime.UtcNow);
                SendUpdateStatus("warning", offer == null ? "The update offer could not be verified. Check again."
                    : "TaC9 " + offer.VersionText + " is available. Select Check for updates to review it. Nothing has been installed.", false);
                return;
            }
            string message = "TaC9 could not finish checking for updates.";
            bool retryable = exitCode == 7;
            try
            {
                if (UpdateRecoveryPolicy.IsFreshReceipt(receipt, attemptId, RuntimeVersion, startedUtc, DateTime.UtcNow))
                {
                    message = FirstNonEmpty(DictionaryString(receipt, "message"), message);
                    retryable = DictionaryBoolean(receipt, "retryable");
                }
                else retryable = true; // A missing receipt is not evidence that this attempt succeeded.
            }
            catch { retryable = true; }
            updateRecovery.Complete(false, retryable, DateTime.UtcNow);
            message += updateRecovery.RetryAtUtc.HasValue
                ? " TaC9 will retry automatically when no operation is running."
                : " Use Check for updates to retry, or Download latest to open the current installer.";
            SendUpdateStatus("warning", message, false);
            if (startupPreparationComplete) StartUpdateRecoveryLoop();
        }

        private async void StartUpdateRecoveryLoop()
        {
            if (updateRecoveryLoopRunning || !updateRecovery.RetryAtUtc.HasValue) return;
            updateRecoveryLoopRunning = true;
            try
            {
                while (IsLoaded && !closingForUpdate && updateRecovery.RetryAtUtc.HasValue)
                {
                    await Task.Delay(1000);
                    if (!IsLoaded || closingForUpdate) break;
                    bool busy = !startupPreparationComplete || sensorSupportBusy || activeMaintenanceOperations > 0 || activeGatewayOperations > 0;
                    if (!updateRecovery.TryBegin(true, DateTime.UtcNow, busy)) continue;
                    activeMaintenanceOperations++;
                    string attemptId = Guid.NewGuid().ToString("N");
                    DateTime startedUtc = DateTime.UtcNow;
                    string progressFile = Path.Combine(Path.GetTempPath(), "TaC9_Retry_Update_" + attemptId + ".progress");
                    int exitCode = 7;
                    try
                    {
                        SendUpdateStatus("checking", "Checking for updates again. Nothing will install automatically.", true);
                        exitCode = await RunGatewayAsync(new[] { "premium-update-auto", "update-attempt-id", attemptId, "progress-file", progressFile }, delegate(int percent, string stage, string detail)
                        {
                            SendUpdateStatus("checking", FirstNonEmpty(detail, stage, "Checking for updates..."), true);
                        });
                    }
                    catch (Exception exception) { WriteGatewayLaunchFailure(exception, true); }
                    finally { activeMaintenanceOperations--; TryDelete(progressFile); }
                    CompleteUpdateAttempt(exitCode, attemptId, startedUtc);
                }
            }
            finally { updateRecoveryLoopRunning = false; }
        }

        private async Task<bool> CheckStartupLicenseAsync(bool openOnFailure = true)
        {
            string[] apps = StartupLicenseApps();
            if (apps.Length == 0) return true;

            if (!HasSavedLicenseRecord())
            {
                SendLicense(
                    "missing",
                    "No saved TaC9 license was detected. Enter or request a license to unlock protected tools.",
                    null,
                    openOnFailure);
                return false;
            }

            SendBoot(66, "License session", "Confirming TaC9 access once for every protected workspace...", false);
            Task<bool>[] checks = apps.Select(PrimeStartupLicenseAppAsync).ToArray();
            bool[] results = await Task.WhenAll(checks);
            bool valid = results.All(result => result);
            SendLicense(
                valid ? "saved" : "missing",
                valid
                    ? "TaC9 access was confirmed once at startup for every protected workspace."
                    : "The saved license could not unlock every protected workspace. Review the license, then restart TaC9.",
                null,
                !valid && openOnFailure);
            return valid;
        }

        private async Task<bool> PrimeStartupLicenseAppAsync(string app)
        {
            string resultFile = Path.Combine(Path.GetTempPath(), "TaC9_Startup_License_" + app + "_" + Guid.NewGuid().ToString("N") + ".txt");
            try
            {
                int exit = await RunGatewayAsync(new[] { "premium-license-check", "license-app", app, "result-file", resultFile }, null);
                string state = exit == 0 && File.Exists(resultFile) ? File.ReadAllText(resultFile).Trim() : "MISSING";
                return exit == 0 && string.Equals(state, "VALID", StringComparison.OrdinalIgnoreCase);
            }
            finally
            {
                TryDelete(resultFile);
            }
        }

        private bool HasSavedLicenseRecord()
        {
            string[] paths = new[]
            {
                Path.Combine(
                    Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
                    "TaC9", "License", "license.tac9"),
                Path.Combine(
                    Environment.GetFolderPath(Environment.SpecialFolder.DesktopDirectory),
                    "TaC-_-9s Opti Folder", "License", "license.tac9")
            };
            foreach (string path in paths.Distinct(StringComparer.OrdinalIgnoreCase))
            {
                try
                {
                    if (!File.Exists(path)) continue;
                    FileInfo info = new FileInfo(path);
                    if (info.Length <= 0 || info.Length > 65536) continue;
                    Dictionary<string, object> record = json.DeserializeObject(File.ReadAllText(path, Encoding.UTF8)) as Dictionary<string, object>;
                    if (record == null) continue;
                    object protectedKey;
                    object legacyKey;
                    bool hasProtectedKey = record.TryGetValue("protected_key", out protectedKey) && !string.IsNullOrWhiteSpace(Convert.ToString(protectedKey, CultureInfo.InvariantCulture));
                    bool hasLegacyKey = record.TryGetValue("license_key", out legacyKey) && !string.IsNullOrWhiteSpace(Convert.ToString(legacyKey, CultureInfo.InvariantCulture));
                    if (hasProtectedKey || hasLegacyKey) return true;
                }
                catch { }
            }
            return false;
        }

        private string[] StartupLicenseApps()
        {
            if (string.Equals(mode.View, "installer", StringComparison.OrdinalIgnoreCase) ||
                string.Equals(mode.View, "socials", StringComparison.OrdinalIgnoreCase)) return new string[0];
            if (!mode.Standalone) return new[] { "windows", "gpu_debloat", "islc" };
            if (string.Equals(mode.View, "gpu", StringComparison.OrdinalIgnoreCase)) return new[] { "gpu_debloat" };
            if (string.Equals(mode.View, "islc", StringComparison.OrdinalIgnoreCase)) return new[] { "islc" };
            return new[] { "windows" };
        }

        private async void BeginOperation(string key, object payload)
        {
            if (string.IsNullOrWhiteSpace(key)) return;
            if (key == "openSystemProtection" || key == "openSystemRestore")
            {
                if (!startupRiskAccepted || activeMaintenanceOperations > 0 || closingForUpdate || updateRecovery.InProgress)
                {
                    SendEngineResult("operationResult", key, false, !startupRiskAccepted ? StartupRiskMessage : "Wait for the current operation to finish before opening recovery tools.", null, 4);
                    return;
                }
                string utility = key == "openSystemProtection" ? "SystemPropertiesProtection.exe" : "rstrui.exe";
                string label = key == "openSystemProtection" ? "System Protection" : "System Restore";
                try
                {
                    string tool = Path.Combine(Environment.SystemDirectory, utility);
                    if (!File.Exists(tool)) throw new FileNotFoundException();
                    using (Process process = Process.Start(new ProcessStartInfo(tool) { UseShellExecute = true })) { }
                    SendEngineResult("operationResult", key, true, label + " opened. Follow the steps in Windows.", null, 0);
                }
                catch (Exception) { SendEngineResult("operationResult", key, false, label + " could not open. Check that this tool is available in your Windows installation.", null, 12); }
                return;
            }
            if (key == "openTaskManager")
            {
                if (!startupRiskAccepted)
                {
                    SendEngineResult("operationResult", key, false, StartupRiskMessage, null, 4);
                    return;
                }
                try
                {
                    using (Process process = Process.Start(new ProcessStartInfo(Path.Combine(Environment.SystemDirectory, "Taskmgr.exe")) { UseShellExecute = true })) { }
                    SendEngineResult("operationResult", key, true, "Windows Task Manager opened.", null, 0);
                }
                catch (Exception exception) { SendEngineResult("operationResult", key, false, exception.Message, null, 12); }
                return;
            }
            await RunMappedOperationAsync(key, payload, true);
        }

        private Task<Dictionary<string, object>> dashboardRead;
        private long preferenceInventorySequence;

        private static bool IsStartupRead(OperationRoute route)
        {
            // ResolveQuery also maps changes to the App Updater exclusion list.
            return route.Action == "query" || (route.Action ?? "").StartsWith("query-", StringComparison.Ordinal)
                || (route.Target == "appupdater" && route.Action == "scan");
        }

        private async void BeginQuery(string key, object payload)
        {
            if (string.IsNullOrWhiteSpace(key)) return;
            if (key == "dashboardSnapshot")
            {
                try
                {
                    if (dashboardRead == null || dashboardRead.IsCompleted)
                        dashboardRead = Task.Run(() => PremiumDashboardSnapshot.Collect());
                    var snapshot = await dashboardRead;
                    SendEngineResult("query", key, true, "Dashboard updated.", snapshot, 0);
                }
                catch (Exception exception) { SendEngineResult("query", key, false, exception.Message, null, 12); }
                return;
            }
            if (string.Equals(key, "healthSnapshot", StringComparison.OrdinalIgnoreCase))
            {
                await RunHealthQueryAsync(key, payload, false);
                return;
            }
            if (string.Equals(key, "healthScan", StringComparison.OrdinalIgnoreCase))
            {
                await RunHealthQueryAsync(key, payload, true);
                return;
            }
            // GPU readiness comes from the current hardware and previous-driver
            // record. Saved installation state is not used by the native shell.
            if (string.Equals(key, "islcState", StringComparison.OrdinalIgnoreCase) && TrySendIslcState()) return;
            OperationRoute route = OperationRoute.ResolveQuery(key);
            if (route == null)
            {
                SendEngineResult("query", key, false, "The requested premium data source is not mapped.", null, 4);
                return;
            }
            if (!startupRiskAccepted && !IsStartupRead(route))
            {
                SendEngineResult("query", key, false, StartupRiskMessage, payload, 4);
                return;
            }

            if (string.Equals(route.Target, "appupdater", StringComparison.Ordinal) &&
                (activeMaintenanceOperations > 0 || closingForUpdate || updateRecovery.InProgress))
            {
                SendEngineResult("query", key, false, "Wait for the current operation to finish, then scan again.", payload, 8);
                return;
            }

            if (string.Equals(key, "windowsCatalog", StringComparison.OrdinalIgnoreCase))
            {
                TimeSpan cacheAge;
                if (TrySendWindowsCatalogCache(out cacheAge))
                {
                    if (cacheAge > TimeSpan.FromMinutes(5)) StartWindowsCatalogWarmup();
                    return;
                }

                Task<int> activeWarmup = windowsCatalogWarmup;
                if (activeWarmup != null && !activeWarmup.IsCompleted)
                {
                    await activeWarmup;
                    if (TrySendWindowsCatalogCache(out cacheAge)) return;
                }
            }
            if (string.Equals(key, "debloatApps", StringComparison.OrdinalIgnoreCase))
            {
                bool includeOther = PayloadBoolean(payload, "includeOther", false);
                bool includeProtected = PayloadBoolean(payload, "includeProtected", !includeOther);
                TimeSpan cacheAge;
                if (TrySendDebloatCatalogCache(includeOther, includeProtected, out cacheAge))
                {
                    if (!includeOther && cacheAge > TimeSpan.FromMinutes(3)) StartDebloatRecommendedWarmup(true);
                    return;
                }

                Task<int> activeWarmup = debloatRecommendedWarmup;
                if (!includeOther && activeWarmup != null && !activeWarmup.IsCompleted)
                {
                    await activeWarmup;
                    if (TrySendDebloatCatalogCache(false, includeProtected, out cacheAge)) return;
                }
            }
            if (key == "windowsPreferences")
            {
                long sequence = ++preferenceInventorySequence;
                if (updateRecovery.InProgress)
                {
                    Func<bool> current = () => sequence == preferenceInventorySequence && IsLoaded && !closingForUpdate;
                    bool ready = await updateRecovery.WaitForPreferenceReadAsync(current, TimeSpan.FromSeconds(60));
                    if (!current()) return;
                    if (!ready)
                    {
                        SendEngineResult("query", key, false, "The Suite is checking for updates. Refresh Windows Settings when the update check finishes.", payload, 8);
                        return;
                    }
                }
            }
            await RunEngineRouteAsync(key, route, payload, false, true);
        }

        private void StartWindowsCatalogWarmup()
        {
            if (windowsCatalogWarmup != null && !windowsCatalogWarmup.IsCompleted) return;
            OperationRoute route = OperationRoute.ResolveQuery("windowsCatalog");
            if (route == null) return;
            windowsCatalogWarmup = RunEngineRouteAsync("windowsCatalog", route, null, false, true, false);
        }

        private void StartStartupSystemRescan()
        {
            if (startupSystemRescan != null && !startupSystemRescan.IsCompleted) return;
            startupSystemRescan = RunStartupSystemRescanAsync();
        }

        private async Task RunStartupSystemRescanAsync()
        {
            await Task.Delay(350);
            StartWindowsCatalogWarmup();
            StartDebloatRecommendedWarmup(true);
            await Task.WhenAll(
                CompleteStartupWarmupAsync(windowsCatalogWarmup, "windowsCatalog"),
                CompleteStartupWarmupAsync(debloatRecommendedWarmup, "debloatApps"));
        }

        private async Task CompleteStartupWarmupAsync(Task<int> warmup, string key)
        {
            if (warmup != null)
            {
                try { await warmup; } catch { }
            }
            Send(new Dictionary<string, object> { { "type", "cacheRefresh" }, { "key", key } });
        }

        private bool TrySendWindowsCatalogCache(out TimeSpan age)
        {
            age = TimeSpan.MaxValue;
            try
            {
                string path = Path.Combine(
                    Environment.GetFolderPath(Environment.SpecialFolder.CommonApplicationData),
                    "TaC9", "Cache", "windows-catalog-standalone-cleanup-v2.json");
                if (!File.Exists(path)) return false;

                age = DateTime.UtcNow - File.GetLastWriteTimeUtc(path);
                if (age < TimeSpan.Zero) age = TimeSpan.Zero;
                if (age > TimeSpan.FromHours(24)) return false;

                object[] rows = json.DeserializeObject(File.ReadAllText(path, Encoding.UTF8)) as object[];
                if (rows == null || rows.Length == 0) return false;

                SendEngineResult(
                    "query",
                    "windowsCatalog",
                    true,
                    age <= TimeSpan.FromMinutes(5)
                        ? "Windows controls loaded from the recent verified system scan."
                        : "Windows controls loaded immediately while the verified system scan refreshes in the background.",
                    rows,
                    0);
                return true;
            }
            catch
            {
                return false;
            }
        }

        private void StartDebloatRecommendedWarmup(bool force = false)
        {
            if (debloatRecommendedWarmup != null && !debloatRecommendedWarmup.IsCompleted) return;
            TimeSpan age;
            if (!force && TrySendDebloatCatalogCache(false, true, out age) && age <= TimeSpan.FromMinutes(3)) return;
            OperationRoute route = OperationRoute.ResolveQuery("debloatApps");
            if (route == null) return;
            Dictionary<string, object> payload = new Dictionary<string, object>
            {
                { "includeOther", false },
                { "includeProtected", true }
            };
            debloatRecommendedWarmup = RunEngineRouteAsync("debloatApps", route, payload, false, true, false);
        }

        private bool TrySendDebloatCatalogCache(bool includeOther, bool includeProtected, out TimeSpan age)
        {
            age = TimeSpan.MaxValue;
            try
            {
                string name = includeOther
                    ? (includeProtected ? "debloat-protected-v3.json" : "debloat-other-v3.json")
                    : "debloat-recommended-v3.json";
                string path = Path.Combine(
                    Environment.GetFolderPath(Environment.SpecialFolder.CommonApplicationData),
                    "TaC9", "Cache", name);
                if (!File.Exists(path)) return false;

                age = DateTime.UtcNow - File.GetLastWriteTimeUtc(path);
                if (age < TimeSpan.Zero) age = TimeSpan.Zero;
                if (age > TimeSpan.FromHours(12)) return false;
                object[] rows = json.DeserializeObject(File.ReadAllText(path, Encoding.UTF8)) as object[];
                if (rows == null || rows.Length == 0) return false;

                SendEngineResult(
                    "query",
                    "debloatApps",
                    true,
                    age <= TimeSpan.FromMinutes(3)
                        ? "Installed applications loaded from the recent verified scan."
                        : "Installed applications loaded immediately while the verified scan refreshes in the background.",
                    rows,
                    0);
                return true;
            }
            catch
            {
                return false;
            }
        }

        private static bool PayloadBoolean(object payload, string key, bool fallback)
        {
            IDictionary<string, object> values = payload as IDictionary<string, object>;
            if (values == null || !values.ContainsKey(key) || values[key] == null) return fallback;
            bool parsed;
            return bool.TryParse(Convert.ToString(values[key], CultureInfo.InvariantCulture), out parsed) ? parsed : fallback;
        }

        private static int PayloadInteger(object payload, string key, int fallback)
        {
            IDictionary<string, object> values = payload as IDictionary<string, object>;
            if (values == null || !values.ContainsKey(key) || values[key] == null) return fallback;
            int parsed;
            return int.TryParse(Convert.ToString(values[key], CultureInfo.InvariantCulture), NumberStyles.Integer, CultureInfo.InvariantCulture, out parsed)
                ? parsed
                : fallback;
        }

        private async Task RunHealthQueryAsync(string key, object payload, bool fullScan)
        {
            int days = Math.Max(1, Math.Min(30, PayloadInteger(payload, "days", 7)));
            try
            {
                Action<int, int, string> progress = null;
                if (fullScan)
                {
                    progress = (percent, stageIndex, message) => Send(new Dictionary<string, object>
                    {
                        { "type", "healthScanProgress" },
                        { "progress", percent },
                        { "stageIndex", stageIndex },
                        { "message", message }
                    });
                }
                Dictionary<string, object> data = await Task.Run(() => HealthSnapshotCollector.Collect(detectedHardware, days, progress));
                var thermalSample = await ReadHealthSensorsAsync();
                HealthSnapshotCollector.MergeGpuThermals(data, thermalSample.Item1);
                data["healthSensors"] = thermalSample.Item2;
                if (IsV3Smoke) File.WriteAllText(Path.Combine(V3SmokeDirectory(), "native-health-snapshot.json"), json.Serialize(data));
                SendEngineResult("query", key, true, fullScan ? "PC health scan complete." : "PC health snapshot loaded.", data, 0);
            }
            catch (Exception exception)
            {
                SendEngineResult("query", key, false, "The PC health source stopped safely: " + exception.Message, null, 5);
            }
        }

        private bool TrySendIslcState()
        {
            try
            {
                Process[] processes = Process.GetProcessesByName("Intelligent standby list cleaner ISLC");
                bool running = processes.Length > 0;
                string executable = string.Empty;
                foreach (Process process in processes)
                {
                    try
                    {
                        if (process.MainModule != null && File.Exists(process.MainModule.FileName))
                        {
                            executable = process.MainModule.FileName;
                            break;
                        }
                    }
                    catch { }
                }

                if (string.IsNullOrWhiteSpace(executable))
                {
                    string desktopExecutable = Path.Combine(
                        Environment.GetFolderPath(Environment.SpecialFolder.DesktopDirectory),
                        "TaC-_-9s Opti Folder", "ISLC", "Intelligent standby list cleaner ISLC.exe");
                    string retainedExecutable = Path.Combine(
                        Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
                        "TaC9", "Tools", "islc", "Current", "Intelligent standby list cleaner ISLC.exe");
                    executable = File.Exists(desktopExecutable) ? desktopExecutable : retainedExecutable;
                }

                string configPath = string.IsNullOrWhiteSpace(executable)
                    ? string.Empty
                    : Path.Combine(Path.GetDirectoryName(executable) ?? string.Empty, "config.json");
                IDictionary<string, object> config = File.Exists(configPath)
                    ? json.DeserializeObject(File.ReadAllText(configPath, Encoding.UTF8)) as IDictionary<string, object>
                    : null;
                bool prepared = File.Exists(executable);
                if (!prepared && config == null && !running) return false;

                string ram = detectedHardware == null ? string.Empty : detectedHardware.MemoryGigabytes;
                string listSize = FirstNonEmpty(DictionaryString(config, "StandbyListValue"), "18000");
                string freeMemory = FirstNonEmpty(DictionaryString(config, "FreeMemoryValue"), "1024");
                string timer = FirstNonEmpty(DictionaryString(config, "WantedResolution"), "0.5000");
                string polling = FirstNonEmpty(DictionaryString(config, "PollingRateSTR"), "1000");
                bool startMinimized = DictionaryBoolean(config, "StartMinimized");
                Dictionary<string, object> data = new Dictionary<string, object>
                {
                    { "ram", ram },
                    { "listSize", listSize },
                    { "freeMemory", freeMemory },
                    { "timer", timer },
                    { "polling", polling },
                    { "prepared", prepared },
                    { "running", running },
                    { "monitoring", running && startMinimized },
                    { "path", executable ?? string.Empty }
                };
                SendEngineResult("query", "islcState", true, "ISLC state loaded from the active verified configuration.", data, 0);
                return true;
            }
            catch
            {
                return false;
            }
        }

        private static object DictionaryValue(IDictionary<string, object> values, string key)
        {
            object value;
            return values != null && values.TryGetValue(key, out value) ? value : null;
        }

        private static string DictionaryString(IDictionary<string, object> values, string key)
        {
            object value = DictionaryValue(values, key);
            return value == null ? string.Empty : Convert.ToString(value, CultureInfo.InvariantCulture);
        }

        private static bool DictionaryBoolean(IDictionary<string, object> values, string key)
        {
            object value = DictionaryValue(values, key);
            bool parsed;
            return value != null && bool.TryParse(Convert.ToString(value, CultureInfo.InvariantCulture), out parsed) && parsed;
        }

        private static string FirstNonEmpty(params string[] values)
        {
            return values.FirstOrDefault(value => !string.IsNullOrWhiteSpace(value)) ?? string.Empty;
        }

        // Use the host's detection result, never a mode supplied by the page.
        private static bool AllowsServicing(string detected, string action, IDictionary<string, object> payload)
        {
            if (detected == "standard") return true;
            bool repair = action == "repair-full" || action == "dism" || action == "sfc";
            bool deep = action == "cleanup-selected" && object.Equals(DictionaryValue(payload, "confirmDeepCleanup"), true);
            if (!repair && !deep) return true;
            return object.Equals(DictionaryValue(payload, "confirmCustomServicing"), true);
        }

        private async Task<int> RunMappedOperationAsync(string key, object payload, bool reportToUi)
        {
            bool inline = IsInlineWindowsSetting(key);
            if (inline) reportToUi = false;
            // Keep Suite self-update available. App installs and every other
            // mapped action, including inline settings and redirects, must wait.
            if (!startupRiskAccepted && key != "update")
            {
                if (reportToUi) SendOperation(0, 0, StartupRiskMessage, true, false, "Confirmation required", StartupRiskMessage);
                SendEngineResult("operationResult", key, false, StartupRiskMessage, payload, 4);
                return 4;
            }
            if (string.Equals(key, "codOpenFolder", StringComparison.Ordinal) || string.Equals(key, "windowsCleanupOpenFolder", StringComparison.Ordinal) || string.Equals(key, "appUpdaterOpenLogs", StringComparison.Ordinal))
                return await RunEngineRouteAsync(key, OperationRoute.Resolve(key), payload, false, false);
            OperationRoute requestedRoute = OperationRoute.Resolve(key);
            if (requestedRoute != null && !AllowsServicing(repairMode, requestedRoute.Action, payload as IDictionary<string, object>))
            {
                const string notice = "Review the custom Windows warning and confirm this operation before continuing.";
                if (reportToUi) SendOperation(0, 0, notice, true, false, "Confirmation required", notice);
                SendEngineResult("operationResult", key, false, notice, null, 4);
                return 4;
            }
            bool personalPreset = key == "windowsApplyPersonal";
            object confirmed = DictionaryValue(payload as IDictionary<string, object>, "confirmRecommendedMaintenance");
            // The first confirmation authorizes Windows settings only. Reject legacy automatic maintenance.
            var answers = payload as IDictionary<string, object>;
            if (personalPreset && (!object.Equals(confirmed, false) ||
                !(DictionaryValue(answers, "xboxCompatible") is bool) || !(DictionaryValue(answers, "valorant") is bool) ||
                !object.Equals(DictionaryValue(answers, "windowsVirtualizationOff"), object.Equals(DictionaryValue(answers, "valorant"), false)) ||
                !(object.Equals(DictionaryValue(answers, "windowsSearch"), "Enable") || object.Equals(DictionaryValue(answers, "windowsSearch"), "Disable"))))
            {
                const string message = "Reopen Personal Settings and review the updated preset before applying it.";
                if (reportToUi) SendOperation(0, 0, message, true, false, "Confirmation required", message);
                SendEngineResult("operationResult", key, false, message, null, 4);
                return 4;
            }
            bool update = requestedRoute != null && requestedRoute.Update;
            bool appUpdater = requestedRoute != null && string.Equals(requestedRoute.Target, "appupdater", StringComparison.Ordinal);
#if TAC9_LOCAL_TEST
            if (update)
            {
                if (reportToUi) SendOperation(100, 0, "This local test build keeps its test features. Use the installed release for public updates.", true, true, "Local test build", "Public updates are paused for this test EXE.");
                return 0;
            }
#endif
            if (mw4NatBusy || sensorSupportBusy || closingForUpdate || updateRecovery.InProgress || activeAppUpdaterOperations > 0 || changingInlineSetting ||
                applyingPersonalPreset || ((personalPreset || appUpdater || inline) && activeMaintenanceOperations > 0) || (appUpdater && activeGatewayOperations > 0) ||
                (update && !updateRecovery.TryBegin(false, DateTime.UtcNow, activeMaintenanceOperations > 0 || activeGatewayOperations > 0)))
            {
                if (reportToUi) SendOperation(0, 0, "Wait for the current operation or update to finish, then try again.", true, false, "Operation not started", "No maintenance action was started.");
                if (appUpdater || inline) SendEngineResult("operationResult", key, false, "Wait for the current operation or update to finish, then try again.", payload, 8);
                return 8;
            }
            activeMaintenanceOperations++;
            if (personalPreset) applyingPersonalPreset = true;
            if (appUpdater) activeAppUpdaterOperations++;
            if (inline) changingInlineSetting = true;
            try { return await RunMappedOperationCoreAsync(key, payload, reportToUi); }
            finally
            {
                if (inline) changingInlineSetting = false;
                if (personalPreset) applyingPersonalPreset = false;
                if (appUpdater) activeAppUpdaterOperations--;
                activeMaintenanceOperations--;
                PromptForCpuSensorsOnHealthEntry();
            }
        }

        private static bool IsNvidiaDriverOnly(string key, object payload)
        {
            return key == "gpuChoose" &&
                object.Equals(DictionaryValue(payload as IDictionary<string, object>, "nvidiaUpdate"), "617.42-driver-only");
        }

        private async Task<int> RunMappedOperationCoreAsync(string key, object payload, bool reportToUi)
        {
            OperationRoute route = OperationRoute.Resolve(key);
            if (route == null)
            {
                if (reportToUi) SendOperation(100, 4, "Unknown TaC9 action.", true, false, "Action unavailable", "The requested action is not mapped in this build.");
                return 4;
            }

            if (!string.IsNullOrWhiteSpace(route.Url))
            {
                bool opened = OpenAllowedUrl(route.Url);
                if (reportToUi) SendOperation(100, 4, opened ? "Official destination opened in the default browser." : "The destination was refused by URL policy.", true, opened, route.DisplayName, opened ? "The verified TaC9 destination was opened." : "The URL did not pass the native allowlist.");
                return opened ? 0 : 5;
            }

            if (reportToUi) SendOperation(8, 0, "Native request received.", false, true,
                IsNvidiaDriverOnly(key, payload) ? "Install NVIDIA driver 617.42" : route.DisplayName, "Checking the selected tool and its runtime files.");
            await Task.Delay(120);
            if (reportToUi) SendOperation(34, 1, !RequiresSuiteLicense || route.Free ? "Preparing the selected tool." : "Using the TaC9 access session already confirmed when the suite opened.", false, true, null, null);

            if (route.Update)
            {
                // Only a user-initiated second request can install an update.
                // Never carry approval across a retry, a new offer or a restart.
                SuiteUpdateOffer approved = null;
                bool approveTools = false;
                int updateExit = 8;
                for (int pass = 0; pass < 2; pass++)
                {
                    string attemptId = Guid.NewGuid().ToString("N");
                    DateTime startedUtc = DateTime.UtcNow;
                    string progressFile = Path.Combine(Path.GetTempPath(), "TaC9_Manual_Update_" + attemptId + ".progress");
                    var gatewayArguments = new List<string> { "premium-update-manual", "update-attempt-id", attemptId, "progress-file", progressFile };
                    if (approved != null)
                        gatewayArguments.AddRange(new[] { "approved-version", approved.VersionText, "approved-sha256", approved.Sha256 });
                    else if (approveTools)
                        gatewayArguments.AddRange(new[] { "approve-tools", "1" });
                    SendUpdateStatus("checking", pass == 0 ? "Checking for Suite updates..." : "Verifying your selection...", true);
                    try
                    {
                        updateExit = await RunGatewayAsync(gatewayArguments, delegate(int percent, string stage, string detail)
                        {
                            if (reportToUi) SendOperation(percent, Math.Min(4, Math.Max(0, percent / 20)), detail, false, true, stage, null);
                        });
                    }
                    finally { TryDelete(progressFile); }
                    if (updateExit == SuiteUpdateOffer.HandedOff && approved == null) updateExit = 8;
                    if (pass == 0 && startupRiskAccepted && IsLoaded && !closingForUpdate && reportToUi && !IsV3Smoke)
                    {
                        var receipt = ReadUpdateReceipt();
                        if (updateExit == SuiteUpdateOffer.Available)
                        {
                            var offer = SuiteUpdateOffer.Read(receipt, "manual", attemptId, RuntimeVersion, startedUtc, DateTime.UtcNow);
                            if (offer == null) updateExit = 8;
                            else if (MessageBox.Show(this, "Download and install TaC9 " + offer.VersionText + "?\r\n\r\n" +
                                "The Suite will restart after the signed update is verified. Choose No to keep this version.",
                                "Install Suite update?", MessageBoxButton.YesNo, MessageBoxImage.Question, MessageBoxResult.No) == MessageBoxResult.Yes)
                            {
                                approved = offer;
                                continue;
                            }
                        }
                        else if (updateExit == 0 && UpdateRecoveryPolicy.IsFreshReceipt(receipt, attemptId, RuntimeVersion, startedUtc, DateTime.UtcNow)
                            && DictionaryString(receipt, "trigger") == "manual"
                            && (DictionaryString(receipt, "outcome") == "current" || DictionaryString(receipt, "outcome") == "ahead-of-channel")
                            && MessageBox.Show(this, "The Suite is up to date. Also check for and install verified updates to DDU, NVCleanstall, ISLC and NVIDIA Profile Inspector?\r\n\r\n" +
                                "Choose No to keep your current tools.", "Update bundled tools?", MessageBoxButton.YesNo, MessageBoxImage.Question, MessageBoxResult.No) == MessageBoxResult.Yes)
                        {
                            approveTools = true;
                            continue;
                        }
                    }
                    CompleteUpdateAttempt(updateExit, attemptId, startedUtc, "manual");
                    break;
                }
                if (updateExit == SuiteUpdateOffer.HandedOff)
                {
                    closingForUpdate = true;
                    if (reportToUi) SendOperation(100, 4, "Verified update handed to the rollback-safe installer. TaC9 is restarting.", true, true, "Restarting TaC9", "The current process will close after the updater takes ownership.");
                    await Task.Delay(650);
                    Close();
                    return updateExit;
                }
                bool checkedOk = updateExit == 0 || updateExit == SuiteUpdateOffer.Available;
                string summary = updateExit == SuiteUpdateOffer.Available ? "Update available. Nothing was installed."
                    : updateExit != 0 ? "Could not complete the update. Review the notice and check again."
                    : approveTools ? "Suite and tool checks finished." : "The Suite is up to date. Bundled tools were left unchanged.";
                if (reportToUi) SendOperation(100, 4, summary, true, checkedOk, checkedOk ? "Update check complete" : "Update check warning", null);
                return updateExit;
            }

            return await RunEngineRouteAsync(key, route, payload, reportToUi, false);
        }

        private static bool IsIndividualTweakAction(string key)
        {
            return key == "windowsApplyPersonalTweak" || key == "windowsResetPersonalTweak" || key == "windowsUndoPersonalTweak";
        }

        private static bool IsInlineWindowsSetting(string key)
        {
            return IsIndividualTweakAction(key) || IsGamingNetworkChange(key) || key == "windowsSetPreference"
                || key == "windowsSetStartupApp" || key == "windowsSetScheduledTask";
        }

        private static bool IsGamingNetworkChange(string key)
        {
            return key == "windowsLaunchMw4" || key == "windowsApplyNicGaming" || key == "windowsRestoreNicGaming"
                || key == "windowsResetNicTeredo" || key == "windowsRestoreNicTeredo";
        }

        private async Task<int> RunEngineRouteAsync(string key, OperationRoute route, object payload, bool reportToUi, bool query, bool broadcastQuery = true)
        {
            string requestFile = Path.Combine(Path.GetTempPath(), "TaC9_Request_" + Guid.NewGuid().ToString("N") + ".json");
            string resultFile = Path.Combine(Path.GetTempPath(), "TaC9_Result_" + Guid.NewGuid().ToString("N") + ".json");
            string progressFile = Path.Combine(Path.GetTempPath(), "TaC9_Progress_" + Guid.NewGuid().ToString("N") + ".progress");
            AppUpdaterForegroundMonitor installerForeground = null;
            bool entryCatalog = key == "windowsPersonalTweaks" || key == "windowsStartupApps" || key == "windowsScheduledTasks" || key == "windowsPreferences"
                || key == "windowsNicGaming" || key == "windowsNicConnection" || key == "windowsTestNicConnection";
            entryCatalog = entryCatalog || key == "windowsNicGameSession";
            bool entryChange = key == "windowsSetStartupApp" || key == "windowsSetScheduledTask" || key == "windowsSetPreference" || IsGamingNetworkChange(key);
            bool individualTweak = IsIndividualTweakAction(key);
            bool personalPreset = !query && key == "windowsApplyPersonal";
            object requestId = DictionaryValue(payload as IDictionary<string, object>, "requestId");
            bool nvidiaDriverOnly = IsNvidiaDriverOnly(key, payload);
            try
            {
                if (route.Target == "gpu" && route.Action == "auto-select")
                {
                    var fields = payload as IDictionary<string, object>;
                    var driverRequest = fields == null ? new Dictionary<string, object>() : new Dictionary<string, object>(fields);
                    driverRequest["suiteTheme"] = windowTheme;
                    payload = driverRequest;
                }
                File.WriteAllText(requestFile, json.Serialize(payload ?? new Dictionary<string, object>()), new UTF8Encoding(false));
                List<string> gatewayArguments = new List<string>
                {
                    "premium-launch", route.Target,
                    "premium-session-only", "1"
                };
                if (!string.IsNullOrWhiteSpace(route.Action))
                {
                    gatewayArguments.Add("premium-action");
                    gatewayArguments.Add(route.Action);
                    gatewayArguments.Add("premium-request-file");
                    gatewayArguments.Add(requestFile);
                    gatewayArguments.Add("premium-result-file");
                    gatewayArguments.Add(resultFile);
                    gatewayArguments.Add("progress-file");
                    gatewayArguments.Add(progressFile);
                }

                if (reportToUi) SendOperation(18, 0, "Premium engine ready.", false, true, null, "The selected settings are being validated before any change is made.");
                bool personalAction = string.Equals(route.Action, "apply-personal", StringComparison.OrdinalIgnoreCase)
                    || string.Equals(route.Action, "restore-personal", StringComparison.OrdinalIgnoreCase)
                    || string.Equals(route.Action, "cache-cleanup", StringComparison.OrdinalIgnoreCase)
                    || string.Equals(route.Action, "cleanup-selected", StringComparison.OrdinalIgnoreCase)
                    || string.Equals(route.Action, "valorant-repair", StringComparison.OrdinalIgnoreCase)
                    || string.Equals(route.Action, "valorant-restore", StringComparison.OrdinalIgnoreCase);
                Action<Dictionary<string, object>> personalProgress = null;
                if (personalAction)
                {
                    personalProgress = delegate(Dictionary<string, object> item)
                    {
                        if (personalPreset) item["percent"] = Math.Min(80, ResultInteger(item, "percent", 0) * 80 / 100);
                        if (reportToUi) SendOperation(ResultInteger(item, "percent", 0), 0,
                            ResultString(item, "detail", string.Empty), false, true,
                            ResultString(item, "stage", "Personal Settings"), null, false, item);
                    };
                }
                if (!query && string.Equals(key, "appUpdaterApply", StringComparison.Ordinal))
                {
                    installerForeground = new AppUpdaterForegroundMonitor(runtimeRoot,
                        Convert.ToString(DictionaryValue(payload as IDictionary<string, object> ?? new Dictionary<string, object>(), "requestId"), CultureInfo.InvariantCulture));
                    installerForeground.Start();
                }
                int exitCode;
                using (IDisposable verifiedUpdater = string.Equals(route.Target, "appupdater", StringComparison.Ordinal)
                    ? await Task.Run(() => TaC9PackageIntegrity.LockVerifiedAppUpdater(runtimeRoot,
                        Environment.GetEnvironmentVariable("TAC9_BUILD_ID", EnvironmentVariableTarget.Process)))
                    : null)
                {
                    exitCode = await RunGatewayAsync(gatewayArguments, delegate(int percent, string stage, string detail)
                    {
                        if (reportToUi) SendOperation(personalPreset ? Math.Min(80, percent * 80 / 100) : percent, personalAction ? 0 : Math.Min(4, Math.Max(0, percent / 20)), detail, false, true, stage, null);
                    }, personalProgress);
                }

                Dictionary<string, object> result = ReadEngineResult(resultFile);
                bool success = ResultBoolean(result, "success", exitCode == 0);
                if (string.Equals(route.Target, "appupdater", StringComparison.Ordinal) && result == null) success = false;
                string resultMessage = ResultString(result, "message", success ? route.CompletionMessage : "The operation stopped safely before completion.");
                object data = ResultValue(result, "data");
                int resultExit = ResultInteger(result, "exitCode", exitCode);
                if ((entryCatalog || individualTweak || entryChange) && result == null)
                {
                    success = false;
                    if (resultExit == 0) resultExit = 12;
                    resultMessage = "The Windows engine did not return a verified result.";
                }
                if (entryCatalog || individualTweak || entryChange)
                {
                    IDictionary<string, object> catalog = data as IDictionary<string, object> ?? new Dictionary<string, object>();
                    catalog["requestId"] = requestId;
                    data = catalog;
                }
                if (string.Equals(route.Target, "appupdater", StringComparison.Ordinal))
                {
                    if (result == null && resultExit == 0) resultExit = 12;
                    if (data == null) data = new Dictionary<string, object> { { "requestId", DictionaryValue(payload as IDictionary<string, object> ?? new Dictionary<string, object>(), "requestId") } };
                }
                if (exitCode != 0 && resultExit == 0) resultExit = exitCode;
                if (route.Action == "dism-check" || route.Action == "dism-scan" || route.Action == "sfc-verify")
                {
                    // A successful process exit is insufficient evidence of a completed scan.
                    var scan = data as IDictionary<string, object>;
                    if (success && (result == null || !object.Equals(ResultValue(result, "success"), true)
                        || exitCode != 0 || resultExit != 0 || !object.Equals(DictionaryValue(scan, "action"), route.Action)
                        || !object.Equals(DictionaryValue(scan, "diagnosticOnly"), true)
                        || !object.Equals(DictionaryValue(scan, "repairPerformed"), false)
                        || !object.Equals(DictionaryValue(scan, "completed"), true)
                        || !object.Equals(DictionaryValue(scan, "healthy"), true)
                        || !object.Equals(DictionaryValue(scan, "verdict"), "clean")))
                    {
                        success = false;
                        resultExit = 12;
                        data = null;
                        resultMessage = "Windows did not return a verified diagnostic result. Review the logs. No repair was run.";
                    }
                }
                if (nvidiaDriverOnly && success && exitCode == 0 && resultExit == 0)
                {
                    var receipt = data as IDictionary<string, object>;
                    if (receipt == null || !object.Equals(DictionaryValue(receipt, "driverOnly"), true) ||
                        HardwareInfo.FormatGpuDriver("NVIDIA", DictionaryString(receipt, "driver")) != "617.42")
                    {
                        success = false;
                        resultExit = 12;
                        resultMessage = "The Suite could not verify the driver-only installation of NVIDIA 617.42. Check GPU Studio before retrying.";
                    }
                }
                success = success && exitCode == 0 && resultExit == 0;
                if (personalPreset)
                {
                    var choices = payload as IDictionary<string, object>;
                    bool xboxCompatible = object.Equals(DictionaryValue(choices, "xboxCompatible"), true);
                    bool windowsCompleted = IsPersonalWindowsResult(result, choices, exitCode);
                    IDictionary<string, object> details = data as IDictionary<string, object> ?? new Dictionary<string, object>();
                    data = details;
                    details["windowsCompleted"] = windowsCompleted;
                    details["windowsVerified"] = windowsCompleted && success;
                    details["recommendedDebloat"] = null;
                    details["recommendedCleanup"] = null;
                    if (!windowsCompleted)
                    {
                        // Keep the worker's actual error, even when it failed before it could echo Xbox protection.
                        if (!object.Equals(ResultValue(result, "success"), false) || string.IsNullOrWhiteSpace(ResultValue(result, "message") as string))
                            resultMessage = "Windows did not return a verified Personal Settings result.";
                        if (xboxCompatible && !object.Equals(DictionaryValue(details, "restorePointFailed"), true) && !object.Equals(DictionaryValue(details, "xboxCompatible"), true))
                            resultMessage += " Personal Settings did not confirm Xbox protection.";
                        success = false;
                        if (resultExit == 0) resultExit = 12;
                        SendPersonalMaintenanceProgress(reportToUi, "Recommended Debloat", 80, "SKIP", "Recommended Debloat skipped because Windows did not confirm safe completion.");
                        SendPersonalMaintenanceProgress(reportToUi, "Recommended Cleanup", 80, "SKIP", "Recommended Cleanup skipped because Windows did not confirm safe completion.");
                        resultMessage += " Recommended Debloat and Recommended Cleanup were skipped.";
                    }
                    else
                    {
                        // Keep the operation lock and the original verified Xbox choice while the user decides.
                        var decision = reportToUi ? await AskPersonalMaintenanceAsync(xboxCompatible, success, resultMessage) : null;
                        bool doDebloat = decision != null && decision.Debloat;
                        bool doCleanup = decision != null && decision.Cleanup;
                        details["debloatSelected"] = doDebloat;
                        details["cleanupSelected"] = doCleanup;
                        details["maintenanceAnswered"] = decision != null;
                        bool safeForCleanup = true;
                        if (decision == null)
                        {
                            details["maintenanceWarning"] = true;
                            resultMessage += " No follow-up confirmed. No apps or files were removed by Debloat or Cleanup.";
                        }
                        else if (!doDebloat && !doCleanup) resultMessage += " You chose to skip Debloat and Cleanup.";
                        if (doDebloat)
                        {
                            Dictionary<string, object> debloat = await RunPersonalMaintenanceStageAsync("debloat", "uninstall-recommended", "Recommended Debloat", 80, 90, reportToUi, xboxCompatible);
                            details["recommendedDebloat"] = debloat;
                            resultMessage += " " + ResultString(debloat, "message", "Recommended Debloat needs attention.");
                            bool debloatOk = ResultBoolean(debloat, "success", false);
                            success = success && debloatOk;
                            if (resultExit == 0) resultExit = ResultInteger(debloat, "exitCode", 12);
                            safeForCleanup = debloatOk || object.Equals(ResultValue(debloat, "verifiedPartial"), true);
                        }
                        else SendPersonalMaintenanceProgress(reportToUi, "Recommended Debloat", 80, "DECLINED", "Recommended Debloat was not selected.");
                        if (!doCleanup)
                            SendPersonalMaintenanceProgress(reportToUi, "Recommended Cleanup", 90, "DECLINED", "Recommended Cleanup was not selected.");
                        else if (safeForCleanup)
                        {
                            Dictionary<string, object> cleanup = await RunPersonalMaintenanceStageAsync("windows", "cleanup-recommended-personal", "Recommended Cleanup", 90, 99, reportToUi, xboxCompatible);
                            details["recommendedCleanup"] = cleanup;
                            resultMessage += " " + ResultString(cleanup, "message", "Recommended Cleanup needs attention.");
                            success = success && ResultBoolean(cleanup, "success", false);
                            if (resultExit == 0) resultExit = ResultInteger(cleanup, "exitCode", 12);
                            details["maintenanceWarning"] = ResultBoolean(ResultValue(cleanup, "data") as IDictionary<string, object>, "Warning", false);
                        }
                        else
                        {
                            SendPersonalMaintenanceProgress(reportToUi, "Recommended Cleanup", 90, "SKIP", "Recommended Cleanup skipped because Debloat did not confirm safe completion.");
                            resultMessage += " Recommended Cleanup was skipped.";
                        }
                    }
                }
                if (string.Equals(key, "codOpenFolder", StringComparison.Ordinal) &&
                    (result == null || (success && !IsConfirmedCodFolderOpen(result))))
                {
                    success = false;
                    if (resultExit == 0) resultExit = 12;
                    resultMessage = exitCode == 8
                        ? "Wait for CPU sensor setup or the pending restart to finish, then open the config folder again."
                        : "The config folder could not be opened because the installer did not return a confirmed result. Try again.";
                }

                if (query)
                {
                    if (IsV3Smoke && arguments.Contains("--expect-free-engines") && (!success || result == null || resultExit != 0))
                        throw new InvalidDataException(key + " returned " + resultExit + ". " + resultMessage);
                    if (broadcastQuery) SendEngineResult("query", key, success, resultMessage, data, resultExit);
                }
                else
                {
                    if (reportToUi)
                    {
                        bool repairAction = key == "dismCheck" || key == "dismScan" || key == "sfcVerify"
                            || string.Equals(key, "repairFull", StringComparison.OrdinalIgnoreCase)
                            || string.Equals(key, "dism", StringComparison.OrdinalIgnoreCase)
                            || string.Equals(key, "sfc", StringComparison.OrdinalIgnoreCase);
                        IDictionary<string, object> repairData = data as IDictionary<string, object>;
                        bool gpuAction = string.Equals(key, "gpu", StringComparison.OrdinalIgnoreCase)
                            || string.Equals(key, "gpuChoose", StringComparison.OrdinalIgnoreCase)
                            || string.Equals(key, "gpuRestore", StringComparison.OrdinalIgnoreCase);
                        bool completionWarning = success && gpuAction && repairData != null && ResultBoolean(repairData, "warning", false);
                        bool repairHealthy = repairData == null || ResultBoolean(repairData, "healthy", true);
                        string completionTitle = success ? route.DisplayName + " applied" : route.DisplayName + " stopped";
                        string completionDescription = success ? "The page has received the verified result and will refresh its live state." : resultMessage;
                        if (personalPreset)
                        {
                            completionWarning = success && (ResultBoolean(repairData, "windowsNotes", false) || ResultBoolean(repairData, "maintenanceWarning", false));
                            completionTitle = success ? (completionWarning ? "Personal Settings finished with notes" : "Personal Settings applied") : "Personal Settings needs attention";
                            completionDescription = resultMessage;
                        }
                        if (individualTweak)
                        {
                            completionTitle = !success ? "Personal Settings tweak stopped" :
                                key == "windowsUndoPersonalTweak" ? "Personal Settings tweak restored" :
                                key == "windowsResetPersonalTweak" ? "Personal Settings tweak reset" : "Personal Settings tweak applied";
                            completionDescription = resultMessage;
                        }
                        if (entryChange)
                        {
                            completionTitle = success ? route.DisplayName + " updated" : route.DisplayName + " stopped";
                            completionDescription = resultMessage;
                        }
                        if (nvidiaDriverOnly)
                        {
                            completionTitle = success ? "NVIDIA driver 617.42 installed" : "NVIDIA 617.42 installation stopped";
                            completionDescription = resultMessage;
                        }
                        if (gpuAction && completionWarning)
                        {
                            completionTitle = "Driver installed with notes";
                            completionDescription = resultMessage;
                        }
                        if (repairAction)
                        {
                            string verdictLabel = repairData == null
                                ? (success ? (repairHealthy ? "Scan complete" : "Corruption remains") : "Corruption result not verified")
                                : ResultString(repairData, "verdictLabel", success ? "Scan complete" : "Corruption result not verified");
                            completionTitle = verdictLabel;
                            completionDescription = resultMessage;
                        }
                        if (string.Equals(key, "windowsValorantRepair", StringComparison.Ordinal)
                            || string.Equals(key, "windowsValorantRestore", StringComparison.Ordinal))
                        {
                            bool restartRequired = repairData != null && ResultBoolean(repairData, "restartRequired", false);
                            completionTitle = !success ? "VALORANT settings need attention"
                                : restartRequired ? "Restart and recheck required" : "VALORANT settings check finished";
                            completionDescription = resultMessage;
                            completionWarning = success && restartRequired;
                        }
                        if (string.Equals(key, "windowsCleanupSelected", StringComparison.Ordinal))
                        {
                            completionWarning = success && repairData != null && ResultBoolean(repairData, "Warning", false);
                            completionTitle = !success ? "Cleanup needs attention" : completionWarning ? "Cleanup finished with notes" : "Selected cleanup finished";
                            completionDescription = resultMessage;
                        }
                        if (string.Equals(route.Target, "appupdater", StringComparison.Ordinal))
                        {
                            completionWarning = success && repairData != null && ResultBoolean(repairData, "warning", false);
                            completionTitle = !success ? "App Updater needs attention" : completionWarning ? "App updates finished with notes" : "App Updater finished";
                            completionDescription = resultMessage;
                        }
                        SendOperation(100, 4, resultMessage, true, success,
                            completionTitle,
                            completionDescription, completionWarning);
                    }
                    SendEngineResult("operationResult", key, success, resultMessage, data, resultExit);
                }
                return resultExit;
            }
            catch (Exception exception)
            {
                if (query && IsV3Smoke && arguments.Contains("--expect-free-engines")) throw;
                if (query) SendEngineResult("query", key, false, exception.Message, entryCatalog
                    ? new Dictionary<string, object> { { "requestId", requestId } }
                    : string.Equals(route.Target, "appupdater", StringComparison.Ordinal) ? payload : null, 12);
                else
                {
                    if (reportToUi) SendOperation(100, 4, exception.Message, true, false, route.DisplayName + " stopped", exception.Message);
                    SendEngineResult("operationResult", key, false, exception.Message, (IsInlineWindowsSetting(key) || string.Equals(route.Target, "appupdater", StringComparison.Ordinal)) ? payload : null, 12);
                }
                return 12;
            }
            finally
            {
                if (installerForeground != null) installerForeground.Dispose();
                TryDelete(requestFile);
                TryDelete(resultFile);
                TryDelete(progressFile);
                TryDelete(progressFile + ".events");
            }
        }

        private async Task<Dictionary<string, object>> RunPersonalMaintenanceStageAsync(string target, string action, string label, int start, int end, bool reportToUi, bool xboxCompatible)
        {
            string prefix = Path.Combine(Path.GetTempPath(), "TaC9_Personal_" + Guid.NewGuid().ToString("N"));
            string request = prefix + ".json", result = prefix + ".result", progress = prefix + ".progress";
            int exit = 12;
            string message = label + " did not return a verified result.";
            try
            {
                SendPersonalMaintenanceProgress(reportToUi, label, start, "RUN", "Starting " + label + ".");
                File.WriteAllText(request, json.Serialize(new { confirmRecommendedMaintenance = true, xboxCompatible = xboxCompatible }), new UTF8Encoding(false));
                exit = await RunGatewayAsync(new[] { "premium-launch", target, "premium-session-only", "1", "premium-action", action, "premium-request-file", request, "premium-result-file", result, "progress-file", progress },
                    delegate(int percent, string stage, string detail)
                    {
                        int value = start + Math.Min(100, Math.Max(0, percent)) * (end - start) / 100;
                        SendPersonalMaintenanceProgress(reportToUi, label, value, "RUN", string.IsNullOrWhiteSpace(detail) ? label : detail);
                    });
                Dictionary<string, object> receipt = ReadEngineResult(result);
                if (receipt != null)
                {
                    var outcome = ResultValue(receipt, "data") as IDictionary<string, object>;
                    bool completed = object.Equals(ResultValue(receipt, "exitCode"), exit)
                        && object.Equals(ResultValue(receipt, "success"), exit == 0)
                        && !string.IsNullOrWhiteSpace(ResultValue(receipt, "message") as string)
                        && (action == "uninstall-recommended"
                            ? IsPersonalDebloatResult(outcome, exit, xboxCompatible)
                            : action == "cleanup-recommended-personal" && exit == 0
                                && object.Equals(ResultValue(outcome, "Success"), true)
                                && object.Equals(ResultValue(outcome, "ExitCode"), 0)
                                && ResultValue(outcome, "Warning") is bool);
                    bool ok = completed && exit == 0;
                    bool partialDebloat = completed && exit == 13;
                    if (completed || object.Equals(ResultValue(receipt, "success"), false))
                        message = ResultString(receipt, "message", message);
                    bool warning = ok && object.Equals(ResultValue(outcome, "Warning"), true);
                    // This flag comes from native validation, never from the engine's JSON.
                    receipt["verifiedPartial"] = partialDebloat;
                    receipt["success"] = ok;
                    receipt["exitCode"] = ok ? 0 : exit != 0 ? exit : 12;
                    receipt["message"] = message;
                    SendPersonalMaintenanceProgress(reportToUi, label, end, !ok ? "ERROR" : warning ? "WARN" : "OK", message);
                    return receipt;
                }
            }
            catch (Exception exception) { message = label + " stopped. " + exception.Message; }
            finally { TryDelete(request); TryDelete(result); TryDelete(progress); TryDelete(progress + ".events"); }
            SendPersonalMaintenanceProgress(reportToUi, label, end, "ERROR", message);
            return new Dictionary<string, object> { { "success", false }, { "exitCode", exit == 0 ? 12 : exit }, { "message", message } };
        }

        private static bool IsPersonalWindowsResult(IDictionary<string, object> result, IDictionary<string, object> choices, int exit)
        {
            var data = ResultValue(result, "data") as IDictionary<string, object>;
            if ((exit != 0 && exit != 1) || !object.Equals(ResultValue(result, "exitCode"), exit)
                || !object.Equals(ResultValue(result, "success"), exit == 0)
                || string.IsNullOrWhiteSpace(ResultValue(result, "message") as string)
                || !object.Equals(ResultValue(data, "profile"), "ReviewedPersonalSettingsV2")
                || !object.Equals(ResultValue(data, "completed"), true)
                || !object.Equals(ResultValue(data, "maintenanceAllowed"), true)
                || !object.Equals(ResultValue(data, "confirmRecommendedMaintenance"), false)
                || !object.Equals(ResultValue(choices, "confirmRecommendedMaintenance"), false)
                || !(ResultValue(data, "windowsNotes") is bool)) return false;
            foreach (string key in new[] { "xboxCompatible", "valorant" })
                if (!(ResultValue(choices, key) is bool) || !object.Equals(ResultValue(choices, key), ResultValue(data, key))) return false;
            string search = ResultValue(choices, "windowsSearch") as string;
            if ((search != "Enable" && search != "Disable") || !object.Equals(ResultValue(data, "windowsSearch"), search)) return false;
            object failures = ResultValue(data, "failureCount");
            return failures is int && (exit == 0 ? (int)failures == 0 : (int)failures > 0);
        }

        private static bool IsPersonalDebloatResult(IDictionary<string, object> data, int exit, bool xboxCompatible)
        {
            if ((exit != 0 && exit != 13) || !object.Equals(ResultValue(data, "completed"), true)
                || !object.Equals(ResultValue(data, "xboxCompatible"), xboxCompatible)
                || !object.Equals(ResultValue(data, "success"), exit == 0)) return false;
            var names = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            foreach (string key in new[] { "removedNames", "alreadyAbsentNames", "failedNames" })
            {
                object[] list = ResultValue(data, key) as object[];
                if (list == null || (key == "removedNames" && !object.Equals(ResultValue(data, "removed"), list.Length))
                    || (key == "failedNames" && ((exit == 0) != (list.Length == 0)))) return false;
                foreach (object value in list)
                {
                    string name = value as string;
                    if (string.IsNullOrWhiteSpace(name) || !names.Add(name)) return false;
                }
            }
            return true;
        }

        private void SendPersonalMaintenanceProgress(bool reportToUi, string label, int percent, string state, string detail)
        {
            if (!reportToUi) return;
            // The Personal Settings bar only advances on structured worker events.
            SendOperation(percent, 0, detail, false, true, label, null, false, new Dictionary<string, object> {
                { "state", state }, { "stage", label }, { "detail", detail }, { "percent", percent },
                { "stepIndex", 0 }, { "stepTotal", 0 }
            });
        }

        private sealed class PersonalMaintenanceDecision
        {
            public bool Debloat, Cleanup;
        }

        private string pendingMaintenanceId;
        private TaskCompletionSource<PersonalMaintenanceDecision> pendingMaintenanceDecision;

        private void ReceivePersonalMaintenanceDecision(IDictionary<string, object> message)
        {
            var pending = pendingMaintenanceDecision;
            if (pending == null || !object.Equals(DictionaryValue(message, "requestId"), pendingMaintenanceId)) return;
            object debloat = DictionaryValue(message, "debloat"), cleanup = DictionaryValue(message, "cleanup");
            if (!(debloat is bool) || !(cleanup is bool))
            {
                pending.TrySetResult(null);
                return;
            }
            pending.TrySetResult(new PersonalMaintenanceDecision { Debloat = (bool)debloat, Cleanup = (bool)cleanup });
        }

        private async Task<PersonalMaintenanceDecision> AskPersonalMaintenanceAsync(bool xboxCompatible, bool windowsOk, string windowsMessage)
        {
            if (pendingMaintenanceDecision != null) return null;
            var pending = new TaskCompletionSource<PersonalMaintenanceDecision>(TaskCreationOptions.RunContinuationsAsynchronously);
            pendingMaintenanceId = Guid.NewGuid().ToString("N");
            pendingMaintenanceDecision = pending;
            var timeout = new System.Threading.CancellationTokenSource();
            try
            {
                Send(new Dictionary<string, object> {
                    { "type", "personalMaintenancePrompt" }, { "requestId", pendingMaintenanceId },
                    { "xboxCompatible", xboxCompatible }, { "windowsOk", windowsOk }, { "windowsMessage", windowsMessage }
                });
                var limit = Task.Delay(TimeSpan.FromMinutes(15), timeout.Token);
                return await Task.WhenAny(pending.Task, limit) == pending.Task ? await pending.Task : null;
            }
            finally
            {
                timeout.Cancel();
                timeout.Dispose();
                pendingMaintenanceDecision = null;
                pendingMaintenanceId = null;
            }
        }

        private bool licenseCommandBusy;
        private bool licenseDetailsVisible;

        private void BeginLicenseCommand(string command, string key, string customerName)
        {
            if (!RequiresSuiteLicense) return;
            if (string.Equals(command, "close", StringComparison.OrdinalIgnoreCase)) { licenseDetailsVisible = false; return; }
            if (string.Equals(command, "status", StringComparison.OrdinalIgnoreCase)) licenseDetailsVisible = true;
            if (licenseCommandBusy) return;
            HandleLicenseCommandAsync(command, key, customerName);
        }

        private async Task<Dictionary<string, object>> ReadLicenseDetailsAsync(string resultFile)
        {
            int exit = await RunGatewayAsync(new[] { "premium-license-details", "result-file", resultFile }, null);
            if (exit != 0 || !File.Exists(resultFile)) throw new IOException("License details could not be read.");
            Dictionary<string, object> details = json.DeserializeObject(File.ReadAllText(resultFile, Encoding.UTF8)) as Dictionary<string, object>;
            if (details == null) throw new IOException("License details could not be read.");
            return details;
        }

        private async void HandleLicenseCommandAsync(string command, string key, string customerName)
        {
            string resultFile = Path.Combine(Path.GetTempPath(), "TaC9_License_" + Guid.NewGuid().ToString("N") + ".json");
            string keyFile = resultFile + ".key", nameFile = resultFile + ".name";
            licenseCommandBusy = true;
            Send(new Dictionary<string, object> { { "type", "licenseBusy" }, { "busy", true } });
            try
            {
                int exit;
                if (string.Equals(command, "save", StringComparison.OrdinalIgnoreCase))
                {
                    if (string.IsNullOrWhiteSpace(key)) { SendLicense("notice", "Enter a license key before saving.", null); return; }
                    File.WriteAllText(keyFile, key.Trim(), new UTF8Encoding(false));
                    File.WriteAllText(nameFile, (customerName ?? string.Empty).Trim(), new UTF8Encoding(false));
                    exit = await RunGatewayAsync(new[] { "premium-save-key-file", keyFile, "customer-name-file", nameFile }, null);
                    if (exit == 0) await CheckStartupLicenseAsync(false);
                    else SendLicense("notice", "The license key could not be saved. Check the key and try again.", null);
                }
                else if (string.Equals(command, "name", StringComparison.OrdinalIgnoreCase))
                {
                    File.WriteAllText(nameFile, (customerName ?? string.Empty).Trim(), new UTF8Encoding(false));
                    exit = await RunGatewayAsync(new[] { "premium-license-name-file", nameFile }, null);
                    SendLicense("notice", exit == 0 ? "Customer / Discord name saved for this key." : "The name could not be saved. Save a license key first.", null);
                }
                else if (string.Equals(command, "clear", StringComparison.OrdinalIgnoreCase))
                {
                    exit = await RunGatewayAsync(new[] { "premium-clear-key" }, null);
                    SendLicense(exit == 0 ? "missing" : "notice", exit == 0 ? "Saved TaC9 license data was cleared." : "The saved license data could not be cleared.", null);
                }
                else if (string.Equals(command, "check", StringComparison.OrdinalIgnoreCase)) await CheckStartupLicenseAsync(false);
                else if (string.Equals(command, "hwid", StringComparison.OrdinalIgnoreCase))
                {
                    exit = await RunGatewayAsync(new[] { "premium-hwid-file", resultFile }, null);
                    string hwid = exit == 0 && File.Exists(resultFile) ? File.ReadAllText(resultFile).Trim() : null;
                    if (!string.IsNullOrWhiteSpace(hwid)) Clipboard.SetText(hwid);
                    SendLicense("notice", string.IsNullOrWhiteSpace(hwid) ? "The HWID could not be generated." : "HWID copied to the clipboard.", null);
                }
                else if (string.Equals(command, "request", StringComparison.OrdinalIgnoreCase))
                {
                    exit = await RunGatewayAsync(new[] { "premium-license-request" }, null);
                    SendLicense("notice", exit == 0 ? "The TaC9 license request file was created and opened." : "The license request file could not be created.", null);
                }
                else if (string.Equals(command, "open-details", StringComparison.OrdinalIgnoreCase))
                {
                    exit = await RunGatewayAsync(new[] { "premium-license-open-details" }, null);
                    SendLicense("notice", exit == 0 ? "License Details.txt opened from your Desktop License folder." : "The license details file could not be opened.", null);
                }
                else if (!string.Equals(command, "status", StringComparison.OrdinalIgnoreCase) && !string.Equals(command, "copy-key", StringComparison.OrdinalIgnoreCase)) return;

                Dictionary<string, object> details = await ReadLicenseDetailsAsync(resultFile);
                bool hasKey = ResultBoolean(details, "hasKey", false);
                if (string.Equals(command, "copy-key", StringComparison.OrdinalIgnoreCase))
                {
                    string savedKey = Value(details, "licenseKey");
                    if (hasKey && !string.IsNullOrWhiteSpace(savedKey)) Clipboard.SetText(savedKey);
                    SendLicense("notice", hasKey ? "License key copied to the clipboard." : "No saved license key was found.", null);
                }
                if (string.Equals(command, "status", StringComparison.OrdinalIgnoreCase))
                    SendLicense(hasKey ? "saved" : "missing", hasKey ? "A license key is saved on this PC. Use Check access to verify it." : "No saved license key was found.", null);
                // Readable key material is sent only in response to the open
                // License dialog, never alongside the normal startup status.
                if (licenseDetailsVisible) Send(new Dictionary<string, object> { { "type", "licenseDetails" }, { "data", details } });
            }
            catch
            {
                // Exception messages can include file contents or arguments.
                // Keep key material out of diagnostics and status messages.
                SendLicense("notice", "The license operation could not finish. Please try again.", null);
            }
            finally
            {
                TryDelete(keyFile); TryDelete(nameFile); TryDelete(resultFile);
                licenseCommandBusy = false;
                Send(new Dictionary<string, object> { { "type", "licenseBusy" }, { "busy", false } });
            }
        }

        private async Task<int> RunGatewayAsync(IEnumerable<string> gatewayArguments, Action<int, string, string> progress, Action<Dictionary<string, object>> eventProgress = null)
        {
            bool updateCommand = gatewayArguments.Any(value => value == "premium-update-auto" || value == "premium-update-manual");
            if (sensorSupportBusy || closingForUpdate || (updateRecovery.InProgress && !updateCommand)) return 8;
            activeGatewayOperations++;
            try { return await RunGatewayCoreAsync(gatewayArguments, progress, eventProgress); }
            catch (Exception exception)
            {
                if (!updateCommand) throw;
                WriteGatewayLaunchFailure(exception, true);
                return 7;
            }
            finally { activeGatewayOperations--; PromptForCpuSensorsOnHealthEntry(); }
        }

        private async Task<int> RunGatewayCoreAsync(IEnumerable<string> gatewayArguments, Action<int, string, string> progress, Action<Dictionary<string, object>> eventProgress = null)
        {
            string progressPath = null;
            List<string> values = gatewayArguments.ToList();
            for (int index = 0; index < values.Count - 1; index++)
            {
                if (string.Equals(values[index], "progress-file", StringComparison.OrdinalIgnoreCase)) progressPath = values[index + 1];
            }

            ProcessStartInfo startInfo = new ProcessStartInfo();
            startInfo.FileName = gatewayPath;
            startInfo.WorkingDirectory = runtimeRoot;
            startInfo.Arguments = string.Join(" ", values.Select(QuoteArgument).ToArray());
            startInfo.UseShellExecute = false;
            startInfo.CreateNoWindow = true;
            startInfo.WindowStyle = ProcessWindowStyle.Hidden;

            Process process;
            try { process = Process.Start(startInfo); }
            catch (Exception exception) { WriteGatewayLaunchFailure(exception, values.Any(value => value.StartsWith("premium-update-", StringComparison.Ordinal))); return 7; }
            if (process == null)
            {
                WriteGatewayLaunchFailure(new InvalidOperationException("Windows did not return a gateway process."), values.Any(value => value.StartsWith("premium-update-", StringComparison.Ordinal)));
                return 7;
            }

            string previous = null;
            PersonalProgressEventReader eventReader = eventProgress == null ? null : new PersonalProgressEventReader();
            Action readProgress = delegate
            {
                if (eventReader != null && !string.IsNullOrWhiteSpace(progressPath))
                {
                    foreach (Dictionary<string, object> item in eventReader.ReadAvailable(progressPath + ".events")) eventProgress(item);
                }
                if ((eventReader == null || !eventReader.HasEvents) && progress != null && !string.IsNullOrWhiteSpace(progressPath) && File.Exists(progressPath))
                {
                    string last = ReadLastNonEmptyLine(progressPath);
                    if (!string.IsNullOrWhiteSpace(last) && !string.Equals(last, previous, StringComparison.Ordinal))
                    {
                        previous = last;
                        string[] pieces = last.Split(new[] { '|' }, 3);
                        int percent;
                        if (pieces.Length == 3 && int.TryParse(pieces[0], NumberStyles.Integer, CultureInfo.InvariantCulture, out percent)) progress(percent, pieces[1], pieces[2]);
                    }
                }
            };
            while (!process.HasExited)
            {
                readProgress();
                await Task.Delay(180);
                try { process.Refresh(); } catch { }
            }
            readProgress();
            return process.ExitCode;
        }

        private void WriteGatewayLaunchFailure(Exception exception, bool update)
        {
            try
            {
                string logRoot = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "TaC9", "Logs");
                Directory.CreateDirectory(logRoot);
                File.AppendAllText(Path.Combine(logRoot, "PremiumGateway.log"), "[" + DateTime.UtcNow.ToString("o", CultureInfo.InvariantCulture) + "] " +
                    (update ? "suite-update" : "gateway-launch") + ": Native gateway launch failed: " + exception.GetType().Name + ": " + exception.Message + Environment.NewLine, Encoding.UTF8);
            }
            catch { }
        }

        private void HandleWindowCommand(string command)
        {
            if (string.Equals(command, "minimize", StringComparison.OrdinalIgnoreCase)) WindowState = WindowState.Minimized;
            else if (string.Equals(command, "maximize", StringComparison.OrdinalIgnoreCase)) WindowState = WindowState == WindowState.Maximized ? WindowState.Normal : WindowState.Maximized;
            else if (string.Equals(command, "close", StringComparison.OrdinalIgnoreCase)) Close();
            else if (string.Equals(command, "drag", StringComparison.OrdinalIgnoreCase))
            {
                try { if (Mouse.LeftButton == MouseButtonState.Pressed) DragMove(); } catch { }
            }
        }

        private bool OpenAllowedUrl(string url)
        {
            Uri uri;
            if (!Uri.TryCreate(url, UriKind.Absolute, out uri) || uri.Scheme != Uri.UriSchemeHttps) return false;
            string host = uri.Host.ToLowerInvariant();
            string[] allowed = { "discord.gg", "www.tiktok.com", "tiktok.com", "youtube.com", "www.youtube.com", "x.com", "www.facebook.com", "facebook.com", "github.com" };
            if (!allowed.Any(candidate => host == candidate || host.EndsWith("." + candidate, StringComparison.Ordinal))) return false;
            try
            {
                Process.Start(new ProcessStartInfo(uri.AbsoluteUri) { UseShellExecute = true });
                return true;
            }
            catch { return false; }
        }

        private void SendBoot(double value, string stage, string message, bool done)
        {
            Send(new Dictionary<string, object> { { "type", "boot" }, { "value", value }, { "stage", stage }, { "message", message }, { "done", done } });
        }

        private void SendOperation(double value, int stageIndex, string message, bool done, bool success, string title, string description, bool warning = false, IDictionary<string, object> progressEvent = null)
        {
            Dictionary<string, object> payload = new Dictionary<string, object>();
            payload["type"] = "operation";
            payload["value"] = value;
            payload["stageIndex"] = stageIndex;
            payload["message"] = message;
            payload["done"] = done;
            payload["success"] = success;
            payload["warning"] = done && success && warning;
            if (progressEvent != null) payload["progressEvent"] = progressEvent;
            if (!string.IsNullOrWhiteSpace(title)) payload["title"] = title;
            if (!string.IsNullOrWhiteSpace(description)) payload["description"] = description;
            Send(payload);
        }

        private void SendEngineResult(string type, string key, bool success, string message, object data, int exitCode)
        {
            Dictionary<string, object> payload = new Dictionary<string, object>
            {
                { "type", type },
                { "key", key ?? string.Empty },
                { "success", success },
                { "message", message ?? string.Empty },
                { "exitCode", exitCode }
            };
            if (data != null) payload["data"] = data;
            Send(payload);
        }

        private void SendLicense(string status, string message, string hwid, bool open = false)
        {
            Dictionary<string, object> payload = new Dictionary<string, object> { { "type", "license" }, { "status", status }, { "message", message } };
            if (!string.IsNullOrWhiteSpace(hwid)) payload["hwid"] = hwid;
            if (open) payload["open"] = true;
            Send(payload);
        }

        private void ApplyCpuTelemetryInterval(IDictionary<string, object> message)
        {
            int requested;
            if (!int.TryParse(Value(message, "milliseconds"), NumberStyles.Integer, CultureInfo.InvariantCulture, out requested))
            {
                requested = TaC9.X3DCoreTester.CpuSensorRefreshPolicy.DefaultIntervalMilliseconds;
            }

            cpuTelemetryIntervalMilliseconds = cpuTelemetry.SetRefreshInterval(requested, true);
            cpuTelemetryTimer.Interval = TimeSpan.FromMilliseconds(cpuTelemetryIntervalMilliseconds);
            Send(new Dictionary<string, object>
            {
                { "type", "sensorInterval" },
                { "sensorIntervalMs", cpuTelemetryIntervalMilliseconds },
                { "minimumMs", TaC9.X3DCoreTester.CpuSensorRefreshPolicy.MinimumIntervalMilliseconds },
                { "maximumMs", TaC9.X3DCoreTester.CpuSensorRefreshPolicy.MaximumIntervalMilliseconds }
            });
            if (cpuTelemetryStarted) CpuTelemetryTick(this, EventArgs.Empty);
        }

        private void ApplyViewState(string view)
        {
            activeView = string.IsNullOrWhiteSpace(view) ? mode.View : view.Trim().ToLowerInvariant();
            PromptForCpuSensorsOnHealthEntry();
            RefreshCpuTelemetryRequest();
        }

        private void ApplyHealthMonitoring(IDictionary<string, object> message)
        {
            healthMonitoringEnabled = ResultBoolean(message, "enabled", true);
            string milliseconds = Value(message, "milliseconds");
            int parsed;
            if (int.TryParse(milliseconds, NumberStyles.Integer, CultureInfo.InvariantCulture, out parsed))
            {
                cpuTelemetryIntervalMilliseconds = cpuTelemetry.SetRefreshInterval(parsed, !IsV3Smoke);
                cpuTelemetryTimer.Interval = TimeSpan.FromMilliseconds(cpuTelemetryIntervalMilliseconds);
            }
            RefreshCpuTelemetryRequest();
        }

        private async void RefreshCpuTelemetryRequest()
        {
            bool health = string.Equals(activeView, "health", StringComparison.OrdinalIgnoreCase) && healthMonitoringEnabled;
            cpuTelemetryRequested = WindowState != WindowState.Minimized && health;
            if (cpuTelemetryRequested) EnsureCpuTelemetry();
            else await StopCpuTelemetryAsync();
        }

        private void WindowStateChanged(object sender, EventArgs eventArgs)
        {
            // Minimized WPF windows otherwise leave the WebView compositor visible.
            // Keep the controller and maintenance jobs alive while presentation stops.
            browser.Visibility = WindowState == WindowState.Minimized
                ? System.Windows.Visibility.Hidden : System.Windows.Visibility.Visible;
            RefreshCpuTelemetryRequest();
        }

        private async void EnsureCpuTelemetry()
        {
            if (!cpuTelemetryRequested || cpuTelemetryStarted || cpuTelemetryStarting || closingForUpdate || sensorSupportBusy) return;
            cpuTelemetryStarting = true;
            bool opened = false;
            try
            {
                await telemetryLifecycle.WaitAsync();
                try { if (!sensorSupportBusy && !closingForUpdate) opened = await Task.Run(() => cpuTelemetry.Open()); }
                finally { telemetryLifecycle.Release(); }
            }
            catch { opened = false; }
            finally { cpuTelemetryStarting = false; }
            if (!opened || !IsLoaded || !cpuTelemetryRequested)
            {
                if (opened && !cpuTelemetryRequested)
                {
                    await StopCpuTelemetryAsync();
                    return;
                }
                TaC9.X3DCoreTester.HardwareSnapshot unavailable = cpuTelemetry.Read();
                Send(new Dictionary<string, object>
                {
                    { "type", "cpuTelemetry" },
                    { "sensorReady", false },
                    { "sensorError", unavailable.Error ?? "CPU telemetry is unavailable." },
                    { "temperatureC", null },
                    { "packagePowerW", null },
                    { "gpuTemperatureC", null },
                    { "gpuHotspotC", null },
                    { "gpuMemoryTemperatureC", null },
                    { "gpuPackagePowerW", null },
                    { "sensors", new object[0] },
                    { "healthSensors", cpuTelemetry.ReadHealthSensors() },
                    { "memory", HealthSnapshotCollector.ReadMemoryStatus() },
                    { "sensorIntervalMs", cpuTelemetryIntervalMilliseconds },
                    { "updatedUtc", DateTime.UtcNow.ToString("o", CultureInfo.InvariantCulture) }
                });
                return;
            }
            cpuTelemetryStarted = true;
            cpuTelemetryTimer.Start();
            CpuTelemetryTick(this, EventArgs.Empty);
        }

        private async Task StopCpuTelemetryAsync()
        {
            cpuTelemetryTimer.Stop();
            cpuTelemetryStarted = false;
            await telemetryLifecycle.WaitAsync();
            try
            {
                // A delayed stop from a previous page must not close the newly active reader.
                if (!cpuTelemetryRequested) await Task.Run(() => cpuTelemetry.Dispose());
            }
            catch { }
            finally { telemetryLifecycle.Release(); }
        }

        private async Task<Tuple<TaC9.X3DCoreTester.HardwareSnapshot, Dictionary<string, object>>> ReadHealthSensorsAsync()
        {
            await telemetryLifecycle.WaitAsync();
            try
            {
                if (sensorSupportBusy || closingForUpdate) return Tuple.Create(cpuTelemetry.Read(), cpuTelemetry.ReadHealthSensors());
                var sample = await Task.Run(() => { cpuTelemetry.Open(); return Tuple.Create(cpuTelemetry.ReadFresh(), cpuTelemetry.ReadHealthSensors()); });
                if (!cpuTelemetryRequested) await Task.Run(() => cpuTelemetry.Dispose());
                return sample;
            }
            finally { telemetryLifecycle.Release(); }
        }

        private async void CpuTelemetryTick(object sender, EventArgs eventArgs)
        {
            if (!cpuTelemetryStarted || sensorSupportBusy || Interlocked.CompareExchange(ref cpuTelemetryReadPending, 1, 0) != 0) return;
            try
            {
                var sample = await Task.Run(() =>
                {
                    TaC9.X3DCoreTester.HardwareSnapshot summary = cpuTelemetry.Read();
                    TaC9.X3DCoreTester.CpuSensorSnapshot sensors = cpuTelemetry.ReadCpuSensors();
                    return Tuple.Create(summary, sensors, cpuTelemetry.ReadHealthSensors());
                });
                TaC9.X3DCoreTester.HardwareSnapshot summaryData = sample.Item1;
                if (IsV3Smoke) File.WriteAllText(Path.Combine(V3SmokeDirectory(), "native-live-sensors.json"), json.Serialize(new {activeView,healthMonitoringEnabled,cpuTelemetryRequested,cpuTelemetryStarted,reading=summaryData,healthSensors=sample.Item3}));
                TaC9.X3DCoreTester.CpuSensorSnapshot sensorData = sample.Item2;
                object[] rows = sensorData == null || sensorData.Readings == null
                    ? new object[0]
                    : sensorData.Readings
                        .OrderBy(value => value.CategoryOrder)
                        .ThenBy(value => SensorNumber(value.Name))
                        .ThenBy(value => value.Name, StringComparer.OrdinalIgnoreCase)
                        .Select(value => (object)new Dictionary<string, object>
                        {
                            { "key", value.Key }, { "category", value.Category }, { "categoryOrder", value.CategoryOrder },
                            { "name", value.Name }, { "unit", value.Unit }, { "value", value.Value }
                        }).ToArray();
                Send(new Dictionary<string, object>
                {
                    { "type", "cpuTelemetry" },
                    { "sensorReady", summaryData != null && summaryData.Available && sensorData != null && sensorData.Available },
                    { "sensorError", sensorData == null ? "CPU telemetry is unavailable." : sensorData.Error },
                    { "temperatureC", summaryData == null ? null : summaryData.TemperatureC },
                    { "packagePowerW", summaryData == null ? null : summaryData.PackagePowerW },
                    { "gpuTemperatureC", summaryData == null ? null : summaryData.GpuTemperatureC },
                    { "gpuHotspotC", summaryData == null ? null : summaryData.GpuHotspotC },
                    { "gpuMemoryTemperatureC", summaryData == null ? null : summaryData.GpuMemoryTemperatureC },
                    { "gpuPackagePowerW", summaryData == null ? null : summaryData.GpuPackagePowerW },
                    { "sensors", rows },
                    { "healthSensors", sample.Item3 },
                    { "memory", HealthSnapshotCollector.ReadMemoryStatus() },
                    { "sensorIntervalMs", cpuTelemetryIntervalMilliseconds },
                    { "updatedUtc", sensorData == null ? DateTime.UtcNow.ToString("o", CultureInfo.InvariantCulture) : sensorData.CapturedAtUtc.ToString("o", CultureInfo.InvariantCulture) }
                });
            }
            catch { }
            finally { Interlocked.Exchange(ref cpuTelemetryReadPending, 0); }
        }

        private static int SensorNumber(string name)
        {
            Match match = Regex.Match(name ?? string.Empty, @"(?:core|cpu core)\s*#?\s*(\d+)", RegexOptions.IgnoreCase);
            int number;
            return match.Success && int.TryParse(match.Groups[1].Value, out number) ? number : int.MaxValue;
        }

        private void Send(object payload)
        {
            if (!Dispatcher.CheckAccess())
            {
                Dispatcher.BeginInvoke((Action)(() => Send(payload)));
                return;
            }
            if (browser.CoreWebView2 == null) return;
            string serialized = json.Serialize(payload);
            browser.ExecuteScriptAsync("window.TaC9Native && window.TaC9Native.receive(" + serialized + ");");
        }

        private void WindowClosing(object sender, System.ComponentModel.CancelEventArgs eventArgs)
        {
            if (mw4NatBusy)
            {
                eventArgs.Cancel = true;
                MessageBox.Show(this, "Stop sampling or wait for the network operation to finish before closing TaC9.", "Gaming Network Diagnostics", MessageBoxButton.OK, MessageBoxImage.Information);
                return;
            }
            if (activeAppUpdaterOperations > 0)
            {
                eventArgs.Cancel = true;
                MessageBox.Show(this, "Wait for App Updater to finish before closing TaC9. An installer may still be running.", "App Updater running", MessageBoxButton.OK, MessageBoxImage.Information);
                return;
            }
            if (sensorSupportBusy)
            {
                eventArgs.Cancel = true;
                MessageBox.Show(this, "Wait for CPU sensor setup to finish before closing TaC9.", "Sensor setup running", MessageBoxButton.OK, MessageBoxImage.Information);
                return;
            }
            if (pendingMaintenanceDecision != null) pendingMaintenanceDecision.TrySetResult(null);
            cpuTelemetryTimer.Stop();
            try { cpuTelemetry.Dispose(); } catch { }
            if (windowSource != null) windowSource.RemoveHook(WindowProcedure);
            if (closingForUpdate) return;
        }

        private static string Value(IDictionary<string, object> message, string key)
        {
            object value;
            return message.TryGetValue(key, out value) && value != null ? Convert.ToString(value, CultureInfo.InvariantCulture) : string.Empty;
        }

        private static object Payload(IDictionary<string, object> message)
        {
            object value;
            return message.TryGetValue("payload", out value) && value != null ? value : new Dictionary<string, object>();
        }

        private Dictionary<string, object> ReadEngineResult(string path)
        {
            try
            {
                if (!File.Exists(path)) return null;
                string text = File.ReadAllText(path, Encoding.UTF8);
                return json.DeserializeObject(text) as Dictionary<string, object>;
            }
            catch { return null; }
        }

        private static bool IsConfirmedCodFolderOpen(IDictionary<string, object> result)
        {
            return ResultBoolean(result, "success", false)
                && ResultBoolean(ResultValue(result, "data") as IDictionary<string, object>, "opened", false);
        }

        private static object ResultValue(IDictionary<string, object> result, string key)
        {
            object value;
            return result != null && result.TryGetValue(key, out value) ? value : null;
        }

        private static string ResultString(IDictionary<string, object> result, string key, string fallback)
        {
            object value = ResultValue(result, key);
            string converted = value == null ? string.Empty : Convert.ToString(value, CultureInfo.InvariantCulture);
            return string.IsNullOrWhiteSpace(converted) ? fallback : converted;
        }

        private static bool ResultBoolean(IDictionary<string, object> result, string key, bool fallback)
        {
            object value = ResultValue(result, key);
            if (value == null) return fallback;
            bool parsed;
            return bool.TryParse(Convert.ToString(value, CultureInfo.InvariantCulture), out parsed) ? parsed : fallback;
        }

        private static int ResultInteger(IDictionary<string, object> result, string key, int fallback)
        {
            object value = ResultValue(result, key);
            if (value == null) return fallback;
            int parsed;
            return int.TryParse(Convert.ToString(value, CultureInfo.InvariantCulture), NumberStyles.Integer, CultureInfo.InvariantCulture, out parsed) ? parsed : fallback;
        }

        private static string QuoteArgument(string value)
        {
            if (value == null) return "\"\"";
            StringBuilder quoted = new StringBuilder("\"");
            int backslashes = 0;
            foreach (char character in value)
            {
                if (character == '\\')
                {
                    backslashes++;
                    continue;
                }
                if (character == '"')
                {
                    quoted.Append('\\', (backslashes * 2) + 1);
                    quoted.Append('"');
                    backslashes = 0;
                    continue;
                }
                quoted.Append('\\', backslashes);
                backslashes = 0;
                quoted.Append(character);
            }
            quoted.Append('\\', backslashes * 2);
            quoted.Append('"');
            return quoted.ToString();
        }

        private static string ReadLastNonEmptyLine(string path)
        {
            try { return File.ReadLines(path).Reverse().FirstOrDefault(line => !string.IsNullOrWhiteSpace(line)); }
            catch { return null; }
        }

        private static void TryDelete(string path)
        {
            try { if (!string.IsNullOrWhiteSpace(path) && File.Exists(path)) File.Delete(path); } catch { }
        }
    }

    internal static class RepairCompatibility
    {
        // Match files delivered together by an OS installer. The Suite, an applied
        // profile, a power plan, or a particular Windows edition proves nothing.
        internal static string Detect()
        {
            try
            {
                return Detect(
                    Environment.GetFolderPath(Environment.SpecialFolder.Windows),
                    Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles),
                    Environment.GetFolderPath(Environment.SpecialFolder.CommonApplicationData),
                    IsMarker);
            }
            catch (System.Security.SecurityException) { return "unknown"; }
            catch (UnauthorizedAccessException) { return "unknown"; }
            catch (IOException) { return "unknown"; }
        }

        private static bool IsMarker(string path)
        {
            // File.Exists would silently treat denied access as a stock install.
            FileAttributes attributes = File.GetAttributes(path);
            if ((attributes & (FileAttributes.Directory | FileAttributes.ReparsePoint)) != 0)
                throw new IOException("Unexpected OS setup marker type.");
            return true;
        }

        internal static string Detect(string windows, string programs, string data, Func<string, bool> probe)
        {
            bool uncertain = false;
            // Keep pairs within one deployment family. Two unrelated leftovers
            // should never count as proof of the installed operating system.
            if (Pair(windows, @"Setup\TaC9ProBrand\Install.ps1", @"Setup\TaC9ProBrand\Install.vbs", probe, ref uncertain)
                || Pair(windows, @"Setup\Scripts\Apply-TaC9-BeforeLogin.ps1", @"Setup\Scripts\TaC9_Run_BeforeLogin_Hidden.vbs", probe, ref uncertain)
                || Pair(programs, @"TaC9\OS First Entry\TaC9-OS-FirstEntry.exe", @"TaC9\OS First Entry\Register-LoginSplash.ps1", probe, ref uncertain)
                || Pair(data, @"TaC9\PostBoot\Initialize-TaC9-Ltsc.ps1", @"TaC9\PostBoot\TaC9_PostBoot_Runtimes_Brave_SYSTEM.xml", probe, ref uncertain))
                return "tac9";
            return uncertain ? "unknown" : "standard";
        }

        private static bool Pair(string root, string first, string second, Func<string, bool> probe, ref bool uncertain)
        {
            if (string.IsNullOrWhiteSpace(root) || !Path.IsPathRooted(root))
            {
                uncertain = true;
                return false;
            }
            bool a = Present(root, first, probe, ref uncertain);
            bool b = Present(root, second, probe, ref uncertain);
            if (a != b) uncertain = true;
            return a && b;
        }

        private static bool Present(string root, string name, Func<string, bool> probe, ref bool uncertain)
        {
            try { return probe(Path.Combine(root, name)); }
            catch (FileNotFoundException) { return false; }
            catch (DirectoryNotFoundException) { return false; }
            catch (UnauthorizedAccessException) { uncertain = true; }
            catch (System.Security.SecurityException) { uncertain = true; }
            catch (IOException) { uncertain = true; }
            return false;
        }
    }

    internal sealed class ShellMode
    {
        public string View { get; private set; }
        public string Title { get; private set; }
        public string RedirectAction { get; private set; }
        public bool Standalone { get; private set; }

        private static readonly HashSet<string> Views = new HashSet<string>(StringComparer.OrdinalIgnoreCase)
        {
            "home", "suite", "repair", "gpu", "installer", "mw4-network", "app-updater", "cleanup", "debloat", "islc", "health", "socials"
        };

        public static ShellMode Detect(string[] arguments)
        {
            string package = Environment.GetEnvironmentVariable("TAC9_PACKAGE_EXE", EnvironmentVariableTarget.Process);
            string name = Path.GetFileNameWithoutExtension(string.IsNullOrWhiteSpace(package) ? Process.GetCurrentProcess().MainModule.FileName : package).ToLowerInvariant();
            ShellMode mode = new ShellMode { View = "home", Title = "TaC-_-9s PC Optimization Suite", Standalone = false };
            if (name.Contains("windows")) { mode.View = "repair"; mode.Title = "TaC-_-9s Windows"; mode.Standalone = true; }
            else if (name.Contains("gpu")) { mode.View = "gpu"; mode.Title = "TaC-_-9s GPU Studio"; mode.Standalone = true; }
            else if (name.Contains("cod")) { mode.View = "installer"; mode.Title = "TaC-_-9s COD Config Installer"; mode.Standalone = true; }
            else if (name.Contains("debloat")) { mode.View = "debloat"; mode.Title = "TaC-_-9s Debloat Tool"; mode.Standalone = true; }
            else if (name.Contains("islc")) { mode.View = "islc"; mode.Title = "TaC-_-9s ISLC Setup"; mode.Standalone = true; }
            else if (name.Contains("social")) { mode.View = "socials"; mode.Title = "TaC-_-9s Socials"; mode.Standalone = true; }
            if (arguments.Contains("--health-after-sensor-setup", StringComparer.OrdinalIgnoreCase))
            {
                mode.View = "health";
            }
            else if (!mode.Standalone)
            {
                for (int i = 0; i < arguments.Length; i++)
                {
                    string value = arguments[i];
                    if (value.StartsWith("--view=", StringComparison.OrdinalIgnoreCase)) value = value.Substring(7);
                    else if (value.Equals("--view", StringComparison.OrdinalIgnoreCase) && i + 1 < arguments.Length) value = arguments[++i];
                    else continue;
                    if (Views.Contains(value)) mode.View = value.ToLowerInvariant();
                }
            }
            return mode;
        }
    }

    internal sealed class OperationRoute
    {
        public string Target { get; private set; }
        public string Action { get; private set; }
        public string DisplayName { get; private set; }
        public string CompletionMessage { get; private set; }
        public string Url { get; private set; }
        public bool Free { get; private set; }
        public bool Update { get; private set; }

        public static OperationRoute Resolve(string key)
        {
            string normalized = (key ?? string.Empty).Trim();
            if (normalized == "update") return Route(null, null, "TaC9 Update Center", "Update check complete.", true, true);
            if (normalized == "appUpdaterApply") return Route("appupdater", "update", "App Updater", "Review each selected app result.", false, false);
            if (normalized == "appUpdaterSetup") return Route("appupdater", "setup", "WinGet setup", "Review the setup result, then scan again.", false, false);
            if (normalized == "appUpdaterOpenLogs") return Route("appupdater", "open-logs", "App Updater logs", "The App Updater logs folder opened.", false, false);
            if (normalized == "windowsApplyCards") return Route("windows", "apply-cards", "Windows settings", "The selected Windows settings were applied.", false, false);
            if (normalized == "windowsSetStartupApp") return Route("windows", "set-startup-app", "Startup app", "Startup app state was verified.", true, false);
            if (normalized == "windowsSetScheduledTask") return Route("windows", "set-scheduled-task", "Scheduled task", "Scheduled task state was verified.", true, false);
            if (normalized == "windowsSetPreference") return Route("windows", "set-preference", "Windows preference", "Windows preference was verified.", true, false);
            if (normalized == "windowsApplyNicGaming") return Route("windows", "apply-nic-gaming", "Gaming Network", "Network adapter settings applied.", true, false);
            if (normalized == "windowsLaunchMw4") return Route("windows", "launch-mw4", "Gaming Network", "Call of Duty launch requested.", true, false);
            if (normalized == "windowsRestoreNicGaming") return Route("windows", "restore-nic-gaming", "Gaming Network", "Previous adapter settings restored.", true, false);
            if (normalized == "windowsResetNicTeredo") return Route("windows", "enable-nic-teredo", "Gaming Network", "Teredo client setting verified.", true, false);
            if (normalized == "windowsRestoreNicTeredo") return Route("windows", "restore-nic-teredo", "Gaming Network", "Previous Teredo mode restored.", true, false);
            if (normalized == "windowsRestoreCard") return Route("windows", "restore-card", "Windows setting restore", "The selected first-seen settings were restored.", false, false);
            if (normalized == "windowsApplySetting") return Route("windows", "apply-setting", "Windows setting", "The selected setting was applied and checked.", false, false);
            if (normalized == "windowsRestoreSetting") return Route("windows", "restore-setting", "Windows setting restore", "The selected first-seen setting was restored and checked.", false, false);
            if (normalized == "windowsApplyServices") return Route("windows", "apply-services", "Services profile", "The selected service settings were applied.", false, false);
            if (normalized == "windowsServiceControl") return Route("windows", "service-control", "Service setting", "The service setting was applied.", false, false);
            if (normalized == "windowsApplyRegistry") return Route("windows", "apply-registry", "Advanced registry setting", "The advanced registry setting was applied.", false, false);
            if (normalized == "windowsApplyPersonal") return Route("windows", "apply-personal", "TaC9 Personal Settings", "Personal Settings were applied.", false, false);
            if (normalized == "windowsApplyPersonalTweak") return Route("windows", "apply-personal-tweak", "Personal Settings tweak", "The selected tweak was applied.", true, false);
            if (normalized == "windowsResetPersonalTweak") return Route("windows", "reset-personal-tweak", "Personal Settings tweak", "The selected tweak was reset to its Windows default.", true, false);
            if (normalized == "windowsUndoPersonalTweak") return Route("windows", "undo-personal-tweak", "Personal Settings tweak", "The selected tweak was restored.", true, false);
            if (normalized == "windowsValorantRepair") return Route("windows", "valorant-repair", "VALORANT Windows repair", "Review the latest checks and restart Windows if requested.", false, false);
            if (normalized == "windowsValorantRestore") return Route("windows", "valorant-restore", "Restore VALORANT repair backup", "Review the restored settings and restart Windows if requested.", false, false);
            if (normalized == "windowsCacheCleanup") return Route("windows", "cache-cleanup", "Full System Cleanup", "Full System Cleanup finished. Review each result in the activity log.", false, false);
            if (normalized == "windowsCleanupSelected") return Route("windows", "cleanup-selected", "Cleanup", "Selected cleanup finished. Review files removed and skipped in the report.", true, false);
            if (normalized == "windowsCleanupOpenFolder") return Route("windows", "cleanup-open-folder", "Cleanup folder", "The selected cleanup folder opened.", true, false);
            if (normalized == "windowsRestorePersonal") return Route("windows", "restore-personal", "Personal Settings restore", "The latest validated Personal Settings backup was restored.", false, false);
            if (normalized == "dismCheck") return Route("windows", "dism-check", "DISM CheckHealth", "Windows checked for previously recorded corruption.", false, false);
            if (normalized == "dismScan") return Route("windows", "dism-scan", "DISM ScanHealth", "Windows scanned its component store.", false, false);
            if (normalized == "sfcVerify") return Route("windows", "sfc-verify", "SFC VerifyOnly", "Windows verified its protected files.", false, false);
            if (normalized == "repairFull") return Route("windows", "repair-full", "DISM + SFC Full Repair", "DISM and SFC completed and their exit states were verified.", false, false);
            if (normalized == "dism") return Route("windows", "dism", "DISM RestoreHealth", "DISM RestoreHealth completed and its exit state was verified.", false, false);
            if (normalized == "sfc") return Route("windows", "sfc", "SFC Scannow", "SFC Scannow completed and its exit state was verified.", false, false);
            if (normalized == "windowsLogs") return Route("windows", "open-logs", "Windows logs", "The TaC9 Windows logs folder opened.", false, false);
            if (normalized == "gpu") return Route("gpu", "auto-start", "Automatic GPU Debloat", "The automatic GPU workflow reached its next verified stage.", false, false);
            if (normalized == "gpuChoose") return Route("gpu", "auto-select", "Automatic GPU Debloat - Choose Driver", "Selected-driver GPU Debloat completed.", false, false);
            if (normalized == "gpuRestore") return Route("gpu", "gpu-restore", "Restore GPU backup", "GPU recovery step completed.", false, false);
            if (normalized == "npi") return Route("gpu", "npi", "NVIDIA profile apply", "The bundled NVIDIA profile was imported and saved.", true, false);
            if (normalized == "ncp") return Route("gpu", "ncp", "NVIDIA Control Panel", "NVIDIA Control Panel was requested.", false, false);
            if (normalized == "npiOpen") return Route("gpu", "npi-open", "NVIDIA Profile Inspector", "The current portable NVIDIA Profile Inspector was opened.", false, false);
            if (normalized == "cod") return Route("cod", "apply", "COD configuration", "The selected COD configuration was installed and verified.", true, false);
            if (normalized == "codRestore") return Route("cod", "restore", "COD configuration restore", "The selected COD configuration was restored.", true, false);
            if (normalized == "codOpenFolder") return Route("cod", "open-folder", "COD config folder", "The selected COD config folder opened.", true, false);
            if (normalized == "debloatApply") return Route("debloat", "uninstall", "Protected Debloat", "The selected applications were processed.", false, false);
            if (normalized == "debloatCleanup") return Route("debloat", "cleanup", "Leftover cleanup", "The approved leftover items were removed.", false, false);
            if (normalized == "debloatLogs") return Route("debloat", "open-logs", "Debloat logs", "The Debloat logs folder opened.", false, false);
            if (normalized == "islcFresh") return Route("islc", "fresh", "Fresh Open ISLC", "The current portable ISLC workspace opened.", false, false);
            if (normalized == "islc") return Route("islc", "auto", "ISLC Auto Detect", "The detected RAM profile workflow finished.", false, false);
            if (normalized == "islc16") return Route("islc", "16", "ISLC 16 GB Profile", "The verified 16 GB workflow finished.", false, false);
            if (normalized == "islc32") return Route("islc", "32", "ISLC 32 GB Profile", "The verified 32 GB workflow finished.", false, false);
            if (normalized == "islc64") return Route("islc", "64", "ISLC 64 GB Profile", "The verified 64 GB workflow finished.", false, false);
            if (normalized == "islcOpen") return Route("islc", "open", "ISLC", "ISLC was brought to the foreground.", false, false);
            if (normalized == "islcRevert") return Route("islc", "revert", "ISLC Revert", "The startup revert action finished.", false, false);
            if (normalized == "islcGuide") return Route("islc", "guide", "ISLC Guide", "The current guide folder opened.", false, false);
            if (normalized == "socialDiscord") return UrlRoute("TaC9 Discord", "https://discord.gg/3nrUffpVzt");
            if (normalized == "socialTikTok") return UrlRoute("TaC9 TikTok", "https://www.tiktok.com/@tac._.9?is_from_webapp=1&sender_device=pc");
            if (normalized == "socialYouTube") return UrlRoute("TaC9 YouTube", "https://youtube.com/@tac9-fps?si=Eocp_l7crr12Suwj");
            if (normalized == "socialX") return UrlRoute("TaC9 on X", "https://x.com/TaC__9");
            if (normalized == "socialFacebook") return UrlRoute("TaC9 Facebook", "https://www.facebook.com/share/1GVHeETcHX/");
            if (normalized == "socialGitHub") return UrlRoute("TaC9 GitHub", "https://github.com/Tac-9-Pc-Optimizations");
            return null;
        }

        public static OperationRoute ResolveQuery(string key)
        {
            string normalized = (key ?? string.Empty).Trim();
            if (normalized == "windowsCatalog") return Route("windows", "query-catalog", "Windows controls", "Windows controls loaded.", false, false);
            if (normalized == "windowsStartupApps") return Route("windows", "query-startup-apps", "Startup apps", "Startup apps loaded.", true, false);
            if (normalized == "windowsScheduledTasks") return Route("windows", "query-scheduled-tasks", "Scheduled tasks", "Scheduled tasks loaded.", true, false);
            if (normalized == "windowsPreferences") return Route("windows", "query-preferences", "Windows preferences", "Windows preferences loaded.", true, false);
            if (normalized == "windowsNicGaming") return Route("windows", "query-nic-gaming", "Gaming Network", "Adapter drivers loaded.", true, false);
            if (normalized == "windowsNicGameSession") return Route("windows", "query-nic-game-session", "Gaming Network", "Gaming connection session recorded.", true, false);
            if (normalized == "windowsNicConnection") return Route("windows", "query-nic-connection", "Gaming Network", "Windows connection settings loaded.", true, false);
            if (normalized == "windowsTestNicConnection") return Route("windows", "query-nic-path-test", "Gaming Network", "Connection test finished.", true, false);
            if (normalized == "appUpdaterScan") return Route("appupdater", "scan", "App Updater scan", "App scan finished. Review available updates.", false, false);
            if (normalized == "appUpdaterExclusions") return Route("appupdater", "exclude", "App Updater exclusions", "App exclusion saved.", false, false);
            if (normalized == "windowsCardSettings") return Route("windows", "query-card-settings", "Live Windows settings", "Live Windows settings loaded.", false, false);
            if (normalized == "windowsServices") return Route("windows", "query-services", "Services profile", "Services loaded.", false, false);
            if (normalized == "windowsRegistry") return Route("windows", "query-registry", "Advanced Registry", "Advanced Registry controls loaded.", false, false);
            if (normalized == "windowsPersonal") return Route("windows", "query-personal", "Personal Settings", "Personal Settings loaded.", false, false);
            if (normalized == "windowsPersonalTweaks") return Route("windows", "query-personal-tweaks", "Personal Settings tweaks", "Personal Settings tweaks loaded.", true, false);
            if (normalized == "windowsValorantCheck") return Route("windows", "query-valorant-check", "VALORANT Checker", "VALORANT checks finished. Review each result.", false, false);
            if (normalized == "windowsCleanupScan") return Route("windows", "query-cleanup-scan", "Cleanup scan", "Cleanup scan finished. Select the items you want to remove.", true, false);
            if (normalized == "gpuState") return Route("gpu", "query-state", "GPU Studio", "GPU state loaded.", true, false);
            if (normalized == "islcState") return Route("islc", "query-state", "ISLC Setup", "ISLC state loaded.", false, false);
            if (normalized == "debloatApps") return Route("debloat", "query-apps", "Debloat Tool", "Installed applications loaded.", false, false);
            if (normalized == "codState") return Route("cod", "query", "COD Config Installer", "COD configuration state loaded.", true, false);
            return null;
        }

        private static OperationRoute Route(string target, string action, string displayName, string completion, bool free, bool update)
        {
            return new OperationRoute { Target = target, Action = action, DisplayName = displayName, CompletionMessage = completion, Free = free, Update = update };
        }

        private static OperationRoute UrlRoute(string displayName, string url)
        {
            return new OperationRoute { DisplayName = displayName, CompletionMessage = "Official link opened.", Url = url, Free = true };
        }
    }

    internal sealed class HardwareInfo
    {
        [DllImport("kernel32.dll")]
        [return: MarshalAs(UnmanagedType.Bool)]
        private static extern bool GetPhysicallyInstalledSystemMemory(out long totalMemoryInKilobytes);

        private string cpuName = "Processor unavailable";
        private int cores;
        private int threads;
        private string gpuName = "Graphics unavailable";
        private string gpuDriver = "Unknown driver";
        private string board = "Motherboard unavailable";
        private string boardFull = "Motherboard unavailable";
        private string memory = "Memory unavailable";
        private string memoryFull = "Memory unavailable";
        private long memoryGigabytes;
        private string bios = "BIOS unavailable";
        private string biosFull = "BIOS unavailable";
        private string os = "Windows unavailable";
        private string osFull = "Windows unavailable";

        public static HardwareInfo Detect()
        {
            HardwareInfo info = DetectBasic();
            try
            {
                using (ManagementObjectSearcher searcher = CreateSearcher("SELECT Name,NumberOfCores,NumberOfLogicalProcessors FROM Win32_Processor"))
                using (ManagementObjectCollection results = searcher.Get())
                {
                    ManagementObject cpu = results.Cast<ManagementObject>().FirstOrDefault();
                    if (cpu != null)
                    {
                        info.cpuName = Clean(Convert.ToString(cpu["Name"], CultureInfo.InvariantCulture));
                        info.cores = Convert.ToInt32(cpu["NumberOfCores"], CultureInfo.InvariantCulture);
                        info.threads = Convert.ToInt32(cpu["NumberOfLogicalProcessors"], CultureInfo.InvariantCulture);
                    }
                }
            }
            catch { }

            try
            {
                using (ManagementObjectSearcher searcher = CreateSearcher("SELECT Name,DriverVersion,AdapterRAM,PNPDeviceID FROM Win32_VideoController"))
                using (ManagementObjectCollection results = searcher.Get())
                {
                    ManagementObject gpu = results.Cast<ManagementObject>()
                        .Where(item => GpuSelectionScore(item) > int.MinValue)
                        .OrderByDescending(GpuSelectionScore)
                        .FirstOrDefault();
                    if (gpu != null)
                    {
                        info.gpuName = Clean(Convert.ToString(gpu["Name"], CultureInfo.InvariantCulture));
                        info.gpuDriver = FormatGpuDriver(info.gpuName, Convert.ToString(gpu["DriverVersion"], CultureInfo.InvariantCulture));
                    }
                }
            }
            catch { }

            try
            {
                using (ManagementObjectSearcher searcher = CreateSearcher("SELECT Manufacturer,Product,Version FROM Win32_BaseBoard"))
                using (ManagementObjectCollection results = searcher.Get())
                {
                    ManagementObject item = results.Cast<ManagementObject>().FirstOrDefault();
                    if (item != null)
                    {
                        string manufacturer = Clean(Convert.ToString(item["Manufacturer"], CultureInfo.InvariantCulture));
                        string product = Clean(Convert.ToString(item["Product"], CultureInfo.InvariantCulture));
                        string version = Clean(Convert.ToString(item["Version"], CultureInfo.InvariantCulture));
                        info.board = JoinNonEmpty(" ", manufacturer, product);
                        info.boardFull = JoinNonEmpty(" · ", info.board, version);
                    }
                }
            }
            catch { }

            try
            {
                ulong total = 0;
                List<string> manufacturers = new List<string>();
                uint speed = 0;
                int dimms = 0;
                ushort memoryType = 0;
                List<string> partNumbers = new List<string>();
                using (ManagementObjectSearcher searcher = CreateSearcher("SELECT Capacity,Manufacturer,PartNumber,ConfiguredClockSpeed,Speed,SMBIOSMemoryType FROM Win32_PhysicalMemory"))
                using (ManagementObjectCollection results = searcher.Get())
                {
                    foreach (ManagementObject item in results)
                    {
                        dimms++;
                        total += Convert.ToUInt64(item["Capacity"], CultureInfo.InvariantCulture);
                        string maker = Clean(Convert.ToString(item["Manufacturer"], CultureInfo.InvariantCulture));
                        if (!string.IsNullOrWhiteSpace(maker) && !manufacturers.Contains(maker)) manufacturers.Add(maker);
                        string part = Clean(Convert.ToString(item["PartNumber"], CultureInfo.InvariantCulture));
                        if (!string.IsNullOrWhiteSpace(part) && !partNumbers.Contains(part)) partNumbers.Add(part);
                        uint configured = item["ConfiguredClockSpeed"] == null ? 0 : Convert.ToUInt32(item["ConfiguredClockSpeed"], CultureInfo.InvariantCulture);
                        uint rated = item["Speed"] == null ? 0 : Convert.ToUInt32(item["Speed"], CultureInfo.InvariantCulture);
                        speed = Math.Max(speed, configured > 0 ? configured : rated);
                        ushort detectedType = item["SMBIOSMemoryType"] == null ? (ushort)0 : Convert.ToUInt16(item["SMBIOSMemoryType"], CultureInfo.InvariantCulture);
                        if (detectedType > 0) memoryType = detectedType;
                    }
                }
                long gigabytes = (long)Math.Round(total / 1073741824.0);
                info.memoryGigabytes = gigabytes;
                string generation = FormatMemoryType(memoryType);
                info.memory = JoinNonEmpty(" · ", gigabytes.ToString(CultureInfo.InvariantCulture) + " GB " + generation, speed > 0 ? speed.ToString(CultureInfo.InvariantCulture) + " MT/s" : null);
                info.memoryFull = JoinNonEmpty(" · ", info.memory, dimms > 0 ? dimms.ToString(CultureInfo.InvariantCulture) + " DIMM" + (dimms == 1 ? string.Empty : "s") : null, string.Join("/", manufacturers.ToArray()), string.Join("/", partNumbers.ToArray()));
            }
            catch { }

            try
            {
                using (ManagementObjectSearcher searcher = CreateSearcher("SELECT SMBIOSBIOSVersion,Manufacturer,ReleaseDate FROM Win32_BIOS"))
                using (ManagementObjectCollection results = searcher.Get())
                {
                    ManagementObject item = results.Cast<ManagementObject>().FirstOrDefault();
                    if (item != null)
                    {
                        string version = Clean(Convert.ToString(item["SMBIOSBIOSVersion"], CultureInfo.InvariantCulture));
                        string manufacturer = Clean(Convert.ToString(item["Manufacturer"], CultureInfo.InvariantCulture));
                        string rawDate = Convert.ToString(item["ReleaseDate"], CultureInfo.InvariantCulture);
                        string date = FormatWmiDate(rawDate);
                        info.bios = JoinNonEmpty(" · ", manufacturer, version);
                        info.biosFull = JoinNonEmpty(" · ", info.bios, date);
                    }
                }
            }
            catch { }

            try
            {
                string caption = null;
                using (ManagementObjectSearcher searcher = CreateSearcher("SELECT Caption FROM Win32_OperatingSystem"))
                using (ManagementObjectCollection results = searcher.Get())
                {
                    ManagementObject item = results.Cast<ManagementObject>().FirstOrDefault();
                    if (item != null) caption = Clean(Convert.ToString(item["Caption"], CultureInfo.InvariantCulture)).Replace("Microsoft ", string.Empty);
                }
                string displayVersion;
                string build;
                string ubr;
                using (RegistryKey key = Registry.LocalMachine.OpenSubKey(@"SOFTWARE\Microsoft\Windows NT\CurrentVersion"))
                {
                    displayVersion = Convert.ToString(key == null ? null : key.GetValue("DisplayVersion"), CultureInfo.InvariantCulture);
                    build = Convert.ToString(key == null ? null : key.GetValue("CurrentBuildNumber"), CultureInfo.InvariantCulture);
                    ubr = Convert.ToString(key == null ? null : key.GetValue("UBR"), CultureInfo.InvariantCulture);
                }
                string completeBuild = string.IsNullOrWhiteSpace(ubr) ? build : build + "." + ubr;
                info.os = JoinNonEmpty(" · ", caption, completeBuild);
                info.osFull = JoinNonEmpty(" · ", caption, displayVersion, completeBuild);
            }
            catch { }

            return info;
        }

        public static HardwareInfo DetectBasic()
        {
            HardwareInfo info = new HardwareInfo();
            info.threads = Environment.ProcessorCount;

            try
            {
                using (RegistryKey key = Registry.LocalMachine.OpenSubKey(@"HARDWARE\DESCRIPTION\System\CentralProcessor\0"))
                {
                    string value = RegistryText(key, "ProcessorNameString");
                    if (!string.IsNullOrWhiteSpace(value)) info.cpuName = value;
                }
            }
            catch { }

            try
            {
                using (RegistryKey key = Registry.LocalMachine.OpenSubKey(@"HARDWARE\DESCRIPTION\System\BIOS"))
                {
                    string boardMaker = RegistryText(key, "BaseBoardManufacturer");
                    string boardProduct = RegistryText(key, "BaseBoardProduct");
                    string boardVersion = RegistryText(key, "BaseBoardVersion");
                    info.board = JoinNonEmpty(" ", boardMaker, boardProduct);
                    info.boardFull = JoinNonEmpty(" · ", info.board, boardVersion);

                    string biosMaker = RegistryText(key, "BIOSVendor");
                    string biosVersion = RegistryText(key, "BIOSVersion");
                    string biosDate = RegistryText(key, "BIOSReleaseDate");
                    info.bios = JoinNonEmpty(" · ", biosMaker, biosVersion);
                    info.biosFull = JoinNonEmpty(" · ", info.bios, biosDate);
                }
            }
            catch { }

            try
            {
                long totalKilobytes;
                if (GetPhysicallyInstalledSystemMemory(out totalKilobytes) && totalKilobytes > 0)
                {
                    info.memoryGigabytes = (long)Math.Round(totalKilobytes / 1048576.0);
                    info.memory = info.memoryGigabytes.ToString(CultureInfo.InvariantCulture) + " GB RAM";
                    info.memoryFull = info.memory;
                }
            }
            catch { }

            try
            {
                using (RegistryKey video = Registry.LocalMachine.OpenSubKey(@"SYSTEM\CurrentControlSet\Control\Video"))
                {
                    if (video != null)
                    {
                        string bestName = null;
                        string bestDriver = null;
                        int bestScore = int.MinValue;
                        foreach (string adapter in video.GetSubKeyNames())
                        {
                            using (RegistryKey key = video.OpenSubKey(adapter + @"\0000"))
                            {
                                string name = RegistryText(key, "DriverDesc");
                                string deviceId = RegistryText(key, "MatchingDeviceId");
                                int score = GpuNameSelectionScore(name, deviceId);
                                if (score <= bestScore) continue;
                                bestScore = score;
                                bestName = name;
                                bestDriver = RegistryText(key, "DriverVersion");
                            }
                        }
                        if (bestScore > int.MinValue)
                        {
                            info.gpuName = bestName;
                            info.gpuDriver = FormatGpuDriver(bestName, bestDriver);
                        }
                    }
                }
            }
            catch { }

            try
            {
                using (RegistryKey key = Registry.LocalMachine.OpenSubKey(@"SOFTWARE\Microsoft\Windows NT\CurrentVersion"))
                {
                    string product = RegistryText(key, "ProductName").Replace("Microsoft ", string.Empty);
                    string displayVersion = RegistryText(key, "DisplayVersion");
                    string build = RegistryText(key, "CurrentBuildNumber");
                    string ubr = RegistryText(key, "UBR");
                    string completeBuild = string.IsNullOrWhiteSpace(ubr) ? build : build + "." + ubr;
                    info.os = JoinNonEmpty(" · ", product, completeBuild);
                    info.osFull = JoinNonEmpty(" · ", product, displayVersion, completeBuild);
                }
            }
            catch { }

            return info;
        }

        public static HardwareInfo FromDictionary(IDictionary<string, string> values)
        {
            if (values == null || values.Count == 0) return null;
            HardwareInfo info = DetectBasic();
            info.cpuName = DictionaryValue(values, "cpuName", info.cpuName);
            info.gpuName = DictionaryValue(values, "gpuName", info.gpuName);
            info.gpuDriver = DictionaryValue(values, "gpuDriver", info.gpuDriver);
            info.board = DictionaryValue(values, "board", info.board);
            info.boardFull = DictionaryValue(values, "boardFull", info.boardFull);
            info.memory = DictionaryValue(values, "memory", info.memory);
            info.memoryFull = DictionaryValue(values, "memoryFull", info.memoryFull);
            info.bios = DictionaryValue(values, "bios", info.bios);
            info.biosFull = DictionaryValue(values, "biosFull", info.biosFull);
            info.os = DictionaryValue(values, "os", info.os);
            info.osFull = DictionaryValue(values, "osFull", info.osFull);

            int parsedInteger;
            long parsedLong;
            if (int.TryParse(DictionaryValue(values, "cores", string.Empty), NumberStyles.Integer, CultureInfo.InvariantCulture, out parsedInteger)) info.cores = parsedInteger;
            if (int.TryParse(DictionaryValue(values, "threads", string.Empty), NumberStyles.Integer, CultureInfo.InvariantCulture, out parsedInteger)) info.threads = parsedInteger;
            if (long.TryParse(DictionaryValue(values, "memoryGigabytes", string.Empty), NumberStyles.Integer, CultureInfo.InvariantCulture, out parsedLong)) info.memoryGigabytes = parsedLong;
            return info;
        }

        public string MemoryGigabytes
        {
            get { return memoryGigabytes > 0 ? memoryGigabytes.ToString(CultureInfo.InvariantCulture) : string.Empty; }
        }

        public Dictionary<string, string> ToDictionary()
        {
            string compactTopology = cores > 0 ? cores + "C/" + threads + "T" : threads > 0 ? threads + "T" : null;
            string fullTopology = cores > 0 ? cores + " cores / " + threads + " threads" : threads > 0 ? threads + " threads" : null;
            string cpu = JoinNonEmpty(" · ", cpuName, compactTopology);
            string gpu = JoinNonEmpty(" · ", gpuName.Replace("NVIDIA ", string.Empty), gpuDriver);
            Dictionary<string, string> result = new Dictionary<string, string>();
            result["cpu"] = cpu;
            result["cpuFull"] = JoinNonEmpty(" · ", cpuName, fullTopology);
            result["cpuName"] = cpuName;
            result["cores"] = cores.ToString(CultureInfo.InvariantCulture);
            result["threads"] = threads.ToString(CultureInfo.InvariantCulture);
            result["gpu"] = gpu;
            result["gpuFull"] = JoinNonEmpty(" · ", gpuName, "Driver " + gpuDriver);
            result["gpuName"] = gpuName;
            result["gpuDriver"] = gpuDriver;
            result["board"] = board;
            result["boardFull"] = boardFull;
            result["memory"] = memory;
            result["memoryFull"] = memoryFull;
            result["memoryGigabytes"] = memoryGigabytes.ToString(CultureInfo.InvariantCulture);
            result["bios"] = bios;
            result["biosFull"] = biosFull;
            result["os"] = os;
            result["osFull"] = osFull;
            int scanDetected = 0;
            if (IsDetected(cpuName)) scanDetected++;
            if (cores > 0 && threads > 0) scanDetected++;
            if (IsDetected(gpuName)) scanDetected++;
            if (IsDetected(gpuDriver)) scanDetected++;
            if (IsDetected(boardFull)) scanDetected++;
            if (IsDetected(memoryFull)) scanDetected++;
            if (IsDetected(biosFull)) scanDetected++;
            if (IsDetected(osFull)) scanDetected++;
            result["scanDetected"] = scanDetected.ToString(CultureInfo.InvariantCulture);
            result["scanTotal"] = "8";
            result["scanScore"] = Math.Round((scanDetected / 8.0) * 100.0, MidpointRounding.AwayFromZero).ToString(CultureInfo.InvariantCulture);
            return result;
        }

        private static ManagementObjectSearcher CreateSearcher(string query)
        {
            ManagementObjectSearcher searcher = new ManagementObjectSearcher(query);
            searcher.Options.Timeout = TimeSpan.FromSeconds(2);
            searcher.Options.ReturnImmediately = true;
            return searcher;
        }

        private static string RegistryText(RegistryKey key, string name)
        {
            if (key == null) return string.Empty;
            object value = key.GetValue(name, null);
            string[] values = value as string[];
            if (values != null) return Clean(string.Join(" ", values));
            return Clean(Convert.ToString(value, CultureInfo.InvariantCulture));
        }

        private static string DictionaryValue(IDictionary<string, string> values, string key, string fallback)
        {
            string value;
            return values != null && values.TryGetValue(key, out value) && !string.IsNullOrWhiteSpace(value) ? value : fallback;
        }

        private static bool IsDetected(string value)
        {
            if (string.IsNullOrWhiteSpace(value)) return false;
            string normalized = value.Trim().ToLowerInvariant();
            return !normalized.Contains("unavailable") && !normalized.StartsWith("unknown", StringComparison.Ordinal);
        }

        private static string FormatNvidiaDriver(string value)
        {
            Version version;
            if (Version.TryParse(value, out version) && version.Build >= 10 && version.Revision >= 0)
            {
                int major = ((version.Build - 10) * 100) + (version.Revision / 100);
                int minor = version.Revision % 100;
                if (major > 0) return major.ToString(CultureInfo.InvariantCulture) + "." + minor.ToString("00", CultureInfo.InvariantCulture);
            }
            return string.IsNullOrWhiteSpace(value) ? "Unknown driver" : value;
        }

        internal static string FormatGpuDriver(string gpuName, string value)
        {
            if (!string.IsNullOrWhiteSpace(gpuName) && gpuName.IndexOf("NVIDIA", StringComparison.OrdinalIgnoreCase) >= 0)
                return FormatNvidiaDriver(value);
            return string.IsNullOrWhiteSpace(value) ? "Unknown driver" : Clean(value);
        }

        private static int GpuSelectionScore(ManagementBaseObject item)
        {
            if (item == null) return int.MinValue;
            string name = Clean(Convert.ToString(item["Name"], CultureInfo.InvariantCulture));
            string deviceId = Clean(Convert.ToString(item["PNPDeviceID"], CultureInfo.InvariantCulture));
            int score = GpuNameSelectionScore(name, deviceId);
            if (score == int.MinValue) return score;
            try
            {
                ulong adapterBytes = Convert.ToUInt64(item["AdapterRAM"], CultureInfo.InvariantCulture);
                score += (int)Math.Min(64UL, adapterBytes / (1024UL * 1024UL * 1024UL));
            }
            catch { }
            return score;
        }

        private static int GpuNameSelectionScore(string name, string deviceId)
        {
            if (string.IsNullOrWhiteSpace(name)) return int.MinValue;
            string normalized = name.ToLowerInvariant();
            if (normalized.Contains("microsoft basic") || normalized.Contains("remote display") ||
                normalized.Contains("indirect display") || normalized.Contains("virtual display") ||
                normalized.Contains("parsec") || normalized.Contains("mirage")) return int.MinValue;

            int score = 100;
            if (!string.IsNullOrWhiteSpace(deviceId) && deviceId.StartsWith("PCI", StringComparison.OrdinalIgnoreCase)) score += 80;
            if (normalized.Contains("geforce rtx")) score += 600;
            else if (normalized.Contains("geforce gtx")) score += 560;
            else if (normalized.Contains("nvidia")) score += 500;
            else if (normalized.Contains("radeon rx")) score += 600;
            else if (normalized.Contains("radeon")) score += 500;
            else if (normalized.Contains("intel") && normalized.Contains("arc")) score += 580;
            else if (normalized.Contains("intel")) score += 250;
            return score;
        }

        private static string FormatWmiDate(string value)
        {
            if (string.IsNullOrWhiteSpace(value) || value.Length < 8) return null;
            DateTime date;
            if (DateTime.TryParseExact(value.Substring(0, 8), "yyyyMMdd", CultureInfo.InvariantCulture, DateTimeStyles.None, out date)) return date.ToString("MMM d, yyyy", CultureInfo.InvariantCulture);
            return null;
        }

        internal static string FormatMemoryType(ushort value)
        {
            if (value == 20) return "DDR";
            if (value == 21) return "DDR2";
            if (value == 24) return "DDR3";
            if (value == 26) return "DDR4";
            if (value == 34) return "DDR5";
            return "RAM";
        }

        private static string JoinNonEmpty(string separator, params string[] values)
        {
            return string.Join(separator, values.Where(value => !string.IsNullOrWhiteSpace(value)).ToArray());
        }

        private static string Clean(string value)
        {
            if (string.IsNullOrWhiteSpace(value)) return string.Empty;
            return string.Join(" ", value.Trim().Split(new[] { ' ', '\t', '\r', '\n' }, StringSplitOptions.RemoveEmptyEntries));
        }
    }
}
