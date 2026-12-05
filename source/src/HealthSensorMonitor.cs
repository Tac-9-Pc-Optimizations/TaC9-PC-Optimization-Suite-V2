using System;
using System.Collections.Generic;
using System.Globalization;
using LibreHardwareMonitor.Hardware;

namespace TaC9.X3DCoreTester
{
    internal sealed class HealthSensorReading
    {
        public string key { get; set; }
        public string category { get; set; }
        public string name { get; set; }
        public string device { get; set; }
        public string hardwareType { get; set; }
        public string source { get; set; }
        public string unit { get; set; }
        public double? value { get; set; }
        public double? minimum { get; set; }
        public double? maximum { get; set; }
        public double? average { get; set; }
        public long samples { get; set; }
        public string status { get; set; }
        public string error { get; set; }
    }

    internal sealed class HealthSensorStatistics
    {
        public double Minimum { get; private set; }
        public double Maximum { get; private set; }
        public double Average { get; private set; }
        public long Count { get; private set; }

        public void Include(double value)
        {
            if (double.IsNaN(value) || double.IsInfinity(value)) return;
            Minimum = Count == 0 ? value : Math.Min(Minimum, value);
            Maximum = Count == 0 ? value : Math.Max(Maximum, value);
            Count++;
            Average += (value - Average) / Count;
        }
    }

    internal sealed partial class HardwareMonitorService
    {
        private List<HealthSensorReading> healthReadings = new List<HealthSensorReading>();
        private readonly Dictionary<string, HealthSensorStatistics> healthRanges = new Dictionary<string, HealthSensorStatistics>();

        public Dictionary<string, object> ReadHealthSensors()
        {
            lock (sync)
            {
                string error = null;
                try { if (computer != null) RefreshInternal(false); }
                catch (Exception exception) { error = exception.Message; }
                // The returned rows are replaced, never mutated, by the next hardware sample.
                return new Dictionary<string, object>
                {
                    { "capturedUtc", (computer == null ? DateTime.UtcNow : lastRefreshUtc).ToString("o", CultureInfo.InvariantCulture) },
                    { "readings", computer == null || error != null ? new HealthSensorReading[0] : healthReadings.ToArray() },
                    { "support", ReadCpuSupport(error) },
                    { "cpuAccess", cpuAccess.ToArray() },
                    { "providerVersion", typeof(Computer).Assembly.GetName().Version.ToString() },
                    { "error", error ?? (computer == null ? openError ?? "Monitoring is not open." : providerError) }
                };
            }
        }

        private Dictionary<string, object> ReadCpuSupport(string error)
        {
            var support = HealthSensorSupport.Read(computer != null && error == null && healthReadings.Exists(row => row.hardwareType == "Cpu" && row.category == "TEMPERATURES" && row.value.HasValue), error ?? openError ?? providerError);
            string state = (string)support["state"];
            CpuSensorAccess failed = cpuAccess.Find(access => access.Failed);
            if (failed != null && (state == "ready" || state == "limited"))
            {
                support["state"] = "read-failed";
                support["title"] = "CPU detected, but sensor access failed";
                support["detail"] = failed.device + ": " + failed.FailureDetail + " Reopen TaC9 after sensor setup. Export the health report if this persists; keep Windows security protections enabled.";
            }
            support["cpuDetected"] = cpuAccess.Count > 0;
            support["cpuAccessFailures"] = cpuAccess.FindAll(access => access.Failed).Count;
            return support;
        }

        private void CollectHealthSensors(IHardware hardware, IList<HealthSensorReading> readings, CpuSensorAccess access)
        {
            foreach (ISensor sensor in hardware.Sensors)
            {
                bool temperature = sensor.SensorType == SensorType.Temperature;
                bool power = sensor.SensorType == SensorType.Power;
                string name = sensor.Name ?? string.Empty;
                bool memoryActivity = hardware.HardwareType == HardwareType.Memory &&
                    ((sensor.SensorType == SensorType.Data && (name == "Memory Used" || name == "Memory Available")) ||
                     (sensor.SensorType == SensorType.Load && name == "Memory"));
                string category, unit;
                double ceiling;
                if (!TryHealthSensorFormat(sensor.SensorType, hardware.HardwareType, name, memoryActivity, out category, out unit, out ceiling)) continue;
                if (power && (name.IndexOf("Limit", StringComparison.OrdinalIgnoreCase) >= 0 ||
                    name.IndexOf("Target", StringComparison.OrdinalIgnoreCase) >= 0)) continue;
                if (temperature && (name.IndexOf("Limit", StringComparison.OrdinalIgnoreCase) >= 0 ||
                    name.IndexOf("Resolution", StringComparison.OrdinalIgnoreCase) >= 0 ||
                    name.IndexOf("Warning Temperature", StringComparison.OrdinalIgnoreCase) >= 0 ||
                    name.IndexOf("Critical Temperature", StringComparison.OrdinalIgnoreCase) >= 0)) continue;
                double? value = sensor.Value.HasValue ? (double?)sensor.Value.Value : null;
                string accessError = access == null ? null : access.InvalidReason(sensor.SensorType, name);
                if (accessError != null) value = null;
                if (value.HasValue && (double.IsNaN(value.Value) || double.IsInfinity(value.Value) ||
                    (temperature ? value <= 0 || value >= 150 : value < 0 || value > ceiling) ||
                    ((power || sensor.SensorType == SensorType.Voltage) && value >= ceiling))) value = null;
                // Some GPU providers reuse an index for core voltage and connector pins.
                string key = sensor.Identifier.ToString() + "|" + name;
                HealthSensorStatistics range;
                healthRanges.TryGetValue(key, out range);
                if (value.HasValue)
                {
                    if (range == null) healthRanges[key] = range = new HealthSensorStatistics();
                    range.Include(value.Value);
                }
                // Unconnected motherboard headers are not extra usable sensors.
                if (!value.HasValue && range == null && accessError == null) continue;
                readings.Add(new HealthSensorReading
                {
                    key = key, category = category,
                    name = name, device = hardware.Name, hardwareType = hardware.HardwareType.ToString(),
                    source = "LibreHardwareMonitor", unit = unit, value = value,
                    minimum = range == null ? null : (double?)range.Minimum, maximum = range == null ? null : (double?)range.Maximum,
                    average = range == null ? null : (double?)range.Average, samples = range == null ? 0 : range.Count,
                    status = accessError == null ? null : "unavailable", error = accessError
                });
            }
            foreach (IHardware child in hardware.SubHardware) CollectHealthSensors(child, readings, access);
        }

        private static bool TryHealthSensorFormat(SensorType type, HardwareType hardware, string name, bool memoryActivity,
            out string category, out string unit, out double ceiling)
        {
            category = null; unit = null; ceiling = 0;
            if (memoryActivity)
            {
                category = "MEMORY_ACTIVITY"; unit = type == SensorType.Load ? "%" : "GiB";
                ceiling = type == SensorType.Load ? 100 : 1048576;
                return true;
            }
            switch (type)
            {
                case SensorType.Temperature: category = "TEMPERATURES"; unit = "C"; ceiling = 150; break;
                case SensorType.Voltage: category = "VOLTAGES"; unit = "V"; ceiling = 60; break;
                case SensorType.Power: category = "POWER"; unit = "W"; ceiling = 10000; break;
                case SensorType.Clock: category = "CLOCKS"; unit = "MHz"; ceiling = 100000; break;
                // Power utilization can exceed 100% of the provider's nominal target.
                case SensorType.Load: category = "UTILIZATION"; unit = "%"; ceiling = 1000; break;
                case SensorType.Fan: category = "COOLING"; unit = "RPM"; ceiling = 100000; break;
                case SensorType.Control:
                    if (name.IndexOf("Fan", StringComparison.OrdinalIgnoreCase) < 0 && name.IndexOf("Pump", StringComparison.OrdinalIgnoreCase) < 0) return false;
                    category = "COOLING"; unit = "%"; ceiling = 100; break;
                case SensorType.Current: category = "CURRENTS"; unit = "A"; ceiling = 10000; break;
                case SensorType.Throughput: category = "DATA_RATES"; unit = "B/s"; ceiling = 1e15; break;
                case SensorType.SmallData:
                    if (!hardware.ToString().StartsWith("Gpu", StringComparison.OrdinalIgnoreCase)) return false;
                    category = "GPU_MEMORY"; unit = "MiB"; ceiling = 1e9; break;
                default: return false;
            }
            return true;
        }
    }
}
