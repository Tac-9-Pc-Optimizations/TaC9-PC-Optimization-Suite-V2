using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Management;
using System.Runtime.InteropServices;
using System.Threading.Tasks;
using Microsoft.Win32;
using Row = System.Collections.Generic.Dictionary<string, object>;

namespace TaC9.PremiumSuite
{
    internal static class PremiumDashboardSnapshot
    {
        private const string Storage = @"root\Microsoft\Windows\Storage";

        private sealed class Provider
        {
            internal readonly string Name, Fields, Scope;
            internal Provider(string name, string fields, string scope = @"root\cimv2")
            {
                Name = name; Fields = fields; Scope = scope;
            }
        }

        private static readonly Provider[] Providers = {
            new Provider("Win32_OperatingSystem","Caption,OSArchitecture,Version,BuildNumber,InstallDate"),
            new Provider("Win32_Processor","Name,Manufacturer,NumberOfCores,NumberOfLogicalProcessors,CurrentClockSpeed,L2CacheSize,L3CacheSize"),
            new Provider("Win32_PhysicalMemory","ConfiguredClockSpeed,SMBIOSMemoryType"),
            new Provider("Win32_VideoController","Name,AdapterCompatibility,DriverVersion,PNPDeviceID"),
            new Provider("Win32_DeviceGuard","VirtualizationBasedSecurityStatus,SecurityServicesRunning,SecurityServicesConfigured",@"root\Microsoft\Windows\DeviceGuard"),
            new Provider("MSFT_Disk","Number,FriendlyName,Model,BusType",Storage),
            new Provider("MSFT_Partition","DiskNumber,DriveLetter",Storage),
            new Provider("Win32_ComputerSystem","PCSystemType"),
            new Provider("Win32_BaseBoard","Manufacturer,Product"),
            new Provider("Win32_BIOS","SMBIOSBIOSVersion"),
            new Provider("Win32_PowerPlan","ElementName,IsActive",@"root\cimv2\power")
        };
        private static readonly object ProviderLock = new object();
        private static readonly Dictionary<string,Task<List<Row>>> Pending = new Dictionary<string,Task<List<Row>>>();

        // One budget for the page. A provider that is still running is shared by
        // subsequent refreshes. Other providers can return data independently.
        private static Dictionary<string,List<Row>> ReadProviders()
        {
            var batch = new Dictionary<string,Task<List<Row>>>();
            lock (ProviderLock)
            {
                foreach (Provider source in Providers)
                {
                    Task<List<Row>> task;
                    if (!Pending.TryGetValue(source.Name,out task))
                    {
                        Provider provider = source;
                        task = Task.Run(() => Read(provider.Name,provider.Fields,provider.Scope));
                        Pending[source.Name] = task;
                    }
                    batch[source.Name] = task;
                }
            }
            try { Task.WaitAll(batch.Values.ToArray(), TimeSpan.FromSeconds(2)); }
            catch (AggregateException) { } // Each completed provider is checked separately below.
            var result = new Dictionary<string,List<Row>>();
            lock (ProviderLock)
            {
                foreach (var entry in batch)
                {
                    var task = entry.Value;
                    result[entry.Key] = task.Status == TaskStatus.RanToCompletion ? task.Result : new List<Row>();
                    Task<List<Row>> current;
                    if (task.IsCompleted && Pending.TryGetValue(entry.Key,out current) && current == task)
                    {
                        if (task.IsFaulted) task.Exception.Handle(e => true);
                        Pending.Remove(entry.Key);
                    }
                }
            }
            return result;
        }

        [DllImport("kernel32.dll")]
        private static extern bool GetFirmwareType(out uint firmware);
        [DllImport("kernel32.dll")]
        private static extern ulong GetTickCount64();
        [DllImport("kernel32.dll")]
        private static extern uint GetActiveProcessorCount(ushort group);

        // Each Windows provider can be absent independently (e.g. a VM or WinPE).
        // Only project the fields used by the dashboard, and release WMI objects here.
        private static List<Row> Read(string className, string fields, string scope = @"root\cimv2")
        {
            var rows = new List<Row>();
            try
            {
                using (var query = new ManagementObjectSearcher(scope, "SELECT " + fields + " FROM " + className))
                {
                    query.Options.Timeout = TimeSpan.FromSeconds(3);
                    using (var records = query.Get())
                    {
                        foreach (ManagementObject record in records)
                        using (record)
                        {
                            var row = new Row(StringComparer.OrdinalIgnoreCase);
                            foreach (var property in record.Properties) row[property.Name] = property.Value;
                            rows.Add(row);
                        }
                    }
                }
            }
            catch (ManagementException) { }
            catch (COMException) { }
            catch (UnauthorizedAccessException) { }
            return rows;
        }

        private static object Value(Row row, string key)
        {
            object value;
            return row != null && row.TryGetValue(key, out value) ? value : null;
        }

        private static string Text(object value)
        {
            string text = Convert.ToString(value, CultureInfo.InvariantCulture);
            return string.IsNullOrWhiteSpace(text) ? null : text.Trim();
        }

        private static long? Number(object value)
        {
            long number;
            return long.TryParse(Text(value), NumberStyles.Integer, CultureInfo.InvariantCulture, out number) ? (long?)number : null;
        }

        private static long? Positive(Row row, string key)
        {
            long? value = Number(Value(row, key));
            return value > 0 ? value : null;
        }

        private static object RegistryValue(string path, string name)
        {
            try { return Registry.GetValue(@"HKEY_LOCAL_MACHINE\" + path, name, null); }
            catch (UnauthorizedAccessException) { return null; }
            catch (System.Security.SecurityException) { return null; }
            catch (System.IO.IOException) { return null; }
        }

        private static string InstallTime(object wmiDate)
        {
            if (wmiDate == null) return null;
            try { return ManagementDateTimeConverter.ToDateTime(Text(wmiDate)).ToUniversalTime().ToString("o"); }
            catch (ArgumentException) { return null; }
        }

        private static Row WindowsInfo(Row os)
        {
            const string path = @"SOFTWARE\Microsoft\Windows NT\CurrentVersion";
            string build = Text(Value(os,"BuildNumber")) ?? Text(RegistryValue(path,"CurrentBuildNumber"));
            string edition = Text(Value(os,"Caption"));
            if (edition == null)
            {
                edition = Text(RegistryValue(path,"ProductName"));
                if (Number(build) >= 22000 && edition != null && edition.StartsWith("Windows 10 ",StringComparison.OrdinalIgnoreCase))
                    edition = "Windows 11 " + edition.Substring("Windows 10 ".Length);
            }
            object revision = RegistryValue(path,"UBR");
            if (build != null && revision != null) build += "." + Text(revision);
            string installed = InstallTime(Value(os,"InstallDate"));
            long? installedSeconds = Number(RegistryValue(path,"InstallDate"));
            if (installed == null && installedSeconds >= 0 && installedSeconds <= uint.MaxValue)
                installed = new DateTime(1970,1,1,0,0,0,DateTimeKind.Utc).AddSeconds(installedSeconds.Value).ToString("o");
            return new Row {
                {"edition",edition}, {"architecture",Text(Value(os,"OSArchitecture")) ?? (Environment.Is64BitOperatingSystem ? "64-bit" : "32-bit")},
                {"version",Text(RegistryValue(path,"DisplayVersion")) ?? Text(Value(os,"Version"))},
                {"build",build}, {"installed",installed}
            };
        }

        private static Row ProcessorInfo(List<Row> processors)
        {
            Row first = processors.FirstOrDefault();
            const string path = @"HARDWARE\DESCRIPTION\System\CentralProcessor\0";
            var data = new Row { {"name",Text(Value(first,"Name")) ?? Text(RegistryValue(path,"ProcessorNameString"))},
                {"vendor",Text(Value(first,"Manufacturer")) ?? Text(RegistryValue(path,"VendorIdentifier"))},
                {"clockMHz",Positive(first,"CurrentClockSpeed") ?? Number(RegistryValue(path,"~MHz"))} };
            string[,] totals = { {"cores","NumberOfCores"},{"threads","NumberOfLogicalProcessors"},{"l2KB","L2CacheSize"},{"l3KB","L3CacheSize"} };
            for (int i=0; i<totals.GetLength(0); i++)
            {
                long?[] entries = processors.Select(cpu => Positive(cpu,totals[i,1])).ToArray();
                data[totals[i,0]] = entries.Length != 0 && entries.All(n => n.HasValue) ? entries.Sum() : null;
            }
            if (data["threads"] == null)
            {
                uint threads = GetActiveProcessorCount(ushort.MaxValue);
                if (threads > 0) data["threads"] = threads;
            }
            return data;
        }

        private static Row MemoryInfo(List<Row> modules)
        {
            var memory = HealthSnapshotCollector.ReadMemoryStatus();
            var speeds = modules.Select(m => Positive(m,"ConfiguredClockSpeed")).Distinct().ToArray();
            var types = modules.Select(m => Number(Value(m,"SMBIOSMemoryType"))).Distinct().ToArray();
            memory["modules"] = modules.Count > 0 ? (object)modules.Count : null;
            memory["speedMTs"] = speeds.Length == 1 ? speeds[0] : null;
            memory["type"] = types.Length == 1 && types[0] > 2 ? HardwareInfo.FormatMemoryType((ushort)types[0].Value) : null;
            return memory;
        }

        private static Row[] GraphicsInfo(List<Row> adapters)
        {
            return adapters.Select(gpu => {
                string name = Text(Value(gpu,"Name")), driver = Text(Value(gpu,"DriverVersion"));
                string device = Text(Value(gpu,"PNPDeviceID"));
                string key = device == null ? null : Text(RegistryValue(@"SYSTEM\CurrentControlSet\Enum\" + device,"Driver"));
                // Win32_VideoController.AdapterRAM is a DWORD and can truncate modern GPUs.
                // Resolve the 64-bit value from the driver key for this specific PnP instance.
                long? bytes = key == null ? null : Number(RegistryValue(@"SYSTEM\CurrentControlSet\Control\Class\" + key, "HardwareInformation.qwMemorySize"));
                bool nvidiaHardware = device != null && device.StartsWith(@"PCI\VEN_10DE&", StringComparison.OrdinalIgnoreCase);
                return new Row { {"name",name},{"vendor",Text(Value(gpu,"AdapterCompatibility"))},{"nvidiaHardware",nvidiaHardware},
                    {"vramBytes",bytes > 0 ? bytes : null},{"driver",driver == null ? null : HardwareInfo.FormatGpuDriver(name ?? "",driver)} };
            }).ToArray();
        }

        private static string Firmware()
        {
            uint firmware;
            if (!GetFirmwareType(out firmware)) return null;
            return firmware == 2 ? "UEFI" : firmware == 1 ? "Legacy BIOS" : null;
        }

        private static Row SecurityInfo(Row guard)
        {
            long? status = Number(Value(guard,"VirtualizationBasedSecurityStatus"));
            var running = Value(guard,"SecurityServicesRunning") as Array;
            var configured = Value(guard,"SecurityServicesConfigured") as Array;
            bool active = running != null && running.Cast<object>().Any(v => Number(v) == 2);
            bool planned = configured != null && configured.Cast<object>().Any(v => Number(v) == 2);
            long? secure = Number(RegistryValue(@"SYSTEM\CurrentControlSet\Control\SecureBoot\State","UEFISecureBootEnabled"));
            return new Row {
                {"secureBoot",secure == 1 ? "Enabled" : secure == 0 ? "Disabled" : null},
                {"vbs",status == 2 ? "Running" : status == 1 ? "Configured, not running" : status == 0 ? "Disabled" : null},
                {"memoryIntegrity",active ? "Running" : planned ? "Configured, not running" : running != null && configured != null ? "Disabled" : null}
            };
        }

        private static Row[] Volumes(List<Row> disks, List<Row> partitions)
        {
            string systemDrive = Environment.GetEnvironmentVariable("SystemDrive") ?? Path.GetPathRoot(Environment.SystemDirectory).TrimEnd('\\');
            var volumes = new List<Row>();
            foreach (DriveInfo drive in DriveInfo.GetDrives())
            {
                DriveType type = drive.DriveType;
                if (type != DriveType.Fixed && type != DriveType.Removable) continue;
                string letter = drive.Name.TrimEnd('\\'), label = null, format = null;
                long? total = null, free = null;
                try
                {
                    if (drive.IsReady)
                    {
                        total = drive.TotalSize;
                        free = drive.TotalFreeSpace;
                        format = drive.DriveFormat;
                        label = Text(drive.VolumeLabel);
                    }
                }
                catch (IOException) { }
                catch (UnauthorizedAccessException) { }
                catch (System.Security.SecurityException) { }
                var partition = partitions.FirstOrDefault(p => {
                    object raw = Value(p,"DriveLetter");
                    return raw != null && string.Equals(Convert.ToChar(raw,CultureInfo.InvariantCulture) + ":", letter, StringComparison.OrdinalIgnoreCase);
                });
                long? diskNumber = Number(Value(partition,"DiskNumber"));
                var disk = diskNumber.HasValue ? disks.FirstOrDefault(p => Number(Value(p,"Number")) == diskNumber) : null;
                long? bus = Number(Value(disk,"BusType"));
                volumes.Add(new Row { {"letter",letter},{"label",label ?? (type == DriveType.Removable ? "Removable Disk" : "Local Disk")},{"fileSystem",format},
                    {"system",string.Equals(letter,systemDrive,StringComparison.OrdinalIgnoreCase)},{"usedBytes",free <= total ? total - free : null},{"freeBytes",free},{"totalBytes",total},
                    {"model",Text(Value(disk,"Model")) ?? Text(Value(disk,"FriendlyName"))},{"bus",bus.HasValue ? HealthSnapshotCollector.BusTypeName((ushort)bus.Value) : null} });
            }
            return volumes.OrderByDescending(v => (bool)v["system"]).ThenBy(v => (string)v["letter"]).ToArray();
        }

        internal static Row Collect()
        {
            var readings = ReadProviders();
            Row device = readings["Win32_ComputerSystem"].FirstOrDefault();
            string[] deviceTypes = {null,"Desktop","Mobile","Workstation","Enterprise server","SOHO server","Appliance PC","Performance server"};
            long type = Number(Value(device,"PCSystemType")) ?? 0;
            Row board = readings["Win32_BaseBoard"].FirstOrDefault(), bios = readings["Win32_BIOS"].FirstOrDefault();
            Row activePlan = readings["Win32_PowerPlan"].FirstOrDefault(p => object.Equals(Value(p,"IsActive"),true));
            const string firmware = @"HARDWARE\DESCRIPTION\System\BIOS";
            return new Row {
                {"capturedUtc",DateTime.UtcNow.ToString("o")},{"windows",WindowsInfo(readings["Win32_OperatingSystem"].FirstOrDefault())},
                {"device", new Row { {"name",Environment.MachineName},{"type",type >= 0 && type < deviceTypes.Length ? deviceTypes[type] : null} }},
                {"cpu",ProcessorInfo(readings["Win32_Processor"])},{"memory",MemoryInfo(readings["Win32_PhysicalMemory"])},{"gpus",GraphicsInfo(readings["Win32_VideoController"])},
                {"board",new Row { {"manufacturer",Text(Value(board,"Manufacturer")) ?? Text(RegistryValue(firmware,"BaseBoardManufacturer"))},
                    {"model",Text(Value(board,"Product")) ?? Text(RegistryValue(firmware,"BaseBoardProduct"))},
                    {"bios",Text(Value(bios,"SMBIOSBIOSVersion")) ?? Text(RegistryValue(firmware,"BIOSVersion"))},{"firmware",Firmware()} }},
                {"security",SecurityInfo(readings["Win32_DeviceGuard"].FirstOrDefault())},{"power",new Row { {"plan",Text(Value(activePlan,"ElementName"))},{"uptimeSeconds",GetTickCount64()/1000} }},
                {"volumes",Volumes(readings["MSFT_Disk"],readings["MSFT_Partition"])}
            };
        }
    }
}
