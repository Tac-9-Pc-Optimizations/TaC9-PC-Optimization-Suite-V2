using System;
using System.Collections.Generic;
using System.IO;

namespace TaC9.CodConfigInstaller
{
    internal static class CpuWorkerPolicyTests
    {
        internal static void Run(Action<bool, string> assert)
        {
            assert(CpuWorkerPolicy.Select(Topology("AMD", "Six core", 6)).WorkerCount == 5, "CPU ordinary six physical cores uses five workers");
            assert(CpuWorkerPolicy.Select(Topology("AMD", "Eight core", 8)).WorkerCount == 7, "CPU ordinary eight physical cores uses seven workers");
            assert(CpuWorkerPolicy.Select(Topology("Intel", "Homogeneous", 12)).WorkerCount == 11, "CPU homogeneous Intel uses physical cores minus one");
            assert(CpuWorkerPolicy.Select(Topology("Intel", "All E", 8, 0, 8)).WorkerCount == 7, "CPU all-E Intel uses physical cores minus one");
            assert(CpuWorkerPolicy.Select(Topology("Intel", "Hybrid", 24, 8, 16)).WorkerCount == 7, "CPU Intel eight P cores plus sixteen E cores uses seven workers");
            assert(CpuWorkerPolicy.Select(Topology("Intel", "Hybrid", 14, 6, 8)).WorkerCount == 5, "CPU Intel six P cores plus eight E cores uses five workers");
            assert(CpuWorkerPolicy.Select(Topology("Intel", "Hybrid", 5, 1, 4)).WorkerCount == 1, "CPU one P core clamps worker minimum to one");
            foreach (int pCores in new int[] { 1, 2, 4, 6, 7, 8, 10, 32, 40 })
            {
                CpuTopology withoutHt = Topology("Intel", "P-core layout", pCores + 16, pCores, 16, null, 0);
                CpuWorkerSelection selected = CpuWorkerPolicy.Select(withoutHt);
                assert(selected.WorkerCount == Math.Max(1, Math.Min(16, pCores / 2)) && selected.Rule == "intel-performance-cores-no-ht",
                    "CPU no-HT P cores use floor half with worker bounds: " + pCores);
            }
            CpuWorkerSelection noHt = CpuWorkerPolicy.Select(Topology("Intel", "Intel Core Ultra 9 285K", 24, 8, 16, null, 0));
            assert(noHt.WorkerCount == 4 && noHt.Summary.Contains("8 performance cores without active Hyper-Threading"), "CPU eight P cores without Hyper-Threading select four with clear status");
            CpuWorkerSelection withHt = CpuWorkerPolicy.Select(Topology("Intel", "Intel Core i9-14900K", 24, 8, 16, null, 8));
            assert(withHt.WorkerCount == 7 && withHt.Summary.Contains("8 performance cores with active Hyper-Threading"), "CPU eight P cores with Hyper-Threading select seven with clear status");
            assert(CpuWorkerPolicy.Select(Topology("Intel", "Intel Core i9-14900K", 24, 8, 16, null, 0)).WorkerCount == 4, "CPU BIOS-disabled Hyper-Threading uses active topology instead of model capability");
            assert(CpuWorkerPolicy.Select(Topology("Intel", "Mixed P-core SMT", 24, 8, 16, null, 1)).WorkerCount == 7, "CPU any verified active P-core Hyper-Threading retains P minus one");
            assert(CpuWorkerPolicy.Select(Topology("Intel", "Classified P-only", 8, 8, 0, null, 0)).WorkerCount == 4, "CPU explicit reliable P-only topology without HT uses half P cores");
            assert(CpuWorkerPolicy.Select(Topology("Intel", "Classified P-only", 8, 8, 0, null, 8)).WorkerCount == 7, "CPU explicit reliable P-only topology with HT uses P minus one");
            CpuTopology unknownSmt = Topology("Intel", "Missing SMT evidence", 24, 8, 16);
            unknownSmt.PerformanceSmtCores = null;
            Throws(delegate { CpuWorkerPolicy.Select(unknownSmt); }, assert, "CPU unknown P-core SMT is not silently treated as HT off");
            Throws(delegate { CpuWorkerPolicy.Select(Topology("Intel", "Invalid SMT count", 24, 8, 16, null, -1)); }, assert, "CPU negative P-core SMT count is refused");
            Throws(delegate { CpuWorkerPolicy.Select(Topology("Intel", "Invalid SMT count", 24, 8, 16, null, 9)); }, assert, "CPU P-core SMT count exceeding P cores is refused");
            Throws(delegate { CpuWorkerPolicy.Select(Topology("Intel", "Unclassified SMT count", 8, 0, 0, null, 0)); }, assert, "CPU P-specific SMT evidence without classified P cores is refused");
            assert(CpuWorkerPolicy.Select(Topology("AMD", "One core", 1)).WorkerCount == 1, "CPU one physical core clamps worker minimum to one");
            assert(CpuWorkerPolicy.Select(Topology("AMD", "Workstation", 64)).WorkerCount == 16, "CPU worker count respects bundled config maximum sixteen");
            Throws(delegate { CpuWorkerPolicy.Select(Topology("AMD", "Unknown sixteen", 16)); }, assert, "CPU AMD mapped core count without layout evidence refuses guessing");
            assert(CpuWorkerPolicy.Select(Topology("AMD", "Single L3", 16, 0, 0, new int[] { 16 })).WorkerCount == 15, "CPU single proven L3 domain does not imply two CCDs");
            foreach (int cores in new int[] { 10, 12, 16 })
            {
                CpuWorkerSelection selected = CpuWorkerPolicy.Select(Topology("AuthenticAMD", "AMD Ryzen 9 9950X3D", cores, 0, 0, new int[] { cores / 2, cores / 2 }));
                assert(selected.WorkerCount == cores / 2 - 1 && selected.Rule == "amd-dual-ccd", "CPU proven AMD dual CCD mapping for " + cores + " cores");
            }
            assert(CpuWorkerPolicy.Select(Topology("AMD", "AMD Ryzen 9 9950X3D", 10, 0, 0, new int[] { 6, 4 })).WorkerCount == 4, "CPU uneven six plus four CCD cores uses requested four workers");
            assert(CpuWorkerPolicy.Select(Topology("AMD", "AMD Ryzen 9 9950X3D", 12, 0, 0, new int[] { 8, 4 })).WorkerCount == 5, "CPU uneven eight plus four CCD cores uses requested five workers");
            assert(CpuWorkerPolicy.Select(Topology("AMD", "AMD Ryzen AI 9 365", 10, 0, 0, new int[] { 4, 6 })).WorkerCount == 9, "CPU monolithic Ryzen AI ten-core CCXs do not trigger dual CCD rule");
            assert(CpuWorkerPolicy.Select(Topology("AMD", "AMD Ryzen AI 9 HX 370", 12, 0, 0, new int[] { 4, 8 })).WorkerCount == 11, "CPU monolithic Ryzen AI twelve-core CCXs do not trigger dual CCD rule");
            Throws(delegate { CpuWorkerPolicy.Select(Topology("AMD", "Unknown AMD", 12, 0, 0, new int[] { 6, 6 })); }, assert, "CPU two L3 domains alone do not prove two CCDs");
            Throws(delegate { CpuWorkerPolicy.Select(Topology("AMD", "Invalid partition", 16, 0, 0, new int[] { 4, 4 })); }, assert, "CPU incomplete L3 counts do not prove dual CCD");
            assert(CpuWorkerPolicy.Select(Topology("Intel", "Two L3 domains", 16, 0, 0, new int[] { 8, 8 })).WorkerCount == 15, "CPU Intel L3 domains do not invoke AMD policy");
            foreach (string model in new string[] { "3900", "3900X", "3900XT", "5900", "5900X", "7900", "7900X", "7900X3D", "9900X", "9900X3D" })
                assert(CpuWorkerPolicy.Select(Topology("AMD", "AMD Ryzen 9 " + model + " 12-Core Processor", 12)).WorkerCount == 5, "CPU known dual CCD twelve-core fallback " + model);
            foreach (string model in new string[] { "3950X", "5900XT", "5950X", "7950X", "7950X3D", "9950X", "9950X3D", "9950X3D2" })
                assert(CpuWorkerPolicy.Select(Topology("AMD", "AMD Ryzen 9 " + model + " 16-Core Processor", 16)).WorkerCount == 7, "CPU known dual CCD sixteen-core fallback " + model);
            foreach (string model in new string[] { "7845HX", "7945HX", "7945HX3D", "9850HX", "9955HX", "9955HX3D" })
            {
                int physical = model == "7845HX" || model == "9850HX" ? 12 : 16;
                int workers = physical / 2 - 1;
                string name = "AMD Ryzen 9 " + model + " Processor";
                assert(CpuWorkerPolicy.Select(Topology("AMD", name, physical)).WorkerCount == workers, "CPU exact HX gaming-laptop dual CCD fallback " + model);
                assert(CpuWorkerPolicy.Select(Topology("AMD", name, physical, 0, 0, new int[] { physical / 2, physical / 2 })).WorkerCount == workers, "CPU exact HX gaming-laptop dual CCD cache evidence " + model);
                assert(CpuWorkerPolicy.Select(Topology("AMD", name, 10)).WorkerCount == 4, "CPU exact HX gaming-laptop ten active cores " + model);
            }
            Throws(delegate { CpuWorkerPolicy.Select(Topology("AMD", "AMD Ryzen 9 7945HS", 16)); }, assert, "CPU HX model proof does not match an HS suffix");
            assert(CpuWorkerPolicy.Select(Topology("AMD", "AMD Ryzen AI 9 HX PRO 370", 12, 0, 0, new int[] { 4, 8 })).WorkerCount == 11, "CPU monolithic Ryzen AI HX PRO formatting stays on normal policy");
            assert(CpuWorkerPolicy.Select(Topology("AMD", "AMD Ryzen 9 3900X", 12, 0, 0, new int[] { 3, 3, 3, 3 })).WorkerCount == 5, "CPU Zen2 four CCX cache domains retain two CCD policy");
            assert(CpuWorkerPolicy.Select(Topology("AMD", "AMD Ryzen 9 9950X3D", 8)).WorkerCount == 7, "CPU eight active cores remain ordinary physical-minus-one");
            Throws(delegate { CpuWorkerPolicy.Select(Topology("AMD", "AMD Ryzen 9 9950X3DXYZ", 16)); }, assert, "CPU known model fallback does not match invented suffixes");
            assert(CpuWorkerPolicy.Select(Topology("AMD", "AMD Ryzen 9 9950X3D", 10)).WorkerCount == 4, "CPU known dual CCD with ten active cores follows requested four-worker mapping");
            assert(CpuWorkerPolicy.Select(Topology("AMD", "AMD Ryzen 9 9950X3D", 12)).WorkerCount == 5, "CPU known dual CCD with twelve active cores follows requested five-worker mapping");
            CpuWorkerSelection neutral = CpuWorkerPolicy.Select(Topology("AMD", "CPU", 6));
            assert(neutral.Summary.Contains("worker count: 5") && !neutral.Summary.Contains("set to"), "CPU status summary describes a target without claiming application");
            Throws(delegate { CpuWorkerPolicy.Select(null); }, assert, "CPU null topology refuses guessing");
            Throws(delegate { CpuWorkerPolicy.Select(Topology("AMD", "Invalid", 0)); }, assert, "CPU zero physical count refuses guessing");
            Throws(delegate { CpuWorkerPolicy.Select(Topology("Intel", "Invalid", 24, 8, 8)); }, assert, "CPU incomplete P and E layout refuses guessing");
            Throws(delegate { CpuWorkerPolicy.Select(Topology("", "Intel", 24, 8, 16)); }, assert, "CPU unknown vendor cannot silently select all hybrid cores");
            CpuTopology uncertain = Topology("Intel", "Hybrid", 24);
            uncertain.HybridLayoutUnresolved = true;
            Throws(delegate { CpuWorkerPolicy.Select(uncertain); }, assert, "CPU unresolved Intel hybrid refuses all-core fallback");

            CpuTopology smt = Parse(Cores(16, true, 0), Join(Cache(new ushort[] { 0 }, new ulong[] { 0xFFFF }), Cache(new ushort[] { 0 }, new ulong[] { 0xFFFF0000 })), "AMD", "AMD Ryzen 9 9950X3D");
            assert(smt.PhysicalCores == 16 && smt.L3CoreCounts.Length == 2 && smt.L3CoreCounts[0] == 8, "CPU native parser counts sixteen SMT cores and physical L3 membership");
            assert(CpuWorkerPolicy.Select(smt).WorkerCount == 7, "CPU parsed thirty-two logical threads remain seven workers on dual CCD");
            CpuTopology hybrid = Parse(Cores(24, true, 8), null, "Intel", "CPU");
            assert(hybrid.PhysicalCores == 24 && hybrid.PerformanceCores == 8 && hybrid.EfficiencyCores == 16 && hybrid.PerformanceSmtCores == 8, "CPU native hybrid classes count eight physical P cores, sixteen E cores and eight P cores with SMT");
            assert(CpuWorkerPolicy.Select(hybrid).WorkerCount == 7, "CPU native hybrid policy never uses logical thread count");
            CpuTopology hybridNoSmt = Parse(Cores(24, false, 8), null, "Intel", "CPU");
            assert(hybridNoSmt.PerformanceCores == 8 && hybridNoSmt.PerformanceSmtCores == 0 && CpuWorkerPolicy.Select(hybridNoSmt).WorkerCount == 4, "CPU native hybrid classification with SMT disabled uses half P cores");
            CpuTopology biosDisabledHt = Parse(Cores(24, false, 8), null, "Intel", "Intel(R) Core(TM) i9-14900K");
            assert(CpuWorkerPolicy.Select(biosDisabledHt).WorkerCount == 4, "CPU native BIOS-disabled HT on a capable model follows actual active topology");
            CpuTopology ultraNoHt = Parse(Cores(24, false, 8), null, "Intel", "Intel(R) Core(TM) Ultra 9 285K");
            assert(CpuWorkerPolicy.Select(ultraNoHt).WorkerCount == 4, "CPU native no-HT Core Ultra nine with eight P cores uses four");
            CpuTopology onlyESmt = Parse(Join(Core(16, 0, 1), Core(16, 0, 2), Core(16, 0, 4), Core(16, 0, 8), Core(0, 0, 48)), null, "Intel", "Future hybrid");
            assert(onlyESmt.PerformanceSmtCores == 0 && CpuWorkerPolicy.Select(onlyESmt).WorkerCount == 2, "CPU SMT on lower-class E cores never activates the P-core HT rule");
            CpuTopology partiallyEnabledHt = Parse(Join(Core(16, 0, 3), Core(16, 0, 4), Core(16, 0, 8), Core(16, 0, 16), Core(0, 0, 32)), null, "Intel", "Mixed P-core SMT");
            assert(partiallyEnabledHt.PerformanceSmtCores == 1 && CpuWorkerPolicy.Select(partiallyEnabledHt).WorkerCount == 3, "CPU mixed native P-core SMT retains P minus one");
            CpuTopology amdClasses = Parse(Cores(8, false, 4), null, "AMD", "AMD hybrid");
            assert(CpuWorkerPolicy.Select(amdClasses).WorkerCount == 7, "CPU AMD without SMT retains its physical-core policy even with core classes");
            CpuTopology classLevels = Parse(Join(Core(1, 0, 1), Core(4, 0, 2), Core(2, 0, 4), Core(4, 0, 8)), null, "Intel", "CPU");
            assert(classLevels.PerformanceCores == 2 && classLevels.EfficiencyCores == 2, "CPU highest Windows efficiency class supplies P cores across three classes");
            CpuTopology groups = Parse(Cores(66, false, 0), Cache(new ushort[] { 0, 1 }, new ulong[] { ulong.MaxValue, 3 }), "AMD", "CPU");
            assert(groups.PhysicalCores == 66 && groups.L3CoreCounts.Length == 1 && groups.L3CoreCounts[0] == 66, "CPU parser supports more than sixty-four processors and multi-group cache masks");
            CpuTopology high = Parse(Join(Core(0, 0, 1UL << 63), Core(0, 1, 1UL << 63)), null, "AMD", "CPU");
            assert(high.PhysicalCores == 2, "CPU bit sixty-three stays distinct across processor groups");
            byte[] legacy = Cache(new ushort[] { 0 }, new ulong[] { 15 });
            Write16(legacy, 38, 0);
            assert(Parse(Cores(4, false, 0), legacy, "AMD", "CPU").L3CoreCounts[0] == 4, "CPU legacy cache reserved word supports a single group mask");
            CpuTopology x86 = CpuTopologyDetector.Parse(Join(Core(0, 0, 1UL << 31, 4), Core(0, 1, 1UL << 31, 4)), null, 4, "AMD", "CPU");
            assert(x86.PhysicalCores == 2, "CPU thirty-two-bit record parser respects affinity size and group number");
            CpuTopology mixed = Parse(Join(Core(0, 0, 3), Core(0, 0, 4)), null, "Intel", "Unidentified Intel");
            assert(mixed.HybridLayoutUnresolved, "CPU mixed Intel SMT without core classes is explicitly ambiguous");
            Throws(delegate { CpuWorkerPolicy.Select(mixed); }, assert, "CPU ambiguous native Intel layout cannot produce a wrong all-core count");
            CpuTopology namedHybrid = Parse(Cores(24, false, 0), null, "Intel", "Intel(R) Core(TM) i9-14900K");
            assert(namedHybrid.HybridLayoutUnresolved, "CPU known hybrid model with missing class data is rejected");
            assert(Parse(Cores(8, false, 0), null, "Intel", "Intel(R) Core(TM) i9-14900K").HybridLayoutUnresolved, "CPU unsmted unclassified hybrid BIOS layout remains ambiguous");
            assert(Parse(Cores(16, false, 0), null, "Intel", "Intel(R) Core(TM) Ultra 7 155H").HybridLayoutUnresolved, "CPU unsmted Core Ultra H with missing classes cannot use all cores");
            assert(Parse(Cores(10, false, 0), null, "Intel", "Intel(R) Core(TM) i5-1235U").HybridLayoutUnresolved, "CPU twelfth-generation four-digit mobile SKU remains hybrid-ambiguous");
            assert(Parse(Cores(10, false, 0), null, "Intel", "Intel(R) Core(TM) i7-1365U").HybridLayoutUnresolved, "CPU thirteenth-generation four-digit mobile SKU remains hybrid-ambiguous");
            assert(Parse(Cores(24, false, 0), null, "Intel", string.Empty).HybridLayoutUnresolved, "CPU unidentified Intel with no classes or SMT is ambiguous");
            assert(!Parse(Cores(8, false, 0), null, "Intel", "Intel(R) Core(TM) i7-9700K").HybridLayoutUnresolved, "CPU known homogeneous Intel with SMT off remains supported");
            assert(!Parse(Cores(6, false, 0), null, "Intel", "Intel(R) Core(TM) i5-12400F").HybridLayoutUnresolved, "CPU known nonhybrid twelfth generation Intel remains supported");
            assert(Parse(Cores(8, false, 0), null, "Intel", "Intel(R) Core(TM) Ultra 7 258V").HybridLayoutUnresolved, "CPU Lunar Lake missing class information remains ambiguous");
            assert(!Parse(Cores(8, false, 0), null, "Intel", "Intel N305").HybridLayoutUnresolved, "CPU homogeneous all-E Intel is accepted");
            CpuTopology allE = Parse(Cores(8, false, 0), null, "Intel", "Intel N305");
            assert(!allE.PerformanceSmtCores.HasValue && CpuWorkerPolicy.Select(allE).WorkerCount == 7, "CPU native all-E Intel is never mistaken for eight P cores without HT");
            CpuTopology homogeneous = Parse(Cores(8, false, 0), null, "Intel", "Intel(R) Core(TM) i7-9700K");
            assert(!homogeneous.PerformanceSmtCores.HasValue && CpuWorkerPolicy.Select(homogeneous).WorkerCount == 7, "CPU unchanged homogeneous legacy rule does not infer a new P classification");

            Throws(delegate { Parse(new byte[0], null, "AMD", "CPU"); }, assert, "CPU empty native core result is refused");
            Throws(delegate { Parse(new byte[7], null, "AMD", "CPU"); }, assert, "CPU truncated record header is refused");
            byte[] oversized = Core(0, 0, 1); Write32(oversized, 4, uint.MaxValue);
            Throws(delegate { Parse(oversized, null, "AMD", "CPU"); }, assert, "CPU oversized record length is refused");
            byte[] zero = Core(0, 0, 1); Write32(zero, 4, 0);
            Throws(delegate { Parse(zero, null, "AMD", "CPU"); }, assert, "CPU zero record length is refused without looping");
            byte[] wrongGroups = Core(0, 0, 1); Write16(wrongGroups, 30, 2);
            Throws(delegate { Parse(wrongGroups, null, "AMD", "CPU"); }, assert, "CPU invalid core group array is refused");
            Throws(delegate { Parse(Core(0, 0, 0), null, "AMD", "CPU"); }, assert, "CPU empty core affinity is refused");
            Throws(delegate { Parse(Join(Core(0, 0, 1), Core(0, 0, 1)), null, "AMD", "CPU"); }, assert, "CPU overlapping physical core affinities are refused");
            byte[] wrongSmt = Core(0, 0, 3); wrongSmt[8] = 0;
            Throws(delegate { Parse(wrongSmt, null, "AMD", "CPU"); }, assert, "CPU mismatched SMT flags are refused");
            byte[] incorrectPFlag = Core(16, 0, 1); incorrectPFlag[8] = 1;
            Throws(delegate { Parse(Join(incorrectPFlag, Core(0, 0, 2)), null, "Intel", "CPU"); }, assert, "CPU P-core HT flag without sibling mask is refused instead of choosing seven");
            byte[] missingPFlag = Core(16, 0, 3); missingPFlag[8] = 0;
            Throws(delegate { Parse(Join(missingPFlag, Core(0, 0, 4)), null, "Intel", "CPU"); }, assert, "CPU P-core sibling mask without HT flag is refused instead of choosing half");
            assert(Parse(Cores(4, false, 0), new byte[7], "AMD", "CPU").L3CoreCounts.Length == 0, "CPU malformed optional cache does not destroy a valid physical count");
            assert(Parse(Cores(4, false, 0), Cache(new ushort[] { 0 }, new ulong[] { 3 }), "AMD", "CPU").L3CoreCounts.Length == 0, "CPU incomplete cache coverage is not accepted as topology evidence");
            assert(Parse(Cores(4, false, 0), Join(Cache(new ushort[] { 0 }, new ulong[] { 7 }), Cache(new ushort[] { 0 }, new ulong[] { 12 })), "AMD", "CPU").L3CoreCounts.Length == 0, "CPU overlapping L3 caches are not accepted as topology evidence");
            assert(Parse(Cores(2, true, 0), Cache(new ushort[] { 0 }, new ulong[] { 5 }), "AMD", "CPU").L3CoreCounts.Length == 0, "CPU cache splitting SMT siblings is not accepted");
            assert(Parse(Cores(4, false, 0), Cache(new ushort[] { 0 }, new ulong[] { 31 }), "AMD", "CPU").L3CoreCounts.Length == 0, "CPU unknown cache processors are not accepted");
        }

        private static CpuTopology Topology(string vendor, string name, int physical, int performance = 0, int efficiency = 0, int[] cache = null, int? performanceSmt = null)
        {
            return new CpuTopology { Vendor = vendor, Name = name, PhysicalCores = physical, PerformanceCores = performance, EfficiencyCores = efficiency,
                PerformanceSmtCores = performanceSmt ?? (performance > 0 ? (int?)performance : null), L3CoreCounts = cache };
        }
        private static CpuTopology Parse(byte[] cores, byte[] caches, string vendor, string name)
        {
            return CpuTopologyDetector.Parse(cores, caches, 8, vendor, name);
        }
        private static void Throws(Action action, Action<bool, string> assert, string description)
        {
            bool thrown = false;
            try { action(); } catch (InvalidOperationException) { thrown = true; } catch (InvalidDataException) { thrown = true; }
            assert(thrown, description);
        }
        private static byte[] Cores(int count, bool smt, int performance)
        {
            List<byte[]> records = new List<byte[]>();
            int logical = 0;
            for (int i = 0; i < count; i++)
            {
                int width = smt && (performance == 0 || i < performance) ? 2 : 1;
                ulong mask = (width == 2 ? 3UL : 1UL) << (logical % 64);
                records.Add(Core((byte)(performance > 0 && i < performance ? 16 : 0), (ushort)(logical / 64), mask));
                logical += width;
            }
            return Join(records.ToArray());
        }
        private static byte[] Core(byte efficiency, ushort group, ulong mask, int pointer = 8)
        {
            byte[] bytes = new byte[40 + pointer];
            Write32(bytes, 4, (uint)bytes.Length);
            bytes[8] = (byte)(mask != 0 && (mask & (mask - 1)) != 0 ? 1 : 0);
            bytes[9] = efficiency;
            Write16(bytes, 30, 1);
            Affinity(bytes, 32, group, mask, pointer);
            return bytes;
        }
        private static byte[] Cache(ushort[] groups, ulong[] masks)
        {
            byte[] bytes = new byte[40 + groups.Length * 16];
            Write32(bytes, 0, 2); Write32(bytes, 4, (uint)bytes.Length);
            bytes[8] = 3; Write16(bytes, 38, (ushort)groups.Length);
            for (int i = 0; i < groups.Length; i++) Affinity(bytes, 40 + i * 16, groups[i], masks[i], 8);
            return bytes;
        }
        private static void Affinity(byte[] bytes, int offset, ushort group, ulong mask, int pointer)
        {
            Write32(bytes, offset, (uint)mask);
            if (pointer == 8) Write32(bytes, offset + 4, (uint)(mask >> 32));
            Write16(bytes, offset + pointer, group);
        }
        private static byte[] Join(params byte[][] records)
        {
            using (MemoryStream stream = new MemoryStream())
            {
                foreach (byte[] record in records) stream.Write(record, 0, record.Length);
                return stream.ToArray();
            }
        }
        private static void Write16(byte[] bytes, int offset, ushort value)
        {
            bytes[offset] = (byte)value; bytes[offset + 1] = (byte)(value >> 8);
        }
        private static void Write32(byte[] bytes, int offset, uint value)
        {
            for (int i = 0; i < 4; i++) bytes[offset + i] = (byte)(value >> (i * 8));
        }
    }
}
