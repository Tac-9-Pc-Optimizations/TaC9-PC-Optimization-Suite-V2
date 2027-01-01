using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.Diagnostics;
using System.IO;
using System.IO.Compression;
using System.Reflection;
using System.Security.Cryptography;
using System.Text;
using System.Threading;
using System.Windows.Forms;

[assembly: AssemblyTitle("TaC9 PC Optimization Suite V3")]
[assembly: AssemblyDescription("Protected TaC-_-9s PC optimization suite launcher")]
[assembly: AssemblyCompany("TaC-_-9s PC Optimizations")]
[assembly: AssemblyProduct("TaC9 PC Optimization Suite V3")]
[assembly: AssemblyCopyright("Copyright (c) 2026 TaC-_-9s PC Optimizations")]
[assembly: AssemblyVersion("13.0.31.10")]
[assembly: AssemblyFileVersion("13.0.31.10")]

internal static class ProtectedLauncher
{
    [System.Runtime.InteropServices.DllImport("shell32.dll", CharSet = System.Runtime.InteropServices.CharSet.Unicode)]
    private static extern int SetCurrentProcessExplicitAppUserModelID(string appID);
    private static readonly byte[] Magic = Encoding.ASCII.GetBytes("TAC9PK2!");
    private const int FooterLength = 64;
    private const string LauncherRelativePath = "TaC9\\TaC-_-9s Opti.exe";
    private const string RuntimeMarkerVersion = "TAC9R3";
    private const long MinimumRuntimeFreeBytes = 768L * 1024L * 1024L;
    private static string CurrentPhase = "startup";
    private static bool SensorRestartRequested;

    [STAThread]
    private static int Main(string[] args)
    {
        Application.EnableVisualStyles();
        Application.SetCompatibleTextRenderingDefault(false);
        try { SetCurrentProcessExplicitAppUserModelID("TaC9.OptiApp.Package.V3"); } catch { }

        if (args.Length == 1 && string.Equals(args[0], "--verify", StringComparison.OrdinalIgnoreCase))
        {
            return VerifyPackageOnly();
        }

        if (args.Length == 1 && string.Equals(args[0], "--verify-extraction", StringComparison.OrdinalIgnoreCase))
        {
            return VerifyExtractionOnly();
        }

        bool ownsMutex;
        using (Mutex mutex = new Mutex(true, "Local\\TaC9ProtectedOptimizationSuiteV3", out ownsMutex))
        {
            if (!ownsMutex)
            {
                MessageBox.Show(
                    "TaC9 PC Optimization Suite V3 is already open.",
                    "TaC9 PC Optimization Suite V3",
                    MessageBoxButtons.OK,
                    MessageBoxIcon.Information);
                return 0;
            }

            try
            {
                while (true)
                {
                    SensorRestartRequested = false;
                    LaunchProtectedSuite(args);
                    if (!SensorRestartRequested) break;
                    var restartArguments = new List<string>(args);
                    restartArguments.RemoveAll(value => string.Equals(value, "--health-after-sensor-setup", StringComparison.OrdinalIgnoreCase));
                    restartArguments.Add("--health-after-sensor-setup");
                    args = restartArguments.ToArray();
                }
                return 0;
            }
            catch (Exception ex)
            {
                FailureInfo failure = ClassifyFailure(ex, CurrentPhase);
                string logPath = WriteErrorLog(ex, failure.Code, CurrentPhase);
                MessageBox.Show(
                    BuildFailureMessage(failure, logPath),
                    "TaC9 PC Optimization Suite V3",
                    MessageBoxButtons.OK,
                    MessageBoxIcon.Error);
                return 1;
            }
        }
    }

    private static void LaunchProtectedSuite(string[] arguments)
    {
        SetPhase("package-descriptor");
        PayloadDescriptor descriptor = ReadDescriptor(Application.ExecutablePath);
        SetPhase("runtime-directory");
        string runtimeBase = GetWritableRuntimeBase();
        SetPhase("runtime-capacity");
        EnsureRuntimeCapacity(runtimeBase, descriptor.CipherLength);
        TrySetHiddenSystem(runtimeBase);

        string packageId = ToHex(descriptor.AuthenticationTag).Substring(0, 24);
        string sessionRoot = Path.Combine(runtimeBase, packageId);
        string extractionRoot = Path.Combine(sessionRoot, "App");
        string markerPath = Path.Combine(sessionRoot, ".ready");
        string packageTag = ToHex(descriptor.AuthenticationTag);
        string protectedRoot = Path.Combine(extractionRoot, "TaC9");
        string buildId;
        string integrityError;

        SetPhase("runtime-validation");
        if (!IsRuntimeReady(extractionRoot, markerPath, packageTag) ||
            !TaC9PackageIntegrity.TryVerifyRuntime(
                protectedRoot,
                Application.ExecutablePath,
                descriptor.CipherOffset,
                out buildId,
                out integrityError))
        {
            PrepareStableRuntime(sessionRoot, descriptor, packageTag);
        }

        if (!TaC9PackageIntegrity.TryVerifyRuntime(
            protectedRoot,
            Application.ExecutablePath,
            descriptor.CipherOffset,
            out buildId,
            out integrityError))
        {
            throw new InvalidDataException("The signed TaC9 runtime ownership check failed: " + integrityError);
        }

        TrySetHiddenSystem(sessionRoot);

        string launcherPath = Path.Combine(extractionRoot, LauncherRelativePath);
        if (!File.Exists(launcherPath))
        {
            throw new FileNotFoundException(
                "The protected TaC9 launcher was removed after extraction. Windows Security or another security product may have blocked it.",
                launcherPath);
        }

        ProcessStartInfo startInfo = new ProcessStartInfo();
        startInfo.FileName = launcherPath;
        startInfo.WorkingDirectory = Path.GetDirectoryName(launcherPath);
        startInfo.UseShellExecute = true;
        startInfo.Arguments = BuildCommandLine(arguments);
        Environment.SetEnvironmentVariable("TAC9_PACKAGE_EXE", Application.ExecutablePath, EnvironmentVariableTarget.Process);
        Environment.SetEnvironmentVariable("TAC9_PACKAGE_PID", Process.GetCurrentProcess().Id.ToString(), EnvironmentVariableTarget.Process);
        Environment.SetEnvironmentVariable("TAC9_PACKAGE_SESSION", CreateLaunchSession(), EnvironmentVariableTarget.Process);
        Environment.SetEnvironmentVariable("TAC9_BUILD_ID", buildId, EnvironmentVariableTarget.Process);

        SetPhase("launcher-start");
        using (Process process = Process.Start(startInfo))
        {
            if (process == null)
            {
                throw new InvalidOperationException("Windows did not start the TaC9 launcher.");
            }

            SetPhase("launcher-running");
            process.WaitForExit();
            SensorRestartRequested = process.ExitCode == 23;
        }
    }

    private static string BuildCommandLine(string[] arguments)
    {
        if (arguments == null || arguments.Length == 0) return string.Empty;
        string[] quoted = new string[arguments.Length];
        for (int index = 0; index < arguments.Length; index++)
        {
            quoted[index] = QuoteCommandLineArgument(arguments[index] ?? string.Empty);
        }
        return string.Join(" ", quoted);
    }

    private static string QuoteCommandLineArgument(string argument)
    {
        if (argument.Length > 0 && argument.IndexOfAny(new[] { ' ', '\t', '\n', '\v', '"' }) < 0)
        {
            return argument;
        }

        StringBuilder builder = new StringBuilder();
        builder.Append('"');
        int backslashes = 0;
        foreach (char character in argument)
        {
            if (character == '\\')
            {
                backslashes++;
                continue;
            }
            if (character == '"')
            {
                builder.Append('\\', (backslashes * 2) + 1);
                builder.Append('"');
                backslashes = 0;
                continue;
            }
            if (backslashes > 0)
            {
                builder.Append('\\', backslashes);
                backslashes = 0;
            }
            builder.Append(character);
        }
        if (backslashes > 0) builder.Append('\\', backslashes * 2);
        builder.Append('"');
        return builder.ToString();
    }

    private static bool IsRuntimeReady(string extractionRoot, string markerPath, string packageTag)
    {
        try
        {
            string launcherPath = Path.Combine(extractionRoot, LauncherRelativePath);
            if (!File.Exists(launcherPath) || !File.Exists(markerPath))
            {
                return false;
            }

            string[] lines = File.ReadAllLines(markerPath, Encoding.UTF8);
            int expectedCount;
            if (lines.Length < 3 ||
                !string.Equals(lines[0], RuntimeMarkerVersion, StringComparison.Ordinal) ||
                !string.Equals(lines[1], packageTag, StringComparison.OrdinalIgnoreCase) ||
                !int.TryParse(lines[2], out expectedCount) ||
                expectedCount < 1 ||
                lines.Length != expectedCount + 3)
            {
                return false;
            }

            string normalizedRoot = Path.GetFullPath(extractionRoot).TrimEnd(Path.DirectorySeparatorChar) + Path.DirectorySeparatorChar;
            for (int index = 3; index < lines.Length; index++)
            {
                int separator = lines[index].IndexOf('|');
                long expectedLength;
                if (separator <= 0 || !long.TryParse(lines[index].Substring(0, separator), out expectedLength))
                {
                    return false;
                }

                string relativePath = lines[index].Substring(separator + 1).Replace('/', Path.DirectorySeparatorChar);
                string filePath = Path.GetFullPath(Path.Combine(extractionRoot, relativePath));
                if (!filePath.StartsWith(normalizedRoot, StringComparison.OrdinalIgnoreCase) ||
                    !File.Exists(filePath) ||
                    new FileInfo(filePath).Length != expectedLength)
                {
                    return false;
                }
            }

            return true;
        }
        catch
        {
            return false;
        }
    }

    private static void PrepareStableRuntime(string sessionRoot, PayloadDescriptor descriptor, string packageTag)
    {
        string stagingRoot = sessionRoot + ".staging_" + Guid.NewGuid().ToString("N");
        string extractionRoot = Path.Combine(stagingRoot, "App");
        string decryptedZip = Path.Combine(stagingRoot, "payload.dat");

        try
        {
            SetPhase("runtime-staging");
            Directory.CreateDirectory(extractionRoot);
            TrySetHiddenSystem(stagingRoot);
            DecryptAuthenticatedPayload(Application.ExecutablePath, decryptedZip, descriptor);
            SetPhase("payload-extraction");
            ExtractZipSafely(decryptedZip, extractionRoot);
            TryDeleteFile(decryptedZip);

            SetPhase("payload-verification");
            string launcherPath = Path.Combine(extractionRoot, LauncherRelativePath);
            if (!File.Exists(launcherPath))
            {
                throw new FileNotFoundException(
                    "The protected TaC9 launcher was removed during extraction. Windows Security or another security product may have blocked it.",
                    launcherPath);
            }

            string integrityBuildId;
            string integrityError;
            if (!TaC9PackageIntegrity.TryVerifyRuntime(
                Path.Combine(extractionRoot, "TaC9"),
                Application.ExecutablePath,
                descriptor.CipherOffset,
                out integrityBuildId,
                out integrityError))
            {
                throw new InvalidDataException("The extracted TaC9 runtime failed its signed ownership check: " + integrityError);
            }

            WriteRuntimeMarker(stagingRoot, extractionRoot, packageTag);
            TrySetHiddenSystem(stagingRoot);

            SetPhase("runtime-commit");
            if (Directory.Exists(sessionRoot))
            {
                TryDeleteDirectoryWithRetries(sessionRoot, 4, 250);
            }

            if (Directory.Exists(sessionRoot))
            {
                throw new IOException("The previous TaC9 runtime is still in use. Close all TaC9 tools and try again.");
            }

            Directory.Move(stagingRoot, sessionRoot);
            SetPhase("runtime-ready");
        }
        finally
        {
            TryDeleteFile(decryptedZip);
            if (Directory.Exists(stagingRoot))
            {
                TryDeleteDirectoryWithRetries(stagingRoot, 4, 250);
            }
        }
    }

    private static int VerifyPackageOnly()
    {
        string verificationRoot = Path.Combine(Path.GetTempPath(), "TaC9Verify_" + Guid.NewGuid().ToString("N"));
        string decryptedZip = Path.Combine(verificationRoot, "payload.dat");

        try
        {
            SetPhase("verification-directory");
            Directory.CreateDirectory(verificationRoot);
            PayloadDescriptor descriptor = ReadDescriptor(Application.ExecutablePath);
            DecryptAuthenticatedPayload(Application.ExecutablePath, decryptedZip, descriptor);

            SetPhase("verification-archive");
            string buildId;
            string integrityError;
            if (!TaC9PackageIntegrity.TryVerifyArchive(
                decryptedZip,
                Application.ExecutablePath,
                descriptor.CipherOffset,
                out buildId,
                out integrityError))
            {
                throw new InvalidDataException("The protected TaC9 archive failed its signed ownership check: " + integrityError);
            }

            return 0;
        }
        catch (Exception ex)
        {
            FailureInfo failure = ClassifyFailure(ex, CurrentPhase);
            WriteErrorLog(ex, failure.Code, CurrentPhase);
            return 2;
        }
        finally
        {
            TryDeleteDirectoryWithRetries(verificationRoot, 4, 100);
        }
    }

    private static int VerifyExtractionOnly()
    {
        string verificationRoot = Path.Combine(Path.GetTempPath(), "T9V_" + Guid.NewGuid().ToString("N").Substring(0, 8));

        try
        {
            SetPhase("verification-descriptor");
            PayloadDescriptor descriptor = ReadDescriptor(Application.ExecutablePath);
            string packageTag = ToHex(descriptor.AuthenticationTag);
            string sessionRoot = Path.Combine(verificationRoot, "pkg");
            EnsureRuntimeCapacity(verificationRoot, descriptor.CipherLength);
            PrepareStableRuntime(sessionRoot, descriptor, packageTag);

            string extractionRoot = Path.Combine(sessionRoot, "App");
            string markerPath = Path.Combine(sessionRoot, ".ready");
            return IsRuntimeReady(extractionRoot, markerPath, packageTag) ? 0 : 4;
        }
        catch (Exception ex)
        {
            FailureInfo failure = ClassifyFailure(ex, CurrentPhase);
            WriteErrorLog(ex, failure.Code, CurrentPhase);
            return 2;
        }
        finally
        {
            TryDeleteDirectoryWithRetries(verificationRoot, 4, 100);
        }
    }

    private static void DecryptAuthenticatedPayload(string executablePath, string outputZipPath)
    {
        SetPhase("package-descriptor");
        PayloadDescriptor descriptor = ReadDescriptor(executablePath);
        DecryptAuthenticatedPayload(executablePath, outputZipPath, descriptor);
    }

    private static void DecryptAuthenticatedPayload(string executablePath, string outputZipPath, PayloadDescriptor descriptor)
    {
        SetPhase("payload-authentication");
        VerifyPayloadAuthentication(executablePath, descriptor);

        SetPhase("payload-decryption");
        byte[] encryptionKey = __TAC9_GET_ENCRYPTION_KEY__();
        try
        {
            using (FileStream executable = new FileStream(executablePath, FileMode.Open, FileAccess.Read, FileShare.Read))
            using (BoundedReadStream bounded = new BoundedReadStream(executable, descriptor.CipherOffset, descriptor.CipherLength))
            using (Aes aes = Aes.Create())
            {
                aes.KeySize = 256;
                aes.BlockSize = 128;
                aes.Mode = CipherMode.CBC;
                aes.Padding = PaddingMode.PKCS7;
                aes.Key = encryptionKey;
                aes.IV = descriptor.InitializationVector;

                using (ICryptoTransform decryptor = aes.CreateDecryptor())
                using (CryptoStream crypto = new CryptoStream(bounded, decryptor, CryptoStreamMode.Read))
                using (FileStream output = new FileStream(outputZipPath, FileMode.CreateNew, FileAccess.Write, FileShare.None))
                {
                    CopyStream(crypto, output);
                }
            }
        }
        finally
        {
            Array.Clear(encryptionKey, 0, encryptionKey.Length);
        }
    }

    private static PayloadDescriptor ReadDescriptor(string executablePath)
    {
        using (FileStream stream = new FileStream(executablePath, FileMode.Open, FileAccess.Read, FileShare.Read))
        {
            if (stream.Length <= FooterLength)
            {
                throw new InvalidDataException("The protected payload footer is missing.");
            }

            stream.Seek(-FooterLength, SeekOrigin.End);
            using (BinaryReader reader = new BinaryReader(stream, Encoding.ASCII, true))
            {
                byte[] magic = reader.ReadBytes(Magic.Length);
                if (!FixedTimeEquals(magic, Magic))
                {
                    throw new InvalidDataException("The protected payload signature is invalid.");
                }

                long cipherLength = reader.ReadInt64();
                byte[] iv = reader.ReadBytes(16);
                byte[] tag = reader.ReadBytes(32);
                long cipherOffset = stream.Length - FooterLength - cipherLength;

                if (cipherLength <= 0 || cipherOffset <= 0 || iv.Length != 16 || tag.Length != 32)
                {
                    throw new InvalidDataException("The protected payload metadata is invalid.");
                }

                PayloadDescriptor descriptor = new PayloadDescriptor();
                descriptor.CipherOffset = cipherOffset;
                descriptor.CipherLength = cipherLength;
                descriptor.InitializationVector = iv;
                descriptor.AuthenticationTag = tag;
                return descriptor;
            }
        }
    }

    private static void VerifyPayloadAuthentication(string executablePath, PayloadDescriptor descriptor)
    {
        byte[] computed;
        byte[] authenticationKey = __TAC9_GET_AUTHENTICATION_KEY__();
        try
        {
            using (HMACSHA256 hmac = new HMACSHA256(authenticationKey))
            using (FileStream stream = new FileStream(executablePath, FileMode.Open, FileAccess.Read, FileShare.Read))
            {
                hmac.TransformBlock(descriptor.InitializationVector, 0, descriptor.InitializationVector.Length, null, 0);
                stream.Seek(descriptor.CipherOffset, SeekOrigin.Begin);

                byte[] buffer = new byte[1024 * 1024];
                long remaining = descriptor.CipherLength;
                while (remaining > 0)
                {
                    int requested = (int)Math.Min(buffer.Length, remaining);
                    int read = stream.Read(buffer, 0, requested);
                    if (read <= 0)
                    {
                        throw new EndOfStreamException("The protected payload ended unexpectedly.");
                    }

                    hmac.TransformBlock(buffer, 0, read, null, 0);
                    remaining -= read;
                }

                hmac.TransformFinalBlock(new byte[0], 0, 0);
                computed = hmac.Hash;
            }
        }
        finally
        {
            Array.Clear(authenticationKey, 0, authenticationKey.Length);
        }

        if (!FixedTimeEquals(computed, descriptor.AuthenticationTag))
        {
            throw new CryptographicException("The protected payload authentication check failed.");
        }
    }

    private static void ExtractZipSafely(string zipPath, string destinationRoot)
    {
        string normalizedRoot = Path.GetFullPath(destinationRoot).TrimEnd(Path.DirectorySeparatorChar) + Path.DirectorySeparatorChar;

        using (ZipArchive archive = ZipFile.OpenRead(zipPath))
        {
            List<ZipArchiveEntry> fileEntries = new List<ZipArchiveEntry>();
            foreach (ZipArchiveEntry entry in archive.Entries)
            {
                string destinationPath = GetSafeDestinationPath(destinationRoot, normalizedRoot, entry.FullName);

                if (string.IsNullOrEmpty(entry.Name))
                {
                    Directory.CreateDirectory(destinationPath);
                    continue;
                }

                string parent = Path.GetDirectoryName(destinationPath);
                if (!string.IsNullOrEmpty(parent))
                {
                    Directory.CreateDirectory(parent);
                }

                ExtractEntryWithRetries(entry, destinationPath, 5, 250);
                fileEntries.Add(entry);
            }

            // Security products sometimes inspect and remove a freshly written executable
            // just after the write succeeds. Recheck once after that inspection window.
            Thread.Sleep(400);
            foreach (ZipArchiveEntry entry in fileEntries)
            {
                string destinationPath = GetSafeDestinationPath(destinationRoot, normalizedRoot, entry.FullName);
                if (!FileMatchesEntry(destinationPath, entry))
                {
                    ExtractEntryWithRetries(entry, destinationPath, 5, 350);
                }
            }

            Thread.Sleep(500);
            foreach (ZipArchiveEntry entry in fileEntries)
            {
                string destinationPath = GetSafeDestinationPath(destinationRoot, normalizedRoot, entry.FullName);
                if (!FileMatchesEntry(destinationPath, entry))
                {
                    throw new FileNotFoundException(
                        "A protected runtime file disappeared after extraction. Windows Security or another security product may have quarantined it.",
                        destinationPath);
                }
            }
        }
    }

    private static string GetSafeDestinationPath(string destinationRoot, string normalizedRoot, string entryName)
    {
        string relativeName = entryName.Replace('/', Path.DirectorySeparatorChar);
        string destinationPath = Path.GetFullPath(Path.Combine(destinationRoot, relativeName));
        if (!destinationPath.StartsWith(normalizedRoot, StringComparison.OrdinalIgnoreCase))
        {
            throw new InvalidDataException("The protected package contains an unsafe path.");
        }
        return destinationPath;
    }

    private static bool FileMatchesEntry(string path, ZipArchiveEntry entry)
    {
        try
        {
            return File.Exists(path) && new FileInfo(path).Length == entry.Length;
        }
        catch
        {
            return false;
        }
    }

    private static void ExtractEntryWithRetries(ZipArchiveEntry entry, string destinationPath, int attempts, int delayMilliseconds)
    {
        Exception lastError = null;
        for (int attempt = 0; attempt < attempts; attempt++)
        {
            try
            {
                using (Stream input = entry.Open())
                using (FileStream output = new FileStream(destinationPath, FileMode.Create, FileAccess.Write, FileShare.None))
                {
                    CopyStream(input, output);
                }

                if (!FileMatchesEntry(destinationPath, entry))
                {
                    throw new IOException("The extracted file length did not match the protected package.");
                }

                try { File.SetLastWriteTime(destinationPath, entry.LastWriteTime.LocalDateTime); } catch { }
                return;
            }
            catch (UnauthorizedAccessException ex)
            {
                lastError = ex;
            }
            catch (IOException ex)
            {
                lastError = ex;
            }

            TryDeleteFile(destinationPath);
            if (attempt + 1 < attempts)
            {
                Thread.Sleep(delayMilliseconds);
            }
        }

        throw new IOException(
            "Windows could not write a protected runtime file after several attempts. Security software or folder permissions may be blocking extraction.",
            lastError);
    }

    private static void CopyStream(Stream input, Stream output)
    {
        byte[] buffer = new byte[1024 * 1024];
        int read;
        while ((read = input.Read(buffer, 0, buffer.Length)) > 0)
        {
            output.Write(buffer, 0, read);
        }
    }

    private static string GetRuntimeBase()
    {
        string localAppData = Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData);
        if (string.IsNullOrEmpty(localAppData))
        {
            localAppData = Path.GetTempPath();
        }
        return Path.Combine(localAppData, "TaC9", "V3", "ProtectedRuntime");
    }

    private static string GetWritableRuntimeBase()
    {
        string primary = GetRuntimeBase();
        Exception primaryError;
        if (TryPrepareWritableDirectory(primary, out primaryError))
        {
            return primary;
        }

        string fallback = Path.Combine(Path.GetTempPath(), "TaC9", "V3", "ProtectedRuntime");
        Exception fallbackError;
        if (!string.Equals(primary, fallback, StringComparison.OrdinalIgnoreCase) &&
            TryPrepareWritableDirectory(fallback, out fallbackError))
        {
            return fallback;
        }

        throw new IOException(
            "Windows did not provide a writable per-user folder for the TaC9 protected runtime.",
            primaryError);
    }

    private static bool TryPrepareWritableDirectory(string path, out Exception error)
    {
        string probePath = null;
        try
        {
            Directory.CreateDirectory(path);
            probePath = Path.Combine(path, ".write_" + Guid.NewGuid().ToString("N") + ".tmp");
            using (FileStream probe = new FileStream(probePath, FileMode.CreateNew, FileAccess.Write, FileShare.None))
            {
                probe.WriteByte(0x54);
            }
            File.Delete(probePath);
            error = null;
            return true;
        }
        catch (Exception ex)
        {
            error = ex;
            if (!string.IsNullOrEmpty(probePath)) TryDeleteFile(probePath);
            return false;
        }
    }

    private static void EnsureRuntimeCapacity(string runtimeBase, long cipherLength)
    {
        string root = Path.GetPathRoot(Path.GetFullPath(runtimeBase));
        DriveInfo drive = new DriveInfo(root);
        long required = Math.Max(MinimumRuntimeFreeBytes, cipherLength * 4L);
        if (drive.AvailableFreeSpace < required)
        {
            throw new InsufficientRuntimeStorageException(required, drive.AvailableFreeSpace);
        }
    }

    private static void WriteRuntimeMarker(string stagingRoot, string extractionRoot, string packageTag)
    {
        string normalizedRoot = Path.GetFullPath(extractionRoot).TrimEnd(Path.DirectorySeparatorChar) + Path.DirectorySeparatorChar;
        string[] files = Directory.GetFiles(extractionRoot, "*", SearchOption.AllDirectories);
        Array.Sort(files, StringComparer.OrdinalIgnoreCase);

        List<string> lines = new List<string>(files.Length + 3);
        lines.Add(RuntimeMarkerVersion);
        lines.Add(packageTag);
        lines.Add(files.Length.ToString());
        foreach (string file in files)
        {
            string fullPath = Path.GetFullPath(file);
            if (!fullPath.StartsWith(normalizedRoot, StringComparison.OrdinalIgnoreCase))
            {
                throw new InvalidDataException("The extracted runtime contains an unsafe path.");
            }

            string relativePath = fullPath.Substring(normalizedRoot.Length).Replace(Path.DirectorySeparatorChar, '/');
            lines.Add(new FileInfo(fullPath).Length.ToString() + "|" + relativePath);
        }

        File.WriteAllLines(Path.Combine(stagingRoot, ".ready"), lines.ToArray(), Encoding.UTF8);
    }

    private static string ToHex(byte[] value)
    {
        StringBuilder builder = new StringBuilder(value.Length * 2);
        foreach (byte item in value)
        {
            builder.Append(item.ToString("x2"));
        }
        return builder.ToString();
    }

    private static string CreateLaunchSession()
    {
        byte[] value = new byte[32];
        using (RandomNumberGenerator generator = RandomNumberGenerator.Create())
        {
            generator.GetBytes(value);
        }
        return Convert.ToBase64String(value);
    }

    private static void TrySetHiddenSystem(string directory)
    {
        try
        {
            File.SetAttributes(directory, File.GetAttributes(directory) | FileAttributes.Hidden | FileAttributes.System);
        }
        catch
        {
        }
    }

    private static void TryDeleteFile(string path)
    {
        try
        {
            if (File.Exists(path))
            {
                File.SetAttributes(path, FileAttributes.Normal);
                File.Delete(path);
            }
        }
        catch
        {
        }
    }

    private static void TryDeleteDirectoryWithRetries(string path, int attempts, int delayMilliseconds)
    {
        if (string.IsNullOrEmpty(path))
        {
            return;
        }

        for (int attempt = 0; attempt < attempts; attempt++)
        {
            try
            {
                if (!Directory.Exists(path))
                {
                    return;
                }

                NormalizeAttributes(path);
                Directory.Delete(path, true);
                return;
            }
            catch
            {
                if (attempt + 1 < attempts)
                {
                    Thread.Sleep(delayMilliseconds);
                }
            }
        }
    }

    private static void NormalizeAttributes(string root)
    {
        try
        {
            foreach (string file in Directory.GetFiles(root, "*", SearchOption.AllDirectories))
            {
                try { File.SetAttributes(file, FileAttributes.Normal); } catch { }
            }

            string[] directories = Directory.GetDirectories(root, "*", SearchOption.AllDirectories);
            Array.Reverse(directories);
            foreach (string directory in directories)
            {
                try { File.SetAttributes(directory, FileAttributes.Directory); } catch { }
            }

            File.SetAttributes(root, FileAttributes.Directory);
        }
        catch
        {
        }
    }

    private static bool FixedTimeEquals(byte[] left, byte[] right)
    {
        if (left == null || right == null || left.Length != right.Length)
        {
            return false;
        }

        int difference = 0;
        for (int index = 0; index < left.Length; index++)
        {
            difference |= left[index] ^ right[index];
        }

        return difference == 0;
    }

    private static void SetPhase(string phase)
    {
        CurrentPhase = string.IsNullOrEmpty(phase) ? "unknown" : phase;
    }

    private static FailureInfo ClassifyFailure(Exception exception, string phase)
    {
        if (FindException(exception, typeof(InsufficientRuntimeStorageException)) != null || HasHResult(exception, unchecked((int)0x80070070)))
        {
            return new FailureInfo(
                "T9-DISK-101",
                "There is not enough free space to prepare the protected app. Free at least 1 GB on the Windows drive, then try again.");
        }
        if (FindException(exception, typeof(PathTooLongException)) != null)
        {
            return new FailureInfo(
                "T9-PATH-201",
                "The current Windows profile path is too long for one of the protected app files. Move the TaC9 EXE to a short local path such as C:\\TaC9 and try again.");
        }
        if (FindException(exception, typeof(UnauthorizedAccessException)) != null ||
            FindException(exception, typeof(System.Security.SecurityException)) != null)
        {
            return new FailureInfo(
                "T9-ACCESS-201",
                "Access denied while preparing TaC9. Check Windows Security > Protection history. Leave blocked files in quarantine. Record the detection name and contact TaC9 support before trying again.");
        }
        if (FindException(exception, typeof(InvalidDataException)) != null ||
            FindException(exception, typeof(CryptographicException)) != null ||
            FindException(exception, typeof(EndOfStreamException)) != null)
        {
            return new FailureInfo(
                "T9-PACKAGE-101",
                "The EXE is incomplete or changed after it was packaged. Copy it again from the release folder and verify it against SHA256SUMS.txt.");
        }
        if (FindException(exception, typeof(FileNotFoundException)) != null)
        {
            return new FailureInfo(
                "T9-BLOCK-301",
                "A required TaC9 file is missing. Check Windows Security > Protection history. Leave blocked files in quarantine. Record the detection name and contact TaC9 support before trying again.");
        }
        if (FindException(exception, typeof(Win32Exception)) != null ||
            string.Equals(phase, "launcher-start", StringComparison.OrdinalIgnoreCase))
        {
            return new FailureInfo(
                "T9-START-301",
                "Windows could not start TaC9. Check Windows Security > Protection history. Leave blocked files in quarantine. Record the detection name and contact TaC9 support before trying again.");
        }
        if (FindException(exception, typeof(IOException)) != null)
        {
            return new FailureInfo(
                "T9-IO-201",
                "Windows could not finish writing or replacing the protected runtime. Close every TaC9 window, wait a moment, and try again.");
        }

        return new FailureInfo(
            "T9-START-900",
            "TaC9 encountered an unexpected startup error. The diagnostic log below contains the exact phase and Windows error.");
    }

    private static Exception FindException(Exception exception, Type type)
    {
        Exception current = exception;
        while (current != null)
        {
            if (type.IsAssignableFrom(current.GetType())) return current;
            current = current.InnerException;
        }
        return null;
    }

    private static bool HasHResult(Exception exception, int expected)
    {
        Exception current = exception;
        while (current != null)
        {
            try
            {
                if (System.Runtime.InteropServices.Marshal.GetHRForException(current) == expected) return true;
            }
            catch
            {
            }
            current = current.InnerException;
        }
        return false;
    }

    private static string BuildFailureMessage(FailureInfo failure, string logPath)
    {
        string logDisplay = string.IsNullOrEmpty(logPath)
            ? "The diagnostic log could not be written."
            : logPath;
        return "TaC9 could not start (" + failure.Code + ").\r\n\r\n" +
            failure.UserMessage + "\r\n\r\n" +
            "Diagnostic log:\r\n" + logDisplay + "\r\n\r\n" +
            "Send that log with the matching SHA256SUMS.txt entry if the problem continues.";
    }

    private static string WriteErrorLog(Exception exception, string failureCode, string phase)
    {
        string logPath = null;
        try
        {
            string logDirectory = Path.Combine(
                Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
                "TaC9",
                "Logs");
            if (string.IsNullOrEmpty(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData)))
            {
                logDirectory = Path.Combine(Path.GetTempPath(), "TaC9", "V3", "Logs");
            }
            try
            {
                Directory.CreateDirectory(logDirectory);
            }
            catch
            {
                logDirectory = Path.Combine(Path.GetTempPath(), "TaC9", "V3", "Logs");
                Directory.CreateDirectory(logDirectory);
            }

            logPath = Path.Combine(logDirectory, "ProtectedSuiteV3-" + DateTime.Now.ToString("yyyyMMdd") + ".log");
            StringBuilder record = new StringBuilder();
            record.AppendLine("=== TaC9 protected launcher failure ===");
            record.AppendLine("TimestampUtc=" + DateTime.UtcNow.ToString("o"));
            record.AppendLine("FailureCode=" + failureCode);
            record.AppendLine("Phase=" + phase);
            record.AppendLine("PackagePath=" + Application.ExecutablePath);
            record.AppendLine("PackageLength=" + TryGetFileLength(Application.ExecutablePath));
            record.AppendLine("PackageSHA256=" + TryGetSha256(Application.ExecutablePath));
            record.AppendLine("Windows=" + TryGetWindowsVersion());
            record.AppendLine("OSApi=" + Environment.OSVersion);
            record.AppendLine("CLR=" + Environment.Version);
            record.AppendLine("Process64Bit=" + Environment.Is64BitProcess);
            record.AppendLine("OS64Bit=" + Environment.Is64BitOperatingSystem);
            record.AppendLine("RuntimeBase=" + GetRuntimeBase());
            record.AppendLine("TempPath=" + Path.GetTempPath());
            record.AppendLine("RuntimeFreeBytes=" + TryGetFreeBytes(GetRuntimeBase()));
            record.AppendLine("ExceptionType=" + exception.GetType().FullName);
            record.AppendLine("ExceptionHResult=0x" + System.Runtime.InteropServices.Marshal.GetHRForException(exception).ToString("X8"));
            record.AppendLine("Exception=" + exception);
            record.AppendLine();
            File.AppendAllText(logPath, record.ToString(), Encoding.UTF8);
        }
        catch
        {
            logPath = null;
        }
        return logPath;
    }

    private static string TryGetFileLength(string path)
    {
        try { return new FileInfo(path).Length.ToString(); }
        catch { return "unavailable"; }
    }

    private static string TryGetSha256(string path)
    {
        try
        {
            using (SHA256 sha = SHA256.Create())
            using (FileStream stream = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.Read))
            {
                return ToHex(sha.ComputeHash(stream));
            }
        }
        catch
        {
            return "unavailable";
        }
    }

    private static string TryGetFreeBytes(string path)
    {
        try
        {
            string root = Path.GetPathRoot(Path.GetFullPath(path));
            return new DriveInfo(root).AvailableFreeSpace.ToString();
        }
        catch
        {
            return "unavailable";
        }
    }

    private static string TryGetWindowsVersion()
    {
        try
        {
            using (Microsoft.Win32.RegistryKey key = Microsoft.Win32.Registry.LocalMachine.OpenSubKey(@"SOFTWARE\Microsoft\Windows NT\CurrentVersion"))
            {
                if (key == null) return "unavailable";
                string product = Convert.ToString(key.GetValue("ProductName", "Windows"));
                string displayVersion = Convert.ToString(key.GetValue("DisplayVersion", key.GetValue("ReleaseId", "")));
                string build = Convert.ToString(key.GetValue("CurrentBuildNumber", ""));
                string revision = Convert.ToString(key.GetValue("UBR", ""));
                return (product + " " + displayVersion + " build " + build + "." + revision).Trim();
            }
        }
        catch
        {
            return "unavailable";
        }
    }

    private sealed class FailureInfo
    {
        public readonly string Code;
        public readonly string UserMessage;

        public FailureInfo(string code, string userMessage)
        {
            Code = code;
            UserMessage = userMessage;
        }
    }

    private sealed class InsufficientRuntimeStorageException : IOException
    {
        public InsufficientRuntimeStorageException(long requiredBytes, long availableBytes)
            : base("The protected runtime requires " + requiredBytes + " free bytes, but Windows reported " + availableBytes + " free bytes.")
        {
        }
    }

    private sealed class PayloadDescriptor
    {
        public long CipherOffset;
        public long CipherLength;
        public byte[] InitializationVector;
        public byte[] AuthenticationTag;
    }

    private sealed class BoundedReadStream : Stream
    {
        private readonly Stream inner;
        private readonly long start;
        private readonly long length;
        private long position;

        public BoundedReadStream(Stream innerStream, long offset, long boundedLength)
        {
            inner = innerStream;
            start = offset;
            length = boundedLength;
            position = 0;
            inner.Seek(start, SeekOrigin.Begin);
        }

        public override int Read(byte[] buffer, int offset, int count)
        {
            if (position >= length)
            {
                return 0;
            }

            int permitted = (int)Math.Min(count, length - position);
            int read = inner.Read(buffer, offset, permitted);
            position += read;
            return read;
        }

        public override bool CanRead { get { return true; } }
        public override bool CanSeek { get { return false; } }
        public override bool CanWrite { get { return false; } }
        public override long Length { get { return length; } }

        public override long Position
        {
            get { return position; }
            set { throw new NotSupportedException(); }
        }

        public override void Flush() { }
        public override long Seek(long offset, SeekOrigin origin) { throw new NotSupportedException(); }
        public override void SetLength(long value) { throw new NotSupportedException(); }
        public override void Write(byte[] buffer, int offset, int count) { throw new NotSupportedException(); }

        protected override void Dispose(bool disposing)
        {
            base.Dispose(disposing);
        }
    }
}
