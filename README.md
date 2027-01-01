# TaC9 PC Optimization Suite V3

**Windows optimization, repair, NVIDIA driver setup, game configuration, app updates, cleanup, and PC health in one desktop suite.**

TaC9 brings the everyday work of setting up and maintaining a gaming PC into one coordinated Windows interface. Review system information, choose Windows settings, perform a clean NVIDIA driver setup, install the TaC9 Call of Duty configuration, remove unwanted apps, review supported app updates, clean selected caches and temporary files, configure ISLC, and investigate hardware or Windows reliability issues without searching through separate tool folders.

**All TaC9 Suite workspaces are free.** Open any tool without entering a license key. TaC9 OS Level 3 Opti is a separate service.

**Inspect the source.** Browse the Windows settings and registry changes, follow the actions behind each Suite screen, or look up the third-party tools used by the app. The source guide identifies the release it covers. [Suite source](source/README.md) · [Optimization controls and scripts](source/OPTIMIZATION.md)

[Download](#download) | [Included Apps](#included-apps) | [Getting Started](#getting-started) | [Support](#support) | [Release Notes](docs/RELEASE-NOTES.md)

![Earlier V3 dashboard preview with eight-app navigation](docs/screenshots/suite.png)

> These screenshots show earlier V3 builds and do not include the newer Cleanup and App Updater workspaces. The current sidebar also includes Home, MW4 Network Test and Windows Settings. The COD installer screenshot shows the prepared 13.0.10 interface with results from a read-only query on the test PC. Hardware and sensor values come from the test PC, and other maintenance states use the UI test harness. No driver cleanup, repair, or app removal was performed for these screenshots. Available readings depend on your PC.

## New in V3

- **13.0.31.10 Personal Settings recovery and Windows Search.** Apply requires a verified TaC9 settings backup. If Windows cannot confirm a new restore point, the Suite warns you and continues. The Suite also reports when Windows Search is missing. [Release notes](docs/RELEASE-NOTES.md)

- **13.0.31.9 Personal Settings and GPU usage.** Review the new VALORANT **No** behavior before applying Personal Settings. It reduces Windows protections on eligible PCs. Decorative globes now pause in the background. [Release notes](docs/RELEASE-NOTES.md)

- **13.0.31.8 Classic HD and update controls.** The classic desktop icon returns with larger lettering. Review Suite updates before installing, find your existing Round 2 coupon on Home and compare network conditions when COD starts. [Release notes](docs/RELEASE-NOTES.md)

- **13.0.31.7 Gaming Network Diagnostics.** Check your connection and measure how downloads and uploads affect response times with the built-in LibreSpeed test. [Release notes](docs/RELEASE-NOTES.md)

- **13.0.31.6 Windows Repair.** The Suite detects TaC9 OS and opens diagnostics first. Check for problems without automatically running repairs. [Release notes](docs/RELEASE-NOTES.md)

- **13.0.31.5 Personal Settings and Individual Tweaks.** Review the profile, answer three questions and choose Debloat and Cleanup separately afterward. Find individual tweaks by category or search. [Release notes](docs/RELEASE-NOTES.md).

- **13.0.31.4 NVIDIA Profile Inspector update.** The new 617.42 profile is available throughout GPU Studio. A one-time notice on Home shows which step to take for your installed NVIDIA driver. [Release notes](docs/RELEASE-NOTES.md)

- **13.0.31.3 Christmas tickets and Personal Settings source.** This release added ticket access from Home. Read the launcher, Apply, Restore, Debloat and Cleanup code in Personal Settings. [Release notes](docs/RELEASE-NOTES.md).

- **13.0.31.2 Christmas Gift Round 2.** Round 2 replaced the first draw and has since closed. Personal Settings adds an Xbox compatibility choice and updates VALORANT checks and Windows service configuration. [Release notes](docs/RELEASE-NOTES.md).

- **13.0.31.0 Christmas Edition.** This release introduced the seasonal desktop icon and made every Suite workspace free to open. [Release notes](docs/RELEASE-NOTES.md).

- **13.0.30.2 startup globe and Personal Settings.** The splash and desktop icon now share the centered TaC-_-9 SUITE emblem. Applying Personal Settings sets the Windows CPU scheduling value to 42 (0x2A). [Release notes](docs/RELEASE-NOTES.md).
- **13.0.30.1 desktop icon controls.** Show or hide all desktop icons or change the five Windows icons individually. The Suite checks the active Explorer desktop after applying your choice. [Release notes](docs/RELEASE-NOTES.md).
- **13.0.30.0 Windows Settings and source previews.** Change supported preferences in the current session, inspect the commands for individual tweaks and repair cards, and review startup entries, scheduled tasks and MW4 network measurements. [See the release notes](docs/RELEASE-NOTES.md).
- **13.0.29.2 App Updater and NVIDIA preset:** Adds the tenth workspace for selected app updates, available-update search, installer prompts, and installed-version verification. Uses the supplied **621.24.txt** NVIDIA profile throughout GPU Studio. **Create Request** now includes the saved license key. [How to use these changes](docs/RELEASE-NOTES.md).

- **13.0.28.0 license details and NVIDIA startup:** Adds a readable name/key/date view and **License Details.txt**, plus verified Control Panel process-handoff handling and one limited initialization retry in GPU Studio driver setup. [Use the new license view and read the fixes](docs/RELEASE-NOTES.md).

- **13.0.27.0 NVIDIA profile Apply:** **No license key required.** The standalone action imports and saves the bundled **621.14.txt** profile only, without additional Control Panel, advanced 3D, refresh-rate, OpenGL, or ReBAR adjustments outside the profile. [How to apply and release notes](docs/RELEASE-NOTES.md).

Release entries retain their historical preset versions. Current standalone profile Apply behavior and the bundled preset are described in [GPU Studio](#gpu-studio).

- **13.0.26.1 corrected MW4 preset:** Disables the custom FPS limiter in the supplied replacement config for Steam, Battle.net, and Xbox. Retains the DLSS Transformer model, NVIDIA **621.14.txt** preset, and Intel HT-aware worker selection. If you applied the MW4 config from 13.0.26.0, install it again from 13.0.26.1. [Apply instructions and release notes](docs/RELEASE-NOTES.md).

- **13.0.26.0 MW4 and NVIDIA presets:** Updates the shared MW4 config for Steam, Battle.net, and Xbox with 300 FPS limits and the DLSS Transformer model. Uses **621.14.txt** throughout GPU Studio. Intel P-core worker selection now accounts for active Hyper-Threading: eight P cores with HT select seven workers; eight without HT select four. [Apply instructions and release notes](docs/RELEASE-NOTES.md).

- **13.0.25.0 Cleanup workspace:** Adds a dedicated category for scanning and selecting temporary files, browser caches, Windows cleanup tasks, and GPU/game shader caches, with clear removal and retained-item results. Recycle Bin runs last and requires confirmation to empty the current account's whole bin across all drives. [Read the update notes](docs/RELEASE-NOTES.md).

- **13.0.24.10 NVIDIA profile update:** Uses **620.21.txt** across GPU Studio driver workflows, profile apply, the portable/Desktop Inspector package, and cached defaults. Apply it to an existing driver with **GPU Studio → Apply NVIDIA Profile Inspector Profile**; no driver reinstall is needed. [Read the update notes](docs/RELEASE-NOTES.md).

- **13.0.24.9 MW4 config update:** Updates the shared preset for Steam, Battle.net, and Xbox App to Fullscreen Borderless with the CNN DLSS model. Test Fullscreen Exclusive and Borderless, then use whichever feels better on your system. Apply the revised config from **COD Config Installer** after updating. [Read the update notes](docs/RELEASE-NOTES.md).

- **13.0.24.8 NVIDIA profile update:** Uses the new **617.21.txt** profile throughout driver setup, GPU Studio apply, Desktop Inspector, and cached defaults, with per-PC OpenGL handling. To apply it to an existing driver, update the Suite and run **GPU Studio → Apply NVIDIA Profile Inspector Profile**. [Read the update notes](docs/RELEASE-NOTES.md).

- **13.0.24.7 GPU rollback fix:** Keeps the earlier saved driver when reinstalling the same version, waits for a verified driver package before replacing the record, and marks rollback **Already installed** when the saved version is the one currently running. [Read the update notes](docs/RELEASE-NOTES.md).

- **13.0.24.6 DISM/SFC repair update:** Refreshes older or damaged cached repair scripts, preserves Windows error codes and missing-repair-file guidance, and corrects failed or incomplete repair reporting. [Read the update notes](docs/RELEASE-NOTES.md).

- **13.0.24.5 NVIDIA Control Panel fix:** That release made automatic driver setup and standalone profile Apply select **Use the advanced 3D image settings**, apply it, and reopen Control Panel to verify it was saved. Standalone Apply no longer performs this extra step as of 13.0.27.0. [Read the update notes](docs/RELEASE-NOTES.md).

**For installations completed before the 13.0.24.5 fix:** Open **NVIDIA Control Panel → Adjust image settings with preview → Use the advanced 3D image settings**, then click **Apply**. You do not need to reinstall your NVIDIA driver.

- **13.0.24.3 MW4 config revision:** Turns depth of field off in the shared MW4 preset for Xbox, Battle.net, and Steam. Existing per-PC hardware and window settings are preserved. [Read the update notes](docs/RELEASE-NOTES.md).

- **13.0.24.2 automatic update reliability:** Retries interrupted downloads and temporary startup failures, keeps update recovery visible in the app, and records verified installation/restart outcomes. Available under the same 13.0.24 release. [Read the update notes](docs/RELEASE-NOTES.md).

- **13.0.24.1 MW4 config revision:** Sets both MW4 display-mode preferences to Fullscreen and changes DLSS from Ultra Performance to Maximum Performance. Available under the same 13.0.24 release. [Read the update notes](docs/RELEASE-NOTES.md).

- **13.0.24 MW4 config update:** Adds the current MW4 config for Battle.net, Steam, and Xbox App, with per-PC display/device preservation, original-file restore, and validated MW4 shader-cache cleanup. The game selector now shows BOPS7 and MW4. [Read the update notes](docs/RELEASE-NOTES.md).

- **13.0.23 startup compatibility update:** Keeps the honey/globe opening as high-quality 1080p, 60-fps animation without building the full 3D scene at startup. The globe rotates slowly while preparation finishes; readiness then triggers acceleration, honey pull-in, the burst, and the workspace fade. Missing or stalled playback has a bounded fallback; verification and licensing remain intact. Published under the existing 13.0.20 release page, with automatic checks when supported existing copies are opened. [Read the update notes](docs/RELEASE-NOTES.md).

- **13.0.20:** New animated blue/gold honey splash, honey-coated preparation lettering, and matching Suite emblem and launcher icon. The prepared workspace now fades in smoothly beneath the splash, with no deep zoom through the emblem. Obsolete splash assets and embedded artwork copies have been removed. All eight workspaces and six interface languages remain included. [See the new splash](docs/screenshots/honey-splash.png).

- **13.0.19.1:** Publishes the newer Personal Settings profile with System Responsiveness, queued-present, I/O latency, and physical-adapter TCP settings. That version disabled virtualization on eligible PCs unless VALORANT was selected. Version 13.0.31.8 kept those settings when you chose No. Includes the full header version, repaired startup updater, DDU repair, and resolved GPU log cleanup. [Review profile behavior and all changes](docs/RELEASE-NOTES.md).

- **13.0.16, file 13.0.16.4:** Fixes an updater failure that could find and download the update but stop while checking the file. SHA-256 checks now run directly inside the app and replacement helper, preserving download verification. Includes the full build number next to **PC OPTIMIZATIONS | V3**, fresh update requests, DDU repair, and cleanup of resolved GPU logs. An affected older updater may need a one-time fresh download. No need to rerun Personal Settings. [Read the maintenance update notes](docs/RELEASE-NOTES.md).

- **13.0.16 language update:** Saved language selection in English, Spanish, Brazilian Portuguese, French, German, and Arabic. Translated controls, confirmations, and PC Health Center retain the original left navigation and card layout, with improved compact-window text fitting. No need to rerun Personal Settings for this update. [Read all changes](docs/RELEASE-NOTES.md).

- **13.0.15, file 13.0.15.1:** Every Apply of the newer Personal Settings now removes older MPO/fullscreen-disable overrides in both normal and VALORANT profiles, with backup and verification. Run that profile to apply the reset; updating alone does not change settings. Includes the new 617.42 NVIDIA profile throughout GPU setup and GPU Studio, Disable MPO unchecked in new NVCleanstall packages, and Preferred refresh rate explicitly saved and verified as Application-controlled. Includes Fortnite, VALORANT, COD Modern Warfare 4, and GOG profile changes. [Read all changes](docs/RELEASE-NOTES.md).

- **13.0.14, file 13.0.14.1:** Updated the NVIDIA profile for the 617.14 driver update across GPU setup, GPU Studio apply, desktop Inspector, and cached defaults. Fixes missing OpenGL GPU selections and continues with the existing/default choice when the GPU selection cannot be read reliably. [Read the update notes](docs/RELEASE-NOTES.md).

- **13.0.13, checklist update (file 13.0.13.1):** Added a 19-item VALORANT checklist with current state, next steps, attention counts, search, and expandable details. The complete Suite also includes VALORANT Checker & Repair, the rebuilt Personal Settings profile with Old TaC Settings preserved, an editable VALORANT selector, Windows Search choice, and standalone Full System Cleanup. [Read the full update notes](docs/RELEASE-NOTES.md).

- **13.0.12, September 19 update:** Added the new default NVIDIA profile across automatic GPU setup and GPU Studio. Fixed standalone profile apply being blocked by an old driver backup, and improved per-monitor scaling override. Includes the BO7 shader-cache and Personal Settings fixes. [Read the update notes](docs/RELEASE-NOTES.md).

- **13.0.11:** Fixed GPU setup stopping at 11% with “The detected GPU changed during driver selection” on fresh NVIDIA installations. Driver selection checks the actual NVIDIA hardware and waits for the compatible driver list to finish loading. [Read the update notes](docs/RELEASE-NOTES.md).

- **13.0.10:** Combines the recent maintenance updates: custom-resolution support, GPU setup fixes, automatic COD CPU worker selection and Open Config Folder, individual Windows tweak controls, and Power Plan V2. [Read the combined update notes](docs/RELEASE-NOTES.md).

- **13.0.9:** Fixed DISM/SFC repair reporting, added a ScanHealth baseline, and made live and final verdicts agree. Unverified or incomplete repairs show a warning.

- **13.0.8:** Removed the automatic NVIDIA Control Panel preview-page step. GPU setup no longer opens Control Panel for it.

- **13.0.7:** Fixed the final monitor-identity checkpoint error, added duplicated-display targets and color read-back checks, and moved scaling-override persistence after the other display changes.

- **13.0.6:** Roll Back Driver reinstalls the saved previous NVIDIA driver through NVCleanstall and DDU. Installs save a small previous-driver record, and the GPU progress window can be closed and reopened. [GPU installation and rollback guide](docs/GPU-ROLLBACK.md).

- A full-screen animated startup with the rotating honey-coated TaC9 globe, continuously flowing blue/gold honey, and a short crossfade into the prepared Suite.
- Larger, clearer text and content-aware scrolling throughout the suite, including the 1080p and scaled-window layout fixes.
- Expanded PC Health Center sensor tables with **Current, Min, Max, Average, Source, and State**, plus device and reading-type filters.
- CPU, GPU, RAM, motherboard, and storage monitoring where supported, including temperatures, voltages, wattages, clocks, utilization, cooling, current, transfer rates, and memory activity.
- CPU-sensor diagnostics with an optional, explicitly confirmed installation of the official signed PawnIO support component when needed.
- **13.0.1:** CPU access-failure detection and read validation, so failed Ryzen register reads are shown as unavailable instead of misleading live clock, VID, or power values. Reports include provider and hardware-access diagnostics.
- A GPU preflight fix for the GPU-Z/HWiNFO `Add` error, corrected status reporting, and no false 100% completion on failed operations.

Use Home for PC information, Windows Settings for preferences, and MW4 Network Test for connection testing. The repository keeps its original `TaC9-PC-Optimization-Suite-V2` address so established links and update feeds continue to work; **the current application is V3**.

## Download

**Current Windows release · TaC9 Suite V3 13.0.31.10**

**[Download TaC9 V3 for Windows](https://github.com/Tac-9-Pc-Optimizations/TaC9-PC-Optimization-Suite-V2/releases/download/v13.0.31.10/TaC9-PC-Optimization-Suite-V3.exe)**

[All releases and release notes](https://github.com/Tac-9-Pc-Optimizations/TaC9-PC-Optimization-Suite-V2/releases) | [SHA-256 checksum](docs/RELEASE-NOTES.md#download-verification)

One complete Windows executable, `TaC9-PC-Optimization-Suite-V3.exe`, includes the Suite and its workspaces. The COD Config Installer is included inside the suite, not offered here as a separate executable. Version 13.0.31.10 is 694,101,056 bytes. Blender and Node.js are not required to run the suite.

**Updating from 13.0.31.7?** Close and reopen the Suite to start the update. If your copy cannot install it, close the Suite and use the official Windows download above. The updater reads the signed manifest for you.

**On 13.0.31.8 and later**, the Suite checks for updates automatically at startup. To install the update, select **Check for updates** and choose **Yes**. Choose **No** to keep your current version. [How update approvals work](#updates-on-startup)

If Windows Security blocks a download, leave it quarantined and contact [TaC9 support](#support) with the version and exact detection name.

The X3D Core Tester, CoreCycler, and y-cruncher are not included in this release.

### PowerShell Download

Run this short command in Windows PowerShell 5.1 or PowerShell 7:

```powershell
irm https://raw.githubusercontent.com/Tac-9-Pc-Optimizations/TaC9-PC-Optimization-Suite-V2/main/win.ps1 | iex
```

It runs the [readable download script](win.ps1) from this official repository. The command is unchanged from V2. The script downloads the **latest published suite to your Desktop as `TaC9-PC-Optimization-Suite-V3.exe`**, verifies the signed release manifest and the executable's SHA-256, and reports the saved file location. An existing download is left intact if verification fails; a matching current download is reused.

Only the same-named Desktop executable is replaced after successful verification. Other TaC9 executables, folders, shortcuts, license keys, settings, backups, and logs are not removed or changed. This is a downloader, not an uninstaller for previous TaC9 suites.

The script does **not** launch the app, request administrator access, change execution policy, or disable Windows security protections. The short command executes a downloaded script, so use only this official URL and review [win.ps1](win.ps1) before running it. Download verification is not a Windows Authenticode publisher signature.

<details>
<summary>Manual download of V3 13.0.31.10 without running a hosted script</summary>

```powershell
$url = 'https://github.com/Tac-9-Pc-Optimizations/TaC9-PC-Optimization-Suite-V2/releases/download/v13.0.31.10/TaC9-PC-Optimization-Suite-V3.exe'
$file = Join-Path ([Environment]::GetFolderPath('Desktop')) 'TaC9-PC-Optimization-Suite-V3.exe'
Invoke-WebRequest -Uri $url -OutFile $file -UseBasicParsing
if ((Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash -ne 'DA9635F64B2941D07D63F56F40B2FB42B5996EE493298463DCA2F1793AAFD049') { throw 'Download checksum mismatch. Do not run this file.' }
Write-Host "Download verified: $file"
```

</details>

Open the downloaded executable when you are ready, then follow [Getting Started](#getting-started). Administrator permission is required for system-changing actions; downloading the file alone does not require elevation.

## Included Apps

| Workspace | What it does |
| --- | --- |
| [Home](#home) | Detected hardware, Windows, security, power plan and drive space. |
| [Windows Settings](#windows-settings) | Desktop, taskbar, gaming and Windows preferences with supported live updates. |
| [MW4 Network Test](#mw4-network-test) | Check your connection, compare game sessions and test latency during downloads and uploads. |
| [Optimization Suite](#optimization-suite) | Individual tweaks, startup apps, scheduled tasks, Windows optimization controls, personal settings, service profiles, and selected advanced settings. |
| [Windows Repair](#windows-repair) | Automatic TaC9 OS detection, diagnostic scans, optional DISM and SFC repairs and saved results. |
| [GPU Studio](#gpu-studio) | One-click NVIDIA driver cleanup, debloat, newest compatible driver installation, and TaC9 profile setup. |
| [COD Config Installer](#cod-config-installer) | Game- and platform-specific configuration installation, original-file backups, and guarded shader-cache cleanup. |
| [Debloat Tool](#debloat-tool) | Application discovery, reviewed uninstall selections, and constrained app-owned leftover cleanup. |
| [ISLC Setup](#islc-setup) | ISLC installation, detected-memory presets, startup configuration, and monitoring setup. |
| [PC Health Center](#pc-health-center) | Supported live sensors, storage and memory information, Windows reliability evidence, and report export. |
| [Cleanup](#cleanup) | Scan and select temporary files, browser and shader caches, Windows cleanup tasks, and Recycle Bin, with detailed results. |
| [App Updater](#app-updater) | Scan supported app updates, search available versions, review selected installers, preserve exclusions, and verify per-app outcomes. |
| [TaC9 Socials](#tac9-socials) | Official community, support, and video channels. |

### Home

Home opens to a summary of the current PC. Choose **Refresh** to update the readings or **Task Manager** to open the Windows tool.

### Windows Settings

Choose a preference to see its available values. Open **View source** to inspect the operation and **Registry values** to see the affected registry paths. The setting row shows the TaC9 recommendation when one is available.

### MW4 Network Test

Open **Gaming Network Diagnostics** to check your connection. You can also select **Network diagnostics** after completing Personal Settings.

| Goal | What to do |
|---|---|
| Check MW4 connectivity | In the MW4 lobby, select **Run diagnostics** to check router discovery, UDP 3074, response times, missed replies and adapter status. |
| Compare launch conditions | Select **Watch COD launch** before starting the game. It compares a baseline with a second reading once COD uses UDP 3074. Use **Copy report** to share results privately with support. |
| Measure delay under load | Pause games and streams first. **Bufferbloat test** starts immediately and can use several GB. LibreSpeed selects a server and runs the download and upload tests inside the Suite. Select **Stop sampling** to stop early. |
| Compare results | Read **Change vs idle** for each target. A value of **+20 ms** means replies took 20 milliseconds longer than when the connection was idle. |

The tests do not change your settings. Results for your router and public internet targets are separate from in-game latency and packet loss.

**Optional router actions** require confirmation. Close the game and use these controls only on a trusted network you manage. Check your router for existing forwarding rules first.

- **Fix discovery** refreshes Windows router discovery without forwarding a port.
- **Repair UDP 3074** may keep traffic forwarded to your PC after MW4 exits. **Undo** removes only the rule the Suite created for this account and PC address.
- **Test short lease** requests a 300-second rule and attempts to remove it immediately. If the router ignores the duration or removal fails, the port could stay open. Check the router afterward.

Reopen MW4 and verify the NAT type in the lobby.

### Optimization Suite

Choose **TaC9 Personal Settings** to apply a profile or **Individual Tweaks** to change one setting at a time. Before proceeding, back up important files and make sure you know how to recover Windows.

- **Before applying the profile** answer Yes or No for Windows Search indexing, VALORANT and Xbox or Game Pass. Expand **What this does** to review the changes. The Suite requires a verified TaC9 settings backup, then requests a Windows restore point. **If Windows cannot confirm a new restore point, Apply continues with a warning.** If you need a restore point, open System Protection and select **Create** before applying the profile. The TaC9 backup cannot recover deleted files or reinstall removed apps.
- **Windows Search indexing** requires the WSearch service. If the Suite confirms it is missing, **No** counts as already off. **Yes** reports that you need to restore the service. Other independent settings can still run.
- **After applying the profile** choose Recommended Debloat and Recommended Cleanup separately. You can run either, both or neither. If you leave the prompt unanswered for 15 minutes, the Suite skips both. Removed apps may need to be reinstalled.
- **Individual Tweaks** lets you search or filter 34 settings, review the registry values and source, then use the status menu to apply a change, reset it to the Windows default or restore a saved original when available. This tool does not automatically create a restore point.

- **TaC9 Personal Settings:** the current profile includes Power Plan V2, selected input, privacy and service settings, supported RSS/TRIM/HAGS, explicit Windows Search, VALORANT and Xbox choices, and the added System Responsiveness, queued-present, I/O latency, and physical-adapter TCP settings. Personal Settings preserves your Defender sample submission preference. Confirming **No** for VALORANT turns off the Windows hypervisor, VBS and Memory Integrity after restart on eligible PCs. This reduces protection and may prevent virtual machines and WSL2 from starting. The update alone leaves these settings unchanged. Choosing **Yes** checks security prerequisites and can restore supported settings. Review the [profile differences](docs/RELEASE-NOTES.md) before applying. The selected printing services disable printing. Disabling Recall can delete its saved snapshots.
- **VALORANT Checker & Repair:** review a 19-item checklist showing each current state and next step without applying Personal Settings, repair eligible Windows settings with a separate backup, and identify restart, BIOS, driver, or installation requirements. Recheck after restarting; only launching VALORANT verifies game access.
- **Cleanup:** open the dedicated [Cleanup workspace](#cleanup) to scan and select caches, temporary files, Windows cleanup tasks, and Recycle Bin. Personal Settings also offers Recommended Cleanup as an optional final step. Deleted files cannot be restored by the Suite.
- **Windows Optimization Cards:** grouped controls for gaming, privacy and telemetry, power, networking, storage, input, graphics, and Windows behavior, with live state and restore controls where supported.
- **View settings:** open a card to see each tracked setting's current value, TaC9 target, and live state. Apply a supported setting on its own or restore its saved first-seen value. Settings managed by the whole card are identified, and unavailable settings stay unavailable.
- **TaC-_-9 Power Plan V2:** sets the CPU idle promotion threshold to 60% and demotion threshold to 40% on AC power. To upgrade an existing TaC9 plan, update the Suite, open **View settings** on the power-plan card, and select **Apply whole card** once. The Suite updates the existing plan, checks both values, and activates it. Battery idle thresholds stay as they were.
- **TaC-_-9 Power Plan (Original):** keeps the original supplied settings, including AC idle promotion and demotion thresholds of 100%. It appears as its own Windows power plan alongside V2. Use its separate **Apply** button when you want the Original plan. **TaC9 Personal Settings applies V2 by default.**
- **Services Profile:** inspect startup and running state, choose individual services, and apply supported Enable, Manual, Disable, or profile actions.
- **Advanced Registry:** explicit controls for the supported advanced settings rather than unrestricted registry editing.
- **Repair and runtime tools:** access the included Windows repair, reset, and runtime-maintenance workflows.
- **System scan:** shows how much of the expected inventory was detected. A 100% scan means complete inventory, not a benchmark score or a guarantee of perfect hardware.

Individual setting changes start faster and refresh only the selected card when finished. Supported settings still use the first-seen backup and are checked against Windows after the change. Whole-profile workflows keep their own backup and restore-point steps.

Personal Settings verifies eligible changes and keeps progress messages in order, including fast steps. The new profile does not automatically run Windows repair, runtime installers, or cleanup. Unsupported settings are reported as skipped. The old Personal Settings entry is archived and no longer appears in the active Suite; the current flow retains its backup and restore behavior. Applying it does not undo unrelated earlier changes. After applying the VALORANT profile, restart and run **VALORANT Checker**. To return to your saved configuration, use **Restore Personal Settings backup** and restart when prompted.

VALORANT Checker & Repair checks actual protection state separately from saved settings. It preserves managed security restrictions, skips firmware changes and unsupported repairs, and requires a restart and recheck where appropriate. Verification includes simulated repair/restore and native UI tests; a completed settings operation is not a verified game launch. [Read the full 13.0.13 release notes](docs/RELEASE-NOTES.md).

Optional or caution-marked settings should be reviewed individually. More disabled services or more changes do not automatically mean better performance.

### Windows Repair

Windows Repair checks for matching pairs of files left by TaC9 OS setup. Installing the Suite or applying Personal Settings alone does not mark a PC as TaC9 OS.

- **TaC9 OS** opens on Diagnostics.
- **Uncertain identification** uses the same precautions when the Suite finds part of a pair or cannot read the markers.
- **Standard Windows** shows repair options first when the Suite finds no markers. A customized image with all markers removed can also appear this way.

| Diagnostic | What it checks |
|---|---|
| DISM CheckHealth | Reports whether Windows has already flagged the component store as damaged. |
| DISM ScanHealth | Scans the component store for corruption. |
| SFC VerifyOnly | Checks protected Windows files for integrity violations. |

These checks never start repairs automatically. If Windows returns an inconclusive result, review `%WINDIR%\Logs\DISM\dism.log` for DISM or `%WINDIR%\Logs\CBS\CBS.log` for SFC.

On TaC9 OS or when the installation is uncertain, read and acknowledge the warning before proceeding with an advanced repair or DISM component cleanup. Repairs may change customized Windows files. Back up important files before proceeding.

Choose **DISM + SFC Full Repair** to repair the component store first and then check and repair protected system files. **DISM RestoreHealth** and **SFC Scannow** are also available separately.

- Runs DISM before SFC in the combined repair mode and waits for the processes to finish.
- Displays repair progress, elapsed time, session status, and an activity log inside the suite.
- Reports whether Windows found corruption, repaired it, encountered an error, or still needs attention.
- Saves a session log for troubleshooting and keeps the restart decision explicit.
- Opens the separate **VALORANT Checker & Repair** for game prerequisite checks and supported Windows fixes.

Keep the app open during a repair. Some DISM failures require a matching Windows repair source or further investigation.

![Windows Repair with repair-mode selection, operation progress, session details, and repair policy](docs/screenshots/repair.png)

### GPU Studio

**Clean NVIDIA driver installation, version selection, and rollback from one place.**

- **Auto Install:** prepare the newest compatible WHQL Game Ready driver available to the workflow.
- **Choose Driver:** select a supported driver version for the same clean installation process.
- **Roll Back Driver:** reinstall the saved previous version when it differs from the currently installed driver.

Normal installations check the installed driver and GPU identity, then prepare and verify the selected driver package before saving a replacement previous-driver record. The Suite runs DDU, installs the clean package, checks NVIDIA Control Panel, and applies the supplied Profile Inspector profile and display settings. Required driver and profile checks run during installation. Restart Windows normally when the installation finishes; there is no saved install checkpoint or Continue step.

The Suite keeps one small driver record, without copying old settings or driver files. Installing a different version replaces the record only after the package and replacement record pass verification. Reinstalling the same version keeps an existing verified record, and canceled or failed package preparation leaves it unchanged. Rollback also preserves the record. If the saved version is already installed, **Roll Back Driver** shows **Already installed** and is unavailable. Saved records must pass file-integrity, ownership, and GPU-identity checks before rollback is offered. Old unfinished-install status does not block a new run.

**Installing on a fresh Windows setup:** Auto Install and Choose Driver also work when an NVIDIA GPU is using Microsoft Basic Display Adapter or has no driver installed. The Suite checks the NVIDIA hardware and continues without creating a previous-driver record. Microsoft’s driver version is never saved for rollback. Monitor settings are detected after NVIDIA installs, so the basic display’s fallback mode is not saved as a custom resolution.

Version 13.0.11 fixes the false “GPU changed” stop during driver selection. It compares the hardware identity rather than the displayed GPU name and waits for NVCleanstall's driver list to be ready. A real hardware mismatch or incompatible driver package still stops installation before cleanup.

When an NVIDIA driver is already installed, the Suite also reads each monitor's resolution and refresh rate before DDU starts. Custom modes keep their selected resolution and Hz, use Full-screen scaling, and leave the scaling override unchecked. Exact NVIDIA custom timings can be recreated if cleanup removes them. This small display record stays in memory for the current run; it does not add a saved install checkpoint. Unsupported or ambiguous display settings leave a note while the completed driver installation finishes.

Rollback installs the previous driver with the Suite's settings. It does not restore every old custom setting or a Windows image. You can also apply the supplied profile without reinstalling, open NVIDIA Control Panel, or open Profile Inspector.

**NVIDIA profile update.** Close games first. If you already use driver **617.42**, select **Apply profile only** in the one-time notice on Home or open **GPU Studio → Apply NVIDIA Profile Inspector Profile**. Confirm to import and save the [new 617.42 profile](source/src/nvidia/617.42.txt). This action changes only the settings in the profile.

If you need driver 617.42, select **Install driver only** on Home. The Suite checks compatibility and selects that exact version for a clean installation. Restart Windows and apply the profile separately in GPU Studio. The regular full installation and rollback workflows in GPU Studio include the updated profile.

**[Read the installation and rollback guide](docs/GPU-ROLLBACK.md)** for the steps, backup behavior, and recovery instructions.

**NVIDIA only.** Save your work and close games first. The display may flicker or briefly go black. Restart Windows after installation to load the driver and saved display settings. Hardware compatibility, upstream package availability, and backup validation determine whether the workflow can proceed.

![GPU Studio with Auto Install, Choose Driver, and Roll Back Driver](docs/screenshots/gpu.png)

### COD Config Installer

**Install the supplied TaC9 Call of Duty player configuration with game-specific paths and original-file recovery.**

The installer provides separate **BOPS7** and **MW4** modes, both with **Battle.net**, **Steam**, and **Xbox App** selection. MW4 applies the current `s.1.0.cod26.txt` preset while preserving the existing config's display, hardware, and audio-device details. Launch MW4 once and close it before applying so its player config exists.

- Detects and validates the selected game and platform paths before making changes.
- **Open Config Folder** opens the selected game's player folder.
- Sets `RendererWorkerCount` from physical CPU cores. Hybrid Intel processors with active P-core Hyper-Threading use performance cores minus one; those with no active P-core Hyper-Threading use half the performance-core count (rounded down, minimum one). Eight P cores select seven workers with HT or four without HT. Supported AMD dual-CCD processors use 7 for 16 cores, 5 for 12 cores, or 4 for 10 cores. Other supported processors use physical cores minus one, within the config's supported range. Logical threads are not counted as extra cores.
- Preserves first-seen originals so installing again does not replace the original backup with an already-modified configuration.
- Supports **Restore Original** for the files managed by the installer. The current MW4 config uses its own backup, separate from BOPS7 and older MW4 Beta backups.
- Removes only the validated shader-cache folder for the selected installation. MW4 targets that launcher's `cod26\shadercache`; when the cache is missing or undetected, config installation continues and reports the cleanup as skipped. BO7 Battle.net recognizes `Call of Duty\_retail_\cod25\shadercache` and corrects missing older paths within the same game installation. Deletion failures are reported separately from successful removal.
- Leaves unrelated player files alone and refuses paths that do not match the selected mode.

Close the game before installing or restoring its configuration. Clearing shader cache may cause shaders to rebuild on the next launch. The tool manages configuration and cache files; it does not provide an anti-cheat bypass, unlock paid content, or modify the game executable. Game updates can change file formats and supported paths.

This workspace is available inside the suite without a TaC9 access key.

![COD Config Installer with Open Config Folder, detected CPU worker count, and install and restore controls](docs/screenshots/installer.png)

### Debloat Tool

**Find unwanted apps, review the selection, and remove them with clear cleanup boundaries.**

The Debloat Tool brings installed-application discovery, recommended selections, **Select All Safe**, additional app scanning, and **Remove Selected Apps** into one workspace. You stay in control of what is selected before the uninstall action runs.

After the ordinary uninstallers finish, TaC9 can scan for high-confidence app-owned leftover files, folders, and shortcuts. Shared or uncertain items are not treated as safe just because their names resemble an app, and selected leftovers are checked again before removal.

- Reviews multiple selected apps together and combines duplicate leftover matches.
- Protects Windows locations, drivers, shared runtimes, Microsoft package data, and TaC9 runtime files from leftover deletion.
- Does not use leftover cleanup to delete registry entries, services, or scheduled tasks.
- Warns about protected applications and explains the potential compatibility impact.
- Presents an explicit Xbox-component choice during the uninstall workflow.

Uninstalling an app can remove local settings or affect software that depends on it. Review every selection, especially launchers, shared services, and applications you use for work.

![Debloat Tool with application search, selection actions, and cleanup protection information](docs/screenshots/debloat.png)

### ISLC Setup

**Set up Intelligent Standby List Cleaner with the detected memory profile and manageable startup behavior.**

ISLC Setup handles the included ISLC workflow from installation and fresh opening through RAM-specific configuration and monitoring setup. **Auto Detect Config** selects the supported preset for the detected memory amount, while explicit **16 GB**, **32 GB**, and **64 GB** options remain available.

- **Fresh Open ISLC:** reset the previous ISLC state, apply the detected profile, start monitoring, verify the state, and minimize the utility.
- **Auto Detect Config:** apply the supported detected-memory preset and startup settings.
- **RAM presets:** show the list-size and free-memory thresholds used by each included configuration.
- **Open ISLC:** bring its existing window to the foreground, including a previously minimized window.
- **Revert / Disable Startup:** stop monitoring and remove obsolete duplicate TaC9 startup entries.
- **Open Guide Folder:** access the supplied setup and recovery references.

Memory cleanup is workload-dependent and is not a substitute for enough physical RAM. The suite does not promise that an ISLC preset will improve every game or PC.

![ISLC Setup with detected RAM, automatic configuration, presets, and startup protection](docs/screenshots/islc.png)

### PC Health Center

**An evidence-based view of supported hardware readings and Windows reliability history.**

PC Health Center groups **Overview**, **Sensors**, **Storage**, **Memory**, and **Reliability** into one monitoring workspace. It combines the sources available on the current PC, including Windows inventory, supported sensor providers, storage status, and event-log evidence.

- Filter readings by **All, CPU, GPU, RAM, Motherboard, or Storage**, then narrow the reading type.
- Inspect temperature, voltage, power/wattage, clock/effective-clock, utilization, cooling, electrical-current, transfer-rate, RAM-activity, and GPU-memory sections where exposed.
- Compare **Current, Min, Max, and Average** for the monitoring session, with the original provider and availability state alongside each row.
- See measured CPU Vcore when a provider exposes it. Requested per-core VID is kept separate, and memory-controller voltage is not mislabeled as measured DIMM voltage.
- Review a live CPU/GPU temperature trend, memory use, drive information, and supported DIMM temperatures.
- Inspect component findings and their supporting evidence instead of relying on one unexplained score.
- Review recorded WHEA hardware errors, display resets, application faults, and unexpected shutdowns where available.
- Adjust the sensor refresh interval, pause monitoring, run a health scan, and export a report.
- Distinguish reported healthy state, review items, critical findings, and unavailable data.
- Diagnose missing CPU support. If prompted, choose **Set Up CPU Sensors** and confirm installation of the bundled official signed PawnIO component; reopen TaC9 afterward and restart Windows only if requested. It is not installed automatically at startup or by the PowerShell downloader.
- Detect CPU access failures and an installed PawnIO version older than the bundled/tested 2.2.0. Invalid reads do not contaminate session statistics; legitimate zero values remain valid when the underlying read succeeds.

Unsupported sensor channels stay unavailable rather than being invented. A healthy result means no fault was found in the supported sources and selected evidence window; it is not a stress test, a hardware certification, or a guarantee against future failure.

Individual CPU, motherboard, firmware, and driver combinations determine sensor availability. Not every system exposes measured Vcore, per-DIMM voltage/power, every fan, or GPU hotspot. Keep Windows security protections enabled if driver access is blocked, and export a report for support instead of disabling them.

![PC Health Center with component evidence, findings, sensor controls, and a live trend view](docs/screenshots/health.png)

### Cleanup

**Scan and select temporary files, caches, and Windows cleanup tasks in a dedicated workspace.**

Open **Cleanup → Scan**, review category sizes and availability, then choose **Clean Selected**. Results distinguish removed files and empty folders from retained items, failures, and tasks whose freed space Windows does not measure.

- **Recommended:** user and Windows temporary files and empty folders, Brave/Chrome/Edge/Firefox caches, Delivery Optimization, thumbnails, crash dumps, verified completed-update leftovers, and Recycle Bin.
- **Choose separately:** NVIDIA/AMD/DirectX shaders, detected Black Ops 7 and MW4 shader caches for Battle.net/Steam/Xbox, archived Windows error reports, and Windows component cleanup.
- Temp files, browser caches, crash dumps, and archived error reports have **no age cutoff**. File cleanup skips in-use, protected, or changed-after-scan items. Partial scans identify the captured batch; scan again after cleaning to check what remains.
- **TaC9 setup and recovery files** removes only verified leftovers from completed Suite updates. The installed Suite, rollback copy, and required recovery files are preserved.
- **Windows component cleanup** runs DISM StartComponentCleanup without ResetBase when servicing is idle. It removes superseded components and leaves RestoreHealth to Windows Repair. On TaC9 OS or when identification is uncertain, the Suite asks you to acknowledge the warning before proceeding. Delivery Optimization uses Windows' cache cleanup command and preserves pinned content.
- **Recycle Bin is last in Recommended and runs last.** Its confirmation covers your Windows account's entire Recycle Bin across all drives, including items added after scanning. Windows then reports whether the bin is empty.

File cleanup preserves browser passwords, cookies, history, downloads, game configs, saves, and Suite backups. **This protection does not cover items already in the Recycle Bin when it is selected for emptying.** Deleted files cannot be restored by the Suite. Keep crash dumps unchecked when needed for support; clearing shader caches can cause longer loads or stutter while games rebuild them.

Cleanup is a separate action from TaC9 Personal Settings. Updating or opening the Suite does not run it.

### App Updater

**Review and install selected updates for supported applications through Microsoft WinGet.**

Open **App Updater → Scan Apps**. Use **Search available updates** to search the scanned list by app name or package ID. Select the apps you want, choose **Review selected updates**, save your work and close those apps yourself, then confirm **Install selected updates**.

- Shows known available updates rather than current apps or unmatched entries. Existing package pins are respected, and unknown installed versions are skipped. Excluded apps with an available target remain accessible so their exclusion can be undone.
- Saves per-app exclusions on this PC. Nothing is selected or installed automatically, and there is no background update schedule.
- Rechecks the exact selected app and version before installation. Only reviewed packages are requested; publisher installers may show prompts you need to complete. Detected installer windows are brought forward when Windows allows it.
- Verifies the installed version after an attempt. Results distinguish the **before**, **target**, and **installed after attempt** versions. An unchanged or unverified result shows **Update not confirmed**; failures and restart requirements remain visible. Use **Open update logs** for troubleshooting.
- Checks WinGet readiness first. If setup is needed and supported, **Review WinGet setup** presents a separate plan using validated official Microsoft App Installer packages and required dependencies. It does not restore the Microsoft Store interface.

Catalog coverage is not universal: unmatched, Store-only, paid, and unsupported packages may not be available here. The scan reports the Windows account it used. A scan with no available updates does not prove every installed app is current. WinGet can operate without the Store interface when its required components are present; this release has not been validated on every custom Windows image.

Windows updates, drivers, firmware, shared runtime setup, and TaC9 Suite itself keep their existing update workflows. App Updater does not change Windows update-blocking settings, security controls, or services to force an installation. It does not forcibly close apps or restart Windows. Keep the Suite open and complete any publisher installer prompts before reviewing the results.

### TaC9 Socials

**The suite's direct route to the TaC9 community, help, and videos.**

Open the official Discord for support and announcements, visit the TaC9 YouTube and TikTok channels for published content, or follow the links to X, Facebook, and the TaC9 GitHub profile. Links open through their configured app or browser destination and do not apply PC settings. This workspace does not require a TaC9 access key.

![TaC9 Socials with official community and video-channel links](docs/screenshots/socials.png)

## Getting Started

1. [Download the full-suite V3 executable](https://github.com/Tac-9-Pc-Optimizations/TaC9-PC-Optimization-Suite-V2/releases/download/v13.0.31.10/TaC9-PC-Optimization-Suite-V3.exe), or use the [PowerShell download](#powershell-download) above. Compare its SHA-256 checksum with the release information.
2. All Suite workspaces open without a license key. If you previously selected the Christmas theme, choose **Home → Theme → Classic** and reopen the Suite for the classic startup.
3. Save your work. Back up important files and create a Windows restore point before making substantial system changes.
4. The interface requires Microsoft Edge WebView2. If it is missing, the Suite asks before running the Microsoft installer. Windows may ask for administrator permission.
5. Review the detected hardware, choose a workspace, read the operation details, and confirm the intended settings. Keep the suite open until the final result is displayed.

**Already opened a Round 2 present?** On that PC, choose **Home → My Christmas coupon**. The Suite checks online for the original ticket. If you have an unused code, share it only through a private support ticket in the [official TaC9 Discord](https://discord.gg/3nrUffpVzt). The draw is closed. A redeemed ticket stays redeemed.

### Requirements and Compatibility

- A 64-bit Windows PC. Windows 11 is the primary interface target; individual operations depend on the installed Windows build and available components.
- Administrator access for driver, Windows repair, service, and other system-level operations.
- Internet access for driver or tool downloads, update checks, and online services when used.
- Microsoft WebView2 for the desktop interface.
- A supported NVIDIA GPU for GPU Studio's automated driver workflow.
- A matching installed game and platform for the COD configuration workflow.

The V3 layout has been checked at 1920x1080, 1536x864, 1366x768, and 1280x720. The packaged native host was also checked at 1920x1080, 1536x864, and 1280x720; separate readability checks cover narrower views. Smaller windows use scrolling where needed. This is not certification of every monitor, DPI setting, Windows build, or hardware combination.

### Updates on Startup

Version **13.0.31.10** follows **13.0.31.9** on the signed update feed. The Suite checks for new releases on startup. If the check fails, you can keep using the installed version and retry.

1. Select **Check for updates** to review an available release. Choose **Yes** to download and install that version or **No** to keep your current copy.
2. The updater checks the signed manifest, SHA-256 and internal package integrity. It replaces the existing executable and restarts the Suite after verification. The original filename may still include V2.
3. When the Suite is current, a separate prompt asks whether to check for and install verified updates to DDU, NVCleanstall, ISLC and NVIDIA Profile Inspector. Choose **No** to leave the tools unchanged.

Startup package updates do not run GPU driver removal or installation, Windows repair, app debloating, cleanup, game-configuration actions, or App Updater installations. Those workflows remain actions you choose inside the Suite. Use the separate App Updater workspace to review supported installed-app updates.

For maintainers, publish only `TaC9-PC-Optimization-Suite-V3.exe` and a matching `manifest-v2.json` as uploaded release assets. The manifest must point directly to the V3 executable, be signed by the existing trusted update key, and belong to the repository's latest release. Put the checksum in the release notes. Keep screenshots in the repository or the Discord post; they do not need separate release assets. A GitHub tag or an EXE uploaded without the signed manifest is not enough for the in-app updater.

### Verify a Download

Open PowerShell in the download folder and run:

```powershell
Get-FileHash -LiteralPath '.\TaC9-PC-Optimization-Suite-V3.exe' -Algorithm SHA256
```

Compare the full value with the checksum supplied for that exact release. A checksum helps detect a mismatched or damaged download; it does not replace publisher verification or a security scan.

This release is **not Authenticode-signed**. TaC9's internal package-integrity checks are separate from a trusted Windows publisher signature. Do not disable Windows security protections to run an unexpected or unverified file.

## Backups, Results, and Limits

TaC9 keeps operation logs and uses the backup or restore behavior supported by each workflow. COD original-file backups, the previous NVIDIA driver-version record, and supported Windows-setting restore actions are not a full-system backup and cannot reverse every possible change.

No fixed FPS increase, latency reduction, stability result, or successful repair is guaranteed. Choose changes for your actual hardware and workload. Keep games closed during configuration changes, do not interrupt driver installation or Windows repair, and review any requested restart.

Third-party utilities and libraries retain their own authorship and terms. The suite coordinates them; it does not claim ownership of Microsoft, NVIDIA, DDU, ISLC, or other third-party software. TaC9 is not affiliated with or endorsed by Microsoft, NVIDIA, or Activision. See [Third-Party Software](docs/THIRD-PARTY.md) and the notices supplied with the relevant components.

## Support

Join the [official TaC9 Discord](https://discord.gg/3nrUffpVzt) and open a private support ticket to redeem your existing Round 2 coupon or get help interpreting an operation result. You can also find TaC9 on [YouTube](https://youtube.com/@tac9-fps) and [TikTok](https://www.tiktok.com/@tac._.9).

Include the suite version, Windows build, selected app and action, the exact error, and steps to reproduce it. Before sharing screenshots or logs, remove access keys, HWIDs, account details, personal paths, and other private data. Never post a license file or private key in a public issue.

For security-sensitive reports, see [Security and Privacy](SECURITY.md).
