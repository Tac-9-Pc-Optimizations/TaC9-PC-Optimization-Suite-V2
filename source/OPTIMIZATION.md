# Optimization Suite source guide

Start with the Windows command center to see which page each button opens. Follow the corresponding handler below to read the actual PowerShell implementation, Windows setting, or embedded card script. Line links work on GitHub. When reading the downloaded source locally, open the linked file and search for the named function or use the line number in the link target. [Windows command center](ui/index.html) · [Workspace routing](ui/assets/premium-workspaces.js#L60) · [Native action routes](src/PremiumShell.cs#L3205) · [Native query routes](src/PremiumShell.cs#L3269)

Browse the machine-readable catalog for every card, its tracked settings, the 168 eligible service targets and the 35 advanced choices. [Optimization control inventory](settings/optimization-control-inventory.json)

The **View source** dialog opens to the selected operation, such as the three commands used by DISM + SFC Full Repair. Windows Settings and individual tweaks also show affected registry values. Some previews cover a group, including the VALORANT checker and each service’s profile target. [Source viewer](ui/assets/premium-optimization-source.js) · [Offline action catalog](ui/assets/optimization-source.json)

Personal Settings writes the DWORD value 42 (0x2A) to `Win32PrioritySeparation` under `HKLM\SYSTEM\CurrentControlSet\Control\PriorityControl`. The profile uses this value for both gaming and streaming. Restore uses the value saved before Apply. [Personal Settings targets](src/PremiumPersonalSettingsV2.ps1#L47) · [Apply and Restore fixture](tests/Test-ReviewedPersonalPerformancePreset.ps1)

If the [Windows Search checks](tests/Test-ReviewedPersonalSearch.ps1) confirm that the WSearch service is missing, choosing **No** counts as already off. Choosing **Yes** reports that the service needs to be restored. Other independent settings can still run. [Results and error summaries](src/PremiumWindowsAction.ps1).

Personal Settings looks up eligible Windows services, applies their reviewed startup types, and saves the previous configuration for Restore. Choosing Xbox compatibility preserves the existing Xbox sign-in, game capture, controller, and Store download service settings. The profile preserves your Defender sample submission preference. If you confirm **No** for VALORANT, the [Personal Settings engine](src/PremiumPersonalSettingsV2.ps1) turns off the Windows hypervisor, VBS and Memory Integrity on eligible PCs after restart. This reduces protection and may prevent virtual machines and WSL2 from starting. The Suite skips this change when policy, firmware locks, drive protection or other checks prevent it. Firmware settings stay unchanged. [Virtualization and restore checks](tests/Test-VirtualizationProfile.ps1). Choosing Yes checks Windows security prerequisites and the installed Vanguard user service before proposing repairs. [Service reference](src/PremiumPersonalServiceReference.ps1) · [Startup configuration and Restore](src/PremiumPersonalServiceStartup.ps1) · [VALORANT settings](src/PremiumPersonalValorant.ps1)

Personal Settings offers **View source** inside its workspace and beside its Optimization Suite action. The viewer includes the launcher, the complete reviewed Apply and Restore workers, Recommended Debloat and Recommended Cleanup. [Source catalog builder](build-tools/Stage-OptimizationSource.ps1).

## Buttons and handlers

| Control | What it does | Source |
| --- | --- | --- |
| TaC9 Personal Settings • Apply / Restore | The Suite requires Search, VALORANT and Xbox choices. Apply requires a verified TaC9 settings backup. It requests a Windows restore point and warns you if Windows cannot confirm one. In that case, Apply continues with the TaC9 backup. Canceling still stops the run. After applying settings, the shell asks about Recommended Debloat and Recommended Cleanup separately. Both are skipped after 15 minutes without an answer. [Restore point checks](tests/Test-PersonalRestorePoint.ps1) and [maintenance choices](tests/Test-PersonalMaintenanceHandoff.ps1). | [Apply](src/PremiumWindowsAction.ps1#L880) · [Restore](src/PremiumWindowsAction.ps1#L970) · [Operation order](src/PremiumPersonalSettingsV2.ps1#L1833) · [Maintenance sequence](src/PremiumShell.cs) |
| Individual tweaks • View source, Apply, Reset, Undo | The recovery notice explains that individual tweaks do not automatically create a restore point. Filter by category or search to see the targets and recorded baseline for one tweak. Each tweak shows its registry changes for Apply and Reset. A saved original adds its Undo source. | [Source view](ui/assets/premium-workspaces.js) · [Definitions](src/PremiumPersonalSettingsV2.ps1#L1130) · [Apply / Undo](src/PremiumPersonalSettingsV2.ps1#L1335) |
| VALORANT Checker & Repair • Check PC, Fix Windows Settings, Restore repair backup | Check PC reads the Windows and Vanguard report. Fix and Restore use their own backup and deliver verified results to the checker. | [Check](src/PremiumValorantChecker.ps1#L678) · [Fix](src/PremiumValorantChecker.ps1#L720) · [Restore](src/PremiumValorantChecker.ps1#L765) |
| Windows Optimization Cards • View all controls, Search, Restore saved selection | Opens the catalog. Search filters the visible rows. Restoring the selection repopulates the checked rows from saved choices. Neither action runs a card. | [Card list](ui/assets/premium-workspaces.js#L1657) · [Search and selection](ui/assets/premium-workspaces.js#L1697) · [Catalog read](src/PremiumWindowsAction.ps1#L735) |
| Windows Optimization Cards • Apply selected, Run now | The UI sends selected non-solo IDs in a batch or opens a single-action confirmation. The adapter resolves IDs, creates the runner, and waits for the process result. | [Batch selection](ui/assets/premium-workspaces.js) · [Single card](ui/assets/premium-workspaces.js#L1685) · [Apply handler](src/PremiumWindowsAction.ps1#L811) · [Runner](engines/TaC9%20V3%20Windows.ps1#L4704) |
| View settings • Refresh, Apply whole card, Restore first-seen | Reads the card’s tracked rows and first-seen backup. The native adapter controls which individual settings and whole-card restores are available. | [Read](src/PremiumWindowsAction.ps1#L297) · [Restore card](src/PremiumWindowsAction.ps1#L396) · [Detail actions](ui/assets/premium-workspaces.js#L1823) |
| View settings • Apply or Restore a setting | Sends a card ID and setting ID. The adapter validates the target and verifies the new or restored value. | [Resolve setting](src/PremiumWindowsAction.ps1#L135) · [Apply / Restore](src/PremiumWindowsAction.ps1#L346) · [UI action](ui/assets/premium-workspaces.js#L1837) |
| Power Plan V2 / Original | Both appear in the card list. Original is a solo card. V2 has per-setting support and verifies the active power-plan identity. | [Selection](src/PremiumWindowsAction.ps1#L147) · [V2 verification](src/PremiumWindowsAction.ps1#L160) · [V2 per-setting handling](src/PremiumWindowsAction.ps1#L169) |
| Cleanup • Scan, Open folder, Clean selected | Opens the dedicated Cleanup workspace, which scans first, validates selected items and runs supported cleanup methods. The Personal Settings recommended pass has its own entry point. | [Scan](src/PremiumCleanupWorkspace.ps1#L910) · [Open folder](src/PremiumWindowsAction.ps1#L693) · [Clean](src/PremiumCleanupWorkspace.ps1#L1210) · [Recommended](src/PremiumCleanupWorkspace.ps1#L1226) |
| Startup Manager • Enable or disable an app or scheduled task | Reads startup entries or scheduled tasks and validates the ID and Boolean target before writing the chosen entry. | [Startup apps](src/PremiumStartupApps.ps1#L37) · [Change app](src/PremiumStartupApps.ps1#L78) · [Tasks](src/PremiumScheduledTasks.ps1#L58) · [Change task](src/PremiumScheduledTasks.ps1#L94) |
| Windows Settings • Change choice | Reads the Windows preferences catalog and routes the chosen setting ID and allowed choice to the preference worker. | [Catalog](src/PremiumWindowsPreferences.ps1#L596) · [Change choice](src/PremiumWindowsPreferences.ps1#L696) |
| Services Profile • Enable, Manual, Disable, Apply profile, Apply selected | Single-target actions send a service name and mode. A selected batch sends an explicit list of names, checked against the profile. | [Read services](src/PremiumWindowsAction.ps1#L759) · [Batch](src/PremiumWindowsAction.ps1#L829) · [One service](src/PremiumWindowsAction.ps1#L845) · [Windows worker](engines/TaC9%20V3%20Windows.ps1#L3206) |
| Advanced Registry • Select value, Apply, Refresh | Reads the live state for each advanced control and accepts a value from that control’s menu. | [Read controls](src/PremiumWindowsAction.ps1#L776) · [Apply](src/PremiumWindowsAction.ps1#L866) · [Generated worker](engines/TaC9%20V3%20Windows.ps1#L4088) |
| Gaming Network Diagnostics | Check your connection before and after COD starts, measure latency under load or copy a report. MW4 port changes and the short lease test require separate confirmation. | [Network diagnostics](src/PremiumNetworkDiagnostics.ps1) · [MW4 controls](diagnostics/mw4/TaC9-MW4-NAT.ps1) · [LibreSpeed tests](tests/Test-LibreSpeed.cjs) |
| Windows Repair | TaC9 OS and uncertain installations open on Diagnostics, with an extra warning for repairs and component cleanup. PCs with no TaC9 OS markers show standard repair options first. DISM CheckHealth, DISM ScanHealth and SFC VerifyOnly never run a repair. | [Detection and routing](src/PremiumShell.cs) · [Windows actions](src/PremiumWindowsAction.ps1) · [Detection tests](tests/Test-RepairDetection.ps1) · [Compatibility tests](tests/Test-RepairCompatibility.cjs) · [Diagnostic tests](tests/Test-WindowsReadOnlyDiagnostics.ps1) · [Component cleanup tests](tests/Test-StandaloneCleanupDispatch.ps1) |
| Repair, Reset & Runtime Tools • Run | Shows the repair and network categories from the catalog. DISM + SFC, standalone DISM, and standalone SFC have dedicated progress and final-result handling. The other tools run their card scripts. | [Workspace filter](ui/assets/premium-workspaces.js#L1645) · [Repair dispatcher](src/PremiumWindowsAction.ps1#L986) · [Other cards](src/PremiumWindowsAction.ps1#L811) |
| Optional & Caution Controls • View settings, Apply, Restore | Filters the shared catalog and uses the same card details, subset application and first-seen restore handlers. | [Filter](ui/assets/premium-workspaces.js#L1645) · [Read card](src/PremiumWindowsAction.ps1#L297) · [Apply](src/PremiumWindowsAction.ps1#L811) · [Restore](src/PremiumWindowsAction.ps1#L396) |
| Open Windows activity logs | Opens the Windows support log directory prepared by the Suite. | [Open logs](src/PremiumWindowsAction.ps1#L981) |

## Windows card scripts

The catalog exposes 34 cards. On this build, 23 have tracked settings and 11 run on demand. The tracked count measures distinct settings the Suite can read. A card can additionally run commands and package actions, so use its full script when reviewing what it does. Original Power Plan exposes one live check. Cleanup has a separate workspace. [Catalog](engines/TaC9%20V3%20Windows.ps1#L3075) · [Live-setting definitions](engines/TaC9%20V3%20Windows.ps1#L1710) · [Status classification](engines/TaC9%20V3%20Windows.ps1#L2779) · [Legacy Cleanup script](engines/embedded-windows/06_Full_System_Cleanup.ps1)

| ID | Card | Tracked settings | Catalog row | Script |
| ---: | --- | ---: | ---: | --- |
| 1 | Gaming Optimizations | 19 | [line 3076](engines/TaC9%20V3%20Windows.ps1#L3076) | [01_Gaming_Optimizations.ps1](engines/embedded-windows/01_Gaming_Optimizations.ps1) |
| 2 | Disable Telemetry | 27 | [line 3077](engines/TaC9%20V3%20Windows.ps1#L3077) | [02_Disable_Telemetry.ps1](engines/embedded-windows/02_Disable_Telemetry.ps1) |
| 3 | Defender Safe Scan CPU / Idle Only | 4 | [line 3077](engines/TaC9%20V3%20Windows.ps1#L3077) | [03_Defender_Scan_CPU.ps1](engines/embedded-windows/03_Defender_Scan_CPU.ps1) |
| 4 | Disable FSO + Latency Registry Edits | 25 | [line 3078](engines/TaC9%20V3%20Windows.ps1#L3078) | [04_Latency_FSO_MPO_BCD.ps1](engines/embedded-windows/04_Latency_FSO_MPO_BCD.ps1) |
| 5 | Network Tweaks | On demand | [line 3079](engines/TaC9%20V3%20Windows.ps1#L3079) | [05_Network_Tweaks.ps1](engines/embedded-windows/05_Network_Tweaks.ps1) |
| 7 | TaC-_-9 Power Plan V2 | 5 | [line 3081](engines/TaC9%20V3%20Windows.ps1#L3081) | [07_Power_Plan_CPU_Responsiveness.ps1](engines/embedded-windows/07_Power_Plan_CPU_Responsiveness.ps1) |
| 38 | TaC-_-9 Power Plan (Original) | 1 | [line 3082](engines/TaC9%20V3%20Windows.ps1#L3082) | [38_Power_Plan_Original.ps1](engines/embedded-windows/38_Power_Plan_Original.ps1) |
| 8 | Graphics / GPU Scheduling | 9 | [line 3083](engines/TaC9%20V3%20Windows.ps1#L3083) | [08_Graphics_GPU_Scheduling.ps1](engines/embedded-windows/08_Graphics_GPU_Scheduling.ps1) |
| 9 | Input / USB / Controller Latency | 10 | [line 3084](engines/TaC9%20V3%20Windows.ps1#L3084) | [09_Input_USB_Controller_Latency.ps1](engines/embedded-windows/09_Input_USB_Controller_Latency.ps1) |
| 10 | Storage / NVMe Game Loads | 6 | [line 3085](engines/TaC9%20V3%20Windows.ps1#L3085) | [10_Storage_NVMe_Game_Loads.ps1](engines/embedded-windows/10_Storage_NVMe_Game_Loads.ps1) |
| 12 | Background Noise Reduction | 7 | [line 3086](engines/TaC9%20V3%20Windows.ps1#L3086) | [12_Visual_Background_Noise_Reduction.ps1](engines/embedded-windows/12_Visual_Background_Noise_Reduction.ps1) |
| 13 | Custom Performance Visual Effects | 37 | [line 3087](engines/TaC9%20V3%20Windows.ps1#L3087) | [13_Adjust_For_Best_Performance.ps1](engines/embedded-windows/13_Adjust_For_Best_Performance.ps1) |
| 14 | Disable Notifications | 29 | [line 3087](engines/TaC9%20V3%20Windows.ps1#L3087) | [14_Disable_Notifications.ps1](engines/embedded-windows/14_Disable_Notifications.ps1) |
| 15 | Disable Resume | 11 | [line 3088](engines/TaC9%20V3%20Windows.ps1#L3088) | [15_Disable_Resume.ps1](engines/embedded-windows/15_Disable_Resume.ps1) |
| 16 | Disable Xbox Game Bar | 9 | [line 3089](engines/TaC9%20V3%20Windows.ps1#L3089) | [16_Disable_Xbox_Game_Bar.ps1](engines/embedded-windows/16_Disable_Xbox_Game_Bar.ps1) |
| 17 | DISM + SFC Full Repair | On demand | [line 3090](engines/TaC9%20V3%20Windows.ps1#L3090) | [17_Dism_And_SFC_Full_Repair_SOLO.ps1](engines/embedded-windows/17_Dism_And_SFC_Full_Repair_SOLO.ps1) |
| 18 | DISM RestoreHealth | On demand | [line 3091](engines/TaC9%20V3%20Windows.ps1#L3091) | [18_Dism_RestoreHealth_SOLO.ps1](engines/embedded-windows/18_Dism_RestoreHealth_SOLO.ps1) |
| 19 | SFC Scannow | On demand | [line 3092](engines/TaC9%20V3%20Windows.ps1#L3092) | [19_SFC_Scannow_SOLO.ps1](engines/embedded-windows/19_SFC_Scannow_SOLO.ps1) |
| 31 | Xanatos WuMgr + Windows Update Repair | On demand | [line 3093](engines/TaC9%20V3%20Windows.ps1#L3093) | [31_Windows_Update_Reset_SOLO.ps1](engines/embedded-windows/31_Windows_Update_Reset_SOLO.ps1) |
| 32 | Microsoft Store Repair | On demand | [line 3094](engines/TaC9%20V3%20Windows.ps1#L3094) | [32_Microsoft_Store_Repair_SOLO.ps1](engines/embedded-windows/32_Microsoft_Store_Repair_SOLO.ps1) |
| 33 | Xbox App Repair | On demand | [line 3095](engines/TaC9%20V3%20Windows.ps1#L3095) | [33_Xbox_App_Repair_SOLO.ps1](engines/embedded-windows/33_Xbox_App_Repair_SOLO.ps1) |
| 34 | Network Repair - Dual-PC / VPN Safe | On demand | [line 3096](engines/TaC9%20V3%20Windows.ps1#L3096) | [34_Network_DualPC_VPN_Safe_Repair_SOLO.ps1](engines/embedded-windows/34_Network_DualPC_VPN_Safe_Repair_SOLO.ps1) |
| 37 | Network Reset - Full Repair | On demand | [line 3097](engines/TaC9%20V3%20Windows.ps1#L3097) | [37_Network_Full_Reset_SOLO.ps1](engines/embedded-windows/37_Network_Full_Reset_SOLO.ps1) |
| 35 | Visual C++ Runtime Installer | On demand | [line 3098](engines/TaC9%20V3%20Windows.ps1#L3098) | [35_Visual_Cpp_Runtime_Installer_SOLO.ps1](engines/embedded-windows/35_Visual_Cpp_Runtime_Installer_SOLO.ps1) |
| 36 | DirectX Runtime Installer | On demand | [line 3099](engines/TaC9%20V3%20Windows.ps1#L3099) | [36_DirectX_Runtime_Installer_SOLO.ps1](engines/embedded-windows/36_DirectX_Runtime_Installer_SOLO.ps1) |
| 22 | Privacy: Activity / Location / Consumer Features | 28 | [line 3100](engines/TaC9%20V3%20Windows.ps1#L3100) | [22_Privacy_Activity_Location_ConsumerFeatures.ps1](engines/embedded-windows/22_Privacy_Activity_Location_ConsumerFeatures.ps1) |
| 23 | Remove Widgets / Copilot / Windows AI | 8 | [line 3101](engines/TaC9%20V3%20Windows.ps1#L3101) | [23_Widgets_Copilot_Windows_AI_Remove.ps1](engines/embedded-windows/23_Widgets_Copilot_Windows_AI_Remove.ps1) |
| 24 | Microsoft Edge Debloat | 17 | [line 3102](engines/TaC9%20V3%20Windows.ps1#L3102) | [24_Microsoft_Edge_Debloat.ps1](engines/embedded-windows/24_Microsoft_Edge_Debloat.ps1) |
| 25 | Explorer Auto Discovery / Home / Gallery Cleanup | 3 | [line 3103](engines/TaC9%20V3%20Windows.ps1#L3103) | [25_File_Explorer_Performance_Layout.ps1](engines/embedded-windows/25_File_Explorer_Performance_Layout.ps1) |
| 26 | Prefer IPv4 + Disable Teredo | 2 | [line 3104](engines/TaC9%20V3%20Windows.ps1#L3104) | [26_Network_IPv4_Preferred_Teredo_Disable.ps1](engines/embedded-windows/26_Network_IPv4_Preferred_Teredo_Disable.ps1) |
| 27 | FULL Disable IPv6 - Caution | 2 | [line 3105](engines/TaC9%20V3%20Windows.ps1#L3105) | [27_Network_FULL_Disable_IPv6_CAUTION.ps1](engines/embedded-windows/27_Network_FULL_Disable_IPv6_CAUTION.ps1) |
| 28 | Hibernation / Storage Sense / WPBT | 4 | [line 3106](engines/TaC9%20V3%20Windows.ps1#L3106) | [28_System_Background_Apps_Hibernation_Storage_WPBT.ps1](engines/embedded-windows/28_System_Background_Apps_Hibernation_Storage_WPBT.ps1) |
| 29 | Hard Disable Notification Center | 2 | [line 3107](engines/TaC9%20V3%20Windows.ps1#L3107) | [29_Hard_Notification_Center_Disable.ps1](engines/embedded-windows/29_Hard_Notification_Center_Disable.ps1) |
| 30 | Disable RDP Unsigned File Warnings | 2 | [line 3108](engines/TaC9%20V3%20Windows.ps1#L3108) | [30_RDP_Unsigned_File_Warnings_Disable_CAUTION.ps1](engines/embedded-windows/30_RDP_Unsigned_File_Warnings_Disable_CAUTION.ps1) |

## Services and advanced settings

The runtime filters the service profile to 168 allowed service targets in this build. The decoded profile exposes the configured service names, target startup modes, and desired running state. Eligibility on an individual PC also depends on service presence and policy. [Decoded service profile](settings/service-profile.json) · [Runtime profile filter](engines/TaC9%20V3%20Windows.ps1#L3150) · [Service worker](engines/TaC9%20V3%20Windows.ps1#L3206)

The eight advanced menus contain 35 supported choices in total. Each definition provides the setting ID, labels, values, and restart guidance. [Decoded advanced catalog](settings/advanced-registry.json) · [Apply dispatcher](src/PremiumWindowsAction.ps1#L866) · [Value worker](engines/TaC9%20V3%20Windows.ps1#L4088)

| Advanced setting | Choices | Definition |
| --- | ---: | --- |
| CSRSS Priority | 6 | [line 3943](engines/TaC9%20V3%20Windows.ps1#L3943) |
| TSC Sync Policy | 3 | [line 3956](engines/TaC9%20V3%20Windows.ps1#L3956) |
| Disable Interrupt Steering | 3 | [line 3966](engines/TaC9%20V3%20Windows.ps1#L3966) |
| Threaded DPC | 3 | [line 3976](engines/TaC9%20V3%20Windows.ps1#L3976) |
| IoLatencyCap | 6 | [line 3986](engines/TaC9%20V3%20Windows.ps1#L3986) |
| IOPageLockLimit | 6 | [line 3999](engines/TaC9%20V3%20Windows.ps1#L3999) |
| Queued Present Limit | 5 | [line 4012](engines/TaC9%20V3%20Windows.ps1#L4012) |
| Core Isolation / Memory Integrity + Driver Blocklist | 3 | [line 4024](engines/TaC9%20V3%20Windows.ps1#L4024) |

## Retained Set 1, Set 2, Set 3 and All 3 Sets

The premium Windows Cards page uses its own **Apply selected** route. The retained Windows engine also defines Set 1, Set 2, Set 3 and All 3 Sets. These assemble a list and pass it to a shared runner, which can add Power Plan V2 and schedule cleanup last. Their source remains available for reviewing the history and behavior of the retained engine. [Modern Apply selected](src/PremiumWindowsAction.ps1#L811) · [Set 1](engines/TaC9%20V3%20Windows.ps1#L6284) · [Set 2](engines/TaC9%20V3%20Windows.ps1#L6289) · [Set 3](engines/TaC9%20V3%20Windows.ps1#L6294) · [All 3 Sets](engines/TaC9%20V3%20Windows.ps1#L6300) · [Shared retained runner](engines/TaC9%20V3%20Windows.ps1#L6209)

## Verification

The isolated controls tests resolved 267 tracked setting IDs, parsed the embedded scripts, exercised four service modes for all 168 allowed targets, and checked all 35 advanced menu choices. The tests substitute fixtures for Windows writes. Hardware behavior, service availability, application installs and actual game launch depend on the PC. [Dispatcher regression test](tests/Test-WindowsOptimizationControlDispatch.ps1)
