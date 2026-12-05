using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Security.Principal;
using System.Text;

namespace TaC9.CodConfigInstaller
{
    internal enum InstalledState
    {
        Missing,
        Different,
        Installed,
        Unavailable
    }

    internal sealed class LiveStatus
    {
        public IList<ConfigFileStatus> ConfigFiles { get; set; }
        public InstalledState ConfigZero { get; set; }
        public InstalledState ConfigOne { get; set; }
        public bool PlayerRootExists { get; set; }
        public bool ShaderCacheExists { get; set; }
        public int ShaderFileCount { get; set; }
        public long ShaderBytes { get; set; }
        public bool OriginalBackupExists { get; set; }
        public CpuWorkerSelection WorkerSelection { get; set; }
        public string CpuDetectionError { get; set; }

        public bool AllConfigsInstalled
        {
            get
            {
                if (ConfigFiles == null || ConfigFiles.Count == 0) return false;
                foreach (ConfigFileStatus file in ConfigFiles)
                {
                    if (file.State != InstalledState.Installed) return false;
                }
                return true;
            }
        }
    }

    internal sealed class ConfigFileStatus
    {
        public string Name { get; set; }
        public InstalledState State { get; set; }
    }

    internal sealed class OperationRequest
    {
        public GameProfile Profile { get; set; }
        public StoreMode Store { get; set; }
        public string PlayerRoot { get; set; }
        public string BackupRoot { get; set; }
        public string ShaderCachePath { get; set; }
        public bool SkipGameProcessCheck { get; set; }
        internal Func<CpuTopology> CpuDetector { get; set; }
        internal CpuWorkerSelection WorkerSelection { get; set; }
        internal bool CpuDetectionAttempted { get; set; }
        internal string CpuDetectionError { get; set; }
    }

    internal sealed class OperationResult
    {
        public bool Success { get; set; }
        public string Message { get; set; }
        public string HistoryBackupPath { get; set; }
        public int ClearedShaderFiles { get; set; }
        public long ClearedShaderBytes { get; set; }
        public bool ShaderCacheRemoved { get; set; }
        public CpuWorkerSelection WorkerSelection { get; set; }
    }

    internal static class ConfigEngine
    {
        public static LiveStatus ReadStatus(OperationRequest request)
        {
            ValidateRequest(request);
            IList<PayloadFile> payloads = PayloadProvider.LoadPayloads(request.Profile);
            LiveStatus status = new LiveStatus();
            try
            {
                status.WorkerSelection = ResolveWorkers(request);
                payloads = PayloadProvider.PersonalizePayloads(payloads, status.WorkerSelection.WorkerCount);
            }
            catch (InvalidOperationException exception)
            {
                status.CpuDetectionError = exception.Message;
            }
            if (request.Profile == GameProfile.Mw4Retail && File.Exists(Path.Combine(request.PlayerRoot, ProductInfo.Mw4RetailConfigFile)))
                payloads = PreserveRetailHardware(request, payloads);
            status.PlayerRootExists = Directory.Exists(request.PlayerRoot);
            status.ConfigFiles = new List<ConfigFileStatus>();
            foreach (PayloadFile payload in payloads)
            {
                status.ConfigFiles.Add(new ConfigFileStatus
                {
                    Name = payload.Name,
                    State = ReadFileState(Path.Combine(request.PlayerRoot, payload.Name),
                        status.WorkerSelection == null ? null : payload.Sha256)
                });
            }
            status.ConfigZero = status.ConfigFiles.Count > 0 ? status.ConfigFiles[0].State : InstalledState.Unavailable;
            status.ConfigOne = status.ConfigFiles.Count > 1 ? status.ConfigFiles[1].State : InstalledState.Unavailable;
            status.ShaderCacheExists = ProductInfo.SupportsShaderCleanup(request.Profile) && Directory.Exists(request.ShaderCachePath);

            if (status.ShaderCacheExists)
            {
                int shaderFileCount;
                long shaderBytes;
                if (request.Profile == GameProfile.Mw4Retail)
                    CountDirectoryWithoutLinks(request.ShaderCachePath, out shaderFileCount, out shaderBytes);
                else CountDirectory(request.ShaderCachePath, out shaderFileCount, out shaderBytes);
                status.ShaderFileCount = shaderFileCount;
                status.ShaderBytes = shaderBytes;
            }

            status.OriginalBackupExists = File.Exists(Path.Combine(request.BackupRoot, "Backups", "Original", ".complete"));
            return status;
        }

        public static OperationResult Apply(OperationRequest request)
        {
            return Apply(request, WriteAtomically);
        }

        internal static IList<PayloadFile> PrepareInstall(OperationRequest request)
        {
            ValidateRequest(request);
            EnsureGameClosed(request);
            IList<PayloadFile> verified = PayloadProvider.LoadPayloads(request.Profile);
            IList<PayloadFile> personalized = PayloadProvider.PersonalizePayloads(verified, ResolveWorkers(request).WorkerCount);
            return request.Profile == GameProfile.Mw4Retail ? PreserveRetailHardware(request, personalized) : personalized;
        }

        private static IList<PayloadFile> PreserveRetailHardware(OperationRequest request, IList<PayloadFile> payloads)
        {
            string destination = Path.Combine(request.PlayerRoot, ProductInfo.Mw4RetailConfigFile);
            if (!File.Exists(destination))
                throw new InvalidOperationException("Launch MW4 once and close the game before installing its configuration. The existing s.1.0.cod26.txt file is required to preserve this PC's display and hardware settings.");
            if (new FileInfo(destination).Length > 4 * 1024 * 1024)
                throw new InvalidDataException("The existing MW4 configuration exceeds the supported size.");
            byte[] existing = File.ReadAllBytes(destination);
            List<PayloadFile> preserved = new List<PayloadFile>();
            foreach (PayloadFile payload in payloads) preserved.Add(PayloadProvider.PreserveMw4RetailHardware(payload, existing));
            return preserved;
        }

        private static CpuWorkerSelection ResolveWorkers(OperationRequest request)
        {
            if (!request.CpuDetectionAttempted)
            {
                request.CpuDetectionAttempted = true;
                try
                {
                    CpuTopology topology = (request.CpuDetector ?? new Func<CpuTopology>(CpuTopologyDetector.Detect))();
                    request.WorkerSelection = CpuWorkerPolicy.Select(topology);
                }
                catch (Exception exception)
                {
                    request.CpuDetectionError = "The CPU core layout could not be read. Click Refresh to try again. " + exception.Message;
                }
            }
            if (request.WorkerSelection == null)
                throw new InvalidOperationException(request.CpuDetectionError ?? "The CPU core layout could not be read. Click Refresh to try again.");
            return request.WorkerSelection;
        }

        internal static OperationResult Apply(OperationRequest request, Action<string, byte[], string> writeFile)
        {
            IList<PayloadFile> payloads = PrepareInstall(request);

            Directory.CreateDirectory(request.PlayerRoot);
            Directory.CreateDirectory(request.BackupRoot);
            EnsureOriginalSnapshot(request, payloads);
            string history = CreateSnapshot(request, payloads, "History");

            int cacheFiles = 0;
            long cacheBytes = 0;
            bool cacheRemoved = ProductInfo.SupportsShaderCleanup(request.Profile) && !string.IsNullOrWhiteSpace(request.ShaderCachePath) &&
                ClearShaderCache(request.ShaderCachePath, request.Profile, request.Store, out cacheFiles, out cacheBytes);

            try
            {
                foreach (PayloadFile payload in payloads)
                {
                    writeFile(Path.Combine(request.PlayerRoot, payload.Name), payload.Bytes, payload.Sha256);
                }

                foreach (PayloadFile payload in payloads)
                {
                    string installedHash = Hashing.Sha256File(Path.Combine(request.PlayerRoot, payload.Name));
                    if (!string.Equals(installedHash, payload.Sha256, StringComparison.OrdinalIgnoreCase))
                    {
                        throw new IOException("Installed file verification failed for " + payload.Name + ".");
                    }
                }
            }
            catch
            {
                RestoreSnapshot(history, request.PlayerRoot, payloads);
                Log(request.BackupRoot, "INSTALL FAILED - Config files were rolled back. Shader cache may already be clear.");
                throw;
            }

            OperationResult result = new OperationResult();
            result.Success = true;
            result.ShaderCacheRemoved = cacheRemoved;
            result.Message = ProductInfo.GetProfileName(request.Profile) + " TaC9 configuration installed. " +
                (request.Profile == GameProfile.Mw4Retail ? "This PC's display and hardware settings were preserved. " : string.Empty) +
                (cacheRemoved ? "The shader-cache folder was removed: " + request.ShaderCachePath + ". " :
                    request.Profile == GameProfile.Mw4Retail ? GetShaderCleanupSkipReason(request) + " " :
                    "No shader-cache folder was found at: " + request.ShaderCachePath + ". ") + request.WorkerSelection.Summary;
            result.WorkerSelection = request.WorkerSelection;
            result.HistoryBackupPath = history;
            result.ClearedShaderFiles = cacheFiles;
            result.ClearedShaderBytes = cacheBytes;
            Log(request.BackupRoot, string.Format(CultureInfo.InvariantCulture,
                "INSTALL OK - Profile={0}; Store={1}; CacheFiles={2}; CacheBytes={3}; Backup={4}; WorkerCount={5}; WorkerRule={6}; CacheRemoved={7}; CachePath={8}",
                ProductInfo.GetProfileName(request.Profile), ProductInfo.GetStoreName(request.Store), cacheFiles, cacheBytes, history,
                request.WorkerSelection.WorkerCount, request.WorkerSelection.Rule, cacheRemoved, request.ShaderCachePath));
            return result;
        }

        public static OperationResult RestoreOriginal(OperationRequest request)
        {
            ValidateRequest(request);
            EnsureGameClosed(request);
            IList<PayloadFile> payloads = PayloadProvider.LoadPayloads(request.Profile);
            string original = Path.Combine(request.BackupRoot, "Backups", "Original");

            if (!File.Exists(Path.Combine(original, ".complete")))
            {
                throw new InvalidOperationException("No first-seen backup is available yet.");
            }

            Directory.CreateDirectory(request.PlayerRoot);
            string history = CreateSnapshot(request, payloads, "BeforeRestore");

            try
            {
                RestoreSnapshot(original, request.PlayerRoot, payloads);
            }
            catch
            {
                RestoreSnapshot(history, request.PlayerRoot, payloads);
                Log(request.BackupRoot, "RESTORE FAILED - Pre-restore state was reapplied.");
                throw;
            }

            OperationResult result = new OperationResult();
            result.Success = true;
            result.Message = ProductInfo.GetProfileName(request.Profile) + " first-seen player configuration restored.";
            result.HistoryBackupPath = history;
            Log(request.BackupRoot, "RESTORE OK - First-seen player configuration restored.");
            return result;
        }

        private static InstalledState ReadFileState(string path, string expectedHash)
        {
            try
            {
                if (!File.Exists(path))
                {
                    return InstalledState.Missing;
                }

                if (expectedHash == null) return InstalledState.Unavailable;
                return string.Equals(Hashing.Sha256File(path), expectedHash, StringComparison.OrdinalIgnoreCase)
                    ? InstalledState.Installed
                    : InstalledState.Different;
            }
            catch
            {
                return InstalledState.Unavailable;
            }
        }

        private static void ValidateRequest(OperationRequest request)
        {
            if (request == null)
            {
                throw new ArgumentNullException("request");
            }

            if (!ProductInfo.SupportsStore(request.Profile, request.Store))
                throw new InvalidOperationException("The selected COD game profile or platform is not supported.");

            if (!PathSafety.IsSafePlayerRoot(request.PlayerRoot, request.Profile))
            {
                throw new InvalidOperationException("The player configuration path did not pass validation.");
            }

            if (!PathSafety.IsSafeBackupRoot(request.BackupRoot, request.Profile))
            {
                throw new InvalidOperationException("The TaC9 backup path did not pass validation.");
            }

            if (request.Profile == GameProfile.Mw4Retail)
            {
                ValidateNoLinkedPath(Path.Combine(request.PlayerRoot, ProductInfo.Mw4RetailConfigFile));
                ValidateNoLinkedPath(request.BackupRoot);
                if (string.IsNullOrWhiteSpace(request.ShaderCachePath))
                {
                    request.ShaderCachePath = string.Empty;
                    return;
                }
            }

            if (!PathSafety.IsSafeShaderCachePath(request.ShaderCachePath, request.Profile, request.Store))
            {
                throw new InvalidOperationException("The shader-cache path did not pass validation.");
            }
            request.ShaderCachePath = PathDiscovery.ResolveSelectedShaderCache(request.Profile, request.Store, request.ShaderCachePath);
            if (request.Profile == GameProfile.Mw4Retail) ValidateNoLinkedPath(request.ShaderCachePath);
        }

        internal static string GetShaderCleanupSkipReason(OperationRequest request)
        {
            if (request.Profile != GameProfile.Mw4Retail) return string.Empty;
            if (string.IsNullOrWhiteSpace(request.ShaderCachePath) || !Directory.Exists(Path.GetDirectoryName(request.ShaderCachePath)))
                return "Shader cache cleanup skipped: no verified " + ProductInfo.GetStoreName(request.Store) + " MW4 installation was found. The player configuration can still be installed.";
            if (!Directory.Exists(request.ShaderCachePath))
                return "Shader cache cleanup skipped: no cache folder is present at the verified location. It may not have been created yet or may already have been cleared.";
            return string.Empty;
        }

        private static void ValidateNoLinkedPath(string path)
        {
            string current = PathSafety.Normalize(path);
            while (!string.IsNullOrEmpty(current))
            {
                try
                {
                    if ((File.GetAttributes(current) & FileAttributes.ReparsePoint) != 0)
                        throw new IOException("The MW4 configuration, backup, or shader-cache path contains a link or junction and was not changed.");
                }
                catch (DirectoryNotFoundException) { }
                catch (FileNotFoundException) { }
                current = Path.GetDirectoryName(current);
            }
        }

        private static void EnsureGameClosed(OperationRequest request)
        {
            if (request.SkipGameProcessCheck)
            {
                return;
            }

            string processName;
            if (GameProcessGuard.IsCallOfDutyRunning(out processName))
            {
                throw new InvalidOperationException("Close Call of Duty before continuing. Running process: " + processName);
            }
        }

        private static void EnsureOriginalSnapshot(OperationRequest request, IList<PayloadFile> payloads)
        {
            string backups = Path.Combine(request.BackupRoot, "Backups");
            string original = Path.Combine(backups, "Original");
            string complete = Path.Combine(original, ".complete");
            Directory.CreateDirectory(backups);

            if (File.Exists(complete))
            {
                return;
            }

            if (Directory.Exists(original))
            {
                string incomplete = Path.Combine(backups, "Original.incomplete-" + DateTime.Now.ToString("yyyyMMdd-HHmmss-fff", CultureInfo.InvariantCulture));
                Directory.Move(original, incomplete);
            }

            string pending = Path.Combine(backups, "Original.pending-" + Guid.NewGuid().ToString("N"));
            SnapshotTo(pending, request.PlayerRoot, payloads);
            File.WriteAllText(Path.Combine(pending, ".complete"), DateTimeOffset.Now.ToString("O", CultureInfo.InvariantCulture), new UTF8Encoding(false));
            Directory.Move(pending, original);
        }

        private static string CreateSnapshot(OperationRequest request, IList<PayloadFile> payloads, string group)
        {
            string directory = Path.Combine(
                request.BackupRoot,
                "Backups",
                group,
                DateTime.Now.ToString("yyyyMMdd-HHmmss-fff", CultureInfo.InvariantCulture) + "-" + Guid.NewGuid().ToString("N").Substring(0, 6));
            SnapshotTo(directory, request.PlayerRoot, payloads);
            File.WriteAllText(Path.Combine(directory, ".complete"), DateTimeOffset.Now.ToString("O", CultureInfo.InvariantCulture), new UTF8Encoding(false));
            return directory;
        }

        private static void SnapshotTo(string snapshotRoot, string playerRoot, IList<PayloadFile> payloads)
        {
            Directory.CreateDirectory(snapshotRoot);
            foreach (PayloadFile payload in payloads)
            {
                string source = Path.Combine(playerRoot, payload.Name);
                string destination = Path.Combine(snapshotRoot, payload.Name);
                string missing = destination + ".missing";

                if (File.Exists(source))
                {
                    File.Copy(source, destination, true);
                }
                else
                {
                    File.WriteAllText(missing, "File was not present.", new UTF8Encoding(false));
                }
            }
        }

        private static void RestoreSnapshot(string snapshotRoot, string playerRoot, IList<PayloadFile> payloads)
        {
            foreach (PayloadFile payload in payloads)
            {
                string saved = Path.Combine(snapshotRoot, payload.Name);
                string missing = saved + ".missing";
                string target = Path.Combine(playerRoot, payload.Name);

                if (File.Exists(saved))
                {
                    byte[] bytes = File.ReadAllBytes(saved);
                    WriteAtomically(target, bytes, Hashing.Sha256(bytes));
                }
                else if (File.Exists(missing))
                {
                    if (File.Exists(target))
                    {
                        File.SetAttributes(target, FileAttributes.Normal);
                        File.Delete(target);
                    }
                }
                else
                {
                    throw new InvalidDataException("Backup snapshot is incomplete for " + payload.Name + ".");
                }
            }
        }

        private static void WriteAtomically(string targetPath, byte[] bytes, string expectedHash)
        {
            string directory = Path.GetDirectoryName(targetPath);
            Directory.CreateDirectory(directory);
            string temporary = Path.Combine(directory, ".tac9-" + Guid.NewGuid().ToString("N") + ".tmp");

            try
            {
                using (FileStream stream = new FileStream(temporary, FileMode.CreateNew, FileAccess.Write, FileShare.None))
                {
                    stream.Write(bytes, 0, bytes.Length);
                    stream.Flush(true);
                }

                if (!string.Equals(Hashing.Sha256File(temporary), expectedHash, StringComparison.OrdinalIgnoreCase))
                {
                    throw new IOException("Temporary file verification failed for " + Path.GetFileName(targetPath) + ".");
                }

                if (File.Exists(targetPath))
                {
                    File.SetAttributes(targetPath, FileAttributes.Normal);
                    try
                    {
                        File.Replace(temporary, targetPath, null, true);
                    }
                    catch (PlatformNotSupportedException)
                    {
                        File.Delete(targetPath);
                        File.Move(temporary, targetPath);
                    }
                    catch (IOException)
                    {
                        File.Delete(targetPath);
                        File.Move(temporary, targetPath);
                    }
                }
                else
                {
                    File.Move(temporary, targetPath);
                }

                if (!string.Equals(Hashing.Sha256File(targetPath), expectedHash, StringComparison.OrdinalIgnoreCase))
                {
                    throw new IOException("Final file verification failed for " + Path.GetFileName(targetPath) + ".");
                }
            }
            finally
            {
                if (File.Exists(temporary))
                {
                    File.Delete(temporary);
                }
            }
        }

        private static bool ClearShaderCache(string path, GameProfile profile, StoreMode store, out int fileCount, out long totalBytes)
        {
            fileCount = 0;
            totalBytes = 0;

            if (!PathSafety.IsSafeShaderCachePath(path, profile, store))
            {
                throw new InvalidOperationException("Refusing to clear an unrecognized shader-cache path.");
            }

            string normalized = PathSafety.Normalize(path);
            // Validate every ancestor before recursive deletion; a normal-looking
            // child of a junction must not let cleanup escape the selected tree.
            for (DirectoryInfo current = new DirectoryInfo(normalized); current != null; current = current.Parent)
            {
                try
                {
                    if ((File.GetAttributes(current.FullName) & FileAttributes.ReparsePoint) != 0)
                        throw new IOException("The shader-cache path contains a link or junction and was not changed.");
                }
                catch (DirectoryNotFoundException) { }
                catch (FileNotFoundException) { }
            }

            FileAttributes attributes;
            try { attributes = File.GetAttributes(normalized); }
            catch (DirectoryNotFoundException) { return false; }
            catch (FileNotFoundException) { return false; }
            if ((attributes & FileAttributes.Directory) == 0)
                throw new IOException("The selected shader-cache path is not a folder.");

            DirectoryInfo root = new DirectoryInfo(normalized);

            InspectAndNormalizeDirectory(root, ref fileCount, ref totalBytes);
            Directory.Delete(root.FullName, true);
            if (Directory.Exists(root.FullName)) throw new IOException("The shader-cache folder is still present after cleanup.");
            return true;
        }

        private static void InspectAndNormalizeDirectory(DirectoryInfo directory, ref int fileCount, ref long totalBytes)
        {
            foreach (FileInfo file in directory.GetFiles())
            {
                if ((file.Attributes & FileAttributes.ReparsePoint) != 0)
                {
                    throw new IOException("A linked item was found inside the shader cache and nothing was deleted.");
                }

                fileCount++;
                totalBytes += file.Length;
                file.Attributes = FileAttributes.Normal;
            }

            foreach (DirectoryInfo child in directory.GetDirectories())
            {
                if ((child.Attributes & FileAttributes.ReparsePoint) != 0)
                {
                    throw new IOException("A linked folder was found inside the shader cache and nothing was deleted.");
                }

                InspectAndNormalizeDirectory(child, ref fileCount, ref totalBytes);
                child.Attributes = FileAttributes.Normal;
            }

            directory.Attributes = FileAttributes.Normal;
        }

        private static void CountDirectory(string path, out int fileCount, out long totalBytes)
        {
            fileCount = 0;
            totalBytes = 0;
            try
            {
                foreach (string file in Directory.EnumerateFiles(path, "*", SearchOption.AllDirectories))
                {
                    FileInfo item = new FileInfo(file);
                    fileCount++;
                    totalBytes += item.Length;
                }
            }
            catch
            {
                fileCount = -1;
                totalBytes = -1;
            }
        }

        private static void CountDirectoryWithoutLinks(string path, out int fileCount, out long totalBytes)
        {
            fileCount = 0;
            totalBytes = 0;
            Stack<DirectoryInfo> pending = new Stack<DirectoryInfo>();
            pending.Push(new DirectoryInfo(path));
            while (pending.Count > 0)
            {
                DirectoryInfo directory = pending.Pop();
                if ((directory.Attributes & FileAttributes.ReparsePoint) != 0)
                    throw new IOException("The MW4 shader cache contains a link or junction and was not changed.");
                foreach (FileInfo file in directory.GetFiles())
                {
                    if ((file.Attributes & FileAttributes.ReparsePoint) != 0)
                        throw new IOException("The MW4 shader cache contains a linked file and was not changed.");
                    fileCount++;
                    totalBytes += file.Length;
                }
                foreach (DirectoryInfo child in directory.GetDirectories()) pending.Push(child);
            }
        }

        private static void Log(string backupRoot, string message)
        {
            try
            {
                string logDirectory = Path.Combine(backupRoot, "Logs");
                Directory.CreateDirectory(logDirectory);
                string line = DateTimeOffset.Now.ToString("O", CultureInfo.InvariantCulture) + " | " + message + Environment.NewLine;
                File.AppendAllText(Path.Combine(logDirectory, "operations.log"), line, new UTF8Encoding(false));
            }
            catch
            {
            }
        }
    }

    internal static class ElevationSupport
    {
        public static bool IsAdministrator()
        {
            try
            {
                WindowsIdentity identity = WindowsIdentity.GetCurrent();
                WindowsPrincipal principal = new WindowsPrincipal(identity);
                return principal.IsInRole(WindowsBuiltInRole.Administrator);
            }
            catch
            {
                return false;
            }
        }

        public static OperationResult RunElevated(OperationRequest request, bool restore)
        {
            string resultPath = Path.Combine(Path.GetTempPath(), "TaC9-COD-result-" + Guid.NewGuid().ToString("N") + ".txt");
            string arguments = string.Join(" ", new string[]
            {
                restore ? "--elevated-restore" : "--elevated-apply",
                Encode(request.PlayerRoot),
                Encode(request.BackupRoot),
                "\"" + Encode(request.ShaderCachePath) + "\"",
                request.Store.ToString(),
                request.Profile.ToString(),
                Encode(resultPath)
            });

            ProcessStartInfo startInfo = new ProcessStartInfo();
            startInfo.FileName = System.Windows.Forms.Application.ExecutablePath;
            startInfo.Arguments = arguments;
            startInfo.UseShellExecute = true;
            startInfo.Verb = "runas";
            startInfo.WorkingDirectory = Path.GetDirectoryName(System.Windows.Forms.Application.ExecutablePath);

            try
            {
                using (Process process = Process.Start(startInfo))
                {
                    process.WaitForExit();
                }

                if (!File.Exists(resultPath))
                {
                    throw new InvalidOperationException("The elevated operation did not return a result.");
                }

                return ReadResult(resultPath);
            }
            finally
            {
                try
                {
                    if (File.Exists(resultPath))
                    {
                        File.Delete(resultPath);
                    }
                }
                catch
                {
                }
            }
        }

        public static int RunElevatedChild(string[] args, bool restore)
        {
            if (args.Length != 7)
            {
                return 20;
            }

            string resultPath = Decode(args[6]);
            OperationRequest request = new OperationRequest();
            request.PlayerRoot = Decode(args[1]);
            request.BackupRoot = Decode(args[2]);
            request.ShaderCachePath = Decode(args[3]);
            request.Store = (StoreMode)Enum.Parse(typeof(StoreMode), args[4], true);
            request.Profile = (GameProfile)Enum.Parse(typeof(GameProfile), args[5], true);
            request.SkipGameProcessCheck = false;

            try
            {
                if (!IsAdministrator())
                {
                    throw new UnauthorizedAccessException("Administrator approval was not granted.");
                }

                OperationResult result = restore ? ConfigEngine.RestoreOriginal(request) : ConfigEngine.Apply(request);
                WriteResult(resultPath, result);
                return 0;
            }
            catch (Exception exception)
            {
                OperationResult failure = new OperationResult();
                failure.Success = false;
                failure.Message = exception.Message;
                WriteResult(resultPath, failure);
                return 21;
            }
        }

        private static void WriteResult(string path, OperationResult result)
        {
            StringBuilder builder = new StringBuilder();
            builder.AppendLine("Success=" + result.Success.ToString(CultureInfo.InvariantCulture));
            builder.AppendLine("Message=" + Encode(result.Message ?? string.Empty));
            builder.AppendLine("History=" + Encode(result.HistoryBackupPath ?? string.Empty));
            builder.AppendLine("CacheFiles=" + result.ClearedShaderFiles.ToString(CultureInfo.InvariantCulture));
            builder.AppendLine("CacheBytes=" + result.ClearedShaderBytes.ToString(CultureInfo.InvariantCulture));
            builder.AppendLine("CacheRemoved=" + result.ShaderCacheRemoved.ToString(CultureInfo.InvariantCulture));
            File.WriteAllText(path, builder.ToString(), new UTF8Encoding(false));
        }

        private static OperationResult ReadResult(string path)
        {
            Dictionary<string, string> values = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
            foreach (string line in File.ReadAllLines(path))
            {
                int separator = line.IndexOf('=');
                if (separator > 0)
                {
                    values[line.Substring(0, separator)] = line.Substring(separator + 1);
                }
            }

            OperationResult result = new OperationResult();
            result.Success = values.ContainsKey("Success") && bool.Parse(values["Success"]);
            result.Message = values.ContainsKey("Message") ? Decode(values["Message"]) : "No result message was returned.";
            result.HistoryBackupPath = values.ContainsKey("History") ? Decode(values["History"]) : null;
            result.ClearedShaderFiles = values.ContainsKey("CacheFiles") ? int.Parse(values["CacheFiles"], CultureInfo.InvariantCulture) : 0;
            result.ClearedShaderBytes = values.ContainsKey("CacheBytes") ? long.Parse(values["CacheBytes"], CultureInfo.InvariantCulture) : 0;
            result.ShaderCacheRemoved = values.ContainsKey("CacheRemoved") && bool.Parse(values["CacheRemoved"]);
            return result;
        }

        private static string Encode(string value)
        {
            return Convert.ToBase64String(Encoding.UTF8.GetBytes(value ?? string.Empty));
        }

        private static string Decode(string value)
        {
            return Encoding.UTF8.GetString(Convert.FromBase64String(value));
        }
    }
}
