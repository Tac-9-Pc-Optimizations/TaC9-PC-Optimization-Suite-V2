using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Text;
using System.Web.Script.Serialization;

namespace TaC9.CodConfigInstaller
{
    internal static class PremiumCommand
    {
        private static readonly JavaScriptSerializer Json = new JavaScriptSerializer();

        public static bool TryRun(string[] args, out int exitCode)
        {
            return TryRun(args, ProductInfo.GetPlayerRoot, OpenFolderInExplorer, out exitCode);
        }

        internal static bool TryRun(string[] args, Func<GameProfile, string> playerRootResolver, Action<string> folderOpener, out int exitCode)
        {
            return TryRun(args, playerRootResolver, folderOpener, BuildRequest, out exitCode);
        }

        internal static bool TryRun(string[] args, Func<GameProfile, string> playerRootResolver, Action<string> folderOpener,
            Func<IDictionary<string, object>, bool, OperationRequest> requestBuilder, out int exitCode)
        {
            exitCode = 0;
            string action = Argument(args, "premium-action");
            if (string.IsNullOrWhiteSpace(action)) return false;

            string requestFile = Argument(args, "premium-request-file");
            string resultFile = Argument(args, "premium-result-file");
            string progressFile = Argument(args, "progress-file");
            try
            {
                action = action.Trim().ToLowerInvariant();
                IDictionary<string, object> values = ReadRequest(requestFile);
                if (action == "open-folder")
                {
                    Dictionary<string, object> folderData = OpenConfigFolder(values, playerRootResolver, folderOpener);
                    WriteResult(resultFile, true, "Opened the " + folderData["profileName"] + " config folder.", folderData, 0);
                    return true;
                }
                OperationRequest request = requestBuilder(values, action != "query");

                if (action == "query")
                {
                    WriteProgress(progressFile, 25, "Detecting Call of Duty", ProductInfo.SupportsShaderCleanup(request.Profile)
                        ? "Reading the selected player configuration and shader-cache locations."
                        : "Reading the MW4 player configuration and this PC's hardware settings.");
                    LiveStatus status = ConfigEngine.ReadStatus(request);
                    Dictionary<string, object> data = StatusData(request, status);
                    WriteResult(resultFile, true, "COD configuration state loaded.", data, 0);
                    WriteProgress(progressFile, 100, "COD state ready", "The premium page received the live configuration state.");
                    return true;
                }

                if (action == "apply")
                {
                    WriteProgress(progressFile, 10, "Validating COD configuration", "Reading the CPU core layout and checking the selected profile, platform, paths, and supplied config files.");
                    int payloadCount = ConfigEngine.PrepareInstall(request).Count;
                    SaveSelectedShaderPath(request);
                    WriteProgress(progressFile, 32, "Creating rollback backup", "Preserving the first-seen files and timestamping the current configuration.");
                    WriteProgress(progressFile, 55, "Installing configuration", string.Format(CultureInfo.InvariantCulture,
                        request.Profile == GameProfile.Mw4Retail
                            ? "Writing {0} configuration file{1} atomically, preserving this PC's display and hardware settings, and clearing the verified shader cache when present."
                            : "Writing {0} configuration file{1} atomically and clearing only the recognized shader cache.",
                        payloadCount, payloadCount == 1 ? string.Empty : "s"));
                    OperationResult applied = ConfigEngine.Apply(request);
                    LiveStatus appliedStatus = ConfigEngine.ReadStatus(request);
                    Dictionary<string, object> appliedData = StatusData(request, appliedStatus);
                    appliedData["historyBackupPath"] = applied.HistoryBackupPath;
                    appliedData["clearedShaderFiles"] = applied.ClearedShaderFiles;
                    appliedData["clearedShaderBytes"] = applied.ClearedShaderBytes;
                    appliedData["shaderCacheRemoved"] = applied.ShaderCacheRemoved;
                    WriteResult(resultFile, applied.Success, applied.Message, appliedData, applied.Success ? 0 : 13);
                    WriteProgress(progressFile, 100, "Configuration verified", applied.Message);
                    exitCode = applied.Success ? 0 : 13;
                    return true;
                }

                if (action == "restore")
                {
                    WriteProgress(progressFile, 12, "Validating COD restore", "Checking the selected profile and first-seen backup manifest.");
                    WriteProgress(progressFile, 42, "Protecting current files", "Creating a timestamped pre-restore snapshot before replacing anything.");
                    OperationResult restored = ConfigEngine.RestoreOriginal(request);
                    LiveStatus restoredStatus = ConfigEngine.ReadStatus(request);
                    Dictionary<string, object> restoredData = StatusData(request, restoredStatus);
                    restoredData["historyBackupPath"] = restored.HistoryBackupPath;
                    WriteResult(resultFile, restored.Success, restored.Message, restoredData, restored.Success ? 0 : 13);
                    WriteProgress(progressFile, 100, "Original configuration restored", restored.Message);
                    exitCode = restored.Success ? 0 : 13;
                    return true;
                }

                throw new InvalidOperationException("Unknown COD premium action: " + action);
            }
            catch (Exception exception)
            {
                exitCode = 12;
                if (action != "open-folder") WriteProgress(progressFile, 100, "COD operation stopped safely", exception.Message);
                WriteResult(resultFile, false, exception.Message, null, exitCode);
                return true;
            }
        }

        private static OperationRequest BuildRequest(IDictionary<string, object> values, bool rejectInvalidShaderPath)
        {
            GameProfile profile;
            StoreMode store;
            ReadSelection(values, false, out profile, out store);

            string shaderPath = Value(values, "shaderCachePath", string.Empty);
            if (!string.IsNullOrWhiteSpace(shaderPath))
            {
                string normalized = PathDiscovery.NormalizeSelectedFolder(profile, store, shaderPath);
                if (string.IsNullOrWhiteSpace(normalized) && PathSafety.IsSafeShaderCachePath(shaderPath, profile, store))
                {
                    normalized = PathSafety.Normalize(shaderPath);
                }
                if (string.IsNullOrWhiteSpace(normalized))
                {
                    if (rejectInvalidShaderPath || profile == GameProfile.Mw4Retail) throw new InvalidOperationException("The selected Call of Duty folder is not valid for this profile and platform.");
                    shaderPath = LoadSelectedShaderPath(profile, store);
                }
                else
                {
                    shaderPath = normalized;
                }
            }
            else
            {
                shaderPath = LoadSelectedShaderPath(profile, store);
            }

            OperationRequest request = new OperationRequest();
            request.Profile = profile;
            request.Store = store;
            request.PlayerRoot = ProductInfo.GetPlayerRoot(profile);
            request.BackupRoot = ProductInfo.GetBackupRoot(profile, store);
            request.ShaderCachePath = shaderPath ?? string.Empty;
            request.SkipGameProcessCheck = false;
            return request;
        }

        private static void ReadSelection(IDictionary<string, object> values, bool rejectUnknownProfile, out GameProfile profile, out StoreMode store)
        {
            string profileValue = Value(values, "profile", "mw4").ToLowerInvariant();
            string storeValue = Value(values, "store", "battlenet").ToLowerInvariant();
            if (profileValue != "bops7" && profileValue != "cod25" && profileValue != "mw4" && profileValue != "mw4-retail")
                throw new InvalidOperationException("Unknown COD game profile.");
            profile = profileValue == "mw4-retail" ? GameProfile.Mw4Retail :
                profileValue == "bops7" || profileValue == "cod25" ? GameProfile.Cod25 : GameProfile.Mw4;
            if (storeValue != "steam" && storeValue != "xbox" && storeValue != "xboxapp" && storeValue != "battlenet")
                throw new InvalidOperationException("Unknown COD platform.");
            store = storeValue == "steam" ? StoreMode.Steam : storeValue == "xbox" || storeValue == "xboxapp" ? StoreMode.Xbox : StoreMode.BattleNet;
            if (!ProductInfo.SupportsStore(profile, store)) throw new InvalidOperationException("Steam is not supported for the MW4 Beta profile.");
        }

        private static Dictionary<string, object> OpenConfigFolder(IDictionary<string, object> values, Func<GameProfile, string> playerRootResolver, Action<string> folderOpener)
        {
            GameProfile profile;
            StoreMode store;
            ReadSelection(values, true, out profile, out store);
            string playerRoot = playerRootResolver(profile);
            if (!PathSafety.IsSafePlayerRoot(playerRoot, profile))
                throw new InvalidOperationException("The COD config folder could not be resolved for this Windows user.");
            playerRoot = PathSafety.Normalize(playerRoot);
            string profileName = ProductInfo.GetProfileName(profile);
            if (!Directory.Exists(playerRoot))
                throw new DirectoryNotFoundException("The " + profileName + " config folder does not exist yet. Launch " + profileName + " once, then try Open Config Folder again.");

            folderOpener(playerRoot);
            return new Dictionary<string, object>
            {
                { "profile", profile == GameProfile.Cod25 ? "bops7" : ProductInfo.GetProfileSlug(profile) },
                { "profileName", profileName },
                { "store", ProductInfo.GetStoreSlug(store) },
                { "storeName", ProductInfo.GetStoreName(store) },
                { "playerRoot", playerRoot },
                { "playerRootExists", true },
                { "opened", true }
            };
        }

        private static void OpenFolderInExplorer(string path)
        {
            ProcessStartInfo start = new ProcessStartInfo();
            start.FileName = path;
            start.Verb = "open";
            start.UseShellExecute = true;
            using (Process process = Process.Start(start)) { }
        }

        private static Dictionary<string, object> StatusData(OperationRequest request, LiveStatus status)
        {
            Dictionary<string, object> data = new Dictionary<string, object>();
            data["profile"] = request.Profile == GameProfile.Cod25 ? "bops7" : ProductInfo.GetProfileSlug(request.Profile);
            data["profileName"] = ProductInfo.GetProfileName(request.Profile);
            data["store"] = ProductInfo.GetStoreSlug(request.Store);
            data["storeName"] = ProductInfo.GetStoreName(request.Store);
            data["playerRoot"] = request.PlayerRoot;
            data["shaderCachePath"] = request.ShaderCachePath;
            bool configOnly = !ProductInfo.SupportsShaderCleanup(request.Profile);
            bool targetConfigExists = File.Exists(Path.Combine(request.PlayerRoot, ProductInfo.GetConfigFileZero(request.Profile)));
            data["configOnly"] = configOnly;
            data["shaderCleanupSupported"] = !configOnly;
            data["shaderCleanupOptional"] = request.Profile == GameProfile.Mw4Retail;
            data["targetConfigExists"] = targetConfigExists;
            bool gameDetected = !string.IsNullOrWhiteSpace(request.ShaderCachePath) && Directory.Exists(Path.GetDirectoryName(request.ShaderCachePath));
            data["gameDetected"] = gameDetected;
            data["shaderCleanupAvailable"] = !configOnly && gameDetected;
            data["shaderCleanupSkipReason"] = ConfigEngine.GetShaderCleanupSkipReason(request);
            data["playerRootExists"] = status.PlayerRootExists;
            data["configZero"] = status.ConfigZero.ToString();
            data["configOne"] = status.ConfigOne.ToString();
            List<Dictionary<string, object>> configFiles = new List<Dictionary<string, object>>();
            int installedConfigFiles = 0;
            foreach (ConfigFileStatus file in status.ConfigFiles)
            {
                Dictionary<string, object> configFile = new Dictionary<string, object>();
                configFile["name"] = file.Name;
                configFile["state"] = file.State.ToString();
                configFiles.Add(configFile);
                if (file.State == InstalledState.Installed) installedConfigFiles++;
            }
            data["configFiles"] = configFiles;
            data["configFileCount"] = configFiles.Count;
            data["installedConfigFileCount"] = installedConfigFiles;
            data["installed"] = status.AllConfigsInstalled;
            data["shaderCacheExists"] = status.ShaderCacheExists;
            data["shaderFileCount"] = status.ShaderFileCount;
            data["shaderBytes"] = status.ShaderBytes;
            data["backupAvailable"] = status.OriginalBackupExists;
            data["workerCount"] = status.WorkerSelection == null ? (object)null : status.WorkerSelection.WorkerCount;
            data["cpuSummary"] = status.WorkerSelection == null ? string.Empty : status.WorkerSelection.Summary;
            data["cpuDetectionError"] = status.CpuDetectionError ?? string.Empty;
            if (status.WorkerSelection != null)
            {
                CpuTopology cpu = status.WorkerSelection.Topology;
                data["cpuName"] = cpu.Name;
                data["physicalCores"] = cpu.PhysicalCores;
                data["performanceCores"] = cpu.PerformanceCores;
                data["performanceSmtCores"] = cpu.PerformanceSmtCores;
                data["efficiencyCores"] = cpu.EfficiencyCores;
                data["workerRule"] = status.WorkerSelection.Rule;
            }
            return data;
        }

        private static IDictionary<string, object> ReadRequest(string path)
        {
            if (string.IsNullOrWhiteSpace(path) || !File.Exists(path)) return new Dictionary<string, object>();
            string text = File.ReadAllText(path, Encoding.UTF8);
            if (string.IsNullOrWhiteSpace(text)) return new Dictionary<string, object>();
            Dictionary<string, object> result = Json.DeserializeObject(text) as Dictionary<string, object>;
            return result ?? new Dictionary<string, object>();
        }

        private static string LoadSelectedShaderPath(GameProfile profile, StoreMode store)
        {
            string path = SettingsPath(profile, store);
            try
            {
                if (File.Exists(path))
                {
                    string saved = File.ReadAllText(path).Trim();
                    string resolved = PathDiscovery.ResolveSelectedShaderCache(profile, store, saved);
                    if (resolved != null) return resolved;
                }
            }
            catch { }
            return PathDiscovery.GetDefaultShaderCache(profile, store);
        }

        private static void SaveSelectedShaderPath(OperationRequest request)
        {
            if (!PathSafety.IsSafeShaderCachePath(request.ShaderCachePath, request.Profile, request.Store)) return;
            Directory.CreateDirectory(ProductInfo.DataRoot);
            File.WriteAllText(SettingsPath(request.Profile, request.Store), request.ShaderCachePath, new UTF8Encoding(false));
        }

        private static string SettingsPath(GameProfile profile, StoreMode store)
        {
            return Path.Combine(ProductInfo.DataRoot, "selected-" + ProductInfo.GetProfileSlug(profile) + "-" + ProductInfo.GetStoreSlug(store) + "-path.txt");
        }

        private static string Argument(string[] args, string name)
        {
            if (args == null) return string.Empty;
            for (int index = 0; index < args.Length - 1; index++)
            {
                if (string.Equals((args[index] ?? string.Empty).TrimStart('-'), name.TrimStart('-'), StringComparison.OrdinalIgnoreCase)) return args[index + 1] ?? string.Empty;
            }
            return string.Empty;
        }

        private static string Value(IDictionary<string, object> values, string name, string fallback)
        {
            object value;
            if (values != null && values.TryGetValue(name, out value) && value != null)
            {
                string converted = Convert.ToString(value, CultureInfo.InvariantCulture);
                if (!string.IsNullOrWhiteSpace(converted)) return converted.Trim();
            }
            return fallback;
        }

        private static void WriteProgress(string path, int percent, string stage, string detail)
        {
            if (string.IsNullOrWhiteSpace(path)) return;
            try
            {
                string value = string.Format(CultureInfo.InvariantCulture, "{0}|{1}|{2}", Math.Max(0, Math.Min(100, percent)), Clean(stage), Clean(detail));
                File.WriteAllText(path, value, new UTF8Encoding(false));
            }
            catch { }
        }

        private static void WriteResult(string path, bool success, string message, object data, int resultExitCode)
        {
            if (string.IsNullOrWhiteSpace(path)) return;
            try
            {
                Dictionary<string, object> result = new Dictionary<string, object>();
                result["success"] = success;
                result["message"] = message ?? string.Empty;
                result["exitCode"] = resultExitCode;
                result["data"] = data;
                result["completedUtc"] = DateTime.UtcNow.ToString("o", CultureInfo.InvariantCulture);
                File.WriteAllText(path, Json.Serialize(result), new UTF8Encoding(false));
            }
            catch { }
        }

        private static string Clean(string value)
        {
            return (value ?? string.Empty).Replace('|', ' ').Replace('\r', ' ').Replace('\n', ' ').Trim();
        }
    }
}
