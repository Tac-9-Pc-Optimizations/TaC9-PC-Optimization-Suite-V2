using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Security.Principal;
using System.Text;
using System.Threading.Tasks;
using System.Windows;
using Microsoft.Win32;
using Microsoft.Win32.SafeHandles;

namespace TaC9.X3DCoreTester
{
    internal static class HealthSensorSupport
    {
        private static readonly object Sync = new object();
        private static DateTime checkedUtc;
        private static string version;
        private static bool installed, accessible, administrator;
        private static int accessError;
        public static bool RestartRequired;

        [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
        private static extern SafeFileHandle CreateFile(string name, uint access, uint share, IntPtr security, uint creation, uint flags, IntPtr template);

        public static Dictionary<string, object> Read(bool cpuTemperatureAvailable, string providerError)
        {
            lock (Sync)
            {
                if (DateTime.UtcNow - checkedUtc > TimeSpan.FromSeconds(5))
                {
                    version = null;
                    try
                    {
                        using (RegistryKey machine = RegistryKey.OpenBaseKey(RegistryHive.LocalMachine, RegistryView.Registry64))
                        using (RegistryKey key = machine.OpenSubKey(@"SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\PawnIO"))
                            if (key != null) version = Convert.ToString(key.GetValue("DisplayVersion"));
                    }
                    catch { }
                    using (WindowsIdentity identity = WindowsIdentity.GetCurrent())
                        administrator = new WindowsPrincipal(identity).IsInRole(WindowsBuiltInRole.Administrator);
                    using (SafeFileHandle handle = CreateFile(@"\\?\GLOBALROOT\Device\PawnIO", 3, 3, IntPtr.Zero, 3, 0, IntPtr.Zero))
                    {
                        accessible = !handle.IsInvalid;
                        accessError = accessible ? 0 : Marshal.GetLastWin32Error();
                    }
                    installed = accessible || !string.IsNullOrWhiteSpace(version);
                    checkedUtc = DateTime.UtcNow;
                }
                return Describe(installed, accessible, administrator, version, accessError, cpuTemperatureAvailable, RestartRequired, providerError);
            }
        }

        internal static Dictionary<string, object> Describe(bool installed, bool accessible, bool administrator, string version,
            int accessError, bool cpuTemperatureAvailable, bool restartRequired, string providerError)
        {
            string state = "ready", title = "CPU sensors available", detail = "Supported CPU readings are being reported.";
            bool canInstall = false;
            Version installedVersion;
            bool outdated = Version.TryParse(version, out installedVersion) && installedVersion < new Version(2, 2, 0);
            if (restartRequired) { state = "restart"; title = "Sensor setup finished"; detail = "Close and reopen TaC9 to initialize CPU sensors. If the installer requested a Windows restart, complete it first."; }
            else if (!administrator) { state = "elevation"; title = "CPU sensors need administrator access"; detail = "Reopen the suite as administrator. Windows security settings do not need to be disabled."; }
            else if (!installed) { state = "missing"; title = "CPU sensor support is not installed"; detail = "The PawnIO hardware-access driver is missing. CPU temperatures, voltage, power, and some clocks need this separate signed component."; canInstall = true; }
            else if (outdated) { state = "outdated"; title = "CPU sensor support needs an update"; detail = "PawnIO " + version + " is older than the bundled and tested 2.2.0 driver. Run sensor setup, then close and reopen TaC9; restart Windows if requested."; canInstall = true; }
            else if (!accessible) { state = "blocked"; title = "CPU sensor driver is unavailable"; detail = "PawnIO is installed but its device cannot be opened. Restart Windows if setup is pending, or inspect the exported sensor diagnostics. Keep Windows security protections enabled."; }
            else if (!cpuTemperatureAvailable) { state = "limited"; title = "CPU sensor coverage is limited"; detail = "Hardware access is available, but no CPU temperature was reported. Other available readings remain active; CPU and firmware support varies by provider."; }
            return new Dictionary<string, object> {
                { "state", state }, { "title", title }, { "detail", detail }, { "canInstall", canInstall },
                { "driverInstalled", installed }, { "driverAccessible", accessible }, { "driverVersion", version },
                { "administrator", administrator }, { "driverAccessError", accessError },
                { "cpuTemperatureAvailable", cpuTemperatureAvailable }, { "providerError", providerError }
            };
        }

        public static void Invalidate() { lock (Sync) checkedUtc = DateTime.MinValue; }
    }
}

namespace TaC9.PremiumSuite
{
    internal sealed class CpuSensorSetupResult
    {
        public bool Success, Declined, WindowsRestart;
        public string Message;
    }

    internal sealed class CpuSensorSetupFlow
    {
        public bool Busy { get; private set; }
        public bool AutomaticPromptShown { get; private set; }

        public bool TryAutomaticPrompt(IDictionary<string, object> support, bool healthView, bool prepared, bool otherOperation)
        {
            if (AutomaticPromptShown || Busy || !healthView || !prepared || otherOperation || !NeedsSetup(support)) return false;
            AutomaticPromptShown = true;
            return true;
        }

        internal static bool NeedsSetup(IDictionary<string, object> support)
        {
            object state, install, admin;
            return support != null && support.TryGetValue("state", out state) &&
                (Equals(state, "missing") || Equals(state, "outdated")) &&
                support.TryGetValue("canInstall", out install) && Equals(install, true) &&
                support.TryGetValue("administrator", out admin) && Equals(admin, true);
        }

        public async Task<CpuSensorSetupResult> RunAsync(Func<bool> confirm, Func<Task<int>> install, Func<IDictionary<string, object>> verify)
        {
            if (Busy) return new CpuSensorSetupResult { Message = "CPU sensor setup is already running." };
            Busy = true;
            AutomaticPromptShown = true;
            try
            {
                if (!confirm()) return new CpuSensorSetupResult { Declined = true, Message = "Sensor setup was skipped. You can run Set Up CPU Sensors later." };
                int exit = await install();
                if (exit != 0 && exit != 3010) throw new InvalidOperationException("Sensor setup returned Windows error " + exit + ". No security settings were changed.");
                var status = verify();
                object value;
                if (!status.TryGetValue("driverInstalled", out value) || !Equals(value, true))
                    throw new InvalidOperationException("Setup exited, but the driver installation could not be verified." + (exit == 3010 ? " Windows requested a restart; restart manually and check again." : " No app restart was started."));
                if (exit == 3010) return new CpuSensorSetupResult { Success = true, WindowsRestart = true,
                    Message = "CPU sensor support installed. Windows requires a restart. Save your work and restart Windows manually, then reopen TaC9." };
                Version version;
                if (!status.TryGetValue("driverVersion", out value) || !Version.TryParse(Convert.ToString(value), out version) || version < new Version(2, 2, 0))
                    throw new InvalidOperationException("The installed PawnIO version could not be verified as 2.2.0 or newer. No app restart was started.");
                if (!status.TryGetValue("driverAccessible", out value) || !Equals(value, true))
                    throw new InvalidOperationException("PawnIO is installed, but Windows has not made its device available. Keep security protections enabled. Restart Windows manually if setup is pending, then reopen TaC9.");
                return new CpuSensorSetupResult { Success = true, Message = "CPU sensor support installed and verified. Restart TaC9 to initialize its sensor provider." };
            }
            catch (Exception error) { return new CpuSensorSetupResult { Message = error.Message }; }
            finally { Busy = false; }
        }
    }

    internal sealed partial class PremiumShellWindow
    {
        private bool sensorSupportBusy;
        private bool sensorSupportCheckPending;
        private readonly CpuSensorSetupFlow sensorSetupFlow = new CpuSensorSetupFlow();
        private const string SensorInstallerHash = "1F519A22E47187F70A1379A48CA604981C4FCF694F4E65B734AAA74A9FBA3032";

        private async void PromptForCpuSensorsOnHealthEntry()
        {
            if (!startupRiskAccepted || IsV3Smoke || sensorSupportBusy || sensorSupportCheckPending || !startupPreparationComplete || activeView != "health" || closingForUpdate) return;
            sensorSupportCheckPending = true;
            try
            {
                await v3Presented.Task;
                var support = await Task.Run(() => TaC9.X3DCoreTester.HealthSensorSupport.Read(false, null));
                if (!IsLoaded || closingForUpdate) return;
                if (sensorSetupFlow.TryAutomaticPrompt(support, activeView == "health", startupPreparationComplete,
                    sensorSupportBusy || activeMaintenanceOperations > 0 || activeGatewayOperations > 0))
                    await InstallCpuSensorSupportAsync();
            }
            catch (Exception error)
            {
                Send(new Dictionary<string, object> { { "type", "sensorSupportResult" }, { "busy", false }, { "success", false }, { "message", error.Message } });
            }
            finally { sensorSupportCheckPending = false; }
        }

        private async void InstallCpuSensorSupport() { await InstallCpuSensorSupportAsync(); }

        private async Task InstallCpuSensorSupportAsync()
        {
            if (!startupRiskAccepted || sensorSupportBusy || IsV3Smoke || activeView != "health" || closingForUpdate) return;
            if (activeMaintenanceOperations > 0 || activeGatewayOperations > 0)
            {
                MessageBox.Show(this, "Wait for the current TaC9 operation to finish before installing CPU sensor support.", "TaC9 CPU Sensor Setup", MessageBoxButton.OK, MessageBoxImage.Information);
                return;
            }
            TaC9.X3DCoreTester.HealthSensorSupport.Invalidate();
            if (!CpuSensorSetupFlow.NeedsSetup(TaC9.X3DCoreTester.HealthSensorSupport.Read(false, null))) return;
            sensorSupportBusy = true;
            try
            {
                CpuSensorSetupResult result = await sensorSetupFlow.RunAsync(
                    () => MessageBox.Show(this,
                        "PC Health Center needs PawnIO to read supported CPU temperatures, voltage, power, and clock sensors.\n\nInstall the bundled, officially signed PawnIO 2.2.0 hardware-access driver now? It is a Windows kernel driver, not a separate monitoring app. It does not change BIOS, virtualization, fan, voltage, or Windows security settings.\n\nAfter successful setup, TaC9 will offer to restart so its sensors can initialize. Windows will not restart automatically.\n\nChoose No to continue without these readings; Set Up CPU Sensors remains available in PC Health Center.",
                        "TaC9 CPU Sensor Setup", MessageBoxButton.YesNo, MessageBoxImage.Information, MessageBoxResult.No) == MessageBoxResult.Yes,
                    async () =>
                    {
                        Send(new Dictionary<string, object> { { "type", "sensorSupportResult" }, { "busy", true }, { "message", "Verifying and installing the official sensor driver..." } });
                        cpuTelemetryTimer.Stop();
                        cpuTelemetryStarted = false;
                        await telemetryLifecycle.WaitAsync();
                        try
                        {
                            await Task.Run(() => cpuTelemetry.Dispose());
                            return await Task.Run(() => RunVerifiedSensorInstaller());
                        }
                        finally { telemetryLifecycle.Release(); }
                    },
                    () =>
                    {
                        TaC9.X3DCoreTester.HealthSensorSupport.Invalidate();
                        return TaC9.X3DCoreTester.HealthSensorSupport.Read(false, null);
                    });
                if (result.Success) TaC9.X3DCoreTester.HealthSensorSupport.RestartRequired = true;
                Send(new Dictionary<string, object> { { "type", "sensorSupportResult" }, { "busy", false }, { "success", result.Success }, { "message", result.Message } });
                if (result.Success && !result.WindowsRestart)
                {
                    if (MessageBox.Show(this, result.Message + "\n\nRestart TaC9 now and return to PC Health Center? Your saved settings are retained. Choose No to restart it later.",
                        "CPU Sensors Ready - Restart TaC9", MessageBoxButton.YesNo, MessageBoxImage.Information, MessageBoxResult.Yes) == MessageBoxResult.Yes)
                    {
                        // The verified outer launcher relaunches only after this child exits,
                        // avoiding its single-instance mutex and retaining the ownership chain.
                        sensorSupportBusy = false;
                        closingForUpdate = true;
                        Application.Current.Shutdown(23);
                    }
                }
                else if (!result.Declined) MessageBox.Show(this, result.Message, "TaC9 CPU Sensor Setup", MessageBoxButton.OK, result.Success ? MessageBoxImage.Information : MessageBoxImage.Warning);
            }
            catch (Exception error)
            {
                Send(new Dictionary<string, object> { { "type", "sensorSupportResult" }, { "busy", false }, { "success", false }, { "message", error.Message } });
            }
            finally
            {
                sensorSupportBusy = false;
                if (IsLoaded && !closingForUpdate) RefreshCpuTelemetryRequest();
            }
        }

        private int RunVerifiedSensorInstaller()
        {
            string installer = Path.Combine(runtimeRoot, "SensorSupport", "PawnIO_setup.exe");
            using (SHA256 sha = SHA256.Create())
            using (FileStream stream = File.OpenRead(installer))
                if (BitConverter.ToString(sha.ComputeHash(stream)).Replace("-", "") != SensorInstallerHash)
                    throw new InvalidDataException("The sensor installer failed its pinned integrity check.");
            string escaped = installer.Replace("'", "''");
            string verify = "$s=Get-AuthenticodeSignature -LiteralPath '" + escaped + "'; if($s.Status -ne 'Valid' -or $s.SignerCertificate.Subject -notmatch 'CN=namazso.eu'){exit 9};exit 0";
            using (Process check = Process.Start(new ProcessStartInfo(Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.System), @"WindowsPowerShell\v1.0\powershell.exe"),
                "-NoProfile -NonInteractive -EncodedCommand " + Convert.ToBase64String(Encoding.Unicode.GetBytes(verify))) { UseShellExecute = false, CreateNoWindow = true, WindowStyle = ProcessWindowStyle.Hidden }))
            {
                if (check == null) throw new InvalidOperationException("Windows did not start sensor-installer verification.");
                if (!check.WaitForExit(60000)) { check.Kill(); throw new TimeoutException("Sensor-installer signature validation timed out."); }
                if (check.ExitCode != 0) throw new InvalidDataException("Windows could not verify the official sensor-installer signature.");
            }
            using (Process setup = Process.Start(new ProcessStartInfo(installer, "-install -silent") { UseShellExecute = false, CreateNoWindow = true, WindowStyle = ProcessWindowStyle.Hidden }))
            {
                if (setup == null) throw new InvalidOperationException("Windows did not start CPU sensor setup.");
                setup.WaitForExit();
                return setup.ExitCode;
            }
        }
    }
}
