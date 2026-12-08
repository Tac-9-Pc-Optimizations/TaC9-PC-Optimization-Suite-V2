function Get-TaC9InstalledUriClient {
    param([ValidateSet('steam','battlenet')][string]$Scheme)
    $registered = Get-Item -LiteralPath "Registry::HKEY_CLASSES_ROOT\$Scheme\shell\open\command" -ErrorAction SilentlyContinue
    if (!$registered) { return }
    $command = [string]$registered.GetValue('')
    if ($command -notmatch '^"(?<exe>[^"]+\.exe)"\s+.*%1') { return }
    $client = $Matches.exe
    $expectedLeaf = if ($Scheme -eq 'steam') { 'steam.exe' } else { 'Battle.net.exe' }
    if ([IO.Path]::GetFileName($client) -ne $expectedLeaf -or ![IO.File]::Exists($client)) { return }
    $signature = Get-AuthenticodeSignature -LiteralPath $client -ErrorAction SilentlyContinue
    if ($signature.Status -ne 'Valid' -or !$signature.SignerCertificate) { return }
    $signer = $signature.SignerCertificate.GetNameInfo([Security.Cryptography.X509Certificates.X509NameType]::SimpleName,$false)
    if (($Scheme -eq 'steam' -and $signer -notmatch '^Valve (Corp\.?|Corporation)$') -or
        ($Scheme -eq 'battlenet' -and $signer -notmatch '^Blizzard Entertainment(?:,? Inc\.?)?$')) { return }
    return $client
}

function Test-TaC9SteamMw4Hub {
    param([string]$SteamRoot)
    if (!$SteamRoot) { return $false }
    $libraries = @($SteamRoot)
    $folders = Join-Path $SteamRoot 'steamapps\libraryfolders.vdf'
    if ([IO.File]::Exists($folders) -and ([IO.FileInfo]$folders).Length -le 2097152) {
        foreach ($match in [regex]::Matches([IO.File]::ReadAllText($folders),'(?im)^\s*"path"\s+"(?<path>[^"]+)"\s*$')) {
            $library = $match.Groups['path'].Value.Replace('\\','\')
            if ([IO.Path]::IsPathRooted($library)) { $libraries += $library }
        }
    }
    foreach ($library in @($libraries | Select-Object -Unique)) {
        $apps = Join-Path $library 'steamapps'
        $manifest = Join-Path $apps 'appmanifest_1938090.acf'
        if (![IO.File]::Exists($manifest) -or ([IO.FileInfo]$manifest).Length -gt 2097152) { continue }
        $content = [IO.File]::ReadAllText($manifest)
        if ($content -notmatch '(?im)^\s*"appid"\s+"1938090"\s*$' -or
            $content -notmatch '(?im)^\s*"name"\s+"Call of Duty[\u00ae\u2122]?(?: HQ)?"\s*$' -or
            $content -notmatch '(?im)^\s*"StateFlags"\s+"(\d{1,9})"\s*$') { continue }
        if (!([int]$Matches[1] -band 4)) { continue }
        if ($content -notmatch '(?im)^\s*"installdir"\s+"([^"\r\n]+)"\s*$') { continue }
        $folder = $Matches[1]
        if ($folder -in @('.','..') -or $folder.IndexOfAny([IO.Path]::GetInvalidFileNameChars()) -ge 0) { continue }
        if ([IO.Directory]::Exists((Join-Path (Join-Path $apps 'common') $folder))) { return $true }
    }
    return $false
}

function Get-TaC9Mw4LaunchTarget {
    param([ValidateSet('auto','steam','battlenet','xbox')][string]$Platform = 'auto')
    $apps = @(if (Get-Command Get-StartApps -ErrorAction SilentlyContinue) { Get-StartApps -ErrorAction SilentlyContinue })
    if ($Platform -in @('auto','battlenet') -and $apps.AppID -contains 'battlenet://game/auks' -and
        (Get-TaC9InstalledUriClient -Scheme battlenet)) {
        return @{launcher='Battle.net'; target='battlenet://game/auks'}
    }
    if ($Platform -in @('auto','steam')) {
        $steam = Get-TaC9InstalledUriClient -Scheme steam
        if ($steam -and (Test-TaC9SteamMw4Hub -SteamRoot ([IO.Path]::GetDirectoryName($steam)))) {
            return @{launcher='Steam'; target='steam://rungameid/1938090'}
        }
    }
    if ($Platform -in @('auto','xbox') -and (Get-Command Get-AppxPackage -ErrorAction SilentlyContinue)) {
        $family = '38985CA0.COREBase_5bkah9njm3e9g'
        $appId = $family + '!codShip'
        $package = @(Get-AppxPackage -Name '38985CA0.COREBase' -ErrorAction SilentlyContinue | Where-Object { $_.PackageFamilyName -eq $family -and $_.Status -eq 'Ok' })
        if ($package.Count -gt 0 -and $apps.AppID -contains $appId) {
            return @{launcher='Xbox'; target=('shell:AppsFolder\' + $appId)}
        }
    }
    return $null
}

function Get-TaC9LaunchDesktop {
    $windows = (New-Object -ComObject Shell.Application).Windows()
    $location = [int]0
    $root = [int]0
    $hwnd = [int]0
    $desktop = $windows.FindWindowSW([ref]$location,[ref]$root,8,[ref]$hwnd,1)
    if (!$desktop -or !$hwnd) { throw 'Open MW4 from your desktop game client. Windows could not locate the signed-in desktop.' }
    if (!('TaC9GameDesktopIdentity' -as [type])) {
        Add-Type -TypeDefinition @'
using System;
using System.Diagnostics;
using System.IO;
using System.Runtime.InteropServices;
using System.Security.Principal;
using System.Text;
public static class TaC9GameDesktopIdentity {
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr window, out uint pid);
    [DllImport("kernel32.dll")] static extern IntPtr OpenProcess(uint access, bool inherit, uint pid);
    [DllImport("advapi32.dll")] static extern bool OpenProcessToken(IntPtr process, uint access, out IntPtr token);
    [DllImport("kernel32.dll", CharSet=CharSet.Unicode)] static extern bool QueryFullProcessImageName(IntPtr process, int flags, StringBuilder path, ref int size);
    [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr handle);
    public static bool IsCurrentUsersShell(IntPtr window) {
        uint pid;
        if (GetWindowThreadProcessId(window, out pid) == 0) return false;
        IntPtr process = OpenProcess(0x1000, false, pid);
        if (process == IntPtr.Zero) return false;
        IntPtr token = IntPtr.Zero;
        try {
            int size = 32768;
            StringBuilder image = new StringBuilder(size);
            if (!QueryFullProcessImageName(process, 0, image, ref size) || !OpenProcessToken(process, 8, out token)) return false;
            string explorer = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Windows), "explorer.exe");
            using (Process shell = Process.GetProcessById((int)pid))
            using (Process worker = Process.GetCurrentProcess())
            using (WindowsIdentity owner = new WindowsIdentity(token))
            using (WindowsIdentity current = WindowsIdentity.GetCurrent()) {
                return shell.SessionId == worker.SessionId && current.User.Equals(owner.User)
                    && String.Equals(explorer, image.ToString(), StringComparison.OrdinalIgnoreCase);
            }
        } finally {
            if (token != IntPtr.Zero) CloseHandle(token);
            CloseHandle(process);
        }
    }
}
'@
    }
    if (![TaC9GameDesktopIdentity]::IsCurrentUsersShell([IntPtr]$hwnd)) {
        throw 'Open MW4 from your game client. TaC9 could not verify the desktop shell for this user.'
    }
    return $desktop.Document.Application
}

function Invoke-TaC9Mw4DesktopLaunch {
    param([string]$Target)
    $desktopShell = Get-TaC9LaunchDesktop
    $desktopShell.ShellExecute($Target,'','','open',1)
}

function Start-TaC9Mw4Launcher {
    param([ValidateSet('auto','steam','battlenet','xbox')][string]$Platform = 'auto')
    $running = Get-TaC9SessionGameRunning
    if ($running -eq $true) { return @{success=$true; launcher=''; message='Call of Duty is already running. Continue in the open game.'} }
    if ($null -eq $running) { throw 'Windows could not check whether Call of Duty is running. Open MW4 from your game client.' }
    $launch = Get-TaC9Mw4LaunchTarget -Platform $Platform
    if (!$launch) { throw 'No registered Call of Duty installation was found for this launcher. Open MW4 from your installed game client.' }
    Invoke-TaC9Mw4DesktopLaunch -Target $launch.target
    return @{success=$true; launcher=$launch.launcher; message=("Sent the Call of Duty launch request to {0}. Select MW4 or Play if your game client asks." -f $launch.launcher)}
}

