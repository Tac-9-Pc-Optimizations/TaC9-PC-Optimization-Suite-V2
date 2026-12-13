using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Runtime.InteropServices;
using System.Runtime.InteropServices.ComTypes;
using System.Security.Cryptography;
using System.Text;
using System.Threading;

namespace TaC9.PremiumSuite
{
    internal static class PremiumDesktopIcons
    {
        private static readonly object Gate = new object();
        private static string latestTheme;
        private static bool running;

        // The WebView appearance event also runs on December/January rollover. Never block UI on redirected folders.
        internal static void Queue(string runtimeRoot, string theme)
        {
            string launcher = Environment.GetEnvironmentVariable("TAC9_PACKAGE_EXE");
            if (string.IsNullOrEmpty(launcher)) return;
            lock (Gate)
            {
                if (theme == latestTheme) return;
                latestTheme = theme;
                if (running) return;
                running = true;
            }
            var thread = new Thread(delegate()
            {
                while (true)
                {
                    string choice;
                    lock (Gate) { choice = latestTheme; }
                    try
                    {
                        Sync(launcher, runtimeRoot, choice,
                            Environment.GetFolderPath(Environment.SpecialFolder.DesktopDirectory),
                            Environment.GetFolderPath(Environment.SpecialFolder.CommonDesktopDirectory),
                            Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), Notify);
                    }
                    catch (Exception) { /* Explorer artwork cannot prevent the Suite from starting. */ }
                    lock (Gate)
                    {
                        if (choice != latestTheme) continue;
                        running = false;
                        return;
                    }
                }
            });
            thread.IsBackground = true;
            thread.SetApartmentState(ApartmentState.STA);
            thread.Start();
        }

        private static bool SamePath(string a, string b)
        {
            return !string.IsNullOrWhiteSpace(a) && !string.IsNullOrWhiteSpace(b) &&
                string.Equals(Path.GetFullPath(Environment.ExpandEnvironmentVariables(a)), Path.GetFullPath(b), StringComparison.OrdinalIgnoreCase);
        }

        private static void Notify(string path)
        {
            // SHCNE_UPDATEITEM / SHCNF_PATHW + SHCNF_FLUSHNOWAIT, scoped to this file.
            SHChangeNotify(0x2000, 0x3005, path, IntPtr.Zero);
        }

        [DllImport("shell32.dll", CharSet = CharSet.Unicode, ExactSpelling = true)]
        private static extern void SHChangeNotify(int eventId, uint flags, string item1, IntPtr item2);

        internal static void Sync(string launcher, string runtimeRoot, string theme, string desktop, string commonDesktop,
                                  string localAppData, Action<string> notify)
        {
            if ((theme != "classic" && theme != "christmas") || !File.Exists(launcher) ||
                !string.Equals(Path.GetExtension(launcher), ".exe", StringComparison.OrdinalIgnoreCase)) return;
            launcher = Path.GetFullPath(launcher);
            var classic = Path.Combine(runtimeRoot, "Assets", "TaC9_Launcher_Icon.ico");
            var seasonal = Path.Combine(runtimeRoot, "PremiumUI", "assets", "christmas-emblem.ico");
            var cache = string.IsNullOrWhiteSpace(localAppData) ? null : Path.Combine(localAppData, "TaC9", "V3", "DesktopIcons");
            string copiedIcon = null;
            foreach (var folder in new[] { commonDesktop, desktop }.Where(x => !string.IsNullOrWhiteSpace(x)).Distinct(StringComparer.OrdinalIgnoreCase))
            {
                if (SamePath(Path.GetDirectoryName(launcher), folder)) notify(launcher);
                string[] links;
                try { links = Directory.GetFiles(folder, "*.lnk", SearchOption.TopDirectoryOnly); }
                catch (IOException) { continue; }
                catch (UnauthorizedAccessException) { continue; }
                bool shared = SamePath(folder, commonDesktop);
                foreach (string file in links)
                {
                    try
                    {
                        UpdateLink(file, launcher, cache, runtimeRoot, classic, delegate
                        {
                            // All users can resolve the installed launcher's embedded icon; never put another user's
                            // private LocalAppData or a disposable extracted runtime into a shared shortcut.
                            if (shared) return launcher;
                            if (copiedIcon == null && cache != null) copiedIcon = Materialize(cache, theme == "christmas" ? seasonal : classic);
                            return copiedIcon;
                        }, notify);
                    }
                    catch (Exception) { /* Unreadable, cloud-only and invalid links do not block the rest. */ }
                }
            }
        }

        private static string Digest(byte[] bytes)
        {
            using (var sha = SHA256.Create()) return BitConverter.ToString(sha.ComputeHash(bytes)).Replace("-", "").ToLowerInvariant();
        }

        private static string Materialize(string cache, string source)
        {
            byte[] image = File.ReadAllBytes(source);
            string path = Path.Combine(cache, "suite-" + Digest(image) + ".ico");
            Directory.CreateDirectory(cache);
            if (File.Exists(path)) return File.ReadAllBytes(path).SequenceEqual(image) ? path : null;
            string temporary = Path.Combine(cache, Guid.NewGuid().ToString("N") + ".tmp");
            try
            {
                using (var stream = new FileStream(temporary, FileMode.CreateNew, FileAccess.Write, FileShare.None))
                    stream.Write(image, 0, image.Length);
                try { File.Move(temporary, path); }
                catch (IOException) { if (!File.Exists(path) || !File.ReadAllBytes(path).SequenceEqual(image)) throw; }
                return path;
            }
            finally { if (File.Exists(temporary)) File.Delete(temporary); }
        }

        private static bool ManagedIcon(string icon, int index, string package, string cache, string runtimeRoot, string classic)
        {
            if (index != 0) return false;
            if (string.IsNullOrWhiteSpace(icon) || SamePath(icon, package)) return true;
            string path = Path.GetFullPath(Environment.ExpandEnvironmentVariables(icon));
            string name = Path.GetFileName(path);
            if (cache != null && SamePath(Path.GetDirectoryName(path), cache) && name.Length == 74 &&
                name.StartsWith("suite-", StringComparison.OrdinalIgnoreCase) && name.EndsWith(".ico", StringComparison.OrdinalIgnoreCase) &&
                name.Substring(6, 64).All(Uri.IsHexDigit)) return true;
            if (SamePath(path, Path.Combine(runtimeRoot, "PremiumUI", "assets", "christmas-emblem.ico"))) return true;
            var legacyNames = new[] { "TaC9_Launcher_Icon.ico", "TaC9_Opti_App.ico", "TaC9-Suite-Desktop.ico", "christmas-emblem.ico" };
            if (!legacyNames.Contains(name, StringComparer.OrdinalIgnoreCase)) return false;
            // A retained bundle may no longer exist; recognize named Suite icon resources only inside its versioned runtime.
            string runtimeHome = Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData);
            if (!string.IsNullOrEmpty(runtimeHome) &&
                path.StartsWith(Path.Combine(runtimeHome, "TaC9", "V3", "ProtectedRuntime") + Path.DirectorySeparatorChar, StringComparison.OrdinalIgnoreCase)) return true;
            if (SamePath(path, Path.Combine(runtimeRoot, "Assets", name))) return true;
            // An explicitly chosen icon outside the Suite is user-owned unless it is demonstrably our asset.
            if (new Uri(path).IsUnc || !File.Exists(path)) return false;
            var info = new FileInfo(path);
            if (info.Length > 1024 * 1024 || (info.Attributes & FileAttributes.ReparsePoint) != 0) return false;
            byte[] bytes = File.ReadAllBytes(path);
            // Original pre-honey Suite ICO also shipped as both TaC9_Launcher_Icon and TaC9_Opti_App.
            return Digest(bytes) == "7623676b660d323050d4e7e1ea0df93293bdbe5e827b9df844b5cb735e495b8b" ||
                bytes.SequenceEqual(File.ReadAllBytes(classic)) ||
                bytes.SequenceEqual(File.ReadAllBytes(Path.Combine(runtimeRoot, "PremiumUI", "assets", "christmas-emblem.ico")));
        }

        private static void UpdateLink(string file, string launcher, string cache, string runtimeRoot, string classic,
                                       Func<string> wantedIcon, Action<string> notify)
        {
            var initial = new FileInfo(file);
            if ((initial.Attributes & (FileAttributes.ReparsePoint | FileAttributes.ReadOnly | FileAttributes.Offline)) != 0 ||
                initial.Length > 1024 * 1024) return;
            var link = (IShellLinkW)new ShellLink();
            string temporary = null;
            try
            {
                var persist = (IPersistFile)link;
                persist.Load(file, 0); // STGM_READ. No Resolve, tracking prompt or target execution.
                var buffer = new StringBuilder(32768);
                link.GetPath(buffer, buffer.Capacity, IntPtr.Zero, 4);
                if (!SamePath(buffer.ToString(), launcher)) return;
                buffer.Clear();
                int index;
                link.GetIconLocation(buffer, buffer.Capacity, out index);
                string original = buffer.ToString();
                if (!ManagedIcon(original, index, launcher, cache, runtimeRoot, classic)) return;
                string expected = wantedIcon();
                if (string.IsNullOrEmpty(expected)) return;
                if (SamePath(original, expected) || (string.IsNullOrEmpty(original) && SamePath(expected, launcher)))
                {
                    if (SamePath(expected, launcher)) notify(file); // The path is stable across in-place package updates.
                    return;
                }
                link.SetIconLocation(expected, 0);
                temporary = Path.Combine(initial.DirectoryName, ".tac9-icon-" + Guid.NewGuid().ToString("N") + ".tmp");
                persist.Save(temporary, false);
                var current = new FileInfo(file);
                if (!current.Exists || current.Attributes != initial.Attributes ||
                    current.Length != initial.Length || current.LastWriteTimeUtc != initial.LastWriteTimeUtc) return;
                File.Replace(temporary, file, null);
                notify(file);
            }
            finally
            {
                Marshal.FinalReleaseComObject(link);
                if (temporary != null && File.Exists(temporary)) File.Delete(temporary);
            }
        }

        [ComImport, Guid("00021401-0000-0000-C000-000000000046")]
        private class ShellLink { }

        // Native IShellLinkW vtable order through SetIconLocation. Unused methods occupy their documented slots.
        [ComImport, InterfaceType(ComInterfaceType.InterfaceIsIUnknown), Guid("000214F9-0000-0000-C000-000000000046")]
        private interface IShellLinkW
        {
            void GetPath([Out, MarshalAs(UnmanagedType.LPWStr)] StringBuilder path, int length, IntPtr findData, uint flags);
            void GetIDList(out IntPtr list);
            void SetIDList(IntPtr list);
            void GetDescription([Out, MarshalAs(UnmanagedType.LPWStr)] StringBuilder value, int length);
            void SetDescription([MarshalAs(UnmanagedType.LPWStr)] string value);
            void GetWorkingDirectory([Out, MarshalAs(UnmanagedType.LPWStr)] StringBuilder value, int length);
            void SetWorkingDirectory([MarshalAs(UnmanagedType.LPWStr)] string value);
            void GetArguments([Out, MarshalAs(UnmanagedType.LPWStr)] StringBuilder value, int length);
            void SetArguments([MarshalAs(UnmanagedType.LPWStr)] string value);
            void GetHotkey(out short value);
            void SetHotkey(short value);
            void GetShowCmd(out int value);
            void SetShowCmd(int value);
            void GetIconLocation([Out, MarshalAs(UnmanagedType.LPWStr)] StringBuilder path, int length, out int index);
            void SetIconLocation([MarshalAs(UnmanagedType.LPWStr)] string path, int index);
        }
    }
}
