using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;

namespace TaC9.CodConfigInstaller
{
    internal static class ShaderCachePathTests
    {
        internal static void Run(Action<bool, string> assert, string root)
        {
            string fixtures = Path.Combine(root, "sc");
            Directory.CreateDirectory(fixtures);
            RunPathRecognition(assert, Path.Combine(fixtures, "recognition"));
            RunSameInstallResolution(assert, Path.Combine(fixtures, "resolution"));
            RunCorrectedCleanup(assert, Path.Combine(fixtures, "corrected-cleanup"));
            RunExistingLayoutCleanup(assert, Path.Combine(fixtures, "existing-layouts"));
            RunMissingAndEmptyCleanup(assert, Path.Combine(fixtures, "missing-empty"));
            RunLockedFileRefusal(assert, Path.Combine(fixtures, "locked-file"));
            RunJunctionRefusal(assert, Path.Combine(fixtures, "ancestor-junction"), true);
            RunJunctionRefusal(assert, Path.Combine(fixtures, "nested-junction"), false);
        }

        private static void RunPathRecognition(Action<bool, string> assert, string scenario)
        {
            string game = Path.Combine(scenario, "Call of Duty");
            string retail = Path.Combine(game, "_retail_", "cod25", "shadercache");
            string direct = Path.Combine(game, "cod25", "shadercache");
            string legacy = Path.Combine(game, "Content", "cod25", "shadercache");
            string[] accepted = { retail, direct, legacy };
            foreach (string path in accepted)
            {
                assert(PathSafety.IsSafeShaderCachePath(path, GameProfile.Cod25, StoreMode.BattleNet), "Battle.net BO7 recognizes exact cache layout " + Relative(game, path));
                assert(Same(PathDiscovery.NormalizeSelectedFolder(GameProfile.Cod25, StoreMode.BattleNet, path), path), "Battle.net BO7 accepts an exact selected cache " + Relative(game, path));
                assert(Same(PathDiscovery.NormalizeSelectedFolder(GameProfile.Cod25, StoreMode.BattleNet, Path.GetDirectoryName(path)), path), "Battle.net BO7 accepts a selected cod25 folder " + Relative(game, path));
                assert(!PathSafety.IsSafeShaderCachePath(path, GameProfile.Cod25, StoreMode.Steam), "Battle.net BO7 cache does not pass Steam validation " + Relative(game, path));
                assert(!PathSafety.IsSafeShaderCachePath(path, GameProfile.Mw4, StoreMode.BattleNet), "Battle.net BO7 cache does not pass MW4 validation " + Relative(game, path));
            }

            assert(Same(PathDiscovery.NormalizeSelectedFolder(GameProfile.Cod25, StoreMode.BattleNet, game), retail), "Battle.net BO7 game-root selection defaults to the retail layout when caches are absent");
            assert(Same(PathDiscovery.NormalizeSelectedFolder(GameProfile.Cod25, StoreMode.BattleNet, Path.Combine(game, "_retail_")), retail), "Battle.net BO7 accepts a selected retail channel folder");
            assert(Same(PathDiscovery.NormalizeSelectedFolder(GameProfile.Cod25, StoreMode.BattleNet, Path.Combine(game, "Content")), legacy), "Battle.net BO7 retains legacy Content selection");
            assert(!PathSafety.IsSafeShaderCachePath(retail, GameProfile.Cod25, StoreMode.Xbox), "Xbox rejects the Battle.net retail layout");
            assert(!PathSafety.IsSafeShaderCachePath(direct, GameProfile.Cod25, StoreMode.Xbox), "Xbox rejects the Battle.net direct layout");

            string xbox = Path.Combine(scenario, "XboxGames", "Call of Duty", "Content", "cod25", "shadercache");
            string steam = Path.Combine(scenario, "steamapps", "common", "Call of Duty HQ", "cod25", "shadercache");
            string mw4 = Path.Combine(game, "_beta_", "cod26", "shadercache");
            assert(PathSafety.IsSafeShaderCachePath(xbox, GameProfile.Cod25, StoreMode.Xbox), "BO7 Xbox exact cache layout remains supported");
            assert(!PathSafety.IsSafeShaderCachePath(xbox, GameProfile.Cod25, StoreMode.BattleNet), "Battle.net refuses a cache explicitly beneath XboxGames");
            assert(!PathSafety.IsSafeShaderCachePath(steam, GameProfile.Cod25, StoreMode.BattleNet), "Battle.net refuses the Steam cache layout");
            assert(PathSafety.IsSafeShaderCachePath(mw4, GameProfile.Mw4, StoreMode.BattleNet), "MW4 Battle.net beta cache layout remains supported");
            assert(!PathSafety.IsSafeShaderCachePath(mw4, GameProfile.Cod25, StoreMode.BattleNet), "BO7 refuses the MW4 beta cache layout");
            assert(!PathSafety.IsSafeShaderCachePath(Path.Combine(game, "cod26", "shadercache"), GameProfile.Mw4, StoreMode.BattleNet), "MW4 still refuses an unverified direct cod26 cache layout");
            assert(!PathSafety.IsSafeShaderCachePath(Path.Combine(scenario, "Other Game", "_retail_", "cod25", "shadercache"), GameProfile.Cod25, StoreMode.BattleNet), "Battle.net rejects a matching leaf beneath an unrelated game");
            assert(PathDiscovery.NormalizeSelectedFolder(GameProfile.Cod25, StoreMode.BattleNet, game + " Extra") == null, "Battle.net rejects a nearly matching game-root name");
            assert(PathDiscovery.ResolveSelectedShaderCache(GameProfile.Cod25, StoreMode.BattleNet, scenario) == null, "Cache resolution refuses a general parent directory");
        }

        private static void RunSameInstallResolution(Action<bool, string> assert, string scenario)
        {
            string game = Path.Combine(scenario, "first", "Call of Duty");
            string legacy = Path.Combine(game, "Content", "cod25", "shadercache");
            string retail = Path.Combine(game, "_retail_", "cod25", "shadercache");
            string direct = Path.Combine(game, "cod25", "shadercache");
            Directory.CreateDirectory(retail);
            assert(Same(PathDiscovery.ResolveSelectedShaderCache(GameProfile.Cod25, StoreMode.BattleNet, legacy), retail), "A missing legacy Battle.net cache resolves to the existing retail cache in the same install");
            assert(Same(PathDiscovery.NormalizeSelectedFolder(GameProfile.Cod25, StoreMode.BattleNet, legacy), retail), "Browsing a stale exact cache also resolves within the same install");
            Directory.CreateDirectory(direct);
            assert(Same(PathDiscovery.ResolveSelectedShaderCache(GameProfile.Cod25, StoreMode.BattleNet, direct), direct), "An existing explicitly selected direct cache wins over another layout");
            Directory.CreateDirectory(legacy);
            assert(Same(PathDiscovery.ResolveSelectedShaderCache(GameProfile.Cod25, StoreMode.BattleNet, legacy), legacy), "An existing explicitly selected legacy cache wins over another layout");

            string directGame = Path.Combine(scenario, "direct-only", "Call of Duty");
            string directOnly = Path.Combine(directGame, "cod25", "shadercache");
            Directory.CreateDirectory(directOnly);
            assert(Same(PathDiscovery.ResolveSelectedShaderCache(GameProfile.Cod25, StoreMode.BattleNet, Path.Combine(directGame, "Content", "cod25", "shadercache")), directOnly), "A missing legacy path resolves to the existing direct cache in the same install");
            assert(Same(PathDiscovery.NormalizeSelectedFolder(GameProfile.Cod25, StoreMode.BattleNet, directGame), directOnly), "Selecting a game root detects its existing direct cache");

            string missingGame = Path.Combine(scenario, "empty-install", "Call of Duty");
            string missing = Path.Combine(missingGame, "_retail_", "cod25", "shadercache");
            Directory.CreateDirectory(missingGame);
            assert(Same(PathDiscovery.ResolveSelectedShaderCache(GameProfile.Cod25, StoreMode.BattleNet, missing), missing), "An absent cache does not switch to a populated separate installation");
            string mw4 = Path.Combine(game, "_beta_", "cod26", "shadercache");
            assert(Same(PathDiscovery.ResolveSelectedShaderCache(GameProfile.Mw4, StoreMode.BattleNet, mw4), mw4), "A missing MW4 cache does not resolve to BO7 caches in the same installation");
        }

        private static void RunCorrectedCleanup(Action<bool, string> assert, string scenario)
        {
            OperationRequest request = Request(scenario);
            string game = Path.Combine(scenario, "Call of Duty");
            request.ShaderCachePath = Path.Combine(game, "Content", "cod25", "shadercache");
            string actual = Path.Combine(game, "_retail_", "cod25", "shadercache");
            string nested = Path.Combine(actual, "nested");
            Directory.CreateDirectory(nested);
            File.WriteAllBytes(Path.Combine(actual, "cache-a.bin"), new byte[23]);
            string readOnlyFile = Path.Combine(nested, "cache-b.bin");
            File.WriteAllBytes(readOnlyFile, new byte[37]);
            File.SetAttributes(readOnlyFile, FileAttributes.ReadOnly);
            File.SetAttributes(nested, FileAttributes.ReadOnly);
            string gameFile = Marker(Path.Combine(game, "cod.exe"), "game executable fixture");
            string sibling = Marker(Path.Combine(game, "_retail_", "cod25", "keep.bin"), "game content fixture");
            string mw4 = Marker(Path.Combine(game, "_beta_", "cod26", "shadercache", "keep.bin"), "other profile cache");

            OperationResult result = ConfigEngine.Apply(request);
            assert(result.Success && Same(request.ShaderCachePath, actual), "Apply repairs the request to the existing Battle.net cache in the same install");
            assert(!Directory.Exists(actual), "Apply removes the corrected cache directory including nested read-only files");
            assert(result.ClearedShaderFiles == 2 && result.ClearedShaderBytes == 60, "Corrected cleanup reports the actual removed file and byte counts");
            assert(result.ShaderCacheRemoved && Contains(result.Message, "shader-cache folder was removed"), "Existing cache cleanup explicitly reports folder removal");
            assert(File.ReadAllText(gameFile) == "game executable fixture" && File.ReadAllText(sibling) == "game content fixture", "Corrected cleanup preserves game files outside the exact shader cache");
            assert(File.ReadAllText(mw4) == "other profile cache", "Corrected BO7 cleanup preserves the MW4 shader cache");
        }

        private static void RunExistingLayoutCleanup(Action<bool, string> assert, string scenario)
        {
            string[] containers = { "direct", "Content" };
            foreach (string container in containers)
            {
                OperationRequest request = Request(Path.Combine(scenario, container));
                string game = Path.Combine(scenario, container, "Call of Duty");
                request.ShaderCachePath = container == "direct"
                    ? Path.Combine(game, "cod25", "shadercache")
                    : Path.Combine(game, "Content", "cod25", "shadercache");
                Marker(Path.Combine(request.ShaderCachePath, "cache.bin"), "cache");
                string alternate = Marker(Path.Combine(game, "_retail_", "cod25", "shadercache", "keep.bin"), "unselected cache");
                OperationResult result = ConfigEngine.Apply(request);
                assert(result.Success && !Directory.Exists(request.ShaderCachePath), "Apply removes an explicitly selected existing Battle.net " + container + " cache");
                assert(File.ReadAllText(alternate) == "unselected cache", "Apply preserves the unselected retail cache when " + container + " was explicitly selected");
            }
        }

        private static void RunMissingAndEmptyCleanup(Action<bool, string> assert, string scenario)
        {
            OperationRequest request = Request(Path.Combine(scenario, "selected"));
            string missing = request.ShaderCachePath;
            string other = Marker(Path.Combine(scenario, "other", "Call of Duty", "_retail_", "cod25", "shadercache", "keep.bin"), "other install");
            OperationResult absent = ConfigEngine.Apply(request);
            assert(absent.Success && Same(request.ShaderCachePath, missing), "Applying with an absent cache preserves the selected installation path");
            assert(Contains(absent.Message, "No shader-cache folder was found") && !Contains(absent.Message, "shader-cache folder was removed"), "Absent cache succeeds with an honest not-found cleanup message");
            assert(!absent.ShaderCacheRemoved && absent.ClearedShaderFiles == 0 && absent.ClearedShaderBytes == 0, "Absent cache reports no folder removal and zero removed files and bytes");
            assert(File.ReadAllText(other) == "other install", "Absent-cache installation does not clear a different installation");

            Directory.CreateDirectory(request.ShaderCachePath);
            OperationResult empty = ConfigEngine.Apply(request);
            assert(empty.Success && !Directory.Exists(request.ShaderCachePath), "An existing empty shader-cache directory is removed");
            assert(empty.ShaderCacheRemoved && empty.ClearedShaderFiles == 0 && empty.ClearedShaderBytes == 0 && Contains(empty.Message, "shader-cache folder was removed"), "An empty existing cache reports folder removal despite zero files");
            OperationResult repeated = ConfigEngine.Apply(request);
            assert(repeated.Success && Same(request.ShaderCachePath, missing) && Contains(repeated.Message, "No shader-cache folder was found"), "Reapplying after cleanup keeps the selected path and reports the cache absence");
            assert(File.ReadAllText(other) == "other install", "Reapplying after cleanup still preserves another installation's cache");
        }

        private static void RunLockedFileRefusal(Action<bool, string> assert, string scenario)
        {
            OperationRequest request = Request(scenario);
            string lockedFile = Marker(Path.Combine(request.ShaderCachePath, "locked.bin"), "locked shader fixture");
            IList<PayloadFile> payloads = PayloadProvider.LoadPayloads(GameProfile.Cod25);
            foreach (PayloadFile payload in payloads) Marker(Path.Combine(request.PlayerRoot, payload.Name), "original " + payload.Name);
            bool refused = false;
            OperationResult result = null;
            using (FileStream held = new FileStream(lockedFile, FileMode.Open, FileAccess.ReadWrite, FileShare.None))
            {
                try { result = ConfigEngine.Apply(request); }
                catch (IOException) { refused = true; }
                catch (UnauthorizedAccessException) { refused = true; }
            }
            assert(refused && result == null, "A locked shader file fails cleanup instead of returning a successful install");
            assert(File.ReadAllText(lockedFile) == "locked shader fixture", "Locked-file refusal leaves the locked cache file intact");
            foreach (PayloadFile payload in payloads)
                assert(File.ReadAllText(Path.Combine(request.PlayerRoot, payload.Name)) == "original " + payload.Name, "Locked-file refusal leaves config unchanged: " + payload.Name);
        }

        private static void RunJunctionRefusal(Action<bool, string> assert, string scenario, bool ancestor)
        {
            OperationRequest request = Request(scenario);
            string target = Path.Combine(scenario, "junction-target");
            string link = ancestor ? Path.Combine(scenario, "Call of Duty", "_retail_") : Path.Combine(request.ShaderCachePath, "linked-child");
            string protectedFile = ancestor
                ? Marker(Path.Combine(target, "cod25", "shadercache", "keep.bin"), "junction target cache")
                : Marker(Path.Combine(target, "keep.bin"), "junction target cache");
            Directory.CreateDirectory(Path.GetDirectoryName(link));
            AssertFixturePath(scenario, link);
            AssertFixturePath(scenario, target);
            CreateJunction(link, target);
            try
            {
                assert((File.GetAttributes(link) & FileAttributes.ReparsePoint) != 0, "Junction fixture was created for " + (ancestor ? "ancestor" : "nested cache") + " protection");
                bool refused = false;
                try { ConfigEngine.Apply(request); }
                catch (IOException) { refused = true; }
                assert(refused, "Shader cleanup refuses a junction in the " + (ancestor ? "cache ancestor chain" : "cache contents"));
                assert(File.ReadAllText(protectedFile) == "junction target cache", "Junction refusal preserves the " + (ancestor ? "ancestor" : "nested") + " link target");
            }
            finally
            {
                // Remove only the fixture link before the harness cleans its own temporary tree.
                AssertFixturePath(scenario, link);
                if (Directory.Exists(link) && (File.GetAttributes(link) & FileAttributes.ReparsePoint) != 0)
                    Directory.Delete(link, false);
            }
        }

        private static void CreateJunction(string link, string target)
        {
            string command = "$ErrorActionPreference = 'Stop'; New-Item -ItemType Junction -Path '" + link.Replace("'", "''") + "' -Target '" + target.Replace("'", "''") + "' | Out-Null";
            ProcessStartInfo start = new ProcessStartInfo("powershell.exe", "-NoProfile -NonInteractive -EncodedCommand " + Convert.ToBase64String(System.Text.Encoding.Unicode.GetBytes(command)));
            start.UseShellExecute = false;
            start.CreateNoWindow = true;
            start.WindowStyle = ProcessWindowStyle.Hidden;
            start.RedirectStandardError = true;
            using (Process process = Process.Start(start))
            {
                string error = process.StandardError.ReadToEnd();
                process.WaitForExit();
                if (process.ExitCode != 0) throw new IOException("Could not create the temporary junction fixture: " + error);
            }
        }

        private static void AssertFixturePath(string scenario, string path)
        {
            string prefix = Path.GetFullPath(scenario).TrimEnd(Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar) + Path.DirectorySeparatorChar;
            if (!Path.GetFullPath(path).StartsWith(prefix, StringComparison.OrdinalIgnoreCase))
                throw new InvalidOperationException("Shader test path escaped its fixture directory.");
        }

        private static OperationRequest Request(string scenario)
        {
            return new OperationRequest
            {
                Profile = GameProfile.Cod25,
                Store = StoreMode.BattleNet,
                PlayerRoot = Path.Combine(scenario, "Activision", "Call of Duty", "players"),
                BackupRoot = Path.Combine(scenario, "TaC9", "COD Config Installer"),
                ShaderCachePath = Path.Combine(scenario, "Call of Duty", "_retail_", "cod25", "shadercache"),
                SkipGameProcessCheck = true,
                CpuDetector = delegate
                {
                    return new CpuTopology
                    {
                        Vendor = "AuthenticAMD", Name = "AMD fixture processor", PhysicalCores = 8,
                        PerformanceCores = 8, EfficiencyCores = 0, L3CoreCounts = new[] { 8 }
                    };
                }
            };
        }

        private static string Marker(string path, string contents)
        {
            Directory.CreateDirectory(Path.GetDirectoryName(path));
            File.WriteAllText(path, contents);
            return path;
        }

        private static bool Same(string actual, string expected)
        {
            return actual != null && string.Equals(PathSafety.Normalize(actual), PathSafety.Normalize(expected), StringComparison.OrdinalIgnoreCase);
        }

        private static bool Contains(string text, string value)
        {
            return text != null && text.IndexOf(value, StringComparison.OrdinalIgnoreCase) >= 0;
        }

        private static string Relative(string game, string path)
        {
            return path.Substring(game.Length + 1);
        }
    }
}
