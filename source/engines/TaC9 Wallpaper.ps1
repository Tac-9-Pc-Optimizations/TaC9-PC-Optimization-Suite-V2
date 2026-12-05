$ErrorActionPreference = 'SilentlyContinue'

try {
    $root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
    $markerRoot = Join-Path $env:LOCALAPPDATA 'TaC9'
    $markerPath = Join-Path $markerRoot 'wallpaper_applied_once.flag'
    if (Test-Path -LiteralPath $markerPath -PathType Leaf) { exit 0 }

    $source = Join-Path $root 'Assets\background.png'
    if (-not (Test-Path -LiteralPath $source -PathType Leaf)) { exit 2 }

    $pictures = [Environment]::GetFolderPath('MyPictures')
    if ([string]::IsNullOrWhiteSpace($pictures)) { $pictures = Join-Path $env:USERPROFILE 'Pictures' }
    $taC9Pictures = Join-Path $pictures 'TaC-_-9s'
    $wallpaperPath = Join-Path $taC9Pictures 'TaC9_PC_Optimizations_Wallpaper.png'
    New-Item -ItemType Directory -Force -Path $taC9Pictures | Out-Null

    $sourceHash = (Get-FileHash -LiteralPath $source -Algorithm SHA256 -ErrorAction Stop).Hash
    $copyNeeded = $true
    if (Test-Path -LiteralPath $wallpaperPath -PathType Leaf) {
        try { $copyNeeded = ((Get-FileHash -LiteralPath $wallpaperPath -Algorithm SHA256).Hash -ne $sourceHash) } catch {}
    }
    if ($copyNeeded) { Copy-Item -LiteralPath $source -Destination $wallpaperPath -Force }

    Set-ItemProperty -LiteralPath 'HKCU:\Control Panel\Desktop' -Name Wallpaper -Value $wallpaperPath -Force
    Set-ItemProperty -LiteralPath 'HKCU:\Control Panel\Desktop' -Name WallpaperStyle -Value '10' -Force
    Set-ItemProperty -LiteralPath 'HKCU:\Control Panel\Desktop' -Name TileWallpaper -Value '0' -Force

    Add-Type @'
using System.Runtime.InteropServices;
public static class TaC9WallpaperApi {
    [DllImport("user32.dll", SetLastError=true, CharSet=CharSet.Unicode)]
    public static extern bool SystemParametersInfo(int action, int parameter, string value, int flags);
}
'@ -ErrorAction SilentlyContinue

    $applied = [TaC9WallpaperApi]::SystemParametersInfo(20, 0, $wallpaperPath, 3)
    if (-not $applied) { exit 3 }

    New-Item -ItemType Directory -Force -Path $markerRoot | Out-Null
    @(
        'Schema=TaC9WallpaperOnceV2'
        "AppliedUtc=$([DateTime]::UtcNow.ToString('o'))"
        "WallpaperPath=$wallpaperPath"
        "SourceHash=$sourceHash"
    ) | Set-Content -LiteralPath $markerPath -Encoding UTF8 -Force
    exit 0
} catch {
    exit 4
}
