[CmdletBinding()]
param(
    [Parameter(Mandatory=$true)][string]$OutputDirectory,
    [switch]$UseSourceArtwork
)
$ErrorActionPreference = 'Stop'
$project = Split-Path $PSScriptRoot -Parent
$runtime = Join-Path $project 'build\v3\payload\TaC9'
$script:proof = [ordered]@{}
$script:checks = 0
function Assert-Check($condition, [string]$message) {
    if (-not $condition) { throw $message }
    $script:checks++
}
$fixtureSource = ([IO.File]::ReadAllText((Join-Path $project 'src\PremiumDesktopIcons.cs'))) + @'
public static class DesktopIconFixture
{
    public static bool RefreshExecutable(string path) { return TaC9.PremiumSuite.PremiumDesktopIcons.RefreshLauncherImage(path); }
    public static void Notify(string path) { TaC9.PremiumSuite.PremiumDesktopIcons.Notify(path); }
    [StructLayout(LayoutKind.Sequential, CharSet=CharSet.Unicode)] private struct FileInfo
    {
        public IntPtr Icon; public int Index; public uint Attributes;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst=260)] public string DisplayName;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst=80)] public string TypeName;
    }
    [DllImport("shell32.dll", CharSet=CharSet.Unicode)] private static extern IntPtr SHGetFileInfoW(string path, uint attributes, out FileInfo info, uint size, uint flags);
    [DllImport("user32.dll")] private static extern bool DestroyIcon(IntPtr icon);
    [DllImport("user32.dll", CharSet=CharSet.Unicode, ExactSpelling=true)]
    private static extern uint PrivateExtractIconsW(string path, int index, int width, int height,
        out IntPtr icon, IntPtr ids, uint count, uint flags);
    public static string ResourcePixels(string path, int size)
    {
        IntPtr handle;
        if (PrivateExtractIconsW(path, 0, size, size, out handle, IntPtr.Zero, 1, 0) != 1 || handle == IntPtr.Zero)
            throw new InvalidOperationException("Windows could not extract " + size + "px from " + path);
        try {
            using (var pixels = System.Drawing.Icon.FromHandle(handle).ToBitmap())
            using (var buffer = new MemoryStream())
            using (var sha = SHA256.Create()) {
                if (pixels.Width != size || pixels.Height != size || pixels.GetPixel(0, 0).A != 0 ||
                    pixels.GetPixel(size / 2, size / 2).A < 250)
                    throw new InvalidOperationException("Unexpected size or opacity in " + size + "px frame");
                pixels.Save(buffer, System.Drawing.Imaging.ImageFormat.Png);
                return BitConverter.ToString(sha.ComputeHash(buffer.ToArray()));
            }
        } finally { DestroyIcon(handle); }
    }
    public static string ShellPixels(string path, bool small)
    {
        FileInfo info;
        if (SHGetFileInfoW(path, 0, out info, (uint)Marshal.SizeOf(typeof(FileInfo)), 0x100u | (small ? 1u : 0u)) == IntPtr.Zero ||
            info.Icon == IntPtr.Zero) throw new InvalidOperationException("Shell extraction failed for " + path);
        try {
            using (var pixels = System.Drawing.Icon.FromHandle(info.Icon).ToBitmap())
            using (var buffer = new MemoryStream())
            using (var sha = SHA256.Create()) {
                pixels.Save(buffer, System.Drawing.Imaging.ImageFormat.Png);
                return BitConverter.ToString(sha.ComputeHash(buffer.ToArray()));
            }
        } finally { DestroyIcon(info.Icon); }
    }
    public static string[] Run(string exe, string runtime, string theme, string desktop, string common, string profile)
    {
        var paths = new System.Collections.Generic.List<string>();
        TaC9.PremiumSuite.PremiumDesktopIcons.Sync(exe, runtime, theme, desktop, common, profile, paths.Add);
        return paths.ToArray();
    }
    public static int HandlerRefreshes(string exe, string runtime, string theme, string desktop, string common, string profile)
    {
        int count = 0;
        TaC9.PremiumSuite.PremiumDesktopIcons.Sync(exe, runtime, theme, desktop, common, profile,
            delegate(string path) {}, delegate { count++; });
        return count;
    }
}
'@
Add-Type -ReferencedAssemblies System.dll,System.Core.dll,System.Drawing.dll -TypeDefinition $fixtureSource
$root = Join-Path ([IO.Path]::GetTempPath()) ('tac9-icons-fixture-' + [guid]::NewGuid().ToString('N'))
$desktop = Join-Path $root 'OneDrive\Bureau'
$common = Join-Path $root 'Public\Desktop'
$profile = Join-Path $root 'Profile\Local'
$null = [IO.Directory]::CreateDirectory($desktop)
$null = [IO.Directory]::CreateDirectory($common)
$exe = Join-Path $desktop 'Renamed suite.exe'
$otherExe = Join-Path $root 'Other app.exe'
[IO.File]::WriteAllBytes($exe,[byte[]](77,90))
[IO.File]::WriteAllBytes($otherExe,[byte[]](77,90))
$shell = New-Object -ComObject WScript.Shell
function New-TestLink([string]$directory, [string]$label, [string]$target, [string]$icon) {
    $file = Join-Path $directory ($label + '.lnk')
    $s = $shell.CreateShortcut($file)
    $s.TargetPath = $target
    $s.Arguments = '--retained "fixture space"'
    $s.WorkingDirectory = $root
    $s.Description = 'Preserve my shortcut settings'
    $s.WindowStyle = 7
    if ($icon) { $s.IconLocation = $icon }
    $s.Save()
    [void][Runtime.InteropServices.Marshal]::FinalReleaseComObject($s)
    return $file
}
function Read-Link([string]$file) {
    $s = $shell.CreateShortcut($file)
    try { return [pscustomobject]@{target=$s.TargetPath; args=$s.Arguments; wd=$s.WorkingDirectory; icon=($s.IconLocation -replace ',\s*0$',''); description=$s.Description; window=$s.WindowStyle} }
    finally { [void][Runtime.InteropServices.Marshal]::FinalReleaseComObject($s) }
}
function Hash([string]$path) { return (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash }
try {
    if ($UseSourceArtwork) {
        # Exercise a change to the classic artwork without restaging the verified package.
        $existingSeasonal = Join-Path $runtime 'PremiumUI\assets\christmas-emblem.ico'
        $runtime = Join-Path $root 'IconRuntime'
        [void][IO.Directory]::CreateDirectory((Join-Path $runtime 'Assets'))
        [void][IO.Directory]::CreateDirectory((Join-Path $runtime 'PremiumUI\assets'))
        [IO.File]::Copy($existingSeasonal,(Join-Path $runtime 'PremiumUI\assets\christmas-emblem.ico'))
        [IO.File]::Copy((Join-Path $project 'src\honey-desktop-emblem\classic-hd\TaC9-Suite-Desktop.ico'),(Join-Path $runtime 'Assets\TaC9_Launcher_Icon.ico'))
    }
    $classic = Join-Path $runtime 'Assets\TaC9_Launcher_Icon.ico'
    $season = Join-Path $runtime 'PremiumUI\assets\christmas-emblem.ico'
    # Prime Explorer at the legacy V2 filename, replace the binary exactly as an in-place update does,
    # and check the actual Shell image pixels with the current launcher code.
    $compiler = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
    $stub = Join-Path $root 'Fixture.cs'
    [IO.File]::WriteAllText($stub,'class Fixture { static void Main() {} }')
    $target = Join-Path $root 'TaC9-PC-Optimization-Suite-V2.exe'
    $new = Join-Path $root 'Christmas.exe'
    foreach ($pair in @(@($target,$classic),@($new,$season))) {
        & $compiler /nologo /target:winexe ("/win32icon:" + $pair[1]) ("/out:" + $pair[0]) $stub
        if ($LASTEXITCODE -ne 0) { throw 'Icon test stub compilation failed' }
    }
    $iconBytes = [IO.File]::ReadAllBytes($classic)
    $frames = @(for ($i = 0; $i -lt [BitConverter]::ToUInt16($iconBytes,4); $i++) {
        $size = [int]$iconBytes[6 + 16*$i]
        if ($size -eq 0) { $size = 256 }
        Assert-Check ([DesktopIconFixture]::ResourcePixels($target,$size) -eq [DesktopIconFixture]::ResourcePixels($classic,$size)) ("Embedded classic artwork mismatch at " + $size + "px")
        $size
    })
    $expectedFrames = @(16,20,24,28,32,36,40,48,56,60,64,72,80,96,120,128,144,160,192,224,256)
    Assert-Check (-not (Compare-Object $expectedFrames $frames)) 'Missing or duplicate icon sizes'
    $script:proof.classicEmbeddedSizes = $frames
    $christmasPixels = @{}
    foreach ($small in @($false,$true)) {
        $christmasPixels[$small] = [DesktopIconFixture]::ShellPixels($new,$small)
        Assert-Check ([DesktopIconFixture]::ShellPixels($target,$small) -ne $christmasPixels[$small]) 'Classic and Christmas control images should differ'
    }
    [IO.File]::Move($target, ($target + '.old'))
    [IO.File]::Move($new,$target)
    Assert-Check ([DesktopIconFixture]::RefreshExecutable($target)) 'No targeted image-list refresh was issued for the updated executable'
    [DesktopIconFixture]::Notify($target)
    # A PowerShell process that previously loaded the old image has no Explorer message pump.
    # An independent Shell client reads the replacement at the same path, including its cached system image.
    $observerSource = Join-Path $root 'Observer.cs'
    $observerScript = Join-Path $root 'Observe.ps1'
    [IO.File]::WriteAllText($observerSource,$fixtureSource)
    [IO.File]::WriteAllText($observerScript,@'
param($source,$target)
$ErrorActionPreference = 'Stop'
Add-Type -ReferencedAssemblies System.dll,System.Core.dll,System.Drawing.dll -Path $source
[DesktopIconFixture]::ShellPixels($target,$false)
[DesktopIconFixture]::ShellPixels($target,$true)
'@)
    $observed = @(& powershell.exe -NoProfile -STA -File $observerScript $observerSource $target)
    Assert-Check ($observed.Count -eq 2 -and $observed[0] -eq $christmasPixels[$false]) 'Shell returned an unexpected large icon'
    Assert-Check ($observed[1] -eq $christmasPixels[$true]) 'Shell returned an unexpected small icon'
    $handlerDesktop = Join-Path $root 'DesktopIconCache'
    $null = [IO.Directory]::CreateDirectory($handlerDesktop)
    $handlerExe = Join-Path $handlerDesktop 'TaC9-PC-Optimization-Suite-V2.exe'
    [IO.File]::Copy($target,$handlerExe)
    Assert-Check ([DesktopIconFixture]::HandlerRefreshes($target,$runtime,'christmas',$handlerDesktop,$common,$profile) -eq 0) 'Non-desktop packages must use item-scoped notifications'
    Assert-Check ([DesktopIconFixture]::HandlerRefreshes($handlerExe,$runtime,'classic',$handlerDesktop,$common,$profile) -eq 0) 'A mismatched theme must not refresh icon handlers'
    Assert-Check ([DesktopIconFixture]::HandlerRefreshes($handlerExe,$runtime,'christmas',$handlerDesktop,$common,$profile) -eq 1) 'A verified replacement badge should refresh the running desktop'
    Assert-Check ([DesktopIconFixture]::HandlerRefreshes($handlerExe,$runtime,'christmas',$handlerDesktop,$common,$profile) -eq 0) 'A settled badge should not refresh Explorer again'
    [IO.File]::Copy(($target + '.old'),$handlerExe,$true)
    Assert-Check ([DesktopIconFixture]::HandlerRefreshes($handlerExe,$runtime,'classic',$handlerDesktop,$common,$profile) -eq 1) 'A later classic build should restore the classic desktop artwork once'
    $legacy = Join-Path $root 'TaC9-Suite-Desktop.ico'
    [IO.File]::Copy((Join-Path $project 'src\honey-desktop-emblem\TaC9-Suite-Desktop.ico'),$legacy)
    Assert-Check ((Hash $legacy) -ne (Hash $classic)) 'Expected the current icon to differ from the first honey release'
    $default = New-TestLink $desktop 'My Suite' $exe ''
    $owned = New-TestLink $desktop 'My old Suite icon' $exe ($legacy + ',0')
    $preHoney = Join-Path $root 'TaC9_Opti_App.ico'
    [IO.File]::Copy((Join-Path $project 'build/release/payload/TaC9/Assets/TaC9_Opti_App.ico'),$preHoney)
    $original = New-TestLink $desktop 'Original edition' $exe ($preHoney + ',0')
    $explicitExe = New-TestLink $desktop 'Explicit exe icon' $exe ($exe + ',0')
    $custom = New-TestLink $desktop 'My custom icon' $exe ($env:WINDIR + '\System32\shell32.dll,11')
    $unrelated = New-TestLink $desktop 'TaC9 Suite' $otherExe ($legacy + ',0')
    $public = New-TestLink $common 'Shared Suite' $exe ($legacy + ',0')
    $publicDefault = New-TestLink $common 'Shared auto Suite' $exe ''
    $readOnly = New-TestLink $desktop 'Read only' $exe ($legacy + ',0')
    [IO.File]::SetAttributes($readOnly,[IO.FileAttributes]::ReadOnly)
    $broken = Join-Path $desktop 'broken.lnk'
    [IO.File]::WriteAllText($broken,'This is unrelated content.')
    $immutable = @($custom,$unrelated,$readOnly,$broken,$publicDefault,$exe)
    $hashes = @{}; foreach ($p in $immutable) { $hashes[$p] = Hash $p }
    $listBefore = @(Get-ChildItem -LiteralPath $desktop -File -Force | ForEach-Object Name)
    $first = [DesktopIconFixture]::Run($exe,$runtime,'christmas',$desktop,$common,$profile)
    Assert-Check ($first -contains $exe) 'The desktop executable did not get a targeted Explorer notification'
    foreach ($p in @($owned,$original,$default,$explicitExe,$public,$publicDefault)) { Assert-Check ($first -contains $p) ("Missing targeted shortcut notification: " + $p) }
    foreach ($p in @($owned,$original,$default,$explicitExe)) {
        $link = Read-Link $p
        Assert-Check ($link.target -eq $exe -and $link.args -eq '--retained "fixture space"' -and $link.wd -eq $root -and $link.window -eq 7 -and $link.description -eq 'Preserve my shortcut settings') 'The migration modified a non-icon property'
        Assert-Check ($link.icon.StartsWith($profile,[StringComparison]::OrdinalIgnoreCase)) ('Unstable personal shortcut icon: ' + $link.icon)
        Assert-Check ((Hash $link.icon) -eq (Hash $season)) 'Christmas artwork does not match the embedded .ico'
    }
    Assert-Check ((Read-Link $public).icon -eq $exe) 'Shared shortcut references private or disposable data'
    $managed = (Read-Link $default).icon
    $script:proof.christmasArtworkSHA256 = Hash $managed
    $before = @{}; foreach ($p in @($owned,$default,$explicitExe,$public,$publicDefault)) { $before[$p] = (Get-Item -LiteralPath $p).LastWriteTimeUtc }
    $second = [DesktopIconFixture]::Run($exe,$runtime,'christmas',$desktop,$common,$profile)
    foreach ($p in $before.Keys) { Assert-Check ((Get-Item -LiteralPath $p).LastWriteTimeUtc -eq $before[$p]) 'Repeated opening rewrote the existing shortcut' }
    [IO.File]::Delete($managed)
    $null = [DesktopIconFixture]::Run($exe,$runtime,'christmas',$desktop,$common,$profile)
    Assert-Check ((Hash $managed) -eq (Hash $season)) 'A previously removed icon was not restored'
    $null = [DesktopIconFixture]::Run($exe,$runtime,'classic',$desktop,$common,$profile)
    Assert-Check ((Hash (Read-Link $default).icon) -eq (Hash $classic)) 'Classic artwork did not come back'
    $script:proof.classicArtworkSHA256 = Hash (Read-Link $default).icon
    foreach ($p in $immutable) { Assert-Check ((Hash $p) -eq $hashes[$p]) 'An unrelated, custom, read-only, shared default, or direct EXE was changed' }
    $empty = Join-Path $root 'Empty desktop'
    [void][IO.Directory]::CreateDirectory($empty)
    $null = [DesktopIconFixture]::Run($otherExe,$runtime,'christmas',$empty,'',$profile)
    Assert-Check (@(Get-ChildItem -LiteralPath $empty -Force).Count -eq 0) 'Unexpected extra shortcut'
    $listAfter = @(Get-ChildItem -LiteralPath $desktop -File -Force | ForEach-Object Name)
    Assert-Check (-not (Compare-Object $listBefore $listAfter)) 'Files were removed or duplicated on the test desktop'
    Assert-Check (-not @(Get-ChildItem -LiteralPath $root -Recurse -Filter '*.tmp').Count) 'Temporary files were left behind'
    $script:proof.passed = $script:checks
    $script:proof.desktopNotifications = $first.Count
    $script:proof.isolation = 'Temporary redirected personal and public desktops, two mock launchers, real Windows shell links; shell notifications captured as fixture events.'
    [void][IO.Directory]::CreateDirectory($OutputDirectory)
    [IO.File]::WriteAllText((Join-Path $OutputDirectory 'shortcut-tests.json'),($script:proof | ConvertTo-Json),[Text.UTF8Encoding]::new($false))
    $script:proof | ConvertTo-Json
} finally {
    [void][Runtime.InteropServices.Marshal]::FinalReleaseComObject($shell)
    if ($readOnly -and [IO.File]::Exists($readOnly)) { [IO.File]::SetAttributes($readOnly,[IO.FileAttributes]::Normal) }
    $expected = [IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\') + '\tac9-icons-fixture-'
    if ([IO.Path]::GetFullPath($root).StartsWith($expected,[StringComparison]::OrdinalIgnoreCase) -and (Split-Path $root -Leaf) -match '^tac9-icons-fixture-[a-f0-9]{32}$') {
        Remove-Item -LiteralPath $root -Force -Recurse
    }
}
