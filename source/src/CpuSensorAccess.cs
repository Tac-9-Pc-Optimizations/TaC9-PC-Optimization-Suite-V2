using System;
using System.Collections.Generic;
using System.Reflection;
using LibreHardwareMonitor.Hardware;
using LibreHardwareMonitor.Hardware.Cpu;
using LibreHardwareMonitor.PawnIo;

namespace TaC9.X3DCoreTester
{
    internal sealed class CpuRegisterCheck
    {
        public string register { get; set; }
        public int topologyIndex { get; set; }
        public int hresult { get; set; }
        public uint returnedWords { get; set; }
        public bool success { get { return hresult >= 0 && returnedWords == 1; } }
    }

    internal sealed class CpuSensorAccess
    {
        internal const uint Pstate = 0xC0010293, Mperf = 0xC00000E7, Aperf = 0xC00000E8;
        internal const uint PowerUnit = 0xC0010299, CoreEnergy = 0xC001029A, PackageEnergy = 0xC001029B;
        public string device { get; set; }
        public string providerType { get; set; }
        public string cpuFamily { get; set; }
        public string cpuModel { get; set; }
        public string cpuStepping { get; set; }
        public bool? moduleLoaded { get; set; }
        public string inspectionError { get; set; }
        public List<CpuRegisterCheck> checks { get; private set; }
        public string scope { get; set; }

        public CpuSensorAccess() { checks = new List<CpuRegisterCheck>(); }
        public bool Failed { get { return moduleLoaded == false || inspectionError != null || checks.Exists(check => !check.success); } }
        public string FailureDetail
        {
            get
            {
                if (moduleLoaded == false) return "The CPU hardware-access module did not load.";
                if (inspectionError != null) return inspectionError;
                return checks.Exists(check => !check.success) ? "One or more CPU register reads failed; affected readings are unavailable." : null;
            }
        }

        internal static CpuSensorAccess Inspect(IHardware hardware)
        {
            if (hardware.HardwareType != HardwareType.Cpu) return null;
            var result = new CpuSensorAccess { device = hardware.Name, providerType = hardware.GetType().Name, scope = "Provider-reported sensors; no register probe for this provider." };
            GenericCpu cpu = hardware as GenericCpu;
            if (cpu != null && cpu.CpuId.Length > 0 && cpu.CpuId[0].Length > 0)
            {
                CpuId id = cpu.CpuId[0][0];
                result.cpuFamily = "0x" + id.Family.ToString("X");
                result.cpuModel = "0x" + id.Model.ToString("X");
                result.cpuStepping = "0x" + id.Stepping.ToString("X");
            }
            bool ryzen = result.providerType == "Amd17Cpu";
            bool intel = result.providerType == "IntelCpu";
            if (!ryzen && !intel) return result;
            try
            {
                // The pinned provider hides its already-open PawnIO instance. Inspect it without
                // installing another driver or loading a second CPU module. Fail visibly if its layout changes.
                object module = PrivateField(hardware, "_pawnModule");
                PawnIo io = PrivateField(module, ryzen ? "_pawnIo" : "_pawnIO") as PawnIo;
                if (io == null) throw new InvalidOperationException("The CPU provider access adapter is incompatible with this library build.");
                result.moduleLoaded = io.IsLoaded;
                result.scope = ryzen ? "Loaded module and read-only Ryzen register checks for each CPU topology entry." : "Loaded Intel CPU module; individual register support remains provider-specific.";
                if (!io.IsLoaded || !ryzen) return result;
                if (cpu == null || cpu.CpuId.Length == 0) throw new InvalidOperationException("CPU topology is unavailable for the access check.");
                for (int core = 0; core < cpu.CpuId.Length; core++)
                {
                    if (cpu.CpuId[core].Length == 0) continue;
                    GroupAffinity previous = SetAffinity(cpu.CpuId[core][0].Affinity);
                    if (previous == GroupAffinity.Undefined) throw new InvalidOperationException("Windows did not allow the CPU topology entry to be checked.");
                    try
                    {
                        foreach (uint register in new[] { Pstate, Mperf, Aperf, PowerUnit, CoreEnergy })
                            result.checks.Add(ReadRegister(io, register, core));
                        if (core == 0) result.checks.Add(ReadRegister(io, PackageEnergy, core));
                    }
                    finally
                    {
                        if (SetAffinity(previous) == GroupAffinity.Undefined)
                            throw new InvalidOperationException("The CPU access check could not restore its thread affinity.");
                    }
                }
                if (result.checks.Count == 0) throw new InvalidOperationException("No CPU core could be checked.");
            }
            catch (Exception error) { result.inspectionError = error.GetBaseException().Message; }
            return result;
        }

        private static object PrivateField(object instance, string name)
        {
            if (instance == null) return null;
            FieldInfo field = instance.GetType().GetField(name, BindingFlags.Instance | BindingFlags.NonPublic);
            return field == null ? null : field.GetValue(instance);
        }

        private static GroupAffinity SetAffinity(GroupAffinity affinity)
        {
            Type type = typeof(Computer).Assembly.GetType("LibreHardwareMonitor.Hardware.ThreadAffinity", true);
            MethodInfo set = type.GetMethod("Set", BindingFlags.Static | BindingFlags.Public | BindingFlags.NonPublic, null, new[] { typeof(GroupAffinity) }, null);
            if (set == null) throw new InvalidOperationException("The CPU provider affinity adapter is unavailable.");
            return (GroupAffinity)set.Invoke(null, new object[] { affinity });
        }

        private static CpuRegisterCheck ReadRegister(PawnIo io, uint register, int core)
        {
            // Execute() returns zero-filled buffers on failure in the pinned library. ExecuteHr()
            // preserves the OS result and actual output length, including an unloaded-module short read.
            uint words;
            int hr = io.ExecuteHr("ioctl_read_msr", new[] { (long)register }, 1, new long[1], 1, out words);
            return new CpuRegisterCheck { register = register.ToString("X8"), topologyIndex = core, hresult = hr, returnedWords = words };
        }

        private bool FailedRegister(uint register)
        {
            string key = register.ToString("X8");
            return checks.Exists(check => check.register == key && !check.success);
        }

        internal string InvalidReason(SensorType type, string name)
        {
            // Windows CPU utilization does not depend on the low-level sensor module.
            if (type == SensorType.Load) return null;
            if (moduleLoaded == false || inspectionError != null) return FailureDetail;
            if (providerType != "Amd17Cpu") return null;
            name = name ?? string.Empty;
            bool failed = false;
            if (type == SensorType.Clock)
                failed = FailedRegister(Mperf) || FailedRegister(Aperf) ||
                    (name.IndexOf("Effective", StringComparison.OrdinalIgnoreCase) < 0 && FailedRegister(Pstate));
            else if (type == SensorType.Voltage && name.IndexOf("VID", StringComparison.OrdinalIgnoreCase) >= 0)
                failed = FailedRegister(Pstate);
            else if (type == SensorType.Power)
                failed = FailedRegister(PowerUnit) || FailedRegister(name == "Package" ? PackageEnergy : CoreEnergy);
            return failed ? FailureDetail : null;
        }
    }
}
