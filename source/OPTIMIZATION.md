# Optimization Suite source guide

Start with the Windows command center to see which page each button opens. Follow the corresponding handler below to read the actual PowerShell implementation, Windows setting, or embedded card script. Line links work on GitHub. When reading the downloaded source locally, open the linked file and search for the named function or use the line number in the link target. [Windows command center](ui/index.html#L2048) · [Workspace routing](ui/assets/premium-workspaces.js#L59) · [Native action routes](src/PremiumShell.cs#L2412) · [Native query routes](src/PremiumShell.cs#L2473)

Browse the machine-readable catalog for every card, its tracked settings, the 168 eligible service targets and the 35 advanced choices. [Optimization control inventory](settings/optimization-control-inventory.json)

The **View source** dialog opens to the selected operation, such as the three commands used by DISM + SFC Full Repair. Windows Settings and individual tweaks also show affected registry values. Some previews cover a group, including the VALORANT checker and each service’s profile target. [Source viewer](ui/assets/premium-optimization-source.js) · [Offline action catalog](ui/assets/optimization-source.json)

Personal Settings writes the DWORD value 42 (0x2A) to `Win32PrioritySeparation` under `HKLM\SYSTEM\CurrentControlSet\Control\PriorityControl`. The profile uses this value for both gaming and streaming. Restore uses the value saved before Apply. [Personal Settings targets](src/PremiumPersonalSettingsV2.ps1#L13) · [Apply and Restore fixture](tests/Test-ReviewedPersonalPerformancePreset.ps1)

## Buttons and handlers

| Control | What it does | Source |
| --- | --- | --- |
| TaC9 Personal Settings • Apply / Restore | The Windows adapter validates Windows Search and the VALORANT choice, saves a separate snapshot, and invokes the reviewed profile worker. The desktop shell follows a successful Apply with Recommended Debloat and then Recommended Cleanup when confirmed. | [Apply](src/PremiumWindowsAction.ps1#L720) · [Restore](src/PremiumWindowsAction.ps1#L736) · [Operation order](src/PremiumPersonalSettingsV2.ps1#L1604) · [Maintenance sequence](src/PremiumShell.cs#L1637) |
| Individual tweaks • View source, Apply, Reset, Undo | Reads the targets and recorded baseline for a selected tweak ID. Each tweak shows its registry changes for Apply and Reset. A saved original adds its Undo source. | [Source view](ui/assets/premium-workspaces.js) · [Definitions](src/PremiumPersonalSettingsV2.ps1#L1042) · [Apply / Undo](src/PremiumPersonalSettingsV2.ps1#L1247) |
| VALORANT Checker & Repair • Check PC, Fix Windows Settings, Restore repair backup | Check PC reads the Windows and Vanguard report. Fix and Restore use their own backup and deliver verified results to the checker. | [Check](src/PremiumValorantChecker.ps1#L678) · [Fix](src/PremiumValorantChecker.ps1#L720) · [Restore](src/PremiumValorantChecker.ps1#L765) |
| Windows Optimization Cards • View all controls, Search, Restore saved selection | Opens the catalog. Search filters the visible rows. Restoring the selection repopulates the checked rows from saved choices. Neither action runs a card. | [Card list](ui/assets/premium-workspaces.js#L945) · [Search and selection](ui/assets/premium-workspaces.js#L985) · [Catalog read](src/PremiumWindowsAction.ps1#L577) |
| Windows Optimization Cards • Apply selected, Run now | The UI sends selected non-solo IDs in a batch or opens a single-action confirmation. The adapter resolves IDs, creates the runner, and waits for the process result. | [Batch selection](ui/assets/premium-workspaces.js#L993) · [Single card](ui/assets/premium-workspaces.js#L973) · [Apply handler](src/PremiumWindowsAction.ps1#L651) · [Runner](engines/TaC9%20V3%20Windows.ps1#L4658) |
| View settings • Refresh, Apply whole card, Restore first-seen | Reads the card’s tracked rows and first-seen backup. The native adapter controls which individual settings and whole-card restores are available. | [Read](src/PremiumWindowsAction.ps1#L279) · [Restore card](src/PremiumWindowsAction.ps1#L378) · [Detail actions](ui/assets/premium-workspaces.js#L1112) |
| View settings • Apply or Restore a setting | Sends a card ID and setting ID. The adapter validates the target and verifies the new or restored value. | [Resolve setting](src/PremiumWindowsAction.ps1#L120) · [Apply / Restore](src/PremiumWindowsAction.ps1#L328) · [UI action](ui/assets/premium-workspaces.js#L1126) |
| Power Plan V2 / Original | Both appear in the card list. Original is a solo card. V2 has per-setting support and verifies the active power-plan identity. | [Selection](src/PremiumWindowsAction.ps1#L132) · [V2 verification](src/PremiumWindowsAction.ps1#L142) · [V2 per-setting handling](src/PremiumWindowsAction.ps1#L151) |
| Cleanup • Scan, Open folder, Clean selected | Opens the dedicated Cleanup workspace, which scans first, validates selected items and runs supported cleanup methods. The Personal Settings recommended pass has its own entry point. | [Scan](src/PremiumCleanupWorkspace.ps1#L859) · [Open folder](src/PremiumWindowsAction.ps1#L537) · [Clean](src/PremiumCleanupWorkspace.ps1#L1135) · [Recommended](src/PremiumCleanupWorkspace.ps1#L1151) |
| Startup Manager • Enable or disable an app or scheduled task | Reads startup entries or scheduled tasks and validates the ID and Boolean target before writing the chosen entry. | [Startup apps](src/PremiumStartupApps.ps1#L37) · [Change app](src/PremiumStartupApps.ps1#L78) · [Tasks](src/PremiumScheduledTasks.ps1#L58) · [Change task](src/PremiumScheduledTasks.ps1#L94) |
| Windows Settings • Change choice | Reads the Windows preferences catalog and routes the chosen setting ID and allowed choice to the preference worker. | [Catalog](src/PremiumWindowsPreferences.ps1#L596) · [Change choice](src/PremiumWindowsPreferences.ps1#L696) |
| Services Profile • Enable, Manual, Disable, Apply profile, Apply selected | Single-target actions send a service name and mode. A selected batch sends an explicit list of names, checked against the profile. | [Read services](src/PremiumWindowsAction.ps1#L601) · [Batch](src/PremiumWindowsAction.ps1#L669) · [One service](src/PremiumWindowsAction.ps1#L685) · [Windows worker](engines/TaC9%20V3%20Windows.ps1#L3160) |
| Advanced Registry • Select value, Apply, Refresh | Reads the live state for each advanced control and accepts a value from that control’s menu. | [Read controls](src/PremiumWindowsAction.ps1#L618) · [Apply](src/PremiumWindowsAction.ps1#L706) · [Generated worker](engines/TaC9%20V3%20Windows.ps1#L4042) |
| Repair, Reset & Runtime Tools • Run | Shows the repair and network categories from the catalog. DISM + SFC, standalone DISM, and standalone SFC have dedicated progress and final-result handling. The other tools run their card scripts. | [Workspace filter](ui/assets/premium-workspaces.js#L938) · [Repair dispatcher](src/PremiumWindowsAction.ps1#L752) · [Other cards](src/PremiumWindowsAction.ps1#L651) |
| Optional & Caution Controls • View settings, Apply, Restore | Filters the shared catalog and uses the same card details, subset application and first-seen restore handlers. | [Filter](ui/assets/premium-workspaces.js#L938) · [Read card](src/PremiumWindowsAction.ps1#L279) · [Apply](src/PremiumWindowsAction.ps1#L651) · [Restore](src/PremiumWindowsAction.ps1#L378) |
| Open Windows activity logs | Opens the Windows support log directory prepared by the Suite. | [Open logs](src/PremiumWindowsAction.ps1#L747) |

## Windows card scripts

The catalog exposes 34 cards. On this build, 23 have tracked settings and 11 run on demand. The tracked count measures distinct settings the Suite can read. A card can additionally run commands and package actions, so use its full script when reviewing what it does. Original Power Plan exposes one live check. Cleanup has a separate workspace. [Catalog](engines/TaC9%20V3%20Windows.ps1#L3029) · [Live-setting definitions](engines/TaC9%20V3%20Windows.ps1#L1664) · [Status classification](engines/TaC9%20V3%20Windows.ps1#L2733) · [Legacy Cleanup script](engines/embedded-windows/06_Full_System_Cleanup.ps1)

| ID | Card | Tracked settings | Catalog row | Script |
| ---: | --- | ---: | ---: | --- |
| 1 | Gaming Optimizations | 19 | [line 3030](engines/TaC9%20V3%20Windows.ps1#L3030) | [01_Gaming_Optimizations.ps1](engines/embedded-windows/01_Gaming_Optimizations.ps1) |
| 2 | Disable Telemetry | 27 | [line 3031](engines/TaC9%20V3%20Windows.ps1#L3031) | [02_Disable_Telemetry.ps1](engines/embedded-windows/02_Disable_Telemetry.ps1) |
| 3 | Defender Safe Scan CPU / Idle Only | 4 | [line 3031](engines/TaC9%20V3%20Windows.ps1#L3031) | [03_Defender_Scan_CPU.ps1](engines/embedded-windows/03_Defender_Scan_CPU.ps1) |
| 4 | Disable FSO + Latency Registry Edits | 25 | [line 3032](engines/TaC9%20V3%20Windows.ps1#L3032) | [04_Latency_FSO_MPO_BCD.ps1](engines/embedded-windows/04_Latency_FSO_MPO_BCD.ps1) |
| 5 | Network Tweaks | On demand | [line 3033](engines/TaC9%20V3%20Windows.ps1#L3033) | [05_Network_Tweaks.ps1](engines/embedded-windows/05_Network_Tweaks.ps1) |
| 7 | TaC-_-9 Power Plan V2 | 5 | [line 3035](engines/TaC9%20V3%20Windows.ps1#L3035) | [07_Power_Plan_CPU_Responsiveness.ps1](engines/embedded-windows/07_Power_Plan_CPU_Responsiveness.ps1) |
| 38 | TaC-_-9 Power Plan (Original) | 1 | [line 3036](engines/TaC9%20V3%20Windows.ps1#L3036) | [38_Power_Plan_Original.ps1](engines/embedded-windows/38_Power_Plan_Original.ps1) |
| 8 | Graphics / GPU Scheduling | 9 | [line 3037](engines/TaC9%20V3%20Windows.ps1#L3037) | [08_Graphics_GPU_Scheduling.ps1](engines/embedded-windows/08_Graphics_GPU_Scheduling.ps1) |
| 9 | Input / USB / Controller Latency | 10 | [line 3038](engines/TaC9%20V3%20Windows.ps1#L3038) | [09_Input_USB_Controller_Latency.ps1](engines/embedded-windows/09_Input_USB_Controller_Latency.ps1) |
| 10 | Storage / NVMe Game Loads | 6 | [line 3039](engines/TaC9%20V3%20Windows.ps1#L3039) | [10_Storage_NVMe_Game_Loads.ps1](engines/embedded-windows/10_Storage_NVMe_Game_Loads.ps1) |
| 12 | Background Noise Reduction | 7 | [line 3040](engines/TaC9%20V3%20Windows.ps1#L3040) | [12_Visual_Background_Noise_Reduction.ps1](engines/embedded-windows/12_Visual_Background_Noise_Reduction.ps1) |
| 13 | Custom Performance Visual Effects | 37 | [line 3041](engines/TaC9%20V3%20Windows.ps1#L3041) | [13_Adjust_For_Best_Performance.ps1](engines/embedded-windows/13_Adjust_For_Best_Performance.ps1) |
| 14 | Disable Notifications | 29 | [line 3041](engines/TaC9%20V3%20Windows.ps1#L3041) | [14_Disable_Notifications.ps1](engines/embedded-windows/14_Disable_Notifications.ps1) |
| 15 | Disable Resume | 11 | [line 3042](engines/TaC9%20V3%20Windows.ps1#L3042) | [15_Disable_Resume.ps1](engines/embedded-windows/15_Disable_Resume.ps1) |
| 16 | Disable Xbox Game Bar | 9 | [line 3043](engines/TaC9%20V3%20Windows.ps1#L3043) | [16_Disable_Xbox_Game_Bar.ps1](engines/embedded-windows/16_Disable_Xbox_Game_Bar.ps1) |
| 17 | DISM + SFC Full Repair | On demand | [line 3044](engines/TaC9%20V3%20Windows.ps1#L3044) | [17_Dism_And_SFC_Full_Repair_SOLO.ps1](engines/embedded-windows/17_Dism_And_SFC_Full_Repair_SOLO.ps1) |
| 18 | DISM RestoreHealth | On demand | [line 3045](engines/TaC9%20V3%20Windows.ps1#L3045) | [18_Dism_RestoreHealth_SOLO.ps1](engines/embedded-windows/18_Dism_RestoreHealth_SOLO.ps1) |
| 19 | SFC Scannow | On demand | [line 3046](engines/TaC9%20V3%20Windows.ps1#L3046) | [19_SFC_Scannow_SOLO.ps1](engines/embedded-windows/19_SFC_Scannow_SOLO.ps1) |
| 31 | Xanatos WuMgr + Windows Update Repair | On demand | [line 3047](engines/TaC9%20V3%20Windows.ps1#L3047) | [31_Windows_Update_Reset_SOLO.ps1](engines/embedded-windows/31_Windows_Update_Reset_SOLO.ps1) |
| 32 | Microsoft Store Repair | On demand | [line 3048](engines/TaC9%20V3%20Windows.ps1#L3048) | [32_Microsoft_Store_Repair_SOLO.ps1](engines/embedded-windows/32_Microsoft_Store_Repair_SOLO.ps1) |
| 33 | Xbox App Repair | On demand | [line 3049](engines/TaC9%20V3%20Windows.ps1#L3049) | [33_Xbox_App_Repair_SOLO.ps1](engines/embedded-windows/33_Xbox_App_Repair_SOLO.ps1) |
| 34 | Network Repair - Dual-PC / VPN Safe | On demand | [line 3050](engines/TaC9%20V3%20Windows.ps1#L3050) | [34_Network_DualPC_VPN_Safe_Repair_SOLO.ps1](engines/embedded-windows/34_Network_DualPC_VPN_Safe_Repair_SOLO.ps1) |
| 37 | Network Reset - Full Repair | On demand | [line 3051](engines/TaC9%20V3%20Windows.ps1#L3051) | [37_Network_Full_Reset_SOLO.ps1](engines/embedded-windows/37_Network_Full_Reset_SOLO.ps1) |
| 35 | Visual C++ Runtime Installer | On demand | [line 3052](engines/TaC9%20V3%20Windows.ps1#L3052) | [35_Visual_Cpp_Runtime_Installer_SOLO.ps1](engines/embedded-windows/35_Visual_Cpp_Runtime_Installer_SOLO.ps1) |
| 36 | DirectX Runtime Installer | On demand | [line 3053](engines/TaC9%20V3%20Windows.ps1#L3053) | [36_DirectX_Runtime_Installer_SOLO.ps1](engines/embedded-windows/36_DirectX_Runtime_Installer_SOLO.ps1) |
| 22 | Privacy: Activity / Location / Consumer Features | 28 | [line 3054](engines/TaC9%20V3%20Windows.ps1#L3054) | [22_Privacy_Activity_Location_ConsumerFeatures.ps1](engines/embedded-windows/22_Privacy_Activity_Location_ConsumerFeatures.ps1) |
| 23 | Remove Widgets / Copilot / Windows AI | 8 | [line 3055](engines/TaC9%20V3%20Windows.ps1#L3055) | [23_Widgets_Copilot_Windows_AI_Remove.ps1](engines/embedded-windows/23_Widgets_Copilot_Windows_AI_Remove.ps1) |
| 24 | Microsoft Edge Debloat | 17 | [line 3056](engines/TaC9%20V3%20Windows.ps1#L3056) | [24_Microsoft_Edge_Debloat.ps1](engines/embedded-windows/24_Microsoft_Edge_Debloat.ps1) |
| 25 | Explorer Auto Discovery / Home / Gallery Cleanup | 3 | [line 3057](engines/TaC9%20V3%20Windows.ps1#L3057) | [25_File_Explorer_Performance_Layout.ps1](engines/embedded-windows/25_File_Explorer_Performance_Layout.ps1) |
| 26 | Prefer IPv4 + Disable Teredo | 2 | [line 3058](engines/TaC9%20V3%20Windows.ps1#L3058) | [26_Network_IPv4_Preferred_Teredo_Disable.ps1](engines/embedded-windows/26_Network_IPv4_Preferred_Teredo_Disable.ps1) |
| 27 | FULL Disable IPv6 - Caution | 2 | [line 3059](engines/TaC9%20V3%20Windows.ps1#L3059) | [27_Network_FULL_Disable_IPv6_CAUTION.ps1](engines/embedded-windows/27_Network_FULL_Disable_IPv6_CAUTION.ps1) |
| 28 | Hibernation / Storage Sense / WPBT | 4 | [line 3060](engines/TaC9%20V3%20Windows.ps1#L3060) | [28_System_Background_Apps_Hibernation_Storage_WPBT.ps1](engines/embedded-windows/28_System_Background_Apps_Hibernation_Storage_WPBT.ps1) |
| 29 | Hard Disable Notification Center | 2 | [line 3061](engines/TaC9%20V3%20Windows.ps1#L3061) | [29_Hard_Notification_Center_Disable.ps1](engines/embedded-windows/29_Hard_Notification_Center_Disable.ps1) |
| 30 | Disable RDP Unsigned File Warnings | 2 | [line 3062](engines/TaC9%20V3%20Windows.ps1#L3062) | [30_RDP_Unsigned_File_Warnings_Disable_CAUTION.ps1](engines/embedded-windows/30_RDP_Unsigned_File_Warnings_Disable_CAUTION.ps1) |

## Services and advanced settings

The runtime filters the service profile to 168 allowed service targets in this build. The decoded profile exposes the configured service names, target startup modes, and desired running state. Eligibility on an individual PC also depends on service presence and policy. [Decoded service profile](settings/service-profile.json) · [Runtime profile filter](engines/TaC9%20V3%20Windows.ps1#L3104) · [Service worker](engines/TaC9%20V3%20Windows.ps1#L3160)

The eight advanced menus contain 35 supported choices in total. Each definition provides the setting ID, labels, values, and restart guidance. [Decoded advanced catalog](settings/advanced-registry.json) · [Apply dispatcher](src/PremiumWindowsAction.ps1#L706) · [Value worker](engines/TaC9%20V3%20Windows.ps1#L4042)

| Advanced setting | Choices | Definition |
| --- | ---: | --- |
| CSRSS Priority | 6 | [line 3897](engines/TaC9%20V3%20Windows.ps1#L3897) |
| TSC Sync Policy | 3 | [line 3910](engines/TaC9%20V3%20Windows.ps1#L3910) |
| Disable Interrupt Steering | 3 | [line 3920](engines/TaC9%20V3%20Windows.ps1#L3920) |
| Threaded DPC | 3 | [line 3930](engines/TaC9%20V3%20Windows.ps1#L3930) |
| IoLatencyCap | 6 | [line 3940](engines/TaC9%20V3%20Windows.ps1#L3940) |
| IOPageLockLimit | 6 | [line 3953](engines/TaC9%20V3%20Windows.ps1#L3953) |
| Queued Present Limit | 5 | [line 3966](engines/TaC9%20V3%20Windows.ps1#L3966) |
| Core Isolation / Memory Integrity + Driver Blocklist | 3 | [line 3978](engines/TaC9%20V3%20Windows.ps1#L3978) |

## Retained Set 1, Set 2, Set 3 and All 3 Sets

The premium Windows Cards page uses its own **Apply selected** route. The retained Windows engine also defines Set 1, Set 2, Set 3 and All 3 Sets. These assemble a list and pass it to a shared runner, which can add Power Plan V2 and schedule cleanup last. Their source remains available for reviewing the history and behavior of the retained engine. [Modern Apply selected](src/PremiumWindowsAction.ps1#L651) · [Set 1](engines/TaC9%20V3%20Windows.ps1#L6238) · [Set 2](engines/TaC9%20V3%20Windows.ps1#L6243) · [Set 3](engines/TaC9%20V3%20Windows.ps1#L6248) · [All 3 Sets](engines/TaC9%20V3%20Windows.ps1#L6254) · [Shared retained runner](engines/TaC9%20V3%20Windows.ps1#L6163)

## Verification

The isolated controls tests resolved 267 tracked setting IDs, parsed the embedded scripts, exercised four service modes for all 168 allowed targets, and checked all 35 advanced menu choices. The tests substitute fixtures for Windows writes. Hardware behavior, service availability, application installs and actual game launch depend on the PC. [Dispatcher regression test](tests/Test-WindowsOptimizationControlDispatch.ps1)
