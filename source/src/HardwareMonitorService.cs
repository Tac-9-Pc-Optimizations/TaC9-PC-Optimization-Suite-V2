using System;
using System.Collections.Generic;
using System.Threading;
using LibreHardwareMonitor.Hardware;

namespace TaC9.X3DCoreTester
{
    internal sealed partial class HardwareMonitorService : IDisposable
    {
        private readonly object sync = new object();
        private readonly bool includeGpu;
        private Computer computer;
        private string openError;
        private readonly List<string> providerOpenErrors = new List<string>();
        private string providerError;
        private readonly List<CpuSensorAccess> cpuAccess = new List<CpuSensorAccess>();
        private DateTime lastRefreshUtc;
        private HardwareSnapshot cachedSummary;
        private CpuSensorSnapshot cachedSensors;
        private int refreshIntervalMilliseconds = CpuSensorRefreshPolicy.DefaultIntervalMilliseconds;

        public HardwareMonitorService()
            : this(false)
        {
        }

        public HardwareMonitorService(bool includeGpu)
        {
            this.includeGpu = includeGpu;
        }

        public int RefreshIntervalMilliseconds
        {
            get
            {
                lock (sync) return refreshIntervalMilliseconds;
            }
        }

        public int SetRefreshInterval(int intervalMilliseconds, bool persist)
        {
            int normalized = CpuSensorRefreshPolicy.Normalize(intervalMilliseconds);
            lock (sync) refreshIntervalMilliseconds = normalized;
            if (persist) CpuSensorRefreshPolicy.Save(normalized);
            return normalized;
        }

        public bool Open()
        {
            lock (sync)
            {
                if (computer != null) return true;
                string cpuOnlyError;
                if (TryOpen(includeGpu, out cpuOnlyError))
                {
                    openError = null;
                    return true;
                }

                CloseComputer();
                string motherboardError;
                if (TryOpen(!includeGpu, out motherboardError))
                {
                    openError = null;
                    return true;
                }

                CloseComputer();
                openError = "No valid CPU thermal reading was found after checking the processor and CPU-labelled motherboard sensors. " +
                            "This can happen when another monitoring utility owns sensor access or the board sensor driver is blocked. " +
                            "CPU scan: " + cpuOnlyError + " Motherboard fallback: " + motherboardError;
                return false;
            }
        }

        public HardwareSnapshot Read()
        {
            lock (sync)
            {
                if (computer == null)
                {
                    return new HardwareSnapshot { Available = false, Error = openError ?? "Hardware monitoring is not open." };
                }

                try
                {
                    RefreshInternal(false);
                    return CloneSummary(cachedSummary);
                }
                catch (Exception exception)
                {
                    return new HardwareSnapshot { Available = false, Error = exception.Message };
                }
            }
        }

        public HardwareSnapshot ReadFresh()
        {
            lock (sync)
            {
                if (computer == null)
                {
                    return new HardwareSnapshot { Available = false, Error = openError ?? "Hardware monitoring is not open." };
                }

                try
                {
                    RefreshInternal(true);
                    return CloneSummary(cachedSummary);
                }
                catch (Exception exception)
                {
                    return new HardwareSnapshot { Available = false, Error = exception.Message };
                }
            }
        }

        public CpuSensorSnapshot ReadCpuSensors()
        {
            lock (sync)
            {
                if (computer == null)
                {
                    return new CpuSensorSnapshot
                    {
                        Available = false,
                        CapturedAtUtc = DateTime.UtcNow,
                        Error = openError ?? "Hardware monitoring is not open."
                    };
                }

                try
                {
                    RefreshInternal(false);
                    return CloneSensors(cachedSensors);
                }
                catch (Exception exception)
                {
                    return new CpuSensorSnapshot
                    {
                        Available = false,
                        CapturedAtUtc = DateTime.UtcNow,
                        Error = exception.Message
                    };
                }
            }
        }

        public void Dispose()
        {
            lock (sync)
            {
                CloseComputer();
            }
        }

        private bool TryOpen(bool includeMotherboard, out string error)
        {
            try
            {
                Computer instance = new Computer();
                computer = instance;
                instance.Open();
                providerOpenErrors.Clear();
                // Open independent groups separately so a failed CPU or board does not suppress working GPU/RAM readings.
                EnableProvider("CPU", () => instance.IsCpuEnabled = true);
                if (includeMotherboard) EnableProvider("Motherboard", () => instance.IsMotherboardEnabled = true);
                if (includeGpu)
                {
                    EnableProvider("GPU", () => instance.IsGpuEnabled = true);
                    EnableProvider("Memory", () => instance.IsMemoryEnabled = true);
                    EnableProvider("Storage", () => instance.IsStorageEnabled = true);
                }
                ClearCache();

                const int attempts = 4;
                for (int attempt = 0; attempt < attempts; attempt++)
                {
                    RefreshInternal(true);
                    if (cachedSummary != null && (cachedSummary.TemperatureC.HasValue ||
                        (includeGpu && healthReadings.Count > 0)))
                    {
                        error = null;
                        return true;
                    }

                    if (attempt + 1 < attempts) Thread.Sleep(120);
                }

                int rows = cachedSensors == null || cachedSensors.Readings == null ? 0 : cachedSensors.Readings.Count;
                error = rows > 0
                    ? rows + " telemetry rows were found, but none contained a valid CPU thermal value."
                    : "No compatible telemetry rows were reported.";
                return false;
            }
            catch (Exception exception)
            {
                error = exception.Message;
                return false;
            }
        }

        private void CloseComputer()
        {
            if (computer != null)
            {
                try { computer.Close(); } catch { }
                computer = null;
            }
            ClearCache();
        }

        private void EnableProvider(string name, Action enable)
        {
            try { enable(); }
            catch (Exception error) { providerOpenErrors.Add(name + ": " + error.Message); }
        }

        private void RefreshInternal(bool force)
        {
            DateTime now = DateTime.UtcNow;
            if (!force && cachedSummary != null && cachedSensors != null &&
                now - lastRefreshUtc < TimeSpan.FromMilliseconds(refreshIntervalMilliseconds))
            {
                return;
            }

            double? preferredTemperature = null;
            double? fallbackTemperature = null;
            double? packagePower = null;
            double? gpuTemperature = null;
            double? gpuHotspot = null;
            double? gpuMemoryTemperature = null;
            double? gpuPackagePower = null;
            List<CpuSensorReading> readings = new List<CpuSensorReading>();
            List<HealthSensorReading> health = new List<HealthSensorReading>();
            List<string> errors = new List<string>(providerOpenErrors);
            cpuAccess.Clear();

            foreach (IHardware hardware in computer.Hardware)
            {
                try
                {
                CpuSensorAccess access = CpuSensorAccess.Inspect(hardware);
                if (access != null) cpuAccess.Add(access);
                UpdateHardware(hardware);
                if (includeGpu) CollectHealthSensors(hardware, health, access);
                ReadHardwareSensors(
                    hardware,
                    readings,
                    ref preferredTemperature,
                    ref fallbackTemperature,
                    ref packagePower,
                    hardware.HardwareType == HardwareType.Cpu, access);
                if (includeGpu)
                {
                    ReadGpuSensors(
                        hardware,
                        ref gpuTemperature,
                        ref gpuHotspot,
                        ref gpuMemoryTemperature,
                        ref gpuPackagePower,
                        IsGpuHardware(hardware.HardwareType));
                }
                }
                catch (Exception error) { errors.Add(hardware.HardwareType + " / " + hardware.Name + ": " + error.Message); }
            }

            providerError = errors.Count == 0 ? null : string.Join("; ", errors);

            cachedSummary = new HardwareSnapshot
            {
                Available = preferredTemperature.HasValue || fallbackTemperature.HasValue,
                TemperatureC = preferredTemperature ?? fallbackTemperature,
                PackagePowerW = packagePower,
                GpuTemperatureC = gpuTemperature,
                GpuHotspotC = gpuHotspot,
                GpuMemoryTemperatureC = gpuMemoryTemperature,
                GpuPackagePowerW = gpuPackagePower,
                Error = providerError
            };
            cachedSensors = new CpuSensorSnapshot
            {
                Available = readings.Count > 0,
                CapturedAtUtc = now,
                Readings = readings,
                Error = readings.Count > 0 ? null : "No supported CPU telemetry rows were reported by this processor."
            };
            lastRefreshUtc = now;
            healthReadings = health;
        }

        private void ClearCache()
        {
            cachedSummary = null;
            cachedSensors = null;
            healthReadings = new List<HealthSensorReading>();
            cpuAccess.Clear();
            lastRefreshUtc = DateTime.MinValue;
        }

        private static void UpdateHardware(IHardware hardware)
        {
            hardware.Update();
            foreach (IHardware child in hardware.SubHardware)
            {
                UpdateHardware(child);
            }
        }

        private static void ReadHardwareSensors(
            IHardware hardware,
            IList<CpuSensorReading> readings,
            ref double? preferredTemperature,
            ref double? fallbackTemperature,
            ref double? packagePower,
            bool cpuHardware, CpuSensorAccess access)
        {
            foreach (ISensor sensor in hardware.Sensors)
            {
                if (access != null && access.InvalidReason(sensor.SensorType, sensor.Name) != null) continue;
                if (!sensor.Value.HasValue) continue;
                double value = sensor.Value.Value;
                if (double.IsNaN(value) || double.IsInfinity(value)) continue;

                string sensorType = sensor.SensorType.ToString();
                string sensorName = sensor.Name ?? string.Empty;
                if (!cpuHardware && !CpuSensorPolicy.IsCpuFallbackSensor(sensorType, sensorName)) continue;

                if (sensor.SensorType == SensorType.Temperature && value > 0.0 && value < 130.0)
                {
                    if (!fallbackTemperature.HasValue || value > fallbackTemperature.Value)
                    {
                        fallbackTemperature = value;
                    }

                    if (CpuSensorPolicy.IsPackageTemperature(sensorName))
                    {
                        if (!preferredTemperature.HasValue || value > preferredTemperature.Value)
                        {
                            preferredTemperature = value;
                        }
                    }
                }
                else if (sensor.SensorType == SensorType.Power && value >= 0.0 && value < 1000.0)
                {
                    if (CpuSensorPolicy.IsPackagePower(sensorName) ||
                        sensorName.IndexOf("CPU", StringComparison.OrdinalIgnoreCase) >= 0)
                    {
                        if (!packagePower.HasValue || value > packagePower.Value)
                        {
                            packagePower = value;
                        }
                    }
                }

                CpuSensorReading reading = CreateCpuSensorReading(sensor, value);
                if (reading != null) readings.Add(reading);
            }

            foreach (IHardware child in hardware.SubHardware)
            {
                ReadHardwareSensors(
                    child,
                    readings,
                    ref preferredTemperature,
                    ref fallbackTemperature,
                    ref packagePower,
                    cpuHardware || child.HardwareType == HardwareType.Cpu, access);
            }
        }

        private static CpuSensorReading CreateCpuSensorReading(ISensor sensor, double value)
        {
            string sensorType = sensor.SensorType.ToString();
            string sensorName = string.IsNullOrWhiteSpace(sensor.Name) ? sensorType : sensor.Name.Trim();
            string category;
            string unit;
            int categoryOrder;
            if (!CpuSensorPolicy.TryDescribe(sensorType, sensorName, out category, out unit, out categoryOrder))
            {
                return null;
            }

            string key;
            try
            {
                key = sensor.Identifier.ToString();
            }
            catch
            {
                key = sensorType + ":" + sensor.Index + ":" + sensorName;
            }

            return new CpuSensorReading
            {
                Key = key,
                Category = category,
                CategoryOrder = categoryOrder,
                Name = sensorName,
                Unit = unit,
                Value = value
            };
        }

        private static void ReadGpuSensors(
            IHardware hardware,
            ref double? temperature,
            ref double? hotspot,
            ref double? memoryTemperature,
            ref double? packagePower,
            bool gpuHardware)
        {
            if (gpuHardware)
            {
                foreach (ISensor sensor in hardware.Sensors)
                {
                    if (!sensor.Value.HasValue) continue;
                    double value = sensor.Value.Value;
                    if (double.IsNaN(value) || double.IsInfinity(value)) continue;
                    string name = sensor.Name ?? string.Empty;

                    if (sensor.SensorType == SensorType.Temperature && value > 0.0 && value < 150.0)
                    {
                        if (IsGpuHotspot(name))
                        {
                            if (!hotspot.HasValue || value > hotspot.Value) hotspot = value;
                        }
                        else if (IsGpuMemoryTemperature(name))
                        {
                            if (!memoryTemperature.HasValue || value > memoryTemperature.Value) memoryTemperature = value;
                        }
                        else if (IsGpuCoreTemperature(name))
                        {
                            if (!temperature.HasValue || value > temperature.Value) temperature = value;
                        }
                    }
                    else if (sensor.SensorType == SensorType.Power && value >= 0.0 && value < 2000.0 &&
                             IsGpuPackagePower(name))
                    {
                        packagePower = value;
                    }
                }
            }

            foreach (IHardware child in hardware.SubHardware)
            {
                ReadGpuSensors(
                    child,
                    ref temperature,
                    ref hotspot,
                    ref memoryTemperature,
                    ref packagePower,
                    gpuHardware || IsGpuHardware(child.HardwareType));
            }
        }

        private static bool IsGpuHardware(HardwareType hardwareType)
        {
            return hardwareType.ToString().StartsWith("Gpu", StringComparison.OrdinalIgnoreCase);
        }

        private static bool IsGpuCoreTemperature(string name)
        {
            return string.Equals(name.Trim(), "GPU Core", StringComparison.OrdinalIgnoreCase) ||
                   string.Equals(name.Trim(), "GPU", StringComparison.OrdinalIgnoreCase);
        }

        private static bool IsGpuHotspot(string name)
        {
            string compact = (name ?? string.Empty).Replace(" ", string.Empty);
            return compact.IndexOf("GPUHotSpot", StringComparison.OrdinalIgnoreCase) >= 0 ||
                   compact.IndexOf("GPUHotspot", StringComparison.OrdinalIgnoreCase) >= 0;
        }

        private static bool IsGpuMemoryTemperature(string name)
        {
            return name.IndexOf("Memory", StringComparison.OrdinalIgnoreCase) >= 0 &&
                   (name.IndexOf("Junction", StringComparison.OrdinalIgnoreCase) >= 0 ||
                    name.IndexOf("Temperature", StringComparison.OrdinalIgnoreCase) >= 0);
        }

        private static bool IsGpuPackagePower(string name)
        {
            string value = (name ?? string.Empty).Trim();
            return string.Equals(value, "GPU Package", StringComparison.OrdinalIgnoreCase) ||
                   string.Equals(value, "GPU Power", StringComparison.OrdinalIgnoreCase) ||
                   string.Equals(value, "GPU Board Power", StringComparison.OrdinalIgnoreCase);
        }

        private static HardwareSnapshot CloneSummary(HardwareSnapshot source)
        {
            if (source == null) return new HardwareSnapshot { Available = false, Error = "No hardware sample is available." };
            return new HardwareSnapshot
            {
                Available = source.Available,
                TemperatureC = source.TemperatureC,
                PackagePowerW = source.PackagePowerW,
                GpuTemperatureC = source.GpuTemperatureC,
                GpuHotspotC = source.GpuHotspotC,
                GpuMemoryTemperatureC = source.GpuMemoryTemperatureC,
                GpuPackagePowerW = source.GpuPackagePowerW,
                Error = source.Error
            };
        }

        private static CpuSensorSnapshot CloneSensors(CpuSensorSnapshot source)
        {
            CpuSensorSnapshot result = new CpuSensorSnapshot();
            if (source == null)
            {
                result.Available = false;
                result.CapturedAtUtc = DateTime.UtcNow;
                result.Error = "No CPU sensor sample is available.";
                return result;
            }

            result.Available = source.Available;
            result.CapturedAtUtc = source.CapturedAtUtc;
            result.Error = source.Error;
            foreach (CpuSensorReading reading in source.Readings)
            {
                result.Readings.Add(new CpuSensorReading
                {
                    Key = reading.Key,
                    Category = reading.Category,
                    CategoryOrder = reading.CategoryOrder,
                    Name = reading.Name,
                    Unit = reading.Unit,
                    Value = reading.Value
                });
            }
            return result;
        }
    }
}
