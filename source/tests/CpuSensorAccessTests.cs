using System;
using System.Collections;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Reflection;
using System.Runtime.CompilerServices;
using System.Threading;
using System.Web.Script.Serialization;
using LibreHardwareMonitor.Hardware;
using TaC9.X3DCoreTester;

internal static class CpuSensorAccessTests
{
    private static int count;
    private static void Check(bool valid, string name) { if (!valid) throw new Exception(name); count++; }
    private static int Main(string[] args)
    {
        TaC9.PremiumSuite.PremiumEmbeddedDependencies.Install();
        try { return Run(args); }
        catch (Exception error) { Console.Error.WriteLine(error); return 1; }
    }

    [MethodImpl(MethodImplOptions.NoInlining)]
    private static int Run(string[] args)
    {
        var missing = new CpuSensorAccess { moduleLoaded = false, providerType = "Amd17Cpu" };
        foreach (var kind in new[] { SensorType.Clock, SensorType.Power, SensorType.Voltage, SensorType.Temperature })
            Check(missing.InvalidReason(kind, "Core #1") != null, "Unloaded module must reject " + kind);
        Check(missing.InvalidReason(SensorType.Load, "CPU Total") == null, "Preserve Windows load without driver");
        Check(!new CpuRegisterCheck { hresult = 0, returnedWords = 0 }.success, "Empty successful HRESULT is a failed read");
        Check(!new CpuRegisterCheck { hresult = unchecked((int)0x80070005), returnedWords = 1 }.success, "Reject access denied");
        Check(new CpuRegisterCheck { hresult = 0, returnedWords = 1 }.success, "A real zero-valued register is not a failure");
        foreach (uint register in new[] { CpuSensorAccess.Pstate, CpuSensorAccess.Mperf, CpuSensorAccess.Aperf, CpuSensorAccess.PowerUnit, CpuSensorAccess.CoreEnergy, CpuSensorAccess.PackageEnergy })
        {
            var access = new CpuSensorAccess { moduleLoaded = true, providerType = "Amd17Cpu" };
            access.checks.Add(new CpuRegisterCheck { register = register.ToString("X8"), hresult = 0, returnedWords = 0 });
            Check(access.Failed, "Expose failure " + register);
            Check(access.InvalidReason(SensorType.Load, "CPU Total") == null, "Read failure preserves load");
            Check(access.InvalidReason(SensorType.Temperature, "Core (Tctl/Tdie)") == null, "MSR failure does not erase SMN temperature");
            if (register == CpuSensorAccess.Pstate) Check(access.InvalidReason(SensorType.Voltage, "Core #1 VID") != null, "Reject invalid VID");
            if (register == CpuSensorAccess.PackageEnergy) {
                Check(access.InvalidReason(SensorType.Power, "Package") != null, "Reject failed package power");
                Check(access.InvalidReason(SensorType.Power, "Core #1 (SMU)") == null, "Package failure preserves per-core power");
            }
        }
        var intel = new CpuSensorAccess { providerType = "IntelCpu", moduleLoaded = false };
        Check(intel.InvalidReason(SensorType.Temperature, "CPU Package") != null, "Intel module failure");
        var other = new CpuSensorAccess { providerType = "GenericCpu" };
        Check(other.InvalidReason(SensorType.Clock, "CPU") == null && !other.Failed, "No guessed failures for other providers");
        var changed = new CpuSensorAccess { providerType = "Amd17Cpu", inspectionError = "Adapter mismatch" };
        Check(changed.Failed && changed.InvalidReason(SensorType.Voltage, "Core #1 VID") != null, "Fail visibly after incompatible provider change");
        foreach (var scenario in new[] {
            new object[] { "2.1.0", "outdated", true }, new object[] { "2.2.0", "ready", false },
            new object[] { "2.3.0", "ready", false }, new object[] { "unknown", "ready", false }
        }) {
            var support = HealthSensorSupport.Describe(true, true, true, (string)scenario[0], 0, true, false, null);
            Check(Equals(support["state"], scenario[1]) && Equals(support["canInstall"], scenario[2]), "Driver version " + scenario[0]);
        }
        Check(Equals(HealthSensorSupport.Describe(true, true, false, "2.1.0", 0, false, false, null)["state"], "elevation"), "Elevation precedes setup");
        Check(Equals(HealthSensorSupport.Describe(true, true, true, "2.1.0", 0, false, true, null)["state"], "restart"), "Restart status precedes update");

        using (var monitor = new HardwareMonitorService(true))
        {
            var cpu = new TestHardware(HardwareType.Cpu);
            cpu.Add("Core #1 VID", SensorType.Voltage, 1.55f);
            cpu.Add("Core #1 (Effective)", SensorType.Clock, 0);
            cpu.Add("Package", SensorType.Power, 0);
            cpu.Add("CPU Total", SensorType.Load, 5);
            var collect = typeof(HardwareMonitorService).GetMethod("CollectHealthSensors", BindingFlags.Instance | BindingFlags.NonPublic);
            var rows = new List<HealthSensorReading>();
            collect.Invoke(monitor, new object[] { cpu, rows, missing });
            Check(rows.Count == 4, "Keep unavailable rows visible");
            Check(rows.Count(row => row.status == "unavailable" && row.value == null && row.average == null && row.samples == 0) == 3, "No fabricated statistics from failed reads");
            Check(rows.Single(row => row.category == "UTILIZATION").value == 5, "CPU load survives");
            var legacyRows = new List<CpuSensorReading>();
            object[] summaryArgs = { cpu, legacyRows, null, null, null, true, missing };
            typeof(HardwareMonitorService).GetMethod("ReadHardwareSensors", BindingFlags.Static | BindingFlags.NonPublic).Invoke(null, summaryArgs);
            Check(summaryArgs[4] == null, "Overview package power must not show failed zero");
            Check(legacyRows.All(row => row.Category != "VOLTAGES" && row.Category != "POWER" && row.Category != "CLOCKS"), "Legacy CPU telemetry also excludes failed reads");
            var ready = new CpuSensorAccess { moduleLoaded = true, providerType = "Amd17Cpu" };
            rows.Clear(); collect.Invoke(monitor, new object[] { cpu, rows, ready });
            Check(rows.Where(row => row.category != "UTILIZATION").All(row => row.samples == 1 && row.value.HasValue), "Recovery begins valid statistics");
            rows.Clear(); collect.Invoke(monitor, new object[] { cpu, rows, missing });
            Check(rows.Single(row => row.category == "POWER").samples == 1, "New failure does not add to average");
            var gpu = new TestHardware(HardwareType.GpuNvidia);
            gpu.Add("GPU Fan", SensorType.Fan, 0);
            rows.Clear(); collect.Invoke(monitor, new object[] { gpu, rows, null });
            Check(rows.Single().value == 0 && rows.Single().samples == 1, "Stopped GPU fan remains valid zero");
        }
        var output = new Dictionary<string, object> { { "fixtureAssertions", count }, { "customerHardwareTested", false }, { "settingsChanged", false } };
        if (args.Contains("--live"))
        {
            using (var monitor = new HardwareMonitorService(true))
            {
                Check(monitor.Open(), "Live reader opens");
                Dictionary<string, object> sample = null;
                for (int i = 0; i < 4; i++) { Thread.Sleep(500); monitor.ReadFresh(); sample = monitor.ReadHealthSensors(); }
                var access = (CpuSensorAccess[])sample["cpuAccess"];
                Check(access.Length > 0, "Live CPU detected");
                Check(access.All(item => !item.Failed && item.checks.Count > 0), "Real Ryzen module and register probes pass");
                var rows = (HealthSensorReading[])sample["readings"];
                Check(rows.Any(row => row.hardwareType == "Cpu" && row.category == "CLOCKS" && row.value > 0), "Real CPU clock");
                Check(rows.Any(row => row.hardwareType == "Cpu" && row.category == "POWER" && row.value > 0), "Real CPU power");
                Check(rows.Any(row => row.hardwareType.StartsWith("Gpu") && row.category == "TEMPERATURES" && row.value > 0), "GPU unaffected");
                output["liveSample"] = sample;
                output["liveAssertions"] = count - (int)output["fixtureAssertions"];
            }
        }
        output["passed"] = true;
        File.WriteAllText(args[0], new JavaScriptSerializer { MaxJsonLength = int.MaxValue }.Serialize(output));
        Console.WriteLine("PASS: " + count + " assertions. Customer CPU hardware not available; no settings or drivers changed.");
        return 0;
    }

    private sealed class TestHardware : Hardware
    {
        private readonly HardwareType kind;
        private int index;
        public TestHardware(HardwareType kind) : base("Fixture " + kind, new Identifier("fixture", kind.ToString()), new TestSettings()) { this.kind = kind; }
        public override HardwareType HardwareType { get { return kind; } }
        public override void Update() { }
        public void Add(string name, SensorType kind, float value)
        {
            Type type = typeof(Computer).Assembly.GetType("LibreHardwareMonitor.Hardware.Sensor", true);
            object sensor = Activator.CreateInstance(type, new object[] { name, index++, kind, this, new TestSettings() });
            type.GetProperty("Value").SetValue(sensor, (float?)value, null);
            typeof(Hardware).GetMethod("ActivateSensor", BindingFlags.Instance | BindingFlags.Public | BindingFlags.NonPublic).Invoke(this, new[] { sensor });
        }
    }
    private sealed class TestSettings : ISettings
    {
        public bool Contains(string name) { return false; }
        public string GetValue(string name, string value) { return value; }
        public void SetValue(string name, string value) { }
        public void Remove(string name) { }
    }
}
