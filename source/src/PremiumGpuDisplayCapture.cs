        public sealed class RecoveryDisplayState
        {
            public string DeviceName;
            public string MonitorInterface;
            public uint DisplayId;
            public uint NvidiaLuid;
            public uint SourceGroup;
            public byte[] WindowsMode;
            public byte[] OutputColor;
            public byte[] SourceMode;
            public byte[] TargetMode;
            public int DigitalVibrance;
            public int Hue;
            public int[] GammaRegistry;
            public int OutputMode;
        }

        [UnmanagedFunctionPointer(CallingConvention.Cdecl)]
        private delegate int RecoveryGetOutputMode(uint displayId, out int mode);

        private static byte[] RecoveryStructBytes(object value)
        {
            int size = Marshal.SizeOf(value);
            IntPtr memory = AllocateZero(size);
            try {
                Marshal.StructureToPtr(value, memory, false);
                byte[] data = new byte[size];
                Marshal.Copy(memory, data, 0, size);
                return data;
            } finally { Marshal.FreeHGlobal(memory); }
        }

        public static RecoveryDisplayState[] CaptureRecoveryState()
        {
            InitializeNvApi();
            NvidiaTuneResult result = new NvidiaTuneResult();
            List<DisplayContext> displays = EnumerateNvidiaDisplays(result);
            if (displays.Count == 0) throw new InvalidOperationException("No active NVIDIA displays were found.");
            Dictionary<uint, RecoveryDisplayState> saved = new Dictionary<uint, RecoveryDisplayState>();
            RecoveryGetOutputMode getOutputMode = Load<RecoveryGetOutputMode>(0x81fed88d, false);
            foreach (DisplayContext display in displays) {
                if (!display.HasColorBefore || !display.HasDvcBefore || !display.HasHueBefore)
                    throw new InvalidOperationException("A required NVIDIA display setting could not be read.");
                DisplayDevice monitor = new DisplayDevice();
                monitor.cb = Marshal.SizeOf(typeof(DisplayDevice));
                if (!EnumDisplayDevices(display.Result.DeviceName, 0, ref monitor, 1) || String.IsNullOrEmpty(monitor.DeviceID))
                    throw new InvalidOperationException("The physical monitor identity could not be read.");
                RecoveryDisplayState state = new RecoveryDisplayState();
                state.DeviceName = display.Result.DeviceName;
                state.MonitorInterface = monitor.DeviceID;
                state.DisplayId = display.Result.DisplayId;
                state.NvidiaLuid = display.Luid;
                state.WindowsMode = RecoveryStructBytes(display.CurrentMode);
                state.OutputColor = RecoveryStructBytes(display.ColorBefore);
                state.DigitalVibrance = display.DvcBefore.CurrentLevel;
                state.Hue = display.HueBefore.CurrentAngle;
                state.GammaRegistry = display.GammaRegistryBefore;
                state.OutputMode = -1;
                int outputMode;
                if (getOutputMode != null && getOutputMode(state.DisplayId, out outputMode) == NvApiOk) state.OutputMode = outputMode;
                saved.Add(state.DisplayId, state);
            }
            using (DisplayConfigBuffer buffer = GetDisplayConfig()) {
                if (buffer == null) throw new InvalidOperationException("NVIDIA display topology could not be read.");
                for (int i = 0; i < buffer.Count; i++) {
                    PathInfoV2 path = (PathInfoV2)Marshal.PtrToStructure(Add(buffer.Paths, i * 48), typeof(PathInfoV2));
                    for (int j = 0; j < path.TargetInfoCount; j++) {
                        PathTargetInfoV2 target = (PathTargetInfoV2)Marshal.PtrToStructure(Add(path.TargetInfo, j * 24), typeof(PathTargetInfoV2));
                        RecoveryDisplayState state;
                        if (!saved.TryGetValue(target.DisplayId, out state)) throw new InvalidOperationException("An active NVIDIA target has no monitor identity.");
                        if (path.SourceModeInfo == IntPtr.Zero || target.Details == IntPtr.Zero) throw new InvalidOperationException("Incomplete NVIDIA display topology.");
                        if (state.TargetMode != null) throw new InvalidOperationException("Duplicate NVIDIA display target.");
                        state.SourceGroup = path.SourceId;
                        state.SourceMode = new byte[32];
                        state.TargetMode = new byte[128];
                        Marshal.Copy(path.SourceModeInfo, state.SourceMode, 0, 32);
                        Marshal.Copy(target.Details, state.TargetMode, 0, 128);
                    }
                }
            }
            foreach (RecoveryDisplayState state in saved.Values)
                if (state.TargetMode == null) throw new InvalidOperationException("A monitor has no saved NVIDIA mode.");
            RecoveryDisplayState[] output = new RecoveryDisplayState[saved.Count];
            saved.Values.CopyTo(output, 0);
            return output;
        }

        public static void ValidateRecoveryState(RecoveryDisplayState[] states)
        {
            ConfigureRecoveryState(states, false);
        }

        public static void RestoreRecoveryState(RecoveryDisplayState[] states)
        {
            ConfigureRecoveryState(states, true);
        }

        private static T RecoveryReadStruct<T>(byte[] bytes) where T : struct
        {
            if (bytes == null || bytes.Length != Marshal.SizeOf(typeof(T))) throw new InvalidOperationException("Invalid saved display structure size.");
            IntPtr memory = AllocateZero(bytes.Length);
            try {
                Marshal.Copy(bytes, 0, memory, bytes.Length);
                return (T)Marshal.PtrToStructure(memory, typeof(T));
            } finally { Marshal.FreeHGlobal(memory); }
        }

        private static void ConfigureRecoveryState(RecoveryDisplayState[] states, bool apply)
        {
            RecoveryDisplayState[] current = CaptureRecoveryState();
            if (states == null || states.Length != current.Length) throw new InvalidOperationException("The connected monitor count changed.");
            Dictionary<uint, RecoveryDisplayState> byId = new Dictionary<uint, RecoveryDisplayState>();
            Dictionary<uint, uint> groupMap = new Dictionary<uint, uint>();
            HashSet<uint> usedGroups = new HashSet<uint>();
            foreach (RecoveryDisplayState state in states) {
                if (state == null || state.WindowsMode == null || state.WindowsMode.Length != 220 || state.OutputColor == null || state.OutputColor.Length != 24 || state.SourceMode == null || state.SourceMode.Length != 32 || state.TargetMode == null || state.TargetMode.Length != 128)
                    throw new InvalidOperationException("The saved display record is incomplete.");
                if (BitConverter.ToUInt32(state.TargetMode, 0) != AdvancedTargetVersion1 || BitConverter.ToUInt32(state.OutputColor, 0) != ColorVersion5)
                    throw new InvalidOperationException("The saved display record uses an unsupported version.");
                if (state.GammaRegistry == null || state.GammaRegistry.Length != 10 || Array.Exists(state.GammaRegistry, value => value < 0))
                    throw new InvalidOperationException("The original desktop gamma settings are unavailable.");
                if (state.GammaRegistry[9] != 1) throw new InvalidOperationException("Default or externally managed gamma requires additional recovery support.");
                for (int channel = 0; channel < 3; channel++)
                    if (state.GammaRegistry[channel] > 200 || state.GammaRegistry[channel + 3] >= 200 || state.GammaRegistry[channel + 6] < 1 || state.GammaRegistry[channel + 6] > 1000)
                        throw new InvalidOperationException("Saved desktop gamma values are outside the supported range.");
                if (state.Hue < 0 || state.Hue > 359) throw new InvalidOperationException("Saved hue is outside the supported range.");
                if (state.OutputMode != 0) throw new InvalidOperationException("HDR or an unknown output mode requires additional recovery support.");
                RecoveryDisplayState match = null;
                foreach (RecoveryDisplayState candidate in current) {
                    if (!String.Equals(candidate.MonitorInterface, state.MonitorInterface, StringComparison.OrdinalIgnoreCase)) continue;
                    if (match != null) throw new InvalidOperationException("Monitor identity is ambiguous.");
                    match = candidate;
                }
                if (match == null || byId.ContainsKey(match.DisplayId)) throw new InvalidOperationException("An original monitor is missing or duplicated.");
                uint existingGroup;
                if (groupMap.TryGetValue(state.SourceGroup, out existingGroup)) {
                    if (existingGroup != match.SourceGroup) throw new InvalidOperationException("Monitor clone grouping changed.");
                } else {
                    if (!usedGroups.Add(match.SourceGroup)) throw new InvalidOperationException("Monitor clone grouping changed.");
                    groupMap.Add(state.SourceGroup, match.SourceGroup);
                }
                byId.Add(match.DisplayId, state);
                ColorData color = RecoveryReadStruct<ColorData>(state.OutputColor);
                color.Command = 3;
                if (_colorControl(match.DisplayId, ref color) != NvApiOk) throw new InvalidOperationException("The saved output color failed NVIDIA validation.");
            }
            if (_setDisplayConfig == null) throw new InvalidOperationException("NVIDIA display restoration is unavailable.");
            using (DisplayConfigBuffer buffer = GetDisplayConfig()) {
                for (int i = 0; i < buffer.Count; i++) {
                    PathInfoV2 path = (PathInfoV2)Marshal.PtrToStructure(Add(buffer.Paths, i * 48), typeof(PathInfoV2));
                    byte[] groupSource = null;
                    for (int j = 0; j < path.TargetInfoCount; j++) {
                        PathTargetInfoV2 target = (PathTargetInfoV2)Marshal.PtrToStructure(Add(path.TargetInfo, j * 24), typeof(PathTargetInfoV2));
                        RecoveryDisplayState state;
                        if (!byId.TryGetValue(target.DisplayId, out state)) throw new InvalidOperationException("Unexpected display target.");
                        if (groupSource != null && Convert.ToBase64String(groupSource) != Convert.ToBase64String(state.SourceMode)) throw new InvalidOperationException("Cloned monitors have inconsistent source modes.");
                        groupSource = state.SourceMode;
                        Marshal.Copy(state.SourceMode, 0, path.SourceModeInfo, 32);
                        Marshal.Copy(state.TargetMode, 0, target.Details, 128);
                    }
                }
                // NVIDIA validates only. This flag does not apply or persist it.
                int status = _setDisplayConfig(buffer.Count, buffer.Paths, DisplayConfigValidateOnly);
                if (status != NvApiOk) throw new InvalidOperationException("The saved monitor configuration failed NVIDIA validation: " + status);
                if (apply) {
                    status = _setDisplayConfig(buffer.Count, buffer.Paths, DisplayConfigSaveToPersistence | DisplayConfigDriverReloadAllowed);
                    if (status != NvApiOk) throw new InvalidOperationException("The saved monitor configuration could not be applied: " + status);
                }
            }
            if (!apply) return;
            NvidiaTuneResult afterMode = new NvidiaTuneResult();
            foreach (DisplayContext display in EnumerateNvidiaDisplays(afterMode)) {
                RecoveryDisplayState state;
                if (!byId.TryGetValue(display.Result.DisplayId, out state)) throw new InvalidOperationException("Display identity changed during restoration.");
                ColorData color = RecoveryReadStruct<ColorData>(state.OutputColor);
                color.Command = 2;
                if (_colorControl(display.Result.DisplayId, ref color) != NvApiOk) throw new InvalidOperationException("Output color restoration failed.");
                DvcInfo vibrance = display.DvcBefore;
                if (!display.HasDvcBefore || state.DigitalVibrance < vibrance.MinimumLevel || state.DigitalVibrance > vibrance.MaximumLevel) throw new InvalidOperationException("Saved vibrance is outside the monitor's supported range.");
                vibrance.CurrentLevel = state.DigitalVibrance;
                if (_setDvc(display.DisplayHandle, 0, ref vibrance) != NvApiOk) throw new InvalidOperationException("Digital vibrance restoration failed.");
                if (_setHue(display.DisplayHandle, 0, state.Hue) != NvApiOk) throw new InvalidOperationException("Hue restoration failed.");
                GammaCorrection gamma = new GammaCorrection();
                gamma.Version = GammaVersion1; gamma.Unknown = 1; gamma.Ramp = new float[3072];
                for (int point = 0; point < 1024; point++)
                    for (int channel = 0; channel < 3; channel++)
                        gamma.Ramp[point * 3 + channel] = CalculateGammaPoint(point, state.GammaRegistry[channel], state.GammaRegistry[channel + 3], state.GammaRegistry[channel + 6]);
                if (_setGamma(display.Result.DisplayId, ref gamma) != NvApiOk) throw new InvalidOperationException("Desktop gamma restoration failed.");
                string keyPath = "Software\\NVIDIA Corporation\\Global\\NVTweak\\Devices\\" + display.Luid + "-0\\Color";
                using (RegistryKey key = Registry.CurrentUser.CreateSubKey(keyPath)) {
                    if (key == null) throw new InvalidOperationException("Desktop color registry could not be opened.");
                    for (int index = 0; index < 9; index++) key.SetValue((3538946 + index).ToString(), state.GammaRegistry[index], RegistryValueKind.DWord);
                    key.SetValue("NvCplGammaSet", state.GammaRegistry[9], RegistryValueKind.DWord);
                }
            }
        }

        // Capture never calls Apply, any display setter, or Control Panel UI.
        public static NvidiaTuneResult Capture(string backupRoot)
        {
            InitializeNvApi();
            NvidiaTuneResult result = new NvidiaTuneResult();
            result.DryRun = true;
            List<DisplayContext> displays = EnumerateNvidiaDisplays(result);
            if (displays.Count == 0) throw new InvalidOperationException("No NVIDIA monitor state could be captured.");
            Dictionary<uint, int> scaling = new Dictionary<uint, int>();
            CaptureScaling(scaling);
            foreach (DisplayContext display in displays)
            {
                if (!display.HasColorBefore || !display.HasDvcBefore || !display.HasHueBefore || !scaling.ContainsKey(display.Result.DisplayId))
                    result.Warnings.Add(display.Result.DeviceName + ": at least one NVIDIA display setting is unavailable.");
                if (display.GammaRegistryBefore == null || display.GammaRegistryBefore.Length != 10 || Array.Exists(display.GammaRegistryBefore, value => value < 0))
                    result.Warnings.Add(display.Result.DeviceName + ": saved desktop gamma settings are unavailable.");
            }
            List<NvidiaScalingOverrideRecord> overrides = NvidiaControlPanelUserSettings.GetScalingOverrideRecords(result.Warnings);
            result.BackupPath = WriteBackup(backupRoot, displays, scaling, ReadPhysxAuto(), overrides);
            result.ScalingOverrides.AddRange(overrides);
            return result;
        }

        // Windows exposes one source name for a clone group. NVIDIA exposes
        // separate targets, each with its own output-color policy.
        public static uint[] GetRelatedDisplayTargets(uint[] sourceIds, uint[] pathIds)
        {
            bool related = false;
            foreach (uint id in pathIds) if (Array.IndexOf(sourceIds, id) >= 0) related = true;
            if (!related) return new uint[0];
            HashSet<uint> unique = new HashSet<uint>();
            foreach (uint id in pathIds) if (id != 0) unique.Add(id);
            uint[] result = new uint[unique.Count];
            unique.CopyTo(result);
            return result;
        }

        private static void TryExpandClonedDisplayTargets(List<DisplayContext> displays, NvidiaTuneResult result)
        {
            try { ExpandClonedDisplayTargets(displays, result); }
            catch (Exception exception)
            {
                result.Warnings.Add("Additional NVIDIA display targets could not be checked. Settings will still be applied to the mapped outputs; not every connected output can be verified. " + exception.Message);
            }
        }

        private static void ExpandClonedDisplayTargets(List<DisplayContext> displays, NvidiaTuneResult result)
        {
            Dictionary<uint, DisplayContext> known = new Dictionary<uint, DisplayContext>();
            foreach (DisplayContext display in displays) known[display.Result.DisplayId] = display;
            using (DisplayConfigBuffer buffer = GetDisplayConfig()) {
                if (buffer == null) throw new InvalidOperationException("NVIDIA target mapping is unavailable.");
                for (int i = 0; i < buffer.Count; i++) {
                    PathInfoV2 path = (PathInfoV2)Marshal.PtrToStructure(Add(buffer.Paths, i * 48), typeof(PathInfoV2));
                    uint[] ids = new uint[path.TargetInfoCount];
                    DisplayContext source = null;
                    for (int j = 0; j < ids.Length; j++) {
                        PathTargetInfoV2 target = (PathTargetInfoV2)Marshal.PtrToStructure(Add(path.TargetInfo, j * 24), typeof(PathTargetInfoV2));
                        ids[j] = target.DisplayId;
                        DisplayContext candidate;
                        if (known.TryGetValue(ids[j], out candidate)) source = candidate;
                    }
                    if (source == null) continue;
                    foreach (uint id in GetRelatedDisplayTargets(new uint[] { source.Result.DisplayId }, ids)) {
                        if (known.ContainsKey(id)) continue;
                        NvidiaDisplayResult item = new NvidiaDisplayResult();
                        item.DeviceName = source.Result.DeviceName;
                        item.DisplayId = id;
                        item.Width = source.Result.Width; item.Height = source.Result.Height;
                        item.RefreshBefore = source.Result.RefreshBefore;
                        item.RefreshTarget = source.Result.RefreshTarget;
                        item.RefreshAfter = source.Result.RefreshAfter;
                        item.ScalingBefore = -1; item.ScalingAfter = -1;
                        item.DigitalVibranceBefore = -1; item.DigitalVibranceAfter = -1;
                        item.HueBefore = -1; item.HueAfter = -1;
                        DisplayContext clone = new DisplayContext();
                        clone.Result = item; clone.CurrentMode = source.CurrentMode; clone.TargetMode = source.TargetMode;
                        if (_getDisplayHandle != null) _getDisplayHandle(id, out clone.DisplayHandle);
                        try { CaptureColorState(clone); }
                        catch (Exception exception) { item.Warnings.Add("Reading existing display color: " + exception.Message); }
                        known.Add(id, clone); displays.Add(clone); result.Displays.Add(item);
                    }
                }
            }
        }

        public static bool IsRequestedOutputColor(int status, int format, int range, int policy, int bits, int expectedBits)
        {
            return status == 0 && format == 0 && range == 0 && policy == 0 && bits == expectedBits;
        }
