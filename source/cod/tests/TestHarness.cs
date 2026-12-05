using System;
using System.Collections.Generic;
using System.Drawing;
using System.IO;
using System.Reflection;
using System.Text;
using System.Web.Script.Serialization;
using System.Windows.Forms;

namespace TaC9.CodConfigInstaller
{
    internal static class TestHarness
    {
        private static readonly List<string> Results = new List<string>();

        [STAThread]
        private static int Main()
        {
            string parent = Path.Combine(Path.GetTempPath(), "TaC9CodConfigTests");
            string root = Path.Combine(parent, Guid.NewGuid().ToString("N").Substring(0, 16));
            Directory.CreateDirectory(root);

            try
            {
                RunInstallRestoreScenario(root, GameProfile.Cod25, StoreMode.Xbox, "bops7-xbox");
                RunInstallRestoreScenario(root, GameProfile.Cod25, StoreMode.BattleNet, "bops7-battlenet");
                RunInstallRestoreScenario(root, GameProfile.Cod25, StoreMode.Steam, "bops7-steam");
                string steamRoot = Path.Combine(root, "SteamLibrary", "steamapps", "common", "Call of Duty HQ");
                string steamCache = Path.Combine(steamRoot, "cod25", "shadercache");
                Assert(PathSafety.IsSafeShaderCachePath(steamCache, GameProfile.Cod25, StoreMode.Steam), "Steam BO7 exact shader path is accepted");
                Assert(!PathSafety.IsSafeShaderCachePath(steamCache, GameProfile.Cod25, StoreMode.BattleNet), "Steam shader path is refused in Battle.net mode");
                Assert(!PathSafety.IsSafeShaderCachePath(steamCache, GameProfile.Mw4, StoreMode.Steam), "Unverified Steam MW4 path is refused");
                Assert(!ProductInfo.SupportsStore(GameProfile.Mw4, StoreMode.Steam), "Steam is restricted to BO7");
                Assert(PathDiscovery.NormalizeSelectedFolder(GameProfile.Cod25, StoreMode.Steam, steamRoot) == steamCache, "Steam game root resolves only to cod25 shadercache");
                Assert(ProductInfo.GetBackupRoot(GameProfile.Cod25, StoreMode.Steam) == ProductInfo.GetBackupRoot(GameProfile.Cod25, StoreMode.Xbox), "Steam shares the BO7 original config backup");
                RunInstallRestoreScenario(root, GameProfile.Mw4, StoreMode.BattleNet, "mw4-battlenet");
                RunInstallRestoreScenario(root, GameProfile.Mw4, StoreMode.Xbox, "mw4-xbox");
                RunSharedMw4BackupScenario(root);
                RunMissingOriginalScenario(root);
                RunUnsafeCacheScenario(root, GameProfile.Cod25, "unsafe-cod25");
                RunUnsafeCacheScenario(root, GameProfile.Mw4, "unsafe-mw4");
                RunCrossStorePathRefusalScenario(root);
                RunPathVerification(root);
                RunPayloadVerification();
                RunLayoutVerification();
                RunPremiumCommandQueryVerification(root);
                RunPremiumOpenFolderVerification(root);
                CpuWorkerPolicyTests.Run(Assert);
                RunWorkerPersonalizationVerification(root);
                ShaderCachePathTests.Run(Assert, root);
                Mw4RetailTests.Run(Assert, root);

                foreach (string result in Results)
                {
                    Console.WriteLine("PASS " + result);
                }

                Console.WriteLine("PASS TOTAL=" + Results.Count);
                return 0;
            }
            catch (Exception exception)
            {
                Console.Error.WriteLine("FAIL " + exception);
                return 1;
            }
            finally
            {
                string normalizedRoot = Path.GetFullPath(root);
                string normalizedParent = Path.GetFullPath(parent).TrimEnd(Path.DirectorySeparatorChar) + Path.DirectorySeparatorChar;
                if (normalizedRoot.StartsWith(normalizedParent, StringComparison.OrdinalIgnoreCase) && Directory.Exists(normalizedRoot))
                {
                    Directory.Delete(normalizedRoot, true);
                }
            }
        }

        private static void RunInstallRestoreScenario(string root, GameProfile profile, StoreMode store, string name)
        {
            string scenario = Path.Combine(root, name);
            OperationRequest request = CreateRequest(scenario, profile, store);
            IList<PayloadFile> payloads = PayloadProvider.LoadPayloads(profile);
            Directory.CreateDirectory(request.PlayerRoot);
            Directory.CreateDirectory(request.ShaderCachePath);
            List<string> originalContents = new List<string>();
            for (int index = 0; index < payloads.Count; index++)
            {
                string contents = "original-" + index + "-" + name;
                originalContents.Add(contents);
                File.WriteAllText(Path.Combine(request.PlayerRoot, payloads[index].Name), contents);
            }
            string unrelatedPlayerFile = Path.Combine(request.PlayerRoot, "unrelated-player-file.txt");
            File.WriteAllText(unrelatedPlayerFile, "leave-this-file-alone");
            File.WriteAllBytes(Path.Combine(request.ShaderCachePath, "cache-a.bin"), new byte[1024]);
            Directory.CreateDirectory(Path.Combine(request.ShaderCachePath, "nested"));
            File.WriteAllBytes(Path.Combine(request.ShaderCachePath, "nested", "cache-b.bin"), new byte[2048]);

            OperationResult installed = ConfigEngine.Apply(request);
            Assert(installed.Success, name + " install result is successful");
            Assert(installed.ClearedShaderFiles == 2, name + " install counts shader-cache files");
            Assert(installed.ClearedShaderBytes == 3072, name + " install counts shader-cache bytes");
            Assert(!Directory.Exists(request.ShaderCachePath), name + " install removes the exact shader-cache folder");
            Assert(File.Exists(unrelatedPlayerFile), name + " install preserves unrelated player files");
            AssertInstalled(request.PlayerRoot, profile);

            string original = Path.Combine(request.BackupRoot, "Backups", "Original");
            for (int index = 0; index < payloads.Count; index++)
            {
                Assert(File.ReadAllText(Path.Combine(original, payloads[index].Name)) == originalContents[index], name + " first-seen backup is preserved for " + payloads[index].Name);
            }

            File.WriteAllText(Path.Combine(request.PlayerRoot, payloads[0].Name), "changed-after-install");
            Directory.CreateDirectory(request.ShaderCachePath);
            File.WriteAllText(Path.Combine(request.ShaderCachePath, "new-cache.bin"), "cache");
            ConfigEngine.Apply(request);
            Assert(File.ReadAllText(Path.Combine(original, payloads[0].Name)) == originalContents[0], name + " reinstall does not overwrite the first-seen backup");
            AssertInstalled(request.PlayerRoot, profile);

            OperationResult restored = ConfigEngine.RestoreOriginal(request);
            Assert(restored.Success, name + " restore result is successful");
            for (int index = 0; index < payloads.Count; index++)
            {
                Assert(File.ReadAllText(Path.Combine(request.PlayerRoot, payloads[index].Name)) == originalContents[index], name + " restore returns " + payloads[index].Name + " to first-seen bytes");
            }
        }

        private static void RunMissingOriginalScenario(string root)
        {
            string scenario = Path.Combine(root, "missing-original");
            OperationRequest request = CreateRequest(scenario, GameProfile.Cod25, StoreMode.BattleNet);
            IList<PayloadFile> payloads = PayloadProvider.LoadPayloads(request.Profile);
            Directory.CreateDirectory(request.PlayerRoot);
            File.WriteAllText(Path.Combine(request.PlayerRoot, payloads[0].Name), "only-zero-existed");

            ConfigEngine.Apply(request);
            AssertInstalled(request.PlayerRoot, request.Profile);
            ConfigEngine.RestoreOriginal(request);
            Assert(File.ReadAllText(Path.Combine(request.PlayerRoot, payloads[0].Name)) == "only-zero-existed", "BOPS7 restore preserves an existing first-seen file");
            Assert(!File.Exists(Path.Combine(request.PlayerRoot, payloads[1].Name)), "BOPS7 restore removes a file that was first seen as missing");
        }

        private static void RunSharedMw4BackupScenario(string root)
        {
            string scenario = Path.Combine(root, "mw4-shared-backup");
            OperationRequest battleNet = CreateRequest(scenario, GameProfile.Mw4, StoreMode.BattleNet);
            OperationRequest xbox = CreateRequest(scenario, GameProfile.Mw4, StoreMode.Xbox);
            IList<PayloadFile> payloads = PayloadProvider.LoadPayloads(GameProfile.Mw4);
            Directory.CreateDirectory(battleNet.PlayerRoot);
            Directory.CreateDirectory(battleNet.ShaderCachePath);
            File.WriteAllText(Path.Combine(battleNet.PlayerRoot, payloads[0].Name), "original-shared");

            ConfigEngine.Apply(battleNet);
            File.WriteAllText(Path.Combine(xbox.PlayerRoot, payloads[0].Name), "modified-between-stores");
            Directory.CreateDirectory(xbox.ShaderCachePath);
            ConfigEngine.Apply(xbox);

            string original = Path.Combine(xbox.BackupRoot, "Backups", "Original");
            Assert(string.Equals(battleNet.BackupRoot, xbox.BackupRoot, StringComparison.OrdinalIgnoreCase), "MW4 Xbox and Battle.net share one first-seen backup root");
            Assert(File.ReadAllText(Path.Combine(original, payloads[0].Name)) == "original-shared", "MW4 platform switching does not overwrite the one-file first-seen backup");

            ConfigEngine.RestoreOriginal(xbox);
            Assert(File.ReadAllText(Path.Combine(xbox.PlayerRoot, payloads[0].Name)) == "original-shared", "MW4 shared backup restores the one managed file after switching platforms");
        }

        private static void RunUnsafeCacheScenario(string root, GameProfile profile, string name)
        {
            string scenario = Path.Combine(root, name);
            OperationRequest request = CreateRequest(scenario, profile, profile == GameProfile.Mw4 ? StoreMode.BattleNet : StoreMode.Xbox);
            request.ShaderCachePath = Path.Combine(scenario, "do-not-delete");
            Directory.CreateDirectory(request.PlayerRoot);
            Directory.CreateDirectory(request.ShaderCachePath);
            string marker = Path.Combine(request.ShaderCachePath, "important.bin");
            File.WriteAllText(marker, "keep");

            bool refused = false;
            try
            {
                ConfigEngine.Apply(request);
            }
            catch (InvalidOperationException)
            {
                refused = true;
            }

            Assert(refused, name + " unsafe cache path is refused");
            Assert(File.Exists(marker), name + " unsafe path contents remain untouched");
        }

        private static void RunCrossStorePathRefusalScenario(string root)
        {
            string scenario = Path.Combine(root, "mw4-cross-store-refusal");
            OperationRequest xboxRequest = CreateRequest(scenario, GameProfile.Mw4, StoreMode.Xbox);
            IList<PayloadFile> payloads = PayloadProvider.LoadPayloads(GameProfile.Mw4);
            xboxRequest.ShaderCachePath = Path.Combine(scenario, "Call of Duty", "_beta_", "cod26", "shadercache");
            Directory.CreateDirectory(xboxRequest.PlayerRoot);
            Directory.CreateDirectory(xboxRequest.ShaderCachePath);
            string oldContents = "customer-original";
            string target = Path.Combine(xboxRequest.PlayerRoot, payloads[0].Name);
            File.WriteAllText(target, oldContents);
            string battleNetMarker = Path.Combine(xboxRequest.ShaderCachePath, "cache.bin");
            File.WriteAllText(battleNetMarker, "keep");

            bool refused = false;
            try
            {
                ConfigEngine.Apply(xboxRequest);
            }
            catch (InvalidOperationException)
            {
                refused = true;
            }

            Assert(refused, "MW4 Xbox operation refuses a Battle.net shader path");
            Assert(File.ReadAllText(target) == oldContents, "MW4 Xbox wrong-path refusal leaves the player file unchanged");
            Assert(File.Exists(battleNetMarker), "MW4 Xbox wrong-path refusal leaves the Battle.net shader cache unchanged");

            OperationRequest battleNetRequest = CreateRequest(scenario, GameProfile.Mw4, StoreMode.BattleNet);
            battleNetRequest.ShaderCachePath = Path.Combine(scenario, "XboxGames", "Call of Duty- Modern Warfare 4- Beta", "Content", "cod26", "shadercache");
            Directory.CreateDirectory(battleNetRequest.ShaderCachePath);
            string xboxMarker = Path.Combine(battleNetRequest.ShaderCachePath, "cache.bin");
            File.WriteAllText(xboxMarker, "keep");
            refused = false;
            try
            {
                ConfigEngine.Apply(battleNetRequest);
            }
            catch (InvalidOperationException)
            {
                refused = true;
            }

            Assert(refused, "MW4 Battle.net operation refuses an Xbox shader path");
            Assert(File.ReadAllText(target) == oldContents, "MW4 Battle.net wrong-path refusal leaves the player file unchanged");
            Assert(File.Exists(xboxMarker), "MW4 Battle.net wrong-path refusal leaves the Xbox shader cache unchanged");
        }

        private static void RunPathVerification(string root)
        {
            string battleNetRoot = Path.Combine(root, "path-check", "Call of Duty");
            string expectedBattleNet = Path.Combine(battleNetRoot, "_beta_", "cod26", "shadercache");
            string normalizedBattleNet = PathDiscovery.NormalizeSelectedFolder(GameProfile.Mw4, StoreMode.BattleNet, battleNetRoot);
            Assert(string.Equals(normalizedBattleNet, PathSafety.Normalize(expectedBattleNet), StringComparison.OrdinalIgnoreCase), "MW4 game root maps to the exact Battle.net beta shader path");
            Assert(PathDiscovery.NormalizeSelectedFolder(GameProfile.Mw4, StoreMode.BattleNet, Path.Combine(battleNetRoot, "Content", "cod25")) == null, "MW4 Battle.net rejects a BOPS7 shader selection");
            Assert(PathSafety.IsSafeShaderCachePath(expectedBattleNet, GameProfile.Mw4, StoreMode.BattleNet), "MW4 exact Battle.net _beta_ cod26 shader path passes validation");
            Assert(!PathSafety.IsSafeShaderCachePath(Path.Combine(battleNetRoot, "cod26", "shadercache"), GameProfile.Mw4, StoreMode.BattleNet), "MW4 Battle.net shader path without _beta_ is refused");

            string xboxGameRoot = Path.Combine(root, "path-check", "XboxGames", "Call of Duty- Modern Warfare 4- Beta");
            string expectedXbox = Path.Combine(xboxGameRoot, "Content", "cod26", "shadercache");
            string normalizedXbox = PathDiscovery.NormalizeSelectedFolder(GameProfile.Mw4, StoreMode.Xbox, xboxGameRoot);
            Assert(string.Equals(normalizedXbox, PathSafety.Normalize(expectedXbox), StringComparison.OrdinalIgnoreCase), "MW4 Xbox game root maps to the exact cod26 shader path");
            Assert(PathSafety.IsSafeShaderCachePath(expectedXbox, GameProfile.Mw4, StoreMode.Xbox), "MW4 exact Xbox cod26 shader path passes validation");
            Assert(!PathSafety.IsSafeShaderCachePath(expectedXbox, GameProfile.Mw4, StoreMode.BattleNet), "MW4 Xbox shader path is refused in Battle.net mode");
            Assert(!PathSafety.IsSafeShaderCachePath(expectedBattleNet, GameProfile.Mw4, StoreMode.Xbox), "MW4 Battle.net shader path is refused in Xbox mode");
            Assert(ProductInfo.SupportsStore(GameProfile.Mw4, StoreMode.Xbox), "MW4 supports Xbox App installs");
            Assert(ProductInfo.GetProfileName(GameProfile.Cod25) == "BOPS7", "COD25 mode is displayed as BOPS7");
            Assert(string.Equals(ProductInfo.GetBackupRoot(GameProfile.Mw4, StoreMode.Xbox), ProductInfo.GetBackupRoot(GameProfile.Mw4, StoreMode.BattleNet), StringComparison.OrdinalIgnoreCase), "MW4 platform modes use the same persistent backup root");
        }

        private static void RunPayloadVerification()
        {
            IList<PayloadFile> cod25 = PayloadProvider.LoadPayloads(GameProfile.Cod25);
            Assert(cod25.Count == 2, "Two COD25 payloads are embedded");
            Assert(cod25[0].Sha256 == PayloadProvider.ExpectedCod25PayloadSha256, "COD25 txt0 embedded hash matches");
            Assert(cod25[1].Sha256 == PayloadProvider.ExpectedCod25PayloadSha256, "COD25 txt1 embedded hash matches");

            IList<PayloadFile> mw4 = PayloadProvider.LoadPayloads(GameProfile.Mw4);
            Assert(mw4.Count == 1, "Exactly one MW4 payload is embedded");
            Assert(mw4[0].Name == ProductInfo.Mw4ConfigFile, "MW4 keeps the supplied s.1.1.bt.cod26.txt destination name");
            Assert(mw4[0].Sha256 == PayloadProvider.ExpectedMw4PayloadSha256, "MW4 supplied payload hash matches");
        }

        private static void RunLayoutVerification()
        {
            using (MainForm form = new MainForm())
            {
                form.CreateControl();
                PerformLayoutRecursively(form);
                AssertRequiredButton(form, "BOPS7");
                AssertRequiredButton(form, "MW4");
                Assert(FindButton(form, "MW4 BETA") == null && FindButton(form, "MW4 INSTALLER") == null, "Legacy Beta selector has been removed");
                AssertRequiredButton(form, "XBOX APP");
                AssertRequiredButton(form, "BATTLE.NET");
                AssertRequiredButton(form, "STEAM");
                AssertRequiredButton(form, "INSTALL MW4 CONFIG");
                AssertRequiredButton(form, "CLOSE");
                Assert(CountControls<PictureBox>(form) == 3, "Header contains one wordmark and two emblems");
                AssertButtonsInsideParents(form, "Default MW4 layout keeps every button inside its parent");

                MethodInfo switchProfile = typeof(MainForm).GetMethod("SwitchProfile", BindingFlags.Instance | BindingFlags.NonPublic);
                MethodInfo switchStore = typeof(MainForm).GetMethod("SwitchStore", BindingFlags.Instance | BindingFlags.NonPublic);
                Assert(switchProfile != null, "Layout exposes the internal installer-mode switch");
                Assert(switchStore != null, "Layout exposes the internal platform switch");
                foreach (GameProfile profile in new[] { GameProfile.Mw4Retail, GameProfile.Cod25 })
                {
                    switchProfile.Invoke(form, new object[] { profile });
                    foreach (StoreMode store in new[] { StoreMode.BattleNet, StoreMode.Xbox, StoreMode.Steam })
                    {
                        switchStore.Invoke(form, new object[] { store });
                        PerformLayoutRecursively(form);
                        AssertRequiredButton(form, profile == GameProfile.Mw4Retail ? "INSTALL MW4 CONFIG" : "INSTALL FOR " + ProductInfo.GetStoreName(store).ToUpperInvariant());
                        AssertButtonsInsideParents(form, profile + " " + store + " layout keeps every button inside its parent");
                    }
                }
                switchProfile.Invoke(form, new object[] { GameProfile.Mw4Retail });
                form.Size = form.MinimumSize;
                PerformLayoutRecursively(form);
                AssertButtonsInsideParents(form, "Minimum MW4 layout keeps every button inside its parent");
            }
        }
        private static void PerformLayoutRecursively(Control control)
        {
            control.PerformLayout();
            foreach (Control child in control.Controls)
            {
                PerformLayoutRecursively(child);
            }
        }

        private static void AssertRequiredButton(Control root, string text)
        {
            Button button = FindButton(root, text);
            Assert(button != null, "Layout contains " + text + " button");
        }

        private static Button FindButton(Control root, string text)
        {
            foreach (Control child in root.Controls)
            {
                Button button = child as Button;
                if (button != null && string.Equals(button.Text, text, StringComparison.Ordinal))
                {
                    return button;
                }

                Button nested = FindButton(child, text);
                if (nested != null)
                {
                    return nested;
                }
            }

            return null;
        }

        private static int CountControls<T>(Control root) where T : Control
        {
            int count = 0;
            foreach (Control child in root.Controls)
            {
                if (child is T)
                {
                    count++;
                }

                count += CountControls<T>(child);
            }

            return count;
        }

        private static void AssertButtonsInsideParents(Control root, string message)
        {
            foreach (Control child in root.Controls)
            {
                Button button = child as Button;
                if (button != null)
                {
                    Rectangle bounds = button.Bounds;
                    if (bounds.Left < 0 || bounds.Top < 0 || bounds.Right > button.Parent.ClientSize.Width + 1 || bounds.Bottom > button.Parent.ClientSize.Height + 1)
                    {
                        throw new InvalidOperationException(message + ": " + button.Text + " bounds=" + bounds + " parent=" + button.Parent.ClientSize);
                    }
                }

                AssertButtonsInsideParents(child, message);
            }

            if (root is Form)
            {
                Results.Add(message);
            }
        }

        private static OperationRequest CreateRequest(string scenario, GameProfile profile, StoreMode store)
        {
            OperationRequest request = new OperationRequest();
            request.Profile = profile;
            request.Store = store;
            request.PlayerRoot = Path.Combine(scenario, "User", "AppData", "Local", "Activision", "Call of Duty", profile == GameProfile.Mw4 ? "playersBeta" : "players");
            request.BackupRoot = profile == GameProfile.Mw4
                ? Path.Combine(scenario, "User", "AppData", "Local", "TaC9", "COD Config Installer", "MW4")
                : Path.Combine(scenario, "User", "AppData", "Local", "TaC9", "COD Config Installer");
            request.ShaderCachePath = store == StoreMode.Steam
                ? Path.Combine(scenario, "steamapps", "common", "Call of Duty HQ", "cod25", "shadercache")
                : profile == GameProfile.Mw4 && store == StoreMode.Xbox
                ? Path.Combine(scenario, "XboxGames", "Call of Duty- Modern Warfare 4- Beta", "Content", "cod26", "shadercache")
                : profile == GameProfile.Mw4
                ? Path.Combine(scenario, "Call of Duty", "_beta_", "cod26", "shadercache")
                : Path.Combine(scenario, "Call of Duty", "Content", "cod25", "shadercache");
            request.SkipGameProcessCheck = true;
            request.CpuDetector = delegate { return TestCpu(8); };
            return request;
        }

        private static CpuTopology TestCpu(int cores)
        {
            return new CpuTopology
            {
                Vendor = "AuthenticAMD", Name = "AMD fixture processor", PhysicalCores = cores,
                PerformanceCores = cores, EfficiencyCores = 0, L3CoreCounts = new[] { cores }
            };
        }

        internal static CpuTopology IntelWorkerFixture(bool hyperThreading)
        {
            return new CpuTopology {
                Vendor = "GenuineIntel", Name = hyperThreading ? "Intel Core i9-14900K" : "Intel Core Ultra 9 285K",
                PhysicalCores = 24, PerformanceCores = 8, EfficiencyCores = 16,
                PerformanceSmtCores = hyperThreading ? 8 : 0, L3CoreCounts = new[] { 24 }
            };
        }

        private static void RunWorkerPersonalizationVerification(string root)
        {
            GameProfile[] profiles = { GameProfile.Cod25, GameProfile.Cod25, GameProfile.Cod25, GameProfile.Mw4, GameProfile.Mw4,
                GameProfile.Cod25, GameProfile.Cod25, GameProfile.Cod25, GameProfile.Cod25, GameProfile.Cod25, GameProfile.Cod25 };
            StoreMode[] stores = { StoreMode.BattleNet, StoreMode.Xbox, StoreMode.Steam, StoreMode.BattleNet, StoreMode.Xbox,
                StoreMode.BattleNet, StoreMode.Xbox, StoreMode.Steam, StoreMode.BattleNet, StoreMode.Xbox, StoreMode.Steam };
            CpuTopology[] topologies =
            {
                TestCpu(6),
                IntelWorkerFixture(true),
                new CpuTopology { Vendor = "AuthenticAMD", Name = "AMD Ryzen 9 9950X3D", PhysicalCores = 16, PerformanceCores = 16, L3CoreCounts = new[] { 8, 8 } },
                new CpuTopology { Vendor = "AuthenticAMD", Name = "AMD Ryzen 9 9900X", PhysicalCores = 12, PerformanceCores = 12, L3CoreCounts = new[] { 6, 6 } },
                new CpuTopology { Vendor = "AuthenticAMD", Name = "AMD Ryzen 9 9950X3D", PhysicalCores = 10, PerformanceCores = 10, L3CoreCounts = new[] { 5, 5 } },
                IntelWorkerFixture(true), IntelWorkerFixture(true), IntelWorkerFixture(true),
                IntelWorkerFixture(false), IntelWorkerFixture(false), IntelWorkerFixture(false)
            };
            int[] expectedWorkers = { 5, 7, 7, 5, 4, 7, 7, 7, 4, 4, 4 };
            for (int index = 0; index < profiles.Length; index++)
            {
                string name = "personalized-" + index + "-" + profiles[index] + "-" + stores[index];
                OperationRequest request = CreateRequest(Path.Combine(root, name), profiles[index], stores[index]);
                CpuTopology cpu = topologies[index];
                int expectedWorkersForCpu = expectedWorkers[index];
                int detections = 0;
                request.CpuDetector = delegate { detections++; return cpu; };
                IList<PayloadFile> raw = PayloadProvider.LoadPayloads(request.Profile);
                Directory.CreateDirectory(request.PlayerRoot);
                foreach (PayloadFile file in raw) File.WriteAllText(Path.Combine(request.PlayerRoot, file.Name), "original-" + file.Name);
                OperationResult result = ConfigEngine.Apply(request);
                Assert(result.Success && result.WorkerSelection.WorkerCount == expectedWorkersForCpu, name + " installs the selected CPU worker count");
                Assert(result.Message.Contains(result.WorkerSelection.Summary), name + " completion contains the CPU worker summary");
                string log = File.ReadAllText(Path.Combine(request.BackupRoot, "Logs", "operations.log"));
                Assert(log.Contains("WorkerCount=" + expectedWorkersForCpu) && log.Contains("WorkerRule=" + result.WorkerSelection.Rule),
                    name + " installation log records the selected worker count and rule");
                foreach (PayloadFile file in raw)
                {
                    byte[] actual = File.ReadAllBytes(Path.Combine(request.PlayerRoot, file.Name));
                    string expected = Encoding.UTF8.GetString(file.Bytes).Replace("RendererWorkerCount@0;51989;59387 = 7", "RendererWorkerCount@0;51989;59387 = " + expectedWorkersForCpu);
                    Assert(Hashing.Sha256(actual) == Hashing.Sha256(Encoding.UTF8.GetBytes(expected)), name + " changes only the worker number in " + file.Name);
                    Assert((Hashing.Sha256(actual) == file.Sha256) == (expectedWorkersForCpu == 7), name + " verifies the personalized hash for " + file.Name);
                }
                Assert(ConfigEngine.ReadStatus(request).AllConfigsInstalled, name + " live status recognizes personalized bytes");
                Assert(detections == 1, name + " apply and verification share one CPU topology read");
                OperationRequest fresh = CreateRequest(Path.Combine(root, name), profiles[index], stores[index]);
                fresh.CpuDetector = delegate { return cpu; };
                Assert(ConfigEngine.ReadStatus(fresh).AllConfigsInstalled, name + " a new query recognizes personalized installed files");
                File.WriteAllBytes(Path.Combine(request.PlayerRoot, raw[0].Name),
                    PayloadProvider.PersonalizeWorkerCount(raw[0], expectedWorkersForCpu == 7 ? 6 : 7).Bytes);
                Assert(!ConfigEngine.ReadStatus(fresh).AllConfigsInstalled, name + " a mismatched worker count is not incorrectly reported as installed");
                fresh = CreateRequest(Path.Combine(root, name), profiles[index], stores[index]);
                int restoreDetections = 0;
                fresh.CpuDetector = delegate { restoreDetections++; throw new InvalidOperationException("CPU unavailable in restore fixture"); };
                Assert(ConfigEngine.RestoreOriginal(fresh).Success && restoreDetections == 0, name + " restores originals without detecting a CPU");
                foreach (PayloadFile file in raw)
                    Assert(File.ReadAllText(Path.Combine(fresh.PlayerRoot, file.Name)) == "original-" + file.Name, name + " restore preserves first-seen bytes for " + file.Name);
                LiveStatus unavailable = ConfigEngine.ReadStatus(fresh);
                Assert(unavailable.WorkerSelection == null && !string.IsNullOrEmpty(unavailable.CpuDetectionError) && !unavailable.AllConfigsInstalled,
                    name + " CPU failure leaves status available without guessing a worker count");
                Assert(unavailable.OriginalBackupExists, name + " CPU failure does not hide the restore option");
            }

            PayloadFile rawPayload = PayloadProvider.LoadPayloads(GameProfile.Cod25)[0];
            foreach (int count in new[] { 1, 4, 5, 7, 11, 15, 16 })
            {
                PayloadFile personalized = PayloadProvider.PersonalizeWorkerCount(rawPayload, count);
                string expected = Encoding.UTF8.GetString(rawPayload.Bytes).Replace("RendererWorkerCount@0;51989;59387 = 7", "RendererWorkerCount@0;51989;59387 = " + count);
                Assert(personalized.Sha256 == Hashing.Sha256(Encoding.UTF8.GetBytes(expected)), "Worker " + count + " changes no unrelated config bytes");
            }
            Assert(rawPayload.Sha256 == PayloadProvider.ExpectedCod25PayloadSha256 && Hashing.Sha256(rawPayload.Bytes) == rawPayload.Sha256,
                "Personalization never mutates the verified embedded payload");
            string setting = "RendererWorkerCount@0;51989;59387 = 7 // -1 to 16";
            string[] malformed =
            {
                "// no worker setting\r\n", setting + "\r\n" + setting,
                "RendererWorkerCount@0;51989;59387 = seven // -1 to 16",
                "RendererWorkerCount@0;51989;59387 = 7.5 // -1 to 16",
                "RendererWorkerCount@0;51989;59387 = 7 garbage",
                "RendererWorkerCount@0;51989;59387 = 99 // -1 to 16",
                setting + "\r\nRendererWorkerCount = bad"
            };
            for (int index = 0; index < malformed.Length; index++)
            {
                bool refused = false;
                try { PayloadProvider.PersonalizeWorkerCount(new PayloadFile("malformed", Encoding.UTF8.GetBytes(malformed[index])), 5); }
                catch (InvalidDataException) { refused = true; }
                Assert(refused, "Malformed, duplicate or missing worker setting is refused " + index);
            }
            foreach (int invalid in new[] { -1, 0, 17 })
            {
                bool refused = false;
                try { PayloadProvider.PersonalizeWorkerCount(rawPayload, invalid); }
                catch (ArgumentOutOfRangeException) { refused = true; }
                Assert(refused, "Out-of-range worker count cannot reach config bytes: " + invalid);
            }
            byte[] unusual = new UTF8Encoding(true).GetPreamble();
            byte[] content = Encoding.UTF8.GetBytes("// Caf\u00e9\r\n\t" + setting + "\r\n// Keep\n");
            byte[] combined = new byte[unusual.Length + content.Length];
            Buffer.BlockCopy(unusual, 0, combined, 0, unusual.Length);
            Buffer.BlockCopy(content, 0, combined, unusual.Length, content.Length);
            PayloadFile encoded = PayloadProvider.PersonalizeWorkerCount(new PayloadFile("encoded", combined), 15);
            byte[] expectedContent = Encoding.UTF8.GetBytes("// Caf\u00e9\r\n\t" + setting.Replace("= 7", "= 15") + "\r\n// Keep\n");
            byte[] expectedEncoded = new byte[unusual.Length + expectedContent.Length];
            Buffer.BlockCopy(unusual, 0, expectedEncoded, 0, unusual.Length);
            Buffer.BlockCopy(expectedContent, 0, expectedEncoded, unusual.Length, expectedContent.Length);
            Assert(encoded.Sha256 == Hashing.Sha256(expectedEncoded), "Personalization preserves UTF-8 BOM, non-ASCII text, whitespace and mixed line endings");

            OperationRequest failedCpu = CreateRequest(Path.Combine(root, "cpu-read-failure"), GameProfile.Cod25, StoreMode.Steam);
            failedCpu.CpuDetector = delegate { throw new InvalidOperationException("No CPU topology"); };
            Directory.CreateDirectory(failedCpu.ShaderCachePath);
            string cacheMarker = Path.Combine(failedCpu.ShaderCachePath, "keep.bin");
            File.WriteAllText(cacheMarker, "untouched");
            bool cpuRefused = false;
            try { ConfigEngine.Apply(failedCpu); }
            catch (InvalidOperationException exception) { cpuRefused = exception.Message.Contains("CPU core layout"); }
            Assert(cpuRefused, "Missing CPU topology refuses installation with a clear message");
            Assert(!Directory.Exists(failedCpu.PlayerRoot) && !Directory.Exists(failedCpu.BackupRoot) && File.ReadAllText(cacheMarker) == "untouched",
                "CPU detection failure leaves config, backup and shader cache unchanged");

            OperationRequest failWrite = CreateRequest(Path.Combine(root, "worker-second-write-failure"), GameProfile.Cod25, StoreMode.Steam);
            failWrite.CpuDetector = delegate { return TestCpu(6); };
            Directory.CreateDirectory(failWrite.PlayerRoot);
            IList<PayloadFile> pair = PayloadProvider.LoadPayloads(GameProfile.Cod25);
            foreach (PayloadFile file in pair) File.WriteAllText(Path.Combine(failWrite.PlayerRoot, file.Name), "before-" + file.Name);
            int writeCount = 0;
            bool writeRefused = false;
            try
            {
                ConfigEngine.Apply(failWrite, delegate(string target, byte[] bytes, string expectedHash)
                {
                    writeCount++;
                    if (writeCount == 2) throw new IOException("Injected second config write failure");
                    File.WriteAllBytes(target, bytes);
                });
            }
            catch (IOException) { writeRefused = true; }
            Assert(writeRefused && writeCount == 2, "Second personalized config write failure is reported");
            foreach (PayloadFile file in pair)
                Assert(File.ReadAllText(Path.Combine(failWrite.PlayerRoot, file.Name)) == "before-" + file.Name,
                    "Second config write failure restores the previous bytes for " + file.Name);
            Assert(Directory.GetFiles(failWrite.PlayerRoot, ".tac9-*.tmp").Length == 0, "Failed install rollback leaves no pending config temporary files");

            bool readbackRefused = false;
            try
            {
                ConfigEngine.Apply(failWrite, delegate(string target, byte[] bytes, string expectedHash)
                {
                    File.WriteAllText(target, "injected-corrupt-readback");
                });
            }
            catch (IOException exception) { readbackRefused = exception.Message.Contains("verification failed"); }
            Assert(readbackRefused, "Personalized readback verification rejects files with the wrong bytes");
            foreach (PayloadFile file in pair)
                Assert(File.ReadAllText(Path.Combine(failWrite.PlayerRoot, file.Name)) == "before-" + file.Name,
                    "Failed personalized readback restores the previous bytes for " + file.Name);

            RunRestoreCommandWithMissingCpu(root);
        }

        private static void RunRestoreCommandWithMissingCpu(string root)
        {
            string scenario = Path.Combine(root, "premium-restore-without-cpu");
            OperationRequest install = CreateRequest(scenario, GameProfile.Cod25, StoreMode.Steam);
            Directory.CreateDirectory(install.PlayerRoot);
            File.WriteAllText(Path.Combine(install.PlayerRoot, ProductInfo.ConfigFileZero), "first-seen-zero");
            ConfigEngine.Apply(install);
            OperationRequest restore = CreateRequest(scenario, GameProfile.Cod25, StoreMode.Steam);
            restore.CpuDetector = delegate { throw new InvalidOperationException("Fixture topology unavailable"); };
            string resultPath = Path.Combine(scenario, "result.json");
            int exitCode;
            bool handled = PremiumCommand.TryRun(new[] { "premium-action", "restore", "premium-result-file", resultPath },
                delegate(GameProfile profile) { return restore.PlayerRoot; }, delegate(string path) { },
                delegate(IDictionary<string, object> values, bool rejectInvalid) { return restore; }, out exitCode);
            Dictionary<string, object> result = (Dictionary<string, object>)new JavaScriptSerializer().DeserializeObject(File.ReadAllText(resultPath));
            Dictionary<string, object> data = (Dictionary<string, object>)result["data"];
            Assert(handled && exitCode == 0 && (bool)result["success"], "Premium restore still reports success when subsequent CPU status is unavailable");
            Assert(data["workerCount"] == null && !string.IsNullOrEmpty((string)data["cpuDetectionError"]), "Unavailable CPU status reports no invented worker count after restore");
            Assert(File.ReadAllText(Path.Combine(restore.PlayerRoot, ProductInfo.ConfigFileZero)) == "first-seen-zero" &&
                !File.Exists(Path.Combine(restore.PlayerRoot, ProductInfo.ConfigFileOne)), "Premium restore with CPU failure restores exact first-seen existence and bytes");

            bool requestBuilt = false;
            bool opened = false;
            handled = PremiumCommand.TryRun(new[] { "premium-action", "open-folder", "premium-result-file", resultPath },
                delegate(GameProfile profile) { return Path.Combine(scenario, "Activision", "Call of Duty", "playersBeta"); },
                delegate(string path) { opened = true; },
                delegate(IDictionary<string, object> values, bool rejectInvalid) { requestBuilt = true; throw new InvalidOperationException("No CPU"); }, out exitCode);
            Assert(handled && !requestBuilt && !opened, "Open-folder does not build a CPU-dependent install request even when its folder is missing");
        }

        private static void RunPremiumOpenFolderVerification(string root)
        {
            string scenario = Path.Combine(root, "open-folder");
            Directory.CreateDirectory(scenario);
            string bo7 = Path.Combine(scenario, "User With Spaces", "Activision", "Call of Duty", "players");
            string mw4 = Path.Combine(scenario, "User With Spaces", "Activision", "Call of Duty", "playersBeta");
            Directory.CreateDirectory(bo7);
            Directory.CreateDirectory(mw4);
            string sentinel = Path.Combine(bo7, ProductInfo.ConfigFileZero);
            File.WriteAllText(sentinel, "Existing user configuration must stay byte-for-byte unchanged.");
            string before = File.ReadAllText(sentinel);
            DateTime beforeWrite = File.GetLastWriteTimeUtc(sentinel);
            List<string> opened = new List<string>();
            List<GameProfile> resolved = new List<GameProfile>();
            Func<GameProfile, string> resolver = delegate(GameProfile profile)
            {
                resolved.Add(profile);
                return profile == GameProfile.Cod25 ? bo7 : mw4;
            };
            Action<string> opener = delegate(string path) { opened.Add(path); };
            string[,] selections = new string[,]
            {
                { "bops7", "battlenet" }, { "bops7", "xbox" }, { "cod25", "steam" },
                { "mw4", "battlenet" }, { "mw4", "xboxapp" }, { " BOPS7 ", " STEAM " }
            };
            for (int index = 0; index < selections.GetLength(0); index++)
            {
                bool isMw4 = selections[index, 0] == "mw4";
                Dictionary<string, object> request = new Dictionary<string, object>
                {
                    { "profile", selections[index, 0] }, { "store", selections[index, 1] },
                    { "shaderCachePath", "invalid:shader/path" }, { "playerRoot", scenario },
                    { "path", scenario }, { "backupRoot", scenario }
                };
                int previousOpens = opened.Count;
                Dictionary<string, object> result = RunFolderCommand(scenario, "valid-" + index, request, resolver, opener);
                Assert((bool)result["success"] && Convert.ToInt32(result["exitCode"]) == 0, "Open folder accepts supported selection " + index);
                Assert(opened.Count == previousOpens + 1 && opened[opened.Count - 1] == (isMw4 ? mw4 : bo7), "Open folder uses only the selected game's resolved player root " + index);
                Assert(resolved[resolved.Count - 1] == (isMw4 ? GameProfile.Mw4 : GameProfile.Cod25), "Open folder resolves the selected profile once " + index);
                Dictionary<string, object> data = (Dictionary<string, object>)result["data"];
                Assert((bool)data["opened"] && (bool)data["playerRootExists"] && (string)data["profile"] == (isMw4 ? "mw4" : "bops7"), "Open folder returns its own structured result, not installation state " + index);
                Assert(!data.ContainsKey("installed") && !data.ContainsKey("backupAvailable"), "Open folder does not claim an install or backup was performed " + index);
            }
            Assert(File.ReadAllText(sentinel) == before && File.GetLastWriteTimeUtc(sentinel) == beforeWrite, "Opening a config folder preserves the existing config bytes and write time");
            Assert(Directory.GetFiles(bo7).Length == 1 && Directory.GetFiles(mw4).Length == 0, "Opening an existing empty folder does not create config or backup files");

            int beforeRejectedOpens = opened.Count;
            int beforeRejectedResolves = resolved.Count;
            foreach (string invalid in new[] { "profile", "store", "unsupported-platform" })
            {
                Dictionary<string, object> request = new Dictionary<string, object>
                {
                    { "profile", invalid == "profile" ? "cod26-unknown" : "mw4" },
                    { "store", invalid == "store" ? "untrusted-launcher" : invalid == "unsupported-platform" ? "steam" : "xbox" }
                };
                Dictionary<string, object> result = RunFolderCommand(scenario, invalid, request, resolver, opener);
                Assert(!(bool)result["success"] && Convert.ToInt32(result["exitCode"]) == 12, "Open folder rejects invalid selection " + invalid);
            }
            Assert(opened.Count == beforeRejectedOpens && resolved.Count == beforeRejectedResolves, "Invalid selections cannot resolve or open a folder");

            Dictionary<string, object> mw4Request = new Dictionary<string, object> { { "profile", "mw4" }, { "store", "xbox" } };
            string missing = Path.Combine(scenario, "Missing User", "Activision", "Call of Duty", "playersBeta");
            Dictionary<string, object> missingResult = RunFolderCommand(scenario, "missing", mw4Request, delegate(GameProfile profile) { return missing; }, opener);
            Assert(!(bool)missingResult["success"] && ((string)missingResult["message"]).Contains("Launch MW4 Beta once"), "Missing config folder explains how the selected game creates it");
            Assert(!Directory.Exists(missing) && !Directory.Exists(Path.GetDirectoryName(missing)), "Missing config folder and parents are never created by Open Config Folder");
            Assert(opened.Count == beforeRejectedOpens, "Missing config folder never launches the opener");

            Dictionary<string, object> unsafeResult = RunFolderCommand(scenario, "unsafe", mw4Request, delegate(GameProfile profile) { return scenario; }, opener);
            Dictionary<string, object> otherGameResult = RunFolderCommand(scenario, "wrong-game", mw4Request, delegate(GameProfile profile) { return bo7; }, opener);
            Assert(!(bool)unsafeResult["success"] && !(bool)otherGameResult["success"] && opened.Count == beforeRejectedOpens, "Unexpected roots and the other game's player root are not opened");

            Dictionary<string, object> failedOpen = RunFolderCommand(scenario, "shell-failure", mw4Request, resolver, delegate(string path) { throw new InvalidOperationException("Explorer could not open this folder."); });
            Assert(!(bool)failedOpen["success"] && ((string)failedOpen["message"]).Contains("Explorer could not open"), "A folder opener failure is reported without claiming success");
            Assert(File.ReadAllText(sentinel) == before && Directory.GetFiles(mw4).Length == 0, "Failed folder operations leave all fixture config files unchanged");

            Dictionary<string, object> defaults = RunFolderCommand(scenario, "defaults", new Dictionary<string, object>(), resolver, opener);
            Dictionary<string, object> defaultsData = (Dictionary<string, object>)defaults["data"];
            Assert((string)defaultsData["profile"] == "mw4" && (string)defaultsData["store"] == "battlenet", "Open folder retains the installer's default profile and platform");
        }

        private static Dictionary<string, object> RunFolderCommand(string scenario, string name, Dictionary<string, object> request, Func<GameProfile, string> resolver, Action<string> opener)
        {
            JavaScriptSerializer serializer = new JavaScriptSerializer();
            string requestPath = Path.Combine(scenario, name + "-request.json");
            string resultPath = Path.Combine(scenario, name + "-result.json");
            string progressPath = Path.Combine(scenario, name + "-progress.txt");
            File.WriteAllText(requestPath, serializer.Serialize(request));
            int exitCode;
            bool handled = PremiumCommand.TryRun(new[]
            {
                "premium-action", "open-folder", "premium-request-file", requestPath,
                "premium-result-file", resultPath, "progress-file", progressPath
            }, resolver, opener, out exitCode);
            Assert(handled && File.Exists(resultPath), "Open folder command returns a result for " + name);
            Assert(!File.Exists(progressPath), "Open folder command emits no install progress for " + name);
            Dictionary<string, object> result = (Dictionary<string, object>)serializer.DeserializeObject(File.ReadAllText(resultPath));
            Assert(Convert.ToInt32(result["exitCode"]) == exitCode, "Open folder exit code agrees with its result for " + name);
            return result;
        }

        private static void RunPremiumCommandQueryVerification(string root)
        {
            string requestPath = Path.Combine(root, "premium-request.json");
            string resultPath = Path.Combine(root, "premium-result.json");
            string progressPath = Path.Combine(root, "premium.progress");
            File.WriteAllText(requestPath, "{\"profile\":\"mw4\",\"store\":\"battlenet\"}");

            int exitCode;
            bool handled = PremiumCommand.TryRun(new[]
            {
                "premium-action", "query",
                "premium-request-file", requestPath,
                "premium-result-file", resultPath,
                "progress-file", progressPath
            }, out exitCode);

            Assert(handled, "Premium COD query is handled without opening a form");
            Assert(exitCode == 0, "Premium COD query returns success");
            Assert(File.Exists(resultPath), "Premium COD query writes a structured result");
            string result = File.ReadAllText(resultPath);
            Assert(result.Contains("\"success\":true"), "Premium COD query reports success in JSON");
            Assert(result.Contains("\"profile\":\"mw4\""), "Premium COD query preserves the selected profile");
            Assert(result.Contains("\"store\":\"battlenet\""), "Premium COD query preserves the selected platform");
            Assert(result.Contains("\"configFileCount\":1"), "Premium MW4 query reports exactly one managed configuration file");
            Assert(result.Contains("\"name\":\"s.1.1.bt.cod26.txt\""), "Premium MW4 query reports the supplied file name");
            Assert(File.Exists(progressPath) && File.ReadAllText(progressPath).StartsWith("100|", StringComparison.Ordinal), "Premium COD query completes its in-page progress protocol");

            string staleMw4Path = Path.Combine(root, "Call of Duty", "_beta_", "cod26", "shadercache");
            string staleMw4Json = staleMw4Path.Replace("\\", "\\\\");
            File.WriteAllText(requestPath, "{\"profile\":\"bops7\",\"store\":\"battlenet\",\"shaderCachePath\":\"" + staleMw4Json + "\"}");
            handled = PremiumCommand.TryRun(new[]
            {
                "premium-action", "query",
                "premium-request-file", requestPath,
                "premium-result-file", resultPath,
                "progress-file", progressPath
            }, out exitCode);

            Assert(handled && exitCode == 0, "Premium BOPS7 selector query recovers from the previous MW4 path");
            result = File.ReadAllText(resultPath);
            Assert(result.Contains("\"success\":true"), "Premium BOPS7 selector query reports success");
            Assert(result.Contains("\"profile\":\"bops7\""), "Premium BOPS7 selector query returns the UI profile identifier");
            Assert(result.IndexOf("cod25", StringComparison.OrdinalIgnoreCase) >= 0, "Premium BOPS7 selector query returns a BOPS7 shader-cache path");
            Assert(result.IndexOf("cod26", StringComparison.OrdinalIgnoreCase) < 0, "Premium BOPS7 selector query discards the stale MW4 shader-cache path");

            File.WriteAllText(requestPath, "{\"profile\":\"bops7\",\"store\":\"battlenet\",\"shaderCachePath\":\"" + staleMw4Json + "\"}");
            handled = PremiumCommand.TryRun(new[]
            {
                "premium-action", "apply",
                "premium-request-file", requestPath,
                "premium-result-file", resultPath,
                "progress-file", progressPath
            }, out exitCode);

            Assert(handled && exitCode != 0, "Premium BOPS7 apply still refuses a stale MW4 shader-cache path");
            result = File.ReadAllText(resultPath);
            Assert(result.Contains("\"success\":false"), "Premium BOPS7 wrong-path apply reports a safe failure");
        }

        private static void AssertInstalled(string playerRoot, GameProfile profile)
        {
            string expected = PayloadProvider.GetExpectedPayloadHash(profile);
            IList<PayloadFile> payloads = PayloadProvider.LoadPayloads(profile);
            foreach (PayloadFile payload in payloads)
            {
                string installed = Hashing.Sha256File(Path.Combine(playerRoot, payload.Name));
                Assert(installed == expected, ProductInfo.GetProfileName(profile) + " installed hash matches payload for " + payload.Name);
            }
        }

        private static void Assert(bool condition, string message)
        {
            if (!condition)
            {
                throw new InvalidOperationException(message);
            }

            Results.Add(message);
        }
    }
}
