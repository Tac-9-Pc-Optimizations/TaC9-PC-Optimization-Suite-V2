using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.Globalization;
using System.IO;
using System.Runtime.InteropServices;
using System.Text.RegularExpressions;
using Microsoft.Win32;

namespace TaC9.CodConfigInstaller
{
    internal sealed class CpuTopology
    {
        public string Vendor;
        public string Name;
        public int PhysicalCores;
        public int PerformanceCores;
        public int EfficiencyCores;
        // Null means P-core SMT evidence was not established; zero means every P core has one active thread.
        public int? PerformanceSmtCores;
        public bool HybridLayoutUnresolved;
        // Present only when unified L3 domains form a complete, disjoint physical-core partition.
        public int[] L3CoreCounts;
    }

    internal sealed class CpuWorkerSelection
    {
        public CpuTopology Topology;
        public int WorkerCount;
        public string Rule;
        public string Summary;
    }

    internal static class CpuWorkerPolicy
    {
        public static CpuWorkerSelection Select(CpuTopology topology)
        {
            if (topology == null || topology.PhysicalCores < 1)
                throw new InvalidOperationException("Windows could not read a reliable physical CPU core count. Try again before installing the config.");
            bool intel = IsVendor(topology.Vendor, "GenuineIntel", "Intel");
            bool amd = IsVendor(topology.Vendor, "AuthenticAMD", "AMD");
            if (!intel && !amd)
                throw new InvalidOperationException("Windows did not identify a supported CPU manufacturer. Refresh CPU detection before installing the config.");
            if (topology.PerformanceCores < 0 || topology.EfficiencyCores < 0 ||
                ((topology.PerformanceCores != 0 || topology.EfficiencyCores != 0) &&
                 (long)topology.PerformanceCores + topology.EfficiencyCores != topology.PhysicalCores))
                throw new InvalidOperationException("Windows returned an incomplete CPU core layout. Try again before installing the config.");
            if (topology.PerformanceSmtCores.HasValue &&
                (topology.PerformanceCores == 0 || topology.PerformanceSmtCores.Value < 0 ||
                 topology.PerformanceSmtCores.Value > topology.PerformanceCores))
                throw new InvalidOperationException("Windows returned an incomplete CPU Hyper-Threading layout. Try again before installing the config.");
            if (topology.HybridLayoutUnresolved)
                throw new InvalidOperationException("Windows did not identify the performance cores on this Intel CPU. The config was not changed; restart Windows and try again.");

            int selectedCores = topology.PhysicalCores;
            bool halfPerformanceCores = false;
            string rule = "physical-cores";
            string basis = selectedCores.ToString(CultureInfo.InvariantCulture) + " physical cores";
            if (intel && topology.PerformanceCores > 0)
            {
                if (!topology.PerformanceSmtCores.HasValue)
                    throw new InvalidOperationException("Windows did not identify whether the performance cores have active Hyper-Threading. Refresh CPU detection before installing the config.");
                selectedCores = topology.PerformanceCores;
                // Use the verified per-P-core SMT flags, not total logical threads or a CPU model name.
                // A partially enabled P-core SMT layout retains P minus one; only all-off uses half.
                halfPerformanceCores = topology.PerformanceSmtCores.Value == 0;
                rule = halfPerformanceCores ? "intel-performance-cores-no-ht" : "intel-performance-cores";
                basis = selectedCores.ToString(CultureInfo.InvariantCulture) + " performance cores " +
                    (halfPerformanceCores ? "without active Hyper-Threading" : "with active Hyper-Threading");
            }
            else if (amd)
            {
                int[] domains = topology.L3CoreCounts;
                if (domains != null && domains.Length > 0)
                {
                    long total = 0;
                    foreach (int count in domains)
                    {
                        if (count < 1) throw new InvalidOperationException("Windows returned an incomplete AMD cache layout. Refresh CPU detection before installing the config.");
                        total += count;
                    }
                    if (total != topology.PhysicalCores)
                        throw new InvalidOperationException("Windows returned an incomplete AMD cache layout. Refresh CPU detection before installing the config.");
                }
                bool mappedTotal = topology.PhysicalCores == 10 || topology.PhysicalCores == 12 || topology.PhysicalCores == 16;
                bool twoDomains = domains != null && domains.Length == 2 && domains[0] > 0 && domains[1] > 0 &&
                    (long)domains[0] + domains[1] == topology.PhysicalCores;
                bool knownModel = IsKnownDualCcdModel(topology);
                bool monolithicModel = Regex.IsMatch(topology.Name ?? string.Empty, @"\bRyzen\s+AI\s+[3579]\s+(?:HX\s+)?(?:PRO\s+)?[34]\d{2}\b", RegexOptions.IgnoreCase | RegexOptions.CultureInvariant);
                if (mappedTotal && knownModel)
                {
                    selectedCores = topology.PhysicalCores / 2;
                    rule = twoDomains ? "amd-dual-ccd" : "amd-known-dual-ccd";
                    basis = topology.PhysicalCores.ToString(CultureInfo.InvariantCulture) + " physical cores across two CCDs";
                }
                else if (mappedTotal && !monolithicModel && (domains == null || domains.Length == 0 || domains.Length == 2))
                    throw new InvalidOperationException("Windows did not identify this AMD CPU's CCD layout. Refresh CPU detection before installing the config.");
            }
            int workers = Math.Max(1, Math.Min(16, halfPerformanceCores ? selectedCores / 2 : selectedCores - 1));
            string name = string.IsNullOrWhiteSpace(topology.Name) ? "CPU" : topology.Name.Trim();
            return new CpuWorkerSelection
            {
                Topology = topology, WorkerCount = workers, Rule = rule,
                Summary = name + ": " + basis + "; worker count: " + workers.ToString(CultureInfo.InvariantCulture) + "."
            };
        }

        internal static bool IsVendor(string actual, string identifier, string shortName)
        {
            return string.Equals((actual ?? string.Empty).Trim(), identifier, StringComparison.OrdinalIgnoreCase) ||
                string.Equals((actual ?? string.Empty).Trim(), shortName, StringComparison.OrdinalIgnoreCase);
        }

        private static bool IsKnownDualCcdModel(CpuTopology topology)
        {
            // Narrow fallback for known desktop and HX Ryzen 9 models when Windows does not expose their CCD cache layout.
            // Matisse reports four L3/CCX domains instead of two CCD domains. Active counts must fit the exact model.
            Match model = Regex.Match(topology.Name ?? string.Empty, @"\bRyzen\s+9\s+(?:PRO\s+)?(3900(?:XT|X)?|3950X|5900(?:XT|X)?|5950X|7900(?:X3D|X)?|7950X(?:3D)?|9900X(?:3D)?|9950X(?:3D2|3D)?|7845HX|7945HX(?:3D)?|9850HX|9955HX(?:3D)?)\b", RegexOptions.IgnoreCase | RegexOptions.CultureInvariant);
            if (!model.Success) return false;
            string value = model.Groups[1].Value.ToUpperInvariant();
            int expected = value.StartsWith("3950", StringComparison.Ordinal) || value.StartsWith("5950", StringComparison.Ordinal) ||
                value.StartsWith("7950", StringComparison.Ordinal) || value.StartsWith("9950", StringComparison.Ordinal) ||
                value.StartsWith("7945HX", StringComparison.Ordinal) || value.StartsWith("9955HX", StringComparison.Ordinal) || value == "5900XT" ? 16 : 12;
            // More than eight active cores requires both CCDs on these exact models, even with BIOS-disabled cores.
            return topology.PhysicalCores > 8 && topology.PhysicalCores <= expected;
        }
    }

    internal static class CpuTopologyDetector
    {
        private const int MaximumBufferBytes = 8 * 1024 * 1024;
        private const int ErrorInsufficientBuffer = 122;

        [DllImport("kernel32.dll", SetLastError = true)]
        [return: MarshalAs(UnmanagedType.Bool)]
        private static extern bool GetLogicalProcessorInformationEx(int relationshipType, IntPtr buffer, ref uint returnedLength);

        public static CpuTopology Detect()
        {
            // WOW64 folds upper processor-mask bits; AnyCPU runs natively on 64-bit Windows.
            if (Environment.Is64BitOperatingSystem && !Environment.Is64BitProcess)
                throw new InvalidOperationException("Run the 64-bit Suite to read this PC's CPU core layout.");
            byte[] cores;
            try { cores = ReadNative(0); }
            catch (Exception exception)
            {
                if (!(exception is Win32Exception) && !(exception is InvalidDataException) &&
                    !(exception is EntryPointNotFoundException) && !(exception is DllNotFoundException)) throw;
                throw new InvalidOperationException("Windows could not read a reliable physical CPU core count. Try again before installing the config.", exception);
            }
            byte[] caches = null;
            try { caches = ReadNative(2); }
            catch (Win32Exception) { }
            catch (InvalidDataException) { }
            catch (EntryPointNotFoundException) { }
            string vendor = string.Empty;
            string name = string.Empty;
            try
            {
                using (RegistryKey key = Registry.LocalMachine.OpenSubKey(@"HARDWARE\DESCRIPTION\System\CentralProcessor\0", false))
                {
                    if (key != null)
                    {
                        vendor = Convert.ToString(key.GetValue("VendorIdentifier"), CultureInfo.InvariantCulture).Trim();
                        name = Convert.ToString(key.GetValue("ProcessorNameString"), CultureInfo.InvariantCulture).Trim();
                    }
                }
            }
            catch (System.Security.SecurityException) { }
            catch (UnauthorizedAccessException) { }
            catch (IOException) { }
            try { return Parse(cores, caches, IntPtr.Size, vendor, name); }
            catch (InvalidDataException exception)
            {
                throw new InvalidOperationException("Windows returned an incomplete CPU core layout. Try again before installing the config.", exception);
            }
        }

        private static byte[] ReadNative(int relationship)
        {
            uint length = 0;
            bool first = GetLogicalProcessorInformationEx(relationship, IntPtr.Zero, ref length);
            int error = Marshal.GetLastWin32Error();
            if (!first && error != ErrorInsufficientBuffer) throw new Win32Exception(error);
            for (int attempt = 0; attempt < 3; attempt++)
            {
                if (length < 8 || length > MaximumBufferBytes) throw new InvalidDataException("Invalid CPU topology buffer length.");
                int allocated = checked((int)length);
                IntPtr memory = Marshal.AllocHGlobal(allocated);
                try
                {
                    if (GetLogicalProcessorInformationEx(relationship, memory, ref length))
                    {
                        if (length < 8 || length > allocated) throw new InvalidDataException("Incomplete CPU topology buffer.");
                        byte[] bytes = new byte[(int)length];
                        Marshal.Copy(memory, bytes, 0, bytes.Length);
                        return bytes;
                    }
                    error = Marshal.GetLastWin32Error();
                    if (error != ErrorInsufficientBuffer) throw new Win32Exception(error);
                }
                finally { Marshal.FreeHGlobal(memory); }
            }
            throw new InvalidDataException("The CPU topology changed while Windows was reading it.");
        }

        private sealed class Core
        {
            public byte EfficiencyClass;
            public bool HasSmt;
            public HashSet<long> Processors;
        }

        // Variable record offsets follow winnt.h. GROUP_AFFINITY is pointer-size + eight bytes.
        // https://learn.microsoft.com/windows/win32/api/winnt/ns-winnt-processor_relationship
        // https://learn.microsoft.com/windows/win32/api/winnt/ns-winnt-cache_relationship
        internal static CpuTopology Parse(byte[] coreBuffer, byte[] cacheBuffer, int pointerSize, string vendor, string name)
        {
            if (pointerSize != 4 && pointerSize != 8) throw new InvalidDataException("Unsupported CPU topology pointer size.");
            if (coreBuffer == null || coreBuffer.Length == 0 || coreBuffer.Length > MaximumBufferBytes)
                throw new InvalidDataException("No physical CPU topology was returned.");
            List<Core> cores = new List<Core>();
            HashSet<long> active = new HashSet<long>();
            int offset = 0;
            while (offset < coreBuffer.Length)
            {
                int size = RecordSize(coreBuffer, offset);
                if (UInt32(coreBuffer, offset) == 0)
                {
                    if (size < 32 + pointerSize + 8 || UInt16(coreBuffer, offset + 30) != 1)
                        throw new InvalidDataException("Invalid physical-core affinity record.");
                    HashSet<long> processors = ReadAffinities(coreBuffer, offset + 32, 1, pointerSize, offset + size);
                    foreach (long processor in processors)
                        if (!active.Add(processor)) throw new InvalidDataException("Physical CPU cores have overlapping processor masks.");
                    bool smt = (coreBuffer[offset + 8] & 1) != 0;
                    if (smt != (processors.Count > 1)) throw new InvalidDataException("CPU core SMT flags do not match its processor mask.");
                    cores.Add(new Core { EfficiencyClass = coreBuffer[offset + 9], HasSmt = smt, Processors = processors });
                }
                offset += size;
            }
            if (cores.Count == 0) throw new InvalidDataException("No active physical CPU cores were returned.");
            byte highestClass = 0;
            byte lowestClass = byte.MaxValue;
            int smtCores = 0;
            foreach (Core core in cores)
            {
                highestClass = Math.Max(highestClass, core.EfficiencyClass);
                lowestClass = Math.Min(lowestClass, core.EfficiencyClass);
                if (core.HasSmt) smtCores++;
            }
            int performance = 0;
            int? performanceSmt = null;
            if (highestClass != lowestClass)
            {
                performanceSmt = 0;
                foreach (Core core in cores)
                    if (core.EfficiencyClass == highestClass)
                    {
                        performance++;
                        if (core.HasSmt) performanceSmt++;
                    }
            }
            bool unresolved = performance == 0 && CpuWorkerPolicy.IsVendor(vendor, "GenuineIntel", "Intel") &&
                ((smtCores > 0 && smtCores < cores.Count) || (smtCores == 0 && LooksLikeUnclassifiedIntelHybrid(name, cores.Count)));
            int[] domains = new int[0];
            if (cacheBuffer != null && cacheBuffer.Length > 0 && cacheBuffer.Length <= MaximumBufferBytes)
            {
                try { domains = ReadL3Domains(cacheBuffer, pointerSize, cores, active); }
                catch (InvalidDataException) { /* Cache evidence is optional; keep the independently verified physical count. */ }
            }
            return new CpuTopology
            {
                Vendor = vendor ?? string.Empty, Name = name ?? string.Empty, PhysicalCores = cores.Count,
                PerformanceCores = performance, EfficiencyCores = performance == 0 ? 0 : cores.Count - performance,
                PerformanceSmtCores = performanceSmt,
                HybridLayoutUnresolved = unresolved, L3CoreCounts = domains
            };
        }

        private static bool LooksLikeUnclassifiedIntelHybrid(string name, int physical)
        {
            // No SMT and no classes can mean P-only, E-only or a broken hybrid report.
            // Only recognized homogeneous families/SKUs clear this ambiguity; never infer a P count from a model.
            if (physical == 1) return false;
            string value = name ?? string.Empty;
            if (Regex.IsMatch(value, @"\b(?:Xeon|Atom)\b|\bN(?:50|95|97|100|150|200|250|300|305|350|355)\b", RegexOptions.IgnoreCase | RegexOptions.CultureInvariant)) return false;
            Match core = Regex.Match(value, @"\bi([3579])[-\s]+(\d{3,5})([A-Z][A-Z0-9]*)?\b", RegexOptions.IgnoreCase | RegexOptions.CultureInvariant);
            if (core.Success)
            {
                int number;
                string digits = core.Groups[2].Value;
                int generation = digits.Length >= 4 && digits[0] == '1' ? int.Parse(digits.Substring(0, 2), CultureInfo.InvariantCulture) : int.Parse(digits.Substring(0, 1), CultureInfo.InvariantCulture);
                if (generation < 12) return false;
                if (!int.TryParse(digits, NumberStyles.None, CultureInfo.InvariantCulture, out number)) return true;
                string suffix = core.Groups[3].Value.ToUpperInvariant();
                if ((suffix == string.Empty || suffix == "F" || suffix == "T") &&
                    (number == 12100 || number == 12300 || number == 12400 || number == 12500 || number == 12600 || number == 13100 || number == 14100)) return false;
            }
            return true;
        }

        private static int[] ReadL3Domains(byte[] bytes, int pointerSize, IList<Core> cores, HashSet<long> active)
        {
            List<int> counts = new List<int>();
            HashSet<int> covered = new HashSet<int>();
            int offset = 0;
            while (offset < bytes.Length)
            {
                int size = RecordSize(bytes, offset);
                if (UInt32(bytes, offset) == 2)
                {
                    if (size < 40 + pointerSize + 8) throw new InvalidDataException("Incomplete CPU cache record.");
                    if (bytes[offset + 8] == 3 && UInt32(bytes, offset + 16) == 0)
                    {
                        int groups = UInt16(bytes, offset + 38);
                        if (groups == 0) groups = 1; // Older Windows reserves this WORD and returns one GroupMask.
                        HashSet<long> processors = ReadAffinities(bytes, offset + 40, groups, pointerSize, offset + size);
                        if (!processors.IsSubsetOf(active)) throw new InvalidDataException("CPU cache contains unknown processors.");
                        int count = 0;
                        for (int i = 0; i < cores.Count; i++)
                        {
                            if (!cores[i].Processors.Overlaps(processors)) continue;
                            if (!cores[i].Processors.IsSubsetOf(processors) || !covered.Add(i))
                                throw new InvalidDataException("CPU cache domains overlap or split a physical core.");
                            count++;
                        }
                        if (count == 0) throw new InvalidDataException("An L3 cache contains no active CPU cores.");
                        counts.Add(count);
                    }
                }
                offset += size;
            }
            if (covered.Count != cores.Count) throw new InvalidDataException("CPU cache domains do not cover every physical core.");
            counts.Sort();
            return counts.ToArray();
        }

        private static HashSet<long> ReadAffinities(byte[] bytes, int offset, int count, int pointerSize, int end)
        {
            int stride = pointerSize + 8;
            if (count < 1 || offset > end || (long)count * stride > end - offset)
                throw new InvalidDataException("Incomplete CPU group affinity array.");
            HashSet<long> processors = new HashSet<long>();
            HashSet<ushort> groups = new HashSet<ushort>();
            for (int i = 0; i < count; i++)
            {
                int item = offset + i * stride;
                ulong mask = UInt32(bytes, item);
                if (pointerSize == 8) mask |= (ulong)UInt32(bytes, item + 4) << 32;
                ushort group = UInt16(bytes, item + pointerSize);
                if (mask == 0 || !groups.Add(group)) throw new InvalidDataException("Invalid CPU group affinity mask.");
                for (int bit = 0; bit < pointerSize * 8; bit++)
                    if ((mask & (1UL << bit)) != 0) processors.Add(((long)group << 6) | (uint)bit);
            }
            return processors;
        }

        private static int RecordSize(byte[] bytes, int offset)
        {
            Require(bytes, offset, 8);
            uint size = UInt32(bytes, offset + 4);
            if (size < 8 || size > bytes.Length - offset) throw new InvalidDataException("Invalid CPU topology record size.");
            return (int)size;
        }
        private static ushort UInt16(byte[] bytes, int offset)
        {
            Require(bytes, offset, 2);
            return (ushort)(bytes[offset] | bytes[offset + 1] << 8);
        }
        private static uint UInt32(byte[] bytes, int offset)
        {
            Require(bytes, offset, 4);
            return (uint)(bytes[offset] | bytes[offset + 1] << 8 | bytes[offset + 2] << 16 | bytes[offset + 3] << 24);
        }
        private static void Require(byte[] bytes, int offset, int count)
        {
            if (bytes == null || offset < 0 || count < 0 || offset > bytes.Length - count)
                throw new InvalidDataException("Truncated CPU topology data.");
        }
    }
}
