using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Reflection;
using System.Text;
using System.Text.RegularExpressions;
using System.Web.Script.Serialization;

namespace TaC9.CodConfigInstaller
{
    // All writes are restricted to the harness temporary root. The user's source
    // configuration is represented by the verified embedded payload, never opened live.
    internal static class Mw4RetailTests
    {
        private const string FileName = "s.1.0.cod26.txt";
        private const string SuppliedHash = "10240C6C7A6A50E7B305122DF7DB199CD086085ED8655A8104E6A93091D74C8C";
        private static readonly Encoding Utf8 = new UTF8Encoding(false);

        internal static void Run(Action<bool, string> assert, string root)
        {
            VerifyProfileAndSource(assert);
            VerifyPreservation(assert);
            VerifyInstallAndRestore(assert, root);
            VerifyFailureRollback(assert, root);
            VerifyMissingAndUncertainDestination(assert, root);
            VerifyShaderRefusal(assert, root);
            VerifyAllStoreShaderCleanup(assert, root);
            VerifyIntelWorkerRoutes(assert, root);
            VerifySteamDiscovery(assert, root);
            VerifyShaderJunctionRefusal(assert, Path.Combine(root, "mw4-current-linked-ancestor"), true);
            VerifyShaderJunctionRefusal(assert, Path.Combine(root, "mw4-current-linked-child"), false);
            VerifyPremiumRoutes(assert, root);
        }

        private static void VerifyProfileAndSource(Action<bool, string> assert)
        {
            IList<PayloadFile> payloads = PayloadProvider.LoadPayloads(GameProfile.Mw4Retail);
            assert(payloads.Count == 1 && payloads[0].Name == FileName,
                "MW4 current config embeds exactly the supplied s.1.0.cod26.txt file");
            assert(payloads[0].Sha256 == SuppliedHash && payloads[0].Bytes.Length == 18276,
                "MW4 current config retains the supplied source bytes and SHA256");
            string text = Utf8.GetString(payloads[0].Bytes);
            VerifyNovemberProfile(assert, text, "supplied MW4 source");
            assert(Regex.Matches(text, @"(?m)^[A-Za-z][A-Za-z0-9_]*@\d+;\d+;\d+[\t ]*=").Count == 163,
                "MW4 current config contains all 163 supplied setting identities");
            AssertValue(assert, text, "ResolutionMultiplier", "50", "supplied render scale");
            AssertValue(assert, text, "DLSSPerfModeMP", "Maximum Performance", "supplied DLSS mode");
            AssertValue(assert, text, "DofEnable", "Off", "revised depth of field mode");
            AssertValue(assert, text, "DofWorldDisable", "true", "revised world depth of field preference");
            AssertValue(assert, text, "TextureQuality", "1", "supplied texture quality");
            AssertValue(assert, text, "VideoMemoryScaleMP", "0.700000", "supplied VRAM fraction");
            AssertValue(assert, text, "OfflineGameUpdaterUsage", "efficient", "new offline updater setting");
            assert(text.Contains("DLSSModeMP@0;21065;20945 = DLSS") && text.Contains("DLSSModeMP@1;51430;20945 = DLSS"),
                "MW4 current config retains both new DLSS setting identities");
            assert(text.Contains("VolumetricQuality@0;4276;43096 = QUALITY_LOW") &&
                text.Contains("VolumetricQuality@1;4276;58629 = QUALITY_LOW") &&
                text.Contains("IntelXeLL@1;57752;20945 = true") &&
                text.Contains("SustainabilityPauseRendering@1;53673;7764 = 0"),
                "MW4 current config retains the new quality, low-latency and pause identities");
            assert(!text.Contains("DLSSModeMP@0;43179;20945") && !text.Contains("VolumetricQuality@0;25292;43096"),
                "MW4 current config does not reintroduce the replaced beta setting identities");
            string expectedRoot = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
                "Activision", "Call of Duty", "players");
            assert(ProductInfo.GetPlayerRoot(GameProfile.Mw4Retail) == expectedRoot,
                "MW4 current config resolves the actual user's players folder");
            assert(ProductInfo.GetPlayerRoot(GameProfile.Mw4).EndsWith("playersBeta", StringComparison.OrdinalIgnoreCase),
                "MW4 beta retains its separate playersBeta folder");
            assert(ProductInfo.GetProfileSlug(GameProfile.Mw4Retail) == "mw4-retail",
                "MW4 current config has a distinct profile selection identity");
            string currentBackup = ProductInfo.GetBackupRoot(GameProfile.Mw4Retail, StoreMode.BattleNet);
            assert(currentBackup.EndsWith(Path.Combine("COD Config Installer", "MW4-Retail"), StringComparison.OrdinalIgnoreCase) &&
                currentBackup != ProductInfo.GetBackupRoot(GameProfile.Mw4, StoreMode.BattleNet) &&
                currentBackup != ProductInfo.GetBackupRoot(GameProfile.Cod25, StoreMode.BattleNet),
                "MW4 current config backup cannot reuse a beta or BO7 first-seen snapshot");
            assert(ProductInfo.SupportsShaderCleanup(GameProfile.Mw4Retail),
                "MW4 current config supports verified optional shader cleanup");
            foreach (StoreMode store in new[] { StoreMode.BattleNet, StoreMode.Steam, StoreMode.Xbox })
                assert(ProductInfo.SupportsStore(GameProfile.Mw4Retail, store) &&
                    ProductInfo.GetBackupRoot(GameProfile.Mw4Retail, store) == currentBackup,
                    "MW4 " + store + " uses the same config and isolated first-seen backup");
            assert(PayloadProvider.LoadPayloads(GameProfile.Mw4)[0].Sha256 ==
                "3B9893E68E5E479404F898935F76594C7B117DD7C7C786ED924375439513B4CD" &&
                PayloadProvider.LoadPayloads(GameProfile.Cod25)[0].Sha256 ==
                "B9AE9D4327795BFEC13B2EC1771DACE9BC5F6DA49FDCD85AC633E8D8D798FBE2",
                "MW4 addition keeps the approved beta and BO7 source profiles unchanged");
        }

        private static void VerifyPreservation(Action<bool, string> assert)
        {
            PayloadFile source = Source();
            Dictionary<string, string> hardware = HardwareValues();
            byte[] destination = ExistingConfig(source, hardware);
            PayloadFile preserved = PayloadProvider.PreserveMw4RetailHardware(source, destination);
            string actual = Utf8.GetString(preserved.Bytes);
            foreach (KeyValuePair<string, string> item in hardware)
                AssertValue(assert, actual, item.Key, item.Value, "preserves destination " + item.Key);
            AssertValue(assert, actual, "ResolutionMultiplier", "50", "hardware preservation retains supplied render scale");
            AssertValue(assert, actual, "TextureQuality", "1", "hardware preservation retains supplied texture quality");
            assert(!actual.Contains("NVIDIA GeForce RTX 5090") && !actual.Contains("PG27AQWP-W") &&
                !actual.Contains("Auto:540.000"), "MW4 does not transplant the source PC GPU or 540 Hz monitor");

            string missing = RemoveSetting(Utf8.GetString(destination), "Monitor");
            PayloadFile omitted = PayloadProvider.PreserveMw4RetailHardware(source, Utf8.GetBytes(missing));
            assert(!HasSetting(Utf8.GetString(omitted.Bytes), "Monitor"),
                "MW4 missing destination monitor never falls back to the author's monitor");

            string changedIdentity = Regex.Replace(Utf8.GetString(destination),
                @"(?m)^Monitor@\d+;\d+;\d+", "Monitor@9;999;999");
            PayloadFile unmatched = PayloadProvider.PreserveMw4RetailHardware(source, Utf8.GetBytes(changedIdentity));
            assert(!HasSetting(Utf8.GetString(unmatched.Bytes), "Monitor"),
                "MW4 preservation does not conflate incompatible setting identities");

            string duplicate = Utf8.GetString(destination) + "\r\nMonitor@0;2059;35888 = Second monitor\r\n";
            assert(ThrowsInvalidData(delegate { PayloadProvider.PreserveMw4RetailHardware(source, Utf8.GetBytes(duplicate)); }),
                "MW4 duplicate protected setting is rejected instead of selecting an arbitrary monitor");
            string malformed = Regex.Replace(Utf8.GetString(destination),
                @"(?m)^Monitor@[^\r\n]*", "Monitor@0;2059;35888 broken assignment");
            assert(ThrowsInvalidData(delegate { PayloadProvider.PreserveMw4RetailHardware(source, Utf8.GetBytes(malformed)); }),
                "MW4 malformed protected setting is rejected before the destination is replaced");
        }

        private static void VerifyInstallAndRestore(Action<bool, string> assert, string root)
        {
            string scenario = Path.Combine(root, "mw4-current-install");
            OperationRequest request = Request(scenario);
            Directory.CreateDirectory(request.PlayerRoot);
            byte[] original = ExistingConfig(Source(), HardwareValues());
            string target = Path.Combine(request.PlayerRoot, FileName);
            File.WriteAllBytes(target, original);
            string bo7 = Path.Combine(request.PlayerRoot, "s.1.0.cod25.txt0");
            string bo7Second = Path.Combine(request.PlayerRoot, "s.1.0.cod25.txt1");
            string betaRoot = Path.Combine(Path.GetDirectoryName(request.PlayerRoot), "playersBeta");
            Directory.CreateDirectory(betaRoot);
            string beta = Path.Combine(betaRoot, "s.1.1.bt.cod26.txt");
            File.WriteAllText(bo7, "BO7 first file");
            File.WriteAllText(bo7Second, "BO7 second file");
            File.WriteAllText(beta, "beta settings");
            string betaBackup = Path.Combine(Path.GetDirectoryName(request.BackupRoot), "MW4", "Backups", "Original");
            Directory.CreateDirectory(betaBackup);
            File.WriteAllText(Path.Combine(betaBackup, ".complete"), "existing-beta-snapshot");
            File.WriteAllText(Path.Combine(betaBackup, "s.1.1.bt.cod26.txt"), "saved beta settings");
            string cache = Path.Combine(scenario, "Call of Duty", "_retail_", "cod26", "shadercache");
            Directory.CreateDirectory(cache);
            string cacheMarker = Path.Combine(cache, "keep-cache.bin");
            File.WriteAllBytes(cacheMarker, new byte[] { 7, 8, 9 });

            OperationResult installed = ConfigEngine.Apply(request);
            assert(installed.Success && installed.ClearedShaderFiles == 0 && installed.ClearedShaderBytes == 0 &&
                !installed.ShaderCacheRemoved, "MW4 current installation succeeds without claiming shader deletion");
            string actual = Utf8.GetString(File.ReadAllBytes(target));
            foreach (KeyValuePair<string, string> item in HardwareValues())
                AssertValue(assert, actual, item.Key, item.Value, "installed config keeps " + item.Key);
            AssertValue(assert, actual, "RendererWorkerCount", "5", "six-core destination selects five CPU workers");
            AssertValue(assert, actual, "ResolutionMultiplier", "50", "install applies supplied settings rather than destination settings");
            AssertValue(assert, actual, "TextureQuality", "1", "install uses supplied texture level");
            assert(File.ReadAllText(bo7) == "BO7 first file" && File.ReadAllText(bo7Second) == "BO7 second file" &&
                File.ReadAllText(beta) == "beta settings", "MW4 current install leaves BO7 and beta configs unchanged");
            assert(File.ReadAllBytes(cacheMarker).Length == 3, "MW4 current install leaves nearby cod26 shader contents intact");
            assert(File.ReadAllText(Path.Combine(betaBackup, ".complete")) == "existing-beta-snapshot" &&
                File.ReadAllText(Path.Combine(betaBackup, "s.1.1.bt.cod26.txt")) == "saved beta settings",
                "MW4 current install leaves an existing beta backup untouched");
            string saved = Path.Combine(request.BackupRoot, "Backups", "Original", FileName);
            assert(SameBytes(File.ReadAllBytes(saved), original), "MW4 original backup retains exact BOM, line endings and customer bytes");
            LiveStatus status = ConfigEngine.ReadStatus(Request(scenario));
            assert(status.AllConfigsInstalled && status.ConfigFiles.Count == 1 && status.ConfigFiles[0].Name == FileName,
                "MW4 live status recognizes the personalized installed payload");

            string edited = ReplaceValue(actual, "Monitor", "Customer changed display");
            File.WriteAllBytes(target, Utf8.GetBytes(edited));
            assert(ConfigEngine.ReadStatus(Request(scenario)).AllConfigsInstalled,
                "MW4 changing only the customer monitor does not incorrectly invalidate applied optimizations");
            File.WriteAllBytes(target, Utf8.GetBytes(ReplaceValue(edited, "TextureQuality", "3")));
            assert(!ConfigEngine.ReadStatus(Request(scenario)).AllConfigsInstalled,
                "MW4 a changed optimization is detected as different");
            ConfigEngine.Apply(Request(scenario));
            assert(SameBytes(File.ReadAllBytes(saved), original), "MW4 repeated apply keeps the first-seen backup");
            AssertValue(assert, Utf8.GetString(File.ReadAllBytes(target)), "Monitor", "Customer changed display",
                "repeated apply preserves the customer's latest monitor choice");
            OperationResult restored = ConfigEngine.RestoreOriginal(Request(scenario));
            assert(restored.Success && SameBytes(File.ReadAllBytes(target), original),
                "MW4 restore returns the exact original customer file bytes");
            assert(File.ReadAllText(bo7) == "BO7 first file" && File.ReadAllText(bo7Second) == "BO7 second file" &&
                File.ReadAllText(beta) == "beta settings" && File.Exists(cacheMarker),
                "MW4 restore leaves BO7, beta and shaders untouched");
        }

        private static void VerifyFailureRollback(Action<bool, string> assert, string root)
        {
            string scenario = Path.Combine(root, "mw4-current-rollback");
            OperationRequest request = Request(scenario);
            Directory.CreateDirectory(request.PlayerRoot);
            string target = Path.Combine(request.PlayerRoot, FileName);
            byte[] original = ExistingConfig(Source(), HardwareValues());
            File.WriteAllBytes(target, original);
            bool failed = false;
            try
            {
                ConfigEngine.Apply(request, delegate(string path, byte[] bytes, string hash)
                {
                    File.WriteAllBytes(path, new byte[] { 1, 2, 3 });
                    throw new IOException("Deliberate test failure after partial write.");
                });
            }
            catch (IOException) { failed = true; }
            assert(failed && SameBytes(File.ReadAllBytes(target), original),
                "MW4 failed write restores exact pre-install bytes");
            assert(SameBytes(File.ReadAllBytes(Path.Combine(request.BackupRoot, "Backups", "Original", FileName)), original),
                "MW4 failed install retains a valid original backup");
        }

        private static void VerifyMissingAndUncertainDestination(Action<bool, string> assert, string root)
        {
            string scenario = Path.Combine(root, "mw4-current-missing");
            OperationRequest request = Request(scenario);
            LiveStatus status = ConfigEngine.ReadStatus(request);
            assert(status.ConfigFiles.Count == 1 && status.ConfigFiles[0].State == InstalledState.Missing &&
                !status.AllConfigsInstalled, "MW4 missing destination is reported as missing without a status failure");
            bool refused = false;
            string message = string.Empty;
            try { ConfigEngine.Apply(Request(scenario)); }
            catch (InvalidOperationException error) { refused = true; message = error.Message; }
            assert(refused && message.IndexOf("launch", StringComparison.OrdinalIgnoreCase) >= 0,
                "MW4 missing config asks the customer to launch the game first");
            assert(!Directory.Exists(request.PlayerRoot) && !Directory.Exists(request.BackupRoot),
                "MW4 missing config fails before player or backup directories are created");

            string cpuScenario = Path.Combine(root, "mw4-current-cpu-failure");
            OperationRequest uncertain = Request(cpuScenario);
            Directory.CreateDirectory(uncertain.PlayerRoot);
            string target = Path.Combine(uncertain.PlayerRoot, FileName);
            byte[] original = ExistingConfig(Source(), HardwareValues());
            File.WriteAllBytes(target, original);
            uncertain.CpuDetector = delegate { throw new InvalidOperationException("No CPU evidence in test."); };
            refused = false;
            try { ConfigEngine.Apply(uncertain); }
            catch (InvalidOperationException) { refused = true; }
            assert(refused && SameBytes(File.ReadAllBytes(target), original) && !Directory.Exists(uncertain.BackupRoot),
                "MW4 failed CPU detection leaves the game file and backup area unchanged");
        }

        private static void VerifyShaderRefusal(Action<bool, string> assert, string root)
        {
            string[] paths = {
                Path.Combine(root, "Call of Duty", "_retail_", "cod26"),
                Path.Combine(root, "Call of Duty", "_beta_", "cod26", "shadercache"),
                Path.Combine(root, "Call of Duty", "_retail_", "cod25", "shadercache"),
                Path.Combine(root, "Call of Duty", "_retail_", "cod26", "shadercache-backup"),
                Path.Combine(root, "Call of Duty", "_retail_", "shadercache")
            };
            for (int index = 0; index < paths.Length; index++)
            {
                string scenario = Path.Combine(root, "mw4-current-shader-refusal-" + index);
                OperationRequest request = Request(scenario);
                Directory.CreateDirectory(request.PlayerRoot);
                byte[] original = ExistingConfig(Source(), HardwareValues());
                string target = Path.Combine(request.PlayerRoot, FileName);
                File.WriteAllBytes(target, original);
                Directory.CreateDirectory(paths[index]);
                string marker = Path.Combine(paths[index], "untouched.bin");
                File.WriteAllText(marker, "keep");
                request.ShaderCachePath = paths[index];
                assert(!PathSafety.IsSafeShaderCachePath(paths[index], GameProfile.Mw4Retail, StoreMode.BattleNet),
                    "MW4 current profile refuses a dangerous or different-game shader path " + index);
                bool refused = false;
                try { ConfigEngine.Apply(request); }
                catch (InvalidOperationException) { refused = true; }
                assert(refused && SameBytes(File.ReadAllBytes(target), original) && File.ReadAllText(marker) == "keep" &&
                    !Directory.Exists(request.BackupRoot), "MW4 unsafe shader path is refused before all writes " + index);
            }
        }

        private static void VerifyAllStoreShaderCleanup(Action<bool, string> assert, string root)
        {
            StoreMode[] stores = { StoreMode.BattleNet, StoreMode.Steam, StoreMode.Xbox };
            foreach (StoreMode store in stores)
            {
                string scenario = Path.Combine(root, "mw4-current-cleanup-" + store);
                OperationRequest request = Request(scenario);
                request.Store = store;
                request.ShaderCachePath = CachePath(scenario, store);
                Directory.CreateDirectory(request.PlayerRoot);
                byte[] original = ExistingConfig(Source(), HardwareValues());
                string target = Path.Combine(request.PlayerRoot, FileName);
                File.WriteAllBytes(target, original);
                Directory.CreateDirectory(Path.Combine(request.ShaderCachePath, "nested"));
                File.WriteAllBytes(Path.Combine(request.ShaderCachePath, "cache.bin"), new byte[17]);
                File.WriteAllBytes(Path.Combine(request.ShaderCachePath, "nested", "second.bin"), new byte[31]);
                string bo7 = WriteMarker(Path.Combine(request.PlayerRoot, "s.1.0.cod25.txt0"), "keep bo7 config");
                string beta = WriteMarker(Path.Combine(Path.GetDirectoryName(request.PlayerRoot), "playersBeta", "s.1.1.bt.cod26.txt"), "keep beta config");
                string gameFolder = Path.GetDirectoryName(request.ShaderCachePath);
                string gameFile = WriteMarker(Path.Combine(gameFolder, "game-data.bin"), "keep game data");
                string oldCache = WriteMarker(Path.Combine(Path.GetDirectoryName(gameFolder), "cod25", "shadercache", "bo7.bin"), "keep bo7 cache");
                string betaCache = WriteMarker(Path.Combine(scenario, "Call of Duty", "_beta_", "cod26", "shadercache", "beta.bin"), "keep beta cache");
                string elsewhere = WriteMarker(Path.Combine(scenario, "Other Installation", "shadercache", "other.bin"), "keep other cache");
                assert(PathSafety.IsSafeShaderCachePath(request.ShaderCachePath, GameProfile.Mw4Retail, store),
                    "MW4 accepts the exact " + store + " cod26 shader-cache layout");
                string normalized = PathDiscovery.NormalizeSelectedFolder(GameProfile.Mw4Retail, store, gameFolder);
                assert(SamePath(normalized, request.ShaderCachePath), "MW4 " + store + " cod26 selection resolves its cache");
                foreach (StoreMode otherStore in stores)
                    if (otherStore != store)
                        assert(!PathSafety.IsSafeShaderCachePath(request.ShaderCachePath, GameProfile.Mw4Retail, otherStore),
                            "MW4 " + store + " shader layout is not accepted for " + otherStore);
                OperationResult applied = ConfigEngine.Apply(request);
                assert(applied.Success && applied.ShaderCacheRemoved && applied.ClearedShaderFiles == 2 && applied.ClearedShaderBytes == 48 &&
                    !Directory.Exists(request.ShaderCachePath), "MW4 " + store + " removes only the exact shader cache with accurate counts");
                string installedText = Utf8.GetString(File.ReadAllBytes(target));
                AssertValue(assert, installedText, "RendererWorkerCount", "5", store + " install applies CPU worker policy");
                VerifyNovemberProfile(assert, installedText, store + " installed MW4 config");
                assert(File.ReadAllText(bo7) == "keep bo7 config" && File.ReadAllText(beta) == "keep beta config" &&
                    File.ReadAllText(gameFile) == "keep game data" && File.ReadAllText(oldCache) == "keep bo7 cache" &&
                    File.ReadAllText(betaCache) == "keep beta cache" && File.ReadAllText(elsewhere) == "keep other cache",
                    "MW4 " + store + " cleanup preserves BO7, beta, game data and other installations");
                OperationResult reapplied = ConfigEngine.Apply(request);
                assert(reapplied.Success && !reapplied.ShaderCacheRemoved && reapplied.ClearedShaderFiles == 0 && reapplied.ClearedShaderBytes == 0 &&
                    reapplied.Message.IndexOf("removed:", StringComparison.OrdinalIgnoreCase) < 0,
                    "MW4 " + store + " missing cache still installs config and does not claim deletion");
                string saved = Path.Combine(request.BackupRoot, "Backups", "Original", FileName);
                assert(SameBytes(File.ReadAllBytes(saved), original), "MW4 " + store + " repeated cleanup preserves first-seen config bytes");
                OperationResult restored = ConfigEngine.RestoreOriginal(request);
                assert(restored.Success && SameBytes(File.ReadAllBytes(target), original), "MW4 " + store + " restores the exact original config");

                string noCacheScenario = Path.Combine(root, "mw4-current-undetected-" + store);
                OperationRequest noCache = Request(noCacheScenario);
                noCache.Store = store;
                Directory.CreateDirectory(noCache.PlayerRoot);
                File.WriteAllBytes(Path.Combine(noCache.PlayerRoot, FileName), original);
                OperationResult configOnly = ConfigEngine.Apply(noCache);
                assert(configOnly.Success && !configOnly.ShaderCacheRemoved && configOnly.ClearedShaderFiles == 0 &&
                    configOnly.Message.IndexOf("removed:", StringComparison.OrdinalIgnoreCase) < 0,
                    "MW4 " + store + " no detected install path permits config apply with accurate cleanup result");
            }
        }

        private static void VerifyNovemberProfile(Action<bool, string> assert, string text, string context)
        {
            AssertValue(assert, text, "CapFps", "false", context + " leaves the corrected custom FPS limiter disabled");
            AssertValue(assert, text, "MaxFpsInGame", "300", context + " sets in-game cap to 300");
            AssertValue(assert, text, "MaxFpsInMenu", "300", context + " sets menu cap to 300");
            AssertValue(assert, text, "MaxFpsOutOfFocus", "300", context + " sets unfocused cap to 300");
            AssertValue(assert, text, "DLSSModelUI", "TRANSFORMER", context + " uses supplied DLSS Transformer model");
            AssertValue(assert, text, "DLSSFrameGenerationmultiType", "Fixed", context + " retains supplied fixed multi-frame preference");
            assert(Regex.IsMatch(text, @"(?m)^DLSSFrameGenerationDynamicMulti@1;56037;57863[\t ]*=[\t ]*300\.000000(?:[\t ]*//[^\r\n]*)?\r?$"),
                context + " retains supplied dynamic multi-frame target of 300");
            AssertValue(assert, text, "DLSSFrameGeneration", "false", context + " keeps frame generation disabled");
        }

        private static void VerifyIntelWorkerRoutes(Action<bool, string> assert, string root)
        {
            foreach (StoreMode store in new[] { StoreMode.BattleNet, StoreMode.Steam, StoreMode.Xbox })
            {
                string scenario = Path.Combine(root, "mw4-intel-workers-" + store);
                OperationRequest fixture = Request(scenario);
                Directory.CreateDirectory(fixture.PlayerRoot);
                string target = Path.Combine(fixture.PlayerRoot, FileName);
                byte[] original = ExistingConfig(Source(), HardwareValues());
                File.WriteAllBytes(target, original);
                byte[] previousApplied = null;
                Dictionary<string, object> selection = new Dictionary<string, object> {
                    { "profile", "mw4-retail" }, { "store", store == StoreMode.BattleNet ? "battlenet" : store == StoreMode.Steam ? "steam" : "xbox" }
                };
                foreach (bool ht in new[] { true, false })
                {
                    int workers = ht ? 7 : 4;
                    Func<IDictionary<string, object>, bool, OperationRequest> builder = delegate(IDictionary<string, object> values, bool strict) {
                        OperationRequest request = Request(scenario);
                        request.Store = store;
                        request.CpuDetector = delegate { return TestHarness.IntelWorkerFixture(ht); };
                        return request;
                    };
                    string label = "MW4 " + store + (ht ? " HT on" : " HT off");
                    Dictionary<string, object> query = RunPremium(assert, scenario, "query", selection, fixture.PlayerRoot, builder, null);
                    Dictionary<string, object> queryData = Data(query);
                    assert((bool)query["success"] && Convert.ToInt32(queryData["workerCount"]) == workers &&
                        Convert.ToInt32(queryData["performanceSmtCores"]) == (ht ? 8 : 0), label + " reports the detected P-core HT state and target");
                    assert(!(bool)queryData["installed"], label + " requires reinstall when the current worker count differs");
                    Dictionary<string, object> applied = RunPremium(assert, scenario, "apply", selection, fixture.PlayerRoot, builder, null);
                    assert((bool)applied["success"] && (bool)Data(applied)["installed"] &&
                        Convert.ToInt32(Data(applied)["workerCount"]) == workers, label + " premium apply verifies personalized bytes");
                    byte[] actual = File.ReadAllBytes(target);
                    AssertValue(assert, Utf8.GetString(actual), "RendererWorkerCount", workers.ToString(), label + " writes requested worker count");
                    AssertValue(assert, Utf8.GetString(actual), "Monitor", HardwareValues()["Monitor"], label + " preserves customer display identity");
                    if (previousApplied != null)
                        assert(SameBytes(actual, PayloadProvider.PersonalizeWorkerCount(
                            new PayloadFile(FileName, previousApplied), workers).Bytes),
                            label + " changing HT updates only RendererWorkerCount");
                    previousApplied = actual;
                    Dictionary<string, object> fresh = RunPremium(assert, scenario, "query", selection, fixture.PlayerRoot, builder, null);
                    assert((bool)Data(fresh)["installed"], label + " fresh query recognizes the installed count");
                }
                OperationResult restored = ConfigEngine.RestoreOriginal(fixture);
                assert(restored.Success && SameBytes(File.ReadAllBytes(target), original),
                    "MW4 " + store + " HT transition preserves and restores the first original config");
            }
        }

        private static void VerifyShaderJunctionRefusal(Action<bool, string> assert, string scenario, bool ancestor)
        {
            OperationRequest request = Request(scenario);
            request.ShaderCachePath = CachePath(scenario, StoreMode.BattleNet);
            Directory.CreateDirectory(request.PlayerRoot);
            byte[] original = ExistingConfig(Source(), HardwareValues());
            string config = Path.Combine(request.PlayerRoot, FileName);
            File.WriteAllBytes(config, original);
            string target = Path.Combine(scenario, "protected-target");
            string link = ancestor ? Path.Combine(scenario, "Call of Duty", "_retail_") : Path.Combine(request.ShaderCachePath, "linked-child");
            string protectedFile = WriteMarker(ancestor
                ? Path.Combine(target, "cod26", "shadercache", "keep.bin")
                : Path.Combine(target, "keep.bin"), "do not delete link target");
            Directory.CreateDirectory(Path.GetDirectoryName(link));
            AssertFixturePath(scenario, target);
            AssertFixturePath(scenario, link);
            string command = "$ErrorActionPreference = 'Stop'; New-Item -ItemType Junction -Path '" + link.Replace("'", "''") +
                "' -Target '" + target.Replace("'", "''") + "' | Out-Null";
            ProcessStartInfo start = new ProcessStartInfo("powershell.exe", "-NoProfile -NonInteractive -EncodedCommand " +
                Convert.ToBase64String(Encoding.Unicode.GetBytes(command)));
            start.UseShellExecute = false;
            start.CreateNoWindow = true;
            start.WindowStyle = ProcessWindowStyle.Hidden;
            start.RedirectStandardError = true;
            using (Process process = Process.Start(start))
            {
                string error = process.StandardError.ReadToEnd();
                process.WaitForExit();
                if (process.ExitCode != 0) throw new IOException("MW4 junction fixture failed: " + error);
            }
            try
            {
                assert((File.GetAttributes(link) & FileAttributes.ReparsePoint) != 0,
                    "MW4 " + (ancestor ? "ancestor" : "nested") + " junction fixture is real");
                bool refused = false;
                try { ConfigEngine.Apply(request); }
                catch (IOException) { refused = true; }
                catch (InvalidOperationException) { refused = true; }
                assert(refused && File.ReadAllText(protectedFile) == "do not delete link target" &&
                    SameBytes(File.ReadAllBytes(config), original),
                    "MW4 refuses " + (ancestor ? "ancestor" : "nested") + " reparse point before deleting linked data or changing config");
            }
            finally
            {
                AssertFixturePath(scenario, link);
                if (Directory.Exists(link) && (File.GetAttributes(link) & FileAttributes.ReparsePoint) != 0)
                    Directory.Delete(link, false);
            }
        }

        private static void VerifySteamDiscovery(Action<bool, string> assert, string root)
        {
            string scenario = Path.Combine(root, "mw4-current-steam-discovery");
            string steam = Path.Combine(scenario, "Steam");
            string customLibrary = Path.Combine(scenario, "Games on another drive");
            string apps = Path.Combine(customLibrary, "steamapps");
            Directory.CreateDirectory(apps);
            WriteMarker(Path.Combine(steam, "steamapps", "libraryfolders.vdf"),
                "\"libraryfolders\" { \"0\" { \"path\" \"" + VdfPath(steam) + "\" } \"1\" { \"path\" \"" +
                VdfPath(customLibrary) + "\" } }");
            IList<string> roots = PathDiscovery.ReadSteamLibraryRoots(steam);
            assert(ContainsPath(roots, steam) && ContainsPath(roots, customLibrary),
                "MW4 Steam discovery reads a custom library from local Steam metadata");
            WriteMarker(Path.Combine(apps, "appmanifest_1938090.acf"),
                "\"AppState\" { \"appid\" \"1938090\" \"name\" \"Call of Duty\" \"installdir\" \"Customer COD Folder\" }");
            string valid = Path.Combine(apps, "common", "Customer COD Folder", "cod26", "shadercache");
            Directory.CreateDirectory(Path.GetDirectoryName(valid));
            WriteMarker(Path.Combine(apps, "appmanifest_9000001.acf"),
                "\"AppState\" { \"name\" \"Call of Duty Beta\" \"installdir\" \"Call of Duty Beta\" }");
            string beta = Path.Combine(apps, "common", "Call of Duty Beta", "cod26", "shadercache");
            Directory.CreateDirectory(beta);
            WriteMarker(Path.Combine(apps, "appmanifest_9000002.acf"),
                "\"AppState\" { \"name\" \"Unrelated game\" \"installdir\" \"Other Game\" }");
            string other = Path.Combine(apps, "common", "Other Game", "cod26", "shadercache");
            Directory.CreateDirectory(other);
            WriteMarker(Path.Combine(apps, "appmanifest_9000003.acf"),
                "\"AppState\" { \"name\" \"Call of Duty\" \"installdir\" \"..\\\\escape\" }");
            IList<string> found = PathDiscovery.FindSteamShaderCaches(GameProfile.Mw4Retail, roots);
            assert(found.Count == 1 && ContainsPath(found, valid),
                "MW4 Steam discovery finds registered cod26 parent before shader cache is created");
            assert(PathSafety.IsSafeShaderCachePath(valid, GameProfile.Mw4Retail, StoreMode.Steam),
                "MW4 accepts a custom Steam install directory only when the manifest identifies Call of Duty");
            assert(!ContainsPath(found, beta) && !ContainsPath(found, other) &&
                !PathSafety.IsSafeShaderCachePath(other, GameProfile.Mw4Retail, StoreMode.Steam),
                "MW4 Steam discovery excludes beta, unrelated games and traversal metadata");
            string unregistered = Path.Combine(apps, "common", "Unknown COD Folder", "cod26", "shadercache");
            Directory.CreateDirectory(unregistered);
            assert(!PathSafety.IsSafeShaderCachePath(unregistered, GameProfile.Mw4Retail, StoreMode.Steam),
                "MW4 does not accept an arbitrary Steam folder merely because it contains cod26");
        }

        private static bool ContainsPath(IList<string> paths, string expected)
        {
            foreach (string path in paths) if (SamePath(path, expected)) return true;
            return false;
        }

        private static string VdfPath(string value)
        {
            return value.Replace("\\", "\\\\").Replace("\"", "\\\"");
        }

        private static void VerifyPremiumRoutes(Action<bool, string> assert, string root)
        {
            foreach (StoreMode store in new[] { StoreMode.BattleNet, StoreMode.Steam, StoreMode.Xbox })
            {
                string scenario = Path.Combine(root, "mw4-current-route-" + store);
                OperationRequest fixture = Request(scenario);
                fixture.Store = store;
                Directory.CreateDirectory(fixture.PlayerRoot);
                byte[] original = ExistingConfig(Source(), HardwareValues());
                string target = Path.Combine(fixture.PlayerRoot, FileName);
                File.WriteAllBytes(target, original);
                string selectedCache = CachePath(scenario, store);
                Directory.CreateDirectory(Path.GetDirectoryName(selectedCache));
                Dictionary<string, object> selection = new Dictionary<string, object> {
                    { "profile", "mw4-retail" }, { "store", ProductInfo.GetStoreSlug(store) }, { "shaderCachePath", selectedCache }
                };
                Func<IDictionary<string, object>, bool, OperationRequest> builder = delegate(IDictionary<string, object> values, bool strict)
                {
                    MethodInfo method = typeof(PremiumCommand).GetMethod("BuildRequest", BindingFlags.NonPublic | BindingFlags.Static);
                    OperationRequest actual = (OperationRequest)method.Invoke(null, new object[] { values, strict });
                    assert(actual.Profile == GameProfile.Mw4Retail && actual.Store == store,
                        "MW4 real command selector maps profile and " + store + " correctly");
                    assert(SamePath(actual.ShaderCachePath, selectedCache),
                        "MW4 real command selector accepts the matching " + store + " shader path");
                    actual.PlayerRoot = fixture.PlayerRoot;
                    actual.BackupRoot = fixture.BackupRoot;
                    // Route apply intentionally skips cleanup. Engine tests cover the real
                    // cache deletion; an empty path prevents persisting fixture paths in user settings.
                    actual.ShaderCachePath = string.Empty;
                    actual.SkipGameProcessCheck = true;
                    actual.CpuDetector = fixture.CpuDetector;
                    return actual;
                };
                Dictionary<string, object> query = RunPremium(assert, scenario, "query", selection, fixture.PlayerRoot, builder, null);
                Dictionary<string, object> data = Data(query);
                assert((bool)query["success"] && (string)data["profile"] == "mw4-retail" &&
                    (string)data["store"] == ProductInfo.GetStoreSlug(store) && (bool)data["targetConfigExists"] &&
                    !(bool)data["configOnly"] && (bool)data["shaderCleanupSupported"] && (bool)data["shaderCleanupOptional"] &&
                    !(bool)data["shaderCleanupAvailable"] && !string.IsNullOrWhiteSpace((string)data["shaderCleanupSkipReason"]),
                    "MW4 " + store + " query exposes config presence and accurate optional-cache status");
                assert(SameBytes(File.ReadAllBytes(target), original) && !Directory.Exists(fixture.BackupRoot),
                    "MW4 " + store + " query does not mutate customer config or create a backup");
                bool opened = false;
                Dictionary<string, object> folder = RunPremium(assert, scenario, "open-folder", selection, fixture.PlayerRoot,
                    delegate(IDictionary<string, object> values, bool strict) { throw new InvalidOperationException("Open-folder must not build an install request."); },
                    delegate(string path) { opened = SamePath(path, fixture.PlayerRoot); });
                assert((bool)folder["success"] && opened && (string)Data(folder)["profile"] == "mw4-retail" &&
                    SameBytes(File.ReadAllBytes(target), original), "MW4 " + store + " open-folder routes to players without installing");
                Dictionary<string, object> applied = RunPremium(assert, scenario, "apply", selection, fixture.PlayerRoot, builder, null);
                assert((bool)applied["success"] && (bool)Data(applied)["installed"] &&
                    !(bool)Data(applied)["shaderCacheRemoved"] && Convert.ToInt32(Data(applied)["clearedShaderFiles"]) == 0,
                    "MW4 " + store + " premium apply verifies the config without falsely reporting cache deletion");
                string installed = Utf8.GetString(File.ReadAllBytes(target));
                AssertValue(assert, installed, "DofEnable", "Off", store + " replaces the previous depth of field mode");
                AssertValue(assert, installed, "DofWorldDisable", "true", store + " replaces the previous world depth of field preference");
                Dictionary<string, object> restored = RunPremium(assert, scenario, "restore", selection, fixture.PlayerRoot, builder, null);
                assert((bool)restored["success"] && SameBytes(File.ReadAllBytes(target), original),
                    "MW4 " + store + " premium restore returns original customer bytes");
                File.Delete(target);
                Dictionary<string, object> absent = RunPremium(assert, scenario, "query", selection, fixture.PlayerRoot, builder, null);
                assert((bool)absent["success"] && !(bool)Data(absent)["targetConfigExists"] &&
                    !(bool)Data(absent)["installed"], "MW4 " + store + " query reports absent target without claiming installation");
            }
            string invalidScenario = Path.Combine(root, "mw4-current-route-invalid");
            Directory.CreateDirectory(invalidScenario);
            Dictionary<string, object> invalid = new Dictionary<string, object> { { "profile", "unknown-cod26" }, { "store", "battlenet" } };
            Dictionary<string, object> rejected = RunPremium(assert, invalidScenario, "query", invalid, string.Empty, null, null);
            assert(!(bool)rejected["success"] && ((string)rejected["message"]).IndexOf("Unknown COD game profile", StringComparison.OrdinalIgnoreCase) >= 0,
                "MW4 real query route rejects unknown profile instead of selecting a writable fallback");
        }

        private static Dictionary<string, object> RunPremium(Action<bool, string> assert, string scenario, string action,
            Dictionary<string, object> selection, string playerRoot, Func<IDictionary<string, object>, bool, OperationRequest> builder,
            Action<string> opener)
        {
            JavaScriptSerializer json = new JavaScriptSerializer();
            string requestPath = Path.Combine(scenario, "route-" + action + "-request.json");
            string resultPath = Path.Combine(scenario, "route-" + action + "-result.json");
            string progressPath = Path.Combine(scenario, "route-" + action + "-progress.txt");
            File.WriteAllText(requestPath, json.Serialize(selection));
            string[] args = { "premium-action", action, "premium-request-file", requestPath,
                "premium-result-file", resultPath, "progress-file", progressPath };
            int exitCode;
            bool handled = builder == null ? PremiumCommand.TryRun(args, out exitCode) :
                PremiumCommand.TryRun(args, delegate(GameProfile profile) {
                    assert(profile == GameProfile.Mw4Retail, "MW4 folder resolver receives the current profile");
                    return playerRoot;
                }, opener ?? delegate(string path) { throw new InvalidOperationException("Unexpected folder open."); }, builder, out exitCode);
            Dictionary<string, object> result = (Dictionary<string, object>)json.DeserializeObject(File.ReadAllText(resultPath));
            assert(handled && Convert.ToInt32(result["exitCode"]) == exitCode,
                "MW4 premium " + action + " returns a consistent structured exit status");
            return result;
        }

        private static Dictionary<string, object> Data(Dictionary<string, object> result)
        {
            return (Dictionary<string, object>)result["data"];
        }

        private static string CachePath(string scenario, StoreMode store)
        {
            if (store == StoreMode.Steam)
                return Path.Combine(scenario, "SteamLibrary", "steamapps", "common", "Call of Duty HQ", "cod26", "shadercache");
            if (store == StoreMode.Xbox)
                return Path.Combine(scenario, "XboxGames", "Call of Duty", "Content", "cod26", "shadercache");
            return Path.Combine(scenario, "Call of Duty", "_retail_", "cod26", "shadercache");
        }

        private static string WriteMarker(string path, string value)
        {
            Directory.CreateDirectory(Path.GetDirectoryName(path));
            File.WriteAllText(path, value);
            return path;
        }

        private static bool SamePath(string first, string second)
        {
            return !string.IsNullOrWhiteSpace(first) && !string.IsNullOrWhiteSpace(second) &&
                string.Equals(PathSafety.Normalize(first), PathSafety.Normalize(second), StringComparison.OrdinalIgnoreCase);
        }

        private static void AssertFixturePath(string scenario, string path)
        {
            string prefix = Path.GetFullPath(scenario).TrimEnd(Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar) + Path.DirectorySeparatorChar;
            if (!Path.GetFullPath(path).StartsWith(prefix, StringComparison.OrdinalIgnoreCase))
                throw new InvalidOperationException("MW4 test path escaped its temporary fixture.");
        }

        private static OperationRequest Request(string scenario)
        {
            return new OperationRequest {
                Profile = GameProfile.Mw4Retail,
                Store = StoreMode.BattleNet,
                PlayerRoot = Path.Combine(scenario, "Customer", "AppData", "Local", "Activision", "Call of Duty", "players"),
                BackupRoot = Path.Combine(scenario, "Customer", "AppData", "Local", "TaC9", "COD Config Installer", "MW4-Retail"),
                ShaderCachePath = string.Empty,
                SkipGameProcessCheck = true,
                CpuDetector = delegate { return new CpuTopology { Vendor = "AMD", Name = "Fixture six-core CPU", PhysicalCores = 6 }; }
            };
        }

        private static PayloadFile Source()
        {
            return PayloadProvider.LoadPayloads(GameProfile.Mw4Retail)[0];
        }

        private static Dictionary<string, string> HardwareValues()
        {
            return new Dictionary<string, string>(StringComparer.Ordinal) {
                { "Monitor", "Customer display \u00e9 165Hz" }, { "RefreshRate", "Auto:165.000" }, { "Resolution", "1920x1080" },
                { "WindowHeight", "900" }, { "WindowWidth", "1600" }, { "WindowX", "100" }, { "WindowY", "200" },
                { "WindowMaximized", "true" }, { "GPUName", "AMD Radeon RX 7800 XT" }, { "LastUsedGPU", "AMD Radeon RX 7800 XT" },
                { "DisplayDriverVersion", "FixtureDriver" }, { "DisplayDriverVersionRecommended", "FixtureRecommended" },
                { "GPUDriverVersion", "FixtureGPUDriver" }, { "DetectedFrequencyGHz", "20.000000" },
                { "DetectedMemoryAmountMB", "16000" }, { "LastSavedDriveType", "hdd" },
                { "VoiceOutputDevice", "Customer voice device" }, { "SoundInputDevice", "Customer microphone" },
                { "SoundOutputDevice", "Customer headphones" }, { "AudioWantedChannelsNumber", "8" }, { "ESSDI", "fixture-local-id" }
            };
        }

        private static byte[] ExistingConfig(PayloadFile source, Dictionary<string, string> values)
        {
            string text = Utf8.GetString(source.Bytes);
            foreach (KeyValuePair<string, string> item in values) text = ReplaceValue(text, item.Key, item.Value);
            text = ReplaceValue(text, "ResolutionMultiplier", "100");
            text = ReplaceValue(text, "TextureQuality", "3");
            text = ReplaceValue(text, "RendererWorkerCount", "13");
            text = ReplaceValue(text, "DofEnable", "On");
            text = ReplaceValue(text, "DofWorldDisable", "false");
            text = text.Replace("\r\n", "\n").Replace("\n", "\r\n");
            text += "\r\n// Original customer bytes retained for restore.\r\n";
            byte[] content = Utf8.GetBytes(text);
            byte[] result = new byte[content.Length + 3];
            result[0] = 239; result[1] = 187; result[2] = 191;
            Buffer.BlockCopy(content, 0, result, 3, content.Length);
            return result;
        }

        private static string ReplaceValue(string text, string name, string value)
        {
            string pattern = @"(?m)^(" + Regex.Escape(name) + @"@\d+;\d+;\d+[\t ]*=[\t ]*)([^\r\n]*?)([\t ]*//[^\r\n]*)?\r?$";
            int count = 0;
            string result = Regex.Replace(text, pattern, delegate(Match match) {
                count++;
                return match.Groups[1].Value + value + match.Groups[3].Value + (match.Value.EndsWith("\r", StringComparison.Ordinal) ? "\r" : "");
            });
            if (count != 1) throw new InvalidOperationException("Fixture expected one setting: " + name);
            return result;
        }

        private static void AssertValue(Action<bool, string> assert, string text, string name, string expected, string description)
        {
            Match match = Regex.Match(text, @"(?m)^" + Regex.Escape(name) + @"@\d+;\d+;\d+[\t ]*=[\t ]*(?<value>[^\r\n]*?)(?:[\t ]*//[^\r\n]*)?\r?$");
            assert(match.Success && match.Groups["value"].Value.Trim() == expected, "MW4 " + description);
        }

        private static bool HasSetting(string text, string name)
        {
            return Regex.IsMatch(text, @"(?m)^" + Regex.Escape(name) + @"@\d+;\d+;\d+[\t ]*=");
        }

        private static string RemoveSetting(string text, string name)
        {
            return Regex.Replace(text, @"(?m)^" + Regex.Escape(name) + @"@[^\r\n]*\r?\n?", string.Empty);
        }

        private static bool ThrowsInvalidData(Action action)
        {
            try { action(); return false; }
            catch (InvalidDataException) { return true; }
        }

        private static bool SameBytes(byte[] first, byte[] second)
        {
            if (first.Length != second.Length) return false;
            for (int index = 0; index < first.Length; index++) if (first[index] != second[index]) return false;
            return true;
        }
    }
}
