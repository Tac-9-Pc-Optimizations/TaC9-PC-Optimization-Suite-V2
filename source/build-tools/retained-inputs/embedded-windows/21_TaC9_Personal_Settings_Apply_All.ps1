. "$PSScriptRoot\_Common.ps1"
Start-TaC9Log "21_TaC9_Personal_Settings_Apply_All"
Assert-Admin

try {
    Write-Host "=== TaC-_-9s Personal Settings Apply All ===" -ForegroundColor Cyan
    Write-Host "Runs the reversible personal/user-facing settings pack plus Advanced Registry Settings, lean services, and Startup Apps performance." -ForegroundColor Yellow
    Write-Host "This does not touch Defender services/policies/tasks or Core Isolation policy locks. StartupAppTask stays enabled." -ForegroundColor Green
    $env:TAC9_PERSONAL_SETTINGS_MODE = '1'
    $env:TAC9_APPLY_ALL_MODE = $null

    $steps = @(
        @{Name='TaC-_-9 Power Plan V2'; Script='07_Power_Plan_CPU_Responsiveness.ps1'},
        @{Name='Disable Fullscreen Optimizations + Latency Profile'; Script='04_Latency_FSO_MPO_BCD.ps1'},
        @{Name='Disable Telemetry - Startup Apps Safe'; Script='02_Disable_Telemetry.ps1'},
        @{Name='Background Noise Reduction'; Script='12_Visual_Background_Noise_Reduction.ps1'},
        @{Name='Custom Performance Visual Effects - No Policy Lock'; Script='13_Adjust_For_Best_Performance.ps1'},
        @{Name='Disable Notifications - Soft/Reversible'; Script='14_Disable_Notifications.ps1'},
        @{Name='Disable Resume - Reversible'; Script='15_Disable_Resume.ps1'},
        @{Name='Disable Xbox Game Bar - No Defender/No Security Lock'; Script='16_Disable_Xbox_Game_Bar.ps1'},
        @{Name='Startup Apps Performance - RustDesk/TaC9/ISLC Safe'; Script='17_Disable_All_Startup_Apps.ps1'},
        @{Name='Advanced Registry Settings - Reversible'; Script='20_Advanced_Registry_Settings.ps1'},
        @{Name='Safe Disable Guard / Security Toggles Usable'; Script='98_Windows_Security_Feature_Safety.ps1'},
        @{Name='Full System Cleanup - Store/Update Safe'; Script='06_Full_System_Cleanup.ps1'},
        @{Name='Lean Compatibility Services'; Script='39_TaC9_Lean_Compatibility_Services.ps1'},
        @{Name='MSIX x64 Framework Compatibility'; Script='41_TaC9_MSIX_Framework_Repair.ps1'},
        @{Name='Start / Search Suggestion Protection'; Script='44_TaC9_Start_Search_Suggestion_Protection.ps1'},
        @{Name='Final Mouse/USB/HID Safety Restore'; Script='99_Final_Mouse_USB_HID_Safety_Restore.ps1'},
        @{Name='Network Repair - Dual-PC / VPN Safe'; Script='34_Network_DualPC_VPN_Safe_Repair_SOLO.ps1'}

    )

    foreach ($step in $steps) {
        $path = Join-Path $PSScriptRoot $step.Script
        Write-Host ""
        Write-Host "------- $($step.Name) -------" -ForegroundColor Yellow
        if (Test-Path -LiteralPath $path) {
            try { & $path } catch { Write-Host "STEP ERROR: $($step.Name) | $($_.Exception.Message)" -ForegroundColor Red }
        } else {
            Write-Host "MISSING SCRIPT: $path" -ForegroundColor Red
        }
    }

    Write-Host ""
    Write-Host "TaC-_-9s Personal Settings Apply All finished. Safe cleanup and compatibility safeguards were applied. Reboot recommended." -ForegroundColor Green
    Write-Host "Defender was not disabled. Existing nonessential startup entries were switched OFF without deletion; RustDesk, TaC9, and ISLC were preserved, and StartupAppTask was kept enabled. Memory Integrity/Core Isolation policy locks were not written." -ForegroundColor Green
} catch {
    Write-Host "TaC9 Personal Apply All failed: $($_.Exception.Message)" -ForegroundColor Red
}
Stop-TaC9Log
