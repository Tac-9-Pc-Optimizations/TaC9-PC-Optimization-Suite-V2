# Offline fixture. No production keys, installer processes or network access.
[CmdletBinding()]
param()
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 2
if ($PSVersionTable.PSEdition -ne 'Desktop') { throw 'Run in Windows PowerShell 5.1.' }
$project = Split-Path -Parent $PSScriptRoot
. (Join-Path $project 'tools\Protect-TaC9Package.ps1')
$checks = 0
function Assert-SignedInput([bool]$Passed, [string]$Description) {
    if (-not $Passed) { throw "Failed: $Description" }
    $script:checks++
}
function Test-InputRejected([scriptblock]$Action) {
    try { & $Action | Out-Null } catch { return $true }
    return $false
}
$base = [IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')
$folder = Join-Path $base ('TaC9-VerifyUpdater-' + [guid]::NewGuid().ToString('N'))
$payload = Join-Path $folder 'payload'
$root = Join-Path $payload 'TaC9'
$app = Join-Path $root 'Apps\AppUpdater'
$stub = Join-Path $folder 'test.stub'
$generated = Join-Path $folder 'integrity.cs'
$public = Join-Path $folder 'test-public.xml'
$private = Join-Path $folder 'keys\test-private.xml'
$zip = Join-Path $folder 'test.zip'
$null = New-Item -ItemType Directory -Path $folder
try {
    $null = New-Item -ItemType Directory -Path (Split-Path -Parent $private)
    & (Join-Path $project 'tools\Stage-V3-AppUpdater.ps1') -ProjectRoot $project -PackageRoot $root -OutputPath (Join-Path $folder 'prepared.ps1') | Out-Null
    # The two EXE fixtures are inert text, only their names and hashes matter.
    [IO.File]::WriteAllText($stub,'fixture stub')
    [IO.File]::WriteAllText((Join-Path $root 'TaC9 Premium Gateway.exe'),'fixture gateway')
    [IO.File]::WriteAllText((Join-Path $app 'TaC9 App Updater Engine.exe'),'fixture engine')
    [IO.File]::WriteAllLines((Join-Path $app 'TaC9 App Updater Engine.exe.config'), [string[]]@(
        '<?xml version="1.0" encoding="utf-8" ?>',
        '<configuration><startup><supportedRuntime version="v4.0" sku=".NETFramework,Version=v4.7" /></startup><System.Windows.Forms.ApplicationConfigurationSection><add key="DpiAwareness" value="PerMonitorV2" /></System.Windows.Forms.ApplicationConfigurationSection></configuration>'
    ),[Text.UTF8Encoding]::new($true))
    $key = [Security.Cryptography.RSACryptoServiceProvider]::new(2048)
    try {
        $key.PersistKeyInCsp = $false
        [IO.File]::WriteAllText($public,$key.ToXmlString($false))
        [IO.File]::WriteAllText($private,$key.ToXmlString($true))
    } finally { $key.Dispose() }
    $null = New-TaC9GeneratedIntegritySource -TemplatePath (Join-Path $project 'src\PremiumPackageIntegrity.cs') -PublicKeyPath $public -OutputPath $generated
    $signed = New-TaC9SignedIntegrityManifest -PackageRoot $root -LauncherStub $stub -PublicKeyPath $public -PrivateKeyPath $private -Version '0.0.0.1'
    $id = $signed.BuildId
    Assert-SignedInput ($signed.ProtectedFileCount -eq 31) 'two scripts, engine and config, 26 module inputs and gateway covered'
    $source = [IO.File]::ReadAllText($generated) + @'

public static class UpdaterFixture
{
    public static bool Verify(string root) {
        string id, error;
        return TaC9PackageIntegrity.TryVerifyRuntimeOnly(root, out id, out error);
    }
    public static bool VerifyZip(string zip, string stub) {
        string id, error;
        return TaC9PackageIntegrity.TryVerifyArchive(zip, stub, new FileInfo(stub).Length, out id, out error);
    }
    public static IDisposable Acquire(string root, string id) {
        return TaC9PackageIntegrity.LockVerifiedAppUpdater(root, id);
    }
    public static bool Blocked(string root, string id) {
        try { using (Acquire(root, id)) return false; }
        catch (InvalidDataException) { return true; }
    }
}
'@
    Add-Type -AssemblyName System.IO.Compression,System.IO.Compression.FileSystem
    Add-Type -TypeDefinition $source -ReferencedAssemblies 'System.dll','System.Core.dll','System.IO.Compression.dll','System.IO.Compression.FileSystem.dll'
    Assert-SignedInput ([UpdaterFixture]::Verify($root)) 'valid runtime'
    Assert-SignedInput ([UpdaterFixture]::Blocked($root,[guid]::NewGuid().ToString())) 'different signed build'
    Assert-SignedInput ([UpdaterFixture]::Blocked($root,'')) 'missing build identity'
    $lease = [UpdaterFixture]::Acquire($root,$id)
    try {
        foreach ($item in (Get-ChildItem -LiteralPath $root -File -Recurse -Force | Where-Object Name -notlike '.tac9-*')) {
            Assert-SignedInput ((Get-FileHash -LiteralPath $item.FullName).Hash.Length -eq 64) "reader allowed $($item.Name)"
            Assert-SignedInput (Test-InputRejected { [IO.File]::OpenWrite($item.FullName).Dispose() }) "writer blocked $($item.Name)"
        }
    } finally { $lease.Dispose() }
    foreach ($relative in 'TaC9 App Updater Engine.exe.config','PremiumAppUpdater.ps1','PremiumAppUpdaterWorker.ps1','Microsoft.WinGet.Client\Format.ps1xml',
                           'Microsoft.WinGet.Client\Microsoft.WinGet.Client.psd1','Microsoft.WinGet.Client\LICENSE',
                           'Microsoft.WinGet.Client\net48\Microsoft.WinGet.Client.Cmdlets.dll','Microsoft.WinGet.Client\tac9-engine-manifest.json') {
        $file = Join-Path $app $relative
        $bytes = [IO.File]::ReadAllBytes($file)
        $bytes[0] = $bytes[0] -bxor 1
        [IO.File]::WriteAllBytes($file,$bytes)
        Assert-SignedInput (Test-InputRejected { Assert-TaC9UpdaterSigningInputs $root }) "signing rejects $relative"
        Assert-SignedInput (-not [UpdaterFixture]::Verify($root)) "runtime rejects $relative"
        Assert-SignedInput ([UpdaterFixture]::Blocked($root,$id)) "dispatch rejects $relative"
        $bytes[0] = $bytes[0] -bxor 1
        [IO.File]::WriteAllBytes($file,$bytes) # also verifies release of read locks on failure
    }
    [IO.Compression.ZipFile]::CreateFromDirectory($payload,$zip,[IO.Compression.CompressionLevel]::NoCompression,$false)
    Assert-SignedInput ([UpdaterFixture]::VerifyZip($zip,$stub)) 'valid archive'
    $archive = [IO.Compression.ZipFile]::Open($zip,[IO.Compression.ZipArchiveMode]::Update)
    try { $null = $archive.CreateEntry('TaC9/Apps/AppUpdater/extra.ps1') } finally { $archive.Dispose() }
    Assert-SignedInput (-not [UpdaterFixture]::VerifyZip($zip,$stub)) 'unsigned archive addition'
    $extra = Join-Path $app 'Microsoft.WinGet.Client\extra.ps1'
    [IO.File]::WriteAllText($extra,'fixture')
    Assert-SignedInput (Test-InputRejected { Assert-TaC9UpdaterSigningInputs $root }) 'unsigned signing addition'
    Assert-SignedInput ([UpdaterFixture]::Blocked($root,$id)) 'unsigned runtime addition'
    [IO.File]::Delete($extra)
    [IO.File]::Delete((Join-Path $app 'PremiumAppUpdaterWorker.ps1'))
    Assert-SignedInput ([UpdaterFixture]::Blocked($root,$id)) 'missing worker'
    Assert-SignedInput (Test-InputRejected { Assert-TaC9UpdaterSigningInputs $root }) 'missing signing input'
    "Passed $checks App Updater integrity checks with $($signed.ProtectedFileCount) signed files."
} finally {
    $resolved = (Resolve-Path -LiteralPath $folder).Path
    if ($resolved -ne $folder -or (Split-Path -Parent $resolved) -ne $base -or (Split-Path -Leaf $resolved) -notmatch '^TaC9-VerifyUpdater-[a-f0-9]{32}$' -or
        ((Get-Item -LiteralPath $folder).Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw 'Unexpected test folder.' }
    Remove-Item -LiteralPath $resolved -Recurse -Force
}
