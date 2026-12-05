using System;
using System.Globalization;
using System.IO;

namespace TaC9.X3DCoreTester
{
    internal static class CpuSensorPolicy
    {
        public static bool TryDescribe(
            string sensorType,
            string sensorName,
            out string category,
            out string unit,
            out int categoryOrder)
        {
            string type = (sensorType ?? string.Empty).Trim();
            string name = sensorName ?? string.Empty;
            category = null;
            unit = null;
            categoryOrder = int.MaxValue;

            if (type.Equals("Temperature", StringComparison.OrdinalIgnoreCase))
            {
                category = "TEMPERATURES";
                unit = "C";
                categoryOrder = 10;
            }
            else if (type.Equals("Clock", StringComparison.OrdinalIgnoreCase) ||
                     type.Equals("Frequency", StringComparison.OrdinalIgnoreCase))
            {
                category = name.IndexOf("Effective", StringComparison.OrdinalIgnoreCase) >= 0
                    ? "EFFECTIVE CLOCKS"
                    : "CLOCKS";
                unit = "MHz";
                categoryOrder = category == "EFFECTIVE CLOCKS" ? 20 : 30;
            }
            else if (type.Equals("Load", StringComparison.OrdinalIgnoreCase))
            {
                category = "CPU LOAD";
                unit = "%";
                categoryOrder = 40;
            }
            else if (type.Equals("Power", StringComparison.OrdinalIgnoreCase))
            {
                category = "POWER";
                unit = "W";
                categoryOrder = 50;
            }
            else if (type.Equals("Voltage", StringComparison.OrdinalIgnoreCase))
            {
                category = "VOLTAGE";
                unit = "V";
                categoryOrder = 60;
            }
            else if (type.Equals("Current", StringComparison.OrdinalIgnoreCase))
            {
                category = "CURRENT";
                unit = "A";
                categoryOrder = 70;
            }
            else if (type.Equals("Factor", StringComparison.OrdinalIgnoreCase))
            {
                category = "RATIOS / LIMITS";
                unit = "x";
                categoryOrder = 80;
            }
            else if (type.Equals("Level", StringComparison.OrdinalIgnoreCase) ||
                     type.Equals("Control", StringComparison.OrdinalIgnoreCase))
            {
                category = "RATIOS / LIMITS";
                unit = "%";
                categoryOrder = 80;
            }

            return category != null;
        }

        public static string FormatValue(double value, string unit)
        {
            string suffix = string.IsNullOrWhiteSpace(unit) ? string.Empty : " " + unit;
            string format;
            if (string.Equals(unit, "MHz", StringComparison.OrdinalIgnoreCase)) format = "#,0";
            else if (string.Equals(unit, "V", StringComparison.OrdinalIgnoreCase)) format = "0.000";
            else if (string.Equals(unit, "x", StringComparison.OrdinalIgnoreCase)) format = "0.00";
            else if (string.Equals(unit, "C", StringComparison.OrdinalIgnoreCase) ||
                     string.Equals(unit, "W", StringComparison.OrdinalIgnoreCase) ||
                     string.Equals(unit, "A", StringComparison.OrdinalIgnoreCase)) format = "0.00";
            else format = "0.0";
            return value.ToString(format, CultureInfo.InvariantCulture) + suffix;
        }

        public static bool IsPackageTemperature(string name)
        {
            string value = name ?? string.Empty;
            return value.IndexOf("Tctl", StringComparison.OrdinalIgnoreCase) >= 0 ||
                   value.IndexOf("Tdie", StringComparison.OrdinalIgnoreCase) >= 0 ||
                   value.IndexOf("CCD", StringComparison.OrdinalIgnoreCase) >= 0 ||
                   value.IndexOf("Package", StringComparison.OrdinalIgnoreCase) >= 0 ||
                   value.IndexOf("Core Max", StringComparison.OrdinalIgnoreCase) >= 0 ||
                   value.Equals("CPU", StringComparison.OrdinalIgnoreCase) ||
                   value.Equals("CPU Temperature", StringComparison.OrdinalIgnoreCase);
        }

        public static bool IsPackagePower(string name)
        {
            string value = name ?? string.Empty;
            return value.IndexOf("Package", StringComparison.OrdinalIgnoreCase) >= 0 ||
                   value.IndexOf("PPT", StringComparison.OrdinalIgnoreCase) >= 0 ||
                   value.Equals("CPU Cores", StringComparison.OrdinalIgnoreCase) ||
                   value.Equals("CPU Power", StringComparison.OrdinalIgnoreCase);
        }

        public static bool IsCpuFallbackSensor(string sensorType, string sensorName)
        {
            string type = (sensorType ?? string.Empty).Trim();
            string name = sensorName ?? string.Empty;
            string category;
            string unit;
            int order;
            if (!TryDescribe(type, name, out category, out unit, out order)) return false;

            bool cpuNamed = name.IndexOf("CPU", StringComparison.OrdinalIgnoreCase) >= 0 ||
                            name.IndexOf("Tctl", StringComparison.OrdinalIgnoreCase) >= 0 ||
                            name.IndexOf("Tdie", StringComparison.OrdinalIgnoreCase) >= 0 ||
                            name.IndexOf("CCD", StringComparison.OrdinalIgnoreCase) >= 0 ||
                            name.IndexOf("VCore", StringComparison.OrdinalIgnoreCase) >= 0 ||
                            name.IndexOf("SVI", StringComparison.OrdinalIgnoreCase) >= 0 ||
                            name.IndexOf("SoC", StringComparison.OrdinalIgnoreCase) >= 0;
            if (!cpuNamed) return false;

            return type.Equals("Temperature", StringComparison.OrdinalIgnoreCase) ||
                   type.Equals("Power", StringComparison.OrdinalIgnoreCase) ||
                   type.Equals("Voltage", StringComparison.OrdinalIgnoreCase) ||
                   type.Equals("Current", StringComparison.OrdinalIgnoreCase);
        }
    }

    internal static class CpuSensorRefreshPolicy
    {
        public const int DefaultIntervalMilliseconds = 250;
        public const int MinimumIntervalMilliseconds = 100;
        public const int MaximumIntervalMilliseconds = 5000;
        public const int StepMilliseconds = 50;

        private static readonly string SettingsPath = Path.Combine(
            Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
            "TaC9",
            "X3D Core Tester",
            "sensor-refresh-ms.txt");

        public static int Normalize(int value)
        {
            return Math.Max(MinimumIntervalMilliseconds, Math.Min(MaximumIntervalMilliseconds, value));
        }

        public static bool TryNormalize(string value, out int intervalMilliseconds)
        {
            int parsed;
            if (!int.TryParse(value, NumberStyles.Integer, CultureInfo.InvariantCulture, out parsed) ||
                parsed < MinimumIntervalMilliseconds ||
                parsed > MaximumIntervalMilliseconds)
            {
                intervalMilliseconds = DefaultIntervalMilliseconds;
                return false;
            }

            intervalMilliseconds = Normalize(parsed);
            return true;
        }

        public static int Load()
        {
            try
            {
                int value;
                return File.Exists(SettingsPath) && TryNormalize(File.ReadAllText(SettingsPath).Trim(), out value)
                    ? value
                    : DefaultIntervalMilliseconds;
            }
            catch
            {
                return DefaultIntervalMilliseconds;
            }
        }

        public static void Save(int intervalMilliseconds)
        {
            try
            {
                string directory = Path.GetDirectoryName(SettingsPath);
                if (!string.IsNullOrWhiteSpace(directory)) Directory.CreateDirectory(directory);
                File.WriteAllText(SettingsPath, Normalize(intervalMilliseconds).ToString(CultureInfo.InvariantCulture));
            }
            catch
            {
            }
        }
    }

    internal sealed class CpuSensorStatistics
    {
        public string Key { get; private set; }
        public string Category { get; private set; }
        public int CategoryOrder { get; private set; }
        public string Name { get; private set; }
        public string Unit { get; private set; }
        public double Current { get; private set; }
        public double Minimum { get; private set; }
        public double Maximum { get; private set; }
        public double Average { get { return sampleCount == 0 ? 0.0 : total / sampleCount; } }

        private double total;
        private long sampleCount;

        public CpuSensorStatistics(CpuSensorReading reading)
        {
            if (reading == null) throw new ArgumentNullException("reading");
            Key = reading.Key;
            Category = reading.Category;
            CategoryOrder = reading.CategoryOrder;
            Name = reading.Name;
            Unit = reading.Unit;
            Reset(reading.Value);
        }

        public void Update(double value)
        {
            Current = value;
            if (value < Minimum) Minimum = value;
            if (value > Maximum) Maximum = value;
            total += value;
            sampleCount++;
        }

        public void Reset(double value)
        {
            Current = value;
            Minimum = value;
            Maximum = value;
            total = value;
            sampleCount = 1;
        }
    }
}
