. "$PSScriptRoot\_Common.ps1"
Start-TaC9Log "38_Cleanmgr_VeryLowDisk_LAST"
Assert-Admin

try {
    Write-Host "=== TaC-_-9s Disk Cleanup - LAST STEP ===" -ForegroundColor Cyan
    Write-Host "Launching cleanmgr /verylowdisk visible and attempting to bring it in front of the TaC9 app." -ForegroundColor Yellow

    Add-Type @"
using System;
using System.Runtime.InteropServices;
public static class TaC9WindowTools {
    [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr hWnd);
    [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);
    [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr hWnd, IntPtr hWndInsertAfter, int X, int Y, int cx, int cy, uint uFlags);
}
"@ -ErrorAction SilentlyContinue

    function Show-TaC9ProcessOnTop {
        param([System.Diagnostics.Process]$Process)

        $topMost = [IntPtr](-1)
        $notTopMost = [IntPtr](-2)
        $swRestore = 9
        $swpNoMove = 0x0002
        $swpNoSize = 0x0001
        $swpShowWindow = 0x0040
        $flags = $swpNoMove -bor $swpNoSize -bor $swpShowWindow

        for ($i = 0; $i -lt 60; $i++) {
            try {
                $Process.Refresh()
                if ($Process.HasExited) { return }
                if ($Process.MainWindowHandle -ne [IntPtr]::Zero) {
                    [TaC9WindowTools]::ShowWindow($Process.MainWindowHandle, $swRestore) | Out-Null
                    [TaC9WindowTools]::SetWindowPos($Process.MainWindowHandle, $topMost, 0, 0, 0, 0, $flags) | Out-Null
                    [TaC9WindowTools]::SetForegroundWindow($Process.MainWindowHandle) | Out-Null
                    Start-Sleep -Milliseconds 800
                    [TaC9WindowTools]::SetWindowPos($Process.MainWindowHandle, $notTopMost, 0, 0, 0, 0, $flags) | Out-Null
                    Write-Host "cleanmgr window brought to front." -ForegroundColor Green
                    return
                }
            } catch {}
            Start-Sleep -Milliseconds 500
        }

        Write-Host "cleanmgr started, but no visible window handle was detected. It may have finished quickly or be running silently." -ForegroundColor DarkYellow
    }

    $cleanMgr = Join-Path $env:WINDIR 'System32\cleanmgr.exe'
    if (-not (Test-Path -LiteralPath $cleanMgr)) {
        throw "cleanmgr.exe was not found at $cleanMgr"
    }

    $proc = Start-Process -FilePath $cleanMgr -ArgumentList '/verylowdisk' -WindowStyle Normal -PassThru
    Show-TaC9ProcessOnTop -Process $proc
    try { $proc.WaitForExit() } catch {}

    Write-Host "cleanmgr /verylowdisk finished or closed. This was the final cleanup step." -ForegroundColor Green
} catch {
    Write-Host "cleanmgr step skipped or failed: $($_.Exception.Message)" -ForegroundColor Red
} finally {
    Stop-TaC9Log
}
