using System;
using System.Collections.Generic;
using System.Globalization;
using System.Management;
using System.Web.Script.Serialization;

namespace TaC9.PremiumSuite
{
    internal sealed class HardwareInfo
    {
        public static HardwareInfo Detect()
        {
            return new HardwareInfo();
        }

        public Dictionary<string, string> ToDictionary()
        {
            string cpu = ReadFirst("SELECT Name FROM Win32_Processor", "Name");
            string gpu = ReadFirst("SELECT Name FROM Win32_VideoController", "Name");
            string boardMaker = ReadFirst("SELECT Manufacturer FROM Win32_BaseBoard", "Manufacturer");
            string boardName = ReadFirst("SELECT Product FROM Win32_BaseBoard", "Product");
            string bios = ReadFirst("SELECT SMBIOSBIOSVersion FROM Win32_BIOS", "SMBIOSBIOSVersion");
            return new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase)
            {
                { "cpuName", cpu },
                { "gpuName", gpu },
                { "gpuDriver", ReadFirst("SELECT DriverVersion FROM Win32_VideoController", "DriverVersion") },
                { "boardFull", (boardMaker + " " + boardName).Trim() },
                { "biosFull", bios },
                { "osFull", ReadFirst("SELECT Caption FROM Win32_OperatingSystem", "Caption") },
                { "cores", Environment.ProcessorCount.ToString(CultureInfo.InvariantCulture) },
                { "threads", Environment.ProcessorCount.ToString(CultureInfo.InvariantCulture) }
            };
        }

        private static string ReadFirst(string query, string property)
        {
            try
            {
                using (ManagementObjectSearcher searcher = new ManagementObjectSearcher(query))
                using (ManagementObjectCollection results = searcher.Get())
                {
                    foreach (ManagementObject item in results)
                    {
                        string value = Convert.ToString(item[property], CultureInfo.InvariantCulture).Trim();
                        if (!string.IsNullOrWhiteSpace(value)) return value;
                    }
                }
            }
            catch { }
            return "Unavailable";
        }
    }

    internal static class HealthSnapshotHarness
    {
        private static int Main()
        {
            try
            {
                Dictionary<string, object> snapshot = HealthSnapshotCollector.Collect(HardwareInfo.Detect(), 1, null);
                JavaScriptSerializer serializer = new JavaScriptSerializer { MaxJsonLength = int.MaxValue };
                Console.Write(serializer.Serialize(snapshot));
                return 0;
            }
            catch (Exception exception)
            {
                Console.Error.WriteLine(exception);
                return 1;
            }
        }
    }
}
