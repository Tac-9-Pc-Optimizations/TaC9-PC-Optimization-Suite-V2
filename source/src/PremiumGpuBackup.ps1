# Capture only: this file contains no driver installation, deletion, profile
# import, display setter, or restart commands. Integrity is not restorability.
function Write-TaC9GpuBackupJson {
    param([Parameter(Mandatory)][string]$Path,[Parameter(Mandatory)]$Value)
    $temporary = $Path + '.' + [guid]::NewGuid().ToString('N') + '.tmp'
    $bytes=[Text.UTF8Encoding]::new($false).GetBytes(($Value | ConvertTo-Json -Depth 32))
    try {
        $stream=[IO.File]::Open($temporary,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
        try { $stream.Write($bytes,0,$bytes.Length);$stream.Flush($true) } finally { $stream.Dispose() }
        if ([IO.File]::Exists($Path)) { [IO.File]::Replace($temporary,$Path,[NullString]::Value) }
        else { [IO.File]::Move($temporary,$Path) }
    } finally { if ([IO.File]::Exists($temporary)) { [IO.File]::Delete($temporary) } }
}

function Assert-TaC9GpuDriverReplacementIdle {
    if (@(Get-Process -Name 'Display Driver Uninstaller','NVCleanstall*','setup' -ErrorAction SilentlyContinue).Count) {
        throw 'Close DDU, NVCleanstall, or the running driver installer before replacing the saved driver record.'
    }
}

function Assert-TaC9GpuDriverRecordRetirementIdentity {
    param([Parameter(Mandatory)][string]$BackupPath)
    $manifestPath=Join-Path $BackupPath 'manifest.json'
    $null=[TaC9.GpuBackupFileApi]::PlainPath($manifestPath)
    $manifest=Get-Content -LiteralPath $manifestPath -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
    if ($manifest.scope -cne 'PreviousDriverVersion') { return }
    $entries=@($manifest.files)
    if ($manifest.schemaVersion -ne 1 -or $manifest.id -cne (Split-Path $BackupPath -Leaf) -or $manifest.status -cne 'CapturedPartial' -or $manifest.canRestore -ne $false -or
        $entries.Count -ne 1 -or $entries[0].path -cne 'inventory.json' -or $entries[0].sha256 -notmatch '^[A-Fa-f0-9]{64}$') {
        throw 'The previous driver record is invalid. Its files were preserved.'
    }
    $inventoryPath=Join-Path $BackupPath 'payload\inventory.json'
    $null=[TaC9.GpuBackupFileApi]::PlainPath($inventoryPath)
    if ((Get-Item -LiteralPath $inventoryPath -ErrorAction Stop).Length -ne [long]$entries[0].bytes -or
        (Get-FileHash -LiteralPath $inventoryPath -Algorithm SHA256 -ErrorAction Stop).Hash -cne $entries[0].sha256) {
        throw 'The previous driver record changed. Its files were preserved.'
    }
    $null=Assert-TaC9GpuRecoveryOwner $BackupPath
    Assert-TaC9GpuRecoveryFiles $BackupPath
    # Extra legacy files are never used to identify or restore this driver.
    # They can be retired only after a verified replacement is durably recorded.
}

function Assert-TaC9GpuCheckpointRetirementAllowed {
    param([Parameter(Mandatory)][string]$BackupPath,[switch]$PublicDriverReplacement)
    if ($PublicDriverReplacement) { Assert-TaC9GpuDriverReplacementIdle }
    $recoveryComplete=$false
    $operationPath=Join-Path $BackupPath 'recovery-operation.json'
    $receiptPath=Join-Path $BackupPath 'recovery-step-results.json'
    $componentRecovery=@('application-folders-restore.json','driver-restore.json','companion-restore.json' | Where-Object { Test-Path -LiteralPath (Join-Path $BackupPath $_) }).Count -gt 0
    if ((-not $PublicDriverReplacement -or $componentRecovery) -and (Test-Path -LiteralPath $operationPath) -and (Test-Path -LiteralPath $receiptPath)) {
        $operation=Get-Content -LiteralPath $operationPath -Raw -ErrorAction Stop | ConvertFrom-Json
        $receipts=Get-Content -LiteralPath $receiptPath -Raw -ErrorAction Stop | ConvertFrom-Json
        $verified=@($receipts.steps | Where-Object stage -EQ 'VerifyingRestore')
        $recoveryComplete=$operation.stage -eq 'Completed' -and $operation.schemaVersion -eq 1 -and $receipts.schemaVersion -eq 1 -and $receipts.operationId -ceq $operation.operationId -and $verified.Count -eq 1 -and $verified[0].result.verified -eq $true -and $verified[0].revision -eq ($operation.revision-1)
    }
    foreach ($name in @('application-folders-restore.json','driver-restore.json','companion-restore.json','recovery-operation.json')) {
        $path=Join-Path $BackupPath $name
        if (-not (Test-Path -LiteralPath $path)) { continue }
        # Install journals are obsolete in the public version-only workflow.
        # Their status or readability cannot lock a verified driver record.
        # Explicit component-recovery data below retains its private safeguards.
        if ($PublicDriverReplacement -and $name -eq 'recovery-operation.json') { continue }
        $journal=Get-Content -LiteralPath $path -Raw -ErrorAction Stop | ConvertFrom-Json
        # Component completion alone is not proof that recovery was successful.
        # The operation coordinator must close its journal after verification.
        if ($name -eq 'application-folders-restore.json' -and $journal.stage -in @('Finalized','Reverted')) { continue }
        if ($name -eq 'recovery-operation.json' -and $journal.stage -in @('Prepared','Completed','CancelledBeforeChanges')) { continue }
        if ($recoveryComplete -and $name -eq 'driver-restore.json' -and $journal.stage -in @('OriginalDriversVerified','AwaitingRestart')) { continue }
        if ($recoveryComplete -and $name -eq 'companion-restore.json' -and $journal.stage -eq 'CompanionInstallersVerified') { continue }
        throw 'An unfinished GPU recovery owns this backup. It cannot be replaced or deleted.'
    }
    foreach ($name in @('registry-before-restore.json','display-before-restore.json','services-before-stop.json')) {
        if (Test-Path -LiteralPath (Join-Path $BackupPath $name)) { throw 'GPU recovery has saved unfinished work. Its backup must be preserved.' }
    }
    if (@(Get-ChildItem -LiteralPath $BackupPath -Directory -Force -Filter 'profile-restore-*' -ErrorAction Stop).Count) { throw 'Unfinished profile recovery must be resolved before replacing the GPU backup.' }
}

function Get-TaC9GpuBackupFiles {
    param([Parameter(Mandatory)][string]$Root)
    $resolved = [IO.Path]::GetFullPath($Root).TrimEnd('\') + '\'
    $directory = [IO.DirectoryInfo]::new($resolved)
    if (-not $directory.Exists) { throw "Backup source does not exist: $resolved" }
    if ($directory.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'Backup folders cannot be links or junctions.' }
    $pending = [Collections.Generic.Queue[string]]::new()
    $pending.Enqueue($resolved)
    while ($pending.Count) {
        foreach ($item in [IO.DirectoryInfo]::new($pending.Dequeue()).GetFileSystemInfos()) {
            if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'Backup contents cannot contain links or junctions.' }
            if ($item -is [IO.DirectoryInfo]) { $pending.Enqueue($item.FullName); continue }
            $relative = $item.FullName.Substring($resolved.Length)
            $stream=[IO.File]::Open($item.FullName,[IO.FileMode]::Open,[IO.FileAccess]::Read,([IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete))
            $algorithm=[Security.Cryptography.SHA256]::Create()
            try {
                $length=$stream.Length
                $hash=[BitConverter]::ToString($algorithm.ComputeHash($stream)).Replace('-','')
                if ($stream.Position -ne $length -or $stream.Length -ne $length) { throw 'A backup source changed while it was being hashed.' }
            }
            finally { $stream.Dispose(); $algorithm.Dispose() }
            [pscustomobject]@{ path=$relative; bytes=[long]$length; sha256=$hash }
        }
    }
}

function Get-TaC9GpuBackupInventory {
    $gpu = @(Get-CimInstance Win32_VideoController -ErrorAction Stop | Where-Object PNPDeviceID -Like 'PCI\VEN_10DE*' | Select-Object Name,PNPDeviceID,DriverVersion)
    if (-not $gpu.Count) { throw 'No NVIDIA GPU was found. No backup was marked complete.' }
    $drivers = @(Get-WindowsDriver -Online -ErrorAction Stop | Where-Object ProviderName -Match '^NVIDIA' | Select-Object Driver,OriginalFileName,ProviderName,ClassName,@{n='Version';e={[string]$_.Version}})
    if (-not $drivers.Count) { throw 'Windows did not return any NVIDIA driver packages.' }
    $devices = @(Get-CimInstance Win32_PnPSignedDriver -ErrorAction Stop | Where-Object DriverProviderName -Match '^NVIDIA' | Select-Object DeviceName,DeviceID,InfName,DriverVersion)
    foreach ($adapter in $gpu) {
        $bound = @($devices | Where-Object { $_.DeviceID -eq $adapter.PNPDeviceID -and $_.DriverVersion -eq $adapter.DriverVersion })
        if ($bound.Count -ne 1 -or $bound[0].InfName -notin @($drivers.Driver)) { throw 'The active GPU driver could not be matched to its installed package.' }
    }
    $programs = foreach ($root in @('HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall','HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall')) {
        if (Test-Path -LiteralPath $root) {
            Get-ChildItem -LiteralPath $root -ErrorAction Stop | ForEach-Object {
                $entry = Get-ItemProperty -LiteralPath $_.PSPath -ErrorAction Stop
                if ($entry.DisplayName -match '^NVIDIA') { [pscustomobject]@{ name=$entry.DisplayName; version=$entry.DisplayVersion; productId=$_.PSChildName; location=$entry.InstallLocation } }
            }
        }
    }
    $apps = @(Get-AppxPackage -AllUsers -ErrorAction Stop | Where-Object Name -Match '^NVIDIACorp\.' | Select-Object Name,@{n='Version';e={[string]$_.Version}},PackageFullName,InstallLocation)
    $os = Get-CimInstance Win32_OperatingSystem -ErrorAction Stop
    $identity=[pscustomobject]@{machineGuid=[string](Get-ItemPropertyValue -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Cryptography' -Name MachineGuid -ErrorAction Stop);userSid=[Security.Principal.WindowsIdentity]::GetCurrent().User.Value}
    foreach ($profile in @(Get-CimInstance Win32_UserProfile -ErrorAction Stop | Where-Object { -not $_.Special -and $_.SID -ne $identity.userSid })) {
        foreach ($relative in @('AppData\Local\NVIDIA Corporation','AppData\Roaming\NVIDIA Corporation','AppData\Local\Packages\NVIDIACorp.NVIDIAControlPanel_56jybvy8sckqj')) {
            if (Test-Path -LiteralPath (Join-Path $profile.LocalPath $relative) -ErrorAction Stop) { throw 'Another Windows account has NVIDIA application data. Complete multi-user recovery is not supported yet, so GPU cleanup is blocked.' }
        }
    }
    [pscustomobject]@{
        gpu=$gpu; driverPackages=$drivers; devices=$devices; programs=@($programs); storeApps=$apps
        identity=$identity;services=@(Get-TaC9GpuServiceInventory)
        windows=[pscustomobject]@{ version=$os.Version; build=$os.BuildNumber; architecture=$os.OSArchitecture }
    }
}

function Export-TaC9GpuBackupDriver {
    param([Parameter(Mandatory)][string]$Inf,[Parameter(Mandatory)][string]$Destination)
    if ($Inf -notmatch '^oem[0-9]+\.inf$') { throw 'Invalid installed driver package name.' }
    if ($Destination.Contains('"')) { throw 'Invalid backup destination.' }
    $start=[Diagnostics.ProcessStartInfo]::new()
    $start.FileName=Join-Path $env:WINDIR 'System32\pnputil.exe'
    $start.Arguments='/export-driver '+$Inf+' "'+$Destination+'"'
    $start.UseShellExecute=$false; $start.CreateNoWindow=$true; $start.WindowStyle='Hidden'
    $start.RedirectStandardOutput=$true; $start.RedirectStandardError=$true
    $process=[Diagnostics.Process]::new(); $process.StartInfo=$start
    try {
        if (-not $process.Start()) { throw 'Windows driver export could not start.' }
        $stdout=$process.StandardOutput.ReadToEndAsync(); $stderr=$process.StandardError.ReadToEndAsync()
        if (-not $process.WaitForExit(120000)) {
            $process.Kill(); $process.WaitForExit()
            throw 'Driver export did not finish within two minutes; the backup remains incomplete.'
        }
        [IO.File]::WriteAllText(($Destination+'.stdout.txt'),$stdout.GetAwaiter().GetResult())
        [IO.File]::WriteAllText(($Destination+'.stderr.txt'),$stderr.GetAwaiter().GetResult())
        if ($process.ExitCode -ne 0) { throw "Windows could not export driver package $Inf (exit $($process.ExitCode))." }
    } finally { $process.Dispose() }
}

function Export-TaC9GpuBackupProfiles {
    param([Parameter(Mandatory)][string]$NpiExecutable,[Parameter(Mandatory)][string]$Destination,[string]$TextDestination)
    if (Test-Path -LiteralPath $Destination) { throw 'A profile capture cannot overwrite an earlier export.' }
    $assembly = [Reflection.Assembly]::LoadFrom((Resolve-Path -LiteralPath $NpiExecutable -ErrorAction Stop).Path)
    $type = $assembly.GetType('nvidiaProfileInspector.Native.NVAPI2.NvapiDrsWrapper', $true)
    $flags = [Reflection.BindingFlags]::Public -bor [Reflection.BindingFlags]::Instance
    $instance = $type.GetProperty('Instance', ([Reflection.BindingFlags]::Public -bor [Reflection.BindingFlags]::Static)).GetValue($null,$null)
    $delegates = @{}
    foreach ($name in @('DRS_CreateSession','DRS_DestroySession','DRS_LoadSettings','DRS_SaveSettingsToFile')) {
        $field = $type.GetField($name,$flags)
        if (-not $field) { throw "The bundled NVAPI wrapper does not expose $name." }
        $delegates[$name] = $field.GetValue($instance)
        if (-not $delegates[$name]) { throw "NVAPI $name is unavailable." }
    }
    if ($TextDestination) {
        if (Test-Path -LiteralPath $TextDestination) { throw 'A text profile capture cannot overwrite an earlier export.' }
        $field=$type.GetField('DRS_SaveSettingsToFileEx',$flags)
        if (-not $field) { throw 'NVAPI text export is unavailable.' }
        $delegates['DRS_SaveSettingsToFileEx']=$field.GetValue($instance)
        if (-not $delegates.DRS_SaveSettingsToFileEx) { throw 'NVAPI text export is unavailable.' }
    }
    $session = [IntPtr]::Zero
    try {
        $arguments = [object[]]@([IntPtr]::Zero)
        $status = $delegates.DRS_CreateSession.DynamicInvoke($arguments)
        $session = [IntPtr]$arguments[0]
        if ([int]$status -ne 0 -or $session -eq [IntPtr]::Zero) { throw "NVAPI session creation failed: $status" }
        $status = $delegates.DRS_LoadSettings.DynamicInvoke([object[]]@($session))
        if ([int]$status -ne 0) { throw "NVAPI profile read failed: $status" }
        $status = $delegates.DRS_SaveSettingsToFile.DynamicInvoke([object[]]@($session,[Text.StringBuilder]::new($Destination)))
        if ([int]$status -ne 0) { throw "NVAPI profile export failed: $status" }
        if ($TextDestination) {
            $status=$delegates.DRS_SaveSettingsToFileEx.DynamicInvoke([object[]]@($session,[Text.StringBuilder]::new($TextDestination)))
            if ([int]$status -ne 0) { throw "NVAPI text export failed: $status" }
        }
    } finally {
        if ($session -ne [IntPtr]::Zero) { [void]$delegates.DRS_DestroySession.DynamicInvoke([object[]]@($session)) }
    }
    if (-not (Test-Path -LiteralPath $Destination -PathType Leaf) -or (Get-Item -LiteralPath $Destination).Length -eq 0) { throw 'NVAPI did not create a nonempty profile export.' }
}

function Test-TaC9GpuBackupIntegrity {
    param([Parameter(Mandatory)][string]$BackupPath)
    try {
        $manifest = Get-Content -LiteralPath (Join-Path $BackupPath 'manifest.json') -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
        if ($manifest.schemaVersion -ne 1 -or $manifest.status -ne 'CapturedPartial' -or $manifest.canRestore -ne $false) { throw 'Unsupported or unfinished backup manifest.' }
        if ([IO.Path]::GetFileName($BackupPath.TrimEnd('\')) -cne [string]$manifest.id) { throw 'Backup identity does not match its folder.' }
        if (-not @($manifest.files).Count) { throw 'The backup contains no verified files.' }
        $actual = @(Get-TaC9GpuBackupFiles -Root (Join-Path $BackupPath 'payload'))
        if ($actual.Count -ne @($manifest.files).Count) { throw 'The backup file count has changed.' }
        $index = @{}
        foreach ($entry in $actual) { $index[$entry.path] = $entry }
        $seen = @{}
        foreach ($expected in $manifest.files) {
            $name = [string]$expected.path
            if ([IO.Path]::IsPathRooted($name) -or $name -match '(^|[\\/])\.\.([\\/]|$)|:' -or $seen.ContainsKey($name)) { throw 'Invalid or duplicate backup path.' }
            $seen[$name] = $true
            if (-not $index.ContainsKey($name) -or $expected.sha256 -notmatch '^[0-9A-Fa-f]{64}$' -or $index[$name].sha256 -cne $expected.sha256 -or [long]$index[$name].bytes -ne [long]$expected.bytes) { throw "Backup file is missing or changed: $name" }
        }
        [pscustomobject]@{ valid=$true; canRestore=$false; fileCount=$actual.Count; reason='Captured files passed integrity checks. Complete GPU recovery is not yet available.' }
    } catch { [pscustomobject]@{ valid=$false; canRestore=$false; fileCount=0; reason=$_.Exception.Message } }
}

function Initialize-TaC9GpuBackupFileApi {
    if ('TaC9.GpuBackupFileApi' -as [type]) { return }
    Add-Type -TypeDefinition @'
using System;
using System.IO;
using System.ComponentModel;
using System.Collections.Generic;
using System.Runtime.InteropServices;
namespace TaC9 {
    public static class GpuBackupFileApi {
        [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
        struct FindData {
            public uint Attributes;
            public System.Runtime.InteropServices.ComTypes.FILETIME Creation, Access, Write;
            public uint SizeHigh, SizeLow, Reserved0, Reserved1;
            [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 260)] public string Name;
            [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 14)] public string Alternate;
        }
        [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)] static extern IntPtr FindFirstFileW(string path, out FindData data);
        [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)] static extern bool FindNextFileW(IntPtr handle, out FindData data);
        [DllImport("kernel32.dll", SetLastError = true)] static extern bool FindClose(IntPtr handle);
        [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)] static extern uint GetFileAttributesW(string path);
        [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)] static extern bool SetFileAttributesW(string path, uint attributes);
        [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)] static extern bool DeleteFileW(string path);
        [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)] static extern bool RemoveDirectoryW(string path);
        const uint Missing = 0xffffffff, Reparse = 0x400, DirectoryFlag = 0x10, ReadOnly = 1;
        static string Extended(string path) { return @"\\?\" + path; }
        static Exception Failure(string path, int error) { return new IOException("Old GPU backup cleanup could not finish for '" + path + "': " + new Win32Exception(error).Message, new Win32Exception(error)); }
        static uint Attributes(string path) {
            uint value = GetFileAttributesW(Extended(path));
            if (value == Missing) throw Failure(path, Marshal.GetLastWin32Error());
            return value;
        }
        public static string PlainPath(string path) {
            string absolute = Path.GetFullPath(path).TrimEnd('\\');
            if (absolute.Length < 4 || absolute[1] != ':' || absolute[2] != '\\' || !Char.IsLetter(absolute[0]))
                throw new IOException("Backup deletion requires a local folder below a drive root.");
            for (string cursor = absolute; !String.IsNullOrEmpty(cursor); cursor = Path.GetDirectoryName(cursor)) {
                if ((Attributes(cursor) & Reparse) != 0) throw new IOException("Backup deletion refused: linked paths are not supported.");
            }
            return absolute;
        }
        public static bool Exists(string path) {
            uint value = GetFileAttributesW(Extended(path));
            if (value != Missing) return true;
            int error = Marshal.GetLastWin32Error();
            if (error == 2 || error == 3) return false;
            throw Failure(path, error);
        }
        public static string[] Tree(string root) {
            root = PlainPath(root);
            if ((Attributes(root) & DirectoryFlag) == 0) throw new IOException("Backup deletion requires a folder.");
            var entries = new List<string>();
            var pending = new Queue<string>(); pending.Enqueue(root);
            while (pending.Count > 0) {
                string folder = pending.Dequeue(); PlainPath(folder);
                FindData data;
                IntPtr handle = FindFirstFileW(Extended(folder + @"\*"), out data);
                if (handle == new IntPtr(-1)) {
                    int error = Marshal.GetLastWin32Error();
                    if (error == 2) continue;
                    throw Failure(folder, error);
                }
                try {
                    do {
                        if (data.Name == "." || data.Name == "..") continue;
                        string path = folder + "\\" + data.Name;
                        if (!path.StartsWith(root + "\\", StringComparison.OrdinalIgnoreCase) || (data.Attributes & Reparse) != 0)
                            throw new IOException("Backup deletion refused: contents contain linked paths or leave the managed folder.");
                        entries.Add(path);
                        if ((data.Attributes & DirectoryFlag) != 0) pending.Enqueue(path);
                    } while (FindNextFileW(handle, out data));
                    int error = Marshal.GetLastWin32Error();
                    if (error != 18) throw Failure(folder, error);
                } finally { FindClose(handle); }
            }
            return entries.ToArray();
        }
        // Preflight the entire tree before changing anything. Each deletion uses
        // an absolute extended path; no recursive PowerShell provider operation.
        public static void RemoveTree(string root) {
            root = PlainPath(root);
            string[] entries = Tree(root);
            var files = new List<string>(); var folders = new List<string>();
            foreach (string path in entries) {
                if ((Attributes(path) & DirectoryFlag) != 0) folders.Add(path); else files.Add(path);
            }
            string inventory = root + @"\payload\inventory.json";
            files.Sort(delegate(string a, string b) {
                int am = String.Equals(a, inventory, StringComparison.OrdinalIgnoreCase) || String.Equals(Path.GetDirectoryName(a), root, StringComparison.OrdinalIgnoreCase) ? 1 : 0;
                int bm = String.Equals(b, inventory, StringComparison.OrdinalIgnoreCase) || String.Equals(Path.GetDirectoryName(b), root, StringComparison.OrdinalIgnoreCase) ? 1 : 0;
                int result = am.CompareTo(bm); return result != 0 ? result : b.Length.CompareTo(a.Length);
            });
            foreach (string path in files) {
                PlainPath(path);
                uint attributes = Attributes(path);
                if ((attributes & ReadOnly) != 0 && !SetFileAttributesW(Extended(path), attributes & ~ReadOnly)) throw Failure(path, Marshal.GetLastWin32Error());
                if (!DeleteFileW(Extended(path))) throw Failure(path, Marshal.GetLastWin32Error());
            }
            folders.Sort(delegate(string a, string b) { return b.Length.CompareTo(a.Length); });
            folders.Add(root);
            foreach (string path in folders) {
                PlainPath(path);
                if (!RemoveDirectoryW(Extended(path))) throw Failure(path, Marshal.GetLastWin32Error());
            }
        }
    }
}
'@ -ErrorAction Stop
}

function Get-TaC9GpuDriverRetirement {
    param([Parameter(Mandatory)][string]$Root)
    Initialize-TaC9GpuBackupFileApi
    $Root=[TaC9.GpuBackupFileApi]::PlainPath($Root)
    $path=Join-Path $Root 'retirement.json'
    if (-not [TaC9.GpuBackupFileApi]::Exists($path)) { return $null }
    $null=[TaC9.GpuBackupFileApi]::PlainPath($path)
    $saved=Get-Content -LiteralPath $path -Raw -ErrorAction Stop | ConvertFrom-Json
    $identity=Get-TaC9GpuRecoveryHostIdentity
    $ids=@($saved.previousIds)
    if ($saved.schemaVersion -ne 1 -or $saved.kind -cne 'PreviousDriverReplacement' -or
        $saved.replacementId -cnotmatch '^[a-f0-9]{32}$' -or -not $ids.Count -or
        @($ids | Where-Object {$_ -cnotmatch '^[a-f0-9]{32}$' -or $_ -ceq $saved.replacementId}).Count -or
        @($ids | Sort-Object -Unique).Count -ne $ids.Count -or
        $saved.identity.machineGuid -ine $identity.machineGuid -or $saved.identity.userSid -cne $identity.userSid) {
        throw 'The saved GPU backup replacement is invalid or belongs to another Windows account. Its files were preserved.'
    }
    $replacement=Join-Path $Root $saved.replacementId
    $null=[TaC9.GpuBackupFileApi]::PlainPath($replacement)
    $verified=Test-TaC9GpuBackupIntegrity $replacement
    if (-not $verified.valid) { throw ('The replacement driver record could not be verified. Old files were preserved. ' + $verified.reason) }
    $manifest=Get-Content -LiteralPath (Join-Path $replacement 'manifest.json') -Raw -ErrorAction Stop | ConvertFrom-Json
    if ($manifest.scope -cne 'PreviousDriverVersion') { throw 'The pending replacement is not a driver-version record.' }
    $null=Assert-TaC9GpuRecoveryOwner $replacement
    Assert-TaC9GpuRecoveryFiles $replacement
    Assert-TaC9GpuCheckpointRetirementAllowed $replacement -PublicDriverReplacement
    $saved
}

function Initialize-TaC9GpuLegacyRetirement {
    param([Parameter(Mandatory)][string]$Root)
    Initialize-TaC9GpuBackupFileApi
    $Root=[TaC9.GpuBackupFileApi]::PlainPath($Root)
    if ([TaC9.GpuBackupFileApi]::Exists((Join-Path $Root 'retirement.json'))) { return }
    $folders=@(Get-ChildItem -LiteralPath $Root -Directory -Force -ErrorAction Stop | Where-Object Name -Match '^[a-f0-9]{32}$')
    if ($folders.Count -lt 2) { return }
    $partial=@($folders | Where-Object {-not [TaC9.GpuBackupFileApi]::Exists((Join-Path $_.FullName 'manifest.json')) -or -not [TaC9.GpuBackupFileApi]::Exists((Join-Path $_.FullName 'payload\inventory.json'))})
    if (-not $partial.Count) { return }
    # Earlier builds could remove ownership metadata before hitting a locked
    # legacy file. Adopt that interrupted replacement only with one intact,
    # owned driver record and recognizable metadata on every old folder.
    $candidates=@()
    foreach ($folder in $folders) {
        $null=[TaC9.GpuBackupFileApi]::PlainPath($folder.FullName)
        $manifestPath=Join-Path $folder.FullName 'manifest.json'
        if (-not [TaC9.GpuBackupFileApi]::Exists($manifestPath)) { continue }
        $null=[TaC9.GpuBackupFileApi]::PlainPath($manifestPath)
        $manifest=Get-Content -LiteralPath $manifestPath -Raw -ErrorAction Stop | ConvertFrom-Json
        if ($manifest.scope -cne 'PreviousDriverVersion' -or -not (Test-TaC9GpuBackupIntegrity $folder.FullName).valid) { continue }
        $null=Assert-TaC9GpuRecoveryOwner $folder.FullName
        Assert-TaC9GpuRecoveryFiles $folder.FullName
        $candidates+=[pscustomobject]@{folder=$folder;manifest=$manifest}
    }
    if ($candidates.Count -ne 1) { throw 'The interrupted old backup cleanup could not be matched to one verified driver record. Its files were preserved.' }
    $replacement=$candidates[0]
    $created=[datetime]::Parse([string]$replacement.manifest.createdUtc).ToUniversalTime()
    $current=Get-TaC9GpuDriverRecordInventory
    $saved=Get-Content -LiteralPath (Join-Path $replacement.folder.FullName 'payload\inventory.json') -Raw -ErrorAction Stop | ConvertFrom-Json
    if (($current.gpu | Sort-Object PNPDeviceID | ConvertTo-Json -Compress) -cne ($saved.gpu | Sort-Object PNPDeviceID | ConvertTo-Json -Compress)) { throw 'The installed driver changed after the interrupted old backup cleanup. Its files were preserved.' }
    Assert-TaC9GpuCheckpointRetirementAllowed $replacement.folder.FullName -PublicDriverReplacement
    $rootOwner=(Get-Acl -LiteralPath $Root -ErrorAction Stop).Owner
    $replacementOwner=(Get-Acl -LiteralPath $replacement.folder.FullName -ErrorAction Stop).Owner
    $previous=@($folders | Where-Object Name -CNE $replacement.folder.Name)
    foreach ($folder in $previous) {
        $manifestPath=Join-Path $folder.FullName 'manifest.json'
        $inventoryPath=Join-Path $folder.FullName 'payload\inventory.json'
        $hasManifest=[TaC9.GpuBackupFileApi]::Exists($manifestPath)
        $hasInventory=[TaC9.GpuBackupFileApi]::Exists($inventoryPath)
        if (-not $hasManifest -and -not $hasInventory) { throw 'An old GPU folder has no remaining ownership metadata. Automatic cleanup refused; the verified driver record was preserved.' }
        if ($hasManifest) {
            $null=[TaC9.GpuBackupFileApi]::PlainPath($manifestPath)
            $manifest=Get-Content -LiteralPath $manifestPath -Raw -ErrorAction Stop | ConvertFrom-Json
            if ($manifest.schemaVersion -ne 1 -or $manifest.id -cne $folder.Name -or $manifest.status -notin @('CapturedPartial','Failed','Capturing') -or $manifest.canRestore -ne $false -or [datetime]::Parse([string]$manifest.createdUtc).ToUniversalTime() -gt $created) { throw 'An old GPU capture is not a recognized earlier backup. Its files were preserved.' }
        } elseif ($folder.CreationTimeUtc -gt $created) { throw 'An unidentified GPU folder is newer than the verified replacement. Its files were preserved.' }
        if ($hasInventory) {
            $null=[TaC9.GpuBackupFileApi]::PlainPath($inventoryPath)
            $null=Assert-TaC9GpuRecoveryOwner $folder.FullName
        } else {
            $owner=(Get-Acl -LiteralPath $folder.FullName -ErrorAction Stop).Owner
            if (-not $owner -or $owner -cne $rootOwner -or $owner -cne $replacementOwner) { throw 'The old GPU folder has different filesystem ownership. Its files were preserved.' }
        }
        Assert-TaC9GpuCheckpointRetirementAllowed $folder.FullName -PublicDriverReplacement
        $null=[TaC9.GpuBackupFileApi]::Tree($folder.FullName)
    }
    Write-TaC9GpuBackupJson (Join-Path $Root 'retirement.json') ([pscustomobject]@{schemaVersion=1;kind='PreviousDriverReplacement';replacementId=$replacement.folder.Name;previousIds=@($previous.Name);identity=$saved.identity;createdUtc=[datetime]::UtcNow.ToString('o')})
}

function Complete-TaC9GpuDriverRetirement {
    param([Parameter(Mandatory)][string]$Root)
    $pending=Get-TaC9GpuDriverRetirement $Root
    if (-not $pending) { return $null }
    $errors=@()
    foreach ($id in @($pending.previousIds)) {
        $path=Join-Path $Root $id
        try { if ([TaC9.GpuBackupFileApi]::Exists($path)) { Remove-TaC9ManagedGpuBackup -Root $Root -BackupPath $path } }
        catch { $errors+=$_.Exception.Message }
    }
    if (-not $errors.Count) { [IO.File]::Delete((Join-Path $Root 'retirement.json')) }
    [pscustomobject]@{backupPath=(Join-Path $Root $pending.replacementId);retentionComplete=($errors.Count -eq 0);retentionErrors=$errors}
}

function Remove-TaC9ManagedGpuBackup {
    param([Parameter(Mandatory)][string]$Root,[Parameter(Mandatory)][string]$BackupPath)
    $absoluteRoot = [IO.Path]::GetFullPath($Root).TrimEnd('\')
    $absoluteTarget = [IO.Path]::GetFullPath($BackupPath).TrimEnd('\')
    $id = [IO.Path]::GetFileName($absoluteTarget)
    if ([IO.Path]::GetDirectoryName($absoluteTarget) -ine $absoluteRoot -or $id -cnotmatch '^[a-f0-9]{32}$') { throw 'Backup deletion refused: the folder is outside the managed backup root.' }
    Initialize-TaC9GpuBackupFileApi
    $null=[TaC9.GpuBackupFileApi]::PlainPath($absoluteRoot)
    $null=[TaC9.GpuBackupFileApi]::PlainPath($absoluteTarget)
    # A durable replacement journal permits retries even if a previous attempt
    # reached the final metadata removals before a file-system error or shutdown.
    $pending=Get-TaC9GpuDriverRetirement $absoluteRoot
    $retiring=$pending -and $id -cin @($pending.previousIds)
    $manifestPath=Join-Path $absoluteTarget 'manifest.json'
    if ([TaC9.GpuBackupFileApi]::Exists($manifestPath)) {
        $null=[TaC9.GpuBackupFileApi]::PlainPath($manifestPath)
        $manifest=Get-Content -LiteralPath $manifestPath -Raw -ErrorAction Stop | ConvertFrom-Json
        if ($manifest.schemaVersion -ne 1 -or $manifest.id -cne $id -or $manifest.status -notin @('CapturedPartial','Failed','Capturing') -or $manifest.canRestore -ne $false) { throw 'Backup deletion refused: this is not a recognized capture.' }
    } elseif (-not $retiring) { throw 'Backup deletion refused: the capture manifest is missing.' }
    Assert-TaC9GpuCheckpointRetirementAllowed $absoluteTarget -PublicDriverReplacement:([bool]$retiring)
    [TaC9.GpuBackupFileApi]::RemoveTree($absoluteTarget)
}

function Invoke-TaC9GpuBackupCaptureCore {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Root,[Parameter(Mandatory)][string]$NpiExecutable,[string]$SourceInstaller)
    $ErrorActionPreference = 'Stop'
    $id = [guid]::NewGuid().ToString('N')
    $folder = Join-Path ([IO.Path]::GetFullPath($Root)) $id
    [void](New-Item -ItemType Directory -Path $folder)
    $payload = Join-Path $folder 'payload'
    [void](New-Item -ItemType Directory -Path $payload)
    $manifest = [ordered]@{ schemaVersion=1; id=$id; createdUtc=[datetime]::UtcNow.ToString('o'); status='Capturing'; canRestore=$false; files=@(); missing=@('Original full driver installer','NVIDIA application installers and saved data','Complete display settings restoration','Exact profile restoration and end-to-end recovery verification'); error=$null }
    $manifestPath = Join-Path $folder 'manifest.json'
    Write-TaC9GpuBackupJson $manifestPath $manifest
    try {
        $inventory = Get-TaC9GpuBackupInventory
        if (@($inventory.services | Where-Object {$_.name -eq 'NVDisplay.ContainerLocalSystem' -and $_.state -ne 'Running'}).Count) { throw 'The NVIDIA container service must be running for complete profile backup and recovery verification.' }
        Write-TaC9GpuBackupJson (Join-Path $payload 'inventory.json') $inventory
        $resourceResult=Export-TaC9GpuRecoveryResources -Inventory $inventory -Destination (Join-Path $payload 'recovery-resources') -NpiExecutable $NpiExecutable -SourceInstaller $SourceInstaller
        $manifest.recoveryResources=$resourceResult
        foreach ($driver in $inventory.driverPackages) {
            if ([string]$driver.Driver -notmatch '^oem[0-9]+\.inf$') { throw 'Invalid driver inventory.' }
            $destination = Join-Path $payload ('drivers\' + $driver.Driver)
            [void](New-Item -ItemType Directory -Path $destination -Force)
            $source = Split-Path ([string]$driver.OriginalFileName) -Parent
            $before = @(Get-TaC9GpuBackupFiles -Root $source)
            Export-TaC9GpuBackupDriver -Inf $driver.Driver -Destination $destination
            # PnPUtil omits the installed INF's compiled companion. Preserve that
            # file too, rather than weakening the exact source/export comparison.
            $compiledName = [IO.Path]::ChangeExtension([IO.Path]::GetFileName([string]$driver.OriginalFileName), '.PNF')
            $compiledSource = Join-Path $source $compiledName
            $compiledTarget = Join-Path $destination $compiledName
            if ((Test-Path -LiteralPath $compiledSource -PathType Leaf) -and -not (Test-Path -LiteralPath $compiledTarget)) {
                Copy-Item -LiteralPath $compiledSource -Destination $compiledTarget -ErrorAction Stop
            }
            $exported = @(Get-TaC9GpuBackupFiles -Root $destination | Sort-Object path)
            $after = @(Get-TaC9GpuBackupFiles -Root $source | Sort-Object path)
            $expected = @($before | Sort-Object path)
            $baselineJson = ConvertTo-Json -InputObject $expected -Compress
            if ($baselineJson -cne (ConvertTo-Json -InputObject $after -Compress) -or $baselineJson -cne (ConvertTo-Json -InputObject $exported -Compress)) { throw 'Driver files changed during capture or the export is incomplete.' }
        }
        Export-TaC9GpuBackupProfiles -NpiExecutable $NpiExecutable -Destination (Join-Path $payload 'profiles.nvapi') -TextDestination (Join-Path $payload 'profiles.txt')
        $manifest.profileContentFingerprint=Get-TaC9GpuProfileContentFingerprint (Join-Path $payload 'profiles.txt')
        Export-TaC9GpuApplicationState -Destination (Join-Path $payload 'application-state')
        Export-TaC9GpuDisplayState -Destination (Join-Path $payload 'display-state')
        $current = Get-TaC9GpuBackupInventory
        if (($inventory | ConvertTo-Json -Depth 12 -Compress) -cne ($current | ConvertTo-Json -Depth 12 -Compress)) { throw 'The GPU configuration changed during capture. Take a fresh backup before proceeding.' }
        $manifest.files = @(Get-TaC9GpuBackupFiles -Root $payload | Sort-Object path)
        $manifest.status = 'CapturedPartial'
        Write-TaC9GpuBackupJson $manifestPath $manifest
        $verification = Test-TaC9GpuBackupIntegrity -BackupPath $folder
        if (-not $verification.valid) { throw $verification.reason }
        $preview = Test-TaC9GpuProfileRestorePreview -BackupPath $folder -NpiExecutable $NpiExecutable -WorkingDirectory (Join-Path $folder 'verification')
        if (-not $preview.previewMatchesBackup -or -not $preview.textMatchesBackup -or -not $preview.liveProfilesUnchanged -or -not $preview.liveMatchesBackup) { throw 'The saved NVIDIA profiles did not pass the isolated restore preview.' }
        $manifest.profilePreview=$preview
        Write-TaC9GpuBackupJson $manifestPath $manifest
        # Keep the previous verified capture until replacement integrity passes.
        # Unknown folders and future, fully-restorable formats are never removed.
        $retentionErrors = @()
        foreach ($old in @(Get-ChildItem -LiteralPath $Root -Directory -Force -ErrorAction Stop)) {
            if ($old.FullName -ieq $folder -or $old.Name -notmatch '^[a-f0-9]{32}$') { continue }
            try { Remove-TaC9ManagedGpuBackup -Root $Root -BackupPath $old.FullName }
            catch { $retentionErrors += $_.Exception.Message }
        }
        if ($retentionErrors.Count) {
            # Never discard the newly verified capture if retiring an old folder
            # fails. Surface the failure instead of claiming retention succeeded.
            return [pscustomobject]@{ backupPath=$folder; status=$manifest.status; canRestore=$false; verification=$verification; missing=$manifest.missing; retentionComplete=$false; retentionErrors=$retentionErrors }
        }
        [pscustomobject]@{ backupPath=$folder; status=$manifest.status; canRestore=$false; verification=$verification; missing=$manifest.missing; retentionComplete=$true; retentionErrors=@() }
    } catch {
        $manifest.status = 'Failed'; $manifest.error=$_.Exception.Message
        Write-TaC9GpuBackupJson $manifestPath $manifest
        $failureMessage = $_.Exception.Message
        Write-TaC9GpuBackupJson (Join-Path $Root 'last-failure.json') ([pscustomobject]@{ id=$id; failedUtc=[datetime]::UtcNow.ToString('o'); error=$failureMessage })
        try { Remove-TaC9ManagedGpuBackup -Root $Root -BackupPath $folder }
        catch { throw "GPU backup failed: $failureMessage Temporary backup cleanup also needs attention: $($_.Exception.Message)" }
        throw "GPU backup capture failed. The previous backup was kept. $failureMessage"
    }
}

function New-TaC9GpuBackupCapture {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Root,[Parameter(Mandatory)][string]$NpiExecutable,[string]$SourceInstaller)
    $absoluteRoot = [IO.Path]::GetFullPath($Root)
    [void](New-Item -ItemType Directory -Path $absoluteRoot -Force -ErrorAction Stop)
    if ((Get-Item -LiteralPath $absoluteRoot -Force).Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'Backup roots cannot be links or junctions.' }
    $lock = $null
    try {
        # Serialize capture and retirement so concurrent runs cannot delete each
        # other's backup. A crash releases the handle; the small lock file remains.
        $lock = [IO.File]::Open((Join-Path $absoluteRoot 'capture.lock'),[IO.FileMode]::OpenOrCreate,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)
        foreach ($existing in @(Get-ChildItem -LiteralPath $absoluteRoot -Directory -Force -ErrorAction Stop | Where-Object Name -Match '^[a-f0-9]{32}$')) {
            Assert-TaC9GpuCheckpointRetirementAllowed $existing.FullName
        }
        Invoke-TaC9GpuBackupCaptureCore -Root $absoluteRoot -NpiExecutable $NpiExecutable -SourceInstaller $SourceInstaller
    } finally { if ($lock) { $lock.Dispose() } }
}

# Public driver rollback records identifiers only. No driver exports, downloads,
# registry/application data, profiles, or display capture occur here.
function Get-TaC9GpuDriverRecordInventory {
    $gpu=@(Get-CimInstance Win32_VideoController -ErrorAction Stop | Where-Object PNPDeviceID -Like 'PCI\VEN_10DE*' | Select-Object Name,PNPDeviceID,DriverVersion)
    $versions=@($gpu.DriverVersion | Sort-Object -Unique)
    if(-not $gpu.Count -or $versions.Count -ne 1 -or $versions[0] -notmatch '^\d+\.\d+\.\d+\.\d+$') {throw 'Windows could not identify one installed NVIDIA driver version. Cleanup has not started.'}
    $null=Get-TaC9NvidiaPublicVersion $versions[0]
    [pscustomobject]@{gpu=$gpu;identity=(Get-TaC9GpuRecoveryHostIdentity)}
}

function New-TaC9GpuPreviousDriverRecord {
    param([Parameter(Mandatory)][string]$Root, [object[]]$ExpectedGpu=@())
    function Assert-ExpectedDriverInventory($Inventory) {
        if (-not $ExpectedGpu.Count) { return }
        $expected=@($ExpectedGpu | Sort-Object PNPDeviceID | ForEach-Object { ([string]$_.PNPDeviceID).ToUpperInvariant()+'|'+[string]$_.DriverVersion })
        $detected=@($Inventory.gpu | Sort-Object PNPDeviceID | ForEach-Object { ([string]$_.PNPDeviceID).ToUpperInvariant()+'|'+[string]$_.DriverVersion })
        if ((ConvertTo-Json -InputObject $expected -Compress) -cne (ConvertTo-Json -InputObject $detected -Compress)) {
            throw 'Windows driver inventories disagree. The previous driver record was kept; cleanup has not started.'
        }
    }
    Assert-TaC9GpuDriverReplacementIdle
    if ($ExpectedGpu.Count) { Assert-ExpectedDriverInventory (Get-TaC9GpuDriverRecordInventory) }
    $Root=[IO.Path]::GetFullPath($Root)
    [void](New-Item -ItemType Directory -Path $Root -Force -ErrorAction Stop)
    $null=Assert-TaC9GpuPlainPath $Root
    $lock=[IO.File]::Open((Join-Path $Root 'capture.lock'),[IO.FileMode]::OpenOrCreate,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)
    try {
        Initialize-TaC9GpuLegacyRetirement $Root
        # Finish an interrupted replacement first. Do not accumulate a new
        # record on every retry while an older copied file remains locked.
        $resumed=Complete-TaC9GpuDriverRetirement $Root
        if ($resumed -and -not $resumed.retentionComplete) {
            return [pscustomobject]@{backupPath=$resumed.backupPath;status='DriverVersionSaved';canRestore=$true;verification=(Test-TaC9GpuBackupIntegrity $resumed.backupPath);missing=@();retentionComplete=$false;retentionErrors=@($resumed.retentionErrors)}
        }
        if ($resumed) {
            $current=Get-TaC9GpuDriverRecordInventory
            Assert-ExpectedDriverInventory $current
            $saved=Get-Content -LiteralPath (Join-Path $resumed.backupPath 'payload\inventory.json') -Raw -ErrorAction Stop | ConvertFrom-Json
            if (($current.gpu | Sort-Object PNPDeviceID | ConvertTo-Json -Compress) -ceq ($saved.gpu | Sort-Object PNPDeviceID | ConvertTo-Json -Compress)) {
                return [pscustomobject]@{backupPath=$resumed.backupPath;status='DriverVersionSaved';canRestore=$true;verification=(Test-TaC9GpuBackupIntegrity $resumed.backupPath);missing=@();retentionComplete=$true;retentionErrors=@()}
            }
        }
        $old=@(Get-ChildItem -LiteralPath $Root -Directory -Force | Where-Object Name -Match '^[a-f0-9]{32}$')
        foreach($item in $old) {
            $null=[TaC9.GpuBackupFileApi]::PlainPath($item.FullName)
            $null=[TaC9.GpuBackupFileApi]::PlainPath((Join-Path $item.FullName 'payload\inventory.json'))
            $null=Assert-TaC9GpuRecoveryOwner $item.FullName
            Assert-TaC9GpuDriverRecordRetirementIdentity $item.FullName
            Assert-TaC9GpuCheckpointRetirementAllowed $item.FullName -PublicDriverReplacement
        }
        # Validate detection before creating a replacement directory.
        $inventory=Get-TaC9GpuDriverRecordInventory
        Assert-ExpectedDriverInventory $inventory
        $id=[guid]::NewGuid().ToString('N')
        $folder=Join-Path $Root $id
        $payload=Join-Path $folder 'payload'
        [void](New-Item -ItemType Directory -Path $payload -Force -ErrorAction Stop)
        $manifest=[ordered]@{schemaVersion=1;id=$id;createdUtc=[datetime]::UtcNow.ToString('o');status='Capturing';canRestore=$false;scope='PreviousDriverVersion';files=@();missing=@();error=$null}
        try {
            Write-TaC9GpuBackupJson (Join-Path $folder 'manifest.json') $manifest
            Write-TaC9GpuBackupJson (Join-Path $payload 'inventory.json') $inventory
            $manifest.files=@(Get-TaC9GpuBackupFiles $payload)
            $manifest.status='CapturedPartial'
            Write-TaC9GpuBackupJson (Join-Path $folder 'manifest.json') $manifest
            $verification=Test-TaC9GpuBackupIntegrity $folder
            if(-not $verification.valid) {throw $verification.reason}
            Assert-TaC9GpuRecoveryFiles $folder
            $null=Assert-TaC9GpuRecoveryOwner $folder
        } catch {
            # Leave the previous valid record untouched if replacement fails.
            if(Test-Path -LiteralPath (Join-Path $folder 'manifest.json')) {Remove-TaC9ManagedGpuBackup -Root $Root -BackupPath $folder}
            throw
        }
        $errors=@()
        if ($old.Count) {
            # Publish intent only after verification; it contains owned direct
            # child IDs, never arbitrary deletion paths. Keep it until cleanup
            # finishes so missing metadata cannot strand a partial retirement.
            try {
                Write-TaC9GpuBackupJson (Join-Path $Root 'retirement.json') ([pscustomobject]@{schemaVersion=1;kind='PreviousDriverReplacement';replacementId=$id;previousIds=@($old.Name);identity=$inventory.identity;createdUtc=[datetime]::UtcNow.ToString('o')})
            } catch {
                $failure=$_
                Remove-TaC9ManagedGpuBackup -Root $Root -BackupPath $folder
                throw $failure
            }
            $retirement=Complete-TaC9GpuDriverRetirement $Root
            $errors=@($retirement.retentionErrors)
        }
        [pscustomobject]@{backupPath=$folder;status='DriverVersionSaved';canRestore=$true;verification=$verification;missing=@();retentionComplete=($errors.Count -eq 0);retentionErrors=$errors}
    } finally {$lock.Dispose()}
}
