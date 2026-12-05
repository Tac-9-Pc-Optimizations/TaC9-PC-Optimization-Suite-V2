. "$PSScriptRoot\_Common.ps1"
Start-TaC9Log "13_Custom_Performance_Visual_Effects"
Assert-Admin

# TaC-_-9s - Custom Performance Visual Effects
# Uses normal HKCU user settings and Win32 SystemParametersInfo refresh calls.
# No policy keys, no managed-by-organization locks, and no scheduled re-apply.

function Invoke-TaC9CustomPerfForCurrentUser {
    Write-Host "Applying TaC-_-9s Custom Performance Visual Effects..." -ForegroundColor Cyan
    Write-Host "Keeping ON only: smooth screen fonts, mouse pointer shadow, and window shadow." -ForegroundColor Yellow

    function RegAddDword($key, $name, $value) {
        Set-Dword ($key -replace '^HKCU\\', 'HKCU:\') $name $value
    }

    function RegAddString($key, $name, $value) {
        Set-StringValue ($key -replace '^HKCU\\', 'HKCU:\') $name $value
    }

    # Main Performance Options radio button: Custom
    RegAddDword "HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\VisualEffects" "VisualFXSetting" 3

    # Mark every individual visual effect as user-custom, not preset-applied.
    # This keeps Performance Options on a reversible Custom profile so later checkbox changes can stick.
    $visualEffectsBase = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\VisualEffects"
    foreach ($effect in @(
        "AnimateMinMax",
        "ComboBoxAnimation",
        "ControlAnimations",
        "CursorShadow",
        "DragFullWindows",
        "DropShadow",
        "DWMAeroPeekEnabled",
        "DWMEnabled",
        "DWMSaveThumbnailEnabled",
        "FontSmoothing",
        "ListBoxSmoothScrolling",
        "ListviewAlphaSelect",
        "ListviewShadow",
        "MenuAnimation",
        "SelectionFade",
        "TaskbarAnimations",
        "Themes",
        "ThumbnailsOrIcon",
        "TooltipAnimation"
    )) {
        Set-Dword (Join-Path $visualEffectsBase $effect) "DefaultApplied" 0
    }

    # OFF: show window contents while dragging, menu delays/animation/fade, list fades, thumbnails, Peek, icon-label shadows.
    RegAddString "HKCU\Control Panel\Desktop" "DragFullWindows" "0"
    RegAddString "HKCU\Control Panel\Desktop" "MenuShowDelay" "0"
    RegAddString "HKCU\Control Panel\Desktop\WindowMetrics" "MinAnimate" "0"
    RegAddDword "HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced" "TaskbarAnimations" 0
    RegAddDword "HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced" "ListviewAlphaSelect" 0
    RegAddDword "HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced" "ListviewShadow" 0
    RegAddDword "HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced" "IconsOnly" 1
    RegAddDword "HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced" "DisablePreviewDesktop" 1
    RegAddDword "HKCU\Software\Microsoft\Windows\DWM" "EnableAeroPeek" 0
    RegAddDword "HKCU\Software\Microsoft\Windows\DWM" "AlwaysHibernateThumbnails" 0
    RegAddDword "HKCU\Control Panel\Accessibility\UserPreferences" "Animation" 0
    RegAddDword "HKCU\Control Panel\Accessibility\AnimationEffects" "AnimationEffects" 0
    RegAddDword "HKCU\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize" "EnableTransparency" 0

    # ON: smooth edges of screen fonts.
    RegAddString "HKCU\Control Panel\Desktop" "FontSmoothing" "2"
    RegAddDword "HKCU\Control Panel\Desktop" "FontSmoothingType" 2
    RegAddDword "HKCU\Control Panel\Desktop" "FontSmoothingOrientation" 1

    # ON: show shadows under mouse pointer.
    RegAddString "HKCU\Control Panel\Cursors" "CursorShadow" "1"
}

function Invoke-TaC9CustomPerfWin32Refresh {
    Write-Host "Refreshing Custom Performance Visual Effects live..." -ForegroundColor Cyan

    if (-not ("TaC9WinPerfCustomV100" -as [type])) {
        Add-Type @"
using System;
using System.Runtime.InteropServices;

public class TaC9WinPerfCustomV100 {
    [StructLayout(LayoutKind.Sequential)]
    public struct ANIMATIONINFO {
        public uint cbSize;
        public int iMinAnimate;
    }

    [DllImport("user32.dll", SetLastError=true)]
    public static extern bool SystemParametersInfo(uint uiAction, uint uiParam, ref ANIMATIONINFO pvParam, uint fWinIni);

    [DllImport("user32.dll", SetLastError=true)]
    public static extern bool SystemParametersInfo(uint uiAction, uint uiParam, IntPtr pvParam, uint fWinIni);

    public static bool SetAnimation(bool enabled, uint flags) {
        ANIMATIONINFO ai = new ANIMATIONINFO();
        ai.cbSize = (uint)Marshal.SizeOf(typeof(ANIMATIONINFO));
        ai.iMinAnimate = enabled ? 1 : 0;
        return SystemParametersInfo(0x0049, ai.cbSize, ref ai, flags);
    }

    public static bool SetBool(uint action, bool enabled, uint flags) {
        // Drag-full-windows and font smoothing use uiParam; the UI-effect
        // setters (including cursor/window shadows) use the value of pvParam.
        if (action == 0x0025 || action == 0x004B) {
            return SystemParametersInfo(action, enabled ? 1u : 0u, IntPtr.Zero, flags);
        }
        return SystemParametersInfo(action, 0u, new IntPtr(enabled ? 1 : 0), flags);
    }

    public static bool SetPtrValue(uint action, uint value, uint flags) {
        return SystemParametersInfo(action, 0u, new IntPtr((int)value), flags);
    }
}
"@ -ErrorAction Stop
    }

    $flags = 0x01 -bor 0x02

    try {
        if (-not [TaC9WinPerfCustomV100]::SetAnimation($false, [uint32]$flags)) { throw 'Windows rejected the animation refresh.' }
    } catch { Write-Host "WARN: Animation refresh did not apply: $($_.Exception.Message)" -ForegroundColor DarkYellow }

    $offActions = @(
        0x0025, # Show window contents while dragging
        0x1003, # Menu animation
        0x1005, # Combo box animation
        0x1007, # Smooth-scroll list boxes
        0x1013, # Menu fade
        0x1015, # Selection fade
        0x1017, # ToolTip animation
        0x1019, # ToolTip fade
        0x103F, # UI effects
        0x1043  # Animate controls/elements inside windows
    )

    foreach ($action in $offActions) {
        try {
            if (-not [TaC9WinPerfCustomV100]::SetBool([uint32]$action, $false, [uint32]$flags)) { throw 'Windows rejected the visual-effect refresh.' }
        } catch { Write-Host "WARN: Visual effect $action did not apply: $($_.Exception.Message)" -ForegroundColor DarkYellow }
    }

    $onActions = @(
        0x004B, # Smooth edges of screen fonts
        0x101B, # Show shadows under mouse pointer
        0x1025  # Show shadows under windows
    )

    foreach ($action in $onActions) {
        try {
            if (-not [TaC9WinPerfCustomV100]::SetBool([uint32]$action, $true, [uint32]$flags)) { throw 'Windows rejected the visual-effect refresh.' }
        } catch { Write-Host "WARN: Visual effect $action did not apply: $($_.Exception.Message)" -ForegroundColor DarkYellow }
    }

    try {
        if (-not [TaC9WinPerfCustomV100]::SetPtrValue(0x200B, 2, [uint32]$flags)) { throw 'Windows rejected the font smoothing refresh.' }
    } catch { Write-Host "WARN: Font smoothing refresh did not apply: $($_.Exception.Message)" -ForegroundColor DarkYellow }
    try { Start-Process rundll32.exe -ArgumentList "user32.dll,UpdatePerUserSystemParameters 1, True" -Wait -WindowStyle Hidden -ErrorAction SilentlyContinue } catch {}
}

function Restart-TaC9ExplorerForCustomPerf {
    [void](Invoke-TaC9ExplorerShellRefresh -Reason 'Custom Performance Visual Effects')
}

function Show-TaC9CustomPerfVerify {
    Write-Host "Final Custom Performance check:" -ForegroundColor Cyan
    try {
        $ve = Get-ItemProperty "HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\VisualEffects" -Name VisualFXSetting -ErrorAction SilentlyContinue
        $desk = Get-ItemProperty "HKCU:\Control Panel\Desktop" -Name DragFullWindows,FontSmoothing -ErrorAction SilentlyContinue
        $wm = Get-ItemProperty "HKCU:\Control Panel\Desktop\WindowMetrics" -Name MinAnimate -ErrorAction SilentlyContinue
        $adv = Get-ItemProperty "HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced" -Name TaskbarAnimations,ListviewAlphaSelect,ListviewShadow,IconsOnly -ErrorAction SilentlyContinue
        $cursor = Get-ItemProperty "HKCU:\Control Panel\Cursors" -Name CursorShadow -ErrorAction SilentlyContinue
        Write-Host "VisualFXSetting=$($ve.VisualFXSetting) DragFullWindows=$($desk.DragFullWindows) FontSmoothing=$($desk.FontSmoothing) MinAnimate=$($wm.MinAnimate) TaskbarAnimations=$($adv.TaskbarAnimations) ListviewAlphaSelect=$($adv.ListviewAlphaSelect) ListviewShadow=$($adv.ListviewShadow) IconsOnly=$($adv.IconsOnly) CursorShadow=$($cursor.CursorShadow)" -ForegroundColor Green
    } catch {
        Write-Host "WARN: verify failed: $($_.Exception.Message)" -ForegroundColor DarkYellow
    }
}

try {
    Write-Host "=== TaC-_-9s Custom Performance Visual Effects ===" -ForegroundColor Cyan
    Write-Host "No Performance Options window opens. No policy lock is written." -ForegroundColor Yellow

    Invoke-TaC9CustomPerfForCurrentUser
    Invoke-TaC9CustomPerfWin32Refresh
    Restart-TaC9ExplorerForCustomPerf

    # Re-apply after Explorer restart because Windows can refresh cached values during shell restart.
    Invoke-TaC9CustomPerfForCurrentUser
    Invoke-TaC9CustomPerfWin32Refresh

    Show-TaC9CustomPerfVerify
    Write-Host "Custom Performance Visual Effects applied. If Performance Options was open, close/reopen it. It should show Custom, not a locked Best Performance profile." -ForegroundColor Green
} catch {
    Write-Host "SCRIPT ERROR:" -ForegroundColor Red
    Write-Host ($_ | Out-String) -ForegroundColor Red
    exit 1
} finally {
    Stop-TaC9Log
}
