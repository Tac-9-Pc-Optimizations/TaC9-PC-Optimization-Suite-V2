    public static class NvidiaControlPanelUserSettings
    {
        private static readonly UIntPtr HkeyLocalMachine = new UIntPtr(0x80000002u);

        private const int ErrorSuccess = 0;
        private const int ErrorNotAllAssigned = 1300;
        private const int TokenAdjustPrivileges = 0x0020;
        private const int TokenQuery = 0x0008;
        private const int SePrivilegeEnabled = 0x00000002;
        private const int RegOptionBackupRestore = 0x00000004;
        private const int KeyQueryValue = 0x0001;
        private const int KeySetValue = 0x0002;
        private const int RegBinary = 3;
        private const uint ScalingOverrideFlag = 0x00000020;
        private const string ScalingDatabasePath = @"SYSTEM\CurrentControlSet\Services\nvlddmkm\State\DisplayDatabase";
        private sealed class ScalingTarget
        {
            public string DeviceName;
            public string RegistryKey;
            public string MonitorPrefix;
            public string MonitorSuffix;
            public bool OverrideEnabled;
        }
        private static List<ScalingTarget> _scalingTargets = new List<ScalingTarget>();
        private static List<string> _scalingTargetWarnings = new List<string>();
        private static HashSet<string> _unresolvedScalingSources = new HashSet<string>(StringComparer.OrdinalIgnoreCase);

        public static void SetScalingOverrideTargets(string[] sources, string[] monitorPaths, string[] edidHex, string[] customSources)
        {
            SetScalingOverrideTargets(sources, monitorPaths, edidHex, customSources, new string[0]);
        }

        public static void SetScalingOverrideTargets(string[] sources, string[] monitorPaths, string[] edidHex, string[] customSources, string[] protectedSources)
        {
            _scalingTargets = new List<ScalingTarget>();
            _scalingTargetWarnings = new List<string>();
            _unresolvedScalingSources = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            if (sources == null || monitorPaths == null || edidHex == null || sources.Length != monitorPaths.Length || sources.Length != edidHex.Length)
            {
                _scalingTargetWarnings.Add("Current monitor identities were unavailable; scaling override was preserved.");
                return;
            }
            HashSet<string> custom = new HashSet<string>(customSources ?? new string[0], StringComparer.OrdinalIgnoreCase);
            HashSet<string> protect = new HashSet<string>(protectedSources ?? new string[0], StringComparer.OrdinalIgnoreCase);
            if (custom.Contains("*") || protect.Contains("*"))
            {
                _scalingTargetWarnings.Add("Custom display detection was incomplete; scaling override was preserved on every monitor.");
                return;
            }
            Dictionary<string, ScalingTarget> identities = new Dictionary<string, ScalingTarget>(StringComparer.OrdinalIgnoreCase);
            HashSet<string> ambiguous = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            for (int i = 0; i < sources.Length; i++)
            {
                if (!string.IsNullOrWhiteSpace(sources[i]) && protect.Contains(sources[i]) && !custom.Contains(sources[i]))
                {
                    _unresolvedScalingSources.Add(sources[i]);
                    _scalingTargetWarnings.Add(sources[i] + ": custom display detection was incomplete; scaling override was preserved.");
                    continue;
                }
                string key, prefix, suffix;
                if (string.IsNullOrWhiteSpace(sources[i]) || !TryScalingDatabaseIdentity(monitorPaths[i], edidHex[i], out prefix, out suffix))
                {
                    _scalingTargetWarnings.Add((sources[i] ?? "Display") + ": monitor identity could not be matched safely; scaling override was preserved.");
                    if (!string.IsNullOrWhiteSpace(sources[i])) _unresolvedScalingSources.Add(sources[i]);
                    continue;
                }
                // A text serial descriptor is optional in EDID. Match the
                // driver's existing record below rather than inventing one.
                TryScalingDatabaseKey(monitorPaths[i], edidHex[i], out key);
                string identity = key ?? (prefix + "|" + suffix);
                bool enable = !custom.Contains(sources[i]) && !custom.Contains("*");
                ScalingTarget existing;
                if (identities.TryGetValue(identity, out existing))
                {
                    ambiguous.Add(identity);
                    _unresolvedScalingSources.Add(sources[i]);
                    _unresolvedScalingSources.Add(existing.DeviceName);
                    _scalingTargetWarnings.Add(sources[i] + ": more than one active monitor shares a scaling database identity; scaling override was preserved.");
                    continue;
                }
                identities.Add(identity, new ScalingTarget { DeviceName = sources[i], RegistryKey = key, MonitorPrefix = prefix, MonitorSuffix = suffix, OverrideEnabled = enable });
            }
            foreach (KeyValuePair<string, ScalingTarget> item in identities)
                if (!ambiguous.Contains(item.Key)) _scalingTargets.Add(item.Value);
        }

        public static bool TryScalingDatabaseKey(string monitorPath, string edidHex, out string key)
        {
            key = null;
            if (string.IsNullOrWhiteSpace(monitorPath) || string.IsNullOrWhiteSpace(edidHex) || edidHex.Length < 256 || edidHex.Length % 2 != 0) return false;
            byte[] edid = new byte[128];
            for (int i = 0; i < edid.Length; i++)
                if (!byte.TryParse(edidHex.Substring(i * 2, 2), System.Globalization.NumberStyles.AllowHexSpecifier, System.Globalization.CultureInfo.InvariantCulture, out edid[i])) return false;
            byte[] header = new byte[] { 0, 255, 255, 255, 255, 255, 255, 0 };
            int sum = 0;
            for (int i = 0; i < 128; i++) sum += edid[i];
            for (int i = 0; i < header.Length; i++) if (edid[i] != header[i]) return false;
            if ((sum & 255) != 0 || edid[18] != 1) return false;
            int manufacturer = edid[8] << 8 | edid[9];
            int a = (manufacturer >> 10) & 31, b = (manufacturer >> 5) & 31, c = manufacturer & 31;
            if (a < 1 || a > 26 || b < 1 || b > 26 || c < 1 || c > 26) return false;
            string pnp = new string(new char[] { (char)(64 + a), (char)(64 + b), (char)(64 + c) }) + (edid[10] | edid[11] << 8).ToString("X4");
            if (monitorPath.Replace('\\', '#').IndexOf("#" + pnp + "#", StringComparison.OrdinalIgnoreCase) < 0) return false;
            string serial = null;
            for (int offset = 54; offset <= 108; offset += 18)
            {
                if (edid[offset] != 0 || edid[offset + 1] != 0 || edid[offset + 2] != 0 || edid[offset + 3] != 255 || edid[offset + 4] != 0) continue;
                string candidate = Encoding.ASCII.GetString(edid, offset + 5, 13).Trim(' ', '\r', '\n', '\0');
                if (candidate.Length == 0 || serial != null) return false;
                for (int j = 0; j < candidate.Length; j++)
                    if (candidate[j] < 32 || candidate[j] > 126 || candidate[j] == '\\' || candidate[j] == '/' || candidate[j] == '?') return false;
                serial = candidate;
            }
            if (string.IsNullOrEmpty(serial)) return false;
            key = pnp + serial + "_" + edid[16].ToString("X2") + "_" + (1990 + edid[17]).ToString("X4") + "_" + edid[127].ToString("X2");
            return true;
        }

        public static bool TryScalingDatabaseIdentity(string monitorPath, string edidHex, out string prefix, out string suffix)
        {
            prefix = suffix = null;
            if (String.IsNullOrWhiteSpace(monitorPath) || String.IsNullOrWhiteSpace(edidHex) || edidHex.Length < 256 || edidHex.Length % 2 != 0) return false;
            byte[] edid = new byte[128];
            for (int i=0;i<128;i++)
                if (!Byte.TryParse(edidHex.Substring(i*2,2), System.Globalization.NumberStyles.AllowHexSpecifier, System.Globalization.CultureInfo.InvariantCulture, out edid[i])) return false;
            byte[] header = new byte[] {0,255,255,255,255,255,255,0};
            int sum=0;
            for (int i=0;i<128;i++) sum+=edid[i];
            for (int i=0;i<header.Length;i++) if(edid[i]!=header[i]) return false;
            if ((sum&255)!=0 || edid[18]!=1) return false;
            int serialDescriptors=0;
            for(int offset=54;offset<=108;offset+=18)
            {
                if(edid[offset]!=0||edid[offset+1]!=0||edid[offset+2]!=0||edid[offset+3]!=255||edid[offset+4]!=0) continue;
                if(++serialDescriptors>1) return false;
                string serial=Encoding.ASCII.GetString(edid,offset+5,13).Trim(' ','\r','\n','\0');
                foreach(char value in serial) if(value<32||value>126||value=='\\'||value=='/'||value=='?') return false;
            }
            int manufacturer=edid[8]<<8|edid[9];
            int a=(manufacturer>>10)&31,b=(manufacturer>>5)&31,c=manufacturer&31;
            if(a<1||a>26||b<1||b>26||c<1||c>26) return false;
            string pnp=new string(new char[]{(char)(64+a),(char)(64+b),(char)(64+c)})+(edid[10]|edid[11]<<8).ToString("X4");
            if(monitorPath.Replace('\\','#').IndexOf("#"+pnp+"#",StringComparison.OrdinalIgnoreCase)<0) return false;
            prefix=pnp;
            suffix="_"+edid[16].ToString("X2")+"_"+(1990+edid[17]).ToString("X4")+"_"+edid[127].ToString("X2");
            return true;
        }

        private static string FindExistingScalingKey(ScalingTarget target, IDictionary<string,byte[]> values)
        {
            if(values==null) return null;
            if(target.RegistryKey!=null) return values.ContainsKey(target.RegistryKey) ? target.RegistryKey : null;
            // An alternative serial representation must still match the monitor
            // model, manufacture date and EDID checksum, and be unambiguous.
            string match=null;
            foreach(string name in values.Keys)
            {
                if(name==null || name.IndexOfAny(new char[]{'\\','/'})>=0 || !name.StartsWith(target.MonitorPrefix,StringComparison.OrdinalIgnoreCase) || !name.EndsWith(target.MonitorSuffix,StringComparison.OrdinalIgnoreCase)) continue;
                if(match!=null) return null;
                match=name;
            }
            return match;
        }

        public static bool TryBuildScalingOverride(byte[] before, bool enable, out byte[] target)
        {
            target = null;
            // Observed NVIDIA 0x2DB records contain a 16-byte payload and a byte-sum checksum.
            // Accept only this verified format; preserve every other version unchanged.
            if (before == null || before.Length != 16 || BitConverter.ToUInt32(before, 0) != 0x2DB || BitConverter.ToUInt32(before, 4) != 16) return false;
            uint checksum = 0;
            for (int i = 0; i < 12; i++) checksum += before[i];
            if (BitConverter.ToUInt32(before, 12) != checksum) return false;
            target = (byte[])before.Clone();
            uint mode = BitConverter.ToUInt32(before, 8);
            uint selected = enable ? mode | ScalingOverrideFlag : mode & ~ScalingOverrideFlag;
            Array.Copy(BitConverter.GetBytes(selected), 0, target, 8, sizeof(uint));
            checksum = 0;
            for (int i = 0; i < 12; i++) checksum += target[i];
            Array.Copy(BitConverter.GetBytes(checksum), 0, target, 12, sizeof(uint));
            return true;
        }

        [StructLayout(LayoutKind.Sequential)]
        private struct Luid
        {
            public uint LowPart;
            public int HighPart;
        }

        [StructLayout(LayoutKind.Sequential)]
        private struct TokenPrivileges
        {
            public uint PrivilegeCount;
            public Luid Luid;
            public uint Attributes;
        }

        [DllImport("advapi32.dll", SetLastError = true)]
        private static extern bool OpenProcessToken(IntPtr processHandle, int desiredAccess, out IntPtr tokenHandle);

        [DllImport("advapi32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
        private static extern bool LookupPrivilegeValue(string systemName, string name, out Luid luid);

        [DllImport("advapi32.dll", SetLastError = true)]
        private static extern bool AdjustTokenPrivileges(
            IntPtr tokenHandle,
            bool disableAllPrivileges,
            ref TokenPrivileges newState,
            int bufferLength,
            IntPtr previousState,
            IntPtr returnLength);

        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern bool CloseHandle(IntPtr handle);

        [DllImport("kernel32.dll")]
        private static extern void SetLastError(uint errorCode);



        [DllImport("advapi32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
        private static extern int RegCreateKeyEx(
            UIntPtr key,
            string subKey,
            int reserved,
            string keyClass,
            int options,
            int desiredAccess,
            IntPtr securityAttributes,
            out SafeRegistryHandle result,
            out int disposition);

        [DllImport("advapi32.dll", EntryPoint = "RegSetValueExW", CharSet = CharSet.Unicode, SetLastError = true)]
        private static extern int RegSetValueExBinary(
            SafeRegistryHandle key,
            string valueName,
            int reserved,
            int type,
            byte[] data,
            int dataSize);

        [DllImport("advapi32.dll", SetLastError = true)]
        private static extern int RegFlushKey(SafeRegistryHandle key);

        private static void EnablePrivilege(string name)
        {
            IntPtr token;
            if (!OpenProcessToken(Process.GetCurrentProcess().Handle, TokenAdjustPrivileges | TokenQuery, out token))
            {
                throw new Win32Exception(Marshal.GetLastWin32Error(), "OpenProcessToken failed");
            }

            try
            {
                Luid luid;
                if (!LookupPrivilegeValue(null, name, out luid))
                {
                    throw new Win32Exception(Marshal.GetLastWin32Error(), "LookupPrivilegeValue failed");
                }

                TokenPrivileges privileges = new TokenPrivileges
                {
                    PrivilegeCount = 1,
                    Luid = luid,
                    Attributes = SePrivilegeEnabled
                };

                SetLastError(0);
                if (!AdjustTokenPrivileges(token, false, ref privileges, 0, IntPtr.Zero, IntPtr.Zero))
                {
                    throw new Win32Exception(Marshal.GetLastWin32Error(), "AdjustTokenPrivileges failed");
                }

                int status = Marshal.GetLastWin32Error();
                if (status == ErrorNotAllAssigned)
                {
                    throw new Win32Exception(status, "The process does not hold " + name);
                }
            }
            finally
            {
                CloseHandle(token);
            }
        }

        private static bool BytesEqual(byte[] left, byte[] right)
        {
            if (left == null || right == null || left.Length != right.Length) return false;
            for (int i = 0; i < left.Length; i++) if (left[i] != right[i]) return false;
            return true;
        }

        private static List<NvidiaScalingOverrideRecord> ReadScalingOverrideRecords(List<string> warnings)
        {
            Dictionary<string, byte[]> values = new Dictionary<string, byte[]>(StringComparer.OrdinalIgnoreCase);
            using (RegistryKey root = Registry.LocalMachine.OpenSubKey(ScalingDatabasePath, false))
            {
                if (root == null)
                {
                    warnings.Add("NVIDIA display database is unavailable; scaling override was not changed.");
                    return new List<NvidiaScalingOverrideRecord>();
                }
                foreach (string name in root.GetSubKeyNames())
                {
                    using (RegistryKey display = root.OpenSubKey(name, false))
                    {
                        if (display != null) values[name] = display.GetValue("ScalingConfig", null) as byte[];
                    }
                }
            }
            return PlanScalingOverrides(values, warnings);
        }

        public static List<NvidiaScalingOverrideRecord> PlanScalingOverrides(IDictionary<string, byte[]> values, List<string> warnings)
        {
            List<NvidiaScalingOverrideRecord> records = new List<NvidiaScalingOverrideRecord>();
            warnings.AddRange(_scalingTargetWarnings);
            if (_scalingTargets.Count == 0 && _scalingTargetWarnings.Count == 0)
                warnings.Add("Current monitor identities were unavailable; scaling override was preserved.");
            Dictionary<string,int> matchedCounts = new Dictionary<string,int>(StringComparer.OrdinalIgnoreCase);
            foreach(ScalingTarget monitor in _scalingTargets)
            {
                string matched=FindExistingScalingKey(monitor,values);
                if(matched!=null) {if(!matchedCounts.ContainsKey(matched))matchedCounts[matched]=0;matchedCounts[matched]++;}
            }
            foreach (ScalingTarget monitor in _scalingTargets)
            {
                byte[] before;
                byte[] target;
                string matched=FindExistingScalingKey(monitor,values);
                if (matched == null || matchedCounts[matched]!=1 || !values.TryGetValue(matched, out before) || before == null)
                {
                    warnings.Add(monitor.DeviceName + ": no unique matching NVIDIA scaling record was found; scaling override was preserved.");
                    continue;
                }
                if (!TryBuildScalingOverride(before, monitor.OverrideEnabled, out target))
                {
                    warnings.Add(monitor.DeviceName + ": unsupported NVIDIA ScalingConfig format or checksum was preserved.");
                    continue;
                }
                records.Add(new NvidiaScalingOverrideRecord
                {
                    RegistryPath = ScalingDatabasePath + "\\" + matched,
                    DeviceName = monitor.DeviceName, OverrideEnabled = monitor.OverrideEnabled,
                    Before = (byte[])before.Clone(), Target = target,
                    Changed = !BytesEqual(before, target), Applied = BytesEqual(before, target)
                });
            }
            return records;
        }

        public static bool ScalingOverrideComplete(string source, IList<NvidiaScalingOverrideRecord> records, bool dryRun)
        {
            if (string.IsNullOrWhiteSpace(source) || _unresolvedScalingSources.Contains(source)) return false;
            int expected = 0, verified = 0;
            foreach (ScalingTarget target in _scalingTargets)
                if (string.Equals(target.DeviceName, source, StringComparison.OrdinalIgnoreCase)) expected++;
            foreach (NvidiaScalingOverrideRecord record in records)
                if (string.Equals(record.DeviceName, source, StringComparison.OrdinalIgnoreCase) && (dryRun || record.Applied)) verified++;
            return expected > 0 && expected == verified;
        }

        private static void WriteProtectedBinary(string subKey, string valueName, byte[] value)
        {
            SafeRegistryHandle key;
            int disposition;
            int createStatus = RegCreateKeyEx(
                HkeyLocalMachine,
                subKey,
                0,
                null,
                RegOptionBackupRestore,
                KeyQueryValue | KeySetValue,
                IntPtr.Zero,
                out key,
                out disposition);
            if (createStatus != ErrorSuccess)
            {
                throw new Win32Exception(createStatus, "RegCreateKeyEx failed for NVIDIA ScalingConfig");
            }

            using (key)
            {
                int setStatus = RegSetValueExBinary(key, valueName, 0, RegBinary, value, value.Length);
                if (setStatus != ErrorSuccess)
                {
                    throw new Win32Exception(setStatus, "RegSetValueEx failed for NVIDIA ScalingConfig");
                }
                int flushStatus = RegFlushKey(key);
                if (flushStatus != ErrorSuccess)
                {
                    throw new Win32Exception(flushStatus, "RegFlushKey failed for NVIDIA ScalingConfig");
                }
            }
        }

        public static List<NvidiaScalingOverrideRecord> GetScalingOverrideRecords(List<string> warnings)
        {
            return ReadScalingOverrideRecords(warnings);
        }

        public static List<NvidiaScalingOverrideRecord> EnableScalingOverride(bool dryRun, List<string> warnings)
        {
            List<NvidiaScalingOverrideRecord> records = ReadScalingOverrideRecords(warnings);
            if (dryRun) return records;

            bool needsWrite = false;
            for (int i = 0; i < records.Count; i++) if (records[i].Changed) needsWrite = true;
            if (needsWrite)
            {
                EnablePrivilege("SeBackupPrivilege");
                EnablePrivilege("SeRestorePrivilege");
            }

            for (int i = 0; i < records.Count; i++)
            {
                NvidiaScalingOverrideRecord record = records[i];
                if (!record.Changed) continue;
                try
                {
                    using (RegistryKey current = Registry.LocalMachine.OpenSubKey(record.RegistryPath, false))
                    {
                        byte[] value = current == null ? null : current.GetValue("ScalingConfig", null) as byte[];
                        if (!BytesEqual(value, record.Before)) throw new InvalidOperationException("The monitor's scaling settings changed during this operation; its current value was preserved.");
                    }
                    WriteProtectedBinary(record.RegistryPath, "ScalingConfig", record.Target);
                    using (RegistryKey verify = Registry.LocalMachine.OpenSubKey(record.RegistryPath, false))
                    {
                        byte[] saved = verify == null ? null : verify.GetValue("ScalingConfig", null) as byte[];
                        if (!BytesEqual(saved, record.Target))
                        {
                            throw new InvalidOperationException("NVIDIA did not retain the scaling override value.");
                        }
                    }
                    record.Applied = true;
                }
                catch (Exception ex)
                {
                    warnings.Add(record.RegistryPath + ": scaling override could not be saved: " + ex.Message);
                }
            }
            return records;
        }

        public static void ApplyFinalScalingOverride(NvidiaTuneResult result, bool dryRun)
        {
            if(result==null) return;
            try
            {
                List<NvidiaScalingOverrideRecord> records=EnableScalingOverride(dryRun,result.Warnings);
                result.ScalingOverrides.Clear();
                result.ScalingOverrides.AddRange(records);
                foreach(NvidiaDisplayResult display in result.Displays)
                {
                    if(!ScalingOverrideComplete(display.DeviceName,records,dryRun))
                    {
                        display.Warnings.Add("Scaling override was not verified for every monitor on this output; unmatched settings were preserved.");
                        continue;
                    }
                    bool custom=NvidiaDisplayTuner.DesiredScalingMode(display.DeviceName)==1;
                    display.Applied.Add(dryRun
                        ? (custom ? "Would leave Override the scaling mode set by games and programs unchecked for the custom resolution." : "Would enable Override the scaling mode set by games and programs.")
                        : (custom ? "Scaling override is off in the NVIDIA display database for the custom resolution. Restart Windows to load the persisted setting." : "Scaling override saved and read back from the NVIDIA display database. Restart Windows to load the persisted setting."));
                }
            }
            catch(Exception ex) {result.Warnings.Add("Scaling override: "+ex.Message);}
        }

    }

