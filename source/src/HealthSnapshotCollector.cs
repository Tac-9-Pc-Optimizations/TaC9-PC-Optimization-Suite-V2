using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Management;
using System.Runtime.InteropServices;

namespace TaC9.PremiumSuite
{
    internal static class HealthSnapshotCollector
    {
        [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Auto)]
        private sealed class MemoryStatusEx
        {
            public uint Length = (uint)Marshal.SizeOf(typeof(MemoryStatusEx));
            public uint MemoryLoad;
            public ulong TotalPhysical;
            public ulong AvailablePhysical;
            public ulong TotalPageFile;
            public ulong AvailablePageFile;
            public ulong TotalVirtual;
            public ulong AvailableVirtual;
            public ulong AvailableExtendedVirtual;
        }

        [DllImport("kernel32.dll", CharSet = CharSet.Auto, SetLastError = true)]
        [return: MarshalAs(UnmanagedType.Bool)]
        private static extern bool GlobalMemoryStatusEx([In, Out] MemoryStatusEx buffer);

        [DllImport("kernel32.dll")]
        private static extern ulong GetTickCount64();

        public static Dictionary<string, object> Collect(
            HardwareInfo detectedHardware,
            int requestedDays,
            Action<int, int, string> progress)
        {
            int days = Math.Max(1, Math.Min(30, requestedDays));
            List<string> unavailableSources = new List<string>();
            Report(progress, 8, 0, "Reading hardware inventory.");

            HardwareInfo hardware = detectedHardware ?? HardwareInfo.Detect();
            Dictionary<string, string> hardwareValues = hardware.ToDictionary();
            Dictionary<string, object> hardwarePayload = hardwareValues.ToDictionary(
                pair => pair.Key,
                pair => (object)pair.Value,
                StringComparer.OrdinalIgnoreCase);

            Report(progress, 28, 1, "Reading memory pressure and installed modules.");
            Dictionary<string, object> memory = ReadMemoryStatus();
            try
            {
                object[] modules = ReadMemoryModules();
                memory["modules"] = modules;
                uint configuredSpeed = modules
                    .OfType<IDictionary<string, object>>()
                    .Select(module => UInt32Value(module, "configuredSpeed"))
                    .DefaultIfEmpty(0u)
                    .Max();
                memory["configuredSpeed"] = configuredSpeed > 0 ? (object)configuredSpeed : null;
            }
            catch (Exception exception)
            {
                memory["modules"] = new object[0];
                memory["configuredSpeed"] = null;
                unavailableSources.Add("Physical memory modules: " + SafeError(exception));
            }

            Report(progress, 48, 2, "Reading volume capacity and physical-drive reliability.");
            object[] volumes;
            object[] disks;
            try { volumes = ReadVolumes(); }
            catch (Exception exception)
            {
                volumes = new object[0];
                unavailableSources.Add("Fixed volumes: " + SafeError(exception));
            }
            try { disks = ReadPhysicalDisks(); }
            catch (Exception exception)
            {
                disks = new object[0];
                unavailableSources.Add("Physical drive health: " + SafeError(exception));
            }

            Report(progress, 67, 3, "Reading supported graphics telemetry.");
            Dictionary<string, object> gpu = ReadNvidiaTelemetry(hardwareValues, unavailableSources);

            Report(progress, 82, 4, "Reading Windows reliability evidence.");
            Dictionary<string, object> reliability = ReadReliability(days, unavailableSources);

            Report(progress, 94, 4, "Classifying supported health results.");
            Dictionary<string, object> checks = BuildChecks(hardwareValues, memory, volumes, disks, reliability);
            Dictionary<string, object> result = new Dictionary<string, object>(StringComparer.OrdinalIgnoreCase)
            {
                { "capturedUtc", DateTime.UtcNow.ToString("o", CultureInfo.InvariantCulture) },
                { "source", "Windows, WMI, storage providers, event logs, and supported vendor telemetry" },
                { "hardware", hardwarePayload },
                { "memory", memory },
                { "gpu", gpu },
                { "volumes", volumes },
                { "disks", disks },
                { "reliability", reliability },
                { "checks", checks },
                { "unavailableSources", unavailableSources.ToArray() }
            };
            Report(progress, 100, 4, "Health snapshot complete.");
            return result;
        }

        public static Dictionary<string, object> ReadMemoryStatus()
        {
            MemoryStatusEx status = new MemoryStatusEx();
            if (!GlobalMemoryStatusEx(status))
            {
                return new Dictionary<string, object>
                {
                    { "available", false },
                    { "totalBytes", null },
                    { "availableBytes", null },
                    { "usedBytes", null },
                    { "loadPercent", null },
                    { "commitUsedBytes", null },
                    { "commitLimitBytes", null }
                };
            }

            ulong used = status.TotalPhysical >= status.AvailablePhysical
                ? status.TotalPhysical - status.AvailablePhysical
                : 0;
            ulong committed = status.TotalPageFile >= status.AvailablePageFile
                ? status.TotalPageFile - status.AvailablePageFile
                : 0;
            return new Dictionary<string, object>
            {
                { "available", true },
                { "totalBytes", status.TotalPhysical },
                { "availableBytes", status.AvailablePhysical },
                { "usedBytes", used },
                { "loadPercent", status.MemoryLoad },
                { "commitUsedBytes", committed },
                { "commitLimitBytes", status.TotalPageFile }
            };
        }

        private static object[] ReadMemoryModules()
        {
            List<object> modules = new List<object>();
            using (ManagementObjectSearcher searcher = CreateSearcher(
                null,
                "SELECT BankLabel,DeviceLocator,Capacity,Manufacturer,PartNumber,ConfiguredClockSpeed,Speed,DataWidth,TotalWidth FROM Win32_PhysicalMemory"))
            using (ManagementObjectCollection results = searcher.Get())
            {
                foreach (ManagementObject item in results)
                {
                    string slot = FirstText(item, "DeviceLocator", "BankLabel");
                    uint configured = UInt32Property(item, "ConfiguredClockSpeed");
                    uint rated = UInt32Property(item, "Speed");
                    uint dataWidth = UInt32Property(item, "DataWidth");
                    uint totalWidth = UInt32Property(item, "TotalWidth");
                    modules.Add(new Dictionary<string, object>
                    {
                        { "slot", slot },
                        { "capacityBytes", UInt64Property(item, "Capacity") },
                        { "manufacturer", Clean(item["Manufacturer"]) },
                        { "partNumber", Clean(item["PartNumber"]) },
                        { "configuredSpeed", configured > 0 ? (object)configured : rated > 0 ? (object)rated : null },
                        { "ratedSpeed", rated > 0 ? (object)rated : null },
                        { "eccWidth", totalWidth > dataWidth && dataWidth > 0 ? (object)(totalWidth - dataWidth) : 0 }
                    });
                }
            }
            return modules.ToArray();
        }

        internal static object[] ReadVolumes(bool includeRemovable = false)
        {
            string systemDrive = Environment.GetEnvironmentVariable("SystemDrive") ?? "C:";
            List<object> volumes = new List<object>();
            using (ManagementObjectSearcher searcher = CreateSearcher(
                null,
                "SELECT DeviceID,VolumeName,FileSystem,Size,FreeSpace,DriveType FROM Win32_LogicalDisk WHERE DriveType=3" +
                    (includeRemovable ? " OR DriveType=2" : string.Empty)))
            using (ManagementObjectCollection results = searcher.Get())
            {
                foreach (ManagementObject item in results)
                {
                    ulong size = UInt64Property(item, "Size");
                    ulong free = UInt64Property(item, "FreeSpace");
                    double usedPercent = size > 0
                        ? Math.Round(((size - Math.Min(size, free)) / (double)size) * 100.0, 1)
                        : 0;
                    string id = Clean(item["DeviceID"]);
                    string label = Clean(item["VolumeName"]);
                    if (string.IsNullOrWhiteSpace(label))
                        label = UInt16Property(item, "DriveType") == 2 ? "Removable Disk" : "Local Disk";
                    volumes.Add(new Dictionary<string, object>
                    {
                        { "id", id },
                        { "label", label },
                        { "fileSystem", Clean(item["FileSystem"]) },
                        { "sizeBytes", size > 0 ? (object)size : null },
                        { "freeBytes", size > 0 ? (object)free : null },
                        { "usedPercent", size > 0 ? (object)usedPercent : null },
                        { "system", string.Equals(id, systemDrive, StringComparison.OrdinalIgnoreCase) }
                    });
                }
            }
            return volumes.OrderByDescending(value => BooleanValue((IDictionary<string, object>)value, "system"))
                .ThenBy(value => Convert.ToString(((IDictionary<string, object>)value)["id"], CultureInfo.InvariantCulture))
                .ToArray();
        }

        private static object[] ReadPhysicalDisks()
        {
            List<object> disks = new List<object>();
            ManagementScope scope = new ManagementScope(@"\\.\root\Microsoft\Windows\Storage");
            scope.Options.Timeout = TimeSpan.FromSeconds(4);
            scope.Connect();
            using (ManagementObjectSearcher searcher = CreateSearcher(
                scope,
                "SELECT DeviceId,FriendlyName,MediaType,BusType,Size,HealthStatus,OperationalStatus,FirmwareVersion,ObjectId FROM MSFT_PhysicalDisk"))
            using (ManagementObjectCollection results = searcher.Get())
            {
                foreach (ManagementObject disk in results)
                {
                    Dictionary<string, object> row = new Dictionary<string, object>
                    {
                        { "id", Clean(disk["DeviceId"]) },
                        { "name", Clean(disk["FriendlyName"]) },
                        { "firmware", Clean(disk["FirmwareVersion"]) },
                        { "mediaType", MediaTypeName(UInt16Property(disk, "MediaType")) },
                        { "busType", BusTypeName(UInt16Property(disk, "BusType")) },
                        { "sizeBytes", UInt64Property(disk, "Size") },
                        { "health", HealthStatusName(UInt16Property(disk, "HealthStatus")) },
                        { "reliabilityAvailable", false },
                        { "temperatureC", null },
                        { "temperatureMaxC", null },
                        { "wearPercent", null },
                        { "powerOnHours", null },
                        { "readErrors", null },
                        { "writeErrors", null }
                    };

                    try
                    {
                        using (ManagementObjectCollection counters = disk.GetRelated("MSFT_StorageReliabilityCounter"))
                        {
                            ManagementObject counter = counters.Cast<ManagementObject>().FirstOrDefault();
                            if (counter != null)
                            {
                                row["reliabilityAvailable"] = true;
                                row["temperatureC"] = NullableUInt64Property(counter, "Temperature");
                                row["temperatureMaxC"] = NullableUInt64Property(counter, "TemperatureMax");
                                row["wearPercent"] = NullableUInt64Property(counter, "Wear");
                                row["powerOnHours"] = NullableUInt64Property(counter, "PowerOnHours");
                                row["readErrors"] = SumNullable(
                                    NullableUInt64Property(counter, "ReadErrorsUncorrected"),
                                    NullableUInt64Property(counter, "ReadErrorsTotal"));
                                row["writeErrors"] = SumNullable(
                                    NullableUInt64Property(counter, "WriteErrorsUncorrected"),
                                    NullableUInt64Property(counter, "WriteErrorsTotal"));
                            }
                        }
                    }
                    catch { }
                    disks.Add(row);
                }
            }
            return disks.OrderBy(value => Convert.ToString(((IDictionary<string, object>)value)["id"], CultureInfo.InvariantCulture)).ToArray();
        }

        private static Dictionary<string, object> ReadNvidiaTelemetry(
            IDictionary<string, string> hardware,
            ICollection<string> unavailableSources)
        {
            Dictionary<string, object> result = new Dictionary<string, object>
            {
                { "available", false },
                { "source", "Not exposed" },
                { "temperatureC", null },
                { "powerW", null },
                { "utilizationPercent", null },
                { "clockMhz", null },
                { "memoryUsedMb", null },
                { "memoryTotalMb", null },
                { "hotspotC", null }
            };
            string gpuName;
            hardware.TryGetValue("gpuName", out gpuName);
            if (string.IsNullOrWhiteSpace(gpuName) || gpuName.IndexOf("NVIDIA", StringComparison.OrdinalIgnoreCase) < 0)
            {
                unavailableSources.Add("GPU telemetry: NVIDIA-SMI is not applicable to the detected graphics adapter.");
                return result;
            }

            string executable = ResolveNvidiaSmi();
            if (string.IsNullOrWhiteSpace(executable))
            {
                unavailableSources.Add("GPU telemetry: NVIDIA-SMI was not found.");
                return result;
            }

            try
            {
                ProcessStartInfo info = new ProcessStartInfo
                {
                    FileName = executable,
                    Arguments = "--query-gpu=temperature.gpu,power.draw,utilization.gpu,clocks.current.graphics,memory.used,memory.total --format=csv,noheader,nounits",
                    UseShellExecute = false,
                    CreateNoWindow = true,
                    RedirectStandardOutput = true,
                    RedirectStandardError = true
                };
                using (Process process = Process.Start(info))
                {
                    if (process == null) throw new InvalidOperationException("NVIDIA-SMI did not start.");
                    string output = process.StandardOutput.ReadToEnd();
                    string error = process.StandardError.ReadToEnd();
                    if (!process.WaitForExit(3500))
                    {
                        try { process.Kill(); } catch { }
                        throw new TimeoutException("NVIDIA-SMI exceeded 3.5 seconds.");
                    }
                    if (process.ExitCode != 0) throw new InvalidOperationException(string.IsNullOrWhiteSpace(error) ? "NVIDIA-SMI returned " + process.ExitCode : error.Trim());
                    string line = output.Split(new[] { '\r', '\n' }, StringSplitOptions.RemoveEmptyEntries).FirstOrDefault();
                    string[] fields = (line ?? string.Empty).Split(',').Select(value => value.Trim()).ToArray();
                    if (fields.Length < 6) throw new InvalidDataException("NVIDIA-SMI returned an incomplete telemetry row.");
                    result["available"] = true;
                    result["source"] = "NVIDIA-SMI";
                    result["temperatureC"] = NullableDouble(fields[0]);
                    result["powerW"] = NullableDouble(fields[1]);
                    result["utilizationPercent"] = NullableDouble(fields[2]);
                    result["clockMhz"] = NullableDouble(fields[3]);
                    result["memoryUsedMb"] = NullableDouble(fields[4]);
                    result["memoryTotalMb"] = NullableDouble(fields[5]);
                }
            }
            catch (Exception exception)
            {
                unavailableSources.Add("GPU telemetry: " + SafeError(exception));
            }
            return result;
        }

        public static void MergeGpuThermals(Dictionary<string, object> snapshot, TaC9.X3DCoreTester.HardwareSnapshot sensors)
        {
            // The suite owns one sensor reader. Creating/closing a second LHM Computer
            // invalidates shared sensor resources that are still used by live monitoring.
            var gpu = snapshot["gpu"] as IDictionary<string, object>;
            if (gpu == null || sensors == null) return;
            gpu["hotspotC"] = sensors.GpuHotspotC;
            gpu["memoryTemperatureC"] = sensors.GpuMemoryTemperatureC;
            gpu["sensorSource"] = "LibreHardwareMonitor";
            gpu["sensorCapturedUtc"] = DateTime.UtcNow.ToString("o", CultureInfo.InvariantCulture);
        }

        private static Dictionary<string, object> ReadReliability(int days, ICollection<string> unavailableSources)
        {
            DateTime cutoff = DateTime.Now.AddDays(-days);
            int whea = 0;
            int fatalWhea = 0;
            int displayResets = 0;
            int applicationCrashes = 0;
            int applicationHangs = 0;
            int unexpectedShutdowns = 0;
            List<Dictionary<string, object>> events = new List<Dictionary<string, object>>();

            try
            {
                ReadEventLog("System", cutoff, delegate(EventLogEntry entry, int eventId)
                {
                    string source = entry.Source ?? string.Empty;
                    if (source.IndexOf("WHEA-Logger", StringComparison.OrdinalIgnoreCase) >= 0)
                    {
                        whea++;
                        bool fatal = eventId == 18 || eventId == 20 || eventId == 46;
                        if (fatal) fatalWhea++;
                        AddEvent(events, entry, eventId, fatal ? "critical" : "review", fatal ? "WHEA hardware error" : "WHEA corrected hardware event");
                    }
                    else if (eventId == 4101 && source.IndexOf("Display", StringComparison.OrdinalIgnoreCase) >= 0)
                    {
                        displayResets++;
                        AddEvent(events, entry, eventId, "review", "Display driver reset");
                    }
                    else if (eventId == 41 && source.IndexOf("Kernel-Power", StringComparison.OrdinalIgnoreCase) >= 0)
                    {
                        unexpectedShutdowns++;
                        AddEvent(events, entry, eventId, "critical", "Unexpected shutdown");
                    }
                });
            }
            catch (Exception exception)
            {
                unavailableSources.Add("System event log: " + SafeError(exception));
            }

            try
            {
                ReadEventLog("Application", cutoff, delegate(EventLogEntry entry, int eventId)
                {
                    string source = entry.Source ?? string.Empty;
                    if (eventId == 1000 && source.IndexOf("Application Error", StringComparison.OrdinalIgnoreCase) >= 0)
                    {
                        applicationCrashes++;
                        AddEvent(events, entry, eventId, "review", "Application crash");
                    }
                    else if (eventId == 1002 && source.IndexOf("Application Hang", StringComparison.OrdinalIgnoreCase) >= 0)
                    {
                        applicationHangs++;
                        AddEvent(events, entry, eventId, "review", "Application hang");
                    }
                });
            }
            catch (Exception exception)
            {
                unavailableSources.Add("Application event log: " + SafeError(exception));
            }

            return new Dictionary<string, object>
            {
                { "days", days },
                { "wheaErrors", whea },
                { "fatalWheaErrors", fatalWhea },
                { "displayResets", displayResets },
                { "applicationCrashes", applicationCrashes },
                { "applicationHangs", applicationHangs },
                { "unexpectedShutdowns", unexpectedShutdowns },
                { "uptimeSeconds", Math.Round(GetTickCount64() / 1000.0, 0) },
                { "events", events.OrderByDescending(value => Convert.ToString(value["timestampUtc"], CultureInfo.InvariantCulture)).Take(30).Cast<object>().ToArray() }
            };
        }

        private static Dictionary<string, object> BuildChecks(
            IDictionary<string, string> hardware,
            IDictionary<string, object> memory,
            IEnumerable<object> volumes,
            IEnumerable<object> disks,
            IDictionary<string, object> reliability)
        {
            int passed = 0;
            int review = 0;
            int critical = 0;
            List<object> findings = new List<object>();

            Action<bool, string, string> inventory = delegate(bool available, string title, string detail)
            {
                if (available) passed++;
                else
                {
                    review++;
                    findings.Add(Finding("review", "overview", title, detail));
                }
            };
            inventory(Detected(hardware, "cpuName"), "Processor inventory unavailable", "Windows did not publish the detected processor name.");
            inventory(Detected(hardware, "gpuName"), "Graphics inventory unavailable", "Windows did not publish a display adapter name.");
            inventory(Detected(hardware, "boardFull"), "Motherboard inventory unavailable", "Windows did not publish a complete motherboard identity.");
            inventory(Detected(hardware, "biosFull"), "BIOS inventory unavailable", "Windows did not publish complete BIOS information.");
            inventory(BooleanValue(memory, "available"), "Memory pressure unavailable", "Windows did not return current physical-memory counters.");

            int whea = Int32Value(reliability, "wheaErrors");
            int fatalWhea = Int32Value(reliability, "fatalWheaErrors");
            int resets = Int32Value(reliability, "displayResets");
            int faults = Int32Value(reliability, "applicationCrashes") + Int32Value(reliability, "applicationHangs");
            int shutdowns = Int32Value(reliability, "unexpectedShutdowns");
            if (fatalWhea > 0)
            {
                critical++;
                findings.Add(Finding("critical", "reliability", "Fatal WHEA hardware events recorded", fatalWhea + " fatal WHEA event(s) were found in the selected period."));
            }
            else if (whea > 0)
            {
                review++;
                findings.Add(Finding("review", "reliability", "Corrected WHEA events recorded", whea + " WHEA event(s) were found in the selected period."));
            }
            else
            {
                passed++;
                findings.Add(Finding("good", "reliability", "No WHEA hardware errors", "No WHEA record was found in the selected period."));
            }

            if (resets > 0)
            {
                review++;
                findings.Add(Finding("review", "reliability", "Display resets recorded", resets + " display reset event(s) were found."));
            }
            else passed++;

            if (faults > 0)
            {
                review++;
                findings.Add(Finding("review", "reliability", "Application crashes or hangs recorded", faults + " application fault event(s) were found."));
            }
            else passed++;

            if (shutdowns > 0)
            {
                critical++;
                findings.Add(Finding("critical", "reliability", "Unexpected shutdowns recorded", shutdowns + " Kernel-Power 41 event(s) were found."));
            }
            else passed++;

            foreach (object item in volumes)
            {
                IDictionary<string, object> volume = item as IDictionary<string, object>;
                if (volume == null) continue;
                double used = DoubleValue(volume, "usedPercent");
                string id = Convert.ToString(volume["id"], CultureInfo.InvariantCulture);
                if (used >= 95)
                {
                    critical++;
                    findings.Add(Finding("critical", "storage", id + " is critically low on free space", "The volume is " + used.ToString("0.0", CultureInfo.InvariantCulture) + "% used."));
                }
                else if (used >= 85)
                {
                    review++;
                    findings.Add(Finding("review", "storage", id + " free space needs review", "The volume is " + used.ToString("0.0", CultureInfo.InvariantCulture) + "% used."));
                }
                else passed++;
            }

            foreach (object item in disks)
            {
                IDictionary<string, object> disk = item as IDictionary<string, object>;
                if (disk == null) continue;
                string health = Convert.ToString(disk["health"], CultureInfo.InvariantCulture) ?? "Unknown";
                string name = Convert.ToString(disk["name"], CultureInfo.InvariantCulture) ?? "Physical disk";
                if (string.Equals(health, "Unhealthy", StringComparison.OrdinalIgnoreCase))
                {
                    critical++;
                    findings.Add(Finding("critical", "storage", name + " reports unhealthy", "The Windows storage provider returned an unhealthy state."));
                }
                else if (string.Equals(health, "Warning", StringComparison.OrdinalIgnoreCase))
                {
                    review++;
                    findings.Add(Finding("review", "storage", name + " reports a warning", "The Windows storage provider returned a warning state."));
                }
                else if (string.Equals(health, "Healthy", StringComparison.OrdinalIgnoreCase)) passed++;
            }

            double memoryLoad = DoubleValue(memory, "loadPercent");
            if (memoryLoad >= 95)
            {
                critical++;
                findings.Add(Finding("critical", "memory", "Physical memory pressure is critical", "Current physical-memory use is " + memoryLoad.ToString("0", CultureInfo.InvariantCulture) + "%."));
            }
            else if (memoryLoad >= 85)
            {
                review++;
                findings.Add(Finding("review", "memory", "Physical memory pressure is high", "Current physical-memory use is " + memoryLoad.ToString("0", CultureInfo.InvariantCulture) + "%."));
            }
            else if (BooleanValue(memory, "available")) passed++;

            int total = passed + review + critical;
            return new Dictionary<string, object>
            {
                { "passed", passed },
                { "review", review },
                { "critical", critical },
                { "total", total },
                { "findings", findings.ToArray() }
            };
        }

        private static void ReadEventLog(string logName, DateTime cutoff, Action<EventLogEntry, int> visitor)
        {
            using (EventLog log = new EventLog(logName))
            {
                EventLogEntryCollection entries = log.Entries;
                int inspected = 0;
                for (int index = entries.Count - 1; index >= 0 && inspected < 25000; index--, inspected++)
                {
                    EventLogEntry entry;
                    try { entry = entries[index]; }
                    catch { continue; }
                    if (entry.TimeGenerated < cutoff) break;
                    int eventId = unchecked((int)(entry.InstanceId & 0xFFFF));
                    visitor(entry, eventId);
                }
            }
        }

        private static void AddEvent(
            ICollection<Dictionary<string, object>> events,
            EventLogEntry entry,
            int eventId,
            string severity,
            string title)
        {
            string detail = entry.Source + " | Event " + eventId;
            try
            {
                string message = (entry.Message ?? string.Empty).Replace('\r', ' ').Replace('\n', ' ').Trim();
                if (message.Length > 220) message = message.Substring(0, 217) + "...";
                if (!string.IsNullOrWhiteSpace(message)) detail = message;
            }
            catch { }
            events.Add(new Dictionary<string, object>
            {
                { "timestampUtc", entry.TimeGenerated.ToUniversalTime().ToString("o", CultureInfo.InvariantCulture) },
                { "severity", severity },
                { "title", title },
                { "detail", detail },
                { "source", entry.Source },
                { "eventId", eventId }
            });
        }

        private static Dictionary<string, object> Finding(string severity, string category, string title, string detail)
        {
            return new Dictionary<string, object>
            {
                { "severity", severity },
                { "category", category },
                { "title", title },
                { "detail", detail }
            };
        }

        private static ManagementObjectSearcher CreateSearcher(ManagementScope scope, string query)
        {
            ManagementObjectSearcher searcher = scope == null
                ? new ManagementObjectSearcher(query)
                : new ManagementObjectSearcher(scope, new ObjectQuery(query));
            searcher.Options.Timeout = TimeSpan.FromSeconds(4);
            searcher.Options.ReturnImmediately = true;
            return searcher;
        }

        private static string ResolveNvidiaSmi()
        {
            string programFiles = Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles);
            string[] candidates =
            {
                Path.Combine(Environment.SystemDirectory, "nvidia-smi.exe"),
                Path.Combine(programFiles, "NVIDIA Corporation", "NVSMI", "nvidia-smi.exe")
            };
            return candidates.FirstOrDefault(File.Exists);
        }

        private static string HealthStatusName(ushort value)
        {
            if (value == 0) return "Healthy";
            if (value == 1) return "Warning";
            if (value == 2) return "Unhealthy";
            return "Unknown";
        }

        private static string MediaTypeName(ushort value)
        {
            if (value == 3) return "HDD";
            if (value == 4) return "SSD";
            if (value == 5) return "SCM";
            return "Unspecified";
        }

        internal static string BusTypeName(ushort value)
        {
            string[] names =
            {
                "Unknown", "SCSI", "ATAPI", "ATA", "IEEE 1394", "SSA", "Fibre Channel", "USB", "RAID",
                "iSCSI", "SAS", "SATA", "SD", "MMC", "Reserved", "Virtual", "Storage Spaces", "NVMe", "SCM", "UFS"
            };
            return value < names.Length ? names[value] : "Unknown";
        }

        private static object SumNullable(ulong? preferred, ulong? fallback)
        {
            if (preferred.HasValue) return preferred.Value;
            if (fallback.HasValue) return fallback.Value;
            return null;
        }

        private static double? NullableDouble(string value)
        {
            double parsed;
            return double.TryParse(value, NumberStyles.Float, CultureInfo.InvariantCulture, out parsed)
                ? (double?)parsed
                : null;
        }

        private static ulong? NullableUInt64Property(ManagementBaseObject item, string name)
        {
            try
            {
                object value = item[name];
                if (value == null) return null;
                return Convert.ToUInt64(value, CultureInfo.InvariantCulture);
            }
            catch { return null; }
        }

        private static ulong UInt64Property(ManagementBaseObject item, string name)
        {
            ulong? value = NullableUInt64Property(item, name);
            return value.HasValue ? value.Value : 0;
        }

        private static uint UInt32Property(ManagementBaseObject item, string name)
        {
            try { return item[name] == null ? 0 : Convert.ToUInt32(item[name], CultureInfo.InvariantCulture); }
            catch { return 0; }
        }

        private static ushort UInt16Property(ManagementBaseObject item, string name)
        {
            try { return item[name] == null ? (ushort)0 : Convert.ToUInt16(item[name], CultureInfo.InvariantCulture); }
            catch { return 0; }
        }

        private static uint UInt32Value(IDictionary<string, object> values, string key)
        {
            try { return !values.ContainsKey(key) || values[key] == null ? 0 : Convert.ToUInt32(values[key], CultureInfo.InvariantCulture); }
            catch { return 0; }
        }

        private static int Int32Value(IDictionary<string, object> values, string key)
        {
            try { return !values.ContainsKey(key) || values[key] == null ? 0 : Convert.ToInt32(values[key], CultureInfo.InvariantCulture); }
            catch { return 0; }
        }

        private static double DoubleValue(IDictionary<string, object> values, string key)
        {
            try { return !values.ContainsKey(key) || values[key] == null ? 0 : Convert.ToDouble(values[key], CultureInfo.InvariantCulture); }
            catch { return 0; }
        }

        private static bool BooleanValue(IDictionary<string, object> values, string key)
        {
            try { return values.ContainsKey(key) && values[key] != null && Convert.ToBoolean(values[key], CultureInfo.InvariantCulture); }
            catch { return false; }
        }

        private static bool Detected(IDictionary<string, string> values, string key)
        {
            string value;
            return values.TryGetValue(key, out value) &&
                   !string.IsNullOrWhiteSpace(value) &&
                   value.IndexOf("unavailable", StringComparison.OrdinalIgnoreCase) < 0 &&
                   value.IndexOf("unknown", StringComparison.OrdinalIgnoreCase) < 0;
        }

        private static string FirstText(ManagementBaseObject item, params string[] names)
        {
            foreach (string name in names)
            {
                string value = Clean(item[name]);
                if (!string.IsNullOrWhiteSpace(value)) return value;
            }
            return "Unknown slot";
        }

        private static string Clean(object value)
        {
            return Convert.ToString(value, CultureInfo.InvariantCulture).Trim();
        }

        private static string SafeError(Exception exception)
        {
            string value = exception == null ? "Unavailable" : exception.Message;
            value = (value ?? "Unavailable").Replace('\r', ' ').Replace('\n', ' ').Trim();
            return value.Length > 180 ? value.Substring(0, 177) + "..." : value;
        }

        private static void Report(Action<int, int, string> progress, int percent, int stage, string message)
        {
            if (progress != null) progress(percent, stage, message);
        }
    }
}
