using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.IO.Compression;
using System.Security.Cryptography;
using System.Text;

internal static class TaC9PackageIntegrity
{
    internal const string ManifestFileName = ".tac9-integrity.v1";
    internal const string SignatureFileName = ".tac9-integrity.v1.sig";

    private const string ManifestHeader = "TAC9-INTEGRITY-V1";
    private const string ExpectedProduct = "TaC9 PC Optimization Suite V2";
    private const string ExpectedIssuer = "TaC-_-9s PC Optimizations";
    private const string AppUpdaterDirectory = @"Apps\AppUpdater\";
    private static readonly string[] AppUpdaterRequiredFiles = {
        "TaC9 App Updater Engine.exe",
        "TaC9 App Updater Engine.exe.config",
        "PremiumAppUpdater.ps1",
        "PremiumAppUpdaterWorker.ps1",
        @"Microsoft.WinGet.Client\tac9-engine-manifest.json",
        @"Microsoft.WinGet.Client\Microsoft.WinGet.Client.psd1",
        @"Microsoft.WinGet.Client\Format.ps1xml",
        @"Microsoft.WinGet.Client\net48\Microsoft.WinGet.Client.Cmdlets.dll"
    };
    private const int OuterFooterLength = 64;
    private static readonly byte[] OuterMagic = Encoding.ASCII.GetBytes("TAC9PK2!");
    private const string PublicKeyXmlBase64 = "__TAC9_PUBLIC_KEY_XML_BASE64__";

    internal static bool TryVerifyRuntimeOnly(string packageRoot, out string buildId, out string error)
    {
        return TryVerifyRuntime(packageRoot, null, 0, out buildId, out error);
    }

    internal static bool TryVerifyRuntime(
        string packageRoot,
        string outerPackagePath,
        long outerStubLength,
        out string buildId,
        out string error)
    {
        return TryVerifyRuntimeFiles(
            packageRoot,
            outerPackagePath,
            outerStubLength,
            null,
            out buildId,
            out error);
    }

    // The runtime directory is reusable. Revalidate the signed files just
    // before dispatch, keeping the verified handles open through worker exit.
    internal static IDisposable LockVerifiedAppUpdater(string packageRoot, string expectedBuildId)
    {
        var handles = new VerifiedFiles();
        var gateway = new HashSet<string>(StringComparer.OrdinalIgnoreCase) { "TaC9 Premium Gateway.exe" };
        string buildId, error;
        if (!TryVerifyRuntimeFiles(packageRoot, null, 0, gateway, out buildId, out error, handles, expectedBuildId))
        {
            handles.Dispose();
            throw new InvalidDataException("App Updater stopped before launch. " + error);
        }
        return handles;
    }

    private sealed class VerifiedFiles : IDisposable
    {
        internal readonly List<FileStream> Streams = new List<FileStream>();
        public void Dispose()
        {
            foreach (FileStream stream in Streams) stream.Dispose();
            Streams.Clear();
        }
    }

    private static bool TryVerifyRuntimeFiles(
        string packageRoot,
        string outerPackagePath,
        long outerStubLength,
        HashSet<string> selectedFiles,
        out string buildId,
        out string error,
        VerifiedFiles handles = null,
        string expectedBuildId = null)
    {
        buildId = string.Empty;
        error = string.Empty;
        try
        {
            string root = NormalizeRoot(packageRoot);
            string manifestPath = Path.Combine(root, ManifestFileName);
            string signaturePath = Path.Combine(root, SignatureFileName);
            if (!File.Exists(manifestPath) || !File.Exists(signaturePath))
            {
                throw new InvalidDataException("The signed TaC9 ownership manifest is missing.");
            }

            byte[] manifestBytes = File.ReadAllBytes(manifestPath);
            byte[] signature = ReadSignature(File.ReadAllText(signaturePath, Encoding.ASCII));
            VerifyManifestSignature(manifestBytes, signature);
            IntegrityManifest manifest = ParseManifest(manifestBytes);
            VerifyManifestIdentity(manifest);
            if (handles != null && (!manifest.HasAppUpdater ||
                !string.Equals(manifest.BuildId, expectedBuildId, StringComparison.OrdinalIgnoreCase)))
                throw new InvalidDataException("The App Updater does not belong to this running Suite build.");

            if (!string.IsNullOrWhiteSpace(outerPackagePath))
            {
                VerifyOuterStub(outerPackagePath, outerStubLength, manifest);
            }

            HashSet<string> remaining = selectedFiles == null
                ? null
                : new HashSet<string>(selectedFiles, StringComparer.OrdinalIgnoreCase);
            // Even the fast startup path must authenticate the engine and
            // its loose inputs. Legacy packages without App Updater are valid.
            VerifyAppUpdaterInventory(root, manifest);
            foreach (IntegrityFile file in manifest.Files)
            {
                if (remaining != null && !remaining.Remove(file.RelativePath) &&
                    !file.RelativePath.StartsWith(AppUpdaterDirectory, StringComparison.OrdinalIgnoreCase)) continue;
                string filePath = ResolveProtectedPath(root, file.RelativePath);
                if (!File.Exists(filePath))
                {
                    throw new InvalidDataException("A protected TaC9 file is missing: " + file.RelativePath);
                }

                var stream = new FileStream(filePath, FileMode.Open, FileAccess.Read, FileShare.Read);
                if (handles != null) handles.Streams.Add(stream);
                try
                {
                    if (stream.Length != file.Length)
                        throw new InvalidDataException("A protected TaC9 file has been changed: " + file.RelativePath);
                    if (!FixedTimeTextEquals(ComputeStreamSha256(stream), file.Sha256))
                        throw new InvalidDataException("A protected TaC9 file failed its ownership check: " + file.RelativePath);
                }
                finally { if (handles == null) stream.Dispose(); }
            }
            if (remaining != null && remaining.Count != 0)
            {
                throw new InvalidDataException("The signed TaC9 manifest is missing a required startup file.");
            }

            buildId = manifest.BuildId;
            return true;
        }
        catch (Exception exception)
        {
            error = exception.Message;
            return false;
        }
    }

    internal static bool TryVerifyArchive(
        string zipPath,
        string outerPackagePath,
        long outerStubLength,
        out string buildId,
        out string error)
    {
        buildId = string.Empty;
        error = string.Empty;
        try
        {
            using (ZipArchive archive = ZipFile.OpenRead(zipPath))
            {
                Dictionary<string, ZipArchiveEntry> entries = BuildArchiveIndex(archive);
                byte[] manifestBytes = ReadArchiveEntry(entries, "TaC9/" + ManifestFileName);
                byte[] signatureBytes = ReadArchiveEntry(entries, "TaC9/" + SignatureFileName);
                byte[] signature = ReadSignature(Encoding.ASCII.GetString(signatureBytes));
                VerifyManifestSignature(manifestBytes, signature);

                IntegrityManifest manifest = ParseManifest(manifestBytes);
                VerifyManifestIdentity(manifest);
                VerifyOuterStub(outerPackagePath, outerStubLength, manifest);
                foreach (string name in entries.Keys)
                {
                    if (name.StartsWith("TaC9/Apps/AppUpdater/", StringComparison.OrdinalIgnoreCase) &&
                        !manifest.UpdaterPaths.Contains(name.Substring("TaC9/".Length).Replace('/', '\\')))
                        throw new InvalidDataException("The archive contains an unsigned App Updater file.");
                }

                foreach (IntegrityFile file in manifest.Files)
                {
                    string entryName = "TaC9/" + file.RelativePath.Replace('\\', '/');
                    ZipArchiveEntry entry;
                    if (!entries.TryGetValue(entryName, out entry))
                    {
                        throw new InvalidDataException("The protected archive is missing: " + file.RelativePath);
                    }
                    if (entry.Length != file.Length)
                    {
                        throw new InvalidDataException("The protected archive entry has been changed: " + file.RelativePath);
                    }
                    using (Stream stream = entry.Open())
                    {
                        string actualHash = ComputeStreamSha256(stream);
                        if (!FixedTimeTextEquals(actualHash, file.Sha256))
                        {
                            throw new InvalidDataException("The protected archive failed its ownership check: " + file.RelativePath);
                        }
                    }
                }

                buildId = manifest.BuildId;
                return true;
            }
        }
        catch (Exception exception)
        {
            error = exception.Message;
            return false;
        }
    }

    internal static bool TryGetOuterStubLength(string packagePath, out long stubLength, out string error)
    {
        stubLength = 0;
        error = string.Empty;
        try
        {
            using (FileStream stream = new FileStream(packagePath, FileMode.Open, FileAccess.Read, FileShare.Read))
            {
                if (stream.Length <= OuterFooterLength)
                {
                    throw new InvalidDataException("The protected TaC9 package footer is missing.");
                }

                stream.Seek(-OuterFooterLength, SeekOrigin.End);
                using (BinaryReader reader = new BinaryReader(stream, Encoding.ASCII, true))
                {
                    byte[] magic = reader.ReadBytes(OuterMagic.Length);
                    if (!FixedTimeBytesEqual(magic, OuterMagic))
                    {
                        throw new InvalidDataException("The protected TaC9 package signature is invalid.");
                    }
                    long cipherLength = reader.ReadInt64();
                    stubLength = stream.Length - OuterFooterLength - cipherLength;
                    if (cipherLength <= 0 || stubLength <= 0)
                    {
                        throw new InvalidDataException("The protected TaC9 package metadata is invalid.");
                    }
                }
            }
            return true;
        }
        catch (Exception exception)
        {
            error = exception.Message;
            return false;
        }
    }

    internal static bool TryValidateOfficialParent(
        string packageRoot,
        out string buildId,
        out string error)
    {
        buildId = string.Empty;
        error = string.Empty;
        try
        {
            string packagePath = Environment.GetEnvironmentVariable("TAC9_PACKAGE_EXE", EnvironmentVariableTarget.Process);
            string packagePidText = Environment.GetEnvironmentVariable("TAC9_PACKAGE_PID", EnvironmentVariableTarget.Process);
            string session = Environment.GetEnvironmentVariable("TAC9_PACKAGE_SESSION", EnvironmentVariableTarget.Process);
            int packagePid;
            byte[] sessionBytes;

            if (string.IsNullOrWhiteSpace(packagePath) || !File.Exists(packagePath))
            {
                throw new InvalidDataException("TaC9 must be opened from its official protected suite EXE.");
            }
            if (!int.TryParse(packagePidText, out packagePid) || packagePid <= 0)
            {
                throw new InvalidDataException("The protected TaC9 parent session is missing.");
            }
            try
            {
                sessionBytes = Convert.FromBase64String(session ?? string.Empty);
            }
            catch
            {
                throw new InvalidDataException("The protected TaC9 launch session is invalid.");
            }
            if (sessionBytes.Length != 32)
            {
                throw new InvalidDataException("The protected TaC9 launch session is invalid.");
            }

            using (Process packageProcess = Process.GetProcessById(packagePid))
            {
                if (packageProcess.HasExited)
                {
                    throw new InvalidDataException("The protected TaC9 parent process is no longer running.");
                }
                string runningPath = packageProcess.MainModule.FileName;
                if (!Path.GetFullPath(runningPath).Equals(Path.GetFullPath(packagePath), StringComparison.OrdinalIgnoreCase))
                {
                    throw new InvalidDataException("The protected TaC9 parent identity does not match this launch.");
                }
            }

            long stubLength;
            string descriptorError;
            if (!TryGetOuterStubLength(packagePath, out stubLength, out descriptorError))
            {
                throw new InvalidDataException(descriptorError);
            }

            HashSet<string> startupFiles = new HashSet<string>(StringComparer.OrdinalIgnoreCase)
            {
                "TaC-_-9s Opti.exe",
                "TaC9 Premium Gateway.exe",
                "PremiumUI\\index.html",
                "PremiumUI\\assets\\premium-workspaces.js",
                "PremiumUI\\assets\\TaC9_Emblem.png"
            };
            if (!TryVerifyRuntimeFiles(
                packageRoot,
                packagePath,
                stubLength,
                startupFiles,
                out buildId,
                out error))
            {
                return false;
            }
            return true;
        }
        catch (Exception exception)
        {
            error = exception.Message;
            return false;
        }
    }

    internal static string GetPublicKeyFingerprint()
    {
        using (SHA256 sha = SHA256.Create())
        {
            return ToHex(sha.ComputeHash(Encoding.UTF8.GetBytes(GetPublicKeyXml())));
        }
    }

    private static IntegrityManifest ParseManifest(byte[] manifestBytes)
    {
        string text = new UTF8Encoding(false, true).GetString(manifestBytes);
        string[] lines = text.Replace("\r\n", "\n").Replace('\r', '\n').Split('\n');
        if (lines.Length == 0 || !string.Equals(lines[0], ManifestHeader, StringComparison.Ordinal))
        {
            throw new InvalidDataException("The TaC9 ownership manifest header is invalid.");
        }

        IntegrityManifest manifest = new IntegrityManifest();
        HashSet<string> paths = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        for (int index = 1; index < lines.Length; index++)
        {
            string line = lines[index];
            if (string.IsNullOrWhiteSpace(line)) continue;
            string[] parts = line.Split('|');
            if (parts.Length == 3 && string.Equals(parts[0], "meta", StringComparison.Ordinal))
            {
                if (manifest.Metadata.ContainsKey(parts[1]))
                {
                    throw new InvalidDataException("The TaC9 ownership manifest contains duplicate metadata.");
                }
                manifest.Metadata.Add(parts[1], DecodeValue(parts[2]));
                continue;
            }
            if (parts.Length == 3 && string.Equals(parts[0], "stub", StringComparison.Ordinal))
            {
                if (manifest.StubLength != 0 || !long.TryParse(parts[1], out manifest.StubLength) || !IsSha256(parts[2]))
                {
                    throw new InvalidDataException("The TaC9 ownership manifest launcher record is invalid.");
                }
                manifest.StubSha256 = parts[2].ToUpperInvariant();
                continue;
            }
            if (parts.Length == 4 && string.Equals(parts[0], "file", StringComparison.Ordinal))
            {
                long length;
                string relativePath = DecodeValue(parts[3]).Replace('/', '\\');
                if (!long.TryParse(parts[1], out length) || length < 0 || !IsSha256(parts[2]) ||
                    string.IsNullOrWhiteSpace(relativePath) || !paths.Add(relativePath))
                {
                    throw new InvalidDataException("The TaC9 ownership manifest contains an invalid file record.");
                }
                manifest.Files.Add(new IntegrityFile(relativePath, length, parts[2].ToUpperInvariant()));
                if (relativePath.StartsWith(AppUpdaterDirectory, StringComparison.OrdinalIgnoreCase))
                    manifest.UpdaterPaths.Add(relativePath);
                continue;
            }
            throw new InvalidDataException("The TaC9 ownership manifest contains an unknown record.");
        }

        if (manifest.HasAppUpdater)
        {
            foreach (string required in AppUpdaterRequiredFiles)
            {
                if (!paths.Contains(AppUpdaterDirectory + required))
                    throw new InvalidDataException("The signed TaC9 manifest is missing an App Updater file: " + required);
            }
        }
        manifest.BuildId = Metadata(manifest, "build_id");
        if (manifest.StubLength <= 0 || manifest.Files.Count == 0)
        {
            throw new InvalidDataException("The TaC9 ownership manifest is incomplete.");
        }
        return manifest;
    }

    private static void VerifyManifestIdentity(IntegrityManifest manifest)
    {
        if (!string.Equals(Metadata(manifest, "product"), ExpectedProduct, StringComparison.Ordinal) ||
            !string.Equals(Metadata(manifest, "issuer"), ExpectedIssuer, StringComparison.Ordinal))
        {
            throw new InvalidDataException("The signed package does not carry the official TaC9 ownership identity.");
        }
        Guid parsedBuildId;
        if (!Guid.TryParse(manifest.BuildId, out parsedBuildId))
        {
            throw new InvalidDataException("The signed TaC9 build identity is invalid.");
        }
        if (!FixedTimeTextEquals(Metadata(manifest, "public_key_sha256"), GetPublicKeyFingerprint()))
        {
            throw new InvalidDataException("The TaC9 ownership trust anchor does not match this build.");
        }
        if (string.IsNullOrWhiteSpace(Metadata(manifest, "version")))
        {
            throw new InvalidDataException("The signed TaC9 version identity is missing.");
        }
    }

    private static void VerifyManifestSignature(byte[] manifestBytes, byte[] signature)
    {
        using (RSACryptoServiceProvider rsa = new RSACryptoServiceProvider())
        {
            rsa.PersistKeyInCsp = false;
            rsa.FromXmlString(GetPublicKeyXml());
            if (!rsa.VerifyData(manifestBytes, "SHA256", signature))
            {
                throw new CryptographicException("The TaC9 ownership signature is invalid.");
            }
        }
    }

    private static void VerifyOuterStub(string packagePath, long stubLength, IntegrityManifest manifest)
    {
        if (string.IsNullOrWhiteSpace(packagePath) || !File.Exists(packagePath))
        {
            throw new InvalidDataException("The official TaC9 package is unavailable.");
        }
        if (stubLength <= 0 || stubLength != manifest.StubLength)
        {
            throw new InvalidDataException("The TaC9 launcher identity has been changed.");
        }
        string actualHash = ComputeFilePrefixSha256(packagePath, stubLength);
        if (!FixedTimeTextEquals(actualHash, manifest.StubSha256))
        {
            throw new InvalidDataException("The TaC9 launcher branding or executable code has been changed.");
        }
    }

    private static Dictionary<string, ZipArchiveEntry> BuildArchiveIndex(ZipArchive archive)
    {
        Dictionary<string, ZipArchiveEntry> entries = new Dictionary<string, ZipArchiveEntry>(StringComparer.OrdinalIgnoreCase);
        foreach (ZipArchiveEntry entry in archive.Entries)
        {
            if (string.IsNullOrEmpty(entry.Name)) continue;
            string name = entry.FullName.Replace('\\', '/').TrimStart('/');
            if (entries.ContainsKey(name))
            {
                throw new InvalidDataException("The protected archive contains a duplicate entry.");
            }
            entries.Add(name, entry);
        }
        return entries;
    }

    private static byte[] ReadArchiveEntry(Dictionary<string, ZipArchiveEntry> entries, string name)
    {
        ZipArchiveEntry entry;
        if (!entries.TryGetValue(name, out entry))
        {
            throw new InvalidDataException("The protected archive is missing its TaC9 ownership data.");
        }
        if (entry.Length < 1 || entry.Length > 16 * 1024 * 1024)
        {
            throw new InvalidDataException("The protected archive ownership data has an invalid size.");
        }
        using (Stream input = entry.Open())
        using (MemoryStream output = new MemoryStream())
        {
            input.CopyTo(output);
            return output.ToArray();
        }
    }

    private static string ResolveProtectedPath(string normalizedRoot, string relativePath)
    {
        if (Path.IsPathRooted(relativePath) || relativePath.IndexOf(':') >= 0)
        {
            throw new InvalidDataException("The TaC9 ownership manifest contains an unsafe path.");
        }
        string fullPath = Path.GetFullPath(Path.Combine(normalizedRoot, relativePath));
        if (!fullPath.StartsWith(normalizedRoot, StringComparison.OrdinalIgnoreCase))
        {
            throw new InvalidDataException("The TaC9 ownership manifest contains an unsafe path.");
        }
        return fullPath;
    }

    private static string NormalizeRoot(string root)
    {
        if (string.IsNullOrWhiteSpace(root))
        {
            throw new InvalidDataException("The TaC9 runtime path is unavailable.");
        }
        return Path.GetFullPath(root).TrimEnd(Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar) + Path.DirectorySeparatorChar;
    }

    private static string Metadata(IntegrityManifest manifest, string name)
    {
        string value;
        if (!manifest.Metadata.TryGetValue(name, out value) || string.IsNullOrWhiteSpace(value))
        {
            throw new InvalidDataException("The TaC9 ownership manifest is missing " + name + ".");
        }
        return value;
    }

    private static byte[] ReadSignature(string text)
    {
        try
        {
            byte[] signature = Convert.FromBase64String((text ?? string.Empty).Trim());
            if (signature.Length < 256)
            {
                throw new InvalidDataException("The TaC9 ownership signature is incomplete.");
            }
            return signature;
        }
        catch (FormatException exception)
        {
            throw new InvalidDataException("The TaC9 ownership signature is malformed.", exception);
        }
    }

    private static string DecodeValue(string base64)
    {
        try
        {
            return new UTF8Encoding(false, true).GetString(Convert.FromBase64String(base64));
        }
        catch (Exception exception)
        {
            throw new InvalidDataException("The TaC9 ownership manifest contains invalid encoded data.", exception);
        }
    }

    private static string GetPublicKeyXml()
    {
        return Encoding.UTF8.GetString(Convert.FromBase64String(PublicKeyXmlBase64));
    }

    private static void VerifyAppUpdaterInventory(string root, IntegrityManifest manifest)
    {
        string updaterRoot = Path.Combine(root, AppUpdaterDirectory);
        if (!manifest.HasAppUpdater && !Directory.Exists(updaterRoot)) return;
        if (!manifest.HasAppUpdater)
            throw new InvalidDataException("The App Updater is missing from the signed TaC9 manifest.");
        if ((File.GetAttributes(Path.Combine(root, "Apps")) & FileAttributes.ReparsePoint) != 0)
            throw new InvalidDataException("The Suite apps directory is redirected.");
        var pending = new Stack<string>();
        pending.Push(updaterRoot);
        while (pending.Count != 0)
        {
            string directory = pending.Pop();
            if ((File.GetAttributes(directory) & FileAttributes.ReparsePoint) != 0)
                throw new InvalidDataException("The App Updater directory is redirected.");
            foreach (string path in Directory.EnumerateFileSystemEntries(directory))
            {
                FileAttributes attributes = File.GetAttributes(path);
                if ((attributes & FileAttributes.ReparsePoint) != 0)
                    throw new InvalidDataException("The App Updater contains a redirected file or directory.");
                if ((attributes & FileAttributes.Directory) != 0) pending.Push(path);
                else if (!manifest.UpdaterPaths.Contains(path.Substring(root.Length)))
                    throw new InvalidDataException("The App Updater contains an unsigned file.");
            }
        }
    }

    private static string ComputeFilePrefixSha256(string path, long length)
    {
        using (FileStream stream = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.Read))
        using (SHA256 sha = SHA256.Create())
        {
            byte[] buffer = new byte[1024 * 1024];
            long remaining = length;
            while (remaining > 0)
            {
                int read = stream.Read(buffer, 0, (int)Math.Min(buffer.Length, remaining));
                if (read <= 0) throw new EndOfStreamException("The TaC9 launcher ended unexpectedly.");
                sha.TransformBlock(buffer, 0, read, null, 0);
                remaining -= read;
            }
            sha.TransformFinalBlock(new byte[0], 0, 0);
            return ToHex(sha.Hash);
        }
    }

    private static string ComputeStreamSha256(Stream stream)
    {
        using (SHA256 sha = SHA256.Create())
        {
            return ToHex(sha.ComputeHash(stream));
        }
    }

    private static bool IsSha256(string value)
    {
        if (value == null || value.Length != 64) return false;
        for (int index = 0; index < value.Length; index++)
        {
            char character = value[index];
            bool valid = (character >= '0' && character <= '9') ||
                (character >= 'a' && character <= 'f') ||
                (character >= 'A' && character <= 'F');
            if (!valid) return false;
        }
        return true;
    }

    private static bool FixedTimeTextEquals(string left, string right)
    {
        if (left == null || right == null) return false;
        return FixedTimeBytesEqual(Encoding.ASCII.GetBytes(left.ToUpperInvariant()), Encoding.ASCII.GetBytes(right.ToUpperInvariant()));
    }

    private static bool FixedTimeBytesEqual(byte[] left, byte[] right)
    {
        if (left == null || right == null || left.Length != right.Length) return false;
        int difference = 0;
        for (int index = 0; index < left.Length; index++) difference |= left[index] ^ right[index];
        return difference == 0;
    }

    private static string ToHex(byte[] bytes)
    {
        StringBuilder output = new StringBuilder(bytes.Length * 2);
        foreach (byte value in bytes) output.Append(value.ToString("X2"));
        return output.ToString();
    }

    private sealed class IntegrityManifest
    {
        internal readonly Dictionary<string, string> Metadata = new Dictionary<string, string>(StringComparer.Ordinal);
        internal readonly List<IntegrityFile> Files = new List<IntegrityFile>();
        internal readonly HashSet<string> UpdaterPaths = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        internal bool HasAppUpdater { get { return UpdaterPaths.Count != 0; } }
        internal string BuildId;
        internal long StubLength;
        internal string StubSha256;
    }

    private sealed class IntegrityFile
    {
        internal readonly string RelativePath;
        internal readonly long Length;
        internal readonly string Sha256;

        internal IntegrityFile(string relativePath, long length, string sha256)
        {
            RelativePath = relativePath;
            Length = length;
            Sha256 = sha256;
        }
    }
}
