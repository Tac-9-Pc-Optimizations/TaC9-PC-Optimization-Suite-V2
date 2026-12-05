using System;
using System.Collections.Generic;

namespace TaC9.X3DCoreTester
{
    internal enum SessionState
    {
        Idle,
        Preparing,
        Running,
        Stopping,
        Passed,
        Failed,
        Stopped
    }

    internal sealed class HardwareSnapshot
    {
        public bool Available { get; set; }
        public double? TemperatureC { get; set; }
        public double? PackagePowerW { get; set; }
        public double? GpuTemperatureC { get; set; }
        public double? GpuHotspotC { get; set; }
        public double? GpuMemoryTemperatureC { get; set; }
        public double? GpuPackagePowerW { get; set; }
        public string Error { get; set; }
    }

    internal sealed class CpuSensorReading
    {
        public string Key { get; set; }
        public string Category { get; set; }
        public int CategoryOrder { get; set; }
        public string Name { get; set; }
        public string Unit { get; set; }
        public double Value { get; set; }
    }

    internal sealed class CpuSensorSnapshot
    {
        public bool Available { get; set; }
        public DateTime CapturedAtUtc { get; set; }
        public IList<CpuSensorReading> Readings { get; set; }
        public string Error { get; set; }

        public CpuSensorSnapshot()
        {
            Readings = new List<CpuSensorReading>();
        }
    }

    internal sealed class WheaFault
    {
        public DateTime Time { get; set; }
        public long EventId { get; set; }
        public string Message { get; set; }
        public int CoreAtDetection { get; set; }
    }

    internal sealed class SessionStatus
    {
        public SessionState State { get; set; }
        public string Message { get; set; }
        public string PhaseName { get; set; }
        public int PhaseIndex { get; set; }
        public int PhaseCount { get; set; }
        public int CurrentCore { get; set; }
        public int CurrentCorePosition { get; set; }
        public int CoreCount { get; set; }
        public int CurrentCorePercent { get; set; }
        public int OverallPercent { get; set; }
        public TimeSpan Elapsed { get; set; }
        public TimeSpan EstimatedRemaining { get; set; }
        public double? TemperatureC { get; set; }
        public double? PackagePowerW { get; set; }
        public int WheaCount { get; set; }
        public string ReportDirectory { get; set; }

        public bool IsActive
        {
            get
            {
                return State == SessionState.Preparing ||
                       State == SessionState.Running ||
                       State == SessionState.Stopping;
            }
        }

        public SessionStatus Clone()
        {
            return (SessionStatus)MemberwiseClone();
        }
    }

    internal sealed class SessionCompletedEventArgs : EventArgs
    {
        public SessionState State { get; private set; }
        public string Reason { get; private set; }
        public string ReportDirectory { get; private set; }

        public SessionCompletedEventArgs(SessionState state, string reason, string reportDirectory)
        {
            State = state;
            Reason = reason;
            ReportDirectory = reportDirectory;
        }
    }
}
