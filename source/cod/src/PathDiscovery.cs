using Microsoft.Win32;
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Text.RegularExpressions;

namespace TaC9.CodConfigInstaller
{
    internal static class PathSafety
    {
        public static bool IsSafePlayerRoot(string path, GameProfile profile)
        {
            if (!Enum.IsDefined(typeof(GameProfile), profile)) return false;
            if (string.IsNullOrWhiteSpace(path) || !Path.IsPathRooted(path))
            {
                return false;
            }

            string normalized = Normalize(path);
            string suffix = Path.Combine(
                "Activision",
                "Call of Duty",
                profile == GameProfile.Mw4 ? "playersBeta" : "players");
            return normalized.EndsWith(Path.DirectorySeparatorChar + suffix, StringComparison.OrdinalIgnoreCase);
        }

        public static bool IsSafeBackupRoot(string path, GameProfile profile)
        {
            if (!Enum.IsDefined(typeof(GameProfile), profile)) return false;
            if (string.IsNullOrWhiteSpace(path) || !Path.IsPathRooted(path))
            {
                return false;
            }

            string suffix = profile == GameProfile.Mw4Retail
                ? Path.Combine("TaC9", "COD Config Installer", "MW4-Retail")
                : profile == GameProfile.Mw4
                ? Path.Combine("TaC9", "COD Config Installer", "MW4")
                : Path.Combine("TaC9", "COD Config Installer");
            string normalized = Normalize(path);
            return normalized.EndsWith(Path.DirectorySeparatorChar + suffix, StringComparison.OrdinalIgnoreCase);
        }

        public static bool IsSafeShaderCachePath(string path, GameProfile profile, StoreMode store)
        {
            if (!ProductInfo.SupportsShaderCleanup(profile) || !ProductInfo.SupportsStore(profile, store)) return false;
            if (string.IsNullOrWhiteSpace(path) || !Path.IsPathRooted(path))
            {
                return false;
            }

            try
            {
                DirectoryInfo shader = new DirectoryInfo(Path.GetFullPath(path));
                DirectoryInfo version = shader.Parent;
                DirectoryInfo container = version == null ? null : version.Parent;
                DirectoryInfo game = container == null ? null : container.Parent;

                if (profile == GameProfile.Mw4Retail)
                {
                    if (!NameEquals(shader, "shadercache") || !NameEquals(version, "cod26")) return false;
                    if (store == StoreMode.Steam)
                        return container != null && PathDiscovery.IsRecognizedSteamGameRoot(container.FullName);
                    if (store == StoreMode.Xbox)
                        return NameEquals(container, "Content") && NameEquals(game, "Call of Duty");
                    return NameEquals(container, "_retail_") && NameEquals(game, "Call of Duty");
                }

                if (store == StoreMode.Steam)
                {
                    return profile == GameProfile.Cod25 && NameEquals(shader, "shadercache") &&
                           NameEquals(version, "cod25") && NameEquals(container, "Call of Duty HQ") &&
                           NameEquals(game, "common") && NameEquals(game.Parent, "steamapps");
                }

                if (profile == GameProfile.Mw4)
                {
                    if (store == StoreMode.Xbox)
                    {
                        return NameEquals(shader, "shadercache") &&
                               NameEquals(version, "cod26") &&
                               NameEquals(container, "Content") &&
                               NameEquals(game, "Call of Duty- Modern Warfare 4- Beta");
                    }

                    return NameEquals(shader, "shadercache") &&
                           NameEquals(version, "cod26") &&
                           NameEquals(container, "_beta_") &&
                           NameEquals(game, "Call of Duty");
                }

                if (store == StoreMode.BattleNet && NameEquals(shader, "shadercache") &&
                    NameEquals(version, "cod25"))
                {
                    return (NameEquals(container, "_retail_") && NameEquals(game, "Call of Duty")) ||
                           NameEquals(container, "Call of Duty") ||
                           (NameEquals(container, "Content") && NameEquals(game, "Call of Duty") &&
                            !NameEquals(game.Parent, "XboxGames"));
                }

                return NameEquals(shader, "shadercache") &&
                       NameEquals(version, "cod25") &&
                       NameEquals(container, "Content") &&
                       NameEquals(game, "Call of Duty");
            }
            catch
            {
                return false;
            }
        }

        private static bool NameEquals(DirectoryInfo directory, string expected)
        {
            return directory != null && string.Equals(directory.Name, expected, StringComparison.OrdinalIgnoreCase);
        }

        public static string Normalize(string path)
        {
            return Path.GetFullPath(path).TrimEnd(Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar);
        }
    }

    internal static class PathDiscovery
    {
        public static IList<string> FindShaderCaches(GameProfile profile, StoreMode mode)
        {
            List<string> candidates = new List<string>();
            if (!ProductInfo.SupportsStore(profile, mode) || !ProductInfo.SupportsShaderCleanup(profile))
            {
                return candidates;
            }

            if (mode == StoreMode.Xbox)
            {
                foreach (DriveInfo drive in GetFixedDrives())
                {
                    AddIfExisting(candidates, GetXboxShaderPath(drive.RootDirectory.FullName, profile), profile, mode);
                }

                return candidates;
            }

            if (mode == StoreMode.Steam)
            {
                if (profile == GameProfile.Mw4Retail)
                    return FindSteamShaderCaches(profile, GetSteamLibraryRoots());
                AddIfExisting(candidates, GetSteamShaderPath(), profile, mode);
                foreach (DriveInfo drive in GetFixedDrives())
                {
                    AddIfExisting(candidates, Path.Combine(drive.RootDirectory.FullName, "SteamLibrary", "steamapps", "common", "Call of Duty HQ", "cod25", "shadercache"), profile, mode);
                }
                return candidates;
            }

            AddBattleNetRegistryCandidates(candidates, profile);

            string programFilesX86 = Environment.GetFolderPath(Environment.SpecialFolder.ProgramFilesX86);
            string programFiles = Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles);
            AddIfExisting(candidates, GetBattleNetShaderPath(programFilesX86, profile), profile, mode);
            AddIfExisting(candidates, GetBattleNetShaderPath(programFiles, profile), profile, mode);

            foreach (DriveInfo drive in GetFixedDrives())
            {
                string root = drive.RootDirectory.FullName;
                AddIfExisting(candidates, GetBattleNetShaderPath(Path.Combine(root, "Program Files (x86)"), profile), profile, mode);
                AddIfExisting(candidates, GetBattleNetShaderPath(Path.Combine(root, "Program Files"), profile), profile, mode);
                AddIfExisting(candidates, GetBattleNetShaderPath(Path.Combine(root, "Games"), profile), profile, mode);
                AddIfExisting(candidates, GetBattleNetShaderPath(Path.Combine(root, "Battle.net"), profile), profile, mode);
                AddIfExisting(candidates, GetBattleNetProfileShaderPath(Path.Combine(root, "Call of Duty"), profile), profile, mode);
            }

            return candidates;
        }

        public static string GetDefaultShaderCache(GameProfile profile, StoreMode mode)
        {
            if (!ProductInfo.SupportsStore(profile, mode) || !ProductInfo.SupportsShaderCleanup(profile)) return null;
            IList<string> detected = FindShaderCaches(profile, mode);
            if (detected.Count > 0)
            {
                return detected[0];
            }

            // Retail config installation is independent of cache discovery. Never invent an installation.
            if (profile == GameProfile.Mw4Retail) return null;

            if (mode == StoreMode.Xbox)
            {
                return GetXboxShaderPath(Path.GetPathRoot(Environment.SystemDirectory), profile);
            }

            return mode == StoreMode.Steam ? GetSteamShaderPath() : GetBattleNetShaderPath(Environment.GetFolderPath(Environment.SpecialFolder.ProgramFilesX86), profile);
        }

        public static string NormalizeSelectedFolder(GameProfile profile, StoreMode store, string selectedPath)
        {
            if (!ProductInfo.SupportsShaderCleanup(profile)) return null;
            if (string.IsNullOrWhiteSpace(selectedPath))
            {
                return null;
            }

            DirectoryInfo selected = new DirectoryInfo(Path.GetFullPath(selectedPath));
            string candidate;

            if (string.Equals(selected.Name, "shadercache", StringComparison.OrdinalIgnoreCase))
            {
                candidate = selected.FullName;
            }
            else if (profile == GameProfile.Mw4Retail)
            {
                if (string.Equals(selected.Name, "cod26", StringComparison.OrdinalIgnoreCase))
                    candidate = Path.Combine(selected.FullName, "shadercache");
                else if (store == StoreMode.Steam && IsRecognizedSteamGameRoot(selected.FullName))
                    candidate = Path.Combine(selected.FullName, "cod26", "shadercache");
                else if ((store == StoreMode.Xbox && string.Equals(selected.Name, "Content", StringComparison.OrdinalIgnoreCase)) ||
                    (store == StoreMode.BattleNet && string.Equals(selected.Name, "_retail_", StringComparison.OrdinalIgnoreCase)))
                    candidate = Path.Combine(selected.FullName, "cod26", "shadercache");
                else if (string.Equals(selected.Name, "Call of Duty", StringComparison.OrdinalIgnoreCase) && store != StoreMode.Steam)
                    candidate = Path.Combine(selected.FullName, store == StoreMode.Xbox ? "Content" : "_retail_", "cod26", "shadercache");
                else return null;
            }
            else if (profile == GameProfile.Mw4)
            {
                if (string.Equals(selected.Name, "cod26", StringComparison.OrdinalIgnoreCase))
                {
                    candidate = Path.Combine(selected.FullName, "shadercache");
                }
                else if (store == StoreMode.Xbox && string.Equals(selected.Name, "Content", StringComparison.OrdinalIgnoreCase))
                {
                    candidate = Path.Combine(selected.FullName, "cod26", "shadercache");
                }
                else if (store == StoreMode.Xbox && string.Equals(selected.Name, "Call of Duty- Modern Warfare 4- Beta", StringComparison.OrdinalIgnoreCase))
                {
                    candidate = GetMw4XboxShaderPath(selected.FullName);
                }
                else if (store == StoreMode.BattleNet && string.Equals(selected.Name, "_beta_", StringComparison.OrdinalIgnoreCase))
                {
                    candidate = Path.Combine(selected.FullName, "cod26", "shadercache");
                }
                else if (store == StoreMode.BattleNet && string.Equals(selected.Name, "Call of Duty", StringComparison.OrdinalIgnoreCase))
                {
                    candidate = GetBattleNetProfileShaderPath(selected.FullName, profile);
                }
                else
                {
                    return null;
                }
            }
            else if (store == StoreMode.Steam && string.Equals(selected.Name, "Call of Duty HQ", StringComparison.OrdinalIgnoreCase))
            {
                candidate = Path.Combine(selected.FullName, "cod25", "shadercache");
            }
            else if (string.Equals(selected.Name, "cod25", StringComparison.OrdinalIgnoreCase))
            {
                candidate = Path.Combine(selected.FullName, "shadercache");
            }
            else if (string.Equals(selected.Name, "Content", StringComparison.OrdinalIgnoreCase) ||
                     (store == StoreMode.BattleNet && string.Equals(selected.Name, "_retail_", StringComparison.OrdinalIgnoreCase)))
            {
                candidate = Path.Combine(selected.FullName, "cod25", "shadercache");
            }
            else if (string.Equals(selected.Name, "Call of Duty", StringComparison.OrdinalIgnoreCase))
            {
                candidate = store == StoreMode.Xbox
                    ? Path.Combine(selected.FullName, "Content", "cod25", "shadercache")
                    : GetBattleNetProfileShaderPath(selected.FullName, profile);
            }
            else
            {
                return null;
            }

            return ResolveSelectedShaderCache(profile, store, candidate);
        }

        // A cleared cache is normally absent. Only repair an old path within the
        // same install; never jump to another drive or installation after cleanup.
        public static string ResolveSelectedShaderCache(GameProfile profile, StoreMode store, string path)
        {
            if (!PathSafety.IsSafeShaderCachePath(path, profile, store)) return null;
            string normalized = PathSafety.Normalize(path);
            if (profile != GameProfile.Cod25 || store != StoreMode.BattleNet || Directory.Exists(normalized))
                return normalized;
            string gameRoot = GetGameRoot(normalized, profile, store);
            string[] variants = {
                Path.Combine(gameRoot, "_retail_", "cod25", "shadercache"),
                Path.Combine(gameRoot, "cod25", "shadercache"),
                Path.Combine(gameRoot, "Content", "cod25", "shadercache")
            };
            foreach (string candidate in variants)
            {
                if (Directory.Exists(candidate) && PathSafety.IsSafeShaderCachePath(candidate, profile, store))
                    return PathSafety.Normalize(candidate);
            }
            return normalized;
        }

        public static string GetGameRoot(string shaderPath, GameProfile profile, StoreMode store)
        {
            if (!PathSafety.IsSafeShaderCachePath(shaderPath, profile, store)) return null;
            DirectoryInfo container = new DirectoryInfo(shaderPath).Parent.Parent;
            return (store == StoreMode.Steam ||
                (store == StoreMode.BattleNet && profile == GameProfile.Cod25 &&
                 string.Equals(container.Name, "Call of Duty", StringComparison.OrdinalIgnoreCase)))
                ? container.FullName : container.Parent.FullName;
        }

        private static string GetSteamShaderPath()
        {
            string steam = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ProgramFilesX86), "Steam");
            try
            {
                using (RegistryKey key = Registry.CurrentUser.OpenSubKey(@"Software\Valve\Steam"))
                {
                    string installed = key == null ? null : key.GetValue("SteamPath") as string;
                    if (!string.IsNullOrWhiteSpace(installed) && Path.IsPathRooted(installed)) steam = installed;
                }
            }
            catch (System.Security.SecurityException) { }
            return Path.Combine(steam, "steamapps", "common", "Call of Duty HQ", "cod25", "shadercache");
        }

        private static IList<string> GetSteamLibraryRoots()
        {
            List<string> roots = new List<string>();
            List<string> installs = new List<string>();
            AddUniquePath(installs, Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ProgramFilesX86), "Steam"));
            try
            {
                using (RegistryKey key = Registry.CurrentUser.OpenSubKey(@"Software\Valve\Steam"))
                    AddUniquePath(installs, key == null ? null : key.GetValue("SteamPath") as string);
                using (RegistryKey key = Registry.LocalMachine.OpenSubKey(@"SOFTWARE\WOW6432Node\Valve\Steam"))
                    AddUniquePath(installs, key == null ? null : key.GetValue("InstallPath") as string);
                using (RegistryKey key = Registry.LocalMachine.OpenSubKey(@"SOFTWARE\Valve\Steam"))
                    AddUniquePath(installs, key == null ? null : key.GetValue("InstallPath") as string);
            }
            catch (System.Security.SecurityException) { }
            catch (UnauthorizedAccessException) { }
            foreach (string install in installs)
                foreach (string library in ReadSteamLibraryRoots(install)) AddUniquePath(roots, library);
            return roots;
        }

        // This accepts an explicit Steam root so tests can use isolated metadata fixtures.
        internal static IList<string> ReadSteamLibraryRoots(string steamRoot)
        {
            List<string> roots = new List<string>();
            AddUniquePath(roots, steamRoot);
            if (string.IsNullOrWhiteSpace(steamRoot) || !Path.IsPathRooted(steamRoot)) return roots;
            foreach (string relative in new[] { Path.Combine("steamapps", "libraryfolders.vdf"), Path.Combine("config", "libraryfolders.vdf") })
            {
                try
                {
                    string file = Path.Combine(steamRoot, relative);
                    if (!File.Exists(file) || new FileInfo(file).Length > 1024 * 1024) continue;
                    string metadata = File.ReadAllText(file);
                    foreach (Match entry in Regex.Matches(metadata, "\"(?:path|[0-9]+)\"\\s+\"(?<path>(?:\\\\.|[^\"\\\\])*)\""))
                        AddUniquePath(roots, UnescapeVdf(entry.Groups["path"].Value));
                }
                catch (IOException) { }
                catch (UnauthorizedAccessException) { }
                catch (System.Security.SecurityException) { }
            }
            return roots;
        }

        internal static IList<string> FindSteamShaderCaches(GameProfile profile, IEnumerable<string> libraryRoots)
        {
            List<string> candidates = new List<string>();
            if (profile != GameProfile.Mw4Retail || libraryRoots == null) return candidates;
            foreach (string library in libraryRoots)
            {
                if (string.IsNullOrWhiteSpace(library) || !Path.IsPathRooted(library)) continue;
                foreach (string gameRoot in ReadSteamCallOfDutyRoots(library))
                    AddIfExisting(candidates, Path.Combine(gameRoot, "cod26", "shadercache"), profile, StoreMode.Steam);
            }
            return candidates;
        }

        internal static bool IsRecognizedSteamGameRoot(string gameRoot)
        {
            if (string.IsNullOrWhiteSpace(gameRoot) || !Path.IsPathRooted(gameRoot)) return false;
            DirectoryInfo game = new DirectoryInfo(Path.GetFullPath(gameRoot));
            DirectoryInfo common = game.Parent;
            DirectoryInfo apps = common == null ? null : common.Parent;
            if (common == null || apps == null || apps.Parent == null ||
                !string.Equals(common.Name, "common", StringComparison.OrdinalIgnoreCase) ||
                !string.Equals(apps.Name, "steamapps", StringComparison.OrdinalIgnoreCase)) return false;
            if (string.Equals(game.Name, "Call of Duty HQ", StringComparison.OrdinalIgnoreCase)) return true;
            foreach (string installed in ReadSteamCallOfDutyRoots(apps.Parent.FullName))
                if (string.Equals(PathSafety.Normalize(installed), PathSafety.Normalize(game.FullName), StringComparison.OrdinalIgnoreCase)) return true;
            return false;
        }

        private static IList<string> ReadSteamCallOfDutyRoots(string library)
        {
            List<string> roots = new List<string>();
            try
            {
                string apps = Path.Combine(library, "steamapps");
                if (!Directory.Exists(apps)) return roots;
                foreach (string file in Directory.GetFiles(apps, "appmanifest_*.acf", SearchOption.TopDirectoryOnly))
                {
                    try
                    {
                        if (new FileInfo(file).Length > 1024 * 1024) continue;
                        string metadata = File.ReadAllText(file);
                        string name = VdfValue(metadata, "name");
                        string directory = VdfValue(metadata, "installdir");
                        if (string.IsNullOrWhiteSpace(name) || name.IndexOf("Call of Duty", StringComparison.OrdinalIgnoreCase) < 0 ||
                            name.IndexOf("beta", StringComparison.OrdinalIgnoreCase) >= 0 || string.IsNullOrWhiteSpace(directory) ||
                            directory.IndexOf("beta", StringComparison.OrdinalIgnoreCase) >= 0 || directory == "." || directory == ".." ||
                            directory.IndexOfAny(Path.GetInvalidFileNameChars()) >= 0 || directory.IndexOfAny(new[] { '\\', '/' }) >= 0) continue;
                        AddUniquePath(roots, Path.Combine(apps, "common", directory));
                    }
                    catch (IOException) { }
                    catch (UnauthorizedAccessException) { }
                }
            }
            catch (IOException) { }
            catch (UnauthorizedAccessException) { }
            catch (System.Security.SecurityException) { }
            return roots;
        }

        private static string VdfValue(string text, string key)
        {
            MatchCollection entries = Regex.Matches(text, "\"" + Regex.Escape(key) + "\"\\s+\"(?<value>(?:\\\\.|[^\"\\\\])*)\"", RegexOptions.IgnoreCase);
            return entries.Count == 1 ? UnescapeVdf(entries[0].Groups["value"].Value) : null;
        }

        private static string UnescapeVdf(string value)
        {
            return value.Replace("\\\\", "\\").Replace("\\\"", "\"");
        }

        private static void AddUniquePath(List<string> paths, string path)
        {
            try
            {
                if (string.IsNullOrWhiteSpace(path) || !Path.IsPathRooted(path)) return;
                string normalized = PathSafety.Normalize(path);
                if (!paths.Exists(delegate(string item) { return string.Equals(item, normalized, StringComparison.OrdinalIgnoreCase); }))
                    paths.Add(normalized);
            }
            catch (ArgumentException) { }
            catch (NotSupportedException) { }
            catch (IOException) { }
        }

        private static string GetBattleNetShaderPath(string parent, GameProfile profile)
        {
            return GetBattleNetProfileShaderPath(Path.Combine(parent, "Call of Duty"), profile);
        }

        private static string GetBattleNetProfileShaderPath(string gameRoot, GameProfile profile)
        {
            return profile == GameProfile.Mw4
                ? Path.Combine(gameRoot, "_beta_", "cod26", "shadercache")
                : Path.Combine(gameRoot, "_retail_", profile == GameProfile.Mw4Retail ? "cod26" : "cod25", "shadercache");
        }

        private static string GetXboxShaderPath(string driveRoot, GameProfile profile)
        {
            return profile == GameProfile.Mw4
                ? GetMw4XboxShaderPath(Path.Combine(driveRoot, "XboxGames", "Call of Duty- Modern Warfare 4- Beta"))
                : Path.Combine(driveRoot, "XboxGames", "Call of Duty", "Content", profile == GameProfile.Mw4Retail ? "cod26" : "cod25", "shadercache");
        }

        private static string GetMw4XboxShaderPath(string gameRoot)
        {
            return Path.Combine(gameRoot, "Content", "cod26", "shadercache");
        }

        private static IEnumerable<DriveInfo> GetFixedDrives()
        {
            List<DriveInfo> fixedDrives = new List<DriveInfo>();
            foreach (DriveInfo drive in DriveInfo.GetDrives())
            {
                try
                {
                    if (drive.IsReady && drive.DriveType == DriveType.Fixed)
                    {
                        fixedDrives.Add(drive);
                    }
                }
                catch
                {
                }
            }

            return fixedDrives;
        }

        private static void AddBattleNetRegistryCandidates(List<string> candidates, GameProfile profile)
        {
            RegistryHive[] hives = new RegistryHive[] { RegistryHive.LocalMachine, RegistryHive.CurrentUser };
            RegistryView[] views = new RegistryView[] { RegistryView.Registry32, RegistryView.Registry64 };

            foreach (RegistryHive hive in hives)
            {
                foreach (RegistryView view in views)
                {
                    try
                    {
                        using (RegistryKey baseKey = RegistryKey.OpenBaseKey(hive, view))
                        using (RegistryKey uninstall = baseKey.OpenSubKey(@"SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall"))
                        {
                            if (uninstall == null)
                            {
                                continue;
                            }

                            foreach (string subKeyName in uninstall.GetSubKeyNames())
                            {
                                using (RegistryKey product = uninstall.OpenSubKey(subKeyName))
                                {
                                    if (product == null)
                                    {
                                        continue;
                                    }

                                    string displayName = product.GetValue("DisplayName") as string;
                                    string installLocation = product.GetValue("InstallLocation") as string;
                                    if (!string.IsNullOrWhiteSpace(displayName) &&
                                        displayName.IndexOf("Call of Duty", StringComparison.OrdinalIgnoreCase) >= 0 &&
                                        !string.IsNullOrWhiteSpace(installLocation))
                                    {
                                        AddIfExisting(candidates, NormalizeInstallLocation(installLocation, profile), profile, StoreMode.BattleNet);
                                    }
                                }
                            }
                        }
                    }
                    catch
                    {
                    }
                }
            }
        }

        private static string NormalizeInstallLocation(string installLocation, GameProfile profile)
        {
            string trimmed = installLocation.Trim().Trim('"').TrimEnd(Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar);
            if (!Path.IsPathRooted(trimmed)) return null;
            return NormalizeSelectedFolder(profile, StoreMode.BattleNet, trimmed);
        }

        private static void AddIfExisting(List<string> candidates, string path, GameProfile profile, StoreMode store)
        {
            try
            {
                path = ResolveSelectedShaderCache(profile, store, path);
                if (!string.IsNullOrWhiteSpace(path) &&
                    (profile == GameProfile.Mw4Retail ? Directory.Exists(Path.GetDirectoryName(path)) : Directory.Exists(path)) &&
                    PathSafety.IsSafeShaderCachePath(path, profile, store))
                {
                    string normalized = PathSafety.Normalize(path);
                    if (!candidates.Exists(delegate(string item) { return string.Equals(item, normalized, StringComparison.OrdinalIgnoreCase); }))
                    {
                        candidates.Add(normalized);
                    }
                }
            }
            catch
            {
            }
        }
    }

    internal static class GameProcessGuard
    {
        public static bool IsCallOfDutyRunning(out string processName)
        {
            processName = null;
            foreach (Process process in Process.GetProcesses())
            {
                try
                {
                    string name = process.ProcessName;
                    string lower = name.ToLowerInvariant();
                    bool isGame = lower == "cod" ||
                                  lower == "callofduty" ||
                                  (lower.StartsWith("cod2") && lower.EndsWith("-cod")) ||
                                  lower.StartsWith("sp-cod") ||
                                  lower.StartsWith("mp-cod");

                    if (isGame)
                    {
                        processName = name;
                        return true;
                    }
                }
                catch
                {
                }
                finally
                {
                    process.Dispose();
                }
            }

            return false;
        }
    }
}
